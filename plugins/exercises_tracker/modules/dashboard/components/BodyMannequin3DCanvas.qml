pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "BodyMannequin3DEngine.js" as Mannequin3D

Canvas {
    id: root

    property string mode: "muscle" // "muscle" | "body"
    property string gender: "male" // "male" | "female"
    property var primaryMuscles: []
    property var secondaryMuscles: []
    property var measurements: ({})
    property bool showMeasurements: false

    property real yawDeg: 22
    property real pitchDeg: 4
    property string selectedMuscle: ""
    property string selectedZone: ""

    property color surfaceColor: "#1b202b"
    property color outlineColor: "#75829b"
    property color primaryColor: "#e05c4e"
    property color secondaryColor: "#dea24a"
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
    readonly property int _frameCount: root._hasTurntableData ? root._turntableData.frames.length : 60
    readonly property real _degPerFrame: root._hasTurntableData ? (Number(root._turntableData.degPerFrame) || (360.0 / _frameCount)) : 6.0
    readonly property real _normYawDeg: ((Number(root.yawDeg) || 0) % 360 + 360) % 360
    readonly property real _exactFrame: _normYawDeg / _degPerFrame
    readonly property int _targetFrameIdx: ((Math.round(_exactFrame) % _frameCount) + _frameCount) % _frameCount
    property int _shownFrameIdx: 0
    property bool _frontIsA: true
    readonly property bool _frameReady: root._hasTurntableData
        && ((root._frontIsA ? bufA.status : bufB.status) === Image.Ready)
        && (String(root._frontIsA ? bufA.source : bufB.source) === String(root._frameUrl(root._targetFrameIdx)))
        && (root._shownFrameIdx === root._targetFrameIdx)

    readonly property bool _showRings: root.showMeasurements === true || root.mode === "body"
    readonly property real _chipW: Math.round(Math.max(78, Math.min(112, root.width * 0.22)))
    readonly property real _padX: root._showRings ? (root._chipW + 16) : 8
    readonly property var _imageRect: {
        const availW = Math.max(24, root.width - root._padX * 2)
        const availH = Math.max(48, root.height - 24)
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

    function _frameUrl(idx): string {
        if (!root._hasTurntableData)
            return ""
        const pad = idx < 10 ? ("0" + idx) : String(idx)
        return Qt.resolvedUrl("body3d/" + root._normalizedGender + "_" + pad + ".webp")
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
            root.yawDeg = 22
            root.pitchDeg = 4
        }
        root._syncFrameBuffers()
        if (!root._hasTurntableData)
            root.requestPaint()
    }

    function _promoteIfReady(buf: Image, isBufA: bool): void {
        if (!root._hasTurntableData)
            return
        const wantIdx = root._targetFrameIdx
        const wantUrl = String(root._frameUrl(wantIdx))
        if (String(buf.source) !== wantUrl || buf.status !== Image.Ready)
            return
        if (root._frontIsA === isBufA && root._shownFrameIdx === wantIdx)
            return
        root._frontIsA = isBufA
        root._shownFrameIdx = wantIdx
        root.requestPaint()
    }

    function _syncFrameBuffers(): void {
        if (!root._hasTurntableData)
            return
        const target = root._targetFrameIdx
        const wantUrl = String(root._frameUrl(target))
        const frontBuf = root._frontIsA ? bufA : bufB
        const backBuf = root._frontIsA ? bufB : bufA
        const backIsA = !root._frontIsA
        if (root._shownFrameIdx === target && String(frontBuf.source) === wantUrl && frontBuf.status === Image.Ready)
            return
        if (String(backBuf.source) !== wantUrl)
            backBuf.source = wantUrl
        if (backBuf.status === Image.Ready)
            root._promoteIfReady(backBuf, backIsA)
    }

    function _colorStr(c): string {
        return Qt.rgba(Math.min(0.92, c.r), Math.min(0.92, c.g), Math.min(0.92, c.b), c.a).toString()
    }

    onModeChanged: if (visible) requestPaint()
    on_NormalizedGenderChanged: {
        _syncFrameBuffers()
        if (visible && !root._hasTurntableData)
            requestPaint()
    }
    on_TurntableDataChanged: _syncFrameBuffers()
    on_TargetFrameIdxChanged: _syncFrameBuffers()
    on_HasTurntableDataChanged: _syncFrameBuffers()
    onPrimaryMusclesChanged: if (visible) requestPaint()
    onSecondaryMusclesChanged: if (visible) requestPaint()
    onMeasurementsChanged: if (visible) requestPaint()
    onShowMeasurementsChanged: if (visible) requestPaint()
    onYawDegChanged: if (visible && !root._hasTurntableData) requestPaint()
    onPitchDegChanged: if (visible && !root._hasTurntableData) requestPaint()
    onSelectedMuscleChanged: if (visible) requestPaint()
    onSelectedZoneChanged: if (visible) requestPaint()
    onSurfaceColorChanged: if (visible) requestPaint()
    onOutlineColorChanged: if (visible) requestPaint()
    onPrimaryColorChanged: if (visible) requestPaint()
    onSecondaryColorChanged: if (visible) requestPaint()
    onAccentColorChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: {
        if (visible) {
            _syncFrameBuffers()
            requestPaint()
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
                yawDeg: root._shownFrameIdx * root._degPerFrame,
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
                        root.requestPaint()
                }
            } catch (_err) {
                // Keep procedural fallback intact if JSON fails to parse
            }
        }
    }

    Image {
        id: bufA
        objectName: "body3dFrameBufferA"
        z: -1
        x: root._imageRect.x
        y: root._imageRect.y
        width: root._imageRect.w
        height: root._imageRect.h
        visible: root._hasTurntableData && root._frontIsA && status === Image.Ready
        opacity: 1
        asynchronous: true
        cache: true
        smooth: true
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(360, 720)
        onStatusChanged: {
            if (status === Image.Ready && !root._frontIsA)
                root._promoteIfReady(bufA, true)
        }
    }

    Image {
        id: bufB
        objectName: "body3dFrameBufferB"
        z: -1
        x: root._imageRect.x
        y: root._imageRect.y
        width: root._imageRect.w
        height: root._imageRect.h
        visible: root._hasTurntableData && !root._frontIsA && status === Image.Ready
        opacity: 1
        asynchronous: true
        cache: true
        smooth: true
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(360, 720)
        onStatusChanged: {
            if (status === Image.Ready && root._frontIsA)
                root._promoteIfReady(bufB, false)
        }
    }

    MouseArea {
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

        onDoubleClicked: root.animateToYaw(22)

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
