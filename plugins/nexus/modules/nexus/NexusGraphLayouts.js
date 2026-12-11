.pragma library

var MODES = ["constellation", "cortex", "radial", "timeline"];

var MODE_META = {
    "constellation": { id: "constellation", label: "Constellation", icon: "hub", supports2D: true, supports3D: true },
    "cortex": { id: "cortex", label: "Cortex", icon: "psychology", supports2D: false, supports3D: true },
    "radial": { id: "radial", label: "Radial", icon: "donut_large", supports2D: true, supports3D: false },
    "timeline": { id: "timeline", label: "Timeline", icon: "timeline", supports2D: true, supports3D: false }
};

function normalizeMode(mode) {
    var key = String(mode || "constellation").toLowerCase();
    for (var i = 0; i < MODES.length; ++i) {
        if (MODES[i] === key)
            return key;
    }
    return "constellation";
}

function modeSupports2D(mode) {
    var meta = MODE_META[normalizeMode(mode)];
    return meta ? Boolean(meta.supports2D) : true;
}

function modeSupports3D(mode) {
    var meta = MODE_META[normalizeMode(mode)];
    return meta ? Boolean(meta.supports3D) : true;
}

function _clamp(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

// Continuous note-count visual adaptation profile for Cortex (3D), Radial (2D) & Timeline (2D)
function computeAdaptiveProfile(nodeCount, edgeCount) {
    var n = Math.max(1, Number(nodeCount) || 1);
    var e = Math.max(0, Number(edgeCount) || 0);
    var tier = n <= 24 ? "sparse" : (n <= 110 ? "medium" : (n <= 360 ? "dense" : "massive"));
    // Smooth continuous node-radius boost: bold & unmistakable on small vaults, crisp & distinct on huge vaults
    var logN = Math.log(Math.max(2, n)) / Math.LN10; // ~0.30 (2) -> 1.0 (10) -> 2.0 (100) -> 3.0 (1000)
    var logE = Math.log(Math.max(2, e + 1)) / Math.LN10;
    var nodeScaleMul = _clamp(3.65 - logN * 0.82, 1.32, 3.35);
    var minNodePx = n <= 24 ? 4.4 : (n <= 110 ? 3.2 : (n <= 360 ? 2.4 : 1.85));
    var edgeAlphaMul = _clamp(2.20 - logN * 0.42 - Math.max(0.0, logE - 1.5) * 0.22, 0.52, 2.05);
    var edgeWidthMul = _clamp(1.75 - logN * 0.30, 0.85, 1.60);
    var guideAlphaMul = _clamp(1.22 - logN * 0.14, 0.78, 1.18);
    var autoLabelAll = (n <= 28);
    var maxLabels = n <= 28 ? 28 : (n <= 120 ? 34 : 26);
    var maxGuidePills = n <= 16 ? 8 : (n <= 90 ? 10 : 12);
    var showDensityBars = (n >= 18);
    var bundleEdges = (e <= 900);
    return {
        nodeCount: n,
        edgeCount: e,
        tier: tier,
        nodeScaleMul: nodeScaleMul,
        minNodePx: minNodePx,
        edgeAlphaMul: edgeAlphaMul,
        edgeWidthMul: edgeWidthMul,
        guideAlphaMul: guideAlphaMul,
        autoLabelAll: autoLabelAll,
        maxLabels: maxLabels,
        maxGuidePills: maxGuidePills,
        showDensityBars: showDensityBars,
        bundleEdges: bundleEdges
    };
}

function _hashStr(s) {
    var h = 2166136261;
    var str = String(s || "");
    for (var i = 0; i < str.length; ++i)
        h = ((h ^ str.charCodeAt(i)) * 16777619) >>> 0;
    return h >>> 0;
}

function _topFolderForNode(n) {
    if (!n)
        return "Root";
    if (n.isTagNode)
        return "Tags";
    var rp = String(n.relPath || n.folder || n.group || "");
    var slash = rp.indexOf("/");
    if (slash > 0)
        return rp.substring(0, slash);
    if (rp.length > 0 && rp.indexOf(".md") === -1)
        return rp;
    return "Root";
}

function _folderColorIndex(label) {
    if (label === "__orphans__" || label === "Orphans")
        return -1;
    return _hashStr(label) % 12;
}

function _shortLabel(text, maxLen) {
    var s = String(text || "").replace(/^\d+[_-]/, "");
    if (s.length === 0)
        s = String(text || "");
    if (s.length <= maxLen)
        return s;
    return s.substring(0, Math.max(2, maxLen - 1)) + "…";
}

function _clamp01Margin(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

function _parseNodeTimestamp(n, mtimeByRelPath) {
    var rp = String((n && n.relPath) || "");
    if (mtimeByRelPath && rp.length > 0 && mtimeByRelPath[rp] > 0)
        return Number(mtimeByRelPath[rp]);
    if (n && Number(n.mtimeSecs) > 0)
        return Number(n.mtimeSecs);
    if (n && Number(n.mtime) > 0)
        return Number(n.mtime);
    var hay = rp + " " + String((n && n.title) || "");
    var mFull = hay.match(/(?:^|[^\d])((?:19|20)\d{2})[-_.\/](\d{1,2})[-_.\/](\d{1,2})(?:$|[^\d])/);
    if (mFull) {
        var yr = Number(mFull[1]);
        var mo = Number(mFull[2]);
        var dy = Number(mFull[3]);
        if (mo >= 1 && mo <= 12 && dy >= 1 && dy <= 31)
            return Math.floor(Date.UTC(yr, mo - 1, dy) / 1000);
    }
    var mDdMm = hay.match(/(?:^|[^\d])(\d{1,2})-(\d{1,2})-((?:19|20)\d{2})(?:$|[^\d])/);
    if (mDdMm) {
        var d2 = Number(mDdMm[1]);
        var m2 = Number(mDdMm[2]);
        var y2 = Number(mDdMm[3]);
        if (m2 >= 1 && m2 <= 12 && d2 >= 1 && d2 <= 31)
            return Math.floor(Date.UTC(y2, m2 - 1, d2) / 1000);
    }
    var mYm = hay.match(/(?:^|[^\d])((?:19|20)\d{2})[-_.\/](\d{1,2})(?:$|[^\d])/);
    if (mYm) {
        var y3 = Number(mYm[1]);
        var m3 = Number(mYm[2]);
        if (m3 >= 1 && m3 <= 12)
            return Math.floor(Date.UTC(y3, m3 - 1, 15) / 1000);
    }
    return 0;
}

function _formatTickDate(tsSec, spanSecs, forceDetail) {
    var d = new Date(tsSec * 1000);
    var y = d.getUTCFullYear();
    var m = d.getUTCMonth() + 1;
    var day = d.getUTCDate();
    var hh = d.getUTCHours();
    var mn = d.getUTCMinutes();
    var sc = d.getUTCSeconds();
    var mm = m < 10 ? ("0" + m) : String(m);
    var dd = day < 10 ? ("0" + day) : String(day);
    var hStr = hh < 10 ? ("0" + hh) : String(hh);
    var mStr = mn < 10 ? ("0" + mn) : String(mn);
    var sStr = sc < 10 ? ("0" + sc) : String(sc);
    if (forceDetail === "sec" || spanSecs < 300)
        return hStr + ":" + mStr + ":" + sStr;
    if (forceDetail === "hm" || spanSecs < 6 * 3600)
        return hStr + ":" + mStr;
    if (forceDetail === "dayhm" || spanSecs < 48 * 3600)
        return mm + "-" + dd + " " + hStr + ":" + mStr;
    if (forceDetail === "ymd")
        return y + "-" + mm + "-" + dd;
    if (forceDetail === "md")
        return mm + "-" + dd;
    if (spanSecs > 180 * 86400)
        return y + "-" + mm;
    return mm + "-" + dd;
}

// ─── 1. CORTEX (Strictly 3D Organic Second Brain: Gyri/Sulci, Cerebellum & Curved Synaptic Tracts) ───
function _computeCortex(nodes, degBuf, clusterIdBuf, isOrphanBuf, edgeCount, edges) {
    var nLen = nodes.length;
    var x2 = new Float32Array(nLen);
    var y2 = new Float32Array(nLen);
    var x3 = new Float32Array(nLen);
    var y3 = new Float32Array(nLen);
    var z3 = new Float32Array(nLen);
    var adaptive = computeAdaptiveProfile(nLen, edgeCount);

    var idToIdx = Object.create(null);
    var groupMap = Object.create(null);
    var orphanList = [];
    var tagBridge = [];
    var maxDeg = 1;
    for (var i = 0; i < nLen; ++i) {
        var n = nodes[i];
        if (n && n.id !== undefined)
            idToIdx[String(n.id)] = i;
        var dg = degBuf ? degBuf[i] : Number((n && n.degree) || 0);
        if (dg > maxDeg)
            maxDeg = dg;
    }
    for (var i = 0; i < nLen; ++i) {
        var n = nodes[i];
        var isOrph = isOrphanBuf ? (isOrphanBuf[i] === 1) : Boolean(n && n.isOrphan);
        if (isOrph) {
            orphanList.push(i);
            continue;
        }
        if (n && n.isTagNode) {
            tagBridge.push(i);
            continue;
        }
        var folder = _topFolderForNode(n);
        if (folder === "Root" && clusterIdBuf && clusterIdBuf[i] >= 0)
            folder = "Topic " + (clusterIdBuf[i] + 1);
        if (!groupMap[folder])
            groupMap[folder] = [];
        groupMap[folder].push(i);
    }

    var groups = Object.keys(groupMap).map(function(k) {
        return { label: k, members: groupMap[k] };
    });
    if (groups.length === 0 && nLen > 0 && tagBridge.length > 0) {
        groups.push({ label: "Tags", members: tagBridge.slice() });
        tagBridge = [];
    }
    if (groups.length === 0 && nLen > 0 && orphanList.length > 0) {
        groups.push({ label: "Notes", members: orphanList.slice() });
        orphanList = [];
    }
    groups.sort(function(a, b) {
        return b.members.length - a.members.length || (a.label < b.label ? -1 : 1);
    });

    // Cap tiny tail folders so cortical lobes remain legible even on huge vaults
    var maxLobes = adaptive.maxGuidePills;
    if (groups.length > maxLobes) {
        var kept = groups.slice(0, maxLobes - 1);
        var restMembers = [];
        for (var rg = maxLobes - 1; rg < groups.length; ++rg) {
            var tailMembers = groups[rg].members;
            for (var tm = 0; tm < tailMembers.length; ++tm)
                restMembers.push(tailMembers[tm]);
        }
        kept.push({ label: "Other", members: restMembers });
        groups = kept;
    }

    var totalLinkedNonTag = 0;
    for (var gt = 0; gt < groups.length; ++gt)
        totalLinkedNonTag += groups[gt].members.length;

    // Eliminate dominant-folder hemisphere imbalance / bowtie skew:
    // If one mega-folder > 52% of linked non-tag notes, keep its lobe badge on Left (-1)
    // and partition secondary sub-clusters cleanly across Left & Right cortical territories.
    var leftTerritories = [];
    var rightTerritories = [];
    var leftTotal = 0;
    var rightTotal = 0;
    for (var g = 0; g < groups.length; ++g) {
        var grp = groups[g];
        var mem = grp.members.slice();
        mem.sort(function(a, b) {
            var da = degBuf ? degBuf[a] : 0;
            var db = degBuf ? degBuf[b] : 0;
            return db - da || a - b;
        });
        if (g === 0 && mem.length > totalLinkedNonTag * 0.52 && mem.length >= 24) {
            var leftShare = [];
            var rightShare = [];
            for (var mi = 0; mi < mem.length; ++mi) {
                var subHash = clusterIdBuf ? (clusterIdBuf[mem[mi]] & 1) : (mi & 1);
                if (leftShare.length <= rightShare.length + 2 && (subHash === 0 || rightShare.length >= Math.floor(mem.length * 0.48)))
                    leftShare.push(mem[mi]);
                else
                    rightShare.push(mem[mi]);
            }
            leftTerritories.push({
                label: grp.label,
                badgeCount: mem.length,
                showBadge: true,
                members: leftShare
            });
            leftTotal += leftShare.length;
            if (rightShare.length > 0) {
                rightTerritories.push({
                    label: grp.label,
                    badgeCount: mem.length,
                    showBadge: false,
                    members: rightShare
                });
                rightTotal += rightShare.length;
            }
        } else {
            var targetSide = (leftTotal <= rightTotal) ? -1 : 1;
            var terr = {
                label: grp.label,
                badgeCount: mem.length,
                showBadge: true,
                members: mem
            };
            if (targetSide < 0) {
                leftTerritories.push(terr);
                leftTotal += mem.length;
            } else {
                rightTerritories.push(terr);
                rightTotal += mem.length;
            }
        }
    }

    // Anatomical human cerebral proportions (width : height : length ~= 0.96 : 0.86 : 1.72)
    // u in [0..1]: Anterior Frontal pole (0) -> Parietal crown (0.5) -> Posterior Occipital pole (1)
    // v in [0..1]: Medial wall (0) -> Dorsal crown (0.28) -> Lateral temporal flank (0.64) -> Ventral floor (0.88) -> Medial (1)
    var scale3D = _clamp(0.49 + Math.min(1.0, Math.log(Math.max(2, nLen)) / Math.log(240)) * 0.03, 0.49, 0.52);
    var gapX = 0.044;

    function brainSurfacePt(side, u, v, shellScale, includeGyri) {
        var sR = shellScale !== undefined ? shellScale : 1.0;
        var angU = u * Math.PI;
        var sinU = Math.sin(angU);
        // Cranial anterior->posterior width: gently narrower frontal pole, broad parietal/temporal middle, rounded occipital back
        var poleTapering = Math.pow(Math.max(0.0, sinU), 0.46);
        var envW = poleTapering * (0.86 + 0.14 * Math.sin(Math.pow(u, 0.72) * Math.PI) + 0.06 * Math.sin(u * Math.PI * 2.0));
        // Cranial height: lofty rounded frontal-parietal vault, curved occipital shelf cradling cerebellum
        var parietalArch = 0.94 + 0.14 * Math.sin(Math.pow(_clamp((u - 0.08) / 0.86, 0.0, 1.0), 0.85) * Math.PI);
        var envH = poleTapering * parietalArch;

        var phi = v * Math.PI * 2.0;
        var rawLat = 0.5 * (1.0 - Math.cos(phi));
        var latShape = Math.pow(Math.max(0.0, rawLat), 0.54);
        var vert = -Math.sin(phi); // -1 dorsal crown, +1 ventral base

        // Asymmetric dorsoventral anatomy + Temporal lobe bulge + Occipital tentorial notch + Sylvian crease
        var yLocal;
        var latMod = 1.0;
        if (vert < 0.0) {
            // High arched frontal & parietal cortex
            yLocal = vert * (0.74 + 0.06 * Math.sin(u * Math.PI));
        } else {
            // Temporal lobe bulges ventro-laterally in mid-anterior half [0.24..0.68];
            // Posterior occipital cortex lifts upward [0.64..1.0] to cradle cerebellum underneath.
            var temporalBulge = Math.sin(_clamp((u - 0.22) / 0.46, 0.0, 1.0) * Math.PI);
            var occipitalNotch = Math.pow(_clamp((u - 0.58) / 0.42, 0.0, 1.0), 1.25);
            yLocal = vert * (0.34 + 0.24 * temporalBulge * latShape - 0.20 * occipitalNotch);
            latMod += 0.10 * temporalBulge * Math.max(0.0, Math.sin(phi - Math.PI * 1.15));
        }
        // Subtle lateral Sylvian fissure indentation separating fronto-parietal operculum & temporal lobe
        var sylvianBand = Math.sin(_clamp((u - 0.18) / 0.52, 0.0, 1.0) * Math.PI);
        var sylvianDip = sylvianBand * Math.exp(-Math.pow((v - 0.62) / 0.085, 2.0));
        // Subtle smooth multi-harmonic gyri & sulci cortical folds (~+/-4.2%)
        var gyriMod = 1.0;
        if (includeGyri !== false) {
            var w1 = Math.sin(u * 19.0 + phi * 3.0);
            var w2 = Math.cos(u * 13.0 - phi * 5.0);
            gyriMod = 1.0 + 0.042 * (0.58 * w1 + 0.42 * w2) * sinU - 0.055 * sylvianDip;
        }

        var x0 = side * (gapX + (0.64 * envW * latShape * latMod * gyriMod) * sR);
        var y0 = (-0.06 + (yLocal * envH * gyriMod) * sR);
        var z0 = (0.86 * Math.cos(angU)) * sR;
        return [
            _clamp01Margin(0.5 + x0 * scale3D, 0.05, 0.95),
            _clamp01Margin(0.5 + y0 * scale3D, 0.05, 0.95),
            _clamp01Margin(0.5 + z0 * scale3D, 0.05, 0.95)
        ];
    }

    function cerebellumPt(side, u, v, shellScale) {
        var sR = shellScale !== undefined ? shellScale : 1.0;
        var angU = u * Math.PI;
        var sinU = Math.sin(angU);
        var phi = v * Math.PI * 2.0;
        var lat = Math.pow(Math.max(0.0, 0.5 * (1.0 - Math.cos(phi))), 0.58);
        var vert = -Math.sin(phi);
        var folia = 1.0 + 0.025 * Math.sin(u * 28.0 + phi * 2.0);
        var x0 = side * (0.048 + 0.42 * Math.pow(Math.max(0.0, sinU), 0.6) * lat * folia * sR);
        var y0 = 0.34 + vert * 0.16 * Math.pow(Math.max(0.0, sinU), 0.65) * sR;
        var z0 = -0.52 + Math.cos(angU) * 0.22 * sR;
        return [
            _clamp01Margin(0.5 + x0 * scale3D, 0.05, 0.95),
            _clamp01Margin(0.5 + y0 * scale3D, 0.05, 0.95),
            _clamp01Margin(0.5 + z0 * scale3D, 0.05, 0.95)
        ];
    }

    var isSparse = (nLen <= 28);
    var golden = 2.399963229728653;
    var lobes = [];
    var hubDegThresh = Math.max(2, Math.ceil(maxDeg * 0.58));

    function placeHemisphereTerritories(territories, totalInHemi, side) {
        if (territories.length === 0)
            return;
        var cursor = 0;
        var safeTotal = Math.max(1, totalInHemi);
        for (var gi = 0; gi < territories.length; ++gi) {
            var gObj = territories[gi];
            var mem = gObj.members;
            var mLen = mem.length;
            var sStart = cursor / safeTotal;
            var sEnd = (cursor + mLen) / safeTotal;
            var sMid = (sStart + sEnd) * 0.5;
            cursor += mLen;

            if (gObj.showBadge) {
                var uMid = _clamp(0.14 + sMid * 0.72, 0.14, 0.86);
                var lp = brainSurfacePt(side, uMid, 0.38, 1.00, false);
                lobes.push({
                    label: _shortLabel(gObj.label, 14),
                    fullLabel: gObj.label,
                    count: gObj.badgeCount,
                    side: side,
                    x3: lp[0],
                    y3: lp[1],
                    z3: lp[2],
                    colorIdx: _folderColorIndex(gObj.label)
                });
            }

            var bandLen = Math.max(0.10, sEnd - sStart);
            for (var j = 0; j < mLen; ++j) {
                var idx = mem[j];
                var fracJ = (j + 0.5) / mLen;
                var uNode = _clamp(0.08 + (sStart + fracJ * bandLen) * 0.84, 0.06, 0.94);
                var deg = degBuf ? degBuf[idx] : 0;
                var isHub = (deg >= hubDegThresh);
                var vNode;
                var shellR;
                if (isSparse) {
                    // Sparse notes sit cleanly along outer dorsal-lateral cortical mantle
                    vNode = 0.16 + ((j + 0.5) / Math.max(1, mLen)) * 0.56;
                    shellR = isHub ? 0.76 : 0.96;
                } else {
                    // Seat gray-matter notes in [0.80..1.00] outer folded cortex; hubs in [0.64..0.78] sub-cortical layer
                    // Keep v in [0.12..0.90] so notes wrap smoothly over dorsal/lateral/temporal cortex instead of medial wall
                    var vFrac = ((j * golden) % (Math.PI * 2.0)) / (Math.PI * 2.0);
                    vNode = 0.12 + vFrac * 0.78;
                    shellR = isHub
                        ? (0.64 + 0.14 * (((j * 29) % 47) / 46.0))
                        : (0.80 + 0.20 * (((j * 37) % 97) / 96.0));
                }
                var pt = brainSurfacePt(side, uNode, vNode, shellR, true);
                x3[idx] = pt[0];
                y3[idx] = pt[1];
                z3[idx] = pt[2];
                x2[idx] = pt[0];
                y2[idx] = _clamp01Margin(0.5 - (pt[2] - 0.5) * 0.88 + (pt[1] - 0.5) * 0.22, 0.08, 0.88);
            }
        }
    }

    placeHemisphereTerritories(leftTerritories, leftTotal, -1);
    placeHemisphereTerritories(rightTerritories, rightTotal, 1);

    // Precompute neighbor centroids in 2 passes:
    // Pass 1: Leaf tag hubs use their non-tag note neighbors (inside their dominant hemisphere).
    // Pass 2: Parent tag hubs (e.g. `#project`, `#Vocabulary`, `#English`) use their child tag hubs + any direct notes.
    var tagNeighborSum = Object.create(null);
    var tagAllAdj = Object.create(null);
    if (tagBridge.length > 0 && Array.isArray(edges)) {
        for (var ti = 0; ti < tagBridge.length; ++ti) {
            tagNeighborSum[tagBridge[ti]] = { sx: 0, sy: 0, sz: 0, left: 0, right: 0, count: 0 };
            tagAllAdj[tagBridge[ti]] = [];
        }
        for (var ei = 0; ei < edges.length; ++ei) {
            var eObj = edges[ei];
            if (!eObj)
                continue;
            var aIdx = idToIdx[String(eObj.source !== undefined ? eObj.source : eObj.from)];
            var bIdx = idToIdx[String(eObj.target !== undefined ? eObj.target : eObj.to)];
            if (aIdx === undefined || bIdx === undefined)
                continue;
            if (tagAllAdj[aIdx])
                tagAllAdj[aIdx].push(bIdx);
            if (tagAllAdj[bIdx])
                tagAllAdj[bIdx].push(aIdx);
            if (tagNeighborSum[aIdx] && !(nodes[bIdx] && nodes[bIdx].isTagNode)) {
                var stA = tagNeighborSum[aIdx];
                stA.sx += x3[bIdx];
                stA.sy += y3[bIdx];
                stA.sz += z3[bIdx];
                if (x3[bIdx] < 0.5)
                    stA.left += 1;
                else
                    stA.right += 1;
                stA.count += 1;
            }
            if (tagNeighborSum[bIdx] && !(nodes[aIdx] && nodes[aIdx].isTagNode)) {
                var stB = tagNeighborSum[bIdx];
                stB.sx += x3[aIdx];
                stB.sy += y3[aIdx];
                stB.sz += z3[aIdx];
                if (x3[aIdx] < 0.5)
                    stB.left += 1;
                else
                    stB.right += 1;
                stB.count += 1;
            }
        }
    }

    // Order deepest tags first (`#a/b/c` -> `#a/b` -> `#a`) so parent tags inherit placed child tag positions cleanly
    var orderedTags = tagBridge.slice().sort(function(a, b) {
        var da = String((nodes[a] && nodes[a].tagName) || "").split("/").length;
        var db = String((nodes[b] && nodes[b].tagName) || "").split("/").length;
        return db - da || a - b;
    });

    var bridgeTags = [];
    var placedTagMap = Object.create(null);
    for (var ti = 0; ti < orderedTags.length; ++ti) {
        var tidx = orderedTags[ti];
        var stat = tagNeighborSum[tidx];
        var adjList = tagAllAdj[tidx] || [];
        var sx = stat ? stat.sx : 0;
        var sy = stat ? stat.sy : 0;
        var sz = stat ? stat.sz : 0;
        var leftC = stat ? stat.left : 0;
        var rightC = stat ? stat.right : 0;
        var totalC = stat ? stat.count : 0;
        for (var ai = 0; ai < adjList.length; ++ai) {
            var nb = adjList[ai];
            if (nodes[nb] && nodes[nb].isTagNode && placedTagMap[nb]) {
                sx += x3[nb];
                sy += y3[nb];
                sz += z3[nb];
                if (x3[nb] < 0.5)
                    leftC += 1;
                else
                    rightC += 1;
                totalC += 1;
            }
        }
        var domSide = 0;
        if (totalC > 0) {
            var lFrac = leftC / totalC;
            var rFrac = rightC / totalC;
            if (lFrac >= 0.72)
                domSide = -1;
            else if (rFrac >= 0.72)
                domSide = 1;
        }
        if (domSide !== 0) {
            var tagDepth = String((nodes[tidx] && nodes[tidx].tagName) || "").split("/").length;
            var cx = sx / totalC;
            var cy = sy / totalC;
            var cz = sz / totalC;
            var jitterAng = ti * golden;
            var anchorPull = tagDepth === 1 && !(stat && stat.count > 0) ? 0.34 : 0.22;
            var hAnchorX = 0.5 + domSide * (tagDepth === 1 ? 0.14 : 0.19) * scale3D;
            var hAnchorY = 0.46;
            x3[tidx] = _clamp01Margin(cx * (1.0 - anchorPull) + hAnchorX * anchorPull + Math.cos(jitterAng) * 0.022, 0.10, 0.90);
            y3[tidx] = _clamp01Margin(cy * (1.0 - anchorPull) + hAnchorY * anchorPull + Math.sin(jitterAng) * 0.020, 0.14, 0.82);
            z3[tidx] = _clamp01Margin(cz * 0.82 + 0.5 * 0.18 + Math.sin(jitterAng * 0.7) * 0.025, 0.10, 0.90);
            x2[tidx] = x3[tidx];
            y2[tidx] = _clamp01Margin(0.5 - (z3[tidx] - 0.5) * 0.85, 0.08, 0.88);
            placedTagMap[tidx] = true;
        } else {
            var avgX = totalC > 0 ? (sx / totalC) : 0.5;
            var avgZ = totalC > 0 ? (sz / totalC) : 0.5;
            bridgeTags.push({ idx: tidx, cx: avgX, cz: avgZ });
            x3[tidx] = avgX;
            y3[tidx] = totalC > 0 ? (sy / totalC) : 0.46;
            z3[tidx] = avgZ;
            placedTagMap[tidx] = true;
        }
    }
    bridgeTags.sort(function(a, b) { return b.cz - a.cz || a.idx - b.idx; });
    for (var bi = 0; bi < bridgeTags.length; ++bi) {
        var bObj = bridgeTags[bi];
        var bIdx = bObj.idx;
        var bf = (bi + 0.5) / Math.max(1, bridgeTags.length);
        // Span nicely along dorsal corpus callosum arch from +0.46 (genu) to -0.46 (splenium)
        var zc = 0.46 - bf * 0.92;
        var xc = (bi % 2 === 0 ? -1 : 1) * (0.045 + (bi % 3) * 0.018);
        var yc = -0.06 - 0.15 * Math.sin(bf * Math.PI);
        x3[bIdx] = _clamp01Margin(0.5 + xc * scale3D, 0.10, 0.90);
        y3[bIdx] = _clamp01Margin(0.5 + yc * scale3D, 0.14, 0.82);
        z3[bIdx] = _clamp01Margin(0.5 + zc * scale3D, 0.10, 0.90);
        x2[bIdx] = x3[bIdx];
        y2[bIdx] = _clamp01Margin(0.5 - zc * 0.38, 0.08, 0.88);
    }

    // Seat orphan / unlinked notes across the Left & Right Cerebellum (~75%) and tapered Brainstem (~25%)
    var oLen = orphanList.length;
    var cerebCount = Math.ceil(oLen * 0.75);
    for (var ok = 0; ok < oLen; ++ok) {
        var oidx = orphanList[ok];
        if (ok < cerebCount) {
            var sideC = (ok % 2 === 0) ? -1 : 1;
            var localK = Math.floor(ok / 2);
            var localTotal = Math.max(1, Math.ceil(cerebCount * 0.5));
            var uc = _clamp(0.16 + ((localK + 0.5) / localTotal) * 0.68, 0.14, 0.86);
            var vc = 0.18 + (((ok * golden) % (Math.PI * 2.0)) / (Math.PI * 2.0)) * 0.66;
            var scC = 0.78 + 0.20 * (((ok * 17) % 31) / 30.0);
            var cpt = cerebellumPt(sideC, uc, vc, scC);
            x3[oidx] = cpt[0];
            y3[oidx] = cpt[1];
            z3[oidx] = cpt[2];
            x2[oidx] = cpt[0];
            y2[oidx] = _clamp01Margin(0.75 + (localK / localTotal) * 0.14, 0.72, 0.92);
        } else {
            var bLocal = ok - cerebCount;
            var bSpan = Math.max(1, oLen - cerebCount);
            var ofrac = (bLocal + 0.5) / bSpan;
            var bSide = (bLocal % 2 === 0 ? -1 : 1) * (0.032 + (bLocal % 2) * 0.016) * (1.0 - ofrac * 0.35);
            var bY = 0.30 + ofrac * 0.38;
            var bZ = -0.24 - 0.16 * Math.sin(ofrac * Math.PI * 0.75);
            x3[oidx] = _clamp01Margin(0.5 + bSide * scale3D, 0.06, 0.94);
            y3[oidx] = _clamp01Margin(0.5 + bY * scale3D, 0.06, 0.94);
            z3[oidx] = _clamp01Margin(0.5 + bZ * scale3D, 0.06, 0.94);
            x2[oidx] = 0.5 + bSide * 0.50;
            y2[oidx] = _clamp01Margin(0.84 + ofrac * 0.10, 0.82, 0.95);
        }
    }

    // Architectural + organic 3D cranial wireframe guides per hemisphere
    var hemi3D = [];
    for (var si = -1; si <= 1; si += 2) {
        // 1. Closed smooth equatorial-lateral contour loop (smooth from top, front & 3/4 angles — zero vertical fin planes)
        var eqPts = [];
        for (var ek = 0; ek <= 26; ++ek)
            eqPts.push(brainSurfacePt(si, ek / 26.0, 0.52, 1.0, false));
        for (var ek2 = 25; ek2 >= 0; --ek2)
            eqPts.push(brainSurfacePt(si, ek2 / 26.0, 0.04, 1.0, false));

        // 2. Smooth dorsal crown, lateral parietal & temporal contour ribs
        var meridians = [];
        var vVals = [0.24, 0.42, 0.72];
        for (var mi = 0; mi < vVals.length; ++mi) {
            var mPts = [];
            for (var mk = 0; mk <= 24; ++mk) {
                var uRib = 0.04 + (mk / 24.0) * 0.92;
                mPts.push(brainSurfacePt(si, uRib, vVals[mi], 1.0, false));
            }
            meridians.push(mPts);
        }

        // 3. Delicate organic gyri/sulci filaments (including prominent lateral Sylvian fissure + curved temporal/parietal sulci)
        var sulci = [];
        // Prominent Sylvian fissure separation curve
        var sylPts = [];
        for (var sk = 0; sk <= 20; ++sk) {
            var sf = sk / 20.0;
            var uSyl = 0.16 + sf * 0.56;
            var vSyl = 0.63 - 0.05 * Math.sin(sf * Math.PI);
            sylPts.push(brainSurfacePt(si, uSyl, vSyl, 1.01, true));
        }
        sulci.push(sylPts);
        // Three undulating cortical fold ribbons on dorsal & frontal/parietal surface
        var foldConfigs = [
            { u0: 0.12, u1: 0.52, vBase: 0.24, amp: 0.045, freq: 2.2 },
            { u0: 0.34, u1: 0.86, vBase: 0.38, amp: 0.050, freq: 2.6 },
            { u0: 0.26, u1: 0.78, vBase: 0.78, amp: 0.040, freq: 2.0 }
        ];
        for (var fi = 0; fi < foldConfigs.length; ++fi) {
            var fc = foldConfigs[fi];
            var fPts = [];
            for (var fk = 0; fk <= 18; ++fk) {
                var ff = fk / 18.0;
                var uF = fc.u0 + ff * (fc.u1 - fc.u0);
                var vF = fc.vBase + fc.amp * Math.sin(ff * Math.PI * fc.freq + fi * 1.1);
                fPts.push(brainSurfacePt(si, uF, vF, 1.005, true));
            }
            sulci.push(fPts);
        }

        // 4. Two balanced coronal cross-section rings
        var coronals = [];
        var uSlices = [0.30, 0.64];
        for (var ci = 0; ci < uSlices.length; ++ci) {
            var cPts = [];
            for (var ck = 0; ck <= 24; ++ck)
                cPts.push(brainSurfacePt(si, uSlices[ci], ck / 24.0, 1.0, false));
            coronals.push(cPts);
        }

        hemi3D.push({
            side: si,
            equator: eqPts,
            sagittal: meridians[0],
            meridians: meridians,
            sulci: sulci,
            coronals: coronals
        });
    }

    // Cerebellum L & R contours + subtle folia arcs
    var cerebellum = [];
    for (var si = -1; si <= 1; si += 2) {
        var cRim = [];
        for (var rk = 0; rk <= 18; ++rk)
            cRim.push(cerebellumPt(si, rk / 18.0, 0.50, 1.0));
        for (var rk2 = 17; rk2 >= 0; --rk2)
            cRim.push(cerebellumPt(si, rk2 / 18.0, 0.04, 1.0));
        var foliaArcs = [];
        var fv = [0.28, 0.46, 0.68];
        for (var fvi = 0; fvi < fv.length; ++fvi) {
            var arcPts = [];
            for (var ak = 0; ak <= 14; ++ak)
                arcPts.push(cerebellumPt(si, 0.12 + (ak / 14.0) * 0.76, fv[fvi], 1.0));
            foliaArcs.push(arcPts);
        }
        cerebellum.push({ side: si, contour: cRim, folia: foliaArcs });
    }

    // Corpus callosum arch bridging L <-> R hemispheres (genu forward -> body -> splenium rear)
    var callosum = [];
    for (var cc = 0; cc <= 18; ++cc) {
        var uC = cc / 18;
        var cZ = 0.5 + (0.48 - uC * 0.96) * scale3D;
        var cY = 0.5 + (-0.04 - 0.17 * Math.sin(uC * Math.PI)) * scale3D;
        callosum.push([0.5, cY, cZ]);
    }

    // Curved organic brainstem spine (pons & medulla) below cerebellum
    var brainstem = [];
    for (var bs = 0; bs <= 10; ++bs) {
        var uB = bs / 10;
        brainstem.push([
            0.5,
            0.5 + (0.24 + uB * 0.44) * scale3D,
            0.5 + (-0.22 - 0.18 * Math.sin(uB * Math.PI * 0.75)) * scale3D
        ]);
    }

    return {
        x2: x2,
        y2: y2,
        x3: x3,
        y3: y3,
        z3: z3,
        guides: {
            kind: "cortex",
            lobes: lobes,
            hemi3D: hemi3D,
            cerebellum: cerebellum,
            callosum: callosum,
            brainstem: brainstem,
            hasBrainstem: oLen > 0,
            density: adaptive
        }
    };
}

// ─── 2. RADIAL (Strictly 2D Adaptive Knowledge Wheel) ───
function _computeRadial(nodes, degBuf, clusterIdBuf, isOrphanBuf, colorByMode, edgeCount) {
    var nLen = nodes.length;
    var x2 = new Float32Array(nLen);
    var y2 = new Float32Array(nLen);
    var x3 = new Float32Array(nLen);
    var y3 = new Float32Array(nLen);
    var z3 = new Float32Array(nLen);
    var adaptive = computeAdaptiveProfile(nLen, edgeCount);

    var useCluster = (String(colorByMode || "cluster") === "cluster");
    var sectorMap = Object.create(null);
    var hasOrphans = false;
    var orphanCount = 0;
    for (var oi0 = 0; oi0 < nLen; ++oi0) {
        var isO0 = isOrphanBuf ? (isOrphanBuf[oi0] === 1) : Boolean(nodes[oi0] && nodes[oi0].isOrphan);
        if (isO0) {
            hasOrphans = true;
            orphanCount += 1;
        }
    }
    var useFourRings = (nLen > 120 && hasOrphans);
    // In 4-ring dense mode, orphans already own the full 360-deg outer "Orphans" ring —
    // assign them to their matching folder/topic sector instead of double-isolating them into an empty 330-deg ring!
    var deferredOrphans = [];
    var folderPreferredKey = Object.create(null);
    var folderKeyCounts = Object.create(null);
    for (var i = 0; i < nLen; ++i) {
        var n = nodes[i];
        var isOrph = isOrphanBuf ? (isOrphanBuf[i] === 1) : Boolean(n && n.isOrphan);
        if (isOrph && useFourRings && orphanCount < nLen) {
            deferredOrphans.push(i);
            continue;
        }
        var key;
        if (isOrph && useCluster && !useFourRings) {
            key = "Orphans";
        } else if (useCluster && clusterIdBuf && clusterIdBuf[i] >= 0) {
            key = "C:" + clusterIdBuf[i];
        } else {
            key = _topFolderForNode(n);
        }
        if (!sectorMap[key])
            sectorMap[key] = [];
        sectorMap[key].push(i);
        if (!isOrph) {
            var fn0 = _topFolderForNode(n);
            if (!folderKeyCounts[fn0])
                folderKeyCounts[fn0] = Object.create(null);
            folderKeyCounts[fn0][key] = (folderKeyCounts[fn0][key] || 0) + 1;
        }
    }
    if (deferredOrphans.length > 0) {
        var activeKeys = Object.keys(sectorMap);
        var fNames = Object.keys(folderKeyCounts);
        for (var fk = 0; fk < fNames.length; ++fk) {
            var fnm = fNames[fk];
            var fmap = folderKeyCounts[fnm];
            var bestK = "";
            var bestC = -1;
            var fks = Object.keys(fmap);
            for (var fi2 = 0; fi2 < fks.length; ++fi2) {
                if (fmap[fks[fi2]] > bestC) {
                    bestC = fmap[fks[fi2]];
                    bestK = fks[fi2];
                }
            }
            if (bestK)
                folderPreferredKey[fnm] = bestK;
        }
        for (var di = 0; di < deferredOrphans.length; ++di) {
            var oIdx = deferredOrphans[di];
            var oFold = _topFolderForNode(nodes[oIdx]);
            var tgtKey = folderPreferredKey[oFold]
                || (activeKeys.length > 0 ? activeKeys[di % activeKeys.length] : oFold);
            if (!sectorMap[tgtKey])
                sectorMap[tgtKey] = [];
            sectorMap[tgtKey].push(oIdx);
        }
    }

    var sectors = Object.keys(sectorMap).map(function(k) {
        var mem = sectorMap[k];
        var label = k;
        var colorIdx = _folderColorIndex(k);
        if (k === "Orphans") {
            colorIdx = -1;
        } else if (k.indexOf("C:") === 0) {
            var cid = Number(k.substring(2));
            colorIdx = cid % 12;
            var bestHub = mem[0];
            var bestSc = -1;
            for (var j = 0; j < mem.length; ++j) {
                var u = mem[j];
                var sc = (nodes[u] && nodes[u].isTagNode ? 10000 : 0) + (degBuf ? degBuf[u] : 0);
                if (sc > bestSc) {
                    bestSc = sc;
                    bestHub = u;
                }
            }
            label = (nodes[bestHub] && nodes[bestHub].title) ? String(nodes[bestHub].title) : ("Topic " + (cid + 1));
        }
        return {
            key: k,
            label: _shortLabel(label, 14),
            members: mem,
            colorIdx: colorIdx,
            isOrphanSector: (k === "Orphans")
        };
    });

    sectors.sort(function(a, b) {
        if (a.isOrphanSector !== b.isOrphanSector)
            return a.isOrphanSector ? 1 : -1;
        return b.members.length - a.members.length || (a.label < b.label ? -1 : 1);
    });

    // Cap tiny sliver sectors cleanly so every sector wedge remains readable
    var maxSectors = nLen <= 16 ? 8 : (nLen <= 90 ? 10 : 12);
    if (sectors.length > maxSectors) {
        var keptS = sectors.slice(0, maxSectors - 1);
        var tailMem = [];
        for (var ts = maxSectors - 1; ts < sectors.length; ++ts)
            tailMem = tailMem.concat(sectors[ts].members);
        keptS.push({
            key: "Other",
            label: "Other",
            members: tailMem,
            colorIdx: _folderColorIndex("Other"),
            isOrphanSector: false
        });
        sectors = keptS;
    }

    // Compute relative degree percentiles so small/medium vaults STILL populate the Core ring cleanly
    var nonOrphDegs = [];
    var maxDeg = 0;
    for (var d = 0; d < nLen; ++d) {
        var dg = degBuf ? degBuf[d] : Number((nodes[d] && nodes[d].degree) || 0);
        if (dg > maxDeg)
            maxDeg = dg;
        var isO = isOrphanBuf ? (isOrphanBuf[d] === 1) : Boolean(nodes[d] && nodes[d].isOrphan);
        if (!isO)
            nonOrphDegs.push(dg);
    }
    nonOrphDegs.sort(function(a, b) { return b - a; });
    var coreDegThresh = 2;
    var midDegThresh = 1;
    if (nonOrphDegs.length > 0) {
        var topIdx = Math.min(nonOrphDegs.length - 1, Math.max(0, Math.floor(nonOrphDegs.length * 0.16)));
        var midIdx = Math.min(nonOrphDegs.length - 1, Math.max(0, Math.floor(nonOrphDegs.length * 0.52)));
        coreDegThresh = Math.max(1, nonOrphDegs[topIdx]);
        midDegThresh = Math.max(1, nonOrphDegs[midIdx]);
    }

    // Adaptive ring architecture based on note count
    var ringMeta;
    var ringRadii;
    if (nLen <= 14) {
        ringRadii = [0.40, 0.78];
        ringMeta = [
            { r: 0.40, label: "Core" },
            { r: 0.78, label: "Notes" }
        ];
    } else if (nLen > 120 && hasOrphans) {
        ringRadii = [0.24, 0.50, 0.76, 0.94];
        ringMeta = [
            { r: 0.24, label: "Core" },
            { r: 0.50, label: "Links" },
            { r: 0.76, label: "Notes" },
            { r: 0.94, label: "Orphans" }
        ];
    } else {
        ringRadii = [0.28, 0.56, 0.84];
        ringMeta = [
            { r: 0.28, label: "Core" },
            { r: 0.56, label: "Links" },
            { r: 0.84, label: "Notes" }
        ];
    }

    var guideSectors = [];
    var totalCount = Math.max(1, nLen);
    var twoPi = Math.PI * 2.0;
    var cursorAng = -Math.PI * 0.5;
    // Keep outer rim labels & top/bottom pills cleanly clear of top mode bar & bottom insight/zoom controls
    var maxWheelR = nLen <= 16 ? 0.33 : 0.35;
    var wheelCy = 0.515;

    for (var s = 0; s < sectors.length; ++s) {
        var sec = sectors[s];
        var mem = sec.members;
        var minSectorAng = Math.min(0.32, (twoPi / Math.max(1, sectors.length)) * 0.55);
        var spanAng = Math.max(minSectorAng, (mem.length / totalCount) * twoPi);
        var remainingSectors = sectors.length - s - 1;
        var maxAllow = (-Math.PI * 0.5 + twoPi) - cursorAng - remainingSectors * minSectorAng;
        if (s === sectors.length - 1)
            spanAng = Math.max(0.10, (-Math.PI * 0.5 + twoPi) - cursorAng);
        else if (spanAng > maxAllow)
            spanAng = Math.max(minSectorAng, maxAllow);

        var startAng = cursorAng;
        var endAng = startAng + spanAng;
        var gutter = Math.min(0.08, spanAng * 0.14);
        var midAng = (startAng + endAng) * 0.5;
        cursorAng = endAng;

        guideSectors.push({
            label: sec.label,
            count: mem.length,
            startAngle: startAng,
            endAngle: endAng,
            midAngle: midAng,
            colorIdx: sec.colorIdx
        });

        // Bucket sector members by exact rank-proportional ring tiers so Core/Links/Notes are ALWAYS balanced
        var bands = [[], [], [], []];
        var linkedMem = [];
        for (var j = 0; j < mem.length; ++j) {
            var idx = mem[j];
            var n = nodes[idx];
            var isOrph = isOrphanBuf ? (isOrphanBuf[idx] === 1) : Boolean(n && n.isOrphan);
            if (isOrph) {
                bands[nLen > 120 && hasOrphans ? 3 : (nLen <= 14 ? 1 : 2)].push(idx);
            } else {
                linkedMem.push(idx);
            }
        }
        linkedMem.sort(function(a, b) {
            var ta = (nodes[a] && nodes[a].isTagNode) ? 1 : 0;
            var tb = (nodes[b] && nodes[b].isTagNode) ? 1 : 0;
            if (ta !== tb) return tb - ta;
            if (ta && tb) {
                var depthA = String((nodes[a] && nodes[a].tagName) || "").split("/").length;
                var depthB = String((nodes[b] && nodes[b].tagName) || "").split("/").length;
                if (depthA !== depthB) return depthA - depthB;
            }
            var da = degBuf ? degBuf[a] : Number((nodes[a] && nodes[a].degree) || 0);
            var db = degBuf ? degBuf[b] : Number((nodes[b] && nodes[b].degree) || 0);
            return db - da || a - b;
        });
        var lLen = linkedMem.length;
        if (nLen <= 14) {
            var coreCntS = lLen <= 1 ? lLen : Math.max(1, Math.round(lLen * 0.34));
            for (var k0 = 0; k0 < lLen; ++k0) {
                var u0 = linkedMem[k0];
                var d0 = degBuf ? degBuf[u0] : Number((nodes[u0] && nodes[u0].degree) || 0);
                if (k0 < coreCntS && (d0 >= Math.max(1, maxDeg * 0.65) || maxDeg === 0))
                    bands[0].push(u0);
                else
                    bands[1].push(u0);
            }
        } else {
            var coreCnt = lLen === 0 ? 0 : _clamp(Math.round(lLen * 0.16), 1, Math.max(1, Math.min(6, Math.floor(lLen * 0.25))));
            var linksCnt = lLen <= coreCnt ? 0 : Math.max(1, Math.round((lLen - coreCnt) * 0.42));
            for (var k1 = 0; k1 < lLen; ++k1) {
                var u1 = linkedMem[k1];
                var uNode = nodes[u1];
                var uIsTag = Boolean(uNode && uNode.isTagNode);
                var uTagDepth = uIsTag ? String(uNode.tagName || uNode.title || "").split("/").length : 0;
                if (uIsTag && uTagDepth <= 1)
                    bands[0].push(u1);
                else if (uIsTag && uTagDepth >= 2)
                    bands[1].push(u1);
                else if (k1 < coreCnt)
                    bands[0].push(u1);
                else if (k1 < coreCnt + linksCnt)
                    bands[1].push(u1);
                else
                    bands[2].push(u1);
            }
        }

        // Band radial intervals [rMin, rMax] inside each ring
        var bandRanges = nLen <= 14
            ? [[0.20, 0.38], [0.54, 0.78]]
            : ((nLen > 120 && hasOrphans)
                ? [[0.10, 0.24], [0.30, 0.50], [0.55, 0.76], [0.82, 0.94]]
                : [[0.12, 0.28], [0.34, 0.56], [0.62, 0.84]]);

        var usableSpan = Math.max(0.06, spanAng - gutter * 2.0);
        for (var bi = 0; bi < bandRanges.length; ++bi) {
            var bMem = bands[bi];
            var bLen = bMem.length;
            if (bLen === 0)
                continue;
            bMem.sort(function(a, b) {
                var da = degBuf ? degBuf[a] : 0;
                var db = degBuf ? degBuf[b] : 0;
                return db - da || a - b;
            });
            var rLo = bandRanges[bi][0];
            var rHi = bandRanges[bi][1];
            // Adaptive radial sub-rows inside band based on density so notes fan out cleanly
            var subRows = bLen <= 3 ? 1 : Math.min(5, Math.max(2, Math.ceil(Math.sqrt(bLen * 0.75))));
            var perRow = Math.ceil(bLen / subRows);
            for (var k = 0; k < bLen; ++k) {
                var nIdx = bMem[k];
                var row = Math.floor(k / perRow);
                var col = k % perRow;
                var rowCount = Math.min(perRow, bLen - row * perRow);
                var rowFrac = subRows === 1 ? 0.52 : (row / (subRows - 1));
                var ringR = rLo + rowFrac * (rHi - rLo);
                // Alternate slight angular stagger between concentric sub-rows (phyllotaxis feel)
                var colFrac = rowCount === 1
                    ? 0.5
                    : ((col + 0.5 + (row % 2 === 1 ? 0.16 : -0.08)) / (rowCount + 0.16));
                colFrac = _clamp(colFrac, 0.06, 0.94);
                var ang = (startAng + gutter) + usableSpan * colFrac;
                var rNorm = ringR * maxWheelR;
                var cx = Math.cos(ang);
                var sy = Math.sin(ang);

                var nx = _clamp01Margin(0.5 + cx * rNorm, 0.06, 0.94);
                var ny = _clamp01Margin(wheelCy + sy * rNorm, 0.11, 0.90);
                x2[nIdx] = nx;
                y2[nIdx] = ny;
                // Finite 3D coords retained strictly for smooth morphing back to 3D modes
                x3[nIdx] = nx;
                y3[nIdx] = ny;
                z3[nIdx] = 0.5;
            }
        }
    }

    return {
        x2: x2,
        y2: y2,
        x3: x3,
        y3: y3,
        z3: z3,
        guides: {
            kind: "radial",
            centerY: wheelCy,
            maxWheelR: maxWheelR,
            rings: ringRadii,
            ringMeta: ringMeta,
            sectors: guideSectors,
            density: adaptive
        }
    };
}

// ─── 3. TIMELINE (Strictly 2D Adaptive Chronological Swimlanes) ───
function _computeTimeline(nodes, degBuf, clusterIdBuf, isOrphanBuf, mtimeByRelPath, edgeCount) {
    var nLen = nodes.length;
    var x2 = new Float32Array(nLen);
    var y2 = new Float32Array(nLen);
    var x3 = new Float32Array(nLen);
    var y3 = new Float32Array(nLen);
    var z3 = new Float32Array(nLen);
    var adaptive = computeAdaptiveProfile(nLen, edgeCount);
    if (nLen === 0) {
        return {
            x2: x2, y2: y2, x3: x3, y3: y3, z3: z3,
            guides: { kind: "timeline", ticks: [], lanes: [], densityBins: [], hasRealTimestamps: false, density: adaptive }
        };
    }

    var tsArr = new Float64Array(nLen);
    var realTimes = [];
    for (var i = 0; i < nLen; ++i) {
        var ts = _parseNodeTimestamp(nodes[i], mtimeByRelPath);
        tsArr[i] = ts;
        if (ts > 0)
            realTimes.push(ts);
    }

    var hasRealTimestamps = realTimes.length >= 2 || (realTimes.length === 1 && nLen === 1);
    var minTs = 0, maxTs = 0, realWeight = 0.80;
    if (realTimes.length > 0) {
        realTimes.sort(function(a, b) { return a - b; });
        minTs = realTimes[0];
        maxTs = realTimes[realTimes.length - 1];
        if (realTimes.length >= 4 && maxTs > minTs) {
            var q25 = realTimes[Math.floor(realTimes.length * 0.25)];
            var q75 = realTimes[Math.floor(realTimes.length * 0.75)];
            var iqrRatio = (q75 - q25) / Math.max(1, maxTs - minTs);
            var maxGapRatio = 0.0;
            for (var gi = 1; gi < realTimes.length; ++gi) {
                var gr = (realTimes[gi] - realTimes[gi - 1]) / Math.max(1, maxTs - minTs);
                if (gr > maxGapRatio)
                    maxGapRatio = gr;
            }
            var gapPenalty = Math.max(0.0, maxGapRatio - 0.24) * 0.72;
            // Smoothly blend more rank-spacing when timestamps are heavily burst-clustered or have huge quiet gaps,
            // while strictly keeping chronological monotonicity (tA < tB => xA < xB) AND exact warped axis tick labels!
            realWeight = _clamp(0.30 + iqrRatio * 0.65 - gapPenalty, 0.26, 0.82);
        }
    }
    var spanTs = Math.max(1, maxTs - minTs);

    var order = new Array(nLen);
    for (var oi = 0; oi < nLen; ++oi) order[oi] = oi;
    order.sort(function(a, b) {
        var ta = tsArr[a] > 0 ? tsArr[a] : (minTs + spanTs * 0.5 + a * 0.001);
        var tb = tsArr[b] > 0 ? tsArr[b] : (minTs + spanTs * 0.5 + b * 0.001);
        return ta - tb || a - b;
    });
    var rankFrac = new Float32Array(nLen);
    for (var ri = 0; ri < nLen; ++ri)
        rankFrac[order[ri]] = nLen > 1 ? (ri / (nLen - 1)) : 0.5;

    // Adaptive lane count based on note count
    var folderCounts = Object.create(null);
    var nodeFolder = new Array(nLen);
    for (var fi = 0; fi < nLen; ++fi) {
        var fn = _topFolderForNode(nodes[fi]);
        nodeFolder[fi] = fn;
        folderCounts[fn] = (folderCounts[fn] || 0) + 1;
    }
    var sortedFolders = Object.keys(folderCounts).sort(function(a, b) {
        return folderCounts[b] - folderCounts[a] || (a < b ? -1 : 1);
    });
    var maxLanes = nLen <= 14 ? 5 : (nLen <= 90 ? 6 : 8);
    var laneNames = [];
    var folderToLane = Object.create(null);
    if (sortedFolders.length <= maxLanes) {
        laneNames = sortedFolders;
        for (var l0 = 0; l0 < laneNames.length; ++l0)
            folderToLane[laneNames[l0]] = l0;
    } else {
        for (var l1 = 0; l1 < maxLanes - 1; ++l1) {
            laneNames.push(sortedFolders[l1]);
            folderToLane[sortedFolders[l1]] = l1;
        }
        laneNames.push("Other");
        for (var l2 = maxLanes - 1; l2 < sortedFolders.length; ++l2)
            folderToLane[sortedFolders[l2]] = maxLanes - 1;
    }

    var laneCount = Math.max(1, laneNames.length);
    // Safe vertical margins clear of floating top mode bar & bottom axis/controls
    var yTop = laneCount <= 3 ? 0.24 : (laneCount <= 5 ? 0.19 : 0.16);
    var yBot = laneCount <= 3 ? 0.72 : (laneCount <= 5 ? 0.75 : 0.77);
    var laneGuides = [];
    var laneMembers = new Array(laneCount);
    for (var lc = 0; lc < laneCount; ++lc)
        laneMembers[lc] = [];

    var xLeft = 0.20;
    var xRight = 0.94;
    var xNormArr = new Float32Array(nLen);
    var tNormArr = new Float32Array(nLen);
    var binCount = 24;
    var rawBins = new Array(binCount);
    for (var bi0 = 0; bi0 < binCount; ++bi0) rawBins[bi0] = 0;

    for (var i = 0; i < nLen; ++i) {
        var tsVal = tsArr[i];
        var tNorm;
        if (hasRealTimestamps && maxTs > minTs && tsVal > 0) {
            var realNorm = (tsVal - minTs) / spanTs;
            tNorm = realNorm * realWeight + rankFrac[i] * (1.0 - realWeight);
        } else {
            tNorm = rankFrac[i];
        }
        tNormArr[i] = tNorm;
        var nx = _clamp01Margin(xLeft + tNorm * (xRight - xLeft), xLeft, xRight);
        xNormArr[i] = nx;
        var bIdx = Math.min(binCount - 1, Math.max(0, Math.floor(tNorm * binCount)));
        rawBins[bIdx] += 1;
        var lnIdx = folderToLane[nodeFolder[i]] || 0;
        laneMembers[lnIdx].push(i);
    }

    var maxBin = 1;
    for (var bi1 = 0; bi1 < binCount; ++bi1) {
        if (rawBins[bi1] > maxBin)
            maxBin = rawBins[bi1];
    }
    var densityBins = new Array(binCount);
    for (var bi2 = 0; bi2 < binCount; ++bi2)
        densityBins[bi2] = rawBins[bi2] / maxBin;

    var laneHeight = laneCount > 1 ? ((yBot - yTop) / (laneCount - 1)) : 0.34;
    var maxSubRows = nLen <= 16 ? 3 : (laneCount <= 4 ? 5 : 4);
    var minGapX = _clamp(0.036 - Math.min(0.022, Math.log(Math.max(2, nLen)) * 0.0045), 0.014, 0.036);

    for (var li = 0; li < laneCount; ++li) {
        var nyLane = laneCount === 1 ? 0.48 : (yTop + (li / (laneCount - 1)) * (yBot - yTop));
        var mem = laneMembers[li];
        laneGuides.push({
            normY: nyLane,
            label: _shortLabel(laneNames[li], 14),
            count: mem.length,
            colorIdx: _folderColorIndex(laneNames[li])
        });

        // Sort lane chronologically and pack with symmetric beeswarm rows (0, -1, +1, -2, +2...)
        mem.sort(function(a, b) { return xNormArr[a] - xNormArr[b] || a - b; });
        var rowOffsets = [0];
        for (var ro = 1; ro <= Math.floor(maxSubRows / 2); ++ro) {
            rowOffsets.push(-ro, ro);
        }
        var rowLastX = new Array(rowOffsets.length);
        for (var r0 = 0; r0 < rowOffsets.length; ++r0)
            rowLastX[r0] = -10.0;
        var rowStep = Math.min(0.026, (laneHeight * 0.62) / Math.max(1, rowOffsets.length - 1));

        for (var mi = 0; mi < mem.length; ++mi) {
            var nIdx = mem[mi];
            var nxVal = xNormArr[nIdx];
            var chosenRow = 0;
            var bestClear = -1e9;
            for (var rIdx = 0; rIdx < rowOffsets.length; ++rIdx) {
                var gap = nxVal - rowLastX[rIdx];
                if (gap >= minGapX) {
                    chosenRow = rIdx;
                    break;
                }
                if (gap > bestClear) {
                    bestClear = gap;
                    chosenRow = rIdx;
                }
            }
            rowLastX[chosenRow] = nxVal;
            var nyVal = _clamp01Margin(nyLane + rowOffsets[chosenRow] * rowStep, 0.11, 0.80);
            x2[nIdx] = nxVal;
            y2[nIdx] = nyVal;
            x3[nIdx] = nxVal;
            y3[nIdx] = nyVal;
            z3[nIdx] = 0.5;
        }
    }

    var ticks = [];
    if (hasRealTimestamps && maxTs > minTs) {
        // Build exact monotonic inverse mapping (tNorm -> ts) from the warped node positions so
        // every X-axis date tick matches the TRUE timestamp of notes directly above it (zero drift!)
        var timedPairs = [];
        for (var pi0 = 0; pi0 < nLen; ++pi0) {
            var idxP = order[pi0];
            if (tsArr[idxP] > 0)
                timedPairs.push({ tNorm: tNormArr[idxP], ts: tsArr[idxP] });
        }
        function tsAtWarpedNorm(f) {
            if (timedPairs.length === 0)
                return Math.round(minTs + f * spanTs);
            if (f <= timedPairs[0].tNorm)
                return Math.round(timedPairs[0].ts);
            var last = timedPairs[timedPairs.length - 1];
            if (f >= last.tNorm)
                return Math.round(last.ts);
            var lo = 0, hi = timedPairs.length - 1;
            while (hi - lo > 1) {
                var mid = (lo + hi) >> 1;
                if (timedPairs[mid].tNorm <= f)
                    lo = mid;
                else
                    hi = mid;
            }
            var a = timedPairs[lo];
            var b = timedPairs[hi];
            var dtN = Math.max(1e-6, b.tNorm - a.tNorm);
            var w = _clamp((f - a.tNorm) / dtN, 0.0, 1.0);
            return Math.round(a.ts + w * (b.ts - a.ts));
        }

        var tickCount = nLen <= 8 ? 4 : (nLen <= 80 ? 5 : 6);
        var rawTicks = [];
        for (var tk = 0; tk < tickCount; ++tk) {
            var f = tickCount > 1 ? (tk / (tickCount - 1)) : 0.5;
            var tkTs = tsAtWarpedNorm(f);
            rawTicks.push({
                normX: xLeft + f * (xRight - xLeft),
                ts: tkTs,
                label: _formatTickDate(tkTs, spanTs, "")
            });
        }
        // If coarse formatting causes duplicate adjacent labels (e.g. burst in same month/hour), auto-refine granularity
        var hasDup = false;
        for (var dk = 1; dk < rawTicks.length; ++dk) {
            if (rawTicks[dk].label === rawTicks[dk - 1].label) {
                hasDup = true;
                break;
            }
        }
        if (hasDup) {
            var nextDetail = spanTs > 180 * 86400 ? "ymd" : (spanTs >= 48 * 3600 ? "dayhm" : (spanTs >= 300 ? "hm" : "sec"));
            for (var rk = 0; rk < rawTicks.length; ++rk)
                rawTicks[rk].label = _formatTickDate(rawTicks[rk].ts, spanTs, nextDetail);
        }
        // Final adjacent-duplicate guard (always keep first & last unique ticks cleanly)
        for (var fk2 = 0; fk2 < rawTicks.length; ++fk2) {
            if (ticks.length === 0 || rawTicks[fk2].label !== ticks[ticks.length - 1].label)
                ticks.push({ normX: rawTicks[fk2].normX, label: rawTicks[fk2].label, ts: rawTicks[fk2].ts });
        }
    } else if (hasRealTimestamps && minTs > 0) {
        ticks = [
            { normX: (xLeft + xRight) * 0.5, label: _formatTickDate(minTs, 86400 * 10, "ymd"), ts: minTs }
        ];
    } else {
        ticks = [
            { normX: xLeft, label: "Early" },
            { normX: (xLeft + xRight) * 0.5, label: "Mid" },
            { normX: xRight, label: "Latest" }
        ];
    }

    return {
        x2: x2,
        y2: y2,
        x3: x3,
        y3: y3,
        z3: z3,
        guides: {
            kind: "timeline",
            xLeft: xLeft,
            xRight: xRight,
            axisY: 0.83,
            ticks: ticks,
            lanes: laneGuides,
            densityBins: densityBins,
            hasRealTimestamps: hasRealTimestamps,
            density: adaptive
        }
    };
}

function computeLayout(mode, graphData, base2DX, base2DY, base3DX, base3DY, base3DZ, degBuf, clusterIdBuf, isOrphanBuf, colorByMode, mtimeByRelPath) {
    var cleanMode = normalizeMode(mode);
    var nodes = (graphData && Array.isArray(graphData.nodes)) ? graphData.nodes : [];
    var edges = (graphData && Array.isArray(graphData.edges)) ? graphData.edges : [];
    var nLen = nodes.length;
    var eLen = edges.length;
    if (cleanMode === "constellation" || nLen === 0) {
        return {
            x2: base2DX,
            y2: base2DY,
            x3: base3DX,
            y3: base3DY,
            z3: base3DZ,
            guides: { kind: "constellation", density: computeAdaptiveProfile(nLen, eLen) }
        };
    }
    if (cleanMode === "cortex")
        return _computeCortex(nodes, degBuf, clusterIdBuf, isOrphanBuf, eLen, edges);
    if (cleanMode === "radial")
        return _computeRadial(nodes, degBuf, clusterIdBuf, isOrphanBuf, colorByMode, eLen);
    if (cleanMode === "timeline")
        return _computeTimeline(nodes, degBuf, clusterIdBuf, isOrphanBuf, mtimeByRelPath, eLen);
    return {
        x2: base2DX,
        y2: base2DY,
        x3: base3DX,
        y3: base3DY,
        z3: base3DZ,
        guides: { kind: "constellation", density: computeAdaptiveProfile(nLen, eLen) }
    };
}
