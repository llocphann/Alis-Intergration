#!/usr/bin/env python3
"""Offscreen runtime contract test for ExerciseDemoStage demo3d/manifest.json resolution & fallback."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile

from integration_test_host import resolve_host_root

ROOT = Path(__file__).resolve().parents[1]
HOST = resolve_host_root(ROOT)
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import run_qs  # noqa: E402

spec = importlib.util.spec_from_file_location("installer", ROOT / "scripts/install.py")
installer = importlib.util.module_from_spec(spec)
assert spec and spec.loader
spec.loader.exec_module(installer)

HARNESS_QML = r"""
pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false

    Window {
        id: win
        visible: true
        width: 480
        height: 420

        Loader {
            id: stageLoader
            anchors.fill: parent
            active: false
            source: AlisIntergration.packageRoot.length > 0
                ? ("file://" + AlisIntergration.packageRoot + "/plugins/exercises_tracker/modules/dashboard/components/ExerciseDemoStage.qml")
                : ""
        }
    }

    TestCase {
        id: test
        when: false
        optional: true

        function check(cond, msg) {
            if (!cond)
                throw new Error(msg)
        }

        function run() {
            try {
                tryCompare(Config, "ready", true, 5000)
                tryVerify(() => AlisIntergration.available && AlisIntergration.packageRoot.length > 0, 5000)

                stageLoader.active = true
                tryVerify(() => stageLoader.status === Loader.Ready && stageLoader.item !== null, 5000)
                const stage = stageLoader.item
                tryVerify(() => stage.demo3dManifest !== null, 3000)

                // (a) Pilot override via exerciseMeta.id
                stage.exerciseMeta = { id: "Bodyweight_Squat", name: "Bodyweight Squat" }
                stage.previewUrl = "file:///tmp/x/Bodyweight_Squat-preview.webp"
                stage.animationUrl = "file:///tmp/x/Bodyweight_Squat.gif"
                tryVerify(() => stage.anchorsData !== null, 3000)
                check(String(stage.effectiveAnimationUrl).endsWith("demo3d/Bodyweight_Squat.webp"),
                    "Expected demo3d anim override, got " + stage.effectiveAnimationUrl)
                check(String(stage.anchorsPath).endsWith("demo3d/Bodyweight_Squat.anchors.json"),
                    "Expected demo3d anchors override, got " + stage.anchorsPath)
                check(stage.effectiveSourceMode === "vault", "Expected vault mode for pilot")
                check(stage.anchorsData.status === "render3d", "Expected status=render3d, got " + stage.anchorsData.status)

                // (b) Non-pilot real-photo fallback preserved
                stage.exerciseMeta = { id: "Not_A_Pilot", name: "Seated Cable Rows" }
                stage.previewUrl = ""
                stage.animationUrl = "file:///tmp/x/Foo.gif"
                check(String(stage.effectiveAnimationUrl) === "file:///tmp/x/Foo.gif",
                    "Expected vault URL preserved, got " + stage.effectiveAnimationUrl)
                check(String(stage.anchorsPath) === "file:///tmp/x/Foo.anchors.json",
                    "Expected .anchors.json fallback, got " + stage.anchorsPath)
                check(stage.effectiveSourceMode === "vault", "Expected vault mode for non-pilot gif")

                // (c) No meta and no URLs -> clean mode
                stage.exerciseMeta = null
                stage.previewUrl = ""
                stage.animationUrl = ""
                check(stage.effectiveSourceMode === "clean", "Expected clean mode, got " + stage.effectiveSourceMode)

                // (d) Pilot resolved only via animationUrl basename
                stage.exerciseMeta = ({})
                stage.previewUrl = ""
                stage.animationUrl = "file:///tmp/x/Dumbbell_Bicep_Curl.gif"
                check(String(stage.effectiveAnimationUrl).endsWith("demo3d/Dumbbell_Bicep_Curl.webp"),
                    "Expected basename override, got " + stage.effectiveAnimationUrl)
                check(String(stage.anchorsPath).endsWith("demo3d/Dumbbell_Bicep_Curl.anchors.json"),
                    "Expected basename anchors override, got " + stage.anchorsPath)

                console.info("EXERCISE_DEMO3D_MANIFEST_PASS")
            } catch (err) {
                console.error("EXERCISE_DEMO3D_MANIFEST_FAIL", err.message, err.stack)
            }
            Qt.quit()
        }
    }

    Timer {
        interval: 120
        running: true
        repeat: false
        onTriggered: test.run()
    }
}
"""


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="alis-demo3d-test-") as tmp:
        private = Path(tmp)
        shell = private / "shell"
        shell.mkdir()
        for entry in ("services", "modules", "GlobalStates.qml", "qmldir", "scripts", "defaults", "translations", "assets"):
            (shell / entry).symlink_to(HOST / entry)

        package = private / "data/alis-intergration/releases/fixture"
        package.parent.mkdir(parents=True)
        installer.assemble(ROOT, package, "d" * 40)
        (private / "data/alis-intergration/current").symlink_to("releases/fixture")

        config_dir = private / "config/alis"
        config_dir.mkdir(parents=True)
        options = json.loads((HOST / "defaults/config.json").read_text(encoding="utf-8"))
        options["integrations"]["alisIntergration"] = {
            "tlp": False, "thinkfan": False, "nexus": False, "spaced_repetition": False, "exercises_tracker": True,
        }
        (config_dir / "config.json").write_text(json.dumps(options), encoding="utf-8")
        (shell / "shell.qml").write_text(HARNESS_QML, encoding="utf-8")

        env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY", "QSG_RHI_BACKEND")}
        env.update(
            QT_QPA_PLATFORM="offscreen",
            QT_QUICK_BACKEND="software",
            HOME=str(private),
            XDG_CONFIG_HOME=str(private / "config"),
            XDG_DATA_HOME=str(private / "data"),
            XDG_STATE_HOME=str(private / "state"),
            XDG_CACHE_HOME=str(private / "cache"),
        )
        res = run_qs(shell, env, timeout=30)
        bad = ("EXERCISE_DEMO3D_MANIFEST_FAIL", "ReferenceError", "TypeError")
        if res.returncode != 0 or "EXERCISE_DEMO3D_MANIFEST_PASS" not in res.stdout or any(t in res.stdout for t in bad):
            print(res.stdout)
            raise SystemExit(1)
        print("EXERCISE_DEMO3D_MANIFEST_PASS")


if __name__ == "__main__":
    main()
