pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

RippleButton {
    id: pillBtn
    property var hostRoot: null
    readonly property var root: hostRoot
    property string iconName: ""
    property string label: ""
    property bool accentFill: false
    property bool subtleDanger: false
    implicitHeight: 32
    implicitWidth: label.length > 0 ? (pillInnerRow.implicitWidth + 20) : 32
    buttonRadius: 16
    Accessible.name: label.length > 0 ? label : iconName
    colBackground: pillBtn.accentFill
        ? root.colAccentFill
        : pillBtn.toggled
            ? root.colToggledBg
            : root.colCardElevated
    colBackgroundHover: pillBtn.accentFill
        ? ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
        : root.colCardHover
    colBackgroundToggled: pillBtn.accentFill
        ? root.colAccentFill
        : root.colToggledBg
    colBackgroundToggledHover: pillBtn.accentFill
        ? ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
        : ColorUtils.tonalStep(root.colToggledBg, root.tonalDir * 0.04, 1.05)
    contentItem: Item {
        implicitWidth: pillInnerRow.implicitWidth
        implicitHeight: pillInnerRow.implicitHeight
        Row {
            id: pillInnerRow
            anchors.centerIn: parent
            spacing: 5
            MaterialSymbol {
                visible: pillBtn.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: pillBtn.iconName
                iconSize: 16
                color: pillBtn.accentFill
                    ? root.colOnAccent
                    : pillBtn.subtleDanger
                        ? root.colErrorText
                        : pillBtn.toggled
                            ? root.colOnToggled
                            : root.colText
            }
            StyledText {
                visible: pillBtn.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: pillBtn.label
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: pillBtn.accentFill ? Font.DemiBold : Font.Medium
                color: pillBtn.accentFill
                    ? root.colOnAccent
                    : pillBtn.subtleDanger
                        ? root.colErrorText
                        : pillBtn.toggled
                            ? root.colOnToggled
                            : root.colText
            }
        }
    }
}
