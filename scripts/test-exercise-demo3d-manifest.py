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

                // (a) Pilot override via exerciseMeta.id (strictly 3D demo, legacy photo/GIF ignored)
                stage.exerciseMeta = { id: "Bodyweight_Squat", name: "Bodyweight Squat" }
                stage.previewUrl = "file:///tmp/x/Bodyweight_Squat-preview.webp"
                stage.animationUrl = "file:///tmp/x/Bodyweight_Squat.gif"
                check(stage.usingDemo3dSheet === true && String(stage._sheetUrl).endsWith("demo3d/male_atlas_0.webp"),
                    "Expected 3D demo sheet for Bodyweight_Squat, got " + stage._sheetUrl)
                check(stage.effectiveSourceMode === "demo3d", "Expected demo3d mode, got " + stage.effectiveSourceMode)

                // (b) Non-pilot exercise ignores legacy GIF and uses 3D archetype sprite sheet
                stage.exerciseMeta = { id: "Not_A_Pilot", name: "Seated Cable Rows" }
                stage.previewUrl = ""
                stage.animationUrl = "file:///tmp/x/Foo.gif"
                check(stage.effectiveSourceMode === "demo3d" && stage.usingDemo3dSheet === true,
                    "Expected 3D-only mode for non-pilot exercise, got " + stage.effectiveSourceMode)
                check(stage._resolvedArchetypeKey === "seated_cable_row",
                    "Expected seated_cable_row archetype key, got " + stage._resolvedArchetypeKey)

                // (c) Null meta still falls back safely to 3D squat sprite sheet (no 2D stickman)
                stage.exerciseMeta = null
                stage.previewUrl = ""
                stage.animationUrl = ""
                check(stage.effectiveSourceMode === "demo3d" && stage.usingDemo3dSheet === true,
                    "Expected 3D fallback mode with null meta, got " + stage.effectiveSourceMode)

                // (d) Pilot resolved via id
                stage.exerciseMeta = { id: "Dumbbell_Bicep_Curl", name: "Dumbbell Bicep Curl" }
                check(stage.usingDemo3dSheet === true && String(stage._sheetUrl).endsWith("demo3d/male_atlas_0.webp"),
                    "Expected Dumbbell_Bicep_Curl 3D sheet, got " + stage._sheetUrl)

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
                check(String(stage._sheetUrl).endsWith("demo3d/male_atlas_2.webp"),
                    "Expected male_atlas_2.webp for woodchopper, got " + stage._sheetUrl)
                check(String(stage._maskSheetUrl).endsWith("demo3d/male_mask_2.webp"),
                    "Expected male_mask_2.webp for woodchopper, got " + stage._maskSheetUrl)
                check(stage._atlasCols === 12 && stage._atlasRows === 16 && stage._atlasRowOffset === 8,
                    "Expected atlasGrid [12,16] rowOffset 8 for woodchopper, got cols=" + stage._atlasCols + " rows=" + stage._atlasRows + " off=" + stage._atlasRowOffset)
                check(stage._sheetTileW === 640 && stage._sheetTileH === 500 && stage._sheetMaskTileW === 320 && stage._sheetMaskTileH === 250,
                    "Expected 640x500 beauty + 320x250 mask size, got tile=" + stage._sheetTileW + "x" + stage._sheetTileH + " mask=" + stage._sheetMaskTileW + "x" + stage._sheetMaskTileH)
                check(stage._sheetFrameMs === 58,
                    "Expected smooth 58ms frame interval (~17.2 FPS) for 24-frame atlas, got " + stage._sheetFrameMs)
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
                check(stage.usingDemo3dSheet === true && String(stage._sheetUrl).endsWith("demo3d/male_atlas_0.webp") && stage._atlasRowOffset === 6,
                    "Expected automatic 3D bench_press packed atlas rowOffset=6 when vault media is absent, got " + stage._sheetUrl + " off=" + stage._atlasRowOffset)

                // (g2) Female gender profile switches demo 3D sheets & anchors cleanly across both archetypes & pilot aliases
                stage.gender = "female"
                stage.prefer3DArchetype = true
                check(stage._useFemaleSheet === true && String(stage._sheetUrl).endsWith("demo3d/female_atlas_0.webp")
                    && String(stage._maskSheetUrl).endsWith("demo3d/female_mask_0.webp") && stage._atlasRowOffset === 6,
                    "Expected female_atlas_0.webp rowOffset=6 for female bench_press, got " + stage._sheetUrl)
                stage.exerciseMeta = { id: "Bodyweight_Squat", name: "Bodyweight Squat" }
                check(stage._useFemaleSheet === true && String(stage._sheetUrl).endsWith("demo3d/female_atlas_0.webp") && stage._atlasRowOffset === 0,
                    "Expected female_atlas_0.webp for Bodyweight Squat in female mode, got " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Wide-Grip Lat Pulldown", equipment: "cable", primaryMuscles: ["lats"] }
                check(stage._resolvedArchetypeKey === "lat_pulldown" && stage._useFemaleSheet === true
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_3.webp") && stage._atlasRowOffset === 2,
                    "Expected lat_pulldown -> female_atlas_3.webp rowOffset=2, got arch=" + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "L-Sit Hold", equipment: "body only", primaryMuscles: ["abdominals"] }
                check(stage._resolvedArchetypeKey === "l_sit" && stage._atlasRowOffset === 6
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_4.webp"),
                    "Expected l_sit -> female_atlas_4.webp rowOffset=6, got arch=" + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                // (g2b) Gym/dumbbell/barbell & expanded specialist archetypes resolve accurately across Male & Female atlases
                stage.exerciseMeta = { name: "One arm dumbell row", equipment: "dumbbell", primaryMuscles: ["lats", "middle back"] }
                check(stage._resolvedArchetypeKey === "one_arm_dumbbell_row" && stage._useFemaleSheet === true
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_4.webp") && stage._atlasRowOffset === 8,
                    "Expected One arm dumbell row -> one_arm_dumbbell_row female_atlas_4.webp rowOffset=8, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.gender = "male"
                check(stage._resolvedArchetypeKey === "one_arm_dumbbell_row"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_4.webp") && stage._atlasRowOffset === 8,
                    "Expected male one_arm_dumbbell_row -> male_atlas_4.webp rowOffset=8, got " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Barbell Back Squat", equipment: "barbell", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "barbell_squat"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_4.webp") && stage._atlasRowOffset === 10,
                    "Expected Barbell Back Squat -> barbell_squat male_atlas_4.webp rowOffset=10, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "Goblet Squat", equipment: "dumbbell", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "goblet_squat"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_4.webp") && stage._atlasRowOffset === 12,
                    "Expected Goblet Squat -> goblet_squat male_atlas_4.webp rowOffset=12, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                stage.exerciseMeta = { name: "Bent-Arm Dumbbell Pullover", equipment: "dumbbell", primaryMuscles: ["lats"] }
                check(stage._resolvedArchetypeKey === "dumbbell_pullover"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_5.webp") && stage._atlasRowOffset === 14,
                    "Expected Dumbbell Pullover -> dumbbell_pullover male_atlas_5.webp rowOffset=14, got arch="
                    + stage._resolvedArchetypeKey + " url=" + stage._sheetUrl)
                // (g2c) Specialist biomechanical archetypes resolve accurately across 8-slot atlases
                stage.exerciseMeta = { name: "Barbell Incline Bench Press - Medium Grip", equipment: "barbell", primaryMuscles: ["chest"] }
                check(stage._resolvedArchetypeKey === "incline_barbell_press"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_6.webp") && stage._atlasRowOffset === 0,
                    "Expected incline_barbell_press -> male_atlas_6.webp rowOffset=0, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Cable Crossover", equipment: "cable", primaryMuscles: ["chest"] }
                check(stage._resolvedArchetypeKey === "cable_crossover"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_6.webp") && stage._atlasRowOffset === 4,
                    "Expected cable_crossover -> male_atlas_6.webp rowOffset=4, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Leg Press", equipment: "machine", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "leg_press"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_8.webp") && stage._atlasRowOffset === 4,
                    "Expected leg_press -> male_atlas_8.webp rowOffset=4, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Leg Extensions", equipment: "machine", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "leg_extension"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_8.webp") && stage._atlasRowOffset === 6,
                    "Expected leg_extension -> male_atlas_8.webp rowOffset=6, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Bicycling, Stationary", equipment: "machine", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "stationary_bike"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_10.webp") && stage._atlasRowOffset === 14,
                    "Expected stationary_bike -> male_atlas_10.webp rowOffset=14, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Hamstring-SMR", equipment: "foam roll", primaryMuscles: ["hamstrings"] }
                check(stage._resolvedArchetypeKey === "foam_roll_smr"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_11.webp") && stage._atlasRowOffset === 8,
                    "Expected foam_roll_smr -> male_atlas_11.webp rowOffset=8, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "IT Band and Glute Stretch", equipment: "foam roll", primaryMuscles: ["abductors"] }
                check(stage._resolvedArchetypeKey === "foam_roll_side_itb"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_19.webp") && stage._atlasRowOffset === 8,
                    "Expected foam_roll_side_itb -> male_atlas_19.webp rowOffset=8, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Upper Back-SMR", equipment: "foam roll", primaryMuscles: ["middle back"] }
                check(stage._resolvedArchetypeKey === "foam_roll_back_quad"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_13.webp") && stage._atlasRowOffset === 14,
                    "Expected foam_roll_back_quad -> male_atlas_13.webp rowOffset=14, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Ball Leg Curl", equipment: "exercise ball", primaryMuscles: ["hamstrings"] }
                check(stage._resolvedArchetypeKey === "ball_leg_curl"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_12.webp") && stage._atlasRowOffset === 0,
                    "Expected Ball Leg Curl -> ball_leg_curl male_atlas_12.webp rowOffset=0, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.gender = "female"
                check(stage._resolvedArchetypeKey === "ball_leg_curl" && stage._useFemaleSheet === true
                    && String(stage._sheetUrl).endsWith("demo3d/female_atlas_12.webp") && stage._atlasRowOffset === 0,
                    "Expected female Ball Leg Curl -> female_atlas_12.webp rowOffset=0, got " + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.gender = "male"
                stage.exerciseMeta = { name: "Platform Hamstring Slides", equipment: "other", primaryMuscles: ["hamstrings"] }
                check(stage._resolvedArchetypeKey === "ball_leg_curl",
                    "Expected Platform Hamstring Slides -> ball_leg_curl, got " + stage._resolvedArchetypeKey)

                // (g2d) Tier 4 dedicated equipment & unilateral archetypes + user spelling variants
                stage.exerciseMeta = { name: "Plank Dumbell Pull Through", equipment: "Dumbbell + Mat", primaryMuscles: ["abdominals"] }
                check(stage._resolvedArchetypeKey === "plank_pull_through"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_12.webp") && stage._atlasRowOffset === 8,
                    "Expected Plank Dumbell Pull Through -> plank_pull_through male_atlas_12.webp rowOffset=8, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Dumbell Dead Bug", equipment: "Dumbbell + Mat", primaryMuscles: ["abdominals"] }
                check(stage._resolvedArchetypeKey === "dumbbell_dead_bug"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_14.webp") && stage._atlasRowOffset === 14,
                    "Expected Dumbell Dead Bug -> dumbbell_dead_bug male_atlas_14.webp rowOffset=14, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.exerciseMeta = { name: "Dead Bug", equipment: "body only", primaryMuscles: ["abdominals"] }
                check(stage._resolvedArchetypeKey === "dead_bug_bird_dog",
                    "Expected bodyweight Dead Bug -> dead_bug_bird_dog, got " + stage._resolvedArchetypeKey)
                stage.exerciseMeta = { name: "Dumbbell Romanian Deadlift", equipment: "Dumbbell", primaryMuscles: ["hamstrings"] }
                check(stage._resolvedArchetypeKey === "dumbbell_rdl"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 0,
                    "Expected Dumbbell Romanian Deadlift -> dumbbell_rdl male_atlas_15.webp rowOffset=0, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Bulgarian Split Squat", equipment: "Dumbbell", primaryMuscles: ["quadriceps"] }
                check(stage._resolvedArchetypeKey === "bulgarian_split_squat"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 2,
                    "Expected Bulgarian Split Squat -> bulgarian_split_squat male_atlas_15.webp rowOffset=2, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Single-Leg Glute Bridge", equipment: "Mat", primaryMuscles: ["glutes"] }
                check(stage._resolvedArchetypeKey === "single_leg_glute_bridge"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 4,
                    "Expected Single-Leg Glute Bridge -> single_leg_glute_bridge male_atlas_15.webp rowOffset=4, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Single-Leg Standing Calf Raise", equipment: "Dumbbell", primaryMuscles: ["calves"] }
                check(stage._resolvedArchetypeKey === "single_leg_calf_raise"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 6,
                    "Expected Single-Leg Standing Calf Raise -> single_leg_calf_raise male_atlas_15.webp rowOffset=6, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Deficit Push-Up", equipment: "Low parallettes", primaryMuscles: ["chest"] }
                check(stage._resolvedArchetypeKey === "deficit_parallettes_pushup"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 8,
                    "Expected Deficit Push-Up -> deficit_parallettes_pushup male_atlas_15.webp rowOffset=8, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.exerciseMeta = { name: "Band Leg Curl / Hamstring Walkout", equipment: "Band + Mat", primaryMuscles: ["hamstrings"] }
                check(stage._resolvedArchetypeKey === "band_leg_curl"
                    && String(stage._sheetUrl).endsWith("demo3d/male_atlas_15.webp") && stage._atlasRowOffset === 10,
                    "Expected Band Leg Curl -> band_leg_curl male_atlas_15.webp rowOffset=10, got " + stage._resolvedArchetypeKey + " " + stage._sheetUrl)
                stage.gender = "female"
                check(stage._useFemaleSheet === true && String(stage._sheetUrl).endsWith("demo3d/female_atlas_15.webp") && stage._atlasRowOffset === 10,
                    "Expected female band_leg_curl -> female_atlas_15.webp rowOffset=10, got " + stage._sheetUrl + " off=" + stage._atlasRowOffset)
                stage.gender = "male"

                // (g3) Manifest v3 contains all 159 archetypes with full Male + Female 640x500 HD 24-frame packed metadata
                const archMap = stage.demo3dManifest.archetypes
                const archKeys = Object.keys(archMap)
                check(Number(stage.demo3dManifest.version) >= 3 && archKeys.length === 159,
                    "Expected manifest v3 with 159 archetypes, got v=" + stage.demo3dManifest.version + " count=" + archKeys.length)
                for (const ak of archKeys) {
                    const ae = archMap[ak]
                    const expGrid = [12, 2]
                    const isTailAtlas = String(ae.sheet || "").endsWith("_atlas_19.webp")
                    const expAtlas = isTailAtlas ? [12, 14] : [12, 16]
                    check(typeof ae.sheet === "string" && typeof ae.femaleSheet === "string"
                        && Array.isArray(ae.grid) && ae.grid[0] === expGrid[0] && ae.grid[1] === expGrid[1]
                        && Array.isArray(ae.atlasGrid) && ae.atlasGrid[0] === expAtlas[0] && ae.atlasGrid[1] === expAtlas[1]
                        && Array.isArray(ae.femaleAtlasGrid) && ae.femaleAtlasGrid[0] === expAtlas[0] && ae.femaleAtlasGrid[1] === expAtlas[1]
                        && Array.isArray(ae.tileSize) && ae.tileSize[0] === 640 && ae.tileSize[1] === 500
                        && Array.isArray(ae.maskTileSize) && ae.maskTileSize[0] === 320 && ae.maskTileSize[1] === 250
                        && Number(ae.frameMs) === 58
                        && Array.isArray(ae.frameAnchors) && ae.frameAnchors.length === 24
                        && Array.isArray(ae.femaleFrameAnchors) && ae.femaleFrameAnchors.length === 24,
                        "Incomplete male/female 24-frame HD atlas entry for " + ak)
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

                // (k) Underscore-delimited filenames/IDs and bare-name-only stretching/SMR exercises resolve accurately
                const underscoreCases = [
                    [{ name: "Cable_Crossover" }, "cable_crossover"],
                    [{ name: "Low_Cable_Crossover" }, "low_cable_crossover"],
                    [{ name: "Cable_Deadlifts" }, "deadlift"],
                    [{ name: "Decline_Push-Up" }, "decline_pushup"],
                    [{ name: "Incline_Push-Up" }, "incline_pushup"],
                    [{ name: "Handstand_Push-Ups" }, "handstand_pushup"],
                    [{ name: "One_Arm_Chin-Up", primaryMuscles: ["lats"] }, "chinup_supinated"],
                    [{ name: "Chin-Up" }, "chinup_supinated"],
                    [{ name: "Cable_Woodchopper", primaryMuscles: ["abdominals"] }, "woodchopper"],
                    [{ name: "Standing_Cable_Lift" }, "cable_lift_low_to_high"],
                    [{ name: "Pallof_Press" }, "pallof_press"],
                    [{ name: "Adductor" }, "foam_roll_prone_quad"],
                    [{ name: "AdductorGroin" }, "stretch_supine_floor"],
                    [{ name: "Iliotibial_Tract-SMR" }, "foam_roll_side_itb"],
                    [{ name: "Thigh_Adductor", equipment: "machine" }, "hip_adduction"],
                    [{ name: "Band_Hip_Adductions" }, "standing_hip_adduction"],
                    [{ name: "Cable_Internal_Rotation" }, "internal_rotation"],
                    [{ name: "Overhead Triceps" }, "stretch_upper_body"],
                    [{ name: "90/90 Hamstring" }, "stretch_supine_floor"],
                    [{ name: "Iron_Crosses_stretch" }, "stretch_supine_floor"],
                    [{ name: "Standing_Toe_Touches" }, "stretch_hamstring_fold"],
                    [{ name: "Cable_Rope_Rear-Delt_Rows" }, "face_pull"],
                    [{ name: "Scapular_Pull-Up" }, "dead_hang"],
                    [{ name: "Flutter_Kicks" }, "lying_leg_raise"],
                    [{ name: "Flutter Kicks", primaryMuscles: ["glutes"] }, "lying_leg_raise"],
                    [{ name: "Knee_Hip_Raise_On_Parallel_Bars" }, "support_leg_raise"],
                    [{ name: "Barbell_Incline_Shoulder_Raise" }, "incline_barbell_press"],
                    [{ name: "Fan_Bike" }, "stationary_bike"],
                    [{ name: "Rowing_Stationary" }, "rowing_ergometer"],
                    [{ name: "Hip_Circles_prone" }, "stretch_floor_spine"],
                    [{ name: "Kettlebell_Halo" }, "dumbbell_shoulder_press"],
                    [{ name: "Band_Good_Morning_Pull_Through" }, "good_morning"],
                    [{ name: "Single-Leg_High_Box_Squat" }, "step_up"],
                    [{ name: "One_Leg_Barbell_Squat" }, "bulgarian_split_squat"],
                    [{ name: "Calf_Raise_On_A_Dumbbell" }, "single_leg_calf_raise"],
                    [{ name: "Windmills" }, "stretch_supine_floor"],
                    [{ name: "Supinated Band Pull-Apart", equipment: "bands" }, "supinated_band_pull_apart"],
                    [{ name: "Supinated Inverted Row", equipment: "Dip bars" }, "supinated_inverted_row"],
                    [{ name: "Close-Grip Parallettes Push-Up", equipment: "Low parallettes" }, "close_grip_parallettes_pushup"],
                    [{ name: "Close-Grip Barbell Bench Press", equipment: "barbell" }, "close_grip_bench_press"],
                    [{ name: "Reverse Barbell Curl", equipment: "barbell" }, "reverse_curl"],
                    [{ name: "Reverse Grip Triceps Pushdown", equipment: "cable" }, "reverse_grip_pushdown"],
                    [{ name: "Seated Palms-Down Barbell Wrist Curl", equipment: "barbell" }, "reverse_wrist_curl"],
                    [{ name: "Wall Tibialis Raise" }, "tibialis_raise"],
                    [{ name: "Sumo Deadlift", equipment: "barbell" }, "sumo_deadlift"],
                    [{ name: "Trap Bar Deadlift", equipment: "barbell" }, "trap_bar_deadlift"],
                    [{ name: "Reverse Lunge", equipment: "dumbbell" }, "reverse_lunge"],
                    [{ name: "Walking Dumbbell Lunges", equipment: "dumbbell" }, "walking_lunge"],
                    [{ name: "Overhead Squat", equipment: "barbell" }, "overhead_squat"],
                    [{ name: "Alternating Renegade Row", equipment: "dumbbell" }, "renegade_row"],
                    [{ name: "Arnold Dumbbell Press", equipment: "dumbbell" }, "arnold_press"],
                    [{ name: "Cable Lateral Raise", equipment: "cable" }, "cable_lateral_raise"],
                    [{ name: "Dumbbell Shrug", equipment: "dumbbell" }, "dumbbell_shrug"],
                    [{ name: "Decline Dumbbell Bench Press", equipment: "dumbbell" }, "decline_dumbbell_press"],
                    [{ name: "Dumbbell Floor Press", equipment: "dumbbell" }, "dumbbell_floor_press"],
                    [{ name: "Light Walk (Optional)" }, "light_walk"],
                    [{ name: "Backward Drag" }, "sled_backward_drag"],
                    [{ name: "Support Straight-Leg Raise" }, "support_leg_raise"],
                    [{ name: "Pike Push-Up" }, "pike_pushup"],
                    [{ name: "Plank Dumbbell Pull-Through", equipment: "dumbbell" }, "plank_pull_through"],
                    [{ name: "Hollow Body Hold" }, "hollow_body_hold"],
                    [{ name: "Suitcase Carry / Static Hold", equipment: "dumbbell" }, "suitcase_carry"],
                    [{ name: "Glute Bridge" }, "glute_bridge"],
                    [{ name: "Single-Leg Glute Bridge" }, "single_leg_glute_bridge"],
                    [{ name: "Bird Dog" }, "bird_dog"],
                    [{ name: "Superman" }, "prone_superman"],
                    [{ name: "Standing Hip Abduction" }, "standing_hip_abduction"],
                    [{ name: "Standing Calf Stretch" }, "standing_calf_wall_stretch"],
                    [{ name: "Prone Quad Stretch" }, "stretch_prone_quad"],
                    [{ name: "90-90 Hip Switch" }, "stretch_seated_hip"],
                    [{ name: "Reverse Machine Flyes", equipment: "machine" }, "reverse_pec_deck"],
                    [{ name: "Dragon Flag" }, "dragon_flag"],
                    [{ name: "Bench Dips" }, "bench_dip"],
                    [{ name: "B-Stance / Single-Leg DB RDL", equipment: "dumbbell" }, "single_leg_rdl"],
                    [{ name: "Medicine Ball Chest Pass", equipment: "medicine ball" }, "med_ball_chest_pass"],
                    [{ name: "Incline Dumbbell Curl", equipment: "dumbbell" }, "incline_dumbbell_curl"],
                    [{ name: "Cossack Squat" }, "cossack_squat"],
                    [{ name: "Standing Calf Raise", equipment: "dumbbell" }, "calf_raise"],
                    [{ name: "Single-Leg Standing Calf Raise", equipment: "dumbbell" }, "single_leg_calf_raise"],
                    [{ name: "Lying Leg Curls", equipment: "machine" }, "lying_leg_curl"],
                    [{ name: "Band Leg Curl / Hamstring Walkout", equipment: "bands" }, "band_leg_curl"],
                    [{ name: "Exercise Ball Pull-In", equipment: "exercise ball" }, "burpee_climber"],
                    [{ name: "Hollow Hold" }, "hollow_body_hold"],
                    [{ name: "Overhead DB Ext" }, "overhead_tricep_extension"],
                    [{ name: "OHP" }, "overhead_press"],
                    [{ name: "Hip Thrusts" }, "hip_thrust"],
                    [{ name: "Glute Bridges" }, "glute_bridge"],
                    [{ name: "Single Leg Glute Bridges" }, "single_leg_glute_bridge"],
                    [{ name: "Glute Kickbacks" }, "glute_kickback"],
                    [{ name: "Goblet Squats" }, "goblet_squat"],
                    [{ name: "Leg Raise" }, "lying_leg_raise"],
                    [{ name: "Seated Hamstring Curl" }, "seated_leg_curl"],
                    [{ name: "Lying Hamstring Curl" }, "lying_leg_curl"],
                    [{ name: "Band Hamstring Curl" }, "band_leg_curl"],
                    [{ name: "Straight Arm Pull Down" }, "straight_arm_pulldown"],
                    [{ name: "Farmers Carry" }, "farmers_walk"],
                    [{ name: "Farmer's Carry" }, "farmers_walk"],
                    [{ name: "Farmers Walks" }, "farmers_walk"],
                    [{ name: "Deadbug" }, "dead_bug_bird_dog"],
                    [{ name: "Dumbbell Deadbug" }, "dumbbell_dead_bug"],
                    [{ name: "Dumbell Deadbug" }, "dumbbell_dead_bug"],
                    [{ name: "Sideplank" }, "side_plank"],
                    [{ name: "Birddog" }, "bird_dog"],
                    [{ name: "Hollowbody Hold" }, "hollow_body_hold"],
                    [{ name: "Cat Cow" }, "stretch_floor_spine"],
                    [{ name: "Pec Fly" }, "pec_deck_fly"],
                    [{ name: "Smith Machine Reverse Calf Raises", equipment: "machine" }, "tibialis_raise"],
                    [{ name: "Dumbbell Rear Lunge", equipment: "dumbbell" }, "reverse_lunge"],
                    [{ name: "Close-Grip Push-Up off of a Dumbbell", equipment: "body only" }, "close_grip_parallettes_pushup"],
                    [{ name: "One-Arm Overhead Kettlebell Squats", equipment: "kettlebells" }, "overhead_squat"],
                    [{ name: "Rickshaw Deadlift", equipment: "other" }, "trap_bar_deadlift"],
                    [{ name: "Car Deadlift", equipment: "other" }, "trap_bar_deadlift"],
                    [{ name: "Reverse Triceps Bench Press", equipment: "barbell" }, "close_grip_bench_press"]
                ]
                for (const [meta, expectedArch] of underscoreCases) {
                    stage.exerciseMeta = meta
                    check(stage._resolvedArchetypeKey === expectedArch,
                        "Underscore/bare-name resolution mismatch for " + JSON.stringify(meta)
                        + ": expected " + expectedArch + ", got " + stage._resolvedArchetypeKey)
                }

                // Verify anatomical "lower back" cues do NOT false-trigger returnPhase (0.75)
                stage.exerciseMeta = { name: "Crunches", equipment: "body only" }
                stage.steps = [
                    "Lie flat on your back with your feet flat on the ground.",
                    "Curl your shoulders off the floor while keeping your lower back pressed into the mat.",
                    "Lower back down to the starting position slowly."
                ]
                check(stage.pins.length === 3 && Math.abs(stage.pins[1].sheetPhase - 0.5) < 0.05,
                    "Anatomical 'lower back' cue must map to peakPhase (0.50), got " + (stage.pins[1] ? stage.pins[1].sheetPhase : "none"))
                check(Math.abs(stage.pins[2].sheetPhase - 0.75) < 0.05,
                    "Action 'lower back down' cue must map to returnPhase (0.75), got " + (stage.pins[2] ? stage.pins[2].sheetPhase : "none"))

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
    for cmp_name in ("ExerciseDemoEngine.js", "ExerciseDemo3dThumb.qml", "ExerciseDemoStage.qml", "BodyMannequin3DCanvas.qml"):
        et_b = (ROOT / "plugins/exercises_tracker/modules/dashboard/components" / cmp_name).read_bytes()
        nx_b = (ROOT / "plugins/nexus/modules/nexus/components" / cmp_name).read_bytes()
        assert et_b == nx_b, f"{cmp_name} out of sync between exercises_tracker and nexus"
    nx_coll_src = (ROOT / "plugins/nexus/modules/nexus/NexusCollectionsView.qml").read_text(encoding="utf-8")
    assert "loadedCard.animUrl" not in nx_coll_src and "exCardAnimImg" not in nx_coll_src, (
        "NexusCollectionsView.qml must not reference legacy loadedCard.animUrl or exCardAnimImg"
    )
    assert "collectionViewRoot.demo3dManifest !== null" in nx_coll_src, (
        "NexusCollectionsView.qml exercise card Play click handler must gate on collectionViewRoot.demo3dManifest !== null"
    )
    max_webp_bytes = int(1.8 * 1024 * 1024)
    demo_dir = ROOT / "plugins/exercises_tracker/modules/dashboard/components/demo3d"
    body_dir = ROOT / "plugins/exercises_tracker/modules/dashboard/components/body3d"
    oversize = [p.name for p in list(demo_dir.glob("*.webp")) + list(body_dir.glob("*.webp")) if p.stat().st_size > max_webp_bytes]
    assert not oversize, f"Oversize WebP assets (>1.8 MiB): {oversize}"
    for g_name in ("male", "female"):
        bd = json.loads((body_dir / f"{g_name}.json").read_text(encoding="utf-8"))
        assert bd["idleFrames"] == 50, f"{g_name}.json idleFrames={bd.get('idleFrames')} != 50"
        assert bd["idleGrid"] == [10, 5], f"{g_name}.json idleGrid={bd.get('idleGrid')} != [10, 5]"
        assert bd["idleFrameMs"] == 55, f"{g_name}.json idleFrameMs={bd.get('idleFrameMs')} != 55"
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
