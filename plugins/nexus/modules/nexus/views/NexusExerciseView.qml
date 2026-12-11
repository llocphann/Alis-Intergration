import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents
import "../components" as ExComp
import "../NexusExerciseAnatomyData.js" as ExerciseAnatomyData

ColumnLayout {
    property var hostRoot: null
    readonly property var root: hostRoot
    id: exerciseCustomView
    readonly property var exBodyEditor: exBodyEditor
    spacing: 14

    readonly property string activeLevel: root.exerciseActiveLevel
readonly property color activeLevelCol: root.exerciseLevelColor(activeLevel)
readonly property string primaryText: root.exerciseListText(
(root.eView.primaryMuscles && root.eView.primaryMuscles.length > 0) ? root.eView.primaryMuscles : root.dossier.muscleGroup,
"—"
)
readonly property string secondaryText: root.exerciseListText(
(root.eView.secondaryMuscles && root.eView.secondaryMuscles.length > 0) ? root.eView.secondaryMuscles : root.dossier.secondaryMuscles,
"No secondary target"
)
readonly property string equipmentRawStr: String(root.eView.equipment || root.dossier.equipment || "body only")
readonly property string equipmentDisplayStr: root.exerciseDisplayText(equipmentRawStr, "Body only")
readonly property string categoryDisplayStr: root.exerciseDisplayText(root.eView.category || root.dossier.category, "Exercise")
readonly property string forceDisplayStr: root.exerciseDisplayText(root.eView.force || root.dossier.force, "Neutral")
readonly property string mechanicDisplayStr: root.exerciseDisplayText(root.eView.mechanic || root.dossier.mechanic, "Unspecified")
readonly property string exerciseIdStr: String(root.eView.id || root.doc?.title || "—")
property string anatomyStageMode: "demo"
property string selectedAnatomyMuscle: ""
property string targetMuscleModeOverride: ""
readonly property var _exercisesTracker: HostServices.AlisIntergration?.exercisesTracker
    ?? HostServices.AlisIntergration?.session?.exercisesTracker
    ?? null
readonly property bool use2DTargetMuscle: (targetMuscleModeOverride.length > 0
    ? targetMuscleModeOverride
    : String(_exercisesTracker?.preferences?.targetMuscleDisplayMode ?? "3d")) === "2d"
function _demandExercisesTracker(): void {
    if (visible && HostServices.AlisIntergration
            && typeof HostServices.AlisIntergration.demandExercisesTracker === "function") {
        HostServices.AlisIntergration.demandExercisesTracker()
    }
}
Component.onCompleted: _demandExercisesTracker()
onVisibleChanged: _demandExercisesTracker()
onExerciseIdStrChanged: {
    anatomyStageMode = "demo"
    selectedAnatomyMuscle = ""
}
readonly property var activePrimaryMusclesList: (root.eView.primaryMuscles && root.eView.primaryMuscles.length > 0)
    ? root.eView.primaryMuscles
    : (root.dossier.muscleGroup ? String(root.dossier.muscleGroup).split(",") : [])
readonly property var activeSecondaryMusclesList: (root.eView.secondaryMuscles && root.eView.secondaryMuscles.length > 0)
    ? root.eView.secondaryMuscles
    : (root.dossier.secondaryMuscles ? String(root.dossier.secondaryMuscles).split(",") : [])
readonly property var livePreviewSteps: {
if (root.editingNoteBody && root.noteKind === "exercise") {
    const parsed = root.parseLiveExerciseSteps(exBodyEditor.text);
    if (parsed.length > 0)
        return parsed;
}
return root.eView.steps ?? [];
}
readonly property var livePreviewTips: {
if (root.editingNoteBody && root.noteKind === "exercise")
    return root.parseLiveExerciseTips(exBodyEditor.text);
return root.eView.tips ?? [];
}
readonly property int minLowerRowHeight: Math.max(448, root.minDocumentSurfaceHeight - exHeroItem.implicitHeight - 14)

// ── TOP SECTION: `.cv-exercise-hero` (Full-Width Movement Library Header & Compact Bento Target Grid) ──
Item {
id: exHeroItem
Layout.fillWidth: true
implicitHeight: exHeroSummaryCol.implicitHeight + 12

ColumnLayout {
    id: exHeroSummaryCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: 6

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Text {
                objectName: "nexusExerciseEyebrow"
                text: "MOVEMENT LIBRARY"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.6
                color: root.accentColor
            }

            Rectangle {
                id: exLevelPill
                objectName: "nexusExerciseLevelBadge"
                height: 22
                implicitWidth: exLevelPillRow.implicitWidth + 14
                radius: 11
                color: Qt.rgba(exerciseCustomView.activeLevelCol.r, exerciseCustomView.activeLevelCol.g, exerciseCustomView.activeLevelCol.b, 0.14)
                border.width: 1
                border.color: Qt.rgba(exerciseCustomView.activeLevelCol.r, exerciseCustomView.activeLevelCol.g, exerciseCustomView.activeLevelCol.b, 0.62)

                RowLayout {
                    id: exLevelPillRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: exerciseCustomView.activeLevelCol
                    }

                    Text {
                        text: root.exerciseLevelLabel(exerciseCustomView.activeLevel)
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.4
                        color: exerciseCustomView.activeLevelCol
                    }
                }
            }

            Repeater {
                model: [
                    exerciseCustomView.categoryDisplayStr,
                    exerciseCustomView.forceDisplayStr,
                    exerciseCustomView.mechanicDisplayStr
                ]
                delegate: Rectangle {
                    required property string modelData
                    height: 22
                    width: exFactChipTxt.implicitWidth + 14
                    radius: 11
                    color: root.journalSubSurfaceBg
                    border.width: 1
                    border.color: root.borderSubtle

                    Text {
                        id: exFactChipTxt
                        anchors.centerIn: parent
                        text: modelData
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        color: root.textSecondary
                    }
                }
            }
        }

        Text {
            id: exTitleLabel
            objectName: "nexusExerciseTitleLabel"
            Layout.fillWidth: true
            text: String(root.eView.name || root.doc?.title || root.dossier.title || "Exercise")
            font.pixelSize: 25
            font.weight: Font.Black
            font.letterSpacing: -0.7
            lineHeight: 1.08
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            text: "Technique, target muscles and equipment in one focused training sheet."
            font.pixelSize: 11
            color: root.textSecondary
            wrapMode: Text.Wrap
        }

        // `.cv-exercise-target-grid` (Compact 3-Card Row: PRIMARY MUSCLE | SECONDARY MUSCLES | EQUIPMENT)
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 8

            // Card 1: PRIMARY MUSCLE
            Rectangle {
                objectName: "nexusExercisePrimaryMuscleCard"
                Layout.fillWidth: true
                Layout.preferredWidth: 150
                implicitHeight: 52
                radius: 9
                color: root.journalSubSurfaceBg
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 14
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "PRIMARY MUSCLE"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: root.accentColor
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: exerciseCustomView.primaryText
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: root.textStrong
                        elide: Text.ElideRight
                    }
                }
            }

            // Card 2: SECONDARY MUSCLES
            Rectangle {
                objectName: "nexusExerciseSecondaryMuscleCard"
                Layout.fillWidth: true
                Layout.preferredWidth: 150
                implicitHeight: 52
                radius: 9
                color: root.journalSubSurfaceBg
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 14
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "SECONDARY MUSCLES"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: root.accentColor
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: exerciseCustomView.secondaryText
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: root.textStrong
                        elide: Text.ElideRight
                    }
                }
            }

            // Card 3: EQUIPMENT Card with Exact SVG Vector Icon (`cv-exercise-equipment-card`)
            Rectangle {
                objectName: "nexusExerciseEquipmentCard"
                Layout.fillWidth: true
                Layout.preferredWidth: 160
                implicitHeight: 52
                radius: 9
                color: root.journalSubSurfaceBg
                border.width: 1
                border.color: root.borderSubtle

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 8

                    Canvas {
                        id: exEquipmentIconCanvas
                        objectName: "nexusExerciseEquipmentIcon"
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        readonly property string eqKey: exerciseCustomView.equipmentRawStr
                        readonly property color eqCol: root.accentColor
                        onEqKeyChanged: if (visible) requestPaint()
                        onEqColChanged: if (visible) requestPaint()
                        onVisibleChanged: if (visible) requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ExerciseAnatomyData.paintEquipmentIcon(ctx, width, height, eqKey, String(eqCol));
                        }
                    }

                    ColumnLayout {
                        spacing: 2
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "EQUIPMENT"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.2
                            color: root.accentColor
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: exerciseCustomView.equipmentDisplayStr
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }
                }
            }
        }
}

// Bottom Hero Divider (`border-bottom: 1px solid var(--cve-border)`)
Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 1
    color: root.borderSubtle
}
}

// ── BOTTOM SECTION: `.cv-exercise-content` (Left Lined Notebook Sheet + Right Anatomy Map & Profile Sidebar) ──
GridLayout {
Layout.fillWidth: true
Layout.minimumWidth: 0
columns: width >= 720 ? 2 : 1
columnSpacing: 18
rowSpacing: 16

// Left Column: `.cv-exercise-instructions` Lined Notebook Sheet with Corner Tape & Interactive Step Checklist + Live Preview Edit
Item {
    Layout.fillWidth: true
    Layout.preferredWidth: 480
    Layout.alignment: Qt.AlignTop
    implicitHeight: exNotebookPaper.implicitHeight

    Rectangle {
        id: exNotebookPaper
        objectName: "nexusExerciseNotebookCard"
        width: parent.width
        implicitHeight: Math.max(
            exerciseCustomView.minLowerRowHeight,
            exSideCol.implicitHeight,
            exNotebookCol.implicitHeight + 24
        )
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
            id: exNotebookCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 0

            // `.cv-exercise-panel-head` inside Notebook (indented past 44px margin line)
            Item {
                Layout.fillWidth: true
                implicitHeight: exInstructionHeader.implicitHeight + 24

                GridLayout {
                    id: exInstructionHeader
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    anchors.topMargin: 12
                    columns: width >= 440 ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: "NOTES & FORM CUES"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 1.5
                            color: root.accentColor
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            wrapMode: Text.Wrap
                            text: "Personal notes & instructions"
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.letterSpacing: -0.4
                            color: root.textStrong
                        }
                    }

                    Text {
                        id: exEditPromptLabel
                        objectName: "nexusExerciseEditInstructionsPrompt"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        wrapMode: Text.Wrap
                        text: (root.editingNoteBody && root.noteKind === "exercise")
                            ? "Editing · Esc to finish"
                            : "Click prose · Edit mode"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        color: (exEditPromptMouse.containsMouse || (root.editingNoteBody && root.noteKind === "exercise"))
                            ? root.accentColor
                            : root.textMuted

                        MouseArea {
                            id: exEditPromptMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.editingNoteBody && root.noteKind === "exercise") {
                                    if (root.service)
                                        root.service.saveNoteBodyMarkdown(exBodyEditor.text);
                                    root.editingNoteBody = false;
                                    root.restoreWorkspaceFocus();
                                } else {
                                    exBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                    root.editingNoteBody = true;
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.34)
                }
            }

            // Form cues are integrated directly as clickable anchor pins & arrows inside the Demo Stage above.
            // Keep click-to-edit prompt + Personal Notes & Tips here.
            Rectangle {
                visible: !(root.editingNoteBody && root.noteKind === "exercise")
                Layout.fillWidth: true
                Layout.leftMargin: 18
                Layout.rightMargin: 18
                Layout.topMargin: 14
                implicitHeight: cueHintRow.implicitHeight + 20
                radius: 8
                color: root.journalSubSurfaceBg
                border.width: 1
                border.color: root.borderSubtle

                RowLayout {
                    id: cueHintRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    MaterialSymbol {
                        text: "pin_drop"
                        iconSize: 18
                        color: root.accentColor
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: (exerciseCustomView.livePreviewSteps.length > 0
                            ? (String(exerciseCustomView.livePreviewSteps.length) + " interactive form cues pinned on the 3D Target Map. Click here to edit instructions or add personal notes.")
                            : "Click here to add exercise instructions or personal notes.")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        color: root.textSecondary
                        wrapMode: Text.WordWrap
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: {
                        exBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                        root.editingNoteBody = true;
                    }
                }
            }

            // Personal Notes & Tips Section (live-updated while editing and persisted after save)
            ColumnLayout {
                    id: exTipsSection
                    objectName: "nexusExerciseTipsSection"
                    visible: exerciseCustomView.livePreviewTips.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 4

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.28)
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        text: "PERSONAL NOTES & TIPS"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: root.accentColor
                    }

                    Repeater {
                        model: exerciseCustomView.livePreviewTips
                        delegate: Item {
                            required property string modelData
                            required property int index
                            objectName: "nexusExerciseTip_" + String(index)
                            Layout.fillWidth: true
                            implicitHeight: Math.max(24, exTipTxt.implicitHeight + 6)

                            Text {
                                id: exTipTxt
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "•  " + modelData
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 11
                                color: root.textSecondary
                                wrapMode: Text.Wrap
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                onClicked: {
                                    if (!(root.editingNoteBody && root.noteKind === "exercise")) {
                                        exBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                        root.editingNoteBody = true;
                                    } else {
                                        exBodyEditor.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }
                }

            // Live Inline Editor (matching Movies Note Journal tab)
            ColumnLayout {
                id: exLivePreviewEditBox
                    objectName: "nexusExerciseLivePreviewEditBox"
                    visible: root.editingNoteBody && root.noteKind === "exercise"
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    Layout.topMargin: 8
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Math.max(220, exBodyEditor.implicitHeight + 16)
                        radius: 7
                        color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.78)
                        border.width: 1
                        border.color: root.accentColor

                        TextArea {
                            id: exBodyEditor
                            objectName: "nexusExerciseBodyEditor"
                            anchors.fill: parent
                            anchors.margins: 8
                            placeholderText: "Write your training notes & instructions here..."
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
                                    Qt.callLater(() => { if (exBodyEditor.visible) exBodyEditor.forceActiveFocus(); });
                                } else if (inputMethodComposing) {
                                    Qt.inputMethod.commit();
                                }
                            }
                            onActiveFocusChanged: {
                                if (!activeFocus && visible && !inputMethodComposing && root.editingNoteBody && root.noteKind === "exercise" && !exCancelBtnMouse.containsMouse && !exCancelBtnMouse.pressed) {
                                    if (root.service)
                                        root.service.saveNoteBodyMarkdown(exBodyEditor.text);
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
                                    root.service.saveNoteBodyMarkdown(exBodyEditor.text);
                                exBodyEditor.focus = false;
                                root.editingNoteBody = false;
                                root.restoreWorkspaceFocus();
                                event.accepted = true;
                            }
                            Keys.onPressed: event => {
                                if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                                    event.accepted = false;
                                    return;
                                }
                                if (root.forwardWorkspaceShortcut(event, exBodyEditor))
                                    return;
                                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                                    Qt.inputMethod.commit();
                                    if (root.service)
                                        root.service.saveNoteBodyMarkdown(exBodyEditor.text);
                                    exBodyEditor.focus = false;
                                    root.editingNoteBody = false;
                                    root.restoreWorkspaceFocus();
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        columns: width >= 440 ? 4 : 2
                        columnSpacing: 8
                        rowSpacing: 8
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.columnSpan: parent.columns === 2 ? 2 : 1
                            wrapMode: Text.Wrap
                            text: "Live Preview Edit · Steps update in real time"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.textMuted
                        }
                        Item { visible: parent.columns === 4; Layout.fillWidth: true }
                        Rectangle {
                            objectName: "nexusExerciseCancelEditButton"
                            radius: 5
                            color: root.journalSubSurfaceBg
                            border.width: 1
                            border.color: root.borderSubtle
                            implicitWidth: exCancelBtnTxt.implicitWidth + 16
                            implicitHeight: 24
                            Text {
                                id: exCancelBtnTxt
                                anchors.centerIn: parent
                                text: "Cancel"
                                font.pixelSize: 10
                                color: root.textSecondary
                            }
                            MouseArea {
                                id: exCancelBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    exBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                                    root.editingNoteBody = false;
                                    root.restoreWorkspaceFocus();
                                }
                            }
                        }
                        Rectangle {
                            objectName: "nexusExerciseSaveEditButton"
                            radius: 5
                            color: root.accentColor
                            implicitWidth: exSaveBtnTxt.implicitWidth + 16
                            implicitHeight: 24
                            Text {
                                id: exSaveBtnTxt
                                anchors.centerIn: parent
                                text: "Save Instructions"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.onAccentColor
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.service)
                                        root.service.saveNoteBodyMarkdown(exBodyEditor.text);
                                    root.editingNoteBody = false;
                                    root.restoreWorkspaceFocus();
                                }
                            }
                        }
                    }
                }
            }

        // Clickable bottom notebook area to enter Live Preview Edit
        MouseArea {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: exNotebookCol.bottom
            anchors.bottom: parent.bottom
            visible: !(root.editingNoteBody && root.noteKind === "exercise")
            cursorShape: Qt.IBeamCursor
            onClicked: {
                exBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                root.editingNoteBody = true;
            }
        }
    }

    // Translucent Angled Corner Tape Strip (`.cv-exercise-instructions::before`)
    Rectangle {
        id: exPaperTape
        objectName: "nexusExercisePaperTape"
        width: 76
        height: 23
        x: root.exerciseTapeSide === "right" ? (parent.width - width * 0.52) : (-width * 0.48)
        y: -height * 0.45
        rotation: root.exerciseTapeSide === "right" ? 34 : -34
        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.24)
        z: 10
    }
}

// Right Column: `.cv-exercise-sidebar` (3D Target Map Anatomy + Movement Profile)
ColumnLayout {
    id: exSideCol
    Layout.fillWidth: true
    Layout.preferredWidth: 400
    Layout.minimumWidth: 0
    Layout.alignment: Qt.AlignTop
    spacing: 10

    // Panel 1: `.cv-exercise-anatomy` (`TARGET MAP` / `Muscle focus` + Front/Back Anatomy SVG Canvas)
    Rectangle {
        id: exAnatomyCard
        objectName: "nexusExerciseAnatomyCard"
        Layout.fillWidth: true
        implicitHeight: exAnatomyCol.implicitHeight
        radius: 12
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        ColumnLayout {
            id: exAnatomyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 0

            // Header (`cv-exercise-panel-head--compact`)
            Item {
                Layout.fillWidth: true
                implicitHeight: 44

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            text: "TARGET MUSCLE & DEMO"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.4
                            color: root.accentColor
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            text: "Muscle focus & form"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }

                    // `.cv-exercise-map-legend` (`● Primary  ● Secondary`) — Right-aligned in header
                    RowLayout {
                        id: exMapLegend
                        objectName: "nexusExerciseMapLegend"
                        Layout.fillWidth: false
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        spacing: 5
                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.accentColor
                            border.width: 1
                            border.color: Qt.lighter(root.accentColor, 1.45)
                        }
                        Text {
                            text: "Primary"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.textSecondary
                        }
                        Item { width: 4; height: 1 }
                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.exerciseSecondaryMuscleColor
                            border.width: 1
                            border.color: Qt.lighter(root.exerciseSecondaryMuscleColor, 1.4)
                        }
                        Text {
                            text: "Secondary"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.textSecondary
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.borderSubtle
                }
            }

            // `.cv-exercise-bodymap` Unified 3D Target Muscle & Exercise Demo Stage
            Item {
                id: exAnatomyStage
                objectName: "nexusExerciseAnatomyStage"
                Layout.fillWidth: true
                implicitHeight: Math.max(
                    360,
                    Math.min(480, Math.round((exAnatomyCard.width > 0 ? exAnatomyCard.width : 360) * 1.18))
                )
                clip: true

                readonly property bool compactStageBar: exAnatomyStage.width < 365

                // Mode A (Default): 3D Exercise Demo with live theme-colored primary/secondary muscles & step cues
                ExComp.ExerciseDemoStage {
                    id: exDemoStage
                    objectName: "nexusExerciseDemoStage"
                    anchors.fill: parent
                    anchors.margins: 4
                    visible: exerciseCustomView.anatomyStageMode === "demo"
                    embedded: true
                    hideTopToolbar: true
                    prefer3DArchetype: true
                    gender: String(exerciseCustomView._exercisesTracker?.bodyProfile?.gender ?? "male")
                    topSafeInset: 38
                    exerciseMeta: ({
                        id: String(root.eView.id || ""),
                        name: String(root.eView.name || root.doc?.title || root.dossier.title || ""),
                        category: String(root.eView.category || root.dossier.category || ""),
                        equipment: exerciseCustomView.equipmentRawStr,
                        primaryMuscles: exerciseCustomView.activePrimaryMusclesList,
                        secondaryMuscles: exerciseCustomView.activeSecondaryMusclesList
                    })
                    steps: exerciseCustomView.livePreviewSteps
                    primaryMuscles: exerciseCustomView.activePrimaryMusclesList
                    secondaryMuscles: exerciseCustomView.activeSecondaryMusclesList
                    playing: visible && root.exerciseShowAnimation && (root.workspace?.transitionSettled ?? true) && !Boolean(HostServices.GlobalStates?.regionSelectorOpen)
                    externalPlayingControl: true
                    allowExpand: false
                    stageBgColor: root.cardSubtleBg
                    surfaceCardColor: root.cardDeepBg
                    pillBgColor: root.journalSubSurfaceBg
                    pillHoverColor: root.journalSubSurfaceHoverBg
                    pillToggledColor: ColorUtils.mix(root.accentColor, root.cardBg, 0.25)
                    pillToggledHoverColor: ColorUtils.mix(root.accentColor, root.cardBg, 0.36)
                    textColor: root.textStrong
                    mutedColor: root.textMuted
                    accentColor: root.accentColor
                    primaryColor: root.accentColor
                    secondaryColor: root.exerciseSecondaryMuscleColor
                    toggledTextColor: root.textStrong
                    activePinColor: root.exerciseLevelColor("expert")
                    borderColor: root.borderSubtle
                    onTogglePlayRequested: root.exerciseShowAnimation = !root.exerciseShowAnimation
                }

                // Mode B (3D): Interactive 360° 3D Target Muscle Map
                ExComp.BodyMannequin3DCanvas {
                    id: exAnatomyCanvas
                    objectName: "nexusExerciseBodyMapCanvas"
                    anchors.fill: parent
                    anchors.margins: 4
                    anchors.topMargin: 28
                    visible: exerciseCustomView.anatomyStageMode === "orbit" && !exerciseCustomView.use2DTargetMuscle
                    mode: "muscle"
                    gender: String(exerciseCustomView._exercisesTracker?.bodyProfile?.gender ?? "male")
                    primaryMuscles: exerciseCustomView.activePrimaryMusclesList
                    secondaryMuscles: exerciseCustomView.activeSecondaryMusclesList
                    surfaceColor: root.cardSubtleBg
                    outlineColor: root.textMuted
                    primaryColor: root.accentColor
                    secondaryColor: root.exerciseSecondaryMuscleColor
                    accentColor: root.accentColor
                    textColor: root.textStrong
                    labelBgColor: root.cardDeepBg
                }

                // Mode B (2D): Upgraded Interactive Dual-View 2D Target Muscle Map
                ExComp.TargetMuscle2DCanvas {
                    id: exTargetMuscle2D
                    objectName: "nexusExerciseTargetMuscle2D"
                    anchors.fill: parent
                    anchors.margins: 4
                    anchors.topMargin: 38
                    visible: exerciseCustomView.anatomyStageMode === "orbit" && exerciseCustomView.use2DTargetMuscle
                    anatomyData: ExerciseAnatomyData
                    gender: String(exerciseCustomView._exercisesTracker?.bodyProfile?.gender ?? "male")
                    primaryMuscles: exerciseCustomView.activePrimaryMusclesList
                    secondaryMuscles: exerciseCustomView.activeSecondaryMusclesList
                    selectedMuscle: exerciseCustomView.selectedAnatomyMuscle
                    primaryColor: root.accentColor
                    secondaryColor: root.exerciseSecondaryMuscleColor
                    surfaceColor: root.cardSubtleBg
                    textColor: root.textStrong
                    subtextColor: root.textSecondary
                    borderColor: root.borderSubtle
                    accentForegroundColor: root.onAccentColor
                    onMuscleClicked: muscleKey => {
                        exerciseCustomView.selectedAnatomyMuscle = (exerciseCustomView.selectedAnatomyMuscle === muscleKey) ? "" : muscleKey
                    }
                }

                // Top-left floating mode switcher: Demo | Target Muscle
                Rectangle {
                    id: nxStageModeToggle
                    objectName: "nexusExerciseStageModeToggle"
                    z: 12
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.topMargin: 8
                    anchors.leftMargin: 8
                    implicitHeight: 30
                    implicitWidth: nxModeRow.implicitWidth + 6
                    radius: 15
                    color: ColorUtils.transparentize(root.cardDeepBg, 0.12)
                    border.width: 1
                    border.color: root.borderSubtle

                    Row {
                        id: nxModeRow
                        anchors.centerIn: parent
                        spacing: 2

                        RippleButton {
                            id: nxModeDemoBtn
                            objectName: "nexusExerciseModeDemoButton"
                            implicitHeight: 24
                            implicitWidth: nxModeDemoInner.implicitWidth + (exAnatomyStage.compactStageBar ? 10 : 14)
                            buttonRadius: 12
                            toggled: exerciseCustomView.anatomyStageMode === "demo"
                            colBackground: "transparent"
                            colBackgroundHover: root.journalSubSurfaceHoverBg
                            colBackgroundToggled: root.accentColor
                            colBackgroundToggledHover: Qt.lighter(root.accentColor, 1.08)
                            onClicked: exerciseCustomView.anatomyStageMode = "demo"
                            contentItem: Item {
                                implicitWidth: nxModeDemoInner.implicitWidth
                                implicitHeight: nxModeDemoInner.implicitHeight
                                Row {
                                    id: nxModeDemoInner
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "play_circle"
                                        iconSize: 14
                                        color: nxModeDemoBtn.toggled ? root.onAccentColor : root.textSecondary
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !exAnatomyStage.compactStageBar
                                        text: "Demo"
                                        font.pixelSize: 10
                                        font.weight: nxModeDemoBtn.toggled ? Font.Bold : Font.Medium
                                        color: nxModeDemoBtn.toggled ? root.onAccentColor : root.textStrong
                                    }
                                }
                            }
                            StyledToolTip { text: "Animated exercise demonstration" }
                        }

                        RippleButton {
                            id: nxModeOrbitBtn
                            objectName: "nexusExerciseModeOrbitButton"
                            implicitHeight: 24
                            implicitWidth: nxModeOrbitInner.implicitWidth + (exAnatomyStage.compactStageBar ? 10 : 14)
                            buttonRadius: 12
                            toggled: exerciseCustomView.anatomyStageMode === "orbit"
                            colBackground: "transparent"
                            colBackgroundHover: root.journalSubSurfaceHoverBg
                            colBackgroundToggled: root.accentColor
                            colBackgroundToggledHover: Qt.lighter(root.accentColor, 1.08)
                            onClicked: exerciseCustomView.anatomyStageMode = "orbit"
                            contentItem: Item {
                                implicitWidth: nxModeOrbitInner.implicitWidth
                                implicitHeight: nxModeOrbitInner.implicitHeight
                                Row {
                                    id: nxModeOrbitInner
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "accessibility_new"
                                        iconSize: 14
                                        color: nxModeOrbitBtn.toggled ? root.onAccentColor : root.textSecondary
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !exAnatomyStage.compactStageBar
                                        text: "Target Muscle"
                                        font.pixelSize: 10
                                        font.weight: nxModeOrbitBtn.toggled ? Font.Bold : Font.Medium
                                        color: nxModeOrbitBtn.toggled ? root.onAccentColor : root.textStrong
                                    }
                                }
                            }
                            StyledToolTip {
                                text: exerciseCustomView.use2DTargetMuscle
                                    ? "Inspect interactive 2D target muscle anatomy"
                                    : "Inspect 3D target muscle anatomy"
                            }
                        }
                    }
                }

                // Top-right floating Demo Controls (Play/Pause + Cues)
                Rectangle {
                    id: nxDemoControlsPill
                    objectName: "nexusExerciseDemoControls"
                    z: 12
                    visible: exerciseCustomView.anatomyStageMode === "demo"
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 8
                    anchors.rightMargin: 8
                    implicitHeight: 30
                    implicitWidth: nxDemoControlsRow.implicitWidth + 6
                    radius: 15
                    color: ColorUtils.transparentize(root.cardDeepBg, 0.12)
                    border.width: 1
                    border.color: root.borderSubtle

                    Row {
                        id: nxDemoControlsRow
                        anchors.centerIn: parent
                        spacing: 2

                        RippleButton {
                            id: nxPlayBtn
                            objectName: "nexusExercisePlayPauseButton"
                            implicitHeight: 24
                            implicitWidth: 26
                            buttonRadius: 12
                            toggled: exDemoStage.effectivePlaying
                            colBackground: "transparent"
                            colBackgroundHover: root.journalSubSurfaceHoverBg
                            colBackgroundToggled: ColorUtils.mix(root.accentColor, root.cardBg, 0.25)
                            colBackgroundToggledHover: ColorUtils.mix(root.accentColor, root.cardBg, 0.36)
                            onClicked: {
                                if (exDemoStage.showCues) {
                                    exDemoStage.showCues = false
                                    root.exerciseShowAnimation = true
                                } else {
                                    root.exerciseShowAnimation = !root.exerciseShowAnimation
                                }
                            }
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: exDemoStage.effectivePlaying ? "pause" : "play_arrow"
                                    iconSize: 14
                                    color: root.textStrong
                                }
                            }
                            StyledToolTip { text: exDemoStage.effectivePlaying ? "Pause demo" : "Play demo" }
                        }

                        RippleButton {
                            id: nxCuesBtn
                            objectName: "exerciseDemoCuesToggleButton"
                            implicitHeight: 24
                            implicitWidth: nxCuesInner.implicitWidth + (exAnatomyStage.compactStageBar ? 10 : 12)
                            buttonRadius: 12
                            toggled: exDemoStage.showCues
                            colBackground: "transparent"
                            colBackgroundHover: root.journalSubSurfaceHoverBg
                            colBackgroundToggled: ColorUtils.mix(root.accentColor, root.cardBg, 0.25)
                            colBackgroundToggledHover: ColorUtils.mix(root.accentColor, root.cardBg, 0.36)
                            onClicked: exDemoStage.showCues = !exDemoStage.showCues
                            contentItem: Item {
                                implicitWidth: nxCuesInner.implicitWidth
                                implicitHeight: nxCuesInner.implicitHeight
                                Row {
                                    id: nxCuesInner
                                    anchors.centerIn: parent
                                    spacing: 3
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: exDemoStage.showCues ? "pin_drop" : "visibility_off"
                                        iconSize: 13
                                        color: nxCuesBtn.toggled ? root.textStrong : root.textMuted
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !exAnatomyStage.compactStageBar
                                        text: "Cues"
                                        font.pixelSize: 10
                                        font.weight: nxCuesBtn.toggled ? Font.DemiBold : Font.Medium
                                        color: nxCuesBtn.toggled ? root.textStrong : root.textMuted
                                    }
                                }
                            }
                            StyledToolTip { text: exDemoStage.showCues ? "Hide form anchor pins & cues" : "Show form anchor pins & cues" }
                        }
                    }
                }

                // Top-right floating 360° Orbit Controls (visible in 3D Target Muscle mode only)
                ExComp.BodyOrbitControls {
                    objectName: "nexusExerciseOrbitControls"
                    target: exAnatomyCanvas
                    visible: exerciseCustomView.anatomyStageMode === "orbit" && !exerciseCustomView.use2DTargetMuscle
                    z: 12
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 8
                    anchors.rightMargin: 8
                    surfaceColor: root.cardSubtleBg
                    iconColor: root.textSecondary
                    hoverColor: root.journalSubSurfaceBg
                    accentColor: root.accentColor
                }
            }
        }
    }

    // Panel 2: `.cv-exercise-profile` (`MOVEMENT PROFILE` / `Training details` + Interactive Level Selector)
    Rectangle {
        id: exProfileCard
        objectName: "nexusExerciseProfileCard"
        Layout.fillWidth: true
        implicitHeight: exProfileCol.implicitHeight
        radius: 12
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        ColumnLayout {
            id: exProfileCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 0

            // Header
            Item {
                Layout.fillWidth: true
                implicitHeight: 42

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 1

                    Text {
                        text: "MOVEMENT PROFILE"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: root.accentColor
                    }
                    Text {
                        text: "Training details"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        color: root.textStrong
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.borderSubtle
                }
            }

            // `.cv-exercise-profile-list` (Force, Mechanic, Category, Exercise ID)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                spacing: 0

                Repeater {
                    model: [
                        { "k": "FORCE", "v": exerciseCustomView.forceDisplayStr },
                        { "k": "MECHANIC", "v": exerciseCustomView.mechanicDisplayStr },
                        { "k": "CATEGORY", "v": exerciseCustomView.categoryDisplayStr },
                        { "k": "EXERCISE ID", "v": exerciseCustomView.exerciseIdStr }
                    ]
                    delegate: Item {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: 26

                        RowLayout {
                            anchors.fill: parent
                            spacing: 10
                            Text {
                                text: modelData.k
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 9
                                font.letterSpacing: 0.9
                                color: root.textMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: modelData.v
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 10
                                color: root.textSecondary
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            visible: index < 3
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: root.borderSubtle
                        }
                    }
                }
            }

            // `.cv-exercise-level-control` (`Beginner | Intermediate | Advanced`)
            Item {
                Layout.fillWidth: true
                implicitHeight: 60

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: root.borderSubtle
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 8
                    anchors.bottomMargin: 8
                    spacing: 6

                    Text {
                        text: "LEVEL"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: root.accentColor
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { "id": "beginner", "label": "Beginner" },
                                { "id": "intermediate", "label": "Intermediate" },
                                { "id": "expert", "label": "Advanced" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                objectName: "nexusExerciseLevelButton_" + modelData.id
                                readonly property bool isActive: exerciseCustomView.activeLevel === modelData.id
                                readonly property color lvlCol: root.exerciseLevelColor(modelData.id)
                                Layout.fillWidth: true
                                Layout.preferredWidth: 80
                                height: 26
                                radius: 7
                                color: isActive
                                    ? Qt.rgba(lvlCol.r, lvlCol.g, lvlCol.b, 0.16)
                                    : (exLvlBtnMouse.containsMouse ? root.journalSubSurfaceHoverBg : root.journalSubSurfaceBg)
                                border.width: 1
                                border.color: isActive
                                    ? Qt.rgba(lvlCol.r, lvlCol.g, lvlCol.b, 0.72)
                                    : root.borderSubtle

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: isActive ? lvlCol : root.textSecondary
                                }

                                MouseArea {
                                    id: exLvlBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setExerciseLevel(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
}
}
