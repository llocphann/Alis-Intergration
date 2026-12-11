#!/usr/bin/env python3
"""100% silent offscreen regression suite for Wave Boost QOL in Alis-Intergration:
1. Alis Files Overlay: Ctrl+Shift+T ReopenClosedTab LIFO stack (cap 20), split-half close tracking,
   Command Palette entry, and trashPaths/restorePaths refresh on partial/error responses.
2. Nexus: Ctrl+Shift+T / workspace:undo-close-pane in shortcutCatalog, LIFO closedTabs (cap 20),
   and skipping deleted notes when reopening.
3. Local Music (DashboardMusic): Ctrl+F before input-focus guard, Left/Right +/-5s and
   Shift+Left/Right +/-15s via seek(absoluteSeconds) without stealing keys from Slider,
   S Shuffle, R Repeat, and -/= Volume +/-5%.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from integration_test_host import resolve_host_root  # noqa: E402


def test_source_contracts() -> None:
    svc = (ROOT / "plugins/alis_files/services/AlisFilesService.qml").read_text(encoding="utf-8")
    assert "function reopenClosedTab(): bool" in svc
    assert '"resolve_reopen_tab"' in svc
    assert "next.length > 20" in svc
    ws = (ROOT / "plugins/alis_files/modules/files/AlisFilesOverlayWorkspace.qml").read_text(encoding="utf-8")
    assert "if (key === Qt.Key_T && shift) { if (root.portalActive) return true; root.files.reopenClosedTab(); return true; }" in ws
    assert "Reopen Closed Tab (Ctrl+Shift+T)" in ws

    win_rs = (ROOT / "plugins/alis_files/native/src/ui/window.rs").read_text(encoding="utf-8")
    assert "KeyCommand::ReopenClosedTab => self.reopen_closed_tab()" in win_rs
    assert "trash_batch_partial(&paths)" in win_rs

    nexus = (ROOT / "plugins/nexus/services/NexusService.qml").read_text(encoding="utf-8")
    assert '"obsidianId": "workspace:undo-close-pane"' in nexus
    assert '"defaultKey": "Ctrl+Shift+T"' in nexus


def test_qml_runtime_offscreen() -> None:
    if not shutil.which("qs"):
        print("SKIP: qs unavailable")
        return
    host_root = resolve_host_root(ROOT)
    if host_root is None:
        print("SKIP: Alis host checkout unavailable")
        return

    qml_code = r'''
import QtQuick
import QtQuick.Controls
import QtTest
import Quickshell
import qs
import qs.modules.common
import qs.services
import "optional/alis-intergration/plugins/alis_files/services" as FilesSvc
import "optional/alis-intergration/plugins/alis_files/modules/files" as FilesMod
import "optional/alis-intergration/plugins/nexus/services" as NexusSvc
import "optional/alis-intergration/plugins/local_music/modules/dashboard" as MusicMod

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property int ticks: 0
    property bool done: false
    function fail(msg) {
        throw new Error(msg);
    }
    function findObj(node, name) {
        if (!node) return null;
        if (node.objectName === name) return node;
        const kids = node.children ?? node.data ?? [];
        for (let i = 0; i < kids.length; ++i) {
            const hit = findObj(kids[i], name);
            if (hit) return hit;
        }
        return null;
    }

    FilesSvc.AlisFilesService {
        id: filesSvc
    }

    NexusSvc.NexusService {
        id: nexusSvc
    }

    QtObject {
        id: fakeMusic
        property var libraryTracks: [
            { uri: "a.flac", folder: "F", title: "Alpha", artist: "Art", genre: "Jazz" }
        ]
        property var playlists: []
        property var activeQueue: [libraryTracks[0]]
        property int currentIndex: 0
        property real volume: 0.50
        property real currentPosition: 30
        property real currentDuration: 120
        property bool playing: false
        property bool hasCurrentTrack: true
        property bool available: true
        property string error: ""
        property string currentTitle: "Alpha"
        property string currentArtist: "Art"
        property bool shuffleMode: false
        property int repeatMode: 0
        property var localLyricsLines: []
        property int localLyricsActiveIndex: -1
        property bool lyricsUiVisible: false
        property real lastSeek: -1
        property int shuffleCalls: 0
        property int repeatCalls: 0
        function seek(s) { lastSeek = s; currentPosition = s; }
        function setVolume(v) { volume = v; }
        function toggleShuffle() { shuffleCalls++; shuffleMode = !shuffleMode; }
        function cycleRepeatMode() { repeatCalls++; repeatMode = (repeatMode + 1) % 3; }
        function togglePlaying() { playing = !playing; }
        function next() {}
        function previous() {}
    }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 1000
        implicitHeight: 680
        color: "#0e151b"

        FilesMod.AlisFilesOverlayWorkspace {
            id: filesWs
            width: 800
            height: 500
            files: filesSvc
            visible: false
        }

        MusicMod.DashboardMusic {
            id: musicView
            anchors.fill: parent
            presentationActive: true
            backend: fakeMusic
        }

        TestCase {
            id: tc
            when: false
            optional: true
            function runChecks() {
                try {
                    tryCompare(Config, "ready", true, 5000);
                    // 1. Alis Files Overlay ReopenClosedTab LIFO + cap 20 + Ctrl+Shift+T + palette
                    filesSvc.daemonReady = false;
                    filesSvc.tabs = [
                        filesSvc._makeTabSlot("/tmp/dir0", ""),
                        filesSvc._makeTabSlot("/tmp/dir1", ""),
                        filesSvc._makeTabSlot("/tmp/dir2", "")
                    ];
                    filesSvc.activeTab = 2;
                    filesSvc.closedTabs = [];
                    filesSvc.closeTab(2);
                    filesSvc.closeTab(1);
                    if (filesSvc.closedTabs.length !== 2 || filesSvc.closedTabs[1] !== "/tmp/dir1")
                        root.fail("AlisFilesService closedTabs did not record closed tabs in LIFO order: " + JSON.stringify(filesSvc.closedTabs));
                    filesSvc.portalActive = true;
                    if (!filesWs.portalActive)
                        root.fail("AlisFilesOverlayWorkspace did not reflect filesSvc.portalActive=true");
                    const tabsLenBeforePortal = filesSvc.tabs.length;
                    const activePathBeforePortal = filesSvc.tabs[filesSvc.activeTab].path;
                    if (!filesWs.forwardKeyEvent({ key: Qt.Key_T, modifiers: Qt.ControlModifier | Qt.ShiftModifier }))
                        root.fail("Ctrl+Shift+T not consumed by AlisFilesOverlayWorkspace while portalActive=true");
                    if (filesSvc.closedTabs.length !== 2 || filesSvc.closedTabs[0] !== "/tmp/dir2" || filesSvc.closedTabs[1] !== "/tmp/dir1"
                        || filesSvc.tabs.length !== tabsLenBeforePortal
                        || filesSvc.tabs[filesSvc.activeTab].path !== activePathBeforePortal)
                        root.fail("Ctrl+Shift+T popped closedTabs or mutated tabs while portalActive=true: closedTabs="
                            + JSON.stringify(filesSvc.closedTabs) + " tabs=" + filesSvc.tabs.length);
                    filesSvc.portalActive = false;
                    if (filesWs.portalActive)
                        root.fail("AlisFilesOverlayWorkspace did not reflect filesSvc.portalActive=false");
                    if (!filesWs.forwardKeyEvent({ key: Qt.Key_T, modifiers: Qt.ControlModifier | Qt.ShiftModifier }))
                        root.fail("Ctrl+Shift+T not handled by AlisFilesOverlayWorkspace");
                    if (filesSvc.tabs[filesSvc.activeTab].path !== "/tmp/dir1" || filesSvc.closedTabs.length !== 1)
                        root.fail("Ctrl+Shift+T did not reopen /tmp/dir1 first, got: " + filesSvc.tabs[filesSvc.activeTab].path);
                    if (!filesSvc.reopenClosedTab() || filesSvc.tabs[filesSvc.activeTab].path !== "/tmp/dir2")
                        root.fail("Second reopenClosedTab did not restore /tmp/dir2");
                    if (filesSvc.reopenClosedTab())
                        root.fail("reopenClosedTab should return false when stack is empty");
                    for (let i = 0; i < 25; ++i)
                        filesSvc._pushClosedTab("/tmp/cap-" + i);
                    if (filesSvc.closedTabs.length !== 20 || filesSvc.closedTabs[0] !== "/tmp/cap-5")
                        root.fail("AlisFilesService closedTabs cap 20 broken: len=" + filesSvc.closedTabs.length + " first=" + filesSvc.closedTabs[0]);
                    const pal = filesWs.buildPaletteItems();
                    if (!pal.some(p => String(p.title).indexOf("Reopen Closed Tab") >= 0))
                        root.fail("AlisFilesOverlayWorkspace Command Palette missing Reopen Closed Tab");

                    // 2. Nexus ReopenClosedTab + Ctrl+Shift+T + workspace:undo-close-pane + skip deleted
                    const catEntry = nexusSvc.shortcutCatalog.find(c => c.id === "reopenClosedTab");
                    if (!catEntry || catEntry.obsidianId !== "workspace:undo-close-pane" || catEntry.defaultKey !== "Ctrl+Shift+T")
                        root.fail("Nexus shortcutCatalog missing reopenClosedTab / workspace:undo-close-pane");
                    nexusSvc.flatFiles = [
                        { relPath: "notes/a.md", stem: "a" },
                        { relPath: "notes/b.md", stem: "b" }
                    ];
                    nexusSvc.openTabs = [
                        { relPath: "notes/a.md", title: "a", category: "markdown", pinned: false },
                        { relPath: "notes/b.md", title: "b", category: "markdown", pinned: false },
                        { relPath: "notes/deleted.md", title: "deleted", category: "markdown", pinned: false }
                    ];
                    nexusSvc.closedTabs = [];
                    nexusSvc.closeTab("notes/a.md");
                    nexusSvc.closeTab("notes/b.md");
                    nexusSvc.closeTab("notes/deleted.md");
                    const handled = nexusSvc.handleKeyEvent({ key: Qt.Key_T, modifiers: Qt.ControlModifier | Qt.ShiftModifier, text: "T" });
                    if (!handled || nexusSvc.vimStatusMessage !== "Reopened: notes/b.md")
                        root.fail("Nexus Ctrl+Shift+T did not skip deleted.md and reopen notes/b.md: handled=" + handled + " msg=" + nexusSvc.vimStatusMessage);
                    if (!nexusSvc.reopenClosedTab() || nexusSvc.vimStatusMessage !== "Reopened: notes/a.md")
                        root.fail("Second Nexus reopenClosedTab did not restore notes/a.md: " + nexusSvc.vimStatusMessage);
                    if (nexusSvc.reopenClosedTab())
                        root.fail("Nexus reopenClosedTab should return false when empty");
                    // Empty stack Ctrl+Shift+T must still consume the shortcut via handleKeyEvent (not leak)
                    nexusSvc.vimStatusMessage = "";
                    const handledEmpty = nexusSvc.handleKeyEvent({ key: Qt.Key_T, modifiers: Qt.ControlModifier | Qt.ShiftModifier, text: "T" });
                    if (!handledEmpty || nexusSvc.vimStatusMessage !== "No recently closed tabs")
                        root.fail("Nexus Ctrl+Shift+T on empty stack leaked event or missed status: handled=" + handledEmpty + " msg=" + nexusSvc.vimStatusMessage);
                    for (let j = 0; j < 25; ++j)
                        nexusSvc._pushClosedTab("notes/n" + j + ".md");
                    if (nexusSvc.closedTabs.length !== 20 || nexusSvc.closedTabs[0] !== "notes/n5.md")
                        root.fail("Nexus closedTabs cap 20 broken: len=" + nexusSvc.closedTabs.length);

                    // 3. DashboardMusic real Qt keyboard shortcuts
                    musicView.forceActiveFocus();
                    wait(30);
                    keyClick(Qt.Key_Right);
                    if (Math.abs(fakeMusic.lastSeek - 35) > 0.01)
                        root.fail("Right did not seek +5s: " + fakeMusic.lastSeek);

                    keyClick(Qt.Key_Right, Qt.ShiftModifier);
                    if (Math.abs(fakeMusic.lastSeek - 50) > 0.01)
                        root.fail("Shift+Right did not seek +15s: " + fakeMusic.lastSeek);

                    keyClick(Qt.Key_Left);
                    if (Math.abs(fakeMusic.lastSeek - 45) > 0.01)
                        root.fail("Left did not seek -5s: " + fakeMusic.lastSeek);

                    keyClick(Qt.Key_Left, Qt.ShiftModifier);
                    if (Math.abs(fakeMusic.lastSeek - 30) > 0.01)
                        root.fail("Shift+Left did not seek -15s: " + fakeMusic.lastSeek);

                    keyClick(Qt.Key_S);
                    if (fakeMusic.shuffleCalls !== 1)
                        root.fail("S did not toggle shuffle");

                    keyClick(Qt.Key_R);
                    if (fakeMusic.repeatCalls !== 1)
                        root.fail("R did not cycle repeat");

                    keyClick(Qt.Key_Minus);
                    if (Math.abs(fakeMusic.volume - 0.45) > 0.001)
                        root.fail("Minus did not reduce volume by 5%: " + fakeMusic.volume);

                    keyClick(Qt.Key_Equal);
                    if (Math.abs(fakeMusic.volume - 0.50) > 0.001)
                        root.fail("Equal did not increase volume by 5%: " + fakeMusic.volume);

                    // Slider focus guard: Right/Left must NOT trigger seek when volume Slider has focus
                    const sliders = [];
                    (function collectSliders(n) {
                        if (!n) return;
                        if (n instanceof Slider) sliders.push(n);
                        const ks = n.children ?? n.data ?? [];
                        for (let k = 0; k < ks.length; ++k) collectSliders(ks[k]);
                    })(musicView);
                    if (sliders.length < 2) root.fail("Expected seek + volume Sliders in DashboardMusic, found " + sliders.length);
                    const volSlider = sliders[sliders.length - 1];
                    volSlider.forceActiveFocus();
                    wait(20);
                    const seekBeforeSlider = fakeMusic.lastSeek;
                    keyClick(Qt.Key_Right);
                    keyClick(Qt.Key_Right, Qt.ShiftModifier);
                    if (fakeMusic.lastSeek !== seekBeforeSlider)
                        root.fail("DashboardMusic stole Left/Right or Shift+Right from focused volume Slider: before=" + seekBeforeSlider + " after=" + fakeMusic.lastSeek);

                    // Seek clamping boundaries (0 and duration) and volume clamping (0 and 1)
                    volSlider.focus = false;
                    musicView.forceActiveFocus();
                    wait(20);
                    fakeMusic.currentPosition = 3;
                    keyClick(Qt.Key_Left, Qt.ShiftModifier);
                    if (fakeMusic.lastSeek !== 0)
                        root.fail("Shift+Left near start did not clamp seek to 0: " + fakeMusic.lastSeek);
                    fakeMusic.currentPosition = 115;
                    keyClick(Qt.Key_Right, Qt.ShiftModifier);
                    if (fakeMusic.lastSeek !== 120)
                        root.fail("Shift+Right near end did not clamp seek to duration 120: " + fakeMusic.lastSeek);
                    fakeMusic.volume = 0.02;
                    keyClick(Qt.Key_Minus);
                    if (fakeMusic.volume !== 0)
                        root.fail("Minus near 0 did not clamp volume to 0: " + fakeMusic.volume);
                    fakeMusic.volume = 0.98;
                    keyClick(Qt.Key_Equal);
                    if (fakeMusic.volume !== 1)
                        root.fail("Equal near 1 did not clamp volume to 1: " + fakeMusic.volume);

                    // Ctrl+F / Slash must NOT focus obscured searchField while ambientOpen is true
                    musicView.ambientOpen = true;
                    musicView.forceActiveFocus();
                    wait(20);
                    keyClick(Qt.Key_F, Qt.ControlModifier);
                    keyClick(Qt.Key_Slash);
                    wait(20);
                    const fiAmb = musicView.Window.activeFocusItem;
                    if (fiAmb && fiAmb.objectName === "musicSearch")
                        root.fail("Ctrl+F or Slash stole focus into obscured musicSearch while ambientOpen=true");
                    const playBeforeAmb = fakeMusic.playing;
                    keyClick(Qt.Key_Space);
                    wait(20);
                    if (fakeMusic.playing === playBeforeAmb)
                        root.fail("Space stopped working in ambientOpen after Ctrl+F");
                    musicView.ambientOpen = false;
                    musicView.forceActiveFocus();
                    wait(20);

                    // Ctrl+F focuses searchField even when a TextInput already has focus
                    keyClick(Qt.Key_F, Qt.ControlModifier);
                    wait(20);
                    const fi1 = musicView.Window.activeFocusItem;
                    if (!(fi1 instanceof TextInput) && !(fi1 instanceof TextEdit))
                        root.fail("Ctrl+F did not focus DashboardMusic searchField: " + fi1);
                    fi1.text = "alpha";
                    fi1.cursorPosition = 0;
                    keyClick(Qt.Key_F, Qt.ControlModifier);
                    wait(20);
                    if (String(fi1.selectedText ?? "") !== "alpha")
                        root.fail("Ctrl+F while searchField focused did not selectAll(): '" + String(fi1.selectedText ?? "") + "'");

                    console.log("INT_BOOST_QOL_PASS");
                } catch (e) {
                    console.error("INT_BOOST_QOL_FAIL: " + String(e));
                }
                root.done = true;
                shutdownTimer.start();
            }
        }
    }

    Timer {
        id: shutdownTimer
        interval: 30
        repeat: false
        onTriggered: Qt.quit()
    }

    Timer {
        interval: 150
        running: true
        repeat: false
        onTriggered: tc.runChecks()
    }
}
'''

    with tempfile.TemporaryDirectory(prefix="int-boost-qol-") as td:
        tmp = Path(td)
        shell_dir = tmp / "shell"
        shell_dir.mkdir()
        for entry in ("modules", "services", "GlobalStates.qml", "qmldir", "assets", "defaults", "translations"):
            src = host_root / entry
            if src.exists():
                (shell_dir / entry).symlink_to(src)
        opt = shell_dir / "optional" / "alis-intergration"
        opt.parent.mkdir(parents=True)
        opt.symlink_to(ROOT)
        (shell_dir / "shell.qml").write_text(qml_code, encoding="utf-8")

        cfg_dir = tmp / "cfg" / "alis"
        cfg_dir.mkdir(parents=True)
        opts = json.loads((host_root / "defaults/config.json").read_text(encoding="utf-8"))
        opts["panelFamily"] = "abyss"
        (cfg_dir / "config.json").write_text(json.dumps(opts), encoding="utf-8")

        sys.path.insert(0, str(host_root / "scripts"))
        from native_test_session import private_wayland, run_qs  # noqa: E402
        with private_wayland(tmp / "wl", isolate_xdg=False) as wl_env:
            if not wl_env:
                print("SKIP: private Wayland session unavailable")
                return
            env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY", "NIRI_SOCKET")}
            for k in ("WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "QT_QPA_PLATFORM"):
                if k in wl_env:
                    env[k] = wl_env[k]
            env.update(
                QT_QUICK_BACKEND="software",
                QT_QUICK_CONTROLS_STYLE="Basic",
                QT_NO_XDG_DESKTOP_PORTAL="1",
                NIRI_SOCKET=str(tmp / "no-niri.sock"),
                XDG_CONFIG_HOME=str(tmp / "cfg"),
                XDG_STATE_HOME=str(tmp / "state"),
                XDG_CACHE_HOME=str(tmp / "cache"),
                XDG_DATA_HOME=str(tmp / "data"),
                ALIS_NEXUS_HEADLESS_SERVICE_ONLY="1",
            )
            proc = run_qs(shell_dir, env, timeout=25)
        out = proc.stdout + "\n" + (proc.stderr or "")
        bad = ("INT_BOOST_QOL_FAIL", "ReferenceError:", "TypeError:", "SyntaxError:", "Binding loop", "Unable to assign")
        if proc.returncode != 0 or "INT_BOOST_QOL_PASS" not in out or any(b in out for b in bad):
            print(out[-8000:])
            raise SystemExit(1)


if __name__ == "__main__":
    test_source_contracts()
    test_qml_runtime_offscreen()
    print("PASS: Alis-Intergration boost QOL (Alis Files/Nexus Ctrl+Shift+T & DashboardMusic shortcuts)")
