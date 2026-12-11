use std::collections::{HashMap, HashSet, VecDeque};
use std::ffi::OsString;
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};

fn archive_worker_count() -> usize {
    std::thread::available_parallelism()
        .map(|n| (n.get() / 3).clamp(1, 4))
        .unwrap_or(2)
}

fn xz_opt_for_workers(existing: Option<&str>, workers: usize) -> String {
    let base = existing.unwrap_or("").trim();
    if base.is_empty() {
        format!("-T{workers}")
    } else if base
        .split_whitespace()
        .any(|tok| tok.starts_with("-T") || tok.starts_with("--threads"))
    {
        base.to_owned()
    } else {
        format!("{base} -T{workers}")
    }
}

fn apply_archive_thread_env(cmd: &mut Command) -> &mut Command {
    let workers = archive_worker_count();
    let existing_xz = std::env::var("XZ_OPT").ok();
    cmd.env("XZ_OPT", xz_opt_for_workers(existing_xz.as_deref(), workers))
        .env("ZSTD_NBTHREADS", workers.to_string())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArchiveFormat {
    Zip,
    TarGz,
    TarZst,
    TarXz,
    SevenZ,
}

impl ArchiveFormat {
    pub fn extension(self) -> &'static str {
        match self {
            Self::Zip => "zip",
            Self::TarGz => "tar.gz",
            Self::TarZst => "tar.zst",
            Self::TarXz => "tar.xz",
            Self::SevenZ => "7z",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Zip => "ZIP (.zip)",
            Self::TarGz => "Tar Gzip (.tar.gz)",
            Self::TarZst => "Tar Zstandard (.tar.zst)",
            Self::TarXz => "Tar XZ (.tar.xz)",
            Self::SevenZ => "7-Zip (.7z)",
        }
    }

    pub const ALL: [ArchiveFormat; 5] = [
        Self::Zip,
        Self::TarGz,
        Self::TarZst,
        Self::TarXz,
        Self::SevenZ,
    ];
}

pub fn is_supported_archive(path: &Path) -> bool {
    let lower = path
        .file_name()
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    [
        ".zip", ".tar", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.zst", ".tzst", ".tar.bz2",
        ".tbz2", ".7z", ".rar",
    ]
    .iter()
    .any(|ext| lower.ends_with(ext))
}

pub fn archive_stem(path: &Path) -> String {
    let name = path
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "extracted".into());
    let lower = name.to_lowercase();
    for suffix in [".tar.gz", ".tar.xz", ".tar.zst", ".tar.bz2"] {
        if lower.ends_with(suffix) && name.len() > suffix.len() {
            return name[..name.len() - suffix.len()].to_string();
        }
    }
    let (stem, _) = crate::fs_ops::split_name_ext(&name);
    if stem.is_empty() {
        "extracted".into()
    } else {
        stem
    }
}

fn common_ancestor_dir(paths: &[PathBuf]) -> Option<PathBuf> {
    let parents: Vec<PathBuf> = paths
        .iter()
        .filter_map(|p| p.parent().map(Path::to_path_buf))
        .collect();
    let first = parents.first()?.clone();
    let mut acc = Vec::new();
    for comp in first.components() {
        acc.push(comp);
        let candidate: PathBuf = acc.iter().collect();
        if !parents.iter().all(|p| p.starts_with(&candidate)) {
            acc.pop();
            break;
        }
    }
    if acc.is_empty() {
        Some(PathBuf::from("/"))
    } else {
        Some(acc.iter().collect())
    }
}

fn sevenz_password_arg(pw: &str) -> OsString {
    let mut arg = OsString::from("-p");
    arg.push(pw);
    arg
}

fn redact_password(text: &str, password: Option<&str>) -> String {
    match password {
        Some(pw) if !pw.is_empty() => text.replace(pw, "***"),
        _ => text.to_owned(),
    }
}

fn is_password_error_text(stderr: &str) -> bool {
    let low = stderr.to_ascii_lowercase();
    low.contains("wrong password")
        || low.contains("incorrect password")
        || low.contains("invalid password")
        || low.contains("missing password")
        || low.contains("need password")
        || low.contains("passphrase")
        || low.contains("can not open encrypted archive")
        || low.contains("data error in encrypted file")
        || low.contains("headers error")
        || low.contains("encrypted")
}

pub fn compress(
    sources: &[PathBuf],
    dest_dir: &Path,
    archive_base_name: &str,
    format: ArchiveFormat,
) -> Result<PathBuf, String> {
    compress_with_password(sources, dest_dir, archive_base_name, format, None)
}

pub fn compress_with_password(
    sources: &[PathBuf],
    dest_dir: &Path,
    archive_base_name: &str,
    format: ArchiveFormat,
    password: Option<&str>,
) -> Result<PathBuf, String> {
    let clean_password = password.filter(|p| !p.is_empty());
    if clean_password.is_some() && !matches!(format, ArchiveFormat::Zip | ArchiveFormat::SevenZ) {
        return Err("Password encryption is only supported for .zip and .7z archives".into());
    }
    if sources.is_empty() {
        return Err("No items selected to compress".into());
    }
    let clean = crate::fs_ops::validate_single_name(archive_base_name)?;
    let ext = format.extension();
    let filename = if clean.ends_with(&format!(".{ext}")) {
        clean.to_string()
    } else {
        format!("{clean}.{ext}")
    };
    let output_path = crate::fs_ops::unique_destination(&dest_dir.join(filename));
    let work_dir = common_ancestor_dir(sources).unwrap_or_else(|| dest_dir.to_path_buf());
    let rel_names: Vec<OsString> = sources
        .iter()
        .filter_map(|p| {
            p.strip_prefix(&work_dir)
                .ok()
                .map(|r| r.as_os_str().to_os_string())
                .filter(|s| !s.is_empty())
                .or_else(|| p.file_name().map(|n| n.to_os_string()))
        })
        .collect();
    if rel_names.is_empty() {
        return Err("No valid source names to compress".into());
    }
    let cli_rel_names_prefixed: Vec<OsString> = rel_names
        .iter()
        .map(|name| {
            let bytes = name.as_bytes();
            if bytes.starts_with(b"-") || bytes.starts_with(b"@") {
                let mut prefixed = OsString::from("./");
                prefixed.push(name);
                prefixed
            } else {
                name.clone()
            }
        })
        .collect();

    let mmt_arg = format!("-mmt={}", archive_worker_count());

    let status = match format {
        ArchiveFormat::Zip => {
            if let Some(pw) = clean_password {
                if command_exists("7z") {
                    Command::new("7z")
                        .stdin(Stdio::null())
                        .current_dir(&work_dir)
                        .args(["a", "-tzip", "-bso0", "-bsp0", &mmt_arg])
                        .arg(sevenz_password_arg(pw))
                        .arg("--")
                        .arg(&output_path)
                        .args(&cli_rel_names_prefixed)
                        .output()
                } else if command_exists("zip") {
                    Command::new("zip")
                        .stdin(Stdio::null())
                        .current_dir(&work_dir)
                        .args(["-rq", "-P", pw])
                        .arg(&output_path)
                        .arg("--")
                        .args(&cli_rel_names_prefixed)
                        .output()
                } else {
                    return Err("Neither '7z' nor 'zip' is installed for encrypted zip creation".into());
                }
            } else if command_exists("zip") {
                Command::new("zip")
                    .stdin(Stdio::null())
                    .current_dir(&work_dir)
                    .arg("-rq")
                    .arg(&output_path)
                    .arg("--")
                    .args(&cli_rel_names_prefixed)
                    .output()
            } else if command_exists("7z") {
                Command::new("7z")
                    .stdin(Stdio::null())
                    .current_dir(&work_dir)
                    .args(["a", "-tzip", "-bso0", "-bsp0", &mmt_arg, "--"])
                    .arg(&output_path)
                    .args(&cli_rel_names_prefixed)
                    .output()
            } else {
                return Err("Neither 'zip' nor '7z' is installed".into());
            }
        }
        ArchiveFormat::TarGz => Command::new("tar")
            .stdin(Stdio::null())
            .current_dir(&work_dir)
            .args(["--force-local", "-czf"])
            .arg(&output_path)
            .arg("--")
            .args(&rel_names)
            .output(),
        ArchiveFormat::TarZst => {
            let mut cmd = Command::new("tar");
            apply_archive_thread_env(&mut cmd)
                .stdin(Stdio::null())
                .current_dir(&work_dir)
                .args(["--force-local", "--zstd", "-cf"])
                .arg(&output_path)
                .arg("--")
                .args(&rel_names)
                .output()
        }
        ArchiveFormat::TarXz => {
            let mut cmd = Command::new("tar");
            apply_archive_thread_env(&mut cmd)
                .stdin(Stdio::null())
                .current_dir(&work_dir)
                .args(["--force-local", "-cJf"])
                .arg(&output_path)
                .arg("--")
                .args(&rel_names)
                .output()
        }
        ArchiveFormat::SevenZ => {
            if !command_exists("7z") {
                return Err("'7z' is not installed".into());
            }
            let mut cmd = Command::new("7z");
            cmd.stdin(Stdio::null())
                .current_dir(&work_dir)
                .args(["a", "-bso0", "-bsp0", &mmt_arg]);
            if let Some(pw) = clean_password {
                cmd.arg(sevenz_password_arg(pw)).arg("-mhe=on");
            }
            cmd.arg("--")
                .arg(&output_path)
                .args(&cli_rel_names_prefixed)
                .output()
        }
    }
    .map_err(|e| format!("Archive tool failed to start: {e}"))?;

    if !status.status.success() {
        let stderr = redact_password(&String::from_utf8_lossy(&status.stderr), clean_password)
            .trim()
            .to_string();
        return Err(if stderr.is_empty() {
            format!("Compression failed with exit status {}", status.status)
        } else {
            stderr
        });
    }
    Ok(output_path)
}

fn has_windows_drive_prefix(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':'
}

fn check_member_path_safe(member: &str) -> Result<(), String> {
    let trimmed = member.trim();
    if trimmed.is_empty() {
        return Ok(());
    }
    if trimmed.contains('\0') {
        return Err("Blocked NUL byte in archive entry".into());
    }
    if trimmed.starts_with('/') || trimmed.starts_with('\\') || has_windows_drive_prefix(trimmed) {
        return Err(format!("Blocked unsafe absolute archive path: {trimmed}"));
    }
    for seg in trimmed.split(['/', '\\']) {
        if seg == ".." {
            return Err(format!("Blocked path traversal entry in archive: {trimmed}"));
        }
    }
    for comp in Path::new(trimmed).components() {
        if matches!(comp, Component::ParentDir | Component::RootDir | Component::Prefix(_)) {
            return Err(format!("Blocked path traversal entry in archive: {trimmed}"));
        }
    }
    Ok(())
}

/// Validates that a symlink target resolves strictly inside the archive extraction root.
fn check_symlink_target_safe(entry_path: &str, target: &str) -> Result<(), String> {
    let target = target.trim();
    if target.is_empty() {
        return Ok(());
    }
    if target.contains('\0') {
        return Err("Blocked NUL byte in archive symlink target".into());
    }
    if target.starts_with('/') || target.starts_with('\\') || has_windows_drive_prefix(target) {
        return Err(format!(
            "Blocked unsafe absolute symlink target in archive: {entry_path} -> {target}"
        ));
    }
    // Depth of parent directory containing `entry_path`
    let mut parent_segs: Vec<&str> = entry_path
        .trim()
        .split(['/', '\\'])
        .filter(|s| !s.is_empty() && *s != ".")
        .collect();
    if !parent_segs.is_empty() {
        parent_segs.pop();
    }
    let mut depth: isize = parent_segs.len() as isize;
    for seg in target.split(['/', '\\']) {
        match seg {
            "" | "." => {}
            ".." => {
                depth -= 1;
                if depth < 0 {
                    return Err(format!(
                        "Blocked symlink escape outside extraction root: {entry_path} -> {target}"
                    ));
                }
            }
            _ => {
                depth += 1;
            }
        }
    }
    Ok(())
}

fn normalize_archive_segments(path: &str) -> Vec<&str> {
    path.trim()
        .split(['/', '\\'])
        .filter(|s| !s.is_empty() && *s != ".")
        .collect()
}

fn check_no_symlink_ancestor(entry_path: &str, symlink_paths: &HashSet<String>) -> Result<(), String> {
    if symlink_paths.is_empty() {
        return Ok(());
    }
    let segs = normalize_archive_segments(entry_path);
    if segs.len() < 2 {
        return Ok(());
    }
    let mut prefix = String::new();
    for seg in &segs[..segs.len() - 1] {
        if !prefix.is_empty() {
            prefix.push('/');
        }
        prefix.push_str(seg);
        if symlink_paths.contains(&prefix) {
            return Err(format!(
                "Blocked archive entry traversing through symlink '{prefix}': {entry_path}"
            ));
        }
    }
    Ok(())
}

fn check_symlink_chains_safe(symlinks: &HashMap<String, String>) -> Result<(), String> {
    const MAX_HOPS: usize = 40;
    for (link_path, target) in symlinks {
        let mut parent: Vec<String> = normalize_archive_segments(link_path)
            .into_iter()
            .map(str::to_owned)
            .collect();
        if !parent.is_empty() {
            parent.pop();
        }
        let mut queue: VecDeque<String> = target
            .trim()
            .split(['/', '\\'])
            .filter(|s| !s.is_empty() && *s != ".")
            .map(str::to_owned)
            .collect();
        let mut cur = parent;
        let mut hops = 0usize;
        while let Some(seg) = queue.pop_front() {
            match seg.as_str() {
                "" | "." => continue,
                ".." => {
                    if cur.pop().is_none() {
                        return Err(format!(
                            "Blocked multi-hop symlink escape outside extraction root: {link_path} -> {target}"
                        ));
                    }
                }
                _ => {
                    cur.push(seg);
                    let cur_key = cur.join("/");
                    if let Some(next_target) = symlinks.get(&cur_key) {
                        let next_trim = next_target.trim();
                        if next_trim.starts_with('/')
                            || next_trim.starts_with('\\')
                            || has_windows_drive_prefix(next_trim)
                            || next_trim.contains('\0')
                        {
                            return Err(format!(
                                "Blocked unsafe chained symlink target in archive: {cur_key} -> {next_target}"
                            ));
                        }
                        hops += 1;
                        if hops > MAX_HOPS {
                            return Err(format!(
                                "Blocked symlink loop or excessive symlink chain at '{link_path}'"
                            ));
                        }
                        cur.pop();
                        for tseg in next_trim
                            .split(['/', '\\'])
                            .filter(|s| !s.is_empty() && *s != ".")
                            .rev()
                        {
                            queue.push_front(tseg.to_owned());
                        }
                    }
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
fn validate_7z_slt_stdout(stdout: &str) -> Result<(), String> {
    validate_7z_slt_stdout_opts(stdout, false, false).map(|_| ())
}

/// Parse `7z l -slt` stdout safely.
/// Returns `Ok(true)` if any entry advertises symlink attributes (`Attributes = l...`)
/// so callers on `.zip` (where 7z omits `Symbolic Link =`) can fall back to `bsdtar -tvf`.
fn validate_7z_slt_stdout_opts(
    stdout: &str,
    reject_encrypted: bool,
    detect_attr_symlink: bool,
) -> Result<bool, String> {
    let mut in_entries = false;
    let mut cur_path: Option<String> = None;
    let mut cur_symlink: Option<String> = None;
    let mut cur_hardlink: Option<String> = None;
    let mut has_attr_symlink = false;
    let mut all_paths: Vec<String> = Vec::new();
    let mut symlink_paths: HashSet<String> = HashSet::new();
    let mut symlink_targets: HashMap<String, String> = HashMap::new();

    let flush_entry = |path: &mut Option<String>,
                       sym: &mut Option<String>,
                       hard: &mut Option<String>,
                       paths_acc: &mut Vec<String>,
                       sym_set: &mut HashSet<String>,
                       sym_map: &mut HashMap<String, String>|
     -> Result<(), String> {
        if let Some(p) = path.take() {
            check_member_path_safe(&p)?;
            if let Some(target) = sym.take() {
                check_symlink_target_safe(&p, &target)?;
                let norm = normalize_archive_segments(&p).join("/");
                if !norm.is_empty() {
                    sym_set.insert(norm.clone());
                    sym_map.insert(norm, target);
                }
            }
            if let Some(target) = hard.take() {
                check_member_path_safe(&target)?;
            }
            paths_acc.push(p);
        } else {
            *sym = None;
            *hard = None;
        }
        Ok(())
    };

    for line in stdout.lines() {
        if !in_entries {
            if line.trim() == "----------" {
                in_entries = true;
            }
            continue;
        }
        if line.trim().is_empty() {
            flush_entry(
                &mut cur_path,
                &mut cur_symlink,
                &mut cur_hardlink,
                &mut all_paths,
                &mut symlink_paths,
                &mut symlink_targets,
            )?;
            continue;
        }
        if let Some(p) = line.strip_prefix("Path = ") {
            // If a new Path starts without an intervening blank line, flush prior entry.
            if cur_path.is_some() {
                flush_entry(
                    &mut cur_path,
                    &mut cur_symlink,
                    &mut cur_hardlink,
                    &mut all_paths,
                    &mut symlink_paths,
                    &mut symlink_targets,
                )?;
            }
            cur_path = Some(p.to_string());
        } else if let Some(s) = line.strip_prefix("Symbolic Link = ") {
            if !s.trim().is_empty() {
                cur_symlink = Some(s.to_string());
            }
        } else if let Some(h) = line.strip_prefix("Hard Link = ") {
            if !h.trim().is_empty() {
                cur_hardlink = Some(h.to_string());
            }
        } else if reject_encrypted && line.trim() == "Encrypted = +" {
            return Err("PASSWORD_REQUIRED: Archive is password-protected".into());
        } else if detect_attr_symlink
            && let Some(attrs) = line.strip_prefix("Attributes = ")
            && attrs.trim_start().starts_with('l')
        {
            has_attr_symlink = true;
        }
    }
    flush_entry(
        &mut cur_path,
        &mut cur_symlink,
        &mut cur_hardlink,
        &mut all_paths,
        &mut symlink_paths,
        &mut symlink_targets,
    )?;
    if !in_entries {
        return Err("Could not verify 7z archive entries (missing entry header)".into());
    }
    for p in &all_paths {
        check_no_symlink_ancestor(p, &symlink_paths)?;
    }
    check_symlink_chains_safe(&symlink_targets)?;
    Ok(has_attr_symlink)
}

fn validate_verbose_tar_links(list_stdout: &str, verbose_stdout: &str) -> Result<(), String> {
    let entries: Vec<&str> = list_stdout
        .lines()
        .filter(|l| !l.trim().is_empty())
        .collect();
    let verbose_lines: Vec<&str> = verbose_stdout
        .lines()
        .map(str::trim_start)
        .filter(|l| !l.is_empty())
        .collect();
    if entries.len() != verbose_lines.len() {
        return Err("Could not verify archive entries (listing mismatch)".into());
    }
    let mut symlink_paths: HashSet<String> = HashSet::new();
    let mut symlink_targets: HashMap<String, String> = HashMap::new();
    for (entry_path, line) in entries.iter().zip(verbose_lines.iter()) {
        check_member_path_safe(entry_path)?;
        let first = line.as_bytes()[0];
        if first == b'l' {
            let marker = format!(" {entry_path} -> ");
            let Some((_, target)) = line.split_once(&marker) else {
                return Err(format!(
                    "Blocked unparseable symlink entry in archive: {entry_path}"
                ));
            };
            check_symlink_target_safe(entry_path, target)?;
            let norm = normalize_archive_segments(entry_path).join("/");
            if !norm.is_empty() {
                symlink_paths.insert(norm.clone());
                symlink_targets.insert(norm, target.to_string());
            }
        } else if first == b'h' {
            let marker = format!(" {entry_path} link to ");
            let Some((_, target)) = line.split_once(&marker) else {
                return Err(format!(
                    "Blocked unparseable hardlink entry in archive: {entry_path}"
                ));
            };
            check_member_path_safe(target)?;
        }
    }
    for entry_path in &entries {
        check_no_symlink_ancestor(entry_path, &symlink_paths)?;
    }
    check_symlink_chains_safe(&symlink_targets)?;
    Ok(())
}

fn parse_gnu_tar_verbose_rest(line: &str) -> Option<(u8, &str)> {
    let b = line.as_bytes();
    let first = *b.first()?;
    if !matches!(first, b'-' | b'd' | b'l' | b'h' | b'c' | b'b' | b'p' | b's') {
        return None;
    }
    // Look for ` YYYY-MM-DD HH:MM` (optionally followed by `:SS(.nnnn)?`) + single `' '`
    let mut i = 1usize;
    while i + 17 <= b.len() {
        if b[i] == b' '
            && b[i + 1..i + 5].iter().all(|c| c.is_ascii_digit())
            && b[i + 5] == b'-'
            && b[i + 6..i + 8].iter().all(|c| c.is_ascii_digit())
            && b[i + 8] == b'-'
            && b[i + 9..i + 11].iter().all(|c| c.is_ascii_digit())
            && b[i + 11] == b' '
            && b[i + 12..i + 14].iter().all(|c| c.is_ascii_digit())
            && b[i + 14] == b':'
            && b[i + 15..i + 17].iter().all(|c| c.is_ascii_digit())
        {
            let mut end = i + 17;
            if end + 3 <= b.len()
                && b[end] == b':'
                && b[end + 1..end + 3].iter().all(|c| c.is_ascii_digit())
            {
                end += 3;
                if end < b.len() && b[end] == b'.' {
                    end += 1;
                    while end < b.len() && b[end].is_ascii_digit() {
                        end += 1;
                    }
                }
            }
            if end < b.len() && b[end] == b' ' {
                return Some((first, &line[end + 1..]));
            }
        }
        i += 1;
    }
    None
}

fn parse_bsdtar_verbose_rest(line: &str) -> Option<(u8, &str)> {
    const MONTHS: [&[u8]; 12] = [
        b"Jan", b"Feb", b"Mar", b"Apr", b"May", b"Jun", b"Jul", b"Aug", b"Sep", b"Oct", b"Nov",
        b"Dec",
    ];
    let b = line.as_bytes();
    let first = *b.first()?;
    if !matches!(first, b'-' | b'd' | b'l' | b'h' | b'c' | b'b' | b'p' | b's') {
        return None;
    }
    let mut i = 1usize;
    while i + 14 <= b.len() {
        if b[i] == b' '
            && b[i - 1].is_ascii_digit()
            && MONTHS.contains(&&b[i + 1..i + 4])
            && b[i + 4] == b' '
        {
            let mut j = i + 5;
            while j < b.len() && b[j] == b' ' {
                j += 1;
            }
            let day_start = j;
            while j < b.len() && b[j].is_ascii_digit() {
                j += 1;
            }
            if j > day_start && (j - day_start) <= 2 && j < b.len() && b[j] == b' ' {
                while j < b.len() && b[j] == b' ' {
                    j += 1;
                }
                // Time `HH:MM` or Year `YYYY`
                let is_hhmm = j + 5 < b.len()
                    && b[j..j + 2].iter().all(|c| c.is_ascii_digit())
                    && b[j + 2] == b':'
                    && b[j + 3..j + 5].iter().all(|c| c.is_ascii_digit())
                    && b[j + 5] == b' ';
                let is_year = j + 4 < b.len()
                    && b[j..j + 4].iter().all(|c| c.is_ascii_digit())
                    && b[j + 4] == b' ';
                if is_hhmm {
                    return Some((first, &line[j + 6..]));
                }
                if is_year {
                    return Some((first, &line[j + 5..]));
                }
            }
        }
        i += 1;
    }
    None
}

/// Fast single-pass validation over `tar -tvf` / `bsdtar -tvf` output.
/// Returns `None` if a link contains multiple delimiters (` -> ` / ` link to `) or a line
/// format is unrecognized, allowing caller to fall back cleanly to paired `-tf` disambiguation.
fn validate_tar_tvf_single_pass(verbose_stdout: &str, is_bsdtar: bool) -> Option<Result<(), String>> {
    let mut all_paths: Vec<&str> = Vec::new();
    let mut symlink_paths: HashSet<String> = HashSet::new();
    let mut symlink_targets: HashMap<String, String> = HashMap::new();

    for raw_line in verbose_stdout.lines() {
        let line = raw_line.trim_start();
        if line.is_empty() {
            continue;
        }
        let (first, rest) = if is_bsdtar {
            parse_bsdtar_verbose_rest(line)
        } else {
            parse_gnu_tar_verbose_rest(line)
        }?;
        if first == b'l' {
            let count = rest.matches(" -> ").count();
            if count == 0 {
                return Some(Err(format!("Blocked unparseable symlink entry in archive: {rest}")));
            }
            if count > 1 {
                return None;
            }
            let (entry_path, target) = rest.split_once(" -> ")?;
            if let Err(err) = check_member_path_safe(entry_path) {
                return Some(Err(err));
            }
            if let Err(err) = check_symlink_target_safe(entry_path, target) {
                return Some(Err(err));
            }
            let norm = normalize_archive_segments(entry_path).join("/");
            if !norm.is_empty() {
                symlink_paths.insert(norm.clone());
                symlink_targets.insert(norm, target.to_string());
            }
            all_paths.push(entry_path);
        } else if first == b'h' {
            let count = rest.matches(" link to ").count();
            if count == 0 {
                return Some(Err(format!("Blocked unparseable hardlink entry in archive: {rest}")));
            }
            if count > 1 {
                return None;
            }
            let (entry_path, target) = rest.split_once(" link to ")?;
            if let Err(err) = check_member_path_safe(entry_path) {
                return Some(Err(err));
            }
            if let Err(err) = check_member_path_safe(target) {
                return Some(Err(err));
            }
            all_paths.push(entry_path);
        } else {
            if let Err(err) = check_member_path_safe(rest) {
                return Some(Err(err));
            }
            all_paths.push(rest);
        }
    }
    for entry_path in all_paths {
        if let Err(err) = check_no_symlink_ancestor(entry_path, &symlink_paths) {
            return Some(Err(err));
        }
    }
    Some(check_symlink_chains_safe(&symlink_targets))
}

fn run_listing_checked_with_pw(
    mut cmd: Command,
    tool_desc: &str,
    password: Option<&str>,
) -> Result<String, String> {
    let out = cmd
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("Could not inspect archive with {tool_desc}: {e}"))?;
    if !out.status.success() {
        let stderr_raw = String::from_utf8_lossy(&out.stderr);
        let stdout_raw = String::from_utf8_lossy(&out.stdout);
        let combined = format!("{stderr_raw}\n{stdout_raw}");
        if is_password_error_text(&combined) {
            return Err(if password.is_some() {
                "PASSWORD_REQUIRED: Incorrect archive password".into()
            } else {
                "PASSWORD_REQUIRED: Archive is password-protected".into()
            });
        }
        let clean = redact_password(stderr_raw.trim(), password);
        return Err(if clean.is_empty() {
            format!("Archive inspection failed ({tool_desc} exited with {})", out.status)
        } else {
            format!("Archive inspection failed ({tool_desc}): {clean}")
        });
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn run_listing_checked(cmd: Command, tool_desc: &str) -> Result<String, String> {
    run_listing_checked_with_pw(cmd, tool_desc, None)
}

fn validate_tar_or_bsdtar_verbose(archive_path: &Path) -> Result<(), String> {
    let mut verb_cmd = Command::new("bsdtar");
    verb_cmd.args(["-tvf"]).arg(archive_path);
    let verb_out = run_listing_checked(verb_cmd, "bsdtar")?;
    if let Some(res) = validate_tar_tvf_single_pass(&verb_out, true) {
        return res;
    }
    let mut list_cmd = Command::new("bsdtar");
    list_cmd.args(["-tf"]).arg(archive_path);
    let list_out = run_listing_checked(list_cmd, "bsdtar")?;
    validate_verbose_tar_links(&list_out, &verb_out)
}

fn validate_archive_entries(
    archive_path: &Path,
    lower: &str,
    password: Option<&str>,
) -> Result<(), String> {
    if lower.ends_with(".7z") || lower.ends_with(".rar") {
        if command_exists("7z") && (lower.ends_with(".7z") || !command_exists("bsdtar") || password.is_some()) {
            let pw_arg = password
                .map(sevenz_password_arg)
                .unwrap_or_else(|| OsString::from("-p"));
            let mut cmd = Command::new("7z");
            cmd.args(["l", "-slt"])
                .arg(pw_arg)
                .arg("--")
                .arg(archive_path);
            let stdout = run_listing_checked_with_pw(cmd, "7z", password)?;
            validate_7z_slt_stdout_opts(&stdout, password.is_none(), false)?;
            return Ok(());
        }
        if password.is_none() && command_exists("bsdtar") {
            return validate_tar_or_bsdtar_verbose(archive_path);
        }
        return Err("No supported tool ('7z' or 'bsdtar') available to inspect archive safely".into());
    }

    if lower.ends_with(".zip") {
        if command_exists("7z") {
            let pw_arg = password
                .map(sevenz_password_arg)
                .unwrap_or_else(|| OsString::from("-p"));
            let mut cmd = Command::new("7z");
            cmd.args(["l", "-slt"])
                .arg(pw_arg)
                .arg("--")
                .arg(archive_path);
            let stdout = run_listing_checked_with_pw(cmd, "7z", password)?;
            let has_symlink_attr = validate_7z_slt_stdout_opts(&stdout, password.is_none(), true)?;
            if !has_symlink_attr {
                return Ok(());
            }
            if command_exists("bsdtar") {
                return validate_tar_or_bsdtar_verbose(archive_path);
            }
            return Err("Blocked symlink entry in zip archive without bsdtar verification".into());
        }
        if password.is_none() && command_exists("bsdtar") {
            return validate_tar_or_bsdtar_verbose(archive_path);
        }
        if command_exists("unzip") {
            let mut list_cmd = Command::new("unzip");
            list_cmd.args(["-Z1", "--"]).arg(archive_path);
            let list_out = run_listing_checked_with_pw(list_cmd, "unzip", password)?;
            for line in list_out.lines() {
                check_member_path_safe(line)?;
            }
            // Reject any zip symlink entry if we can't verify its target via bsdtar/7z
            let mut mode_cmd = Command::new("unzip");
            mode_cmd.args(["-Z", "--"]).arg(archive_path);
            let mode_out = run_listing_checked_with_pw(mode_cmd, "unzip", password)?;
            for line in mode_out.lines() {
                if line.starts_with('l') {
                    return Err("Blocked symlink entry in zip archive without bsdtar verification".into());
                }
            }
            return Ok(());
        }
        return Err("No supported zip inspection tool (7z/bsdtar/unzip) available".into());
    }

    let is_zst = lower.ends_with(".tar.zst") || lower.ends_with(".tzst");
    let mut verb_cmd = Command::new("tar");
    verb_cmd.arg("--force-local");
    if is_zst {
        verb_cmd.arg("--zstd");
    }
    verb_cmd.arg("-tvf").arg(archive_path);
    let verb_out = run_listing_checked(verb_cmd, "tar")?;
    if let Some(res) = validate_tar_tvf_single_pass(&verb_out, false) {
        return res;
    }

    let mut list_cmd = Command::new("tar");
    list_cmd.arg("--force-local");
    if is_zst {
        list_cmd.arg("--zstd");
    }
    list_cmd.arg("-tf").arg(archive_path);
    let list_out = run_listing_checked(list_cmd, "tar")?;
    validate_verbose_tar_links(&list_out, &verb_out)
}

fn sevenz_output_arg(target_dir: &Path) -> OsString {
    let mut arg = OsString::from("-o");
    arg.push(target_dir.as_os_str());
    arg
}

/// Extract archive safely into a dedicated folder (or directly into parent without overwriting).
#[allow(dead_code)]
pub fn extract(archive_path: &Path, into_subfolder: bool) -> Result<PathBuf, String> {
    extract_with_password(archive_path, into_subfolder, None)
}

/// Extract archive safely with an optional password into a dedicated folder or parent.
pub fn extract_with_password(
    archive_path: &Path,
    into_subfolder: bool,
    password: Option<&str>,
) -> Result<PathBuf, String> {
    if !is_supported_archive(archive_path) {
        return Err("Unsupported archive format".into());
    }
    let password = password.filter(|s| !s.is_empty());
    let lower = archive_path
        .file_name()
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default();

    validate_archive_entries(archive_path, &lower, password)?;

    let parent = archive_path
        .parent()
        .ok_or_else(|| "Invalid archive path".to_string())?;
    let target_dir = if into_subfolder {
        let desired = parent.join(archive_stem(archive_path));
        let unique = crate::fs_ops::unique_destination_for(&desired, true);
        fs::create_dir_all(&unique).map_err(|e| format!("Could not create extract folder: {e}"))?;
        unique
    } else {
        parent.to_path_buf()
    };

    let cleanup_on_err = |created_dir: &Path| {
        if into_subfolder {
            let _ = fs::remove_dir_all(created_dir);
        }
    };

    let run_7z_extract = || {
        let ow = if into_subfolder { "-aou" } else { "-aos" };
        let mmt_arg = format!("-mmt={}", archive_worker_count());
        let pw_arg = password
            .map(sevenz_password_arg)
            .unwrap_or_else(|| OsString::from("-p"));
        Command::new("7z")
            .stdin(Stdio::null())
            .args(["x", "-y", ow, "-bso0", "-bsp0", &mmt_arg])
            .arg(pw_arg)
            .arg(sevenz_output_arg(&target_dir))
            .arg("--")
            .arg(archive_path)
            .output()
    };

    let output = if lower.ends_with(".zip") {
        if password.is_some() {
            if command_exists("7z") {
                run_7z_extract()
            } else if command_exists("unzip") {
                let flag = if into_subfolder { "-oq" } else { "-nq" };
                Command::new("unzip")
                    .stdin(Stdio::null())
                    .arg(flag)
                    .arg("-P")
                    .arg(password.unwrap_or_default())
                    .arg("--")
                    .arg(archive_path)
                    .arg("-d")
                    .arg(&target_dir)
                    .output()
            } else {
                cleanup_on_err(&target_dir);
                return Err("'7z' or 'unzip' is required to extract encrypted zip archives".into());
            }
        } else if command_exists("bsdtar") {
            let mut cmd = Command::new("bsdtar");
            cmd.stdin(Stdio::null());
            if !into_subfolder {
                cmd.arg("-k");
            }
            cmd.arg("-xf")
                .arg(archive_path)
                .arg("-C")
                .arg(&target_dir)
                .output()
        } else if command_exists("unzip") {
            let flag = if into_subfolder { "-oq" } else { "-nq" };
            Command::new("unzip")
                .stdin(Stdio::null())
                .args([flag, "--"])
                .arg(archive_path)
                .arg("-d")
                .arg(&target_dir)
                .output()
        } else if command_exists("7z") {
            run_7z_extract()
        } else {
            cleanup_on_err(&target_dir);
            return Err("No zip extraction tool (bsdtar/unzip/7z) available".into());
        }
    } else if lower.ends_with(".7z") || lower.ends_with(".rar") {
        if command_exists("7z") && (lower.ends_with(".7z") || !command_exists("bsdtar") || password.is_some()) {
            run_7z_extract()
        } else if password.is_none() && command_exists("bsdtar") {
            let mut cmd = Command::new("bsdtar");
            cmd.stdin(Stdio::null());
            if !into_subfolder {
                cmd.arg("-k");
            }
            cmd.arg("-xf")
                .arg(archive_path)
                .arg("-C")
                .arg(&target_dir)
                .output()
        } else {
            cleanup_on_err(&target_dir);
            return Err("'7z' or 'bsdtar' is required to extract this archive".into());
        }
    } else if lower.ends_with(".tar.zst") || lower.ends_with(".tzst") {
        let mut cmd = Command::new("tar");
        apply_archive_thread_env(&mut cmd)
            .stdin(Stdio::null())
            .args(["--force-local", "--zstd"]);
        if !into_subfolder {
            cmd.arg("--skip-old-files");
        }
        cmd.arg("-xf")
            .arg(archive_path)
            .arg("-C")
            .arg(&target_dir)
            .output()
    } else {
        let mut cmd = Command::new("tar");
        apply_archive_thread_env(&mut cmd)
            .stdin(Stdio::null())
            .arg("--force-local");
        if !into_subfolder {
            cmd.arg("--skip-old-files");
        }
        cmd.arg("-xf")
            .arg(archive_path)
            .arg("-C")
            .arg(&target_dir)
            .output()
    }
    .map_err(|e| {
        cleanup_on_err(&target_dir);
        format!("Extraction tool failed to start: {e}")
    })?;

    if !output.status.success() {
        cleanup_on_err(&target_dir);
        let stderr_raw = String::from_utf8_lossy(&output.stderr);
        let stdout_raw = String::from_utf8_lossy(&output.stdout);
        let combined = format!("{stderr_raw}\n{stdout_raw}");
        if is_password_error_text(&combined) {
            return Err(if password.is_some() {
                "PASSWORD_REQUIRED: Incorrect archive password".into()
            } else {
                "PASSWORD_REQUIRED: Archive is password-protected".into()
            });
        }
        let clean = redact_password(stderr_raw.trim(), password);
        return Err(if clean.is_empty() {
            format!("Extraction failed with exit status {}", output.status)
        } else {
            clean
        });
    }
    Ok(target_dir)
}

fn command_exists(bin: &str) -> bool {
    std::env::var_os("PATH")
        .map(|paths| {
            std::env::split_paths(&paths).any(|dir| {
                let p = dir.join(bin);
                p.is_file()
            })
        })
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compress_and_extract_tar_gz_and_zip() {
        let dir = std::env::temp_dir().join(format!("alis-files-arch-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let src = dir.join("hello.txt");
        fs::write(&src, "Alis Files archive test\n").unwrap();

        let tgz = compress(std::slice::from_ref(&src), &dir, "bundle", ArchiveFormat::TarGz).unwrap();
        assert!(tgz.is_file());
        assert!(is_supported_archive(&tgz));
        let out_dir = extract(&tgz, true).unwrap();
        assert_eq!(
            fs::read_to_string(out_dir.join("hello.txt")).unwrap(),
            "Alis Files archive test\n"
        );

        let zip = compress(&[src], &dir, "bundle_zip", ArchiveFormat::Zip).unwrap();
        assert!(zip.is_file());
        let out_zip = extract(&zip, true).unwrap();
        assert_eq!(
            fs::read_to_string(out_zip.join("hello.txt")).unwrap(),
            "Alis Files archive test\n"
        );

        // Edge case: leading-dash filename + colon in archive name (ISO timestamp)
        let dash_file = dir.join("-notes 2026.txt");
        fs::write(&dash_file, "dash ok\n").unwrap();
        let colon_tgz = compress(
            std::slice::from_ref(&dash_file),
            &dir,
            "backup-10:30",
            ArchiveFormat::TarGz,
        )
        .unwrap();
        let colon_out = extract(&colon_tgz, true).unwrap();
        assert_eq!(
            fs::read_to_string(colon_out.join("-notes 2026.txt")).unwrap(),
            "dash ok\n"
        );

        // Corrupt archive should clean up temp subfolder
        let bad = dir.join("corrupt.tar.gz");
        fs::write(&bad, b"not a valid archive").unwrap();
        assert!(extract(&bad, true).is_err());
        assert!(!dir.join("corrupt").exists());

        // Path traversal guard blocks Zip-Slip, Windows backslashes, absolute paths, and symlink/hardlink escapes
        assert!(check_member_path_safe("normal/file.txt").is_ok());
        assert!(check_member_path_safe("../etc/passwd").is_err());
        assert!(check_member_path_safe("/etc/shadow").is_err());
        assert!(check_member_path_safe(r"..\windows\evil.txt").is_err());
        assert!(check_member_path_safe(r"sub\..\..\evil.txt").is_err());
        assert!(check_member_path_safe(r"C:\evil.txt").is_err());
        assert!(check_member_path_safe(r"\abs\evil.txt").is_err());

        assert!(check_symlink_target_safe("sub/link", "../ok.txt").is_ok());
        assert!(check_symlink_target_safe("sub/link", "../../escape.txt").is_err());
        assert!(check_symlink_target_safe("link", "/etc/passwd").is_err());
        assert!(check_symlink_target_safe("sub/link", r"..\..\escape.txt").is_err());

        // 7z -slt parser skips header absolute archive path before `----------` and blocks symlink escapes
        let fake_7z_ok = "7-Zip\nPath = /abs/path/to/archive.7z\nType = 7z\n----------\nPath = folder/hello.txt\nSize = 5\n\nPath = folder/link\nSymbolic Link = ../ok.txt\n";
        assert!(validate_7z_slt_stdout(fake_7z_ok).is_ok());
        let fake_7z_bad_sym = "Path = /abs/archive.7z\n----------\nPath = link\nSymbolic Link = ../escape\n";
        assert!(validate_7z_slt_stdout(fake_7z_bad_sym).is_err());
        let fake_7z_bad_hard = "Path = /abs/archive.7z\n----------\nPath = h\nHard Link = /etc/passwd\n";
        assert!(validate_7z_slt_stdout(fake_7z_bad_hard).is_err());
        let fake_7z_no_sep = "Path = /abs/archive.7z\nType = 7z\n";
        assert!(validate_7z_slt_stdout(fake_7z_no_sep).is_err());

        // Real 7z compress & extract roundtrip (verifying absolute path in 7z header no longer breaks extraction)
        if command_exists("7z") {
            let f7 = dir.join("seven.txt");
            fs::write(&f7, "7zip works\n").unwrap();
            let sz = compress(std::slice::from_ref(&f7), &dir, "bundle7", ArchiveFormat::SevenZ).unwrap();
            assert!(sz.is_file());
            let out7 = extract(&sz, true).unwrap();
            assert_eq!(fs::read_to_string(out7.join("seven.txt")).unwrap(), "7zip works\n");
        }

        // Real tar containing an escaping symlink (including spoofing ` -> ` in filename) is blocked fail-closed
        let escape_dir = dir.join("escape_src");
        fs::create_dir_all(&escape_dir).unwrap();
        std::os::unix::fs::symlink("/etc/passwd", escape_dir.join("safe -> dummy")).unwrap();
        let evil_tar = dir.join("evil_sym.tar");
        let tar_ok = Command::new("tar")
            .current_dir(&escape_dir)
            .args(["--force-local", "-cf"])
            .arg(&evil_tar)
            .arg("safe -> dummy")
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if tar_ok {
            assert!(extract(&evil_tar, true).is_err());
        }

        // Valid symlink with spaces in path is accepted; chained symlink traversal is blocked fail-closed
        assert!(validate_verbose_tar_links(
            "sub/my link\n",
            "lrwxrwxrwx u/g 0 2026-11-28 23:50 sub/my link -> ../ok.txt\n"
        )
        .is_ok());
        assert!(validate_verbose_tar_links(
            "safe -> dummy\n",
            "lrwxrwxrwx u/g 0 2026-11-28 23:50 safe -> dummy -> /etc/passwd\n"
        )
        .is_err());
        assert!(validate_verbose_tar_links(
            "a/b/link\na/b/link/pwn.txt\n",
            "lrwxrwxrwx u/g 0 2026-11-28 23:50 a/b/link -> ../..\n-rw-r--r-- u/g 4 2026-11-28 23:50 a/b/link/pwn.txt\n"
        )
        .is_err());
        let fake_7z_chain = "Path = /abs/a.7z\n----------\nPath = a/b/link\nSymbolic Link = ../..\n\nPath = a/b/link/pwn.txt\nSize = 4\n";
        assert!(validate_7z_slt_stdout(fake_7z_chain).is_err());

        // Extract Here (into_subfolder = false) skips existing files cleanly without failing
        let here_dir = dir.join("extract_here");
        fs::create_dir_all(&here_dir).unwrap();
        fs::write(here_dir.join("keep.txt"), "ORIGINAL").unwrap();
        let src_new = dir.join("extract_here_src");
        fs::create_dir_all(&src_new).unwrap();
        fs::write(src_new.join("keep.txt"), "OVERWRITE").unwrap();
        fs::write(src_new.join("fresh.txt"), "NEW").unwrap();
        let here_tgz = compress(
            &[src_new.join("keep.txt"), src_new.join("fresh.txt")],
            &here_dir,
            "here_bundle",
            ArchiveFormat::TarGz,
        )
        .unwrap();
        let here_out = extract(&here_tgz, false).unwrap();
        assert_eq!(here_out, here_dir);
        assert_eq!(fs::read_to_string(here_dir.join("keep.txt")).unwrap(), "ORIGINAL");
        assert_eq!(fs::read_to_string(here_dir.join("fresh.txt")).unwrap(), "NEW");

        // Multi-directory compress uses common ancestor cleanly
        fs::create_dir_all(dir.join("a")).unwrap();
        fs::create_dir_all(dir.join("b")).unwrap();
        let f_a = dir.join("a/one.txt");
        let f_b = dir.join("b/two.txt");
        fs::write(&f_a, "1").unwrap();
        fs::write(&f_b, "2").unwrap();
        let multi = compress(&[f_a, f_b], &dir, "multi", ArchiveFormat::TarGz).unwrap();
        let multi_out = extract(&multi, true).unwrap();
        assert!(multi_out.join("a/one.txt").is_file());
        assert!(multi_out.join("b/two.txt").is_file());

        // Leading `@` and `-` filenames compress and extract cleanly even across zip & 7z
        let at_dir = dir.join("special_names");
        fs::create_dir_all(&at_dir).unwrap();
        let f_at = at_dir.join("@listfile.txt");
        let f_dash = at_dir.join("-flag.txt");
        fs::write(&f_at, "at-content").unwrap();
        fs::write(&f_dash, "dash-content").unwrap();
        let special_zip = compress(
            &[f_at.clone(), f_dash.clone()],
            &dir,
            "special_zip",
            ArchiveFormat::Zip,
        )
        .unwrap();
        let special_zip_out = extract(&special_zip, true).unwrap();
        assert_eq!(fs::read_to_string(special_zip_out.join("@listfile.txt")).unwrap(), "at-content");
        assert_eq!(fs::read_to_string(special_zip_out.join("-flag.txt")).unwrap(), "dash-content");
        if command_exists("7z") {
            let special_7z =
                compress(&[f_at, f_dash], &dir, "special_7z", ArchiveFormat::SevenZ).unwrap();
            let special_7z_out = extract(&special_7z, true).unwrap();
            assert_eq!(fs::read_to_string(special_7z_out.join("@listfile.txt")).unwrap(), "at-content");
            assert_eq!(fs::read_to_string(special_7z_out.join("-flag.txt")).unwrap(), "dash-content");
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn blocks_multi_hop_symlink_chains_and_loops() {
        let chain_7z = "Path = /abs/chain.7z\n----------\n\
            Path = a/b/hop\nSymbolic Link = ../..\n\n\
            Path = c/trap\nSymbolic Link = ../a/b/hop/../..\n";
        assert!(validate_7z_slt_stdout(chain_7z).is_err());

        let loop_7z = "Path = /abs/loop.7z\n----------\n\
            Path = l1\nSymbolic Link = l2\n\n\
            Path = l2\nSymbolic Link = l1\n";
        assert!(validate_7z_slt_stdout(loop_7z).is_err());

        let gnu_chain = "\
            lrwxrwxrwx u/g 0 2026-11-29 10:15 a/b/hop -> ../..\n\
            lrwxrwxrwx u/g 0 2026-11-29 10:15 c/trap -> ../a/b/hop/../..\n";
        assert!(matches!(
            validate_tar_tvf_single_pass(gnu_chain, false),
            Some(Err(_))
        ));

        let bsd_ok = "\
            drwxr-xr-x  0 u g   0 Nov 29 10:15 folder/\n\
            -rw-r--r--  0 u g   4 Nov 29 10:15 folder/file name.txt\n";
        assert!(matches!(
            validate_tar_tvf_single_pass(bsd_ok, true),
            Some(Ok(()))
        ));
    }

    #[test]
    fn encrypted_zip_and_7z_roundtrip_and_password_errors() {
        let dir = std::env::temp_dir().join(format!("alis-files-enc-arch-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let src = dir.join("secret.txt");
        fs::write(&src, "top secret payload\n").unwrap();

        if command_exists("zip") || command_exists("7z") {
            let enc_zip = compress_with_password(
                std::slice::from_ref(&src),
                &dir,
                "enc_zip",
                ArchiveFormat::Zip,
                Some("AlisSecret!123"),
            )
            .unwrap();
            let err_missing = extract_with_password(&enc_zip, true, None).unwrap_err();
            assert!(
                err_missing.starts_with("PASSWORD_REQUIRED:"),
                "unexpected missing-password error for zip: {err_missing}"
            );
            let err_wrong = extract_with_password(&enc_zip, true, Some("WrongPass!")).unwrap_err();
            assert!(
                err_wrong.starts_with("PASSWORD_REQUIRED:"),
                "unexpected wrong-password error for zip: {err_wrong}"
            );
            assert!(
                !err_wrong.contains("WrongPass!"),
                "password leaked in zip error: {err_wrong}"
            );
            let ok_zip = extract_with_password(&enc_zip, true, Some("AlisSecret!123")).unwrap();
            assert_eq!(
                fs::read_to_string(ok_zip.join("secret.txt")).unwrap(),
                "top secret payload\n"
            );
        }

        if command_exists("7z") {
            let enc_7z = compress_with_password(
                std::slice::from_ref(&src),
                &dir,
                "enc_7z",
                ArchiveFormat::SevenZ,
                Some("SevenZ!Pass99"),
            )
            .unwrap();
            let err_missing = extract_with_password(&enc_7z, true, None).unwrap_err();
            assert!(
                err_missing.starts_with("PASSWORD_REQUIRED:"),
                "unexpected missing-password error for 7z: {err_missing}"
            );
            let err_wrong = extract_with_password(&enc_7z, true, Some("BadPass")).unwrap_err();
            assert!(
                err_wrong.starts_with("PASSWORD_REQUIRED:"),
                "unexpected wrong-password error for 7z: {err_wrong}"
            );
            assert!(
                !err_wrong.contains("BadPass"),
                "password leaked in 7z error: {err_wrong}"
            );
            let ok_7z = extract_with_password(&enc_7z, true, Some("SevenZ!Pass99")).unwrap();
            assert_eq!(
                fs::read_to_string(ok_7z.join("secret.txt")).unwrap(),
                "top secret payload\n"
            );
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn archive_worker_count_caps_cpu_threads() {
        let workers = archive_worker_count();
        assert!((1..=4).contains(&workers), "expected 1..=4 archive workers, got {workers}");
        assert_eq!(xz_opt_for_workers(None, 3), "-T3");
        assert_eq!(xz_opt_for_workers(Some("-6"), 3), "-6 -T3");
        assert_eq!(xz_opt_for_workers(Some("-6 -T2"), 3), "-6 -T2");

        // Verify .tar.xz and .tar.zst compress & extract roundtrip cleanly with bounded thread env.
        let dir = std::env::temp_dir().join(format!("alis-files-xz-zst-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let src = dir.join("payload.txt");
        fs::write(&src, "bounded archive compression\n").unwrap();
        if command_exists("xz") {
            let txz = compress(std::slice::from_ref(&src), &dir, "bundle_xz", ArchiveFormat::TarXz).unwrap();
            let out_xz = extract(&txz, true).unwrap();
            assert_eq!(fs::read_to_string(out_xz.join("payload.txt")).unwrap(), "bounded archive compression\n");
        }
        if command_exists("zstd") {
            let tzst = compress(std::slice::from_ref(&src), &dir, "bundle_zst", ArchiveFormat::TarZst).unwrap();
            let out_zst = extract(&tzst, true).unwrap();
            assert_eq!(fs::read_to_string(out_zst.join("payload.txt")).unwrap(), "bounded archive compression\n");
        }
        let _ = fs::remove_dir_all(&dir);
    }
}
