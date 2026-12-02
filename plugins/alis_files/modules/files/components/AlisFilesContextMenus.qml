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
    id: menusRoot
    anchors.fill: parent
    property var hostRoot: null
    readonly property var root: hostRoot
    property real inspectorWidth: 0

    component MenuActionRow: RippleButton {
        id: menuRowBtn
        property string labelText: ""
        property color textColor: Appearance.colors.colOnSurface
        Layout.fillWidth: true
        implicitHeight: 30
        buttonRadius: 8
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer1Hover
        contentItem: StyledText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 8
            width: parent.width - 14
            elide: Text.ElideRight
            text: menuRowBtn.labelText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: menuRowBtn.textColor
        }
    }

    // ── Sort Menu Popover ───────────────────────────────────────────────────
    Rectangle {
        visible: root.sortMenuOpen
        z: 50
        x: Math.max(8, root.width - 240 - (root.files?.inspectorOpen ? (menusRoot.inspectorWidth + 8) : 0))
        y: 52
        width: 204
        height: sortCol.implicitHeight + 12
        radius: 14
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.4)

        ColumnLayout {
            id: sortCol
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2
            Repeater {
                model: [
                    { label: "Name", field: "name" },
                    { label: "Modified", field: "modified" },
                    { label: "Size", field: "size" },
                    { label: "Kind", field: "kind" }
                ]
                delegate: MenuActionRow {
                    required property var modelData
                    labelText: ((root.files?.sortField ?? "name") === modelData.field ? "✓  " : "    ") + Translation.tr(modelData.label)
                    onClicked: {
                        root.sortMenuOpen = false;
                        if (root.files) root.files.setSort(modelData.field);
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25) }
            MenuActionRow {
                labelText: ((root.files?.dirsFirst ?? true) ? "✓  " : "    ") + Translation.tr("Folders first")
                onClicked: { root.sortMenuOpen = false; if (root.files) root.files.toggleDirsFirst(); }
            }
        }
    }

    // ── Context Menu Popup (Standard + Archive + 4 Alis Actions) ────────────
    Rectangle {
        visible: root.contextMenuOpen
        z: 50
        x: root.contextMenuX
        y: root.contextMenuY
        width: 232
        height: Math.min(root.height - 24, ctxCol.implicitHeight + 12)
        radius: 14
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

        Flickable {
            anchors.fill: parent
            anchors.margins: 6
            contentHeight: ctxCol.implicitHeight
            clip: true

            ColumnLayout {
                id: ctxCol
                width: parent.width
                spacing: 2

                // Background actions
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("New Folder")
                    onClicked: root.beginPrompt("mkdir", "", "New Folder")
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("New File")
                    onClicked: root.beginPrompt("mkfile", "", "untitled.txt")
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Paste Here")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.paste(); }
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Paste Clipboard as File")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.pasteClipboardAsFile(); }
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Open Terminal Here")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("terminal", [root.activePath]); }
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Analyze Disk Space")
                    onClicked: root.openDiskUsageModal(root.activePath)
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Find Duplicates…")
                    onClicked: root.openDupFinderModal(root.activePath)
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Command Palette (Ctrl+P)")
                    onClicked: root.openCommandPalette()
                }
                MenuActionRow {
                    visible: !root.contextEntry && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Add Folder to Bookmarks")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.addBookmark(root.activePath); }
                }
                MenuActionRow {
                    visible: !root.contextEntry
                    labelText: Translation.tr("Properties (Alt+Enter)")
                    onClicked: root.openPropertiesForSelection()
                }
                MenuActionRow {
                    visible: !root.contextEntry && (root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Empty Trash")
                    textColor: Appearance.colors.colError
                    onClicked: root.beginPrompt("confirmEmptyTrash", "", "")
                }

                // Item actions
                MenuActionRow {
                    visible: root.contextEntry !== null
                    labelText: (root.contextEntry?.is_dir ?? false)
                        ? Translation.tr("Open")
                        : (root.entryIsExecutable(root.contextEntry) ? Translation.tr("Execute") : Translation.tr("Open with Default App"))
                    onClicked: { root.contextMenuOpen = false; root.activateItem(root.contextEntry); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !Boolean(root.contextEntry?.is_broken_symlink)
                    labelText: Translation.tr("Open With…")
                    onClicked: root.openWithForEntry(root.contextEntry)
                }
                MenuActionRow {
                    visible: root.entryIsExecutable(root.contextEntry)
                    labelText: Translation.tr("Execute in Terminal")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.executeInTerminal(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: root.entryIsExecutable(root.contextEntry)
                    labelText: Translation.tr("Open with Default App")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.openExternal(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.is_dir)
                    labelText: Translation.tr("Open in New Tab")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.newTab(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.is_symlink) && !Boolean(root.contextEntry?.is_broken_symlink)
                    labelText: Translation.tr("Follow Symlink Target")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.followSymlink(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !Boolean(root.contextEntry?.is_dir)
                    labelText: Translation.tr("Quick Look (Alt+Space)")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.openQuickLook(root.contextEntry); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null
                    labelText: Translation.tr("Properties (Alt+Enter)")
                    onClicked: root.openPropertiesForSelection()
                }

                // Exclusive Alis Actions
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.supports_wallpaper)
                    labelText: Translation.tr("Set as Alis Wallpaper")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("wallpaper", [String(root.contextEntry.path)]); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.supports_image_tools)
                    labelText: Translation.tr("Recolor to Alis Theme")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.recolorToAlisTheme(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.supports_image_tools)
                    labelText: Translation.tr("Quick-Annotate")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.quickAnnotateImage(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.supports_image_tools)
                    labelText: Translation.tr("Extract Text (OCR)")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.ocrImage(String(root.contextEntry.path)); }
                }
                MenuActionRow {
                    visible: (Boolean(root.contextEntry?.supports_local_music) || root.contextFolderHasAudio) && AlisIntergration.localMusicEnabled
                    labelText: Translation.tr("Play in Alis Local Music")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("local_music", root.selectedPaths); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.is_dir)
                    labelText: Translation.tr("Open Terminal Here")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("terminal", [String(root.contextEntry.path)]); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.supports_nexus) && AlisIntergration.nexusEnabled
                    labelText: Translation.tr("Open / Send to Nexus")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("nexus", [String(root.contextEntry.path)]); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Pin to Desktop")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.pinToDesktop(root.selectedPaths); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !Boolean(root.contextEntry?.is_dir) && Boolean(AlisCompanion?.available)
                    labelText: Translation.tr("Send to Alis Companion")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.runAlisAction("companion", root.selectedPaths); }
                }

                // File ops
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Cut")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.cutPaths(root.selectedPaths); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Copy")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.copyPaths(root.selectedPaths); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Create Symlink…")
                    onClicked: root.beginPrompt("symlink", String(root.contextEntry.path), "Link to " + String(root.contextEntry.name ?? ""))
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Rename (F2)")
                    onClicked: root.beginPrompt("rename", String(root.contextEntry.path), String(root.contextEntry.name))
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Bulk Rename…")
                    onClicked: root.openBulkRename(root.selectedPaths)
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Compress…")
                    onClicked: root.beginPrompt("compress", "", String(root.contextEntry.name || "archive"))
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.is_extractable) && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Extract to Subfolder")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.extractArchive(String(root.contextEntry.path), true); }
                }
                MenuActionRow {
                    visible: Boolean(root.contextEntry?.is_extractable) && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Extract Here")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.extractArchive(String(root.contextEntry.path), false); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && !(root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Move to Trash")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.trashPaths(root.selectedPaths); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null && (root.files?.activeIsTrash ?? false)
                    labelText: Translation.tr("Restore from Trash")
                    onClicked: { root.contextMenuOpen = false; if (root.files) root.files.restorePaths(root.selectedPaths); }
                }
                MenuActionRow {
                    visible: root.contextEntry !== null
                    labelText: Translation.tr("Delete Permanently")
                    textColor: Appearance.colors.colError
                    onClicked: {
                        if (root.files?.confirmPermanentDelete ?? true)
                            root.beginPrompt("confirmDelete", "", "");
                        else {
                            root.contextMenuOpen = false;
                            if (root.files) root.files.deletePaths(root.selectedPaths);
                        }
                    }
                }
            }
        }
    }

    // ── Drive Partition Options Popup (Check & Repair via UDisks2) ──────────
    Rectangle {
        id: driveMenuPopup
        visible: root.driveMenuOpen && root.driveMenuTarget !== null
        z: 50
        x: root.driveMenuX
        y: root.driveMenuY
        width: 244
        height: drvMenuCol.implicitHeight + 12
        radius: 14
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

        readonly property string drvName: String(root.driveMenuTarget?.name ?? "")
        readonly property string drvDev: String(root.driveMenuTarget?.block_device ?? "")
        readonly property string drvMp: String(root.driveMenuTarget?.mount_point ?? "")
        readonly property string drvFsRaw: String(root.driveMenuTarget?.fs_type ?? "")
        readonly property string drvFs: drvFsRaw.toUpperCase()
        readonly property string drvUuid: String(root.driveMenuTarget?.uuid ?? "")
        readonly property bool drvMounted: Boolean(root.driveMenuTarget?.is_mounted)
        readonly property bool drvRemovable: Boolean(root.driveMenuTarget?.is_removable)
        readonly property bool drvCanEject: Boolean(root.driveMenuTarget?.can_eject)
        readonly property bool drvCanPowerOff: Boolean(root.driveMenuTarget?.can_power_off)
        readonly property bool drvCanCheck: Boolean(root.driveMenuTarget?.can_check ?? false)
        readonly property bool drvCanRepair: Boolean(root.driveMenuTarget?.can_repair ?? false)
        readonly property string drvCheckReason: String(root.driveMenuTarget?.check_unavailable_reason ?? "")
        readonly property string drvRepairReason: String(root.driveMenuTarget?.repair_unavailable_reason ?? "")

        ColumnLayout {
            id: drvMenuCol
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 2
                Layout.bottomMargin: 4
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: driveMenuPopup.drvName
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: driveMenuPopup.drvFs.length > 0
                        ? (driveMenuPopup.drvDev + " · " + driveMenuPopup.drvFs)
                        : driveMenuPopup.drvDev
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25) }

            MenuActionRow {
                visible: driveMenuPopup.drvMounted && driveMenuPopup.drvMp.length > 0
                labelText: Translation.tr("Open")
                onClicked: {
                    const mp = driveMenuPopup.drvMp;
                    root.driveMenuOpen = false;
                    if (root.files && mp.length > 0) root.files.navigate(mp);
                }
            }
            MenuActionRow {
                visible: !driveMenuPopup.drvMounted
                labelText: Translation.tr("Mount")
                onClicked: {
                    const dev = driveMenuPopup.drvDev;
                    root.driveMenuOpen = false;
                    if (root.files && dev.length > 0) root.files.mountDrive(dev);
                }
            }
            MenuActionRow {
                visible: driveMenuPopup.drvMounted && driveMenuPopup.drvCanEject
                labelText: Translation.tr("Unmount")
                onClicked: {
                    const mp = driveMenuPopup.drvMp;
                    const dev = driveMenuPopup.drvDev;
                    const rem = driveMenuPopup.drvRemovable;
                    root.driveMenuOpen = false;
                    if (root.files) root.files.unmountDrive(mp, dev, rem);
                }
            }
            MenuActionRow {
                visible: driveMenuPopup.drvRemovable && driveMenuPopup.drvCanPowerOff
                labelText: Translation.tr("Safely Remove Drive")
                onClicked: {
                    const dev = driveMenuPopup.drvDev;
                    const nm = driveMenuPopup.drvName;
                    const mp = driveMenuPopup.drvMp;
                    root.driveMenuOpen = false;
                    if (root.files && dev.length > 0) root.files.safelyRemoveDrive(dev, nm, mp);
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25) }

            MenuActionRow {
                labelText: Translation.tr("Check Filesystem")
                textColor: driveMenuPopup.drvCanCheck ? Appearance.colors.colOnSurface : Appearance.colors.colSubtext
                onClicked: {
                    const target = root.driveMenuTarget;
                    const canChk = driveMenuPopup.drvCanCheck;
                    const reason = driveMenuPopup.drvCheckReason;
                    root.driveMenuOpen = false;
                    if (!target || !root.files)
                        return;
                    if (!canChk) {
                        root.files.showToast(reason.length > 0 ? reason : Translation.tr("Filesystem check is unavailable for this partition"), false, true);
                        return;
                    }
                    if (Boolean(target.is_mounted)) {
                        root.promptDriveTarget = target;
                        root.beginPrompt("confirmCheckDrive", "", "");
                    } else {
                        root.files.checkDrive(
                            String(target.block_device ?? ""),
                            String(target.name ?? ""),
                            "",
                            String(target.uuid ?? ""),
                            String(target.fs_type ?? "")
                        );
                    }
                }
            }
            MenuActionRow {
                labelText: Translation.tr("Repair Filesystem…")
                textColor: driveMenuPopup.drvCanRepair ? Appearance.colors.colError : Appearance.colors.colSubtext
                onClicked: {
                    const target = root.driveMenuTarget;
                    const canRep = driveMenuPopup.drvCanRepair;
                    const reason = driveMenuPopup.drvRepairReason;
                    root.driveMenuOpen = false;
                    if (!target || !root.files)
                        return;
                    if (!canRep) {
                        root.files.showToast(reason.length > 0 ? reason : Translation.tr("Filesystem repair is unavailable for this partition"), false, true);
                        return;
                    }
                    root.promptDriveTarget = target;
                    root.beginPrompt("confirmRepairDrive", "", "");
                }
            }
        }
    }
}
