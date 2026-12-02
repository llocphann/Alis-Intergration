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
import "../components" as SrComp

GridLayout {
    id: mcOptionsGrid
    property var hostRoot: null
    readonly property var root: hostRoot
            objectName: "srMultipleChoiceGrid"
            columns: root.width >= 680 ? 2 : 1
    uniformCellWidths: true
    columnSpacing: 12
    rowSpacing: 8

    Repeater {
        model: root.multipleChoiceOptions
        delegate: RippleButton {
            id: mcOptionBtn
            focusPolicy: Qt.NoFocus
            required property var modelData
            required property int index
            objectName: "srMcOption-" + index
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignTop
            property bool forceHoverDetail: false
            readonly property bool isChosen: root.selectedChoiceIndex === index
            readonly property bool isPending: !root.answerRevealed && root.pendingChoiceIndex === index
            readonly property bool isRight: Boolean(modelData.isCorrect)
            readonly property bool detailsExpanded: root.answerRevealed
                && (mcOptionBtn.isRight || mcOptionBtn.isChosen || mcOptionBtn.hovered || mcOptionBtn.forceHoverDetail)
            implicitHeight: Math.max(44, mcOptionHeaderRow.implicitHeight
                + (mcOptionDefDrawer.implicitHeight > 0.5 ? mcOptionDefDrawer.implicitHeight + 5 : 0) + 18)
            buttonRadius: Appearance.rounding.small
            readonly property color stateAccent: !root.answerRevealed
                ? Appearance.colors.colPrimary
                : isRight
                ? "#10b981"
                : isChosen
                ? "#ef4444"
                : root.colSubtext

            colBackground: !root.answerRevealed
                ? (isPending ? Qt.alpha(Appearance.colors.colPrimary, 0.14) : root.colSurfaceElevated)
                : isRight
                ? Qt.alpha("#10b981", 0.16)
                : isChosen
                ? Qt.alpha("#ef4444", 0.16)
                : root.colSurfaceElevated
            colBackgroundHover: !root.answerRevealed
                ? Qt.alpha(Appearance.colors.colPrimary, isPending ? 0.20 : 0.14)
                : isRight || isChosen
                ? colBackground
                : root.colBoxHover

            onClicked: root.selectMultipleChoiceOption(index)

            Rectangle {
                anchors.fill: parent
                radius: mcOptionBtn.buttonRadius
                color: "transparent"
                border.width: (root.answerRevealed && (mcOptionBtn.isRight || mcOptionBtn.isChosen)) || mcOptionBtn.isPending ? 1.5 : 1
                border.color: (root.answerRevealed && (mcOptionBtn.isRight || mcOptionBtn.isChosen)) || mcOptionBtn.isPending
                    ? mcOptionBtn.stateAccent
                    : root.colBorder
            }

            contentItem: Item {
                ColumnLayout {
                    id: mcOptionCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 4

                    RowLayout {
                        id: mcOptionHeaderRow
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 22
                            implicitHeight: 22
                            radius: 6
                            color: (root.answerRevealed && (mcOptionBtn.isRight || mcOptionBtn.isChosen)) || mcOptionBtn.isPending
                                ? Qt.alpha(mcOptionBtn.stateAccent, 0.24)
                                : root.colBoxHover
                            StyledText {
                                anchors.centerIn: parent
                                text: ["A", "B", "C", "D"][mcOptionBtn.index] ?? String(mcOptionBtn.index + 1)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: (root.answerRevealed && (mcOptionBtn.isRight || mcOptionBtn.isChosen)) || mcOptionBtn.isPending
                                    ? mcOptionBtn.stateAccent
                                    : root.colSubtext
                            }
                        }

                        // Term row: shown on all 4 options after reveal
                        StyledText {
                            objectName: "srMcOptionTerm-" + mcOptionBtn.index
                            visible: root.answerRevealed
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            wrapMode: Text.WordWrap
                            text: (mcOptionBtn.modelData.front ?? "")
                                + (mcOptionBtn.modelData.phonetics ? "  " + mcOptionBtn.modelData.phonetics : "")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                            color: root.colText
                        }

                        // Definition row (in MC mode before reveal, sits inline with letter badge)
                        StyledText {
                            objectName: "srMcOptionDefinition-" + mcOptionBtn.index
                            visible: root.backend.studyMode === "mc" && !root.answerRevealed
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            wrapMode: Text.WordWrap
                            text: root.maskedStudyText(mcOptionBtn.modelData.definitionEn, mcOptionBtn.modelData, root.answerRevealed)
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: root.colText
                        }

                        Rectangle {
                            objectName: "srMcOptionPendingBadge-" + mcOptionBtn.index
                            visible: mcOptionBtn.isPending
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: pendingHintRow.implicitWidth + 14
                            implicitHeight: 22
                            radius: 6
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                            border.width: 1
                            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                            Row {
                                id: pendingHintRow
                                anchors.centerIn: parent
                                spacing: 4

                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "space_bar"
                                    iconSize: 14
                                    color: Appearance.colors.colPrimary
                                }

                                StyledText {
                                    id: pendingHintText
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Space"
                                    font.pixelSize: Appearance.font.pixelSize.smallest - 1
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        MaterialSymbol {
                            visible: root.answerRevealed && (mcOptionBtn.isRight || mcOptionBtn.isChosen)
                            Layout.alignment: Qt.AlignVCenter
                            text: mcOptionBtn.isRight ? "check_circle" : "cancel"
                            iconSize: 18
                            color: mcOptionBtn.stateAccent
                        }
                    }

                    // Expandable 2-line Definition (EN + VI): shown for right & chosen options, or on hover with slide animation for other options
                    Item {
                        id: mcOptionDefDrawer
                        objectName: "srMcOptionDefDrawer-" + mcOptionBtn.index
                        Layout.fillWidth: true
                        Layout.leftMargin: 30
                        clip: true
                        readonly property real targetHeight: mcOptionBtn.detailsExpanded ? mcOptionDefCol.implicitHeight : 0
                        implicitHeight: targetHeight
                        Layout.preferredHeight: implicitHeight
                        opacity: mcOptionBtn.detailsExpanded ? 1 : 0
                        visible: implicitHeight > 0.5 || mcOptionBtn.detailsExpanded

                        Behavior on implicitHeight {
                            NumberAnimation {
                                duration: 180
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation {
                                duration: 150
                                easing.type: Easing.OutCubic
                            }
                        }

                        ColumnLayout {
                            id: mcOptionDefCol
                            width: parent.width
                            spacing: 2

                            // Line 1: English Definition
                            StyledText {
                                objectName: "srMcOptionDef-" + mcOptionBtn.index
                                visible: mcOptionBtn.detailsExpanded
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: root.maskedStudyText(mcOptionBtn.modelData.definitionEn, mcOptionBtn.modelData, root.answerRevealed)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Qt.alpha(root.colText, 0.90)
                            }

                            // Line 2: Vietnamese Meaning
                            StyledText {
                                objectName: "srMcOptionMeaningVi-" + mcOptionBtn.index
                                visible: mcOptionBtn.detailsExpanded && Boolean(mcOptionBtn.modelData.meaningVi)
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: mcOptionBtn.modelData.meaningVi ?? ""
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: root.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }
}
