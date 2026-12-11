#!/usr/bin/env python3
"""Deep verification of Body Tracker outer-only callout lines and Exercises Tracker Shift/Ctrl multi-select."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import subprocess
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


def verify_body_callout_lines() -> None:
    """Prove zero cross-body circumference lines across all yaw angles (0, 45, 90, 180, 270) for male & female."""
    ex_js = ROOT / "plugins/exercises_tracker/modules/dashboard/components/BodyMannequin3DEngine.js"
    nx_js = ROOT / "plugins/nexus/modules/nexus/components/BodyMannequin3DEngine.js"
    assert ex_js.read_bytes() == nx_js.read_bytes(), "BodyMannequin3DEngine.js out of sync between exercises_tracker and nexus"
    ex_qml = ROOT / "plugins/exercises_tracker/modules/dashboard/components/BodyMannequin3DCanvas.qml"
    nx_qml = ROOT / "plugins/nexus/modules/nexus/components/BodyMannequin3DCanvas.qml"
    assert ex_qml.read_bytes() == nx_qml.read_bytes(), "BodyMannequin3DCanvas.qml out of sync between exercises_tracker and nexus"
    qml_src = ex_qml.read_text(encoding="utf-8")
    assert 'objectName: "body3dLeaderCanvas"' in qml_src and "z: -1.5" in qml_src, "Behind-mannequin leader Canvas (z: -1.5) missing"
    assert 'calloutLayer: "leaders"' in qml_src and 'calloutLayer: "chips"' in qml_src, "Split leaders/chips calloutLayer missing in BodyMannequin3DCanvas.qml"
    src = ex_js.read_text(encoding="utf-8")
    assert "_strokeRingSide" not in src, "Retired cross-body _strokeRingSide must be removed"

    node_script = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const jsPath = process.argv[1];
const dataDir = process.argv[2];
let code = fs.readFileSync(jsPath, "utf8");
code = code.replace(/^\s*\.pragma\s+library\s*$/m, "");
const sandbox = { Math, Number, String, Array, Object, Boolean, isNaN, isFinite, JSON };
vm.createContext(sandbox);
vm.runInContext(code, sandbox);

function makeRecordingCtx() {
    const strokes = [];
    const events = [];
    let curPath = [];
    let isRect = false;
    return {
        strokes,
        events,
        save() {}, restore() {}, clearRect() {},
        beginPath() { curPath = []; isRect = false; },
        closePath() {},
        moveTo(x, y) { curPath.push({ op: "M", x, y }); },
        lineTo(x, y) { curPath.push({ op: "L", x, y }); },
        quadraticCurveTo(cx, cy, x, y) { isRect = true; curPath.push({ op: "Q", x, y }); },
        bezierCurveTo() { isRect = true; },
        arc() { isRect = true; },
        ellipse() { isRect = true; },
        setLineDash() {},
        fill() {
            if (curPath.length >= 4 && this.fillStyle && this.fillStyle._kind === "linear")
                events.push({ kind: "bodyFill", pts: curPath.length });
        },
        clip() {},
        fillText(t) { events.push({ kind: "chipText", text: t }); },
        createLinearGradient() { return { _kind: "linear", addColorStop() {} }; },
        createRadialGradient() { return { _kind: "radial", addColorStop() {} }; },
        stroke() {
            if (!isRect && curPath.length >= 2) {
                strokes.push(curPath.slice());
                events.push({ kind: "leaderStroke", pts: curPath.length });
            }
        },
        strokeStyle: "", fillStyle: "", lineWidth: 1, lineCap: "butt", lineJoin: "miter",
        font: "", textAlign: "left", textBaseline: "alphabetic", globalAlpha: 1
    };
}

function computeImageRect(width, height) {
    const chipW = Math.round(Math.max(78, Math.min(112, width * 0.22)));
    const padX = chipW + 10;
    const availW = Math.max(24, width - padX * 2);
    const availH = Math.max(48, height - 8);
    const aspect = 360.0 / 720.0;
    let fitW = Math.min(availW, availH * aspect);
    let fitH = fitW / aspect;
    if (fitH > availH) {
        fitH = availH;
        fitW = fitH * aspect;
    }
    return { x: (width - fitW) * 0.5, y: (height - fitH) * 0.5, w: fitW, h: fitH };
}

for (const gender of ["male", "female"]) {
    const data = JSON.parse(fs.readFileSync(dataDir + "/" + gender + ".json", "utf8"));
    for (const [w, h] of [[320, 400], [420, 460], [560, 520]]) {
        const imageRect = computeImageRect(w, h);
        for (const yaw of [0, 45, 70, 90, 180, 270]) {
            const ctx = makeRecordingCtx();
            const res = sandbox.paintTurntableOverlay(ctx, w, h, {
                data,
                imageRect,
                yawDeg: yaw,
                gender,
                mode: "body",
                showMeasurements: true,
                measurements: {
                    neckCm: 38, shouldersCm: 118, chestCm: 102, armCm: 36,
                    waistCm: 80, hipCm: 96, thighCm: 58, calfCm: 38
                },
                selectedZone: "waistCm",
                colPrimary: "#7aa2f7",
                colAccent: "#9ece6a",
                colOutline: "#9aa5ce",
                colText: "#c0caf5",
                colCardBg: "#1f2335"
            });

            const expectedZones = 8; // hipCm > 0 so all 8 shown
            assert.strictEqual(res.ringZones.length, expectedZones,
                `${gender} ${w}x${h} yaw=${yaw}: expected ${expectedZones} chip hitZones, got ${res.ringZones.length}`);

            // In turntable mode with mode="body" and no muscles highlighted, the ONLY non-rect strokes
            // must be the 8 outer leader lines (each strictly 3 points: edgePt -> elbow -> chipEdge)
            // — ZERO cross-body circumference ring strokes!
            assert.strictEqual(ctx.strokes.length, expectedZones,
                `${gender} ${w}x${h} yaw=${yaw}: expected exactly ${expectedZones} leader strokes (no cross-body rings), got ${ctx.strokes.length}`);

            for (let i = 0; i < ctx.strokes.length; i++) {
                const path = ctx.strokes[i];
                const zone = res.ringZones[i];
                assert.strictEqual(path.length, 3,
                    `${gender} ${w}x${h} yaw=${yaw} zone=${zone.zone}: leader line must have 3 points (edge->elbow->chip), got ${path.length}`);
                const pEdge = path[0];
                const pElbow = path[1];
                const pChip = path[2];
                const chipOnRight = zone.x > (w * 0.5);
                if (chipOnRight) {
                    assert(pElbow.x >= pEdge.x - 1 && pChip.x >= pElbow.x - 1,
                        `${gender} ${w}x${h} yaw=${yaw} ${zone.zone} (right): leader went inward into body! edge=${pEdge.x} elbow=${pElbow.x} chip=${pChip.x}`);
                } else {
                    assert(pElbow.x <= pEdge.x + 1 && pChip.x <= pElbow.x + 1,
                        `${gender} ${w}x${h} yaw=${yaw} ${zone.zone} (left): leader went inward into body! edge=${pEdge.x} elbow=${pElbow.x} chip=${pChip.x}`);
                }
                if (yaw === 270 && zone.zone === "armCm") {
                    assert(chipOnRight,
                        `${gender} ${w}x${h} yaw=270 armCm must route to right outer silhouette instead of crossing torso!`);
                }
            }

            // Verify split layer mode used by BodyMannequin3DCanvas.qml (leaders behind mannequin, chips in front)
            if (w === 420 && (yaw === 0 || yaw === 90 || yaw === 270)) {
                const lCtx = makeRecordingCtx();
                sandbox.paintTurntableOverlay(lCtx, w, h, {
                    data, imageRect, yawDeg: yaw, gender, mode: "body", showMeasurements: true,
                    calloutLayer: "leaders",
                    measurements: { neckCm: 38, shouldersCm: 118, chestCm: 102, armCm: 36, waistCm: 80, hipCm: 96, thighCm: 58, calfCm: 38 },
                    selectedZone: "waistCm"
                });
                assert.strictEqual(lCtx.strokes.length, expectedZones, `${gender} yaw=${yaw} leaders pass must paint all ${expectedZones} leaders`);
                assert.strictEqual(lCtx.events.filter(e => e.kind === "chipText").length, 0, `${gender} yaw=${yaw} leaders pass must not paint chip text`);

                const cCtx = makeRecordingCtx();
                const cRes = sandbox.paintTurntableOverlay(cCtx, w, h, {
                    data, imageRect, yawDeg: yaw, gender, mode: "body", showMeasurements: true,
                    calloutLayer: "chips",
                    measurements: { neckCm: 38, shouldersCm: 118, chestCm: 102, armCm: 36, waistCm: 80, hipCm: 96, thighCm: 58, calfCm: 38 },
                    selectedZone: "waistCm"
                });
                assert.strictEqual(cCtx.strokes.length, 0, `${gender} yaw=${yaw} chips pass must draw 0 foreground leader lines over mannequin`);
                assert.strictEqual(cRes.ringZones.length, expectedZones, `${gender} yaw=${yaw} chips pass must return all ${expectedZones} hitZones`);
                assert(cCtx.events.filter(e => e.kind === "chipText").length >= expectedZones, `${gender} yaw=${yaw} chips pass missing chip labels`);
            }
        }
    }
    // Also verify procedural fallback paintMannequin has zero cross-body rings, draws all leaders BEFORE body fills, and keeps all 8 hitZones
    const pCtx = makeRecordingCtx();
    const pRes = sandbox.paintMannequin(pCtx, 420, 460, {
        yawDeg: 70, gender, mode: "body", showMeasurements: true,
        measurements: { neckCm: 38, shouldersCm: 118, chestCm: 102, armCm: 36, waistCm: 80, hipCm: 96, thighCm: 58, calfCm: 38 },
        selectedZone: "waistCm"
    });
    assert.strictEqual(pRes.ringZones.length, 8, `${gender} paintMannequin expected 8 chip hitZones`);
    const multiPtStrokes = pCtx.strokes.filter(p => p.length > 3);
    assert.strictEqual(multiPtStrokes.length, 0, `${gender} paintMannequin drew ${multiPtStrokes.length} cross-body ring paths!`);
    const lastLeaderIdx = pCtx.events.map(e => e.kind).lastIndexOf("leaderStroke");
    const firstBodyFillIdx = pCtx.events.findIndex(e => e.kind === "bodyFill");
    const firstChipTextIdx = pCtx.events.findIndex(e => e.kind === "chipText");
    assert(lastLeaderIdx >= 0 && firstBodyFillIdx > lastLeaderIdx && firstChipTextIdx > firstBodyFillIdx,
        `${gender} paintMannequin must draw leaders (${lastLeaderIdx}) BEFORE body fills (${firstBodyFillIdx}) and chips (${firstChipTextIdx}) AFTER`);
}
console.log("BODY_CALLOUT_LINES_GEOMETRY_PASS");
"""
    res = subprocess.run(
        [
            "node",
            "-e",
            node_script,
            str(ex_js),
            str(ROOT / "plugins/exercises_tracker/modules/dashboard/components/body3d"),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0 or "BODY_CALLOUT_LINES_GEOMETRY_PASS" not in res.stdout:
        print(res.stdout)
        print(res.stderr, file=sys.stderr)
        raise SystemExit(1)
    print("BODY_CALLOUT_LINES_GEOMETRY_PASS")


MULTISEL_HARNESS_QML = r"""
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
        width: 1080
        height: 760

        Loader {
            id: viewLoader
            anchors.fill: parent
            active: false
            source: AlisIntergration.exercisesTrackerDashboardSource()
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

        function findChild(obj, name) {
            if (!obj)
                return null
            if (obj.objectName === name)
                return obj
            if (obj.contentItem && obj.contentItem !== obj) {
                const fc = findChild(obj.contentItem, name)
                if (fc)
                    return fc
            }
            const ch = obj.children || []
            for (let i = 0; i < ch.length; i++) {
                const f = findChild(ch[i], name)
                if (f)
                    return f
            }
            return null
        }

        function run() {
            try {
                tryCompare(Config, "ready", true, 5000)
                tryVerify(() => AlisIntergration.available && AlisIntergration.exercisesTrackerEnabled, 5000)
                AlisIntergration.demandExercisesTracker()
                tryVerify(() => AlisIntergration.exercisesTracker !== null && AlisIntergration.exercisesTracker.ready, 5000)

                viewLoader.active = true
                tryVerify(() => viewLoader.status === Loader.Ready && viewLoader.item !== null, 5000)
                const view = viewLoader.item
                const svc = AlisIntergration.exercisesTracker
                view.presentationActive = true
                wait(80)

                // 1. Search picker REAL pointer Ctrl & Shift multi-select + atomic batch add + single-step undo
                const searchToggleBtn = findChild(view, "exerciseSearchToggleButton")
                check(searchToggleBtn !== null, "exerciseSearchToggleButton missing")
                tryVerify(() => searchToggleBtn.width > 0 && searchToggleBtn.height > 0, 2000)
                mouseClick(searchToggleBtn)
                tryVerify(() => view.exerciseSearchOpen && view.exerciseSearchResults.length >= 4, 3000)
                tryVerify(() => {
                    const r = findChild(view, "exerciseSearchResult_3")
                    return r !== null && r.width > 0 && r.height > 0
                }, 2000)
                wait(40)

                const r0 = view.exerciseSearchResults[0]
                const r2 = view.exerciseSearchResults[2]
                const r3 = view.exerciseSearchResults[3]
                const row0 = findChild(view, "exerciseSearchResult_0")
                const row2 = findChild(view, "exerciseSearchResult_2")
                const row3 = findChild(view, "exerciseSearchResult_3")
                check(row0 && row2 && row3, "Search result RippleButton delegates missing")

                // Real Qt pointer Ctrl+Click on RippleButton toggles individual items without closing dropdown
                mouseClick(row0, row0.width * 0.5, row0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                wait(150) // Ensure searchCloseTimer (120ms) does NOT close dropdown after Ctrl+Click
                check(view.exerciseSearchOpen === true && view.selectedSearchItems.length === 1,
                    "Real Ctrl+Click on search item 0 failed: open=" + view.exerciseSearchOpen + " sel=" + view.selectedSearchItems.length)
                mouseClick(row2, row2.width * 0.5, row2.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedSearchItems.length === 2, "Real Ctrl+Click on search item 2 did not add to selection")
                mouseClick(row0, row0.width * 0.5, row0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedSearchItems.length === 1 && view.isSearchItemSelected(r2) && !view.isSearchItemSelected(r0),
                    "Second real Ctrl+Click did not toggle item 0 off")

                // Real Qt pointer Shift+Click selects contiguous range from anchor (2 -> 0 gives [0,1,2])
                mouseClick(row0, row0.width * 0.5, row0.height * 0.5, Qt.LeftButton, Qt.ShiftModifier)
                check(view.selectedSearchItems.length === 3,
                    "Real Shift+Click range [2..0] expected 3 selected, got " + view.selectedSearchItems.length)

                // Real Qt pointer Shift+Ctrl+Click extends/unions range (anchor 2 -> 3 adds item 3 -> 4 total)
                mouseClick(row3, row3.width * 0.5, row3.height * 0.5, Qt.LeftButton, Qt.ShiftModifier | Qt.ControlModifier)
                check(view.selectedSearchItems.length === 4,
                    "Real Shift+Ctrl+Click union expected 4 selected, got " + view.selectedSearchItems.length)

                const searchMultiBar = findChild(view, "exerciseSearchMultiBar")
                const addSelBtn = findChild(view, "exerciseSearchAddSelectedButton")
                check(searchMultiBar?.visible === true && addSelBtn !== null, "exerciseSearchMultiBar not visible")

                const countBefore = svc.dayPlan.exercises.length
                mouseClick(addSelBtn)
                check(svc.dayPlan.exercises.length === countBefore + 4,
                    "Batch add expected +4 exercises, got " + (svc.dayPlan.exercises.length - countBefore))
                check(view.selectedSearchItems.length === 0 && !view.exerciseSearchOpen,
                    "Search selection/dropdown not cleared after batch add")

                // Single-step undo removes entire batch at once
                check(svc.undoLastAction() === true, "undoLastAction failed after batch add")
                check(svc.dayPlan.exercises.length === countBefore,
                    "Single-step undo did not revert entire batch add: " + svc.dayPlan.exercises.length)

                // Closing search dropdown via toggle button MUST clear selectedSearchItems so stale selections never hijack submit
                mouseClick(searchToggleBtn)
                tryVerify(() => view.exerciseSearchOpen && findChild(view, "exerciseSearchResult_1") !== null, 2000)
                const tmpRow = findChild(view, "exerciseSearchResult_1")
                mouseClick(tmpRow, tmpRow.width * 0.5, tmpRow.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedSearchItems.length === 1, "Expected 1 selected search item before close")
                mouseClick(searchToggleBtn)
                check(view.exerciseSearchOpen === false && view.selectedSearchItems.length === 0,
                    "Closing search dropdown left stale selectedSearchItems: " + view.selectedSearchItems.length)

                // Re-add 4 exercises for checklist multi-select testing
                mouseClick(searchToggleBtn)
                tryVerify(() => view.exerciseSearchOpen && findChild(view, "exerciseSearchResult_3") !== null, 2000)
                const rr0 = findChild(view, "exerciseSearchResult_0")
                const rr3 = findChild(view, "exerciseSearchResult_3")
                mouseClick(rr0, rr0.width * 0.5, rr0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                mouseClick(rr3, rr3.width * 0.5, rr3.height * 0.5, Qt.LeftButton, Qt.ShiftModifier)
                view.submitExerciseDraft()
                check(svc.dayPlan.exercises.length === countBefore + 4, "submitExerciseDraft batch add failed")

                // 2. Daily Workout Checklist REAL pointer Ctrl & Shift multi-select + bulk Done/Undone/Delete/Undo/Escape
                const list = view.filteredDayExercises
                check(list.length >= 4, "Expected >= 4 checklist exercises")
                const ex0 = list[0], ex1 = list[1], ex2 = list[2], ex3 = list[3]
                tryVerify(() => findChild(view, "exerciseInspectArea_" + ex3.id) !== null, 2000)
                const area0 = findChild(view, "exerciseInspectArea_" + ex0.id)
                const area1 = findChild(view, "exerciseInspectArea_" + ex1.id)
                const area2 = findChild(view, "exerciseInspectArea_" + ex2.id)
                const area3 = findChild(view, "exerciseInspectArea_" + ex3.id)
                const item0 = findChild(view, "exerciseItem_" + ex0.id)
                const item2 = findChild(view, "exerciseItem_" + ex2.id)
                check(area0 && area1 && area2 && area3 && item0 && item2, "Checklist delegate areas missing")

                // Real plain click inspects without multi-select
                mouseClick(area0, area0.width * 0.5, area0.height * 0.5, Qt.LeftButton, Qt.NoModifier)
                check(view.selectedExerciseIds.length === 0 && view.inspectedExerciseId === ex0.id,
                    "Plain click should inspect single exercise")

                // Real Ctrl+Click on item 2 while item 0 is inspected seeds BOTH [0, 2] cleanly (no phantom highlight)
                mouseClick(area2, area2.width * 0.5, area2.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedExerciseIds.length === 2
                    && view.selectedExerciseIds.includes(ex0.id)
                    && view.selectedExerciseIds.includes(ex2.id),
                    "Ctrl+Click from inspected item 0 onto item 2 should select [0, 2], got " + JSON.stringify(view.selectedExerciseIds))
                // Toggling item 0 off leaves only [2], and item0 must NOT show selected style!
                mouseClick(area0, area0.width * 0.5, area0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedExerciseIds.length === 1 && view.selectedExerciseIds[0] === ex2.id,
                    "Ctrl+Click toggle off item 0 failed")
                check(item0.showSelectedStyle === false && item2.showSelectedStyle === true,
                    "Unselected inspected row falsely kept selection highlight during multi-select!")

                // Reset via plain click on 0, then real Shift+Click on 2 -> selects [0, 1, 2]
                mouseClick(area0, area0.width * 0.5, area0.height * 0.5, Qt.LeftButton, Qt.NoModifier)
                mouseClick(area2, area2.width * 0.5, area2.height * 0.5, Qt.LeftButton, Qt.ShiftModifier)
                check(view.selectedExerciseIds.length === 3
                    && view.selectedExerciseIds.includes(ex0.id)
                    && view.selectedExerciseIds.includes(ex1.id)
                    && view.selectedExerciseIds.includes(ex2.id),
                    "Real Checklist Shift+Click range [0..2] failed: " + JSON.stringify(view.selectedExerciseIds))

                // Real Ctrl+Click toggles item 1 off -> [0, 2]
                mouseClick(area1, area1.width * 0.5, area1.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedExerciseIds.length === 2 && !view.selectedExerciseIds.includes(ex1.id),
                    "Real Checklist Ctrl+Click toggle off failed")

                // Real Ctrl+Click adds item 3 -> [0, 2, 3]
                mouseClick(area3, area3.width * 0.5, area3.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedExerciseIds.length === 3 && view.selectedExerciseIds.includes(ex3.id),
                    "Real Checklist Ctrl+Click toggle on failed")

                const selBar = findChild(view, "exercisesSelectionBar")
                const doneBtn = findChild(view, "exercisesSelectionToggleDoneButton")
                const delBtn = findChild(view, "exercisesSelectionDeleteButton")
                check(selBar?.visible === true && doneBtn !== null && delBtn !== null, "exercisesSelectionBar missing")

                // Boundary-size zero-clipping check for selection bar across min/default/max widths
                for (const testW of [720, 1080, 1480]) {
                    win.width = testW
                    wait(30)
                    check(selBar.width <= selBar.parent.width + 1 && selBar.height >= 24,
                        "exercisesSelectionBar overflowed at width " + testW)
                }
                win.width = 1080
                wait(20)

                // Bulk mark done
                doneBtn.clicked()
                for (const id of [ex0.id, ex2.id, ex3.id]) {
                    const found = svc.dayPlan.exercises.find(e => e.id === id)
                    check(found && found.completed === true, "Bulk Done missed " + id)
                }
                const untouched = svc.dayPlan.exercises.find(e => e.id === ex1.id)
                check(untouched && untouched.completed === false, "Unselected item was mutated by Bulk Done")
                check(view.allSelectedExercisesDone === true, "allSelectedExercisesDone did not flip to true")

                // Bulk mark undone
                doneBtn.clicked()
                for (const id of [ex0.id, ex2.id, ex3.id]) {
                    const found = svc.dayPlan.exercises.find(e => e.id === id)
                    check(found && found.completed === false, "Bulk Undone missed " + id)
                }

                // Escape clears multi-selection before clearing inspectedExerciseId
                check(view.handleEscape() === true, "Escape did not consume multi-selection")
                check(view.selectedExerciseIds.length === 0, "Escape did not clear selectedExerciseIds")
                check(view.inspectedExerciseId === ex0.id, "Escape cleared inspectedExerciseId prematurely")

                // Switching activeMuscleFilter or selectedDate MUST clear stale exerciseSelectionAnchor
                tryVerify(() => findChild(view, "exerciseInspectArea_" + ex3.id) !== null, 2000)
                const area3Fresh = findChild(view, "exerciseInspectArea_" + ex3.id)
                mouseClick(area3Fresh, area3Fresh.width * 0.5, area3Fresh.height * 0.5, Qt.LeftButton, Qt.NoModifier)
                check(view.exerciseSelectionAnchor === 3 && view.selectedExerciseIds.length === 0, "Anchor expected at 3")
                const origDate = svc.selectedDate
                svc.selectDate("2026-12-01")
                wait(40)
                check(view.exerciseSelectionAnchor === -1 && view.selectedExerciseIds.length === 0,
                    "Switching date did not clear stale exerciseSelectionAnchor: " + view.exerciseSelectionAnchor)
                svc.selectDate(origDate)
                wait(40)

                // Select all + bulk delete + single-step undo
                view.selectAllFilteredExercises()
                check(view.selectedExerciseIds.length === list.length, "selectAllFilteredExercises count mismatch")
                delBtn.clicked()
                check(svc.dayPlan.exercises.length === 0 && view.selectedExerciseIds.length === 0,
                    "Bulk Delete did not clear all selected exercises")
                check(svc.undoLastAction() === true && svc.dayPlan.exercises.length === list.length,
                    "Single-step undo did not restore all bulk-deleted exercises")

                // 3. REAL pointer Drag-to-Reorder on drag handle + row body + multi-select block + Escape cancel + boundary widths
                wait(40)
                const dragList = view.filteredDayExercises
                check(dragList.length >= 4, "Expected >= 4 exercises for drag-to-reorder test")
                const dIds0 = dragList.slice(0, 4).map(e => e.id)
                const checklist = findChild(view, "exercisesChecklistView")
                check(checklist !== null && view.dragReorderEnabled === true, "Checklist dragReorderEnabled should be true")
                tryVerify(() => findChild(view, "exerciseDragHandle_" + dIds0[3]) !== null, 2000)

                // 3a. Drag exercise 0 down past exercise 2 via dedicated drag handle
                const h0 = findChild(view, "exerciseDragHandle_" + dIds0[0])
                const row2Item = findChild(view, "exerciseItem_" + dIds0[2])
                const row3Item = findChild(view, "exerciseItem_" + dIds0[3])
                check(h0 && row2Item && row3Item, "Drag handle or row items missing")
                const h0InList = h0.mapToItem(checklist, h0.width * 0.5, h0.height * 0.5)
                const belowRow2Y = row2Item.y + row2Item.height - checklist.contentY + 2
                const dyDown = belowRow2Y - h0InList.y
                mousePress(h0, h0.width * 0.5, h0.height * 0.5, Qt.LeftButton)
                mouseMove(h0, h0.width * 0.5, h0.height * 0.5 + 12)
                check(view.exerciseDragActive === true, "Dragging handle did not activate exerciseDragActive")
                const dragGhost = findChild(view, "exerciseDragGhost")
                const dropInd = findChild(view, "exerciseDropIndicator")
                check(dragGhost?.visible === true && dropInd?.visible === true, "Drag ghost/indicator not visible during drag")
                mouseMove(h0, h0.width * 0.5, h0.height * 0.5 + dyDown)
                mouseRelease(h0, h0.width * 0.5, h0.height * 0.5 + dyDown, Qt.LeftButton)
                wait(40)
                check(view.exerciseDragActive === false, "exerciseDragActive stayed true after drop")
                const afterHandleDrag = svc.dayPlan.exercises.slice(0, 4).map(e => e.id)
                check(afterHandleDrag[0] === dIds0[1] && afterHandleDrag[1] === dIds0[2] && afterHandleDrag[2] === dIds0[0] && afterHandleDrag[3] === dIds0[3],
                    "Handle drag reorder mismatch: expected [" + [dIds0[1], dIds0[2], dIds0[0], dIds0[3]] + "] got [" + afterHandleDrag + "]")

                // Single-step undo reverts drag reorder cleanly
                check(svc.undoLastAction() === true, "Undo failed after drag reorder")
                wait(30)
                const afterUndoDrag = svc.dayPlan.exercises.slice(0, 4).map(e => e.id)
                check(afterUndoDrag[0] === dIds0[0] && afterUndoDrag[1] === dIds0[1] && afterUndoDrag[2] === dIds0[2] && afterUndoDrag[3] === dIds0[3],
                    "Undo did not restore original order after drag: " + JSON.stringify(afterUndoDrag))

                // 3b. Direct row-body drag from exerciseInspectArea_3 upward to slot 0 (without falsely inspecting!)
                view.inspectedExerciseId = ""
                tryVerify(() => findChild(view, "exerciseInspectArea_" + dIds0[3]) !== null, 2000)
                const body3 = findChild(view, "exerciseInspectArea_" + dIds0[3])
                const row0Item = findChild(view, "exerciseItem_" + dIds0[0])
                const body3InList = body3.mapToItem(checklist, body3.width * 0.5, body3.height * 0.5)
                const aboveRow0Y = Math.max(2, row0Item.y - checklist.contentY + 6)
                const dyUp = aboveRow0Y - body3InList.y
                mousePress(body3, body3.width * 0.5, body3.height * 0.5, Qt.LeftButton)
                mouseMove(body3, body3.width * 0.5, body3.height * 0.5 - 14)
                check(view.exerciseDragActive === true, "Dragging inspect area did not start drag")
                mouseMove(body3, body3.width * 0.5, body3.height * 0.5 + dyUp)
                mouseRelease(body3, body3.width * 0.5, body3.height * 0.5 + dyUp, Qt.LeftButton)
                wait(40)
                const afterBodyDrag = svc.dayPlan.exercises.slice(0, 4).map(e => e.id)
                check(afterBodyDrag[0] === dIds0[3] && afterBodyDrag[1] === dIds0[0] && afterBodyDrag[2] === dIds0[1] && afterBodyDrag[3] === dIds0[2],
                    "Body drag reorder mismatch: got " + JSON.stringify(afterBodyDrag))
                check(view.inspectedExerciseId === "", "Dragging row body falsely triggered inspectExercise!")
                svc.undoLastAction()
                wait(30)

                // 3c. Multi-selected block drag: select [0, 1], drag handle 0 below item 3 -> moves both together!
                tryVerify(() => findChild(view, "exerciseInspectArea_" + dIds0[0]) !== null, 2000)
                const mArea0 = findChild(view, "exerciseInspectArea_" + dIds0[0])
                const mArea1 = findChild(view, "exerciseInspectArea_" + dIds0[1])
                mouseClick(mArea0, mArea0.width * 0.5, mArea0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                mouseClick(mArea1, mArea1.width * 0.5, mArea1.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                check(view.selectedExerciseIds.length === 2, "Expected 2 multi-selected items for block drag")
                const mh0 = findChild(view, "exerciseDragHandle_" + dIds0[0])
                const mRow3 = findChild(view, "exerciseItem_" + dIds0[3])
                const mh0InList = mh0.mapToItem(checklist, mh0.width * 0.5, mh0.height * 0.5)
                const belowRow3Y = mRow3.y + mRow3.height - checklist.contentY + 6
                const dyBlock = belowRow3Y - mh0InList.y
                mousePress(mh0, mh0.width * 0.5, mh0.height * 0.5, Qt.LeftButton)
                mouseMove(mh0, mh0.width * 0.5, mh0.height * 0.5 + 14)
                check(view.exerciseDragActive === true && view.dragExerciseIds.length === 2,
                    "Multi-selection block drag did not carry both selected ids")
                mouseMove(mh0, mh0.width * 0.5, mh0.height * 0.5 + dyBlock)
                mouseRelease(mh0, mh0.width * 0.5, mh0.height * 0.5 + dyBlock, Qt.LeftButton)
                wait(40)
                const afterMultiDrag = svc.dayPlan.exercises.slice(0, 4).map(e => e.id)
                check(afterMultiDrag[0] === dIds0[2] && afterMultiDrag[1] === dIds0[3] && afterMultiDrag[2] === dIds0[0] && afterMultiDrag[3] === dIds0[1],
                    "Multi-select drag reorder mismatch: got " + JSON.stringify(afterMultiDrag))
                svc.undoLastAction()
                view.clearExerciseSelection()
                wait(30)

                // 3d. Escape mid-drag cancels cleanly without mutating order
                const eh0 = findChild(view, "exerciseDragHandle_" + dIds0[0])
                mousePress(eh0, eh0.width * 0.5, eh0.height * 0.5, Qt.LeftButton)
                mouseMove(eh0, eh0.width * 0.5, eh0.height * 0.5 + 24)
                check(view.exerciseDragActive === true, "Expected active drag before Escape")
                check(view.handleEscape() === true && view.exerciseDragActive === false, "Escape did not cancel active drag")
                mouseRelease(eh0, eh0.width * 0.5, eh0.height * 0.5 + 24, Qt.LeftButton)
                wait(20)
                check(svc.dayPlan.exercises[0].id === dIds0[0], "Canceled drag mutated exercise order!")

                // 3e. Boundary-size zero-clipping check for exercise rows with drag handles across min/default/max widths
                for (const testW of [720, 1080, 1480]) {
                    win.width = testW
                    wait(30)
                    const checkRow = findChild(view, "exerciseItem_" + dIds0[0])
                    const checkDel = findChild(view, "exerciseDelete_" + dIds0[0])
                    const checkDrag = findChild(view, "exerciseDragHandle_" + dIds0[0])
                    check(checkRow && checkDel && checkDrag && checkDrag.visible,
                        "Exercise row controls missing at width " + testW)
                    const delPos = checkDel.mapToItem(checkRow, checkDel.width, 0)
                    check(delPos.x <= checkRow.width + 2,
                        "Exercise row overflowed/clipped at width " + testW + ": right=" + delPos.x + " rowW=" + checkRow.width)
                }
                win.width = 1080
                wait(20)

                // 3f. Long-list (14 exercises) scrolled drag + auto-scroll delegate survival + accurate drop slot!
                const extraSpecs = []
                for (let k = 0; k < 10; k++) {
                    extraSpecs.push({ name: "Scroll Exercise " + (k + 1), category: "chest", sets: 3, reps: "10" })
                }
                svc.addExercisesBatch(extraSpecs)
                wait(60)
                const longIds = svc.dayPlan.exercises.map(e => e.id)
                check(longIds.length >= 14 && checklist.contentHeight > checklist.height + 120,
                    "Expected scrollable 14+ exercise list: count=" + longIds.length + " ch=" + checklist.contentHeight + " h=" + checklist.height)
                checklist.contentY = 0
                wait(30)
                const lh0 = findChild(view, "exerciseDragHandle_" + longIds[0])
                check(lh0 !== null, "First row drag handle missing on long list")
                const lh0InList = lh0.mapToItem(checklist, lh0.width * 0.5, lh0.height * 0.5)
                const nearBottomDy = (checklist.height - 8) - lh0InList.y
                mousePress(lh0, lh0.width * 0.5, lh0.height * 0.5, Qt.LeftButton)
                mouseMove(lh0, lh0.width * 0.5, lh0.height * 0.5 + 12)
                check(view.exerciseDragActive === true, "Long-list handle drag did not start")
                // Hold near bottom edge so dragAutoScrollTimer scrolls source row far past default cacheBuffer!
                mouseMove(lh0, lh0.width * 0.5, lh0.height * 0.5 + nearBottomDy)
                wait(650)
                check(view.exerciseDragActive === true, "Long-list drag aborted when source row scrolled offscreen!")
                check(checklist.contentY > 120, "dragAutoScrollTimer did not scroll long list: contentY=" + checklist.contentY)
                check(view.dragTargetSlot >= 8, "Scrolled computeDropSlotForY returned stale/offscreen slot: " + view.dragTargetSlot)
                const expectedSlot = view.dragTargetSlot
                mouseRelease(lh0, lh0.width * 0.5, lh0.height * 0.5 + nearBottomDy, Qt.LeftButton)
                wait(50)
                check(view.exerciseDragActive === false, "Long-list drag stayed active after release")
                const afterLongDrag = svc.dayPlan.exercises.map(e => e.id)
                const movedIdx = afterLongDrag.indexOf(longIds[0])
                check(movedIdx === expectedSlot - 1 && movedIdx >= 7,
                    "Long-list scrolled drag landed at wrong index: movedIdx=" + movedIdx + " expectedSlot=" + expectedSlot)

                // Verify selection anchor syncs to new index after multi-select drag
                view.clearExerciseSelection()
                checklist.contentY = 0
                wait(30)
                const ancIds = svc.dayPlan.exercises.slice(0, 4).map(e => e.id)
                const sArea0 = findChild(view, "exerciseInspectArea_" + ancIds[0])
                const sArea1 = findChild(view, "exerciseInspectArea_" + ancIds[1])
                mouseClick(sArea0, sArea0.width * 0.5, sArea0.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                mouseClick(sArea1, sArea1.width * 0.5, sArea1.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                const sh1 = findChild(view, "exerciseDragHandle_" + ancIds[1])
                const sr3 = findChild(view, "exerciseItem_" + ancIds[3])
                const sh1InList = sh1.mapToItem(checklist, sh1.width * 0.5, sh1.height * 0.5)
                const dyAnc = (sr3.y + sr3.height - checklist.contentY + 4) - sh1InList.y
                mousePress(sh1, sh1.width * 0.5, sh1.height * 0.5, Qt.LeftButton)
                mouseMove(sh1, sh1.width * 0.5, sh1.height * 0.5 + 12)
                mouseMove(sh1, sh1.width * 0.5, sh1.height * 0.5 + dyAnc)
                mouseRelease(sh1, sh1.width * 0.5, sh1.height * 0.5 + dyAnc, Qt.LeftButton)
                wait(40)
                const newIdx1 = svc.dayPlan.exercises.findIndex(e => e.id === ancIds[1])
                check(view.exerciseSelectionAnchor === newIdx1 && newIdx1 >= 2,
                    "exerciseSelectionAnchor stale after drag: anchor=" + view.exerciseSelectionAnchor + " actualIdx=" + newIdx1)

                // 4. Multi-select Superset link/unlink button + Ctrl+L + real pointer drag of superset block & non-superset snapping
                view.clearExerciseSelection()
                svc.applyTemplate("push", true)
                wait(50)
                const ssList = svc.dayPlan.exercises
                check(ssList.length === 4, "Expected 4 push exercises for superset multi-select test")
                const [sId0, sId1, sId2, sId3] = ssList.map(e => e.id)
                tryVerify(() => findChild(view, "exerciseInspectArea_" + sId3) !== null, 2000)
                const sa1 = findChild(view, "exerciseInspectArea_" + sId1)
                const sa2 = findChild(view, "exerciseInspectArea_" + sId2)
                mouseClick(sa1, sa1.width * 0.5, sa1.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                mouseClick(sa2, sa2.width * 0.5, sa2.height * 0.5, Qt.LeftButton, Qt.ControlModifier)
                const ssSelBtn = findChild(view, "exercisesSelectionSupersetButton")
                check(ssSelBtn !== null && ssSelBtn.visible === true, "exercisesSelectionSupersetButton missing when 2 exercises selected")
                check(view.allSelectedInSameSuperset === false, "Selected exercises should not yet be in same superset")
                ssSelBtn.clicked()
                wait(40)
                check(view.allSelectedInSameSuperset === true, "Superset button did not link selected exercises")
                const b1 = findChild(view, "exerciseSupersetBadge_" + sId1)
                const b2 = findChild(view, "exerciseSupersetBadge_" + sId2)
                check(b1?.visible === true && b2?.visible === true, "SS A1/A2 badges not visible after linking")
                // Plain click on sId1 inspect area STILL inspects cleanly even with SS A1 badge present!
                view.clearExerciseSelection()
                view.inspectedExerciseId = ""
                tryVerify(() => findChild(view, "exerciseInspectArea_" + sId1) !== null, 2000)
                const sa1After = findChild(view, "exerciseInspectArea_" + sId1)
                mouseClick(sa1After, sa1After.width * 0.5, sa1After.height * 0.5, Qt.LeftButton, Qt.NoModifier)
                check(view.inspectedExerciseId === sId1, "SS A1 badge interfered with clicking exerciseInspectArea")
                view.inspectedExerciseId = ""
                // Real pointer drag of single superset member sId1 below sId3 moves ENTIRE [sId1, sId2] block together!
                tryVerify(() => findChild(view, "exerciseDragHandle_" + sId1) !== null, 2000)
                const ssh1 = findChild(view, "exerciseDragHandle_" + sId1)
                const ssRow3 = findChild(view, "exerciseItem_" + sId3)
                const ssh1InList = ssh1.mapToItem(checklist, ssh1.width * 0.5, ssh1.height * 0.5)
                const dySsBlock = (ssRow3.y + ssRow3.height - checklist.contentY + 6) - ssh1InList.y
                mousePress(ssh1, ssh1.width * 0.5, ssh1.height * 0.5, Qt.LeftButton)
                mouseMove(ssh1, ssh1.width * 0.5, ssh1.height * 0.5 + 12)
                mouseMove(ssh1, ssh1.width * 0.5, ssh1.height * 0.5 + dySsBlock)
                mouseRelease(ssh1, ssh1.width * 0.5, ssh1.height * 0.5 + dySsBlock, Qt.LeftButton)
                wait(40)
                const afterSsDrag = svc.dayPlan.exercises.map(e => e.id)
                check(afterSsDrag[0] === sId0 && afterSsDrag[1] === sId3 && afterSsDrag[2] === sId1 && afterSsDrag[3] === sId2,
                    "Dragging single superset member did not carry entire superset block: " + JSON.stringify(afterSsDrag))
                // Re-select [sId1, sId2] and unlink via button -> badges disappear
                tryVerify(() => findChild(view, "exerciseInspectArea_" + sId2) !== null, 2000)
                mouseClick(findChild(view, "exerciseInspectArea_" + sId1), 12, 12, Qt.LeftButton, Qt.ControlModifier)
                mouseClick(findChild(view, "exerciseInspectArea_" + sId2), 12, 12, Qt.LeftButton, Qt.ControlModifier)
                check(view.allSelectedInSameSuperset === true, "Superset group broke after drag!")
                findChild(view, "exercisesSelectionSupersetButton").clicked()
                wait(30)
                check(view.allSelectedInSameSuperset === false, "Unlink SS button did not unlink superset")

                // 5. Ctrl+L keyboard shortcut links & unlinks selected exercises (and never fires while a TextField has focus)
                view.forceActiveFocus()
                wait(20)
                keyClick(Qt.Key_L, Qt.ControlModifier)
                wait(30)
                check(view.allSelectedInSameSuperset === true, "Ctrl+L shortcut did not link selected exercises into a Superset")
                const nameInput = findChild(view, "exerciseNameField")
                check(nameInput !== null, "exerciseNameField missing")
                nameInput.forceActiveFocus()
                wait(20)
                keyClick(Qt.Key_L, Qt.ControlModifier)
                wait(30)
                check(view.allSelectedInSameSuperset === true, "Ctrl+L must NOT toggle superset while a TextField has focus")
                view.forceActiveFocus()
                wait(20)
                keyClick(Qt.Key_L, Qt.ControlModifier)
                wait(30)
                check(view.allSelectedInSameSuperset === false, "Ctrl+L shortcut did not unlink selected superset exercises")

                // 6. Long-list dragAutoScrollTimer bounds clamping ([originY, originY + max(0, contentHeight - height)])
                view.clearExerciseSelection()
                for (let extraIdx = 0; extraIdx < 14; extraIdx++) {
                    svc.addExercise({ name: "AutoScroll Move " + extraIdx, category: "legs", sets: 3, reps: "10", weight: 20 })
                }
                wait(60)
                check(checklist.contentHeight > checklist.height + 60,
                    "Expected scrollable checklist for dragAutoScrollTimer test, got ch=" + checklist.contentHeight + " h=" + checklist.height)
                const firstEx = svc.dayPlan.exercises[0]
                checklist.contentY = checklist.originY
                view.beginExerciseDrag(firstEx, 0, checklist.height - 8, 12)
                tryVerify(() => checklist.contentY > checklist.originY + 20, 1500)
                const maxScrollY = checklist.originY + Math.max(0, checklist.contentHeight - checklist.height)
                wait(120)
                check(checklist.contentY >= checklist.originY && checklist.contentY <= maxScrollY + 0.5,
                    "dragAutoScrollTimer exceeded bottom contentY bounds: y=" + checklist.contentY + " max=" + maxScrollY)
                // Drag near top edge -> scrolls back up and clamps cleanly at originY
                view.updateExerciseDrag(6)
                tryVerify(() => checklist.contentY <= checklist.originY + 1, 2500)
                check(checklist.contentY >= checklist.originY - 0.5,
                    "dragAutoScrollTimer scrolled above originY: y=" + checklist.contentY + " originY=" + checklist.originY)
                view.cancelExerciseDrag()

                console.info("EXERCISES_MULTISELECT_RUNTIME_PASS")
            } catch (err) {
                console.error("EXERCISES_MULTISELECT_RUNTIME_FAIL", err.message, err.stack)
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


def verify_multiselect_runtime() -> None:
    with tempfile.TemporaryDirectory(prefix="alis-ex-multisel-") as tmp:
        private = Path(tmp)
        shell = private / "shell"
        shell.mkdir()
        for entry in ("services", "modules", "GlobalStates.qml", "qmldir", "scripts", "defaults", "translations", "assets"):
            (shell / entry).symlink_to(HOST / entry)

        package = private / "data/alis-intergration/releases/fixture"
        package.parent.mkdir(parents=True)
        installer.assemble(ROOT, package, "c" * 40)
        (private / "data/alis-intergration/current").symlink_to("releases/fixture")

        config_dir = private / "config/alis"
        config_dir.mkdir(parents=True)
        options = json.loads((HOST / "defaults/config.json").read_text(encoding="utf-8"))
        options["integrations"]["alisIntergration"] = {
            "tlp": False, "thinkfan": False, "nexus": False, "spaced_repetition": False, "exercises_tracker": True,
        }
        (config_dir / "config.json").write_text(json.dumps(options), encoding="utf-8")
        (shell / "shell.qml").write_text(MULTISEL_HARNESS_QML, encoding="utf-8")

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
        res = run_qs(shell, env, timeout=35)
        bad = ("EXERCISES_MULTISELECT_RUNTIME_FAIL", "ReferenceError:", "TypeError:", "Binding loop")
        if res.returncode != 0 or "EXERCISES_MULTISELECT_RUNTIME_PASS" not in res.stdout or any(b in res.stdout for b in bad):
            print(res.stdout)
            raise SystemExit(1)
        print("EXERCISES_MULTISELECT_RUNTIME_PASS")


def main() -> None:
    verify_body_callout_lines()
    verify_multiselect_runtime()


if __name__ == "__main__":
    main()
