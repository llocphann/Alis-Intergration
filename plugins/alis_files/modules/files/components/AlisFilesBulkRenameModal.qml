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
    id: bulkRenameModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesBulkRenameModal"
    visible: root.bulkRenameOpen
    anchors.fill: parent
    z: 72

    MouseArea {
        anchors.fill: parent
        onClicked: { root.bulkRenameOpen = false; root.focusPrimarySurface(); }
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
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Bulk Rename (%1 items)").arg(root.bulkRenamePaths.length)
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }
                StyledText {
                    visible: root.brError.length > 0 || root.brConflictCount > 0
                    text: root.brError.length > 0
                        ? root.brError
                        : Translation.tr("%1 conflict(s)").arg(root.brConflictCount)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colError
                    elide: Text.ElideRight
                    Layout.maximumWidth: 260
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                rowSpacing: 8
                columnSpacing: 8

                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 8; color: Appearance.colors.colLayer0
                    border.width: 1; border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                    TextField {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; background: null
                        color: Appearance.colors.colOnSurface; placeholderText: Translation.tr("Find…"); placeholderTextColor: Appearance.colors.colSubtext
                        text: root.brFind
                        onTextChanged: { root.brFind = text; if (root) root.scheduleBulkRenamePreview(); }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 8; color: Appearance.colors.colLayer0
                    border.width: 1; border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                    TextField {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; background: null
                        color: Appearance.colors.colOnSurface; placeholderText: Translation.tr("Replace with…"); placeholderTextColor: Appearance.colors.colSubtext
                        text: root.brReplace
                        onTextChanged: { root.brReplace = text; if (root) root.scheduleBulkRenamePreview(); }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 8; color: Appearance.colors.colLayer0
                    border.width: 1; border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                    TextField {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; background: null
                        color: Appearance.colors.colOnSurface; placeholderText: Translation.tr("Prefix…"); placeholderTextColor: Appearance.colors.colSubtext
                        text: root.brPrefix
                        onTextChanged: { root.brPrefix = text; if (root) root.scheduleBulkRenamePreview(); }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 8; color: Appearance.colors.colLayer0
                    border.width: 1; border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                    TextField {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; background: null
                        color: Appearance.colors.colOnSurface; placeholderText: Translation.tr("Suffix…"); placeholderTextColor: Appearance.colors.colSubtext
                        text: root.brSuffix
                        onTextChanged: { root.brSuffix = text; if (root) root.scheduleBulkRenamePreview(); }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6
                RippleButton {
                    implicitHeight: 28; implicitWidth: 74; buttonRadius: 8
                    toggled: root.brRegex
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colPrimaryContainer
                    colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                    contentItem: StyledText {
                        anchors.centerIn: parent; text: Translation.tr("Regex")
                        font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: root.brRegex ? Font.DemiBold : Font.Normal
                        color: root.brRegex
                            ? ColorUtils.ensureReadable(Appearance.colors.colOnPrimaryContainer, Appearance.colors.colPrimaryContainer, 5.0)
                            : Appearance.colors.colOnSurface
                    }
                    onClicked: { root.brRegex = !root.brRegex; root.refreshBulkRenamePreview(); }
                }
                RippleButton {
                    implicitHeight: 28; implicitWidth: 96; buttonRadius: 8
                    toggled: root.brNumbering
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colPrimaryContainer
                    colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                    contentItem: StyledText {
                        anchors.centerIn: parent; text: Translation.tr("Numbering")
                        font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: root.brNumbering ? Font.DemiBold : Font.Normal
                        color: root.brNumbering
                            ? ColorUtils.ensureReadable(Appearance.colors.colOnPrimaryContainer, Appearance.colors.colPrimaryContainer, 5.0)
                            : Appearance.colors.colOnSurface
                    }
                    onClicked: { root.brNumbering = !root.brNumbering; root.refreshBulkRenamePreview(); }
                }
                Repeater {
                    model: [
                        { id: "none", label: "Keep Case" },
                        { id: "lowercase", label: "lower" },
                        { id: "uppercase", label: "UPPER" },
                        { id: "title", label: "Title" }
                    ]
                    delegate: RippleButton {
                        required property var modelData
                        readonly property bool sel: root.brCase === modelData.id
                        implicitHeight: 28; implicitWidth: 72; buttonRadius: 8
                        toggled: sel
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundToggled: Appearance.colors.colPrimaryContainer
                        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                        contentItem: StyledText {
                            anchors.centerIn: parent; text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: sel ? Font.DemiBold : Font.Normal
                            color: sel
                                ? ColorUtils.ensureReadable(Appearance.colors.colOnPrimaryContainer, Appearance.colors.colPrimaryContainer, 5.0)
                                : Appearance.colors.colOnSurface
                        }
                        onClicked: { root.brCase = modelData.id; root.refreshBulkRenamePreview(); }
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
                    anchors.margins: 6
                    clip: true
                    spacing: 3
                    model: root.brPreviewItems
                    delegate: RowLayout {
                        required property var modelData
                        width: ListView.view ? ListView.view.width : 0
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true; Layout.preferredWidth: 1; elide: Text.ElideMiddle
                            text: String(modelData.old_name ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                        MaterialSymbol { text: "arrow_forward"; iconSize: 13; color: Appearance.colors.colSubtext }
                        StyledText {
                            Layout.fillWidth: true; Layout.preferredWidth: 1; elide: Text.ElideMiddle
                            text: modelData.conflict ? (String(modelData.new_name ?? "") + " (" + String(modelData.conflict) + ")") : String(modelData.new_name ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: String(modelData.old_name ?? "") !== String(modelData.new_name ?? "") ? Font.DemiBold : Font.Normal
                            color: modelData.conflict ? Appearance.colors.colError : Appearance.colors.colOnSurface
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: { root.bulkRenameOpen = false; root.focusPrimarySurface(); }
                }
                DialogButton {
                    buttonText: Translation.tr("Apply Rename")
                    enabled: root.brConflictCount === 0 && root.brError.length === 0 && root.brPreviewItems.length > 0
                    onClicked: root.applyBulkRenameModal()
                }
            }
        }
    }
}
