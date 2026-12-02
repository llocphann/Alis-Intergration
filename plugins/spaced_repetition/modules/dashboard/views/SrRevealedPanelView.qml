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

ColumnLayout {
    id: revealedPanelRoot
    property var hostRoot: null
    readonly property var root: hostRoot
    component MorphologyStrip: SrComp.SrMorphologyStripBase { srRoot: revealedPanelRoot.hostRoot }
    component DetailTag: SrComp.SrDetailTagBase { srRoot: revealedPanelRoot.hostRoot }
    spacing: 10

    Rectangle {
        Layout.fillWidth: true
        height: 1
        color: root.colBorder
    }

    ScrollView {
        id: answerScrollView
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true

        ColumnLayout {
            width: answerScrollView.width
            spacing: 8

            // 2-Column English Definition (EN) & Vietnamese Meaning (VI) Row with Center Separator (hidden in Multiple Choice modes where options already show definitions)
            RowLayout {
                id: enViRow
                objectName: "srEnViRow"
                visible: !root.isMultipleChoiceMode
                Layout.fillWidth: true
                spacing: 12
                readonly property bool hasVi: Boolean(root.backend.currentCard?.meaningVi)
                readonly property real halfColWidth: Math.max(120, Math.floor((answerScrollView.width - 25) / 2))

                // Left Column: English Definition
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: enViRow.hasVi ? enViRow.halfColWidth : answerScrollView.width
                    Layout.maximumWidth: enViRow.hasVi ? enViRow.halfColWidth : answerScrollView.width
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        label: "EN"
                    }
                    StyledText {
                        objectName: "srCardAnswerText"
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: (root.backend.studyMode === "flashcard" || root.backend.studyMode === "mc")
                            ? (root.backend.currentCard?.definitionEn || root.backend.currentCard?.back || "")
                            : ((root.backend.currentCard?.front ?? "")
                                + (root.backend.currentCard?.phonetics ? "  " + root.backend.currentCard.phonetics : "")
                                + " — " + (root.backend.currentCard?.definitionEn || root.backend.currentCard?.back || ""))
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Medium
                        color: root.colText
                    }
                }

                // Center Vertical Separator
                Rectangle {
                    objectName: "srEnViSeparator"
                    visible: enViRow.hasVi
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    Layout.minimumHeight: 20
                    Layout.topMargin: 2
                    Layout.bottomMargin: 2
                    color: Qt.alpha(root.colText, 0.14)
                }

                // Right Column: Vietnamese Meaning
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: enViRow.halfColWidth
                    Layout.maximumWidth: enViRow.halfColWidth
                    Layout.alignment: Qt.AlignTop
                    visible: enViRow.hasVi
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        label: "VI"
                    }
                    StyledText {
                        objectName: "srStudyCardMeaningVi"
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Normal
                        color: Qt.alpha(root.colText, 0.88)
                        text: root.backend.currentCard?.meaningVi ?? ""
                    }
                }
            }

            // Morphology Strip in Cloze mode when revealed
            MorphologyStrip {
                visible: root.backend.studyMode === "cloze"
                    && morphText.length > 0
                morphText: root.formatCardMorphology(root.backend.currentCard)
            }

            // Collocations Row (when present on card)
            RowLayout {
                id: collocationsRow
                objectName: "srCollocationsRow"
                Layout.fillWidth: true
                visible: (root.backend.currentCard?.collocations?.length ?? 0) > 0
                spacing: 10
                DetailTag {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 3
                    label: "USE"
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: root.backend.currentCard?.collocations ?? []
                        delegate: Rectangle {
                            id: collocationChip
                            required property var modelData
                            required property int index
                            objectName: "srCollocationChip-" + index
                            readonly property var parsed: root.parseCollocation(modelData)
                            implicitWidth: Math.min(answerScrollView.width - 52, collocationChipRow.implicitWidth + 20)
                            implicitHeight: collocationChipRow.implicitHeight + 8
                            radius: 6
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.08)
                            border.width: 1
                            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.22)

                            RowLayout {
                                id: collocationChipRow
                                anchors.centerIn: parent
                                spacing: 6

                                StyledText {
                                    objectName: "srCollocationPhrase-" + collocationChip.index
                                    text: collocationChip.parsed.phrase
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: root.colText
                                }

                                StyledText {
                                    visible: collocationChip.parsed.gloss.length > 0
                                    text: "·"
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }

                                StyledText {
                                    objectName: "srCollocationGloss-" + collocationChip.index
                                    visible: collocationChip.parsed.gloss.length > 0
                                    text: collocationChip.parsed.gloss
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Normal
                                    color: root.colSubtext
                                }
                            }
                        }
                    }
                }
            }

            // 2-Column Synonyms (SYN) & Antonyms (ANT) Row with Center Separator
            RowLayout {
                id: synAntRow
                Layout.fillWidth: true
                visible: (root.backend.currentCard?.synonyms?.length ?? 0) > 0
                    || (root.backend.currentCard?.antonyms?.length ?? 0) > 0
                spacing: 12
                readonly property real halfColWidth: Math.max(120, Math.floor((answerScrollView.width - 25) / 2))

                // Left Column: Synonyms (SYN)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: synAntRow.halfColWidth
                    Layout.maximumWidth: synAntRow.halfColWidth
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 3
                        label: "SYN"
                    }
                    Flow {
                        objectName: "srStudyCardSynonyms"
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.backend.currentCard?.synonyms ?? []
                            delegate: Rectangle {
                                id: synChip
                                required property var modelData
                                required property int index
                                objectName: "srSynChip-" + index
                                implicitWidth: synChipText.implicitWidth + 20
                                implicitHeight: synChipText.implicitHeight + 8
                                radius: 6
                                color: Qt.alpha(Appearance.colors.colPrimary, 0.08)
                                border.width: 1
                                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.22)

                                StyledText {
                                    id: synChipText
                                    anchors.centerIn: parent
                                    text: String(synChip.modelData ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: root.colText
                                }
                            }
                        }

                        StyledText {
                            visible: (root.backend.currentCard?.synonyms?.length ?? 0) === 0
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: root.colSubtext
                            text: "—"
                        }
                    }
                }

                // Center Vertical Separator
                Rectangle {
                    objectName: "srSynAntSeparator"
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    Layout.minimumHeight: 22
                    Layout.topMargin: 2
                    Layout.bottomMargin: 2
                    color: Qt.alpha(root.colText, 0.14)
                }

                // Right Column: Antonyms (ANT)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: synAntRow.halfColWidth
                    Layout.maximumWidth: synAntRow.halfColWidth
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 3
                        label: "ANT"
                    }
                    Flow {
                        objectName: "srStudyCardAntonyms"
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.backend.currentCard?.antonyms ?? []
                            delegate: Rectangle {
                                id: antChip
                                required property var modelData
                                required property int index
                                objectName: "srAntChip-" + index
                                implicitWidth: antChipText.implicitWidth + 20
                                implicitHeight: antChipText.implicitHeight + 8
                                radius: 6
                                color: Qt.alpha(Appearance.colors.colPrimary, 0.08)
                                border.width: 1
                                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.22)

                                StyledText {
                                    id: antChipText
                                    anchors.centerIn: parent
                                    text: String(antChip.modelData ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: root.colText
                                }
                            }
                        }

                        StyledText {
                            visible: (root.backend.currentCard?.antonyms?.length ?? 0) === 0
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: root.colSubtext
                            text: "—"
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: Boolean(root.backend.currentCard?.notes)
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.colSubtext
                text: root.backend.currentCard?.notes ?? ""
            }
        }
    }

    // 4 Rating Buttons (0 · Again / 1 · Hard / 2 · Good / 3 · Easy)
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Repeater {
            model: [
                { id: "again", key: "0", label: Translation.tr("Again"), interval: root.backend.currentIntervals?.again ?? "<10m", color: "#ef4444", obj: "srRateAgain" },
                { id: "hard", key: "1", label: Translation.tr("Hard"), interval: root.backend.currentIntervals?.hard ?? "1d", color: "#f59e0b", obj: "srRateHard" },
                { id: "good", key: "2", label: Translation.tr("Good"), interval: root.backend.currentIntervals?.good ?? "2d", color: Appearance.colors.colPrimary, obj: "srRateGood" },
                { id: "easy", key: "3", label: Translation.tr("Easy"), interval: root.backend.currentIntervals?.easy ?? "3d", color: "#10b981", obj: "srRateEasy" }
            ]
            delegate: RippleButton {
                required property var modelData
                objectName: modelData.obj
                focusPolicy: Qt.NoFocus
                Layout.fillWidth: true
                implicitHeight: 44
                buttonRadius: Appearance.rounding.small
                colBackground: Qt.alpha(modelData.color, 0.14)
                colBackgroundHover: Qt.alpha(modelData.color, 0.24)
                onClicked: root.submitReviewRating(modelData.id)

                contentItem: Item {
                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.key + " · " + modelData.label
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                            color: root.colText
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.interval
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: modelData.color
                        }
                    }
                }
            }
        }
    }
}
