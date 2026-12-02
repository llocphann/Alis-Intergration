pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../components" as SrComp

RowLayout {
    property var hostRoot: null
    readonly property var root: hostRoot
    component FilterChip: SrComp.SrFilterChipBase { srRoot: hostRoot }
    component StyledTextField: SrComp.SrStyledTextFieldBase { srRoot: hostRoot }
    component MorphologyStrip: SrComp.SrMorphologyStripBase { srRoot: hostRoot }
    component DetailTag: SrComp.SrDetailTagBase { srRoot: hostRoot }
    spacing: 12

// Left Column: Structured Smart Vocabulary & Knowledge Composer
Rectangle {
Layout.fillWidth: true
Layout.fillHeight: true
Layout.preferredWidth: 1
radius: Appearance.rounding.small
color: root.colSurface
border.width: 0

Flickable {
    id: composerScrollView
    objectName: "srComposerScrollView"
    anchors.fill: parent
    anchors.margins: 16
    contentWidth: width
    contentHeight: composerContentCol.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    ColumnLayout {
        id: composerContentCol
        width: composerScrollView.width
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Smart Vocabulary & Concept Composer")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: root.colText
            }

            Item { Layout.fillWidth: true }

            FilterChip {
                objectName: "srLookupOnlineButton"
                iconName: root.backend.lookupBusy ? "sync" : "travel_explore"
                label: ""
                activeChip: root.backend.lookupBusy
                tooltipText: root.backend.lookupBusy
                    ? Translation.tr("Looking up IPA, CEFR, POS, Synonyms & Antonyms...")
                    : Translation.tr("Refresh online dictionary lookup (Cambridge / DWDS / Wiktionary)")
                onClicked: {
                    if (root.composerFront.trim().length > 0) {
                        root.backend.lookupWordOnline(
                            root.composerFront.trim(),
                            root.composerLanguage || (root.backend.options?.defaultLanguage ?? "en")
                        )
                    }
                }
            }

            FilterChip {
                objectName: "srToggleComposerOverridesButton"
                iconName: "tune"
                label: ""
                activeChip: root.composerShowManualOverrides
                tooltipText: Translation.tr("Toggle manual overrides (Deck, IPA, POS, CEFR, Synonyms, Antonyms)")
                onClicked: root.composerShowManualOverrides = !root.composerShowManualOverrides
            }
        }

        // Category & Language Selector Row
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "vocabulary", label: Translation.tr("Vocabulary"), icon: "translate" },
                    { id: "knowledge", label: Translation.tr("Q&A"), icon: "quiz" },
                    { id: "cloze", label: Translation.tr("Cloze"), icon: "edit_note" }
                ]
                delegate: FilterChip {
                    required property var modelData
                    iconName: modelData.icon
                    label: modelData.label
                    activeChip: root.composerCategory === modelData.id
                    onClicked: root.composerCategory = modelData.id
                }
            }

            Rectangle { width: 1; height: 18; color: root.colBorder }

            Repeater {
                model: [
                    { id: "", label: Translation.tr("Auto"), tooltip: Translation.tr("Auto-detect English or German") },
                    { id: "en", label: "EN", tooltip: Translation.tr("English") },
                    { id: "de", label: "DE", tooltip: Translation.tr("German (Deutsch)") },
                    { id: "general", label: Translation.tr("Gen"), tooltip: Translation.tr("General Knowledge") }
                ]
                delegate: FilterChip {
                    required property var modelData
                    label: modelData.label
                    tooltipText: modelData.tooltip
                    activeChip: root.composerLanguage === modelData.id
                    onClicked: root.composerLanguage = modelData.id
                }
            }
        }

        // Word / Term / Question
        StyledTextField {
            id: composerFrontField
            objectName: "srComposerFront"
            Layout.fillWidth: true
            Component.onCompleted: root.composerFrontField = composerFrontField
            placeholderText: root.composerCategory === "vocabulary"
                ? Translation.tr("Headword (e.g. ubiquitous, die Sehenswürdigkeit, Nachhaltigkeit)...")
                : Translation.tr("Question or Cloze Prompt (no :: or == markup needed)...")
            text: root.composerFront
            onTextEdited: root.composerFront = text
            onTextChanged: if (root.composerFront !== text) root.composerFront = text
            onAccepted: root.submitComposerCard()
        }

        // Auto-Detected Linguistic Strip (IPA, POS, CEFR, Article, Synonyms, Antonyms)
        Rectangle {
            Layout.fillWidth: true
            visible: root.composerCategory === "vocabulary" || root.composerFront.trim().length > 0
            implicitHeight: liveAnalysisCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colSurfaceElevated
            border.width: 0

            ColumnLayout {
                id: liveAnalysisCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    // Auto CEFR Badge
                    Rectangle {
                        implicitHeight: 24
                        implicitWidth: previewCefrText.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: Qt.alpha(root.cefrColor(root.draftPreview?.cefrLevel), 0.18)
                        StyledText {
                            id: previewCefrText
                            objectName: "srComposerAutoCefr"
                            anchors.centerIn: parent
                            text: root.composerFront.trim().length > 0
                                ? ((root.draftPreview?.cefrLevel || "B1")
                                    + " · " + (root.draftPreview?.cefrSource || "Auto"))
                                : Translation.tr("CEFR Auto (A1–C2)")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: root.cefrColor(root.draftPreview?.cefrLevel)
                        }
                    }

                    // Auto POS Pill
                    Rectangle {
                        implicitHeight: 24
                        implicitWidth: previewPosText.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: root.colAnalyticsSubBoxBg
                        StyledText {
                            id: previewPosText
                            anchors.centerIn: parent
                            text: (root.draftPreview?.pos ?? "").length > 0
                                ? root.formatPosLabel(root.draftPreview.pos)
                                : Translation.tr("POS: Auto")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: (root.draftPreview?.pos ?? "").length > 0 ? root.colText : root.colSubtext
                        }
                    }

                    // Auto IPA Pill
                    Rectangle {
                        implicitHeight: 24
                        implicitWidth: previewIpaText.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: Qt.alpha(Appearance.colors.colPrimary, 0.12)
                        StyledText {
                            id: previewIpaText
                            anchors.centerIn: parent
                            text: (root.draftPreview?.phonetics ?? "").length > 0
                                ? root.draftPreview.phonetics
                                : (root.backend.lookupBusy ? Translation.tr("IPA: fetching...") : Translation.tr("IPA: Auto"))
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: Appearance.colors.colPrimary
                        }
                    }

                    // German Article Pill
                    Rectangle {
                        visible: Boolean(root.draftPreview?.gender)
                        implicitHeight: 24
                        implicitWidth: previewGenderText.implicitWidth + 14
                        radius: Appearance.rounding.full
                        color: Qt.alpha(root.genderColor(root.draftPreview?.gender), 0.16)
                        StyledText {
                            id: previewGenderText
                            anchors.centerIn: parent
                            text: (root.draftPreview?.gender ?? "")
                                + (root.draftPreview?.plural ? " · Pl. " + root.draftPreview.plural : "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: root.genderColor(root.draftPreview?.gender)
                        }
                    }

                    // Synonyms Pill
                    Rectangle {
                        visible: (root.draftPreview?.synonyms?.length ?? 0) > 0
                        implicitHeight: 24
                        implicitWidth: Math.min(260, previewSynText.implicitWidth + 14)
                        radius: Appearance.rounding.full
                        color: Qt.alpha("#10b981", 0.14)
                        StyledText {
                            id: previewSynText
                            anchors.centerIn: parent
                            width: Math.min(246, implicitWidth)
                            elide: Text.ElideRight
                            text: "≈ " + (root.draftPreview?.synonyms ?? []).slice(0, 4).join(", ")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: "#10b981"
                        }
                    }

                    // Antonyms Pill
                    Rectangle {
                        visible: (root.draftPreview?.antonyms?.length ?? 0) > 0
                        implicitHeight: 24
                        implicitWidth: Math.min(260, previewAntText.implicitWidth + 14)
                        radius: Appearance.rounding.full
                        color: Qt.alpha("#f59e0b", 0.14)
                        StyledText {
                            id: previewAntText
                            anchors.centerIn: parent
                            width: Math.min(246, implicitWidth)
                            elide: Text.ElideRight
                            text: "≠ " + (root.draftPreview?.antonyms ?? []).slice(0, 4).join(", ")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: "#f59e0b"
                        }
                    }
                }

                // Auto-Detected Word Roots, Prefixes & Suffixes (Morphology Strip)
                MorphologyStrip {
                    objectName: "srComposerMorphologyStrip"
                    morphText: root.composerFront.trim().length > 0
                        ? root.formatCardMorphology(root.draftPreview)
                        : ""
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: Boolean(root.draftPreview?.clozeText)
                    elide: Text.ElideRight
                    text: Translation.tr("Auto Cloze: %1").arg(root.draftPreview?.clozeText ?? "")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.italic: true
                    color: root.colSubtext
                }
            }
        }

        // Meaning / Definition / Answer (auto-filled when available unless user edits)
        StyledTextField {
            id: composerBackField
            objectName: "srComposerBack"
            Layout.fillWidth: true
            Component.onCompleted: root.composerBackField = composerBackField
            placeholderText: Translation.tr("Meaning, translation, or concise answer (auto-suggested when recognized)...")
            text: root.composerBack
            onTextEdited: {
                root.composerBackUserEdited = text.trim().length > 0
                root.composerBack = text
            }
            onTextChanged: if (root.composerBack !== text) root.composerBack = text
            onAccepted: root.submitComposerCard()
        }

        // Example Sentence (auto-filled when available and auto-converted to Cloze)
        StyledTextField {
            id: composerExampleField
            objectName: "srComposerExample"
            Layout.fillWidth: true
            Component.onCompleted: root.composerExampleField = composerExampleField
            placeholderText: Translation.tr("Example sentence (auto-suggested & linked for Cloze mode)...")
            text: root.composerExample
            onTextEdited: {
                root.composerExampleUserEdited = text.trim().length > 0
                root.composerExample = text
            }
            onTextChanged: if (root.composerExample !== text) root.composerExample = text
            onAccepted: root.submitComposerCard()
        }

        // Collapsible Manual Overrides Drawer (hidden by default so raw inputs don't clutter)
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.composerShowManualOverrides
            spacing: 8

            StyledText {
                text: Translation.tr("Manual Overrides (optional — leave blank to use automatic detection)")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: root.colSubtext
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledTextField {
                    id: composerDeckField
                    Layout.fillWidth: true
                    Component.onCompleted: root.composerDeckField = composerDeckField
                    placeholderText: Translation.tr("Deck name (Default)")
                    text: root.composerDeck
                    onTextEdited: root.composerDeck = text
                    onTextChanged: if (root.composerDeck !== text) root.composerDeck = text
                }
                StyledTextField {
                    id: composerPhoneticsField
                    Layout.fillWidth: true
                    Component.onCompleted: root.composerPhoneticsField = composerPhoneticsField
                    placeholderText: Translation.tr("IPA override (/.../)")
                    text: root.composerPhonetics
                    onTextEdited: root.composerPhonetics = text
                    onTextChanged: if (root.composerPhonetics !== text) root.composerPhonetics = text
                }
                StyledTextField {
                    id: composerPosField
                    Layout.preferredWidth: 110
                    Component.onCompleted: root.composerPosField = composerPosField
                    placeholderText: Translation.tr("Part of Speech")
                    text: root.composerPos
                    onTextEdited: root.composerPos = text
                    onTextChanged: if (root.composerPos !== text) root.composerPos = text
                }
                StyledTextField {
                    id: composerCefrField
                    Layout.preferredWidth: 90
                    Component.onCompleted: root.composerCefrField = composerCefrField
                    placeholderText: Translation.tr("CEFR (A1-C2)")
                    text: root.composerCefrOverride
                    onTextEdited: root.composerCefrOverride = text
                    onTextChanged: if (root.composerCefrOverride !== text) root.composerCefrOverride = text
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledTextField {
                    id: composerSynonymsField
                    Layout.fillWidth: true
                    Component.onCompleted: root.composerSynonymsField = composerSynonymsField
                    placeholderText: Translation.tr("Synonyms override (comma-separated)")
                    text: root.composerSynonyms
                    onTextEdited: root.composerSynonyms = text
                    onTextChanged: if (root.composerSynonyms !== text) root.composerSynonyms = text
                }

                StyledTextField {
                    id: composerAntonymsField
                    Layout.fillWidth: true
                    Component.onCompleted: root.composerAntonymsField = composerAntonymsField
                    placeholderText: Translation.tr("Antonyms override (comma-separated)")
                    text: root.composerAntonyms
                    onTextEdited: root.composerAntonyms = text
                    onTextChanged: if (root.composerAntonyms !== text) root.composerAntonyms = text
                }
            }
        }

        // Action Footer
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: Translation.tr("Deck: %1 · IPA, POS, CEFR, Roots & Synonyms populate automatically")
                    .arg(root.composerDeck.trim() || "Default")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: root.colSubtext
            }

            RippleButton {
                objectName: "srSaveCardButton"
                implicitWidth: Math.max(136, saveCardRow.implicitWidth + 28)
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Qt.lighter(Appearance.colors.colPrimary, 1.1)
                onClicked: root.submitComposerCard()
                contentItem: Item {
                    Row {
                        id: saveCardRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "add_task"
                            iconSize: 18
                            color: root.colActivePillInk
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: Translation.tr("Add Card")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                            color: root.colActivePillInk
                        }
                    }
                }
            }
        }
    }
}
}

// Right Column: Zero-Markup Bulk Auto-Syntax & Nexus SR Importer
Rectangle {
Layout.fillWidth: true
Layout.fillHeight: true
Layout.preferredWidth: 1
radius: Appearance.rounding.small
color: root.colSurface
border.width: 0

ColumnLayout {
    anchors.fill: parent
    anchors.margins: 16
    spacing: 10

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: Translation.tr("Bulk Auto-Syntax & Nexus SR Importer")
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.Bold
            color: root.colText
        }
        FilterChip {
            objectName: "srLoadSampleBatchButton"
            iconName: "playlist_add"
            label: Translation.tr("Sample Batch")
            tooltipText: Translation.tr("Load sample English & German vocabulary batch")
            onClicked: {
                root.bulkShowSyntaxGuide = false
                root.loadSampleBatch()
            }
        }
        FilterChip {
            objectName: "srBulkSyntaxGuideButton"
            iconName: "help_outline"
            label: Translation.tr("Guide")
            tooltipText: Translation.tr("View supported auto-syntax & Nexus SR formats (Esc to close)")
            activeChip: root.bulkShowSyntaxGuide
            onClicked: {
                root.bulkShowSyntaxGuide = !root.bulkShowSyntaxGuide
                if (root.bulkShowSyntaxGuide)
                    root.forceActiveFocus()
            }
        }
    }

    // Syntax Guide Overlay Card (replaces editor & preview when toggled; Esc closes)
    Rectangle {
        objectName: "srBulkSyntaxGuidePanel"
        visible: root.bulkShowSyntaxGuide
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Appearance.rounding.small
        color: root.colSurfaceElevated
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.25)

        ScrollView {
            anchors.fill: parent
            anchors.margins: 14
            clip: true

            ColumnLayout {
                width: parent.width
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    MaterialSymbol {
                        text: "menu_book"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Auto-Syntax & Nexus SR Guide")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Bold
                        color: root.colText
                    }
                    StyledText {
                        text: Translation.tr("Press Esc to close")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.colSubtext
                    }
                }

                Repeater {
                    model: [
                        {
                            title: Translation.tr("• 1. Natural One-Line Vocabulary (No Markup Required)"),
                            code: "word - meaning // example sentence",
                            desc: Translation.tr("Automatically assigns IPA, POS, CEFR (A1–C2), word roots/affixes, synonyms, antonyms, and contextual cloze.")
                        },
                        {
                            title: Translation.tr("• 2. German Nouns & Separable Verbs"),
                            code: "der Zeitraum (-e) - period of time // Über einen längeren Zeitraum.",
                            desc: Translation.tr("Extracts article (der/die/das), plural form, and splits separable verbs in cloze sentences automatically.")
                        },
                        {
                            title: Translation.tr("• 3. Nexus Multi-Line & Unit Flashcards"),
                            code: "Sentence with **____** (Verb — short hint).\n?\n**headword** (C1) (/IPA/)\n* **Nghĩa:** detailed meaning\n* **Collocations:**\n* phrase - meaning",
                            desc: Translation.tr("Imports vocabulary blocks, collocations, and <!--SR:!YYYY-MM-DD,interval,ease--> schedules while skipping exercises.")
                        },
                        {
                            title: Translation.tr("• 4. Inline Q&A & Custom Cloze Highlights"),
                            code: "Question :: Answer   |   Term ::: Bidirectional   |   Sentence with ==cloze==",
                            desc: Translation.tr("Supports single-sided (::), bidirectional (:::), multi-line (? / ??), ==highlight==, and {{c1::answer::hint}}.")
                        }
                    ]
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: modelData.title
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Bold
                            color: root.colText
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: guideCodeText.implicitHeight + 10
                            radius: 6
                            color: root.colAnalyticsSubBoxBg
                            StyledText {
                                id: guideCodeText
                                anchors.fill: parent
                                anchors.margins: 5
                                wrapMode: Text.WordWrap
                                text: modelData.code
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Medium
                                color: Appearance.colors.colPrimary
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: modelData.desc
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: root.colSubtext
                        }
                    }
                }

                StyledText {
                    objectName: "srBulkSyntaxGuideFooterHint"
                    Layout.fillWidth: true
                    text: Translation.tr("Press Esc or click Guide again to return to the editor.")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.colSubtext
                }
            }
        }
    }

    Rectangle {
        visible: !root.bulkShowSyntaxGuide
        Layout.fillWidth: true
        Layout.preferredHeight: 145
        radius: Appearance.rounding.small
        color: root.colSurfaceElevated
        border.width: bulkInputArea.activeFocus ? 1.5 : 0
        border.color: bulkInputArea.activeFocus ? Appearance.colors.colPrimary : "transparent"

        ScrollView {
            anchors.fill: parent
            anchors.margins: 6
            TextArea {
                id: bulkInputArea
                objectName: "srBulkInputArea"
                Component.onCompleted: root.bulkInputArea = bulkInputArea
                text: root.bulkInputText
                onTextChanged: if (root.bulkInputText !== text) root.bulkInputText = text
                placeholderText: "resilient - able to recover quickly // Children are often remarkably resilient.\ndie Erkenntnis - insight, realization // Eine wichtige wissenschaftliche Erkenntnis."
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                cursorVisible: activeFocus
                color: root.colText
                placeholderTextColor: root.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
                background: null
            }
        }
    }

    RowLayout {
        visible: !root.bulkShowSyntaxGuide
        Layout.fillWidth: true
        StyledText {
            text: Translation.tr("Live Parsed Preview (%1 cards)").arg(root.bulkPreviewCards.length)
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: root.colSubtext
        }
        Item { Layout.fillWidth: true }
        FilterChip {
            objectName: "srBulkImportButton"
            enabled: root.bulkPreviewCards.length > 0
            iconName: "download_done"
            label: Translation.tr("Import (%1)").arg(root.bulkPreviewCards.length)
            activeChip: root.bulkPreviewCards.length > 0
            onClicked: root.submitBulkImport()
        }
    }

    ListView {
        visible: !root.bulkShowSyntaxGuide
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: root.bulkPreviewCards
        delegate: Rectangle {
            required property var modelData
            width: ListView.view.width
            implicitHeight: previewItemCol.implicitHeight + 12
            radius: Appearance.rounding.small
            color: root.colSurfaceElevated
            border.width: 0

            ColumnLayout {
                id: previewItemCol
                anchors.fill: parent
                anchors.margins: 6
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        width: 26
                        height: 18
                        radius: 4
                        color: Qt.alpha(root.cefrColor(modelData.cefrLevel), 0.18)
                        StyledText {
                            anchors.centerIn: parent
                            text: modelData.cefrLevel || "B1"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: root.cefrColor(modelData.cefrLevel)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (modelData.front ?? "") + " → " + (modelData.back ?? "")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: Boolean(modelData.clozeText)
                    elide: Text.ElideRight
                    text: modelData.clozeText ?? ""
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.italic: true
                    color: root.colSubtext
                }
            }
        }
    }
}
}
}
