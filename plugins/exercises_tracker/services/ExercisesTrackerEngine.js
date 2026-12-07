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
        label: "Recovery",
        title: "Active Recovery & Mobility",
        exercises: [
            { name: "Thoracic Spine Mobility", category: "mobility", sets: 2, reps: "10", weight: 0, weightUnit: "kg", durationSec: 0, restSec: 30 },
            { name: "Hip Flexor & Hamstring Stretch", category: "mobility", sets: 2, reps: "1", weight: 0, weightUnit: "kg", durationSec: 120, restSec: 30 }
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
    "1": "push",
    "2": "pull",
    "3": "legs",
    "4": "rest",
    "5": "push",
    "6": "pull",
    "0": "core"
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
    out.demoMode = src.demoMode === "vault" ? "vault" : "clean";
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
    out.sets = Number.isFinite(sets) && sets > 0 ? Math.min(30, sets) : 3;
    out.reps = String(raw.reps !== undefined && raw.reps !== null && String(raw.reps).trim() !== "" ? raw.reps : "10").trim().slice(0, 24);
    var weight = Number(raw.weight);
    out.weight = Number.isFinite(weight) && weight >= 0 ? Math.round(weight * 100) / 100 : 0;
    out.weightUnit = (raw.weightUnit === "lb" || raw.weightUnit === "kg") ? raw.weightUnit : (defaultUnit || "kg");
    var durSec = Math.round(Number(raw.durationSec !== undefined ? raw.durationSec : (Number(raw.durationMin) > 0 ? Number(raw.durationMin) * 60 : 0)));
    out.durationSec = Number.isFinite(durSec) && durSec >= 0 ? Math.min(28800, durSec) : 0;
    var restSec = Math.round(Number(raw.restSec));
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
    if (Array.isArray(raw.setLogs) && raw.setLogs.length > 0) {
        var normLogs = [];
        for (var sl = 0; sl < raw.setLogs.length && sl < 30; sl++) {
            var entry = raw.setLogs[sl];
            if (!entry || typeof entry !== "object")
                continue;
            var sw = Number(entry.weight);
            normLogs.push({
                reps: String(entry.reps !== undefined && String(entry.reps).trim() !== "" ? entry.reps : out.reps).trim().slice(0, 24),
                weight: Number.isFinite(sw) && sw >= 0 ? Math.round(sw * 100) / 100 : out.weight,
                done: entry.done === true
            });
        }
        if (normLogs.length > 0)
            out.setLogs = normLogs;
    }
    out.notes = String(raw.notes || "").slice(0, 400);
    if (raw.nexusRelPath)
        out.nexusRelPath = String(raw.nexusRelPath).trim().slice(0, 300);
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
    out.exercises = exList;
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
    out.routine = normalizeRoutine(raw.routine || "custom");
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
                delete ne.setLogs;
                normTplEx.push(ne);
            }
        }
        customTemplates.push({
            id: tplId,
            label: tplLabel,
            title: String(tpl.title || tplLabel).trim().slice(0, 80) || tplLabel,
            icon: String(tpl.icon || "bookmark").trim().slice(0, 40) || "bookmark",
            exercises: normTplEx
        });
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
            if (tpl && Array.isArray(tpl.exercises) && tpl.exercises.length > 0) {
                base.exercises = tpl.exercises.map(function(item) {
                    var id = "ex-" + String(state.nextSeq++);
                    return normalizeExercise(Object.assign({}, item, { id: id, completed: false, completedSets: 0 }), state.nextSeq, state.preferences.weightUnit, state.preferences.defaultRestSeconds);
                });
            }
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
    var existing = replaceExisting ? [] : day.exercises.slice();
    var existingNames = {};
    for (var i = 0; i < existing.length; i++)
        existingNames[existing[i].name.toLowerCase()] = true;
    for (var j = 0; j < tpl.exercises.length; j++) {
        var item = tpl.exercises[j];
        if (!replaceExisting && existingNames[item.name.toLowerCase()])
            continue;
        var id = "ex-" + String(next.nextSeq++);
        existing.push(normalizeExercise(Object.assign({}, item, {
            id: id,
            completed: false,
            completedSets: 0
        }), next.nextSeq, next.preferences.weightUnit, next.preferences.defaultRestSeconds));
    }
    day.exercises = existing;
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
    return { state: next, addedCount: added };
}

function updateExercise(state, dateStr, exerciseId, patch) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    for (var i = 0; i < day.exercises.length; i++) {
        if (day.exercises[i].id === exerciseId) {
            var merged = Object.assign({}, day.exercises[i], patch || {}, { id: exerciseId });
            var norm = normalizeExercise(merged, i + 1, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
            if (norm)
                day.exercises[i] = norm;
            break;
        }
    }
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
                    if (ex.setLogs[s] && typeof ex.setLogs[s] === "object")
                        ex.setLogs[s].done = ex.completed;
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
                for (var s = 0; s < ex.setLogs.length; s++) {
                    if (ex.setLogs[s] && typeof ex.setLogs[s] === "object")
                        ex.setLogs[s].done = s < targetSets;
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
    day.exercises = day.exercises.filter(function(ex) { return ex.id !== exerciseId; });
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
    day.exercises = day.exercises.filter(function(ex) { return !idSet[String(ex.id)]; });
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
                if (ex.setLogs[s] && typeof ex.setLogs[s] === "object")
                    ex.setLogs[s].done = flag;
            }
        }
        updated++;
    }
    return { state: next, updatedCount: updated };
}

function moveExercise(state, dateStr, exerciseId, delta) {
    var next = cloneState(state);
    var dk = formatDateStr(dateStr);
    var day = next.days[dk];
    if (!day || !Array.isArray(day.exercises))
        return next;
    var idx = day.exercises.findIndex(function(ex) { return ex.id === exerciseId; });
    if (idx < 0)
        return next;
    var target = Math.max(0, Math.min(day.exercises.length - 1, idx + Math.trunc(Number(delta) || 0)));
    if (target === idx)
        return next;
    var item = day.exercises.splice(idx, 1)[0];
    day.exercises.splice(target, 0, item);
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
    var idSet = {};
    for (var i = 0; i < exerciseIds.length; i++)
        idSet[String(exerciseIds[i])] = true;
    var rawSlot = Math.max(0, Math.min(day.exercises.length, Math.trunc(Number(insertIndex) || 0)));
    var moving = [];
    var remaining = [];
    var removedBeforeSlot = 0;
    for (var j = 0; j < day.exercises.length; j++) {
        var ex = day.exercises[j];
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
    var reordered = remaining.slice(0, targetPos).concat(moving, remaining.slice(targetPos));
    var changed = false;
    for (var k = 0; k < day.exercises.length; k++) {
        if (day.exercises[k].id !== reordered[k].id) {
            changed = true;
            break;
        }
    }
    if (!changed)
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
        if (patch.title !== undefined)
            day.title = String(patch.title || "").trim().slice(0, 120) || defaultTitleForRoutine(day.routine);
        if (patch.routine !== undefined)
            day.routine = normalizeRoutine(patch.routine);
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
            var sw = Number(sl.weight) > 0 ? Number(sl.weight) : (Number(ex.weight) || 0);
            if (sw <= 0)
                continue;
            var sMatch = String(sl.reps || ex.reps || "").match(/\d+/);
            var sReps = sMatch ? Number(sMatch[0]) : 1;
            sumKg += sReps * sw * unitFactor;
        }
        return Math.round(sumKg * 10) / 10;
    }
    var doneSets = ex.completed ? ex.sets : (Number(ex.completedSets) || 0);
    if (doneSets <= 0 || Number(ex.weight) <= 0)
        return 0;
    var repsMatch = String(ex.reps || "").match(/\d+/);
    var repsNum = repsMatch ? Number(repsMatch[0]) : 1;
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
        estSec += ex.sets * (perSet + (ex.restSec || 60));
    }
    var dayCheckins = (state && Array.isArray(state.bodyCheckins))
        ? state.bodyCheckins.filter(function(bc) { return bc.date === dk; })
        : [];
    return {
        date: dk,
        routine: day.routine,
        routineLabel: (ROUTINE_TEMPLATES[day.routine] && ROUTINE_TEMPLATES[day.routine].label) || "Custom",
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
        .trim();
    if (!clean.length)
        return null;
    // Match e.g. "Barbell Bench Press — 4 × 8 · 60 kg" or "Squat: 4x10 @ 80kg"
    var setsRepsWeight = clean.match(/^(.+?)\s*(?:[—–:\-|]\s*)?(\d+)\s*[x×]\s*([0-9-]+)(?:\s*(?:·|@|-)?\s*(\d+(?:\.\d+)?)\s*(kg|lb)s?)?$/i);
    if (setsRepsWeight) {
        return {
            name: setsRepsWeight[1].trim(),
            category: inferCategoryFromName(setsRepsWeight[1]),
            sets: Number(setsRepsWeight[2]) || 3,
            reps: setsRepsWeight[3],
            weight: setsRepsWeight[4] ? Number(setsRepsWeight[4]) : 0,
            weightUnit: setsRepsWeight[5] ? setsRepsWeight[5].toLowerCase() : "kg",
            durationSec: 0,
            completed: done,
            hasCheckbox: hasCheckbox
        };
    }
    var durationMatch = clean.match(/^(.+?)\s*(?:[—–:\-|]\s*)?(\d+)\s*(min|mins|minutes|s|sec|seconds)$/i);
    if (durationMatch) {
        var mult = /^s/i.test(durationMatch[3]) ? 1 : 60;
        return {
            name: durationMatch[1].trim(),
            category: inferCategoryFromName(durationMatch[1]),
            sets: 1,
            reps: "1",
            weight: 0,
            weightUnit: "kg",
            durationSec: Number(durationMatch[2]) * mult,
            completed: done,
            hasCheckbox: hasCheckbox
        };
    }
    return {
        name: clean,
        category: inferCategoryFromName(clean),
        sets: 3,
        reps: "10",
        weight: 0,
        weightUnit: "kg",
        durationSec: 0,
        completed: done,
        hasCheckbox: hasCheckbox
    };
}

function inferCategoryFromName(name) {
    var lower = String(name || "").toLowerCase();
    if (/bench|chest|push-?up|pec|fly|dip/.test(lower))
        return "chest";
    if (/row|pull-?up|pulldown|lat|chin-?up|deadlift/.test(lower) && !/romanian/.test(lower))
        return "back";
    if (/overhead|shoulder|lateral|delt|face pull|press/.test(lower) && !/bench|leg/.test(lower))
        return "shoulders";
    if (/squat|lunge|leg|calf|romanian|hamstring|glute|hip thrust/.test(lower))
        return "legs";
    if (/curl|tricep|bicep|extension|pushdown|skull/.test(lower))
        return "arms";
    if (/plank|ab|core|crunch|leg raise|woodchop|rollout/.test(lower))
        return "core";
    if (/run|cycle|bike|row|jump rope|cardio|hiit|swim|walk/.test(lower))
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
        if (!line || /^#/.test(line) || /^routine:/i.test(line))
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
    for (var j = 0; j < incoming.length; j++) {
        var item = incoming[j];
        if (!item || !item.name)
            continue;
        var key = normalizeExerciseLookupKey(item.name);
        if (byKey[key]) {
            if (item.hasCheckbox && typeof item.completed === "boolean" && byKey[key].completed !== item.completed) {
                byKey[key].completed = item.completed;
                byKey[key].completedSets = item.completed ? byKey[key].sets : 0;
            }
            continue;
        }
        var id = "ex-" + String(next.nextSeq++);
        var norm = normalizeExercise(Object.assign({}, item, { id: id }), next.nextSeq, next.preferences.weightUnit, next.preferences.defaultRestSeconds);
        if (norm) {
            byKey[key] = norm;
            day.exercises.push(norm);
        }
    }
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

function _exerciseLookupVariants(name) {
    var base = normalizeExerciseLookupKey(name);
    if (!base)
        return [];
    var out = [base];
    var deplural = base.replace(/\b([a-z0-9]{3,})s\b/g, "$1");
    if (deplural !== base)
        out.push(deplural);
    var compact = deplural.replace(/\s+/g, "");
    if (compact && out.indexOf(compact) === -1)
        out.push(compact);
    return out;
}

var EXERCISE_SYNONYM_ALIASES = {
    "barbell bench press": ["barbell bench press medium grip", "barbell bench press"],
    "bench press": ["barbell bench press medium grip", "barbell bench press"],
    "overhead barbell press": ["standing military press", "barbell shoulder press", "overhead barbell press"],
    "overhead press": ["standing military press", "barbell shoulder press", "dumbbell shoulder press"],
    "incline dumbbell press": ["incline dumbbell press"],
    "cable triceps pushdown": ["triceps pushdown", "triceps pushdown rope attachment", "cable triceps pushdown"],
    "triceps pushdown": ["triceps pushdown", "triceps pushdown rope attachment"],
    "pull ups lat pulldown": ["pullups", "wide grip lat pulldown", "close grip front lat pulldown"],
    "pull ups": ["pullups", "wide grip rear pull up", "weighted pull ups"],
    "pull up": ["pullups"],
    "lat pulldown": ["wide grip lat pulldown", "close grip front lat pulldown"],
    "barbell bent over row": ["bent over barbell row"],
    "bent over row": ["bent over barbell row", "bent over two dumbbell row"],
    "face pulls": ["face pull"],
    "incline dumbbell curl": ["incline dumbbell curl", "alternate incline dumbbell curl"],
    "barbell back squat": ["barbell squat", "barbell full squat", "barbell back squat"],
    "back squat": ["barbell squat", "barbell full squat"],
    "romanian deadlift": ["romanian deadlift"],
    "walking dumbbell lunges": ["dumbbell lunges", "bodyweight walking lunge", "barbell walking lunge"],
    "standing calf raise": ["standing calf raises", "calf raise on a dumbbell", "rocking standing calf raise"],
    "hanging leg raise": ["hanging leg raise"],
    "plank hold": ["plank"],
    "forearm plank": ["plank"],
    "cable woodchopper": ["cable woodchopper", "standing cable wood chop"],
    "ab wheel rollout": ["ab roller", "barbell ab rollout"],
    "zone 2 run cycling": ["zone 2 cycling", "bicycling", "running treadmill", "jogging treadmill"],
    "rowing intervals": ["rowing stationary"],
    "jump rope finisher": ["rope jumping"],
    "jump rope": ["rope jumping"],
    "goblet squat": ["goblet squat"],
    "push ups": ["pushups", "push ups close and wide hand positions"],
    "pushup": ["pushups"],
    "single arm dumbbell row": ["one arm dumbbell row"],
    "thoracic spine mobility": ["thoracic spine mobility"],
    "hip flexor hamstring stretch": ["kneeling hip flexor", "hamstring stretch", "standing hip flexors"],
    "deadlift": ["barbell deadlift"],
    "bicep curl": ["dumbbell bicep curl", "barbell curl"],
    "skull crusher": ["ez bar skullcrusher", "lying triceps press"],
    "kettlebell swing": ["one arm kettlebell swings"],
    "dips": ["dips chest version", "dips triceps version", "parallel bar dip"]
};

function matchNexusExercise(exercise, nexusLibrary) {
    if (!exercise || !Array.isArray(nexusLibrary) || nexusLibrary.length === 0)
        return null;
    var targetRel = String(exercise.nexusRelPath || exercise.relPath || "").trim();
    if (targetRel) {
        for (var i = 0; i < nexusLibrary.length; i++) {
            if (String(nexusLibrary[i]?.relPath || "").trim() === targetRel)
                return nexusLibrary[i];
        }
    }
    var exName = String(exercise.name || exercise.title || "").trim();
    if (!exName)
        return null;
    var segments = [exName];
    if (exName.indexOf("/") !== -1) {
        var splitSegs = exName.split("/");
        for (var s = 0; s < splitSegs.length; s++) {
            var trimmed = splitSegs[s].trim();
            if (trimmed)
                segments.push(trimmed);
        }
    }
    // Pass 1: Direct / depluralized / compact matches on the raw name and slash-separated segments ONLY
    var directVariants = {};
    for (var sg = 0; sg < segments.length; sg++) {
        var vars = _exerciseLookupVariants(segments[sg]);
        for (var v = 0; v < vars.length; v++)
            directVariants[vars[v]] = true;
    }
    for (var j = 0; j < nexusLibrary.length; j++) {
        var item = nexusLibrary[j];
        var itemVars = _exerciseLookupVariants(item?.title || item?.name || "");
        for (var k = 0; k < itemVars.length; k++) {
            if (directVariants[itemVars[k]])
                return item;
        }
    }
    // Pass 2: Ordered synonym preference per segment (preserves explicit canonical choice)
    for (var sIdx = 0; sIdx < segments.length; sIdx++) {
        var segKey = normalizeExerciseLookupKey(segments[sIdx]);
        var orderedAliases = EXERCISE_SYNONYM_ALIASES[segKey] || [];
        for (var oa = 0; oa < orderedAliases.length; oa++) {
            var aliasVars = _exerciseLookupVariants(orderedAliases[oa]);
            for (var nj = 0; nj < nexusLibrary.length; nj++) {
                var libVars = _exerciseLookupVariants(nexusLibrary[nj]?.title || nexusLibrary[nj]?.name || "");
                for (var av = 0; av < aliasVars.length; av++) {
                    if (libVars.indexOf(aliasVars[av]) !== -1)
                        return nexusLibrary[nj];
                }
            }
            var aliasNorm = normalizeExerciseLookupKey(orderedAliases[oa]);
            if (aliasNorm.length > 0) {
                for (var nj2 = 0; nj2 < nexusLibrary.length; nj2++) {
                    var libNorm = normalizeExerciseLookupKey(nexusLibrary[nj2]?.title || nexusLibrary[nj2]?.name || "");
                    if (libNorm.indexOf(aliasNorm) === 0)
                        return nexusLibrary[nj2];
                }
            }
        }
    }
    var tokens = normalizeExerciseLookupKey(exName).split(" ").filter(function(w) { return w.length >= 3; });
    if (tokens.length >= 2) {
        var matches = [];
        for (var m = 0; m < nexusLibrary.length; m++) {
            var candKey = normalizeExerciseLookupKey(nexusLibrary[m]?.title || nexusLibrary[m]?.name || "");
            if (!candKey)
                continue;
            var allPresent = true;
            for (var t = 0; t < tokens.length; t++) {
                if (candKey.indexOf(tokens[t]) === -1) {
                    allPresent = false;
                    break;
                }
            }
            if (allPresent)
                matches.push(nexusLibrary[m]);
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

function searchExercisesCatalog(query, nexusLibrary, state, maxResults) {
    var limit = Math.max(1, Math.min(50, Math.round(Number(maxResults) || 20)));
    var historyByRel = {};
    var historyByKey = {};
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
            var hRel = String(ex.nexusRelPath || "").trim();
            var entry = {
                name: String(ex.name),
                category: normalizeCategory(ex.category),
                sets: Number(ex.sets) || 3,
                reps: String(ex.reps || "10"),
                weight: Number(ex.weight) || 0,
                weightUnit: ex.weightUnit || "kg",
                restSec: Number(ex.restSec) || 90,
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

    var catalog = [];
    var seenKeys = {};
    var lib = Array.isArray(nexusLibrary) ? nexusLibrary : [];
    for (var i = 0; i < lib.length; i++) {
        var nx = lib[i];
        if (!nx)
            continue;
        var title = String(nx.title || nx.name || "").trim();
        var relPath = String(nx.relPath || "").trim();
        if (!title)
            continue;
        var nKey = normalizeExerciseLookupKey(title);
        var hist = (relPath && historyByRel[relPath]) || historyByKey[nKey] || null;
        var pMuscles = normalizeStringList(nx.primaryMuscles !== undefined ? nx.primaryMuscles : nx.muscleGroup);
        var sMuscles = normalizeStringList(nx.secondaryMuscles);
        var cat = normalizeCategory((pMuscles[0]) || nx.category || inferCategoryFromName(title));
        seenKeys[nKey] = true;
        catalog.push({
            id: "nexus:" + (relPath || nKey),
            source: "nexus",
            sourceLabel: "Nexus",
            title: title,
            relPath: relPath,
            category: cat,
            primaryMuscles: pMuscles.length > 0 ? pMuscles : fallbackMusclesForCategory(cat),
            secondaryMuscles: sMuscles,
            equipment: String(nx.equipment || ""),
            level: String(nx.level || ""),
            force: String(nx.force || ""),
            mechanic: String(nx.mechanic || ""),
            previewUrl: String(nx.posterUrl || nx.previewUrl || ""),
            animationUrl: String(nx.featuredImageUrl || nx.animationUrl || ""),
            usedRecently: hist !== null,
            sets: hist ? hist.sets : 0,
            reps: hist ? hist.reps : "",
            weight: hist ? hist.weight : 0,
            restSec: hist ? hist.restSec : 0,
            durationSec: hist ? hist.durationSec : 0
        });
    }

    for (var h = 0; h < historyList.length; h++) {
        var hi = historyList[h];
        var hk = normalizeExerciseLookupKey(hi.name);
        if (seenKeys[hk])
            continue;
        seenKeys[hk] = true;
        var hCat = normalizeCategory(hi.category);
        catalog.push({
            id: "history:" + hk,
            source: "history",
            sourceLabel: "Recent",
            title: hi.name,
            relPath: hi.nexusRelPath,
            category: hCat,
            primaryMuscles: hi.primaryMuscles.length > 0 ? hi.primaryMuscles : fallbackMusclesForCategory(hCat),
            secondaryMuscles: hi.secondaryMuscles,
            equipment: hi.equipment,
            level: "",
            force: "",
            mechanic: "",
            previewUrl: hi.previewUrl,
            animationUrl: hi.animationUrl,
            usedRecently: true,
            sets: hi.sets,
            reps: hi.reps,
            weight: hi.weight,
            restSec: hi.restSec,
            durationSec: hi.durationSec
        });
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
            catalog.push({
                id: "template:" + tKey,
                source: "template",
                sourceLabel: "Preset",
                title: tex.name,
                relPath: "",
                category: tCat,
                primaryMuscles: fallbackMusclesForCategory(tCat),
                secondaryMuscles: [],
                equipment: "",
                level: "",
                force: "",
                mechanic: "",
                previewUrl: "",
                animationUrl: "",
                usedRecently: false,
                sets: tex.sets || 3,
                reps: String(tex.reps || "10"),
                weight: tex.weight || 0,
                restSec: tex.restSec || 90,
                durationSec: tex.durationSec || 0
            });
        }
    }

    for (var mp = 0; mp < MODERN_EXERCISES_PRESETS.length; mp++) {
        var mex = MODERN_EXERCISES_PRESETS[mp];
        var mKey = normalizeExerciseLookupKey(mex.name);
        if (!mKey || seenKeys[mKey])
            continue;
        seenKeys[mKey] = true;
        var mCat = normalizeCategory(mex.category);
        catalog.push({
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
            restSec: mex.restSec || 75,
            durationSec: mex.durationSec || 0
        });
    }

    var qNorm = normalizeExerciseLookupKey(query);
    var qTokens = qNorm ? qNorm.split(" ") : [];
    var scored = [];
    for (var c = 0; c < catalog.length; c++) {
        var entryItem = catalog[c];
        var titleKey = normalizeExerciseLookupKey(entryItem.title);
        var metaBlob = normalizeExerciseLookupKey(
            entryItem.title + " " + entryItem.primaryMuscles.join(" ") + " "
            + entryItem.secondaryMuscles.join(" ") + " " + entryItem.equipment + " " + entryItem.category
        );
        var score = 0;
        if (qTokens.length === 0) {
            score = (entryItem.usedRecently ? 120 : 0)
                + (entryItem.source === "nexus" ? 50 : (entryItem.source === "history" ? 25 : 10));
        } else {
            var matchesAll = true;
            for (var qt = 0; qt < qTokens.length; qt++) {
                if (metaBlob.indexOf(qTokens[qt]) === -1) {
                    matchesAll = false;
                    break;
                }
            }
            if (!matchesAll)
                continue;
            if (titleKey === qNorm)
                score = 1000;
            else if (titleKey.indexOf(qNorm) === 0)
                score = 700;
            else if ((" " + titleKey).indexOf(" " + qNorm) !== -1)
                score = 520;
            else if (titleKey.indexOf(qNorm) !== -1)
                score = 380;
            else if (qTokens.every(function(tok) { return titleKey.indexOf(tok) !== -1; }))
                score = 320;
            else
                score = 180;
            score += (entryItem.source === "nexus" ? 30 : (entryItem.usedRecently ? 20 : 5));
        }
        scored.push({ score: score, item: entryItem });
    }
    scored.sort(function(a, b) {
        if (b.score !== a.score)
            return b.score - a.score;
        return a.item.title.localeCompare(b.item.title);
    });
    return scored.slice(0, limit).map(function(x) { return x.item; });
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
    for (var i = 0; i < info.exercises.length; i++) {
        var ex = info.exercises[i];
        var box = ex.completed ? "[x] " : "[ ] ";
        lines.push("- " + box + ex.name + " — " + formatExerciseTarget(ex));
    }
    if (info.sessionNote)
        lines.push("\n" + info.sessionNote);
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
        for (var i = 0; i < info.exercises.length; i++) {
            var ex = info.exercises[i];
            out.push("- [" + (ex.completed ? "x" : " ") + "] **" + ex.name + "** (" + ex.category + ") — " + formatExerciseTarget(ex));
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
        ppl: { "1": "push", "2": "pull", "3": "legs", "4": "rest", "5": "push", "6": "pull", "0": "core" },
        full_body: { "1": "full_body", "2": "cardio", "3": "full_body", "4": "rest", "5": "full_body", "6": "core", "0": "rest" },
        upper_lower: { "1": "push", "2": "legs", "3": "rest", "4": "pull", "5": "legs", "6": "core", "0": "rest" },
        cardio_core: { "1": "cardio", "2": "core", "3": "cardio", "4": "rest", "5": "cardio", "6": "full_body", "0": "rest" }
    };
    var chosen = presets[String(presetKey || "ppl")] || presets.ppl;
    var next = cloneState(state);
    next.weeklyTemplates = Object.assign({}, chosen);
    return normalizeState(next, todayStr);
}

function _ensureExerciseSetLogs(ex) {
    var count = Math.max(1, Math.min(30, Number(ex.sets) || 1));
    var logs = Array.isArray(ex.setLogs) ? ex.setLogs.slice() : [];
    if (logs.length !== count) {
        var rebuilt = [];
        var prevDone = ex.completed ? count : (Number(ex.completedSets) || 0);
        for (var k = 0; k < count; k++) {
            var old = logs[k];
            rebuilt.push({
                reps: old && old.reps ? String(old.reps) : String(ex.reps || "10"),
                weight: (old && Number(old.weight) >= 0) ? Number(old.weight) : (Number(ex.weight) || 0),
                done: old ? (old.done === true) : (k < prevDone)
            });
        }
        logs = rebuilt;
    }
    return { count: count, logs: logs };
}

function toggleExerciseSetLog(state, dateStr, exerciseId, setIndex, nowIso) {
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
        logs[idx].done = !logs[idx].done;
        var doneCount = 0;
        for (var d = 0; d < logs.length; d++) {
            if (logs[d].done)
                doneCount++;
        }
        ex.setLogs = logs;
        ex.completedSets = doneCount;
        ex.completed = count > 0 && doneCount >= count;
        ex.completedAt = ex.completed ? String(ex.completedAt || nowIso || new Date().toISOString()) : "";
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
        var entry = Object.assign({}, ensured.logs[idx]);
        if (p.weight !== undefined && p.weight !== null && String(p.weight).trim() !== "") {
            var w = Number(p.weight);
            if (isFinite(w) && w >= 0)
                entry.weight = Math.round(w * 100) / 100;
        }
        if (p.reps !== undefined && p.reps !== null) {
            var r = String(p.reps).trim().slice(0, 24);
            if (r.length > 0)
                entry.reps = r;
        }
        ensured.logs[idx] = entry;
        ex.setLogs = ensured.logs;
        break;
    }
    return next;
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
        exercises: srcExercises.map(function(ex) {
            return {
                name: ex.name,
                category: ex.category,
                sets: ex.sets,
                reps: ex.reps,
                weight: ex.weight,
                weightUnit: ex.weightUnit || "kg",
                durationSec: ex.durationSec || 0,
                restSec: ex.restSec || 90,
                equipment: ex.equipment || "",
                nexusRelPath: ex.nexusRelPath || ""
            };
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
            var maxW = Number(ex.weight) > 0 ? Number(ex.weight) * factor : 0;
            var best1Rm = 0;
            if (Array.isArray(ex.setLogs) && ex.setLogs.length > 0) {
                for (var s = 0; s < ex.setLogs.length; s++) {
                    var sl = ex.setLogs[s];
                    if (!sl || !sl.done)
                        continue;
                    var sw = (Number(sl.weight) > 0 ? Number(sl.weight) : Number(ex.weight)) * factor;
                    if (sw <= 0)
                        continue;
                    if (sw > maxW) maxW = sw;
                    var srM = String(sl.reps || ex.reps || "").match(/\d+/);
                    var sr = srM ? Math.max(1, Number(srM[0])) : 1;
                    var est = estimate1RmKg(sw, sr);
                    if (est > best1Rm) best1Rm = est;
                }
            } else if (maxW > 0) {
                var rM = String(ex.reps || "").match(/\d+/);
                var r = rM ? Math.max(1, Number(rM[0])) : 1;
                best1Rm = estimate1RmKg(maxW, r);
            }
            if (maxW <= 0)
                continue;
            var vol = exerciseVolumeKg(ex);
            var key = String(ex.name || "").trim().toLowerCase();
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
            var hasLogged = ex.completed || Number(ex.completedSets) > 0 || Number(ex.weight) > 0;
            if (!hasLogged)
                continue;
            return {
                date: dk,
                weight: Number(ex.weight) || 0,
                weightUnit: String(ex.weightUnit || "kg"),
                sets: Number(ex.sets) || 0,
                completedSets: Number(ex.completedSets) || 0,
                reps: String(ex.reps || ""),
                durationSec: Number(ex.durationSec) || 0
            };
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


