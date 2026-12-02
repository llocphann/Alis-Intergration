pragma ComponentBehavior: Bound
import QtQuick
import Qt5Compat.GraphicalEffects
import qs.modules.common.widgets
import qs.modules.common.functions

Rectangle {
    id: artBox
    required property var hostRoot
    readonly property var root: hostRoot
    property string artSource: ""
    property string fallbackIcon: "music_note"
    property real iconScale: 0.44
    property bool circular: false
    radius: circular ? width / 2 : 6
    color: root ? root.colSurface : "transparent"
    border.width: 1
    border.color: root ? ColorUtils.applyAlpha(root.colBorder, 0.5) : "transparent"
    clip: true

    Image {
        id: coverImg
        anchors.fill: parent
        source: artBox.artSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        sourceSize: Qt.size(Math.max(1, Math.round(artBox.width)), Math.max(1, Math.round(artBox.height)))
        visible: artBox.artSource.length > 0 && status === Image.Ready
        layer.enabled: artBox.circular
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: coverImg.width
                height: coverImg.height
                radius: artBox.radius
            }
        }
    }

    MaterialSymbol {
        anchors.centerIn: parent
        visible: !coverImg.visible
        text: artBox.fallbackIcon
        iconSize: Math.max(14, Math.round(Math.min(artBox.width, artBox.height) * artBox.iconScale))
        color: root ? root.colSubtext : "transparent"
    }
}
