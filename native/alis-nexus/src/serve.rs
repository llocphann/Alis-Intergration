use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::ffi::OsString;
use std::fs;
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::{
    FlatFileEntry, ParsedNoteSummary, build_calendar_response, build_note_lookup, civil_from_days,
    cmd_preview_with_notes, cmd_query_with_notes, cmd_scan_with_snapshot, cmd_search_with_notes,
    fnv1a_update_bytes, fnv1a_update_meta, load_calendar_vault_data, parse_flag,
    resolve_vault_root, run_cli_args_inner, scan_directory_recursive, should_skip_entry,
};

#[derive(Debug, Clone)]
pub struct VaultIndexSnapshot {
    pub signature: String,
    pub flat_files: Vec<FlatFileEntry>,
    pub notes: Vec<ParsedNoteSummary>,
    pub lookup: HashMap<String, usize>,
    pub has_lines: bool,
}

#[derive(Debug, Clone)]
pub struct CalendarVaultCache {
    pub signature: String,
    pub words_per_dot: usize,
    pub show_weekly: bool,
    pub week_start: String,
    pub journal_by_date: HashMap<String, (String, usize, usize, usize)>,
}

type PreservedNoteLines = HashMap<String, (u64, u32, u64, Vec<String>)>;

#[derive(Default)]
pub struct ServeCache {
    vaults: HashMap<PathBuf, VaultIndexSnapshot>,
    preserved_lines: HashMap<PathBuf, PreservedNoteLines>,
    calendar_cache: HashMap<PathBuf, CalendarVaultCache>,
    pub cache_hits: usize,
    pub cache_misses: usize,
}

fn extract_snapshot_lines(snap: &VaultIndexSnapshot) -> PreservedNoteLines {
    let mut meta_by_rel: HashMap<&str, (u64, u32, u64)> = HashMap::with_capacity(snap.flat_files.len());
    for f in &snap.flat_files {
        meta_by_rel.insert(f.rel_path.as_str(), (f.mtime_secs, f.mtime_nanos, f.size_bytes));
    }
    let mut out = HashMap::with_capacity(snap.notes.len());
    for note in &snap.notes {
        if let Some(&(ms, mn, sz)) = meta_by_rel.get(note.rel_path.as_str()) {
            out.insert(note.rel_path.clone(), (ms, mn, sz, note.lines.clone()));
        }
    }
    out
}

impl ServeCache {
    pub fn invalidate(&mut self, vault_canon: &Path) {
        if let Some(old) = self.vaults.remove(vault_canon)
            && old.has_lines {
                self.preserved_lines
                    .insert(vault_canon.to_path_buf(), extract_snapshot_lines(&old));
            }
        self.calendar_cache.remove(vault_canon);
    }

    pub fn populate_from_scan(
        &mut self,
        vault_canon: &Path,
        mut snap: VaultIndexSnapshot,
        cached_rels: &HashSet<String>,
    ) {
        if let Some(existing) = self.vaults.get(vault_canon) {
            if existing.signature == snap.signature && existing.has_lines && !snap.has_lines {
                return;
            }
            if existing.has_lines {
                self.preserved_lines
                    .insert(vault_canon.to_path_buf(), extract_snapshot_lines(existing));
            }
        }
        if !snap.has_lines && !cached_rels.is_empty()
            && let Some(saved) = self.preserved_lines.get(vault_canon) {
                let mut meta_by_rel: HashMap<&str, (u64, u32, u64)> =
                    HashMap::with_capacity(snap.flat_files.len());
                for f in &snap.flat_files {
                    meta_by_rel.insert(f.rel_path.as_str(), (f.mtime_secs, f.mtime_nanos, f.size_bytes));
                }
                let mut all_restored = true;
                for note in &mut snap.notes {
                    if !cached_rels.contains(&note.rel_path) {
                        continue;
                    }
                    let matched = meta_by_rel.get(note.rel_path.as_str()).and_then(|&(ms, mn, sz)| {
                        saved.get(&note.rel_path).and_then(|(pms, pmn, psz, plines)| {
                            if *pms == ms && *pmn == mn && *psz == sz {
                                Some(plines.clone())
                            } else {
                                None
                            }
                        })
                    });
                    if let Some(lines) = matched {
                        note.lines = lines;
                    } else {
                        all_restored = false;
                        break;
                    }
                }
                if all_restored {
                    snap.has_lines = true;
                }
            }
        if snap.has_lines {
            self.preserved_lines.remove(vault_canon);
        }
        self.vaults.insert(vault_canon.to_path_buf(), snap);
    }

    pub fn get_or_load(&mut self, vault_canon: &Path) -> &VaultIndexSnapshot {
        self.get_or_load_opts(vault_canon, true)
    }

    pub fn get_or_load_metadata(&mut self, vault_canon: &Path) -> &VaultIndexSnapshot {
        self.get_or_load_opts(vault_canon, false)
    }

    fn get_or_load_opts(&mut self, vault_canon: &Path, require_lines: bool) -> &VaultIndexSnapshot {
        let sig = walk_vault_light_signature(vault_canon);
        let needs_reload = match self.vaults.get(vault_canon) {
            Some(existing) => existing.signature != sig || (require_lines && !existing.has_lines),
            None => true,
        };
        if needs_reload {
            self.cache_misses += 1;
            let mut flat_files = Vec::new();
            let mut notes = Vec::new();
            let _ = scan_directory_recursive(vault_canon, vault_canon, &mut flat_files, &mut notes);
            let lookup = build_note_lookup(&notes);
            self.vaults.insert(
                vault_canon.to_path_buf(),
                VaultIndexSnapshot {
                    signature: sig,
                    flat_files,
                    notes,
                    lookup,
                    has_lines: true,
                },
            );
        } else {
            self.cache_hits += 1;
        }
        self.vaults.get(vault_canon).expect("cached vault inserted")
    }

    pub fn get_or_load_calendar(&mut self, vault_canon: &Path) -> &CalendarVaultCache {
        let sig = walk_calendar_light_signature(vault_canon);
        let needs_reload = match self.calendar_cache.get(vault_canon) {
            Some(existing) => existing.signature != sig,
            None => true,
        };
        if needs_reload {
            self.cache_misses += 1;
            let (words_per_dot, show_weekly, week_start, journal_by_date) =
                load_calendar_vault_data(vault_canon);
            self.calendar_cache.insert(
                vault_canon.to_path_buf(),
                CalendarVaultCache {
                    signature: sig,
                    words_per_dot,
                    show_weekly,
                    week_start,
                    journal_by_date,
                },
            );
        } else {
            self.cache_hits += 1;
        }
        self.calendar_cache
            .get(vault_canon)
            .expect("cached calendar inserted")
    }
}

fn walk_vault_light_dir(vault_canon: &Path, dir: &Path, rel_prefix: &[u8], hash: &mut u64) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let mut items: Vec<(OsString, fs::DirEntry)> = entries
        .flatten()
        .map(|e| (e.file_name(), e))
        .collect();
    items.sort_unstable_by(|a, b| a.0.cmp(&b.0));
    for (fname_os, entry) in items {
        let fname_bytes = fname_os.as_bytes();
        let fname = fname_os.to_string_lossy();
        if should_skip_entry(&fname) {
            continue;
        }
        let Ok(ft) = entry.file_type() else {
            continue;
        };
        if ft.is_symlink() {
            continue;
        }
        if ft.is_dir() {
            let full = entry.path();
            if full != vault_canon && full.join(".git").exists() {
                continue;
            }
            let rel_bytes = full
                .strip_prefix(vault_canon)
                .map(|p| p.as_os_str().as_bytes())
                .unwrap_or(&[]);
            fnv1a_update_bytes(hash, b"d:");
            fnv1a_update_bytes(hash, rel_bytes);
            fnv1a_update_bytes(hash, b"\n");
            walk_vault_light_dir(vault_canon, &full, rel_bytes, hash);
        } else if ft.is_file() {
            fnv1a_update_bytes(hash, b"f:");
            if !rel_prefix.is_empty() {
                fnv1a_update_bytes(hash, rel_prefix);
                fnv1a_update_bytes(hash, b"/");
            }
            fnv1a_update_bytes(hash, fname_bytes);
            if let Ok(meta) = entry.metadata() {
                let (secs, nanos) = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| (d.as_secs(), d.subsec_nanos()))
                    .unwrap_or((0, 0));
                fnv1a_update_bytes(hash, &meta.len().to_le_bytes());
                fnv1a_update_bytes(hash, &secs.to_le_bytes());
                fnv1a_update_bytes(hash, &nanos.to_le_bytes());
            }
            fnv1a_update_bytes(hash, b"\n");
        }
    }
}

pub fn walk_vault_light_signature(vault_canon: &Path) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    fnv1a_update_bytes(&mut hash, vault_canon.as_os_str().as_bytes());
    fnv1a_update_bytes(&mut hash, b"|");
    walk_vault_light_dir(vault_canon, vault_canon, b"", &mut hash);
    format!("{:016x}", hash)
}

fn walk_calendar_light_signature(vault_canon: &Path) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    fnv1a_update_bytes(&mut hash, vault_canon.as_os_str().as_bytes());
    fnv1a_update_bytes(&mut hash, b"|cal|");
    walk_vault_light_dir(vault_canon, vault_canon, b"", &mut hash);
    fnv1a_update_meta(
        &mut hash,
        &vault_canon.join(".obsidian/plugins/calendar/data.json"),
    );
    format!("{:016x}", hash)
}

fn is_mutating_command(cmd: &str) -> bool {
    matches!(
        cmd,
        "write"
            | "create"
            | "create-folder"
            | "daily"
            | "toggle-todo"
            | "update-block"
            | "journal-save-log"
            | "link-mention"
            | "delete"
            | "trash"
            | "rename"
            | "duplicate"
            | "set-frontmatter"
            | "journal-weather"
            | "localize-media"
            | "sync-api"
            | "finance-add"
            | "tag-rename"
            | "tag-merge"
            | "tag-remove"
            | "tag-page"
            | "history-restore"
    )
}

pub fn handle_serve_line_with_cache(line: &str, cache: &mut ServeCache) -> Value {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return json!({ "ok": false, "error": "empty_request" });
    }
    let parsed: Value = match serde_json::from_str(trimmed) {
        Ok(v) => v,
        Err(e) => return json!({ "ok": false, "error": format!("invalid_json: {}", e) }),
    };
    let req_id = parsed.get("id").cloned().unwrap_or(Value::Null);
    if parsed.get("op").and_then(|v| v.as_str()) == Some("ping") {
        return json!({ "id": req_id, "ok": true, "result": { "pong": true } });
    }
    let req_args: Vec<String> = match parsed.get("args").and_then(|v| v.as_array()) {
        Some(arr) => arr
            .iter()
            .filter_map(|v| v.as_str().map(|s| s.to_string()))
            .collect(),
        None => {
            return json!({ "id": req_id, "ok": false, "error": "missing_args_array" });
        }
    };
    let stdin_ov = parsed.get("stdin").and_then(|v| v.as_str());
    let cmd = req_args.first().map(|s| s.as_str()).unwrap_or("");
    let vault_arg = parse_flag(&req_args, "--vault");

    let exec_res = match (cmd, vault_arg) {
        ("scan", Some(vault)) => {
            let skip_if_unchanged = req_args.iter().any(|arg| arg == "--skip-if-unchanged");
            cmd_scan_with_snapshot(
                vault,
                parse_flag(&req_args, "--date"),
                parse_flag(&req_args, "--cache-file"),
                skip_if_unchanged,
                req_args.iter().any(|arg| arg == "--summary-only"),
                req_args.iter().any(|arg| arg == "--write-cache-only"),
                true,
            )
            .map(|(val, vault_canon, flat_files, notes, lookup, has_lines, cached_rels)| {
                let sig = walk_vault_light_signature(&vault_canon);
                cache.populate_from_scan(
                    &vault_canon,
                    VaultIndexSnapshot {
                        signature: sig,
                        flat_files,
                        notes,
                        lookup,
                        has_lines,
                    },
                    &cached_rels,
                );
                val
            })
        }
        ("read", Some(vault)) => resolve_vault_root(vault).and_then(|canon| {
            let rel = parse_flag(&req_args, "--path")
                .ok_or_else(|| "Missing --path <rel_path>".to_string())?;
            let snap = cache.get_or_load(&canon);
            crate::cmd_read_with_snapshot(vault, rel, Some((&snap.flat_files, &snap.notes, &snap.lookup)))
        }),
        ("search", Some(vault)) => resolve_vault_root(vault).and_then(|canon| {
            let query = parse_flag(&req_args, "--query").unwrap_or("");
            let snap = cache.get_or_load(&canon);
            cmd_search_with_notes(&snap.notes, query)
        }),
        ("query", Some(vault)) => resolve_vault_root(vault).and_then(|canon| {
            let folder_opt = parse_flag(&req_args, "--folder");
            let tag_opt = parse_flag(&req_args, "--tag");
            let sort_opt = parse_flag(&req_args, "--sort");
            let group_opt = parse_flag(&req_args, "--group-by");
            let limit = parse_flag(&req_args, "--limit")
                .and_then(|s| s.parse::<usize>().ok())
                .unwrap_or(500);
            let mut where_filters: Vec<String> = Vec::new();
            for idx in 0..req_args.len() {
                if req_args[idx] == "--where" && idx + 1 < req_args.len() {
                    where_filters.push(req_args[idx + 1].clone());
                }
            }
            let snap = cache.get_or_load_metadata(&canon);
            cmd_query_with_notes(
                &snap.notes,
                folder_opt,
                tag_opt,
                &where_filters,
                sort_opt,
                group_opt,
                limit,
            )
        }),
        ("preview", Some(vault)) => resolve_vault_root(vault).and_then(|canon| {
            let target = parse_flag(&req_args, "--target")
                .or_else(|| parse_flag(&req_args, "--path"))
                .ok_or_else(|| "Missing --target <wikilink_or_rel_path>".to_string())?;
            let snap = cache.get_or_load_metadata(&canon);
            cmd_preview_with_notes(vault, target, Some((&snap.notes, &snap.flat_files, &snap.lookup)))
        }),
        ("calendar", Some(vault)) => resolve_vault_root(vault).and_then(|canon| {
            let now_secs = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0);
            let (cur_y, cur_m, _) = civil_from_days((now_secs / 86400) as i64);
            let year = parse_flag(&req_args, "--year")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(cur_y);
            let month = parse_flag(&req_args, "--month")
                .and_then(|s| s.parse::<u32>().ok())
                .unwrap_or(cur_m);
            let today_opt = parse_flag(&req_args, "--today").or_else(|| parse_flag(&req_args, "--date"));
            let cal = cache.get_or_load_calendar(&canon);
            build_calendar_response(
                year,
                month,
                today_opt,
                cal.words_per_dot,
                cal.show_weekly,
                &cal.week_start,
                &cal.journal_by_date,
            )
        }),
        _ => {
            let res = run_cli_args_inner(&req_args, stdin_ov, false);
            if is_mutating_command(cmd)
                && let Some(vault) = vault_arg
                    && let Ok(canon) = resolve_vault_root(vault) {
                        cache.invalidate(&canon);
                    }
            res
        }
    };

    match exec_res {
        Ok(payload) => json!({ "id": req_id, "ok": true, "result": payload }),
        Err(err) => json!({ "id": req_id, "ok": false, "error": err }),
    }
}

#[allow(dead_code)]
pub fn handle_serve_line(line: &str) -> Value {
    let mut cache = ServeCache::default();
    handle_serve_line_with_cache(line, &mut cache)
}

pub fn run_serve_loop() {
    use std::io::BufRead;
    let stdin = std::io::stdin();
    let stdout = std::io::stdout();
    let mut out = std::io::BufWriter::new(stdout.lock());
    let mut cache = ServeCache::default();
    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else {
            break;
        };
        if line.trim().is_empty() {
            continue;
        }
        let resp = handle_serve_line_with_cache(&line, &mut cache);
        let _ = writeln!(out, "{}", resp);
        let _ = out.flush();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use std::time::SystemTime;

    fn make_temp_vault(prefix: &str) -> PathBuf {
        let dir = env::temp_dir().join(format!(
            "alis-nexus-serve-test-{}-{}-{}",
            prefix,
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_serve_ping_and_errors() {
        let mut cache = ServeCache::default();
        let ping = handle_serve_line_with_cache(r#"{"id":7,"op":"ping"}"#, &mut cache);
        assert_eq!(ping["id"], 7);
        assert_eq!(ping["ok"], true);
        assert_eq!(ping["result"]["pong"], true);

        let empty = handle_serve_line_with_cache("   ", &mut cache);
        assert_eq!(empty["ok"], false);

        let missing = handle_serve_line_with_cache(r#"{"id":8}"#, &mut cache);
        assert_eq!(missing["ok"], false);
        assert_eq!(missing["error"], "missing_args_array");
    }

    #[test]
    fn test_serve_ram_cache_hits_and_mutation_invalidation() {
        let vault = make_temp_vault("ram_cache");
        fs::write(vault.join("Alpha.md"), "---\ntitle: Alpha\nstatus: open\n---\nalphaToken\n").unwrap();
        let v_str = vault.to_str().unwrap();
        let mut cache = ServeCache::default();

        // 1st search -> cache miss, finds Alpha
        let req1 = json!({"id": 1, "args": ["search", "--vault", v_str, "--query", "alphaToken"]}).to_string();
        let res1 = handle_serve_line_with_cache(&req1, &mut cache);
        assert_eq!(res1["ok"], true);
        assert_eq!(res1["result"]["results"].as_array().unwrap().len(), 1);
        assert_eq!(cache.cache_misses, 1);
        assert_eq!(cache.cache_hits, 0);

        // 2nd search + query + preview -> all hit RAM cache
        let req2 = json!({"id": 2, "args": ["search", "--vault", v_str, "--query", "Alpha"]}).to_string();
        let res2 = handle_serve_line_with_cache(&req2, &mut cache);
        assert_eq!(res2["ok"], true);

        let req3 = json!({"id": 3, "args": ["query", "--vault", v_str, "--where", "status = open"]}).to_string();
        let res3 = handle_serve_line_with_cache(&req3, &mut cache);
        assert_eq!(res3["ok"], true);
        assert_eq!(res3["result"]["total"], 1);

        let req4 = json!({"id": 4, "args": ["preview", "--vault", v_str, "--target", "Alpha"]}).to_string();
        let res4 = handle_serve_line_with_cache(&req4, &mut cache);
        assert_eq!(res4["ok"], true);
        assert_eq!(cache.cache_misses, 1);
        assert_eq!(cache.cache_hits, 3);

        // Mutating command invalidates RAM cache -> next search sees Beta immediately
        let write_req = json!({
            "id": 5,
            "args": ["write", "--vault", v_str, "--path", "Beta.md"],
            "stdin": "---\ntitle: Beta\nstatus: done\n---\nbetaUniqueToken\n"
        }).to_string();
        let wres = handle_serve_line_with_cache(&write_req, &mut cache);
        assert_eq!(wres["ok"], true);

        let req5 = json!({"id": 6, "args": ["search", "--vault", v_str, "--query", "betaUniqueToken"]}).to_string();
        let res5 = handle_serve_line_with_cache(&req5, &mut cache);
        assert_eq!(res5["ok"], true);
        assert_eq!(res5["result"]["results"].as_array().unwrap().len(), 1);
        assert_eq!(cache.cache_misses, 2);

        let _ = fs::remove_dir_all(&vault);
    }

    #[test]
    fn test_serve_calendar_cache_hits_and_invalidation() {
        let vault = make_temp_vault("cal_cache");
        fs::create_dir_all(vault.join("Journal")).unwrap();
        fs::write(
            vault.join("Journal/2026-10-18.md"),
            "---\nmood: calm\n---\n- [ ] Open task\n- [x] Done task\n1. [ ] Numbered open\n2. [x] Numbered done\nNOW Focus block\nLATER Backlog item\nHello world\n",
        )
        .unwrap();
        let v_str = vault.to_str().unwrap();
        let mut cache = ServeCache::default();

        // 1st calendar call -> miss
        let c1 = json!({"id": 1, "args": ["calendar", "--vault", v_str, "--year", "2026", "--month", "10", "--today", "2026-10-18"]}).to_string();
        let r1 = handle_serve_line_with_cache(&c1, &mut cache);
        assert_eq!(r1["ok"], true);
        let cell1 = r1["result"]["cells"]
            .as_array()
            .unwrap()
            .iter()
            .find(|c| c["dateStr"] == "2026-10-18")
            .unwrap();
        assert_eq!(cell1["hasJournal"], true);
        assert_eq!(cell1["openTasks"], 4);
        assert_eq!(cell1["doneTasks"], 2);
        assert_eq!(cache.cache_misses, 1);
        assert_eq!(cache.cache_hits, 0);

        // 2nd calendar call (different month, same vault) -> RAM cache hit!
        let c2 = json!({"id": 2, "args": ["calendar", "--vault", v_str, "--year", "2026", "--month", "11", "--today", "2026-10-18"]}).to_string();
        let r2 = handle_serve_line_with_cache(&c2, &mut cache);
        assert_eq!(r2["ok"], true);
        assert_eq!(cache.cache_misses, 1);
        assert_eq!(cache.cache_hits, 1);

        // Mutation invalidates calendar_cache -> next calendar call sees updated task count
        let w = json!({
            "id": 3,
            "args": ["write", "--vault", v_str, "--path", "Journal/2026-10-18.md"],
            "stdin": "---\nmood: focused\n---\n- [x] Open task\n- [x] Done task\n"
        })
        .to_string();
        assert_eq!(handle_serve_line_with_cache(&w, &mut cache)["ok"], true);

        let r3 = handle_serve_line_with_cache(&c1, &mut cache);
        assert_eq!(r3["ok"], true);
        let cell3 = r3["result"]["cells"]
            .as_array()
            .unwrap()
            .iter()
            .find(|c| c["dateStr"] == "2026-10-18")
            .unwrap();
        assert_eq!(cell3["openTasks"], 0);
        assert_eq!(cell3["doneTasks"], 2);
        assert_eq!(cache.cache_misses, 2);

        let _ = fs::remove_dir_all(&vault);
    }

    #[test]
    fn test_serve_scan_populates_ram_cache_for_search_query_preview() {
        let vault = make_temp_vault("scan_warm");
        fs::write(
            vault.join("Gamma.md"),
            "---\ntitle: Gamma\nstatus: active\n---\ngammaWarmToken\n",
        )
        .unwrap();
        let v_str = vault.to_str().unwrap();
        let mut cache = ServeCache::default();

        // Initial scan through --serve populates ServeCache without a separate scan_directory_recursive() later
        let scan_req = json!({"id": 1, "args": ["scan", "--vault", v_str, "--date", "2026-11-30"]}).to_string();
        let scan_res = handle_serve_line_with_cache(&scan_req, &mut cache);
        assert_eq!(scan_res["ok"], true);
        assert_eq!(cache.cache_misses, 0);
        assert_eq!(cache.cache_hits, 0);

        // Immediate search + query + preview all hit RAM cache (0 cache misses, 3 cache hits!)
        let s_req = json!({"id": 2, "args": ["search", "--vault", v_str, "--query", "gammaWarmToken"]}).to_string();
        let s_res = handle_serve_line_with_cache(&s_req, &mut cache);
        assert_eq!(s_res["ok"], true);
        assert_eq!(s_res["result"]["results"].as_array().unwrap().len(), 1);

        let q_req = json!({"id": 3, "args": ["query", "--vault", v_str, "--where", "status = active"]}).to_string();
        let q_res = handle_serve_line_with_cache(&q_req, &mut cache);
        assert_eq!(q_res["ok"], true);
        assert_eq!(q_res["result"]["total"], 1);

        let p_req = json!({"id": 4, "args": ["preview", "--vault", v_str, "--target", "Gamma"]}).to_string();
        let p_res = handle_serve_line_with_cache(&p_req, &mut cache);
        assert_eq!(p_res["ok"], true);

        assert_eq!(cache.cache_misses, 0);
        assert_eq!(cache.cache_hits, 3);

        let _ = fs::remove_dir_all(&vault);
    }

    #[test]
    fn test_serve_incremental_disk_cache_preserves_ram_lines_and_preview_hits() {
        let vault = make_temp_vault("inc_cache_lines");
        let cache_file = vault.join(".cache_idx.json");
        let c_str = cache_file.to_str().unwrap();
        let v_str = vault.to_str().unwrap();
        fs::write(vault.join("One.md"), "---\ntitle: One\nstatus: open\n---\ntokenOneOriginal\n").unwrap();
        fs::write(vault.join("Two.md"), "---\ntitle: Two\nstatus: open\n---\ntokenTwoStable\n").unwrap();
        fs::write(vault.join("Three.md"), "---\ntitle: Three\nstatus: open\n---\ntokenThreeStable\n").unwrap();

        let mut cache = ServeCache::default();

        // 1. Cold scan with --cache-file: parses all 3 notes fresh and retains lines in RAM.
        let s1 = handle_serve_line_with_cache(
            &json!({"id": 1, "args": ["scan", "--vault", v_str, "--date", "2026-11-30", "--cache-file", c_str]}).to_string(),
            &mut cache,
        );
        assert_eq!(s1["ok"], true);
        assert_eq!(s1["result"]["stats"]["cacheHits"], 0);
        assert_eq!(s1["result"]["stats"]["parsedNotes"], 3);

        // 2. Edit One.md via --serve write (invalidates ServeCache while preserving unchanged lines).
        std::thread::sleep(std::time::Duration::from_millis(20));
        let w = handle_serve_line_with_cache(
            &json!({
                "id": 2,
                "args": ["write", "--vault", v_str, "--path", "One.md"],
                "stdin": "---\ntitle: One\nstatus: done\n---\ntokenOneUpdated\n"
            }).to_string(),
            &mut cache,
        );
        assert_eq!(w["ok"], true);

        // 3. Re-scan with --cache-file: MUST reuse disk cache for Two & Three (cacheHits=2, parsedNotes=1)!
        let s2 = handle_serve_line_with_cache(
            &json!({"id": 3, "args": ["scan", "--vault", v_str, "--date", "2026-11-30", "--cache-file", c_str]}).to_string(),
            &mut cache,
        );
        assert_eq!(s2["ok"], true);
        assert_eq!(s2["result"]["stats"]["cacheHits"], 2);
        assert_eq!(s2["result"]["stats"]["parsedNotes"], 1);

        // 4. Search for BOTH updated One.md body and unchanged Two.md body -> 0 misses, 2 RAM hits!
        let q_new = handle_serve_line_with_cache(
            &json!({"id": 4, "args": ["search", "--vault", v_str, "--query", "tokenOneUpdated"]}).to_string(),
            &mut cache,
        );
        assert_eq!(q_new["ok"], true);
        assert_eq!(q_new["result"]["results"].as_array().unwrap().len(), 1);

        let q_old = handle_serve_line_with_cache(
            &json!({"id": 5, "args": ["search", "--vault", v_str, "--query", "tokenTwoStable"]}).to_string(),
            &mut cache,
        );
        assert_eq!(q_old["ok"], true);
        assert_eq!(q_old["result"]["results"].as_array().unwrap().len(), 1);
        assert_eq!(cache.cache_misses, 0);
        assert_eq!(cache.cache_hits, 2);

        // 5. Fresh ServeCache with warm disk cache + --skip-if-unchanged: preview & query still get RAM hits!
        let mut fresh_cache = ServeCache::default();
        let s3 = handle_serve_line_with_cache(
            &json!({"id": 6, "args": ["scan", "--vault", v_str, "--date", "2026-11-30", "--cache-file", c_str, "--skip-if-unchanged"]}).to_string(),
            &mut fresh_cache,
        );
        assert_eq!(s3["ok"], true);
        assert_eq!(s3["result"]["unchanged"], true);

        let p_res = handle_serve_line_with_cache(
            &json!({"id": 7, "args": ["preview", "--vault", v_str, "--target", "Two"]}).to_string(),
            &mut fresh_cache,
        );
        assert_eq!(p_res["ok"], true);
        let qr = handle_serve_line_with_cache(
            &json!({"id": 8, "args": ["query", "--vault", v_str, "--where", "status = done"]}).to_string(),
            &mut fresh_cache,
        );
        assert_eq!(qr["ok"], true);
        assert_eq!(qr["result"]["total"], 1);
        assert_eq!(fresh_cache.cache_misses, 0);
        assert_eq!(fresh_cache.cache_hits, 2);

        let _ = fs::remove_dir_all(&vault);
    }
}
