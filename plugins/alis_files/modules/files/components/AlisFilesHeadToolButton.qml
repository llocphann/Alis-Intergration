pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: headBtn
    property string iconName: ""
    property int btnIconSize: 18
    implicitWidth: 32
    implicitHeight: 32
    buttonRadius: 9
    colBackground: "transparent"
    colBackgroundHover: Qt.alpha(Appearance.colors.colOnSurface, 0.09)
    colBackgroundToggled: Appearance.colors.colSecondaryContainer
    colBackgroundToggledHover: Qt.alpha(Appearance.colors.colSecondaryContainer, 0.86)
    colRipple: Qt.alpha(Appearance.colors.colOnSurface, 0.14)
    colRippleToggled: Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.16)
    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        text: headBtn.iconName
        iconSize: headBtn.btnIconSize
        color: headBtn.toggled
            ? Appearance.colors.colOnSecondaryContainer
            : (headBtn.buttonHovered ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant)
        opacity: headBtn.enabled ? 1.0 : 0.35
    }
}
