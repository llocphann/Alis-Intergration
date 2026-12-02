use chrono::Local;
use serde_json::{Map, Value, json};
use std::collections::{HashSet, VecDeque};
use std::ffi::{OsStr, OsString};
use std::fs;
use std::io::{Read, Write};
use std::os::unix::fs::{FileTypeExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock, mpsc};
use std::time::{Duration, Instant};

static TEMP_SEQ: AtomicU64 = AtomicU64::new(1);
static CLIPBOARD_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

fn clipboard_guard() -> std::sync::MutexGuard<'static, ()> {
    CLIPBOARD_LOCK
        .get_or_init(|| Mutex::new(()))
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

fn resolve_alis_bin() -> PathBuf {
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let cand = dir.join("alis");
            if cand.is_file() {
                return cand;
            }
        }
    }
    let home = crate::config::home_dir();
    for cand in [
        home.join(".local/bin/alis"),
        PathBuf::from("/usr/local/bin/alis"),
        PathBuf::from("/usr/bin/alis"),
    ] {
        if cand.is_file() {
            return cand;
        }
    }
    PathBuf::from("alis")
}

fn resolve_native_dispatch() -> Option<PathBuf> {
    let cfg = crate::config::config_dir().join("quickshell/alis/scripts/native-dispatch");
    if cfg.is_file() {
        return Some(cfg);
    }
    let home_cfg = crate::config::home_dir().join(".config/quickshell/alis/scripts/native-dispatch");
    if home_cfg.is_file() {
        return Some(home_cfg);
    }
    None
}

/// Matches Alis `Directories.statePath` (`StandardPaths.StateLocation` = `$XDG_STATE_HOME/quickshell`).
fn quickshell_state_dir() -> PathBuf {
    if let Ok(xdg) = std::env::var("XDG_STATE_HOME")
        && !xdg.trim().is_empty()
    {
        return PathBuf::from(xdg).join("quickshell");
    }
    crate::config::home_dir().join(".local/state/quickshell")
}

/// Spawns `cmd` with piped stdout/stderr drained on background reader threads so payloads
/// exceeding the OS pipe buffer (64 KB — e.g. PNG clipboard images or long OCR output)
/// never deadlock while enforcing `timeout`.
fn run_output_with_timeout(cmd: &mut Command, timeout: Duration) -> Result<Output, String> {
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed starting command: {e}"))?;
    let mut stdout_pipe = child
        .stdout
        .take()
        .ok_or_else(|| "Failed capturing command stdout".to_string())?;
    let mut stderr_pipe = child
        .stderr
        .take()
        .ok_or_else(|| "Failed capturing command stderr".to_string())?;

    let (tx_out, rx_out) = mpsc::channel();
    std::thread::spawn(move || {
        let mut buf = Vec::new();
        let _ = stdout_pipe.read_to_end(&mut buf);
        let _ = tx_out.send(buf);
    });
    let (tx_err, rx_err) = mpsc::channel();
    std::thread::spawn(move || {
        let mut buf = Vec::new();
        let _ = stderr_pipe.read_to_end(&mut buf);
        let _ = tx_err.send(buf);
    });

    let deadline = Instant::now() + timeout;
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break st,
            Ok(None) => {
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("Command timed out".into());
                }
                std::thread::sleep(Duration::from_millis(15));
            }
            Err(e) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(format!("Command wait failed: {e}"));
            }
        }
    };

    let stdout = rx_out
        .recv_timeout(Duration::from_millis(500))
        .unwrap_or_default();
    let stderr = rx_err
        .recv_timeout(Duration::from_millis(500))
        .unwrap_or_default();
    Ok(Output {
        status,
        stdout,
        stderr,
    })
}

fn command_exists(bin: &str) -> bool {
    std::env::var_os("PATH")
        .map(|paths| std::env::split_paths(&paths).any(|d| d.join(bin).is_file()))
        .unwrap_or(false)
}

/// Quickshell's `ipc call` CLI parser interprets raw arguments starting with `[` as an
/// argument list rather than a string. Prefixing a leading space matches `alis local-music`
/// and ensures JSON arrays arrive intact as a single `string` argument (trimmed by receiver).
pub(crate) fn encode_ipc_json_arg(paths: &[String]) -> Result<String, String> {
    let payload = serde_json::to_string(paths)
        .map_err(|e| format!("Failed encoding paths: {e}"))?;
    Ok(format!(" {payload}"))
}

fn check_ipc_output(out: &std::process::Output, fallback_err: &str) -> Result<(), String> {
    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
    let ipc_failed = !out.status.success()
        || stdout.starts_with("Too many arguments")
        || stdout.starts_with("Not enough arguments")
        || stdout.starts_with("Target ")
        || stdout.starts_with("No such ")
        || stdout.starts_with("error:");
    if ipc_failed {
        let msg = if !stderr.is_empty() {
            stderr
        } else if !stdout.is_empty() {
            stdout
        } else {
            fallback_err.to_string()
        };
        Err(msg)
    } else {
        Ok(())
    }
}

/// 1. Set as Alis Wallpaper — uses safe Alis IPC `wallpaperSelector apply <path>`
///    which routes through `Wallpapers.select(path)` (no direct race with `switchwall.sh`).
pub fn set_as_alis_wallpaper(path: &Path) -> Result<String, String> {
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let alis = resolve_alis_bin();
    let out = Command::new(&alis)
        .args(["ipc", "wallpaperSelector", "apply"])
        .arg(&abs)
        .output()
        .map_err(|e| format!("Failed invoking Alis wallpaper IPC: {e}"))?;
    check_ipc_output(&out, "Could not apply wallpaper via Alis shell IPC")?;
    Ok(format!(
        "Applied wallpaper: {}",
        abs.file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default()
    ))
}

/// Collect audio files from a selection that may include individual tracks AND/OR folders
/// containing audio tracks (bounded depth=3, max=500 tracks, sorted naturally).
pub fn collect_audio_tracks(paths: &[PathBuf]) -> Vec<PathBuf> {
    let mut tracks = Vec::new();
    let mut seen: HashSet<PathBuf> = HashSet::new();
    for raw in paths {
        let p = raw.canonicalize().unwrap_or_else(|_| raw.clone());
        let Ok(meta) = fs::metadata(&p) else {
            continue;
        };
        if meta.is_file() {
            if crate::model::classify_path(&p, false, 0o644) == crate::model::FileKind::Audio
                && seen.insert(p.clone())
            {
                tracks.push(p);
            }
        } else if meta.is_dir() {
            let mut folder_tracks = Vec::new();
            let mut queue: VecDeque<(PathBuf, u8)> = VecDeque::from([(p, 0)]);
            while let Some((cur, depth)) = queue.pop_front() {
                if tracks.len() + folder_tracks.len() >= 500 {
                    break;
                }
                let Ok(rd) = fs::read_dir(&cur) else {
                    continue;
                };
                let mut entries: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
                entries.sort_by(|a, b| {
                    let an = a.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
                    let bn = b.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
                    crate::model::natural_cmp(&an, &bn)
                });
                for child in entries {
                    if tracks.len() + folder_tracks.len() >= 500 {
                        break;
                    }
                    let Ok(cm) = fs::symlink_metadata(&child) else {
                        continue;
                    };
                    if cm.file_type().is_symlink() {
                        continue;
                    }
                    if cm.is_dir() {
                        if depth < 3 {
                            queue.push_back((child, depth + 1));
                        }
                    } else if cm.is_file()
                        && crate::model::classify_path(&child, false, 0o644)
                            == crate::model::FileKind::Audio
                        && seen.insert(child.clone())
                    {
                        folder_tracks.push(child);
                    }
                }
            }
            tracks.extend(folder_tracks);
        }
    }
    tracks
}

/// 2. Play in Alis Local Music — delegates to `alis local-music -- <files...>`,
///    supporting both direct audio files and folders containing audio tracks.
pub fn play_in_alis_local_music(paths: &[PathBuf]) -> Result<String, String> {
    let tracks = collect_audio_tracks(paths);
    if tracks.is_empty() {
        return Err("No audio tracks found in selection".into());
    }
    let alis = resolve_alis_bin();
    let out = Command::new(&alis)
        .args(["local-music", "--"])
        .args(&tracks)
        .output()
        .map_err(|e| format!("Failed invoking Alis Local Music: {e}"))?;
    check_ipc_output(&out, "Could not play audio in Alis Local Music")?;
    Ok(format!("Playing {} track(s) in Alis Local Music", tracks.len()))
}

/// 3. Open Terminal Here — opens a fresh window of Alis's configured default terminal in `dir`.
pub fn open_terminal_here(dir: &Path) -> Result<String, String> {
    let target = if dir.is_dir() {
        dir.to_path_buf()
    } else {
        dir.parent()
            .map(Path::to_path_buf)
            .unwrap_or_else(crate::config::home_dir)
    };
    let alis = resolve_alis_bin();
    let args: [&OsStr; 3] = [
        OsStr::new("terminal"),
        OsStr::new("--cwd"),
        target.as_os_str(),
    ];
    let mut cmd = scoped_detached_command(alis.as_os_str(), &args, "Alis Terminal");
    cmd.current_dir(&target);
    spawn_detached_reaped(cmd)
        .map_err(|e| format!("Failed launching Alis terminal: {e}"))?;
    Ok(format!("Opened terminal in {}", target.display()))
}

/// 4a. Open / Send to Nexus — calls Alis IPC `nexus openPath <abs_path>`.
pub fn send_to_nexus(path: &Path) -> Result<String, String> {
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let alis = resolve_alis_bin();
    let out = Command::new(&alis)
        .args(["ipc", "nexus", "openPath"])
        .arg(&abs)
        .output()
        .map_err(|e| format!("Failed invoking Nexus IPC: {e}"))?;
    check_ipc_output(&out, "Could not send file to Nexus (is Nexus enabled?)")?;
    Ok(format!(
        "Sent to Nexus: {}",
        abs.file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default()
    ))
}

/// 4b. Send to Alis Companion — calls Alis IPC `alisCompanion sendFiles " [<json_array>]"`.
pub fn send_to_alis_companion(paths: &[PathBuf]) -> Result<String, String> {
    if paths.is_empty() {
        return Err("No files selected".into());
    }
    let abs_list: Vec<String> = paths
        .iter()
        .map(|p| {
            p.canonicalize()
                .unwrap_or_else(|_| p.clone())
                .to_string_lossy()
                .to_string()
        })
        .collect();
    let payload = encode_ipc_json_arg(&abs_list)?;
    let alis = resolve_alis_bin();
    let out = Command::new(&alis)
        .args(["ipc", "alisCompanion", "sendFiles", &payload])
        .output()
        .map_err(|e| format!("Failed invoking Alis Companion IPC: {e}"))?;
    check_ipc_output(&out, "Could not send files to Alis Companion")?;
    Ok(format!("Sent {} file(s) to Alis Companion", abs_list.len()))
}

/// 4c. Ask Alis Companion — opens Companion focused on the selected paths (`alisCompanion askWithFiles`).
pub fn ask_alis_companion(paths: &[PathBuf], prompt: &str) -> Result<String, String> {
    if paths.is_empty() {
        return Err("No files selected".into());
    }
    let abs_list: Vec<String> = paths
        .iter()
        .map(|p| {
            p.canonicalize()
                .unwrap_or_else(|_| p.clone())
                .to_string_lossy()
                .to_string()
        })
        .collect();
    let payload = encode_ipc_json_arg(&abs_list)?;
    let clean_prompt = prompt.trim();
    let alis = resolve_alis_bin();
    let out = Command::new(&alis)
        .args(["ipc", "alisCompanion", "askWithFiles", &payload, clean_prompt])
        .output()
        .map_err(|e| format!("Failed invoking Alis Companion IPC: {e}"))?;
    check_ipc_output(&out, "Could not ask Alis Companion")?;
    Ok(format!("Opened Alis Companion for {} file(s)", abs_list.len()))
}

/// Route a FileManager1 request to the Alis Overlay when `overlay_mode` is enabled.
pub fn open_in_alis_overlay(path: &Path, reveal: bool, startup_id: &str) -> Result<(), String> {
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let alis = resolve_alis_bin();
    let mut cmd = Command::new(&alis);
    cmd.args([
        "ipc",
        "alis-files",
        if reveal { "revealPath" } else { "openPath" },
    ])
    .arg(&abs);
    if !startup_id.trim().is_empty() {
        cmd.env("DESKTOP_STARTUP_ID", startup_id.trim());
    }
    let out = cmd
        .output()
        .map_err(|e| format!("Failed invoking Alis Files overlay IPC: {e}"))?;
    check_ipc_output(&out, "Could not forward path to Alis Files Overlay")
}

// ── Wayland System Clipboard Bridge (alis-native clipboard / wl-clipboard) ──

fn run_clipboard_copy(mime: Option<&str>, data: &[u8]) -> Result<(), String> {
    let mut cmd = if let Some(nd) = resolve_native_dispatch() {
        let mut c = Command::new(nd);
        c.args(["clipboard", "copy"]);
        c
    } else if command_exists("wl-copy") {
        Command::new("wl-copy")
    } else {
        return Err("No Wayland clipboard utility (alis-native or wl-copy) available".into());
    };
    if let Some(m) = mime {
        cmd.args(["-t", m]);
    }
    // Never leave stdout/stderr piped: background Wayland clipboard forks inherit stdio
    // and would otherwise hang wait_with_output() indefinitely.
    let mut child = cmd
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("Failed starting clipboard copy: {e}"))?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(data);
    }
    let status = child
        .wait()
        .map_err(|e| format!("Clipboard copy failed: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err("Clipboard copy failed".into())
    }
}

pub fn clipboard_clear() -> Result<(), String> {
    let _guard = clipboard_guard();
    let mut cmd = if let Some(nd) = resolve_native_dispatch() {
        let mut c = Command::new(nd);
        c.args(["clipboard", "copy", "--clear"]);
        c
    } else if command_exists("wl-copy") {
        let mut c = Command::new("wl-copy");
        c.arg("--clear");
        c
    } else {
        return Err("No Wayland clipboard utility (alis-native or wl-copy) available".into());
    };
    let status = cmd
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|e| format!("Failed clearing clipboard: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err("Failed clearing clipboard".into())
    }
}

fn run_clipboard_paste(args: &[&str]) -> Option<Vec<u8>> {
    let mut cmd = if let Some(nd) = resolve_native_dispatch() {
        let mut c = Command::new(nd);
        c.args(["clipboard", "paste"]);
        c
    } else if command_exists("wl-paste") {
        Command::new("wl-paste")
    } else {
        return None;
    };
    cmd.args(args);
    let out = run_output_with_timeout(&mut cmd, Duration::from_secs(5)).ok()?;
    if out.status.success() {
        Some(out.stdout)
    } else {
        None
    }
}

pub fn clipboard_set_text(text: &str) -> Result<(), String> {
    let _guard = clipboard_guard();
    run_clipboard_copy(Some("text/plain;charset=utf-8"), text.as_bytes())
}

pub fn clipboard_set_files(paths: &[PathBuf], is_cut: bool) -> Result<(), String> {
    if paths.is_empty() {
        return clipboard_clear();
    }
    let _guard = clipboard_guard();
    if is_cut {
        let uri_lines = paths
            .iter()
            .map(|p| crate::dbus::path_to_file_uri(p))
            .collect::<Vec<_>>()
            .join("\n");
        let gnome_payload = format!("cut\n{uri_lines}");
        run_clipboard_copy(Some("x-special/gnome-copied-files"), gnome_payload.as_bytes())
    } else {
        // RFC 2483 text/uri-list uses CRLF so browsers, Electron apps, GTK4, Qt, and
        // file managers all recognize copied files on Wayland.
        let mut uri_payload = paths
            .iter()
            .map(|p| crate::dbus::path_to_file_uri(p))
            .collect::<Vec<_>>()
            .join("\r\n");
        uri_payload.push_str("\r\n");
        run_clipboard_copy(Some("text/uri-list"), uri_payload.as_bytes())
    }
}

/// Reads file paths and cut/copy op from the Wayland system clipboard (`x-special/gnome-copied-files`
/// or `text/uri-list`).
pub fn clipboard_read_files() -> Option<(Vec<PathBuf>, bool)> {
    let _guard = clipboard_guard();
    let types_raw = run_clipboard_paste(&["--list-types"])?;
    let types_str = String::from_utf8_lossy(&types_raw);
    let offered: HashSet<&str> = types_str.lines().map(str::trim).collect();

    if offered.contains("x-special/gnome-copied-files")
        && let Some(raw) = run_clipboard_paste(&["-t", "x-special/gnome-copied-files"])
    {
        let text = String::from_utf8_lossy(&raw);
        let mut lines = text.lines();
        let header = lines.next().unwrap_or("").trim();
        let is_cut = header.eq_ignore_ascii_case("cut");
        let rest: Vec<&str> = lines.collect();
        let paths = crate::dbus::parse_uri_list(&rest.join("\n"));
        if !paths.is_empty() {
            return Some((paths, is_cut));
        }
    }
    if offered.contains("text/uri-list")
        && let Some(raw) = run_clipboard_paste(&["-t", "text/uri-list"])
    {
        let text = String::from_utf8_lossy(&raw);
        let paths = crate::dbus::parse_uri_list(&text);
        if !paths.is_empty() {
            return Some((paths, false));
        }
    }
    None
}

/// Saves Wayland clipboard image (PNG/JPEG/WebP) or plain text into a unique timestamped file in `dest_dir`.
pub fn paste_clipboard_as_file(dest_dir: &Path) -> Result<(PathBuf, String), String> {
    if !dest_dir.is_dir() {
        return Err("Destination folder does not exist".into());
    }
    let _guard = clipboard_guard();
    let types_raw = run_clipboard_paste(&["--list-types"])
        .ok_or_else(|| "Clipboard is empty or unreadable".to_string())?;
    let types_str = String::from_utf8_lossy(&types_raw);
    let offered: Vec<&str> = types_str
        .lines()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect();
    let stamp = Local::now().format("%Y%m%d-%H%M%S").to_string();

    for (mime, ext) in [
        ("image/png", "png"),
        ("image/webp", "webp"),
        ("image/jpeg", "jpg"),
    ] {
        if offered.contains(&mime)
            && let Some(bytes) = run_clipboard_paste(&["-t", mime])
            && !bytes.is_empty()
        {
            let target = crate::fs_ops::unique_destination_for(
                &dest_dir.join(format!("clipboard-{stamp}.{ext}")),
                false,
            );
            fs::write(&target, &bytes)
                .map_err(|e| format!("Failed saving clipboard image: {e}"))?;
            let fname = target
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            return Ok((target, format!("Saved clipboard image as {fname}")));
        }
    }

    for mime in ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING"] {
        if offered.contains(&mime)
            && let Some(bytes) = run_clipboard_paste(&["-t", mime])
            && !bytes.is_empty()
        {
            let target = crate::fs_ops::unique_destination_for(
                &dest_dir.join(format!("clipboard-{stamp}.txt")),
                false,
            );
            fs::write(&target, &bytes)
                .map_err(|e| format!("Failed saving clipboard text: {e}"))?;
            let fname = target
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            return Ok((target, format!("Saved clipboard text as {fname}")));
        }
    }

    Err("Clipboard does not contain an image or text to save".into())
}

/// 5. Pin selected file(s)/folder(s) to Alis Desktop (`desktop-items.json` schema v1, watched live by `DesktopItems.qml`).
pub fn pin_to_desktop(paths: &[PathBuf]) -> Result<String, String> {
    pin_to_desktop_in(paths, &quickshell_state_dir().join("user/desktop-items.json"))
}

pub fn pin_to_desktop_in(paths: &[PathBuf], state_file: &Path) -> Result<String, String> {
    if paths.is_empty() {
        return Err("No items selected to pin".into());
    }
    if let Some(parent) = state_file.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("Cannot prepare Desktop state dir: {e}"))?;
    }
    let mut doc: Value = fs::read_to_string(state_file)
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .filter(|v| v.get("version").and_then(|n| n.as_u64()) == Some(1) && v.get("items").is_some_and(Value::is_object))
        .unwrap_or_else(|| json!({ "version": 1, "items": {} }));

    let items = doc
        .get_mut("items")
        .and_then(Value::as_object_mut)
        .ok_or_else(|| "Desktop items state is invalid".to_string())?;

    let mut existing_targets: HashSet<String> = HashSet::new();
    let mut occupied: Vec<(i64, i64)> = Vec::new();
    for val in items.values() {
        if let Some(t) = val.get("target").and_then(Value::as_str) {
            if let Some(p) = crate::dbus::uri_to_path(t) {
                existing_targets.insert(p.to_string_lossy().to_string());
            } else {
                let clean = t.strip_prefix("file://").unwrap_or(t);
                existing_targets.insert(clean.to_string());
            }
        }
        let x = val.get("x").and_then(Value::as_i64).unwrap_or(0);
        let y = val.get("y").and_then(Value::as_i64).unwrap_or(0);
        occupied.push((x, y));
    }

    let find_free_slot = |occ: &[(i64, i64)]| -> (i64, i64) {
        for col in 0..16i64 {
            for row in 0..9i64 {
                let cx = 24 + col * 100;
                let cy = 24 + row * 104;
                let hits = occ.iter().any(|(ox, oy)| {
                    cx < ox + 92 && cx + 92 > *ox && cy < oy + 94 && cy + 94 > *oy
                });
                if !hits {
                    return (cx, cy);
                }
            }
        }
        (24, 24)
    };

    let mut added = 0usize;
    let now_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    for (idx, p) in paths.iter().enumerate() {
        let abs = p.canonicalize().unwrap_or_else(|_| p.clone());
        let target_str = abs.to_string_lossy().to_string();
        if existing_targets.contains(&target_str) {
            continue;
        }
        let is_dir = fs::metadata(&abs).map(|m| m.is_dir()).unwrap_or(false);
        let label = abs
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| target_str.clone());
        let (x, y) = find_free_slot(&occupied);
        occupied.push((x, y));
        existing_targets.insert(target_str.clone());

        let mut id = format!("af-{now_ms:x}-{idx}");
        let mut salt = 0u32;
        while items.contains_key(&id) {
            salt += 1;
            id = format!("af-{now_ms:x}-{idx}-{salt}");
        }
        let mut rec = Map::new();
        rec.insert("kind".into(), json!(if is_dir { "folder" } else { "file" }));
        // URI-encode reserved characters (#, ?, %, space) consistently with DesktopItemDelegate.
        rec.insert("target".into(), json!(crate::dbus::path_to_file_uri(&abs)));
        rec.insert("label".into(), json!(label));
        rec.insert("customLabel".into(), json!(false));
        rec.insert("icon".into(), json!(""));
        rec.insert("output".into(), json!(""));
        rec.insert("x".into(), json!(x));
        rec.insert("y".into(), json!(y));
        rec.insert("locked".into(), json!(false));
        rec.insert("layer".into(), json!(0));
        rec.insert("trusted".into(), json!(true));
        items.insert(id, Value::Object(rec));
        added += 1;
    }

    if added == 0 {
        return Ok("Already pinned to Desktop".into());
    }
    let bytes = serde_json::to_vec_pretty(&doc)
        .map_err(|e| format!("Failed serializing desktop items: {e}"))?;
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let tmp = state_file.with_extension(format!("json.tmp.{}.{seq}", std::process::id()));
    fs::write(&tmp, &bytes).map_err(|e| format!("Failed writing desktop items: {e}"))?;
    fs::rename(&tmp, state_file).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        format!("Failed committing desktop items: {e}")
    })?;
    Ok(format!("Pinned {added} item(s) to Desktop"))
}

fn collect_alis_theme_hex_palette() -> Vec<String> {
    let mut colors = Vec::new();
    let mut seen = HashSet::new();
    let colors_path = quickshell_state_dir().join("user/generated/colors.json");
    if let Ok(raw) = fs::read_to_string(&colors_path)
        && let Ok(Value::Object(map)) = serde_json::from_str::<Value>(&raw)
    {
        for key in [
            "background",
            "surface",
            "surface_container_low",
            "surface_container",
            "surface_container_high",
            "surface_container_highest",
            "primary",
            "primary_container",
            "secondary",
            "secondary_container",
            "tertiary",
            "tertiary_container",
            "on_surface",
            "on_surface_variant",
            "outline",
            "error",
        ] {
            if let Some(hex) = map.get(key).and_then(Value::as_str) {
                let clean = hex.trim();
                if clean.starts_with('#') && clean.len() == 7 && seen.insert(clean.to_lowercase()) {
                    colors.push(clean.to_string());
                }
            }
        }
    }
    if colors.is_empty() {
        for hex in [
            "#111518", "#1a2126", "#253037", "#82c2cf", "#73a7b3", "#81be99", "#dbe6ea",
        ] {
            colors.push(hex.to_string());
        }
    }
    colors
}

/// 6. Recolor an image to the active Alis Material theme palette using Alis's built-in Gowall backend.
pub fn recolor_to_alis_theme(path: &Path) -> Result<(PathBuf, String), String> {
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    if !abs.is_file() {
        return Err("Select an image file to recolor".into());
    }
    let ext_raw = abs
        .extension()
        .map(|e| e.to_string_lossy().to_lowercase())
        .unwrap_or_else(|| "png".into());
    let fmt = match ext_raw.as_str() {
        "jpg" | "jpeg" => "jpg",
        "webp" => "webp",
        _ => "png",
    };
    let stem = abs
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "image".into());
    let parent = abs.parent().unwrap_or_else(|| Path::new("/tmp"));
    let output_path = crate::fs_ops::unique_destination_for(
        &parent.join(format!("{stem}-alis-themed.{fmt}")),
        false,
    );

    let gowall_dir = quickshell_state_dir().join("user/generated/gowall");
    let _ = fs::create_dir_all(&gowall_dir);
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let theme_file = gowall_dir.join(format!("alis-files-theme-{}-{seq}.json", std::process::id()));
    let palette = collect_alis_theme_hex_palette();
    let theme_json = json!({
        "name": "alis-current",
        "colors": palette,
    });
    fs::write(
        &theme_file,
        serde_json::to_vec_pretty(&theme_json).unwrap_or_default(),
    )
    .map_err(|e| format!("Failed writing Alis theme palette: {e}"))?;

    let mut cmd = if let Some(nd) = resolve_native_dispatch() {
        let mut c = Command::new(nd);
        c.arg("gowall");
        c
    } else if command_exists("gowall") {
        Command::new("gowall")
    } else {
        let _ = fs::remove_file(&theme_file);
        return Err("Alis Gowall backend is unavailable".into());
    };
    let out = cmd
        .stdin(Stdio::null())
        .arg("convert")
        .arg(&abs)
        .arg("--theme")
        .arg(&theme_file)
        .arg("--output")
        .arg(&output_path)
        .args(["--format", fmt])
        .output();
    let _ = fs::remove_file(&theme_file);

    let out = out.map_err(|e| format!("Failed running Gowall recolor: {e}"))?;
    if !out.status.success() || !output_path.is_file() {
        let _ = fs::remove_file(&output_path);
        let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(if stderr.is_empty() {
            "Gowall recolor failed".into()
        } else {
            stderr
        });
    }
    let name = output_path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_default();
    Ok((output_path, format!("Recolored to Alis theme: {name}")))
}

/// 7. Extract text from an image via Tesseract OCR and copy it to the Wayland clipboard.
pub fn ocr_image(path: &Path) -> Result<(String, String), String> {
    if !command_exists("tesseract") {
        return Err("'tesseract' is not installed for OCR".into());
    }
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    if !abs.is_file() {
        return Err("Select an image file for OCR".into());
    }
    let langs = Command::new("tesseract")
        .stdin(Stdio::null())
        .arg("--list-langs")
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| {
            let raw = String::from_utf8_lossy(&o.stdout);
            let mut owned: Vec<String> = raw
                .lines()
                .skip(1)
                .map(str::trim)
                .filter(|l| {
                    !l.is_empty()
                        && *l != "osd"
                        && *l != "equ"
                        && *l != "snum"
                        && !l.ends_with("_vert")
                        && l.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
                })
                .map(str::to_string)
                .collect();
            owned.sort_by_key(|l| match l.as_str() {
                "eng" => 0,
                "vie" => 1,
                _ => 2,
            });
            owned.dedup();
            owned.truncate(4);
            owned.join("+")
        })
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "eng".into());

    let ocr_threads = std::thread::available_parallelism()
        .map(|n| (n.get() / 4).clamp(1, 2))
        .unwrap_or(1);
    let mut cmd = Command::new("tesseract");
    cmd.env("OMP_THREAD_LIMIT", ocr_threads.to_string())
        .arg(&abs)
        .args(["stdout", "-l", &langs]);
    let out = run_output_with_timeout(&mut cmd, Duration::from_secs(25))
        .map_err(|e| if e.contains("timed out") { "OCR timed out".into() } else { format!("OCR failed: {e}") })?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(if stderr.is_empty() {
            "Tesseract OCR failed".into()
        } else {
            stderr
        });
    }
    let extracted = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if extracted.is_empty() {
        return Ok((String::new(), "OCR completed — no text detected".into()));
    }
    let _ = clipboard_set_text(&extracted);
    let chars = extracted.chars().count();
    Ok((
        extracted,
        format!("OCR copied {chars} character(s) to clipboard"),
    ))
}

/// 8. Quick-Annotate an image in Alis's native Annotation Editor (or satty/swappy fallback).
pub fn quick_annotate_image(path: &Path) -> Result<String, String> {
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    if !abs.is_file() {
        return Err("Select an image file to annotate".into());
    }
    // Prefer Alis's built-in AnnotationEditor via IPC when available
    let alis = resolve_alis_bin();
    if let Ok(out) = Command::new(&alis)
        .args(["ipc", "region", "annotate"])
        .arg(&abs)
        .output()
        && check_ipc_output(&out, "").is_ok()
    {
        return Ok("Opened in Alis Annotation Editor".into());
    }
    for tool in ["satty", "swappy"] {
        if command_exists(tool) {
            let cmd = scoped_detached_command(
                OsStr::new(tool),
                &[OsStr::new("-f"), abs.as_os_str()],
                &format!("Annotate in {tool}"),
            );
            spawn_detached_reaped(cmd)
                .map_err(|e| format!("Failed launching {tool}: {e}"))?;
            return Ok(format!("Opened in {tool}"));
        }
    }
    Err("Alis Annotation Editor IPC is unavailable (and neither satty nor swappy is installed)".into())
}

const SHELL_ONLY_ENV_VARS: &[&str] = &[
    "MALLOC_CONF",
    "MALLOC_ARENA_MAX",
    "MALLOC_MMAP_THRESHOLD_",
    "DRIRC_CONFIGDIR",
    "QT_SCALE_FACTOR",
    "QT_SCALE_FACTOR_ROUNDING_POLICY",
    "QSG_ATLAS_WIDTH",
    "QSG_ATLAS_HEIGHT",
    "QML_USE_GLYPHCACHE_WORKAROUND",
    "QT_ENABLE_GLYPH_CACHE_WORKAROUND",
    "LC_ALL",
    "LC_CTYPE",
    "QT_LOGGING_RULES",
    "QS_DISABLE_CRASH_HANDLER",
    "ALIS_DISABLE_HOT_RELOAD",
    "QT_QPA_PLATFORMTHEME",
    "QT_STYLE_OVERRIDE",
    "ELECTRON_OZONE_PLATFORM_HINT",
    "ALIS_SHELL_GPU_POLICY_VARS",
];

fn in_alis_service_cgroup() -> bool {
    fs::read_to_string("/proc/self/cgroup")
        .map(|s| s.contains("alis.service"))
        .unwrap_or(false)
}

fn systemd_user_bus_ready() -> bool {
    if let Ok(rt) = std::env::var("XDG_RUNTIME_DIR")
        && !rt.trim().is_empty()
    {
        let sock = PathBuf::from(rt.trim()).join("systemd/private");
        if let Ok(meta) = fs::metadata(&sock) {
            return meta.file_type().is_socket();
        }
    }
    false
}

fn resolve_systemd_run() -> Option<PathBuf> {
    let usr = Path::new("/usr/bin/systemd-run");
    if usr.is_file() {
        return Some(usr.to_path_buf());
    }
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let cand = dir.join("systemd-run");
            if cand.is_file() {
                return Some(cand);
            }
        }
    }
    None
}

fn sanitize_detached_command_env(cmd: &mut Command) {
    if let Ok(gpu_vars) = std::env::var("ALIS_SHELL_GPU_POLICY_VARS") {
        for var in gpu_vars.split_whitespace() {
            if !var.is_empty() {
                cmd.env_remove(var);
            }
        }
    }
    for key in SHELL_ONLY_ENV_VARS {
        cmd.env_remove(key);
    }
    if std::env::var_os("_ALIS_ORIG_MALLOC_CONF_SET").as_deref() == Some(OsStr::new("1"))
        && let Ok(val) = std::env::var("_ALIS_ORIG_MALLOC_CONF")
        && !val.is_empty()
    {
        cmd.env("MALLOC_CONF", val);
    }
    if std::env::var_os("_ALIS_ORIG_DRIRC_CONFIGDIR_SET").as_deref() == Some(OsStr::new("1"))
        && let Ok(val) = std::env::var("_ALIS_ORIG_DRIRC_CONFIGDIR")
        && !val.is_empty()
    {
        cmd.env("DRIRC_CONFIGDIR", val);
    }
    for transient in [
        "_ALIS_ORIG_MALLOC_CONF",
        "_ALIS_ORIG_MALLOC_CONF_SET",
        "_ALIS_ORIG_DRIRC_CONFIGDIR",
        "_ALIS_ORIG_DRIRC_CONFIGDIR_SET",
    ] {
        cmd.env_remove(transient);
    }
    if let Ok(child_ld) = std::env::var("ALIS_CHILD_LD_PRELOAD") {
        cmd.env_remove("ALIS_CHILD_LD_PRELOAD");
        if child_ld.trim().is_empty() {
            cmd.env_remove("LD_PRELOAD");
        } else {
            cmd.env("LD_PRELOAD", child_ld.trim());
        }
    } else if let Ok(ld) = std::env::var("LD_PRELOAD") {
        let kept: Vec<&str> = ld
            .split([':', ' '])
            .filter(|entry| {
                !entry.is_empty()
                    && !Path::new(entry)
                        .file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(|n| n.contains("libjemalloc"))
            })
            .collect();
        if kept.is_empty() {
            cmd.env_remove("LD_PRELOAD");
        } else {
            cmd.env("LD_PRELOAD", kept.join(":"));
        }
    }
}

pub(crate) fn scoped_detached_command(
    program: &OsStr,
    args: &[&OsStr],
    description: &str,
) -> Command {
    let disabled = std::env::var_os("ALIS_DISABLE_SYSTEMD_SCOPE").as_deref() == Some(OsStr::new("1"));
    let forced = std::env::var_os("ALIS_FORCE_SYSTEMD_SCOPE").as_deref() == Some(OsStr::new("1"));
    let use_scope = !disabled
        && (forced || in_alis_service_cgroup())
        && systemd_user_bus_ready();

    let mut cmd = if use_scope && let Some(systemd_run) = resolve_systemd_run() {
        let mut c = Command::new(systemd_run);
        c.args(["--user", "--scope", "--quiet", "--collect", "--same-dir"]);
        let trimmed = description.trim();
        if !trimmed.is_empty() {
            c.arg(format!("--description={trimmed}"));
        }
        c.arg("--");
        c.arg(program);
        c.args(args);
        c
    } else {
        let mut c = Command::new(program);
        c.args(args);
        c
    };
    sanitize_detached_command_env(&mut cmd);
    cmd
}

/// Spawn a detached child with null stdio and reap it on a lightweight background thread
/// so long-lived daemons (e.g. `alis-files --overlay-daemon`) never accumulate zombies.
pub(crate) fn spawn_detached_reaped(mut cmd: Command) -> std::io::Result<()> {
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    let mut child = cmd.spawn()?;
    let _ = std::thread::Builder::new()
        .name("alis-reap".into())
        .spawn(move || {
            let _ = child.wait();
        });
    Ok(())
}

/// Execute a binary, AppImage, or script directly in its parent directory.
pub fn execute_file(path: &Path) -> Result<String, String> {
    let meta = fs::metadata(path)
        .map_err(|e| format!("Cannot inspect '{}': {e}", path.display()))?;
    if meta.is_dir() {
        return Err(format!("'{}' is a folder, not an executable file", path.display()));
    }
    if (meta.permissions().mode() & 0o111) == 0 {
        return Err(format!("'{}' is not marked executable", path.display()));
    }
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let cwd = abs
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(crate::config::home_dir);
    let name = abs
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| abs.to_string_lossy().to_string());
    let mut cmd = scoped_detached_command(abs.as_os_str(), &[], &format!("Execute {name}"));
    cmd.current_dir(&cwd);
    spawn_detached_reaped(cmd)
        .map_err(|e| format!("Failed executing '{name}': {e}"))?;
    Ok(format!("Executed {name}"))
}

/// Execute a CLI binary or script inside the user's configured Alis terminal emulator.
pub fn execute_in_terminal(path: &Path) -> Result<String, String> {
    let meta = fs::metadata(path)
        .map_err(|e| format!("Cannot inspect '{}': {e}", path.display()))?;
    if meta.is_dir() {
        return Err(format!("'{}' is a folder, not an executable file", path.display()));
    }
    if (meta.permissions().mode() & 0o111) == 0 {
        return Err(format!("'{}' is not marked executable", path.display()));
    }
    let abs = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let cwd = abs
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(crate::config::home_dir);
    let name = abs
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| abs.to_string_lossy().to_string());
    let alis = resolve_alis_bin();
    let args: [&OsStr; 7] = [
        OsStr::new("terminal"),
        OsStr::new("--cwd"),
        cwd.as_os_str(),
        OsStr::new("-e"),
        OsStr::new("/bin/sh"),
        OsStr::new("-c"),
        OsStr::new("\"$1\"; status=$?; printf '\\n[Exited with status %s — press Enter to close] ' \"$status\"; read -r _"),
    ];
    let mut full_args: Vec<OsString> = args.iter().map(|s| (*s).to_os_string()).collect();
    full_args.push(OsString::from("_"));
    full_args.push(abs.into_os_string());
    let arg_refs: Vec<&OsStr> = full_args.iter().map(OsString::as_os_str).collect();
    let cmd = scoped_detached_command(alis.as_os_str(), &arg_refs, &format!("Execute {name} in Terminal"));
    spawn_detached_reaped(cmd)
        .map_err(|e| format!("Failed launching terminal for '{name}': {e}"))?;
    Ok(format!("Executing {name} in terminal"))
}

/// Open a file with the system's default application via `gio open` / `xdg-open`.
pub fn open_with_default_app(path: &Path) -> Result<(), String> {
    if spawn_detached_reaped(scoped_detached_command(
        OsStr::new("gio"),
        &[OsStr::new("open"), path.as_os_str()],
        "Open With Default App",
    ))
    .is_ok()
    {
        return Ok(());
    }
    spawn_detached_reaped(scoped_detached_command(
        OsStr::new("xdg-open"),
        &[path.as_os_str()],
        "Open With Default App",
    ))
    .map_err(|e| format!("Could not open file: {e}"))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ipc_json_arg_prefixes_space_for_quickshell() {
        let encoded = encode_ipc_json_arg(&["/tmp/a #1.md".into(), "/tmp/b.pdf".into()]).unwrap();
        assert!(encoded.starts_with(" ["), "got: {encoded:?}");
        let parsed: Vec<String> = serde_json::from_str(encoded.trim()).unwrap();
        assert_eq!(parsed, vec!["/tmp/a #1.md", "/tmp/b.pdf"]);
    }

    #[test]
    fn execute_file_rejects_non_exec_and_runs_executable_script() {
        let base = std::env::temp_dir().join(format!("alis-exec-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let plain = base.join("plain.txt");
        fs::write(&plain, "hello").unwrap();
        fs::set_permissions(&plain, fs::Permissions::from_mode(0o644)).unwrap();
        assert!(execute_file(&plain).is_err());

        let marker = base.join("ran.flag");
        let script = base.join("run.sh");
        fs::write(&script, format!("#!/bin/sh\ntouch '{}'\n", marker.display())).unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let msg = execute_file(&script).unwrap();
        assert!(msg.contains("run.sh"));
        for _ in 0..40 {
            if marker.is_file() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(25));
        }
        assert!(marker.is_file(), "executable script did not create marker");

        // Audio folder collection collects nested tracks naturally
        let album = base.join("album");
        fs::create_dir_all(album.join("disc1")).unwrap();
        fs::write(album.join("disc1/track10.flac"), b"a").unwrap();
        fs::write(album.join("disc1/track2.mp3"), b"b").unwrap();
        fs::write(album.join("disc1/cover.jpg"), b"c").unwrap();
        let tracks = collect_audio_tracks(std::slice::from_ref(&album));
        assert_eq!(tracks.len(), 2);
        assert!(tracks[0].ends_with("track2.mp3"));
        assert!(tracks[1].ends_with("track10.flac"));

        // Pin to Desktop writes valid v1 DesktopItems JSON with `file://` target and deduplicates
        assert!(quickshell_state_dir().ends_with("quickshell"));
        let desktop_json = base.join("desktop-items.json");
        let msg1 = pin_to_desktop_in(std::slice::from_ref(&plain), &desktop_json).unwrap();
        assert!(msg1.contains("Pinned 1"));
        let msg2 = pin_to_desktop_in(std::slice::from_ref(&plain), &desktop_json).unwrap();
        assert!(msg2.contains("Already pinned"));
        let parsed: Value = serde_json::from_str(&fs::read_to_string(&desktop_json).unwrap()).unwrap();
        assert_eq!(parsed["version"], 1);
        let items_obj = parsed["items"].as_object().unwrap();
        assert_eq!(items_obj.len(), 1);
        let only_item = items_obj.values().next().unwrap();
        assert!(only_item["target"].as_str().unwrap().starts_with("file://"));

        // Subprocess output > 64KB OS pipe buffer must never deadlock in run_output_with_timeout
        let mut big_cmd = Command::new("/bin/sh");
        big_cmd.args(["-c", "head -c 262144 /dev/zero"]);
        let big_out = run_output_with_timeout(&mut big_cmd, Duration::from_secs(3)).unwrap();
        assert!(big_out.status.success());
        assert_eq!(big_out.stdout.len(), 262_144);

        // sanitize_detached_command_env removes shell-only vars (including LC_ALL/LC_CTYPE/QT_LOGGING_RULES)
        let mut scrubbed = Command::new("/bin/sh");
        scrubbed.args([
            "-c",
            "printf '%s|%s|%s|%s|%s' \"${LC_ALL:-}\" \"${LC_CTYPE:-}\" \"${QT_LOGGING_RULES:-}\" \"${QS_DISABLE_CRASH_HANDLER:-}\" \"${ALIS_SHELL_GPU_POLICY_VARS:-}\"",
        ]);
        scrubbed.env("LC_ALL", "C.UTF-8");
        scrubbed.env("LC_CTYPE", "C.UTF-8");
        scrubbed.env("QT_LOGGING_RULES", "*.debug=false");
        scrubbed.env("QS_DISABLE_CRASH_HANDLER", "1");
        scrubbed.env("ALIS_SHELL_GPU_POLICY_VARS", "DRI_PRIME");
        sanitize_detached_command_env(&mut scrubbed);
        let scrubbed_out = run_output_with_timeout(&mut scrubbed, Duration::from_secs(3)).unwrap();
        assert!(scrubbed_out.status.success());
        assert_eq!(String::from_utf8_lossy(&scrubbed_out.stdout), "||||");

        // spawn_detached_reaped cleanly runs and reaps short-lived detached child
        let reaped_flag = base.join("reaped.flag");
        let mut detach_cmd = Command::new("/bin/sh");
        detach_cmd.args(["-c", &format!("touch '{}'", reaped_flag.display())]);
        spawn_detached_reaped(detach_cmd).unwrap();
        for _ in 0..40 {
            if reaped_flag.is_file() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(25));
        }
        assert!(reaped_flag.is_file(), "spawn_detached_reaped child did not run");

        let _ = fs::remove_dir_all(&base);
    }
}
