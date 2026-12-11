pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    id: root

    property var anatomyData: null
    property string gender: "male"
    property var primaryMuscles: []
    property var secondaryMuscles: []
    property string selectedMuscle: ""

    property color primaryColor: Appearance.colors.colPrimary
    property color secondaryColor: Qt.tint(Qt.color("#e0af68"), Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.16))
    property color surfaceColor: Appearance.colors.colLayer1Base
    property color textColor: Appearance.colors.colOnSurface
    property color subtextColor: Appearance.colors.colSubtext
    property color borderColor: Appearance.colors.colLayer0Border
    property color accentForegroundColor: Appearance.colors.colOnPrimary
    property bool interactive: true

    property var _bridgeHolder: null
    property var _hoverHit: null
    property real _lastPointerX: -1
    property real _lastPointerY: -1
    readonly property var _lib: root.anatomyData || (root._bridgeHolder ? root._bridgeHolder.lib : null)
    readonly property string hoveredMuscle: root._hoverHit ? String(root._hoverHit.muscleKey || "") : ""
    readonly property var lastHoverHit: root._hoverHit
    readonly property string _normalizedGender: String(root.gender || "").toLowerCase() === "female" ? "female" : "male"

    signal muscleClicked(string muscleKey)

    Component.onCompleted: {
        if (!root.anatomyData) {
            const baseUrl = String(Qt.resolvedUrl("."))
            const rel = baseUrl.indexOf("/modules/nexus/") !== -1
                ? "../NexusExerciseAnatomyData.js"
                : "../ExerciseAnatomyData.js"
            try {
                root._bridgeHolder = Qt.createQmlObject(
                    'import QtQuick; import "' + rel + '" as Lib; QtObject { readonly property var lib: Lib }',
                    root,
                    baseUrl + "_anatomyBridge.qml"
                )
            } catch (_err) {
                root._bridgeHolder = null
            }
        }
        root._requestCanvasPaint()
    }

    Component.onDestruction: {
        if (root._bridgeHolder) {
            root._bridgeHolder.destroy()
            root._bridgeHolder = null
        }
    }

    function _colorStr(c): string {
        const col = Qt.color(c)
        return Qt.rgba(col.r, col.g, col.b, col.a).toString()
    }

    function _requestCanvasPaint(): void {
        if (root.visible && anatomyCanvas.width > 4 && anatomyCanvas.height > 4)
            anatomyCanvas.requestPaint()
    }

    function hitTestAt(px: real, py: real): var {
        const lib = root._lib
        if (!lib || typeof lib.hitTestTargetMuscle2D !== "function")
            return null
        return lib.hitTestTargetMuscle2D(px, py, anatomyCanvas.width, anatomyCanvas.height, {
            gender: root._normalizedGender,
            primaryMuscles: root.primaryMuscles,
            secondaryMuscles: root.secondaryMuscles
        })
    }

    function _refreshHoverHit(): void {
        if (!root.interactive || !root.visible) {
            root._lastPointerX = -1
            root._lastPointerY = -1
            if (root._hoverHit !== null)
                root._hoverHit = null
            return
        }
        if (root._hoverHit !== null && root._lastPointerX >= 0 && root._lastPointerY >= 0)
            root._hoverHit = root.hitTestAt(root._lastPointerX, root._lastPointerY)
    }

    on_LibChanged: {
        root._refreshHoverHit()
        root._requestCanvasPaint()
    }
    on_NormalizedGenderChanged: {
        root._hoverHit = null
        root._requestCanvasPaint()
    }
    onPrimaryMusclesChanged: {
        root._refreshHoverHit()
        root._requestCanvasPaint()
    }
    onSecondaryMusclesChanged: {
        root._refreshHoverHit()
        root._requestCanvasPaint()
    }
    onSelectedMuscleChanged: root._requestCanvasPaint()
    onPrimaryColorChanged: root._requestCanvasPaint()
    onSecondaryColorChanged: root._requestCanvasPaint()
    onSurfaceColorChanged: root._requestCanvasPaint()
    onTextColorChanged: root._requestCanvasPaint()
    onSubtextColorChanged: root._requestCanvasPaint()
    onBorderColorChanged: root._requestCanvasPaint()
    onInteractiveChanged: {
        if (!root.interactive) {
            root._lastPointerX = -1
            root._lastPointerY = -1
            if (root._hoverHit !== null) {
                root._hoverHit = null
                root._requestCanvasPaint()
            }
        }
    }
    onVisibleChanged: {
        if (!visible) {
            root._lastPointerX = -1
            root._lastPointerY = -1
            root._hoverHit = null
        } else {
            root._requestCanvasPaint()
        }
    }

    Canvas {
        id: anatomyCanvas
        objectName: "targetMuscle2DCanvasSurface"
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onAvailableChanged: if (available) root._requestCanvasPaint()
        onWidthChanged: {
            if (root._hoverHit !== null)
                root._hoverHit = null
            root._requestCanvasPaint()
        }
        onHeightChanged: {
            if (root._hoverHit !== null)
                root._hoverHit = null
            root._requestCanvasPaint()
        }

        onPaint: {
            const ctx = getContext("2d")
            const lib = root._lib
            if (!lib || typeof lib.paintTargetMuscle2D !== "function") {
                ctx.clearRect(0, 0, width, height)
                return
            }
            lib.paintTargetMuscle2D(ctx, width, height, {
                gender: root._normalizedGender,
                primaryMuscles: root.primaryMuscles,
                secondaryMuscles: root.secondaryMuscles,
                selectedMuscle: root.selectedMuscle,
                hoveredMuscle: root.hoveredMuscle,
                primaryColor: root._colorStr(root.primaryColor),
                secondaryColor: root._colorStr(root.secondaryColor),
                surfaceColor: root._colorStr(root.surfaceColor),
                textColor: root._colorStr(root.textColor),
                subtextColor: root._colorStr(root.subtextColor),
                borderColor: root._colorStr(root.borderColor)
            })
        }
    }

    MouseArea {
        id: pointerArea
        objectName: "targetMuscle2DPointerArea"
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        acceptedButtons: Qt.LeftButton
        cursorShape: (root.interactive && root._hoverHit !== null) ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPositionChanged: mouse => {
            root._lastPointerX = mouse.x
            root._lastPointerY = mouse.y
            const hit = root.hitTestAt(mouse.x, mouse.y)
            const prevKey = root._hoverHit ? (root._hoverHit.muscleKey + ":" + root._hoverHit.side + ":" + root._hoverHit.role) : ""
            const nextKey = hit ? (hit.muscleKey + ":" + hit.side + ":" + hit.role) : ""
            if (prevKey !== nextKey) {
                root._hoverHit = hit
                root._requestCanvasPaint()
            } else if (hit && root._hoverHit) {
                if (Math.abs(hit.anchorX - root._hoverHit.anchorX) > 1 || Math.abs(hit.anchorY - root._hoverHit.anchorY) > 1)
                    root._hoverHit = hit
            }
        }

        onExited: {
            root._lastPointerX = -1
            root._lastPointerY = -1
            if (root._hoverHit !== null) {
                root._hoverHit = null
                root._requestCanvasPaint()
            }
        }

        onClicked: mouse => {
            root._lastPointerX = mouse.x
            root._lastPointerY = mouse.y
            const hit = root.hitTestAt(mouse.x, mouse.y)
            if (hit && hit.muscleKey) {
                root._hoverHit = hit
                root.muscleClicked(String(hit.muscleKey))
                root._requestCanvasPaint()
            }
        }
    }

    // Floating Abyss tonal hover callout pill (clamped strictly inside canvas bounds, zero clipping)
    Rectangle {
        id: hoverCallout
        objectName: "targetMuscle2DHoverCallout"
        z: 8
        visible: root.interactive && root._hoverHit !== null && root.width >= 110 && root.height >= 72
        readonly property bool _isDark: Qt.color(root.surfaceColor).hslLightness < 0.5
        readonly property color _roleColor: {
            const r = String(root._hoverHit?.role ?? "inactive")
            if (r === "primary")
                return root.primaryColor
            if (r === "secondary")
                return root.secondaryColor
            return root.subtextColor
        }
        readonly property string _roleLabel: {
            const r = String(root._hoverHit?.role ?? "inactive")
            if (r === "primary")
                return Translation.tr("Primary")
            if (r === "secondary")
                return Translation.tr("Secondary")
            return Translation.tr("Inactive")
        }
        readonly property real _pad: 6
        readonly property real _rawX: (Number(root._hoverHit?.anchorX) || 0) - width * 0.5
        readonly property real _aboveY: (Number(root._hoverHit?.anchorY) || 0) - height - 10
        readonly property real _belowY: (Number(root._hoverHit?.anchorY) || 0) + 18

        width: Math.min(Math.max(40, root.width - _pad * 2), calloutRow.implicitWidth + 16)
        height: calloutRow.implicitHeight + 8
        x: Math.round(Math.max(_pad, Math.min(root.width - width - _pad, _rawX)))
        y: Math.round(Math.max(_pad, Math.min(root.height - height - _pad, _aboveY >= _pad ? _aboveY : _belowY)))
        radius: height * 0.5
        clip: true
        color: ColorUtils.tonalStep(root.surfaceColor, _isDark ? 0.06 : -0.05, 1.06)
        border.width: 1
        border.color: ColorUtils.mix(_roleColor, root.borderColor, 0.55)

        RowLayout {
            id: calloutRow
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 5

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 7
                Layout.preferredHeight: 7
                radius: 3.5
                color: hoverCallout._roleColor
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: String(root._hoverHit?.displayName ?? "")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                maximumLineCount: 1
                color: ColorUtils.ensureReadable(root.textColor, hoverCallout.color, 5.0)
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: "· " + hoverCallout._roleLabel
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Medium
                maximumLineCount: 1
                color: ColorUtils.ensureReadable(
                    String(root._hoverHit?.role ?? "inactive") === "inactive" ? root.subtextColor : hoverCallout._roleColor,
                    hoverCallout.color,
                    4.5
                )
            }
        }
    }
}
