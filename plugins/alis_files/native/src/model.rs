use crate::config::{SortField, SortOrder};
use crate::git::GitBadge;
use chrono::{DateTime, Local};
use std::cmp::Ordering;
use std::collections::HashSet;
use std::ffi::OsStr;
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileKind {
    Directory,
    Image,
    Audio,
    Video,
    Pdf,
    Archive,
    Markdown,
    Code,
    Document,
    Text,
    Executable,
    Other,
}

#[derive(Debug, Clone)]
pub struct FileEntry {
    pub name: String,
    pub path: PathBuf,
    pub is_dir: bool,
    pub is_symlink: bool,
    pub is_broken_symlink: bool,
    pub is_hidden: bool,
    pub size: u64,
    pub modified: Option<SystemTime>,
    pub mode: u32,
    pub kind: FileKind,
    pub git_badge: Option<GitBadge>,
    pub trash_original_path: Option<String>,
}

impl FileEntry {
    pub fn from_path(path: PathBuf) -> std::io::Result<Self> {
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| path.to_string_lossy().to_string());
        let lmeta = fs::symlink_metadata(&path)?;
        let is_symlink = lmeta.file_type().is_symlink();
        let (meta, is_broken_symlink) = if is_symlink {
            match fs::metadata(&path) {
                Ok(m) => (m, false),
                Err(_) => (lmeta, true),
            }
        } else {
            (lmeta, false)
        };
        let is_dir = !is_broken_symlink && meta.is_dir();
        let mode = meta.permissions().mode();
        let kind = if is_broken_symlink {
            FileKind::Other
        } else {
            classify_path(&path, is_dir, mode)
        };
        Ok(Self {
            is_hidden: name.starts_with('.'),
            name,
            path,
            is_dir,
            is_symlink,
            is_broken_symlink,
            size: if is_dir { 0 } else { meta.len() },
            modified: meta.modified().ok(),
            mode,
            kind,
            git_badge: None,
            trash_original_path: None,
        })
    }

    pub fn icon_name(&self) -> &'static str {
        if self.is_broken_symlink {
            return "dialog-warning-symbolic";
        }
        if self.is_dir {
            return match self.name.as_str() {
                "Desktop" => "user-desktop",
                "Documents" => "folder-documents",
                "Downloads" => "folder-download",
                "Music" => "folder-music",
                "Pictures" => "folder-pictures",
                "Videos" => "folder-videos",
                _ => "folder",
            };
        }
        match self.kind {
            FileKind::Directory => "folder",
            FileKind::Image => "image-x-generic",
            FileKind::Audio => "audio-x-generic",
            FileKind::Video => "video-x-generic",
            FileKind::Pdf => "application-pdf",
            FileKind::Archive => "package-x-generic",
            FileKind::Markdown | FileKind::Document => "x-office-document",
            FileKind::Code => "text-x-script",
            FileKind::Text => "text-x-generic",
            FileKind::Executable => "application-x-executable",
            FileKind::Other => "text-x-generic",
        }
    }

    pub fn kind_label(&self) -> &'static str {
        if self.is_broken_symlink {
            return "Broken Symlink";
        }
        match self.kind {
            FileKind::Directory => "Folder",
            FileKind::Image => "Image",
            FileKind::Audio => "Audio",
            FileKind::Video => "Video",
            FileKind::Pdf => "PDF Document",
            FileKind::Archive => "Archive",
            FileKind::Markdown => "Markdown Note",
            FileKind::Code => "Source Code",
            FileKind::Document => "Document",
            FileKind::Text => "Plain Text",
            FileKind::Executable => "Executable",
            FileKind::Other => "File",
        }
    }

    pub fn supports_wallpaper(&self) -> bool {
        !self.is_dir && matches!(self.kind, FileKind::Image | FileKind::Video)
    }

    pub fn supports_local_music(&self) -> bool {
        if self.is_dir {
            folder_contains_audio(&self.path)
        } else {
            self.kind == FileKind::Audio
        }
    }

    pub fn supports_image_tools(&self) -> bool {
        !self.is_dir && !self.is_broken_symlink && self.kind == FileKind::Image
    }

    pub fn supports_nexus(&self) -> bool {
        !self.is_dir
            && matches!(
                self.kind,
                FileKind::Markdown | FileKind::Pdf | FileKind::Text | FileKind::Document | FileKind::Image
            )
    }

    pub fn is_extractable_archive(&self) -> bool {
        !self.is_dir && crate::archive::is_supported_archive(&self.path)
    }

    /// True when the file's user execute bit (`+x`) is enabled (and it is not a directory/broken link).
    pub fn is_executable(&self) -> bool {
        !self.is_dir && !self.is_broken_symlink && (self.mode & 0o100) != 0
    }
}

pub fn classify_path(path: &Path, is_dir: bool, mode: u32) -> FileKind {
    if is_dir {
        return FileKind::Directory;
    }
    let name_lower = path
        .file_name()
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    if name_lower.ends_with(".tar.gz")
        || name_lower.ends_with(".tar.xz")
        || name_lower.ends_with(".tar.zst")
        || name_lower.ends_with(".tar.bz2")
    {
        return FileKind::Archive;
    }
    let ext = path
        .extension()
        .map(|e| e.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    match ext.as_str() {
        "png" | "jpg" | "jpeg" | "webp" | "gif" | "bmp" | "svg" | "avif" | "ico" | "tif" | "tiff"
        | "jxl" | "heic" | "heif" => FileKind::Image,
        "mp3" | "flac" | "ogg" | "opus" | "wav" | "m4a" | "aac" | "wma" | "aiff" => FileKind::Audio,
        "mp4" | "mkv" | "webm" | "mov" | "avi" | "m4v" | "flv" | "wmv" => FileKind::Video,
        "pdf" => FileKind::Pdf,
        "zip" | "tar" | "tgz" | "txz" | "tzst" | "tbz2" | "7z" | "rar" | "gz" | "xz" | "zst" | "bz2" => {
            FileKind::Archive
        }
        "md" | "markdown" | "mdx" | "org" | "base" => FileKind::Markdown,
        "rs" | "py" | "js" | "ts" | "jsx" | "tsx" | "qml" | "c" | "h" | "cpp" | "hpp" | "go" | "java"
        | "kt" | "swift" | "sh" | "bash" | "zsh" | "fish" | "kdl" | "toml" | "yaml" | "yml" | "json"
        | "xml" | "html" | "htm" | "css" | "scss" | "sql" | "lua" | "zig" | "nix" | "rb" | "php"
        | "makefile" | "cmake" | "dockerfile" => FileKind::Code,
        "doc" | "docx" | "docm" | "dotx" | "odt" | "fodt" | "rtf" | "epub" | "ppt" | "pptx"
        | "pptm" | "ppsx" | "odp" | "fodp" | "xls" | "xlsx" | "xlsm" | "ods" | "fods" | "csv" => {
            FileKind::Document
        }
        "txt" | "log" | "conf" | "cfg" | "ini" | "env" | "gitignore" | "desktop" | "service" => {
            FileKind::Text
        }
        _ => {
            if matches!(
                name_lower.as_str(),
                "makefile" | "dockerfile" | "readme" | "license" | "justfile" | "pkgbuild"
            ) {
                FileKind::Text
            } else if (mode & 0o111) != 0 {
                FileKind::Executable
            } else {
                FileKind::Other
            }
        }
    }
}

pub fn current_euid() -> u32 {
    unsafe extern "C" {
        fn geteuid() -> u32;
    }
    unsafe { geteuid() }
}

fn unescape_mountinfo_path(raw: &str) -> PathBuf {
    let mut out: Vec<u8> = Vec::with_capacity(raw.len());
    let bytes = raw.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'\\'
            && i + 3 < bytes.len()
            && (b'0'..=b'3').contains(&bytes[i + 1])
            && (b'0'..=b'7').contains(&bytes[i + 2])
            && (b'0'..=b'7').contains(&bytes[i + 3])
        {
            let v = ((bytes[i + 1] - b'0') << 6)
                | ((bytes[i + 2] - b'0') << 3)
                | (bytes[i + 3] - b'0');
            out.push(v);
            i += 4;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    PathBuf::from(OsStr::from_bytes(&out))
}

fn parse_mountinfo_entries() -> Vec<(PathBuf, String)> {
    type MountinfoCache = Mutex<Option<(Instant, Vec<(PathBuf, String)>)>>;
    static CACHE: OnceLock<MountinfoCache> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(guard) = cache.lock()
        && let Some((ts, ref cached)) = *guard
        && ts.elapsed() < Duration::from_millis(1500)
    {
        return cached.clone();
    }
    let Ok(raw) = fs::read_to_string("/proc/self/mountinfo") else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for line in raw.lines() {
        let Some((left, right)) = line.split_once(" - ") else {
            continue;
        };
        let lp: Vec<&str> = left.split_whitespace().collect();
        let rp: Vec<&str> = right.split_whitespace().collect();
        if lp.len() < 5 || rp.is_empty() {
            continue;
        }
        let mp = unescape_mountinfo_path(lp[4]);
        let fstype = rp[0].to_string();
        out.push((mp, fstype));
    }
    if let Ok(mut guard) = cache.lock() {
        *guard = Some((Instant::now(), out.clone()));
    }
    out
}

fn is_remote_or_fuse_fstype(lower: &str, path: &Path) -> bool {
    if matches!(
        lower,
        "cifs"
            | "smb3"
            | "smbfs"
            | "nfs"
            | "nfs4"
            | "sshfs"
            | "davfs"
            | "9p"
            | "afs"
            | "ceph"
            | "glusterfs"
            | "gphotofs"
            | "mtpfs"
            | "fuse.sshfs"
            | "fuse.gvfsd-fuse"
            | "fuse.rclone"
            | "fuse.s3fs"
            | "fuse.davfs"
            | "fuse.mtpfs"
            | "fuse.jmtpfs"
            | "fuse.go-mtpfs"
            | "fuse.encfs"
            | "fuse.gocryptfs"
            | "fuse.portal"
    ) {
        return true;
    }
    if lower.starts_with("fuse.") && lower != "fuse.ntfs" && lower != "fuse.exfat" {
        let p_str = path.to_string_lossy();
        if p_str.contains("/gvfs/")
            || lower.contains("ssh")
            || lower.contains("smb")
            || lower.contains("ftp")
            || lower.contains("dav")
            || lower.contains("rclone")
        {
            return true;
        }
    }
    false
}

/// Selects the filesystem type (lowercased) for `path` from `(mountpoint, fstype)` pairs using longest prefix match.
pub(crate) fn fstype_for_path_in_mounts(path: &Path, mounts: &[(PathBuf, String)]) -> Option<String> {
    let mut best_len = 0usize;
    let mut best_fs: Option<String> = None;
    for (mp, fstype) in mounts {
        if path.starts_with(mp) {
            let len = mp.as_os_str().len();
            if len >= best_len {
                best_len = len;
                best_fs = Some(fstype.to_ascii_lowercase());
            }
        }
    }
    best_fs
}

/// Returns the lowercased kernel filesystem type owning `path` (e.g. `"ext4"`, `"ntfs3"`).
pub fn fstype_for_path(path: &Path) -> Option<String> {
    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        std::env::current_dir().ok()?.join(path)
    };
    let mounts = parse_mountinfo_entries();
    fstype_for_path_in_mounts(&abs, &mounts)
}

/// Returns true when `path` resides on a remote, network, or slow userspace FUSE mount
/// (e.g. sshfs, gvfsd-fuse, rclone, cifs/smb, nfs, mtp) where aggressive inotify watching
/// or thumbnail generation should be skipped to prevent stalls.
pub fn is_remote_or_fuse_path(path: &Path) -> bool {
    let Some(fs_type) = fstype_for_path(path) else {
        return false;
    };
    is_remote_or_fuse_fstype(&fs_type, path)
}

/// Bounded check for whether a folder contains at least one audio track (up to 2 levels, 128 entries).
pub fn folder_contains_audio(dir: &Path) -> bool {
    if !dir.is_dir() || is_remote_or_fuse_path(dir) {
        return false;
    }
    let mut queue: Vec<(PathBuf, u8)> = vec![(dir.to_path_buf(), 0)];
    let mut inspected = 0usize;
    while let Some((cur, depth)) = queue.pop() {
        let Ok(rd) = fs::read_dir(&cur) else {
            continue;
        };
        for entry in rd.flatten() {
            inspected += 1;
            if inspected > 128 {
                return false;
            }
            let p = entry.path();
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_dir() && !ft.is_symlink() {
                if depth < 1 {
                    queue.push((p, depth + 1));
                }
            } else if ft.is_file() && classify_path(&p, false, 0o644) == FileKind::Audio {
                return true;
            }
        }
    }
    false
}

pub fn trash_files_dir() -> PathBuf {
    crate::config::data_dir().join("Trash/files")
}

pub fn trash_info_dir() -> PathBuf {
    crate::config::data_dir().join("Trash/info")
}

pub fn is_trash_dir(path: &Path) -> bool {
    path == trash_files_dir()
}

/// Returns `(trash_root, mount_topdir)` for the user's home XDG Trash plus any mounted
/// external filesystems containing `.Trash-$UID` or `.Trash/$UID` (FreeDesktop Trash spec).
pub fn all_trash_roots() -> Vec<(PathBuf, Option<PathBuf>)> {
    let mut roots = Vec::new();
    let home_trash = crate::config::data_dir().join("Trash");
    let home_dev = fs::metadata(&home_trash)
        .or_else(|_| fs::metadata(crate::config::data_dir()))
        .ok()
        .map(|m| m.dev());
    roots.push((home_trash.clone(), None));

    let uid = current_euid();
    let mut seen: HashSet<PathBuf> = HashSet::new();
    seen.insert(home_trash);

    for (mp, fstype) in parse_mountinfo_entries() {
        let low = fstype.to_ascii_lowercase();
        if matches!(
            low.as_str(),
            "proc"
                | "sysfs"
                | "devtmpfs"
                | "devpts"
                | "tmpfs"
                | "cgroup"
                | "cgroup2"
                | "pstore"
                | "securityfs"
                | "debugfs"
                | "tracefs"
                | "configfs"
                | "fusectl"
                | "hugetlbfs"
                | "mqueue"
                | "autofs"
                | "efivarfs"
                | "bpf"
                | "ramfs"
                | "rpc_pipefs"
                | "overlay"
                | "squashfs"
        ) {
            continue;
        }
        if mp == Path::new("/") || is_remote_or_fuse_fstype(&low, &mp) {
            continue;
        }
        if let Some(hdev) = home_dev
            && fs::metadata(&mp).ok().map(|m| m.dev()) == Some(hdev)
        {
            continue;
        }
        for cand in [
            mp.join(format!(".Trash-{uid}")),
            mp.join(".Trash").join(uid.to_string()),
        ] {
            if cand.join("files").is_dir() && seen.insert(cand.clone()) {
                roots.push((cand, Some(mp.clone())));
            }
        }
    }
    roots
}

/// Given a trashed item path inside `<trash_root>/files/<name>`, returns `(trash_root, info_path, mount_topdir)`.
pub fn trash_item_location(trash_item: &Path) -> Option<(PathBuf, PathBuf, Option<PathBuf>)> {
    let name = trash_item.file_name()?;
    let files_dir = trash_item.parent()?;
    if files_dir.file_name().and_then(|s| s.to_str()) != Some("files") {
        return None;
    }
    let trash_root = files_dir.parent()?.to_path_buf();
    let mut info_name = name.to_os_string();
    info_name.push(".trashinfo");
    let info_path = trash_root.join("info").join(info_name);

    let home_trash = crate::config::data_dir().join("Trash");
    let mount_topdir = if trash_root == home_trash {
        None
    } else {
        // `.Trash-$uid` -> parent is mount topdir; `.Trash/$uid` -> grandparent is mount topdir.
        let parent = trash_root.parent()?;
        if parent.file_name().and_then(|s| s.to_str()) == Some(".Trash") {
            parent.parent().map(Path::to_path_buf)
        } else {
            Some(parent.to_path_buf())
        }
    };
    Some((trash_root, info_path, mount_topdir))
}

pub fn trash_info_path_for(trash_item: &Path) -> Option<PathBuf> {
    trash_item_location(trash_item).map(|(_, info, _)| info)
}

pub fn is_in_any_trash(path: &Path) -> bool {
    if path.starts_with(trash_files_dir()) {
        return true;
    }
    all_trash_roots()
        .into_iter()
        .any(|(root, _)| path.starts_with(root.join("files")))
}

pub fn count_all_trash_items() -> usize {
    let mut total = 0usize;
    for (root, _) in all_trash_roots() {
        let files = root.join("files");
        if let Ok(rd) = fs::read_dir(&files) {
            total += rd.filter_map(Result::ok).count();
        }
    }
    total
}

pub fn read_directory(dir: &Path, show_hidden: bool) -> std::io::Result<Vec<FileEntry>> {
    let mut items = Vec::new();
    let in_trash = is_trash_dir(dir);
    if in_trash {
        let _ = fs::create_dir_all(dir);
        for (trash_root, _) in all_trash_roots() {
            let files_dir = trash_root.join("files");
            let Ok(rd) = fs::read_dir(&files_dir) else {
                continue;
            };
            for entry_res in rd {
                let Ok(entry) = entry_res else {
                    continue;
                };
                let path = entry.path();
                let Ok(mut fe) = FileEntry::from_path(path.clone()) else {
                    continue;
                };
                if !show_hidden && fe.is_hidden {
                    continue;
                }
                fe.trash_original_path = read_trash_original_path_for(&path);
                items.push(fe);
            }
        }
        return Ok(items);
    }

    for entry_res in fs::read_dir(dir)? {
        let Ok(entry) = entry_res else {
            continue;
        };
        let path = entry.path();
        let Ok(fe) = FileEntry::from_path(path) else {
            continue;
        };
        if !show_hidden && fe.is_hidden {
            continue;
        }
        items.push(fe);
    }
    Ok(items)
}

pub fn read_trash_original_path_os_for(trash_item: &Path) -> Option<PathBuf> {
    let (_, info_file, mount_topdir) = trash_item_location(trash_item)?;
    let raw = fs::read_to_string(info_file).ok()?;
    for line in raw.lines() {
        if let Some(rest) = line.strip_prefix("Path=") {
            let decoded = PathBuf::from(crate::dbus::percent_decode_os(rest.trim_end_matches('\r')));
            if decoded.is_absolute() {
                return Some(decoded);
            }
            if let Some(top) = mount_topdir {
                return Some(top.join(decoded));
            }
            return Some(crate::config::home_dir().join(decoded));
        }
    }
    None
}

pub fn read_trash_original_path_for(trash_item: &Path) -> Option<String> {
    read_trash_original_path_os_for(trash_item).map(|p| p.to_string_lossy().to_string())
}

pub fn sort_entries(entries: &mut [FileEntry], field: SortField, order: SortOrder, dirs_first: bool) {
    entries.sort_by(|a, b| {
        if dirs_first && a.is_dir != b.is_dir {
            return if a.is_dir {
                Ordering::Less
            } else {
                Ordering::Greater
            };
        }
        let cmp = match field {
            SortField::Name => natural_cmp(&a.name, &b.name),
            SortField::Size => a
                .size
                .cmp(&b.size)
                .then_with(|| natural_cmp(&a.name, &b.name)),
            SortField::Modified => a
                .modified
                .cmp(&b.modified)
                .then_with(|| natural_cmp(&a.name, &b.name)),
            SortField::Kind => a
                .kind_label()
                .cmp(b.kind_label())
                .then_with(|| natural_cmp(&a.name, &b.name)),
        };
        match order {
            SortOrder::Asc => cmp,
            SortOrder::Desc => cmp.reverse(),
        }
    });
}

/// Natural case-insensitive filename comparison (e.g. `img2.png` < `img10.png`).
pub fn natural_cmp(a: &str, b: &str) -> Ordering {
    let mut ia = a.chars().peekable();
    let mut ib = b.chars().peekable();
    loop {
        match (ia.peek(), ib.peek()) {
            (None, None) => return a.cmp(b),
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(&ca), Some(&cb)) if ca.is_ascii_digit() && cb.is_ascii_digit() => {
                let mut na = String::new();
                while let Some(&c) = ia.peek() {
                    if c.is_ascii_digit() {
                        na.push(c);
                        ia.next();
                    } else {
                        break;
                    }
                }
                let mut nb = String::new();
                while let Some(&c) = ib.peek() {
                    if c.is_ascii_digit() {
                        nb.push(c);
                        ib.next();
                    } else {
                        break;
                    }
                }
                let ta = na.trim_start_matches('0');
                let tb = nb.trim_start_matches('0');
                let cmp = ta.len().cmp(&tb.len()).then_with(|| ta.cmp(tb));
                if cmp != Ordering::Equal {
                    return cmp;
                }
            }
            (Some(_), Some(_)) => {
                let ca = ia.next().unwrap().to_ascii_lowercase();
                let cb = ib.next().unwrap().to_ascii_lowercase();
                if ca != cb {
                    return ca.cmp(&cb);
                }
            }
        }
    }
}

pub fn format_size(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    if bytes < 1024 {
        return format!("{bytes} B");
    }
    let mut val = bytes as f64;
    let mut idx = 0usize;
    while val >= 1024.0 && idx + 1 < UNITS.len() {
        val /= 1024.0;
        idx += 1;
    }
    if val >= 100.0 {
        format!("{val:.0} {}", UNITS[idx])
    } else if val >= 10.0 {
        format!("{val:.1} {}", UNITS[idx])
    } else {
        format!("{val:.2} {}", UNITS[idx])
    }
}

pub fn format_time(t: Option<SystemTime>) -> String {
    let Some(st) = t else {
        return "—".into();
    };
    let dt: DateTime<Local> = st.into();
    dt.format("%Y-%m-%d %H:%M").to_string()
}

pub fn format_permissions(mode: u32) -> String {
    let mut out = String::with_capacity(9);
    let bits = [
        (0o400, 'r'),
        (0o200, 'w'),
        (0o100, 'x'),
        (0o040, 'r'),
        (0o020, 'w'),
        (0o010, 'x'),
        (0o004, 'r'),
        (0o002, 'w'),
        (0o001, 'x'),
    ];
    for (mask, ch) in bits {
        out.push(if (mode & mask) != 0 { ch } else { '-' });
    }
    format!("{out} ({:03o})", mode & 0o777)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn natural_sorting_orders_numbers_properly() {
        let mut names = vec!["file10.txt", "file2.txt", "file1.txt", "File03.txt"];
        names.sort_by(|a, b| natural_cmp(a, b));
        assert_eq!(names, vec!["file1.txt", "file2.txt", "File03.txt", "file10.txt"]);
    }

    #[test]
    fn classify_extensions_and_human_size() {
        assert_eq!(classify_path(Path::new("wall.webp"), false, 0o644), FileKind::Image);
        assert_eq!(classify_path(Path::new("song.flac"), false, 0o644), FileKind::Audio);
        assert_eq!(classify_path(Path::new("note.md"), false, 0o644), FileKind::Markdown);
        assert_eq!(classify_path(Path::new("backup.tar.zst"), false, 0o644), FileKind::Archive);
        assert_eq!(classify_path(Path::new("run.sh"), false, 0o755), FileKind::Code);
        assert_eq!(classify_path(Path::new("bin"), false, 0o755), FileKind::Executable);
        assert_eq!(classify_path(Path::new("book.pdf"), false, 0o644), FileKind::Pdf);
        for ext in [
            "doc", "docx", "docm", "dotx", "odt", "fodt", "rtf", "epub", "ppt", "pptx", "pptm",
            "ppsx", "odp", "fodp", "xls", "xlsx", "xlsm", "ods", "fods", "csv",
        ] {
            let p = format!("sample.{ext}");
            assert_eq!(
                classify_path(Path::new(&p), false, 0o644),
                FileKind::Document,
                "expected Document kind for {p}"
            );
        }
        assert_eq!(format_size(512), "512 B");
        assert_eq!(format_size(1536), "1.50 KB");
        assert_eq!(format_size(12 * 1024 * 1024), "12.0 MB");
    }

    #[test]
    fn executable_detection_honors_user_exec_bit() {
        let mk = |is_dir: bool, broken: bool, mode: u32| FileEntry {
            name: "run.sh".into(),
            path: PathBuf::from("/tmp/run.sh"),
            is_dir,
            is_symlink: false,
            is_broken_symlink: broken,
            is_hidden: false,
            size: 12,
            modified: None,
            mode,
            kind: classify_path(Path::new("run.sh"), is_dir, mode),
            git_badge: None,
            trash_original_path: None,
        };
        assert!(mk(false, false, 0o755).is_executable());
        assert!(mk(false, false, 0o700).is_executable());
        assert!(!mk(false, false, 0o644).is_executable());
        assert!(!mk(true, false, 0o755).is_executable());
        assert!(!mk(false, true, 0o755).is_executable());
    }

    #[test]
    fn fstype_for_path_picks_longest_mountpoint_prefix() {
        let mounts = vec![
            (PathBuf::from("/"), "ext4".to_string()),
            (PathBuf::from("/home"), "ext4".to_string()),
            (PathBuf::from("/home/user/Shared_Documents"), "ntfs3".to_string()),
        ];
        assert_eq!(
            fstype_for_path_in_mounts(
                Path::new("/home/user/Shared_Documents/.Trash-1000/files/x"),
                &mounts
            )
            .as_deref(),
            Some("ntfs3")
        );
        assert_eq!(
            fstype_for_path_in_mounts(Path::new("/home/user/.local/share/Trash/files/x"), &mounts)
                .as_deref(),
            Some("ext4")
        );
    }

    #[test]
    fn unescape_mountinfo_path_handles_octal_and_utf8_after_backslash() {
        assert_eq!(
            unescape_mountinfo_path(r"/mnt/My\040Drive"),
            PathBuf::from("/mnt/My Drive")
        );
        // Must not panic when backslash is followed by multi-byte UTF-8 sequence
        assert_eq!(
            unescape_mountinfo_path("/mnt/a\\é_dir"),
            PathBuf::from("/mnt/a\\é_dir")
        );
    }
}
