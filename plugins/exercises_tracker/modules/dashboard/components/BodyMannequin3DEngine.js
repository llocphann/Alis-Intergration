.pragma library

// 3D-projected anatomical mannequin & circumference ring renderer for QtQuick Canvas 2D.
// Supports 360-degree yaw/pitch rotation, depth-sorted front/back occlusion,
// male/female anatomical proportions, muscle highlighting, and 3D measurement bands.

function _clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

function _degToRad(deg) {
    return (Number(deg) || 0) * Math.PI / 180.0;
}

function _parseColor(input, fallback) {
    var s = String(input || "").trim();
    if (!s)
        return fallback || { r: 120, g: 130, b: 145, a: 1 };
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
    return fallback || { r: 120, g: 130, b: 145, a: 1 };
}

function _rgba(c, alphaOverride) {
    var r = Math.round(_clamp(c.r, 0, 232));
    var g = Math.round(_clamp(c.g, 0, 232));
    var b = Math.round(_clamp(c.b, 0, 232));
    var a = _clamp(alphaOverride !== undefined ? alphaOverride : (c.a !== undefined ? c.a : 1), 0, 1);
    return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")";
}

function _mixRgb(c1, c2, t) {
    var k = _clamp(t, 0, 1);
    return {
        r: c1.r + (c2.r - c1.r) * k,
        g: c1.g + (c2.g - c1.g) * k,
        b: c1.b + (c2.b - c1.b) * k,
        a: 1
    };
}

function _shadeColor(baseRgb, lightDot, alpha) {
    // Keep brightness strictly below 235 to avoid blown-out white pixels.
    var dark = _mixRgb(baseRgb, { r: 18, g: 22, b: 30, a: 1 }, 0.48);
    var lit = _mixRgb(baseRgb, { r: 226, g: 230, b: 234, a: 1 }, 0.24);
    var t = _clamp(0.42 + lightDot * 0.56, 0, 1);
    var out = t < 0.5 ? _mixRgb(dark, baseRgb, t * 2.0) : _mixRgb(baseRgb, lit, (t - 0.5) * 2.0);
    return _rgba(out, alpha);
}

var MUSCLE_ALIASES = {
    "abs": "abdominals",
    "abdominals": "abdominals",
    "rectus abdominis": "abdominals",
    "core": "abdominals",
    "obliques": "obliques",
    "waist": "abdominals",
    "abductors": "abductors",
    "hip abductors": "abductors",
    "adductors": "adductors",
    "inner thigh": "adductors",
    "biceps": "biceps",
    "bicep": "biceps",
    "triceps": "triceps",
    "tricep": "triceps",
    "arms": "biceps",
    "forearms": "forearms",
    "forearm": "forearms",
    "chest": "chest",
    "pecs": "chest",
    "pectorals": "chest",
    "pectoralis": "chest",
    "shoulders": "shoulders",
    "shoulder": "shoulders",
    "delts": "shoulders",
    "deltoids": "shoulders",
    "anterior deltoid": "shoulders",
    "lateral deltoid": "shoulders",
    "rear deltoid": "shoulders",
    "traps": "traps",
    "trapezius": "traps",
    "neck": "traps",
    "lats": "lats",
    "latissimus dorsi": "lats",
    "middle back": "middle back",
    "mid back": "middle back",
    "upper back": "middle back",
    "rhomboids": "middle back",
    "lower back": "lower back",
    "erector spinae": "lower back",
    "back": "lats",
    "glutes": "glutes",
    "glute": "glutes",
    "gluteus maximus": "glutes",
    "hip": "glutes",
    "quadriceps": "quadriceps",
    "quads": "quadriceps",
    "quad": "quadriceps",
    "legs": "quadriceps",
    "hamstrings": "hamstrings",
    "hamstring": "hamstrings",
    "calves": "calves",
    "calf": "calves",
    "cardio": "quadriceps",
    "mobility": "shoulders"
};

function canonicalMuscle(raw) {
    var clean = String(raw || "").trim().toLowerCase().replace(/[_-]+/g, " ").replace(/\s+/g, " ");
    if (!clean)
        return "";
    if (MUSCLE_ALIASES[clean])
        return MUSCLE_ALIASES[clean];
    var keys = Object.keys(MUSCLE_ALIASES);
    for (var i = 0; i < keys.length; i++) {
        if (clean.indexOf(keys[i]) !== -1)
            return MUSCLE_ALIASES[keys[i]];
    }
    return clean;
}

function normalizeMuscleList(list) {
    var src = Array.isArray(list) ? list : (list ? String(list).split(",") : []);
    var seen = {};
    var out = [];
    for (var i = 0; i < src.length; i++) {
        var c = canonicalMuscle(src[i]);
        if (c && !seen[c]) {
            seen[c] = true;
            out.push(c);
        }
    }
    return out;
}

function _project(x, y, z, yawRad, pitchRad, cx, cy, scale) {
    var cyaw = Math.cos(yawRad);
    var syaw = Math.sin(yawRad);
    var cpitch = Math.cos(pitchRad);
    var spitch = Math.sin(pitchRad);

    // Rotate around Y axis (yaw: 0 = facing +Z toward viewer)
    var x1 = x * cyaw + z * syaw;
    var z1 = -x * syaw + z * cyaw;
    // Rotate around X axis (pitch)
    var y2 = y * cpitch - z1 * spitch;
    var z2 = y * spitch + z1 * cpitch;

    // Gentle perspective projection
    var persp = 4.2 / Math.max(1.8, 4.2 - z2 * 0.35);
    return {
        sx: cx + x1 * scale * persp,
        sy: cy + y2 * scale * persp,
        z: z2,
        persp: persp
    };
}

function _rotateNormal(nx, ny, nz, yawRad, pitchRad) {
    var cyaw = Math.cos(yawRad);
    var syaw = Math.sin(yawRad);
    var cpitch = Math.cos(pitchRad);
    var spitch = Math.sin(pitchRad);
    var x1 = nx * cyaw + nz * syaw;
    var z1 = -nx * syaw + nz * cyaw;
    var y2 = ny * cpitch - z1 * spitch;
    var z2 = ny * spitch + z1 * cpitch;
    return { x: x1, y: y2, z: z2 };
}

function _buildBodyProportions(gender, measurements) {
    var isFemale = String(gender || "").toLowerCase() === "female";
    var m = measurements && typeof measurements === "object" ? measurements : {};

    var refWaist = isFemale ? 70 : 80;
    var refHip = isFemale ? 95 : 94;
    var refChest = isFemale ? 88 : 98;
    var refShoulders = isFemale ? 98 : 114;
    var refNeck = isFemale ? 33 : 38;
    var refArm = isFemale ? 27 : 33;
    var refThigh = isFemale ? 53 : 56;
    var refCalf = isFemale ? 34 : 37;

    function ratioOr(val, refVal, minR, maxR) {
        var n = Number(val);
        if (!Number.isFinite(n) || n <= 0)
            return 1.0;
        return _clamp(n / refVal, minR, maxR);
    }

    var shR = ratioOr(m.shouldersCm, refShoulders, 0.84, 1.24);
    var chR = ratioOr(m.chestCm, refChest, 0.84, 1.26);
    var waR = ratioOr(m.waistCm, refWaist, 0.80, 1.38);
    var hiR = ratioOr(m.hipCm, refHip, 0.84, 1.32);
    var neR = ratioOr(m.neckCm, refNeck, 0.84, 1.24);
    var arR = ratioOr(m.armCm, refArm, 0.82, 1.32);
    var thR = ratioOr(m.thighCm, refThigh, 0.84, 1.30);
    var caR = ratioOr(m.calfCm, refCalf, 0.84, 1.26);

    return {
        isFemale: isFemale,
        neckRx: (isFemale ? 0.145 : 0.175) * neR,
        shoulderHalfSpan: (isFemale ? 0.455 : 0.545) * shR,
        chestRx: (isFemale ? 0.345 : 0.405) * chR,
        chestRz: (isFemale ? 0.24 : 0.235) * chR,
        waistRx: (isFemale ? 0.255 : 0.315) * waR,
        waistRz: (isFemale ? 0.195 : 0.225) * waR,
        hipRx: (isFemale ? 0.385 : 0.355) * hiR,
        hipRz: (isFemale ? 0.255 : 0.235) * hiR,
        armScale: (isFemale ? 0.86 : 1.0) * arR,
        thighScale: (isFemale ? 0.96 : 1.02) * thR,
        calfScale: (isFemale ? 0.90 : 1.0) * caR
    };
}

function _makeAnatomyPrimitives(props) {
    var parts = [];
    // Helper to add a 3D capsule/limb segment
    function seg(kind, muscle, side, p0, p1, r0, r1, depthBias) {
        parts.push({
            shape: "capsule",
            kind: kind,
            muscle: muscle,
            side: side,
            p0: p0,
            p1: p1,
            r0: r0,
            r1: r1,
            bias: depthBias || 0
        });
    }
    // Helper to add a 3D ellipsoid pad (muscle belly on front/back)
    function pad(muscle, side, center, rx, ry, rz, normalDir, bias) {
        parts.push({
            shape: "ellipsoid",
            kind: "muscle",
            muscle: muscle,
            side: side,
            c: center,
            rx: rx,
            ry: ry,
            rz: rz,
            n: normalDir,
            bias: bias || 0
        });
    }

    var shX = props.shoulderHalfSpan;
    var elbX = shX + 0.085;
    var wristX = shX + 0.145;
    var hipX = props.isFemale ? 0.205 : 0.195;
    var kneeX = hipX * 0.96;
    var ankleX = hipX * 0.90;

    // Skeleton / base body segments (silhouette always rendered underneath muscles)
    // Head
    pad("", "center", [0, -1.56, 0.01], 0.185, 0.235, 0.205, [0, 0, 1], 0);
    // Neck cylinder
    seg("base", "traps", "center", [0, -1.36, -0.01], [0, -1.16, -0.01], props.neckRx, props.neckRx * 1.12, 0);
    // Upper torso base (shoulders -> mid ribs)
    seg("base", "", "center", [0, -1.06, -0.02], [0, -0.58, 0.0], props.chestRx * 0.95, props.waistRx * 1.08, -0.04);
    // Lower torso base (waist -> pelvis)
    seg("base", "", "center", [0, -0.58, 0.0], [0, -0.10, -0.01], props.waistRx, props.hipRx, -0.03);

    // Shoulder / Arm / Leg base silhouettes
    for (var s = -1; s <= 1; s += 2) {
        var sd = s < 0 ? "L" : "R";
        // Upper arm
        seg("base", "", sd, [s * shX, -1.05, -0.02], [s * elbX, -0.46, 0.0], 0.145 * props.armScale, 0.118 * props.armScale, -0.01);
        // Forearm
        seg("base", "forearms", sd, [s * elbX, -0.44, 0.01], [s * wristX, 0.08, 0.05], 0.118 * props.armScale, 0.075 * props.armScale, 0);
        // Hand
        pad("", sd, [s * (wristX + 0.015), 0.20, 0.06], 0.065, 0.11, 0.045, [0, 0, 1], 0);

        // Thigh base
        seg("base", "", sd, [s * hipX, -0.04, 0.0], [s * kneeX, 0.72, 0.02], 0.205 * props.thighScale, 0.145 * props.thighScale, -0.01);
        // Lower leg base
        seg("base", "", sd, [s * kneeX, 0.76, 0.01], [s * ankleX, 1.46, -0.02], 0.138 * props.calfScale, 0.078 * props.calfScale, -0.01);
        // Foot
        pad("", sd, [s * ankleX, 1.56, 0.07], 0.082, 0.062, 0.145, [0, 0.2, 1], 0);
    }

    // ── Anatomical Muscle Overlays (Front, Side, Back in true 3D coords) ──
    // Traps (front collar + upper back diamond)
    pad("traps", "L", [-0.17, -1.16, -0.06], 0.15, 0.10, 0.11, [-0.2, -0.5, -0.8], 0.05);
    pad("traps", "R", [0.17, -1.16, -0.06], 0.15, 0.10, 0.11, [0.2, -0.5, -0.8], 0.05);
    pad("traps", "center", [0, -1.04, -0.15], 0.22, 0.18, 0.10, [0, 0, -1], 0.08);

    // Chest (pectorals front)
    var pecRy = props.isFemale ? 0.135 : 0.155;
    pad("chest", "L", [-props.chestRx * 0.48, -0.92, props.chestRz * 0.78], props.chestRx * 0.44, pecRy, 0.105, [-0.15, 0, 0.98], 0.08);
    pad("chest", "R", [props.chestRx * 0.48, -0.92, props.chestRz * 0.78], props.chestRx * 0.44, pecRy, 0.105, [0.15, 0, 0.98], 0.08);

    // Shoulders (deltoids wrapping outer top arms)
    pad("shoulders", "L", [-shX * 0.98, -1.05, 0.0], 0.155, 0.145, 0.165, [-0.85, -0.25, 0.2], 0.08);
    pad("shoulders", "R", [shX * 0.98, -1.05, 0.0], 0.155, 0.145, 0.165, [0.85, -0.25, 0.2], 0.08);

    // Abdominals (center front 6-pack zone) & Obliques (sides)
    pad("abdominals", "center", [0, -0.60, props.waistRz * 0.85], props.waistRx * 0.44, 0.24, 0.085, [0, 0, 1], 0.07);
    pad("obliques", "L", [-props.waistRx * 0.84, -0.52, 0.06], 0.10, 0.20, 0.145, [-0.88, 0, 0.4], 0.05);
    pad("obliques", "R", [props.waistRx * 0.84, -0.52, 0.06], 0.10, 0.20, 0.145, [0.88, 0, 0.4], 0.05);

    // Back muscles (middle back, lats, lower back)
    pad("middle back", "center", [0, -0.84, -props.chestRz * 0.78], props.chestRx * 0.56, 0.175, 0.095, [0, 0, -1], 0.08);
    pad("lats", "L", [-props.chestRx * 0.76, -0.74, -props.chestRz * 0.56], 0.165, 0.22, 0.125, [-0.5, 0, -0.85], 0.07);
    pad("lats", "R", [props.chestRx * 0.76, -0.74, -props.chestRz * 0.56], 0.165, 0.22, 0.125, [0.5, 0, -0.85], 0.07);
    pad("lower back", "center", [0, -0.44, -props.waistRz * 0.82], props.waistRx * 0.50, 0.165, 0.09, [0, 0, -1], 0.07);

    // Arms: Biceps (front upper arm), Triceps (back upper arm), Forearms (lower arm)
    for (var sa = -1; sa <= 1; sa += 2) {
        var asd = sa < 0 ? "L" : "R";
        var armMidX = sa * (shX + elbX) * 0.5;
        pad("biceps", asd, [armMidX, -0.74, 0.085], 0.105 * props.armScale, 0.205, 0.095 * props.armScale, [0.1 * sa, 0, 0.98], 0.06);
        pad("triceps", asd, [armMidX, -0.74, -0.095], 0.11 * props.armScale, 0.215, 0.095 * props.armScale, [0.2 * sa, 0, -0.96], 0.06);
        pad("forearms", asd, [sa * (elbX + wristX) * 0.5, -0.22, 0.04], 0.096 * props.armScale, 0.205, 0.092 * props.armScale, [0.3 * sa, 0, 0.92], 0.05);

        // Glutes (posterior pelvis)
        pad("glutes", asd, [sa * hipX * 0.72, -0.10, -props.hipRz * 0.74], 0.175, 0.18, 0.145, [0.2 * sa, 0, -0.96], 0.08);
        // Abductors (outer hip)
        pad("abductors", asd, [sa * (props.hipRx * 0.86), -0.04, 0.0], 0.105, 0.16, 0.14, [sa, 0, 0], 0.05);
        // Adductors (inner upper thigh)
        pad("adductors", asd, [sa * (hipX * 0.42), 0.22, 0.04], 0.095, 0.22, 0.125, [-0.5 * sa, 0, 0.7], 0.05);
        // Quadriceps (front thigh)
        pad("quadriceps", asd, [sa * hipX * 1.02, 0.34, 0.11], 0.155 * props.thighScale, 0.32, 0.12 * props.thighScale, [0.15 * sa, 0, 0.98], 0.07);
        // Hamstrings (back thigh)
        pad("hamstrings", asd, [sa * hipX * 0.98, 0.34, -0.115], 0.15 * props.thighScale, 0.31, 0.12 * props.thighScale, [0, 0, -1], 0.07);
        // Calves (back lower leg)
        pad("calves", asd, [sa * ankleX * 1.02, 1.04, -0.065], 0.118 * props.calfScale, 0.23, 0.115 * props.calfScale, [0, 0, -1], 0.06);
    }

    return parts;
}

var MEASUREMENT_ZONES = [
    { key: "neckCm", label: "Neck", unit: "cm", y: -1.25, rxKey: "neckRx", rzMult: 1.05, side: "right", xOff: 0 },
    { key: "shouldersCm", label: "Shoulders", unit: "cm", y: -1.04, rxKey: "shoulderHalfSpan", rzMult: 0.48, side: "left", xOff: 0, rxMult: 1.02 },
    { key: "chestCm", label: "Chest", unit: "cm", y: -0.90, rxKey: "chestRx", rzKey: "chestRz", side: "right", xOff: 0 },
    { key: "waistCm", label: "Waist", unit: "cm", y: -0.58, rxKey: "waistRx", rzKey: "waistRz", side: "left", xOff: 0 },
    { key: "hipCm", label: "Hip", unit: "cm", y: -0.14, rxKey: "hipRx", rzKey: "hipRz", side: "right", xOff: 0 },
    { key: "armCm", label: "Arm", unit: "cm", y: -0.74, fixedRx: 0.135, fixedRz: 0.135, scaleKey: "armScale", side: "left", armRightSide: true },
    { key: "thighCm", label: "Thigh", unit: "cm", y: 0.30, fixedRx: 0.195, fixedRz: 0.195, scaleKey: "thighScale", side: "left", legLeftSide: true },
    { key: "calfCm", label: "Calf", unit: "cm", y: 1.02, fixedRx: 0.135, fixedRz: 0.135, scaleKey: "calfScale", side: "right", legRightSide: true }
];

function _zoneCenterAndRadii(zone, props) {
    var cx = 0;
    if (zone.armRightSide)
        cx = -(props.shoulderHalfSpan + 0.042);
    else if (zone.legLeftSide)
        cx = -(props.isFemale ? 0.205 : 0.195);
    else if (zone.legRightSide)
        cx = (props.isFemale ? 0.185 : 0.178);
    var limbScale = zone.scaleKey ? (Number(props[zone.scaleKey]) || 1.0) : 1.0;
    var rx = zone.fixedRx ? (zone.fixedRx * limbScale) : ((props[zone.rxKey] || 0.28) * (zone.rxMult || 1.03));
    var rz = zone.fixedRz ? (zone.fixedRz * limbScale) : (zone.rzKey ? (props[zone.rzKey] * 1.05) : rx * (zone.rzMult || 0.78));
    return { cx: cx, cy: zone.y, cz: 0, rx: rx, rz: rz };
}

function paintMannequin(ctx, width, height, opts) {
    if (!ctx || width <= 4 || height <= 4)
        return { hitZones: [], ringZones: [] };

    ctx.clearRect(0, 0, width, height);

    var options = opts || {};
    var yawDeg = Number(options.yawDeg);
    if (!Number.isFinite(yawDeg))
        yawDeg = 22;
    var pitchDeg = _clamp(Number(options.pitchDeg) || 4, -22, 22);
    var yawRad = _degToRad(yawDeg);
    var pitchRad = _degToRad(pitchDeg);

    var mode = options.mode === "body" ? "body" : "muscle";
    var showRings = options.showMeasurements === true || mode === "body";
    var props = _buildBodyProportions(options.gender, options.measurements);

    var colBase = _parseColor(options.baseColor, { r: 62, g: 70, b: 86, a: 1 });
    var colOutline = _parseColor(options.outlineColor, { r: 105, g: 118, b: 140, a: 1 });
    var colPrimary = _parseColor(options.primaryColor, { r: 224, g: 92, b: 78, a: 1 });
    var colSecondary = _parseColor(options.secondaryColor, { r: 222, g: 162, b: 74, a: 1 });
    var colAccent = _parseColor(options.accentColor, { r: 88, g: 168, b: 228, a: 1 });
    var colText = _parseColor(options.textColor, { r: 215, g: 220, b: 228, a: 1 });
    var colCardBg = _parseColor(options.labelBgColor, { r: 26, g: 31, b: 42, a: 0.92 });

    var primarySet = {};
    var pList = normalizeMuscleList(options.primaryMuscles);
    for (var p = 0; p < pList.length; p++)
        primarySet[pList[p]] = true;

    var secondarySet = {};
    var sList = normalizeMuscleList(options.secondaryMuscles);
    for (var s = 0; s < sList.length; s++) {
        if (!primarySet[sList[s]])
            secondarySet[sList[s]] = true;
    }
    var selectedMuscle = canonicalMuscle(options.selectedMuscle || "");
    var selectedZone = String(options.selectedZone || "").trim();

    // Scale mannequin cleanly inside viewport (leave horizontal room if ring callouts shown)
    var padX = showRings ? Math.min(width * 0.24, 118) : Math.min(width * 0.08, 22);
    var usableW = Math.max(40, width - padX * 2);
    var usableH = Math.max(60, height - 24);
    var scale = Math.min(usableW / 1.65, usableH / 3.45);
    var cx = width * 0.5;
    var cy = height * 0.51;

    // Subtle 3D floor pedestal ellipse
    var floorY = cy + 1.64 * scale;
    ctx.save();
    ctx.beginPath();
    ctx.ellipse(cx, Math.min(height - 8, floorY), scale * 0.62, scale * 0.14, 0, 0, Math.PI * 2);
    ctx.fillStyle = _rgba(colOutline, 0.14);
    ctx.fill();
    ctx.strokeStyle = _rgba(colOutline, 0.34);
    ctx.lineWidth = 1;
    ctx.stroke();
    ctx.restore();

    // Build & depth-sort 3D anatomical primitives
    var parts = _makeAnatomyPrimitives(props);
    var drawList = [];
    for (var i = 0; i < parts.length; i++) {
        var pt = parts[i];
        if (pt.shape === "capsule") {
            var a = _project(pt.p0[0], pt.p0[1], pt.p0[2], yawRad, pitchRad, cx, cy, scale);
            var b = _project(pt.p1[0], pt.p1[1], pt.p1[2], yawRad, pitchRad, cx, cy, scale);
            drawList.push({
                part: pt,
                a: a,
                b: b,
                depth: (a.z + b.z) * 0.5 + (pt.bias || 0)
            });
        } else {
            var cp = _project(pt.c[0], pt.c[1], pt.c[2], yawRad, pitchRad, cx, cy, scale);
            var rn = _rotateNormal(pt.n[0], pt.n[1], pt.n[2], yawRad, pitchRad);
            // Cull back-facing muscle pads so front muscles don't bleed on back view and vice versa
            if (pt.kind === "muscle" && rn.z < -0.22)
                continue;
            drawList.push({
                part: pt,
                cp: cp,
                rn: rn,
                depth: cp.z + (pt.bias || 0)
            });
        }
    }
    drawList.sort(function(x, y) { return x.depth - y.depth; });

    // Light direction coming from top-front-left for realistic 3D curvature
    var lx = -0.35;
    var ly = -0.55;
    var lz = 0.76;
    var hitZones = [];

    // Draw back halves of measurement rings behind body
    var measurementsObj = options.measurements && typeof options.measurements === "object" ? options.measurements : {};
    var ringLayouts = [];
    if (showRings) {
        for (var zi = 0; zi < MEASUREMENT_ZONES.length; zi++) {
            var zSpec = MEASUREMENT_ZONES[zi];
            var val = Number(measurementsObj[zSpec.key]) || 0;
            var isSel = selectedZone === zSpec.key;
            if (zSpec.key === "hipCm" && !props.isFemale && val <= 0 && !isSel)
                continue;
            var zr = _zoneCenterAndRadii(zSpec, props);
            var segPts = [];
            var steps = 28;
            for (var k = 0; k <= steps; k++) {
                var ang = (k / steps) * Math.PI * 2;
                var px = zr.cx + Math.cos(ang) * zr.rx;
                var pz = zr.cz + Math.sin(ang) * zr.rz;
                var proj = _project(px, zr.cy, pz, yawRad, pitchRad, cx, cy, scale);
                segPts.push(proj);
            }
            var ringCol = isSel ? colPrimary : (val > 0 ? colAccent : colOutline);
            ringLayouts.push({ spec: zSpec, zr: zr, pts: segPts, value: val, selected: isSel, col: ringCol });
        }
    }

    // Helper: stroke ring arcs matching front (z >= 0) or back (z < 0)
    function strokeRingHalf(layout, frontSide) {
        var pts = layout.pts;
        var midZ = _project(layout.zr.cx, layout.zr.cy, layout.zr.cz, yawRad, pitchRad, cx, cy, scale).z;
        ctx.save();
        ctx.strokeStyle = _rgba(layout.col, frontSide ? (layout.selected ? 0.96 : (layout.value > 0 ? 0.88 : 0.45)) : 0.25);
        ctx.lineWidth = frontSide ? (layout.selected ? 2.6 : 1.7) : 1.0;
        if (!frontSide)
            ctx.setLineDash([3, 3]);
        ctx.beginPath();
        var drawing = false;
        for (var i = 0; i < pts.length; i++) {
            var inHalf = frontSide ? (pts[i].z >= midZ - 0.02) : (pts[i].z < midZ - 0.02);
            if (inHalf) {
                if (!drawing) {
                    ctx.moveTo(pts[i].sx, pts[i].sy);
                    drawing = true;
                } else {
                    ctx.lineTo(pts[i].sx, pts[i].sy);
                }
            } else {
                drawing = false;
            }
        }
        ctx.stroke();
        ctx.restore();
    }

    for (var rb = 0; rb < ringLayouts.length; rb++)
        strokeRingHalf(ringLayouts[rb], false);

    // Paint 3D body & muscles back-to-front
    for (var d = 0; d < drawList.length; d++) {
        var item = drawList[d];
        var part = item.part;
        var mKey = part.muscle;
        var isPri = Boolean(mKey && primarySet[mKey]);
        var isSec = Boolean(mKey && secondarySet[mKey]);
        var isSelMuscle = Boolean(mKey && selectedMuscle && selectedMuscle === mKey);

        var fillRgb = colBase;
        var alpha = 0.96;
        if (part.kind === "muscle") {
            if (isPri) {
                fillRgb = colPrimary;
                alpha = 0.96;
            } else if (isSec) {
                fillRgb = colSecondary;
                alpha = 0.94;
            } else if (isSelMuscle) {
                fillRgb = colAccent;
                alpha = 0.94;
            } else {
                fillRgb = _mixRgb(colBase, colOutline, 0.22);
                alpha = 0.72;
            }
        }

        if (part.shape === "capsule") {
            var pa = item.a;
            var pb = item.b;
            var rad0 = Math.max(2, part.r0 * scale * pa.persp);
            var rad1 = Math.max(2, part.r1 * scale * pb.persp);
            var dx = pb.sx - pa.sx;
            var dy = pb.sy - pa.sy;
            var len = Math.hypot(dx, dy) || 1;
            var ux = -dy / len;
            var uy = dx / len;

            ctx.save();
            ctx.beginPath();
            ctx.moveTo(pa.sx + ux * rad0, pa.sy + uy * rad0);
            ctx.lineTo(pb.sx + ux * rad1, pb.sy + uy * rad1);
            var angEnd = Math.atan2(uy, ux);
            ctx.arc(pb.sx, pb.sy, rad1, angEnd, angEnd + Math.PI, false);
            ctx.lineTo(pa.sx - ux * rad0, pa.sy - uy * rad0);
            ctx.arc(pa.sx, pa.sy, rad0, angEnd + Math.PI, angEnd, false);
            ctx.closePath();

            var gx0 = (pa.sx + pb.sx) * 0.5 - rad0 * 0.6;
            var gy0 = (pa.sy + pb.sy) * 0.5 - rad0 * 0.4;
            var gx1 = (pa.sx + pb.sx) * 0.5 + rad0 * 0.8;
            var gy1 = (pa.sy + pb.sy) * 0.5 + rad0 * 0.4;
            var capGrad = ctx.createLinearGradient(gx0, gy0, gx1, gy1);
            capGrad.addColorStop(0, _shadeColor(fillRgb, 0.75, alpha));
            capGrad.addColorStop(0.55, _shadeColor(fillRgb, 0.15, alpha));
            capGrad.addColorStop(1, _shadeColor(fillRgb, -0.65, alpha));
            ctx.fillStyle = capGrad;
            ctx.fill();
            ctx.strokeStyle = _rgba(isPri || isSec || isSelMuscle ? fillRgb : colOutline, 0.45);
            ctx.lineWidth = isSelMuscle ? 1.8 : 1.0;
            ctx.stroke();
            ctx.restore();

            if (mKey) {
                hitZones.push({
                    muscle: mKey,
                    x: (pa.sx + pb.sx) * 0.5,
                    y: (pa.sy + pb.sy) * 0.5,
                    r: Math.max(rad0, rad1, len * 0.42),
                    z: item.depth
                });
            }
        } else {
            var cp = item.cp;
            var rn = item.rn;
            // Squash horizontal radius slightly according to normal perspective rotation
            var viewFactor = _clamp(0.45 + Math.abs(rn.z) * 0.55, 0.40, 1.0);
            var prx = Math.max(2.5, part.rx * scale * cp.persp * viewFactor);
            var pry = Math.max(2.5, part.ry * scale * cp.persp);
            var dot = _clamp(rn.x * lx + rn.y * ly + rn.z * lz, -0.9, 0.95);

            ctx.save();
            ctx.beginPath();
            ctx.ellipse(cp.sx, cp.sy, prx, pry, 0, 0, Math.PI * 2);

            var eGrad = ctx.createRadialGradient(
                cp.sx - prx * 0.32, cp.sy - pry * 0.35, Math.max(1, prx * 0.12),
                cp.sx, cp.sy, Math.max(prx, pry) * 1.05
            );
            eGrad.addColorStop(0, _shadeColor(fillRgb, Math.min(0.95, dot + 0.42), alpha));
            eGrad.addColorStop(0.65, _shadeColor(fillRgb, dot, alpha));
            eGrad.addColorStop(1, _shadeColor(fillRgb, Math.max(-0.85, dot - 0.52), alpha));
            ctx.fillStyle = eGrad;
            ctx.fill();

            if (part.kind === "muscle" && (isPri || isSec || isSelMuscle)) {
                ctx.strokeStyle = _rgba(fillRgb, 0.92);
                ctx.lineWidth = isSelMuscle ? 2.0 : 1.25;
                ctx.stroke();
            } else if (part.kind !== "muscle") {
                ctx.strokeStyle = _rgba(colOutline, 0.42);
                ctx.lineWidth = 1.0;
                ctx.stroke();
            }
            ctx.restore();

            if (mKey && part.kind === "muscle") {
                hitZones.push({
                    muscle: mKey,
                    x: cp.sx,
                    y: cp.sy,
                    r: Math.max(prx, pry, 12),
                    z: item.depth
                });
            }
        }
    }

    // Draw front arcs & de-overlapped measurement callout pills on top
    var ringHitZones = [];
    if (showRings) {
        var fontPx = Math.max(10, Math.min(12, Math.round(height * 0.036)));
        var boxW = Math.min(104, Math.max(66, padX - 6));
        var boxH = fontPx + 10;
        var minGapY = 4;
        var sideBuckets = { left: [], right: [] };

        for (var rf = 0; rf < ringLayouts.length; rf++) {
            var rl = ringLayouts[rf];
            strokeRingHalf(rl, true);

            var onRight = rl.spec.side === "right";
            var edgePt = rl.pts[0];
            for (var pi = 0; pi < rl.pts.length; pi++) {
                if (onRight ? (rl.pts[pi].sx > edgePt.sx) : (rl.pts[pi].sx < edgePt.sx))
                    edgePt = rl.pts[pi];
            }
            var bx = onRight ? Math.min(width - boxW - 4, cx + scale * 0.68) : Math.max(4, cx - scale * 0.68 - boxW);
            var byRaw = _clamp(edgePt.sy - boxH * 0.5, 4, height - boxH - 4);
            var entry = { rl: rl, onRight: onRight, edgePt: edgePt, bx: bx, by: byRaw };
            if (onRight)
                sideBuckets.right.push(entry);
            else
                sideBuckets.left.push(entry);
        }

        function resolveSideStack(items) {
            items.sort(function(a, b) { return a.by - b.by; });
            var stepH = boxH + minGapY;
            for (var idx = 1; idx < items.length; idx++) {
                if (items[idx].by < items[idx - 1].by + stepH)
                    items[idx].by = items[idx - 1].by + stepH;
            }
            if (items.length > 0) {
                var maxBot = Math.max(4, height - boxH - 4);
                items[items.length - 1].by = Math.min(maxBot, items[items.length - 1].by);
                for (var rev = items.length - 2; rev >= 0; rev--) {
                    if (items[rev].by + stepH > items[rev + 1].by)
                        items[rev].by = Math.max(4, items[rev + 1].by - stepH);
                }
            }
        }
        resolveSideStack(sideBuckets.left);
        resolveSideStack(sideBuckets.right);

        var placedAll = sideBuckets.left.concat(sideBuckets.right);
        ctx.save();
        ctx.font = "600 " + fontPx + "px sans-serif";
        ctx.textBaseline = "middle";
        for (var pl = 0; pl < placedAll.length; pl++) {
            var cItem = placedAll[pl];
            var rObj = cItem.rl;
            var by = cItem.by;
            var bxPos = cItem.bx;

            // Leader line
            ctx.beginPath();
            ctx.moveTo(cItem.edgePt.sx, cItem.edgePt.sy);
            ctx.lineTo(cItem.onRight ? bxPos : (bxPos + boxW), by + boxH * 0.5);
            ctx.strokeStyle = _rgba(rObj.col, rObj.value > 0 || rObj.selected ? 0.85 : 0.45);
            ctx.lineWidth = 1.1;
            ctx.stroke();

            // Pill badge
            ctx.beginPath();
            ctx.roundedRect(bxPos, by, boxW, boxH, 6);
            ctx.fillStyle = _rgba(rObj.selected ? rObj.col : colCardBg, rObj.selected ? 0.92 : 0.90);
            ctx.fill();
            ctx.strokeStyle = _rgba(rObj.col, rObj.selected ? 0.96 : 0.65);
            ctx.lineWidth = rObj.selected ? 1.5 : 1.0;
            ctx.stroke();

            var valTxt = rObj.value > 0 ? (rObj.value.toFixed(1).replace(/\.0$/, "") + " cm") : "--";
            var labelStr = rObj.spec.label + " " + valTxt;
            ctx.fillStyle = _rgba(rObj.selected ? colCardBg : colText, 0.96);
            ctx.textAlign = "center";
            ctx.fillText(labelStr, bxPos + boxW * 0.5, by + boxH * 0.5, boxW - 8);

            ringHitZones.push({
                zone: rObj.spec.key,
                x: bxPos,
                y: by,
                w: boxW,
                h: boxH,
                ringY: cItem.edgePt.sy
            });
        }
        ctx.restore();
    }

    return {
        hitZones: hitZones,
        ringZones: ringHitZones
    };
}

function hitTestCanvas(hitResult, x, y) {
    if (!hitResult)
        return { kind: "", key: "" };
    var rings = hitResult.ringZones || [];
    for (var i = 0; i < rings.length; i++) {
        var r = rings[i];
        if (x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h)
            return { kind: "zone", key: r.zone };
    }
    var muscles = hitResult.hitZones || [];
    var best = null;
    for (var m = muscles.length - 1; m >= 0; m--) {
        var h = muscles[m];
        var d = Math.hypot(x - h.x, y - h.y);
        if (d <= h.r) {
            if (!best || h.z > best.z)
                best = h;
        }
    }
    if (best)
        return { kind: "muscle", key: best.muscle };
    return { kind: "", key: "" };
}
