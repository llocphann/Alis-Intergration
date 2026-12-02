pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.waffle.looks as Waffle

RippleButton {
    id: pillBtn
    required property var hostRoot
    readonly property var root: hostRoot
    property string iconName: ""
    property string labelText: ""
    property bool primaryFill: false
    implicitHeight: 30
    implicitWidth: pillRow.implicitWidth + (labelText.length > 0 ? 20 : 12)
    buttonRadius: root?.isWaffle ? Waffle.Looks.radius.medium : Appearance.rounding.full
    colBackground: root ? (primaryFill ? root.accent : root.colSurface) : "transparent"
    colBackgroundHover: root ? (primaryFill ? ColorUtils.applyAlpha(root.accent, 0.85) : root.colSurfaceHover) : "transparent"
    contentItem: Item {
        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 5
            MaterialSymbol {
                visible: pillBtn.iconName.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: pillBtn.iconName
                iconSize: 16
                color: root ? (pillBtn.primaryFill ? root.colOnAccent : root.colText) : "transparent"
            }
            StyledText {
                visible: pillBtn.labelText.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: pillBtn.labelText
                font.family: root ? root.uiFont : Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: pillBtn.primaryFill ? Font.DemiBold : Font.Medium
                color: root ? (pillBtn.primaryFill ? root.colOnAccent : root.colText) : "transparent"
            }
        }
    }
}
