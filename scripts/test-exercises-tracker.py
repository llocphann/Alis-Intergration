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

// 12. ExerciseDemoEngine archetype resolution (48 archetypes, never fooled by equipment or incline prefix)
const demoCode = fs.readFileSync(process.argv[3], "utf8").replace(/^\.pragma\s+library\s*$/m, "");
const demoCtx = { console, Math, Date, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(demoCtx);
vm.runInContext(demoCode, demoCtx, { filename: "ExerciseDemoEngine.js" });
assert.strictEqual(Object.keys(demoCtx.ARCHETYPES).length, 48, "Expected 48 demo archetypes");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Curl", category: "strength", equipment: "dumbbell" }), "bicep_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Y-Raise", category: "strength", equipment: "dumbbell" }), "lateral_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Incline Row", category: "strength", equipment: "dumbbell" }), "dumbbell_row_bent");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Incline Bench Pull", category: "strength", equipment: "barbell" }), "row_bent");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Flyes", category: "strength", equipment: "e-z curl bar" }), "chest_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Incline Dumbbell Press", category: "strength", equipment: "dumbbell" }), "incline_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Custom Machine Foo", category: "strength", primaryMuscles: ["quadriceps"] }), "squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Custom Machine Bar", category: "strength", primaryMuscles: ["hamstrings"] }), "leg_curl_nordic");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Arm Dumbbell Row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One arm dumbell row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Single-Arm Dumbbell Row", category: "strength", equipment: "dumbbell" }), "one_arm_dumbbell_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Back Squat", category: "strength", equipment: "barbell" }), "barbell_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Goblet Squat", category: "strength", equipment: "dumbbell" }), "goblet_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Squat", category: "strength", equipment: "body only" }), "squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Weighted Pull Ups", category: "strength", equipment: "other" }), "pullup_lat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Push-Ups - Close Triceps Position", category: "strength", equipment: "body only" }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Reverse Triceps Bench Press", category: "strength", equipment: "barbell" }), "bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Front Dumbbell Raise", category: "strength", equipment: "dumbbell" }), "front_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Calf-Machine Shoulder Shrug", category: "strength", equipment: "machine" }), "shrug");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Jerk Dip Squat", category: "strength", equipment: "barbell" }), "barbell_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Back Flyes - With Bands", category: "strength", equipment: "bands" }), "rear_delt_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Band Pull Apart", category: "strength", equipment: "bands" }), "rear_delt_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bent-Arm Dumbbell Pullover", category: "strength", equipment: "dumbbell" }), "dumbbell_pullover");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Deadlifts", category: "strength", equipment: "cable" }), "deadlift");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lying Close-Grip Barbell Triceps Extension Behind The Head", category: "strength", equipment: "barbell" }), "skull_crusher");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Dumbbell Triceps Extension", category: "strength", equipment: "dumbbell" }), "overhead_tricep_extension");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Tricep Dumbbell Kickback", category: "strength", equipment: "dumbbell" }), "tricep_kickback");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Legged Cable Kickback", category: "strength", equipment: "cable" }), "hip_thrust");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Bench Press", category: "strength", equipment: "dumbbell" }), "dumbbell_bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Arnold Dumbbell Press", category: "strength", equipment: "dumbbell" }), "dumbbell_shoulder_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Barbell Curl", category: "strength", equipment: "barbell" }), "barbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "EZ-Bar Curl", category: "strength", equipment: "e-z curl bar" }), "barbell_curl");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bent Over Two-Dumbbell Row", category: "strength", equipment: "dumbbell" }), "dumbbell_row_bent");
// Stretching / SMR / bodyweight / oblique / compound edge cases from full 898-exercise vault audit
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Tricep Side Stretch", category: "stretching", equipment: "None", primaryMuscles: ["triceps"] }), "mobility_stretch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lower Back Curl", category: "stretching", equipment: "body only", primaryMuscles: ["abdominals"] }), "mobility_stretch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Runner's Stretch", category: "stretching", equipment: "None", primaryMuscles: ["hamstrings"] }), "mobility_stretch");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Side Bridge", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "plank_hold");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Body-Up", category: "strength", equipment: "body only", primaryMuscles: ["triceps"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Body Tricep Press", category: "strength", equipment: "body only", primaryMuscles: ["triceps"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Isometric Wipers", category: "strength", equipment: "body only", primaryMuscles: ["chest"] }), "pushup");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Oblique Crunches - On The Floor", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "crunch_situp");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Alternate Heel Touchers", category: "strength", equipment: "body only", primaryMuscles: ["abdominals"] }), "crunch_situp");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Reverse Flyes With External Rotation", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "rear_delt_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Rope Rear-Delt Rows", category: "strength", equipment: "cable", primaryMuscles: ["shoulders"] }), "rear_delt_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Upright Cable Row", category: "strength", equipment: "cable", primaryMuscles: ["traps"] }), "lateral_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "T-Bar Row with Handle", category: "strength", equipment: "barbell", primaryMuscles: ["middle back"] }), "row_bent");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Gironda Sternum Chins", category: "strength", equipment: "other", primaryMuscles: ["lats"] }), "pullup_lat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Bodyweight Mid Row", category: "strength", equipment: "other", primaryMuscles: ["middle back"] }), "inverted_row");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Lying Close-Grip Barbell Triceps Press To Chin", category: "strength", equipment: "e-z curl bar", primaryMuscles: ["triceps"] }), "skull_crusher");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Decline Barbell Bench Press", category: "strength", equipment: "barbell", primaryMuscles: ["chest"] }), "bench_press");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Squat with Bands", category: "powerlifting", equipment: "barbell", primaryMuscles: ["quadriceps"] }), "barbell_squat");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Cable Iron Cross", category: "strength", equipment: "cable", primaryMuscles: ["chest"] }), "chest_fly");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Scissors Jump", category: "plyometrics", equipment: "body only", primaryMuscles: ["quadriceps"] }), "cardio_run_cycle");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Knee/Hip Raise On Parallel Bars", category: "strength", equipment: "other", primaryMuscles: ["abdominals"] }), "leg_raise_dragon");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "One-Arm Side Laterals", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "lateral_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Dumbbell Raise", category: "strength", equipment: "dumbbell", primaryMuscles: ["shoulders"] }), "front_raise");
assert.strictEqual(demoCtx.resolveArchetypeKey({ name: "Standing Bent-Over One-Arm Dumbbell Triceps Extension", category: "strength", equipment: "dumbbell", primaryMuscles: ["triceps"] }), "tricep_kickback");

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
"""
    res = subprocess.run(
        ["node", "-e", node_test, str(ENGINE_JS), str(BODY_METRICS_JS), str(DEMO_ENGINE_JS), str(MANNEQUIN_ENGINE_JS)],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        raise AssertionError(f"Engine unit tests failed:\n{res.stderr}\n{res.stdout}")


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
        assert res_plain["ok"] and res_plain["vaultRelDir"] == "Attachments/Body_Tracker"

        res_local = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", "", "--storage-mode", "auto",
        ], text=True))
        assert res_local["ok"] and res_local["source"] == "local-fallback" and res_local["inVault"] is False

        custom_rel = json.loads(subprocess.check_output([
            sys.executable, str(HELPER), "resolve-photos-dir",
            "--photos-dir", str(photos_dir), "--vault", str(vault_media),
            "--storage-mode", "custom", "--custom-dir", "90_System/MyBodyPhotos",
        ], text=True))
        assert custom_rel["ok"] and custom_rel["source"] == "custom" and custom_rel["inVault"] is True
        assert custom_rel["vaultRelDir"] == "90_System/MyBodyPhotos"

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

    # ExerciseDemoEngine.js mirror parity between exercises_tracker and nexus
    ex_demo_js = ROOT / "plugins/exercises_tracker/modules/dashboard/components/ExerciseDemoEngine.js"
    nx_demo_js = ROOT / "plugins/nexus/modules/nexus/components/ExerciseDemoEngine.js"
    assert ex_demo_js.read_bytes() == nx_demo_js.read_bytes(), "ExerciseDemoEngine.js out of sync between exercises_tracker and nexus"


def main() -> None:
    env_check = os.environ.get("QT_QPA_PLATFORM", "offscreen")
    _ = env_check
    run_engine_unit_tests()
    run_photo_helper_security_tests()
    run_qml_memory_and_timer_contract_checks()
    print(
        "EXERCISES_TRACKER_UNIT_PASS engine CRUD/streak/volume/search/planner-reconcile, legacy migration parity, "
        "TimerService Edgebar sync, Nexus exercise-detail/scan security, bounded Image sourceSize & removed tab jumps"
    )


if __name__ == "__main__":
    main()
