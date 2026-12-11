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
    id: promptModalRoot
    property var hostRoot: null
    readonly property var root: hostRoot
    property alias promptField: promptField
    property alias compressPasswordField: compressPasswordField
    visible: root.promptMode.length > 0
    anchors.fill: parent
    z: 60

    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (root.promptMode === "extractPassword")
                root.files?.cancelPasswordPrompt();
            root.compressPassword = "";
            root.promptInputText = "";
            root.promptMode = "";
            root.focusPrimarySurface();
        }
    }

    Rectangle {
        anchors.fill: promptCard
        anchors.margins: -3
        anchors.topMargin: -1
        anchors.bottomMargin: -6
        radius: 19
        color: Qt.alpha("#000000", 0.22)
    }

    Rectangle {
        id: promptCard
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 40)
        height: promptCol.implicitHeight + 32
        radius: 16
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.65)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: promptCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            StyledText {
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                text: {
                    if (root.promptMode === "mkdir") return Translation.tr("New Folder");
                    if (root.promptMode === "mkfile") return Translation.tr("New File");
                    if (root.promptMode === "create") return Translation.tr("Create (end with / for folder)");
                    if (root.promptMode === "rename") return Translation.tr("Rename");
                    if (root.promptMode === "compress") return Translation.tr("Compress Archive");
                    if (root.promptMode === "symlink") return Translation.tr("Create Symbolic Link");
                    if (root.promptMode === "connectServer") return Translation.tr("Connect to Server");
                    if (root.promptMode === "extractPassword") return Translation.tr("Archive Password Required");
                    if (root.promptMode === "confirmEmptyTrash") return Translation.tr("Empty Trash");
                    if (root.promptMode === "confirmRepairDrive") return Translation.tr("Repair Filesystem");
                    if (root.promptMode === "confirmCheckDrive") return Translation.tr("Check Filesystem");
                    if (root.promptMode === "confirmPortalOverwrite")
                        return (root.portalOverwriteTargets?.length ?? 0) > 1
                            ? Translation.tr("Replace existing files?")
                            : Translation.tr("Replace existing file?");
                    return Translation.tr("Delete Permanently");
                }
            }

            StyledText {
                visible: root.promptMode === "extractPassword"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: root.files?.passwordPromptWrongPassword ? Appearance.colors.colError : Appearance.colors.colSubtext
                text: root.files?.passwordPromptWrongPassword
                    ? Translation.tr("Incorrect password. Enter the password for \"%1\":").arg(root.promptTargetPath.split("/").pop())
                    : Translation.tr("Enter the password to extract \"%1\":").arg(root.promptTargetPath.split("/").pop())
            }

            StyledText {
                visible: root.promptMode === "confirmDelete"
                    || root.promptMode === "confirmEmptyTrash"
                    || root.promptMode === "confirmRepairDrive"
                    || root.promptMode === "confirmCheckDrive"
                    || root.promptMode === "confirmPortalOverwrite"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: {
                    if (root.promptMode === "confirmEmptyTrash")
                        return Translation.tr("Permanently delete every item in the Trash?");
                    if (root.promptMode === "confirmRepairDrive") {
                        const nm = String(root.promptDriveTarget?.name ?? "");
                        const dev = String(root.promptDriveTarget?.block_device ?? "");
                        const fsLow = String(root.promptDriveTarget?.fs_type ?? "").toLowerCase();
                        const fsUp = fsLow.length > 0 ? fsLow.toUpperCase() : "filesystem";
                        const mounted = Boolean(root.promptDriveTarget?.is_mounted);
                        if (fsLow === "ntfs") {
                            return mounted
                                ? Translation.tr("Confirm repair of NTFS partition \"%1\" (%2)? This runs ntfsfix (resets the NTFS journal and clears the dirty flag). Do NOT run this on a hibernated or Fast-Startup Windows partition — shut down Windows completely and use Windows chkdsk instead. Repairing a severely damaged filesystem may result in data loss. The partition will be unmounted first.").arg(nm).arg(dev)
                                : Translation.tr("Confirm repair of NTFS partition \"%1\" (%2)? This runs ntfsfix (resets the NTFS journal and clears the dirty flag). Do NOT run this on a hibernated or Fast-Startup Windows partition — shut down Windows completely and use Windows chkdsk instead. Repairing a severely damaged filesystem may result in data loss.").arg(nm).arg(dev);
                        }
                        return mounted
                            ? Translation.tr("Confirm repair of %1 partition \"%2\" (%3)? A repair may result in data loss if the filesystem is severely damaged. The partition will be unmounted first.").arg(fsUp).arg(nm).arg(dev)
                            : Translation.tr("Confirm repair of %1 partition \"%2\" (%3)? A repair may result in data loss if the filesystem is severely damaged.").arg(fsUp).arg(nm).arg(dev);
                    }
                    if (root.promptMode === "confirmCheckDrive") {
                        const nm = String(root.promptDriveTarget?.name ?? "");
                        const dev = String(root.promptDriveTarget?.block_device ?? "");
                        return Translation.tr("Unmount \"%1\" (%2) and run a read-only filesystem check?").arg(nm).arg(dev);
                    }
                    if (root.promptMode === "confirmPortalOverwrite")
                        return String(root.portalOverwriteMessage ?? "");
                    return Translation.tr("Permanently delete %1 selected item(s)? This cannot be undone.").arg(root.actionPaths().length);
                }
            }

            Rectangle {
                visible: root.promptMode !== "confirmDelete"
                    && root.promptMode !== "confirmEmptyTrash"
                    && root.promptMode !== "confirmRepairDrive"
                    && root.promptMode !== "confirmCheckDrive"
                    && root.promptMode !== "confirmPortalOverwrite"
                Layout.fillWidth: true
                height: 36
                radius: 10
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colPrimary
                TextField {
                    id: promptField
                    objectName: "alisFilesPromptInput"
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 8
                    background: null
                    color: Appearance.colors.colOnSurface
                    echoMode: root.promptMode === "extractPassword" ? TextInput.Password : TextInput.Normal
                    placeholderText: root.promptMode === "create"
                        ? Translation.tr("notes.txt or folder/")
                        : (root.promptMode === "connectServer"
                            ? "sftp://user@host/path or smb://host/share"
                            : (root.promptMode === "extractPassword"
                                ? Translation.tr("Enter archive password…")
                                : ""))
                    placeholderTextColor: Appearance.colors.colSubtext
                    Component.onCompleted: {
                        if (root)
                            text = root.promptInputText;
                    }
                    Connections {
                        target: root
                        function onPromptInputTextChanged(): void {
                            if (promptField.text !== root.promptInputText)
                                promptField.text = root.promptInputText;
                        }
                        function onPromptModeChanged(): void {
                            if (root.promptMode.length > 0 && promptField.text !== root.promptInputText)
                                promptField.text = root.promptInputText;
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (root.handleEscape())
                            event.accepted = true;
                    }
                    onTextChanged: {
                        if (root && root.promptInputText !== text)
                            root.promptInputText = text;
                    }
                    onAccepted: root.submitPrompt()
                }
            }

            // Archive format selector when compressing
            RowLayout {
                visible: root.promptMode === "compress"
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: ["zip", "tar.gz", "tar.xz", "tar.zst", "7z"]
                    delegate: RippleButton {
                        required property string modelData
                        readonly property bool chosen: root.compressFormat === modelData
                        Layout.fillWidth: true
                        implicitHeight: 28
                        buttonRadius: 8
                        toggled: chosen
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundToggled: Appearance.colors.colPrimaryContainer
                        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: modelData
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: chosen ? Font.DemiBold : Font.Normal
                            color: chosen
                                ? ColorUtils.ensureReadable(Appearance.colors.colOnPrimaryContainer, Appearance.colors.colPrimaryContainer, 5.0)
                                : Appearance.colors.colOnSurface
                        }
                        onClicked: root.compressFormat = modelData
                    }
                }
            }

            Rectangle {
                visible: root.promptMode === "compress" && (root.compressFormat === "zip" || root.compressFormat === "7z")
                Layout.fillWidth: true
                height: 36
                radius: 10
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant
                TextField {
                    id: compressPasswordField
                    objectName: "alisFilesCompressPasswordInput"
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 8
                    background: null
                    color: Appearance.colors.colOnSurface
                    echoMode: TextInput.Password
                    placeholderText: Translation.tr("Optional password (encrypt archive)")
                    placeholderTextColor: Appearance.colors.colSubtext
                    Component.onCompleted: {
                        if (root)
                            text = root.compressPassword;
                    }
                    Connections {
                        target: root
                        function onCompressPasswordChanged(): void {
                            if (compressPasswordField.text !== root.compressPassword)
                                compressPasswordField.text = root.compressPassword;
                        }
                        function onPromptModeChanged(): void {
                            if (root.promptMode.length > 0 && compressPasswordField.text !== root.compressPassword)
                                compressPasswordField.text = root.compressPassword;
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (root.handleEscape())
                            event.accepted = true;
                    }
                    onTextChanged: {
                        if (root && root.compressPassword !== text)
                            root.compressPassword = text;
                    }
                    onAccepted: root.submitPrompt()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: {
                        if (root.promptMode === "extractPassword")
                            root.files?.cancelPasswordPrompt();
                        root.compressPassword = "";
                        root.promptInputText = "";
                        root.promptMode = "";
                        root.focusPrimarySurface();
                    }
                }
                DialogButton {
                    buttonText: {
                        if (root.promptMode === "confirmDelete" || root.promptMode === "confirmEmptyTrash")
                            return Translation.tr("Delete");
                        if (root.promptMode === "confirmRepairDrive")
                            return Translation.tr("Repair");
                        if (root.promptMode === "confirmCheckDrive")
                            return Translation.tr("Check");
                        if (root.promptMode === "confirmPortalOverwrite")
                            return Translation.tr("Replace");
                        return Translation.tr("Confirm");
                    }
                    onClicked: root.submitPrompt()
                }
            }
        }
    }
}
