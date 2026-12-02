import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: tagPill
    property var srRoot: null
    property string label: ""
    implicitWidth: 38
    implicitHeight: 20
    radius: 5
    color: srRoot ? srRoot.colSurfaceElevated : Appearance.colors.colLayer2
    StyledText {
        anchors.centerIn: parent
        text: tagPill.label
        font.pixelSize: Appearance.font.pixelSize.smallest
        font.weight: Font.Medium
        color: tagPill.srRoot ? tagPill.srRoot.colSubtext : Appearance.colors.colSubtext
    }
}
