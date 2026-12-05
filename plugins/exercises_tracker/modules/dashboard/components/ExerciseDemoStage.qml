pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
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
    property string demoMode: "clean" // "clean" | "vault"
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

    readonly property bool hasAnimationMedia: String(root.animationUrl || "").trim().length > 0
    readonly property bool hasPreviewMedia: String(root.previewUrl || "").trim().length > 0
    readonly property bool hasVaultMedia: root.hasAnimationMedia || root.hasPreviewMedia
    readonly property string _requestedSourceMode: root._localModeOverride.length > 0 ? root._localModeOverride : root.demoMode
    readonly property string effectiveSourceMode: (root._requestedSourceMode === "vault" && root.hasVaultMedia) ? "vault" : "clean"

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
    property string _localModeOverride: ""
    property string userPreferredSourceMode: ""

    signal expandRequested()
    signal sourceModeSelected(string mode)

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
    onDemoModeChanged: {
        root._localModeOverride = ""
        demoCanvas.requestPaint()
    }
    onEffectiveSourceModeChanged: demoCanvas.requestPaint()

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

            // Clean vs Vault switch (shown only when Vault media exists)
            Rectangle {
                visible: root.hasVaultMedia
                radius: 8
                color: root.surfaceCardColor
                implicitHeight: 24
                implicitWidth: sourceToggleRow.implicitWidth + 4
                Layout.alignment: Qt.AlignVCenter

                RowLayout {
                    id: sourceToggleRow
                    anchors.centerIn: parent
                    spacing: 2

                    RippleButton {
                        id: cleanModeBtn
                        implicitHeight: 20
                        implicitWidth: cleanLbl.implicitWidth + 12
                        buttonRadius: 6
                        toggled: root.effectiveSourceMode === "clean"
                        colBackground: "transparent"
                        colBackgroundHover: root.pillHoverColor
                        colBackgroundToggled: root.pillToggledColor
                        colBackgroundToggledHover: root.pillToggledHoverColor
                        onClicked: {
                            root._localModeOverride = "clean"
                            root.userPreferredSourceMode = "clean"
                            root.sourceModeSelected("clean")
                            demoCanvas.requestPaint()
                        }
                        contentItem: Item {
                            implicitWidth: cleanLbl.implicitWidth
                            implicitHeight: cleanLbl.implicitHeight
                            StyledText {
                                id: cleanLbl
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                text: root.compactToolbar ? "Demo" : "Clean"
                                font.pixelSize: 10
                                font.weight: cleanModeBtn.toggled ? Font.DemiBold : Font.Medium
                                color: cleanModeBtn.toggled ? root.toggledTextColor : root.mutedColor
                            }
                        }
                        StyledToolTip { text: Translation.tr("Clean theme-matched animated demo") }
                    }

                    RippleButton {
                        id: vaultModeBtn
                        implicitHeight: 20
                        implicitWidth: vaultLbl.implicitWidth + 12
                        buttonRadius: 6
                        toggled: root.effectiveSourceMode === "vault"
                        colBackground: "transparent"
                        colBackgroundHover: root.pillHoverColor
                        colBackgroundToggled: root.pillToggledColor
                        colBackgroundToggledHover: root.pillToggledHoverColor
                        onClicked: {
                            root._localModeOverride = "vault"
                            root.userPreferredSourceMode = "vault"
                            root.sourceModeSelected("vault")
                            demoCanvas.requestPaint()
                        }
                        contentItem: Item {
                            implicitWidth: vaultLbl.implicitWidth
                            implicitHeight: vaultLbl.implicitHeight
                            StyledText {
                                id: vaultLbl
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                text: "Vault"
                                font.pixelSize: 10
                                font.weight: vaultModeBtn.toggled ? Font.DemiBold : Font.Medium
                                color: vaultModeBtn.toggled ? root.toggledTextColor : root.mutedColor
                            }
                        }
                        StyledToolTip { text: Translation.tr("Standardized Vault demo GIF / preview") }
                    }
                }
            }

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
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 112

            // Standardized Vault GIF / Static Preview
            AnimatedImage {
                id: vaultAnimated
                anchors.fill: parent
                visible: root.effectiveSourceMode === "vault" && root.hasAnimationMedia
                source: visible ? root.animationUrl : ""
                playing: visible && root.playing
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                smooth: true
            }

            Image {
                id: vaultPoster
                anchors.fill: parent
                visible: root.effectiveSourceMode === "vault"
                    && (!root.hasAnimationMedia || vaultAnimated.status !== AnimatedImage.Ready)
                    && root.hasPreviewMedia
                source: visible ? root.previewUrl : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                sourceSize: Qt.size(520, 347)
                smooth: true
            }

            // Clean Interactive Canvas (renders animated stick demo + step pins & arrows,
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
                    root._lastHitResult = DemoEngine.paintDemoStage(ctx, width, height, {
                        exerciseMeta: root.exerciseMeta,
                        steps: root.steps,
                        phase: root._phase,
                        playing: root.playing,
                        activeStepIndex: root.clampedStepIndex,
                        showCues: root.showCues,
                        overlayOnly: root.effectiveSourceMode !== "clean",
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
