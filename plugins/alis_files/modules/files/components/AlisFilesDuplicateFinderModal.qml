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
    id: dupFinderModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesDuplicateFinderModal"
    visible: root.dupFinderOpen
    anchors.fill: parent
    z: 72

    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (root.files?.dupFinderBusy) root.files.cancelDuplicates();
            root.dupFinderOpen = false;
            root.focusPrimarySurface();
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(640, parent.width - 36)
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
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    StyledText {
                        Layout.fillWidth: true; elide: Text.ElideMiddle
                        text: Translation.tr("Duplicate Finder — %1").arg(String(root.files?.dupFinderPath ?? ""))
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                    }
                    StyledText {
                        text: (root.files?.dupFinderBusy ?? false)
                            ? Translation.tr("Scanning exact file contents (size → head/tail → SHA-256)…")
                            : Translation.tr("%1 group(s)  •  %2 reclaimable  •  %3 files scanned")
                                .arg(Number(root.files?.dupFinderData?.group_count ?? 0))
                                .arg(String(root.files?.dupFinderData?.total_wasted_label ?? "0 B"))
                                .arg(Number(root.files?.dupFinderData?.scanned_files ?? 0))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
                DialogButton {
                    visible: Boolean(root.files?.dupFinderBusy)
                    buttonText: Translation.tr("Cancel Scan")
                    onClicked: if (root.files) root.files.cancelDuplicates()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 10
                color: Appearance.colors.colLayer0
                clip: true
                StyledText {
                    visible: !(root.files?.dupFinderBusy ?? false) && ((root.files?.dupFinderData?.groups ?? []).length === 0)
                    anchors.centerIn: parent
                    text: Translation.tr("No duplicate files found")
                    color: Appearance.colors.colSubtext
                }
                ListView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 8
                    model: root.files?.dupFinderData?.groups ?? []
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view ? ListView.view.width : 0
                        height: dupGrpCol.implicitHeight + 16
                        radius: 10
                        color: Appearance.colors.colLayer1
                        ColumnLayout {
                            id: dupGrpCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 5
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("%1 copies × %2  •  %3 wasted")
                                        .arg((modelData.files ?? []).length)
                                        .arg(String(modelData.size_label ?? ""))
                                        .arg(String(modelData.wasted_label ?? ""))
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colPrimary
                                }
                                RippleButton {
                                    visible: (modelData.files ?? []).length > 1
                                    implicitHeight: 24; implicitWidth: Math.max(132, dupTrashExtrasLbl.implicitWidth + 16); buttonRadius: 8
                                    colBackground: Qt.alpha(Appearance.colors.colError, 0.16)
                                    colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.28)
                                    contentItem: StyledText {
                                        id: dupTrashExtrasLbl
                                        anchors.centerIn: parent
                                        text: Translation.tr("Trash Extras (Keep 1st)")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colError
                                    }
                                    onClicked: {
                                        const extras = (modelData.files ?? []).slice(1);
                                        if (root.files && extras.length > 0) {
                                            const scanRoot = root.files.dupFinderPath;
                                            root.files.trashPaths(extras, () => {
                                                if (root.files && root.dupFinderOpen)
                                                    root.files.findDuplicates(scanRoot);
                                            });
                                        }
                                    }
                                }
                            }
                            Repeater {
                                model: modelData.files ?? []
                                delegate: RowLayout {
                                    required property int index
                                    required property string modelData
                                    Layout.fillWidth: true
                                    spacing: 6
                                    StyledText {
                                        Layout.fillWidth: true; elide: Text.ElideMiddle
                                        text: (index === 0 ? "★ " : "   ") + modelData
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colOnSurface
                                    }
                                    RippleButton {
                                        implicitHeight: 22; implicitWidth: Math.max(50, dupRevealLbl.implicitWidth + 14); buttonRadius: 7
                                        colBackground: Appearance.colors.colLayer2
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        contentItem: StyledText { id: dupRevealLbl; anchors.centerIn: parent; text: Translation.tr("Reveal"); font.pixelSize: Appearance.font.pixelSize.smallest; color: Appearance.colors.colOnSurface }
                                        onClicked: {
                                            root.dupFinderOpen = false;
                                            if (root.files) root.files.revealPath(modelData);
                                        }
                                    }
                                    RippleButton {
                                        implicitHeight: 22; implicitWidth: Math.max(46, dupTrashLbl.implicitWidth + 14); buttonRadius: 7
                                        colBackground: Appearance.colors.colLayer2
                                        colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.2)
                                        contentItem: StyledText { id: dupTrashLbl; anchors.centerIn: parent; text: Translation.tr("Trash"); font.pixelSize: Appearance.font.pixelSize.smallest; color: Appearance.colors.colError }
                                        onClicked: {
                                            if (root.files) {
                                                const scanRoot = root.files.dupFinderPath;
                                                root.files.trashPaths([modelData], () => {
                                                    if (root.files && root.dupFinderOpen)
                                                        root.files.findDuplicates(scanRoot);
                                                });
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Close")
                    onClicked: {
                        if (root.files?.dupFinderBusy) root.files.cancelDuplicates();
                        root.dupFinderOpen = false;
                        root.focusPrimarySurface();
                    }
                }
            }
        }
    }
}
