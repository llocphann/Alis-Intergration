pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.waffle.looks as Waffle
import "." as MusicComp

Rectangle {
    id: playlistDialog
    required property var hostRoot
    readonly property var root: hostRoot
    property alias playlistNameInput: playlistNameInput

    color: Qt.rgba(0, 0, 0, 0.52)

    MouseArea {
        anchors.fill: parent
        onClicked: root.playlistDialogVisible = false
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(340, parent.width - 32)
        implicitHeight: plDialogCol.implicitHeight + 28
        radius: root.isWaffle ? Waffle.Looks.radius.medium : Appearance.rounding.normal
        color: root.colBg
        border.width: 1
        border.color: root.colBorder

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: plDialogCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            StyledText {
                text: Translation.tr("Save as Local Playlist")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: root.colText
            }

            MaterialTextField {
                id: playlistNameInput
                objectName: "musicPlaylistName"
                Layout.fillWidth: true
                placeholderText: Translation.tr("Playlist name…")
                Keys.onEscapePressed: root.playlistDialogVisible = false
                Keys.onReturnPressed: root.commitPlaylist()
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                MusicComp.MusicPillButton {
                    hostRoot: playlistDialog.root
                    labelText: Translation.tr("Cancel")
                    onClicked: root.playlistDialogVisible = false
                }
                MusicComp.MusicPillButton {
                    hostRoot: playlistDialog.root
                    primaryFill: true
                    labelText: Translation.tr("Save")
                    onClicked: root.commitPlaylist()
                }
            }
        }
    }
}
