pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: conflictModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesConflictModal"
    visible: Boolean(root.files?.conflictRequest)
    anchors.fill: parent
    z: 75

    readonly property var req: root.files?.conflictRequest ?? null
    readonly property var curConflict: (req && Array.isArray(req.conflicts) && req.index < req.conflicts.length)
        ? req.conflicts[req.index]
        : null
    readonly property int remainingCount: (req && Array.isArray(req.conflicts))
        ? Math.max(0, req.conflicts.length - Number(req.index ?? 0))
        : 0

    Component.onCompleted: {
        if (visible && root)
            root.conflictApplyAll = false;
    }
    onVisibleChanged: {
        if (visible && root)
            root.conflictApplyAll = false;
    }

    MouseArea {
        anchors.fill: parent
        onClicked: if (root.files) root.files.cancelConflictRequest()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(480, parent.width - 36)
        height: Math.min(parent.height - 36, conflictCol.implicitHeight + 32)
        radius: 16
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.65)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: conflictCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
                text: {
                    const nm = String(conflictModal.curConflict?.name ?? "");
                    const tot = conflictModal.req?.conflicts?.length ?? 1;
                    const idx = Number(conflictModal.req?.index ?? 0) + 1;
                    return tot > 1
                        ? Translation.tr("“%1” already exists (%2/%3)").arg(nm).arg(idx).arg(tot)
                        : Translation.tr("“%1” already exists").arg(nm);
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                text: Translation.tr("Source: %1  •  Existing: %2")
                    .arg(String(conflictModal.curConflict?.src_size_label ?? ""))
                    .arg(String(conflictModal.curConflict?.dst_size_label ?? ""))
            }

            RowLayout {
                visible: conflictModal.remainingCount > 1
                Layout.fillWidth: true
                spacing: 8
                RippleButton {
                    implicitWidth: 20; implicitHeight: 20; buttonRadius: 5
                    toggled: root.conflictApplyAll
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colPrimaryContainer
                    colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        visible: root.conflictApplyAll
                        text: "check"
                        iconSize: 14
                        color: ColorUtils.ensureReadable(Appearance.colors.colOnPrimaryContainer, Appearance.colors.colPrimaryContainer, 5.0)
                    }
                    onClicked: root.conflictApplyAll = !root.conflictApplyAll
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Apply to all %1 remaining conflicts").arg(conflictModal.remainingCount)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurface
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.conflictApplyAll = !root.conflictApplyAll }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: if (root.files) root.files.cancelConflictRequest()
                }
                DialogButton {
                    buttonText: Translation.tr("Skip")
                    onClicked: if (root.files) root.files.resolveConflictStep("skip", root.conflictApplyAll)
                }
                DialogButton {
                    buttonText: Translation.tr("Keep Both")
                    onClicked: if (root.files) root.files.resolveConflictStep("keep_both", root.conflictApplyAll)
                }
                DialogButton {
                    visible: Boolean(conflictModal.curConflict?.src_is_dir) && Boolean(conflictModal.curConflict?.dst_is_dir)
                    buttonText: Translation.tr("Merge")
                    onClicked: if (root.files) root.files.resolveConflictStep("merge", root.conflictApplyAll)
                }
                DialogButton {
                    buttonText: Translation.tr("Replace")
                    onClicked: if (root.files) root.files.resolveConflictStep("replace", root.conflictApplyAll)
                }
            }
        }
    }
}
