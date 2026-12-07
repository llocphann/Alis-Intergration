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

function resolveArchetypeKey(exerciseMeta) {
    var m = exerciseMeta || {};
    var text = (String(m.name || "") + " " + String(m.title || "")).toLowerCase();
    var cat = String(m.category || "").toLowerCase();
    if (!text.trim())
        text = cat;
    var equip = String(m.equipment || "").toLowerCase();
    var pri = Array.isArray(m.primaryMuscles)
        ? m.primaryMuscles.join(" ").toLowerCase()
        : String(m.primaryMuscles || m.muscleGroup || "").toLowerCase();

    // 0. Stretching / SMR / mobility always resolves to mobility_stretch before strength keyword checks
    if (/stretch|mobility/.test(cat) || /\b(stretch|stretches|smr|foam roll|myofascial|mobility)\b/.test(text))
        return "mobility_stretch";

    var textExplicitBar = /\b(barbell|ez[- ]?bar|e-z|smith|trap bar|hex bar|cambered|olympic)\b/.test(text);
    var textExplicitDb = /\b(dumbb?ell|db)\b/.test(text);
    var textExplicitKb = /\b(kettlebell|kb)\b/.test(text);
    var textExplicitNonFree = /\b(cable|machine|body ?only|bodyweight|medicine ball|trx|ring|rings)\b/.test(text);
    var equipIsBarbell = /\b(barbell|e-z curl bar|ez[- ]?bar)\b/.test(equip);
    var hasBodyOnly = /\b(body ?only|bodyweight)\b/.test(equip) || /\b(body ?only|bodyweight)\b/.test(text);
    var hasDumbbell = textExplicitDb || (!textExplicitBar && !textExplicitKb && !textExplicitNonFree && /\bdumbb?ell\b/.test(equip));
    var hasBarbell = textExplicitBar || (!textExplicitDb && !textExplicitKb && !textExplicitNonFree && equipIsBarbell);
    var hasKettlebell = textExplicitKb || (!textExplicitBar && !textExplicitDb && !textExplicitNonFree && /\bkettlebell\b/.test(equip));
    var isSingleArm = /\b(one[- ]?arm|single[- ]?arm|1[- ]?arm|unilateral|meadows|kroc|lawnmower|tripod)\b/.test(text);

    // 1. Calisthenics skills, specialty holds & traps/shrugs (shrug before calf for Calf-Machine Shoulder Shrug)
    if (/\bl-?sit\b|\bv-?sit\b|tuck planche|support hold/.test(text))
        return "l_sit";
    if (/handstand|pike push-?up|wall walk|\bhspu\b/.test(text))
        return "handstand_pushup";
    if (/pistol|shrimp squat|single[- ]leg squat|skater squat/.test(text))
        return "pistol_squat";
    if (/inverted row|australian pull|bodyweight.*row|suspended row|ring row|front lever/.test(text))
        return "inverted_row";
    if (/\bdead hang\b/.test(text))
        return "dead_hang";
    if (/\bshrugs?\b|trap raise|farmer'?s? walk|farmer carry/.test(text))
        return "shrug";
    if (/\bside bridge\b|\bside plank\b/.test(text))
        return "plank_hold";

    // 2. Hamstrings, glutes & calves
    if (/nordic|leg curl|glute ham|hamstring curl/.test(text))
        return "leg_curl_nordic";
    if (/hip thrust|glute bridge|glute kickback|one[- ]legged.*kickback|donkey kick|pull through|frog pump|\bbridge\b/.test(text))
        return "hip_thrust";
    if (/\bcalf\b|\bcalves\b/.test(text))
        return "calf_raise";

    // 3. Pullovers & vertical pulling (allow space in "Pull Ups" / "Chin Ups" and Gironda/Mixed-Grip Chins)
    if (/\bpull[- ]?overs?\b/.test(text))
        return "dumbbell_pullover";
    if (/pulldown|pull[- ]?down/.test(text) && !/pull[- ]?ups?\//.test(text))
        return "lat_pulldown";
    if (/pull[- ]?ups?|pullups?|chin[- ]?ups?|chinups?|muscle[- ]?ups?/.test(text)
        || (/\bchins?\b/.test(text) && !/\bto chin\b/.test(text)))
        return "pullup_lat";

    // 4. Rear delts, face pulls, front & lateral raises (rear-delt before external rotation & upright.*row before cable row)
    if (/rear[- ]delt|reverse flye?s?|reverse machine flye?s?|reverse pec|back flye?s?|bent[- ]?over.*(lateral|flye?s?|rear)|pull[- ]?apart|band pull/.test(text))
        return "rear_delt_fly";
    if (/face pull|external rotation|internal rotation/.test(text))
        return "face_pull";
    if ((/\b(front|incline shoulder)\b.*\braises?\b|straight raises? on incline|\b(single )?dumbb?ell raises?\b/.test(text))
        && !/\b(leg|knee|calf|hip|rear|lateral)\b/.test(text))
        return "front_raise";
    if (/lateral raise|side laterals?|y-?raise|side raise|upright.*row|deltoid raise|scaption|cuban press|power partials/.test(text)
        || (/\biron cross\b/.test(text) && !/cable/.test(text) && !/chest/.test(pri)))
        return "lateral_raise";

    // 5. Horizontal pulling: One-Arm Dumbbell Row, Seated/Cable Row, Two-Arm Dumbbell Row, Barbell/Bent Row
    if (isSingleArm && (/\brows?\b|\brow\b|kroc|meadows|lawnmower/.test(text)) && !/\bseated\b.*\bcable\b/.test(text))
        return "one_arm_dumbbell_row";
    if (/seated.*row|cable row|low row|machine row|v-?bar row/.test(text))
        return "seated_cable_row";
    if ((/\brows?\b|\brow\b|seal row/.test(text)) && (hasDumbbell || hasKettlebell || /renegade/.test(text)) && !textExplicitBar)
        return "dumbbell_row_bent";
    if (/\brows?\b|\brow\b|t-?bar|pendlay|meadows|kroc|seal row|bench pull/.test(text))
        return "row_bent";

    // 6. Push-ups & squats before generic tricep/dip (fixes "Push-Ups - Close Triceps Position", "Body-Up", "Body Tricep Press", "Jerk Dip Squat")
    if (/push[- ]?ups?|pushups?|\bbody[- ]?up\b|\bbody tricep press\b|\bisometric wipers\b/.test(text))
        return "pushup";
    if (/bulgarian|split squat|lunge|step[- ]?up/.test(text))
        return "split_squat";
    if (/goblet squat/.test(text))
        return "goblet_squat";
    if (/squat|wall sit|thruster|leg press|leg extension|sissy/.test(text)) {
        if (/squat/.test(text) && !/wall sit|sissy|bodyweight|air squat|jump squat/.test(text)) {
            if ((hasDumbbell || hasKettlebell) && !textExplicitBar)
                return "goblet_squat";
            if (hasBarbell || /back squat|front squat|box squat|zercher|hack squat|overhead squat|pause squat|smith|safety bar/.test(text))
                return "barbell_squat";
        }
        return "squat";
    }
    if (/\bdips?\b/.test(text))
        return "dip";

    // 7. Lying skull-crusher / tricep extensions before generic bench/close-grip press
    if (/skull\s?crusher|lying.*tricep|decline.*tricep|tate press|jm press/.test(text))
        return "skull_crusher";

    // 7b. Bench / incline / floor pressing before generic tricep (keep barbell decline bench on barbell bench_press)
    if (/\bincline\b.*\b(bench|press|chest)\b/.test(text) && !/curl|row|raise|flye?s?|pull|tricep|skull/.test(text))
        return "incline_press";
    if (/\bdecline\b.*\b(bench|press|chest)\b/.test(text) && !/curl|row|raise|flye?s?|pull|tricep|skull/.test(text))
        return hasBarbell ? "bench_press" : "incline_press";
    if (/bench press|floor press|chest press|guillotine|svend press|hex press|board press|pin press|close[- ]grip.*(dumbb?ell|barbell|ez[- ]?bar).*press/.test(text)) {
        if (hasDumbbell && !textExplicitBar)
            return "dumbbell_bench_press";
        return "bench_press";
    }

    // 8. Tricep & bicep isolation (kickback, bent-over tricep ext, overhead extension, curls, pushdown)
    if (/kickback|bent[- ]?over.*triceps?.*extension/.test(text))
        return "tricep_kickback";
    if ((/(overhead|standing|seated|one[- ]?arm|two[- ]?arm|kneeling|dumbb?ell).*(triceps?|extension)|triceps?.*(overhead|press)|french press/.test(text))
        && !/pushdown|pressdown|push[- ]?up|dip|back extension|leg extension|hyperextension|hip extension/.test(text))
        return "overhead_tricep_extension";
    if (/\bcurls?\b|\bcurl\b|preacher/.test(text)) {
        if (hasBarbell && !hasDumbbell)
            return "barbell_curl";
        return "bicep_curl";
    }
    if (/tricep|pushdown|pressdown/.test(text))
        return "tricep_pushdown";

    // 9. Chest flyes & overhead/shoulder presses
    if (/pec deck|chest fly|cable crossover|cross ?over|cable iron cross|dumbb?ell fly|butterfly|around the world|\bflye?s?\b/.test(text))
        return "chest_fly";
    if (/overhead press|military press|shoulder press|landmine press|arnold|push press|\bjerk\b|bradford|z[- ]press|viking press|kettlebell press/.test(text)) {
        if ((hasDumbbell || hasKettlebell || /arnold/.test(text)) && !textExplicitBar)
            return "dumbbell_shoulder_press";
        return "overhead_press";
    }

    // 10. Kettlebell swing, hip hinge, deadlifts (including plural "Deadlifts")
    if (/kettlebell swing|\bkb swing\b|russian swing|american swing/.test(text))
        return "kettlebell_swing";
    if (/romanian|rdl|stiff[- ]leg|straight[- ]leg.*deadlift|good morning|hyperextension|back extension/.test(text))
        return "hinge_rdl";
    if (/\bdeadlifts?\b|rack pull|sumo pull|trap bar|\bclean\b|\bsnatch\b/.test(text))
        return "deadlift";

    // 11. Core, cardio & mobility
    if (/ab roller|rollout|ab wheel/.test(text))
        return "ab_wheel";
    if (/crunch|sit[- ]?ups?|situps?|v[- ]?up|jackknife|bicycle|toe touch|heel toucher|cocoon|ab tuck|decline ab|stomach vacuum/.test(text)
        && !/\bcable\b/.test(text))
        return "crunch_situp";
    if (/woodchop|wood chop|pallof|russian twist|oblique|windmill|side bend|torso twist/.test(text))
        return "woodchopper";
    if (/scissors? jump/.test(text) || /plyometric/.test(cat))
        return "cardio_run_cycle";
    if (/leg raise|dragon flag|toes? to bar|knee(\/hip)? raise|hip raise on parallel|flutter|scissor/.test(text))
        return "leg_raise_dragon";
    if (/plank|dead bug|hollow body|bird dog/.test(text))
        return "plank_hold";
    if (/run|jog|cycl|bike|rowing|jump rope|rope jump|burpee|cardio|sprint|sled|mountain climber|box jump|jumping jack|\bjump\b|elliptical|stairmaster/.test(text))
        return "cardio_run_cycle";
    if (/thoracic|wall slide|90-90|pigeon|hip flexor|cat cow|cobra/.test(text))
        return "mobility_stretch";

    // 12. Muscle & category fallbacks
    if (/cardio/.test(cat))
        return "cardio_run_cycle";
    if (/quadriceps|adductors|abductors/.test(pri))
        return "squat";
    if (/glutes/.test(pri))
        return "hip_thrust";
    if (/hamstrings/.test(pri))
        return "leg_curl_nordic";
    if (/calves/.test(pri))
        return "calf_raise";
    if (/lats|middle back/.test(pri))
        return hasDumbbell ? "dumbbell_row_bent" : "row_bent";
    if (/lower back/.test(pri))
        return "hinge_rdl";
    if (/traps|neck/.test(pri))
        return "shrug";
    if (/shoulders/.test(pri))
        return hasDumbbell ? "dumbbell_shoulder_press" : "overhead_press";
    if (/biceps|forearms/.test(pri))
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
    if (cat === "cardio")
        return "cardio_run_cycle";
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

    var pins = [];
    var prevSlotIdx = -1;
    for (var s = 0; s < cleanSteps.length; s++) {
        var stepText = cleanSteps[s];
        var low = stepText.toLowerCase();
        var phase = cleanSteps.length <= 1 ? 0.5 : (s / (cleanSteps.length - 1));
        var joint = s === 0 ? arch.zoneMap.setup : (s === cleanSteps.length - 1 ? arch.zoneMap.peak : arch.zoneMap.mid);

        // Compute static 3D sprite-sheet frame phase for each instructional cue (12-frame loop: 0=start, 6=peak, 9=return)
        var sheetPhase = 0.0;
        if (s === 0) {
            sheetPhase = 0.0;
        } else if (/\b(repeat|recommended|desired amount|switch sides|other side|next rep)\b/.test(low)) {
            sheetPhase = 2.0 / 12.0;
        } else if (/\b(go back|return|lower back|back slowly|descend slowly|reverse|uncoil|starting position)\b/.test(low)) {
            sheetPhase = 9.0 / 12.0;
        } else if (/\b(raise|pull|press|push|lift|squeeze|hold|peak|contract|curl|extend|drive|squat|lunge|drop|lower toward|reach|twist|rotate|hinge)\b/.test(low)) {
            sheetPhase = 6.0 / 12.0;
        } else {
            sheetPhase = _clamp((s / Math.max(1, cleanSteps.length - 1)) * 0.5, 0.0, 0.75);
        }
        var candIdx = Math.round(sheetPhase * 12) % 12;
        if (s > 0 && candIdx === prevSlotIdx && cleanSteps.length <= 8) {
            candIdx = (prevSlotIdx + 2) % 12;
            sheetPhase = candIdx / 12.0;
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
    var phase = _clamp(Number(options.phase) || 0, 0, 1);
    var smoothT = 0.5 - 0.5 * Math.cos(phase * Math.PI * 2);

    var built = buildStepPins(options.exerciseMeta, options.steps);
    var arch = built.archetype;
    var pins = built.pins;
    var activeStep = Math.max(0, Math.min(pins.length - 1, Number(options.activeStepIndex) || 0));
    var showCues = options.showCues !== false;

    // If paused on user-selected step, smoothly pose near that step's phase when requested
    var poseT = options.playing === false && pins[activeStep]
        ? pins[activeStep].phase
        : smoothT;
    var pose = _lerpPose(arch.poses[0], arch.poses[1], poseT);

    var colFg = _parseColor(options.figureColor, { r: 215, g: 220, b: 228, a: 1 });
    var colMuted = _parseColor(options.mutedColor, { r: 120, g: 132, b: 152, a: 1 });
    var colAccent = _parseColor(options.accentColor, { r: 88, g: 168, b: 228, a: 1 });
    var colActive = _parseColor(options.activeColor, { r: 224, g: 98, b: 82, a: 1 });
    var colPinBg = _parseColor(options.pinBgColor, { r: 26, g: 31, b: 42, a: 0.95 });

    var stageW = width;
    var stageH = height;
    var scale = Math.min(stageW * 0.62, stageH * 0.72);
    var cx = stageW * 0.5;
    var cy = stageH * 0.50;

    function pt(xy) {
        return { x: cx + xy[0] * scale, y: cy + xy[1] * scale };
    }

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

    if (!options.overlayOnly) {
    // Minimalist flat reference horizon + simple prop silhouette (zero busy scenery!)
    ctx.save();
    ctx.strokeStyle = _rgba(colMuted, 0.28);
    ctx.lineWidth = 1.5;
    var floorY = cy + 0.57 * scale;
    ctx.beginPath();
    ctx.moveTo(cx - scale * 0.85, floorY);
    ctx.lineTo(cx + scale * 0.85, floorY);
    ctx.stroke();

    // Equipment prop (minimalist line-art)
    ctx.strokeStyle = _rgba(colMuted, 0.55);
    ctx.lineWidth = 2.4;
    if (arch.prop === "bench_bar" || arch.prop === "bench_floor" || arch.prop === "bench_line") {
        var by = cy + 0.26 * scale;
        ctx.beginPath();
        ctx.moveTo(cx - 0.36 * scale, by);
        ctx.lineTo(cx + 0.22 * scale, by);
        ctx.moveTo(cx - 0.30 * scale, by);
        ctx.lineTo(cx - 0.30 * scale, floorY);
        ctx.moveTo(cx + 0.16 * scale, by);
        ctx.lineTo(cx + 0.16 * scale, floorY);
        ctx.stroke();
    } else if (arch.prop === "incline_bench_bar") {
        ctx.beginPath();
        ctx.moveTo(cx - 0.34 * scale, cy - 0.10 * scale);
        ctx.lineTo(cx + 0.14 * scale, cy + 0.32 * scale);
        ctx.moveTo(cx - 0.22 * scale, cy + 0.02 * scale);
        ctx.lineTo(cx - 0.22 * scale, floorY);
        ctx.stroke();
    } else if (arch.prop === "overhead_bar") {
        var barY = cy - 0.52 * scale;
        ctx.beginPath();
        ctx.moveTo(cx - 0.45 * scale, barY);
        ctx.lineTo(cx + 0.45 * scale, barY);
        ctx.stroke();
    } else if (arch.prop === "dip_bars") {
        ctx.beginPath();
        ctx.moveTo(cx - 0.26 * scale, cy + 0.14 * scale);
        ctx.lineTo(cx + 0.20 * scale, cy + 0.14 * scale);
        ctx.moveTo(cx - 0.22 * scale, cy + 0.14 * scale);
        ctx.lineTo(cx - 0.22 * scale, floorY);
        ctx.moveTo(cx + 0.16 * scale, cy + 0.14 * scale);
        ctx.lineTo(cx + 0.16 * scale, floorY);
        ctx.stroke();
    } else if (arch.prop === "cable_high") {
        ctx.beginPath();
        ctx.moveTo(cx - 0.62 * scale, cy - 0.56 * scale);
        ctx.lineTo(cx - 0.62 * scale, floorY);
        ctx.stroke();
        var hPt = pt(pose.hand);
        ctx.beginPath();
        ctx.setLineDash([4, 3]);
        ctx.moveTo(cx - 0.62 * scale, cy - 0.32 * scale);
        ctx.lineTo(hPt.x, hPt.y);
        ctx.stroke();
        ctx.setLineDash([]);
    } else if (arch.prop === "floor_bench_rear") {
        ctx.beginPath();
        ctx.moveTo(cx - 0.48 * scale, cy + 0.32 * scale);
        ctx.lineTo(cx - 0.28 * scale, cy + 0.32 * scale);
        ctx.lineTo(cx - 0.38 * scale, floorY);
        ctx.stroke();
    } else if (arch.prop === "block") {
        ctx.fillStyle = _rgba(colMuted, 0.28);
        ctx.fillRect(cx - 0.10 * scale, cy + 0.50 * scale, 0.28 * scale, 0.07 * scale);
    }
    ctx.restore();

    // Human skeleton limb painter
    function drawLimb(k0, k1, widthPx, col, alpha) {
        if (!pose[k0] || !pose[k1])
            return;
        var a = pt(pose[k0]);
        var b = pt(pose[k1]);
        ctx.save();
        ctx.strokeStyle = _rgba(col, alpha);
        ctx.lineWidth = widthPx;
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.moveTo(a.x, a.y);
        ctx.lineTo(b.x, b.y);
        ctx.stroke();
        ctx.restore();
    }

    var limbBaseW = Math.max(4.0, scale * 0.055);
    // Back limbs if distinct
    if (pose.kneeBack && pose.footBack) {
        drawLimb("hip", "kneeBack", limbBaseW * 0.9, colMuted, 0.70);
        drawLimb("kneeBack", "footBack", limbBaseW * 0.8, colMuted, 0.70);
    }
    if (pose.elbowR && pose.handR) {
        drawLimb("shoulder", "elbowR", limbBaseW * 0.82, colMuted, 0.72);
        drawLimb("elbowR", "handR", limbBaseW * 0.72, colMuted, 0.72);
    }

    // Core spine, legs, arms
    drawLimb("hip", "knee", limbBaseW * 1.05, colFg, 0.92);
    drawLimb("knee", "foot", limbBaseW * 0.88, colFg, 0.92);
    drawLimb("hip", "shoulder", limbBaseW * 1.25, colFg, 0.96);
    drawLimb("shoulder", "neck", limbBaseW * 0.85, colFg, 0.96);
    drawLimb("shoulder", "elbow", limbBaseW * 0.88, colAccent, 0.95);
    drawLimb("elbow", "hand", limbBaseW * 0.78, colAccent, 0.95);

    // Barbell / Dumbbell plate on propA-propB
    if (pose.propA) {
        var pa = pt(pose.propA);
        ctx.save();
        ctx.fillStyle = _rgba(colActive, 0.92);
        ctx.beginPath();
        ctx.arc(pa.x, pa.y, Math.max(5.5, limbBaseW * 1.15), 0, Math.PI * 2);
        ctx.fill();
        ctx.strokeStyle = _rgba(colFg, 0.85);
        ctx.lineWidth = 1.5;
        ctx.stroke();
        ctx.restore();
    }

    // Head circle
    var hd = pt(pose.head);
    ctx.save();
    ctx.fillStyle = _rgba(colFg, 0.94);
    ctx.beginPath();
    ctx.arc(hd.x, hd.y, Math.max(7, scale * 0.088), 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
    }

    // Movement vector arrows (clean mode uses archetype arrows; overlay mode uses calibrated anchors.motionArrow)
    var topSafe = Math.max(0, Number(options.topInset) || 0);
    if (showCues && options.overlayOnly && anchorsObj && anchorsObj.motionArrow && anchorsObj.motionArrow.from && anchorsObj.motionArrow.to) {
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
    } else if (!options.overlayOnly && showCues && arch.arrows) {
        for (var ai = 0; ai < arch.arrows.length; ai++) {
            var arr = arch.arrows[ai];
            var pFrom = pt(arr.from);
            var pTo = pt(arr.to);
            var ang = Math.atan2(pTo.y - pFrom.y, pTo.x - pFrom.x);
            var headLen = Math.max(7, scale * 0.065);

            ctx.save();
            ctx.strokeStyle = _rgba(colActive, 0.88);
            ctx.fillStyle = _rgba(colActive, 0.92);
            ctx.lineWidth = 2.0;
            ctx.setLineDash([5, 4]);
            ctx.beginPath();
            ctx.moveTo(pFrom.x, pFrom.y);
            ctx.lineTo(pTo.x, pTo.y);
            ctx.stroke();
            ctx.setLineDash([]);

            // Forward arrowhead
            ctx.beginPath();
            ctx.moveTo(pTo.x, pTo.y);
            ctx.lineTo(pTo.x - headLen * Math.cos(ang - 0.48), pTo.y - headLen * Math.sin(ang - 0.48));
            ctx.lineTo(pTo.x - headLen * Math.cos(ang + 0.48), pTo.y - headLen * Math.sin(ang + 0.48));
            ctx.closePath();
            ctx.fill();

            if (arr.bi) {
                var angRev = ang + Math.PI;
                ctx.beginPath();
                ctx.moveTo(pFrom.x, pFrom.y);
                ctx.lineTo(pFrom.x - headLen * Math.cos(angRev - 0.48), pFrom.y - headLen * Math.sin(angRev - 0.48));
                ctx.lineTo(pFrom.x - headLen * Math.cos(angRev + 0.48), pFrom.y - headLen * Math.sin(angRev + 0.48));
                ctx.closePath();
                ctx.fill();
            }

            if (arr.label && width >= 220) {
                var mx = (pFrom.x + pTo.x) * 0.5;
                var my = (pFrom.y + pTo.y) * 0.5 - 10;
                ctx.font = "600 10px sans-serif";
                ctx.textAlign = "center";
                ctx.textBaseline = "bottom";
                ctx.fillStyle = _rgba(colActive, 0.95);
                ctx.fillText(arr.label, _clamp(mx, 44, width - 44), Math.max(14, my));
            }
            ctx.restore();
        }
    }

    // Numbered Interactive Step Anchor Pins placed in clean outer margins (never covering the 3D body)
    var pinHitZones = [];
    var minPinY = Math.max(18, topSafe + 14);
    var maxPinY = Math.max(minPinY, height - 18);
    if (showCues) {
        var maxPins = Math.min(pins.length, 6);
        var bbox = (anchorsObj && Array.isArray(anchorsObj.subjectBbox) && anchorsObj.subjectBbox.length >= 4)
            ? anchorsObj.subjectBbox
            : [0.22, 0.06, 0.78, 0.94];
        var bodyLeft = options.overlayOnly
            ? (mRect.x + _clamp(Number(bbox[0]) || 0.22, 0.04, 0.85) * mRect.w)
            : (cx - scale * 0.42);
        var bodyRight = options.overlayOnly
            ? (mRect.x + _clamp(Number(bbox[2]) || 0.78, 0.15, 0.96) * mRect.w)
            : (cx + scale * 0.42);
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

            if (options.overlayOnly && anchorsObj && anchorsObj.anchors) {
                var aMap = anchorsObj.anchors;
                var normAnchor = aMap[pin.joint] || aMap.shoulder || aMap.chest || [0.5, 0.42];
                baseP = mapNormPt(normAnchor);
                drawAnchorConnector = true;
            } else if (options.overlayOnly) {
                // Fallback left-edge pin rail when real photo lacks calibrated anchors JSON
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
            } else {
                var jxy = pose[pin.joint] || pose.shoulder || [0, 0];
                baseP = pt(jxy);
                drawAnchorConnector = true;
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

        // Balance rails only if one side gets crowded while the opposite rail is under-utilized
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
            // Thin outer-to-joint elbow leader line (keeps 3D figure uncovered)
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

                if (options.overlayOnly) {
                    ctx.beginPath();
                    ctx.arc(curBaseP.x, curBaseP.y, 3.0, 0, Math.PI * 2);
                    ctx.fillStyle = _rgba(isCurrent ? colActive : colAccent, 0.90);
                    ctx.fill();
                }
            }

            // Pin circle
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
