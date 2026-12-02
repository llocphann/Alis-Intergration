pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

ScrollBar {
    id: sb
    required property var hostRoot
    readonly property var root: hostRoot
    policy: (root?.showMusicScrollbars ?? false) ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
    visible: (root?.showMusicScrollbars ?? false) && sb.size > 0 && sb.size < 0.999
    implicitWidth: orientation === Qt.Vertical ? 7 : 0
    implicitHeight: orientation === Qt.Horizontal ? 7 : 0
    background: Item { visible: false }
    contentItem: Rectangle {
        implicitWidth: 5
        implicitHeight: 5
        radius: 2.5
        color: root ? root.accent : "transparent"
        opacity: (root?.showMusicScrollbars ?? false) && sb.size > 0 && sb.size < 0.999
            ? (sb.pressed ? 0.95 : sb.hovered ? 0.85 : 0.65)
            : 0
    }
}
