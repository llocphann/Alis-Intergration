pragma ComponentBehavior: Bound

import QtQuick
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

    function setViewPreset(preset: string): void {
        const p = String(preset || "").toLowerCase()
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
        root.requestPaint()
    }

    function _colorStr(c): string {
        return Qt.rgba(Math.min(0.92, c.r), Math.min(0.92, c.g), Math.min(0.92, c.b), c.a).toString()
    }

    onModeChanged: if (visible) requestPaint()
    onGenderChanged: if (visible) requestPaint()
    onPrimaryMusclesChanged: if (visible) requestPaint()
    onSecondaryMusclesChanged: if (visible) requestPaint()
    onMeasurementsChanged: if (visible) requestPaint()
    onShowMeasurementsChanged: if (visible) requestPaint()
    onYawDegChanged: if (visible) requestPaint()
    onPitchDegChanged: if (visible) requestPaint()
    onSelectedMuscleChanged: if (visible) requestPaint()
    onSelectedZoneChanged: if (visible) requestPaint()
    onSurfaceColorChanged: if (visible) requestPaint()
    onOutlineColorChanged: if (visible) requestPaint()
    onPrimaryColorChanged: if (visible) requestPaint()
    onSecondaryColorChanged: if (visible) requestPaint()
    onAccentColorChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
        const ctx = getContext("2d")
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
            _pressX = mouse.x
            _pressY = mouse.y
            _lastX = mouse.x
            _lastY = mouse.y
            _dragged = false
        }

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
            root.pitchDeg = Math.max(-20, Math.min(20, root.pitchDeg + dy * 0.35))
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
