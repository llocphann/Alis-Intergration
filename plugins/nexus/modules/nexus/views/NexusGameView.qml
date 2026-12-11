import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents

ColumnLayout {
    property var hostRoot: null
    readonly property var root: hostRoot
    id: gameCustomView
    readonly property var gameBodyEditor: gameBodyEditor
    spacing: 22

// Game Hero (`cv-game-hero`)
Rectangle {
id: gameHeroCard
Layout.fillWidth: true
implicitHeight: Math.max(300, gameHeroRow.implicitHeight + 44)
radius: 8
color: Qt.tint(root.cardBg, Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.25))
border.width: 1
border.color: root.borderSubtle
clip: true

Image {
    readonly property string rawUrl: String(root.dossier.backdropUrl || root.dossier.posterUrl || "")
    anchors.fill: parent
    visible: rawUrl.length > 0
    source: parent.visible ? rawUrl : ""
    sourceSize: Qt.size(960, 540)
    fillMode: Image.PreserveAspectCrop
    opacity: status === Image.Ready ? 0.30 : 0.0
    asynchronous: true
    cache: false
}

Rectangle {
    anchors.fill: parent
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.90) }
        GradientStop { position: 0.55; color: Qt.rgba(root.cardSubtleBg.r, root.cardSubtleBg.g, root.cardSubtleBg.b, 0.82) }
        GradientStop { position: 1.0; color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.95) }
    }
}

GridLayout {
    id: gameHeroRow
    columns: width >= 600 ? 2 : 1
    columnSpacing: 24
    rowSpacing: 14
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 22

    // 2:3 Cover (`cv-game-cover-shell`)
    Rectangle {
        Layout.preferredWidth: 176
        Layout.preferredHeight: 264
        Layout.alignment: Qt.AlignBottom
        radius: 4
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        Text {
            anchors.centerIn: parent
            visible: gameCoverImg.status !== Image.Ready
            text: "ABYSS"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 12
            font.letterSpacing: 3.2
            color: root.textMuted
        }

        Image {
            id: gameCoverImg
            anchors.fill: parent
            source: visible ? String(root.dossier.posterUrl ?? "") : ""
            sourceSize: Qt.size(480, 640)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }

        // Inner 7px frame (`cv-game-cover-shell::after`)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 7
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.16)
        }
    }

    // Identity (`cv-game-identity`)
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignBottom
        spacing: 10

        Flow {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 6
            Text {
                text: "ABYSSAL GAME DOSSIER"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.letterSpacing: 2.2
                color: root.textMuted
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                objectName: "nexusGameSyncApiButton"
                visible: Boolean(root.service?.metadataSyncFailedByPath?.[String(root.doc?.relPath ?? "")])
                radius: 4
                color: gameSyncHover.containsMouse ? root.cardHoverBg : root.cardRaisedBg
                border.width: 1
                border.color: gameSyncHover.containsMouse ? root.accentColor : root.borderSubtle
                implicitWidth: gameSyncRow.implicitWidth + 14
                implicitHeight: 24
                RowLayout {
                    id: gameSyncRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol { text: "cloud_download"; iconSize: 13; color: root.accentColor }
                    Text {
                        text: "Sync Steam/RAWG"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: root.accentColor
                    }
                }
                MouseArea {
                    id: gameSyncHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.service)
                            root.service.fetchMediaMetadataForCurrentNote();
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: String(root.doc?.title ?? root.dossier.title ?? "")
            font.pixelSize: 28
            font.weight: Font.Bold
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            text: {
                const dev = String(root.dossier.developer || "").trim();
                const pub = String(root.dossier.publisher || "").trim();
                if (dev && pub && dev !== pub) return dev + " · " + pub;
                return dev || pub || "Unknown Studio";
            }
            font.pixelSize: 13
            color: root.textSecondary
            elide: Text.ElideRight
        }

        // Platform chips (`cv-game-chips`)
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: root.gamePlatformList(root.dossier.platform || root.doc?.frontmatter?.platforms || root.doc?.frontmatter?.platform)
                delegate: Rectangle {
                    required property var modelData
                    height: 24
                    width: platChipRow.implicitWidth + 14
                    radius: 4
                    color: Qt.rgba(root.cardRaisedBg.r, root.cardRaisedBg.g, root.cardRaisedBg.b, 0.78)
                    border.width: 1
                    border.color: root.borderSubtle

                    RowLayout {
                        id: platChipRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: modelData.icon
                            iconSize: 14
                            color: root.accentColor
                        }
                        Text {
                            text: modelData.label
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.textSecondary
                        }
                    }
                }
            }
        }

        // 4-column metrics strip (`cv-game-metrics`)
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 2
            implicitHeight: 54
            color: "transparent"

            Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: root.borderSubtle }
            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: root.borderSubtle }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                // Metric 1: STATUS
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        spacing: 3
                        Text {
                            text: "STATUS"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.letterSpacing: 1.5
                            color: root.textMuted
                        }
                        Text {
                            readonly property string st: String(root.dossier.status || "Backlog")
                            text: st
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: st.toLowerCase() === "completed" ? root.accentColor : root.textStrong
                        }
                    }
                }

                Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; Layout.topMargin: 10; Layout.bottomMargin: 10; color: root.borderSubtle }

                // Metric 2: RATING
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        spacing: 3
                        Text {
                            text: "RATING"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.letterSpacing: 1.5
                            color: root.textMuted
                        }
                        Text {
                            readonly property real rv: Number(root.dossier.rating || root.dossier.score || 0)
                            text: rv > 0 ? (String(rv) + "/10") : "—"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }
                }

                Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; Layout.topMargin: 10; Layout.bottomMargin: 10; color: root.borderSubtle }

                // Metric 3: PLAYTIME (Editable on click)
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        spacing: 3
                        Text {
                            text: "PLAYTIME"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.letterSpacing: 1.5
                            color: root.textMuted
                        }
                        Text {
                            visible: !root.editingPlaytime
                            text: String(Number(root.dossier.hoursPlayed || 0)) + "h"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: playtimeMouse.containsMouse ? root.accentColor : root.textStrong
                            MouseArea {
                                id: playtimeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    playtimeInput.text = String(Number(root.dossier.hoursPlayed || 0));
                                    root.editingPlaytime = true;
                                    playtimeInput.forceActiveFocus();
                                    playtimeInput.selectAll();
                                }
                            }
                        }
                        TextField {
                            id: playtimeInput
                            visible: root.editingPlaytime
                            Layout.preferredWidth: 74
                            implicitHeight: 22
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 12
                            color: root.textStrong
                            background: Rectangle {
                                radius: 3
                                color: root.cardDeepBg
                                border.width: 1
                                border.color: root.accentColor
                            }
                            onAccepted: {
                                if (inputMethodComposing)
                                    Qt.inputMethod.commit();
                                const v = Math.max(0, Number(text) || 0);
                                root.editingPlaytime = false;
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "PlaytimeHours": v });
                                root.restoreWorkspaceFocus();
                            }
                            Keys.onEscapePressed: event => {
                                if (inputMethodComposing) {
                                    event.accepted = false;
                                    return;
                                }
                                root.editingPlaytime = false;
                                root.restoreWorkspaceFocus();
                                event.accepted = true;
                            }
                            Keys.onPressed: event => root.forwardWorkspaceShortcut(event, playtimeInput)
                            onEditingFinished: {
                                if (!inputMethodComposing)
                                    root.editingPlaytime = false;
                            }
                        }
                    }
                }

                Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; Layout.topMargin: 10; Layout.bottomMargin: 10; color: root.borderSubtle }

                // Metric 4: RELEASED
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        spacing: 3
                        Text {
                            text: "RELEASED"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.letterSpacing: 1.5
                            color: root.textMuted
                        }
                        Text {
                            text: String(root.dossier.releaseDate || root.dossier.year || "TBA")
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: root.textStrong
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Completion bar (`cv-game-completion`)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "COMPLETION"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    font.letterSpacing: 1.4
                    color: root.textMuted
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: !root.editingCompletion
                    text: String(Math.max(0, Math.min(100, Number(root.dossier.completion || 0)))) + "%"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: compMouse.containsMouse ? root.accentColor : root.textStrong
                    MouseArea {
                        id: compMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            compInput.text = String(Math.max(0, Math.min(100, Number(root.dossier.completion || 0))));
                            root.editingCompletion = true;
                            compInput.forceActiveFocus();
                            compInput.selectAll();
                        }
                    }
                }
                TextField {
                    id: compInput
                    visible: root.editingCompletion
                    Layout.preferredWidth: 56
                    implicitHeight: 20
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    color: root.textStrong
                    background: Rectangle {
                        radius: 3
                        color: root.cardDeepBg
                        border.width: 1
                        border.color: root.accentColor
                    }
                    onAccepted: {
                        if (inputMethodComposing)
                            Qt.inputMethod.commit();
                        const v = Math.max(0, Math.min(100, Math.round(Number(text) || 0)));
                        root.editingCompletion = false;
                        if (root.service)
                            root.service.updateNoteFrontmatter({ "Completion": v });
                        root.restoreWorkspaceFocus();
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        root.editingCompletion = false;
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                    }
                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, compInput)
                    onEditingFinished: {
                        if (!inputMethodComposing)
                            root.editingCompletion = false;
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 4
                radius: 2
                color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.85)
                clip: true

                Rectangle {
                    readonly property real pct: Math.max(0, Math.min(1, Number(root.dossier.completion || 0) / 100.0))
                    width: parent.width * pct
                    height: parent.height
                    radius: 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: root.ccStop(9) }
                        GradientStop { position: 1.0; color: root.accentColor }
                    }
                }
            }
        }
    }
}
}

// Main 2-Column Game Layout (`cv-game-layout`: Left Personal Log Journal + Right Dossier Sidebar)
GridLayout {
columns: width >= 660 ? 2 : 1
Layout.fillWidth: true
Layout.minimumWidth: 0
columnSpacing: 24
rowSpacing: 16

// Left Column: PERSONAL LOG / Journal (`cv-game-journal`)
ColumnLayout {
    Layout.fillWidth: true
    Layout.preferredWidth: 640
    Layout.alignment: Qt.AlignTop
    spacing: 12

    // Section Head (`cv-game-section-head--outer`)
    RowLayout {
        Layout.fillWidth: true
        spacing: 12
        ColumnLayout {
            spacing: 2
            Text {
                text: "PERSONAL LOG"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 9
                font.letterSpacing: 2.0
                color: root.textMuted
            }
            Text {
                text: "Journal"
                font.pixelSize: 18
                font.weight: Font.Bold
                color: root.textStrong
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: root.borderSubtle
        }
    }

    // Ruled Paper Sheet (`cv-game-log cv-game-paper`)
    Rectangle {
        id: gamePaperCard
        objectName: "nexusGamePaperCard"
        readonly property int minPaperHeight: Math.max(380, root.minDocumentSurfaceHeight - gameHeroCard.implicitHeight - 66)
        Layout.fillWidth: true
        implicitHeight: Math.max(minPaperHeight, gamePaperCol.implicitHeight + 36)
        radius: 9
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        // Subtle notebook lines matching Viewing Notes
        Canvas {
            anchors.fill: parent
            opacity: 0.25
            readonly property color _ruleColor: root.borderSubtle
            on_RuleColorChanged: if (visible) requestPaint()
            onWidthChanged: if (visible) requestPaint()
            onHeightChanged: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.strokeStyle = root.borderSubtle;
                ctx.lineWidth = 1;
                for (let y = 52; y < height - 12; y += 26) {
                    ctx.beginPath();
                    ctx.moveTo(14, y);
                    ctx.lineTo(width - 14, y);
                    ctx.stroke();
                }
            }
        }

        ColumnLayout {
            id: gamePaperCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 18
            anchors.bottomMargin: 18
            spacing: 8

            // Paper header (`cv-game-paper-head`)
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "YOUR NOTES"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    font.letterSpacing: 1.8
                    color: root.textMuted
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: root.editingNoteBody ? "Editing · Esc to finish" : "Click prose · Edit mode"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    color: (editProseMouse.containsMouse || root.editingNoteBody) ? root.accentColor : root.textMuted
                    MouseArea {
                        id: editProseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.editingNoteBody) {
                                if (root.service)
                                    root.service.saveNoteBodyMarkdown(gameBodyEditor.text);
                                root.editingNoteBody = false;
                            } else {
                                gameBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                root.editingNoteBody = true;
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: root.borderSubtle
            }

            // Reading Mode (Default): Rendered markdown blocks (`## Personal Log`, `## Mechanics`, `## Story & World`, `## Memorable Moments`)
            Item {
                id: gameBodyReadingArea
                objectName: "nexusGameBodyReadingArea"
                visible: !root.editingNoteBody
                Layout.fillWidth: true
                implicitHeight: Math.max(240, gamePaperCard.minPaperHeight - 76, gameReadingBlocksCol.implicitHeight + 12)

                ColumnLayout {
                    id: gameReadingBlocksCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    spacing: 8

                    Repeater {
                        model: root.doc?.blocks ?? []
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            readonly property string rawTxt: String(modelData?.text ?? "").trim()
                            visible: rawTxt.length > 0
                                     && !rawTxt.includes("Custom_Views/")
                                     && !root.isSyntheticSynopsisBlock(modelData)
                                     && !(modelData?.kind === "heading" && Number(modelData?.level ?? 1) === 1)
                            implicitHeight: visible ? gameProseBlkCol.implicitHeight + (modelData?.kind === "heading" ? 12 : 4) : 0

                            ColumnLayout {
                                id: gameProseBlkCol
                                width: parent.width
                                anchors.bottom: parent.bottom
                                spacing: 4

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData?.kind === "bullet"
                                        ? ("•  " + (modelData?.richHtml ? root.themeRichHtml(modelData.richHtml) : String(modelData?.text || "")))
                                        : (modelData?.richHtml ? root.themeRichHtml(modelData.richHtml) : String(modelData?.text || ""))
                                    textFormat: modelData?.richHtml ? Text.RichText : Text.PlainText
                                    font.family: modelData?.kind === "heading" ? Appearance.font.family.monospace : Appearance.font.family.main
                                    font.pixelSize: modelData?.kind === "heading" ? 12 : 13
                                    font.weight: modelData?.kind === "heading" ? Font.Bold : Font.Normal
                                    font.letterSpacing: modelData?.kind === "heading" ? 1.5 : 0
                                    font.capitalization: modelData?.kind === "heading" ? Font.AllUppercase : Font.MixedCase
                                    color: modelData?.kind === "heading" ? root.accentColor : root.textPrimary
                                    wrapMode: Text.Wrap
                                    onLinkActivated: link => {
                                        if (root.service && link.startsWith("wikilink:"))
                                            root.service.followWikilink(root._decodeWikilinkHref(link));
                                    }
                                }

                                Rectangle {
                                    visible: modelData?.kind === "heading"
                                    Layout.fillWidth: true
                                    implicitHeight: 1
                                    color: root.borderSubtle
                                }
                            }
                        }
                    }

                    Text {
                        visible: {
                            const blks = root.doc?.blocks ?? [];
                            for (let i = 0; i < blks.length; ++i) {
                                const b = blks[i];
                                const rt = String(b?.text ?? "").trim();
                                if (rt.length > 0 && !rt.includes("Custom_Views/") && !root.isSyntheticSynopsisBlock(b) && !(b?.kind === "heading" && Number(b?.level ?? 1) === 1))
                                    return false;
                            }
                            return true;
                        }
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        text: "Click to write your personal log, mechanics notes, and memorable moments..."
                        font.pixelSize: 12
                        font.italic: true
                        color: root.textMuted
                        wrapMode: Text.Wrap
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: {
                        gameBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                        root.editingNoteBody = true;
                    }
                }
            }

            // Editing Mode (Activated on Click)
            ColumnLayout {
                visible: root.editingNoteBody && root.noteKind === "game"
                Layout.fillWidth: true
                spacing: 8

                TextArea {
                    id: gameBodyEditor
                    objectName: "nexusGameBodyEditor"
                    Layout.fillWidth: true
                    Layout.minimumHeight: 260
                    placeholderText: "Write your game journal & notes here..."
                    placeholderTextColor: root.textMuted
                    color: root.textPrimary
                    font.family: Appearance.font.family.main
                    font.pixelSize: 13
                    wrapMode: TextEdit.Wrap
                    inputMethodHints: Qt.ImhMultiLine
                    background: Item {}
                    Component.onCompleted: text = root.service ? root.service.getNoteBodyMarkdown() : ""
                    onVisibleChanged: {
                        if (visible) {
                            text = root.service ? root.service.getNoteBodyMarkdown() : "";
                            Qt.callLater(() => { if (gameBodyEditor.visible) gameBodyEditor.forceActiveFocus(); });
                        } else if (inputMethodComposing) {
                            Qt.inputMethod.commit();
                        }
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus && visible && !inputMethodComposing && root.editingNoteBody && root.noteKind === "game" && !gameCancelBtnMouse.containsMouse && !gameCancelBtnMouse.pressed) {
                            if (root.service)
                                root.service.saveNoteBodyMarkdown(gameBodyEditor.text);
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
                            root.service.saveNoteBodyMarkdown(gameBodyEditor.text);
                        gameBodyEditor.focus = false;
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
                                root.service.saveNoteBodyMarkdown(gameBodyEditor.text);
                            gameBodyEditor.focus = false;
                            root.editingNoteBody = false;
                            root.restoreWorkspaceFocus();
                            event.accepted = true;
                            return;
                        }
                        root.forwardWorkspaceShortcut(event, gameBodyEditor);
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        radius: 5
                        color: root.cardRaisedBg
                        border.width: 1
                        border.color: root.borderSubtle
                        implicitWidth: gameCancelBtnTxt.implicitWidth + 16
                        implicitHeight: 24
                        Text {
                            id: gameCancelBtnTxt
                            anchors.centerIn: parent
                            text: "Cancel"
                            font.pixelSize: 10
                            color: root.textSecondary
                        }
                        MouseArea {
                            id: gameCancelBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.editingNoteBody = false
                        }
                    }
                    Rectangle {
                        objectName: "nexusGameBodySaveButton"
                        radius: 5
                        color: root.accentColor
                        implicitWidth: gameSaveBtnTxt.implicitWidth + 16
                        implicitHeight: 24
                        Text {
                            id: gameSaveBtnTxt
                            anchors.centerIn: parent
                            text: "Save Notes"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.onAccentColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.service)
                                    root.service.saveNoteBodyMarkdown(gameBodyEditor.text);
                                root.editingNoteBody = false;
                            }
                        }
                    }
                }
            }
        }
    }
}

// Right Column: Sticky Dossier Sidebar (`cv-game-dossier`)
Rectangle {
    Layout.fillWidth: true
    Layout.preferredWidth: 300
    Layout.minimumWidth: 0
    Layout.maximumWidth: parent.columns === 1 ? Infinity : 330
    Layout.alignment: Qt.AlignTop
    implicitHeight: gameDossierCol.implicitHeight + 36
    radius: 6
    color: Qt.tint(root.cardSubtleBg, Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.35))
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        id: gameDossierCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 18
        spacing: 16

        // 1. DOSSIER Summary
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Text {
                text: "DOSSIER"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.textMuted
            }
            Text {
                Layout.fillWidth: true
                text: String(root.dossier.plot || root.doc?.frontmatter?.description || "No summary recorded yet.")
                font.family: Appearance.font.family.monospace
                font.pixelSize: 12
                color: root.textPrimary
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignJustify
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

        // 2. PLAY STATUS (2x3 Interactive Grid)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                text: "PLAY STATUS"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.textMuted
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 6
                columnSpacing: 6
                Repeater {
                    model: ["Backlog", "Playing", "Completed", "Paused", "Dropped", "Wishlist"]
                    delegate: Rectangle {
                        required property string modelData
                        readonly property bool isActive: String(root.dossier.status || "Backlog").toLowerCase() === modelData.toLowerCase()
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 4
                        color: isActive
                            ? Qt.tint(root.cardRaisedBg, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22))
                            : (gStatusMouse.containsMouse ? root.cardHoverBg : root.cardBg)
                        border.width: 1
                        border.color: isActive ? root.accentColor : (gStatusMouse.containsMouse ? root.ccStop(8) : root.borderSubtle)

                        Text {
                            anchors.centerIn: parent
                            text: modelData.toUpperCase()
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.weight: isActive ? Font.Bold : Font.Medium
                            font.letterSpacing: 0.8
                            color: isActive ? root.textStrong : root.textSecondary
                        }
                        MouseArea {
                            id: gStatusMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "Status": modelData });
                            }
                        }
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

        // 3. YOUR RATING (`cv-game-rating` — 10 numbered buttons 1..10 matching Game.js renderRating)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "YOUR RATING"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.8
                    color: root.textMuted
                }
                Item { Layout.fillWidth: true }
                Text {
                    readonly property real rv: Number(root.dossier.rating || 0)
                    text: rv > 0 ? (String(rv) + "/10") : "Unrated"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    color: root.textSecondary
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: 10
                    delegate: Rectangle {
                        required property int index
                        readonly property int scoreVal: index + 1
                        readonly property real curRating: Number(root.dossier.rating || 0)
                        readonly property bool isActive: scoreVal <= Math.round(curRating)
                        Layout.fillWidth: true
                        implicitHeight: 26
                        radius: 4
                        color: isActive
                            ? Qt.tint(root.cardRaisedBg, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.24))
                            : (rateBtnMouse.containsMouse ? root.cardHoverBg : root.cardBg)
                        border.width: 1
                        border.color: isActive ? root.accentColor : (rateBtnMouse.containsMouse ? root.ccStop(8) : root.borderSubtle)

                        Text {
                            anchors.centerIn: parent
                            text: String(scoreVal)
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            font.weight: isActive ? Font.Bold : Font.Medium
                            color: isActive ? root.textStrong : (rateBtnMouse.containsMouse ? root.textPrimary : root.textMuted)
                        }

                        MouseArea {
                            id: rateBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.service) return;
                                const nextVal = Math.abs(curRating - scoreVal) < 0.01 ? 0 : scoreVal;
                                root.service.updateNoteFrontmatter({ "Rating": nextVal });
                            }
                        }
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

        // 4. METADATA Definition List (`cv-game-dl` with platform icon chips `cv-game-dd--icons`)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Text {
                text: "METADATA"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.textMuted
            }

            Repeater {
                model: {
                    const rows = [];
                    const fm = root.doc?.frontmatter ?? ({});
                    const pushRow = (k, v) => {
                        const s = String(v ?? "").trim();
                        if (s.length > 0 && s !== "0") rows.push({ key: k, val: s });
                    };
                    pushRow("Platforms", root.dossier.platform || fm.platforms || fm.platform);
                    pushRow("Developer", root.dossier.developer || fm.developers || fm.developer);
                    pushRow("Publisher", root.dossier.publisher || fm.publishers || fm.publisher);
                    pushRow("Genres", root.dossier.genre || fm.genres || fm.genre);
                    pushRow("Released", root.dossier.releaseDate || root.dossier.year || fm.releasedate);
                    pushRow("Metacritic", root.dossier.metacritic || fm.metacritic);
                    pushRow("Store", root.dossier.store || fm.store);
                    pushRow("Source", root.dossier.source || fm.source);
                    if (Number(root.dossier.achievementsTotal || 0) > 0) {
                        pushRow("Achievements", String(Number(root.dossier.achievementsEarned || 0)) + " / " + String(Number(root.dossier.achievementsTotal)));
                    }
                    return rows;
                }
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 4
                    readonly property var platIcons: modelData.key === "Platforms" ? root.gamePlatformList(modelData.val) : []
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text {
                            Layout.preferredWidth: 88
                            Layout.alignment: Qt.AlignVCenter
                            text: modelData.key
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: root.textMuted
                        }
                        Item { Layout.fillWidth: true; visible: platIcons.length > 0 }
                        Row {
                            visible: platIcons.length > 0
                            spacing: 5
                            Repeater {
                                model: platIcons
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 24
                                    height: 24
                                    radius: 4
                                    color: root.cardBg
                                    border.width: 1
                                    border.color: root.borderSubtle
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.icon
                                        iconSize: 13
                                        color: root.textSecondary
                                    }
                                    MouseArea {
                                        id: metaPlatHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                    }
                                    StyledToolTip {
                                        useParentHover: false
                                        extraVisibleCondition: metaPlatHover.containsMouse
                                        text: modelData.label
                                    }
                                }
                            }
                        }
                        Text {
                            visible: platIcons.length === 0
                            Layout.fillWidth: true
                            text: modelData.val
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 12
                            color: root.textPrimary
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.Wrap
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Qt.rgba(root.borderSubtle.r, root.borderSubtle.g, root.borderSubtle.b, 0.5)
                    }
                }
            }
        }

        // 5. EXTERNAL RECORDS (`cv-game-links`)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            readonly property var extLinks: {
                const out = [];
                const fm = root.doc?.frontmatter ?? ({});
                const stUrl = String(root.dossier.storeUrl || fm.storeurl || "").trim();
                const webUrl = String(root.dossier.websiteUrl || fm.website || "").trim();
                const srcUrl = String(root.dossier.sourceUrl || fm.sourceurl || "").trim();
                if (stUrl.startsWith("http")) out.push({ label: String(root.dossier.store || "Store") + " ↗", url: stUrl });
                if (webUrl.startsWith("http")) out.push({ label: "Official website ↗", url: webUrl });
                if (srcUrl.startsWith("http")) out.push({ label: "Metadata source ↗", url: srcUrl });
                return out;
            }
            visible: extLinks.length > 0

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

            Text {
                text: "EXTERNAL RECORDS"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.textMuted
            }

            Repeater {
                model: parent.extLinks
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 26
                    radius: 4
                    color: extLinkMouse.containsMouse ? root.cardHoverBg : "transparent"
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        text: modelData.label
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        color: extLinkMouse.containsMouse ? root.accentColor : root.textSecondary
                    }
                    MouseArea {
                        id: extLinkMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Qt.openUrlExternally(modelData.url)
                    }
                }
            }
        }
    }
}
}
}
