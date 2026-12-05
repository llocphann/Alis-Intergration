pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Rectangle {
    id: root

    required property Item target

    property color surfaceColor: Appearance.colors.colLayer1Base
    property color iconColor: Appearance.colors.colOnSurface
    property color hoverColor: ColorUtils.tonalStep(Appearance.colors.colLayer1Base, 0.05)
    property color accentColor: Appearance.colors.colPrimary

    implicitHeight: 30
    implicitWidth: controlsRow.implicitWidth + 8
    radius: 15
    color: ColorUtils.transparentize(root.surfaceColor, 0.12)
    border.width: 1
    border.color: ColorUtils.transparentize(root.iconColor, 0.86)

    Row {
        id: controlsRow
        anchors.centerIn: parent
        spacing: 2

        Rectangle {
            objectName: "bodyOrbitLeftButton"
            width: 28
            height: 28
            radius: 14
            color: leftMouse.containsMouse ? root.hoverColor : "transparent"

            MaterialSymbol {
                anchors.centerIn: parent
                text: "chevron_left"
                iconSize: 18
                color: leftMouse.containsMouse ? root.accentColor : root.iconColor
            }

            MouseArea {
                id: leftMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.target && typeof root.target.animateToYaw === "function")
                        root.target.animateToYaw(root.target.yawDeg - 45)
                }

                StyledToolTip { text: Translation.tr("Rotate left") }
            }
        }

        Rectangle {
            objectName: "bodyOrbitResetDial"
            width: 28
            height: 28
            radius: 14
            color: resetMouse.containsMouse ? root.hoverColor : "transparent"

            Rectangle {
                anchors.centerIn: parent
                width: 20
                height: 20
                radius: 10
                color: "transparent"
                border.width: 1.5
                border.color: ColorUtils.transparentize(root.iconColor, 0.55)

                Item {
                    anchors.fill: parent
                    rotation: root.target ? (Number(root.target.yawDeg) || 0) : 0

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: -1
                        color: root.accentColor
                    }
                }
            }

            MouseArea {
                id: resetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.target && typeof root.target.animateToYaw === "function")
                        root.target.animateToYaw(22)
                }

                StyledToolTip { text: Translation.tr("Reset view") }
            }
        }

        Rectangle {
            objectName: "bodyOrbitRightButton"
            width: 28
            height: 28
            radius: 14
            color: rightMouse.containsMouse ? root.hoverColor : "transparent"

            MaterialSymbol {
                anchors.centerIn: parent
                text: "chevron_right"
                iconSize: 18
                color: rightMouse.containsMouse ? root.accentColor : root.iconColor
            }

            MouseArea {
                id: rightMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.target && typeof root.target.animateToYaw === "function")
                        root.target.animateToYaw(root.target.yawDeg + 45)
                }

                StyledToolTip { text: Translation.tr("Rotate right") }
            }
        }
    }
}
