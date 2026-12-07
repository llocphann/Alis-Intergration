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

        function findChild(obj, name) {
            if (!obj)
                return null
            if (obj.objectName === name)
                return obj
            const ch = obj.children || []
            for (let i = 0; i < ch.length; i++) {
                const f = findChild(ch[i], name)
                if (f)
                    return f
            }
            return null
        }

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
                check(String(stage._sheetUrl).endsWith("demo3d/male_atlas_10.webp"),
                    "Expected male_atlas_10.webp for woodchopper, got " + stage._sheetUrl)
                check(String(stage._maskSheetUrl).endsWith("demo3d/male_mask_10.webp"),
                    "Expected male_mask_10.webp for woodchopper, got " + stage._maskSheetUrl)
                check(stage._atlasCols === 4 && stage._atlasRows === 6 && stage._atlasRowOffset === 0,
                    "Expected atlasGrid [4,6] rowOffset 0 for woodchopper, got cols=" + stage._atlasCols + " rows=" + stage._atlasRows + " off=" + stage._atlasRowOffset)
                check(stage._sheetTileW === 768 && stage._sheetTileH === 600 && stage._sheetMaskTileW === 768 && stage._sheetMaskTileH === 600,
                    "Expected 768x600 HD tile/mask size, got tile=" + stage._sheetTileW + "x" + stage._sheetTileH + " mask=" + stage._sheetMaskTileW + "x" + stage._sheetMaskTileH)
                check(stage.effectiveAnchorsData !== null && stage.effectiveAnchorsData.status === "render3d",
                    "Expected inline render3d anchors for woodchopper")
                check(stage._slotVecs.activeCount >= 3,
                    "Expected primary+secondary muscle mask slots populated, got " + stage._slotVecs.activeCount)

                // (e2) Cues default OFF while playing; turning Cues ON pauses continuous animation and shows outer-gutter pins
                const canvasItem = findChild(stage, "exerciseDemoCanvas")
                check(canvasItem !== null, "exerciseDemoCanvas missing")
                check(stage.showCues === false && stage.playing === true && stage.effectivePlaying === true,
                    "Expected 3D Demo Cues to default OFF with playback active")
                stage.showCues = true
                check(stage.effectivePlaying === false,
                    "Expected enabling Cues to pause continuous playback (show static Cue frames)")
                tryVerify(() => Boolean(stage._lastHitResult && Array.isArray(stage._lastHitResult.pinHitZones) && stage._lastHitResult.pinHitZones.length === 3), 2000)
                const sr = stage._sheetRect
                const bb = stage.effectiveAnchorsData.subjectBbox
                const innerLeft = sr.x + (bb[0] + 0.06) * sr.w
                const innerRight = sr.x + (bb[2] - 0.06) * sr.w
                for (const pz of stage._lastHitResult.pinHitZones) {
                    check(pz.x < innerLeft || pz.x > innerRight,
                        "Form cue pin overlapped 3D figure interior: pinX=" + pz.x + " inner=[" + innerLeft + "," + innerRight + "]")
                }

                // (f) Stepping Cues shows distinct static pose frames, and disabling Cues resumes playback
                stage.activeStepIndex = 0
                const cueFrame0 = stage._activeSheetFrameIdx
                stage.activeStepIndex = 1
                const cueFrame1 = stage._activeSheetFrameIdx
                stage.activeStepIndex = 2
                const cueFrame2 = stage._activeSheetFrameIdx
                check(cueFrame1 !== cueFrame0 && cueFrame2 !== cueFrame1 && cueFrame2 > cueFrame0,
                    "Expected static Cue pose frames to step cleanly: " + cueFrame0 + " -> " + cueFrame1 + " -> " + cueFrame2)
                stage.showCues = false
                check(stage.effectivePlaying === true,
                    "Expected hiding Cues to resume continuous playback when playing=true")
                stage.playing = false
                stage.activeStepIndex = 0
                const frameStep0 = stage._activeSheetFrameIdx
                stage.activeStepIndex = 2
                const frameStep2 = stage._activeSheetFrameIdx
                check(frameStep2 > frameStep0,
                    "Expected paused step scrubbing to advance 3D pose frame: " + frameStep0 + " -> " + frameStep2)
                stage.playing = true

                // (g) Empty vault media on non-pilot exercise automatically upgrades to 3D archetype (and non-zero rowOffset)
                stage.prefer3DArchetype = false
                stage.exerciseMeta = { name: "Barbell Bench Press", equipment: "barbell", primaryMuscles: ["chest"] }
                stage.previewUrl = ""
                stage.animationUrl = ""
                check(stage.usingDemo3dSheet === true && String(stage._sheetUrl).endsWith("demo3d/male_atlas_1.webp") && stage._atlasRowOffset === 3,
                    "Expected automatic 3D bench_press packed atlas rowOffset=3 when vault media is absent, got " + stage._sheetUrl + " off=" + stage._atlasRowOffset)

                // (g2) Female gender profile switches demo 3D sheets & anchors cleanly across both archetypes & pilot aliases
                stage.gender = "female"
                stage.prefer3DArchetype = true
                check(stage._useFemaleSheet === true && String(stage._sheetUrl).endsWith("demo3d/female_atlas_1.webp")
                    && String(stage._maskSheetUrl).endsWith("demo3d/female_mask_1.webp") && stage._atlasRowOffset === 3,
                    "Expected female_atlas_1.webp rowOffset=3 for female bench_press, got " + stage._sheetUrl)
                stage.exerciseMeta = { id: "Bodyweight_Squat", name: "Bodyweight Squat" }
                check(stage._useFemaleSheet === true && String(stage._sheetUrl).endsWith("demo3d/female_atlas_0.webp") && stage._atlasRowOffset === 0,
                    "Expected female_atlas_0.webp for Bodyweight Squat in female mode, got " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Wide-Grip Lat Pulldown", equipment: "cable", primaryMuscles: ["lats"] }
                check(stage._resolvedArchetypeKey === "lat_pulldown" && stage._useFemaleSheet === true
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_12.webp") && stage._atlasRowOffset === 3,
                    "Expected lat_pulldown -> female_atlas_12.webp rowOffset=3, got arch=" + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "L-Sit Hold", equipment: "body only", primaryMuscles: ["abdominals"] }
                check(stage._resolvedArchetypeKey === "l_sit" && stage._atlasRowOffset === 3
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_17.webp"),
                    "Expected l_sit -> female_atlas_17.webp rowOffset=3, got arch=" + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                // (g2b) Newly added 3D gym/dumbbell/barbell archetypes resolve accurately across Male & Female atlases
                stage.exerciseMeta = { name: "One arm dumbell row", equipment: "dumbbell", primaryMuscles: ["lats", "middle back"] }
                check(stage._resolvedArchetypeKey === "one_arm_dumbbell_row" && stage._useFemaleSheet === true
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_18.webp") && stage._atlasRowOffset === 0,
                    "Expected One arm dumbell row -> one_arm_dumbbell_row female_atlas_18.webp rowOffset=0, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.gender = "male"
                check(stage._resolvedArchetypeKey === "one_arm_dumbbell_row"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_18.webp") && stage._atlasRowOffset === 0,
                    "Expected male one_arm_dumbbell_row -> male_atlas_18.webp rowOffset=0, got " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Barbell Back Squat", equipment: "barbell", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "barbell_squat"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_18.webp") && stage._atlasRowOffset === 3,
                    "Expected Barbell Back Squat -> barbell_squat male_atlas_18.webp rowOffset=3, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "Goblet Squat", equipment: "dumbbell", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "goblet_squat"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_19.webp") && stage._atlasRowOffset === 0,
                    "Expected Goblet Squat -> goblet_squat male_atlas_19.webp rowOffset=0, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "Bent-Arm Dumbbell Pullover", equipment: "dumbbell", primaryMuscles: ["lats"] }
                check(stage._resolvedArchetypeKey === "dumbbell_pullover"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_23.webp") && stage._atlasRowOffset === 3,
                    "Expected Dumbbell Pullover -> dumbbell_pullover male_atlas_23.webp rowOffset=3, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)

                // (g3) Manifest v3 contains all 48 archetypes with full Male + Female 768x600 HD atlas metadata
                const archMap = stage.demo3dManifest.archetypes
                const archKeys = Object.keys(archMap)
                check(Number(stage.demo3dManifest.version) >= 3 && archKeys.length === 48,
                    "Expected manifest v3 with 48 archetypes, got v=" + stage.demo3dManifest.version + " count=" + archKeys.length)
                for (const ak of archKeys) {
                    const ae = archMap[ak]
                    check(typeof ae.sheet === "string" && typeof ae.femaleSheet === "string"
                        && Array.isArray(ae.atlasGrid) && ae.atlasGrid[0] === 4 && ae.atlasGrid[1] === 6
                        && Array.isArray(ae.femaleAtlasGrid) && ae.femaleAtlasGrid[0] === 4 && ae.femaleAtlasGrid[1] === 6
                        && Array.isArray(ae.tileSize) && ae.tileSize[0] === 768 && ae.tileSize[1] === 600
                        && Array.isArray(ae.maskTileSize) && ae.maskTileSize[0] === 768 && ae.maskTileSize[1] === 600
                        && Array.isArray(ae.frameAnchors) && ae.frameAnchors.length === 12
                        && Array.isArray(ae.femaleFrameAnchors) && ae.femaleFrameAnchors.length === 12,
                        "Incomplete male/female HD atlas entry for " + ak)
                }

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
    demo_dir = ROOT / "plugins/exercises_tracker/modules/dashboard/components/demo3d"
    oversize = [p.name for p in demo_dir.glob("*.webp") if p.stat().st_size > 2 * 1024 * 1024]
    assert not oversize, f"Oversize WebP assets (>2 MiB): {oversize}"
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
