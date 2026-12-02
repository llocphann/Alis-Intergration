pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell
import qs
import qs.services
import qs.modules.settings
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import "." as NexusSettings

ColumnLayout {
    id: root
    objectName: "alisIntergrationNexusSettings"
    readonly property string title: nexusMainCard.title
    readonly property string icon: nexusMainCard.icon
    spacing: 12
    property var nexusOverride: null
    property bool shortcutsTabOpen: false
    property real _resizePreviewHeight: -1
    readonly property real _effectiveCustomHeight: root._resizePreviewHeight > 0
        ? root._resizePreviewHeight
        : (Number(nexusMainCard._effectiveCustomHeight ?? 0))
    onShortcutsTabOpenChanged: {
        if (!root.shortcutsTabOpen)
            shortcutCaptureScope.recordingActionId = "";
    }
    function handleEscape(): bool {
        if (root.shortcutsTabOpen) {
            shortcutCaptureScope.recordingActionId = "";
            root.shortcutsTabOpen = false;
            return true;
        }
        return false;
    }
    readonly property var _nexus: root.nexusOverride ?? AlisIntergration.session?.nexus ?? null
    readonly property bool _hasLiveNexus: root._nexus !== null
    readonly property string _shellRoot: Quickshell.shellPath("").replace(/\/+$/, "")
    readonly property bool _canInvokeShellIpc: Boolean(Config?.isSettingsProcess)
        && root.nexusOverride === null
        && Boolean(AlisIntergration?.nexusEnabled)
        && root._shellRoot.length > 0

    function _triggerNexusAction(action: string): void {
        if (root._canInvokeShellIpc) {
            Quickshell.execDetached(["/usr/bin/qs", "-p", root._shellRoot, "ipc", "call", "nexus", action]);
            return;
        }
        if (!root._nexus)
            return;
        if (action === "openOverlay")
            root._nexus.openOverlay();
        else if (action === "openWindow")
            root._nexus.openWindow();
        else if (action === "daily") {
            root._nexus.open();
            root._nexus.openDailyNote();
        }
    }
    readonly property real standardSubTabTargetHeight: {
        const stdH = Number(SettingsMaterialPreset.standardBentoHeight ?? 0);
        return stdH > 400 ? stdH : 815;
    }
    readonly property real targetSubTabCardHeight: root._effectiveCustomHeight > 0
        ? root._effectiveCustomHeight
        : root.standardSubTabTargetHeight
    readonly property real subTabContentHeight: {
        const cardOverhead = (nexusMainCard.chromeImplicitHeight > 0 ? nexusMainCard.chromeImplicitHeight : 65)
            + (SettingsMaterialPreset.groupPadding ?? 12) * 2;
        return Math.max(360, root.targetSubTabCardHeight - cardOverhead);
    }
    function saveSharedVaultPath(rawValue): void {
        const value = String(rawValue ?? "").trim();
        const canonical = String(Config.options?.todo?.nexus?.vaultPath ?? "").trim();
        const legacy = String(Config.options?.notes?.zettelkasten?.vaultPath ?? "").trim();
        const updates = {};
        if (value !== canonical)
            updates["todo.nexus.vaultPath"] = value;
        if (legacy.length > 0)
            updates["notes.zettelkasten.vaultPath"] = "";
        Config.setNestedValues(updates);
    }
    SettingsNativeDialogGuard { dialog: picker; dialogKey: "nexusVaultPicker" }
    FolderDialog {
        id: picker
        title: Translation.tr("Nexus vault folder")
        onAccepted: root.saveSharedVaultPath(FileUtils.trimFileProtocol(String(selectedFolder)))
    }

    SettingsCardSection {
        id: nexusMainCard
        Layout.fillWidth: true
        _preventBentoReparent: true
        title: Translation.tr("Alis Nexus")
        icon: "hub"
        expanded: true

        SettingsGroup {
        // ── TAB 1: Main Nexus Settings (Hidden when Shortcuts Sub-Tab is open) ──
        ColumnLayout {
            id: mainSettingsSubTab
            objectName: "nexusMainSettingsSubTab"
            visible: !root.shortcutsTabOpen
            Layout.fillWidth: true
            spacing: 10

            GridLayout {
                Layout.fillWidth: true
                columns: 1
                columnSpacing: 12
                rowSpacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 4

                    StyledText {
                        text: Translation.tr("Nexus vault folder")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.small
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialTextField {
                            id: todoNexusVaultPath
                            objectName: "nexusVaultPath"
                            Layout.fillWidth: true
                            wrapMode: TextInput.NoWrap
                            placeholderText: ""
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnSurface
                            text: Todo.sharedVaultPath
                            background: Rectangle {
                                color: Appearance.colors.colLayer1
                                radius: Appearance.rounding.small
                                border.width: todoNexusVaultPath.activeFocus ? 2 : 1
                                border.color: todoNexusVaultPath.activeFocus
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colLayer0Border
                            }
                            onEditingFinished: root.saveSharedVaultPath(text)

                            StyledToolTip {
                                text: Translation.tr("Shared by To-do and Zettelkasten.")
                            }
                        }

                        RippleButtonWithIcon {
                            objectName: "nexusVaultBrowseButton"
                            materialIcon: "folder_open"
                            mainText: Translation.tr("Browse")
                            onClicked: picker.open()
                        }
                    }
                }
            }

            SettingsDivider {}

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Alis Nexus Knowledge Workspace")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Rust-powered knowledge graph, Logseq-style hybrid block outliner, and Vim markdown editor for your shared vault.")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    DialogButton {
                        objectName: "openNexusOverlayButton"
                        enabled: root._hasLiveNexus || root._canInvokeShellIpc
                        buttonText: Translation.tr("Open Nexus (Overlay)")
                        onClicked: root._triggerNexusAction("openOverlay")
                    }

                    DialogButton {
                        objectName: "openNexusWindowButton"
                        enabled: root._hasLiveNexus || root._canInvokeShellIpc
                        buttonText: Translation.tr("Open Nexus (Window)")
                        onClicked: root._triggerNexusAction("openWindow")
                    }

                    DialogButton {
                        objectName: "openNexusDailyButton"
                        enabled: root._hasLiveNexus || root._canInvokeShellIpc
                        buttonText: Translation.tr("Open Daily Journal")
                        onClicked: root._triggerNexusAction("daily")
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    SettingsSwitch {
                        objectName: "nexusOverlayModeSwitch"
                        Layout.fillWidth: false
                        enabled: root._hasLiveNexus
                        text: Translation.tr("Overlay mode by default")
                        autoToggle: false
                        checked: root._nexus?._defaultOverlayMode ?? root._nexus?.overlayMode ?? true
                        onToggledByUser: nextChecked => {
                            if (root._nexus)
                                root._nexus.setOverlayMode(nextChecked);
                        }
                    }

                    SettingsSwitch {
                        objectName: "nexusVimModeSwitch"
                        Layout.fillWidth: false
                        enabled: root._hasLiveNexus
                        text: Translation.tr("Vim keybindings")
                        autoToggle: false
                        checked: root._nexus?.vimEnabled ?? true
                        onToggledByUser: nextChecked => {
                            if (root._nexus)
                                root._nexus.setVimEnabled(nextChecked);
                        }
                    }
                }

                StyledText {
                    visible: !root._hasLiveNexus
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    text: root._canInvokeShellIpc
                        ? Translation.tr("Nexus service is starting; mode switches will activate once ready.")
                        : Translation.tr("Nexus session is inactive in standalone view; launch and live mode toggles require an active Alis shell session.")
                }
            }

            SettingsDivider {}

            // ── Single Button to Open Keyboard Shortcuts Sub-Tab ──
            Rectangle {
                id: openShortcutsCard
                objectName: "openNexusShortcutsTabButton"
                visible: !root.shortcutsTabOpen
                Layout.fillWidth: true
                Layout.preferredHeight: 54
                radius: Appearance.rounding.small ?? 8
                color: openShortcutsMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
                border.width: 1
                border.color: openShortcutsMouse.containsMouse ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 8
                        color: Appearance.colors.colSecondaryContainer
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "keyboard"
                            iconSize: 18
                            color: Appearance.colors.colPrimary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Keyboard Shortcuts & Keybindings")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: String((root._nexus?.shortcutCatalog ?? []).length) + " " + Translation.tr("configurable shortcuts · Click to customize")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }

                    Rectangle {
                        height: 28
                        width: openTabPillRow.implicitWidth + 16
                        radius: 6
                        color: Appearance.colors.colSecondaryContainer
                        RowLayout {
                            id: openTabPillRow
                            anchors.centerIn: parent
                            spacing: 4
                            StyledText {
                                text: Translation.tr("Configure")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            MaterialSymbol {
                                text: "arrow_forward"
                                iconSize: 14
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }

                MouseArea {
                    id: openShortcutsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.shortcutsTabOpen = true;
                        shortcutCaptureScope.forceActiveFocus();
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 0
                Layout.preferredHeight: 0
            }
        }

        // ── TAB 2: Keyboard Shortcuts Sub-Tab (Opened strictly via openNexusShortcutsTabButton, sized to standardBentoHeight) ──
        FocusScope {
            id: shortcutCaptureScope
            objectName: "nexusShortcutCaptureScope"
            visible: root.shortcutsTabOpen
            Layout.fillWidth: true
            Layout.fillHeight: visible
            Layout.preferredHeight: visible ? root.subTabContentHeight : 0
            implicitHeight: visible ? root.subTabContentHeight : 0
            focus: root.shortcutsTabOpen

            property string recordingActionId: ""
            property string filterQuery: ""

            Keys.onPressed: event => {
                if (shortcutCaptureScope.recordingActionId.length === 0)
                    return;
                event.accepted = true;
                if (event.key === Qt.Key_Escape && (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier | Qt.MetaModifier)) === 0) {
                    shortcutCaptureScope.recordingActionId = "";
                    return;
                }
                const nx = root._nexus;
                if (!nx)
                    return;
                const combo = nx.formatKeyEvent(event);
                if (combo.length > 0) {
                    nx.setShortcut(shortcutCaptureScope.recordingActionId, combo);
                    shortcutCaptureScope.recordingActionId = "";
                }
            }

            ColumnLayout {
                id: shortcutsCol
                objectName: "nexusShortcutsSubTab"
                width: parent.width
                height: parent.height
                spacing: 8

                // Top Sub-Tab Navigation Bar with Back Button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        id: closeShortcutsBtn
                        objectName: "closeNexusShortcutsTabButton"
                        visible: root.shortcutsTabOpen
                        height: 30
                        width: backBtnRow.implicitWidth + 16
                        radius: 6
                        color: backBtnMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border

                        RowLayout {
                            id: backBtnRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: "arrow_back"
                                iconSize: 15
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                text: Translation.tr("Back")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                            }
                        }

                        MouseArea {
                            id: backBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                shortcutCaptureScope.recordingActionId = "";
                                root.shortcutsTabOpen = false;
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Nexus Keyboard Shortcuts")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                    }

                    DialogButton {
                        objectName: "syncNexusVaultShortcutsButton"
                        buttonText: Translation.tr("Sync from Vault")
                        onClicked: {
                            if (root._nexus)
                                root._nexus.syncShortcutsFromVault();
                        }
                    }

                    DialogButton {
                        objectName: "resetNexusShortcutsButton"
                        buttonText: Translation.tr("Reset All")
                        onClicked: {
                            if (root._nexus)
                                root._nexus.resetAllShortcuts();
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Click any shortcut badge to record a new key combination, or press Escape to cancel.")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                MaterialTextField {
                    id: shortcutFilterField
                    objectName: "nexusShortcutFilterInput"
                    Layout.fillWidth: true
                    wrapMode: TextInput.NoWrap
                    placeholderText: Translation.tr("Filter shortcuts by action, key, or command...")
                    font.pixelSize: Appearance.font.pixelSize.small
                    onTextChanged: shortcutCaptureScope.filterQuery = text.trim().toLowerCase()
                }

                Flickable {
                    id: shortcutsListFlick
                    objectName: "nexusShortcutsFlickable"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 200
                    Layout.preferredHeight: Math.max(240, root.subTabContentHeight - 110)
                    contentWidth: width
                    contentHeight: shortcutListColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: StyledScrollBar {
                        policy: shortcutsListFlick.contentHeight > shortcutsListFlick.height + 2 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    }

                    ColumnLayout {
                        id: shortcutListColumn
                        objectName: "nexusShortcutsList"
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: {
                                const catalog = root._nexus?.shortcutCatalog ?? [];
                                const q = shortcutCaptureScope.filterQuery;
                                const _rev = root._nexus?._shortcutRevision ?? 0;
                                void(_rev);
                                if (q.length === 0)
                                    return catalog;
                                const out = [];
                                for (let i = 0; i < catalog.length; ++i) {
                                    const item = catalog[i];
                                    if (!item)
                                        continue;
                                    const activeCombo = String(root._nexus?.shortcutFor(item.id) ?? item.defaultKey ?? "").toLowerCase();
                                    const vaultCmd = String(item.obsidianCommand ?? item.obsidianId ?? "").toLowerCase();
                                    if (String(item.title ?? "").toLowerCase().indexOf(q) !== -1
                                        || String(item.description ?? "").toLowerCase().indexOf(q) !== -1
                                        || vaultCmd.indexOf(q) !== -1
                                        || activeCombo.indexOf(q) !== -1) {
                                        out.push(item);
                                    }
                                }
                                return out;
                            }

                            delegate: Rectangle {
                                id: shortcutRowDelegate
                                required property var modelData
                                objectName: "nexusShortcutRow_" + String(modelData.id ?? "")
                                Layout.fillWidth: true
                                Layout.preferredHeight: 44
                                radius: Appearance.rounding.small ?? 8
                                color: Appearance.colors.colLayer1
                                border.width: (shortcutCaptureScope.recordingActionId === modelData.id) ? 2 : 1
                                border.color: (shortcutCaptureScope.recordingActionId === modelData.id)
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colLayer0Border

                                readonly property string currentCombo: {
                                    const _rev = root._nexus?._shortcutRevision ?? 0;
                                    void(_rev);
                                    return root._nexus
                                        ? root._nexus.shortcutFor(modelData.id)
                                        : String(modelData.defaultKey ?? "");
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: String(modelData.title ?? "")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            readonly property string cmdLabel: String(modelData.obsidianCommand ?? modelData.obsidianId ?? "")
                                            text: String(modelData.description ?? "") + (cmdLabel.length > 0 ? ("  ·  " + cmdLabel) : "")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colSubtext
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Record / Active Keybinding Badge Button
                                    Rectangle {
                                        objectName: "nexusShortcutBindButton_" + String(modelData.id ?? "")
                                        Layout.preferredHeight: 28
                                        Layout.preferredWidth: Math.max(96, keyComboText.implicitWidth + 20)
                                        radius: 6
                                        color: (shortcutCaptureScope.recordingActionId === shortcutRowDelegate.modelData.id)
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSecondaryContainer

                                        StyledText {
                                            id: keyComboText
                                            anchors.centerIn: parent
                                            text: (shortcutCaptureScope.recordingActionId === shortcutRowDelegate.modelData.id)
                                                ? Translation.tr("Press keys...")
                                                : (shortcutRowDelegate.currentCombo || Translation.tr("Unbound"))
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Bold
                                            color: (shortcutCaptureScope.recordingActionId === shortcutRowDelegate.modelData.id)
                                                ? Appearance.colors.colOnPrimary
                                                : Appearance.colors.colOnSecondaryContainer
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (shortcutCaptureScope.recordingActionId === shortcutRowDelegate.modelData.id) {
                                                    shortcutCaptureScope.recordingActionId = "";
                                                } else {
                                                    shortcutCaptureScope.recordingActionId = shortcutRowDelegate.modelData.id;
                                                    shortcutCaptureScope.forceActiveFocus();
                                                }
                                            }
                                        }
                                    }

                                    // Reset single shortcut button
                                    Rectangle {
                                        objectName: "nexusShortcutResetButton_" + String(modelData.id ?? "")
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        width: 28
                                        height: 28
                                        radius: 6
                                        color: resetSingleMouse.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "restart_alt"
                                            iconSize: 15
                                            color: Appearance.colors.colSubtext
                                        }

                                        MouseArea {
                                            id: resetSingleMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (root._nexus)
                                                    root._nexus.resetShortcut(shortcutRowDelegate.modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    }

    NexusSettings.NexusTodoSettings {
        id: nexusTodoAndQuickNotesCard
        Layout.fillWidth: true
        _preventBentoReparent: true
        visible: !root.shortcutsTabOpen
        settingsView: "all"
    }
}
