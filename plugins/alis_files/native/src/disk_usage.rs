use rayon::prelude::*;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{Read, Seek, SeekFrom};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

fn disk_usage_worker_count() -> usize {
    std::thread::available_parallelism()
        .map(|n| (n.get() / 3).clamp(1, 4))
        .unwrap_or(2)
}

fn bounded_pool() -> Option<&'static rayon::ThreadPool> {
    static POOL: OnceLock<Option<rayon::ThreadPool>> = OnceLock::new();
    POOL.get_or_init(|| {
        rayon::ThreadPoolBuilder::new()
            .num_threads(disk_usage_worker_count())
            .thread_name(|idx| format!("alis-du-{idx}"))
            .build()
            .ok()
    })
    .as_ref()
}

#[derive(Debug, Clone)]
pub struct DiskUsageItem {
    pub name: String,
    pub path: PathBuf,
    pub is_dir: bool,
    pub bytes: u64,
    pub item_count: u64,
}

#[derive(Debug, Clone)]
pub struct DiskUsageReport {
    #[allow(dead_code)]
    pub root: PathBuf,
    pub total_bytes: u64,
    pub total_items: u64,
    pub children: Vec<DiskUsageItem>,
}

/// Multithreaded directory disk usage analyzer using Rayon parallel traversal,
/// with same-device boundaries and `(dev, ino)` hardlink deduplication.
pub fn analyze_directory(root: &Path, cancel: &Arc<AtomicBool>) -> DiskUsageReport {
    let Ok(rd) = fs::read_dir(root) else {
        return DiskUsageReport {
            root: root.to_path_buf(),
            total_bytes: 0,
            total_items: 0,
            children: Vec::new(),
        };
    };

    let root_dev = fs::metadata(root).ok().map(|m| m.dev());
    let seen_hardlinks: Arc<Mutex<HashSet<(u64, u64)>>> = Arc::new(Mutex::new(HashSet::new()));

    let direct_entries: Vec<PathBuf> = rd
        .filter_map(|r| r.ok().map(|e| e.path()))
        .collect();

    let compute_children = || {
        direct_entries
            .into_par_iter()
            .filter_map(|p| {
                if cancel.load(Ordering::Relaxed) {
                    return None;
                }
                let name = p
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_else(|| p.to_string_lossy().to_string());
                let meta = fs::symlink_metadata(&p).ok()?;
                if let Some(rdev) = root_dev
                    && meta.dev() != rdev
                {
                    return None;
                }
                if meta.file_type().is_symlink() {
                    return Some(DiskUsageItem {
                        name,
                        path: p,
                        is_dir: false,
                        bytes: meta.len(),
                        item_count: 1,
                    });
                }
                if meta.is_dir() {
                    let (bytes, _, count) =
                        dir_size_recursive_same_dev_with_dedup(&p, root_dev, cancel, Some(&seen_hardlinks));
                    Some(DiskUsageItem {
                        name,
                        path: p,
                        is_dir: true,
                        bytes,
                        item_count: count,
                    })
                } else {
                    let bytes = if meta.nlink() > 1 {
                        let mut guard = seen_hardlinks
                            .lock()
                            .unwrap_or_else(|p| p.into_inner());
                        if guard.insert((meta.dev(), meta.ino())) {
                            meta.len()
                        } else {
                            0
                        }
                    } else {
                        meta.len()
                    };
                    Some(DiskUsageItem {
                        name,
                        path: p,
                        is_dir: false,
                        bytes,
                        item_count: 1,
                    })
                }
            })
            .collect::<Vec<DiskUsageItem>>()
    };
    let mut children: Vec<DiskUsageItem> = match bounded_pool() {
        Some(pool) => pool.install(compute_children),
        None => compute_children(),
    };

    children.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.name.cmp(&b.name)));
    let total_bytes = children.iter().map(|c| c.bytes).sum();
    let total_items = children.iter().map(|c| c.item_count).sum();

    DiskUsageReport {
        root: root.to_path_buf(),
        total_bytes,
        total_items,
        children,
    }
}

/// Recursively computes `(logical_bytes, allocated_disk_bytes, item_count)` on the same filesystem,
/// deduplicating hardlinked inodes `(dev, ino)` so shared links are counted once.
pub fn dir_size_and_disk_recursive(dir: &Path, cancel: &Arc<AtomicBool>) -> (u64, u64, u64) {
    let root_dev = fs::metadata(dir).ok().map(|m| m.dev());
    dir_size_recursive_same_dev_with_dedup(dir, root_dev, cancel, None)
}

type SharedHardlinkSet = Arc<Mutex<HashSet<(u64, u64)>>>;

fn dir_size_recursive_same_dev_with_dedup(
    dir: &Path,
    root_dev: Option<u64>,
    cancel: &Arc<AtomicBool>,
    shared_hardlinks: Option<&SharedHardlinkSet>,
) -> (u64, u64, u64) {
    let mut bytes = 0u64;
    let mut disk_bytes = 0u64;
    let mut count = 0u64;
    let mut local_hardlinks: HashSet<(u64, u64)> = HashSet::new();
    let mut stack = vec![dir.to_path_buf()];
    'walk: while let Some(cur) = stack.pop() {
        if cancel.load(Ordering::Relaxed) {
            break;
        }
        let Ok(rd) = fs::read_dir(&cur) else {
            continue;
        };
        for entry_res in rd {
            if cancel.load(Ordering::Relaxed) {
                break 'walk;
            }
            let Ok(entry) = entry_res else {
                continue;
            };
            let path = entry.path();
            let Ok(meta) = fs::symlink_metadata(&path) else {
                continue;
            };
            if let Some(rdev) = root_dev
                && meta.dev() != rdev
            {
                continue;
            }
            if meta.file_type().is_symlink() {
                count += 1;
                bytes += meta.len();
                disk_bytes += meta.blocks().saturating_mul(512);
            } else if meta.is_dir() {
                disk_bytes += meta.blocks().saturating_mul(512);
                stack.push(path);
            } else {
                count += 1;
                let count_bytes = if meta.nlink() > 1 {
                    let key = (meta.dev(), meta.ino());
                    if let Some(shared) = shared_hardlinks {
                        let mut guard = shared.lock().unwrap_or_else(|p| p.into_inner());
                        guard.insert(key)
                    } else {
                        local_hardlinks.insert(key)
                    }
                } else {
                    true
                };
                if count_bytes {
                    bytes += meta.len();
                    disk_bytes += meta.blocks().saturating_mul(512);
                }
            }
        }
    }
    (bytes, disk_bytes, count)
}

// ── Duplicate File Finder (cancellable, same-dev guarded, hardlink-aware) ────

#[derive(Debug, Clone)]
pub struct DuplicateGroup {
    pub hash: String,
    pub size_bytes: u64,
    pub wasted_bytes: u64,
    pub files: Vec<PathBuf>,
}

#[derive(Debug, Clone)]
pub struct DuplicateReport {
    #[allow(dead_code)]
    pub root: PathBuf,
    pub scanned_files: usize,
    pub total_wasted_bytes: u64,
    pub cancelled: bool,
    pub groups: Vec<DuplicateGroup>,
}

fn fnv1a_head_tail(path: &Path, size: u64) -> Option<u64> {
    let mut f = fs::File::open(path).ok()?;
    let mut hash: u64 = 0xcbf29ce484222325;
    let mut buf = [0u8; 4096];
    let head_n = f.read(&mut buf).ok()?;
    for &b in &buf[..head_n] {
        hash ^= b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    if size > 4096 {
        let tail_start = size.saturating_sub(4096);
        let _ = f.seek(SeekFrom::Start(tail_start));
        let tail_n = f.read(&mut buf).ok()?;
        for &b in &buf[..tail_n] {
            hash ^= b as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
    }
    Some(hash)
}

fn sha256_file_cancellable(path: &Path, cancel: &Arc<AtomicBool>) -> Option<String> {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];
    let mut state: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let compress = |st: &mut [u32; 8], block: &[u8]| {
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes([
                block[i * 4],
                block[i * 4 + 1],
                block[i * 4 + 2],
                block[i * 4 + 3],
            ]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = *st;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = h
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);
            h = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        st[0] = st[0].wrapping_add(a);
        st[1] = st[1].wrapping_add(b);
        st[2] = st[2].wrapping_add(c);
        st[3] = st[3].wrapping_add(d);
        st[4] = st[4].wrapping_add(e);
        st[5] = st[5].wrapping_add(f);
        st[6] = st[6].wrapping_add(g);
        st[7] = st[7].wrapping_add(h);
    };

    let mut file = fs::File::open(path).ok()?;
    let mut pending = Vec::with_capacity(128);
    let mut read_buf = [0u8; 65536];
    let mut total_bits: u64 = 0;
    loop {
        if cancel.load(Ordering::Relaxed) {
            return None;
        }
        let n = file.read(&mut read_buf).ok()?;
        if n == 0 {
            break;
        }
        total_bits = total_bits.wrapping_add((n as u64) * 8);
        pending.extend_from_slice(&read_buf[..n]);
        let full = (pending.len() / 64) * 64;
        for chunk in pending[..full].chunks_exact(64) {
            compress(&mut state, chunk);
        }
        pending.drain(..full);
    }
    pending.push(0x80);
    while (pending.len() % 64) != 56 {
        pending.push(0);
    }
    pending.extend_from_slice(&total_bits.to_be_bytes());
    for chunk in pending.chunks_exact(64) {
        compress(&mut state, chunk);
    }
    let mut out = String::with_capacity(64);
    for word in state {
        use std::fmt::Write as _;
        let _ = write!(out, "{word:08x}");
    }
    Some(out)
}

pub fn find_duplicates(
    dir: &Path,
    recursive: bool,
    min_bytes: u64,
    max_groups: usize,
    cancel: &Arc<AtomicBool>,
) -> Result<DuplicateReport, String> {
    if !dir.is_dir() {
        return Err(format!("Folder does not exist: {}", dir.display()));
    }
    let root_dev = fs::metadata(dir).ok().map(|m| m.dev());
    let mut size_buckets: HashMap<u64, Vec<PathBuf>> = HashMap::new();
    let mut seen_inodes: HashSet<(u64, u64)> = HashSet::new();
    let mut stack = vec![dir.to_path_buf()];
    let mut visited = 0usize;
    let mut scanned_files = 0usize;

    'walk: while let Some(cur) = stack.pop() {
        if cancel.load(Ordering::Relaxed) {
            break 'walk;
        }
        let Ok(rd) = fs::read_dir(&cur) else {
            continue;
        };
        for entry in rd.flatten() {
            if cancel.load(Ordering::Relaxed) {
                break 'walk;
            }
            visited += 1;
            if visited > 150_000 {
                break 'walk;
            }
            let p = entry.path();
            let Ok(meta) = fs::symlink_metadata(&p) else {
                continue;
            };
            if meta.file_type().is_symlink() {
                continue;
            }
            if let Some(rdev) = root_dev
                && meta.dev() != rdev
            {
                continue;
            }
            if meta.is_dir() {
                if recursive {
                    stack.push(p);
                }
            } else if meta.is_file() && meta.len() >= min_bytes {
                // Hardlinks share storage (same dev+ino), so only include the first link.
                if meta.nlink() > 1 && !seen_inodes.insert((meta.dev(), meta.ino())) {
                    continue;
                }
                scanned_files += 1;
                size_buckets.entry(meta.len()).or_default().push(p);
            }
        }
    }

    let mut partial_buckets: HashMap<(u64, u64), Vec<PathBuf>> = HashMap::new();
    for (sz, files) in size_buckets {
        if cancel.load(Ordering::Relaxed) {
            break;
        }
        if files.len() < 2 {
            continue;
        }
        for p in files {
            if cancel.load(Ordering::Relaxed) {
                break;
            }
            if let Some(fp) = fnv1a_head_tail(&p, sz) {
                partial_buckets.entry((sz, fp)).or_default().push(p);
            }
        }
    }

    let mut exact_groups: Vec<DuplicateGroup> = Vec::new();
    let candidate_buckets: Vec<(u64, Vec<PathBuf>)> = partial_buckets
        .into_iter()
        .filter_map(|((sz, _fp), files)| (files.len() >= 2).then_some((sz, files)))
        .collect();
    for (sz, files) in candidate_buckets {
        if cancel.load(Ordering::Relaxed) {
            break;
        }
        let hash_files = || {
            files
                .into_par_iter()
                .filter_map(|p| {
                    if cancel.load(Ordering::Relaxed) {
                        return None;
                    }
                    sha256_file_cancellable(&p, cancel).map(|d| (d, p))
                })
                .collect::<Vec<(String, PathBuf)>>()
        };
        let hashed: Vec<(String, PathBuf)> = match bounded_pool() {
            Some(pool) => pool.install(hash_files),
            None => hash_files(),
        };
        let mut by_hash: HashMap<String, Vec<PathBuf>> = HashMap::new();
        for (digest, p) in hashed {
            by_hash.entry(digest).or_default().push(p);
        }
        for (digest, mut list) in by_hash {
            if list.len() >= 2 {
                list.sort();
                let wasted = sz.saturating_mul((list.len() as u64).saturating_sub(1));
                exact_groups.push(DuplicateGroup {
                    hash: digest,
                    size_bytes: sz,
                    wasted_bytes: wasted,
                    files: list,
                });
            }
        }
    }

    exact_groups.sort_by_key(|b| std::cmp::Reverse(b.wasted_bytes));
    exact_groups.truncate(max_groups.clamp(1, 200));
    let total_wasted_bytes: u64 = exact_groups
        .iter()
        .fold(0u64, |acc, g| acc.saturating_add(g.wasted_bytes));

    Ok(DuplicateReport {
        root: dir.to_path_buf(),
        scanned_files,
        total_wasted_bytes,
        cancelled: cancel.load(Ordering::Relaxed),
        groups: exact_groups,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn disk_usage_analyzer_sums_nested_folders_dedups_hardlinks_and_finds_dups() {
        let dir = std::env::temp_dir().join(format!("alis-files-du-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("big")).unwrap();
        fs::create_dir_all(dir.join("small")).unwrap();
        fs::write(dir.join("big/a.bin"), vec![1u8; 4096]).unwrap();
        fs::write(dir.join("big/b.bin"), vec![2u8; 2048]).unwrap();
        // Hardlink to big/a.bin must NOT be double-counted in disk usage or flagged as duplicate
        fs::hard_link(dir.join("big/a.bin"), dir.join("big/a_hardlink.bin")).unwrap();
        // True duplicate copy of small/s.txt
        fs::write(dir.join("small/s.txt"), vec![9u8; 100]).unwrap();
        fs::write(dir.join("small/s_copy.txt"), vec![9u8; 100]).unwrap();

        let cancel = Arc::new(AtomicBool::new(false));
        let report = analyze_directory(&dir, &cancel);
        assert_eq!(report.total_bytes, 4096 + 2048 + 100 + 100);
        assert_eq!(report.children[0].name, "big");
        assert_eq!(report.children[0].bytes, 6144);
        assert_eq!(report.children[1].name, "small");
        assert_eq!(report.children[1].bytes, 200);

        let (logical, _, _) = dir_size_and_disk_recursive(&dir, &cancel);
        assert_eq!(logical, 4096 + 2048 + 200);

        let dups = find_duplicates(&dir, true, 1, 50, &cancel).unwrap();
        assert!(!dups.cancelled);
        assert_eq!(dups.groups.len(), 1, "hardlink must not appear as duplicate");
        assert_eq!(dups.groups[0].size_bytes, 100);
        assert_eq!(dups.total_wasted_bytes, 100);

        // Pre-cancelled scan stops cleanly
        let cancelled = Arc::new(AtomicBool::new(true));
        let dups_c = find_duplicates(&dir, true, 1, 50, &cancelled).unwrap();
        assert!(dups_c.cancelled);
        assert!(dups_c.groups.is_empty());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn bounded_disk_usage_pool_caps_cpu_threads() {
        let count = disk_usage_worker_count();
        assert!((1..=4).contains(&count), "expected 1..=4 workers, got {count}");
        if let Some(pool) = bounded_pool() {
            assert_eq!(pool.current_num_threads(), count);
        }
    }
}
