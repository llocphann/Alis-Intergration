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
import "." as LocalComp
import "../ExerciseAnatomyData.js" as ExerciseAnatomyData

ColumnLayout {
    id: exerciseDetailPanel
    property var hostRoot: null
    readonly property var root: hostRoot
    component PillButton: LocalComp.ExercisesPillButton { hostRoot: exerciseDetailPanel.hostRoot }
    objectName: "exercisesDetailPanel"
    visible: root.inspectedExercise !== null
    anchors.fill: parent
    spacing: exerciseDetailPanel.height < 260 ? 5 : 10

    readonly property var detail: root.inspectedDetail
    // Unified Target Muscle & Exercise Demo stage mode: "demo" (exercise demo w/ live muscle highlights) | "orbit" (Target Muscle 3D/2D map)
    property string stageMode: "demo"
    readonly property bool use2DTargetMuscle: String(root.backend?.preferences?.targetMuscleDisplayMode ?? "3d") === "2d"

    Connections {
        target: exerciseDetailPanel.root
        function onInspectedExerciseIdChanged() {
            exerciseDetailPanel.stageMode = "demo"
        }
    }

    // Detail Header: Back to Body Tracker + Title + Quick Rest Timer
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 8

        PillButton {
            objectName: "exercisesDetailBackButton"
            iconName: "arrow_back"
            label: Translation.tr("Body Tracker")
            onClicked: root.inspectedExerciseId = ""
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 0

            StyledText {
                objectName: "exercisesDetailTitle"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.inspectedExercise?.name || exerciseDetailPanel.detail?.name || ""
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: root.colText
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: {
                    const ex = root.inspectedExercise
                    const dt = exerciseDetailPanel.detail
                    const parts = []
                    if (dt?.level)
                        parts.push(dt.level)
                    if (ex)
                        parts.push(root.backend?.formatExerciseTarget(ex) ?? "")
                    return parts.filter(p => p.length > 0).join(" · ")
                }
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: root.colSubtext
                elide: Text.ElideRight
            }
        }

        PillButton {
            objectName: "exercisesDetailRestButton"
            iconName: "timer"
            label: root.inspectedExercise
                ? (Number(root.inspectedExercise.restSec) > 0 ? (root.inspectedExercise.restSec + "s") : Translation.tr("No rest"))
                : ""
            enabled: Number(root.inspectedExercise?.restSec ?? 0) > 0
            opacity: enabled ? 1.0 : 0.65
            onClicked: {
                if (root.inspectedExercise && Number(root.inspectedExercise.restSec) > 0)
                    root.backend?.startRestTimer(root.inspectedExercise.restSec, root.inspectedExercise.name)
            }
            StyledToolTip {
                text: Number(root.inspectedExercise?.restSec ?? 0) > 0
                    ? Translation.tr("Start rest countdown on Timer Edgebar")
                    : Translation.tr("No rest configured for this exercise")
            }
        }
    }

    // 1. Unified 3D Target Muscles & Exercise Demo Card (fixed-height fill matching left column, zero vertical scroll)
    Rectangle {
        objectName: "exercisesDetailAnatomyCard"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        Layout.minimumHeight: 104
        radius: Appearance.rounding.small
        color: root.colCardElevated
        border.width: 0
        clip: true

        ColumnLayout {
            id: anatomyCol
            anchors.fill: parent
            anchors.margins: exerciseDetailPanel.height < 260 ? 4 : 8
            spacing: exerciseDetailPanel.height < 260 ? 4 : 8

            // Header row: Target Muscles & Primary/Secondary legend
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.minimumWidth: 0
                spacing: 10

                StyledText {
                    text: Translation.tr("Target Muscles")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }

                Row {
                    spacing: 6
                    height: 18

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8
                        height: 8
                        radius: 4
                        color: root.colAccent
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Primary")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }
                    Item { width: 4; height: 1 }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8
                        height: 8
                        radius: 4
                        color: root.colSecondaryMuscle
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Secondary")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }
                }

                Item { Layout.fillWidth: true }
            }

            // Unified 3D Stage hosting BOTH 3D Animated Exercise Demo (default) and 360° Target Muscle Turntable
            Rectangle {
                id: unifiedStageRect
                objectName: "exercisesDetailUnified3DStage"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.minimumHeight: 50
                radius: Appearance.rounding.small
                color: root.colCard
                clip: true

                readonly property bool compactStageBar: unifiedStageRect.width < 365

                // Mode A (Default): 3D Model Exercise Demo with live theme-colored target muscles & interactive form cues
                LocalComp.ExerciseDemoStage {
                    id: detailDemoStage
                    objectName: "exercisesDetailDemoStage"
                    anchors.fill: parent
                    visible: exerciseDetailPanel.stageMode === "demo"
                    embedded: true
                    hideTopToolbar: true
                    prefer3DArchetype: true
                    gender: String(root.backend?.bodyProfile?.gender ?? "male")
                    topSafeInset: 34
                    exerciseMeta: exerciseDetailPanel.detail || root.inspectedExercise
                    steps: exerciseDetailPanel.detail?.steps ?? []
                    primaryMuscles: exerciseDetailPanel.detail?.primaryMuscles ?? []
                    secondaryMuscles: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                    playing: visible && root.presentationActive && root.detailDemoPlaying && root.expandedDemoMeta === null
                    externalPlayingControl: true
                    allowExpand: true
                    stageBgColor: root.colCard
                    surfaceCardColor: root.colCardElevated
                    pillBgColor: root.colInputBg
                    pillHoverColor: root.colCardHover
                    pillToggledColor: root.colToggledBg
                    pillToggledHoverColor: ColorUtils.mix(root.colAccentFill, root.colToggledBg, 0.16)
                    textColor: root.colText
                    mutedColor: root.colSubtext
                    accentColor: root.colAccent
                    primaryColor: root.colAccent
                    secondaryColor: root.colSecondaryMuscle
                    toggledTextColor: root.colOnToggled
                    activePinColor: root.colErrorText
                    borderColor: root.colBorder
                    onTogglePlayRequested: root.detailDemoPlaying = !root.detailDemoPlaying
                    onExpandRequested: {
                        root.expandedDemoMeta = ({
                            name: root.inspectedExercise?.name || exerciseDetailPanel.detail?.name || "",
                            subtitle: [
                                exerciseDetailPanel.detail?.level || "",
                                root.inspectedExercise ? (root.backend?.formatExerciseTarget(root.inspectedExercise) ?? "") : ""
                            ].filter(p => String(p).length > 0).join(" · "),
                            restSec: Number(root.inspectedExercise?.restSec) || 0,
                            equipment: String(exerciseDetailPanel.detail?.equipment || ""),
                            force: String(exerciseDetailPanel.detail?.force || ""),
                            mechanic: String(exerciseDetailPanel.detail?.mechanic || ""),
                            level: String(exerciseDetailPanel.detail?.level || ""),
                            category: String(root.inspectedExercise?.category || ""),
                            exerciseMeta: exerciseDetailPanel.detail || root.inspectedExercise,
                            steps: exerciseDetailPanel.detail?.steps ?? [],
                            tips: exerciseDetailPanel.detail?.tips ?? [],
                            primaryMuscles: exerciseDetailPanel.detail?.primaryMuscles ?? [],
                            secondaryMuscles: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                        })
                    }
                }

                // Mode B (3D): Interactive 360° 3D Target Muscle Map (silver clay mannequin)
                LocalComp.BodyMannequin3DCanvas {
                    id: detailBodyMapCanvas
                    objectName: "exercisesDetailBodyMapCanvas"
                    anchors.fill: parent
                    anchors.topMargin: 28
                    visible: exerciseDetailPanel.stageMode === "orbit" && !exerciseDetailPanel.use2DTargetMuscle
                    mode: "muscle"
                    gender: String(root.backend?.bodyProfile?.gender ?? "male")
                    primaryMuscles: exerciseDetailPanel.detail?.primaryMuscles ?? []
                    secondaryMuscles: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                    surfaceColor: root.colCard
                    outlineColor: root.colSubtext
                    primaryColor: root.colAccent
                    secondaryColor: root.colSecondaryMuscle
                    accentColor: root.colAccentFill
                    textColor: root.colText
                    labelBgColor: root.colCardElevated
                    onMuscleClicked: muscleKey => {
                        if (typeof root.toggleMuscleFilter === "function")
                            root.toggleMuscleFilter(muscleKey)
                    }
                }

                // Mode B (2D): Upgraded Interactive Dual-View 2D Target Muscle Map
                LocalComp.TargetMuscle2DCanvas {
                    id: detailTargetMuscle2D
                    objectName: "exercisesDetailTargetMuscle2D"
                    anchors.fill: parent
                    anchors.topMargin: 38
                    visible: exerciseDetailPanel.stageMode === "orbit" && exerciseDetailPanel.use2DTargetMuscle
                    anatomyData: ExerciseAnatomyData
                    gender: String(root.backend?.bodyProfile?.gender ?? "male")
                    primaryMuscles: exerciseDetailPanel.detail?.primaryMuscles ?? []
                    secondaryMuscles: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                    selectedMuscle: String(root.activeMuscleFilter ?? "")
                    primaryColor: root.colAccent
                    secondaryColor: root.colSecondaryMuscle
                    surfaceColor: root.colCard
                    textColor: root.colText
                    subtextColor: root.colSubtext
                    borderColor: root.colBorder
                    accentForegroundColor: root.colOnAccent
                    onMuscleClicked: muscleKey => {
                        if (typeof root.toggleMuscleFilter === "function")
                            root.toggleMuscleFilter(muscleKey)
                    }
                }

                // Top-left floating segmented switcher: Demo | Target Muscle
                Rectangle {
                    id: stageModeToggle
                    objectName: "exercisesDetailStageModeToggle"
                    z: 12
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.topMargin: 8
                    anchors.leftMargin: 8
                    implicitHeight: 30
                    implicitWidth: stageModeRow.implicitWidth + 6
                    radius: 15
                    color: ColorUtils.transparentize(root.colCardElevated, 0.10)
                    border.width: 1
                    border.color: ColorUtils.transparentize(root.colText, 0.88)

                    Row {
                        id: stageModeRow
                        anchors.centerIn: parent
                        spacing: 2

                        RippleButton {
                            id: modeDemoBtn
                            objectName: "exercisesDetailModeDemoButton"
                            implicitHeight: 24
                            implicitWidth: modeDemoInner.implicitWidth + (unifiedStageRect.compactStageBar ? 10 : 14)
                            buttonRadius: 12
                            toggled: exerciseDetailPanel.stageMode === "demo"
                            colBackground: "transparent"
                            colBackgroundHover: root.colCardHover
                            colBackgroundToggled: root.colAccentFill
                            colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                            onClicked: exerciseDetailPanel.stageMode = "demo"
                            contentItem: Item {
                                implicitWidth: modeDemoInner.implicitWidth
                                implicitHeight: modeDemoInner.implicitHeight
                                Row {
                                    id: modeDemoInner
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "play_circle"
                                        iconSize: 14
                                        color: modeDemoBtn.toggled ? root.colOnAccent : root.colSubtext
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !unifiedStageRect.compactStageBar
                                        text: Translation.tr("Demo")
                                        font.pixelSize: 10
                                        font.weight: modeDemoBtn.toggled ? Font.Bold : Font.Medium
                                        color: modeDemoBtn.toggled ? root.colOnAccent : root.colText
                                    }
                                }
                            }
                            StyledToolTip { text: Translation.tr("Animated exercise demonstration") }
                        }

                        RippleButton {
                            id: modeOrbitBtn
                            objectName: "exercisesDetailModeOrbitButton"
                            implicitHeight: 24
                            implicitWidth: modeOrbitInner.implicitWidth + (unifiedStageRect.compactStageBar ? 10 : 14)
                            buttonRadius: 12
                            toggled: exerciseDetailPanel.stageMode === "orbit"
                            colBackground: "transparent"
                            colBackgroundHover: root.colCardHover
                            colBackgroundToggled: root.colAccentFill
                            colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                            onClicked: exerciseDetailPanel.stageMode = "orbit"
                            contentItem: Item {
                                implicitWidth: modeOrbitInner.implicitWidth
                                implicitHeight: modeOrbitInner.implicitHeight
                                Row {
                                    id: modeOrbitInner
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "accessibility_new"
                                        iconSize: 14
                                        color: modeOrbitBtn.toggled ? root.colOnAccent : root.colSubtext
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !unifiedStageRect.compactStageBar
                                        text: Translation.tr("Target Muscle")
                                        font.pixelSize: 10
                                        font.weight: modeOrbitBtn.toggled ? Font.Bold : Font.Medium
                                        color: modeOrbitBtn.toggled ? root.colOnAccent : root.colText
                                    }
                                }
                            }
                            StyledToolTip {
                                text: exerciseDetailPanel.use2DTargetMuscle
                                    ? Translation.tr("Inspect interactive 2D target muscle anatomy")
                                    : Translation.tr("Inspect 3D target muscle anatomy")
                            }
                        }
                    }
                }

                // Top-right floating Demo Controls (Play/Pause, Cues, Expand)
                Rectangle {
                    id: demoControlsPill
                    objectName: "exercisesDetailDemoControls"
                    z: 12
                    visible: exerciseDetailPanel.stageMode === "demo"
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 8
                    anchors.rightMargin: 8
                    implicitHeight: 30
                    implicitWidth: demoControlsRow.implicitWidth + 6
                    radius: 15
                    color: ColorUtils.transparentize(root.colCardElevated, 0.10)
                    border.width: 1
                    border.color: ColorUtils.transparentize(root.colText, 0.88)

                    Row {
                        id: demoControlsRow
                        anchors.centerIn: parent
                        spacing: 2

                        RippleButton {
                            id: stagePlayBtn
                            objectName: "exercisesDetailPlayPauseButton"
                            implicitHeight: 24
                            implicitWidth: 26
                            buttonRadius: 12
                            toggled: detailDemoStage.effectivePlaying
                            colBackground: "transparent"
                            colBackgroundHover: root.colCardHover
                            colBackgroundToggled: root.colToggledBg
                            colBackgroundToggledHover: ColorUtils.mix(root.colAccentFill, root.colToggledBg, 0.16)
                            onClicked: {
                                if (detailDemoStage.showCues) {
                                    detailDemoStage.showCues = false
                                    root.detailDemoPlaying = true
                                } else {
                                    root.detailDemoPlaying = !root.detailDemoPlaying
                                }
                            }
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: detailDemoStage.effectivePlaying ? "pause" : "play_arrow"
                                    iconSize: 14
                                    color: stagePlayBtn.toggled ? root.colOnToggled : root.colText
                                }
                            }
                            StyledToolTip { text: detailDemoStage.effectivePlaying ? Translation.tr("Pause demo") : Translation.tr("Play demo") }
                        }

                        RippleButton {
                            id: stageCuesBtn
                            objectName: "exerciseDemoCuesToggleButton"
                            implicitHeight: 24
                            implicitWidth: stageCuesInner.implicitWidth + (unifiedStageRect.compactStageBar ? 10 : 12)
                            buttonRadius: 12
                            toggled: detailDemoStage.showCues
                            colBackground: "transparent"
                            colBackgroundHover: root.colCardHover
                            colBackgroundToggled: root.colToggledBg
                            colBackgroundToggledHover: ColorUtils.mix(root.colAccentFill, root.colToggledBg, 0.16)
                            onClicked: detailDemoStage.showCues = !detailDemoStage.showCues
                            contentItem: Item {
                                implicitWidth: stageCuesInner.implicitWidth
                                implicitHeight: stageCuesInner.implicitHeight
                                Row {
                                    id: stageCuesInner
                                    anchors.centerIn: parent
                                    spacing: 3
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: detailDemoStage.showCues ? "pin_drop" : "visibility_off"
                                        iconSize: 13
                                        color: stageCuesBtn.toggled ? root.colOnToggled : root.colSubtext
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !unifiedStageRect.compactStageBar
                                        text: Translation.tr("Cues")
                                        font.pixelSize: 10
                                        font.weight: stageCuesBtn.toggled ? Font.DemiBold : Font.Medium
                                        color: stageCuesBtn.toggled ? root.colOnToggled : root.colSubtext
                                    }
                                }
                            }
                            StyledToolTip { text: detailDemoStage.showCues ? Translation.tr("Hide form anchor pins & cues") : Translation.tr("Show form anchor pins & cues") }
                        }

                        RippleButton {
                            objectName: "exercisesDetailExpandDemoButton"
                            implicitHeight: 24
                            implicitWidth: 26
                            buttonRadius: 12
                            colBackground: "transparent"
                            colBackgroundHover: root.colCardHover
                            onClicked: detailDemoStage.expandRequested()
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "open_in_full"
                                    iconSize: 13
                                    color: root.colText
                                }
                            }
                            StyledToolTip { text: Translation.tr("Open large demo stage") }
                        }
                    }
                }

                // Top-right floating 360° Orbit Controls (visible in 3D Target Muscle mode only)
                LocalComp.BodyOrbitControls {
                    id: detailOrbitControls
                    objectName: "exercisesDetailOrbitControls"
                    target: detailBodyMapCanvas
                    visible: exerciseDetailPanel.stageMode === "orbit" && !exerciseDetailPanel.use2DTargetMuscle
                    z: 12
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 8
                    anchors.rightMargin: 8
                    surfaceColor: root.colCardElevated
                    iconColor: root.colText
                    hoverColor: root.colCardHover
                    accentColor: root.colAccent
                }
            }

            // Single-row horizontally scrollable target muscle chips (never wraps vertically)
            Flickable {
                id: muscleChipsFlick
                objectName: "exercisesDetailMuscleChipsFlickable"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: false
                implicitHeight: 24
                Layout.preferredHeight: 24
                visible: (exerciseDetailPanel.detail?.primaryMuscles?.length ?? 0) > 0
                    || (exerciseDetailPanel.detail?.secondaryMuscles?.length ?? 0) > 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick
                interactive: contentWidth > width
                contentWidth: muscleChipsRow.implicitWidth
                contentHeight: height

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        if (muscleChipsFlick.contentWidth <= muscleChipsFlick.width)
                            return
                        const delta = Math.abs(event.angleDelta.x) >= Math.abs(event.angleDelta.y)
                            ? event.angleDelta.x
                            : event.angleDelta.y
                        if (delta !== 0) {
                            const maxX = Math.max(0, muscleChipsFlick.contentWidth - muscleChipsFlick.width)
                            muscleChipsFlick.contentX = Math.max(0, Math.min(maxX, muscleChipsFlick.contentX - delta * 0.5))
                            event.accepted = true
                        }
                    }
                }

                Row {
                    id: muscleChipsRow
                    objectName: "exercisesDetailMuscleChipsRow"
                    height: muscleChipsFlick.height
                    spacing: 5

                    Repeater {
                        model: exerciseDetailPanel.detail?.primaryMuscles ?? []
                        delegate: Rectangle {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 10
                            height: 22
                            width: primChipTxt.implicitWidth + 14
                            color: root.colBannerBg
                            StyledText {
                                id: primChipTxt
                                anchors.centerIn: parent
                                text: Translation.tr("Primary") + ": " + modelData
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.colOnBanner
                            }
                        }
                    }

                    Repeater {
                        model: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                        delegate: Rectangle {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 10
                            height: 22
                            width: secChipTxt.implicitWidth + 14
                            color: root.colSecondaryBannerBg
                            StyledText {
                                id: secChipTxt
                                anchors.centerIn: parent
                                text: Translation.tr("Secondary") + ": " + modelData
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Medium
                                color: root.colOnSecondaryBanner
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Movement Profile & Equipment (compact single-row card)
    Rectangle {
        objectName: "exercisesDetailProfileCard"
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.minimumWidth: 0
        implicitHeight: profileGrid.implicitHeight + (exerciseDetailPanel.height < 260 ? 8 : 16)
        radius: Appearance.rounding.small
        color: root.colCardElevated
        border.width: 0

        RowLayout {
            id: profileGrid
            anchors.fill: parent
            anchors.margins: exerciseDetailPanel.height < 260 ? 4 : 8
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 8
                color: root.colCard

                Canvas {
                    anchors.fill: parent
                    anchors.margins: 5
                    readonly property string eqName: String(exerciseDetailPanel.detail?.equipment || "body only")
                    readonly property color eqCol: root.colAccent
                    onEqNameChanged: if (visible) requestPaint()
                    onEqColChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        ExerciseAnatomyData.paintEquipmentIcon(ctx, width, height, eqName, String(eqCol))
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: Translation.tr("Equipment")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: exerciseDetailPanel.detail?.equipment || Translation.tr("Body only")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }
            }

            ColumnLayout {
                visible: String(exerciseDetailPanel.detail?.force || "").length > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: Translation.tr("Force")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: exerciseDetailPanel.detail?.force || ""
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }
            }

            ColumnLayout {
                visible: String(exerciseDetailPanel.detail?.mechanic || "").length > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: Translation.tr("Mechanic")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: exerciseDetailPanel.detail?.mechanic || ""
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }
            }

            ColumnLayout {
                visible: String(exerciseDetailPanel.detail?.level || "").length > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: Translation.tr("Level")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: exerciseDetailPanel.detail?.level || ""
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }
            }
        }
    }
}
