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
    spacing: 10

    readonly property var detail: root.inspectedDetail
    readonly property string previewUrl: String(detail?.previewUrl || "")
    readonly property string animUrl: String(detail?.animationUrl || "")
    readonly property bool hasMedia: previewUrl.length > 0 || animUrl.length > 0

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
                text: exerciseDetailPanel.detail?.name || root.inspectedExercise?.name || ""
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
                    parts.push(dt?.isLinkedToNexus ? Translation.tr("Nexus Exercise") : Translation.tr("Custom Exercise"))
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
            label: root.inspectedExercise ? (root.inspectedExercise.restSec + "s") : ""
            onClicked: {
                if (root.inspectedExercise)
                    root.backend?.startRestTimer(root.inspectedExercise.restSec, root.inspectedExercise.name)
            }
            StyledToolTip { text: Translation.tr("Start rest countdown on Timer Edgebar") }
        }
    }

    Flickable {
        id: detailFlickable
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: detailContentCol.implicitHeight

        ColumnLayout {
            id: detailContentCol
            width: detailFlickable.width
            spacing: 10

            // 1. Interactive Demo Stage with Step Anchor Pins & Directional Arrows
            Rectangle {
                objectName: "exercisesDetailMediaCard"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: mediaCol.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0

                ColumnLayout {
                    id: mediaCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        MaterialSymbol {
                            text: "play_circle"
                            iconSize: 16
                            color: root.colAccent
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Translation.tr("Form Demo & Interactive Cues")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                            elide: Text.ElideRight
                        }
                    }

                    LocalComp.ExerciseDemoStage {
                        id: detailDemoStage
                        objectName: "exercisesDetailDemoStage"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.round(Math.max(210, Math.min(290, width * 0.68)))
                        exerciseMeta: exerciseDetailPanel.detail || root.inspectedExercise
                        steps: exerciseDetailPanel.detail?.steps ?? []
                        previewUrl: exerciseDetailPanel.previewUrl
                        animationUrl: exerciseDetailPanel.animUrl
                        demoMode: String(root.backend?.preferences?.demoMode ?? "clean")
                        playing: root.detailDemoPlaying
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
                        toggledTextColor: root.colOnToggled
                        activePinColor: root.colErrorText
                        borderColor: root.colBorder
                        onPlayingChanged: root.detailDemoPlaying = playing
                        onSourceModeSelected: mode => root.backend?.updatePreferences({ demoMode: mode })
                        onExpandRequested: {
                            root.expandedDemoMeta = ({
                                name: exerciseDetailPanel.detail?.name || root.inspectedExercise?.name || "",
                                exerciseMeta: exerciseDetailPanel.detail || root.inspectedExercise,
                                steps: exerciseDetailPanel.detail?.steps ?? [],
                                previewUrl: exerciseDetailPanel.previewUrl,
                                animationUrl: exerciseDetailPanel.animUrl
                            })
                        }
                    }
                }
            }

            // 2. Interactive 3D Target Muscle Map
            Rectangle {
                objectName: "exercisesDetailAnatomyCard"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: anatomyCol.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0

                ColumnLayout {
                    id: anatomyCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Translation.tr("3D Target Muscles") + " · " + detailBodyMapCanvas.activeViewLabel
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                            elide: Text.ElideRight
                        }

                        PillButton {
                            implicitHeight: 24
                            toggled: Math.abs(detailBodyMapCanvas.yawDeg - 0) < 12 || detailBodyMapCanvas.yawDeg > 348
                            label: Translation.tr("Front")
                            onClicked: detailBodyMapCanvas.setViewPreset("front")
                        }
                        PillButton {
                            implicitHeight: 24
                            toggled: Math.abs(detailBodyMapCanvas.yawDeg - 180) < 12
                            label: Translation.tr("Back")
                            onClicked: detailBodyMapCanvas.setViewPreset("back")
                        }
                        PillButton {
                            implicitHeight: 24
                            iconName: "3d_rotation"
                            onClicked: detailBodyMapCanvas.setViewPreset("reset")
                            StyledToolTip { text: Translation.tr("Reset 3D angle (drag to rotate)") }
                        }
                    }

                    Row {
                        spacing: 6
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
                        Item { width: 4; height: 1 }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Drag 360° · Tap muscle to filter")
                            font.pixelSize: 10
                            color: root.colSubtext
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.max(230, Math.min(310, Math.round(width * 0.78)))
                        radius: Appearance.rounding.small
                        color: root.colCard

                        LocalComp.BodyMannequin3DCanvas {
                            id: detailBodyMapCanvas
                            objectName: "exercisesDetailBodyMapCanvas"
                            anchors.fill: parent
                            mode: "muscle"
                            gender: String(root.backend?.bodyProfile?.gender ?? "male")
                            primaryMuscles: exerciseDetailPanel.detail?.primaryMuscles ?? []
                            secondaryMuscles: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                            baseColor: root.colCardHover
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
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 5

                        Repeater {
                            model: exerciseDetailPanel.detail?.primaryMuscles ?? []
                            delegate: Rectangle {
                                required property string modelData
                                radius: 10
                                implicitHeight: 22
                                implicitWidth: primChipTxt.implicitWidth + 14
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
                                radius: 10
                                implicitHeight: 22
                                implicitWidth: secChipTxt.implicitWidth + 14
                                color: root.colInputBg
                                StyledText {
                                    id: secChipTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("Secondary") + ": " + modelData
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colText
                                }
                            }
                        }
                    }
                }
            }

            // 3. Movement Profile & Equipment
            Rectangle {
                objectName: "exercisesDetailProfileCard"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: profileGrid.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0

                RowLayout {
                    id: profileGrid
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 8
                        color: root.colCard

                        Canvas {
                            anchors.fill: parent
                            anchors.margins: 6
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

                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 12

                        Column {
                            spacing: 1
                            StyledText {
                                text: Translation.tr("Equipment")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: exerciseDetailPanel.detail?.equipment || Translation.tr("Body only")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                            }
                        }

                        Column {
                            visible: String(exerciseDetailPanel.detail?.force || "").length > 0
                            spacing: 1
                            StyledText {
                                text: Translation.tr("Force")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: exerciseDetailPanel.detail?.force || ""
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                            }
                        }

                        Column {
                            visible: String(exerciseDetailPanel.detail?.mechanic || "").length > 0
                            spacing: 1
                            StyledText {
                                text: Translation.tr("Mechanic")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: exerciseDetailPanel.detail?.mechanic || ""
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                            }
                        }

                        Column {
                            visible: String(exerciseDetailPanel.detail?.level || "").length > 0
                            spacing: 1
                            StyledText {
                                text: Translation.tr("Level")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: exerciseDetailPanel.detail?.level || ""
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                            }
                        }
                    }
                }
            }

            // 4. Personal Tips & Notes from Nexus (Step instructions are integrated inside the Demo Stage above)
            Rectangle {
                objectName: "exercisesDetailTipsCard"
                visible: (exerciseDetailPanel.detail?.tips?.length ?? 0) > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: tipsCol.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0

                ColumnLayout {
                    id: tipsCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Tips & Cues")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }

                    Repeater {
                        model: exerciseDetailPanel.detail?.tips ?? []
                        delegate: StyledText {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            wrapMode: Text.WordWrap
                            text: "• " + modelData
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colSubtext
                        }
                    }
                }
            }
        }
    }
}
