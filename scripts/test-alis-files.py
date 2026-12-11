#!/usr/bin/env python3
"""Contract & lifecycle verification for the built-in Alis Files plugin and host hooks."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from integration_test_host import resolve_host_root  # noqa: E402

HOST = resolve_host_root(ROOT)
COMPANION = ROOT.parent / "Alis-Companion"
PLUGIN_DIR = ROOT / "plugins" / "alis_files"


def _load_mod(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_plugin_layout_and_qml() -> None:
    for rel in (
        "services/AlisFilesService.qml",
        "modules/files/qmldir",
        "modules/files/AlisFilesHost.qml",
        "modules/files/AlisFilesOverlayWorkspace.qml",
        "modules/files/components/AlisFilesInspectorPane.qml",
        "modules/files/components/AlisFilesQuickLook.qml",
        "modules/files/components/AlisFilesPromptModal.qml",
        "modules/files/components/AlisFilesPortalBar.qml",
        "modules/settings/AlisFilesSettings.qml",
        "assets/org.alis.Files.desktop",
        "assets/org.freedesktop.FileManager1.service",
        "assets/org.freedesktop.impl.portal.desktop.alis.service",
        "assets/alis.portal",
        "assets/org.alis.Files.svg",
        "scripts/install_alis_files.py",
        "native/Cargo.toml",
        "native/src/main.rs",
        "native/src/doc_preview.rs",
        "native/src/overlay_daemon.rs",
        "native/src/portal.rs",
        "native/src/ui/picker.rs",
    ):
        assert (PLUGIN_DIR / rel).is_file(), f"missing {rel}"

    qmlformat = Path("/usr/lib/qt6/bin/qmlformat")
    if qmlformat.is_file():
        for qml_rel in (
            "services/AlisFilesService.qml",
            "modules/files/AlisFilesHost.qml",
            "modules/files/AlisFilesOverlayWorkspace.qml",
            "modules/files/components/AlisFilesInspectorPane.qml",
            "modules/files/components/AlisFilesQuickLook.qml",
            "modules/files/components/AlisFilesPromptModal.qml",
            "modules/files/components/AlisFilesPortalBar.qml",
            "modules/settings/AlisFilesSettings.qml",
        ):
            subprocess.run(
                [str(qmlformat), str(PLUGIN_DIR / qml_rel)],
                stdout=subprocess.DEVNULL,
                check=True,
            )

    manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
    assert "alis_files" in manifest["integrations"]
    assert any(p["id"] == "alis_files" for p in manifest["plugins"])
    assert manifest["settings"]["alisFiles"] == "plugins/alis_files/modules/settings/AlisFilesSettings.qml"
    assert manifest["views"]["alisFilesWorkspace"] == "plugins/alis_files/modules/files/AlisFilesOverlayWorkspace.qml"
    assert manifest["scripts"]["alisFilesInstaller"] == "plugins/alis_files/scripts/install_alis_files.py"

    if HOST.is_dir():
        abyss_files = HOST / "modules/abyss/content/AbyssFilesContent.qml"
        assert abyss_files.is_file(), f"missing {abyss_files}"
        if qmlformat.is_file():
            subprocess.run([str(qmlformat), str(abyss_files)], stdout=subprocess.DEVNULL, check=True)


def test_installer_assets_and_uninstall() -> None:
    installer = _load_mod("alis_files_installer", PLUGIN_DIR / "scripts/install_alis_files.py")
    with tempfile.TemporaryDirectory(prefix="alis-files-assets-") as tmp:
        base = Path(tmp)
        bin_dir = base / "bin"
        data_home = base / "share"
        config_home = base / "config"
        cache_home = base / "cache"
        bin_dir.mkdir(parents=True)
        niri_conf = config_home / "xdg-desktop-portal/niri-portals.conf"
        niri_conf.parent.mkdir(parents=True, exist_ok=True)
        niri_conf.write_text(
            "[preferred]\n"
            "default = gnome;gtk\n"
            "org.freedesktop.impl.portal.ScreenCast = gnome\n"
            "org.freedesktop.impl.portal.FileChooser = gtk\n",
            encoding="utf-8",
        )
        fake_bin = bin_dir / "alis-files"
        fake_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_bin.chmod(0o755)

        rep = installer.build_and_install(
            bin_dir,
            data_home,
            cache_home,
            config_home=config_home,
            assets_only=True,
            set_mime=False,
        )
        assert rep["ok"] is True and rep["installed"] is True and rep["portalConfigured"] is True
        desktop = data_home / "applications/org.alis.Files.desktop"
        dbus = data_home / "dbus-1/services/org.freedesktop.FileManager1.service"
        portal_dbus = data_home / "dbus-1/services/org.freedesktop.impl.portal.desktop.alis.service"
        portal_entry = data_home / "xdg-desktop-portal/portals/alis.portal"
        legacy_dropin = config_home / "systemd/user/xdg-desktop-portal.service.d/alis-portal.conf"
        icon = data_home / "icons/hicolor/scalable/apps/org.alis.Files.svg"
        assert desktop.is_file() and f"Exec={fake_bin}" in desktop.read_text(encoding="utf-8")
        assert dbus.is_file() and f"Exec={fake_bin} --dbus-service" in dbus.read_text(encoding="utf-8")
        assert portal_dbus.is_file() and f"Exec={fake_bin} --portal-service" in portal_dbus.read_text(encoding="utf-8")
        assert portal_entry.is_file() and "org.freedesktop.impl.portal.FileChooser" in portal_entry.read_text(encoding="utf-8")
        assert not legacy_dropin.exists()
        niri_text = niri_conf.read_text(encoding="utf-8")
        assert "org.freedesktop.impl.portal.ScreenCast = gnome" in niri_text
        assert "org.freedesktop.impl.portal.FileChooser = alis;gtk" in niri_text
        assert icon.is_file()

        st = installer.status(bin_dir, data_home, config_home)
        assert (
            st["installed"]
            and st["desktopInstalled"]
            and st["dbusInstalled"]
            and st["portalDbusInstalled"]
            and st["portalEntryInstalled"]
            and st["portalConfigured"]
        ), st

        rem = installer.uninstall(bin_dir, data_home, config_home)
        assert rem["ok"] is True and rem["niriPortalsRestored"] is True
        assert not desktop.exists() and not dbus.exists() and not portal_dbus.exists()
        assert not portal_entry.exists() and not fake_bin.exists()
        restored_text = niri_conf.read_text(encoding="utf-8")
        assert "org.freedesktop.impl.portal.FileChooser = gtk" in restored_text
        assert "org.freedesktop.impl.portal.ScreenCast = gnome" in restored_text

    # Verify paths with spaces are properly quoted in generated .desktop & D-Bus .service files.
    with tempfile.TemporaryDirectory(prefix="alis-files-spaces-") as tmp:
        base = Path(tmp)
        bin_dir = base / "my bin dir"
        data_home = base / "share"
        config_home = base / "config"
        cache_home = base / "cache"
        bin_dir.mkdir(parents=True)
        fake_bin = bin_dir / "alis-files"
        fake_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_bin.chmod(0o755)
        rep = installer.build_and_install(
            bin_dir,
            data_home,
            cache_home,
            config_home=config_home,
            assets_only=True,
            set_mime=False,
        )
        assert rep["ok"] is True
        desktop = (data_home / "applications/org.alis.Files.desktop").read_text(encoding="utf-8")
        dbus = (data_home / "dbus-1/services/org.freedesktop.FileManager1.service").read_text(encoding="utf-8")
        portal_dbus = (data_home / "dbus-1/services/org.freedesktop.impl.portal.desktop.alis.service").read_text(encoding="utf-8")
        assert f'Exec="{fake_bin}" %U' in desktop, desktop
        assert f'Exec="{fake_bin}" --dbus-service' in dbus, dbus
        assert f'Exec="{fake_bin}" --portal-service' in portal_dbus, portal_dbus

    # Verify third-party org.freedesktop.FileManager1.service without X-Alis-Managed=true is preserved on install & uninstall
    with tempfile.TemporaryDirectory(prefix="alis-files-thirdparty-") as tmp:
        base = Path(tmp)
        bin_dir = base / "bin"
        data_home = base / "share"
        config_home = base / "config"
        cache_home = base / "cache"
        bin_dir.mkdir(parents=True)
        fake_bin = bin_dir / "alis-files"
        fake_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_bin.chmod(0o755)
        dbus_file = data_home / "dbus-1/services/org.freedesktop.FileManager1.service"
        dbus_file.parent.mkdir(parents=True, exist_ok=True)
        third_party_content = "[D-BUS Service]\nName=org.freedesktop.FileManager1\nExec=/usr/bin/dolphin --daemon\n"
        dbus_file.write_text(third_party_content, encoding="utf-8")
        rep = installer.build_and_install(
            bin_dir,
            data_home,
            cache_home,
            config_home=config_home,
            assets_only=True,
            set_mime=False,
            install_portal=False,
        )
        assert rep["dbusSkippedThirdParty"] is True
        assert dbus_file.read_text(encoding="utf-8") == third_party_content
        rem = installer.uninstall(bin_dir, data_home, config_home)
        assert str(dbus_file) in rem["preserved"]
        assert dbus_file.read_text(encoding="utf-8") == third_party_content


def test_host_builtins_and_default_apps() -> None:
    if not HOST.is_dir():
        return
    manager = _load_mod("host_manager", HOST / "scripts/alis-intergration-manager.py")
    status = _load_mod("host_status", HOST / "scripts/alis-intergration-status.py")

    with tempfile.TemporaryDirectory(prefix="alis-builtins-test-") as tmp:
        base = Path(tmp)
        data_home = base / "data"
        home = data_home / "alis-intergration"
        res = manager.operate(
            "install-builtins",
            home,
            HOST,
            source_dir=ROOT,
            no_build=True,
        )
        assert res["ok"] is True, res
        for expected in ("alis_files", "nexus", "spaced_repetition", "exercises_tracker"):
            assert expected in res["installedPluginIds"], res
            assert (home / "plugins" / expected / "plugin-manifest.json").is_file()

        insp = status.inspect(HOST, data_home)
        assert insp["available"] is True
        for expected in ("alis_files", "nexus", "spaced_repetition", "exercises_tracker"):
            assert expected in insp["installedPluginIds"]
            assert expected in insp["pluginRoots"]

    # Verify install_plugin upgrades an outdated base release missing alisFilesLoader/alisFilesWorkspace.
    installer_mod = _load_mod("alis_installer", ROOT / "scripts/install.py")
    with tempfile.TemporaryDirectory(prefix="alis-base-upgrade-test-") as tmp:
        data_root = Path(tmp) / "alis-intergration"
        old_rel = data_root / "releases" / ("1" * 40)
        old_rel.mkdir(parents=True)
        (old_rel / "AlisSession.qml").write_text("import QtQuick\nItem { property var host }\n", encoding="utf-8")
        (old_rel / "LICENSE").write_text("MIT\n", encoding="utf-8")
        old_manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
        old_manifest.setdefault("views", {}).pop("alisFilesWorkspace", None)
        old_manifest["sourceSha"] = "1" * 40
        old_manifest["layout"] = "base-v2"
        old_manifest["files"] = {
            "AlisSession.qml": installer_mod.digest(old_rel / "AlisSession.qml"),
            "LICENSE": installer_mod.digest(old_rel / "LICENSE"),
        }
        (old_rel / "manifest.json").write_text(json.dumps(old_manifest), encoding="utf-8")
        (data_root / "current").symlink_to(f"releases/{'1' * 40}")
        installer_mod.install_plugin(data_root, "alis_files", source=ROOT, allow_dirty=True)
        cur_session = (data_root / "current/AlisSession.qml").read_text(encoding="utf-8")
        cur_manifest = json.loads((data_root / "current/manifest.json").read_text(encoding="utf-8"))
        assert "alisFilesLoader" in cur_session, "stale base AlisSession.qml was not upgraded"
        assert "alisFilesWorkspace" in cur_manifest.get("views", {}), "stale base manifest views not upgraded"

    # Verify default_apps_helper prioritizes alis-files and appends --new for Super+Shift+E.
    with tempfile.TemporaryDirectory(prefix="alis-files-helper-") as tmp:
        base = Path(tmp)
        bin_dir = base / "bin"
        apps_dir = base / "share/applications"
        cfg_dir = base / "config/alis"
        bin_dir.mkdir(parents=True)
        apps_dir.mkdir(parents=True)
        cfg_dir.mkdir(parents=True)

        fake_fm = bin_dir / "alis-files"
        fake_fm.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_fm.chmod(0o755)
        (apps_dir / "org.alis.Files.desktop").write_text(
            f"[Desktop Entry]\nName=Files\nExec={fake_fm} %U\nIcon=org.alis.Files\n"
            "Type=Application\nCategories=System;FileTools;FileManager;\nMimeType=inode/directory;\n",
            encoding="utf-8",
        )
        cfg_file = cfg_dir / "config.json"
        cfg_file.write_text(json.dumps({"apps": {"fileManager": "alis-files"}}), encoding="utf-8")

        env = os.environ.copy()
        env["PATH"] = f"{bin_dir}:{env.get('PATH', '')}"
        env["XDG_DATA_HOME"] = str(base / "share")
        env["XDG_DATA_DIRS"] = str(base / "share")

        out = subprocess.check_output(
            [sys.executable, str(HOST / "scripts/default_apps_helper.py"), "resolve-launch", "fileManager", str(cfg_file), "--", "--new"],
            env=env,
            text=True,
        )
        doc = json.loads(out)
        assert doc["ok"] is True, doc
        assert os.path.basename(doc["argv"][0]) == "alis-files", doc
        assert "--new" in doc["argv"], doc

        cfg_file.write_text(
            json.dumps({"apps": {"fileManager": "alis-files", "desktopIds": {"fileManager": "native:org.alis.Files.desktop"}}}),
            encoding="utf-8",
        )
        out2 = subprocess.check_output(
            [sys.executable, str(HOST / "scripts/default_apps_helper.py"), "resolve-launch", "fileManager", str(cfg_file), "--", "--new"],
            env=env,
            text=True,
        )
        doc2 = json.loads(out2)
        assert doc2["ok"] is True and doc2["argv"][0] == str(fake_fm) and "--new" in doc2["argv"], doc2

    # Verify all 4 exclusive Alis IPC bridges exist on host & Companion.
    ws_router = (HOST / "modules/wallpaperSelector/WallpaperSelectorRouter.qml").read_text(encoding="utf-8")
    assert "function apply(filePath: string)" in ws_router and "Wallpapers.select(" in ws_router

    interg_qml = (HOST / "services/AlisIntergration.qml").read_text(encoding="utf-8")
    assert "function openPath(absPath: string)" in interg_qml

    comp_qml = (HOST / "services/AlisCompanion.qml").read_text(encoding="utf-8")
    assert "function sendFiles(pathsJson" in comp_qml
    assert "function attachFiles(pathsJson" in comp_qml

    term_sh = (HOST / "scripts/launch-terminal.sh").read_text(encoding="utf-8")
    assert '--cwd' in term_sh

    if COMPANION.is_dir():
        comp_session = (COMPANION / "AlisSession.qml").read_text(encoding="utf-8")
        assert "function sendFiles(pathsJson" in comp_session
        assert "function attachFiles(pathsJson" in comp_session
        talk_cloud = (COMPANION / "modules/abyss/companion/AquaTalkCloud.qml").read_text(encoding="utf-8")
        for marker in ("aquaChatBodyDropArea", "aquaChatDropArea", "aquaUnifiedChatTabDropArea", "aquaUnifiedPocketTabDropArea"):
            assert marker in talk_cloud, f"missing Companion chat/tab drop target: {marker}"
        pocket_pane = (COMPANION / "modules/abyss/companion/AquaPocketPane.qml").read_text(encoding="utf-8")
        for marker in ("aquaPocketPaneDropArea", "aquaPocketDropOverlay", "dragFileUrls"):
            assert marker in pocket_pane, f"missing Companion Pocket pane drop marker: {marker}"

    ws_qml = (PLUGIN_DIR / "modules/files/AlisFilesOverlayWorkspace.qml").read_text(encoding="utf-8")
    svc_qml = (PLUGIN_DIR / "services/AlisFilesService.qml").read_text(encoding="utf-8")
    for marker in (
        "alisFilesDragProxy",
        "alisFilesDragGhost",
        "alisFilesCompanionDropDock",
        "alisFilesDropToChatZone",
        "alisFilesDropToPocketZone",
        "alisFilesCompanionTabDropArea",
        "Drag.Internal",
        "dragStarted(",
        "alisFilesConflictModal",
        "alisFilesCommandPalette",
        "alisFilesBulkRenameModal",
        "alisFilesDiskUsageModal",
        "alisFilesDuplicateFinderModal",
        "alisFilesOpenWithModal",
        "alisFilesPortalHeader",
        "alisFilesPortalFilterMenu",
        "AlisFilesPortalBar",
        "confirmPortalSelection",
        "autoTransform: true",
    ):
        assert marker in ws_qml, f"missing Alis-Files workspace marker: {marker}"
    assert "ToolTip." not in ws_qml, "raw ToolTip. forbidden in AlisFilesOverlayWorkspace.qml"
    portal_bar_qml = (PLUGIN_DIR / "modules/files/components/AlisFilesPortalBar.qml").read_text(encoding="utf-8")
    assert "ToolTip." not in portal_bar_qml, "raw ToolTip. forbidden in AlisFilesPortalBar.qml"
    inspector_qml = (PLUGIN_DIR / "modules/files/components/AlisFilesInspectorPane.qml").read_text(encoding="utf-8")
    assert "ToolTip." not in inspector_qml, "raw ToolTip. forbidden in AlisFilesInspectorPane.qml"
    quicklook_qml = (PLUGIN_DIR / "modules/files/components/AlisFilesQuickLook.qml").read_text(encoding="utf-8")
    assert "ToolTip." not in quicklook_qml, "raw ToolTip. forbidden in AlisFilesQuickLook.qml"
    for marker in (
        "alisFilesInspectorPreviewStage",
        "alisFilesInspectorPrevPageBtn",
        "alisFilesInspectorNextPageBtn",
        "alisFilesInspectorPagePill",
    ):
        assert marker in inspector_qml, f"missing Inspector preview marker: {marker}"
    for fn_name in (
        "attachFilesToCompanionChat",
        "sendFilesToCompanionPocket",
        "transferPaths",
        "resolveConflictStep",
        "pasteClipboardAsFile",
        "pinToDesktop",
        "recolorToAlisTheme",
        "ocrImage",
        "quickAnnotateImage",
        "createSymlink",
        "followSymlink",
        "findDuplicates",
        "analyzeDiskUsage",
        "submitPortalSelection",
        "cancelPortalPicker",
        "checkPortalSavePaths",
        "loadInspectorPreview",
        "clearInspectorPreview",
        "loadInspectorDocPage",
        "stepInspectorDocPage",
    ):
        assert f"function {fn_name}(" in svc_qml, f"missing AlisFilesService helper: {fn_name}"

    # Verify Nautilus removed from Arch/Debian/Fedora/meta dependency lists.
    for rel in (
        "sdata/dist-arch/install-deps.sh",
        "sdata/dist-arch/alis-core/PKGBUILD",
        "sdata/dist-arch/alis-deps/PKGBUILD",
        "sdata/dist-debian/install-deps.sh",
        "sdata/dist-fedora/install-deps.sh",
        "distro/arch/alis-meta/PKGBUILD",
    ):
        txt = (HOST / rel).read_text(encoding="utf-8")
        assert "\n  nautilus\n" not in txt, f"nautilus still present in {rel}"


def test_cli_and_overlay_daemon_if_built() -> None:
    bin_path = Path.home() / ".local/bin/alis-files"
    if not (bin_path.is_file() and os.access(bin_path, os.X_OK)):
        return
    env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")}
    help_out = subprocess.check_output([str(bin_path), "--help"], env=env, text=True)
    assert (
        "--overlay-daemon" in help_out
        and "--portal-service" in help_out
        and "Usage:" in help_out
    ), help_out
    ver_out = subprocess.check_output([str(bin_path), "--version"], env=env, text=True)
    assert ver_out.startswith("alis-files "), ver_out

    with tempfile.TemporaryDirectory(prefix="alis-files-daemon-") as tmp:
        payload = (
            json.dumps({"id": 1, "cmd": "init", "params": {}})
            + "\n"
            + json.dumps({"id": 2, "cmd": "list", "params": {"path": tmp}})
            + "\n"
            + json.dumps({"id": 3, "cmd": "drives", "params": {}})
            + "\n"
        )
        out = subprocess.check_output(
            [str(bin_path), "--overlay-daemon"],
            input=payload,
            env=env,
            text=True,
        )
        lines = [json.loads(line) for line in out.strip().splitlines() if line.strip()]
        by_id = {m["id"]: m for m in lines}
        assert by_id[1]["ok"] is True and "home" in by_id[1]["data"]
        assert by_id[2]["ok"] is True and by_id[2]["data"]["path"] == tmp
        assert by_id[3]["ok"] is True and isinstance(by_id[3]["data"]["drives"], list)
        drives = by_id[3]["data"]["drives"]
        mps = [d["mount_point"] for d in drives if d.get("mount_point")]
        devs = [os.path.realpath(d["block_device"]) for d in drives if d.get("block_device")]
        assert len(mps) == len(set(mps)), f"duplicate drive mount_points: {mps}"
        assert len(devs) == len(set(devs)), f"duplicate drive block_devices: {devs}"
        for d in drives:
            mp = d.get("mount_point")
            assert mp not in ("/boot", "/boot/efi", "/home", "/var", "/usr"), f"protected system mount leaked: {d}"
            assert isinstance(d.get("can_check"), bool) and isinstance(d.get("can_repair"), bool), d
            assert isinstance(d.get("can_power_off"), bool), d
            if str(d.get("fs_type") or "").lower() == "btrfs":
                assert d["can_repair"] is False, f"btrfs repair must be blocked: {d}"

    # Verify non-block GVfs unmount with empty block_device does not fail as missing block device,
    # and repair_drive refuses omitted identity before touching mounts/polkit.
    proc = subprocess.Popen(
        [str(bin_path), "--overlay-daemon"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        env=env,
    )
    assert proc.stdin is not None and proc.stdout is not None
    try:
        proc.stdin.write(
            json.dumps(
                {
                    "id": 10,
                    "cmd": "unmount",
                    "params": {
                        "mount_point": "/run/user/1000/gvfs/sftp:host=nonexistent-test",
                        "block_device": "",
                        "is_removable": False,
                    },
                }
            )
            + "\n"
        )
        proc.stdin.flush()
        r10 = json.loads(proc.stdout.readline())
        assert r10["id"] == 10 and r10["ok"] is False, r10
        assert "is no longer connected" not in r10.get("error", ""), (
            f"empty block_device wrongly entered UDisks2 block path: {r10}"
        )

        # Find root block device from /proc/self/mountinfo to test non-destructive refusal.
        root_dev = None
        for line in Path("/proc/self/mountinfo").read_text(encoding="utf-8").splitlines():
            if " - " not in line:
                continue
            left, right = line.split(" - ", 1)
            lp, rp = left.split(), right.split()
            if len(lp) >= 5 and len(rp) >= 2 and lp[4] == "/" and rp[1].startswith("/dev/"):
                root_dev = rp[1]
                break
        if root_dev:
            proc.stdin.write(
                json.dumps(
                    {
                        "id": 11,
                        "cmd": "repair_drive",
                        "params": {
                            "block_device": root_dev,
                            "name": "Root",
                            "expected_uuid": "",
                            "expected_fs_type": "",
                        },
                    }
                )
                + "\n"
            )
            proc.stdin.flush()
            r11 = json.loads(proc.stdout.readline())
            assert r11["id"] == 11 and r11["ok"] is False, r11
            assert "identity" in r11.get("error", "").lower(), (
                f"repair_drive must reject missing identity before preflight: {r11}"
            )
    finally:
        proc.stdin.close()
        proc.wait(timeout=5)


def _write_two_page_pdf(path: Path) -> None:
    objs = [
        b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
        b"2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n",
        b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
        b"4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
    ]
    buf = bytearray(b"%PDF-1.4\n")
    offsets: list[int] = []
    for o in objs:
        offsets.append(len(buf))
        buf.extend(o)
    xref_pos = len(buf)
    buf.extend(f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode("ascii"))
    for off in offsets:
        buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    buf.extend(
        f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii")
    )
    path.write_bytes(bytes(buf))


def _write_two_page_docx(path: Path) -> None:
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        "</Types>"
    )
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        "</Relationships>"
    )
    doc_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        "<w:body>"
        "<w:p><w:r><w:t>Alis Files Contract Test DOCX Page 1</w:t></w:r></w:p>"
        '<w:p><w:r><w:br w:type="page"/></w:r></w:p>'
        "<w:p><w:r><w:t>Alis Files Contract Test DOCX Page 2</w:t></w:r></w:p>"
        '<w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>'
        "</w:body>"
        "</w:document>"
    )
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_STORED) as zf:
        zf.writestr("[Content_Types].xml", content_types)
        zf.writestr("_rels/.rels", rels)
        zf.writestr("word/document.xml", doc_xml)


def test_doc_preview_daemon_rpc_if_built() -> None:
    bin_path = Path.home() / ".local/bin/alis-files"
    if not (bin_path.is_file() and os.access(bin_path, os.X_OK)):
        return
    if not shutil.which("pdftoppm"):
        return
    with tempfile.TemporaryDirectory(prefix="alis-files-doc-rpc-") as tmp:
        base = Path(tmp)
        env = {
            **{k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY", "NIRI_SOCKET")},
            "XDG_CACHE_HOME": str(base / "cache"),
        }
        pdf_path = base / "two_page.pdf"
        docx_path = base / "two_page.docx"
        txt_path = base / "plain.txt"
        bad_pdf = base / "corrupt.pdf"
        _write_two_page_pdf(pdf_path)
        _write_two_page_docx(docx_path)
        txt_path.write_text("hello doc preview\n", encoding="utf-8")
        bad_pdf.write_bytes(b"corrupted pdf bytes")

        proc = subprocess.Popen(
            [str(bin_path), "--overlay-daemon"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            env=env,
        )
        assert proc.stdin is not None and proc.stdout is not None

        def rpc(req_id: int, cmd: str, params: dict) -> dict:
            proc.stdin.write(json.dumps({"id": req_id, "cmd": cmd, "params": params}) + "\n")
            proc.stdin.flush()
            while True:
                line = proc.stdout.readline()
                assert line, f"daemon closed stdout waiting for id={req_id}"
                msg = json.loads(line)
                if msg.get("id") == req_id:
                    return msg

        try:
            r1 = rpc(1, "list", {"path": str(base)})
            entries = {e["name"]: e for e in r1["data"]["entries"]}
            assert entries["two_page.pdf"]["supports_doc_preview"] is True, entries["two_page.pdf"]
            assert entries["two_page.docx"]["supports_doc_preview"] is True, entries["two_page.docx"]
            assert entries["plain.txt"]["supports_doc_preview"] is False, entries["plain.txt"]

            d2 = rpc(2, "doc_preview_page", {"path": str(pdf_path), "page": 1, "size": 320, "slot": "inspector"})["data"]
            d3 = rpc(3, "doc_preview_page", {"path": str(pdf_path), "page": 2, "size": 320, "slot": "inspector"})["data"]
            d4 = rpc(4, "doc_preview_page", {"path": str(pdf_path), "page": 99, "size": 320, "slot": "inspector"})["data"]
            assert d2["pages"] == 2 and d2["page"] == 1 and Path(d2["thumb_path"]).read_bytes().startswith(b"\x89PNG"), d2
            assert d3["pages"] == 2 and d3["page"] == 2 and Path(d3["thumb_path"]).read_bytes().startswith(b"\x89PNG"), d3
            assert d2["thumb_path"] != d3["thumb_path"]
            assert d4["pages"] == 2 and d4["page"] == 2 and d4["thumb_path"] == d3["thumb_path"], d4

            r5 = rpc(5, "cancel_doc_preview", {"slot": "inspector"})
            assert r5["ok"] is True

            d6 = rpc(6, "doc_preview_page", {"path": str(bad_pdf), "page": 1, "size": 320, "slot": "inspector"})["data"]
            assert d6.get("unavailable") is True, d6

            if shutil.which("soffice") or shutil.which("libreoffice"):
                d7 = rpc(7, "doc_preview_page", {"path": str(docx_path), "page": 1, "size": 320, "slot": "inspector"})["data"]
                d8 = rpc(8, "doc_preview_page", {"path": str(docx_path), "page": 2, "size": 320, "slot": "inspector"})["data"]
                assert d7["converted"] is True and d7["pages"] == 2 and d7["page"] == 1, d7
                assert d8["converted"] is True and d8["pages"] == 2 and d8["page"] == 2, d8
                assert Path(d7["thumb_path"]).read_bytes().startswith(b"\x89PNG")
                assert Path(d8["thumb_path"]).read_bytes().startswith(b"\x89PNG")
                assert d7["thumb_path"] != d8["thumb_path"]
        finally:
            proc.stdin.close()
            proc.wait(timeout=5)


def main() -> None:
    test_plugin_layout_and_qml()
    test_installer_assets_and_uninstall()
    test_host_builtins_and_default_apps()
    test_cli_and_overlay_daemon_if_built()
    test_doc_preview_daemon_rpc_if_built()
    print("ALIS_FILES_CONTRACT_PASS layout, qml, overlay, daemon, doc-preview, assets, builtins, default-apps, ipc-bridges, no-nautilus")


if __name__ == "__main__":
    main()
