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

            // 1. Demo Media Frame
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
                    spacing: 8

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
                            text: Translation.tr("Form & Technique Demo")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                            elide: Text.ElideRight
                        }

                        PillButton {
                            objectName: "exercisesDetailPlayDemoButton"
                            visible: exerciseDetailPanel.animUrl.length > 0
                            implicitHeight: 26
                            toggled: root.inspectedExercise !== null && exerciseDetailPanel.animUrl.length > 0 && root.detailDemoPlaying
                            iconName: root.detailDemoPlaying ? "pause" : "play_arrow"
                            label: root.detailDemoPlaying ? Translation.tr("Pause Demo") : Translation.tr("Play Demo")
                            onClicked: root.detailDemoPlaying = !root.detailDemoPlaying
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.round(Math.max(150, Math.min(220, width * 0.56)))
                        radius: Appearance.rounding.small
                        color: root.colCard
                        clip: true

                        Image {
                            id: exDetailPreviewImg
                            objectName: "exercisesDetailPreviewImage"
                            anchors.fill: parent
                            visible: exerciseDetailPanel.hasMedia
                                && !(root.detailDemoPlaying && exDetailAnimImg.visible && exDetailAnimImg.status === AnimatedImage.Ready)
                            source: exerciseDetailPanel.previewUrl.length > 0
                                ? exerciseDetailPanel.previewUrl
                                : exerciseDetailPanel.animUrl
                            sourceSize: Qt.size(480, 360)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                        }

                        AnimatedImage {
                            id: exDetailAnimImg
                            objectName: "exercisesDetailAnimatedImage"
                            anchors.fill: parent
                            visible: root.inspectedExercise !== null
                                && root.detailDemoPlaying
                                && exerciseDetailPanel.animUrl.length > 0
                            source: visible ? exerciseDetailPanel.animUrl : ""
                            fillMode: Image.PreserveAspectFit
                            playing: visible && status === AnimatedImage.Ready && root.presentationActive && root.visible
                            asynchronous: true
                            cache: false
                        }

                        ColumnLayout {
                            visible: !exerciseDetailPanel.hasMedia
                            anchors.centerIn: parent
                            spacing: 6

                            Canvas {
                                id: fallbackEqCanvas
                                Layout.alignment: Qt.AlignHCenter
                                width: 40
                                height: 40
                                readonly property string eqStr: String(exerciseDetailPanel.detail?.equipment || "body only")
                                readonly property color strokeCol: root.colAccent
                                onEqStrChanged: if (visible) requestPaint()
                                onStrokeColChanged: if (visible) requestPaint()
                                onVisibleChanged: if (visible) requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ExerciseAnatomyData.paintEquipmentIcon(ctx, width, height, eqStr, String(strokeCol))
                                }
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Translation.tr("No demo animation linked in Nexus note")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                        }
                    }
                }
            }

            // 2. Front / Back Body Muscle Focus Map (from Nexus Anatomy)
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
                        spacing: 8

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Translation.tr("Target Muscle Focus (Front / Back)")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                            elide: Text.ElideRight
                        }

                        Row {
                            spacing: 5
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
                    }

                    Canvas {
                        id: detailBodyMapCanvas
                        objectName: "exercisesDetailBodyMapCanvas"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.max(250, Math.min(340, Math.round(width * 0.86)))
                        readonly property var pList: exerciseDetailPanel.detail?.primaryMuscles ?? []
                        readonly property var sList: exerciseDetailPanel.detail?.secondaryMuscles ?? []
                        readonly property color pCol: root.colAccent
                        readonly property color sCol: root.colSecondaryMuscle
                        readonly property color bgCol: root.colCardElevated

                        onPListChanged: if (visible) requestPaint()
                        onSListChanged: if (visible) requestPaint()
                        onPColChanged: if (visible) requestPaint()
                        onSColChanged: if (visible) requestPaint()
                        onBgColChanged: if (visible) requestPaint()
                        onWidthChanged: if (visible) requestPaint()
                        onHeightChanged: if (visible) requestPaint()
                        onVisibleChanged: if (visible) requestPaint()

                        onPaint: {
                            const ctx = getContext("2d")
                            const bodyFill = String(Qt.tint(root.colCard, Qt.rgba(root.colSubtext.r, root.colSubtext.g, root.colSubtext.b, 0.14)))
                            const bodyStroke = String(Qt.rgba(root.colSubtext.r, root.colSubtext.g, root.colSubtext.b, 0.52))
                            const muscleFill = String(Qt.tint(root.colCard, Qt.rgba(root.colSubtext.r, root.colSubtext.g, root.colSubtext.b, 0.22)))
                            const muscleStroke = String(root.colCardElevated)
                            ExerciseAnatomyData.paintAnatomyMap(ctx, width, height, pList, sList, {
                                bodyFill: bodyFill,
                                bodyStroke: bodyStroke,
                                muscleFill: muscleFill,
                                muscleStroke: muscleStroke,
                                secondaryFill: String(Qt.rgba(sCol.r, sCol.g, sCol.b, 0.52)),
                                secondaryStroke: String(sCol),
                                secondaryGlowOuter: String(Qt.rgba(sCol.r, sCol.g, sCol.b, 0.03)),
                                secondaryGlowInner: String(Qt.rgba(sCol.r, sCol.g, sCol.b, 0.12)),
                                secondaryRim: String(Qt.rgba(sCol.r, sCol.g, sCol.b, 0.22)),
                                primaryFill: String(Qt.rgba(pCol.r, pCol.g, pCol.b, 0.62)),
                                primaryStroke: String(pCol),
                                primaryGlowOuter: String(Qt.rgba(pCol.r, pCol.g, pCol.b, 0.04)),
                                primaryGlowInner: String(Qt.rgba(pCol.r, pCol.g, pCol.b, 0.14)),
                                primaryRim: String(Qt.rgba(pCol.r, pCol.g, pCol.b, 0.24)),
                                labelColor: String(root.colSubtext)
                            })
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

            // 4. How to Perform (Steps from Nexus note)
            Rectangle {
                objectName: "exercisesDetailStepsCard"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: stepsCol.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0

                ColumnLayout {
                    id: stepsCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("How to Perform")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }

                    StyledText {
                        visible: Boolean(exerciseDetailPanel.detail?.loading)
                        Layout.fillWidth: true
                        text: Translation.tr("Loading instructions from Nexus…")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }

                    StyledText {
                        visible: !Boolean(exerciseDetailPanel.detail?.loading)
                            && (exerciseDetailPanel.detail?.steps?.length ?? 0) === 0
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: String(root.inspectedExercise?.notes || "").length > 0
                            ? root.inspectedExercise.notes
                            : Translation.tr("No step-by-step instructions recorded for this exercise.")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }

                    Repeater {
                        model: exerciseDetailPanel.detail?.steps ?? []
                        delegate: RowLayout {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            StyledText {
                                Layout.alignment: Qt.AlignTop
                                text: String(index + 1) + "."
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: root.colAccent
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                wrapMode: Text.WordWrap
                                text: modelData
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colText
                            }
                        }
                    }
                }
            }

            // 5. Personal Tips & Notes from Nexus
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
