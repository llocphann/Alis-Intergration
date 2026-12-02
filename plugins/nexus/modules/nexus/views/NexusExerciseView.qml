import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents
import "../NexusExerciseAnatomyData.js" as ExerciseAnatomyData

ColumnLayout {
    property var hostRoot: null
    readonly property var root: hostRoot
    id: exerciseCustomView
    readonly property var exBodyEditor: exBodyEditor
    spacing: 14

readonly property string previewUrlStr: String(root.eView.previewUrl || root.dossier.posterUrl || "")
readonly property string animUrlStr: String(root.eView.animationUrl || root.dossier.featuredImageUrl || "")
readonly property bool hasAnimation: animUrlStr.length > 0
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

// ── TOP SECTION: `.cv-exercise-hero` (Compact 2-Column Media Frame + Movement Library Summary) ──
Item {
id: exHeroItem
Layout.fillWidth: true
implicitHeight: exHeroGrid.implicitHeight + 8

GridLayout {
    id: exHeroGrid
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    columns: width >= 720 ? 2 : 1
    columnSpacing: 22
    rowSpacing: 12

    // Left Column: `.cv-exercise-media` (Compact Demo Frame with Level Pill, Play Demo Button & Static First Frame Caption)
    Rectangle {
        id: exMediaFrame
        objectName: "nexusExerciseMediaFrame"
        Layout.fillWidth: true
        Layout.preferredWidth: 292
        Layout.minimumWidth: 220
        Layout.maximumWidth: 292
        Layout.preferredHeight: Math.round(Math.max(142, Math.min(160, width * 0.52)))
        Layout.alignment: Qt.AlignVCenter
        radius: 12
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        // Static Preview Image (`cv-exercise-preview`)
        Image {
            id: exPreviewImg
            objectName: "nexusExercisePreviewImage"
            anchors.fill: parent
            source: (visible && exerciseCustomView.previewUrlStr.length > 0)
                ? exerciseCustomView.previewUrlStr
                : exerciseCustomView.animUrlStr
            sourceSize: Qt.size(480, 360)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: String(source).length > 0
        }

        // Animated Technique Demonstration (`cv-exercise-animation`)
        AnimatedImage {
            id: exAnimImg
            objectName: "nexusExerciseAnimatedImage"
            anchors.fill: parent
            visible: root.exerciseShowAnimation && exerciseCustomView.hasAnimation
            source: visible ? exerciseCustomView.animUrlStr : ""
            fillMode: Image.PreserveAspectCrop
            playing: visible && status === AnimatedImage.Ready && (root.workspace?.transitionSettled ?? true) && !Boolean(HostServices.GlobalStates?.regionSelectorOpen)
            asynchronous: true
            cache: false
        }

        // Fallback icon when no media exists
        MaterialSymbol {
            anchors.centerIn: parent
            visible: !exPreviewImg.visible && !exAnimImg.visible
            text: "fitness_center"
            iconSize: 42
            color: root.textMuted
        }

        // Top & Bottom Shade Overlays (`cv-exercise-media-shade`)
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.round(parent.height * 0.34)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.56) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.round(parent.height * 0.34)
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.72) }
            }
        }

        // Top Bar (`cv-exercise-media-top`): Level Pill (Left) + Play Demo Pill Button (Right)
        RowLayout {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 10
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 8

            // `.cv-exercise-level`
            Rectangle {
                id: exLevelPill
                objectName: "nexusExerciseLevelBadge"
                height: 26
                implicitWidth: exLevelPillRow.implicitWidth + 16
                radius: 13
                color: Qt.rgba(0.03, 0.05, 0.06, 0.80)
                border.width: 1
                border.color: Qt.rgba(
                    exerciseCustomView.activeLevelCol.r,
                    exerciseCustomView.activeLevelCol.g,
                    exerciseCustomView.activeLevelCol.b,
                    0.62
                )

                RowLayout {
                    id: exLevelPillRow
                    anchors.centerIn: parent
                    spacing: 6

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

            Item { Layout.fillWidth: true }

            // `.cv-exercise-play` (`Play demo` / `Pause demo`)
            Rectangle {
                id: exPlayDemoBtn
                objectName: "nexusExercisePlayDemoButton"
                height: 26
                implicitWidth: exPlayRow.implicitWidth + 16
                radius: 13
                color: (exPlayMouse.containsMouse || root.exerciseShowAnimation)
                    ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                    : Qt.rgba(0.03, 0.05, 0.06, 0.80)
                border.width: 1
                border.color: (exPlayMouse.containsMouse || root.exerciseShowAnimation)
                    ? root.accentColor
                    : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.62)
                opacity: exerciseCustomView.hasAnimation ? 1.0 : 0.55

                RowLayout {
                    id: exPlayRow
                    anchors.centerIn: parent
                    spacing: 6

                    // Circular Play/Pause Icon (`cv-exercise-play-icon`)
                    Rectangle {
                        width: 18
                        height: 18
                        radius: 9
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.62)

                        Canvas {
                            id: exPlayIconCanvas
                            anchors.fill: parent
                            readonly property bool isPlaying: root.exerciseShowAnimation
                            readonly property color iconColor: (exPlayMouse.containsMouse || root.exerciseShowAnimation)
                                ? root.textStrong
                                : root.accentColor
                            onIsPlayingChanged: if (visible) requestPaint()
                            onIconColorChanged: if (visible) requestPaint()
                            onVisibleChanged: if (visible) requestPaint()
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                ctx.fillStyle = String(iconColor);
                                if (isPlaying) {
                                    ctx.fillRect(5.8, 5, 2.2, 8);
                                    ctx.fillRect(10.0, 5, 2.2, 8);
                                } else {
                                    ctx.beginPath();
                                    ctx.moveTo(7, 5);
                                    ctx.lineTo(13, 9);
                                    ctx.lineTo(7, 13);
                                    ctx.closePath();
                                    ctx.fill();
                                }
                            }
                        }
                    }

                    Text {
                        id: exPlayLabel
                        objectName: "nexusExercisePlayDemoLabel"
                        text: !exerciseCustomView.hasAnimation
                            ? "No demo"
                            : (root.exerciseShowAnimation ? "Pause demo" : "Play demo")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.4
                        color: (exPlayMouse.containsMouse || root.exerciseShowAnimation)
                            ? root.textStrong
                            : root.accentColor
                    }
                }

                MouseArea {
                    id: exPlayMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: exerciseCustomView.hasAnimation
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.exerciseShowAnimation = !root.exerciseShowAnimation
                }
            }
        }

        // Bottom-Left Watermark Caption (`cv-exercise-media-caption`)
        Text {
            id: exMediaCaption
            objectName: "nexusExerciseMediaStateCaption"
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 12
            anchors.bottomMargin: 9
            text: root.exerciseShowAnimation ? "ANIMATED TECHNIQUE DEMONSTRATION" : "STATIC FIRST FRAME"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 9
            font.letterSpacing: 0.8
            color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.82)
        }
    }

    // Right Column: `.cv-exercise-summary` (Movement Library Eyebrow, Title, Subtitle, Fact Pills, Compact Bento Target Grid)
    ColumnLayout {
        Layout.fillWidth: true
        Layout.preferredWidth: 460
        Layout.alignment: Qt.AlignVCenter
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                objectName: "nexusExerciseEyebrow"
                text: "MOVEMENT LIBRARY"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.6
                color: root.accentColor
            }

            Item { Layout.fillWidth: true }

            // Classification Pill Chips (`cv-exercise-facts`: `[Strength] [Pull] [Isolation]`)
            RowLayout {
                spacing: 6

                Repeater {
                    model: [
                        exerciseCustomView.categoryDisplayStr,
                        exerciseCustomView.forceDisplayStr,
                        exerciseCustomView.mechanicDisplayStr
                    ]
                    delegate: Rectangle {
                        required property string modelData
                        height: 22
                        width: exFactChipTxt.implicitWidth + 16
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
                            text: "STEP BY STEP"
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
                        text: "Instructions & personal notes"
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

            // `.cv-exercise-note` body (`How to Perform` + interactive steps)
            ColumnLayout {
                visible: !(root.editingNoteBody && root.noteKind === "exercise")
                Layout.fillWidth: true
                Layout.leftMargin: 18
                Layout.rightMargin: 18
                Layout.topMargin: 10
                spacing: 4

                Text {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 4
                    horizontalAlignment: Text.AlignHCenter
                    text: "How to Perform"
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    color: root.textStrong
                }

                Repeater {
                    model: exerciseCustomView.livePreviewSteps
                    delegate: Item {
                        id: exStepItem
                        required property string modelData
                        required property int index
                        objectName: "nexusExerciseStep_" + String(index)
                        readonly property bool isChecked: index < root.exerciseActiveProgress
                        readonly property bool isLastStep: index === (exerciseCustomView.livePreviewSteps.length - 1)
                        Layout.fillWidth: true
                        implicitHeight: Math.max(46, exStepText.implicitHeight + 16)

                        // Rounded-Square Step Checkbox Control (`.cv-exercise-step-control` / `.cv-exercise-step-marker`)
                        Rectangle {
                            id: exStepCheckbox
                            objectName: "nexusExerciseStepCheckbox_" + String(exStepItem.index)
                            width: 26
                            height: 26
                            x: 0
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 8
                            color: exStepItem.isChecked
                                ? root.accentColor
                                : root.journalSubSurfaceBg
                            border.width: 2
                            border.color: (exStepCheckMouse.containsMouse || exStepItem.isChecked)
                                ? root.accentColor
                                : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)

                            // Checkmark (`cv-exercise-step-check`)
                            Canvas {
                                anchors.fill: parent
                                visible: exStepItem.isChecked
                                readonly property color markCol: root.onAccentColor
                                onMarkColChanged: if (visible) requestPaint()
                                onVisibleChanged: if (visible) requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    ctx.strokeStyle = String(markCol);
                                    ctx.lineWidth = 2.2;
                                    ctx.lineCap = "round";
                                    ctx.lineJoin = "round";
                                    ctx.beginPath();
                                    ctx.moveTo(7, 13.5);
                                    ctx.lineTo(11.2, 17.8);
                                    ctx.lineTo(19, 8.5);
                                    ctx.stroke();
                                }
                            }

                            MouseArea {
                                id: exStepCheckMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const targetProg = exStepItem.isChecked ? exStepItem.index : (exStepItem.index + 1);
                                    root.setExerciseStepProgress(targetProg);
                                }
                            }
                        }

                        // Step Paragraph Text aligned to ruled paper — click opens inline Live Preview Edit
                        Text {
                            id: exStepText
                            anchors.left: parent.left
                            anchors.leftMargin: 38
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: exStepItem.modelData
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 12
                            lineHeight: 22
                            lineHeightMode: Text.FixedHeight
                            color: exStepItem.isChecked ? root.textSecondary : root.textPrimary
                            wrapMode: Text.Wrap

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

                        Rectangle {
                            visible: !exStepItem.isLastStep
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: Qt.rgba(root.borderSubtle.r, root.borderSubtle.g, root.borderSubtle.b, 0.72)
                        }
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

// Right Column: `.cv-exercise-sidebar` (Target Map Anatomy + Movement Profile)
ColumnLayout {
    id: exSideCol
    Layout.fillWidth: true
    Layout.preferredWidth: 400
    Layout.minimumWidth: 320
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
                        Layout.fillWidth: false
                        spacing: 1
                        Text {
                            text: "TARGET MAP"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.4
                            color: root.accentColor
                        }
                        Text {
                            text: "Muscle focus"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }

                    Item { Layout.fillWidth: true }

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

            // `.cv-exercise-bodymap` Front & Back Human Anatomy Vector Map (sized generously to fill card width)
            Item {
                objectName: "nexusExerciseAnatomyStage"
                Layout.fillWidth: true
                implicitHeight: Math.max(
                    430,
                    Math.min(580, Math.round((exAnatomyCard.width > 0 ? exAnatomyCard.width : 360) * 1.44))
                )

                Canvas {
                    id: exAnatomyCanvas
                    objectName: "nexusExerciseBodyMapCanvas"
                    anchors.fill: parent
                    anchors.margins: 2
                    readonly property var primaryMuscles: (root.eView.primaryMuscles && root.eView.primaryMuscles.length > 0)
                        ? root.eView.primaryMuscles
                        : (root.dossier.muscleGroup ? String(root.dossier.muscleGroup).split(",") : [])
                    readonly property var secondaryMuscles: (root.eView.secondaryMuscles && root.eView.secondaryMuscles.length > 0)
                        ? root.eView.secondaryMuscles
                        : (root.dossier.secondaryMuscles ? String(root.dossier.secondaryMuscles).split(",") : [])
                    readonly property color primaryCol: root.accentColor
                    readonly property color secondaryCol: root.exerciseSecondaryMuscleColor
                    readonly property color surfaceCol: root.cardBg
                    readonly property color mutedCol: root.textMuted
                    readonly property color deepCol: root.cardDeepBg

                    onPrimaryMusclesChanged: if (visible) requestPaint()
                    onSecondaryMusclesChanged: if (visible) requestPaint()
                    onPrimaryColChanged: if (visible) requestPaint()
                    onSecondaryColChanged: if (visible) requestPaint()
                    onSurfaceColChanged: if (visible) requestPaint()
                    onWidthChanged: if (visible) requestPaint()
                    onHeightChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        const bodyFill = String(Qt.tint(surfaceCol, Qt.rgba(mutedCol.r, mutedCol.g, mutedCol.b, 0.16)));
                        const bodyStroke = String(Qt.rgba(mutedCol.r, mutedCol.g, mutedCol.b, 0.54));
                        const muscleFill = String(Qt.tint(surfaceCol, Qt.rgba(mutedCol.r, mutedCol.g, mutedCol.b, 0.24)));
                        const muscleStroke = String(Qt.tint(deepCol, Qt.rgba(mutedCol.r, mutedCol.g, mutedCol.b, 0.22)));
                        const secStroke = String(secondaryCol);
                        const priStroke = String(primaryCol);
                        const secGlowOuter = String(Qt.rgba(secondaryCol.r, secondaryCol.g, secondaryCol.b, 0.02));
                        const secGlowInner = String(Qt.rgba(secondaryCol.r, secondaryCol.g, secondaryCol.b, 0.10));
                        const secRim = String(Qt.rgba(secondaryCol.r, secondaryCol.g, secondaryCol.b, 0.18));
                        const priGlowOuter = String(Qt.rgba(primaryCol.r, primaryCol.g, primaryCol.b, 0.03));
                        const priGlowInner = String(Qt.rgba(primaryCol.r, primaryCol.g, primaryCol.b, 0.12));
                        const priRim = String(Qt.rgba(primaryCol.r, primaryCol.g, primaryCol.b, 0.22));
                        ExerciseAnatomyData.paintAnatomyMap(
                            ctx,
                            width,
                            height,
                            primaryMuscles,
                            secondaryMuscles,
                            {
                                bodyFill: bodyFill,
                                bodyStroke: bodyStroke,
                                muscleFill: muscleFill,
                                muscleStroke: muscleStroke,
                                secondaryFill: String(Qt.rgba(secondaryCol.r, secondaryCol.g, secondaryCol.b, 0.50)),
                                secondaryStroke: secStroke,
                                secondaryGlowOuter: secGlowOuter,
                                secondaryGlowInner: secGlowInner,
                                secondaryRim: secRim,
                                primaryFill: String(Qt.rgba(primaryCol.r, primaryCol.g, primaryCol.b, 0.58)),
                                primaryStroke: priStroke,
                                primaryGlowOuter: priGlowOuter,
                                primaryGlowInner: priGlowInner,
                                primaryRim: priRim,
                                labelColor: String(mutedCol)
                            }
                        );
                    }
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
