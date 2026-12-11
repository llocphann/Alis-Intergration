#!/usr/bin/env python3
"""Build and install the Local Music native daemon (alis-mpdd) and desktop entry."""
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


def _default_cache_home() -> Path:
    xdg_cache = os.environ.get("XDG_CACHE_HOME", "").strip()
    return Path(xdg_cache).expanduser() if xdg_cache else (Path.home() / ".cache")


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


def source_fingerprint(native_dir: Path) -> str:
    h = hashlib.sha256()
    for rel_name in ("Cargo.toml", "Cargo.lock"):
        p = native_dir / rel_name
        if p.is_file():
            h.update(rel_name.encode("utf-8"))
            h.update(p.read_bytes())
    for subdir in ("alis-mpdd", "crates"):
        base = native_dir / subdir
        if base.is_dir():
            for path in sorted(base.rglob("*")):
                if path.is_file() and (path.suffix == ".rs" or path.name == "Cargo.toml"):
                    rel = path.relative_to(native_dir).as_posix()
                    h.update(rel.encode("utf-8"))
                    h.update(path.read_bytes())
    return h.hexdigest()


def _resolve_alis_launcher(bin_dir: Path) -> str:
    candidate = bin_dir / "alis"
    if candidate.is_file() and os.access(candidate, os.X_OK):
        raw = str(candidate)
        return f'"{raw}"' if (" " in raw or "\t" in raw) else raw
    found = shutil.which("alis")
    if found:
        return f'"{found}"' if (" " in found or "\t" in found) else found
    return "alis"


def install_desktop_assets(bin_dir: Path, data_home: Path) -> dict[str, str]:
    apps_dir = data_home / "applications"
    apps_dir.mkdir(parents=True, exist_ok=True)
    desktop_src = ASSETS_DIR / "alis-local-music.desktop"
    desktop_dst = apps_dir / "alis-local-music.desktop"
    if desktop_dst.is_symlink() or (
        desktop_dst.exists()
        and "X-Alis-Managed=true" not in desktop_dst.read_text(encoding="utf-8", errors="ignore")
    ):
        return {"desktopFile": str(desktop_dst), "desktopStatus": "preserved-foreign"}

    alis_exec = _resolve_alis_launcher(bin_dir)
    desktop_text = desktop_src.read_text(encoding="utf-8")
    desktop_text = desktop_text.replace("Exec=alis local-music", f"Exec={alis_exec} local-music", 1)
    _atomic_write(desktop_dst, desktop_text.encode("utf-8"), 0o644)
    if shutil.which("update-desktop-database"):
        try:
            subprocess.run(
                ["update-desktop-database", "-q", str(apps_dir)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=15,
                check=False,
            )
        except (subprocess.TimeoutExpired, OSError):
            pass
    return {"desktopFile": str(desktop_dst), "desktopStatus": "installed"}


def build_and_install(
    bin_dir: Path,
    data_home: Path,
    cache_home: Path,
    *,
    force: bool = False,
    assets_only: bool = False,
    require_native: bool = False,
) -> dict:
    bin_dir.mkdir(parents=True, exist_ok=True)
    bin_path = bin_dir / "alis-mpdd"
    stamp_path = cache_home / "alis" / "local-music-build.sha256"
    fp = source_fingerprint(NATIVE_DIR)

    built = False
    native_note = ""
    skip_build = assets_only or os.environ.get("ALIS_LOCAL_MUSIC_SKIP_BUILD") == "1"
    if not skip_build and (NATIVE_DIR / "Cargo.toml").is_file():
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
                if require_native:
                    raise RuntimeError("Rust toolchain ('cargo') is required to build alis-mpdd")
                native_note = "cargo not found; falling back to bundled Python MPD helper"
            else:
                target_dir = cache_home / "alis" / "local-music-target"
                target_dir.mkdir(parents=True, exist_ok=True)
                env = os.environ.copy()
                env["CARGO_TARGET_DIR"] = str(target_dir)
                cmd = [
                    cargo,
                    "build",
                    "--release",
                    "--manifest-path",
                    str(NATIVE_DIR / "Cargo.toml"),
                    "-p",
                    "alis-mpdd",
                ]
                if (NATIVE_DIR / "Cargo.lock").is_file():
                    cmd.append("--locked")
                try:
                    proc = subprocess.run(cmd, env=env, stdout=sys.stderr, timeout=600, check=False)
                except subprocess.TimeoutExpired:
                    proc = subprocess.CompletedProcess(cmd, returncode=124)
                if proc.returncode != 0:
                    if require_native:
                        raise RuntimeError(f"cargo build alis-mpdd failed with exit {proc.returncode}")
                    native_note = f"cargo build failed ({proc.returncode}); falling back to Python MPD helper"
                else:
                    compiled = target_dir / "release" / "alis-mpdd"
                    if not compiled.is_file():
                        if require_native:
                            raise RuntimeError("cargo build completed without producing alis-mpdd binary")
                        native_note = "alis-mpdd binary missing after build; falling back to Python MPD helper"
                    else:
                        _atomic_write(bin_path, compiled.read_bytes(), 0o755)
                        _atomic_write(stamp_path, (fp + "\n").encode("utf-8"), 0o644)
                        built = True

    assets = install_desktop_assets(bin_dir, data_home)
    report = {
        "ok": True,
        "installed": bin_path.is_file() and os.access(bin_path, os.X_OK),
        "built": built,
        "binaryPath": str(bin_path),
        "fingerprint": fp,
        **assets,
    }
    if native_note:
        report["note"] = native_note
    return report


def uninstall(bin_dir: Path, data_home: Path) -> dict:
    removed = []
    bin_path = bin_dir / "alis-mpdd"
    if bin_path.exists() and not bin_path.is_symlink():
        bin_path.unlink()
        removed.append(str(bin_path))
    desktop = data_home / "applications" / "alis-local-music.desktop"
    if (
        desktop.is_file()
        and not desktop.is_symlink()
        and "X-Alis-Managed=true" in desktop.read_text(encoding="utf-8", errors="ignore")
    ):
        desktop.unlink()
        removed.append(str(desktop))
        if shutil.which("update-desktop-database"):
            try:
                subprocess.run(
                    ["update-desktop-database", "-q", str(desktop.parent)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=15,
                    check=False,
                )
            except (subprocess.TimeoutExpired, OSError):
                pass
    return {"ok": True, "removed": removed}


def status(bin_dir: Path, data_home: Path) -> dict:
    bin_path = bin_dir / "alis-mpdd"
    desktop = data_home / "applications" / "alis-local-music.desktop"
    return {
        "ok": True,
        "installed": bin_path.is_file() and os.access(bin_path, os.X_OK),
        "binaryPath": str(bin_path),
        "desktopInstalled": desktop.is_file(),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin-dir", type=Path, default=_default_bin_dir())
    parser.add_argument("--data-home", type=Path, default=_default_data_home())
    parser.add_argument("--cache-home", type=Path, default=_default_cache_home())
    parser.add_argument("--install", action="store_true")
    parser.add_argument("--status", action="store_true")
    parser.add_argument("--uninstall", action="store_true")
    parser.add_argument("--assets-only", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--require-native", action="store_true")
    args = parser.parse_args()

    try:
        if args.status:
            print(json.dumps(status(args.bin_dir, args.data_home)))
            return 0
        if args.uninstall:
            print(json.dumps(uninstall(args.bin_dir, args.data_home)))
            return 0
        report = build_and_install(
            args.bin_dir,
            args.data_home,
            args.cache_home,
            force=args.force,
            assets_only=args.assets_only,
            require_native=args.require_native,
        )
        print(json.dumps(report))
        return 0
    except (OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
