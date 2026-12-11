.pragma library

// Biomechanical 2D stick-figure demo animation engine with flat neutral props,
// numbered anatomical step pins, and directional movement vector arrows.

function _clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

function _lerp(a, b, t) {
    return a + (b - a) * t;
}

function _lerpPose(p0, p1, t) {
    var out = {};
    var keys = Object.keys(p0);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        var v0 = p0[k];
        var v1 = p1[k];
        if (Array.isArray(v0) && Array.isArray(v1)) {
            out[k] = [_lerp(v0[0], v1[0], t), _lerp(v0[1], v1[1], t)];
        } else {
            out[k] = v0;
        }
    }
    return out;
}

function _parseColor(input, fallback) {
    var s = String(input || "").trim();
    if (!s)
        return fallback || { r: 210, g: 215, b: 224, a: 1 };
    if (s[0] === "#") {
        var hex = s.slice(1);
        if (hex.length === 3) {
            return {
                r: parseInt(hex[0] + hex[0], 16),
                g: parseInt(hex[1] + hex[1], 16),
                b: parseInt(hex[2] + hex[2], 16),
                a: 1
            };
        }
        if (hex.length === 6) {
            return {
                r: parseInt(hex.slice(0, 2), 16),
                g: parseInt(hex.slice(2, 4), 16),
                b: parseInt(hex.slice(4, 6), 16),
                a: 1
            };
        }
        if (hex.length === 8) {
            return {
                a: parseInt(hex.slice(0, 2), 16) / 255.0,
                r: parseInt(hex.slice(2, 4), 16),
                g: parseInt(hex.slice(4, 6), 16),
                b: parseInt(hex.slice(6, 8), 16)
            };
        }
    }
    var m = s.match(/rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)/i);
    if (m) {
        return {
            r: Number(m[1]),
            g: Number(m[2]),
            b: Number(m[3]),
            a: m[4] !== undefined ? Number(m[4]) : 1
        };
    }
    return fallback || { r: 210, g: 215, b: 224, a: 1 };
}

function _rgba(c, alphaOverride) {
    var r = Math.round(_clamp(c.r, 0, 232));
    var g = Math.round(_clamp(c.g, 0, 232));
    var b = Math.round(_clamp(c.b, 0, 232));
    var a = _clamp(alphaOverride !== undefined ? alphaOverride : (c.a !== undefined ? c.a : 1), 0, 1);
    return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")";
}

// Coordinate system: normalized stage X in [-1.1, +1.1], Y in [-0.75, +0.75] (floor ~ +0.58)
// Pose joints: head, neck, shoulder, elbow, hand, hip, knee, foot, propStart, propEnd
var ARCHETYPES = {
    bench_press: {
        prop: "bench_bar",
        benchY: 0.25,
        poses: [
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.24, -0.02], hand: [-0.24, -0.26], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.24, -0.26], propB: [-0.24, -0.34] },
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.19, 0.31], hand: [-0.23, 0.11], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.23, 0.11], propB: [-0.23, 0.03] }
        ],
        arrows: [
            { from: [-0.34, -0.24], to: [-0.34, 0.10], label: "Vertical bar path", bi: true }
        ],
        defaultCues: [
            "Retract shoulder blades firmly onto the bench and plant both feet flat.",
            "Lower bar under control to mid-chest with elbows tucked ~45 degrees.",
            "Drive bar smoothly up over shoulders without bouncing off the chest."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    incline_press: {
        prop: "incline_bench_bar",
        poses: [
            { head: [-0.40, -0.26], neck: [-0.32, -0.15], shoulder: [-0.25, -0.08], elbow: [-0.22, -0.32], hand: [-0.21, -0.52], hip: [0.06, 0.26], knee: [0.34, 0.30], foot: [0.40, 0.56], propA: [-0.21, -0.52], propB: [-0.21, -0.59] },
            { head: [-0.40, -0.26], neck: [-0.32, -0.15], shoulder: [-0.25, -0.08], elbow: [-0.28, 0.06], hand: [-0.20, -0.12], hip: [0.06, 0.26], knee: [0.34, 0.30], foot: [0.40, 0.56], propA: [-0.20, -0.12], propB: [-0.20, -0.19] }
        ],
        arrows: [
            { from: [-0.31, -0.50], to: [-0.31, -0.12], label: "Upper chest path", bi: true }
        ],
        defaultCues: [
            "Set bench at 30-45 degrees and keep lower back naturally braced.",
            "Lower weight with control toward the upper sternum / collarbone.",
            "Press upward in a clean vertical line to full arm extension."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    pushup: {
        prop: "floor",
        poses: [
            { head: [-0.48, 0.02], neck: [-0.38, 0.09], shoulder: [-0.31, 0.13], elbow: [-0.31, 0.34], hand: [-0.31, 0.55], hip: [0.10, 0.30], knee: [0.36, 0.43], foot: [0.58, 0.55] },
            { head: [-0.50, 0.31], neck: [-0.39, 0.37], shoulder: [-0.31, 0.40], elbow: [-0.18, 0.43], hand: [-0.31, 0.55], hip: [0.10, 0.46], knee: [0.36, 0.50], foot: [0.58, 0.55] }
        ],
        arrows: [
            { from: [-0.46, 0.10], to: [-0.46, 0.42], label: "Tight plank descent", bi: true }
        ],
        defaultCues: [
            "Stack hands beneath shoulders and lock ribs, glutes, and quads in a straight line.",
            "Lower chest smoothly toward the floor with elbows tracking ~45 degrees back.",
            "Push evenly through the floor without letting the hips sag."
        ],
        zoneMap: { setup: "hand", mid: "elbow", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    dip: {
        prop: "dip_bars",
        poses: [
            { head: [-0.02, -0.44], neck: [-0.04, -0.32], shoulder: [-0.05, -0.22], elbow: [-0.05, -0.02], hand: [-0.05, 0.14], hip: [-0.02, 0.18], knee: [0.02, 0.42], foot: [0.08, 0.55] },
            { head: [-0.08, -0.22], neck: [-0.09, -0.10], shoulder: [-0.10, 0.02], elbow: [0.08, 0.06], hand: [-0.05, 0.14], hip: [0.02, 0.32], knee: [0.05, 0.48], foot: [0.12, 0.56] }
        ],
        arrows: [
            { from: [-0.22, -0.22], to: [-0.22, 0.06], label: "Shoulder depth", bi: true }
        ],
        defaultCues: [
            "Depress shoulders away from ears with arms locked at top.",
            "Lean slightly forward and bend elbows until upper arms reach parallel.",
            "Press through palms cleanly to lockout."
        ],
        zoneMap: { setup: "hand", mid: "elbow", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    chest_fly: {
        prop: "bench_line",
        poses: [
            { head: [0.0, -0.40], neck: [0.0, -0.28], shoulder: [0.0, -0.16], elbow: [-0.38, -0.12], hand: [-0.56, -0.06], hip: [0.0, 0.16], knee: [-0.14, 0.38], foot: [-0.16, 0.56], handR: [0.56, -0.06], elbowR: [0.38, -0.12] },
            { head: [0.0, -0.40], neck: [0.0, -0.28], shoulder: [0.0, -0.16], elbow: [-0.18, -0.14], hand: [-0.05, -0.14], hip: [0.0, 0.16], knee: [-0.14, 0.38], foot: [-0.16, 0.56], handR: [0.05, -0.14], elbowR: [0.18, -0.14] }
        ],
        arrows: [
            { from: [-0.54, -0.12], to: [-0.08, -0.18], label: "Hug arc motion", bi: true },
            { from: [0.54, -0.12], to: [0.08, -0.18], label: "", bi: true }
        ],
        defaultCues: [
            "Maintain a slight fixed bend in elbows and keep shoulders back.",
            "Sweep arms wide until a deep chest stretch is felt.",
            "Squeeze pectorals to bring hands cleanly together in front."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    squat: {
        prop: "floor_bar",
        poses: [
            { head: [0.02, -0.48], neck: [0.01, -0.36], shoulder: [0.0, -0.28], elbow: [-0.08, -0.14], hand: [-0.04, -0.29], hip: [-0.02, 0.08], knee: [0.04, 0.34], foot: [0.05, 0.56], propA: [-0.04, -0.30], propB: [-0.04, -0.38] },
            { head: [-0.06, -0.14], neck: [-0.10, -0.02], shoulder: [-0.12, 0.05], elbow: [-0.20, 0.18], hand: [-0.14, 0.04], hip: [-0.24, 0.30], knee: [0.16, 0.31], foot: [0.05, 0.56], propA: [-0.14, 0.03], propB: [-0.14, -0.05] }
        ],
        arrows: [
            { from: [-0.36, 0.04], to: [-0.36, 0.32], label: "Sit hips down & back", bi: true },
            { from: [0.08, 0.32], to: [0.22, 0.31], label: "Knees over toes", bi: false }
        ],
        defaultCues: [
            "Brace core 360 degrees with feet shoulder-width apart and midfoot balanced.",
            "Sit hips down and back while knees track cleanly over toes to parallel.",
            "Drive symmetrically through full foot back to upright lockout."
        ],
        zoneMap: { setup: "shoulder", mid: "hip", peak: "knee", brace: "neck", foot: "foot" }
    },
    split_squat: {
        prop: "floor_bench_rear",
        poses: [
            { head: [0.06, -0.44], neck: [0.05, -0.32], shoulder: [0.05, -0.22], elbow: [0.05, -0.04], hand: [0.06, 0.14], hip: [0.04, 0.08], knee: [0.22, 0.34], foot: [0.24, 0.56], kneeBack: [-0.14, 0.32], footBack: [-0.34, 0.30] },
            { head: [0.04, -0.18], neck: [0.03, -0.06], shoulder: [0.03, 0.04], elbow: [0.03, 0.22], hand: [0.04, 0.38], hip: [0.02, 0.32], knee: [0.24, 0.34], foot: [0.24, 0.56], kneeBack: [-0.08, 0.50], footBack: [-0.34, 0.30] }
        ],
        arrows: [
            { from: [0.02, 0.06], to: [0.02, 0.34], label: "Vertical hip drop", bi: true }
        ],
        defaultCues: [
            "Set a balanced split stance with front foot firmly planted.",
            "Drop hips vertically until back knee nears the floor while torso stays tall.",
            "Drive through the front heel and midfoot to return smoothly."
        ],
        zoneMap: { setup: "foot", mid: "knee", peak: "hip", brace: "shoulder", foot: "footBack" }
    },
    hinge_rdl: {
        prop: "floor_bar",
        poses: [
            { head: [0.02, -0.48], neck: [0.01, -0.36], shoulder: [0.0, -0.26], elbow: [0.04, -0.06], hand: [0.07, 0.14], hip: [-0.02, 0.06], knee: [0.02, 0.32], foot: [0.04, 0.56], propA: [0.07, 0.14], propB: [0.07, 0.08] },
            { head: [0.26, -0.08], neck: [0.18, -0.04], shoulder: [0.12, -0.02], elbow: [0.13, 0.18], hand: [0.13, 0.34], hip: [-0.22, 0.08], knee: [-0.02, 0.34], foot: [0.04, 0.56], propA: [0.13, 0.34], propB: [0.13, 0.28] }
        ],
        arrows: [
            { from: [-0.02, 0.06], to: [-0.26, 0.08], label: "Push hips back", bi: true },
            { from: [0.13, 0.14], to: [0.13, 0.34], label: "Slide close to legs", bi: false }
        ],
        defaultCues: [
            "Soften knees slightly, engage lats, and lock a neutral spine.",
            "Push hips straight back while gliding weight close along thighs.",
            "Drive hips forward by squeezing glutes as you stand tall."
        ],
        zoneMap: { setup: "shoulder", mid: "hip", peak: "hand", brace: "knee", foot: "foot" }
    },
    hip_thrust: {
        prop: "bench_floor",
        poses: [
            { head: [-0.36, 0.02], neck: [-0.26, 0.08], shoulder: [-0.20, 0.14], elbow: [-0.14, 0.24], hand: [-0.02, 0.14], hip: [-0.02, 0.42], knee: [0.28, 0.26], foot: [0.30, 0.56], propA: [-0.02, 0.36], propB: [-0.02, 0.30] },
            { head: [-0.34, 0.0], neck: [-0.24, 0.08], shoulder: [-0.20, 0.14], elbow: [-0.12, 0.16], hand: [0.04, 0.14], hip: [0.04, 0.14], knee: [0.28, 0.18], foot: [0.30, 0.56], propA: [0.04, 0.08], propB: [0.04, 0.02] }
        ],
        arrows: [
            { from: [-0.02, 0.42], to: [0.04, 0.12], label: "Full hip bridge", bi: true }
        ],
        defaultCues: [
            "Anchor upper back across bench edge with shins vertical at peak.",
            "Lower hips with ribcage tucked, avoiding low-back arch.",
            "Drive through heels and squeeze glutes to horizontal hip lockout."
        ],
        zoneMap: { setup: "shoulder", mid: "hip", peak: "knee", brace: "hand", foot: "foot" }
    },
    leg_curl_nordic: {
        prop: "floor",
        poses: [
            { head: [0.24, -0.36], neck: [0.24, -0.24], shoulder: [0.24, -0.14], elbow: [0.20, 0.04], hand: [0.16, 0.14], hip: [0.22, 0.16], knee: [0.22, 0.54], foot: [0.54, 0.54] },
            { head: [-0.28, 0.32], neck: [-0.18, 0.36], shoulder: [-0.10, 0.38], elbow: [-0.20, 0.46], hand: [-0.28, 0.54], hip: [0.06, 0.46], knee: [0.22, 0.54], foot: [0.54, 0.54] }
        ],
        arrows: [
            { from: [0.22, -0.28], to: [-0.22, 0.28], label: "Controlled eccentric lean", bi: true }
        ],
        defaultCues: [
            "Anchor heels securely and extend hips fully into a straight line.",
            "Resist gravity with hamstrings as you lower torso slowly forward.",
            "Catch smoothly if needed and curl back up via hamstrings."
        ],
        zoneMap: { setup: "foot", mid: "knee", peak: "hip", brace: "shoulder", foot: "hand" }
    },
    calf_raise: {
        prop: "block",
        poses: [
            { head: [0.0, -0.52], neck: [0.0, -0.40], shoulder: [0.0, -0.30], elbow: [0.04, -0.12], hand: [0.06, 0.06], hip: [0.0, 0.04], knee: [0.02, 0.28], foot: [0.04, 0.50] },
            { head: [0.0, -0.60], neck: [0.0, -0.48], shoulder: [0.0, -0.38], elbow: [0.04, -0.20], hand: [0.06, -0.02], hip: [0.0, -0.04], knee: [0.02, 0.20], foot: [0.04, 0.42] }
        ],
        arrows: [
            { from: [-0.14, 0.52], to: [-0.14, 0.36], label: "Full ankle ROM", bi: true }
        ],
        defaultCues: [
            "Pause briefly at the bottom to stretch calves under control.",
            "Press up onto balls of feet as high as ankle range allows.",
            "Hold peak squeeze for 1 second before smooth descent."
        ],
        zoneMap: { setup: "foot", mid: "knee", peak: "hip", brace: "shoulder", foot: "foot" }
    },
    pullup_lat: {
        prop: "overhead_bar",
        poses: [
            { head: [0.0, -0.18], neck: [0.0, -0.06], shoulder: [0.0, 0.04], elbow: [-0.12, -0.24], hand: [-0.14, -0.50], hip: [0.0, 0.30], knee: [0.0, 0.48], foot: [0.02, 0.60], handR: [0.14, -0.50], elbowR: [0.12, -0.24] },
            { head: [0.0, -0.44], neck: [0.0, -0.32], shoulder: [0.0, -0.22], elbow: [-0.18, -0.02], hand: [-0.14, -0.50], hip: [0.0, 0.08], knee: [0.0, 0.30], foot: [0.02, 0.46], handR: [0.14, -0.50], elbowR: [0.18, -0.02] }
        ],
        arrows: [
            { from: [-0.26, -0.12], to: [-0.26, -0.38], label: "Drive elbows to ribs", bi: true }
        ],
        defaultCues: [
            "Grip just outside shoulder width and depress shoulder blades first.",
            "Pull chest toward bar by driving elbows down toward your hips.",
            "Lower under full control back to a clean hang."
        ],
        zoneMap: { setup: "hand", mid: "shoulder", peak: "elbow", brace: "hip", foot: "foot" }
    },
    row_bent: {
        prop: "floor_bar",
        poses: [
            { head: [0.24, -0.18], neck: [0.14, -0.12], shoulder: [0.08, -0.08], elbow: [0.08, 0.14], hand: [0.08, 0.32], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [0.08, 0.32], propB: [0.08, 0.25] },
            { head: [0.24, -0.18], neck: [0.14, -0.12], shoulder: [0.08, -0.08], elbow: [-0.10, -0.04], hand: [-0.02, 0.08], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [-0.02, 0.08], propB: [-0.02, 0.01] }
        ],
        arrows: [
            { from: [0.14, 0.32], to: [-0.02, 0.08], label: "Row toward lower ribs", bi: true }
        ],
        defaultCues: [
            "Hinge torso steady with neutral spine and braced core.",
            "Row weight back toward lower ribs while squeezing mid-back.",
            "Control the stretch cleanly without jerking the lower back."
        ],
        zoneMap: { setup: "hip", mid: "elbow", peak: "hand", brace: "shoulder", foot: "foot" }
    },
    face_pull: {
        prop: "cable_high",
        poses: [
            { head: [0.06, -0.44], neck: [0.05, -0.32], shoulder: [0.05, -0.22], elbow: [-0.14, -0.24], hand: [-0.34, -0.26], hip: [0.04, 0.10], knee: [0.08, 0.34], foot: [0.12, 0.56] },
            { head: [0.06, -0.44], neck: [0.05, -0.32], shoulder: [0.05, -0.22], elbow: [0.14, -0.26], hand: [0.06, -0.40], hip: [0.04, 0.10], knee: [0.08, 0.34], foot: [0.12, 0.56] }
        ],
        arrows: [
            { from: [-0.34, -0.28], to: [0.04, -0.40], label: "Pull & externally rotate", bi: true }
        ],
        defaultCues: [
            "Set pulley near upper-chest / face height and step back with braced stance.",
            "Pull handles toward forehead while rotating thumbs backward.",
            "Pause briefly squeezing rear delts and upper back."
        ],
        zoneMap: { setup: "hand", mid: "elbow", peak: "shoulder", brace: "head", foot: "foot" }
    },
    overhead_press: {
        prop: "floor_bar",
        poses: [
            { head: [-0.02, -0.46], neck: [-0.02, -0.34], shoulder: [-0.02, -0.24], elbow: [0.06, -0.06], hand: [0.04, -0.22], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.04, -0.22], propB: [0.04, -0.29] },
            { head: [0.02, -0.46], neck: [0.01, -0.34], shoulder: [0.0, -0.24], elbow: [0.0, -0.42], hand: [0.0, -0.58], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.0, -0.58], propB: [0.0, -0.65] }
        ],
        arrows: [
            { from: [0.16, -0.20], to: [0.16, -0.58], label: "Vertical lockout", bi: true }
        ],
        defaultCues: [
            "Squeeze glutes and brace abs so lower back stays neutral.",
            "Press weight straight upward past the face, stacking over mid-foot.",
            "Shrug gently at top overhead before lowering cleanly to front shoulders."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    lateral_raise: {
        prop: "floor",
        poses: [
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [-0.14, -0.04], hand: [-0.16, 0.14], elbowR: [0.14, -0.04], handR: [0.16, 0.14], hip: [0.0, 0.10], knee: [-0.10, 0.34], foot: [-0.12, 0.56] },
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [-0.26, -0.24], hand: [-0.46, -0.22], elbowR: [0.26, -0.24], handR: [0.46, -0.22], hip: [0.0, 0.10], knee: [-0.10, 0.34], foot: [-0.12, 0.56] }
        ],
        arrows: [
            { from: [-0.20, 0.12], to: [-0.46, -0.24], label: "Sweep out, traps down", bi: true },
            { from: [0.20, 0.12], to: [0.46, -0.24], label: "", bi: true }
        ],
        defaultCues: [
            "Keep shoulders relaxed down away from ears with soft elbows.",
            "Sweep arms out to shoulder height in the scapular plane.",
            "Lower slowly against tension without swinging the torso."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    bicep_curl: {
        prop: "floor",
        poses: [
            { head: [0.0, -0.48], neck: [0.0, -0.36], shoulder: [0.0, -0.26], elbow: [0.0, -0.02], hand: [0.04, 0.20], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56] },
            { head: [0.0, -0.48], neck: [0.0, -0.36], shoulder: [0.0, -0.26], elbow: [0.02, -0.02], hand: [0.14, -0.22], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56] }
        ],
        arrows: [
            { from: [0.10, 0.18], to: [0.20, -0.20], label: "Pin elbows, curl arc", bi: true }
        ],
        defaultCues: [
            "Lock upper arms beside torso with shoulders steady.",
            "Curl weight up via biceps without swinging hips forward.",
            "Lower smoothly to full bottom extension for complete tension."
        ],
        zoneMap: { setup: "elbow", mid: "hand", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    tricep_pushdown: {
        prop: "cable_high",
        poses: [
            { head: [0.04, -0.46], neck: [0.04, -0.34], shoulder: [0.04, -0.24], elbow: [-0.04, -0.02], hand: [-0.14, -0.16], hip: [0.02, 0.10], knee: [0.04, 0.34], foot: [0.06, 0.56] },
            { head: [0.04, -0.46], neck: [0.04, -0.34], shoulder: [0.04, -0.24], elbow: [-0.04, -0.02], hand: [-0.14, 0.20], hip: [0.02, 0.10], knee: [0.04, 0.34], foot: [0.06, 0.56] }
        ],
        arrows: [
            { from: [-0.22, -0.14], to: [-0.22, 0.18], label: "Fixed elbow hinge", bi: true }
        ],
        defaultCues: [
            "Pin elbows cleanly beside ribs throughout every rep.",
            "Extend forearms straight down to full triceps lockout.",
            "Control handle up to chest height without shoulders lifting."
        ],
        zoneMap: { setup: "elbow", mid: "hand", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    plank_hold: {
        prop: "floor",
        poses: [
            { head: [-0.46, 0.26], neck: [-0.36, 0.32], shoulder: [-0.28, 0.34], elbow: [-0.28, 0.53], hand: [-0.42, 0.55], hip: [0.10, 0.38], knee: [0.34, 0.46], foot: [0.56, 0.54] },
            { head: [-0.46, 0.25], neck: [-0.36, 0.31], shoulder: [-0.28, 0.33], elbow: [-0.28, 0.53], hand: [-0.42, 0.55], hip: [0.10, 0.37], knee: [0.34, 0.45], foot: [0.56, 0.54] }
        ],
        arrows: [
            { from: [-0.32, 0.24], to: [0.46, 0.36], label: "Neutral rib-to-hip alignment", bi: true }
        ],
        defaultCues: [
            "Stack elbows under shoulders and tuck pelvis slightly.",
            "Brace abs and squeeze glutes to hold a rigid plank line.",
            "Breathe steadily without allowing lower back to dip."
        ],
        zoneMap: { setup: "elbow", mid: "hip", peak: "shoulder", brace: "neck", foot: "foot" }
    },
    leg_raise_dragon: {
        prop: "overhead_bar",
        poses: [
            { head: [0.0, -0.32], neck: [0.0, -0.20], shoulder: [0.0, -0.10], elbow: [0.02, -0.32], hand: [0.0, -0.54], hip: [0.0, 0.18], knee: [0.02, 0.38], foot: [0.04, 0.56] },
            { head: [-0.02, -0.32], neck: [-0.02, -0.20], shoulder: [0.0, -0.10], elbow: [0.02, -0.32], hand: [0.0, -0.54], hip: [0.04, 0.16], knee: [0.24, -0.04], foot: [0.38, -0.18] }
        ],
        arrows: [
            { from: [0.10, 0.50], to: [0.38, -0.10], label: "Curl pelvis upward", bi: true }
        ],
        defaultCues: [
            "Stabilize torso in an active hang with ribs pulled down.",
            "Posteriorly tilt pelvis as legs lift smoothly above hip height.",
            "Lower legs under strict control to eliminate momentum swing."
        ],
        zoneMap: { setup: "hand", mid: "hip", peak: "foot", brace: "shoulder", foot: "knee" }
    },
    woodchopper: {
        prop: "cable_high",
        poses: [
            { head: [-0.02, -0.46], neck: [-0.02, -0.34], shoulder: [-0.04, -0.24], elbow: [-0.20, -0.28], hand: [-0.34, -0.32], hip: [0.0, 0.10], knee: [-0.10, 0.34], foot: [-0.14, 0.56] },
            { head: [0.06, -0.44], neck: [0.06, -0.32], shoulder: [0.06, -0.22], elbow: [0.20, 0.0], hand: [0.32, 0.14], hip: [0.02, 0.10], knee: [0.12, 0.34], foot: [0.16, 0.56] }
        ],
        arrows: [
            { from: [-0.34, -0.32], to: [0.32, 0.14], label: "Diagonal core rotation", bi: true }
        ],
        defaultCues: [
            "Set staggered athletic stance with arms mostly extended.",
            "Rotate ribcage and hips smoothly diagonally across the torso.",
            "Resist snap-back on the return phase through the obliques."
        ],
        zoneMap: { setup: "hand", mid: "shoulder", peak: "hip", brace: "elbow", foot: "foot" }
    },
    ab_wheel: {
        prop: "floor",
        poses: [
            { head: [0.06, -0.04], neck: [0.08, 0.06], shoulder: [0.10, 0.14], elbow: [0.06, 0.34], hand: [0.04, 0.52], hip: [0.22, 0.24], knee: [0.28, 0.54], foot: [0.48, 0.54] },
            { head: [-0.34, 0.30], neck: [-0.26, 0.34], shoulder: [-0.20, 0.36], elbow: [-0.30, 0.44], hand: [-0.42, 0.52], hip: [0.06, 0.40], knee: [0.28, 0.54], foot: [0.48, 0.54] }
        ],
        arrows: [
            { from: [0.02, 0.50], to: [-0.42, 0.50], label: "Roll out, brace ribs", bi: true }
        ],
        defaultCues: [
            "Start knees padded with glutes tucked and ribs braced.",
            "Roll forward as far as neutral lower back posture holds cleanly.",
            "Pull back via abs and lats to starting kneel."
        ],
        zoneMap: { setup: "hand", mid: "hip", peak: "shoulder", brace: "knee", foot: "foot" }
    },
    dead_hang: {
        prop: "overhead_bar",
        poses: [
            { head: [0.0, -0.18], neck: [0.0, -0.06], shoulder: [0.0, 0.04], elbow: [-0.10, -0.24], hand: [-0.12, -0.50], hip: [0.0, 0.30], knee: [0.0, 0.48], foot: [0.02, 0.60], handR: [0.12, -0.50], elbowR: [0.10, -0.24] },
            { head: [0.0, -0.22], neck: [0.0, -0.10], shoulder: [0.0, 0.00], elbow: [-0.10, -0.26], hand: [-0.12, -0.50], hip: [0.0, 0.26], knee: [0.0, 0.46], foot: [0.02, 0.60], handR: [0.12, -0.50], elbowR: [0.10, -0.26] }
        ],
        arrows: [
            { from: [0.22, -0.06], to: [0.22, 0.26], label: "Decompress & pack scapulae", bi: true }
        ],
        defaultCues: [
            "Wrap full thumbs firmly around bar shoulder-width apart.",
            "Breathe slowly, letting lats and thoracic spine lengthen.",
            "Maintain gentle active shoulder packing without shrugging hard."
        ],
        zoneMap: { setup: "hand", mid: "shoulder", peak: "hip", brace: "neck", foot: "foot" }
    },
    cardio_run_cycle: {
        prop: "floor",
        poses: [
            { head: [0.06, -0.46], neck: [0.04, -0.34], shoulder: [0.02, -0.24], elbow: [-0.10, -0.12], hand: [0.06, -0.08], hip: [0.0, 0.08], knee: [0.20, 0.28], foot: [0.12, 0.54], kneeBack: [-0.14, 0.34], footBack: [-0.24, 0.54] },
            { head: [0.08, -0.48], neck: [0.06, -0.36], shoulder: [0.04, -0.26], elbow: [0.14, -0.12], hand: [0.22, -0.18], hip: [0.02, 0.06], knee: [-0.12, 0.30], foot: [-0.20, 0.54], kneeBack: [0.22, 0.28], footBack: [0.28, 0.52] }
        ],
        arrows: [
            { from: [-0.20, -0.32], to: [0.22, -0.32], label: "Steady rhythmic cadence", bi: false }
        ],
        defaultCues: [
            "Maintain tall posture with relaxed shoulders and conversational pace.",
            "Keep smooth cyclical leg drive and even breathing.",
            "Track steady Zone 2 heart rate throughout working intervals."
        ],
        zoneMap: { setup: "shoulder", mid: "knee", peak: "foot", brace: "hip", foot: "hand" }
    },
    mobility_stretch: {
        prop: "floor",
        poses: [
            { head: [-0.12, -0.38], neck: [-0.12, -0.26], shoulder: [-0.12, -0.16], elbow: [-0.24, -0.18], hand: [-0.28, -0.34], hip: [-0.12, 0.12], knee: [0.14, 0.32], foot: [0.16, 0.54], kneeBack: [-0.14, 0.52], footBack: [-0.42, 0.54] },
            { head: [0.02, -0.40], neck: [-0.02, -0.28], shoulder: [-0.04, -0.18], elbow: [0.14, -0.22], hand: [0.28, -0.30], hip: [-0.08, 0.14], knee: [0.20, 0.34], foot: [0.20, 0.54], kneeBack: [-0.14, 0.52], footBack: [-0.42, 0.54] }
        ],
        arrows: [
            { from: [-0.28, -0.34], to: [0.28, -0.30], label: "Smooth controlled ROM", bi: true }
        ],
        defaultCues: [
            "Move slowly into end-range without forcing pain.",
            "Exhale gently at peak stretch to release resting tension.",
            "Pause 2-3 seconds per rep while keeping pelvis aligned."
        ],
        zoneMap: { setup: "hip", mid: "shoulder", peak: "hand", brace: "knee", foot: "foot" }
    },
    lat_pulldown: {
        prop: "cable_high",
        poses: [
            { head: [0.02, -0.44], neck: [0.00, -0.32], shoulder: [-0.02, -0.22], elbow: [-0.04, -0.40], hand: [-0.06, -0.56], hip: [-0.04, 0.22], knee: [-0.26, 0.22], foot: [-0.28, 0.56] },
            { head: [0.06, -0.42], neck: [0.03, -0.30], shoulder: [0.00, -0.20], elbow: [0.06, 0.02], hand: [-0.04, -0.08], hip: [-0.04, 0.22], knee: [-0.26, 0.22], foot: [-0.28, 0.56] }
        ],
        arrows: [
            { from: [-0.14, -0.54], to: [-0.14, -0.08], label: "Pull elbows down", bi: true }
        ],
        defaultCues: [
            "Lock thighs beneath pads and set an active chest without shrugging.",
            "Pull elbows down smoothly toward your ribs instead of yanking with wrists.",
            "Control the bar back overhead to full lat stretch."
        ],
        zoneMap: { setup: "hand", mid: "elbow", peak: "shoulder", brace: "hip", foot: "knee" }
    },
    seated_cable_row: {
        prop: "cable_high",
        poses: [
            { head: [0.08, -0.34], neck: [0.06, -0.22], shoulder: [0.04, -0.10], elbow: [-0.16, -0.04], hand: [-0.36, -0.02], hip: [0.08, 0.28], knee: [-0.20, 0.34], foot: [-0.46, 0.44] },
            { head: [0.12, -0.36], neck: [0.10, -0.24], shoulder: [0.08, -0.12], elbow: [0.24, 0.04], hand: [-0.02, 0.04], hip: [0.08, 0.28], knee: [-0.20, 0.34], foot: [-0.46, 0.44] }
        ],
        arrows: [
            { from: [-0.34, -0.10], to: [-0.04, -0.02], label: "Row to lower ribs", bi: true }
        ],
        defaultCues: [
            "Brace feet firmly on platforms and sit tall with a neutral spine.",
            "Drive elbows straight back beside your torso and squeeze shoulder blades.",
            "Extend arms forward under control without rounding the lower back."
        ],
        zoneMap: { setup: "foot", mid: "elbow", peak: "shoulder", brace: "hip", foot: "hand" }
    },
    deadlift: {
        prop: "floor_bar",
        poses: [
            { head: [-0.24, 0.02], neck: [-0.14, 0.08], shoulder: [-0.06, 0.12], elbow: [-0.10, 0.30], hand: [-0.12, 0.48], hip: [0.18, 0.26], knee: [-0.06, 0.36], foot: [-0.04, 0.56], propA: [-0.12, 0.48], propB: [-0.12, 0.44] },
            { head: [-0.02, -0.48], neck: [-0.02, -0.36], shoulder: [-0.02, -0.26], elbow: [-0.05, -0.06], hand: [-0.08, 0.14], hip: [-0.02, 0.12], knee: [-0.02, 0.34], foot: [-0.04, 0.56], propA: [-0.08, 0.14], propB: [-0.08, 0.10] }
        ],
        arrows: [
            { from: [-0.22, 0.48], to: [-0.22, 0.14], label: "Vertical bar pull", bi: true }
        ],
        defaultCues: [
            "Position bar over midfoot with flat back and lats wedged tight.",
            "Push the floor away evenly while keeping the bar close to shins.",
            "Lock hips through cleanly at the top without hyperextending."
        ],
        zoneMap: { setup: "foot", mid: "hip", peak: "shoulder", brace: "knee", foot: "hand" }
    },
    shrug: {
        prop: "floor_bar",
        poses: [
            { head: [-0.02, -0.48], neck: [-0.02, -0.36], shoulder: [-0.02, -0.24], elbow: [-0.04, -0.02], hand: [-0.06, 0.16], hip: [-0.02, 0.12], knee: [-0.02, 0.34], foot: [-0.02, 0.56], propA: [-0.06, 0.16], propB: [-0.06, 0.12] },
            { head: [-0.02, -0.48], neck: [-0.02, -0.36], shoulder: [-0.02, -0.30], elbow: [-0.04, -0.08], hand: [-0.06, 0.10], hip: [-0.02, 0.12], knee: [-0.02, 0.34], foot: [-0.02, 0.56], propA: [-0.06, 0.10], propB: [-0.06, 0.06] }
        ],
        arrows: [
            { from: [0.10, -0.22], to: [0.10, -0.32], label: "Elevate traps", bi: true }
        ],
        defaultCues: [
            "Keep arms straight and torso tall with core braced.",
            "Elevate shoulders straight upward toward ears without rolling joints.",
            "Pause briefly at the peak squeeze and lower smoothly."
        ],
        zoneMap: { setup: "hand", mid: "shoulder", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    skull_crusher: {
        prop: "bench_bar",
        poses: [
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.34, -0.04], hand: [-0.46, 0.06], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.46, 0.06], propB: [-0.46, -0.02] },
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.33, -0.04], hand: [-0.35, -0.26], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.35, -0.26], propB: [-0.35, -0.34] }
        ],
        arrows: [
            { from: [-0.48, 0.04], to: [-0.38, -0.26], label: "Hinge elbows only", bi: true }
        ],
        defaultCues: [
            "Angle upper arms slightly back above forehead and keep shoulders still.",
            "Bend only at the elbows to lower bar just above crown.",
            "Extend triceps smoothly to lockout while keeping elbows tucked."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    kettlebell_swing: {
        prop: "floor",
        poses: [
            { head: [-0.28, -0.10], neck: [-0.18, -0.02], shoulder: [-0.12, 0.04], elbow: [0.02, 0.20], hand: [0.14, 0.30], hip: [0.22, 0.20], knee: [-0.02, 0.36], foot: [-0.02, 0.56] },
            { head: [-0.02, -0.48], neck: [-0.02, -0.36], shoulder: [-0.02, -0.26], elbow: [-0.22, -0.20], hand: [-0.42, -0.18], hip: [-0.02, 0.12], knee: [-0.02, 0.34], foot: [-0.02, 0.56] }
        ],
        arrows: [
            { from: [0.10, 0.28], to: [-0.42, -0.18], label: "Explosive hip drive", bi: true }
        ],
        defaultCues: [
            "Hinge hips back with flat spine and let forearms tuck high between thighs.",
            "Snap hips and glutes forcefully to float kettlebell to chest height.",
            "Keep arms relaxed as guides and hinge late on the downswing."
        ],
        zoneMap: { setup: "foot", mid: "hip", peak: "hand", brace: "shoulder", foot: "knee" }
    },
    crunch_situp: {
        prop: "floor",
        poses: [
            { head: [-0.46, 0.42], neck: [-0.36, 0.46], shoulder: [-0.26, 0.46], elbow: [-0.32, 0.34], hand: [-0.44, 0.38], hip: [0.12, 0.48], knee: [0.34, 0.24], foot: [0.54, 0.55] },
            { head: [-0.18, 0.08], neck: [-0.14, 0.18], shoulder: [-0.10, 0.24], elbow: [-0.18, 0.16], hand: [-0.20, 0.06], hip: [0.12, 0.48], knee: [0.34, 0.24], foot: [0.54, 0.55] }
        ],
        arrows: [
            { from: [-0.44, 0.36], to: [-0.18, 0.08], label: "Curl ribs to pelvis", bi: true }
        ],
        defaultCues: [
            "Plant feet flat and rest fingertips lightly by temples without pulling neck.",
            "Exhale to curl upper ribs toward pelvis rather than swinging hips.",
            "Lower back under tension before starting the next rep."
        ],
        zoneMap: { setup: "foot", mid: "hip", peak: "shoulder", brace: "head", foot: "knee" }
    },
    inverted_row: {
        prop: "overhead_bar",
        poses: [
            { head: [-0.26, -0.02], neck: [-0.16, 0.06], shoulder: [-0.08, 0.12], elbow: [-0.08, -0.10], hand: [-0.08, -0.32], hip: [0.22, 0.32], knee: [0.42, 0.44], foot: [0.62, 0.56] },
            { head: [-0.28, -0.22], neck: [-0.18, -0.14], shoulder: [-0.08, -0.08], elbow: [0.06, -0.04], hand: [-0.08, -0.32], hip: [0.24, 0.18], knee: [0.44, 0.36], foot: [0.62, 0.56] }
        ],
        arrows: [
            { from: [-0.24, 0.12], to: [-0.24, -0.14], label: "Chest to bar", bi: true }
        ],
        defaultCues: [
            "Brace glutes and abs so heels, hips, and shoulders form one plank.",
            "Pull lower chest smoothly toward the bar with elbows tight.",
            "Lower under control to full arm hang without sagging."
        ],
        zoneMap: { setup: "foot", mid: "elbow", peak: "shoulder", brace: "hip", foot: "hand" }
    },
    pistol_squat: {
        prop: "floor",
        poses: [
            { head: [-0.02, -0.48], neck: [-0.02, -0.36], shoulder: [-0.02, -0.26], elbow: [-0.20, -0.24], hand: [-0.36, -0.24], hip: [0.00, 0.10], knee: [-0.04, 0.34], foot: [0.00, 0.56], kneeBack: [-0.16, 0.30], footBack: [-0.32, 0.44] },
            { head: [0.04, -0.12], neck: [0.06, 0.00], shoulder: [0.08, 0.08], elbow: [-0.12, 0.08], hand: [-0.32, 0.08], hip: [0.16, 0.38], knee: [-0.08, 0.32], foot: [0.00, 0.56], kneeBack: [-0.12, 0.36], footBack: [-0.42, 0.38] }
        ],
        arrows: [
            { from: [0.24, 0.10], to: [0.24, 0.38], label: "Controlled single-leg descent", bi: true }
        ],
        defaultCues: [
            "Keep stance heel planted and extend free leg straight ahead.",
            "Reach arms forward for counterbalance while descending deep.",
            "Drive through midfoot cleanly without knee caving inward."
        ],
        zoneMap: { setup: "foot", mid: "knee", peak: "hip", brace: "hand", foot: "shoulder" }
    },
    handstand_pushup: {
        prop: "floor",
        poses: [
            { head: [-0.02, 0.30], neck: [-0.02, 0.22], shoulder: [-0.02, 0.14], elbow: [-0.02, 0.34], hand: [-0.02, 0.55], hip: [0.00, -0.14], knee: [0.02, -0.34], foot: [0.04, -0.52] },
            { head: [-0.02, 0.44], neck: [-0.02, 0.34], shoulder: [-0.02, 0.26], elbow: [0.12, 0.40], hand: [-0.02, 0.55], hip: [0.02, -0.02], knee: [0.04, -0.22], foot: [0.06, -0.40] }
        ],
        arrows: [
            { from: [-0.18, 0.14], to: [-0.18, 0.40], label: "Vertical press path", bi: true }
        ],
        defaultCues: [
            "Press palms firmly into floor and stack hips cleanly above wrists.",
            "Lower crown smoothly forward of hands with tucked elbows.",
            "Push overhead cleanly to active shoulder lockout."
        ],
        zoneMap: { setup: "hand", mid: "elbow", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    l_sit: {
        prop: "dip_bars",
        poses: [
            { head: [-0.02, -0.44], neck: [-0.04, -0.32], shoulder: [-0.04, -0.22], elbow: [-0.04, -0.04], hand: [-0.04, 0.14], hip: [-0.02, 0.14], knee: [-0.14, 0.28], foot: [0.04, 0.40] },
            { head: [0.00, -0.44], neck: [-0.02, -0.32], shoulder: [-0.04, -0.22], elbow: [-0.04, -0.04], hand: [-0.04, 0.14], hip: [-0.04, 0.14], knee: [-0.28, 0.14], foot: [-0.52, 0.14] }
        ],
        arrows: [
            { from: [-0.14, 0.32], to: [-0.50, 0.14], label: "Lock straight L-hold", bi: true }
        ],
        defaultCues: [
            "Push straight down through bars to keep shoulders depressed away from ears.",
            "Compress hip flexors and abs to lift straight knees and toes horizontally.",
            "Hold steady breath with locked elbows and pointed toes."
        ],
        zoneMap: { setup: "hand", mid: "shoulder", peak: "hip", brace: "knee", foot: "foot" }
    },
    one_arm_dumbbell_row: {
        prop: "bench_line",
        poses: [
            { head: [-0.34, -0.02], neck: [-0.24, 0.02], shoulder: [-0.16, 0.04], elbow: [-0.16, 0.24], hand: [-0.16, 0.42], elbowR: [-0.22, 0.14], handR: [-0.22, 0.26], hip: [0.18, 0.06], knee: [0.18, 0.26], foot: [0.36, 0.26], kneeBack: [0.10, 0.34], footBack: [0.06, 0.56], propA: [-0.16, 0.42], propB: [-0.16, 0.36] },
            { head: [-0.34, -0.02], neck: [-0.24, 0.02], shoulder: [-0.16, 0.04], elbow: [0.04, -0.08], hand: [-0.02, 0.12], elbowR: [-0.22, 0.14], handR: [-0.22, 0.26], hip: [0.18, 0.06], knee: [0.18, 0.26], foot: [0.36, 0.26], kneeBack: [0.10, 0.34], footBack: [0.06, 0.56], propA: [-0.02, 0.12], propB: [-0.02, 0.06] }
        ],
        arrows: [
            { from: [-0.16, 0.42], to: [-0.02, 0.10], label: "Row dumbbell to hip", bi: true }
        ],
        defaultCues: [
            "Brace opposite knee and hand firmly on the flat bench with a neutral spine.",
            "Drive the working elbow smoothly back toward your hip, keeping shoulders square.",
            "Lower the dumbbell under full control to a deep lat stretch without twisting."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    barbell_squat: {
        prop: "floor_bar",
        poses: [
            { head: [0.02, -0.48], neck: [0.01, -0.36], shoulder: [0.0, -0.28], elbow: [-0.08, -0.14], hand: [-0.04, -0.29], hip: [-0.02, 0.08], knee: [0.04, 0.34], foot: [0.05, 0.56], propA: [-0.04, -0.30], propB: [-0.04, -0.38] },
            { head: [-0.06, -0.14], neck: [-0.10, -0.02], shoulder: [-0.12, 0.05], elbow: [-0.20, 0.18], hand: [-0.14, 0.04], hip: [-0.24, 0.30], knee: [0.16, 0.31], foot: [0.05, 0.56], propA: [-0.14, 0.03], propB: [-0.14, -0.05] }
        ],
        arrows: [
            { from: [-0.36, 0.04], to: [-0.36, 0.32], label: "Balanced vertical bar path", bi: true }
        ],
        defaultCues: [
            "Seat the barbell securely across upper traps, pull elbows under bar, and brace 360 degrees.",
            "Sit hips down and back keeping bar balanced over midfoot to parallel or deeper.",
            "Drive forcefully through full feet back to upright hip and knee lockout."
        ],
        zoneMap: { setup: "shoulder", mid: "hip", peak: "knee", brace: "hand", foot: "foot" }
    },
    goblet_squat: {
        prop: "floor",
        poses: [
            { head: [0.02, -0.48], neck: [0.01, -0.36], shoulder: [0.0, -0.26], elbow: [-0.10, -0.08], hand: [-0.16, -0.20], hip: [-0.02, 0.08], knee: [0.04, 0.34], foot: [0.05, 0.56], propA: [-0.16, -0.20], propB: [-0.16, -0.28] },
            { head: [-0.02, -0.14], neck: [-0.04, -0.02], shoulder: [-0.06, 0.06], elbow: [-0.14, 0.24], hand: [-0.20, 0.10], hip: [-0.20, 0.30], knee: [0.16, 0.31], foot: [0.05, 0.56], propA: [-0.20, 0.10], propB: [-0.20, 0.02] }
        ],
        arrows: [
            { from: [-0.34, 0.04], to: [-0.34, 0.32], label: "Tall torso, deep squat", bi: true }
        ],
        defaultCues: [
            "Cup the dumbbell vertically tight against your upper chest with elbows tucked down.",
            "Descend smoothly between knees while keeping chest tall and heels flat.",
            "Drive up symmetrically through midfoot to full standing lockout."
        ],
        zoneMap: { setup: "hand", mid: "hip", peak: "knee", brace: "shoulder", foot: "foot" }
    },
    dumbbell_bench_press: {
        prop: "bench_bar",
        benchY: 0.25,
        poses: [
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.24, -0.02], hand: [-0.24, -0.26], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.24, -0.26], propB: [-0.24, -0.34] },
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.19, 0.31], hand: [-0.23, 0.11], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.23, 0.11], propB: [-0.23, 0.03] }
        ],
        arrows: [
            { from: [-0.34, -0.24], to: [-0.34, 0.10], label: "Controlled arc press", bi: true }
        ],
        defaultCues: [
            "Pin shoulder blades onto the bench and angle dumbbells slightly inward ~20 degrees.",
            "Lower both dumbbells cleanly toward outer chest with forearms vertical.",
            "Press smoothly up and slightly inward without clanking weights at lockout."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    dumbbell_shoulder_press: {
        prop: "floor",
        poses: [
            { head: [-0.02, -0.46], neck: [-0.02, -0.34], shoulder: [-0.02, -0.24], elbow: [0.10, -0.08], hand: [0.06, -0.24], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.06, -0.24], propB: [0.06, -0.30] },
            { head: [0.02, -0.46], neck: [0.01, -0.34], shoulder: [0.0, -0.24], elbow: [0.0, -0.42], hand: [0.0, -0.58], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.0, -0.58], propB: [0.0, -0.64] }
        ],
        arrows: [
            { from: [0.16, -0.22], to: [0.16, -0.58], label: "Overhead press arc", bi: true }
        ],
        defaultCues: [
            "Brace abs and glutes with dumbbells held at shoulder level, elbows slightly forward.",
            "Press both dumbbells smoothly overhead in a clean vertical arc.",
            "Lower under control back to ear/shoulder level without flaring ribs."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    barbell_curl: {
        prop: "floor_bar",
        poses: [
            { head: [0.0, -0.48], neck: [0.0, -0.36], shoulder: [0.0, -0.26], elbow: [0.0, -0.02], hand: [0.04, 0.20], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.04, 0.20], propB: [0.04, 0.14] },
            { head: [0.0, -0.48], neck: [0.0, -0.36], shoulder: [0.0, -0.26], elbow: [0.02, -0.02], hand: [0.14, -0.22], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.14, -0.22], propB: [0.14, -0.28] }
        ],
        arrows: [
            { from: [0.10, 0.18], to: [0.20, -0.20], label: "Strict underhand curl", bi: true }
        ],
        defaultCues: [
            "Grip barbell shoulder-width with palms fully supinated and elbows pinned beside ribs.",
            "Curl the bar smoothly toward upper chest without leaning back or swinging.",
            "Lower slowly to straight-arm extension while maintaining bicep tension."
        ],
        zoneMap: { setup: "elbow", mid: "hand", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    dumbbell_row_bent: {
        prop: "floor",
        poses: [
            { head: [0.24, -0.18], neck: [0.14, -0.12], shoulder: [0.08, -0.08], elbow: [0.08, 0.14], hand: [0.08, 0.32], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [0.08, 0.32], propB: [0.08, 0.26] },
            { head: [0.24, -0.18], neck: [0.14, -0.12], shoulder: [0.08, -0.08], elbow: [-0.10, -0.04], hand: [-0.02, 0.08], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [-0.02, 0.08], propB: [-0.02, 0.02] }
        ],
        arrows: [
            { from: [0.14, 0.32], to: [-0.02, 0.08], label: "Neutral-grip row", bi: true }
        ],
        defaultCues: [
            "Hinge hips back with flat neutral spine and hold dumbbells with neutral palms.",
            "Pull both elbows smoothly back toward hips and squeeze shoulder blades together.",
            "Lower dumbbells steadily without rounding the back."
        ],
        zoneMap: { setup: "hip", mid: "elbow", peak: "hand", brace: "shoulder", foot: "foot" }
    },
    rear_delt_fly: {
        prop: "floor",
        poses: [
            { head: [0.26, -0.14], neck: [0.16, -0.10], shoulder: [0.10, -0.06], elbow: [0.10, 0.14], hand: [0.10, 0.32], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [0.10, 0.32], propB: [0.10, 0.26] },
            { head: [0.26, -0.14], neck: [0.16, -0.10], shoulder: [0.10, -0.06], elbow: [-0.12, -0.10], hand: [-0.28, -0.08], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [-0.28, -0.08], propB: [-0.28, -0.14] }
        ],
        arrows: [
            { from: [0.10, 0.32], to: [-0.28, -0.08], label: "Wide rear-delt arc", bi: true }
        ],
        defaultCues: [
            "Hinge torso forward to near-parallel with soft elbows and braced core.",
            "Sweep dumbbells wide out to the sides leading with rear delts, not traps.",
            "Pause briefly at shoulder height and lower under strict control."
        ],
        zoneMap: { setup: "hip", mid: "shoulder", peak: "hand", brace: "elbow", foot: "foot" }
    },
    overhead_tricep_extension: {
        prop: "floor",
        poses: [
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [-0.02, -0.48], hand: [0.14, -0.34], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.14, -0.34], propB: [0.14, -0.28] },
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [-0.02, -0.48], hand: [-0.02, -0.64], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [-0.02, -0.64], propB: [-0.02, -0.70] }
        ],
        arrows: [
            { from: [0.14, -0.34], to: [-0.02, -0.64], label: "Overhead elbow lockout", bi: true }
        ],
        defaultCues: [
            "Brace ribs down and keep upper arms locked tall beside your ears.",
            "Lower the weight cleanly behind your head for a full long-head triceps stretch.",
            "Extend forearms straight overhead without letting elbows flare wide."
        ],
        zoneMap: { setup: "elbow", mid: "hand", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    tricep_kickback: {
        prop: "floor",
        poses: [
            { head: [0.26, -0.14], neck: [0.16, -0.10], shoulder: [0.10, -0.06], elbow: [-0.10, -0.06], hand: [-0.10, 0.18], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [-0.10, 0.18], propB: [-0.10, 0.12] },
            { head: [0.26, -0.14], neck: [0.16, -0.10], shoulder: [0.10, -0.06], elbow: [-0.10, -0.06], hand: [-0.34, -0.06], hip: [-0.22, 0.06], knee: [-0.04, 0.32], foot: [0.02, 0.56], propA: [-0.34, -0.06], propB: [-0.34, -0.12] }
        ],
        arrows: [
            { from: [-0.10, 0.18], to: [-0.34, -0.06], label: "Pin upper arm, extend back", bi: true }
        ],
        defaultCues: [
            "Hinge torso forward and pin upper arms tightly parallel to your ribs.",
            "Extend forearms straight back until arms lock out fully behind hips.",
            "Squeeze triceps briefly at peak and lower without dropping elbows."
        ],
        zoneMap: { setup: "elbow", mid: "hand", peak: "shoulder", brace: "hip", foot: "foot" }
    },
    front_raise: {
        prop: "floor",
        poses: [
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [0.04, -0.02], hand: [0.08, 0.16], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.08, 0.16], propB: [0.08, 0.10] },
            { head: [0.0, -0.46], neck: [0.0, -0.34], shoulder: [0.0, -0.24], elbow: [0.22, -0.24], hand: [0.42, -0.24], hip: [-0.02, 0.10], knee: [0.0, 0.34], foot: [0.02, 0.56], propA: [0.42, -0.24], propB: [0.42, -0.30] }
        ],
        arrows: [
            { from: [0.10, 0.14], to: [0.42, -0.24], label: "Raise straight to eye level", bi: true }
        ],
        defaultCues: [
            "Stand tall with braced core and hold dumbbells in front of thighs.",
            "Raise arms straight forward to shoulder height with soft elbows.",
            "Lower smoothly under tension without leaning back."
        ],
        zoneMap: { setup: "shoulder", mid: "elbow", peak: "hand", brace: "hip", foot: "foot" }
    },
    dumbbell_pullover: {
        prop: "bench_bar",
        benchY: 0.25,
        poses: [
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.24, -0.02], hand: [-0.24, -0.24], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.24, -0.24], propB: [-0.24, -0.32] },
            { head: [-0.46, 0.14], neck: [-0.36, 0.21], shoulder: [-0.26, 0.21], elbow: [-0.48, 0.14], hand: [-0.66, 0.18], hip: [0.14, 0.22], knee: [0.42, 0.24], foot: [0.46, 0.56], propA: [-0.66, 0.18], propB: [-0.72, 0.18] }
        ],
        arrows: [
            { from: [-0.24, -0.24], to: [-0.64, 0.16], label: "Long lat/chest arc", bi: true }
        ],
        defaultCues: [
            "Lie stable on the flat bench and cup one dumbbell securely above your chest.",
            "Keep a soft fixed elbow bend as you arc the weight back past your head.",
            "Pull back cleanly over chest by engaging lats and pectorals without flaring ribs."
        ],
        zoneMap: { setup: "shoulder", mid: "hand", peak: "elbow", brace: "hip", foot: "foot" }
    }
};

// Register cue & zone metadata for the 48 expanded specialist 3D archetypes
(function _registerExpandedArchetypes() {
    var specs = {
        incline_barbell_press: ["incline_press", ["Set bench at 30-45 degrees and retract shoulder blades firmly.", "Lower barbell with control toward the upper chest / collarbone.", "Press upward smoothly to vertical lockout without flaring elbows."]],
        decline_bench_press: ["bench_press", ["Lock ankles firmly under decline pads and plant upper back flat.", "Lower bar cleanly toward lower chest with elbows angled ~45 degrees.", "Press steadily upward over lower sternum to lockout."]],
        cable_crossover: ["chest_fly", ["Step slightly forward into staggered stance with soft fixed elbows.", "Sweep handles smoothly across midline squeezing pectorals together.", "Return slowly under tension until a full chest stretch is felt."]],
        pec_deck_fly: ["chest_fly", ["Seat back flat with elbows aligned near mid-chest height.", "Bring lever pads smoothly together by squeezing pectorals.", "Control the eccentric opening without shrugging shoulders."]],
        cable_chest_press: ["bench_press", ["Adopt an athletic staggered stance with ribs braced down.", "Press both cable handles straight forward to clean extension.", "Control the return back beside outer chest."]],
        floor_press: ["bench_press", ["Lie flat on the floor with shoulder blades tucked and knees bent.", "Lower bar smoothly until triceps gently touch the floor.", "Drive straight upward to crisp lockout without bouncing elbows."]],
        straight_arm_pulldown: ["lat_pulldown", ["Hinge slightly at the hips with core braced and soft locked elbows.", "Sweep bar smoothly down in a wide arc toward upper thighs using lats.", "Control the upward stretch without shrugging the shoulders."]],
        chest_supported_row: ["row_bent", ["Lie prone with chest firmly anchored against the incline pad.", "Drive elbows back toward hips squeezing shoulder blades cleanly.", "Lower weights smoothly to full arm hang without lifting chest."]],
        back_extension: ["hinge_rdl", ["Anchor thighs cleanly on the pad with spine neutral and glutes braced.", "Hinge forward under control at the hips without rounding lower back.", "Extend smoothly back to a straight line squeezing glutes and spinal erectors."]],
        upright_row: ["lateral_raise", ["Grip bar just inside shoulder width with tall posture and braced core.", "Lead smoothly upward with elbows toward collarbone height.", "Lower under control without jerking torso backward."]],
        seated_dumbbell_press: ["dumbbell_shoulder_press", ["Sit upright against the backrest with feet planted and ribs stacked.", "Press dumbbells smoothly overhead in a clean vertical arc.", "Lower under control back to ear/shoulder level."]],
        landmine_press: ["overhead_press", ["Adopt a braced staggered stance holding the sleeve tight at shoulder level.", "Press diagonally forward and upward into full serratus reach.", "Lower steadily back toward front deltoid without leaning back."]],
        external_rotation: ["face_pull", ["Pin working elbow tightly at 90 degrees against the ribcage.", "Rotate forearm smoothly outward away from midline using rotator cuff.", "Return slowly across abdomen without letting elbow drift."]],
        neck_resistance: ["shrug", ["Sit tall with shoulders relaxed down away from ears.", "Move head smoothly through controlled flexion and extension.", "Avoid abrupt jerks; maintain steady isometric control."]],
        hammer_curl: ["bicep_curl", ["Hold dumbbells with neutral thumbs-up palms and elbows pinned.", "Curl smoothly toward shoulders targeting brachialis and forearms.", "Lower slowly to straight extension without body sway."]],
        preacher_curl: ["bicep_curl", ["Seat upper arms firmly flat against the angled preacher pad.", "Curl weight cleanly up without lifting elbows off the pad.", "Lower slowly toward full stretch maintaining constant biceps tension."]],
        cable_bicep_curl: ["bicep_curl", ["Stand tall facing low pulley with elbows tucked beside ribs.", "Curl handle smoothly upward keeping constant cable tension.", "Lower slowly to full arm extension without leaning back."]],
        wrist_curl: ["bicep_curl", ["Rest forearms solidly across thighs or bench with wrists free past edge.", "Lower weight smoothly into fingers then curl wrists upward.", "Pause briefly at peak forearm contraction before lowering."]],
        leg_press: ["squat", ["Keep lower back and hips glued flat against the sled seat pad.", "Lower footplate smoothly until knees reach deep controlled flexion.", "Drive evenly through midfoot to near-lockout without snapping knees."]],
        leg_extension: ["squat", ["Align knee joints cleanly with machine pivot and grip side handles.", "Extend shins smoothly upward to full quadriceps contraction.", "Pause briefly at top before lowering under strict control."]],
        lying_leg_curl: ["leg_curl_nordic", ["Lie prone keeping hips pressed gently into the bench pad.", "Curl heels smoothly up toward glutes squeezing hamstrings.", "Lower slowly to near-extension without lifting hips."]],
        ball_leg_curl: ["leg_curl_nordic", ["Lie supine on the mat with arms flat at sides and heels resting atop the stability ball.", "Bridge hips up and curl heels smoothly toward glutes by rolling the ball inward.", "Extend legs back under control while keeping hips elevated and core braced."]],
        seated_leg_curl: ["leg_curl_nordic", ["Lock thigh pad securely above knees with torso upright.", "Pull ankle roller smoothly back and under the seat via hamstrings.", "Control the return back to extended starting position."]],
        front_squat: ["barbell_squat", ["Rack bar firmly across anterior deltoids with elbows driven high.", "Squat straight down between heels maintaining an upright chest.", "Drive powerfully through full foot keeping elbows tall."]],
        good_morning: ["hinge_rdl", ["Seat barbell solidly across upper traps with knees softly unlocked.", "Push hips far back hinging torso smoothly toward parallel.", "Drive hips forward via hamstrings and glutes to stand tall."]],
        glute_kickback: ["hip_thrust", ["Brace core on hands and knees with a flat neutral lower back.", "Drive working heel smoothly back and upward squeezing the glute.", "Return knee under control without arching the lumbar spine."]],
        seated_calf_raise: ["calf_raise", ["Place balls of feet on block edge with knees bent 90 degrees.", "Lower heels smoothly into a full soleus stretch.", "Press ankles high to peak contraction and pause briefly."]],
        hip_abduction_adduction: ["squat", ["Sit upright with lower back supported against the backrest.", "Drive thighs smoothly through full hip range under strict control.", "Pause briefly at peak contraction without using momentum."]],
        step_up: ["split_squat", ["Plant working foot completely flat atop the box with chest tall.", "Drive smoothly upward through the top leg without pushing off rear toes.", "Lower back to the floor slowly with knee tracking cleanly."]],
        olympic_clean: ["deadlift", ["Set flat back over midfoot and drive smoothly off the floor.", "Extend hips, knees, and traps explosively then whip elbows under bar.", "Receive bar solidly on anterior deltoids in an athletic quarter squat."]],
        olympic_snatch: ["deadlift", ["Take a wide balanced hook grip with lats tight over the bar.", "Drive forcefully through legs into explosive triple extension.", "Drop crisply beneath the bar locking arms straight overhead."]],
        farmers_walk: ["shrug", ["Stand tall with shoulders packed back and core braced 360 degrees.", "Walk with brisk controlled steps keeping weights steady beside thighs.", "Maintain level hips and upright posture throughout every stride."]],
        sled_push_drag: ["cardio_run_cycle", ["Lean smoothly forward ~45 degrees with arms braced and spine neutral.", "Drive powerfully through the balls of feet with full hip extension.", "Keep steady rhythmic strides without rounding the lower back."]],
        cable_crunch: ["crunch_situp", ["Kneel facing high cable holding rope firmly beside temples.", "Flex thoracic spine smoothly downward crunching ribs toward pelvis.", "Control the upward stretch without sitting hips back onto heels."]],
        lying_leg_raise: ["leg_raise_dragon", ["Press lower back gently into the mat with palms resting beside hips.", "Lift straight legs smoothly toward vertical using lower abdominals.", "Lower legs slowly under control without letting lumbar arch."]],
        bicycle_crunch: ["crunch_situp", ["Brace core with hands lightly behind ears and shoulder blades lifted.", "Rotate ribcage smoothly driving opposite elbow toward tucked knee.", "Alternate legs with steady control instead of rushing."]],
        side_plank: ["plank_hold", ["Stack elbow squarely beneath shoulder with hips and ankles aligned.", "Lift waist cleanly off the floor engaging lateral obliques.", "Hold steady straight alignment without letting hips roll forward."]],
        dead_bug_bird_dog: ["plank_hold", ["Keep lower back pressed flat against the mat with ribs down.", "Extend opposite arm and leg smoothly while keeping pelvis level.", "Return to center under breath control before switching sides."]],
        russian_twist: ["woodchopper", ["Lean torso back slightly with braced core and chest proud.", "Rotate ribcage smoothly side to side tapping weight lightly across hips.", "Keep hips steady and drive rotation cleanly through obliques."]],
        side_bend: ["woodchopper", ["Stand tall with feet hip-width apart and core lightly braced.", "Bend torso cleanly sideways without twisting or leaning forward.", "Contract opposite obliques smoothly to return upright."]],
        stationary_bike: ["cardio_run_cycle", ["Adjust saddle so knee retains a soft bend at bottom of pedal stroke.", "Keep shoulders relaxed and maintain smooth circular cadence.", "Drive evenly through midfoot while keeping torso stable."]],
        box_jump: ["squat", ["Load hips back with swinging arms into an athletic quarter squat.", "Explode upward tucking knees cleanly to land softly atop the box.", "Stand tall at the top and step down carefully between reps."]],
        burpee_climber: ["pushup", ["Stack shoulders directly over hands in a rigid high-plank position.", "Drive alternating knees briskly beneath chest keeping hips low.", "Maintain steady breathing and tight abdominal brace."]],
        jump_rope: ["calf_raise", ["Keep elbows tucked beside ribs and turn rope smoothly from wrists.", "Rebound softly on the balls of feet with light ankle springs.", "Maintain tall upright posture and relaxed shoulders."]],
        med_ball_slam: ["kettlebell_swing", ["Reach medicine ball high overhead extending tall through ribs.", "Brace core and slam ball powerfully straight down into the floor.", "Hinge cleanly at hips to absorb follow-through and catch."]],
        foam_roll_smr: ["mobility_stretch", ["Support bodyweight evenly through hands while resting target muscle on roller.", "Roll slowly along muscle belly pausing gently on tender trigger points.", "Breathe calmly and avoid rolling directly across bony joints."]],
        stretch_upper_body: ["mobility_stretch", ["Stand tall with relaxed neck and neutral ribcage alignment.", "Open arms smoothly into a gentle, pain-free chest and shoulder stretch.", "Breathe slowly while holding peak mobility without bouncing."]],
        stretch_hamstring_fold: ["mobility_stretch", ["Sit tall on floor with legs extended and toes relaxed upward.", "Hinge smoothly forward from the hips keeping spine long.", "Hold a comfortable hamstring stretch while breathing calmly."]],
        stretch_floor_spine: ["mobility_stretch", ["Anchor hands forward on mat and sink hips softly back toward heels.", "Allow thoracic spine and lats to lengthen smoothly on each exhale.", "Move gently without forcing end-range joint tension."]],
        band_pull_apart: ["rear_delt_fly", ["Stand tall gripping the band shoulder-width apart with arms straight at chest height.", "Pull hands wide horizontally squeezing shoulder blades smoothly together.", "Control the band slowly back to center without shrugging traps."]],
        support_leg_raise: ["l_sit", ["Lock elbows straight pressing shoulders down strongly into the parallel bars.", "Lift straight legs cleanly upward above hip height via lower abdominals.", "Lower slowly to vertical hang without swinging the torso."]],
        pike_pushup: ["handstand_pushup", ["Form a high inverted V with hips stacked high and hands shoulder-width apart.", "Bend elbows back at 45 degrees dipping head forward ahead of palms.", "Press explosively back up locking arms into overhead pike alignment."]],
        plank_pull_through: ["plank_hold", ["Hold a wide-foot rigid high plank resisting any hip rotation.", "Reach underneath with the opposite hand to drag the dumbbell cleanly across.", "Replant the hand squarely under the shoulder before alternating sides."]],
        hollow_body_hold: ["lying_leg_raise", ["Press lower back flat into the mat curling ribs down toward pelvis.", "Extend straight arms overhead and hover locked legs just above the floor.", "Hold full-body tension steadily without letting the lumbar spine arch."]],
        suitcase_carry: ["farmers_walk", ["Hold one heavy dumbbell at your side keeping shoulders and hips strictly level.", "Brace obliques on the opposite side to prevent leaning toward the weight.", "Walk with brisk controlled steps maintaining tall upright posture."]],
        glute_bridge: ["hip_thrust", ["Lie supine on the mat with heels planted near glutes and ribs down.", "Drive through heels lifting hips until knees, hips, and shoulders align.", "Squeeze glutes cleanly at top without hyperextending the lower back."]],
        bird_dog: ["glute_kickback", ["Begin on hands and knees with neutral flat spine and braced core.", "Extend opposite arm forward and opposite leg straight back simultaneously.", "Return smoothly to quadruped under control without twisting hips."]],
        prone_superman: ["back_extension", ["Lie face-down on the mat with arms reached overhead and legs straight.", "Lift chest, arms, and thighs smoothly off the mat squeezing glutes and back.", "Pause briefly at peak extension before lowering gently."]],
        standing_hip_abduction: ["hip_abduction_adduction", ["Stand tall balancing smoothly over a softly stacked support leg.", "Sweep the working leg laterally/sagittally without tilting the pelvis.", "Return steadily to midline keeping trunk quiet and upright."]],
        standing_calf_wall_stretch: ["calf_raise", ["Brace both palms squarely on the wall in a staggered forward lunge.", "Keep rear heel pressed flat into the floor with rear knee locked straight.", "Lean hips smoothly forward feeling a calm gastrocnemius stretch."]],
        stretch_supine_floor: ["stretch_floor_spine", ["Lie flat on your back relaxing head and tailbone onto the mat.", "Draw one leg cleanly upward supporting behind the thigh without rounding hips.", "Breathe calmly into the stretch without bouncing."]],
        stretch_prone_quad: ["stretch_floor_spine", ["Lie flat face-down resting forehead calmly against the supporting forearm.", "Draw heel gently toward glutes keeping knees aligned side by side.", "Press hips softly into the mat while breathing slowly."]],
        stretch_seated_hip: ["stretch_floor_spine", ["Sit tall with hands lightly braced behind hips and both knees bent 90 degrees.", "Rotate knees smoothly side to side through hip internal and external rotation.", "Pause softly at each end range without forcing lower-back twist."]],
        foam_roll_back_quad: ["foam_roll_smr", ["Position target upper back or anterior thigh squarely atop the foam roller.", "Roll slowly with controlled breathing pausing briefly on tight spots.", "Keep core lightly engaged avoiding direct pressure on bony joints."]],
        reverse_pec_deck: ["pec_deck_fly", ["Sit upright with chest braced squarely against the pad and shoulders down.", "Sweep straight arms smoothly backward squeezing rear deltoids.", "Control handles slowly forward without letting shoulders roll."]],
        dragon_flag: ["leg_raise_dragon", ["Grip bench edge firmly behind your head anchoring only upper shoulders.", "Lower a rigid straight body slowly from vertical toward horizontal hover.", "Drive through core bracing smoothly back upward without piking at hips."]],
        bench_dip: ["dip", ["Grip bench front edge beside hips with chest tall and shoulders packed back.", "Bend elbows straight backward lowering hips cleanly alongside the bench.", "Press cleanly back to full elbow extension squeezing triceps."]],
        single_leg_rdl: ["hinge_rdl", ["Stand tall on the working leg with knee softly unlocked and core braced.", "Push hips far back lowering dumbbell smoothly as rear leg extends level.", "Drive hips forward via hamstrings and glutes back to upright."]],
        med_ball_chest_pass: ["med_ball_slam", ["Hold medicine ball tight at sternum with elbows slightly tucked in an athletic stance.", "Drive chest and arms explosively straight forward extending through wrists.", "Control follow-through smoothly maintaining balanced athletic posture."]],
        incline_dumbbell_curl: ["bicep_curl", ["Lean back against the incline bench letting arms hang straight behind torso.", "Curl dumbbells smoothly upward keeping upper arms pinned vertically.", "Lower slowly into full long-head stretch between reps."]],
        cossack_squat: ["split_squat", ["Stand in a wide lateral stance with chest tall and hips level.", "Shift smoothly sideways bending one knee deep while opposite toes turn upward.", "Drive powerfully back through midfoot to alternate sides cleanly."]],
        dumbbell_dead_bug: ["dead_bug_bird_dog", ["Press lower back flat into the mat holding dumbbells straight over shoulders with knees at 90 degrees.", "Lower opposite dumbbell overhead and extend opposite leg low while keeping ribs locked down.", "Return smoothly to center under breath control before alternating sides."]],
        dumbbell_rdl: ["hinge_rdl", ["Hold dumbbells close in front of thighs with softly unlocked knees and neutral spine.", "Push hips straight back lowering dumbbells smoothly along shins until hamstrings stretch.", "Drive hips forward squeezing glutes cleanly back to tall standing posture."]],
        bulgarian_split_squat: ["split_squat", ["Rest rear instep comfortably atop the bench behind you holding dumbbells at your sides.", "Drop hips vertically until front thigh nears parallel with front knee tracking over toes.", "Drive evenly through front midfoot back to standing without collapsing the torso."]],
        single_leg_glute_bridge: ["glute_bridge", ["Plant one heel near glutes on the mat and extend the opposite leg straight upward.", "Drive strongly through the planted heel lifting hips to a clean shoulder-to-knee line.", "Pause squeezing the working glute at top before lowering smoothly without twisting hips."]],
        single_leg_calf_raise: ["calf_raise", ["Stand on one forefoot at the block edge holding a dumbbell on the working side.", "Lower the heel slowly below block level into a controlled single-leg calf stretch.", "Press high onto the ball of the foot pausing briefly at peak contraction."]],
        deficit_parallettes_pushup: ["pushup", ["Grip low parallettes firmly under shoulders locking ribs, glutes, and legs in a tight plank.", "Lower chest deeply between the handles below hand height with elbows angled ~40 degrees back.", "Drive evenly through both handles to crisp lockout without letting hips sag."]],
        band_leg_curl: ["lying_leg_curl", ["Lie face-down on the mat with the resistance band anchored securely behind both ankles.", "Keep hips pressed gently into the mat as you curl heels smoothly toward your glutes.", "Control the eccentric extension smoothly against band tension without lifting the pelvis."]],
        // Wave B — 33 Multi-Variant Specialist Archetypes (127..159)
        hip_adduction: ["hip_abduction_adduction", ["Sit upright with back braced against the pad and inner thighs resting on the wide-set pads.", "Squeeze thighs smoothly inward toward midline using inner-thigh adductors.", "Control the pads smoothly back outward without letting the weight stack slam."]],
        standing_hip_adduction: ["standing_hip_abduction", ["Stand tall balancing smoothly over the planted support leg with hips level.", "Sweep the working leg steadily inward across midline engaging the inner thigh.", "Return smoothly back outward under control without tilting the torso."]],
        internal_rotation: ["external_rotation", ["Stand sideways to the mid-height pulley pinning the near elbow tight to your ribs at 90 degrees.", "Rotate the forearm smoothly inward across the abdomen against cable tension.", "Control the return slowly outward without letting the shoulder roll forward."]],
        low_cable_crossover: ["cable_crossover", ["Stand staggered between low pulleys holding handles wide beside your hips with slight elbow bend.", "Sweep both arms upward and inward in a wide arc until hands meet at upper-chest height.", "Lower slowly back along the wide arc keeping shoulders packed down."]],
        cable_lift_low_to_high: ["woodchopper", ["Stand sideways to the low pulley gripping the handle with straight arms near the front hip.", "Rotate hips and ribcage smoothly lifting the handle diagonally up and across overhead.", "Control the diagonal descent steadily back toward the low anchor."]],
        pallof_press: ["woodchopper", ["Stand sideways to the mid pulley in a braced half-squat holding the handle centered at your sternum.", "Press both hands straight forward to crisp arm lockout resisting rotational cable pull.", "Hold briefly with ribs stacked squarely over pelvis before drawing hands back to chest."]],
        reverse_wrist_curl: ["wrist_curl", ["Sit leaning forward with forearms supported on thighs and palms facing downward.", "Extend wrists smoothly upward lifting knuckles toward forearms.", "Lower the bar slowly under control stretching the forearm extensors."]],
        tibialis_raise: ["calf_raise", ["Lean upper back and glutes gently against the rear wall with heels planted ahead.", "Pull toes and forefeet strongly upward toward shins squeezing the anterior tibialis.", "Lower forefeet slowly back toward the floor keeping knees straight."]],
        chinup_supinated: ["pullup_lat", ["Grip the bar shoulder-width with a supinated underhand grip (palms facing you).", "Drive elbows smoothly downward and forward pulling chest toward the bar.", "Lower under full control back to a straight-arm dead hang."]],
        supinated_inverted_row: ["inverted_row", ["Grip the low bar shoulder-width with a supinated underhand grip and rigid straight body.", "Pull sternum cleanly up toward the bar keeping elbows tucked beside ribs.", "Lower smoothly back to straight-arm hang keeping heels pinned and hips locked."]],
        supinated_band_pull_apart: ["band_pull_apart", ["Hold the band at chest height with a supinated palms-up grip and straight arms.", "Pull hands smoothly wide horizontally squeezing shoulder blades back and down.", "Return steadily to front center maintaining constant band tension."]],
        close_grip_bench_press: ["bench_press", ["Lie flat gripping the barbell shoulder-width with wrists stacked directly over elbows.", "Lower the bar smoothly to the lower chest keeping elbows tucked close to the torso.", "Press powerfully back to full triceps lockout maintaining shoulder blade retraction."]],
        close_grip_parallettes_pushup: ["deficit_parallettes_pushup", ["Grip narrow-set parallettes directly beneath shoulders in a rigid straight-line plank.", "Lower chest cleanly between handles keeping elbows tucked tight alongside ribs.", "Press straight back to full triceps lockout without flaring elbows or sagging hips."]],
        incline_pushup: ["pushup", ["Plant both hands firmly on the bench edge keeping ears, hips, and ankles in one straight line.", "Bend elbows smoothly at 45 degrees lowering chest cleanly toward the bench.", "Drive powerfully back to straight-arm plank keeping core braced."]],
        decline_pushup: ["pushup", ["Elevate toes securely atop the bench and plant palms flat on the floor beneath shoulders.", "Lower chest smoothly toward the floor maintaining a rigid trunk and neutral neck.", "Press cleanly back to full lockout targeting upper chest and front deltoids."]],
        reverse_curl: ["barbell_curl", ["Stand tall gripping the bar shoulder-width with a pronated overhand grip (palms down).", "Curl the bar smoothly upward keeping elbows pinned at your sides and wrists neutral.", "Lower steadily back to near-straight arms emphasizing brachioradialis and forearms."]],
        reverse_grip_pushdown: ["tricep_pushdown", ["Grip the high cable bar shoulder-width with a supinated underhand grip (palms up).", "Keep elbows pinned beside ribs and extend forearms smoothly downward to full lockout.", "Control the bar slowly back upward without letting elbows drift forward."]],
        sumo_deadlift: ["deadlift", ["Take a wide stance with toes angled outward, upright chest, and narrow grip inside the knees.", "Push knees wide and drive smoothly through the floor extending hips and knees together.", "Lock out tall squeezing glutes before hinging hips cleanly back down."]],
        trap_bar_deadlift: ["deadlift", ["Stand centered inside the hex bar gripping the neutral side handles with a proud flat back.", "Drive strongly through midfoot standing straight up with arms hanging vertically.", "Lower the trap bar smoothly under control keeping torso braced and balanced."]],
        reverse_lunge: ["split_squat", ["Stand tall holding dumbbells at your sides with chest proud and core braced.", "Step one foot smoothly backward lowering the rear knee gently toward the floor.", "Drive powerfully through the planted front foot to return tall to standing."]],
        walking_lunge: ["split_squat", ["Hold dumbbells comfortably at your sides stepping smoothly forward into a balanced lunge.", "Drop hips vertically until front thigh nears parallel with front knee over midfoot.", "Drive through the front heel stepping directly through into the opposite alternating lunge."]],
        overhead_squat: ["barbell_squat", ["Lock a wide snatch-grip barbell straight overhead stacked directly above midfoot.", "Sit hips down between knees keeping torso tall and active upward shoulder press.", "Drive steadily back to standing keeping arms locked vertical throughout."]],
        renegade_row: ["plank_pull_through", ["Hold a wide-foot rigid high plank gripping twin dumbbells stacked squarely beneath shoulders.", "Row one dumbbell smoothly up beside your hip while bracing hard against torso twist.", "Set the dumbbell down softly and alternate cleanly to the opposite arm."]],
        arnold_press: ["seated_dumbbell_press", ["Sit upright holding dumbbells in front of shoulders with supinated palms facing you.", "Sweep elbows wide while smoothly rotating palms 180 degrees forward as you press overhead.", "Reverse the rotation cleanly under control back to the front supinated start."]],
        cable_lateral_raise: ["lateral_raise", ["Stand sideways to the low pulley gripping the single handle with the far arm across thighs.", "Raise the straight arm smoothly outward in the scapular plane to shoulder height.", "Lower steadily back down keeping tension on the lateral deltoid."]],
        dumbbell_shrug: ["shrug", ["Stand tall holding twin dumbbells with neutral grips cleanly beside your outer thighs.", "Elevate shoulders straight up toward your ears squeezing upper traps at peak.", "Lower smoothly into full scapular depression without rolling shoulders."]],
        decline_dumbbell_press: ["decline_bench_press", ["Secure shins beneath the decline rollers lying flush on the bench holding twin dumbbells.", "Lower dumbbells smoothly beside lower chest with elbows angled ~45 degrees.", "Press upward converging dumbbells smoothly above the lower chest to lockout."]],
        dumbbell_floor_press: ["floor_press", ["Lie supine on the mat with knees bent holding dumbbells above chest with angled neutral grips.", "Lower upper arms smoothly until triceps rest softly on the mat.", "Press dumbbells cleanly back up to full lockout keeping shoulder blades anchored."]],
        rowing_ergometer: ["seated_cable_row", ["Start compressed at the catch with straight arms, vertical shins, and slight forward hip hinge.", "Drive powerfully with the legs first, then lean back smoothly pulling handle to lower ribs.", "Extend arms away first, hinge forward, and slide controlled back to the catch."]],
        foam_roll_prone_quad: ["foam_roll_back_quad", ["Support upper body on forearms in a prone plank with anterior thighs resting atop the roller.", "Roll slowly from hip crease down toward above the knees pausing gently on tight spots.", "Keep abdominals lightly braced avoiding lumbar sag or rolling over kneecaps."]],
        foam_roll_side_itb: ["foam_roll_back_quad", ["Lie on your side resting the outer thigh atop the roller with the top foot planted ahead for support.", "Roll smoothly along the lateral thigh from hip toward above the knee using the support arm and foot.", "Breathe calmly moderating pressure without rolling directly across the knee joint."]],
        light_walk: ["cardio_run_cycle", ["Stand tall with relaxed shoulders, neutral head, and steady upright posture.", "Stride smoothly from heel to toe with a natural comfortable cadence.", "Swing gently bent arms in balanced opposition keeping breathing calm and rhythmic."]],
        sled_backward_drag: ["sled_push_drag", ["Face the sled gripping both handles with straight arms and a slight backward athletic lean.", "Step smoothly backward driving through the balls of feet and extending knees strongly.", "Maintain constant tension on the sled keeping torso braced and hips seated back."]]
    };
    var keys = Object.keys(specs);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        var base = ARCHETYPES[specs[k][0]] || ARCHETYPES.squat;
        ARCHETYPES[k] = {
            prop: base.prop,
            poses: base.poses,
            arrows: base.arrows,
            defaultCues: specs[k][1],
            zoneMap: base.zoneMap
        };
    }
})();

var _archetypeCache = new Map();
var _ARCHETYPE_CACHE_MAX = 1024;

function resolveArchetypeKey(exerciseMeta) {
    var m = exerciseMeta || {};
    var priRaw = Array.isArray(m.primaryMuscles)
        ? m.primaryMuscles.join(" ")
        : (m.primaryMuscles || m.muscleGroup || "");
    var cacheKey = String(m.name || "") + "\x1f"
        + String(m.title || "") + "\x1f"
        + String(m.id || "") + "\x1f"
        + String(m.slug || "") + "\x1f"
        + String(m.category || "") + "\x1f"
        + String(m.equipment || "") + "\x1f"
        + String(priRaw);
    var cached = _archetypeCache.get(cacheKey);
    if (cached !== undefined) {
        _archetypeCache.delete(cacheKey);
        _archetypeCache.set(cacheKey, cached);
        return cached;
    }
    var res = _resolveArchetypeKeyUncached(m);
    if (_archetypeCache.size >= _ARCHETYPE_CACHE_MAX) {
        var oldestKey = _archetypeCache.keys().next().value;
        if (oldestKey !== undefined)
            _archetypeCache.delete(oldestKey);
    }
    _archetypeCache.set(cacheKey, res);
    return res;
}

function _resolveArchetypeKeyUncached(m) {
    var norm = function(v) {
        return String(v || "")
            .replace(/([a-z0-9])([A-Z])/g, "$1 $2")
            .toLowerCase()
            .replace(/[’']/g, "'")
            .replace(/[_/]+/g, " ")
            .replace(/\s+/g, " ")
            .trim();
    };
    var canonicalizeText = function(s) {
        return s
            .replace(/s'(?=\s|$)/g, "s")
            // Fold common gym equipment & exercise typos
            .replace(/\bdumbells?\b/g, "dumbbell")
            .replace(/\bdumbbells\b/g, "dumbbell")
            .replace(/\bbarbels?\b/g, "barbell")
            .replace(/\bbarbells\b/g, "barbell")
            .replace(/\bkettlebels?\b/g, "kettlebell")
            .replace(/\bkettlebells\b/g, "kettlebell")
            .replace(/\bparallet?tes?\b/g, "parallettes")
            .replace(/\bmed\s+ball\b/g, "medicine ball")
            .replace(/\bbicepts?\b/g, "bicep")
            .replace(/\btricepts?\b/g, "tricep")
            // Fold spaced, hyphenated, and unspaced compound exercise spellings
            .replace(/\bdead\s*-?\s*bugs?\b|\bdeadbugs?\b/g, "dead bug")
            .replace(/\bdead\s*-?\s*hangs?\b|\bdeadhangs?\b/g, "dead hang")
            .replace(/\bbird\s*-?\s*dogs?\b|\bbirddogs?\b/g, "bird dog")
            .replace(/\bside\s*-?\s*planks?\b|\bsideplanks?\b/g, "side plank")
            .replace(/\bside\s*-?\s*bends?\b|\bsidebends?\b/g, "side bend")
            .replace(/\bhollow\s*-?\s*body\b|\bhollowbody\b/g, "hollow body")
            .replace(/\bpull\s*-?\s*throughs?\b|\bpullthroughs?\b/g, "pull through")
            .replace(/\bpull\s*-?\s*aparts?\b|\bpullaparts?\b/g, "pull apart")
            .replace(/\bpull\s*-?\s*downs?\b|\bpulldowns?\b/g, "pulldown")
            .replace(/\blatpulldowns?\b/g, "lat pulldown")
            .replace(/\bpush\s*-?\s*downs?\b|\bpushdowns?\b/g, "pushdown")
            .replace(/\bpress\s*-?\s*downs?\b|\bpressdowns?\b/g, "pressdown")
            .replace(/\bpull\s*-?\s*overs?\b|\bpullovers?\b/g, "pullover")
            .replace(/\bstep\s*-?\s*ups?\b|\bstepups?\b/g, "step up")
            .replace(/\bleg\s*-?\s*raises?\b|\blegraises?\b/g, "leg raise")
            .replace(/\bwood\s*-?\s*choppers?\b|\bwoodchoppers?\b/g, "woodchopper")
            .replace(/\bwood\s*-?\s*chops?\b|\bwoodchops?\b/g, "woodchop")
            .replace(/\bskull\s*-?\s*crushers?\b|\bskullcrushers?\b/g, "skull crusher")
            .replace(/\bpush\s*-?\s*ups?\b|\bpushups?\b/g, "push up")
            .replace(/\bpull\s*-?\s*ups?\b|\bpullups?\b/g, "pull up")
            .replace(/\bchin\s*-?\s*ups?\b|\bchinups?\b/g, "chin up")
            .replace(/\bmuscle\s*-?\s*ups?\b|\bmuscleups?\b/g, "muscle up")
            .replace(/\bsit\s*-?\s*ups?\b|\bsitups?\b/g, "sit up")
            .replace(/\bv\s*-?\s*ups?\b|\bvups?\b/g, "v up")
            .replace(/\bl\s*-?\s*sits?\b|\blsits?\b/g, "l sit")
            .replace(/\bv\s*-?\s*sits?\b|\bvsits?\b/g, "v sit")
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
            .replace(/\bflies\b/g, "flyes");
    };
    var namePart = norm(m.name);
    var titlePart = norm(m.title);
    var text = namePart && titlePart && namePart !== titlePart
        ? (namePart + " " + titlePart)
        : (namePart || titlePart);
    if (!text)
        text = norm(m.id || m.slug);
    var cat = norm(m.category);
    if (!text)
        text = cat;
    text = canonicalizeText(text);
    var equip = canonicalizeText(norm(m.equipment));
    var pri = norm(Array.isArray(m.primaryMuscles)
        ? m.primaryMuscles.join(" ")
        : (m.primaryMuscles || m.muscleGroup));

    var textExplicitBar = /\b(barbell|ez[- ]?bar|e-z|smith|trap bar|hex bar|cambered|olympic)\b/.test(text);
    var textExplicitDb = /\b(dumbb?ells?|db)\b/.test(text);
    var textExplicitKb = /\b(kettlebells?|kb)\b/.test(text);
    var textExplicitCable = /\b(cable|pulley)\b/.test(text) || /\bcable\b/.test(equip);
    var textExplicitMachine = /\b(machine|leverage|pec deck|butterfly|smith)\b/.test(text) || /\bmachine\b/.test(equip);
    var textExplicitNonFree = /\b(cable|machine|body ?only|bodyweight|medicine ball|trx|ring|rings)\b/.test(text);
    var equipIsBarbell = /\b(barbell|e-z curl bar|ez[- ]?bar)\b/.test(equip);
    var hasBodyOnly = /\b(body ?only|bodyweight)\b/.test(equip) || /\b(body ?only|bodyweight)\b/.test(text);
    var hasDumbbell = textExplicitDb || (!textExplicitBar && !textExplicitKb && !textExplicitNonFree && /\bdumbb?ells?\b/.test(equip));
    var hasBarbell = textExplicitBar || (!textExplicitDb && !textExplicitKb && !textExplicitNonFree && equipIsBarbell);
    var hasKettlebell = textExplicitKb || (!textExplicitBar && !textExplicitDb && !textExplicitNonFree && /\bkettlebells?\b/.test(equip));
    var isSingleArm = /\b(one[- ]?arm|single[- ]?arm|1[- ]?arm|unilateral|meadows|kroc|lawnmower|tripod)\b/.test(text);

    // -------------------------------------------------------------------------
    // 0. Verified exact-name overrides for misleadingly-named or specialty exercises
    // -------------------------------------------------------------------------
    if (/\bpush[- ]?ups?\b|\bpushups?\b/.test(text) && !/\b(handstand|pike|side plank|burpees?)\b/.test(text)) {
        if (/\bincline\b/.test(text))
            return "incline_pushup";
        if (/\bdecline\b|\bfeet[- ]?elevated\b/.test(text))
            return "decline_pushup";
        if (/\bclose[- ]?grip\b/.test(text) && (/\b(parallet?tes?|off of a dumbb?ells?)\b/.test(text) || /\bparallet?tes?\b/.test(equip)))
            return "close_grip_parallettes_pushup";
        if (/\b(deficit|parallet?tes?|off of a dumbb?ells?)\b/.test(text) || /\bparallet?tes?\b/.test(equip))
            return "deficit_parallettes_pushup";
        return "pushup";
    }
    if (/\boverhead\b.*\bsquats?\b|\bsnatch[- ]?grip squats?\b/.test(text))
        return "overhead_squat";
    if (/\bfront squats?\b|\bjerk dip squats?\b|\bkettlebell thrusters?\b/.test(text))
        return "front_squat";
    if (/\bbarbell hack squats?\b|\batlas stone trainer\b|\btire flips?\b|\bpower stairs\b|\bjefferson squats?\b/.test(text))
        return "deadlift";
    if (/\bfloor glute[- ]ham raise\b/.test(text))
        return "leg_curl_nordic";
    if (/\bwind sprints?\b/.test(text))
        return "leg_raise_dragon";
    if (/\bair bike\b/.test(text))
        return "bicycle_crunch";
    if (/\blondon bridges?\b/.test(text))
        return "inverted_row";
    if (/\bscapular pull[- ]?ups?\b/.test(text))
        return "dead_hang";
    if (/\bgorilla chin\b/.test(text))
        return "chinup_supinated";
    if (/\brope climbs?\b/.test(text))
        return "pullup_lat";
    if (/\bcable incline pushdown\b|\bstraight[- ]?arm\b.*\bpulldown\b/.test(text))
        return "straight_arm_pulldown";
    if (/\bstanding cable lifts?\b|\bcable lifts?\b|\blow[- ]?to[- ]?high\b.*\b(chop|woodchop|lift)\b/.test(text))
        return "cable_lift_low_to_high";
    if (/\bspell casters?\b|\bpirate ships?\b|\bcable judo flips?\b|\blandmine 180/.test(text))
        return "woodchopper";
    if (/\bpallof\b/.test(text))
        return "pallof_press";
    if (/\bcar drivers?\b/.test(text))
        return "front_raise";
    if (/\bcrucifix(?:es)?\b/.test(text))
        return "lateral_raise";
    if (/\bmiddle back shrugs?\b|\banti[- ]?gravity press(?:es)?\b/.test(text))
        return "chest_supported_row";
    if (/\bchain press(?:es)?\b/.test(text))
        return "dumbbell_bench_press";
    if (/\bchain handle extensions?\b|\bincline barbell triceps? extensions?\b/.test(text))
        return "skull_crusher";
    if (/\bsuspended fallouts?\b/.test(text))
        return "ab_wheel";
    if (/\bvertical swings?\b|\bkettlebell figure 8\b|\bkettlebell pass between\b/.test(text)
        || (/\bpull through\b/.test(text) && !/\b(good mornings?|plank)\b/.test(text)))
        return "kettlebell_swing";
    if (/\bkettlebell halos?\b/.test(text) && !/\boverhead extension\b/.test(text))
        return "dumbbell_shoulder_press";
    if (/\bfrog hops?\b|\bstride jump crossover\b|\bhurdle hops?\b|\bfront cone hops?\b|\blateral cone hops?\b/.test(text))
        return "box_jump";
    if (/\bone handed hangs?\b|\bdead hangs?\b/.test(text))
        return "dead_hang";
    if (/\bsuperm[ae]ns?\b|\blower back curls?\b|\breverse hyperextensions?|\bweighted ball hyperextensions?/.test(text))
        return "prone_superman";
    if (/\bgroiners?\b|\bspider crawls?\b|\binchworms?\b|\bmountain climbers?\b|\bburpees?\b|\bsuspended reverse crunch(?:es)?\b|\bexercise ball pull[- ]?ins?\b/.test(text))
        return "burpee_climber";
    if (/\bbottoms up\b/.test(text) && !/\bcleans?\b/.test(text))
        return "lying_leg_raise";
    if (/\bbutt[- ]?ups?\b|\bdownward facing balance\b|\bstomach vacuums?\b/.test(text))
        return "plank_hold";
    if (/\bsuitcase (carr(?:y|ies)|walks?|holds?)\b|\b(loaded|waiter'?s?|single[- ]?arm|one[- ]?arm) carr(?:y|ies)\b|\bsuitcase\b.*\bholds?\b/.test(text))
        return "suitcase_carry";
    if (/\bconan'?s? wheel\b|\byoke walks?\b|\bfarmer'?s? (walks?|carr(?:y|ies))\b|\bfarmers (walks?|carr(?:y|ies))\b|\brickshaw carr(?:y|ies)\b/.test(text))
        return "farmers_walk";
    if (/\batlas stones?\b|\bkeg loads?\b|\bsandbag loads?\b/.test(text))
        return "olympic_clean";
    if (/\bprowler\b|\bsled\b|\bbackward drags?\b|\bforward drags?\b/.test(text)) {
        if (/\brows?\b/.test(text))
            return "seated_cable_row";
        if (/\breverse fly/.test(text))
            return "band_pull_apart";
        if (/\btriceps?\b/.test(text))
            return "overhead_tricep_extension";
        if (/\bbackward\b|\breverse sled\b|\bsled drag\b/.test(text) && !/\bforward\b|\bpush\b/.test(text))
            return "sled_backward_drag";
        return "sled_push_drag";
    }
    if (/\bheavy bag thrusts?\b/.test(text))
        return "med_ball_chest_pass";
    if (/\bsledgehammer swings?\b|\bbattl(?:e|ing) ropes?\b/.test(text))
        return "med_ball_slam";
    if (/\bbent press(?:es)?\b/.test(text))
        return "side_bend";
    if (/\bfrankenstein squats?\b|\bzercher squats?\b|\bsquat jerks?\b/.test(text))
        return "front_squat";
    if (/\brack deliver(?:y|ies)\b|\bcircus bells?\b|\blog lifts?\b/.test(text))
        return "olympic_clean";
    if (/\bturkish get[- ]?ups?\b/.test(text))
        return "dumbbell_shoulder_press";
    if (/\bplate pinch(?:es)?\b|\bplate hand squeezes?\b|\bwrist rollers?\b|\bwrist rotations?\b|\bfinger curls?\b|\blying (pronation|supination)\b/.test(text))
        return "wrist_curl";
    if (/\botis[- ]?ups?\b|\bjanda sit[- ]?ups?\b|\bpress sit[- ]?ups?\b|\btoe touchers?\b|\bheel touchers?\b/.test(text))
        return "crunch_situp";
    if (/\bsit squats?\b/.test(text))
        return "squat";
    if (/\bcossack squats?\b|\b(?:barbell )?side split squats?\b/.test(text))
        return "cossack_squat";
    if (/\bbulgarian\b|\belevated back lunges?\b|\brear[- ]?foot elevated split squats?\b|\brfess\b|\bone leg barbell squats?\b/.test(text))
        return "bulgarian_split_squat";
    if (/\b(reverse|rear)\b.*\blunges?\b|\bstep[- ]?back lunges?\b/.test(text))
        return "reverse_lunge";
    if (/\bwalking\b.*\blunges?\b|\bforward lunges?\b/.test(text))
        return "walking_lunge";
    if (/\bsplit squats?\b|\blunge pass through\b/.test(text))
        return "split_squat";
    if (/\bpelvic tilt into bridges?\b/.test(text))
        return "glute_bridge";
    if (/\bcalf raises? on a dumbb?ell\b/.test(text))
        return "single_leg_calf_raise";
    if (/\btibialis raises?\b|\bwall tibialis\b|\breverse calf raises?\b/.test(text))
        return "tibialis_raise";
    if (/\bbalance boards?\b|\bdonkey calf\b/.test(text))
        return "calf_raise";
    if (/\bplatform hamstring slides?\b|\bball (?:leg|hamstring) curls?\b/.test(text))
        return "ball_leg_curl";
    if (/\bsingle[- ]leg high box squats?\b|\bbench sprints?\b/.test(text))
        return "step_up";
    if (/\blinear 3-part start\b|\blinear acceleration wall\b|\bmoving claw\b|\bdouble leg butt kicks?\b|\bsingle leg butt kicks?\b|\bcarioca\b|\bsingle-cone sprints?\b|\bside hop-sprints?\b|\bskating\b|\bkneeling arm drills?\b|\bfast skipping\b/.test(text))
        return "cardio_run_cycle";
    if (/\bisometric chest squeezes?\b|\bsvend press(?:es)?\b/.test(text))
        return "cable_chest_press";
    if (/\bdrag curls?\b/.test(text))
        return "barbell_curl";
    if (/\bmachine bicep curls?\b/.test(text))
        return "preacher_curl";
    if (/\bworld'?s? greatest stretch(?:es)?\b|\bthoracic spine\b|\bthoracic rotations?\b/.test(text))
        return "mobility_stretch";
    if (/\b(band|cable|standing)\b.*\bhip adductions?\b|\bstanding adductions?\b/.test(text))
        return "standing_hip_adduction";
    if (/\bfront leg raises?\b|\bside leg raises?\b/.test(text))
        return "standing_hip_abduction";
    if (/\brear leg raises?\b/.test(text))
        return "glute_kickback";

    // -------------------------------------------------------------------------
    // 1. Foam Rolling (SMR) & Categorized Stretching / Mobility (works by name alone too!)
    // -------------------------------------------------------------------------
    if (/\bfoam roll(?:er|ing)?\b/.test(equip) || /\b(smr|foam roll(?:er|ing)?|myofascial)\b/.test(text)
        || (text === "adductor" && cat !== "strength" && !textExplicitMachine && !textExplicitCable && !/\b(band|bands)\b/.test(equip))) {
        if (/\b(iliotibial|it band|itb|peroneals?)\b/.test(text))
            return "foam_roll_side_itb";
        if (/\b(quadriceps?|quads?|adductor|anterior tibialis)\b/.test(text))
            return "foam_roll_prone_quad";
        if (/\b(rhomboids?|upper back|middle back|thoracic|lower back|latissimus|lats?|neck|brachialis)\b/.test(text))
            return "foam_roll_back_quad";
        return "foam_roll_smr";
    }
    if ((/\b(hug knees|one knee to chest|knee across the body|knee across|lying crossover|lying bent leg groin|lying bent leg|ankle on the knee|on-your-back quad|90[- ]?90 hamstring|adductor groin|intermediate groin|leg-up hamstring|it band and glute)\b/.test(text)
        || (/\blying hamstring\b/.test(text) && !/\bcurls?\b/.test(text))
        || (/\blying glute\b/.test(text) && !/\b(bridges?|thrusts?|kickbacks?|raises?)\b/.test(text)))
        || /iron crosses\s*\(?stretch\)?/.test(text)
        || (/^(?:hamstring stretch|windmills)$/.test(text) && !/\bkettlebell\b/.test(text)))
        return "stretch_supine_floor";
    if ((/\b(lying prone quadriceps|one half locust|on your side quad|side-lying floor|intermediate hip flexor and quad|side lying groin|cobra)\b/.test(text)
        || (/\blying prone\b/.test(text) && !/\b(curls?|rows?|raises?|extensions?|press(?:es)?|flye?s?|superm[ae]ns?)\b/.test(text)))
        || /^quad stretch(?:es)?$/.test(text))
        return "stretch_prone_quad";
    if (/\b(90-90|pigeon|dancer'?s? stretch(?:es)?|hug a ball|spinal stretch(?:es)?|looking at ceiling)\b/.test(text)
        || (/\bseated glute\b/.test(text) && !/\b(bridges?|thrusts?|kickbacks?|press(?:es)?|abductions?|adductions?)\b/.test(text)))
        return "stretch_seated_hip";
    if (/\b(standing toe touches?|the straddle|seated calf stretch(?:es)?|chair leg extended|upper back-leg grab|groin and back|peroneals? stretch(?:es)?|posterior tibialis)\b/.test(text)
        || (/\bseated hamstring\b/.test(text) && !/\bcurls?\b/.test(text)))
        return "stretch_hamstring_fold";
    if (/\b(calf stretch(?:es)? elbows against wall|calf stretch(?:es)? hands against wall|standing gastrocnemius|standing soleus|standing hamstring and calf|ankle circles?|knee circles?|standing calf stretch(?:es)?)\b/.test(text)
        || (/\bcalf stretch(?:es)?\b/.test(text) && !/\bseated\b/.test(text)))
        return "standing_calf_wall_stretch";
    if (/\b(child'?s? poses?|cat stretch(?:es)?|cat[- ]?cow|downward dog|all fours quad|kneeling forearm stretch(?:es)?|chest stretch on stability ball|pyramid)\b/.test(text)
        || (/\ball fours\b/.test(text) && !/\b(bird dog|kickbacks?|glute|plank|rows?|push)\b/.test(text))
        || /hip circles?\s*\(?prone\)?/.test(text))
        return "stretch_floor_spine";
    if (/\bstanding hip circles?\b/.test(text))
        return "standing_hip_abduction";
    if (/\b(kneeling hip flexors?|standing hip flexors?|standing elevated quad|runner'?s?(?: stretch(?:es)?)?)\b/.test(text))
        return "mobility_stretch";
    if (/^(?:overhead triceps?|shoulder raise)$/.test(text) && cat !== "strength" && !hasDumbbell && !hasBarbell && !hasKettlebell && !textExplicitCable && !textExplicitMachine && !/\b(band|bands)\b/.test(equip))
        return "stretch_upper_body";
    if ((/\b(arm circles?|elbow circles?|elbows back|one arm against wall|overhead lat|scapular wall slides?|wall slides?|seated front deltoid|shoulder circles?|side wrist pulls?|standing pelvic tilts?|torso rotations?|wrist circles?)\b/.test(text)
        || (/\bseated biceps\b/.test(text) && !/\bcurls?\b/.test(text))) && !/\bkettlebell\b/.test(text))
        return "stretch_upper_body";
    if (/stretch|mobility/.test(cat) || /\b(stretch|stretches|mobility)\b/.test(text)) {
        if (/\bscissor kick\b/.test(text))
            return "lying_leg_raise";
        if (/\b(hug knees|one knee to chest|knee across|lying crossover|lying glute|lying bent leg|ankle on the knee|on-your-back|90[- ]?90 hamstring|adductor groin|intermediate groin|leg-up hamstring|lying hamstring|it band|windmills|iron crosses)\b/.test(text))
            return "stretch_supine_floor";
        if (/\b(lying prone|one half locust|on your side quad|side-lying|side lying groin|cobra|quad stretch(?:es)?)\b/.test(text) && !/\bstanding elevated\b/.test(text))
            return "stretch_prone_quad";
        if (/\b(90-90|pigeon|dancer'?s?|seated glute|hug a ball|spinal|looking at ceiling)\b/.test(text))
            return "stretch_seated_hip";
        if (/\b(standing toe touches?|hamstring|straddle|seated calf|peroneals|tibialis|chair leg extended|groin|upper back-leg grab)\b/.test(text) && !/\bstanding hamstring and calf\b/.test(text))
            return "stretch_hamstring_fold";
        if (/\b(calf stretch(?:es)?.*wall|standing gastrocnemius|standing soleus|standing hamstring|standing calf|ankle circles?|knee circles?)\b/.test(text)
            || (/\bcalf stretch(?:es)?\b/.test(text) && !/\bseated\b/.test(text)))
            return "standing_calf_wall_stretch";
        if (/\b(child'?s? poses?|cat stretch(?:es)?|cat[- ]?cow|downward dog|all fours|kneeling forearm|chest stretch on stability|pyramid)\b/.test(text) || /hip circles?\s*\(?prone\)?/.test(text))
            return "stretch_floor_spine";
        if (/\b(hip flexors?|standing elevated quad|runner'?s?|thoracic spine)\b/.test(text))
            return "mobility_stretch";
        return "stretch_upper_body";
    }

    // -------------------------------------------------------------------------
    // 2. Calisthenics Skills, Neck, Side Plank, Dead Bug, Side Bend & Carries
    // -------------------------------------------------------------------------
    if (/\bsupport\b.*\b(?:leg|knee)\s*raises?|\bknee[- /]?hip raises? on parallel|\bparallel bar.*\b(?:leg|knee)\s*raises?|\bcaptain'?s? chair\b/.test(text))
        return "support_leg_raise";
    if (/\bl[- ]?sits?\b|\bv[- ]?sits?\b|tuck planche|support holds?/.test(text))
        return "l_sit";
    if (/\bpike push[- ]?ups?\b/.test(text))
        return "pike_pushup";
    if (/\bhandstand\b|wall walks?|\bhspu\b/.test(text))
        return "handstand_pushup";
    if (/\brenegade\b/.test(text))
        return "renegade_row";
    if (/\bplank\b.*\bpull through\b|\bpull through\b.*\bplank\b/.test(text))
        return "plank_pull_through";
    if (/\bpistols?\b|shrimp squats?|single[- ]?leg squats?|skater squats?/.test(text))
        return "pistol_squat";
    if (/inverted rows?|australian pull[- ]?ups?|bodyweight.*rows?|suspended rows?|ring rows?|front levers?/.test(text)) {
        if (/\b(supinated|underhand|reverse[- ]?grip)\b/.test(text))
            return "supinated_inverted_row";
        return "inverted_row";
    }
    if (/\bneck\b/.test(pri) || /\bneck resistance\b|\bisometric neck\b/.test(text))
        return "neck_resistance";
    if (/\bside bridges?\b|\bside planks?\b|\bcopenhagen planks?\b|\bside jackknif(?:e|es|ves)\b/.test(text))
        return "side_plank";
    if (/\bbird dogs?\b/.test(text))
        return "bird_dog";
    if (/\bhollow body\b|\bhollow holds?\b|\bhollow rocks?\b/.test(text))
        return "hollow_body_hold";
    if (/\bdead bugs?\b/.test(text))
        return (hasDumbbell || hasKettlebell || /\bweighted\b/.test(text)) ? "dumbbell_dead_bug" : "dead_bug_bird_dog";
    if (/\bside bends?\b|\bwindmills?\b/.test(text))
        return "side_bend";
    if (/\bshrugs?\b|trap raises?/.test(text)) {
        if ((hasDumbbell || hasKettlebell) && !textExplicitBar && !textExplicitMachine && !textExplicitCable)
            return "dumbbell_shrug";
        return "shrug";
    }

    // -------------------------------------------------------------------------
    // 3. Dedicated Cardio Machines, Jump Rope, Box Jump & Medicine Ball
    // -------------------------------------------------------------------------
    if (/\bbicycling\b|\brecumbent bike\b|\bcycling\b|\belliptical\b|\bstationary bike\b|\bfan bike\b|\bassault bike\b|\bairdyne\b/.test(text))
        return "stationary_bike";
    if (/\browing,?\s*stationary\b|\browing machine\b|\browing intervals?\b|\bergometer\b|\bconcept2\b/.test(text)
        || (/\browing\b/.test(text) && !/\bbent[- ]?over\b|\bcable\b|\bbarbell\b|\bdumbb?ell\b/.test(text)))
        return "rowing_ergometer";
    if (/\brope jumping\b|\bjump ropes?\b|\bskipping ropes?\b/.test(text))
        return "jump_rope";
    if (/\bstairmaster\b|\bstep mill\b|\bstep up\b|\bbox skips?\b|\bsingle leg push-off\b/.test(text))
        return "step_up";
    if (/\bbox jumps?\b|\bbench jumps?\b|\bdepth jumps?\b|\bstanding long jumps?\b|\bside standing long jumps?\b|\bknee tuck jumps?\b|\bstar jumps?\b|\brocket jumps?\b|\bjump squats?\b|\bscissors? jumps?\b|\bsplit jumps?\b|\bstride jumps?\b|\blateral bounds?\b|\bdiagonal bounds?\b|\bquick leaps?\b|\bside to side box\b|\bsingle-leg (hops?|lateral hops?|strides?)\b/.test(text))
        return "box_jump";
    if (/\bmedicine ball\b/.test(equip) || /\bmedicine ball\b|\boverhead slams?\b|\bchest push(?:es)?\b|\bchest pass(?:es)?\b|\bchest throws?\b|\boverhead throws?\b|\breturn push(?:es)?\b/.test(text)) {
        if (/\bfull twist\b/.test(text))
            return "russian_twist";
        if (/\bcrunch/.test(text))
            return "crunch_situp";
        if (/\bchest push(?:es)?\b|\bchest pass(?:es)?\b|\bchest throws?\b|\breturn push(?:es)?\b/.test(text))
            return "med_ball_chest_pass";
        return "med_ball_slam";
    }

    // -------------------------------------------------------------------------
    // 4. Lower Body Machines, Hamstrings, Glutes, Calves & Hip Abduction/Adduction
    // -------------------------------------------------------------------------
    if (/\bleg press(?:es)?\b|\bhack squats?\b|\blying machine squats?\b|\bcalf press(?:es)?\b/.test(text))
        return "leg_press";
    if (/\bleg extensions?\b/.test(text))
        return "leg_extension";
    var hasBandEquip = /\bbands?\b/.test(text) || /\bbands?\b/.test(equip);
    if (/\bseated\b.*\b(leg|hamstring) curls?\b|\bseated band hamstring\b|\bstanding (leg|hamstring) curls?\b/.test(text))
        return "seated_leg_curl";
    if ((hasBandEquip && /\b(leg|hamstring) curls?\b/.test(text)) || /\bhamstring walkouts?\b/.test(text))
        return "band_leg_curl";
    if (/\b(lying|prone)\b.*\b(leg|hamstring) curls?\b|\bprone manual hamstring\b/.test(text))
        return "lying_leg_curl";
    if (/\bnordic\b|\bglute[- ]?ham\b/.test(text))
        return "leg_curl_nordic";
    if (/\b(leg|hamstring) curls?\b/.test(text))
        return "lying_leg_curl";
    if (/\bseated.*calf\b|\bcalf.*seated\b/.test(text))
        return "seated_calf_raise";
    if (/\b(single[- ]?leg|one[- ]?legged|one[- ]?leg|unilateral)\b.*\bcalf\b|\bcalf\b.*\b(single[- ]?leg|one[- ]?leg)\b/.test(text))
        return "single_leg_calf_raise";
    if (/\bcalf\b|\bcalves\b/.test(text))
        return "calf_raise";
    if (/\b(band|cable|standing)\b.*\bhip adductions?\b/.test(text))
        return "standing_hip_adduction";
    if (/\b(monster walks?|standing hip abductions?)\b|\bhip (extensions?|flexions?) with bands?\b|^leg lifts?$/.test(text))
        return "standing_hip_abduction";
    if (/\badductors?\b|\badductions?\b/.test(text))
        return "hip_adduction";
    if (/\babductors?\b|\babductions?\b/.test(text))
        return "hip_abduction_adduction";
    if (/\bgood mornings?\b/.test(text))
        return "good_morning";
    if (/\bglute kickbacks?\b|\bcable kickbacks?\b|\bdonkey kicks?\b|\bhip extensions?\b|\bleg lifts?\b|\bhip flexions?\b/.test(text))
        return "glute_kickback";
    if (/\b(single[- ]?leg|one[- ]?legged|one[- ]?leg|unilateral)\b.*\b(glute bridges?|hip bridges?|butt lifts?|hip lifts?)\b/.test(text))
        return "single_leg_glute_bridge";
    if (/\bglute bridges?\b|\bbutt lifts?\b|\bhip bridges?\b|\bhip lifts?\b|\bfrog pumps?\b/.test(text))
        return "glute_bridge";
    if (/\bhip thrusts?\b/.test(text))
        return "hip_thrust";

    // -------------------------------------------------------------------------
    // 5. Olympic Weightlifting (Clean & Snatch) before generic deadlift/squat
    // -------------------------------------------------------------------------
    if (/\bsnatch(?:es)?\b/.test(text)) {
        if (/\bdeadlifts?\b/.test(text))
            return "deadlift";
        if (/\bshrugs?\b/.test(text))
            return "shrug";
        return "olympic_snatch";
    }
    if (/\bcleans?\b/.test(text) && !/\bfront squats? \(clean grip\)\b/.test(text)) {
        if (/\bdeadlifts?\b/.test(text))
            return "deadlift";
        if (/\bshrugs?\b/.test(text))
            return "shrug";
        return "olympic_clean";
    }

    // -------------------------------------------------------------------------
    // 6. Back & Vertical/Horizontal Pulling
    // -------------------------------------------------------------------------
    if (/\bpull[- ]?overs?\b/.test(text))
        return "dumbbell_pullover";
    if (/\bpulldowns?\b|\bpull[- ]?downs?\b/.test(text) && !/\b(pull[- ]?ups?|triceps?)\b/.test(text))
        return "lat_pulldown";
    if (/\bchin[- ]?ups?\b|\bchinups?\b|\b(supinated|underhand|reverse[- ]?grip)\b.*\bpull[- ]?ups?\b/.test(text)
        || (/\bchins?\b/.test(text) && !/\bto chin\b/.test(text)))
        return "chinup_supinated";
    if (/\bpull[- ]?ups?\b|\bpullups?\b|\bmuscle[- ]?ups?\b/.test(text))
        return "pullup_lat";
    if (/\bhyperextensions?\b|\bback extensions?\b/.test(text))
        return "back_extension";
    if (/\bchest[- ]?supported\b|\bdumbb?ell incline rows?\b|\bincline bench pulls?\b|\blying t-?bar\b|\blying cambered\b|\bseal rows?\b/.test(text))
        return "chest_supported_row";

    // -------------------------------------------------------------------------
    // 7. Shoulders: Upright Row, Rear Delt, Internal/External Rotation, Face Pull, Landmine, Raises
    // -------------------------------------------------------------------------
    if (/\bupright\b.*\brows?\b|\bsumo high pulls?\b/.test(text))
        return "upright_row";
    if (/\bcable rope rear[- ]delt rows?\b|\bface pulls?\b|\blow pulley row to neck\b/.test(text))
        return "face_pull";
    if (/\breverse machine flye?s?\b|\breverse pec\b/.test(text)
        || (/\brear[- ]?delt\b/.test(text) && (textExplicitMachine || /\bmachine\b/.test(text)) && !/\brows?\b/.test(text)))
        return "reverse_pec_deck";
    if (/\bpull[- ]?aparts?\b|\b(?:band pull|back flye?s?.*bands?|cable rear[- ]?delt flye?s?)\b/.test(text)) {
        if (/\b(supinated|underhand|palms[- ]?up)\b/.test(text))
            return "supinated_band_pull_apart";
        return "band_pull_apart";
    }
    if (/rear[- ]?delt(?!.*row)|reverse flye?s?|bent[- ]?over.*(lateral|flye?s?|rear)|lying.*rear lateral/.test(text))
        return "rear_delt_fly";
    if (/\binternal rotations?\b/.test(text))
        return "internal_rotation";
    if (/\bexternal rotations?\b|\bcuban press(?:es)?\b/.test(text))
        return "external_rotation";
    if (/\blandmine press(?:es)?\b|\blinear jammers?\b/.test(text))
        return "landmine_press";
    if ((/\bfront\b.*\braises?\b|straight raises? on incline|\b(?:single )?dumbb?ell raises?\b|\bfront plate raises?\b/.test(text))
        && !/\b(leg|knee|calf|hip|rear|lateral)\b/.test(text))
        return "front_raise";
    if (textExplicitCable && /lateral raises?|side laterals?|side raises?|deltoid raises?/.test(text) && !/\b(rear|bent[- ]?over)\b/.test(text))
        return "cable_lateral_raise";
    if (/lateral raises?|side laterals?|y-?raises?|side raises?|deltoid raises?|scaption|power partials/.test(text)
        || (/\biron cross\b/.test(text) && !textExplicitCable && !/chest/.test(pri)))
        return "lateral_raise";

    // -------------------------------------------------------------------------
    // 8. Horizontal Rows
    // -------------------------------------------------------------------------
    if (isSingleArm && /\brows?\b|kroc|meadows|lawnmower/.test(text) && !textExplicitCable)
        return "one_arm_dumbbell_row";
    if (/\bseated\b.*\brows?\b|\bcable rows?\b|\blow rows?\b|\bmachine rows?\b|\bv-?bar rows?\b|\bleverage.*rows?\b|\belevated cable rows?\b|\bkneeling.*high pulley rows?\b|\bshotgun rows?\b/.test(text))
        return "seated_cable_row";
    if (/\brows?\b/.test(text) && (hasDumbbell || hasKettlebell) && !textExplicitBar)
        return "dumbbell_row_bent";
    if (/\brows?\b|\bt-?bar\b|\bpendlay\b|\bmeadows\b|\bkroc\b|\bbench pull\b/.test(text))
        return "row_bent";

    // -------------------------------------------------------------------------
    // 9. Push-ups, Squats, Lunges & Dips
    // -------------------------------------------------------------------------
    if (/\bbody[- ]?up\b|\bbody tricep press\b|\bisometric wipers\b|\bdrop push\b|\bbodyweight flyes?\b/.test(text))
        return "pushup";
    if (/\bbulgarian\b|\belevated back lunge\b|\brear[- ]?foot elevated split squat\b|\brfess\b/.test(text))
        return "bulgarian_split_squat";
    if (/\bsplit squats?\b|\blunges?\b/.test(text))
        return "split_squat";
    if (/\bfront\b.*\bsquats?\b/.test(text))
        return "front_squat";
    if (/\bgoblet squats?\b/.test(text))
        return "goblet_squat";
    if (/\bsquats?\b|\bwall sits?\b|\bthrusters?\b|\bsissy\b/.test(text)) {
        if (/\bsquats?\b/.test(text) && !/\b(wall sits?|sissy|bodyweight|air squats?)\b/.test(text)) {
            if ((hasDumbbell || hasKettlebell) && !textExplicitBar)
                return "goblet_squat";
            if (hasBarbell || /back squats?|box squats?|olympic squats?|pause squats?|smith|chair squats?|safety bar|narrow stance|wide stance|speed squats?|weighted squats?|kneeling squats?|one leg barbell|reverse band power squats?|squats? with (bands|chains|plate movers)/.test(text))
                return "barbell_squat";
        }
        return "squat";
    }
    if (/\bbench dips?\b/.test(text))
        return "bench_dip";
    if (/\bdips?\b/.test(text))
        return "dip";

    // -------------------------------------------------------------------------
    // 10. Chest Pressing, Floor Press, Pec Deck & Cable Crossovers
    // -------------------------------------------------------------------------
    if (/skull\s?crusher|lying.*tricep|decline.*tricep|tate press|jm press|\b(?:one[- ]?arm )?(?:pronated|supinated) dumbb?ell triceps? extensions?|\bdumbb?ell tricep extensions? -?pronated|\blow cable triceps? extensions?\b/.test(text))
        return "skull_crusher";
    if (/\bfloor press(?:es)?\b/.test(text)) {
        if ((hasDumbbell || hasKettlebell || /\b(alternating|leg[- ]?over|one[- ]?arm)\b/.test(text)) && !textExplicitBar)
            return "dumbbell_floor_press";
        return "floor_press";
    }
    if (/\bdecline\b.*\b(bench|press(?:es)?|chest)\b/.test(text)
        && !/curl|row|raise|flye?s?|pull|tricep|skull|crunch|sit[- ]?up|v[- ]?up|twist|jackknif|dragon|\babs?\b|\bcore\b|\bleg\b|\bknee\b|\bplank\b|\bdips?\b/.test(text)) {
        if ((hasDumbbell || hasKettlebell) && !textExplicitBar && !textExplicitMachine)
            return "decline_dumbbell_press";
        return "decline_bench_press";
    }
    if (/\bincline shoulder raises?\b/.test(text))
        return (hasBarbell || /\bsmith\b|\bleverage\b/.test(text)) ? "incline_barbell_press" : "incline_press";
    if (/\bincline\b.*\b(bench|press(?:es)?|chest)\b/.test(text)
        && !/curl|row|raise|flye?s?|pull|tricep|skull|crunch|sit[- ]?up|v[- ]?up|twist|jackknif|dragon|\babs?\b|\bcore\b|\bleg\b|\bknee\b|\bplank\b|\bdips?\b/.test(text)) {
        if (textExplicitCable)
            return "cable_chest_press";
        if (hasBarbell || /\bsmith\b|\bleverage\b/.test(text))
            return "incline_barbell_press";
        return "incline_press";
    }
    if (/\bpec deck\b|\bbutterfly\b/.test(text)
        || (/\bpec flye?s?\b/.test(text) && !hasDumbbell && !textExplicitCable && !/\bflat bench\b|\bbands?\b/.test(text))
        || ((textExplicitMachine || /\bseated\b/.test(text)) && /\bchest flye?s?\b/.test(text) && !hasDumbbell && !textExplicitCable && !/\bflat bench\b/.test(text)))
        return "pec_deck_fly";
    if ((/\bcable\b|\bbands?\b/.test(text) || textExplicitCable) && /\b(crossovers?|cross overs?|iron cross|flye?s?)\b/.test(text) && !/\bflat bench\b/.test(text)) {
        if (/\blow\b|\blow[- ]?to[- ]?high\b|\bincline\b/.test(text))
            return "low_cable_crossover";
        return "cable_crossover";
    }
    if ((/\bcable\b.*\bchest press(?:es)?\b|\bstanding cable chest\b|\bleverage chest press(?:es)?\b|\bmachine (?:bench|chest) press(?:es)?\b|\bseated (?:machine )?chest press(?:es)?\b/.test(text)
        || ((textExplicitCable || textExplicitMachine) && /\bchest press(?:es)?\b/.test(text) && !hasDumbbell && !textExplicitBar))
        && !/\bsmith\b/.test(text))
        return "cable_chest_press";
    if (/bench press(?:es)?|chest press(?:es)?|guillotine|hex press|board press|pin press|\bneck press\b|close[- ]?grip.*(dumbb?ell|barbell|ez[- ]?bar).*press(?:es)?/.test(text)) {
        if (/\b(close[- ]?grip|reverse triceps?)\b/.test(text) && !hasDumbbell)
            return "close_grip_bench_press";
        if (hasDumbbell && !textExplicitBar)
            return "dumbbell_bench_press";
        return "bench_press";
    }
    if (/\bchest fly|\bdumbb?ell fly|around the worlds?|\bflye?s?\b/.test(text))
        return "chest_fly";

    // -------------------------------------------------------------------------
    // 11. Arms: Wrist Curl, Preacher, Reverse/Hammer Curl, Cable Curl, Triceps
    // -------------------------------------------------------------------------
    if (/\bwrist curls?\b/.test(text)) {
        if (/\b(reverse|palms[- ]?down)\b/.test(text))
            return "reverse_wrist_curl";
        return "wrist_curl";
    }
    if (/\bpreacher\b|\bspider curls?\b|\bconcentration\b|\bprone incline curls?\b|\blying against an incline\b|\bover incline bench\b|\blying high bench barbell curls?\b/.test(text))
        return "preacher_curl";
    if (/\breverse\b.*\bcurls?\b/.test(text))
        return "reverse_curl";
    if (textExplicitCable && /\bcurls?\b/.test(text))
        return "cable_bicep_curl";
    if (/\bincline\b.*\bcurls?\b|\blying supine dumbb?ell curls?\b/.test(text)
        || (/\bseated (?:dumbb?ell |biceps? )?curls?\b/.test(text) && !/\b(hammer|reverse)\b/.test(text)))
        return "incline_dumbbell_curl";
    if (/\bhammer\b.*\bcurls?\b|\bzottman\b/.test(text))
        return "hammer_curl";
    if (/\bcurls?\b/.test(text)) {
        if (hasBarbell && !hasDumbbell)
            return "barbell_curl";
        return "bicep_curl";
    }
    if (/\bcable one[- ]?arm tricep extensions?\b/.test(text))
        return "tricep_pushdown";
    if (/\bkickbacks?\b|bent[- ]?over.*triceps?.*extensions?/.test(text))
        return "tricep_kickback";
    if ((/(overhead|standing|seated|one[- ]?arm|two[- ]?arm|kneeling|incline|low cable|dumbb?ell|db|band|towel|machine).*(triceps?|\bext(?:ension)?s?\b)|triceps?.*(overhead|press|\bext(?:ension)?s?\b)|french press/.test(text))
        && !/pushdown|pressdown|push[- ]?up|dip|back extension|leg extension|hyperextension|hip extension/.test(text))
        return "overhead_tricep_extension";
    if (/\b(reverse[- ]?grip|underhand|supinated)\b.*\b(triceps?|pushdown|pressdown)\b|\b(triceps? pushdown|triceps? pressdown)\b.*\b(reverse[- ]?grip|underhand|supinated)\b/.test(text))
        return "reverse_grip_pushdown";
    if (/\btriceps?\b|\bpushdown\b|\bpressdown\b/.test(text))
        return "tricep_pushdown";

    // -------------------------------------------------------------------------
    // 12. Overhead / Seated / Arnold Shoulder Presses
    // -------------------------------------------------------------------------
    if (/overhead (?:(?:barbell|dumbb?ell|db|kettlebell|kb|cable|machine|seated|standing)\s+)?press(?:es)?|\bohp\b|military press(?:es)?|shoulder press(?:es)?|machine shoulder.*press(?:es)?|seated.*press(?:es)?|standing.*(barbell|dumbb?ell|db).*press(?:es)?|\bdumbb?ell press(?:es)?\b|arnold|push press(?:es)?|\bjerks?\b|bradford|z[- ]press|viking press|kettlebell press(?:es)?|seesaw press|see-saw press|alternating.*press(?:es)?|palms?-in.*press(?:es)?|para press/.test(text)
        && !/\btriceps?\b/.test(text)) {
        if (/\barnold\b/.test(text))
            return "arnold_press";
        if (/\bseated\b|\bleverage\b|\bmachine shoulder\b/.test(text) && !/\bbarbell military\b|\bsmith\b/.test(text))
            return "seated_dumbbell_press";
        if ((hasDumbbell || hasKettlebell || /\bsee-?saw press\b/.test(text)) && !textExplicitBar)
            return "dumbbell_shoulder_press";
        return "overhead_press";
    }

    // -------------------------------------------------------------------------
    // 13. Hinges, Swings & Deadlifts (strict \b on rdl!)
    // -------------------------------------------------------------------------
    if (/\bkettlebell swings?\b|\bkb swings?\b|\brussian swings?\b|\bamerican swings?\b/.test(text))
        return "kettlebell_swing";
    if (/\b(?:single[- ]?leg|one[- ]?legged|b[- ]?stance)\b.*(?:\brdls?\b|deadlifts?|romanian)/.test(text))
        return "single_leg_rdl";
    if (/\bromanian\b|\brdls?\b|\bstiff[- ]?leg|\bstraight[- ]?leg.*deadlifts?|\bwide stance stiff legs\b/.test(text)) {
        if ((hasDumbbell || hasKettlebell) && !textExplicitBar)
            return "dumbbell_rdl";
        return "hinge_rdl";
    }
    if (/\b(trap bar|hex bar|rickshaw deadlifts?|car deadlifts?)\b/.test(text))
        return "trap_bar_deadlift";
    if (/\bsumo\b.*\b(deadlifts?|pulls?)\b/.test(text))
        return "sumo_deadlift";
    if (/\bdeadlifts?\b|\brack pulls?\b/.test(text))
        return "deadlift";

    // -------------------------------------------------------------------------
    // 14. Core: Ab Wheel, Cable Crunch, Russian Twist, Bicycle, Lying Leg Raise, Hanging Leg Raise, Crunch, Plank
    // -------------------------------------------------------------------------
    if (/\bab rollers?\b|\brollouts?\b|\bab wheels?\b/.test(text))
        return "ab_wheel";
    if ((/\bcable\b.*\bcrunch|\brope crunch|\bab crunch machines?\b/.test(text) || /(?:\bkneeling\b.*)?\bband\b.*\bcrunch/.test(text))
        && !/\breverse crunch(?:es)?\b/.test(text))
        return "cable_crunch";
    if (/\brussian twists?\b|\bplate twists?\b|\bseated barbell twists?\b/.test(text))
        return "russian_twist";
    if (/\bwoodchop|\bwood chop\b|\btorso twists?\b/.test(text))
        return "woodchopper";
    if (/\bbicycle\b|\bcross[- ]?body crunch|\belbow to knee\b|\bcocoons?\b|\boblique crunch/.test(text))
        return "bicycle_crunch";
    if (/\bdragon flags?\b/.test(text))
        return "dragon_flag";
    if (/\bhanging\b.*(leg|knee|pike)|\btoes? to bars?\b/.test(text))
        return "leg_raise_dragon";
    if (/\blying leg raise\b|\bleg raise\b|\breverse crunch(?:es)?\b|\bflutter\b|\bscissor\b|\bleg pull[- ]?ins?\b|\bleg tucks?\b|\bhip raises?\b/.test(text))
        return "lying_leg_raise";
    if (/\bcrunch|\bsit[- ]?ups?\b|\bsitups?\b|\bv[- ]?ups?\b|\bjackknif(?:e|es|ves)\b|\bheel touchers?\b|\bab tucks?\b/.test(text))
        return "crunch_situp";
    if (/\bplanks?\b/.test(text))
        return "plank_hold";

    // -------------------------------------------------------------------------
    // 15. Walking, Running & Cardio (STRICT \b word boundaries — NEVER matches crunch!)
    // -------------------------------------------------------------------------
    if (/\b(light walks?|brisk walks?|walking,?\s*treadmill|treadmill walks?)\b/.test(text)
        || (/\b(walk|walking)\b/.test(text) && !/\b(run|running|jog|sprint|lunge|farmer|yoke|wall|monster|sled|handstand|hamstring)\b/.test(text)))
        return "light_walk";
    if (/\b(run|running|jog|jogging|sprint|sprinting|treadmill|walk|walking|trail running|cardio|jumping jacks?|shadow boxing)\b/.test(text) || /cardio/.test(cat))
        return "cardio_run_cycle";

    // -------------------------------------------------------------------------
    // 16. Muscle & Category Fallbacks
    // -------------------------------------------------------------------------
    if (/quadriceps/.test(pri))
        return "squat";
    if (/adductors/.test(pri))
        return "hip_adduction";
    if (/abductors/.test(pri))
        return "hip_abduction_adduction";
    if (/glutes/.test(pri))
        return "hip_thrust";
    if (/hamstrings/.test(pri))
        return "lying_leg_curl";
    if (/calves/.test(pri))
        return "calf_raise";
    if (/lats|middle back/.test(pri))
        return hasDumbbell ? "dumbbell_row_bent" : "row_bent";
    if (/lower back/.test(pri))
        return "back_extension";
    if (/traps/.test(pri))
        return "shrug";
    if (/shoulders/.test(pri))
        return hasDumbbell ? "dumbbell_shoulder_press" : "overhead_press";
    if (/forearms/.test(pri))
        return "wrist_curl";
    if (/biceps/.test(pri))
        return (hasBarbell && !hasDumbbell) ? "barbell_curl" : "bicep_curl";
    if (/triceps/.test(pri))
        return hasBodyOnly ? "dip" : "tricep_pushdown";
    if (/abdominals|obliques/.test(pri))
        return "crunch_situp";
    if (/chest/.test(pri))
        return hasBodyOnly ? "pushup" : (hasDumbbell ? "dumbbell_bench_press" : "bench_press");

    if (cat === "chest")
        return hasBodyOnly ? "pushup" : (hasDumbbell ? "dumbbell_bench_press" : "bench_press");
    if (cat === "back")
        return hasDumbbell ? "dumbbell_row_bent" : "row_bent";
    if (cat === "legs")
        return "squat";
    if (cat === "shoulders")
        return hasDumbbell ? "dumbbell_shoulder_press" : "overhead_press";
    if (cat === "arms")
        return "bicep_curl";
    if (cat === "core")
        return "plank_hold";
    return "bench_press";
}

function buildStepPins(exerciseMeta, rawSteps) {
    var archKey = resolveArchetypeKey(exerciseMeta);
    var arch = ARCHETYPES[archKey] || ARCHETYPES.bench_press;
    var steps = Array.isArray(rawSteps) && rawSteps.length > 0 ? rawSteps : arch.defaultCues;
    var cleanSteps = [];
    for (var i = 0; i < steps.length; i++) {
        var txt = String(steps[i] || "").trim();
        if (txt && txt.toLowerCase().replace(/[.! ]+$/g, "") !== "instructions unavailable")
            cleanSteps.push(txt);
    }
    if (cleanSteps.length === 0)
        cleanSteps = arch.defaultCues.slice();

    var alternatingCyclic = {
        russian_twist: true, bicycle_crunch: true, dead_bug_bird_dog: true, dumbbell_dead_bug: true,
        bird_dog: true, plank_pull_through: true, renegade_row: true, cossack_squat: true,
        stretch_seated_hip: true, walking_lunge: true, farmers_walk: true, suitcase_carry: true,
        cardio_run_cycle: true, light_walk: true, sled_push_drag: true, sled_backward_drag: true,
        stationary_bike: true, burpee_climber: true, jump_rope: true
    };
    var isAltCyclic = Boolean(alternatingCyclic[archKey]);
    var peakPhase = isAltCyclic ? 0.25 : (archKey === "olympic_snatch" ? (13.0 / 24.0) : 0.50);
    var returnPhase = isAltCyclic ? 0.75 : 0.75;

    var pins = [];
    var prevSlotIdx = -1;
    for (var s = 0; s < cleanSteps.length; s++) {
        var stepText = cleanSteps[s];
        var low = stepText.toLowerCase();
        var phase = cleanSteps.length <= 1 ? peakPhase : (s / (cleanSteps.length - 1));
        var joint = s === 0 ? arch.zoneMap.setup : (s === cleanSteps.length - 1 ? arch.zoneMap.peak : arch.zoneMap.mid);

        // Compute static 3D sprite-sheet frame phase for each instructional cue (24-frame loop, alternating-cyclic aware!)
        var sheetPhase = 0.0;
        if (s === 0) {
            sheetPhase = 0.0;
        } else if (/\b(switch sides|other side|alternate|opposite side|opposite arm)\b/.test(low)) {
            sheetPhase = isAltCyclic ? 0.75 : (18.0 / 24.0);
        } else if (/\b(repeat|recommended|desired amount|next rep)\b/.test(low)) {
            sheetPhase = isAltCyclic ? (18.0 / 24.0) : (4.0 / 24.0);
        } else if (/\b(go back|return|lower (?:it |yourself |the [a-z]+ |your [a-z]+ )?back (?:down|to|into|slowly|under)|back slowly|descend slowly|reverse|uncoil|starting position)\b/.test(low)) {
            sheetPhase = returnPhase;
        } else if (/\b(raise|pull|press|push|lift|squeeze|hold|peak|contract|curl|extend|drive|squat|lunge|drop|lower toward|reach|twist|rotate|hinge|step|row|stride)\b/.test(low)) {
            sheetPhase = peakPhase;
        } else {
            sheetPhase = _clamp((s / Math.max(1, cleanSteps.length - 1)) * peakPhase, 0.0, 0.75);
        }
        var candIdx = Math.round(sheetPhase * 24) % 24;
        if (s > 0 && candIdx === prevSlotIdx && cleanSteps.length <= 10) {
            candIdx = (prevSlotIdx + 3) % 24;
            sheetPhase = candIdx / 24.0;
        }
        prevSlotIdx = candIdx;

        if (/\b(grip|hand|wrist|bar|handle|dumbbell)\b/.test(low))
            joint = "hand";
        else if (/\b(elbow|forearm|tricep|bicep)\b/.test(low))
            joint = "elbow";
        else if (/\b(foot|feet|heel|toe|stance|ankle)\b/.test(low))
            joint = "foot";
        else if (/\b(knee|shin|quad|hamstring)\b/.test(low))
            joint = "knee";
        else if (/\b(hip|glute|pelvis)\b/.test(low))
            joint = "hip";
        else if (/\b(shoulder|scapula|chest|back|rib|core|lat|spine)\b/.test(low))
            joint = "shoulder";
        else if (/\b(head|neck|chin|eye)\b/.test(low))
            joint = "head";

        pins.push({
            index: s,
            number: s + 1,
            text: stepText,
            joint: joint,
            phase: _clamp(phase, 0.05, 0.95),
            sheetPhase: sheetPhase
        });
    }
    return {
        archetypeKey: archKey,
        archetype: arch,
        pins: pins
    };
}

function paintDemoStage(ctx, width, height, opts) {
    if (!ctx || width <= 8 || height <= 8)
        return { pinHitZones: [] };

    ctx.clearRect(0, 0, width, height);

    var options = opts || {};
    var showCues = options.showCues !== false;
    var built = buildStepPins(options.exerciseMeta, options.steps);
    var pins = built.pins;
    var activeStep = Math.max(0, Math.min(pins.length - 1, Number(options.activeStepIndex) || 0));
    if (!showCues)
        return { pinHitZones: [], pins: pins, activeCue: "" };

    var colFg = _parseColor(options.figureColor, { r: 215, g: 220, b: 228, a: 1 });
    var colAccent = _parseColor(options.accentColor, { r: 88, g: 168, b: 228, a: 1 });
    var colActive = _parseColor(options.activeColor, { r: 224, g: 98, b: 82, a: 1 });
    var colPinBg = _parseColor(options.pinBgColor, { r: 26, g: 31, b: 42, a: 0.95 });

    var mRect = (options.mediaRect && Number(options.mediaRect.w) > 12 && Number(options.mediaRect.h) > 12)
        ? {
            x: Number(options.mediaRect.x) || 0,
            y: Number(options.mediaRect.y) || 0,
            w: Number(options.mediaRect.w),
            h: Number(options.mediaRect.h)
        }
        : { x: 0, y: 0, w: width, h: height };
    var anchorsObj = options.anchors && options.anchors.anchors ? options.anchors : null;

    function mapNormPt(xy) {
        var nx = _clamp(Number(xy[0]) || 0.5, 0.03, 0.97);
        var ny = _clamp(Number(xy[1]) || 0.5, 0.04, 0.96);
        return { x: mRect.x + nx * mRect.w, y: mRect.y + ny * mRect.h };
    }

    // Movement vector arrow using calibrated 3D motionArrow anchors
    var topSafe = Math.max(0, Number(options.topInset) || 0);
    if (anchorsObj && anchorsObj.motionArrow && anchorsObj.motionArrow.from && anchorsObj.motionArrow.to) {
        var pFromM = mapNormPt(anchorsObj.motionArrow.from);
        var pToM = mapNormPt(anchorsObj.motionArrow.to);
        var minArrowY = Math.max(12, topSafe + 10);
        pFromM.y = _clamp(pFromM.y, minArrowY, Math.max(minArrowY, height - 12));
        pToM.y = _clamp(pToM.y, minArrowY, Math.max(minArrowY, height - 12));
        var segDx = pToM.x - pFromM.x;
        var segDy = pToM.y - pFromM.y;
        var segLen = Math.hypot(segDx, segDy);
        if (segLen >= 8) {
            var ux = -segDy / segLen;
            var uy = segDx / segLen;
            var ctrl = {
                x: _clamp((pFromM.x + pToM.x) * 0.5 + ux * segLen * 0.18, 12, width - 12),
                y: _clamp((pFromM.y + pToM.y) * 0.5 + uy * segLen * 0.18, minArrowY, Math.max(minArrowY, height - 12))
            };
            var endAng = Math.atan2(pToM.y - ctrl.y, pToM.x - ctrl.x);
            var hLen = Math.max(8, Math.min(13, segLen * 0.16));

            ctx.save();
            ctx.strokeStyle = _rgba(colActive, 0.82);
            ctx.fillStyle = _rgba(colActive, 0.88);
            ctx.lineWidth = 1.9;
            ctx.setLineDash([6, 4]);
            ctx.beginPath();
            ctx.moveTo(pFromM.x, pFromM.y);
            ctx.quadraticCurveTo(ctrl.x, ctrl.y, pToM.x, pToM.y);
            ctx.stroke();
            ctx.setLineDash([]);

            ctx.beginPath();
            ctx.moveTo(pToM.x, pToM.y);
            ctx.lineTo(pToM.x - hLen * Math.cos(endAng - 0.48), pToM.y - hLen * Math.sin(endAng - 0.48));
            ctx.lineTo(pToM.x - hLen * Math.cos(endAng + 0.48), pToM.y - hLen * Math.sin(endAng + 0.48));
            ctx.closePath();
            ctx.fill();
            ctx.restore();
        }
    }

    // Numbered Interactive Step Anchor Pins placed in clean outer margins (never covering the 3D body)
    var pinHitZones = [];
    var minPinY = Math.max(18, topSafe + 14);
    var maxPinY = Math.max(minPinY, height - 18);
    var maxPins = Math.min(pins.length, 6);
    var bbox = (anchorsObj && Array.isArray(anchorsObj.subjectBbox) && anchorsObj.subjectBbox.length >= 4)
        ? anchorsObj.subjectBbox
        : [0.22, 0.06, 0.78, 0.94];
    var bodyLeft = mRect.x + _clamp(Number(bbox[0]) || 0.22, 0.04, 0.85) * mRect.w;
    var bodyRight = mRect.x + _clamp(Number(bbox[2]) || 0.78, 0.15, 0.96) * mRect.w;
    var bodyMidX = (bodyLeft + bodyRight) * 0.5;
    var leftRailX = _clamp(Math.min(bodyLeft - 22, mRect.x + 18), 18, Math.max(18, bodyLeft - 14));
    var rightRailX = _clamp(Math.max(bodyRight + 22, mRect.x + mRect.w - 18), Math.min(width - 18, bodyRight + 14), width - 18);

    var leftBucket = [];
    var rightBucket = [];
    var fallbackBucket = [];

    for (var pi = 0; pi < maxPins; pi++) {
        var pin = pins[pi];
        var baseP = null;
        var drawAnchorConnector = false;

        if (anchorsObj && anchorsObj.anchors) {
            var aMap = anchorsObj.anchors;
            var normAnchor = aMap[pin.joint] || aMap.shoulder || aMap.chest || [0.5, 0.42];
            baseP = mapNormPt(normAnchor);
            drawAnchorConnector = true;
        } else {
            fallbackBucket.push({
                pi: pi,
                pin: pin,
                baseP: null,
                drawAnchorConnector: false,
                onRight: false,
                px: 18,
                py: _clamp(Math.max(22, topSafe + 16) + pi * 26, minPinY, maxPinY)
            });
            continue;
        }

        var assignRight = baseP.x > bodyMidX;
        var rec = {
            pi: pi,
            pin: pin,
            baseP: baseP,
            drawAnchorConnector: drawAnchorConnector,
            onRight: assignRight,
            px: assignRight ? rightRailX : leftRailX,
            py: _clamp(baseP.y, minPinY, maxPinY)
        };
        if (assignRight)
            rightBucket.push(rec);
        else
            leftBucket.push(rec);
    }

    while (leftBucket.length > 3 && rightBucket.length < 2) {
        leftBucket.sort(function(a, b) { return b.baseP.x - a.baseP.x; });
        var mvR = leftBucket.shift();
        mvR.onRight = true;
        mvR.px = rightRailX;
        rightBucket.push(mvR);
    }
    while (rightBucket.length > 3 && leftBucket.length < 2) {
        rightBucket.sort(function(a, b) { return a.baseP.x - b.baseP.x; });
        var mvL = rightBucket.shift();
        mvL.onRight = false;
        mvL.px = leftRailX;
        leftBucket.push(mvL);
    }

    function resolvePinStack(bucket) {
        bucket.sort(function(a, b) { return a.py - b.py || a.pi - b.pi; });
        var gapY = 28;
        if (bucket.length === 0)
            return;
        bucket[0].py = _clamp(bucket[0].py, minPinY, maxPinY);
        for (var k = 1; k < bucket.length; k++) {
            if (bucket[k].py < bucket[k - 1].py + gapY)
                bucket[k].py = bucket[k - 1].py + gapY;
        }
        var last = bucket[bucket.length - 1];
        if (last.py > maxPinY)
            last.py = maxPinY;
        for (var rev = bucket.length - 2; rev >= 0; rev--) {
            var maxAllowed = bucket[rev + 1].py - gapY;
            if (bucket[rev].py > maxAllowed)
                bucket[rev].py = Math.max(minPinY, maxAllowed);
        }
    }
    resolvePinStack(leftBucket);
    resolvePinStack(rightBucket);

    var allPinsToDraw = fallbackBucket.concat(leftBucket, rightBucket);
    allPinsToDraw.sort(function(a, b) { return a.pi - b.pi; });

    for (var pdi = 0; pdi < allPinsToDraw.length; pdi++) {
        var pRec = allPinsToDraw[pdi];
        var curIdx = pRec.pi;
        var curPin = pRec.pin;
        var curBaseP = pRec.baseP;
        var px = Math.round(pRec.px);
        var py = Math.round(pRec.py);
        var isCurrent = curIdx === activeStep;
        var r = isCurrent ? 11.5 : 9.5;

        ctx.save();
        if (pRec.drawAnchorConnector && curBaseP) {
            var badgeEdgeX = pRec.onRight ? (px - r) : (px + r);
            var elbowX = pRec.onRight
                ? Math.min(badgeEdgeX - 8, (badgeEdgeX + curBaseP.x) * 0.5)
                : Math.max(badgeEdgeX + 8, (badgeEdgeX + curBaseP.x) * 0.5);
            if ((pRec.onRight && elbowX < curBaseP.x) || (!pRec.onRight && elbowX > curBaseP.x))
                elbowX = (badgeEdgeX + curBaseP.x) * 0.5;

            ctx.beginPath();
            ctx.moveTo(curBaseP.x, curBaseP.y);
            ctx.lineTo(elbowX, py);
            ctx.lineTo(badgeEdgeX, py);
            ctx.strokeStyle = _rgba(isCurrent ? colActive : colAccent, isCurrent ? 0.85 : 0.42);
            ctx.lineWidth = isCurrent ? 1.5 : 1.0;
            ctx.stroke();

            ctx.beginPath();
            ctx.arc(curBaseP.x, curBaseP.y, 3.0, 0, Math.PI * 2);
            ctx.fillStyle = _rgba(isCurrent ? colActive : colAccent, 0.90);
            ctx.fill();
        }

        ctx.beginPath();
        ctx.arc(px, py, r, 0, Math.PI * 2);
        ctx.fillStyle = _rgba(isCurrent ? colActive : colPinBg, 0.96);
        ctx.fill();
        ctx.strokeStyle = _rgba(isCurrent ? colFg : colAccent, 0.92);
        ctx.lineWidth = isCurrent ? 2.0 : 1.3;
        ctx.stroke();

        ctx.font = "700 10px sans-serif";
        ctx.fillStyle = _rgba(isCurrent ? colPinBg : colFg, 0.98);
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(String(curPin.number), px, py + 0.5);
        ctx.restore();

        pinHitZones.push({
            index: curIdx,
            x: px,
            y: py,
            r: r + 6
        });
    }

    return {
        pinHitZones: pinHitZones,
        pins: pins,
        activeCue: pins[activeStep] ? pins[activeStep].text : ""
    };
}

function hitTestPin(hitResult, x, y) {
    if (!hitResult || !Array.isArray(hitResult.pinHitZones))
        return -1;
    var bestIdx = -1;
    var bestDist = 1e9;
    for (var i = 0; i < hitResult.pinHitZones.length; i++) {
        var h = hitResult.pinHitZones[i];
        var d = Math.hypot(x - h.x, y - h.y);
        if (d <= h.r && d < bestDist) {
            bestDist = d;
            bestIdx = h.index;
        }
    }
    return bestIdx;
}
