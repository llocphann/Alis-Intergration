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
    id: ocrResultModal
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "alisFilesOcrModal"
    visible: Boolean(root.files?.ocrResultOpen)
    anchors.fill: parent
    z: 72

    MouseArea {
        anchors.fill: parent
        onClicked: {
            root.files?.dismissOcrResult();
            root.focusPrimarySurface();
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(580, parent.width - 36)
        height: Math.min(440, parent.height - 36)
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
                MaterialSymbol {
                    text: "document_scanner"
                    iconSize: 20
                    color: Appearance.colors.colPrimary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Extracted OCR Text")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                    }
                    StyledText {
                        visible: String(root.files?.lastOcrSourcePath ?? "").length > 0
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        text: String(root.files?.lastOcrSourcePath ?? "")
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 10
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
                clip: true

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 6
                    TextArea {
                        id: ocrResultTextArea
                        objectName: "alisFilesOcrTextArea"
                        readOnly: true
                        wrapMode: TextArea.Wrap
                        selectByMouse: true
                        background: null
                        color: Appearance.colors.colOnSurface
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        text: String(root.files?.lastOcrText ?? "")
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                DialogButton {
                    buttonText: Translation.tr("Copy")
                    onClicked: {
                        const txt = String(root.files?.lastOcrText ?? "");
                        if (txt.length > 0) {
                            Quickshell.clipboardText = txt;
                            root.files?.showToast("Copied OCR text to clipboard", false);
                        }
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Send to Nexus Note")
                    onClicked: {
                        root.files?.sendOcrToNexusNote();
                        root.focusPrimarySurface();
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Create SR Card")
                    onClicked: {
                        root.files?.sendOcrToFlashcard();
                        root.focusPrimarySurface();
                    }
                }

                Item { Layout.fillWidth: true }

                DialogButton {
                    buttonText: Translation.tr("Close")
                    onClicked: {
                        root.files?.dismissOcrResult();
                        root.focusPrimarySurface();
                    }
                }
            }
        }
    }
}
