import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents

Rectangle {
    property var hostRoot: null
    readonly property var root: hostRoot
    component OrnamentalDivider: NexusComponents.NexusSeparator {
        Layout.fillWidth: true
        accentColor: root.accentColor
        mutedColor: root.textMuted
    }
    id: cornellCustomView
    readonly property var cornellBodyEditor: cornellBodyEditor
    implicitHeight: Math.max(root.minDocumentSurfaceHeight, cornellMainCol.implicitHeight + 36)
radius: 10
color: root.cardBg
border.width: 1
border.color: root.borderAccent

readonly property string courseText: String(root.cView.course || root.cView.context || root.dossier.course || "")
readonly property string topicText: String(root.cView.topic || root.dossier.topic || "")
readonly property string dateText: String(root.cView.date || root.dossier.date || "—")
readonly property string statusText: String(root.cView.status || root.doc?.frontmatter?.status || "Draft").replace(/^#/, "")
readonly property string noteTypeText: String(root.cView.noteType || "Cornell")

ColumnLayout {
id: cornellMainCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 18
spacing: 14

// ── 3.1 Header (`cv-cornell-header`: Heading Left + Metadata & Study Mode Right) ──
GridLayout {
    id: cornellHeaderGrid
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    columns: width >= 600 ? 2 : 1
    columnSpacing: 16
    rowSpacing: 14

    // Left: `.cv-cornell-heading`
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 5

        Text {
            text: "CORNELL STUDY SHEET"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 1.8
            color: root.accentColor
        }

        Text {
            objectName: "nexusCornellTitleLabel"
            Layout.fillWidth: true
            text: String(root.doc?.title || root.dossier.title || "Untitled Study Sheet")
            font.pixelSize: 24
            font.weight: Font.Bold
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        Text {
            objectName: "nexusCornellCourseSubtitle"
            Layout.fillWidth: true
            text: {
                if (cornellCustomView.courseText.length > 0 && cornellCustomView.topicText.length > 0 && cornellCustomView.courseText !== cornellCustomView.topicText)
                    return cornellCustomView.courseText + "  ·  " + cornellCustomView.topicText;
                if (cornellCustomView.courseText.length > 0)
                    return cornellCustomView.courseText;
                if (cornellCustomView.topicText.length > 0)
                    return cornellCustomView.topicText;
                return "Active recall · structured cues · concise synthesis";
            }
            font.pixelSize: 13
            color: root.textSecondary
            wrapMode: Text.Wrap
        }
    }

    // Right: `.cv-cornell-meta` (4-cell metadata grid + Study mode toggle button)
    ColumnLayout {
        Layout.alignment: Qt.AlignTop
        Layout.preferredWidth: 288
        Layout.minimumWidth: 0
        Layout.fillWidth: cornellHeaderGrid.columns === 1
        spacing: 8

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 6

            // Date
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 6
                color: root.cardDeepBg
                border.width: 1
                border.color: root.borderSubtle
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 1
                    Text { text: "DATE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                    Text { text: cornellCustomView.dateText.length > 0 ? cornellCustomView.dateText : "—"; font.family: Appearance.font.family.monospace; font.pixelSize: 12; color: root.textPrimary; elide: Text.ElideRight }
                }
            }

            // Context / Course (clickable to follow course wikilink)
            Rectangle {
                objectName: "nexusCornellContextCell"
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 6
                color: cornellContextMouse.containsMouse && cornellCustomView.courseText.length > 0 ? root.cardHoverBg : root.cardDeepBg
                border.width: 1
                border.color: cornellContextMouse.containsMouse && cornellCustomView.courseText.length > 0 ? root.accentColor : root.borderSubtle
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 1
                    Text { text: "CONTEXT"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                    Text {
                        Layout.fillWidth: true
                        text: cornellCustomView.courseText.length > 0 ? cornellCustomView.courseText : (cornellCustomView.topicText.length > 0 ? cornellCustomView.topicText : "General")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: cornellCustomView.courseText.length > 0 ? root.accentColor : root.textPrimary
                        elide: Text.ElideRight
                    }
                }
                MouseArea {
                    id: cornellContextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: cornellCustomView.courseText.length > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (root.service && cornellCustomView.courseText.length > 0)
                            root.service.followWikilink(cornellCustomView.courseText);
                    }
                }
            }

            // Status (clickable to cycle Draft -> Review -> Mastered)
            Rectangle {
                objectName: "nexusCornellStatusBadge"
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 6
                color: cornellStatusMouse.containsMouse ? root.cardHoverBg : root.cardDeepBg
                border.width: 1
                border.color: cornellStatusMouse.containsMouse ? root.accentColor : root.borderSubtle
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 1
                    Text { text: "STATUS"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                    Text {
                        text: cornellCustomView.statusText
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: root.accentColor
                        elide: Text.ElideRight
                    }
                }
                MouseArea {
                    id: cornellStatusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!root.service)
                            return;
                        const cur = cornellCustomView.statusText.toLowerCase();
                        const next = cur.indexOf("draft") >= 0 ? "Review" : (cur.indexOf("review") >= 0 ? "Mastered" : "Draft");
                        root.service.updateNoteFrontmatter({ "status": next });
                    }
                }
            }

            // Type
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 6
                color: root.cardDeepBg
                border.width: 1
                border.color: root.borderSubtle
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 1
                    Text { text: "TYPE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                    Text { text: cornellCustomView.noteTypeText; font.family: Appearance.font.family.monospace; font.pixelSize: 12; color: root.textPrimary; elide: Text.ElideRight }
                }
            }
        }

        // `.cv-cornell-study-btn` (Active Recall Study Mode toggle)
        Rectangle {
            id: cornellStudyModeBtn
            objectName: "nexusCornellStudyModeButton"
            Layout.fillWidth: true
            implicitHeight: 32
            radius: 6
            color: root.cornellStudyMode ? root.accentColor : (cornellStudyMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg)
            border.width: 1
            border.color: root.cornellStudyMode ? root.accentColor : root.borderAccent

            RowLayout {
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    text: root.cornellStudyMode ? "visibility_off" : "psychology"
                    iconSize: 15
                    color: root.cornellStudyMode ? root.onAccentColor : root.accentColor
                }
                Text {
                    text: root.cornellStudyMode ? "Study mode · On (Recall)" : "Study mode"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: root.cornellStudyMode ? root.onAccentColor : root.accentColor
                }
            }
            MouseArea {
                id: cornellStudyMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.cornellStudyMode = !root.cornellStudyMode;
                    root.cornellRevealedRows = ({});
                }
            }
        }
    }
}

OrnamentalDivider {}

// ── 3.2 Learning Objectives Banner (when present) ──
Rectangle {
    visible: (root.cView.objectives ?? []).length > 0
    Layout.fillWidth: true
    implicitHeight: objCol.implicitHeight + 20
    radius: 7
    color: root.cardSubtleBg
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        id: objCol
        anchors.fill: parent
        anchors.margins: 10
        spacing: 4
        Text {
            text: "LEARNING OBJECTIVES"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 1.4
            color: root.accentColor
        }
        Repeater {
            model: root.cView.objectives ?? []
            delegate: Text {
                required property var modelData
                Layout.fillWidth: true
                text: root.renderInlineMarkdownHtml("• " + String(modelData ?? ""))
                textFormat: Text.RichText
                font.pixelSize: 13
                color: root.textPrimary
                wrapMode: Text.Wrap
                onLinkActivated: link => {
                    if (root.service && link.startsWith("wikilink:"))
                        root.service.followWikilink(root._decodeWikilinkHref(link));
                }
            }
        }
    }
}

// ── 3.3 Marginalia Cue Filter Bar ──
Flow {
    Layout.fillWidth: true
    spacing: 6
    Repeater {
        model: [
            { "id": "ALL", "label": "All Cues (" + String((root.cView.cues ?? []).length) + ")" },
            { "id": "CORNELL_QUESTION", "label": "? Question" },
            { "id": "CORNELL_IMPORTANT", "label": "! Important" },
            { "id": "CORNELL_KEYPOINT", "label": "• Key Point" },
            { "id": "CORNELL_EXAMPLE", "label": "E Example" },
            { "id": "CORNELL_VERIFIED", "label": "✓ Verified" },
            { "id": "CORNELL_MISTAKE", "label": "✕ Mistake" },
            { "id": "CORNELL_RELATED", "label": "↗ Related" },
            { "id": "CORNELL_FEYNMAN", "label": "★ Feynman" }
        ]
        delegate: Rectangle {
            required property var modelData
            readonly property bool active: root.cornellTypeFilter === modelData.id
            radius: 5
            color: active ? root.accentColor : root.cardRaisedBg
            border.width: 1
            border.color: active ? root.accentColor : root.borderSubtle
            implicitWidth: cfLbl.implicitWidth + 14
            implicitHeight: 24
            Text {
                id: cfLbl
                anchors.centerIn: parent
                text: modelData.label
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                font.weight: active ? Font.Bold : Font.Medium
                color: active ? root.onAccentColor : root.textSecondary
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cornellTypeFilter = modelData.id
            }
        }
    }
}

// ── 3.4 Cornell Split Sheet (`cv-cornell-sheet`: 30% Cues & Questions / 70% Notes & Explanations) ──
Rectangle {
    id: cornellSheetCard
    objectName: "nexusCornellSheetCard"
    Layout.fillWidth: true
    implicitHeight: Math.max(240, root.minDocumentSurfaceHeight - 280, cornellRowsCol.implicitHeight + 28)
    radius: 8
    color: root.cardDeepBg
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        id: cornellRowsCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 14
        spacing: 10

        readonly property bool stackedCues: width < 560
        readonly property int cueColWidth: stackedCues ? Math.max(0, width - 24) : Math.max(176, Math.min(280, Math.round((width - 57) * ((Number(root.cView.cueWidth) || 30) / 100.0))))

        // `.cv-cornell-col-head` (aligned with the 30% / 70% column split inside each cue row card)
        GridLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            columns: cornellRowsCol.stackedCues ? 1 : 3
            columnSpacing: 16
            rowSpacing: 8

            RowLayout {
                Layout.fillWidth: false
                Layout.preferredWidth: cornellRowsCol.cueColWidth
                Layout.minimumWidth: cornellRowsCol.cueColWidth
                Layout.maximumWidth: cornellRowsCol.cueColWidth
                spacing: 8
                Text {
                    text: "CUES & QUESTIONS"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Rectangle {
                    radius: 4
                    color: root.cardRaisedBg
                    implicitWidth: cueCountPillTxt.implicitWidth + 10
                    implicitHeight: 19
                    Text {
                        id: cueCountPillTxt
                        anchors.centerIn: parent
                        text: String((root.cView.cues ?? []).length)
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: root.accentColor
                    }
                }
                Item { Layout.fillWidth: true }
            }

            Rectangle {
                objectName: "nexusCornellColHeadDivider"
                Layout.fillWidth: cornellRowsCol.stackedCues
                Layout.preferredWidth: 1
                implicitHeight: cornellRowsCol.stackedCues ? 1 : 16
                color: root.borderAccent
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                columns: width >= 440 ? 3 : 1
                rowSpacing: 6
                Layout.preferredWidth: cornellRowsCol.stackedCues ? cornellRowsCol.cueColWidth : Math.max(220, cornellRowsCol.width - cornellRowsCol.cueColWidth - 57)
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.Wrap
                    text: "NOTES & EXPLANATIONS"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.textSecondary
                }
                Item { Layout.fillWidth: true }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.Wrap
                    text: root.editingNoteBody ? "Editing · Esc to finish" : "Click to edit · Markdown supported"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    color: root.editingNoteBody ? root.accentColor : root.textMuted
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.editingNoteBody) {
                                if (root.service)
                                    root.service.saveNoteBodyMarkdown(cornellBodyEditor.text);
                                root.editingNoteBody = false;
                            } else {
                                cornellBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                root.editingNoteBody = true;
                            }
                        }
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderAccent }

        // `.cv-cornell-rows`
        Repeater {
            id: cornellCueRepeater
            model: {
                const all = root.cView.cues ?? [];
                if (root.cornellTypeFilter === "ALL")
                    return all;
                return all.filter(c => {
                    const t = String(c.type ?? "");
                    if (root.cornellTypeFilter === "CORNELL_KEYPOINT")
                        return t === "CORNELL_KEYPOINT" || t === "CORNELL_KEY";
                    if (root.cornellTypeFilter === "CORNELL_VERIFIED")
                        return t === "CORNELL_VERIFIED" || t === "CORNELL_VOCAB";
                    if (root.cornellTypeFilter === "CORNELL_MISTAKE")
                        return t === "CORNELL_MISTAKE" || t === "CORNELL_REF";
                    if (root.cornellTypeFilter === "CORNELL_RELATED")
                        return t === "CORNELL_RELATED" || t === "CORNELL_RESEARCH";
                    if (root.cornellTypeFilter === "CORNELL_FEYNMAN")
                        return t === "CORNELL_FEYNMAN" || t === "CORNELL_GENERAL";
                    return t === root.cornellTypeFilter;
                });
            }
            delegate: Rectangle {
                id: cornellRowCard
                required property var modelData
                required property int index
                objectName: "nexusCornellRow_" + String(index)
                readonly property bool isHiddenForRecall: root.cornellStudyMode && !Boolean(root.cornellRevealedRows[index])
                readonly property color cueAccent: root.cornellCueAccentColor(modelData.type)
                Layout.fillWidth: true
                implicitHeight: Math.max(68, cornellCueGrid.implicitHeight + 24)
                radius: 7
                color: root.cardBg
                border.width: 1
                border.color: root.borderSubtle

                // Semantic 3px left accent bar matching `Cornell.css`
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 8
                    anchors.bottomMargin: 8
                    width: 3
                    radius: 2
                    color: cornellRowCard.cueAccent
                }

                GridLayout {
                    id: cornellCueGrid
                    anchors.fill: parent
                    anchors.margins: 12
                    columns: cornellRowsCol.stackedCues ? 1 : 3
                    columnSpacing: 16
                    rowSpacing: 12

                    // Left 30%: `.cv-cornell-cue-cell`
                    ColumnLayout {
                        id: cueLeftCol
                        objectName: "nexusCornellCueLeftCol_" + String(cornellRowCard.index)
                        Layout.fillWidth: false
                        Layout.preferredWidth: cornellRowsCol.cueColWidth
                        Layout.minimumWidth: cornellRowsCol.cueColWidth
                        Layout.maximumWidth: cornellRowsCol.cueColWidth
                        Layout.alignment: Qt.AlignTop
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.maximumWidth: cornellRowsCol.cueColWidth
                            spacing: 6
                            Rectangle {
                                width: 22
                                height: 22
                                radius: 5
                                color: Qt.rgba(cornellRowCard.cueAccent.r, cornellRowCard.cueAccent.g, cornellRowCard.cueAccent.b, 0.18)
                                border.width: 1
                                border.color: cornellRowCard.cueAccent
                                Text {
                                    anchors.centerIn: parent
                                    text: String(modelData.marker || "•")
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: cornellRowCard.cueAccent
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: String(modelData.label || String(modelData.type ?? "CUE").replace("CORNELL_", "")).toUpperCase()
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1.1
                                color: cornellRowCard.cueAccent
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            objectName: "nexusCornellCuePrompt_" + String(cornellRowCard.index)
                            Layout.fillWidth: true
                            Layout.preferredWidth: cornellRowsCol.cueColWidth
                            Layout.maximumWidth: cornellRowsCol.cueColWidth
                            readonly property string rawPrompt: String(modelData.title || modelData.cue || "Cue")
                            text: {
                                const _sig = root.themeSignature;
                                const cHtml = String(modelData.cueRichHtml ?? "").trim();
                                if (cHtml.length > 0)
                                    return root.themeRichHtml(cHtml);
                                return root.renderInlineMarkdownHtml(rawPrompt);
                            }
                            textFormat: Text.RichText
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            lineHeight: 1.32
                            color: root.textStrong
                            wrapMode: Text.Wrap
                            onLinkActivated: link => {
                                if (root.service && link.startsWith("wikilink:"))
                                    root.service.followWikilink(root._decodeWikilinkHref(link));
                            }
                        }
                    }

                    // Vertical Margin Divider
                    Rectangle {
                        objectName: "nexusCornellRowDivider_" + String(cornellRowCard.index)
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 1
                        Layout.fillWidth: cornellRowsCol.stackedCues
                        Layout.fillHeight: !cornellRowsCol.stackedCues
                        color: root.borderAccent
                    }

                    // Right 70%: `.cv-cornell-note-cell`
                    Item {
                        id: cueRightContainer
                        objectName: "nexusCornellCueRightContainer_" + String(cornellRowCard.index)
                        Layout.fillWidth: true
                        Layout.preferredWidth: cornellRowsCol.stackedCues ? cornellRowsCol.cueColWidth : Math.max(220, cornellRowCard.width - cornellRowsCol.cueColWidth - 57)
                        Layout.minimumWidth: 0
                        Layout.alignment: Qt.AlignTop
                        implicitHeight: cornellRowCard.isHiddenForRecall ? 38 : Math.max(38, cueRightCol.implicitHeight)

                        // Study Mode Recall Button (when hidden)
                        Rectangle {
                            objectName: "nexusCornellRevealButton_" + String(cornellRowCard.index)
                            visible: cornellRowCard.isHiddenForRecall
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            implicitWidth: revealBtnRow.implicitWidth + 18
                            implicitHeight: 30
                            radius: 6
                            color: revealRowMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg
                            border.width: 1
                            border.color: root.borderAccent

                            RowLayout {
                                id: revealBtnRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol { text: "visibility"; iconSize: 14; color: root.accentColor }
                                Text {
                                    text: "Reveal explanation"
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: root.accentColor
                                }
                            }
                            MouseArea {
                                id: revealRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const nextMap = Object.assign({}, root.cornellRevealedRows);
                                    nextMap[cornellRowCard.index] = true;
                                    root.cornellRevealedRows = nextMap;
                                }
                            }
                        }

                        // Rich HTML Explanation (Default or Revealed)
                        ColumnLayout {
                            id: cueRightCol
                            visible: !cornellRowCard.isHiddenForRecall
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: 4

                            Text {
                                id: cueRightTxt
                                objectName: "nexusCornellRowNoteText_" + String(cornellRowCard.index)
                                Layout.fillWidth: true
                                readonly property string rawNotes: String(modelData.notes ?? modelData.text ?? "").trim()
                                readonly property string renderedHtml: {
                                    const _sig = root.themeSignature;
                                    const rHtml = String(modelData.richHtml ?? "").trim();
                                    if (rHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(rHtml) && !/\[\[/.test(rHtml))
                                        return root.themeRichHtml(rHtml);
                                    if (rawNotes.length > 0)
                                        return root.renderMarkdownBlocksHtml(rawNotes);
                                    return "<span style='color:" + String(root.textMuted) + ";'><i>Click to add explanation or notes for this cue...</i></span>";
                                }
                                text: renderedHtml
                                textFormat: Text.RichText
                                font.pixelSize: 14
                                lineHeight: 1.42
                                color: root.textPrimary
                                wrapMode: Text.Wrap
                                onLinkActivated: link => {
                                    if (root.service && link.startsWith("wikilink:"))
                                        root.service.followWikilink(root._decodeWikilinkHref(link));
                                    else if (link.startsWith("http://") || link.startsWith("https://"))
                                        Qt.openUrlExternally(link);
                                }
                            }

                            Rectangle {
                                visible: root.cornellStudyMode && Boolean(root.cornellRevealedRows[cornellRowCard.index])
                                radius: 4
                                color: root.cardRaisedBg
                                border.width: 1
                                border.color: root.borderSubtle
                                implicitWidth: 50
                                implicitHeight: 22
                                Text {
                                    anchors.centerIn: parent
                                    text: "Hide"
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 10
                                    color: root.textSecondary
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const nextMap = Object.assign({}, root.cornellRevealedRows);
                                        delete nextMap[cornellRowCard.index];
                                        root.cornellRevealedRows = nextMap;
                                    }
                                }
                            }
                        }

                        MouseArea {
                            visible: !root.cornellStudyMode && !root.editingNoteBody
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.IBeamCursor
                            onClicked: mouse => {
                                const linkAt = cueRightTxt.linkAt(mouse.x, mouse.y);
                                if (linkAt && linkAt.length > 0) {
                                    if (root.service && linkAt.startsWith("wikilink:"))
                                        root.service.followWikilink(root._decodeWikilinkHref(linkAt));
                                    else if (linkAt.startsWith("http://") || linkAt.startsWith("https://"))
                                        Qt.openUrlExternally(linkAt);
                                    return;
                                }
                                cornellBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                root.editingNoteBody = true;
                            }
                        }
                    }
                }
            }
        }

        // Empty state when a cue filter has 0 matches
        Rectangle {
            visible: cornellCueRepeater.count === 0
            Layout.fillWidth: true
            implicitHeight: cornellEmptyRow.implicitHeight + 24
            radius: 7
            color: root.cardBg
            border.width: 1
            border.color: root.borderSubtle
            RowLayout {
                id: cornellEmptyRow
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.Wrap
                    text: (root.cView.cues ?? []).length === 0 ? "No Cornell cues yet — click to add H3 cues (### ? Question, ### ! Key Concept)." : "No cues match this filter."
                    font.pixelSize: 13
                    color: root.textMuted
                }
                Rectangle {
                    visible: root.cornellTypeFilter !== "ALL"
                    radius: 4
                    color: root.cardRaisedBg
                    border.width: 1
                    border.color: root.borderAccent
                    implicitWidth: resetFilterTxt.implicitWidth + 14
                    implicitHeight: 24
                    Text {
                        id: resetFilterTxt
                        anchors.centerIn: parent
                        text: "Show All"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: root.accentColor
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cornellTypeFilter = "ALL"
                    }
                }
            }
        }
    }
}

// ── 3.5 Summary Callout + Click-to-Edit Study Sheet Editor (`cv-cornell-summary`) ──
Rectangle {
    objectName: "nexusCornellSummaryCard"
    Layout.fillWidth: true
    implicitHeight: cornellSumCol.implicitHeight + 24
    radius: 8
    color: root.cardRaisedBg
    border.width: 1
    border.color: root.editingNoteBody ? root.accentColor : root.borderAccent

    ColumnLayout {
        id: cornellSumCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 14
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "SUMMARY"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.5
                color: root.accentColor
            }
            Item { Layout.fillWidth: true }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.Wrap
                text: root.editingNoteBody ? "Editing · Esc to finish" : "Key takeaway in 2–3 sentences · Click to edit"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                color: root.editingNoteBody ? root.accentColor : root.textMuted
            }
        }

        Item {
            id: cornellReadingArea
            objectName: "nexusCornellBodyReadingArea"
            visible: !root.editingNoteBody
            Layout.fillWidth: true
            implicitHeight: Math.max(42, cornellSumTxt.implicitHeight + 10)

            Text {
                id: cornellSumTxt
                objectName: "nexusCornellSummaryReadingText"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                readonly property string rawSummary: String(root.cView.summary ?? "").trim()
                readonly property string renderedSummaryHtml: {
                    const _sig = root.themeSignature;
                    if (rawSummary.length === 0)
                        return "<span style='color:" + String(root.textMuted) + ";'><i>Synthesize the core takeaway of this study sheet in 2–3 sentences. Click to edit.</i></span>";
                    const sHtml = String(root.cView.summaryRichHtml || root.cView.summaryHtml || "").trim();
                    if (sHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(sHtml) && !/\[\[/.test(sHtml) && sHtml.indexOf("<") >= 0)
                        return root.themeRichHtml(sHtml);
                    return root.renderMarkdownBlocksHtml(rawSummary);
                }
                text: renderedSummaryHtml
                textFormat: Text.RichText
                font.pixelSize: 14
                lineHeight: 1.42
                color: root.textPrimary
                wrapMode: Text.Wrap
                onLinkActivated: link => {
                    if (root.service && link.startsWith("wikilink:"))
                        root.service.followWikilink(root._decodeWikilinkHref(link));
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: {
                    cornellBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }

        ColumnLayout {
            visible: root.editingNoteBody && root.noteKind === "cornell"
            Layout.fillWidth: true
            spacing: 6

            TextArea {
                id: cornellBodyEditor
                objectName: "nexusCornellBodyEditor"
                Layout.fillWidth: true
                Layout.minimumHeight: 180
                placeholderText: "Edit Cornell study sheet markdown..."
                placeholderTextColor: root.textMuted
                font.pixelSize: 13
                color: root.textPrimary
                wrapMode: TextEdit.Wrap
                inputMethodHints: Qt.ImhMultiLine
                background: Item {}
                Component.onCompleted: text = root.service ? root.service.getNoteBodyMarkdown() : ""
                onVisibleChanged: {
                    if (visible) {
                        text = root.service ? root.service.getNoteBodyMarkdown() : "";
                        Qt.callLater(() => { if (cornellBodyEditor.visible) cornellBodyEditor.forceActiveFocus(); });
                    } else if (inputMethodComposing) {
                        Qt.inputMethod.commit();
                    }
                }
                onActiveFocusChanged: {
                    if (!activeFocus && visible && !inputMethodComposing && root.editingNoteBody && root.noteKind === "cornell" && !cornellCancelMouse.containsMouse && !cornellCancelMouse.pressed) {
                        if (root.service)
                            root.service.saveNoteBodyMarkdown(cornellBodyEditor.text);
                        root.editingNoteBody = false;
                    }
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    Qt.inputMethod.commit();
                    if (root.service)
                        root.service.saveNoteBodyMarkdown(cornellBodyEditor.text);
                    cornellBodyEditor.focus = false;
                    root.editingNoteBody = false;
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
                Keys.onPressed: event => {
                    if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                        event.accepted = false;
                        return;
                    }
                    if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                        Qt.inputMethod.commit();
                        if (root.service)
                            root.service.saveNoteBodyMarkdown(cornellBodyEditor.text);
                        cornellBodyEditor.focus = false;
                        root.editingNoteBody = false;
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                        return;
                    }
                    root.forwardWorkspaceShortcut(event, cornellBodyEditor);
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Rectangle {
                    radius: 5
                    color: root.cardDeepBg
                    border.width: 1
                    border.color: root.borderSubtle
                    implicitWidth: 56
                    implicitHeight: 26
                    Text { anchors.centerIn: parent; text: "Cancel"; font.pixelSize: 11; color: root.textSecondary }
                    MouseArea {
                        id: cornellCancelMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.editingNoteBody = false;
                            if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                Qt.callLater(root.workspace.focusPrimarySurface);
                        }
                    }
                }
                Rectangle {
                    objectName: "nexusCornellBodySaveButton"
                    radius: 5
                    color: root.accentColor
                    implicitWidth: 60
                    implicitHeight: 26
                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 11; font.weight: Font.Bold; color: root.onAccentColor }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.service)
                                root.service.saveNoteBodyMarkdown(cornellBodyEditor.text);
                            root.editingNoteBody = false;
                            if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                Qt.callLater(root.workspace.focusPrimarySurface);
                        }
                    }
                }
            }
        }
    }
}

// ── 3.5B Active Recall & Review Schedule Row (when present) ──
RowLayout {
    objectName: "nexusCornellRecallScheduleRow"
    visible: (root.cView.recallQuestions ?? []).length > 0 || (root.cView.reviewSchedule ?? []).length > 0
    Layout.fillWidth: true
    spacing: 12

    Rectangle {
        visible: (root.cView.recallQuestions ?? []).length > 0
        Layout.fillWidth: true
        Layout.preferredWidth: 360
        Layout.alignment: Qt.AlignTop
        implicitHeight: cornellRecallCol.implicitHeight + 20
        radius: 8
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: cornellRecallCol
            anchors.fill: parent
            anchors.margins: 10
            spacing: 4
            Text {
                text: "ACTIVE RECALL · SELF-TEST"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.4
                color: root.accentColor
            }
            Repeater {
                model: root.cView.recallQuestions ?? []
                delegate: Text {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    text: root.renderInlineMarkdownHtml(String(index + 1) + ". " + String(modelData ?? ""))
                    textFormat: Text.RichText
                    font.pixelSize: 13
                    color: root.textPrimary
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    Rectangle {
        visible: (root.cView.reviewSchedule ?? []).length > 0
        Layout.fillWidth: true
        Layout.preferredWidth: 260
        Layout.alignment: Qt.AlignTop
        implicitHeight: cornellReviewCol.implicitHeight + 20
        radius: 8
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: cornellReviewCol
            anchors.fill: parent
            anchors.margins: 10
            spacing: 4
            Text {
                text: "REVIEW SCHEDULE"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.4
                color: root.textSecondary
            }
            Repeater {
                model: root.cView.reviewSchedule ?? []
                delegate: Text {
                    required property var modelData
                    Layout.fillWidth: true
                    text: root.renderInlineMarkdownHtml("• " + String(modelData ?? ""))
                    textFormat: Text.RichText
                    font.pixelSize: 13
                    color: root.textSecondary
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}

// ── 3.6 Footer (`cv-cornell-footer`) ──
GridLayout {
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    columns: width >= 440 ? 3 : 1
    rowSpacing: 6
    Text {
        text: "Cue · Recall · Summarize · Review"
        font.family: Appearance.font.family.monospace
        font.pixelSize: 11
        color: root.textMuted
    }
    Item { Layout.fillWidth: true }
    Text {
        text: String((root.cView.cues ?? []).length) + " Cues · " + cornellCustomView.statusText
        font.family: Appearance.font.family.monospace
        font.pixelSize: 11
        color: root.accentColor
    }
}
}
}
