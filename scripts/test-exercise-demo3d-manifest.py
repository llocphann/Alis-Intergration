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

                // (e) Merged 3D archetype sprite sheet + live muscle mask resolution for Cable Woodchopper
                stage.prefer3DArchetype = true
                stage.exerciseMeta = {
                    name: "Cable Woodchopper",
                    equipment: "cable",
                    primaryMuscles: ["obliques", "abdominals"],
                    secondaryMuscles: ["shoulders"]
                }
                stage.primaryMuscles = ["obliques", "abdominals"]
                stage.secondaryMuscles = ["shoulders"]
                stage.steps = [
                    "Stand sideways to a high cable pulley and grip the handle with both hands.",
                    "Rotate torso diagonally across hips with arms extended.",
                    "Control the return smoothly without snapping back."
                ]
                stage.previewUrl = "file:///tmp/x/legacy_woodchopper.png"
                stage.animationUrl = "file:///tmp/x/legacy_woodchopper.gif"
                check(stage.usingDemo3d === true && stage.usingDemo3dSheet === true,
                    "Expected Cable Woodchopper to resolve 3D archetype sprite sheet")
                check(stage._resolvedArchetypeKey === "woodchopper",
                    "Expected woodchopper archetype key, got " + stage._resolvedArchetypeKey)
                check(String(stage._sheetUrl).endsWith("demo3d/woodchopper_sheet.webp"),
                    "Expected woodchopper_sheet.webp, got " + stage._sheetUrl)
                check(String(stage._maskSheetUrl).endsWith("demo3d/woodchopper_mask.webp"),
                    "Expected woodchopper_mask.webp, got " + stage._maskSheetUrl)
                check(stage.effectiveAnchorsData !== null && stage.effectiveAnchorsData.status === "render3d",
                    "Expected inline render3d anchors for woodchopper")
                check(stage._slotVecs.activeCount >= 3,
                    "Expected primary+secondary muscle mask slots populated, got " + stage._slotVecs.activeCount)

                // (f) Pausing and stepping cues scrubs sprite sheet pose frame
                stage.playing = false
                stage.activeStepIndex = 0
                const frameStep0 = stage._activeSheetFrameIdx
                stage.activeStepIndex = 2
                const frameStep2 = stage._activeSheetFrameIdx
                check(frameStep2 > frameStep0,
                    "Expected paused step scrubbing to advance 3D pose frame: " + frameStep0 + " -> " + frameStep2)

                // (g) Empty vault media on non-pilot exercise automatically upgrades to 3D archetype
                stage.prefer3DArchetype = false
                stage.exerciseMeta = { name: "Barbell Bench Press", equipment: "barbell", primaryMuscles: ["chest"] }
                stage.previewUrl = ""
                stage.animationUrl = ""
                check(stage.usingDemo3dSheet === true && String(stage._sheetUrl).endsWith("demo3d/bench_press_sheet.webp"),
                    "Expected automatic 3D bench_press sheet when vault media is absent, got " + stage._sheetUrl)

                // (h) Explicit primaryMuscles + empty secondaryMuscles must NOT leak archetype defaults
                stage.prefer3DArchetype = true
                stage.exerciseMeta = {
                    name: "Barbell Bench Press",
                    equipment: "barbell",
                    primaryMuscles: ["chest"],
                    secondaryMuscles: []
                }
                stage.primaryMuscles = ["chest"]
                stage.secondaryMuscles = []
                check(stage._effectiveSecondaryMuscles.length === 0 && stage._slotVecs.activeCount === 1,
                    "Explicit empty secondaryMuscles leaked archetype defaults: sec="
                    + JSON.stringify(stage._effectiveSecondaryMuscles) + " slots=" + stage._slotVecs.activeCount)

                // (i) Per-frame anchors follow the active sprite sheet frame when paused scrubbing
                stage.exerciseMeta = {
                    name: "Cable Woodchopper",
                    equipment: "cable",
                    primaryMuscles: ["obliques", "abdominals"],
                    secondaryMuscles: ["shoulders"]
                }
                stage.primaryMuscles = ["obliques", "abdominals"]
                stage.secondaryMuscles = ["shoulders"]
                stage.steps = ["Start high at pulley", "Chop diagonally", "Return under control"]
                stage.playing = false
                stage.activeStepIndex = 0
                const hand0 = stage.effectiveAnchorsData?.anchors?.hand
                stage.activeStepIndex = 2
                const hand2 = stage.effectiveAnchorsData?.anchors?.hand
                check(Array.isArray(hand0) && Array.isArray(hand2)
                    && (Math.abs(hand0[0] - hand2[0]) > 0.02 || Math.abs(hand0[1] - hand2[1]) > 0.02),
                    "Expected per-frame anchors to track woodchopper hand motion across steps: "
                    + JSON.stringify(hand0) + " vs " + JSON.stringify(hand2))

                // (j) Back & abductor muscle groups map cleanly into live mask slots
                stage.primaryMuscles = ["middle back", "lower back"]
                stage.secondaryMuscles = ["abductors"]
                check(stage._slotVecs.activeCount === 3,
                    "Expected middle back + lower back + abductors in mask slots, got " + stage._slotVecs.activeCount)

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
