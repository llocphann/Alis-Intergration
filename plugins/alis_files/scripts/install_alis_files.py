#!/usr/bin/env python3
"""Build and install the native Alis Files binary, .desktop entry, icon, D-Bus FileManager1 & XDG Portal FileChooser service."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

PLUGIN_ROOT = Path(__file__).resolve().parents[1]
NATIVE_DIR = PLUGIN_ROOT / "native"
ASSETS_DIR = PLUGIN_ROOT / "assets"


def _default_bin_dir() -> Path:
    xdg_bin = os.environ.get("XDG_BIN_HOME", "").strip()
    return Path(xdg_bin).expanduser() if xdg_bin else (Path.home() / ".local" / "bin")


def _default_data_home() -> Path:
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    return Path(xdg_data).expanduser() if xdg_data else (Path.home() / ".local" / "share")


def _default_config_home() -> Path:
    xdg_cfg = os.environ.get("XDG_CONFIG_HOME", "").strip()
    return Path(xdg_cfg).expanduser() if xdg_cfg else (Path.home() / ".config")


def _default_cache_home() -> Path:
    xdg_cache = os.environ.get("XDG_CACHE_HOME", "").strip()
    return Path(xdg_cache).expanduser() if xdg_cache else (Path.home() / ".cache")


def source_fingerprint(native_dir: Path) -> str:
    h = hashlib.sha256()
    for rel_name in ("Cargo.toml", "Cargo.lock"):
        p = native_dir / rel_name
        if p.is_file():
            h.update(rel_name.encode("utf-8"))
            h.update(p.read_bytes())
    src_dir = native_dir / "src"
    if src_dir.is_dir():
        for path in sorted(src_dir.rglob("*.rs")):
            rel = path.relative_to(native_dir).as_posix()
            h.update(rel.encode("utf-8"))
            h.update(path.read_bytes())
    return h.hexdigest()


def _is_alis_managed_file(target: Path) -> bool:
    if not target.exists() or target.is_symlink():
        return False
    try:
        text = target.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return False
    return "X-Alis-Managed=true" in text or "alis-files" in text


def _reload_systemd_portal() -> None:
    if not shutil.which("systemctl"):
        return
    try:
        subprocess.run(
            ["systemctl", "--user", "daemon-reload"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=15,
            check=False,
        )
    except (subprocess.TimeoutExpired, OSError):
        pass
    try:
        subprocess.run(
            ["systemctl", "--user", "try-restart", "xdg-desktop-portal.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=15,
            check=False,
        )
    except (subprocess.TimeoutExpired, OSError):
        pass


def _niri_portal_is_enabled(conf_path: Path) -> bool:
    if not conf_path.is_file():
        return False
    in_preferred = False
    for raw in conf_path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            in_preferred = line[1:-1].strip().lower() == "preferred"
            continue
        if in_preferred and "=" in line:
            key, val = line.split("=", 1)
            if key.strip() == "org.freedesktop.impl.portal.FileChooser":
                backends = [tok.strip() for tok in val.split(";") if tok.strip()]
                return bool(backends) and backends[0] == "alis"
    return False


def _update_niri_portals_conf(conf_path: Path, *, enable: bool) -> bool:
    key_name = "org.freedesktop.impl.portal.FileChooser"
    if not conf_path.is_file():
        if not enable:
            return False
        content = (
            "[preferred]\n"
            "default = gnome;gtk\n"
            f"{key_name} = alis;gtk\n"
        )
        _atomic_write(conf_path, content.encode("utf-8"), 0o644)
        return True

    lines = conf_path.read_text(encoding="utf-8", errors="ignore").splitlines()
    out: list[str] = []
    in_preferred = False
    preferred_seen = False
    key_updated = False
    changed = False

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_preferred and enable and not key_updated:
                out.append(f"{key_name} = alis;gtk")
                key_updated = True
                changed = True
            section = stripped[1:-1].strip().lower()
            in_preferred = section == "preferred"
            if in_preferred:
                preferred_seen = True
            out.append(line)
            continue

        if in_preferred and not stripped.startswith(("#", ";")) and "=" in line:
            k, v = line.split("=", 1)
            if k.strip() == key_name:
                if enable:
                    new_line = f"{key_name} = alis;gtk"
                    if line.strip() != new_line:
                        changed = True
                    out.append(new_line)
                    key_updated = True
                    continue
                else:
                    backends = [b.strip() for b in v.split(";") if b.strip()]
                    if "alis" in backends:
                        restored = [b for b in backends if b != "alis"]
                        new_val = ";".join(restored) if restored else "gtk"
                        out.append(f"{key_name} = {new_val}")
                        changed = True
                        key_updated = True
                        continue
        out.append(line)

    if enable and not key_updated:
        if not preferred_seen:
            if out and out[-1].strip():
                out.append("")
            out.append("[preferred]")
            out.append("default = gnome;gtk")
        out.append(f"{key_name} = alis;gtk")
        changed = True

    if changed:
        _atomic_write(conf_path, ("\n".join(out) + "\n").encode("utf-8"), 0o644)
    return changed


def _cleanup_legacy_portal_override(data_home: Path, config_home: Path) -> list[str]:
    removed: list[str] = []
    dropin_dir = config_home / "systemd" / "user" / "xdg-desktop-portal.service.d"
    legacy_dropin = dropin_dir / "alis-portal.conf"
    if legacy_dropin.exists() and not legacy_dropin.is_symlink() and _is_alis_managed_file(legacy_dropin):
        legacy_dropin.unlink()
        removed.append(str(legacy_dropin))
        try:
            if dropin_dir.is_dir() and not any(dropin_dir.iterdir()):
                dropin_dir.rmdir()
        except OSError:
            pass
    legacy_dir = data_home / "alis" / "xdg-desktop-portal"
    if legacy_dir.exists():
        shutil.rmtree(legacy_dir, ignore_errors=True)
        removed.append(str(legacy_dir))
    return removed


def _install_portal_assets(
    exec_bin: str,
    data_home: Path,
    config_home: Path,
    *,
    reload_portal: bool = False,
) -> dict[str, object]:
    dbus_dir = data_home / "dbus-1" / "services"
    dbus_dir.mkdir(parents=True, exist_ok=True)

    portal_dbus_src = ASSETS_DIR / "org.freedesktop.impl.portal.desktop.alis.service"
    portal_dbus_dst = dbus_dir / "org.freedesktop.impl.portal.desktop.alis.service"
    portal_dbus_text = portal_dbus_src.read_text(encoding="utf-8").replace("@ALIS_FILES_BIN@", exec_bin)
    _atomic_write(portal_dbus_dst, portal_dbus_text.encode("utf-8"), 0o644)

    alis_portal_src = ASSETS_DIR / "alis.portal"
    alis_portal_dst = data_home / "xdg-desktop-portal" / "portals" / "alis.portal"
    _atomic_write(alis_portal_dst, alis_portal_src.read_bytes(), 0o644)

    _cleanup_legacy_portal_override(data_home, config_home)

    niri_conf = config_home / "xdg-desktop-portal" / "niri-portals.conf"
    _update_niri_portals_conf(niri_conf, enable=True)

    if reload_portal:
        _reload_systemd_portal()

    return {
        "portalDbusService": str(portal_dbus_dst),
        "portalEntry": str(alis_portal_dst),
        "niriPortalsConf": str(niri_conf),
        "portalConfigured": _niri_portal_is_enabled(niri_conf),
    }


def install_desktop_assets(
    bin_path: Path,
    data_home: Path,
    *,
    config_home: Path | None = None,
    set_mime: bool = True,
    force_dbus: bool = False,
    install_portal: bool = True,
    reload_portal: bool = False,
) -> dict[str, object]:
    cfg_home = config_home if config_home is not None else _default_config_home()
    apps_dir = data_home / "applications"
    dbus_dir = data_home / "dbus-1" / "services"
    icons_dir = data_home / "icons" / "hicolor" / "scalable" / "apps"
    apps_dir.mkdir(parents=True, exist_ok=True)
    dbus_dir.mkdir(parents=True, exist_ok=True)
    icons_dir.mkdir(parents=True, exist_ok=True)

    bin_str = str(bin_path)
    exec_bin = f'"{bin_str}"' if (" " in bin_str or "\t" in bin_str) else bin_str

    desktop_src = ASSETS_DIR / "org.alis.Files.desktop"
    desktop_dst = apps_dir / "org.alis.Files.desktop"
    desktop_text = desktop_src.read_text(encoding="utf-8")
    desktop_text = desktop_text.replace("Exec=alis-files", f"Exec={exec_bin}")
    _atomic_write(desktop_dst, desktop_text.encode("utf-8"), 0o644)

    service_src = ASSETS_DIR / "org.freedesktop.FileManager1.service"
    service_dst = dbus_dir / "org.freedesktop.FileManager1.service"
    dbus_skipped_third_party = False
    if service_dst.exists() and not force_dbus and not _is_alis_managed_file(service_dst):
        dbus_skipped_third_party = True
    else:
        service_text = service_src.read_text(encoding="utf-8").replace("@ALIS_FILES_BIN@", exec_bin)
        _atomic_write(service_dst, service_text.encode("utf-8"), 0o644)

    icon_src = ASSETS_DIR / "org.alis.Files.svg"
    icon_dst = icons_dir / "org.alis.Files.svg"
    if icon_src.is_file():
        _atomic_write(icon_dst, icon_src.read_bytes(), 0o644)

    if set_mime and shutil.which("xdg-mime"):
        try:
            subprocess.run(
                ["xdg-mime", "default", "org.alis.Files.desktop", "inode/directory"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=15,
                check=False,
            )
        except (subprocess.TimeoutExpired, OSError):
            pass

    portal_info: dict[str, object] = {}
    if install_portal:
        portal_info = _install_portal_assets(
            exec_bin,
            data_home,
            cfg_home,
            reload_portal=reload_portal,
        )

    return {
        "desktopFile": str(desktop_dst),
        "dbusService": str(service_dst),
        "dbusSkippedThirdParty": dbus_skipped_third_party,
        "iconFile": str(icon_dst),
        **portal_info,
    }


def _atomic_write(target: Path, data: bytes, mode: int) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{target.name}-", dir=target.parent)
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, target)
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def build_and_install(
    bin_dir: Path,
    data_home: Path,
    cache_home: Path,
    *,
    config_home: Path | None = None,
    force: bool = False,
    assets_only: bool = False,
    set_mime: bool = True,
    force_dbus: bool = False,
    install_portal: bool = True,
    reload_portal: bool = False,
) -> dict:
    bin_dir.mkdir(parents=True, exist_ok=True)
    bin_path = bin_dir / "alis-files"
    stamp_path = cache_home / "alis" / "alis-files-build.sha256"
    fp = source_fingerprint(NATIVE_DIR)

    built = False
    if not assets_only:
        already_up_to_date = (
            not force
            and bin_path.is_file()
            and os.access(bin_path, os.X_OK)
            and stamp_path.is_file()
            and stamp_path.read_text(encoding="utf-8").strip() == fp
        )
        if not already_up_to_date:
            cargo = shutil.which("cargo")
            if not cargo:
                raise RuntimeError("Rust toolchain ('cargo') is required to build Alis Files")
            env_target = os.environ.get("CARGO_TARGET_DIR", "").strip()
            target_dir = Path(env_target) if env_target else (cache_home / "alis" / "cargo-target")
            target_dir.mkdir(parents=True, exist_ok=True)
            env = os.environ.copy()
            env["CARGO_TARGET_DIR"] = str(target_dir)
            cmd = [
                cargo,
                "build",
                "--release",
                "--locked",
                "--manifest-path",
                str(NATIVE_DIR / "Cargo.toml"),
            ]
            subprocess.run(cmd, env=env, stdout=sys.stderr, timeout=600, check=True)
            compiled = target_dir / "release" / "alis-files"
            if not compiled.is_file():
                raise RuntimeError("cargo build completed without producing alis-files binary")
            _atomic_write(bin_path, compiled.read_bytes(), 0o755)
            _atomic_write(stamp_path, (fp + "\n").encode("utf-8"), 0o644)
            built = True

    assets = install_desktop_assets(
        bin_path,
        data_home,
        config_home=config_home,
        set_mime=set_mime,
        force_dbus=force_dbus,
        install_portal=install_portal,
        reload_portal=reload_portal,
    )
    return {
        "ok": True,
        "installed": bin_path.is_file() and os.access(bin_path, os.X_OK),
        "built": built,
        "binaryPath": str(bin_path),
        "fingerprint": fp,
        **assets,
    }


def uninstall(
    bin_dir: Path,
    data_home: Path,
    config_home: Path | None = None,
    *,
    reload_portal: bool = False,
) -> dict:
    cfg_home = config_home if config_home is not None else _default_config_home()
    removed = []
    preserved = []
    dbus_target = data_home / "dbus-1" / "services" / "org.freedesktop.FileManager1.service"
    portal_dbus_target = (
        data_home / "dbus-1" / "services" / "org.freedesktop.impl.portal.desktop.alis.service"
    )
    portal_entry_target = data_home / "xdg-desktop-portal" / "portals" / "alis.portal"

    for target in (
        bin_dir / "alis-files",
        data_home / "applications" / "org.alis.Files.desktop",
        dbus_target,
        portal_dbus_target,
        portal_entry_target,
        data_home / "icons" / "hicolor" / "scalable" / "apps" / "org.alis.Files.svg",
    ):
        if target.exists() and not target.is_symlink():
            if target in (dbus_target, portal_dbus_target, portal_entry_target) and not _is_alis_managed_file(target):
                preserved.append(str(target))
                continue
            target.unlink()
            removed.append(str(target))

    removed.extend(_cleanup_legacy_portal_override(data_home, cfg_home))

    niri_conf = cfg_home / "xdg-desktop-portal" / "niri-portals.conf"
    niri_restored = _update_niri_portals_conf(niri_conf, enable=False)

    if reload_portal:
        _reload_systemd_portal()

    return {
        "ok": True,
        "removed": removed,
        "preserved": preserved,
        "niriPortalsRestored": niri_restored,
    }


def status(bin_dir: Path, data_home: Path, config_home: Path | None = None) -> dict:
    cfg_home = config_home if config_home is not None else _default_config_home()
    bin_path = bin_dir / "alis-files"
    desktop = data_home / "applications" / "org.alis.Files.desktop"
    dbus = data_home / "dbus-1" / "services" / "org.freedesktop.FileManager1.service"
    portal_dbus = (
        data_home / "dbus-1" / "services" / "org.freedesktop.impl.portal.desktop.alis.service"
    )
    portal_entry = data_home / "xdg-desktop-portal" / "portals" / "alis.portal"
    niri_conf = cfg_home / "xdg-desktop-portal" / "niri-portals.conf"
    return {
        "ok": True,
        "installed": bin_path.is_file() and os.access(bin_path, os.X_OK),
        "binaryPath": str(bin_path),
        "desktopInstalled": desktop.is_file(),
        "dbusInstalled": dbus.is_file(),
        "portalDbusInstalled": portal_dbus.is_file(),
        "portalEntryInstalled": portal_entry.is_file(),
        "portalConfigured": _niri_portal_is_enabled(niri_conf),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin-dir", type=Path, default=_default_bin_dir())
    parser.add_argument("--data-home", type=Path, default=_default_data_home())
    parser.add_argument("--config-home", type=Path, default=_default_config_home())
    parser.add_argument("--cache-home", type=Path, default=_default_cache_home())
    parser.add_argument("--status", action="store_true")
    parser.add_argument("--uninstall", action="store_true")
    parser.add_argument("--assets-only", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--force-dbus", action="store_true")
    parser.add_argument("--no-mime", action="store_true")
    parser.add_argument("--no-portal", action="store_true")
    args = parser.parse_args()

    live_session = (
        args.data_home == _default_data_home() and args.config_home == _default_config_home()
    )

    try:
        if args.status:
            print(json.dumps(status(args.bin_dir, args.data_home, args.config_home)))
            return 0
        if args.uninstall:
            print(
                json.dumps(
                    uninstall(
                        args.bin_dir,
                        args.data_home,
                        args.config_home,
                        reload_portal=live_session,
                    )
                )
            )
            return 0
        report = build_and_install(
            args.bin_dir,
            args.data_home,
            args.cache_home,
            config_home=args.config_home,
            force=args.force,
            assets_only=args.assets_only,
            set_mime=not args.no_mime,
            force_dbus=args.force_dbus,
            install_portal=not args.no_portal,
            reload_portal=live_session,
        )
        print(json.dumps(report))
        return 0
    except (OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
