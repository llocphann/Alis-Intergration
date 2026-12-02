pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: paletteModal
    property var hostRoot: null
    readonly property var root: hostRoot
    property alias paletteSearchField: paletteSearchField
    objectName: "alisFilesCommandPalette"
    visible: root.paletteOpen
    anchors.fill: parent
    z: 72

    readonly property var filteredItems: visible ? root.buildPaletteItems() : []

    MouseArea {
        anchors.fill: parent
        onClicked: { root.paletteOpen = false; root.focusPrimarySurface(); }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.min(48, Math.round(parent.height * 0.08))
        width: Math.min(540, parent.width - 36)
        height: Math.min(parent.height - 72, Math.max(180, paletteList.contentHeight + 76))
        radius: 16
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: 10
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colPrimary
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10; anchors.rightMargin: 10
                    spacing: 8
                    MaterialSymbol { text: "search"; iconSize: 18; color: Appearance.colors.colPrimary }
                    TextField {
                        id: paletteSearchField
                        Layout.fillWidth: true
                        background: null
                        color: Appearance.colors.colOnSurface
                        placeholderText: Translation.tr("Jump to folder, bookmark, drive, or run a command…")
                        placeholderTextColor: Appearance.colors.colSubtext
                        text: root.paletteQuery
                        onTextChanged: {
                            root.paletteQuery = text;
                            root.paletteIndex = 0;
                        }
                        Keys.onUpPressed: {
                            const n = paletteModal.filteredItems.length;
                            if (n > 0) root.paletteIndex = (root.paletteIndex - 1 + n) % n;
                        }
                        Keys.onDownPressed: {
                            const n = paletteModal.filteredItems.length;
                            if (n > 0) root.paletteIndex = (root.paletteIndex + 1) % n;
                        }
                        Keys.onEscapePressed: { root.paletteOpen = false; root.focusPrimarySurface(); }
                        onAccepted: {
                            const item = paletteModal.filteredItems[root.paletteIndex];
                            root.paletteOpen = false;
                            if (item && typeof item.run === "function")
                                item.run();
                            root.focusPrimarySurface();
                        }
                    }
                }
            }

            ListView {
                id: paletteList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: paletteModal.filteredItems
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    readonly property bool activeRow: index === root.paletteIndex
                    width: paletteList.width
                    height: 38
                    radius: 9
                    color: activeRow ? Appearance.colors.colSecondaryContainer
                        : (palRowMouse.containsMouse ? Qt.alpha(Appearance.colors.colLayer1, 0.75) : "transparent")
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        spacing: 10
                        MaterialSymbol {
                            text: String(modelData.icon ?? "arrow_forward")
                            iconSize: 17
                            color: activeRow ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colPrimary
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: String(modelData.title ?? "")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: activeRow ? Font.DemiBold : Font.Normal
                                color: activeRow ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideMiddle
                                text: String(modelData.subtitle ?? "")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: activeRow ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.8) : Appearance.colors.colSubtext
                            }
                        }
                    }
                    MouseArea {
                        id: palRowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.paletteIndex = index
                        onClicked: {
                            root.paletteOpen = false;
                            if (typeof modelData.run === "function")
                                modelData.run();
                            root.focusPrimarySurface();
                        }
                    }
                }
            }
        }
    }
}
