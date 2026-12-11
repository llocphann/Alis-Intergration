import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.modules.common
import qs.modules.common.widgets
import "NexusGraphLayouts.js" as GraphLayouts

Item {
    id: root
    clip: true

    property var workspace: null
    property var graphData: ({
        "nodes": [],
        "edges": [],
        "groups": []
    })
    property bool isLocal: false
    property bool compact: false
    property bool allow3D: false
    property bool default3DOnOpen: false
    property bool allowNoteMotion: !root.compact
    readonly property bool multiModeEnabled: root.allow3D && !root.compact && !root.isLocal
    property string renderMode: "2d" // "2d" | "3d"
    property string layoutMode: "constellation" // "constellation" | "cortex" | "radial" | "timeline"
    property string _savedRenderModeBeforeLock: ""
    property bool _savedAutoRotateBeforeLock: false
    readonly property bool activeModeSupports2D: !root.multiModeEnabled || GraphLayouts.modeSupports2D(root.layoutMode)
    readonly property bool activeModeSupports3D: root.allow3D && (!root.multiModeEnabled || GraphLayouts.modeSupports3D(root.layoutMode))
    readonly property bool showRenderModeToggle: root.allow3D && root.activeModeSupports2D && root.activeModeSupports3D
    property bool electricCurrentEnabled: true
    property string currentPath: ""
    property var clusterPalette: []
    property string filterQuery: ""
    property string filterFolder: ""
    property string filterTag: ""
    property bool hideOrphans: false
    property bool hideTagNodes: false
    property string colorByMode: "cluster" // "cluster" | "folder"
    property int localMaxHop: 2
    property int matchedNodeCount: -1
    property bool _filterPanelOpen: false
    property bool _hasActiveFilters: root.filterQuery.trim().length > 0
        || root.filterFolder.trim().length > 0
        || root.filterTag.trim().length > 0
        || root.hideOrphans
        || root.hideTagNodes

    signal nodeActivated(var nodeData)

    // Viewport transform state (deep zoom up to 32x)
    property real zoom: 1.0
    property real panX: 0.0
    property real panY: 0.0

    // 3D orbital camera angles & inertia (used when renderMode === "3d")
    property real rotYaw: 0.42
    property real rotPitch: 0.28
    property real _velYaw: 0.0
    property real _velPitch: 0.0
    property bool autoRotate3D: false
    property int lastElectricArcCount: 0

    // Interactive state
    property int hoveredIndex: -1
    property int draggedIndex: -1
    readonly property string hoveredId: (root.hoveredIndex >= 0 && root.graphData?.nodes && root.hoveredIndex < root.graphData.nodes.length)
        ? String(root.graphData.nodes[root.hoveredIndex]?.id ?? "")
        : ""
    property bool canvasHovered: graphMouse.containsMouse
    property var nodePositions: [] // [{ x: 0..1, y: 0..1, z: 0..1 }]
    property var resolvedEdges: [] // [{ s: int, t: int, clusterId: int }]
    property var resolvedNodeColors: [] // [{ base: color, deg2: color, leaf: color, hex: string, clusterId: int, isOrphan: bool }]
    property var adjacencyMap: ({}) // index -> { neighborIdx: true } (populated lazily)
    property int revealStaggerMs: 0
    property var _screenXBuf: null
    property var _screenYBuf: null
    property var _screenScaleBuf: null
    property var _screenDepthBuf: null
    property var _zOrderBuf: null
    property var _normXBuf: null
    property var _normYBuf: null
    property var _normZBuf: null
    property var _norm3DXBuf: null
    property var _norm3DYBuf: null
    property var _norm3DZBuf: null
    property var _active2DXBuf: null
    property var _active2DYBuf: null
    property var _active3DXBuf: null
    property var _active3DYBuf: null
    property var _active3DZBuf: null
    property var _morphFrom2DX: null
    property var _morphFrom2DY: null
    property var _morphTo2DX: null
    property var _morphTo2DY: null
    property var _morphFrom3DX: null
    property var _morphFrom3DY: null
    property var _morphFrom3DZ: null
    property var _morphTo3DX: null
    property var _morphTo3DY: null
    property var _morphTo3DZ: null
    property var _layoutGuides: ({ "kind": "constellation" })
    property var _lastGuidePillBoxes: []
    property string _layoutCacheKey: ""
    property bool _morphActive: false
    property real _morphElapsed: 0.0
    property real _morphDuration: 0.42
    property string _cachedProjLayoutMode: ""
    property real _cachedProjMorphProgress: -1.0
    property var _mtimeByRelPath: ({})
    property int _flatFilesLen: -1
    property var _clusterEdgeBuckets: [] // [{ clusterId: int, edges: Int32Array }]
    property var _baseRadBuf: null
    property var _nodeDegBuf: null
    property var _clusterIdBuf: null
    property var _isOrphanBuf: null
    property var _edgeSrcBuf: null
    property var _edgeDstBuf: null
    property var _edgeClusterBuf: null
    property var _staticColorBuckets: []
    property var _edgeStratumColors3D: []
    property var _edgeFastColors3D: null
    property var _dimNodeCols3D: []
    property var _fgHubIndices: []
    property var _clusterHubEdges: [] // per cluster bucket index -> Int32Array of hub-incident edge indices
    property var _adjEdgeOffsets: null // Int32Array(nLen + 1)
    property var _adjEdgeIndices: null // Int32Array(eLen * 2)
    property var _adjNeighborIndices: null // Int32Array(eLen * 2)
    property color _dimNodeCol2D: "transparent"
    property color _edgeBaseCol2D: "transparent"
    property color _edgeDimCol2D: "transparent"
    property color _edgeLocalCol2D: "transparent"
    property color _edgeLocalDimCol2D: "transparent"
    property var _trigCos64: null
    property var _trigSin64: null
    property var _edgeScratchPts: [] // 3 strata * 13 color slots = 39 reusable coordinate arrays
    property var _edgeFastScratchPts: [] // 2 depth strata for fast-motion / Power-Saver 3D edge pass
    property var _fgOrderScratch: []
    property bool _projCacheValid: false
    property real _cachedProjYaw: -999
    property real _cachedProjPitch: -999
    property real _cachedProjZoom: -999
    property real _cachedProjPanX: -999
    property real _cachedProjPanY: -999
    property real _cachedProjW: -1
    property real _cachedProjH: -1
    property int _cachedProjNLen: -1
    property var _cachedProjDataRef: null
    property bool _interacting3D: false
    property bool _zoomInteracting: false
    property bool _panInteracting: false
    property real _zoomTarget: 1.0
    property real _zoomPivotX: 0.0
    property real _zoomPivotY: 0.0
    property bool _zoomGlideActive: false
    readonly property bool _coalescePaintFrameRunning: _coalescePaintFrame.running
    property bool _forcePowerSaverForTest: false
    property string _forcePowerProfileForTest: "" // "" | "power-saver" | "balanced" | "performance"
    property int _focusedNodeIndex: -1
    property int _currentPathNodeIndex: -1
    property real _driftTime: 0.0
    property real _driftFrameAcc: 0.0
    property real _cachedProjDriftTime: -999
    property int _cachedProjMotionMode: -1
    property int _cachedProjMotionCid: -999
    property var _driftSinLut: null
    property var _driftPhaseXBuf: null
    property var _driftPhaseYBuf: null
    property var _driftPhaseZBuf: null
    property var _driftSpeedBuf: null
    property var _driftAmpBuf: null
    property var _nodeVisibleBuf: null
    property var _labelWidthCache: ({})
    property int _labelWidthCacheCount: 0
    property bool _electricHasVisibleEdges: true
    property double _lastElectricEmptyProbeMs: 0
    property string _electricEmptyViewSig: ""
    property real _orbitFrameAcc: 0.0
    property double _lastHoverProbeMs: 0
    property string _colorsThemeSig: ""
    property bool _needsStaggeredReveal: true
    property real boundsMinX: 0.05
    property real boundsMaxX: 0.95
    property real boundsMinY: 0.05
    property real boundsMaxY: 0.95
    property real rawSpanX: 0.0
    property real rawSpanY: 0.0
    property real maxRadiusFromCenter: 0.0
    property bool _paintPending: true
    property int paintCount: 0
    property int electricPaintCount: 0
    property real _electricPhase: 0.0
    property string lastPaintedAccentHex: ""
    property string lastPaintedNodeHex: ""
    property string lastPaintedThemeSignature: ""

    readonly property bool is3D: root.activeModeSupports3D && root.renderMode === "3d"
    readonly property string effectivePowerProfile: {
        if (root._forcePowerProfileForTest.length > 0)
            return root._forcePowerProfileForTest;
        if (root._forcePowerSaverForTest
                || (typeof PowerProfiles !== "undefined" && PowerProfiles !== null && PowerProfiles.profile === PowerProfile.PowerSaver)
                || (Config.options?.performance?.lowPower ?? false))
            return "power-saver";
        if (typeof PowerProfiles !== "undefined" && PowerProfiles !== null && PowerProfiles.profile === PowerProfile.Performance)
            return "performance";
        return "balanced";
    }
    readonly property bool isPowerSaving: root.effectivePowerProfile === "power-saver"
    readonly property bool _reduceAnimations: Boolean(Config.options?.performance?.reduceAnimations ?? false)
        || Boolean(Config.options?.appearance?.reduceAnimations ?? false)
    // 0 = fixed (Power Saver / Local / Sidebar / reduceAnimations), 1 = Normal (focused/hovered cluster), 2 = Performance (all notes)
    readonly property int noteMotionMode: {
        if (root.isLocal || root.compact || !root.allowNoteMotion || root._reduceAnimations || root.effectivePowerProfile === "power-saver")
            return 0;
        if (root.effectivePowerProfile === "performance")
            return 2;
        return 1;
    }
    readonly property int _activeMotionSourceIdx: root.draggedIndex >= 0
        ? root.draggedIndex
        : (root.hoveredIndex >= 0
            ? root.hoveredIndex
            : (root._focusedNodeIndex >= 0 ? root._focusedNodeIndex : root._currentPathNodeIndex))
    readonly property int _activeMotionClusterId: (root._activeMotionSourceIdx >= 0
            && root._clusterIdBuf
            && root._activeMotionSourceIdx < root._clusterIdBuf.length)
        ? root._clusterIdBuf[root._activeMotionSourceIdx]
        : -1
    readonly property int _activeMotionSingleNodeIdx: (root._activeMotionSourceIdx >= 0 && root._activeMotionClusterId < 0)
        ? root._activeMotionSourceIdx
        : -1
    readonly property bool _ambientDriftActive: !root.isLocal
        && !root.compact
        && !root._morphActive
        && root.allowNoteMotion
        && root.visible
        && root.canRepaintTheme
        && root.nodePositions.length > 0
        && root.layoutMode === "constellation"
        && (root.nodePositions.length <= 400 || root.canvasHovered || root.hoveredIndex >= 0 || root.draggedIndex >= 0)
        && (root.noteMotionMode === 2
            || (root.noteMotionMode === 1 && (root._activeMotionClusterId >= 0 || root._activeMotionSingleNodeIdx >= 0)))
    readonly property bool _denseDrift3D: root.is3D
        && root._ambientDriftActive
        && root.noteMotionMode === 2
        && root.nodePositions.length > 350
    readonly property bool _fast3DPass: root.is3D
        && (root._interacting3D || root._zoomInteracting || root.autoRotate3D || root.isPowerSaving || root._denseDrift3D)
    readonly property bool _ultraFast3DPass: root.is3D
        && (((root._interacting3D || root._zoomInteracting) && root.isPowerSaving)
            || (root._fast3DPass && root.nodePositions.length > 350))
    readonly property color accentColor: root.workspace ? Qt.color(root.workspace._settledPrimary) : (Appearance.colors?.colPrimary ?? "#82c2cf")
    readonly property color secondaryColor: Appearance.colors?.colSecondary ?? root.accentColor
    readonly property color tertiaryColor: Appearance.colors?.colTertiary ?? root.accentColor
    readonly property color textColor: root.workspace ? Qt.color(root.workspace._settledOnLayer1) : (Appearance.colors?.colOnLayer1 ?? "#d9e1e3")
    readonly property color subtextColor: root.workspace ? Qt.color(root.workspace._settledSubtext) : (Appearance.colors?.colSubtext ?? "#8f9d9f")
    readonly property color mutedTextColor: root.workspace ? Qt.color(root.workspace._settledSubtext) : (Appearance.colors?.colSubtext ?? "#8f9d9f")
    readonly property color borderSubtle: root.workspace ? Qt.color(root.workspace._settledBorder) : (Appearance.colors?.colLayer0Border ?? "#2a3439")
    readonly property color bgSurface: root.workspace ? Qt.color(root.workspace._settledLayer1) : (Appearance.colors?.colLayer1 ?? "#10181b")
    readonly property bool isDarkSurface: root.bgSurface.hslLightness < 0.5
    readonly property string themeSignature: root.workspace ? root.workspace.themeSignature : [
        root.accentColor,
        root.textColor,
        root.mutedTextColor,
        root.borderSubtle,
        root.bgSurface,
        Appearance.colors?.colPrimary ?? "",
        Appearance.colors?.colSecondary ?? "",
        Appearance.colors?.colTertiary ?? "",
        Appearance.colors?.colLayer0 ?? "",
        Appearance.colors?.colLayer1 ?? "",
        Appearance.colors?.colOnLayer1 ?? "",
        Appearance.colors?.colOnLayer0 ?? "",
        Appearance.colors?.colSubtext ?? ""
    ].join("|")

    function _mixColor(cA: color, cB: color, weightA: real): color {
        const w = Math.max(0.0, Math.min(1.0, Number(weightA)));
        return Qt.rgba(
            cA.r * w + cB.r * (1.0 - w),
            cA.g * w + cB.g * (1.0 - w),
            cA.b * w + cB.b * (1.0 - w),
            1.0
        );
    }

    // Generate distinct per-cluster colors strictly within Alis's Auto-Theming tonal gradient palette
    // (e.g., green tonal spot -> distinct light/deep/sage/jade green shades; never foreign yellow/red hues)
    function _autoThemedClusterColor(clusterId: int): color {
        const acc = root.accentColor;
        const cid = Math.max(0, Number(clusterId) || 0);
        const baseH = (acc.hslHue >= 0 ? acc.hslHue : 0.55);
        const baseS = Math.max(0.32, Math.min(0.84, acc.hslSaturation > 0.08 ? acc.hslSaturation : 0.56));
        const baseL = root.isDarkSurface
            ? Math.max(0.50, Math.min(0.72, acc.hslLightness > 0.25 ? acc.hslLightness : 0.62))
            : Math.max(0.32, Math.min(0.52, acc.hslLightness < 0.75 ? acc.hslLightness : 0.42));

        // 12 well-separated tonal gradient stops strictly anchored on Alis's primary hue (±8° max drift)
        // [lightnessDelta, saturationDelta, hueDeltaFrac]
        const tonalRamp = [
            [ 0.00,  0.04,  0.000], // 0: Primary tonal anchor
            [ 0.16,  0.06,  0.010], // 1: Bright luminous tint
            [-0.15,  0.08, -0.010], // 2: Deep rich shade
            [ 0.08, -0.14,  0.016], // 3: Soft muted tint
            [-0.08, -0.10, -0.016], // 4: Calm deep shade
            [ 0.22, -0.04, -0.008], // 5: Crisp high-lightness mist
            [-0.21,  0.04,  0.014], // 6: Deep velvet shade
            [ 0.12,  0.12, -0.020], // 7: Vivid bright tone
            [-0.04,  0.14,  0.020], // 8: Vivid mid-deep tone
            [ 0.18, -0.20,  0.006], // 9: Pale airy tint
            [-0.18, -0.16, -0.014], // 10: Deep muted shade
            [ 0.04, -0.22, -0.006]  // 11: Soft neutral-tinted mid
        ];
        const cycle = Math.floor(cid / tonalRamp.length);
        const stop = tonalRamp[cid % tonalRamp.length];
        const lMin = root.isDarkSurface ? 0.34 : 0.20;
        const lMax = root.isDarkSurface ? 0.86 : 0.66;
        const cycleL = (cycle % 2 === 1) ? 0.045 : ((cycle > 0) ? -0.045 : 0.0);
        const hue = (baseH + stop[2] + 1.0) % 1.0;
        const sat = Math.max(0.22, Math.min(0.90, baseS + stop[1]));
        const lig = Math.max(lMin, Math.min(lMax, baseL + stop[0] + cycleL));
        const raw = Qt.hsla(hue, sat, lig, 1.0);
        return root._mixColor(raw, acc, 0.90);
    }

    // Shared zoom-responsive radius multiplier (synchronized across paint, hit-test, and electric arcs)
    function _zoomRadiusScale(z: real): real {
        const zz = Math.max(0.35, Number(z) || 1.0);
        if (zz <= 1.0)
            return Math.max(0.65, Math.pow(zz, 0.55));
        return Math.min(10.0, Math.pow(zz, 0.78));
    }

    // Unified single color for all orphan notes (calm, theme-matched, clearly distinct from clusters)
    readonly property color orphanNodeColor: root._mixColor(root.mutedTextColor, root.accentColor, 0.80)

    function _resolveNodeBaseColor(n: var, idx: int): color {
        const acc = root.accentColor;
        const muted = root.mutedTextColor;
        if (root.isLocal) {
            const hop = Number(n?.hop ?? 1);
            if (hop === 0)
                return acc;
            if (hop === 1)
                return root._mixColor(acc, root.tertiaryColor, 0.65);
            if (hop >= 3)
                return root._mixColor(acc, muted, 0.34);
            return root._mixColor(acc, muted, 0.52);
        }
        const isOrph = root._isOrphanBuf && idx >= 0 && idx < root._isOrphanBuf.length
            ? (root._isOrphanBuf[idx] === 1)
            : (Boolean(n?.isOrphan) || Number(n?.degree ?? 0) === 0);
        if (root.colorByMode === "folder") {
            const rp = String(n?.relPath ?? n?.title ?? "");
            const topFolder = rp.indexOf("/") > 0 ? rp.split("/")[0] : (Boolean(n?.isTagNode) ? "__tag__" : "__root__");
            let h = 2166136261;
            for (let c = 0; c < topFolder.length; ++c)
                h = ((h ^ topFolder.charCodeAt(c)) * 16777619) >>> 0;
            return isOrph ? root.orphanNodeColor : root._autoThemedClusterColor(h % 12);
        }
        if (isOrph)
            return root.orphanNodeColor;
        const cid = root._clusterIdBuf && idx >= 0 && idx < root._clusterIdBuf.length
            ? root._clusterIdBuf[idx]
            : Number(n?.clusterId ?? -1);
        if (cid >= 0)
            return root._autoThemedClusterColor(cid);
        return acc;
    }

    function _recomputeFilterMask(): void {
        const g = root.graphData;
        if (!g || !Array.isArray(g.nodes) || g.nodes.length === 0) {
            root._nodeVisibleBuf = null;
            root.matchedNodeCount = 0;
            return;
        }
        const nodes = g.nodes;
        const nLen = nodes.length;
        let mask = root._nodeVisibleBuf;
        if (!mask || mask.length !== nLen) {
            mask = new Uint8Array(nLen);
            root._nodeVisibleBuf = mask;
        }
        const q = root.filterQuery.trim().toLowerCase();
        const fFolder = root.filterFolder.trim().toLowerCase();
        const fTag = root.filterTag.trim().toLowerCase().replace(/^#+/, "");
        const hideOrph = root.hideOrphans;
        const hideTags = root.hideTagNodes;
        const isOrphBuf = root._isOrphanBuf;
        const maxHop = Math.max(1, Math.min(3, root.localMaxHop));
        let count = 0;
        for (let i = 0; i < nLen; ++i) {
            const n = nodes[i];
            if (root.isLocal && Number(n?.hop ?? 0) > maxHop) {
                mask[i] = 0;
                continue;
            }
            const isTag = Boolean(n?.isTagNode);
            if (hideTags && isTag) {
                mask[i] = 0;
                continue;
            }
            const isOrph = isOrphBuf && i < isOrphBuf.length
                ? (isOrphBuf[i] === 1)
                : (Boolean(n?.isOrphan) || Number(n?.degree ?? 0) === 0);
            if (hideOrph && isOrph) {
                mask[i] = 0;
                continue;
            }
            if (fFolder.length > 0) {
                const rp = String(n?.relPath ?? "").toLowerCase();
                if (!isTag && rp.indexOf(fFolder) !== 0 && rp.indexOf("/" + fFolder) === -1) {
                    mask[i] = 0;
                    continue;
                }
            }
            if (fTag.length > 0) {
                const tagName = String(n?.tagName ?? n?.title ?? "").toLowerCase().replace(/^#+/, "");
                const nodeTags = Array.isArray(n?.tags) ? n.tags : [];
                let tagOk = isTag && tagName.indexOf(fTag) !== -1;
                if (!tagOk) {
                    for (let t = 0; t < nodeTags.length; ++t) {
                        if (String(nodeTags[t]).toLowerCase().replace(/^#+/, "").indexOf(fTag) !== -1) {
                            tagOk = true;
                            break;
                        }
                    }
                }
                if (!tagOk) {
                    mask[i] = 0;
                    continue;
                }
            }
            if (q.length > 0) {
                const hay = (String(n?.title ?? "") + " " + String(n?.relPath ?? "") + " " + String(n?.tagName ?? "")).toLowerCase();
                if (hay.indexOf(q) === -1) {
                    mask[i] = 0;
                    continue;
                }
            }
            mask[i] = 1;
            count += 1;
        }
        root.matchedNodeCount = count;
    }

    function focusNodeByQuery(queryText: string): int {
        const g = root.graphData;
        if (!g || !Array.isArray(g.nodes) || g.nodes.length === 0)
            return -1;
        const q = String(queryText ?? "").trim().toLowerCase();
        if (q.length === 0)
            return -1;
        const nodes = g.nodes;
        let best = -1;
        for (let i = 0; i < nodes.length; ++i) {
            if (root._nodeVisibleBuf && i < root._nodeVisibleBuf.length && root._nodeVisibleBuf[i] === 0)
                continue;
            const title = String(nodes[i]?.title ?? "").toLowerCase();
            const rel = String(nodes[i]?.relPath ?? "").toLowerCase();
            if (title === q || rel === q) {
                best = i;
                break;
            }
            if (best < 0 && (title.indexOf(q) !== -1 || rel.indexOf(q) !== -1))
                best = i;
        }
        if (best < 0)
            return -1;
        root.autoRotate3D = false;
        root._velYaw = 0.0;
        root._velPitch = 0.0;
        root._focusedNodeIndex = best;
        root.hoveredIndex = best;
        if (!root.is3D) {
            const p = root.nodePositions[best];
            const px2 = (root._active2DXBuf && best < root._active2DXBuf.length) ? root._active2DXBuf[best] : p.x;
            const py2 = (root._active2DYBuf && best < root._active2DYBuf.length) ? root._active2DYBuf[best] : p.y;
            const m = root._viewportMetrics();
            const targetZoom = Math.max(root.zoom, 1.8);
            const targetScreenX = (m.originX + px2 * m.spanX) * targetZoom;
            const targetScreenY = (m.originY + py2 * m.spanY) * targetZoom;
            root.zoom = targetZoom;
            root._cancelZoomGlide();
            root.panX = root.width * 0.5 - targetScreenX;
            root.panY = root.height * 0.5 - targetScreenY;
        } else {
            root.zoom = Math.max(root.zoom, 1.6);
            root._cancelZoomGlide();
            const p = root._screenPosForNode(best);
            root.panX += (root.width * 0.5 - p.x);
            root.panY += (root.height * 0.5 - p.y);
        }
        root._projCacheValid = false;
        root.requestPaint();
        return best;
    }

    function applyFilterPreset(preset: var): void {
        if (!preset)
            return;
        if (root.multiModeEnabled)
            root.setLayoutMode(String(preset.layoutMode ?? "constellation"));
        if (preset.renderMode !== undefined)
            root.setRenderMode(String(preset.renderMode));
        root.zoom = Number(preset.zoom ?? 1.0);
        root._cancelZoomGlide();
        root.panX = Number(preset.panX ?? 0.0);
        root.panY = Number(preset.panY ?? 0.0);
        root.rotYaw = Number(preset.rotYaw ?? 0.42);
        root.rotPitch = Number(preset.rotPitch ?? 0.28);
        root.filterQuery = String(preset.filterQuery ?? "");
        root.filterFolder = String(preset.filterFolder ?? "");
        root.filterTag = String(preset.filterTag ?? "");
        root.hideOrphans = Boolean(preset.hideOrphans ?? false);
        root.hideTagNodes = Boolean(preset.hideTagNodes ?? false);
        root.colorByMode = String(preset.colorByMode ?? "cluster");
        root._recomputeFilterMask();
        root._rebuildNodeColors();
        root._projCacheValid = false;
        root.requestPaint();
    }

    function _neighborsFor(idx: int): var {
        if (idx < 0 || !root._edgeSrcBuf || !root._edgeDstBuf)
            return null;
        if (!root.adjacencyMap[idx]) {
            const map = {};
            const offsets = root._adjEdgeOffsets;
            const adjNeighbors = root._adjNeighborIndices;
            if (offsets && adjNeighbors && idx < offsets.length - 1) {
                const start = offsets[idx];
                const end = offsets[idx + 1];
                for (let p = start; p < end; ++p)
                    map[adjNeighbors[p]] = true;
            } else {
                const sArr = root._edgeSrcBuf;
                const tArr = root._edgeDstBuf;
                const len = root.resolvedEdges.length;
                for (let e = 0; e < len; ++e) {
                    const s = sArr[e];
                    const t = tArr[e];
                    if (s === idx)
                        map[t] = true;
                    else if (t === idx)
                        map[s] = true;
                }
            }
            root.adjacencyMap[idx] = map;
        }
        return root.adjacencyMap[idx];
    }

    function _rebuildNodeColors(): void {
        const g = root.graphData;
        if (!g || !Array.isArray(g.nodes) || g.nodes.length === 0) {
            root.resolvedNodeColors = [];
            root._staticColorBuckets = [];
            root._edgeStratumColors3D = [];
            root._fgHubIndices = [];
            root._colorsThemeSig = "";
            return;
        }
        const nodes = g.nodes;
        const muted = root.mutedTextColor;
        const bg = root.bgSurface;
        const acc = root.accentColor;
        const out = new Array(nodes.length);
        const bucketMap = !root.isLocal ? Object.create(null) : null;
        const fgHubs = [];
        for (let i = 0; i < nodes.length; ++i) {
            const n = nodes[i];
            const isOrph = root._isOrphanBuf && i < root._isOrphanBuf.length ? (root._isOrphanBuf[i] === 1) : (Number(n?.degree ?? 0) === 0);
            const cid = root._clusterIdBuf && i < root._clusterIdBuf.length ? root._clusterIdBuf[i] : Number(n?.clusterId ?? -1);
            const tc = root._resolveNodeBaseColor(n, i);
            const deg2 = Qt.rgba(tc.r, tc.g, tc.b, isOrph ? 0.62 : 0.94);
            const leaf = isOrph
                ? Qt.rgba(tc.r, tc.g, tc.b, 0.58)
                : Qt.rgba(
                    tc.r * 0.90 + muted.r * 0.10,
                    tc.g * 0.90 + muted.g * 0.10,
                    tc.b * 0.90 + muted.b * 0.10,
                    0.82
                );
            const hex = tc.toString();
            out[i] = {
                "base": tc,
                "deg2": deg2,
                "leaf": leaf,
                "hex": hex,
                "clusterId": cid,
                "isOrphan": isOrph
            };
            const deg = root._nodeDegBuf && i < root._nodeDegBuf.length ? root._nodeDegBuf[i] : Number(n.degree ?? 0);
            const isTag = Boolean(n?.isTagNode);
            if (!root.isLocal && (isTag || deg >= 10))
                fgHubs.push(i);
            if (bucketMap && !isTag && deg < 10) {
                const useDeg2 = !isOrph && deg >= 2;
                const bKey = (useDeg2 ? "d:" : (isOrph ? "o:" : "l:")) + hex;
                if (!bucketMap[bKey])
                    bucketMap[bKey] = { "color": useDeg2 ? deg2 : leaf, "base": tc, "arr": [] };
                bucketMap[bKey].arr.push(i);
            }
        }
        root.resolvedNodeColors = out;
        root._fgHubIndices = fgHubs;
        root._labelWidthCache = ({});
        root._labelWidthCacheCount = 0;
        root._colorsThemeSig = root.themeSignature;
        if (bucketMap) {
            const keys = Object.keys(bucketMap);
            const packed = new Array(keys.length);
            for (let k = 0; k < keys.length; ++k) {
                const entry = bucketMap[keys[k]];
                const baseCol = entry.base;
                const m0 = root._mixColor(baseCol, bg, 0.44);
                const m1 = root._mixColor(baseCol, bg, 0.72);
                const m2 = root._mixColor(baseCol, bg, 0.96);
                packed[k] = {
                    "color": entry.color,
                    "s0Col": Qt.rgba(m0.r, m0.g, m0.b, 0.48),
                    "s1Col": Qt.rgba(m1.r, m1.g, m1.b, 0.76),
                    "s2Col": Qt.rgba(m2.r, m2.g, m2.b, 0.96),
                    "indices": new Int32Array(entry.arr)
                };
            }
            root._staticColorBuckets = packed;
        } else {
            root._staticColorBuckets = [];
        }
        // Pre-bake 13 cluster edge color ramps across 3 depth strata for zero-alloc 3D edge batching
        const edgeColors = new Array(13);
        const fogs = [0.42, 0.72, 0.96];
        const alphas = [0.14, 0.24, 0.38];
        const dimAlphas = [0.04, 0.06, 0.09];
        for (let c = 0; c < 13; ++c) {
            const raw = c < 12 ? root._autoThemedClusterColor(c) : acc;
            const normArr = new Array(3);
            const dimArr = new Array(3);
            for (let st = 0; st < 3; ++st) {
                const mixed = root._mixColor(raw, bg, fogs[st]);
                normArr[st] = Qt.rgba(mixed.r, mixed.g, mixed.b, alphas[st]);
                dimArr[st] = Qt.rgba(mixed.r, mixed.g, mixed.b, dimAlphas[st]);
            }
            edgeColors[c] = { "normal": normArr, "dim": dimArr };
        }
        root._edgeStratumColors3D = edgeColors;
        // Pre-bake unified 2-stratum edge & dimmed-node colors for fast-motion / Power-Saver 3D LOD (zero per-frame Qt.rgba)
        const fastBack = root._mixColor(acc, bg, 0.56);
        const fastFront = root._mixColor(acc, bg, 0.90);
        root._edgeFastColors3D = {
            "normal": [
                Qt.rgba(fastBack.r, fastBack.g, fastBack.b, 0.16),
                Qt.rgba(fastFront.r, fastFront.g, fastFront.b, 0.34)
            ],
            "dim": [
                Qt.rgba(fastBack.r, fastBack.g, fastBack.b, 0.045),
                Qt.rgba(fastFront.r, fastFront.g, fastFront.b, 0.085)
            ]
        };
        root._dimNodeCols3D = [
            Qt.rgba(muted.r, muted.g, muted.b, 0.12),
            Qt.rgba(muted.r, muted.g, muted.b, 0.16),
            Qt.rgba(muted.r, muted.g, muted.b, 0.22)
        ];
        // Pre-bake 2D edge & dimmed-node colors (zero per-frame Qt.rgba allocations in 2D hot paths)
        root._dimNodeCol2D = Qt.rgba(muted.r, muted.g, muted.b, 0.15);
        root._edgeBaseCol2D = Qt.rgba(
            acc.r * 0.78 + muted.r * 0.22,
            acc.g * 0.78 + muted.g * 0.22,
            acc.b * 0.78 + muted.b * 0.22,
            root.compact ? 0.11 : 0.15
        );
        root._edgeDimCol2D = Qt.rgba(acc.r, acc.g, acc.b, 0.04);
        root._edgeLocalCol2D = Qt.rgba(
            acc.r * 0.85 + muted.r * 0.15,
            acc.g * 0.85 + muted.g * 0.15,
            acc.b * 0.85 + muted.b * 0.15,
            root.compact ? 0.26 : 0.34
        );
        root._edgeLocalDimCol2D = Qt.rgba(acc.r, acc.g, acc.b, 0.10);
    }

    function clusterColor(groupIdx: int): color {
        return root._autoThemedClusterColor(groupIdx);
    }

    function resetView(): void {
        root.zoom = 1.0;
        root._cancelZoomGlide();
        root.panX = 0.0;
        root.panY = 0.0;
        root.rotYaw = (root.multiModeEnabled && root.layoutMode === "cortex") ? 0.84 : 0.42;
        root.rotPitch = (root.multiModeEnabled && root.layoutMode === "cortex") ? 0.22 : 0.28;
        root._velYaw = 0.0;
        root._velPitch = 0.0;
        root._syncPositionsFromData();
        root.requestPaint();
    }

    Timer {
        id: _interact3DSettleTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (root._interacting3D) {
                root._interacting3D = false;
                if (root.canRepaintTheme)
                    root.requestPaint();
            }
        }
    }

    function mark3DInteracting(): void {
        if (!root.is3D)
            return;
        root._interacting3D = true;
        _interact3DSettleTimer.restart();
    }

    Timer {
        id: _zoomSettleTimer
        interval: 140
        repeat: false
        onTriggered: {
            if (root._zoomInteracting) {
                root._zoomInteracting = false;
                if (root.canRepaintTheme)
                    root.requestPaint();
            }
        }
    }

    function markZoomInteracting(): void {
        root._zoomInteracting = true;
        _zoomSettleTimer.restart();
    }

    Timer {
        id: _panSettleTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (root._panInteracting) {
                root._panInteracting = false;
                if (root.canRepaintTheme)
                    root.requestPaint();
            }
        }
    }

    function markPanInteracting(): void {
        root._panInteracting = true;
        _panSettleTimer.restart();
    }

    function _cancelZoomGlide(): void {
        root._zoomGlideActive = false;
        root._zoomTarget = root.zoom;
    }

    FrameAnimation {
        id: _zoomGlideAnim
        running: root._zoomGlideActive && root.visible && root.canRepaintTheme
        onTriggered: {
            const dt = Math.max(0.004, Math.min(0.050, frameTime));
            const curLog = Math.log(Math.max(0.35, root.zoom));
            const tgtLog = Math.log(Math.max(0.35, root._zoomTarget));
            const diff = tgtLog - curLog;
            if (Math.abs(diff) < 0.0025) {
                root.zoomBy(root._zoomTarget / root.zoom, root._zoomPivotX, root._zoomPivotY, true);
                root._zoomGlideActive = false;
                return;
            }
            const alpha = 1.0 - Math.exp(-dt * 20.0);
            const nextZoom = Math.exp(curLog + diff * alpha);
            root.zoomBy(nextZoom / root.zoom, root._zoomPivotX, root._zoomPivotY, true);
        }
    }

    // Vsync-locked single-frame paint coalescer (replaces drifting 16ms Timer so
    // drag/wheel/orbit updates align 1:1 with display vblank even under Power Saver).
    FrameAnimation {
        id: _coalescePaintFrame
        running: false
        onTriggered: {
            running = false;
            if (root.canRepaintTheme)
                root.requestPaint();
        }
    }

    function scheduleMotionPaint(): void {
        root._paintPending = true;
        if (!root.canRepaintTheme)
            return;
        if (!_coalescePaintFrame.running)
            _coalescePaintFrame.running = true;
    }

    // Vsync-aligned, delta-time-normalized 3D orbit, inertia & slow weightless note drift driver
    FrameAnimation {
        id: orbitMotionAnim
        running: root.visible && root.canRepaintTheme && (
            (root.is3D && (
                (root.autoRotate3D && !graphMouse.pressed)
                || Math.abs(root._velYaw) > 0.00035
                || Math.abs(root._velPitch) > 0.00035
            ))
            || root._ambientDriftActive
        )
        onTriggered: {
            const dt = Math.max(0.004, Math.min(0.050, frameTime));
            const hasInertia = root.is3D && (Math.abs(root._velYaw) > 0.00035 || Math.abs(root._velPitch) > 0.00035);
            const hasOrbit = root.is3D && ((root.autoRotate3D && !graphMouse.pressed) || hasInertia);
            const hasDrift = root._ambientDriftActive;
            if (!hasOrbit && hasDrift) {
                if (root._zoomInteracting || root._panInteracting || root._zoomGlideActive)
                    return;
                root._driftFrameAcc += dt;
                const minInterval = root.nodePositions.length > 350 ? 0.036 : 0.030;
                if (root._driftFrameAcc < minInterval)
                    return;
                root._driftTime = (root._driftTime + root._driftFrameAcc * 0.42) % 6283.185;
                root._driftFrameAcc = 0.0;
                root.requestPaint();
                return;
            }
            // During calm passive auto-orbit on dense vaults (> 350 nodes) or in Power Saver,
            // pace smoothly at ~30fps while keeping active drag/inertia at full vsync frame rate.
            if (!hasInertia && root.nodePositions.length > 350 && (root.isPowerSaving || (root.is3D && root.autoRotate3D && !graphMouse.pressed))) {
                root._orbitFrameAcc += dt;
                if (root._orbitFrameAcc < 0.032)
                    return;
                const stepScale = Math.max(0.25, Math.min(3.0, root._orbitFrameAcc / 0.016667));
                root._orbitFrameAcc = 0.0;
                if (hasDrift)
                    root._driftTime = (root._driftTime + 0.032 * 0.42) % 6283.185;
                if (root.is3D && root.autoRotate3D && !graphMouse.pressed)
                    root.rotYaw += 0.0032 * stepScale;
                root.requestPaint();
                return;
            }
            root._orbitFrameAcc = 0.0;
            root._driftFrameAcc = 0.0;
            const dtScale = Math.max(0.25, Math.min(3.0, dt / 0.016667));
            if (hasDrift)
                root._driftTime = (root._driftTime + dt * 0.42) % 6283.185;
            if (root.is3D && root.autoRotate3D && !graphMouse.pressed) {
                root.rotYaw += 0.0032 * dtScale;
            }
            if (hasInertia) {
                root.rotYaw += root._velYaw * dtScale;
                root.rotPitch = Math.max(-1.42, Math.min(1.42, root.rotPitch + root._velPitch * dtScale));
                const damp = Math.pow(0.84, dtScale);
                root._velYaw *= damp;
                root._velPitch *= damp;
                if (Math.abs(root._velYaw) <= 0.00035) root._velYaw = 0.0;
                if (Math.abs(root._velPitch) <= 0.00035) root._velPitch = 0.0;
                root.mark3DInteracting();
            }
            root.requestPaint();
        }
    }

    function _refreshMtimeIndex(): void {
        const files = root.workspace?.nexus?.flatFiles;
        if (!Array.isArray(files)) {
            if (root._flatFilesLen !== 0) {
                root._mtimeByRelPath = ({});
                root._flatFilesLen = 0;
            }
            return;
        }
        const map = Object.create(null);
        for (let i = 0; i < files.length; ++i) {
            const f = files[i];
            if (f && f.relPath && Number(f.mtimeSecs) > 0)
                map[String(f.relPath)] = Number(f.mtimeSecs);
        }
        root._mtimeByRelPath = map;
        root._flatFilesLen = files.length;
    }

    function _applyActiveLayout(animateMorph: bool): void {
        const g = root.graphData;
        const nodes = g?.nodes ?? [];
        const nLen = nodes.length;
        if (nLen === 0 || !root._normXBuf || !root._norm3DXBuf) {
            root._active2DXBuf = root._normXBuf;
            root._active2DYBuf = root._normYBuf;
            root._active3DXBuf = root._norm3DXBuf;
            root._active3DYBuf = root._norm3DYBuf;
            root._active3DZBuf = root._norm3DZBuf;
            root._layoutGuides = ({ "kind": "constellation" });
            root._morphActive = false;
            return;
        }
        const targetMode = root.multiModeEnabled ? GraphLayouts.normalizeMode(root.layoutMode) : "constellation";
        if (root.layoutMode !== targetMode)
            root.layoutMode = targetMode;

        if (targetMode === "timeline")
            root._refreshMtimeIndex();

        let target;
        if (targetMode === "constellation") {
            target = {
                "x2": root._normXBuf,
                "y2": root._normYBuf,
                "x3": root._norm3DXBuf,
                "y3": root._norm3DYBuf,
                "z3": root._norm3DZBuf,
                "guides": { "kind": "constellation" }
            };
        } else {
            target = GraphLayouts.computeLayout(
                targetMode,
                g,
                root._normXBuf,
                root._normYBuf,
                root._norm3DXBuf,
                root._norm3DYBuf,
                root._norm3DZBuf,
                root._nodeDegBuf,
                root._clusterIdBuf,
                root._isOrphanBuf,
                root.colorByMode,
                root._mtimeByRelPath
            );
        }
        root._layoutGuides = target.guides ?? ({ "kind": targetMode });

        const canMorph = animateMorph
            && root.multiModeEnabled
            && !root._reduceAnimations
            && root.visible
            && root.canRepaintTheme
            && root._active2DXBuf
            && root._active2DXBuf.length === nLen;

        if (!canMorph) {
            root._morphActive = false;
            if (targetMode === "constellation") {
                root._active2DXBuf = root._normXBuf;
                root._active2DYBuf = root._normYBuf;
                root._active3DXBuf = root._norm3DXBuf;
                root._active3DYBuf = root._norm3DYBuf;
                root._active3DZBuf = root._norm3DZBuf;
            } else {
                root._active2DXBuf = new Float32Array(target.x2);
                root._active2DYBuf = new Float32Array(target.y2);
                root._active3DXBuf = new Float32Array(target.x3);
                root._active3DYBuf = new Float32Array(target.y3);
                root._active3DZBuf = new Float32Array(target.z3);
            }
            root._projCacheValid = false;
            return;
        }

        root._morphFrom2DX = new Float32Array(root._active2DXBuf);
        root._morphFrom2DY = new Float32Array(root._active2DYBuf);
        root._morphFrom3DX = new Float32Array(root._active3DXBuf);
        root._morphFrom3DY = new Float32Array(root._active3DYBuf);
        root._morphFrom3DZ = new Float32Array(root._active3DZBuf);

        root._morphTo2DX = new Float32Array(target.x2);
        root._morphTo2DY = new Float32Array(target.y2);
        root._morphTo3DX = new Float32Array(target.x3);
        root._morphTo3DY = new Float32Array(target.y3);
        root._morphTo3DZ = new Float32Array(target.z3);

        // Detach active buffers from shared base buffers during morph
        root._active2DXBuf = new Float32Array(root._morphFrom2DX);
        root._active2DYBuf = new Float32Array(root._morphFrom2DY);
        root._active3DXBuf = new Float32Array(root._morphFrom3DX);
        root._active3DYBuf = new Float32Array(root._morphFrom3DY);
        root._active3DZBuf = new Float32Array(root._morphFrom3DZ);

        root._morphElapsed = 0.0;
        root._morphActive = true;
        root._projCacheValid = false;
    }

    function _finishLayoutMorphImmediately(): void {
        if (!root._morphActive)
            return;
        root._morphActive = false;
        if (root.layoutMode === "constellation" && root._normXBuf && root._norm3DXBuf) {
            root._active2DXBuf = root._normXBuf;
            root._active2DYBuf = root._normYBuf;
            root._active3DXBuf = root._norm3DXBuf;
            root._active3DYBuf = root._norm3DYBuf;
            root._active3DZBuf = root._norm3DZBuf;
        } else if (root._morphTo2DX && root._morphTo3DX) {
            root._active2DXBuf = new Float32Array(root._morphTo2DX);
            root._active2DYBuf = new Float32Array(root._morphTo2DY);
            root._active3DXBuf = new Float32Array(root._morphTo3DX);
            root._active3DYBuf = new Float32Array(root._morphTo3DY);
            root._active3DZBuf = new Float32Array(root._morphTo3DZ);
        }
        root._projCacheValid = false;
    }

    function setLayoutMode(mode: string): void {
        const clean = root.multiModeEnabled ? GraphLayouts.normalizeMode(mode) : "constellation";
        const nextSupports2D = !root.multiModeEnabled || GraphLayouts.modeSupports2D(clean);
        const nextSupports3D = root.allow3D && (!root.multiModeEnabled || GraphLayouts.modeSupports3D(clean));
        const modeChanged = (root.layoutMode !== clean || !root._active2DXBuf);

        if (!nextSupports3D) {
            if (root._savedRenderModeBeforeLock === "") {
                root._savedRenderModeBeforeLock = root.renderMode;
                root._savedAutoRotateBeforeLock = root.autoRotate3D;
            }
            root.renderMode = "2d";
            root.autoRotate3D = false;
            root._velYaw = 0.0;
            root._velPitch = 0.0;
        } else if (!nextSupports2D) {
            if (root._savedRenderModeBeforeLock === "") {
                root._savedRenderModeBeforeLock = root.renderMode;
                root._savedAutoRotateBeforeLock = root.autoRotate3D;
            }
            root.renderMode = "3d";
        } else if (root._savedRenderModeBeforeLock.length > 0) {
            const restored = (root._savedRenderModeBeforeLock === "3d" && root.allow3D) ? "3d" : "2d";
            root.renderMode = restored;
            root.autoRotate3D = (restored === "3d") ? root._savedAutoRotateBeforeLock : false;
            root._savedRenderModeBeforeLock = "";
        }

        if (modeChanged) {
            const wasCustom = root.layoutMode !== "constellation";
            root.layoutMode = clean;
            if (clean !== "constellation" || wasCustom) {
                root.zoom = 1.0;
                root._cancelZoomGlide();
                root.panX = 0.0;
                root.panY = 0.0;
            }
            if (clean === "cortex" && nextSupports3D) {
                root.rotYaw = 0.84;
                root.rotPitch = 0.22;
            }
            root._applyActiveLayout(true);
        }
        if (clean === "cortex" && nextSupports3D && root.renderMode === "3d" && Math.abs(root.rotPitch) < 0.14)
            root.rotPitch = 0.22;
        root._projCacheValid = false;
        root.requestPaint();
    }

    FrameAnimation {
        id: _layoutMorphAnim
        running: root._morphActive && root.visible && root.canRepaintTheme
        onTriggered: {
            const dt = Math.max(0.004, Math.min(0.050, frameTime));
            root._morphElapsed += dt;
            const raw = Math.min(1.0, root._morphElapsed / Math.max(0.12, root._morphDuration));
            const ease = 1.0 - Math.pow(1.0 - raw, 3);
            const a2x = root._active2DXBuf, a2y = root._active2DYBuf;
            const a3x = root._active3DXBuf, a3y = root._active3DYBuf, a3z = root._active3DZBuf;
            const f2x = root._morphFrom2DX, f2y = root._morphFrom2DY;
            const t2x = root._morphTo2DX, t2y = root._morphTo2DY;
            const f3x = root._morphFrom3DX, f3y = root._morphFrom3DY, f3z = root._morphFrom3DZ;
            const t3x = root._morphTo3DX, t3y = root._morphTo3DY, t3z = root._morphTo3DZ;
            if (!a2x || !t2x || !f2x || a2x.length !== t2x.length) {
                root._morphActive = false;
                return;
            }
            const nLen = a2x.length;
            const inv = 1.0 - ease;
            for (let i = 0; i < nLen; ++i) {
                a2x[i] = f2x[i] * inv + t2x[i] * ease;
                a2y[i] = f2y[i] * inv + t2y[i] * ease;
                a3x[i] = f3x[i] * inv + t3x[i] * ease;
                a3y[i] = f3y[i] * inv + t3y[i] * ease;
                a3z[i] = f3z[i] * inv + t3z[i] * ease;
            }
            if (raw >= 1.0) {
                root._morphActive = false;
                if (root.layoutMode === "constellation") {
                    root._active2DXBuf = root._normXBuf;
                    root._active2DYBuf = root._normYBuf;
                    root._active3DXBuf = root._norm3DXBuf;
                    root._active3DYBuf = root._norm3DYBuf;
                    root._active3DZBuf = root._norm3DZBuf;
                }
            }
            root._projCacheValid = false;
            root.requestPaint();
        }
    }

    function setRenderMode(mode: string): void {
        let clean = (mode === "3d" && root.allow3D) ? "3d" : "2d";
        if (!root.activeModeSupports3D)
            clean = "2d";
        else if (!root.activeModeSupports2D)
            clean = "3d";
        if (root.activeModeSupports2D && root.activeModeSupports3D)
            root._savedRenderModeBeforeLock = "";
        if (root.renderMode !== clean) {
            root._projCacheValid = false;
            root.renderMode = clean;
            if (clean === "3d" && root.layoutMode === "cortex" && Math.abs(root.rotPitch) < 0.14)
                root.rotPitch = 0.22;
            root.requestPaint();
        }
    }

    function zoomBy(factor: real, centerX: real, centerY: real, coalesce = false): void {
        const oldZoom = root.zoom;
        const maxZoom = root.compact ? 14.0 : 32.0;
        const newZoom = Math.max(0.35, Math.min(maxZoom, oldZoom * factor));
        if (Math.abs(newZoom - oldZoom) < 0.001)
            return;
        const cx = (centerX !== undefined && centerX > 0) ? centerX : (root.width * 0.5);
        const cy = (centerY !== undefined && centerY > 0) ? centerY : (root.height * 0.5);
        root.panX = cx - (cx - root.panX) * (newZoom / oldZoom);
        root.panY = cy - (cy - root.panY) * (newZoom / oldZoom);
        root.zoom = newZoom;
        if (coalesce) {
            root.markZoomInteracting();
            root.scheduleMotionPaint();
        } else {
            root.requestPaint();
        }
    }

    function zoomIn(): void {
        root._cancelZoomGlide();
        root.zoomBy(1.32, root.width * 0.5, root.height * 0.5);
    }

    function zoomOut(): void {
        root._cancelZoomGlide();
        root.zoomBy(0.76, root.width * 0.5, root.height * 0.5);
    }

    Timer {
        id: staggerPaintTimer
        interval: Math.max(1, root.revealStaggerMs)
        repeat: false
        onTriggered: {
            if (root.canRepaintTheme) {
                root._needsStaggeredReveal = false;
                graphCanvas.requestPaint();
            }
        }
    }

    function _currentElectricViewSig(): string {
        return `${Math.round(root.zoom * 100)}|${Math.round(root.panX)}|${Math.round(root.panY)}|${Math.round(root.width)}x${Math.round(root.height)}|${root.nodePositions.length}|${root.hoveredIndex}|${root.layoutMode}`;
    }

    function _maybeRepaintElectric(forceProbe: bool): void {
        if (!root.electricCurrentActive || (root.is3D && root._interacting3D))
            return;
        if (root._electricHasVisibleEdges) {
            electricCanvas.requestPaint();
            return;
        }
        const sig = root._currentElectricViewSig();
        const nowMs = Date.now();
        if (forceProbe || sig !== root._electricEmptyViewSig || (nowMs - root._lastElectricEmptyProbeMs >= 650)) {
            root._electricEmptyViewSig = sig;
            root._lastElectricEmptyProbeMs = nowMs;
            root._electricHasVisibleEdges = true;
            electricCanvas.requestPaint();
        }
    }

    function requestPaint(): void {
        root._paintPending = true;
        if (!root.canRepaintTheme)
            return;
        if (root.revealStaggerMs > 0 && root._needsStaggeredReveal && root.draggedIndex < 0 && root.hoveredIndex < 0) {
            if (!staggerPaintTimer.running)
                staggerPaintTimer.start();
            return;
        }
        staggerPaintTimer.stop();
        graphCanvas.requestPaint();
        root._maybeRepaintElectric(false);
    }

    function _baseRadiusFactor(n: var): real {
        if (root.isLocal) {
            if (n.hop === 0)
                return root.compact ? 3.8 : 5.0;
            if (n.hop === 1)
                return root.compact ? 2.5 : 3.3;
            return root.compact ? 1.8 : 2.4;
        }
        const isTag = Boolean(n?.isTagNode);
        const deg = Number(n.degree ?? 0);
        if (root.compact) {
            if (isTag)
                return Math.min(1.85, 1.15 + Math.log(deg + 1) * 0.14);
            if (deg >= 14)
                return Math.min(1.65, 1.05 + Math.log(deg + 1) * 0.12);
            if (deg >= 5)
                return 0.95;
            if (deg >= 2)
                return 0.78;
            if (deg === 1)
                return 0.66;
            return 0.56;
        }
        if (isTag)
            return Math.min(2.55, 1.55 + Math.log(deg + 1) * 0.18);
        if (deg >= 14)
            return Math.min(2.25, 1.35 + Math.log(deg + 1) * 0.16);
        if (deg >= 5)
            return 1.22;
        if (deg >= 2)
            return 0.98;
        if (deg === 1)
            return 0.82;
        return 0.68;
    }

    function _refreshCurrentPathIndex(): void {
        const g = root.graphData;
        const cp = root.currentPath;
        if (!cp || cp.length === 0 || !g || !Array.isArray(g.nodes)) {
            root._currentPathNodeIndex = -1;
            return;
        }
        const nodes = g.nodes;
        for (let i = 0; i < nodes.length; ++i) {
            if (nodes[i]?.relPath === cp) {
                root._currentPathNodeIndex = i;
                return;
            }
        }
        root._currentPathNodeIndex = -1;
    }

    function _syncPositionsFromData(): void {
        const g = root.graphData;
        if (!g || !Array.isArray(g.nodes) || g.nodes.length === 0) {
            root.nodePositions = [];
            root.resolvedEdges = [];
            root.resolvedNodeColors = [];
            root._staticColorBuckets = [];
            root._edgeStratumColors3D = [];
            root._fgHubIndices = [];
            root._clusterHubEdges = [];
            root._projCacheValid = false;
            root._colorsThemeSig = "";
            root._normXBuf = null;
            root._normYBuf = null;
            root._normZBuf = null;
            root._norm3DXBuf = null;
            root._norm3DYBuf = null;
            root._norm3DZBuf = null;
            root._active2DXBuf = null;
            root._active2DYBuf = null;
            root._active3DXBuf = null;
            root._active3DYBuf = null;
            root._active3DZBuf = null;
            root._layoutGuides = ({ "kind": "constellation" });
            root._morphActive = false;
            root._clusterEdgeBuckets = [];
            root._baseRadBuf = null;
            root._nodeDegBuf = null;
            root._clusterIdBuf = null;
            root._isOrphanBuf = null;
            root._edgeSrcBuf = null;
            root._edgeDstBuf = null;
            root._edgeClusterBuf = null;
            root._adjEdgeOffsets = null;
            root._adjEdgeIndices = null;
            root._adjNeighborIndices = null;
            root._driftPhaseXBuf = null;
            root._driftPhaseYBuf = null;
            root._driftPhaseZBuf = null;
            root._driftSpeedBuf = null;
            root._driftAmpBuf = null;
            root._focusedNodeIndex = -1;
            root._currentPathNodeIndex = -1;
            root.adjacencyMap = ({});
            root.hoveredIndex = -1;
            root.draggedIndex = -1;
            root.boundsMinX = 0.05;
            root.boundsMaxX = 0.95;
            root.boundsMinY = 0.05;
            root.boundsMaxY = 0.95;
            root.rawSpanX = 0.0;
            root.rawSpanY = 0.0;
            root.maxRadiusFromCenter = 0.0;
            return;
        }
        const nodes = g.nodes;
        const edges = g.edges ?? [];
        const nLen = nodes.length;
        const pos = new Array(nLen);
        const nxBuf = new Float32Array(nLen);
        const nyBuf = new Float32Array(nLen);
        const nzBuf = new Float32Array(nLen);
        const baseRadBuf = new Float32Array(nLen);
        const degBuf = new Int32Array(nLen);
        const clusterIdBuf = new Int32Array(nLen);
        const isOrphanBuf = new Uint8Array(nLen);
        const resEdges = [];
        const idToIdx = Object.create(null);
        let minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0, maxRad = 0.0;
        let hasBackendClusters = false;
        for (let i = 0; i < nLen; ++i) {
            const n = nodes[i];
            const nx = Number(n.x ?? 0.5);
            const ny = Number(n.y ?? 0.5);
            const nz = (n.z !== undefined && Number.isFinite(Number(n.z)))
                ? Number(n.z)
                : (0.5 + 0.34 * Math.sin(i * 2.399963) * Math.cos((nx - 0.5) * 3.14));
            if (nx < minX) minX = nx;
            if (nx > maxX) maxX = nx;
            if (ny < minY) minY = ny;
            if (ny > maxY) maxY = ny;
            const rad = Math.max(Math.abs(nx - 0.5), Math.abs(ny - 0.5));
            if (rad > maxRad) maxRad = rad;
            nxBuf[i] = nx;
            nyBuf[i] = ny;
            nzBuf[i] = nz;
            degBuf[i] = Number(n.degree ?? 0);
            if (n.clusterId !== undefined) {
                hasBackendClusters = true;
                clusterIdBuf[i] = Number(n.clusterId);
                isOrphanBuf[i] = (n.isOrphan === true || Number(n.clusterId) < 0) ? 1 : 0;
            } else {
                clusterIdBuf[i] = -1;
                isOrphanBuf[i] = 1;
            }
            baseRadBuf[i] = root._baseRadiusFactor(n);
            pos[i] = { "x": nx, "y": ny, "z": nz };
            if (n.id !== undefined)
                idToIdx[n.id] = i;
        }
        const adj = !hasBackendClusters ? new Array(nLen) : null;
        if (adj) {
            for (let i = 0; i < nLen; ++i) adj[i] = [];
        }
        const edgeDeg = new Int32Array(nLen);
        for (let e = 0; e < edges.length; ++e) {
            const edge = edges[e];
            const sIdx = (edge.sourceIndex !== undefined) ? Number(edge.sourceIndex) : idToIdx[edge.source];
            const tIdx = (edge.targetIndex !== undefined) ? Number(edge.targetIndex) : idToIdx[edge.target];
            if (sIdx !== undefined && tIdx !== undefined && sIdx >= 0 && tIdx >= 0 && sIdx < nLen && tIdx < nLen && sIdx !== tIdx) {
                resEdges.push({ "s": sIdx, "t": tIdx });
                edgeDeg[sIdx] += 1;
                edgeDeg[tIdx] += 1;
                if (adj) {
                    adj[sIdx].push(tIdx);
                    adj[tIdx].push(sIdx);
                }
            }
        }
        for (let i = 0; i < nLen; ++i) {
            if (degBuf[i] === 0 && edgeDeg[i] > 0)
                degBuf[i] = edgeDeg[i];
        }
        // Fallback BFS connected components when test fixtures omit clusterId
        if (!hasBackendClusters && adj) {
            const seen = new Uint8Array(nLen);
            let nextCluster = 0;
            for (let start = 0; start < nLen; ++start) {
                if (seen[start]) continue;
                const comp = [];
                const q = [start];
                seen[start] = 1;
                while (q.length > 0) {
                    const curr = q.shift();
                    comp.push(curr);
                    const nbs = adj[curr];
                    for (let k = 0; k < nbs.length; ++k) {
                        const nb = nbs[k];
                        if (!seen[nb]) {
                            seen[nb] = 1;
                            q.push(nb);
                        }
                    }
                }
                if (comp.length >= 2) {
                    for (let k = 0; k < comp.length; ++k) {
                        clusterIdBuf[comp[k]] = nextCluster;
                        isOrphanBuf[comp[k]] = 0;
                        if (degBuf[comp[k]] === 0) degBuf[comp[k]] = adj[comp[k]].length;
                    }
                    nextCluster += 1;
                } else {
                    clusterIdBuf[start] = -1;
                    isOrphanBuf[start] = 1;
                }
            }
        }
        const eSrcBuf = new Int32Array(resEdges.length);
        const eDstBuf = new Int32Array(resEdges.length);
        const eClustBuf = new Int32Array(resEdges.length);
        const clusterEdgeMap = Object.create(null);
        for (let e = 0; e < resEdges.length; ++e) {
            eSrcBuf[e] = resEdges[e].s;
            eDstBuf[e] = resEdges[e].t;
            const ec = clusterIdBuf[resEdges[e].s] >= 0 ? clusterIdBuf[resEdges[e].s] : clusterIdBuf[resEdges[e].t];
            eClustBuf[e] = ec;
            if (ec >= 0) {
                if (!clusterEdgeMap[ec]) clusterEdgeMap[ec] = [];
                clusterEdgeMap[ec].push(e);
            }
        }
        const clusterEdgeKeys = Object.keys(clusterEdgeMap).sort((a, b) => Number(a) - Number(b));
        const clusterBuckets = new Array(clusterEdgeKeys.length);
        for (let k = 0; k < clusterEdgeKeys.length; ++k) {
            const cidKey = clusterEdgeKeys[k];
            clusterBuckets[k] = {
                "clusterId": Number(cidKey),
                "edges": new Int32Array(clusterEdgeMap[cidKey])
            };
        }

        // Build true volumetric 3D spherical constellation coordinates (Obsidian 3D-Graph inspired):
        // connected clusters distributed across a 3D golden-spiral shell with 3D spherical sub-constellations
        // and spring relaxation, while orphans frame the outer celestial shell.
        const nx3 = new Float32Array(nLen);
        const ny3 = new Float32Array(nLen);
        const nz3 = new Float32Array(nLen);
        const goldenAngle = 2.399963229728653;
        const clusterNodesMap = Object.create(null);
        const orphanIndices = [];
        for (let i = 0; i < nLen; ++i) {
            const cid = clusterIdBuf[i];
            if (isOrphanBuf[i] === 1 || cid < 0) {
                orphanIndices.push(i);
            } else {
                if (!clusterNodesMap[cid]) clusterNodesMap[cid] = [];
                clusterNodesMap[cid].push(i);
            }
        }
        const clusterList = Object.keys(clusterNodesMap)
            .map(k => ({ cid: Number(k), members: clusterNodesMap[k] }))
            .sort((a, b) => b.members.length - a.members.length || a.cid - b.cid);
        const cCount = clusterList.length;
        for (let c = 0; c < cCount; ++c) {
            const mem = clusterList[c].members;
            const mLen = mem.length;
            // Cluster center on volumetric 3D Fibonacci shell (largest cluster near core)
            let cx = 0.0, cy = 0.0, cz = 0.0;
            if (cCount > 1) {
                const shellR = (c === 0) ? 0.14 : (0.34 + 0.34 * Math.sqrt((c) / Math.max(1, cCount - 1)));
                const phi = Math.acos(1.0 - 2.0 * ((c + 0.5) / cCount));
                const theta = c * goldenAngle;
                cx = shellR * Math.sin(phi) * Math.cos(theta);
                cy = shellR * Math.cos(phi);
                cz = shellR * Math.sin(phi) * Math.sin(theta);
            }
            const subR = Math.min(0.32, Math.max(0.08, 0.075 + 0.022 * Math.sqrt(mLen)));
            // Pick virtual tag hub or highest-degree node as exact 3D cluster center
            let hubIdx = mem[0];
            let hubScore = -1;
            for (let j = 0; j < mLen; ++j) {
                const u = mem[j];
                const sc = (Boolean(nodes[u]?.isTagNode) ? 10000 : 0) + degBuf[u];
                if (sc > hubScore) {
                    hubScore = sc;
                    hubIdx = u;
                }
            }
            nx3[hubIdx] = cx;
            ny3[hubIdx] = cy;
            nz3[hubIdx] = cz;
            let rank = 0;
            const satTotal = Math.max(1, mLen - 1);
            for (let j = 0; j < mLen; ++j) {
                const u = mem[j];
                if (u === hubIdx) continue;
                const frac = (rank + 0.5) / satTotal;
                const phi = Math.acos(1.0 - 2.0 * frac);
                const theta = rank * goldenAngle + c * 0.73;
                const degFactor = degBuf[u] >= 4 ? (0.42 + 0.25 * Math.sqrt(frac)) : (0.62 + 0.38 * Math.sqrt(frac));
                const r = subR * degFactor;
                nx3[u] = cx + r * Math.sin(phi) * Math.cos(theta);
                ny3[u] = cy + r * Math.cos(phi);
                nz3[u] = cz + r * Math.sin(phi) * Math.sin(theta);
                rank += 1;
            }
        }
        // Orphans gently placed on an outer spherical halo (never blocking cluster cores)
        const oLen = orphanIndices.length;
        for (let k = 0; k < oLen; ++k) {
            const u = orphanIndices[k];
            const frac = (k + 0.5) / Math.max(1, oLen);
            const phi = Math.acos(1.0 - 2.0 * frac);
            const theta = k * goldenAngle + 1.1;
            const r = 0.84 + 0.10 * ((k % 3) * 0.5);
            nx3[u] = r * Math.sin(phi) * Math.cos(theta);
            ny3[u] = r * Math.cos(phi);
            nz3[u] = r * Math.sin(phi) * Math.sin(theta);
        }
        // 6 fast 3D spring-cohesion + gentle anti-collapse relaxation passes along edges
        if (resEdges.length > 0 && nLen > 2) {
            const sumX = new Float32Array(nLen);
            const sumY = new Float32Array(nLen);
            const sumZ = new Float32Array(nLen);
            const cnt = new Int32Array(nLen);
            for (let step = 0; step < 6; ++step) {
                sumX.fill(0); sumY.fill(0); sumZ.fill(0); cnt.fill(0);
                for (let e = 0; e < resEdges.length; ++e) {
                    const s = eSrcBuf[e], t = eDstBuf[e];
                    sumX[s] += nx3[t]; sumY[s] += ny3[t]; sumZ[s] += nz3[t]; cnt[s] += 1;
                    sumX[t] += nx3[s]; sumY[t] += ny3[s]; sumZ[t] += nz3[s]; cnt[t] += 1;
                }
                for (let i = 0; i < nLen; ++i) {
                    if (cnt[i] > 0 && !Boolean(nodes[i]?.isTagNode)) {
                        const inv = 1.0 / cnt[i];
                        const tx = sumX[i] * inv;
                        const ty = sumY[i] * inv;
                        const tz = sumZ[i] * inv;
                        nx3[i] = nx3[i] * 0.84 + tx * 0.16;
                        ny3[i] = ny3[i] * 0.84 + ty * 0.16;
                        nz3[i] = nz3[i] * 0.84 + tz * 0.16;
                    }
                }
            }
        }
        // Normalize 3D coordinates cleanly to [0.06, 0.94] centered at (0.5, 0.5, 0.5)
        let maxAbs3 = 0.05;
        for (let i = 0; i < nLen; ++i) {
            const r3 = Math.sqrt(nx3[i] * nx3[i] + ny3[i] * ny3[i] + nz3[i] * nz3[i]);
            if (r3 > maxAbs3) maxAbs3 = r3;
        }
        const invScale3 = 0.44 / maxAbs3;
        for (let i = 0; i < nLen; ++i) {
            nx3[i] = 0.5 + nx3[i] * invScale3;
            ny3[i] = 0.5 + ny3[i] * invScale3;
            nz3[i] = 0.5 + nz3[i] * invScale3;
        }

        const isFewLocal = root.isLocal || nLen <= 8;
        const minBoundFloor = isFewLocal ? 0.22 : 0.40;
        const maxBoundCeil = isFewLocal ? 0.78 : 0.60;
        root.boundsMinX = Math.min(minBoundFloor, minX);
        root.boundsMaxX = Math.max(maxBoundCeil, maxX);
        root.boundsMinY = Math.min(minBoundFloor, minY);
        root.boundsMaxY = Math.max(maxBoundCeil, maxY);
        root.rawSpanX = Math.max(0.0, maxX - minX);
        root.rawSpanY = Math.max(0.0, maxY - minY);
        root.maxRadiusFromCenter = maxRad;
        root._normXBuf = nxBuf;
        root._normYBuf = nyBuf;
        root._normZBuf = nzBuf;
        root._norm3DXBuf = nx3;
        root._norm3DYBuf = ny3;
        root._norm3DZBuf = nz3;
        root._morphActive = false;
        root._clusterEdgeBuckets = clusterBuckets;
        root._clusterHubEdges = [];
        root._projCacheValid = false;
        root._baseRadBuf = baseRadBuf;
        root._nodeDegBuf = degBuf;
        root._clusterIdBuf = clusterIdBuf;
        root._isOrphanBuf = isOrphanBuf;
        const eCount = resEdges.length;
        const adjDeg = new Int32Array(nLen);
        for (let e = 0; e < eCount; ++e) {
            adjDeg[eSrcBuf[e]] += 1;
            adjDeg[eDstBuf[e]] += 1;
        }
        const adjOffsets = new Int32Array(nLen + 1);
        for (let i = 0; i < nLen; ++i)
            adjOffsets[i + 1] = adjOffsets[i] + adjDeg[i];
        const adjEdges = new Int32Array(eCount * 2);
        const adjNeighbors = new Int32Array(eCount * 2);
        const adjWrite = new Int32Array(adjOffsets);
        for (let e = 0; e < eCount; ++e) {
            const s = eSrcBuf[e];
            const t = eDstBuf[e];
            const ps = adjWrite[s]++;
            adjEdges[ps] = e;
            adjNeighbors[ps] = t;
            const pt = adjWrite[t]++;
            adjEdges[pt] = e;
            adjNeighbors[pt] = s;
        }
        root._edgeSrcBuf = eSrcBuf;
        root._edgeDstBuf = eDstBuf;
        root._edgeClusterBuf = eClustBuf;
        root._adjEdgeOffsets = adjOffsets;
        root._adjEdgeIndices = adjEdges;
        root._adjNeighborIndices = adjNeighbors;
        root.nodePositions = pos;
        root.resolvedEdges = resEdges;
        root.adjacencyMap = ({});
        if (!root._driftSinLut || root._driftSinLut.length !== 256) {
            const lut = new Float32Array(256);
            for (let k = 0; k < 256; ++k)
                lut[k] = Math.sin((k / 256.0) * Math.PI * 2.0);
            root._driftSinLut = lut;
        }
        const phX = new Float32Array(nLen);
        const phY = new Float32Array(nLen);
        const phZ = new Float32Array(nLen);
        const spd = new Float32Array(nLen);
        const amp = new Float32Array(nLen);
        for (let i = 0; i < nLen; ++i) {
            const cid = clusterIdBuf[i];
            const cidOff = cid >= 0 ? (cid * 1.13) : (i * 0.41);
            phX[i] = (cidOff + (i * 0.6180339887) * 6.283185) % 6.283185;
            phY[i] = (cidOff * 0.83 + (i * 0.3819660113 + 0.25) * 6.283185) % 6.283185;
            phZ[i] = (cidOff * 1.29 + (i * 0.7548776662 + 0.5) * 6.283185) % 6.283185;
            spd[i] = 0.14 + ((i * 37) % 100) * 0.0014;
            const isTag = Boolean(nodes[i]?.isTagNode);
            const deg = degBuf[i];
            amp[i] = (isTag || deg >= 10) ? 0.0065 : (deg >= 3 ? 0.009 : 0.012);
        }
        root._driftPhaseXBuf = phX;
        root._driftPhaseYBuf = phY;
        root._driftPhaseZBuf = phZ;
        root._driftSpeedBuf = spd;
        root._driftAmpBuf = amp;
        root._labelWidthCache = ({});
        root._labelWidthCacheCount = 0;
        if (root.hoveredIndex >= nLen)
            root.hoveredIndex = -1;
        if (root.draggedIndex >= nLen)
            root.draggedIndex = -1;
        if (root._focusedNodeIndex >= nLen)
            root._focusedNodeIndex = -1;
        root._recomputeFilterMask();
        root._refreshCurrentPathIndex();
        root._rebuildNodeColors();
        root._applyActiveLayout(false);
    }

    function _modeAdaptiveProfile(): var {
        const g = root._layoutGuides;
        const nLen = root.nodePositions.length;
        const eLen = root.resolvedEdges.length;
        if (g && g.density && g.density.nodeCount === Math.max(1, nLen))
            return g.density;
        return GraphLayouts.computeAdaptiveProfile(nLen, eLen);
    }

    function _viewportMetrics(): var {
        const customMode = root.multiModeEnabled && root.layoutMode !== "constellation";
        const isFewLocal = root.isLocal || (!customMode && root.nodePositions.length <= 8);
        const pad = isFewLocal ? (root.compact ? 28 : 34) : (customMode ? 20 : (root.compact ? 8 : 18));
        const availW = Math.max(40, graphCanvas.width - pad * 2);
        const availH = Math.max(40, graphCanvas.height - pad * 2);
        const geomDim = Math.sqrt(availW * availH);
        const minDataSpan = isFewLocal ? 0.56 : 0.22;
        const bMinX = customMode ? 0.04 : root.boundsMinX;
        const bMaxX = customMode ? 0.96 : root.boundsMaxX;
        const bMinY = customMode ? 0.04 : root.boundsMinY;
        const bMaxY = customMode ? 0.96 : root.boundsMaxY;
        const dataW = Math.max(minDataSpan, bMaxX - bMinX);
        const dataH = Math.max(minDataSpan, bMaxY - bMinY);
        const fitW = availW / dataW;
        const fitH = availH / dataH;
        let uniformFit = Math.min(fitW, fitH);
        if (isFewLocal) {
            const minCanvasDim = Math.max(80, Math.min(graphCanvas.width, graphCanvas.height));
            const maxAllowedPxSpan = minCanvasDim * (root.nodePositions.length <= 2 ? 0.36 : 0.44);
            const actualNormSpan = Math.max(0.18, root.rawSpanX, root.rawSpanY, root.maxRadiusFromCenter * 2.0);
            uniformFit = Math.min(uniformFit, maxAllowedPxSpan / actualNormSpan);
        }
        const squareAspect = isFewLocal || (customMode && root.layoutMode === "radial");
        const stretchAspect = customMode && root.layoutMode === "timeline";
        const spanX = squareAspect ? uniformFit : (stretchAspect ? fitW : (uniformFit * 0.74 + fitW * 0.26));
        const spanY = squareAspect ? uniformFit : (stretchAspect ? fitH : (uniformFit * 0.74 + fitH * 0.26));
        const dataCenterX = (isFewLocal || customMode) ? 0.5 : (bMinX + bMaxX) * 0.5;
        const dataCenterY = (isFewLocal || customMode) ? 0.5 : (bMinY + bMaxY) * 0.5;
        const originX = graphCanvas.width * 0.5 - dataCenterX * spanX;
        const originY = graphCanvas.height * 0.5 - dataCenterY * spanY;
        const refDim = root.compact ? 260.0 : 640.0;
        const nodeCount = Math.max(1, root.nodePositions.length);
        const densityFactor = (!root.isLocal && !customMode && nodeCount > 150)
            ? Math.max(0.54, Math.min(1.0, Math.pow(150.0 / nodeCount, 0.24)))
            : 1.0;
        const adaptive = customMode ? root._modeAdaptiveProfile() : null;
        const modeNodeMul = adaptive ? adaptive.nodeScaleMul : 1.0;
        const sizeScale = Math.max(0.52, Math.min(1.08, Math.sqrt(geomDim / refDim))) * densityFactor * modeNodeMul;
        const radius3D = Math.min(availW, availH) * ((customMode && root.layoutMode === "cortex") ? 0.45 : 0.48);
        return {
            "spanX": spanX,
            "spanY": spanY,
            "originX": originX,
            "originY": originY,
            "sizeScale": sizeScale,
            "modeAdaptive": adaptive,
            "cx": graphCanvas.width * 0.5,
            "cy": graphCanvas.height * 0.5,
            "radius3D": radius3D
        };
    }

    function _project3D(nx: real, ny: real, nz: real, m: var): var {
        const x0 = (nx - 0.5) * 2.0;
        const y0 = (ny - 0.5) * 2.0;
        const z0 = (nz - 0.5) * 2.0;
        const cyaw = Math.cos(root.rotYaw);
        const syaw = Math.sin(root.rotYaw);
        const cpitch = Math.cos(root.rotPitch);
        const spitch = Math.sin(root.rotPitch);
        const rx = x0 * cyaw - z0 * syaw;
        const rz1 = x0 * syaw + z0 * cyaw;
        const ry = y0 * cpitch - rz1 * spitch;
        const rz = y0 * spitch + rz1 * cpitch;
        const focal = 3.15;
        const persp = focal / Math.max(0.55, focal - rz);
        const sx = (m.cx + rx * m.radius3D * persp) * root.zoom + root.panX;
        const sy = (m.cy + ry * m.radius3D * persp) * root.zoom + root.panY;
        return { "x": sx, "y": sy, "scale": persp, "depth": rz };
    }

    function _screenPosForNode(idx: int, metricsOverride = null): var {
        if (idx < 0 || idx >= root.nodePositions.length)
            return { "x": 0, "y": 0 };
        const p = root.nodePositions[idx];
        const m = metricsOverride || root._viewportMetrics();
        if (root.is3D) {
            const x3 = (root._active3DXBuf && idx < root._active3DXBuf.length) ? root._active3DXBuf[idx]
                : ((root._norm3DXBuf && idx < root._norm3DXBuf.length) ? root._norm3DXBuf[idx] : p.x);
            const y3 = (root._active3DYBuf && idx < root._active3DYBuf.length) ? root._active3DYBuf[idx]
                : ((root._norm3DYBuf && idx < root._norm3DYBuf.length) ? root._norm3DYBuf[idx] : p.y);
            const z3 = (root._active3DZBuf && idx < root._active3DZBuf.length) ? root._active3DZBuf[idx]
                : ((root._norm3DZBuf && idx < root._norm3DZBuf.length) ? root._norm3DZBuf[idx] : (p.z ?? 0.5));
            const pr = root._project3D(x3, y3, z3, m);
            return { "x": pr.x, "y": pr.y, "scale": pr.scale, "depth": pr.depth };
        }
        const px2 = (root._active2DXBuf && idx < root._active2DXBuf.length) ? root._active2DXBuf[idx] : p.x;
        const py2 = (root._active2DYBuf && idx < root._active2DYBuf.length) ? root._active2DYBuf[idx] : p.y;
        const baseX = m.originX + px2 * m.spanX;
        const baseY = m.originY + py2 * m.spanY;
        return {
            "x": baseX * root.zoom + root.panX,
            "y": baseY * root.zoom + root.panY,
            "scale": 1.0,
            "depth": 0.0
        };
    }

    function _normalizedFromScreen(sx: real, sy: real): var {
        const m = root._viewportMetrics();
        const baseX = (sx - root.panX) / Math.max(0.1, root.zoom);
        const baseY = (sy - root.panY) / Math.max(0.1, root.zoom);
        return {
            "x": Math.max(0.02, Math.min(0.98, (baseX - m.originX) / Math.max(1.0, m.spanX))),
            "y": Math.max(0.02, Math.min(0.98, (baseY - m.originY) / Math.max(1.0, m.spanY))),
            "z": 0.5
        };
    }

    function _nodeRadius(n: var, a1 = undefined, a2 = undefined, a3 = undefined, a4 = undefined): real {
        const s = (typeof a1 === "number")
            ? a1
            : ((typeof a4 === "number") ? a4 : root._viewportMetrics().sizeScale);
        if (root.isLocal) {
            if (n.hop === 0) return (root.compact ? 3.8 : 5.0) * s;
            if (n.hop === 1) return (root.compact ? 2.5 : 3.3) * s;
            return (root.compact ? 1.8 : 2.4) * s;
        }
        const isTag = Boolean(n?.isTagNode);
        const deg = Number(n.degree ?? 0);
        const isCur = root.currentPath.length > 0 && n.relPath === root.currentPath;
        if (root.compact) {
            if (isCur) return 1.65 * s;
            if (isTag) return Math.min(1.85, 1.15 + Math.log(deg + 1) * 0.14) * s;
            if (deg >= 14) return Math.min(1.65, 1.05 + Math.log(deg + 1) * 0.12) * s;
            if (deg >= 5) return 0.95 * s;
            if (deg >= 2) return 0.78 * s;
            if (deg === 1) return 0.66 * s;
            return 0.56 * s;
        }
        if (isCur) return 2.30 * s;
        if (isTag) return Math.min(2.55, 1.55 + Math.log(deg + 1) * 0.18) * s;
        if (deg >= 14) return Math.min(2.25, 1.35 + Math.log(deg + 1) * 0.16) * s;
        if (deg >= 5) return 1.22 * s;
        if (deg >= 2) return 0.98 * s;
        if (deg === 1) return 0.82 * s;
        return 0.68 * s;
    }

    function findNodeAtScreen(sx: real, sy: real): int {
        const g = root.graphData;
        if (!g || !Array.isArray(g.nodes) || root.nodePositions.length !== g.nodes.length)
            return -1;
        const nodes = g.nodes;
        const nLen = nodes.length;
        const m = root._viewportMetrics();
        const zoomFactor = root._zoomRadiusScale(root.zoom);
        const hitSlack = root.compact ? 5.5 : 8.5;
        const scaleMul = m.sizeScale * zoomFactor;
        const maxHitR = 5.5 * scaleMul + hitSlack;
        const mulX = m.spanX * root.zoom;
        const addX = m.originX * root.zoom + root.panX;
        const mulY = m.spanY * root.zoom;
        const addY = m.originY * root.zoom + root.panY;
        const nxBuf = root._active2DXBuf || root._normXBuf;
        const nyBuf = root._active2DYBuf || root._normYBuf;
        const nx3Buf = root._active3DXBuf || root._norm3DXBuf;
        const ny3Buf = root._active3DYBuf || root._norm3DYBuf;
        const nz3Buf = root._active3DZBuf || root._norm3DZBuf;
        const baseRadBuf = root._baseRadBuf;
        const hasTyped = Boolean(nxBuf && nyBuf && baseRadBuf && nxBuf.length >= nLen && baseRadBuf.length >= nLen);
        const has3DBuf = Boolean(nx3Buf && ny3Buf && nz3Buf && nx3Buf.length >= nLen);
        const curNodeIdx = root._currentPathNodeIndex;
        const hasCurNode = !root.isLocal && curNodeIdx >= 0;
        const curBaseR = root.compact ? 1.65 : 2.30;
        const mode3D = root.is3D;
        const sxBuf = root._screenXBuf;
        const syBuf = root._screenYBuf;
        const scBuf = root._screenScaleBuf;
        const zdBuf = root._screenDepthBuf;
        const use3DCache = mode3D && root._projCacheValid && !root._morphActive
            && root._cachedProjLayoutMode === root.layoutMode
            && sxBuf && syBuf && scBuf && zdBuf && sxBuf.length >= nLen
            && root._cachedProjDataRef === root.graphData
            && root._cachedProjNLen === nLen
            && root._cachedProjW === graphCanvas.width
            && root._cachedProjH === graphCanvas.height
            && root._cachedProjYaw === root.rotYaw
            && root._cachedProjPitch === root.rotPitch
            && root._cachedProjZoom === root.zoom
            && root._cachedProjPanX === root.panX
            && root._cachedProjPanY === root.panY
            && root._cachedProjDriftTime === root._driftTime
            && root._cachedProjMotionMode === root.noteMotionMode
            && root._cachedProjMotionCid === root._activeMotionClusterId;
        const use2DCache = !mode3D && root._projCacheValid && !root._morphActive
            && root._cachedProjLayoutMode === root.layoutMode
            && sxBuf && syBuf && sxBuf.length >= nLen
            && root._cachedProjDataRef === root.graphData
            && root._cachedProjNLen === nLen
            && root._cachedProjW === graphCanvas.width
            && root._cachedProjH === graphCanvas.height
            && root._cachedProjZoom === root.zoom
            && root._cachedProjPanX === root.panX
            && root._cachedProjPanY === root.panY
            && root._cachedProjDriftTime === root._driftTime
            && root._cachedProjMotionMode === root.noteMotionMode
            && root._cachedProjMotionCid === root._activeMotionClusterId;

        let bestIdx = -1;
        let bestScore = 9999999;
        const visMask = root._nodeVisibleBuf;
        for (let i = nLen - 1; i >= 0; --i) {
            if (visMask && i < visMask.length && visMask[i] === 0)
                continue;
            let px, py, depthScale = 1.0, depthVal = 0.0;
            if (mode3D) {
                if (use3DCache) {
                    px = sxBuf[i];
                    py = syBuf[i];
                    depthScale = scBuf[i];
                    depthVal = zdBuf[i];
                } else {
                    const pr = root._project3D(
                        has3DBuf ? nx3Buf[i] : root.nodePositions[i].x,
                        has3DBuf ? ny3Buf[i] : root.nodePositions[i].y,
                        has3DBuf ? nz3Buf[i] : (root.nodePositions[i].z ?? 0.5),
                        m
                    );
                    px = pr.x; py = pr.y; depthScale = pr.scale; depthVal = pr.depth;
                }
            } else if (use2DCache) {
                px = sxBuf[i];
                py = syBuf[i];
            } else {
                px = hasTyped ? (nxBuf[i] * mulX + addX) : ((m.originX + root.nodePositions[i].x * m.spanX) * root.zoom + root.panX);
                py = hasTyped ? (nyBuf[i] * mulY + addY) : ((m.originY + root.nodePositions[i].y * m.spanY) * root.zoom + root.panY);
            }
            const dx = px - sx;
            if (dx > maxHitR * depthScale || dx < -maxHitR * depthScale)
                continue;
            const dy = py - sy;
            if (dy > maxHitR * depthScale || dy < -maxHitR * depthScale)
                continue;
            const baseR = hasTyped
                ? ((hasCurNode && i === curNodeIdx) ? curBaseR : baseRadBuf[i])
                : root._nodeRadius(nodes[i], 1.0);
            const r = baseR * scaleMul * depthScale + hitSlack;
            const d2 = dx * dx + dy * dy;
            // In 3D mode, prefer closer-to-camera nodes when overlapping
            const score = mode3D ? (d2 - depthVal * 28.0) : d2;
            if (d2 <= r * r && score < bestScore) {
                bestScore = score;
                bestIdx = i;
            }
        }
        return bestIdx;
    }

    readonly property bool hostOpen: Boolean(root.workspace?.nexus?.isOpen ?? true)
    readonly property bool hostSettled: root.workspace ? Boolean(root.workspace.transitionSettled) : true
    readonly property bool hostSurfaceActive: Boolean(root.workspace ? root.workspace.surfaceActive : true)
    readonly property bool canRepaintTheme: root.visible && root.hostOpen && root.hostSurfaceActive && root.hostSettled
    // Estimate the un-clamped screen radius (in logical px) of traveling pulse dots at
    // current viewport size, node density, and zoom. Below ~0.72px the pulse is sub-pixel /
    // imperceptible to the human eye, so we hide electricCanvas and pause its timer completely.
    readonly property real _estimatedElectricDotRadius: {
        const minDim = Math.min(root.width, root.height);
        if (minDim < 110)
            return 0.0;
        const pad = (root.isLocal || root.nodePositions.length <= 8)
            ? (root.compact ? 28 : 34)
            : (root.compact ? 8 : 18);
        const availW = Math.max(40, root.width - pad * 2);
        const availH = Math.max(40, root.height - pad * 2);
        const geomDim = Math.sqrt(availW * availH);
        const refDim = root.compact ? 260.0 : 640.0;
        const nLen = Math.max(1, root.nodePositions.length);
        const densityFactor = (!root.isLocal && nLen > 150)
            ? Math.max(0.54, Math.min(1.0, Math.pow(150.0 / nLen, 0.24)))
            : 1.0;
        const sizeScale = Math.max(0.52, Math.min(1.08, Math.sqrt(geomDim / refDim))) * densityFactor;
        const typicalBaseR = root.isLocal
            ? (root.compact ? 2.5 : 3.3)
            : (root.compact ? 0.95 : 1.35);
        return typicalBaseR * sizeScale * root._zoomRadiusScale(root.zoom) * 0.44;
    }
    readonly property bool electricPerceptible: {
        const minDim = Math.min(root.width, root.height);
        if (minDim < 110)
            return false;
        const nLen = root.nodePositions.length;
        if (root.isLocal)
            return root.zoom >= 0.65 && root._estimatedElectricDotRadius >= 0.65;
        // Dense vault graph zoomed far out or shrunk into compact card: hide imperceptible dots
        if (nLen > 40 && root.zoom < 0.82)
            return false;
        if (root.compact && nLen > 50)
            return root.zoom >= 1.85 || (root.hoveredIndex >= 0 && root.zoom >= 1.35);
        if (nLen > 80 && root._estimatedElectricDotRadius < 0.55)
            return false;
        return root._estimatedElectricDotRadius >= 0.50;
    }
    readonly property bool electricCurrentActive: root.electricCurrentEnabled
        && root.electricPerceptible
        && root.canRepaintTheme
        && !root._zoomInteracting
        && !root._panInteracting
        && !root._zoomGlideActive
        && root.resolvedEdges.length > 0
        && root.width > 10 && root.height > 10
        && !(root.is3D && root._interacting3D)
        && !(Config.options?.performance?.reduceAnimations ?? false)
        && !(Config.options?.appearance?.reduceAnimations ?? false)
        && !(GlobalStates?.wallpaperSelectorOpen ?? false)
        && !(GlobalStates?.screenLocked ?? false)
        && !(GlobalStates?.regionSelectorOpen ?? false)
        && !(GlobalStates?.annotationEditorOpen ?? false)
    onElectricCurrentActiveChanged: {
        if (!root.electricCurrentActive) {
            root.lastElectricArcCount = 0;
        } else {
            root._electricHasVisibleEdges = true;
            electricCanvas.requestPaint();
        }
    }

    function _triggerThemeRepaint(): void {
        if (!root.canRepaintTheme) {
            deferredThemeRepaintTimer.stop();
            return;
        }
        root._rebuildNodeColors();
        root.requestPaint();
        deferredThemeRepaintTimer.restart();
    }

    function _flushPendingPaintOnResume(): void {
        if (!root.canRepaintTheme) {
            deferredThemeRepaintTimer.stop();
            staggerPaintTimer.stop();
            return;
        }
        if (root._morphActive && root._morphElapsed >= Math.max(0.12, root._morphDuration)) {
            root._finishLayoutMorphImmediately();
            root.requestPaint();
        }
        const nLen = root.graphData?.nodes?.length ?? 0;
        if (root.resolvedNodeColors.length !== nLen || root._colorsThemeSig !== root.themeSignature) {
            root._rebuildNodeColors();
        }
        if (root._paintPending || root.lastPaintedThemeSignature !== root.themeSignature) {
            root.requestPaint();
        }
    }

    Timer {
        id: deferredThemeRepaintTimer
        interval: 24
        repeat: false
        onTriggered: {
            if (!root.canRepaintTheme)
                return;
            if (root._colorsThemeSig !== root.themeSignature)
                root._rebuildNodeColors();
            root.requestPaint();
        }
    }

    // Calm EQ-DSP electric pulse driver (ONLY runs when pulses are human-eye perceptible and
    // at least one edge is large enough to show a dot; automatically sleeps at 0% CPU otherwise).
    Timer {
        id: electricAnimTimer
        interval: root.isPowerSaving ? 80 : 42
        repeat: true
        running: root.electricCurrentActive && root._electricHasVisibleEdges
        onTriggered: {
            if (!root.electricCurrentActive || !root._electricHasVisibleEdges)
                return;
            root._electricPhase = (root._electricPhase + (root.isPowerSaving ? 0.068 : 0.042)) % 1000.0;
            electricCanvas.requestPaint();
        }
    }

    onGraphDataChanged: {
        root._syncPositionsFromData();
        root.requestPaint();
    }
    onCurrentPathChanged: {
        root._refreshCurrentPathIndex();
        root.requestPaint();
    }
    onNoteMotionModeChanged: {
        root._projCacheValid = false;
        root.requestPaint();
    }
    on_ActiveMotionClusterIdChanged: if (root.noteMotionMode === 1) {
        root.scheduleMotionPaint();
    }
    on_FocusedNodeIndexChanged: if (root.noteMotionMode === 1) {
        root.scheduleMotionPaint();
    }
    onVisibleChanged: {
        if (visible && root.default3DOnOpen && root.allow3D && root.activeModeSupports3D) {
            root.renderMode = "3d";
            root.autoRotate3D = !root._reduceAnimations;
            root._velYaw = 0.0;
            root._velPitch = 0.0;
            root._projCacheValid = false;
            root.requestPaint();
        } else if (visible && !root.activeModeSupports3D && root.renderMode !== "2d") {
            root.renderMode = "2d";
            root.autoRotate3D = false;
            root._projCacheValid = false;
            root.requestPaint();
        }
    }
    onRenderModeChanged: root.requestPaint()
    onThemeSignatureChanged: {
        const _sig = root.themeSignature;
        root._triggerThemeRepaint();
    }
    function _haltActiveMotionTimers(): void {
        _interact3DSettleTimer.stop();
        _zoomSettleTimer.stop();
        _panSettleTimer.stop();
        _coalescePaintFrame.running = false;
        deferredThemeRepaintTimer.stop();
        staggerPaintTimer.stop();
        // Never call .stop() or set .running=false on bindings-driven animations/timers
        // (_layoutMorphAnim, electricAnimTimer) so QML's declarative running: binding stays intact.
        root._finishLayoutMorphImmediately();
        root._interacting3D = false;
        root._zoomInteracting = false;
        root._panInteracting = false;
        root._cancelZoomGlide();
        root._velYaw = 0.0;
        root._velPitch = 0.0;
    }

    onFilterQueryChanged: {
        if (graphSearchInput.text !== root.filterQuery)
            graphSearchInput.text = root.filterQuery;
        root._recomputeFilterMask();
        root.requestPaint();
    }
    onFilterFolderChanged: {
        if (graphFolderInput.text !== root.filterFolder)
            graphFolderInput.text = root.filterFolder;
        root._recomputeFilterMask();
        root.requestPaint();
    }
    onFilterTagChanged: {
        if (graphTagInput.text !== root.filterTag)
            graphTagInput.text = root.filterTag;
        root._recomputeFilterMask();
        root.requestPaint();
    }
    onHideOrphansChanged: { root._recomputeFilterMask(); root.requestPaint(); }
    onHideTagNodesChanged: { root._recomputeFilterMask(); root.requestPaint(); }
    onLocalMaxHopChanged: { root._recomputeFilterMask(); root.requestPaint(); }
    onColorByModeChanged: {
        root._rebuildNodeColors();
        if (root.multiModeEnabled && root.layoutMode === "radial")
            root._applyActiveLayout(true);
        root.requestPaint();
    }
    onAllow3DChanged: {
        if (!root.allow3D && root.layoutMode !== "constellation")
            root.setLayoutMode("constellation");
    }

    function _drawModeSpatialGuides(ctx, width, height, m, acc, mode3D, cyaw, syaw, cpitch, spitch, focal3D) {
        const proj = (nx, ny, nz) => {
            if (mode3D) {
                const x0 = (nx - 0.5) * 2.0;
                const y0 = (ny - 0.5) * 2.0;
                const z0 = (nz - 0.5) * 2.0;
                const rx = x0 * cyaw - z0 * syaw;
                const rz1 = x0 * syaw + z0 * cyaw;
                const ry = y0 * cpitch - rz1 * spitch;
                const rz = y0 * spitch + rz1 * cpitch;
                const persp = focal3D / Math.max(0.55, focal3D - rz);
                return {
                    "x": (m.cx + rx * m.radius3D * persp) * root.zoom + root.panX,
                    "y": (m.cy + ry * m.radius3D * persp) * root.zoom + root.panY,
                    "scale": persp,
                    "depth": rz
                };
            }
            return {
                "x": (m.originX + nx * m.spanX) * root.zoom + root.panX,
                "y": (m.originY + ny * m.spanY) * root.zoom + root.panY,
                "scale": 1.0,
                "depth": 0.0
            };
        };

        const mode = root.multiModeEnabled ? root.layoutMode : "constellation";
        if (mode === "constellation") {
            if (!mode3D)
                return;
            const gr = m.radius3D * 0.96 * root.zoom;
            if (gr > 18 && gr < Math.max(width, height) * 4 && root.zoom < 2.2 && !(root._interacting3D && root.isPowerSaving)) {
                if (!root._trigCos64 || !root._trigSin64) {
                    const c64 = new Float32Array(65);
                    const s64 = new Float32Array(65);
                    for (let s = 0; s <= 64; ++s) {
                        const a = (s / 64) * Math.PI * 2;
                        c64[s] = Math.cos(a) * 0.94;
                        s64[s] = Math.sin(a) * 0.94;
                    }
                    root._trigCos64 = c64;
                    root._trigSin64 = s64;
                }
                const tCos = root._trigCos64;
                const tSin = root._trigSin64;
                const ringFade = Math.max(0.0, Math.min(1.0, (2.2 - root.zoom) / 1.2));
                for (let half = 0; half < 2; ++half) {
                    ctx.strokeStyle = half === 0
                        ? Qt.rgba(acc.r, acc.g, acc.b, 0.045 * ringFade)
                        : Qt.rgba(acc.r, acc.g, acc.b, 0.11 * ringFade);
                    ctx.lineWidth = half === 0 ? 0.65 : 0.9;
                    ctx.beginPath();
                    let penDown = false;
                    for (let s = 0; s <= 64; ++s) {
                        const px0 = tCos[s];
                        const pz0 = tSin[s];
                        const rrx = px0 * cyaw - pz0 * syaw;
                        const rrz1 = px0 * syaw + pz0 * cyaw;
                        const rry = -rrz1 * spitch;
                        const rrz = rrz1 * cpitch;
                        const isFront = rrz >= 0;
                        if ((half === 0 && isFront) || (half === 1 && !isFront)) {
                            penDown = false;
                            continue;
                        }
                        const rp = focal3D / Math.max(0.55, focal3D - rrz);
                        const rsx = (m.cx + rrx * m.radius3D * rp) * root.zoom + root.panX;
                        const rsy = (m.cy + rry * m.radius3D * rp) * root.zoom + root.panY;
                        if (!penDown) {
                            ctx.moveTo(rsx, rsy);
                            penDown = true;
                        } else {
                            ctx.lineTo(rsx, rsy);
                        }
                    }
                    ctx.stroke();
                }
            }
            return;
        }

        if (root._ultraFast3DPass)
            return;

        const guides = root._layoutGuides;
        root._lastGuidePillBoxes = [];
        if (!guides)
            return;
        const adaptive = guides.density ?? m.modeAdaptive ?? root._modeAdaptiveProfile();
        const gBoost = Number(adaptive?.guideAlphaMul ?? 1.0);
        const maxPills = Number(adaptive?.maxGuidePills ?? 10);
        const placedBoxes = [];
        const roundedRectPath = (rx, ry, rw, rh, rad) => {
            const rr = Math.min(rad, rw * 0.5, rh * 0.5);
            ctx.beginPath();
            ctx.moveTo(rx + rr, ry);
            ctx.lineTo(rx + rw - rr, ry);
            ctx.quadraticCurveTo(rx + rw, ry, rx + rw, ry + rr);
            ctx.lineTo(rx + rw, ry + rh - rr);
            ctx.quadraticCurveTo(rx + rw, ry + rh, rx + rw - rr, ry + rh);
            ctx.lineTo(rx + rr, ry + rh);
            ctx.quadraticCurveTo(rx, ry + rh, rx, ry + rh - rr);
            ctx.lineTo(rx, ry + rr);
            ctx.quadraticCurveTo(rx, ry, rx + rr, ry);
            ctx.closePath();
        };
        const drawPill = (label, sx, sy, col, alpha, alignMode = "center", withDot = true) => {
            if (sx < -60 || sx > width + 60 || sy < 24 || sy > height - 28)
                return null;
            ctx.font = "bold 10px sans-serif";
            const tw = ctx.measureText(label).width;
            const dotPad = withDot ? 10 : 0;
            const pw = tw + 14 + dotPad;
            const ph = 18;
            let bx0;
            if (alignMode === "right")
                bx0 = sx - pw;
            else if (alignMode === "left")
                bx0 = sx;
            else
                bx0 = sx - pw * 0.5;
            bx0 = Math.max(8, Math.min(width - pw - 8, bx0));
            const topSafe = 58;
            const botSafe = height - 48 - ph;
            const baseBy0 = Math.max(topSafe, Math.min(botSafe, sy - ph * 0.5));
            const tryOffsets = [0, -21, 21, -42, 42, -63, 63];
            let chosenY = -1;
            for (let oi = 0; oi < tryOffsets.length; ++oi) {
                const candY = Math.max(topSafe, Math.min(botSafe, baseBy0 + tryOffsets[oi]));
                const bx1 = bx0 + pw;
                const by1 = candY + ph;
                let hit = false;
                for (let b = 0; b < placedBoxes.length; ++b) {
                    const pb = placedBoxes[b];
                    if (!(bx1 + 3 < pb.x0 || bx0 - 3 > pb.x1 || by1 + 2 < pb.y0 || candY - 2 > pb.y1)) {
                        hit = true;
                        break;
                    }
                }
                if (!hit) {
                    chosenY = candY;
                    break;
                }
            }
            if (chosenY < 0)
                return null;
            const by0 = chosenY;
            const bx1 = bx0 + pw;
            const by1 = by0 + ph;
            placedBoxes.push({ "x0": bx0, "y0": by0, "x1": bx1, "y1": by1 });
            roundedRectPath(bx0, by0, pw, ph, 6);
            ctx.fillStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.92 * alpha);
            ctx.fill();
            ctx.lineWidth = 1.05;
            ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.50 * alpha);
            ctx.stroke();
            if (withDot) {
                ctx.beginPath();
                ctx.arc(bx0 + 9, by0 + ph * 0.5, 3.2, 0, Math.PI * 2);
                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.96 * alpha);
                ctx.fill();
            }
            ctx.fillStyle = Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.96 * alpha);
            ctx.fillText(label, bx0 + 7 + dotPad, by0 + 12.5);
            return { "x0": bx0, "y0": by0, "x1": bx1, "y1": by1, "cx": bx0 + pw * 0.5, "cy": by0 + ph * 0.5 };
        };

        ctx.save();
        if (guides.kind === "cortex") {
            // Strictly 3D parametric holographic brain shell with per-segment depth shading
            const hemi3 = guides.hemi3D ?? [];
            const brainC = proj(0.5, 0.5, 0.5);
            const hullPts = [];
            let hullMinX = brainC.x - 56.0;
            let hullMaxX = brainC.x + 56.0;
            const recordHullPt = (px, py) => {
                hullPts.push([px, py]);
                if (px < hullMinX)
                    hullMinX = px;
                if (px > hullMaxX)
                    hullMaxX = px;
            };
            const wantCortexPills = (root.zoom >= 0.75 && !root._interacting3D);
            const drawDepthCurve3D = (pts, frontAlpha, backAlpha, lw, closeLoop = false, fillAlpha = 0.0, collectHull = false) => {
                if (!pts || pts.length < 2)
                    return;
                const projected = new Array(pts.length);
                for (let k = 0; k < pts.length; ++k) {
                    const pr = proj(pts[k][0], pts[k][1], pts[k][2]);
                    projected[k] = pr;
                    if (collectHull)
                        recordHullPt(pr.x, pr.y);
                }

                if (fillAlpha > 0.0 && closeLoop && projected.length >= 3) {
                    ctx.beginPath();
                    ctx.moveTo(projected[0].x, projected[0].y);
                    for (let k = 1; k < projected.length; ++k)
                        ctx.lineTo(projected[k].x, projected[k].y);
                    ctx.closePath();
                    ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.09, fillAlpha * gBoost));
                    ctx.fill();
                }

                // Back-half pass (receded depth) then front-half pass (crisp luminous rim)
                for (let pass = 0; pass < 2; ++pass) {
                    const wantFront = (pass === 1);
                    ctx.lineWidth = wantFront ? lw : (lw * 0.72);
                    const aVal = Math.min(0.58, (wantFront ? frontAlpha : backAlpha) * gBoost);
                    ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, aVal);
                    ctx.beginPath();
                    let segs = 0;
                    const lim = closeLoop ? projected.length : (projected.length - 1);
                    for (let k = 0; k < lim; ++k) {
                        const a = projected[k];
                        const b = projected[(k + 1) % projected.length];
                        const midD = (a.depth + b.depth) * 0.5;
                        if ((midD >= -0.02) !== wantFront)
                            continue;
                        ctx.moveTo(a.x, a.y);
                        ctx.lineTo(b.x, b.y);
                        segs += 1;
                    }
                    if (segs > 0)
                        ctx.stroke();
                }
            };

            for (let hi = 0; hi < hemi3.length; ++hi) {
                const h3 = hemi3[hi];
                // Clean translucent organic cortical silhouette fill + crisp outer cranial rim
                drawDepthCurve3D(h3.equator, 0.28, 0.08, 1.22, true, 0.048, wantCortexPills);
                const mers = h3.meridians ?? (h3.sagittal ? [h3.sagittal] : []);
                for (let mi = 0; mi < mers.length; ++mi)
                    drawDepthCurve3D(mers[mi], mi === 0 ? 0.20 : 0.16, mi === 0 ? 0.07 : 0.05, mi === 0 ? 0.95 : 0.78, false, 0.0, wantCortexPills);
                const sulciList = h3.sulci ?? [];
                for (let si2 = 0; si2 < sulciList.length; ++si2)
                    drawDepthCurve3D(sulciList[si2], si2 === 0 ? 0.24 : 0.14, si2 === 0 ? 0.08 : 0.04, si2 === 0 ? 0.96 : 0.68, false, 0.0, false);
                const cr = h3.coronals ?? [];
                for (let ci = 0; ci < cr.length; ++ci)
                    drawDepthCurve3D(cr[ci], 0.14, 0.045, 0.72, true, 0.0, wantCortexPills);
            }
            const cereb = guides.cerebellum ?? [];
            for (let cbi = 0; cbi < cereb.length; ++cbi) {
                const cb = cereb[cbi];
                if (cb.contour)
                    drawDepthCurve3D(cb.contour, 0.22, 0.07, 0.96, true, 0.036, wantCortexPills);
                const folia = cb.folia ?? [];
                for (let fk = 0; fk < folia.length; ++fk)
                    drawDepthCurve3D(folia[fk], 0.13, 0.04, 0.62, false, 0.0, false);
            }
            if (guides.callosum && guides.callosum.length >= 2) {
                ctx.setLineDash([4, 3]);
                drawDepthCurve3D(guides.callosum, 0.28, 0.11, 1.02, false, 0.0, false);
                ctx.setLineDash([]);
            }
            if (guides.brainstem && guides.brainstem.length >= 2) {
                ctx.setLineDash([3, 3]);
                drawDepthCurve3D(guides.brainstem, 0.24, 0.09, 0.92, false, 0.0, false);
                ctx.setLineDash([]);
            }
            // Longitudinal fissure midline & hemisphere pole badges (L / R)
            ctx.setLineDash([4, 4]);
            ctx.lineWidth = 0.85;
            ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.28, 0.18 * gBoost));
            const midA3 = proj(0.5, 0.34, 0.08);
            const midB3 = proj(0.5, 0.40, 0.92);
            ctx.beginPath();
            ctx.moveTo(midA3.x, midA3.y);
            ctx.lineTo(midB3.x, midB3.y);
            ctx.stroke();
            ctx.setLineDash([]);

            const poleL = proj(0.37, 0.18, 0.48);
            const poleR = proj(0.63, 0.18, 0.48);
            ctx.font = "bold 10px sans-serif";
            ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.66);
            ctx.fillText("L", poleL.x - 3, poleL.y);
            ctx.fillText("R", poleR.x - 3, poleR.y);

            if (wantCortexPills) {
                const lobes = guides.lobes ?? [];
                const lobeLim = Math.min(maxPills, lobes.length);
                if (lobeLim > 0) {
                    const sX = root._screenXBuf;
                    const sY = root._screenYBuf;
                    const visMask = root._nodeVisibleBuf;
                    if (!(root.autoRotate3D && root.nodePositions.length > 350) && sX && sY && sX.length === sY.length) {
                        const step = sX.length > 400 ? Math.ceil(sX.length / 400) : 1;
                        for (let ni = 0; ni < sX.length; ni += step) {
                            if (visMask && ni < visMask.length && visMask[ni] === 0)
                                continue;
                            recordHullPt(sX[ni], sY[ni]);
                        }
                    }
                    const bandExtentAtY = (targetY, isRight) => {
                        let ext = isRight ? (brainC.x + 48.0) : (brainC.x - 48.0);
                        const bandH = 32.0;
                        let hits = 0;
                        for (let k = 0; k < hullPts.length; ++k) {
                            if (Math.abs(hullPts[k][1] - targetY) > bandH)
                                continue;
                            hits += 1;
                            if (isRight) {
                                if (hullPts[k][0] > ext)
                                    ext = hullPts[k][0];
                            } else {
                                if (hullPts[k][0] < ext)
                                    ext = hullPts[k][0];
                            }
                        }
                        if (hits < 2)
                            ext = isRight ? Math.max(ext, brainC.x + (hullMaxX - brainC.x) * 0.72) : Math.min(ext, brainC.x - (brainC.x - hullMinX) * 0.72);
                        return ext;
                    };

                    // Project each lobe anchor, pre-measure pill width & assign Left vs Right side cleanly
                    const compactCortex = width < 620;
                    const padX = compactCortex ? 10.0 : 18.0;
                    const topSafeY = 66.0;
                    const botSafeY = Math.max(topSafeY + 24.0, height - 60.0);
                    ctx.font = "bold 10px sans-serif";
                    const leftArc = [];
                    const rightArc = [];
                    for (let li = 0; li < lobeLim; ++li) {
                        const lb = lobes[li];
                        const pt = proj(lb.x3, lb.y3, lb.z3);
                        const textLabel = `${lb.label} · ${lb.count}`;
                        const pw = ctx.measureText(textLabel).width + 24.0;
                        let sideSign = (pt.x >= brainC.x) ? 1 : -1;
                        if (Math.abs(pt.x - brainC.x) < 18.0) {
                            const farPt = proj(
                                0.5 + (lb.x3 - 0.5) * 1.85 + lb.side * 0.26,
                                0.5 + (lb.y3 - 0.5) * 1.85,
                                0.5 + (lb.z3 - 0.5) * 1.45
                            );
                            sideSign = (farPt.x >= brainC.x) ? 1 : -1;
                        }
                        const entry = { "lb": lb, "pt": pt, "label": textLabel, "pw": pw, "sideSign": sideSign, "targetY": pt.y };
                        if (sideSign < 0)
                            leftArc.push(entry);
                        else
                            rightArc.push(entry);
                    }

                    // Sort strictly top->bottom by projected screen Y (mathematically guarantees ZERO X-crossing leaders!)
                    // and de-clump target Y gently while keeping each pill near its cortical anchor elevation.
                    const layoutSideY = (arr) => {
                        if (arr.length === 0)
                            return;
                        arr.sort((a, b) => a.pt.y - b.pt.y);
                        const nS = arr.length;
                        const spanY = Math.max(24.0, botSafeY - topSafeY);
                        const minGap = nS > 1 ? Math.min(30.0, Math.max(21.0, spanY / Math.max(1, nS))) : 0.0;
                        const ys = new Array(nS);
                        for (let i = 0; i < nS; ++i)
                            ys[i] = Math.max(topSafeY, Math.min(botSafeY, arr[i].pt.y));
                        // Forward push (top->bottom) then backward pull (bottom->top) for exact monotone clearance
                        for (let i = 1; i < nS; ++i) {
                            if (ys[i] < ys[i - 1] + minGap)
                                ys[i] = ys[i - 1] + minGap;
                        }
                        if (ys[nS - 1] > botSafeY) {
                            ys[nS - 1] = botSafeY;
                            for (let i = nS - 2; i >= 0; --i) {
                                if (ys[i] > ys[i + 1] - minGap)
                                    ys[i] = ys[i + 1] - minGap;
                            }
                        }
                        if (ys[0] < topSafeY) {
                            ys[0] = topSafeY;
                            for (let i = 1; i < nS; ++i) {
                                if (ys[i] < ys[i - 1] + minGap)
                                    ys[i] = ys[i - 1] + minGap;
                            }
                        }
                        for (let i = 0; i < nS; ++i)
                            arr[i].targetY = Math.max(topSafeY, Math.min(botSafeY, ys[i]));
                    };
                    layoutSideY(leftArc);
                    layoutSideY(rightArc);

                    const orderedLobes = leftArc.concat(rightArc);
                    for (let li = 0; li < orderedLobes.length; ++li) {
                        const item = orderedLobes[li];
                        const lb = item.lb;
                        const pt = item.pt;
                        const isRight = item.sideSign > 0;
                        const align = isRight ? "left" : "right";
                        const py = item.targetY;
                        const edgeX = bandExtentAtY(py, isRight);
                        // Place outside exact horizontal hull edge using TRUE measured pill width pw
                        const px = isRight
                            ? Math.min(width - item.pw - 8.0, Math.max(brainC.x + 28.0, edgeX + padX))
                            : Math.max(item.pw + 8.0, Math.min(brainC.x - 28.0, edgeX - padX));
                        const col = lb.colorIdx >= 0 ? root._autoThemedClusterColor(lb.colorIdx) : acc;
                        const alphaL = pt.depth < -0.45 ? 0.84 : 0.96;
                        const box = drawPill(item.label, px, py, col, alphaL, align, true);
                        if (box) {
                            ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.42 * alphaL);
                            ctx.lineWidth = 1.0;
                            ctx.beginPath();
                            // Pick the pill side facing the anchor so zoomed-in leaders NEVER cut through the pill box
                            if (pt.x < box.x0 - 4.0) {
                                ctx.moveTo(box.x0, box.cy);
                                ctx.lineTo(Math.max(pt.x, box.x0 - 8.0), box.cy);
                                ctx.lineTo(pt.x, pt.y);
                            } else if (pt.x > box.x1 + 4.0) {
                                ctx.moveTo(box.x1, box.cy);
                                ctx.lineTo(Math.min(pt.x, box.x1 + 8.0), box.cy);
                                ctx.lineTo(pt.x, pt.y);
                            } else {
                                const edgeY = pt.y < box.cy ? box.y0 : box.y1;
                                ctx.moveTo(Math.max(box.x0 + 8.0, Math.min(box.x1 - 8.0, pt.x)), edgeY);
                                ctx.lineTo(pt.x, pt.y);
                            }
                            ctx.stroke();
                            ctx.beginPath();
                            ctx.arc(pt.x, pt.y, 2.3, 0, Math.PI * 2);
                            ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.78 * alphaL);
                            ctx.fill();
                        }
                    }
                }
            }
        } else if (guides.kind === "radial") {
            // Strictly 2D high-clarity adaptive Knowledge Wheel
            const ringMeta = guides.ringMeta ?? [
                { "r": 0.28, "label": "Core" },
                { "r": 0.56, "label": "Links" },
                { "r": 0.84, "label": "Notes" }
            ];
            const maxW = Number(guides.maxWheelR ?? 0.35);
            const centerYNorm = Number(guides.centerY ?? 0.515);
            const sectors = guides.sectors ?? [];
            const c = proj(0.5, centerYNorm, 0.5);
            const pxMax = maxW * Math.min(m.spanX, m.spanY) * root.zoom;

            // 1. Crisp colored sector wedges & outer arc accents
            for (let si = 0; si < sectors.length; ++si) {
                const sec = sectors[si];
                const scol = sec.colorIdx >= 0 ? root._autoThemedClusterColor(sec.colorIdx) : root.mutedTextColor;
                const fillA = Math.min(0.11, ((si & 1) === 0 ? 0.068 : 0.032) * gBoost);
                ctx.fillStyle = Qt.rgba(scol.r, scol.g, scol.b, fillA);
                ctx.beginPath();
                ctx.moveTo(c.x, c.y);
                ctx.arc(c.x, c.y, pxMax * 0.98, sec.startAngle, sec.endAngle);
                ctx.closePath();
                ctx.fill();

                // Vivid outer rim arc per sector so wheel structure reads instantly
                ctx.lineWidth = Math.max(2.0, Math.min(4.0, 2.6 * Math.sqrt(root.zoom)));
                ctx.strokeStyle = Qt.rgba(scol.r, scol.g, scol.b, Math.min(0.75, 0.52 * gBoost));
                ctx.beginPath();
                ctx.arc(c.x, c.y, pxMax * 0.99, sec.startAngle + 0.015, Math.max(sec.startAngle + 0.02, sec.endAngle - 0.015));
                ctx.stroke();
            }

            // 2. Soft core radial glow + crisp concentric guide rings
            ctx.beginPath();
            ctx.arc(c.x, c.y, Math.max(8, pxMax * 0.14), 0, Math.PI * 2);
            ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.14, 0.08 * gBoost));
            ctx.fill();

            ctx.setLineDash([4, 4]);
            for (let ri = 0; ri < ringMeta.length; ++ri) {
                const rm = ringMeta[ri];
                const rnPx = Number(rm.r) * pxMax;
                ctx.lineWidth = (ri === 0 || ri === ringMeta.length - 1) ? 1.15 : 0.95;
                ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.42, (ri === 0 ? 0.34 : 0.25) * gBoost));
                ctx.beginPath();
                ctx.arc(c.x, c.y, rnPx, 0, Math.PI * 2);
                ctx.stroke();
            }

            // 3. Sector spoke dividers
            ctx.lineWidth = 0.9;
            ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.34, 0.22 * gBoost));
            for (let si = 0; si < sectors.length; ++si) {
                const sec = sectors[si];
                const edgePt = proj(0.5 + Math.cos(sec.startAngle) * maxW * 0.98, centerYNorm + Math.sin(sec.startAngle) * maxW * 0.98, 0.5);
                ctx.beginPath();
                ctx.moveTo(c.x, c.y);
                ctx.lineTo(edgePt.x, edgePt.y);
                ctx.stroke();
            }
            ctx.setLineDash([]);

            // 4. High-contrast ring badge labels placed cleanly on diagonal ray & registered in placedBoxes
            if (root.zoom >= 0.72) {
                ctx.font = "bold 9px sans-serif";
                const badgeAng = -Math.PI * 0.24; // clean upper-right diagonal away from 12-o'clock spoke seam!
                const cosB = Math.cos(badgeAng);
                const sinB = Math.sin(badgeAng);
                for (let ri = 0; ri < ringMeta.length; ++ri) {
                    const rm = ringMeta[ri];
                    const rnPx = Number(rm.r) * pxMax;
                    if (rnPx < 24)
                        continue;
                    const rx = c.x + cosB * rnPx;
                    const ry = c.y + sinB * rnPx;
                    if (ry < 58 || ry > height - 48 || rx < 28 || rx > width - 28)
                        continue;
                    const twR = ctx.measureText(rm.label).width;
                    const bx0 = rx - twR * 0.5 - 5;
                    const by0 = ry - 7;
                    const bw = twR + 10;
                    const bh = 14;
                    placedBoxes.push({ "x0": bx0, "y0": by0, "x1": bx0 + bw, "y1": by0 + bh });
                    roundedRectPath(bx0, by0, bw, bh, 4);
                    ctx.fillStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.92);
                    ctx.fill();
                    ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.34);
                    ctx.lineWidth = 0.85;
                    ctx.stroke();
                    ctx.fillStyle = Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.86);
                    ctx.fillText(rm.label, rx - twR * 0.5, ry + 3);
                }
            }

            // 5. Outer sector pills with crisp radial leader ticks (clamped & nudged below top mode bar)
            if (root.zoom >= 0.70) {
                for (let si = 0; si < Math.min(maxPills, sectors.length); ++si) {
                    const sec = sectors[si];
                    const ca = Math.cos(sec.midAngle);
                    const sa = Math.sin(sec.midAngle);
                    const rimPt = proj(0.5 + ca * (maxW * 0.99), centerYNorm + sa * (maxW * 0.99), 0.5);
                    const lblPt = proj(0.5 + ca * (maxW * 1.11), centerYNorm + sa * (maxW * 1.11), 0.5);
                    const col = sec.colorIdx >= 0 ? root._autoThemedClusterColor(sec.colorIdx) : root.mutedTextColor;
                    const align = ca > 0.25 ? "left" : (ca < -0.25 ? "right" : "center");
                    const box = drawPill(`${sec.label} · ${sec.count}`, lblPt.x, lblPt.y, col, 0.96, align, true);
                    if (box) {
                        const anchorX = align === "left" ? box.x0 : (align === "right" ? box.x1 : box.cx);
                        ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.58);
                        ctx.lineWidth = 1.05;
                        ctx.beginPath();
                        ctx.moveTo(rimPt.x, rimPt.y);
                        ctx.lineTo(anchorX, box.cy);
                        ctx.stroke();
                    }
                }
            }
        } else if (guides.kind === "timeline") {
            // Strictly 2D high-clarity adaptive Chronological Swimlanes
            const xLeft = Number(guides.xLeft ?? 0.20);
            const xRight = Number(guides.xRight ?? 0.94);
            const axisY = Number(guides.axisY ?? 0.84);
            const lanes = guides.lanes ?? [];
            const laneCount = lanes.length;
            const bandH = laneCount > 1
                ? Math.abs(proj(xLeft, lanes[1].normY, 0.5).y - proj(xLeft, lanes[0].normY, 0.5).y)
                : Math.min(110, height * 0.26);
            const pX0 = proj(xLeft - 0.015, 0.5, 0.5).x;
            const pX1 = proj(xRight + 0.018, 0.5, 0.5).x;
            const ribbonW = Math.max(20, pX1 - pX0);

            // 1. Rounded swimlane ribbons, left accent bars, dashed tracks & high-contrast left-gutter pills
            for (let li = 0; li < lanes.length; ++li) {
                const ln = lanes[li];
                const pA = proj(xLeft - 0.015, ln.normY, 0.5);
                const pB = proj(xRight + 0.018, ln.normY, 0.5);
                const col = ln.colorIdx >= 0 ? root._autoThemedClusterColor(ln.colorIdx) : acc;
                const rTop = pA.y - bandH * 0.42;
                const rH = Math.max(18, bandH * 0.84);

                roundedRectPath(pX0, rTop, ribbonW, rH, 7);
                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, Math.min(0.11, ((li & 1) === 0 ? 0.068 : 0.032) * gBoost));
                ctx.fill();

                // Left color accent bar along each swimlane band
                roundedRectPath(pX0, rTop + 3, 3.0, Math.max(10, rH - 6), 1.5);
                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, Math.min(0.85, 0.62 * gBoost));
                ctx.fill();

                ctx.setLineDash([4, 4]);
                ctx.lineWidth = 0.95;
                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(0.42, 0.28 * gBoost));
                ctx.beginPath();
                ctx.moveTo(pA.x + 6, pA.y);
                ctx.lineTo(pB.x, pB.y);
                ctx.stroke();
                ctx.setLineDash([]);

                const laneText = ln.count !== undefined ? `${ln.label} · ${ln.count}` : ln.label;
                drawPill(laneText, pA.x - 8, pA.y, col, 0.96, "right", true);
            }

            // 2. Vertical dashed date gridlines
            const ticks = guides.ticks ?? [];
            const topLaneY = lanes.length > 0 ? Math.max(0.08, Number(lanes[0].normY) - 0.06) : 0.12;
            ctx.setLineDash([3, 4]);
            ctx.lineWidth = 0.85;
            ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, Math.min(0.30, 0.20 * gBoost));
            for (let ti = 0; ti < ticks.length; ++ti) {
                const tk = ticks[ti];
                const ptTop = proj(tk.normX, topLaneY, 0.5);
                const ptBot = proj(tk.normX, axisY, 0.5);
                ctx.beginPath();
                ctx.moveTo(ptTop.x, ptTop.y);
                ctx.lineTo(ptBot.x, ptBot.y);
                ctx.stroke();
            }
            ctx.setLineDash([]);

            // 3. Adaptive chronological activity density spark-bars above axis when vault has >= 18 notes
            const dBins = guides.densityBins ?? [];
            if (adaptive?.showDensityBars && dBins.length > 0) {
                const axStart = proj(xLeft, axisY, 0.5);
                const axEnd = proj(xRight, axisY, 0.5);
                const spanPx = Math.max(20, axEnd.x - axStart.x);
                const binW = spanPx / dBins.length;
                for (let bi = 0; bi < dBins.length; ++bi) {
                    const v = Number(dBins[bi] || 0);
                    if (v <= 0.01)
                        continue;
                    const bh = Math.max(2.5, v * 15.0);
                    ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.22 + v * 0.28);
                    ctx.fillRect(axStart.x + bi * binW + 1, axStart.y - bh - 2, Math.max(2, binW - 2), bh);
                }
            }

            // 4. Crisp bottom timeline axis & collision-free date pills
            const axA = proj(xLeft - 0.012, axisY, 0.5);
            const axB = proj(xRight + 0.015, axisY, 0.5);
            ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.48);
            ctx.lineWidth = 1.35;
            ctx.beginPath();
            ctx.moveTo(axA.x, axA.y);
            ctx.lineTo(axB.x, axB.y);
            ctx.stroke();

            ctx.font = "bold 10px sans-serif";
            let lastTickRight = -999;
            for (let ti = 0; ti < ticks.length; ++ti) {
                const tk = ticks[ti];
                const pt = proj(tk.normX, axisY, 0.5);
                ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.62);
                ctx.lineWidth = 1.2;
                ctx.beginPath();
                ctx.moveTo(pt.x, pt.y - 4);
                ctx.lineTo(pt.x, pt.y + 5);
                ctx.stroke();

                const tw = ctx.measureText(tk.label).width;
                const tx = Math.max(6, Math.min(width - tw - 6, pt.x - tw * 0.5));
                if (tx < lastTickRight + 8)
                    continue;
                lastTickRight = tx + tw;
                const ty = Math.min(height - 46, pt.y + 18);
                roundedRectPath(tx - 5, ty - 11, tw + 10, 15, 4);
                ctx.fillStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.92);
                ctx.fill();
                ctx.fillStyle = Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.94);
                ctx.fillText(tk.label, tx, ty);
            }
        }
        root._lastGuidePillBoxes = placedBoxes;
        ctx.restore();
    }

    onHostOpenChanged: {
        if (!root.hostOpen) {
            root._needsStaggeredReveal = true;
            root._haltActiveMotionTimers();
        }
    }
    onCanRepaintThemeChanged: root._flushPendingPaintOnResume()
    onHostSettledChanged: {
        if (!hostSettled) {
            root._needsStaggeredReveal = true;
            root._haltActiveMotionTimers();
        } else {
            root._flushPendingPaintOnResume();
        }
    }

    Component.onCompleted: {
        if (root.default3DOnOpen && root.allow3D && root.activeModeSupports3D) {
            root.renderMode = "3d";
            root.autoRotate3D = !root._reduceAnimations;
        }
        root._syncPositionsFromData();
        root.requestPaint();
    }

    Canvas {
        id: graphCanvas
        anchors.fill: parent
        antialiasing: true
        renderTarget: Canvas.Image
        renderStrategy: Quickshell.env("QT_QUICK_BACKEND") === "software" ? Canvas.Immediate : Canvas.Threaded
        onWidthChanged: root.requestPaint()
        onHeightChanged: root.requestPaint()
        onVisibleChanged: if (visible) root.requestPaint()
        onAvailableChanged: if (available) root.requestPaint()

        onPaint: {
            if (!root.canRepaintTheme) {
                root._paintPending = true;
                return;
            }
            if (width < 10 || height < 10)
                return;
            const ctx = getContext("2d");
            if (!ctx)
                return;
            root._paintPending = false;
            root._needsStaggeredReveal = false;
            ctx.clearRect(0, 0, width, height);

            const acc = root.accentColor;
            const muted = root.mutedTextColor;
            root.paintCount += 1;
            root.lastPaintedAccentHex = acc.toString();

            const g = root.graphData;
            if (!g || !Array.isArray(g.nodes) || g.nodes.length === 0) {
                root.lastPaintedThemeSignature = root.themeSignature;
                return;
            }
            if (root.nodePositions.length !== g.nodes.length || !root._normXBuf || root._normXBuf.length < g.nodes.length)
                root._syncPositionsFromData();
            if (root.resolvedNodeColors.length !== g.nodes.length || root._colorsThemeSig !== root.themeSignature)
                root._rebuildNodeColors();
            root.lastPaintedThemeSignature = root.themeSignature;
            if (root.resolvedNodeColors.length > 0)
                root.lastPaintedNodeHex = String(root.resolvedNodeColors[0].hex);

            const nodes = g.nodes;
            const nLen = nodes.length;
            const eLen = root.resolvedEdges.length;
            const activeIdx = root.draggedIndex >= 0 ? root.draggedIndex : root.hoveredIndex;
            const activeNeighbors = activeIdx >= 0 ? root._neighborsFor(activeIdx) : null;
            const m = root._viewportMetrics();
            const mode3D = root.is3D;
            const interacting2D = !mode3D && (root._zoomInteracting || root._panInteracting || root._zoomGlideActive);
            const fast2DPass = !mode3D && (interacting2D || root.isPowerSaving || (root._ambientDriftActive && root.noteMotionMode === 2 && nLen > 350));
            const curNodeIdx = root._currentPathNodeIndex;
            const hasCurNode = !root.isLocal && curNodeIdx >= 0;
            const curBaseR = root.compact ? 1.65 : 2.30;

            // Precompute screen coordinates into reusable typed arrays
            if (!root._screenXBuf || root._screenXBuf.length < nLen) {
                root._screenXBuf = new Float32Array(Math.max(16, nLen));
                root._screenYBuf = new Float32Array(Math.max(16, nLen));
                root._screenScaleBuf = new Float32Array(Math.max(16, nLen));
                root._screenDepthBuf = new Float32Array(Math.max(16, nLen));
                root._zOrderBuf = new Int32Array(Math.max(16, nLen));
            }
            const sxBuf = root._screenXBuf;
            const syBuf = root._screenYBuf;
            const scBuf = root._screenScaleBuf;
            const zdBuf = root._screenDepthBuf;
            const zOrder = root._zOrderBuf;
            const nxBuf = root._active2DXBuf || root._normXBuf;
            const nyBuf = root._active2DYBuf || root._normYBuf;
            const nx3Buf = root._active3DXBuf || root._norm3DXBuf || nxBuf;
            const ny3Buf = root._active3DYBuf || root._norm3DYBuf || nyBuf;
            const nz3Buf = root._active3DZBuf || root._norm3DZBuf || root._normZBuf;
            const focal3D = 3.15;
            const LUT_SCALE = 40.7436654315; // 256 / (2 * Math.PI)
            const motionMode = root.noteMotionMode;
            const activeCid = root._activeMotionClusterId;
            const activeSingle = root._activeMotionSingleNodeIdx;
            const cidBuf = root._clusterIdBuf;
            const lut = root._driftSinLut;
            const phX = root._driftPhaseXBuf;
            const phY = root._driftPhaseYBuf;
            const phZ = root._driftPhaseZBuf;
            const spdBuf = root._driftSpeedBuf;
            const ampBuf = root._driftAmpBuf;
            const hasDrift = !root.isLocal && Boolean(lut && phX && phY && phZ && spdBuf && ampBuf
                && phX.length >= nLen && (motionMode === 2 || (motionMode === 1 && (activeCid >= 0 || activeSingle >= 0))));
            const driftTime = root._driftTime;

            const cyaw = mode3D ? Math.cos(root.rotYaw) : 1.0;
            const syaw = mode3D ? Math.sin(root.rotYaw) : 0.0;
            const cpitch = mode3D ? Math.cos(root.rotPitch) : 1.0;
            const spitch = mode3D ? Math.sin(root.rotPitch) : 0.0;

            if (mode3D) {
                for (let i = 0; i < nLen; ++i) {
                    let x0 = (nx3Buf[i] - 0.5) * 2.0;
                    let y0 = (ny3Buf[i] - 0.5) * 2.0;
                    let z0 = (nz3Buf[i] - 0.5) * 2.0;
                    if (hasDrift && (motionMode === 2 || (activeCid >= 0 && cidBuf && cidBuf[i] === activeCid) || i === activeSingle)) {
                        const t = driftTime * spdBuf[i];
                        const a = ampBuf[i] * 2.1;
                        x0 += lut[(Math.floor((t + phX[i]) * LUT_SCALE) & 255)] * a;
                        y0 += lut[(Math.floor((t * 0.87 + phY[i]) * LUT_SCALE) & 255)] * a;
                        z0 += lut[(Math.floor((t * 0.73 + phZ[i]) * LUT_SCALE) & 255)] * a;
                    }
                    const rx = x0 * cyaw - z0 * syaw;
                    const rz1 = x0 * syaw + z0 * cyaw;
                    const ry = y0 * cpitch - rz1 * spitch;
                    const rz = y0 * spitch + rz1 * cpitch;
                    const persp = focal3D / Math.max(0.55, focal3D - rz);
                    sxBuf[i] = (m.cx + rx * m.radius3D * persp) * root.zoom + root.panX;
                    syBuf[i] = (m.cy + ry * m.radius3D * persp) * root.zoom + root.panY;
                    scBuf[i] = persp;
                    zdBuf[i] = rz;
                    zOrder[i] = i;
                }
                root._projCacheValid = true;
                root._cachedProjYaw = root.rotYaw;
                root._cachedProjPitch = root.rotPitch;
                root._cachedProjZoom = root.zoom;
                root._cachedProjPanX = root.panX;
                root._cachedProjPanY = root.panY;
                root._cachedProjW = width;
                root._cachedProjH = height;
                root._cachedProjNLen = nLen;
                root._cachedProjDataRef = root.graphData;
                root._cachedProjDriftTime = driftTime;
                root._cachedProjMotionMode = motionMode;
                root._cachedProjMotionCid = activeCid;
                root._cachedProjLayoutMode = root.layoutMode;
            } else {
                const mulX = m.spanX * root.zoom;
                const addX = m.originX * root.zoom + root.panX;
                const mulY = m.spanY * root.zoom;
                const addY = m.originY * root.zoom + root.panY;
                for (let i = 0; i < nLen; ++i) {
                    let px0 = nxBuf[i];
                    let py0 = nyBuf[i];
                    if (hasDrift && i !== root.draggedIndex && (motionMode === 2 || (activeCid >= 0 && cidBuf && cidBuf[i] === activeCid) || i === activeSingle)) {
                        const t = driftTime * spdBuf[i];
                        const a = ampBuf[i] * 0.65;
                        px0 += lut[(Math.floor((t + phX[i]) * LUT_SCALE) & 255)] * a;
                        py0 += lut[(Math.floor((t * 0.87 + phY[i]) * LUT_SCALE) & 255)] * a;
                    }
                    sxBuf[i] = px0 * mulX + addX;
                    syBuf[i] = py0 * mulY + addY;
                    scBuf[i] = 1.0;
                    zdBuf[i] = 0.0;
                    zOrder[i] = i;
                }
                root._projCacheValid = true;
                root._cachedProjZoom = root.zoom;
                root._cachedProjPanX = root.panX;
                root._cachedProjPanY = root.panY;
                root._cachedProjW = width;
                root._cachedProjH = height;
                root._cachedProjNLen = nLen;
                root._cachedProjDataRef = root.graphData;
                root._cachedProjDriftTime = driftTime;
                root._cachedProjMotionMode = motionMode;
                root._cachedProjMotionCid = activeCid;
                root._cachedProjLayoutMode = root.layoutMode;
            }

            root._drawModeSpatialGuides(ctx, width, height, m, acc, mode3D, cyaw, syaw, cpitch, spitch, focal3D);

            const eSrc = root._edgeSrcBuf;
            const eDst = root._edgeDstBuf;
            const visMask = root._nodeVisibleBuf;
            const hasVisMask = Boolean(visMask && visMask.length >= nLen);

            // 1. Draw base edges (adaptive 2-stratum fast LOD during 3D motion/Power-Saver; crisp 3x13 settled)
            if (mode3D) {
                const useMergedFastEdges = root._ultraFast3DPass || (root.isPowerSaving && eLen > 240);
                if (useMergedFastEdges) {
                    let fScratch = root._edgeFastScratchPts;
                    if (!fScratch || fScratch.length !== 2) {
                        fScratch = [[], []];
                        root._edgeFastScratchPts = fScratch;
                    } else {
                        fScratch[0].length = 0;
                        fScratch[1].length = 0;
                    }
                    const minLen2 = (root._interacting3D && root.isPowerSaving)
                        ? 16.0
                        : (root._interacting3D ? 6.25 : 4.0);
                    const thinDeepBack = root._interacting3D && root.isPowerSaving && eLen > 1200;
                    for (let e = 0; e < eLen; ++e) {
                        const sIdx = eSrc[e];
                        const tIdx = eDst[e];
                        if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0))
                            continue;
                        if (activeIdx >= 0 && (sIdx === activeIdx || tIdx === activeIdx))
                            continue;
                        const avgZ = (zdBuf[sIdx] + zdBuf[tIdx]) * 0.5;
                        if (thinDeepBack && avgZ < -0.35 && (e & 1) === 1)
                            continue;
                        const x0 = sxBuf[sIdx];
                        const y0 = syBuf[sIdx];
                        const x1 = sxBuf[tIdx];
                        const y1 = syBuf[tIdx];
                        if ((x0 < -24 && x1 < -24) || (x0 > width + 24 && x1 > width + 24)
                                || (y0 < -24 && y1 < -24) || (y0 > height + 24 && y1 > height + 24))
                            continue;
                        const edx = x1 - x0;
                        const edy = y1 - y0;
                        if (edx * edx + edy * edy < minLen2)
                            continue;
                        fScratch[avgZ < 0.08 ? 0 : 1].push(x0, y0, x1, y1);
                    }
                    const fastCols = root._edgeFastColors3D;
                    const fastWidths = [0.55, 0.90];
                    for (let st = 0; st < 2; ++st) {
                        const pts = fScratch[st];
                        const pLen = pts.length;
                        if (pLen === 0)
                            continue;
                        ctx.lineWidth = fastWidths[st];
                        ctx.strokeStyle = fastCols
                            ? (activeIdx >= 0 ? fastCols.dim[st] : fastCols.normal[st])
                            : acc;
                        ctx.beginPath();
                        let segs = 0;
                        for (let p = 0; p < pLen; p += 4) {
                            ctx.moveTo(pts[p], pts[p + 1]);
                            ctx.lineTo(pts[p + 2], pts[p + 3]);
                            segs += 1;
                            if (segs === 384) {
                                ctx.stroke();
                                ctx.beginPath();
                                segs = 0;
                            }
                        }
                        if (segs > 0)
                            ctx.stroke();
                    }
                } else {
                    const eClust = root._edgeClusterBuf;
                    const edgeCols = root._edgeStratumColors3D;
                    let scratch = root._edgeScratchPts;
                    if (!scratch || scratch.length !== 39) {
                        scratch = new Array(39);
                        for (let s = 0; s < 39; ++s) scratch[s] = [];
                        root._edgeScratchPts = scratch;
                    } else {
                        for (let s = 0; s < 39; ++s) scratch[s].length = 0;
                    }
                    const minLen2 = root._interacting3D ? 4.0 : 0.6;
                    for (let e = 0; e < eLen; ++e) {
                        const sIdx = eSrc[e];
                        const tIdx = eDst[e];
                        if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0))
                            continue;
                        if (activeIdx >= 0 && (sIdx === activeIdx || tIdx === activeIdx))
                            continue;
                        const x0 = sxBuf[sIdx];
                        const y0 = syBuf[sIdx];
                        const x1 = sxBuf[tIdx];
                        const y1 = syBuf[tIdx];
                        if ((x0 < -24 && x1 < -24) || (x0 > width + 24 && x1 > width + 24)
                                || (y0 < -24 && y1 < -24) || (y0 > height + 24 && y1 > height + 24))
                            continue;
                        const edx = x1 - x0;
                        const edy = y1 - y0;
                        if (edx * edx + edy * edy < minLen2)
                            continue;
                        const avgZ = (zdBuf[sIdx] + zdBuf[tIdx]) * 0.5;
                        const st = avgZ < -0.22 ? 0 : (avgZ < 0.28 ? 1 : 2);
                        const cid = (eClust && e < eClust.length) ? eClust[e] : -1;
                        const cSlot = cid >= 0 ? (cid % 12) : 12;
                        scratch[st * 13 + cSlot].push(x0, y0, x1, y1);
                    }
                    const isCortexMode = root.multiModeEnabled && root.layoutMode === "cortex";
                    const modeEdgeW = (isCortexMode && m.modeAdaptive)
                        ? m.modeAdaptive.edgeWidthMul : 1.0;
                    const lineWidths = isCortexMode
                        ? [0.42 * modeEdgeW, 0.66 * modeEdgeW, 0.95 * modeEdgeW]
                        : [0.48 * modeEdgeW, 0.76 * modeEdgeW, 1.12 * modeEdgeW];
                    const useCortexCurved = isCortexMode && activeIdx < 0;
                    const cCenterX = m.cx * root.zoom + root.panX;
                    const cCenterY = m.cy * root.zoom + root.panY;
                    const cortexAlphaCap = eLen > 300 ? 0.16 : 0.28;
                    for (let st = 0; st < 3; ++st) {
                        ctx.lineWidth = lineWidths[st];
                        const baseOff = st * 13;
                        for (let cSlot = 0; cSlot < 13; ++cSlot) {
                            const pts = scratch[baseOff + cSlot];
                            const pLen = pts.length;
                            if (pLen === 0)
                                continue;
                            if (isCortexMode && m.modeAdaptive && activeIdx < 0) {
                                const rawC = cSlot < 12 ? root._autoThemedClusterColor(cSlot) : acc;
                                const fogW = st === 0 ? 0.45 : (st === 1 ? 0.72 : 0.95);
                                const baseA = st === 0 ? 0.08 : (st === 1 ? 0.13 : 0.19);
                                const mc = root._mixColor(rawC, root.bgSurface, fogW);
                                ctx.strokeStyle = Qt.rgba(mc.r, mc.g, mc.b, Math.min(cortexAlphaCap, baseA * m.modeAdaptive.edgeAlphaMul));
                            } else if (edgeCols && cSlot < edgeCols.length) {
                                ctx.strokeStyle = activeIdx >= 0 ? edgeCols[cSlot].dim[st] : edgeCols[cSlot].normal[st];
                            } else {
                                ctx.strokeStyle = acc;
                            }
                            ctx.beginPath();
                            let segs = 0;
                            for (let p = 0; p < pLen; p += 4) {
                                const px0 = pts[p], py0 = pts[p + 1], px1 = pts[p + 2], py1 = pts[p + 3];
                                ctx.moveTo(px0, py0);
                                if (useCortexCurved) {
                                    const mx = (px0 + px1) * 0.5;
                                    const my = (py0 + py1) * 0.5;
                                    const lenEst = Math.abs(px1 - px0) + Math.abs(py1 - py0);
                                    const dxC = mx - cCenterX;
                                    const dyC = my - cCenterY;
                                    const dC = Math.sqrt(dxC * dxC + dyC * dyC);
                                    const bow = Math.min(26.0, lenEst * 0.14);
                                    const archY = Math.min(18.0, lenEst * 0.07);
                                    const invD = dC > 4.0 ? (bow / dC) : 0.0;
                                    ctx.quadraticCurveTo(mx + dxC * invD, my + dyC * invD - archY, px1, py1);
                                } else {
                                    ctx.lineTo(px1, py1);
                                }
                                segs += 1;
                                if (segs === 256) {
                                    ctx.stroke();
                                    ctx.beginPath();
                                    segs = 0;
                                }
                            }
                            if (segs > 0)
                                ctx.stroke();
                        }
                    }
                }
            } else {
                const isCustom2D = root.multiModeEnabled && (root.layoutMode === "radial" || root.layoutMode === "timeline");
                const modeAdaptive2D = isCustom2D ? (m.modeAdaptive ?? root._modeAdaptiveProfile()) : null;
                if (root.isLocal) {
                    ctx.lineWidth = root.compact ? 0.70 : 0.95;
                    ctx.strokeStyle = activeIdx >= 0 ? root._edgeLocalDimCol2D : root._edgeLocalCol2D;
                } else if (isCustom2D && modeAdaptive2D) {
                    ctx.lineWidth = Math.max(0.55, Math.min(1.65, 0.78 * modeAdaptive2D.edgeWidthMul));
                    if (activeIdx >= 0) {
                        ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.08);
                    } else {
                        const mixE = root._mixColor(acc, muted, 0.82);
                        ctx.strokeStyle = Qt.rgba(mixE.r, mixE.g, mixE.b, Math.min(0.52, 0.21 * modeAdaptive2D.edgeAlphaMul));
                    }
                } else {
                    ctx.lineWidth = root.compact ? 0.36 : 0.54;
                    ctx.strokeStyle = activeIdx >= 0 ? root._edgeDimCol2D : root._edgeBaseCol2D;
                }
                const minLen2 = interacting2D
                    ? (root.isPowerSaving ? 16.0 : 9.0)
                    : (root.isPowerSaving ? 2.25 : 0.6);
                const thinDuringMotion = interacting2D && activeIdx >= 0 && eLen > 1200;
                const curvedTimeline = !mode3D && root.multiModeEnabled && root.layoutMode === "timeline" && eLen <= 900 && !interacting2D;
                const curvedRadial = !mode3D && root.multiModeEnabled && root.layoutMode === "radial" && eLen <= 900 && !interacting2D;
                const radCenterX = (m.originX + 0.5 * m.spanX) * root.zoom + root.panX;
                const radCenterY = (m.originY + Number(root._layoutGuides?.centerY ?? 0.5) * m.spanY) * root.zoom + root.panY;
                ctx.beginPath();
                let edgeSegs = 0;
                for (let e = 0; e < eLen; ++e) {
                    if (thinDuringMotion && (e & 1) === 1)
                        continue;
                    const sIdx = eSrc[e];
                    const tIdx = eDst[e];
                    if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0))
                        continue;
                    if (activeIdx >= 0 && (sIdx === activeIdx || tIdx === activeIdx))
                        continue;
                    const x0 = sxBuf[sIdx];
                    const y0 = syBuf[sIdx];
                    const x1 = sxBuf[tIdx];
                    const y1 = syBuf[tIdx];
                    if ((x0 < -16 && x1 < -16) || (x0 > width + 16 && x1 > width + 16)
                            || (y0 < -16 && y1 < -16) || (y0 > height + 16 && y1 > height + 16))
                        continue;
                    const edx = x1 - x0;
                    const edy = y1 - y0;
                    if (edx * edx + edy * edy < minLen2)
                        continue;
                    ctx.moveTo(x0, y0);
                    if (curvedTimeline) {
                        const maxArch = eLen > 120 ? 40 : 58;
                        const archH = Math.min(maxArch, Math.max(10, Math.abs(edx) * (eLen > 120 ? 0.16 : 0.22)));
                        ctx.quadraticCurveTo((x0 + x1) * 0.5, Math.min(y0, y1) - archH, x1, y1);
                    } else if (curvedRadial) {
                        const midX = (x0 + x1) * 0.5;
                        const midY = (y0 + y1) * 0.5;
                        ctx.quadraticCurveTo(midX * 0.62 + radCenterX * 0.38, midY * 0.62 + radCenterY * 0.38, x1, y1);
                    } else {
                        ctx.lineTo(x1, y1);
                    }
                    edgeSegs += 1;
                    if (edgeSegs === 384) {
                        ctx.stroke();
                        ctx.beginPath();
                        edgeSegs = 0;
                    }
                }
                if (edgeSegs > 0)
                    ctx.stroke();
            }

            // 2. Highlighted incident edges on hover/drag (O(degree) via CSR adjacency)
            if (activeIdx >= 0) {
                const activeColor = root.resolvedNodeColors[activeIdx]?.base ?? acc;
                ctx.lineWidth = root.compact ? 1.0 : 1.45;
                ctx.strokeStyle = Qt.rgba(activeColor.r, activeColor.g, activeColor.b, 0.85);
                ctx.beginPath();
                let hiSegs = 0;
                const adjOffsets = root._adjEdgeOffsets;
                const adjEdges = root._adjEdgeIndices;
                if (adjOffsets && adjEdges && activeIdx < adjOffsets.length - 1) {
                    const start = adjOffsets[activeIdx];
                    const end = adjOffsets[activeIdx + 1];
                    for (let p = start; p < end; ++p) {
                        const e = adjEdges[p];
                        const sIdx = eSrc[e];
                        const tIdx = eDst[e];
                        if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0))
                            continue;
                        const x0 = sxBuf[sIdx], y0 = syBuf[sIdx];
                        const x1 = sxBuf[tIdx], y1 = syBuf[tIdx];
                        ctx.moveTo(x0, y0);
                        if (!mode3D && root.multiModeEnabled && root.layoutMode === "timeline") {
                            ctx.quadraticCurveTo((x0 + x1) * 0.5, Math.min(y0, y1) - Math.min(64, Math.max(14, Math.abs(x1 - x0) * 0.24)), x1, y1);
                        } else if (!mode3D && root.multiModeEnabled && root.layoutMode === "radial") {
                            const rcx = (m.originX + 0.5 * m.spanX) * root.zoom + root.panX;
                            const rcy = (m.originY + 0.5 * m.spanY) * root.zoom + root.panY;
                            ctx.quadraticCurveTo(((x0 + x1) * 0.5) * 0.62 + rcx * 0.38, ((y0 + y1) * 0.5) * 0.62 + rcy * 0.38, x1, y1);
                        } else if (mode3D && root.multiModeEnabled && root.layoutMode === "cortex") {
                            const mx = (x0 + x1) * 0.5;
                            const my = (y0 + y1) * 0.5;
                            const cX = m.cx * root.zoom + root.panX;
                            const cY = m.cy * root.zoom + root.panY;
                            const lenEst = Math.abs(x1 - x0) + Math.abs(y1 - y0);
                            const dxC = mx - cX;
                            const dyC = my - cY;
                            const dC = Math.sqrt(dxC * dxC + dyC * dyC);
                            const bow = Math.min(26.0, lenEst * 0.14);
                            const invD = dC > 4.0 ? (bow / dC) : 0.0;
                            ctx.quadraticCurveTo(mx + dxC * invD, my + dyC * invD - Math.min(18.0, lenEst * 0.07), x1, y1);
                        } else {
                            ctx.lineTo(x1, y1);
                        }
                        hiSegs += 1;
                    }
                } else {
                    for (let e = 0; e < eLen; ++e) {
                        const sIdx = eSrc[e];
                        const tIdx = eDst[e];
                        if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0))
                            continue;
                        if (sIdx === activeIdx || tIdx === activeIdx) {
                            ctx.moveTo(sxBuf[sIdx], syBuf[sIdx]);
                            ctx.lineTo(sxBuf[tIdx], syBuf[tIdx]);
                            hiSegs += 1;
                        }
                    }
                }
                if (hiSegs > 0)
                    ctx.stroke();
            }

            // 3. Draw nodes (depth-sorted lit 3D spheres in 3D, fast color-bucketed in 2D)
            const scaleR = root._zoomRadiusScale(root.zoom);
            const scaleMul = m.sizeScale * scaleR;
            const customNodeMode = root.multiModeEnabled && root.layoutMode !== "constellation";
            const minModeR = (customNodeMode && m.modeAdaptive)
                ? (m.modeAdaptive.minNodePx * Math.min(1.0, root.zoom))
                : 0.0;
            const baseRadBuf = root._baseRadBuf;
            const curPath = root.currentPath;
            const hasCurPath = curPath.length > 0;
            const cullPad = Math.max(32, Math.min(120, 20 * scaleR));

            if (mode3D) {
                let fgList = root._fgOrderScratch;
                if (!fgList) {
                    fgList = [];
                    root._fgOrderScratch = fgList;
                } else {
                    fgList.length = 0;
                }
                let curNodeIdx = -1;
                if (hasCurPath) {
                    for (let k = 0; k < nLen; ++k) {
                        if (nodes[k].relPath === curPath) {
                            curNodeIdx = k;
                            break;
                        }
                    }
                }
                const useTwoStrataNodes = root._ultraFast3DPass;
                const fastDotMaxR = root._fast3DPass ? 2.40 : 1.10;
                const zMins = useTwoStrataNodes ? [-99.0, 0.12] : [-99.0, -0.22, 0.28];
                const zMaxs = useTwoStrataNodes ? [0.12, 99.0] : [-0.22, 0.28, 99.0];
                const strataCount = zMins.length;
                const promoteAllCortexSparse = customNodeMode && root.layoutMode === "cortex" && nLen <= 48 && activeIdx < 0;
                if (!root.isLocal && activeIdx < 0 && !promoteAllCortexSparse) {
                    // Pass 0 (3D Fast): batched color-bucket fills with pre-baked depth fog (2 strata under motion/Power-Saver, 3 settled)
                    const buckets = root._staticColorBuckets;
                    for (let st = 0; st < strataCount; ++st) {
                        const zLo = zMins[st];
                        const zHi = zMaxs[st];
                        for (let bk = 0; bk < buckets.length; ++bk) {
                            const bucket = buckets[bk];
                            const idxs = bucket.indices;
                            const bLen = idxs.length;
                            ctx.fillStyle = useTwoStrataNodes
                                ? (st === 0 ? bucket.s1Col : bucket.s2Col)
                                : (st === 0 ? bucket.s0Col : (st === 1 ? bucket.s1Col : bucket.s2Col));
                            ctx.beginPath();
                            let queued = 0;
                            for (let j = 0; j < bLen; ++j) {
                                const ni = idxs[j];
                                if (hasVisMask && visMask[ni] === 0)
                                    continue;
                                if (ni === curNodeIdx)
                                    continue;
                                const nz = zdBuf[ni];
                                if (nz < zLo || nz >= zHi)
                                    continue;
                                const px = sxBuf[ni];
                                const py = syBuf[ni];
                                if (px < -cullPad || px > width + cullPad || py < -cullPad || py > height + cullPad)
                                    continue;
                                const r = Math.max(minModeR * scBuf[ni], baseRadBuf[ni] * scaleMul * scBuf[ni]);
                                if (r <= fastDotMaxR) {
                                    ctx.rect(px - r, py - r, r * 2.0, r * 2.0);
                                } else {
                                    ctx.moveTo(px + r, py);
                                    ctx.arc(px, py, r, 0, Math.PI * 2);
                                }
                                queued += 1;
                                if (queued === 512) {
                                    ctx.fill();
                                    if (customNodeMode && root.layoutMode === "cortex" && nLen <= 400 && !root._interacting3D) {
                                        ctx.lineWidth = 0.75;
                                        ctx.strokeStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.68);
                                        ctx.stroke();
                                    }
                                    ctx.beginPath();
                                    queued = 0;
                                }
                            }
                            if (queued > 0) {
                                ctx.fill();
                                if (customNodeMode && root.layoutMode === "cortex" && nLen <= 400 && !root._interacting3D) {
                                    ctx.lineWidth = 0.75;
                                    ctx.strokeStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.68);
                                    ctx.stroke();
                                }
                            }
                        }
                    }
                    const hubs = root._fgHubIndices;
                    for (let h = 0; h < hubs.length; ++h) {
                        const hi = hubs[h];
                        if (hasVisMask && visMask[hi] === 0)
                            continue;
                        if (hi !== curNodeIdx)
                            fgList.push(hi);
                    }
                    if (curNodeIdx >= 0 && (!hasVisMask || visMask[curNodeIdx] === 1))
                        fgList.push(curNodeIdx);
                } else if (!root.isLocal && activeIdx >= 0) {
                    const degBuf = root._nodeDegBuf;
                    const dimCols = (root._dimNodeCols3D && root._dimNodeCols3D.length === 3)
                        ? root._dimNodeCols3D
                        : [
                            Qt.rgba(muted.r, muted.g, muted.b, 0.12),
                            Qt.rgba(muted.r, muted.g, muted.b, 0.16),
                            Qt.rgba(muted.r, muted.g, muted.b, 0.22)
                        ];
                    for (let st = 0; st < strataCount; ++st) {
                        const zLo = zMins[st];
                        const zHi = zMaxs[st];
                        ctx.fillStyle = useTwoStrataNodes ? dimCols[st === 0 ? 1 : 2] : dimCols[st];
                        ctx.beginPath();
                        let queued = 0;
                        for (let i = 0; i < nLen; ++i) {
                            if (hasVisMask && visMask[i] === 0)
                                continue;
                            const nz = zdBuf[i];
                            if (nz < zLo || nz >= zHi)
                                continue;
                            const isFg = (i === activeIdx || i === curNodeIdx
                                || Boolean(activeNeighbors && activeNeighbors[i])
                                || Boolean(nodes[i]?.isTagNode)
                                || ((degBuf && i < degBuf.length ? degBuf[i] : Number(nodes[i]?.degree ?? 0)) >= 10));
                            if (isFg) {
                                fgList.push(i);
                                continue;
                            }
                            const px = sxBuf[i];
                            const py = syBuf[i];
                            if (px < -cullPad || px > width + cullPad || py < -cullPad || py > height + cullPad)
                                continue;
                            const r = baseRadBuf[i] * scaleMul * scBuf[i];
                            if (r <= fastDotMaxR) {
                                ctx.rect(px - r, py - r, r * 2.0, r * 2.0);
                            } else {
                                ctx.moveTo(px + r, py);
                                ctx.arc(px, py, r, 0, Math.PI * 2);
                            }
                            queued += 1;
                            if (queued === 512) {
                                ctx.fill();
                                ctx.beginPath();
                                queued = 0;
                            }
                        }
                        if (queued > 0)
                            ctx.fill();
                    }
                } else {
                    for (let i = 0; i < nLen; ++i) {
                        if (!hasVisMask || visMask[i] === 1)
                            fgList.push(i);
                    }
                }

                fgList.sort((a, b) => zdBuf[a] - zdBuf[b]);
                let gradBudget = (root._fast3DPass || root._zoomInteracting) ? 0 : (root.isPowerSaving ? 12 : 24);
                for (let oi = 0; oi < fgList.length; ++oi) {
                    const i = fgList[oi];
                    const n = nodes[i];
                    const ptx = sxBuf[i];
                    const pty = syBuf[i];
                    if (ptx < -cullPad || ptx > width + cullPad || pty < -cullPad || pty > height + cullPad)
                        continue;

                    const isHovered = (i === activeIdx);
                    const isNeighbor = Boolean(activeNeighbors && activeNeighbors[i]);
                    const isCurrent = (i === curNodeIdx) || (hasCurPath && n.relPath === curPath);
                    const isCenter = Boolean(root.isLocal && n.hop === 0);
                    const isTagHub = Boolean(n.isTagNode);
                    const deg = root._nodeDegBuf && i < root._nodeDegBuf.length ? root._nodeDegBuf[i] : Number(n.degree ?? 0);
                    const isHub = (!root.isLocal && (isTagHub || deg >= 10));
                    const dimmed = (activeIdx >= 0 && !isHovered && !isNeighbor && !isCurrent);
                    const depthScale = scBuf[i];
                    const depthNorm = Math.max(0.0, Math.min(1.0, (zdBuf[i] + 1.0) * 0.5));
                    const isCortex3D = customNodeMode && root.layoutMode === "cortex";
                    const depthFade = isCortex3D ? (0.50 + depthNorm * 0.50) : (0.34 + depthNorm * 0.66);
                    const r = Math.max(minModeR * depthScale, root._nodeRadius(n, m.sizeScale) * scaleR * depthScale) * (isHovered ? 1.22 : 1.0);
                    const cached = root.resolvedNodeColors[i];
                    const rawNodeColor = cached ? cached.base : acc;
                    const nodeColor = (isHovered || isCurrent)
                        ? rawNodeColor
                        : root._mixColor(rawNodeColor, root.bgSurface, isCortex3D ? (0.52 + depthNorm * 0.48) : (0.36 + depthNorm * 0.64));

                    const showHalo = !dimmed && (isHovered || isCurrent || isCenter
                        || (!root.compact && isTagHub && root.zoom >= 1.2)
                        || (promoteAllCortexSparse && depthNorm > 0.35));
                    if (showHalo) {
                        ctx.beginPath();
                        ctx.arc(ptx, pty, r + (isHovered ? 2.0 : (isTagHub ? 1.3 : 1.2)) * Math.min(1.8, Math.sqrt(scaleR)) * depthScale, 0, Math.PI * 2);
                        ctx.fillStyle = Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b,
                            (isHovered ? 0.28 : (isTagHub ? 0.16 : 0.14)) * depthFade);
                        ctx.fill();
                    }

                    ctx.beginPath();
                    ctx.arc(ptx, pty, r, 0, Math.PI * 2);
                    const useSphereGrad = !isTagHub && !dimmed && r >= 3.4 && gradBudget > 0;
                    if (useSphereGrad) {
                        gradBudget -= 1;
                        const baseFill = isHovered ? root.textColor : (isCurrent ? acc : nodeColor);
                        const hiCol = Qt.lighter(baseFill, 1.48);
                        const loCol = Qt.darker(baseFill, 1.55);
                        const sg = ctx.createRadialGradient(
                            ptx - r * 0.32, pty - r * 0.32, Math.max(0.4, r * 0.08),
                            ptx, pty, r
                        );
                        sg.addColorStop(0.0, Qt.rgba(hiCol.r, hiCol.g, hiCol.b, depthFade));
                        sg.addColorStop(0.58, Qt.rgba(baseFill.r, baseFill.g, baseFill.b, depthFade));
                        sg.addColorStop(1.0, Qt.rgba(loCol.r, loCol.g, loCol.b, depthFade));
                        ctx.fillStyle = sg;
                    } else if (isHovered) {
                        ctx.fillStyle = root.textColor;
                    } else if (isCurrent) {
                        ctx.fillStyle = acc;
                    } else if (root.isLocal) {
                        ctx.fillStyle = n.hop === 0
                            ? (dimmed ? Qt.rgba(acc.r, acc.g, acc.b, 0.35) : acc)
                            : (dimmed
                                ? Qt.rgba(muted.r, muted.g, muted.b, 0.18)
                                : (isNeighbor ? root.textColor : (n.hop === 1 ? (cached?.deg2 ?? nodeColor) : (cached?.leaf ?? nodeColor))));
                    } else if (isHub) {
                        ctx.fillStyle = dimmed
                            ? Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, 0.24 * depthFade)
                            : Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, depthFade);
                    } else {
                        ctx.fillStyle = dimmed
                            ? Qt.rgba(muted.r, muted.g, muted.b, 0.15 * depthFade)
                            : (isNeighbor ? root.textColor : Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, (deg >= 2 ? 0.94 : 0.80) * depthFade));
                    }
                    ctx.fill();

                    if (!useSphereGrad && !isTagHub && !dimmed && r >= 1.8) {
                        ctx.beginPath();
                        ctx.arc(ptx - r * 0.26, pty - r * 0.26, r * 0.28, 0, Math.PI * 2);
                        ctx.fillStyle = Qt.rgba(1.0, 1.0, 1.0, 0.22 * depthFade);
                        ctx.fill();
                    }

                    if (isHovered || isCurrent || (!root.compact && isTagHub && root.zoom >= 1.25)) {
                        ctx.lineWidth = (isHovered ? 0.95 : 0.75) * Math.min(1.6, Math.sqrt(scaleR));
                        ctx.strokeStyle = isHovered
                            ? nodeColor
                            : (isTagHub ? Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.72 * depthFade) : root.textColor);
                        ctx.stroke();
                    }
                }
            } else {
                let fgList = root._fgOrderScratch;
                if (!fgList) {
                    fgList = [];
                    root._fgOrderScratch = fgList;
                } else {
                    fgList.length = 0;
                }
                const fastDotMaxR2D = fast2DPass ? 2.25 : 1.15;
                if (!root.isLocal && activeIdx < 0) {
                    const buckets = root._staticColorBuckets;
                    for (let bk = 0; bk < buckets.length; ++bk) {
                        const bucket = buckets[bk];
                        const idxs = bucket.indices;
                        const bLen = idxs.length;
                        ctx.fillStyle = bucket.color;
                        ctx.beginPath();
                        let queued = 0;
                        for (let j = 0; j < bLen; ++j) {
                            const ni = idxs[j];
                            if (hasVisMask && visMask[ni] === 0)
                                continue;
                            if (ni === curNodeIdx)
                                continue;
                            const px = sxBuf[ni];
                            const py = syBuf[ni];
                            if (px < -cullPad || px > width + cullPad || py < -cullPad || py > height + cullPad)
                                continue;
                            const r = Math.max(minModeR, (baseRadBuf ? baseRadBuf[ni] : 1.0) * scaleMul);
                            if (r <= fastDotMaxR2D) {
                                ctx.rect(px - r, py - r, r * 2.0, r * 2.0);
                            } else {
                                ctx.moveTo(px + r, py);
                                ctx.arc(px, py, r, 0, Math.PI * 2);
                            }
                            queued += 1;
                            if (queued === 512) {
                                ctx.fill();
                                if (customNodeMode && nLen <= 400 && !interacting2D) {
                                    ctx.lineWidth = nLen <= 120 ? 0.90 : 0.70;
                                    ctx.strokeStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.78);
                                    ctx.stroke();
                                }
                                ctx.beginPath();
                                queued = 0;
                            }
                        }
                        if (queued > 0) {
                            ctx.fill();
                            if (customNodeMode && nLen <= 400 && !interacting2D) {
                                ctx.lineWidth = nLen <= 120 ? 0.90 : 0.70;
                                ctx.strokeStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.78);
                                ctx.stroke();
                            }
                        }
                    }
                    const hubs = root._fgHubIndices;
                    for (let h = 0; h < hubs.length; ++h) {
                        const hi = hubs[h];
                        if (hasVisMask && visMask[hi] === 0)
                            continue;
                        if (hi !== curNodeIdx)
                            fgList.push(hi);
                    }
                    if (curNodeIdx >= 0 && (!hasVisMask || visMask[curNodeIdx] === 1))
                        fgList.push(curNodeIdx);
                } else if (!root.isLocal && activeIdx >= 0) {
                    const degBuf = root._nodeDegBuf;
                    ctx.fillStyle = root._dimNodeCol2D;
                    ctx.beginPath();
                    let queued = 0;
                    for (let i = 0; i < nLen; ++i) {
                        if (hasVisMask && visMask[i] === 0)
                            continue;
                        const isFg = (i === activeIdx || i === curNodeIdx
                            || Boolean(activeNeighbors && activeNeighbors[i])
                            || Boolean(nodes[i]?.isTagNode)
                            || ((degBuf && i < degBuf.length ? degBuf[i] : Number(nodes[i]?.degree ?? 0)) >= 10));
                        if (isFg) {
                            fgList.push(i);
                            continue;
                        }
                        const px = sxBuf[i];
                        const py = syBuf[i];
                        if (px < -cullPad || px > width + cullPad || py < -cullPad || py > height + cullPad)
                            continue;
                        const r = (baseRadBuf ? baseRadBuf[i] : 1.0) * scaleMul;
                        if (r <= fastDotMaxR2D) {
                            ctx.rect(px - r, py - r, r * 2.0, r * 2.0);
                        } else {
                            ctx.moveTo(px + r, py);
                            ctx.arc(px, py, r, 0, Math.PI * 2);
                        }
                        queued += 1;
                        if (queued === 512) {
                            ctx.fill();
                            ctx.beginPath();
                            queued = 0;
                        }
                    }
                    if (queued > 0)
                        ctx.fill();
                } else {
                    for (let i = 0; i < nLen; ++i) {
                        if (!hasVisMask || visMask[i] === 1)
                            fgList.push(i);
                    }
                }

                const fgLen = fgList.length;
                for (let oi = 0; oi < fgLen; ++oi) {
                    const i = fgList[oi];
                    const ptx = sxBuf[i];
                    const pty = syBuf[i];
                    if (ptx < -cullPad || ptx > width + cullPad || pty < -cullPad || pty > height + cullPad)
                        continue;

                    const n = nodes[i];
                    const isHovered = (i === activeIdx);
                    const isNeighbor = Boolean(activeNeighbors && activeNeighbors[i]);
                    const isCurrent = (curNodeIdx >= 0 && i === curNodeIdx);
                    const isCenter = Boolean(root.isLocal && n.hop === 0);
                    const isTagHub = Boolean(n.isTagNode);
                    const deg = root._nodeDegBuf && i < root._nodeDegBuf.length ? root._nodeDegBuf[i] : Number(n.degree ?? 0);
                    const isHub = (!root.isLocal && (isTagHub || deg >= 10));
                    const dimmed = (activeIdx >= 0 && !isHovered && !isNeighbor && !isCurrent);
                    const baseR = (hasCurNode && i === curNodeIdx)
                        ? curBaseR
                        : ((baseRadBuf && i < baseRadBuf.length) ? baseRadBuf[i] : root._nodeRadius(n, 1.0));
                    const r = Math.max(minModeR, baseR * scaleMul) * (isHovered ? 1.22 : 1.0);
                    const cached = root.resolvedNodeColors[i] || {
                        "base": acc,
                        "deg2": Qt.rgba(acc.r, acc.g, acc.b, 0.90),
                        "leaf": Qt.rgba(acc.r, acc.g, acc.b, 0.72),
                        "isOrphan": false
                    };
                    const nodeColor = cached.base;

                    const showHalo = !dimmed && (isHovered || isCurrent || isCenter || (!root.compact && isTagHub && root.zoom >= 1.2));
                    if (showHalo) {
                        ctx.beginPath();
                        ctx.arc(ptx, pty, r + (isHovered ? 2.0 : (isTagHub ? 1.3 : 1.2)) * Math.min(1.8, Math.sqrt(scaleR)), 0, Math.PI * 2);
                        ctx.fillStyle = Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, isHovered ? 0.28 : (isTagHub ? 0.16 : 0.14));
                        ctx.fill();
                    }

                    ctx.beginPath();
                    ctx.arc(ptx, pty, r, 0, Math.PI * 2);
                    if (isHovered) {
                        ctx.fillStyle = root.textColor;
                    } else if (isCurrent) {
                        ctx.fillStyle = acc;
                    } else if (root.isLocal) {
                        ctx.fillStyle = n.hop === 0
                            ? (dimmed ? Qt.rgba(acc.r, acc.g, acc.b, 0.35) : acc)
                            : (dimmed
                                ? Qt.rgba(muted.r, muted.g, muted.b, 0.18)
                                : (isNeighbor ? root.textColor : (n.hop === 1 ? cached.deg2 : cached.leaf)));
                    } else if (isHub) {
                        ctx.fillStyle = dimmed
                            ? Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, 0.24)
                            : nodeColor;
                    } else if (cached.isOrphan) {
                        ctx.fillStyle = dimmed
                            ? Qt.rgba(muted.r, muted.g, muted.b, 0.14)
                            : Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, 0.62);
                    } else {
                        ctx.fillStyle = dimmed
                            ? root._dimNodeCol2D
                            : (isNeighbor ? root.textColor : Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, deg >= 2 ? 0.94 : 0.80));
                    }
                    ctx.fill();

                    if (isHovered || isCurrent || (!root.compact && isTagHub && root.zoom >= 1.25)) {
                        ctx.lineWidth = (isHovered ? 0.95 : 0.75) * Math.min(1.6, Math.sqrt(scaleR));
                        ctx.strokeStyle = isHovered
                            ? nodeColor
                            : (isTagHub ? Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.72) : root.textColor);
                        ctx.stroke();
                    }
                }
            }

            // 4. Draw labels (unified 2D/3D priority collection with screen-space collision avoidance, font/width caching & motion throttling)
            const interactingLabels = root._zoomInteracting || root._panInteracting || root._zoomGlideActive || (mode3D && root._interacting3D);
            const degBufLbl = root._nodeDegBuf;
            const customLabelMode = root.multiModeEnabled && root.layoutMode !== "constellation";
            const modeAdaptiveLbl = customLabelMode ? (m.modeAdaptive ?? root._modeAdaptiveProfile()) : null;
            let adaptiveHubDeg = 15;
            if (customLabelMode && degBufLbl && degBufLbl.length >= nLen) {
                let maxDegL = 0;
                for (let di = 0; di < nLen; ++di) {
                    if (degBufLbl[di] > maxDegL)
                        maxDegL = degBufLbl[di];
                }
                adaptiveHubDeg = nLen <= 80
                    ? Math.max(2, Math.ceil(maxDegL * 0.52))
                    : (nLen <= 220 ? Math.max(4, Math.ceil(maxDegL * 0.55)) : Math.max(8, Math.ceil(maxDegL * 0.60)));
            }
            const labelList = [];
            for (let i = 0; i < nLen; ++i) {
                if (hasVisMask && visMask[i] === 0)
                    continue;
                const ptx = sxBuf[i];
                const pty = syBuf[i];
                if (ptx < -20 || ptx > width + 20 || pty < -20 || pty > height + 20)
                    continue;
                const n = nodes[i];
                const isHovered = (i === activeIdx);
                const isCurrent = (curNodeIdx >= 0 && i === curNodeIdx);
                const depthCullZ = (customLabelMode && nLen <= 48) ? -0.92 : -0.55;
                if (mode3D && !isHovered && !isCurrent && zdBuf[i] < depthCullZ)
                    continue;
                const isTagHub = Boolean(n.isTagNode);
                if (interactingLabels) {
                    if (isHovered || isCurrent || (!root.isPowerSaving && isTagHub))
                        labelList.push(i);
                    continue;
                }
                const isNeighbor = Boolean(activeNeighbors && activeNeighbors[i]);
                const deg = degBufLbl && i < degBufLbl.length ? degBufLbl[i] : Number(n.degree ?? 0);
                const isHub = isTagHub || Boolean(n.isHub) || deg >= (customLabelMode ? adaptiveHubDeg : 8);
                let show = false;
                if (root.isLocal) {
                    show = root.compact
                        ? (isHovered || isCurrent || n.hop === 0 || nodes.length <= 5 || root.zoom >= 1.65)
                        : (isHovered || isCurrent || n.hop === 0 || n.hop === 1 || root.zoom >= 1.35);
                } else if (root.compact) {
                    show = isHovered || (isTagHub && root.zoom >= 1.35) || (root.zoom >= 2.2 && (isCurrent || isNeighbor || isHub)) || root.zoom >= 4.0;
                } else if (activeIdx >= 0) {
                    show = isHovered || isNeighbor || isTagHub || deg >= (customLabelMode ? adaptiveHubDeg : 15);
                } else if (customLabelMode && modeAdaptiveLbl) {
                    show = (isCurrent || isTagHub || modeAdaptiveLbl.autoLabelAll || deg >= adaptiveHubDeg
                        || (root.zoom >= 1.45 && isHub)
                        || (root.zoom >= 1.90 && deg >= 2)
                        || root.zoom >= 2.45);
                } else {
                    show = (isCurrent || isTagHub || deg >= 15 || nodes.length <= 36
                        || (root.zoom >= 1.65 && isHub)
                        || (root.zoom >= 2.15 && deg >= 2)
                        || root.zoom >= 2.8);
                }
                if (show)
                    labelList.push(i);
            }
            if (labelList.length > 1) {
                if (mode3D) {
                    labelList.sort((a, b) => {
                        const pa = (a === activeIdx ? 2 : (a === curNodeIdx ? 1 : 0));
                        const pb = (b === activeIdx ? 2 : (b === curNodeIdx ? 1 : 0));
                        if (pa !== pb)
                            return pb - pa;
                        return zdBuf[b] - zdBuf[a];
                    });
                } else {
                    labelList.sort((a, b) => {
                        const sa = (a === activeIdx ? 1000000 : 0) + (a === curNodeIdx ? 500000 : 0)
                            + (Boolean(nodes[a]?.isTagNode) ? 100000 : 0) + (degBufLbl ? degBufLbl[a] : 0);
                        const sb = (b === activeIdx ? 1000000 : 0) + (b === curNodeIdx ? 500000 : 0)
                            + (Boolean(nodes[b]?.isTagNode) ? 100000 : 0) + (degBufLbl ? degBufLbl[b] : 0);
                        return sb - sa;
                    });
                }
            }
            const placedLabels = (root._lastGuidePillBoxes && root._lastGuidePillBoxes.length > 0)
                ? root._lastGuidePillBoxes.slice()
                : [];
            const maxLabels = customLabelMode && modeAdaptiveLbl
                ? (interactingLabels ? 16 : modeAdaptiveLbl.maxLabels)
                : (mode3D
                    ? (interactingLabels ? 18 : 48)
                    : (interactingLabels ? 18 : 56));
            let drawnLabels = 0;
            let lastFontStr = "";
            const lwCache = root._labelWidthCache;
            const labelCount = labelList.length;
            for (let step = 0; step < labelCount; ++step) {
                const i = labelList[step];
                const n = nodes[i];
                const ptx = sxBuf[i];
                const pty = syBuf[i];
                const isHovered = (i === activeIdx);
                const isCurrent = (curNodeIdx >= 0 && i === curNodeIdx);
                if (!isHovered && !isCurrent && drawnLabels >= maxLabels)
                    continue;
                const isTagHub = Boolean(n.isTagNode);
                const depthScale = mode3D ? scBuf[i] : 1.0;
                const depthFade = mode3D ? Math.max(0.38, Math.min(1.0, 0.78 + zdBuf[i] * 0.34)) : 1.0;
                const baseR = (hasCurNode && i === curNodeIdx)
                    ? curBaseR
                    : ((baseRadBuf && i < baseRadBuf.length) ? baseRadBuf[i] : root._nodeRadius(n, 1.0));
                const r = baseR * scaleMul * depthScale;
                const rawTitle = String(n.title ?? "");
                const maxLen = isHovered ? 42 : (root.compact ? 22 : (root.zoom >= 5.0 ? 36 : 26));
                const label = rawTitle.length > maxLen ? (rawTitle.substring(0, maxLen - 1) + "…") : rawTitle;

                const zoomFontBoost = root.zoom > 1.5 ? Math.min(3.5, Math.log2(root.zoom) * 0.9) : 0.0;
                const fontPx = Math.round(Math.max(10, Math.min(16, ((isTagHub || isHovered ? 12 : 11) + zoomFontBoost) * (mode3D ? Math.max(0.84, Math.min(1.18, depthScale)) : 1.0))));
                const fontStr = (isHovered || isCurrent || isTagHub || (root.isLocal && n.hop === 0) || Boolean(n.isHub) || (degBufLbl ? degBufLbl[i] : 0) >= 8)
                    ? ("bold " + fontPx + "px sans-serif")
                    : (fontPx + "px sans-serif");
                if (fontStr !== lastFontStr) {
                    ctx.font = fontStr;
                    lastFontStr = fontStr;
                }
                const cacheKey = fontStr + "|" + label;
                let textW = lwCache[cacheKey];
                if (textW === undefined) {
                    textW = ctx.measureText(label).width;
                    if (root._labelWidthCacheCount >= 2048) {
                        root._labelWidthCache = ({});
                        root._labelWidthCacheCount = 0;
                    }
                    root._labelWidthCache[cacheKey] = textW;
                    root._labelWidthCacheCount += 1;
                }
                const lx = Math.max(4, Math.min(width - textW - 4, ptx - textW * 0.5));
                const rawLy = pty + r + 13;
                const ly = (rawLy > height - 6)
                    ? Math.max(14, pty - r - 6)
                    : Math.max(14, Math.min(height - 6, rawLy));

                if (!isHovered && !isCurrent) {
                    const bx0 = lx - 4;
                    const by0 = ly - fontPx - 2;
                    const bx1 = lx + textW + 4;
                    const by1 = ly + 4;
                    let collides = false;
                    for (let pl = 0; pl < placedLabels.length; ++pl) {
                        const pb = placedLabels[pl];
                        if (!(bx1 < pb.x0 || bx0 > pb.x1 || by1 < pb.y0 || by0 > pb.y1)) {
                            collides = true;
                            break;
                        }
                    }
                    if (collides)
                        continue;
                    placedLabels.push({ "x0": bx0, "y0": by0, "x1": bx1, "y1": by1 });
                } else {
                    placedLabels.push({ "x0": lx - 4, "y0": ly - fontPx - 2, "x1": lx + textW + 4, "y1": ly + 4 });
                }

                if (isHovered || isTagHub || customLabelMode) {
                    ctx.fillStyle = Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, isHovered ? 0.92 : (customLabelMode ? 0.74 : 0.76));
                    ctx.fillRect(lx - 5, ly - fontPx, textW + 10, fontPx + 5);
                }

                const nodeCol = root.resolvedNodeColors[i]?.base ?? acc;
                ctx.fillStyle = isHovered
                    ? root.textColor
                    : (isTagHub
                        ? Qt.rgba(nodeCol.r, nodeCol.g, nodeCol.b, depthFade)
                        : (isCurrent ? acc : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, depthFade)));
                ctx.fillText(label, lx, ly);
                drawnLabels += 1;
            }
            if (root.electricCurrentActive && !(mode3D && root._interacting3D) && root.lastElectricArcCount === 0)
                root._maybeRepaintElectric(false);
        }
    }

    // ─── Traveling Dot Pulse Overlay Canvas (Perceptibility-gated: hidden when zoomed out / too small to see) ───
    Canvas {
        id: electricCanvas
        anchors.fill: parent
        antialiasing: true
        renderTarget: Canvas.Image
        renderStrategy: Quickshell.env("QT_QUICK_BACKEND") === "software" ? Canvas.Immediate : Canvas.Threaded
        visible: root.electricCurrentEnabled && (root.electricCurrentActive || (!root.hostSettled && root.electricPaintCount > 0))

        function _drawTravelDot(ctx, cx, cy, nx, ny, rCenter, rNote, col, roundTripT, compactScale, fadeAlpha) {
            const alpha = Math.max(0.0, Math.min(1.0, fadeAlpha));
            if (alpha < 0.16) return false;
            const fullDx = nx - cx;
            const fullDy = ny - cy;
            const fullDist = Math.sqrt(fullDx * fullDx + fullDy * fullDy);
            const padA = Math.max(0.8, rCenter * 0.75);
            const padB = Math.max(0.8, rNote * 0.75);
            const span = fullDist - padA - padB;
            // Require a genuinely visible travel span (>= 16px) so cramped zoomed-out edges stay clean
            if (span < 16.0) return false;

            const minNoteR = Math.min(rCenter, rNote);
            // Check un-clamped natural pulse radius: hide sub-pixel dots the human eye cannot see
            const naturalDotR = Math.min(minNoteR * 0.44, 1.32 * compactScale);
            if (naturalDotR < 0.52) return false;

            const ux = fullDx / fullDist;
            const uy = fullDy / fullDist;
            const startX = cx + ux * padA;
            const startY = cy + uy * padA;
            const endX = nx - ux * padB;
            const endY = ny - uy * padB;

            // Round-trip progress: 0 -> 1 (center -> note) -> 0 (note -> center) before switching to next note
            const rawTri = roundTripT < 0.5 ? (roundTripT * 2.0) : ((1.0 - roundTripT) * 2.0);
            const u = rawTri * rawTri * (3.0 - 2.0 * rawTri);
            const px = startX + (endX - startX) * u;
            const py = startY + (endY - startY) * u;

            const dotR = naturalDotR;
            const haloR = Math.min(Math.max(0.45, minNoteR) * 0.80, dotR * 1.95);

            ctx.beginPath();
            ctx.arc(px, py, haloR, 0, Math.PI * 2);
            ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.30 * alpha);
            ctx.fill();

            ctx.beginPath();
            ctx.arc(px, py, dotR, 0, Math.PI * 2);
            ctx.fillStyle = Qt.rgba(
                Math.min(1.0, col.r * 0.35 + 0.65),
                Math.min(1.0, col.g * 0.35 + 0.65),
                Math.min(1.0, col.b * 0.35 + 0.65),
                0.94 * alpha
            );
            ctx.fill();
            return true;
        }

        onPaint: {
            if (!root.electricCurrentActive) return;
            if (width < 10 || height < 10) return;
            const ctx = getContext("2d");
            if (!ctx) return;
            ctx.clearRect(0, 0, width, height);
            if (root.is3D && root._interacting3D) {
                root.lastElectricArcCount = 0;
                return;
            }
            root.electricPaintCount += 1;

            const nodes = root.graphData?.nodes;
            const sxBuf = root._screenXBuf;
            const syBuf = root._screenYBuf;
            const scBuf = root._screenScaleBuf;
            const baseRadBuf = root._baseRadBuf;
            const degBuf = root._nodeDegBuf;
            const eSrc = root._edgeSrcBuf;
            const eDst = root._edgeDstBuf;
            const isOrph = root._isOrphanBuf;
            const eLen = root.resolvedEdges.length;
            if (!nodes || !sxBuf || !syBuf || !eSrc || !eDst || eLen <= 0) {
                root.lastElectricArcCount = 0;
                root._electricHasVisibleEdges = false;
                return;
            }

            const compactScale = root.compact ? 0.74 : 0.95;
            const activeIdx = root.draggedIndex >= 0 ? root.draggedIndex : root.hoveredIndex;
            const acc = root.accentColor;
            const m = root._viewportMetrics();
            const scaleMul = m.sizeScale * root._zoomRadiusScale(root.zoom);
            const mode3D = root.is3D;

            const zdBuf = root._screenDepthBuf;
            const nodeScreenRadius = function(idx) {
                const b = (baseRadBuf && idx < baseRadBuf.length) ? baseRadBuf[idx] : 1.4;
                const d = (mode3D && scBuf && idx < scBuf.length) ? scBuf[idx] : 1.0;
                return Math.max(0.0, b * scaleMul * d);
            };
            const depthAttenuation = function(sIdx, tIdx) {
                if (!mode3D || !zdBuf) return 1.0;
                const avgZ = (zdBuf[sIdx] + zdBuf[tIdx]) * 0.5;
                return Math.max(0.24, Math.min(1.0, 0.68 + avgZ * 0.42));
            };
            const visMask = root._nodeVisibleBuf;
            const hasVisMask = Boolean(visMask && nodes && visMask.length >= nodes.length);
            const edgeVisible = function(e) {
                const sIdx = eSrc[e];
                const tIdx = eDst[e];
                if (hasVisMask && (visMask[sIdx] === 0 || visMask[tIdx] === 0)) return false;
                if (isOrph && (isOrph[sIdx] === 1 || isOrph[tIdx] === 1)) return false;
                if (mode3D && scBuf && Math.min(scBuf[sIdx], scBuf[tIdx]) < 0.74) return false;
                const x0 = sxBuf[sIdx], y0 = syBuf[sIdx];
                const x1 = sxBuf[tIdx], y1 = syBuf[tIdx];
                if ((x0 < -16 && x1 < -16) || (x0 > width + 16 && x1 > width + 16)
                        || (y0 < -16 && y1 < -16) || (y0 > height + 16 && y1 > height + 16))
                    return false;
                const rA = nodeScreenRadius(sIdx);
                const rB = nodeScreenRadius(tIdx);
                if (Math.min(rA, rB) * 0.44 < 0.52)
                    return false;
                const dx = x1 - x0;
                const dy = y1 - y0;
                const minDist = rA * 0.75 + rB * 0.75 + 16.0;
                return (dx * dx + dy * dy) >= (minDist * minDist);
            };
            const hubScore = function(idx) {
                const n = nodes[idx];
                const d = (degBuf && idx < degBuf.length) ? degBuf[idx] : Number(n?.degree ?? 0);
                return (Boolean(n?.isTagNode) ? 100000 : 0) + d;
            };

            let drawn = 0;
            if (root.isLocal) {
                // Local Graph: strictly 1 circular dot gliding center -> note -> center, then switching notes
                const cycle = root._electricPhase * 0.26;
                const gen = Math.floor(cycle);
                const localT = cycle - gen;
                const fadeAlpha = 0.45 + 0.55 * Math.sin(localT * Math.PI);
                let chosenEdge = -1;
                let centerIdx = -1;
                let noteIdx = -1;

                if (activeIdx >= 0) {
                    const inc = [];
                    for (let e = 0; e < eLen; ++e) {
                        if ((eSrc[e] === activeIdx || eDst[e] === activeIdx) && edgeVisible(e))
                            inc.push(e);
                    }
                    if (inc.length > 0) {
                        chosenEdge = inc[gen % inc.length];
                        centerIdx = activeIdx;
                        noteIdx = eSrc[chosenEdge] === activeIdx ? eDst[chosenEdge] : eSrc[chosenEdge];
                    }
                }
                if (chosenEdge < 0) {
                    const hubCands = [];
                    const fallbackCands = [];
                    for (let e = 0; e < eLen; ++e) {
                        if (!edgeVisible(e)) continue;
                        const s = eSrc[e], t = eDst[e];
                        if ((nodes[s]?.hop ?? 99) === 0 || (nodes[t]?.hop ?? 99) === 0)
                            hubCands.push(e);
                        else
                            fallbackCands.push(e);
                    }
                    const pool = hubCands.length > 0 ? hubCands : fallbackCands;
                    if (pool.length > 0) {
                        chosenEdge = pool[gen % pool.length];
                        const s = eSrc[chosenEdge], t = eDst[chosenEdge];
                        const sHop = Number(nodes[s]?.hop ?? 99);
                        const tHop = Number(nodes[t]?.hop ?? 99);
                        if (tHop < sHop || (tHop === sHop && hubScore(t) > hubScore(s))) {
                            centerIdx = t; noteIdx = s;
                        } else {
                            centerIdx = s; noteIdx = t;
                        }
                    }
                }
                if (chosenEdge >= 0 && centerIdx >= 0 && noteIdx >= 0) {
                    const col = root.resolvedNodeColors[noteIdx]?.base ?? root.resolvedNodeColors[centerIdx]?.base ?? acc;
                    if (_drawTravelDot(ctx, sxBuf[centerIdx], syBuf[centerIdx], sxBuf[noteIdx], syBuf[noteIdx],
                            nodeScreenRadius(centerIdx), nodeScreenRadius(noteIdx),
                            col, localT, compactScale, fadeAlpha)) {
                        drawn = 1;
                    }
                }
            } else {
                // Vault Graph: strictly 1 circular dot per cluster gliding hub center -> note -> hub center
                const buckets = root._clusterEdgeBuckets;
                if (!root._clusterHubEdges || root._clusterHubEdges.length !== buckets.length) {
                    const built = new Array(buckets.length);
                    for (let b = 0; b < buckets.length; ++b) {
                        const be = buckets[b].edges;
                        let bestHub = -1;
                        let bestSc = -1;
                        for (let k = 0; k < be.length; ++k) {
                            const e = be[k];
                            const s = eSrc[e], t = eDst[e];
                            const scS = hubScore(s);
                            if (scS > bestSc) { bestSc = scS; bestHub = s; }
                            const scT = hubScore(t);
                            if (scT > bestSc) { bestSc = scT; bestHub = t; }
                        }
                        const hEdges = [];
                        if (bestHub >= 0) {
                            for (let k = 0; k < be.length; ++k) {
                                const e = be[k];
                                if (eSrc[e] === bestHub || eDst[e] === bestHub)
                                    hEdges.push(e);
                            }
                        }
                        built[b] = {
                            "hubIdx": bestHub,
                            "edges": hEdges.length > 0 ? new Int32Array(hEdges) : be
                        };
                    }
                    root._clusterHubEdges = built;
                }
                const hubBuckets = root._clusterHubEdges;
                for (let b = 0; b < hubBuckets.length; ++b) {
                    const hb = hubBuckets[b];
                    const bEdges = hb.edges;
                    if (!bEdges || bEdges.length === 0)
                        continue;
                    const cycle = root._electricPhase * 0.26 + b * 0.31;
                    const gen = Math.floor(cycle);
                    const localT = cycle - gen;
                    const fadeAlpha = 0.42 + 0.58 * Math.sin(localT * Math.PI);
                    let chosenEdge = -1;
                    let centerIdx = -1;
                    let noteIdx = -1;

                    if (activeIdx >= 0) {
                        const rawAll = buckets[b].edges;
                        const activeInc = [];
                        for (let k = 0; k < rawAll.length; ++k) {
                            const e = rawAll[k];
                            if ((eSrc[e] === activeIdx || eDst[e] === activeIdx) && edgeVisible(e))
                                activeInc.push(e);
                        }
                        if (activeInc.length > 0) {
                            chosenEdge = activeInc[gen % activeInc.length];
                            centerIdx = activeIdx;
                            noteIdx = eSrc[chosenEdge] === activeIdx ? eDst[chosenEdge] : eSrc[chosenEdge];
                        }
                    }
                    if (chosenEdge < 0) {
                        const bLen = bEdges.length;
                        for (let off = 0; off < bLen; ++off) {
                            const cand = bEdges[(gen + off) % bLen];
                            if (edgeVisible(cand)) {
                                chosenEdge = cand;
                                const s = eSrc[cand], t = eDst[cand];
                                if (t === hb.hubIdx || (s !== hb.hubIdx && hubScore(t) > hubScore(s))) {
                                    centerIdx = t; noteIdx = s;
                                } else {
                                    centerIdx = s; noteIdx = t;
                                }
                                break;
                            }
                        }
                    }
                    if (chosenEdge >= 0 && centerIdx >= 0 && noteIdx >= 0) {
                        const col = root.resolvedNodeColors[noteIdx]?.base ?? root.resolvedNodeColors[centerIdx]?.base ?? acc;
                        if (_drawTravelDot(ctx, sxBuf[centerIdx], syBuf[centerIdx], sxBuf[noteIdx], syBuf[noteIdx],
                                nodeScreenRadius(centerIdx), nodeScreenRadius(noteIdx),
                                col, localT, compactScale, fadeAlpha * depthAttenuation(centerIdx, noteIdx))) {
                            drawn += 1;
                        }
                    }
                }
            }
            root.lastElectricArcCount = drawn;
            // Auto-pause electricAnimTimer at 0% CPU whenever zero edges are human-eye perceptible
            if (drawn > 0) {
                root._electricHasVisibleEdges = true;
            } else {
                root._electricEmptyViewSig = root._currentElectricViewSig();
                root._lastElectricEmptyProbeMs = Date.now();
                root._electricHasVisibleEdges = false;
            }
        }
    }

    MouseArea {
        id: graphMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: {
            if (root.draggedIndex >= 0 || pressed)
                return Qt.ClosedHandCursor;
            if (root.hoveredIndex >= 0)
                return Qt.PointingHandCursor;
            return Qt.OpenHandCursor;
        }

        property real pressX: 0
        property real pressY: 0
        property real lastX: 0
        property real lastY: 0
        property bool movedSignificantly: false
        property bool panOverride: false

        onPressed: mouse => {
            pressX = mouse.x;
            pressY = mouse.y;
            lastX = mouse.x;
            lastY = mouse.y;
            movedSignificantly = false;
            panOverride = (mouse.button === Qt.MiddleButton || mouse.button === Qt.RightButton) || Boolean(mouse.modifiers & Qt.ShiftModifier);
            if (root.autoRotate3D)
                root.autoRotate3D = false;
            root._cancelZoomGlide();
            root._velYaw = 0.0;
            root._velPitch = 0.0;
            const hit = root.findNodeAtScreen(mouse.x, mouse.y);
            root.draggedIndex = (!root.is3D && !panOverride) ? hit : -1;
            root.hoveredIndex = hit;
            root.requestPaint();
        }

        onPositionChanged: mouse => {
            if (!pressed) {
                if (root._zoomInteracting || root._zoomGlideActive)
                    return;
                const nowMs = Date.now();
                if (nowMs - root._lastHoverProbeMs < 16)
                    return;
                root._lastHoverProbeMs = nowMs;
                const hit = root.findNodeAtScreen(mouse.x, mouse.y);
                if (hit !== root.hoveredIndex) {
                    root.hoveredIndex = hit;
                    root.scheduleMotionPaint();
                }
                return;
            }

            const totalDx = mouse.x - pressX;
            const totalDy = mouse.y - pressY;
            if (totalDx * totalDx + totalDy * totalDy > 25)
                movedSignificantly = true;

            const stepDx = mouse.x - lastX;
            const stepDy = mouse.y - lastY;
            lastX = mouse.x;
            lastY = mouse.y;

            if (root.is3D && !panOverride) {
                // Viewport-calibrated zoom-compensated 3D orbit (calm, controllable pixel speed at every zoom level)
                if (root.autoRotate3D && movedSignificantly)
                    root.autoRotate3D = false;
                root.mark3DInteracting();
                const m3 = root._viewportMetrics();
                const orbitSpeed = 1.0 / Math.max(150.0, m3.radius3D * 1.45 * Math.max(1.0, root.zoom));
                const dYaw = stepDx * orbitSpeed;
                const dPitch = stepDy * orbitSpeed;
                root.rotYaw += dYaw;
                root.rotPitch = Math.max(-1.42, Math.min(1.42, root.rotPitch + dPitch));
                root._velYaw = dYaw * 0.48;
                root._velPitch = dPitch * 0.48;
                root.scheduleMotionPaint();
            } else if (root.draggedIndex >= 0 && root.draggedIndex < root.nodePositions.length) {
                const norm = root._normalizedFromScreen(mouse.x, mouse.y);
                const prevX = (root._active2DXBuf && root.draggedIndex < root._active2DXBuf.length)
                    ? root._active2DXBuf[root.draggedIndex] : root.nodePositions[root.draggedIndex].x;
                const prevY = (root._active2DYBuf && root.draggedIndex < root._active2DYBuf.length)
                    ? root._active2DYBuf[root.draggedIndex] : root.nodePositions[root.draggedIndex].y;
                const ndx = norm.x - prevX;
                const ndy = norm.y - prevY;
                if (root.layoutMode === "constellation") {
                    root.nodePositions[root.draggedIndex] = { "x": norm.x, "y": norm.y, "z": root.nodePositions[root.draggedIndex].z ?? 0.5 };
                    if (root._normXBuf && root.draggedIndex < root._normXBuf.length) {
                        root._normXBuf[root.draggedIndex] = norm.x;
                        root._normYBuf[root.draggedIndex] = norm.y;
                    }
                }
                if (root._active2DXBuf && root.draggedIndex < root._active2DXBuf.length) {
                    root._active2DXBuf[root.draggedIndex] = norm.x;
                    root._active2DYBuf[root.draggedIndex] = norm.y;
                }

                const neighbors = root._neighborsFor(root.draggedIndex);
                if (neighbors) {
                    const nKeys = Object.keys(neighbors);
                    for (let k = 0; k < nKeys.length; ++k) {
                        const nIdx = Number(nKeys[k]);
                        if (nIdx >= 0 && nIdx < root.nodePositions.length && nIdx !== root.draggedIndex) {
                            const npX = (root._active2DXBuf && nIdx < root._active2DXBuf.length)
                                ? root._active2DXBuf[nIdx] : root.nodePositions[nIdx].x;
                            const npY = (root._active2DYBuf && nIdx < root._active2DYBuf.length)
                                ? root._active2DYBuf[nIdx] : root.nodePositions[nIdx].y;
                            const nx = Math.max(0.03, Math.min(0.97, npX + ndx * 0.22));
                            const ny = Math.max(0.03, Math.min(0.97, npY + ndy * 0.22));
                            if (root.layoutMode === "constellation") {
                                root.nodePositions[nIdx] = { "x": nx, "y": ny, "z": root.nodePositions[nIdx].z ?? 0.5 };
                                if (root._normXBuf && nIdx < root._normXBuf.length) {
                                    root._normXBuf[nIdx] = nx;
                                    root._normYBuf[nIdx] = ny;
                                }
                            }
                            if (root._active2DXBuf && nIdx < root._active2DXBuf.length) {
                                root._active2DXBuf[nIdx] = nx;
                                root._active2DYBuf[nIdx] = ny;
                            }
                        }
                    }
                }
                root.scheduleMotionPaint();
            } else {
                // Exact 1:1 screen-pixel pan (stays locked to pointer at any zoom level, zero speed explosion)
                if (root.is3D)
                    root.mark3DInteracting();
                else
                    root.markPanInteracting();
                root.panX += stepDx;
                root.panY += stepDy;
                root.scheduleMotionPaint();
            }
        }

        onReleased: mouse => {
            const wasDraggingNode = root.draggedIndex;
            root.draggedIndex = -1;
            if (!movedSignificantly) {
                root._velYaw = 0.0;
                root._velPitch = 0.0;
                root._interacting3D = false;
                const hit = wasDraggingNode >= 0 ? wasDraggingNode : root.findNodeAtScreen(mouse.x, mouse.y);
                const g = root.graphData;
                if (hit >= 0 && g && Array.isArray(g.nodes) && hit < g.nodes.length) {
                    root._focusedNodeIndex = hit;
                    root.nodeActivated(g.nodes[hit]);
                } else {
                    root._focusedNodeIndex = -1;
                }
            } else if (root.is3D && Math.abs(root._velYaw) <= 0.00035 && Math.abs(root._velPitch) <= 0.00035) {
                root._interacting3D = false;
            }
            root.requestPaint();
        }

        onExited: {
            if (!pressed && root.hoveredIndex !== -1) {
                root.hoveredIndex = -1;
                root.requestPaint();
            }
        }

        onWheel: wheel => {
            const delta = Math.max(-180, Math.min(180, wheel.angleDelta.y));
            if (delta === 0)
                return;
            if (root.autoRotate3D)
                root.autoRotate3D = false;
            if (root.is3D)
                root.mark3DInteracting();
            const factor = Math.pow(1.0018, delta);
            if (root._reduceAnimations) {
                root.zoomBy(factor, wheel.x, wheel.y, true);
                wheel.accepted = true;
                return;
            }
            const maxZoom = root.compact ? 14.0 : 32.0;
            const base = root._zoomGlideActive ? root._zoomTarget : root.zoom;
            const target = Math.max(0.35, Math.min(maxZoom, base * factor));
            root._zoomTarget = target;
            root._zoomPivotX = wheel.x;
            root._zoomPivotY = wheel.y;
            const firstZoom = Math.exp(Math.log(Math.max(0.35, root.zoom)) + (Math.log(target) - Math.log(Math.max(0.35, root.zoom))) * 0.35);
            root.zoomBy(firstZoom / root.zoom, wheel.x, wheel.y, true);
            root._zoomGlideActive = Math.abs(Math.log(target) - Math.log(Math.max(0.35, root.zoom))) >= 0.0025;
            wheel.accepted = true;
        }
    }

    // Top-center 5-Mode Layout Switcher Bar (Expanded Main Workspace Vault Graph ONLY; leaves corner pan/orbit zones clear)
    Rectangle {
        id: nexusGraphLayoutModeBar
        objectName: "nexusGraphLayoutModeBar"
        readonly property real _rightLimit: graphFilterHud.visible
            ? (graphFilterHud.x - 8)
            : (root.width - 10)
        visible: root.multiModeEnabled && root.width >= 380 && (!root._filterPanelOpen || root.width >= 560)
        x: Math.max(84, Math.min(Math.round((root.width - width) * 0.5), Math.round(_rightLimit - width)))
        y: 10
        z: 20
        readonly property bool showLabels: root.width >= 760
        implicitWidth: modeBarRow.implicitWidth + 6
        implicitHeight: 28
        radius: 8
        color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.90)
        border.width: 1
        border.color: root.borderSubtle

        RowLayout {
            id: modeBarRow
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: [
                    { "id": "constellation", "label": "Constellation", "icon": "hub" },
                    { "id": "cortex", "label": "Cortex", "icon": "psychology" },
                    { "id": "radial", "label": "Radial", "icon": "donut_large" },
                    { "id": "timeline", "label": "Timeline", "icon": "timeline" }
                ]
                delegate: Rectangle {
                    id: layoutModePill
                    required property var modelData
                    readonly property bool active: root.layoutMode === modelData.id
                    Layout.preferredHeight: 22
                    Layout.preferredWidth: nexusGraphLayoutModeBar.showLabels
                        ? (layoutPillContent.implicitWidth + 14)
                        : 26
                    radius: 6
                    color: active ? root.accentColor : "transparent"

                    Row {
                        id: layoutPillContent
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: layoutModePill.modelData.icon
                            iconSize: 13
                            color: layoutModePill.active
                                ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                                : root.subtextColor
                        }
                        StyledText {
                            visible: nexusGraphLayoutModeBar.showLabels
                            anchors.verticalCenter: parent.verticalCenter
                            text: layoutModePill.modelData.label
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: layoutModePill.active
                                ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                                : root.subtextColor
                        }
                    }

                    MouseArea {
                        id: layoutModeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.setLayoutMode(layoutModePill.modelData.id)
                    }

                    StyledToolTip {
                        useParentHover: false
                        extraVisibleCondition: layoutModeMouse.containsMouse && !nexusGraphLayoutModeBar.showLabels
                        text: layoutModePill.modelData.label
                    }
                }
            }
        }
    }

    // Top-right collapsible Graph Filter / Search / Folder Color / Saved Presets HUD (expanded Vault Graph only)
    ColumnLayout {
        id: graphFilterHud
        visible: !root.compact && !root.isLocal && root.width >= 360
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 6
        z: 20

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: 4

            Rectangle {
                implicitWidth: filterToggleRow.implicitWidth + 14
                implicitHeight: 26
                radius: 6
                color: (root._filterPanelOpen || root._hasActiveFilters)
                    ? root.accentColor
                    : Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.90)
                border.width: (root._filterPanelOpen || root._hasActiveFilters) ? 0 : 1
                border.color: root.borderSubtle

                Row {
                    id: filterToggleRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "tune"
                        iconSize: 13
                        color: (root._filterPanelOpen || root._hasActiveFilters)
                            ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                            : root.subtextColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root._hasActiveFilters && root.matchedNodeCount >= 0
                            ? `Filter (${root.matchedNodeCount})`
                            : "Filter"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: (root._filterPanelOpen || root._hasActiveFilters)
                            ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                            : root.subtextColor
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root._filterPanelOpen = !root._filterPanelOpen
                }
            }
        }

        Rectangle {
            id: graphFilterDrawer
            visible: root._filterPanelOpen
            Layout.alignment: Qt.AlignRight
            Layout.preferredWidth: Math.min(268, Math.max(210, root.width - 24))
            Layout.preferredHeight: filterDrawerCol.implicitHeight + 16
            radius: 8
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.95)
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: filterDrawerCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6

                // Quick search / jump-to-node input
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    radius: 5
                    color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.06)
                    border.width: 1
                    border.color: graphSearchInput.activeFocus ? root.accentColor : root.borderSubtle

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 4
                        MaterialSymbol {
                            text: "search"
                            iconSize: 13
                            color: root.subtextColor
                        }
                        TextInput {
                            id: graphSearchInput
                            Layout.fillWidth: true
                            color: root.textColor
                            font.pixelSize: 11
                            clip: true
                            selectByMouse: true
                            Component.onCompleted: text = root.filterQuery
                            onTextChanged: if (root.filterQuery !== text) root.filterQuery = text
                            onAccepted: root.focusNodeByQuery(text)
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Find or filter node..."
                                font.pixelSize: 10
                                color: root.subtextColor
                                visible: graphSearchInput.text.length === 0 && !graphSearchInput.activeFocus
                            }
                        }
                    }
                }

                // Folder & Tag filter inputs
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        radius: 5
                        color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.06)
                        border.width: 1
                        border.color: root.borderSubtle
                        TextInput {
                            id: graphFolderInput
                            anchors.fill: parent
                            anchors.margins: 4
                            verticalAlignment: Text.AlignVCenter
                            color: root.textColor
                            font.pixelSize: 10
                            clip: true
                            Component.onCompleted: text = root.filterFolder
                            onTextChanged: if (root.filterFolder !== text) root.filterFolder = text
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Folder..."
                                font.pixelSize: 10
                                color: root.subtextColor
                                visible: parent.text.length === 0 && !parent.activeFocus
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        radius: 5
                        color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.06)
                        border.width: 1
                        border.color: root.borderSubtle
                        TextInput {
                            id: graphTagInput
                            anchors.fill: parent
                            anchors.margins: 4
                            verticalAlignment: Text.AlignVCenter
                            color: root.textColor
                            font.pixelSize: 10
                            clip: true
                            Component.onCompleted: text = root.filterTag
                            onTextChanged: if (root.filterTag !== text) root.filterTag = text
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "#Tag..."
                                font.pixelSize: 10
                                color: root.subtextColor
                                visible: parent.text.length === 0 && !parent.activeFocus
                            }
                        }
                    }
                }

                // Visibility chips & Preset save/clear
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: orphTxt.implicitWidth + 10
                        radius: 4
                        color: root.hideOrphans ? root.accentColor : "transparent"
                        border.width: 1
                        border.color: root.hideOrphans ? root.accentColor : root.borderSubtle
                        StyledText {
                            id: orphTxt
                            anchors.centerIn: parent
                            text: "No Orphans"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            color: root.hideOrphans ? (Appearance.colors?.colOnPrimary ?? "#0b1114") : root.subtextColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.hideOrphans = !root.hideOrphans
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: tagChipTxt.implicitWidth + 10
                        radius: 4
                        color: root.hideTagNodes ? root.accentColor : "transparent"
                        border.width: 1
                        border.color: root.hideTagNodes ? root.accentColor : root.borderSubtle
                        StyledText {
                            id: tagChipTxt
                            anchors.centerIn: parent
                            text: "Notes Only"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            color: root.hideTagNodes ? (Appearance.colors?.colOnPrimary ?? "#0b1114") : root.subtextColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.hideTagNodes = !root.hideTagNodes
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        visible: root._hasActiveFilters
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: clrTxt.implicitWidth + 10
                        radius: 4
                        color: "transparent"
                        border.width: 1
                        border.color: root.borderSubtle
                        StyledText {
                            id: clrTxt
                            anchors.centerIn: parent
                            text: "Clear"
                            font.pixelSize: 9
                            color: root.subtextColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.filterQuery = "";
                                root.filterFolder = "";
                                root.filterTag = "";
                                root.hideOrphans = false;
                                root.hideTagNodes = false;
                                root.colorByMode = "cluster";
                                root._recomputeFilterMask();
                                root._rebuildNodeColors();
                                root._projCacheValid = false;
                                root.requestPaint();
                            }
                        }
                    }
                }

                // Saved View Presets
                RowLayout {
                    visible: Boolean(root.workspace?.nexus)
                    Layout.fillWidth: true
                    spacing: 4
                    StyledText {
                        text: "Presets:"
                        font.pixelSize: 9
                        color: root.subtextColor
                    }
                    Repeater {
                        model: root.workspace?.nexus?.savedGraphPresets ?? []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: presetTxt.implicitWidth + 10
                            radius: 4
                            color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.08)
                            StyledText {
                                id: presetTxt
                                anchors.centerIn: parent
                                text: String(modelData.name ?? ("V" + (index + 1)))
                                font.pixelSize: 9
                                color: root.textColor
                            }
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton && root.workspace?.nexus) {
                                        root.workspace.nexus.deleteGraphPreset(String(modelData?.name ?? ""));
                                    } else {
                                        root.applyFilterPreset(modelData);
                                    }
                                }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        Layout.preferredHeight: 20
                        Layout.preferredWidth: savePresetTxt.implicitWidth + 10
                        radius: 4
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                        StyledText {
                            id: savePresetTxt
                            anchors.centerIn: parent
                            text: "+ Save"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            color: root.accentColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const nx = root.workspace?.nexus;
                                if (nx && typeof nx.saveGraphPreset === "function") {
                                    const name = root.filterTag ? ("#" + root.filterTag) : (root.filterFolder || ("View " + ((nx.savedGraphPresets?.length ?? 0) + 1)));
                                    nx.saveGraphPreset({
                                        "name": name,
                                        "renderMode": root.renderMode,
                                        "layoutMode": root.layoutMode,
                                        "zoom": root.zoom,
                                        "panX": root.panX,
                                        "panY": root.panY,
                                        "rotYaw": root.rotYaw,
                                        "rotPitch": root.rotPitch,
                                        "filterQuery": root.filterQuery,
                                        "filterFolder": root.filterFolder,
                                        "filterTag": root.filterTag,
                                        "hideOrphans": root.hideOrphans,
                                        "hideTagNodes": root.hideTagNodes,
                                        "colorByMode": root.colorByMode
                                    });
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Bottom-left Compact Mode & Node Insight Pill (Expanded Main Workspace Vault Graph ONLY)
    Rectangle {
        id: nexusGraphInsightPill
        objectName: "nexusGraphInsightPill"
        visible: root.multiModeEnabled && root.width >= 420 && insightTxt.text.length > 0
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 10
        z: 20
        readonly property int maxAllowedWidth: Math.max(120, Math.round(root.width - zoomControlsBar.width - 36))
        implicitWidth: Math.min(maxAllowedWidth, insightRow.implicitWidth + 16)
        implicitHeight: 24
        radius: 6
        color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.88)
        border.width: 1
        border.color: root.borderSubtle

        RowLayout {
            id: insightRow
            anchors.centerIn: parent
            width: Math.min(parent.width - 14, implicitWidth)
            spacing: 5
            MaterialSymbol {
                text: GraphLayouts.MODE_META[root.layoutMode]?.icon ?? "hub"
                iconSize: 12
                color: root.accentColor
            }
            StyledText {
                id: insightTxt
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: {
                    const g = root.graphData;
                    const nodes = g?.nodes ?? [];
                    const idx = root.hoveredIndex >= 0 ? root.hoveredIndex : root._focusedNodeIndex;
                    if (idx >= 0 && idx < nodes.length) {
                        const n = nodes[idx];
                        const title = String(n?.title ?? "");
                        const folder = String(n?.folder ?? n?.group ?? (n?.isTagNode ? "Tag" : "Root"));
                        const inD = Number(n?.inDegree ?? 0);
                        const outD = Number(n?.outDegree ?? 0);
                        const deg = Number(n?.degree ?? (inD + outD));
                        return (inD > 0 || outD > 0)
                            ? `${title} · ${folder} · ${inD} in / ${outD} out`
                            : `${title} · ${folder} · ${deg} links`;
                    }
                    const nCount = nodes.length;
                    const eCount = root.resolvedEdges.length;
                    const gd = root._layoutGuides;
                    if (root.layoutMode === "cortex")
                        return `Cortex · ${(gd?.lobes ?? []).length} lobes · ${nCount} notes`;
                    if (root.layoutMode === "radial")
                        return `Radial · ${(gd?.sectors ?? []).length} sectors · ${nCount} notes`;
                    if (root.layoutMode === "timeline")
                        return `Timeline · ${(gd?.lanes ?? []).length} lanes · ${nCount} notes`;
                    return `Constellation · ${nCount} notes · ${eCount} links`;
                }
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: root.textColor
            }
        }
    }

    // Floating 2D/3D Switcher (Expanded Vault Graph) + Auto Orbit + Deep Zoom Controls
    RowLayout {
        id: zoomControlsBar
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.compact ? 4 : 10
        spacing: 4
        visible: root.width > 120 && root.height > 90
        readonly property bool _zoomDirectHovered: !root.compact
            || root.canvasHovered
            || zoomBarHover.hovered
            || zoomOutMouse.containsMouse
            || zoomResetMouse.containsMouse
            || zoomInMouse.containsMouse
        property bool _zoomGraceHold: false
        readonly property bool _zoomRevealed: _zoomDirectHovered || _zoomGraceHold
        opacity: _zoomRevealed ? 1.0 : 0.0

        on_ZoomDirectHoveredChanged: {
            if (_zoomDirectHovered) {
                zoomControlsHideTimer.stop();
                _zoomGraceHold = true;
            } else {
                zoomControlsHideTimer.restart();
            }
        }

        Timer {
            id: zoomControlsHideTimer
            interval: 850
            repeat: false
            onTriggered: zoomControlsBar._zoomGraceHold = false
        }

        HoverHandler {
            id: zoomBarHover
            acceptedDevices: PointerDevice.Mouse | PointerDevice.Stylus
        }

        Behavior on opacity {
            enabled: root.hostOpen && root.hostSettled && Appearance.animationsEnabled
            NumberAnimation { duration: 180 }
        }

        // Optional 3D slow auto-orbit pill
        Rectangle {
            id: autoOrbitToggle
            objectName: "nexusGraphAutoOrbitToggle"
            visible: root.activeModeSupports3D && root.is3D
            implicitWidth: autoOrbitRow.implicitWidth + 12
            implicitHeight: 24
            radius: 6
            color: root.autoRotate3D
                ? root.accentColor
                : Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.90)
            border.width: root.autoRotate3D ? 0 : 1
            border.color: root.borderSubtle

            Row {
                id: autoOrbitRow
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "360"
                    iconSize: 12
                    color: root.autoRotate3D
                        ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                        : root.subtextColor
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Auto"
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: root.autoRotate3D
                        ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                        : root.subtextColor
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.autoRotate3D = !root.autoRotate3D;
                    if (!root.autoRotate3D) {
                        root._velYaw = 0.0;
                        root._velPitch = 0.0;
                    }
                    root.requestPaint();
                }
            }
        }

        // 2D | 3D Mode Switcher (shown only when active graph mode supports both 2D and 3D)
        Rectangle {
            id: renderModeSwitcher
            objectName: "nexusGraphRenderModeSwitcher"
            visible: root.showRenderModeToggle
            implicitWidth: 66
            implicitHeight: 24
            radius: 6
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.90)
            border.width: 1
            border.color: root.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2

                Repeater {
                    model: ["2d", "3d"]
                    delegate: Rectangle {
                        id: modePill
                        required property string modelData
                        readonly property bool active: root.renderMode === modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 4
                        color: active ? root.accentColor : "transparent"

                        StyledText {
                            anchors.centerIn: parent
                            text: modePill.modelData.toUpperCase()
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: modePill.active
                                ? (Appearance.colors?.colOnPrimary ?? "#0b1114")
                                : root.subtextColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setRenderMode(modePill.modelData)
                        }
                    }
                }
            }
        }

        // Zoom readout pill when zoomed deep in expanded view
        Rectangle {
            visible: !root.compact && Math.abs(root.zoom - 1.0) > 0.05
            implicitWidth: zoomValTxt.implicitWidth + 10
            implicitHeight: 24
            radius: 5
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.86)
            border.width: 1
            border.color: root.borderSubtle
            StyledText {
                id: zoomValTxt
                anchors.centerIn: parent
                text: `${root.zoom.toFixed(1)}×`
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                color: root.subtextColor
            }
        }

        Rectangle {
            implicitWidth: root.compact ? 20 : 24
            implicitHeight: root.compact ? 20 : 24
            width: implicitWidth
            height: implicitHeight
            radius: 5
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.86)
            border.width: 1
            border.color: root.borderSubtle
            StyledText {
                anchors.centerIn: parent
                text: "-"
                font.pixelSize: root.compact ? 11 : 13
                font.weight: Font.Bold
                color: root.textColor
            }
            MouseArea {
                id: zoomOutMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.zoomOut()
            }
        }

        Rectangle {
            implicitWidth: root.compact ? 20 : 24
            implicitHeight: root.compact ? 20 : 24
            width: implicitWidth
            height: implicitHeight
            radius: 5
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.86)
            border.width: 1
            border.color: root.borderSubtle
            MaterialSymbol {
                anchors.centerIn: parent
                text: "center_focus_strong"
                iconSize: root.compact ? 12 : 14
                color: root.accentColor
            }
            MouseArea {
                id: zoomResetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.resetView()
            }
        }

        Rectangle {
            implicitWidth: root.compact ? 20 : 24
            implicitHeight: root.compact ? 20 : 24
            width: implicitWidth
            height: implicitHeight
            radius: 5
            color: Qt.rgba(root.bgSurface.r, root.bgSurface.g, root.bgSurface.b, 0.86)
            border.width: 1
            border.color: root.borderSubtle
            StyledText {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: root.compact ? 11 : 13
                font.weight: Font.Bold
                color: root.textColor
            }
            MouseArea {
                id: zoomInMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.zoomIn()
            }
        }
    }
}
