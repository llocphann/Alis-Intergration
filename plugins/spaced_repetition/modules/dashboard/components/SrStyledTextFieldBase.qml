import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ToolbarTextField {
    id: styledField
    property var srRoot: null
    Layout.fillHeight: false
    implicitHeight: 38
    leftPadding: 12
    rightPadding: 12
    colBackground: srRoot ? srRoot.colSurfaceElevated : Appearance.colors.colLayer2
    color: srRoot ? srRoot.colText : Appearance.colors.colOnLayer1
    placeholderTextColor: srRoot ? srRoot.colSubtext : Appearance.colors.colSubtext
    selectByMouse: true
    cursorVisible: activeFocus
    background: Rectangle {
        color: styledField.colBackground
        radius: Appearance.rounding.full
        border.width: styledField.activeFocus ? 1.5 : 0
        border.color: styledField.activeFocus ? Appearance.colors.colPrimary : "transparent"
    }
}
