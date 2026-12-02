pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.waffle.looks as Waffle

RippleButton {
    id: navItem
    required property var hostRoot
    readonly property var root: hostRoot
    property string iconName: "home"
    property string labelText: ""
    property bool activeItem: false
    property bool indented: false
    property string trailingText: ""
    Layout.fillWidth: true
    implicitHeight: 28
    buttonRadius: root?.isWaffle ? Waffle.Looks.radius.small : Appearance.rounding.small
    colBackground: root && activeItem ? ColorUtils.applyAlpha(root.accent, 0.16) : "transparent"
    colBackgroundHover: root ? (activeItem ? ColorUtils.applyAlpha(root.accent, 0.22) : root.colSurfaceHover) : "transparent"
    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: navItem.indented ? 22 : 8
        anchors.rightMargin: 8
        spacing: 7
        MaterialSymbol {
            visible: navItem.iconName.length > 0
            text: navItem.iconName
            iconSize: 16
            color: root ? (navItem.activeItem ? root.accent : root.colSubtext) : "transparent"
        }
        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: navItem.labelText
            font.family: root ? root.uiFont : Appearance.font.family.main
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: navItem.activeItem ? Font.DemiBold : Font.Normal
            color: root ? (navItem.activeItem ? root.colText : root.colSubtext) : "transparent"
            elide: Text.ElideRight
        }
        StyledText {
            visible: navItem.trailingText.length > 0
            text: navItem.trailingText
            font.family: root ? root.uiFont : Appearance.font.family.main
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: root ? root.colSubtext : "transparent"
        }
    }
}
