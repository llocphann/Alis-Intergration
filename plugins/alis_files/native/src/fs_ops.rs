use chrono::Local;
use regex::Regex;
use std::collections::{HashMap, HashSet};
use std::ffi::{CString, OsStr, OsString};
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

pub fn is_permission_error(err: &io::Error) -> bool {
    err.kind() == io::ErrorKind::PermissionDenied || matches!(err.raw_os_error(), Some(1 | 13))
}

fn pkexec_error_message(code: Option<i32>, stderr: &str) -> String {
    let lower = stderr.to_ascii_lowercase();
    if code == Some(126) || lower.contains("dismissed") || lower.contains("request dismissed") {
        return "Authentication cancelled".into();
    }
    if code == Some(127) {
        return "Polkit authentication failed or pkexec is unavailable".into();
    }
    let msg = stderr.trim();
    if !msg.is_empty() {
        return msg.to_string();
    }
    match code {
        Some(c) => format!("Elevated command failed (exit status {c})"),
        None => "Elevated command terminated unexpectedly".into(),
    }
}

/// Runs `<program>` via `pkexec` using positional arguments (never shell interpolation).
pub fn run_pkexec<S: AsRef<OsStr>>(program: &str, args: &[S]) -> Result<(), String> {
    let out = Command::new("pkexec")
        .stdin(Stdio::null())
        .arg(program)
        .args(args)
        .output()
        .map_err(|e| format!("Failed launching pkexec: {e}"))?;
    if out.status.success() {
        return Ok(());
    }
    let stderr = String::from_utf8_lossy(&out.stderr);
    Err(pkexec_error_message(out.status.code(), &stderr))
}

#[derive(Debug, Clone)]
pub enum UndoAction {
    /// Created paths (new file/folder, paste copy, extract) -> undo trashes them.
    Created { label: String, paths: Vec<PathBuf> },
    /// Moved/renamed `(from -> to)` pairs -> undo moves `to -> from`.
    Moved {
        label: String,
        pairs: Vec<(PathBuf, PathBuf)>,
    },
    /// Trashed `(original_path, trash_file_path, trash_info_path)` -> undo restores.
    Trashed {
        label: String,
        items: Vec<TrashedRecord>,
    },
}

#[derive(Debug, Clone)]
pub struct TrashedRecord {
    pub original: PathBuf,
    pub trash_file: PathBuf,
    pub trash_info: PathBuf,
}

#[derive(Debug, Default)]
pub struct UndoManager {
    undo_stack: Vec<UndoAction>,
    redo_stack: Vec<UndoAction>,
}

impl UndoManager {
    pub fn push(&mut self, action: UndoAction) {
        self.undo_stack.push(action);
        if self.undo_stack.len() > 64 {
            self.undo_stack.remove(0);
        }
        self.redo_stack.clear();
    }

    pub fn can_undo(&self) -> bool {
        !self.undo_stack.is_empty()
    }

    #[allow(dead_code)]
    pub fn can_redo(&self) -> bool {
        !self.redo_stack.is_empty()
    }

    fn apply_step(
        src_stack: &mut Vec<UndoAction>,
        dst_stack: &mut Vec<UndoAction>,
        reverse_moves: bool,
        verb: &str,
    ) -> Result<Option<String>, String> {
        let Some(action) = src_stack.last().cloned() else {
            return Ok(None);
        };
        match action {
            UndoAction::Moved { label, pairs } => {
                if reverse_moves {
                    let reversed: Vec<(PathBuf, PathBuf)> = pairs
                        .iter()
                        .rev()
                        .map(|(from, to)| (to.clone(), from.clone()))
                        .collect();
                    batch_move_pairs(&reversed)?;
                } else {
                    batch_move_pairs(&pairs)?;
                }
                let _ = src_stack.pop();
                dst_stack.push(UndoAction::Moved {
                    label: label.clone(),
                    pairs,
                });
                Ok(Some(format!("{verb} {label}")))
            }
            UndoAction::Trashed { label, items } => {
                let mut restored = Vec::new();
                let mut remaining_rev = Vec::new();
                let mut first_err: Option<String> = None;
                for rec in items.iter().rev() {
                    match restore_trashed_record(rec) {
                        Ok(target) => restored.push(target),
                        Err(e) => {
                            if first_err.is_none() {
                                first_err = Some(e);
                            }
                            remaining_rev.push(rec.clone());
                        }
                    }
                }
                if let Some(err) = first_err {
                    if !restored.is_empty() {
                        remaining_rev.reverse();
                        if remaining_rev.is_empty() {
                            let _ = src_stack.pop();
                        } else if let Some(top) = src_stack.last_mut() {
                            *top = UndoAction::Trashed {
                                label: label.clone(),
                                items: remaining_rev,
                            };
                        }
                        dst_stack.push(UndoAction::Created {
                            label: label.clone(),
                            paths: restored,
                        });
                    }
                    return Err(err);
                }
                let _ = src_stack.pop();
                dst_stack.push(UndoAction::Created {
                    label: label.clone(),
                    paths: restored,
                });
                Ok(Some(format!("{verb} {label}")))
            }
            UndoAction::Created { label, paths } => {
                let existing: Vec<PathBuf> = paths
                    .iter()
                    .rev()
                    .filter(|p| path_exists_or_symlink(p))
                    .cloned()
                    .collect();
                let outcome = trash_batch_partial(&existing)?;
                if let Some((_, err)) = outcome.failed.first() {
                    let err_msg = format!("Trash failed: {err}");
                    if !outcome.trashed.is_empty() {
                        let remaining: Vec<PathBuf> =
                            outcome.failed.into_iter().map(|(p, _)| p).rev().collect();
                        if remaining.is_empty() {
                            let _ = src_stack.pop();
                        } else if let Some(top) = src_stack.last_mut() {
                            *top = UndoAction::Created {
                                label: label.clone(),
                                paths: remaining,
                            };
                        }
                        dst_stack.push(UndoAction::Trashed {
                            label: label.clone(),
                            items: outcome.trashed,
                        });
                    }
                    return Err(err_msg);
                }
                let _ = src_stack.pop();
                dst_stack.push(UndoAction::Trashed {
                    label: label.clone(),
                    items: outcome.trashed,
                });
                Ok(Some(format!("{verb} {label}")))
            }
        }
    }

    pub fn undo(&mut self) -> Result<Option<String>, String> {
        Self::apply_step(&mut self.undo_stack, &mut self.redo_stack, true, "Undid")
    }

    pub fn redo(&mut self) -> Result<Option<String>, String> {
        Self::apply_step(&mut self.redo_stack, &mut self.undo_stack, false, "Redid")
    }
}

pub fn unique_destination(desired: &Path) -> PathBuf {
    let is_dir = fs::symlink_metadata(desired)
        .map(|m| m.is_dir())
        .unwrap_or(false);
    unique_destination_for(desired, is_dir)
}

pub fn unique_destination_for(desired: &Path, is_dir: bool) -> PathBuf {
    unique_destination_avoiding(desired, is_dir, None)
}

fn unique_destination_avoiding(
    desired: &Path,
    is_dir: bool,
    reserved: Option<&HashSet<PathBuf>>,
) -> PathBuf {
    let is_taken = |p: &Path| {
        path_exists_or_symlink(p) || reserved.is_some_and(|set| set.contains(p))
    };
    if !is_taken(desired) {
        return desired.to_path_buf();
    }
    let parent = desired.parent().unwrap_or_else(|| Path::new("/"));
    let file_name = desired
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "item".into());
    let (stem, ext) = if is_dir {
        (file_name, String::new())
    } else {
        split_name_ext(&file_name)
    };
    for idx in 1..10_000 {
        let candidate_name = if ext.is_empty() {
            format!("{stem} ({idx})")
        } else {
            format!("{stem} ({idx}).{ext}")
        };
        let candidate = parent.join(candidate_name);
        if !is_taken(&candidate) {
            return candidate;
        }
    }
    desired.to_path_buf()
}

pub fn split_name_ext(name: &str) -> (String, String) {
    if name.starts_with('.') && name[1..].find('.').is_none() {
        return (name.to_string(), String::new());
    }
    if let Some(dot) = name.rfind('.')
        && dot > 0
    {
        return (name[..dot].to_string(), name[dot + 1..].to_string());
    }
    (name.to_string(), String::new())
}

pub fn path_exists_or_symlink(p: &Path) -> bool {
    p.exists() || p.symlink_metadata().is_ok()
}

pub fn is_same_or_descendant(src: &Path, dst: &Path) -> bool {
    let canon_src = match src.canonicalize() {
        Ok(p) => p,
        Err(_) => return dst.starts_with(src),
    };
    let canon_dst = dst.canonicalize().ok().or_else(|| {
        dst.parent()
            .and_then(|p| p.canonicalize().ok())
            .map(|p| match dst.file_name() {
                Some(n) => p.join(n),
                None => p,
            })
    });
    match canon_dst {
        Some(cd) => cd == canon_src || cd.starts_with(&canon_src),
        None => dst.starts_with(src),
    }
}

#[repr(C)]
struct Timespec {
    tv_sec: i64,
    tv_nsec: i64,
}

fn preserve_timestamps(src_meta: &fs::Metadata, dst: &Path) {
    const AT_FDCWD: i32 = -100;
    const AT_SYMLINK_NOFOLLOW: i32 = 0x100;
    unsafe extern "C" {
        fn utimensat(
            dirfd: i32,
            pathname: *const core::ffi::c_char,
            times: *const Timespec,
            flags: i32,
        ) -> i32;
    }
    let Ok(c_dst) = CString::new(dst.as_os_str().as_bytes()) else {
        return;
    };
    let times = [
        Timespec {
            tv_sec: src_meta.atime(),
            tv_nsec: src_meta.atime_nsec(),
        },
        Timespec {
            tv_sec: src_meta.mtime(),
            tv_nsec: src_meta.mtime_nsec(),
        },
    ];
    unsafe {
        let _ = utimensat(AT_FDCWD, c_dst.as_ptr(), times.as_ptr(), AT_SYMLINK_NOFOLLOW);
    }
}

fn make_tree_writable(path: &Path) {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return;
    };
    if meta.file_type().is_symlink() {
        return;
    }
    if meta.is_dir() {
        let mode = meta.permissions().mode();
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(mode | 0o700));
        if let Ok(rd) = fs::read_dir(path) {
            for ent in rd.flatten() {
                make_tree_writable(&ent.path());
            }
        }
    }
}

/// Removes a path (recursively for directories), ensuring owned read-only directories
/// we created during a partial copy are made writable before cleanup.
fn remove_partial_cleanup(path: &Path) {
    if remove_permanent(path).is_err() {
        make_tree_writable(path);
        let _ = remove_permanent(path);
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConflictPolicy {
    KeepBoth,
    Replace,
    Skip,
    Merge,
}

impl ConflictPolicy {
    pub fn from_str_opt(raw: Option<&str>) -> Self {
        match raw.map(|s| s.trim().to_ascii_lowercase()).as_deref() {
            Some("replace" | "overwrite") => Self::Replace,
            Some("skip") => Self::Skip,
            Some("merge") => Self::Merge,
            _ => Self::KeepBoth,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ConflictEntry {
    pub source: PathBuf,
    pub destination: PathBuf,
    pub src_is_dir: bool,
    pub dst_is_dir: bool,
    pub src_size: u64,
    pub dst_size: u64,
}

#[derive(Debug, Clone)]
pub struct PlannedTransfer {
    pub source: PathBuf,
    pub destination: PathBuf,
    pub policy: ConflictPolicy,
}

pub type TransferProgressCallback = Arc<dyn Fn(&TransferProgress) + Send + Sync>;

pub struct TransferProgress {
    pub bytes_done: AtomicU64,
    pub bytes_total: AtomicU64,
    pub items_done: AtomicU64,
    pub items_total: AtomicU64,
    pub cancelled: Arc<AtomicBool>,
    pub current_item: Mutex<String>,
    on_update: Option<TransferProgressCallback>,
}

impl TransferProgress {
    pub fn new(
        items_total: u64,
        bytes_total: u64,
        cancelled: Arc<AtomicBool>,
        on_update: Option<TransferProgressCallback>,
    ) -> Arc<Self> {
        Arc::new(Self {
            bytes_done: AtomicU64::new(0),
            bytes_total: AtomicU64::new(bytes_total),
            items_done: AtomicU64::new(0),
            items_total: AtomicU64::new(items_total),
            cancelled,
            current_item: Mutex::new(String::new()),
            on_update,
        })
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Relaxed)
    }

    pub fn set_current(&self, name: &str) {
        if let Ok(mut g) = self.current_item.lock() {
            *g = name.to_string();
        }
        self.notify();
    }

    pub fn notify(&self) {
        if let Some(ref cb) = self.on_update {
            cb(self);
        }
    }
}

pub fn estimate_transfer_bytes(paths: &[PathBuf]) -> u64 {
    let mut total = 0u64;
    let mut visited = 0usize;
    let mut stack: Vec<PathBuf> = paths.to_vec();
    while let Some(cur) = stack.pop() {
        visited += 1;
        if visited > 50_000 {
            break;
        }
        let Ok(meta) = fs::symlink_metadata(&cur) else {
            continue;
        };
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            if let Ok(rd) = fs::read_dir(&cur) {
                for ent in rd.flatten() {
                    stack.push(ent.path());
                }
            }
        } else if meta.is_file() {
            total = total.saturating_add(meta.len());
        }
    }
    total
}

/// Checks if any source in `sources` collides with an existing entry in `dest_dir`.
fn is_same_fs_entry(a: &Path, b: &Path) -> bool {
    if a == b {
        return true;
    }
    use std::os::unix::fs::MetadataExt;
    if let (Ok(ma), Ok(mb)) = (fs::symlink_metadata(a), fs::symlink_metadata(b))
        && ma.dev() == mb.dev()
        && ma.ino() == mb.ino()
    {
        return true;
    }
    if let (Some(pa), Some(na), Some(pb), Some(nb)) =
        (a.parent(), a.file_name(), b.parent(), b.file_name())
        && na == nb
        && let (Ok(ca), Ok(cb)) = (pa.canonicalize(), pb.canonicalize())
        && ca == cb
    {
        return true;
    }
    false
}

pub fn detect_transfer_conflicts(
    is_move: bool,
    sources: &[PathBuf],
    dest_dir: &Path,
) -> Result<Vec<ConflictEntry>, String> {
    if !dest_dir.is_dir() {
        return Err("Destination folder does not exist".into());
    }
    let mut conflicts = Vec::new();
    for src in sources {
        let Some(name) = src.file_name() else {
            continue;
        };
        let desired = dest_dir.join(name);
        let same_entry = is_same_fs_entry(src, &desired);
        if is_move && same_entry {
            continue;
        }
        let src_meta = fs::symlink_metadata(src).ok();
        let src_is_dir = src_meta
            .as_ref()
            .is_some_and(|m| m.is_dir() && !m.file_type().is_symlink());
        if src_is_dir && is_same_or_descendant(src, dest_dir) {
            return Err("Cannot move or copy a folder inside itself".into());
        }
        if path_exists_or_symlink(&desired) && !same_entry {
            let dst_meta = fs::symlink_metadata(&desired).ok();
            let dst_is_dir = dst_meta
                .as_ref()
                .is_some_and(|m| m.is_dir() && !m.file_type().is_symlink());
            conflicts.push(ConflictEntry {
                source: src.clone(),
                destination: desired,
                src_is_dir,
                dst_is_dir,
                src_size: src_meta.map(|m| if m.is_dir() { 0 } else { m.len() }).unwrap_or(0),
                dst_size: dst_meta.map(|m| if m.is_dir() { 0 } else { m.len() }).unwrap_or(0),
            });
        }
    }
    Ok(conflicts)
}

/// Plans concrete transfer destinations applying per-item overrides or `default_policy`.
pub fn plan_transfers(
    is_move: bool,
    sources: &[PathBuf],
    dest_dir: &Path,
    default_policy: ConflictPolicy,
    per_source: &HashMap<PathBuf, ConflictPolicy>,
) -> Result<Vec<PlannedTransfer>, String> {
    if !dest_dir.is_dir() {
        return Err("Destination folder does not exist".into());
    }
    let mut planned = Vec::with_capacity(sources.len());
    let mut reserved_targets: HashSet<PathBuf> = HashSet::new();
    for src in sources {
        let Some(name) = src.file_name() else {
            continue;
        };
        let desired = dest_dir.join(name);
        let same_entry = is_same_fs_entry(src, &desired);
        if is_move && same_entry {
            continue;
        }
        let src_is_dir = fs::symlink_metadata(src)
            .map(|m| m.is_dir() && !m.file_type().is_symlink())
            .unwrap_or(false);
        if src_is_dir && is_same_or_descendant(src, dest_dir) {
            return Err("Cannot move or copy a folder inside itself".into());
        }
        let policy = per_source.get(src).copied().unwrap_or(default_policy);
        let exists = path_exists_or_symlink(&desired) || reserved_targets.contains(&desired);
        let target = if !exists {
            desired
        } else if same_entry {
            // Copy into same directory (including via symlinked parent) always generates a distinct sibling name.
            unique_destination_avoiding(&desired, src_is_dir, Some(&reserved_targets))
        } else {
            match policy {
                ConflictPolicy::Skip => continue,
                ConflictPolicy::Replace => desired,
                ConflictPolicy::Merge => {
                    let dst_is_dir = fs::symlink_metadata(&desired)
                        .map(|m| m.is_dir() && !m.file_type().is_symlink())
                        .unwrap_or(false);
                    if src_is_dir && dst_is_dir {
                        desired
                    } else {
                        unique_destination_avoiding(&desired, src_is_dir, Some(&reserved_targets))
                    }
                }
                ConflictPolicy::KeepBoth => {
                    unique_destination_avoiding(&desired, src_is_dir, Some(&reserved_targets))
                }
            }
        };
        reserved_targets.insert(target.clone());
        planned.push(PlannedTransfer {
            source: src.clone(),
            destination: target,
            policy,
        });
    }
    Ok(planned)
}

fn copy_file_chunked(
    src: &Path,
    dst: &Path,
    meta: &fs::Metadata,
    progress: Option<&TransferProgress>,
) -> io::Result<()> {
    let mut reader = fs::File::open(src)?;
    let mut writer = fs::File::create(dst)?;
    let mut buf = [0u8; 64 * 1024];
    let mut last_notify_bytes = 0u64;
    loop {
        if let Some(p) = progress
            && p.is_cancelled()
        {
            drop(writer);
            let _ = fs::remove_file(dst);
            return Err(io::Error::new(io::ErrorKind::Interrupted, "Transfer cancelled"));
        }
        let n = match reader.read(&mut buf) {
            Ok(n) => n,
            Err(e) => {
                drop(writer);
                let _ = fs::remove_file(dst);
                return Err(e);
            }
        };
        if n == 0 {
            break;
        }
        if let Err(e) = writer.write_all(&buf[..n]) {
            drop(writer);
            let _ = fs::remove_file(dst);
            return Err(e);
        }
        if let Some(p) = progress {
            let done = p.bytes_done.fetch_add(n as u64, Ordering::Relaxed) + n as u64;
            if done.saturating_sub(last_notify_bytes) >= 256 * 1024 {
                last_notify_bytes = done;
                p.notify();
            }
        }
    }
    drop(writer);
    preserve_timestamps(meta, dst);
    let _ = fs::set_permissions(dst, meta.permissions());
    Ok(())
}

static TMP_SEQ: AtomicU64 = AtomicU64::new(1);

fn allocate_replace_backup(dst: &Path) -> io::Result<Option<PathBuf>> {
    if !path_exists_or_symlink(dst) {
        return Ok(None);
    }
    let parent = dst.parent().unwrap_or_else(|| Path::new("/"));
    let pid = std::process::id();
    let seq = TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let backup = unique_destination_for(&parent.join(format!(".alis-replace-bak-{pid}-{seq}")), true);
    fs::rename(dst, &backup)?;
    Ok(Some(backup))
}

fn finish_staged_replace<T>(
    dst: &Path,
    backup: Option<PathBuf>,
    res: io::Result<T>,
) -> io::Result<T> {
    match res {
        Ok(val) => {
            if let Some(bak) = backup
                && let Err(rm_err) = remove_permanent(&bak)
                && is_permission_error(&rm_err)
            {
                make_tree_writable(&bak);
                let _ = remove_permanent(&bak);
            }
            Ok(val)
        }
        Err(err) => {
            if let Some(bak) = backup {
                if path_exists_or_symlink(dst) {
                    remove_partial_cleanup(dst);
                }
                let _ = fs::rename(&bak, dst);
            }
            Err(err)
        }
    }
}

fn copy_recursive_impl(
    src: &Path,
    dst: &Path,
    merge: bool,
    replace: bool,
    progress: Option<&TransferProgress>,
) -> io::Result<()> {
    if let Some(p) = progress
        && p.is_cancelled()
    {
        return Err(io::Error::new(io::ErrorKind::Interrupted, "Transfer cancelled"));
    }
    let meta = fs::symlink_metadata(src)?;
    if meta.file_type().is_symlink() {
        let dst_exists = path_exists_or_symlink(dst);
        let dst_is_dir = dst_exists
            && fs::symlink_metadata(dst)
                .map(|m| m.is_dir() && !m.file_type().is_symlink())
                .unwrap_or(false);
        if merge && !replace && dst_is_dir {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "Cannot overwrite folder with symlink during merge",
            ));
        }
        let backup = if (replace || merge) && dst_exists {
            allocate_replace_backup(dst)?
        } else {
            None
        };
        let target = fs::read_link(src)?;
        let res = std::os::unix::fs::symlink(target, dst).map(|_| {
            preserve_timestamps(&meta, dst);
        });
        return finish_staged_replace(dst, backup, res);
    }
    if meta.is_dir() {
        if is_same_or_descendant(src, dst) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "Cannot copy a folder inside itself",
            ));
        }
        let dst_exists = path_exists_or_symlink(dst);
        let dst_is_dir = dst_exists
            && fs::symlink_metadata(dst)
                .map(|m| m.is_dir() && !m.file_type().is_symlink())
                .unwrap_or(false);
        let merging_existing_dir = merge && dst_is_dir;
        let backup = if dst_exists && !merging_existing_dir {
            if replace {
                allocate_replace_backup(dst)?
            } else {
                return Err(io::Error::new(
                    io::ErrorKind::AlreadyExists,
                    "Destination already exists",
                ));
            }
        } else {
            None
        };
        let created_dir = !merging_existing_dir;
        if created_dir {
            if let Err(err) = fs::create_dir_all(dst) {
                return finish_staged_replace(dst, backup, Err(err));
            }
            // Ensure freshly created directory is writable while populating children
            // (so copying read-only 0o555 directories succeeds cleanly).
            let _ = fs::set_permissions(dst, fs::Permissions::from_mode(0o700));
        }
        let res = (|| -> io::Result<()> {
            for entry in fs::read_dir(src)? {
                let entry = entry?;
                let child_src = entry.path();
                let child_dst = dst.join(entry.file_name());
                copy_recursive_impl(&child_src, &child_dst, merge, replace, progress)?;
            }
            Ok(())
        })();
        if let Err(err) = res {
            if created_dir {
                remove_partial_cleanup(dst);
            }
            return finish_staged_replace(dst, backup, Err(err));
        }
        preserve_timestamps(&meta, dst);
        if created_dir {
            let _ = fs::set_permissions(dst, meta.permissions());
        }
        finish_staged_replace(dst, backup, Ok(()))
    } else if meta.file_type().is_file() {
        let dst_exists = path_exists_or_symlink(dst);
        let dst_is_dir = dst_exists
            && fs::symlink_metadata(dst)
                .map(|m| m.is_dir() && !m.file_type().is_symlink())
                .unwrap_or(false);
        if merge && !replace && dst_is_dir {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "Cannot overwrite folder with file during merge",
            ));
        }
        let backup = if (replace || merge) && dst_exists {
            allocate_replace_backup(dst)?
        } else {
            None
        };
        let res = copy_file_chunked(src, dst, &meta, progress);
        finish_staged_replace(dst, backup, res)
    } else {
        Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Cannot copy special file (FIFO, socket, or device)",
        ))
    }
}

#[cfg(test)]
pub fn copy_recursive(src: &Path, dst: &Path) -> io::Result<()> {
    copy_recursive_impl(src, dst, false, false, None)
}

fn move_path_any_fs_impl(
    src: &Path,
    dst: &Path,
    merge: bool,
    replace: bool,
    progress: Option<&TransferProgress>,
) -> io::Result<()> {
    if src == dst {
        return Ok(());
    }
    let src_is_dir = fs::symlink_metadata(src)
        .map(|m| m.is_dir() && !m.file_type().is_symlink())
        .unwrap_or(false);
    let dst_exists = path_exists_or_symlink(dst);
    let dst_is_dir = dst_exists
        && fs::symlink_metadata(dst)
            .map(|m| m.is_dir() && !m.file_type().is_symlink())
            .unwrap_or(false);

    if merge && src_is_dir && dst_is_dir {
        if is_same_or_descendant(src, dst) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "Cannot move a folder inside itself",
            ));
        }
        for entry in fs::read_dir(src)? {
            let entry = entry?;
            let child_src = entry.path();
            let child_dst = dst.join(entry.file_name());
            move_path_any_fs_impl(&child_src, &child_dst, true, replace, progress)?;
        }
        if let Err(e) = fs::remove_dir(src)
            && e.kind() != io::ErrorKind::NotFound
        {
            return Err(e);
        }
        return Ok(());
    }

    if merge && !replace && dst_exists && (src_is_dir != dst_is_dir) {
        return Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "Cannot overwrite mismatched file/folder during merge",
        ));
    }

    let backup = if (merge || replace) && dst_exists {
        allocate_replace_backup(dst)?
    } else {
        None
    };
    let dst_existed_before = backup.is_none() && dst_exists;
    let move_res = match fs::rename(src, dst) {
        Ok(()) => {
            if let Some(p) = progress
                && let Ok(m) = fs::symlink_metadata(dst)
                && m.is_file()
            {
                p.bytes_done.fetch_add(m.len(), Ordering::Relaxed);
                p.notify();
            }
            Ok(())
        }
        Err(err) if err.raw_os_error() == Some(18) => {
            // EXDEV: cross-device move -> copy + remove.
            // Never remove `dst` if it pre-existed (e.g. folder Merge); `copy_recursive_impl`
            // already cleans up newly created partial files/folders on error or cancellation.
            if let Err(copy_err) = copy_recursive_impl(src, dst, merge, false, progress) {
                if !dst_existed_before {
                    remove_partial_cleanup(dst);
                }
                Err(copy_err)
            } else if let Err(rm_err) = remove_permanent(src) {
                let final_rm = if is_permission_error(&rm_err) {
                    // Owned read-only (0o555) directory: make writable so unlink succeeds.
                    make_tree_writable(src);
                    remove_permanent(src)
                } else {
                    Err(rm_err)
                };
                if let Err(rm_err) = final_rm {
                    if !dst_existed_before && backup.is_none() {
                        remove_partial_cleanup(dst);
                    }
                    Err(rm_err)
                } else {
                    Ok(())
                }
            } else {
                Ok(())
            }
        }
        Err(err) => Err(err),
    };
    finish_staged_replace(dst, backup, move_res)
}

pub fn move_path_any_fs(src: &Path, dst: &Path) -> io::Result<()> {
    move_path_any_fs_impl(src, dst, false, false, None)
}

pub fn format_delete_error_with_fs(path: &Path, err: &io::Error, fstype: Option<&str>) -> String {
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| path.display().to_string());
    let is_fs_corrupt = matches!(err.raw_os_error(), Some(22) | Some(5) | Some(117));
    let is_ntfs = fstype.is_some_and(|f| matches!(f, "ntfs" | "ntfs3" | "fuse.ntfs" | "fuseblk"));
    if is_fs_corrupt && is_ntfs {
        format!("Cannot delete \"{name}\": NTFS metadata error ({err}). Run chkdsk /f on Windows to repair this drive")
    } else if is_fs_corrupt {
        format!("Cannot delete \"{name}\": filesystem error ({err})")
    } else {
        format!("Cannot delete \"{name}\": {err}")
    }
}

pub fn format_delete_error(path: &Path, err: &io::Error) -> String {
    let fstype = crate::model::fstype_for_path(path);
    format_delete_error_with_fs(path, err, fstype.as_deref())
}

#[derive(Debug, Default)]
pub struct BatchDeleteOutcome {
    pub deleted: Vec<PathBuf>,
    pub failed: Vec<(PathBuf, String)>,
}

pub fn remove_permanent(path: &Path) -> io::Result<()> {
    let meta = fs::symlink_metadata(path)?;
    if meta.is_dir() && !meta.file_type().is_symlink() {
        fs::remove_dir_all(path)
    } else {
        fs::remove_file(path)
    }
}

/// Permanently deletes `paths` without aborting early when individual items fail
/// (for example due to filesystem metadata corruption), retrying owned read-only trees first.
pub fn remove_permanent_batch_partial(paths: &[PathBuf]) -> Result<BatchDeleteOutcome, String> {
    for p in paths {
        if p.as_os_str().is_empty() || p == Path::new("/") {
            return Err("Refusing unsafe permanent delete target".into());
        }
    }
    let mut outcome = BatchDeleteOutcome::default();
    let mut denied: Vec<&PathBuf> = Vec::new();
    for p in paths {
        match remove_permanent(p) {
            Ok(()) => outcome.deleted.push(p.clone()),
            Err(e) if is_permission_error(&e) => {
                let is_owned_dir = fs::symlink_metadata(p)
                    .map(|m| m.is_dir() && !m.file_type().is_symlink())
                    .unwrap_or(false);
                if is_owned_dir {
                    make_tree_writable(p);
                    match remove_permanent(p) {
                        Ok(()) => outcome.deleted.push(p.clone()),
                        Err(retry_err) if is_permission_error(&retry_err) => denied.push(p),
                        Err(retry_err) => {
                            outcome.failed.push((p.clone(), format_delete_error(p, &retry_err)));
                        }
                    }
                } else {
                    denied.push(p);
                }
            }
            Err(e) => {
                outcome.failed.push((p.clone(), format_delete_error(p, &e)));
            }
        }
    }
    if !denied.is_empty() {
        let mut args: Vec<OsString> = Vec::with_capacity(denied.len() + 2);
        args.push(OsString::from("-rf"));
        args.push(OsString::from("--"));
        for p in &denied {
            args.push(p.as_os_str().to_os_string());
        }
        match run_pkexec("rm", &args) {
            Ok(()) => {
                for p in denied {
                    if !path_exists_or_symlink(p) {
                        outcome.deleted.push(p.clone());
                    } else {
                        let name = p
                            .file_name()
                            .map(|n| n.to_string_lossy().to_string())
                            .unwrap_or_else(|| p.display().to_string());
                        outcome.failed.push((
                            p.clone(),
                            format!("Cannot delete \"{name}\": item still exists after elevated removal"),
                        ));
                    }
                }
            }
            Err(pk_err) => {
                for p in denied {
                    if !path_exists_or_symlink(p) {
                        outcome.deleted.push(p.clone());
                    } else {
                        outcome.failed.push((p.clone(), pk_err.clone()));
                    }
                }
            }
        }
    }
    Ok(outcome)
}

/// Removes `.trashinfo` sidecars for any successfully deleted paths inside an XDG/mount Trash.
pub fn cleanup_trash_info_for_deleted(deleted: &[PathBuf]) {
    for p in deleted {
        if crate::model::is_in_any_trash(p)
            && let Some(info_p) = crate::model::trash_info_path_for(p)
        {
            let _ = fs::remove_file(info_p);
        }
    }
}

#[derive(Debug, Default)]
pub struct TransferOutcome {
    /// Newly created paths safe to trash on Undo (excludes pre-existing merged folders).
    pub created: Vec<PathBuf>,
    /// Moved `(from, to)` pairs safe to reverse on Undo (excludes pre-existing merged folders).
    pub moved: Vec<(PathBuf, PathBuf)>,
    /// Total items successfully transferred (including folder merges).
    pub count: usize,
}

#[allow(dead_code)]
pub fn execute_planned_transfers(
    is_move: bool,
    planned: &[PlannedTransfer],
    progress: Option<&TransferProgress>,
) -> Result<TransferOutcome, String> {
    execute_planned_transfers_with_partial(is_move, planned, progress).map_err(|(msg, _)| msg)
}

pub fn execute_planned_transfers_with_partial(
    is_move: bool,
    planned: &[PlannedTransfer],
    progress: Option<&TransferProgress>,
) -> Result<TransferOutcome, (String, TransferOutcome)> {
    let mut outcome = TransferOutcome::default();
    let mut denied: Vec<(PathBuf, PathBuf, ConflictPolicy, bool)> = Vec::new();
    for item in planned {
        if let Some(p) = progress {
            if p.is_cancelled() {
                return Err(("Transfer cancelled".into(), outcome));
            }
            let name = item
                .source
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            p.set_current(&name);
        }
        let replace = item.policy == ConflictPolicy::Replace;
        let merge = item.policy == ConflictPolicy::Merge;
        let merging_existing_dir = merge
            && fs::symlink_metadata(&item.destination)
                .map(|m| m.is_dir() && !m.file_type().is_symlink())
                .unwrap_or(false);
        if is_move {
            match move_path_any_fs_impl(&item.source, &item.destination, merge, replace, progress) {
                Ok(()) => {
                    outcome.count += 1;
                    if !merging_existing_dir {
                        outcome
                            .moved
                            .push((item.source.clone(), item.destination.clone()));
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {
                    return Err(("Transfer cancelled".into(), outcome));
                }
                Err(e) if is_permission_error(&e) => {
                    denied.push((
                        item.source.clone(),
                        item.destination.clone(),
                        item.policy,
                        merging_existing_dir,
                    ));
                }
                Err(e) => return Err((format!("Move failed: {e}"), outcome)),
            }
        } else {
            match copy_recursive_impl(&item.source, &item.destination, merge, replace, progress) {
                Ok(()) => {
                    outcome.count += 1;
                    if !merging_existing_dir {
                        outcome.created.push(item.destination.clone());
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {
                    return Err(("Transfer cancelled".into(), outcome));
                }
                Err(e) if is_permission_error(&e) => {
                    denied.push((
                        item.source.clone(),
                        item.destination.clone(),
                        item.policy,
                        merging_existing_dir,
                    ));
                }
                Err(e) => return Err((format!("Copy failed: {e}"), outcome)),
            }
        }
        if let Some(p) = progress {
            p.items_done.fetch_add(1, Ordering::Relaxed);
            p.notify();
        }
    }
    if !denied.is_empty() {
        if let Some(p) = progress
            && p.is_cancelled()
        {
            return Err(("Transfer cancelled".into(), outcome));
        }
        // Single simple normal op uses direct `mv`/`cp`; Replace, Merge, or batches use one
        // atomic `pkexec sh -c` so Polkit never prompts twice for a single operation.
        let single_simple = denied.len() == 1
            && denied[0].2 != ConflictPolicy::Replace
            && !(is_move && denied[0].3);
        let pk_res = if single_simple {
            let (src, dst, _, _) = &denied[0];
            if is_move {
                run_pkexec(
                    "mv",
                    &[OsStr::new("-T"), OsStr::new("--"), src.as_os_str(), dst.as_os_str()],
                )
            } else {
                run_pkexec(
                    "cp",
                    &[
                        OsStr::new("-aT"),
                        OsStr::new("--"),
                        src.as_os_str(),
                        dst.as_os_str(),
                    ],
                )
            }
        } else {
            let step = if is_move {
                "while [ $# -ge 3 ]; do bak=\"\"; if [ \"$3\" = replace ] && { [ -e \"$2\" ] || [ -L \"$2\" ]; }; then bak=\"$2.alis-bak-$$\"; n=0; while [ -e \"$bak\" ] || [ -L \"$bak\" ]; do n=$((n+1)); bak=\"$2.alis-bak-$$-$n\"; done; mv -T -- \"$2\" \"$bak\" || exit $?; fi; if [ \"$3\" = merge ]; then if cp -aT -- \"$1\" \"$2\" && rm -rf -- \"$1\"; then [ -z \"$bak\" ] || rm -rf -- \"$bak\"; else rc=$?; if [ -n \"$bak\" ] && { [ -e \"$bak\" ] || [ -L \"$bak\" ]; }; then rm -rf -- \"$2\" 2>/dev/null; mv -T -- \"$bak\" \"$2\" 2>/dev/null; fi; exit $rc; fi; else if mv -T -- \"$1\" \"$2\"; then [ -z \"$bak\" ] || rm -rf -- \"$bak\"; else rc=$?; if [ -n \"$bak\" ] && { [ -e \"$bak\" ] || [ -L \"$bak\" ]; }; then rm -rf -- \"$2\" 2>/dev/null; mv -T -- \"$bak\" \"$2\" 2>/dev/null; fi; exit $rc; fi; fi; shift 3; done"
            } else {
                "while [ $# -ge 3 ]; do bak=\"\"; if [ \"$3\" = replace ] && { [ -e \"$2\" ] || [ -L \"$2\" ]; }; then bak=\"$2.alis-bak-$$\"; n=0; while [ -e \"$bak\" ] || [ -L \"$bak\" ]; do n=$((n+1)); bak=\"$2.alis-bak-$$-$n\"; done; mv -T -- \"$2\" \"$bak\" || exit $?; fi; if cp -aT -- \"$1\" \"$2\"; then [ -z \"$bak\" ] || rm -rf -- \"$bak\"; else rc=$?; if [ -n \"$bak\" ] && { [ -e \"$bak\" ] || [ -L \"$bak\" ]; }; then rm -rf -- \"$2\" 2>/dev/null; mv -T -- \"$bak\" \"$2\" 2>/dev/null; fi; exit $rc; fi; shift 3; done"
            };
            let mut args: Vec<OsString> = Vec::with_capacity(denied.len() * 3 + 3);
            args.push(OsString::from("-c"));
            args.push(OsString::from(step));
            args.push(OsString::from("--"));
            for (src, dst, policy, merging_dir) in &denied {
                args.push(src.as_os_str().to_os_string());
                args.push(dst.as_os_str().to_os_string());
                let mode_tag = if *policy == ConflictPolicy::Replace {
                    "replace"
                } else if *merging_dir {
                    "merge"
                } else {
                    "normal"
                };
                args.push(OsString::from(mode_tag));
            }
            run_pkexec("sh", &args)
        };
        if let Err(err) = pk_res {
            return Err((err, outcome));
        }
        for (src, dst, _, merging_dir) in denied {
            outcome.count += 1;
            if !merging_dir {
                if is_move {
                    outcome.moved.push((src, dst));
                } else {
                    outcome.created.push(dst);
                }
            }
            if let Some(p) = progress {
                p.items_done.fetch_add(1, Ordering::Relaxed);
                p.notify();
            }
        }
    }
    Ok(outcome)
}

fn allocate_trash_slot(abs: &Path) -> io::Result<(PathBuf, PathBuf)> {
    let trash_files = crate::model::trash_files_dir();
    let trash_info = crate::model::trash_info_dir();
    let base_name = abs
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| "item".into());
    let encoded_path = crate::dbus::percent_encode_os_bytes(abs.as_os_str().as_bytes());
    let deletion_date = Local::now().format("%Y-%m-%dT%H:%M:%S").to_string();
    let info_content =
        format!("[Trash Info]\nPath={encoded_path}\nDeletionDate={deletion_date}\n");
    let mut counter = 0usize;
    loop {
        let candidate_name = if counter == 0 {
            base_name.clone()
        } else {
            format!("{base_name}.{counter}")
        };
        counter += 1;
        let df = trash_files.join(&candidate_name);
        let di = trash_info.join(format!("{candidate_name}.trashinfo"));
        if path_exists_or_symlink(&df) {
            continue;
        }
        match fs::OpenOptions::new().write(true).create_new(true).open(&di) {
            Ok(mut f) => {
                if let Err(e) = f.write_all(info_content.as_bytes()) {
                    let _ = fs::remove_file(&di);
                    return Err(e);
                }
                return Ok((df, di));
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e),
        }
    }
}

#[derive(Debug, Default)]
pub struct BatchTrashOutcome {
    pub trashed: Vec<TrashedRecord>,
    pub failed: Vec<(PathBuf, String)>,
}

fn reconcile_pkexec_trash_failure(
    pending: Vec<TrashedRecord>,
    err: &str,
    outcome: &mut BatchTrashOutcome,
) {
    // Keep `.trashinfo` and record Undo only for items that completed moving into Trash
    // (target exists and original is gone). Clean up orphan `.trashinfo` for unmoved items,
    // and treat partial cross-device copies (original still exists) as failed.
    for rec in pending {
        let in_trash = path_exists_or_symlink(&rec.trash_file);
        let orig_gone = !path_exists_or_symlink(&rec.original);
        if in_trash && orig_gone {
            outcome.trashed.push(rec);
        } else {
            if !in_trash {
                let _ = fs::remove_file(&rec.trash_info);
            }
            outcome.failed.push((rec.original, err.to_string()));
        }
    }
}

/// Moves `paths` to Trash without aborting early when individual items fail,
/// preserving every trashed record (including items moved before a `pkexec` failure)
/// so Undo history stays intact and callers can refresh UI cleanly.
pub fn trash_batch_partial(paths: &[PathBuf]) -> Result<BatchTrashOutcome, String> {
    let mut outcome = BatchTrashOutcome::default();
    let mut denied: Vec<PathBuf> = Vec::new();
    for p in paths {
        match trash_path(p) {
            Ok(rec) => outcome.trashed.push(rec),
            Err(e) if is_permission_error(&e) => denied.push(p.clone()),
            Err(e) => outcome.failed.push((p.clone(), format_delete_error(p, &e))),
        }
    }
    if !denied.is_empty() {
        let trash_files = crate::model::trash_files_dir();
        let trash_info = crate::model::trash_info_dir();
        if let Err(e) = fs::create_dir_all(&trash_files).and_then(|_| fs::create_dir_all(&trash_info)) {
            let msg = e.to_string();
            for p in denied {
                outcome.failed.push((p, msg.clone()));
            }
            return Ok(outcome);
        }
        let mut pending: Vec<TrashedRecord> = Vec::with_capacity(denied.len());
        for p in &denied {
            let abs = if p.is_absolute() {
                p.clone()
            } else {
                match std::env::current_dir() {
                    Ok(cwd) => cwd.join(p),
                    Err(e) => {
                        outcome.failed.push((p.clone(), e.to_string()));
                        continue;
                    }
                }
            };
            match allocate_trash_slot(&abs) {
                Ok((df, di)) => pending.push(TrashedRecord {
                    original: abs,
                    trash_file: df,
                    trash_info: di,
                }),
                Err(e) => {
                    outcome.failed.push((p.clone(), e.to_string()));
                }
            }
        }
        if !pending.is_empty() {
            let exec_res = if pending.len() == 1 {
                let rec = &pending[0];
                run_pkexec(
                    "mv",
                    &[
                        OsStr::new("-T"),
                        OsStr::new("--"),
                        rec.original.as_os_str(),
                        rec.trash_file.as_os_str(),
                    ],
                )
            } else {
                let mut args: Vec<OsString> = Vec::with_capacity(pending.len() * 2 + 3);
                args.push(OsString::from("-c"));
                args.push(OsString::from(
                    "while [ $# -ge 2 ]; do mv -T -- \"$1\" \"$2\" || exit $?; shift 2; done",
                ));
                args.push(OsString::from("--"));
                for rec in &pending {
                    args.push(rec.original.as_os_str().to_os_string());
                    args.push(rec.trash_file.as_os_str().to_os_string());
                }
                run_pkexec("sh", &args)
            };
            match exec_res {
                Ok(()) => outcome.trashed.extend(pending),
                Err(err) => reconcile_pkexec_trash_failure(pending, &err, &mut outcome),
            }
        }
    }
    Ok(outcome)
}

#[allow(dead_code)]
pub fn trash_batch(paths: &[PathBuf]) -> Result<Vec<TrashedRecord>, String> {
    let outcome = trash_batch_partial(paths)?;
    if let Some((_, err)) = outcome.failed.first() {
        return Err(format!("Trash failed: {err}"));
    }
    Ok(outcome.trashed)
}

/// Move a file or directory to XDG Trash (`$XDG_DATA_HOME/Trash` on same device,
/// or per-mount trash via `gio trash` on external filesystems) with atomic `.trashinfo` creation.
pub fn trash_path(path: &Path) -> io::Result<TrashedRecord> {
    let trash_files = crate::model::trash_files_dir();
    let trash_info = crate::model::trash_info_dir();
    fs::create_dir_all(&trash_files)?;
    fs::create_dir_all(&trash_info)?;

    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        std::env::current_dir()?.join(path)
    };
    if abs.starts_with(&trash_files)
        || abs.starts_with(&trash_info)
        || crate::model::is_in_any_trash(&abs)
    {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Item is already in the Trash",
        ));
    }

    // For cross-device paths (e.g., USB drives), prefer `gio trash` so it uses per-mount
    // `.Trash-$uid` / `.Trash/$uid` in O(1) without copying gigabytes into $HOME.
    let real_abs = abs
        .parent()
        .and_then(|p| p.canonicalize().ok())
        .and_then(|cp| abs.file_name().map(|n| cp.join(n)))
        .unwrap_or_else(|| abs.clone());
    let src_dev = fs::symlink_metadata(&abs).ok().map(|m| m.dev());
    let home_trash_dev = fs::metadata(&trash_files).ok().map(|m| m.dev());
    if let (Some(sd), Some(hd)) = (src_dev, home_trash_dev)
        && sd != hd
        && let Ok(out) = Command::new("gio")
            .stdin(Stdio::null())
            .args(["trash", "--"])
            .arg(&abs)
            .output()
        && out.status.success()
        && !path_exists_or_symlink(&abs)
    {
        if let Some(rec) = find_mount_trash_record(&real_abs)
            .or_else(|| find_mount_trash_record(&abs))
            .or_else(|| {
                let home_trash_root = crate::config::data_dir().join("Trash");
                let home = crate::config::home_dir();
                find_record_in_trash_root(&home_trash_root, &home, &real_abs)
                    .or_else(|| find_record_in_trash_root(&home_trash_root, &home, &abs))
            })
        {
            return Ok(rec);
        }
        // `gio trash` already moved the file off disk; never fall through to move_path_any_fs (ENOENT)
        // and never synthesize a bogus Home Trash path that could clash with another trashed item.
        return Ok(TrashedRecord {
            original: real_abs,
            trash_file: PathBuf::new(),
            trash_info: PathBuf::new(),
        });
    }

    let (dest_file, dest_info) = allocate_trash_slot(&abs)?;

    if let Err(e) = move_path_any_fs(&abs, &dest_file) {
        let _ = fs::remove_file(&dest_info);
        return Err(e);
    }
    Ok(TrashedRecord {
        original: abs,
        trash_file: dest_file,
        trash_info: dest_info,
    })
}

fn verify_trashinfo_matches(info_path: &Path, mount_topdir: &Path, original: &Path) -> bool {
    let Ok(raw) = fs::read_to_string(info_path) else {
        return false;
    };
    for line in raw.lines() {
        if let Some(rest) = line.strip_prefix("Path=") {
            let decoded = PathBuf::from(crate::dbus::percent_decode_os(rest.trim_end_matches('\r')));
            let resolved = if decoded.is_absolute() {
                decoded
            } else {
                mount_topdir.join(decoded)
            };
            if resolved == original {
                return true;
            }
            if let (Ok(a), Ok(b)) = (resolved.canonicalize(), original.canonicalize())
                && a == b
            {
                return true;
            }
        }
    }
    false
}

fn find_record_in_trash_root(
    trash_root: &Path,
    mount_topdir: &Path,
    original: &Path,
) -> Option<TrashedRecord> {
    let base = original.file_name()?.to_string_lossy().to_string();
    let files_dir = trash_root.join("files");
    let info_dir = trash_root.join("info");
    if !files_dir.is_dir() || !info_dir.is_dir() {
        return None;
    }

    // Fast path: exact name
    let exact_file = files_dir.join(&base);
    let exact_info = info_dir.join(format!("{base}.trashinfo"));
    if path_exists_or_symlink(&exact_file)
        && exact_info.is_file()
        && verify_trashinfo_matches(&exact_info, mount_topdir, original)
    {
        return Some(TrashedRecord {
            original: original.to_path_buf(),
            trash_file: exact_file,
            trash_info: exact_info,
        });
    }

    // Collision suffix scan (e.g., `foo.2.trashinfo`, `foo.3.trashinfo`), newest mtime first
    let mut candidates: Vec<(std::time::SystemTime, PathBuf, PathBuf)> = Vec::new();
    if let Ok(rd) = fs::read_dir(&info_dir) {
        for ent in rd.flatten() {
            let info_p = ent.path();
            let fname = ent.file_name().to_string_lossy().to_string();
            let Some(stem) = fname.strip_suffix(".trashinfo") else {
                continue;
            };
            if stem != base && !stem.starts_with(&format!("{base}.")) {
                continue;
            }
            let file_p = files_dir.join(stem);
            if !path_exists_or_symlink(&file_p) {
                continue;
            }
            if verify_trashinfo_matches(&info_p, mount_topdir, original) {
                let mt = fs::metadata(&info_p)
                    .and_then(|m| m.modified())
                    .unwrap_or(std::time::UNIX_EPOCH);
                candidates.push((mt, file_p, info_p));
            }
        }
    }
    candidates.sort_by_key(|b| std::cmp::Reverse(b.0));
    candidates.into_iter().next().map(|(_, f, i)| TrashedRecord {
        original: original.to_path_buf(),
        trash_file: f,
        trash_info: i,
    })
}

fn find_mount_trash_record(original: &Path) -> Option<TrashedRecord> {
    let uid = crate::model::current_euid();
    let mut anc = original.parent();
    while let Some(dir) = anc {
        for cand_root in [
            dir.join(format!(".Trash-{uid}")),
            dir.join(".Trash").join(uid.to_string()),
        ] {
            if let Some(rec) = find_record_in_trash_root(&cand_root, dir, original) {
                return Some(rec);
            }
        }
        anc = dir.parent();
    }
    None
}

fn restore_trashed_record(rec: &TrashedRecord) -> Result<PathBuf, String> {
    if rec.trash_file.as_os_str().is_empty() {
        return Err("External-mount trash item cannot be undone automatically; restore it from Trash manually".into());
    }
    if !path_exists_or_symlink(&rec.trash_file) {
        return Err(format!(
            "Trashed item '{}' is no longer in Trash",
            rec.trash_file.display()
        ));
    }
    let src_is_dir = fs::symlink_metadata(&rec.trash_file)
        .map(|m| m.is_dir() && !m.file_type().is_symlink())
        .unwrap_or(false);
    if let Some(parent) = rec.original.parent()
        && !parent.as_os_str().is_empty()
        && let Err(e) = fs::create_dir_all(parent)
    {
        if is_permission_error(&e) {
            run_pkexec("mkdir", &[OsStr::new("-p"), OsStr::new("--"), parent.as_os_str()])?;
        } else {
            return Err(format!("Failed creating parent: {e}"));
        }
    }
    let target = unique_destination_for(&rec.original, src_is_dir);
    if let Err(e) = move_path_any_fs(&rec.trash_file, &target) {
        if is_permission_error(&e) {
            run_pkexec(
                "mv",
                &[
                    OsStr::new("-T"),
                    OsStr::new("--"),
                    rec.trash_file.as_os_str(),
                    target.as_os_str(),
                ],
            )?;
        } else {
            return Err(format!("Failed restoring item: {e}"));
        }
    }
    if rec.trash_info.exists()
        && let Err(e) = fs::remove_file(&rec.trash_info)
        && is_permission_error(&e)
    {
        let _ = run_pkexec("rm", &[OsStr::new("-f"), OsStr::new("--"), rec.trash_info.as_os_str()]);
    }
    Ok(target)
}

pub fn restore_from_trash(trash_item: &Path) -> Result<PathBuf, String> {
    let name = trash_item
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .ok_or_else(|| "Invalid trash item".to_string())?;
    let info_path = crate::model::trash_info_path_for(trash_item)
        .unwrap_or_else(|| crate::model::trash_info_dir().join(format!("{name}.trashinfo")));
    let orig = crate::model::read_trash_original_path_os_for(trash_item)
        .unwrap_or_else(|| crate::config::home_dir().join(&name));
    let rec = TrashedRecord {
        original: orig,
        trash_file: trash_item.to_path_buf(),
        trash_info: info_path,
    };
    restore_trashed_record(&rec)
}

#[derive(Debug, Default)]
pub struct EmptyTrashOutcome {
    pub deleted: usize,
    pub failed: Vec<(PathBuf, String)>,
}

/// Removes orphan `.trashinfo` files in `info_dir` whose matching entry in `files_dir` is gone.
fn cleanup_orphan_trash_info_in(
    files_dir: &Path,
    info_dir: &Path,
    surviving_names: &HashSet<OsString>,
) {
    if !info_dir.is_dir() {
        return;
    }
    let Ok(rd) = fs::read_dir(info_dir) else {
        return;
    };
    let mut orphan_infos: Vec<PathBuf> = Vec::new();
    for entry in rd.flatten() {
        let info_p = entry.path();
        let fname = entry.file_name();
        let Some(fname_str) = fname.to_str() else {
            continue;
        };
        let Some(stem) = fname_str.strip_suffix(".trashinfo") else {
            continue;
        };
        let stem_os = OsStr::new(stem);
        if surviving_names.contains(stem_os) {
            continue;
        }
        let item_path = files_dir.join(stem_os);
        // Preserve `.trashinfo` if the data entry exists OR returns non-NotFound (e.g. corrupt EINVAL).
        let is_missing = matches!(
            fs::symlink_metadata(&item_path),
            Err(e) if e.kind() == io::ErrorKind::NotFound
        );
        if is_missing {
            orphan_infos.push(info_p);
        }
    }
    if !orphan_infos.is_empty() {
        let _ = remove_permanent_batch_partial(&orphan_infos);
    }
}

/// Empties all discovered home and external-mount Trash directories, deleting valid items even
/// if an individual item fails (e.g. corrupt NTFS MFT entry) and preserving surviving `.trashinfo`.
pub fn empty_trash_partial() -> EmptyTrashOutcome {
    let mut out = EmptyTrashOutcome::default();
    for (trash_root, _) in crate::model::all_trash_roots() {
        let files_dir = trash_root.join("files");
        let info_dir = trash_root.join("info");
        let mut surviving_names: HashSet<OsString> = HashSet::new();
        if files_dir.is_dir()
            && let Ok(rd) = fs::read_dir(&files_dir)
        {
            let paths: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
            if !paths.is_empty() {
                match remove_permanent_batch_partial(&paths) {
                    Ok(batch) => {
                        out.deleted += batch.deleted.len();
                        cleanup_trash_info_for_deleted(&batch.deleted);
                        for (p, msg) in batch.failed {
                            let raced_missing = !path_exists_or_symlink(&p)
                                && matches!(
                                    fs::symlink_metadata(&p),
                                    Err(e) if e.kind() == io::ErrorKind::NotFound
                                );
                            if raced_missing {
                                continue;
                            }
                            if let Some(name) = p.file_name() {
                                surviving_names.insert(name.to_os_string());
                            }
                            out.failed.push((p, msg));
                        }
                    }
                    Err(msg) => {
                        for p in &paths {
                            if let Some(name) = p.file_name() {
                                surviving_names.insert(name.to_os_string());
                            }
                        }
                        out.failed.push((files_dir.clone(), msg));
                    }
                }
            }
        }
        cleanup_orphan_trash_info_in(&files_dir, &info_dir, &surviving_names);
    }
    out
}

pub fn create_symlink(
    target: &Path,
    link_dir: &Path,
    link_name: Option<&str>,
) -> Result<PathBuf, String> {
    if !link_dir.is_dir() {
        return Err("Destination folder does not exist".into());
    }
    let desired = if let Some(raw) = link_name.map(str::trim).filter(|s| !s.is_empty()) {
        let clean = validate_single_name(raw)?;
        link_dir.join(clean)
    } else {
        let base = target
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| "link".into());
        unique_destination_for(&link_dir.join(format!("{base} (link)")), true)
    };
    if path_exists_or_symlink(&desired) {
        return Err(format!("'{}' already exists", desired.display()));
    }
    if let Err(e) = std::os::unix::fs::symlink(target, &desired) {
        if is_permission_error(&e) {
            run_pkexec(
                "ln",
                &[
                    OsStr::new("-s"),
                    OsStr::new("--"),
                    target.as_os_str(),
                    desired.as_os_str(),
                ],
            )?;
        } else {
            return Err(format!("Could not create symbolic link: {e}"));
        }
    }
    Ok(desired)
}

pub fn resolve_symlink_target(path: &Path) -> Result<PathBuf, String> {
    let raw_target =
        fs::read_link(path).map_err(|e| format!("Not a readable symbolic link: {e}"))?;
    let combined = if raw_target.is_absolute() {
        raw_target
    } else {
        path.parent()
            .unwrap_or_else(|| Path::new("/"))
            .join(raw_target)
    };
    let resolved = combined.canonicalize().unwrap_or(combined);
    if !path_exists_or_symlink(&resolved) {
        return Err(format!("Symlink target does not exist: {}", resolved.display()));
    }
    Ok(resolved)
}

pub fn create_folder(parent: &Path, name: &str) -> Result<PathBuf, String> {
    let clean = validate_single_name(name)?;
    let target = parent.join(clean);
    if path_exists_or_symlink(&target) {
        return Err(format!("'{clean}' already exists"));
    }
    if let Err(e) = fs::create_dir(&target) {
        if is_permission_error(&e) {
            run_pkexec("mkdir", &[OsStr::new("-p"), OsStr::new("--"), target.as_os_str()])?;
        } else {
            return Err(format!("Could not create folder: {e}"));
        }
    }
    Ok(target)
}

pub fn create_file(parent: &Path, name: &str) -> Result<PathBuf, String> {
    let clean = validate_single_name(name)?;
    let target = parent.join(clean);
    if path_exists_or_symlink(&target) {
        return Err(format!("'{clean}' already exists"));
    }
    if let Err(e) = fs::write(&target, b"") {
        if is_permission_error(&e) {
            run_pkexec("touch", &[OsStr::new("--"), target.as_os_str()])?;
        } else {
            return Err(format!("Could not create file: {e}"));
        }
    }
    Ok(target)
}

/// Yazi-style `create`: names ending with `/` create a folder (including missing
/// parent segments); all other names create an empty file.
pub fn create_entry_yazi(parent: &Path, spec: &str) -> Result<(PathBuf, bool), String> {
    let trimmed = spec.trim();
    if trimmed.is_empty()
        || trimmed.starts_with('/')
        || trimmed.contains('\0')
        || trimmed.contains('\n')
        || trimmed.contains('\r')
    {
        return Err("Invalid file name".into());
    }
    let is_dir = trimmed.ends_with('/');
    let rel = trimmed.trim_end_matches('/');
    if rel.is_empty() {
        return Err("Invalid file name".into());
    }
    let mut target = parent.to_path_buf();
    for seg in rel.split('/') {
        if seg.is_empty() {
            return Err("Invalid file name".into());
        }
        let clean = validate_single_name(seg)?;
        target.push(clean);
    }
    if path_exists_or_symlink(&target) {
        return Err(format!("'{rel}' already exists"));
    }
    if is_dir {
        if let Err(e) = fs::create_dir_all(&target) {
            if is_permission_error(&e) {
                run_pkexec("mkdir", &[OsStr::new("-p"), OsStr::new("--"), target.as_os_str()])?;
            } else {
                return Err(format!("Could not create folder: {e}"));
            }
        }
    } else {
        let mut need_elevated = false;
        if let Some(p) = target.parent()
            && let Err(e) = fs::create_dir_all(p)
        {
            if is_permission_error(&e) {
                need_elevated = true;
            } else {
                return Err(format!("Could not create parent folder: {e}"));
            }
        }
        if !need_elevated && let Err(e) = fs::write(&target, b"") {
            if is_permission_error(&e) {
                need_elevated = true;
            } else {
                return Err(format!("Could not create file: {e}"));
            }
        }
        if need_elevated {
            let parent_dir = target.parent().unwrap_or(parent);
            run_pkexec(
                "sh",
                &[
                    OsStr::new("-c"),
                    OsStr::new("mkdir -p -- \"$1\" && : > \"$2\""),
                    OsStr::new("--"),
                    parent_dir.as_os_str(),
                    target.as_os_str(),
                ],
            )?;
        }
    }
    Ok((target, is_dir))
}

pub fn rename_single(path: &Path, new_name: &str) -> Result<PathBuf, String> {
    let clean = validate_single_name(new_name)?;
    let parent = path.parent().ok_or_else(|| "Cannot rename root".to_string())?;
    let target = parent.join(clean);
    if target == path {
        return Ok(target);
    }
    let mut case_only_same_inode = false;
    if path_exists_or_symlink(&target) {
        use std::os::unix::fs::MetadataExt;
        let same_inode = match (fs::symlink_metadata(path), fs::symlink_metadata(&target)) {
            (Ok(ms), Ok(mt)) => ms.dev() == mt.dev() && ms.ino() == mt.ino(),
            _ => false,
        };
        let is_case_only = path
            .file_name()
            .is_some_and(|old| old.to_string_lossy().to_lowercase() == clean.to_lowercase());
        if same_inode && is_case_only {
            case_only_same_inode = true;
        } else {
            return Err(format!("'{clean}' already exists"));
        }
    }
    if case_only_same_inode {
        let pid = std::process::id();
        let seq = TMP_SEQ.fetch_add(1, Ordering::Relaxed);
        let tmp_target = unique_destination_for(
            &parent.join(format!(".alis-case-rename-{pid}-{seq}")),
            true,
        );
        if let Err(e) = fs::rename(path, &tmp_target) {
            if is_permission_error(&e) {
                run_pkexec(
                    "sh",
                    &[
                        OsStr::new("-c"),
                        OsStr::new("mv -T -- \"$1\" \"$2\" && (mv -T -- \"$2\" \"$3\" || { mv -T -- \"$2\" \"$1\" 2>/dev/null; exit 1; })"),
                        OsStr::new("--"),
                        path.as_os_str(),
                        tmp_target.as_os_str(),
                        target.as_os_str(),
                    ],
                )?;
                return Ok(target);
            }
            return Err(format!("Rename failed: {e}"));
        }
        if let Err(e) = fs::rename(&tmp_target, &target) {
            let _ = fs::rename(&tmp_target, path);
            return Err(format!("Rename failed: {e}"));
        }
        return Ok(target);
    }
    if let Err(e) = fs::rename(path, &target) {
        if is_permission_error(&e) {
            run_pkexec(
                "mv",
                &[
                    OsStr::new("-T"),
                    OsStr::new("--"),
                    path.as_os_str(),
                    target.as_os_str(),
                ],
            )?;
        } else {
            return Err(format!("Rename failed: {e}"));
        }
    }
    Ok(target)
}

pub fn validate_single_name(name: &str) -> Result<&str, String> {
    let clean = name.trim();
    if clean.is_empty()
        || clean == "."
        || clean == ".."
        || clean.contains('/')
        || clean.contains('\0')
        || clean.contains('\n')
        || clean.contains('\r')
    {
        return Err("Invalid file name".into());
    }
    if clean.len() > 255 {
        return Err("File name exceeds 255 bytes".into());
    }
    Ok(clean)
}

// ── Bulk Rename Engine ───────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CaseTransform {
    None,
    Lowercase,
    Uppercase,
    TitleCase,
}

#[derive(Debug, Clone)]
pub struct BulkRenameRule {
    pub find: String,
    pub replace: String,
    pub use_regex: bool,
    pub prefix: String,
    pub suffix: String,
    pub add_numbering: bool,
    pub number_start: usize,
    pub number_step: usize,
    pub number_pad: usize,
    pub number_at_start: bool,
    pub case_transform: CaseTransform,
    pub preserve_extension: bool,
}

impl Default for BulkRenameRule {
    fn default() -> Self {
        Self {
            find: String::new(),
            replace: String::new(),
            use_regex: false,
            prefix: String::new(),
            suffix: String::new(),
            add_numbering: false,
            number_start: 1,
            number_step: 1,
            number_pad: 2,
            number_at_start: false,
            case_transform: CaseTransform::None,
            preserve_extension: true,
        }
    }
}

#[derive(Debug, Clone)]
pub struct BulkRenamePreviewItem {
    pub source: PathBuf,
    pub old_name: String,
    pub new_name: String,
    pub destination: PathBuf,
    pub conflict: Option<String>,
}

pub fn preview_bulk_rename(
    sources: &[PathBuf],
    rule: &BulkRenameRule,
) -> Result<Vec<BulkRenamePreviewItem>, String> {
    let compiled_regex = if rule.use_regex && !rule.find.is_empty() {
        Some(Regex::new(&rule.find).map_err(|e| format!("Invalid regex: {e}"))?)
    } else {
        None
    };

    let source_set: HashSet<PathBuf> = sources.iter().cloned().collect();
    let mut seen_destinations: HashSet<PathBuf> = HashSet::new();
    let mut items = Vec::with_capacity(sources.len());

    for (idx, src) in sources.iter().enumerate() {
        let old_name = src
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default();
        let is_dir = src
            .symlink_metadata()
            .map(|m| m.is_dir())
            .unwrap_or(false);
        let (mut stem, ext) = if rule.preserve_extension && !is_dir {
            split_name_ext(&old_name)
        } else {
            (old_name.clone(), String::new())
        };

        if let Some(ref re) = compiled_regex {
            stem = re.replace_all(&stem, rule.replace.as_str()).into_owned();
        } else if !rule.find.is_empty() {
            stem = stem.replace(&rule.find, &rule.replace);
        }

        stem = match rule.case_transform {
            CaseTransform::None => stem,
            CaseTransform::Lowercase => stem.to_lowercase(),
            CaseTransform::Uppercase => stem.to_uppercase(),
            CaseTransform::TitleCase => title_case(&stem),
        };

        let mut base = format!("{}{}{}", rule.prefix, stem, rule.suffix);
        if rule.add_numbering {
            let num = rule.number_start + idx * rule.number_step.max(1);
            let formatted = format!("{:0width$}", num, width = rule.number_pad.max(1));
            if rule.number_at_start {
                base = format!("{formatted}_{base}");
            } else {
                base = format!("{base}_{formatted}");
            }
        }

        let new_name = if ext.is_empty() {
            base
        } else {
            format!("{base}.{ext}")
        };

        let parent = src.parent().unwrap_or_else(|| Path::new("/"));
        let destination = parent.join(&new_name);
        let mut conflict = None;
        if validate_single_name(&new_name).is_err() {
            conflict = Some("Invalid name".into());
        } else if !seen_destinations.insert(destination.clone()) {
            conflict = Some("Duplicate target name".into());
        } else if destination != *src && path_exists_or_symlink(&destination) && !source_set.contains(&destination) {
            conflict = Some("Target already exists".into());
        }

        items.push(BulkRenamePreviewItem {
            source: src.clone(),
            old_name,
            new_name,
            destination,
            conflict,
        });
    }

    Ok(items)
}

pub fn execute_bulk_rename(items: &[BulkRenamePreviewItem]) -> Result<Vec<(PathBuf, PathBuf)>, String> {
    if let Some(bad) = items.iter().find(|i| i.conflict.is_some()) {
        return Err(format!(
            "Cannot bulk rename '{}': {}",
            bad.old_name,
            bad.conflict.as_deref().unwrap_or("conflict")
        ));
    }
    let pairs: Vec<(PathBuf, PathBuf)> = items
        .iter()
        .filter(|i| i.source != i.destination)
        .map(|i| (i.source.clone(), i.destination.clone()))
        .collect();
    batch_move_pairs(&pairs)?;
    Ok(pairs)
}

fn abs_for_pkexec(path: &Path) -> Result<PathBuf, String> {
    if path.is_absolute() {
        Ok(path.to_path_buf())
    } else {
        std::env::current_dir()
            .map(|cwd| cwd.join(path))
            .map_err(|e| format!("Failed resolving path: {e}"))
    }
}

fn run_batch_move_pkexec(plan: &[(PathBuf, PathBuf, PathBuf)]) -> Result<(), String> {
    let script = concat!(
        "n=\"$1\"; shift\n",
        "i=0\n",
        "while [ \"$i\" -lt \"$n\" ]; do\n",
        "  mv -T -- \"$1\" \"$2\" || exit $?\n",
        "  shift 2\n",
        "  i=$((i + 1))\n",
        "done\n",
        "i=0\n",
        "while [ \"$i\" -lt \"$n\" ]; do\n",
        "  mkdir -p -- \"$2\" || exit $?\n",
        "  mv -T -- \"$1\" \"$3\" || exit $?\n",
        "  shift 3\n",
        "  i=$((i + 1))\n",
        "done\n",
    );
    let mut args: Vec<OsString> = Vec::with_capacity(plan.len() * 5 + 4);
    args.push(OsString::from("-c"));
    args.push(OsString::from(script));
    args.push(OsString::from("alis-batch-mv"));
    args.push(OsString::from(plan.len().to_string()));
    for (from, tmp, _) in plan {
        args.push(abs_for_pkexec(from)?.into_os_string());
        args.push(abs_for_pkexec(tmp)?.into_os_string());
    }
    for (_, tmp, to) in plan {
        let to_abs = abs_for_pkexec(to)?;
        let to_parent = to_abs
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("/"));
        args.push(abs_for_pkexec(tmp)?.into_os_string());
        args.push(to_parent.as_os_str().to_os_string());
        args.push(to_abs.into_os_string());
    }
    run_pkexec("sh", &args)
}

/// Two-phase rename via unique temporary names so cycles (e.g. a->b, b->a) succeed safely,
/// while refusing to silently overwrite any non-source existing destination.
pub fn batch_move_pairs(pairs: &[(PathBuf, PathBuf)]) -> Result<(), String> {
    let active: Vec<(PathBuf, PathBuf)> = pairs
        .iter()
        .filter(|(from, to)| from != to)
        .cloned()
        .collect();
    if active.is_empty() {
        return Ok(());
    }
    let source_set: HashSet<&PathBuf> = active.iter().map(|(from, _)| from).collect();
    for (from, to) in &active {
        if from != to && path_exists_or_symlink(to) && !source_set.contains(to) {
            return Err(format!(
                "Target '{}' already exists; aborting to prevent overwrite",
                to.display()
            ));
        }
    }
    let pid = std::process::id();
    let seq = TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let plan: Vec<(PathBuf, PathBuf, PathBuf)> = active
        .iter()
        .enumerate()
        .map(|(idx, (from, to))| {
            let parent = from.parent().unwrap_or_else(|| Path::new("/"));
            let tmp = unique_destination_for(
                &parent.join(format!(".alis-rename-tmp-{pid}-{seq}-{idx}")),
                true,
            );
            (from.clone(), tmp, to.clone())
        })
        .collect();

    let mut staged_end = 0usize;
    let mut needs_pkexec = false;
    for (idx, (from, tmp, _)) in plan.iter().enumerate() {
        match move_path_any_fs(from, tmp) {
            Ok(()) => staged_end = idx + 1,
            Err(e) if is_permission_error(&e) => {
                for (orig, t, _) in plan[..staged_end].iter().rev() {
                    let _ = move_path_any_fs(t, orig);
                }
                needs_pkexec = true;
                break;
            }
            Err(e) => {
                for (orig, t, _) in plan[..staged_end].iter().rev() {
                    let _ = move_path_any_fs(t, orig);
                }
                return Err(format!("Move failed for '{}': {e}", from.display()));
            }
        }
    }
    if needs_pkexec {
        return run_batch_move_pkexec(&plan);
    }

    for (i, (_, tmp, to)) in plan.iter().enumerate() {
        if let Some(to_parent) = to.parent()
            && !to_parent.as_os_str().is_empty()
            && let Err(e) = fs::create_dir_all(to_parent)
        {
            if is_permission_error(&e) {
                for (orig, _, done_to) in plan[..i].iter().rev() {
                    let _ = move_path_any_fs(done_to, orig);
                }
                for (orig, rem_tmp, _) in plan[i..].iter().rev() {
                    let _ = move_path_any_fs(rem_tmp, orig);
                }
                return run_batch_move_pkexec(&plan);
            }
            for (orig, _, done_to) in plan[..i].iter().rev() {
                let _ = move_path_any_fs(done_to, orig);
            }
            for (orig, rem_tmp, _) in plan[i..].iter().rev() {
                let _ = move_path_any_fs(rem_tmp, orig);
            }
            return Err(format!("Failed creating folder for '{}': {e}", to.display()));
        }
        match move_path_any_fs(tmp, to) {
            Ok(()) => {}
            Err(e) if is_permission_error(&e) => {
                for (orig, _, done_to) in plan[..i].iter().rev() {
                    let _ = move_path_any_fs(done_to, orig);
                }
                for (orig, rem_tmp, _) in plan[i..].iter().rev() {
                    let _ = move_path_any_fs(rem_tmp, orig);
                }
                return run_batch_move_pkexec(&plan);
            }
            Err(e) => {
                for (orig, _, done_to) in plan[..i].iter().rev() {
                    let _ = move_path_any_fs(done_to, orig);
                }
                for (orig, rem_tmp, _) in plan[i..].iter().rev() {
                    let _ = move_path_any_fs(rem_tmp, orig);
                }
                return Err(format!("Finalize move failed for '{}': {e}", to.display()));
            }
        }
    }
    Ok(())
}

fn title_case(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut new_word = true;
    for ch in s.chars() {
        if ch.is_alphanumeric() {
            if new_word {
                out.extend(ch.to_uppercase());
                new_word = false;
            } else {
                out.extend(ch.to_lowercase());
            }
        } else {
            out.push(ch);
            new_word = true;
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bulk_rename_and_undo_redo_cycle() {
        let dir = std::env::temp_dir().join(format!("alis-files-fsops-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let a = create_file(&dir, "photo_a.jpg").unwrap();
        let b = create_file(&dir, "photo_b.jpg").unwrap();

        let rule = BulkRenameRule {
            find: "photo_".into(),
            replace: "trip_".into(),
            add_numbering: true,
            number_start: 1,
            number_step: 1,
            number_pad: 3,
            ..Default::default()
        };
        let preview = preview_bulk_rename(&[a.clone(), b.clone()], &rule).unwrap();
        assert_eq!(preview[0].new_name, "trip_a_001.jpg");
        assert_eq!(preview[1].new_name, "trip_b_002.jpg");
        assert!(preview.iter().all(|p| p.conflict.is_none()));

        let pairs = execute_bulk_rename(&preview).unwrap();
        let mut undo = UndoManager::default();
        undo.push(UndoAction::Moved {
            label: "Bulk Rename".into(),
            pairs,
        });
        assert!(dir.join("trip_a_001.jpg").exists());
        assert!(dir.join("trip_b_002.jpg").exists());
        assert!(!a.exists());

        assert!(undo.undo().unwrap().is_some());
        assert!(a.exists());
        assert!(b.exists());
        assert!(!dir.join("trip_a_001.jpg").exists());

        assert!(undo.redo().unwrap().is_some());
        assert!(dir.join("trip_a_001.jpg").exists());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn batch_move_handles_swap_cycle() {
        let dir = std::env::temp_dir().join(format!("alis-files-swap-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let a = dir.join("a.txt");
        let b = dir.join("b.txt");
        fs::write(&a, "AAA").unwrap();
        fs::write(&b, "BBB").unwrap();
        batch_move_pairs(&[(a.clone(), b.clone()), (b.clone(), a.clone())]).unwrap();
        assert_eq!(fs::read_to_string(&a).unwrap(), "BBB");
        assert_eq!(fs::read_to_string(&b).unwrap(), "AAA");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn copy_recursive_rejects_descendant_and_symlink_overwrite_blocked() {
        let dir = std::env::temp_dir().join(format!("alis-files-guard-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let sub = dir.join("parent/child");
        fs::create_dir_all(&sub).unwrap();
        let err = copy_recursive(&dir.join("parent"), &sub.join("parent"));
        assert!(err.is_err());

        // Broken symlink must not be overwritten by create_file
        let broken = dir.join("dangling.txt");
        std::os::unix::fs::symlink("/nonexistent/target", &broken).unwrap();
        assert!(create_file(&dir, "dangling.txt").is_err());

        // Dotted folder names append " (1)" instead of splitting after the last dot
        let dotted = dir.join("release-v1.0");
        fs::create_dir_all(&dotted).unwrap();
        assert_eq!(unique_destination(&dotted), dir.join("release-v1.0 (1)"));

        // Overwrite guard in batch_move_pairs refuses clobbering an unrelated existing file
        let f1 = dir.join("orig.txt");
        let f2 = dir.join("occupied.txt");
        fs::write(&f1, "1").unwrap();
        fs::write(&f2, "2").unwrap();
        assert!(batch_move_pairs(&[(f1.clone(), f2.clone())]).is_err());
        assert_eq!(fs::read_to_string(&f2).unwrap(), "2");

        // validate_single_name rejects newlines and >255 byte names
        assert!(validate_single_name("bad\nname").is_err());
        assert!(validate_single_name(&"a".repeat(256)).is_err());

        // Yazi-style create_entry_yazi: trailing '/' -> folder, else file
        let (f_created, f_is_dir) = create_entry_yazi(&dir, "notes.txt").unwrap();
        assert!(!f_is_dir);
        assert!(f_created.is_file());
        let (d_created, d_is_dir) = create_entry_yazi(&dir, "docs/").unwrap();
        assert!(d_is_dir);
        assert!(d_created.is_dir());
        let (nf_created, nf_is_dir) = create_entry_yazi(&dir, "nested/sub/mod.rs").unwrap();
        assert!(!nf_is_dir);
        assert!(nf_created.is_file());
        let (nd_created, nd_is_dir) = create_entry_yazi(&dir, "nested/deep/dir/").unwrap();
        assert!(nd_is_dir);
        assert!(nd_created.is_dir());
        assert!(create_entry_yazi(&dir, "../escape").is_err());
        assert!(create_entry_yazi(&dir, "/abs").is_err());
        assert!(create_entry_yazi(&dir, "a//b").is_err());
        assert!(create_entry_yazi(&dir, "/").is_err());
        assert!(create_entry_yazi(&dir, "").is_err());

        // Permission error & pkexec error mapping helpers
        assert!(is_permission_error(&io::Error::from_raw_os_error(13)));
        assert!(is_permission_error(&io::Error::from_raw_os_error(1)));
        assert!(!is_permission_error(&io::Error::from_raw_os_error(2)));
        assert_eq!(pkexec_error_message(Some(126), ""), "Authentication cancelled");
        assert_eq!(
            pkexec_error_message(Some(1), "Error executing command as another user: Request dismissed"),
            "Authentication cancelled"
        );
        assert_eq!(
            pkexec_error_message(Some(127), ""),
            "Polkit authentication failed or pkexec is unavailable"
        );
        assert_eq!(pkexec_error_message(Some(1), "Custom denied"), "Custom denied");

        // Conflict resolution (Replace / Skip / KeepBoth / Merge), mtime preservation, readonly dir copy,
        // symlink creation/resolution, undo durability on error, and cross-mount trashinfo collision verification!
        let src_dir = dir.join("conflict_src");
        let dst_dir = dir.join("conflict_dst");
        fs::create_dir_all(src_dir.join("folder")).unwrap();
        fs::create_dir_all(dst_dir.join("folder")).unwrap();
        fs::write(src_dir.join("doc.txt"), "NEW_DATA").unwrap();
        fs::write(dst_dir.join("doc.txt"), "OLD_DATA").unwrap();
        fs::write(src_dir.join("folder/a.txt"), "from_src").unwrap();
        fs::write(dst_dir.join("folder/b.txt"), "keep_dst").unwrap();

        // Set deterministic old mtime on src_dir/doc.txt to verify preservation
        let old_times = [
            Timespec { tv_sec: 1_700_000_000, tv_nsec: 0 },
            Timespec { tv_sec: 1_700_000_000, tv_nsec: 0 },
        ];
        unsafe extern "C" {
            fn utimensat(dirfd: i32, pathname: *const core::ffi::c_char, times: *const Timespec, flags: i32) -> i32;
        }
        let c_src = CString::new(src_dir.join("doc.txt").as_os_str().as_bytes()).unwrap();
        unsafe { utimensat(-100, c_src.as_ptr(), old_times.as_ptr(), 0x100); }

        let conflicts = detect_transfer_conflicts(
            false,
            &[src_dir.join("doc.txt"), src_dir.join("folder")],
            &dst_dir,
        )
        .unwrap();
        assert_eq!(conflicts.len(), 2);

        // Skip policy leaves dst untouched
        let planned_skip = plan_transfers(
            false,
            &[src_dir.join("doc.txt")],
            &dst_dir,
            ConflictPolicy::Skip,
            &HashMap::new(),
        )
        .unwrap();
        assert!(planned_skip.is_empty());

        // Replace overwrites dst and preserves mtime
        let planned_rep = plan_transfers(
            false,
            &[src_dir.join("doc.txt")],
            &dst_dir,
            ConflictPolicy::Replace,
            &HashMap::new(),
        )
        .unwrap();
        execute_planned_transfers(false, &planned_rep, None).unwrap();
        assert_eq!(fs::read_to_string(dst_dir.join("doc.txt")).unwrap(), "NEW_DATA");
        assert_eq!(fs::metadata(dst_dir.join("doc.txt")).unwrap().mtime(), 1_700_000_000);

        // Merge combines folders without erasing non-colliding dst children AND excludes pre-existing dst from Undo::Created
        let planned_merge = plan_transfers(
            false,
            &[src_dir.join("folder")],
            &dst_dir,
            ConflictPolicy::Merge,
            &HashMap::new(),
        )
        .unwrap();
        let merge_out = execute_planned_transfers(false, &planned_merge, None).unwrap();
        assert_eq!(merge_out.count, 1);
        assert!(merge_out.created.is_empty(), "pre-existing merged folder must not be added to UndoAction::Created");
        assert_eq!(fs::read_to_string(dst_dir.join("folder/a.txt")).unwrap(), "from_src");
        assert_eq!(fs::read_to_string(dst_dir.join("folder/b.txt")).unwrap(), "keep_dst");

        // KeepBoth with two same-basename sources from distinct dirs produces (1) and (2) without infinite loop
        let dup_a = dir.join("same_a");
        let dup_b = dir.join("same_b");
        fs::create_dir_all(&dup_a).unwrap();
        fs::create_dir_all(&dup_b).unwrap();
        fs::write(dup_a.join("doc.txt"), "A").unwrap();
        fs::write(dup_b.join("doc.txt"), "B").unwrap();
        let planned_both = plan_transfers(
            false,
            &[dup_a.join("doc.txt"), dup_b.join("doc.txt")],
            &dst_dir,
            ConflictPolicy::KeepBoth,
            &HashMap::new(),
        )
        .unwrap();
        assert_eq!(planned_both.len(), 2);
        assert_eq!(planned_both[0].destination, dst_dir.join("doc (1).txt"));
        assert_eq!(planned_both[1].destination, dst_dir.join("doc (2).txt"));

        // Cancelled folder merge must NEVER delete the pre-existing destination folder
        let pre_cancel = Arc::new(AtomicBool::new(true));
        let cancel_prog = TransferProgress::new(1, 0, pre_cancel, None);
        let cancel_res = copy_recursive_impl(
            &src_dir.join("folder"),
            &dst_dir.join("folder"),
            true,
            false,
            Some(&cancel_prog),
        );
        assert!(cancel_res.is_err());
        assert_eq!(fs::read_to_string(dst_dir.join("folder/b.txt")).unwrap(), "keep_dst");

        // Read-only 0o555 directory copies cleanly and restores read-only mode at end
        let ro_src = dir.join("ro_src");
        fs::create_dir_all(&ro_src).unwrap();
        fs::write(ro_src.join("inner.txt"), "inside ro").unwrap();
        fs::set_permissions(&ro_src, fs::Permissions::from_mode(0o555)).unwrap();
        let ro_dst = dir.join("ro_dst");
        copy_recursive(&ro_src, &ro_dst).unwrap();
        assert_eq!(fs::read_to_string(ro_dst.join("inner.txt")).unwrap(), "inside ro");
        make_tree_writable(&ro_src);
        make_tree_writable(&ro_dst);

        // Symlink create + resolve
        let sym = create_symlink(&dst_dir.join("doc.txt"), &dir, None).unwrap();
        assert!(sym.symlink_metadata().unwrap().file_type().is_symlink());
        assert_eq!(resolve_symlink_target(&sym).unwrap(), dst_dir.join("doc.txt").canonicalize().unwrap());

        // Undo preserves stack entry on error (never pops before execute!)
        let mut undo_err = UndoManager::default();
        undo_err.push(UndoAction::Moved {
            label: "Missing Move".into(),
            pairs: vec![(dir.join("no_from"), dir.join("no_to"))],
        });
        assert!(undo_err.undo().is_err());
        assert!(undo_err.can_undo(), "failed undo must retain history entry");

        // External mount .Trash/$UID collision suffix + Path= verification
        let fake_mount = dir.join("fake_usb");
        let fake_trash = fake_mount.join(".Trash").join(crate::model::current_euid().to_string());
        fs::create_dir_all(fake_trash.join("files")).unwrap();
        fs::create_dir_all(fake_trash.join("info")).unwrap();
        fs::write(fake_trash.join("files/report.txt"), "wrong").unwrap();
        fs::write(fake_trash.join("info/report.txt.trashinfo"), "[Trash Info]\nPath=other/report.txt\n").unwrap();
        fs::write(fake_trash.join("files/report.txt.2"), "right").unwrap();
        fs::write(fake_trash.join("info/report.txt.2.trashinfo"), "[Trash Info]\nPath=docs/report.txt\n").unwrap();
        let found = find_record_in_trash_root(&fake_trash, &fake_mount, &fake_mount.join("docs/report.txt")).unwrap();
        assert_eq!(found.trash_file, fake_trash.join("files/report.txt.2"));
        assert_eq!(found.trash_info, fake_trash.join("info/report.txt.2.trashinfo"));

        // Cancelled Replace preserves original destination bytes intact via atomic backup restore
        let rep_target = dst_dir.join("rep_safe.txt");
        fs::write(&rep_target, "KEEP_SAFE_ORIGINAL").unwrap();
        let mut big_buf = vec![b'Z'; 512 * 1024];
        big_buf.push(b'\n');
        let rep_src = src_dir.join("rep_safe.txt");
        fs::write(&rep_src, &big_buf).unwrap();
        let rep_cancel = Arc::new(AtomicBool::new(true));
        let rep_prog = TransferProgress::new(1, big_buf.len() as u64, rep_cancel, None);
        let rep_res = copy_recursive_impl(&rep_src, &rep_target, false, true, Some(&rep_prog));
        assert!(rep_res.is_err());
        assert_eq!(fs::read_to_string(&rep_target).unwrap(), "KEEP_SAFE_ORIGINAL");

        // Folder Merge refuses overwriting a colliding subfolder with a regular file (type mismatch)
        fs::create_dir_all(dst_dir.join("folder/sub")).unwrap();
        fs::write(dst_dir.join("folder/sub/keep.txt"), "safe").unwrap();
        let mm_src = dir.join("mismatch_src/folder");
        fs::create_dir_all(&mm_src).unwrap();
        fs::write(mm_src.join("sub"), "not-a-dir").unwrap();
        let mm_res = copy_recursive_impl(&mm_src, &dst_dir.join("folder"), true, false, None);
        assert!(mm_res.is_err());
        assert_eq!(fs::read_to_string(dst_dir.join("folder/sub/keep.txt")).unwrap(), "safe");

        // Partial batch delete does NOT abort on failing item and deletes valid items before & after it
        let pdel_dir = dir.join("partial_delete");
        fs::create_dir_all(&pdel_dir).unwrap();
        let valid_before = pdel_dir.join("valid_before.txt");
        let missing_mid = pdel_dir.join("missing_mid.txt");
        let valid_after = pdel_dir.join("valid_after.txt");
        fs::write(&valid_before, "ok1").unwrap();
        fs::write(&valid_after, "ok2").unwrap();
        let batch_out = remove_permanent_batch_partial(&[
            valid_before.clone(),
            missing_mid.clone(),
            valid_after.clone(),
        ])
        .unwrap();
        assert_eq!(batch_out.deleted, vec![valid_before.clone(), valid_after.clone()]);
        assert_eq!(batch_out.failed.len(), 1);
        assert_eq!(batch_out.failed[0].0, missing_mid);
        assert!(!valid_before.exists() && !valid_after.exists());

        // Owned read-only (0o555) directory is deleted without pkexec
        let ro_del = dir.join("ro_delete");
        fs::create_dir_all(&ro_del).unwrap();
        fs::write(ro_del.join("inner.txt"), "data").unwrap();
        fs::set_permissions(&ro_del, fs::Permissions::from_mode(0o555)).unwrap();
        let ro_out = remove_permanent_batch_partial(std::slice::from_ref(&ro_del)).unwrap();
        assert_eq!(ro_out.deleted, vec![ro_del.clone()]);
        assert!(ro_out.failed.is_empty());
        assert!(!ro_del.exists());

        // Actionable NTFS metadata error formatting for EINVAL (os error 22)
        let einval = io::Error::from_raw_os_error(22);
        let ntfs_msg = format_delete_error_with_fs(
            Path::new("/mnt/win/.Trash-1000/files/corrupt_i30"),
            &einval,
            Some("ntfs3"),
        );
        assert!(ntfs_msg.contains("corrupt_i30"));
        assert!(ntfs_msg.contains("NTFS metadata error"));
        assert!(ntfs_msg.contains("chkdsk /f"));
        let ext4_msg = format_delete_error_with_fs(
            Path::new("/tmp/bad_entry"),
            &einval,
            Some("ext4"),
        );
        assert!(ext4_msg.contains("bad_entry"));
        assert!(ext4_msg.contains("filesystem error"));
        assert!(!ext4_msg.contains("chkdsk"));

        // Orphan trashinfo cleanup removes sidecar only when trashed data entry is gone
        let orphan_files = fake_trash.join("files");
        let orphan_info = fake_trash.join("info");
        let surv_file = orphan_files.join("keep_me.txt");
        let surv_info = orphan_info.join("keep_me.txt.trashinfo");
        let gone_info = orphan_info.join("already_gone.txt.trashinfo");
        fs::write(&surv_file, "keep").unwrap();
        fs::write(&surv_info, "[Trash Info]\nPath=keep_me.txt\n").unwrap();
        fs::write(&gone_info, "[Trash Info]\nPath=already_gone.txt\n").unwrap();
        let mut surv_set = HashSet::new();
        surv_set.insert(OsString::from("keep_me.txt"));
        cleanup_orphan_trash_info_in(&orphan_files, &orphan_info, &surv_set);
        assert!(surv_info.exists(), "surviving trash item must keep its .trashinfo");
        assert!(!gone_info.exists(), "orphan .trashinfo must be cleaned up");

        // Partial batch trash keeps Undo records for items before & after a missing entry
        let ptrash_dir = dir.join("partial_trash");
        fs::create_dir_all(&ptrash_dir).unwrap();
        let t_before = ptrash_dir.join("trash_before.txt");
        let t_missing = ptrash_dir.join("trash_missing.txt");
        let t_after = ptrash_dir.join("trash_after.txt");
        fs::write(&t_before, "tb1").unwrap();
        fs::write(&t_after, "tb2").unwrap();
        let t_out = trash_batch_partial(&[
            t_before.clone(),
            t_missing.clone(),
            t_after.clone(),
        ])
        .unwrap();
        assert_eq!(t_out.trashed.len(), 2);
        assert_eq!(t_out.failed.len(), 1);
        assert_eq!(t_out.failed[0].0, t_missing);
        assert!(!t_before.exists() && !t_after.exists());
        // Undo restoring the partial trashed records works cleanly
        for rec in &t_out.trashed {
            restore_trashed_record(rec).unwrap();
        }
        assert_eq!(fs::read_to_string(&t_before).unwrap(), "tb1");
        assert_eq!(fs::read_to_string(&t_after).unwrap(), "tb2");

        // Simulated pkexec mid-batch failure retains moved items for Undo, cleans unmoved `.trashinfo`,
        // and rejects partial cross-device copies where original still exists.
        let pk_moved_file = orphan_files.join("pk_moved.txt");
        let pk_moved_info = orphan_info.join("pk_moved.txt.trashinfo");
        let pk_unmoved_file = orphan_files.join("pk_unmoved.txt");
        let pk_unmoved_info = orphan_info.join("pk_unmoved.txt.trashinfo");
        let pk_partial_orig = ptrash_dir.join("pk_partial.txt");
        let pk_partial_file = orphan_files.join("pk_partial.txt");
        let pk_partial_info = orphan_info.join("pk_partial.txt.trashinfo");
        fs::write(&pk_moved_file, "moved").unwrap();
        fs::write(&pk_moved_info, "[Trash Info]\nPath=pk_moved.txt\n").unwrap();
        fs::write(&pk_unmoved_info, "[Trash Info]\nPath=pk_unmoved.txt\n").unwrap();
        fs::write(&pk_partial_orig, "still-here").unwrap();
        fs::write(&pk_partial_file, "half-copied").unwrap();
        fs::write(&pk_partial_info, "[Trash Info]\nPath=pk_partial.txt\n").unwrap();
        let mut pk_outcome = BatchTrashOutcome::default();
        reconcile_pkexec_trash_failure(
            vec![
                TrashedRecord {
                    original: ptrash_dir.join("pk_moved.txt"),
                    trash_file: pk_moved_file.clone(),
                    trash_info: pk_moved_info.clone(),
                },
                TrashedRecord {
                    original: ptrash_dir.join("pk_unmoved.txt"),
                    trash_file: pk_unmoved_file,
                    trash_info: pk_unmoved_info.clone(),
                },
                TrashedRecord {
                    original: pk_partial_orig.clone(),
                    trash_file: pk_partial_file,
                    trash_info: pk_partial_info,
                },
            ],
            "pkexec aborted mid-batch",
            &mut pk_outcome,
        );
        assert_eq!(pk_outcome.trashed.len(), 1);
        assert_eq!(pk_outcome.trashed[0].trash_file, pk_moved_file);
        assert!(pk_moved_info.exists());
        assert_eq!(pk_outcome.failed.len(), 2);
        assert_eq!(pk_outcome.failed[0].0, ptrash_dir.join("pk_unmoved.txt"));
        assert_eq!(pk_outcome.failed[1].0, pk_partial_orig);
        assert!(!pk_unmoved_info.exists());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn round2_self_replace_symlink_case_rename_and_partial_undo() {
        let dir = std::env::temp_dir().join(format!("alis-files-r2-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let real_sub = dir.join("real");
        let link_sub = dir.join("link");
        fs::create_dir_all(&real_sub).unwrap();
        std::os::unix::fs::symlink(&real_sub, &link_sub).unwrap();

        let f = real_sub.join("same.txt");
        fs::write(&f, "precious").unwrap();
        // Moving onto symlinked parent pointing to same directory must NOT conflict or destroy source
        let move_conflicts = detect_transfer_conflicts(true, std::slice::from_ref(&f), &link_sub).unwrap();
        assert!(move_conflicts.is_empty());
        let move_plan = plan_transfers(true, std::slice::from_ref(&f), &link_sub, ConflictPolicy::Replace, &HashMap::new()).unwrap();
        assert!(move_plan.is_empty());
        assert_eq!(fs::read_to_string(&f).unwrap(), "precious");
        // Copying onto symlinked parent generates sibling copy instead of self-replace
        let copy_plan = plan_transfers(false, std::slice::from_ref(&f), &link_sub, ConflictPolicy::Replace, &HashMap::new()).unwrap();
        assert_eq!(copy_plan.len(), 1);
        assert_ne!(copy_plan[0].destination.file_name(), f.file_name());

        // Case-only 2-step rename when dst exists with same inode (simulated via hardlink)
        let lower = real_sub.join("casefile.txt");
        let upper = real_sub.join("CaseFile.txt");
        fs::write(&lower, "case-payload").unwrap();
        fs::hard_link(&lower, &upper).unwrap();
        let renamed = rename_single(&lower, "CaseFile.txt").unwrap();
        assert_eq!(renamed, upper);
        assert!(!lower.exists());
        assert_eq!(fs::read_to_string(&upper).unwrap(), "case-payload");

        // Partial batch trash undo partitions restored vs failed without wedging
        let trash_dir = dir.join("fake_trash");
        fs::create_dir_all(&trash_dir).unwrap();
        let t_ok = trash_dir.join("ok.txt");
        fs::write(&t_ok, "restorable").unwrap();
        let restore_dst = real_sub.join("restored_ok.txt");
        let mut um = UndoManager::default();
        um.push(UndoAction::Trashed {
            label: "Trash 2 items".into(),
            items: vec![
                TrashedRecord {
                    original: real_sub.join("missing.txt"),
                    trash_file: trash_dir.join("does_not_exist.txt"),
                    trash_info: PathBuf::new(),
                },
                TrashedRecord {
                    original: restore_dst.clone(),
                    trash_file: t_ok,
                    trash_info: PathBuf::new(),
                },
            ],
        });
        assert!(um.undo().is_err());
        assert!(restore_dst.is_file(), "valid item must still be restored");
        assert!(um.can_redo(), "restored item must be pushed to redo stack");
        assert!(um.can_undo(), "remaining failed item stays cleanly on undo stack");

        let _ = fs::remove_dir_all(&dir);
    }
}
