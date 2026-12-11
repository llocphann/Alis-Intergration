pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs
import qs.modules.common
import "BodyMannequin3DEngine.js" as Mannequin3D

Canvas {
    id: root
    renderStrategy: Canvas.Cooperative

    property string mode: "muscle" // "muscle" | "body"
    property string gender: "male" // "male" | "female"
    property var primaryMuscles: []
    property var secondaryMuscles: []
    property var measurements: ({})
    property bool showMeasurements: false
    property real chipTopInsetLeft: 4
    property real chipTopInsetRight: 4

    property real yawDeg: 24
    property real pitchDeg: 4
    property string selectedMuscle: ""
    property string selectedZone: ""
    property bool idleAnimationEnabled: true

    property color surfaceColor: "#1b202b"
    property color outlineColor: "#75829b"
    property color primaryColor: "#e05c4e"
    property color secondaryColor: Qt.tint(Qt.color("#e0af68"), Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16))
    property color accentColor: "#58a8e4"
    property color textColor: "#d7dce4"
    property color labelBgColor: "#1b202b"

    property var _lastHitResult: null
    property var _turntableCache: ({})

    readonly property string _normalizedGender: String(root.gender || "").toLowerCase() === "female" ? "female" : "male"
    readonly property var _turntableData: root._turntableCache[root._normalizedGender] || null
    readonly property bool _hasTurntableData: Boolean(
        root._turntableData
        && Array.isArray(root._turntableData.frames)
        && root._turntableData.frames.length > 0
    )
    readonly property bool _hasMaskData: Boolean(
        root._turntableData
        && Array.isArray(root._turntableData.maskOrder)
        && root._turntableData.maskOrder.length > 0
    )
    readonly property bool _shaderSupported: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null
    readonly property int _frameCount: root._hasTurntableData ? root._turntableData.frames.length : 60
    readonly property real _degPerFrame: root._hasTurntableData ? (Number(root._turntableData.degPerFrame) || (360.0 / _frameCount)) : 6.0
    readonly property real _normYawDeg: ((Number(root.yawDeg) || 0) % 360 + 360) % 360
    readonly property real _exactFrame: _normYawDeg / _degPerFrame
    readonly property int _targetFrameIdx: ((Math.round(_exactFrame) % _frameCount) + _frameCount) % _frameCount
    property int _shownFrameIdx: 0
    property int _sheetsRevision: 0
    readonly property int _sheetCount: (root._hasTurntableData && Array.isArray(root._turntableData?.beautySheets))
        ? Math.max(1, root._turntableData.beautySheets.length)
        : 4
    readonly property int _targetSheetIdx: root._sheetIdx(root._targetFrameIdx)
    readonly property int _shownSheetIdx: root._sheetIdx(root._shownFrameIdx)
    function _sheetImgAt(idx: int): Image {
        void(root._sheetsRevision)
        if (!sheetRepeater || idx < 0 || idx >= sheetRepeater.count)
            return null
        const slot = sheetRepeater.itemAt(idx)
        return slot ? slot.sheetImg : null
    }
    readonly property Image _activeBeautyBuf: root._sheetImgAt(root._shownSheetIdx)
    readonly property int _framesPerSheet: root._hasTurntableData
        ? Math.max(1, Number(root._turntableData?.framesPerSheet) || 15)
        : 15
    readonly property int _beautyCols: (root._hasTurntableData && Array.isArray(root._turntableData?.beautyGrid) && root._turntableData.beautyGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.beautyGrid[0]) || 5)
        : 5
    readonly property int _beautyRows: (root._hasTurntableData && Array.isArray(root._turntableData?.beautyGrid) && root._turntableData.beautyGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.beautyGrid[1]) || 3)
        : 3
    readonly property int _beautyTileW: (root._hasTurntableData && Array.isArray(root._turntableData?.beautyTileSize) && root._turntableData.beautyTileSize.length >= 2)
        ? Math.max(1, Number(root._turntableData.beautyTileSize[0]) || 360)
        : 360
    readonly property int _beautyTileH: (root._hasTurntableData && Array.isArray(root._turntableData?.beautyTileSize) && root._turntableData.beautyTileSize.length >= 2)
        ? Math.max(1, Number(root._turntableData.beautyTileSize[1]) || 720)
        : 720
    readonly property string _maskSheetUrl: (root._hasTurntableData && root._hasMaskData)
        ? String(Qt.resolvedUrl("body3d/" + (root._turntableData?.maskSheet || (root._normalizedGender + "_masks.webp"))))
        : ""
    readonly property int _maskCols: (root._hasMaskData && Array.isArray(root._turntableData?.maskGrid) && root._turntableData.maskGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.maskGrid[0]) || 10)
        : 10
    readonly property int _maskRows: (root._hasMaskData && Array.isArray(root._turntableData?.maskGrid) && root._turntableData.maskGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.maskGrid[1]) || 6)
        : 6
    readonly property int _maskTileW: (root._hasMaskData && Array.isArray(root._turntableData?.maskTileSize) && root._turntableData.maskTileSize.length >= 2)
        ? Math.max(1, Number(root._turntableData.maskTileSize[0]) || 180)
        : 180
    readonly property int _maskTileH: (root._hasMaskData && Array.isArray(root._turntableData?.maskTileSize) && root._turntableData.maskTileSize.length >= 2)
        ? Math.max(1, Number(root._turntableData.maskTileSize[1]) || 360)
        : 360
    readonly property bool _hasIdleSheet: Boolean(
        root._hasTurntableData
        && typeof root._turntableData?.idleSheet === "string"
        && root._turntableData.idleSheet.length > 0
    )
    readonly property string _idleSheetUrl: root._hasIdleSheet
        ? String(Qt.resolvedUrl("body3d/" + String(root._turntableData.idleSheet)))
        : ""
    readonly property string _idleMaskSheetUrl: (root._hasIdleSheet && typeof root._turntableData?.idleMaskSheet === "string" && root._turntableData.idleMaskSheet.length > 0)
        ? String(Qt.resolvedUrl("body3d/" + String(root._turntableData.idleMaskSheet)))
        : ""
    readonly property int _idleCols: (root._hasIdleSheet && Array.isArray(root._turntableData?.idleGrid) && root._turntableData.idleGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.idleGrid[0]) || 4)
        : 4
    readonly property int _idleRows: (root._hasIdleSheet && Array.isArray(root._turntableData?.idleGrid) && root._turntableData.idleGrid.length >= 2)
        ? Math.max(1, Number(root._turntableData.idleGrid[1]) || 4)
        : 4
    readonly property int _idleFrames: root._hasIdleSheet
        ? Math.max(1, Number(root._turntableData?.idleFrames) || (root._idleCols * root._idleRows))
        : 16
    readonly property int _idleFrameMs: root._hasIdleSheet
        ? Math.max(32, Number(root._turntableData?.idleFrameMs) || 55)
        : 55
    readonly property real _idleYawDeg: root._hasIdleSheet
        ? (Number(root._turntableData?.idleYawDeg ?? 24.0) || 24.0)
        : 24.0
    property int _idleFrameIdx: 0
    property real _idlePhase: 0.0
    readonly property bool _isAtIdleHeroAngle: {
        const diff = Math.abs(root._normYawDeg - (((root._idleYawDeg % 360) + 360) % 360))
        const angDist = Math.min(diff, 360.0 - diff)
        return angDist <= 4.0 && !orbitMouseArea.pressed && !yawAnim.running
    }
    readonly property bool _ancestorsVisible: {
        let p = root.parent
        for (let i = 0; i < 16 && p; ++i) {
            if (p.visible === false)
                return false
            p = p.parent
        }
        return true
    }
    readonly property bool _effectivelyVisible: root.visible
        && (root.Window.window?.visible ?? true)
        && root._ancestorsVisible
    readonly property bool _preferIdleAssets: root._effectivelyVisible
        && root.idleAnimationEnabled
        && root._hasIdleSheet
        && root._isAtIdleHeroAngle
    readonly property bool _idleSheetReady: root._hasIdleSheet
        && idleBeautyImage.status === Image.Ready
        && String(idleBeautyImage.source) === root._idleSheetUrl
    readonly property bool _idleMaskReady: !root._needMask
        || root._slotVecs.activeCount <= 0
        || (idleMaskImage.status === Image.Ready && String(idleMaskImage.source) === root._idleMaskSheetUrl)
    readonly property bool _useIdleSheet: root.idleAnimationEnabled
        && root._effectivelyVisible
        && root._isAtIdleHeroAngle
        && root._idleSheetReady
        && (!root._needMask || root._slotVecs.activeCount <= 0 || (root._shaderSupported && root._idleMaskReady))
    readonly property bool _activeMaskReady: !root._needMask
        || root._slotVecs.activeCount <= 0
        || (root._useIdleSheet
            ? root._idleMaskReady
            : (maskSheet.status === Image.Ready && String(maskSheet.source) === root._maskSheetUrl))
    // maskSource crops directly to the active single tile (180x360 = 250 KB instead of 1800x2160 = 15.5 MB FBO).
    readonly property vector4d _maskTileVec: Qt.vector4d(0, 0, 1, 1)
    readonly property bool _needMask: root.mode === "muscle" && root._hasMaskData
    readonly property var _slotVecs: {
        const out = {
            pri0: Qt.vector4d(-1, -1, -1, -1),
            pri1: Qt.vector4d(-1, -1, -1, -1),
            sec0: Qt.vector4d(-1, -1, -1, -1),
            sec1: Qt.vector4d(-1, -1, -1, -1),
            activeCount: 0
        }
        if (!root._hasMaskData || root.mode !== "muscle")
            return out
        const order = root._turntableData.maskOrder
        const idxOf = m => {
            const c = Mannequin3D.canonicalMuscle(m)
            const i = order.indexOf(c)
            return i >= 0 ? (i + 1) : -1
        }
        const pList = Mannequin3D.normalizeMuscleList(root.primaryMuscles)
        const sList = Mannequin3D.normalizeMuscleList(root.secondaryMuscles)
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
        if (pIds.length === 0 && sIds.length === 0 && root.selectedMuscle) {
            const selId = idxOf(root.selectedMuscle)
            if (selId > 0)
                pIds.push(selId)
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
    readonly property bool _hasActiveTint: root._hasMaskData
        && root.mode === "muscle"
        && root._activeMaskReady
        && root._slotVecs.activeCount > 0
    readonly property bool _gpuIdleEligible: root.idleAnimationEnabled
        && !root._useIdleSheet
    readonly property bool _shaderEffectActive: root._shaderSupported
        && root._effectivelyVisible
        && root._hasTurntableData
        && (root._useIdleSheet ? root._idleSheetReady : (root._activeBeautyBuf !== null && root._activeBeautyBuf.status === Image.Ready))
        && (root._hasActiveTint || root._gpuIdleEligible)
        && tintEffect.status !== ShaderEffect.Error
    readonly property bool _tintShaderActive: root._shaderEffectActive && root._hasActiveTint
    readonly property real _gpuIdleStrength: (root._gpuIdleEligible && !orbitMouseArea.pressed && !yawAnim.running) ? 1.0 : 0.0
    readonly property vector4d _idleAnimVec: root._useIdleSheet
        ? Qt.vector4d(0.0, 0.0, 0.0, root._hasActiveTint ? 1.0 : -1.0)
        : Qt.vector4d(
            Math.sin(root._idlePhase),
            Math.sin(root._idlePhase * 0.5),
            root._gpuIdleStrength,
            root._hasActiveTint ? 1.0 : -1.0
        )
    readonly property bool _frameReady: root._hasTurntableData
        && root._activeBeautyBuf !== null
        && root._activeBeautyBuf.status === Image.Ready
        && String(root._activeBeautyBuf.source) === String(root._sheetUrlForSheet(root._shownSheetIdx))
        && (root._shownFrameIdx === root._targetFrameIdx)

    readonly property bool _showRings: root.showMeasurements === true || root.mode === "body"
    readonly property real _chipW: Math.round(Math.max(78, Math.min(112, root.width * 0.22)))
    readonly property real _padX: root._showRings ? (root._chipW + 10) : 6
    readonly property var _imageRect: {
        const availW = Math.max(24, root.width - root._padX * 2)
        const availH = Math.max(48, root.height - 8)
        const aspect = 360.0 / 720.0
        let fitW = Math.min(availW, availH * aspect)
        let fitH = fitW / aspect
        if (fitH > availH) {
            fitH = availH
            fitW = fitH * aspect
        }
        return {
            x: (root.width - fitW) * 0.5,
            y: (root.height - fitH) * 0.5,
            w: fitW,
            h: fitH
        }
    }

    readonly property real _beautyDecodeScale: (root._imageRect.h > 0 && root._imageRect.h <= 480) ? (2.0 / 3.0) : 1.0
    property bool _shaderUpdateQueued: false

    function _scheduleShaderSources(): void {
        if (!root._shaderEffectActive || root._shaderUpdateQueued)
            return
        root._shaderUpdateQueued = true
        Qt.callLater(() => {
            root._shaderUpdateQueued = false
            if (!root._shaderEffectActive)
                return
            if (beautySource.sourceItem)
                beautySource.scheduleUpdate()
            if (maskSource.sourceItem)
                maskSource.scheduleUpdate()
        })
    }

    readonly property string activeViewLabel: {
        const y = ((Math.round(root.yawDeg) % 360) + 360) % 360
        if (y >= 315 || y < 45)
            return "Front"
        if (y >= 45 && y < 135)
            return "Right"
        if (y >= 135 && y < 225)
            return "Back"
        return "Left"
    }

    signal muscleClicked(string muscleKey)
    signal zoneClicked(string zoneKey)

    function _sheetIdx(idx): int {
        return Math.floor(Math.max(0, Number(idx) || 0) / root._framesPerSheet)
    }

    function _tileCol(idx): int {
        return (Math.max(0, Number(idx) || 0) % root._framesPerSheet) % root._beautyCols
    }

    function _tileRow(idx): int {
        return Math.floor((Math.max(0, Number(idx) || 0) % root._framesPerSheet) / root._beautyCols)
    }

    function _sheetUrlForSheet(sIdx: int): string {
        const data = root._turntableData
        if (!data || !Array.isArray(data.frames) || data.frames.length <= 0)
            return ""
        const sheets = data.beautySheets
        if (Array.isArray(sheets) && sIdx >= 0 && sIdx < sheets.length)
            return String(Qt.resolvedUrl("body3d/" + String(sheets[sIdx])))
        return String(Qt.resolvedUrl("body3d/" + root._normalizedGender + "_beauty_" + Math.max(0, sIdx) + ".webp"))
    }

    function _sheetUrl(idx): string {
        return root._sheetUrlForSheet(root._sheetIdx(idx))
    }

    NumberAnimation {
        id: yawAnim
        target: root
        property: "yawDeg"
        duration: 420
        easing.type: Easing.OutCubic
        onFinished: {
            root.yawDeg = ((Number(root.yawDeg) || 0) % 360 + 360) % 360
        }
    }

    function animateToYaw(deg: real): void {
        const targetNorm = ((Number(deg) || 0) % 360 + 360) % 360
        const curNorm = ((Number(root.yawDeg) || 0) % 360 + 360) % 360
        let delta = targetNorm - curNorm
        if (delta > 180)
            delta -= 360
        else if (delta < -180)
            delta += 360
        yawAnim.stop()
        yawAnim.from = curNorm
        yawAnim.to = curNorm + delta
        yawAnim.start()
    }

    function setViewPreset(preset: string): void {
        const p = String(preset || "").toLowerCase()
        yawAnim.stop()
        if (p === "front") {
            root.yawDeg = 0
            root.pitchDeg = 2
        } else if (p === "right") {
            root.yawDeg = 90
            root.pitchDeg = 2
        } else if (p === "back") {
            root.yawDeg = 180
            root.pitchDeg = 2
        } else if (p === "left") {
            root.yawDeg = 270
            root.pitchDeg = 2
        } else {
            root.yawDeg = 24
            root.pitchDeg = 4
        }
        root._syncFrameBuffers()
        if (!root._hasTurntableData)
            root.requestPaint()
    }

    function _repaintAll(): void {
        root.requestPaint()
        if (behindLeaderCanvas.visible)
            behindLeaderCanvas.requestPaint()
    }

    function _syncFrameBuffers(): void {
        if (!root._hasTurntableData)
            return
        const target = root._targetFrameIdx
        const sIdx = root._sheetIdx(target)
        const img = root._sheetImgAt(sIdx)
        const wantUrl = root._sheetUrlForSheet(sIdx)
        if (img && String(img.source) === wantUrl && img.status === Image.Ready) {
            if (root._shownFrameIdx !== target) {
                root._shownFrameIdx = target
                root._repaintAll()
            }
        }
    }

    function _colorStr(c): string {
        return Qt.rgba(Math.min(0.92, c.r), Math.min(0.92, c.g), Math.min(0.92, c.b), c.a).toString()
    }

    onModeChanged: {
        _syncFrameBuffers()
        if (visible)
            _repaintAll()
    }
    on_TintShaderActiveChanged: {
        _scheduleShaderSources()
        if (visible) _repaintAll()
    }
    on_ShaderEffectActiveChanged: {
        _scheduleShaderSources()
        if (visible) _repaintAll()
    }
    on_HasActiveTintChanged: _scheduleShaderSources()
    on_IdleFrameIdxChanged: _scheduleShaderSources()
    on_ShownFrameIdxChanged: _scheduleShaderSources()
    on_ImageRectChanged: _scheduleShaderSources()
    on_ActiveBeautyBufChanged: _scheduleShaderSources()
    on_SlotVecsChanged: _scheduleShaderSources()
    on_BeautyDecodeScaleChanged: _scheduleShaderSources()
    on_UseIdleSheetChanged: {
        _scheduleShaderSources()
        if (visible) _repaintAll()
    }
    on_EffectivelyVisibleChanged: {
        if (root._effectivelyVisible) {
            _syncFrameBuffers()
            _scheduleShaderSources()
        }
    }
    on_NormalizedGenderChanged: {
        _syncFrameBuffers()
        if (visible)
            _repaintAll()
    }
    on_TurntableDataChanged: {
        _syncFrameBuffers()
        if (visible)
            _repaintAll()
    }
    on_TargetFrameIdxChanged: _syncFrameBuffers()
    on_HasTurntableDataChanged: {
        _syncFrameBuffers()
        if (visible)
            _repaintAll()
    }
    onPrimaryMusclesChanged: if (visible) _repaintAll()
    onSecondaryMusclesChanged: if (visible) _repaintAll()
    onMeasurementsChanged: if (visible) _repaintAll()
    onShowMeasurementsChanged: if (visible) _repaintAll()
    onChipTopInsetLeftChanged: if (visible) _repaintAll()
    onChipTopInsetRightChanged: if (visible) _repaintAll()
    onYawDegChanged: if (visible && !root._hasTurntableData) _repaintAll()
    onPitchDegChanged: if (visible && !root._hasTurntableData) _repaintAll()
    onSelectedMuscleChanged: if (visible) _repaintAll()
    onSelectedZoneChanged: if (visible) _repaintAll()
    onSurfaceColorChanged: if (visible) _repaintAll()
    onOutlineColorChanged: if (visible) _repaintAll()
    onPrimaryColorChanged: if (visible) _repaintAll()
    onSecondaryColorChanged: if (visible) _repaintAll()
    onAccentColorChanged: if (visible) _repaintAll()
    onWidthChanged: if (visible) _repaintAll()
    onHeightChanged: if (visible) _repaintAll()
    onVisibleChanged: {
        if (visible) {
            _syncFrameBuffers()
            _repaintAll()
        }
    }

    onPaint: {
        const ctx = getContext("2d")
        if (root._hasTurntableData) {
            root._lastHitResult = Mannequin3D.paintTurntableOverlay(ctx, width, height, {
                data: root._turntableData,
                imageRect: root._imageRect,
                mode: root.mode,
                gender: root._normalizedGender,
                primaryMuscles: root.primaryMuscles,
                secondaryMuscles: root.secondaryMuscles,
                measurements: root.measurements,
                showMeasurements: root.showMeasurements,
                calloutLayer: "chips",
                chipTopInsetLeft: root.chipTopInsetLeft,
                chipTopInsetRight: root.chipTopInsetRight,
                yawDeg: root._shownFrameIdx * root._degPerFrame,
                tintShaderActive: root._tintShaderActive || root._useIdleSheet || (root._shaderEffectActive && root._hasMaskData),
                selectedMuscle: root.selectedMuscle,
                selectedZone: root.selectedZone,
                surfaceColor: root._colorStr(root.surfaceColor),
                outlineColor: root._colorStr(root.outlineColor),
                primaryColor: root._colorStr(root.primaryColor),
                secondaryColor: root._colorStr(root.secondaryColor),
                accentColor: root._colorStr(root.accentColor),
                textColor: root._colorStr(root.textColor),
                labelBgColor: root._colorStr(root.labelBgColor)
            })
        } else {
            root._lastHitResult = Mannequin3D.paintMannequin(ctx, width, height, {
                mode: root.mode,
                gender: root.gender,
                primaryMuscles: root.primaryMuscles,
                secondaryMuscles: root.secondaryMuscles,
                measurements: root.measurements,
                showMeasurements: root.showMeasurements,
                chipTopInsetLeft: root.chipTopInsetLeft,
                chipTopInsetRight: root.chipTopInsetRight,
                yawDeg: root.yawDeg,
                pitchDeg: root.pitchDeg,
                selectedMuscle: root.selectedMuscle,
                selectedZone: root.selectedZone,
                surfaceColor: root._colorStr(root.surfaceColor),
                outlineColor: root._colorStr(root.outlineColor),
                primaryColor: root._colorStr(root.primaryColor),
                secondaryColor: root._colorStr(root.secondaryColor),
                accentColor: root._colorStr(root.accentColor),
                textColor: root._colorStr(root.textColor),
                labelBgColor: root._colorStr(root.labelBgColor)
            })
        }
    }

    FileView {
        id: turntableDataFile
        path: !root._turntableCache[root._normalizedGender]
            ? Qt.resolvedUrl("body3d/" + root._normalizedGender + ".json")
            : ""
        preload: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            const g = root._normalizedGender
            try {
                const parsed = JSON.parse(turntableDataFile.text())
                if (parsed && Array.isArray(parsed.frames) && parsed.frames.length > 0) {
                    const nextCache = Object.assign({}, root._turntableCache)
                    nextCache[g] = parsed
                    root._turntableCache = nextCache
                    root._syncFrameBuffers()
                    if (root.visible)
                        root._repaintAll()
                }
            } catch (_err) {
                // Keep procedural fallback intact if JSON fails to parse
            }
        }
    }

    // Draw outer measurement callout leaders behind the RGBA mannequin (z: -1.5 < -1)
    // so hanging arms, forearms, hands, and torso naturally occlude every leader segment
    // with zero line pixels ever crossing over the rendered body silhouette.
    Canvas {
        id: behindLeaderCanvas
        objectName: "body3dLeaderCanvas"
        renderStrategy: Canvas.Cooperative
        anchors.fill: parent
        z: -1.5
        visible: root._hasTurntableData && root._showRings
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            if (!root._hasTurntableData || !root._showRings) {
                ctx.clearRect(0, 0, width, height)
                return
            }
            Mannequin3D.paintTurntableOverlay(ctx, width, height, {
                data: root._turntableData,
                imageRect: root._imageRect,
                mode: root.mode,
                gender: root._normalizedGender,
                measurements: root.measurements,
                showMeasurements: root.showMeasurements,
                calloutLayer: "leaders",
                chipTopInsetLeft: root.chipTopInsetLeft,
                chipTopInsetRight: root.chipTopInsetRight,
                yawDeg: root._shownFrameIdx * root._degPerFrame,
                selectedZone: root.selectedZone,
                surfaceColor: root._colorStr(root.surfaceColor),
                outlineColor: root._colorStr(root.outlineColor),
                primaryColor: root._colorStr(root.primaryColor),
                secondaryColor: root._colorStr(root.secondaryColor),
                accentColor: root._colorStr(root.accentColor),
                textColor: root._colorStr(root.textColor),
                labelBgColor: root._colorStr(root.labelBgColor)
            })
        }
    }

    Timer {
        id: idleSheetTimer
        interval: root._idleFrameMs
        repeat: true
        running: root._effectivelyVisible
            && Appearance.animationsEnabled
            && !GlobalStates.screenLocked
            && root._useIdleSheet
            && root._idleFrames > 1
        onTriggered: root._idleFrameIdx = (root._idleFrameIdx + 1) % root._idleFrames
    }

    NumberAnimation {
        id: idlePhaseAnim
        target: root
        property: "_idlePhase"
        from: 0.0
        to: Math.PI * 4.0
        duration: 8400
        loops: Animation.Infinite
        running: root._effectivelyVisible
            && Appearance.animationsEnabled
            && !GlobalStates.screenLocked
            && root.idleAnimationEnabled
            && root._shaderEffectActive
            && !root._useIdleSheet
            && !orbitMouseArea.pressed
            && !yawAnim.running
    }

    Repeater {
        id: sheetRepeater
        model: root._sheetCount
        onItemAdded: root._sheetsRevision += 1
        onItemRemoved: root._sheetsRevision += 1
        delegate: Item {
            id: sheetSlot
            required property int index
            readonly property alias sheetImg: sheetImage
            objectName: "body3dSheetBuffer_" + index
            z: -1
            x: root._imageRect.x
            y: root._imageRect.y
            width: root._imageRect.w
            height: root._imageRect.h
            clip: true
            visible: root._hasTurntableData && root._shownSheetIdx === index && sheetImage.status === Image.Ready

            Image {
                id: sheetImage
                x: -root._tileCol(root._shownFrameIdx) * root._imageRect.w
                y: -root._tileRow(root._shownFrameIdx) * root._imageRect.h
                width: root._imageRect.w * root._beautyCols
                height: root._imageRect.h * root._beautyRows
                source: (root._effectivelyVisible && root._hasTurntableData && !root._preferIdleAssets
                    && (sheetSlot.index === root._targetSheetIdx || sheetSlot.index === root._shownSheetIdx))
                    ? root._sheetUrlForSheet(sheetSlot.index)
                    : ""
                opacity: root._useIdleSheet ? 0 : 1
                asynchronous: true
                cache: false
                smooth: true
                sourceSize: Qt.size(
                    Math.max(1, Math.round(root._beautyCols * root._beautyTileW * root._beautyDecodeScale)),
                    Math.max(1, Math.round(root._beautyRows * root._beautyTileH * root._beautyDecodeScale))
                )
                onStatusChanged: {
                    if (status === Image.Ready) {
                        root._sheetsRevision += 1
                        if (sheetSlot.index === root._targetSheetIdx)
                            root._syncFrameBuffers()
                        root._scheduleShaderSources()
                    }
                }
            }
        }
    }

    // 16-frame 3D Blender Relaxed Idle Animation Loop (natural breathing, posture sway & relaxed hands)
    Item {
        id: idleSheetClip
        objectName: "body3dIdleSheetBuffer"
        z: -0.9
        x: root._imageRect.x
        y: root._imageRect.y
        width: root._imageRect.w
        height: root._imageRect.h
        clip: true
        visible: root._useIdleSheet

        Image {
            id: idleBeautyImage
            x: -(root._idleFrameIdx % root._idleCols) * root._imageRect.w
            y: -Math.floor(root._idleFrameIdx / root._idleCols) * root._imageRect.h
            width: root._imageRect.w * root._idleCols
            height: root._imageRect.h * root._idleRows
            source: root._preferIdleAssets ? root._idleSheetUrl : ""
            asynchronous: true
            cache: false
            smooth: true
            sourceSize: Qt.size(
                Math.max(1, Math.round(root._idleCols * root._beautyTileW * root._beautyDecodeScale)),
                Math.max(1, Math.round(root._idleRows * root._beautyTileH * root._beautyDecodeScale))
            )
            onStatusChanged: {
                if (status === Image.Ready)
                    root._scheduleShaderSources()
            }
        }
    }

    Image {
        id: idleMaskImage
        z: -2
        x: 0
        y: 0
        width: root._idleCols * root._maskTileW
        height: root._idleRows * root._maskTileH
        source: (root._preferIdleAssets && root._needMask && root._slotVecs.activeCount > 0)
            ? root._idleMaskSheetUrl
            : ""
        visible: false
        smooth: false
        mipmap: false
        asynchronous: true
        cache: false
        sourceSize: Qt.size(root._idleCols * root._maskTileW, root._idleRows * root._maskTileH)
        onStatusChanged: {
            if (status === Image.Ready)
                root._scheduleShaderSources()
        }
    }

    Image {
        id: maskSheet
        z: -2
        x: 0
        y: 0
        width: root._maskCols * root._maskTileW
        height: root._maskRows * root._maskTileH
        source: (root._effectivelyVisible && root._hasTurntableData && !root._preferIdleAssets
            && root._needMask && root._slotVecs.activeCount > 0)
            ? root._maskSheetUrl
            : ""
        visible: false
        smooth: false
        mipmap: false
        asynchronous: true
        cache: false
        sourceSize: Qt.size(root._maskCols * root._maskTileW, root._maskRows * root._maskTileH)
        onStatusChanged: {
            if (status === Image.Ready)
                root._scheduleShaderSources()
        }
    }

    ShaderEffectSource {
        id: beautySource
        visible: false
        hideSource: root._shaderEffectActive
        smooth: true
        live: false
        textureSize: Qt.size(
            Math.max(1, Math.round(root._beautyTileW * root._beautyDecodeScale)),
            Math.max(1, Math.round(root._beautyTileH * root._beautyDecodeScale))
        )
        sourceItem: root._shaderEffectActive
            ? (root._useIdleSheet ? idleBeautyImage : root._activeBeautyBuf)
            : null
        sourceRect: root._useIdleSheet
            ? Qt.rect(
                (root._idleFrameIdx % root._idleCols) * Math.max(1, root._imageRect.w),
                Math.floor(root._idleFrameIdx / root._idleCols) * Math.max(1, root._imageRect.h),
                Math.max(1, root._imageRect.w),
                Math.max(1, root._imageRect.h)
            )
            : Qt.rect(
                root._tileCol(root._shownFrameIdx) * Math.max(1, root._imageRect.w),
                root._tileRow(root._shownFrameIdx) * Math.max(1, root._imageRect.h),
                Math.max(1, root._imageRect.w),
                Math.max(1, root._imageRect.h)
            )
    }

    ShaderEffectSource {
        id: maskSource
        visible: false
        hideSource: true
        smooth: false
        mipmap: false
        live: false
        textureSize: Qt.size(root._maskTileW, root._maskTileH)
        sourceItem: (root._shaderEffectActive && root._hasActiveTint)
            ? (root._useIdleSheet ? idleMaskImage : maskSheet)
            : null
        sourceRect: root._useIdleSheet
            ? Qt.rect(
                (root._idleFrameIdx % root._idleCols) * root._maskTileW,
                Math.floor(root._idleFrameIdx / root._idleCols) * root._maskTileH,
                root._maskTileW,
                root._maskTileH
            )
            : Qt.rect(
                (root._shownFrameIdx % root._maskCols) * root._maskTileW,
                Math.floor(root._shownFrameIdx / root._maskCols) * root._maskTileH,
                root._maskTileW,
                root._maskTileH
            )
    }

    ShaderEffect {
        id: tintEffect
        z: -0.5
        x: root._imageRect.x
        y: root._imageRect.y
        width: root._imageRect.w
        height: root._imageRect.h
        visible: root._shaderEffectActive
        blending: true
        fragmentShader: Qt.resolvedUrl("BodyMuscleTint.frag.qsb")
        readonly property var beauty: beautySource
        readonly property var mask: root._hasActiveTint ? maskSource : beautySource
        readonly property vector4d pri0: root._slotVecs.pri0
        readonly property vector4d pri1: root._slotVecs.pri1
        readonly property vector4d sec0: root._slotVecs.sec0
        readonly property vector4d sec1: root._slotVecs.sec1
        readonly property color colPrimary: root.primaryColor
        readonly property color colSecondary: root.secondaryColor
        readonly property vector4d params: Qt.vector4d(1.0 / root._maskTileW, 1.0 / root._maskTileH, 0.78, 0.0)
        readonly property vector4d maskTile: root._maskTileVec
        readonly property vector4d idleAnim: root._idleAnimVec
    }

    MouseArea {
        id: orbitMouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property real _pressX: 0
        property real _pressY: 0
        property real _lastX: 0
        property real _lastY: 0
        property bool _dragged: false

        onPressed: mouse => {
            yawAnim.stop()
            root.yawDeg = root._normYawDeg
            _pressX = mouse.x
            _pressY = mouse.y
            _lastX = mouse.x
            _lastY = mouse.y
            _dragged = false
        }

        onDoubleClicked: root.animateToYaw(24)

        onPositionChanged: mouse => {
            if (!pressed)
                return
            const dx = mouse.x - _lastX
            const dy = mouse.y - _lastY
            _lastX = mouse.x
            _lastY = mouse.y
            if (Math.hypot(mouse.x - _pressX, mouse.y - _pressY) > 5)
                _dragged = true
            root.yawDeg = ((root.yawDeg + dx * 0.85) % 360 + 360) % 360
        }

        onReleased: mouse => {
            if (_dragged)
                return
            const hit = Mannequin3D.hitTestCanvas(root._lastHitResult, mouse.x, mouse.y)
            if (hit.kind === "zone" && hit.key) {
                root.selectedZone = hit.key
                root.zoneClicked(hit.key)
            } else if (hit.kind === "muscle" && hit.key) {
                root.selectedMuscle = hit.key
                root.muscleClicked(hit.key)
            }
        }
    }
}
