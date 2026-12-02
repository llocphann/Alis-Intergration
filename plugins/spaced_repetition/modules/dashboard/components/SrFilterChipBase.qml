import QtQuick
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: chip
    property var srRoot: null
    focusPolicy: Qt.NoFocus
    releaseAction: () => {
        if (chip.srRoot && chip.srRoot.subTab === "study")
            Qt.callLater(() => chip.srRoot.focusPrimarySurface())
    }
    property string label: ""
    property string iconName: ""
    property string tooltipText: ""
    property bool activeChip: false
    property color badgeColor: Appearance.colors.colPrimary
    property bool showDot: false
    readonly property bool iconOnly: chip.label.length === 0 && chip.iconName.length > 0
    implicitHeight: 30
    implicitWidth: iconOnly ? 30 : Math.max(30, chipRow.implicitWidth + 20)
    buttonRadius: Appearance.rounding.full
    toggled: activeChip
    colBackground: activeChip
        ? Qt.alpha(chip.badgeColor, 0.16)
        : (chip.srRoot ? chip.srRoot.colSurfaceElevated : Appearance.colors.colLayer2)
    colBackgroundHover: activeChip
        ? Qt.alpha(chip.badgeColor, 0.24)
        : (chip.srRoot ? chip.srRoot.colBoxHover : Appearance.colors.colLayer2Hover)
    colBackgroundToggled: Qt.alpha(chip.badgeColor, 0.18)
    colBackgroundToggledHover: Qt.alpha(chip.badgeColor, 0.26)
    Rectangle {
        anchors.fill: parent
        radius: chip.buttonRadius
        color: "transparent"
        border.width: chip.activeChip ? 1 : 0
        border.color: chip.activeChip ? Qt.alpha(chip.badgeColor, 0.45) : "transparent"
    }
    contentItem: Item {
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 5
            Rectangle {
                visible: chip.showDot
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: chip.badgeColor
            }
            MaterialSymbol {
                visible: chip.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: chip.iconName
                iconSize: chip.iconOnly ? 17 : 15
                color: chip.activeChip ? chip.badgeColor : (chip.srRoot ? chip.srRoot.colSubtext : Appearance.colors.colSubtext)
            }
            StyledText {
                visible: chip.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: chip.label
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: chip.activeChip ? Font.DemiBold : Font.Normal
                color: chip.activeChip
                    ? (chip.srRoot ? chip.srRoot.colText : Appearance.colors.colOnLayer1)
                    : (chip.srRoot ? chip.srRoot.colSubtext : Appearance.colors.colSubtext)
            }
        }
    }
    StyledToolTip {
        visible: chip.hovered && chip.tooltipText.length > 0
        text: chip.tooltipText
    }
}
