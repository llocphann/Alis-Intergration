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

    function _step(baseColor: color, steps: int): color {
        const c = Qt.color(baseColor);
        const stepUnit = c.hslLightness > 0.86 ? -0.022 : 0.022;
        return ColorUtils.tonalStep(c, steps * stepUnit);
    }

    readonly property color _baseSurface: Appearance.colors.colLayer1Base ?? Appearance.colors.colLayer1
    readonly property color _tonalCard: _step(_baseSurface, 1)
    readonly property color _tonalSubCard: _step(_baseSurface, 2)
    readonly property color _tonalHover: _step(_baseSurface, 3)
    readonly property color _accentBadgeBg: ColorUtils.mix(Appearance.colors.colPrimary, _tonalSubCard, 0.22)
    readonly property color _accentBadgeFg: ColorUtils.ensureReadable(Appearance.colors.colPrimary, _tonalSubCard, 4.8)

    readonly property var _nexus: root.nexusOverride ?? AlisIntergration.session?.nexus ?? null
    readonly property bool _hasLiveNexus: root._nexus !== null
    readonly property int _shortcutCount: Number((root._nexus?.shortcutCatalog ?? []).length)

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
            // ── TAB 1: Main Nexus Settings ──
            ColumnLayout {
                id: mainSettingsSubTab
                objectName: "nexusMainSettingsSubTab"
                visible: !root.shortcutsTabOpen
                Layout.fillWidth: true
                spacing: 10

                // Hero Status Strip
                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: heroRowLayout.implicitHeight + 20
                    radius: Appearance.rounding.normal ?? 12
                    color: root._tonalCard

                    RowLayout {
                        id: heroRowLayout
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 12

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            width: 40
                            height: 40
                            radius: 11
                            color: root._accentBadgeBg
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "hub"
                                iconSize: 21
                                color: root._accentBadgeFg
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Alis Nexus Knowledge Workspace")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSurface
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                wrapMode: Text.WordWrap
                                text: Translation.tr("Rust-powered knowledge graph, Logseq-style hybrid block outliner, and Vim markdown editor for your shared vault.")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            visible: mainSettingsSubTab.width >= 480
                            height: 26
                            implicitWidth: heroStatusPill.implicitWidth + 16
                            radius: 13
                            color: root._tonalSubCard

                            RowLayout {
                                id: heroStatusPill
                                anchors.centerIn: parent
                                spacing: 5

                                Rectangle {
                                    width: 7
                                    height: 7
                                    radius: 4
                                    color: root._hasLiveNexus
                                        ? ColorUtils.ensureReadable(Qt.color("#73daca"), root._tonalSubCard, 4.0)
                                        : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    text: root._hasLiveNexus ? Translation.tr("Connected") : Translation.tr("Standalone")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }
                }

                // Shared Vault & Unified Database Tonal Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: vaultCardCol.implicitHeight + 24
                    radius: Appearance.rounding.normal ?? 12
                    color: root._tonalCard

                    ColumnLayout {
                        id: vaultCardCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Nexus vault folder")
                                color: Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 8

                                MaterialTextField {
                                    id: todoNexusVaultPath
                                    objectName: "nexusVaultPath"
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    wrapMode: TextInput.NoWrap
                                    placeholderText: ""
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnSurface
                                    text: Todo.sharedVaultPath
                                    background: Rectangle {
                                        color: root._tonalSubCard
                                        radius: Appearance.rounding.small
                                        border.width: todoNexusVaultPath.activeFocus ? 2 : 0
                                        border.color: Appearance.colors.colPrimary
                                    }
                                    onEditingFinished: root.saveSharedVaultPath(text)

                                    StyledToolTip {
                                        text: Translation.tr("Primary database folder for Nexus, Planner, Quick Notes, To-do, Spaced Repetition, and Exercises Tracker.")
                                    }
                                }

                                RippleButton {
                                    objectName: "nexusVaultBrowseButton"
                                    implicitHeight: 34
                                    implicitWidth: browseBtnRow.implicitWidth + 22
                                    buttonRadius: Appearance.rounding.small
                                    colBackground: root._tonalSubCard
                                    colBackgroundHover: root._tonalHover
                                    onClicked: picker.open()
                                    contentItem: Item {
                                        RowLayout {
                                            id: browseBtnRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            MaterialSymbol {
                                                text: "folder_open"
                                                iconSize: 16
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                text: Translation.tr("Browse")
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignHCenter
                                                color: Appearance.colors.colOnLayer1
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Unified DB Info Banner + Connected Modules Pills
                        Rectangle {
                            objectName: "nexusUnifiedDatabaseBanner"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: unifiedDbOuterCol.implicitHeight + 16
                            radius: Appearance.rounding.small ?? 10
                            color: root._tonalSubCard

                            ColumnLayout {
                                id: unifiedDbOuterCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 7

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 10

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        width: 30
                                        height: 30
                                        radius: 8
                                        color: root._accentBadgeBg
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "database"
                                            iconSize: 17
                                            color: root._accentBadgeFg
                                        }
                                    }

                                    ColumnLayout {
                                        id: unifiedDbCol
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: Translation.tr("Unified Nexus Database · Planner, Quick Notes, To-do, Spaced Repetition & Exercises")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: Directories.shortHomePath(Directories.nexusDbPath)
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colSubtext
                                            elide: Text.ElideMiddle
                                        }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 6

                                    Repeater {
                                        model: [
                                            Translation.tr("Planner"),
                                            Translation.tr("To-do"),
                                            Translation.tr("Quick Notes"),
                                            Translation.tr("Spaced Repetition"),
                                            Translation.tr("Exercises")
                                        ]
                                        delegate: Rectangle {
                                            required property string modelData
                                            height: 20
                                            implicitWidth: dbModTxt.implicitWidth + 14
                                            radius: 10
                                            color: root._tonalCard
                                            StyledText {
                                                id: dbModTxt
                                                anchors.centerIn: parent
                                                text: modelData
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                color: Appearance.colors.colOnLayer1
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Workspace Behavior 2-Column Responsive Tile Grid
                GridLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    columns: width >= 540 ? 2 : 1
                    columnSpacing: 10
                    rowSpacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        implicitHeight: overlayTileCol.implicitHeight + 16
                        radius: Appearance.rounding.normal ?? 10
                        color: root._tonalCard

                        ColumnLayout {
                            id: overlayTileCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 2

                            SettingsSwitch {
                                objectName: "nexusOverlayModeSwitch"
                                Layout.fillWidth: true
                                enabled: root._hasLiveNexus
                                buttonIcon: "layers"
                                text: Translation.tr("Overlay mode by default")
                                autoToggle: false
                                checked: root._nexus?._defaultOverlayMode ?? root._nexus?.overlayMode ?? true
                                onToggledByUser: nextChecked => {
                                    if (root._nexus)
                                        root._nexus.setOverlayMode(nextChecked);
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.leftMargin: 36
                                Layout.rightMargin: 8
                                Layout.bottomMargin: 4
                                wrapMode: Text.WordWrap
                                text: Translation.tr("Launch Nexus as a top overlay instead of a tiled window.")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        implicitHeight: vimTileCol.implicitHeight + 16
                        radius: Appearance.rounding.normal ?? 10
                        color: root._tonalCard

                        ColumnLayout {
                            id: vimTileCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 2

                            SettingsSwitch {
                                objectName: "nexusVimModeSwitch"
                                Layout.fillWidth: true
                                enabled: root._hasLiveNexus
                                buttonIcon: "keyboard_alt"
                                text: Translation.tr("Vim keybindings")
                                autoToggle: false
                                checked: root._nexus?.vimEnabled ?? true
                                onToggledByUser: nextChecked => {
                                    if (root._nexus)
                                        root._nexus.setVimEnabled(nextChecked);
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.leftMargin: 36
                                Layout.rightMargin: 8
                                Layout.bottomMargin: 4
                                wrapMode: Text.WordWrap
                                text: Translation.tr("Modal Normal/Insert/Visual editing inside Markdown notes.")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                // Non-intrusive notice only when standalone / offline
                Rectangle {
                    visible: !root._hasLiveNexus
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: offlineRow.implicitHeight + 14
                    radius: Appearance.rounding.small ?? 8
                    color: root._tonalSubCard

                    RowLayout {
                        id: offlineRow
                        anchors.fill: parent
                        anchors.margins: 7
                        spacing: 8
                        MaterialSymbol {
                            text: "info"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            text: Boolean(Config?.isSettingsProcess)
                                ? Translation.tr("Nexus service is starting; live mode switches will activate once ready.")
                                : Translation.tr("Nexus session is inactive in standalone view; live mode toggles activate in an Alis shell session.")
                        }
                    }
                }

                // ── Keyboard Shortcuts Interactive Tonal Card ──
                Rectangle {
                    id: openShortcutsCard
                    objectName: "openNexusShortcutsTabButton"
                    visible: !root.shortcutsTabOpen
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 58
                    radius: Appearance.rounding.normal ?? 10
                    color: openShortcutsMouse.containsMouse ? root._tonalHover : root._tonalCard

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Rectangle {
                            width: 36
                            height: 36
                            radius: 9
                            color: root._accentBadgeBg
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "keyboard"
                                iconSize: 18
                                color: root._accentBadgeFg
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Keyboard Shortcuts & Keybindings")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: String(root._shortcutCount) + " " + Translation.tr("configurable shortcuts · Click to customize")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            height: 30
                            width: openTabPillRow.implicitWidth + 18
                            radius: 8
                            color: openShortcutsMouse.containsMouse
                                ? Appearance.colors.colPrimary
                                : root._tonalSubCard
                            RowLayout {
                                id: openTabPillRow
                                anchors.centerIn: parent
                                spacing: 5
                                StyledText {
                                    text: Translation.tr("Configure")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: openShortcutsMouse.containsMouse
                                        ? Appearance.colors.colOnPrimary
                                        : Appearance.colors.colOnLayer1
                                }
                                MaterialSymbol {
                                    text: "arrow_forward"
                                    iconSize: 14
                                    color: openShortcutsMouse.containsMouse
                                        ? Appearance.colors.colOnPrimary
                                        : Appearance.colors.colPrimary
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

            // ── TAB 2: Keyboard Shortcuts Sub-Tab ──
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
                    spacing: 10

                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 8

                        RippleButton {
                            id: closeShortcutsBtn
                            objectName: "closeNexusShortcutsTabButton"
                            visible: root.shortcutsTabOpen
                            implicitHeight: 32
                            implicitWidth: backBtnRow.implicitWidth + 18
                            buttonRadius: 8
                            colBackground: root._tonalCard
                            colBackgroundHover: root._tonalHover
                            onClicked: {
                                shortcutCaptureScope.recordingActionId = "";
                                root.shortcutsTabOpen = false;
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: backBtnRow
                                    anchors.centerIn: parent
                                    spacing: 5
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
                            }
                        }

                        StyledText {
                            height: 32
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Nexus Keyboard Shortcuts")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                        }

                        RippleButton {
                            objectName: "syncNexusVaultShortcutsButton"
                            implicitHeight: 32
                            implicitWidth: syncVaultRow.implicitWidth + 20
                            buttonRadius: 8
                            colBackground: root._tonalCard
                            colBackgroundHover: root._tonalHover
                            onClicked: {
                                if (root._nexus)
                                    root._nexus.syncShortcutsFromVault();
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: syncVaultRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    MaterialSymbol {
                                        text: "sync"
                                        iconSize: 14
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        text: Translation.tr("Sync from Vault")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer1
                                    }
                                }
                            }
                        }

                        RippleButton {
                            objectName: "resetNexusShortcutsButton"
                            implicitHeight: 32
                            implicitWidth: resetAllRow.implicitWidth + 20
                            buttonRadius: 8
                            colBackground: root._tonalCard
                            colBackgroundHover: root._tonalHover
                            onClicked: {
                                if (root._nexus)
                                    root._nexus.resetAllShortcuts();
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: resetAllRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    MaterialSymbol {
                                        text: "restart_alt"
                                        iconSize: 14
                                        color: Appearance.colors.colSubtext
                                    }
                                    StyledText {
                                        text: Translation.tr("Reset All")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer1
                                    }
                                }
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
                        background: Rectangle {
                            color: root._tonalCard
                            radius: Appearance.rounding.small
                            border.width: shortcutFilterField.activeFocus ? 2 : 0
                            border.color: Appearance.colors.colPrimary
                        }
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
                                    readonly property bool isRecording: shortcutCaptureScope.recordingActionId === modelData.id
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    radius: Appearance.rounding.small ?? 8
                                    color: root._tonalCard
                                    border.width: isRecording ? 2 : 0
                                    border.color: Appearance.colors.colPrimary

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
                                            Layout.minimumWidth: 0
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

                                        Rectangle {
                                            objectName: "nexusShortcutBindButton_" + String(modelData.id ?? "")
                                            Layout.preferredHeight: 28
                                            Layout.preferredWidth: Math.max(96, keyComboText.implicitWidth + 20)
                                            radius: 7
                                            color: shortcutRowDelegate.isRecording
                                                ? Appearance.colors.colPrimary
                                                : root._tonalSubCard

                                            StyledText {
                                                id: keyComboText
                                                anchors.centerIn: parent
                                                text: shortcutRowDelegate.isRecording
                                                    ? Translation.tr("Press keys...")
                                                    : (shortcutRowDelegate.currentCombo || Translation.tr("Unbound"))
                                                font.family: Appearance.font.family.monospace
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Bold
                                                color: shortcutRowDelegate.isRecording
                                                    ? Appearance.colors.colOnPrimary
                                                    : Appearance.colors.colOnLayer1
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (shortcutRowDelegate.isRecording) {
                                                        shortcutCaptureScope.recordingActionId = "";
                                                    } else {
                                                        shortcutCaptureScope.recordingActionId = shortcutRowDelegate.modelData.id;
                                                        shortcutCaptureScope.forceActiveFocus();
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            objectName: "nexusShortcutResetButton_" + String(modelData.id ?? "")
                                            implicitWidth: 28
                                            implicitHeight: 28
                                            width: 28
                                            height: 28
                                            radius: 7
                                            color: resetSingleMouse.containsMouse ? root._tonalHover : root._tonalSubCard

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
