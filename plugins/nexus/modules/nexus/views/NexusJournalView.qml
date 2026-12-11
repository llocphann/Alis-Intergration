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
    id: journalCustomView
    readonly property var weightInputField: weightInputField
    readonly property var dailyLogEditor: dailyLogEditor
    implicitHeight: Math.max(root.minDocumentSurfaceHeight, journalMainCol.implicitHeight + 36)
radius: 10
color: root.cardSubtleBg
border.width: 1
border.color: root.borderAccent

onVisibleChanged: {
if (visible && root.service) {
    if (HostServices.Weather && typeof HostServices.Weather.getData === "function")
        HostServices.Weather.getData();
    if (String(root.jView.weather ?? "").trim().length === 0 && String(root.service.alisWeatherSummary ?? "").trim().length > 0)
        Qt.callLater(() => { if (root.service && root.noteKind === "journal") root.service.fetchWeatherForCurrentJournal(); });
}
}

ColumnLayout {
id: journalMainCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 18
spacing: 14

// 2.1 Top Masthead: `JOURNAL` (left) | `NOVEMBER · 2026` (right)
RowLayout {
    Layout.fillWidth: true
    Text {
        text: "JOURNAL"
        font.pixelSize: 10
        font.weight: Font.Bold
        font.letterSpacing: 2.4
        color: root.accentColor
    }
    Item { Layout.fillWidth: true }
    Text {
        text: String(root.jView.monthName ?? "November").toUpperCase() + "  ·  " + String(root.jView.year ?? "2026")
        font.pixelSize: 10
        font.weight: Font.Medium
        font.letterSpacing: 1.6
        color: root.textMuted
    }
}

Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

// 2.2 Date Lockup (Left) + Thought for the Day & Prev/Today/Next (Right)
GridLayout {
    columns: width < 560 ? 1 : 2
    columnSpacing: 24
    rowSpacing: 24
    id: jTopDateRow
    Layout.fillWidth: true

    // Left: FRIDAY + Giant 06 + November / 2026
    ColumnLayout {
        Layout.alignment: Qt.AlignTop
        spacing: 2

        Text {
            text: String(root.jView.weekday ?? "Friday").toUpperCase()
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 2.2
            color: root.accentColor
        }

        RowLayout {
            spacing: 14
            Text {
                readonly property int dayNum: Number(root.jView.day ?? 6)
                text: dayNum < 10 ? ("0" + String(dayNum)) : String(dayNum)
                font.pixelSize: 56
                font.weight: Font.Black
                color: root.textStrong
            }
            ColumnLayout {
                spacing: 2
                Text {
                    text: String(root.jView.monthName ?? "November")
                    font.pixelSize: 15
                    font.weight: Font.Medium
                    color: root.textSecondary
                }
                Text {
                    text: String(root.jView.year ?? "2026")
                    font.pixelSize: 12
                    font.family: Appearance.font.family.monospace
                    color: root.textMuted
                }
            }
        }
    }

    // Right: Thought for the Day quote + Prev / Today / Next buttons
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 2
                Layout.fillHeight: true
                Layout.minimumHeight: 48
                color: root.accentColor
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "“  THOUGHT FOR THE DAY"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.5
                    color: root.accentColor
                }

                Text {
                    Layout.fillWidth: true
                    text: String(root.jView.quoteText || root.jView.quote || "Discipline equals freedom.")
                    font.pixelSize: 12
                    font.italic: true
                    color: root.textPrimary
                    wrapMode: Text.Wrap
                }

                Text {
                    text: "— " + String(root.jView.quoteAuthor || "Stoic")
                    font.pixelSize: 10
                    color: root.textMuted
                }
            }
        }

        // ‹ Previous | Today | Next › buttons aligned right
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Item { Layout.fillWidth: true }

            Repeater {
                model: [
                    { "label": "‹ Previous", "action": "prev" },
                    { "label": "Today", "action": "today" },
                    { "label": "Next ›", "action": "next" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    radius: 5
                    color: jNavMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                    border.width: 1
                    border.color: jNavMouse.containsMouse ? root.accentColor : root.borderSubtle
                    implicitWidth: jNavTxt.implicitWidth + 16
                    implicitHeight: 22

                    Text {
                        id: jNavTxt
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: jNavMouse.containsMouse ? root.accentColor : root.textSecondary
                    }
                    MouseArea {
                        id: jNavMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.service)
                                return;
                            if (modelData.action === "today") {
                                root.service.openDailyNote();
                            } else if (modelData.action === "prev") {
                                const p = String(root.jView.prevJournalPath ?? "");
                                if (p.length > 0)
                                    root.service.openFile(p, true);
                                else if (String(root.jView.prevDateIso ?? "").length > 0)
                                    root.service.openOrCreateJournalByDate(String(root.jView.prevDateIso));
                            } else if (modelData.action === "next") {
                                const n = String(root.jView.nextJournalPath ?? "");
                                if (n.length > 0)
                                    root.service.openFile(n, true);
                                else if (String(root.jView.nextDateIso ?? "").length > 0)
                                    root.service.openOrCreateJournalByDate(String(root.jView.nextDateIso));
                            }
                        }
                    }
                }
            }
        }
    }
}

// 2.3 DAILY SNAPSHOT: 3 Simultaneous Side-by-Side Columns (SCHEDULE | TRAINING | CARDIO) — Clean Auto-Theming surface without grey backgrounds
Rectangle {
    id: jSnapshotCard
    objectName: "nexusJournalSnapshotCard"
    Layout.fillWidth: true
    implicitHeight: snapInnerCol.implicitHeight + 24
    radius: 8
    color: root.cardSubtleBg
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        id: snapInnerCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "DAILY SNAPSHOT"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.6
                color: root.accentColor
            }
            Item { Layout.fillWidth: true }
            Text {
                text: "Compact daily context"
                font.pixelSize: 10
                font.italic: true
                color: root.textMuted
            }
        }

        GridLayout {
    columns: width < 600 ? 1 : 3
    columnSpacing: 10
    rowSpacing: 10
            Layout.fillWidth: true

            // Pane 1: SCHEDULE
            Rectangle {
                id: jSchedulePane
                objectName: "nexusJournalSchedulePane"
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                implicitHeight: schedPaneCol.implicitHeight + 18
                radius: 6
                color: "transparent"
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    id: schedPaneCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 9
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "SCHEDULE"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.2; color: root.textSecondary }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: String((root.jPlannerRows ?? []).length) + " items"
                            font.pixelSize: 9
                            font.family: Appearance.font.family.monospace
                            color: root.textMuted
                        }
                    }

                    Repeater {
                        model: (root.jPlannerRows ?? []).slice(0, 6)
                        delegate: RowLayout {
                            required property var modelData
                            readonly property bool _isSeq: Array.isArray(modelData)
                                || (modelData !== null && modelData !== undefined && typeof modelData.length === "number" && modelData.time === undefined && modelData.activity === undefined)
                            readonly property string timeStr: _isSeq
                                ? String(modelData[0] ?? "")
                                : String(modelData?.time ?? modelData?.slot ?? "")
                            readonly property string activityStr: root.stripPlainMarkdown(_isSeq
                                ? String(modelData[1] ?? "")
                                : String(modelData?.activity ?? modelData?.title ?? modelData?.text ?? ""))
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.preferredWidth: 84
                                text: timeStr
                                font.pixelSize: 10
                                font.family: Appearance.font.family.monospace
                                color: root.accentColor
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: activityStr
                                font.pixelSize: 10
                                color: root.textPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Text {
                        visible: (root.jPlannerRows ?? []).length === 0
                        text: "No events scheduled in Weekly Planner"
                        font.pixelSize: 9
                        font.italic: true
                        color: root.textMuted
                    }

                    Text {
                        visible: (root.jPlannerRows ?? []).length > 6
                        text: "+" + String((root.jPlannerRows ?? []).length - 6) + " more"
                        font.pixelSize: 9
                        font.italic: true
                        color: root.textMuted
                    }
                }
            }

            // Pane 2: TRAINING
            Rectangle {
                id: jTrainingPane
                objectName: "nexusJournalTrainingPane"
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                implicitHeight: trainPaneCol.implicitHeight + 18
                radius: 6
                color: "transparent"
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    id: trainPaneCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 9
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "TRAINING"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.2; color: root.textSecondary }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: String((root.jSchedule.exerciseRows ?? []).length) + " items"
                            font.pixelSize: 9
                            font.family: Appearance.font.family.monospace
                            color: root.textMuted
                        }
                    }

                    Repeater {
                        model: (root.jSchedule.exerciseRows ?? []).slice(0, 6)
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            objectName: "nexusJournalTrainingRow_" + String(index)
                            readonly property bool _isSeq: Array.isArray(modelData)
                                || (modelData !== null && modelData !== undefined && typeof modelData.length === "number" && modelData.exercise === undefined && modelData.name === undefined)
                            readonly property string exName: root.stripPlainMarkdown(_isSeq
                                ? String(modelData[0] ?? "")
                                : String(modelData?.exercise ?? modelData?.name ?? ""))
                            readonly property string exReps: _isSeq
                                ? String(modelData[1] ?? "")
                                : String(modelData?.reps ?? "")
                            readonly property string exSets: _isSeq
                                ? String(modelData[2] ?? "")
                                : String(modelData?.sets ?? "")
                            readonly property string exEquip: root.stripPlainMarkdown(_isSeq
                                ? String(modelData[3] ?? "")
                                : String(modelData?.equipment ?? ""))
                            readonly property string setsRepsLabel: {
                                if (exSets.length > 0 && exReps.length > 0)
                                    return exSets + "×" + exReps;
                                return exReps.length > 0 ? exReps : exSets;
                            }
                            Layout.fillWidth: true
                            spacing: 6
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    objectName: "nexusJournalTrainingExerciseName_" + String(index)
                                    Layout.fillWidth: true
                                    text: exName
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: root.textPrimary
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: exEquip.length > 0
                                    text: exEquip
                                    font.pixelSize: 9
                                    color: root.textMuted
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                id: repBadge
                                objectName: "nexusJournalTrainingSetsReps_" + String(index)
                                visible: setsRepsLabel.length > 0
                                text: setsRepsLabel
                                font.pixelSize: 9
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.Bold
                                color: root.accentColor
                            }
                        }
                    }

                    Text {
                        visible: (root.jSchedule.exerciseRows ?? []).length === 0
                        text: "No training logged"
                        font.pixelSize: 9
                        font.italic: true
                        color: root.textMuted
                    }
                }
            }

            // Pane 3: CARDIO
            Rectangle {
                id: jCardioPane
                objectName: "nexusJournalCardioPane"
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                implicitHeight: cardioPaneCol.implicitHeight + 18
                radius: 6
                color: "transparent"
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    id: cardioPaneCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 9
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "CARDIO"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.2; color: root.textSecondary }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: String((root.jSchedule.cardioRows ?? []).length) + " items"
                            font.pixelSize: 9
                            font.family: Appearance.font.family.monospace
                            color: root.textMuted
                        }
                    }

                    Repeater {
                        model: (root.jSchedule.cardioRows ?? []).slice(0, 6)
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            objectName: "nexusJournalCardioRow_" + String(index)
                            readonly property bool _isSeq: Array.isArray(modelData)
                                || (modelData !== null && modelData !== undefined && typeof modelData.length === "number" && modelData.exercise === undefined && modelData.activity === undefined && modelData.name === undefined)
                            readonly property string cardioName: root.stripPlainMarkdown(_isSeq
                                ? String(modelData[0] ?? "")
                                : String(modelData?.exercise ?? modelData?.activity ?? modelData?.name ?? ""))
                            readonly property string cardioDuration: _isSeq
                                ? String(modelData[1] ?? "")
                                : String(modelData?.duration ?? "")
                            readonly property string cardioIntensity: _isSeq
                                ? String(modelData[2] ?? "")
                                : String(modelData?.intensity ?? "")
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                objectName: "nexusJournalCardioName_" + String(index)
                                Layout.fillWidth: true
                                text: cardioName
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: root.textPrimary
                                elide: Text.ElideRight
                            }
                            Text {
                                visible: cardioDuration.length > 0
                                text: cardioDuration
                                font.pixelSize: 9
                                font.family: Appearance.font.family.monospace
                                color: root.accentColor
                            }
                            Text {
                                visible: cardioIntensity.length > 0
                                text: cardioIntensity
                                font.pixelSize: 9
                                color: root.textMuted
                            }
                        }
                    }

                    Text {
                        visible: (root.jSchedule.cardioRows ?? []).length === 0
                        text: "No cardio logged"
                        font.pixelSize: 9
                        font.italic: true
                        color: root.textMuted
                    }
                }
            }
        }
    }
}

// 2.4 2-Column Body: Left `DAILY FOLIO` Lined Paper Card + Right `STATE / WEATHER / TAGS / REFLECTION / HEALTH / ON THIS DAY / ARCHIVE`
GridLayout {
    columns: width < 700 ? 1 : 2
    columnSpacing: 16
    rowSpacing: 16
    id: journalBodyGrid
    Layout.fillWidth: true

    // Left: DAILY FOLIO lined notebook card (expands to fill bottom viewport space)
    Rectangle {
        id: jDailyFolioCard
        objectName: "nexusJournalDailyFolioCard"
        readonly property int minFolioHeight: Math.max(
            440,
            root.minDocumentSurfaceHeight - jTopDateRow.implicitHeight - jSnapshotCard.implicitHeight - 96
        )
        Layout.fillWidth: true
        Layout.preferredWidth: 620
        Layout.alignment: Qt.AlignTop
        implicitHeight: Math.max(minFolioHeight, jRightRailCard.implicitHeight, folioCol.implicitHeight + 32)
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
            id: folioCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 10

            GridLayout {
    columns: width < 360 ? 1 : 3
    columnSpacing: 6
    rowSpacing: 6
                Layout.fillWidth: true
                Text {
                    text: "DAILY FOLIO"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.6
                    color: root.textMuted
                }
                Item { Layout.fillWidth: true; visible: parent.columns > 1 }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.journalEditingDailyLog
                        ? "Editing · Esc to finish"
                        : (String(root.jView.weekday ?? "Friday") + " · " + String(root.jView.monthName ?? "November") + " " + String(root.jView.day ?? "6") + " · Click to edit")
                    font.pixelSize: 10
                    font.italic: !root.journalEditingDailyLog
                    color: root.journalEditingDailyLog ? root.accentColor : root.textMuted
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.journalEditingDailyLog) {
                                if (root.service && dailyLogEditor.text !== String(root.jView.dailyLogText ?? ""))
                                    root.service.saveJournalDailyLog(dailyLogEditor.text);
                                root.journalEditingDailyLog = false;
                                if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                    Qt.callLater(root.workspace.focusPrimarySurface);
                            } else {
                                dailyLogEditor.text = String(root.jView.dailyLogText ?? "");
                                root.journalEditingDailyLog = true;
                            }
                        }
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Daily Log"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                color: root.textPrimary
            }

            OrnamentalDivider {}

            // Reading Mode (Default): Click anywhere on the Daily Log prose to switch to Editing Mode
            Item {
                id: dailyLogReadingArea
                objectName: "nexusJournalDailyLogReadingArea"
                visible: !root.journalEditingDailyLog
                Layout.fillWidth: true
                Layout.minimumHeight: Math.max(300, jDailyFolioCard.minFolioHeight - 108, jRightRailCard.implicitHeight - 108)
                implicitHeight: Math.max(300, jDailyFolioCard.minFolioHeight - 108, jRightRailCard.implicitHeight - 108, dailyLogReadingText.implicitHeight + 24)

                Text {
                    id: dailyLogReadingText
                    objectName: "nexusJournalDailyLogReadingText"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 4
                    readonly property string rawLogText: String(root.jView.dailyLogText ?? "")
                        .replace(/^\s*#{1,6}\s*(?:daily\s+log|notes\s*(?:&|and)\s*log)\s*\n?/i, "")
                        .trim()
                    readonly property string renderedLogHtml: {
                        const _sig = root.themeSignature;
                        if (rawLogText.length === 0)
                            return "";
                        const rustHtml = String(root.jView.dailyLogRichHtml ?? "").trim();
                        const hasUnparsedBlockSyntax = /(^|>|\n)\s*#{1,6}\s+/m.test(rustHtml)
                            || /(^|>|\n)\s*[-*+]\s*($|\n|<)/m.test(rustHtml)
                            || /(^|>|\n)\s*[-*+]\s+\[[ xX]\]/m.test(rustHtml)
                            || />\s*(?:Notes\s*(?:&amp;|&|and)\s*Log|Daily\s+Log)\s*<\/span>/i.test(rustHtml);
                        if (rustHtml.length > 0 && !hasUnparsedBlockSyntax)
                            return root.themeRichHtml(rustHtml);
                        return root.renderMarkdownBlocksHtml(rawLogText);
                    }
                    readonly property bool hasLog: renderedLogHtml.length > 0
                    text: hasLog ? renderedLogHtml : "Click here to write your daily log..."
                    textFormat: hasLog ? Text.RichText : Text.PlainText
                    font.pixelSize: 14
                    font.italic: !hasLog
                    lineHeight: 26
                    lineHeightMode: Text.FixedHeight
                    color: hasLog ? root.textPrimary : root.textMuted
                    wrapMode: Text.Wrap
                    onLinkActivated: link => {
                        if (root.service && link.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(link));
                    }
                }

                MouseArea {
                    id: dailyLogReadingMouse
                    objectName: "nexusJournalDailyLogClickTarget"
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: {
                        dailyLogEditor.text = dailyLogReadingText.rawLogText;
                        root.journalEditingDailyLog = true;
                    }
                }
            }

            // Editing Mode (Activated only when clicked)
            ColumnLayout {
                visible: root.journalEditingDailyLog && root.noteKind === "journal"
                Layout.fillWidth: true
                spacing: 8

                TextArea {
                    id: dailyLogEditor
                    objectName: "nexusJournalDailyLogEditor"
                    Layout.fillWidth: true
                    Layout.minimumHeight: Math.max(300, jDailyFolioCard.minFolioHeight - 140, jRightRailCard.implicitHeight - 140)
                    placeholderText: "Write your daily log here..."
                    placeholderTextColor: root.textMuted
                    color: root.textPrimary
                    font.pixelSize: 14
                    wrapMode: TextEdit.Wrap
                    inputMethodHints: Qt.ImhMultiLine
                    background: Item {}
                    Component.onCompleted: text = String(root.jView.dailyLogText ?? "")
                    onVisibleChanged: {
                        if (visible) {
                            text = String(root.jView.dailyLogText ?? "");
                            Qt.callLater(() => { if (dailyLogEditor.visible) dailyLogEditor.forceActiveFocus(); });
                        } else if (inputMethodComposing) {
                            Qt.inputMethod.commit();
                        }
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus && visible && !inputMethodComposing && root.journalEditingDailyLog && root.noteKind === "journal" && !cancelLogMouse.containsMouse && !cancelLogMouse.pressed) {
                            if (root.service && dailyLogEditor.text !== String(root.jView.dailyLogText ?? ""))
                                root.service.saveJournalDailyLog(dailyLogEditor.text);
                            root.journalEditingDailyLog = false;
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        Qt.inputMethod.commit();
                        if (root.service && dailyLogEditor.text !== String(root.jView.dailyLogText ?? ""))
                            root.service.saveJournalDailyLog(dailyLogEditor.text);
                        dailyLogEditor.focus = false;
                        root.journalEditingDailyLog = false;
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
                                root.service.saveJournalDailyLog(dailyLogEditor.text);
                            dailyLogEditor.focus = false;
                            root.journalEditingDailyLog = false;
                            root.restoreWorkspaceFocus();
                            event.accepted = true;
                            return;
                        }
                        root.forwardWorkspaceShortcut(event, dailyLogEditor);
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        objectName: "nexusJournalDailyLogCancelButton"
                        radius: 5
                        color: root.journalSubSurfaceBg
                        border.width: 1
                        border.color: root.borderSubtle
                        implicitWidth: cancelLogLbl.implicitWidth + 16
                        implicitHeight: 24
                        Text {
                            id: cancelLogLbl
                            anchors.centerIn: parent
                            text: "Cancel"
                            font.pixelSize: 10
                            color: root.textSecondary
                        }
                        MouseArea {
                            id: cancelLogMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                dailyLogEditor.text = String(root.jView.dailyLogText ?? "");
                                root.journalEditingDailyLog = false;
                                if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                    Qt.callLater(root.workspace.focusPrimarySurface);
                            }
                        }
                    }
                    Rectangle {
                        objectName: "nexusJournalDailyLogSaveButton"
                        radius: 5
                        color: root.accentColor
                        implicitWidth: saveLogLbl.implicitWidth + 16
                        implicitHeight: 24
                        Text {
                            id: saveLogLbl
                            anchors.centerIn: parent
                            text: "Save Daily Log"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.onAccentColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.service)
                                    root.service.saveJournalDailyLog(dailyLogEditor.text);
                                root.journalEditingDailyLog = false;
                                if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                    Qt.callLater(root.workspace.focusPrimarySurface);
                            }
                        }
                    }
                }
            }
        }
    }

    // Right Context Column: STATE, WEATHER, TAGS, REFLECTION, HEALTH, ON THIS DAY, ARCHIVE
    // Uses the exact same base background color as Daily Log (`root.cardDeepBg`), with slightly brighter Auto-Theming sub-surfaces (`root.journalSubSurfaceBg`)
    Rectangle {
        id: jRightRailCard
        objectName: "nexusJournalRightRailCard"
        Layout.fillWidth: journalBodyGrid.columns === 1
        Layout.preferredWidth: 270
        Layout.minimumWidth: 0
        Layout.maximumWidth: journalBodyGrid.columns === 1 ? Infinity : 310
        Layout.alignment: Qt.AlignTop
        implicitHeight: jRightRailCol.implicitHeight + 28
        radius: 8
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: jRightRailCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10

            // STATE: Mood & Energy (Strictly Low-to-High from Left to Right: `thấp đến cao`)
            RowLayout {
                Layout.fillWidth: true
                Text { text: "HOW YOU FELT"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                Item { Layout.fillWidth: true }
                Text { text: "Low → High"; font.pixelSize: 9; font.family: Appearance.font.family.monospace; color: root.textMuted }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Mood"; font.pixelSize: 10; font.weight: Font.DemiBold; color: root.textSecondary }
                Item { Layout.fillWidth: true }
                Text {
                    objectName: "nexusJournalMoodValueLabel"
                    text: root.journalMoodDisplayLabel(root.jView.mood)
                    font.pixelSize: 10
                    font.family: Appearance.font.family.monospace
                    color: root.journalCanonicalMood(root.jView.mood).length > 0 ? root.accentColor : root.textMuted
                }
            }

            RowLayout {
                id: journalMoodRow
                objectName: "nexusJournalMoodRow"
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: root.journalMoodOptions
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        objectName: "nexusJournalMoodOption_" + String(index)
                        readonly property string moodValue: String(modelData.value)
                        readonly property string moodLabel: String(modelData.label)
                        readonly property int scaleOrder: index + 1
                        readonly property bool active: root.journalCanonicalMood(root.jView.mood) === moodValue
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 5
                        color: active
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                            : (moodOptMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg)
                        border.width: 1
                        border.color: active ? root.accentColor : root.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 1
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.icon
                                iconSize: 15
                                color: active ? root.accentColor : root.textSecondary
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                font.pixelSize: 8
                                font.weight: active ? Font.Bold : Font.Medium
                                color: active ? root.textStrong : root.textMuted
                            }
                        }
                        MouseArea {
                            id: moodOptMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.service)
                                    return;
                                const nextMood = active ? "" : moodValue;
                                root.service.updateNoteFrontmatter({ "mood": nextMood });
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Energy"; font.pixelSize: 10; font.weight: Font.DemiBold; color: root.textSecondary }
                Item { Layout.fillWidth: true }
                Text {
                    objectName: "nexusJournalEnergyValueLabel"
                    text: root.journalEnergyDisplayLabel(root.jView.energy)
                    font.pixelSize: 10
                    font.family: Appearance.font.family.monospace
                    color: root.journalCanonicalEnergy(root.jView.energy).length > 0 ? root.accentColor : root.textMuted
                }
            }

            RowLayout {
                id: journalEnergyRow
                objectName: "nexusJournalEnergyRow"
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: root.journalEnergyOptions
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        objectName: "nexusJournalEnergyOption_" + String(index)
                        readonly property string energyValue: String(modelData.value)
                        readonly property string energyLabel: String(modelData.label)
                        readonly property int scaleOrder: index + 1
                        readonly property bool active: root.journalCanonicalEnergy(root.jView.energy) === energyValue
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 5
                        color: active
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                            : (energyOptMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg)
                        border.width: 1
                        border.color: active ? root.accentColor : root.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 1
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.icon
                                iconSize: 15
                                color: active ? root.accentColor : root.textSecondary
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                font.pixelSize: 8
                                font.weight: active ? Font.Bold : Font.Medium
                                color: active ? root.textStrong : root.textMuted
                            }
                        }
                        MouseArea {
                            id: energyOptMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.service)
                                    return;
                                const nextEnergy = active ? "" : energyValue;
                                root.service.updateNoteFrontmatter({ "energy": nextEnergy });
                            }
                        }
                    }
                }
            }

            OrnamentalDivider {}

            // WEATHER (Synchronized with Alis Weather Service)
            RowLayout {
                Layout.fillWidth: true
                Text { text: "WEATHER"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                Item { Layout.fillWidth: true }
                Rectangle {
                    id: weatherAutoBtn
                    objectName: "nexusJournalWeatherAutoButton"
                    radius: 4
                    color: wAutoMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                    border.width: 1
                    border.color: root.borderAccent
                    implicitWidth: wAutoTxt.implicitWidth + 10
                    implicitHeight: 18
                    Text {
                        id: wAutoTxt
                        anchors.centerIn: parent
                        text: "↻ Auto"
                        font.pixelSize: 9
                        color: root.accentColor
                    }
                    MouseArea {
                        id: wAutoMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.service)
                                root.service.fetchWeatherForCurrentJournal();
                        }
                    }
                }
            }

            TextField {
                id: journalWeatherField
                objectName: "nexusJournalWeatherField"
                readonly property string syncedWeather: String(root.jView.weather || root.service?.alisWeatherSummary || "")
                Layout.fillWidth: true
                implicitHeight: 26
                placeholderText: "Weather not recorded"
                placeholderTextColor: root.textMuted
                font.pixelSize: 11
                color: root.textPrimary
                background: Rectangle {
                    objectName: "nexusJournalWeatherFieldBg"
                    radius: 5
                    color: root.journalSubSurfaceBg
                    border.width: 1
                    border.color: parent.activeFocus ? root.accentColor : root.borderSubtle
                }
                Component.onCompleted: text = syncedWeather
                onSyncedWeatherChanged: {
                    if (!activeFocus && !inputMethodComposing && text !== syncedWeather)
                        text = syncedWeather;
                }
                onAccepted: {
                    if (inputMethodComposing)
                        Qt.inputMethod.commit();
                    root.restoreWorkspaceFocus();
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
                Keys.onPressed: event => root.forwardWorkspaceShortcut(event, journalWeatherField)
                onEditingFinished: {
                    if (inputMethodComposing)
                        return;
                    if (root.service && text !== String(root.jView.weather ?? ""))
                        root.service.updateNoteFrontmatter({ "weather": text });
                }
            }

            OrnamentalDivider {}

            // TAGS
            Text { text: "TAGS"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
            Flow {
                Layout.fillWidth: true
                spacing: 5
                Repeater {
                    model: (root.doc?.tags ?? []).length > 0 ? root.doc.tags : ["daily-notes"]
                    delegate: Rectangle {
                        required property string modelData
                        objectName: "nexusJournalTagChip"
                        radius: 4
                        color: root.journalSubSurfaceBg
                        border.width: 1
                        border.color: root.borderAccent
                        implicitWidth: jTagTxt.implicitWidth + 10
                        implicitHeight: 20
                        Text {
                            id: jTagTxt
                            anchors.centerIn: parent
                            text: "#" + modelData.replace(/^#+/, "").toLowerCase()
                            font.pixelSize: 9
                            color: root.accentColor
                        }
                    }
                }
            }

            OrnamentalDivider {}

            // REFLECTION (Reading mode default, click to edit)
            Text { text: "DAILY REFLECTION"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
            Rectangle {
                id: journalReflectionCard
                objectName: "nexusJournalReflectionCard"
                visible: !root.journalEditingReflection
                Layout.fillWidth: true
                implicitHeight: Math.max(28, reflectionReadTxt.implicitHeight + 12)
                radius: 5
                color: reflCardMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                border.width: 1
                border.color: root.borderSubtle
                Text {
                    id: reflectionReadTxt
                    anchors.fill: parent
                    anchors.margins: 6
                    readonly property bool hasRefl: String(root.jView.reflection ?? "").trim().length > 0
                    text: hasRefl ? ("“" + String(root.jView.reflection) + "”") : "One sentence for today — click to edit"
                    font.pixelSize: 11
                    font.italic: true
                    color: hasRefl ? root.textPrimary : root.textMuted
                    wrapMode: Text.Wrap
                }
                MouseArea {
                    id: reflCardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        reflectionField.text = String(root.jView.reflection ?? "");
                        root.journalEditingReflection = true;
                    }
                }
            }
            TextField {
                id: reflectionField
                visible: root.journalEditingReflection
                Layout.fillWidth: true
                implicitHeight: 28
                placeholderText: "One sentence for today"
                placeholderTextColor: root.textMuted
                font.pixelSize: 11
                font.italic: true
                color: root.textPrimary
                background: Rectangle {
                    radius: 5
                    color: root.journalSubSurfaceBg
                    border.width: 1
                    border.color: parent.activeFocus ? root.accentColor : root.borderSubtle
                }
                onVisibleChanged: {
                    if (visible) {
                        text = String(root.jView.reflection ?? "");
                        forceActiveFocus();
                    } else if (inputMethodComposing) {
                        Qt.inputMethod.commit();
                    }
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    root.journalEditingReflection = false;
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
                Keys.onPressed: event => root.forwardWorkspaceShortcut(event, reflectionField)
                onAccepted: {
                    if (inputMethodComposing)
                        Qt.inputMethod.commit();
                    if (root.service && text !== String(root.jView.reflection ?? ""))
                        root.service.updateNoteFrontmatter({ "reflection": text });
                    root.journalEditingReflection = false;
                    root.restoreWorkspaceFocus();
                }
                onEditingFinished: {
                    if (inputMethodComposing)
                        return;
                    if (root.service && text !== String(root.jView.reflection ?? ""))
                        root.service.updateNoteFrontmatter({ "reflection": text });
                    root.journalEditingReflection = false;
                }
            }

            OrnamentalDivider {}

            // HEALTH: Editable Weight (`Mục cân nặng của Journal`)
            RowLayout {
                Layout.fillWidth: true
                Text { text: "HEALTH · WEIGHT"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                Item { Layout.fillWidth: true }
                Rectangle {
                    id: weightEditBtn
                    objectName: "nexusJournalWeightEditButton"
                    visible: !root.journalEditingWeight
                    radius: 4
                    color: weightEditBtnMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                    border.width: 1
                    border.color: root.borderAccent
                    implicitWidth: wEditBtnLbl.implicitWidth + 10
                    implicitHeight: 18
                    Text {
                        id: wEditBtnLbl
                        anchors.centerIn: parent
                        text: String(root.jView.weight ?? "").length > 0 ? "✎ Edit" : "+ Log weight"
                        font.pixelSize: 9
                        color: root.accentColor
                    }
                    MouseArea {
                        id: weightEditBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            weightInputField.text = root.journalEffectiveWeight;
                            root.journalEditingWeight = true;
                        }
                    }
                }
            }

            // Weight Reading Card (click to edit)
            Rectangle {
                id: journalWeightCard
                objectName: "nexusJournalWeightCard"
                visible: !root.journalEditingWeight
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 6
                color: weightCardMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                border.width: 1
                border.color: weightCardMouse.containsMouse ? root.accentColor : root.borderSubtle

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            objectName: "nexusJournalWeightValueLabel"
                            text: root.journalEffectiveWeight.length > 0 ? (root.journalEffectiveWeight + " kg") : "— kg"
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: root.textPrimary
                        }
                        Text {
                            text: root.journalEffectiveWeight.length > 0 ? "Weight logged · click to update" : "Click to enter weight (kg)"
                            font.pixelSize: 9
                            color: root.textMuted
                        }
                    }
                    Text {
                        text: "kg"
                        font.pixelSize: 10
                        font.family: Appearance.font.family.monospace
                        color: root.accentColor
                    }
                }

                MouseArea {
                    id: weightCardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        weightInputField.text = root.journalEffectiveWeight;
                        root.journalEditingWeight = true;
                    }
                }
            }

            // Weight Inline Editor
            RowLayout {
                visible: root.journalEditingWeight
                Layout.fillWidth: true
                spacing: 6

                TextField {
                    id: weightInputField
                    objectName: "nexusJournalWeightInput"
                    property bool _cancelingWeight: false
                    Layout.fillWidth: true
                    implicitHeight: 30
                    placeholderText: "e.g. 68.5"
                    placeholderTextColor: root.textMuted
                    font.pixelSize: 12
                    font.family: Appearance.font.family.monospace
                    color: root.textPrimary
                    background: Rectangle {
                        radius: 5
                        color: root.journalSubSurfaceBg
                        border.width: 1
                        border.color: parent.activeFocus ? root.accentColor : root.borderSubtle
                    }
                    onVisibleChanged: {
                        if (visible) {
                            _cancelingWeight = false;
                            text = String(root.journalEffectiveWeight ?? "");
                            Qt.callLater(() => {
                                if (weightInputField.visible) {
                                    weightInputField.forceActiveFocus();
                                    weightInputField.selectAll();
                                }
                            });
                        } else if (inputMethodComposing) {
                            Qt.inputMethod.commit();
                        }
                    }
                    function commitWeight() {
                        if (!root.journalEditingWeight || _cancelingWeight || inputMethodComposing)
                            return;
                        const cleaned = String(weightInputField.text ?? "").replace(/kg/gi, "").replace(/,/g, ".").trim();
                        root.journalWeightOverride = cleaned;
                        root.journalWeightHasOverride = true;
                        root.journalEditingWeight = false;
                        root.restoreWorkspaceFocus();
                        if (!root.service)
                            return;
                        if (cleaned.length === 0) {
                            root.service.updateNoteFrontmatter({ "weight": "" });
                        } else {
                            const numVal = Number(cleaned);
                            root.service.updateNoteFrontmatter({ "weight": Number.isFinite(numVal) ? numVal : cleaned });
                        }
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus && visible && !inputMethodComposing && root.journalEditingWeight && root.noteKind === "journal" && !_cancelingWeight && !weightCancelMouse.containsMouse && !weightCancelMouse.pressed) {
                            commitWeight();
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        Qt.inputMethod.commit();
                        commitWeight();
                        event.accepted = true;
                    }
                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, weightInputField)
                    onAccepted: {
                        if (inputMethodComposing)
                            Qt.inputMethod.commit();
                        commitWeight();
                    }
                }

                Rectangle {
                    objectName: "nexusJournalWeightSaveButton"
                    radius: 5
                    color: root.accentColor
                    implicitWidth: 46
                    implicitHeight: 30
                    Text {
                        anchors.centerIn: parent
                        text: "Save"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: root.onAccentColor
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: weightInputField.commitWeight()
                    }
                }

                Rectangle {
                    objectName: "nexusJournalWeightCancelButton"
                    radius: 5
                    color: root.journalSubSurfaceBg
                    border.width: 1
                    border.color: root.borderSubtle
                    implicitWidth: 48
                    implicitHeight: 30
                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        font.pixelSize: 10
                        color: root.textSecondary
                    }
                    MouseArea {
                        id: weightCancelMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            weightInputField._cancelingWeight = true;
                            root.journalEditingWeight = false;
                            weightInputField._cancelingWeight = false;
                        }
                    }
                }
            }

            OrnamentalDivider {}

            // ON THIS DAY
            Text { text: "ON THIS DAY"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
            Text {
                visible: (root.jView.onThisDay ?? []).length === 0
                Layout.fillWidth: true
                text: "No memories on this date in other years."
                font.pixelSize: 10
                font.italic: true
                color: root.textMuted
                wrapMode: Text.Wrap
            }
            Repeater {
                model: root.jView.onThisDay ?? []
                delegate: Rectangle {
                    required property var modelData
                    objectName: "nexusJournalOnThisDayCard"
                    Layout.fillWidth: true
                    implicitHeight: otdCol.implicitHeight + 10
                    radius: 5
                    color: otdMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg
                    border.width: 1
                    border.color: root.borderSubtle
                    ColumnLayout {
                        id: otdCol
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 2
                        Text { text: String(modelData.title ?? ""); font.pixelSize: 10; font.weight: Font.Bold; color: root.accentColor }
                        Text {
                            objectName: "nexusJournalOnThisDaySnippet"
                            text: root.stripPlainMarkdown(modelData.snippet)
                            font.pixelSize: 9
                            color: root.textSecondary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                    MouseArea {
                        id: otdMouse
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

            OrnamentalDivider {}

            // ARCHIVE
            Text { text: "ARCHIVE"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
            RowLayout {
                Layout.fillWidth: true
                Text { text: "Month"; font.pixelSize: 10; color: root.textMuted }
                Item { Layout.fillWidth: true }
                Text { text: String(root.jView.monthName ?? ""); font.pixelSize: 10; color: root.textPrimary }
            }
            RowLayout {
                Layout.fillWidth: true
                Text { text: "Day"; font.pixelSize: 10; color: root.textMuted }
                Item { Layout.fillWidth: true }
                Text { text: String(root.jView.weekday ?? ""); font.pixelSize: 10; color: root.textPrimary }
            }
            RowLayout {
                Layout.fillWidth: true
                Text { text: "YEAR PROGRESS"; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
                Item { Layout.fillWidth: true }
                Text { text: String(root.jView.yearProgress ?? 0) + "%"; font.pixelSize: 9; font.family: Appearance.font.family.monospace; color: root.accentColor }
            }
            Rectangle {
                id: journalYearProgressTrack
                objectName: "nexusJournalYearProgressTrack"
                Layout.fillWidth: true
                implicitHeight: 4
                radius: 2
                color: root.journalSubSurfaceBg
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, Number(root.jView.yearProgress ?? 0) / 100.0))
                    height: parent.height
                    radius: 2
                    color: root.accentColor
                }
            }
        }
    }
}
}
}
