pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "ExerciseDemoEngine.js" as DemoEngine
import "BodyMannequin3DEngine.js" as Mannequin3D

Rectangle {
    id: root

    property var exerciseMeta: null
    property var steps: []
    property string previewUrl: ""
    property string animationUrl: ""
    property var primaryMuscles: []
    property var secondaryMuscles: []
    property string gender: "male"
    readonly property string _normalizedGender: String(root.gender || "").trim().toLowerCase() === "female" ? "female" : "male"
    property bool showCues: false
    property bool playing: true
    readonly property bool effectivePlaying: root.playing && !root.showCues
    property bool externalPlayingControl: false
    property bool allowExpand: true
    property bool prefer3DArchetype: false
    property bool embedded: false
    property bool hideTopToolbar: false
    property real topSafeInset: 0
    property bool compactToolbar: root.width < 290
    property int activeStepIndex: 0
    property real _phase: 0.0
    property int _demo3dFrameIdx: 0

    // Theme tokens (defaults to Alis Appearance, can be overridden by host panel)
    property color stageBgColor: Appearance.colors.colLayer1Base
    property color surfaceCardColor: ColorUtils.tonalStep(Appearance.colors.colLayer1Base, 0.021)
    property color pillBgColor: ColorUtils.tonalStep(Appearance.colors.colLayer1Base, 0.042)
    property color pillHoverColor: ColorUtils.tonalStep(Appearance.colors.colLayer1Base, 0.064)
    property color pillToggledColor: Appearance.colors.colSecondaryContainer
    property color pillToggledHoverColor: ColorUtils.mix(Appearance.colors.colPrimary, Appearance.colors.colSecondaryContainer, 0.16)
    property color textColor: Appearance.colors.colOnSurface
    property color mutedColor: Appearance.colors.colSubtext
    property color accentColor: Appearance.colors.colPrimary
    property color primaryColor: root.accentColor
    property color secondaryColor: ColorUtils.mix(root.accentColor, root.mutedColor, 0.55)
    property color toggledTextColor: Appearance.colors.colOnSecondaryContainer
    property color activePinColor: ColorUtils.mix(Appearance.colors.colError ?? "#e05c4e", Appearance.colors.colPrimary, 0.35)
    property color borderColor: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)

    readonly property string _resolvedExerciseId: {
        const meta = root.exerciseMeta
        if (meta && typeof meta === "object") {
            const explicitId = String(meta.id || meta.slug || "").trim()
            if (explicitId.length > 0)
                return explicitId
        }
        for (const rawUrl of [root.animationUrl, root.previewUrl]) {
            const u = String(rawUrl || "").trim()
            if (!u)
                continue
            const slash = u.lastIndexOf("/")
            let base = slash >= 0 ? u.slice(slash + 1) : u
            base = base.replace(/-preview\.(?:webp|png|jpg|jpeg|gif)$/i, "")
            base = base.replace(/\.(?:gif|webp|png|jpg|jpeg)$/i, "")
            if (base.length > 0)
                return base
        }
        const name = meta && typeof meta === "object" ? String(meta.name || "").trim() : ""
        return name ? name.replace(/\s+/g, "_") : ""
    }
    readonly property var _demo3dEntry: {
        const mf = root.demo3dManifest
        const id = root._resolvedExerciseId
        if (!mf || typeof mf !== "object" || !mf.exercises || typeof mf.exercises !== "object" || !id)
            return null
        const entry = mf.exercises[id]
        return (entry && typeof entry === "object") ? entry : null
    }
    readonly property bool _hasRawVaultMedia: String(root.animationUrl || "").trim().length > 0
        || String(root.previewUrl || "").trim().length > 0
    readonly property string _resolvedArchetypeKey: (root.exerciseMeta && typeof root.exerciseMeta === "object" && Object.keys(root.exerciseMeta).length > 0)
        ? DemoEngine.resolveArchetypeKey(root.exerciseMeta)
        : ""
    readonly property var _archetypeDemo3dEntry: {
        const mf = root.demo3dManifest
        const key = root._resolvedArchetypeKey
        if (!mf || typeof mf !== "object" || !mf.archetypes || typeof mf.archetypes !== "object" || !key)
            return null
        if (!root.prefer3DArchetype && root._hasRawVaultMedia)
            return null
        const entry = mf.archetypes[key]
        return (entry && typeof entry === "object") ? entry : null
    }
    readonly property var _activeDemo3dEntry: {
        const e = root._demo3dEntry || root._archetypeDemo3dEntry || null
        if (!e || typeof e !== "object")
            return null
        const archKey = typeof e.archetype === "string" ? e.archetype : ""
        const archEntry = (archKey && root.demo3dManifest && root.demo3dManifest.archetypes && typeof root.demo3dManifest.archetypes === "object")
            ? root.demo3dManifest.archetypes[archKey]
            : null
        if (!archEntry || typeof archEntry !== "object" || archEntry === e)
            return e
        const sameMaleSheet = !e.sheet || e.sheet === archEntry.sheet
        const merged = Object.assign({}, archEntry, e)
        if (!sameMaleSheet) {
            merged.atlasGrid = Array.isArray(e.atlasGrid) ? e.atlasGrid : undefined
            merged.rowOffset = (e.rowOffset !== undefined) ? e.rowOffset : 0
        }
        if (e.femaleSheet && archEntry.femaleSheet && e.femaleSheet !== archEntry.femaleSheet) {
            merged.femaleAtlasGrid = Array.isArray(e.femaleAtlasGrid) ? e.femaleAtlasGrid : undefined
            merged.femaleRowOffset = (e.femaleRowOffset !== undefined) ? e.femaleRowOffset : 0
        }
        return merged
    }
    readonly property bool usingDemo3d: root._activeDemo3dEntry !== null
    readonly property bool usingDemo3dSheet: Boolean(
        root._activeDemo3dEntry
        && typeof root._activeDemo3dEntry.sheet === "string"
        && root._activeDemo3dEntry.sheet.length > 0
    )
    readonly property bool _useFemaleSheet: root._normalizedGender === "female"
        && Boolean(root._activeDemo3dEntry && typeof root._activeDemo3dEntry.femaleSheet === "string" && root._activeDemo3dEntry.femaleSheet.length > 0)
    readonly property string _activeSheetRel: !root.usingDemo3dSheet
        ? ""
        : (root._useFemaleSheet ? String(root._activeDemo3dEntry.femaleSheet) : String(root._activeDemo3dEntry.sheet))
    readonly property string _activeMaskSheetRel: {
        if (!root.usingDemo3dSheet || !root._activeDemo3dEntry)
            return ""
        if (root._useFemaleSheet && typeof root._activeDemo3dEntry.femaleMaskSheet === "string" && root._activeDemo3dEntry.femaleMaskSheet.length > 0)
            return String(root._activeDemo3dEntry.femaleMaskSheet)
        return root._activeDemo3dEntry.maskSheet ? String(root._activeDemo3dEntry.maskSheet) : ""
    }

    readonly property string _sheetUrl: root._activeSheetRel.length > 0
        ? String(Qt.resolvedUrl("demo3d/" + root._activeSheetRel))
        : ""
    readonly property string _maskSheetUrl: root._activeMaskSheetRel.length > 0
        ? String(Qt.resolvedUrl("demo3d/" + root._activeMaskSheetRel))
        : ""
    readonly property var _activeGridArr: (root._useFemaleSheet && Array.isArray(root._activeDemo3dEntry?.femaleGrid) && root._activeDemo3dEntry.femaleGrid.length >= 2)
        ? root._activeDemo3dEntry.femaleGrid
        : root._activeDemo3dEntry?.grid
    readonly property var _activeAtlasGridArr: {
        const e = root._activeDemo3dEntry
        if (root._useFemaleSheet && Array.isArray(e?.femaleAtlasGrid) && e.femaleAtlasGrid.length >= 2)
            return e.femaleAtlasGrid
        if (Array.isArray(e?.atlasGrid) && e.atlasGrid.length >= 2)
            return e.atlasGrid
        return root._activeGridArr
    }
    readonly property int _sheetCols: (root.usingDemo3dSheet && Array.isArray(root._activeGridArr) && root._activeGridArr.length >= 2)
        ? Math.max(1, Number(root._activeGridArr[0]) || 4)
        : 4
    readonly property int _sheetRows: (root.usingDemo3dSheet && Array.isArray(root._activeGridArr) && root._activeGridArr.length >= 2)
        ? Math.max(1, Number(root._activeGridArr[1]) || 3)
        : 3
    readonly property int _atlasCols: (root.usingDemo3dSheet && Array.isArray(root._activeAtlasGridArr) && root._activeAtlasGridArr.length >= 2)
        ? Math.max(root._sheetCols, Number(root._activeAtlasGridArr[0]) || root._sheetCols)
        : root._sheetCols
    readonly property int _atlasRows: (root.usingDemo3dSheet && Array.isArray(root._activeAtlasGridArr) && root._activeAtlasGridArr.length >= 2)
        ? Math.max(root._sheetRows, Number(root._activeAtlasGridArr[1]) || root._sheetRows)
        : root._sheetRows
    readonly property int _atlasRowOffset: {
        if (!root.usingDemo3dSheet || !root._activeDemo3dEntry)
            return 0
        if (root._useFemaleSheet) {
            const fo = Number(root._activeDemo3dEntry.femaleRowOffset ?? 0) || 0
            return Math.max(0, Math.min(root._atlasRows - root._sheetRows, fo))
        }
        const mo = Number(root._activeDemo3dEntry.rowOffset ?? 0) || 0
        return Math.max(0, Math.min(root._atlasRows - root._sheetRows, mo))
    }
    readonly property int _sheetTileW: (root.usingDemo3dSheet && Array.isArray(root._activeDemo3dEntry?.tileSize) && root._activeDemo3dEntry.tileSize.length >= 2)
        ? Math.max(1, Number(root._activeDemo3dEntry.tileSize[0]) || 384)
        : 384
    readonly property int _sheetTileH: (root.usingDemo3dSheet && Array.isArray(root._activeDemo3dEntry?.tileSize) && root._activeDemo3dEntry.tileSize.length >= 2)
        ? Math.max(1, Number(root._activeDemo3dEntry.tileSize[1]) || 300)
        : 300
    readonly property int _sheetMaskTileW: (root.usingDemo3dSheet && Array.isArray(root._activeDemo3dEntry?.maskTileSize) && root._activeDemo3dEntry.maskTileSize.length >= 2)
        ? Math.max(1, Number(root._activeDemo3dEntry.maskTileSize[0]) || 192)
        : 192
    readonly property int _sheetMaskTileH: (root.usingDemo3dSheet && Array.isArray(root._activeDemo3dEntry?.maskTileSize) && root._activeDemo3dEntry.maskTileSize.length >= 2)
        ? Math.max(1, Number(root._activeDemo3dEntry.maskTileSize[1]) || 150)
        : 150
    readonly property int _sheetFrames: root.usingDemo3dSheet
        ? Math.max(1, Number(root._activeDemo3dEntry?.frames) || (root._sheetCols * root._sheetRows))
        : 12
    readonly property int _sheetFrameMs: root.usingDemo3dSheet
        ? Math.max(60, Number(root._activeDemo3dEntry?.frameMs) || 115)
        : 115
    readonly property int _activeSheetFrameIdx: {
        if (!root.usingDemo3dSheet)
            return 0
        if (!root.effectivePlaying && root.pinCount > 0 && root.pins[root.clampedStepIndex]) {
            const pin = root.pins[root.clampedStepIndex]
            if (pin.sheetPhase !== undefined && Number.isFinite(Number(pin.sheetPhase))) {
                const wrap = ((Number(pin.sheetPhase) % 1) + 1) % 1
                return Math.max(0, Math.min(root._sheetFrames - 1, Math.round(wrap * root._sheetFrames) % root._sheetFrames))
            }
            const ph = Math.max(0, Math.min(1, Number(pin.phase) || 0))
            const peakIdx = Math.max(1, Math.floor(root._sheetFrames / 2))
            return Math.max(0, Math.min(root._sheetFrames - 1, Math.round(ph * peakIdx)))
        }
        return ((root._demo3dFrameIdx % root._sheetFrames) + root._sheetFrames) % root._sheetFrames
    }
    readonly property int _sheetCol: root._activeSheetFrameIdx % root._sheetCols
    readonly property int _sheetRow: root._atlasRowOffset + Math.floor(root._activeSheetFrameIdx / root._sheetCols)
    readonly property vector4d _maskTileVec: Qt.vector4d(
        root._sheetCol,
        root._sheetRow,
        root._atlasCols,
        root._atlasRows
    )
    readonly property bool _shaderSupported: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null
    readonly property var _maskOrder: (root.demo3dManifest && Array.isArray(root.demo3dManifest.maskOrder))
        ? root.demo3dManifest.maskOrder
        : []
    readonly property bool _hasExplicitMuscleMeta: (Array.isArray(root.primaryMuscles) && root.primaryMuscles.length > 0)
        || (Array.isArray(root.secondaryMuscles) && root.secondaryMuscles.length > 0)
        || (root.exerciseMeta && Array.isArray(root.exerciseMeta.primaryMuscles) && root.exerciseMeta.primaryMuscles.length > 0)
        || (root.exerciseMeta && Array.isArray(root.exerciseMeta.secondaryMuscles) && root.exerciseMeta.secondaryMuscles.length > 0)
    readonly property var _effectivePrimaryMuscles: {
        if (Array.isArray(root.primaryMuscles) && root.primaryMuscles.length > 0)
            return root.primaryMuscles
        if (root.exerciseMeta && Array.isArray(root.exerciseMeta.primaryMuscles) && root.exerciseMeta.primaryMuscles.length > 0)
            return root.exerciseMeta.primaryMuscles
        if (!root._hasExplicitMuscleMeta && root._activeDemo3dEntry && Array.isArray(root._activeDemo3dEntry.primaryMuscles))
            return root._activeDemo3dEntry.primaryMuscles
        return []
    }
    readonly property var _effectiveSecondaryMuscles: {
        if (Array.isArray(root.secondaryMuscles) && root.secondaryMuscles.length > 0)
            return root.secondaryMuscles
        if (root.exerciseMeta && Array.isArray(root.exerciseMeta.secondaryMuscles) && root.exerciseMeta.secondaryMuscles.length > 0)
            return root.exerciseMeta.secondaryMuscles
        if (!root._hasExplicitMuscleMeta && root._activeDemo3dEntry && Array.isArray(root._activeDemo3dEntry.secondaryMuscles))
            return root._activeDemo3dEntry.secondaryMuscles
        return []
    }
    readonly property var _slotVecs: {
        const out = {
            pri0: Qt.vector4d(-1, -1, -1, -1),
            pri1: Qt.vector4d(-1, -1, -1, -1),
            sec0: Qt.vector4d(-1, -1, -1, -1),
            sec1: Qt.vector4d(-1, -1, -1, -1),
            activeCount: 0
        }
        const order = root._maskOrder
        if (!Array.isArray(order) || order.length === 0)
            return out
        const idxOf = m => {
            const c = Mannequin3D.canonicalMuscle(m)
            const i = order.indexOf(c)
            return i >= 0 ? (i + 1) : -1
        }
        const pList = Mannequin3D.normalizeMuscleList(root._effectivePrimaryMuscles)
        const sList = Mannequin3D.normalizeMuscleList(root._effectiveSecondaryMuscles)
        const pIds = []
        const seenP = {}
        for (let i = 0; i < pList.length; i++) {
            const id = idxOf(pList[i])
            if (id > 0 && !seenP[id]) {
                seenP[id] = true
                pIds.push(id)
            }
        }
        const sIds = []
        const seenS = {}
        for (let j = 0; j < sList.length; j++) {
            const sid = idxOf(sList[j])
            if (sid > 0 && !seenP[sid] && !seenS[sid]) {
                seenS[sid] = true
                sIds.push(sid)
            }
        }
        const v4 = (arr, off) => Qt.vector4d(
            arr.length > off ? arr[off] : -1,
            arr.length > off + 1 ? arr[off + 1] : -1,
            arr.length > off + 2 ? arr[off + 2] : -1,
            arr.length > off + 3 ? arr[off + 3] : -1
        )
        out.pri0 = v4(pIds, 0)
        out.pri1 = v4(pIds, 4)
        out.sec0 = v4(sIds, 0)
        out.sec1 = v4(sIds, 4)
        out.activeCount = pIds.length + sIds.length
        return out
    }
    readonly property bool _sheetReady: root.usingDemo3dSheet
        && demo3dBeautySheetImg.status === Image.Ready
        && String(demo3dBeautySheetImg.source) === root._sheetUrl
    readonly property bool _maskReady: root.usingDemo3dSheet
        && root._maskSheetUrl.length > 0
        && demo3dMaskSheetImg.status === Image.Ready
        && String(demo3dMaskSheetImg.source) === root._maskSheetUrl
    readonly property bool _tintShaderActive: root._shaderSupported
        && root._sheetReady
        && root._maskReady
        && root._slotVecs.activeCount > 0
        && demo3dTintEffect.status !== ShaderEffect.Error

    readonly property string effectiveAnimationUrl: (root._demo3dEntry && root._demo3dEntry.animation)
        ? String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.animation))
        : String(root.animationUrl || "").trim()
    readonly property string effectivePreviewUrl: (root._demo3dEntry && root._demo3dEntry.preview)
        ? String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.preview))
        : String(root.previewUrl || "").trim()
    readonly property bool hasAnimationMedia: root.effectiveAnimationUrl.length > 0
    readonly property bool hasPreviewMedia: root.effectivePreviewUrl.length > 0
    readonly property bool hasVaultMedia: root.usingDemo3dSheet || root.hasAnimationMedia || root.hasPreviewMedia
    readonly property string effectiveSourceMode: root.hasVaultMedia ? "vault" : "clean"
    readonly property string anchorsPath: {
        if (root._demo3dEntry && typeof root._demo3dEntry.anchors === "string" && root._demo3dEntry.anchors.length > 0)
            return String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.anchors))
        if (root.usingDemo3dSheet)
            return ""
        const u = root.effectiveAnimationUrl || root.effectivePreviewUrl
        if (!u.startsWith("file://"))
            return ""
        const stripped = u.replace(/-preview\.(?:webp|png|jpg|jpeg)$/i, "").replace(/\.(?:gif|webp|png|jpg|jpeg)$/i, "")
        return stripped.length > 0 ? (stripped + ".anchors.json") : ""
    }
    readonly property var _activeFrameAnchors: (root._useFemaleSheet && Array.isArray(root._activeDemo3dEntry?.femaleFrameAnchors) && root._activeDemo3dEntry.femaleFrameAnchors.length > 0)
        ? root._activeDemo3dEntry.femaleFrameAnchors
        : (Array.isArray(root._activeDemo3dEntry?.frameAnchors) ? root._activeDemo3dEntry.frameAnchors : null)
    readonly property var _inlineDemo3dAnchors: {
        const e = root._activeDemo3dEntry
        if (!e || typeof e !== "object")
            return null
        let rawAnch = null
        if (Array.isArray(root._activeFrameAnchors) && root._activeFrameAnchors.length > 0) {
            const fIdx = Math.max(0, Math.min(root._activeFrameAnchors.length - 1, root._activeSheetFrameIdx))
            if (root._activeFrameAnchors[fIdx] && typeof root._activeFrameAnchors[fIdx] === "object")
                rawAnch = root._activeFrameAnchors[fIdx]
        }
        if (!rawAnch) {
            if (root._useFemaleSheet) {
                rawAnch = (e.femaleInlineAnchors && typeof e.femaleInlineAnchors === "object")
                    ? e.femaleInlineAnchors
                    : ((e.femaleAnchors && typeof e.femaleAnchors === "object") ? e.femaleAnchors : null)
            }
            if (!rawAnch) {
                rawAnch = (e.inlineAnchors && typeof e.inlineAnchors === "object")
                    ? e.inlineAnchors
                    : ((e.anchors && typeof e.anchors === "object") ? e.anchors : null)
            }
        }
        if (!rawAnch)
            return null
        const bbox = (root._useFemaleSheet && Array.isArray(e.femaleSubjectBbox) && e.femaleSubjectBbox.length >= 4)
            ? e.femaleSubjectBbox
            : (e.subjectBbox || [0.2, 0.05, 0.8, 0.95])
        const mArrow = (root._useFemaleSheet && e.femaleMotionArrow && typeof e.femaleMotionArrow === "object")
            ? e.femaleMotionArrow
            : (e.motionArrow || null)
        return {
            version: 2,
            id: String(e.id || ""),
            status: "render3d",
            subjectBbox: bbox,
            anchors: rawAnch,
            motionArrow: mArrow
        }
    }
    readonly property var effectiveAnchorsData: (root.usingDemo3dSheet && root._inlineDemo3dAnchors)
        ? root._inlineDemo3dAnchors
        : (root.anchorsData || root._inlineDemo3dAnchors)

    readonly property var _builtPins: DemoEngine.buildStepPins(root.exerciseMeta, root.steps)
    readonly property var pins: _builtPins.pins
    readonly property int pinCount: Array.isArray(pins) ? pins.length : 0
    readonly property int clampedStepIndex: root.pinCount > 0
        ? Math.max(0, Math.min(root.pinCount - 1, root.activeStepIndex))
        : 0
    readonly property string activeCueText: (root.pinCount > 0 && root.pins[root.clampedStepIndex])
        ? String(root.pins[root.clampedStepIndex].text || "")
        : ""

    property var _lastHitResult: null
    property var anchorsData: null
    property var demo3dManifest: null

    readonly property var _sheetRect: {
        const topPad = Math.max(0, root.topSafeInset)
        const availW = Math.max(24, demoSurfaceItem.width - 8)
        const availH = Math.max(48, demoSurfaceItem.height - topPad - 4)
        const aspect = root._sheetTileW / Math.max(1, root._sheetTileH)
        let fitW = Math.min(availW, availH * aspect)
        let fitH = fitW / aspect
        if (fitH > availH) {
            fitH = availH
            fitW = fitH * aspect
        }
        return {
            x: (demoSurfaceItem.width - fitW) * 0.5,
            y: topPad + (availH - fitH) * 0.5,
            w: fitW,
            h: fitH
        }
    }

    signal expandRequested()
    signal togglePlayRequested()

    function _colorStr(c): string {
        return Qt.rgba(Math.min(0.92, c.r), Math.min(0.92, c.g), Math.min(0.92, c.b), c.a).toString()
    }

    function stepPrev(): void {
        if (root.pinCount <= 0)
            return
        root.activeStepIndex = (root.clampedStepIndex - 1 + root.pinCount) % root.pinCount
        demoCanvas.requestPaint()
    }

    function stepNext(): void {
        if (root.pinCount <= 0)
            return
        root.activeStepIndex = (root.clampedStepIndex + 1) % root.pinCount
        demoCanvas.requestPaint()
    }

    onExerciseMetaChanged: {
        root.activeStepIndex = 0
        root._demo3dFrameIdx = 0
        demoCanvas.requestPaint()
    }
    onStepsChanged: {
        root.activeStepIndex = 0
        demoCanvas.requestPaint()
    }
    onShowCuesChanged: demoCanvas.requestPaint()
    onActiveStepIndexChanged: demoCanvas.requestPaint()
    onEffectiveSourceModeChanged: demoCanvas.requestPaint()
    onUsingDemo3dSheetChanged: demoCanvas.requestPaint()
    onEffectiveAnchorsDataChanged: if (visible) demoCanvas.requestPaint()
    on_NormalizedGenderChanged: if (visible) demoCanvas.requestPaint()
    on_ActiveSheetFrameIdxChanged: {
        if (visible && root.showCues && root.usingDemo3dSheet && Array.isArray(root._activeFrameAnchors))
            demoCanvas.requestPaint()
    }
    on_SheetRectChanged: if (visible) demoCanvas.requestPaint()
    onAnchorsPathChanged: {
        root.anchorsData = null
        demoCanvas.requestPaint()
    }

    FileView {
        id: demo3dManifestFile
        path: Qt.resolvedUrl("demo3d/manifest.json")
        preload: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(demo3dManifestFile.text())
                if (parsed && typeof parsed === "object"
                        && ((parsed.exercises && typeof parsed.exercises === "object")
                            || (parsed.archetypes && typeof parsed.archetypes === "object"))) {
                    root.demo3dManifest = parsed
                } else {
                    root.demo3dManifest = null
                }
            } catch (err) {
                root.demo3dManifest = null
            }
        }
        onLoadFailed: root.demo3dManifest = null
    }

    FileView {
        id: anchorsFile
        path: root.anchorsPath
        preload: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(anchorsFile.text())
                if (parsed && typeof parsed === "object" && parsed.anchors && typeof parsed.anchors === "object")
                    root.anchorsData = parsed
                else
                    root.anchorsData = null
            } catch (err) {
                root.anchorsData = null
            }
            demoCanvas.requestPaint()
        }
        onLoadFailed: {
            root.anchorsData = null
        }
    }

    radius: root.embedded ? 0 : 12
    color: root.embedded ? "transparent" : root.stageBgColor
    border.width: root.embedded ? 0 : 1
    border.color: root.embedded ? "transparent" : root.borderColor
    clip: true

    Timer {
        id: animTimer
        interval: 33
        repeat: true
        running: root.visible && root.effectivePlaying && root.effectiveSourceMode === "clean"
        onTriggered: {
            root._phase = (root._phase + 0.014) % 1.0
            demoCanvas.requestPaint()
        }
    }

    Timer {
        id: demo3dSheetTimer
        interval: root._sheetFrameMs
        repeat: true
        running: root.visible && root.effectivePlaying && root.usingDemo3dSheet
        onTriggered: {
            root._demo3dFrameIdx = (root._demo3dFrameIdx + 1) % root._sheetFrames
        }
    }

    // Hidden full-res beauty & mask sprite sheets feeding live BodyMuscleTint.frag.qsb
    Image {
        id: demo3dBeautySheetImg
        visible: false
        source: root._sheetUrl
        width: root._atlasCols * root._sheetTileW
        height: root._atlasRows * root._sheetTileH
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
        sourceSize: Qt.size(root._atlasCols * root._sheetTileW, root._atlasRows * root._sheetTileH)
        onStatusChanged: {
            if (status === Image.Ready && root.visible)
                demoCanvas.requestPaint()
        }
    }

    Image {
        id: demo3dMaskSheetImg
        visible: false
        source: root._maskSheetUrl
        width: root._atlasCols * root._sheetMaskTileW
        height: root._atlasRows * root._sheetMaskTileH
        smooth: false
        mipmap: false
        asynchronous: true
        cache: true
        sourceSize: Qt.size(root._atlasCols * root._sheetMaskTileW, root._atlasRows * root._sheetMaskTileH)
    }

    ShaderEffectSource {
        id: demo3dBeautySource
        visible: false
        hideSource: true
        smooth: true
        mipmap: true
        live: root._tintShaderActive
        textureSize: Qt.size(root._sheetTileW, root._sheetTileH)
        sourceItem: root._tintShaderActive ? demo3dBeautySheetImg : null
        sourceRect: Qt.rect(
            root._sheetCol * root._sheetTileW,
            root._sheetRow * root._sheetTileH,
            root._sheetTileW,
            root._sheetTileH
        )
    }

    ShaderEffectSource {
        id: demo3dMaskSource
        visible: false
        hideSource: true
        smooth: false
        mipmap: false
        live: root._tintShaderActive
        textureSize: Qt.size(root._atlasCols * root._sheetMaskTileW, root._atlasRows * root._sheetMaskTileH)
        sourceItem: root._tintShaderActive ? demo3dMaskSheetImg : null
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.embedded ? 6 : 6
        spacing: 4

        // Compact Top Controls Bar (hidden when parent unified 3D stage renders floating top-right pills)
        RowLayout {
            visible: !root.hideTopToolbar
            Layout.fillWidth: true
            spacing: 4

            Item { Layout.fillWidth: true }

            RippleButton {
                id: playPauseBtn
                implicitHeight: 24
                implicitWidth: 26
                buttonRadius: 7
                toggled: root.effectivePlaying
                colBackground: root.pillBgColor
                colBackgroundHover: root.pillHoverColor
                colBackgroundToggled: root.pillToggledColor
                colBackgroundToggledHover: root.pillToggledHoverColor
                onClicked: {
                    if (root.showCues) {
                        root.showCues = false
                        if (!root.playing) {
                            root.togglePlayRequested()
                            if (!root.externalPlayingControl)
                                root.playing = true
                        }
                    } else {
                        root.togglePlayRequested()
                        if (!root.externalPlayingControl)
                            root.playing = !root.playing
                    }
                }
                contentItem: Item {
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.effectivePlaying ? "pause" : "play_arrow"
                        iconSize: 14
                        color: playPauseBtn.toggled ? root.toggledTextColor : root.textColor
                    }
                }
                StyledToolTip { text: root.effectivePlaying ? Translation.tr("Pause demo") : Translation.tr("Play demo") }
            }

            RippleButton {
                id: cuesToggleBtn
                objectName: root.hideTopToolbar ? "" : "exerciseDemoCuesToggleButton"
                implicitHeight: 24
                implicitWidth: cuesInner.implicitWidth + 12
                buttonRadius: 7
                toggled: root.showCues
                colBackground: root.pillBgColor
                colBackgroundHover: root.pillHoverColor
                colBackgroundToggled: root.pillToggledColor
                colBackgroundToggledHover: root.pillToggledHoverColor
                onClicked: root.showCues = !root.showCues
                contentItem: Item {
                    implicitWidth: cuesInner.implicitWidth
                    implicitHeight: cuesInner.implicitHeight
                    Row {
                        id: cuesInner
                        anchors.centerIn: parent
                        spacing: 3
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.showCues ? "pin_drop" : "visibility_off"
                            iconSize: 13
                            color: cuesToggleBtn.toggled ? root.toggledTextColor : root.mutedColor
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.compactToolbar
                            text: Translation.tr("Cues")
                            font.pixelSize: 10
                            font.weight: cuesToggleBtn.toggled ? Font.DemiBold : Font.Medium
                            color: cuesToggleBtn.toggled ? root.toggledTextColor : root.mutedColor
                        }
                    }
                }
                StyledToolTip { text: root.showCues ? Translation.tr("Hide form anchor pins & cues") : Translation.tr("Show form anchor pins & cues") }
            }

            RippleButton {
                visible: root.allowExpand
                implicitHeight: 24
                implicitWidth: 26
                buttonRadius: 7
                colBackground: root.pillBgColor
                colBackgroundHover: root.pillHoverColor
                onClicked: root.expandRequested()
                contentItem: Item {
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "open_in_full"
                        iconSize: 13
                        color: root.textColor
                    }
                }
                StyledToolTip { text: Translation.tr("Open large demo stage") }
            }
        }

        // Main Demo Surface
        Item {
            id: demoSurfaceItem
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 112

            // Dark opaque backdrop ONLY for opaque legacy Vault GIFs/photos (transparent 3D models blend directly on stage!)
            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "#161920"
                visible: root.effectiveSourceMode === "vault" && !root.usingDemo3d
            }

            // 3D Sprite Sheet fallback renderer (software backend or while mask loads)
            Item {
                id: demo3dFallbackTile
                objectName: "exerciseDemo3dSpriteTile"
                x: root._sheetRect.x
                y: root._sheetRect.y
                width: root._sheetRect.w
                height: root._sheetRect.h
                clip: true
                visible: root.usingDemo3dSheet && !root._tintShaderActive && root._sheetReady

                Image {
                    x: -root._sheetCol * root._sheetRect.w
                    y: -root._sheetRow * root._sheetRect.h
                    width: root._sheetRect.w * root._atlasCols
                    height: root._sheetRect.h * root._atlasRows
                    source: demo3dFallbackTile.visible ? root._sheetUrl : ""
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                    sourceSize: Qt.size(root._atlasCols * root._sheetTileW, root._atlasRows * root._sheetTileH)
                }
            }

            // 3D Sprite Sheet live GPU shader renderer with theme-matched Primary & Secondary muscle tinting
            ShaderEffect {
                id: demo3dTintEffect
                objectName: "exerciseDemo3dTintShader"
                x: root._sheetRect.x
                y: root._sheetRect.y
                width: root._sheetRect.w
                height: root._sheetRect.h
                visible: root._tintShaderActive
                blending: true
                fragmentShader: Qt.resolvedUrl("BodyMuscleTint.frag.qsb")
                readonly property var beauty: demo3dBeautySource
                readonly property var mask: demo3dMaskSource
                readonly property vector4d pri0: root._slotVecs.pri0
                readonly property vector4d pri1: root._slotVecs.pri1
                readonly property vector4d sec0: root._slotVecs.sec0
                readonly property vector4d sec1: root._slotVecs.sec1
                readonly property color colPrimary: root.primaryColor
                readonly property color colSecondary: root.secondaryColor
                readonly property vector4d params: Qt.vector4d(
                    1.0 / root._sheetMaskTileW,
                    1.0 / root._sheetMaskTileH,
                    0.78,
                    0.08
                )
                readonly property vector4d maskTile: root._maskTileVec
            }

            // Standardized Vault GIF / Legacy WebP Demo (used only when not on 3D sprite sheet)
            AnimatedImage {
                id: vaultAnimated
                anchors.fill: parent
                visible: !root.usingDemo3dSheet && root.effectiveSourceMode === "vault" && root.hasAnimationMedia
                source: visible ? root.effectiveAnimationUrl : ""
                playing: visible && root.effectivePlaying
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                smooth: true
                onPaintedWidthChanged: if (visible) demoCanvas.requestPaint()
                onStatusChanged: if (visible) demoCanvas.requestPaint()
            }

            Image {
                id: vaultPoster
                anchors.fill: parent
                visible: !root.usingDemo3dSheet && root.effectiveSourceMode === "vault"
                    && (!root.hasAnimationMedia || vaultAnimated.status !== AnimatedImage.Ready)
                    && root.hasPreviewMedia
                source: visible ? root.effectivePreviewUrl : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                sourceSize: Qt.size(520, 347)
                smooth: true
                onPaintedWidthChanged: if (visible) demoCanvas.requestPaint()
                onStatusChanged: if (visible) demoCanvas.requestPaint()
            }

            // Clean Interactive Canvas (step pins & directional arrows overlay on 3D/Vault, or 2D fallback in clean mode)
            Canvas {
                id: demoCanvas
                objectName: "exerciseDemoCanvas"
                anchors.fill: parent
                renderStrategy: Canvas.Cooperative
                visible: root.effectiveSourceMode === "clean" || root.showCues
                onWidthChanged: if (visible) requestPaint()
                onHeightChanged: if (visible) requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    let mediaRect = { x: 0, y: 0, w: width, h: height }
                    if (root.usingDemo3dSheet) {
                        mediaRect = root._sheetRect
                    } else if (root.effectiveSourceMode === "vault") {
                        const pw = vaultAnimated.visible ? vaultAnimated.paintedWidth : (vaultPoster.visible ? vaultPoster.paintedWidth : 0)
                        const ph = vaultAnimated.visible ? vaultAnimated.paintedHeight : (vaultPoster.visible ? vaultPoster.paintedHeight : 0)
                        if (pw > 0 && ph > 0)
                            mediaRect = { x: (width - pw) * 0.5, y: (height - ph) * 0.5, w: pw, h: ph }
                    }
                    root._lastHitResult = DemoEngine.paintDemoStage(ctx, width, height, {
                        exerciseMeta: root.exerciseMeta,
                        steps: root.steps,
                        phase: root._phase,
                        playing: root.effectivePlaying,
                        activeStepIndex: root.clampedStepIndex,
                        showCues: root.showCues,
                        overlayOnly: root.effectiveSourceMode !== "clean",
                        anchors: root.effectiveAnchorsData,
                        mediaRect: mediaRect,
                        topInset: root.topSafeInset,
                        figureColor: root._colorStr(root.textColor),
                        mutedColor: root._colorStr(root.mutedColor),
                        accentColor: root._colorStr(root.accentColor),
                        activeColor: root._colorStr(root.activePinColor),
                        pinBgColor: root._colorStr(root.surfaceCardColor)
                    })
                }

                MouseArea {
                    id: demoCanvasMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    property int _hoveredPinIdx: -1
                    cursorShape: (root.showCues && _hoveredPinIdx >= 0) ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPositionChanged: mouse => {
                        if (!root.showCues) {
                            _hoveredPinIdx = -1
                            return
                        }
                        const hitIdx = DemoEngine.hitTestPin(root._lastHitResult, mouse.x, mouse.y)
                        _hoveredPinIdx = hitIdx
                        if (hitIdx >= 0 && hitIdx !== root.activeStepIndex) {
                            root.activeStepIndex = hitIdx
                            demoCanvas.requestPaint()
                        }
                    }
                    onExited: _hoveredPinIdx = -1
                    onClicked: mouse => {
                        if (!root.showCues)
                            return
                        const hitIdx = DemoEngine.hitTestPin(root._lastHitResult, mouse.x, mouse.y)
                        if (hitIdx >= 0) {
                            root.activeStepIndex = hitIdx
                            demoCanvas.requestPaint()
                        }
                    }
                }
            }
        }

        // Compact Interactive Step Cue Bar
        Rectangle {
            objectName: "exerciseDemoCueFooter"
            visible: root.showCues && root.pinCount > 0
            Layout.fillWidth: true
            implicitHeight: Math.max(30, cueTextLabel.implicitHeight + 10)
            radius: 8
            color: root.surfaceCardColor
            border.width: root.embedded ? 0 : 1
            border.color: root.embedded ? "transparent" : root.borderColor

            RowLayout {
                anchors.fill: parent
                anchors.margins: 4
                spacing: 4

                RippleButton {
                    implicitHeight: 22
                    implicitWidth: 22
                    buttonRadius: 6
                    enabled: root.pinCount > 1
                    colBackground: root.pillBgColor
                    colBackgroundHover: root.pillHoverColor
                    onClicked: root.stepPrev()
                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "chevron_left"
                            iconSize: 14
                            color: root.textColor
                        }
                    }
                    StyledToolTip { text: Translation.tr("Previous form cue") }
                }

                Rectangle {
                    radius: 6
                    color: root.pillToggledColor
                    implicitHeight: 20
                    implicitWidth: stepBadgeLbl.implicitWidth + 10
                    Layout.alignment: Qt.AlignVCenter
                    StyledText {
                        id: stepBadgeLbl
                        anchors.centerIn: parent
                        text: (root.clampedStepIndex + 1) + "/" + root.pinCount
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: root.toggledTextColor
                    }
                }

                StyledText {
                    id: cueTextLabel
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.activeCueText
                    font.pixelSize: 11
                    color: root.textColor
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }

                RippleButton {
                    implicitHeight: 22
                    implicitWidth: 22
                    buttonRadius: 6
                    enabled: root.pinCount > 1
                    colBackground: root.pillBgColor
                    colBackgroundHover: root.pillHoverColor
                    onClicked: root.stepNext()
                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "chevron_right"
                            iconSize: 14
                            color: root.textColor
                        }
                    }
                    StyledToolTip { text: Translation.tr("Next form cue") }
                }
            }
        }
    }
}
