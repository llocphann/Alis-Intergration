#!/usr/bin/env python3
"""Silent offscreen runtime regression test for Nexus open-tab focus ordering.

Verifies that focusing an existing tab in NexusService._registerOpenTab updates
it in-place and preserves exact tab order (both unpinned and pinned tabs), while
new tabs append to the end, duplicates are deduplicated, and >16 eviction drops
only the oldest non-pinned non-active tab.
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

HOST = resolve_host_root(ROOT)

QML_HARNESS = r'''//@ pragma ShellId alis-nexus-tab-order-test
pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import Quickshell
import qs.modules.common

ShellRoot {
    id: root
    property int checks: 0

    function check(cond, msg) {
        root.checks++
        if (!cond) throw new Error(msg)
    }

    function tabPaths(svc) {
        const list = Array.isArray(svc.openTabs) ? svc.openTabs : []
        return list.map(t => String(t.relPath || ""))
    }

    Loader {
        id: svcLoader
        source: Quickshell.env("ALIS_NEXUS_SERVICE_URL")
    }

    TestCase {
        id: tc
        when: false
        optional: true

        function runAll() {
            try {
                tryCompare(Config, "ready", true, 5000)
                tryCompare(svcLoader, "status", Loader.Ready, 5000)
                const svc = svcLoader.item
                root.check(svc !== null, "NexusService failed to load")

                // Start clean
                svc.openTabs = []

                // 1. Open three tabs in order: A, B, C
                svc._registerOpenTab("notes/Alice.md", "Alice in Borderland", "markdown")
                svc._registerOpenTab("notes/Breaking.md", "Breaking Bad", "markdown")
                svc._registerOpenTab("notes/Chernobyl.md", "Chernobyl", "markdown")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/Alice.md", "notes/Breaking.md", "notes/Chernobyl.md"]),
                    "Initial order mismatch: " + JSON.stringify(root.tabPaths(svc))
                )

                // 2. Focus first tab (Alice) repeatedly — MUST stay at index 0, never swap to end!
                svc._registerOpenTab("notes/Alice.md", "Alice in Borderland", "markdown")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/Alice.md", "notes/Breaking.md", "notes/Chernobyl.md"]),
                    "Focusing index 0 tab reordered tabs: " + JSON.stringify(root.tabPaths(svc))
                )

                // 3. Focus middle tab (Breaking Bad) with updated title — MUST update in-place at index 1!
                svc._registerOpenTab("notes/Breaking.md", "Breaking Bad (Updated)", "markdown")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/Alice.md", "notes/Breaking.md", "notes/Chernobyl.md"]),
                    "Focusing index 1 tab reordered tabs: " + JSON.stringify(root.tabPaths(svc))
                )
                root.check(
                    String(svc.openTabs[1].title) === "Breaking Bad (Updated)",
                    "In-place title update failed: " + JSON.stringify(svc.openTabs[1])
                )

                // 4. Pin two tabs and verify focusing the 2nd pinned tab does NOT jump ahead of the 1st pinned tab!
                svc.togglePinTab("notes/Alice.md")
                svc.togglePinTab("notes/Chernobyl.md")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/Alice.md", "notes/Chernobyl.md", "notes/Breaking.md"]),
                    "Pinned tab ordering mismatch: " + JSON.stringify(root.tabPaths(svc))
                )
                svc._registerOpenTab("notes/Chernobyl.md", "Chernobyl", "markdown")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/Alice.md", "notes/Chernobyl.md", "notes/Breaking.md"]),
                    "Focusing 2nd pinned tab moved it ahead of 1st pinned tab: " + JSON.stringify(root.tabPaths(svc))
                )
                root.check(
                    Boolean(svc.openTabs[1].pinned) === true,
                    "Pinned flag lost during in-place focus"
                )

                // 5. Legacy duplicate entries in persisted openTabs get deduplicated while keeping first slot
                svc.openTabs = [
                    { relPath: "notes/A.md", title: "A", category: "markdown", pinned: false },
                    { relPath: "notes/B.md", title: "B", category: "markdown", pinned: false },
                    { relPath: "notes/A.md", title: "A dup", category: "markdown", pinned: false },
                    { relPath: "notes/C.md", title: "C", category: "markdown", pinned: false }
                ]
                svc._registerOpenTab("notes/A.md", "A", "markdown")
                root.check(
                    JSON.stringify(root.tabPaths(svc)) === JSON.stringify(["notes/A.md", "notes/B.md", "notes/C.md"]),
                    "Duplicate cleanup failed: " + JSON.stringify(root.tabPaths(svc))
                )

                // 6. Cap at 16 tabs evicts oldest non-pinned non-active tab
                svc.openTabs = []
                for (let i = 1; i <= 17; ++i) {
                    svc._registerOpenTab("notes/N" + i + ".md", "N" + i, "markdown")
                }
                root.check(svc.openTabs.length === 16, "Expected 16 tabs cap, got " + svc.openTabs.length)
                root.check(
                    svc.openTabs[0].relPath === "notes/N2.md" && svc.openTabs[15].relPath === "notes/N17.md",
                    "Eviction mismatch: first=" + svc.openTabs[0].relPath + " last=" + svc.openTabs[15].relPath
                )

                // 7. Focusing an existing tab in a restored >16-tab session must NOT evict or reorder tabs
                const restored = []
                for (let i = 1; i <= 18; ++i)
                    restored.push({ relPath: "notes/R" + i + ".md", title: "R" + i, category: "markdown", pinned: false })
                svc.openTabs = restored
                svc._registerOpenTab("notes/R5.md", "R5", "markdown")
                root.check(
                    svc.openTabs.length === 18 && svc.openTabs[4].relPath === "notes/R5.md" && svc.openTabs[0].relPath === "notes/R1.md",
                    "Focusing existing tab in >16 restored session altered tabs: len=" + svc.openTabs.length
                )

                // 8. External category is ignored
                const beforeLen = svc.openTabs.length
                svc._registerOpenTab("external/foo.pdf", "Foo", "external")
                root.check(svc.openTabs.length === beforeLen, "External category should not register tab")

                console.info("NEXUS_TAB_ORDER_PASS", "checks=" + root.checks)
            } catch (err) {
                console.error("NEXUS_TAB_ORDER_FAIL", err.message, err.stack || "")
            }
            Qt.quit()
        }
    }

    Timer {
        interval: 80
        running: true
        onTriggered: tc.runAll()
    }
}
'''


def main() -> int:
    if HOST is None:
        print("SKIP: Alis host root not found")
        return 0
    if not shutil.which("qs"):
        print("SKIP: qs binary not found")
        return 0

    with tempfile.TemporaryDirectory(prefix="alis-nexus-tab-order-") as tmp:
        tmp_path = Path(tmp)
        for entry in ["modules", "services", "GlobalStates.qml", "qmldir", "assets", "scripts", "defaults", "translations"]:
            src = HOST / entry
            if src.exists():
                (tmp_path / entry).symlink_to(src)
        (tmp_path / "shell.qml").write_text(QML_HARNESS, encoding="utf-8")

        cfg_dir = tmp_path / "config" / "alis"
        cfg_dir.mkdir(parents=True, exist_ok=True)
        cfg = json.loads((HOST / "defaults" / "config.json").read_text(encoding="utf-8"))
        cfg["panelFamily"] = "abyss"
        (cfg_dir / "config.json").write_text(json.dumps(cfg), encoding="utf-8")

        env = os.environ.copy()
        env.pop("WAYLAND_DISPLAY", None)
        env.pop("DISPLAY", None)
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["QT_QUICK_BACKEND"] = "software"
        env["XDG_CONFIG_HOME"] = str(tmp_path / "config")
        env["XDG_STATE_HOME"] = str(tmp_path / "state")
        env["XDG_CACHE_HOME"] = str(tmp_path / "cache")
        env["ALIS_NEXUS_DISABLE_XDG_OPEN"] = "1"
        env["ALIS_NEXUS_SERVICE_URL"] = (ROOT / "plugins/nexus/services/NexusService.qml").as_uri()

        proc = subprocess.run(
            ["qs", "-p", str(tmp_path / "shell.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=25,
        )
        out = (proc.stdout or "") + "\n" + (proc.stderr or "")
        if proc.returncode != 0 or "NEXUS_TAB_ORDER_PASS" not in out or "NEXUS_TAB_ORDER_FAIL" in out:
            print(out)
            return 1
        print("NEXUS_TAB_ORDER_PASS")
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
