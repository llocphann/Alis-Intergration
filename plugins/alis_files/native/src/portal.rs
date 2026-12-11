use crate::config::home_dir;
use crate::dbus::path_to_file_uri;
use crate::model::FileEntry;
use crate::theme::LiveThemeHandle;
use crate::ui::picker::open_file_chooser_window;
use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use serde_json::{Value, json};
use std::cell::RefCell;
use std::collections::HashMap;
use std::ffi::{CString, OsStr};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::rc::Rc;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};

pub const PORTAL_APP_ID: &str = "org.alis.FilesPortal";
pub const PORTAL_BUS_NAME: &str = "org.freedesktop.impl.portal.desktop.alis";
pub const PORTAL_OBJECT_PATH: &str = "/org/freedesktop/portal/desktop";
pub const PORTAL_FILE_CHOOSER_IFACE: &str = "org.freedesktop.impl.portal.FileChooser";
pub const PORTAL_REQUEST_IFACE: &str = "org.freedesktop.impl.portal.Request";

pub const RESPONSE_OK: u32 = 0;
pub const RESPONSE_CANCELLED: u32 = 1;
pub const RESPONSE_OTHER: u32 = 2;

const FILE_CHOOSER_XML: &str = r#"
<node>
  <interface name="org.freedesktop.impl.portal.FileChooser">
    <method name="OpenFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFiles">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
  </interface>
</node>
"#;

const REQUEST_XML: &str = r#"
<node>
  <interface name="org.freedesktop.impl.portal.Request">
    <method name="Close"/>
  </interface>
</node>
"#;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PortalKind {
    OpenFile,
    SaveFile,
    SaveFiles,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PortalFileFilter {
    pub name: String,
    /// Pairs of `(type, pattern)` where `0` = glob and `1` = MIME type.
    pub patterns: Vec<(u32, String)>,
}

impl PortalFileFilter {
    pub fn is_match_all(&self) -> bool {
        self.patterns.is_empty()
            || self
                .patterns
                .iter()
                .any(|(kind, pat)| (*kind == 0 && pat == "*") || (*kind == 1 && pat == "*/*"))
    }

    pub fn matches_entry(&self, entry: &FileEntry) -> bool {
        if entry.is_dir || self.is_match_all() {
            return true;
        }
        self.patterns.iter().any(|(kind, pat)| match *kind {
            0 => glob_match(pat, &entry.name),
            1 => mime_matches(pat, &entry.path),
            _ => false,
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PortalChoice {
    pub id: String,
    pub label: String,
    /// When empty, indicates a boolean choice rendered as a CheckButton with `"true"` / `"false"`.
    pub options: Vec<(String, String)>,
    pub initial: String,
}

#[derive(Debug, Clone)]
pub struct PortalChooserRequest {
    pub kind: PortalKind,
    pub handle: String,
    pub app_id: String,
    pub parent_window: String,
    pub title: String,
    pub accept_label: Option<String>,
    pub modal: bool,
    pub multiple: bool,
    pub directory: bool,
    pub filters: Vec<PortalFileFilter>,
    pub current_filter: Option<PortalFileFilter>,
    pub choices: Vec<PortalChoice>,
    pub current_name: Option<String>,
    pub current_folder: Option<PathBuf>,
    pub current_file: Option<PathBuf>,
    pub save_files: Vec<String>,
}

#[derive(Debug, Clone, Default)]
pub struct PortalChooserResult {
    pub uris: Vec<String>,
    pub writable: Option<bool>,
    pub current_filter: Option<PortalFileFilter>,
    pub choices: Vec<(String, String)>,
}

/// Converts GTK mnemonic labels like `"_Save"` or `"Save__As"` to plain labels (`"Save"`, `"Save_As"`).
pub fn strip_mnemonic(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut chars = raw.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '_' {
            if chars.peek() == Some(&'_') {
                out.push('_');
                chars.next();
            }
        } else {
            out.push(c);
        }
    }
    out
}

pub fn decode_nul_path(bytes: &[u8]) -> Option<PathBuf> {
    let len = bytes.iter().position(|&b| b == 0).unwrap_or(bytes.len());
    if len == 0 {
        return None;
    }
    Some(PathBuf::from(OsStr::from_bytes(&bytes[..len])))
}

pub fn decode_nul_filename(bytes: &[u8]) -> Option<String> {
    let p = decode_nul_path(bytes)?;
    p.file_name()
        .map(|n| n.to_string_lossy().to_string())
        .filter(|s| !s.is_empty() && s != "." && s != "..")
}

fn variant_to_bytes(v: &glib::Variant) -> Option<Vec<u8>> {
    if let Ok(fixed) = v.fixed_array::<u8>() {
        Some(fixed.to_vec())
    } else {
        v.get::<Vec<u8>>()
    }
}

fn parse_filter_variant(v: &glib::Variant) -> Option<PortalFileFilter> {
    if v.n_children() < 2 {
        return None;
    }
    let name = strip_mnemonic(v.child_value(0).str()?).trim().to_string();
    let pats_v = v.child_value(1);
    let mut patterns = Vec::new();
    for item in pats_v.iter() {
        if item.n_children() >= 2
            && let (Some(kind), Some(pat)) =
                (item.child_value(0).get::<u32>(), item.child_value(1).str())
        {
            patterns.push((kind, pat.to_string()));
        }
    }
    Some(PortalFileFilter { name, patterns })
}

fn parse_choice_variant(v: &glib::Variant) -> Option<PortalChoice> {
    if v.n_children() < 4 {
        return None;
    }
    let id = v.child_value(0).str()?.to_string();
    let label = strip_mnemonic(v.child_value(1).str()?);
    let opts_v = v.child_value(2);
    let mut options = Vec::new();
    for opt in opts_v.iter() {
        if opt.n_children() >= 2
            && let (Some(oid), Some(olbl)) = (opt.child_value(0).str(), opt.child_value(1).str())
        {
            options.push((oid.to_string(), strip_mnemonic(olbl)));
        }
    }
    let initial = v.child_value(3).str().unwrap_or_default().to_string();
    if id.is_empty() {
        return None;
    }
    Some(PortalChoice {
        id,
        label,
        options,
        initial,
    })
}

pub fn parse_chooser_request(
    kind: PortalKind,
    params: &glib::Variant,
) -> Result<PortalChooserRequest, String> {
    if params.n_children() < 5 {
        return Err("Expected 5 parameters (handle, app_id, parent_window, title, options)".into());
    }
    let handle = params
        .child_value(0)
        .str()
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "Missing request handle".to_string())?
        .to_string();
    let app_id = params
        .child_value(1)
        .str()
        .unwrap_or_default()
        .to_string();
    let parent_window = params
        .child_value(2)
        .str()
        .unwrap_or_default()
        .to_string();
    let title = params
        .child_value(3)
        .str()
        .unwrap_or_default()
        .to_string();
    let opts_v = params.child_value(4);
    let dict = glib::VariantDict::new(Some(&opts_v));

    let accept_label = dict
        .lookup::<String>("accept_label")
        .ok()
        .flatten()
        .map(|s| strip_mnemonic(&s))
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let modal = dict.lookup::<bool>("modal").ok().flatten().unwrap_or(true);
    let multiple = dict
        .lookup::<bool>("multiple")
        .ok()
        .flatten()
        .unwrap_or(false);
    let directory = dict
        .lookup::<bool>("directory")
        .ok()
        .flatten()
        .unwrap_or(false);

    let mut filters = Vec::new();
    if let Some(filters_v) = dict.lookup_value("filters", None) {
        for item in filters_v.iter() {
            if let Some(f) = parse_filter_variant(&item) {
                filters.push(f);
            }
        }
    }
    let current_filter = dict
        .lookup_value("current_filter", None)
        .and_then(|v| parse_filter_variant(&v));

    let mut choices = Vec::new();
    if let Some(choices_v) = dict.lookup_value("choices", None) {
        for item in choices_v.iter() {
            if let Some(c) = parse_choice_variant(&item) {
                choices.push(c);
            }
        }
    }

    let current_name = dict
        .lookup::<String>("current_name")
        .ok()
        .flatten()
        .filter(|s| {
            !s.trim().is_empty()
                && s != "."
                && s != ".."
                && !s.contains('/')
                && !s.contains('\0')
                && !s.contains('\r')
                && !s.contains('\n')
                && s.len() <= 255
        });
    let current_folder = dict
        .lookup_value("current_folder", None)
        .and_then(|v| variant_to_bytes(&v))
        .and_then(|b| decode_nul_path(&b));
    let current_file = dict
        .lookup_value("current_file", None)
        .and_then(|v| variant_to_bytes(&v))
        .and_then(|b| decode_nul_path(&b));

    let mut save_files = Vec::new();
    if let Some(files_v) = dict.lookup_value("files", None) {
        for item in files_v.iter() {
            if let Some(bytes) = variant_to_bytes(&item)
                && let Some(name) = decode_nul_filename(&bytes)
            {
                save_files.push(name);
            }
        }
    }

    Ok(PortalChooserRequest {
        kind,
        handle,
        app_id,
        parent_window,
        title,
        accept_label,
        modal,
        multiple,
        directory,
        filters,
        current_filter,
        choices,
        current_name,
        current_folder,
        current_file,
        save_files,
    })
}

pub fn build_portal_reply(response: u32, result: &PortalChooserResult) -> glib::Variant {
    let dict = glib::VariantDict::new(None);
    if response == RESPONSE_OK {
        dict.insert("uris", &result.uris);
        if let Some(writable) = result.writable {
            dict.insert("writable", writable);
        }
        if let Some(ref cf) = result.current_filter {
            let tup = (cf.name.clone(), cf.patterns.clone());
            dict.insert("current_filter", tup);
        }
        if !result.choices.is_empty() {
            dict.insert("choices", &result.choices);
        }
    }
    glib::Variant::tuple_from_iter([response.to_variant(), dict.end()])
}

pub fn resolve_save_files_targets(dir: &Path, names: &[String]) -> Vec<PathBuf> {
    let mut out = Vec::with_capacity(names.len());
    for raw in names {
        let clean = Path::new(raw)
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .filter(|s| !s.is_empty() && s != "." && s != "..")
            .unwrap_or_else(|| "file".to_string());
        out.push(dir.join(clean));
    }
    out
}

pub fn is_path_writable(path: &Path) -> bool {
    const W_OK: std::ffi::c_int = 2;
    unsafe extern "C" {
        fn access(pathname: *const std::ffi::c_char, mode: std::ffi::c_int) -> std::ffi::c_int;
    }
    let Ok(c_path) = CString::new(path.as_os_str().as_bytes()) else {
        return false;
    };
    unsafe { access(c_path.as_ptr(), W_OK) == 0 }
}

pub fn paths_to_file_uris(paths: &[PathBuf]) -> Vec<String> {
    paths.iter().map(|p| path_to_file_uri(p)).collect()
}

type ParsedGlobBracket = (bool, Vec<(char, char)>, usize);

/// Parses a glob bracket expression starting at `pat[open_idx] == '['`.
/// Returns `Some((negated, char_ranges, next_idx_after_closing_bracket))` on valid syntax.
fn parse_glob_bracket(pat: &[char], open_idx: usize) -> Option<ParsedGlobBracket> {
    let mut i = open_idx + 1;
    if i >= pat.len() {
        return None;
    }
    let mut negated = false;
    if pat[i] == '!' || pat[i] == '^' {
        negated = true;
        i += 1;
    }
    let mut ranges = Vec::new();
    let start_i = i;
    while i < pat.len() {
        let c = pat[i];
        if c == ']' && i > start_i {
            return Some((negated, ranges, i + 1));
        }
        if i + 2 < pat.len() && pat[i + 1] == '-' && pat[i + 2] != ']' {
            let end = pat[i + 2];
            if c <= end {
                ranges.push((c, end));
            } else {
                ranges.push((end, c));
            }
            i += 3;
        } else {
            ranges.push((c, c));
            i += 1;
        }
    }
    None
}

/// Case-sensitive glob matcher supporting `*`, `?`, and `[...]` character classes.
pub fn glob_match(pattern: &str, text: &str) -> bool {
    let pat: Vec<char> = pattern.chars().collect();
    let txt: Vec<char> = text.chars().collect();
    let mut pi = 0usize;
    let mut ti = 0usize;
    let mut star_pi: Option<usize> = None;
    let mut star_ti = 0usize;

    while ti < txt.len() {
        if pi < pat.len() && pat[pi] == '*' {
            star_pi = Some(pi);
            star_ti = ti;
            pi += 1;
        } else if pi < pat.len() && pat[pi] == '?' {
            pi += 1;
            ti += 1;
        } else if pi < pat.len()
            && pat[pi] == '['
            && let Some((neg, ranges, next_pi)) = parse_glob_bracket(&pat, pi)
        {
            let ch = txt[ti];
            let in_ranges = ranges.iter().any(|&(lo, hi)| ch >= lo && ch <= hi);
            let matched = if neg { !in_ranges } else { in_ranges };
            if matched {
                pi = next_pi;
                ti += 1;
            } else if let Some(sp) = star_pi {
                star_ti += 1;
                ti = star_ti;
                pi = sp + 1;
            } else {
                return false;
            }
        } else if pi < pat.len() && pat[pi] == txt[ti] {
            pi += 1;
            ti += 1;
        } else if let Some(sp) = star_pi {
            star_ti += 1;
            ti = star_ti;
            pi = sp + 1;
        } else {
            return false;
        }
    }

    while pi < pat.len() && pat[pi] == '*' {
        pi += 1;
    }
    pi == pat.len()
}

pub fn mime_matches(pattern: &str, file_path: &Path) -> bool {
    let pat = pattern.trim();
    if pat.is_empty() || pat == "*/*" {
        return true;
    }
    let (ctype, _uncertain) = gio::content_type_guess(Some(file_path), None);
    let Some(guessed_mime) = gio::content_type_get_mime_type(&ctype) else {
        return false;
    };
    let mime_str = guessed_mime.as_str();
    if mime_str == pat {
        return true;
    }
    if let Some(prefix) = pat.strip_suffix("/*") {
        return mime_str
            .split('/')
            .next()
            .is_some_and(|major| major.eq_ignore_ascii_case(prefix));
    }
    let pat_ctype = gio::content_type_from_mime_type(pat);
    pat_ctype
        .as_deref()
        .is_some_and(|pc| gio::content_type_is_a(&ctype, pc))
}

pub fn resolve_initial_dir(req: &PortalChooserRequest) -> PathBuf {
    let candidates = [
        req.current_folder.as_deref(),
        req.current_file.as_deref().and_then(|p| p.parent()),
        req.current_file.as_deref(),
    ];
    for cand in candidates.into_iter().flatten() {
        if cand.is_dir() {
            return cand.to_path_buf();
        }
        if let Some(anc) = cand.ancestors().find(|a| a.is_dir()) {
            return anc.to_path_buf();
        }
    }
    home_dir()
}

pub fn resolve_effective_filters(req: &PortalChooserRequest) -> (Vec<PortalFileFilter>, usize) {
    if req.directory || req.kind == PortalKind::SaveFiles {
        return (Vec::new(), 0);
    }
    let mut filters = req.filters.clone();
    let mut active_idx = 0usize;
    if let Some(ref cf) = req.current_filter {
        if let Some(pos) = filters
            .iter()
            .position(|f| f == cf || (f.name == cf.name && f.patterns == cf.patterns))
        {
            active_idx = pos;
        } else {
            filters.insert(0, cf.clone());
            active_idx = 0;
        }
    }
    if !filters.is_empty() && !filters.iter().any(|f| f.is_match_all()) {
        filters.push(PortalFileFilter {
            name: "All Files".to_string(),
            patterns: vec![(0, "*".to_string())],
        });
    }
    (filters, active_idx)
}

pub fn default_title_for_request(req: &PortalChooserRequest) -> &'static str {
    match req.kind {
        PortalKind::SaveFile => "Save File",
        PortalKind::SaveFiles => "Save Files",
        PortalKind::OpenFile if req.directory => {
            if req.multiple {
                "Select Folders"
            } else {
                "Select Folder"
            }
        }
        PortalKind::OpenFile => {
            if req.multiple {
                "Open Files"
            } else {
                "Open File"
            }
        }
    }
}

pub fn default_accept_label_for_request(req: &PortalChooserRequest) -> &'static str {
    match req.kind {
        PortalKind::SaveFile | PortalKind::SaveFiles => "Save",
        PortalKind::OpenFile if req.directory => "Select",
        PortalKind::OpenFile => "Open",
    }
}

pub fn serialize_overlay_portal_request(request_id: &str, req: &PortalChooserRequest) -> Value {
    let start_dir = resolve_initial_dir(req);
    let (filters, active_filter_index) = resolve_effective_filters(req);
    let initial_name = req
        .current_name
        .clone()
        .or_else(|| {
            req.current_file
                .as_deref()
                .and_then(|p| p.file_name())
                .map(|n| n.to_string_lossy().to_string())
        })
        .unwrap_or_default();
    let select_file = req
        .current_file
        .as_ref()
        .filter(|cf| {
            cf.parent() == Some(start_dir.as_path())
                && (cf.exists() || cf.symlink_metadata().is_ok())
        })
        .map(|cf| cf.to_string_lossy().to_string())
        .unwrap_or_default();
    let kind_str = match req.kind {
        PortalKind::OpenFile => "open_file",
        PortalKind::SaveFile => "save_file",
        PortalKind::SaveFiles => "save_files",
    };
    let title = if req.title.trim().is_empty() {
        default_title_for_request(req).to_string()
    } else {
        req.title.trim().to_string()
    };
    let accept_label = req
        .accept_label
        .clone()
        .unwrap_or_else(|| default_accept_label_for_request(req).to_string());
    let filters_json: Vec<Value> = filters
        .iter()
        .map(|f| {
            json!({
                "name": f.name,
                "patterns": f.patterns,
            })
        })
        .collect();
    let choices_json: Vec<Value> = req
        .choices
        .iter()
        .map(|c| {
            let options_json: Vec<Value> = c
                .options
                .iter()
                .map(|(oid, olbl)| json!({ "id": oid, "label": olbl }))
                .collect();
            json!({
                "id": c.id,
                "label": c.label,
                "options": options_json,
                "initial": c.initial,
            })
        })
        .collect();

    json!({
        "request_id": request_id,
        "kind": kind_str,
        "app_id": req.app_id,
        "title": title,
        "accept_label": accept_label,
        "multiple": req.multiple,
        "directory": req.directory,
        "filters": filters_json,
        "active_filter_index": active_filter_index,
        "choices": choices_json,
        "current_name": initial_name,
        "start_dir": start_dir.to_string_lossy(),
        "select_file": select_file,
        "save_files": req.save_files,
    })
}

fn parse_overlay_filter_json(val: &Value) -> Option<PortalFileFilter> {
    let obj = val.as_object()?;
    let name = obj.get("name")?.as_str()?.to_string();
    let mut patterns = Vec::new();
    if let Some(arr) = obj.get("patterns").and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(pair) = item.as_array()
                && pair.len() >= 2
                && let (Some(kind), Some(pat)) = (pair[0].as_u64(), pair[1].as_str())
            {
                patterns.push((kind as u32, pat.to_string()));
            }
        }
    }
    Some(PortalFileFilter { name, patterns })
}

pub fn parse_overlay_portal_reply(data: &Value) -> (u32, PortalChooserResult) {
    let response = data
        .get("response")
        .and_then(|v| v.as_u64())
        .unwrap_or(u64::from(RESPONSE_CANCELLED)) as u32;
    if response != RESPONSE_OK {
        return (response, PortalChooserResult::default());
    }
    let uris = data
        .get("uris")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|v| v.as_str())
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default();
    let writable = data.get("writable").and_then(|v| v.as_bool());
    let current_filter = data
        .get("current_filter")
        .and_then(parse_overlay_filter_json);
    let choices = data
        .get("choices")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|item| {
                    let pair = item.as_array()?;
                    if pair.len() >= 2 {
                        Some((
                            pair[0].as_str()?.to_string(),
                            pair[1].as_str()?.to_string(),
                        ))
                    } else {
                        None
                    }
                })
                .collect()
        })
        .unwrap_or_default();

    (
        RESPONSE_OK,
        PortalChooserResult {
            uris,
            writable,
            current_filter,
            choices,
        },
    )
}

fn resolve_alis_cli_bin() -> PathBuf {
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let cand = dir.join("alis");
            if cand.is_file() {
                return cand;
            }
        }
    }
    let home = home_dir();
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

fn wake_overlay_daemon_if_running() -> bool {
    let alis = resolve_alis_cli_bin();
    let Ok(mut child) = Command::new(alis)
        .args(["ipc", "alis-files", "openOverlay"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    else {
        return false;
    };
    let deadline = Instant::now() + Duration::from_millis(1500);
    loop {
        match child.try_wait() {
            Ok(Some(st)) => return st.success(),
            Ok(None) => {
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return false;
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                return false;
            }
        }
    }
}

fn connect_or_wake_overlay_socket(cancel_flag: &AtomicBool) -> Option<(UnixStream, bool)> {
    let sock_path = crate::overlay_daemon::daemon_socket_path();
    if let Ok(stream) = UnixStream::connect(&sock_path) {
        return Some((stream, false));
    }
    if cancel_flag.load(Ordering::SeqCst) || !wake_overlay_daemon_if_running() {
        return None;
    }
    let deadline = Instant::now() + Duration::from_millis(2000);
    while Instant::now() < deadline {
        if cancel_flag.load(Ordering::SeqCst) {
            return None;
        }
        if let Ok(stream) = UnixStream::connect(&sock_path) {
            return Some((stream, true));
        }
        std::thread::sleep(Duration::from_millis(35));
    }
    None
}

fn send_overlay_portal_cancel(request_id: &str) {
    let sock_path = crate::overlay_daemon::daemon_socket_path();
    let Ok(mut stream) = UnixStream::connect(&sock_path) else {
        return;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(1)));
    let msg = json!({
        "id": 2,
        "cmd": "portal_cancel",
        "params": { "request_id": request_id }
    });
    if serde_json::to_writer(&mut stream, &msg).is_ok()
        && stream.write_all(b"\n").is_ok()
        && stream.flush().is_ok()
    {
        let mut reader = BufReader::new(stream);
        let mut ack = String::new();
        let _ = reader.read_line(&mut ack);
    }
}

fn try_overlay_portal_roundtrip(
    request_id: &str,
    req: &PortalChooserRequest,
    cancel_flag: &AtomicBool,
) -> Option<(u32, PortalChooserResult)> {
    if !crate::config::AppConfig::load().overlay_mode {
        return None;
    }
    let (mut stream, woke_overlay) = connect_or_wake_overlay_socket(cancel_flag)?;
    if cancel_flag.load(Ordering::SeqCst) {
        return Some((RESPONSE_OTHER, PortalChooserResult::default()));
    }
    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let mut req_params = serialize_overlay_portal_request(request_id, req);
    if woke_overlay && let Some(obj) = req_params.as_object_mut() {
        obj.insert("woke_overlay".into(), json!(true));
    }
    let payload = json!({
        "id": 1,
        "cmd": "portal_open",
        "params": req_params,
    });
    if serde_json::to_writer(&mut stream, &payload).is_err()
        || stream.write_all(b"\n").is_err()
        || stream.flush().is_err()
    {
        return None;
    }

    let mut reader = BufReader::new(stream.try_clone().ok()?);
    let mut ack_line = String::new();
    if reader.read_line(&mut ack_line).ok()? == 0 {
        return None;
    }
    let ack_val: Value = serde_json::from_str(&ack_line).ok()?;
    if ack_val.get("ack").and_then(|v| v.as_bool()) != Some(true) {
        return None;
    }

    if cancel_flag.load(Ordering::SeqCst) {
        send_overlay_portal_cancel(request_id);
        return Some((RESPONSE_OTHER, PortalChooserResult::default()));
    }

    // Clear socket read timeout while waiting for user selection or Request.Close.
    let _ = stream.set_read_timeout(None);
    let mut done_line = String::new();
    if reader.read_line(&mut done_line).ok()? == 0 {
        return Some((RESPONSE_CANCELLED, PortalChooserResult::default()));
    }
    let done_val: Value = serde_json::from_str(&done_line).ok()?;
    if done_val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        return Some((RESPONSE_CANCELLED, PortalChooserResult::default()));
    }
    Some(parse_overlay_portal_reply(&done_val["data"]))
}

struct ActiveRequestState {
    invocation: Option<gio::DBusMethodInvocation>,
    conn: gio::DBusConnection,
    request_reg_id: Option<gio::RegistrationId>,
    close_window: Option<Box<dyn FnOnce()>>,
}

struct LazyGtkState {
    app: gtk4::Application,
    _theme_handle: LiveThemeHandle,
    _hold_guard: gio::ApplicationHoldGuard,
}

struct PortalMainState {
    gtk: RefCell<Option<LazyGtkState>>,
    active_requests: Rc<RefCell<HashMap<u64, Rc<RefCell<ActiveRequestState>>>>>,
}

impl PortalMainState {
    fn ensure_gtk_app(&self) -> Option<gtk4::Application> {
        if let Some(st) = self.gtk.borrow().as_ref() {
            return Some(st.app.clone());
        }
        if gtk4::init().is_err() {
            return None;
        }
        let app = gtk4::Application::builder()
            .application_id(PORTAL_APP_ID)
            .flags(gio::ApplicationFlags::NON_UNIQUE)
            .build();
        app.connect_activate(|_| {});
        if app.register(gio::Cancellable::NONE).is_err() {
            return None;
        }
        let theme_handle = crate::theme::install_live_theme();
        let hold_guard = app.hold();
        let ret = app.clone();
        *self.gtk.borrow_mut() = Some(LazyGtkState {
            app,
            _theme_handle: theme_handle,
            _hold_guard: hold_guard,
        });
        Some(ret)
    }
}

thread_local! {
    static PORTAL_MAIN_STATE: RefCell<Option<Rc<PortalMainState>>> = const { RefCell::new(None) };
}

type ActiveRequestMap = Rc<RefCell<HashMap<u64, Rc<RefCell<ActiveRequestState>>>>>;

fn finish_active_request(
    req_id: u64,
    state_rc: &Rc<RefCell<ActiveRequestState>>,
    active_map: &ActiveRequestMap,
    response: u32,
    result: PortalChooserResult,
) {
    let (inv, conn, reg_id) = {
        let mut st = state_rc.borrow_mut();
        st.close_window.take();
        (st.invocation.take(), st.conn.clone(), st.request_reg_id.take())
    };
    active_map.borrow_mut().remove(&req_id);
    if let Some(id) = reg_id {
        let _ = conn.unregister_object(id);
    }
    if let Some(invocation) = inv {
        let reply = build_portal_reply(response, &result);
        invocation.return_value(Some(&reply));
    }
}

pub fn run_portal_service() -> glib::ExitCode {
    unsafe extern "C" {
        fn gtk_disable_portals();
    }
    unsafe {
        gtk_disable_portals();
    }

    let Ok(chooser_node) = gio::DBusNodeInfo::for_xml(FILE_CHOOSER_XML) else {
        return glib::ExitCode::FAILURE;
    };
    let Some(chooser_iface) = chooser_node.lookup_interface(PORTAL_FILE_CHOOSER_IFACE) else {
        return glib::ExitCode::FAILURE;
    };
    let Ok(request_node) = gio::DBusNodeInfo::for_xml(REQUEST_XML) else {
        return glib::ExitCode::FAILURE;
    };
    let Some(request_iface) = request_node.lookup_interface(PORTAL_REQUEST_IFACE) else {
        return glib::ExitCode::FAILURE;
    };

    let main_loop = glib::MainLoop::new(None, false);
    let active_requests: Rc<RefCell<HashMap<u64, Rc<RefCell<ActiveRequestState>>>>> =
        Rc::new(RefCell::new(HashMap::new()));
    let main_state = Rc::new(PortalMainState {
        gtk: RefCell::new(None),
        active_requests: active_requests.clone(),
    });
    PORTAL_MAIN_STATE.with(|slot| {
        *slot.borrow_mut() = Some(main_state.clone());
    });

    let next_req_id = Rc::new(AtomicU64::new(1));
    let active_bus = active_requests.clone();
    let active_lost = active_requests.clone();
    let loop_lost = main_loop.clone();

    let _owner_id = gio::bus_own_name(
        gio::BusType::Session,
        PORTAL_BUS_NAME,
        gio::BusNameOwnerFlags::ALLOW_REPLACEMENT | gio::BusNameOwnerFlags::REPLACE,
        move |conn, _name| {
            let req_iface = request_iface.clone();
            let req_counter = next_req_id.clone();
            let active_map = active_bus.clone();
            let _ = conn
                .register_object(PORTAL_OBJECT_PATH, &chooser_iface)
                .method_call(
                    move |conn, _sender, _obj, _iface, method, params, invocation| {
                        let kind = match method {
                            "OpenFile" => PortalKind::OpenFile,
                            "SaveFile" => PortalKind::SaveFile,
                            "SaveFiles" => PortalKind::SaveFiles,
                            _ => {
                                invocation.return_error(
                                    gio::DBusError::UnknownMethod,
                                    &format!("Unknown method {method}"),
                                );
                                return;
                            }
                        };
                        let req = match parse_chooser_request(kind, &params) {
                            Ok(r) => r,
                            Err(err) => {
                                invocation.return_error(gio::DBusError::InvalidArgs, &err);
                                return;
                            }
                        };

                        let req_id = req_counter.fetch_add(1, Ordering::Relaxed);
                        let request_key = format!("portal-{}-{req_id}", std::process::id());
                        let cancel_flag = Arc::new(AtomicBool::new(false));
                        let cancel_flag_close = cancel_flag.clone();
                        let request_key_close = request_key.clone();

                        let state_rc = Rc::new(RefCell::new(ActiveRequestState {
                            invocation: Some(invocation),
                            conn: conn.clone(),
                            request_reg_id: None,
                            close_window: Some(Box::new(move || {
                                cancel_flag_close.store(true, Ordering::SeqCst);
                                std::thread::spawn(move || {
                                    send_overlay_portal_cancel(&request_key_close);
                                });
                            })),
                        }));

                        let state_close = state_rc.clone();
                        let map_close = active_map.clone();
                        let reg_res = conn
                            .register_object(&req.handle, &req_iface)
                            .method_call(
                                move |_c, _s, _o, _i, req_method, _p, req_inv| {
                                    if req_method == "Close" {
                                        req_inv.return_value(None);
                                        let close_fn =
                                            state_close.borrow_mut().close_window.take();
                                        finish_active_request(
                                            req_id,
                                            &state_close,
                                            &map_close,
                                            RESPONSE_OTHER,
                                            PortalChooserResult::default(),
                                        );
                                        if let Some(close) = close_fn {
                                            close();
                                        }
                                    } else {
                                        req_inv.return_error(
                                            gio::DBusError::UnknownMethod,
                                            &format!("Unknown Request method {req_method}"),
                                        );
                                    }
                                },
                            )
                            .build();

                        if let Ok(reg_id) = reg_res {
                            state_rc.borrow_mut().request_reg_id = Some(reg_id);
                        }
                        active_map.borrow_mut().insert(req_id, state_rc);

                        let fallback_req = req.clone();
                        let _ = std::thread::Builder::new()
                            .name("alis-portal-bridge".into())
                            .spawn(move || {
                                let outcome = try_overlay_portal_roundtrip(
                                    &request_key,
                                    &req,
                                    &cancel_flag,
                                );
                                glib::MainContext::default().invoke(move || {
                                    let slot = PORTAL_MAIN_STATE.with(|s| s.borrow().clone());
                                    let Some(main_st) = slot else {
                                        return;
                                    };
                                    let map_main = main_st.active_requests.clone();
                                    let Some(st_rc) = map_main.borrow().get(&req_id).cloned()
                                    else {
                                        return;
                                    };
                                    if st_rc.borrow().invocation.is_none() {
                                        return;
                                    }
                                    if let Some((code, res)) = outcome {
                                        finish_active_request(
                                            req_id, &st_rc, &map_main, code, res,
                                        );
                                        return;
                                    }
                                    let Some(app_main) = main_st.ensure_gtk_app() else {
                                        finish_active_request(
                                            req_id,
                                            &st_rc,
                                            &map_main,
                                            RESPONSE_CANCELLED,
                                            PortalChooserResult::default(),
                                        );
                                        return;
                                    };
                                    let state_done = st_rc.clone();
                                    let map_done = map_main.clone();
                                    let picker = open_file_chooser_window(
                                        &app_main,
                                        fallback_req,
                                        move |code, res| {
                                            finish_active_request(
                                                req_id,
                                                &state_done,
                                                &map_done,
                                                code,
                                                res,
                                            );
                                        },
                                    );
                                    if st_rc.borrow().invocation.is_some() {
                                        st_rc.borrow_mut().close_window =
                                            Some(Box::new(move || {
                                                picker.close_from_portal();
                                            }));
                                    } else {
                                        picker.close_from_portal();
                                    }
                                });
                            });
                    },
                )
                .build();
        },
        |_conn, _name| {},
        move |_conn, _name| {
            let ids: Vec<(u64, Rc<RefCell<ActiveRequestState>>)> = active_lost
                .borrow()
                .iter()
                .map(|(k, v)| (*k, v.clone()))
                .collect();
            for (req_id, st) in ids {
                let close_fn = st.borrow_mut().close_window.take();
                finish_active_request(
                    req_id,
                    &st,
                    &active_lost,
                    RESPONSE_OTHER,
                    PortalChooserResult::default(),
                );
                if let Some(close) = close_fn {
                    close();
                }
            }
            loop_lost.quit();
        },
    );

    main_loop.run();
    PORTAL_MAIN_STATE.with(|slot| {
        *slot.borrow_mut() = None;
    });
    glib::ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::FileKind;

    fn sample_entry(name: &str, is_dir: bool) -> FileEntry {
        FileEntry {
            name: name.into(),
            path: PathBuf::from(format!("/tmp/portal-test/{name}")),
            is_dir,
            is_symlink: false,
            is_broken_symlink: false,
            is_hidden: name.starts_with('.'),
            size: 42,
            modified: None,
            mode: if is_dir { 0o755 } else { 0o644 },
            kind: if is_dir {
                FileKind::Directory
            } else {
                FileKind::Image
            },
            git_badge: None,
            trash_original_path: None,
        }
    }

    #[test]
    fn parse_open_save_options_and_nul_byte_paths() {
        let opts = glib::VariantDict::new(None);
        opts.insert("accept_label", "_Upload__Now");
        opts.insert("modal", false);
        opts.insert("multiple", true);
        opts.insert("directory", false);
        opts.insert(
            "filters",
            vec![
                (
                    "Images".to_string(),
                    vec![(0u32, "*.png".to_string()), (1u32, "image/jpeg".to_string())],
                ),
                ("All".to_string(), vec![(0u32, "*".to_string())]),
            ],
        );
        opts.insert(
            "current_filter",
            ("Images".to_string(), vec![(0u32, "*.png".to_string())]),
        );
        opts.insert(
            "choices",
            vec![
                (
                    "enc".to_string(),
                    "E_ncoding".to_string(),
                    vec![("utf8".to_string(), "UTF-8".to_string())],
                    "utf8".to_string(),
                ),
                (
                    "hidden".to_string(),
                    "_Include metadata".to_string(),
                    Vec::<(String, String)>::new(),
                    "true".to_string(),
                ),
            ],
        );
        opts.insert("current_name", "report.pdf");
        opts.insert(
            "current_folder",
            glib::Variant::array_from_fixed_array::<u8>(b"/tmp/raw\xFF/dir\0"),
        );
        opts.insert(
            "files",
            vec![
                b"subdir/first.txt\0".to_vec(),
                b"second.txt\0".to_vec(),
            ],
        );

        let handle = glib::variant::ObjectPath::try_from("/org/freedesktop/portal/desktop/request/1/t").unwrap();
        let params = glib::Variant::tuple_from_iter([
            handle.to_variant(),
            "app.zen_browser.zen".to_variant(),
            "wayland:abc123".to_variant(),
            "Select Files".to_variant(),
            opts.end(),
        ]);

        let req = parse_chooser_request(PortalKind::OpenFile, &params).unwrap();
        assert_eq!(req.handle, "/org/freedesktop/portal/desktop/request/1/t");
        assert_eq!(req.app_id, "app.zen_browser.zen");
        assert_eq!(req.parent_window, "wayland:abc123");
        assert_eq!(req.title, "Select Files");
        assert_eq!(req.accept_label.as_deref(), Some("Upload_Now"));
        assert!(!req.modal);
        assert!(req.multiple);
        assert!(!req.directory);
        assert_eq!(req.filters.len(), 2);
        assert_eq!(req.current_filter.as_ref().unwrap().name, "Images");
        assert_eq!(req.choices.len(), 2);
        assert_eq!(req.choices[0].label, "Encoding");
        assert!(req.choices[1].options.is_empty());
        assert_eq!(req.current_name.as_deref(), Some("report.pdf"));
        assert_eq!(
            req.current_folder.as_ref().unwrap().as_os_str().as_bytes(),
            b"/tmp/raw\xFF/dir"
        );
        assert_eq!(req.save_files, vec!["first.txt", "second.txt"]);
    }

    #[test]
    fn reply_variant_has_exact_dbus_signature() {
        let reply = build_portal_reply(
            RESPONSE_OK,
            &PortalChooserResult {
                uris: vec!["file:///tmp/photo%201.png".to_string()],
                writable: Some(true),
                current_filter: Some(PortalFileFilter {
                    name: "Images".into(),
                    patterns: vec![(0, "*.png".into())],
                }),
                choices: vec![("hidden".into(), "true".into())],
            },
        );
        assert_eq!(reply.type_().as_str(), "(ua{sv})");
        assert_eq!(reply.child_value(0).get::<u32>(), Some(RESPONSE_OK));
        let dict = glib::VariantDict::new(Some(&reply.child_value(1)));
        assert_eq!(
            dict.lookup::<Vec<String>>("uris").ok().flatten(),
            Some(vec!["file:///tmp/photo%201.png".to_string()])
        );
        assert_eq!(dict.lookup::<bool>("writable").ok().flatten(), Some(true));
        assert_eq!(
            dict.lookup::<Vec<(String, String)>>("choices").ok().flatten(),
            Some(vec![("hidden".to_string(), "true".to_string())])
        );
        let cf = dict
            .lookup_value("current_filter", None)
            .and_then(|v| parse_filter_variant(&v))
            .unwrap();
        assert_eq!(cf.name, "Images");
        assert_eq!(cf.patterns, vec![(0, "*.png".into())]);
    }

    #[test]
    fn glob_and_mime_filter_matching() {
        assert!(glob_match("*.png", "shot.png"));
        assert!(!glob_match("*.png", "shot.PNG"));
        assert!(glob_match("*.[pP][nN][gG]", "shot.PNG"));
        assert!(glob_match("doc_?.md", "doc_1.md"));
        assert!(!glob_match("doc_?.md", "doc_12.md"));
        assert!(glob_match("[!.]*.txt", "notes.txt"));
        assert!(!glob_match("[!.]*.txt", ".hidden.txt"));

        let filter = PortalFileFilter {
            name: "Images".into(),
            patterns: vec![(0, "*.[wW][eE][bB][pP]".into()), (1, "image/*".into())],
        };
        assert!(filter.matches_entry(&sample_entry("subfolder", true)));
        assert!(filter.matches_entry(&sample_entry("photo.png", false)));
        assert!(filter.matches_entry(&sample_entry("cover.WEBP", false)));
        assert!(!filter.matches_entry(&sample_entry("archive.zip", false)));

        let targets = resolve_save_files_targets(
            Path::new("/tmp/out"),
            &["../evil.txt".into(), "good.png".into()],
        );
        assert_eq!(
            targets,
            vec![
                PathBuf::from("/tmp/out/evil.txt"),
                PathBuf::from("/tmp/out/good.png"),
            ]
        );
    }

    #[test]
    fn overlay_portal_serialization_and_reply_roundtrip() {
        let req = PortalChooserRequest {
            kind: PortalKind::SaveFile,
            handle: "/org/freedesktop/portal/desktop/request/1/r".into(),
            app_id: "app.zen_browser.zen".into(),
            parent_window: "".into(),
            title: "Save Image".into(),
            accept_label: Some("Save Now".into()),
            modal: true,
            multiple: false,
            directory: false,
            filters: vec![PortalFileFilter {
                name: "PNG Images".into(),
                patterns: vec![(0, "*.png".into())],
            }],
            current_filter: None,
            choices: vec![
                PortalChoice {
                    id: "meta".into(),
                    label: "Keep EXIF".into(),
                    options: vec![],
                    initial: "true".into(),
                },
                PortalChoice {
                    id: "enc".into(),
                    label: "Encoding".into(),
                    options: vec![
                        ("utf8".into(), "UTF-8".into()),
                        ("latin1".into(), "Latin-1".into()),
                    ],
                    initial: "utf8".into(),
                },
            ],
            current_name: Some("shot.png".into()),
            current_folder: Some(PathBuf::from("/tmp")),
            current_file: None,
            save_files: vec![],
        };
        let payload = serialize_overlay_portal_request("req-123", &req);
        assert_eq!(payload["request_id"], "req-123");
        assert_eq!(payload["kind"], "save_file");
        assert_eq!(payload["current_name"], "shot.png");
        assert_eq!(payload["start_dir"], "/tmp");
        assert_eq!(payload["filters"].as_array().unwrap().len(), 2);
        assert_eq!(
            payload["choices"][1]["options"][0],
            json!({ "id": "utf8", "label": "UTF-8" })
        );

        let reply_json = json!({
            "response": 0,
            "uris": ["file:///tmp/shot.png"],
            "writable": true,
            "current_filter": { "name": "PNG Images", "patterns": [[0, "*.png"]] },
            "choices": [["meta", "true"]],
        });
        let (code, res) = parse_overlay_portal_reply(&reply_json);
        assert_eq!(code, RESPONSE_OK);
        assert_eq!(res.uris, vec!["file:///tmp/shot.png"]);
        assert_eq!(res.writable, Some(true));
        assert_eq!(res.current_filter.unwrap().name, "PNG Images");
        assert_eq!(res.choices, vec![("meta".into(), "true".into())]);
    }
}
