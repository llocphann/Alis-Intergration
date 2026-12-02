import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: morphPill
    property var srRoot: null
    property string morphText: ""
    property real maxStripWidth: 560
    visible: morphPill.morphText.length > 0
    implicitHeight: 22
    implicitWidth: Math.min(morphPill.maxStripWidth, morphRow.implicitWidth + 16)
    radius: 6
    color: srRoot ? srRoot.colAnalyticsSubBoxBg : Appearance.colors.colLayer2
    border.width: 0
    Row {
        id: morphRow
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 8
        spacing: 6
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: "account_tree"
            iconSize: 13
            color: morphPill.srRoot ? morphPill.srRoot.colSubtext : Appearance.colors.colSubtext
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Math.max(120, morphPill.maxStripWidth - 28), implicitWidth)
            elide: Text.ElideRight
            text: morphPill.morphText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Normal
            color: morphPill.srRoot ? morphPill.srRoot.colSubtext : Appearance.colors.colSubtext
        }
    }
}
