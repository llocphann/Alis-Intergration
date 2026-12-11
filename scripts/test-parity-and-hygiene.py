#!/usr/bin/env python3
"""Parity and source hygiene contract tests for Alis-Intergration."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PLUGINS_DIR = ROOT / "plugins"


def main() -> int:
    errors: list[str] = []

    # 1. Anatomy data, 3D mannequin, and demo stage parity between Exercises Tracker and Nexus
    et_anatomy = PLUGINS_DIR / "exercises_tracker/modules/dashboard/ExerciseAnatomyData.js"
    nx_anatomy = PLUGINS_DIR / "nexus/modules/nexus/NexusExerciseAnatomyData.js"
    if et_anatomy.read_text(encoding="utf-8") != nx_anatomy.read_text(encoding="utf-8"):
        errors.append("ExerciseAnatomyData.js and NexusExerciseAnatomyData.js drifted out of sync")
    for shared_name in (
        "BodyMannequin3DEngine.js",
        "BodyMannequin3DCanvas.qml",
        "BodyMuscleTint.frag",
        "BodyMuscleTint.frag.qsb",
        "BodyOrbitControls.qml",
        "ExerciseDemo3dThumb.qml",
        "ExerciseDemoEngine.js",
        "ExerciseDemoStage.qml",
        "TargetMuscle2DCanvas.qml",
    ):
        et_shared = PLUGINS_DIR / "exercises_tracker/modules/dashboard/components" / shared_name
        nx_shared = PLUGINS_DIR / "nexus/modules/nexus/components" / shared_name
        if not et_shared.is_file() or not nx_shared.is_file():
            errors.append(f"Missing mirrored component {shared_name}")
        elif et_shared.read_bytes() != nx_shared.read_bytes():
            errors.append(f"Mirrored component {shared_name} drifted out of sync between Exercises Tracker and Nexus")

    et_body3d = PLUGINS_DIR / "exercises_tracker/modules/dashboard/components/body3d"
    nx_body3d = PLUGINS_DIR / "nexus/modules/nexus/components/body3d"
    if not et_body3d.is_dir() or not nx_body3d.is_dir():
        errors.append("Missing mirrored body3d asset directory")
    else:
        et_files = sorted(p.relative_to(et_body3d).as_posix() for p in et_body3d.rglob("*") if p.is_file())
        nx_files = sorted(p.relative_to(nx_body3d).as_posix() for p in nx_body3d.rglob("*") if p.is_file())
        if et_files != nx_files or not et_files:
            errors.append(f"body3d asset inventory mismatch: et={len(et_files)} nx={len(nx_files)}")
        else:
            for rel in et_files:
                if (et_body3d / rel).read_bytes() != (nx_body3d / rel).read_bytes():
                    errors.append(f"Mirrored body3d asset {rel} drifted between Exercises Tracker and Nexus")
                    break
            legacy_masks = [rel for rel in et_files if "_mask_" in rel]
            if legacy_masks:
                errors.append(f"Legacy per-frame mask files found in body3d/: {legacy_masks[:3]}")
            legacy_beauty = [rel for rel in et_files if re.fullmatch(r"(male|female)_\d{2}\.webp", rel)]
            if legacy_beauty:
                errors.append(f"Legacy per-frame beauty files found in body3d/: {legacy_beauty[:3]}")
            for g_name in ("male", "female"):
                sheet_name = f"{g_name}_masks.webp"
                if sheet_name not in et_files:
                    errors.append(f"Missing mask sprite sheet {sheet_name} in body3d/")
                for s_idx in range(4):
                    b_sheet = f"{g_name}_beauty_{s_idx}.webp"
                    if b_sheet not in et_files:
                        errors.append(f"Missing beauty sprite sheet {b_sheet} in body3d/")
                g_meta_path = et_body3d / f"{g_name}.json"
                if g_meta_path.is_file():
                    g_meta = json.loads(g_meta_path.read_text(encoding="utf-8"))
                    if g_meta.get("maskGrid") != [10, 6]:
                        errors.append(f"Expected {g_name}.json maskGrid == [10, 6], got {g_meta.get('maskGrid')}")
                    if g_meta.get("maskSheet") != sheet_name:
                        errors.append(f"Expected {g_name}.json maskSheet == {sheet_name}, got {g_meta.get('maskSheet')}")
                    if g_meta.get("beautyGrid") != [5, 3]:
                        errors.append(f"Expected {g_name}.json beautyGrid == [5, 3], got {g_meta.get('beautyGrid')}")
                    if g_meta.get("beautySheets") != [f"{g_name}_beauty_{s}.webp" for s in range(4)]:
                        errors.append(f"Unexpected {g_name}.json beautySheets: {g_meta.get('beautySheets')}")

    et_demo3d = PLUGINS_DIR / "exercises_tracker/modules/dashboard/components/demo3d"
    nx_demo3d = PLUGINS_DIR / "nexus/modules/nexus/components/demo3d"
    if not et_demo3d.is_dir() or not nx_demo3d.is_dir():
        errors.append("Missing mirrored demo3d pilot directory")
    else:
        et_demo_files = sorted(p.relative_to(et_demo3d).as_posix() for p in et_demo3d.rglob("*") if p.is_file())
        nx_demo_files = sorted(p.relative_to(nx_demo3d).as_posix() for p in nx_demo3d.rglob("*") if p.is_file())
        if et_demo_files != nx_demo_files or "manifest.json" not in et_demo_files:
            errors.append(f"demo3d asset inventory mismatch: et={len(et_demo_files)} nx={len(nx_demo_files)}")
        else:
            for rel in et_demo_files:
                if (et_demo3d / rel).read_bytes() != (nx_demo3d / rel).read_bytes():
                    errors.append(f"Mirrored demo3d asset {rel} drifted between Exercises Tracker and Nexus")
                    break

    # 2. Zero raw ToolTip.* attached properties across plugin QMLs (StyledToolTip only)
    for qml_file in sorted(PLUGINS_DIR.rglob("*.qml")):
        rel = qml_file.relative_to(ROOT).as_posix()
        text = qml_file.read_text(encoding="utf-8")
        if re.search(r"\bToolTip\.", text):
            errors.append(f"Raw ToolTip.* found in {rel}; use StyledToolTip")

    # 3. Settings files must never mutate Config or services via onValueChanged / onCheckedChanged
    settings_files = sorted(PLUGINS_DIR.glob("*/modules/settings/*.qml"))
    for sf in settings_files:
        rel = sf.relative_to(ROOT).as_posix()
        text = sf.read_text(encoding="utf-8")
        lines = text.splitlines()
        for idx, line in enumerate(lines, 1):
            if re.search(r"\bonValueChanged\s*:", line):
                window = "\n".join(lines[max(0, idx - 8):min(len(lines), idx + 3)])
                if "ConfigSpinBox" in window:
                    errors.append(f"{rel}:{idx} ConfigSpinBox uses onValueChanged; use onValueModified")
            if re.search(r"\bonCheckedChanged\s*:", line):
                window = "\n".join(lines[max(0, idx - 8):min(len(lines), idx + 5)])
                if "SettingsSwitch" in window or "ConfigSwitch" in window:
                    errors.append(f"{rel}:{idx} Switch uses onCheckedChanged; use autoToggle: false + onToggledByUser")

    # 4. AlisFilesService Companion IPC double-'call' bug must not return
    files_svc = (PLUGINS_DIR / "alis_files/services/AlisFilesService.qml").read_text(encoding="utf-8")
    if '"ipc", "call"' in files_svc:
        errors.append('AlisFilesService.qml contains broken ["ipc", "call"] invocation')

    # 5. Dead history_helper.py removed and unreferenced
    if (PLUGINS_DIR / "nexus/scripts/notes/history_helper.py").exists():
        errors.append("Dead plugins/nexus/scripts/notes/history_helper.py still exists")
    nexus_svc = (PLUGINS_DIR / "nexus/services/NexusService.qml").read_text(encoding="utf-8")
    if "history_helper.py" in nexus_svc or "historyHelperPath" in nexus_svc:
        errors.append("NexusService.qml still references dead history_helper.py")

    # 6. No in-repo Rust target/ artifacts
    for target_dir in (
        ROOT / "native/target",
        ROOT / "plugins/alis_files/native/target",
        ROOT / "plugins/local_music/native/target",
    ):
        if target_dir.exists():
            errors.append(f"In-repo Rust build directory should not exist: {target_dir.relative_to(ROOT)}")

    # 7. Manifest-driven plugin registry parity
    manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
    install_spec = importlib.util.spec_from_file_location("install", ROOT / "scripts" / "install.py")
    assert install_spec is not None and install_spec.loader is not None
    install_mod = importlib.util.module_from_spec(install_spec)
    install_spec.loader.exec_module(install_mod)

    manifest_integrations = tuple(manifest.get("integrations") or [])
    manifest_plugins = tuple(p["id"] for p in (manifest.get("plugins") or []) if isinstance(p, dict) and "id" in p)
    if manifest_integrations != manifest_plugins or manifest_plugins != tuple(install_mod.PLUGIN_IDS):
        errors.append(
            f"Plugin registry mismatch: integrations={manifest_integrations}, plugins={manifest_plugins}, install={install_mod.PLUGIN_IDS}"
        )

    for section in ("settings", "views", "backends", "scripts"):
        entries = manifest.get(section) or {}
        for key, rel_path in entries.items():
            if not (ROOT / rel_path).exists():
                errors.append(f"manifest.{section}.{key} points to missing file: {rel_path}")

    session_qml = (ROOT / "AlisSession.qml").read_text(encoding="utf-8")
    for pid in manifest_plugins:
        if f'pluginUrl("{pid}",' not in session_qml:
            errors.append(f"Plugin '{pid}' in manifest.json is missing pluginUrl(\"{pid}\", ...) wiring in AlisSession.qml")

    # 8. Host assemble contract: <= 512 files, <= 65536 byte manifest.json, and host status probe available=true
    with tempfile.TemporaryDirectory(prefix="alis-host-contract-") as tmp_dir:
        tmp_path = Path(tmp_dir)
        pkg_dir = tmp_path / "data/alis-intergration/releases/contract"
        pkg_dir.parent.mkdir(parents=True, exist_ok=True)
        install_mod.assemble(ROOT, pkg_dir, "a" * 40)
        inv = install_mod.payload_inventory(pkg_dir)
        manifest_bytes = (pkg_dir / "manifest.json").stat().st_size
        if len(inv) > 512:
            errors.append(f"Combined assemble inventory exceeds 512: {len(inv)}")
        if manifest_bytes > 65536:
            errors.append(f"Combined assemble manifest.json exceeds 65536 bytes: {manifest_bytes}")
        (tmp_path / "data/alis-intergration/current").symlink_to("releases/contract")
        host_dir = ROOT.parent / "Alis"
        status_script = host_dir / "scripts/alis-intergration-status.py"
        if status_script.is_file():
            env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")}
            env.update(HOME=str(tmp_path), XDG_DATA_HOME=str(tmp_path / "data"))
            proc = subprocess.run(
                [sys.executable, str(status_script), str(host_dir)],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode != 0:
                errors.append(f"alis-intergration-status.py exited {proc.returncode}: {proc.stderr.strip()}")
            else:
                try:
                    status_doc = json.loads(proc.stdout)
                except Exception as exc:
                    errors.append(f"Invalid status JSON: {exc}")
                else:
                    if status_doc.get("available") is not True:
                        errors.append(f"Host status available != true: diagnostic={status_doc.get('diagnostic')}")
        print(f"HOST_CONTRACT files={len(inv)} manifest_bytes={manifest_bytes}")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print("ALIS_INTERGRATION_PARITY_HYGIENE_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
