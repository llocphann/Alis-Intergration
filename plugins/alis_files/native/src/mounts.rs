use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use std::collections::{BTreeSet, HashMap, HashSet};
use std::fs;
use std::os::unix::fs::{FileTypeExt, MetadataExt};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriveItem {
    pub name: String,
    pub mount_point: Option<PathBuf>,
    pub icon_name: String,
    pub can_eject: bool,
    pub can_power_off: bool,
    pub is_removable: bool,
    pub is_mounted: bool,
    pub total_bytes: u64,
    pub used_bytes: u64,
    pub block_device: Option<String>,
    pub fs_type: Option<String>,
    pub uuid: Option<String>,
    pub read_only: bool,
    pub can_check: bool,
    pub can_repair: bool,
    pub check_unavailable_reason: Option<String>,
    pub repair_unavailable_reason: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PartitionInfo {
    pub object_path: String,
    pub block_device: String,
    pub label: String,
    pub uuid: String,
    pub fs_type: String,
    pub size_bytes: u64,
    pub read_only: bool,
    pub has_child_partitions: bool,
    pub has_partition_table: bool,
    pub has_holders: bool,
    pub is_active_swap: bool,
    pub mount_points: Vec<PathBuf>,
    pub sibling_mount_points: Vec<PathBuf>,
    pub can_repair: bool,
    pub missing_repair_tool: String,
    pub can_check: bool,
    pub missing_check_tool: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FilesystemCheckResult {
    pub consistent: bool,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProcMountInfo {
    pub mount_point: PathBuf,
    pub source: String,
    pub fs_type: String,
    pub dev_major_minor: Option<(u32, u32)>,
}

impl DriveItem {
    pub fn usage_fraction(&self) -> f64 {
        if self.total_bytes == 0 {
            0.0
        } else {
            (self.used_bytes as f64 / self.total_bytes as f64).clamp(0.0, 1.0)
        }
    }
}

/// Process-wide per-device concurrency guard so two operations (`mount`, `unmount`,
/// `safely_remove`, `check`, `repair`) can never race on the same canonical block device
/// or non-block mount point.
struct DeviceOpGuard {
    devices: Vec<String>,
}

fn active_device_ops() -> &'static Mutex<HashSet<String>> {
    static ACTIVE: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();
    ACTIVE.get_or_init(|| Mutex::new(HashSet::new()))
}

impl DeviceOpGuard {
    fn acquire_many<I, S>(devs: I) -> Result<Self, String>
    where
        I: IntoIterator<Item = S>,
        S: AsRef<str>,
    {
        let ordered: BTreeSet<String> = devs
            .into_iter()
            .map(|d| canonical_dev(d.as_ref()))
            .filter(|s| !s.is_empty())
            .collect();
        let mut guard = active_device_ops()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        for dev in &ordered {
            if guard.contains(dev) {
                return Err(format!("Another drive operation is already in progress on {dev}"));
            }
        }
        for dev in &ordered {
            guard.insert(dev.clone());
        }
        Ok(Self {
            devices: ordered.into_iter().collect(),
        })
    }

    fn acquire(dev: &str) -> Result<Self, String> {
        Self::acquire_many([dev])
    }
}

impl Drop for DeviceOpGuard {
    fn drop(&mut self) {
        let mut guard = active_device_ops()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        for dev in &self.devices {
            guard.remove(dev);
        }
    }
}

fn normalize_mount_path(path: &Path) -> PathBuf {
    let s = path.to_string_lossy();
    if s == "/" {
        return PathBuf::from("/");
    }
    let trimmed = s.trim_end_matches('/');
    if trimmed.is_empty() {
        PathBuf::from("/")
    } else {
        PathBuf::from(trimmed)
    }
}

fn unescape_mountinfo_field(raw: &str) -> String {
    raw.replace("\\040", " ")
        .replace("\\011", "\t")
        .replace("\\012", "\n")
        .replace("\\134", "\\")
}

fn parse_major_minor(raw: &str) -> Option<(u32, u32)> {
    let (maj, min) = raw.split_once(':')?;
    Some((maj.parse::<u32>().ok()?, min.parse::<u32>().ok()?))
}

/// Extract Linux `(major, minor)` from `stat.st_rdev` matching `<sys/sysmacros.h>`.
pub(crate) fn linux_dev_major_minor(rdev: u64) -> (u32, u32) {
    let major = (((rdev >> 8) & 0xfff) | ((rdev >> 32) & !0xfff)) as u32;
    let minor = ((rdev & 0xff) | ((rdev >> 12) & !0xff)) as u32;
    (major, minor)
}

fn device_major_minor(dev_path: &str) -> Option<(u32, u32)> {
    if !dev_path.starts_with("/dev/") {
        return None;
    }
    let meta = fs::metadata(dev_path).ok()?;
    if !meta.file_type().is_block_device() {
        return None;
    }
    let mm = linux_dev_major_minor(meta.rdev());
    (mm.0 != 0).then_some(mm)
}

/// Match a `/proc/self/mountinfo` entry to a canonical block device either by canonical source
/// path OR by kernel `major:minor` (catches stale symlinks and alternate `/dev` aliases while
/// ignoring anonymous `0:XX` devices used by FUSE/btrfs/tmpfs).
pub(crate) fn proc_mount_matches_dev(
    pm: &ProcMountInfo,
    canon_dev: &str,
    dev_mm: Option<(u32, u32)>,
) -> bool {
    if pm.source.starts_with("/dev/") && canonical_dev(&pm.source) == canon_dev {
        return true;
    }
    if let (Some((maj, min)), Some((pm_maj, pm_min))) = (dev_mm, pm.dev_major_minor)
        && maj != 0
        && maj == pm_maj
        && min == pm_min
    {
        return true;
    }
    false
}

/// Parse `/proc/self/mountinfo` entries, splitting around `" - "` so variable optional fields
/// never shift filesystem type or block source columns.
pub fn parse_mountinfo(raw: &str) -> Vec<ProcMountInfo> {
    let mut out = Vec::new();
    for line in raw.lines() {
        let Some((left, right)) = line.split_once(" - ") else {
            continue;
        };
        let left_parts: Vec<&str> = left.split_whitespace().collect();
        let right_parts: Vec<&str> = right.split_whitespace().collect();
        if left_parts.len() < 5 || right_parts.len() < 2 {
            continue;
        }
        let dev_major_minor = parse_major_minor(left_parts[2]);
        let mp = normalize_mount_path(Path::new(&unescape_mountinfo_field(left_parts[4])));
        let fs_type = unescape_mountinfo_field(right_parts[0]);
        let source = unescape_mountinfo_field(right_parts[1]);
        out.push(ProcMountInfo {
            mount_point: mp,
            source,
            fs_type,
            dev_major_minor,
        });
    }
    out
}

pub(crate) fn parse_proc_swaps(raw: &str) -> Vec<String> {
    raw.lines()
        .skip(1)
        .filter_map(|line| line.split_whitespace().next())
        .filter(|s| !s.is_empty())
        .map(unescape_mountinfo_field)
        .collect()
}

fn is_device_in_proc_swaps_checked(canon_dev: &str) -> Result<bool, String> {
    let raw = fs::read_to_string("/proc/swaps")
        .map_err(|e| format!("Failed reading /proc/swaps to verify device is not active swap: {e}"))?;
    let target_mm = device_major_minor(canon_dev);
    for entry in parse_proc_swaps(&raw) {
        if entry.starts_with("/dev/") {
            if canonical_dev(&entry) == canon_dev {
                return Ok(true);
            }
            if let (Some(tmm), Some(emm)) = (target_mm, device_major_minor(&entry))
                && tmm == emm
            {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

pub(crate) fn canonical_dev(dev: &str) -> String {
    if dev.starts_with("/dev/") {
        fs::canonicalize(dev)
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_else(|_| dev.to_string())
    } else {
        dev.to_string()
    }
}

/// Returns `true` for per-mount GVfs FUSE directories like `/run/user/1000/gvfs/sftp:host=...`.
/// The parent `/run/user/1000/gvfs` itself returns `false`.
pub(crate) fn is_gvfs_user_mount(mp: &Path) -> bool {
    let s = mp.to_string_lossy();
    let trimmed = s.trim_end_matches('/');
    let Some(rest) = trimmed.strip_prefix("/run/user/") else {
        return false;
    };
    let Some((uid, after_uid)) = rest.split_once("/gvfs/") else {
        return false;
    };
    !uid.is_empty() && uid.bytes().all(|b| b.is_ascii_digit()) && !after_uid.is_empty()
}

pub(crate) fn is_user_media_mount(mp: &Path) -> bool {
    let s = mp.to_string_lossy();
    let trimmed = s.trim_end_matches('/');
    if let Some(rest) = trimmed.strip_prefix("/run/media/") {
        // Require `/run/media/<user>/<label>` (not `/run/media/<user>` itself).
        let mut parts = rest.split('/').filter(|p| !p.is_empty());
        return parts.next().is_some() && parts.next().is_some();
    }
    if let Some(rest) = trimmed.strip_prefix("/media/") {
        return !rest.is_empty();
    }
    if let Some(rest) = trimmed.strip_prefix("/mnt/") {
        return !rest.is_empty();
    }
    false
}

pub(crate) fn is_virtual_mount_fs(fs_type: &str) -> bool {
    matches!(
        fs_type,
        "autofs"
            | "tmpfs"
            | "devtmpfs"
            | "proc"
            | "sysfs"
            | "overlay"
            | "squashfs"
            | "nsfs"
            | "cgroup"
            | "cgroup2"
            | "rpc_pipefs"
            | "securityfs"
            | "debugfs"
            | "tracefs"
            | "pstore"
            | "bpf"
            | "mqueue"
            | "hugetlbfs"
            | "fusectl"
            | "configfs"
            | "fuse.portal"
            | "fuse.gvfsd-fuse"
            | "ramfs"
            | "efivarfs"
    )
}

fn pick_preferred_mount<'a>(
    existing: Option<&'a PathBuf>,
    candidate: &'a PathBuf,
) -> &'a PathBuf {
    match existing {
        Some(prev) if is_user_media_mount(prev) => prev,
        Some(prev) if !is_user_media_mount(candidate) => prev,
        _ => candidate,
    }
}

/// Returns `true` if `/sys/class/block/<kname>/holders` is non-empty (device backs LUKS/DM/LVM/RAID).
fn block_device_has_holders(canon_dev: &str) -> bool {
    let Some(kname) = Path::new(canon_dev).file_name().and_then(|n| n.to_str()) else {
        return false;
    };
    if kname.is_empty() {
        return false;
    }
    let holders_dir = Path::new("/sys/class/block").join(kname).join("holders");
    fs::read_dir(holders_dir)
        .map(|mut it| it.any(|entry| entry.is_ok()))
        .unwrap_or(false)
}

/// Filesystems whose automated `UDisks2.Filesystem.Repair` backend is unsafe or inappropriate.
/// Btrfs upstream explicitly warns that `btrfs check --repair` (executed by libblockdev-fs
/// for `UDisks2.Filesystem.Repair`) is dangerous and can fatally damage recoverable volumes.
pub(crate) fn is_repair_unsafe_fs(fs_type: &str) -> bool {
    let low = fs_type.to_ascii_lowercase();
    matches!(
        low.as_str(),
        "btrfs" | "zfs" | "zfs_member" | "linux_raid_member" | "lvm2_member" | "crypto_luks" | "swap"
    )
}

pub(crate) fn evaluate_fs_capabilities(
    fs_type: &str,
    read_only: bool,
    udisks_check: (bool, String),
    udisks_repair: (bool, String),
) -> (bool, Option<String>, bool, Option<String>) {
    let upper = fs_type.to_uppercase();
    let (can_check, check_reason) = if udisks_check.0 {
        (true, None)
    } else if !udisks_check.1.is_empty() {
        (
            false,
            Some(format!(
                "Cannot check {upper} filesystem: install '{}' first",
                udisks_check.1
            )),
        )
    } else {
        (
            false,
            Some(format!("Filesystem check is not supported for {upper} filesystems")),
        )
    };

    let (can_repair, repair_reason) = if read_only {
        (
            false,
            Some("Partition is read-only and cannot be repaired".to_string()),
        )
    } else if fs_type.eq_ignore_ascii_case("btrfs") {
        (
            false,
            Some(
                "Automatic repair is disabled for Btrfs because 'btrfs check --repair' can cause irreversible data loss. Use Check Filesystem (read-only) or btrfs rescue tools manually."
                    .to_string(),
            ),
        )
    } else if is_repair_unsafe_fs(fs_type) {
        (
            false,
            Some(format!(
                "Automatic repair is disabled for {upper} volumes to prevent data loss."
            )),
        )
    } else if udisks_repair.0 {
        (true, None)
    } else if !udisks_repair.1.is_empty() {
        (
            false,
            Some(format!(
                "Cannot repair {upper} filesystem: install '{}' first",
                udisks_repair.1
            )),
        )
    } else {
        (
            false,
            Some(format!("Repair is not supported for {upper} filesystems")),
        )
    };

    (can_check, check_reason, can_repair, repair_reason)
}

#[cfg(test)]
pub(crate) fn reconcile_drives(
    mounted_inputs: Vec<DriveItem>,
    unmounted_inputs: Vec<DriveItem>,
    proc_mounts: &[ProcMountInfo],
    space_fn: impl Fn(&Path) -> (u64, u64),
    is_dir_fn: impl Fn(&Path) -> bool,
) -> Vec<DriveItem> {
    let empty_excl = HashSet::new();
    reconcile_drives_with_exclusions(
        mounted_inputs,
        unmounted_inputs,
        proc_mounts,
        &empty_excl,
        space_fn,
        is_dir_fn,
    )
}

pub(crate) fn reconcile_drives_with_exclusions(
    mounted_inputs: Vec<DriveItem>,
    unmounted_inputs: Vec<DriveItem>,
    proc_mounts: &[ProcMountInfo],
    excluded_devs: &HashSet<String>,
    space_fn: impl Fn(&Path) -> (u64, u64),
    is_dir_fn: impl Fn(&Path) -> bool,
) -> Vec<DriveItem> {
    let mut mounted_paths: HashSet<PathBuf> = HashSet::with_capacity(proc_mounts.len());
    let mut path_to_fs_type: HashMap<PathBuf, String> = HashMap::with_capacity(proc_mounts.len());
    let mut dev_to_mount: HashMap<String, PathBuf> = HashMap::new();
    let mut mm_to_mount: HashMap<(u32, u32), PathBuf> = HashMap::new();
    let mut path_to_dev: HashMap<PathBuf, String> = HashMap::new();
    let mut protected_devs: HashSet<String> = HashSet::new();
    let mut protected_mms: HashSet<(u32, u32)> = HashSet::new();

    for pm in proc_mounts {
        let norm_mp = normalize_mount_path(&pm.mount_point);
        mounted_paths.insert(norm_mp.clone());
        path_to_fs_type.insert(norm_mp.clone(), pm.fs_type.clone());
        let is_prot = is_protected_system_mount(&norm_mp);
        if let Some((maj, min)) = pm.dev_major_minor
            && maj != 0
        {
            if is_prot {
                protected_mms.insert((maj, min));
            } else {
                let next = match mm_to_mount.get(&(maj, min)) {
                    Some(prev) => pick_preferred_mount(Some(prev), &norm_mp).clone(),
                    None => norm_mp.clone(),
                };
                mm_to_mount.insert((maj, min), next);
            }
        }
        if pm.source.starts_with("/dev/") {
            let dev = canonical_dev(&pm.source);
            if is_prot {
                protected_devs.insert(dev);
                continue;
            }
            path_to_dev.insert(norm_mp.clone(), dev.clone());
            let next = match dev_to_mount.get(&dev) {
                Some(prev) => pick_preferred_mount(Some(prev), &norm_mp).clone(),
                None => norm_mp,
            };
            dev_to_mount.insert(dev, next);
        }
    }

    let is_dev_protected_or_excluded = |canon: &str| -> bool {
        if protected_devs.contains(canon) || excluded_devs.contains(canon) {
            return true;
        }
        if let Some(mm) = device_major_minor(canon)
            && protected_mms.contains(&mm)
        {
            return true;
        }
        false
    };

    let mut items = Vec::new();
    let mut seen_paths: HashSet<PathBuf> = HashSet::new();
    let mut seen_devs: HashSet<String> = HashSet::new();
    let mut seen_btrfs_uuids: HashSet<String> = HashSet::new();

    // Pass 1: Mounted drives (filter out protected mounts, virtual filesystems, and stale entries).
    for mut d in mounted_inputs {
        let Some(raw_mp) = d.mount_point.clone() else {
            continue;
        };
        let mp = normalize_mount_path(&raw_mp);
        d.mount_point = Some(mp.clone());
        if is_protected_system_mount(&mp) {
            continue;
        }
        let gvfs_ok = d.block_device.is_none() && is_gvfs_user_mount(&mp) && is_dir_fn(&mp);
        if !proc_mounts.is_empty() && !mounted_paths.contains(&mp) && !gvfs_ok {
            continue;
        }
        if !gvfs_ok
            && path_to_fs_type
                .get(&mp)
                .is_some_and(|ft| is_virtual_mount_fs(ft))
        {
            continue;
        }
        if d.block_device.is_none()
            && let Some(dev) = path_to_dev.get(&mp)
        {
            d.block_device = Some(dev.clone());
        }
        let canon = d.block_device.as_deref().map(canonical_dev);
        if let Some(ref c) = canon
            && (is_dev_protected_or_excluded(c) || seen_devs.contains(c))
        {
            continue;
        }
        if d.fs_type.as_deref().is_some_and(|f| f.eq_ignore_ascii_case("btrfs"))
            && let Some(ref u) = d.uuid
            && !u.is_empty()
            && !seen_btrfs_uuids.insert(u.clone())
        {
            continue;
        }
        if !seen_paths.insert(mp) {
            continue;
        }
        if let Some(c) = canon {
            d.block_device = Some(c.clone());
            seen_devs.insert(c);
        }
        items.push(d);
    }

    // Pass 2: Unmounted volumes (promote to mounted if active in live mountinfo).
    for mut v in unmounted_inputs {
        let Some(ref raw_dev) = v.block_device else {
            continue;
        };
        let canon = canonical_dev(raw_dev);
        if is_dev_protected_or_excluded(&canon) || seen_devs.contains(&canon) {
            continue;
        }
        if v.fs_type.as_deref().is_some_and(|f| f.eq_ignore_ascii_case("btrfs"))
            && let Some(ref u) = v.uuid
            && !u.is_empty()
            && !seen_btrfs_uuids.insert(u.clone())
        {
            continue;
        }
        v.block_device = Some(canon.clone());
        let active_mp = dev_to_mount.get(&canon).or_else(|| {
            device_major_minor(&canon).and_then(|mm| mm_to_mount.get(&mm))
        });
        if let Some(mp) = active_mp {
            if is_protected_system_mount(mp) || !seen_paths.insert(mp.clone()) {
                seen_devs.insert(canon);
                continue;
            }
            seen_devs.insert(canon);
            let (tot, used) = space_fn(mp);
            v.mount_point = Some(mp.clone());
            v.is_mounted = true;
            v.can_eject = true;
            v.total_bytes = tot;
            v.used_bytes = used;
            items.push(v);
        } else {
            seen_devs.insert(canon);
            items.push(v);
        }
    }

    // Pass 3: Supplement real user media mounts under /run/media/*, /media/*, /mnt/*
    // that were mounted outside UDisks2 (e.g. CLI mount / NFS / CIFS).
    for pm in proc_mounts {
        let norm_mp = normalize_mount_path(&pm.mount_point);
        if is_virtual_mount_fs(&pm.fs_type)
            || !is_user_media_mount(&norm_mp)
            || is_protected_system_mount(&norm_mp)
            || !is_dir_fn(&norm_mp)
        {
            continue;
        }
        if seen_paths.contains(&norm_mp) {
            continue;
        }
        if let Some((maj, min)) = pm.dev_major_minor
            && maj != 0
            && protected_mms.contains(&(maj, min))
        {
            continue;
        }
        let dev_opt = if pm.source.starts_with("/dev/") {
            let c = canonical_dev(&pm.source);
            if is_dev_protected_or_excluded(&c)
                || seen_devs.contains(&c)
                || block_device_has_holders(&c)
            {
                continue;
            }
            seen_devs.insert(c.clone());
            Some(c)
        } else {
            None
        };
        seen_paths.insert(norm_mp.clone());
        let (tot, used) = space_fn(&norm_mp);
        let name = norm_mp
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| norm_mp.to_string_lossy().to_string());
        items.push(DriveItem {
            name,
            mount_point: Some(norm_mp),
            icon_name: "drive-removable-media".into(),
            can_eject: true,
            can_power_off: false,
            is_removable: true,
            is_mounted: true,
            total_bytes: tot,
            used_bytes: used,
            block_device: dev_opt,
            fs_type: None,
            uuid: None,
            read_only: false,
            can_check: false,
            can_repair: false,
            check_unavailable_reason: None,
            repair_unavailable_reason: None,
        });
    }

    items.sort_by(|a, b| {
        b.is_removable
            .cmp(&a.is_removable)
            .then_with(|| b.is_mounted.cmp(&a.is_mounted))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            .then_with(|| a.block_device.cmp(&b.block_device))
    });
    items
}

/// Returns `true` if a GIO `unix-device` identifier points to a local kernel block device
/// managed by UDisks2 (NOT a USB bus character node like `/dev/bus/usb/001/005` used by MTP/gphoto2).
pub(crate) fn is_local_block_device_id(dev: &str) -> bool {
    if !dev.starts_with("/dev/") || dev.starts_with("/dev/bus/") {
        return false;
    }
    if let Ok(meta) = fs::metadata(dev) {
        return meta.file_type().is_block_device();
    }
    true
}

/// Collect ONLY non-block GVfs / remote mounts (MTP, PTP/gphoto2, AFC, SFTP, SMB, WebDAV, etc.)
/// from `gio::VolumeMonitor`. Must be called on the thread running `glib::MainContext::default()`.
pub fn collect_non_block_gio_mounts() -> Vec<DriveItem> {
    let monitor = gio::VolumeMonitor::get();
    let mut out = Vec::new();
    for mount in monitor.mounts() {
        if mount.is_shadowed() {
            continue;
        }
        let root = mount.root();
        let Some(raw_path) = root.path() else {
            continue;
        };
        let path = normalize_mount_path(&raw_path);
        if is_protected_system_mount(&path) {
            continue;
        }
        let is_gvfs = root
            .uri_scheme()
            .is_some_and(|scheme| !scheme.eq_ignore_ascii_case("file"))
            || is_gvfs_user_mount(&path);
        let volume = mount.volume();
        let unix_dev = volume
            .as_ref()
            .and_then(|v| v.identifier(gio::VOLUME_IDENTIFIER_KIND_UNIX_DEVICE))
            .map(|s| s.to_string());
        // Skip local block-backed mounts — UDisks2 is authoritative for all local block devices.
        // Keep GVfs mounts (MTP/gphoto2/SFTP/SMB) even when unix-device is `/dev/bus/usb/...`.
        if !is_gvfs && unix_dev.as_deref().is_some_and(is_local_block_device_id) {
            continue;
        }
        let name = mount.name().to_string();
        let can_eject = mount.can_eject() || mount.can_unmount();
        let is_removable = volume
            .as_ref()
            .and_then(|v| v.drive())
            .map(|d| d.is_removable() || d.is_media_removable())
            .unwrap_or(can_eject);
        let icon_name = if is_removable {
            "drive-removable-media"
        } else {
            "folder-remote"
        }
        .to_string();
        let (total_bytes, used_bytes) = filesystem_space(&path);
        out.push(DriveItem {
            name,
            mount_point: Some(path),
            icon_name,
            can_eject,
            can_power_off: false,
            is_removable,
            is_mounted: true,
            total_bytes,
            used_bytes,
            block_device: None,
            fs_type: None,
            uuid: None,
            read_only: false,
            can_check: false,
            can_repair: false,
            check_unavailable_reason: None,
            repair_unavailable_reason: None,
        });
    }
    out
}

/// Fallback enumeration via `gio::VolumeMonitor` used ONLY when `org.freedesktop.UDisks2`
/// is completely unreachable. Verifies block device paths still exist on disk so vanished
/// devices can never become ghost duplicates.
fn collect_gio_fallback_drives() -> (Vec<DriveItem>, Vec<DriveItem>) {
    let monitor = gio::VolumeMonitor::get();
    let mut mounts_out = Vec::new();
    let mut volumes_out = Vec::new();

    for mount in monitor.mounts() {
        if mount.is_shadowed() {
            continue;
        }
        let root = mount.root();
        let Some(raw_path) = root.path() else {
            continue;
        };
        let path = normalize_mount_path(&raw_path);
        if is_protected_system_mount(&path) {
            continue;
        }
        let name = mount.name().to_string();
        let can_eject = mount.can_eject() || mount.can_unmount();
        let volume = mount.volume();
        let is_removable = volume
            .as_ref()
            .and_then(|v| v.drive())
            .map(|d| d.is_removable() || d.is_media_removable())
            .unwrap_or(can_eject);
        let block_device = volume
            .as_ref()
            .and_then(|v| v.identifier(gio::VOLUME_IDENTIFIER_KIND_UNIX_DEVICE))
            .map(|s| s.to_string())
            .filter(|d| is_local_block_device_id(d));
        if let Some(ref dev) = block_device
            && !Path::new(dev).exists()
        {
            continue;
        }
        let icon_name = if is_removable {
            "drive-removable-media"
        } else {
            "drive-harddisk"
        }
        .to_string();
        let (total_bytes, used_bytes) = filesystem_space(&path);
        mounts_out.push(DriveItem {
            name,
            mount_point: Some(path),
            icon_name,
            can_eject,
            can_power_off: false,
            is_removable,
            is_mounted: true,
            total_bytes,
            used_bytes,
            block_device,
            fs_type: None,
            uuid: None,
            read_only: false,
            can_check: false,
            can_repair: false,
            check_unavailable_reason: None,
            repair_unavailable_reason: None,
        });
    }

    for volume in monitor.volumes() {
        if volume.get_mount().is_some() || !volume.can_mount() {
            continue;
        }
        let Some(block_device) = volume
            .identifier(gio::VOLUME_IDENTIFIER_KIND_UNIX_DEVICE)
            .map(|s| s.to_string())
            .filter(|d| is_local_block_device_id(d))
        else {
            continue;
        };
        if !Path::new(&block_device).exists() {
            continue;
        }
        let name = volume.name().to_string();
        let is_removable = volume
            .drive()
            .map(|d| d.is_removable() || d.is_media_removable())
            .unwrap_or(true);
        let icon_name = if is_removable {
            "drive-removable-media"
        } else {
            "drive-harddisk"
        }
        .to_string();
        volumes_out.push(DriveItem {
            name,
            mount_point: None,
            icon_name,
            can_eject: false,
            can_power_off: false,
            is_removable,
            is_mounted: false,
            total_bytes: 0,
            used_bytes: 0,
            block_device: Some(block_device),
            fs_type: None,
            uuid: None,
            read_only: false,
            can_check: false,
            can_repair: false,
            check_unavailable_reason: None,
            repair_unavailable_reason: None,
        });
    }

    (mounts_out, volumes_out)
}

/// Thread-safe drive enumeration: queries live `org.freedesktop.UDisks2` directly for all
/// block devices (never mixing stale cached block volumes from `gio::VolumeMonitor`),
/// supplements with caller-supplied non-block GVfs mounts, and reconciles against live
/// `/proc/self/mountinfo`.
pub fn list_drives_with_non_block_mounts(
    non_block_mounts: Vec<DriveItem>,
    allow_gio_fallback: bool,
) -> Vec<DriveItem> {
    let proc_mounts = fs::read_to_string("/proc/self/mountinfo")
        .map(|raw| parse_mountinfo(&raw))
        .unwrap_or_default();

    let (mut mounts_out, volumes_out, excluded_devs) = match list_udisks_drives(&proc_mounts) {
        Some((udisks_mounted, udisks_unmounted, excluded)) => {
            let mut m = udisks_mounted;
            for extra in non_block_mounts {
                if extra.block_device.is_none() {
                    m.push(extra);
                }
            }
            (m, udisks_unmounted, excluded)
        }
        None if allow_gio_fallback => {
            let (m, v) = collect_gio_fallback_drives();
            (m, v, HashSet::new())
        }
        None => (non_block_mounts, Vec::new(), HashSet::new()),
    };

    // Strip any stray non-block input that resolved to a block mount already covered.
    mounts_out.retain(|d| d.mount_point.is_some());

    let mut items = reconcile_drives_with_exclusions(
        mounts_out,
        volumes_out,
        &proc_mounts,
        &excluded_devs,
        filesystem_space,
        |p| p.is_dir(),
    );
    enrich_drives_from_udisks(&mut items);
    items
}

/// Enumerate live block filesystems directly from `org.freedesktop.UDisks2`, supplemented
/// by non-block GVfs mounts from `gio::VolumeMonitor` (for GTK main-thread callers).
#[allow(dead_code)]
pub fn list_drives() -> Vec<DriveItem> {
    list_drives_with_non_block_mounts(collect_non_block_gio_mounts(), true)
}

/// Mount an unmounted block device via UDisks2 D-Bus (`org.freedesktop.UDisks2.Filesystem.Mount`),
/// matching Nautilus / Thunar / Dolphin: single Polkit prompt, graceful `AlreadyMounted` handling,
/// and CLI fallback ONLY if UDisks2 D-Bus itself is unreachable.
pub fn mount_volume(block_device: &str) -> Result<PathBuf, String> {
    let canon = canonical_dev(block_device);
    let _guard = DeviceOpGuard::acquire(&canon)?;

    if !Path::new(&canon).exists() {
        return Err(format!("Drive {block_device} is no longer connected"));
    }

    // If already mounted in live /proc/self/mountinfo, return the existing mount point directly.
    if let Some(existing) = find_live_mount_point(&canon) {
        if is_protected_system_mount(&existing) {
            return Err(format!(
                "{canon} is a protected system partition at {}",
                existing.display()
            ));
        }
        return Ok(existing);
    }

    if let Ok(bus) = udisks_system_bus() {
        let obj_path = resolve_udisks_object_path(&bus, &canon)?;
        let params = udisks_empty_options_param();
        let reply_ty = glib::VariantTy::new("(s)").map_err(|e| e.to_string())?;
        match bus.call_sync(
            Some(UDISKS2_BUS_NAME),
            &obj_path,
            UDISKS2_FS_IFACE,
            "Mount",
            Some(&params),
            Some(reply_ty),
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        ) {
            Ok(res) => {
                if let Some(mp) = res.child_value(0).get::<String>()
                    && !mp.is_empty()
                {
                    return Ok(normalize_mount_path(Path::new(&mp)));
                }
                if let Some(mp) = find_live_mount_point(&canon) {
                    return Ok(mp);
                }
                return Err(format!("Mounted {canon} but could not determine mount point"));
            }
            Err(e) => {
                let raw = e.to_string();
                if raw.contains("AlreadyMounted")
                    && let Some(mp) = find_live_mount_point(&canon)
                {
                    return Ok(mp);
                }
                return Err(format_udisks_error(&raw));
            }
        }
    }

    // Fallback ONLY when system D-Bus / UDisks2 is unavailable.
    if let Ok(out) = Command::new("udisksctl")
        .args(["mount", "-b", &canon])
        .output()
        && out.status.success()
    {
        let stdout = String::from_utf8_lossy(&out.stdout);
        if let Some(mp) = parse_udisksctl_mount_output(&stdout) {
            return Ok(mp);
        }
        if let Some(mp) = find_live_mount_point(&canon) {
            return Ok(mp);
        }
    }

    let out = Command::new("gio")
        .args(["mount", "-d", &canon])
        .output()
        .map_err(|e| format!("Failed invoking gio mount: {e}"))?;
    if out.status.success()
        && let Some(mp) = find_live_mount_point(&canon)
    {
        return Ok(mp);
    }
    let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
    Err(if stderr.is_empty() {
        format!("Could not mount {canon}")
    } else {
        format_udisks_error(&stderr)
    })
}

pub(crate) fn parse_udisksctl_mount_output(stdout: &str) -> Option<PathBuf> {
    // Typical output: "Mounted /dev/sdb1 at /run/media/user/USB_DRIVE."
    let idx = stdout.find(" at ")?;
    let trimmed = stdout[idx + 4..].trim();
    let rest = trimmed.strip_suffix('.').unwrap_or(trimmed);
    if rest.starts_with('/') {
        Some(PathBuf::from(rest))
    } else {
        None
    }
}

fn find_live_mount_point(canon_dev: &str) -> Option<PathBuf> {
    let raw = fs::read_to_string("/proc/self/mountinfo").ok()?;
    let dev_mm = device_major_minor(canon_dev);
    let mut best: Option<PathBuf> = None;
    for pm in parse_mountinfo(&raw) {
        if proc_mount_matches_dev(&pm, canon_dev, dev_mm) {
            best = Some(pick_preferred_mount(best.as_ref(), &pm.mount_point).clone());
        }
    }
    best
}

fn collect_proc_mounts_for_dev_checked(canon_dev: &str) -> Result<Vec<PathBuf>, String> {
    let raw = fs::read_to_string("/proc/self/mountinfo")
        .map_err(|e| format!("Failed reading /proc/self/mountinfo to verify mounts: {e}"))?;
    let dev_mm = device_major_minor(canon_dev);
    let mut out = Vec::new();
    for pm in parse_mountinfo(&raw) {
        if proc_mount_matches_dev(&pm, canon_dev, dev_mm) && !out.contains(&pm.mount_point) {
            out.push(pm.mount_point);
        }
    }
    Ok(out)
}

/// Cleanly unmount a mounted filesystem WITHOUT powering off the underlying USB drive,
/// so multi-partition / multi-LUN devices (e.g. Sony Walkman + SD_CARD) keep sibling volumes
/// intact and users can remount without physically unplugging the cable.
pub fn unmount_volume(mount_point: &Path, block_device: Option<&str>) -> Result<String, String> {
    let norm_mp = normalize_mount_path(mount_point);
    if is_protected_system_mount(&norm_mp) {
        return Err(format!(
            "Cannot unmount protected system partition at {}",
            norm_mp.display()
        ));
    }

    let dev_opt = block_device.map(str::trim).filter(|s| !s.is_empty());
    let lock_key = dev_opt
        .map(canonical_dev)
        .unwrap_or_else(|| norm_mp.to_string_lossy().to_string());
    let _guard = DeviceOpGuard::acquire(&lock_key)?;

    if let Some(dev) = dev_opt {
        let canon = canonical_dev(dev);
        for mp in collect_proc_mounts_for_dev_checked(&canon)? {
            if is_protected_system_mount(&mp) {
                return Err(format!(
                    "Cannot unmount protected system partition at {}",
                    mp.display()
                ));
            }
        }

        if let Ok(bus) = udisks_system_bus()
            && let Ok(obj_path) = resolve_udisks_object_path(&bus, &canon)
        {
            let params = udisks_empty_options_param();
            match bus.call_sync(
                Some(UDISKS2_BUS_NAME),
                &obj_path,
                UDISKS2_FS_IFACE,
                "Unmount",
                Some(&params),
                None,
                gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
                i32::MAX,
                gio::Cancellable::NONE,
            ) {
                Ok(_) => return Ok(format!("Unmounted {}", norm_mp.display())),
                Err(e) => {
                    let raw = e.to_string();
                    if raw.contains("NotMounted") {
                        if collect_proc_mounts_for_dev_checked(&canon)?.is_empty() {
                            return Ok(format!("Unmounted {}", norm_mp.display()));
                        }
                    } else if !raw.contains("UnknownObject") && !raw.contains("No such interface") {
                        return Err(format_udisks_error(&raw));
                    }
                }
            }
        }
    }

    // Non-block GVfs mounts (MTP/SFTP/SMB/NFS/CIFS) or non-UDisks2 fallback.
    let out = Command::new("gio")
        .args(["mount", "-u"])
        .arg(&norm_mp)
        .output()
        .map_err(|e| format!("Failed to invoke gio mount: {e}"))?;
    if out.status.success() {
        return Ok(format!("Unmounted {}", norm_mp.display()));
    }
    let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
    Err(if stderr.is_empty() {
        "Drive is currently in use; close open files or apps using it and try again".into()
    } else {
        format_udisks_error(&stderr)
    })
}

/// Safely remove a removable drive: cleanly unmounts ALL mounted partitions on that physical
/// drive (including multi-LUN siblings sharing UDisks2 `Drive.SiblingId`), verifies no mounts
/// remain, and then invokes `UDisks2.Drive.PowerOff` (or `Drive.Eject` for optical media).
pub fn safely_remove_drive(
    block_device: &str,
    display_name: Option<&str>,
) -> Result<String, String> {
    let canon = canonical_dev(block_device);
    if !Path::new(&canon).exists() {
        return Err(format!("Drive {block_device} is no longer connected"));
    }
    let bus = udisks_system_bus()?;
    let target_obj = resolve_udisks_object_path(&bus, &canon)?;
    let target_blk = udisks_get_all_props(&bus, &target_obj, UDISKS2_BLOCK_IFACE)?;
    let drive_path = target_blk
        .lookup_value("Drive", None)
        .and_then(|v| v.str().map(str::to_string))
        .unwrap_or_default();
    if drive_path.is_empty() || drive_path == "/" {
        return Err(format!("{canon} is not backed by a removable physical drive"));
    }

    let drive_props = udisks_get_all_props(&bus, &drive_path, UDISKS2_DRIVE_IFACE)?;
    let can_power_off = drive_props
        .lookup::<bool>("CanPowerOff")
        .ok()
        .flatten()
        .unwrap_or(false);
    let ejectable = drive_props
        .lookup::<bool>("Ejectable")
        .ok()
        .flatten()
        .unwrap_or(false);
    let removable = drive_props
        .lookup::<bool>("Removable")
        .ok()
        .flatten()
        .unwrap_or(false)
        || drive_props
            .lookup::<bool>("MediaRemovable")
            .ok()
            .flatten()
            .unwrap_or(false)
        || drive_props
            .lookup::<String>("ConnectionBus")
            .ok()
            .flatten()
            .is_some_and(|b| b == "usb" || b == "sdio");

    if !removable || (!can_power_off && !ejectable) {
        return Err("This drive does not support safe power-off; use Unmount instead".into());
    }

    let sibling_id = drive_props
        .lookup::<String>("SiblingId")
        .ok()
        .flatten()
        .unwrap_or_default();

    // Discover all block filesystems belonging to this drive or its physical USB siblings.
    let reply_ty = glib::VariantTy::new("(a{oa{sa{sv}}})").map_err(|e| e.to_string())?;
    let managed = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            UDISKS2_ROOT_PATH,
            DBUS_OBJECT_MANAGER_IFACE,
            "GetManagedObjects",
            None,
            Some(reply_ty),
            gio::DBusCallFlags::NONE,
            5_000,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;

    let objs = managed.child_value(0);
    let mut related_drives: HashSet<String> = HashSet::new();
    related_drives.insert(drive_path.clone());

    if !sibling_id.is_empty() {
        for entry in objs.iter() {
            let Some(obj_path) = entry.child_value(0).str().map(str::to_string) else {
                continue;
            };
            let ifaces = entry.child_value(1);
            for iface_kv in ifaces.iter() {
                if iface_kv.child_value(0).str() == Some(UDISKS2_DRIVE_IFACE) {
                    let props_v = iface_kv.child_value(1);
                    let dict = glib::VariantDict::new(Some(&props_v));
                    if dict
                        .lookup::<String>("SiblingId")
                        .ok()
                        .flatten()
                        .as_deref()
                        == Some(sibling_id.as_str())
                    {
                        related_drives.insert(obj_path.clone());
                    }
                }
            }
        }
    }

    // Gather all filesystem objects on related drives that have active mounts.
    let mut fs_to_unmount: Vec<(String, String, Vec<PathBuf>)> = Vec::new();
    let mut lock_devs: Vec<String> = vec![canon.clone()];
    for entry in objs.iter() {
        let Some(obj_path) = entry.child_value(0).str().map(str::to_string) else {
            continue;
        };
        let ifaces = entry.child_value(1);
        let mut blk_dict: Option<glib::VariantDict> = None;
        let mut fs_dict: Option<glib::VariantDict> = None;
        for iface_kv in ifaces.iter() {
            let iface_v = iface_kv.child_value(0);
            let props_v = iface_kv.child_value(1);
            if iface_v.str() == Some(UDISKS2_BLOCK_IFACE) {
                blk_dict = Some(glib::VariantDict::new(Some(&props_v)));
            } else if iface_v.str() == Some(UDISKS2_FS_IFACE) {
                fs_dict = Some(glib::VariantDict::new(Some(&props_v)));
            }
        }
        let (Some(blk), Some(fsp)) = (blk_dict, fs_dict) else {
            continue;
        };
        let dpath = blk
            .lookup_value("Drive", None)
            .and_then(|v| v.str().map(str::to_string))
            .unwrap_or_default();
        if !related_drives.contains(&dpath) {
            continue;
        }
        let dev = blk
            .lookup_value("PreferredDevice", None)
            .and_then(|v| decode_nul_byte_array(&v))
            .or_else(|| {
                blk.lookup_value("Device", None)
                    .and_then(|v| decode_nul_byte_array(&v))
            })
            .map(|d| canonical_dev(&d))
            .unwrap_or_default();
        if !dev.is_empty() {
            lock_devs.push(dev.clone());
        }
        let mut mps = extract_udisks_mount_points(&fsp);
        if !dev.is_empty() {
            for pmp in collect_proc_mounts_for_dev_checked(&dev)? {
                if !mps.contains(&pmp) {
                    mps.push(pmp);
                }
            }
        }
        for mp in &mps {
            if is_protected_system_mount(mp) {
                return Err(format!(
                    "Cannot safely remove drive containing protected system mount {}",
                    mp.display()
                ));
            }
        }
        if !mps.is_empty() {
            fs_to_unmount.push((obj_path, dev, mps));
        }
    }

    let _guard = DeviceOpGuard::acquire_many(&lock_devs)?;

    // Unmount every mounted volume on the physical device first (never forced).
    for (fs_obj, fs_dev, _) in &fs_to_unmount {
        unmount_udisks_object_completely(&bus, fs_obj, fs_dev)?;
    }

    let params = udisks_empty_options_param();
    if can_power_off {
        if let Err(e) = bus.call_sync(
            Some(UDISKS2_BUS_NAME),
            &drive_path,
            UDISKS2_DRIVE_IFACE,
            "PowerOff",
            Some(&params),
            None,
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        ) {
            let raw = e.to_string();
            if raw.contains("NotSupported") && ejectable {
                let params2 = udisks_empty_options_param();
                bus.call_sync(
                    Some(UDISKS2_BUS_NAME),
                    &drive_path,
                    UDISKS2_DRIVE_IFACE,
                    "Eject",
                    Some(&params2),
                    None,
                    gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
                    i32::MAX,
                    gio::Cancellable::NONE,
                )
                .map_err(|e2| format_udisks_error(&e2.to_string()))?;
            } else {
                return Err(format_udisks_error(&raw));
            }
        }
    } else {
        bus.call_sync(
            Some(UDISKS2_BUS_NAME),
            &drive_path,
            UDISKS2_DRIVE_IFACE,
            "Eject",
            Some(&params),
            None,
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;
    }

    let label = display_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&canon);
    Ok(format!("Safely removed {label} — you can unplug it now"))
}

/// Query filesystem total & used bytes via `gio::File::query_filesystem_info` (safe, zero unsafe libc).
pub fn filesystem_space(path: &Path) -> (u64, u64) {
    let gfile = gio::File::for_path(path);
    let attrs = format!(
        "{},{}",
        gio::FILE_ATTRIBUTE_FILESYSTEM_SIZE,
        gio::FILE_ATTRIBUTE_FILESYSTEM_FREE
    );
    let Ok(info) = gfile.query_filesystem_info(&attrs, gio::Cancellable::NONE) else {
        return (0, 0);
    };
    let total = info.attribute_uint64(gio::FILE_ATTRIBUTE_FILESYSTEM_SIZE);
    let free = info.attribute_uint64(gio::FILE_ATTRIBUTE_FILESYSTEM_FREE);
    let used = total.saturating_sub(free);
    (total, used)
}

const UDISKS2_BUS_NAME: &str = "org.freedesktop.UDisks2";
const UDISKS2_ROOT_PATH: &str = "/org/freedesktop/UDisks2";
const UDISKS2_MANAGER_PATH: &str = "/org/freedesktop/UDisks2/Manager";
const UDISKS2_MANAGER_IFACE: &str = "org.freedesktop.UDisks2.Manager";
const UDISKS2_DRIVE_IFACE: &str = "org.freedesktop.UDisks2.Drive";
const UDISKS2_BLOCK_IFACE: &str = "org.freedesktop.UDisks2.Block";
const UDISKS2_PARTITION_IFACE: &str = "org.freedesktop.UDisks2.Partition";
const UDISKS2_PART_TABLE_IFACE: &str = "org.freedesktop.UDisks2.PartitionTable";
const UDISKS2_FS_IFACE: &str = "org.freedesktop.UDisks2.Filesystem";
const DBUS_OBJECT_MANAGER_IFACE: &str = "org.freedesktop.DBus.ObjectManager";
const DBUS_PROPS_IFACE: &str = "org.freedesktop.DBus.Properties";

#[derive(Debug, Clone)]
struct UDisksDriveMeta {
    removable: bool,
    ejectable: bool,
    can_power_off: bool,
    media_available: bool,
    connection_bus: String,
    model: String,
    vendor: String,
}

impl Default for UDisksDriveMeta {
    fn default() -> Self {
        Self {
            removable: false,
            ejectable: false,
            can_power_off: false,
            media_available: true,
            connection_bus: String::new(),
            model: String::new(),
            vendor: String::new(),
        }
    }
}

fn decode_nul_byte_array(v: &glib::Variant) -> Option<String> {
    let raw = if let Ok(bytes) = v.fixed_array::<u8>() {
        bytes.to_vec()
    } else {
        v.get::<Vec<u8>>()?
    };
    let len = raw.iter().position(|&b| b == 0).unwrap_or(raw.len());
    (len > 0).then(|| String::from_utf8_lossy(&raw[..len]).to_string())
}

fn extract_udisks_mount_points(fs_props: &glib::VariantDict) -> Vec<PathBuf> {
    let mut raw_mounts: Vec<Vec<u8>> = Vec::new();
    if let Some(mp_val) = fs_props.lookup_value("MountPoints", None) {
        for item in mp_val.iter() {
            if let Ok(bytes) = item.fixed_array::<u8>() {
                raw_mounts.push(bytes.to_vec());
            } else if let Some(vec) = item.get::<Vec<u8>>() {
                raw_mounts.push(vec);
            }
        }
    }
    parse_udisks_mount_points(&raw_mounts)
}

pub(crate) fn has_gvfs_hide_option(fstab_opts: &str) -> bool {
    fstab_opts
        .split(',')
        .any(|tok| tok.trim().eq_ignore_ascii_case("x-gvfs-hide"))
}

fn block_has_gvfs_hide(blk: &glib::VariantDict) -> bool {
    let Some(cfg) = blk.lookup_value("Configuration", None) else {
        return false;
    };
    for entry in cfg.iter() {
        if entry.n_children() < 2 {
            continue;
        }
        if entry.child_value(0).str() != Some("fstab") {
            continue;
        }
        let details_v = entry.child_value(1);
        let details = glib::VariantDict::new(Some(&details_v));
        if let Some(opts) = details
            .lookup_value("opts", None)
            .and_then(|v| decode_nul_byte_array(&v))
            && has_gvfs_hide_option(&opts)
        {
            return true;
        }
    }
    false
}

#[cfg(test)]
pub(crate) fn format_udisks_drive_name(
    hint_name: &str,
    id_label: &str,
    mount_point: Option<&Path>,
    size_bytes: u64,
    block_device: &str,
) -> String {
    format_udisks_drive_name_with_meta(hint_name, id_label, mount_point, size_bytes, None, block_device)
}

pub(crate) fn format_udisks_drive_name_with_meta(
    hint_name: &str,
    id_label: &str,
    mount_point: Option<&Path>,
    size_bytes: u64,
    drive_desc: Option<&str>,
    block_device: &str,
) -> String {
    let h = hint_name.trim();
    if !h.is_empty() {
        return h.to_string();
    }
    let lbl = id_label.trim();
    if !lbl.is_empty() {
        return lbl.to_string();
    }
    if let Some(mp) = mount_point
        && let Some(base) = mp.file_name().map(|n| n.to_string_lossy().to_string())
        && !base.is_empty()
    {
        return base;
    }
    if size_bytes > 0 {
        return format!("{} Volume", crate::model::format_size(size_bytes));
    }
    if let Some(desc) = drive_desc.map(str::trim).filter(|s| !s.is_empty()) {
        return desc.to_string();
    }
    Path::new(block_device)
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| block_device.to_string())
}

fn list_udisks_drives(
    proc_mounts: &[ProcMountInfo],
) -> Option<(Vec<DriveItem>, Vec<DriveItem>, HashSet<String>)> {
    let bus = udisks_system_bus().ok()?;
    let reply_ty = glib::VariantTy::new("(a{oa{sa{sv}}})").ok()?;
    let res = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            UDISKS2_ROOT_PATH,
            DBUS_OBJECT_MANAGER_IFACE,
            "GetManagedObjects",
            None,
            Some(reply_ty),
            gio::DBusCallFlags::NONE,
            5_000,
            gio::Cancellable::NONE,
        )
        .ok()?;

    let objs = res.child_value(0);
    let mut drive_meta: HashMap<String, UDisksDriveMeta> = HashMap::new();
    let mut partitioned_whole_disk_objs: HashSet<String> = HashSet::new();
    let mut part_table_sig_objs: HashSet<String> = HashSet::new();
    let mut block_entries: Vec<(String, glib::VariantDict, glib::VariantDict)> = Vec::new();

    for entry in objs.iter() {
        let Some(obj_path) = entry.child_value(0).str().map(str::to_string) else {
            continue;
        };
        let ifaces = entry.child_value(1);
        let mut blk_dict: Option<glib::VariantDict> = None;
        let mut fs_dict: Option<glib::VariantDict> = None;

        for iface_kv in ifaces.iter() {
            let iface_v = iface_kv.child_value(0);
            let Some(iface_name) = iface_v.str() else {
                continue;
            };
            let props_v = iface_kv.child_value(1);
            let dict = glib::VariantDict::new(Some(&props_v));
            if iface_name == UDISKS2_DRIVE_IFACE {
                let removable = dict.lookup::<bool>("Removable").ok().flatten().unwrap_or(false)
                    || dict
                        .lookup::<bool>("MediaRemovable")
                        .ok()
                        .flatten()
                        .unwrap_or(false);
                let ejectable = dict
                    .lookup::<bool>("Ejectable")
                    .ok()
                    .flatten()
                    .unwrap_or(false);
                let can_power_off = dict
                    .lookup::<bool>("CanPowerOff")
                    .ok()
                    .flatten()
                    .unwrap_or(false);
                let media_available = dict
                    .lookup::<bool>("MediaAvailable")
                    .ok()
                    .flatten()
                    .unwrap_or(true);
                let connection_bus = dict
                    .lookup::<String>("ConnectionBus")
                    .ok()
                    .flatten()
                    .unwrap_or_default();
                let model = dict
                    .lookup::<String>("Model")
                    .ok()
                    .flatten()
                    .unwrap_or_default();
                let vendor = dict
                    .lookup::<String>("Vendor")
                    .ok()
                    .flatten()
                    .unwrap_or_default();
                drive_meta.insert(
                    obj_path.clone(),
                    UDisksDriveMeta {
                        removable,
                        ejectable,
                        can_power_off,
                        media_available,
                        connection_bus,
                        model,
                        vendor,
                    },
                );
            } else if iface_name == UDISKS2_PART_TABLE_IFACE {
                let has_parts = dict
                    .lookup_value("Partitions", None)
                    .is_some_and(|v| v.n_children() > 0);
                let has_type = dict
                    .lookup::<String>("Type")
                    .ok()
                    .flatten()
                    .is_some_and(|t| !t.trim().is_empty());
                if has_parts {
                    partitioned_whole_disk_objs.insert(obj_path.clone());
                } else if has_type {
                    part_table_sig_objs.insert(obj_path.clone());
                }
            } else if iface_name == UDISKS2_PARTITION_IFACE {
                if let Some(tbl) = dict
                    .lookup_value("Table", None)
                    .and_then(|v| v.str().map(str::to_string))
                    && !tbl.is_empty()
                    && tbl != "/"
                {
                    partitioned_whole_disk_objs.insert(tbl);
                }
            } else if iface_name == UDISKS2_BLOCK_IFACE {
                blk_dict = Some(dict);
            } else if iface_name == UDISKS2_FS_IFACE {
                fs_dict = Some(dict);
            }
        }

        if let (Some(b), Some(f)) = (blk_dict, fs_dict) {
            block_entries.push((obj_path, b, f));
        }
    }

    let mut live_proc_mount_paths: HashSet<PathBuf> = HashSet::with_capacity(proc_mounts.len());
    let mut proc_by_dev: HashMap<String, Vec<PathBuf>> = HashMap::new();
    let mut proc_by_mm: HashMap<(u32, u32), Vec<PathBuf>> = HashMap::new();
    for pm in proc_mounts {
        let norm_mp = normalize_mount_path(&pm.mount_point);
        live_proc_mount_paths.insert(norm_mp.clone());
        if let Some((maj, min)) = pm.dev_major_minor
            && maj != 0
        {
            proc_by_mm.entry((maj, min)).or_default().push(norm_mp.clone());
        }
        if pm.source.starts_with("/dev/") {
            let c = canonical_dev(&pm.source);
            proc_by_dev.entry(c).or_default().push(norm_mp);
        }
    }

    let collect_live_mounts = |canon: &str, fs_props: &glib::VariantDict| -> Vec<PathBuf> {
        let mut mount_points: Vec<PathBuf> = extract_udisks_mount_points(fs_props)
            .into_iter()
            .map(|p| normalize_mount_path(&p))
            // Drop lagging UDisks2 MountPoints entries no longer present in live mountinfo so
            // freshly unmounted drives immediately show as unmounted rather than vanishing.
            .filter(|mp| proc_mounts.is_empty() || live_proc_mount_paths.contains(mp))
            .collect();
        if let Some(extra_mps) = proc_by_dev.get(canon) {
            for mp in extra_mps {
                if !mount_points.contains(mp) {
                    mount_points.push(mp.clone());
                }
            }
        }
        if let Some(mm) = device_major_minor(canon)
            && let Some(extra_mps) = proc_by_mm.get(&mm)
        {
            for mp in extra_mps {
                if !mount_points.contains(mp) {
                    mount_points.push(mp.clone());
                }
            }
        }
        mount_points
    };

    // Pre-pass: record Btrfs UUIDs belonging to protected system mounts (e.g. multi-device Btrfs
    // `/` RAID where only one member appears in `/proc/self/mountinfo`) so sibling members never
    // leak as unmounted user drives.
    let mut protected_btrfs_uuids: HashSet<String> = HashSet::new();
    for (_, blk, fs_props) in &block_entries {
        let fs_type = blk
            .lookup::<String>("IdType")
            .ok()
            .flatten()
            .unwrap_or_default();
        if !fs_type.eq_ignore_ascii_case("btrfs") {
            continue;
        }
        let id_uuid = blk
            .lookup::<String>("IdUUID")
            .ok()
            .flatten()
            .unwrap_or_default();
        if id_uuid.is_empty() {
            continue;
        }
        let dev_opt = blk
            .lookup_value("PreferredDevice", None)
            .and_then(|v| decode_nul_byte_array(&v))
            .or_else(|| {
                blk.lookup_value("Device", None)
                    .and_then(|v| decode_nul_byte_array(&v))
            });
        let Some(raw_dev) = dev_opt else {
            continue;
        };
        let canon = canonical_dev(&raw_dev);
        if collect_live_mounts(&canon, fs_props)
            .iter()
            .any(|mp| is_protected_system_mount(mp))
        {
            protected_btrfs_uuids.insert(id_uuid.to_ascii_lowercase());
        }
    }

    let mut check_cache: HashMap<String, (bool, String)> = HashMap::new();
    let mut repair_cache: HashMap<String, (bool, String)> = HashMap::new();
    let mut excluded_devs: HashSet<String> = HashSet::new();
    let mut mounted = Vec::new();
    let mut unmounted = Vec::new();

    for (obj_path, blk, fs_props) in block_entries {
        let dev_opt = blk
            .lookup_value("PreferredDevice", None)
            .and_then(|v| decode_nul_byte_array(&v))
            .or_else(|| {
                blk.lookup_value("Device", None)
                    .and_then(|v| decode_nul_byte_array(&v))
            });
        let Some(raw_dev) = dev_opt else {
            continue;
        };
        let canon = canonical_dev(&raw_dev);

        if partitioned_whole_disk_objs.contains(&obj_path) {
            excluded_devs.insert(canon);
            continue;
        }
        if blk
            .lookup::<bool>("HintIgnore")
            .ok()
            .flatten()
            .unwrap_or(false)
            || block_has_gvfs_hide(&blk)
        {
            excluded_devs.insert(canon);
            continue;
        }
        let usage = blk
            .lookup::<String>("IdUsage")
            .ok()
            .flatten()
            .unwrap_or_default();
        if usage != "filesystem" {
            continue;
        }
        let size_bytes = blk.lookup::<u64>("Size").ok().flatten().unwrap_or(0);
        if size_bytes == 0 {
            continue;
        }
        if block_device_has_holders(&canon) {
            excluded_devs.insert(canon);
            continue;
        }

        let drive_path = blk
            .lookup_value("Drive", None)
            .and_then(|v| v.str().map(str::to_string))
            .unwrap_or_default();
        let meta = drive_meta.get(&drive_path);
        if meta.is_some_and(|m| !m.media_available) {
            continue;
        }

        let mount_points = collect_live_mounts(&canon, &fs_props);
        if mount_points.iter().any(|mp| is_protected_system_mount(mp)) {
            excluded_devs.insert(canon);
            continue;
        }

        let fs_type_raw = blk
            .lookup::<String>("IdType")
            .ok()
            .flatten()
            .unwrap_or_default();
        let id_uuid = blk
            .lookup::<String>("IdUUID")
            .ok()
            .flatten()
            .unwrap_or_default();
        if fs_type_raw.eq_ignore_ascii_case("btrfs")
            && !id_uuid.is_empty()
            && protected_btrfs_uuids.contains(&id_uuid.to_ascii_lowercase())
        {
            excluded_devs.insert(canon);
            continue;
        }

        let mut preferred_mp: Option<PathBuf> = None;
        for mp in &mount_points {
            preferred_mp = Some(pick_preferred_mount(preferred_mp.as_ref(), mp).clone());
        }

        let hint_system = blk
            .lookup::<bool>("HintSystem")
            .ok()
            .flatten()
            .unwrap_or(false);
        let is_removable = meta
            .map(|m| {
                m.removable
                    || m.ejectable
                    || m.connection_bus == "usb"
                    || m.connection_bus == "sdio"
            })
            .unwrap_or(!hint_system);
        let can_power_off = is_removable
            && meta.is_some_and(|m| m.can_power_off || m.ejectable);

        let hint_name = blk
            .lookup::<String>("HintName")
            .ok()
            .flatten()
            .unwrap_or_default();
        let id_label = blk
            .lookup::<String>("IdLabel")
            .ok()
            .flatten()
            .unwrap_or_default();
        let uuid = (!id_uuid.is_empty()).then_some(id_uuid);
        let read_only = blk
            .lookup::<bool>("ReadOnly")
            .ok()
            .flatten()
            .unwrap_or(false);
        let fs_type = (!fs_type_raw.is_empty()).then_some(fs_type_raw.clone());
        let has_ambiguous_part_table_sig = part_table_sig_objs.contains(&obj_path);

        let (can_check, check_unavailable_reason, mut can_repair, mut repair_unavailable_reason) =
            if let Some(ref ft) = fs_type {
                let u_chk = check_cache
                    .entry(ft.clone())
                    .or_insert_with(|| {
                        udisks_manager_capability(&bus, "CanCheck", ft)
                            .unwrap_or((false, String::new()))
                    })
                    .clone();
                let u_rep = repair_cache
                    .entry(ft.clone())
                    .or_insert_with(|| {
                        udisks_manager_capability(&bus, "CanRepair", ft)
                            .unwrap_or((false, String::new()))
                    })
                    .clone();
                evaluate_fs_capabilities(ft, read_only, u_chk, u_rep)
            } else {
                (
                    false,
                    Some("Could not determine filesystem type".into()),
                    false,
                    Some("Could not determine filesystem type".into()),
                )
            };
        if has_ambiguous_part_table_sig {
            can_repair = false;
            repair_unavailable_reason = Some(
                "Whole disk carries a partition table signature; repair is disabled to avoid corrupting partition metadata"
                    .into(),
            );
        }

        let is_mounted = preferred_mp.is_some();
        let (total_bytes, used_bytes) = if let Some(ref mp) = preferred_mp {
            filesystem_space(mp)
        } else {
            (0, 0)
        };
        let drive_desc = meta.map(|m| format!("{} {}", m.vendor.trim(), m.model.trim()));
        let name = format_udisks_drive_name_with_meta(
            &hint_name,
            &id_label,
            preferred_mp.as_deref(),
            size_bytes,
            drive_desc.as_deref(),
            &canon,
        );

        let icon_name = if is_removable {
            "drive-removable-media"
        } else {
            "drive-harddisk"
        }
        .to_string();

        let item = DriveItem {
            name,
            mount_point: preferred_mp,
            icon_name,
            can_eject: is_mounted,
            can_power_off,
            is_removable,
            is_mounted,
            total_bytes,
            used_bytes,
            block_device: Some(canon),
            fs_type,
            uuid,
            read_only,
            can_check,
            can_repair,
            check_unavailable_reason,
            repair_unavailable_reason,
        };
        if item.is_mounted {
            mounted.push(item);
        } else {
            unmounted.push(item);
        }
    }

    Some((mounted, unmounted, excluded_devs))
}

/// Subscribe to UDisks2 ObjectManager / Filesystem / Block / Drive hotplug & mount state signals.
pub fn subscribe_udisks_hotplug(
    bus: &gio::DBusConnection,
    on_change: impl Fn() + 'static,
) -> Vec<gio::SignalSubscription> {
    let cb = std::rc::Rc::new(on_change);
    let cb1 = cb.clone();
    let cb2 = cb.clone();
    let cb3 = cb.clone();
    let cb4 = cb.clone();
    let cb5 = cb;

    let s1 = bus.subscribe_to_signal(
        Some(UDISKS2_BUS_NAME),
        Some(DBUS_OBJECT_MANAGER_IFACE),
        Some("InterfacesAdded"),
        Some(UDISKS2_ROOT_PATH),
        None,
        gio::DBusSignalFlags::NONE,
        move |_| cb1(),
    );
    let s2 = bus.subscribe_to_signal(
        Some(UDISKS2_BUS_NAME),
        Some(DBUS_OBJECT_MANAGER_IFACE),
        Some("InterfacesRemoved"),
        Some(UDISKS2_ROOT_PATH),
        None,
        gio::DBusSignalFlags::NONE,
        move |_| cb2(),
    );
    let s3 = bus.subscribe_to_signal(
        Some(UDISKS2_BUS_NAME),
        Some(DBUS_PROPS_IFACE),
        Some("PropertiesChanged"),
        None,
        Some(UDISKS2_FS_IFACE),
        gio::DBusSignalFlags::NONE,
        move |_| cb3(),
    );
    let s4 = bus.subscribe_to_signal(
        Some(UDISKS2_BUS_NAME),
        Some(DBUS_PROPS_IFACE),
        Some("PropertiesChanged"),
        None,
        Some(UDISKS2_BLOCK_IFACE),
        gio::DBusSignalFlags::NONE,
        move |_| cb4(),
    );
    let s5 = bus.subscribe_to_signal(
        Some(UDISKS2_BUS_NAME),
        Some(DBUS_PROPS_IFACE),
        Some("PropertiesChanged"),
        None,
        Some(UDISKS2_DRIVE_IFACE),
        gio::DBusSignalFlags::NONE,
        move |_| cb5(),
    );
    vec![s1, s2, s3, s4, s5]
}

/// Returns `true` for core OS / system mount points that must never be exposed
/// as removable/ejectable drives, unmounted, or repaired in-place.
pub(crate) fn is_protected_system_mount(path: &Path) -> bool {
    let s = path.to_string_lossy();
    let trimmed = if s == "/" {
        "/"
    } else {
        s.trim_end_matches('/')
    };
    if matches!(
        trimmed,
        "/" | "/home"
            | "/bin"
            | "/sbin"
            | "/lib"
            | "/lib64"
            | "/boot"
            | "/efi"
            | "/usr"
            | "/var"
            | "/etc"
            | "/opt"
            | "/srv"
            | "/tmp"
            | "/root"
            | "/proc"
            | "/sys"
            | "/dev"
            | "/run"
            | "/nix"
            | "/snap"
            | "/sysroot"
            | "/ostree"
    ) {
        return true;
    }
    for prefix in [
        "/boot/",
        "/efi/",
        "/usr/",
        "/var/",
        "/etc/",
        "/opt/",
        "/srv/",
        "/tmp/",
        "/root/",
        "/proc/",
        "/sys/",
        "/dev/",
        "/nix/",
        "/snap/",
        "/sysroot/",
        "/ostree/",
    ] {
        if trimmed.starts_with(prefix) {
            return true;
        }
    }
    if trimmed.starts_with("/run/")
        && !trimmed.starts_with("/run/media/")
        && !is_gvfs_user_mount(path)
    {
        return true;
    }
    // Protect exact $HOME and any ancestor of $HOME, while allowing user data
    // partitions mounted *inside* $HOME (e.g. /home/user/Shared_Documents).
    let home = crate::config::home_dir();
    let clean_path = Path::new(trimmed);
    if home != Path::new("/") && (clean_path == home || home.starts_with(clean_path)) {
        return true;
    }
    false
}

/// Convert UDisks2 `aay` NUL-terminated byte arrays into filesystem `PathBuf`s.
pub(crate) fn parse_udisks_mount_points(raw: &[Vec<u8>]) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for entry in raw {
        let len = entry.iter().position(|&b| b == 0).unwrap_or(entry.len());
        if len == 0 {
            continue;
        }
        let s = String::from_utf8_lossy(&entry[..len]).to_string();
        if !s.is_empty() {
            out.push(PathBuf::from(s));
        }
    }
    out
}

pub(crate) fn udisks_fallback_object_path(canon_dev: &str) -> Option<String> {
    let name = Path::new(canon_dev).file_name()?.to_string_lossy();
    if name.is_empty() || !canon_dev.starts_with("/dev/") {
        return None;
    }
    let mut escaped = String::with_capacity(name.len());
    for b in name.bytes() {
        if b.is_ascii_alphanumeric() {
            escaped.push(b as char);
        } else {
            escaped.push_str(&format!("_{b:02x}"));
        }
    }
    Some(format!("/org/freedesktop/UDisks2/block_devices/{escaped}"))
}

pub(crate) fn is_windows_hibernation_error(raw: &str) -> bool {
    let low = raw.to_lowercase();
    low.contains("hibernat")
        || low.contains("fast restart")
        || low.contains("fast startup")
        || low.contains("unsafe state")
        || low.contains("metadata kept in windows cache")
}

/// Format user-facing guidance when mounting fails. Never steers the user to run `ntfsfix`
/// on a dirty/hibernated NTFS volume (since kernel `ntfs3` reports generic `"wrong fs type,
/// bad option, bad superblock"` for Windows Fast Startup / hibernation).
pub(crate) fn format_mount_error_guidance(
    dev: &str,
    err: &str,
    fs_type: Option<&str>,
    can_repair: bool,
) -> String {
    if is_windows_hibernation_error(err) {
        return err.to_string();
    }
    let low = err.to_lowercase();
    let looks_fs_error = low.contains("bad superblock")
        || low.contains("wrong fs type")
        || low.contains("dirty")
        || low.contains("unclean")
        || low.contains("corrupt")
        || low.contains("input/output");
    if !looks_fs_error {
        return err.to_string();
    }
    if fs_type.is_some_and(|f| f.eq_ignore_ascii_case("ntfs")) {
        return format!(
            "Mount failed ({dev}): NTFS volume may be marked dirty or hibernated by Windows Fast Startup. Shut down Windows completely or run Windows chkdsk; use Check Filesystem only to inspect."
        );
    }
    if can_repair && fs_type.is_none_or(|f| !is_repair_unsafe_fs(f)) {
        format!("Mount failed ({dev}): Open partition options to Check or Repair Filesystem.")
    } else {
        format!("Mount failed ({dev}): Open partition options to Check Filesystem.")
    }
}

pub(crate) fn format_udisks_error(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.contains("NotAuthorizedDismissed") || trimmed.contains("dismissed") {
        return "Authentication canceled".into();
    }
    if trimmed.contains("NotAuthorized") {
        return "Authentication required for this drive operation".into();
    }
    if trimmed.contains("DeviceBusy") || trimmed.contains("target is busy") {
        return "Partition is currently in use; close open files or apps using it and try again"
            .into();
    }
    if is_windows_hibernation_error(trimmed) {
        return "Cannot mount: Windows appears hibernated or using Fast Startup. Shut down Windows completely before mounting."
            .into();
    }
    if trimmed.contains("UnknownObject") || trimmed.contains("No such interface") {
        return "Drive is no longer connected".into();
    }
    let stripped = trimmed
        .strip_prefix("GDBus.Error:")
        .unwrap_or(trimmed)
        .trim();
    if let Some(after_iface) = stripped.strip_prefix("org.freedesktop.UDisks2.Error.")
        && let Some((_, detail)) = after_iface.split_once(':')
    {
        let clean = detail.trim();
        if !clean.is_empty() {
            return clean.to_string();
        }
    }
    if let Some(after_dbus) = stripped.strip_prefix("org.freedesktop.DBus.Error.")
        && let Some((_, detail)) = after_dbus.split_once(':')
    {
        let clean = detail.trim();
        if !clean.is_empty() {
            return clean.to_string();
        }
    }
    stripped.to_string()
}

fn udisks_system_bus() -> Result<gio::DBusConnection, String> {
    gio::bus_get_sync(gio::BusType::System, gio::Cancellable::NONE)
        .map_err(|e| format!("Failed connecting to system D-Bus for UDisks2: {e}"))
}

pub(crate) fn udisks_empty_options_param() -> glib::Variant {
    let opts = glib::VariantDict::new(None).end();
    glib::Variant::tuple_from_iter([opts])
}

pub(crate) fn udisks_resolve_device_params(canon_dev: &str) -> glib::Variant {
    let devspec = glib::VariantDict::new(None);
    devspec.insert("path", canon_dev);
    let opts = glib::VariantDict::new(None);
    glib::Variant::tuple_from_iter([devspec.end(), opts.end()])
}

fn resolve_udisks_object_path(
    bus: &gio::DBusConnection,
    block_device: &str,
) -> Result<String, String> {
    let canon = canonical_dev(block_device);
    let params = udisks_resolve_device_params(&canon);
    let reply_ty = glib::VariantTy::new("(ao)").map_err(|e| e.to_string())?;

    if let Ok(res) = bus.call_sync(
        Some(UDISKS2_BUS_NAME),
        UDISKS2_MANAGER_PATH,
        UDISKS2_MANAGER_IFACE,
        "ResolveDevice",
        Some(&params),
        Some(reply_ty),
        gio::DBusCallFlags::NONE,
        10_000,
        gio::Cancellable::NONE,
    ) && let Some(first) = res.child_value(0).iter().next()
        && let Some(obj_path) = first.str()
    {
        return Ok(obj_path.to_string());
    }

    if !Path::new(&canon).exists() {
        return Err(format!("Drive {block_device} is no longer connected"));
    }

    udisks_fallback_object_path(&canon)
        .ok_or_else(|| format!("Cannot resolve UDisks2 object path for {block_device}"))
}

fn udisks_get_all_props(
    bus: &gio::DBusConnection,
    obj_path: &str,
    iface: &str,
) -> Result<glib::VariantDict, String> {
    let reply_ty = glib::VariantTy::new("(a{sv})").map_err(|e| e.to_string())?;
    let res = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            obj_path,
            DBUS_PROPS_IFACE,
            "GetAll",
            Some(&(iface,).to_variant()),
            Some(reply_ty),
            gio::DBusCallFlags::NONE,
            5_000,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;
    let dict_variant = res.child_value(0);
    Ok(glib::VariantDict::new(Some(&dict_variant)))
}

pub(crate) fn parse_udisks_capability_variant(res: &glib::Variant) -> (bool, String) {
    // UDisks2 Manager `CanRepair` / `CanCheck` returns `out (bs) available`, which GLib wraps as `((bs))`.
    let inner = if res.type_().as_str() == "((bs))" {
        res.child_value(0)
    } else {
        res.clone()
    };
    let supported = inner.child_value(0).get::<bool>().unwrap_or(false);
    let missing_tool = inner.child_value(1).get::<String>().unwrap_or_default();
    (supported, missing_tool)
}

fn udisks_manager_capability(
    bus: &gio::DBusConnection,
    method: &str,
    fs_type: &str,
) -> Result<(bool, String), String> {
    let reply_ty = glib::VariantTy::new("((bs))").map_err(|e| e.to_string())?;
    let res = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            UDISKS2_MANAGER_PATH,
            UDISKS2_MANAGER_IFACE,
            method,
            Some(&(fs_type,).to_variant()),
            Some(reply_ty),
            gio::DBusCallFlags::NONE,
            5_000,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;
    Ok(parse_udisks_capability_variant(&res))
}

fn find_sibling_multidev_mounts(
    bus: &gio::DBusConnection,
    self_obj_path: &str,
    fs_type: &str,
    uuid: &str,
) -> Result<Vec<PathBuf>, String> {
    if uuid.is_empty() || !fs_type.eq_ignore_ascii_case("btrfs") {
        return Ok(Vec::new());
    }
    let reply_ty = glib::VariantTy::new("(a{oa{sa{sv}}})").map_err(|e| e.to_string())?;
    let managed = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            UDISKS2_ROOT_PATH,
            DBUS_OBJECT_MANAGER_IFACE,
            "GetManagedObjects",
            None,
            Some(reply_ty),
            gio::DBusCallFlags::NONE,
            5_000,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;

    let mut out = Vec::new();
    let objs = managed.child_value(0);
    for entry in objs.iter() {
        let obj_val = entry.child_value(0);
        let Some(obj_path) = obj_val.str() else {
            continue;
        };
        if obj_path == self_obj_path {
            continue;
        }
        let ifaces = entry.child_value(1);
        let mut blk_dict: Option<glib::VariantDict> = None;
        let mut fs_dict: Option<glib::VariantDict> = None;
        for iface_kv in ifaces.iter() {
            let iface_v = iface_kv.child_value(0);
            let props_v = iface_kv.child_value(1);
            if iface_v.str() == Some(UDISKS2_BLOCK_IFACE) {
                blk_dict = Some(glib::VariantDict::new(Some(&props_v)));
            } else if iface_v.str() == Some(UDISKS2_FS_IFACE) {
                fs_dict = Some(glib::VariantDict::new(Some(&props_v)));
            }
        }
        let Some(blk) = blk_dict else {
            continue;
        };
        let other_uuid = blk
            .lookup::<String>("IdUUID")
            .ok()
            .flatten()
            .unwrap_or_default();
        if !other_uuid.eq_ignore_ascii_case(uuid) {
            continue;
        }
        if let Some(ref fsp) = fs_dict {
            for mp in extract_udisks_mount_points(fsp) {
                let norm = normalize_mount_path(&mp);
                if !out.contains(&norm) {
                    out.push(norm);
                }
            }
        }
        if let Some(other_dev) = blk
            .lookup_value("PreferredDevice", None)
            .and_then(|v| decode_nul_byte_array(&v))
            .or_else(|| {
                blk.lookup_value("Device", None)
                    .and_then(|v| decode_nul_byte_array(&v))
            })
        {
            let other_canon = canonical_dev(&other_dev);
            for mp in collect_proc_mounts_for_dev_checked(&other_canon)? {
                if !out.contains(&mp) {
                    out.push(mp);
                }
            }
        }
    }
    Ok(out)
}

fn inspect_partition_with_bus(
    bus: &gio::DBusConnection,
    block_device: &str,
) -> Result<PartitionInfo, String> {
    let canon = canonical_dev(block_device);
    if !canon.starts_with("/dev/") || !Path::new(&canon).exists() {
        return Err(format!("Drive {block_device} is no longer connected"));
    }
    let obj_path = resolve_udisks_object_path(bus, &canon)?;
    let block_props = udisks_get_all_props(bus, &obj_path, UDISKS2_BLOCK_IFACE)?;

    let usage = block_props
        .lookup::<String>("IdUsage")
        .ok()
        .flatten()
        .unwrap_or_default();
    if usage != "filesystem" {
        return Err(format!("{canon} does not contain a repairable filesystem"));
    }

    let fs_type = block_props
        .lookup::<String>("IdType")
        .ok()
        .flatten()
        .unwrap_or_default();
    if fs_type.is_empty() {
        return Err(format!("Could not determine filesystem type for {canon}"));
    }
    let size_bytes = block_props.lookup::<u64>("Size").ok().flatten().unwrap_or(0);
    let label = block_props
        .lookup::<String>("IdLabel")
        .ok()
        .flatten()
        .unwrap_or_default();
    let uuid = block_props
        .lookup::<String>("IdUUID")
        .ok()
        .flatten()
        .unwrap_or_default();
    let read_only = block_props
        .lookup::<bool>("ReadOnly")
        .ok()
        .flatten()
        .unwrap_or(false);

    // Detect whether this object ALSO carries a PartitionTable (whole disk with leftover FS signature).
    let (has_child_partitions, has_partition_table) =
        udisks_get_all_props(bus, &obj_path, UDISKS2_PART_TABLE_IFACE)
            .map(|pt| {
                let has_parts = pt
                    .lookup_value("Partitions", None)
                    .is_some_and(|v| v.n_children() > 0);
                let has_type = pt
                    .lookup::<String>("Type")
                    .ok()
                    .flatten()
                    .is_some_and(|t| !t.trim().is_empty());
                (has_parts, has_parts || has_type)
            })
            .unwrap_or((false, false));
    let has_holders = block_device_has_holders(&canon);
    let is_active_swap = is_device_in_proc_swaps_checked(&canon)?;

    let fs_props = udisks_get_all_props(bus, &obj_path, UDISKS2_FS_IFACE)
        .map_err(|_| format!("{canon} does not expose org.freedesktop.UDisks2.Filesystem"))?;

    let mut mount_points: Vec<PathBuf> = extract_udisks_mount_points(&fs_props)
        .into_iter()
        .map(|p| normalize_mount_path(&p))
        .collect();
    for pmp in collect_proc_mounts_for_dev_checked(&canon)? {
        if !mount_points.contains(&pmp) {
            mount_points.push(pmp);
        }
    }
    let sibling_mount_points = find_sibling_multidev_mounts(bus, &obj_path, &fs_type, &uuid)?;

    let (can_repair, missing_repair_tool) =
        udisks_manager_capability(bus, "CanRepair", &fs_type).unwrap_or((false, String::new()));
    let (can_check, missing_check_tool) =
        udisks_manager_capability(bus, "CanCheck", &fs_type).unwrap_or((false, String::new()));

    Ok(PartitionInfo {
        object_path: obj_path,
        block_device: canon,
        label,
        uuid,
        fs_type,
        size_bytes,
        read_only,
        has_child_partitions,
        has_partition_table,
        has_holders,
        is_active_swap,
        mount_points,
        sibling_mount_points,
        can_repair,
        missing_repair_tool,
        can_check,
        missing_check_tool,
    })
}

fn enrich_drives_from_udisks(items: &mut [DriveItem]) {
    if !items
        .iter()
        .any(|d| d.block_device.is_some() && d.fs_type.is_none())
    {
        return;
    }
    let Ok(bus) = udisks_system_bus() else {
        return;
    };
    let mut check_cache: HashMap<String, (bool, String)> = HashMap::new();
    let mut repair_cache: HashMap<String, (bool, String)> = HashMap::new();
    for item in items.iter_mut() {
        if item.fs_type.is_some() {
            continue;
        }
        let Some(ref dev) = item.block_device else {
            continue;
        };
        let canon = canonical_dev(dev);
        if block_device_has_holders(&canon) {
            continue;
        }
        let Ok(obj_path) = resolve_udisks_object_path(&bus, &canon) else {
            continue;
        };
        let Ok(props) = udisks_get_all_props(&bus, &obj_path, UDISKS2_BLOCK_IFACE) else {
            continue;
        };
        let usage = props
            .lookup::<String>("IdUsage")
            .ok()
            .flatten()
            .unwrap_or_default();
        if usage != "filesystem" {
            continue;
        }
        let fs_type = props
            .lookup::<String>("IdType")
            .ok()
            .flatten()
            .unwrap_or_default();
        if fs_type.is_empty() {
            continue;
        }
        let id_uuid = props
            .lookup::<String>("IdUUID")
            .ok()
            .flatten()
            .unwrap_or_default();
        let read_only = props
            .lookup::<bool>("ReadOnly")
            .ok()
            .flatten()
            .unwrap_or(false);
        let (has_parts, has_pt) = udisks_get_all_props(&bus, &obj_path, UDISKS2_PART_TABLE_IFACE)
            .map(|pt| {
                let hp = pt
                    .lookup_value("Partitions", None)
                    .is_some_and(|v| v.n_children() > 0);
                let ht = pt
                    .lookup::<String>("Type")
                    .ok()
                    .flatten()
                    .is_some_and(|t| !t.trim().is_empty());
                (hp, hp || ht)
            })
            .unwrap_or((false, false));
        let u_chk = check_cache
            .entry(fs_type.clone())
            .or_insert_with(|| {
                udisks_manager_capability(&bus, "CanCheck", &fs_type)
                    .unwrap_or((false, String::new()))
            })
            .clone();
        let u_rep = repair_cache
            .entry(fs_type.clone())
            .or_insert_with(|| {
                udisks_manager_capability(&bus, "CanRepair", &fs_type)
                    .unwrap_or((false, String::new()))
            })
            .clone();
        let (mut can_check, mut check_reason, mut can_repair, mut repair_reason) =
            evaluate_fs_capabilities(&fs_type, read_only, u_chk, u_rep);
        if has_parts {
            can_check = false;
            check_reason = Some("Whole disk contains partitions; select an individual partition".into());
        }
        if has_pt {
            can_repair = false;
            repair_reason = Some(
                "Whole disk carries a partition table; repair is disabled to avoid corrupting partition metadata"
                    .into(),
            );
        }
        item.fs_type = Some(fs_type);
        if item.uuid.is_none() && !id_uuid.is_empty() {
            item.uuid = Some(id_uuid);
        }
        item.read_only = read_only;
        item.can_check = can_check;
        item.can_repair = can_repair;
        item.check_unavailable_reason = check_reason;
        item.repair_unavailable_reason = repair_reason;
    }
}

/// Verify that the live partition at `block_device` still matches the expected UUID and
/// filesystem type selected by the user (prevents TOCTOU wrong-disk check/repair).
/// When `require_identity` is `true` (always set for destructive `repair_filesystem`),
/// `expected_fs_type` MUST be supplied, and `expected_uuid` MUST be supplied whenever the
/// live partition carries a UUID.
pub(crate) fn verify_partition_identity(
    info: &PartitionInfo,
    expected_uuid: Option<&str>,
    expected_fs_type: Option<&str>,
    require_identity: bool,
) -> Result<(), String> {
    let clean_uuid = expected_uuid.map(str::trim).filter(|s| !s.is_empty());
    let clean_fs = expected_fs_type.map(str::trim).filter(|s| !s.is_empty());

    if require_identity {
        if clean_fs.is_none() {
            return Err(format!(
                "Refusing to repair {} without verified filesystem type identity; refresh drives and try again.",
                info.block_device
            ));
        }
        if !info.uuid.is_empty() && clean_uuid.is_none() {
            return Err(format!(
                "Refusing to repair {} without verified partition UUID identity; refresh drives and try again.",
                info.block_device
            ));
        }
    }

    if let Some(exp_uuid) = clean_uuid
        && !info.uuid.eq_ignore_ascii_case(exp_uuid)
    {
        let found = if info.uuid.is_empty() {
            "none"
        } else {
            info.uuid.as_str()
        };
        return Err(format!(
            "Partition at {} changed since selection (expected UUID {exp_uuid}, found {found}). Refresh drives and try again.",
            info.block_device
        ));
    }
    if let Some(exp_fs) = clean_fs
        && !info.fs_type.eq_ignore_ascii_case(exp_fs)
    {
        return Err(format!(
            "Filesystem at {} changed since selection (expected {exp_fs}, found {}). Refresh drives and try again.",
            info.block_device, info.fs_type
        ));
    }
    Ok(())
}

/// Pure pre-flight structural and filesystem safety checks executed BEFORE unmounting and
/// re-verified AFTER unmounting right before invoking `Check` / `Repair`.
pub(crate) fn validate_partition_preflight(
    info: &PartitionInfo,
    repair: bool,
    display_name: Option<&str>,
) -> Result<(), String> {
    let name = friendly_partition_name(info, display_name);
    let verb = if repair { "repair" } else { "check" };
    if info.has_child_partitions || (repair && info.has_partition_table) {
        return Err(format!(
            "Refusing to {verb} whole disk {} ({name}) because it contains a partition table; select an individual partition instead",
            info.block_device
        ));
    }
    if info.has_holders {
        return Err(format!(
            "Refusing to {verb} {} ({name}) because it is actively backing an encrypted, LVM, or RAID device",
            info.block_device
        ));
    }
    if info.is_active_swap {
        return Err(format!(
            "Refusing to {verb} {} ({name}) because it is currently active as swap space",
            info.block_device
        ));
    }
    for mp in info.mount_points.iter().chain(info.sibling_mount_points.iter()) {
        if is_protected_system_mount(mp) {
            return Err(format!(
                "Cannot unmount or {verb} active system partition at {}",
                mp.display()
            ));
        }
    }
    if let Some(sib_mp) = info.sibling_mount_points.first() {
        return Err(format!(
            "Refusing to {verb} {} ({name}) because another member of this multi-device filesystem is mounted at {}",
            info.block_device,
            sib_mp.display()
        ));
    }

    let (can_check, check_reason, can_repair, repair_reason) = evaluate_fs_capabilities(
        &info.fs_type,
        info.read_only,
        (info.can_check, info.missing_check_tool.clone()),
        (info.can_repair, info.missing_repair_tool.clone()),
    );
    if repair {
        if !can_repair {
            return Err(repair_reason.unwrap_or_else(|| {
                format!("Repair is not supported for {} filesystems", info.fs_type)
            }));
        }
    } else if !can_check {
        return Err(check_reason.unwrap_or_else(|| {
            format!(
                "Filesystem check is not supported for {} filesystems",
                info.fs_type
            )
        }));
    }
    Ok(())
}

fn unmount_udisks_object_completely(
    bus: &gio::DBusConnection,
    object_path: &str,
    canon_dev: &str,
) -> Result<(), String> {
    const MAX_UNMOUNT_ATTEMPTS: usize = 6;

    for _ in 0..MAX_UNMOUNT_ATTEMPTS {
        let udisks_mps = extract_udisks_mount_points(&udisks_get_all_props(
            bus,
            object_path,
            UDISKS2_FS_IFACE,
        )?);
        let proc_mps = if !canon_dev.is_empty() {
            collect_proc_mounts_for_dev_checked(canon_dev)?
        } else {
            Vec::new()
        };

        for mp in udisks_mps.iter().chain(proc_mps.iter()) {
            if is_protected_system_mount(mp) {
                return Err(format!(
                    "Cannot unmount protected system partition at {}",
                    mp.display()
                ));
            }
        }

        if udisks_mps.is_empty() && proc_mps.is_empty() {
            return Ok(());
        }

        if udisks_mps.is_empty() {
            // Mounted outside UDisks2 (e.g. second bind mount not tracked by UDisks2) — never proceed.
            let first = proc_mps[0].display();
            return Err(format!(
                "Partition {canon_dev} is still mounted at {first}; unmount it manually before retrying"
            ));
        }

        let params = udisks_empty_options_param();
        match bus.call_sync(
            Some(UDISKS2_BUS_NAME),
            object_path,
            UDISKS2_FS_IFACE,
            "Unmount",
            Some(&params),
            None,
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        ) {
            Ok(_) => {}
            Err(e) => {
                let raw = e.to_string();
                if !raw.contains("NotMounted") {
                    return Err(format_udisks_error(&raw));
                }
            }
        }

        // Wait briefly for UDisks2 MountPoints and /proc/self/mountinfo to converge.
        let deadline = Instant::now() + Duration::from_millis(500);
        loop {
            let u_left = extract_udisks_mount_points(&udisks_get_all_props(
                bus,
                object_path,
                UDISKS2_FS_IFACE,
            )?);
            let p_left = if !canon_dev.is_empty() {
                collect_proc_mounts_for_dev_checked(canon_dev)?
            } else {
                Vec::new()
            };
            if u_left.is_empty() && p_left.is_empty() {
                return Ok(());
            }
            if Instant::now() >= deadline {
                break;
            }
            std::thread::sleep(Duration::from_millis(40));
        }
    }

    // Final strict verification — NEVER run Check/Repair/PowerOff if any mount remains.
    let remaining_proc = if !canon_dev.is_empty() {
        collect_proc_mounts_for_dev_checked(canon_dev)?
    } else {
        Vec::new()
    };
    let remaining_udisks = extract_udisks_mount_points(&udisks_get_all_props(
        bus,
        object_path,
        UDISKS2_FS_IFACE,
    )?);
    if let Some(mp) = remaining_proc.first().or_else(|| remaining_udisks.first()) {
        return Err(format!(
            "Partition {canon_dev} is still mounted at {}; close open files and unmount all mount points before retrying",
            mp.display()
        ));
    }
    Ok(())
}

/// Mirror `gnome-disk-utility`'s `gdu_window_ensure_unused` with strict post-unmount
/// verification against both UDisks2 `MountPoints` and live `/proc/self/mountinfo`.
fn ensure_udisks_unused(bus: &gio::DBusConnection, info: &PartitionInfo) -> Result<(), String> {
    for mp in info.mount_points.iter().chain(info.sibling_mount_points.iter()) {
        if is_protected_system_mount(mp) {
            return Err(format!(
                "Cannot unmount or repair active system partition at {}",
                mp.display()
            ));
        }
    }
    unmount_udisks_object_completely(bus, &info.object_path, &info.block_device)
}

/// Re-verify live partition identity, size, structural guards, and completely-unmounted state
/// AFTER `ensure_udisks_unused` completes (closes post-unmount TOCTOU window where media could
/// be swapped or auto-remounted while waiting on Polkit or I/O flush).
fn reverify_after_unmount(
    bus: &gio::DBusConnection,
    canon: &str,
    before: &PartitionInfo,
    expected_uuid: Option<&str>,
    expected_fs_type: Option<&str>,
    repair: bool,
    display_name: Option<&str>,
) -> Result<PartitionInfo, String> {
    let after = inspect_partition_with_bus(bus, canon)?;
    if after.object_path != before.object_path
        || !after.uuid.eq_ignore_ascii_case(&before.uuid)
        || !after.fs_type.eq_ignore_ascii_case(&before.fs_type)
        || after.size_bytes != before.size_bytes
    {
        return Err(format!(
            "Partition at {canon} changed during unmount; {} canceled for safety. Refresh drives and try again.",
            if repair { "repair" } else { "check" }
        ));
    }
    verify_partition_identity(&after, expected_uuid, expected_fs_type, repair)?;
    validate_partition_preflight(&after, repair, display_name)?;
    if let Some(mp) = after
        .mount_points
        .first()
        .or_else(|| after.sibling_mount_points.first())
    {
        return Err(format!(
            "Partition {canon} was remounted at {} before {} could start; canceled for safety.",
            mp.display(),
            if repair { "repair" } else { "check" }
        ));
    }
    Ok(after)
}

fn friendly_partition_name<'a>(info: &'a PartitionInfo, display_name: Option<&'a str>) -> &'a str {
    display_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| (!info.label.is_empty()).then_some(info.label.as_str()))
        .unwrap_or(info.block_device.as_str())
}

/// Repair a partition filesystem using UDisks2 (`org.freedesktop.UDisks2.Filesystem.Repair`)
/// with strict safety guards: per-device concurrency lock, mandatory UUID/fs_type identity
/// verification (before AND after unmount), whole-disk/partition-table, swap, multi-device
/// sibling, and DM/LUKS/LVM/RAID holder refusal, Btrfs/ZFS repair block, read-only refusal,
/// protected system mount refusal, and fail-closed verified complete unmount.
pub fn repair_filesystem(
    block_device: &str,
    display_name: Option<&str>,
    expected_uuid: Option<&str>,
    expected_fs_type: Option<&str>,
) -> Result<String, String> {
    let canon = canonical_dev(block_device);
    let _guard = DeviceOpGuard::acquire(&canon)?;

    let bus = udisks_system_bus()?;
    let info = inspect_partition_with_bus(&bus, &canon)?;
    verify_partition_identity(&info, expected_uuid, expected_fs_type, true)?;
    validate_partition_preflight(&info, true, display_name)?;

    ensure_udisks_unused(&bus, &info)?;
    let verified = reverify_after_unmount(
        &bus,
        &canon,
        &info,
        expected_uuid,
        expected_fs_type,
        true,
        display_name,
    )?;

    let params = udisks_empty_options_param();
    let reply_ty = glib::VariantTy::new("(b)").map_err(|e| e.to_string())?;
    let res = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            &verified.object_path,
            UDISKS2_FS_IFACE,
            "Repair",
            Some(&params),
            Some(reply_ty),
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;

    let ok = res.child_value(0).get::<bool>().unwrap_or(false);
    let name = friendly_partition_name(&verified, display_name);
    if ok {
        Ok(format!(
            "Repaired {} filesystem on {name} ({})",
            verified.fs_type.to_uppercase(),
            verified.block_device
        ))
    } else {
        Err(format!(
            "Could not repair {} filesystem on {name} ({})",
            verified.fs_type.to_uppercase(),
            verified.block_device
        ))
    }
}

/// Check a partition filesystem (read-only) using UDisks2 (`org.freedesktop.UDisks2.Filesystem.Check`)
/// with strict safety guards, fail-closed unmount verification, and post-unmount re-verification.
pub fn check_filesystem(
    block_device: &str,
    display_name: Option<&str>,
    expected_uuid: Option<&str>,
    expected_fs_type: Option<&str>,
) -> Result<FilesystemCheckResult, String> {
    let canon = canonical_dev(block_device);
    let _guard = DeviceOpGuard::acquire(&canon)?;

    let bus = udisks_system_bus()?;
    let info = inspect_partition_with_bus(&bus, &canon)?;
    verify_partition_identity(&info, expected_uuid, expected_fs_type, false)?;
    validate_partition_preflight(&info, false, display_name)?;

    ensure_udisks_unused(&bus, &info)?;
    let verified = reverify_after_unmount(
        &bus,
        &canon,
        &info,
        expected_uuid,
        expected_fs_type,
        false,
        display_name,
    )?;

    let params = udisks_empty_options_param();
    let reply_ty = glib::VariantTy::new("(b)").map_err(|e| e.to_string())?;
    let res = bus
        .call_sync(
            Some(UDISKS2_BUS_NAME),
            &verified.object_path,
            UDISKS2_FS_IFACE,
            "Check",
            Some(&params),
            Some(reply_ty),
            gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION,
            i32::MAX,
            gio::Cancellable::NONE,
        )
        .map_err(|e| format_udisks_error(&e.to_string()))?;

    let consistent = res.child_value(0).get::<bool>().unwrap_or(false);
    let name = friendly_partition_name(&verified, display_name);
    let message = if consistent {
        format!(
            "{} filesystem on {name} is clean (no errors found)",
            verified.fs_type.to_uppercase()
        )
    } else if verified.fs_type.eq_ignore_ascii_case("ntfs") {
        format!(
            "NTFS filesystem on {name} has errors or is marked dirty — shut down Windows completely and run Windows chkdsk; use Repair Filesystem (ntfsfix) only if Windows is not hibernated"
        )
    } else if is_repair_unsafe_fs(&verified.fs_type) {
        format!(
            "{} filesystem on {name} reported errors — inspect carefully with {} rescue tools before repairing",
            verified.fs_type.to_uppercase(),
            verified.fs_type
        )
    } else {
        format!(
            "{} filesystem on {name} has errors — choose Repair Filesystem to fix",
            verified.fs_type.to_uppercase()
        )
    };
    Ok(FilesystemCheckResult {
        consistent,
        message,
    })
}

pub fn validate_network_uri(uri: &str) -> Result<String, String> {
    const ALLOWED_SCHEMES: &[&str] = &[
        "sftp://",
        "smb://",
        "dav://",
        "davs://",
        "ftp://",
        "ftps://",
        "nfs://",
    ];
    let trimmed = uri.trim();
    if trimmed.is_empty() {
        return Err("Enter a network server URL (e.g. sftp://user@host/path)".into());
    }
    if trimmed.starts_with('-') || trimmed.chars().any(|c| c.is_control() || c.is_whitespace()) {
        return Err("Network URI contains invalid characters or whitespace".into());
    }
    let lower = trimmed.to_ascii_lowercase();
    let Some(scheme) = ALLOWED_SCHEMES.iter().find(|s| lower.starts_with(**s)) else {
        return Err(
            "Unsupported server protocol. Use sftp://, smb://, dav://, davs://, ftp://, ftps://, or nfs://".into(),
        );
    };
    let rest = &trimmed[scheme.len()..];
    if rest.is_empty() || rest.starts_with('/') {
        return Err("Missing server hostname in URI".into());
    }
    Ok(trimmed.to_owned())
}

fn find_gvfs_mount_for_uri(uri: &str) -> Option<PathBuf> {
    if let Ok(out) = Command::new("gio")
        .stdin(std::process::Stdio::null())
        .args(["info", "-a", "standard::target-uri", "--", uri])
        .output()
        && out.status.success()
    {
        let stdout = String::from_utf8_lossy(&out.stdout);
        for line in stdout.lines() {
            let trimmed = line.trim();
            if let Some((_, val)) = trimmed.split_once("local path:") {
                let p = PathBuf::from(val.trim());
                if p.exists() {
                    return Some(p);
                }
            }
        }
    }
    let gvfs_root = std::env::var_os("XDG_RUNTIME_DIR")
        .map(|d| PathBuf::from(d).join("gvfs"))
        .filter(|d| d.is_dir())?;
    let host_part = uri
        .split_once("://")
        .map(|(_, r)| r)
        .unwrap_or("")
        .split('/')
        .next()
        .unwrap_or("")
        .rsplit('@')
        .next()
        .unwrap_or("")
        .split(':')
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    let scheme_part = uri.split("://").next().unwrap_or("").to_ascii_lowercase();
    if let Ok(entries) = fs::read_dir(&gvfs_root) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_dir() {
                continue;
            }
            let name = p
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            if !scheme_part.is_empty()
                && !host_part.is_empty()
                && name.contains(&scheme_part)
                && name.contains(&host_part)
            {
                return Some(p);
            }
        }
    }
    None
}

pub fn mount_network_uri(uri: &str) -> Result<PathBuf, String> {
    let clean = validate_network_uri(uri)?;
    let out = Command::new("gio")
        .stdin(std::process::Stdio::null())
        .args(["mount", "--", &clean])
        .output()
        .map_err(|e| format!("Failed invoking gio mount: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
        if !stderr.to_ascii_lowercase().contains("already mounted") {
            return Err(if stderr.is_empty() {
                format!("Could not mount {clean}")
            } else {
                stderr
            });
        }
    }
    find_gvfs_mount_for_uri(&clean)
        .ok_or_else(|| format!("Mounted {clean}, but could not locate GVfs folder in runtime directory"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_drive(name: &str, dev: Option<&str>, mp: Option<&str>) -> DriveItem {
        DriveItem {
            name: name.into(),
            mount_point: mp.map(PathBuf::from),
            icon_name: "drive-removable-media".into(),
            can_eject: mp.is_some(),
            can_power_off: false,
            is_removable: true,
            is_mounted: mp.is_some(),
            total_bytes: 0,
            used_bytes: 0,
            block_device: dev.map(str::to_string),
            fs_type: None,
            uuid: None,
            read_only: false,
            can_check: false,
            can_repair: false,
            check_unavailable_reason: None,
            repair_unavailable_reason: None,
        }
    }

    fn sample_partition(fs_type: &str) -> PartitionInfo {
        PartitionInfo {
            object_path: "/org/freedesktop/UDisks2/block_devices/sdb1".into(),
            block_device: "/dev/sdb1".into(),
            label: "DATA".into(),
            uuid: "ABCD-1234".into(),
            fs_type: fs_type.into(),
            size_bytes: 64_000_000_000,
            read_only: false,
            has_child_partitions: false,
            has_partition_table: false,
            has_holders: false,
            is_active_swap: false,
            mount_points: Vec::new(),
            sibling_mount_points: Vec::new(),
            can_repair: true,
            missing_repair_tool: String::new(),
            can_check: true,
            missing_check_tool: String::new(),
        }
    }

    #[test]
    fn parses_udisksctl_mount_output() {
        assert_eq!(
            parse_udisksctl_mount_output("Mounted /dev/sdb1 at /run/media/user/My USB.\n"),
            Some(PathBuf::from("/run/media/user/My USB"))
        );
        // Preserves intentional dots in volume labels while stripping only the single trailing period.
        assert_eq!(
            parse_udisksctl_mount_output("Mounted /dev/sdb1 at /run/media/user/v1.0..\n"),
            Some(PathBuf::from("/run/media/user/v1.0."))
        );
        assert_eq!(parse_udisksctl_mount_output("Error mounting"), None);
    }

    #[test]
    fn parse_mountinfo_handles_spaces_optional_fields_and_major_minor() {
        let raw = "\
27 1 259:2 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p2 rw\n\
812 27 0:54 / /run/media/llocphann/Windows\\04011 rw,nosuid,nodev,relatime shared:42 master:9 - fuseblk /dev/nvme0n1p3 rw\n\
900 27 8:17 / /mnt/alias rw,relatime shared:55 - ext4 /dev/disk/by-label/STALE_LINK rw\n";
        let parsed = parse_mountinfo(raw);
        assert_eq!(parsed.len(), 3);
        assert_eq!(parsed[0].mount_point, PathBuf::from("/"));
        assert_eq!(parsed[0].source, "/dev/nvme0n1p2");
        assert_eq!(parsed[0].dev_major_minor, Some((259, 2)));
        assert_eq!(
            parsed[1].mount_point,
            PathBuf::from("/run/media/llocphann/Windows 11")
        );
        assert_eq!(parsed[1].fs_type, "fuseblk");
        assert_eq!(parsed[1].source, "/dev/nvme0n1p3");
        assert_eq!(parsed[1].dev_major_minor, Some((0, 54)));

        // Stale symlink matches by kernel major:minor, while anon 0:54 never spuriously matches.
        assert!(proc_mount_matches_dev(&parsed[2], "/dev/sdb1", Some((8, 17))));
        assert!(!proc_mount_matches_dev(&parsed[1], "/dev/sdb1", Some((0, 54))));
        assert!(proc_mount_matches_dev(&parsed[1], "/dev/nvme0n1p3", Some((259, 3))));
    }

    #[test]
    fn parses_proc_swaps_and_gvfs_hide_and_block_ids() {
        let swaps = "\
Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n\
/dev/nvme0n1p6                          partition\t8388604\t\t0\t\t-2\n\
/swap\\040file                           file\t\t4194300\t\t0\t\t-3\n";
        assert_eq!(
            parse_proc_swaps(swaps),
            vec!["/dev/nvme0n1p6".to_string(), "/swap file".to_string()]
        );

        assert!(has_gvfs_hide_option("defaults,noauto,x-gvfs-hide"));
        assert!(has_gvfs_hide_option("x-gvfs-hide"));
        assert!(!has_gvfs_hide_option("defaults,x-gvfs-show,nofail"));

        // MTP/gphoto2 USB bus character nodes MUST NOT be mistaken for local block devices.
        assert!(!is_local_block_device_id("/dev/bus/usb/001/005"));
        assert!(is_local_block_device_id("/dev/nonexistent-block-dev"));
        assert!(!is_local_block_device_id("mtp://Google_Pixel"));
    }

    #[test]
    fn reconcile_promotes_stale_unmounted_volume_without_duplicating() {
        let proc_mounts = vec![ProcMountInfo {
            mount_point: PathBuf::from("/run/media/llocphann/Windows_11"),
            source: "/dev/nvme0n1p3".into(),
            fs_type: "fuseblk".into(),
            dev_major_minor: Some((0, 60)),
        }];
        let mut stale_vol = sample_drive("Windows_11", Some("/dev/nvme0n1p3"), None);
        stale_vol.is_removable = false;
        stale_vol.icon_name = "drive-harddisk".into();

        let out = reconcile_drives(
            Vec::new(),
            vec![stale_vol],
            &proc_mounts,
            |_| (500_000, 100_000),
            |_| true,
        );
        assert_eq!(out.len(), 1);
        assert!(out[0].is_mounted);
        assert!(out[0].can_eject);
        assert_eq!(out[0].name, "Windows_11");
        assert_eq!(
            out[0].mount_point,
            Some(PathBuf::from("/run/media/llocphann/Windows_11"))
        );
        assert_eq!(out[0].block_device.as_deref(), Some("/dev/nvme0n1p3"));
        assert_eq!(out[0].total_bytes, 500_000);
        assert_eq!(out[0].used_bytes, 100_000);
    }

    #[test]
    fn reconcile_drops_stale_mounts_blocks_protected_bind_mounts_virtual_fs_and_excluded_devs() {
        let proc_mounts = vec![
            ProcMountInfo {
                mount_point: PathBuf::from("/"),
                source: "/dev/nvme0n1p3".into(),
                fs_type: "ext4".into(),
                dev_major_minor: Some((259, 3)),
            },
            // Root device bind-mounted into /mnt must NEVER appear as a removable/ejectable drive.
            ProcMountInfo {
                mount_point: PathBuf::from("/mnt/root-bind"),
                source: "/dev/nvme0n1p3".into(),
                fs_type: "ext4".into(),
                dev_major_minor: Some((259, 3)),
            },
            // Virtual tmpfs/autofs under /mnt or /run/media/<user> must be ignored even in Pass 1.
            ProcMountInfo {
                mount_point: PathBuf::from("/mnt/scratch"),
                source: "tmpfs".into(),
                fs_type: "tmpfs".into(),
                dev_major_minor: Some((0, 70)),
            },
            ProcMountInfo {
                mount_point: PathBuf::from("/run/media/llocphann"),
                source: "tmpfs".into(),
                fs_type: "tmpfs".into(),
                dev_major_minor: Some((0, 71)),
            },
            // HintIgnore / x-gvfs-hide device mounted under /mnt must NOT be resurrected by Pass 3.
            ProcMountInfo {
                mount_point: PathBuf::from("/mnt/recovery"),
                source: "/dev/sda9".into(),
                fs_type: "ntfs3".into(),
                dev_major_minor: Some((8, 9)),
            },
            ProcMountInfo {
                mount_point: PathBuf::from("/run/media/llocphann/USB"),
                source: "/dev/sda1".into(),
                fs_type: "vfat".into(),
                dev_major_minor: Some((8, 1)),
            },
        ];
        let stale_old_mount = sample_drive("Gone", Some("/dev/sdb1"), Some("/run/media/llocphann/Gone"));
        let virtual_gio_mount = sample_drive("Scratch", None, Some("/mnt/scratch"));
        let valid_mount = sample_drive("USB", Some("/dev/sda1"), Some("/run/media/llocphann/USB/"));
        let gvfs_mtp = sample_drive(
            "Pixel Phone",
            None,
            Some("/run/user/1000/gvfs/mtp:host=Google_Pixel"),
        );

        let mut excluded = HashSet::new();
        excluded.insert("/dev/sda9".to_string());

        let out = reconcile_drives_with_exclusions(
            vec![stale_old_mount, virtual_gio_mount, valid_mount, gvfs_mtp],
            Vec::new(),
            &proc_mounts,
            &excluded,
            |_| (200, 50),
            |_| true,
        );
        assert_eq!(out.len(), 2);
        assert_eq!(out[0].name, "Pixel Phone");
        assert_eq!(out[1].name, "USB");
        assert_eq!(
            out[1].mount_point,
            Some(PathBuf::from("/run/media/llocphann/USB"))
        );
    }

    #[test]
    fn reconcile_deduplicates_multidevice_btrfs_by_uuid() {
        let mut d1 = sample_drive("BtrfsPool", Some("/dev/sda1"), Some("/mnt/pool"));
        d1.fs_type = Some("btrfs".into());
        d1.uuid = Some("1111-2222".into());
        let mut d2 = sample_drive("BtrfsPool", Some("/dev/sdb1"), None);
        d2.fs_type = Some("btrfs".into());
        d2.uuid = Some("1111-2222".into());

        let proc_mounts = vec![ProcMountInfo {
            mount_point: PathBuf::from("/mnt/pool"),
            source: "/dev/sda1".into(),
            fs_type: "btrfs".into(),
            dev_major_minor: Some((0, 44)),
        }];
        let out = reconcile_drives(vec![d1], vec![d2], &proc_mounts, |_| (1000, 100), |_| true);
        assert_eq!(out.len(), 1);
        assert!(out[0].is_mounted);
        assert_eq!(out[0].block_device.as_deref(), Some("/dev/sda1"));
    }

    #[test]
    fn protects_critical_system_mounts_while_allowing_user_data_and_gvfs_mounts() {
        assert!(is_protected_system_mount(Path::new("/")));
        assert!(is_protected_system_mount(Path::new("/boot")));
        assert!(is_protected_system_mount(Path::new("/boot/efi/")));
        assert!(is_protected_system_mount(Path::new("/home/")));
        assert!(is_protected_system_mount(Path::new("/var/log")));
        assert!(is_protected_system_mount(Path::new("/usr/local")));
        assert!(is_protected_system_mount(Path::new("/opt/apps")));
        assert!(is_protected_system_mount(Path::new("/tmp")));
        assert!(is_protected_system_mount(Path::new("/nix/store")));
        assert!(is_protected_system_mount(Path::new("/snap/core/12")));
        assert!(is_protected_system_mount(Path::new("/run/lock")));
        assert!(is_protected_system_mount(Path::new("/run/user/1000")));
        assert!(is_protected_system_mount(Path::new("/run/user/1000/gvfs")));
        assert!(is_protected_system_mount(&crate::config::home_dir()));

        assert!(!is_protected_system_mount(Path::new("/run/media/user/Windows_11")));
        assert!(!is_protected_system_mount(Path::new("/mnt/data")));
        assert!(!is_protected_system_mount(Path::new("/media/usb")));
        assert!(!is_protected_system_mount(Path::new(
            "/run/user/1000/gvfs/sftp:host=nas"
        )));
        let inside_home = crate::config::home_dir().join("Shared_Documents");
        assert!(!is_protected_system_mount(&inside_home));

        assert!(is_user_media_mount(Path::new("/run/media/user/SD_CARD")));
        assert!(!is_user_media_mount(Path::new("/run/media/user")));
        assert!(is_user_media_mount(Path::new("/mnt/backup")));
        assert!(!is_user_media_mount(Path::new("/mnt")));
    }

    #[test]
    fn parses_udisks_metadata_and_formats_errors_and_mount_guidance() {
        let raw_mounts = vec![
            b"/run/media/llocphann/Windows_11\0".to_vec(),
            b"\0".to_vec(),
            b"/mnt/usb".to_vec(),
        ];
        assert_eq!(
            parse_udisks_mount_points(&raw_mounts),
            vec![
                PathBuf::from("/run/media/llocphann/Windows_11"),
                PathBuf::from("/mnt/usb"),
            ]
        );
        assert_eq!(
            udisks_fallback_object_path("/dev/nvme0n1p2").as_deref(),
            Some("/org/freedesktop/UDisks2/block_devices/nvme0n1p2")
        );
        assert_eq!(
            udisks_fallback_object_path("/dev/dm-0").as_deref(),
            Some("/org/freedesktop/UDisks2/block_devices/dm_2d0")
        );
        assert_eq!(udisks_fallback_object_path("not-a-dev"), None);

        assert_eq!(
            format_udisks_error(
                "GDBus.Error:org.freedesktop.UDisks2.Error.NotAuthorizedDismissed: dismissed"
            ),
            "Authentication canceled"
        );
        assert!(
            format_udisks_error(
                "GDBus.Error:org.freedesktop.UDisks2.Error.Failed: Error mounting /dev/nvme0n1p2: Metadata kept in Windows cache, refused to mount"
            )
            .contains("Fast Startup")
        );
        assert_eq!(
            format_udisks_error(
                "GDBus.Error:org.freedesktop.UDisks2.Error.Failed: Error repairing filesystem on /dev/nvme0n1p2: exit status 1"
            ),
            "Error repairing filesystem on /dev/nvme0n1p2: exit status 1"
        );

        // ntfs3 generic superblock error MUST warn about Windows Fast Startup / chkdsk, NOT suggest Repair!
        let ntfs_msg = format_mount_error_guidance(
            "/dev/nvme0n1p2",
            "wrong fs type, bad option, bad superblock on /dev/nvme0n1p2",
            Some("ntfs"),
            true,
        );
        assert!(ntfs_msg.contains("Fast Startup") && !ntfs_msg.contains("Repair Filesystem"));

        // Btrfs must suggest Check only, NEVER Repair!
        let btrfs_msg = format_mount_error_guidance(
            "/dev/sdc1",
            "wrong fs type, bad option, bad superblock on /dev/sdc1",
            Some("btrfs"),
            false,
        );
        assert!(btrfs_msg.contains("Check Filesystem") && !btrfs_msg.contains("Repair"));

        // Standard ext4 can suggest Check or Repair.
        let ext4_msg = format_mount_error_guidance(
            "/dev/sdc1",
            "wrong fs type, bad option, bad superblock on /dev/sdc1",
            Some("ext4"),
            true,
        );
        assert!(ext4_msg.contains("Check or Repair Filesystem"));

        let wrapped = ((true, ""),).to_variant();
        assert_eq!(parse_udisks_capability_variant(&wrapped), (true, String::new()));
        let missing = ((false, "dosfsck"),).to_variant();
        assert_eq!(
            parse_udisks_capability_variant(&missing),
            (false, "dosfsck".to_string())
        );
    }

    #[test]
    fn repair_safety_guards_block_btrfs_partition_tables_holders_swap_siblings_readonly_and_identity() {
        // 1. Btrfs: Check allowed, Repair explicitly blocked!
        let (cc, cc_err, cr, cr_err) =
            evaluate_fs_capabilities("btrfs", false, (true, String::new()), (true, String::new()));
        assert!(cc && cc_err.is_none());
        assert!(!cr);
        assert!(cr_err.unwrap().contains("btrfs check --repair"));

        let btrfs_part = sample_partition("btrfs");
        assert!(validate_partition_preflight(&btrfs_part, false, Some("RootBtrfs")).is_ok());
        assert!(validate_partition_preflight(&btrfs_part, true, Some("RootBtrfs")).is_err());

        // 2. Whole disk with child partitions: BOTH check and repair refused!
        let mut pt_disk = sample_partition("exfat");
        pt_disk.has_child_partitions = true;
        pt_disk.has_partition_table = true;
        assert!(validate_partition_preflight(&pt_disk, false, None).is_err());
        assert!(validate_partition_preflight(&pt_disk, true, None).is_err());

        // 2b. Superfloppy with leftover partition table signature (0 child partitions): Check OK, Repair refused!
        let mut sig_disk = sample_partition("exfat");
        sig_disk.has_partition_table = true;
        assert!(validate_partition_preflight(&sig_disk, false, None).is_ok());
        assert!(validate_partition_preflight(&sig_disk, true, None).is_err());

        // 3. Backing device with active DM/LUKS/LVM/RAID holders: BOTH check and repair refused!
        let mut held = sample_partition("ext4");
        held.has_holders = true;
        assert!(validate_partition_preflight(&held, false, None).is_err());
        assert!(validate_partition_preflight(&held, true, None).is_err());

        // 4. Active swap: BOTH check and repair refused!
        let mut swap_dev = sample_partition("ext4");
        swap_dev.is_active_swap = true;
        assert!(validate_partition_preflight(&swap_dev, false, None).is_err());
        assert!(validate_partition_preflight(&swap_dev, true, None).is_err());

        // 5. Mounted multi-device sibling: BOTH check and repair refused!
        let mut sib = sample_partition("btrfs");
        sib.sibling_mount_points = vec![PathBuf::from("/mnt/pool")];
        assert!(validate_partition_preflight(&sib, false, None).is_err());
        assert!(validate_partition_preflight(&sib, true, None).is_err());

        // 6. Read-only partition: Check allowed, Repair refused!
        let mut ro = sample_partition("ext4");
        ro.read_only = true;
        assert!(validate_partition_preflight(&ro, false, None).is_ok());
        assert!(validate_partition_preflight(&ro, true, None).is_err());

        // 7. Protected system mount: refused!
        let mut sys = sample_partition("ext4");
        sys.mount_points = vec![PathBuf::from("/var/log")];
        assert!(validate_partition_preflight(&sys, false, None).is_err());
        assert!(validate_partition_preflight(&sys, true, None).is_err());

        // 8. Identity binding strictly requires UUID & fs_type on repair, rejects mismatches!
        let part = sample_partition("ntfs");
        assert!(verify_partition_identity(&part, Some("ABCD-1234"), Some("ntfs"), true).is_ok());
        assert!(verify_partition_identity(&part, Some("abcd-1234"), Some("NTFS"), true).is_ok());
        assert!(verify_partition_identity(&part, Some("9999-DEAD"), Some("ntfs"), true).is_err());
        assert!(verify_partition_identity(&part, Some("ABCD-1234"), Some("ext4"), true).is_err());
        // Mandatory identity on repair: empty/missing UUID or fs_type MUST be rejected!
        assert!(verify_partition_identity(&part, None, Some("ntfs"), true).is_err());
        assert!(verify_partition_identity(&part, Some(""), Some("ntfs"), true).is_err());
        assert!(verify_partition_identity(&part, Some("ABCD-1234"), None, true).is_err());
        assert!(verify_partition_identity(&part, Some("ABCD-1234"), Some(""), true).is_err());
        // Partition genuinely lacking a UUID: repair allowed when fs_type matches, rejected if UUID expected.
        let mut no_uuid_part = sample_partition("ntfs");
        no_uuid_part.uuid.clear();
        assert!(verify_partition_identity(&no_uuid_part, None, Some("ntfs"), true).is_ok());
        assert!(verify_partition_identity(&no_uuid_part, Some("ABCD-1234"), Some("ntfs"), true).is_err());
    }

    #[test]
    fn device_op_guard_blocks_concurrent_ops_on_same_device_and_releases_on_drop() {
        let g1 = DeviceOpGuard::acquire("/dev/fake-test-op-1").unwrap();
        assert!(DeviceOpGuard::acquire("/dev/fake-test-op-1").is_err());
        let g2 = DeviceOpGuard::acquire("/dev/fake-test-op-2").unwrap();
        drop(g1);
        let g3 = DeviceOpGuard::acquire("/dev/fake-test-op-1").unwrap();
        drop(g2);
        drop(g3);
    }

    #[test]
    fn udisks_drive_names_and_reconcile_preserve_metadata_and_hotplug_volumes() {
        assert_eq!(
            format_udisks_drive_name("", "WALKMAN", None, 13_000_000_000, "/dev/sda"),
            "WALKMAN"
        );
        assert_eq!(
            format_udisks_drive_name("", "", None, 128 * 1024 * 1024 * 1024, "/dev/sdb1"),
            "128 GB Volume"
        );
        assert_eq!(
            format_udisks_drive_name("", "", Some(Path::new("/run/media/u/Card")), 0, "/dev/sdc1"),
            "Card"
        );
        assert_eq!(
            format_udisks_drive_name_with_meta("", "", None, 0, Some("Sony WALKMAN"), "/dev/sda"),
            "Sony WALKMAN"
        );

        let mut walkman = sample_drive("WALKMAN", Some("/dev/sda"), None);
        walkman.fs_type = Some("vfat".into());
        let mut sd = sample_drive("SD_CARD", Some("/dev/sdb1"), None);
        sd.fs_type = Some("exfat".into());
        sd.can_repair = true;

        let out = reconcile_drives(Vec::new(), vec![walkman, sd], &[], |_| (0, 0), |_| true);
        assert_eq!(out.len(), 2);
        assert_eq!(out[0].name, "SD_CARD");
        assert_eq!(out[0].fs_type.as_deref(), Some("exfat"));
        assert!(out[0].can_repair);
        assert!(out[0].is_removable);
        assert_eq!(out[1].name, "WALKMAN");
        assert_eq!(out[1].fs_type.as_deref(), Some("vfat"));
    }

    #[test]
    fn udisks_dbus_parameter_variants_match_expected_signatures() {
        let empty_opts = udisks_empty_options_param();
        assert_eq!(empty_opts.type_().as_str(), "(a{sv})");
        let resolve_opts = udisks_resolve_device_params("/dev/nvme0n1p2");
        assert_eq!(resolve_opts.type_().as_str(), "(a{sv}a{sv})");
        if Path::new("/dev/nvme0n1p2").exists()
            && let Ok(bus) = udisks_system_bus()
        {
            let reply_ty = glib::VariantTy::new("(ao)").unwrap();
            let res = bus
                .call_sync(
                    Some(UDISKS2_BUS_NAME),
                    UDISKS2_MANAGER_PATH,
                    UDISKS2_MANAGER_IFACE,
                    "ResolveDevice",
                    Some(&resolve_opts),
                    Some(reply_ty),
                    gio::DBusCallFlags::NONE,
                    5_000,
                    gio::Cancellable::NONE,
                )
                .unwrap();
            assert!(res.child_value(0).n_children() >= 1);
        }
    }

    #[test]
    fn validates_network_mount_uris_strictly() {
        assert_eq!(
            validate_network_uri("sftp://alice@server.local/home/alice").unwrap(),
            "sftp://alice@server.local/home/alice"
        );
        assert_eq!(
            validate_network_uri("  smb://nas.local/Media  ").unwrap(),
            "smb://nas.local/Media"
        );
        assert!(validate_network_uri("").is_err());
        assert!(validate_network_uri("-o").is_err());
        assert!(validate_network_uri("file:///etc/passwd").is_err());
        assert!(validate_network_uri("http://example.com").is_err());
        assert!(validate_network_uri("sftp://").is_err());
        assert!(validate_network_uri("smb://bad host/share").is_err());
    }
}
