pub mod dialogs;
pub mod file_art;
pub mod inspector;
pub mod keys;
pub mod pane;
pub mod picker;
pub mod quicklook;
pub mod sidebar;
pub mod window;

use crate::config::AppConfig;
use crate::fs_ops::UndoManager;
use crate::thumbnails::{LruCache, TEXTURE_LRU_CAPACITY, ThumbCacheKey};
use gtk4::gdk;
use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use std::cell::{Cell, RefCell};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::{Arc, Mutex};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipboardOp {
    Copy,
    Cut,
}

#[derive(Debug, Clone, Default)]
pub struct FileClipboard {
    pub op: Option<ClipboardOp>,
    pub paths: Vec<PathBuf>,
}

pub struct SharedState {
    pub config: AppConfig,
    /// Shared thread-safe undo stack so background undo/redo never swaps out via `std::mem::take`.
    pub undo: Arc<Mutex<UndoManager>>,
    pub undo_busy: Rc<Cell<bool>>,
    pub clipboard: FileClipboard,
    pub thumb_cache: LruCache<ThumbCacheKey, gdk::Texture>,
}

pub type SharedStateRc = Rc<RefCell<SharedState>>;

impl SharedState {
    pub fn new(config: AppConfig) -> SharedStateRc {
        Rc::new(RefCell::new(Self {
            config,
            undo: Arc::new(Mutex::new(UndoManager::default())),
            undo_busy: Rc::new(Cell::new(false)),
            clipboard: FileClipboard::default(),
            thumb_cache: LruCache::new(TEXTURE_LRU_CAPACITY),
        }))
    }

    pub fn push_undo(&self, action: crate::fs_ops::UndoAction) {
        if let Ok(mut u) = self.undo.lock() {
            u.push(action);
        }
    }

    pub fn can_undo(&self) -> bool {
        !self.undo_busy.get() && self.undo.try_lock().is_ok_and(|u| u.can_undo())
    }

    #[allow(dead_code)]
    pub fn can_redo(&self) -> bool {
        !self.undo_busy.get() && self.undo.try_lock().is_ok_and(|u| u.can_redo())
    }

    pub fn is_cut_path(&self, path: &Path) -> bool {
        self.clipboard.op == Some(ClipboardOp::Cut)
            && self.clipboard.paths.iter().any(|p| p == path)
    }
}

/// Write selected file paths to both internal clipboard and Wayland/GTK system clipboard
/// (`text/uri-list` + `x-special/gnome-copied-files`) for seamless cross-app paste.
pub fn set_system_clipboard_files(
    state: &SharedStateRc,
    paths: Vec<PathBuf>,
    op: ClipboardOp,
) {
    {
        let mut st = state.borrow_mut();
        st.clipboard = FileClipboard {
            op: Some(op),
            paths: paths.clone(),
        };
    }

    if let Some(display) = gdk::Display::default() {
        let clipboard = display.clipboard();
        let uri_list = crate::dbus::paths_to_uri_list(&paths);
        let gnome_prefix = match op {
            ClipboardOp::Copy => "copy",
            ClipboardOp::Cut => "cut",
        };
        let gnome_payload = format!(
            "{gnome_prefix}\n{}",
            paths
                .iter()
                .map(|p| crate::dbus::path_to_file_uri(p))
                .collect::<Vec<_>>()
                .join("\n")
        );
        let p_uri = gdk::ContentProvider::for_bytes(
            "text/uri-list",
            &glib::Bytes::from_owned(uri_list.into_bytes()),
        );
        let p_gnome = gdk::ContentProvider::for_bytes(
            "x-special/gnome-copied-files",
            &glib::Bytes::from_owned(gnome_payload.into_bytes()),
        );
        let plain = paths
            .iter()
            .map(|p| p.to_string_lossy().to_string())
            .collect::<Vec<_>>()
            .join("\n");
        let p_text = gdk::ContentProvider::for_bytes(
            "text/plain;charset=utf-8",
            &glib::Bytes::from_owned(plain.into_bytes()),
        );
        let union = gdk::ContentProvider::new_union(&[p_uri, p_gnome, p_text]);
        let _ = clipboard.set_content(Some(&union));
    }
}

pub fn clear_system_clipboard(state: &SharedStateRc) {
    {
        let mut st = state.borrow_mut();
        st.clipboard.paths.clear();
        st.clipboard.op = None;
    }
    if let Some(display) = gdk::Display::default() {
        let _ = display.clipboard().set_content(gdk::ContentProvider::NONE);
    }
    std::thread::spawn(|| {
        let _ = crate::alis_actions::clipboard_clear();
    });
}

pub fn set_system_clipboard_text(text: &str) {
    if let Some(display) = gdk::Display::default() {
        display.clipboard().set_text(text);
    }
}

/// Read files from internal clipboard ONLY when this process still owns the Wayland/GTK
/// system clipboard (`clipboard.is_local()`); otherwise read directly from the system clipboard
/// (`x-special/gnome-copied-files` / `text/uri-list`) so external app copies always win.
pub fn read_clipboard_files<F>(state: &SharedStateRc, on_ready: F)
where
    F: FnOnce(Vec<PathBuf>, ClipboardOp) + 'static,
{
    let display = gdk::Display::default();
    let use_local = display
        .as_ref()
        .map(|d| d.clipboard().is_local())
        .unwrap_or(true);
    if use_local {
        let local = state.borrow().clipboard.clone();
        if let Some(op) = local.op
            && !local.paths.is_empty()
        {
            on_ready(local.paths, op);
            return;
        }
    } else {
        let mut st = state.borrow_mut();
        st.clipboard.paths.clear();
        st.clipboard.op = None;
    }

    let Some(display) = display else {
        on_ready(Vec::new(), ClipboardOp::Copy);
        return;
    };
    let clipboard = display.clipboard();
    let cb_cell = Rc::new(RefCell::new(Some(on_ready)));
    let cb_clone = cb_cell.clone();

    clipboard.read_async(
        &["x-special/gnome-copied-files", "text/uri-list"],
        glib::Priority::DEFAULT,
        gio::Cancellable::NONE,
        move |res| {
            let Some(callback) = cb_clone.borrow_mut().take() else {
                return;
            };
            let Ok((stream, mime)) = res else {
                callback(Vec::new(), ClipboardOp::Copy);
                return;
            };
            read_clipboard_stream_async(stream, mime, Vec::new(), Box::new(callback));
        },
    );
}

fn parse_clipboard_bytes(mime: &str, text: &str) -> (Vec<PathBuf>, ClipboardOp) {
    if mime == "x-special/gnome-copied-files" {
        let mut lines = text.lines();
        let op = match lines.next().unwrap_or("copy").trim() {
            "cut" => ClipboardOp::Cut,
            _ => ClipboardOp::Copy,
        };
        let rest: String = lines.collect::<Vec<_>>().join("\n");
        let paths = crate::dbus::parse_uri_list(&rest);
        (paths, op)
    } else {
        let paths = crate::dbus::parse_uri_list(text);
        (paths, ClipboardOp::Copy)
    }
}

fn read_clipboard_stream_async(
    stream: gio::InputStream,
    mime: glib::GString,
    mut buf: Vec<u8>,
    on_done: Box<dyn FnOnce(Vec<PathBuf>, ClipboardOp) + 'static>,
) {
    const MAX_CLIPBOARD_BYTES: usize = 2 * 1024 * 1024;
    if buf.len() >= MAX_CLIPBOARD_BYTES {
        let text = String::from_utf8_lossy(&buf);
        let (paths, op) = parse_clipboard_bytes(&mime, &text);
        on_done(paths, op);
        return;
    }
    let chunk_size = (MAX_CLIPBOARD_BYTES - buf.len()).min(65536);
    let stream_next = stream.clone();
    let mime_next = mime.clone();
    let mut on_done_cell = Some(on_done);
    stream.read_bytes_async(
        chunk_size,
        glib::Priority::DEFAULT,
        gio::Cancellable::NONE,
        move |res| {
            let Some(cb) = on_done_cell.take() else {
                return;
            };
            match res {
                Ok(bytes) if !bytes.is_empty() => {
                    buf.extend_from_slice(&bytes);
                    if buf.len() >= MAX_CLIPBOARD_BYTES {
                        let text = String::from_utf8_lossy(&buf);
                        let (paths, op) = parse_clipboard_bytes(&mime_next, &text);
                        cb(paths, op);
                    } else {
                        read_clipboard_stream_async(stream_next, mime_next, buf, cb);
                    }
                }
                _ => {
                    let text = String::from_utf8_lossy(&buf);
                    let (paths, op) = parse_clipboard_bytes(&mime_next, &text);
                    cb(paths, op);
                }
            }
        },
    );
}
