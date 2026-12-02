import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: nexusTagActionDialog
    required property var workspace
    required property var settledColors
    readonly property var root: workspace
    property alias tagActionInput: tagActionInput
    objectName: "nexusTagActionDialog"
    visible: root.tagDialogOpen
    z: 752
    implicitWidth: 400
    width: 400
    implicitHeight: tagActionCol.implicitHeight + 28
    height: implicitHeight
    radius: 10
    color: settledColors.colLayer1
    border.width: 1
    border.color: settledColors.colPrimary

    ColumnLayout {
        id: tagActionCol
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MaterialSymbol {
                text: root.tagDialogMode === "merge" ? "merge_type" : "drive_file_rename_outline"
                iconSize: 18
                color: settledColors.colPrimary
            }
            StyledText {
                Layout.fillWidth: true
                text: root.tagDialogMode === "merge" ? "Merge Tag Across Vault" : "Rename Tag Across Vault"
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: settledColors.colPrimary
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: (root.tagDialogMode === "merge" ? "Merge #" : "Rename #") + root.tagDialogSourceTag + " into:"
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: settledColors.colSubtext
            elide: Text.ElideMiddle
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: 6
            color: settledColors.colLayer0
            border.width: 1
            border.color: tagActionInput.activeFocus ? settledColors.colPrimary : settledColors.colLayer0Border

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 4
                StyledText {
                    text: "#"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Bold
                    color: settledColors.colPrimary
                }
                TextInput {
                    id: tagActionInput
                    objectName: "nexusTagActionInput"
                    Layout.fillWidth: true
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: settledColors.colOnLayer1
                    selectByMouse: true
                    focus: root.tagDialogOpen
                    Component.onCompleted: {
                        if (root && root.tagDialogOpen)
                            tagActionInput.text = String(root.tagDialogTargetTag ?? "");
                    }
                    Connections {
                        target: root
                        function onTagDialogOpenChanged(): void {
                            if (root.tagDialogOpen)
                                tagActionInput.text = String(root.tagDialogTargetTag ?? "");
                        }
                        function onTagDialogTargetTagChanged(): void {
                            if (root.tagDialogOpen && !tagActionInput.activeFocus && !tagActionInput.inputMethodComposing)
                                tagActionInput.text = String(root.tagDialogTargetTag ?? "");
                        }
                    }
                    onAccepted: {
                        if (inputMethodComposing)
                            return;
                        const nextTag = text.trim().replace(/^#+/, "");
                        if (nextTag.length > 0 && nextTag !== root.tagDialogSourceTag && root.nexus) {
                            if (root.tagDialogMode === "merge")
                                root.nexus.mergeTag(root.tagDialogSourceTag, nextTag, root.tagDialogIncludeSubtags);
                            else
                                root.nexus.renameTag(root.tagDialogSourceTag, nextTag, root.tagDialogIncludeSubtags);
                        }
                        root.tagDialogOpen = false;
                        root.restoreWorkspaceFocus();
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        root.tagDialogOpen = false;
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                    }
                }
            }
        }

        // Existing Tag Quick-Pick Suggestions when Merging
        Flow {
            id: tagMergeSuggestions
            objectName: "nexusTagMergeSuggestions"
            visible: root.tagDialogMode === "merge" && mergeCandidateTags.length > 0
            Layout.fillWidth: true
            spacing: 5
            readonly property var mergeCandidateTags: {
                if (root.tagDialogMode !== "merge")
                    return [];
                const srcLow = root.tagDialogSourceTag.toLowerCase();
                const q = tagActionInput.text.trim().replace(/^#+/, "").toLowerCase();
                const all = root.nexus?.tags ?? [];
                const out = [];
                for (let i = 0; i < all.length && out.length < 8; ++i) {
                    const rawName = String(all[i]?.tag ?? all[i]?.name ?? "").replace(/^#+/, "").trim();
                    if (rawName.length === 0 || rawName.toLowerCase() === srcLow)
                        continue;
                    if (q.length > 0 && rawName.toLowerCase().indexOf(q) === -1)
                        continue;
                    out.push(rawName);
                }
                return out;
            }

            Repeater {
                model: tagMergeSuggestions.mergeCandidateTags
                delegate: Rectangle {
                    required property string modelData
                    height: 22
                    width: sugTxt.implicitWidth + 12
                    radius: 11
                    color: sugMouse.containsMouse ? settledColors.colSecondaryContainer : settledColors.colLayer2
                    border.width: 1
                    border.color: sugMouse.containsMouse ? settledColors.colPrimary : settledColors.colLayer0Border
                    StyledText {
                        id: sugTxt
                        anchors.centerIn: parent
                        text: "#" + modelData
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        color: sugMouse.containsMouse ? settledColors.colPrimary : settledColors.colOnLayer1
                    }
                    MouseArea {
                        id: sugMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            tagActionInput.text = modelData;
                            root.tagDialogTargetTag = modelData;
                        }
                    }
                }
            }
        }

        // Include nested subtags checkbox
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
                radius: 4
                color: root.tagDialogIncludeSubtags ? settledColors.colPrimary : settledColors.colLayer0
                border.width: 1
                border.color: root.tagDialogIncludeSubtags ? settledColors.colPrimary : settledColors.colLayer0Border
                MaterialSymbol {
                    visible: root.tagDialogIncludeSubtags
                    anchors.centerIn: parent
                    text: "check"
                    iconSize: 12
                    color: settledColors.colOnPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tagDialogIncludeSubtags = !root.tagDialogIncludeSubtags
                }
            }
            StyledText {
                Layout.fillWidth: true
                text: "Include nested subtags (#" + root.tagDialogSourceTag + "/...)"
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: settledColors.colOnLayer1
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Item { Layout.fillWidth: true }
            Rectangle {
                implicitWidth: 80
                implicitHeight: 30
                radius: 6
                color: cancelTagBtnMouse.containsMouse ? settledColors.colLayer2Hover : settledColors.colLayer2
                StyledText {
                    anchors.centerIn: parent
                    text: "Cancel"
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: settledColors.colSubtext
                }
                MouseArea {
                    id: cancelTagBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.tagDialogOpen = false;
                        root.restoreWorkspaceFocus();
                    }
                }
            }
            Rectangle {
                implicitWidth: 92
                implicitHeight: 30
                radius: 6
                color: applyTagBtnMouse.containsMouse ? settledColors.colPrimary : settledColors.colSecondaryContainer
                StyledText {
                    anchors.centerIn: parent
                    text: root.tagDialogMode === "merge" ? "Merge Tag" : "Rename Tag"
                    font.weight: Font.DemiBold
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: applyTagBtnMouse.containsMouse ? settledColors.colOnPrimary : settledColors.colOnSecondaryContainer
                }
                MouseArea {
                    id: applyTagBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tagActionInput.accepted()
                }
            }
        }
    }
}
