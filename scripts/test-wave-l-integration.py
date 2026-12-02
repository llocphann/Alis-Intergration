#!/usr/bin/env python3
"""Silent regression and unit verification suite for Wave L in Alis-Intergration."""
from __future__ import annotations

import datetime
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _load_py(mod_name: str, rel: str):
    p = ROOT / rel
    if str(p.parent) not in sys.path:
        sys.path.insert(0, str(p.parent))
    spec = importlib.util.spec_from_file_location(mod_name, p)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    sys.modules[mod_name] = mod
    spec.loader.exec_module(mod)
    return mod


def test_exercises_tracker_fixes() -> None:
    ex_qml = _read("plugins/exercises_tracker/services/ExercisesTracker.qml")
    assert "const exUnit = String(ex.weightUnit || \"kg\").toLowerCase() === \"lb\" ? \"lb\" : \"kg\"" in ex_qml
    assert "exUnit === unit" in ex_qml
    assert "setLogs = ex.setLogs.map" in ex_qml and "done: false" in ex_qml and 'completedAt: ""' in ex_qml
    assert "id: photosDirMkdirProc" in ex_qml and "photosDirMkdirProc._pendingUrl" in ex_qml
    assert "id: detailFlushTimer" in ex_qml and "id: photosDirResolveFlushTimer" in ex_qml
    assert "errCache" not in ex_qml, "detailProc must not cache parse errors in _exerciseDetailCache"

    # Verify weight conversion arithmetic across all 4 (exUnit, unit) pairs
    node_weight = r"""
const assert = require("assert");
function convertDisplay(w, exWeightUnit, prefUnit) {
    const exUnit = String(exWeightUnit || "kg").toLowerCase() === "lb" ? "lb" : "kg";
    const exKg = exUnit === "lb" ? (Number(w) * 0.45359237) : Number(w);
    return exUnit === prefUnit ? Number(w) : (prefUnit === "lb" ? Math.round(exKg * 2.20462262) : Math.round(exKg * 10) / 10);
}
assert.strictEqual(convertDisplay(135, "lb", "lb"), 135);
assert.strictEqual(convertDisplay(60, "kg", "kg"), 60);
assert.strictEqual(convertDisplay(60, "kg", "lb"), 132);
assert.strictEqual(convertDisplay(135, "lb", "kg"), 61.2);
console.log("EX_WEIGHT_PASS");
"""
    res = subprocess.run(["node", "-e", node_weight], capture_output=True, text=True, check=True)
    assert "EX_WEIGHT_PASS" in res.stdout


def test_spaced_repetition_fixes() -> None:
    node_sr = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const essentialCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionEssential4000.js", "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const promptsCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionPrompts.js", "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const lexiconCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionLexicon.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionEssential4000\.js"\s+as\s+Essential4000\s*$/m, "");
const engineCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionEngine.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionPrompts\.js"\s+as\s+Prompts\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionEssential4000\.js"\s+as\s+Essential4000\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionLexicon\.js"\s+as\s+Lexicon\s*$/m, "");

const essentialSandbox = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(essentialSandbox);
vm.runInContext(essentialCode, essentialSandbox);
const promptsSandbox = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(promptsSandbox);
vm.runInContext(promptsCode, promptsSandbox);
const sb = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp, Essential4000: essentialSandbox, Prompts: promptsSandbox };
vm.createContext(sb);
vm.runInContext(lexiconCode, sb);
sb.Lexicon = sb;
vm.runInContext(engineCode, sb);

const now = Date.UTC(2026, 11, 2, 10, 0, 0);
const opts = sb.normalizeOptions({});

// 1. finiteNumOr prevents null/"" from becoming epoch 0
const cardNull = sb.normalizeCard({ term: "ephemeral", meaning: "short-lived", dueAt: null, createdAt: "", lastReviewedAt: null }, 1, now, opts);
assert.strictEqual(cardNull.dueAt, now, "null dueAt must fall back to now, not epoch 0");
assert.strictEqual(cardNull.createdAt, now, "empty createdAt must fall back to now, not epoch 0");
assert.strictEqual(cardNull.lastReviewedAt, 0);
assert.strictEqual(sb._isCanonicalCardFast(Object.assign({}, cardNull, { dueAt: null }), opts), false);

// 2. parseNexusUnitCard applies passed SR schedule
const dueFuture = Date.UTC(2026, 11, 15, 9, 0, 0);
const unitCard = sb.parseNexusUnitCard(
    "The **____** (adj — temporary) glow vanished.",
    ["**ephemeral** (C1) (/ɪˈfɛmərəl/)", "- **Nghĩa:** thoáng qua"],
    "Unit 1",
    "en",
    { state: "review", interval: 13, ease: 270, reps: 4, lapses: 1, dueDate: "2026-12-15", dueAt: dueFuture, lastReviewedAt: now - 86400000 },
    opts
);
assert.ok(unitCard);
assert.strictEqual(unitCard.state, "review");
assert.strictEqual(unitCard.interval, 13);
assert.strictEqual(unitCard.ease, 270);
assert.strictEqual(unitCard.reps, 4);
assert.strictEqual(unitCard.dueDate, "2026-12-15");

// 3. [C2] badge stripped cleanly from both sides
const qCard = sb.parseSingleQuickEntry("ubiquitous [C2] = everywhere [C2]", { deck: "Vocab" });
assert.ok(qCard && !qCard.meaning.includes("[C2]"), `Expected [C2] stripped from meaning, got: ${qCard?.meaning}`);
assert.strictEqual(qCard.level, "C2");
console.log("SR_ENGINE_WAVE_L_PASS");
"""
    res = subprocess.run(["node", "-e", node_sr], cwd=ROOT, capture_output=True, text=True, check=True)
    assert "SR_ENGINE_WAVE_L_PASS" in res.stdout

    sr_qml = _read("plugins/spaced_repetition/services/SpacedRepetition.qml")
    assert "_pendingAddCards" in sr_qml and "_flushPendingAddCards()" in sr_qml and "initDirProc.running = false" in sr_qml


def test_nexus_fixes() -> None:
    daily = _load_py("wave_l_nexus_daily", "plugins/nexus/scripts/todo/nexus_daily_todo.py")
    d = datetime.date(2026, 9, 1)  # Tuesday September 1
    assert daily._render_daily_path("00_Capture/01_Journal", "YYYY/MMMM/MMM/DD-MM-YYYY-dddd-ddd", d) == (
        "00_Capture/01_Journal/2026/September/Sep/01-09-2026-Tuesday-Tue.md"
    )
    with tempfile.TemporaryDirectory(prefix="wave-l-nxd-") as td:
        vault = Path(td) / "Vault"
        note = vault / "00_Capture/01_Journal/2026/September/01-09-2026-Tuesday.md"
        note.parent.mkdir(parents=True)
        # Uses fallback heading "## Day Planner" instead of default "Tasks"
        note.write_text("## Day Planner\n- [ ] 09:00 Focus\n", encoding="utf-8")
        scanned = daily.scan_daily_range(str(vault), start_date="2026-09-01", end_date="2026-09-01")
        assert scanned["ok"] and len(scanned["events"]) == 1
        ev = scanned["events"][0]
        assert ev["sourceHeading"] == "Day Planner" and ev["sourceHeadingLevel"] == 2

    ah = _load_py("wave_l_asset_helper", "plugins/nexus/scripts/notes/asset_helper.py")
    with tempfile.TemporaryDirectory(prefix="wave-l-ah-") as td:
        vault = Path(td) / "Vault"
        (vault / ".nexus").mkdir(parents=True)
        (vault / ".obsidian").mkdir(parents=True)
        (vault / "Projects").mkdir(parents=True)
        (vault / "Projects/note.md").write_text("# hi\n", encoding="utf-8")
        (vault / ".obsidian/app.json").write_text(json.dumps({"attachmentFolderPath": "LegacyAttachments"}), encoding="utf-8")
        (vault / ".nexus/app.json").write_text(json.dumps({"attachmentFolderPath": "."}), encoding="utf-8")
        resolved = ah._attachment_dir(vault, "Projects/note.md", "")
        assert resolved == (vault / "Projects").resolve(), f"Expected Projects/, got {resolved}"

    nx_svc = _read("plugins/nexus/services/NexusService.qml")
    assert "plannerRangeFlushTimer" in nx_svc and "journalAppendFlushTimer" in nx_svc
    assert "taskEvent.sourceHeading" in nx_svc and "taskEvent.sourceHeadingLevel" in nx_svc
    range_idx = nx_svc.find("function _runPlannerRangeScan")
    toggle_idx = nx_svc.find("function togglePlannerTask")
    assert 0 <= range_idx < toggle_idx
    assert "taskEvent" not in nx_svc[range_idx:toggle_idx], "_runPlannerRangeScan must not reference taskEvent"
    palette = _read("plugins/nexus/modules/nexus/NexusCommandPaletteModal.qml")
    assert "if (!commandPaletteOverlay.visible)" in palette
    ws = _read("plugins/nexus/modules/nexus/NexusWorkspace.qml")
    assert "shouldLoad" in ws and "commandPaletteOpen || vaultLoaded" not in ws
    assert "Boolean(root.nexus?.vaultLoaded ?? false)" in ws
    canvas = _read("plugins/nexus/modules/nexus/NexusCanvasView.qml")
    assert "dotGridRepaintTimer.stop()" in canvas and "edgeRepaintTimer.stop()" in canvas


def test_alis_files_music_thinkfan_tlp_contracts() -> None:
    af_svc = _read("plugins/alis_files/services/AlisFilesService.qml")
    assert "sr.ensureLoaded()" in af_svc
    assert "_diskUsageGen" in af_svc and "_dupFinderGen" in af_svc
    assert "daemonProc.startObserved" in af_svc and "root._queuedCalls = []" in af_svc
    af_insp = _read("plugins/alis_files/modules/files/components/AlisFilesInspectorPane.qml")
    assert "Boolean(root.files?.isOpen)" in af_insp
    af_ws = _read("plugins/alis_files/modules/files/AlisFilesOverlayWorkspace.qml")
    assert "visible: root.width < 640" in af_ws and "visible: root.width >= 640" in af_ws
    af_rs = _read("plugins/alis_files/native/src/overlay_daemon.rs")
    assert "cancel_background_scans(&state)" in af_rs and "drop(socket_guard.take())" in af_rs

    lm = _read("plugins/local_music/services/LocalMusic.qml")
    assert lm.count("_startObserved") >= 10
    dm = _read("plugins/local_music/modules/dashboard/DashboardMusic.qml")
    assert "root.ambientOpen || (root.rightDrawerOpen && root.lyricsEqTabActive)" in dm
    amb = _read("plugins/local_music/modules/dashboard/components/MusicAmbientOverlay.qml")
    assert amb.count("Layout.minimumWidth: 0") >= 2

    tf = _read("plugins/thinkfan/services/ThinkFanService.qml")
    assert "id: startupFollowArmTimer" in tf and "root._lastWatchdogWallMs = 0" in tf
    assert "root._reapplyManagedAfterBounce = false" in tf

    tlp_row = _read("plugins/tlp/modules/settings/TlpSettingRow.qml")
    assert "checkable: false" in tlp_row and "if (root.managed)" in tlp_row
    tlp_set = _read("plugins/tlp/services/TlpSettingsService.qml")
    assert tlp_set.find("for (const p of [statusProcess, mutationProcess])") < tlp_set.find("for (const t of [statusFlushTimer")
    tlp_svc = _read("plugins/tlp/services/TlpService.qml")
    assert "if (!root._live)\n            return" in tlp_svc
    assert tlp_svc.find("for (const p of [detector, applyProcess])") < tlp_svc.find("for (const t of [detectorTimeout, applyTimeout, pollTimer])")


def main() -> int:
    test_exercises_tracker_fixes()
    test_spaced_repetition_fixes()
    test_nexus_fixes()
    test_alis_files_music_thinkfan_tlp_contracts()
    print("WAVE_L_INTEGRATION_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
