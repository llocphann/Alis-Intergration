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
    id: diskUsageModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesDiskUsageModal"
    visible: root.diskUsageOpen
    anchors.fill: parent
    z: 72

    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (root.files?.diskUsageBusy) root.files.cancelDiskUsage();
            root.diskUsageOpen = false;
            root.focusPrimarySurface();
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(620, parent.width - 36)
        height: Math.min(500, parent.height - 36)
        radius: 16
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.65)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                RippleButton {
                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                    enabled: (root.files?.diskUsagePath ?? "").length > 1
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_upward"; iconSize: 16; color: Appearance.colors.colOnSurface }
                    onClicked: {
                        const cur = String(root.files?.diskUsagePath ?? "");
                        const sl = cur.lastIndexOf("/");
                        const up = sl > 0 ? cur.slice(0, sl) : "/";
                        if (root.files) root.files.analyzeDiskUsage(up);
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    StyledText {
                        Layout.fillWidth: true; elide: Text.ElideMiddle
                        text: Translation.tr("Disk Usage — %1").arg(String(root.files?.diskUsagePath ?? ""))
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                    }
                    StyledText {
                        text: (root.files?.diskUsageBusy ?? false)
                            ? Translation.tr("Scanning folder sizes…")
                            : Translation.tr("Total: %1  •  %2 items").arg(String(root.files?.diskUsageData?.total_label ?? "0 B")).arg(Number(root.files?.diskUsageData?.total_items ?? 0))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 10
                color: Appearance.colors.colLayer0
                clip: true
                ListView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 6
                    model: root.files?.diskUsageData?.children ?? []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property real totalB: Math.max(1, Number(root.files?.diskUsageData?.total_bytes ?? 1))
                        readonly property real frac: Math.max(0.01, Math.min(1, Number(modelData.bytes ?? 0) / totalB))
                        width: ListView.view ? ListView.view.width : 0
                        height: 40
                        radius: 9
                        color: duHov.containsMouse ? Appearance.colors.colLayer1 : "transparent"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                MaterialSymbol {
                                    text: Boolean(modelData.is_dir) ? "folder" : "draft"
                                    iconSize: 15
                                    color: Boolean(modelData.is_dir) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }
                                StyledText {
                                    Layout.fillWidth: true; elide: Text.ElideMiddle
                                    text: String(modelData.name ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnSurface
                                }
                                StyledText {
                                    text: String(modelData.size_label ?? "") + " (" + Math.round(frac * 100) + "%)"
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colSubtext
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true; height: 5; radius: 2.5
                                color: Appearance.colors.colLayer2
                                Rectangle {
                                    height: parent.height
                                    width: Math.max(4, Math.round(parent.width * frac))
                                    radius: 2.5
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }
                        MouseArea {
                            id: duHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Boolean(modelData.is_dir) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (Boolean(modelData.is_dir) && root.files)
                                    root.files.analyzeDiskUsage(String(modelData.path ?? ""));
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                DialogButton {
                    buttonText: Translation.tr("Open Folder")
                    onClicked: {
                        const p = String(root.files?.diskUsagePath ?? "");
                        root.diskUsageOpen = false;
                        if (root.files && p.length > 0) root.files.navigate(p);
                        root.focusPrimarySurface();
                    }
                }
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Close")
                    onClicked: {
                        if (root.files?.diskUsageBusy) root.files.cancelDiskUsage();
                        root.diskUsageOpen = false;
                        root.focusPrimarySurface();
                    }
                }
            }
        }
    }
}
