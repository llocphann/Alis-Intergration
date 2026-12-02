import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: nexusContextMenuPopup
    required property var workspace
    required property var settledColors
    readonly property var root: workspace
    objectName: "nexusContextMenuPopup"
    visible: root.contextMenuOpen
    z: 701
    x: Math.max(8, Math.min(root.width - width - 8, root.contextMenuX))
    y: Math.max(8, Math.min(root.height - height - 8, root.contextMenuY))
    width: 220
    implicitHeight: contextMenuCol.implicitHeight + 12
    height: implicitHeight
    radius: 9
    color: settledColors.colLayer1
    border.width: 1
    border.color: settledColors.colLayer0Border

    ColumnLayout {
        id: contextMenuCol
        anchors.fill: parent
        anchors.margins: 6
        spacing: 2

        RowLayout {
            visible: Boolean(root.contextMenuData?.title)
            Layout.fillWidth: true
            Layout.preferredHeight: 24
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            spacing: 6
            MaterialSymbol {
                text: root.contextMenuData?.isDir ? "folder" : (root.contextMenuData?.type === "tag" ? "tag" : "description")
                iconSize: 13
                color: settledColors.colSubtext
            }
            StyledText {
                Layout.fillWidth: true
                text: String(root.contextMenuData?.title ?? "")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                color: settledColors.colSubtext
                elide: Text.ElideRight
            }
        }

        Rectangle {
            visible: Boolean(root.contextMenuData?.title)
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            Layout.bottomMargin: 2
            color: settledColors.colLayer0Border
        }

        Repeater {
            model: root.contextMenuOpen ? root.getContextMenuActions() : []
            delegate: Item {
                Layout.fillWidth: true
                Layout.preferredHeight: modelData.separator ? 7 : 30
                Rectangle {
                    anchors.fill: parent
                    visible: !modelData.separator
                    radius: 6
                    color: itemMouse.containsMouse
                        ? (modelData.isDestructive ? Qt.rgba(settledColors.colError.r, settledColors.colError.g, settledColors.colError.b, 0.18) : settledColors.colSecondaryContainer)
                        : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8
                        MaterialSymbol {
                            text: String(modelData.icon ?? "")
                            iconSize: 15
                            color: modelData.isDestructive ? settledColors.colError : (itemMouse.containsMouse ? settledColors.colPrimary : settledColors.colSubtext)
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: String(modelData.label ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: modelData.isDestructive ? settledColors.colError : (itemMouse.containsMouse ? settledColors.colOnSecondaryContainer : settledColors.colOnLayer1)
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: itemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (typeof modelData.onTrigger === "function") {
                                modelData.onTrigger();
                            }
                        }
                    }
                }
                Rectangle {
                    visible: Boolean(modelData.separator)
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    height: 1
                    color: settledColors.colLayer0Border
                }
            }
        }
    }
}
