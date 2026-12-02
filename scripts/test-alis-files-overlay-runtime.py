#!/usr/bin/env python3
"""Exercise live AlisFilesService + AlisFilesOverlayWorkspace against real alis-files daemon in private Wayland."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
from integration_test_host import resolve_host_root

HOST = Path(os.environ.get("ALIS_ROOT", str(resolve_host_root(ROOT))))
PLUGIN = Path(os.environ.get("ALIS_FILES_PLUGIN", str(ROOT))).resolve()
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import private_wayland, run_qs


def resolve_alis_files_bin(cargo_target: Path) -> Path:
    candidates = [
        cargo_target / "release" / "alis-files",
        cargo_target / "debug" / "alis-files",
    ]
    existing = [p for p in candidates if p.is_file() and os.access(p, os.X_OK)]
    if existing:
        existing.sort(key=lambda p: p.stat().st_mtime, reverse=True)
        return existing[0]
    manifest = PLUGIN / "plugins/alis_files/native/Cargo.toml"
    build_env = dict(os.environ, CARGO_TARGET_DIR=str(cargo_target))
    subprocess.run(
        ["cargo", "build", "--manifest-path", str(manifest), "--locked"],
        env=build_env,
        check=True,
    )
    built = cargo_target / "debug" / "alis-files"
    if not built.is_file():
        raise SystemExit(f"Expected built alis-files binary at {built}")
    return built


def qml_quote(text: str) -> str:
    return json.dumps(text)


def main() -> int:
    cargo_target = Path(
        os.environ.get("CARGO_TARGET_DIR")
        or (Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "alis" / "cargo-target")
    )
    bin_source = resolve_alis_files_bin(cargo_target)

    with tempfile.TemporaryDirectory(prefix="alis-files-overlay-") as name:
        private = Path(name)
        shell = private / "shell"
        shell.mkdir()
        for entry in ("services", "modules", "GlobalStates.qml", "qmldir", "scripts", "defaults", "translations", "assets"):
            (shell / entry).symlink_to(HOST / entry)

        bin_dir = private / "bin"
        bin_dir.mkdir()
        local_bin = bin_dir / "alis-files"
        local_bin.symlink_to(bin_source)

        fixture_dir = private / "workspace"
        (fixture_dir / "sub").mkdir(parents=True)
        (fixture_dir / "alpha.txt").write_text("alpha payload\n", encoding="utf-8")
        (fixture_dir / "beta.md").write_text("# Beta Note\n", encoding="utf-8")
        (fixture_dir / "sub" / "nested.txt").write_text("nested payload\n", encoding="utf-8")

        options = json.loads((HOST / "defaults/config.json").read_text(encoding="utf-8"))
        options["bar"]["weather"]["enable"] = False
        for rel in ("config/alis", "config/quickshell/alis"):
            folder = private / rel
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "config.json").write_text(json.dumps(options), encoding="utf-8")

        qml = r'''import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common

ShellRoot {
    Component.onCompleted: Quickshell.watchFiles = false
    FloatingWindow {
        visible: true
        implicitWidth: 1280
        implicitHeight: 820
        Loader {
            id: svc
            source: __PLUGIN__ + "/plugins/alis_files/services/AlisFilesService.qml"
        }
        Loader {
            id: ws
            anchors.fill: parent
            source: __PLUGIN__ + "/plugins/alis_files/modules/files/AlisFilesOverlayWorkspace.qml"
            onLoaded: item.files = svc.item
        }
    }
    TestCase {
        id: tc
        when: false
        optional: true
        function check(name, pass, value) {
            console.info("FILES_CHECK", JSON.stringify({ name: name, status: pass ? "PASS" : "FAIL", actual: value }));
            if (!pass)
                throw Error(name + ": " + JSON.stringify(value));
        }
        function run() {
            try {
                tryCompare(Config, "ready", true, 6000);
                tryCompare(svc, "status", Loader.Ready, 6000);
                tryCompare(ws, "status", Loader.Ready, 6000);
                const f = svc.item;
                const w = ws.item;
                w.files = f;
                f.binaryPath = __BIN_PATH__;

                f.openOverlay(__FIXTURE_DIR__);
                tryCompare(f, "isOpen", true, 3000);
                tryCompare(f, "daemonReady", true, 8000);
                tryCompare(f, "currentPath", __FIXTURE_DIR__, 5000);
                tryVerify(() => (f.entries?.length ?? 0) >= 3, 5000);
                check("daemon-ready-and-listed", f.daemonReady && f.entries.length >= 3, {
                    ready: f.daemonReady,
                    count: f.entries.length,
                    path: f.currentPath
                });

                const srvBtn = findChild(w, "alisFilesConnectServerBtn");
                check("connect-server-button-present", Boolean(srvBtn && srvBtn.visible), { found: Boolean(srvBtn) });
                w.beginPrompt("connectServer", "", "");
                tryCompare(w, "promptMode", "connectServer", 2000);
                check("connect-server-prompt-escape", w.handleEscape() && w.promptMode === "", { mode: w.promptMode });

                f.toggleSplitView();
                tryCompare(f, "splitOpen", true, 5000);
                tryVerify(() => (f.secondaryEntries?.length ?? 0) >= 3, 5000);
                check("split-view-opened", f.splitOpen && f.secondaryEntries.length >= 3, {
                    splitOpen: f.splitOpen,
                    secCount: f.secondaryEntries.length
                });
                f.toggleSplitView();
                tryCompare(f, "splitOpen", false, 5000);
                check("split-view-closed", !f.splitOpen, { splitOpen: f.splitOpen });

                f.analyzeDiskUsage(__FIXTURE_DIR__);
                tryVerify(() => Boolean(f.diskUsageBusy || f.diskUsageData), 4000);
                f.cancelDiskUsage();
                wait(80);
                check("disk-usage-cancel-rpc-safe", true, { busy: f.diskUsageBusy });

                f.passwordPromptArchivePath = __FIXTURE_DIR__ + "/locked.zip";
                f.passwordPromptIntoSubfolder = true;
                f.passwordPromptWrongPassword = true;
                f.passwordPromptNonce += 1;
                tryCompare(w, "promptMode", "extractPassword", 2000);
                check("password-prompt-opened", w.promptMode === "extractPassword", { mode: w.promptMode });
                w.handleEscape();
                tryCompare(w, "promptMode", "", 2000);
                tryCompare(f, "passwordPromptArchivePath", "", 2000);
                check("password-prompt-escaped", w.promptMode === "" && f.passwordPromptArchivePath === "", {});

                f.lastOcrSourcePath = __FIXTURE_DIR__ + "/alpha.txt";
                f.lastOcrText = "Sample OCR text";
                f.ocrResultOpen = true;
                const ocrModal = findChild(w, "alisFilesOcrModal");
                tryVerify(() => Boolean(ocrModal && ocrModal.visible), 2000);
                check("ocr-modal-visible", Boolean(ocrModal && ocrModal.visible), {});
                w.handleEscape();
                tryCompare(f, "ocrResultOpen", false, 2000);
                check("ocr-modal-escaped", !f.ocrResultOpen, {});

                f.close();
                tryCompare(f, "isOpen", false, 2000);
                check("overlay-closed-cleanly", !f.isOpen, {});

                console.info("FILES_OVERLAY_DONE");
                Qt.quit();
            } catch (error) {
                console.error("FILES_OVERLAY_ABORT", error.message, error.stack);
                Qt.exit(1);
            }
        }
    }
    Timer { interval: 600; running: true; onTriggered: tc.run() }
}
'''
        qml = (
            qml.replace("__PLUGIN__", qml_quote(str(PLUGIN)))
            .replace("__BIN_PATH__", qml_quote(str(local_bin)))
            .replace("__FIXTURE_DIR__", qml_quote(str(fixture_dir)))
        )
        (shell / "shell.qml").write_text(qml, encoding="utf-8")

        with private_wayland(private) as env:
            if env is None:
                raise SystemExit("SKIP: private native compositor unavailable")
            env = dict(
                env,
                QT_QUICK_BACKEND="software",
                ALIS_DISABLE_XDG_OPEN="1",
                PATH=f"{bin_dir}{os.pathsep}{env.get('PATH', os.environ.get('PATH', ''))}",
            )
            result = run_qs(shell, env, timeout=30)

        checks = [json.loads(s) for s in re.findall(r"FILES_CHECK (\{[^\n]+\})", result.stdout)]
        receipt = {
            "scope": "Real AlisFilesService + AlisFilesOverlayWorkspace + alis-files daemon in private native Wayland",
            "exit": result.returncode,
            "complete": "FILES_OVERLAY_DONE" in result.stdout,
            "checks": checks,
        }
        print(json.dumps(receipt, indent=2))
        if (
            result.returncode != 0
            or not receipt["complete"]
            or not checks
            or any(c["status"] != "PASS" for c in checks)
        ):
            print(result.stdout, file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
