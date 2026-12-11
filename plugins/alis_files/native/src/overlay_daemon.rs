use crate::alis_actions;
use crate::archive::{self, ArchiveFormat};
use crate::config::{AppConfig, SortField, SortOrder, config_path, home_dir};
use crate::disk_usage;
use crate::doc_preview;
use crate::fs_ops::{
    self, BulkRenameRule, CaseTransform, ConflictPolicy, TransferProgress, UndoAction, UndoManager,
    batch_move_pairs, cleanup_trash_info_for_deleted, create_entry_yazi, create_file,
    create_folder, create_symlink, detect_transfer_conflicts, empty_trash_partial,
    estimate_transfer_bytes, execute_bulk_rename, execute_planned_transfers_with_partial, plan_transfers,
    preview_bulk_rename, remove_permanent_batch_partial, rename_single, resolve_symlink_target,
    restore_from_trash, trash_batch_partial,
};
use crate::git;
use crate::model::{
    FileEntry, FileKind, count_all_trash_items, format_permissions, format_size, format_time,
    is_remote_or_fuse_path, is_trash_dir, read_directory, sort_entries, trash_files_dir,
};
use crate::mounts;
use crate::properties;
use crate::search;
use crate::thumbnails;
use gtk4::prelude::{FileExt, FileMonitorExt, VolumeMonitorExt};
use gtk4::{gio, glib};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, UNIX_EPOCH};

#[derive(Debug, Deserialize)]
struct RpcRequest {
    id: u64,
    cmd: String,
    #[serde(default)]
    params: Value,
}

type SharedGvfsMounts = Arc<Mutex<Vec<mounts::DriveItem>>>;
type DirWatchSender = Arc<dyn Fn(&str, Option<PathBuf>) + Send + Sync>;

struct PendingPortal {
    kind: String,
    tx: std::sync::mpsc::Sender<Value>,
}

struct DaemonState {
    config: AppConfig,
    /// Dedicated undo mutex & busy guard so long undo/redo ops never stall `list`/`init`/`drives`.
    undo: Arc<Mutex<UndoManager>>,
    undo_busy: Arc<AtomicBool>,
    active_search_cancel: Option<Arc<AtomicBool>>,
    active_props_dir_cancel: Option<Arc<AtomicBool>>,
    active_disk_usage_cancel: Option<Arc<AtomicBool>>,
    active_duplicates_cancel: Option<Arc<AtomicBool>>,
    active_transfers: HashMap<u64, Arc<AtomicBool>>,
    next_transfer_id: u64,
    non_block_gvfs: SharedGvfsMounts,
    async_events_armed: Arc<AtomicBool>,
    writer: Option<SharedWriter>,
    dir_watcher: Option<DirWatchSender>,
    active_path: Option<String>,
    secondary_path: Option<String>,
    pending_portals: HashMap<String, PendingPortal>,
    doc_preview_slots: HashMap<String, (u64, Arc<AtomicBool>)>,
}

impl Default for DaemonState {
    fn default() -> Self {
        Self {
            config: AppConfig::default(),
            undo: Arc::new(Mutex::new(UndoManager::default())),
            undo_busy: Arc::new(AtomicBool::new(false)),
            active_search_cancel: None,
            active_props_dir_cancel: None,
            active_disk_usage_cancel: None,
            active_duplicates_cancel: None,
            active_transfers: HashMap::new(),
            next_transfer_id: 1,
            non_block_gvfs: Arc::new(Mutex::new(Vec::new())),
            async_events_armed: Arc::new(AtomicBool::new(false)),
            writer: None,
            dir_watcher: None,
            active_path: None,
            secondary_path: None,
            pending_portals: HashMap::new(),
            doc_preview_slots: HashMap::new(),
        }
    }
}

type SharedDaemon = Arc<Mutex<DaemonState>>;
type SharedWriter = Arc<Mutex<BufWriter<io::Stdout>>>;

const OVERLAY_THUMB_MAX_PENDING: usize = 256;

#[derive(Clone, Copy, PartialEq, Eq)]
enum ThumbPane {
    Primary,
    Secondary,
}

impl ThumbPane {
    fn from_params(params: &Value) -> Self {
        match params.get("pane").and_then(|v| v.as_str()) {
            Some("secondary") => Self::Secondary,
            _ => Self::Primary,
        }
    }
}

struct ThumbJob {
    id: u64,
    pane: ThumbPane,
    epoch: u64,
    params: Value,
}

struct ThumbPool {
    queue: Mutex<VecDeque<ThumbJob>>,
    cvar: Condvar,
    closed: AtomicBool,
    primary_gen: Arc<AtomicU64>,
    secondary_gen: Arc<AtomicU64>,
    writer: SharedWriter,
}

fn send_thumb_cancelled(writer: &SharedWriter, job: &ThumbJob) {
    let path = job
        .params
        .get("path")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    send_result(
        writer,
        job.id,
        Ok(json!({ "path": path, "thumb_path": "", "cancelled": true })),
    );
}

impl ThumbPool {
    fn start(writer: SharedWriter) -> Arc<Self> {
        let pool = Arc::new(Self {
            queue: Mutex::new(VecDeque::with_capacity(64)),
            cvar: Condvar::new(),
            closed: AtomicBool::new(false),
            primary_gen: Arc::new(AtomicU64::new(1)),
            secondary_gen: Arc::new(AtomicU64::new(1)),
            writer: writer.clone(),
        });
        let workers = std::thread::available_parallelism()
            .map(|n| n.get().clamp(2, 4))
            .unwrap_or(2);
        for idx in 0..workers {
            let p = pool.clone();
            let wr = writer.clone();
            let _ = std::thread::Builder::new()
                .name(format!("alis-files-thumb-{idx}"))
                .spawn(move || p.worker_loop(&wr));
        }
        pool
    }

    fn pane_gen(&self, pane: ThumbPane) -> &AtomicU64 {
        match pane {
            ThumbPane::Primary => &self.primary_gen,
            ThumbPane::Secondary => &self.secondary_gen,
        }
    }

    fn enqueue(&self, id: u64, params: Value) {
        let pane = ThumbPane::from_params(&params);
        let epoch = self.pane_gen(pane).load(Ordering::Relaxed);
        let mut evicted = Vec::new();
        if let Ok(mut q) = self.queue.lock() {
            while q.len() >= OVERLAY_THUMB_MAX_PENDING {
                if let Some(old) = q.pop_front() {
                    evicted.push(old);
                }
            }
            q.push_back(ThumbJob {
                id,
                pane,
                epoch,
                params,
            });
            self.cvar.notify_one();
        }
        for job in &evicted {
            send_thumb_cancelled(&self.writer, job);
        }
    }

    fn cancel_pane(&self, pane: ThumbPane) {
        self.pane_gen(pane).fetch_add(1, Ordering::Relaxed);
        let mut drained = Vec::new();
        if let Ok(mut q) = self.queue.lock() {
            let mut keep = VecDeque::with_capacity(q.len());
            while let Some(job) = q.pop_front() {
                if job.pane == pane {
                    drained.push(job);
                } else {
                    keep.push_back(job);
                }
            }
            *q = keep;
        }
        for job in &drained {
            send_thumb_cancelled(&self.writer, job);
        }
    }

    fn cancel_all(&self) {
        self.primary_gen.fetch_add(1, Ordering::Relaxed);
        self.secondary_gen.fetch_add(1, Ordering::Relaxed);
        let drained: Vec<ThumbJob> = if let Ok(mut q) = self.queue.lock() {
            q.drain(..).collect()
        } else {
            Vec::new()
        };
        for job in &drained {
            send_thumb_cancelled(&self.writer, job);
        }
    }

    fn shutdown(&self) {
        self.closed.store(true, Ordering::Relaxed);
        let drained: Vec<ThumbJob> = if let Ok(mut q) = self.queue.lock() {
            q.drain(..).collect()
        } else {
            Vec::new()
        };
        self.cvar.notify_all();
        for job in &drained {
            send_thumb_cancelled(&self.writer, job);
        }
    }

    fn worker_loop(&self, writer: &SharedWriter) {
        loop {
            let job = {
                let mut q = match self.queue.lock() {
                    Ok(g) => g,
                    Err(poisoned) => poisoned.into_inner(),
                };
                while q.is_empty() && !self.closed.load(Ordering::Relaxed) {
                    q = match self.cvar.wait(q) {
                        Ok(g) => g,
                        Err(poisoned) => poisoned.into_inner(),
                    };
                }
                if self.closed.load(Ordering::Relaxed) {
                    return;
                }
                // LIFO prioritizes the most recently scrolled-into-view items.
                q.pop_back()
            };
            let Some(job) = job else {
                continue;
            };
            if job.epoch != self.pane_gen(job.pane).load(Ordering::Relaxed) {
                send_thumb_cancelled(writer, &job);
                continue;
            }
            let res = cmd_thumb(&job.params);
            if job.epoch == self.pane_gen(job.pane).load(Ordering::Relaxed) {
                send_result(writer, job.id, res);
            } else {
                send_thumb_cancelled(writer, &job);
            }
        }
    }
}

const INTERACTIVE_RPC_WORKERS: usize = 3;
const ASYNC_RPC_WORKERS: usize = 6;

struct AsyncRpcJob {
    id: u64,
    cmd: String,
    params: Value,
}

/// Bounded worker pool for concurrent JSON-RPC commands (used separately for interactive
/// navigation/config commands and heavy bulk/I/O operations so slow ops never stall navigation).
struct AsyncRpcPool {
    queue: Mutex<VecDeque<AsyncRpcJob>>,
    cvar: Condvar,
    closed: AtomicBool,
    workers: Mutex<Vec<std::thread::JoinHandle<()>>>,
}

impl AsyncRpcPool {
    fn start(name_prefix: &'static str, workers: usize, state: SharedDaemon, writer: SharedWriter) -> Arc<Self> {
        let pool = Arc::new(Self {
            queue: Mutex::new(VecDeque::new()),
            cvar: Condvar::new(),
            closed: AtomicBool::new(false),
            workers: Mutex::new(Vec::with_capacity(workers)),
        });
        let mut handles = Vec::with_capacity(workers);
        for idx in 0..workers {
            let p = pool.clone();
            let st = state.clone();
            let wr = writer.clone();
            if let Ok(jh) = std::thread::Builder::new()
                .name(format!("{name_prefix}-{idx}"))
                .spawn(move || p.worker_loop(&st, &wr))
            {
                handles.push(jh);
            }
        }
        if let Ok(mut w) = pool.workers.lock() {
            *w = handles;
        }
        pool
    }

    fn enqueue(&self, id: u64, cmd: String, params: Value) {
        if let Ok(mut q) = self.queue.lock() {
            q.push_back(AsyncRpcJob { id, cmd, params });
            self.cvar.notify_one();
        }
    }

    /// Signals EOF and waits for all already-enqueued jobs to drain and flush responses.
    fn shutdown(&self) {
        self.closed.store(true, Ordering::Release);
        self.cvar.notify_all();
        let handles: Vec<std::thread::JoinHandle<()>> = self
            .workers
            .lock()
            .map(|mut w| std::mem::take(&mut *w))
            .unwrap_or_default();
        for jh in handles {
            let _ = jh.join();
        }
    }

    fn worker_loop(&self, state: &SharedDaemon, writer: &SharedWriter) {
        loop {
            let job = {
                let mut q = match self.queue.lock() {
                    Ok(g) => g,
                    Err(poisoned) => poisoned.into_inner(),
                };
                while q.is_empty() && !self.closed.load(Ordering::Acquire) {
                    q = match self.cvar.wait(q) {
                        Ok(g) => g,
                        Err(poisoned) => poisoned.into_inner(),
                    };
                }
                match q.pop_front() {
                    Some(job) => job,
                    None => return,
                }
            };
            if job.cmd == "_init_async_meta" {
                let drives = list_drives_json_from_state(state);
                send_json(
                    writer,
                    &json!({
                        "event": "drives_changed",
                        "data": { "drives": drives },
                    }),
                );
                let trash_count = count_trash_items();
                send_json(
                    writer,
                    &json!({
                        "event": "trash_count_changed",
                        "data": { "trash_count": trash_count },
                    }),
                );
                continue;
            }
            let res = handle_command(&job.cmd, &job.params, state);
            send_result(writer, job.id, res);
        }
    }
}

struct HotplugWatcherHandle {
    ctx: glib::MainContext,
    main_loop: glib::MainLoop,
    shutdown: Arc<AtomicBool>,
    dir_watcher: DirWatchSender,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl HotplugWatcherHandle {
    fn stop(mut self) {
        self.shutdown.store(true, Ordering::SeqCst);
        let ml = self.main_loop.clone();
        self.ctx.invoke(move || ml.quit());
        if let Some(jh) = self.thread.take() {
            let _ = jh.join();
        }
    }
}

type GlibDirWatchApply = Box<dyn Fn(String, Option<PathBuf>)>;

thread_local! {
    static GLIB_DIR_WATCH_APPLY: std::cell::RefCell<Option<GlibDirWatchApply>> =
        std::cell::RefCell::new(None);
}

/// Runs GLib's default `MainContext` on a dedicated background thread so:
/// 1) UDisks2 hotplug/mount/block/drive D-Bus signals fire immediately,
/// 2) `gio::VolumeMonitor` (for non-block GVfs mounts like MTP/SFTP/SMB) stays live, and
/// 3) Live per-pane `gio::FileMonitor` (inotify) watches active local directories (skipping
///    remote/FUSE mounts) with 220ms debounce and emits `dir_changed` events to the Overlay
///    with zero idle polling wakeups.
fn start_udisks_hotplug_watcher(
    writer: SharedWriter,
    non_block_gvfs: SharedGvfsMounts,
    async_events_armed: Arc<AtomicBool>,
) -> HotplugWatcherHandle {
    let ctx = glib::MainContext::default();
    let main_loop = glib::MainLoop::new(Some(&ctx), false);
    let shutdown = Arc::new(AtomicBool::new(false));

    // Event-driven watch dispatch onto GLib's main context (zero periodic polling).
    let ctx_for_watch = ctx.clone();
    let sh_for_watch = shutdown.clone();
    let dir_watcher: DirWatchSender = Arc::new(move |pane: &str, dir: Option<PathBuf>| {
        if sh_for_watch.load(Ordering::SeqCst) {
            return;
        }
        let pane_owned = pane.to_string();
        ctx_for_watch.invoke(move || {
            GLIB_DIR_WATCH_APPLY.with(|cell| {
                if let Some(ref apply_fn) = *cell.borrow() {
                    apply_fn(pane_owned, dir);
                }
            });
        });
    });

    let ctx_thread = ctx.clone();
    let ml_thread = main_loop.clone();
    let sh_thread = shutdown.clone();
    let armed_thread = async_events_armed;

    let jh = std::thread::spawn(move || {
        let _ = ctx_thread.with_thread_default(|| {
            let dir_monitors: std::rc::Rc<
                std::cell::RefCell<HashMap<String, (PathBuf, gio::FileMonitor)>>,
            > = std::rc::Rc::new(std::cell::RefCell::new(HashMap::new()));
            let pending_dir_emits: std::rc::Rc<
                std::cell::RefCell<HashMap<String, glib::SourceId>>,
            > = std::rc::Rc::new(std::cell::RefCell::new(HashMap::new()));

            {
                let mons = dir_monitors.clone();
                let pend_map = pending_dir_emits.clone();
                let wr_dir = writer.clone();
                let sh_dir = sh_thread.clone();
                GLIB_DIR_WATCH_APPLY.with(|cell| {
                    *cell.borrow_mut() = Some(Box::new(move |pane: String, dir_opt: Option<PathBuf>| {
                        if sh_dir.load(Ordering::SeqCst) {
                            return;
                        }
                        let Some(dir) = dir_opt else {
                            mons.borrow_mut().remove(&pane);
                            if let Some(prev) = pend_map.borrow_mut().remove(&pane) {
                                prev.remove();
                            }
                            return;
                        };
                        if let Some((cur, _)) = mons.borrow().get(&pane)
                            && *cur == dir
                        {
                            return;
                        }
                        mons.borrow_mut().remove(&pane);
                        if !dir.is_dir() || is_remote_or_fuse_path(&dir) {
                            return;
                        }
                        let gdir = gio::File::for_path(&dir);
                        if let Ok(mon) =
                            gdir.monitor_directory(gio::FileMonitorFlags::NONE, gio::Cancellable::NONE)
                        {
                            let pend_c = pend_map.clone();
                            let wr_c = wr_dir.clone();
                            let sh_c = sh_dir.clone();
                            let pane_c = pane.clone();
                            let dir_c = dir.clone();
                            mon.connect_changed(move |_, _, _, event| {
                                if sh_c.load(Ordering::SeqCst) {
                                    return;
                                }
                                if !matches!(
                                    event,
                                    gio::FileMonitorEvent::Created
                                        | gio::FileMonitorEvent::Deleted
                                        | gio::FileMonitorEvent::MovedIn
                                        | gio::FileMonitorEvent::MovedOut
                                        | gio::FileMonitorEvent::Renamed
                                        | gio::FileMonitorEvent::ChangesDoneHint
                                ) {
                                    return;
                                }
                                if let Some(prev) = pend_c.borrow_mut().remove(&pane_c) {
                                    prev.remove();
                                }
                                let pend_clear = pend_c.clone();
                                let wr_e = wr_c.clone();
                                let sh_e = sh_c.clone();
                                let pane_e = pane_c.clone();
                                let path_str = dir_c.to_string_lossy().to_string();
                                let sid = glib::timeout_add_local_once(
                                    Duration::from_millis(220),
                                    move || {
                                        pend_clear.borrow_mut().remove(&pane_e);
                                        if sh_e.load(Ordering::SeqCst) {
                                            return;
                                        }
                                        send_json(
                                            &wr_e,
                                            &json!({
                                                "event": "dir_changed",
                                                "data": {
                                                    "pane": pane_e,
                                                    "path": path_str,
                                                }
                                            }),
                                        );
                                    },
                                );
                                pend_c.borrow_mut().insert(pane_c.clone(), sid);
                            });
                            mons.borrow_mut().insert(pane, (dir, mon));
                        }
                    }));
                });
            }

            let pending: std::rc::Rc<std::cell::RefCell<Option<glib::SourceId>>> =
                std::rc::Rc::new(std::cell::RefCell::new(None));
            let schedule_emit: std::rc::Rc<dyn Fn()> = {
                let pending = pending.clone();
                let wr = writer.clone();
                let gvfs = non_block_gvfs.clone();
                let sh_sched = sh_thread.clone();
                std::rc::Rc::new(move || {
                    if sh_sched.load(Ordering::SeqCst) {
                        return;
                    }
                    if let Some(prev) = pending.borrow_mut().take() {
                        prev.remove();
                    }
                    let pending_clear = pending.clone();
                    let wr_emit = wr.clone();
                    let gvfs_emit = gvfs.clone();
                    let sh_emit = sh_sched.clone();
                    let sid = glib::timeout_add_local_once(
                        Duration::from_millis(180),
                        move || {
                            *pending_clear.borrow_mut() = None;
                            if sh_emit.load(Ordering::SeqCst) {
                                return;
                            }
                            let snap = snapshot_gvfs_mounts(&gvfs_emit);
                            send_json(
                                &wr_emit,
                                &json!({
                                    "event": "drives_changed",
                                    "data": { "drives": list_drives_json(&snap) },
                                }),
                            );
                        },
                    );
                    *pending.borrow_mut() = Some(sid);
                })
            };

            // Keep non-block GVfs mounts (MTP/SFTP/SMB) synchronized on MainContext::default().
            let monitor = gio::VolumeMonitor::get();
            let initial_gvfs = mounts::collect_non_block_gio_mounts();
            let had_initial_gvfs = !initial_gvfs.is_empty();
            if let Ok(mut guard) = non_block_gvfs.lock() {
                *guard = initial_gvfs;
            }
            {
                let gvfs = non_block_gvfs.clone();
                let emit = schedule_emit.clone();
                monitor.connect_mount_added(move |_, _| {
                    if let Ok(mut guard) = gvfs.lock() {
                        *guard = mounts::collect_non_block_gio_mounts();
                    }
                    emit();
                });
            }
            {
                let gvfs = non_block_gvfs.clone();
                let emit = schedule_emit.clone();
                monitor.connect_mount_removed(move |_, _| {
                    if let Ok(mut guard) = gvfs.lock() {
                        *guard = mounts::collect_non_block_gio_mounts();
                    }
                    emit();
                });
            }
            {
                let gvfs = non_block_gvfs.clone();
                let emit = schedule_emit.clone();
                monitor.connect_mount_changed(move |_, _| {
                    if let Ok(mut guard) = gvfs.lock() {
                        *guard = mounts::collect_non_block_gio_mounts();
                    }
                    emit();
                });
            }

            let bus = gio::bus_get_sync(gio::BusType::System, gio::Cancellable::NONE).ok();
            let _subs = bus
                .as_ref()
                .map(|b| {
                    let emit = schedule_emit.clone();
                    mounts::subscribe_udisks_hotplug(b, move || emit())
                })
                .unwrap_or_default();

            if sh_thread.load(Ordering::SeqCst) {
                return;
            }
            // Push discovered GVfs mounts asynchronously once the overlay client
            // has armed event delivery, without blocking daemon startup.
            // SeqCst fence pairs with stdin's SeqCst arm before `_init_async_meta`
            // reads `non_block_gvfs` (Dekker ordering: initial GVfs mounts cannot
            // be missed by both `_init_async_meta` and `schedule_emit`).
            std::sync::atomic::fence(Ordering::SeqCst);
            if had_initial_gvfs && armed_thread.load(Ordering::SeqCst) {
                schedule_emit();
            }
            // Guard against quit() arriving right before main_loop.run() enters its loop.
            let sh_idle = sh_thread.clone();
            let ml_idle = ml_thread.clone();
            glib::idle_add_local_once(move || {
                if sh_idle.load(Ordering::SeqCst) {
                    ml_idle.quit();
                }
            });

            ml_thread.run();
            GLIB_DIR_WATCH_APPLY.with(|cell| {
                *cell.borrow_mut() = None;
            });
            for (_, sid) in pending_dir_emits.borrow_mut().drain() {
                sid.remove();
            }
            dir_monitors.borrow_mut().clear();
            drop(monitor);
        });
    });

    HotplugWatcherHandle {
        ctx,
        main_loop,
        shutdown,
        dir_watcher,
        thread: Some(jh),
    }
}

/// Runs the persistent newline-delimited JSON-RPC stdio bridge for the Alis Abyss Overlay.
/// Stdin dispatcher never blocks on filesystem I/O: interactive ops (`init`/`list`/`drives`)
/// run on a fast pool, heavy bulk ops run on an async pool, thumbnails use per-pane
/// cancellable workers, and instant control commands (`cancel_transfer`) run inline.
pub fn run_stdio_daemon() {
    let non_block_gvfs: SharedGvfsMounts = Arc::new(Mutex::new(Vec::new()));
    let async_events_armed = Arc::new(AtomicBool::new(false));
    let async_events_armed_stdin = async_events_armed.clone();
    let writer: SharedWriter = Arc::new(Mutex::new(BufWriter::new(io::stdout())));
    let hotplug_watcher = start_udisks_hotplug_watcher(
        writer.clone(),
        non_block_gvfs.clone(),
        async_events_armed.clone(),
    );
    let state = Arc::new(Mutex::new(DaemonState {
        config: AppConfig::load(),
        undo: Arc::new(Mutex::new(UndoManager::default())),
        undo_busy: Arc::new(AtomicBool::new(false)),
        active_search_cancel: None,
        active_props_dir_cancel: None,
        active_disk_usage_cancel: None,
        active_duplicates_cancel: None,
        active_transfers: HashMap::new(),
        next_transfer_id: 1,
        non_block_gvfs,
        async_events_armed,
        writer: Some(writer.clone()),
        dir_watcher: Some(hotplug_watcher.dir_watcher.clone()),
        active_path: None,
        secondary_path: None,
        pending_portals: HashMap::new(),
        doc_preview_slots: HashMap::new(),
    }));
    let thumb_pool = ThumbPool::start(writer.clone());
    let fast_pool = AsyncRpcPool::start("alis-files-fast", INTERACTIVE_RPC_WORKERS, state.clone(), writer.clone());
    let rpc_pool = AsyncRpcPool::start("alis-files-rpc", ASYNC_RPC_WORKERS, state.clone(), writer.clone());
    let doc_pool = AsyncRpcPool::start("alis-files-doc", 2, state.clone(), writer.clone());
    let mut socket_guard = start_unix_socket_listener(daemon_socket_path(), state.clone(), writer.clone());

    let stdin = io::stdin();
    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else {
            break;
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let mut req: RpcRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                send_error(&writer, 0, format!("Invalid JSON request: {e}"));
                continue;
            }
        };

        if req.cmd == "thumb" {
            thumb_pool.enqueue(req.id, req.params);
            continue;
        }

        if req.cmd == "list" {
            thumb_pool.cancel_pane(ThumbPane::from_params(&req.params));
        } else if matches!(
            req.cmd.as_str(),
            "unmount" | "safely_remove" | "repair_drive" | "check_drive"
        ) {
            thumb_pool.cancel_all();
        }

        // Instant non-blocking control commands execute inline on stdin
        if matches!(
            req.cmd.as_str(),
            "cancel_transfer"
                | "cancel_duplicates"
                | "cancel_disk_usage"
                | "cancel_doc_preview"
                | "watch"
                | "portal_respond"
                | "portal_check_paths"
        ) {
            let res = handle_command(&req.cmd, &req.params, &state);
            send_result(&writer, req.id, res);
            continue;
        }

        if req.cmd == "doc_preview_page" {
            let slot = req
                .params
                .get("slot")
                .and_then(|v| v.as_str())
                .unwrap_or("inspector")
                .to_string();
            let next_gen = if let Ok(mut st) = state.lock() {
                let prev_gen = if let Some((old_gen, old_flag)) = st.doc_preview_slots.get(&slot) {
                    old_flag.store(true, Ordering::Relaxed);
                    *old_gen
                } else {
                    0
                };
                let g = prev_gen.wrapping_add(1).max(1);
                st.doc_preview_slots
                    .insert(slot, (g, Arc::new(AtomicBool::new(false))));
                g
            } else {
                1
            };
            if let Some(obj) = req.params.as_object_mut() {
                obj.insert("_slot_gen".into(), json!(next_gen));
            } else {
                req.params = json!({ "_slot_gen": next_gen });
            }
        }

        let doc_cmds = matches!(req.cmd.as_str(), "pdf_info" | "pdf_page" | "doc_preview_page");
        let heavy_cmds = matches!(
            req.cmd.as_str(),
            "git_status"
                | "search"
                | "mkdir"
                | "mkfile"
                | "create"
                | "rename"
                | "copy"
                | "move"
                | "trash"
                | "restore"
                | "delete_permanent"
                | "empty_trash"
                | "undo"
                | "redo"
                | "compress"
                | "extract"
                | "disk_usage"
                | "bulk_rename_preview"
                | "bulk_rename_apply"
                | "batch_move"
                | "find_duplicates"
                | "mount"
                | "connect_server"
                | "unmount"
                | "safely_remove"
                | "repair_drive"
                | "check_drive"
                | "alis_action"
                | "read_text_preview"
                | "properties"
                | "properties_dir_size"
                | "checksum"
                | "set_permissions"
                | "set_default_app"
                | "paste_clipboard_file"
                | "clipboard_get"
                | "clipboard_set"
                | "folder_has_audio"
        );

        if doc_cmds {
            doc_pool.enqueue(req.id, req.cmd, req.params);
        } else if heavy_cmds {
            rpc_pool.enqueue(req.id, req.cmd, req.params);
        } else {
            let spawn_async_init_meta = req.cmd == "init"
                && req
                    .params
                    .get("async_meta")
                    .and_then(|v| v.as_bool())
                    .unwrap_or(false);
            if spawn_async_init_meta {
                // Arm BEFORE enqueuing `_init_async_meta` so GVfs hotplug discovery
                // cannot race past `_init_async_meta`'s snapshot without emitting.
                async_events_armed_stdin.store(true, Ordering::SeqCst);
            }
            // Fast interactive commands (`init`, `list`, `drives`, `sync_config`, `save_config`,
            // `save_session`, `bookmark_*`, `open`, `execute*`, `check_conflicts`, `list_open_with`,
            // `open_with`, `create_symlink`, `resolve_symlink`, `clipboard_*`, `pdf_info`) never block stdin!
            fast_pool.enqueue(req.id, req.cmd, req.params);
            if spawn_async_init_meta {
                fast_pool.enqueue(0, "_init_async_meta".to_string(), Value::Null);
            }
        }
    }
    cancel_background_scans(&state);
    if let Ok(mut st) = state.lock() {
        for flag in st.active_transfers.values() {
            flag.store(true, Ordering::SeqCst);
        }
        for (_, flag) in st.doc_preview_slots.values() {
            flag.store(true, Ordering::Relaxed);
        }
        for (_, pending) in st.pending_portals.drain() {
            let _ = pending
                .tx
                .send(json!({ "response": crate::portal::RESPONSE_CANCELLED }));
        }
    }
    drop(socket_guard.take());
    fast_pool.shutdown();
    doc_pool.shutdown();
    rpc_pool.shutdown();
    thumb_pool.shutdown();
    hotplug_watcher.stop();
}

fn send_result(writer: &SharedWriter, id: u64, res: Result<Value, String>) {
    match res {
        Ok(data) => send_json(
            writer,
            &json!({
                "id": id,
                "ok": true,
                "data": data,
            }),
        ),
        Err(err) => send_error(writer, id, err),
    }
}

fn send_error(writer: &SharedWriter, id: u64, err: String) {
    send_json(
        writer,
        &json!({
            "id": id,
            "ok": false,
            "error": err,
        }),
    );
}

fn send_json(writer: &SharedWriter, val: &Value) {
    if let Ok(mut guard) = writer.lock() {
        let _ = serde_json::to_writer(&mut *guard, val);
        let _ = guard.write_all(b"\n");
        let _ = guard.flush();
    }
}

struct UndoBusyReset(Arc<AtomicBool>);
impl Drop for UndoBusyReset {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Release);
    }
}

struct ActiveTransferGuard {
    state: SharedDaemon,
    job_id: u64,
}
impl Drop for ActiveTransferGuard {
    fn drop(&mut self) {
        if let Ok(mut st) = self.state.lock() {
            st.active_transfers.remove(&self.job_id);
        }
    }
}

fn push_undo(state: &SharedDaemon, action: UndoAction) {
    let undo_arc = match state.lock() {
        Ok(st) => st.undo.clone(),
        Err(_) => return,
    };
    if let Ok(mut u) = undo_arc.lock() {
        u.push(action);
    }
}

fn handle_command(cmd: &str, params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    match cmd {
        "init" => cmd_init(params, state),
        "list" => cmd_list(params, state),
        "get_state" => {
            let (active_path, secondary_path) = {
                let st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
                (st.active_path.clone(), st.secondary_path.clone())
            };
            let resolved_active = active_path.unwrap_or_else(|| home_dir().to_string_lossy().to_string());
            let split_active = secondary_path.as_deref().is_some_and(|p| !p.is_empty());
            Ok(json!({
                "activePath": resolved_active,
                "selectedPaths": [],
                "splitActive": split_active,
                "secondaryPath": secondary_path.unwrap_or_default(),
                "pid": std::process::id(),
                "via": "socket",
            }))
        }
        "watch" => {
            let pane = opt_str(params, "pane").unwrap_or_else(|| "primary".into());
            let dir = opt_nonempty_str(params, "path").map(|p| expand_path(&p));
            let watcher = {
                if let Ok(mut st) = state.lock() {
                    let dir_str = dir.as_ref().map(|p| p.to_string_lossy().to_string());
                    if pane == "secondary" {
                        st.secondary_path = dir_str;
                    } else if let Some(s) = dir_str {
                        st.active_path = Some(s);
                    }
                    st.dir_watcher.clone()
                } else {
                    None
                }
            };
            if let Some(cb) = watcher {
                cb(&pane, dir.clone());
            }
            Ok(json!({
                "pane": pane,
                "watching": dir.map(|p| p.to_string_lossy().to_string()),
            }))
        }
        "resolve_reopen_tab" => {
            let mut stack: Vec<String> = params
                .get("paths")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| v.as_str())
                        .map(|s| s.trim().to_string())
                        .filter(|s| !s.is_empty())
                        .collect()
                })
                .unwrap_or_default();
            let mut found = String::new();
            while let Some(candidate) = stack.pop() {
                let p = expand_path(&candidate);
                if p.is_dir() || is_trash_dir(&p) {
                    found = p.to_string_lossy().to_string();
                    break;
                }
            }
            Ok(json!({
                "path": found,
                "remaining": stack,
            }))
        }
        "portal_respond" => {
            let request_id = req_str(params, "request_id")?;
            let response = params
                .get("response")
                .and_then(|v| v.as_u64())
                .unwrap_or(u64::from(crate::portal::RESPONSE_CANCELLED))
                as u32;
            let pending = {
                let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
                st.pending_portals.remove(&request_id)
            };
            let Some(pending) = pending else {
                return Ok(json!({ "delivered": false }));
            };
            let reply_json = if response == crate::portal::RESPONSE_OK {
                let path_strs: Vec<String> = params
                    .get("paths")
                    .and_then(|v| v.as_array())
                    .map(|arr| {
                        arr.iter()
                            .filter_map(|v| v.as_str())
                            .filter(|s| !s.trim().is_empty())
                            .map(|s| s.to_string())
                            .collect()
                    })
                    .unwrap_or_default();
                let path_bufs: Vec<PathBuf> = path_strs.iter().map(PathBuf::from).collect();
                let uris = crate::portal::paths_to_file_uris(&path_bufs);
                let writable = if pending.kind == "open_file" && !path_bufs.is_empty() {
                    Some(
                        path_bufs
                            .iter()
                            .all(|p| crate::portal::is_path_writable(p)),
                    )
                } else {
                    None
                };
                json!({
                    "response": crate::portal::RESPONSE_OK,
                    "uris": uris,
                    "writable": writable,
                    "current_filter": params.get("current_filter").cloned().unwrap_or(Value::Null),
                    "choices": params.get("choices").cloned().unwrap_or(Value::Null),
                })
            } else {
                json!({ "response": response })
            };
            let sent = pending.tx.send(reply_json).is_ok();
            Ok(json!({ "delivered": sent }))
        }
        "portal_cancel" => {
            let request_id = req_str(params, "request_id")?;
            let (pending, writer_opt) = {
                let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
                (st.pending_portals.remove(&request_id), st.writer.clone())
            };
            let cancelled = pending.is_some();
            if let Some(p) = pending {
                let _ = p
                    .tx
                    .send(json!({ "response": crate::portal::RESPONSE_OTHER }));
            }
            if let Some(wr) = writer_opt {
                send_json(
                    &wr,
                    &json!({
                        "event": "portal_cancel",
                        "data": { "request_id": request_id }
                    }),
                );
            }
            Ok(json!({ "cancelled": cancelled }))
        }
        "portal_check_paths" => {
            let dir = PathBuf::from(req_str(params, "dir")?);
            let names: Vec<String> = params
                .get("names")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| v.as_str())
                        .map(|s| s.to_string())
                        .collect()
                })
                .unwrap_or_default();
            let single_file = params
                .get("single_file")
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            if single_file {
                let raw = names.first().map(|s| s.as_str()).unwrap_or("");
                if raw.trim().is_empty()
                    || raw == "."
                    || raw == ".."
                    || raw.contains('/')
                    || raw.contains('\0')
                    || raw.contains('\r')
                    || raw.contains('\n')
                    || raw.len() > 255
                {
                    return Err("Invalid file name".into());
                }
                let target = dir.join(raw);
                let is_dir = target.is_dir();
                let exists = !is_dir && (target.exists() || target.symlink_metadata().is_ok());
                Ok(json!({
                    "targets": [target.to_string_lossy()],
                    "is_dir": is_dir,
                    "existing": if exists { vec![raw] } else { Vec::<&str>::new() },
                }))
            } else {
                let targets = crate::portal::resolve_save_files_targets(&dir, &names);
                let existing: Vec<String> = targets
                    .iter()
                    .filter(|t| t.exists() || t.symlink_metadata().is_ok())
                    .filter_map(|t| t.file_name().map(|n| n.to_string_lossy().to_string()))
                    .collect();
                let target_strs: Vec<String> =
                    targets.iter().map(|t| t.to_string_lossy().to_string()).collect();
                Ok(json!({
                    "targets": target_strs,
                    "is_dir": false,
                    "existing": existing,
                }))
            }
        }
        "cancel_transfer" => {
            let job_id = params.get("job_id").and_then(|v| v.as_u64());
            let mut cancelled = 0usize;
            if let Ok(st) = state.lock() {
                if let Some(id) = job_id {
                    if let Some(flag) = st.active_transfers.get(&id) {
                        flag.store(true, Ordering::Relaxed);
                        cancelled = 1;
                    }
                } else {
                    for flag in st.active_transfers.values() {
                        flag.store(true, Ordering::Relaxed);
                        cancelled += 1;
                    }
                }
            }
            Ok(json!({ "cancelled": cancelled }))
        }
        "cancel_duplicates" => {
            let mut cancelled = false;
            if let Ok(mut st) = state.lock()
                && let Some(flag) = st.active_duplicates_cancel.take()
            {
                flag.store(true, Ordering::Relaxed);
                cancelled = true;
            }
            Ok(json!({ "cancelled": cancelled }))
        }
        "cancel_disk_usage" => {
            let mut cancelled = false;
            if let Ok(mut st) = state.lock()
                && let Some(flag) = st.active_disk_usage_cancel.take()
            {
                flag.store(true, Ordering::Relaxed);
                cancelled = true;
            }
            Ok(json!({ "cancelled": cancelled }))
        }
        "check_conflicts" => cmd_check_conflicts(params),
        "folder_has_audio" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let has_audio = crate::model::folder_contains_audio(&p);
            Ok(json!({
                "path": p.to_string_lossy(),
                "has_audio": has_audio,
            }))
        }
        "git_status" => cmd_git_status(params),
        "search" => cmd_search(params, state),
        "thumb" => cmd_thumb(params),
        "pdf_info" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let pages = thumbnails::pdf_page_count(&p).unwrap_or(1);
            Ok(json!({
                "path": p.to_string_lossy(),
                "pages": pages,
            }))
        }
        "pdf_page" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let page = params.get("page").and_then(|v| v.as_u64()).unwrap_or(1).max(1) as u32;
            let size = params
                .get("size")
                .and_then(|v| v.as_i64())
                .unwrap_or(1200)
                .clamp(120, 2048) as i32;
            let rendered = thumbnails::render_pdf_page(&p, page, size);
            Ok(json!({
                "path": p.to_string_lossy(),
                "page": page,
                "thumb_path": rendered.map(|rp| rp.to_string_lossy().to_string()),
            }))
        }
        "cancel_doc_preview" => {
            let slot = opt_str(params, "slot").unwrap_or_else(|| "inspector".into());
            if let Ok(mut st) = state.lock() {
                if slot == "all" {
                    for (_, (slot_gen, flag)) in st.doc_preview_slots.iter_mut() {
                        flag.store(true, Ordering::Relaxed);
                        *slot_gen = slot_gen.wrapping_add(1).max(1);
                    }
                } else if let Some((slot_gen, flag)) = st.doc_preview_slots.get_mut(&slot) {
                    flag.store(true, Ordering::Relaxed);
                    *slot_gen = slot_gen.wrapping_add(1).max(1);
                }
            }
            Ok(json!({ "ok": true }))
        }
        "doc_preview_page" => cmd_doc_preview_page(params, state),
        "clipboard_set" => {
            if params.get("clear").and_then(|v| v.as_bool()) == Some(true) {
                alis_actions::clipboard_clear()?;
                Ok(json!({ "ok": true, "cleared": true }))
            } else if let Some(text) = opt_str(params, "text") {
                alis_actions::clipboard_set_text(&text)?;
                Ok(json!({ "ok": true }))
            } else {
                let paths = req_paths(params, "paths")?;
                let is_cut = params
                    .get("is_cut")
                    .and_then(|v| v.as_bool())
                    .unwrap_or(false);
                alis_actions::clipboard_set_files(&paths, is_cut)?;
                Ok(json!({ "count": paths.len(), "is_cut": is_cut }))
            }
        }
        "clipboard_get" => {
            let (paths, is_cut) = alis_actions::clipboard_read_files().unwrap_or_default();
            let list: Vec<String> = paths
                .into_iter()
                .map(|p| p.to_string_lossy().to_string())
                .collect();
            Ok(json!({ "paths": list, "is_cut": is_cut }))
        }
        "paste_clipboard_file" => {
            let dir = expand_path(&req_str(params, "dir")?);
            let (created, msg) = alis_actions::paste_clipboard_as_file(&dir)?;
            push_undo(
                state,
                UndoAction::Created {
                    label: msg.clone(),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "message": msg,
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "list_open_with" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let apps = properties::list_apps_for_path(&p);
            Ok(json!({
                "path": p.to_string_lossy(),
                "apps": apps,
            }))
        }
        "open_with" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let app_id = req_str(params, "app_id")?;
            let msg = properties::launch_with_app(&p, &app_id)?;
            Ok(json!({
                "opened": p.to_string_lossy(),
                "app_id": app_id,
                "message": msg,
            }))
        }
        "create_symlink" => {
            let target = PathBuf::from(req_str(params, "target")?);
            let dest_dir = expand_path(&req_str(params, "dest_dir")?);
            let name = opt_nonempty_str(params, "name");
            let created = create_symlink(&target, &dest_dir, name.as_deref())?;
            let link_name = created
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            let msg = format!("Created symlink '{link_name}'");
            push_undo(
                state,
                UndoAction::Created {
                    label: msg.clone(),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "message": msg,
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "resolve_symlink" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let resolved = resolve_symlink_target(&p)?;
            let is_dir = resolved.is_dir();
            let parent = resolved
                .parent()
                .map(|pp| pp.to_string_lossy().to_string())
                .unwrap_or_else(|| "/".into());
            Ok(json!({
                "target": resolved.to_string_lossy(),
                "parent": parent,
                "is_dir": is_dir,
            }))
        }
        "drives" => Ok(json!({ "drives": list_drives_json_from_state(state) })),
        "mount" => {
            let dev = req_str(params, "block_device")?;
            let mp = mounts::mount_volume(&dev)?;
            Ok(json!({
                "mount_point": mp.to_string_lossy(),
                "drives": list_drives_json_from_state(state),
            }))
        }
        "connect_server" => {
            let uri = req_str(params, "uri")?;
            let mp = mounts::mount_network_uri(&uri)?;
            Ok(json!({
                "mount_point": mp.to_string_lossy(),
                "message": format!("Connected to {}", mp.display()),
                "drives": list_drives_json_from_state(state),
            }))
        }
        "unmount" => {
            let mp = PathBuf::from(req_str(params, "mount_point")?);
            let dev = opt_nonempty_str(params, "block_device");
            cancel_background_scans(state);
            let msg = mounts::unmount_volume(&mp, dev.as_deref())?;
            Ok(json!({ "message": msg, "drives": list_drives_json_from_state(state) }))
        }
        "safely_remove" => {
            let dev = req_str(params, "block_device")?;
            let name = opt_nonempty_str(params, "name");
            cancel_background_scans(state);
            let msg = mounts::safely_remove_drive(&dev, name.as_deref())?;
            Ok(json!({ "message": msg, "drives": list_drives_json_from_state(state) }))
        }
        "repair_drive" => {
            let dev = req_str(params, "block_device")?;
            let name = opt_nonempty_str(params, "name");
            let expected_uuid = opt_nonempty_str(params, "expected_uuid");
            let expected_fs_type = opt_nonempty_str(params, "expected_fs_type");
            cancel_background_scans(state);
            let msg = mounts::repair_filesystem(
                &dev,
                name.as_deref(),
                expected_uuid.as_deref(),
                expected_fs_type.as_deref(),
            )?;
            Ok(json!({
                "repaired": true,
                "message": msg,
                "drives": list_drives_json_from_state(state),
            }))
        }
        "check_drive" => {
            let dev = req_str(params, "block_device")?;
            let name = opt_nonempty_str(params, "name");
            let expected_uuid = opt_nonempty_str(params, "expected_uuid");
            let expected_fs_type = opt_nonempty_str(params, "expected_fs_type");
            cancel_background_scans(state);
            let res = mounts::check_filesystem(
                &dev,
                name.as_deref(),
                expected_uuid.as_deref(),
                expected_fs_type.as_deref(),
            )?;
            Ok(json!({
                "consistent": res.consistent,
                "message": res.message,
                "drives": list_drives_json_from_state(state),
            }))
        }
        "open" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let entry = FileEntry::from_path(p.clone())
                .map_err(|e| format!("Cannot inspect '{}': {e}", p.display()))?;
            if entry.is_broken_symlink {
                return Err(format!("Broken symbolic link: {}", entry.name));
            }
            alis_actions::open_with_default_app(&p)?;
            Ok(json!({ "opened": p.to_string_lossy() }))
        }
        "execute" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let entry = FileEntry::from_path(p.clone())
                .map_err(|e| format!("Cannot inspect '{}': {e}", p.display()))?;
            if entry.is_broken_symlink {
                return Err(format!("Broken symbolic link: {}", entry.name));
            }
            let msg = alis_actions::execute_file(&p)?;
            Ok(json!({ "executed": p.to_string_lossy(), "message": msg }))
        }
        "execute_in_terminal" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let entry = FileEntry::from_path(p.clone())
                .map_err(|e| format!("Cannot inspect '{}': {e}", p.display()))?;
            if entry.is_broken_symlink {
                return Err(format!("Broken symbolic link: {}", entry.name));
            }
            let msg = alis_actions::execute_in_terminal(&p)?;
            Ok(json!({ "executed": p.to_string_lossy(), "message": msg }))
        }
        "open_window" => {
            let path = opt_str(params, "path");
            let select_path = opt_str(params, "select_path");
            let exe = std::env::current_exe()
                .map_err(|e| format!("Could not resolve alis-files binary: {e}"))?;
            let mut raw_args: Vec<std::ffi::OsString> = vec![std::ffi::OsString::from("--new")];
            if let Some(sel) = select_path {
                raw_args.push(std::ffi::OsString::from("--select"));
                raw_args.push(std::ffi::OsString::from(sel));
            } else if let Some(p) = path {
                raw_args.push(std::ffi::OsString::from(p));
            }
            let arg_refs: Vec<&std::ffi::OsStr> =
                raw_args.iter().map(std::ffi::OsString::as_os_str).collect();
            let command = alis_actions::scoped_detached_command(
                exe.as_os_str(),
                &arg_refs,
                "Alis Files Window",
            );
            alis_actions::spawn_detached_reaped(command)
                .map_err(|e| format!("Failed launching Alis Files window: {e}"))?;
            Ok(json!({ "launched": true }))
        }
        "mkdir" => {
            let dir = PathBuf::from(req_str(params, "dir")?);
            let name = req_str(params, "name")?;
            let created = create_folder(&dir, &name)?;
            push_undo(
                state,
                UndoAction::Created {
                    label: format!("Create folder '{name}'"),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "message": format!("Created folder '{name}'"),
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "mkfile" => {
            let dir = PathBuf::from(req_str(params, "dir")?);
            let name = req_str(params, "name")?;
            let created = create_file(&dir, &name)?;
            push_undo(
                state,
                UndoAction::Created {
                    label: format!("Create file '{name}'"),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "message": format!("Created '{name}'"),
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "create" => {
            let dir = PathBuf::from(req_str(params, "dir")?);
            let name = req_str(params, "name")?;
            let (created, is_dir) = create_entry_yazi(&dir, &name)?;
            let clean = name.trim().trim_end_matches('/');
            let msg = if is_dir {
                format!("Created folder '{clean}'")
            } else {
                format!("Created '{clean}'")
            };
            push_undo(
                state,
                UndoAction::Created {
                    label: msg.clone(),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "is_dir": is_dir,
                "message": msg,
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "rename" => {
            let path = PathBuf::from(req_str(params, "path")?);
            let new_name = req_str(params, "new_name")?;
            let old_name = path
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            let dest = rename_single(&path, &new_name)?;
            if dest != path {
                push_undo(
                    state,
                    UndoAction::Moved {
                        label: format!("Rename '{old_name}'"),
                        pairs: vec![(path.clone(), dest.clone())],
                    },
                );
            }
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "path": dest.to_string_lossy(),
                "message": format!("Renamed to '{new_name}'"),
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "copy" | "move" => cmd_transfer(cmd == "move", params, state),
        "trash" => cmd_trash(params, state),
        "restore" => {
            let paths = req_paths(params, "paths")?;
            let mut restored_paths: Vec<PathBuf> = Vec::new();
            let mut errors: Vec<String> = Vec::new();
            for p in paths {
                match restore_from_trash(&p) {
                    Ok(target) => restored_paths.push(target),
                    Err(e) => errors.push(e),
                }
            }
            if restored_paths.is_empty() && !errors.is_empty() {
                return Err(errors.join("; "));
            }
            if !restored_paths.is_empty() {
                push_undo(
                    state,
                    UndoAction::Created {
                        label: format!("Restore {} item(s)", restored_paths.len()),
                        paths: restored_paths.clone(),
                    },
                );
            }
            let restored: Vec<String> = restored_paths
                .iter()
                .map(|p| p.to_string_lossy().to_string())
                .collect();
            let (can_undo, can_redo) = undo_flags(state);
            let msg = if errors.is_empty() {
                format!("Restored {} item(s)", restored.len())
            } else {
                format!(
                    "Restored {} item(s) ({} failed: {})",
                    restored.len(),
                    errors.len(),
                    errors[0]
                )
            };
            Ok(json!({
                "restored": restored,
                "errors": errors,
                "message": msg,
                "trash_count": count_trash_items(),
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "delete_permanent" => {
            let paths = req_paths(params, "paths")?;
            let outcome = remove_permanent_batch_partial(&paths)?;
            cleanup_trash_info_for_deleted(&outcome.deleted);
            if outcome.deleted.is_empty() && !outcome.failed.is_empty() {
                return Err(format!("Delete failed: {}", outcome.failed[0].1));
            }
            let errors: Vec<String> = outcome.failed.into_iter().map(|(_, msg)| msg).collect();
            let msg = if errors.is_empty() {
                format!("Permanently deleted {} item(s)", outcome.deleted.len())
            } else {
                format!(
                    "Deleted {} item(s) ({} failed: {})",
                    outcome.deleted.len(),
                    errors.len(),
                    errors[0]
                )
            };
            Ok(json!({
                "deleted": outcome.deleted.len(),
                "failed": errors.len(),
                "errors": errors,
                "is_error": !errors.is_empty(),
                "message": msg,
                "trash_count": count_trash_items(),
            }))
        }
        "empty_trash" => {
            let outcome = empty_trash_partial();
            if outcome.deleted == 0 && !outcome.failed.is_empty() {
                return Err(format!("Empty Trash failed: {}", outcome.failed[0].1));
            }
            let errors: Vec<String> = outcome.failed.into_iter().map(|(_, msg)| msg).collect();
            let msg = if errors.is_empty() {
                format!("Emptied {} item(s) from Trash", outcome.deleted)
            } else {
                format!(
                    "Emptied {} item(s) from Trash ({} failed: {})",
                    outcome.deleted,
                    errors.len(),
                    errors[0]
                )
            };
            Ok(json!({
                "deleted": outcome.deleted,
                "failed": errors.len(),
                "errors": errors,
                "is_error": !errors.is_empty(),
                "message": msg,
                "trash_count": count_trash_items(),
            }))
        }
        "undo" | "redo" => {
            let is_undo = cmd == "undo";
            let (undo_arc, busy_arc) = {
                let st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
                (st.undo.clone(), st.undo_busy.clone())
            };
            if busy_arc
                .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
                .is_err()
            {
                return Err("An undo/redo operation is already in progress".into());
            }
            let _busy_guard = UndoBusyReset(busy_arc);
            let msg = {
                let mut u = undo_arc.lock().map_err(|_| "Undo lock poisoned".to_string())?;
                if is_undo { u.undo()? } else { u.redo()? }
            };
            let (can_undo, can_redo) = {
                let u = undo_arc.lock().map_err(|_| "Undo lock poisoned".to_string())?;
                (u.can_undo(), u.can_redo())
            };
            let fallback = if is_undo {
                "Nothing to undo"
            } else {
                "Nothing to redo"
            };
            Ok(json!({
                "message": msg.unwrap_or_else(|| fallback.into()),
                "can_undo": can_undo,
                "can_redo": can_redo,
                "trash_count": count_trash_items(),
            }))
        }
        "compress" => {
            let sources = req_paths(params, "paths")?;
            let dest_dir = PathBuf::from(req_str(params, "dest_dir")?);
            let name = req_str(params, "name")?;
            let fmt = match opt_str(params, "format").as_deref() {
                Some("tar.gz") => ArchiveFormat::TarGz,
                Some("tar.zst") => ArchiveFormat::TarZst,
                Some("tar.xz") => ArchiveFormat::TarXz,
                Some("7z") => ArchiveFormat::SevenZ,
                _ => ArchiveFormat::Zip,
            };
            let password = opt_nonempty_str(params, "password");
            let out = archive::compress_with_password(
                &sources,
                &dest_dir,
                &name,
                fmt,
                password.as_deref(),
            )?;
            push_undo(
                state,
                UndoAction::Created {
                    label: "Create archive".into(),
                    paths: vec![out.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "archive": out.to_string_lossy(),
                "message": if password.is_some() { "Encrypted archive created" } else { "Archive created" },
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "extract" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let into_sub = params
                .get("into_subfolder")
                .and_then(|v| v.as_bool())
                .unwrap_or(true);
            let password = opt_nonempty_str(params, "password");
            let out = archive::extract_with_password(&p, into_sub, password.as_deref())?;
            if into_sub {
                push_undo(
                    state,
                    UndoAction::Created {
                        label: "Extract archive".into(),
                        paths: vec![out.clone()],
                    },
                );
            }
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "target": out.to_string_lossy(),
                "message": format!("Extracted to {}", out.display()),
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "disk_usage" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let cancel = Arc::new(AtomicBool::new(false));
            if let Ok(mut st) = state.lock()
                && let Some(prev) = st.active_disk_usage_cancel.replace(cancel.clone())
            {
                prev.store(true, Ordering::Relaxed);
            }
            let report = disk_usage::analyze_directory(&p, &cancel);
            let children: Vec<Value> = report
                .children
                .into_iter()
                .take(80)
                .map(|c| {
                    json!({
                        "name": c.name,
                        "path": c.path.to_string_lossy(),
                        "is_dir": c.is_dir,
                        "bytes": c.bytes,
                        "size_label": format_size(c.bytes),
                        "item_count": c.item_count,
                    })
                })
                .collect();
            Ok(json!({
                "total_bytes": report.total_bytes,
                "total_label": format_size(report.total_bytes),
                "total_items": report.total_items,
                "cancelled": cancel.load(Ordering::Relaxed),
                "children": children,
            }))
        }
        "bulk_rename_preview" => cmd_bulk_rename(false, params, state),
        "bulk_rename_apply" => cmd_bulk_rename(true, params, state),
        "batch_move" => cmd_batch_move(params, state),
        "find_duplicates" => cmd_find_duplicates(params, state),
        "alis_action" => cmd_alis_action(params, state),
        "sync_config" => cmd_sync_config(state),
        "save_session" => cmd_save_session(params, state),
        "bookmark_add" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let fresh = AppConfig::load_from(&config_path());
            let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
            st.config = fresh;
            let added = st.config.add_bookmark(&p);
            let _ = st.config.save();
            Ok(json!({ "added": added, "bookmarks": bookmarks_json(&st.config) }))
        }
        "bookmark_remove" => {
            let p = req_str(params, "path")?;
            let fresh = AppConfig::load_from(&config_path());
            let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
            st.config = fresh;
            let removed = st.config.remove_bookmark(&p);
            let _ = st.config.save();
            Ok(json!({ "removed": removed, "bookmarks": bookmarks_json(&st.config) }))
        }
        "save_config" => cmd_save_config(params, state),
        "read_text_preview" => cmd_read_text_preview(params),
        "properties" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let git_status = opt_str(params, "git_status");
            let props = properties::inspect_item(&p, git_status)?;
            Ok(json!({ "properties": props }))
        }
        "properties_dir_size" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let cancel = Arc::new(AtomicBool::new(false));
            if let Ok(mut st) = state.lock()
                && let Some(prev) = st.active_props_dir_cancel.replace(cancel.clone())
            {
                prev.store(true, Ordering::Relaxed);
            }
            let (size, size_on_disk, item_count) =
                disk_usage::dir_size_and_disk_recursive(&p, &cancel);
            let cancelled = cancel.load(Ordering::Relaxed);
            Ok(json!({
                "path": p.to_string_lossy(),
                "size": size,
                "size_label": format_size(size),
                "size_on_disk": size_on_disk,
                "size_on_disk_label": format_size(size_on_disk),
                "item_count": item_count,
                "cancelled": cancelled,
            }))
        }
        "checksum" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let algo = req_str(params, "algo")?;
            let digest = properties::compute_checksum(&p, &algo)?;
            Ok(json!({ "path": p.to_string_lossy(), "algo": algo, "digest": digest }))
        }
        "set_permissions" => {
            let p = PathBuf::from(req_str(params, "path")?);
            let mode = params
                .get("mode")
                .and_then(|v| v.as_u64())
                .ok_or_else(|| "Missing numeric parameter 'mode'".to_string())?;
            let props = properties::set_mode(&p, mode as u32)?;
            Ok(json!({
                "properties": props,
                "message": format!("Permissions updated ({})", props.permissions_label),
            }))
        }
        "set_default_app" => {
            let mime = req_str(params, "mime_type")?;
            let app_id = req_str(params, "app_id")?;
            properties::set_default_app(&mime, &app_id)?;
            Ok(json!({
                "mime_type": mime,
                "app_id": app_id,
                "message": "Default application updated",
            }))
        }
        other => Err(format!("Unknown daemon command: {other}")),
    }
}

fn resolve_initial_list_path(params: &Value, cfg: &AppConfig, home: &Path) -> String {
    if let Some(explicit) = opt_nonempty_str(params, "path") {
        return explicit;
    }
    let sess = &cfg.session;
    if !sess.tab_entries.is_empty() {
        let idx = sess.active_tab.min(sess.tab_entries.len() - 1);
        let p = sess.tab_entries[idx].path.trim();
        if !p.is_empty() {
            return p.to_string();
        }
    } else if !sess.tabs.is_empty() {
        let idx = sess.active_tab.min(sess.tabs.len() - 1);
        let p = sess.tabs[idx].trim();
        if !p.is_empty() {
            return p.to_string();
        }
    }
    home.to_string_lossy().to_string()
}

fn cmd_init(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let async_meta = params
        .get("async_meta")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let include_initial_list = params
        .get("include_initial_list")
        .and_then(|v| v.as_bool())
        .unwrap_or(false)
        || opt_nonempty_str(params, "path").is_some();

    let fresh_cfg = AppConfig::load_from(&config_path());
    let home = home_dir();
    let trash = trash_files_dir();
    let places = build_places_json(&home, &trash);
    let initial_target = if include_initial_list {
        Some(resolve_initial_list_path(params, &fresh_cfg, &home))
    } else {
        None
    };

    let (cfg_json, bookmarks_val, recent_val) = {
        let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
        st.config = fresh_cfg;
        if async_meta {
            st.async_events_armed.store(true, Ordering::SeqCst);
        }
        let cfg_val = serde_json::to_value(&st.config).unwrap_or_else(|_| json!({}));
        let bm = bookmarks_json(&st.config);
        let rec = json!(st.config.recent_folders);
        (cfg_val, bm, rec)
    };
    let (can_undo, can_redo) = undo_flags(state);

    let initial_list = initial_target.and_then(|target| {
        let lp = json!({
            "path": target,
            "pane": "primary",
            "watch": true,
            "skip_trash_count": async_meta,
        });
        cmd_list(&lp, state).ok()
    });

    let (drives, trash_count) = if async_meta {
        (Vec::new(), Value::Null)
    } else {
        (list_drives_json_from_state(state), json!(count_trash_items()))
    };

    let mut resp = json!({
        "home": home.to_string_lossy(),
        "trash": trash.to_string_lossy(),
        "places": places,
        "bookmarks": bookmarks_val,
        "drives": drives,
        "config": cfg_json,
        "recent": recent_val,
        "trash_count": trash_count,
        "can_undo": can_undo,
        "can_redo": can_redo,
    });
    if let Some(list_val) = initial_list
        && let Some(obj) = resp.as_object_mut()
    {
        obj.insert("initial_list".to_string(), list_val);
    }
    Ok(resp)
}

fn cmd_list(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let raw_path = opt_str(params, "path").unwrap_or_else(|| home_dir().to_string_lossy().to_string());
    let mut dir = expand_path(&raw_path);
    let mut recovered_from: Option<String> = None;

    if is_trash_dir(&dir) {
        let _ = fs::create_dir_all(&dir);
    } else if !dir.is_dir() {
        recovered_from = Some(dir.to_string_lossy().to_string());
        dir = dir
            .ancestors()
            .find(|p| p.is_dir())
            .map(Path::to_path_buf)
            .unwrap_or_else(home_dir);
    }

    let (show_hidden, sort_field, sort_order, dirs_first, dir_watcher) = {
        let st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
        let show = params
            .get("show_hidden")
            .and_then(|v| v.as_bool())
            .unwrap_or(st.config.show_hidden);
        let sf = match opt_str(params, "sort_field").as_deref() {
            Some("size") => SortField::Size,
            Some("modified") => SortField::Modified,
            Some("kind") => SortField::Kind,
            Some("name") => SortField::Name,
            _ => st.config.sort_field,
        };
        let so = match opt_str(params, "sort_order").as_deref() {
            Some("desc") => SortOrder::Desc,
            Some("asc") => SortOrder::Asc,
            _ => st.config.sort_order,
        };
        let df = params
            .get("dirs_first")
            .and_then(|v| v.as_bool())
            .unwrap_or(st.config.directories_first);
        (show, sf, so, df, st.dir_watcher.clone())
    };

    if params.get("watch").and_then(|v| v.as_bool()).unwrap_or(true)
        && let Some(cb) = dir_watcher
    {
        let pane = opt_str(params, "pane").unwrap_or_else(|| "primary".into());
        cb(&pane, Some(dir.clone()));
    }

    let mut items = read_directory(&dir, show_hidden)
        .map_err(|e| format!("Cannot open {}: {e}", dir.display()))?;

    if let Some(filter) = opt_str(params, "filter") {
        let q = filter.trim().to_lowercase();
        if !q.is_empty() {
            items.retain(|e| e.name.to_lowercase().contains(&q));
        }
    }
    apply_portal_filter_params(&mut items, params);

    sort_entries(&mut items, sort_field, sort_order, dirs_first);

    {
        let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
        if !is_trash_dir(&dir) {
            st.config.push_recent(&dir);
        }
        let pane = opt_str(params, "pane").unwrap_or_else(|| "primary".into());
        let dir_str = dir.to_string_lossy().to_string();
        if pane == "secondary" {
            st.secondary_path = Some(dir_str);
        } else {
            st.active_path = Some(dir_str);
        }
    }
    let (can_undo, can_redo) = undo_flags(state);

    let (total_bytes, used_bytes) = mounts::filesystem_space(&dir);
    let free_bytes = total_bytes.saturating_sub(used_bytes);
    let entries_json: Vec<Value> = items.iter().map(entry_to_json).collect();
    let dir_entry = FileEntry::from_path(dir.clone())
        .ok()
        .map(|e| entry_to_json(&e));

    let skip_trash_count = params
        .get("skip_trash_count")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let trash_count_val = if skip_trash_count {
        Value::Null
    } else {
        json!(count_trash_items())
    };

    Ok(json!({
        "path": dir.to_string_lossy(),
        "parent": dir.parent().map(|p| p.to_string_lossy().to_string()),
        "is_trash": is_trash_dir(&dir),
        "recovered_from": recovered_from,
        "dir_entry": dir_entry,
        "entries": entries_json,
        "total_bytes": total_bytes,
        "free_bytes": free_bytes,
        "free_label": format_size(free_bytes),
        "trash_count": trash_count_val,
        "can_undo": can_undo,
        "can_redo": can_redo,
    }))
}

fn cmd_check_conflicts(params: &Value) -> Result<Value, String> {
    let sources = req_paths(params, "paths")?;
    let dest_dir = expand_path(&req_str(params, "dest_dir")?);
    let is_move = params
        .get("is_move")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let conflicts = detect_transfer_conflicts(is_move, &sources, &dest_dir)?;
    let arr: Vec<Value> = conflicts
        .into_iter()
        .map(|c| {
            let name = c
                .destination
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            json!({
                "name": name,
                "source": c.source.to_string_lossy(),
                "destination": c.destination.to_string_lossy(),
                "src_is_dir": c.src_is_dir,
                "dst_is_dir": c.dst_is_dir,
                "src_size": c.src_size,
                "dst_size": c.dst_size,
                "src_size_label": if c.src_is_dir { "Folder".into() } else { format_size(c.src_size) },
                "dst_size_label": if c.dst_is_dir { "Folder".into() } else { format_size(c.dst_size) },
            })
        })
        .collect();
    Ok(json!({
        "has_conflicts": !arr.is_empty(),
        "count": arr.len(),
        "conflicts": arr,
    }))
}

fn cmd_git_status(params: &Value) -> Result<Value, String> {
    let dir = PathBuf::from(req_str(params, "path")?);
    if !dir.is_dir() || is_trash_dir(&dir) {
        return Ok(json!({ "path": dir.to_string_lossy(), "branch": null, "badges": {} }));
    }
    let st = git::inspect_directory(&dir);
    let canon_dir = dir.canonicalize().unwrap_or_else(|_| dir.clone());
    let mut badges_map = serde_json::Map::new();
    for (p, badge) in &st.badges {
        badges_map.insert(
            p.to_string_lossy().to_string(),
            json!({
                "short": badge.short_label(),
                "desc": badge.description(),
                "kind": match badge {
                    git::GitBadge::Modified => "modified",
                    git::GitBadge::Added => "added",
                    git::GitBadge::Untracked => "untracked",
                    git::GitBadge::Deleted => "deleted",
                    git::GitBadge::Conflict => "conflict",
                    git::GitBadge::Ignored => "ignored",
                }
            }),
        );
        if canon_dir != dir
            && let Some(name) = p.file_name()
        {
            badges_map
                .entry(dir.join(name).to_string_lossy().to_string())
                .or_insert_with(|| {
                    json!({
                        "short": badge.short_label(),
                        "desc": badge.description(),
                        "kind": match badge {
                            git::GitBadge::Modified => "modified",
                            git::GitBadge::Added => "added",
                            git::GitBadge::Untracked => "untracked",
                            git::GitBadge::Deleted => "deleted",
                            git::GitBadge::Conflict => "conflict",
                            git::GitBadge::Ignored => "ignored",
                        }
                    })
                });
        }
    }
    Ok(json!({
        "path": dir.to_string_lossy(),
        "branch": st.branch,
        "badges": Value::Object(badges_map),
    }))
}

fn cmd_search(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let dir = PathBuf::from(req_str(params, "path")?);
    let query = req_str(params, "query")?;
    let include_hidden = params
        .get("show_hidden")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let max_results = params
        .get("max_results")
        .and_then(|v| v.as_u64())
        .unwrap_or(300) as usize;

    let cancel = Arc::new(AtomicBool::new(false));
    if let Ok(mut st) = state.lock()
        && let Some(prev) = st.active_search_cancel.replace(cancel.clone())
    {
        prev.store(true, Ordering::Relaxed);
    }

    let mut hits = search::recursive_search(&dir, &query, include_hidden, max_results, &cancel);
    apply_portal_filter_params(&mut hits, params);
    let (sf, so, df) = {
        let st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
        (st.config.sort_field, st.config.sort_order, st.config.directories_first)
    };
    sort_entries(&mut hits, sf, so, df);
    let entries_json: Vec<Value> = hits.iter().map(entry_to_json).collect();

    Ok(json!({
        "path": dir.to_string_lossy(),
        "query": query,
        "cancelled": cancel.load(Ordering::Relaxed),
        "entries": entries_json,
    }))
}

fn cmd_thumb(params: &Value) -> Result<Value, String> {
    let path = PathBuf::from(req_str(params, "path")?);
    let kind_str = opt_str(params, "kind").unwrap_or_default();
    let size = params.get("size").and_then(|v| v.as_i64()).unwrap_or(192) as i32;
    let kind = match kind_str.as_str() {
        "Image" => FileKind::Image,
        "Pdf" => FileKind::Pdf,
        "Video" => FileKind::Video,
        _ => {
            let fe = FileEntry::from_path(path.clone())
                .map_err(|e| format!("Cannot inspect '{}': {e}", path.display()))?;
            fe.kind
        }
    };
    let thumb = thumbnails::ensure_thumbnail_file(&path, kind, size.clamp(48, 512));
    Ok(json!({
        "path": path.to_string_lossy(),
        "thumb_path": thumb.map(|p| p.to_string_lossy().to_string()),
    }))
}

fn cmd_transfer(is_move: bool, params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let sources = req_paths(params, "paths")?;
    let dest_dir = expand_path(&req_str(params, "dest_dir")?);
    if !dest_dir.is_dir() {
        return Err("Destination folder does not exist".into());
    }
    let default_policy = ConflictPolicy::from_str_opt(opt_str(params, "conflict_policy").as_deref());
    let mut per_source: HashMap<PathBuf, ConflictPolicy> = HashMap::new();
    if let Some(obj) = params.get("conflict_decisions").and_then(|v| v.as_object()) {
        for (k, v) in obj {
            if let Some(s) = v.as_str() {
                per_source.insert(PathBuf::from(k), ConflictPolicy::from_str_opt(Some(s)));
            }
        }
    }

    let planned = plan_transfers(is_move, &sources, &dest_dir, default_policy, &per_source)?;
    if planned.is_empty() {
        let (can_undo, can_redo) = undo_flags(state);
        return Ok(json!({
            "count": 0,
            "skipped": sources.len(),
            "message": "Skipped conflicting item(s)",
            "can_undo": can_undo,
            "can_redo": can_redo,
        }));
    }

    let cancel = Arc::new(AtomicBool::new(false));
    let (job_id, writer_opt) = {
        let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
        let id = params.get("job_id").and_then(|v| v.as_u64()).unwrap_or_else(|| {
            let cur = st.next_transfer_id;
            st.next_transfer_id = st.next_transfer_id.wrapping_add(1).max(1);
            cur
        });
        st.active_transfers.insert(id, cancel.clone());
        (id, st.writer.clone())
    };
    let _job_guard = ActiveTransferGuard {
        state: state.clone(),
        job_id,
    };

    let planned_sources: Vec<PathBuf> = planned.iter().map(|p| p.source.clone()).collect();
    let total_bytes = estimate_transfer_bytes(&planned_sources);
    let items_total = planned.len() as u64;

    let progress_cb: Option<crate::fs_ops::TransferProgressCallback> =
        writer_opt.clone().map(|wr| {
            let last_emit = Mutex::new(std::time::Instant::now() - Duration::from_secs(1));
            Arc::new(move |tp: &TransferProgress| {
                let now = std::time::Instant::now();
                let should_emit = match last_emit.lock() {
                    Ok(mut t) => {
                        if now.duration_since(*t) >= Duration::from_millis(80)
                            || tp.items_done.load(Ordering::Relaxed) >= tp.items_total.load(Ordering::Relaxed)
                        {
                            *t = now;
                            true
                        } else {
                            false
                        }
                    }
                    Err(_) => true,
                };
                if !should_emit {
                    return;
                }
                let items_done = tp.items_done.load(Ordering::Relaxed);
                let items_tot = tp.items_total.load(Ordering::Relaxed).max(1);
                let bytes_done = tp.bytes_done.load(Ordering::Relaxed);
                let bytes_tot = tp.bytes_total.load(Ordering::Relaxed);
                let frac = if bytes_tot > 0 && bytes_done > 0 {
                    (bytes_done as f64 / bytes_tot as f64).clamp(0.0, 1.0)
                } else {
                    (items_done as f64 / items_tot as f64).clamp(0.0, 1.0)
                };
                let cur = tp
                    .current_item
                    .lock()
                    .map(|g| g.clone())
                    .unwrap_or_default();
                send_json(
                    &wr,
                    &json!({
                        "event": "transfer_progress",
                        "data": {
                            "job_id": job_id,
                            "is_move": is_move,
                            "items_done": items_done,
                            "items_total": items_tot,
                            "bytes_done": bytes_done,
                            "bytes_total": bytes_tot,
                            "fraction": frac,
                            "current_item": cur,
                            "done": false,
                        }
                    }),
                );
            }) as Arc<dyn Fn(&TransferProgress) + Send + Sync>
        });

    let progress = TransferProgress::new(items_total, total_bytes, cancel, progress_cb);
    let res = execute_planned_transfers_with_partial(is_move, &planned, Some(&progress));

    if let Some(ref wr) = writer_opt {
        send_json(
            wr,
            &json!({
                "event": "transfer_progress",
                "data": {
                    "job_id": job_id,
                    "is_move": is_move,
                    "items_done": progress.items_done.load(Ordering::Relaxed),
                    "items_total": items_total,
                    "bytes_done": progress.bytes_done.load(Ordering::Relaxed),
                    "bytes_total": total_bytes,
                    "fraction": 1.0,
                    "current_item": "",
                    "done": true,
                }
            }),
        );
    }

    let outcome = match res {
        Ok(o) => o,
        Err((err_msg, partial)) => {
            if is_move && !partial.moved.is_empty() {
                let n = partial.moved.len();
                push_undo(
                    state,
                    UndoAction::Moved {
                        label: format!("Move {n} item(s)"),
                        pairs: partial.moved,
                    },
                );
            } else if !is_move && !partial.created.is_empty() {
                let n = partial.created.len();
                push_undo(
                    state,
                    UndoAction::Created {
                        label: format!("Copy {n} item(s)"),
                        paths: partial.created,
                    },
                );
            }
            return Err(err_msg);
        }
    };
    let n = outcome.count;
    let msg = if is_move {
        if !outcome.moved.is_empty() {
            push_undo(
                state,
                UndoAction::Moved {
                    label: format!("Move {n} item(s)"),
                    pairs: outcome.moved,
                },
            );
        }
        format!("Moved {n} item(s)")
    } else {
        if !outcome.created.is_empty() {
            push_undo(
                state,
                UndoAction::Created {
                    label: format!("Copy {n} item(s)"),
                    paths: outcome.created,
                },
            );
        }
        format!("Copied {n} item(s)")
    };

    let (can_undo, can_redo) = undo_flags(state);
    Ok(json!({
        "job_id": job_id,
        "count": n,
        "message": msg,
        "can_undo": can_undo,
        "can_redo": can_redo,
    }))
}

fn cmd_trash(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let paths = req_paths(params, "paths")?;
    let outcome = trash_batch_partial(&paths)?;
    let n = outcome.trashed.len();
    let undo_items: Vec<_> = outcome
        .trashed
        .into_iter()
        .filter(|r| !r.trash_file.as_os_str().is_empty())
        .collect();
    if !undo_items.is_empty() {
        let un = undo_items.len();
        push_undo(
            state,
            UndoAction::Trashed {
                label: format!("Trash {un} item(s)"),
                items: undo_items,
            },
        );
    }
    if n == 0 && !outcome.failed.is_empty() {
        return Err(format!("Trash failed: {}", outcome.failed[0].1));
    }
    let errors: Vec<String> = outcome.failed.into_iter().map(|(_, msg)| msg).collect();
    let msg = if errors.is_empty() {
        format!("Moved {n} item(s) to Trash")
    } else {
        format!(
            "Moved {n} item(s) to Trash ({} failed: {})",
            errors.len(),
            errors[0]
        )
    };
    let (can_undo, can_redo) = undo_flags(state);
    Ok(json!({
        "count": n,
        "failed": errors.len(),
        "errors": errors,
        "is_error": !errors.is_empty(),
        "message": msg,
        "trash_count": count_trash_items(),
        "can_undo": can_undo,
        "can_redo": can_redo,
    }))
}

fn cmd_alis_action(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let action = req_str(params, "action")?;
    let paths = req_paths(params, "paths")?;
    if paths.is_empty() {
        return Err("No path supplied".into());
    }
    match action.as_str() {
        "wallpaper" => {
            let msg = alis_actions::set_as_alis_wallpaper(&paths[0])?;
            Ok(json!({ "message": msg }))
        }
        "local_music" => {
            let msg = alis_actions::play_in_alis_local_music(&paths)?;
            Ok(json!({ "message": msg }))
        }
        "terminal" => {
            let msg = alis_actions::open_terminal_here(&paths[0])?;
            Ok(json!({ "message": msg }))
        }
        "nexus" => {
            let msg = alis_actions::send_to_nexus(&paths[0])?;
            Ok(json!({ "message": msg }))
        }
        "companion" => {
            let msg = alis_actions::send_to_alis_companion(&paths)?;
            Ok(json!({ "message": msg }))
        }
        "ask_companion" => {
            let prompt = opt_str(params, "prompt").unwrap_or_default();
            let msg = alis_actions::ask_alis_companion(&paths, &prompt)?;
            Ok(json!({ "message": msg }))
        }
        "pin_to_desktop" => {
            let msg = alis_actions::pin_to_desktop(&paths)?;
            Ok(json!({ "message": msg }))
        }
        "recolor_theme" => {
            let (created, msg) = alis_actions::recolor_to_alis_theme(&paths[0])?;
            push_undo(
                state,
                UndoAction::Created {
                    label: msg.clone(),
                    paths: vec![created.clone()],
                },
            );
            let (can_undo, can_redo) = undo_flags(state);
            Ok(json!({
                "created": created.to_string_lossy(),
                "message": msg,
                "can_undo": can_undo,
                "can_redo": can_redo,
            }))
        }
        "ocr" => {
            let (text, msg) = alis_actions::ocr_image(&paths[0])?;
            Ok(json!({ "text": text, "message": msg }))
        }
        "annotate" => {
            let msg = alis_actions::quick_annotate_image(&paths[0])?;
            Ok(json!({ "message": msg }))
        }
        other => Err(format!("Unknown Alis action: {other}")),
    }
}

fn cmd_sync_config(state: &SharedDaemon) -> Result<Value, String> {
    let fresh = AppConfig::load_from(&config_path());
    let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
    st.config = fresh;
    let cfg_val = serde_json::to_value(&st.config).unwrap_or_else(|_| json!({}));
    let bm = bookmarks_json(&st.config);
    let rec = json!(st.config.recent_folders);
    Ok(json!({
        "config": cfg_val,
        "bookmarks": bm,
        "recent": rec,
        "trash_count": count_trash_items(),
    }))
}

fn cmd_save_config(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let fresh = AppConfig::load_from(&config_path());
    let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
    st.config = fresh;
    if let Some(v) = params.get("overlay_mode").and_then(|v| v.as_bool()) {
        st.config.overlay_mode = v;
    }
    if let Some(v) = params.get("show_hidden").and_then(|v| v.as_bool()) {
        st.config.show_hidden = v;
    }
    if let Some(v) = params.get("rail_open").and_then(|v| v.as_bool()) {
        st.config.rail_open = v;
    }
    if let Some(v) = params.get("inspector_open_default").and_then(|v| v.as_bool()) {
        st.config.inspector_open_default = v;
    }
    if let Some(v) = params.get("directories_first").and_then(|v| v.as_bool()) {
        st.config.directories_first = v;
    }
    if let Some(v) = params.get("thumbnails_enabled").and_then(|v| v.as_bool()) {
        st.config.thumbnails_enabled = v;
    }
    if let Some(v) = params.get("git_badges").and_then(|v| v.as_bool()) {
        st.config.git_badges = v;
    }
    if let Some(v) = params.get("vim_keybindings").and_then(|v| v.as_bool()) {
        st.config.vim_keybindings = v;
    }
    if let Some(v) = params.get("grid_icon_size").and_then(|v| v.as_i64()) {
        st.config.grid_icon_size = (v as i32).clamp(40, 240);
    }
    if let Some(v) = params.get("list_zoom").and_then(|v| v.as_u64()) {
        st.config.list_zoom = (v as u8).min(2);
    }
    if let Some(v) = params.get("rail_width").and_then(|v| v.as_i64()) {
        st.config.rail_width = (v as i32).clamp(156, 460);
    }
    if let Some(v) = params.get("inspector_width").and_then(|v| v.as_i64()) {
        st.config.inspector_width = (v as i32).clamp(200, 560);
    }
    if let Some(v) = params.get("inspector_preview_ratio_milli").and_then(|v| v.as_u64()) {
        st.config.inspector_preview_ratio_milli = (v as u16).clamp(220, 720);
    }
    if let Some(s) = opt_str(params, "view_mode") {
        st.config.view_mode = match s.as_str() {
            "list" => crate::config::ViewMode::List,
            "gallery" => crate::config::ViewMode::Gallery,
            _ => crate::config::ViewMode::Grid,
        };
    }
    if let Some(s) = opt_str(params, "sort_field") {
        st.config.sort_field = match s.as_str() {
            "size" => SortField::Size,
            "modified" => SortField::Modified,
            "kind" => SortField::Kind,
            _ => SortField::Name,
        };
    }
    if let Some(s) = opt_str(params, "sort_order") {
        st.config.sort_order = match s.as_str() {
            "desc" => SortOrder::Desc,
            _ => SortOrder::Asc,
        };
    }
    if let Some(sess) = params.get("session") {
        apply_session_json(sess, &mut st.config);
    }
    st.config.save().map_err(|e| format!("Save config failed: {e}"))?;
    Ok(json!({
        "config": serde_json::to_value(&st.config).unwrap_or_else(|_| json!({})),
        "bookmarks": bookmarks_json(&st.config),
    }))
}

fn apply_session_json(params: &Value, cfg: &mut AppConfig) {
    if let Some(arr) = params.get("tabs").and_then(|v| v.as_array()) {
        cfg.session.tabs = arr
            .iter()
            .filter_map(|v| v.as_str().map(ToOwned::to_owned))
            .filter(|s| !s.trim().is_empty())
            .take(32)
            .collect();
    }
    if let Some(idx) = params.get("active_tab").and_then(|v| v.as_u64()) {
        cfg.session.active_tab = idx as usize;
    }
    if let Some(v) = params.get("split_open").and_then(|v| v.as_bool()) {
        cfg.session.split_open = v;
    }
    if let Some(v) = params.get("split_ratio_milli").and_then(|v| v.as_u64()) {
        cfg.session.split_ratio_milli = (v as u16).clamp(200, 800);
    }
    if let Some(arr) = params.get("secondary_tabs").and_then(|v| v.as_array()) {
        cfg.session.secondary_tabs = arr
            .iter()
            .filter_map(|v| v.as_str().map(ToOwned::to_owned))
            .filter(|s| !s.trim().is_empty())
            .take(32)
            .collect();
    }
    if let Some(idx) = params.get("secondary_active_tab").and_then(|v| v.as_u64()) {
        cfg.session.secondary_active_tab = idx as usize;
    }
    if let Some(v) = params.get("active_is_secondary").and_then(|v| v.as_bool()) {
        cfg.session.active_is_secondary = v;
    }
    if let Some(arr) = params.get("tab_entries").and_then(|v| v.as_array()) {
        cfg.session.tab_entries = arr
            .iter()
            .filter_map(|item| {
                let path = item
                    .get("path")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())?
                    .to_string();
                let split_path = item
                    .get("split_path")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(ToOwned::to_owned);
                Some(crate::config::SessionTab { path, split_path })
            })
            .take(32)
            .collect();
    }
}

fn cmd_save_session(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let mut fresh = AppConfig::load_from(&config_path());
    apply_session_json(params, &mut fresh);
    fresh.save().map_err(|e| format!("Save session failed: {e}"))?;
    let mut st = state.lock().map_err(|_| "State lock poisoned".to_string())?;
    st.config = fresh;
    Ok(json!({
        "session": st.config.session,
    }))
}

fn cmd_doc_preview_page(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let p = PathBuf::from(req_str(params, "path")?);
    let page = params
        .get("page")
        .and_then(|v| v.as_u64())
        .unwrap_or(1)
        .max(1) as u32;
    let size = params
        .get("size")
        .and_then(|v| v.as_i64())
        .unwrap_or(768)
        .clamp(120, 2048) as i32;
    let slot = opt_str(params, "slot").unwrap_or_else(|| "inspector".into());
    let slot_gen_opt = params.get("_slot_gen").and_then(|v| v.as_u64());

    let cancel = if let Some(req_gen) = slot_gen_opt {
        let Ok(st) = state.lock() else {
            return Err("State lock poisoned".into());
        };
        let Some((cur_gen, flag)) = st.doc_preview_slots.get(&slot) else {
            return Ok(json!({ "path": p.to_string_lossy(), "cancelled": true }));
        };
        if *cur_gen != req_gen || flag.load(Ordering::Relaxed) {
            return Ok(json!({ "path": p.to_string_lossy(), "cancelled": true }));
        }
        flag.clone()
    } else {
        Arc::new(AtomicBool::new(false))
    };

    let render_res = doc_preview::render_document_page(&p, page, size, Some(&cancel));
    let invalidated = if let Some(req_gen) = slot_gen_opt {
        state
            .lock()
            .ok()
            .and_then(|st| st.doc_preview_slots.get(&slot).map(|(g, _)| *g != req_gen))
            .unwrap_or(true)
    } else {
        false
    };
    if cancel.load(Ordering::Relaxed) || invalidated {
        return Ok(json!({ "path": p.to_string_lossy(), "cancelled": true }));
    }

    match render_res {
        Ok(res) => Ok(json!({
            "path": res.source_path.to_string_lossy(),
            "page": res.page,
            "pages": res.total_pages,
            "thumb_path": res.image_path.to_string_lossy(),
            "converted": res.converted,
            "cancelled": false,
        })),
        Err(msg) if msg == "cancelled" => {
            Ok(json!({ "path": p.to_string_lossy(), "cancelled": true }))
        }
        Err(msg) => Ok(json!({
            "path": p.to_string_lossy(),
            "page": page,
            "pages": 0,
            "thumb_path": "",
            "unavailable": true,
            "reason": msg,
            "cancelled": false,
        })),
    }
}

fn cmd_read_text_preview(params: &Value) -> Result<Value, String> {
    let p = PathBuf::from(req_str(params, "path")?);
    let meta = fs::metadata(&p).map_err(|e| format!("Cannot read file: {e}"))?;
    if !meta.is_file() {
        return Ok(json!({
            "path": p.to_string_lossy(),
            "binary": true,
            "text": "Special file — text preview unavailable",
        }));
    }
    let custom_limit = params.get("max_bytes").and_then(|v| v.as_u64());
    let max_bytes: usize = custom_limit
        .map(|v| (v as usize).clamp(512, 256 * 1024))
        .unwrap_or(64 * 1024);
    let mut file = fs::File::open(&p).map_err(|e| format!("Cannot open file: {e}"))?;
    let mut buf = vec![0u8; max_bytes];
    let n = file.read(&mut buf).unwrap_or(0);
    buf.truncate(n);
    if buf.contains(&0) {
        return Ok(json!({
            "path": p.to_string_lossy(),
            "binary": true,
            "text": "Binary file — text preview unavailable",
        }));
    }
    if n == max_bytes
        && let Err(e) = std::str::from_utf8(&buf)
        && e.error_len().is_none()
        && buf.len() - e.valid_up_to() <= 3
    {
        buf.truncate(e.valid_up_to());
    }
    let mut text = String::from_utf8_lossy(&buf).into_owned();
    if custom_limit.is_none() && n == max_bytes {
        text.push_str("\n\n— Preview truncated at 64 KB —");
    }
    Ok(json!({
        "path": p.to_string_lossy(),
        "binary": false,
        "text": text,
    }))
}

fn entry_to_json(e: &FileEntry) -> Value {
    let mtime_ms = e
        .modified
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let kind_str = match e.kind {
        FileKind::Directory => "Directory",
        FileKind::Image => "Image",
        FileKind::Audio => "Audio",
        FileKind::Video => "Video",
        FileKind::Pdf => "Pdf",
        FileKind::Archive => "Archive",
        FileKind::Markdown => "Markdown",
        FileKind::Code => "Code",
        FileKind::Document => "Document",
        FileKind::Text => "Text",
        FileKind::Executable => "Executable",
        FileKind::Other => "Other",
    };
    let symlink_target = if e.is_symlink {
        fs::read_link(&e.path)
            .ok()
            .map(|t| t.to_string_lossy().to_string())
    } else {
        None
    };
    json!({
        "name": e.name,
        "path": e.path.to_string_lossy(),
        "is_dir": e.is_dir,
        "is_symlink": e.is_symlink,
        "is_broken_symlink": e.is_broken_symlink,
        "symlink_target": symlink_target,
        "is_hidden": e.is_hidden,
        "size": e.size,
        "size_label": if e.is_dir { "—".into() } else { format_size(e.size) },
        "modified_ms": mtime_ms,
        "modified_label": format_time(e.modified),
        "permissions": format_permissions(e.mode),
        "kind": kind_str,
        "kind_label": e.kind_label(),
        "supports_wallpaper": e.supports_wallpaper(),
        "supports_image_tools": e.supports_image_tools(),
        // Folders are probed lazily via `folder_has_audio` on context menu open so `list` stays O(1) per entry.
        "supports_local_music": !e.is_dir && e.kind == FileKind::Audio,
        "supports_nexus": e.supports_nexus(),
        "supports_doc_preview": !e.is_dir && !e.is_broken_symlink && doc_preview::supports_document_preview(&e.path),
        "is_extractable": e.is_extractable_archive(),
        "is_executable": e.is_executable(),
        "trash_original": e.trash_original_path,
    })
}

fn build_places_json(home: &Path, trash: &Path) -> Vec<Value> {
    let specs = [
        ("Home", "home", home.to_path_buf()),
        ("Desktop", "desktop_windows", home.join("Desktop")),
        ("Documents", "description", home.join("Documents")),
        ("Downloads", "download", home.join("Downloads")),
        ("Pictures", "image", home.join("Pictures")),
        ("Music", "music_note", home.join("Music")),
        ("Videos", "movie", home.join("Videos")),
        ("Trash", "delete", trash.to_path_buf()),
    ];
    let mut out = Vec::new();
    for (label, icon, path) in specs {
        if path != home && !is_trash_dir(&path) && !path.is_dir() {
            continue;
        }
        out.push(json!({
            "label": label,
            "icon": icon,
            "path": path.to_string_lossy(),
            "is_trash": is_trash_dir(&path),
        }));
    }
    out
}

fn bookmarks_json(cfg: &AppConfig) -> Value {
    let arr: Vec<Value> = cfg
        .bookmarks
        .iter()
        .map(|b| {
            json!({
                "name": b.name,
                "path": b.path,
            })
        })
        .collect();
    Value::Array(arr)
}

fn snapshot_gvfs_mounts(gvfs: &SharedGvfsMounts) -> Vec<mounts::DriveItem> {
    gvfs.lock().map(|g| g.clone()).unwrap_or_default()
}

fn list_drives_json_from_state(state: &SharedDaemon) -> Vec<Value> {
    let gvfs_arc = state.lock().ok().map(|s| s.non_block_gvfs.clone());
    let snap = gvfs_arc
        .as_ref()
        .map(snapshot_gvfs_mounts)
        .unwrap_or_default();
    list_drives_json(&snap)
}

fn list_drives_json(non_block_gvfs: &[mounts::DriveItem]) -> Vec<Value> {
    let mut out = Vec::new();
    let (rtot, rused) = mounts::filesystem_space(Path::new("/"));
    out.push(json!({
        "name": "Computer",
        "mount_point": "/",
        "icon": "computer",
        "can_eject": false,
        "can_power_off": false,
        "is_removable": false,
        "is_mounted": true,
        "total_bytes": rtot,
        "used_bytes": rused,
        "free_label": format_size(rtot.saturating_sub(rused)),
        "usage_fraction": if rtot > 0 { (rused as f64 / rtot as f64).clamp(0.0, 1.0) } else { 0.0 },
        "block_device": null,
        "fs_type": null,
        "uuid": null,
        "read_only": false,
        "can_check": false,
        "can_repair": false,
        "check_unavailable_reason": null,
        "repair_unavailable_reason": null,
    }));

    let mut seen_paths: HashSet<PathBuf> = HashSet::new();
    let mut seen_devs: HashSet<String> = HashSet::new();
    seen_paths.insert(PathBuf::from("/"));

    for d in mounts::list_drives_with_non_block_mounts(non_block_gvfs.to_vec(), false) {
        if let Some(ref mp) = d.mount_point
            && !seen_paths.insert(mp.clone())
        {
            continue;
        }
        if let Some(ref dev) = d.block_device {
            let canon = mounts::canonical_dev(dev);
            if !seen_devs.insert(canon) {
                continue;
            }
        }
        out.push(json!({
            "name": d.name,
            "mount_point": d.mount_point.as_ref().map(|p| p.to_string_lossy().to_string()),
            "icon": if d.is_removable { "usb" } else if d.block_device.is_none() { "cloud" } else { "hard_drive" },
            "can_eject": d.can_eject,
            "can_power_off": d.can_power_off,
            "is_removable": d.is_removable,
            "is_mounted": d.is_mounted,
            "total_bytes": d.total_bytes,
            "used_bytes": d.used_bytes,
            "free_label": format_size(d.total_bytes.saturating_sub(d.used_bytes)),
            "usage_fraction": d.usage_fraction(),
            "block_device": d.block_device,
            "fs_type": d.fs_type,
            "uuid": d.uuid,
            "read_only": d.read_only,
            "can_check": d.can_check,
            "can_repair": d.can_repair,
            "check_unavailable_reason": d.check_unavailable_reason,
            "repair_unavailable_reason": d.repair_unavailable_reason,
        }));
    }
    out
}

#[cfg(test)]
fn count_trash_items_in(dir: &Path) -> usize {
    fs::read_dir(dir)
        .map(|rd| rd.filter_map(|e| e.ok()).count())
        .unwrap_or(0)
}

fn count_trash_items() -> usize {
    count_all_trash_items()
}

fn undo_flags(state: &SharedDaemon) -> (bool, bool) {
    let (undo_arc, busy_arc) = match state.lock() {
        Ok(s) => (s.undo.clone(), s.undo_busy.clone()),
        Err(_) => return (false, false),
    };
    if busy_arc.load(Ordering::Acquire) {
        return (false, false);
    }
    undo_arc
        .try_lock()
        .map(|u| (u.can_undo(), u.can_redo()))
        .unwrap_or((false, false))
}

fn expand_path(raw: &str) -> PathBuf {
    if raw == "~" {
        return home_dir();
    }
    if let Some(rest) = raw.strip_prefix("~/") {
        return home_dir().join(rest);
    }
    PathBuf::from(raw)
}

fn req_str(params: &Value, key: &str) -> Result<String, String> {
    params
        .get(key)
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned)
        .ok_or_else(|| format!("Missing string parameter '{key}'"))
}

fn cancel_background_scans(state: &SharedDaemon) {
    if let Ok(mut st) = state.lock() {
        if let Some(cancel) = st.active_search_cancel.take() {
            cancel.store(true, Ordering::Relaxed);
        }
        if let Some(cancel) = st.active_props_dir_cancel.take() {
            cancel.store(true, Ordering::Relaxed);
        }
        if let Some(cancel) = st.active_disk_usage_cancel.take() {
            cancel.store(true, Ordering::Relaxed);
        }
        if let Some(cancel) = st.active_duplicates_cancel.take() {
            cancel.store(true, Ordering::Relaxed);
        }
    }
}

fn current_uid() -> u32 {
    unsafe extern "C" {
        fn geteuid() -> u32;
    }
    unsafe { geteuid() }
}

pub(crate) fn daemon_socket_path() -> PathBuf {
    let base = std::env::var("XDG_RUNTIME_DIR")
        .ok()
        .map(|s| s.trim().trim_end_matches('/').to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/tmp".to_string());
    PathBuf::from(base).join(format!("alis-files-daemon-{}.sock", current_uid()))
}

fn peer_same_uid(stream: &UnixStream) -> bool {
    #[repr(C)]
    struct Ucred {
        pid: i32,
        uid: u32,
        gid: u32,
    }
    const SOL_SOCKET: i32 = 1;
    const SO_PEERCRED: i32 = 17;
    unsafe extern "C" {
        fn getsockopt(
            sockfd: i32,
            level: i32,
            optname: i32,
            optval: *mut core::ffi::c_void,
            optlen: *mut u32,
        ) -> i32;
    }
    let mut ucred = Ucred {
        pid: 0,
        uid: u32::MAX,
        gid: u32::MAX,
    };
    let mut len = std::mem::size_of::<Ucred>() as u32;
    let rc = unsafe {
        getsockopt(
            stream.as_raw_fd(),
            SOL_SOCKET,
            SO_PEERCRED,
            (&mut ucred as *mut Ucred).cast(),
            &mut len,
        )
    };
    rc == 0 && len == std::mem::size_of::<Ucred>() as u32 && ucred.uid == current_uid()
}

fn is_mutating_command(cmd: &str) -> bool {
    matches!(
        cmd,
        "mkdir"
            | "mkfile"
            | "create"
            | "rename"
            | "copy"
            | "move"
            | "trash"
            | "restore"
            | "delete_permanent"
            | "empty_trash"
            | "undo"
            | "redo"
            | "compress"
            | "extract"
            | "bulk_rename_apply"
            | "batch_move"
            | "bookmark_add"
            | "bookmark_remove"
            | "set_permissions"
            | "paste_clipboard_file"
            | "create_symlink"
            | "alis_action"
    )
}

fn extract_mutation_paths(params: &Value, data: &Value) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for key in ["path", "dir", "dest_dir", "created", "archive", "target"] {
        if let Some(s) = params.get(key).and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
            out.push(s.to_string());
        }
        if let Some(s) = data.get(key).and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
            out.push(s.to_string());
        }
    }
    if let Some(arr) = params.get("paths").and_then(|v| v.as_array()) {
        for v in arr {
            if let Some(s) = v.as_str().filter(|s| !s.is_empty()) {
                out.push(s.to_string());
            }
        }
    }
    if let Some(arr) = params.get("pairs").and_then(|v| v.as_array()) {
        for item in arr {
            for k in ["from", "to"] {
                if let Some(s) = item.get(k).and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
                    out.push(s.to_string());
                }
            }
        }
    }
    out.sort();
    out.dedup();
    out
}

fn emit_state_changed(writer: &SharedWriter, cmd: &str, params: &Value, data: &Value) {
    let paths = extract_mutation_paths(params, data);
    send_json(
        writer,
        &json!({
            "event": "state_changed",
            "data": {
                "cmd": cmd,
                "paths": paths,
            }
        }),
    );
}

fn remove_socket_if_owned(path: &Path, expected_ino: Option<u64>) {
    let Some(want) = expected_ino else {
        return;
    };
    if let Ok(meta) = fs::symlink_metadata(path)
        && meta.ino() == want
    {
        let _ = fs::remove_file(path);
    }
}

struct UnixSocketGuard {
    path: PathBuf,
    bound_ino: Option<u64>,
    shutdown: Arc<AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl Drop for UnixSocketGuard {
    fn drop(&mut self) {
        self.shutdown.store(true, Ordering::SeqCst);
        let woken = UnixStream::connect(&self.path).is_ok();
        if woken && let Some(jh) = self.thread.take() {
            let _ = jh.join();
        }
        remove_socket_if_owned(&self.path, self.bound_ino);
    }
}

fn apply_portal_filter_params(items: &mut Vec<FileEntry>, params: &Value) {
    if params
        .get("directory_only")
        .and_then(|v| v.as_bool())
        .unwrap_or(false)
    {
        items.retain(|e| e.is_dir);
        return;
    }
    let Some(arr) = params.get("filter_patterns").and_then(|v| v.as_array()) else {
        return;
    };
    let mut patterns = Vec::with_capacity(arr.len());
    for item in arr {
        let Some(pair) = item.as_array() else {
            continue;
        };
        if pair.len() >= 2
            && let (Some(kind), Some(pat)) = (pair[0].as_u64(), pair[1].as_str())
        {
            patterns.push((kind as u32, pat.to_string()));
        }
    }
    if !patterns.is_empty() {
        let filter = crate::portal::PortalFileFilter {
            name: String::new(),
            patterns,
        };
        items.retain(|e| filter.matches_entry(e));
    }
}

fn serve_socket_client(stream: UnixStream, state: SharedDaemon, writer: SharedWriter) {
    if !peer_same_uid(&stream) {
        return;
    }
    let _ = stream.set_read_timeout(Some(Duration::from_secs(30)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(30)));
    let Ok(reader_stream) = stream.try_clone() else {
        return;
    };
    let mut reader = BufReader::new(reader_stream);
    let mut sock_writer = BufWriter::new(stream);
    let mut line = String::new();
    loop {
        line.clear();
        let Ok(n) = reader.read_line(&mut line) else {
            break;
        };
        if n == 0 {
            break;
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: RpcRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                let err_val = json!({ "id": 0, "ok": false, "error": format!("Invalid JSON request: {e}") });
                let _ = serde_json::to_writer(&mut sock_writer, &err_val);
                let _ = sock_writer.write_all(b"\n");
                let _ = sock_writer.flush();
                continue;
            }
        };
        if req.cmd == "portal_open" {
            let Some(request_id) = opt_nonempty_str(&req.params, "request_id") else {
                let err_val = json!({ "id": req.id, "ok": false, "error": "Missing request_id" });
                let _ = serde_json::to_writer(&mut sock_writer, &err_val);
                let _ = sock_writer.write_all(b"\n");
                let _ = sock_writer.flush();
                break;
            };
            let kind = opt_str(&req.params, "kind").unwrap_or_else(|| "open_file".to_string());
            let (tx, rx) = std::sync::mpsc::channel::<Value>();
            {
                if let Ok(mut st) = state.lock() {
                    st.pending_portals
                        .insert(request_id.clone(), PendingPortal { kind, tx });
                } else {
                    break;
                }
            }
            send_json(
                &writer,
                &json!({
                    "event": "portal_request",
                    "data": req.params,
                }),
            );
            let ack = json!({ "id": req.id, "ack": true });
            if serde_json::to_writer(&mut sock_writer, &ack).is_err()
                || sock_writer.write_all(b"\n").is_err()
                || sock_writer.flush().is_err()
            {
                if let Ok(mut st) = state.lock() {
                    st.pending_portals.remove(&request_id);
                }
                break;
            }
            let sock = reader.get_ref();
            let _ = sock.set_nonblocking(true);
            let mut probe = [0u8; 1];
            let reply_data = loop {
                match rx.recv_timeout(Duration::from_millis(200)) {
                    Ok(data) => break Some(data),
                    Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => {
                        break Some(json!({ "response": crate::portal::RESPONSE_CANCELLED }));
                    }
                    Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
                        match (&*sock).read(&mut probe) {
                            Ok(0) => {
                                if let Ok(mut st) = state.lock() {
                                    st.pending_portals.remove(&request_id);
                                }
                                send_json(
                                    &writer,
                                    &json!({
                                        "event": "portal_cancel",
                                        "data": { "request_id": request_id }
                                    }),
                                );
                                break None;
                            }
                            Ok(_) => {}
                            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                            Err(_) => {
                                if let Ok(mut st) = state.lock() {
                                    st.pending_portals.remove(&request_id);
                                }
                                send_json(
                                    &writer,
                                    &json!({
                                        "event": "portal_cancel",
                                        "data": { "request_id": request_id }
                                    }),
                                );
                                break None;
                            }
                        }
                    }
                }
            };
            let _ = sock.set_nonblocking(false);
            let Some(reply_data) = reply_data else {
                break;
            };
            let payload = json!({ "id": req.id, "ok": true, "data": reply_data });
            let _ = serde_json::to_writer(&mut sock_writer, &payload);
            let _ = sock_writer.write_all(b"\n");
            let _ = sock_writer.flush();
            break;
        }
        let res = handle_command(&req.cmd, &req.params, &state);
        let payload = match &res {
            Ok(data) => {
                if is_mutating_command(&req.cmd) {
                    emit_state_changed(&writer, &req.cmd, &req.params, data);
                }
                json!({ "id": req.id, "ok": true, "data": data })
            }
            Err(err) => json!({ "id": req.id, "ok": false, "error": err }),
        };
        if serde_json::to_writer(&mut sock_writer, &payload).is_err()
            || sock_writer.write_all(b"\n").is_err()
            || sock_writer.flush().is_err()
        {
            break;
        }
    }
}

fn start_unix_socket_listener(
    sock_path: PathBuf,
    state: SharedDaemon,
    writer: SharedWriter,
) -> Option<UnixSocketGuard> {
    if let Some(parent) = sock_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    // Multi-instance safety: probe if a live daemon already owns this socket before unlinking.
    if sock_path.symlink_metadata().is_ok() {
        if UnixStream::connect(&sock_path).is_ok() {
            return None;
        }
        let _ = fs::remove_file(&sock_path);
    }
    let listener = UnixListener::bind(&sock_path).ok()?;
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));
    let bound_ino = fs::symlink_metadata(&sock_path).ok().map(|m| m.ino());
    let shutdown = Arc::new(AtomicBool::new(false));
    let shut_clone = shutdown.clone();
    let path_clone = sock_path.clone();
    let jh = std::thread::Builder::new()
        .name("alis-files-sock".into())
        .spawn(move || {
            for conn in listener.incoming() {
                if shut_clone.load(Ordering::SeqCst) {
                    break;
                }
                if let Ok(stream) = conn {
                    let st = state.clone();
                    let wr = writer.clone();
                    let _ = std::thread::Builder::new()
                        .name("alis-files-sock-client".into())
                        .spawn(move || serve_socket_client(stream, st, wr));
                }
            }
            remove_socket_if_owned(&path_clone, bound_ino);
        })
        .ok()?;
    Some(UnixSocketGuard {
        path: sock_path,
        bound_ino,
        shutdown,
        thread: Some(jh),
    })
}

fn parse_bulk_rename_rule(params: &Value) -> BulkRenameRule {
    let mut rule = BulkRenameRule::default();
    if let Some(s) = opt_str(params, "find") {
        rule.find = s;
    }
    if let Some(s) = opt_str(params, "replace") {
        rule.replace = s;
    }
    if let Some(v) = params.get("use_regex").and_then(|v| v.as_bool()) {
        rule.use_regex = v;
    }
    if let Some(s) = opt_str(params, "prefix") {
        rule.prefix = s;
    }
    if let Some(s) = opt_str(params, "suffix") {
        rule.suffix = s;
    }
    if let Some(v) = params.get("add_numbering").and_then(|v| v.as_bool()) {
        rule.add_numbering = v;
    }
    if let Some(v) = params.get("number_start").and_then(|v| v.as_u64()) {
        rule.number_start = v as usize;
    }
    if let Some(v) = params.get("number_step").and_then(|v| v.as_u64()) {
        rule.number_step = (v as usize).max(1);
    }
    if let Some(v) = params.get("number_pad").and_then(|v| v.as_u64()) {
        rule.number_pad = (v as usize).clamp(1, 12);
    }
    if let Some(v) = params.get("number_at_start").and_then(|v| v.as_bool()) {
        rule.number_at_start = v;
    }
    if let Some(v) = params.get("preserve_extension").and_then(|v| v.as_bool()) {
        rule.preserve_extension = v;
    }
    rule.case_transform = match opt_str(params, "case_transform").as_deref() {
        Some("lowercase") => CaseTransform::Lowercase,
        Some("uppercase") => CaseTransform::Uppercase,
        Some("title") | Some("titlecase") | Some("title_case") => CaseTransform::TitleCase,
        _ => CaseTransform::None,
    };
    rule
}

fn cmd_bulk_rename(apply: bool, params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let sources = req_paths(params, "paths")?;
    let rule = parse_bulk_rename_rule(params);
    let preview = preview_bulk_rename(&sources, &rule)?;
    let items_json: Vec<Value> = preview
        .iter()
        .map(|it| {
            json!({
                "source": it.source.to_string_lossy(),
                "old_name": it.old_name,
                "new_name": it.new_name,
                "destination": it.destination.to_string_lossy(),
                "conflict": it.conflict,
            })
        })
        .collect();
    let conflict_count = preview.iter().filter(|it| it.conflict.is_some()).count();
    if !apply {
        return Ok(json!({
            "items": items_json,
            "conflict_count": conflict_count,
            "count": preview.len(),
        }));
    }
    let moved = execute_bulk_rename(&preview)?;
    let n = moved.len();
    if n > 0 {
        push_undo(
            state,
            UndoAction::Moved {
                label: format!("Bulk rename {n} item(s)"),
                pairs: moved.clone(),
            },
        );
    }
    let (can_undo, can_redo) = undo_flags(state);
    let pairs_json: Vec<Value> = moved
        .iter()
        .map(|(a, b)| json!({ "from": a.to_string_lossy(), "to": b.to_string_lossy() }))
        .collect();
    Ok(json!({
        "count": n,
        "pairs": pairs_json,
        "items": items_json,
        "message": format!("Renamed {n} item(s)"),
        "can_undo": can_undo,
        "can_redo": can_redo,
    }))
}

fn cmd_batch_move(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let arr = params
        .get("pairs")
        .and_then(|v| v.as_array())
        .ok_or_else(|| "Missing array parameter 'pairs'".to_string())?;
    let mut pairs: Vec<(PathBuf, PathBuf)> = Vec::with_capacity(arr.len());
    for item in arr {
        let from_s = item
            .get("from")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "Each pair requires non-empty 'from'".to_string())?;
        let to_s = item
            .get("to")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "Each pair requires non-empty 'to'".to_string())?;
        let from_p = PathBuf::from(from_s);
        let to_p = PathBuf::from(to_s);
        if !from_p.exists() && from_p.symlink_metadata().is_err() {
            return Err(format!("Source '{}' does not exist", from_p.display()));
        }
        if fs_ops::is_same_or_descendant(&from_p, &to_p) {
            return Err(format!(
                "Cannot move '{}' inside itself ('{}')",
                from_p.display(),
                to_p.display()
            ));
        }
        if from_p != to_p {
            pairs.push((from_p, to_p));
        }
    }
    batch_move_pairs(&pairs)?;
    let n = pairs.len();
    if n > 0 {
        push_undo(
            state,
            UndoAction::Moved {
                label: format!("Batch move {n} item(s)"),
                pairs: pairs.clone(),
            },
        );
    }
    let (can_undo, can_redo) = undo_flags(state);
    Ok(json!({
        "count": n,
        "message": format!("Moved {n} item(s)"),
        "can_undo": can_undo,
        "can_redo": can_redo,
    }))
}

fn cmd_find_duplicates(params: &Value, state: &SharedDaemon) -> Result<Value, String> {
    let dir = expand_path(&req_str(params, "path")?);
    let recursive = params
        .get("recursive")
        .and_then(|v| v.as_bool())
        .unwrap_or(true);
    let min_bytes = params
        .get("min_bytes")
        .and_then(|v| v.as_u64())
        .unwrap_or(1);
    let max_groups = params
        .get("max_groups")
        .and_then(|v| v.as_u64())
        .unwrap_or(50)
        .clamp(1, 200) as usize;

    let cancel = Arc::new(AtomicBool::new(false));
    if let Ok(mut st) = state.lock()
        && let Some(prev) = st.active_duplicates_cancel.replace(cancel.clone())
    {
        prev.store(true, Ordering::Relaxed);
    }

    let report = disk_usage::find_duplicates(&dir, recursive, min_bytes, max_groups, &cancel)?;
    let groups_json: Vec<Value> = report
        .groups
        .into_iter()
        .map(|g| {
            let file_strs: Vec<String> = g
                .files
                .into_iter()
                .map(|p| p.to_string_lossy().to_string())
                .collect();
            json!({
                "hash": g.hash,
                "size_bytes": g.size_bytes,
                "size_label": format_size(g.size_bytes),
                "wasted_bytes": g.wasted_bytes,
                "wasted_label": format_size(g.wasted_bytes),
                "files": file_strs,
            })
        })
        .collect();

    Ok(json!({
        "path": dir.to_string_lossy(),
        "group_count": groups_json.len(),
        "total_wasted_bytes": report.total_wasted_bytes,
        "total_wasted_label": format_size(report.total_wasted_bytes),
        "scanned_files": report.scanned_files,
        "cancelled": report.cancelled,
        "groups": groups_json,
    }))
}

fn opt_str(params: &Value, key: &str) -> Option<String> {
    params
        .get(key)
        .and_then(|v| v.as_str())
        .map(ToOwned::to_owned)
}

fn opt_nonempty_str(params: &Value, key: &str) -> Option<String> {
    params
        .get(key)
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned)
}

fn req_paths(params: &Value, key: &str) -> Result<Vec<PathBuf>, String> {
    let arr = params
        .get(key)
        .and_then(|v| v.as_array())
        .ok_or_else(|| format!("Missing array parameter '{key}'"))?;
    let paths: Vec<PathBuf> = arr
        .iter()
        .filter_map(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .collect();
    if paths.is_empty() {
        return Err(format!("Parameter '{key}' is empty"));
    }
    Ok(paths)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn overlay_daemon_rpc_handles_list_fileops_undo_redo_search_and_preview() {
        let base =
            std::env::temp_dir().join(format!("alis-files-daemon-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let state = Arc::new(Mutex::new(DaemonState::default()));

        // init
        let init = handle_command("init", &json!({}), &state).unwrap();
        assert!(init["home"].as_str().is_some());
        assert!(init["places"].as_array().is_some());

        // mkdir + mkfile + Yazi create (trailing '/' -> folder, else file) + rename
        handle_command("mkdir", &json!({ "dir": base, "name": "alpha" }), &state).unwrap();
        handle_command("mkfile", &json!({ "dir": base, "name": "notes.md" }), &state).unwrap();
        let yazi_dir =
            handle_command("create", &json!({ "dir": base, "name": "yazi_dir/" }), &state).unwrap();
        assert_eq!(yazi_dir["is_dir"], true);
        assert!(base.join("yazi_dir").is_dir());
        let yazi_file =
            handle_command("create", &json!({ "dir": base, "name": "yazi.txt" }), &state).unwrap();
        assert_eq!(yazi_file["is_dir"], false);
        assert!(base.join("yazi.txt").is_file());
        fs::write(base.join("notes.md"), "Alis Overlay Preview\nLine 2\n").unwrap();

        let list = handle_command("list", &json!({ "path": base }), &state).unwrap();
        let entries = list["entries"].as_array().unwrap();
        assert_eq!(entries.len(), 4);
        assert_eq!(entries[0]["name"], "alpha");
        assert_eq!(entries[0]["is_dir"], true);

        // read_text_preview + binary check
        let prev = handle_command(
            "read_text_preview",
            &json!({ "path": base.join("notes.md") }),
            &state,
        )
        .unwrap();
        assert_eq!(prev["binary"], false);
        assert!(prev["text"].as_str().unwrap().contains("Alis Overlay Preview"));

        let bin_path = base.join("bin.dat");
        fs::write(&bin_path, b"\x00\x01\x02ELF").unwrap();
        let prev_bin =
            handle_command("read_text_preview", &json!({ "path": bin_path }), &state).unwrap();
        assert_eq!(prev_bin["binary"], true);

        // rename + undo + redo
        handle_command(
            "rename",
            &json!({ "path": base.join("notes.md"), "new_name": "renamed.md" }),
            &state,
        )
        .unwrap();
        assert!(base.join("renamed.md").is_file());
        handle_command("undo", &json!({}), &state).unwrap();
        assert!(base.join("notes.md").is_file());
        handle_command("redo", &json!({}), &state).unwrap();
        assert!(base.join("renamed.md").is_file());

        // recursive search
        let srch = handle_command(
            "search",
            &json!({ "path": base, "query": "renamed" }),
            &state,
        )
        .unwrap();
        assert_eq!(srch["entries"].as_array().unwrap().len(), 1);

        // non-existent path recovers cleanly to nearest ancestor
        let missing = handle_command(
            "list",
            &json!({ "path": base.join("does/not/exist") }),
            &state,
        )
        .unwrap();
        assert_eq!(missing["path"], base.to_string_lossy().as_ref());

        // properties + set_permissions + checksum
        let props_res = handle_command(
            "properties",
            &json!({ "path": base.join("renamed.md"), "git_status": "Modified" }),
            &state,
        )
        .unwrap();
        assert_eq!(props_res["properties"]["name"], "renamed.md");
        assert_eq!(props_res["properties"]["git_status"], "Modified");

        let perm_res = handle_command(
            "set_permissions",
            &json!({ "path": base.join("renamed.md"), "mode": 0o755 }),
            &state,
        )
        .unwrap();
        assert_eq!(perm_res["properties"]["mode"].as_u64(), Some(0o755));

        let sum_res = handle_command(
            "checksum",
            &json!({ "path": base.join("renamed.md"), "algo": "sha256" }),
            &state,
        )
        .unwrap();
        assert_eq!(sum_res["digest"].as_str().unwrap().len(), 64);

        // unknown command returns clear error
        assert!(handle_command("not_a_cmd", &json!({}), &state).is_err());

        // mtime-cached trash counter tracks additions and removals accurately
        let trash_dir = base.join("trash_sim");
        fs::create_dir_all(&trash_dir).unwrap();
        assert_eq!(count_trash_items_in(&trash_dir), 0);
        fs::write(trash_dir.join("a.txt"), "1").unwrap();
        assert_eq!(count_trash_items_in(&trash_dir), 1);
        assert_eq!(count_trash_items_in(&trash_dir), 1);
        fs::remove_file(trash_dir.join("a.txt")).unwrap();
        assert_eq!(count_trash_items_in(&trash_dir), 0);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn overlay_daemon_wave1a_bulk_rename_batch_move_duplicates_and_socket() {
        let base =
            std::env::temp_dir().join(format!("alis-files-wave1a-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("sub")).unwrap();

        let f1 = base.join("report_old_1.txt");
        let f2 = base.join("report_old_2.txt");
        let dup1 = base.join("dupA.bin");
        let dup2 = base.join("sub/dupB.bin");
        let uniq = base.join("unique.bin");
        fs::write(&f1, b"alpha").unwrap();
        fs::write(&f2, b"beta").unwrap();
        fs::write(&dup1, vec![42u8; 9000]).unwrap();
        fs::write(&dup2, vec![42u8; 9000]).unwrap();
        fs::write(&uniq, vec![7u8; 9000]).unwrap();

        let state = Arc::new(Mutex::new(DaemonState::default()));

        // bulk_rename_preview + bulk_rename_apply + undo
        let prev = handle_command(
            "bulk_rename_preview",
            &json!({
                "paths": [f1, f2],
                "find": "old",
                "replace": "new",
                "case_transform": "uppercase",
            }),
            &state,
        )
        .unwrap();
        assert_eq!(prev["conflict_count"].as_u64(), Some(0));
        let applied = handle_command(
            "bulk_rename_apply",
            &json!({
                "paths": [base.join("report_old_1.txt"), base.join("report_old_2.txt")],
                "find": "old",
                "replace": "new",
            }),
            &state,
        )
        .unwrap();
        assert_eq!(applied["count"].as_u64(), Some(2));
        assert!(base.join("report_new_1.txt").is_file());
        assert!(base.join("report_new_2.txt").is_file());
        handle_command("undo", &json!({}), &state).unwrap();
        assert!(base.join("report_old_1.txt").is_file());
        assert!(base.join("report_old_2.txt").is_file());

        // batch_move + undo
        let moved_res = handle_command(
            "batch_move",
            &json!({
                "pairs": [
                    { "from": base.join("report_old_1.txt"), "to": base.join("sub/report_old_1.txt") },
                ]
            }),
            &state,
        )
        .unwrap();
        assert_eq!(moved_res["count"].as_u64(), Some(1));
        assert!(base.join("sub/report_old_1.txt").is_file());
        handle_command("undo", &json!({}), &state).unwrap();
        assert!(base.join("report_old_1.txt").is_file());

        // find_duplicates
        let dup_res = handle_command(
            "find_duplicates",
            &json!({ "path": base, "recursive": true, "min_bytes": 1 }),
            &state,
        )
        .unwrap();
        assert_eq!(dup_res["group_count"].as_u64(), Some(1));
        assert_eq!(dup_res["total_wasted_bytes"].as_u64(), Some(9000));

        // Peer-authenticated Unix socket listener + live RPC + multi-instance safety
        let sock_path = base.join("test-daemon.sock");
        let writer: SharedWriter = Arc::new(Mutex::new(BufWriter::new(io::stdout())));
        let _guard = start_unix_socket_listener(sock_path.clone(), state.clone(), writer.clone()).unwrap();
        // Second instance must NOT steal or unlink a live socket!
        assert!(start_unix_socket_listener(sock_path.clone(), state.clone(), writer).is_none());
        let meta = fs::metadata(&sock_path).unwrap();
        assert_eq!(meta.permissions().mode() & 0o777, 0o600);
        let mut stream = UnixStream::connect(&sock_path).unwrap();
        stream
            .write_all(
                serde_json::to_string(&json!({
                    "id": 9,
                    "cmd": "mkdir",
                    "params": { "dir": base, "name": "from_sock" }
                }))
                .unwrap()
                .as_bytes(),
            )
            .unwrap();
        stream.write_all(b"\n").unwrap();
        stream.flush().unwrap();
        let mut line = String::new();
        let mut br = BufReader::new(stream);
        br.read_line(&mut line).unwrap();
        let resp: Value = serde_json::from_str(line.trim()).unwrap();
        assert_eq!(resp["id"], 9);
        assert_eq!(resp["ok"], true);
        assert!(base.join("from_sock").is_dir());

        drop(_guard);
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn overlay_daemon_conflicts_symlinks_and_restore_errors() {
        let base =
            std::env::temp_dir().join(format!("alis-files-daemon-new-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("src")).unwrap();
        fs::create_dir_all(base.join("dst")).unwrap();

        let src_file = base.join("src/item.txt");
        let dst_file = base.join("dst/item.txt");
        fs::write(&src_file, "new-content").unwrap();
        fs::write(&dst_file, "old-content").unwrap();

        let state = Arc::new(Mutex::new(DaemonState::default()));

        // check_conflicts detects collision
        let chk = handle_command(
            "check_conflicts",
            &json!({ "paths": [src_file], "dest_dir": base.join("dst"), "is_move": false }),
            &state,
        )
        .unwrap();
        assert_eq!(chk["has_conflicts"], true);
        assert_eq!(chk["count"], 1);

        // copy with conflict_policy = skip preserves old content
        let skip_res = handle_command(
            "copy",
            &json!({
                "paths": [src_file],
                "dest_dir": base.join("dst"),
                "conflict_policy": "skip"
            }),
            &state,
        )
        .unwrap();
        assert_eq!(skip_res["count"], 0);
        assert_eq!(fs::read_to_string(&dst_file).unwrap(), "old-content");

        // copy with conflict_policy = replace overwrites cleanly
        let rep_res = handle_command(
            "copy",
            &json!({
                "paths": [src_file],
                "dest_dir": base.join("dst"),
                "conflict_policy": "replace"
            }),
            &state,
        )
        .unwrap();
        assert_eq!(rep_res["count"], 1);
        assert_eq!(fs::read_to_string(&dst_file).unwrap(), "new-content");

        // create_symlink + resolve_symlink + undo
        let sym_res = handle_command(
            "create_symlink",
            &json!({ "target": src_file, "dest_dir": base.join("dst"), "name": "item_link" }),
            &state,
        )
        .unwrap();
        let sym_path = PathBuf::from(sym_res["created"].as_str().unwrap());
        assert!(sym_path.symlink_metadata().unwrap().file_type().is_symlink());
        let resolved = handle_command(
            "resolve_symlink",
            &json!({ "path": sym_path }),
            &state,
        )
        .unwrap();
        assert_eq!(
            PathBuf::from(resolved["target"].as_str().unwrap()),
            src_file.canonicalize().unwrap()
        );
        handle_command("undo", &json!({}), &state).unwrap();
        assert!(sym_path.symlink_metadata().is_err());
        // Redo restores the trashed symlink back into `base` so the test leaves zero Trash pollution.
        handle_command("redo", &json!({}), &state).unwrap();
        assert!(sym_path.symlink_metadata().unwrap().file_type().is_symlink());

        // Lazy `folder_has_audio` detects audio folders without slowing down `list`
        let album_dir = base.join("album");
        fs::create_dir_all(&album_dir).unwrap();
        fs::write(album_dir.join("song.flac"), b"flac").unwrap();
        let has_aud = handle_command("folder_has_audio", &json!({ "path": album_dir }), &state).unwrap();
        assert_eq!(has_aud["has_audio"], true);
        let no_aud = handle_command("folder_has_audio", &json!({ "path": base.join("src") }), &state).unwrap();
        assert_eq!(no_aud["has_audio"], false);

        // restore of non-existent trash item now returns an error (never silently "Restored 0 item(s)")
        let bad_restore = handle_command(
            "restore",
            &json!({ "paths": [base.join("does-not-exist")] }),
            &state,
        );
        assert!(bad_restore.is_err());

        // Pipelined async_meta init returns initial_list immediately without blocking on drives/trash
        let init_res = handle_command(
            "init",
            &json!({
                "async_meta": true,
                "include_initial_list": true,
                "path": base.join("album"),
            }),
            &state,
        )
        .unwrap();
        assert!(init_res["home"].is_string());
        assert_eq!(init_res["drives"].as_array().unwrap().len(), 0);
        assert!(init_res["trash_count"].is_null());
        assert!(state.lock().unwrap().async_events_armed.load(Ordering::Acquire));
        let init_list = &init_res["initial_list"];
        assert_eq!(init_list["path"], base.join("album").to_string_lossy().as_ref());
        assert_eq!(init_list["entries"].as_array().unwrap().len(), 1);
        assert!(init_list["trash_count"].is_null());

        // `get_state` reports active/secondary pane paths tracked across list & watch calls
        let _ = handle_command(
            "watch",
            &json!({ "pane": "secondary", "path": base.join("src") }),
            &state,
        )
        .unwrap();
        let st_res = handle_command("get_state", &json!({}), &state).unwrap();
        assert_eq!(st_res["activePath"], base.join("album").to_string_lossy().as_ref());
        assert_eq!(st_res["splitActive"], true);
        assert_eq!(st_res["secondaryPath"], base.join("src").to_string_lossy().as_ref());
        assert_eq!(st_res["via"], "socket");

        // `delete_permanent` continues past a failing/missing item and deletes remaining valid items
        let del_valid = base.join("del_valid.txt");
        let del_missing = base.join("del_missing.txt");
        fs::write(&del_valid, "delete-me").unwrap();
        let del_partial = handle_command(
            "delete_permanent",
            &json!({ "paths": [del_missing, del_valid] }),
            &state,
        )
        .unwrap();
        assert_eq!(del_partial["deleted"], 1);
        assert_eq!(del_partial["failed"], 1);
        assert_eq!(del_partial["is_error"], true);
        assert_eq!(del_partial["errors"].as_array().unwrap().len(), 1);
        assert!(!del_valid.exists());

        // `trash` continues past a failing/missing item, retains Undo for succeeded items, and reports errors
        let tr_valid = base.join("trash_valid.txt");
        let tr_missing = base.join("trash_missing.txt");
        fs::write(&tr_valid, "trash-and-undo").unwrap();
        let tr_partial = handle_command(
            "trash",
            &json!({ "paths": [tr_missing, tr_valid] }),
            &state,
        )
        .unwrap();
        assert_eq!(tr_partial["count"], 1);
        assert_eq!(tr_partial["failed"], 1);
        assert_eq!(tr_partial["is_error"], true);
        assert_eq!(tr_partial["can_undo"], true);
        assert!(!tr_valid.exists());
        let undo_res = handle_command("undo", &json!({}), &state).unwrap();
        assert!(undo_res["message"].as_str().unwrap_or("").contains("Undid"));
        assert_eq!(fs::read_to_string(&tr_valid).unwrap(), "trash-and-undo");

        // `resolve_reopen_tab` skips deleted directories from the top of the LIFO stack
        let keep_dir = base.join("reopen_keep");
        let gone_dir = base.join("reopen_gone");
        fs::create_dir_all(&keep_dir).unwrap();
        let resolved = handle_command(
            "resolve_reopen_tab",
            &json!({ "paths": [base.to_string_lossy(), keep_dir.to_string_lossy(), gone_dir.to_string_lossy()] }),
            &state,
        )
        .unwrap();
        assert_eq!(resolved["path"], keep_dir.to_string_lossy().as_ref());
        let rem = resolved["remaining"].as_array().unwrap();
        assert_eq!(rem.len(), 1);
        assert_eq!(rem[0], base.to_string_lossy().as_ref());
        let empty_resolved = handle_command(
            "resolve_reopen_tab",
            &json!({ "paths": [gone_dir.to_string_lossy()] }),
            &state,
        )
        .unwrap();
        assert_eq!(empty_resolved["path"], "");
        assert_eq!(empty_resolved["remaining"].as_array().unwrap().len(), 0);

        // `cmd_list` honors portal `filter_patterns` and `directory_only`
        let flt_dir = base.join("flt");
        fs::create_dir_all(flt_dir.join("sub")).unwrap();
        fs::write(flt_dir.join("photo.png"), "png").unwrap();
        fs::write(flt_dir.join("notes.txt"), "txt").unwrap();
        let flt_res = handle_command(
            "list",
            &json!({ "path": flt_dir, "filter_patterns": [[0, "*.png"]] }),
            &state,
        )
        .unwrap();
        let flt_names: Vec<&str> = flt_res["entries"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|e| e["name"].as_str())
            .collect();
        assert_eq!(flt_names, vec!["sub", "photo.png"]);
        let dir_only_res = handle_command(
            "list",
            &json!({ "path": flt_dir, "directory_only": true }),
            &state,
        )
        .unwrap();
        let dir_names: Vec<&str> = dir_only_res["entries"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|e| e["name"].as_str())
            .collect();
        assert_eq!(dir_names, vec!["sub"]);

        // Socket `portal_open` -> ack -> `portal_respond` and `portal_cancel` roundtrips
        let portal_sock = base.join("portal-bridge.sock");
        let portal_writer: SharedWriter = Arc::new(Mutex::new(BufWriter::new(io::stdout())));
        let _portal_guard =
            start_unix_socket_listener(portal_sock.clone(), state.clone(), portal_writer).unwrap();
        let mut s1 = UnixStream::connect(&portal_sock).unwrap();
        writeln!(
            s1,
            "{}",
            json!({
                "id": 77,
                "cmd": "portal_open",
                "params": { "request_id": "req-ok", "kind": "open_file" }
            })
        )
        .unwrap();
        s1.flush().unwrap();
        let mut r1 = BufReader::new(s1.try_clone().unwrap());
        let mut ack_line = String::new();
        r1.read_line(&mut ack_line).unwrap();
        let ack_v: Value = serde_json::from_str(&ack_line).unwrap();
        assert_eq!(ack_v["id"], 77);
        assert_eq!(ack_v["ack"], true);
        let target_png = flt_dir.join("photo.png");
        let resp_res = handle_command(
            "portal_respond",
            &json!({
                "request_id": "req-ok",
                "response": 0,
                "paths": [target_png],
                "choices": [["opt", "true"]]
            }),
            &state,
        )
        .unwrap();
        assert_eq!(resp_res["delivered"], true);
        let mut done_line = String::new();
        r1.read_line(&mut done_line).unwrap();
        let done_v: Value = serde_json::from_str(&done_line).unwrap();
        assert_eq!(done_v["ok"], true);
        assert_eq!(done_v["data"]["response"], 0);
        assert_eq!(done_v["data"]["writable"], true);
        assert!(
            done_v["data"]["uris"][0]
                .as_str()
                .unwrap_or("")
                .ends_with("/flt/photo.png")
        );

        let mut s2 = UnixStream::connect(&portal_sock).unwrap();
        writeln!(
            s2,
            "{}",
            json!({
                "id": 78,
                "cmd": "portal_open",
                "params": { "request_id": "req-cancel", "kind": "save_file" }
            })
        )
        .unwrap();
        s2.flush().unwrap();
        let mut r2 = BufReader::new(s2.try_clone().unwrap());
        let mut ack2 = String::new();
        r2.read_line(&mut ack2).unwrap();
        assert_eq!(
            serde_json::from_str::<Value>(&ack2).unwrap()["ack"],
            true
        );
        let cancel_res = handle_command(
            "portal_cancel",
            &json!({ "request_id": "req-cancel" }),
            &state,
        )
        .unwrap();
        assert_eq!(cancel_res["cancelled"], true);
        let mut done2 = String::new();
        r2.read_line(&mut done2).unwrap();
        let done2_v: Value = serde_json::from_str(&done2).unwrap();
        assert_eq!(done2_v["data"]["response"], 2);

        drop(_portal_guard);
        let _ = fs::remove_dir_all(&base);
    }
}
