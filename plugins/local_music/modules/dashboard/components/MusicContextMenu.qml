pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.waffle.looks as Waffle
import "." as MusicComp

Rectangle {
    id: contextMenuOverlay
    required property var hostRoot
    readonly property var root: hostRoot

    color: "transparent"

    MouseArea {
        anchors.fill: parent
        onClicked: root.contextMenuVisible = false
    }

    Rectangle {
        x: root.contextMenuX
        y: root.contextMenuY
        width: 196
        implicitHeight: ctxCol.implicitHeight + 10
        radius: root.isWaffle ? Waffle.Looks.radius.medium : Appearance.rounding.small
        color: root.colBg
        border.width: 1
        border.color: root.colBorder

        ColumnLayout {
            id: ctxCol
            anchors.fill: parent
            anchors.margins: 5
            spacing: 2

            Repeater {
                model: root.contextActions
                delegate: MusicComp.MusicSidebarNavItem {
                    required property var modelData
                    hostRoot: contextMenuOverlay.root
                    iconName: modelData.icon ?? ""
                    labelText: modelData.label ?? ""
                    onClicked: {
                        root.contextMenuVisible = false;
                        if (typeof modelData.action === "function")
                            modelData.action();
                    }
                }
            }
        }
    }
}
