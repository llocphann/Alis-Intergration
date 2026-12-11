use crate::model::FileKind;
use crate::thumbnails::{
    LruCache, commit_tmp_file, is_non_empty_file, low_priority_command, prune_disk_cache_in,
    render_pdf_page_in, run_command_with_timeout_cancel, safe_cli_path, stable_thumb_hash,
    touch_cache_mtime,
};
use std::collections::{HashMap, VecDeque};
use std::fs;
use std::io::Read;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::{Duration, SystemTime};

const DOC_CACHE_MAX_BYTES: u64 = 256 * 1024 * 1024;
const DOC_CACHE_MAX_FILES: usize = 600;
const MAX_OFFICE_CONVERT_BYTES: u64 = 100 * 1024 * 1024;
const OFFICE_CMD_TIMEOUT: Duration = Duration::from_secs(25);
const PDFINFO_TIMEOUT: Duration = Duration::from_secs(10);
const STALE_TMP_AGE: Duration = Duration::from_secs(600);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DocPreviewKind {
    Pdf,
    OfficeConvertible,
}

#[derive(Debug, Clone)]
pub struct DocPageResult {
    pub source_path: PathBuf,
    pub page: u32,
    pub total_pages: u32,
    pub image_path: PathBuf,
    pub converted: bool,
}

pub fn preview_kind_for_path(path: &Path) -> Option<DocPreviewKind> {
    let ext = path
        .extension()
        .map(|e| e.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_default();
    match ext.as_str() {
        "pdf" => Some(DocPreviewKind::Pdf),
        "docx" | "doc" | "docm" | "dotx" | "odt" | "fodt" | "rtf" | "pptx" | "ppt" | "pptm"
        | "ppsx" | "odp" | "fodp" | "xlsx" | "xls" | "xlsm" | "ods" | "fods" => {
            Some(DocPreviewKind::OfficeConvertible)
        }
        _ => None,
    }
}

pub fn supports_document_preview(path: &Path) -> bool {
    preview_kind_for_path(path).is_some()
}

pub fn is_text_snippet_path(path: &Path) -> bool {
    let kind = crate::model::classify_path(path, false, 0o644);
    if matches!(kind, FileKind::Text | FileKind::Code | FileKind::Markdown) {
        return true;
    }
    path.extension()
        .is_some_and(|e| e.to_string_lossy().eq_ignore_ascii_case("csv"))
}

pub fn doc_preview_cache_dir() -> PathBuf {
    static STALE_CLEANED: OnceLock<()> = OnceLock::new();
    let dir = crate::config::cache_dir().join("alis/files-doc-preview");
    let _ = fs::create_dir_all(&dir);
    STALE_CLEANED.get_or_init(|| {
        cleanup_stale_temp_dirs_in_with_prefix(&dir, ".tmp-conv-", STALE_TMP_AGE);
        cleanup_stale_temp_dirs_in_with_prefix(&std::env::temp_dir(), "alis-lo-prof-", STALE_TMP_AGE);
    });
    dir
}

fn cleanup_stale_temp_dirs_in_with_prefix(parent_dir: &Path, prefix: &str, max_age: Duration) {
    let Ok(rd) = fs::read_dir(parent_dir) else {
        return;
    };
    let now = SystemTime::now();
    for ent in rd.flatten() {
        let name = ent.file_name();
        if !name.to_string_lossy().starts_with(prefix) {
            continue;
        }
        let p = ent.path();
        let is_stale = fs::metadata(&p)
            .and_then(|m| m.modified())
            .ok()
            .and_then(|mtime| now.duration_since(mtime).ok())
            .is_some_and(|age| age >= max_age);
        if is_stale {
            let _ = fs::remove_dir_all(&p);
        }
    }
}

static DOC_TMP_SEQ: AtomicU64 = AtomicU64::new(1);
static DOC_WRITE_COUNTER: AtomicU64 = AtomicU64::new(0);
static DOC_PRUNE_RUNNING: AtomicBool = AtomicBool::new(false);

fn maybe_schedule_doc_cache_prune(cache_dir: &Path) {
    let count = DOC_WRITE_COUNTER.fetch_add(1, Ordering::Relaxed);
    if count != 0 && !count.is_multiple_of(32) {
        return;
    }
    if DOC_PRUNE_RUNNING
        .compare_exchange(false, true, Ordering::AcqRel, Ordering::Relaxed)
        .is_err()
    {
        return;
    }
    let dir = cache_dir.to_path_buf();
    let _ = std::thread::Builder::new()
        .name("alis-doc-prune".into())
        .spawn(move || {
            let _ = prune_disk_cache_in(&dir, DOC_CACHE_MAX_BYTES, DOC_CACHE_MAX_FILES);
            DOC_PRUNE_RUNNING.store(false, Ordering::Release);
        });
}

fn resolve_soffice_bin() -> Option<PathBuf> {
    static BIN: OnceLock<Option<PathBuf>> = OnceLock::new();
    BIN.get_or_init(|| {
        for candidate in [
            "/usr/bin/soffice",
            "/usr/bin/libreoffice",
            "/usr/local/bin/soffice",
            "/usr/local/bin/libreoffice",
        ] {
            let p = Path::new(candidate);
            if p.is_file() {
                return Some(p.to_path_buf());
            }
        }
        if let Some(path_var) = std::env::var_os("PATH") {
            for dir in std::env::split_paths(&path_var) {
                for name in ["soffice", "libreoffice"] {
                    let candidate = dir.join(name);
                    if candidate.is_file() {
                        return Some(candidate);
                    }
                }
            }
        }
        None
    })
    .clone()
}

fn path_to_file_url(path: &Path) -> String {
    let mut out = String::from("file://");
    for &b in path.as_os_str().as_bytes() {
        let keep = b.is_ascii_alphanumeric() || matches!(b, b'/' | b'-' | b'_' | b'.' | b'~');
        if keep {
            out.push(char::from(b));
        } else {
            use std::fmt::Write;
            let _ = write!(out, "%{b:02X}");
        }
    }
    out
}

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(path: PathBuf) -> std::io::Result<Self> {
        fs::create_dir_all(&path)?;
        Ok(Self { path })
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

type InFlightSlot = Arc<(Mutex<Option<Result<PathBuf, String>>>, Condvar)>;

fn in_flight_map() -> &'static Mutex<HashMap<u64, InFlightSlot>> {
    static MAP: OnceLock<Mutex<HashMap<u64, InFlightSlot>>> = OnceLock::new();
    MAP.get_or_init(|| Mutex::new(HashMap::new()))
}

fn conversion_semaphore() -> &'static Mutex<()> {
    static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| Mutex::new(()))
}

struct InFlightGuard {
    key: u64,
    slot: InFlightSlot,
    finished: bool,
}

impl InFlightGuard {
    fn finish(mut self, res: Result<PathBuf, String>) -> Result<PathBuf, String> {
        if let Ok(mut map) = in_flight_map().lock() {
            map.remove(&self.key);
        }
        let (lock, cvar) = &*self.slot;
        if let Ok(mut guard) = lock.lock() {
            *guard = Some(res.clone());
            cvar.notify_all();
        }
        self.finished = true;
        res
    }
}

impl Drop for InFlightGuard {
    fn drop(&mut self) {
        if self.finished {
            return;
        }
        if let Ok(mut map) = in_flight_map().lock() {
            map.remove(&self.key);
        }
        let (lock, cvar) = &*self.slot;
        if let Ok(mut guard) = lock.lock()
            && guard.is_none()
        {
            *guard = Some(Err("Document conversion aborted".into()));
            cvar.notify_all();
        }
    }
}

fn check_cancelled(cancel: Option<&AtomicBool>) -> Result<(), String> {
    if cancel.is_some_and(|flag| flag.load(Ordering::Relaxed)) {
        Err("cancelled".into())
    } else {
        Ok(())
    }
}

pub fn ensure_converted_pdf_in(
    cache_dir: &Path,
    path: &Path,
    cancel: Option<&AtomicBool>,
) -> Result<PathBuf, String> {
    check_cancelled(cancel)?;
    if crate::model::is_remote_or_fuse_path(path) {
        return Err("Document preview conversion is disabled for remote mounts".into());
    }
    let meta = fs::metadata(path).map_err(|e| format!("Cannot inspect file: {e}"))?;
    if !meta.is_file() || meta.len() == 0 {
        return Err("Document file is empty or not a regular file".into());
    }
    if meta.len() > MAX_OFFICE_CONVERT_BYTES {
        return Err("Document exceeds 100 MB preview limit".into());
    }

    let mtime = meta.modified().ok();
    let hash = stable_thumb_hash(
        path.as_os_str().as_bytes(),
        0,
        None,
        Some(meta.len()),
        mtime,
    );
    let cached_pdf = cache_dir.join(format!("conv-v1-{hash:016x}.pdf"));

    // Allow at most one retry if we joined a concurrent caller whose own cancel fired.
    for attempt in 0..2 {
        check_cancelled(cancel)?;
        if is_non_empty_file(&cached_pdf) {
            touch_cache_mtime(&cached_pdf);
            return Ok(cached_pdf);
        }

        let (slot, is_leader) = {
            let mut map = in_flight_map()
                .lock()
                .map_err(|_| "Conversion registry lock poisoned".to_string())?;
            if let Some(existing) = map.get(&hash) {
                (existing.clone(), false)
            } else {
                let created: InFlightSlot = Arc::new((Mutex::new(None), Condvar::new()));
                map.insert(hash, created.clone());
                (created, true)
            }
        };

        if !is_leader {
            let (lock, cvar) = &*slot;
            let mut guard = match lock.lock() {
                Ok(g) => g,
                Err(poisoned) => poisoned.into_inner(),
            };
            while guard.is_none() {
                if cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
                    return Err("cancelled".into());
                }
                let (next_guard, _) = match cvar.wait_timeout(guard, Duration::from_millis(80)) {
                    Ok(res) => res,
                    Err(poisoned) => poisoned.into_inner(),
                };
                guard = next_guard;
            }
            match guard.as_ref().expect("slot resolved") {
                Ok(p) => return Ok(p.clone()),
                Err(msg) if msg == "cancelled" && attempt == 0 => continue,
                Err(msg) => return Err(msg.clone()),
            }
        }

        let guard = InFlightGuard {
            key: hash,
            slot,
            finished: false,
        };
        let result = run_libreoffice_conversion(cache_dir, path, &cached_pdf, cancel);
        return guard.finish(result);
    }

    Err("cancelled".into())
}

fn run_libreoffice_conversion(
    cache_dir: &Path,
    src_path: &Path,
    cached_pdf: &Path,
    cancel: Option<&AtomicBool>,
) -> Result<PathBuf, String> {
    check_cancelled(cancel)?;
    let _sem_guard = loop {
        check_cancelled(cancel)?;
        match conversion_semaphore().try_lock() {
            Ok(guard) => break guard,
            Err(std::sync::TryLockError::WouldBlock) => {
                std::thread::sleep(Duration::from_millis(25));
            }
            Err(std::sync::TryLockError::Poisoned(_)) => {
                return Err("Conversion semaphore poisoned".to_string());
            }
        }
    };
    check_cancelled(cancel)?;

    if is_non_empty_file(cached_pdf) {
        touch_cache_mtime(cached_pdf);
        return Ok(cached_pdf.to_path_buf());
    }

    let soffice = resolve_soffice_bin()
        .ok_or_else(|| "LibreOffice is not installed for Office document preview".to_string())?;

    let _ = fs::create_dir_all(cache_dir);
    let seq = DOC_TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let pid = std::process::id();

    let profile_dir = std::env::temp_dir().join(format!("alis-lo-prof-{pid}-{seq}"));
    let _profile_guard = TempDirGuard::new(profile_dir.clone())
        .map_err(|e| format!("Cannot create LibreOffice profile dir: {e}"))?;

    let out_dir = cache_dir.join(format!(".tmp-conv-{pid}-{seq}"));
    let _out_guard = TempDirGuard::new(out_dir.clone())
        .map_err(|e| format!("Cannot create temp conversion output dir: {e}"))?;

    let abs_input = if src_path.is_absolute() {
        src_path.to_path_buf()
    } else {
        std::env::current_dir()
            .map(|cwd| cwd.join(src_path))
            .unwrap_or_else(|_| src_path.to_path_buf())
    };
    let safe_in = safe_cli_path(&abs_input);
    let user_inst = format!("-env:UserInstallation={}", path_to_file_url(&profile_dir));

    let mut cmd = low_priority_command(&soffice.to_string_lossy());
    cmd.args([
        "--headless",
        "--nologo",
        "--nodefault",
        "--norestore",
        "--nofirststartwizard",
        "--invisible",
    ])
    .arg(&user_inst)
    .args(["--convert-to", "pdf", "--outdir"])
    .arg(&out_dir)
    .arg(&safe_in)
    .env("SAL_USE_VCLPLUGIN", "svp")
    .env_remove("WAYLAND_DISPLAY")
    .env_remove("DISPLAY");

    let out = match run_command_with_timeout_cancel(&mut cmd, OFFICE_CMD_TIMEOUT, cancel) {
        Some(o) => o,
        None => {
            check_cancelled(cancel)?;
            return Err("Timed out converting Office document".to_string());
        }
    };
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        let detail = stderr.trim();
        return Err(if detail.is_empty() {
            "LibreOffice conversion failed".to_string()
        } else {
            format!("LibreOffice conversion failed: {detail}")
        });
    }

    let produced_pdf = fs::read_dir(&out_dir)
        .ok()
        .and_then(|rd| {
            rd.flatten()
                .map(|ent| ent.path())
                .find(|p| {
                    p.is_file()
                        && p.extension()
                            .is_some_and(|e| e.to_string_lossy().eq_ignore_ascii_case("pdf"))
                })
        })
        .ok_or_else(|| "LibreOffice did not produce a PDF output".to_string())?;

    let committed = commit_tmp_file(&produced_pdf, cached_pdf)
        .ok_or_else(|| "Converted PDF output was empty".to_string())?;
    maybe_schedule_doc_cache_prune(cache_dir);
    Ok(committed)
}

fn page_count_cache() -> &'static Mutex<LruCache<u64, u32>> {
    static CACHE: OnceLock<Mutex<LruCache<u64, u32>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(LruCache::new(256)))
}

fn pdf_page_count_cached(pdf_path: &Path, cancel: Option<&AtomicBool>) -> Result<u32, String> {
    check_cancelled(cancel)?;
    let meta = fs::metadata(pdf_path).map_err(|e| format!("Cannot stat PDF: {e}"))?;
    if !meta.is_file() || meta.len() == 0 {
        return Err("PDF file is empty or unreadable".into());
    }
    let cache_key = stable_thumb_hash(
        pdf_path.as_os_str().as_bytes(),
        0,
        None,
        Some(meta.len()),
        meta.modified().ok(),
    );
    if let Ok(mut guard) = page_count_cache().lock()
        && let Some(&cached) = guard.get(&cache_key)
    {
        return Ok(cached);
    }

    let safe_in = safe_cli_path(pdf_path);
    let mut cmd = Command::new("pdfinfo");
    cmd.arg("--").arg(&safe_in);
    let pages = match run_command_with_timeout_cancel(&mut cmd, PDFINFO_TIMEOUT, cancel) {
        Some(out) if out.status.success() => {
            let mut found = None;
            for line in String::from_utf8_lossy(&out.stdout).lines() {
                if let Some(rest) = line.strip_prefix("Pages:")
                    && let Ok(n) = rest.trim().parse::<u32>()
                {
                    found = Some(n);
                    break;
                }
            }
            match found {
                Some(n) if n >= 1 => n,
                _ => return Err("Could not read PDF page count".into()),
            }
        }
        Some(_) => {
            return Err("Invalid or encrypted PDF document".into());
        }
        None => {
            check_cancelled(cancel)?;
            // If `pdfinfo` itself is unavailable, allow page 1 rendering via pdftoppm.
            if Path::new("/usr/bin/pdfinfo").is_file() {
                return Err("Timed out reading PDF metadata".into());
            }
            1
        }
    };

    if let Ok(mut guard) = page_count_cache().lock() {
        guard.insert(cache_key, pages);
    }
    Ok(pages)
}

struct PrefetchJob {
    cache_dir: PathBuf,
    backing_pdf: PathBuf,
    page: u32,
    max_dim: i32,
}

fn schedule_next_page_prefetch(cache_dir: &Path, backing_pdf: &Path, page: u32, max_dim: i32) {
    struct PrefetchQueue {
        queue: Mutex<VecDeque<PrefetchJob>>,
        cvar: Condvar,
    }
    static PREFETCH: OnceLock<Arc<PrefetchQueue>> = OnceLock::new();

    let pq = PREFETCH.get_or_init(|| {
        let state = Arc::new(PrefetchQueue {
            queue: Mutex::new(VecDeque::with_capacity(4)),
            cvar: Condvar::new(),
        });
        let worker_state = state.clone();
        let _ = std::thread::Builder::new()
            .name("alis-doc-prefetch".into())
            .spawn(move || {
                loop {
                    let job = {
                        let mut q = match worker_state.queue.lock() {
                            Ok(g) => g,
                            Err(poisoned) => poisoned.into_inner(),
                        };
                        while q.is_empty() {
                            q = match worker_state.cvar.wait(q) {
                                Ok(g) => g,
                                Err(poisoned) => poisoned.into_inner(),
                            };
                        }
                        q.pop_back()
                    };
                    if let Some(job) = job {
                        let _ = render_pdf_page_in(&job.cache_dir, &job.backing_pdf, job.page, job.max_dim, None);
                    }
                }
            });
        state
    });

    if let Ok(mut q) = pq.queue.lock() {
        if q.iter().any(|j| {
            j.cache_dir == cache_dir
                && j.backing_pdf == backing_pdf
                && j.page == page
                && j.max_dim == max_dim
        }) {
            return;
        }
        while q.len() >= 4 {
            q.pop_front();
        }
        q.push_back(PrefetchJob {
            cache_dir: cache_dir.to_path_buf(),
            backing_pdf: backing_pdf.to_path_buf(),
            page,
            max_dim,
        });
        pq.cvar.notify_one();
    }
}

pub fn render_document_page_in(
    cache_dir: &Path,
    path: &Path,
    requested_page: u32,
    max_dim: i32,
    cancel: Option<&AtomicBool>,
    prefetch_next: bool,
) -> Result<DocPageResult, String> {
    check_cancelled(cancel)?;
    let kind = preview_kind_for_path(path)
        .ok_or_else(|| "Unsupported document preview format".to_string())?;
    let (backing_pdf, converted) = match kind {
        DocPreviewKind::Pdf => (path.to_path_buf(), false),
        DocPreviewKind::OfficeConvertible => (ensure_converted_pdf_in(cache_dir, path, cancel)?, true),
    };
    check_cancelled(cancel)?;

    let total_pages = pdf_page_count_cached(&backing_pdf, cancel)?.max(1);
    let page = requested_page.clamp(1, total_pages);
    let clamped_dim = max_dim.clamp(120, 2048);

    check_cancelled(cancel)?;
    let image_path = render_pdf_page_in(cache_dir, &backing_pdf, page, clamped_dim, cancel)
        .ok_or_else(|| {
            if cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
                "cancelled".to_string()
            } else {
                "Failed to rasterize document page".to_string()
            }
        })?;
    maybe_schedule_doc_cache_prune(cache_dir);
    if prefetch_next && page < total_pages && !cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
        schedule_next_page_prefetch(cache_dir, &backing_pdf, page + 1, clamped_dim);
    }

    Ok(DocPageResult {
        source_path: path.to_path_buf(),
        page,
        total_pages,
        image_path,
        converted,
    })
}

pub fn render_document_page(
    path: &Path,
    requested_page: u32,
    max_dim: i32,
    cancel: Option<&AtomicBool>,
) -> Result<DocPageResult, String> {
    if crate::model::is_remote_or_fuse_path(path) {
        return Err("Document preview disabled on remote mounts".into());
    }
    render_document_page_in(
        &doc_preview_cache_dir(),
        path,
        requested_page,
        max_dim,
        cancel,
        true,
    )
}

pub fn read_text_snippet(path: &Path, max_bytes: usize) -> Option<String> {
    if crate::model::is_remote_or_fuse_path(path) {
        return None;
    }
    let meta = fs::metadata(path).ok()?;
    if !meta.is_file() || meta.len() == 0 {
        return None;
    }
    let limit = max_bytes.clamp(64, 64 * 1024);
    let mut f = fs::File::open(path).ok()?;
    let mut buf = vec![0u8; limit];
    let n = f.read(&mut buf).ok()?;
    buf.truncate(n);
    if buf.is_empty() || buf.contains(&0) {
        return None;
    }
    // Avoid splitting a multi-byte UTF-8 sequence at the truncation boundary (O(1) bounded trim).
    if let Err(e) = std::str::from_utf8(&buf)
        && e.error_len().is_none()
        && buf.len() - e.valid_up_to() <= 3
    {
        buf.truncate(e.valid_up_to());
    }
    let text = String::from_utf8_lossy(&buf).into_owned();
    let normalized = text.replace('\r', "");
    if normalized.trim().is_empty() {
        None
    } else {
        Some(normalized)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn build_two_page_pdf() -> Vec<u8> {
        let mut pdf = Vec::<u8>::new();
        pdf.extend_from_slice(b"%PDF-1.4\n");
        let mut offsets = Vec::new();
        let objs: &[&[u8]] = &[
            b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
            b"2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n",
            b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
            b"4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
        ];
        for o in objs {
            offsets.push(pdf.len());
            pdf.extend_from_slice(o);
        }
        let xref_pos = pdf.len();
        pdf.extend_from_slice(format!("xref\n0 {}\n0000000000 65535 f \n", objs.len() + 1).as_bytes());
        for off in offsets {
            pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
        }
        pdf.extend_from_slice(
            format!(
                "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n",
                objs.len() + 1
            )
            .as_bytes(),
        );
        pdf
    }

    fn crc32_ieee(bytes: &[u8]) -> u32 {
        let mut crc = 0xFFFF_FFFFu32;
        for &b in bytes {
            crc ^= u32::from(b);
            for _ in 0..8 {
                let mask = (crc & 1).wrapping_neg();
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
            }
        }
        !crc
    }

    fn write_stored_zip(path: &Path, entries: &[(&str, &[u8])]) {
        let mut out = Vec::<u8>::new();
        let mut central = Vec::<u8>::new();
        for (name, data) in entries {
            let local_off = out.len() as u32;
            let name_bytes = name.as_bytes();
            let crc = crc32_ieee(data);
            let len = data.len() as u32;

            // Local file header
            out.extend_from_slice(&0x0403_4b50u32.to_le_bytes());
            out.extend_from_slice(&20u16.to_le_bytes());
            out.extend_from_slice(&0u16.to_le_bytes());
            out.extend_from_slice(&0u16.to_le_bytes()); // store (0)
            out.extend_from_slice(&0u16.to_le_bytes());
            out.extend_from_slice(&0u16.to_le_bytes());
            out.extend_from_slice(&crc.to_le_bytes());
            out.extend_from_slice(&len.to_le_bytes());
            out.extend_from_slice(&len.to_le_bytes());
            out.extend_from_slice(&(name_bytes.len() as u16).to_le_bytes());
            out.extend_from_slice(&0u16.to_le_bytes());
            out.extend_from_slice(name_bytes);
            out.extend_from_slice(data);

            // Central directory header
            central.extend_from_slice(&0x0201_4b50u32.to_le_bytes());
            central.extend_from_slice(&20u16.to_le_bytes());
            central.extend_from_slice(&20u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&crc.to_le_bytes());
            central.extend_from_slice(&len.to_le_bytes());
            central.extend_from_slice(&len.to_le_bytes());
            central.extend_from_slice(&(name_bytes.len() as u16).to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u16.to_le_bytes());
            central.extend_from_slice(&0u32.to_le_bytes());
            central.extend_from_slice(&local_off.to_le_bytes());
            central.extend_from_slice(name_bytes);
        }

        let cd_offset = out.len() as u32;
        let cd_size = central.len() as u32;
        let count = entries.len() as u16;
        out.extend_from_slice(&central);

        // End of central directory
        out.extend_from_slice(&0x0605_4b50u32.to_le_bytes());
        out.extend_from_slice(&0u16.to_le_bytes());
        out.extend_from_slice(&0u16.to_le_bytes());
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&cd_size.to_le_bytes());
        out.extend_from_slice(&cd_offset.to_le_bytes());
        out.extend_from_slice(&0u16.to_le_bytes());

        let mut f = fs::File::create(path).unwrap();
        f.write_all(&out).unwrap();
    }

    fn build_two_page_docx(path: &Path) {
        let content_types = br#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"#;
        let rels = br#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"#;
        let doc_xml = br#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>Alis Files DOCX Page One</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:r><w:t>Alis Files DOCX Page Two</w:t></w:r></w:p>
    <w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>
  </w:body>
</w:document>"#;
        write_stored_zip(
            path,
            &[
                ("[Content_Types].xml", content_types),
                ("_rels/.rels", rels),
                ("word/document.xml", doc_xml),
            ],
        );
    }

    #[test]
    fn preview_kind_classification() {
        assert_eq!(
            preview_kind_for_path(Path::new("/tmp/book.PDF")),
            Some(DocPreviewKind::Pdf)
        );
        for ext in [
            "docx", "doc", "docm", "dotx", "odt", "fodt", "rtf", "pptx", "ppt", "pptm", "ppsx",
            "odp", "fodp", "xlsx", "xls", "xlsm", "ods", "fods",
        ] {
            let p = format!("/tmp/sample.{ext}");
            assert_eq!(
                preview_kind_for_path(Path::new(&p)),
                Some(DocPreviewKind::OfficeConvertible),
                "expected OfficeConvertible for {p}"
            );
        }
        for ext in ["png", "mp4", "csv", "zip", "txt", "md"] {
            let p = format!("/tmp/sample.{ext}");
            assert_eq!(preview_kind_for_path(Path::new(&p)), None);
        }
        assert!(is_text_snippet_path(Path::new("/tmp/data.csv")));
        assert!(is_text_snippet_path(Path::new("/tmp/main.rs")));
        assert!(is_text_snippet_path(Path::new("/tmp/readme.md")));
        assert!(!is_text_snippet_path(Path::new("/tmp/report.docx")));
    }

    #[test]
    fn pdf_multipage_render_clamp_cache_and_invalidation() {
        if Command::new("pdftoppm").arg("-v").output().is_err() {
            return;
        }
        let base = std::env::temp_dir().join(format!("alis-doc-pdf-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let cache = base.join("cache");
        fs::create_dir_all(&cache).unwrap();

        let pdf_path = base.join("sample.pdf");
        fs::write(&pdf_path, build_two_page_pdf()).unwrap();

        let p1 = render_document_page_in(&cache, &pdf_path, 1, 320, None, false)
            .expect("page 1 render");
        assert!(!p1.converted);
        assert_eq!(p1.page, 1);
        assert_eq!(p1.total_pages, 2);
        assert!(is_non_empty_file(&p1.image_path));
        assert!(fs::read(&p1.image_path).unwrap().starts_with(b"\x89PNG\r\n\x1a\n"));

        let p2 = render_document_page_in(&cache, &pdf_path, 2, 320, None, false)
            .expect("page 2 render");
        assert_eq!(p2.page, 2);
        assert_ne!(p1.image_path, p2.image_path);

        let p99 = render_document_page_in(&cache, &pdf_path, 99, 320, None, false)
            .expect("clamped page 99 render");
        assert_eq!(p99.page, 2);
        assert_eq!(p99.image_path, p2.image_path);

        // Cache invalidation when file grows/mtime changes
        std::thread::sleep(Duration::from_millis(20));
        let mut updated = build_two_page_pdf();
        updated.extend_from_slice(b"% updated trailer comment\n");
        fs::write(&pdf_path, updated).unwrap();
        let p1_new = render_document_page_in(&cache, &pdf_path, 1, 320, None, false)
            .expect("re-rendered after edit");
        assert_ne!(p1.image_path, p1_new.image_path);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn office_rtf_and_docx_conversion_and_cache() {
        if Command::new("pdftoppm").arg("-v").output().is_err() || resolve_soffice_bin().is_none() {
            return;
        }
        let base = std::env::temp_dir().join(format!("alis-doc-office-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let cache = base.join("cache");
        fs::create_dir_all(&cache).unwrap();

        let rtf_path = base.join("two_pages.rtf");
        fs::write(&rtf_path, br"{\rtf1\ansi Page one\page Page two}").unwrap();
        let rtf_p1 = render_document_page_in(&cache, &rtf_path, 1, 320, None, false)
            .expect("RTF page 1");
        assert!(rtf_p1.converted);
        assert_eq!(rtf_p1.total_pages, 2);
        assert!(fs::read(&rtf_p1.image_path).unwrap().starts_with(b"\x89PNG\r\n\x1a\n"));

        let docx_path = base.join("two_pages.docx");
        build_two_page_docx(&docx_path);
        let docx_p1 = render_document_page_in(&cache, &docx_path, 1, 320, None, false)
            .expect("DOCX page 1");
        assert!(docx_p1.converted);
        assert_eq!(docx_p1.total_pages, 2);
        assert_eq!(docx_p1.page, 1);

        let docx_p2 = render_document_page_in(&cache, &docx_path, 2, 320, None, false)
            .expect("DOCX page 2");
        assert_eq!(docx_p2.page, 2);
        assert_ne!(docx_p1.image_path, docx_p2.image_path);
        assert!(fs::read(&docx_p2.image_path).unwrap().starts_with(b"\x89PNG\r\n\x1a\n"));

        // Verify no dot-temp dirs or hidden files remain in cache
        for ent in fs::read_dir(&cache).unwrap().flatten() {
            let name = ent.file_name().to_string_lossy().to_string();
            assert!(!name.starts_with('.'), "leftover temp entry in cache: {name}");
        }
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn corrupt_docs_and_cancellation() {
        let base = std::env::temp_dir().join(format!("alis-doc-err-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let cache = base.join("cache");
        fs::create_dir_all(&cache).unwrap();

        let bad_pdf = base.join("bad.pdf");
        fs::write(&bad_pdf, b"corrupt pdf bytes").unwrap();
        assert!(render_document_page_in(&cache, &bad_pdf, 1, 320, None, false).is_err());

        let bad_docx = base.join("bad.docx");
        fs::write(&bad_docx, b"not a zip").unwrap();
        let cancel_flag = AtomicBool::new(true);
        let cancelled = render_document_page_in(&cache, &bad_docx, 1, 320, Some(&cancel_flag), false);
        assert_eq!(cancelled.unwrap_err(), "cancelled");

        assert!(fs::read_dir(&cache).unwrap().next().is_none());
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn read_text_snippet_handles_non_utf8_in_linear_time() {
        let base = std::env::temp_dir().join(format!("alis-doc-utf8-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let latin1 = base.join("latin1.txt");
        let mut payload = vec![b'a'; 60 * 1024];
        payload[5] = 0xE9; // Invalid UTF-8 byte near start
        fs::write(&latin1, &payload).unwrap();

        let t0 = std::time::Instant::now();
        let snip = read_text_snippet(&latin1, 64 * 1024).expect("snippet from latin1");
        assert!(!snip.is_empty());
        assert!(t0.elapsed() < Duration::from_secs(1), "O(N^2) regression: {:?}", t0.elapsed());

        let _ = fs::remove_dir_all(&base);
    }
}
