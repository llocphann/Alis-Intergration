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

FocusScope {
    id: field

    property var hostRoot: null
    readonly property var root: hostRoot
    property string label: ""
    property string unit: ""
    property string placeholderText: "—"
    property string tooltipText: ""
    property bool errorState: false
    property bool compact: false
    property string leadingIcon: ""
    property int inputMethodHints: Qt.ImhFormattedNumbersOnly
    property alias text: fieldInput.text

    signal accepted()
    signal editingFinished()
    signal escapePressed()

    function forceActiveFocus(): void {
        fieldInput.forceActiveFocus()
    }

    function clear(): void {
        fieldInput.clear()
    }

    function selectAll(): void {
        fieldInput.selectAll()
    }

    implicitWidth: 112
    implicitHeight: field.compact ? 42 : 46
    Layout.minimumWidth: 0

    readonly property color _bgBase: field.root ? field.root.colInputBg : Appearance.colors.colLayer2
    readonly property color _bgHover: field.root
        ? ColorUtils.mix(field._bgBase, field.root.colCardHover, 0.50)
        : Appearance.colors.colLayer2Hover
    readonly property color _bgFocus: field.root
        ? ColorUtils.mix(field._bgBase, field.root.colAccentFill, 0.90)
        : field._bgHover
    readonly property color _borderRest: field.root
        ? ColorUtils.transparentize(field.root.colInputBorder, 0.42)
        : Qt.alpha(Appearance.colors.colOutline, 0.24)
    readonly property color _borderFocus: field.root ? field.root.colAccent : Appearance.colors.colPrimary
    readonly property color _borderError: field.root ? field.root.colErrorText : Appearance.colors.colError
    readonly property color _textCol: field.root ? field.root.colText : Appearance.colors.colOnSurface
    readonly property color _subCol: field.root ? field.root.colSubtext : Appearance.colors.colSubtext
    readonly property color _unitBg: field.root
        ? ColorUtils.tonalStep(field._bgBase, -field.root.tonalDir * 0.018, 1.03)
        : Appearance.colors.colLayer1

    Rectangle {
        id: box
        anchors.fill: parent
        radius: 10
        color: fieldInput.activeFocus
            ? field._bgFocus
            : (fieldMouse.containsMouse ? field._bgHover : field._bgBase)
        border.width: (field.errorState || fieldInput.activeFocus) ? 1.5 : 1
        border.color: field.errorState
            ? field._borderError
            : (fieldInput.activeFocus ? field._borderFocus : field._borderRest)

        Behavior on color {
            enabled: Appearance.animationsEnabled
            ColorAnimation { duration: 120 }
        }
        Behavior on border.color {
            enabled: Appearance.animationsEnabled
            ColorAnimation { duration: 120 }
        }

        ColumnLayout {
            anchors {
                fill: parent
                leftMargin: 9
                rightMargin: 8
                topMargin: field.compact ? 4 : 5
                bottomMargin: field.compact ? 4 : 5
            }
            spacing: 1

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 4

                StyledText {
                    visible: field.label.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: field.label
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: field.errorState
                        ? field._borderError
                        : (fieldInput.activeFocus ? field._borderFocus : field._subCol)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 4

                MaterialSymbol {
                    visible: field.leadingIcon.length > 0
                    text: field.leadingIcon
                    iconSize: 14
                    color: fieldInput.activeFocus ? field._borderFocus : field._subCol
                }

                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    implicitHeight: fieldInput.implicitHeight

                    TextInput {
                        id: fieldInput
                        focus: true
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                        }
                        color: field._textCol
                        selectionColor: field.root ? Qt.alpha(field.root.colAccentFill, 0.35) : Qt.alpha(Appearance.colors.colPrimary, 0.35)
                        selectedTextColor: field._textCol
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        selectByMouse: true
                        clip: true
                        inputMethodHints: field.inputMethodHints
                        onAccepted: field.accepted()
                        onEditingFinished: field.editingFinished()
                        Keys.onEscapePressed: event => {
                            field.escapePressed()
                            event.accepted = true
                        }
                    }

                    StyledText {
                        anchors.fill: fieldInput
                        verticalAlignment: Text.AlignVCenter
                        visible: !fieldInput.text.length && !fieldInput.activeFocus
                        elide: Text.ElideRight
                        text: field.placeholderText
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: ColorUtils.transparentize(field._subCol, 0.35)
                    }
                }

                Rectangle {
                    visible: field.unit.length > 0
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 17
                    implicitWidth: unitText.implicitWidth + 8
                    radius: 5
                    color: field._unitBg

                    StyledText {
                        id: unitText
                        anchors.centerIn: parent
                        text: field.unit
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        color: field._subCol
                    }
                }
            }
        }
    }

    MouseArea {
        id: fieldMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        acceptedButtons: Qt.LeftButton
        onPressed: mouse => {
            fieldInput.forceActiveFocus()
            mouse.accepted = false
        }

        StyledToolTip {
            visible: fieldMouse.containsMouse && field.tooltipText.length > 0
            text: field.tooltipText
        }
    }
}
