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
    id: openWithModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesOpenWithModal"
    visible: root.openWithModalOpen
    anchors.fill: parent
    z: 72

    MouseArea {
        anchors.fill: parent
        onClicked: { root.openWithModalOpen = false; root.focusPrimarySurface(); }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(360, parent.width - 36)
        height: Math.min(380, Math.max(160, openWithList.contentHeight + 96))
        radius: 16
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.65)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            StyledText {
                Layout.fillWidth: true; elide: Text.ElideMiddle
                text: Translation.tr("Open “%1” with…").arg(root.openWithModalName)
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
            }

            ListView {
                id: openWithList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                model: root.files?.openWithApps ?? []
                StyledText {
                    anchors.centerIn: parent
                    visible: openWithList.count === 0
                    text: Translation.tr("No compatible applications found")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
                delegate: RippleButton {
                    required property var modelData
                    width: openWithList.width
                    implicitHeight: 34
                    buttonRadius: 9
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colSecondaryContainer
                    contentItem: StyledText {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: String(modelData.name ?? modelData.id ?? "")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurface
                    }
                    onClicked: {
                        root.openWithModalOpen = false;
                        if (root.files) root.files.openWithApp(root.openWithModalPath, String(modelData.id ?? ""));
                        root.focusPrimarySurface();
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: { root.openWithModalOpen = false; root.focusPrimarySurface(); }
                }
            }
        }
    }
}
