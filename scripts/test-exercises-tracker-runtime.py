#!/usr/bin/env python3
"""Headless Quickshell offscreen runtime verification for Dashboard Exercises Tracker.

Verifies end-to-end in real QML/Quickshell offscreen runtime (zero visible windows,
zero focus stealing):
1. Optional Alis-Intergration session mounting into Alis (`AlisSession` -> `ExercisesTracker`
   -> `DashboardExercisesTracker` + `DashboardHeader` + `DockConfig` / `IntegrationsConfig`).
2. Daily workout template seeding, custom exercise CRUD, set stepping, volume & completion KPIs.
3. Rest timer countdown active when visible and deterministic auto-pause when tab switches/hides.
4. Post-workout Body Tracker photo import (`FileDialog`/path), bounded `sourceSize` async thumbnail,
   Timeline vs Compare view, Lightbox `Escape` handling, and safe check-in deletion.
5. Two-way Weekly Planner (`Events` & `DashboardWeeklyPlanner`) workout sync and navigation jump.
6. Durable persistence, toggle persistence (`prefs.json`), & legacy data reload across full restart.
"""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib

from integration_test_host import resolve_host_root

ROOT = Path(__file__).resolve().parents[1]
HOST = resolve_host_root(ROOT)
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import run_qs  # noqa: E402

spec = importlib.util.spec_from_file_location("installer", ROOT / "scripts/install.py")
installer = importlib.util.module_from_spec(spec)
assert spec and spec.loader
spec.loader.exec_module(installer)


def make_png(w: int = 32, h: int = 32, rgb: tuple[int, int, int] = (40, 160, 220)) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    pixel = bytes(rgb)
    raw = b"".join(b"\x00" + (pixel * w) for _ in range(h))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


FULL_DASHBOARD_SHELL_QML = r"""
pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.dashboard

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false

    QtObject {
        id: fakeMusic
        property var libraryTracks: []
        property var activeQueue: []
        property var playlists: []
        property var localLyricsLines: []
        property var mprisPlayer: null
        property bool available: false
        property string error: ""
    }

    Window {
        id: win
        visible: true
        width: 1280
        height: 840
        color: "#11161d"

        DashboardContent {
            id: dashboard
            anchors.fill: parent
            embeddedSurface: true
            presentationActive: true
            musicBackend: fakeMusic
        }
    }

    TestCase {
        id: test
        when: false
        optional: true
        property int checks: 0
        function check(cond, msg) {
            checks++
            if (!cond)
                throw new Error(msg)
        }

        function verifyNexusExport(tracker) {
            const writer = AlisIntergration.session.zettelkasten
            const nexus = AlisIntergration.nexus
            tryVerify(() => writer?.ready && nexus?.vaultConfigured, 4000)
            GlobalStates.dashboardPageId = "exercisesTracker"
            GlobalStates.dashboardOpen = true
            nexus.isOpen = false

            check(writer.capture("Other note", "Independent capture"), "Other capture should start")
            check(!tracker.sendWorkoutLogToNexus(), "Busy writer should reject workout export")
            tryVerify(() => !writer.busy && writer.lastCreatedPath.includes("Other note"), 4000)
            check(GlobalStates.dashboardOpen && !nexus.isOpen, "Other capture must not navigate Tracker")

            Config.setNestedValue("notes.zettelkasten.folder", "Blocked")
            tryCompare(writer, "folder", "Blocked", 2000)
            check(tracker.sendWorkoutLogToNexus(), "Write attempt should start")
            check(tracker.workoutExportPending && !tracker.statusMessage && GlobalStates.dashboardOpen,
                "Tracker must wait for the note receipt")
            tryVerify(() => !tracker.workoutExportPending, 4000)
            check(tracker.errorMessage.length > 0 && !tracker.statusMessage && !nexus.isOpen
                && GlobalStates.dashboardOpen, "Failed write must leave the Dashboard open")

            Config.setNestedValue("notes.zettelkasten.folder", "Logs")
            tryCompare(writer, "folder", "Logs", 2000)
            check(tracker.sendWorkoutLogToNexus(), "Retry should start")
            check(!tracker.sendWorkoutLogToNexus(), "Duplicate export must be rejected while pending")
            tryVerify(() => !tracker.workoutExportPending && nexus.isOpen && !GlobalStates.dashboardOpen, 4000)
            tryCompare(nexus, "currentPath", writer.lastCreatedPath, 4000)
            check(!tracker.errorMessage && tracker.statusMessage.includes("Exported"), "Missing successful receipt")
        }

        function run() {
            try {
                tryCompare(Config, "ready", true, 5000)
                tryCompare(Events, "ready", true, 5000)
                tryCompare(AlisIntergration, "available", true, 5000)
                tryVerify(() => AlisIntergration.exercisesTrackerEnabled === true, 4000)
                tryVerify(() => AlisIntergration.exercisesTracker !== null, 4000)
                const svc = AlisIntergration.exercisesTracker
                tryCompare(svc, "ready", true, 4000)

                if (Quickshell.env("ET_PHASE") === "restart") {
                    check(svc.dayPlan.totalExercises >= 5,
                        "Persisted exercises did not reload after restart: " + svc.dayPlan.totalExercises)
                    check(svc.dayPlan.completedExercises >= 2,
                        "Completed exercise state did not survive restart")
                    check(svc.bodyCheckins.length === 1,
                        "Body check-in count mismatch after restart: " + svc.bodyCheckins.length)
                    check(svc.bodyCheckins[0].weightKg === 71.4 && svc.bodyCheckins[0].hasPhoto === true,
                        "Persisted body check-in metrics/photo missing after restart")
                    check(svc.state.legacyFixtureMarker === "keep-intact",
                        "Legacy unknown top-level field was dropped during save/reload")
                    console.info("ET_RUNTIME_RESTART_PASS", checks)
                    Qt.quit()
                    return
                }

                Config.setNestedValues({
                    "performance.reduceAnimations": true,
                    "dashboard.music.enable": false
                })

                tryVerify(() => dashboard.pageIds.includes("exercisesTracker"), 3000)
                dashboard.selectPage("exercisesTracker")
                tryCompare(dashboard, "currentPageId", "exercisesTracker", 3000)

                let view = null
                tryVerify(() => {
                    view = findChild(dashboard, "dashboardExercisesTracker")
                    return view !== null && view.visible
                }, 4000)

                svc.applyTemplate("push", true)
                check(svc.dayPlan.totalExercises === 4, "Push template should load 4 exercises")

                const nameField = findChild(view, "exerciseNameField")
                const setsField = findChild(view, "exerciseSetsField")
                const repsField = findChild(view, "exerciseRepsField")
                const weightField = findChild(view, "exerciseWeightField")
                const submitBtn = findChild(view, "exerciseSubmitButton")
                check(nameField && setsField && repsField && weightField && submitBtn, "Composer controls missing")

                nameField.text = "Weighted Dips"
                setsField.text = "3"
                repsField.text = "10"
                weightField.text = "20"
                submitBtn.clicked()

                check(svc.dayPlan.totalExercises === 5, "Adding custom exercise failed")
                const firstId = svc.dayPlan.exercises[0].id
                const dipsEx = svc.dayPlan.exercises.find(e => e.name === "Weighted Dips")
                check(!!dipsEx, "Weighted Dips missing from dayPlan")

                svc.toggleExercise(firstId)
                svc.stepExerciseSets(dipsEx.id, 3)
                check(svc.dayPlan.completedExercises === 2, "Expected 2 completed exercises")
                check(svc.dayPlan.volumeKg > 600, "Expected positive training volume")

                // Removed navigation & manual sync/export controls must not be mounted
                check(findChild(view, "exercisesOpenPlannerButton") === null, "exercisesOpenPlannerButton must be removed")
                check(findChild(view, "exercisesOpenNexusButton") === null, "exercisesOpenNexusButton must be removed")
                check(findChild(view, "exercisesSyncPlannerButton") === null, "exercisesSyncPlannerButton must be removed")
                check(findChild(view, "exercisesExportNexusButton") === null, "exercisesExportNexusButton must be removed")
                check(findChild(view, "exercisesPlannerSyncBanner") === null, "exercisesPlannerSyncBanner must be removed")

                // Search existing Nexus exercise, add linked exercise, and inspect Detail/Anatomy panel
                tryVerify(() => svc.searchExercises("Barbell Bench").some(e => e.title === "Barbell Bench Press" && e.relPath.length > 0), 4000)
                nameField.text = "Barbell Bench"
                const searchToggleBtn = findChild(view, "exerciseSearchToggleButton")
                check(searchToggleBtn !== null, "exerciseSearchToggleButton missing")
                searchToggleBtn.clicked()
                tryVerify(() => findChild(view, "exerciseSearchDropdown")?.visible === true, 2000)
                let searchFirst = null
                let thumbOff = null
                tryVerify(() => {
                    searchFirst = findChild(view, "exerciseSearchResult_0")
                    thumbOff = findChild(view, "exerciseSearchThumb_0")
                    return searchFirst !== null && thumbOff !== null && thumbOff.hasSheet === true
                }, 4000)
                searchFirst.clicked()
                setsField.text = "3"
                repsField.text = "8"
                weightField.text = "80"
                submitBtn.clicked()

                const benchEx = svc.dayPlan.exercises.find(
                    e => e.name === "Barbell Bench Press" && String(e.nexusRelPath || "").length > 0
                )
                check(!!benchEx, "Linked Nexus exercise was not attached on add")
                const benchTitleTxt = findChild(view, "exerciseTitleText_" + benchEx.id)
                const benchNexusIcon = findChild(view, "exerciseNexusIcon_" + benchEx.id)
                check(benchTitleTxt !== null && benchNexusIcon !== null && benchNexusIcon.visible === true, "Nexus icon beside exercise title missing")
                const titlePos = benchTitleTxt.mapToItem(view, 0, 0)
                const iconPos = benchNexusIcon.mapToItem(view, 0, 0)
                check(iconPos.x >= titlePos.x + benchTitleTxt.width && iconPos.x <= titlePos.x + benchTitleTxt.width + 14,
                    "Nexus hub icon detached horizontally from title: titleEnd=" + (titlePos.x + benchTitleTxt.width) + " iconX=" + iconPos.x)
                check(Math.abs((iconPos.y + benchNexusIcon.height * 0.5) - (titlePos.y + benchTitleTxt.height * 0.5)) <= 3.5,
                    "Nexus hub icon vertically misaligned with title")
                let inspectArea = null
                tryVerify(() => {
                    inspectArea = findChild(view, "exerciseInspectArea_" + benchEx.id)
                    return inspectArea !== null
                }, 2000)
                inspectArea.clicked(null)
                const detailPanel = findChild(view, "exercisesDetailPanel")
                tryVerify(() => detailPanel?.visible === true, 2000)
                tryVerify(() => !view.inspectedDetail?.loading && (view.inspectedDetail?.steps?.length ?? 0) >= 2 && (view.inspectedDetail?.tips?.length ?? 0) >= 1, 4000)
                check(findChild(view, "exercisesDetailStepsCard") === null, "Detail steps card should be removed (integrated into Demo Stage)")
                check(findChild(view, "exercisesDetailMediaCard") === null, "Separate exercisesDetailMediaCard must be removed (merged into 3D Target Muscles)")
                check(findChild(view, "exercisesDetailTipsCard") === null, "Detail panel must stay fixed height without bottom Tips card scrolling")
                const detailAnatomyCard = findChild(view, "exercisesDetailAnatomyCard")
                const detailProfileCard = findChild(view, "exercisesDetailProfileCard")
                const unifiedStage = findChild(view, "exercisesDetailUnified3DStage")
                const chipsFlick = findChild(view, "exercisesDetailMuscleChipsFlickable")
                const chipsRow = findChild(view, "exercisesDetailMuscleChipsRow")
                const modeToggle = findChild(view, "exercisesDetailStageModeToggle")
                const demoModeBtn = findChild(view, "exercisesDetailModeDemoButton")
                const orbitModeBtn = findChild(view, "exercisesDetailModeOrbitButton")
                const demoControls = findChild(view, "exercisesDetailDemoControls")
                check(detailAnatomyCard?.visible === true && detailProfileCard?.visible === true && unifiedStage?.visible === true, "Unified 3D Target Muscle & Demo stage missing")
                check(unifiedStage.height > 410, "Enlarged 3D stage should fill available height beyond old 410px cap, got h=" + unifiedStage.height)
                check(detailAnatomyCard.y + detailAnatomyCard.height <= detailPanel.height + 2 && detailProfileCard.y + detailProfileCard.height <= detailPanel.height + 2,
                    "Fixed-height Detail cards exceeded right panel height")
                check(chipsFlick?.visible === true && chipsRow !== null && chipsFlick.height <= 28 && chipsRow.height <= 28,
                    "Muscle chips bar must remain single-row horizontal")
                check(chipsFlick.flickableDirection === Flickable.HorizontalFlick, "Muscle chips Flickable must scroll horizontally only")
                check(modeToggle?.visible === true && demoModeBtn !== null && orbitModeBtn !== null, "Unified 3D stage mode switcher missing")
                const demoStage = findChild(view, "exercisesDetailDemoStage")
                const demoCanvas = findChild(demoStage, "exerciseDemoCanvas")
                const detailBodyMap = findChild(view, "exercisesDetailBodyMapCanvas")
                check(demoStage?.visible === true && demoCanvas !== null, "Detail interactive 3D Demo Stage should be visible by default")
                check(detailBodyMap !== null && detailBodyMap.visible === false, "360° orbit map should stay hidden while in 3D Demo mode")
                check(demoStage.showCues === false && demoStage.effectivePlaying === true && findChild(view, "exerciseDemoCueFooter")?.visible === false,
                    "3D Demo Cues must default OFF with animation playing")
                tryVerify(() => demoStage.demo3dManifest !== null, 3000)
                check(demoStage.usingDemo3d === true && demoStage.usingDemo3dSheet === true,
                    "Merged 3D Demo Stage must use 3D model sprite sheet for Barbell Bench Press")
                const detailCuesBtn = findChild(view, "exerciseDemoCuesToggleButton")
                const detailPlayBtn = findChild(view, "exercisesDetailPlayPauseButton")
                check(detailCuesBtn !== null && detailPlayBtn !== null, "Detail Cues or Play button missing")
                detailCuesBtn.clicked()
                tryVerify(() => demoStage.showCues === true && demoStage.effectivePlaying === false && findChild(view, "exerciseDemoCueFooter")?.visible === true, 1500)
                tryVerify(() => Boolean(demoStage._lastHitResult && demoStage._lastHitResult.pinHitZones && demoStage._lastHitResult.pinHitZones.length >= 2), 2000)
                for (const pz of demoStage._lastHitResult.pinHitZones) {
                    check(pz.y >= 32, "Demo step pin collided with floating top controls: " + JSON.stringify(pz))
                }
                const cueFrame0Main = demoStage._activeSheetFrameIdx
                const secondPin = demoStage._lastHitResult.pinHitZones[1]
                test.mouseMove(demoCanvas, secondPin.x, secondPin.y)
                tryVerify(() => demoStage.activeStepIndex === secondPin.index, 1500)
                check(demoStage._activeSheetFrameIdx !== cueFrame0Main || (demoStage.effectiveSteps || []).length <= 1,
                    "Stepping Cues while Cues ON must jump static pose frame")
                detailPlayBtn.clicked()
                tryVerify(() => demoStage.showCues === false && demoStage.effectivePlaying === true, 1500)
                detailCuesBtn.clicked()
                tryVerify(() => demoStage.showCues === true && demoStage.effectivePlaying === false, 1500)
                check(demoStage.effectiveSourceMode === "demo3d", "Demo stage must run strictly in 3D demo mode")
                // Female profile must switch Detail 3D demo to female atlas automatically
                const origGenderMain = String(svc.bodyProfile?.gender || "male")
                svc.updateBodyProfile({ gender: "female" })
                tryVerify(() => demoStage._useFemaleSheet === true && String(demoStage._sheetUrl).indexOf("female_atlas_") !== -1, 2000)
                if (String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim().length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    tryVerify(() => demoStage._sheetReady, 2000)
                    wait(80)
                    let dsf = false
                    findChild(view, "exercisesDetailPanel").grabToImage(res => {
                        res.saveToFile(String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim() + "/detail_merged_demo3d_female.png")
                        dsf = true
                    })
                    tryVerify(() => dsf, 2000)
                }
                svc.updateBodyProfile({ gender: origGenderMain })
                tryVerify(() => demoStage._normalizedGender === (origGenderMain === "female" ? "female" : "male"), 1500)

                // Full-Dashboard Large Demo opens in place of Tracker (exact Dashboard size, zero popup/scrim)
                view.detailDemoPlaying = true
                const expandBtn = findChild(view, "exercisesDetailExpandDemoButton")
                check(expandBtn !== null, "exercisesDetailExpandDemoButton missing")
                expandBtn.clicked()
                tryVerify(() => view.expandedDemoMeta !== null, 1500)
                const largeView = findChild(view, "expandedExerciseDemoView")
                const largeStage = findChild(view, "exercisesLargeDemoStage")
                const largeOrbit = findChild(view, "exercisesLargeDemoOrbitCanvas")
                const largeBackBtn = findChild(view, "exercisesLargeDemoBackButton")
                const largeModeOrbitBtn = findChild(view, "exercisesLargeDemoModeOrbitButton")
                const largeModeDemoBtn = findChild(view, "exercisesLargeDemoModeDemoButton")
                const largeCuesBtn = findChild(view, "exercisesLargeDemoCuesButton")
                const largeTipsCard = findChild(view, "exercisesLargeDemoTipsCard")
                check(largeView !== null && largeView.visible === true && largeStage !== null && largeBackBtn !== null && largeCuesBtn !== null,
                    "Full-Dashboard expandedExerciseDemoView controls missing")
                check(largeTipsCard !== null && largeTipsCard.visible === true, "Large Demo sidebar should display Tips & Cues card")
                check(largeStage.showCues === false && largeStage.effectivePlaying === true,
                    "Large Demo must reset showCues=false on open with continuous playback active")
                largeCuesBtn.clicked()
                tryVerify(() => largeStage.showCues === true && largeStage.effectivePlaying === false, 1500)
                largeCuesBtn.clicked()
                tryVerify(() => largeStage.showCues === false && largeStage.effectivePlaying === true, 1500)
                check(Math.abs(largeView.width - view.width) < 1 && Math.abs(largeView.height - view.height) < 1,
                    "Large Demo must fill full Dashboard view (" + view.width + "x" + view.height + "), got " + largeView.width + "x" + largeView.height)
                check(findChild(view, "exercisesWorkoutCard")?.visible === false && findChild(view, "exercisesBodyTrackerCard")?.visible === false,
                    "Tracker cards should be hidden when Large Demo fills Dashboard")
                largeModeOrbitBtn.clicked()
                tryVerify(() => largeOrbit.visible === true && largeStage.visible === false, 1500)
                largeModeDemoBtn.clicked()
                tryVerify(() => largeStage.visible === true && largeOrbit.visible === false, 1500)
                svc.updateBodyProfile({ gender: "female" })
                tryVerify(() => largeStage._useFemaleSheet === true && String(largeStage._sheetUrl).indexOf("female_atlas_") !== -1, 2000)
                const shotDirLarge = String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim()
                if (shotDirLarge.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    tryVerify(() => largeStage._sheetReady, 2500)
                    wait(100)
                    let lf = false
                    view.grabToImage(res => { res.saveToFile(shotDirLarge + "/large_demo_female.png"); lf = true })
                    tryVerify(() => lf, 2000)
                }
                svc.updateBodyProfile({ gender: origGenderMain })
                tryVerify(() => largeStage._normalizedGender === (origGenderMain === "female" ? "female" : "male"), 1500)
                if (shotDirLarge.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    tryVerify(() => largeStage._sheetReady, 2500)
                    wait(100)
                    let lm = false
                    view.grabToImage(res => { res.saveToFile(shotDirLarge + "/large_demo_male.png"); lm = true })
                    tryVerify(() => lm, 2000)
                }
                const savedLargeWinW = win.width
                for (const lw of [600, 768, 880, 1382, 1728]) {
                    win.width = lw
                    wait(20)
                    const bPt = largeBackBtn.mapToItem(largeView, 0, 0)
                    check(Math.abs(largeView.width - view.width) < 1 && bPt.x >= 0 && (bPt.x + largeBackBtn.width) <= largeView.width,
                        "Large Demo overflowed at width " + lw)
                }
                win.width = savedLargeWinW
                wait(20)
                check(view.handleEscape() === true, "handleEscape() must exit Large Demo view first")
                tryVerify(() => view.expandedDemoMeta === null && largeView.visible === false, 1500)
                expandBtn.clicked()
                tryVerify(() => largeView.visible === true, 1500)
                largeBackBtn.clicked()
                tryVerify(() => view.expandedDemoMeta === null && findChild(view, "exercisesDetailPanel")?.visible === true, 1500)
                check(view.detailDemoPlaying === true, "Exiting Large Demo must preserve detailDemoPlaying=true")

                // Boundary-size collision checks on unified 3D Detail stage across min/default/max widths (both Demo & 360° Map)
                const savedDetailWinW = win.width
                const detailOrbitCtrlCheck = findChild(view, "exercisesDetailOrbitControls")
                for (const dw of [600, 768, 880, 1382, 1728]) {
                    win.width = dw
                    wait(20)
                    const mPt = modeToggle.mapToItem(unifiedStage, 0, 0)
                    const cPt = demoControls.mapToItem(unifiedStage, 0, 0)
                    check(mPt.x >= 0 && (mPt.x + modeToggle.width + 4) <= cPt.x && (cPt.x + demoControls.width) <= (unifiedStage.width + 1),
                        "Detail unified 3D top controls collided at width " + dw + ": mode=" + mPt.x + "+" + modeToggle.width + " ctrl=" + cPt.x + "+" + demoControls.width + " stageW=" + unifiedStage.width)
                    orbitModeBtn.clicked()
                    wait(10)
                    const mPtO = modeToggle.mapToItem(unifiedStage, 0, 0)
                    const oPt = detailOrbitCtrlCheck.mapToItem(unifiedStage, 0, 0)
                    check(mPtO.x >= 0 && (mPtO.x + modeToggle.width + 4) <= oPt.x && (oPt.x + detailOrbitCtrlCheck.width) <= (unifiedStage.width + 1),
                        "Detail unified 3D orbit controls collided at width " + dw + ": mode=" + mPtO.x + "+" + modeToggle.width + " orbit=" + oPt.x + "+" + detailOrbitCtrlCheck.width + " stageW=" + unifiedStage.width)
                    demoModeBtn.clicked()
                    wait(10)
                }
                win.width = savedDetailWinW
                wait(20)
                // Capture merged 3D Detail screenshots (Demo + 360° Map) when screenshot dir is requested
                const detailShotDir = String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim()
                if (detailShotDir.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    tryVerify(() => demoStage._sheetReady, 2000)
                    wait(80)
                    let ds1 = false
                    findChild(view, "exercisesDetailPanel").grabToImage(res => {
                        res.saveToFile(detailShotDir + "/detail_merged_demo3d.png")
                        ds1 = true
                    })
                    tryVerify(() => ds1, 2000)
                }
                // Switch to 360° Target Muscle Map mode inside the same unified stage
                orbitModeBtn.clicked()
                tryVerify(() => detailBodyMap.visible === true && demoStage.visible === false, 1500)
                const detailOrbitCtrl = findChild(view, "exercisesDetailOrbitControls")
                check(detailOrbitCtrl?.visible === true, "exercisesDetailOrbitControls should appear in 360° Map mode")
                const dmYaw0 = detailBodyMap.yawDeg
                test.mousePress(detailBodyMap, detailBodyMap.width * 0.5, detailBodyMap.height * 0.5, Qt.LeftButton)
                test.mouseMove(detailBodyMap, detailBodyMap.width * 0.5 + 32, detailBodyMap.height * 0.5, 20)
                test.mouseRelease(detailBodyMap, detailBodyMap.width * 0.5 + 32, detailBodyMap.height * 0.5, Qt.LeftButton)
                tryVerify(() => Math.abs(detailBodyMap.yawDeg - dmYaw0) > 4, 1500)
                if (detailShotDir.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    tryVerify(() => !detailBodyMap._hasTurntableData || detailBodyMap._frameReady, 2000)
                    wait(80)
                    let ds2 = false
                    findChild(view, "exercisesDetailPanel").grabToImage(res => {
                        res.saveToFile(detailShotDir + "/detail_merged_orbit3d.png")
                        ds2 = true
                    })
                    tryVerify(() => ds2, 2000)
                }
                demoModeBtn.clicked()
                tryVerify(() => demoStage.visible === true && detailBodyMap.visible === false, 1500)
                const backBtn = findChild(view, "exercisesDetailBackButton")
                check(backBtn !== null && backBtn.visible === true, "exercisesDetailBackButton missing")
                backBtn.clicked()
                tryVerify(() => {
                    const panel = findChild(view, "exercisesDetailPanel")
                    return panel === null || !panel.visible
                }, 2000)

                // Rest timer syncs 2-way with TimerService (stays running across page switches)
                tryCompare(Persistent, "ready", true, 4000)
                svc.startRestTimer(75, "Weighted Dips")
                check(svc.restRunning === true && svc.restRemainingSec >= 74 && svc.restRemainingSec <= 75, "Rest timer did not start")
                check(TimerService.countdownRunning === true && TimerService.countdownSecondsLeft >= 74 && TimerService.countdownLabel === "Weighted Dips",
                    "TimerService did not mirror rest timer")
                dashboard.selectPage("dashboard")
                tryCompare(dashboard, "currentPageId", "dashboard", 2000)
                wait(80)
                check(svc.restRunning === true && TimerService.countdownRunning === true,
                    "Rest timer should keep running via Timer Edgebar when switching tabs")
                TimerService.toggleCountdown()
                check(svc.restRunning === false && svc.restPaused === true && TimerService.countdownPaused === true,
                    "TimerService pause did not sync back to ExercisesTracker")
                TimerService.toggleCountdown()
                check(svc.restRunning === true && svc.restPaused === false && TimerService.countdownRunning === true && !TimerService.countdownPaused,
                    "TimerService resume did not sync back to ExercisesTracker")
                TimerService.stopCountdown()
                check(svc.restRunning === false && svc.restRemainingSec === 0 && TimerService.countdownRunning === false && TimerService.countdownLabel === "",
                    "TimerService reset did not clear ExercisesTracker rest timer")
                dashboard.selectPage("exercisesTracker")
                tryCompare(dashboard, "currentPageId", "exercisesTracker", 2000)

                // Default Body Tracker tab must be 3D Body with Timeline merged into Progress and Profile collapsed inside 3D stage
                check(view.bodyGalleryMode === "body3d", "Body Tracker default tab must be body3d, got " + view.bodyGalleryMode)
                check(findChild(view, "bodyViewTimelineButton") === null, "bodyViewTimelineButton must be removed (merged into Progress)")
                tryVerify(() => findChild(view, "body3DMetricsPanel")?.visible === true && findChild(view, "body3dMannequinCanvas")?.visible === true, 2000)
                check(findChild(view, "body3dProfileBar") === null, "Persistent top body3dProfileBar must be removed")
                check(findChild(view, "body3dProfileOverlay")?.visible === false, "Integrated body3dProfileOverlay must stay hidden until clicked")

                // 3. Body Tracker Photo Check-in (explicit path import, bounded sourceSize, Lightbox Escape, delete)
                check(view.bodyComposerOpen === false, "Body Tracker composer should start collapsed")
                const compToggle = findChild(view, "bodyComposerToggleButton")
                check(compToggle !== null, "bodyComposerToggleButton missing")
                compToggle.clicked()
                tryVerify(() => view.bodyComposerOpen === true && findChild(view, "bodyAttachPhotoButton")?.visible === true, 1500)
                compToggle.clicked()
                tryVerify(() => view.bodyComposerOpen === false && findChild(view, "bodyAttachPhotoButton")?.visible === false, 1500)

                const photo1 = Quickshell.env("ET_PHOTO_1")
                const photo2 = Quickshell.env("ET_PHOTO_2")
                check(svc.addBodyCheckin(photo1, 72.0, 15.1, "Baseline photo"), "First photo import rejected")
                tryVerify(() => !svc.photoImportBusy && svc.bodyCheckins.length === 1, 4000)
                const bc1Id = svc.bodyCheckins[0].id

                check(svc.addBodyCheckin(photo2, 71.4, 14.7, "Post-push check-in"), "Second photo import rejected")
                tryVerify(() => !svc.photoImportBusy && svc.bodyCheckins.length === 2, 4000)
                const bc2 = svc.bodyCheckins[0]
                check(bc2.hasWeightDelta && bc2.weightDeltaKg === -0.6,
                    "Expected -0.6 kg delta, got " + bc2.weightDeltaKg)
                check(bc2.photoPath.indexOf("/90_System/95_Attachments/Body_Tracker/") !== -1
                    && bc2.photoVaultRel.indexOf("90_System/95_Attachments/Body_Tracker/") === 0,
                    "Body photo should auto-route to Nexus vault Body_Tracker dir, got " + bc2.photoPath + " / " + bc2.photoVaultRel)

                // Combined Timeline lives inside Progress tab
                const progressBtn = findChild(view, "bodyViewProgressButton")
                check(progressBtn !== null, "bodyViewProgressButton missing")
                progressBtn.clicked()
                check(view.bodyGalleryMode === "progress", "Progress mode did not activate")
                tryVerify(() => findChild(view, "bodyProgressPanel")?.visible === true && findChild(view, "bodyCheckinsListView")?.visible === true, 2000)
                let thumb = null
                tryVerify(() => {
                    thumb = findChild(view, "bodyCheckinThumbnail_" + bc2.id)
                    return thumb !== null
                }, 2000)
                check(thumb.asynchronous === true && thumb.cache === false
                    && thumb.sourceSize.width <= 280 && thumb.sourceSize.height <= 280,
                    "Thumbnail Image violated async/bounded sourceSize contract")
                check(findChild(view, "bodyEditCheckin_" + bc2.id) !== null && findChild(view, "bodyDeleteCheckin_" + bc2.id) !== null,
                    "Combined timeline edit/delete actions missing in Progress")

                const compareBtn = findChild(view, "bodyViewCompareButton")
                compareBtn.clicked()
                check(view.bodyGalleryMode === "compare", "Compare mode did not activate")
                const body3dBtn = findChild(view, "bodyViewBody3dButton")
                check(body3dBtn !== null, "bodyViewBody3dButton missing")
                svc.updateBodyProfile({ birthYear: 1995, gender: "male", heightCm: 175, bmiStandard: "asian" })
                check(svc.updateBodyCheckin(bc1Id, { waistCm: 83.0, neckCm: 38.0 }) === true, "updateBodyCheckin(bc1) failed")
                check(svc.updateBodyCheckin(bc2.id, { waistCm: 80.5, neckCm: 38.0 }) === true, "updateBodyCheckin(bc2) failed")
                body3dBtn.clicked()
                check(view.bodyGalleryMode === "body3d", "Body 3D mode did not activate")
                tryVerify(() => findChild(view, "body3DMetricsPanel")?.visible === true && findChild(view, "body3dMannequinCanvas")?.visible === true, 2000)
                const stageRect = findChild(view, "body3dStageRect")
                const orbitCtrl = findChild(view, "body3dOrbitControls")
                const profToggleTop = findChild(view, "body3dToggleProfileButton")
                check(stageRect !== null && orbitCtrl !== null && profToggleTop !== null, "3D stage overlays missing")
                const orbPt = orbitCtrl.mapToItem(stageRect, 0, 0)
                const profPt = profToggleTop.mapToItem(stageRect, 0, 0)
                check(orbPt.x > stageRect.width * 0.5 && orbPt.y >= 0 && orbPt.y <= 16,
                    "BodyOrbitControls must be anchored top-right inside 3D stage, got x=" + orbPt.x + " y=" + orbPt.y + " stageW=" + stageRect.width)
                check(profPt.x >= 0 && profPt.x <= 16 && profPt.y >= 0 && profPt.y <= 16 && (profPt.x + profToggleTop.width) < orbPt.x,
                    "Profile button must sit top-left without colliding with orbit controls")
                const man3d = findChild(view, "body3dMannequinCanvas")
                tryVerify(() => Boolean(man3d._lastHitResult && man3d._lastHitResult.ringZones && man3d._lastHitResult.ringZones.length >= 4), 2000)
                for (const rz of man3d._lastHitResult.ringZones) {
                    check(rz.y >= 44, "Measurement chip overlapped top overlay controls: " + JSON.stringify(rz))
                }
                const initYaw = man3d.yawDeg
                const dragTarget = man3d
                test.mousePress(dragTarget, dragTarget.width * 0.5, dragTarget.height * 0.5, Qt.LeftButton)
                test.mouseMove(dragTarget, dragTarget.width * 0.5 + 36, dragTarget.height * 0.5, 20)
                test.mouseRelease(dragTarget, dragTarget.width * 0.5 + 36, dragTarget.height * 0.5, Qt.LeftButton)
                tryVerify(() => Math.abs(man3d.yawDeg - initYaw) > 5, 1500)
                tryVerify(() => man3d._shownFrameIdx === man3d._targetFrameIdx, 1500)
                const sBuf0 = findChild(man3d, "body3dSheetBuffer_0")
                const sBuf1 = findChild(man3d, "body3dSheetBuffer_1")
                const sBuf2 = findChild(man3d, "body3dSheetBuffer_2")
                const sBuf3 = findChild(man3d, "body3dSheetBuffer_3")
                if (man3d._hasTurntableData) {
                    check(sBuf0 !== null && sBuf1 !== null && sBuf2 !== null && sBuf3 !== null, "4-sheet preloaded Image nodes missing")
                    const visCount = [sBuf0, sBuf1, sBuf2, sBuf3].filter(b => b.visible).length
                    check(visCount === 1, "Exactly one turntable sheet buffer must be visible, got " + visCount)
                }
                const orbitRightBtn = findChild(view, "bodyOrbitRightButton")
                check(orbitRightBtn !== null, "bodyOrbitRightButton missing")
                const preOrbitYaw = man3d.yawDeg
                const orbMouse = orbitRightBtn.children[1]
                test.mouseClick(orbitRightBtn, orbitRightBtn.width * 0.5, orbitRightBtn.height * 0.5, Qt.LeftButton)
                tryVerify(() => {
                    const diff = Math.abs(((man3d.yawDeg - preOrbitYaw + 540) % 360) - 180)
                    return Math.abs(diff - 45) < 6
                }, 1200)
                const waistZone = man3d._lastHitResult.ringZones.find(r => r.zone === "waistCm")
                check(!!waistZone, "waistCm ringZone missing on 3D mannequin")
                test.mouseClick(dragTarget, waistZone.x + waistZone.w * 0.5, waistZone.y + waistZone.h * 0.5, Qt.LeftButton)
                tryVerify(() => view.showMeasurementsDrawer === true && view.bodyComposerOpen === true, 1500)
                tryVerify(() => findChild(view, "bodyAttachPhotoButton")?.visible === true, 1500)

                // Top-sliding Profile input panel: hidden until button clicked, slides above 3D Body (zero modal backdrop/popup), validates inputs & closes via Escape/Cancel/Save
                check(findChild(view, "body3dProfileBackdrop") === null, "body3dProfileBackdrop popup scrim must be removed")
                const bodyPanel = findChild(view, "body3DMetricsPanel")
                const stageCard = findChild(view, "body3dStageCard")
                const profSlideWrap = findChild(view, "body3dProfileSlideWrap")
                const profOverlay = findChild(view, "body3dProfileOverlay")
                const profToggle = findChild(view, "body3dToggleProfileButton")
                const profCancel = findChild(view, "body3dCancelProfileButton")
                const profSave = findChild(view, "body3dSaveProfileButton")
                check(bodyPanel !== null && stageCard !== null && profSlideWrap !== null && profOverlay !== null && profOverlay.visible === false && profCancel !== null && profSave !== null,
                    "Top-sliding Profile drawer controls missing or not collapsed initially")
                profToggle.clicked()
                tryVerify(() => bodyPanel.profileEditorOpen === true && profOverlay.visible === true && profSlideWrap.height >= profOverlay.height - 2 && findChild(view, "body3dHeightField")?.visible === true, 1500)
                const ovInitPt = profOverlay.mapToItem(stageCard, 0, 0)
                const stInitPt = stageRect.mapToItem(stageCard, 0, 0)
                check(ovInitPt.x >= 0 && (ovInitPt.y + profOverlay.height) <= (stInitPt.y + 2),
                    "Top-sliding Profile panel must sit above body3dStageRect instead of overlapping it: ovBottom=" + (ovInitPt.y + profOverlay.height) + " stageTop=" + stInitPt.y)
                const hField = findChild(view, "body3dHeightField")
                const byField = findChild(view, "body3dBirthYearField")
                const errLabel = findChild(view, "body3dProfileInputError")
                const prevBirthYear = svc.bodyProfile.birthYear
                // Clicking Done/Toggle with invalid height must keep drawer open & show validation error
                hField.text = "10"
                profSave.clicked()
                tryVerify(() => profOverlay.visible === true && errLabel?.visible === true, 1500)
                // Committing valid birth year must NOT wipe active height error or clobber user's invalid draft
                byField.text = "1996"
                byField.commitBirthYear()
                wait(20)
                check(errLabel?.visible === true && hField.text === "10",
                    "Committing valid birth year erased height error or draft: err=" + errLabel?.visible + " text=" + hField.text)
                // Escape cancels drawer cleanly, clears error, and resyncs field text to saved value (even if focused)
                hField.forceActiveFocus()
                wait(20)
                const wasComposerOpen = view.bodyComposerOpen
                check(dashboard.handleEscape() === true && bodyPanel.profileEditorOpen === false,
                    "DashboardContent.handleEscape() did not close sliding profile drawer before composer")
                tryVerify(() => profOverlay.visible === false, 1500)
                // External profile update must sync into fields so opening + Done never overwrites external changes
                svc.updateBodyProfile({ heightCm: 175, birthYear: prevBirthYear || 1995 })
                wait(20)
                profToggle.clicked()
                tryVerify(() => profOverlay.visible === true && profSlideWrap.height >= profOverlay.height - 2 && errLabel?.visible === false && hField.text === "175", 1500)
                // Cancel button dismisses drawer cleanly
                view.bodyComposerOpen = false
                wait(20)
                profCancel.clicked()
                tryVerify(() => bodyPanel.profileEditorOpen === false && profOverlay.visible === false && view.bodyComposerOpen === false, 1500)
                // Reopen & save cleanly via Save button -> preserves external birthYear
                profToggle.clicked()
                tryVerify(() => profOverlay.visible === true && profSlideWrap.height >= profOverlay.height - 2, 1500)
                profSave.clicked()
                tryVerify(() => bodyPanel.profileEditorOpen === false && profOverlay.visible === false && svc.bodyProfile.heightCm === 175 && svc.bodyProfile.birthYear === (prevBirthYear || 1995), 1500)
                view.bodyComposerOpen = wasComposerOpen
                const wField = findChild(view, "bodyWaistField")
                const saveBodyBtn = findChild(view, "bodySaveCheckinButton")
                const preErrCnt = svc.bodyCheckins.length
                wField.text = "15"
                saveBodyBtn.clicked()
                check(svc.errorMessage.length > 0 && svc.bodyCheckins.length === preErrCnt,
                    "Out-of-range waist=15 should fail validation with errorMessage instead of silent drop")
                wField.text = ""
                svc.errorMessage = ""

                check((svc.latestBodyMetrics?.bmi ?? 0) > 20 && (svc.latestBodyMetrics?.whtr ?? 0) > 0.4 && (svc.latestBodyMetrics?.bfp ?? 0) > 5 && (svc.latestBodyMetrics?.ffmiDisplay ?? 0) > 15,
                    "Expected live BMI/WHtR/BFP/FFMI metrics after height+waist+neck profile")
                check(svc.bodyTrendMatrix?.available === true && svc.bodyTrendMatrix?.key === "effective_fat_loss",
                    "Expected 9-state trend matrix effective_fat_loss, got " + JSON.stringify(svc.bodyTrendMatrix))
                const bmiLbl = findChild(view, "body3dBmiValue")
                const bfpLbl = findChild(view, "body3dBfpValue")
                check(bmiLbl !== null && bmiLbl.text !== "—" && bfpLbl !== null && bfpLbl.text.includes("%"),
                    "Body3D KPI tiles did not populate")
                const prevRest = svc.restTotalSec
                findChild(view, "exercisesRestMinus15Button").clicked()
                check(svc.restTotalSec === Math.max(5, prevRest - 15), "Rest timer -15s button failed: " + svc.restTotalSec)
                findChild(view, "exercisesRestPlus15Button").clicked()
                check(svc.restTotalSec === prevRest, "Rest timer +15s button failed: " + svc.restTotalSec)
                const preFirstId = svc.dayPlan.exercises[0].id
                const preSecondId = svc.dayPlan.exercises[1].id
                svc.moveExercise(preSecondId, -1)
                check(svc.dayPlan.exercises[0].id === preSecondId && svc.dayPlan.exercises[1].id === preFirstId, "moveExercise reorder failed")
                view.confirmDeleteCheckinId = bc2.id
                findChild(view, "bodyViewProgressButton").clicked()
                check(view.confirmDeleteCheckinId === "", "Switching Body Tracker tabs did not clear confirmDeleteCheckinId")

                view.previewCheckin = bc2
                const modal = findChild(view, "bodyPhotoPreviewModal")
                check(modal !== null && modal.visible === true, "Photo preview modal did not open")
                check(dashboard.handleEscape() === true && view.previewCheckin === null,
                    "DashboardContent.handleEscape() did not dismiss photo preview modal")

                check(svc.deleteBodyCheckin(bc1Id) === true && svc.bodyCheckins.length === 1,
                    "Deleting body check-in failed")

                // Automatic 2-way Weekly Planner sync (no manual Sync/Import buttons needed)
                tryVerify(() => Events.list.some(ev => String(ev.title).indexOf("[Workout]") === 0), 3000)

                const origDate = svc.selectedDate
                svc.stepDate(1)
                const tomorrowStr = svc.selectedDate
                const tParts = tomorrowStr.split("-")
                const startDt = new Date(Number(tParts[0]), Number(tParts[1]) - 1, Number(tParts[2]), 17, 0, 0)
                const endDt = new Date(Number(tParts[0]), Number(tParts[1]) - 1, Number(tParts[2]), 18, 0, 0)
                Events.addEvent(
                    "[Workout] Legs Hypertrophy",
                    "- Hack Squat — 4 × 10 · 100 kg\n- Seated Leg Curl — 3 × 12 · 45 kg\n#workout",
                    startDt.toISOString(),
                    "reminder",
                    "normal",
                    15,
                    "none",
                    endDt.toISOString(),
                    false
                )
                tryVerify(() => svc.dayPlan.exercises.some(e => e.name === "Hack Squat" && e.weight === 100), 3000)

                dashboard.selectPage("weeklyPlanner")
                tryCompare(dashboard, "currentPageId", "weeklyPlanner", 3000)
                let plannerView = null
                tryVerify(() => {
                    plannerView = findChild(dashboard, "dashboardWeeklyPlanner")
                    return plannerView !== null && plannerView.visible
                }, 3000)
                check(findChild(plannerView, "plannerExercisesAction") === null,
                    "plannerExercisesAction tab-jump button should be removed from DashboardWeeklyPlanner")
                dashboard.selectPage("exercisesTracker")
                tryCompare(dashboard, "currentPageId", "exercisesTracker", 3000)

                const workoutCard = findChild(view, "exercisesWorkoutCard")
                const bodyCard = findChild(view, "exercisesBodyTrackerCard")
                const openSettingsBtn = findChild(view, "exercisesOpenSettingsButton")
                check(workoutCard !== null && workoutCard.border.width === 0,
                    "exercisesWorkoutCard should have border.width === 0")
                check(bodyCard !== null && bodyCard.border.width === 0,
                    "exercisesBodyTrackerCard should have border.width === 0")
                check(openSettingsBtn !== null && openSettingsBtn.visible === true,
                    "exercisesOpenSettingsButton missing from Exercises Tracker header")
                const origWinW = win.width
                for (const testW of [600, 768, 880, 1382, 1728]) {
                    win.width = testW
                    wait(25)
                    for (const tabBtnName of ["bodyViewBody3dButton", "bodyViewCompareButton", "bodyViewProgressButton", "bodyAttachPhotoButton", "bodySaveCheckinButton", "bodyNoteField"]) {
                        const tb = findChild(view, tabBtnName)
                        check(tb !== null && tb.visible === true, tabBtnName + " missing at width " + testW)
                        const pt = tb.mapToItem(bodyCard, 0, 0)
                        check(pt.x >= -1 && (pt.x + tb.width) <= (bodyCard.width + 2),
                            tabBtnName + " overflowed bodyCard at width " + testW + ": x=" + pt.x + " w=" + tb.width + " cardW=" + bodyCard.width)
                    }
                    const exNameCheck = findChild(view, "exerciseNameField")
                    const exSubCheck = findChild(view, "exerciseSubmitButton")
                    check(exNameCheck !== null && exNameCheck.width >= 150,
                        "exerciseNameField crushed at width " + testW + ": w=" + (exNameCheck?.width ?? 0))
                    const exSubPt = exSubCheck.mapToItem(workoutCard, 0, 0)
                    check(exSubPt.x >= -1 && (exSubPt.x + exSubCheck.width) <= (workoutCard.width + 2),
                        "exerciseSubmitButton overflowed workoutCard at width " + testW)
                }
                // Boundary-size checks for 3D Body header buttons & top-sliding Profile panel
                findChild(view, "bodyViewBody3dButton").clicked()
                tryVerify(() => findChild(view, "body3dStageRect")?.visible === true, 2000)
                view.bodyComposerOpen = false
                for (const testW of [600, 768, 880, 1382, 1728]) {
                    win.width = testW
                    wait(25)
                    const stCard = findChild(view, "body3dStageCard")
                    const stRect = findChild(view, "body3dStageRect")
                    const pBtn = findChild(view, "body3dToggleProfileButton")
                    const oCtrl = findChild(view, "body3dOrbitControls")
                    const pWrap = findChild(view, "body3dProfileSlideWrap")
                    const pOv = findChild(view, "body3dProfileOverlay")
                    check(stCard && stRect && pBtn && oCtrl && pWrap && pOv, "3D controls missing at width " + testW)
                    const pPt = pBtn.mapToItem(stRect, 0, 0)
                    const oPt = oCtrl.mapToItem(stRect, 0, 0)
                    check(pPt.x >= 0 && (pPt.x + pBtn.width + 4) <= oPt.x && (oPt.x + oCtrl.width) <= (stRect.width + 1),
                        "3D top overlays collided/overflowed at width " + testW + ": p=" + pPt.x + "+" + pBtn.width + " o=" + oPt.x + "+" + oCtrl.width + " stageW=" + stRect.width)
                    pBtn.clicked()
                    tryVerify(() => pOv.visible === true && pWrap.slideFactor >= 0.999 && Math.abs(pWrap.height - pOv.height) <= 1, 1500)
                    wait(20)
                    const ovPt = pOv.mapToItem(stCard, 0, 0)
                    const stInCard = stRect.mapToItem(stCard, 0, 0)
                    check(pOv.visible === true && ovPt.x >= 0 && (ovPt.x + pOv.width) <= (stCard.width + 1) && (ovPt.y + pOv.height) <= (stInCard.y + 2),
                        "body3dProfileOverlay overflowed or overlapped stage at width " + testW
                        + " (ov=" + ovPt.x + "," + ovPt.y + " " + pOv.width + "x" + pOv.height
                        + " wrapH=" + pWrap.height + " sf=" + pWrap.slideFactor
                        + " stageY=" + stInCard.y + " cardW=" + stCard.width + ")")
                    pBtn.clicked()
                    tryVerify(() => pOv.visible === false && pWrap.visible === false, 1500)
                }
                const shotDirFull = String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim()
                if (shotDirFull.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    const curManFull = findChild(view, "body3dMannequinCanvas")
                    tryVerify(() => !curManFull._hasTurntableData || curManFull._frameReady, 2000)
                    for (const sw of [900, 1280, 1920]) {
                        win.width = sw
                        wait(120)
                        let s1 = false
                        bodyCard.grabToImage(res => {
                            res.saveToFile(shotDirFull + "/bt_w" + sw + "_body3d.png")
                            s1 = true
                        })
                        tryVerify(() => s1, 2000)
                    }
                    win.width = 1280
                    wait(80)
                    const pBtnShot = findChild(view, "body3dToggleProfileButton")
                    const pWrapShot = findChild(view, "body3dProfileSlideWrap")
                    const pOvShot = findChild(view, "body3dProfileOverlay")
                    pBtnShot.clicked()
                    tryVerify(() => pOvShot.visible === true && pWrapShot.height >= pOvShot.height - 2, 1500)
                    wait(60)
                    let s2 = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_profile.png")
                        s2 = true
                    })
                    tryVerify(() => s2, 2000)
                    pBtnShot.clicked()
                    tryVerify(() => pOvShot.visible === false && pWrapShot.visible === false, 1500)
                    view.bodyComposerOpen = true
                    view.showMeasurementsDrawer = true
                    wait(120)
                    let s2c = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_composer_inputs.png")
                        s2c = true
                    })
                    tryVerify(() => s2c, 2000)
                    view.bodyComposerOpen = false
                    view.showMeasurementsDrawer = false
                    wait(40)
                    findChild(view, "bodyViewProgressButton").clicked()
                    tryVerify(() => findChild(view, "bodyProgressPanel")?.visible === true, 2000)
                    wait(120)
                    let s3 = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_progress.png")
                        s3 = true
                    })
                    tryVerify(() => s3, 2000)
                    const progFlick = findChild(view, "bodyProgressPanel")
                    if (progFlick && progFlick.contentHeight > progFlick.height) {
                        progFlick.contentY = Math.max(0, progFlick.contentHeight - progFlick.height)
                        wait(80)
                        let s4 = false
                        bodyCard.grabToImage(res => {
                            res.saveToFile(shotDirFull + "/bt_w1280_progress_timeline.png")
                            s4 = true
                        })
                        tryVerify(() => s4, 2000)
                    }
                }
                win.width = origWinW
                wait(20)
                const settingsSrc = AlisIntergration.settingsSource("exercisesTracker")
                check(settingsSrc.endsWith("/modules/settings/DashboardExercisesTrackerSettings.qml"),
                    "exercisesTracker settingsSource not registered: " + settingsSrc)
                const settingsComp = Qt.createComponent(settingsSrc)
                check(settingsComp.status === Component.Ready,
                    "DashboardExercisesTrackerSettings.qml failed to compile: " + settingsComp.errorString())
                const settingsView = settingsComp.createObject(win, { width: 720 })
                check(settingsView !== null && settingsView.implicitHeight > 100,
                    "DashboardExercisesTrackerSettings failed to instantiate")
                check(findChild(settingsView, "exercisesSettingsReminderSelector") !== null,
                    "exercisesSettingsReminderSelector missing in Settings")
                check(findChild(settingsView, "exercisesSettingsPhotoStorageModeSelector") !== null,
                    "exercisesSettingsPhotoStorageModeSelector missing in Settings")
                check(findChild(settingsView, "exercisesSettingsPhotosStorageStatus") !== null,
                    "exercisesSettingsPhotosStorageStatus missing in Settings")
                svc.updatePreferences({
                    bodyPhotosStorageMode: "custom",
                    bodyPhotosCustomDir: "90_System/CustomBody"
                })
                wait(80)
                const customField = findChild(settingsView, "exercisesSettingsCustomPhotoDirField")
                const browsePhotoBtn = findChild(settingsView, "exercisesSettingsBrowsePhotoDirButton")
                check(customField !== null && customField.visible === true && browsePhotoBtn !== null && browsePhotoBtn.visible === true,
                    "Custom photo directory controls should become visible in custom storage mode")
                svc.updatePreferences({ bodyPhotosStorageMode: "auto", bodyPhotosCustomDir: "" })
                settingsView.destroy()

                // Verify future-workout vs completed/past-workout notification state preservation
                let spams = 0
                const onEvt = () => { spams++ }
                const onRem = () => { spams++ }
                Events.eventTriggered.connect(onEvt)
                Events.reminderTriggered.connect(onRem)
                const pastDate = "2020-05-01"
                svc.selectDate(pastDate)
                svc.addExercise({ name: "Past Squat", category: "legs", sets: 3, reps: "8", weight: 60 })
                let pastEv = null
                tryVerify(() => {
                    pastEv = Events.list.find(e => String(e.description || "").includes("#workout · " + pastDate))
                    return Boolean(pastEv && pastEv.notified === true && pastEv.reminderNotified === true)
                }, 3000)
                Events.checkDueEvents()
                check(spams === 0, "Past synced workout emitted unexpected notification(s): " + spams)

                const futureDate = "2099-05-01"
                svc.selectDate(futureDate)
                svc.addExercise({ name: "Future Press", category: "chest", sets: 3, reps: "8", weight: 50 })
                let futEv = null
                tryVerify(() => {
                    futEv = Events.list.find(e => String(e.description || "").includes("#workout · " + futureDate))
                    return Boolean(futEv && futEv.notified === false && futEv.reminderMinutes === 15)
                }, 3000)
                Events.updateEvent(futEv.id, { notified: true, reminderNotified: true })
                const futExId = svc.dayPlan.exercises[0].id
                svc.updateExercise(futExId, { reps: "12" })
                wait(200)
                futEv = Events.list.find(e => Number(e.id) === Number(futEv.id))
                check(futEv.notified === true && futEv.reminderNotified === true,
                    "Updating future workout description reset notified/reminderNotified flags")
                Events.checkDueEvents()
                check(spams === 0, "Unchanged start time re-triggered notification after workout edit")
                const futureDate2 = "2099-05-02"
                svc.selectDate(futureDate2)
                svc.addExercise({ name: "Completed Bench", category: "chest", sets: 3, reps: "8", weight: 50 })
                let futEv2 = null
                tryVerify(() => {
                    futEv2 = Events.list.find(e => String(e.description || "").includes("#workout · " + futureDate2))
                    return Boolean(futEv2 && futEv2.notified === false)
                }, 3000)
                svc.toggleExercise(svc.dayPlan.exercises[0].id)
                tryVerify(() => {
                    futEv2 = Events.list.find(e => Number(e.id) === Number(futEv2.id))
                    return Boolean(futEv2 && futEv2.notified === true && futEv2.reminderNotified === true && futEv2.reminderMinutes === 0)
                }, 3000)
                Events.eventTriggered.disconnect(onEvt)
                Events.reminderTriggered.disconnect(onRem)

                svc.selectDate(origDate)
                verifyNexusExport(svc)
                svc.flushSave()
                tryVerify(() => !(AlisIntergration.nexus?.docBusy ?? false), 4000)
                wait(250)
                check(String(AlisIntergration.nexus?.todayJournalInfo?.weight ?? "") === "71.4",
                    "Expected todayJournalInfo.weight === 71.4, got info=" + JSON.stringify(AlisIntergration.nexus?.todayJournalInfo) + " aqua=" + Persistent.states?.aquaCheckIn?.weight)
                // Reverse sync: updating Journal weight in Nexus -> syncs back into ExercisesTracker bodyCheckins
                AlisIntergration.nexus._syncJournalToCompanion(svc.todayStr, undefined, undefined, "72.8")
                tryVerify(() => svc.bodyCheckins.some(bc => bc && bc.journalSync === true && Math.abs(Number(bc.weightKg) - 72.8) < 0.05), 4000)
                const syncedEntry = svc.bodyCheckins.find(bc => bc && bc.journalSync === true)
                check(!!syncedEntry, "Expected journalSync bodyCheckin after reverse journal weight update")
                check(svc.deleteBodyCheckin(syncedEntry.id) === true && svc.bodyCheckins.length === 1,
                    "Failed cleaning temporary journalSync test entry")
                AlisIntergration.nexus._syncJournalToCompanion(svc.todayStr, undefined, undefined, "71.4")
                wait(50)
                svc.flushSave()
                wait(150)
                console.info("ET_RUNTIME_INITIAL_PASS", checks)
            } catch (err) {
                console.error("ET_RUNTIME_FAIL", err.message, err.stack)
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


OFFSCREEN_DIRECT_SHELL_QML = r"""
pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.dashboard

ShellRoot {
    id: root
    Component.onCompleted: Quickshell.watchFiles = false
    property bool tabPresentationActive: true
    readonly property var trackerItem: trackerLoader.item

    Window {
        id: win
        visible: true
        width: 1280
        height: 840
        color: "#11161d"

        DashboardHeader {
            id: header
            width: parent.width
            pageIds: ["dashboard", "weeklyPlanner", "exercisesTracker"]
            pageCount: 3
            currentPage: 2
        }

        Loader {
            id: trackerLoader
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            active: AlisIntergration.exercisesTrackerEnabled && AlisIntergration.exercisesTrackerDashboardSource().length > 0
            source: active ? AlisIntergration.exercisesTrackerDashboardSource() : ""
            Binding {
                target: root.trackerItem
                property: "presentationActive"
                when: trackerLoader.status === Loader.Ready && root.trackerItem !== null
                value: root.tabPresentationActive
            }
        }
    }

    TestCase {
        id: test
        when: false
        optional: true
        property int checks: 0
        function check(cond, msg) {
            checks++
            if (!cond)
                throw new Error(msg)
        }

        function run() {
            try {
                tryCompare(Config, "ready", true, 5000)
                tryCompare(Events, "ready", true, 5000)
                tryCompare(AlisIntergration, "available", true, 5000)
                tryVerify(() => AlisIntergration.exercisesTrackerEnabled === true, 4000)
                tryCompare(trackerLoader, "status", Loader.Ready, 4000)
                tryVerify(() => AlisIntergration.exercisesTracker !== null, 4000)
                const svc = AlisIntergration.exercisesTracker
                tryCompare(svc, "ready", true, 4000)

                check(header.pageLabel("exercisesTracker") === "Exercises Tracker",
                    "DashboardHeader.pageLabel('exercisesTracker') mismatch")

                if (Quickshell.env("ET_PHASE") === "restart") {
                    check(svc.dayPlan.totalExercises >= 5,
                        "Persisted exercises did not reload after restart: " + svc.dayPlan.totalExercises)
                    check(svc.dayPlan.completedExercises >= 2,
                        "Completed exercise state did not survive restart")
                    check(svc.bodyCheckins.length === 1,
                        "Body check-in count mismatch after restart: " + svc.bodyCheckins.length)
                    check(svc.bodyCheckins[0].weightKg === 71.4 && svc.bodyCheckins[0].hasPhoto === true,
                        "Persisted body check-in metrics/photo missing after restart")
                    check(svc.state.legacyFixtureMarker === "keep-intact",
                        "Legacy unknown top-level field was dropped during save/reload")
                    console.info("ET_RUNTIME_RESTART_PASS", checks)
                    Qt.quit()
                    return
                }

                const view = root.trackerItem
                check(view !== null && view.objectName === "dashboardExercisesTracker",
                    "DashboardExercisesTracker did not mount")

                // 1. Apply Push template + add custom exercise + check off & step sets
                svc.applyTemplate("push", true)
                check(svc.dayPlan.totalExercises === 4, "Push template should load 4 exercises")

                const nameField = findChild(view, "exerciseNameField")
                const setsField = findChild(view, "exerciseSetsField")
                const repsField = findChild(view, "exerciseRepsField")
                const weightField = findChild(view, "exerciseWeightField")
                const submitBtn = findChild(view, "exerciseSubmitButton")
                check(nameField && setsField && repsField && weightField && submitBtn, "Composer controls missing")

                nameField.text = "Weighted Dips"
                setsField.text = "3"
                repsField.text = "10"
                weightField.text = "20"
                submitBtn.clicked()

                check(svc.dayPlan.totalExercises === 5, "Adding custom exercise failed")
                const firstId = svc.dayPlan.exercises[0].id
                const dipsEx = svc.dayPlan.exercises.find(e => e.name === "Weighted Dips")
                check(!!dipsEx, "Weighted Dips missing from dayPlan")

                svc.toggleExercise(firstId)
                svc.stepExerciseSets(dipsEx.id, 3)
                check(svc.dayPlan.completedExercises === 2, "Expected 2 completed exercises")
                check(svc.dayPlan.volumeKg > 600, "Expected positive training volume")

                // 1b. Removed buttons/banners must not be mounted + Search + Detail inspector
                check(findChild(view, "exercisesOpenPlannerButton") === null, "exercisesOpenPlannerButton must be removed")
                check(findChild(view, "exercisesOpenNexusButton") === null, "exercisesOpenNexusButton must be removed")
                check(findChild(view, "exercisesSyncPlannerButton") === null, "exercisesSyncPlannerButton must be removed")
                check(findChild(view, "exercisesExportNexusButton") === null, "exercisesExportNexusButton must be removed")
                check(findChild(view, "exercisesPlannerSyncBanner") === null, "exercisesPlannerSyncBanner must be removed")

                tryVerify(() => svc.searchExercises("Barbell Bench").some(e => e.title === "Barbell Bench Press" && e.relPath.length > 0), 4000)
                nameField.text = "Barbell Bench"
                const searchToggleBtn = findChild(view, "exerciseSearchToggleButton")
                check(searchToggleBtn !== null, "exerciseSearchToggleButton missing")
                searchToggleBtn.clicked()
                tryVerify(() => findChild(view, "exerciseSearchDropdown")?.visible === true, 2000)
                let searchFirst = null
                let thumbOff = null
                tryVerify(() => {
                    searchFirst = findChild(view, "exerciseSearchResult_0")
                    thumbOff = findChild(view, "exerciseSearchThumb_0")
                    return searchFirst !== null && thumbOff !== null && thumbOff.hasSheet === true
                }, 4000)
                searchFirst.clicked()
                setsField.text = "3"
                repsField.text = "8"
                weightField.text = "80"
                submitBtn.clicked()

                const benchEx = svc.dayPlan.exercises.find(
                    e => e.name === "Barbell Bench Press" && String(e.nexusRelPath || "").length > 0
                )
                check(!!benchEx, "Linked Nexus exercise was not attached on add")
                const benchTitleOff = findChild(view, "exerciseTitleText_" + benchEx.id)
                const benchNexusOff = findChild(view, "exerciseNexusIcon_" + benchEx.id)
                check(benchTitleOff !== null && benchNexusOff !== null && benchNexusOff.visible === true, "Nexus icon beside exercise title missing (offscreen)")
                const titlePosOff = benchTitleOff.mapToItem(view, 0, 0)
                const iconPosOff = benchNexusOff.mapToItem(view, 0, 0)
                check(iconPosOff.x >= titlePosOff.x + benchTitleOff.width && iconPosOff.x <= titlePosOff.x + benchTitleOff.width + 14,
                    "Nexus hub icon detached horizontally from title (offscreen): titleEnd=" + (titlePosOff.x + benchTitleOff.width) + " iconX=" + iconPosOff.x)
                check((iconPosOff.x + benchNexusOff.width) <= (benchTitleOff.parent.mapToItem(view, 0, 0).x + benchTitleOff.parent.width + 1),
                    "Nexus hub icon overflowed title row bounds (offscreen)")
                check(Math.abs((iconPosOff.y + benchNexusOff.height * 0.5) - (titlePosOff.y + benchTitleOff.height * 0.5)) <= 3.5,
                    "Nexus hub icon vertically misaligned with title (offscreen)")
                let inspectArea = null
                tryVerify(() => {
                    inspectArea = findChild(view, "exerciseInspectArea_" + benchEx.id)
                    return inspectArea !== null
                }, 2000)
                inspectArea.clicked(null)
                const detailPanelOff = findChild(view, "exercisesDetailPanel")
                tryVerify(() => detailPanelOff?.visible === true, 2000)
                tryVerify(() => !view.inspectedDetail?.loading && (view.inspectedDetail?.steps?.length ?? 0) >= 2 && (view.inspectedDetail?.tips?.length ?? 0) >= 1, 4000)
                check(findChild(view, "exercisesDetailStepsCard") === null, "Detail steps card should be removed (integrated into Demo Stage)")
                check(findChild(view, "exercisesDetailMediaCard") === null, "Separate exercisesDetailMediaCard must be removed (merged into 3D Target Muscles)")
                check(findChild(view, "exercisesDetailTipsCard") === null, "Detail panel must stay fixed height without bottom Tips card (offscreen)")
                const detailAnatomyOff = findChild(view, "exercisesDetailAnatomyCard")
                const detailProfileOff = findChild(view, "exercisesDetailProfileCard")
                const unifiedStageOff = findChild(view, "exercisesDetailUnified3DStage")
                const chipsFlickOff = findChild(view, "exercisesDetailMuscleChipsFlickable")
                const chipsRowOff = findChild(view, "exercisesDetailMuscleChipsRow")
                check(detailAnatomyOff?.visible === true && detailProfileOff?.visible === true && unifiedStageOff?.visible === true, "Unified 3D detail cards missing (offscreen)")
                check(detailAnatomyOff.y + detailAnatomyOff.height <= detailPanelOff.height + 2 && detailProfileOff.y + detailProfileOff.height <= detailPanelOff.height + 2,
                    "Fixed-height Detail cards overflowed right panel (offscreen)")
                check(chipsFlickOff?.visible === true && chipsRowOff !== null && chipsFlickOff.height <= 28 && chipsRowOff.height <= 28,
                    "Muscle chips strip must remain single-row horizontal (offscreen)")
                check(chipsFlickOff.flickableDirection === Flickable.HorizontalFlick, "Muscle chips Flickable must scroll horizontally only (offscreen)")
                const demoStageOff = findChild(view, "exercisesDetailDemoStage")
                const detailBodyMapOff = findChild(view, "exercisesDetailBodyMapCanvas")
                check(demoStageOff?.visible === true && demoStageOff.effectiveSourceMode === "demo3d", "Detail interactive 3D Demo Stage missing or not demo3d (offscreen)")
                check(detailBodyMapOff !== null && detailBodyMapOff.visible === false, "360° body map should start hidden in Demo mode (offscreen)")
                check(demoStageOff.showCues === false && demoStageOff.effectivePlaying === true && findChild(view, "exerciseDemoCueFooter")?.visible === false,
                    "3D Demo Cues must default OFF with playback active (offscreen)")
                const detailCuesBtnOff = findChild(view, "exerciseDemoCuesToggleButton")
                check(detailCuesBtnOff !== null, "exerciseDemoCuesToggleButton missing (offscreen)")
                detailCuesBtnOff.clicked()
                tryVerify(() => demoStageOff.showCues === true && demoStageOff.effectivePlaying === false && findChild(view, "exerciseDemoCueFooter")?.visible === true, 1500)
                findChild(view, "exercisesDetailModeOrbitButton").clicked()
                tryVerify(() => detailBodyMapOff.visible === true && demoStageOff.visible === false, 1500)
                findChild(view, "exercisesDetailModeDemoButton").clicked()
                tryVerify(() => demoStageOff.visible === true && detailBodyMapOff.visible === false, 1500)
                // Verify Full-Dashboard Large Demo + Female mode in standalone harness too
                const expandBtnOff = findChild(view, "exercisesDetailExpandDemoButton")
                check(expandBtnOff !== null, "exercisesDetailExpandDemoButton missing (offscreen)")
                expandBtnOff.clicked()
                tryVerify(() => view.expandedDemoMeta !== null, 1500)
                const largeViewOff = findChild(view, "expandedExerciseDemoView")
                const largeStageOff = findChild(view, "exercisesLargeDemoStage")
                check(findChild(view, "exercisesLargeDemoTipsCard")?.visible === true, "Large Demo Tips card missing (offscreen)")
                check(largeViewOff?.visible === true && Math.abs(largeViewOff.width - view.width) < 1 && Math.abs(largeViewOff.height - view.height) < 1,
                    "Full-Dashboard Large Demo sizing mismatch (offscreen)")
                check(largeStageOff.showCues === false && largeStageOff.effectivePlaying === true,
                    "Large Demo must reset showCues=false on open (offscreen)")
                svc.updateBodyProfile({ gender: "female" })
                tryVerify(() => largeStageOff._useFemaleSheet === true && String(largeStageOff._sheetUrl).indexOf("female_atlas_") !== -1, 2000)
                svc.updateBodyProfile({ gender: "male" })
                findChild(view, "exercisesLargeDemoBackButton").clicked()
                tryVerify(() => view.expandedDemoMeta === null && largeViewOff.visible === false, 1500)
                findChild(view, "exercisesDetailModeDemoButton").clicked()
                tryVerify(() => demoStageOff.visible === true && detailBodyMapOff.visible === false, 1500)
                check(view.handleEscape() === true, "handleEscape() did not dismiss detail inspector")
                tryVerify(() => {
                    const panel = findChild(view, "exercisesDetailPanel")
                    return panel === null || !panel.visible
                }, 2000)

                // Verify 5+ muscles stay single-row and horizontally scrollable in Detail panel
                check(svc.addExercise({
                    name: "Goblet Squat Multi-Muscle Check",
                    category: "legs",
                    sets: 3,
                    reps: "12",
                    weight: 24,
                    restSec: 75,
                    equipment: "kettlebells",
                    primaryMuscles: ["quadriceps"],
                    secondaryMuscles: ["calves", "glutes", "hamstrings", "shoulders"]
                }), "Failed to add multi-muscle check exercise")
                const gobletMultiEx = svc.dayPlan.exercises.find(e => e.name === "Goblet Squat Multi-Muscle Check")
                check(!!gobletMultiEx, "Multi-muscle check exercise missing from dayPlan")
                view.inspectedExerciseId = gobletMultiEx.id
                tryVerify(() => {
                    const cf = findChild(view, "exercisesDetailMuscleChipsFlickable")
                    const cr = findChild(view, "exercisesDetailMuscleChipsRow")
                    return cf && cr && cf.visible && cf.contentWidth > cf.width && cf.height <= 28 && cr.height <= 28
                }, 2000)
                const multiChipsFlick = findChild(view, "exercisesDetailMuscleChipsFlickable")
                multiChipsFlick.contentX = Math.min(multiChipsFlick.contentWidth - multiChipsFlick.width, 48)
                check(multiChipsFlick.contentX > 0, "Horizontal scroll failed on 5+ muscle chips strip")
                view.inspectedExerciseId = ""
                svc.removeExercise(gobletMultiEx.id)
                tryVerify(() => {
                    const panel = findChild(view, "exercisesDetailPanel")
                    return panel === null || !panel.visible
                }, 2000)

                // 2. Rest timer syncs 2-way with TimerService & keeps running while hidden
                tryCompare(Persistent, "ready", true, 4000)
                svc.startRestTimer(75, "Weighted Dips")
                check(svc.restRunning === true && svc.restRemainingSec >= 74 && svc.restRemainingSec <= 75, "Rest timer did not start")
                check(TimerService.countdownRunning === true && TimerService.countdownSecondsLeft >= 74 && TimerService.countdownLabel === "Weighted Dips",
                    "TimerService did not mirror rest timer")
                root.tabPresentationActive = false
                wait(80)
                check(svc.restRunning === true && TimerService.countdownRunning === true,
                    "Rest timer should remain active via TimerService when hidden")
                TimerService.toggleCountdown()
                check(svc.restRunning === false && svc.restPaused === true && TimerService.countdownPaused === true,
                    "TimerService pause did not sync back to ExercisesTracker")
                TimerService.toggleCountdown()
                check(svc.restRunning === true && svc.restPaused === false && TimerService.countdownRunning === true && !TimerService.countdownPaused,
                    "TimerService resume did not sync back to ExercisesTracker")
                root.tabPresentationActive = true
                TimerService.stopCountdown()
                check(svc.restRunning === false && svc.restRemainingSec === 0 && TimerService.countdownRunning === false && TimerService.countdownLabel === "",
                    "TimerService reset did not clear ExercisesTracker rest timer")

                // Default Body Tracker tab must be 3D Body with Timeline merged into Progress and Profile collapsed inside 3D stage
                check(view.bodyGalleryMode === "body3d", "Body Tracker default tab must be body3d (offscreen), got " + view.bodyGalleryMode)
                check(findChild(view, "bodyViewTimelineButton") === null, "bodyViewTimelineButton must be removed (offscreen)")
                tryVerify(() => findChild(view, "body3DMetricsPanel")?.visible === true && findChild(view, "body3dMannequinCanvas")?.visible === true, 2000)
                check(findChild(view, "body3dProfileBar") === null, "Persistent top body3dProfileBar must be removed (offscreen)")
                check(findChild(view, "body3dProfileOverlay")?.visible === false, "Integrated body3dProfileOverlay must stay hidden until clicked (offscreen)")

                // 3. Body Tracker Photo Check-in (explicit path import, bounded sourceSize, Lightbox Escape, delete)
                check(view.bodyComposerOpen === false, "Body Tracker composer should start collapsed")
                const compToggle = findChild(view, "bodyComposerToggleButton")
                check(compToggle !== null, "bodyComposerToggleButton missing")
                compToggle.clicked()
                tryVerify(() => view.bodyComposerOpen === true && findChild(view, "bodyAttachPhotoButton")?.visible === true, 1500)
                compToggle.clicked()
                tryVerify(() => view.bodyComposerOpen === false && findChild(view, "bodyAttachPhotoButton")?.visible === false, 1500)

                const photo1 = Quickshell.env("ET_PHOTO_1")
                const photo2 = Quickshell.env("ET_PHOTO_2")
                check(svc.addBodyCheckin(photo1, 72.0, 15.1, "Baseline photo"), "First photo import rejected")
                tryVerify(() => !svc.photoImportBusy && svc.bodyCheckins.length === 1, 4000)
                const bc1Id = svc.bodyCheckins[0].id

                check(svc.addBodyCheckin(photo2, 71.4, 14.7, "Post-push check-in"), "Second photo import rejected")
                tryVerify(() => !svc.photoImportBusy && svc.bodyCheckins.length === 2, 4000)
                const bc2 = svc.bodyCheckins[0]
                check(bc2.hasWeightDelta && bc2.weightDeltaKg === -0.6,
                    "Expected -0.6 kg delta, got " + bc2.weightDeltaKg)
                check(bc2.photoPath.indexOf("/90_System/95_Attachments/Body_Tracker/") !== -1
                    && bc2.photoVaultRel.indexOf("90_System/95_Attachments/Body_Tracker/") === 0,
                    "Body photo should auto-route to Nexus vault Body_Tracker dir, got " + bc2.photoPath + " / " + bc2.photoVaultRel)

                // Combined Timeline lives inside Progress tab
                const progBtnOff = findChild(view, "bodyViewProgressButton")
                check(progBtnOff !== null, "bodyViewProgressButton missing (offscreen)")
                progBtnOff.clicked()
                check(view.bodyGalleryMode === "progress", "Progress mode did not activate (offscreen)")
                tryVerify(() => findChild(view, "bodyProgressPanel")?.visible === true && findChild(view, "bodyCheckinsListView")?.visible === true, 2000)
                let thumb = null
                tryVerify(() => {
                    thumb = findChild(view, "bodyCheckinThumbnail_" + bc2.id)
                    return thumb !== null
                }, 2000)
                check(thumb.asynchronous === true && thumb.cache === false
                    && thumb.sourceSize.width <= 280 && thumb.sourceSize.height <= 280,
                    "Thumbnail Image violated async/bounded sourceSize contract")

                findChild(view, "bodyViewCompareButton").clicked()
                check(view.bodyGalleryMode === "compare", "Compare mode did not activate")
                const b3dBtn = findChild(view, "bodyViewBody3dButton")
                check(b3dBtn !== null, "bodyViewBody3dButton missing")
                b3dBtn.clicked()
                check(view.bodyGalleryMode === "body3d", "Body 3D mode did not activate")
                tryVerify(() => findChild(view, "body3DMetricsPanel")?.visible === true && findChild(view, "body3dMannequinCanvas")?.visible === true, 2000)
                const stageRectOff = findChild(view, "body3dStageRect")
                const orbitCtrlOff = findChild(view, "body3dOrbitControls")
                const profToggleOff = findChild(view, "body3dToggleProfileButton")
                check(stageRectOff !== null && orbitCtrlOff !== null && profToggleOff !== null, "3D stage overlays missing (offscreen)")
                const orbPtOff = orbitCtrlOff.mapToItem(stageRectOff, 0, 0)
                const profPtOff = profToggleOff.mapToItem(stageRectOff, 0, 0)
                check(orbPtOff.x > stageRectOff.width * 0.5 && orbPtOff.y >= 0 && orbPtOff.y <= 16,
                    "BodyOrbitControls must be anchored top-right inside 3D stage (offscreen)")
                check(profPtOff.x >= 0 && profPtOff.x <= 16 && profPtOff.y >= 0 && profPtOff.y <= 16 && (profPtOff.x + profToggleOff.width) < orbPtOff.x,
                    "Profile button must sit top-left without colliding with orbit controls (offscreen)")
                const man3d = findChild(view, "body3dMannequinCanvas")
                tryVerify(() => Boolean(man3d._lastHitResult && man3d._lastHitResult.ringZones && man3d._lastHitResult.ringZones.length >= 4), 2000)
                for (const rz of man3d._lastHitResult.ringZones) {
                    check(rz.y >= 44, "Measurement chip overlapped top overlay controls (offscreen): " + JSON.stringify(rz))
                }
                const initYaw = man3d.yawDeg
                test.mousePress(man3d, man3d.width * 0.5, man3d.height * 0.5, Qt.LeftButton)
                test.mouseMove(man3d, man3d.width * 0.5 + 36, man3d.height * 0.5, 20)
                test.mouseRelease(man3d, man3d.width * 0.5 + 36, man3d.height * 0.5, Qt.LeftButton)
                tryVerify(() => Math.abs(man3d.yawDeg - initYaw) > 5, 1500)
                tryVerify(() => man3d._shownFrameIdx === man3d._targetFrameIdx, 1500)
                const sBuf0 = findChild(man3d, "body3dSheetBuffer_0")
                const sBuf1 = findChild(man3d, "body3dSheetBuffer_1")
                const sBuf2 = findChild(man3d, "body3dSheetBuffer_2")
                const sBuf3 = findChild(man3d, "body3dSheetBuffer_3")
                if (man3d._hasTurntableData) {
                    check(sBuf0 !== null && sBuf1 !== null && sBuf2 !== null && sBuf3 !== null, "4-sheet preloaded Image nodes missing (offscreen)")
                    const visCountOff = [sBuf0, sBuf1, sBuf2, sBuf3].filter(b => b.visible).length
                    check(visCountOff === 1, "Exactly one turntable sheet buffer must be visible (offscreen), got " + visCountOff)
                }
                const orbitRightBtn = findChild(view, "bodyOrbitRightButton")
                check(orbitRightBtn !== null, "bodyOrbitRightButton missing (offscreen)")
                const preOrbitYaw = man3d.yawDeg
                test.mouseClick(orbitRightBtn, orbitRightBtn.width * 0.5, orbitRightBtn.height * 0.5, Qt.LeftButton)
                tryVerify(() => {
                    const diff = Math.abs(((man3d.yawDeg - preOrbitYaw + 540) % 360) - 180)
                    return Math.abs(diff - 45) < 6
                }, 1200)
                const waistZone = man3d._lastHitResult.ringZones.find(r => r.zone === "waistCm")
                check(!!waistZone, "waistCm ringZone missing on 3D mannequin (offscreen)")
                test.mouseClick(man3d, waistZone.x + waistZone.w * 0.5, waistZone.y + waistZone.h * 0.5, Qt.LeftButton)
                tryVerify(() => view.showMeasurementsDrawer === true && view.bodyComposerOpen === true, 1500)
                tryVerify(() => findChild(view, "bodyAttachPhotoButton")?.visible === true, 1500)
                // Top-sliding Profile panel opens on click above stage, blocks Done on invalid input, dismisses via Escape/Cancel, and syncs external updates
                check(findChild(view, "body3dProfileBackdrop") === null, "body3dProfileBackdrop popup scrim must be removed (offscreen)")
                const bodyPanelOff = findChild(view, "body3DMetricsPanel")
                const stageCardOff = findChild(view, "body3dStageCard")
                const profSlideWrapOff = findChild(view, "body3dProfileSlideWrap")
                const profOverlayOff = findChild(view, "body3dProfileOverlay")
                const profCancelOff = findChild(view, "body3dCancelProfileButton")
                const profSaveOff = findChild(view, "body3dSaveProfileButton")
                check(bodyPanelOff !== null && stageCardOff !== null && profSlideWrapOff !== null && profOverlayOff !== null && profOverlayOff.visible === false,
                    "Profile slide drawer must start hidden (offscreen)")
                profToggleOff.clicked()
                tryVerify(() => bodyPanelOff.profileEditorOpen === true && profOverlayOff.visible === true && profSlideWrapOff.height >= profOverlayOff.height - 2, 1500)
                const hFieldOff = findChild(view, "body3dHeightField")
                const errOff = findChild(view, "body3dProfileInputError")
                hFieldOff.text = "10"
                profSaveOff.clicked()
                tryVerify(() => profOverlayOff.visible === true && errOff?.visible === true, 1500)
                check(view.handleEscape() === true && bodyPanelOff.profileEditorOpen === false, "handleEscape() did not close sliding profile drawer")
                tryVerify(() => profOverlayOff.visible === false, 1500)
                svc.updateBodyProfile({ heightCm: 175 })
                wait(20)
                profToggleOff.clicked()
                tryVerify(() => profOverlayOff.visible === true && profSlideWrapOff.height >= profOverlayOff.height - 2 && errOff?.visible === false && hFieldOff.text === "175", 1500)
                view.bodyComposerOpen = false
                wait(20)
                profCancelOff.clicked()
                tryVerify(() => bodyPanelOff.profileEditorOpen === false && profOverlayOff.visible === false && view.bodyComposerOpen === false, 1500)
                view.bodyComposerOpen = true
                view.confirmDeleteCheckinId = bc2.id
                findChild(view, "bodyViewProgressButton").clicked()
                check(view.confirmDeleteCheckinId === "", "Switching Body Tracker tabs did not clear confirmDeleteCheckinId (offscreen)")

                view.previewCheckin = bc2
                const modal = findChild(view, "bodyPhotoPreviewModal")
                check(modal !== null && modal.visible === true, "Photo preview modal did not open")
                check(view.handleEscape() === true && view.previewCheckin === null,
                    "handleEscape() did not dismiss photo preview modal")

                check(svc.deleteBodyCheckin(bc1Id) === true && svc.bodyCheckins.length === 1,
                    "Deleting body check-in failed")

                // 4. Automatic Two-Way Weekly Planner Sync (ExercisesTracker <-> Events)
                tryVerify(() => Events.list.some(ev => String(ev.title).indexOf("[Workout]") === 0), 3000)

                const origDate = svc.selectedDate
                svc.stepDate(1)
                const tomorrowStr = svc.selectedDate
                const tParts = tomorrowStr.split("-")
                const startDt = new Date(Number(tParts[0]), Number(tParts[1]) - 1, Number(tParts[2]), 17, 0, 0)
                const endDt = new Date(Number(tParts[0]), Number(tParts[1]) - 1, Number(tParts[2]), 18, 0, 0)
                Events.addEvent(
                    "[Workout] Legs Hypertrophy",
                    "- Hack Squat — 4 × 10 · 100 kg\n- Seated Leg Curl — 3 × 12 · 45 kg\n#workout",
                    startDt.toISOString(),
                    "reminder",
                    "normal",
                    15,
                    "none",
                    endDt.toISOString(),
                    false
                )
                tryVerify(() => svc.dayPlan.exercises.some(e => e.name === "Hack Squat" && e.weight === 100), 3000)

                // 5. Verify borderless inner cards & Spaced Repetition colBorder parity + Integrations Settings view
                const workoutCard = findChild(view, "exercisesWorkoutCard")
                const bodyCard = findChild(view, "exercisesBodyTrackerCard")
                const openSettingsBtn = findChild(view, "exercisesOpenSettingsButton")
                check(workoutCard !== null && workoutCard.border.width === 0,
                    "exercisesWorkoutCard should have border.width === 0")
                check(bodyCard !== null && bodyCard.border.width === 0,
                    "exercisesBodyTrackerCard should have border.width === 0")
                check(openSettingsBtn !== null && openSettingsBtn.visible === true,
                    "exercisesOpenSettingsButton missing from Exercises Tracker header")
                const origWinW = win.width
                for (const testW of [600, 768, 880, 1382, 1728]) {
                    win.width = testW
                    wait(25)
                    for (const tabBtnName of ["bodyViewBody3dButton", "bodyViewCompareButton", "bodyViewProgressButton", "bodyAttachPhotoButton", "bodySaveCheckinButton", "bodyNoteField"]) {
                        const tb = findChild(view, tabBtnName)
                        check(tb !== null && tb.visible === true, tabBtnName + " missing at width " + testW)
                        const pt = tb.mapToItem(bodyCard, 0, 0)
                        check(pt.x >= -1 && (pt.x + tb.width) <= (bodyCard.width + 2),
                            tabBtnName + " overflowed bodyCard at width " + testW + ": x=" + pt.x + " w=" + tb.width + " cardW=" + bodyCard.width)
                    }
                    const exNameCheck = findChild(view, "exerciseNameField")
                    const exSubCheck = findChild(view, "exerciseSubmitButton")
                    check(exNameCheck !== null && exNameCheck.width >= 150,
                        "exerciseNameField crushed at width " + testW + ": w=" + (exNameCheck?.width ?? 0))
                    const exSubPt = exSubCheck.mapToItem(workoutCard, 0, 0)
                    check(exSubPt.x >= -1 && (exSubPt.x + exSubCheck.width) <= (workoutCard.width + 2),
                        "exerciseSubmitButton overflowed workoutCard at width " + testW)
                }
                // Boundary-size checks for 3D Body header buttons & top-sliding Profile panel
                findChild(view, "bodyViewBody3dButton").clicked()
                tryVerify(() => findChild(view, "body3dStageRect")?.visible === true, 2000)
                view.bodyComposerOpen = false
                for (const testW of [600, 768, 880, 1382, 1728]) {
                    win.width = testW
                    wait(25)
                    const stCard = findChild(view, "body3dStageCard")
                    const stRect = findChild(view, "body3dStageRect")
                    const pBtn = findChild(view, "body3dToggleProfileButton")
                    const oCtrl = findChild(view, "body3dOrbitControls")
                    const pWrap = findChild(view, "body3dProfileSlideWrap")
                    const pOv = findChild(view, "body3dProfileOverlay")
                    check(stCard && stRect && pBtn && oCtrl && pWrap && pOv, "3D controls missing at width " + testW)
                    const pPt = pBtn.mapToItem(stRect, 0, 0)
                    const oPt = oCtrl.mapToItem(stRect, 0, 0)
                    check(pPt.x >= 0 && (pPt.x + pBtn.width + 4) <= oPt.x && (oPt.x + oCtrl.width) <= (stRect.width + 1),
                        "3D top overlays collided/overflowed at width " + testW + ": p=" + pPt.x + "+" + pBtn.width + " o=" + oPt.x + "+" + oCtrl.width + " stageW=" + stRect.width)
                    pBtn.clicked()
                    tryVerify(() => pOv.visible === true && pWrap.slideFactor >= 0.999 && Math.abs(pWrap.height - pOv.height) <= 1, 1500)
                    wait(20)
                    const ovPt = pOv.mapToItem(stCard, 0, 0)
                    const stInCard = stRect.mapToItem(stCard, 0, 0)
                    check(pOv.visible === true && ovPt.x >= 0 && (ovPt.x + pOv.width) <= (stCard.width + 1) && (ovPt.y + pOv.height) <= (stInCard.y + 2),
                        "body3dProfileOverlay overflowed or overlapped stage at width " + testW
                        + " (ov=" + ovPt.x + "," + ovPt.y + " " + pOv.width + "x" + pOv.height
                        + " wrapH=" + pWrap.height + " sf=" + pWrap.slideFactor
                        + " stageY=" + stInCard.y + " cardW=" + stCard.width + ")")
                    pBtn.clicked()
                    tryVerify(() => pOv.visible === false && pWrap.visible === false, 1500)
                }
                const shotDirFull = String(Quickshell.env("ET_RUNTIME_SCREENSHOT_DIR") || "").trim()
                if (shotDirFull.length > 0 && Quickshell.env("ET_PHASE") === "initial") {
                    const curManFull = findChild(view, "body3dMannequinCanvas")
                    tryVerify(() => !curManFull._hasTurntableData || curManFull._frameReady, 2000)
                    for (const sw of [900, 1280, 1920]) {
                        win.width = sw
                        wait(120)
                        let s1 = false
                        bodyCard.grabToImage(res => {
                            res.saveToFile(shotDirFull + "/bt_w" + sw + "_body3d.png")
                            s1 = true
                        })
                        tryVerify(() => s1, 2000)
                    }
                    win.width = 1280
                    wait(80)
                    const pBtnShot = findChild(view, "body3dToggleProfileButton")
                    const pWrapShot = findChild(view, "body3dProfileSlideWrap")
                    const pOvShot = findChild(view, "body3dProfileOverlay")
                    pBtnShot.clicked()
                    tryVerify(() => pOvShot.visible === true && pWrapShot.height >= pOvShot.height - 2, 1500)
                    wait(60)
                    let s2 = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_profile.png")
                        s2 = true
                    })
                    tryVerify(() => s2, 2000)
                    pBtnShot.clicked()
                    tryVerify(() => pOvShot.visible === false && pWrapShot.visible === false, 1500)
                    view.bodyComposerOpen = true
                    view.showMeasurementsDrawer = true
                    wait(120)
                    let s2c = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_composer_inputs.png")
                        s2c = true
                    })
                    tryVerify(() => s2c, 2000)
                    view.bodyComposerOpen = false
                    view.showMeasurementsDrawer = false
                    wait(40)
                    findChild(view, "bodyViewProgressButton").clicked()
                    tryVerify(() => findChild(view, "bodyProgressPanel")?.visible === true, 2000)
                    wait(120)
                    let s3 = false
                    bodyCard.grabToImage(res => {
                        res.saveToFile(shotDirFull + "/bt_w1280_progress.png")
                        s3 = true
                    })
                    tryVerify(() => s3, 2000)
                    const progFlick = findChild(view, "bodyProgressPanel")
                    if (progFlick && progFlick.contentHeight > progFlick.height) {
                        progFlick.contentY = Math.max(0, progFlick.contentHeight - progFlick.height)
                        wait(80)
                        let s4 = false
                        bodyCard.grabToImage(res => {
                            res.saveToFile(shotDirFull + "/bt_w1280_progress_timeline.png")
                            s4 = true
                        })
                        tryVerify(() => s4, 2000)
                    }
                }
                win.width = origWinW
                wait(20)
                check(Math.abs(view.colBorder.a - 0.07) < 0.015,
                    "Exercises Tracker colBorder alpha does not match Spaced Repetition (0.07): " + view.colBorder.a)

                const settingsSrc = AlisIntergration.settingsSource("exercisesTracker")
                check(settingsSrc.endsWith("/modules/settings/DashboardExercisesTrackerSettings.qml"),
                    "exercisesTracker settingsSource not registered: " + settingsSrc)
                const settingsComp = Qt.createComponent(settingsSrc)
                check(settingsComp.status === Component.Ready,
                    "DashboardExercisesTrackerSettings.qml failed to compile: " + settingsComp.errorString())
                const settingsView = settingsComp.createObject(win, { width: 720 })
                check(settingsView !== null && settingsView.implicitHeight > 100,
                    "DashboardExercisesTrackerSettings failed to instantiate")
                check(findChild(settingsView, "exercisesSettingsReminderSelector") !== null,
                    "exercisesSettingsReminderSelector missing in Settings")
                check(findChild(settingsView, "exercisesSettingsPhotoStorageModeSelector") !== null,
                    "exercisesSettingsPhotoStorageModeSelector missing in Settings")
                check(findChild(settingsView, "exercisesSettingsPhotosStorageStatus") !== null,
                    "exercisesSettingsPhotosStorageStatus missing in Settings")
                svc.updatePreferences({
                    defaultSets: 4,
                    defaultGalleryMode: "compare",
                    showBodyMetrics: false,
                    bodyPhotosStorageMode: "custom",
                    bodyPhotosCustomDir: "90_System/CustomBody"
                })
                wait(80)
                check(svc.preferences.defaultSets === 4 && svc.preferences.defaultGalleryMode === "compare",
                    "ExercisesTracker.updatePreferences did not update preferences")
                const customField = findChild(settingsView, "exercisesSettingsCustomPhotoDirField")
                const browsePhotoBtn = findChild(settingsView, "exercisesSettingsBrowsePhotoDirButton")
                check(customField !== null && customField.visible === true && browsePhotoBtn !== null && browsePhotoBtn.visible === true,
                    "Custom photo directory controls should become visible in custom storage mode")
                svc.applySplitPreset("upper_lower")
                check(svc.weeklyTemplates["1"] === "push" && svc.weeklyTemplates["2"] === "legs" && svc.weeklyTemplates["4"] === "pull",
                    "ExercisesTracker.applySplitPreset failed")
                svc.updatePreferences({
                    defaultSets: 3,
                    defaultGalleryMode: "body3d",
                    showBodyMetrics: true,
                    bodyPhotosStorageMode: "auto",
                    bodyPhotosCustomDir: ""
                })
                settingsView.destroy()

                // Verify future-workout vs completed/past-workout notification state preservation
                let spams = 0
                const onEvt = () => { spams++ }
                const onRem = () => { spams++ }
                Events.eventTriggered.connect(onEvt)
                Events.reminderTriggered.connect(onRem)
                const savedSelected = svc.selectedDate
                const pastDate = "2020-05-01"
                svc.selectDate(pastDate)
                svc.addExercise({ name: "Past Squat", category: "legs", sets: 3, reps: "8", weight: 60 })
                let pastEv = null
                tryVerify(() => {
                    pastEv = Events.list.find(e => String(e.description || "").includes("#workout · " + pastDate))
                    return Boolean(pastEv && pastEv.notified === true && pastEv.reminderNotified === true)
                }, 3000)
                Events.checkDueEvents()
                check(spams === 0, "Past synced workout emitted unexpected notification(s): " + spams)

                const futureDate = "2099-05-01"
                svc.selectDate(futureDate)
                svc.addExercise({ name: "Future Press", category: "chest", sets: 3, reps: "8", weight: 50 })
                let futEv = null
                tryVerify(() => {
                    futEv = Events.list.find(e => String(e.description || "").includes("#workout · " + futureDate))
                    return Boolean(futEv && futEv.notified === false && futEv.reminderMinutes === 15)
                }, 3000)
                // Simulating an already-fired reminder/notification before editing exercise notes/sets must preserve flags
                Events.updateEvent(futEv.id, { notified: true, reminderNotified: true })
                const futExId = svc.dayPlan.exercises[0].id
                svc.updateExercise(futExId, { reps: "12" })
                wait(200)
                futEv = Events.list.find(e => Number(e.id) === Number(futEv.id))
                check(futEv.notified === true && futEv.reminderNotified === true,
                    "Updating future workout description reset notified/reminderNotified flags")
                Events.checkDueEvents()
                check(spams === 0, "Unchanged start time re-triggered notification after workout edit")
                Events.eventTriggered.disconnect(onEvt)
                Events.reminderTriggered.disconnect(onRem)
                svc.selectDate(savedSelected)

                // 6. Explicit toggle off & back on via AlisIntergration
                AlisIntergration.setExercisesTrackerEnabled(false)
                check(AlisIntergration.exercisesTrackerEnabled === false, "Disabling Exercises Tracker failed")
                AlisIntergration.setExercisesTrackerEnabled(true)
                tryVerify(() => AlisIntergration.exercisesTrackerEnabled === true && AlisIntergration.exercisesTracker !== null, 3000)

                const svcAfterToggle = AlisIntergration.exercisesTracker
                tryCompare(svcAfterToggle, "ready", true, 3000)
                svcAfterToggle.selectDate(origDate)
                svcAfterToggle.flushSave()
                wait(250)
                console.info("ET_RUNTIME_INITIAL_PASS", checks)
            } catch (err) {
                console.error("ET_RUNTIME_FAIL", err.message, err.stack)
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
    with tempfile.TemporaryDirectory(prefix="alis-et-runtime-") as tmp:
        private = Path(tmp)
        shell = private / "shell"
        shell.mkdir()
        for entry in (
            "services",
            "modules",
            "GlobalStates.qml",
            "qmldir",
            "scripts",
            "defaults",
            "translations",
            "assets",
        ):
            (shell / entry).symlink_to(HOST / entry)

        package = private / "data/alis-intergration/releases/fixture"
        package.parent.mkdir(parents=True)
        installer.assemble(ROOT, package, "e" * 40)
        (private / "data/alis-intergration/current").symlink_to("releases/fixture")

        config_dir = private / "config/alis"
        config_dir.mkdir(parents=True)
        options = json.loads((HOST / "defaults/config.json").read_text(encoding="utf-8"))
        vault = private / "vault"
        vault.mkdir()
        (vault / "Blocked").write_text("fixture sentinel", encoding="utf-8")
        ex_note = vault / "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Barbell Bench Press.md"
        ex_note.parent.mkdir(parents=True, exist_ok=True)
        ex_note.write_text(
            "---\n"
            "type: exercise\n"
            "muscles:\n"
            "  - chest\n"
            "  - triceps\n"
            "secondaryMuscles:\n"
            "  - shoulders\n"
            "equipment: Barbell\n"
            "force: push\n"
            "level: intermediate\n"
            "mechanic: compound\n"
            "category: strength\n"
            'previewImage: "[[90_System/95_Attachments/bench.png]]"\n'
            "---\n\n"
            "## How to Perform\n"
            "1. Unrack the barbell with scapulae retracted.\n"
            "2. Lower to mid-chest under control and press up.\n\n"
            "## Tips\n"
            "- Keep feet planted and wrists stacked.\n",
            encoding="utf-8",
        )
        bench_img = vault / "90_System/95_Attachments/bench.png"
        bench_img.parent.mkdir(parents=True, exist_ok=True)
        bench_img.write_bytes(make_png(64, 64, (210, 90, 60)))
        options["todo"]["nexus"]["vaultPath"] = str(vault)
        options["notes"]["zettelkasten"]["folder"] = "Logs"
        options["integrations"]["alisIntergration"] = {
            "tlp": False,
            "thinkfan": False,
            "nexus": True,
            "spaced_repetition": False,
            "exercises_tracker": True,
        }
        options["battery"]["chargeLimit"]["enable"] = False
        options["powerProfiles"]["fanControl"]["enabled"] = False
        (config_dir / "config.json").write_text(json.dumps(options), encoding="utf-8")

        et_state_dir = private / "state/quickshell/user/exercises-tracker"
        et_state_dir.mkdir(parents=True)
        (et_state_dir / "state.json").write_text(
            json.dumps({
                "schemaVersion": 1,
                "legacyFixtureMarker": "keep-intact",
                "preferences": {"defaultGalleryMode": "timeline"},
                "days": {},
                "bodyCheckins": [],
            }),
            encoding="utf-8",
        )

        photo1 = private / "photo_baseline.png"
        photo2 = private / "photo_latest.png"
        photo1.write_bytes(make_png(48, 48, (50, 120, 200)))
        photo2.write_bytes(make_png(48, 48, (80, 200, 140)))

        runtime_dir = private / "runtime"
        runtime_dir.mkdir(mode=0o700)
        clean_env = {
            k: v
            for k, v in os.environ.items()
            if k
            not in (
                "WAYLAND_DISPLAY",
                "DISPLAY",
                "QT_QPA_PLATFORM",
                "QT_QUICK_BACKEND",
                "QSG_RHI_BACKEND",
                "NIRI_SOCKET",
                "HYPRLAND_INSTANCE_SIGNATURE",
            )
        }
        clean_env.update(
            {
                "XDG_RUNTIME_DIR": str(runtime_dir),
                "XDG_CONFIG_HOME": str(private / "config"),
                "XDG_CACHE_HOME": str(private / "cache"),
                "XDG_DATA_HOME": str(private / "data"),
                "XDG_STATE_HOME": str(private / "state"),
            }
        )

        sock = "wayland-alis-headless-et"
        kwin_bin = shutil.which("kwin_wayland")
        kwin_proc: subprocess.Popen | None = None
        use_virtual_wayland = False
        if kwin_bin:
            kwin_proc = subprocess.Popen(
                [
                    kwin_bin,
                    "--no-lockscreen",
                    "--no-global-shortcuts",
                    "--virtual",
                    "--socket",
                    sock,
                    "--width",
                    "1440",
                    "--height",
                    "960",
                ],
                env=clean_env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            for _ in range(40):
                if kwin_proc.poll() is not None:
                    break
                if (runtime_dir / sock).exists():
                    use_virtual_wayland = True
                    break
                time.sleep(0.05)

        try:
            if use_virtual_wayland:
                (shell / "shell.qml").write_text(FULL_DASHBOARD_SHELL_QML, encoding="utf-8")
                base_env = dict(
                    clean_env,
                    WAYLAND_DISPLAY=sock,
                    QT_QPA_PLATFORM="wayland",
                    QT_QUICK_BACKEND="software",
                    QSG_RHI_BACKEND="software",
                    ET_PHOTO_1=str(photo1),
                    ET_PHOTO_2=str(photo2),
                    ET_PHASE="initial",
                    ET_RUNTIME_SCREENSHOT_DIR=os.environ.get("ET_RUNTIME_SCREENSHOT_DIR", ""),
                )
            else:
                options["integrations"]["alisIntergration"]["nexus"] = False
                options["integrations"]["alisIntergration"]["spaced_repetition"] = True
                (config_dir / "config.json").write_text(json.dumps(options), encoding="utf-8")
                (shell / "shell.qml").write_text(OFFSCREEN_DIRECT_SHELL_QML, encoding="utf-8")
                base_env = dict(
                    clean_env,
                    QT_QPA_PLATFORM="offscreen",
                    QT_QUICK_BACKEND="software",
                    ET_PHOTO_1=str(photo1),
                    ET_PHOTO_2=str(photo2),
                    ET_PHASE="initial",
                    ET_RUNTIME_SCREENSHOT_DIR=os.environ.get("ET_RUNTIME_SCREENSHOT_DIR", ""),
                )

            bad_tokens = (
                "ET_RUNTIME_FAIL",
                "TypeError:",
                "ReferenceError:",
                "Binding loop",
                "Unable to assign",
                "Cannot assign to non-existent property",
                "invalid context",
                "Failed to load configuration",
            )

            res1 = run_qs(shell, base_env, timeout=35)
            if (
                res1.returncode != 0
                or "ET_RUNTIME_INITIAL_PASS" not in res1.stdout
                or any(tok in res1.stdout for tok in bad_tokens)
            ):
                print(res1.stdout)
                raise SystemExit(1)

            if use_virtual_wayland:
                notes = list(vault.rglob("*.md"))
                workouts = [note for note in notes if "Workout" in note.name]
                journals = [note for note in notes if "01_Journal" in str(note)]
                assert len(notes) == 4 and len(workouts) == 1 and len(journals) == 1, notes
                assert "Weighted Dips" in workouts[0].read_text(encoding="utf-8")
                jtxt = journals[0].read_text(encoding="utf-8")
                assert "71.4" in jtxt, f"Expected weight 71.4 in journal note, got:\n{jtxt}"
                assert (vault / "Blocked").read_text(encoding="utf-8") == "fixture sentinel"

            vault_photos = list((vault / "90_System/95_Attachments/Body_Tracker").glob("*.png"))
            assert len(vault_photos) == 1, f"Expected 1 retained photo in Nexus vault Body_Tracker dir, got {vault_photos}"

            restart_env = dict(base_env, ET_PHASE="restart")
            res2 = run_qs(shell, restart_env, timeout=30)
            if (
                res2.returncode != 0
                or "ET_RUNTIME_RESTART_PASS" not in res2.stdout
                or any(tok in res2.stdout for tok in bad_tokens)
            ):
                print(res2.stdout)
                raise SystemExit(1)
        finally:
            if kwin_proc is not None and kwin_proc.poll() is None:
                os.killpg(kwin_proc.pid, 15)
                try:
                    kwin_proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(kwin_proc.pid, 9)

    mode_label = "virtual-wayland" if use_virtual_wayland else "pure-offscreen"
    print(
        f"EXERCISES_TRACKER_RUNTIME_PASS ({mode_label}) Dashboard tab mount, CRUD, rest timer lifecycle, "
        "Body Tracker photo import/gallery/Escape/delete, 2-way Weekly Planner sync & restart persistence"
    )


if __name__ == "__main__":
    main()
