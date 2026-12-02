pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../components" as SrComp

Rectangle {
    property var hostRoot: null
    readonly property var root: hostRoot
    component FilterChip: SrComp.SrFilterChipBase { srRoot: hostRoot }
    component StyledTextField: SrComp.SrStyledTextFieldBase { srRoot: hostRoot }
    component MorphologyStrip: SrComp.SrMorphologyStripBase { srRoot: hostRoot }
    component DetailTag: SrComp.SrDetailTagBase { srRoot: hostRoot }
    radius: Appearance.rounding.small
    color: root.colSurface
    border.width: 0

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledTextField {
                id: librarySearchField
                objectName: "srLibrarySearch"
                Layout.fillWidth: true
                Component.onCompleted: root.librarySearchField = librarySearchField
        placeholderText: Translation.tr("Search vocabulary, meanings, examples, roots, or CEFR level...")
        text: root.librarySearch
        onTextEdited: root.librarySearch = text
        onTextChanged: if (root.librarySearch !== text) root.librarySearch = text
    }

    FilterChip {
        iconName: "warning"
        label: String(root.backend.analytics?.leechCount ?? 0)
        tooltipText: Translation.tr("Filter leeches only (%1)").arg(root.backend.analytics?.leechCount ?? 0)
        activeChip: root.libraryLeechesOnly
        badgeColor: "#ef4444"
        onClicked: root.libraryLeechesOnly = !root.libraryLeechesOnly
    }

                FilterChip {
                    objectName: "srUnburyAllButton"
                    visible: (root.backend?.buriedCount ?? 0) > 0
                    iconName: "layers_clear"
                    label: Translation.tr("Unbury (%1)").arg(root.backend?.buriedCount ?? 0)
                    tooltipText: Translation.tr("Restore all cards buried today back to study queue")
                    onClicked: {
                        const restored = root.backend.unburyAll()
                        root.statusBannerText = Translation.tr("Restored %1 buried card(s)").arg(restored)
                    }
                }

                FilterChip {
                    objectName: "srExportCsvButton"
                    iconName: "download"
                    label: Translation.tr("CSV")
                    tooltipText: Translation.tr("Copy filtered cards as CSV to clipboard")
                    onClicked: {
                        const out = root.backend.exportFilteredCards("csv", root.filteredLibraryCards)
                        root.statusBannerText = out.length > 0
                            ? Translation.tr("Copied %1 cards (CSV) to clipboard").arg(root.filteredLibraryCards.length)
                            : Translation.tr("No cards to export")
                    }
                }

                FilterChip {
                    objectName: "srExportTsvButton"
                    iconName: "file_download"
                    label: Translation.tr("Anki TSV")
                    tooltipText: Translation.tr("Copy filtered cards as Anki-compatible TSV to clipboard")
                    onClicked: {
                        const out = root.backend.exportFilteredCards("tsv", root.filteredLibraryCards)
                        root.statusBannerText = out.length > 0
                            ? Translation.tr("Copied %1 cards (Anki TSV) to clipboard").arg(root.filteredLibraryCards.length)
                            : Translation.tr("No cards to export")
                    }
                }

    StyledText {
        text: Translation.tr("%1 cards").arg(root.filteredLibraryCards.length)
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: root.colSubtext
    }
}

// Inline Library Card Editor
Rectangle {
    objectName: "srLibraryEditPanel"
    visible: root.editingLibraryCard !== null
    Layout.fillWidth: true
    implicitHeight: libEditCol.implicitHeight + 20
    radius: Appearance.rounding.small
    color: root.colSurfaceElevated
    border.width: 0

    ColumnLayout {
        id: libEditCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Edit Card") + (root.editingLibraryCard?.term ? (" · " + root.editingLibraryCard.term) : "")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Bold
                color: root.colText
                elide: Text.ElideRight
            }
            FilterChip {
                objectName: "srLibraryEditCancelButton"
                iconName: "close"
                label: Translation.tr("Cancel")
                onClicked: root.editingLibraryCard = null
            }
            FilterChip {
                objectName: "srLibraryEditSaveButton"
                iconName: "save"
                label: Translation.tr("Save")
                activeChip: true
                onClicked: {
                    if (!root.editingLibraryCard || !root.editingLibraryCard.id)
                        return
                    const tagsList = libEditTags.text.split(",").map(s => s.trim()).filter(s => s.length > 0)
                    const patch = {
                        term: libEditTerm.text.trim(),
                        front: libEditTerm.text.trim(),
                        pos: libEditPos.text.trim(),
                        cefrLevel: libEditCefr.text.trim().toUpperCase(),
                        level: libEditCefr.text.trim().toUpperCase(),
                        deck: libEditDeck.text.trim(),
                        definitionEn: libEditDefEn.text.trim(),
                        meaning: libEditDefEn.text.trim(),
                        back: libEditDefEn.text.trim(),
                        meaningVi: libEditMeaningVi.text.trim(),
                        example: libEditExample.text.trim(),
                        clozeText: libEditCloze.text.trim(),
                        tags: tagsList
                    }
                    if (root.backend.updateCard(root.editingLibraryCard.id, patch)) {
                        root.statusBannerText = Translation.tr("Card updated")
                        root.editingLibraryCard = null
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: libEditCol.width >= 560 ? 4 : 2
            columnSpacing: 8
            rowSpacing: 6

            StyledTextField {
                id: libEditTerm
                objectName: "srLibraryEditTermField"
                Layout.fillWidth: true
                placeholderText: Translation.tr("Term / Front")
                text: root.editingLibraryCard?.term ?? ""
            }
            StyledTextField {
                id: libEditPos
                Layout.fillWidth: true
                placeholderText: Translation.tr("POS (noun, verb...)")
                text: root.editingLibraryCard?.pos ?? ""
            }
            StyledTextField {
                id: libEditCefr
                Layout.fillWidth: true
                placeholderText: Translation.tr("CEFR (A1–C2)")
                text: root.editingLibraryCard?.cefrLevel ?? ""
            }
            StyledTextField {
                id: libEditDeck
                Layout.fillWidth: true
                placeholderText: Translation.tr("Deck")
                text: root.editingLibraryCard?.deck ?? ""
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: libEditCol.width >= 560 ? 2 : 1
            columnSpacing: 8
            rowSpacing: 6

            StyledTextField {
                id: libEditDefEn
                objectName: "srLibraryEditDefEnField"
                Layout.fillWidth: true
                placeholderText: Translation.tr("English definition / Back")
                text: root.editingLibraryCard?.definitionEn ?? ""
            }
            StyledTextField {
                id: libEditMeaningVi
                Layout.fillWidth: true
                placeholderText: Translation.tr("Vietnamese meaning")
                text: root.editingLibraryCard?.meaningVi ?? ""
            }
            StyledTextField {
                id: libEditExample
                Layout.fillWidth: true
                placeholderText: Translation.tr("Example sentence")
                text: root.editingLibraryCard?.example ?? ""
            }
            StyledTextField {
                id: libEditCloze
                Layout.fillWidth: true
                placeholderText: Translation.tr("Cloze text ({{c1::...}})")
                text: root.editingLibraryCard?.clozeText ?? ""
            }
        }

        StyledTextField {
            id: libEditTags
            Layout.fillWidth: true
            placeholderText: Translation.tr("Tags (comma separated)")
            text: root.editingLibraryCard?.tagsText ?? ""
        }
    }
}

ListView {
    id: libraryListView
    objectName: "srLibraryListView"
    Layout.fillWidth: true
    Layout.fillHeight: true
    clip: true
    spacing: 6
    model: root.filteredLibraryCards
    delegate: Rectangle {
        id: libCardDelegate
        objectName: "srLibraryCardDelegate"
        required property var modelData
        property bool forceHoverDetail: false
        readonly property bool detailsVisible: libCardHover.hovered || libCardDelegate.forceHoverDetail
        width: ListView.view.width
        implicitHeight: libCardCol.implicitHeight + 16
        radius: Appearance.rounding.small
        color: libCardDelegate.detailsVisible
            ? Qt.alpha(Appearance.colors.colPrimary, 0.08)
            : root.colSurfaceElevated
        border.width: libCardDelegate.detailsVisible ? 1 : 0
        border.color: libCardDelegate.detailsVisible
            ? Qt.alpha(Appearance.colors.colPrimary, 0.30)
            : "transparent"

        HoverHandler {
            id: libCardHover
        }

        ColumnLayout {
            id: libCardCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 6

            // Default 1-Line Main Summary (always visible)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // CEFR Badge
                Rectangle {
                    implicitWidth: 34
                    implicitHeight: 24
                    radius: 6
                    color: Qt.alpha(root.cefrColor(modelData.cefrLevel), 0.18)
                    StyledText {
                        anchors.centerIn: parent
                        text: modelData.cefrLevel || "—"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Bold
                        color: root.cefrColor(modelData.cefrLevel)
                    }
                }

                StyledText {
                    text: modelData.front ?? ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: root.colText
                }

                StyledText {
                    visible: Boolean(modelData.phonetics)
                    text: modelData.phonetics ?? ""
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    visible: Boolean(modelData.pos)
                    text: "(" + root.formatPosLabel(modelData.pos) + ")"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }

                StyledText {
                    objectName: "srLibraryCardSummaryDefEn"
                    Layout.fillWidth: true
                    elide: libCardDelegate.detailsVisible ? Text.ElideNone : Text.ElideRight
                    wrapMode: libCardDelegate.detailsVisible ? Text.WordWrap : Text.NoWrap
                    text: "— " + (modelData.definitionEn || modelData.back || "")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.colText
                }

                Rectangle {
                    visible: modelData.suspended === true
                    implicitHeight: 20
                    implicitWidth: suspTagText.implicitWidth + 12
                    radius: Appearance.rounding.full
                    color: Qt.alpha("#f59e0b", 0.18)
                    StyledText {
                        id: suspTagText
                        anchors.centerIn: parent
                        text: Translation.tr("Suspended")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: "#f59e0b"
                    }
                }

                Rectangle {
                    visible: Boolean(modelData.deck)
                    implicitHeight: 20
                    implicitWidth: deckTagText.implicitWidth + 12
                    radius: Appearance.rounding.full
                    color: root.colAnalyticsSubBoxBg
                    StyledText {
                        id: deckTagText
                        anchors.centerIn: parent
                        text: modelData.deck ?? ""
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }
                }

                FilterChip {
                    visible: modelData.category === "vocabulary"
                    iconName: "travel_explore"
                    label: ""
                    tooltipText: Translation.tr("Refresh IPA, CEFR, Roots, Synonyms & Antonyms online")
                    onClicked: root.backend.enrichCardOnline(modelData.id)
                }

                FilterChip {
                    objectName: "srLibraryCardSuspendButton"
                    iconName: modelData.suspended === true ? "play_circle" : "pause_circle"
                    label: ""
                    activeChip: modelData.suspended === true
                    badgeColor: "#f59e0b"
                    tooltipText: modelData.suspended === true
                        ? Translation.tr("Unsuspend card (include in reviews)")
                        : Translation.tr("Suspend card (skip from study queue)")
                    onClicked: root.backend.suspendCard(modelData.id, !(modelData.suspended === true))
                }

                FilterChip {
                    objectName: "srLibraryCardEditButton"
                    iconName: "edit"
                    label: ""
                    activeChip: root.editingLibraryCard !== null && root.editingLibraryCard.id === modelData.id
                    tooltipText: Translation.tr("Edit card")
                    onClicked: {
                        if (root.editingLibraryCard && root.editingLibraryCard.id === modelData.id)
                            root.editingLibraryCard = null
                        else
                            root.openLibraryCardEditor(modelData)
                    }
                }

                FilterChip {
                    objectName: "srLibraryCardResetButton"
                    readonly property bool armed: root._armedCardId === modelData.id && root._armedCardAction === "reset"
                    iconName: armed ? "check" : "restart_alt"
                    label: armed ? Translation.tr("Reset?") : ""
                    activeChip: armed
                    tooltipText: armed ? Translation.tr("Click again to confirm schedule reset") : Translation.tr("Reset review schedule")
                    onClicked: {
                        if (!armed) {
                            root._armedCardId = modelData.id
                            root._armedCardAction = "reset"
                            root.restartArmConfirmTimer()
                            return
                        }
                        root._armedCardId = ""
                        root._armedCardAction = ""
                        root.stopArmConfirmTimer()
                        root.backend.resetCardProgress(modelData.id)
                    }
                }

                FilterChip {
                    objectName: "srLibraryCardDeleteButton"
                    readonly property bool armed: root._armedCardId === modelData.id && root._armedCardAction === "delete"
                    iconName: armed ? "check" : "delete_outline"
                    label: armed ? Translation.tr("Delete?") : ""
                    activeChip: armed
                    tooltipText: armed ? Translation.tr("Click again to confirm deletion") : Translation.tr("Delete card")
                    badgeColor: "#ef4444"
                    onClicked: {
                        if (!armed) {
                            root._armedCardId = modelData.id
                            root._armedCardAction = "delete"
                            root.restartArmConfirmTimer()
                            return
                        }
                        root._armedCardId = ""
                        root._armedCardAction = ""
                        root.stopArmConfirmTimer()
                        if (root.editingLibraryCard && root.editingLibraryCard.id === modelData.id)
                            root.editingLibraryCard = null
                        root.backend.deleteCard(modelData.id)
                    }
                }
            }

            // Full Details Section (revealed on Hover)
            ColumnLayout {
                objectName: "srLibraryCardHoverDetails"
                Layout.fillWidth: true
                Layout.leftMargin: 42
                visible: libCardDelegate.detailsVisible
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: root.colBorder
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: Boolean(modelData.meaningVi)
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 1
                        label: "VI"
                    }
                    StyledText {
                        objectName: "srLibraryCardMeaningVi"
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Normal
                        color: Qt.alpha(root.colText, 0.88)
                        text: modelData.meaningVi ?? ""
                    }
                }

                MorphologyStrip {
                    morphText: root.formatCardMorphology(modelData)
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: Boolean(modelData.example)
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 1
                        label: "EX"
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Normal
                        color: root.colSubtext
                        text: modelData.example ?? ""
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: (modelData.collocations?.length ?? 0) > 0
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 1
                        label: "USE"
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Normal
                        color: root.colSubtext
                        text: (modelData.collocations ?? []).join("   ·   ")
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: (modelData.synonyms?.length ?? 0) > 0
                        || (modelData.antonyms?.length ?? 0) > 0
                    spacing: 10
                    DetailTag {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 1
                        label: "SYN"
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Normal
                        color: root.colSubtext
                        text: {
                            const parts = [];
                            const syns = modelData.synonyms ?? [];
                            const ants = modelData.antonyms ?? [];
                            if (syns.length > 0) parts.push("≈ " + syns.join(", "));
                            if (ants.length > 0) parts.push("≠ " + ants.join(", "));
                            return parts.join("   ·   ");
                        }
                    }
                }
            }
        }
    }
}
}
}
