.pragma library

// Adult body composition metrics (BMI, WHtR, U.S. Navy BFP, LBM, FFMI)
// and 9-state weight/waist trend engine.
// References: IDI & WPRO (2000), WHO, NICE (2022 NG246/CG189),
// Hodgdon & Beckett NHRC 84-11/84-29 (1984), ACE, Kouri et al. (1995),
// Schutz, Kyle & Pichard (2002), ACSM static measurement protocol.

var RANGES = {
    ageMin: 18,
    ageMax: 120,
    heightMin: 50,
    heightMax: 250,
    weightMin: 20,
    weightMax: 300,
    waistMin: 30,
    waistMax: 200,
    neckMin: 20,
    neckMax: 80,
    hipMin: 40,
    hipMax: 200,
    chestMin: 40,
    chestMax: 200,
    shouldersMin: 60,
    shouldersMax: 220,
    armMin: 15,
    armMax: 80,
    thighMin: 25,
    thighMax: 120,
    calfMin: 15,
    calfMax: 80
};

var TREND_WEIGHT_NOISE_KG = 0.5;
var TREND_WAIST_NOISE_CM = 0.5;
var TREND_MIN_RECOMMENDED_DAYS = 14;

var ACSM_STATIC_GUIDE = "Measure every 2-4 weeks in the morning after waking, post-void, before eating or drinking; do not measure immediately after exercise (ACSM).";
var NAVY_UNCERTAINTY_NOTE = "Estimated metrics only: U.S. Navy BFP has ~+/-3-4% error (NHRC, 1984), propagating ~+/-0.8-1.0 to FFMI. Best for long-term trend tracking rather than clinical diagnosis.";
var ADULT_EXEMPTION_NOTE = "Adult formulas apply only to non-pregnant adults aged 18+ (not pediatric WHO 2007 percentiles).";

function round1(val) {
    var n = Number(val);
    if (!Number.isFinite(n))
        return 0;
    var sign = n < 0 ? -1 : 1;
    return sign * (Math.round((Math.abs(n) + Number.EPSILON) * 10) / 10);
}

function round2(val) {
    var n = Number(val);
    if (!Number.isFinite(n))
        return 0;
    var sign = n < 0 ? -1 : 1;
    return sign * (Math.round((Math.abs(n) + Number.EPSILON) * 100) / 100);
}

function normalizeGender(val) {
    var s = String(val || "").trim().toLowerCase();
    return s === "female" ? "female" : "male";
}

function normalizeBmiStandard(val) {
    var s = String(val || "").trim().toLowerCase();
    return s === "who" || s === "international" ? "who" : "asian";
}

function computeAge(birthYear, explicitAge, referenceDate) {
    var a = Number(explicitAge);
    if (Number.isFinite(a) && a > 0)
        return Math.floor(a);
    var by = Math.round(Number(birthYear));
    if (!Number.isFinite(by) || by < 1900)
        return 0;
    var ref = referenceDate instanceof Date ? referenceDate : new Date();
    var yr = ref.getFullYear();
    return Math.max(0, yr - by);
}

function waistMeasurementGuide(gender) {
    var g = normalizeGender(gender);
    if (g === "female") {
        return "U.S. Navy: narrowest waist point above navel (Hodgdon & Beckett, 1984). Medical WHtR: midpoint between lowest rib and iliac crest (WHO/NICE).";
    }
    return "U.S. Navy: horizontally across navel / umbilicus (Hodgdon & Beckett, 1984). Medical WHtR: midpoint between lowest rib and iliac crest (WHO/NICE).";
}

function classifyBmi(roundedBmi, standard) {
    var std = normalizeBmiStandard(standard);
    if (!Number.isFinite(roundedBmi) || roundedBmi <= 0)
        return null;
    if (std === "who") {
        if (roundedBmi < 18.5)
            return { key: "underweight", label: "Underweight", severity: "info", standard: "who", source: "WHO" };
        if (roundedBmi < 25.0)
            return { key: "normal", label: "Normal", severity: "good", standard: "who", source: "WHO" };
        if (roundedBmi < 30.0)
            return { key: "overweight", label: "Overweight", severity: "warn", standard: "who", source: "WHO" };
        if (roundedBmi < 35.0)
            return { key: "obese_1", label: "Obese Class I", severity: "high", standard: "who", source: "WHO" };
        if (roundedBmi < 40.0)
            return { key: "obese_2", label: "Obese Class II", severity: "high", standard: "who", source: "WHO" };
        return { key: "obese_3", label: "Obese Class III", severity: "critical", standard: "who", source: "WHO" };
    }
    // Asian IDI & WPRO (2000) default
    if (roundedBmi < 18.5)
        return { key: "underweight", label: "Underweight", severity: "info", standard: "asian", source: "IDI & WPRO (2000)" };
    if (roundedBmi < 23.0)
        return { key: "normal", label: "Normal", severity: "good", standard: "asian", source: "IDI & WPRO (2000)" };
    if (roundedBmi < 25.0)
        return { key: "overweight", label: "Overweight", severity: "warn", standard: "asian", source: "IDI & WPRO (2000)" };
    if (roundedBmi < 30.0)
        return { key: "obese_1", label: "Obese Class I", severity: "high", standard: "asian", source: "IDI & WPRO (2000)" };
    return { key: "obese_2", label: "Obese Class II", severity: "critical", standard: "asian", source: "IDI & WPRO (2000)" };
}

function classifyWhtr(roundedWhtr, roundedBmi) {
    if (Number.isFinite(roundedBmi) && roundedBmi >= 35.0) {
        return {
            skipped: true,
            key: "skipped_high_bmi",
            label: "Deferred (BMI >= 35.0)",
            severity: "critical",
            note: "WHtR skipped because BMI >= 35.0 already indicates very high health risk.",
            source: "NICE (2022 NG246)"
        };
    }
    if (!Number.isFinite(roundedWhtr) || roundedWhtr <= 0)
        return null;
    if (roundedWhtr < 0.40)
        return { skipped: false, key: "low", label: "Low (< 0.40, see BMI)", severity: "info", source: "NICE (2022)" };
    if (roundedWhtr < 0.50)
        return { skipped: false, key: "healthy", label: "Healthy", severity: "good", source: "NICE (2022)" };
    if (roundedWhtr < 0.60)
        return { skipped: false, key: "increased_risk", label: "Increased risk", severity: "warn", source: "NICE (2022)" };
    return { skipped: false, key: "high_risk", label: "High risk", severity: "high", source: "NICE (2022)" };
}

function classifyBfp(roundedBfp, gender) {
    var g = normalizeGender(gender);
    if (!Number.isFinite(roundedBfp))
        return null;
    if (g === "female") {
        if (roundedBfp < 10.0 || roundedBfp > 60.0)
            return null;
        if (roundedBfp < 14.0)
            return { key: "essential", label: "Essential fat", severity: "info", source: "ACE" };
        if (roundedBfp < 21.0)
            return { key: "athletes", label: "Athletes", severity: "good", source: "ACE" };
        if (roundedBfp < 25.0)
            return { key: "fitness", label: "Fitness", severity: "good", source: "ACE" };
        if (roundedBfp < 32.0)
            return { key: "average", label: "Average", severity: "neutral", source: "ACE" };
        return { key: "obese", label: "Obese", severity: "high", source: "ACE" };
    }
    if (roundedBfp < 2.0 || roundedBfp > 60.0)
        return null;
    if (roundedBfp < 6.0)
        return { key: "essential", label: "Essential fat", severity: "info", source: "ACE" };
    if (roundedBfp < 14.0)
        return { key: "athletes", label: "Athletes", severity: "good", source: "ACE" };
    if (roundedBfp < 18.0)
        return { key: "fitness", label: "Fitness", severity: "good", source: "ACE" };
    if (roundedBfp < 25.0)
        return { key: "average", label: "Average", severity: "neutral", source: "ACE" };
    return { key: "obese", label: "Obese", severity: "high", source: "ACE" };
}

function classifyFfmi(roundedFfmiValue, gender) {
    var g = normalizeGender(gender);
    if (!Number.isFinite(roundedFfmiValue) || roundedFfmiValue <= 0)
        return null;
    if (g === "female") {
        if (roundedFfmiValue < 14.6)
            return { key: "below_average", label: "Below reference", severity: "info", normalized: false, source: "Schutz et al. (2002)" };
        if (roundedFfmiValue < 16.8)
            return { key: "average", label: "Average adult", severity: "neutral", normalized: false, source: "Schutz et al. (2002)" };
        return { key: "trained", label: "Above average / Trained", severity: "good", normalized: false, source: "Schutz et al. (2002)" };
    }
    if (roundedFfmiValue < 18.0)
        return { key: "below_average", label: "Below average", severity: "info", normalized: true, source: "Kouri et al. (1995)" };
    if (roundedFfmiValue < 20.0)
        return { key: "average", label: "Average", severity: "neutral", normalized: true, source: "Kouri et al. (1995)" };
    if (roundedFfmiValue < 22.0)
        return { key: "above_average", label: "Fit / Muscular", severity: "good", normalized: true, source: "Kouri et al. (1995)" };
    if (roundedFfmiValue <= 25.0)
        return { key: "muscular", label: "Strong resistance-trained", severity: "good", normalized: true, source: "Kouri et al. (1995)" };
    return { key: "upper_natural", label: "Above typical natural limit (> 25.0)", severity: "warn", normalized: true, source: "Kouri et al. (1995)" };
}

function validateMeasurements(input) {
    var src = input && typeof input === "object" ? input : {};
    var errors = [];
    var warnings = [];
    var gender = normalizeGender(src.gender);
    var bmiStandard = normalizeBmiStandard(src.bmiStandard);
    var age = computeAge(src.birthYear !== undefined ? src.birthYear : src.birth_year, src.age, src.referenceDate);
    var hasAgeInput = Number(src.birthYear || src.birth_year || src.age || 0) > 0;
    var isAdultBlocked = hasAgeInput && age < RANGES.ageMin;
    if (isAdultBlocked) {
        errors.push({
            field: "age",
            message: "Age is under 18 (" + age + "). Adult body composition scales are disabled; use pediatric WHO 2007 references."
        });
    } else if (!hasAgeInput) {
        warnings.push(ADULT_EXEMPTION_NOTE);
    }

    var heightCm = Number(src.heightCm !== undefined ? src.heightCm : src.height_cm);
    var weightKg = Number(src.weightKg !== undefined ? src.weightKg : src.weight_kg);
    var waistCm = Number(src.waistCm !== undefined ? src.waistCm : src.waist_cm);
    var neckCm = Number(src.neckCm !== undefined ? src.neckCm : src.neck_cm);
    var hipCm = Number(src.hipCm !== undefined ? src.hipCm : src.hip_cm);

    var heightValid = Number.isFinite(heightCm) && heightCm >= RANGES.heightMin && heightCm <= RANGES.heightMax;
    if (Number.isFinite(heightCm) && heightCm > 0 && !heightValid) {
        errors.push({ field: "heightCm", message: "Height must be between 50 and 250 cm." });
    }
    var weightValid = Number.isFinite(weightKg) && weightKg >= RANGES.weightMin && weightKg <= RANGES.weightMax;
    if (Number.isFinite(weightKg) && weightKg > 0 && !weightValid) {
        errors.push({ field: "weightKg", message: "Weight must be between 20 and 300 kg." });
    }
    var waistValid = Number.isFinite(waistCm) && waistCm >= RANGES.waistMin && waistCm <= RANGES.waistMax;
    if (Number.isFinite(waistCm) && waistCm > 0 && !waistValid) {
        errors.push({ field: "waistCm", message: "Waist must be between 30 and 200 cm." });
    }
    var neckValid = Number.isFinite(neckCm) && neckCm >= RANGES.neckMin && neckCm <= RANGES.neckMax;
    if (Number.isFinite(neckCm) && neckCm > 0 && !neckValid) {
        errors.push({ field: "neckCm", message: "Neck must be between 20 and 80 cm." });
    }
    var hipValid = Number.isFinite(hipCm) && hipCm >= RANGES.hipMin && hipCm <= RANGES.hipMax;
    if (gender === "female" && Number.isFinite(hipCm) && hipCm > 0 && !hipValid) {
        errors.push({ field: "hipCm", message: "Hip must be between 40 and 200 cm." });
    }

    return {
        valid: errors.length === 0,
        isAdultBlocked: isAdultBlocked,
        age: age,
        gender: gender,
        bmiStandard: bmiStandard,
        heightCm: heightValid ? heightCm : 0,
        weightKg: weightValid ? weightKg : 0,
        waistCm: waistValid ? waistCm : 0,
        neckCm: neckValid ? neckCm : 0,
        hipCm: hipValid ? hipCm : 0,
        errors: errors,
        warnings: warnings
    };
}

function calculateMetrics(input) {
    var v = validateMeasurements(input);
    var out = {
        gender: v.gender,
        bmiStandard: v.bmiStandard,
        age: v.age,
        isAdultBlocked: v.isAdultBlocked,
        valid: v.valid,
        errors: v.errors.slice(),
        warnings: v.warnings.slice(),
        bmi: null,
        bmiCategory: null,
        whtr: null,
        whtrCategory: null,
        bfp: null,
        bfpCategory: null,
        bfpError: "",
        lbmKg: null,
        ffmiBase: null,
        ffmiNormalized: null,
        ffmiDisplay: null,
        ffmiCategory: null,
        waistGuide: waistMeasurementGuide(v.gender),
        uncertaintyNote: NAVY_UNCERTAINTY_NOTE,
        staticGuide: ACSM_STATIC_GUIDE
    };

    if (v.isAdultBlocked)
        return out;

    var heightM = v.heightCm > 0 ? v.heightCm / 100.0 : 0;

    // 1. BMI
    if (heightM > 0 && v.weightKg > 0) {
        var bmiRaw = v.weightKg / (heightM * heightM);
        var bmiRounded = round1(bmiRaw);
        out.bmi = bmiRounded;
        out.bmiCategory = classifyBmi(bmiRounded, v.bmiStandard);
    }

    // 2. WHtR (always calculate numeric ratio when inputs exist, apply NICE BMI >= 35 deferral on classification)
    if (v.heightCm > 0 && v.waistCm > 0) {
        var whtrRaw = v.waistCm / v.heightCm;
        var whtrRounded = round2(whtrRaw);
        out.whtr = whtrRounded;
        out.whtrCategory = classifyWhtr(whtrRounded, out.bmi !== null ? out.bmi : 0);
    }

    // 3. U.S. Navy BFP (Math.log10 only)
    var canAttemptBfp = v.heightCm > 0 && v.waistCm > 0 && v.neckCm > 0 && (v.gender === "male" || v.hipCm > 0);
    if (canAttemptBfp) {
        var denom = 0;
        var domainOk = true;
        if (v.gender === "male") {
            var diffM = v.waistCm - v.neckCm;
            if (!(diffM > 0)) {
                domainOk = false;
                out.bfpError = "Waist must exceed neck circumference for U.S. Navy body fat calculation.";
            } else {
                denom = 1.0324 - 0.19077 * Math.log10(diffM) + 0.15456 * Math.log10(v.heightCm);
            }
        } else {
            var diffF = v.waistCm + v.hipCm - v.neckCm;
            if (!(diffF > 0)) {
                domainOk = false;
                out.bfpError = "Waist + hip must exceed neck circumference for U.S. Navy body fat calculation.";
            } else {
                denom = 1.29579 - 0.35004 * Math.log10(diffF) + 0.22100 * Math.log10(v.heightCm);
            }
        }

        if (domainOk && !(denom > 0)) {
            domainOk = false;
            out.bfpError = "Circumference measurements invalid or outside estimated range (body density denominator <= 0).";
        }

        if (domainOk) {
            var bfpRaw = 495.0 / denom - 450.0;
            var bfpRounded = round1(bfpRaw);
            var minPhys = v.gender === "female" ? 10.0 : 2.0;
            if (!Number.isFinite(bfpRounded) || bfpRounded < minPhys || bfpRounded > 60.0) {
                out.bfpError = "Circumference measurements invalid or outside estimated range (" + (Number.isFinite(bfpRounded) ? bfpRounded + "%" : "NaN") + ").";
            } else {
                out.bfp = bfpRounded;
                out.bfpCategory = classifyBfp(bfpRounded, v.gender);

                // 4. LBM & FFMI (only when BFP and weight are valid)
                if (v.weightKg > 0 && heightM > 0) {
                    var lbmRaw = v.weightKg * (1.0 - bfpRaw / 100.0);
                    var lbmRounded = round1(lbmRaw);
                    var ffmiBaseRaw = lbmRaw / (heightM * heightM);
                    var ffmiBaseRounded = round1(ffmiBaseRaw);
                    out.lbmKg = lbmRounded;
                    out.ffmiBase = ffmiBaseRounded;
                    if (v.gender === "male") {
                        var ffmiNormRaw = ffmiBaseRaw + 6.1 * (1.80 - heightM);
                        var ffmiNormRounded = round1(ffmiNormRaw);
                        out.ffmiNormalized = ffmiNormRounded;
                        out.ffmiDisplay = ffmiNormRounded;
                        out.ffmiCategory = classifyFfmi(ffmiNormRounded, "male");
                    } else {
                        out.ffmiNormalized = null;
                        out.ffmiDisplay = ffmiBaseRounded;
                        out.ffmiCategory = classifyFfmi(ffmiBaseRounded, "female");
                    }
                }
            }
        }
        if (out.bfpError) {
            out.errors.push({ field: "bfp", message: out.bfpError });
            out.valid = false;
        }
    }

    return out;
}

function parseDateMs(val) {
    if (!val)
        return NaN;
    var s = String(val).trim();
    var m = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
    if (m && s.length <= 10)
        return Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
    var d = new Date(s);
    var t = d.getTime();
    return Number.isFinite(t) ? t : NaN;
}

function analyzeTrend(earlierRecord, laterRecord) {
    if (!earlierRecord || !laterRecord) {
        return {
            available: false,
            reason: "Add at least two check-ins with weight and waist measurements to analyze trends."
        };
    }
    var w1 = Number(earlierRecord.weightKg);
    var w2 = Number(laterRecord.weightKg);
    var wa1 = Number(earlierRecord.waistCm);
    var wa2 = Number(laterRecord.waistCm);
    if (!(w1 > 0 && w2 > 0 && wa1 > 0 && wa2 > 0)) {
        return {
            available: false,
            reason: "Both compared check-ins need weight (kg) and waist (cm) measurements."
        };
    }

    var d1Str = String(earlierRecord.date || "").trim();
    var d2Str = String(laterRecord.date || "").trim();
    var useCalendarDates = Boolean(d1Str && d2Str && d1Str !== d2Str);
    var t1 = parseDateMs(useCalendarDates ? d1Str : (earlierRecord.date || earlierRecord.createdAt));
    var t2 = parseDateMs(useCalendarDates ? d2Str : (laterRecord.date || laterRecord.createdAt));
    var daysBetween = (Number.isFinite(t1) && Number.isFinite(t2))
            ? Math.max(0, Math.round(Math.abs(t2 - t1) / 86400000))
            : 0;

    var deltaWeight = round2(w2 - w1);
    var deltaWaist = round2(wa2 - wa1);

    var wDir = deltaWeight < -TREND_WEIGHT_NOISE_KG ? "down" : (deltaWeight > TREND_WEIGHT_NOISE_KG ? "up" : "stable");
    var waDir = deltaWaist < -TREND_WAIST_NOISE_CM ? "down" : (deltaWaist > TREND_WAIST_NOISE_CM ? "up" : "stable");

    var MATRIX = {
        "down_down": {
            key: "effective_fat_loss",
            title: "Effective fat loss",
            interpretation: "Weight and waist both dropped beyond water noise; fat reduction is on track.",
            severity: "good"
        },
        "down_stable": {
            key: "weight_down_waist_flat",
            title: "Weight down, waist stable",
            interpretation: "Scale dropped without waist change; monitor protein/strength for potential lean or water loss.",
            severity: "warn"
        },
        "down_up": {
            key: "weight_down_waist_up",
            title: "Weight down, waist up",
            interpretation: "Warning: possible lean loss with central fat gain, measurement error, or bloating.",
            severity: "high"
        },
        "stable_down": {
            key: "recomposition",
            title: "Body recomposition",
            interpretation: "Weight held steady while waist shrank; muscle gain paired with fat loss.",
            severity: "good"
        },
        "stable_stable": {
            key: "maintenance",
            title: "Stable maintenance",
            interpretation: "Both weight and waist stayed within +/-0.5 kg and +/-0.5 cm daily noise bounds.",
            severity: "neutral"
        },
        "stable_up": {
            key: "lean_loss_fat_gain",
            title: "Waist creeping up",
            interpretation: "Weight stayed flat while waist expanded; sign of lean loss or abdominal fat storage.",
            severity: "warn"
        },
        "up_down": {
            key: "lean_gain_fat_loss",
            title: "Muscle gain + waist reduction",
            interpretation: "Strong lean mass gain alongside reduced abdominal circumference.",
            severity: "good"
        },
        "up_stable": {
            key: "lean_bulk",
            title: "Controlled lean mass gain",
            interpretation: "Weight increased while waist remained stable; good muscle gain with tight fat control.",
            severity: "good"
        },
        "up_up": {
            key: "surplus_fat_gain",
            title: "Caloric surplus / fat gain",
            interpretation: "Both weight and waist rose; energy surplus is adding abdominal fat alongside mass.",
            severity: "warn"
        }
    };

    var cell = MATRIX[wDir + "_" + waDir];
    var intervalOk = daysBetween >= TREND_MIN_RECOMMENDED_DAYS;
    return {
        available: true,
        key: cell.key,
        title: cell.title,
        interpretation: cell.interpretation,
        severity: cell.severity,
        weightDirection: wDir,
        waistDirection: waDir,
        deltaWeightKg: deltaWeight,
        deltaWaistCm: deltaWaist,
        daysBetween: daysBetween,
        recommendedIntervalMet: intervalOk,
        intervalNote: intervalOk
            ? (daysBetween + " days between measurements (>= 14 days recommended).")
            : (daysBetween + " days between measurements (< 14 days; daily hydration/glycogen shifts can add noise).")
    };
}
