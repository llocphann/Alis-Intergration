.pragma library

var SCHEMA_VERSION = 1;
var KG_TO_LB = 2.20462262185;

function kgToDisplayWeight(kgVal, unit) {
    var kg = Number(kgVal) || 0;
    if (unit === "lb")
        return Math.round(kg * KG_TO_LB * 10) / 10;
    return Math.round(kg * 10) / 10;
}

function displayWeightToKg(displayVal, unit) {
    var v = Number(displayVal) || 0;
    if (v <= 0)
        return 0;
    if (unit === "lb")
        return Math.round((v / KG_TO_LB) * 100) / 100;
    return Math.round(v * 100) / 100;
}

function formatWeight(kgVal, unit, decimals) {
    var u = unit === "lb" ? "lb" : "kg";
    var raw = u === "lb" ? ((Number(kgVal) || 0) * KG_TO_LB) : (Number(kgVal) || 0);
    var dec = Number.isFinite(Number(decimals)) ? Math.max(0, Math.min(2, Math.round(Number(decimals)))) : 1;
    var factor = Math.pow(10, dec);
    var val = Math.round(raw * factor) / factor;
    return (dec > 0 ? val.toFixed(dec) : String(Math.round(val))) + " " + u;
}

var CATEGORIES = [
    { id: "chest", label: "Chest", icon: "fitness_center" },
    { id: "back", label: "Back", icon: "accessibility_new" },
    { id: "shoulders", label: "Shoulders", icon: "sports_gymnastics" },
    { id: "legs", label: "Legs", icon: "directions_run" },
    { id: "arms", label: "Arms", icon: "exercise" },
    { id: "core", label: "Core", icon: "self_improvement" },
    { id: "cardio", label: "Cardio", icon: "monitor_heart" },
    { id: "mobility", label: "Mobility", icon: "spa" }
];

var ROUTINE_TEMPLATES = {
    upper_1: {
        id: "upper_1",
        label: "Upper 1",
        title: "Upper 1 — Chest · Back · Shoulders · Arms",
        sessionNote: "50-60m · Warm-up: joint rotations (2m) -> 20 Band Pull-Aparts (5 kg) -> 1-2 light warm-up sets (50%/75%) on first lift.",
        exercises: [
            { name: "Dips", category: "chest", sets: 4, reps: "8-12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Dip bars + Vest", notes: "RIR 1-2 · add vest at 12 reps" },
            { name: "Inverted Row", category: "back", sets: 4, reps: "8-12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Dip bars + Vest", notes: "Pronated grip · RIR 1-2" },
            { name: "Overhead Dumbbell Press", category: "shoulders", sets: 3, reps: "8-12", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 120, equipment: "Dumbbell", notes: "RIR 1-2" },
            { name: "One-Arm Dumbbell Row", category: "back", sets: 3, reps: "10-12/side", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 90, equipment: "Dumbbell", notes: "RIR 1-2" },
            { name: "Lateral Raise", category: "shoulders", sets: 3, reps: "12-20", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, equipment: "Dumbbell / Band 5-10 kg", notes: "RIR 0-1" },
            { name: "Supinated Band Pull-Apart", category: "shoulders", sets: 3, reps: "15-20", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Band 5-10 kg", notes: "1s hold at squeeze · RIR 1" },
            { name: "Dumbbell Bicep Curl", category: "arms", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 0, supersetId: "ss-u1-1", equipment: "Dumbbell", notes: "Superset 7A · no rest · RIR 0-1" },
            { name: "Band Triceps Pushdown / Overhead DB Ext", category: "arms", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, supersetId: "ss-u1-1", equipment: "Band 10 kg / Dumbbell", notes: "Superset 7B · RIR 0-1" }
        ]
    },
    lower_1: {
        id: "lower_1",
        label: "Lower 1",
        title: "Lower 1 — Quads · Hamstrings · Calves · Abs",
        sessionNote: "50-60m · Warm-up: joint rotations (2m) -> 20 Band Pull-Aparts (5 kg) -> 1-2 light warm-up sets (50%/75%) on first lift.",
        exercises: [
            { name: "Bulgarian Split Squat", category: "legs", sets: 4, reps: "8-12/leg", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Dumbbell + Vest 15 kg", notes: "RIR 1-2" },
            { name: "Dumbbell Romanian Deadlift", category: "legs", sets: 4, reps: "8-12", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Dumbbell (+ Vest)", notes: "RIR 1-2" },
            { name: "Goblet Squat", category: "legs", sets: 3, reps: "10-15", weight: 15, weightUnit: "kg", durationSec: 0, restSec: 120, equipment: "Vest 15 kg + Dumbbell", notes: "3s down, 1s hold · RIR 1-2" },
            { name: "Single-Leg Glute Bridge", category: "legs", sets: 3, reps: "12-15/leg", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90, equipment: "Dumbbell + Mat", notes: "RIR 1" },
            { name: "Single-Leg Standing Calf Raise", category: "legs", sets: 4, reps: "12-20/leg", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Dumbbell + Vest", notes: "RIR 0-1" },
            { name: "Support Straight-Leg Raise", category: "core", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, equipment: "Dip bars", notes: "Straight legs, slight pelvic tuck · RIR 1" }
        ]
    },
    core_a: {
        id: "core_a",
        label: "Core A",
        title: "Core A + Jump Rope",
        sessionNote: "25-35m · Warm-up: shoulder/wrist/hip rotations (3m) -> Core circuit (3 rounds, RIR 1-2, 45-60s rest) -> 2-3m transition + ankle/calf prep -> Jump rope.",
        exercises: [
            { name: "Support Straight-Leg Raise", category: "core", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Dip bars", notes: "Circuit · slight pelvic tuck · RIR 1-2" },
            { name: "Plank Dumbbell Pull-Through", category: "core", sets: 3, reps: "12-15/side", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Dumbbell + Mat", notes: "Circuit · RIR 1-2" },
            { name: "Side Plank", category: "core", sets: 3, reps: "30-45s/side", weight: 0, weightUnit: "kg", durationSec: 45, restSec: 45, equipment: "Mat (+ Vest)", notes: "Circuit · RIR 1-2" },
            { name: "Dumbbell Dead Bug", category: "core", sets: 3, reps: "10-12/side", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Dumbbell + Mat", notes: "Circuit · RIR 1-2" },
            { name: "Jump Rope Intervals", category: "cardio", sets: 8, reps: "60s", weight: 0, weightUnit: "kg", durationSec: 60, restSec: 45, equipment: "Jump rope", notes: "8-10 sets: 60s moderate-fast / 30-60s rest" }
        ]
    },
    upper_2: {
        id: "upper_2",
        label: "Upper 2",
        title: "Upper 2 — Push-Up · Pull · Shoulders · Arms",
        sessionNote: "50-60m · Warm-up: joint rotations (2m) -> 20 Band Pull-Aparts (5 kg) -> 1-2 light warm-up sets (50%/75%) on first lift.",
        exercises: [
            { name: "Deficit Push-Up", category: "chest", sets: 4, reps: "8-15", weight: 15, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Low parallettes + Vest 15 kg", notes: "Deep ROM · RIR 1-2" },
            { name: "Supinated Inverted Row", category: "back", sets: 4, reps: "8-12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 150, equipment: "Dip bars + Vest", notes: "Supinated grip · RIR 1-2" },
            { name: "Pike Push-Up", category: "shoulders", sets: 3, reps: "6-12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 120, equipment: "Low parallettes", notes: "Elevate feet when ready · RIR 1-2" },
            { name: "Band Straight-Arm Pulldown / DB Pullover", category: "back", sets: 3, reps: "12-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90, equipment: "Band 10 kg / Dumbbell", notes: "RIR 1" },
            { name: "Bent-Over Rear Delt Fly", category: "shoulders", sets: 3, reps: "12-20", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, equipment: "Dumbbell", notes: "RIR 0-1" },
            { name: "Dumbbell Hammer Curl", category: "arms", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 0, supersetId: "ss-u2-1", equipment: "Dumbbell", notes: "Superset 6A · no rest · RIR 0-1" },
            { name: "Close-Grip Parallettes Push-Up", category: "arms", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, supersetId: "ss-u2-1", equipment: "Low parallettes", notes: "Superset 6B · RIR 0-1" }
        ]
    },
    lower_2: {
        id: "lower_2",
        label: "Lower 2",
        title: "Lower 2 — Hamstrings · Glutes · Quads · Abs",
        sessionNote: "50-60m · Warm-up: joint rotations (2m) -> 20 Band Pull-Aparts (5 kg) -> 1-2 light warm-up sets (50%/75%) on first lift.",
        exercises: [
            { name: "B-Stance / Single-Leg DB RDL", category: "legs", sets: 4, reps: "8-12/leg", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 120, equipment: "Dumbbell", notes: "RIR 1-2" },
            { name: "Reverse Lunge", category: "legs", sets: 4, reps: "10-12/leg", weight: 15, weightUnit: "kg", durationSec: 0, restSec: 120, equipment: "Vest 15 kg + Dumbbell", notes: "RIR 1-2" },
            { name: "Heel-Elevated Goblet Squat / Assisted Sissy Squat", category: "legs", sets: 3, reps: "10-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90, equipment: "Dumbbell / Dip bars", notes: "RIR 1" },
            { name: "Band Leg Curl / Hamstring Walkout", category: "legs", sets: 3, reps: "12-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, equipment: "Band 10 kg + Mat", notes: "RIR 0-1" },
            { name: "Single-Leg Calf Raise", category: "legs", sets: 4, reps: "12-20/leg", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Dumbbell + Vest", notes: "RIR 0-1" },
            { name: "Band Crunch / Weighted Crunch", category: "core", sets: 3, reps: "12-15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75, equipment: "Band 10 kg / Dumbbell + Mat", notes: "RIR 1" }
        ]
    },
    core_b: {
        id: "core_b",
        label: "Core B",
        title: "Core B + Jump Rope",
        sessionNote: "25-35m · Warm-up: shoulder/wrist/hip rotations (3m) -> Core circuit (3 rounds, RIR 1-2, 45-60s rest) -> 2-3m transition + ankle/calf prep -> Steady jump rope.",
        exercises: [
            { name: "Tuck L-Sit / Full L-Sit Hold", category: "core", sets: 3, reps: "15-30s", weight: 0, weightUnit: "kg", durationSec: 25, restSec: 60, equipment: "Low parallettes / Dip bars", notes: "Circuit · RIR 1-2" },
            { name: "Hollow Body Hold", category: "core", sets: 3, reps: "30-45s", weight: 0, weightUnit: "kg", durationSec: 40, restSec: 45, equipment: "Mat", notes: "Circuit · RIR 1-2" },
            { name: "Suitcase Carry / Static Hold", category: "core", sets: 3, reps: "30-45s/side", weight: 24, weightUnit: "kg", durationSec: 40, restSec: 60, equipment: "Dumbbell", notes: "Circuit · 1-arm · RIR 1-2" },
            { name: "Band Woodchopper", category: "core", sets: 3, reps: "12-15/side", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60, equipment: "Band 5-10 kg (anchored)", notes: "Circuit · RIR 1-2" },
            { name: "Jump Rope Steady", category: "cardio", sets: 5, reps: "2m", weight: 0, weightUnit: "kg", durationSec: 120, restSec: 60, equipment: "Jump rope", notes: "5 sets: 2m steady / 1m rest (or 15m steady)" }
        ]
    },
    push: {
        id: "push",
        label: "Push",
        title: "Push Strength",
        exercises: [
            { name: "Barbell Bench Press", category: "chest", sets: 4, reps: "8", weight: 60, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Overhead Barbell Press", category: "shoulders", sets: 3, reps: "10", weight: 35, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Incline Dumbbell Press", category: "chest", sets: 3, reps: "10", weight: 22, weightUnit: "kg", durationSec: 0, restSec: 75 },
            { name: "Cable Triceps Pushdown", category: "arms", sets: 3, reps: "12", weight: 25, weightUnit: "kg", durationSec: 0, restSec: 60 }
        ]
    },
    pull: {
        id: "pull",
        label: "Pull",
        title: "Pull & Back",
        exercises: [
            { name: "Pull-Ups / Lat Pulldown", category: "back", sets: 4, reps: "8", weight: 55, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Barbell Bent-Over Row", category: "back", sets: 4, reps: "10", weight: 55, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Face Pulls", category: "shoulders", sets: 3, reps: "15", weight: 20, weightUnit: "kg", durationSec: 0, restSec: 60 },
            { name: "Incline Dumbbell Curl", category: "arms", sets: 3, reps: "12", weight: 14, weightUnit: "kg", durationSec: 0, restSec: 60 }
        ]
    },
    legs: {
        id: "legs",
        label: "Legs",
        title: "Legs & Lower Body",
        exercises: [
            { name: "Barbell Back Squat", category: "legs", sets: 4, reps: "8", weight: 80, weightUnit: "kg", durationSec: 0, restSec: 120 },
            { name: "Romanian Deadlift", category: "legs", sets: 3, reps: "10", weight: 70, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Walking Dumbbell Lunges", category: "legs", sets: 3, reps: "12", weight: 16, weightUnit: "kg", durationSec: 0, restSec: 75 },
            { name: "Standing Calf Raise", category: "legs", sets: 4, reps: "15", weight: 50, weightUnit: "kg", durationSec: 0, restSec: 60 }
        ]
    },
    core: {
        id: "core",
        label: "Core",
        title: "Core & Stability",
        exercises: [
            { name: "Hanging Leg Raise", category: "core", sets: 3, reps: "12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60 },
            { name: "Plank Hold", category: "core", sets: 3, reps: "1", weight: 0, weightUnit: "kg", durationSec: 60, restSec: 45 },
            { name: "Cable Woodchopper", category: "core", sets: 3, reps: "12", weight: 15, weightUnit: "kg", durationSec: 0, restSec: 60 },
            { name: "Ab Wheel Rollout", category: "core", sets: 3, reps: "10", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60 }
        ]
    },
    cardio: {
        id: "cardio",
        label: "Cardio",
        title: "Cardio & Conditioning",
        exercises: [
            { name: "Zone 2 Run / Cycling", category: "cardio", sets: 1, reps: "1", weight: 0, weightUnit: "kg", durationSec: 1800, restSec: 60 },
            { name: "Rowing Intervals", category: "cardio", sets: 4, reps: "1", weight: 0, weightUnit: "kg", durationSec: 180, restSec: 60 },
            { name: "Jump Rope Finisher", category: "cardio", sets: 3, reps: "1", weight: 0, weightUnit: "kg", durationSec: 120, restSec: 45 }
        ]
    },
    full_body: {
        id: "full_body",
        label: "Full Body",
        title: "Full Body Circuit",
        exercises: [
            { name: "Goblet Squat", category: "legs", sets: 3, reps: "12", weight: 24, weightUnit: "kg", durationSec: 0, restSec: 75 },
            { name: "Push-Ups", category: "chest", sets: 3, reps: "15", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 60 },
            { name: "Single-Arm Dumbbell Row", category: "back", sets: 3, reps: "12", weight: 22, weightUnit: "kg", durationSec: 0, restSec: 60 },
            { name: "Forearm Plank", category: "core", sets: 3, reps: "1", weight: 0, weightUnit: "kg", durationSec: 45, restSec: 45 }
        ]
    },
    rest: {
        id: "rest",
        label: "Rest",
        title: "Rest & Light Walk",
        sessionNote: "Full rest day · optional 20-30m light walk.",
        exercises: [
            { name: "Light Walk (Optional)", category: "cardio", sets: 1, reps: "20-30m", weight: 0, weightUnit: "kg", durationSec: 1500, restSec: 0, notes: "Optional easy recovery walk" }
        ]
    },
    calisthenics: {
        id: "calisthenics",
        label: "Calisthenics",
        title: "Calisthenics Strength & Skill",
        exercises: [
            { name: "Pull-Ups", category: "back", sets: 4, reps: "8", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Parallel Bar Dips", category: "chest", sets: 4, reps: "10", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Inverted Row", category: "back", sets: 3, reps: "12", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 75 },
            { name: "Pistol Squat", category: "legs", sets: 3, reps: "8", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "Handstand Push-Up", category: "shoulders", sets: 3, reps: "6", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 90 },
            { name: "L-Sit Hold", category: "core", sets: 3, reps: "1", weight: 0, weightUnit: "kg", durationSec: 30, restSec: 60 }
        ]
    },
    custom: {
        id: "custom",
        label: "Custom",
        title: "Custom Workout",
        exercises: []
    }
};

var DEFAULT_WEEKLY_TEMPLATES = {
    "1": "upper_1",
    "2": "lower_1",
    "3": "core_a",
    "4": "upper_2",
    "5": "lower_2",
    "6": "core_b",
    "0": "rest"
};

function pad2(n) {
    return String(Math.max(0, Math.floor(Number(n) || 0))).padStart(2, "0");
}

function formatDateStr(value) {
    if (typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value.trim()))
        return value.trim();
    var d = value instanceof Date ? value : new Date(value || Date.now());
    if (!Number.isFinite(d.getTime()))
        d = new Date();
    return String(d.getFullYear()) + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
}

function parseLocalDate(dateStr) {
    var clean = formatDateStr(dateStr);
    var parts = clean.split("-");
    return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0, 0);
}

function addDaysStr(dateStr, deltaDays) {
    var d = parseLocalDate(dateStr);
    d.setDate(d.getDate() + Math.trunc(Number(deltaDays) || 0));
    return formatDateStr(d);
}

function weekdayForDateStr(dateStr) {
    return parseLocalDate(dateStr).getDay();
}

function normalizeHm(value, fallback) {
    var raw = String(value || "").trim();
    var m = raw.match(/^(\d{1,2}):(\d{2})$/);
    if (!m)
        return fallback || "18:00";
    var hh = Math.max(0, Math.min(23, Number(m[1])));
    var mm = Math.max(0, Math.min(59, Number(m[2])));
    return pad2(hh) + ":" + pad2(mm);
}

function normalizeStringList(raw) {
    if (Array.isArray(raw)) {
        var seen = {};
        var out = [];
        for (var i = 0; i < raw.length; i++) {
            var item = String(raw[i] || "").trim();
            var low = item.toLowerCase();
            if (item && !seen[low]) {
                seen[low] = true;
                out.push(item);
            }
        }
        return out;
    }
    var s = String(raw || "").trim();
    if (!s)
        return [];
    return normalizeStringList(s.split(/[,;]/));
}

function fallbackMusclesForCategory(category) {
    var c = normalizeCategory(category);
    if (c === "chest") return ["chest"];
    if (c === "back") return ["lats", "middle back"];
    if (c === "shoulders") return ["shoulders"];
    if (c === "legs") return ["quadriceps", "hamstrings", "glutes"];
    if (c === "arms") return ["biceps", "triceps"];
    if (c === "core") return ["abdominals"];
    if (c === "cardio") return ["quadriceps", "calves"];
    if (c === "mobility") return ["hamstrings", "lower back"];
    return ["chest"];
}

function normalizeCategory(value) {
    var raw = String(value || "").trim().toLowerCase().replace(/_/g, " ");
    for (var i = 0; i < CATEGORIES.length; i++) {
        if (CATEGORIES[i].id === raw)
            return raw;
    }
    if (raw === "pectorals" || raw === "pecs")
        return "chest";
    if (raw === "quadriceps" || raw === "hamstrings" || raw === "glutes" || raw === "calves" || raw === "adductors" || raw === "abductors")
        return "legs";
    if (raw === "lats" || raw === "traps" || raw === "middle back" || raw === "lower back" || raw === "upper back")
        return "back";
    if (raw === "delts" || raw === "deltoids" || raw === "neck")
        return "shoulders";
    if (raw === "biceps" || raw === "triceps" || raw === "forearms")
        return "arms";
    if (raw === "abdominals" || raw === "abs")
        return "core";
    return "chest";
}

function isCustomTemplateId(value) {
    return /^custom-[a-z0-9_-]{1,56}$/i.test(String(value || "").trim());
}

function findCustomTemplate(state, templateId) {
    var tid = String(templateId || "").trim();
    if (!tid || !state || !Array.isArray(state.customTemplates))
        return null;
    for (var i = 0; i < state.customTemplates.length; i++) {
        var tpl = state.customTemplates[i];
        if (tpl && tpl.id === tid)
            return tpl;
    }
    return null;
}

function normalizeWeeklySlot(value, customTemplates) {
    var raw = String(value || "").trim();
    if (isCustomTemplateId(raw)) {
        if (!Array.isArray(customTemplates))
            return raw;
        for (var i = 0; i < customTemplates.length; i++) {
            if (customTemplates[i] && customTemplates[i].id === raw)
                return raw;
        }
        return "custom";
    }
    return normalizeRoutine(raw);
}

function normalizeRoutine(value) {
    var raw = String(value || "").trim().toLowerCase().replace(/[\s-]+/g, "_");
    if (Object.prototype.hasOwnProperty.call(ROUTINE_TEMPLATES, raw))
        return raw;
    if (raw === "recovery" || raw === "mobility")
        return "rest";
    if (raw === "fullbody")
        return "full_body";
    return "custom";
}

function defaultRoutineForDate(state, dateStr) {
    var wd = String(weekdayForDateStr(dateStr));
    var map = (state && state.weeklyTemplates && typeof state.weeklyTemplates === "object")
        ? state.weeklyTemplates : DEFAULT_WEEKLY_TEMPLATES;
    return normalizeWeeklySlot(map[wd] || DEFAULT_WEEKLY_TEMPLATES[wd] || "push", state ? state.customTemplates : null);
}

function defaultTitleForRoutine(routine, state) {
    var customTpl = findCustomTemplate(state, routine);
    if (customTpl)
        return String(customTpl.title || customTpl.label || "Custom Workout");
    var key = normalizeRoutine(routine);
    return (ROUTINE_TEMPLATES[key] && ROUTINE_TEMPLATES[key].title) || "Workout Session";
}

function normalizePreferences(raw) {
    var src = (raw && typeof raw === "object" && !Array.isArray(raw)) ? raw : {};
    var out = Object.assign({}, src);
    out.weightUnit = src.weightUnit === "lb" ? "lb" : "kg";
    var defSets = Math.round(Number(src.defaultSets));
    out.defaultSets = Number.isFinite(defSets) && defSets > 0 ? Math.min(30, defSets) : 3;
    var rest = Math.round(Number(src.defaultRestSeconds));
    out.defaultRestSeconds = Number.isFinite(rest) ? Math.max(15, Math.min(600, rest)) : 90;
    out.autoStartRestOnSet = src.autoStartRestOnSet !== false;
    out.autoSyncPlanner = src.autoSyncPlanner !== false;
    out.showInNexus = src.showInNexus !== false;
    var hr = Math.round(Number(src.workoutDefaultHour));
    out.workoutDefaultHour = Number.isFinite(hr) ? Math.max(0, Math.min(23, hr)) : 18;
    var dur = Math.round(Number(src.workoutDefaultDurationMin));
    out.workoutDefaultDurationMin = Number.isFinite(dur) ? Math.max(15, Math.min(240, dur)) : 60;
    var rem = Math.round(Number(src.workoutReminderMinutes));
    out.workoutReminderMinutes = Number.isFinite(rem) ? Math.max(0, Math.min(1440, rem)) : 15;
    out.bodyPhotosStorageMode = src.bodyPhotosStorageMode === "custom" ? "custom" : "auto";
    out.bodyPhotosCustomDir = String(src.bodyPhotosCustomDir || "").trim().slice(0, 500);
    out.defaultGalleryMode = (src.defaultGalleryMode === "compare" || src.defaultGalleryMode === "progress" || src.defaultGalleryMode === "body3d")
        ? src.defaultGalleryMode
        : "body3d";
    out.showBodyMetrics = src.showBodyMetrics !== false;
    out.demoMode = "3d";
    out.targetMuscleDisplayMode = (String(src.targetMuscleDisplayMode || "").trim().toLowerCase() === "2d") ? "2d" : "3d";
    out.syncWeightWithJournal = src.syncWeightWithJournal !== false;
    return out;
}

function normalizeBodyProfile(raw) {
    var src = (raw && typeof raw === "object" && !Array.isArray(raw)) ? raw : {};
    var out = Object.assign({}, src);
    var by = Math.round(Number(src.birthYear !== undefined ? src.birthYear : src.birth_year));
    var currentYr = new Date().getFullYear();
    out.birthYear = (Number.isFinite(by) && by >= 1900 && by <= currentYr) ? by : 0;
    out.gender = String(src.gender || "").trim().toLowerCase() === "female" ? "female" : "male";
    var h = Number(src.heightCm !== undefined ? src.heightCm : src.height_cm);
    out.heightCm = (Number.isFinite(h) && h >= 50 && h <= 250) ? Math.round(h * 10) / 10 : 0;
    var std = String(src.bmiStandard || "").trim().toLowerCase();
    out.bmiStandard = (std === "who" || std === "international") ? "who" : "asian";
    return out;
}

function normalizeSetType(val) {
    var s = String(val || "").trim().toLowerCase().replace(/[\s-]+/g, "_");
    if (s === "dropset" || s === "drop" || s === "drop_set")
        return "dropset";
    return "normal";
}

function suggestDropWeight(prevWeight) {
    var w = Number(prevWeight);
    if (!Number.isFinite(w) || w <= 0)
        return 0;
    return Math.max(0.5, Math.round((w * 0.80) * 2) / 2);
}

function getSetDisplayLabel(ex, idx) {
    var i = Math.max(0, Math.trunc(Number(idx) || 0));
    var logs = (ex && Array.isArray(ex.setLogs)) ? ex.setLogs : null;
    if (!logs || logs.length === 0)
        return "S" + String(i + 1);
    var targetType = (logs[i] && normalizeSetType(logs[i].setType)) || "normal";
    var count = 0;
    for (var k = 0; k <= i; k++) {
        var t = (logs[k] && normalizeSetType(logs[k].setType)) || "normal";
        if (t === targetType)
            count++;
    }
    return (targetType === "dropset" ? "D" : "S") + String(count);
}

function hasDropSet(ex) {
    if (!ex || !Array.isArray(ex.setLogs))
        return false;
    for (var i = 0; i < ex.setLogs.length; i++) {
        if (ex.setLogs[i] && normalizeSetType(ex.setLogs[i].setType) === "dropset")
            return true;
    }
    return false;
}

function normalizeSupersetId(val) {
    var s = String(val || "").trim();
    return /^[A-Za-z0-9_-]{1,48}$/.test(s) ? s : "";
}

function _supersetGroupLetter(groupIndex) {
    var n = Math.max(0, Math.trunc(Number(groupIndex) || 0));
    var letters = "";
    var x = n;
    do {
        letters = String.fromCharCode(65 + (x % 26)) + letters;
        x = Math.floor(x / 26) - 1;
    } while (x >= 0);
    return letters;
}

function _normalizeDaySupersets(exercises) {
    if (!Array.isArray(exercises) || exercises.length === 0)
        return [];
    var counts = {};
    for (var i = 0; i < exercises.length; i++) {
        var ex = exercises[i];
        if (!ex)
            continue;
        var ss = normalizeSupersetId(ex.supersetId);
        if (ss) {
            ex.supersetId = ss;
            counts[ss] = (counts[ss] || 0) + 1;
        } else {
            delete ex.supersetId;
        }
    }
    for (var j = 0; j < exercises.length; j++) {
        var ex2 = exercises[j];
        if (ex2 && ex2.supersetId && (counts[ex2.supersetId] || 0) < 2)
            delete ex2.supersetId;
    }
    var out = [];
    var emittedGroup = {};
    for (var k = 0; k < exercises.length; k++) {
        var item = exercises[k];
        if (!item)
            continue;
        var g = item.supersetId;
        if (!g) {
            out.push(item);
        } else if (!emittedGroup[g]) {
            emittedGroup[g] = true;
            for (var m = k; m < exercises.length; m++) {
                if (exercises[m] && exercises[m].supersetId === g)
                    out.push(exercises[m]);
            }
        }
    }
    return out;
}

function computeSupersetMeta(exercises) {
    var meta = {};
    if (!Array.isArray(exercises) || exercises.length === 0)
        return meta;
    var groupOrder = [];
    var groupMembers = {};
    for (var i = 0; i < exercises.length; i++) {
        var ex = exercises[i];
        var ss = ex ? normalizeSupersetId(ex.supersetId) : "";
        if (!ss)
            continue;
        if (!groupMembers[ss]) {
            groupMembers[ss] = [];
            groupOrder.push(ss);
        }
        groupMembers[ss].push(ex);
    }
    var validGroupIndex = 0;
    for (var g = 0; g < groupOrder.length; g++) {
        var gid = groupOrder[g];
        var members = groupMembers[gid];
        if (members.length < 2)
            continue;
        var letter = _supersetGroupLetter(validGroupIndex);
        var memberIds = members.map(function(m) { return String(m.id); });
        for (var p = 0; p < members.length; p++) {
            var mId = String(members[p].id);
            meta[mId] = {
                supersetId: gid,
                groupIndex: validGroupIndex,
                groupLetter: letter,
                posInGroup: p,
                groupSize: members.length,
                code: letter + String(p + 1),
                isFirst: p === 0,
                isLast: p === members.length - 1,
                memberIds: memberIds.slice()
            };
        }
        validGroupIndex++;
    }
    return meta;
}

function _resolveSetWeight(sl, exWeight) {
    if (sl && sl.weight !== undefined && sl.weight !== null && String(sl.weight).trim() !== "") {
        var n = Number(sl.weight);
        if (Number.isFinite(n) && n >= 0)
            return n;
    }
    var fallback = Number(exWeight);
    return (Number.isFinite(fallback) && fallback >= 0) ? fallback : 0;
}

function _parseRepCountForLoad(repsStr) {
    var s = String(repsStr || "").trim();
    if (!s)
        return 1;
    if (/^\d+(?:\.\d+)?(?:\s*-\s*\d+(?:\.\d+)?)?\s*(?:s|sec|secs|seconds|m|min|mins|minutes)(?:\b|\/|$)/i.test(s))
        return 0;
    var m = s.match(/\d+/);
    return m ? Math.max(1, Number(m[0])) : 1;
}

function _buildDropSetLogs(setsCount, baseReps, baseWeight, doneCount) {
    var count = Math.max(1, Math.min(30, Math.round(Number(setsCount) || 1)));
    var logs = [];
    var curW = (Number.isFinite(Number(baseWeight)) && Number(baseWeight) > 0)
        ? Math.round(Number(baseWeight) * 100) / 100
        : 0;
    for (var k = 0; k < count; k++) {
        var isDrop = count === 1 ? true : (k > 0);
        if (k > 0)
            curW = suggestDropWeight(curW);
        logs.push({
            reps: String(baseReps || "10"),
            weight: curW,
            done: k < (Number(doneCount) || 0),
            setType: isDrop ? "dropset" : "normal"
        });
    }
    return logs;
}

function normalizeExercise(raw, fallbackIndex, defaultUnit, defaultRest) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return null;
    var name = String(raw.name || raw.title || "").trim();
    if (!name.length)
        return null;
    var out = Object.assign({}, raw);
    out.id = String(raw.id || ("ex-" + String(fallbackIndex || 1)));
    out.name = name.slice(0, 120);
    var pMuscles = normalizeStringList(raw.primaryMuscles !== undefined ? raw.primaryMuscles : raw.muscleGroup);
    var sMuscles = normalizeStringList(raw.secondaryMuscles);
    var catSource = raw.category || (pMuscles.length > 0 ? pMuscles[0] : "") || raw.muscleGroup || inferCategoryFromName(name);
    out.category = normalizeCategory(catSource);
    var sets = Math.round(Number(raw.sets));
    var inferredSets = (Array.isArray(raw.setLogs) && raw.setLogs.length > 0)
        ? Math.min(30, raw.setLogs.length)
        : 3;
    out.sets = Number.isFinite(sets) && sets > 0 ? Math.min(30, sets) : inferredSets;
    out.reps = String(raw.reps !== undefined && raw.reps !== null && String(raw.reps).trim() !== "" ? raw.reps : "10").trim().slice(0, 24);
    var weight = Number(raw.weight);
    out.weight = Number.isFinite(weight) && weight >= 0 ? Math.round(weight * 100) / 100 : 0;
    out.weightUnit = (raw.weightUnit === "lb" || raw.weightUnit === "kg") ? raw.weightUnit : (defaultUnit || "kg");
    var durSec = Math.round(Number(raw.durationSec !== undefined ? raw.durationSec : (Number(raw.durationMin) > 0 ? Number(raw.durationMin) * 60 : 0)));
    out.durationSec = Number.isFinite(durSec) && durSec >= 0 ? Math.min(28800, durSec) : 0;
    var hasExplicitRest = raw.restSec !== undefined && raw.restSec !== null && String(raw.restSec).trim() !== "";
    var restSec = hasExplicitRest ? Math.round(Number(raw.restSec)) : NaN;
    out.restSec = Number.isFinite(restSec) && restSec >= 0 ? Math.min(600, restSec) : (defaultRest || 90);
    out.completed = raw.completed === true;
    var cSets = Math.round(Number(raw.completedSets));
    if (out.completed) {
        out.completedSets = out.sets;
    } else if (Number.isFinite(cSets) && cSets >= 0) {
        out.completedSets = Math.min(out.sets, cSets);
        if (out.completedSets >= out.sets && out.sets > 0)
            out.completed = true;
    } else {
        out.completedSets = 0;
    }
    out.completedAt = out.completed ? String(raw.completedAt || "") : "";
    var ssId = normalizeSupersetId(raw.supersetId);
    if (ssId)
        out.supersetId = ssId;
    else
        delete out.supersetId;
    var rawSetStyle = normalizeSetType(raw.setStyle);
    delete out.setStyle;
    if (Array.isArray(raw.setLogs) && raw.setLogs.length > 0) {
        var normLogs = [];
        for (var sl = 0; sl < raw.setLogs.length && sl < 30; sl++) {
            var entry = raw.setLogs[sl];
            if (!entry || typeof entry !== "object")
                continue;
            var rawSwStr = (entry.weight !== undefined && entry.weight !== null) ? String(entry.weight).trim() : "";
            var sw = rawSwStr !== "" ? Number(rawSwStr.replace(",", ".")) : NaN;
            normLogs.push(Object.assign({}, entry, {
                reps: String(entry.reps !== undefined && entry.reps !== null && String(entry.reps).trim() !== "" ? entry.reps : out.reps).trim().slice(0, 24),
                weight: Number.isFinite(sw) && sw >= 0 ? Math.round(sw * 100) / 100 : out.weight,
                done: entry.done === true,
                setType: normalizeSetType(entry.setType)
            }));
        }
        if (normLogs.length > 0) {
            var allFalse = normLogs.every(function(l) { return l.done !== true; });
            var legacyCompletedDesync = raw.completed === true && out.completedSets >= out.sets && allFalse;
            if (legacyCompletedDesync) {
                for (var lf = 0; lf < normLogs.length; lf++)
                    normLogs[lf].done = true;
            }
            if (normLogs.length > out.sets) {
                normLogs = normLogs.slice(0, out.sets);
            } else {
                while (normLogs.length < out.sets) {
                    normLogs.push({
                        reps: out.reps,
                        weight: out.weight,
                        done: legacyCompletedDesync,
                        setType: "normal"
                    });
                }
            }
            var syncedDone = 0;
            for (var sd = 0; sd < normLogs.length; sd++) {
                if (normLogs[sd].done === true)
                    syncedDone++;
            }
            out.setLogs = normLogs;
            out.completedSets = syncedDone;
            out.completed = out.sets > 0 && syncedDone >= out.sets;
            out.completedAt = out.completed ? String(raw.completedAt || "") : "";
        } else {
            delete out.setLogs;
        }
    } else if (rawSetStyle === "dropset") {
        out.setLogs = _buildDropSetLogs(out.sets, out.reps, out.weight, out.completedSets);
    } else {
        delete out.setLogs;
    }
    out.notes = String(raw.notes || "").slice(0, 400);
    if (raw.nexusRelPath && String(raw.nexusRelPath).trim().length > 0)
        out.nexusRelPath = String(raw.nexusRelPath).trim().slice(0, 300);
    else
        delete out.nexusRelPath;
    if (raw.equipment)
        out.equipment = String(raw.equipment).trim().slice(0, 80);
    if (raw.level)
        out.level = String(raw.level).trim().slice(0, 60);
    if (raw.force)
        out.force = String(raw.force).trim().slice(0, 60);
    if (raw.mechanic)
        out.mechanic = String(raw.mechanic).trim().slice(0, 60);
    if (pMuscles.length > 0)
        out.primaryMuscles = pMuscles;
    if (sMuscles.length > 0)
        out.secondaryMuscles = sMuscles;
    if (raw.previewUrl)
        out.previewUrl = String(raw.previewUrl).trim().slice(0, 500);
    if (raw.animationUrl)
        out.animationUrl = String(raw.animationUrl).trim().slice(0, 500);
    return out;
}

function normalizeDay(raw, dateStr, prefs, weeklyTemplates, customTemplates) {
    var cleanDate = formatDateStr(dateStr || (raw && raw.date));
    var src = (raw && typeof raw === "object" && !Array.isArray(raw)) ? raw : {};
    var out = Object.assign({}, src);
    var fallbackRoutine = defaultRoutineForDate({ weeklyTemplates: weeklyTemplates, customTemplates: customTemplates }, cleanDate);
    out.date = cleanDate;
    if (src.routine && isCustomTemplateId(src.routine)) {
        out.routine = normalizeWeeklySlot(src.routine, customTemplates);
        if (out.routine === "custom" && String(src.routine).trim().length > 0)
            out.routine = String(src.routine).trim();
    } else {
        out.routine = src.routine ? normalizeRoutine(src.routine) : fallbackRoutine;
    }
    var fallbackTitle = defaultTitleForRoutine(out.routine, { customTemplates: customTemplates });
    out.title = String(src.title || fallbackTitle).trim().slice(0, 120) || fallbackTitle;
    var evId = Number(src.plannerEventId);
    out.plannerEventId = (Number.isInteger(evId) && evId > 0) ? evId : 0;
    var defaultStart = pad2(prefs.workoutDefaultHour) + ":00";
    var endTotalMin = prefs.workoutDefaultHour * 60 + prefs.workoutDefaultDurationMin;
    var defaultEnd = pad2(Math.min(23, Math.floor(endTotalMin / 60))) + ":" + pad2(endTotalMin % 60);
    out.scheduledStart = normalizeHm(src.scheduledStart, defaultStart);
    out.scheduledEnd = normalizeHm(src.scheduledEnd, defaultEnd);
    out.sessionNote = String(src.sessionNote || "").slice(0, 1000);
    var rawList = Array.isArray(src.exercises) ? src.exercises : [];
    var exList = [];
    var seenIds = {};
    for (var i = 0; i < rawList.length; i++) {
        var norm = normalizeExercise(rawList[i], i + 1, prefs.weightUnit, prefs.defaultRestSeconds);
        if (!norm)
            continue;
        while (seenIds[norm.id])
            norm.id = norm.id + "-" + String(i + 1);
        seenIds[norm.id] = true;
        exList.push(norm);
    }
    out.exercises = _normalizeDaySupersets(exList);
    return out;
}

function _normCircum(val, minV, maxV) {
    var n = Number(val);
    if (!Number.isFinite(n) || n <= 0)
        return 0;
    if (n < minV || n > maxV)
        return 0;
    return Math.round(n * 10) / 10;
}

var CHECKIN_FIELD_BOUNDS = {
    weightKg: { label: "Weight", min: 20, max: 300, unit: "kg" },
    bodyFatPct: { label: "Body fat", min: 2, max: 60, unit: "%" },
    waistCm: { label: "Waist", min: 30, max: 200, unit: "cm" },
    neckCm: { label: "Neck", min: 20, max: 80, unit: "cm" },
    hipCm: { label: "Hip", min: 40, max: 200, unit: "cm" },
    chestCm: { label: "Chest", min: 40, max: 200, unit: "cm" },
    shouldersCm: { label: "Shoulders", min: 60, max: 220, unit: "cm" },
    armCm: { label: "Arm", min: 15, max: 80, unit: "cm" },
    thighCm: { label: "Thigh", min: 25, max: 120, unit: "cm" },
    calfCm: { label: "Calf", min: 15, max: 80, unit: "cm" }
};

function validateBodyCheckinInput(spec) {
    var s = (spec && typeof spec === "object") ? spec : {};
    var keys = Object.keys(CHECKIN_FIELD_BOUNDS);
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        var val = s[key];
        if (val === undefined || val === null || val === "")
            continue;
        var n = Number(val);
        if (!Number.isFinite(n))
            return { valid: false, field: key, error: CHECKIN_FIELD_BOUNDS[key].label + " must be a valid number" };
        if (n === 0)
            continue;
        var b = CHECKIN_FIELD_BOUNDS[key];
        if (n < b.min || n > b.max) {
            return {
                valid: false,
                field: key,
                error: b.label + " must be between " + b.min + " and " + b.max + " " + b.unit
            };
        }
    }
    return { valid: true, field: "", error: "" };
}

function normalizeCheckin(raw, fallbackIndex) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return null;
    var photoPath = String(raw.photoPath || "").trim();
    var note = String(raw.note || "").trim();
    var w = Number(raw.weightKg);
    var bf = Number(raw.bodyFatPct);
    var hasWeight = Number.isFinite(w) && w > 0;
    var hasBf = Number.isFinite(bf) && bf > 0;
    var waistCm = _normCircum(raw.waistCm !== undefined ? raw.waistCm : raw.waist_cm, 30, 200);
    var neckCm = _normCircum(raw.neckCm !== undefined ? raw.neckCm : raw.neck_cm, 20, 80);
    var hipCm = _normCircum(raw.hipCm !== undefined ? raw.hipCm : raw.hip_cm, 40, 200);
    var chestCm = _normCircum(raw.chestCm !== undefined ? raw.chestCm : raw.chest_cm, 40, 200);
    var shouldersCm = _normCircum(raw.shouldersCm !== undefined ? raw.shouldersCm : raw.shoulders_cm, 60, 220);
    var armCm = _normCircum(raw.armCm !== undefined ? raw.armCm : raw.arm_cm, 15, 80);
    var thighCm = _normCircum(raw.thighCm !== undefined ? raw.thighCm : raw.thigh_cm, 25, 120);
    var calfCm = _normCircum(raw.calfCm !== undefined ? raw.calfCm : raw.calf_cm, 15, 80);
    var hasCirc = waistCm > 0 || neckCm > 0 || hipCm > 0 || chestCm > 0
        || shouldersCm > 0 || armCm > 0 || thighCm > 0 || calfCm > 0;
    if (!photoPath && !note && !hasWeight && !hasBf && !hasCirc)
        return null;
    var out = Object.assign({}, raw);
    out.id = String(raw.id || ("bc-" + String(fallbackIndex || 1)));
    out.date = formatDateStr(raw.date || raw.createdAt || new Date());
    out.createdAt = String(raw.createdAt || (out.date + "T18:00:00.000Z"));
    out.photoPath = photoPath;
    out.photoRel = String(raw.photoRel || "");
    out.photoVaultRel = String(raw.photoVaultRel || "").trim().slice(0, 500);
    out.weightKg = hasWeight ? Math.round(w * 100) / 100 : 0;
    out.bodyFatPct = hasBf ? Math.round(bf * 100) / 100 : 0;
    out.waistCm = waistCm;
    out.neckCm = neckCm;
    out.hipCm = hipCm;
    out.chestCm = chestCm;
    out.shouldersCm = shouldersCm;
    out.armCm = armCm;
    out.thighCm = thighCm;
    out.calfCm = calfCm;
    out.routine = isCustomTemplateId(raw.routine)
        ? String(raw.routine).trim()
        : normalizeRoutine(raw.routine || "custom");
    out.note = note.slice(0, 600);
    return out;
}

function _customTemplateSlugId(label) {
    var raw = String(label || "").trim();
    var slug = raw.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
    var hasNonAscii = /[^\x00-\x7F]/.test(raw);
    if (!slug || hasNonAscii) {
        var hash = 5381;
        for (var i = 0; i < raw.length; i++)
            hash = ((hash * 33) ^ raw.charCodeAt(i)) >>> 0;
        var hhex = hash.toString(36);
        slug = slug ? (slug + "-" + hhex) : ("tpl-" + hhex);
    }
    return ("custom-" + slug).slice(0, 64);
}

function createEmptyState() {
    return normalizeState({});
}

function normalizeState(raw, todayStr) {
    var src = (raw && typeof raw === "object" && !Array.isArray(raw)) ? raw : {};
    var prefs = normalizePreferences(src.preferences);
    var maxCounter = Number(src.nextSeq) || 1;

    var customTemplates = [];
    var seenTplIds = {};
    var rawTemplates = Array.isArray(src.customTemplates) ? src.customTemplates : [];
    for (var ct = 0; ct < rawTemplates.length && customTemplates.length < 24; ct++) {
        var tpl = rawTemplates[ct];
        if (!tpl || typeof tpl !== "object")
            continue;
        var tplLabel = String(tpl.label || tpl.title || "").trim().slice(0, 40);
        if (!tplLabel)
            continue;
        var tplId = String(tpl.id || _customTemplateSlugId(tplLabel)).slice(0, 64);
        if (!tplId || seenTplIds[tplId])
            continue;
        seenTplIds[tplId] = true;
        var rawTplEx = Array.isArray(tpl.exercises) ? tpl.exercises : [];
        var normTplEx = [];
        for (var te = 0; te < rawTplEx.length; te++) {
            var ne = normalizeExercise(rawTplEx[te], te + 1, prefs.weightUnit, prefs.defaultRestSeconds);
            if (ne) {
                ne.completed = false;
                ne.completedSets = 0;
                ne.completedAt = "";
                if (Array.isArray(ne.setLogs) && ne.setLogs.length > 0) {
                    ne.setLogs = ne.setLogs.map(function(sl) {
                        return Object.assign({}, sl, {
                            done: false,
                            completedAt: "",
                            setType: normalizeSetType(sl.setType)
                        });
                    });
                } else {
                    delete ne.setLogs;
                }
                var tsm = String(ne.supersetId || "").match(/^ss-(\d+)$/);
                if (tsm && Number(tsm[1]) >= maxCounter)
                    maxCounter = Number(tsm[1]) + 1;
                normTplEx.push(ne);
            }
        }
        normTplEx = _normalizeDaySupersets(normTplEx);
        var normTpl = {
            id: tplId,
            label: tplLabel,
            title: String(tpl.title || tplLabel).trim().slice(0, 80) || tplLabel,
            icon: String(tpl.icon || "bookmark").trim().slice(0, 40) || "bookmark",
            exercises: normTplEx
        };
        if (tpl.sessionNote && String(tpl.sessionNote).trim().length > 0)
            normTpl.sessionNote = String(tpl.sessionNote).slice(0, 1000);
        customTemplates.push(normTpl);
    }

    var weekly = Object.assign({}, DEFAULT_WEEKLY_TEMPLATES);
    if (src.weeklyTemplates && typeof src.weeklyTemplates === "object") {
        for (var k in DEFAULT_WEEKLY_TEMPLATES) {
            if (src.weeklyTemplates[k])
                weekly[k] = normalizeWeeklySlot(src.weeklyTemplates[k], customTemplates);
        }
    }

    var days = {};
    if (src.days && typeof src.days === "object" && !Array.isArray(src.days)) {
        var dateKeys = Object.keys(src.days);
        for (var i = 0; i < dateKeys.length; i++) {
            var dk = dateKeys[i];
            if (!/^\d{4}-\d{2}-\d{2}$/.test(dk))
                continue;
            var normDay = normalizeDay(src.days[dk], dk, prefs, weekly, customTemplates);
            days[dk] = normDay;
            for (var j = 0; j < normDay.exercises.length; j++) {
                var m = String(normDay.exercises[j].id).match(/^ex-(\d+)$/);
                if (m && Number(m[1]) >= maxCounter)
                    maxCounter = Number(m[1]) + 1;
                var sm = String(normDay.exercises[j].supersetId || "").match(/^ss-(\d+)$/);
                if (sm && Number(sm[1]) >= maxCounter)
                    maxCounter = Number(sm[1]) + 1;
            }
        }
    }

    var checkins = [];
    var seenBc = {};
    var rawBc = Array.isArray(src.bodyCheckins) ? src.bodyCheckins : [];
    for (var c = 0; c < rawBc.length; c++) {
        var bc = normalizeCheckin(rawBc[c], c + 1);
        if (!bc)
            continue;
        while (seenBc[bc.id])
            bc.id = bc.id + "-" + String(c + 1);
        seenBc[bc.id] = true;
        var bm = String(bc.id).match(/^bc-(\d+)$/);
        if (bm && Number(bm[1]) >= maxCounter)
            maxCounter = Number(bm[1]) + 1;
        checkins.push(bc);
    }
    checkins.sort(function(a, b) {
        if (a.date !== b.date)
            return b.date.localeCompare(a.date);
        return String(b.createdAt).localeCompare(String(a.createdAt));
    });

    var bodyProfile = normalizeBodyProfile(src.bodyProfile);

    var retained = {};
    var knownKeys = {
        schemaVersion: true,
        updatedAt: true,
        nextSeq: true,
        preferences: true,
        bodyProfile: true,
        weeklyTemplates: true,
        customTemplates: true,
        days: true,
        bodyCheckins: true,
        summary: true
    };
    var topKeys = Object.keys(src);
    for (var t = 0; t < topKeys.length; t++) {
        var tk = topKeys[t];
        if (!knownKeys[tk])
            retained[tk] = src[tk];
    }

    var state = Object.assign({}, retained, {
        schemaVersion: SCHEMA_VERSION,
        updatedAt: String(src.updatedAt || new Date().toISOString()),
        nextSeq: maxCounter,
        preferences: prefs,
        bodyProfile: bodyProfile,
        weeklyTemplates: weekly,
        customTemplates: customTemplates,
        days: days,
        bodyCheckins: checkins
    });
    state.summary = computeGlobalSummary(state, formatDateStr(todayStr || new Date()));
    return state;
}

function serializeState(state, todayStr) {
    var normalized = normalizeState(state, todayStr);
    normalized.updatedAt = new Date().toISOString();
    normalized.summary = computeGlobalSummary(normalized, formatDateStr(todayStr || new Date()));
    return JSON.stringify(normalized, null, 2) + "\n";
}

function cloneState(state) {
    return JSON.parse(JSON.stringify(state || createEmptyState()));
}

function _materializeTemplateExercises(tplExercises, state, skipExistingNames) {
    var out = [];
    if (!Array.isArray(tplExercises) || tplExercises.length === 0)
        return out;
    var ssRemap = {};
    for (var j = 0; j < tplExercises.length; j++) {
        var item = tplExercises[j];
        if (!item || !item.name)
            continue;
        if (skipExistingNames && skipExistingNames[String(item.name).toLowerCase()])
            continue;
        var id = "ex-" + String(state.nextSeq++);
        var spec = Object.assign({}, item, {
            id: id,
            completed: false,
            completedSets: 0,
            completedAt: ""
        });
        var rawSs = normalizeSupersetId(item.supersetId);
        if (rawSs) {
            if (!ssRemap[rawSs])
                ssRemap[rawSs] = "ss-" + String(state.nextSeq++);
            spec.supersetId = ssRemap[rawSs];
        } else {
            delete spec.supersetId;
        }
        if (Array.isArray(item.setLogs) && item.setLogs.length > 0) {
            spec.setLogs = item.setLogs.map(function(sl) {
                return Object.assign({}, sl, {
                    done: false,
                    completedAt: "",
                    setType: normalizeSetType(sl && sl.setType)
                });
            });
        } else {
            delete spec.setLogs;
        }
        var norm = normalizeExercise(spec, state.nextSeq, state.preferences.weightUnit, state.preferences.defaultRestSeconds);
        if (norm)
            out.push(norm);
    }
    return out;
}

function ensureDay(state, dateStr, seedDefaultTemplate) {
    var dk = formatDateStr(dateStr);
    if (!state.days[dk]) {
        var routine = defaultRoutineForDate(state, dk);
        var customTpl = findCustomTemplate(state, routine);
        var base = normalizeDay({
            date: dk,
            routine: customTpl ? customTpl.id : routine,
            title: customTpl ? (customTpl.title || customTpl.label) : defaultTitleForRoutine(routine, state),
            exercises: []
        }, dk, state.preferences, state.weeklyTemplates, state.customTemplates);
        if (seedDefaultTemplate) {
            var tpl = customTpl || ROUTINE_TEMPLATES[routine];
            if (tpl && tpl.sessionNote && !base.sessionNote)
                base.sessionNote = String(tpl.sessionNote);
            if (tpl && Array.isArray(tpl.exercises) && tpl.exercises.length > 0)
                base.exercises = _normalizeDaySupersets(_materializeTemplateExercises(tpl.exercises, state, null));
        }
        state.days[dk] = base;
    }
    return state.days[dk];
}

function getOrPreviewDay(state, dateStr) {
    var dk = formatDateStr(dateStr);
    if (state && state.days && state.days[dk])
        return state.days[dk];
    var prefs = (state && state.preferences) ? state.preferences : normalizePreferences({});
    var weekly = (state && state.weeklyTemplates) ? state.weeklyTemplates : DEFAULT_WEEKLY_TEMPLATES;
    var customTemplates = (state && state.customTemplates) ? state.customTemplates : [];
    var routine = defaultRoutineForDate(state, dk);
    var customTpl = findCustomTemplate(state, routine);
    return normalizeDay({
        date: dk,
        routine: customTpl ? customTpl.id : routine,
        title: customTpl ? (customTpl.title || customTpl.label) : defaultTitleForRoutine(routine, state),
        exercises: []
    }, dk, prefs, weekly, customTemplates);
}

function applyRoutineTemplate(state, dateStr, routineKey, replaceExisting) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var rawKey = String(routineKey || "").trim();
    var customTpl = findCustomTemplate(next, rawKey);
    var routine = customTpl ? customTpl.id : normalizeRoutine(routineKey);
    var day = ensureDay(next, dk, false);
    day.routine = routine;
    day.title = customTpl ? (customTpl.title || customTpl.label) : defaultTitleForRoutine(routine, next);
    var tpl = customTpl || ROUTINE_TEMPLATES[routine] || ROUTINE_TEMPLATES.custom;
    if (tpl && tpl.sessionNote && (replaceExisting || !day.sessionNote))
        day.sessionNote = String(tpl.sessionNote);
    var existing = replaceExisting ? [] : day.exercises.slice();
    var existingNames = {};
    for (var i = 0; i < existing.length; i++)
        existingNames[existing[i].name.toLowerCase()] = true;
    var added = _materializeTemplateExercises(tpl.exercises, next, replaceExisting ? null : existingNames);
    day.exercises = _normalizeDaySupersets(existing.concat(added));
    if (!customTpl)
        next.weeklyTemplates[String(weekdayForDateStr(dk))] = routine;
    return next;
}

function addExercise(state, dateStr, spec) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = ensureDay(next, dk, false);
    var id = "ex-" + String(next.nextSeq++);
    var ex = normalizeExercise(Object.assign({}, spec || {}, { id: id }), next.nextSeq, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
    if (!ex)
        return next;
    day.exercises.push(ex);
    day.exercises = _normalizeDaySupersets(day.exercises);
    return next;
}

function addExercisesBatch(state, dateStr, specs) {
    var next = cloneState(state);
    if (!Array.isArray(specs) || specs.length === 0)
        return { state: next, addedCount: 0 };
    var dk = formatDateStr(dateStr);
    var day = ensureDay(next, dk, false);
    var added = 0;
    for (var i = 0; i < specs.length; i++) {
        var spec = specs[i];
        if (!spec || !String(spec.name || "").trim().length)
            continue;
        var id = "ex-" + String(next.nextSeq++);
        var ex = normalizeExercise(Object.assign({}, spec, { id: id }), next.nextSeq, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
        if (ex) {
            day.exercises.push(ex);
            added++;
        }
    }
    if (added > 0)
        day.exercises = _normalizeDaySupersets(day.exercises);
    return { state: next, addedCount: added };
}

function updateExercise(state, dateStr, exerciseId, patch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    var p = patch || {};
    for (var i = 0; i < day.exercises.length; i++) {
        if (day.exercises[i].id === exerciseId) {
            var prev = day.exercises[i];
            var merged = Object.assign({}, prev, p, { id: exerciseId });
            if (Array.isArray(prev.setLogs) && prev.setLogs.length > 0 && !Array.isArray(p.setLogs)) {
                var nextLogs = prev.setLogs.map(function(sl) { return Object.assign({}, sl); });
                var weightChanged = p.weight !== undefined && Number.isFinite(Number(p.weight)) && Number(p.weight) >= 0 && Number(p.weight) !== Number(prev.weight);
                var nextW = weightChanged ? Math.round(Number(p.weight) * 100) / 100 : Number(prev.weight);
                var repsChanged = p.reps !== undefined && String(p.reps).trim().length > 0 && String(p.reps).trim() !== String(prev.reps);
                var nextR = repsChanged ? String(p.reps).trim().slice(0, 24) : String(prev.reps);
                for (var s = 0; s < nextLogs.length; s++) {
                    var slEntry = nextLogs[s];
                    if (!slEntry || slEntry.done === true)
                        continue;
                    if (normalizeSetType(slEntry.setType) === "normal") {
                        if (weightChanged && Number(slEntry.weight) === Number(prev.weight))
                            slEntry.weight = nextW;
                        if (repsChanged && String(slEntry.reps) === String(prev.reps))
                            slEntry.reps = nextR;
                    }
                }
                var prevHadDrop = hasDropSet(prev);
                if (p.setStyle === "dropset") {
                    var targetSetsCount = (p.sets !== undefined && Number.isFinite(Number(p.sets)) && Number(p.sets) > 0)
                        ? Math.min(30, Math.round(Number(p.sets)))
                        : nextLogs.length;
                    var prevLogLen = nextLogs.length;
                    var tailW = prevLogLen > 0 ? Number(nextLogs[prevLogLen - 1].weight) : nextW;
                    while (nextLogs.length < targetSetsCount) {
                        tailW = suggestDropWeight(tailW);
                        nextLogs.push({
                            reps: nextR,
                            weight: tailW,
                            done: false,
                            setType: "dropset"
                        });
                    }
                    if (!prevHadDrop) {
                        var curDropW = nextW;
                        for (var ds = 0; ds < nextLogs.length; ds++) {
                            if (nextLogs.length === 1) {
                                if (!nextLogs[ds].done)
                                    nextLogs[ds].setType = "dropset";
                            } else if (ds > 0) {
                                curDropW = suggestDropWeight(ds === 1 ? Number(nextLogs[0].weight) : curDropW);
                                if (!nextLogs[ds].done) {
                                    nextLogs[ds].setType = "dropset";
                                    nextLogs[ds].weight = curDropW;
                                }
                            }
                        }
                    }
                } else if (p.setStyle === "normal" && prevHadDrop) {
                    for (var ns = 0; ns < nextLogs.length; ns++) {
                        if (!nextLogs[ns].done && normalizeSetType(nextLogs[ns].setType) === "dropset") {
                            nextLogs[ns].setType = "normal";
                            nextLogs[ns].weight = nextW;
                        }
                    }
                }
                merged.setLogs = nextLogs;
            }
            var norm = normalizeExercise(merged, i + 1, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
            if (norm)
                day.exercises[i] = norm;
            break;
        }
    }
    day.exercises = _normalizeDaySupersets(day.exercises);
    return next;
}

function toggleExercise(state, dateStr, exerciseId, nowIso) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id === exerciseId) {
            ex.completed = !ex.completed;
            ex.completedSets = ex.completed ? ex.sets : 0;
            ex.completedAt = ex.completed ? String(nowIso || new Date().toISOString()) : "";
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                for (var s = 0; s < ex.setLogs.length; s++) {
                    if (ex.setLogs[s] && typeof ex.setLogs[s] === "object") {
                        ex.setLogs[s].done = ex.completed;
                        ex.setLogs[s].completedAt = ex.completed ? ex.completedAt : "";
                    }
                }
            }
            break;
        }
    }
    return next;
}

function stepCompletedSets(state, dateStr, exerciseId, delta, nowIso) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id === exerciseId) {
            var targetSets = Math.max(0, Math.min(ex.sets, (Number(ex.completedSets) || 0) + Math.trunc(Number(delta) || 0)));
            ex.completedSets = targetSets;
            ex.completed = ex.sets > 0 && targetSets >= ex.sets;
            ex.completedAt = ex.completed ? String(ex.completedAt || nowIso || new Date().toISOString()) : "";
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                var stepStamp = String(nowIso || new Date().toISOString());
                for (var s = 0; s < ex.setLogs.length; s++) {
                    if (ex.setLogs[s] && typeof ex.setLogs[s] === "object") {
                        var nowDone = s < targetSets;
                        ex.setLogs[s].done = nowDone;
                        ex.setLogs[s].completedAt = nowDone ? String(ex.setLogs[s].completedAt || stepStamp) : "";
                    }
                }
            }
            break;
        }
    }
    return next;
}

function removeExercise(state, dateStr, exerciseId) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    day.exercises = _normalizeDaySupersets(day.exercises.filter(function(ex) { return ex.id !== exerciseId; }));
    return next;
}

function removeExercises(state, dateStr, exerciseIds) {
    var next = cloneState(state);
    if (!Array.isArray(exerciseIds) || exerciseIds.length === 0)
        return { state: next, removedCount: 0 };
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return { state: next, removedCount: 0 };
    var idSet = {};
    for (var i = 0; i < exerciseIds.length; i++)
        idSet[String(exerciseIds[i])] = true;
    var before = day.exercises.length;
    day.exercises = _normalizeDaySupersets(day.exercises.filter(function(ex) { return !idSet[String(ex.id)]; }));
    return { state: next, removedCount: before - day.exercises.length };
}

function setExercisesCompleted(state, dateStr, exerciseIds, completed, nowIso) {
    var next = cloneState(state);
    if (!Array.isArray(exerciseIds) || exerciseIds.length === 0)
        return { state: next, updatedCount: 0 };
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return { state: next, updatedCount: 0 };
    var idSet = {};
    for (var i = 0; i < exerciseIds.length; i++)
        idSet[String(exerciseIds[i])] = true;
    var flag = Boolean(completed);
    var stamp = flag ? String(nowIso || new Date().toISOString()) : "";
    var updated = 0;
    for (var j = 0; j < day.exercises.length; j++) {
        var ex = day.exercises[j];
        if (!idSet[String(ex.id)])
            continue;
        ex.completed = flag;
        ex.completedSets = flag ? ex.sets : 0;
        ex.completedAt = stamp;
        if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
            for (var s = 0; s < ex.setLogs.length; s++) {
                if (ex.setLogs[s] && typeof ex.setLogs[s] === "object") {
                    ex.setLogs[s].done = flag;
                    ex.setLogs[s].completedAt = flag ? stamp : "";
                }
            }
        }
        updated++;
    }
    return { state: next, updatedCount: updated };
}

function _supersetBlockRange(list, gid) {
    var start = -1;
    var end = -1;
    if (!gid)
        return { start: -1, end: -1 };
    for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].supersetId === gid) {
            if (start < 0)
                start = i;
            end = i;
        }
    }
    return { start: start, end: end };
}

function moveExercise(state, dateStr, exerciseId, delta) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises) || day.exercises.length < 2)
        return next;
    var steps = Math.trunc(Number(delta) || 0);
    if (steps === 0)
        return next;
    var dir = steps < 0 ? -1 : 1;
    var count = Math.abs(steps);
    day.exercises = _normalizeDaySupersets(day.exercises);
    for (var step = 0; step < count; step++) {
        var list = day.exercises;
        var idx = list.findIndex(function(ex) { return ex.id === exerciseId; });
        if (idx < 0)
            break;
        var ex = list[idx];
        var gid = ex.supersetId || "";
        if (gid) {
            var gRange = _supersetBlockRange(list, gid);
            if (dir < 0) {
                if (idx > gRange.start) {
                    var tmpUp = list[idx - 1];
                    list[idx - 1] = list[idx];
                    list[idx] = tmpUp;
                } else if (gRange.start > 0) {
                    var prevNeighbor = list[gRange.start - 1];
                    var blockLen = gRange.end - gRange.start + 1;
                    var destUp = prevNeighbor && prevNeighbor.supersetId
                        ? _supersetBlockRange(list, prevNeighbor.supersetId).start
                        : (gRange.start - 1);
                    var blockUp = list.splice(gRange.start, blockLen);
                    list.splice.apply(list, [destUp, 0].concat(blockUp));
                }
            } else {
                if (idx < gRange.end) {
                    var tmpDn = list[idx + 1];
                    list[idx + 1] = list[idx];
                    list[idx] = tmpDn;
                } else if (gRange.end < list.length - 1) {
                    var nextNeighbor = list[gRange.end + 1];
                    var blockLenDn = gRange.end - gRange.start + 1;
                    var neighborEnd = nextNeighbor && nextNeighbor.supersetId
                        ? _supersetBlockRange(list, nextNeighbor.supersetId).end
                        : (gRange.end + 1);
                    var blockDn = list.splice(gRange.start, blockLenDn);
                    var insertAtDn = neighborEnd + 1 - blockLenDn;
                    list.splice.apply(list, [insertAtDn, 0].concat(blockDn));
                }
            }
        } else {
            if (dir < 0) {
                if (idx <= 0)
                    break;
                var upNeighbor = list[idx - 1];
                var destSoloUp = upNeighbor && upNeighbor.supersetId
                    ? _supersetBlockRange(list, upNeighbor.supersetId).start
                    : (idx - 1);
                var soloUp = list.splice(idx, 1)[0];
                list.splice(destSoloUp, 0, soloUp);
            } else {
                if (idx >= list.length - 1)
                    break;
                var dnNeighbor = list[idx + 1];
                var destSoloDn = dnNeighbor && dnNeighbor.supersetId
                    ? _supersetBlockRange(list, dnNeighbor.supersetId).end
                    : (idx + 1);
                var soloDn = list.splice(idx, 1)[0];
                list.splice(destSoloDn, 0, soloDn);
            }
        }
    }
    day.exercises = _normalizeDaySupersets(day.exercises);
    return next;
}

function reorderExercises(state, dateStr, exerciseIds, insertIndex) {
    var next = cloneState(state);
    if (!Array.isArray(exerciseIds) || exerciseIds.length === 0)
        return { state: next, moved: false };
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises) || day.exercises.length < 2)
        return { state: next, moved: false };
    day.exercises = _normalizeDaySupersets(day.exercises);
    var list = day.exercises;
    var beforeSnap = list.map(function(e) { return String(e.id) + ":" + String(e.supersetId || ""); }).join("|");
    var idSet = {};
    for (var i = 0; i < exerciseIds.length; i++)
        idSet[String(exerciseIds[i])] = true;
    var rawSlot = Math.max(0, Math.min(list.length, Math.trunc(Number(insertIndex) || 0)));

    var initialMovingIndices = [];
    var groupTotals = {};
    var groupMovingCounts = {};
    for (var gi = 0; gi < list.length; gi++) {
        var g = list[gi].supersetId || "";
        if (g)
            groupTotals[g] = (groupTotals[g] || 0) + 1;
        if (idSet[String(list[gi].id)]) {
            initialMovingIndices.push(gi);
            if (g)
                groupMovingCounts[g] = (groupMovingCounts[g] || 0) + 1;
        }
    }
    if (initialMovingIndices.length === 0)
        return { state: next, moved: false };

    var firstMovingIdx = initialMovingIndices[0];
    var firstGroup = list[firstMovingIdx].supersetId || "";
    var allMovingInSameGroup = Boolean(firstGroup) && initialMovingIndices.every(function(idx) {
        return list[idx].supersetId === firstGroup;
    });
    var intraGroupReorder = false;
    if (allMovingInSameGroup) {
        var sameRange = _supersetBlockRange(list, firstGroup);
        if (rawSlot >= sameRange.start && rawSlot <= sameRange.end + 1) {
            intraGroupReorder = true;
        } else if (initialMovingIndices.length === 1) {
            // Single dragged member dropped outside its superset -> carry the whole superset block
            for (var gm = sameRange.start; gm <= sameRange.end; gm++)
                idSet[String(list[gm].id)] = true;
            groupMovingCounts[firstGroup] = groupTotals[firstGroup];
        }
    }
    if (!intraGroupReorder) {
        // Partial multi-select subset dragged out -> detach split members from their old superset
        var splitGroups = Object.keys(groupMovingCounts);
        for (var sg = 0; sg < splitGroups.length; sg++) {
            var sgId = splitGroups[sg];
            if (groupMovingCounts[sgId] < (groupTotals[sgId] || 0)) {
                for (var sm = 0; sm < list.length; sm++) {
                    if (idSet[String(list[sm].id)] && list[sm].supersetId === sgId)
                        delete list[sm].supersetId;
                }
            }
        }
    }

    var moving = [];
    var remaining = [];
    var removedBeforeSlot = 0;
    for (var j = 0; j < list.length; j++) {
        var ex = list[j];
        if (idSet[String(ex.id)]) {
            moving.push(ex);
            if (j < rawSlot)
                removedBeforeSlot++;
        } else {
            remaining.push(ex);
        }
    }
    if (moving.length === 0 || remaining.length === 0)
        return { state: next, moved: false };

    var targetPos = Math.max(0, Math.min(remaining.length, rawSlot - removedBeforeSlot));
    if (!intraGroupReorder && targetPos > 0 && targetPos < remaining.length) {
        var leftSs = remaining[targetPos - 1].supersetId || "";
        var rightSs = remaining[targetPos].supersetId || "";
        if (leftSs && leftSs === rightSs) {
            var hRange = _supersetBlockRange(remaining, leftSs);
            var distStart = targetPos - hRange.start;
            var distEnd = (hRange.end + 1) - targetPos;
            if (distStart < distEnd)
                targetPos = hRange.start;
            else if (distEnd < distStart)
                targetPos = hRange.end + 1;
            else
                targetPos = firstMovingIdx < rawSlot ? (hRange.end + 1) : hRange.start;
        }
    }

    var reordered = _normalizeDaySupersets(remaining.slice(0, targetPos).concat(moving, remaining.slice(targetPos)));
    var afterSnap = reordered.map(function(e) { return String(e.id) + ":" + String(e.supersetId || ""); }).join("|");
    if (beforeSnap === afterSnap)
        return { state: next, moved: false };
    day.exercises = reordered;
    return { state: next, moved: true };
}

function reorderExercise(state, dateStr, exerciseId, toIndex) {
    var dk = formatDateStr(dateStr);
    var day = state && state.days && state.days[dk];
    if (!day || !Array.isArray(day.exercises) || day.exercises.length < 2)
        return cloneState(state);
    var curIdx = day.exercises.findIndex(function(ex) { return ex.id === exerciseId; });
    if (curIdx < 0)
        return cloneState(state);
    var clampedTo = Math.max(0, Math.min(day.exercises.length - 1, Math.trunc(Number(toIndex) || 0)));
    if (clampedTo === curIdx)
        return cloneState(state);
    var slot = clampedTo > curIdx ? (clampedTo + 1) : clampedTo;
    return reorderExercises(state, dateStr, [exerciseId], slot).state;
}

function updateDayMetadata(state, dateStr, patch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = ensureDay(next, dk, false);
    if (patch && typeof patch === "object") {
        if (patch.routine !== undefined) {
            if (isCustomTemplateId(patch.routine)) {
                var resolvedSlot = normalizeWeeklySlot(patch.routine, next.customTemplates);
                day.routine = (resolvedSlot === "custom" && String(patch.routine).trim().length > 0)
                    ? String(patch.routine).trim()
                    : resolvedSlot;
            } else {
                day.routine = normalizeRoutine(patch.routine);
            }
        }
        if (patch.title !== undefined)
            day.title = String(patch.title || "").trim().slice(0, 120) || defaultTitleForRoutine(day.routine, next);
        if (patch.sessionNote !== undefined)
            day.sessionNote = String(patch.sessionNote || "").slice(0, 1000);
        if (patch.scheduledStart !== undefined)
            day.scheduledStart = normalizeHm(patch.scheduledStart, day.scheduledStart);
        if (patch.scheduledEnd !== undefined)
            day.scheduledEnd = normalizeHm(patch.scheduledEnd, day.scheduledEnd);
        if (patch.scheduledStart !== undefined && patch.scheduledEnd === undefined) {
            var sParts = String(day.scheduledStart).split(":");
            var eParts = String(day.scheduledEnd).split(":");
            var sMin = Number(sParts[0]) * 60 + Number(sParts[1]);
            var eMin = Number(eParts[0]) * 60 + Number(eParts[1]);
            if (Number.isFinite(sMin) && Number.isFinite(eMin) && eMin <= sMin) {
                var durMin = Math.max(15, Number(next.preferences && next.preferences.workoutDefaultDurationMin) || 60);
                var adjMin = Math.min(23 * 60 + 59, sMin + durMin);
                if (adjMin <= sMin)
                    adjMin = Math.min(23 * 60 + 59, sMin + 15);
                day.scheduledEnd = pad2(Math.floor(adjMin / 60)) + ":" + pad2(adjMin % 60);
            }
        }
        if (patch.plannerEventId !== undefined) {
            var eid = Number(patch.plannerEventId);
            day.plannerEventId = (Number.isInteger(eid) && eid > 0) ? eid : 0;
        }
        if (patch.plannerDetached !== undefined) {
            if (patch.plannerDetached)
                day.plannerDetached = true;
            else
                delete day.plannerDetached;
        }
    }
    return next;
}

function addBodyCheckin(state, spec) {
    var next = cloneState(state);
    var id = (spec && spec.id) ? String(spec.id) : ("bc-" + String(next.nextSeq++));
    var bm = id.match(/^bc-(\d+)$/);
    if (bm && Number(bm[1]) >= next.nextSeq)
        next.nextSeq = Number(bm[1]) + 1;
    var dk = formatDateStr((spec && spec.date) || new Date());
    var dayRoutine = (next.days[dk] && next.days[dk].routine) ? next.days[dk].routine : defaultRoutineForDate(next, dk);
    var entry = normalizeCheckin(Object.assign({
        routine: dayRoutine,
        createdAt: new Date().toISOString()
    }, spec || {}, { id: id, date: dk }), next.nextSeq);
    if (!entry)
        return { state: next, checkin: null };
    next.bodyCheckins.unshift(entry);
    next.bodyCheckins.sort(function(a, b) {
        if (a.date !== b.date)
            return b.date.localeCompare(a.date);
        return String(b.createdAt).localeCompare(String(a.createdAt));
    });
    return { state: next, checkin: entry };
}

function removeBodyCheckin(state, checkinId) {
    var next = cloneState(state);
    var removed = null;
    next.bodyCheckins = next.bodyCheckins.filter(function(bc) {
        if (bc.id === checkinId) {
            removed = bc;
            return false;
        }
        return true;
    });
    return { state: next, removed: removed };
}

function updateBodyCheckin(state, checkinId, patch) {
    var next = cloneState(state);
    var updated = null;
    var cid = String(checkinId || "").trim();
    if (!cid || !patch || typeof patch !== "object")
        return { state: next, checkin: null };
    for (var i = 0; i < next.bodyCheckins.length; i++) {
        if (next.bodyCheckins[i].id === cid) {
            var merged = Object.assign({}, next.bodyCheckins[i], patch, { id: cid });
            var norm = normalizeCheckin(merged, i + 1);
            if (norm) {
                next.bodyCheckins[i] = norm;
                updated = norm;
            }
            break;
        }
    }
    if (updated) {
        next.bodyCheckins.sort(function(a, b) {
            if (a.date !== b.date)
                return b.date.localeCompare(a.date);
            return String(b.createdAt).localeCompare(String(a.createdAt));
        });
    }
    return { state: next, checkin: updated };
}

function updateBodyProfile(state, patch) {
    var next = cloneState(state);
    var cur = normalizeBodyProfile(next.bodyProfile);
    next.bodyProfile = normalizeBodyProfile(Object.assign({}, cur, patch || {}));
    return next;
}

function formatExerciseTarget(ex) {
    if (!ex)
        return "";
    if (Number(ex.durationSec) > 0 && Number(ex.weight) <= 0) {
        var mins = Math.floor(ex.durationSec / 60);
        var secs = ex.durationSec % 60;
        var durLabel = mins > 0 ? (secs > 0 ? (mins + "m " + secs + "s") : (mins + " min")) : (secs + "s");
        return ex.sets > 1 ? (ex.sets + " × " + durLabel) : durLabel;
    }
    var base = String(ex.sets || 1) + " × " + String(ex.reps || "10");
    if (Number(ex.weight) > 0)
        base += " · " + String(ex.weight) + " " + String(ex.weightUnit || "kg");
    return base;
}

function exerciseVolumeKg(ex) {
    if (!ex)
        return 0;
    var unitFactor = ex.weightUnit === "lb" ? 0.45359237 : 1.0;
    if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
        var sumKg = 0;
        for (var i = 0; i < ex.setLogs.length; i++) {
            var sl = ex.setLogs[i];
            if (!sl || sl.done !== true)
                continue;
            var sw = _resolveSetWeight(sl, ex.weight);
            if (sw <= 0)
                continue;
            var sReps = _parseRepCountForLoad(sl.reps || ex.reps || "");
            if (sReps <= 0)
                continue;
            sumKg += sReps * sw * unitFactor;
        }
        return Math.round(sumKg * 10) / 10;
    }
    var doneSets = ex.completed ? ex.sets : (Number(ex.completedSets) || 0);
    if (doneSets <= 0 || Number(ex.weight) <= 0)
        return 0;
    var repsNum = _parseRepCountForLoad(ex.reps || "");
    if (repsNum <= 0)
        return 0;
    var weightKg = Number(ex.weight) * unitFactor;
    return Math.round(doneSets * repsNum * weightKg * 10) / 10;
}

function computeDaySummary(state, dateStr) {
    var dk = formatDateStr(dateStr);
    var day = getOrPreviewDay(state, dk);
    var total = day.exercises.length;
    var completed = 0;
    var volumeKg = 0;
    var estSec = 0;
    for (var i = 0; i < total; i++) {
        var ex = day.exercises[i];
        if (ex.completed)
            completed++;
        volumeKg += exerciseVolumeKg(ex);
        var perSet = ex.durationSec > 0 ? ex.durationSec : 40;
        var rSec = (ex.restSec !== undefined && ex.restSec !== null && Number.isFinite(Number(ex.restSec)) && Number(ex.restSec) >= 0)
            ? Number(ex.restSec)
            : 60;
        estSec += ex.sets * (perSet + rSec);
    }
    var dayCheckins = (state && Array.isArray(state.bodyCheckins))
        ? state.bodyCheckins.filter(function(bc) { return bc.date === dk; })
        : [];
    var customTpl = findCustomTemplate(state, day.routine);
    var routineLbl = customTpl
        ? String(customTpl.label || customTpl.title || "Custom")
        : ((ROUTINE_TEMPLATES[day.routine] && ROUTINE_TEMPLATES[day.routine].label) || "Custom");
    return {
        date: dk,
        routine: day.routine,
        routineLabel: routineLbl,
        title: day.title,
        plannerEventId: day.plannerEventId || 0,
        scheduledStart: day.scheduledStart,
        scheduledEnd: day.scheduledEnd,
        sessionNote: day.sessionNote || "",
        exercises: day.exercises,
        totalExercises: total,
        completedExercises: completed,
        completionPct: total > 0 ? Math.round((completed / total) * 100) : 0,
        volumeKg: Math.round(volumeKg * 10) / 10,
        estimatedDurationMin: total > 0 ? Math.max(5, Math.round(estSec / 60)) : 0,
        bodyCheckins: dayCheckins
    };
}

function hasCompletedActivityOnDate(state, dateStr) {
    var day = state && state.days && state.days[dateStr];
    if (!day || !Array.isArray(day.exercises))
        return false;
    for (var i = 0; i < day.exercises.length; i++) {
        if (day.exercises[i].completed || (Number(day.exercises[i].completedSets) || 0) > 0)
            return true;
    }
    return false;
}

function computeStreakDays(state, todayStr) {
    var cleanToday = formatDateStr(todayStr);
    var cursor = hasCompletedActivityOnDate(state, cleanToday) ? cleanToday : addDaysStr(cleanToday, -1);
    var streak = 0;
    while (streak < 3650 && hasCompletedActivityOnDate(state, cursor)) {
        streak++;
        cursor = addDaysStr(cursor, -1);
    }
    return streak;
}

function computeGlobalSummary(state, todayStr) {
    var cleanToday = formatDateStr(todayStr || new Date());
    var todayInfo = computeDaySummary(state, cleanToday);
    var totalWorkouts = 0;
    var dayKeys = state && state.days ? Object.keys(state.days) : [];
    for (var i = 0; i < dayKeys.length; i++) {
        if (hasCompletedActivityOnDate(state, dayKeys[i]))
            totalWorkouts++;
    }
    var weeklyVol = 0;
    var weeklyDone = 0;
    for (var d = 0; d < 7; d++) {
        var dk = addDaysStr(cleanToday, -d);
        var info = computeDaySummary(state, dk);
        weeklyVol += info.volumeKg;
        if (hasCompletedActivityOnDate(state, dk))
            weeklyDone++;
    }
    var checkins = (state && Array.isArray(state.bodyCheckins)) ? state.bodyCheckins : [];
    var latestWeight = 0;
    var latestBf = 0;
    var latestPhoto = "";
    for (var c = 0; c < checkins.length; c++) {
        if (!latestWeight && checkins[c].weightKg > 0)
            latestWeight = checkins[c].weightKg;
        if (!latestBf && checkins[c].bodyFatPct > 0)
            latestBf = checkins[c].bodyFatPct;
        if (!latestPhoto && checkins[c].photoPath)
            latestPhoto = checkins[c].photoPath;
    }
    return {
        todayDate: cleanToday,
        weightUnit: (state && state.preferences && state.preferences.weightUnit === "lb") ? "lb" : "kg",
        todayRoutine: todayInfo.routine,
        todayTitle: todayInfo.title,
        todayTotalExercises: todayInfo.totalExercises,
        todayCompletedExercises: todayInfo.completedExercises,
        todayCompletionPct: todayInfo.completionPct,
        todayVolumeKg: todayInfo.volumeKg,
        weeklyVolumeKg: Math.round(weeklyVol * 10) / 10,
        weeklyWorkoutsCompleted: weeklyDone,
        currentStreakDays: computeStreakDays(state, cleanToday),
        totalLoggedWorkouts: totalWorkouts,
        totalBodyCheckins: checkins.length,
        latestWeightKg: latestWeight,
        latestBodyFatPct: latestBf,
        latestPhotoPath: latestPhoto
    };
}

// ── Weekly Planner Two-Way Sync Helpers ──

function isWorkoutPlannerEvent(event) {
    if (!event || typeof event !== "object")
        return false;
    var cat = String(event.category || "").trim().toLowerCase();
    if (cat === "workout" || cat === "exercise" || cat === "fitness")
        return true;
    var title = String(event.title || "").trim();
    var desc = String(event.description || "").trim();
    if (/^\[(?:workout|exercise|gym|training)\]/i.test(title))
        return true;
    if (/(?:^|\s)#(?:workout|exercise|gym)\b/i.test(title + " " + desc))
        return true;
    return false;
}

function parseExerciseLine(line) {
    var rawLine = String(line || "");
    var hasCheckbox = /^\s*(?:[-*•]\s*)?\[[ xX]\]/.test(rawLine);
    var done = /^\s*(?:[-*•]\s*)?\[[xX]\]/.test(rawLine);
    var clean = rawLine
        .replace(/^\s*(?:[-*•]|\d+[.)])\s*/, "")
        .replace(/^\[[ xX]\]\s*/, "")
        .replace(/\*\*(.+?)\*\*/g, "$1")
        .replace(/__(.+?)__/g, "$1")
        .replace(/`([^`]+)`/g, "$1")
        .trim();
    if (!clean.length)
        return null;
    var supersetGroup = "";
    var ssMatch = clean.match(/^\[(?:SS|Superset)\s+([A-Z]+)\d*\]\s*/i);
    if (ssMatch) {
        supersetGroup = "ss-import-" + ssMatch[1].toUpperCase();
        clean = clean.slice(ssMatch[0].length).trim();
    }
    var isDropStyle = false;
    var dropMatch = clean.match(/\s*(?:\[(?:drop(?:\s*set)?)\]|(?:\((?:drop(?:\s*set)?)\))|(?:·\s*drop(?:\s*set)?))$/i);
    if (dropMatch) {
        isDropStyle = true;
        clean = clean.slice(0, clean.length - dropMatch[0].length).trim();
    }
    if (!clean.length)
        return null;
    var attachMeta = function(obj) {
        if (supersetGroup)
            obj.supersetId = supersetGroup;
        if (isDropStyle)
            obj.setStyle = "dropset";
        return obj;
    };
    // 1. Multi-set duration: e.g. "Side Plank — 3 × 45s", "Jump Rope Intervals — 8 × 1 min", "Plank — 3 × 1m 30s"
    var multiDur = clean.match(/^(.+?)\s*(?:[—–:\-|]\s*)?(\d+)\s*[x×]\s*(?:(\d+)\s*m\s+(\d+)\s*s|(\d+)\s*(min|mins|minutes|m|s|sec|secs|seconds))(?:\s*(?:·|@|-)?\s*(\d+(?:\.\d+)?)\s*(kg|lb)s?)?$/i);
    if (multiDur) {
        var mDurSec = (multiDur[3] !== undefined && multiDur[4] !== undefined)
            ? (Number(multiDur[3]) * 60 + Number(multiDur[4]))
            : (Number(multiDur[5]) * (/^m/i.test(String(multiDur[6] || "")) ? 60 : 1));
        var mReps = (multiDur[3] !== undefined && multiDur[4] !== undefined)
            ? (multiDur[3] + "m " + multiDur[4] + "s")
            : (multiDur[5] + (/^m/i.test(String(multiDur[6] || "")) ? "m" : "s"));
        return attachMeta({
            name: multiDur[1].trim(),
            category: inferCategoryFromName(multiDur[1]),
            sets: Number(multiDur[2]) || 3,
            reps: mReps,
            weight: multiDur[7] ? Number(multiDur[7]) : 0,
            weightUnit: multiDur[8] ? multiDur[8].toLowerCase() : "kg",
            durationSec: mDurSec,
            completed: done,
            hasCheckbox: hasCheckbox
        });
    }
    // 2. Match e.g. "Barbell Bench Press — 4 × 8 · 60 kg", "One-Arm Dumbbell Row — 3 × 10-12/side · 24 kg", "Squat: 4x10 @ 80kg"
    var setsRepsWeight = clean.match(/^(.+?)\s*(?:[—–:\-|]\s*)?(\d+)\s*[x×]\s*(\d+(?:-\d+)?(?:(?:s|sec|m|min)?(?:\/[a-z]+)?))(?:\s*(?:·|@|-)?\s*(\d+(?:\.\d+)?)\s*(kg|lb)s?)?$/i);
    if (setsRepsWeight) {
        var parsedReps = setsRepsWeight[3];
        var parsedDur = 0;
        var repDurM = parsedReps.match(/^(\d+)(?:-(\d+))?(s|sec|m|min)(?:\/[a-z]+)?$/i);
        if (repDurM)
            parsedDur = Number(repDurM[2] || repDurM[1]) * (/^m/i.test(repDurM[3]) ? 60 : 1);
        return attachMeta({
            name: setsRepsWeight[1].trim(),
            category: inferCategoryFromName(setsRepsWeight[1]),
            sets: Number(setsRepsWeight[2]) || 3,
            reps: parsedReps,
            weight: setsRepsWeight[4] ? Number(setsRepsWeight[4]) : 0,
            weightUnit: setsRepsWeight[5] ? setsRepsWeight[5].toLowerCase() : "kg",
            durationSec: parsedDur,
            completed: done,
            hasCheckbox: hasCheckbox
        });
    }
    // 3. Single-set duration: e.g. "Zone 2 Bike — 15 min", "Light Walk (Optional) — 25 min", "Plank — 1m 30s"
    var durationMatch = clean.match(/^(.+?)\s*(?:[—–:\-|]\s*)?(?:(\d+)\s*m\s+(\d+)\s*s|(\d+)\s*(min|mins|minutes|s|sec|secs|seconds))$/i);
    if (durationMatch) {
        var sDur = (durationMatch[2] !== undefined && durationMatch[3] !== undefined)
            ? (Number(durationMatch[2]) * 60 + Number(durationMatch[3]))
            : (Number(durationMatch[4]) * (/^s/i.test(durationMatch[5]) ? 1 : 60));
        return attachMeta({
            name: durationMatch[1].trim(),
            category: inferCategoryFromName(durationMatch[1]),
            sets: 1,
            reps: "1",
            weight: 0,
            weightUnit: "kg",
            durationSec: sDur,
            completed: done,
            hasCheckbox: hasCheckbox
        });
    }
    // 4. Generic separated sets × freeform reps (e.g. "Pull-Ups — 3 × AMRAP · 10 kg", "Push-Ups — 3 × to failure")
    var freeRepsMatch = clean.match(/^(.+?)\s+[—–:]\s*(\d+)\s*[x×]\s*([^·@]+?)(?:\s*(?:·|@)\s*(\d+(?:\.\d+)?)\s*(kg|lb)s?)?$/i);
    if (freeRepsMatch) {
        var freeReps = freeRepsMatch[3].trim().slice(0, 24) || "10";
        return attachMeta({
            name: freeRepsMatch[1].trim(),
            category: inferCategoryFromName(freeRepsMatch[1]),
            sets: Number(freeRepsMatch[2]) || 3,
            reps: freeReps,
            weight: freeRepsMatch[4] ? Number(freeRepsMatch[4]) : 0,
            weightUnit: freeRepsMatch[5] ? freeRepsMatch[5].toLowerCase() : "kg",
            durationSec: 0,
            completed: done,
            hasCheckbox: hasCheckbox
        });
    }
    return attachMeta({
        name: clean,
        category: inferCategoryFromName(clean),
        sets: 3,
        reps: "10",
        weight: 0,
        weightUnit: "kg",
        durationSec: 0,
        completed: done,
        hasCheckbox: hasCheckbox
    });
}

function inferCategoryFromName(name) {
    var lower = String(name || "").toLowerCase();
    if (/stretch|mobility|yoga|foam|cat[- ]?cow|pigeon|child'?s? pose|downward dog|wall slide|thoracic/.test(lower)
        && !/\b(curls?|rows?|press(?:es)?|squats?|deadlifts?|raises?|thrusts?|bridges?)\b/.test(lower))
        return "mobility";
    if (/plank|\babs?\b|\bcore\b|crunch|(?:leg|knee)\s*raises?|woodchop|rollout|dead[- ]?bug|bird[- ]?dog|hollow|suitcase|dragon flag|russian twist|sit[- ]?up|v[- ]?up|l[- ]?sit|v[- ]?sit|pallof|flutter|scissor|toes? to bar|side bend/.test(lower)
        && !/\b(front|side|rear) leg raises?\b/.test(lower))
        return "core";
    if (/curl|triceps?|biceps?|pushdown|pressdown|skull|\b(?:tricep|dumbbell )?kickback|bench dip|wrist|forearm/.test(lower)
        && !/\bglute kickback\b/.test(lower))
        return "arms";
    if (/pike push|handstand|rear[- ]?delt|reverse (?:fly|pec)|pull[- ]?apart|overhead|shoulder|lateral|delt|face pull|military|arnold|upright row|shrug|landmine|external rotation|front raise|press/.test(lower)
        && !/bench|chest|leg|floor|pallof/.test(lower))
        return "shoulders";
    if (/squat|lunge|\bleg\b|calf|calves|romanian|\brdls?\b|hamstring|glute|hip thrust|hip bridge|good morning|kettlebell swing|\bkb swing|step[- ]?up|donkey kick|abduct|adduct|nordic/.test(lower))
        return "legs";
    if (/row|pull[- ]?up|chin[- ]?up|muscle[- ]?up|pulldown|pullover|\blats?\b|deadlift|dead[- ]?hang|back extension|hyperextension|superm[ae]n|inverted/.test(lower)
        && !/romanian/.test(lower))
        return "back";
    if (/bench|chest|push[- ]?up|pec|fly|dip/.test(lower))
        return "chest";
    if (/run|cycle|bike|jump rope|cardio|hiit|swim|walk|burpee|mountain climber|box jump|sled|battl(?:e|ing) rope|jumping jack|rowing/.test(lower))
        return "cardio";
    if (/stretch|mobility|yoga|foam/.test(lower))
        return "mobility";
    return "chest";
}

function inferRoutineFromText(text) {
    var lower = String(text || "").toLowerCase();
    if (/\bpush\b/.test(lower))
        return "push";
    if (/\bpull\b/.test(lower))
        return "pull";
    if (/\blegs?\b|\blower body\b/.test(lower))
        return "legs";
    if (/\bcore\b|\babs\b/.test(lower))
        return "core";
    if (/\bcardio\b|\brunning\b|\bconditioning\b/.test(lower))
        return "cardio";
    if (/\bfull[\s_-]*body\b/.test(lower))
        return "full_body";
    if (/\brecovery\b|\bmobility\b|\brest\b/.test(lower))
        return "rest";
    return "custom";
}

function parsePlannerWorkoutEvent(event) {
    if (!isWorkoutPlannerEvent(event))
        return null;
    var rawTitle = String(event.title || "Workout").trim();
    var cleanTitle = rawTitle.replace(/^\[(?:workout|exercise|gym|training)\]\s*/i, "").replace(/#(?:workout|exercise|gym)\b/gi, "").trim() || "Planned Workout";
    var routine = inferRoutineFromText(cleanTitle + " " + String(event.description || ""));
    var startD = new Date(event.startDate || event.dateTime);
    var endD = new Date(event.endDate);
    var startHm = Number.isFinite(startD.getTime()) ? (pad2(startD.getHours()) + ":" + pad2(startD.getMinutes())) : "18:00";
    var endHm = Number.isFinite(endD.getTime()) ? (pad2(endD.getHours()) + ":" + pad2(endD.getMinutes())) : "19:00";
    var lines = String(event.description || "").split(/\r?\n/);
    var exercises = [];
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line || /^#/.test(line) || /^>/.test(line) || /^(?:---+|\*\*\*+)$/.test(line) || /^routine:/i.test(line))
            continue;
        var parsed = parseExerciseLine(line);
        if (parsed)
            exercises.push(parsed);
    }
    if (exercises.length === 0 && routine !== "custom" && ROUTINE_TEMPLATES[routine]) {
        exercises = ROUTINE_TEMPLATES[routine].exercises.map(function(e) {
            return Object.assign({}, e);
        });
    }
    return {
        eventId: Number(event.id) || 0,
        title: cleanTitle,
        routine: routine,
        startHm: startHm,
        endHm: endHm,
        allDay: event.allDay === true,
        exercises: exercises
    };
}

function importPlannerWorkoutIntoDay(state, dateStr, parsedEvent) {
    return reconcilePlannerWorkoutEvent(state, dateStr, parsedEvent).state;
}

function reconcilePlannerWorkoutEvent(state, dateStr, parsedEvent) {
    if (!parsedEvent)
        return { state: cloneState(state), changed: false };
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var hadDay = Boolean(next.days && next.days[dk]);
    var beforeJson = hadDay ? JSON.stringify(next.days[dk]) : "";
    var day = ensureDay(next, dk, false);
    if (parsedEvent.eventId > 0)
        day.plannerEventId = parsedEvent.eventId;
    if (parsedEvent.routine && day.exercises.length === 0)
        day.routine = parsedEvent.routine;
    if (parsedEvent.title)
        day.title = parsedEvent.title;
    if (!parsedEvent.allDay) {
        day.scheduledStart = normalizeHm(parsedEvent.startHm, day.scheduledStart);
        day.scheduledEnd = normalizeHm(parsedEvent.endHm, day.scheduledEnd);
    }
    var byKey = {};
    for (var i = 0; i < day.exercises.length; i++)
        byKey[normalizeExerciseLookupKey(day.exercises[i].name)] = day.exercises[i];
    var incoming = Array.isArray(parsedEvent.exercises) ? parsedEvent.exercises : [];
    var ssRemap = {};
    for (var j = 0; j < incoming.length; j++) {
        var item = incoming[j];
        if (!item || !item.name)
            continue;
        var key = normalizeExerciseLookupKey(item.name);
        if (byKey[key]) {
            if (item.hasCheckbox && typeof item.completed === "boolean" && byKey[key].completed !== item.completed) {
                byKey[key].completed = item.completed;
                byKey[key].completedSets = item.completed ? byKey[key].sets : 0;
                byKey[key].completedAt = item.completed ? new Date().toISOString() : "";
                if (Array.isArray(byKey[key].setLogs) && byKey[key].setLogs.length > 0) {
                    for (var sl = 0; sl < byKey[key].setLogs.length; sl++) {
                        if (byKey[key].setLogs[sl] && typeof byKey[key].setLogs[sl] === "object") {
                            byKey[key].setLogs[sl].done = item.completed;
                            byKey[key].setLogs[sl].completedAt = item.completed ? byKey[key].completedAt : "";
                        }
                    }
                }
            }
            continue;
        }
        var id = "ex-" + String(next.nextSeq++);
        var itemSpec = Object.assign({}, item, { id: id });
        var rawSs = normalizeSupersetId(item.supersetId);
        if (rawSs) {
            if (!ssRemap[rawSs])
                ssRemap[rawSs] = "ss-" + String(next.nextSeq++);
            itemSpec.supersetId = ssRemap[rawSs];
        } else {
            delete itemSpec.supersetId;
        }
        var norm = normalizeExercise(itemSpec, next.nextSeq, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
        if (norm) {
            byKey[key] = norm;
            day.exercises.push(norm);
        }
    }
    day.exercises = _normalizeDaySupersets(day.exercises);
    var afterJson = JSON.stringify(next.days[dk]);
    return { state: next, changed: !hadDay || beforeJson !== afterJson };
}

function normalizeExerciseLookupKey(name) {
    var s = String(name || "").toLowerCase();
    if (typeof s.normalize === "function")
        s = s.normalize("NFD").replace(/[\u0300-\u036f]/g, "");
    s = s.replace(/đ/g, "d");
    s = s.replace(/[^a-z0-9]+/g, " ").trim().replace(/\s+/g, " ");
    return s;
}

function _depluralLookupKey(base) {
    return String(base || "")
        .replace(/\bcarries\b/g, "carry")
        .replace(/\b(flies|flyes)\b/g, "fly")
        .replace(/\b(press|pass|crunch|snatch|push|box|touch)es\b/g, "$1")
        .replace(/\b([a-z0-9]{2,})s\b/g, function(full, stem) {
            if (/(?:ss|us|is|as|os)$/.test(full) || /^(?:abs|lats|traps|pecs|glutes|calves|quads|delts|biceps|triceps|quadriceps|hamstrings|abdominals|obliques|forearms|adductors|abductors|fours|bottoms|scissors|windmills|meadows|atlas|circus|bosu|smith|swiss|parallettes|farmers)$/.test(full))
                return full;
            return stem;
        });
}

function _exerciseLookupVariants(name) {
    var base = normalizeExerciseLookupKey(name);
    if (!base)
        return [];
    var out = [];
    var add = function(v) {
        if (v && out.indexOf(v) === -1)
            out.push(v);
    };
    add(base);
    var deplural = _depluralLookupKey(base);
    add(deplural);
    var canon = _canonicalBuiltinKey(name);
    add(canon);
    var canonDeplural = _depluralLookupKey(canon);
    add(canonDeplural);
    add(deplural.replace(/\s+/g, ""));
    add(canonDeplural.replace(/\s+/g, ""));
    return out;
}

var EXERCISE_SYNONYM_ALIASES = {
    "barbell bench press": ["barbell bench press medium grip", "barbell bench press"],
    "bench press": ["barbell bench press medium grip", "barbell bench press"],
    "close grip bench press": ["close grip barbell bench press"],
    "dumbbell chest press": ["dumbbell bench press"],
    "machine chest press": ["machine bench press", "leverage chest press"],
    "overhead barbell press": ["standing military press", "barbell shoulder press", "overhead barbell press"],
    "overhead press": ["standing military press", "barbell shoulder press", "dumbbell shoulder press"],
    "military press": ["standing military press"],
    "incline dumbbell press": ["incline dumbbell press"],
    "incline dumbbell bench press": ["incline dumbbell press"],
    "decline dumbbell press": ["decline dumbbell bench press"],
    "cable tricep pushdown": ["triceps pushdown", "triceps pushdown rope attachment", "cable triceps pushdown"],
    "cable triceps pushdown": ["triceps pushdown", "triceps pushdown rope attachment", "cable triceps pushdown"],
    "tricep pushdown": ["triceps pushdown", "triceps pushdown rope attachment"],
    "triceps pushdown": ["triceps pushdown", "triceps pushdown rope attachment"],
    "rope tricep pushdown": ["triceps pushdown rope attachment", "triceps pushdown"],
    "tricep rope pushdown": ["triceps pushdown rope attachment", "triceps pushdown"],
    "tricep dip": ["dips triceps version", "parallel bar dip"],
    "triceps dip": ["dips triceps version", "parallel bar dip"],
    "dumbbell tricep extension": ["standing dumbbell triceps extension"],
    "overhead tricep extension": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "cable tricep extension": ["cable rope overhead triceps extension", "triceps overhead extension with rope"],
    "pull ups lat pulldown": ["pullups", "wide grip lat pulldown", "close grip front lat pulldown"],
    "pull ups": ["pullups", "wide grip rear pull up", "weighted pull ups"],
    "pull up": ["pullups"],
    "lat pulldown": ["wide grip lat pulldown", "close grip front lat pulldown"],
    "barbell bent over row": ["bent over barbell row"],
    "bent over row": ["bent over barbell row", "bent over two dumbbell row"],
    "cable row": ["seated cable rows"],
    "seated row": ["seated cable rows"],
    "face pulls": ["face pull"],
    "cable face pull": ["face pull"],
    "incline dumbbell curl": ["incline dumbbell curl", "alternate incline dumbbell curl"],
    "barbell back squat": ["barbell squat", "barbell full squat", "barbell back squat"],
    "back squat": ["barbell squat", "barbell full squat"],
    "romanian deadlift": ["romanian deadlift"],
    "barbell romanian deadlift": ["romanian deadlift"],
    "rdl": ["romanian deadlift"],
    "dumbbell rdl": ["stiff legged dumbbell deadlift"],
    "walking dumbbell lunges": ["dumbbell lunges", "bodyweight walking lunge", "barbell walking lunge"],
    "standing calf raise": ["standing calf raises", "calf raise on a dumbbell", "rocking standing calf raise"],
    "hanging leg raise": ["hanging leg raise"],
    "plank hold": ["plank"],
    "forearm plank": ["plank"],
    "cable woodchopper": ["cable woodchopper", "standing cable wood chop"],
    "ab wheel rollout": ["ab roller", "barbell ab rollout"],
    "ab wheel": ["ab roller"],
    "floor crunch": ["crunches"],
    "zone 2 run cycling": ["zone 2 cycling", "bicycling", "running treadmill", "jogging treadmill"],
    "rowing intervals": ["rowing stationary"],
    "jump rope finisher": ["rope jumping"],
    "jump rope": ["rope jumping"],
    "battle rope": ["battling ropes"],
    "box jump": ["box jump multiple response"],
    "goblet squat": ["goblet squat"],
    "push ups": ["pushups", "push ups close and wide hand positions"],
    "pushup": ["pushups"],
    "single arm dumbbell row": ["one arm dumbbell row"],
    "thoracic spine mobility": ["thoracic spine mobility"],
    "hip flexor hamstring stretch": ["kneeling hip flexor", "hamstring stretch", "standing hip flexors"],
    "hip flexor stretch": ["kneeling hip flexor", "standing hip flexors"],
    "calf stretch": ["standing gastrocnemius calf stretch", "calf stretch hands against wall"],
    "deadlift": ["barbell deadlift"],
    "conventional deadlift": ["barbell deadlift"],
    "hyperextension": ["hyperextensions back extensions"],
    "cable pull through": ["pull through"],
    "bicep curl": ["dumbbell bicep curl", "barbell curl"],
    "barbell bicep curl": ["barbell curl"],
    "cable bicep curl": ["standing biceps cable curl", "cable hammer curls rope attachment"],
    "cable curl": ["standing biceps cable curl", "high cable curls"],
    "reverse curl": ["standing dumbbell reverse curl"],
    "skull crusher": ["ez bar skullcrusher", "lying triceps press"],
    "kettlebell swing": ["one arm kettlebell swings"],
    "dips": ["parallel bar dip", "dips chest version", "dips triceps version"],
    "overhead dumbbell press": ["dumbbell shoulder press"],
    "seated shoulder press": ["seated dumbbell press"],
    "seated dumbbell shoulder press": ["seated dumbbell press"],
    "lateral raise": ["side lateral raise", "lateral raise with bands", "cable lateral raise", "cable seated lateral raise"],
    "dumbbell lateral raise": ["side lateral raise"],
    "upright row": ["upright barbell row"],
    "dumbbell upright row": ["standing dumbbell upright row"],
    "shrug": ["barbell shrug", "dumbbell shrug"],
    "supinated band pull apart": ["band pull apart"],
    "band tricep pushdown": ["triceps pushdown", "triceps pushdown rope attachment"],
    "band triceps pushdown": ["triceps pushdown", "triceps pushdown rope attachment"],
    "overhead db ext": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "overhead db extension": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "overhead dumbbell extension": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "overhead dumbbell tricep extension": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "overhead dumbbell triceps extension": ["standing dumbbell triceps extension", "cable rope overhead triceps extension"],
    "dumbbell romanian deadlift": ["stiff legged dumbbell deadlift"],
    "side plank": ["side bridge"],
    "jump rope intervals": ["rope jumping"],
    "jump rope steady": ["rope jumping"],
    "supinated inverted row": ["inverted row"],
    "band straight arm pulldown": ["straight arm pulldown"],
    "db pullover": ["straight arm dumbbell pullover", "bent arm dumbbell pullover"],
    "bent over rear delt fly": ["reverse flyes", "seated bent over rear delt raise", "bent over dumbbell rear delt raise with head on bench"],
    "rear delt fly": ["reverse flyes", "seated bent over rear delt raise", "bent over dumbbell rear delt raise with head on bench"],
    "dumbbell rear delt fly": ["reverse flyes", "seated bent over rear delt raise"],
    "machine rear delt fly": ["reverse machine flyes", "reverse pec deck fly"],
    "reverse fly": ["reverse flyes"],
    "dumbbell hammer curl": ["hammer curls", "alternate hammer curl"],
    "close grip push up": ["push ups close triceps position"],
    "reverse lunge": ["dumbbell rear lunge", "crossover reverse lunge", "bodyweight walking lunge"],
    "walking lunge": ["bodyweight walking lunge"],
    "glute bridge": ["butt lift bridge"],
    "leg raise": ["flat bench lying leg raise"],
    "lying leg raise": ["flat bench lying leg raise"],
    "farmers carry": ["farmers walk"],
    "farmer carry": ["farmers walk"],
    "cat cow": ["cat stretch"],
    "pec fly": ["pec deck fly", "butterfly"],
    "chest fly": ["dumbbell flyes"],
    "dumbbell chest fly": ["dumbbell flyes"],
    "cable chest fly": ["cable crossover", "flat bench cable flyes"],
    "machine chest fly": ["pec deck fly", "butterfly"],
    "seated hamstring curl": ["seated leg curl"],
    "lying hamstring curl": ["lying leg curls"],
    "hamstring curl": ["lying leg curls"],
    "leg curl": ["lying leg curls"],
    "calf raise": ["standing calf raises"],
    "barbell row": ["bent over barbell row"],
    "dumbbell row": ["bent over two dumbbell row"],
    "front raise": ["front dumbbell raise"],
    "cable fly": ["cable crossover", "flat bench cable flyes"],
    "front squat": ["front barbell squat"],
    "decline bench press": ["decline barbell bench press"],
    "incline bench press": ["incline dumbbell press"],
    "shoulder press": ["barbell shoulder press", "dumbbell shoulder press"],
    "heel elevated goblet squat": ["goblet squat"],
    "band crunch": ["cable crunch"],
    "weighted crunch": ["weighted crunches"],
    "band woodchopper": ["cable woodchopper", "standing cable wood chop"],
    "light walk optional": ["walking treadmill"],
    "light walk": ["walking treadmill"]
};

// Built-in accurate metadata for modern home-gym, calisthenics & unilateral exercises
// that may not have a 1:1 note in the legacy Nexus exercise library (or when offline/unlinked).
var BUILTIN_EXERCISE_METADATA = {
    "plank dumbbell pull through": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["shoulders", "glutes", "lats"],
        equipment: "Dumbbell + Mat",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "plank pull through": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["shoulders", "glutes", "lats"],
        equipment: "Dumbbell + Mat",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "side plank": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["shoulders", "glutes", "lower back"],
        equipment: "Mat",
        level: "beginner",
        force: "static",
        mechanic: "compound"
    },
    "dumbbell dead bug": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["shoulders", "quadriceps"],
        equipment: "Dumbbell + Mat",
        level: "intermediate",
        force: "static",
        mechanic: "compound"
    },
    "support straight leg raise": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "forearms", "shoulders"],
        equipment: "Dip bars",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "deficit push up": {
        primaryMuscles: ["chest"],
        secondaryMuscles: ["triceps", "shoulders"],
        equipment: "Low parallettes",
        level: "intermediate",
        force: "push",
        mechanic: "compound"
    },
    "close grip parallettes push up": {
        primaryMuscles: ["triceps", "chest"],
        secondaryMuscles: ["shoulders"],
        equipment: "Low parallettes",
        level: "intermediate",
        force: "push",
        mechanic: "compound"
    },
    "pike push up": {
        primaryMuscles: ["shoulders"],
        secondaryMuscles: ["triceps", "chest"],
        equipment: "Low parallettes",
        level: "intermediate",
        force: "push",
        mechanic: "compound"
    },
    "b stance single leg db rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "b stance": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "single leg db rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "single leg rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "dumbbell romanian deadlift": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "forearms"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "bulgarian split squat": {
        primaryMuscles: ["quadriceps", "glutes"],
        secondaryMuscles: ["hamstrings", "calves"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "push",
        mechanic: "compound"
    },
    "single leg glute bridge": {
        primaryMuscles: ["glutes"],
        secondaryMuscles: ["hamstrings", "abdominals"],
        equipment: "Mat",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "single leg standing calf raise": {
        primaryMuscles: ["calves"],
        secondaryMuscles: [],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "single leg calf raise": {
        primaryMuscles: ["calves"],
        secondaryMuscles: [],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "band leg curl hamstring walkout": {
        primaryMuscles: ["hamstrings"],
        secondaryMuscles: ["glutes", "calves"],
        equipment: "Resistance band + Mat",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "band leg curl": {
        primaryMuscles: ["hamstrings"],
        secondaryMuscles: ["glutes", "calves"],
        equipment: "Resistance band + Mat",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "hamstring walkout": {
        primaryMuscles: ["hamstrings"],
        secondaryMuscles: ["glutes", "abdominals"],
        equipment: "Mat",
        level: "beginner",
        force: "pull",
        mechanic: "compound"
    },
    "tuck l sit full l sit hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "triceps", "shoulders"],
        equipment: "Low parallettes / Dip bars",
        level: "expert",
        force: "static",
        mechanic: "compound"
    },
    "tuck l sit": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "triceps", "shoulders"],
        equipment: "Low parallettes / Dip bars",
        level: "intermediate",
        force: "static",
        mechanic: "compound"
    },
    "full l sit hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "triceps", "shoulders"],
        equipment: "Low parallettes / Dip bars",
        level: "expert",
        force: "static",
        mechanic: "compound"
    },
    "l sit hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "triceps", "shoulders"],
        equipment: "Low parallettes / Dip bars",
        level: "expert",
        force: "static",
        mechanic: "compound"
    },
    "l sit": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "triceps", "shoulders"],
        equipment: "Low parallettes / Dip bars",
        level: "expert",
        force: "static",
        mechanic: "compound"
    },
    "hollow body hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "shoulders"],
        equipment: "Mat",
        level: "intermediate",
        force: "static",
        mechanic: "compound"
    },
    "suitcase carry static hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["forearms", "traps", "glutes"],
        equipment: "Dumbbell",
        level: "beginner",
        force: "static",
        mechanic: "compound"
    },
    "suitcase carry": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["forearms", "traps", "glutes"],
        equipment: "Dumbbell",
        level: "beginner",
        force: "static",
        mechanic: "compound"
    },
    "band woodchopper": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["shoulders", "glutes"],
        equipment: "Resistance band",
        level: "beginner",
        force: "pull",
        mechanic: "compound"
    },
    "band crunch weighted crunch": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: [],
        equipment: "Resistance band / Dumbbell",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "band crunch": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: [],
        equipment: "Resistance band",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "supinated inverted row": {
        primaryMuscles: ["middle back", "lats"],
        secondaryMuscles: ["biceps", "forearms", "shoulders"],
        equipment: "Dip bars",
        level: "beginner",
        force: "pull",
        mechanic: "compound"
    },
    "supinated band pull apart": {
        primaryMuscles: ["shoulders", "middle back"],
        secondaryMuscles: ["traps"],
        equipment: "Resistance band",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "band straight arm pulldown db pullover": {
        primaryMuscles: ["lats"],
        secondaryMuscles: ["triceps", "abdominals"],
        equipment: "Resistance band / Dumbbell",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "band tricep pushdown overhead db ext": {
        primaryMuscles: ["triceps"],
        secondaryMuscles: [],
        equipment: "Resistance band / Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "bent over rear delt fly": {
        primaryMuscles: ["shoulders"],
        secondaryMuscles: ["middle back", "traps"],
        equipment: "Dumbbell",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "dumbbell hammer curl": {
        primaryMuscles: ["biceps", "forearms"],
        secondaryMuscles: [],
        equipment: "Dumbbell",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "heel elevated goblet squat assisted sissy squat": {
        primaryMuscles: ["quadriceps"],
        secondaryMuscles: ["glutes", "abdominals"],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "reverse lunge": {
        primaryMuscles: ["quadriceps", "glutes"],
        secondaryMuscles: ["hamstrings", "calves"],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "pistol squat": {
        primaryMuscles: ["quadriceps", "glutes"],
        secondaryMuscles: ["hamstrings", "calves", "abdominals"],
        equipment: "Body only",
        level: "expert",
        force: "push",
        mechanic: "compound"
    },
    "handstand push up": {
        primaryMuscles: ["shoulders"],
        secondaryMuscles: ["triceps", "traps"],
        equipment: "Body only",
        level: "expert",
        force: "push",
        mechanic: "compound"
    },
    "jump rope intervals": {
        primaryMuscles: ["calves"],
        secondaryMuscles: ["quadriceps", "shoulders"],
        equipment: "Jump rope",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "jump rope steady": {
        primaryMuscles: ["calves"],
        secondaryMuscles: ["quadriceps", "shoulders"],
        equipment: "Jump rope",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "light walk optional": {
        primaryMuscles: ["quadriceps", "calves"],
        secondaryMuscles: ["glutes", "hamstrings"],
        equipment: "Body only",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "assisted sissy squat": {
        primaryMuscles: ["quadriceps"],
        secondaryMuscles: ["abdominals", "glutes"],
        equipment: "Body only / Dip bars",
        level: "intermediate",
        force: "push",
        mechanic: "isolation"
    },
    "sissy squat": {
        primaryMuscles: ["quadriceps"],
        secondaryMuscles: ["abdominals", "glutes"],
        equipment: "Body only",
        level: "intermediate",
        force: "push",
        mechanic: "isolation"
    },
    "hollow hold": {
        primaryMuscles: ["abdominals"],
        secondaryMuscles: ["quadriceps", "shoulders"],
        equipment: "Mat",
        level: "intermediate",
        force: "static",
        mechanic: "compound"
    },
    "overhead dumbbell extension": {
        primaryMuscles: ["triceps"],
        secondaryMuscles: [],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "overhead dumbbell tricep extension": {
        primaryMuscles: ["triceps"],
        secondaryMuscles: [],
        equipment: "Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "overhead press": {
        primaryMuscles: ["shoulders"],
        secondaryMuscles: ["triceps"],
        equipment: "Barbell",
        level: "intermediate",
        force: "push",
        mechanic: "compound"
    },
    "dumbbell rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "forearms"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "b stance single leg dumbbell rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "single leg dumbbell rdl": {
        primaryMuscles: ["hamstrings", "glutes"],
        secondaryMuscles: ["lower back", "abdominals"],
        equipment: "Dumbbell",
        level: "intermediate",
        force: "pull",
        mechanic: "compound"
    },
    "band straight arm pulldown dumbbell pullover": {
        primaryMuscles: ["lats"],
        secondaryMuscles: ["triceps", "abdominals"],
        equipment: "Resistance band / Dumbbell",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "band tricep pushdown overhead dumbbell extension": {
        primaryMuscles: ["triceps"],
        secondaryMuscles: [],
        equipment: "Resistance band / Dumbbell",
        level: "beginner",
        force: "push",
        mechanic: "isolation"
    },
    "band hamstring curl": {
        primaryMuscles: ["hamstrings"],
        secondaryMuscles: ["glutes", "calves"],
        equipment: "Resistance band + Mat",
        level: "beginner",
        force: "pull",
        mechanic: "isolation"
    },
    "hip thrust": {
        primaryMuscles: ["glutes"],
        secondaryMuscles: ["hamstrings", "quadriceps"],
        equipment: "Bench",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    },
    "chest press": {
        primaryMuscles: ["chest"],
        secondaryMuscles: ["triceps", "shoulders"],
        equipment: "",
        level: "beginner",
        force: "push",
        mechanic: "compound"
    }
};

function _canonicalBuiltinKey(name) {
    var raw = String(name || "").toLowerCase()
        .replace(/[’']/g, "'")
        .replace(/([a-z]{3,})'s\b/g, "$1s")
        .replace(/s'(?=\s|$)/g, "s");
    return normalizeExerciseLookupKey(raw)
        .replace(/\bdumbells?\b/g, "dumbbell")
        .replace(/\bdumbbells\b/g, "dumbbell")
        .replace(/\bbarbels?\b/g, "barbell")
        .replace(/\bbarbells\b/g, "barbell")
        .replace(/\bkettlebels?\b/g, "kettlebell")
        .replace(/\bkettlebells\b/g, "kettlebell")
        .replace(/\bdb\b/g, "dumbbell")
        .replace(/\bkb\b/g, "kettlebell")
        .replace(/\bext\b/g, "extension")
        .replace(/\bohp\b/g, "overhead press")
        .replace(/\bparallet?tes?\b/g, "parallettes")
        .replace(/\bmed\s+ball\b/g, "medicine ball")
        .replace(/\bbicep(?:t|ts|s)?\b/g, "bicep")
        .replace(/\btricep(?:t|ts|s)?\b/g, "tricep")
        .replace(/\bdeadbugs?\b|\bdead bugs\b/g, "dead bug")
        .replace(/\bdeadhangs?\b|\bdead hangs?\b/g, "dead hang")
        .replace(/\bbirddogs?\b|\bbird dogs\b/g, "bird dog")
        .replace(/\bsideplanks?\b|\bside planks\b/g, "side plank")
        .replace(/\bsidebends?\b|\bside bends\b/g, "side bend")
        .replace(/\bhollowbody\b/g, "hollow body")
        .replace(/\bpullthroughs?\b|\bpull throughs\b/g, "pull through")
        .replace(/\bpullaparts?\b|\bpull aparts\b/g, "pull apart")
        .replace(/\bpulldowns?\b|\bpull downs?\b/g, "pulldown")
        .replace(/\blatpulldowns?\b/g, "lat pulldown")
        .replace(/\bpushdowns?\b|\bpush downs?\b/g, "pushdown")
        .replace(/\bpressdowns?\b|\bpress downs?\b/g, "pressdown")
        .replace(/\bpullovers?\b|\bpull overs?\b/g, "pullover")
        .replace(/\bstepups?\b|\bstep ups\b/g, "step up")
        .replace(/\blegraises?\b|\bleg raises\b/g, "leg raise")
        .replace(/\bwoodchoppers?\b|\bwood choppers?\b/g, "woodchopper")
        .replace(/\bwoodchops?\b|\bwood chops?\b/g, "woodchop")
        .replace(/\bskullcrushers?\b|\bskull crushers?\b/g, "skull crusher")
        .replace(/\bpushups?\b|\bpush ups\b/g, "push up")
        .replace(/\bpullups?\b|\bpull ups\b/g, "pull up")
        .replace(/\bchinups?\b|\bchin ups\b/g, "chin up")
        .replace(/\bmuscleups?\b|\bmuscle ups\b/g, "muscle up")
        .replace(/\bsitups?\b|\bsit ups\b/g, "sit up")
        .replace(/\bvups?\b|\bv ups\b/g, "v up")
        .replace(/\blsits?\b|\bl sits\b/g, "l sit")
        .replace(/\bvsits?\b|\bv sits\b/g, "v sit")
        .replace(/\bfacepulls?\b/g, "face pull")
        .replace(/\babwheels?\b/g, "ab wheel")
        .replace(/\babrollers?\b/g, "ab roller")
        .replace(/\bjumpropes?\b/g, "jump rope")
        .replace(/\bcatcow\b/g, "cat cow")
        .replace(/\bboxjumps?\b/g, "box jump")
        .replace(/\bhipthrusts?\b/g, "hip thrust")
        .replace(/\bglutebridges?\b/g, "glute bridge")
        .replace(/\bglutekickbacks?\b/g, "glute kickback")
        .replace(/\bgoodmornings?\b/g, "good morning")
        .replace(/\bcalfraises?\b/g, "calf raise")
        .replace(/\blegpress(?:es)?\b/g, "leg press")
        .replace(/\blegcurls?\b/g, "leg curl")
        .replace(/\blegextensions?\b/g, "leg extension")
        .replace(/\bbenchpress(?:es)?\b/g, "bench press")
        .replace(/\breardelt\b/g, "rear delt")
        .replace(/\bclosegrip\b/g, "close grip")
        .replace(/\bsingleleg\b/g, "single leg")
        .replace(/\bsinglearm\b/g, "single arm")
        .replace(/\bstraightarm\b/g, "straight arm")
        .replace(/\bflies\b|\bflyes\b/g, "fly");
}

function lookupBuiltinExerciseMetadata(exercise) {
    if (!exercise)
        return null;
    var exName = typeof exercise === "string"
        ? exercise.trim()
        : String(exercise.name || exercise.title || "").trim();
    if (!exName)
        return null;
    var candidates = [exName];
    if (exName.indexOf("/") !== -1) {
        var parts = exName.split("/");
        for (var i = 0; i < parts.length; i++) {
            var p = parts[i].trim();
            if (p)
                candidates.push(p);
        }
    }
    for (var c = 0; c < candidates.length; c++) {
        var key = _canonicalBuiltinKey(candidates[c]);
        if (Object.prototype.hasOwnProperty.call(BUILTIN_EXERCISE_METADATA, key))
            return BUILTIN_EXERCISE_METADATA[key];
        var dKey = _depluralLookupKey(key);
        if (dKey !== key && Object.prototype.hasOwnProperty.call(BUILTIN_EXERCISE_METADATA, dKey))
            return BUILTIN_EXERCISE_METADATA[dKey];
    }
    return null;
}

function isLinkedNexusNoteCompatible(exName, noteTitle) {
    var exNorm = _depluralLookupKey(_canonicalBuiltinKey(exName));
    var candNorm = _depluralLookupKey(_canonicalBuiltinKey(noteTitle));
    if (!exNorm || !candNorm)
        return true;
    // Reject manifest hijacks from legacy saved nexusRelPath links (read-time parity without mutating user JSON)
    if (!/\bpush ?up\b/.test(exNorm) && /\bpush ?up\b/.test(candNorm))
        return false;
    if (/\bplank\b.*\bpull through\b|\bpull through\b.*\bplank\b/.test(exNorm) && !/\bplank\b/.test(candNorm))
        return false;
    if (/\b(dumbbell|kettlebell|weighted)\b/.test(exNorm) && /\bdead bug\b/.test(exNorm) && candNorm === "dead bug")
        return false;
    if (/\bl sit\b/.test(exNorm) && /\bhollow body\b/.test(candNorm))
        return false;
    if (/\bsuitcase\b/.test(exNorm) && /\bfarmer/.test(candNorm))
        return false;
    if (/\bpike push ?up\b/.test(exNorm) && /\bhandstand\b/.test(candNorm))
        return false;
    if (/\bsupport\b.*\bstraight leg raise\b/.test(exNorm) && /\b(hanging|knee hip raise)\b/.test(candNorm))
        return false;
    if (/\brear delt\b/.test(exNorm) && !/\bcable\b/.test(exNorm) && /\bcable\b.*\brear delt\b/.test(candNorm))
        return false;
    if (/\bchest press\b/.test(exNorm) && !/\b(cable|machine|leverage)\b/.test(exNorm) && /\b(cable|leverage)\b.*\bchest press\b/.test(candNorm))
        return false;
    if (/\bleg raise\b/.test(exNorm) && !/\b(rear|front|side)\b/.test(exNorm) && /\b(rear|front|side) leg raise\b/.test(candNorm))
        return false;
    if (/\bband\b/.test(exNorm) && /\b(leg|hamstring) curl\b/.test(exNorm) && !/\bseated\b/.test(exNorm) && /\bseated\b/.test(candNorm))
        return false;
    if ((/\bglute bridge\b/.test(exNorm) || /\bwalking lunge\b/.test(exNorm)) && !/\bbarbell\b/.test(exNorm) && /\bbarbell\b/.test(candNorm))
        return false;
    if (/\bfront raise\b/.test(exNorm) && !/\bleg\b/.test(exNorm) && /\bfront leg raise\b/.test(candNorm))
        return false;
    if (/\bbarbell row\b/.test(exNorm) && !/\bupright\b/.test(exNorm) && /\bupright\b/.test(candNorm))
        return false;
    if (/\bcable fly\b/.test(exNorm) && !/\brear\b/.test(exNorm) && /\brear delt\b/.test(candNorm))
        return false;
    if (/\bleg curl\b/.test(exNorm) && !/\bball\b/.test(exNorm) && /\bball leg curl\b/.test(candNorm))
        return false;
    if (/\bcalf raise\b/.test(exNorm) && !/\bseated\b/.test(exNorm) && /\bseated calf raise\b/.test(candNorm))
        return false;
    if (/\bcrunch\b/.test(exNorm) && !/\b(oblique|twist|bicycle|cross)\b/.test(exNorm) && /\boblique\b/.test(candNorm))
        return false;
    if (/\btricep extension\b/.test(exNorm) && !/\b(pronated|supinated|lying|skull|decline)\b/.test(exNorm) && /\b(pronated|supinated|lying)\b/.test(candNorm))
        return false;
    if (/\bhamstring curl\b/.test(exNorm) && !/\bnordic\b/.test(exNorm) && /\bnordic\b/.test(candNorm))
        return false;
    if (/\bbox jump\b/.test(exNorm) && !/\blateral\b/.test(exNorm) && /\blateral box jump\b/.test(candNorm))
        return false;
    if (/\bdumbbell\b/.test(exNorm) && !/\bbarbell\b/.test(exNorm) && /\bbarbell\b/.test(candNorm))
        return false;
    if (/\bbarbell\b/.test(exNorm) && !/\bdumbbell\b/.test(exNorm) && /\bdumbbell\b/.test(candNorm))
        return false;
    return true;
}

var _PASS3_EXTRA_QUALIFIERS = [
    "barbell", "cable", "machine", "leverage", "band", "kettlebell", "sled",
    "incline", "decline", "weighted", "smith", "bosu", "suspended",
    "exercise ball", "medicine ball", "physioball", "ball",
    "rear", "front", "side", "reverse", "upright", "lateral", "oblique",
    "pronated", "supinated", "nordic", "plate", "high", "elevated", "rope", "hammer",
    "seated", "lying", "hanging", "kneeling", "standing",
    "one arm", "single arm", "single leg", "one leg", "one legged",
    "leg", "delt", "bench", "neck", "wrist"
];
var _PASS3_QUALIFIER_RES = _PASS3_EXTRA_QUALIFIERS.map(function(qual) {
    return new RegExp("\\b" + qual + "s?\\b");
});

function _isPass3CanonCompatible(exCanon, candCanon, queryTokenCount, candLongTokenCount) {
    if (!candCanon)
        return false;
    if (candLongTokenCount > queryTokenCount + 2)
        return false;
    // Never hijack a non-push-up exercise (e.g. "Side Plank") onto a push-up combo ("Push Up to Side Plank")
    if (!/\bpush ?up\b/.test(exCanon) && /\bpush ?up\b/.test(candCanon))
        return false;
    // Never hijack explicit dumbbell/band/bodyweight/parallettes exercises onto barbell/machine/smith/cable/sled notes
    var exDb = /\bdumbbell\b/.test(exCanon);
    var exBand = /\bband\b/.test(exCanon);
    var exBody = /\b(bodyweight|body only|parallettes)\b/.test(exCanon);
    var candHeavy = /\b(barbell|machine|smith|cable|leverage|sled)\b/.test(candCanon);
    if ((exDb || exBand || exBody) && candHeavy)
        return false;
    // Explicit dumbbell query (e.g. "DB Dead Bug") must not hijack onto a bodyweight/non-dumbbell note ("Dead Bug")
    if (exDb && !/\bdumbbell\b/.test(candCanon))
        return false;
    var exBar = /\bbarbell\b/.test(exCanon);
    if (exBar && /\b(dumbbell|machine|smith|cable|band|kettlebell|sled)\b/.test(candCanon))
        return false;
    // Never let a plain query silently inherit an unrequested specialty equipment, angle, position, or anatomical modifier
    for (var q = 0; q < _PASS3_QUALIFIER_RES.length; q++) {
        var re = _PASS3_QUALIFIER_RES[q];
        if (!re.test(exCanon) && re.test(candCanon))
            return false;
    }
    return true;
}

function _isPass3CandidateCompatible(exNorm, candNorm, queryTokenCount) {
    if (!candNorm)
        return false;
    var exCanon = _depluralLookupKey(_canonicalBuiltinKey(exNorm));
    var candCanon = _depluralLookupKey(_canonicalBuiltinKey(candNorm));
    var candParts = candCanon ? candCanon.split(" ") : [];
    var candLongTokenCount = 0;
    for (var i = 0; i < candParts.length; i++) {
        if (candParts[i].length >= 3)
            candLongTokenCount++;
    }
    return _isPass3CanonCompatible(exCanon, candCanon, queryTokenCount, candLongTokenCount);
}

var _nexusLookupCache = {
    libRef: null,
    len: -1,
    firstRel: "",
    lastRel: "",
    items: null,
    index: null
};

function _getNexusLookupIndex(nexusLibrary) {
    var lib = Array.isArray(nexusLibrary) ? nexusLibrary : [];
    var len = lib.length;
    var firstRel = len > 0 ? String(lib[0]?.relPath || "").trim() : "";
    var lastRel = len > 0 ? String(lib[len - 1]?.relPath || "").trim() : "";

    if (_nexusLookupCache.index
            && _nexusLookupCache.len === len
            && firstRel === _nexusLookupCache.firstRel
            && lastRel === _nexusLookupCache.lastRel) {
        var sameItems = true;
        for (var ci = 0; ci < len; ci++) {
            if (lib[ci] !== _nexusLookupCache.items[ci]) {
                sameItems = false;
                break;
            }
        }
        if (sameItems) {
            _nexusLookupCache.libRef = lib;
            return _nexusLookupCache.index;
        }
    }

    var byRel = Object.create(null);
    var titleByRel = Object.create(null);
    var byVariant = Object.create(null);
    var entries = [];
    var catalogTemplates = [];

    for (var j = 0; j < len; j++) {
        var item = lib[j];
        if (!item)
            continue;
        var relPath = String(item.relPath || "").trim();
        var title = String(item.title || item.name || "").trim();
        if (relPath && !byRel[relPath]) {
            byRel[relPath] = item;
            if (title)
                titleByRel[relPath] = title;
        }
        var norm = normalizeExerciseLookupKey(title);
        var titleKey = _canonicalBuiltinKey(title);
        var canon = _depluralLookupKey(titleKey);
        var depluralBase = _depluralLookupKey(norm);
        var eqCanon = _canonicalBuiltinKey(item.equipment || "");

        var words = canon ? canon.split(" ") : [];
        var wordsSet = Object.create(null);
        var longTokenCount = 0;
        for (var w = 0; w < words.length; w++) {
            var wd = words[w];
            if (wd) {
                wordsSet[wd] = true;
                if (wd.length >= 3)
                    longTokenCount++;
            }
        }

        var entry = {
            idx: j,
            item: item,
            title: title,
            titleLower: title.toLowerCase(),
            norm: norm,
            canon: canon,
            eqCanon: eqCanon,
            wordsSet: wordsSet,
            longTokenCount: longTokenCount
        };
        entries.push(entry);

        if (norm) {
            var itemVars = [];
            var addVar = function(v) {
                if (v && itemVars.indexOf(v) === -1)
                    itemVars.push(v);
            };
            addVar(norm);
            addVar(depluralBase);
            addVar(titleKey);
            addVar(canon);
            addVar(depluralBase.replace(/\s+/g, ""));
            addVar(canon.replace(/\s+/g, ""));
            for (var v = 0; v < itemVars.length; v++) {
                var vk = itemVars[v];
                if (!byVariant[vk])
                    byVariant[vk] = [entry];
                else
                    byVariant[vk].push(entry);
            }
        }

        if (title) {
            var pMuscles = normalizeStringList(item.primaryMuscles !== undefined ? item.primaryMuscles : item.muscleGroup);
            var sMuscles = normalizeStringList(item.secondaryMuscles);
            var cat = normalizeCategory((pMuscles[0]) || item.category || inferCategoryFromName(title));
            var finalPri = pMuscles.length > 0 ? pMuscles : fallbackMusclesForCategory(cat);
            var equipStr = String(item.equipment || "");
            var metaBlob = _canonicalBuiltinKey(
                title + " " + finalPri.join(" ") + " " + sMuscles.join(" ") + " " + equipStr + " " + cat
            );
            var metaDeplural = _depluralLookupKey(metaBlob);
            catalogTemplates.push({
                id: "nexus:" + (relPath || norm),
                title: title,
                relPath: relPath,
                nKey: norm,
                category: cat,
                primaryMuscles: finalPri,
                secondaryMuscles: sMuscles,
                equipment: equipStr,
                level: String(item.level || ""),
                force: String(item.force || ""),
                mechanic: String(item.mechanic || ""),
                previewUrl: String(item.posterUrl || item.previewUrl || ""),
                animationUrl: String(item.featuredImageUrl || item.animationUrl || ""),
                titleKey: titleKey,
                titleDeplural: canon,
                titleCompact: canon.replace(/\s+/g, ""),
                paddedTitleKey: " " + titleKey,
                paddedTitleDeplural: " " + canon,
                metaBlob: metaBlob,
                metaDeplural: metaDeplural
            });
        }
    }

    var built = {
        byRel: byRel,
        titleByRel: titleByRel,
        byVariant: byVariant,
        entries: entries,
        catalogTemplates: catalogTemplates
    };
    _nexusLookupCache.libRef = lib;
    _nexusLookupCache.len = len;
    _nexusLookupCache.firstRel = firstRel;
    _nexusLookupCache.lastRel = lastRel;
    _nexusLookupCache.items = lib.slice();
    _nexusLookupCache.index = built;
    return built;
}

function matchNexusExercise(exercise, nexusLibrary) {
    if (!exercise || !Array.isArray(nexusLibrary) || nexusLibrary.length === 0)
        return null;
    var idx = _getNexusLookupIndex(nexusLibrary);
    var exName = String(exercise.name || exercise.title || "").trim();
    var targetRel = String(exercise.nexusRelPath || exercise.relPath || "").trim();
    if (targetRel) {
        var relHit = idx.byRel[targetRel];
        if (relHit) {
            if (!exName || isLinkedNexusNoteCompatible(exName, relHit.title || relHit.name || ""))
                return relHit;
        }
    }
    if (!exName)
        return null;
    var rawEquip = String(exercise.equipment || "").trim();
    var exNameCanon = _depluralLookupKey(_canonicalBuiltinKey(exName));
    var nameHasEquip = /\b(dumbbell|barbell|cable|band|machine|kettlebell|smith|ez bar|bodyweight|body only|leverage|sled)\b/.test(exNameCanon);
    var singleEquipIntent = "";
    if (!nameHasEquip && rawEquip && rawEquip.indexOf("/") === -1) {
        var eqCanon = _canonicalBuiltinKey(rawEquip);
        var eqDb = /\bdumbbell\b/.test(eqCanon) && !/\b(barbell|cable|band|machine|dip bar|parallettes)\b/.test(eqCanon);
        var eqCable = /\bcable\b/.test(eqCanon) && !/\b(dumbbell|barbell|band|machine)\b/.test(eqCanon);
        var eqMach = /\bmachine\b/.test(eqCanon) && !/\b(dumbbell|barbell|band|cable)\b/.test(eqCanon);
        var eqBand = /\bbands?\b/.test(eqCanon) && !/\b(dumbbell|barbell|cable|machine)\b/.test(eqCanon);
        if (eqDb) singleEquipIntent = "dumbbell";
        else if (eqCable) singleEquipIntent = "cable";
        else if (eqMach) singleEquipIntent = "machine";
        else if (eqBand) singleEquipIntent = "band";
    }
    var _isEquipIntentCompatibleEntry = function(entry) {
        if (!singleEquipIntent || !entry)
            return true;
        var candTitleCanon = entry.canon;
        var candEqCanon = entry.eqCanon;
        if (singleEquipIntent === "dumbbell") {
            if (/\bdead bug\b/.test(exNameCanon) && candTitleCanon === "dead bug")
                return false;
            if (/\b(barbell|cable|machine|smith|leverage|sled)\b/.test(candTitleCanon))
                return false;
            if (/\b(barbell|cable|machine|smith)\b/.test(candEqCanon) && /\b(bench press|chest press|squat|row|curl|shoulder press|overhead press)\b/.test(exNameCanon))
                return false;
        } else if (singleEquipIntent === "cable") {
            if (/\b(barbell|dumbbell|smith)\b/.test(candTitleCanon))
                return false;
        } else if (singleEquipIntent === "machine") {
            if (/\b(barbell|dumbbell|cable)\b/.test(candTitleCanon))
                return false;
        } else if (singleEquipIntent === "band") {
            if (/\b(leg|hamstring) curl\b/.test(exNameCanon) && (!/\bbands?\b/.test(candTitleCanon) || /\bseated\b/.test(candTitleCanon)))
                return false;
            if (/\b(barbell|dumbbell|machine|smith)\b/.test(candTitleCanon) || /\bmachine\b/.test(candEqCanon))
                return false;
        }
        return true;
    };
    var segments = [];
    if (singleEquipIntent)
        segments.push(singleEquipIntent + " " + exName);
    segments.push(exName);
    if (exName.indexOf("/") !== -1) {
        var splitSegs = exName.split("/");
        for (var s = 0; s < splitSegs.length; s++) {
            var trimmed = splitSegs[s].trim();
            if (trimmed)
                segments.push(trimmed);
        }
    }
    var byVariant = idx.byVariant;
    var entries = idx.entries;
    // Passes 1 & 2 per segment in priority order (equip-qualified -> full name -> primary before "/" -> fallback after "/"):
    // O(1) lookup via byVariant with identical lowest-library-index tie-breaking.
    for (var sIdx = 0; sIdx < segments.length; sIdx++) {
        // Pass 1: Direct / canonical / depluralized / compact match on this segment
        var vars = _exerciseLookupVariants(segments[sIdx]);
        var bestEntry = null;
        for (var v = 0; v < vars.length; v++) {
            var bucket = byVariant[vars[v]];
            if (!bucket)
                continue;
            for (var b = 0; b < bucket.length; b++) {
                var candEntry = bucket[b];
                if (bestEntry && candEntry.idx >= bestEntry.idx)
                    break;
                if (_isEquipIntentCompatibleEntry(candEntry)) {
                    bestEntry = candEntry;
                    break;
                }
            }
        }
        if (bestEntry)
            return bestEntry.item;

        // Pass 2: Ordered synonym preference on this segment
        var segKey = normalizeExerciseLookupKey(segments[sIdx]);
        var segCanon = _canonicalBuiltinKey(segments[sIdx]);
        var segDeplural = _depluralLookupKey(segCanon);
        var aliasLookupKeys = [segKey];
        if (segCanon && aliasLookupKeys.indexOf(segCanon) === -1)
            aliasLookupKeys.push(segCanon);
        if (segDeplural && aliasLookupKeys.indexOf(segDeplural) === -1)
            aliasLookupKeys.push(segDeplural);
        var orderedAliases = [];
        for (var ak = 0; ak < aliasLookupKeys.length; ak++) {
            var aKey = aliasLookupKeys[ak];
            var foundList = Object.prototype.hasOwnProperty.call(EXERCISE_SYNONYM_ALIASES, aKey)
                ? EXERCISE_SYNONYM_ALIASES[aKey]
                : null;
            if (Array.isArray(foundList) && foundList.length > 0) {
                orderedAliases = foundList;
                break;
            }
        }
        for (var oa = 0; oa < orderedAliases.length; oa++) {
            var aliasVars = _exerciseLookupVariants(orderedAliases[oa]);
            var bestAliasEntry = null;
            for (var av = 0; av < aliasVars.length; av++) {
                var aBucket = byVariant[aliasVars[av]];
                if (!aBucket)
                    continue;
                for (var ab = 0; ab < aBucket.length; ab++) {
                    var aCand = aBucket[ab];
                    if (bestAliasEntry && aCand.idx >= bestAliasEntry.idx)
                        break;
                    if (_isEquipIntentCompatibleEntry(aCand)) {
                        bestAliasEntry = aCand;
                        break;
                    }
                }
            }
            if (bestAliasEntry)
                return bestAliasEntry.item;

            var aliasNorm = normalizeExerciseLookupKey(orderedAliases[oa]);
            if (aliasNorm.length > 0) {
                for (var nj2 = 0; nj2 < entries.length; nj2++) {
                    var pEntry = entries[nj2];
                    if (pEntry.norm.indexOf(aliasNorm) === 0 && _isEquipIntentCompatibleEntry(pEntry))
                        return pEntry.item;
                }
            }
        }
    }

    var exCanon = exNameCanon;
    var exWords = exCanon ? exCanon.split(" ") : [];
    var tokens = [];
    for (var tw = 0; tw < exWords.length; tw++) {
        if (exWords[tw].length >= 3)
            tokens.push(exWords[tw]);
    }
    if (tokens.length >= 2) {
        var matches = [];
        var maxCandTokens = tokens.length + 2;
        for (var m = 0; m < entries.length; m++) {
            var cEntry = entries[m];
            if (!cEntry.canon || cEntry.longTokenCount > maxCandTokens)
                continue;
            var allPresent = true;
            var wSet = cEntry.wordsSet;
            for (var t = 0; t < tokens.length; t++) {
                if (!wSet[tokens[t]]) {
                    allPresent = false;
                    break;
                }
            }
            if (!allPresent)
                continue;
            if (!_isPass3CanonCompatible(exCanon, cEntry.canon, tokens.length, cEntry.longTokenCount) || !_isEquipIntentCompatibleEntry(cEntry))
                continue;
            matches.push(cEntry.item);
        }
        if (matches.length === 1)
            return matches[0];
        if (matches.length > 1) {
            matches.sort(function(x, y) {
                return String(x.title || x.name || "").length - String(y.title || y.name || "").length;
            });
            return matches[0];
        }
    }
    return null;
}

function _nexusRelTitleHint(relPath, libTitleByRel) {
    var rel = String(relPath || "").trim();
    if (!rel)
        return "";
    if (libTitleByRel && libTitleByRel[rel])
        return libTitleByRel[rel];
    return rel.replace(/^.*\//, "").replace(/\.md$/i, "").replace(/_/g, " ");
}

var MODERN_EXERCISES_PRESETS = [
    { name: "Bulgarian Split Squat", category: "legs", primaryMuscles: ["quadriceps", "glutes"], secondaryMuscles: ["hamstrings"], equipment: "dumbbell", level: "intermediate", sets: 3, reps: "10", weight: 20, restSec: 75 },
    { name: "Nordic Hamstring Curl", category: "legs", primaryMuscles: ["hamstrings"], secondaryMuscles: ["calves", "glutes"], equipment: "body only", level: "expert", sets: 3, reps: "6", weight: 0, restSec: 90 },
    { name: "Cable Woodchopper", category: "core", primaryMuscles: ["abdominals"], secondaryMuscles: ["shoulders"], equipment: "cable", level: "intermediate", sets: 3, reps: "12", weight: 15, restSec: 60 },
    { name: "Thoracic Spine Mobility", category: "mobility", primaryMuscles: ["middle back", "shoulders"], secondaryMuscles: ["lower back"], equipment: "body only", level: "beginner", sets: 2, reps: "10", weight: 0, restSec: 30 },
    { name: "Wall Sit", category: "legs", primaryMuscles: ["quadriceps"], secondaryMuscles: ["glutes"], equipment: "body only", level: "beginner", sets: 3, reps: "1", weight: 0, durationSec: 45, restSec: 45 },
    { name: "Burpee", category: "cardio", primaryMuscles: ["quadriceps", "chest"], secondaryMuscles: ["abdominals", "shoulders"], equipment: "body only", level: "intermediate", sets: 3, reps: "12", weight: 0, restSec: 60 },
    { name: "Bayesian Cable Curl", category: "arms", primaryMuscles: ["biceps"], secondaryMuscles: ["forearms"], equipment: "cable", level: "intermediate", sets: 3, reps: "12", weight: 12, restSec: 60 },
    { name: "Cable Lateral Raise", category: "shoulders", primaryMuscles: ["shoulders"], secondaryMuscles: ["traps"], equipment: "cable", level: "beginner", sets: 3, reps: "15", weight: 7, restSec: 45 },
    { name: "Incline Dumbbell Y-Raise", category: "shoulders", primaryMuscles: ["shoulders", "middle back"], secondaryMuscles: ["traps"], equipment: "dumbbell", level: "intermediate", sets: 3, reps: "12", weight: 6, restSec: 45 },
    { name: "Pendlay Row", category: "back", primaryMuscles: ["middle back", "lats"], secondaryMuscles: ["biceps", "lower back"], equipment: "barbell", level: "intermediate", sets: 4, reps: "6", weight: 65, restSec: 90 },
    { name: "Chest-Supported Dumbbell Row", category: "back", primaryMuscles: ["middle back", "lats"], secondaryMuscles: ["biceps", "shoulders"], equipment: "dumbbell", level: "beginner", sets: 3, reps: "10", weight: 22, restSec: 75 },
    { name: "Pec Deck Fly", category: "chest", primaryMuscles: ["chest"], secondaryMuscles: ["shoulders"], equipment: "machine", level: "beginner", sets: 3, reps: "12", weight: 40, restSec: 60 },
    { name: "Reverse Pec Deck Fly", category: "shoulders", primaryMuscles: ["shoulders", "middle back"], secondaryMuscles: ["traps"], equipment: "machine", level: "beginner", sets: 3, reps: "15", weight: 30, restSec: 60 },
    { name: "Copenhagen Plank", category: "core", primaryMuscles: ["adductors", "abdominals"], secondaryMuscles: ["glutes"], equipment: "body only", level: "intermediate", sets: 3, reps: "1", weight: 0, durationSec: 30, restSec: 45 },
    { name: "Hollow Body Hold", category: "core", primaryMuscles: ["abdominals"], secondaryMuscles: ["lower back"], equipment: "body only", level: "intermediate", sets: 3, reps: "1", weight: 0, durationSec: 40, restSec: 45 },
    { name: "Cossack Squat", category: "legs", primaryMuscles: ["adductors", "quadriceps"], secondaryMuscles: ["glutes", "hamstrings"], equipment: "body only", level: "intermediate", sets: 3, reps: "10", weight: 0, restSec: 60 },
    { name: "Zone 2 Cycling", category: "cardio", primaryMuscles: ["quadriceps", "calves"], secondaryMuscles: ["glutes", "hamstrings"], equipment: "machine", level: "beginner", sets: 1, reps: "1", weight: 0, durationSec: 1800, restSec: 60 },
    { name: "Dragon Flag", category: "core", primaryMuscles: ["abdominals"], secondaryMuscles: ["lats", "lower back"], equipment: "body only", level: "expert", sets: 3, reps: "6", weight: 0, restSec: 90 },
    { name: "Landmine Press", category: "shoulders", primaryMuscles: ["shoulders", "chest"], secondaryMuscles: ["triceps", "abdominals"], equipment: "barbell", level: "intermediate", sets: 3, reps: "10", weight: 25, restSec: 75 },
    { name: "Meadows Row", category: "back", primaryMuscles: ["lats", "middle back"], secondaryMuscles: ["biceps", "forearms"], equipment: "barbell", level: "intermediate", sets: 3, reps: "10", weight: 30, restSec: 75 },
    { name: "Dead Hang", category: "back", primaryMuscles: ["forearms", "lats"], secondaryMuscles: ["shoulders"], equipment: "body only", level: "beginner", sets: 3, reps: "1", weight: 0, durationSec: 45, restSec: 60 },
    { name: "Scapular Wall Slide", category: "mobility", primaryMuscles: ["shoulders", "middle back"], secondaryMuscles: ["traps"], equipment: "body only", level: "beginner", sets: 2, reps: "12", weight: 0, restSec: 30 },
    { name: "90-90 Hip Switch", category: "mobility", primaryMuscles: ["glutes", "adductors"], secondaryMuscles: ["abductors"], equipment: "body only", level: "beginner", sets: 2, reps: "10", weight: 0, restSec: 30 },
    { name: "Bird Dog", category: "core", primaryMuscles: ["lower back", "glutes"], secondaryMuscles: ["abdominals"], equipment: "body only", level: "beginner", sets: 3, reps: "12", weight: 0, restSec: 45 },
    { name: "Pigeon Stretch", category: "mobility", primaryMuscles: ["glutes"], secondaryMuscles: ["hamstrings", "adductors"], equipment: "body only", level: "beginner", sets: 2, reps: "1", weight: 0, durationSec: 60, restSec: 30 },
    { name: "Lat Pulldown", category: "back", primaryMuscles: ["lats", "middle back"], secondaryMuscles: ["biceps", "shoulders"], equipment: "cable", level: "beginner", sets: 3, reps: "10", weight: 50, restSec: 75 },
    { name: "Seated Cable Row", category: "back", primaryMuscles: ["middle back", "lats"], secondaryMuscles: ["biceps", "shoulders"], equipment: "cable", level: "beginner", sets: 3, reps: "12", weight: 45, restSec: 75 },
    { name: "Conventional Barbell Deadlift", category: "back", primaryMuscles: ["lower back", "hamstrings", "glutes"], secondaryMuscles: ["quadriceps", "traps", "forearms"], equipment: "barbell", level: "intermediate", sets: 4, reps: "5", weight: 100, restSec: 120 },
    { name: "Barbell Shrug", category: "shoulders", primaryMuscles: ["traps"], secondaryMuscles: ["forearms"], equipment: "barbell", level: "beginner", sets: 3, reps: "12", weight: 60, restSec: 60 },
    { name: "Lying Barbell Skull Crusher", category: "arms", primaryMuscles: ["triceps"], secondaryMuscles: ["forearms"], equipment: "barbell", level: "intermediate", sets: 3, reps: "10", weight: 25, restSec: 75 },
    { name: "Kettlebell Swing", category: "legs", primaryMuscles: ["glutes", "hamstrings"], secondaryMuscles: ["lower back", "abdominals", "shoulders"], equipment: "kettlebell", level: "intermediate", sets: 3, reps: "15", weight: 20, restSec: 60 },
    { name: "Floor Crunch", category: "core", primaryMuscles: ["abdominals"], secondaryMuscles: [], equipment: "body only", level: "beginner", sets: 3, reps: "15", weight: 0, restSec: 45 },
    { name: "Australian Pull-Up", category: "back", primaryMuscles: ["middle back", "lats"], secondaryMuscles: ["biceps", "shoulders"], equipment: "body only", level: "beginner", sets: 3, reps: "12", weight: 0, restSec: 60 },
    { name: "Chin-Up", category: "back", primaryMuscles: ["lats", "biceps"], secondaryMuscles: ["middle back", "forearms"], equipment: "body only", level: "intermediate", sets: 3, reps: "8", weight: 0, restSec: 90 },
    { name: "Bar Muscle-Up", category: "back", primaryMuscles: ["lats", "chest"], secondaryMuscles: ["triceps", "biceps", "abdominals"], equipment: "body only", level: "expert", sets: 3, reps: "5", weight: 0, restSec: 120 },
    { name: "Pike Push-Up", category: "shoulders", primaryMuscles: ["shoulders"], secondaryMuscles: ["triceps", "chest"], equipment: "body only", level: "intermediate", sets: 3, reps: "10", weight: 0, restSec: 75 },
    { name: "Archer Push-Up", category: "chest", primaryMuscles: ["chest"], secondaryMuscles: ["triceps", "shoulders", "abdominals"], equipment: "body only", level: "intermediate", sets: 3, reps: "10", weight: 0, restSec: 60 },
    { name: "Decline Bench Press", category: "chest", primaryMuscles: ["chest"], secondaryMuscles: ["triceps", "shoulders"], equipment: "barbell", level: "intermediate", sets: 3, reps: "10", weight: 55, restSec: 90 },
    { name: "Barbell Hip Thrust", category: "legs", primaryMuscles: ["glutes"], secondaryMuscles: ["hamstrings", "quadriceps"], equipment: "barbell", level: "intermediate", sets: 4, reps: "10", weight: 80, restSec: 90 },
    { name: "Dumbbell Chest Fly", category: "chest", primaryMuscles: ["chest"], secondaryMuscles: ["shoulders"], equipment: "dumbbell", level: "beginner", sets: 3, reps: "12", weight: 14, restSec: 60 },
    { name: "Overhead Cable Triceps Extension", category: "arms", primaryMuscles: ["triceps"], secondaryMuscles: ["shoulders"], equipment: "cable", level: "beginner", sets: 3, reps: "12", weight: 20, restSec: 60 },
    { name: "EZ-Bar Preacher Curl", category: "arms", primaryMuscles: ["biceps"], secondaryMuscles: ["forearms"], equipment: "barbell", level: "beginner", sets: 3, reps: "10", weight: 25, restSec: 60 },
    { name: "Seated Calf Raise", category: "legs", primaryMuscles: ["calves"], secondaryMuscles: [], equipment: "machine", level: "beginner", sets: 4, reps: "15", weight: 35, restSec: 60 },
    { name: "Hanging Knee Raise", category: "core", primaryMuscles: ["abdominals"], secondaryMuscles: ["forearms"], equipment: "body only", level: "beginner", sets: 3, reps: "12", weight: 0, restSec: 60 },
    { name: "Reverse Back Extension", category: "back", primaryMuscles: ["lower back", "glutes"], secondaryMuscles: ["hamstrings"], equipment: "body only", level: "beginner", sets: 3, reps: "12", weight: 0, restSec: 60 },
    { name: "Dumbbell Step-Up", category: "legs", primaryMuscles: ["quadriceps", "glutes"], secondaryMuscles: ["hamstrings", "calves"], equipment: "dumbbell", level: "beginner", sets: 3, reps: "10", weight: 14, restSec: 60 },
    { name: "Single-Leg Shrimp Squat", category: "legs", primaryMuscles: ["quadriceps", "glutes"], secondaryMuscles: ["hamstrings", "abdominals"], equipment: "body only", level: "expert", sets: 3, reps: "8", weight: 0, restSec: 75 }
];

var _modernPresetSearchCache = null;

function _getModernPresetSearchCache() {
    if (_modernPresetSearchCache)
        return _modernPresetSearchCache;
    var out = [];
    for (var mp = 0; mp < MODERN_EXERCISES_PRESETS.length; mp++) {
        var mex = MODERN_EXERCISES_PRESETS[mp];
        var mKey = normalizeExerciseLookupKey(mex.name);
        if (!mKey)
            continue;
        var mCat = normalizeCategory(mex.category);
        var item = {
            id: "modern:" + mKey,
            source: "template",
            sourceLabel: "Library",
            title: mex.name,
            relPath: "",
            category: mCat,
            primaryMuscles: mex.primaryMuscles.slice(),
            secondaryMuscles: mex.secondaryMuscles.slice(),
            equipment: mex.equipment || "",
            level: mex.level || "intermediate",
            force: "",
            mechanic: "",
            previewUrl: "",
            animationUrl: "",
            usedRecently: false,
            sets: mex.sets || 3,
            reps: String(mex.reps || "10"),
            weight: mex.weight || 0,
            weightUnit: mex.weightUnit === "lb" ? "lb" : "kg",
            restSec: (mex.restSec !== undefined && mex.restSec !== null && Number.isFinite(Number(mex.restSec)) && Number(mex.restSec) >= 0) ? Math.round(Number(mex.restSec)) : 75,
            durationSec: mex.durationSec || 0
        };
        var titleKey = _canonicalBuiltinKey(item.title);
        var titleDeplural = _depluralLookupKey(titleKey);
        var metaBlob = _canonicalBuiltinKey(
            item.title + " " + item.primaryMuscles.join(" ") + " " + item.secondaryMuscles.join(" ") + " " + item.equipment + " " + item.category
        );
        var metaDeplural = _depluralLookupKey(metaBlob);
        out.push({
            mKey: mKey,
            entry: {
                item: item,
                titleKey: titleKey,
                titleDeplural: titleDeplural,
                titleCompact: titleDeplural.replace(/\s+/g, ""),
                paddedTitleKey: " " + titleKey,
                paddedTitleDeplural: " " + titleDeplural,
                metaBlob: metaBlob,
                metaDeplural: metaDeplural,
                defaultScore: 10,
                sourceBonus: 5
            }
        });
    }
    _modernPresetSearchCache = out;
    return out;
}

function _buildIndexedCatalogEntry(item) {
    var titleKey = _canonicalBuiltinKey(item.title);
    var titleDeplural = _depluralLookupKey(titleKey);
    var metaBlob = _canonicalBuiltinKey(
        item.title + " " + item.primaryMuscles.join(" ") + " "
        + item.secondaryMuscles.join(" ") + " " + item.equipment + " " + item.category
    );
    var metaDeplural = _depluralLookupKey(metaBlob);
    return {
        item: item,
        titleKey: titleKey,
        titleDeplural: titleDeplural,
        titleCompact: titleDeplural.replace(/\s+/g, ""),
        paddedTitleKey: " " + titleKey,
        paddedTitleDeplural: " " + titleDeplural,
        metaBlob: metaBlob,
        metaDeplural: metaDeplural,
        defaultScore: (item.usedRecently ? 120 : 0)
            + (item.source === "nexus" ? 50 : (item.source === "history" ? 25 : 10)),
        sourceBonus: (item.source === "nexus" ? 30 : (item.usedRecently ? 20 : 5))
    };
}

function _computeStateDaysSignature(state) {
    var days = (state && state.days && typeof state.days === "object") ? state.days : null;
    if (!days)
        return "";
    var keys = Object.keys(days);
    if (keys.length === 0)
        return "0";
    var parts = [String(keys.length)];
    for (var i = 0; i < keys.length; i++) {
        var dk = keys[i];
        var exArr = Array.isArray(days[dk]?.exercises) ? days[dk].exercises : null;
        var elen = exArr ? exArr.length : 0;
        parts.push(dk + ":" + elen);
        for (var j = 0; j < elen; j++) {
            var ex = exArr[j];
            if (!ex)
                continue;
            var w = Number(ex.weight) || 0;
            if (w <= 0 && Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                for (var s = 0; s < ex.setLogs.length; s++) {
                    var sw = Number(ex.setLogs[s]?.weight);
                    if (Number.isFinite(sw) && sw > w)
                        w = sw;
                }
            }
            parts.push(
                String(ex.name || "") + "|" + String(ex.category || "") + "|" + String(ex.sets || "")
                + "|" + String(ex.reps || "") + "|" + String(w) + "|" + String(ex.weightUnit || "")
                + "|" + String(ex.restSec !== undefined && ex.restSec !== null ? ex.restSec : "")
                + "|" + String(ex.durationSec || "") + "|" + String(ex.nexusRelPath || "")
                + "|" + String(ex.equipment || "")
                + "|" + (Array.isArray(ex.primaryMuscles) ? ex.primaryMuscles.join(",") : String(ex.primaryMuscles || ""))
                + "|" + (Array.isArray(ex.secondaryMuscles) ? ex.secondaryMuscles.join(",") : String(ex.secondaryMuscles || ""))
                + "|" + String(ex.previewUrl || "")
                + "|" + String(ex.animationUrl || "")
            );
        }
    }
    return parts.join(";");
}

var _searchCatalogCache = {
    nexusIndex: null,
    stateRef: undefined,
    stateSig: "",
    index: null
};

function buildSearchCatalogIndex(nexusLibrary, state) {
    var lib = Array.isArray(nexusLibrary) ? nexusLibrary : [];
    var nxIndex = _getNexusLookupIndex(lib);
    var stateSig = _computeStateDaysSignature(state);
    if (_searchCatalogCache.index
            && _searchCatalogCache.nexusIndex === nxIndex
            && _searchCatalogCache.stateSig === stateSig) {
        return _searchCatalogCache.index;
    }
    var libTitleByRel = nxIndex.titleByRel;

    var historyByRel = Object.create(null);
    var historyByKey = Object.create(null);
    var historyList = [];
    var days = (state && state.days && typeof state.days === "object") ? state.days : {};
    var dayKeys = Object.keys(days).sort().reverse();
    for (var d = 0; d < dayKeys.length; d++) {
        var day = days[dayKeys[d]];
        var exArr = Array.isArray(day?.exercises) ? day.exercises : [];
        for (var e = 0; e < exArr.length; e++) {
            var ex = exArr[e];
            if (!ex || !ex.name)
                continue;
            var hKey = normalizeExerciseLookupKey(ex.name);
            var rawHRel = String(ex.nexusRelPath || "").trim();
            var hRel = (rawHRel && isLinkedNexusNoteCompatible(ex.name, _nexusRelTitleHint(rawHRel, libTitleByRel)))
                ? rawHRel
                : "";
            var hasExRest = ex.restSec !== undefined && ex.restSec !== null && String(ex.restSec).trim() !== "" && Number.isFinite(Number(ex.restSec)) && Number(ex.restSec) >= 0;
            var histWeight = Number(ex.weight) || 0;
            if (histWeight <= 0 && Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                for (var hsl = 0; hsl < ex.setLogs.length; hsl++) {
                    var hw = Number(ex.setLogs[hsl]?.weight);
                    if (Number.isFinite(hw) && hw > histWeight)
                        histWeight = hw;
                }
            }
            var entry = {
                name: String(ex.name),
                category: normalizeCategory(ex.category),
                sets: Number(ex.sets) || 3,
                reps: String(ex.reps || "10"),
                weight: histWeight,
                weightUnit: ex.weightUnit === "lb" ? "lb" : "kg",
                restSec: hasExRest ? Math.round(Number(ex.restSec)) : 90,
                durationSec: Number(ex.durationSec) || 0,
                nexusRelPath: hRel,
                equipment: String(ex.equipment || ""),
                primaryMuscles: normalizeStringList(ex.primaryMuscles),
                secondaryMuscles: normalizeStringList(ex.secondaryMuscles),
                previewUrl: String(ex.previewUrl || ""),
                animationUrl: String(ex.animationUrl || "")
            };
            if (hRel && !historyByRel[hRel])
                historyByRel[hRel] = entry;
            if (hKey && !historyByKey[hKey]) {
                historyByKey[hKey] = entry;
                historyList.push(entry);
            }
        }
    }

    var entries = [];
    var seenKeys = Object.create(null);
    var nxTemplates = nxIndex.catalogTemplates;
    for (var i = 0; i < nxTemplates.length; i++) {
        var tpl = nxTemplates[i];
        var hist = (tpl.relPath && historyByRel[tpl.relPath]) || historyByKey[tpl.nKey] || null;
        seenKeys[tpl.nKey] = true;
        var usedRecently = hist !== null;
        var nxItem = {
            id: tpl.id,
            source: "nexus",
            sourceLabel: "Nexus",
            title: tpl.title,
            relPath: tpl.relPath,
            category: tpl.category,
            primaryMuscles: tpl.primaryMuscles,
            secondaryMuscles: tpl.secondaryMuscles,
            equipment: tpl.equipment,
            level: tpl.level,
            force: tpl.force,
            mechanic: tpl.mechanic,
            previewUrl: tpl.previewUrl,
            animationUrl: tpl.animationUrl,
            usedRecently: usedRecently,
            sets: hist ? hist.sets : 0,
            reps: hist ? hist.reps : "",
            weight: hist ? hist.weight : 0,
            weightUnit: hist ? hist.weightUnit : "",
            restSec: hist ? hist.restSec : -1,
            durationSec: hist ? hist.durationSec : 0
        };
        entries.push({
            item: nxItem,
            titleKey: tpl.titleKey,
            titleDeplural: tpl.titleDeplural,
            titleCompact: tpl.titleCompact,
            paddedTitleKey: tpl.paddedTitleKey,
            paddedTitleDeplural: tpl.paddedTitleDeplural,
            metaBlob: tpl.metaBlob,
            metaDeplural: tpl.metaDeplural,
            defaultScore: (usedRecently ? 120 : 0) + 50,
            sourceBonus: 30
        });
    }

    for (var h = 0; h < historyList.length; h++) {
        var hi = historyList[h];
        var hk = normalizeExerciseLookupKey(hi.name);
        if (seenKeys[hk])
            continue;
        seenKeys[hk] = true;
        var hCat = normalizeCategory(hi.category);
        var hBuiltin = lookupBuiltinExerciseMetadata(hi);
        var hMatched = (hi.primaryMuscles.length === 0 && !hBuiltin && lib.length > 0)
            ? matchNexusExercise(hi, lib)
            : null;
        var hMatchedPri = hMatched
            ? normalizeStringList(hMatched.primaryMuscles !== undefined ? hMatched.primaryMuscles : hMatched.muscleGroup)
            : [];
        var hMatchedSec = hMatched ? normalizeStringList(hMatched.secondaryMuscles) : [];
        var hPri = hi.primaryMuscles.length > 0
            ? hi.primaryMuscles
            : ((hBuiltin && Array.isArray(hBuiltin.primaryMuscles) && hBuiltin.primaryMuscles.length > 0)
                ? hBuiltin.primaryMuscles.slice()
                : (hMatchedPri.length > 0 ? hMatchedPri : fallbackMusclesForCategory(hCat)));
        var hSec = hi.secondaryMuscles.length > 0
            ? hi.secondaryMuscles
            : ((hBuiltin && Array.isArray(hBuiltin.secondaryMuscles))
                ? hBuiltin.secondaryMuscles.slice()
                : hMatchedSec);
        entries.push(_buildIndexedCatalogEntry({
            id: "history:" + hk,
            source: "history",
            sourceLabel: "Recent",
            title: hi.name,
            relPath: hi.nexusRelPath || (hMatched ? String(hMatched.relPath || "").trim() : ""),
            category: hCat,
            primaryMuscles: hPri,
            secondaryMuscles: hSec,
            equipment: hi.equipment || (hBuiltin && hBuiltin.equipment) || (hMatched && String(hMatched.equipment || "")) || "",
            level: (hBuiltin && hBuiltin.level) || (hMatched && String(hMatched.level || "")) || "",
            force: (hBuiltin && hBuiltin.force) || (hMatched && String(hMatched.force || "")) || "",
            mechanic: (hBuiltin && hBuiltin.mechanic) || (hMatched && String(hMatched.mechanic || "")) || "",
            previewUrl: hi.previewUrl,
            animationUrl: hi.animationUrl,
            usedRecently: true,
            sets: hi.sets,
            reps: hi.reps,
            weight: hi.weight,
            weightUnit: hi.weightUnit || "kg",
            restSec: hi.restSec,
            durationSec: hi.durationSec
        }));
    }

    var tplKeys = Object.keys(ROUTINE_TEMPLATES);
    for (var tk = 0; tk < tplKeys.length; tk++) {
        var tplExList = ROUTINE_TEMPLATES[tplKeys[tk]].exercises || [];
        for (var te = 0; te < tplExList.length; te++) {
            var tex = tplExList[te];
            var tKey = normalizeExerciseLookupKey(tex.name);
            if (!tKey || seenKeys[tKey])
                continue;
            seenKeys[tKey] = true;
            var tCat = normalizeCategory(tex.category);
            var tBuiltin = lookupBuiltinExerciseMetadata(tex);
            var tPri = normalizeStringList(tex.primaryMuscles);
            var tMatched = (tPri.length === 0 && !tBuiltin && lib.length > 0)
                ? matchNexusExercise(tex, lib)
                : null;
            if (tPri.length === 0 && tBuiltin && Array.isArray(tBuiltin.primaryMuscles) && tBuiltin.primaryMuscles.length > 0)
                tPri = tBuiltin.primaryMuscles.slice();
            if (tPri.length === 0 && tMatched)
                tPri = normalizeStringList(tMatched.primaryMuscles !== undefined ? tMatched.primaryMuscles : tMatched.muscleGroup);
            if (tPri.length === 0)
                tPri = fallbackMusclesForCategory(tCat);
            var tSec = normalizeStringList(tex.secondaryMuscles);
            if (tSec.length === 0 && tBuiltin && Array.isArray(tBuiltin.secondaryMuscles))
                tSec = tBuiltin.secondaryMuscles.slice();
            if (tSec.length === 0 && tMatched)
                tSec = normalizeStringList(tMatched.secondaryMuscles);
            entries.push(_buildIndexedCatalogEntry({
                id: "template:" + tKey,
                source: "template",
                sourceLabel: "Preset",
                title: tex.name,
                relPath: tMatched ? String(tMatched.relPath || "").trim() : "",
                category: tCat,
                primaryMuscles: tPri,
                secondaryMuscles: tSec,
                equipment: String(tex.equipment || (tBuiltin && tBuiltin.equipment) || (tMatched && tMatched.equipment) || ""),
                level: String(tex.level || (tBuiltin && tBuiltin.level) || (tMatched && tMatched.level) || ""),
                force: String(tex.force || (tBuiltin && tBuiltin.force) || (tMatched && tMatched.force) || ""),
                mechanic: String(tex.mechanic || (tBuiltin && tBuiltin.mechanic) || (tMatched && tMatched.mechanic) || ""),
                previewUrl: "",
                animationUrl: "",
                usedRecently: false,
                sets: tex.sets || 3,
                reps: String(tex.reps || "10"),
                weight: tex.weight || 0,
                weightUnit: tex.weightUnit === "lb" ? "lb" : "kg",
                restSec: (tex.restSec !== undefined && tex.restSec !== null && Number.isFinite(Number(tex.restSec)) && Number(tex.restSec) >= 0) ? Math.round(Number(tex.restSec)) : 90,
                durationSec: tex.durationSec || 0
            }));
        }
    }

    var modernCache = _getModernPresetSearchCache();
    for (var mp = 0; mp < modernCache.length; mp++) {
        var mc = modernCache[mp];
        if (seenKeys[mc.mKey])
            continue;
        seenKeys[mc.mKey] = true;
        entries.push(mc.entry);
    }

    var defaultSorted = entries.slice().sort(function(a, b) {
        if (b.defaultScore !== a.defaultScore)
            return b.defaultScore - a.defaultScore;
        return a.item.title.localeCompare(b.item.title);
    });
    var defaultOrder = new Array(defaultSorted.length);
    for (var di = 0; di < defaultSorted.length; di++)
        defaultOrder[di] = defaultSorted[di].item;

    var built = {
        entries: entries,
        defaultOrder: defaultOrder
    };
    _searchCatalogCache.nexusIndex = nxIndex;
    _searchCatalogCache.stateRef = state;
    _searchCatalogCache.stateSig = stateSig;
    _searchCatalogCache.index = built;
    return built;
}

function _getSearchCatalogIndex(nexusLibrary, state) {
    return buildSearchCatalogIndex(nexusLibrary, state);
}

function searchExercisesCatalog(query, nexusLibrary, state, maxResults, prebuiltIndex) {
    var limit = Math.max(1, Math.min(50, Math.round(Number(maxResults) || 20)));
    var index = (prebuiltIndex && Array.isArray(prebuiltIndex.entries) && Array.isArray(prebuiltIndex.defaultOrder))
        ? prebuiltIndex
        : _getSearchCatalogIndex(nexusLibrary, state);

    var qNorm = _canonicalBuiltinKey(query);
    if (!qNorm)
        return index.defaultOrder.slice(0, limit);

    var qDeplural = _depluralLookupKey(qNorm);
    var qTokens = qNorm.split(" ");
    var qDepluralTokens = qDeplural ? qDeplural.split(" ") : [];
    var qCompact = qDeplural.replace(/\s+/g, "");
    var paddedQNorm = " " + qNorm;
    var paddedQDeplural = " " + qDeplural;
    var qAliasTargets = [];
    var qRawKey = normalizeExerciseLookupKey(query);
    var qAliasKeys = [qRawKey, qNorm, qDeplural];
    for (var qak = 0; qak < qAliasKeys.length; qak++) {
        var qaKey = qAliasKeys[qak];
        var aList = Object.prototype.hasOwnProperty.call(EXERCISE_SYNONYM_ALIASES, qaKey)
            ? EXERCISE_SYNONYM_ALIASES[qaKey]
            : null;
        if (!Array.isArray(aList))
            continue;
        for (var ai = 0; ai < aList.length; ai++) {
            var aCanon = _depluralLookupKey(_canonicalBuiltinKey(aList[ai]));
            if (aCanon && qAliasTargets.indexOf(aCanon) === -1)
                qAliasTargets.push(aCanon);
        }
    }

    var entries = index.entries;
    var qTokLen = qTokens.length;
    var qAliasLen = qAliasTargets.length;
    var hasCompact = qCompact.length >= 4;
    var scored = [];

    for (var c = 0; c < entries.length; c++) {
        var rec = entries[c];
        var titleKey = rec.titleKey;
        var titleDeplural = rec.titleDeplural;
        var titleCompact = rec.titleCompact;
        var metaBlob = rec.metaBlob;
        var metaDeplural = rec.metaDeplural;

        var matchesAll = true;
        for (var qt = 0; qt < qTokLen; qt++) {
            var tok = qTokens[qt];
            var dTok = qDepluralTokens[qt] || tok;
            if (metaBlob.indexOf(tok) === -1 && metaDeplural.indexOf(dTok) === -1) {
                matchesAll = false;
                break;
            }
        }
        var compactFallback = false;
        if (!matchesAll && hasCompact && titleCompact.indexOf(qCompact) !== -1) {
            matchesAll = true;
            compactFallback = true;
        }
        var aliasMatchRank = 0;
        if (!matchesAll && qAliasLen > 0) {
            for (var at = 0; at < qAliasLen; at++) {
                var target = qAliasTargets[at];
                if (titleDeplural === target) {
                    matchesAll = true;
                    aliasMatchRank = 640 - Math.min(40, at * 10);
                    break;
                }
                if (titleDeplural.indexOf(target) === 0) {
                    matchesAll = true;
                    aliasMatchRank = Math.max(aliasMatchRank, 480 - Math.min(40, at * 10));
                }
            }
        }
        if (!matchesAll)
            continue;

        var score = 0;
        if (aliasMatchRank > 0) {
            score = aliasMatchRank;
        } else if (titleKey === qNorm || titleDeplural === qDeplural || (hasCompact && titleCompact === qCompact)) {
            score = 1000;
        } else if (titleKey.indexOf(qNorm) === 0 || titleDeplural.indexOf(qDeplural) === 0 || (hasCompact && titleCompact.indexOf(qCompact) === 0)) {
            score = 700;
        } else if (rec.paddedTitleKey.indexOf(paddedQNorm) !== -1 || rec.paddedTitleDeplural.indexOf(paddedQDeplural) !== -1) {
            score = 520;
        } else if (titleKey.indexOf(qNorm) !== -1 || titleDeplural.indexOf(qDeplural) !== -1 || compactFallback) {
            score = 380;
        } else {
            var allInTitle = true;
            for (var ti = 0; ti < qTokLen; ti++) {
                var tTok = qTokens[ti];
                var tDTok = qDepluralTokens[ti] || tTok;
                if (titleKey.indexOf(tTok) === -1 && titleDeplural.indexOf(tDTok) === -1) {
                    allInTitle = false;
                    break;
                }
            }
            score = allInTitle ? 320 : 180;
        }
        score += rec.sourceBonus;
        scored.push({ score: score, item: rec.item });
    }
    scored.sort(function(a, b) {
        if (b.score !== a.score)
            return b.score - a.score;
        return a.item.title.localeCompare(b.item.title);
    });
    var resultLen = Math.min(limit, scored.length);
    var out = new Array(resultLen);
    for (var ri = 0; ri < resultLen; ri++)
        out[ri] = scored[ri].item;
    return out;
}

function buildUnsyncedPlannerEvents(state, existingLocalEvents) {
    var localList = Array.isArray(existingLocalEvents) ? existingLocalEvents : [];
    var localById = {};
    var workoutDateCovered = {};
    for (var i = 0; i < localList.length; i++) {
        var ev = localList[i];
        if (!ev)
            continue;
        if (Number(ev.id) > 0)
            localById[Number(ev.id)] = true;
        if (isWorkoutPlannerEvent(ev)) {
            var dkEv = formatDateStr(ev.startDate || ev.dateTime);
            if (dkEv)
                workoutDateCovered[dkEv] = true;
        }
    }
    var days = (state && state.days && typeof state.days === "object") ? state.days : {};
    var out = [];
    var keys = Object.keys(days).sort();
    for (var j = 0; j < keys.length; j++) {
        var dk = keys[j];
        var day = days[dk];
        if (!day || !Array.isArray(day.exercises) || day.exercises.length === 0 || day.plannerDetached === true)
            continue;
        var evId = Number(day.plannerEventId) || 0;
        if ((evId > 0 && localById[evId]) || workoutDateCovered[dk])
            continue;
        var payload = buildPlannerEventPayload(state, dk);
        out.push({
            id: "workout-day:" + dk,
            uid: "workout-day:" + dk,
            sourceKind: "exerciseWorkout",
            workoutDate: dk,
            title: payload.title,
            description: payload.description,
            startDate: payload.startIso,
            endDate: payload.endIso,
            dateTime: payload.startIso,
            allDay: false,
            category: "workout",
            sourceColor: "#6D8B76"
        });
    }
    return out;
}

function buildPlannerEventPayload(state, dateStr) {
    var dk = formatDateStr(dateStr);
    var info = computeDaySummary(state, dk);
    var parts = dk.split("-");
    var startParts = normalizeHm(info.scheduledStart, "18:00").split(":");
    var endParts = normalizeHm(info.scheduledEnd, "19:00").split(":");
    var startDate = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), Number(startParts[0]), Number(startParts[1]), 0, 0);
    var endDate = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), Number(endParts[0]), Number(endParts[1]), 0, 0);
    if (endDate <= startDate)
        endDate = new Date(startDate.getTime() + 3600000);
    var lines = [];
    lines.push("### " + info.title + " · " + String(info.completedExercises) + "/" + String(info.totalExercises) + " done");
    var ssMeta = computeSupersetMeta(info.exercises);
    for (var i = 0; i < info.exercises.length; i++) {
        var ex = info.exercises[i];
        var box = ex.completed ? "[x] " : "[ ] ";
        var ss = ssMeta[String(ex.id)];
        var ssPrefix = ss ? ("[SS " + ss.code + "] ") : "";
        var dropTag = hasDropSet(ex) ? " [Drop]" : "";
        lines.push("- " + box + ssPrefix + "**" + ex.name + "** — " + formatExerciseTarget(ex) + dropTag);
    }
    if (info.sessionNote) {
        lines.push("");
        lines.push("> " + String(info.sessionNote).replace(/\r?\n/g, "\n> "));
    }
    lines.push("#workout · " + dk);
    var prefRem = Math.round(Number(state && state.preferences && state.preferences.workoutReminderMinutes !== undefined
        ? state.preferences.workoutReminderMinutes : 15));
    return {
        plannerEventId: info.plannerEventId,
        title: "[Workout] " + info.title,
        description: lines.join("\n"),
        startIso: startDate.toISOString(),
        endIso: endDate.toISOString(),
        category: "reminder",
        priority: "normal",
        reminderMinutes: Number.isFinite(prefRem) ? Math.max(0, Math.min(1440, prefRem)) : 15
    };
}

function exportWorkoutMarkdown(state, dateStr) {
    var dk = formatDateStr(dateStr);
    var info = computeDaySummary(state, dk);
    var unit = (state && state.preferences && state.preferences.weightUnit === "lb") ? "lb" : "kg";
    var out = [];
    out.push("# " + info.title + " (" + dk + ")");
    out.push("");
    out.push("- **Routine:** " + info.routineLabel);
    out.push("- **Completed:** " + String(info.completedExercises) + " / " + String(info.totalExercises) + " (" + String(info.completionPct) + "%)");
    out.push("- **Volume:** " + formatWeight(info.volumeKg, unit, 0));
    if (info.scheduledStart)
        out.push("- **Scheduled:** " + info.scheduledStart + " – " + info.scheduledEnd);
    out.push("- **Tags:** #workout #exercises-tracker");
    out.push("");
    out.push("## Exercises");
    if (info.exercises.length === 0) {
        out.push("_No exercises logged for this date._");
    } else {
        var mdSsMeta = computeSupersetMeta(info.exercises);
        for (var i = 0; i < info.exercises.length; i++) {
            var ex = info.exercises[i];
            var ss = mdSsMeta[String(ex.id)];
            var ssPrefix = ss ? ("[Superset " + ss.code + "] ") : "";
            out.push("- [" + (ex.completed ? "x" : " ") + "] **" + ssPrefix + ex.name + "** (" + ex.category + ") — " + formatExerciseTarget(ex));
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                var hasVaried = hasDropSet(ex);
                if (!hasVaried) {
                    for (var si = 0; si < ex.setLogs.length; si++) {
                        if (Number(ex.setLogs[si].weight) !== Number(ex.weight) || String(ex.setLogs[si].reps) !== String(ex.reps)) {
                            hasVaried = true;
                            break;
                        }
                    }
                }
                if (hasVaried) {
                    var setParts = [];
                    var exUnit = ex.weightUnit || unit;
                    for (var sj = 0; sj < ex.setLogs.length; sj++) {
                        var sl = ex.setLogs[sj];
                        var lbl = getSetDisplayLabel(ex, sj);
                        var typeTag = normalizeSetType(sl.setType) === "dropset" ? " drop" : "";
                        var wPart = Number(sl.weight) > 0 ? (String(sl.weight) + " " + exUnit) : "BW";
                        setParts.push(lbl + (sl.done ? "✓" : "") + typeTag + ": " + wPart + " × " + String(sl.reps));
                    }
                    out.push("  - Sets: " + setParts.join(" · "));
                }
            }
        }
    }
    if (info.sessionNote) {
        out.push("");
        out.push("## Session Notes");
        out.push(info.sessionNote);
    }
    if (info.bodyCheckins.length > 0) {
        out.push("");
        out.push("## Post-Workout Body Tracker");
        for (var c = 0; c < info.bodyCheckins.length; c++) {
            var bc = info.bodyCheckins[c];
            var metrics = [];
            if (bc.weightKg > 0)
                metrics.push(formatWeight(bc.weightKg, unit, 1));
            if (bc.bodyFatPct > 0)
                metrics.push(String(bc.bodyFatPct) + "% BF");
            if (bc.note)
                metrics.push(bc.note);
            out.push("- **" + bc.date + "**" + (metrics.length ? (": " + metrics.join(" · ")) : ""));
            if (bc.photoVaultRel)
                out.push("  ![[" + String(bc.photoVaultRel) + "]]");
        }
    }
    return out.join("\n") + "\n";
}

function updatePreferences(state, patch, todayStr) {
    var next = cloneState(state);
    var merged = Object.assign({}, next.preferences || {}, (patch && typeof patch === "object") ? patch : {});
    next.preferences = normalizePreferences(merged);
    return normalizeState(next, todayStr);
}

function updateWeeklyTemplate(state, weekdayKey, routineKey, todayStr) {
    var next = cloneState(state);
    var wd = String(Math.max(0, Math.min(6, Math.floor(Number(weekdayKey) || 0))));
    next.weeklyTemplates = Object.assign({}, DEFAULT_WEEKLY_TEMPLATES, next.weeklyTemplates || {});
    next.weeklyTemplates[wd] = normalizeWeeklySlot(routineKey, next.customTemplates);
    return normalizeState(next, todayStr);
}

function applyWeeklySplitPreset(state, presetKey, todayStr) {
    var presets = {
        upper_lower_core: { "1": "upper_1", "2": "lower_1", "3": "core_a", "4": "upper_2", "5": "lower_2", "6": "core_b", "0": "rest" },
        ppl: { "1": "push", "2": "pull", "3": "legs", "4": "rest", "5": "push", "6": "pull", "0": "core" },
        full_body: { "1": "full_body", "2": "cardio", "3": "full_body", "4": "rest", "5": "full_body", "6": "core", "0": "rest" },
        upper_lower: { "1": "push", "2": "legs", "3": "rest", "4": "pull", "5": "legs", "6": "core", "0": "rest" },
        cardio_core: { "1": "cardio", "2": "core", "3": "cardio", "4": "rest", "5": "cardio", "6": "full_body", "0": "rest" }
    };
    var chosen = presets[String(presetKey || "upper_lower_core")] || presets.upper_lower_core;
    var next = cloneState(state);
    next.weeklyTemplates = Object.assign({}, chosen);
    return normalizeState(next, todayStr);
}

function _ensureExerciseSetLogs(ex) {
    var count = Math.max(1, Math.min(30, Number(ex.sets) || 1));
    var logs = Array.isArray(ex.setLogs) ? ex.setLogs.map(function(l) {
        return Object.assign({}, l || {}, { setType: normalizeSetType(l && l.setType) });
    }) : [];
    if (logs.length !== count) {
        var rebuilt = [];
        var prevDone = ex.completed ? count : (Number(ex.completedSets) || 0);
        for (var k = 0; k < count; k++) {
            var old = logs[k];
            var hasOldW = old && old.weight !== undefined && old.weight !== null && String(old.weight).trim() !== ""
                && Number.isFinite(Number(old.weight)) && Number(old.weight) >= 0;
            rebuilt.push(Object.assign({}, old || {}, {
                reps: old && old.reps ? String(old.reps) : String(ex.reps || "10"),
                weight: hasOldW ? Math.round(Number(old.weight) * 100) / 100 : (Number(ex.weight) || 0),
                done: old ? (old.done === true) : (k < prevDone),
                setType: old ? normalizeSetType(old.setType) : "normal"
            }));
        }
        logs = rebuilt;
    }
    return { count: count, logs: logs };
}

function _applySetEntryPatch(entry, p) {
    if (!p || typeof p !== "object")
        return entry;
    var out = Object.assign({}, entry);
    if (p.weight !== undefined && p.weight !== null) {
        var rawW = String(p.weight).trim();
        if (rawW === "") {
            out.weight = 0;
        } else {
            var w = Number(rawW.replace(",", "."));
            if (Number.isFinite(w) && w >= 0)
                out.weight = Math.round(w * 100) / 100;
        }
    }
    if (p.reps !== undefined && p.reps !== null) {
        var r = String(p.reps).trim().slice(0, 24);
        if (r.length > 0)
            out.reps = r;
    }
    if (p.setType !== undefined && p.setType !== null)
        out.setType = normalizeSetType(p.setType);
    if (p.done !== undefined && p.done !== null)
        out.done = Boolean(p.done);
    return out;
}

function toggleExerciseSetLog(state, dateStr, exerciseId, setIndex, nowIso, pendingPatch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var ensured = _ensureExerciseSetLogs(ex);
        var count = ensured.count;
        var logs = ensured.logs;
        var idx = Math.max(0, Math.min(count - 1, Math.trunc(Number(setIndex) || 0)));
        if (pendingPatch && typeof pendingPatch === "object")
            logs[idx] = _applySetEntryPatch(logs[idx], pendingPatch);
        var toggleStamp = String(nowIso || new Date().toISOString());
        logs[idx].done = !logs[idx].done;
        logs[idx].completedAt = logs[idx].done ? toggleStamp : "";
        var doneCount = 0;
        for (var d = 0; d < logs.length; d++) {
            if (logs[d].done)
                doneCount++;
        }
        ex.setLogs = logs;
        ex.completedSets = doneCount;
        ex.completed = count > 0 && doneCount >= count;
        ex.completedAt = ex.completed ? String(ex.completedAt || toggleStamp) : "";
        break;
    }
    return next;
}

function updateExerciseSetLog(state, dateStr, exerciseId, setIndex, patch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    var p = patch || {};
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var ensured = _ensureExerciseSetLogs(ex);
        var idx = Math.max(0, Math.min(ensured.count - 1, Math.trunc(Number(setIndex) || 0)));
        ensured.logs[idx] = _applySetEntryPatch(ensured.logs[idx], p);
        ex.setLogs = ensured.logs;
        if (p.done !== undefined && p.done !== null) {
            var updStamp = String(p.completedAt || new Date().toISOString());
            ensured.logs[idx].completedAt = ensured.logs[idx].done
                ? String(p.completedAt || ensured.logs[idx].completedAt || updStamp)
                : "";
            var doneCnt = 0;
            for (var d = 0; d < ensured.logs.length; d++) {
                if (ensured.logs[d].done)
                    doneCnt++;
            }
            ex.completedSets = doneCnt;
            ex.completed = ensured.count > 0 && doneCnt >= ensured.count;
            ex.completedAt = ex.completed ? String(ex.completedAt || updStamp) : "";
        }
        break;
    }
    return next;
}

function toggleExerciseSetType(state, dateStr, exerciseId, setIndex, pendingPatch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var ensured = _ensureExerciseSetLogs(ex);
        var idx = Math.max(0, Math.min(ensured.count - 1, Math.trunc(Number(setIndex) || 0)));
        var entry = pendingPatch && typeof pendingPatch === "object"
            ? _applySetEntryPatch(ensured.logs[idx], pendingPatch)
            : Object.assign({}, ensured.logs[idx]);
        entry.setType = normalizeSetType(entry.setType) === "dropset" ? "normal" : "dropset";
        ensured.logs[idx] = entry;
        ex.setLogs = ensured.logs;
        break;
    }
    return next;
}

function addExerciseSet(state, dateStr, exerciseId, setType, afterIdx) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    var st = normalizeSetType(setType);
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var ensured = _ensureExerciseSetLogs(ex);
        if (ensured.count >= 30)
            break;
        var logs = ensured.logs.slice();
        var insertAt = logs.length;
        if (afterIdx !== undefined && afterIdx !== null && Number.isFinite(Number(afterIdx)))
            insertAt = Math.max(0, Math.min(logs.length, Math.trunc(Number(afterIdx)) + 1));
        var refSet = insertAt > 0 ? logs[insertAt - 1] : (logs[0] || null);
        var refWeight = refSet ? _resolveSetWeight(refSet, ex.weight) : (Number(ex.weight) || 0);
        var newWeight = st === "dropset" ? suggestDropWeight(refWeight) : refWeight;
        var newReps = (refSet && refSet.reps) ? String(refSet.reps) : String(ex.reps || "10");
        logs.splice(insertAt, 0, {
            reps: newReps,
            weight: newWeight,
            done: false,
            setType: st
        });
        ex.sets = logs.length;
        ex.setLogs = logs;
        var doneCount = 0;
        for (var d = 0; d < logs.length; d++) {
            if (logs[d].done)
                doneCount++;
        }
        ex.completedSets = doneCount;
        ex.completed = ex.sets > 0 && doneCount >= ex.sets;
        ex.completedAt = ex.completed ? String(ex.completedAt || new Date().toISOString()) : "";
        break;
    }
    return next;
}

function removeExerciseSet(state, dateStr, exerciseId, setIdx) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var ensured = _ensureExerciseSetLogs(ex);
        if (ensured.count <= 1)
            break;
        var logs = ensured.logs.slice();
        var rmIdx = (setIdx !== undefined && setIdx !== null && Number.isFinite(Number(setIdx)))
            ? Math.max(0, Math.min(logs.length - 1, Math.trunc(Number(setIdx))))
            : (logs.length - 1);
        logs.splice(rmIdx, 1);
        ex.sets = logs.length;
        ex.setLogs = logs;
        var doneCount = 0;
        for (var d = 0; d < logs.length; d++) {
            if (logs[d].done)
                doneCount++;
        }
        ex.completedSets = doneCount;
        ex.completed = ex.sets > 0 && doneCount >= ex.sets;
        ex.completedAt = ex.completed ? String(ex.completedAt || new Date().toISOString()) : "";
        break;
    }
    return next;
}

function applyLastPerformanceToExercise(state, dateStr, exerciseId) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        var ex = day.exercises[i];
        if (ex.id !== exerciseId)
            continue;
        var lastPerf = findLastExercisePerformance(next, ex.name, dk);
        if (!lastPerf)
            break;
        var prevLogs = Array.isArray(ex.setLogs) ? ex.setLogs : null;
        var prevSnapshot = Object.assign({}, ex);
        var nextSets = lastPerf.sets > 0 ? Math.max(1, Math.min(30, lastPerf.sets)) : ex.sets;
        ex.sets = nextSets;
        if (lastPerf.reps && String(lastPerf.reps).trim().length > 0)
            ex.reps = String(lastPerf.reps).trim().slice(0, 24);
        if (Number.isFinite(Number(lastPerf.weight)) && Number(lastPerf.weight) >= 0) {
            ex.weight = Math.round(Number(lastPerf.weight) * 100) / 100;
            ex.weightUnit = lastPerf.weightUnit === "lb" ? "lb" : "kg";
        }
        if (Array.isArray(lastPerf.setLogs) && lastPerf.setLogs.length > 0) {
            ex.setLogs = lastPerf.setLogs.slice(0, 30).map(function(sl, k) {
                return {
                    reps: String(sl.reps || ex.reps || "10"),
                    weight: _resolveSetWeight(sl, ex.weight),
                    done: _isSetDone(prevSnapshot, k),
                    setType: normalizeSetType(sl.setType)
                };
            });
            ex.sets = ex.setLogs.length;
        } else if (prevLogs) {
            var rebuilt = [];
            for (var k = 0; k < nextSets; k++) {
                var existing = prevLogs[k];
                rebuilt.push({
                    reps: ex.reps,
                    weight: ex.weight,
                    done: _isSetDone(prevSnapshot, k),
                    setType: existing ? normalizeSetType(existing.setType) : "normal"
                });
            }
            ex.setLogs = rebuilt;
        }
        var norm = normalizeExercise(ex, i + 1, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
        if (norm)
            day.exercises[i] = norm;
        break;
    }
    return next;
}

function linkSuperset(state, dateStr, ids) {
    var next = cloneState(state);
    if (!Array.isArray(ids) || ids.length < 2)
        return next;
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises) || day.exercises.length < 2)
        return next;
    var wantSet = {};
    var validCount = 0;
    for (var i = 0; i < ids.length; i++) {
        var cid = String(ids[i] || "").trim();
        if (cid && !wantSet[cid])
            wantSet[cid] = true;
    }
    for (var j = 0; j < day.exercises.length; j++) {
        if (wantSet[String(day.exercises[j].id)])
            validCount++;
    }
    if (validCount < 2)
        return next;
    var ssId = "ss-" + String(next.nextSeq++);
    for (var k = 0; k < day.exercises.length; k++) {
        if (wantSet[String(day.exercises[k].id)])
            day.exercises[k].supersetId = ssId;
    }
    day.exercises = _normalizeDaySupersets(day.exercises);
    return next;
}

function unlinkSuperset(state, dateStr, idOrIds) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days && next.days[dk];
    if (!day || !Array.isArray(day.exercises) || day.exercises.length === 0)
        return next;
    if (typeof idOrIds === "string") {
        var target = idOrIds.trim();
        if (!target)
            return next;
        for (var i = 0; i < day.exercises.length; i++) {
            var ex = day.exercises[i];
            if (ex.id === target || ex.supersetId === target)
                delete ex.supersetId;
        }
    } else if (Array.isArray(idOrIds) && idOrIds.length > 0) {
        var idSet = {};
        for (var j = 0; j < idOrIds.length; j++)
            idSet[String(idOrIds[j] || "").trim()] = true;
        for (var k = 0; k < day.exercises.length; k++) {
            var ex2 = day.exercises[k];
            if (idSet[String(ex2.id)] || (ex2.supersetId && idSet[String(ex2.supersetId)]))
                delete ex2.supersetId;
        }
    }
    day.exercises = _normalizeDaySupersets(day.exercises);
    return next;
}

function _roundOfSet(ex, idx) {
    var i = Math.max(0, Math.trunc(Number(idx) || 0));
    var logs = (ex && Array.isArray(ex.setLogs)) ? ex.setLogs : null;
    if (!logs || logs.length === 0)
        return i + 1;
    var normals = 0;
    var end = Math.min(i, logs.length - 1);
    for (var k = 0; k <= end; k++) {
        if (!logs[k] || normalizeSetType(logs[k].setType) === "normal")
            normals++;
    }
    return Math.max(1, normals);
}

function _isSetDone(ex, idx) {
    if (!ex)
        return true;
    if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0)
        return Boolean(ex.setLogs[idx] && ex.setLogs[idx].done === true);
    return ex.completed === true || idx < (Number(ex.completedSets) || 0);
}

function _firstUndoneSet(ex, maxRound) {
    if (!ex)
        return -1;
    var total = Math.max(1, Number(ex.sets) || 1);
    for (var k = 0; k < total; k++) {
        if (!_isSetDone(ex, k)) {
            if (maxRound === undefined || maxRound === null || _roundOfSet(ex, k) <= maxRound)
                return k;
        }
    }
    return -1;
}

function resolvePostSetAction(day, exId, completedSetIdx) {
    var none = {
        action: "none",
        startRest: false,
        restSec: 0,
        restLabel: "",
        nextExerciseId: "",
        nextSetIndex: -1,
        statusMessage: ""
    };
    var exercises = (day && Array.isArray(day.exercises)) ? day.exercises : [];
    var ex = null;
    for (var i = 0; i < exercises.length; i++) {
        if (exercises[i] && String(exercises[i].id) === String(exId)) {
            ex = exercises[i];
            break;
        }
    }
    if (!ex)
        return none;
    var totalSets = Math.max(1, Number(ex.sets) || 1);
    var s = Math.max(0, Math.min(totalSets - 1, Math.trunc(Number(completedSetIdx) || 0)));
    if (!_isSetDone(ex, s))
        return none;

    // 1. Immediate Drop Set: next set on same exercise is an undone dropset
    if (Array.isArray(ex.setLogs) && (s + 1) < ex.setLogs.length
            && normalizeSetType(ex.setLogs[s + 1].setType) === "dropset"
            && ex.setLogs[s + 1].done !== true) {
        return {
            action: "dropset",
            startRest: false,
            restSec: 0,
            restLabel: "",
            nextExerciseId: String(ex.id),
            nextSetIndex: s + 1,
            statusMessage: "Drop set next — strip weight, go immediately"
        };
    }

    var ssMetaMap = computeSupersetMeta(exercises);
    var ssMeta = ssMetaMap[String(ex.id)] || null;

    // 2. Superset Partner in Round R = roundOf(ex, s)
    if (ssMeta) {
        var groupMembers = [];
        for (var gm = 0; gm < exercises.length; gm++) {
            if (exercises[gm] && exercises[gm].supersetId === ssMeta.supersetId)
                groupMembers.push(exercises[gm]);
        }
        var n = groupMembers.length;
        var myPos = ssMeta.posInGroup;
        var curRound = _roundOfSet(ex, s);
        for (var offset = 1; offset < n; offset++) {
            var partner = groupMembers[(myPos + offset) % n];
            var pSet = _firstUndoneSet(partner, curRound);
            if (pSet >= 0) {
                var pLbl = getSetDisplayLabel(partner, pSet);
                return {
                    action: "superset_next",
                    startRest: false,
                    restSec: 0,
                    restLabel: "",
                    nextExerciseId: String(partner.id),
                    nextSetIndex: pSet,
                    statusMessage: "Superset " + ssMeta.groupLetter + " · Next: " + partner.name + " (" + pLbl + ")"
                };
            }
        }

        // 3. Round-End Rest across Superset Group: find earliest undone set in lowest remaining round
        var bestEx = null;
        var bestIdx = -1;
        var bestRound = Infinity;
        for (var m = 0; m < n; m++) {
            var candEx = groupMembers[m];
            var uIdx = _firstUndoneSet(candEx, null);
            if (uIdx >= 0) {
                var rVal = _roundOfSet(candEx, uIdx);
                if (rVal < bestRound) {
                    bestRound = rVal;
                    bestEx = candEx;
                    bestIdx = uIdx;
                }
            }
        }
        if (bestEx && bestIdx >= 0) {
            var lastMember = groupMembers[n - 1];
            var maxGroupRest = 0;
            for (var rIdx = 0; rIdx < n; rIdx++) {
                var gr = Number(groupMembers[rIdx].restSec);
                if (Number.isFinite(gr) && gr > maxGroupRest)
                    maxGroupRest = Math.round(gr);
            }
            var exRest = Number(ex.restSec);
            var lastRest = Number(lastMember.restSec);
            var effectiveRest = (Number.isFinite(exRest) && exRest > 0)
                ? Math.round(exRest)
                : ((Number.isFinite(lastRest) && lastRest > 0) ? Math.round(lastRest) : maxGroupRest);
            return {
                action: "rest",
                startRest: effectiveRest > 0,
                restSec: effectiveRest,
                restLabel: "Superset " + ssMeta.groupLetter + " · Next Round",
                nextExerciseId: String(bestEx.id),
                nextSetIndex: bestIdx,
                statusMessage: effectiveRest > 0
                    ? ("Superset " + ssMeta.groupLetter + " · Rest " + effectiveRest + "s before next round")
                    : ("Superset " + ssMeta.groupLetter + " · Next: " + bestEx.name + " (" + getSetDisplayLabel(bestEx, bestIdx) + ")")
            };
        }

        // 4. All Complete for Superset Group
        return {
            action: "complete",
            startRest: false,
            restSec: 0,
            restLabel: "",
            nextExerciseId: "",
            nextSetIndex: -1,
            statusMessage: "Superset " + ssMeta.groupLetter + " complete!"
        };
    }

    // 3b. Standalone Exercise Rest
    var soloNext = _firstUndoneSet(ex, null);
    if (soloNext >= 0) {
        var soloRestRaw = (ex.restSec !== undefined && ex.restSec !== null) ? Number(ex.restSec) : 0;
        var soloRest = (Number.isFinite(soloRestRaw) && soloRestRaw > 0) ? Math.round(soloRestRaw) : 0;
        return {
            action: "rest",
            startRest: soloRest > 0,
            restSec: soloRest,
            restLabel: String(ex.name || ""),
            nextExerciseId: String(ex.id),
            nextSetIndex: soloNext,
            statusMessage: ""
        };
    }

    // 4b. Standalone Exercise All Complete
    return {
        action: "complete",
        startRest: false,
        restSec: 0,
        restLabel: "",
        nextExerciseId: "",
        nextSetIndex: -1,
        statusMessage: ""
    };
}

function saveCustomTemplate(state, label, dateStr) {
    var cleanLabel = String(label || "").trim().slice(0, 40);
    if (!cleanLabel)
        return { state: cloneState(state), template: null };
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var srcDay = getOrPreviewDay(next, dk);
    var srcExercises = Array.isArray(srcDay.exercises) ? srcDay.exercises : [];
    if (srcExercises.length === 0)
        return { state: next, template: null };
    var tplId = _customTemplateSlugId(cleanLabel);
    var template = {
        id: tplId,
        label: cleanLabel,
        title: cleanLabel,
        icon: "bookmark",
        sessionNote: String(srcDay.sessionNote || "").slice(0, 1000),
        exercises: srcExercises.map(function(ex) {
            var hasRest = ex.restSec !== undefined && ex.restSec !== null && Number.isFinite(Number(ex.restSec)) && Number(ex.restSec) >= 0;
            var item = {
                name: ex.name,
                category: ex.category,
                sets: ex.sets,
                reps: ex.reps,
                weight: ex.weight,
                weightUnit: ex.weightUnit || "kg",
                durationSec: ex.durationSec || 0,
                restSec: hasRest ? Math.round(Number(ex.restSec)) : 90,
                equipment: ex.equipment || "",
                notes: String(ex.notes || ""),
                nexusRelPath: ex.nexusRelPath || ""
            };
            if (ex.supersetId)
                item.supersetId = String(ex.supersetId);
            if (Array.isArray(ex.primaryMuscles) && ex.primaryMuscles.length > 0)
                item.primaryMuscles = ex.primaryMuscles.slice();
            if (Array.isArray(ex.secondaryMuscles) && ex.secondaryMuscles.length > 0)
                item.secondaryMuscles = ex.secondaryMuscles.slice();
            if (ex.level)
                item.level = String(ex.level);
            if (ex.force)
                item.force = String(ex.force);
            if (ex.mechanic)
                item.mechanic = String(ex.mechanic);
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                item.setLogs = ex.setLogs.map(function(sl) {
                    return Object.assign({}, sl, {
                        done: false,
                        completedAt: "",
                        setType: normalizeSetType(sl && sl.setType)
                    });
                });
            }
            return item;
        })
    };
    var list = Array.isArray(next.customTemplates) ? next.customTemplates.slice() : [];
    var existingIdx = list.findIndex(function(t) { return t && t.id === tplId; });
    if (existingIdx >= 0)
        list[existingIdx] = template;
    else
        list.push(template);
    next.customTemplates = list.slice(0, 24);
    return { state: normalizeState(next), template: template };
}

function deleteCustomTemplate(state, templateId) {
    var next = cloneState(state);
    var list = Array.isArray(next.customTemplates) ? next.customTemplates : [];
    next.customTemplates = list.filter(function(t) { return t && t.id !== templateId; });
    return normalizeState(next);
}

function estimate1RmKg(weightKg, reps) {
    var w = Number(weightKg) || 0;
    if (w <= 0)
        return 0;
    var r = Math.max(1, Math.min(30, Math.round(Number(reps) || 1)));
    if (r <= 1)
        return w;
    return w * (1 + r / 30.0);
}

function computePersonalRecords(state) {
    var days = (state && state.days && typeof state.days === "object") ? state.days : {};
    var dates = Object.keys(days).sort();
    var byName = {};
    for (var i = 0; i < dates.length; i++) {
        var dk = dates[i];
        var day = days[dk];
        if (!day || !Array.isArray(day.exercises))
            continue;
        for (var j = 0; j < day.exercises.length; j++) {
            var ex = day.exercises[j];
            if (!ex || (!ex.completed && (Number(ex.completedSets) || 0) <= 0))
                continue;
            var factor = ex.weightUnit === "lb" ? 0.45359237 : 1.0;
            var maxW = 0;
            var best1Rm = 0;
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                for (var s = 0; s < ex.setLogs.length; s++) {
                    var sl = ex.setLogs[s];
                    if (!sl || sl.done !== true)
                        continue;
                    var sw = _resolveSetWeight(sl, ex.weight) * factor;
                    if (sw <= 0)
                        continue;
                    var sr = _parseRepCountForLoad(sl.reps || ex.reps || "");
                    if (sr <= 0)
                        continue;
                    if (sw > maxW) maxW = sw;
                    var est = estimate1RmKg(sw, sr);
                    if (est > best1Rm) best1Rm = est;
                }
            } else {
                var baseW = Number(ex.weight) > 0 ? Number(ex.weight) * factor : 0;
                var r = _parseRepCountForLoad(ex.reps || "");
                if (baseW > 0 && r > 0) {
                    maxW = baseW;
                    best1Rm = estimate1RmKg(maxW, r);
                }
            }
            if (maxW <= 0 || best1Rm <= 0)
                continue;
            var vol = exerciseVolumeKg(ex);
            var key = normalizeExerciseLookupKey(ex.name);
            if (!key)
                continue;
            var cur = byName[key];
            if (!cur || best1Rm > cur.bestEstimated1RmKg || (best1Rm === cur.bestEstimated1RmKg && maxW > cur.maxWeightKg)) {
                byName[key] = {
                    name: String(ex.name || "").trim(),
                    category: String(ex.category || "chest"),
                    maxWeightKg: Math.round(maxW * 10) / 10,
                    bestEstimated1RmKg: Math.round(best1Rm * 10) / 10,
                    bestVolumeKg: Math.max(cur ? cur.bestVolumeKg : 0, Math.round(vol * 10) / 10),
                    date: dk
                };
            } else if (vol > cur.bestVolumeKg) {
                cur.bestVolumeKg = Math.round(vol * 10) / 10;
            }
        }
    }
    var out = Object.keys(byName).map(function(k) { return byName[k]; });
    out.sort(function(a, b) {
        if (b.bestEstimated1RmKg !== a.bestEstimated1RmKg)
            return b.bestEstimated1RmKg - a.bestEstimated1RmKg;
        return b.maxWeightKg - a.maxWeightKg;
    });
    return out;
}

function computeWeightTrend(state, maxPoints) {
    var cap = Math.max(2, Math.min(60, Math.round(Number(maxPoints) || 14)));
    var list = (state && Array.isArray(state.bodyCheckins)) ? state.bodyCheckins : [];
    var pts = [];
    for (var i = 0; i < list.length; i++) {
        var bc = list[i];
        if (!bc || !(Number(bc.weightKg) > 0))
            continue;
        pts.push({
            date: String(bc.date || ""),
            weightKg: Math.round(Number(bc.weightKg) * 10) / 10,
            bodyFatPct: Number(bc.bodyFatPct) > 0 ? Math.round(Number(bc.bodyFatPct) * 10) / 10 : 0,
            createdAt: String(bc.createdAt || "")
        });
    }
    pts.sort(function(a, b) {
        if (a.date !== b.date)
            return a.date.localeCompare(b.date);
        return a.createdAt.localeCompare(b.createdAt);
    });
    return pts.slice(-cap);
}

function computeRecentVolumeTrend(state, todayStr, days) {
    var n = Math.max(1, Math.min(30, Math.round(Number(days) || 7)));
    var cleanToday = formatDateStr(todayStr || new Date());
    var weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
    var out = [];
    for (var offset = n - 1; offset >= 0; offset--) {
        var dk = addDaysStr(cleanToday, -offset);
        var info = computeDaySummary(state, dk);
        var wd = weekdays[weekdayForDateStr(dk)] || dk.slice(8, 10);
        out.push({
            date: dk,
            shortLabel: wd,
            volumeKg: info.volumeKg,
            completedExercises: info.completedExercises
        });
    }
    return out;
}

function _extractLastPerformance(ex, dateStr) {
    if (!ex)
        return null;
    var logs = (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) ? ex.setLogs : null;
    var hasLogged = ex.completed === true || (Number(ex.completedSets) || 0) > 0 || (Number(ex.weight) || 0) > 0;
    var bestWeight = Number(ex.weight) || 0;
    var bestReps = String(ex.reps || "");
    var hasDrop = false;
    var cleanLogs = null;
    if (logs) {
        cleanLogs = [];
        var doneWeight = -1;
        var anyWeight = -1;
        var doneReps = "";
        for (var s = 0; s < logs.length; s++) {
            var sl = logs[s];
            if (!sl || typeof sl !== "object")
                continue;
            var st = normalizeSetType(sl.setType);
            if (st === "dropset")
                hasDrop = true;
            var sw = _resolveSetWeight(sl, ex.weight);
            var sr = String(sl.reps || ex.reps || "");
            cleanLogs.push({
                reps: sr,
                weight: sw,
                setType: st,
                done: sl.done === true
            });
            if (sl.done === true) {
                hasLogged = true;
                if (sw > doneWeight) {
                    doneWeight = sw;
                    doneReps = sr;
                }
            }
            if (sw > anyWeight)
                anyWeight = sw;
        }
        if (doneWeight >= 0) {
            bestWeight = doneWeight;
            if (doneReps)
                bestReps = doneReps;
        } else if (bestWeight <= 0 && anyWeight > 0) {
            bestWeight = anyWeight;
            hasLogged = true;
        }
    }
    if (!hasLogged)
        return null;
    var out = {
        date: dateStr,
        weight: bestWeight,
        weightUnit: String(ex.weightUnit || "kg"),
        sets: Number(ex.sets) || (cleanLogs ? cleanLogs.length : 0),
        completedSets: Number(ex.completedSets) || 0,
        reps: bestReps,
        durationSec: Number(ex.durationSec) || 0,
        hasDropSet: hasDrop
    };
    if (cleanLogs && cleanLogs.length > 0)
        out.setLogs = cleanLogs;
    return out;
}

function buildDayLastPerformanceMap(state, dateStr) {
    var result = {};
    if (!state || !state.days || typeof state.days !== "object")
        return result;
    var cutoff = dateStr ? formatDateStr(dateStr) : "9999-99-99";
    var dayKeys = Object.keys(state.days).sort().reverse();
    for (var i = 0; i < dayKeys.length; i++) {
        var dk = dayKeys[i];
        if (dk >= cutoff)
            continue;
        var day = state.days[dk];
        var list = (day && Array.isArray(day.exercises)) ? day.exercises : [];
        for (var j = 0; j < list.length; j++) {
            var ex = list[j];
            if (!ex || !ex.name)
                continue;
            var key = normalizeExerciseLookupKey(ex.name);
            if (!key || result[key])
                continue;
            var perf = _extractLastPerformance(ex, dk);
            if (perf)
                result[key] = perf;
        }
    }
    return result;
}

function findLastExercisePerformance(state, exerciseName, beforeDateStr) {
    var key = normalizeExerciseLookupKey(exerciseName);
    if (!key || !state || !state.days || typeof state.days !== "object")
        return null;
    var cutoff = beforeDateStr ? formatDateStr(beforeDateStr) : "9999-99-99";
    var dayKeys = Object.keys(state.days).sort().reverse();
    for (var i = 0; i < dayKeys.length; i++) {
        var dk = dayKeys[i];
        if (dk >= cutoff)
            continue;
        var day = state.days[dk];
        var list = (day && Array.isArray(day.exercises)) ? day.exercises : [];
        for (var j = 0; j < list.length; j++) {
            var ex = list[j];
            if (normalizeExerciseLookupKey(ex.name) !== key)
                continue;
            var perf = _extractLastPerformance(ex, dk);
            if (perf)
                return perf;
        }
    }
    return null;
}

function computeCircumferenceTrend(state, maxPoints) {
    var cap = Math.max(2, Math.min(60, Math.round(Number(maxPoints) || 14)));
    var list = (state && Array.isArray(state.bodyCheckins)) ? state.bodyCheckins : [];
    var pts = [];
    for (var i = 0; i < list.length; i++) {
        var bc = list[i];
        if (!bc)
            continue;
        var hasData = Number(bc.waistCm) > 0 || Number(bc.neckCm) > 0 || Number(bc.hipCm) > 0
            || Number(bc.chestCm) > 0 || Number(bc.shouldersCm) > 0 || Number(bc.armCm) > 0
            || Number(bc.thighCm) > 0 || Number(bc.calfCm) > 0;
        if (!hasData)
            continue;
        pts.push({
            date: String(bc.date || ""),
            createdAt: String(bc.createdAt || ""),
            waistCm: Number(bc.waistCm) || 0,
            neckCm: Number(bc.neckCm) || 0,
            hipCm: Number(bc.hipCm) || 0,
            chestCm: Number(bc.chestCm) || 0,
            shouldersCm: Number(bc.shouldersCm) || 0,
            armCm: Number(bc.armCm) || 0,
            thighCm: Number(bc.thighCm) || 0,
            calfCm: Number(bc.calfCm) || 0
        });
    }
    pts.sort(function(a, b) {
        if (a.date !== b.date)
            return a.date.localeCompare(b.date);
        return a.createdAt.localeCompare(b.createdAt);
    });
    return pts.slice(-cap);
}


