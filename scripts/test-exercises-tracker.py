#!/usr/bin/env python3
"""Headless unit, security, legacy-migration, and QML contract tests for Exercises Tracker."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import stat
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "plugins/exercises_tracker/scripts/integrations/exercises_tracker.py"
ENGINE_JS = ROOT / "plugins/exercises_tracker/services/ExercisesTrackerEngine.js"
BODY_METRICS_JS = ROOT / "plugins/exercises_tracker/services/BodyMetricsEngine.js"
DEMO_ENGINE_JS = ROOT / "plugins/exercises_tracker/modules/dashboard/components/ExerciseDemoEngine.js"
MANNEQUIN_ENGINE_JS = ROOT / "plugins/exercises_tracker/modules/dashboard/components/BodyMannequin3DEngine.js"
ANATOMY_DATA_JS = ROOT / "plugins/exercises_tracker/modules/dashboard/ExerciseAnatomyData.js"
SERVICE_QML = ROOT / "plugins/exercises_tracker/services/ExercisesTracker.qml"
DASHBOARD_QML = ROOT / "plugins/exercises_tracker/modules/dashboard/DashboardExercisesTracker.qml"
BODY_3D_QML = ROOT / "plugins/exercises_tracker/modules/dashboard/components/Body3DMetricsPanel.qml"
BODY_PROGRESS_QML = ROOT / "plugins/exercises_tracker/modules/dashboard/components/BodyProgressPanel.qml"


def make_valid_png(width: int = 16, height: int = 16) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw_rows = b"".join(b"\x00" + (b"\x20\x80\xe0" * width) for _ in range(height))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw_rows))
        + chunk(b"IEND", b"")
    )


def run_engine_unit_tests() -> None:
    node_test = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const code = fs.readFileSync(process.argv[1], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const ctx = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(ctx);
vm.runInContext(code, ctx, { filename: "ExercisesTrackerEngine.js" });

// 1. Fresh state + Routine template + Exercise CRUD + Volume & Streak
let state = ctx.createEmptyState();
assert.strictEqual(state.schemaVersion, 1);
assert.strictEqual(state.bodyCheckins.length, 0);
assert.strictEqual(state.preferences.defaultGalleryMode, "body3d");

const today = "2026-11-18";
const yesterday = "2026-11-17";

state = ctx.applyRoutineTemplate(state, today, "push", true);
let dayInfo = ctx.computeDaySummary(state, today);
assert.strictEqual(dayInfo.routine, "push");
assert.strictEqual(dayInfo.totalExercises, 4);
assert.strictEqual(dayInfo.completedExercises, 0);
assert.strictEqual(dayInfo.volumeKg, 0);

// Add custom exercise
state = ctx.addExercise(state, today, {
    name: "Weighted Dips",
    category: "chest",
    sets: 3,
    reps: "10",
    weight: 20,
    weightUnit: "kg",
    restSec: 90
});
dayInfo = ctx.computeDaySummary(state, today);
assert.strictEqual(dayInfo.totalExercises, 5);
const dips = dayInfo.exercises.find(e => e.name === "Weighted Dips");
assert.ok(dips);

// Step sets 1 -> 2 -> 3 auto-completes and computes partial/full volume
state = ctx.stepCompletedSets(state, today, dips.id, 2, "2026-11-18T18:10:00.000Z");
dayInfo = ctx.computeDaySummary(state, today);
assert.strictEqual(dayInfo.completedExercises, 0);
assert.strictEqual(dayInfo.volumeKg, 400); // 2 sets * 10 reps * 20 kg

state = ctx.stepCompletedSets(state, today, dips.id, 1, "2026-11-18T18:12:00.000Z");
dayInfo = ctx.computeDaySummary(state, today);
assert.strictEqual(dayInfo.completedExercises, 1);
assert.strictEqual(dayInfo.volumeKg, 600); // 3 sets * 10 reps * 20 kg

// Complete yesterday too -> 2-day streak
state = ctx.applyRoutineTemplate(state, yesterday, "pull", true);
const yExId = state.days[yesterday].exercises[0].id;
state = ctx.toggleExercise(state, yesterday, yExId, "2026-11-17T18:00:00.000Z");
const globalSum = ctx.computeGlobalSummary(state, today);
assert.strictEqual(globalSum.currentStreakDays, 2);
assert.strictEqual(globalSum.totalLoggedWorkouts, 2);

// 2. Body Tracker Check-ins & Delta Calculation
let res1 = ctx.addBodyCheckin(state, {
    date: yesterday,
    createdAt: "2026-11-17T19:00:00.000Z",
    photoPath: "/tmp/p1.png",
    photoRel: "photos/p1.png",
    weightKg: 72.0,
    bodyFatPct: 15.2,
    note: "Baseline"
});
state = res1.state;
let res2 = ctx.addBodyCheckin(state, {
    date: today,
    createdAt: "2026-11-18T19:00:00.000Z",
    photoPath: "/tmp/p2.png",
    photoRel: "photos/p2.png",
    weightKg: 71.6,
    bodyFatPct: 14.9,
    note: "Post push pump"
});
state = res2.state;
const sumAfterBc = ctx.computeGlobalSummary(state, today);
assert.strictEqual(sumAfterBc.totalBodyCheckins, 2);
assert.strictEqual(sumAfterBc.latestWeightKg, 71.6);
assert.strictEqual(sumAfterBc.latestBodyFatPct, 14.9);
assert.strictEqual(sumAfterBc.latestPhotoPath, "/tmp/p2.png");

// 2b. PhotoVaultRel + schedule shift + reminderMinutes & unique #workout date tag
let shifted = ctx.updateDayMetadata(state, today, { scheduledStart: "19:30" });
assert.ok(shifted.days[today].scheduledEnd > "19:30", "scheduledEnd must advance past scheduledStart");
shifted = ctx.updatePreferences(shifted, { workoutReminderMinutes: 30 });
const shiftedPayload = ctx.buildPlannerEventPayload(shifted, today);
assert.strictEqual(shiftedPayload.reminderMinutes, 30);
assert.ok(shiftedPayload.description.includes("#workout · " + today), "payload must tag date to prevent multi-day collapse");
const offRemState = ctx.updatePreferences(shifted, { workoutReminderMinutes: 0 });
assert.strictEqual(ctx.buildPlannerEventPayload(offRemState, today).reminderMinutes, 0);
const vaultBcState = ctx.addBodyCheckin(state, {
    date: today,
    photoPath: "/tmp/vault/90_System/95_Media_Assets/Exercise/Body_Tracker/2026-11-18_bc-9.png",
    photoRel: "90_System/95_Media_Assets/Exercise/Body_Tracker/2026-11-18_bc-9.png",
    photoVaultRel: "90_System/95_Media_Assets/Exercise/Body_Tracker/2026-11-18_bc-9.png",
    weightKg: 71.5
}).state;
assert.ok(ctx.exportWorkoutMarkdown(vaultBcState, today).includes("![[90_System/95_Media_Assets/Exercise/Body_Tracker/2026-11-18_bc-9.png]]"));

// 2c. Wave 2B: Per-set logs, PRs, weight trend, recent volume trend, & custom templates
let prState = ctx.createEmptyState();
prState = ctx.addExercise(prState, "2026-11-18", { name: "Barbell Bench Press", category: "chest", sets: 3, reps: "5", weight: 80, weightUnit: "kg" });
const benchId = prState.days["2026-11-18"].exercises[0].id;
prState = ctx.toggleExerciseSetLog(prState, "2026-11-18", benchId, 0);
prState = ctx.toggleExerciseSetLog(prState, "2026-11-18", benchId, 1);
assert.strictEqual(prState.days["2026-11-18"].exercises[0].completedSets, 2);
assert.strictEqual(prState.days["2026-11-18"].exercises[0].completed, false);
assert.strictEqual(ctx.computeDaySummary(prState, "2026-11-18").volumeKg, 800); // 2 sets * 5 reps * 80 kg

const prs = ctx.computePersonalRecords(prState);
assert.strictEqual(prs.length, 1);
assert.strictEqual(prs[0].name, "Barbell Bench Press");
assert.strictEqual(prs[0].maxWeightKg, 80);
assert.ok(prs[0].bestEstimated1RmKg > 90 && prs[0].bestEstimated1RmKg < 95);

const tplSaved = ctx.saveCustomTemplate(prState, "Chest Day", "2026-11-18");
assert.ok(tplSaved.template);
prState = tplSaved.state;
prState = ctx.applyRoutineTemplate(prState, "2026-11-20", tplSaved.template.id, true);
assert.strictEqual(prState.days["2026-11-20"].exercises.length, 1);
assert.strictEqual(prState.days["2026-11-20"].title, "Chest Day");
prState = ctx.deleteCustomTemplate(prState, tplSaved.template.id);
assert.strictEqual(prState.customTemplates.length, 0);

const vol7 = ctx.computeRecentVolumeTrend(prState, "2026-11-18", 7);
assert.strictEqual(vol7.length, 7);
assert.strictEqual(vol7[6].volumeKg, 800);
const wtTrend = ctx.computeWeightTrend(state, 14);
assert.strictEqual(wtTrend.length, 2);
assert.ok(wtTrend[0].createdAt <= wtTrend[1].createdAt);

// 3. Weekly Planner Two-Way Parsing & Payload Generation
const plannerEvent = {
    id: 77,
    title: "[Workout] Legs Hypertrophy",
    description: "- Barbell Squat — 4 × 8 · 100 kg\n- Walking Lunges: 3x12 @ 20kg\n- Zone 2 Bike — 15 min\n#workout",
    startDate: "2026-11-19T17:30:00.000Z",
    endDate: "2026-11-19T18:30:00.000Z",
    category: "reminder",
    allDay: false
};
assert.strictEqual(ctx.isWorkoutPlannerEvent(plannerEvent), true);
assert.strictEqual(ctx.isWorkoutPlannerEvent({ title: "Team Standup", category: "meeting" }), false);

const parsed = ctx.parsePlannerWorkoutEvent(plannerEvent);
assert.ok(parsed);
assert.strictEqual(parsed.eventId, 77);
assert.strictEqual(parsed.routine, "legs");
assert.strictEqual(parsed.exercises.length, 3);
assert.strictEqual(parsed.exercises[0].name, "Barbell Squat");
assert.strictEqual(parsed.exercises[0].sets, 4);
assert.strictEqual(parsed.exercises[0].weight, 100);
assert.strictEqual(parsed.exercises[2].durationSec, 900);

state = ctx.importPlannerWorkoutIntoDay(state, "2026-11-19", parsed);
// Repeated import is idempotent (no duplicate exercises)
state = ctx.importPlannerWorkoutIntoDay(state, "2026-11-19", parsed);
const importedDay = ctx.computeDaySummary(state, "2026-11-19");
assert.strictEqual(importedDay.totalExercises, 3);
assert.strictEqual(importedDay.plannerEventId, 77);

const outPayload = ctx.buildPlannerEventPayload(state, today);
assert.ok(outPayload.title.startsWith("[Workout] "));
assert.ok(outPayload.description.includes("Weighted Dips"));
assert.ok(outPayload.description.includes("#workout"));

// 4. Nexus Markdown Export
const md = ctx.exportWorkoutMarkdown(state, today);
assert.ok(md.includes("# Push Strength (2026-11-18)"));
assert.ok(md.includes("#workout #exercises-tracker"));
assert.ok(md.includes("Weighted Dips"));
assert.ok(md.includes("71.6 kg"));

// 5. Legacy / Pre-Existing User Data Parity & Idempotent Migration
const legacyRaw = {
    customUserKey: { keepMe: true, version: "0.1-alpha" },
    preferences: { weightUnit: "lb", defaultRestSeconds: 120, defaultGalleryMode: "timeline", unknownPref: "preserved" },
    days: {
        "2026-11-10": {
            customDayField: "untouched",
            exercises: [
                { id: "legacy-1", title: "Goblet Squat", muscleGroup: "quadriceps", sets: 4, reps: 12, weight: 50, completed: true, extraExByte: 42 },
                { id: "legacy-1", title: "Plank", muscleGroup: "abs", durationMin: 2 }
            ]
        }
    },
    bodyCheckins: [
        { id: "old-bc", date: "2026-11-10", weightKg: 73.2, customBcMeta: "safe" }
    ]
};
const migrated1 = JSON.parse(ctx.serializeState(legacyRaw, today));
const migrated2 = JSON.parse(ctx.serializeState(migrated1, today));
assert.deepStrictEqual(migrated1.customUserKey, { keepMe: true, version: "0.1-alpha" });
assert.strictEqual(migrated1.preferences.unknownPref, "preserved");
assert.strictEqual(migrated1.preferences.defaultGalleryMode, "body3d");
assert.strictEqual(migrated2.preferences.defaultGalleryMode, "body3d");
assert.strictEqual(migrated1.days["2026-11-10"].customDayField, "untouched");
assert.strictEqual(migrated1.days["2026-11-10"].exercises.length, 2);
assert.strictEqual(migrated1.days["2026-11-10"].exercises[0].category, "legs");
assert.strictEqual(migrated1.days["2026-11-10"].exercises[0].extraExByte, 42);
assert.strictEqual(migrated1.days["2026-11-10"].exercises[1].durationSec, 120);
assert.notStrictEqual(migrated1.days["2026-11-10"].exercises[0].id, migrated1.days["2026-11-10"].exercises[1].id);
assert.strictEqual(migrated1.bodyCheckins[0].customBcMeta, "safe");
assert.deepStrictEqual(migrated1.days, migrated2.days);
assert.deepStrictEqual(migrated1.bodyCheckins, migrated2.bodyCheckins);

// 6. Preferences & Weekly Split Customization
let customState = ctx.updatePreferences(migrated1, {
    weightUnit: "lb",
    defaultSets: 5,
    defaultRestSeconds: 150,
    autoStartRestOnSet: true,
    showInNexus: false,
    workoutReminderMinutes: 30,
    bodyPhotosStorageMode: "custom",
    bodyPhotosCustomDir: "90_System/CustomBody",
    defaultGalleryMode: "compare",
    showBodyMetrics: false
});
assert.strictEqual(customState.preferences.weightUnit, "lb");
assert.strictEqual(customState.preferences.defaultSets, 5);
assert.strictEqual(customState.preferences.defaultRestSeconds, 150);
assert.strictEqual(customState.preferences.autoStartRestOnSet, true);
assert.strictEqual(customState.preferences.showInNexus, false);
assert.strictEqual(customState.preferences.workoutReminderMinutes, 30);
assert.strictEqual(customState.preferences.bodyPhotosStorageMode, "custom");
assert.strictEqual(customState.preferences.bodyPhotosCustomDir, "90_System/CustomBody");
assert.strictEqual(customState.preferences.defaultGalleryMode, "compare");
assert.strictEqual(customState.preferences.showBodyMetrics, false);
assert.strictEqual(customState.preferences.unknownPref, "preserved");

customState = ctx.applyWeeklySplitPreset(customState, "upper_lower");
assert.strictEqual(customState.weeklyTemplates["1"], "push");
assert.strictEqual(customState.weeklyTemplates["2"], "legs");
assert.strictEqual(customState.weeklyTemplates["3"], "rest");
assert.strictEqual(customState.weeklyTemplates["4"], "pull");
customState = ctx.updateWeeklyTemplate(customState, 3, "cardio");
assert.strictEqual(customState.weeklyTemplates["3"], "cardio");

// Custom template weekly assignment & per-set weight/reps edits
const wedTplSaved = ctx.saveCustomTemplate(prState, "Heavy Bench", "2026-11-18");
assert.ok(wedTplSaved.template && wedTplSaved.template.id.startsWith("custom-"));
let customWeekState = ctx.updateWeeklyTemplate(wedTplSaved.state, 3, wedTplSaved.template.id, "2026-11-18");
assert.strictEqual(customWeekState.weeklyTemplates["3"], wedTplSaved.template.id);
const nextWedPreview = ctx.getOrPreviewDay(customWeekState, "2026-11-25");
assert.strictEqual(nextWedPreview.routine, wedTplSaved.template.id);
assert.strictEqual(nextWedPreview.title, "Heavy Bench");

let setEditState = ctx.cloneState(customWeekState);
const seededWed = ctx.ensureDay(setEditState, "2026-11-25", true);
assert.strictEqual(seededWed.exercises.length, 1);
const benchExId = seededWed.exercises[0].id;
setEditState = ctx.toggleExerciseSetLog(setEditState, "2026-11-25", benchExId, 0, "2026-11-25T10:00:00Z");
setEditState = ctx.updateExerciseSetLog(setEditState, "2026-11-25", benchExId, 1, { weight: 87.5, reps: "6" });
setEditState = ctx.updateExerciseSetLog(setEditState, "2026-11-25", benchExId, 1, { weight: -10, reps: "   " });
const editedBench = setEditState.days["2026-11-25"].exercises[0];
assert.strictEqual(editedBench.setLogs[0].done, true);
assert.strictEqual(editedBench.setLogs[1].done, false);
assert.strictEqual(editedBench.setLogs[1].weight, 87.5);
assert.strictEqual(editedBench.setLogs[1].reps, "6");
assert.strictEqual(editedBench.setLogs[0].weight, 80);

// 7. Nexus Catalog Match, Search Ranking, Unsynced Planner Fallback & Idempotent Reconcile
const nexusLib = [
    {
        title: "Barbell Bench Press",
        relPath: "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Barbell Bench Press.md",
        muscleGroup: "chest",
        secondaryMuscles: "triceps, shoulders",
        equipment: "barbell",
        level: "intermediate",
        posterUrl: "file:///tmp/bench.png"
    },
    {
        title: "Push-Ups",
        relPath: "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Push-Ups.md",
        muscleGroup: "chest",
        equipment: "body only"
    }
];
const matchedPush = ctx.matchNexusExercise({ name: "Push ups" }, nexusLib);
assert.ok(matchedPush && matchedPush.title === "Push-Ups");

const searchBench = ctx.searchExercisesCatalog("bench", nexusLib, state, 10);
assert.ok(searchBench.length >= 1 && searchBench[0].title === "Barbell Bench Press" && searchBench[0].source === "nexus");

const fallbackEvents = ctx.buildUnsyncedPlannerEvents(state, []);
assert.ok(fallbackEvents.some(ev => ev.sourceKind === "exerciseWorkout" && ev.workoutDate === today));

const recon1 = ctx.reconcilePlannerWorkoutEvent(state, "2026-11-20", {
    eventId: 88,
    title: "Friday Upper",
    routine: "push",
    startHm: "18:30",
    endHm: "19:30",
    allDay: false,
    exercises: [{ name: "Barbell Bench Press", sets: 4, reps: "8", weight: 70, completed: true, hasCheckbox: true }]
});
assert.strictEqual(recon1.changed, true);
const recon2 = ctx.reconcilePlannerWorkoutEvent(recon1.state, "2026-11-20", {
    eventId: 88,
    title: "Friday Upper",
    routine: "push",
    startHm: "18:30",
    endHm: "19:30",
    allDay: false,
    exercises: [{ name: "Barbell Bench Press", sets: 4, reps: "8", weight: 70, completed: true, hasCheckbox: true }]
});
assert.strictEqual(recon2.changed, false);

// 8. Imperial lb <-> kg unit conversion & Markdown export respect weightUnit === "lb"
assert.strictEqual(ctx.kgToDisplayWeight(70, "kg"), 70);
assert.strictEqual(Math.abs(ctx.kgToDisplayWeight(70, "lb") - 154.3) <= 0.1, true);
assert.strictEqual(Math.abs(ctx.displayWeightToKg(154.32, "lb") - 70.0) <= 0.05, true);
assert.strictEqual(ctx.formatWeight(70, "lb", 1), "154.3 lb");
let lbState = ctx.updatePreferences(state, { weightUnit: "lb" }, today);
const lbCheckinRes = ctx.addBodyCheckin(lbState, { weightKg: 70, bodyFatPct: 14.5, date: today });
lbState = lbCheckinRes.state;
const exportedLbMd = ctx.exportWorkoutMarkdown(lbState, today);
assert.ok(exportedLbMd.includes("154.3 lb"), `Expected 154.3 lb in Markdown export, got:\n${exportedLbMd}`);

// 9. Adult Body Composition Engine (BMI Asian/WHO, WHtR, log10 U.S. Navy BFP, FFMI, <18 gate, 9-State Trend Matrix)
const bmCode = fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const bm = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(bm);
vm.runInContext(bmCode, bm, { filename: "BodyMetricsEngine.js" });

// Round-before-classification boundary check: height 170cm, weight 66.44kg -> BMI 22.99 -> rounds 23.0 -> Asian Overweight
const bResAsian = bm.calculateMetrics({ birthYear: 1995, gender: "male", heightCm: 170, weightKg: 66.44, waistCm: 80, neckCm: 38, bmiStandard: "asian" });
assert.strictEqual(bResAsian.bmi, 23.0);
assert.strictEqual(bResAsian.bmiCategory.key, "overweight");
// Same rounded BMI 23.0 under WHO International is Normal (< 25.0)
const bResWho = bm.calculateMetrics({ birthYear: 1995, gender: "male", heightCm: 170, weightKg: 66.44, waistCm: 80, neckCm: 38, bmiStandard: "who" });
assert.strictEqual(bResWho.bmiCategory.key, "normal");

// Exact Math.log10 check for Male Navy BFP + Kouri 1995 normalized FFMI
const expectedDenomM = 1.0324 - 0.19077 * Math.log10(80 - 38) + 0.15456 * Math.log10(170);
const expectedBfpM = Math.round((495 / expectedDenomM - 450) * 10) / 10;
assert.strictEqual(bResAsian.bfp, expectedBfpM);
assert.strictEqual(bResAsian.whtr, 0.47);
assert.strictEqual(bResAsian.whtrCategory.key, "healthy");
assert.ok(bResAsian.lbmKg > 0 && bResAsian.ffmiNormalized > bResAsian.ffmiBase, "Expected male Kouri 1.80m normalized FFMI > base at 170cm");

// Female Navy BFP + Schutz 2002 unnormalized FFMI (hip required)
const fRes = bm.calculateMetrics({ birthYear: 1996, gender: "female", heightCm: 162, weightKg: 54, waistCm: 66, neckCm: 31, hipCm: 92 });
assert.ok(fRes.bfp >= 10 && fRes.bfp <= 60, "Female BFP expected valid");
assert.strictEqual(fRes.ffmiNormalized, null);
assert.strictEqual(fRes.ffmiDisplay, fRes.ffmiBase);

// WHtR skipped when BMI >= 35.0
const highBmi = bm.calculateMetrics({ birthYear: 1990, gender: "male", heightCm: 170, weightKg: 105, waistCm: 112, neckCm: 42 });
assert.ok(highBmi.bmi >= 35.0 && highBmi.whtrCategory.skipped === true);

// Adult < 18 gate blocks adult scales
const minorRes = bm.calculateMetrics({ age: 16, gender: "male", heightCm: 170, weightKg: 62, waistCm: 74, neckCm: 34 });
assert.strictEqual(minorRes.isAdultBlocked, true);
assert.strictEqual(minorRes.bmi, null);

// Domain error guard (waist <= neck must never yield NaN/Infinity)
const badDomain = bm.calculateMetrics({ birthYear: 1995, gender: "male", heightCm: 175, weightKg: 70, waistCm: 36, neckCm: 38 });
assert.strictEqual(badDomain.bfp, null);
assert.ok(badDomain.bfpError.length > 0 && !badDomain.valid);

// Physiological clamp (< 2% male or > 60%)
const extremeLow = bm.calculateMetrics({ birthYear: 1995, gender: "male", heightCm: 200, weightKg: 80, waistCm: 50, neckCm: 49 });
assert.strictEqual(extremeLow.bfp, null);
assert.ok(extremeLow.bfpError.includes("outside estimated range"));

// All 9 Trend Matrix cells + >=14d vs <14d interval check
const pairs = [
    [-1.0, -1.0, "effective_fat_loss"],
    [-1.0, 0.0, "weight_down_waist_flat"],
    [-1.0, 1.0, "weight_down_waist_up"],
    [0.0, -1.0, "recomposition"],
    [0.1, -0.2, "maintenance"],
    [0.0, 1.2, "lean_loss_fat_gain"],
    [1.0, -1.0, "lean_gain_fat_loss"],
    [1.2, 0.2, "lean_bulk"],
    [1.5, 1.5, "surplus_fat_gain"]
];
for (const [dw, dwa, expectedKey] of pairs) {
    const tOut = bm.analyzeTrend(
        { date: "2026-10-01", weightKg: 70.0, waistCm: 80.0 },
        { date: "2026-10-20", weightKg: 70.0 + dw, waistCm: 80.0 + dwa }
    );
    assert.strictEqual(tOut.available, true);
    assert.strictEqual(tOut.key, expectedKey);
    assert.strictEqual(tOut.recommendedIntervalMet, true);
}
const shortInterval = bm.analyzeTrend(
    { date: "2026-10-10", weightKg: 70.0, waistCm: 80.0 },
    { date: "2026-10-14", weightKg: 69.0, waistCm: 79.0 }
);
assert.strictEqual(shortInterval.recommendedIntervalMet, false);

// 10. ExercisesTrackerEngine circumference check-in, updateBodyCheckin, bodyProfile, 25/25 template matching & modern catalog
let profState = ctx.updateBodyProfile(state, { birthYear: 1995, gender: "female", heightCm: 164, bmiStandard: "who" });
assert.strictEqual(profState.bodyProfile.gender, "female");
assert.strictEqual(profState.bodyProfile.bmiStandard, "who");
const circOnly = ctx.addBodyCheckin(profState, { date: today, waistCm: 68.5, hipCm: 93.0, neckCm: 32.0 });
assert.ok(circOnly.checkin && circOnly.checkin.waistCm === 68.5);
const circUpd = ctx.updateBodyCheckin(circOnly.state, circOnly.checkin.id, { waistCm: 67.8, weightKg: 54.2 });
assert.ok(circUpd.checkin && circUpd.checkin.waistCm === 67.8 && circUpd.checkin.weightKg === 54.2);
const roundTripNorm = ctx.normalizeState(JSON.parse(ctx.serializeState(circUpd.state, today)), today);
assert.strictEqual(roundTripNorm.schemaVersion, 1);
assert.strictEqual(roundTripNorm.bodyProfile.heightCm, 164);
assert.strictEqual(roundTripNorm.bodyCheckins[0].waistCm, 67.8);

const lastPerf = ctx.findLastExercisePerformance(state, "Weighted Dips", "2026-11-25");
assert.ok(lastPerf && lastPerf.weight === 20);

const modHits = ctx.searchExercisesCatalog("Bulgarian Split", [], state, 10);
assert.ok(modHits.some(x => x.title === "Bulgarian Split Squat"));
const aliasRes = ctx.matchNexusExercise({ name: "Barbell Back Squat" }, [
    { title: "Barbell Full Squat", relPath: "ex/full.md" },
    { title: "Barbell Squat", relPath: "ex/squat.md" }
]);
assert.ok(aliasRes && aliasRes.title === "Barbell Squat");
const pullupAlias = ctx.matchNexusExercise({ name: "Pull-Ups / Lat Pulldown" }, [
    { title: "Close-Grip Front Lat Pulldown", relPath: "ex/cg.md" },
    { title: "Pullups", relPath: "ex/pullups.md" }
]);
assert.ok(pullupAlias && pullupAlias.title === "Pullups");
const calfAlias = ctx.matchNexusExercise({ name: "Standing Calf Raise" }, [
    { title: "Calf Raise On A Dumbbell", relPath: "ex/dbcalf.md" },
    { title: "Standing Calf Raises", relPath: "ex/standingcalf.md" }
]);
assert.ok(calfAlias && calfAlias.title === "Standing Calf Raises");

// 11. Validation bounds, circumference trend coverage, negative rounding & backdated date trend
assert.strictEqual(ctx.validateBodyCheckinInput({ waistCm: 80, weightKg: 72 }).valid, true);
assert.strictEqual(ctx.validateBodyCheckinInput({ waistCm: 15 }).valid, false);
assert.strictEqual(ctx.validateBodyCheckinInput({ neckCm: 5 }).valid, false);
const shoulderTrendState = ctx.addBodyCheckin(state, { date: today, shouldersCm: 118, calfCm: 38 }).state;
assert.strictEqual(ctx.computeCircumferenceTrend(shoulderTrendState, 10).length, 1);

assert.strictEqual(bm.round1(-0.15), -0.2);
assert.strictEqual(bm.round1(22.95), 23.0);
const backdatedTrend = bm.analyzeTrend(
    { date: "2026-10-01", createdAt: "2026-10-20T09:00:00Z", weightKg: 74.0, waistCm: 84.0 },
    { date: "2026-10-20", createdAt: "2026-10-20T10:00:00Z", weightKg: 72.5, waistCm: 82.0 }
);
assert.strictEqual(backdatedTrend.daysBetween, 19);
assert.strictEqual(backdatedTrend.recommendedIntervalMet, true);

// 12. ExerciseDemoEngine archetype resolution (159 accurate specialist archetypes across all 898 exercises + modern templates)
const demoCode = fs.readFileSync(process.argv[3], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const demoCtx = { console, Math, Date, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(demoCtx);
vm.runInContext(demoCode, demoCtx, { filename: "ExerciseDemoEngine.js" });
assert.strictEqual(Object.keys(demoCtx.ARCHETYPES).length, 159, "Expected 159 demo archetypes");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Curl", category: "strength", equipment: "dumbbell" }), "incline_dumbbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Y-Raise", category: "strength", equipment: "dumbbell" }), "lateral_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Incline Row", category: "strength", equipment: "dumbbell" }), "chest_supported_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Incline Bench Pull", category: "strength", equipment: "barbell" }), "chest_supported_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Flyes", category: "strength", equipment: "e-z curl bar" }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Press", category: "strength", equipment: "dumbbell" }), "incline_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Incline Bench Press - Medium Grip", category: "strength", equipment: "barbell" }), "incline_barbell_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Custom Machine Foo", category: "strength", primaryMuscles: ["quadriceps"] }), "squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Custom Machine Bar", category: "strength", primaryMuscles: ["hamstrings"] }), "lying_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Arm Dumbbell Row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One arm dumbell row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Single-Arm Dumbbell Row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Back Squat", category: "strength", equipment: "barbell" }), "barbell_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Front Squat (Clean Grip)", category: "strength", equipment: "barbell" }), "front_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Goblet Squat", category: "strength", equipment: "dumbbell" }), "goblet_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Squat", category: "strength", equipment: "body only" }), "squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Weighted Pull Ups", category: "strength", equipment: "other" }), "pullup_lat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Push-Ups - Close Triceps Position", category: "strength", equipment: "body only" }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Reverse Triceps Bench Press", category: "strength", equipment: "barbell" }), "close_grip_bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Front Dumbbell Raise", category: "strength", equipment: "dumbbell" }), "front_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Calf-Machine Shoulder Shrug", category: "strength", equipment: "machine" }), "shrug");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Jerk Dip Squat", category: "strength", equipment: "barbell" }), "front_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Back Flyes - With Bands", category: "strength", equipment: "bands" }), "band_pull_apart");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Band Pull Apart", category: "strength", equipment: "bands" }), "band_pull_apart");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bent-Arm Dumbbell Pullover", category: "strength", equipment: "dumbbell" }), "dumbbell_pullover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Deadlifts", category: "strength", equipment: "cable" }), "deadlift");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lying Close-Grip Barbell Triceps Extension Behind The Head", category: "strength", equipment: "barbell" }), "skull_crusher");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Dumbbell Triceps Extension", category: "strength", equipment: "dumbbell" }), "overhead_tricep_extension");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Tricep Dumbbell Kickback", category: "strength", equipment: "dumbbell" }), "tricep_kickback");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Legged Cable Kickback", category: "strength", equipment: "cable" }), "glute_kickback");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Bench Press", category: "strength", equipment: "dumbbell" }), "dumbbell_bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Arnold Dumbbell Press", category: "strength", equipment: "dumbbell" }), "arnold_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Curl", category: "strength", equipment: "barbell" }), "barbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "EZ-Bar Curl", category: "strength", equipment: "e-z curl bar" }), "barbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bent Over Two-Dumbbell Row", category: "strength", equipment: "dumbbell" }), "dumbbell_row_bent");
// Previously misclassified exercises & 96-archetype accuracy regressions
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Crunch", category: "strength", equipment: "cable", primaryMuscles: ["abdominals"] }), "cable_crunch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hurdle Hops", category: "plyometrics", equipment: "other", primaryMuscles: ["hamstrings"] }), "box_jump");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Air Bike", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "bicycle_crunch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Wind Sprints", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "leg_raise_dragon");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Leg Press", category: "strength", equipment: "machine", primaryMuscles: ["quadriceps"] }), "leg_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Leg Extensions", category: "strength", equipment: "machine", primaryMuscles: ["quadriceps"] }), "leg_extension");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lying Leg Curls", category: "strength", equipment: "machine", primaryMuscles: ["hamstrings"] }), "lying_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Seated Leg Curl", category: "strength", equipment: "machine", primaryMuscles: ["hamstrings"] }), "seated_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Ball Leg Curl", category: "strength", equipment: "exercise ball", primaryMuscles: ["hamstrings"] }), "ball_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Ball_Leg_Curl" }), "ball_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Platform Hamstring Slides", category: "strength", equipment: "other", primaryMuscles: ["hamstrings"] }), "ball_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Pec Deck Fly", category: "strength", equipment: "machine", primaryMuscles: ["chest"] }), "pec_deck_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Crossover", category: "strength", equipment: "cable", primaryMuscles: ["chest"] }), "cable_crossover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "London Bridges", category: "strength", equipment: "other", primaryMuscles: ["lats"] }), "inverted_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Incline Pushdown", category: "strength", equipment: "cable", primaryMuscles: ["lats"] }), "straight_arm_pulldown");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hamstring-SMR", category: "stretching", equipment: "foam roll", primaryMuscles: ["hamstrings"] }), "foam_roll_smr");
// Stretching / SMR / bodyweight / oblique / compound edge cases from full 898-exercise vault audit
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Tricep Side Stretch", category: "stretching", equipment: "None", primaryMuscles: ["triceps"] }), "stretch_upper_body");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lower Back Curl", category: "stretching", equipment: "body only", primaryMuscles: ["abdominals"] }), "prone_superman");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Runner's Stretch", category: "stretching", equipment: "None", primaryMuscles: ["hamstrings"] }), "mobility_stretch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Side Bridge", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "side_plank");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Body-Up", category: "strength", equipment: "body only", primaryMuscles: ["triceps"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Body Tricep Press", category: "strength", equipment: "body only", primaryMuscles: ["triceps"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Isometric Wipers", category: "strength", equipment: "body only", primaryMuscles: ["chest"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Oblique Crunches - On The Floor", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "bicycle_crunch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Alternate Heel Touchers", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "crunch_situp");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Reverse Flyes With External Rotation", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "rear_delt_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Rope Rear-Delt Rows", category: "strength", equipment: "cable", primaryMuscles: ["shoulders"] }), "face_pull");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Upright Cable Row", category: "strength", equipment: "cable", primaryMuscles: ["traps"] }), "upright_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "T-Bar Row with Handle", category: "strength", equipment: "barbell", primaryMuscles: ["middle back"] }), "row_bent");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Gironda Sternum Chins", category: "strength", equipment: "other", primaryMuscles: ["lats"] }), "chinup_supinated");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Mid Row", category: "strength", equipment: "other", primaryMuscles: ["middle back"] }), "inverted_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lying Close-Grip Barbell Triceps Press To Chin", category: "strength", equipment: "e-z curl bar", primaryMuscles: ["triceps"] }), "skull_crusher");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Decline Barbell Bench Press", category: "strength", equipment: "barbell", primaryMuscles: ["chest"] }), "decline_bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Squat with Bands", category: "powerlifting", equipment: "barbell", primaryMuscles: ["quadriceps"] }), "barbell_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Iron Cross", category: "strength", equipment: "cable", primaryMuscles: ["chest"] }), "cable_crossover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Scissors Jump", category: "plyometrics", equipment: "body only", primaryMuscles: ["quadriceps"] }), "box_jump");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Knee/Hip Raise On Parallel Bars", category: "strength", equipment: "other", primaryMuscles: ["abdominals"] }), "support_leg_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Arm Side Laterals", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "lateral_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Raise", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "front_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Bent-Over One-Arm Dumbbell Triceps Extension", category: "strength", equipment: "dumbbell", primaryMuscles: ["triceps"] }), "tricep_kickback");
// Additional biomechanical audit fixes & name-only parity checks
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cossack Squat", category: "strength", equipment: "body only", primaryMuscles: ["quadriceps"] }), "cossack_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Pull Through", category: "strength", equipment: "cable", primaryMuscles: ["glutes"] }), "kettlebell_swing");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "World's Greatest Stretch", category: "stretching", equipment: "body only", primaryMuscles: ["hamstrings"] }), "mobility_stretch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Reverse Barbell Curl", category: "strength", equipment: "barbell", primaryMuscles: ["biceps"] }), "reverse_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Machine Bicep Curl", category: "strength", equipment: "machine", primaryMuscles: ["biceps"] }), "preacher_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Barbell Triceps Extension", category: "strength", equipment: "barbell", primaryMuscles: ["triceps"] }), "skull_crusher");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Atlas Stones", category: "strongman", equipment: "other", primaryMuscles: ["lower back"] }), "olympic_clean");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Tire Flip", category: "strongman", equipment: "other", primaryMuscles: ["quadriceps"] }), "deadlift");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Dumbbell Press", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "dumbbell_shoulder_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Barbell Press Behind Neck", category: "strength", equipment: "barbell", primaryMuscles: ["shoulders"] }), "overhead_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Drag Curl", category: "strength", equipment: "barbell", primaryMuscles: ["biceps"] }), "barbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Stomach Vacuum", category: "stretching", equipment: "body only", primaryMuscles: ["abdominals"] }), "plank_hold");
// Name-only vs full-metadata parity (e.g. when called with exercise title string only)
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Alternate Heel Touchers" }), "crunch_situp");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Dumbbell Press" }), "dumbbell_shoulder_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Barbell Press Behind Neck" }), "overhead_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lower Back Curl" }), "prone_superman");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Adductor" }), "foam_roll_prone_quad");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Adductor", title: "Adductor" }), "foam_roll_prone_quad");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Adductor", category: "strength", equipment: "machine" }), "hip_adduction");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "AdductorGroin" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead Triceps" }), "stretch_upper_body");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead Triceps", title: "Overhead Triceps" }), "stretch_upper_body");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead Triceps Extension" }), "overhead_tricep_extension");
// Underscore- and slash-delimited filenames/IDs must resolve identically to spaced names
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable_Crossover" }), "cable_crossover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ id: "Cable_Crossover" }), "cable_crossover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable_Deadlifts" }), "deadlift");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Decline_Push-Up" }), "decline_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Decline_Push-Ups" }), "decline_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline_Push-Up" }), "incline_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Handstand_Push-Ups" }), "handstand_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Handstand_Push-Up" }), "handstand_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Pike_Push-Up" }), "pike_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Push_Up_to_Side_Plank" }), "side_plank");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Push-Up to Side Plank" }), "side_plank");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One_Arm_Chin-Up", primaryMuscles: ["lats"] }), "chinup_supinated");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable_Woodchopper", primaryMuscles: ["abdominals"] }), "woodchopper");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "90/90 Hamstring" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "90_90_Hamstring" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Adductor/Groin" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Adductor_Groin" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Pull-Ups / Lat Pulldown" }), "pullup_lat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Knee_Hip_Raise_On_Parallel_Bars" }), "support_leg_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead_Triceps" }), "stretch_upper_body");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hamstring_SMR" }), "foam_roll_smr");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Face Pulls", category: "shoulders" }), "face_pull");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Face_Pulls" }), "face_pull");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead Barbell Press" }), "overhead_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Rowing Intervals" }), "rowing_ergometer");
// Full 880-exercise Free Exercise DB audit regressions (full, bare, and underscore ID parity)
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Incline Shoulder Raise", category: "strength", equipment: "barbell", primaryMuscles: ["shoulders"] }), "incline_barbell_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell_Incline_Shoulder_Raise" }), "incline_barbell_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Incline Shoulder Raise", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "incline_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Smith Incline Shoulder Raise", category: "strength", equipment: "barbell", primaryMuscles: ["shoulders"] }), "incline_barbell_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Shoulder Raise" }), "stretch_upper_body");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Fan Bike", category: "cardio", equipment: "machine", primaryMuscles: ["quadriceps"] }), "stationary_bike");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Fan_Bike" }), "stationary_bike");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Jumping_Jacks" }), "cardio_run_cycle");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Shadow_Boxing" }), "cardio_run_cycle");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hip_Circles_prone" }), "stretch_floor_spine");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hip Circles (prone)" }), "stretch_floor_spine");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Kettlebell_Halo" }), "dumbbell_shoulder_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Kettlebell Halo", equipment: "kettlebells", primaryMuscles: ["shoulders"] }), "dumbbell_shoulder_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Band Good Morning (Pull Through)", equipment: "bands", primaryMuscles: ["hamstrings"] }), "good_morning");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Band_Good_Morning_Pull_Through" }), "good_morning");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Single-Leg High Box Squat" }), "step_up");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One Leg Barbell Squat", equipment: "barbell", primaryMuscles: ["quadriceps"] }), "bulgarian_split_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Calf Raise On A Dumbbell", equipment: "dumbbell", primaryMuscles: ["calves"] }), "single_leg_calf_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Iron Crosses (stretch)" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Toe Touches" }), "stretch_hamstring_fold");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Scapular Pull-Up" }), "dead_hang");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Flutter Kicks" }), "lying_leg_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Flutter Kicks", primaryMuscles: ["glutes"] }), "lying_leg_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Windmills" }), "stretch_supine_floor");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Kettlebell Windmill", equipment: "kettlebells" }), "side_bend");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Looking At Ceiling" }), "stretch_seated_hip");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Burpee Push-Up" }), "burpee_climber");
// Static Cues 24-frame sheetPhase alignment for alternating cyclic vs standard archetypes
const rtCues = demoCtx.buildStepPins({ name: "Russian Twist" }, ["Lean back braced", "Rotate side to side", "Switch sides calmly"]).pins;
assert.strictEqual(rtCues[1].sheetPhase, 0.25, "Alternating cyclic peak step should land on phase 0.25 (frame 6)");
assert.strictEqual(rtCues[2].sheetPhase, 0.75, "Alternating cyclic switch-sides step should land on phase 0.75 (frame 18)");

// 12b. Drag-to-reorder engine semantics (single, multi-selected block, boundaries & no-op)
let rState = ctx.applyRoutineTemplate(ctx.createEmptyState(), today, "push", true);
const rIds = rState.days[today].exercises.map(e => e.id);
assert.ok(rIds.length === 4, "Push template expected 4 exercises for reorder tests");
// Move index 0 to index 2 (after original index 2 -> pre-removal slot 3)
const rDown = ctx.reorderExercises(rState, today, [rIds[0]], 3);
assert.strictEqual(rDown.moved, true);
assert.strictEqual(JSON.stringify(rDown.state.days[today].exercises.map(e => e.id)), JSON.stringify([rIds[1], rIds[2], rIds[0], rIds[3]]));
// Move index 3 up to index 0 via reorderExercise
const rUp = ctx.reorderExercise(rState, today, rIds[3], 0);
assert.strictEqual(JSON.stringify(rUp.days[today].exercises.map(e => e.id)), JSON.stringify([rIds[3], rIds[0], rIds[1], rIds[2]]));
// Move multi-selected [0, 2] as a block to end (slot 4), preserving relative order
const rMulti = ctx.reorderExercises(rState, today, [rIds[2], rIds[0]], 4);
assert.strictEqual(rMulti.moved, true);
assert.strictEqual(JSON.stringify(rMulti.state.days[today].exercises.map(e => e.id)), JSON.stringify([rIds[1], rIds[3], rIds[0], rIds[2]]));
// No-op drops (slot 1 or slot 2 for item 1, empty ids, out-of-bounds clamp) must report moved=false
assert.strictEqual(ctx.reorderExercises(rState, today, [rIds[1]], 1).moved, false);
assert.strictEqual(ctx.reorderExercises(rState, today, [rIds[1]], 2).moved, false);
assert.strictEqual(ctx.reorderExercises(rState, today, [], 2).moved, false);
assert.strictEqual(ctx.reorderExercises(rState, today, rIds, 0).moved, false);

// 13. BodyMannequin3DEngine male hip hiding + zero overlapping measurement pills
const manCode = fs.readFileSync(process.argv[4], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const manCtx = { console, Math, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(manCtx);
vm.runInContext(manCode, manCtx, { filename: "BodyMannequin3DEngine.js" });
const noop = () => {};
const mockGrad = () => ({ addColorStop: noop });
const mockCanvasCtx = {
    save: noop, restore: noop, clearRect: noop, beginPath: noop, closePath: noop, clip: noop,
    moveTo: noop, lineTo: noop, quadraticCurveTo: noop, bezierCurveTo: noop, arc: noop, ellipse: noop, roundedRect: noop,
    rect: noop, fillRect: noop, fill: noop, stroke: noop, setLineDash: noop, fillText: noop,
    measureText: () => ({ width: 40 }),
    createLinearGradient: mockGrad, createRadialGradient: mockGrad,
    fillStyle: "", strokeStyle: "", lineWidth: 1, lineCap: "round", lineJoin: "round", font: "", textAlign: "left", textBaseline: "top"
};
const manRes = manCtx.paintMannequin(mockCanvasCtx, 320, 252, {
    mode: "body",
    gender: "male",
    chipTopInsetLeft: 46,
    chipTopInsetRight: 46,
    measurements: { neckCm: 38, shouldersCm: 118, chestCm: 100, waistCm: 80, armCm: 35, thighCm: 56, calfCm: 38 }
});
assert.ok(!manRes.ringZones.some(r => r.zone === "hipCm"), "Hip pill should stay hidden for Male without hipCm");
assert.ok(manRes.ringZones.some(r => r.zone === "waistCm"), "Waist chip missing on mannequin in body mode");
for (const rz of manRes.ringZones) {
    assert.ok(rz.x >= 0 && rz.x + rz.w <= 320, `Chip out of canvas bounds: ${JSON.stringify(rz)}`);
    assert.ok(rz.y >= 46 && rz.y + rz.h <= 252, `Chip violated top/bottom inset bounds: ${JSON.stringify(rz)}`);
}
for (const sideCheck of [rz => rz.x < 160, rz => rz.x >= 160]) {
    const col = manRes.ringZones.filter(sideCheck).sort((a, b) => a.y - b.y);
    for (let i = 1; i < col.length; i++) {
        assert.ok(col[i].y >= col[i - 1].y + col[i - 1].h, `Overlapping pills on mannequin side: ${JSON.stringify(col[i-1])} vs ${JSON.stringify(col[i])}`);
    }
}

// 13b. BodyMannequin3DEngine turntable overlay + hitTestCanvas
const synData = {
    version: 1,
    gender: "male",
    frameCount: 2,
    degPerFrame: 180,
    yawSign: 1,
    imageSize: [360, 720],
    ortho: { pxPerM: 360, cxPx: 180, groundYPx: 680 },
    frames: [
        { muscles: { chest: [[[140, 180], [220, 180], [220, 230], [140, 230]]] } },
        { muscles: { lats: [[[135, 190], [225, 190], [225, 250], [135, 250]]] } }
    ],
    rings: {
        neckCm: [[0.06, 0, 1.52], [0, -0.06, 1.52], [-0.06, 0, 1.52], [0, 0.06, 1.52]],
        waistCm: [[0.14, 0, 1.04], [0, -0.11, 1.04], [-0.14, 0, 1.04], [0, 0.11, 1.04]],
        hipCm: [[0.17, 0, 0.88], [0, -0.12, 0.88], [-0.17, 0, 0.88], [0, 0.12, 0.88]]
    }
};
const turnBodyRes = manCtx.paintTurntableOverlay(mockCanvasCtx, 320, 320, {
    mode: "body",
    gender: "male",
    yawDeg: 0,
    chipTopInsetLeft: 46,
    chipTopInsetRight: 46,
    data: synData,
    imageRect: { x: 80, y: 10, w: 160, h: 320 },
    measurements: { neckCm: 38, waistCm: 80 }
});
assert.ok(!turnBodyRes.ringZones.some(r => r.zone === "hipCm"), "Turntable hip pill must stay hidden for Male without hipCm");
assert.ok(turnBodyRes.ringZones.some(r => r.zone === "waistCm"), "Turntable waist chip missing in body mode");
for (const rz of turnBodyRes.ringZones) {
    assert.ok(rz.x >= 0 && rz.x + rz.w <= 320, `Turntable chip out of canvas bounds: ${JSON.stringify(rz)}`);
    assert.ok(rz.y >= 46 && rz.y + rz.h <= 320, `Turntable chip violated top/bottom inset bounds: ${JSON.stringify(rz)}`);
}
for (const sideCheck of [rz => rz.x < 160, rz => rz.x >= 160]) {
    const col = turnBodyRes.ringZones.filter(sideCheck).sort((a, b) => a.y - b.y);
    for (let i = 1; i < col.length; i++) {
        assert.ok(col[i].y >= col[i - 1].y + col[i - 1].h, `Overlapping turntable pills: ${JSON.stringify(col[i-1])} vs ${JSON.stringify(col[i])}`);
    }
}
const turnMuscleRes = manCtx.paintTurntableOverlay(mockCanvasCtx, 320, 320, {
    mode: "muscle",
    gender: "male",
    yawDeg: 0,
    data: synData,
    imageRect: { x: 80, y: 10, w: 160, h: 320 },
    primaryMuscles: ["chest"]
});
const chestHit = manCtx.hitTestCanvas(turnMuscleRes, 80 + (180 / 360) * 160, 10 + (205 / 720) * 320);
assert.strictEqual(chestHit.kind, "muscle");
assert.strictEqual(chestHit.key, "chest");

// 13b2. Muscle overlays must never stroke polygon borders (prevents misaligned idle borders)
let muscleStrokeCount = 0;
let muscleFillCount = 0;
const countCtx = Object.assign({}, mockCanvasCtx, {
    stroke: () => { muscleStrokeCount += 1; },
    fill: () => { muscleFillCount += 1; }
});
const shaderOverlayRes = manCtx.paintTurntableOverlay(countCtx, 320, 320, {
    mode: "muscle",
    gender: "male",
    yawDeg: 0,
    tintShaderActive: true,
    data: synData,
    imageRect: { x: 80, y: 10, w: 160, h: 320 },
    primaryMuscles: ["chest"],
    secondaryMuscles: ["lats"],
    selectedMuscle: "chest"
});
assert.strictEqual(muscleStrokeCount, 0, "Shader-tinted muscle overlay must draw zero 2D polygon borders");
assert.strictEqual(muscleFillCount, 0, "Shader-tinted muscle overlay must draw zero static 2D polygon fills");
assert.strictEqual(manCtx.hitTestCanvas(shaderOverlayRes, 80 + (180 / 360) * 160, 10 + (205 / 720) * 320).key, "chest");
manCtx.paintTurntableOverlay(countCtx, 320, 320, {
    mode: "muscle",
    gender: "male",
    yawDeg: 0,
    tintShaderActive: false,
    data: synData,
    imageRect: { x: 80, y: 10, w: 160, h: 320 },
    primaryMuscles: ["chest"],
    selectedMuscle: "chest"
});
assert.strictEqual(muscleStrokeCount, 0, "Software-fallback muscle overlay must also draw zero polygon borders");
assert.ok(muscleFillCount > 0, "Software-fallback muscle overlay must still fill highlighted muscles");

// 13c. Continuous leader-line anchor (<= 12 px step) & mirrored limb-ring switching
let arcCalls = [];
const trackCtx = Object.assign({}, mockCanvasCtx, {
    arc: (x, y, r) => {
        if (Math.abs(r - 2.5) < 0.05)
            arcCalls.push({ x, y });
    }
});
const fullRings = Object.assign({}, synData, {
    frameCount: 60,
    degPerFrame: 6,
    frames: Array.from({ length: 60 }, () => ({ muscles: {} })),
    rings: Object.assign({}, synData.rings, {
        armCm: [[0.24, 0.02, 1.22], [0.27, 0.0, 1.22], [0.24, -0.02, 1.22], [0.21, 0.0, 1.22]]
    })
});
const waistXs = [];
let armLeftAt0 = null;
let armLeftAt180 = null;
for (let fi = 0; fi < 60; fi++) {
    arcCalls = [];
    const r = manCtx.paintTurntableOverlay(trackCtx, 320, 320, {
        mode: "body",
        gender: "male",
        yawDeg: fi * 6,
        data: fullRings,
        imageRect: { x: 80, y: 0, w: 160, h: 320 },
        measurements: { waistCm: 80, armCm: 35 }
    });
    const waistIdx = r.ringZones.findIndex(z => z.zone === "waistCm");
    const armIdx = r.ringZones.findIndex(z => z.zone === "armCm");
    assert.ok(waistIdx >= 0 && armIdx >= 0, "Expected waistCm and armCm ringZones");
    waistXs.push(arcCalls[waistIdx].x);
    if (fi === 0) armLeftAt0 = arcCalls[armIdx].x;
    if (fi === 30) armLeftAt180 = arcCalls[armIdx].x;
}
for (let fi = 0; fi < 60; fi++) {
    const prev = waistXs[(fi + 59) % 60];
    const diff = Math.abs(waistXs[fi] - prev);
    assert.ok(diff <= 12, `Waist leader edgePt jumped ${diff} px between frames ${(fi + 59) % 60} and ${fi}`);
}
assert.ok(armLeftAt0 < 160 && armLeftAt180 < 160, `armCm must stay anchored to chip-side limb at yaw 0 (${armLeftAt0}) and 180 (${armLeftAt180})`);

// 14. 6-Day Upper/Lower + Core Schedule Templates, Superset Zero-Rest & Real Catalog Coverage
assert.deepStrictEqual(JSON.parse(JSON.stringify(ctx.DEFAULT_WEEKLY_TEMPLATES)), {
    "1": "upper_1",
    "2": "lower_1",
    "3": "core_a",
    "4": "upper_2",
    "5": "lower_2",
    "6": "core_b",
    "0": "rest"
});
const ulcState = ctx.applyWeeklySplitPreset(ctx.createEmptyState(), "upper_lower_core", today);
assert.deepStrictEqual(JSON.parse(JSON.stringify(ulcState.weeklyTemplates)), JSON.parse(JSON.stringify(ctx.DEFAULT_WEEKLY_TEMPLATES)));
for (const rk of ["upper_1", "lower_1", "core_a", "upper_2", "lower_2", "core_b", "rest"]) {
    const tpl = ctx.ROUTINE_TEMPLATES[rk];
    assert.ok(tpl && Array.isArray(tpl.exercises) && tpl.exercises.length >= 1, `Missing routine template: ${rk}`);
}
const upper1State = ctx.applyRoutineTemplate(ctx.createEmptyState(), "2026-12-07", "upper_1", true);
const u1Day = upper1State.days["2026-12-07"];
assert.strictEqual(u1Day.exercises.length, 8);
assert.ok(u1Day.sessionNote.includes("Band Pull-Aparts"), "Upper 1 must include concise warm-up note");
const u1Curl = u1Day.exercises.find(e => e.name === "Dumbbell Bicep Curl");
assert.strictEqual(u1Curl.restSec, 0, "Superset 7A must preserve restSec === 0");
const coreBState = ctx.applyRoutineTemplate(ctx.createEmptyState(), "2026-12-12", "core_b", true);
assert.strictEqual(coreBState.days["2026-12-12"].exercises.length, 5);

const realCatalogDir = "/home/llocphann/Shared_Documents/Obsidian-Vault/20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises";
const EXPECTED_TEMPLATE_ARCHETYPES = {
    "Dips": "dip",
    "Inverted Row": "inverted_row",
    "Overhead Dumbbell Press": "dumbbell_shoulder_press",
    "One-Arm Dumbbell Row": "one_arm_dumbbell_row",
    "Lateral Raise": "lateral_raise",
    "Supinated Band Pull-Apart": "supinated_band_pull_apart",
    "Dumbbell Bicep Curl": "bicep_curl",
    "Band Triceps Pushdown / Overhead DB Ext": "tricep_pushdown",
    "Bulgarian Split Squat": "bulgarian_split_squat",
    "Dumbbell Romanian Deadlift": "dumbbell_rdl",
    "Goblet Squat": "goblet_squat",
    "Single-Leg Glute Bridge": "single_leg_glute_bridge",
    "Single-Leg Standing Calf Raise": "single_leg_calf_raise",
    "Support Straight-Leg Raise": "support_leg_raise",
    "Plank Dumbbell Pull-Through": "plank_pull_through",
    "Side Plank": "side_plank",
    "Dumbbell Dead Bug": "dumbbell_dead_bug",
    "Jump Rope Intervals": "jump_rope",
    "Deficit Push-Up": "deficit_parallettes_pushup",
    "Supinated Inverted Row": "supinated_inverted_row",
    "Pike Push-Up": "pike_pushup",
    "Band Straight-Arm Pulldown / DB Pullover": "straight_arm_pulldown",
    "Bent-Over Rear Delt Fly": "rear_delt_fly",
    "Dumbbell Hammer Curl": "hammer_curl",
    "Close-Grip Parallettes Push-Up": "close_grip_parallettes_pushup",
    "B-Stance / Single-Leg DB RDL": "single_leg_rdl",
    "Reverse Lunge": "reverse_lunge",
    "Heel-Elevated Goblet Squat / Assisted Sissy Squat": "goblet_squat",
    "Band Leg Curl / Hamstring Walkout": "band_leg_curl",
    "Single-Leg Calf Raise": "single_leg_calf_raise",
    "Band Crunch / Weighted Crunch": "cable_crunch",
    "Tuck L-Sit / Full L-Sit Hold": "l_sit",
    "Hollow Body Hold": "hollow_body_hold",
    "Suitcase Carry / Static Hold": "suitcase_carry",
    "Band Woodchopper": "woodchopper",
    "Jump Rope Steady": "jump_rope",
    "Light Walk (Optional)": "light_walk"
};
const vaultLib = fs.existsSync(realCatalogDir)
    ? fs.readdirSync(realCatalogDir)
        .filter(f => f.endsWith(".md"))
        .map(f => ({ title: f.replace(/\.md$/, "").replace(/_/g, " "), relPath: f }))
    : [
        { title: "Pull Through", relPath: "Pull_Through.md", equipment: "cable", muscleGroup: ["glutes"] },
        { title: "Push Up to Side Plank", relPath: "Push_Up_to_Side_Plank.md", equipment: "body only", muscleGroup: ["chest"] },
        { title: "Side Bridge", relPath: "Side_Bridge.md", equipment: "body only", muscleGroup: ["abdominals"] },
        { title: "Dead Bug", relPath: "Dead_Bug.md", equipment: "body only", muscleGroup: ["abdominals"] },
        { title: "Knee/Hip Raise On Parallel Bars", relPath: "Knee_Hip_Raise_On_Parallel_Bars.md", equipment: "other", muscleGroup: ["abdominals"] },
        { title: "Cable Rear Delt Fly", relPath: "Cable_Rear_Delt_Fly.md", equipment: "cable", muscleGroup: ["shoulders"] },
        { title: "Reverse Flyes", relPath: "Reverse_Flyes.md", equipment: "dumbbell", muscleGroup: ["shoulders"] },
        { title: "Cable Chest Press", relPath: "Cable_Chest_Press.md", equipment: "cable", muscleGroup: ["chest"] },
        { title: "Rear Leg Raises", relPath: "Rear_Leg_Raises.md", equipment: "body only", muscleGroup: ["quadriceps"] },
        { title: "Flat Bench Lying Leg Raise", relPath: "Flat_Bench_Lying_Leg_Raise.md", equipment: "body only", muscleGroup: ["abdominals"] },
        { title: "Barbell Glute Bridge", relPath: "Barbell_Glute_Bridge.md", equipment: "barbell", muscleGroup: ["glutes"] },
        { title: "Butt Lift Bridge", relPath: "Butt_Lift_Bridge.md", equipment: "body only", muscleGroup: ["glutes"] },
        { title: "Barbell Walking Lunge", relPath: "Barbell_Walking_Lunge.md", equipment: "barbell", muscleGroup: ["quadriceps"] },
        { title: "Bodyweight Walking Lunge", relPath: "Bodyweight_Walking_Lunge.md", equipment: "body only", muscleGroup: ["quadriceps"] },
        { title: "Push-Ups - Close Triceps Position", relPath: "Push-Ups_-_Close_Triceps_Position.md", equipment: "body only", muscleGroup: ["triceps"] },
        { title: "Seated Band Hamstring Curl", relPath: "Seated_Band_Hamstring_Curl.md", equipment: "other", muscleGroup: ["hamstrings"] },
        { title: "Seated Leg Curl", relPath: "Seated_Leg_Curl.md", equipment: "machine", muscleGroup: ["hamstrings"] },
        { title: "Lying Leg Curls", relPath: "Lying_Leg_Curls.md", equipment: "machine", muscleGroup: ["hamstrings"] },
        { title: "Ball Leg Curl", relPath: "Ball_Leg_Curl.md", equipment: "exercise ball", muscleGroup: ["hamstrings"] },
        { title: "Pec Deck Fly", relPath: "Pec_Deck_Fly.md", equipment: "machine", muscleGroup: ["chest"] },
        { title: "Cable Crossover", relPath: "Cable_Crossover.md", equipment: "cable", muscleGroup: ["chest"] },
        { title: "Front Leg Raises", relPath: "Front_Leg_Raises.md", equipment: "body only", muscleGroup: ["quadriceps"] },
        { title: "Front Dumbbell Raise", relPath: "Front_Dumbbell_Raise.md", equipment: "dumbbell", muscleGroup: ["shoulders"] },
        { title: "Upright Barbell Row", relPath: "Upright_Barbell_Row.md", equipment: "barbell", muscleGroup: ["shoulders"] },
        { title: "Bent Over Barbell Row", relPath: "Bent_Over_Barbell_Row.md", equipment: "barbell", muscleGroup: ["middle back"] },
        { title: "Seated Calf Raise", relPath: "Seated_Calf_Raise.md", equipment: "machine", muscleGroup: ["calves"] },
        { title: "Standing Calf Raises", relPath: "Standing_Calf_Raises.md", equipment: "machine", muscleGroup: ["calves"] },
        { title: "Farmers Walk", relPath: "Farmers_Walk.md", equipment: "other", muscleGroup: ["forearms"] },
        { title: "Cat Stretch", relPath: "Cat_Stretch.md", equipment: "body only", muscleGroup: ["lower back"] },
        { title: "Crunches", relPath: "Crunches.md", equipment: "body only", muscleGroup: ["abdominals"] },
        { title: "Oblique Crunches - On The Floor", relPath: "Oblique_Crunches_-_On_The_Floor.md", equipment: "body only", muscleGroup: ["abdominals"] },
        { title: "Standing Dumbbell Triceps Extension", relPath: "Standing_Dumbbell_Triceps_Extension.md", equipment: "dumbbell", muscleGroup: ["triceps"] },
        { title: "Dumbbell Tricep Extension -Pronated Grip", relPath: "Dumbbell_Tricep_Extension_-Pronated_Grip.md", equipment: "dumbbell", muscleGroup: ["triceps"] },
        { title: "Nordic Hamstring Curl", relPath: "Nordic_Hamstring_Curl.md", equipment: "body only", muscleGroup: ["hamstrings"] },
        { title: "Triceps Pushdown", relPath: "Triceps_Pushdown.md", equipment: "cable", muscleGroup: ["triceps"] },
        { title: "Dumbbell Bicep Curl", relPath: "Dumbbell_Bicep_Curl.md", equipment: "dumbbell", muscleGroup: ["biceps"] },
        { title: "Dumbbell Bench Press", relPath: "Dumbbell_Bench_Press.md", equipment: "dumbbell", muscleGroup: ["chest"] },
        { title: "Barbell Bench Press - Medium Grip", relPath: "Barbell_Bench_Press_-_Medium_Grip.md", equipment: "barbell", muscleGroup: ["chest"] },
        { title: "Box Jump (Multiple Response)", relPath: "Box_Jump_(Multiple_Response).md", equipment: "other", muscleGroup: ["hamstrings"] },
        { title: "Lateral Box Jump", relPath: "Lateral_Box_Jump.md", equipment: "other", muscleGroup: ["adductors"] },
        { title: "Seated Cable Rows", relPath: "Seated_Cable_Rows.md", equipment: "cable", muscleGroup: ["middle back"] },
        { title: "Elevated Cable Rows", relPath: "Elevated_Cable_Rows.md", equipment: "cable", muscleGroup: ["middle back"] },
        { title: "Standing Dumbbell Reverse Curl", relPath: "Standing_Dumbbell_Reverse_Curl.md", equipment: "dumbbell", muscleGroup: ["biceps"] },
        { title: "Reverse Plate Curls", relPath: "Reverse_Plate_Curls.md", equipment: "other", muscleGroup: ["biceps"] },
        { title: "Incline Dumbbell Press", relPath: "Incline_Dumbbell_Press.md", equipment: "dumbbell", muscleGroup: ["chest"] },
        { title: "Hammer Grip Incline DB Bench Press", relPath: "Hammer_Grip_Incline_DB_Bench_Press.md", equipment: "dumbbell", muscleGroup: ["chest"] },
        { title: "Dead Hang", relPath: "Dead_Hang.md", equipment: "body only", muscleGroup: ["forearms"] }
    ];
// Regression checks against Nexus metadata hijacking (must NEVER map to wrong unrelated vault notes!)
assert.strictEqual(ctx.matchNexusExercise({ name: "Plank Dumbbell Pull-Through", category: "core" }, vaultLib), null, "Plank Dumbbell Pull-Through must NOT hijack onto cable Pull Through");
assert.strictEqual(ctx.matchNexusExercise({ name: "Plank Dumbell Pull Through", category: "core" }, vaultLib), null, "Typo Plank Dumbell Pull Through must NOT hijack onto cable Pull Through");
assert.strictEqual(ctx.matchNexusExercise({ name: "Dumbbell Dead Bug", category: "core" }, vaultLib), null, "Dumbbell Dead Bug must NOT hijack onto bodyweight Dead Bug");
assert.strictEqual(ctx.matchNexusExercise({ name: "Dumbell Dead Bug", category: "core" }, vaultLib), null, "Typo Dumbell Dead Bug must NOT hijack onto bodyweight Dead Bug");
assert.strictEqual(ctx.matchNexusExercise({ name: "DB Dead Bug", category: "core" }, vaultLib), null, "Abbreviated DB Dead Bug must NOT hijack onto bodyweight Dead Bug");
assert.strictEqual(ctx.matchNexusExercise({ name: "Support Straight-Leg Raise", category: "core" }, vaultLib), null, "Support Straight-Leg Raise must NOT hijack onto bent-arm Knee/Hip Raise");
// Legacy stale nexusRelPath parity: manifestly mismatched saved links must be ignored at read-time
const stalePtRel = (vaultLib.find(x => /^pull through$/i.test(x.title)) || { relPath: "Pull_Through.md" }).relPath;
assert.strictEqual(ctx.matchNexusExercise({ name: "Plank Dumbbell Pull-Through", nexusRelPath: stalePtRel }, vaultLib), null, "Stale Pull Through nexusRelPath must be ignored for Plank Dumbbell Pull-Through");
const staleSpRel = (vaultLib.find(x => /^push up to side plank$/i.test(x.title)) || { relPath: "Push_Up_to_Side_Plank.md" }).relPath;
const staleSpFixed = ctx.matchNexusExercise({ name: "Side Plank", nexusRelPath: staleSpRel }, vaultLib);
assert.ok(staleSpFixed && /side bridge/i.test(staleSpFixed.title), "Stale Push Up to Side Plank nexusRelPath must recover to Side Bridge");
const staleBugRel = (vaultLib.find(x => /^dead bug$/i.test(x.title)) || { relPath: "Dead_Bug.md" }).relPath;
assert.strictEqual(ctx.matchNexusExercise({ name: "Dumbbell Dead Bug", nexusRelPath: staleBugRel }, vaultLib), null, "Stale Dead Bug nexusRelPath must be ignored for Dumbbell Dead Bug");
// Abbreviated & plain-name Pass 3 anti-hijacking
assert.ok(!/sled/i.test(String(ctx.matchNexusExercise({ name: "Overhead DB Extension" }, vaultLib)?.title || "")), "Overhead DB Extension must NOT hijack onto Sled Overhead Triceps Extension");
assert.ok(!/kettlebell/i.test(String(ctx.matchNexusExercise({ name: "Pistol Squat" }, vaultLib)?.title || "")), "Bodyweight Pistol Squat must NOT hijack onto Kettlebell Pistol Squat");
assert.ok(!/incline/i.test(String(ctx.matchNexusExercise({ name: "Close-Grip Push-Up" }, vaultLib)?.title || "")), "Close-Grip Push-Up must NOT hijack onto Incline Push-Up Close-Grip");
assert.ok(!/weighted/i.test(String(ctx.matchNexusExercise({ name: "Assisted Sissy Squat" }, vaultLib)?.title || "")), "Assisted Sissy Squat must NOT hijack onto barbell Weighted Sissy Squat");
const sidePlankMatch = ctx.matchNexusExercise({ name: "Side Plank", category: "core" }, vaultLib);
assert.ok(sidePlankMatch && /side bridge/i.test(sidePlankMatch.title), "Side Plank must link to Side Bridge, NEVER Push Up to Side Plank");
// Round 2 Pass-3 anti-hijacking, plural/compound Nexus matching & stale-link read-time recovery
const rearDeltMatch = ctx.matchNexusExercise({ name: "Rear Delt Fly" }, vaultLib);
assert.ok(rearDeltMatch && /reverse flyes/i.test(rearDeltMatch.title), `Rear Delt Fly must match Reverse Flyes, got ${rearDeltMatch && rearDeltMatch.title}`);
assert.strictEqual(ctx.matchNexusExercise({ name: "Chest Press" }, vaultLib), null, "Plain Chest Press must NOT hijack onto Cable Chest Press");
const legRaiseMatch = ctx.matchNexusExercise({ name: "Leg Raise" }, vaultLib);
assert.ok(legRaiseMatch && /flat bench lying leg raise/i.test(legRaiseMatch.title), `Leg Raise must match Flat Bench Lying Leg Raise (not Rear Leg Raises), got ${legRaiseMatch && legRaiseMatch.title}`);
assert.strictEqual(ctx.matchNexusExercise({ name: "Band Hamstring Curl" }, vaultLib), null, "Band Hamstring Curl must NOT hijack onto Seated Band Hamstring Curl");
const gluteBridgeMatch = ctx.matchNexusExercise({ name: "Glute Bridge" }, vaultLib);
assert.ok(gluteBridgeMatch && !/barbell/i.test(gluteBridgeMatch.title), `Plain Glute Bridge must NOT hijack onto Barbell Glute Bridge, got ${gluteBridgeMatch && gluteBridgeMatch.title}`);
const walkLungeMatch = ctx.matchNexusExercise({ name: "Walking Lunge" }, vaultLib);
assert.ok(walkLungeMatch && /bodyweight walking lunge/i.test(walkLungeMatch.title), `Plain Walking Lunge must match Bodyweight Walking Lunge, got ${walkLungeMatch && walkLungeMatch.title}`);
const cgPushupMatch = ctx.matchNexusExercise({ name: "Close Grip Pushup" }, vaultLib);
assert.ok(cgPushupMatch && /close triceps position/i.test(cgPushupMatch.title), `Close Grip Pushup must match Push-Ups - Close Triceps Position, got ${cgPushupMatch && cgPushupMatch.title}`);
const pecFlyMatch = ctx.matchNexusExercise({ name: "Pec Fly" }, vaultLib);
assert.ok(pecFlyMatch && /pec deck fly/i.test(pecFlyMatch.title), `Pec Fly must match Pec Deck Fly, got ${pecFlyMatch && pecFlyMatch.title}`);
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Pec Fly" }), "pec_deck_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Pec Fly" }), "chest_fly");
const frontRaiseMatch = ctx.matchNexusExercise({ name: "Front Raise" }, vaultLib);
assert.ok(frontRaiseMatch && !/leg/i.test(frontRaiseMatch.title), `Front Raise must NOT hijack onto Front Leg Raises, got ${frontRaiseMatch && frontRaiseMatch.title}`);
const bbRowMatch = ctx.matchNexusExercise({ name: "Barbell Row" }, vaultLib);
assert.ok(bbRowMatch && /bent over barbell row/i.test(bbRowMatch.title), `Barbell Row must match Bent Over Barbell Row (not Upright), got ${bbRowMatch && bbRowMatch.title}`);
const cableFlyMatch = ctx.matchNexusExercise({ name: "Cable Fly" }, vaultLib);
assert.ok(cableFlyMatch && /cable crossover/i.test(cableFlyMatch.title), `Cable Fly must match Cable Crossover (not Cable Rear Delt Fly), got ${cableFlyMatch && cableFlyMatch.title}`);
const legCurlMatch = ctx.matchNexusExercise({ name: "Leg Curl" }, vaultLib);
assert.ok(legCurlMatch && /lying leg curls/i.test(legCurlMatch.title), `Leg Curl must match Lying Leg Curls (not Ball Leg Curl), got ${legCurlMatch && legCurlMatch.title}`);
const calfRaiseMatch = ctx.matchNexusExercise({ name: "Calf Raise" }, vaultLib);
assert.ok(calfRaiseMatch && /standing calf raises/i.test(calfRaiseMatch.title), `Calf Raise must match Standing Calf Raises (not Seated), got ${calfRaiseMatch && calfRaiseMatch.title}`);
// Stale pre-patch nexusRelPath recovery for newly guarded hijacks
const staleRdRel = (vaultLib.find(x => /^cable rear delt fly$/i.test(x.title)) || { relPath: "Cable_Rear_Delt_Fly.md" }).relPath;
assert.ok(/reverse flyes/i.test(String(ctx.matchNexusExercise({ name: "Rear Delt Fly", nexusRelPath: staleRdRel }, vaultLib)?.title || "")));
const staleCpRel = (vaultLib.find(x => /^cable chest press$/i.test(x.title)) || { relPath: "Cable_Chest_Press.md" }).relPath;
assert.strictEqual(ctx.matchNexusExercise({ name: "Chest Press", nexusRelPath: staleCpRel }, vaultLib), null);
const staleLrRel = (vaultLib.find(x => /^rear leg raises$/i.test(x.title)) || { relPath: "Rear_Leg_Raises.md" }).relPath;
assert.ok(/flat bench lying leg raise/i.test(String(ctx.matchNexusExercise({ name: "Leg Raise", nexusRelPath: staleLrRel }, vaultLib)?.title || "")));
const staleBhcRel = (vaultLib.find(x => /^seated band hamstring curl$/i.test(x.title)) || { relPath: "Seated_Band_Hamstring_Curl.md" }).relPath;
assert.strictEqual(ctx.matchNexusExercise({ name: "Band Hamstring Curl", nexusRelPath: staleBhcRel }, vaultLib), null);
const staleGbRel = (vaultLib.find(x => /^barbell glute bridge$/i.test(x.title)) || { relPath: "Barbell_Glute_Bridge.md" }).relPath;
assert.ok(!/barbell/i.test(String(ctx.matchNexusExercise({ name: "Glute Bridge", nexusRelPath: staleGbRel }, vaultLib)?.title || "")));
// Round 2 plural, spaced/unspaced compound, hamstring-curl vs stretch, and typo regressions in ExerciseDemoEngine
const round2DemoCases = [
    ["Hip Thrusts", "hip_thrust"],
    ["Glute Bridges", "glute_bridge"],
    ["Single Leg Glute Bridges", "single_leg_glute_bridge"],
    ["Glute Kickbacks", "glute_kickback"],
    ["Goblet Squats", "goblet_squat"],
    ["Leg Raise", "lying_leg_raise"],
    ["Leg Raises", "lying_leg_raise"],
    ["Legraise", "lying_leg_raise"],
    ["Seated Hamstring Curl", "seated_leg_curl"],
    ["Seated Hamstring Curls", "seated_leg_curl"],
    ["Lying Hamstring Curl", "lying_leg_curl"],
    ["Lying Hamstring Curls", "lying_leg_curl"],
    ["Band Hamstring Curl", "band_leg_curl"],
    ["Band Hamstring Curls", "band_leg_curl"],
    ["Seated Biceps Curl", "incline_dumbbell_curl"],
    ["Lying Glute Bridge", "glute_bridge"],
    ["Lying Prone Leg Curl", "lying_leg_curl"],
    ["Straight Arm Pull Down", "straight_arm_pulldown"],
    ["Straight Arm Pull Downs", "straight_arm_pulldown"],
    ["Straight Arm Cable Pulldown", "straight_arm_pulldown"],
    ["Band Pull Aparts", "band_pull_apart"],
    ["Band Pullaparts", "band_pull_apart"],
    ["Plank Pullthrough", "plank_pull_through"],
    ["Plank Dumbell Pullthroughs", "plank_pull_through"],
    ["Tricep Push Down", "tricep_pushdown"],
    ["Cable Push Downs", "tricep_pushdown"],
    ["Dumbbell Pull Over", "dumbbell_pullover"],
    ["Stepups", "step_up"],
    ["Wood Chops", "woodchopper"],
    ["Farmers Carry", "farmers_walk"],
    ["Farmer's Carry", "farmers_walk"],
    ["Farmers' Walk", "farmers_walk"],
    ["Farmers Walks", "farmers_walk"],
    ["Suitcase Carries", "suitcase_carry"],
    ["Deadbug", "dead_bug_bird_dog"],
    ["Dumbbell Deadbug", "dumbbell_dead_bug"],
    ["Dumbell Deadbug", "dumbbell_dead_bug"],
    ["Sideplank", "side_plank"],
    ["Side Planks", "side_plank"],
    ["Birddog", "bird_dog"],
    ["Hollowbody Hold", "hollow_body_hold"],
    ["Hollowbody", "hollow_body_hold"],
    ["Cat Cow", "stretch_floor_spine"],
    ["Cat Cow Stretch", "stretch_floor_spine"],
    ["Barbel Squat", "barbell_squat"],
    ["Barbel Curl", "barbell_curl"],
    ["Kettlebel Swing", "kettlebell_swing"],
    ["Paralletes Pushup", "deficit_parallettes_pushup"],
    ["Cossack Squats", "cossack_squat"],
    ["Box Jumps", "box_jump"],
    ["Dragon Flags", "dragon_flag"],
    ["Ab Rollouts", "ab_wheel"],
    ["Power Cleans", "olympic_clean"],
    ["Power Snatches", "olympic_snatch"],
    ["RDLs", "hinge_rdl"],
    ["Dumbbell RDLs", "dumbbell_rdl"],
    ["Upright Rows", "upright_row"],
    ["Med Ball Slams", "med_ball_slam"],
    ["Foam Rolling", "foam_roll_smr"],
    // Round 2 review adversarial fixes: bench-core exclusions, band/ball/bare hamstring curls, tricep pulldown, machine presses/flies, plurals/compounds/typos
    ["Decline Bench Crunch", "crunch_situp"],
    ["Decline Bench Sit-Ups", "crunch_situp"],
    ["Incline Bench Sit Up", "crunch_situp"],
    ["Decline Bench Russian Twist", "russian_twist"],
    ["Lying Band Leg Curl", "band_leg_curl"],
    ["Prone Band Hamstring Curl", "band_leg_curl"],
    ["Ball Hamstring Curl", "ball_leg_curl"],
    ["Swiss Ball Hamstring Curl", "ball_leg_curl"],
    ["Machine Hamstring Curl", "lying_leg_curl"],
    ["Hamstring Curl", "lying_leg_curl"],
    ["Hamstring Curls", "lying_leg_curl"],
    ["Tricep Pulldown", "tricep_pushdown"],
    ["Triceps Pulldown", "tricep_pushdown"],
    ["Cable Tricep Pulldown", "tricep_pushdown"],
    ["Machine Chest Press", "cable_chest_press"],
    ["Seated Machine Chest Press", "cable_chest_press"],
    ["Seated Chest Press", "cable_chest_press"],
    ["Machine Chest Fly", "pec_deck_fly"],
    ["Seated Chest Fly", "pec_deck_fly"],
    ["Machine Rear Delt Fly", "reverse_pec_deck"],
    ["Rear Delt Machine", "reverse_pec_deck"],
    ["Seal Rows", "chest_supported_row"],
    ["Deadhang", "dead_hang"],
    ["Deadhangs", "dead_hang"],
    ["Toes To Bars", "leg_raise_dragon"],
    ["Battle Ropes", "med_ball_slam"],
    ["Supermen", "prone_superman"],
    ["Calf Stretch", "standing_calf_wall_stretch"],
    ["Wall Slides", "stretch_upper_body"],
    ["Scapular Wall Slides", "stretch_upper_body"],
    ["Bicept Curl", "bicep_curl"],
    ["Tricept Pushdown", "tricep_pushdown"]
];
for (const [exTitle, expectedDemoArch] of round2DemoCases) {
    assert.strictEqual(
        demoCtx.resolveArchetypeKey({ name: exTitle }),
        expectedDemoArch,
        `Round 2 ExerciseDemoEngine mismatch for "${exTitle}": expected ${expectedDemoArch}, got ${demoCtx.resolveArchetypeKey({ name: exTitle })}`
    );
}
// Separate equipment-field routing & equipment-aware matchNexusExercise parity
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Leg Curl", equipment: "Band" }), "band_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hamstring Curl", equipment: "Resistance Band" }), "band_leg_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Chest Fly", equipment: "Machine" }), "pec_deck_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Chest Press", equipment: "Cable" }), "cable_chest_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Chest Press", equipment: "Machine" }), "cable_chest_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Push-Up", equipment: "Low parallettes" }), "deficit_parallettes_pushup");
assert.strictEqual(ctx.matchNexusExercise({ name: "Leg Curl", equipment: "Band" }, vaultLib), null, "Band Leg Curl via equipment must NOT match machine Lying Leg Curls");
assert.strictEqual(ctx.matchNexusExercise({ name: "Dead Bug", equipment: "Dumbbell + Mat" }, vaultLib), null, "Dumbbell Dead Bug via equipment must NOT match bodyweight Dead Bug");
const dbBenchViaEquip = ctx.matchNexusExercise({ name: "Bench Press", equipment: "Dumbbell" }, vaultLib);
assert.ok(dbBenchViaEquip && /dumbbell bench press/i.test(dbBenchViaEquip.title), `Bench Press with Dumbbell equipment must match Dumbbell Bench Press, got ${dbBenchViaEquip && dbBenchViaEquip.title}`);
// Additional Pass-3 anti-hijacks, tricep/bicep symmetry & stale-link recovery
assert.ok(/crunches/i.test(String(ctx.matchNexusExercise({ name: "Floor Crunch" }, vaultLib)?.title || "")) && !/oblique/i.test(String(ctx.matchNexusExercise({ name: "Floor Crunch" }, vaultLib)?.title || "")), "Floor Crunch must match Crunches, never Oblique Crunches");
assert.ok(/standing dumbbell triceps extension/i.test(String(ctx.matchNexusExercise({ name: "Dumbbell Tricep Extension" }, vaultLib)?.title || "")), "Dumbbell Tricep Extension must match Standing Dumbbell Triceps Extension, never Pronated Grip skullcrusher");
assert.ok(/lying leg curls/i.test(String(ctx.matchNexusExercise({ name: "Hamstring Curl" }, vaultLib)?.title || "")), "Bare Hamstring Curl must match Lying Leg Curls, never Nordic Hamstring Curl");
assert.ok(!/lateral/i.test(String(ctx.matchNexusExercise({ name: "Box Jump" }, vaultLib)?.title || "")), "Bare Box Jump must NOT hijack onto Lateral Box Jump");
assert.ok(/seated cable rows/i.test(String(ctx.matchNexusExercise({ name: "Cable Row" }, vaultLib)?.title || "")), "Cable Row must match Seated Cable Rows, not Elevated Cable Rows");
assert.ok(/standing dumbbell reverse curl/i.test(String(ctx.matchNexusExercise({ name: "Reverse Curl" }, vaultLib)?.title || "")), "Reverse Curl must match Standing Dumbbell Reverse Curl, not Reverse Plate Curls");
assert.ok(/incline dumbbell press/i.test(String(ctx.matchNexusExercise({ name: "Incline Dumbbell Bench Press" }, vaultLib)?.title || "")), "Incline Dumbbell Bench Press must match Incline Dumbbell Press, not Hammer Grip");
assert.ok(/triceps pushdown/i.test(String(ctx.matchNexusExercise({ name: "Tricep Pushdown" }, vaultLib)?.title || "")), "Singular Tricep Pushdown must match Triceps Pushdown");
assert.ok(/triceps pushdown/i.test(String(ctx.matchNexusExercise({ name: "Cable Tricep Pushdown" }, vaultLib)?.title || "")), "Singular Cable Tricep Pushdown must match Triceps Pushdown");
assert.ok(/dumbbell bicep curl/i.test(String(ctx.matchNexusExercise({ name: "Dumbbell Biceps Curl" }, vaultLib)?.title || "")), "Plural Dumbbell Biceps Curl must match Dumbbell Bicep Curl");
assert.ok(/dumbbell bicep curl/i.test(String(ctx.matchNexusExercise({ name: "Biceps Curl" }, vaultLib)?.title || "")), "Plural Biceps Curl must match Dumbbell Bicep Curl");
assert.strictEqual(ctx.isLinkedNexusNoteCompatible("Floor Crunch", "Oblique Crunches - On The Floor"), false);
assert.strictEqual(ctx.isLinkedNexusNoteCompatible("Dumbbell Tricep Extension", "Dumbbell Tricep Extension -Pronated Grip"), false);
assert.strictEqual(ctx.isLinkedNexusNoteCompatible("Hamstring Curl", "Nordic Hamstring Curl"), false);
assert.strictEqual(ctx.isLinkedNexusNoteCompatible("Dumbbell Bench Press", "Barbell Bench Press - Medium Grip"), false);
// inferCategoryFromName accuracy for modern/core/shoulder/arm/leg/mobility exercises
for (const [cName, cExp] of [
    ["Dumbbell Dead Bug", "core"], ["Bird Dog", "core"], ["Hollow Body Hold", "core"],
    ["Hanging Leg Raise", "core"], ["Support Straight-Leg Raise", "core"], ["L-Sit", "core"],
    ["Pike Push-Up", "shoulders"], ["Handstand Push-Up", "shoulders"], ["Rear Delt Fly", "shoulders"],
    ["Overhead Tricep Extension", "arms"], ["Bench Dip", "arms"], ["Kettlebell Swing", "legs"],
    ["Dead Hang", "back"], ["Cat Cow", "mobility"]
]) {
    assert.strictEqual(ctx.inferCategoryFromName(cName), cExp, `inferCategoryFromName("${cName}") expected ${cExp}, got ${ctx.inferCategoryFromName(cName)}`);
}
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Plank Dumbell Pull Through", category: "core" }), "plank_pull_through");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbell Dead Bug", category: "core" }), "dumbbell_dead_bug");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dead Bug", category: "core", equipment: "body only" }), "dead_bug_bird_dog");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Close-Grip Paralletes Push-Up", category: "arms" }), "close_grip_parallettes_pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Exercise Ball Pull-In", category: "strength", equipment: "exercise ball", primaryMuscles: ["abdominals"] }), "burpee_climber");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Hollow Hold" }), "hollow_body_hold");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Overhead DB Ext" }), "overhead_tricep_extension");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "OHP" }), "overhead_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "DB OHP" }), "dumbbell_shoulder_press");
// Search catalog: history builtin fallback, stale nexusRelPath filtering, and typo/compact/plural query folding
let histSearchState = ctx.createEmptyState();
histSearchState = ctx.addExercise(histSearchState, "2026-12-08", {
    name: "Single-Leg Standing Calf Raise", category: "legs", sets: 4, reps: "15"
});
histSearchState = ctx.addExercise(histSearchState, "2026-12-08", {
    name: "Band Leg Curl", category: "legs", sets: 3, reps: "15", nexusRelPath: staleBhcRel
});
histSearchState = ctx.addExercise(histSearchState, "2026-12-08", {
    name: "Plank Dumbbell Pull-Through", category: "core", sets: 3, reps: "12", nexusRelPath: stalePtRel
});
const histCalfHit = ctx.searchExercisesCatalog("Single-Leg Standing Calf Raise", vaultLib, histSearchState, 5)[0];
assert.ok(histCalfHit && histCalfHit.source === "history" && histCalfHit.primaryMuscles.includes("calves") && !histCalfHit.primaryMuscles.includes("quadriceps"),
    `History item Single-Leg Standing Calf Raise must use builtin calves metadata, got ${JSON.stringify(histCalfHit)}`);
const histBandCurlHit = ctx.searchExercisesCatalog("Band Leg Curl", vaultLib, histSearchState, 5).find(x => x.title === "Band Leg Curl");
assert.ok(histBandCurlHit && histBandCurlHit.source === "history" && histBandCurlHit.primaryMuscles.includes("hamstrings") && histBandCurlHit.relPath === "",
    `History item Band Leg Curl must use builtin hamstrings metadata and drop stale Seated relPath, got ${JSON.stringify(histBandCurlHit)}`);
const histPlankTypoHit = ctx.searchExercisesCatalog("Plank Dumbell Pull Through", vaultLib, histSearchState, 5)[0];
assert.ok(histPlankTypoHit && histPlankTypoHit.title === "Plank Dumbbell Pull-Through" && histPlankTypoHit.relPath === "",
    `Typo search "Plank Dumbell Pull Through" must find history entry with stale Pull_Through relPath stripped, got ${JSON.stringify(histPlankTypoHit)}`);
const nexusPullThroughHit = ctx.searchExercisesCatalog("Pull Through", vaultLib, histSearchState, 5).find(x => x.title === "Pull Through");
assert.ok(nexusPullThroughHit && nexusPullThroughHit.usedRecently === false,
    "Stale Pull_Through nexusRelPath on Plank Dumbbell Pull-Through must NOT mark Pull Through as usedRecently");
const typoDeadBugHits = ctx.searchExercisesCatalog("Dumbell Dead Bug", vaultLib, ctx.createEmptyState(), 5);
assert.ok(typoDeadBugHits.some(x => x.title === "Dumbbell Dead Bug"), `Expected Dumbbell Dead Bug for typo query, got ${JSON.stringify(typoDeadBugHits.map(x => x.title))}`);
const compactDeadBugHits = ctx.searchExercisesCatalog("Deadbug", vaultLib, ctx.createEmptyState(), 5);
assert.ok(compactDeadBugHits.some(x => /dead bug/i.test(x.title)), `Expected Dead Bug match for "Deadbug", got ${JSON.stringify(compactDeadBugHits.map(x => x.title))}`);
const compactSidePlankHits = ctx.searchExercisesCatalog("Sideplank", vaultLib, ctx.createEmptyState(), 5);
assert.ok(compactSidePlankHits.some(x => x.title === "Side Plank"), `Expected Side Plank match for "Sideplank", got ${JSON.stringify(compactSidePlankHits.map(x => x.title))}`);
const typoParalletesHits = ctx.searchExercisesCatalog("Paralletes Pushup", vaultLib, ctx.createEmptyState(), 5);
assert.ok(typoParalletesHits.some(x => x.title === "Close-Grip Parallettes Push-Up"), `Expected Close-Grip Parallettes Push-Up for "Paralletes Pushup", got ${JSON.stringify(typoParalletesHits.map(x => x.title))}`);
// Search catalog: synonym queries, bicep/tricep symmetry, Nexus-backed history muscles & Vietnamese diacritics
const richSearchLib = [
    { title: "Standing Calf Raises", relPath: "Standing_Calf_Raises.md", equipment: "machine", muscleGroup: ["calves"] },
    { title: "Triceps Pushdown", relPath: "Triceps_Pushdown.md", equipment: "cable", muscleGroup: ["triceps"] },
    { title: "Dumbbell Bicep Curl", relPath: "Dumbbell_Bicep_Curl.md", equipment: "dumbbell", muscleGroup: ["biceps"] },
    { title: "Farmers Walk", relPath: "Farmers_Walk.md", equipment: "other", muscleGroup: ["forearms"] },
    { title: "Cat Stretch", relPath: "Cat_Stretch.md", equipment: "body only", muscleGroup: ["lower back"] },
    { title: "Lying Leg Curls", relPath: "Lying_Leg_Curls.md", equipment: "machine", muscleGroup: ["hamstrings"] },
    { title: "Seated Leg Curl", relPath: "Seated_Leg_Curl.md", equipment: "machine", muscleGroup: ["hamstrings"] },
    { title: "Reverse Flyes", relPath: "Reverse_Flyes.md", equipment: "dumbbell", muscleGroup: ["shoulders"] }
];
let richHistState = ctx.createEmptyState();
richHistState = ctx.addExercise(richHistState, "2026-12-08", { name: "Standing Calf Raise", category: "legs", sets: 4, reps: "15" });
richHistState = ctx.addExercise(richHistState, "2026-12-08", { name: "Cable Triceps Pushdown", category: "arms", sets: 3, reps: "12" });
richHistState = ctx.addExercise(richHistState, "2026-12-08", { name: "Hít đất nghiêng", category: "chest", sets: 3, reps: "15" });
const richCalfHist = ctx.searchExercisesCatalog("Standing Calf Raise", richSearchLib, richHistState, 5).find(x => x.source === "history" && x.title === "Standing Calf Raise");
assert.ok(richCalfHist && richCalfHist.primaryMuscles.includes("calves") && !richCalfHist.primaryMuscles.includes("quadriceps"), `History Standing Calf Raise must resolve calves via Nexus match, got ${JSON.stringify(richCalfHist)}`);
const richTriHist = ctx.searchExercisesCatalog("Cable Triceps Pushdown", richSearchLib, richHistState, 5).find(x => x.source === "history" && x.title === "Cable Triceps Pushdown");
assert.ok(richTriHist && richTriHist.primaryMuscles.includes("triceps") && !richTriHist.primaryMuscles.includes("biceps"), `History Cable Triceps Pushdown must resolve triceps-only via Nexus match, got ${JSON.stringify(richTriHist)}`);
assert.ok(ctx.searchExercisesCatalog("Farmers Carry", richSearchLib, richHistState, 5).some(x => /farmers walk/i.test(x.title)), "Synonym search Farmers Carry must find Farmers Walk");
assert.ok(ctx.searchExercisesCatalog("Cat Cow", richSearchLib, richHistState, 5).some(x => /cat stretch/i.test(x.title)), "Synonym search Cat Cow must find Cat Stretch");
assert.ok(ctx.searchExercisesCatalog("Lying Hamstring Curl", richSearchLib, richHistState, 5).some(x => /lying leg curls/i.test(x.title)), "Synonym search Lying Hamstring Curl must find Lying Leg Curls");
assert.ok(ctx.searchExercisesCatalog("Seated Hamstring Curl", richSearchLib, richHistState, 5).some(x => /seated leg curl/i.test(x.title)), "Synonym search Seated Hamstring Curl must find Seated Leg Curl");
assert.ok(ctx.searchExercisesCatalog("Biceps Curl", richSearchLib, richHistState, 5).some(x => /dumbbell bicep curl/i.test(x.title)), "Plural search Biceps Curl must find Dumbbell Bicep Curl");
assert.ok(ctx.searchExercisesCatalog("hit dat", richSearchLib, richHistState, 5).some(x => x.title === "Hít đất nghiêng"), "ASCII search must match Vietnamese history exercise");
// Search catalog template items must preserve accurate equipment & builtin muscles (never bogus category fallbacks)
const slCalfSearch = ctx.searchExercisesCatalog("Single-Leg Standing Calf Raise", [], ctx.createEmptyState(), 5)[0];
assert.ok(slCalfSearch && slCalfSearch.primaryMuscles.includes("calves") && !slCalfSearch.primaryMuscles.includes("quadriceps") && /dumbbell/i.test(slCalfSearch.equipment),
    "Search preset Single-Leg Standing Calf Raise must preserve calves muscle & Dumbbell equipment");
const triPushSearch = ctx.searchExercisesCatalog("Band Triceps Pushdown / Overhead DB Ext", [], ctx.createEmptyState(), 5)[0];
assert.ok(triPushSearch && triPushSearch.primaryMuscles.includes("triceps") && !triPushSearch.primaryMuscles.includes("biceps") && /band/i.test(triPushSearch.equipment),
    "Search preset Band Triceps Pushdown / Overhead DB Ext must preserve triceps-only muscles & Band equipment");
const bandCurlSearch = ctx.searchExercisesCatalog("Band Leg Curl / Hamstring Walkout", [], ctx.createEmptyState(), 5)[0];
assert.ok(bandCurlSearch && bandCurlSearch.primaryMuscles.includes("hamstrings") && !bandCurlSearch.primaryMuscles.includes("quadriceps") && /band/i.test(bandCurlSearch.equipment),
    "Search preset Band Leg Curl / Hamstring Walkout must preserve hamstrings muscle & Band equipment");
const pullThroughBuiltin = ctx.lookupBuiltinExerciseMetadata({ name: "Plank Dumbell Pull Through" });
assert.ok(pullThroughBuiltin && pullThroughBuiltin.primaryMuscles.includes("abdominals"), "Builtin metadata missing for Plank Dumbbell Pull-Through");
const dbDeadBugBuiltin = ctx.lookupBuiltinExerciseMetadata({ name: "Dumbell Dead Bug" });
assert.ok(dbDeadBugBuiltin && dbDeadBugBuiltin.primaryMuscles.includes("abdominals"), "Builtin metadata missing for Dumbbell Dead Bug");
assert.ok(ctx.lookupBuiltinExerciseMetadata({ name: "DB Dead Bug" })?.primaryMuscles.includes("abdominals"), "Builtin metadata missing for DB Dead Bug");

for (const rk of ["upper_1", "lower_1", "core_a", "upper_2", "lower_2", "core_b", "rest"]) {
    for (const ex of ctx.ROUTINE_TEMPLATES[rk].exercises) {
        const matched = ctx.matchNexusExercise(ex, vaultLib);
        const builtin = ctx.lookupBuiltinExerciseMetadata(ex);
        assert.ok(matched || builtin, `Expected real catalog match or builtin metadata for ${rk}: ${ex.name}`);
        // Simulate ExercisesTracker.resolveExerciseMetadata preserving ex.name & ex.equipment first
        const resolved = {
            name: String(ex.name || (matched && matched.title) || ""),
            category: ex.category,
            equipment: String(ex.equipment || (builtin && builtin.equipment) || (matched && matched.equipment) || ""),
            primaryMuscles: (builtin && builtin.primaryMuscles) || ctx.fallbackMusclesForCategory(ex.category)
        };
        assert.strictEqual(resolved.name, ex.name, `resolveExerciseMetadata must preserve user name for ${ex.name}`);
        const arch = demoCtx.resolveArchetypeKey(resolved);
        assert.strictEqual(arch, EXPECTED_TEMPLATE_ARCHETYPES[ex.name], `Wrong 3D demo archetype for ${rk}/${ex.name}: got ${arch}, expected ${EXPECTED_TEMPLATE_ARCHETYPES[ex.name]}`);
    }
}

// 15. Normal / Drop Set / Superset Architecture, Round-Aware Post-Set Action, Reorder/Move, Planner 0-Duplication & P0/P1 Regression Guards
assert.strictEqual(ctx.normalizeSetType("dropset"), "dropset");
assert.strictEqual(ctx.normalizeSetType("drop"), "dropset");
assert.strictEqual(ctx.normalizeSetType("drop_set"), "dropset");
assert.strictEqual(ctx.normalizeSetType("drop-set"), "dropset");
assert.strictEqual(ctx.normalizeSetType("DROP SET"), "dropset");
assert.strictEqual(ctx.normalizeSetType("normal"), "normal");
assert.strictEqual(ctx.normalizeSetType(undefined), "normal");

assert.strictEqual(ctx.suggestDropWeight(0), 0);
assert.strictEqual(ctx.suggestDropWeight(-10), 0);
assert.strictEqual(ctx.suggestDropWeight(0.5), 0.5);
assert.strictEqual(ctx.suggestDropWeight(100), 80);
assert.strictEqual(ctx.suggestDropWeight(24), 19);
assert.strictEqual(ctx.suggestDropWeight(22), 17.5);

// getSetDisplayLabel sequential numbering
const mixedEx = {
    sets: 4,
    setLogs: [
        { reps: "10", weight: 20, done: false, setType: "normal" },
        { reps: "10", weight: 16, done: false, setType: "dropset" },
        { reps: "10", weight: 20, done: false, setType: "normal" },
        { reps: "10", weight: 16, done: false, setType: "dropset" }
    ]
};
assert.strictEqual(ctx.getSetDisplayLabel(mixedEx, 0), "S1");
assert.strictEqual(ctx.getSetDisplayLabel(mixedEx, 1), "D1");
assert.strictEqual(ctx.getSetDisplayLabel(mixedEx, 2), "S2");
assert.strictEqual(ctx.getSetDisplayLabel(mixedEx, 3), "D2");
assert.strictEqual(ctx.getSetDisplayLabel({ sets: 3 }, 2), "S3");

// Composer setStyle === "dropset" materialization (multi-set & 1-set)
let dsState = ctx.createEmptyState();
dsState = ctx.addExercise(dsState, "2026-12-09", {
    name: "Lateral Raise", category: "shoulders", sets: 3, reps: "12", weight: 20, weightUnit: "kg", restSec: 60, setStyle: "dropset"
});
dsState = ctx.addExercise(dsState, "2026-12-09", {
    name: "Single Drop Finisher", category: "arms", sets: 1, reps: "15", weight: 12, weightUnit: "kg", restSec: 0, setStyle: "dropset"
});
const lrEx = dsState.days["2026-12-09"].exercises[0];
const sdEx = dsState.days["2026-12-09"].exercises[1];
assert.strictEqual(lrEx.setLogs.length, 3);
assert.strictEqual(lrEx.setLogs[0].setType, "normal");
assert.strictEqual(lrEx.setLogs[0].weight, 20);
assert.strictEqual(lrEx.setLogs[1].setType, "dropset");
assert.strictEqual(lrEx.setLogs[1].weight, 16);
assert.strictEqual(lrEx.setLogs[2].setType, "dropset");
assert.strictEqual(lrEx.setLogs[2].weight, 13);
assert.strictEqual(sdEx.setLogs.length, 1);
assert.strictEqual(sdEx.setLogs[0].setType, "dropset");
assert.strictEqual(sdEx.setLogs[0].weight, 12);
assert.strictEqual(sdEx.restSec, 0, "Explicit restSec: 0 must be preserved on addExercise");

// toggleExerciseSetType, updateExerciseSetLog (comma decimals + empty -> 0 + setType), addExerciseSet, removeExerciseSet
dsState = ctx.updateExerciseSetLog(dsState, "2026-12-09", lrEx.id, 0, { weight: "12,5", reps: "14" });
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[0].weight, 12.5);
dsState = ctx.updateExerciseSetLog(dsState, "2026-12-09", lrEx.id, 2, { weight: "" });
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[2].weight, 0, "Empty weight patch must clear to 0 kg");
dsState = ctx.toggleExerciseSetType(dsState, "2026-12-09", lrEx.id, 1);
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[1].setType, "normal");
dsState = ctx.toggleExerciseSetType(dsState, "2026-12-09", lrEx.id, 1);
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[1].setType, "dropset");
dsState = ctx.addExerciseSet(dsState, "2026-12-09", lrEx.id, "dropset", 0); // insert after index 0 (weight 12.5 -> 10)
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].sets, 4);
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[1].setType, "dropset");
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].setLogs[1].weight, 10);
dsState = ctx.removeExerciseSet(dsState, "2026-12-09", lrEx.id, 1);
assert.strictEqual(dsState.days["2026-12-09"].exercises[0].sets, 3);
// Cannot remove last remaining set
dsState = ctx.removeExerciseSet(dsState, "2026-12-09", sdEx.id, 0);
assert.strictEqual(dsState.days["2026-12-09"].exercises[1].sets, 1);

// P0-6: Bodyweight 0 kg drop set contributes 0 volume (never falls back to ex.weight!)
let bwDropState = ctx.createEmptyState();
bwDropState = ctx.addExercise(bwDropState, "2026-12-09", {
    name: "Weighted Dips", category: "chest", sets: 2, reps: "10", weight: 20, weightUnit: "kg",
    setLogs: [
        { reps: "10", weight: 20, done: true, setType: "normal" },
        { reps: "10", weight: 0, done: true, setType: "dropset" }
    ]
});
assert.strictEqual(ctx.computeDaySummary(bwDropState, "2026-12-09").volumeKg, 200,
    "Bodyweight 0 kg drop set must contribute 0 volume, not fall back to ex.weight");

// P1-8: PR ignores undone ex.weight when setLogs exists, ignores duration rep strings, and merges hyphen/space names
let prBugState = ctx.createEmptyState();
prBugState = ctx.addExercise(prBugState, "2026-12-01", {
    name: "Push-Up", category: "chest", sets: 2, reps: "10", weight: 100, weightUnit: "kg",
    setLogs: [
        { reps: "10", weight: 100, done: false, setType: "normal" },
        { reps: "10", weight: 20, done: true, setType: "normal" }
    ]
});
prBugState = ctx.addExercise(prBugState, "2026-12-02", {
    name: "Push Up", category: "chest", sets: 2, reps: "10", weight: 25, weightUnit: "kg", completed: true
});
prBugState = ctx.addExercise(prBugState, "2026-12-02", {
    name: "Suitcase Carry / Static Hold", category: "core", sets: 3, reps: "30-45s/side", weight: 24, weightUnit: "kg", durationSec: 40, completed: true
});
const prBugRes = ctx.computePersonalRecords(prBugState);
assert.strictEqual(prBugRes.length, 1, `Expected 1 merged Push-Up PR and 0 Suitcase Carry duration PRs, got ${JSON.stringify(prBugRes)}`);
assert.strictEqual(prBugRes[0].maxWeightKg, 25, "Undone 100 kg ex.weight must NOT override done 20/25 kg PR");
assert.strictEqual(ctx.exerciseVolumeKg(prBugState.days["2026-12-02"].exercises[1]), 0, "Duration reps 30-45s/side must not compute 30-rep tonnage");

// P0-7 & Legacy Repair (AGENTS.md Rule #8): completed:true + all-false setLogs repaired, unknown keys preserved, length reconciled
const legacyDesyncRaw = {
    schemaVersion: 1,
    nextSeq: 5,
    days: {
        "2026-11-01": {
            routine: "push",
            exercises: [
                {
                    id: "ex-1",
                    name: "Bench Press",
                    category: "chest",
                    sets: 3,
                    reps: "8",
                    weight: 60,
                    completed: true,
                    completedSets: 3,
                    supersetId: "ss-42",
                    setLogs: [
                        { reps: "8", weight: 60, done: false, customNote: "keep-me" },
                        { reps: "8", weight: 60, done: false },
                        { reps: "8", weight: 50, done: false, setType: "drop-set" }
                    ]
                },
                {
                    id: "ex-2",
                    name: "Row",
                    category: "back",
                    sets: 3,
                    reps: "8",
                    weight: 60,
                    supersetId: "ss-42"
                }
            ]
        }
    }
};
const repairedState = ctx.normalizeState(legacyDesyncRaw, "2026-12-10");
assert.ok(repairedState.nextSeq >= 43, "normalizeState must scan ^ss-(\\d+)$ into nextSeq, got " + repairedState.nextSeq);
const repBench = repairedState.days["2026-11-01"].exercises[0];
assert.strictEqual(repBench.setLogs.every(l => l.done === true), true, "Legacy completed:true + all-false setLogs must be repaired");
assert.strictEqual(repBench.setLogs[0].customNote, "keep-me", "Unknown keys on setLogs entries must be preserved");
assert.strictEqual(repBench.setLogs[2].setType, "dropset", "Legacy drop-set alias must normalize to dropset");
// Editing sets/weight propagates to undone normal sets & reconciles length
let propState = ctx.createEmptyState();
propState = ctx.addExercise(propState, "2026-12-09", {
    name: "DB Press", category: "chest", sets: 3, reps: "10", weight: 20,
    setLogs: [
        { reps: "10", weight: 20, done: true, setType: "normal" },
        { reps: "10", weight: 20, done: false, setType: "normal" },
        { reps: "10", weight: 16, done: false, setType: "dropset" }
    ]
});
const propId = propState.days["2026-12-09"].exercises[0].id;
propState = ctx.updateExercise(propState, "2026-12-09", propId, { weight: 24, reps: "12", sets: 4 });
const propEx = propState.days["2026-12-09"].exercises[0];
assert.strictEqual(propEx.setLogs.length, 4);
assert.strictEqual(propEx.setLogs[0].weight, 20, "Done set weight must stay preserved");
assert.strictEqual(propEx.setLogs[1].weight, 24, "Undone matching normal set weight must propagate");
assert.strictEqual(propEx.setLogs[1].reps, "12", "Undone matching normal set reps must propagate");
assert.strictEqual(propEx.setLogs[2].weight, 16, "Drop set custom weight must stay preserved");
assert.strictEqual(propEx.setLogs[3].setType, "normal", "Padded 4th set defaults to normal");

// Superset linking, unlinking, orphan cleanup, contiguous gathering, computeSupersetMeta & round-aware resolvePostSetAction
let ssState = ctx.createEmptyState();
ssState = ctx.addExercise(ssState, "2026-12-09", {
    name: "Curl", category: "arms", sets: 3, reps: "12", weight: 15, restSec: 0,
    setLogs: [
        { reps: "12", weight: 15, done: false, setType: "normal" },
        { reps: "12", weight: 12, done: false, setType: "dropset" },
        { reps: "12", weight: 15, done: false, setType: "normal" }
    ]
});
ssState = ctx.addExercise(ssState, "2026-12-09", { name: "Bench", category: "chest", sets: 3, reps: "8", weight: 60, restSec: 90 });
ssState = ctx.addExercise(ssState, "2026-12-09", { name: "Triceps", category: "arms", sets: 2, reps: "12", weight: 20, restSec: 75 });
const [cId, bId, tId] = ssState.days["2026-12-09"].exercises.map(e => e.id);
// Linking Curl + Triceps gathers them contiguously at first occurrence [Curl, Triceps, Bench]!
ssState = ctx.linkSuperset(ssState, "2026-12-09", [cId, tId]);
assert.deepStrictEqual(Array.from(ssState.days["2026-12-09"].exercises.map(e => e.id)), [cId, tId, bId]);
const ssMeta = ctx.computeSupersetMeta(ssState.days["2026-12-09"].exercises);
assert.strictEqual(ssMeta[cId].code, "A1");
assert.strictEqual(ssMeta[cId].isFirst, true);
assert.strictEqual(ssMeta[tId].code, "A2");
assert.strictEqual(ssMeta[tId].isLast, true);
assert.strictEqual(ssMeta[bId], undefined);

// Mixed Drop Set + Superset Round-Aware Flow:
// Curl S1 (idx 0) -> immediate drop D1 (idx 1), NO rest
ssState = ctx.toggleExerciseSetLog(ssState, "2026-12-09", cId, 0);
let act = ctx.resolvePostSetAction(ssState.days["2026-12-09"], cId, 0);
assert.strictEqual(act.action, "dropset");
assert.strictEqual(act.startRest, false);
assert.strictEqual(act.nextExerciseId, cId);
assert.strictEqual(act.nextSetIndex, 1);
assert.strictEqual(act.statusMessage, "Drop set next — strip weight, go immediately");

// Curl D1 (idx 1, round 1) -> Superset partner Triceps S1 (idx 0, round 1), NO rest
ssState = ctx.toggleExerciseSetLog(ssState, "2026-12-09", cId, 1);
act = ctx.resolvePostSetAction(ssState.days["2026-12-09"], cId, 1);
assert.strictEqual(act.action, "superset_next");
assert.strictEqual(act.startRest, false);
assert.strictEqual(act.nextExerciseId, tId);
assert.strictEqual(act.nextSetIndex, 0);
assert.strictEqual(act.statusMessage, "Superset A · Next: Triceps (S1)");

// Triceps S1 (idx 0, round 1) -> Round 1 complete, Rest 75s before Round 2 (highlights Curl S2 idx 2)
ssState = ctx.toggleExerciseSetLog(ssState, "2026-12-09", tId, 0);
act = ctx.resolvePostSetAction(ssState.days["2026-12-09"], tId, 0);
assert.strictEqual(act.action, "rest");
assert.strictEqual(act.startRest, true);
assert.strictEqual(act.restSec, 75);
assert.strictEqual(act.restLabel, "Superset A · Next Round");
assert.strictEqual(act.nextExerciseId, cId);
assert.strictEqual(act.nextSetIndex, 2);

// Curl S2 (idx 2, round 2) -> Partner Triceps S2 (idx 1, round 2)
ssState = ctx.toggleExerciseSetLog(ssState, "2026-12-09", cId, 2);
act = ctx.resolvePostSetAction(ssState.days["2026-12-09"], cId, 2);
assert.strictEqual(act.action, "superset_next");
assert.strictEqual(act.nextExerciseId, tId);
assert.strictEqual(act.nextSetIndex, 1);

// Triceps S2 (idx 1, round 2) -> Superset A complete!
ssState = ctx.toggleExerciseSetLog(ssState, "2026-12-09", tId, 1);
act = ctx.resolvePostSetAction(ssState.days["2026-12-09"], tId, 1);
assert.strictEqual(act.action, "complete");
assert.strictEqual(act.startRest, false);
assert.strictEqual(act.statusMessage, "Superset A complete!");

// Zero-rest superset strictly respects restSec === 0 on round end
let zeroSs = ctx.createEmptyState();
zeroSs = ctx.addExercise(zeroSs, "2026-12-09", { name: "A", category: "arms", sets: 2, reps: "10", restSec: 0 });
zeroSs = ctx.addExercise(zeroSs, "2026-12-09", { name: "B", category: "arms", sets: 2, reps: "10", restSec: 0 });
const [za, zb] = zeroSs.days["2026-12-09"].exercises.map(e => e.id);
zeroSs = ctx.linkSuperset(zeroSs, "2026-12-09", [za, zb]);
zeroSs = ctx.toggleExerciseSetLog(zeroSs, "2026-12-09", za, 0);
zeroSs = ctx.toggleExerciseSetLog(zeroSs, "2026-12-09", zb, 0);
const zeroAct = ctx.resolvePostSetAction(zeroSs.days["2026-12-09"], zb, 0);
assert.strictEqual(zeroAct.startRest, false, "0s superset must never start rest timer");
assert.strictEqual(zeroAct.restSec, 0);

// Drag-to-reorder & moveExercise with Supersets
let mvState = ctx.createEmptyState();
mvState = ctx.addExercise(mvState, "2026-12-09", { name: "Top", category: "chest", sets: 3, reps: "8" });
mvState = ctx.addExercise(mvState, "2026-12-09", { name: "G1", category: "arms", sets: 3, reps: "12" });
mvState = ctx.addExercise(mvState, "2026-12-09", { name: "G2", category: "arms", sets: 3, reps: "12" });
mvState = ctx.addExercise(mvState, "2026-12-09", { name: "Bot", category: "legs", sets: 3, reps: "10" });
const [topId, g1Id, g2Id, botId] = mvState.days["2026-12-09"].exercises.map(e => e.id);
mvState = ctx.linkSuperset(mvState, "2026-12-09", [g1Id, g2Id]);
// 1. Standalone Top moves DOWN -> jumps atomically past [G1, G2]!
let mv1 = ctx.moveExercise(mvState, "2026-12-09", topId, 1);
assert.deepStrictEqual(Array.from(mv1.days["2026-12-09"].exercises.map(e => e.id)), [g1Id, g2Id, topId, botId]);
// 2. Standalone Bot moves UP -> jumps atomically past [G1, G2]!
let mv2 = ctx.moveExercise(mvState, "2026-12-09", botId, -1);
assert.deepStrictEqual(Array.from(mv2.days["2026-12-09"].exercises.map(e => e.id)), [topId, botId, g1Id, g2Id]);
// 3. Inside G: G1 moves DOWN -> swaps with G2 inside G!
let mv3 = ctx.moveExercise(mvState, "2026-12-09", g1Id, 1);
assert.deepStrictEqual(Array.from(mv3.days["2026-12-09"].exercises.map(e => e.id)), [topId, g2Id, g1Id, botId]);
// 4. Crossing out of G: G1 moves UP -> moves whole [G1, G2] block above Top!
let mv4 = ctx.moveExercise(mvState, "2026-12-09", g1Id, -1);
assert.deepStrictEqual(Array.from(mv4.days["2026-12-09"].exercises.map(e => e.id)), [g1Id, g2Id, topId, botId]);
// 5. Reorder single dragged member G1 outside G (slot 4) -> carries entire [G1, G2] block!
let ro1 = ctx.reorderExercises(mvState, "2026-12-09", [g1Id], 4);
assert.strictEqual(ro1.moved, true);
assert.deepStrictEqual(Array.from(ro1.state.days["2026-12-09"].exercises.map(e => e.id)), [topId, botId, g1Id, g2Id]);
assert.ok(ro1.state.days["2026-12-09"].exercises[2].supersetId === ro1.state.days["2026-12-09"].exercises[3].supersetId);
// 6. Reorder single standalone Top into middle of [G1, G2] (slot 2) -> snaps cleanly without splitting G!
let ro2 = ctx.reorderExercises(mvState, "2026-12-09", [topId], 2);
assert.strictEqual(ro2.moved, true);
assert.deepStrictEqual(Array.from(ro2.state.days["2026-12-09"].exercises.map(e => e.id)), [g1Id, g2Id, topId, botId]);
// 7. Reorder partial multi-select [G1, Top] out -> detaches G1 and cleans orphan G2!
let ro3 = ctx.reorderExercises(mvState, "2026-12-09", [topId, g1Id], 4);
assert.strictEqual(ro3.moved, true);
assert.strictEqual(ro3.state.days["2026-12-09"].exercises.every(e => !e.supersetId), true, "Splitting partial superset must clean orphan");
// 8. Two adjacent supersets [A1, A2, B1, B2]: moveExercise swaps blocks cleanly without splitting either!
let twoSs = ctx.createEmptyState();
twoSs = ctx.addExercise(twoSs, "2026-12-09", { name: "A1", category: "arms", sets: 2, reps: "10" });
twoSs = ctx.addExercise(twoSs, "2026-12-09", { name: "A2", category: "arms", sets: 2, reps: "10" });
twoSs = ctx.addExercise(twoSs, "2026-12-09", { name: "B1", category: "chest", sets: 2, reps: "10" });
twoSs = ctx.addExercise(twoSs, "2026-12-09", { name: "B2", category: "back", sets: 2, reps: "10" });
const [a1Id, a2Id, b1Id, b2Id] = twoSs.days["2026-12-09"].exercises.map(e => e.id);
twoSs = ctx.linkSuperset(twoSs, "2026-12-09", [a1Id, a2Id]);
twoSs = ctx.linkSuperset(twoSs, "2026-12-09", [b1Id, b2Id]);
const swapDown = ctx.moveExercise(twoSs, "2026-12-09", a2Id, 1);
assert.deepStrictEqual(Array.from(swapDown.days["2026-12-09"].exercises.map(e => e.id)), [b1Id, b2Id, a1Id, a2Id]);
const swapUp = ctx.moveExercise(twoSs, "2026-12-09", b1Id, -1);
assert.deepStrictEqual(Array.from(swapUp.days["2026-12-09"].exercises.map(e => e.id)), [b1Id, b2Id, a1Id, a2Id]);
// 9. Tri-set unlink middle member keeps remaining 2 linked and contiguous
let triState = ctx.linkSuperset(twoSs, "2026-12-09", [a1Id, a2Id, b1Id]);
triState = ctx.unlinkSuperset(triState, "2026-12-09", a2Id);
const triMeta = ctx.computeSupersetMeta(triState.days["2026-12-09"].exercises);
assert.strictEqual(Object.keys(triMeta).length, 2, "Unlinking 1 of 3 in tri-set keeps remaining 2 linked");
assert.ok(triMeta[a1Id] && triMeta[b1Id] && !triMeta[a2Id]);

// Editing notes/rest on custom mixed [N, D, N, D] exercise must preserve custom pattern & drop weights!
let customDropState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", {
    name: "Cable Fly", category: "chest", sets: 4, reps: "12", weight: 20, restSec: 60,
    setLogs: [
        { reps: "12", weight: 20, done: false, setType: "normal" },
        { reps: "15", weight: 15, done: false, setType: "dropset" },
        { reps: "12", weight: 20, done: false, setType: "normal" },
        { reps: "15", weight: 12, done: false, setType: "dropset" }
    ]
});
const cfId = customDropState.days["2026-12-10"].exercises[0].id;
customDropState = ctx.updateExercise(customDropState, "2026-12-10", cfId, { notes: "Slow eccentric", restSec: 45, setStyle: "dropset" });
const cfAfter = customDropState.days["2026-12-10"].exercises[0];
assert.deepStrictEqual(Array.from(cfAfter.setLogs.map(l => l.setType)), ["normal", "dropset", "normal", "dropset"],
    "Editing notes/rest with setStyle=dropset must preserve existing custom [N,D,N,D] pattern");
assert.deepStrictEqual(Array.from(cfAfter.setLogs.map(l => l.weight)), [20, 15, 20, 12],
    "Editing notes/rest with setStyle=dropset must preserve custom drop weights");

// Built-in Upper 1 & Upper 2 templates include live remapped supersets
const u1SsMeta = ctx.computeSupersetMeta(upper1State.days["2026-12-07"].exercises);
const u1SsIds = Object.keys(u1SsMeta);
assert.strictEqual(u1SsIds.length, 2, "Upper 1 must ship with 2-exercise arm superset");
assert.ok(/^ss-\d+$/.test(u1SsMeta[u1SsIds[0]].supersetId), "Template supersetId must be remapped to ss-<seq>");
const upper2State = ctx.applyRoutineTemplate(ctx.createEmptyState(), "2026-12-10", "upper_2", true);
const u2SsMeta = ctx.computeSupersetMeta(upper2State.days["2026-12-10"].exercises);
assert.strictEqual(Object.keys(u2SsMeta).length, 2, "Upper 2 must ship with 2-exercise arm superset");

// P0-2 & P0-3: Planner 0-duplication roundtrip across ALL 7 built-in routines + reconcile setLogs sync
for (const rk of ["upper_1", "lower_1", "core_a", "upper_2", "lower_2", "core_b", "rest"]) {
    let rtState = ctx.applyRoutineTemplate(ctx.createEmptyState(), "2026-12-10", rk, true);
    const origCount = rtState.days["2026-12-10"].exercises.length;
    const payload = ctx.buildPlannerEventPayload(rtState, "2026-12-10");
    const parsedEv = ctx.parsePlannerWorkoutEvent({
        id: 501,
        title: payload.title,
        description: payload.description,
        startDate: payload.startIso,
        endDate: payload.endIso,
        category: payload.category,
        allDay: false
    });
    assert.ok(parsedEv && parsedEv.exercises.length === origCount, `${rk} parse count mismatch: ${parsedEv?.exercises?.length} vs ${origCount}`);
    const rec1 = ctx.reconcilePlannerWorkoutEvent(rtState, "2026-12-10", parsedEv);
    assert.strictEqual(rec1.state.days["2026-12-10"].exercises.length, origCount, `${rk} duplicated exercises on Planner roundtrip!`);
    const rec2 = ctx.reconcilePlannerWorkoutEvent(rec1.state, "2026-12-10", parsedEv);
    assert.strictEqual(rec2.changed, false, `${rk} second reconcile must be idempotent`);
}
// Reconcile checkbox completion updates setLogs[s].done (P0-3)
let recLogsState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", {
    name: "Incline Press", category: "chest", sets: 3, reps: "10", weight: 30, setStyle: "dropset"
});
const recLogsOut = ctx.reconcilePlannerWorkoutEvent(recLogsState, "2026-12-10", {
    eventId: 901, title: "Push", routine: "push", startHm: "18:00", endHm: "19:00", allDay: false,
    exercises: [{ name: "Incline Press", sets: 3, reps: "10", weight: 30, completed: true, hasCheckbox: true }]
});
assert.strictEqual(recLogsOut.state.days["2026-12-10"].exercises[0].setLogs.every(l => l.done === true && Boolean(l.completedAt)), true,
    "reconcilePlannerWorkoutEvent must sync setLogs[s].done & completedAt on checkbox completion");
const recLogsUncheck = ctx.reconcilePlannerWorkoutEvent(recLogsOut.state, "2026-12-10", {
    eventId: 901, title: "Push", routine: "push", startHm: "18:00", endHm: "19:00", allDay: false,
    exercises: [{ name: "Incline Press", sets: 3, reps: "10", weight: 30, completed: false, hasCheckbox: true }]
});
assert.strictEqual(recLogsUncheck.state.days["2026-12-10"].exercises[0].setLogs.every(l => l.done === false && l.completedAt === ""), true,
    "reconcilePlannerWorkoutEvent must clear setLogs[s].done & completedAt on checkbox uncheck");

// Custom template preserves supersetId, restSec: 0, sessionNote, setLogs (sanitized done:false) & routineLabel (P1-13)
const tplRich = ctx.saveCustomTemplate(ssState, "Arm Superset", "2026-12-09");
assert.ok(tplRich.template);
let tplApplied = ctx.applyRoutineTemplate(tplRich.state, "2026-12-15", tplRich.template.id, true);
assert.strictEqual(ctx.computeDaySummary(tplApplied, "2026-12-15").routineLabel, "Arm Superset");
const appliedCurl = tplApplied.days["2026-12-15"].exercises[0];
assert.strictEqual(appliedCurl.restSec, 0, "Custom template must preserve restSec: 0");
assert.strictEqual(appliedCurl.setLogs.every(l => l.done === false), true, "Custom template setLogs must reset done:false");
assert.strictEqual(appliedCurl.setLogs[1].setType, "dropset", "Custom template must preserve drop setType");
assert.ok(appliedCurl.supersetId && appliedCurl.supersetId !== ssState.days["2026-12-09"].exercises[0].supersetId,
    "Custom template supersetId must be remapped cleanly");
const metaUpd = ctx.updateDayMetadata(tplApplied, "2026-12-15", { routine: tplRich.template.id, title: "" });
assert.strictEqual(metaUpd.days["2026-12-15"].routine, tplRich.template.id);
assert.strictEqual(metaUpd.days["2026-12-15"].title, "Arm Superset");

// buildDayLastPerformanceMap + applyLastPerformanceToExercise + searchExercisesCatalog (P1-14 & P0-4 sentinel -1)
let perfState = ctx.createEmptyState();
perfState = ctx.addExercise(perfState, "2026-12-01", {
    name: "EZ Curl", category: "arms", sets: 2, reps: "10", weight: 0, weightUnit: "lb", restSec: 0,
    setLogs: [
        { reps: "10", weight: 55, done: true, setType: "normal" },
        { reps: "12", weight: 40, done: true, setType: "dropset" }
    ]
});
const catSearch = ctx.searchExercisesCatalog("EZ Curl", [{ title: "Unlogged Nexus Move", relPath: "u.md", muscleGroup: "chest" }], perfState, 10);
assert.strictEqual(catSearch[0].weight, 55, "searchExercisesCatalog must extract setLogs weight when ex.weight is 0");
assert.strictEqual(catSearch[0].weightUnit, "lb", "searchExercisesCatalog must preserve weightUnit");
assert.strictEqual(catSearch[0].restSec, 0, "searchExercisesCatalog must preserve restSec: 0 from history");
const tplZeroRestHit = ctx.searchExercisesCatalog("Dumbbell Bicep Curl", [], ctx.createEmptyState(), 5)[0];
assert.strictEqual(tplZeroRestHit.restSec, 0, "searchExercisesCatalog must preserve restSec: 0 from built-in template");
const unloggedHit = ctx.searchExercisesCatalog("Unlogged Nexus Move", [{ title: "Unlogged Nexus Move", relPath: "u.md", muscleGroup: "chest" }], perfState, 5)[0];
assert.strictEqual(unloggedHit.restSec, -1, "Un-logged Nexus catalog item must use -1 rest sentinel");
perfState = ctx.addExercise(perfState, "2026-12-10", { name: "EZ Curl", category: "arms", sets: 3, reps: "10", weight: 0, weightUnit: "kg" });
const lastMap = ctx.buildDayLastPerformanceMap(perfState, "2026-12-10");
assert.ok(lastMap["ez curl"] && lastMap["ez curl"].weight === 55 && lastMap["ez curl"].weightUnit === "lb" && lastMap["ez curl"].hasDropSet === true);
const ezTodayId = perfState.days["2026-12-10"].exercises[0].id;
perfState = ctx.applyLastPerformanceToExercise(perfState, "2026-12-10", ezTodayId);
const ezToday = perfState.days["2026-12-10"].exercises[0];
assert.strictEqual(ezToday.sets, 2);
assert.strictEqual(ezToday.weight, 55);
assert.strictEqual(ezToday.weightUnit, "lb");
assert.strictEqual(ezToday.setLogs[1].setType, "dropset");
assert.strictEqual(ezToday.setLogs[1].weight, 40);

// Markdown export with Superset + Drop Set breakdown
const ssMd = ctx.exportWorkoutMarkdown(ssState, "2026-12-09");
assert.ok(ssMd.includes("**[Superset A1] Curl**"), `Expected [Superset A1] in Markdown:\n${ssMd}`);
assert.ok(ssMd.includes("**[Superset A2] Triceps**"), `Expected [Superset A2] in Markdown:\n${ssMd}`);
assert.ok(ssMd.includes("  - Sets: ") && ssMd.includes("D1"), `Expected indented drop set breakdown in Markdown:\n${ssMd}`);

// 16. Deep Regression Guards for edge-case review fixes
// 16a. normalizeExercise infers sets from setLogs.length when raw.sets omitted & parses comma decimal weight
const exInferredSets = ctx.normalizeExercise({
    name: "Inferred Drop", category: "arms", reps: "10", weight: 20,
    setLogs: [
        { reps: "10", weight: "12,5", done: true },
        { reps: "10", weight: 10, done: false, setType: "dropset" },
        { reps: "10", weight: 8, done: false, setType: "dropset" },
        { reps: "10", weight: 6, done: false, setType: "dropset" }
    ]
}, 1, "kg", 90);
assert.strictEqual(exInferredSets.sets, 4, "normalizeExercise must infer sets from setLogs.length when raw.sets omitted");
assert.strictEqual(exInferredSets.setLogs.length, 4, "normalizeExercise must not truncate setLogs when raw.sets omitted");
assert.strictEqual(exInferredSets.setLogs[0].weight, 12.5, "normalizeExercise must parse comma decimal weights in setLogs");

// 16b. toggleExerciseSetLog & updateExerciseSetLog keep setLogs[idx].completedAt consistent on check & uncheck
let tsState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", { name: "Bench", sets: 2, reps: "8", weight: 60, setStyle: "dropset" });
const tsId = tsState.days["2026-12-10"].exercises[0].id;
tsState = ctx.toggleExercise(tsState, "2026-12-10", tsId, "2026-12-10T10:00:00Z");
tsState = ctx.toggleExerciseSetLog(tsState, "2026-12-10", tsId, 0, "2026-12-10T10:05:00Z");
assert.strictEqual(tsState.days["2026-12-10"].exercises[0].setLogs[0].done, false);
assert.strictEqual(tsState.days["2026-12-10"].exercises[0].setLogs[0].completedAt, "", "Unchecking set via toggleExerciseSetLog must clear completedAt");
tsState = ctx.toggleExerciseSetLog(tsState, "2026-12-10", tsId, 0, "2026-12-10T10:06:00Z");
assert.strictEqual(tsState.days["2026-12-10"].exercises[0].setLogs[0].completedAt, "2026-12-10T10:06:00Z", "Checking set must set fresh completedAt");
tsState = ctx.updateExerciseSetLog(tsState, "2026-12-10", tsId, 0, { done: false });
assert.strictEqual(tsState.days["2026-12-10"].exercises[0].setLogs[0].completedAt, "", "updateExerciseSetLog({done:false}) must clear completedAt");

// 16c. addExercise & addExercisesBatch normalize orphan / non-contiguous supersetIds immediately
let orphState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", { name: "Solo", sets: 3, reps: "10", supersetId: "ss-orphan" });
assert.strictEqual(orphState.days["2026-12-10"].exercises[0].supersetId, undefined, "addExercise must strip orphan supersetId");
const batchSs = ctx.addExercisesBatch(ctx.createEmptyState(), "2026-12-10", [
    { name: "First", sets: 3, reps: "10", supersetId: "ss-batch" },
    { name: "Middle", sets: 3, reps: "10" },
    { name: "Second", sets: 3, reps: "10", supersetId: "ss-batch" }
]);
assert.deepStrictEqual(Array.from(batchSs.state.days["2026-12-10"].exercises.map(e => e.name)), ["First", "Second", "Middle"],
    "addExercisesBatch must gather shared superset members contiguously");

// 16d. parseExerciseLine & Planner roundtrip zero-duplication for non-numeric reps (AMRAP / to failure / 8+8) + decimal duration rep filtering
let freeState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", { name: "Pull-Ups", sets: 3, reps: "AMRAP", weight: 10 });
freeState = ctx.addExercise(freeState, "2026-12-10", { name: "Push-Ups", sets: 3, reps: "to failure", weight: 0 });
freeState = ctx.addExercise(freeState, "2026-12-10", { name: "Plank Vest", sets: 3, reps: "1.5 min", weight: 15, completed: true });
const freePay = ctx.buildPlannerEventPayload(freeState, "2026-12-10");
const freeParsed = ctx.parsePlannerWorkoutEvent({
    id: 777, title: freePay.title, description: freePay.description,
    startDate: freePay.startIso, endDate: freePay.endIso, category: freePay.category, allDay: false
});
const freeRec = ctx.reconcilePlannerWorkoutEvent(freeState, "2026-12-10", freeParsed);
assert.strictEqual(freeRec.state.days["2026-12-10"].exercises.length, 3,
    `AMRAP/to failure/decimal-min must not duplicate on Planner roundtrip: ${JSON.stringify(freeRec.state.days["2026-12-10"].exercises.map(e => e.name))}`);
assert.strictEqual(ctx.exerciseVolumeKg(freeState.days["2026-12-10"].exercises[2]), 0,
    "Decimal duration reps like 1.5 min must contribute 0 tonnage");

// 16e. applyLastPerformanceToExercise preserves already-completed sets when ex.setLogs wasn't materialized yet
let applyDoneState = ctx.addExercise(ctx.createEmptyState(), "2026-12-01", {
    name: "Curl", sets: 3, reps: "12", weight: 14, completed: true,
    setLogs: [
        { reps: "12", weight: 14, done: true, setType: "normal" },
        { reps: "12", weight: 11, done: true, setType: "dropset" },
        { reps: "12", weight: 9, done: true, setType: "dropset" }
    ]
});
applyDoneState = ctx.addExercise(applyDoneState, "2026-12-10", { name: "Curl", sets: 3, reps: "10", weight: 0 });
const applyId = applyDoneState.days["2026-12-10"].exercises[0].id;
applyDoneState = ctx.stepCompletedSets(applyDoneState, "2026-12-10", applyId, 1);
applyDoneState = ctx.applyLastPerformanceToExercise(applyDoneState, "2026-12-10", applyId);
assert.strictEqual(applyDoneState.days["2026-12-10"].exercises[0].completedSets, 1,
    "applyLastPerformanceToExercise must preserve completedSets when ex had no prior setLogs");
assert.strictEqual(applyDoneState.days["2026-12-10"].exercises[0].setLogs[0].done, true);

// 16f. _extractLastPerformance returns 0 kg when the only done set is bodyweight 0 kg (ignoring undone ex.weight)
let bwLastState = ctx.addExercise(ctx.createEmptyState(), "2026-12-01", {
    name: "Weighted Dips", sets: 2, reps: "10", weight: 20,
    setLogs: [
        { reps: "10", weight: 0, done: true, setType: "normal" },
        { reps: "10", weight: 20, done: false, setType: "normal" }
    ]
});
const bwPerf = ctx.findLastExercisePerformance(bwLastState, "Weighted Dips", "2026-12-10");
assert.ok(bwPerf && bwPerf.weight === 0, `Expected 0 kg last performance when only done set was bodyweight, got ${JSON.stringify(bwPerf)}`);
"""
    res = subprocess.run(
        ["node", "-e", node_test, str(ENGINE_JS), str(BODY_METRICS_JS), str(DEMO_ENGINE_JS), str(MANNEQUIN_ENGINE_JS)],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        raise AssertionError(f"Engine unit tests failed:\n{res.stderr}\n{res.stdout}")


def run_wave2_search_and_anatomy_tests() -> None:
    wave2_test = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const engineCode = fs.readFileSync(process.argv[1], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const ctx = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(ctx);
vm.runInContext(engineCode, ctx, { filename: "ExercisesTrackerEngine.js" });

// 17a. normalizePreferences({ targetMuscleDisplayMode }) default "3d" + "2d" persistence + legacy config compatibility
assert.strictEqual(ctx.normalizePreferences({}).targetMuscleDisplayMode, "3d");
assert.strictEqual(ctx.normalizePreferences({ targetMuscleDisplayMode: "2d" }).targetMuscleDisplayMode, "2d");
assert.strictEqual(ctx.normalizePreferences({ targetMuscleDisplayMode: " 2D " }).targetMuscleDisplayMode, "2d");
assert.strictEqual(ctx.normalizePreferences({ targetMuscleDisplayMode: "invalid" }).targetMuscleDisplayMode, "3d");
assert.strictEqual(ctx.normalizePreferences({ targetMuscleDisplayMode: "2d" }).demoMode, "3d");
const tmPrefState = ctx.updatePreferences(ctx.createEmptyState(), { targetMuscleDisplayMode: "2d", unknownLegacyFlag: 7 }, "2026-12-10");
const tmRoundTrip = ctx.normalizeState(JSON.parse(ctx.serializeState(tmPrefState, "2026-12-10")), "2026-12-10");
assert.strictEqual(tmRoundTrip.preferences.targetMuscleDisplayMode, "2d");
assert.strictEqual(tmRoundTrip.preferences.unknownLegacyFlag, 7);

// 17b. 900-item Nexus catalog search latency benchmark (< 25 ms warm), shallow-copy cache hit & state invalidation
const benchMuscles = ["chest", "lats", "quadriceps", "hamstrings", "shoulders", "biceps", "triceps", "abdominals", "glutes", "calves"];
const benchEquips = ["barbell", "dumbbell", "cable", "machine", "body only", "kettlebells", "bands"];
const bigLib = [];
for (let i = 0; i < 900; i++) {
    bigLib.push({
        title: `Catalog Move ${i} ${benchEquips[i % benchEquips.length]} ${benchMuscles[i % benchMuscles.length]} Press`,
        relPath: `20_Personal_Life/33_Bodybuilding/Move_${i}.md`,
        muscleGroup: benchMuscles[i % benchMuscles.length],
        secondaryMuscles: [benchMuscles[(i + 1) % benchMuscles.length]],
        equipment: benchEquips[i % benchEquips.length],
        level: "intermediate"
    });
}
bigLib.push({
    title: "Barbell Bench Press - Medium Grip",
    relPath: "20_Personal_Life/33_Bodybuilding/Barbell_Bench_Press.md",
    muscleGroup: "chest",
    secondaryMuscles: ["triceps", "shoulders"],
    equipment: "barbell",
    level: "intermediate"
});
let benchState = ctx.applyRoutineTemplate(ctx.createEmptyState(), "2026-12-10", "upper_1", true);
const prebuiltIdx = ctx.buildSearchCatalogIndex(bigLib, benchState);
assert.ok(prebuiltIdx && Array.isArray(prebuiltIdx.entries) && prebuiltIdx.entries.length >= 901);
assert.ok(Array.isArray(prebuiltIdx.defaultOrder) && prebuiltIdx.defaultOrder.length === prebuiltIdx.entries.length);

// Unused Nexus items preserve restSec === -1 sentinel and weightUnit === ""
const unusedNx = prebuiltIdx.entries.find(e => e.item.title === "Catalog Move 0 barbell chest Press");
assert.ok(unusedNx && unusedNx.item.restSec === -1 && unusedNx.item.weightUnit === "",
    `Unused Nexus item lost restSec=-1 sentinel: ${JSON.stringify(unusedNx && unusedNx.item)}`);

const warmQueries = ["", "barbell chest", "bench press", "dumbell", "pushups", "ohp", "zzznomatch999"];
for (const q of warmQueries) {
    const t0 = Date.now();
    const hits = ctx.searchExercisesCatalog(q, bigLib, benchState, 20, prebuiltIdx);
    const dt = Date.now() - t0;
    assert.ok(dt < 25, `Warm searchExercisesCatalog(${JSON.stringify(q)}) took ${dt}ms (>= 25ms)`);
    if (q === "") assert.strictEqual(hits.length, 20);
    if (q === "bench press") assert.ok(hits.some(h => h.title === "Barbell Bench Press - Medium Grip"));
    if (q === "zzznomatch999") assert.strictEqual(hits.length, 0);
}
// Shallow copy of bigLib (like _toArray()) must hit warm cache without regressing latency
const tShallow0 = Date.now();
const shallowHits = ctx.searchExercisesCatalog("barbell chest", bigLib.slice(), benchState, 20);
const tShallowDt = Date.now() - tShallow0;
assert.ok(shallowHits.length === 20 && tShallowDt < 25, `Shallow-copy warm search took ${tShallowDt}ms`);

// Adding a new workout exercise invalidates search cache cleanly and preserves lb weightUnit
benchState = ctx.addExercise(benchState, "2026-12-10", {
    name: "Custom Zercher Hold", category: "core", sets: 4, reps: "30s", weight: 95, weightUnit: "lb", restSec: 120
});
const zercherHits = ctx.searchExercisesCatalog("Zercher Hold", bigLib, benchState, 10);
assert.ok(zercherHits.length >= 1 && zercherHits[0].title === "Custom Zercher Hold"
    && zercherHits[0].weightUnit === "lb" && zercherHits[0].restSec === 120,
    `State update did not refresh search catalog index: ${JSON.stringify(zercherHits[0])}`);

// Prototype-key safety (Constructor / toString / valueOf must never throw or be shadowed)
const protoLib = [
    { title: "Constructor", relPath: "proto/constructor.md", muscleGroup: "chest", equipment: "barbell" },
    { title: "toString", relPath: "proto/tostring.md", muscleGroup: "legs", equipment: "body only" },
    { title: "valueOf", relPath: "proto/valueof.md", muscleGroup: "back", equipment: "cable" }
];
assert.strictEqual(ctx.matchNexusExercise({ name: "Constructor" }, protoLib)?.title, "Constructor");
const protoHits = ctx.searchExercisesCatalog("Constructor", protoLib, ctx.createEmptyState(), 5);
assert.ok(protoHits.some(h => h.title === "Constructor"), "Prototype-key exercise missing from search");
const protoHistState = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", {
    name: "constructor", category: "chest", sets: 3, reps: "10"
});
assert.ok(ctx.searchExercisesCatalog("constructor", [], protoHistState, 5).some(h => h.source === "history" && h.title === "constructor"),
    "Prototype-key history exercise was dropped by seenKeys");

// In-place middle-element mutation of nexusLibrary must invalidate _getNexusLookupIndex cache
const mutLib = [
    { title: "Alpha Move", relPath: "mut/a.md", muscleGroup: "chest" },
    { title: "Beta Move", relPath: "mut/b.md", muscleGroup: "chest" },
    { title: "Gamma Move", relPath: "mut/g.md", muscleGroup: "chest" },
    { title: "Delta Move", relPath: "mut/d.md", muscleGroup: "chest" },
    { title: "Epsilon Move", relPath: "mut/e.md", muscleGroup: "chest" }
];
assert.strictEqual(ctx.matchNexusExercise({ name: "Beta Move" }, mutLib)?.title, "Beta Move");
mutLib[1] = { title: "Zeta Replaced", relPath: "mut/z.md", muscleGroup: "legs" };
assert.strictEqual(ctx.matchNexusExercise({ name: "Zeta Replaced" }, mutLib)?.title, "Zeta Replaced");
assert.strictEqual(ctx.matchNexusExercise({ name: "Beta Move" }, mutLib), null);

// previewUrl / animationUrl mutation on history exercise must invalidate search catalog cache
const mediaState1 = ctx.addExercise(ctx.createEmptyState(), "2026-12-10", {
    name: "Unique Media Move", category: "chest", sets: 3, reps: "10", previewUrl: "file:///old.png", animationUrl: "file:///old.webp"
});
assert.strictEqual(ctx.searchExercisesCatalog("Unique Media Move", [], mediaState1, 5)[0].previewUrl, "file:///old.png");
const mediaState2 = JSON.parse(JSON.stringify(mediaState1));
mediaState2.days["2026-12-10"].exercises[0].previewUrl = "file:///new.png";
mediaState2.days["2026-12-10"].exercises[0].animationUrl = "file:///new.webp";
const mediaRes2 = ctx.searchExercisesCatalog("Unique Media Move", [], mediaState2, 5)[0];
assert.strictEqual(mediaRes2.previewUrl, "file:///new.png");
assert.strictEqual(mediaRes2.animationUrl, "file:///new.webp");

// 17c. ExerciseAnatomyData.js 18-region male/female normalizer, geometry & polygon hit-testing
const anatCode = fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const anatCtx = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(anatCtx);
vm.runInContext(anatCode, anatCtx, { filename: "ExerciseAnatomyData.js" });
assert.strictEqual(anatCtx.TARGET_MUSCLE_REGIONS.length, 18, "Expected 18 canonical 2D Target Muscle regions");
const aliasPairs = [
    ["rhomboids", "middle back"],
    ["erector spinae", "lower back"],
    ["hip abductors", "abductors"],
    ["inner thigh", "adductors"],
    ["anterior deltoid", "shoulders"],
    ["lateral deltoid", "shoulders"],
    ["rear deltoid", "shoulders"],
    ["latissimus dorsi", "lats"],
    ["gluteus maximus", "glutes"],
    ["pectorals", "chest"],
    ["gastrocnemius", "calves"],
    ["soleus", "calves"],
    ["external obliques", "obliques"],
    ["sternocleidomastoid", "neck"],
    ["cardio", "quadriceps"],
    ["mobility", "shoulders"],
    ["constructor", "constructor"]
];
for (const [rawAlias, expectedKey] of aliasPairs) {
    assert.strictEqual(anatCtx.normalizeMuscleName(rawAlias), expectedKey, `normalizeMuscleName(${rawAlias})`);
}
const maleGeom = anatCtx.getTargetMuscleGeometry("male");
const femaleGeom = anatCtx.getTargetMuscleGeometry("female");
assert.ok((maleGeom.bodyFront.maxX - maleGeom.bodyFront.minX) > (femaleGeom.bodyFront.maxX - femaleGeom.bodyFront.minX),
    "Male athletic silhouette should have broader shoulder/arm span than female");
for (const gender of ["male", "female"]) {
    const geom = anatCtx.getTargetMuscleGeometry(gender);
    const regionsPresent = new Set(geom.muscles.map(m => m.muscleKey));
    const lay = anatCtx._computeTargetMuscleLayout(420, 400);
    for (const region of anatCtx.TARGET_MUSCLE_REGIONS) {
        assert.ok(regionsPresent.has(region), `${gender} 2D geometry missing ${region}`);
        const lobe = geom.muscles.find(m => m.muscleKey === region);
        const px = lay.ox + lobe.shape.cx * lay.scale;
        const py = lay.oy + lobe.shape.cy * lay.scale;
        const hit = anatCtx.hitTestTargetMuscle2D(px, py, 420, 400, {
            gender,
            primaryMuscles: ["chest", "quadriceps"],
            secondaryMuscles: ["triceps", "glutes"]
        });
        assert.ok(hit && hit.muscleKey === region && typeof hit.displayName === "string"
            && (hit.side === "front" || hit.side === "back")
            && Number.isFinite(hit.anchorX) && Number.isFinite(hit.anchorY),
            `${gender} hitTestTargetMuscle2D failed for ${region}: ${JSON.stringify(hit)}`);
        if (region === "chest" || region === "quadriceps")
            assert.strictEqual(hit.role, "primary");
        else if (region === "triceps" || region === "glutes")
            assert.strictEqual(hit.role, "secondary");
        else
            assert.strictEqual(hit.role, "inactive");
    }
    assert.strictEqual(anatCtx.hitTestTargetMuscle2D(1, 1, 420, 400, { gender }), null);
    assert.strictEqual(anatCtx.hitTestTargetMuscle2D(10, 10, 0, 0, { gender }), null);
    // Every individual muscle lobe must be cleanly hittable and stay within silhouette contour
    for (const m of geom.muscles) {
        const lobeHit = anatCtx.hitTestTargetMuscle2D(lay.ox + m.shape.cx * lay.scale, lay.oy + m.shape.cy * lay.scale, 420, 400, { gender });
        assert.ok(lobeHit && lobeHit.muscleKey === m.muscleKey && lobeHit.side === m.side,
            `${gender} lobe centroid hit mismatch for ${m.side}:${m.muscleKey}: ${JSON.stringify(lobeHit)}`);
        const bodyPoly = m.side === "front" ? geom.bodyFront.poly : geom.bodyBack.poly;
        for (const [px, py] of m.shape.poly) {
            if (!anatCtx._pointInPolygon(px, py, bodyPoly)) {
                const dist = Math.sqrt(anatCtx._distToPolySq(px, py, bodyPoly));
                assert.ok(dist <= 0.55, `${gender} ${m.side}:${m.muscleKey} protruded ${dist.toFixed(2)} outside silhouette`);
            }
        }
    }
}
// Smoke-test paintTargetMuscle2D & legacy exports on mock 2D canvas context
const mockCtx = {
    save() {}, restore() {}, clearRect() {}, beginPath() {}, closePath() {},
    moveTo() {}, lineTo() {}, bezierCurveTo() {}, quadraticCurveTo() {},
    arc() {}, clip() {}, fill() {}, stroke() {}, fillText() {},
    translate() {}, scale() {},
    createLinearGradient() { return { addColorStop() {} }; },
    createRadialGradient() { return { addColorStop() {} }; }
};
const paintOutDark = anatCtx.paintTargetMuscle2D(mockCtx, 420, 400, {
    gender: "male", primaryMuscles: ["chest"], secondaryMuscles: ["triceps"],
    hoveredMuscle: "chest", selectedMuscle: "chest", surfaceColor: "#161c26"
});
const paintOutLight = anatCtx.paintTargetMuscle2D(mockCtx, 420, 400, {
    gender: "female", primaryMuscles: ["glutes"], secondaryMuscles: ["hamstrings"],
    surfaceColor: "#eef2f9"
});
assert.ok(paintOutDark && paintOutDark.gender === "male" && paintOutLight && paintOutLight.gender === "female");
anatCtx.paintAnatomyMap(mockCtx, 200, 260, ["chest"], ["triceps"], {});
anatCtx.paintEquipmentIcon(mockCtx, 32, 32, "barbell", "#7aa2f7");
anatCtx.paintMiniMuscleIcon(mockCtx, 32, 48, "chest", "#888", "#7aa2f7");
"""
    res = subprocess.run(
        ["node", "-e", wave2_test, str(ENGINE_JS), str(ANATOMY_DATA_JS)],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        raise AssertionError(f"Wave 2 search & 2D anatomy unit tests failed:\n{res.stderr}\n{res.stdout}")


def run_photo_helper_security_tests() -> None:
    with tempfile.TemporaryDirectory(prefix="alis-et-photo-") as tmp:
        base = Path(tmp)
        photos_dir = base / "state/exercises-tracker/photos"
        src_img = base / "post_workout.png"
        png_bytes = make_valid_png(24, 24)
        src_img.write_bytes(png_bytes)

        # 1. Valid user-selected image copies atomically with 0600 permissions
        proc = subprocess.run(
            [
                sys.executable,
                str(HELPER),
                "import-photo",
                "--source",
                f"file://{src_img}",
                "--photos-dir",
                str(photos_dir),
                "--checkin-id",
                "bc-101",
                "--date",
                "2026-11-18",
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        out = json.loads(proc.stdout)
        assert out["ok"] is True
        dest = Path(out["photoPath"])
        assert dest.is_file() and not dest.is_symlink()
        assert dest.read_bytes() == png_bytes
        assert stat.S_IMODE(dest.stat().st_mode) == 0o600
        assert out["photoRel"] == "photos/2026-11-18_bc-101.png"

        # 2. Reject symlinked source file
        symlink_src = base / "linked.png"
        symlink_src.symlink_to(src_img)
        bad_sym = subprocess.run(
            [
                sys.executable,
                str(HELPER),
                "import-photo",
                "--source",
                str(symlink_src),
                "--photos-dir",
                str(photos_dir),
                "--checkin-id",
                "bc-102",
                "--date",
                "2026-11-18",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert bad_sym.returncode != 0 and json.loads(bad_sym.stdout)["ok"] is False

        # 3. Reject non-image disguised with .png extension
        fake_img = base / "not_an_image.png"
        fake_img.write_text("#!/bin/sh\necho nope\n", encoding="utf-8")
        bad_magic = subprocess.run(
            [
                sys.executable,
                str(HELPER),
                "import-photo",
                "--source",
                str(fake_img),
                "--photos-dir",
                str(photos_dir),
                "--checkin-id",
                "bc-103",
                "--date",
                "2026-11-18",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert bad_magic.returncode != 0 and json.loads(bad_magic.stdout)["ok"] is False

        # 4. Reject deleting any file outside photos_dir
        outside_file = base / "keep_me.png"
        outside_file.write_bytes(png_bytes)
        bad_del = subprocess.run(
            [
                sys.executable,
                str(HELPER),
                "delete-photo",
                "--photo-path",
                str(outside_file),
                "--photos-dir",
                str(photos_dir),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert bad_del.returncode != 0 and outside_file.exists()

        # 5. Safe delete inside photos_dir succeeds
        ok_del = subprocess.run(
            [
                sys.executable,
                str(HELPER),
                "delete-photo",
                "--photo-path",
                str(dest),
                "--photos-dir",
                str(photos_dir),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        assert json.loads(ok_del.stdout) == {"ok": True, "deleted": True}
        assert not dest.exists()

        # 6. Read-only Nexus Exercise Library scan & detail parsing + path traversal guard
        vault = base / "vault"
        ex_dir = vault / "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises"
        att_dir = vault / "90_System/95_Attachments"
        ex_dir.mkdir(parents=True)
        att_dir.mkdir(parents=True)
        (att_dir / "bench.png").write_bytes(png_bytes)
        (ex_dir / "Barbell Bench Press.md").write_text(
            "---\n"
            "id: Barbell_Bench_Press\n"
            "name: Barbell Bench Press\n"
            "level: intermediate\n"
            "force: push\n"
            "mechanic: compound\n"
            "equipment: barbell\n"
            "primaryMuscles:\n"
            "  - chest\n"
            "secondaryMuscles:\n"
            "  - triceps\n"
            "  - shoulders\n"
            "poster: \"[[bench.png]]\"\n"
            "---\n\n"
            "## How to Perform\n"
            "1. Lie flat on a bench with eyes under the bar.\n"
            "2. Lower bar to mid-chest under control and press up.\n\n"
            "## Tips\n"
            "- Keep shoulder blades retracted.\n",
            encoding="utf-8",
        )
        scan_proc = subprocess.run(
            [sys.executable, str(HELPER), "scan-exercises", "--vault", str(vault)],
            capture_output=True, text=True, check=True,
        )
        scan_payload = json.loads(scan_proc.stdout)
        assert scan_payload["ok"] is True and len(scan_payload["exercises"]) == 1
        assert scan_payload["exercises"][0]["title"] == "Barbell Bench Press"

        det_proc = subprocess.run(
            [
                sys.executable, str(HELPER), "exercise-detail",
                "--vault", str(vault),
                "--rel-path", "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Barbell Bench Press.md",
            ],
            capture_output=True, text=True, check=True,
        )
        det_payload = json.loads(det_proc.stdout)
        assert det_payload["ok"] is True
        assert det_payload["primaryMuscles"] == ["chest"]
        assert det_payload["secondaryMuscles"] == ["triceps", "shoulders"]
        assert len(det_payload["steps"]) == 2
        assert len(det_payload["tips"]) == 1
        assert det_payload["previewUrl"].startswith("file://")

        # Placeholder filtering ("Instructions unavailable.") & .nexus/app.json attachment discovery
        (vault / ".nexus").mkdir(exist_ok=True)
        (vault / "90_System/NexusCustomAtt").mkdir(parents=True, exist_ok=True)
        (vault / "90_System/NexusCustomAtt/placeholder_demo.png").write_bytes(png_bytes)
        (vault / ".nexus/app.json").write_text(json.dumps({"attachmentFolderPath": "90_System/NexusCustomAtt"}), encoding="utf-8")
        (ex_dir / "Iron Cross Test.md").write_text(
            "---\nid: Iron_Cross_Test\nname: Iron Cross Test\npreview: \"[[placeholder_demo.png]]\"\n---\n\n"
            "## Steps\nInstructions unavailable.\n1. Lower gently with locked elbows.\n",
            encoding="utf-8",
        )
        det_placeholder = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "exercise-detail",
            "--vault", str(vault),
            "--rel-path", "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Iron Cross Test.md",
        ], text=True))
        assert det_placeholder["steps"] == ["Lower gently with locked elbows."], det_placeholder
        assert det_placeholder["previewUrl"].endswith("placeholder_demo.png"), det_placeholder

        bad_trav = subprocess.run(
            [sys.executable, str(HELPER), "exercise-detail", "--vault", str(vault), "--rel-path", "../outside.md"],
            capture_output=True, text=True, check=False,
        )
        assert bad_trav.returncode != 0 and json.loads(bad_trav.stdout)["ok"] is False

        secret_md = base / "secret.md"
        secret_md.write_text("# Secret\n", encoding="utf-8")
        escape_link = ex_dir / "Escape.md"
        escape_link.symlink_to(secret_md)
        bad_sym_note = subprocess.run(
            [
                sys.executable, str(HELPER), "exercise-detail",
                "--vault", str(vault),
                "--rel-path", "20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/Escape.md",
            ],
            capture_output=True, text=True, check=False,
        )
        assert bad_sym_note.returncode != 0 and json.loads(bad_sym_note.stdout)["ok"] is False

        # 7. Smart Nexus Body Tracker photos dir resolution & in-vault photo import/delete
        vault_media = base / "vault_media"
        (vault_media / "90_System/95_Media_Assets/Exercise").mkdir(parents=True)
        res_ex = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_media), "--storage-mode", "auto",
        ], text=True))
        assert res_ex["ok"] and res_ex["source"] == "nexus-auto"
        assert res_ex["vaultRelDir"] == "90_System/95_Media_Assets/Exercise/Body_Tracker"
        assert res_ex["photosDir"] == str(vault_media / "90_System/95_Media_Assets/Exercise/Body_Tracker")
        assert not (vault_media / "90_System/95_Media_Assets/Exercise/Body_Tracker").exists(), "resolve-photos-dir must be read-only"

        vault_obs = base / "vault_obs"
        (vault_obs / ".obsidian").mkdir(parents=True)
        (vault_obs / "90_System/CustomAtt").mkdir(parents=True)
        (vault_obs / ".obsidian/app.json").write_text(json.dumps({"attachmentFolderPath": "90_System/CustomAtt"}), encoding="utf-8")
        res_obs = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_obs), "--storage-mode", "auto",
        ], text=True))
        assert res_obs["ok"] and res_obs["vaultRelDir"] == "90_System/CustomAtt/Body_Tracker"

        vault_plain = base / "vault_plain"
        vault_plain.mkdir(parents=True)
        res_plain = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_plain), "--storage-mode", "auto",
        ], text=True))
        assert res_plain["ok"] and res_plain["vaultRelDir"] == ".nexus/db/exercises-photos"

        res_local = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", "", "--storage-mode", "auto",
        ], text=True))
        assert res_local["ok"] and res_local["source"] == "nexus-auto" and res_local["inVault"] is True
        assert ".nexus/db/exercises-photos" in res_local["photosDir"] and res_local["photosDir"] != str(photos_dir), (
            f"Empty vault fallback must redirect inside Nexus DB, got {res_local}"
        )

        custom_rel = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_media),
            "--storage-mode", "custom", "--custom-dir", "90_System/MyBodyPhotos",
        ], text=True))
        assert custom_rel["ok"] and custom_rel["source"] == "nexus-auto" and custom_rel["inVault"] is True

        bad_custom = subprocess.run([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_media),
            "--storage-mode", "custom", "--custom-dir", "../../escape",
        ], capture_output=True, text=True, check=False)
        assert bad_custom.returncode != 0 and json.loads(bad_custom.stdout)["ok"] is False

        vault_imp = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "import-photo",
            "--source", str(src_img), "--photos-dir", str(photos_dir),
            "--checkin-id", "bc-202", "--date", "2026-11-24",
            "--vault", str(vault_media), "--storage-mode", "auto",
        ], text=True))
        assert vault_imp["ok"] is True and vault_imp["storageSource"] == "nexus-auto"
        assert vault_imp["photoVaultRel"] == "90_System/95_Media_Assets/Exercise/Body_Tracker/2026-11-24_bc-202.png"
        imp_file = Path(vault_imp["photoPath"])
        assert imp_file.is_file() and stat.S_IMODE(imp_file.stat().st_mode) == 0o600
        del_allowed = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "delete-photo",
            "--photo-path", str(imp_file), "--photos-dir", str(photos_dir),
            "--allowed-dir", str(vault_media / "90_System/95_Media_Assets/Exercise/Body_Tracker"),
        ], text=True))
        assert del_allowed == {"ok": True, "deleted": True} and not imp_file.exists()


def run_qml_memory_and_timer_contract_checks() -> None:
    dash_qml = DASHBOARD_QML.read_text(encoding="utf-8")
    body3d_qml = BODY_3D_QML.read_text(encoding="utf-8")
    progress_qml = BODY_PROGRESS_QML.read_text(encoding="utf-8")
    svc_qml = SERVICE_QML.read_text(encoding="utf-8")

    # Every user-photo Image in DashboardExercisesTracker.qml & BodyProgressPanel.qml must be async, uncached, and sourceSize-bounded
    image_blocks = []
    for src_name, qml_txt in (("DashboardExercisesTracker.qml", dash_qml), ("BodyProgressPanel.qml", progress_qml)):
        for match in re.finditer(r"\bImage\s*\{", qml_txt):
            depth = 1
            idx = match.end()
            while idx < len(qml_txt) and depth > 0:
                if qml_txt[idx] == "{":
                    depth += 1
                elif qml_txt[idx] == "}":
                    depth -= 1
                idx += 1
            image_blocks.append((src_name, qml_txt[match.start() : idx]))

    assert len(image_blocks) >= 3, f"Expected >= 3 user-photo Image blocks across Dashboard+Progress, found {len(image_blocks)}"
    assert "ExerciseDemo3dThumb" in dash_qml and "paintMiniMuscleIcon" not in dash_qml, (
        "Search dropdown must use ExerciseDemo3dThumb rather than legacy 2D mini muscle icon"
    )
    for i, (src_name, blk) in enumerate(image_blocks):
        assert "asynchronous: true" in blk, f"{src_name} Image #{i + 1} missing asynchronous: true"
        assert "cache: false" in blk, f"{src_name} Image #{i + 1} missing cache: false"
        size_m = re.search(r"sourceSize\s*:\s*Qt\.size\(\s*(\d+)\s*,\s*(\d+)\s*\)", blk)
        assert size_m, f"{src_name} Image #{i + 1} missing bounded sourceSize: Qt.size(w, h)"
        w, h = int(size_m.group(1)), int(size_m.group(2))
        assert 0 < w <= 1024 and 0 < h <= 1024, f"{src_name} Image #{i + 1} sourceSize ({w}x{h}) exceeds memory cap"

    # Rest timer must delegate to TimerService (Timer Edgebar) with zero private restTickTimer
    assert "id: restTickTimer" not in svc_qml, "Exercise Tracker must not run an isolated restTickTimer"
    for contract in ("startCountdown(", "toggleCountdown(", "stopCountdown(", "countdownSecondsLeft"):
        assert contract in svc_qml, f"Missing TimerService sync contract: {contract}"

    # Tab-jump buttons & retired separate Timeline tab must stay removed per design contract
    for forbidden_btn in (
        "exercisesOpenPlannerButton",
        "exercisesOpenNexusButton",
        "exercisesSyncPlannerButton",
        "exercisesExportNexusButton",
        "exercisesPlannerSyncBanner",
        "bodyViewTimelineButton",
    ):
        assert forbidden_btn not in dash_qml, f"Removed button/banner reappeared: {forbidden_btn}"

    # Timeline must live inside BodyProgressPanel.qml
    for progress_contract in ("bodyCheckinsListView", "bodyCheckinThumbnail_", "bodyEditCheckin_", "bodyDeleteCheckin_"):
        assert progress_contract in progress_qml, f"Combined timeline element missing in BodyProgressPanel.qml: {progress_contract}"

    # Removed long composition info popup & persistent top profile bar must stay absent in Body3DMetricsPanel.qml
    for forbidden_b3d in ("compInfoMouse", "ACSM_STATIC_GUIDE", "NAVY_UNCERTAINTY_NOTE", "ADULT_EXEMPTION_NOTE", "body3dProfileBar"):
        assert forbidden_b3d not in body3d_qml, f"Removed Body3D element reappeared: {forbidden_b3d}"

    # P0-1, P1-17 & Abyss Tooltip static contracts: zero bare Translation.tr or bare Array.isArray (outside _toArray) in ExercisesTracker.qml and zero raw ToolTip.* in touched QML
    assert re.search(r"(?<!HostServices\.)\bTranslation\.tr\(", svc_qml) is None, (
        "ExercisesTracker.qml must use HostServices.Translation.tr, never bare Translation.tr"
    )
    array_is_array_hits = [
        (lineno, line.strip())
        for lineno, line in enumerate(svc_qml.splitlines(), 1)
        if "Array.isArray(" in line
    ]
    assert len(array_is_array_hits) == 1 and "if (Array.isArray(v))" in array_is_array_hits[0][1], (
        f"ExercisesTracker.qml must use root._toArray(...) everywhere outside _toArray(), found: {array_is_array_hits}"
    )
    for rel_qml in (
        "plugins/exercises_tracker/modules/dashboard/DashboardExercisesTracker.qml",
        "plugins/exercises_tracker/modules/dashboard/components/ExercisesDetailPanel.qml",
        "plugins/exercises_tracker/modules/dashboard/components/BodyBeforeAfterPanel.qml",
        "plugins/exercises_tracker/modules/dashboard/components/ExercisesPillButton.qml",
    ):
        txt = (ROOT / rel_qml).read_text(encoding="utf-8")
        assert "ToolTip.visible" not in txt and "ToolTip.text" not in txt, (
            f"{rel_qml} must use StyledToolTip, never raw ToolTip.*"
        )

    # ExerciseDemoEngine.js, BodyMannequin3DCanvas.qml, ExerciseAnatomyData.js & TargetMuscle2DCanvas.qml mirror parity
    ex_demo_js = ROOT / "plugins/exercises_tracker/modules/dashboard/components/ExerciseDemoEngine.js"
    nx_demo_js = ROOT / "plugins/nexus/modules/nexus/components/ExerciseDemoEngine.js"
    assert ex_demo_js.read_bytes() == nx_demo_js.read_bytes(), "ExerciseDemoEngine.js out of sync between exercises_tracker and nexus"
    ex_body3d = ROOT / "plugins/exercises_tracker/modules/dashboard/components/BodyMannequin3DCanvas.qml"
    nx_body3d = ROOT / "plugins/nexus/modules/nexus/components/BodyMannequin3DCanvas.qml"
    assert ex_body3d.read_bytes() == nx_body3d.read_bytes(), "BodyMannequin3DCanvas.qml out of sync between exercises_tracker and nexus"
    ex_anat_js = ROOT / "plugins/exercises_tracker/modules/dashboard/ExerciseAnatomyData.js"
    nx_anat_js = ROOT / "plugins/nexus/modules/nexus/NexusExerciseAnatomyData.js"
    assert ex_anat_js.read_bytes() == nx_anat_js.read_bytes(), "ExerciseAnatomyData.js out of sync with NexusExerciseAnatomyData.js"
    ex_tm2d = ROOT / "plugins/exercises_tracker/modules/dashboard/components/TargetMuscle2DCanvas.qml"
    nx_tm2d = ROOT / "plugins/nexus/modules/nexus/components/TargetMuscle2DCanvas.qml"
    assert ex_tm2d.read_bytes() == nx_tm2d.read_bytes(), "TargetMuscle2DCanvas.qml out of sync between exercises_tracker and nexus"


def main() -> None:
    env_check = os.environ.get("QT_QPA_PLATFORM", "offscreen")
    _ = env_check
    run_engine_unit_tests()
    run_wave2_search_and_anatomy_tests()
    run_photo_helper_security_tests()
    run_qml_memory_and_timer_contract_checks()
    print(
        "EXERCISES_TRACKER_UNIT_PASS engine CRUD/streak/volume/search/planner-reconcile, legacy migration parity, "
        "TimerService Edgebar sync, Nexus exercise-detail/scan security, bounded Image sourceSize & removed tab jumps"
    )


if __name__ == "__main__":
    main()
