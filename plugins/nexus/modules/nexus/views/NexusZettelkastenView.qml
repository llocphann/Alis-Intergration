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
    id: zettelkastenCustomView
    readonly property var zettelBodyEditor: zettelBodyEditor
    implicitHeight: Math.max(root.minDocumentSurfaceHeight, zkCol.implicitHeight + 34)
radius: 10
color: root.cardBg
border.width: 1
border.color: root.borderAccent

readonly property string zettelIdText: String(root.zView.zettelId ?? "ZETTEL")
readonly property string zettelTypeText: String(root.zView.zettelType ?? "Permanent")
readonly property string zettelDateText: String(root.zView.date || root.dossier.date || "—")
readonly property string zettelCleanTitle: String(root.zView.cleanTitle || root.doc?.title || "Untitled Slip")
readonly property int zettelConnectionCount: Number(root.zView.connectionCount ?? 0)
readonly property color zettelTypeAccent: {
const low = zettelTypeText.toLowerCase();
if (low.indexOf("literature") >= 0)
    return Qt.rgba(0.796, 0.651, 0.969, 1.0); // #cba6f7
if (low.indexOf("fleeting") >= 0)
    return Qt.rgba(0.980, 0.702, 0.529, 1.0); // #fab387
return root.accentColor;
}

ColumnLayout {
id: zkCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 18
spacing: 14

readonly property int zkRailWidth: Math.max(230, Math.min(310, Math.round((zkCol.width - 14) * 0.30)))

// ── 4.1 Slip Header (`cv-zk-header`) ──
GridLayout {
    columns: width < 680 ? 1 : 2
    columnSpacing: 16
    rowSpacing: 16
    Layout.fillWidth: true

    // Left: `.cv-zk-title-wrap`
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 5

        RowLayout {
            spacing: 8
            Text {
                text: "ATOMIC SLIP"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: zettelkastenCustomView.zettelTypeAccent
            }
            Rectangle {
                objectName: "nexusZettelkastenIdBadge"
                radius: 4
                color: Qt.rgba(zettelkastenCustomView.zettelTypeAccent.r, zettelkastenCustomView.zettelTypeAccent.g, zettelkastenCustomView.zettelTypeAccent.b, 0.16)
                border.width: 1
                border.color: zettelkastenCustomView.zettelTypeAccent
                implicitWidth: zkIdTxt.implicitWidth + 12
                implicitHeight: 22
                Text {
                    id: zkIdTxt
                    anchors.centerIn: parent
                    text: "ID // " + zettelkastenCustomView.zettelIdText
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: zettelkastenCustomView.zettelTypeAccent
                }
            }
        }

        Text {
            objectName: "nexusZettelkastenTitleLabel"
            Layout.fillWidth: true
            text: zettelkastenCustomView.zettelCleanTitle
            font.pixelSize: 24
            font.weight: Font.Bold
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "One note · one idea · meaningful connections"
            font.pixelSize: 13
            color: root.textSecondary
        }
    }

    // Right: `.cv-zk-meta` (3-column metadata: Type, Date, Links)
    GridLayout {
    columns: width < 330 ? 2 : 3
    columnSpacing: 8
    rowSpacing: 8
        Layout.alignment: Qt.AlignTop

        // Type (clickable to cycle Permanent -> Literature -> Fleeting)
        Rectangle {
            objectName: "nexusZettelkastenTypeBadge"
            implicitWidth: 104
            implicitHeight: 46
            radius: 6
            color: zkTypeMouse.containsMouse ? root.cardHoverBg : root.cardDeepBg
            border.width: 1
            border.color: zkTypeMouse.containsMouse ? zettelkastenCustomView.zettelTypeAccent : root.borderSubtle
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 2
                Text { text: "TYPE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                Text {
                    text: zettelkastenCustomView.zettelTypeText
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: zettelkastenCustomView.zettelTypeAccent
                    elide: Text.ElideRight
                }
            }
            MouseArea {
                id: zkTypeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!root.service)
                        return;
                    const cur = zettelkastenCustomView.zettelTypeText.toLowerCase();
                    const next = cur.indexOf("permanent") >= 0 ? "Literature" : (cur.indexOf("literature") >= 0 ? "Fleeting" : "Permanent");
                    root.service.updateNoteFrontmatter({ "type": next });
                }
            }
        }

        // Date
        Rectangle {
            implicitWidth: 104
            implicitHeight: 46
            radius: 6
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 2
                Text { text: "DATE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                Text { text: zettelkastenCustomView.zettelDateText; font.family: Appearance.font.family.monospace; font.pixelSize: 12; color: root.textPrimary; elide: Text.ElideRight }
            }
        }

        // Links
        Rectangle {
            implicitWidth: 104
            implicitHeight: 46
            radius: 6
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 2
                Text { text: "LINKS"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                Text {
                    text: zettelkastenCustomView.zettelConnectionCount > 0
                        ? (String(zettelkastenCustomView.zettelConnectionCount) + " links")
                        : (String((root.doc?.linkedBacklinks ?? []).length) + " backlinks")
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 12
                    color: root.textPrimary
                    elide: Text.ElideRight
                }
            }
        }
    }
}

OrnamentalDivider {}

// ── 4.2 2-Column Slip Body (`cv-zk-body`: 70% Main Column + 30% Rail Column) ──
GridLayout {
    columns: width < 620 ? 1 : 2
    columnSpacing: 14
    rowSpacing: 14
    id: zettelBodyGrid
    objectName: "nexusZettelkastenBodyReadingArea"
    visible: !root.editingNoteBody
    Layout.fillWidth: true

    // Left 70%: `.cv-zk-main` (Core Idea + Content & Elaboration)
    ColumnLayout {
        id: zkMainCol
        objectName: "nexusZettelkastenMainCol"
        Layout.fillWidth: true
        Layout.preferredWidth: Math.max(320, zkCol.width - zkCol.zkRailWidth - 14)
        Layout.minimumWidth: 0
        Layout.alignment: Qt.AlignTop
        spacing: 12

        // CORE IDEA card
        Rectangle {
            objectName: "nexusZettelkastenCoreIdeaCard"
            Layout.fillWidth: true
            implicitHeight: zkCoreCol.implicitHeight + 24
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            // Type-aware 3px left accent bar matching `Zettelkasten.css` (`.cv-zettel-claim`)
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                width: 3
                radius: 2
                color: zettelkastenCustomView.zettelTypeAccent
            }

            ColumnLayout {
                id: zkCoreCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "CORE IDEA"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: zettelkastenCustomView.zettelTypeAccent
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "Click to edit"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        color: root.textMuted
                    }
                }

                Text {
                    id: zkCoreTxt
                    objectName: "nexusZettelkastenCoreIdeaText"
                    Layout.fillWidth: true
                    readonly property string rawCore: String(root.zView.coreIdea || root.dossier.subtitle || "").trim()
                    text: {
                        const _sig = root.themeSignature;
                        if (rawCore.length === 0)
                            return "<span style='color:" + String(root.textMuted) + ";'><i>State the single atomic claim of this slip in 1–2 clear sentences. Click to edit.</i></span>";
                        const cHtml = String(root.zView.coreIdeaRichHtml ?? "").trim();
                        if (cHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(cHtml) && !/\[\[/.test(cHtml))
                            return root.themeRichHtml(cHtml);
                        return root.renderMarkdownBlocksHtml(rawCore);
                    }
                    textFormat: Text.RichText
                    font.pixelSize: 15
                    lineHeight: 1.42
                    color: root.textStrong
                    wrapMode: Text.Wrap
                    onLinkActivated: link => {
                        if (root.service && link.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(link));
                        else if (link.startsWith("http://") || link.startsWith("https://"))
                            Qt.openUrlExternally(link);
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: mouse => {
                    const linkAt = zkCoreTxt.linkAt(mouse.x - 12, mouse.y - 34);
                    if (linkAt && linkAt.length > 0) {
                        if (root.service && linkAt.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(linkAt));
                        else if (linkAt.startsWith("http://") || linkAt.startsWith("https://"))
                            Qt.openUrlExternally(linkAt);
                        return;
                    }
                    zettelBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }

        // CONTENT & ELABORATION card
        Rectangle {
            objectName: "nexusZettelkastenElaborationCard"
            Layout.fillWidth: true
            implicitHeight: Math.max(240, root.minDocumentSurfaceHeight - 280, zkElabCol.implicitHeight + 24)
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: zkElabCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Text {
                    text: "CONTENT & ELABORATION"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.textSecondary
                }

                Text {
                    id: zkElabTxt
                    objectName: "nexusZettelkastenElaborationText"
                    Layout.fillWidth: true
                    readonly property string rawElab: String(root.zView.contentSection ?? "").trim()
                    text: {
                        const _sig = root.themeSignature;
                        if (rawElab.length === 0)
                            return "<span style='color:" + String(root.textMuted) + ";'><i>Explain the reasoning, evidence, or examples supporting the core idea in your own words.</i></span>";
                        const eHtml = String(root.zView.contentRichHtml ?? "").trim();
                        if (eHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(eHtml) && !/\[\[/.test(eHtml))
                            return root.themeRichHtml(eHtml);
                        return root.renderMarkdownBlocksHtml(rawElab);
                    }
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
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: mouse => {
                    const linkAt = zkElabTxt.linkAt(mouse.x - 12, mouse.y - 34);
                    if (linkAt && linkAt.length > 0) {
                        if (root.service && linkAt.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(linkAt));
                        else if (linkAt.startsWith("http://") || linkAt.startsWith("https://"))
                            Qt.openUrlExternally(linkAt);
                        return;
                    }
                    zettelBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }
    }

    // Right 30%: `.cv-zk-rail` (Connections, Sources, Backlinks)
    ColumnLayout {
        id: zkRailCol
        objectName: "nexusZettelkastenRailCol"
        Layout.fillWidth: zettelBodyGrid.columns === 1
        Layout.preferredWidth: zkCol.zkRailWidth
        Layout.minimumWidth: 0
        Layout.maximumWidth: zettelBodyGrid.columns === 1 ? Infinity : zkCol.zkRailWidth
        Layout.alignment: Qt.AlignTop
        spacing: 12

        // CONNECTIONS & CONTEXT
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: zkConnCol.implicitHeight + 24
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: zkConnCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Text {
                    text: "CONNECTIONS & CONTEXT"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }

                Text {
                    id: zkConnTxt
                    objectName: "nexusZettelkastenConnectionsText"
                    Layout.fillWidth: true
                    readonly property string rawConn: String(root.zView.connections || root.zView.connectionsSection || "").trim()
                    text: {
                        const _sig = root.themeSignature;
                        if (rawConn.length === 0)
                            return "<span style='color:" + String(root.textMuted) + ";'><i>Link related slips with [[wikilinks]] under ## Connections.</i></span>";
                        const connHtml = String(root.zView.connectionsRichHtml ?? "").trim();
                        if (connHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(connHtml) && !/\[\[/.test(connHtml))
                            return root.themeRichHtml(connHtml);
                        return root.renderMarkdownBlocksHtml(rawConn);
                    }
                    textFormat: Text.RichText
                    font.pixelSize: 13
                    lineHeight: 1.38
                    color: root.textPrimary
                    wrapMode: Text.Wrap
                    onLinkActivated: link => {
                        if (root.service && link.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(link));
                        else if (link.startsWith("http://") || link.startsWith("https://"))
                            Qt.openUrlExternally(link);
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.IBeamCursor
                onClicked: mouse => {
                    const linkAt = zkConnTxt.linkAt(mouse.x - 12, mouse.y - 34);
                    if (linkAt && linkAt.length > 0) {
                        if (root.service && linkAt.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(linkAt));
                        else if (linkAt.startsWith("http://") || linkAt.startsWith("https://"))
                            Qt.openUrlExternally(linkAt);
                        return;
                    }
                    zettelBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }

        // SOURCES & REFERENCES
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: zkSrcCol.implicitHeight + 24
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: zkSrcCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Text {
                    text: "SOURCES & REFERENCES"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.textSecondary
                }

                Text {
                    id: zkSrcTxt
                    objectName: "nexusZettelkastenSourcesText"
                    Layout.fillWidth: true
                    readonly property string rawSrc: String(root.zView.sources || root.zView.referencesSection || "").trim()
                    text: {
                        const _sig = root.themeSignature;
                        if (rawSrc.length === 0)
                            return "<span style='color:" + String(root.textMuted) + ";'><i>Cite books, papers, or origin notes under ## Sources.</i></span>";
                        const srcHtml = String(root.zView.sourcesRichHtml ?? "").trim();
                        if (srcHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(srcHtml) && !/\[\[/.test(srcHtml))
                            return root.themeRichHtml(srcHtml);
                        return root.renderMarkdownBlocksHtml(rawSrc);
                    }
                    textFormat: Text.RichText
                    font.pixelSize: 13
                    lineHeight: 1.38
                    color: root.textSecondary
                    wrapMode: Text.Wrap
                    onLinkActivated: link => {
                        if (root.service && link.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(link));
                        else if (link.startsWith("http://") || link.startsWith("https://"))
                            Qt.openUrlExternally(link);
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: mouse => {
                    const linkAt = zkSrcTxt.linkAt(mouse.x - 12, mouse.y - 34);
                    if (linkAt && linkAt.length > 0) {
                        if (root.service && linkAt.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(linkAt));
                        else if (linkAt.startsWith("http://") || linkAt.startsWith("https://"))
                            Qt.openUrlExternally(linkAt);
                        return;
                    }
                    zettelBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }

        // LINKED BACKLINKS (`.cv-zk-backlinks` — always visible matching `Zettelkasten.js`)
        Rectangle {
            objectName: "nexusZettelkastenBacklinksCard"
            visible: true
            Layout.fillWidth: true
            implicitHeight: zkBacklinksCol.implicitHeight + 24
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: zkBacklinksCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Text {
                    text: "BACKLINKS (" + String((root.doc?.linkedBacklinks ?? []).length) + ")"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }

                Text {
                    visible: (root.doc?.linkedBacklinks ?? []).length === 0
                    Layout.fillWidth: true
                    text: "No backlinks yet."
                    font.pixelSize: 12
                    font.italic: true
                    color: root.textMuted
                    wrapMode: Text.Wrap
                }

                Repeater {
                    model: root.doc?.linkedBacklinks ?? []
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 26
                        radius: 5
                        color: zkBlMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            text: "↗ " + String(modelData.title || modelData.relPath || "")
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 12
                            color: root.accentColor
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            id: zkBlMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.service && modelData.relPath)
                                    root.service.openFile(String(modelData.relPath), true);
                            }
                        }
                    }
                }
            }
        }
    }
}

// ── 4.3 Inline Click-to-Edit Slip Editor ──
ColumnLayout {
    visible: root.editingNoteBody && root.noteKind === "zettelkasten"
    Layout.fillWidth: true
    spacing: 6

    TextArea {
        id: zettelBodyEditor
        objectName: "nexusZettelkastenBodyEditor"
        Layout.fillWidth: true
        Layout.minimumHeight: 180
        placeholderText: "Write your Zettelkasten atomic idea & connections..."
        placeholderTextColor: root.textMuted
        font.pixelSize: 13
        color: root.textPrimary
        wrapMode: TextEdit.Wrap
        inputMethodHints: Qt.ImhMultiLine
        background: Rectangle { radius: 6; color: root.cardDeepBg; border.width: 1; border.color: root.accentColor }
        Component.onCompleted: text = root.service ? root.service.getNoteBodyMarkdown() : ""
        onVisibleChanged: {
            if (visible) {
                text = root.service ? root.service.getNoteBodyMarkdown() : "";
                Qt.callLater(() => { if (zettelBodyEditor.visible) zettelBodyEditor.forceActiveFocus(); });
            } else if (inputMethodComposing) {
                Qt.inputMethod.commit();
            }
        }
        onActiveFocusChanged: {
            if (!activeFocus && visible && !inputMethodComposing && root.editingNoteBody && root.noteKind === "zettelkasten" && !zettelCancelMouse.containsMouse && !zettelCancelMouse.pressed) {
                if (root.service)
                    root.service.saveNoteBodyMarkdown(zettelBodyEditor.text);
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
                root.service.saveNoteBodyMarkdown(zettelBodyEditor.text);
            zettelBodyEditor.focus = false;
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
                    root.service.saveNoteBodyMarkdown(zettelBodyEditor.text);
                zettelBodyEditor.focus = false;
                root.editingNoteBody = false;
                root.restoreWorkspaceFocus();
                event.accepted = true;
                return;
            }
            root.forwardWorkspaceShortcut(event, zettelBodyEditor);
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        Rectangle {
            radius: 5
            color: root.cardRaisedBg
            border.width: 1
            border.color: root.borderSubtle
            implicitWidth: 56
            implicitHeight: 26
            Text { anchors.centerIn: parent; text: "Cancel"; font.pixelSize: 11; color: root.textSecondary }
            MouseArea {
                id: zettelCancelMouse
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
            objectName: "nexusZettelkastenBodySaveButton"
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
                        root.service.saveNoteBodyMarkdown(zettelBodyEditor.text);
                    root.editingNoteBody = false;
                    if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                        Qt.callLater(root.workspace.focusPrimarySurface);
                }
            }
        }
    }
}

// ── 4.4 Slip Footer (`cv-zk-footer`) ──
GridLayout {
    columns: width < 620 ? 1 : 3
    columnSpacing: 6
    rowSpacing: 6
    objectName: "nexusZettelkastenFooter"
    Layout.fillWidth: true
    Text {
        Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "Zettelkasten · Atomic Note · ID // " + zettelkastenCustomView.zettelIdText
        font.family: Appearance.font.family.monospace
        font.pixelSize: 11
        color: root.textMuted
    }
    Item { Layout.fillWidth: true; visible: parent.columns > 1 }
    Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: zettelkastenCustomView.zettelTypeText + " · " + String(zettelkastenCustomView.zettelConnectionCount) + " connections · " + String((root.doc?.linkedBacklinks ?? []).length) + " backlinks"
        font.family: Appearance.font.family.monospace
        font.pixelSize: 11
        color: zettelkastenCustomView.zettelTypeAccent
    }
}
}
}
