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

Rectangle {
    id: root

    property var exerciseMeta: null
    property var steps: []
    property string previewUrl: ""
    property string animationUrl: ""
    property bool showCues: true
    property bool playing: true
    property bool allowExpand: true
    property bool compactToolbar: root.width < 290
    property int activeStepIndex: 0
    property real _phase: 0.0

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
    readonly property string effectiveAnimationUrl: (root._demo3dEntry && root._demo3dEntry.animation)
        ? String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.animation))
        : String(root.animationUrl || "").trim()
    readonly property string effectivePreviewUrl: (root._demo3dEntry && root._demo3dEntry.preview)
        ? String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.preview))
        : String(root.previewUrl || "").trim()
    readonly property bool hasAnimationMedia: root.effectiveAnimationUrl.length > 0
    readonly property bool hasPreviewMedia: root.effectivePreviewUrl.length > 0
    readonly property bool hasVaultMedia: root.hasAnimationMedia || root.hasPreviewMedia
    readonly property string effectiveSourceMode: root.hasVaultMedia ? "vault" : "clean"
    readonly property string anchorsPath: {
        if (root._demo3dEntry && root._demo3dEntry.anchors)
            return String(Qt.resolvedUrl("demo3d/" + root._demo3dEntry.anchors))
        const u = root.effectiveAnimationUrl || root.effectivePreviewUrl
        if (!u.startsWith("file://"))
            return ""
        const stripped = u.replace(/-preview\.(?:webp|png|jpg|jpeg)$/i, "").replace(/\.(?:gif|webp|png|jpg|jpeg)$/i, "")
        return stripped.length > 0 ? (stripped + ".anchors.json") : ""
    }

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

    signal expandRequested()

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
        demoCanvas.requestPaint()
    }
    onStepsChanged: {
        root.activeStepIndex = 0
        demoCanvas.requestPaint()
    }
    onShowCuesChanged: demoCanvas.requestPaint()
    onActiveStepIndexChanged: demoCanvas.requestPaint()
    onEffectiveSourceModeChanged: demoCanvas.requestPaint()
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
                if (parsed && typeof parsed === "object" && parsed.exercises && typeof parsed.exercises === "object")
                    root.demo3dManifest = parsed
                else
                    root.demo3dManifest = null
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

    radius: 12
    color: root.stageBgColor
    border.width: 1
    border.color: root.borderColor
    clip: true

    Timer {
        id: animTimer
        interval: 33
        repeat: true
        running: root.visible && root.playing && root.effectiveSourceMode === "clean"
        onTriggered: {
            root._phase = (root._phase + 0.014) % 1.0
            demoCanvas.requestPaint()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 4

        // Compact Top Controls Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Item { Layout.fillWidth: true }

            // Play / Pause toggle
            RippleButton {
                id: playPauseBtn
                implicitHeight: 24
                implicitWidth: 26
                buttonRadius: 7
                toggled: root.playing
                colBackground: root.pillBgColor
                colBackgroundHover: root.pillHoverColor
                colBackgroundToggled: root.pillToggledColor
                colBackgroundToggledHover: root.pillToggledHoverColor
                onClicked: root.playing = !root.playing
                contentItem: Item {
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.playing ? "pause" : "play_arrow"
                        iconSize: 14
                        color: playPauseBtn.toggled ? root.toggledTextColor : root.textColor
                    }
                }
                StyledToolTip { text: root.playing ? Translation.tr("Pause demo") : Translation.tr("Play demo") }
            }

            // Show / Hide Step Anchors & Arrows toggle
            RippleButton {
                id: cuesToggleBtn
                objectName: "exerciseDemoCuesToggleButton"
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

            // Optional Expand modal trigger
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

        // Main Flat Demo Surface
        Item {
            id: demoSurfaceItem
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 112

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "#161920"
                visible: root.effectiveSourceMode === "vault"
            }

            // Standardized Vault GIF / 3D WebP Demo
            AnimatedImage {
                id: vaultAnimated
                anchors.fill: parent
                visible: root.effectiveSourceMode === "vault" && root.hasAnimationMedia
                source: visible ? root.effectiveAnimationUrl : ""
                playing: visible && root.playing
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
                visible: root.effectiveSourceMode === "vault"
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

            // Clean Interactive Canvas (renders animated placeholder diagram + step pins & arrows,
            // or interactive step pins overlay when Vault GIF/preview mode is active)
            Canvas {
                id: demoCanvas
                objectName: "exerciseDemoCanvas"
                anchors.fill: parent
                visible: root.effectiveSourceMode === "clean" || root.showCues
                onWidthChanged: if (visible) requestPaint()
                onHeightChanged: if (visible) requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    let mediaRect = { x: 0, y: 0, w: width, h: height }
                    if (root.effectiveSourceMode === "vault") {
                        const pw = vaultAnimated.visible ? vaultAnimated.paintedWidth : (vaultPoster.visible ? vaultPoster.paintedWidth : 0)
                        const ph = vaultAnimated.visible ? vaultAnimated.paintedHeight : (vaultPoster.visible ? vaultPoster.paintedHeight : 0)
                        if (pw > 0 && ph > 0)
                            mediaRect = { x: (width - pw) * 0.5, y: (height - ph) * 0.5, w: pw, h: ph }
                    }
                    root._lastHitResult = DemoEngine.paintDemoStage(ctx, width, height, {
                        exerciseMeta: root.exerciseMeta,
                        steps: root.steps,
                        phase: root._phase,
                        playing: root.playing,
                        activeStepIndex: root.clampedStepIndex,
                        showCues: root.showCues,
                        overlayOnly: root.effectiveSourceMode !== "clean",
                        anchors: root.anchorsData,
                        mediaRect: mediaRect,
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
            border.width: 1
            border.color: root.borderColor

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
