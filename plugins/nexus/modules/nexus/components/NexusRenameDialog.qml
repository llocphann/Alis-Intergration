import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: nexusRenameDialog
    required property var workspace
    required property var settledColors
    readonly property var root: workspace
    property alias renameInput: renameInput
    objectName: "nexusRenameDialog"
    visible: root.renameDialogOpen
    z: 750
    implicitWidth: 380
    width: 380
    implicitHeight: renameCol.implicitHeight + 28
    height: implicitHeight
    radius: 10
    color: settledColors.colLayer1
    border.width: 1
    border.color: settledColors.colPrimary

    ColumnLayout {
        id: renameCol
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        StyledText {
            text: "Rename"
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.Bold
            color: settledColors.colPrimary
        }
        StyledText {
            text: root.renameDialogOldPath
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: settledColors.colSubtext
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: 6
            color: settledColors.colLayer0
            border.width: 1
            border.color: renameInput.activeFocus ? settledColors.colPrimary : settledColors.colLayer0Border

            TextInput {
                id: renameInput
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                font.pixelSize: Appearance.font.pixelSize.small
                color: settledColors.colOnLayer1
                selectByMouse: true
                focus: root.renameDialogOpen
                Component.onCompleted: {
                    if (root && root.renameDialogOpen)
                        renameInput.text = String(root.renameDialogNewName ?? "");
                }
                Connections {
                    target: root
                    function onRenameDialogOpenChanged(): void {
                        if (root.renameDialogOpen)
                            renameInput.text = String(root.renameDialogNewName ?? "");
                    }
                }
                onAccepted: {
                    if (inputMethodComposing)
                        return;
                    const newName = text.trim();
                    if (newName.length > 0 && root.nexus) {
                        const oldP = root.renameDialogOldPath;
                        let newP = newName;
                        if (oldP.includes("/")) {
                            const dir = oldP.substring(0, oldP.lastIndexOf("/"));
                            newP = dir + "/" + newName;
                        }
                        if (!newP.endsWith(".md") && oldP.endsWith(".md")) {
                            newP += ".md";
                        }
                        root.nexus.renamePath(oldP, newP);
                    }
                    root.renameDialogOpen = false;
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    root.renameDialogOpen = false;
                    event.accepted = true;
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignRight
            spacing: 8
            Rectangle {
                implicitWidth: 80
                implicitHeight: 30
                radius: 6
                color: cancelBtnMouse.containsMouse ? settledColors.colLayer2Hover : settledColors.colLayer2
                StyledText {
                    anchors.centerIn: parent
                    text: "Cancel"
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: settledColors.colSubtext
                }
                MouseArea {
                    id: cancelBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.renameDialogOpen = false
                }
            }
            Rectangle {
                implicitWidth: 80
                implicitHeight: 30
                radius: 6
                color: renameBtnMouse.containsMouse ? settledColors.colPrimary : settledColors.colSecondaryContainer
                StyledText {
                    anchors.centerIn: parent
                    text: "Rename"
                    font.weight: Font.DemiBold
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: renameBtnMouse.containsMouse ? settledColors.colOnPrimary : settledColors.colOnSecondaryContainer
                }
                MouseArea {
                    id: renameBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: renameInput.accepted()
                }
            }
        }
    }
}
