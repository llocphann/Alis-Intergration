.pragma library

// Smooth 3D-projected lofted anatomical mannequin & measurement ring renderer
// for QtQuick Canvas 2D. Renders continuous shaded body geometry, conformal
// surface-wrapped muscle highlights, and clean chipped measurement callouts.

function _clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

function _lerp(a, b, t) {
    return a + (b - a) * t;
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
    // Keep brightness strictly <= 232 so light themes never blow out pure white pixels.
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

function _luminance(c) {
    return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) / 255.0;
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

    var x1 = x * cyaw + z * syaw;
    var z1 = -x * syaw + z * cyaw;
    var y2 = y * cpitch - z1 * spitch;
    var z2 = y * spitch + z1 * cpitch;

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
        shR: shR,
        chR: chR,
        waR: waR,
        hiR: hiR,
        neR: neR,
        arR: arR,
        thR: thR,
        caR: caR,
        shoulderHalf: (isFemale ? 0.40 : 0.47) * shR,
        neckRx: (isFemale ? 0.095 : 0.112) * neR,
        neckRz: 0.105 * neR,
        armScale: (isFemale ? 0.86 : 1.0) * arR,
        thighScale: (isFemale ? 0.96 : 1.0) * thR,
        calfScale: (isFemale ? 0.90 : 1.0) * caR
    };
}

function _norm3(v) {
    var l = Math.hypot(v[0], v[1], v[2]) || 1;
    return [v[0] / l, v[1] / l, v[2] / l];
}

function _evalProfile(stops, t) {
    if (t <= stops[0][0])
        return stops[0][1];
    for (var i = 1; i < stops.length; i++) {
        if (t <= stops[i][0]) {
            var span = stops[i][0] - stops[i - 1][0];
            var k = span > 0 ? (t - stops[i - 1][0]) / span : 0;
            return _lerp(stops[i - 1][1], stops[i][1], k);
        }
    }
    return stops[stops.length - 1][1];
}

function _buildTorsoSections(props) {
    var f = props.isFemale;
    var sh = props.shoulderHalf;
    var chRx = (f ? 0.345 : 0.405) * props.chR;
    var chRz = (f ? 0.25 : 0.235) * props.chR;
    var chCz = f ? 0.02 : 0.0;
    var waRx = (f ? 0.255 : 0.315) * props.waR;
    var waRz = (f ? 0.195 : 0.21) * props.waR;
    var hiRx = (f ? 0.385 : 0.355) * props.hiR;
    var hiRz = (f ? 0.255 : 0.235) * props.hiR;

    return [
        { y: -1.23, rx: props.neckRx * 1.06, rz: props.neckRz * 1.04, cz: -0.008 },
        { y: -1.16, rx: props.neckRx * (f ? 1.85 : 1.78), rz: 0.145, cz: -0.01 },
        { y: -1.08, rx: props.shoulderHalf * 0.85, rz: 0.19, cz: -0.004 },
        { y: -0.99, rx: sh * 0.96, rz: 0.22, cz: 0.005 },
        { y: -0.90, rx: chRx, rz: chRz, cz: chCz },
        { y: -0.78, rx: (f ? 0.325 : 0.378) * props.chR, rz: 0.222, cz: f ? 0.01 : 0.0 },
        { y: -0.65, rx: _lerp((f ? 0.325 : 0.378) * props.chR, waRx, 0.55), rz: _lerp(0.222, waRz, 0.55), cz: 0.0 },
        { y: -0.52, rx: waRx, rz: waRz, cz: 0.0 },
        { y: -0.36, rx: _lerp(waRx, hiRx, 0.5), rz: _lerp(waRz, hiRz, 0.5), cz: -0.005 },
        { y: -0.20, rx: hiRx, rz: hiRz, cz: -0.01 },
        { y: -0.07, rx: (f ? 0.345 : 0.325) * props.hiR, rz: 0.215, cz: -0.01 },
        { y: 0.03, rx: 0.21, rz: 0.155, cz: -0.01 }
    ];
}

function _sampleTorsoAtY(sections, y) {
    if (y <= sections[0].y)
        return sections[0];
    for (var i = 1; i < sections.length; i++) {
        if (y <= sections[i].y) {
            var s0 = sections[i - 1];
            var s1 = sections[i];
            var span = s1.y - s0.y;
            var k = span > 0 ? (y - s0.y) / span : 0;
            return {
                y: y,
                rx: _lerp(s0.rx, s1.rx, k),
                rz: _lerp(s0.rz, s1.rz, k),
                cz: _lerp(s0.cz, s1.cz, k)
            };
        }
    }
    return sections[sections.length - 1];
}

function _buildHeadSections(props) {
    var f = props.isFemale;
    var cy = -1.56;
    var cz = 0.01;
    var rxMax = f ? 0.155 : 0.165;
    var ry = 0.215;
    var rzMax = 0.19;
    var slices = [-0.92, -0.74, -0.50, -0.25, 0.0, 0.28, 0.54, 0.76, 0.92];
    var out = [];
    for (var i = 0; i < slices.length; i++) {
        var u = slices[i];
        var profile = Math.sqrt(Math.max(0.06, 1 - u * u));
        // Subtle jawline taper lower than midpoint
        var jawTaper = u > 0.25 ? (1.0 - (u - 0.25) * 0.22) : 1.0;
        out.push({
            y: cy + u * ry,
            rx: rxMax * profile * jawTaper,
            rz: rzMax * profile * (u > 0.35 ? 0.92 : 1.0),
            cz: cz + (u > 0.4 ? 0.015 : 0)
        });
    }
    return { cy: cy, ry: ry, cz: cz, sections: out };
}

function _buildNeckSections(props) {
    var out = [];
    var n = 6;
    for (var i = 0; i < n; i++) {
        var t = i / (n - 1);
        var y = _lerp(-1.42, -1.16, t);
        var flare = t > 0.65 ? (1 + (t - 0.65) * 0.68) : 1.0;
        out.push({
            y: y,
            rx: props.neckRx * flare,
            rz: props.neckRz * (1 + (t > 0.65 ? (t - 0.65) * 0.35 : 0)),
            cz: -0.005
        });
    }
    return out;
}

function _ellipseSilhouetteExtremes(sec, yawRad, pitchRad, cx, cy, scale) {
    var cyaw = Math.cos(yawRad);
    var syaw = Math.sin(yawRad);
    var t1 = Math.atan2(sec.rx * cyaw, sec.rz * syaw);
    var t2 = t1 + Math.PI;
    var xA = sec.rx * Math.sin(t1);
    var zA = sec.cz + sec.rz * Math.cos(t1);
    var xB = sec.rx * Math.sin(t2);
    var zB = sec.cz + sec.rz * Math.cos(t2);
    var pA = _project(xA, sec.y, zA, yawRad, pitchRad, cx, cy, scale);
    var pB = _project(xB, sec.y, zB, yawRad, pitchRad, cx, cy, scale);
    return pA.sx <= pB.sx ? { left: pA, right: pB } : { left: pB, right: pA };
}

function _traceSmoothedPolygon(ctx, pts) {
    if (!pts || pts.length < 3)
        return;
    ctx.beginPath();
    var firstMidX = (pts[pts.length - 1].sx + pts[0].sx) * 0.5;
    var firstMidY = (pts[pts.length - 1].sy + pts[0].sy) * 0.5;
    ctx.moveTo(firstMidX, firstMidY);
    for (var i = 0; i < pts.length; i++) {
        var nxt = pts[(i + 1) % pts.length];
        var mx = (pts[i].sx + nxt.sx) * 0.5;
        var my = (pts[i].sy + nxt.sy) * 0.5;
        ctx.quadraticCurveTo(pts[i].sx, pts[i].sy, mx, my);
    }
    ctx.closePath();
}

function _makeTonePalette(colSurface, colText) {
    var dark = _luminance(colSurface) < 0.4;
    var skin = _mixRgb(colSurface, colText, dark ? 0.36 : 0.26);
    return {
        isDark: dark,
        skin: skin,
        lit: _mixRgb(skin, { r: 226, g: 228, b: 232 }, 0.22),
        shade: _mixRgb(skin, { r: 16, g: 20, b: 28 }, 0.36),
        rim: _mixRgb(skin, { r: 220, g: 224, b: 230 }, 0.04)
    };
}

function _makeColorTonePalette(baseRgb) {
    return {
        skin: baseRgb,
        lit: _mixRgb(baseRgb, { r: 228, g: 230, b: 232 }, 0.18),
        shade: _mixRgb(baseRgb, { r: 18, g: 22, b: 30 }, 0.32),
        rim: _mixRgb(baseRgb, { r: 224, g: 228, b: 232 }, 0.04)
    };
}

function _applyPartGradient(ctx, x0, y0, x1, y1, palette, alpha) {
    if (Math.hypot(x1 - x0, y1 - y0) < 1)
        x1 = x0 + 2;
    var grad = ctx.createLinearGradient(x0, y0, x1, y1);
    grad.addColorStop(0.0, _rgba(palette.lit, alpha));
    grad.addColorStop(0.45, _rgba(palette.skin, alpha));
    grad.addColorStop(0.86, _rgba(palette.shade, alpha));
    grad.addColorStop(0.95, _rgba(palette.rim, alpha));
    grad.addColorStop(1.0, _rgba(palette.shade, alpha));
    ctx.fillStyle = grad;
}

function _buildLimbParts(props) {
    var limbs = [];
    var rad10 = 10 * Math.PI / 180;
    var rad16 = 16 * Math.PI / 180;

    function addLimb(partKey, sideSign, p0, p1, profileStops, rScale) {
        var dx = p1[0] - p0[0];
        var dy = p1[1] - p0[1];
        var dz = p1[2] - p0[2];
        var axis = _norm3([dx, dy, dz]);
        // Orthonormal basis: U_fwd mostly +Z (phi=0), U_lat toward outward side (phi=+pi/2)
        var dotZ = axis[2];
        var fwdRaw = [0 - axis[0] * dotZ, 0 - axis[1] * dotZ, 1 - axis[2] * dotZ];
        if (Math.hypot(fwdRaw[0], fwdRaw[1], fwdRaw[2]) < 0.15) {
            fwdRaw = [0, 1, 0];
        }
        var uFwd = _norm3(fwdRaw);
        // Orthogonalize outward X vector (sideSign, 0, 0) against axis and uFwd
        var dotSA = sideSign * axis[0];
        var dotSF = sideSign * uFwd[0];
        var latRaw = [
            sideSign - axis[0] * dotSA - uFwd[0] * dotSF,
            -axis[1] * dotSA - uFwd[1] * dotSF,
            -axis[2] * dotSA - uFwd[2] * dotSF
        ];
        if (Math.hypot(latRaw[0], latRaw[1], latRaw[2]) < 0.15) {
            latRaw = [sideSign, 0, 0];
        }
        var uLat = _norm3(latRaw);

        limbs.push({
            kind: "limb",
            partKey: partKey,
            side: sideSign < 0 ? "L" : "R",
            sideSign: sideSign,
            p0: p0,
            p1: p1,
            axis: axis,
            uFwd: uFwd,
            uLat: uLat,
            stops: profileStops,
            rScale: rScale
        });
    }

    var upperProf = [[0, 0.114], [0.16, 0.136], [0.36, 0.122], [0.58, 0.114], [0.85, 0.094], [1.0, 0.084]];
    var foreProf = [[0, 0.086], [0.25, 0.096], [0.70, 0.068], [1.0, 0.050]];
    var handProf = [[0, 0.050], [0.40, 0.064], [0.80, 0.050], [1.0, 0.032]];
    var thighProf = [[0, 0.165], [0.18, 0.194], [0.52, 0.168], [0.85, 0.126], [1.0, 0.112]];
    var shinProf = [[0, 0.108], [0.26, 0.122], [0.62, 0.088], [1.0, 0.060]];
    var footProf = [[0, 0.052], [0.30, 0.062], [1.0, 0.038]];

    for (var s = -1; s <= 1; s += 2) {
        var armStart = [s * props.shoulderHalf * 0.87, -0.99, -0.005];
        var elbPt = [
            armStart[0] + s * Math.sin(rad10) * 0.58,
            armStart[1] + Math.cos(rad10) * 0.58,
            armStart[2]
        ];
        var wristPt = [
            elbPt[0] + s * Math.sin(rad16) * 0.55,
            elbPt[1] + Math.cos(rad16) * 0.55,
            elbPt[2] + 0.03
        ];
        var handEnd = [
            wristPt[0] + s * Math.sin(rad16) * 0.18,
            wristPt[1] + Math.cos(rad16) * 0.18,
            wristPt[2] + 0.015
        ];

        addLimb("upper_arm", s, armStart, elbPt, upperProf, props.armScale);
        addLimb("forearm", s, elbPt, wristPt, foreProf, props.armScale);
        addLimb("hand", s, wristPt, handEnd, handProf, props.armScale * 0.94);

        var hipX = props.isFemale ? 0.185 : 0.172;
        var kneeX = props.isFemale ? 0.175 : 0.168;
        var ankleX = props.isFemale ? 0.168 : 0.165;
        var thighStart = [s * hipX, 0.01, 0.0];
        var kneePt = [s * kneeX, 0.75, 0.02];
        var anklePt = [s * ankleX, 1.48, -0.01];
        var heelPt = [s * ankleX, 1.56, -0.05];
        var toePt = [s * (ankleX + 0.015), 1.58, 0.21];

        addLimb("thigh", s, thighStart, kneePt, thighProf, props.thighScale);
        addLimb("shin", s, [s * kneeX, 0.74, 0.02], anklePt, shinProf, props.calfScale);
        addLimb("foot", s, heelPt, toePt, footProf, 1.0);
    }

    return limbs;
}

function _sampleLimb3D(limb, v, phi) {
    var px = _lerp(limb.p0[0], limb.p1[0], v);
    var py = _lerp(limb.p0[1], limb.p1[1], v);
    var pz = _lerp(limb.p0[2], limb.p1[2], v);
    var r = _evalProfile(limb.stops, v) * limb.rScale;
    var cf = Math.cos(phi);
    var sf = Math.sin(phi);
    var nx = limb.uFwd[0] * cf + limb.uLat[0] * sf;
    var ny = limb.uFwd[1] * cf + limb.uLat[1] * sf;
    var nz = limb.uFwd[2] * cf + limb.uLat[2] * sf;
    return {
        x: px + r * nx,
        y: py + r * ny,
        z: pz + r * nz,
        nx: nx,
        ny: ny,
        nz: nz,
        r: r
    };
}

function _sampleTorso3D(sections, y, phi) {
    var sec = _sampleTorsoAtY(sections, y);
    var sp = Math.sin(phi);
    var cp = Math.cos(phi);
    var x = sec.rx * sp;
    var z = sec.cz + sec.rz * cp;
    var nLen = Math.hypot(sp / Math.max(0.05, sec.rx), cp / Math.max(0.05, sec.rz)) || 1;
    return {
        x: x,
        y: y,
        z: z,
        nx: (sp / Math.max(0.05, sec.rx)) / nLen,
        ny: 0,
        nz: (cp / Math.max(0.05, sec.rz)) / nLen
    };
}

function _buildMusclesSpecs() {
    var PI = Math.PI;
    return [
        // Torso patches (y0..y1, phiC, delta)
        { part: "torso", muscle: "chest", y0: -1.02, y1: -0.80, phiC: 0.50, delta: 0.42 },
        { part: "torso", muscle: "chest", y0: -1.02, y1: -0.80, phiC: -0.50, delta: 0.42 },
        { part: "torso", muscle: "abdominals", y0: -0.78, y1: -0.30, phiC: 0.0, delta: 0.38 },
        { part: "torso", muscle: "obliques", y0: -0.70, y1: -0.28, phiC: 1.15, delta: 0.30 },
        { part: "torso", muscle: "obliques", y0: -0.70, y1: -0.28, phiC: -1.15, delta: 0.30 },
        { part: "torso", muscle: "traps", y0: -1.18, y1: -0.92, phiC: PI, delta: 0.75 },
        { part: "torso", muscle: "middle back", y0: -0.98, y1: -0.70, phiC: PI, delta: 0.35 },
        { part: "torso", muscle: "lats", y0: -0.98, y1: -0.55, phiC: 2.39, delta: 0.42 },
        { part: "torso", muscle: "lats", y0: -0.98, y1: -0.55, phiC: -2.39, delta: 0.42 },
        { part: "torso", muscle: "lower back", y0: -0.62, y1: -0.30, phiC: PI, delta: 0.40 },
        { part: "torso", muscle: "glutes", y0: -0.24, y1: 0.02, phiC: PI - 0.45, delta: 0.45 },
        { part: "torso", muscle: "glutes", y0: -0.24, y1: 0.02, phiC: -(PI - 0.45), delta: 0.45 },
        { part: "torso", muscle: "abductors", y0: -0.22, y1: 0.0, phiC: 1.57, delta: 0.25 },
        { part: "torso", muscle: "abductors", y0: -0.22, y1: 0.0, phiC: -1.57, delta: 0.25 },

        // Upper arm patches (bilateral)
        { part: "upper_arm", muscle: "shoulders", y0: 0.02, y1: 0.28, phiC: 0.65, delta: 0.62 },
        { part: "upper_arm", muscle: "shoulders", y0: 0.02, y1: 0.28, phiC: 2.15, delta: 0.72 },
        { part: "upper_arm", muscle: "biceps", y0: 0.26, y1: 0.85, phiC: 0.10, delta: 0.68 },
        { part: "upper_arm", muscle: "triceps", y0: 0.18, y1: 0.85, phiC: PI, delta: 0.76 },

        // Forearm patches
        { part: "forearm", muscle: "forearms", y0: 0.05, y1: 0.75, phiC: 0.40, delta: 1.00 },
        { part: "forearm", muscle: "forearms", y0: 0.05, y1: 0.75, phiC: PI - 0.40, delta: 1.00 },

        // Thigh patches
        { part: "thigh", muscle: "quadriceps", y0: 0.08, y1: 0.85, phiC: 0.15, delta: 0.85 },
        { part: "thigh", muscle: "adductors", y0: 0.05, y1: 0.50, phiC: -1.45, delta: 0.40 },
        { part: "thigh", muscle: "hamstrings", y0: 0.15, y1: 0.90, phiC: PI, delta: 0.80 },

        // Shin patches
        { part: "shin", muscle: "calves", y0: 0.08, y1: 0.60, phiC: PI, delta: 0.90 }
    ];
}

var MUSCLE_PATCH_SPECS = _buildMusclesSpecs();

var MEASUREMENT_ZONES = [
    { key: "neckCm", label: "Neck", unit: "cm", y: -1.27, side: "right" },
    { key: "shouldersCm", label: "Shoulders", unit: "cm", y: -1.03, side: "left" },
    { key: "chestCm", label: "Chest", unit: "cm", y: -0.91, side: "right" },
    { key: "waistCm", label: "Waist", unit: "cm", y: -0.52, side: "left" },
    { key: "hipCm", label: "Hip", unit: "cm", y: -0.20, side: "right" },
    { key: "armCm", label: "Arm", unit: "cm", v: 0.50, side: "left" },
    { key: "thighCm", label: "Thigh", unit: "cm", v: 0.25, side: "left" },
    { key: "calfCm", label: "Calf", unit: "cm", v: 0.30, side: "right" }
];

function _patchCoords(spec, uV, uP) {
    // uV in [0..1] top->bottom, uP in [0..1] phiLo->phiHi
    var v = _lerp(spec.y0, spec.y1, uV);
    var phi = _lerp(spec.phiC - spec.delta, spec.phiC + spec.delta, uP);
    if (spec.muscle === "chest") {
        // Taper lateral outer edge upward toward anterior deltoid insertion
        var outer = spec.phiC > 0 ? uP : (1 - uP);
        if (uV > 0.5)
            v -= outer * 0.055;
    } else if (spec.muscle === "lats") {
        // V-taper waist-ward narrow at bottom
        var inward = _lerp(0.65, 1.0, 1 - uV * 0.45);
        phi = spec.phiC + (uP - 0.5) * 2 * spec.delta * inward;
    }
    return { v: v, phi: phi };
}

function _samplePatchOutline(spec, sampler, yawRad, pitchRad, cx, cy, scale) {
    var pts = [];
    var stepsV = 6;
    var stepsP = 5;

    var midS = sampler((spec.y0 + spec.y1) * 0.5, spec.phiC);
    var rn = _rotateNormal(midS.nx, midS.ny, midS.nz, yawRad, pitchRad);
    if (rn.z <= 0.15)
        return null;
    var midProj = _project(midS.x, midS.y, midS.z, yawRad, pitchRad, cx, cy, scale);

    for (var i = 0; i <= stepsV; i++) {
        var c1 = _patchCoords(spec, i / stepsV, 0);
        var s = sampler(c1.v, c1.phi);
        pts.push(_project(s.x, s.y, s.z, yawRad, pitchRad, cx, cy, scale));
    }
    for (var j = 1; j < stepsP; j++) {
        var c2 = _patchCoords(spec, 1, j / stepsP);
        var s2 = sampler(c2.v, c2.phi);
        pts.push(_project(s2.x, s2.y, s2.z, yawRad, pitchRad, cx, cy, scale));
    }
    for (var k = stepsV; k >= 0; k--) {
        var c3 = _patchCoords(spec, k / stepsV, 1);
        var s3 = sampler(c3.v, c3.phi);
        pts.push(_project(s3.x, s3.y, s3.z, yawRad, pitchRad, cx, cy, scale));
    }
    for (var m = stepsP - 1; m >= 1; m--) {
        var c4 = _patchCoords(spec, 0, m / stepsP);
        var s4 = sampler(c4.v, c4.phi);
        pts.push(_project(s4.x, s4.y, s4.z, yawRad, pitchRad, cx, cy, scale));
    }

    return {
        muscle: spec.muscle,
        pts: pts,
        nz: rn.z,
        z: midProj.z
    };
}

function _traceRoundedRect(ctx, x, y, w, h, r) {
    var rad = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
    ctx.beginPath();
    ctx.moveTo(x + rad, y);
    ctx.lineTo(x + w - rad, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
    ctx.lineTo(x + w, y + h - rad);
    ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
    ctx.lineTo(x + rad, y + h);
    ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
    ctx.lineTo(x, y + rad);
    ctx.quadraticCurveTo(x, y, x + rad, y);
    ctx.closePath();
}

function _layoutMeasurementCallouts(width, height, ringLayouts, chipW, topInsetLeft, topInsetRight) {
    var ringHitZones = [];
    if (!ringLayouts || ringLayouts.length === 0)
        return { placed: [], ringZones: ringHitZones };

    var boxW = chipW;
    var minGapY = 5;
    var minTopLeft = Math.max(4, Number(topInsetLeft) || 4);
    var minTopRight = Math.max(4, Number(topInsetRight) || 4);
    var sideBuckets = { left: [], right: [] };

    var torsoLeftSx = Infinity;
    var torsoRightSx = -Infinity;
    for (var ti = 0; ti < ringLayouts.length; ti++) {
        var tk = ringLayouts[ti].spec.key;
        if (tk === "chestCm" || tk === "waistCm") {
            var tpts = ringLayouts[ti].pts;
            for (var tp = 0; tp < tpts.length; tp++) {
                if (tpts[tp].sx < torsoLeftSx)
                    torsoLeftSx = tpts[tp].sx;
                if (tpts[tp].sx > torsoRightSx)
                    torsoRightSx = tpts[tp].sx;
            }
        }
    }

    for (var rf = 0; rf < ringLayouts.length; rf++) {
        var rl = ringLayouts[rf];

        var onRight = rl.spec.side === "right";
        if (rl.spec.key === "armCm" && torsoLeftSx < torsoRightSx) {
            var armMinSx = rl.pts[0].sx;
            var armMaxSx = rl.pts[0].sx;
            for (var ai = 1; ai < rl.pts.length; ai++) {
                if (rl.pts[ai].sx < armMinSx)
                    armMinSx = rl.pts[ai].sx;
                if (rl.pts[ai].sx > armMaxSx)
                    armMaxSx = rl.pts[ai].sx;
            }
            var leftCrossDepth = armMinSx - torsoLeftSx;
            var rightCrossDepth = torsoRightSx - armMaxSx;
            if (!onRight && leftCrossDepth > 4 && rightCrossDepth < leftCrossDepth)
                onRight = true;
            else if (onRight && rightCrossDepth > 4 && leftCrossDepth < rightCrossDepth)
                onRight = false;
        }
        var edgePt = rl.pts[0];
        for (var pi2 = 1; pi2 < rl.pts.length; pi2++) {
            var pt2 = rl.pts[pi2];
            if (onRight ? (pt2.sx > edgePt.sx) : (pt2.sx < edgePt.sx))
                edgePt = pt2;
        }

        var hasVal = rl.value > 0;
        var boxH = (hasVal || rl.selected) ? 30 : 24;
        var bx = onRight ? (width - 8 - boxW) : 8;
        var minSideTop = onRight ? minTopRight : minTopLeft;
        var byRaw = _clamp(edgePt.sy - boxH * 0.5, minSideTop, Math.max(minSideTop, height - boxH - 4));
        var entry = { rl: rl, onRight: onRight, edgePt: edgePt, bx: bx, by: byRaw, boxH: boxH, hasVal: hasVal };
        if (onRight)
            sideBuckets.right.push(entry);
        else
            sideBuckets.left.push(entry);
    }

    function resolveSideStack(items, minTop) {
        items.sort(function(a, b) { return a.by - b.by; });
        if (items.length > 0 && items[0].by < minTop)
            items[0].by = minTop;
        for (var idx = 1; idx < items.length; idx++) {
            var minY = items[idx - 1].by + items[idx - 1].boxH + minGapY;
            if (items[idx].by < minY)
                items[idx].by = minY;
        }
        if (items.length > 0) {
            var last = items[items.length - 1];
            last.by = Math.min(Math.max(minTop, height - last.boxH - 4), last.by);
            for (var rev = items.length - 2; rev >= 0; rev--) {
                var maxAllowed = items[rev + 1].by - items[rev].boxH - minGapY;
                if (items[rev].by > maxAllowed)
                    items[rev].by = Math.max(minTop, maxAllowed);
            }
        }
    }
    resolveSideStack(sideBuckets.left, minTopLeft);
    resolveSideStack(sideBuckets.right, minTopRight);

    var placedAll = sideBuckets.left.concat(sideBuckets.right);
    for (var pl = 0; pl < placedAll.length; pl++) {
        var cItem = placedAll[pl];
        var rObj = cItem.rl;
        var by = Math.round(cItem.by);
        var bxPos = Math.round(cItem.bx);
        var boxH = cItem.boxH;
        cItem.bxPos = bxPos;
        cItem.byPos = by;
        cItem.chipEdgeX = cItem.onRight ? bxPos : (bxPos + boxW);
        cItem.elbowX = Math.round(cItem.onRight ? Math.max(cItem.edgePt.sx, bxPos - 10) : Math.min(cItem.edgePt.sx, bxPos + boxW + 10));
        cItem.chipMidY = Math.round(by + boxH * 0.5);
        ringHitZones.push({
            zone: rObj.spec.key,
            x: bxPos,
            y: by,
            w: boxW,
            h: boxH,
            ringY: cItem.edgePt.sy
        });
    }
    return { placed: placedAll, ringZones: ringHitZones };
}

function _paintMeasurementLeaders(ctx, placedAll) {
    if (!placedAll || placedAll.length === 0)
        return;
    for (var pl = 0; pl < placedAll.length; pl++) {
        var cItem = placedAll[pl];
        var rObj = cItem.rl;
        var lineAlpha = (cItem.hasVal || rObj.selected) ? 0.85 : 0.45;
        var dotX = cItem.edgePt.sx + (cItem.onRight ? 1.5 : -1.5);

        ctx.save();
        ctx.beginPath();
        ctx.moveTo(cItem.edgePt.sx, cItem.edgePt.sy);
        ctx.lineTo(cItem.elbowX, cItem.chipMidY);
        ctx.lineTo(cItem.chipEdgeX, cItem.chipMidY);
        ctx.strokeStyle = _rgba(rObj.col, lineAlpha);
        ctx.lineWidth = rObj.selected ? 1.5 : 1.1;
        ctx.stroke();

        ctx.beginPath();
        ctx.arc(dotX, cItem.edgePt.sy, 2.5, 0, Math.PI * 2);
        ctx.fillStyle = _rgba(rObj.col, Math.min(0.95, lineAlpha + 0.1));
        ctx.fill();
        ctx.restore();
    }
}

function _paintMeasurementChips(ctx, placedAll, boxW, colPrimary, colOutline, colText, colCardBg) {
    if (!placedAll || placedAll.length === 0)
        return;
    for (var pl = 0; pl < placedAll.length; pl++) {
        var cItem = placedAll[pl];
        var rObj = cItem.rl;
        var bxPos = cItem.bxPos;
        var by = cItem.byPos;
        var boxH = cItem.boxH;
        var chipMidY = cItem.chipMidY;

        ctx.save();
        _traceRoundedRect(ctx, bxPos, by, boxW, boxH, 7);
        var chipFill = rObj.selected ? _mixRgb(colCardBg, colPrimary, 0.18) : colCardBg;
        ctx.fillStyle = _rgba(chipFill, 0.94);
        ctx.fill();

        if (!cItem.hasVal && !rObj.selected)
            ctx.setLineDash([3, 2]);
        ctx.strokeStyle = _rgba(rObj.col, rObj.selected ? 0.95 : (cItem.hasVal ? 0.55 : 0.45));
        ctx.lineWidth = rObj.selected ? 1.5 : 1.0;
        ctx.stroke();
        ctx.setLineDash([]);

        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        var centerTxtX = bxPos + boxW * 0.5;
        var maxTxtW = boxW - 10;
        if (cItem.hasVal) {
            ctx.font = "500 9px sans-serif";
            ctx.fillStyle = _rgba(colOutline, 0.95);
            ctx.fillText(rObj.spec.label, centerTxtX, by + 9, maxTxtW);
            ctx.font = "700 11px sans-serif";
            ctx.fillStyle = _rgba(colText, 0.98);
            var valStr = rObj.value.toFixed(1).replace(/\.0$/, "") + " cm";
            ctx.fillText(valStr, centerTxtX, by + 21, maxTxtW);
        } else {
            ctx.font = "600 10px sans-serif";
            ctx.fillStyle = _rgba(rObj.selected ? colText : colOutline, 0.92);
            var emptyLbl = rObj.selected ? (rObj.spec.label + " --") : ("+ " + rObj.spec.label);
            ctx.fillText(emptyLbl, centerTxtX, chipMidY, maxTxtW);
        }
        ctx.restore();
    }
}

function _paintMeasurementCallouts(ctx, width, height, ringLayouts, chipW, colPrimary, colOutline, colText, colCardBg, topInsetLeft, topInsetRight, calloutLayer) {
    var layout = _layoutMeasurementCallouts(width, height, ringLayouts, chipW, topInsetLeft, topInsetRight);
    var layer = calloutLayer || "all";
    if (layer !== "chips")
        _paintMeasurementLeaders(ctx, layout.placed);
    if (layer !== "leaders")
        _paintMeasurementChips(ctx, layout.placed, chipW, colPrimary, colOutline, colText, colCardBg);
    return layout.ringZones;
}

function paintTurntableOverlay(ctx, width, height, opts) {
    if (!ctx || width <= 4 || height <= 4)
        return { hitZones: [], ringZones: [] };

    ctx.clearRect(0, 0, width, height);

    var options = opts || {};
    var data = options.data;
    if (!data || !Array.isArray(data.frames) || data.frames.length === 0)
        return { hitZones: [], ringZones: [] };

    var yawDeg = Number(options.yawDeg);
    if (!Number.isFinite(yawDeg))
        yawDeg = 22;
    var yawNorm = ((yawDeg % 360) + 360) % 360;
    var mode = options.mode === "body" ? "body" : "muscle";
    var showRings = options.showMeasurements === true || mode === "body";
    var tintShaderActive = options.tintShaderActive === true;
    var isFemale = String(options.gender || data.gender || "").toLowerCase() === "female";

    var colOutline = _parseColor(options.outlineColor, { r: 105, g: 118, b: 140, a: 1 });
    var colPrimary = _parseColor(options.primaryColor, { r: 224, g: 92, b: 78, a: 1 });
    var colSecondary = _parseColor(options.secondaryColor, { r: 222, g: 162, b: 74, a: 1 });
    var colAccent = _parseColor(options.accentColor, { r: 88, g: 168, b: 228, a: 1 });
    var colText = _parseColor(options.textColor, { r: 215, g: 220, b: 228, a: 1 });
    var colCardBg = _parseColor(options.labelBgColor || options.surfaceColor, { r: 26, g: 31, b: 42, a: 0.94 });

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

    var imgW = (data.imageSize && Number(data.imageSize[0])) || 360;
    var imgH = (data.imageSize && Number(data.imageSize[1])) || 720;
    var iRect = (options.imageRect && Number(options.imageRect.w) > 4 && Number(options.imageRect.h) > 4)
        ? options.imageRect
        : { x: 0, y: 0, w: width, h: height };
    var sx = iRect.w / imgW;
    var sy = iRect.h / imgH;
    var chipW = Math.round(_clamp(width * 0.22, 78, 112));

    // Pre-compute measurement ring projections if rings are visible
    var ringLayouts = [];
    if (showRings && data.rings) {
        var measurementsObj = options.measurements && typeof options.measurements === "object" ? options.measurements : {};
        var ortho = data.ortho || {};
        var pxPerM = Number(ortho.pxPerM) || 356.0;
        var cxPx = Number(ortho.cxPx) || (imgW * 0.5);
        var groundYPx = Number(ortho.groundYPx) || (imgH * 0.94);
        var yawSign = Number(data.yawSign) || 1;
        var rad = _degToRad(yawSign * yawNorm);
        var cYaw = Math.cos(rad);
        var sYaw = Math.sin(rad);

        function projectRingPts(rawPts, mirrorX) {
            var ringPts = [];
            var sxSum = 0;
            var yrSum = 0;
            var nUnique = rawPts.length;
            var cx0 = 0;
            var cy0 = 0;
            for (var kc = 0; kc < nUnique; kc++) {
                cx0 += (mirrorX ? -rawPts[kc][0] : rawPts[kc][0]);
                cy0 += rawPts[kc][1];
            }
            cx0 /= Math.max(1, nUnique);
            cy0 /= Math.max(1, nUnique);
            var cyr = cx0 * sYaw + cy0 * cYaw;
            for (var k = 0; k <= nUnique; k++) {
                var p3 = rawPts[k % nUnique];
                var px0 = mirrorX ? -p3[0] : p3[0];
                var xr = px0 * cYaw - p3[1] * sYaw;
                var yr = px0 * sYaw + p3[1] * cYaw;
                var sxVal = iRect.x + (cxPx + xr * pxPerM) * sx;
                ringPts.push({
                    sx: sxVal,
                    sy: iRect.y + (groundYPx - p3[2] * pxPerM) * sy,
                    z: -(yr - cyr),
                    nz: -(yr - cyr)
                });
                if (k < nUnique) {
                    sxSum += sxVal;
                    yrSum += yr;
                }
            }
            return {
                pts: ringPts,
                avgSx: sxSum / Math.max(1, nUnique),
                avgYr: yrSum / Math.max(1, nUnique)
            };
        }

        for (var zi = 0; zi < MEASUREMENT_ZONES.length; zi++) {
            var zSpec = MEASUREMENT_ZONES[zi];
            var val = Number(measurementsObj[zSpec.key]) || 0;
            var isSel = selectedZone === zSpec.key;
            if (zSpec.key === "hipCm" && !isFemale && val <= 0 && !isSel)
                continue;
            var pts3d = data.rings[zSpec.key];
            if (!Array.isArray(pts3d) || pts3d.length < 3)
                continue;

            var chosen = projectRingPts(pts3d, false);
            if (zSpec.key === "armCm" || zSpec.key === "thighCm" || zSpec.key === "calfCm") {
                var mirrored = projectRingPts(pts3d, true);
                var sxDiff = zSpec.side === "right"
                    ? (mirrored.avgSx - chosen.avgSx)
                    : (chosen.avgSx - mirrored.avgSx);
                if (Math.abs(sxDiff) >= 6.0) {
                    if (sxDiff > 0)
                        chosen = mirrored;
                } else if (mirrored.avgYr < chosen.avgYr) {
                    // Break side-profile ties toward whichever limb is closest to camera
                    chosen = mirrored;
                }
            }
            var ringCol = isSel ? colPrimary : (val > 0 ? colAccent : colOutline);
            ringLayouts.push({ spec: zSpec, pts: chosen.pts, value: val, selected: isSel, col: ringCol });
        }
    }

    var calloutLayer = options.calloutLayer || "all";
    if (calloutLayer === "leaders") {
        var leaderZones = showRings
            ? _paintMeasurementCallouts(ctx, width, height, ringLayouts, chipW, colPrimary, colOutline, colText, colCardBg, options.chipTopInsetLeft, options.chipTopInsetRight, "leaders")
            : [];
        return {
            hitZones: [],
            ringZones: leaderZones
        };
    }

    // Paint muscle contours & highlighted targets for closest quantized frame
    var degPerFrame = Number(data.degPerFrame) || (360.0 / data.frames.length);
    var frameIdx = ((Math.round(yawNorm / degPerFrame) % data.frames.length) + data.frames.length) % data.frames.length;
    var musclesMap = (data.frames[frameIdx] && data.frames[frameIdx].muscles) || {};
    var muscleKeys = Object.keys(musclesMap);
    var hitZones = [];

    for (var mi = 0; mi < muscleKeys.length; mi++) {
        var mName = muscleKeys[mi];
        var rawPolys = musclesMap[mName];
        if (!Array.isArray(rawPolys))
            continue;
        var isPri = !!primarySet[mName];
        var isSec = !!secondarySet[mName];
        var isSelM = selectedMuscle === mName;
        var baseZ = isPri ? 30 : (isSec ? 20 : (isSelM ? 15 : 5));

        for (var pi = 0; pi < rawPolys.length; pi++) {
            var polyRaw = rawPolys[pi];
            if (!Array.isArray(polyRaw) || polyRaw.length < 3)
                continue;
            var polyPts = [];
            for (var vi = 0; vi < polyRaw.length; vi++) {
                polyPts.push({
                    sx: iRect.x + Number(polyRaw[vi][0]) * sx,
                    sy: iRect.y + Number(polyRaw[vi][1]) * sy
                });
            }

            hitZones.push({
                muscle: mName,
                poly: polyPts,
                z: isSelM ? baseZ + 5 : baseZ
            });

            if (mode !== "body" && (isPri || isSec || isSelM)) {
                ctx.save();
                ctx.beginPath();
                ctx.moveTo(polyPts[0].sx, polyPts[0].sy);
                for (var vj = 1; vj < polyPts.length; vj++)
                    ctx.lineTo(polyPts[vj].sx, polyPts[vj].sy);
                ctx.closePath();

                if (isPri) {
                    if (!tintShaderActive) {
                        ctx.fillStyle = _rgba(colPrimary, isSelM ? 0.62 : 0.55);
                        ctx.fill();
                    }
                    ctx.strokeStyle = _rgba(colPrimary, tintShaderActive ? (isSelM ? 0.72 : 0.40) : 0.85);
                    ctx.lineWidth = tintShaderActive ? (isSelM ? 1.5 : 0.9) : (isSelM ? 2.0 : 1.5);
                    ctx.stroke();
                } else if (isSec) {
                    if (!tintShaderActive) {
                        ctx.fillStyle = _rgba(colSecondary, isSelM ? 0.45 : 0.35);
                        ctx.fill();
                    }
                    ctx.strokeStyle = _rgba(colSecondary, tintShaderActive ? (isSelM ? 0.58 : 0.32) : 0.72);
                    ctx.lineWidth = tintShaderActive ? (isSelM ? 1.3 : 0.8) : (isSelM ? 1.6 : 1.1);
                    ctx.stroke();
                } else {
                    ctx.fillStyle = _rgba(colAccent, 0.25);
                    ctx.fill();
                    ctx.strokeStyle = _rgba(colAccent, 0.86);
                    ctx.lineWidth = 1.6;
                    ctx.stroke();
                }
                ctx.restore();
            } else if (mode === "body" && isSelM) {
                ctx.save();
                ctx.beginPath();
                ctx.moveTo(polyPts[0].sx, polyPts[0].sy);
                for (var vk = 1; vk < polyPts.length; vk++)
                    ctx.lineTo(polyPts[vk].sx, polyPts[vk].sy);
                ctx.closePath();
                ctx.fillStyle = _rgba(colAccent, 0.22);
                ctx.fill();
                ctx.strokeStyle = _rgba(colAccent, 0.80);
                ctx.lineWidth = 1.4;
                ctx.stroke();
                ctx.restore();
            }
        }
    }

    var ringHitZones = showRings
        ? _paintMeasurementCallouts(ctx, width, height, ringLayouts, chipW, colPrimary, colOutline, colText, colCardBg, options.chipTopInsetLeft, options.chipTopInsetRight, calloutLayer)
        : [];

    return {
        hitZones: hitZones,
        ringZones: ringHitZones
    };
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

    var colSurface = _parseColor(options.surfaceColor || options.labelBgColor, { r: 27, g: 32, b: 43, a: 1 });
    var colOutline = _parseColor(options.outlineColor, { r: 105, g: 118, b: 140, a: 1 });
    var colPrimary = _parseColor(options.primaryColor, { r: 224, g: 92, b: 78, a: 1 });
    var colSecondary = _parseColor(options.secondaryColor, { r: 222, g: 162, b: 74, a: 1 });
    var colAccent = _parseColor(options.accentColor, { r: 88, g: 168, b: 228, a: 1 });
    var colText = _parseColor(options.textColor, { r: 215, g: 220, b: 228, a: 1 });
    var colCardBg = _parseColor(options.labelBgColor || options.surfaceColor, { r: 26, g: 31, b: 42, a: 0.94 });

    var skinPalette = _makeTonePalette(colSurface, colText);
    var primaryPalette = _makeColorTonePalette(colPrimary);
    var secondaryPalette = _makeColorTonePalette(colSecondary);
    var accentPalette = _makeColorTonePalette(colAccent);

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

    var chipW = Math.round(_clamp(width * 0.22, 78, 112));
    var padX = showRings ? (chipW + 10) : Math.min(width * 0.06, 16);
    var usableW = Math.max(40, width - padX * 2);
    var usableH = Math.max(60, height - 10);
    var scale = Math.min(usableW / 1.65, usableH / 3.45);
    var cx = width * 0.5;
    var cy = height * 0.505;

    // Ground soft radial shadow directly below soles (no outlined pedestal)
    var floorY = Math.min(height - 10, cy + 1.62 * scale);
    var shadowRx = Math.max(12, scale * 0.64);
    var shadowRy = Math.max(4, scale * 0.14);
    ctx.save();
    ctx.beginPath();
    var shSteps = 24;
    for (var si = 0; si < shSteps; si++) {
        var sang = (si / shSteps) * Math.PI * 2;
        var spx = cx + Math.cos(sang) * shadowRx;
        var spy = floorY + Math.sin(sang) * shadowRy;
        if (si === 0)
            ctx.moveTo(spx, spy);
        else
            ctx.lineTo(spx, spy);
    }
    ctx.closePath();
    var shGrad = ctx.createRadialGradient(cx, floorY, 1, cx, floorY, shadowRx);
    shGrad.addColorStop(0.0, skinPalette.isDark ? "rgba(0,0,0,0.34)" : "rgba(18,22,30,0.22)");
    shGrad.addColorStop(0.65, skinPalette.isDark ? "rgba(0,0,0,0.14)" : "rgba(18,22,30,0.08)");
    shGrad.addColorStop(1.0, "rgba(0,0,0,0)");
    ctx.fillStyle = shGrad;
    ctx.fill();
    ctx.restore();

    var headInfo = _buildHeadSections(props);
    var neckSecs = _buildNeckSections(props);
    var torsoSecs = _buildTorsoSections(props);
    var limbList = _buildLimbParts(props);

    function buildCoreGroupRenderable(name, secs, topCapPt, botCapPt, isTorso) {
        var leftPts = [];
        var rightPts = [];
        var zSum = 0;
        for (var i = 0; i < secs.length; i++) {
            var ex = _ellipseSilhouetteExtremes(secs[i], yawRad, pitchRad, cx, cy, scale);
            leftPts.push(ex.left);
            rightPts.push(ex.right);
            zSum += (ex.left.z + ex.right.z) * 0.5;
        }
        var poly = [];
        if (topCapPt)
            poly.push(topCapPt);
        for (var l = 0; l < leftPts.length; l++)
            poly.push(leftPts[l]);
        if (botCapPt)
            poly.push(botCapPt);
        for (var r = rightPts.length - 1; r >= 0; r--)
            poly.push(rightPts[r]);

        var midIdx = Math.floor(leftPts.length * 0.5);
        return {
            kind: "core",
            partKey: name,
            isTorso: Boolean(isTorso),
            poly: poly,
            g0: leftPts[midIdx],
            g1: rightPts[midIdx],
            depth: (zSum / secs.length) + (name === "head" ? 0.02 : 0.0)
        };
    }

    var headTop = _project(0, headInfo.cy - headInfo.ry, headInfo.cz, yawRad, pitchRad, cx, cy, scale);
    var headBot = _project(0, headInfo.cy + headInfo.ry, headInfo.cz + 0.015, yawRad, pitchRad, cx, cy, scale);
    var torsoTop = _project(0, -1.23, -0.01, yawRad, pitchRad, cx, cy, scale);
    var torsoBot = _project(0, 0.08, -0.01, yawRad, pitchRad, cx, cy, scale);

    var renderParts = [
        buildCoreGroupRenderable("head", headInfo.sections, headTop, headBot, false),
        buildCoreGroupRenderable("neck", neckSecs, null, null, false),
        buildCoreGroupRenderable("torso", torsoSecs, torsoTop, torsoBot, true)
    ];

    for (var li = 0; li < limbList.length; li++) {
        var lb = limbList[li];
        var nSamples = 10;
        var centers = [];
        var zSumL = 0;
        var maxScreenR = 0;
        for (var k = 0; k < nSamples; k++) {
            var tv = k / (nSamples - 1);
            var px = _lerp(lb.p0[0], lb.p1[0], tv);
            var py = _lerp(lb.p0[1], lb.p1[1], tv);
            var pz = _lerp(lb.p0[2], lb.p1[2], tv);
            var pr = _project(px, py, pz, yawRad, pitchRad, cx, cy, scale);
            var radPx = Math.max(1.8, _evalProfile(lb.stops, tv) * lb.rScale * scale * pr.persp);
            centers.push({ sx: pr.sx, sy: pr.sy, z: pr.z, r: radPx });
            zSumL += pr.z;
            if (radPx > maxScreenR)
                maxScreenR = radPx;
        }
        var pStart = centers[0];
        var pEnd = centers[nSamples - 1];
        var adx = pEnd.sx - pStart.sx;
        var ady = pEnd.sy - pStart.sy;
        var alen = Math.hypot(adx, ady);
        var foreshortened = alen < (maxScreenR * 0.55);

        var leftSide = [];
        var rightSide = [];
        var nx = 1;
        var ny = 0;
        if (!foreshortened && alen > 0.001) {
            nx = -ady / alen;
            ny = adx / alen;
            // Keep nx pointing generally screen-right so gLeft -> gRight shines from screen-left
            if (nx < 0) {
                nx = -nx;
                ny = -ny;
            }
            for (var cIdx = 0; cIdx < centers.length; cIdx++) {
                var c = centers[cIdx];
                leftSide.push({ sx: c.sx - nx * c.r, sy: c.sy - ny * c.r });
                rightSide.push({ sx: c.sx + nx * c.r, sy: c.sy + ny * c.r });
            }
        }

        renderParts.push({
            kind: "limb",
            partKey: lb.partKey,
            limb: lb,
            centers: centers,
            foreshortened: foreshortened,
            leftSide: leftSide,
            rightSide: rightSide,
            nx: nx,
            ny: ny,
            ax: alen > 0.001 ? adx / alen : 0,
            ay: alen > 0.001 ? ady / alen : 1,
            depth: zSumL / nSamples
        });
    }

    renderParts.sort(function(a, b) { return a.depth - b.depth; });

    // Prepare measurement rings (front/back splits computed with true outward normals)
    var measurementsObj = options.measurements && typeof options.measurements === "object" ? options.measurements : {};
    var ringLayouts = [];
    if (showRings) {
        var armCandidates = [];
        var thighCandidates = [];
        var shinCandidates = [];
        for (var lri = 0; lri < limbList.length; lri++) {
            var ll = limbList[lri];
            var midP = _sampleLimb3D(ll, ll.partKey === "arm" || ll.partKey === "upper_arm" ? 0.5 : (ll.partKey === "thigh" ? 0.25 : 0.30), 0);
            var mProj = _project(midP.x, midP.y, midP.z, yawRad, pitchRad, cx, cy, scale);
            if (ll.partKey === "upper_arm")
                armCandidates.push({ limb: ll, sx: mProj.sx });
            else if (ll.partKey === "thigh")
                thighCandidates.push({ limb: ll, sx: mProj.sx });
            else if (ll.partKey === "shin")
                shinCandidates.push({ limb: ll, sx: mProj.sx });
        }
        armCandidates.sort(function(a, b) { return a.sx - b.sx; });
        thighCandidates.sort(function(a, b) { return a.sx - b.sx; });
        shinCandidates.sort(function(a, b) { return b.sx - a.sx; });

        var ringSteps = 36;
        for (var zi = 0; zi < MEASUREMENT_ZONES.length; zi++) {
            var zSpec = MEASUREMENT_ZONES[zi];
            var val = Number(measurementsObj[zSpec.key]) || 0;
            var isSel = selectedZone === zSpec.key;
            if (zSpec.key === "hipCm" && !props.isFemale && val <= 0 && !isSel)
                continue;

            var ringPts = [];
            if (zSpec.key === "neckCm") {
                var ns = neckSecs[Math.floor(neckSecs.length * 0.45)];
                var nrx = ns.rx * 1.04;
                var nrz = ns.rz * 1.04;
                for (var nk = 0; nk <= ringSteps; nk++) {
                    var angN = (nk / ringSteps) * Math.PI * 2;
                    var spN = Math.sin(angN);
                    var cpN = Math.cos(angN);
                    var prN = _project(nrx * spN, zSpec.y, ns.cz + nrz * cpN, yawRad, pitchRad, cx, cy, scale);
                    var rnN = _rotateNormal(spN, 0, cpN, yawRad, pitchRad);
                    ringPts.push({ sx: prN.sx, sy: prN.sy, z: prN.z, nz: rnN.z });
                }
            } else if (zSpec.key === "shouldersCm" || zSpec.key === "chestCm" || zSpec.key === "waistCm" || zSpec.key === "hipCm") {
                var tSec = _sampleTorsoAtY(torsoSecs, zSpec.y);
                var trx = (zSpec.key === "shouldersCm" ? (props.shoulderHalf + 0.12) : tSec.rx) * 1.04;
                var trz = (zSpec.key === "shouldersCm" ? 0.21 : tSec.rz) * 1.04;
                for (var tk = 0; tk <= ringSteps; tk++) {
                    var angT = (tk / ringSteps) * Math.PI * 2;
                    var spT = Math.sin(angT);
                    var cpT = Math.cos(angT);
                    var prT = _project(trx * spT, zSpec.y, tSec.cz + trz * cpT, yawRad, pitchRad, cx, cy, scale);
                    var rnT = _rotateNormal(spT / Math.max(0.05, trx), 0, cpT / Math.max(0.05, trz), yawRad, pitchRad);
                    ringPts.push({ sx: prT.sx, sy: prT.sy, z: prT.z, nz: rnT.z });
                }
            } else {
                var targetLimb = null;
                if (zSpec.key === "armCm" && armCandidates.length > 0)
                    targetLimb = armCandidates[0].limb;
                else if (zSpec.key === "thighCm" && thighCandidates.length > 0)
                    targetLimb = thighCandidates[0].limb;
                else if (zSpec.key === "calfCm" && shinCandidates.length > 0)
                    targetLimb = shinCandidates[0].limb;

                if (targetLimb) {
                    for (var lk = 0; lk <= ringSteps; lk++) {
                        var angL = (lk / ringSteps) * Math.PI * 2;
                        var smp = _sampleLimb3D(targetLimb, zSpec.v, angL);
                        var lx0 = _lerp(targetLimb.p0[0], targetLimb.p1[0], zSpec.v);
                        var ly0 = _lerp(targetLimb.p0[1], targetLimb.p1[1], zSpec.v);
                        var lz0 = _lerp(targetLimb.p0[2], targetLimb.p1[2], zSpec.v);
                        var rxL = lx0 + (smp.x - lx0) * 1.05;
                        var ryL = ly0 + (smp.y - ly0) * 1.05;
                        var rzL = lz0 + (smp.z - lz0) * 1.05;
                        var prL = _project(rxL, ryL, rzL, yawRad, pitchRad, cx, cy, scale);
                        var rnL = _rotateNormal(smp.nx, smp.ny, smp.nz, yawRad, pitchRad);
                        ringPts.push({ sx: prL.sx, sy: prL.sy, z: prL.z, nz: rnL.z });
                    }
                }
            }

            if (ringPts.length > 0) {
                var ringCol = isSel ? colPrimary : (val > 0 ? colAccent : colOutline);
                ringLayouts.push({ spec: zSpec, pts: ringPts, value: val, selected: isSel, col: ringCol });
            }
        }
    }

    function traceLimbTubePath(part) {
        var centers = part.centers;
        var leftSide = part.leftSide;
        var rightSide = part.rightSide;
        var p0 = centers[0];
        var pN = centers[centers.length - 1];
        var capLeft = Math.atan2(-part.ny, -part.nx);
        var capRight = capLeft + Math.PI;
        var testMid = capLeft + Math.PI * 0.5;
        var capCCW = (Math.cos(testMid) * part.ax + Math.sin(testMid) * part.ay) < 0;

        ctx.beginPath();
        ctx.moveTo(leftSide[0].sx, leftSide[0].sy);
        for (var i = 0; i < leftSide.length - 1; i++) {
            var mx = (leftSide[i].sx + leftSide[i + 1].sx) * 0.5;
            var my = (leftSide[i].sy + leftSide[i + 1].sy) * 0.5;
            ctx.quadraticCurveTo(leftSide[i].sx, leftSide[i].sy, mx, my);
        }
        ctx.lineTo(leftSide[leftSide.length - 1].sx, leftSide[leftSide.length - 1].sy);
        ctx.arc(pN.sx, pN.sy, pN.r, capLeft, capRight, capCCW);
        for (var j = rightSide.length - 1; j > 0; j--) {
            var rmx = (rightSide[j].sx + rightSide[j - 1].sx) * 0.5;
            var rmy = (rightSide[j].sy + rightSide[j - 1].sy) * 0.5;
            ctx.quadraticCurveTo(rightSide[j].sx, rightSide[j].sy, rmx, rmy);
        }
        ctx.lineTo(rightSide[0].sx, rightSide[0].sy);
        ctx.arc(p0.sx, p0.sy, p0.r, capRight, capLeft, capCCW);
        ctx.closePath();
    }

    var hitZones = [];

    function drawMusclePatchesForPart(partKey, limbObj, clipBuilder) {
        var candidates = [];
        for (var mi = 0; mi < MUSCLE_PATCH_SPECS.length; mi++) {
            var sp = MUSCLE_PATCH_SPECS[mi];
            if (sp.part !== partKey)
                continue;
            var sampler = (partKey === "torso")
                ? (function(yVal, phiVal) { return _sampleTorso3D(torsoSecs, yVal, phiVal); })
                : (function(vVal, phiVal) { return _sampleLimb3D(limbObj, vVal, phiVal); });
            var patch = _samplePatchOutline(sp, sampler, yawRad, pitchRad, cx, cy, scale);
            if (patch)
                candidates.push(patch);
        }
        if (candidates.length === 0)
            return;

        ctx.save();
        clipBuilder();
        ctx.clip();

        for (var ci = 0; ci < candidates.length; ci++) {
            var cp = candidates[ci];
            var mName = cp.muscle;
            var isPri = Boolean(primarySet[mName]);
            var isSec = Boolean(secondarySet[mName]);
            var isSelM = Boolean(selectedMuscle && selectedMuscle === mName);
            var isTargeted = isPri || isSec || isSelM;

            if (!isTargeted && mode !== "muscle")
                continue;

            var fade = _clamp((cp.nz - 0.15) / 0.35, 0, 1);
            var minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9;
            for (var pi = 0; pi < cp.pts.length; pi++) {
                var pPt = cp.pts[pi];
                if (pPt.sx < minX) minX = pPt.sx;
                if (pPt.sx > maxX) maxX = pPt.sx;
                if (pPt.sy < minY) minY = pPt.sy;
                if (pPt.sy > maxY) maxY = pPt.sy;
            }

            _traceSmoothedPolygon(ctx, cp.pts);

            if (isTargeted) {
                var mPal = isPri ? primaryPalette : (isSec ? secondaryPalette : accentPalette);
                var pAlpha = 0.88 * fade;
                _applyPartGradient(ctx, minX, (minY + maxY) * 0.5, maxX, (minY + maxY) * 0.5, mPal, pAlpha);
                ctx.fill();
                ctx.strokeStyle = _rgba(mPal.skin, 0.20 * fade);
                ctx.lineWidth = isSelM ? 1.4 : 0.8;
                ctx.stroke();
            } else {
                // Non-targeted anatomy contour lines only in "muscle" mode
                ctx.strokeStyle = _rgba(colOutline, 0.11 * fade);
                ctx.lineWidth = 0.9;
                ctx.stroke();
            }

            hitZones.push({
                muscle: mName,
                poly: cp.pts,
                z: cp.z
            });
        }
        ctx.restore();
    }

    // Paint outer callout leader lines behind the mannequin so hanging limbs & torso
    // naturally occlude any leader segment (zero lines ever cross over the body).
    var calloutLayout = showRings
        ? _layoutMeasurementCallouts(width, height, ringLayouts, chipW, options.chipTopInsetLeft, options.chipTopInsetRight)
        : { placed: [], ringZones: [] };
    if (showRings)
        _paintMeasurementLeaders(ctx, calloutLayout.placed);

    // Paint all body parts back-to-front
    for (var ri = 0; ri < renderParts.length; ri++) {
        var rPart = renderParts[ri];
        if (rPart.kind === "core") {
            ctx.save();
            _traceSmoothedPolygon(ctx, rPart.poly);
            _applyPartGradient(ctx, rPart.g0.sx, rPart.g0.sy, rPart.g1.sx, rPart.g1.sy, skinPalette, 1.0);
            ctx.fill();
            ctx.restore();

            if (rPart.isTorso) {
                drawMusclePatchesForPart("torso", null, function() {
                    _traceSmoothedPolygon(ctx, rPart.poly);
                });
            }
        } else {
            if (rPart.foreshortened) {
                // Pointing toward viewer (e.g., front-view foot): draw shaded circles back-to-front
                var sortedSamples = rPart.centers.slice().sort(function(a, b) { return a.z - b.z; });
                for (var fsi = 0; fsi < sortedSamples.length; fsi++) {
                    var fs = sortedSamples[fsi];
                    ctx.save();
                    ctx.beginPath();
                    ctx.arc(fs.sx, fs.sy, fs.r, 0, Math.PI * 2);
                    _applyPartGradient(ctx, fs.sx - fs.r, fs.sy, fs.sx + fs.r, fs.sy, skinPalette, 1.0);
                    ctx.fill();
                    if (fsi === sortedSamples.length - 1 || fsi === 0) {
                        ctx.strokeStyle = _rgba(skinPalette.shade, 0.28);
                        ctx.lineWidth = 1.0;
                        ctx.stroke();
                    }
                    ctx.restore();
                }
            } else {
                var midC = rPart.centers[Math.floor(rPart.centers.length * 0.5)];
                var gx0 = midC.sx - rPart.nx * midC.r;
                var gy0 = midC.sy - rPart.ny * midC.r;
                var gx1 = midC.sx + rPart.nx * midC.r;
                var gy1 = midC.sy + rPart.ny * midC.r;

                ctx.save();
                traceLimbTubePath(rPart);
                _applyPartGradient(ctx, gx0, gy0, gx1, gy1, skinPalette, 1.0);
                ctx.fill();
                // Soft limb separator stroke so arms & legs cleanly separate without heavy joint lines
                ctx.strokeStyle = _rgba(skinPalette.shade, 0.15);
                ctx.lineWidth = 0.9;
                ctx.stroke();
                ctx.restore();

                drawMusclePatchesForPart(rPart.partKey, rPart.limb, function() {
                    traceLimbTubePath(rPart);
                });
            }
        }
    }

    // Paint non-overlapping measurement chips on top (leaders already painted behind mannequin)
    var ringHitZones = calloutLayout.ringZones;
    if (showRings)
        _paintMeasurementChips(ctx, calloutLayout.placed, chipW, colPrimary, colOutline, colText, colCardBg);

    return {
        hitZones: hitZones,
        ringZones: ringHitZones
    };
}

function _pointInPoly(x, y, poly) {
    if (!poly || poly.length < 3)
        return false;
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
        var xi = poly[i].sx, yi = poly[i].sy;
        var xj = poly[j].sx, yj = poly[j].sy;
        var intersect = ((yi > y) !== (yj > y)) && (x < ((xj - xi) * (y - yi)) / ((yj - yi) || 1e-6) + xi);
        if (intersect)
            inside = !inside;
    }
    return inside;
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
        var hit = false;
        if (h.poly) {
            hit = _pointInPoly(x, y, h.poly);
        } else if (h.r !== undefined) {
            hit = Math.hypot(x - h.x, y - h.y) <= h.r;
        }
        if (hit) {
            if (!best || h.z > best.z)
                best = h;
        }
    }
    if (best)
        return { kind: "muscle", key: best.muscle };
    return { kind: "", key: "" };
}
