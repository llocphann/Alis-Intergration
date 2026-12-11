pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "components" as FilesComp
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

FocusScope {
    id: root
    objectName: "alisFilesOverlayWorkspace"
    focus: true

    // Always-visible leaf focus target inside FocusScope so hiding promptField/pathField/filterField
    // never leaves FocusScope's scopedFocusItem pointing at an invisible TextField.
    Item {
        id: surfaceKeyTarget
        objectName: "alisFilesSurfaceKeyTarget"
        focus: true
    }

    property var files: null
    property bool embeddedSurface: false
    property bool bottomDocked: true
    property bool transitionSettled: true
    property bool _destroyed: false
    Component.onDestruction: _destroyed = true

    // Local UI modal / transient state
    property bool pathEditActive: false
    property bool filterBarOpen: false
    property bool sortMenuOpen: false
    property bool contextMenuOpen: false
    property real contextMenuX: 0
    property real contextMenuY: 0
    property var contextEntry: null
    property bool contextFolderHasAudio: false
    property bool driveMenuOpen: false
    property real driveMenuX: 0
    property real driveMenuY: 0
    property var driveMenuTarget: null
    property var promptDriveTarget: null
    readonly property bool portalActive: Boolean(root.files?.portalActive)
    readonly property var portalRequest: root.files?.portalRequest ?? null
    readonly property string portalKind: String(root.portalRequest?.kind ?? "open_file")
    readonly property bool portalDirectoryMode: root.portalActive && Boolean(root.portalRequest?.directory)
    readonly property bool portalAllowsMultiple: root.portalActive && root.portalKind === "open_file" && Boolean(root.portalRequest?.multiple)
    property bool portalFilterMenuOpen: false
    property var portalOverwriteTargets: []
    property string portalOverwriteMessage: ""
    readonly property string portalAcceptLabel: {
        const raw = String(root.portalRequest?.accept_label ?? "").trim();
        if (raw.length > 0)
            return raw;
        if (root.portalKind === "save_file" || root.portalKind === "save_files")
            return Translation.tr("Save");
        return root.portalDirectoryMode ? Translation.tr("Select Folder") : Translation.tr("Open");
    }
    function _asArray(val): var {
        if (Array.isArray(val))
            return val.slice();
        if (val && typeof val === "object" && typeof val.length === "number")
            return Array.from(val);
        return [];
    }

    readonly property bool portalCanConfirm: {
        if (!root.portalActive || root.activePath.length === 0)
            return false;
        if (root.portalKind === "save_file")
            return String(root.files?.portalSaveName ?? "").trim().length > 0;
        if (root.portalKind === "save_files")
            return root._asArray(root.portalRequest?.save_files).length > 0;
        if (root.portalDirectoryMode)
            return true;
        return root._selectedPortalEntries(false).length > 0
            || root._selectedPortalEntries(true).length === 1;
    }
    readonly property string portalSummaryText: {
        const toast = String(root.files?.toastMessage ?? "");
        if (toast.length > 0)
            return toast;
        if (root.portalKind === "save_file")
            return Translation.tr("Saving in %1").arg(root.activePath);
        if (root.portalKind === "save_files") {
            const cnt = root._asArray(root.portalRequest?.save_files).length;
            const dirs = root._selectedPortalEntries(true);
            const targetDir = dirs.length === 1 ? String(dirs[0].path) : root.activePath;
            return cnt > 0
                ? Translation.tr("Save %1 file(s) in %2").arg(cnt).arg(targetDir)
                : Translation.tr("Save in %1").arg(targetDir);
        }
        if (root.portalDirectoryMode) {
            const dirs = root._selectedPortalEntries(true);
            if (dirs.length === 1)
                return Translation.tr("Selected folder: %1").arg(String(dirs[0].name ?? ""));
            if (dirs.length > 1)
                return Translation.tr("%1 folders selected").arg(dirs.length);
            return Translation.tr("Current folder: %1").arg(root.activePath);
        }
        const fs = root._selectedPortalEntries(false);
        if (fs.length === 0)
            return root.portalAllowsMultiple ? Translation.tr("Select one or more files") : Translation.tr("Select a file");
        if (fs.length === 1)
            return String(fs[0].name ?? "") + (fs[0].size_label ? (" · " + String(fs[0].size_label)) : "");
        return Translation.tr("%1 files selected").arg(fs.length);
    }

    function _selectedPortalEntries(wantDir: bool): var {
        const sel = Object.create(null);
        for (const p of (root.selectedPaths ?? []))
            sel[String(p)] = true;
        const out = [];
        for (const e of (root.entries ?? [])) {
            if (e && sel[String(e.path)] && Boolean(e.is_dir) === Boolean(wantDir))
                out.push(e);
        }
        return out;
    }

    function _resetPortalUiState(): void {
        root.portalFilterMenuOpen = false;
        root.portalOverwriteTargets = [];
        root.portalOverwriteMessage = "";
        if (root.promptMode === "confirmPortalOverwrite")
            root.promptMode = "";
        if (root.portalActive && root.portalKind === "save_file") {
            Qt.callLater(() => {
                if (root._destroyed || !root.portalActive || root.portalKind !== "save_file")
                    return;
                const sf = portalBar?.saveNameField ?? null;
                if (!sf || !sf.visible)
                    return;
                sf.forceActiveFocus();
                const dot = sf.text.lastIndexOf(".");
                if (dot > 0)
                    sf.select(0, dot);
                else
                    sf.selectAll();
            });
        }
    }

    property string promptMode: "" // "" | "mkdir" | "mkfile" | "create" | "rename" | "compress" | "symlink" | "connectServer" | "extractPassword" | "confirmDelete" | "confirmEmptyTrash" | "confirmRepairDrive" | "confirmCheckDrive" | "confirmPortalOverwrite"
    property string promptTargetPath: ""
    property string promptInputText: ""
    property string compressFormat: "zip"
    property string compressPassword: ""
    property int focusIndex: -1
    property bool markMode: false
    property string _pendingVimKey: ""
    property string typeAheadBuffer: ""
    property bool paletteOpen: false
    property string paletteQuery: ""
    property int paletteIndex: 0
    property bool bulkRenameOpen: false
    property var bulkRenamePaths: []
    property string brFind: ""
    property string brReplace: ""
    property bool brRegex: false
    property string brPrefix: ""
    property string brSuffix: ""
    property bool brNumbering: false
    property int brNumStart: 1
    property int brNumPad: 2
    property string brCase: "none"
    property var brPreviewItems: []
    property int brConflictCount: 0
    property string brError: ""
    property bool diskUsageOpen: false
    property bool dupFinderOpen: false
    property bool openWithModalOpen: false
    property string openWithModalPath: ""
    property string openWithModalName: ""
    property bool conflictApplyAll: false
    property bool railExpanded: true
    property bool placesExpanded: true
    property bool bookmarksExpanded: true
    property bool drivesExpanded: true
    property string activePropsTab: "general" // "general" | "permissions" | "checksums" | "details" | "companion"
    property bool openWithPickerOpen: false
    property string verifyHashInput: ""
    property string focusedRegion: "primary" // "rail" | "primary" | "secondary" | "preview" | "properties"
    property string lastInspectorRegion: "preview"
    property int railFocusIndex: 0
    property bool fileDragActive: false
    property var fileDragPaths: []
    property var fileDragUrls: []
    property var fileDragFilePaths: []
    property var fileDragFileUrls: []
    property string fileDragLabel: ""
    property string fileDragIcon: "draft"
    property real fileDragX: 0
    property real fileDragY: 0
    property string fileDragHoverTarget: "" // "" | "chat" | "pocket" | "companion" | "move" | "copy" | "trash"

    Timer {
        id: typeAheadTimer
        interval: 900
        repeat: false
        onTriggered: root.typeAheadBuffer = ""
    }

    Timer {
        id: bulkRenamePreviewTimer
        interval: 120
        repeat: false
        onTriggered: root.refreshBulkRenamePreview()
    }

    function scheduleBulkRenamePreview(): void {
        bulkRenamePreviewTimer.restart();
    }

    onVisibleChanged: {
        if (!root.visible && root.fileDragActive)
            root.cancelOverlayFileDrag();
    }

    onPromptModeChanged: {
        if (root.promptMode.length === 0) {
            root.promptDriveTarget = null;
            root.focusPrimarySurface();
        }
    }
    onPathEditActiveChanged: {
        if (!root.pathEditActive)
            root.focusPrimarySurface();
    }
    onFilterBarOpenChanged: {
        if (!root.filterBarOpen)
            root.focusPrimarySurface();
    }

    Connections {
        target: root.files
        function onPortalActiveChanged(): void {
            root._resetPortalUiState();
        }
        function onPortalRequestChanged(): void {
            root._resetPortalUiState();
        }
        function onRailOpenChanged(): void {
            if (root.files && !root.files.railOpen && root.focusedRegion === "rail")
                root.focusRegion(root.activeIsSecondary ? "secondary" : "primary");
        }
        function onInspectorOpenChanged(): void {
            if (root.files && !root.files.inspectorOpen && (root.focusedRegion === "preview" || root.focusedRegion === "properties"))
                root.focusRegion(root.activeIsSecondary ? "secondary" : "primary");
        }
        function onSplitOpenChanged(): void {
            if (root.files && !root.files.splitOpen && root.focusedRegion === "secondary")
                root.focusRegion("primary");
        }
        function onPasswordPromptNonceChanged(): void {
            const ap = String(root.files?.passwordPromptArchivePath ?? "");
            if (ap.length > 0)
                root.beginPrompt("extractPassword", ap, "");
        }
        function onDrivesChanged(): void {
            const list = root.files?.drives ?? [];
            const findMatch = target => {
                if (!target)
                    return null;
                const dev = String(target.block_device ?? "");
                if (dev.length === 0)
                    return null;
                const uuid = String(target.uuid ?? "").toLowerCase();
                const fs = String(target.fs_type ?? "").toLowerCase();
                for (const d of list) {
                    if (String(d?.block_device ?? "") !== dev)
                        continue;
                    if (uuid.length > 0 && String(d?.uuid ?? "").toLowerCase() !== uuid)
                        continue;
                    if (fs.length > 0 && String(d?.fs_type ?? "").toLowerCase() !== fs)
                        continue;
                    return d;
                }
                return null;
            };
            if (root.driveMenuOpen && root.driveMenuTarget) {
                const updated = findMatch(root.driveMenuTarget);
                if (updated) {
                    root.driveMenuTarget = updated;
                } else {
                    root.driveMenuOpen = false;
                    root.driveMenuTarget = null;
                }
            }
            if ((root.promptMode === "confirmRepairDrive" || root.promptMode === "confirmCheckDrive") && root.promptDriveTarget) {
                const updated = findMatch(root.promptDriveTarget);
                if (updated) {
                    root.promptDriveTarget = updated;
                } else {
                    root.promptMode = "";
                    root.promptDriveTarget = null;
                    if (root.files)
                        root.files.showToast("Drive changed or disconnected; operation canceled", false, true);
                }
            }
        }
    }

    Timer {
        id: propsLoadTimer
        interval: 60
        repeat: false
        onTriggered: root.refreshInspectorProperties()
    }

    function schedulePropsLoad(): void {
        propsLoadTimer.restart();
    }
    readonly property var gridZoomSteps: [40, 56, 72, 96, 128, 176, 240]

    function closestGridStepIndex(px: int): int {
        let bestIdx = 2;
        let bestDiff = 9999;
        for (let i = 0; i < root.gridZoomSteps.length; ++i) {
            const diff = Math.abs(root.gridZoomSteps[i] - px);
            if (diff < bestDiff) {
                bestDiff = diff;
                bestIdx = i;
            }
        }
        return bestIdx;
    }

    component HeadToolButton: FilesComp.AlisFilesHeadToolButton {}
    component AlisFileArt: FilesComp.AlisFilesFileArt {}

    component OverlayFilePane: Item {
        id: paneRoot
        property var files: null
        property string paneDirPath: ""
        property bool isSecondary: false
        property bool isActivePane: true
        property bool isFocusedPane: true
        property bool splitOpen: false
        property string viewMode: "grid"
        property int gridIconSize: 72
        property int listZoom: 1
        property var entriesList: []
        property var selectedList: []
        property var gitBadgesMap: ({})
        property var thumbMap: ({})
        property bool thumbnailsEnabled: true
        property var clipboardPaths: []
        property string clipboardOp: ""
        property string sortField: "name"
        property string sortOrder: "asc"
        property string filterText: ""
        property string errorMessage: ""
        property bool loadingDir: false
        property var iconForEntryFn: null
        property int focusIdx: -1
        property bool multiSelectAllowed: true
        property bool filterPredicateActive: false
        readonly property int gridColumns: Math.max(1, Math.floor(Math.max(1, paneGridView.width) / Math.max(1, paneGridView.cellWidth)))

        signal paneFocused()
        signal selectionRequested(int idx, bool toggle, bool range)
        signal itemActivated(var entry)
        signal contextRequested(var entry, Item sourceItem, real localX, real localY)
        signal clearSelectionRequested()
        signal sortRequested(string field)
        signal dragStarted(var entry, Item sourceItem, real localX, real localY)
        signal dragMoved(Item sourceItem, real localX, real localY)
        signal dragEnded()
        signal dragCanceled()
        signal pathsDropped(var paths, string destDir)
        signal rubberBandSelected(var paths)

        readonly property bool showKindCol: paneRoot.width >= 470
        readonly property bool showModCol: paneRoot.width >= 350
        readonly property bool showSizeCol: paneRoot.width >= 250

        function ensureIndexVisible(idx: int): void {
            if (idx < 0 || idx >= paneRoot.entriesList.length)
                return;
            if (paneRoot.viewMode === "list")
                paneListView.positionViewAtIndex(idx, ListView.Contain);
            else
                paneGridView.positionViewAtIndex(idx, GridView.Contain);
        }

        readonly property var _selectedSet: {
            const set = Object.create(null);
            const list = paneRoot.selectedList ?? [];
            for (let i = 0; i < list.length; ++i)
                set[String(list[i])] = true;
            return set;
        }
        readonly property var _cutSet: {
            if (paneRoot.clipboardOp !== "cut")
                return null;
            const set = Object.create(null);
            const list = paneRoot.clipboardPaths ?? [];
            for (let i = 0; i < list.length; ++i)
                set[String(list[i])] = true;
            return set;
        }

        function isSelected(path: string): bool {
            return Boolean(paneRoot._selectedSet[path]);
        }

        function isCut(path: string): bool {
            return Boolean(paneRoot._cutSet && paneRoot._cutSet[path]);
        }

        clip: true

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            z: 20
            visible: paneRoot.splitOpen
            color: paneRoot.isFocusedPane
                ? Qt.alpha(Appearance.colors.colOnSurface, 0.18)
                : (paneRoot.isActivePane
                    ? Qt.alpha(Appearance.colors.colOnSurface, 0.09)
                    : Qt.alpha(Appearance.colors.colOutlineVariant, 0.18))
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: paneRoot.splitOpen ? 2 : 0
            spacing: 0
            opacity: (!paneRoot.splitOpen || paneRoot.isActivePane) ? 1.0 : 0.88

            // Responsive List column header
            Rectangle {
                visible: paneRoot.viewMode === "list" && paneRoot.entriesList.length > 0
                Layout.fillWidth: true
                height: 28
                color: "transparent"
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10
                    Item {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 80
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Name" + (paneRoot.sortField === "name" ? (paneRoot.sortOrder === "asc" ? " ▲" : " ▼") : "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colSubtext
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: paneRoot.sortRequested("name") }
                    }
                    Item {
                        visible: paneRoot.showModCol
                        Layout.preferredWidth: 142
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Modified" + (paneRoot.sortField === "modified" ? (paneRoot.sortOrder === "asc" ? " ▲" : " ▼") : "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colSubtext
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: paneRoot.sortRequested("modified") }
                    }
                    Item {
                        visible: paneRoot.showSizeCol
                        Layout.preferredWidth: 86
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Size" + (paneRoot.sortField === "size" ? (paneRoot.sortOrder === "asc" ? " ▲" : " ▼") : "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colSubtext
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: paneRoot.sortRequested("size") }
                    }
                    Item {
                        visible: paneRoot.showKindCol
                        Layout.preferredWidth: 112
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Kind" + (paneRoot.sortField === "kind" ? (paneRoot.sortOrder === "asc" ? " ▲" : " ▼") : "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colSubtext
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: paneRoot.sortRequested("kind") }
                    }
                }
            }

            // Content Viewport (Grid/Gallery | List | Empty + Rubber-Band + Internal D&D)
            Item {
                id: paneViewport
                Layout.fillWidth: true
                Layout.fillHeight: true

                function selectInRubberBand(rx: real, ry: real, rw: real, rh: real): void {
                    const list = paneRoot.entriesList ?? [];
                    if (list.length === 0)
                        return;
                    const hits = [];
                    if (paneRoot.viewMode === "list") {
                        const rowH = (paneRoot.listZoom === 0 ? 28 : (paneRoot.listZoom === 2 ? 42 : 34)) + 2;
                        const topY = ry + paneListView.contentY;
                        const botY = topY + rh;
                        const lo = Math.max(0, Math.floor(topY / rowH));
                        const hi = Math.min(list.length - 1, Math.floor(botY / rowH));
                        for (let i = lo; i <= hi; ++i) {
                            const p = String(list[i]?.path ?? "");
                            if (p.length > 0) hits.push(p);
                        }
                    } else {
                        const cw = Math.max(1, paneGridView.cellWidth);
                        const ch = Math.max(1, paneGridView.cellHeight);
                        const cols = paneRoot.gridColumns;
                        const leftX = (rx - 10) + paneGridView.contentX;
                        const rightX = leftX + rw;
                        const topY = (ry - 10) + paneGridView.contentY;
                        const botY = topY + rh;
                        for (let i = 0; i < list.length; ++i) {
                            const col = i % cols;
                            const row = Math.floor(i / cols);
                            const ix = col * cw;
                            const iy = row * ch;
                            if (ix + cw - 6 >= leftX && ix <= rightX && iy + ch - 6 >= topY && iy <= botY) {
                                const p = String(list[i]?.path ?? "");
                                if (p.length > 0) hits.push(p);
                            }
                        }
                    }
                    paneRoot.rubberBandSelected(hits);
                }

                DropArea {
                    id: paneBgDropArea
                    anchors.fill: parent
                    keys: ["alis-files/paths", "text/uri-list"]
                    onEntered: drag => {
                        const paths = root._extractDropPaths(drag);
                        const dest = paneRoot.paneDirPath;
                        if (paths.length === 0 || dest.length === 0 || paths.every(p => {
                            const sl = p.lastIndexOf("/");
                            const par = sl > 0 ? p.slice(0, sl) : "/";
                            return par === dest;
                        })) {
                            drag.accepted = false;
                            return;
                        }
                        drag.accepted = true;
                        root.fileDragHoverTarget = "move";
                    }
                    onExited: {
                        if (root.fileDragHoverTarget === "move")
                            root.fileDragHoverTarget = "";
                    }
                    onDropped: drop => {
                        if (root.fileDragHoverTarget === "move")
                            root.fileDragHoverTarget = "";
                        const paths = root._extractDropPaths(drop);
                        if (paths.length > 0 && paneRoot.paneDirPath.length > 0) {
                            drop.accept(Qt.MoveAction);
                            paneRoot.pathsDropped(paths, paneRoot.paneDirPath);
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 10
                    z: 25
                    visible: paneBgDropArea.containsDrag
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.08)
                    border.width: 1.5
                    border.color: Appearance.colors.colPrimary
                }

                // Grid / Gallery View
                GridView {
                    id: paneGridView
                    visible: paneRoot.viewMode !== "list" && paneRoot.entriesList.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    clip: true
                    readonly property bool isGallery: paneRoot.viewMode === "gallery"
                    readonly property int iconPx: paneRoot.gridIconSize
                    cellWidth: isGallery ? Math.min(260, iconPx + 48) : (iconPx + 44)
                    cellHeight: isGallery ? Math.min(260, iconPx + 48) : (iconPx + 66)
                    cacheBuffer: 240
                    model: visible ? paneRoot.entriesList : []

                    delegate: Item {
                        id: gridTile
                        required property int index
                        required property var modelData
                        readonly property string itemPath: String(modelData.path ?? "")
                        readonly property bool sel: paneRoot.isSelected(itemPath)
                        readonly property bool isCursor: paneRoot.isFocusedPane && gridTile.index === paneRoot.focusIdx
                        readonly property string thumbPath: String(paneRoot.thumbMap?.[itemPath] ?? "")
                        readonly property var gitBadge: paneRoot.gitBadgesMap?.[itemPath] ?? null
                        width: paneGridView.cellWidth - 6
                        height: paneGridView.cellHeight - 6
                        opacity: paneRoot.isCut(itemPath) ? 0.48 : (modelData.is_hidden ? 0.65 : 1.0)

                        Component.onCompleted: {
                            if (paneRoot.files && paneRoot.thumbnailsEnabled) {
                                const k = String(modelData.kind ?? "");
                                if (k === "Image" || k === "Pdf" || k === "Video")
                                    paneRoot.files.requestThumb(itemPath, k, paneRoot.isSecondary ? "secondary" : "primary");
                            }
                        }

                        DropArea {
                            id: gridFolderDrop
                            anchors.fill: parent
                            enabled: Boolean(gridTile.modelData.is_dir)
                            keys: ["alis-files/paths", "text/uri-list"]
                            onEntered: drag => {
                                const paths = root._extractDropPaths(drag);
                                if (paths.length === 0 || paths.includes(gridTile.itemPath)) {
                                    drag.accepted = false;
                                    return;
                                }
                                drag.accepted = true;
                                root.fileDragHoverTarget = "move";
                            }
                            onExited: {
                                if (root.fileDragHoverTarget === "move")
                                    root.fileDragHoverTarget = "";
                            }
                            onDropped: drop => {
                                if (root.fileDragHoverTarget === "move")
                                    root.fileDragHoverTarget = "";
                                const paths = root._extractDropPaths(drop);
                                if (paths.length > 0 && !paths.includes(gridTile.itemPath)) {
                                    drop.accept(Qt.MoveAction);
                                    paneRoot.pathsDropped(paths, gridTile.itemPath);
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 12
                                color: gridFolderDrop.containsDrag
                                    ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                    : (gridTile.sel
                                        ? Appearance.colors.colSecondaryContainer
                                        : ((gridHover.containsMouse || gridTile.isCursor) ? Qt.alpha(Appearance.colors.colLayer2, 0.85) : Qt.alpha(Appearance.colors.colLayer2, paneGridView.isGallery ? 0.5 : 0.25)))
                                border.width: gridFolderDrop.containsDrag ? 1.5 : 0
                                border.color: Appearance.colors.colPrimary
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: paneGridView.isGallery ? 0 : 6
                                    visible: gridTile.thumbPath.length > 0
                                    source: gridTile.thumbPath.length > 0 ? root._pathToFileUrl(gridTile.thumbPath) : ""
                                    autoTransform: true
                                    sourceSize.width: Math.max(128, Math.round(paneGridView.iconPx * 2))
                                    sourceSize.height: Math.max(128, Math.round(paneGridView.iconPx * 2))
                                    fillMode: paneGridView.isGallery ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                    asynchronous: true
                                    cache: false
                                }

                                AlisFileArt {
                                    anchors.centerIn: parent
                                    visible: gridTile.thumbPath.length === 0
                                    entry: gridTile.modelData
                                    artSize: Math.max(36, Math.round(paneGridView.iconPx * 0.82))
                                    kindIcon: paneRoot.iconForEntryFn ? paneRoot.iconForEntryFn(gridTile.modelData) : "draft"
                                }

                                Rectangle {
                                    visible: gridTile.gitBadge !== null
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 5
                                    width: 18; height: 18; radius: 5
                                    color: {
                                        const k = String(gridTile.gitBadge?.kind ?? "");
                                        if (k === "deleted" || k === "conflict") return Appearance.colors.colError;
                                        if (k === "added" || k === "untracked") return Appearance.colors.colPrimary;
                                        return Appearance.colors.colSecondary;
                                    }
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: String(gridTile.gitBadge?.short ?? "")
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }
                            }

                            Rectangle {
                                visible: !paneGridView.isGallery
                                Layout.fillWidth: true
                                height: 22
                                radius: 7
                                color: gridTile.sel ? Appearance.colors.colSecondaryContainer : "transparent"
                                StyledText {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    text: String(gridTile.modelData.name ?? "")
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    elide: Text.ElideMiddle
                                    color: gridTile.sel ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                }
                            }
                        }

                        MouseArea {
                            id: gridHover
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            preventStealing: _leftPressed
                            property bool _leftPressed: false
                            property bool _dragInitiated: false
                            property bool _suppressNextClick: false
                            property real _pressX: 0
                            property real _pressY: 0
                            onPressed: mouse => {
                                if (mouse.button === Qt.LeftButton) {
                                    _pressX = mouse.x;
                                    _pressY = mouse.y;
                                    _leftPressed = true;
                                    _dragInitiated = false;
                                }
                            }
                            onPositionChanged: mouse => {
                                if (!_leftPressed)
                                    return;
                                if (!_dragInitiated) {
                                    if (Math.hypot(mouse.x - _pressX, mouse.y - _pressY) >= 8) {
                                        _dragInitiated = true;
                                        paneRoot.dragStarted(gridTile.modelData, gridTile, mouse.x, mouse.y);
                                    }
                                } else {
                                    paneRoot.dragMoved(gridTile, mouse.x, mouse.y);
                                }
                            }
                            onReleased: mouse => {
                                if (mouse.button === Qt.LeftButton) {
                                    if (_dragInitiated) {
                                        _suppressNextClick = true;
                                        paneRoot.dragEnded();
                                    }
                                    _leftPressed = false;
                                    _dragInitiated = false;
                                }
                            }
                            onCanceled: {
                                if (_dragInitiated)
                                    paneRoot.dragCanceled();
                                _leftPressed = false;
                                _dragInitiated = false;
                            }
                            onClicked: mouse => {
                                if (_suppressNextClick) {
                                    _suppressNextClick = false;
                                    return;
                                }
                                paneRoot.paneFocused();
                                if (mouse.button === Qt.RightButton)
                                    paneRoot.contextRequested(gridTile.modelData, gridTile, mouse.x, mouse.y);
                                else
                                    paneRoot.selectionRequested(gridTile.index, Boolean(mouse.modifiers & Qt.ControlModifier), Boolean(mouse.modifiers & Qt.ShiftModifier));
                            }
                            onDoubleClicked: paneRoot.itemActivated(gridTile.modelData)
                        }
                    }
                }

                // Virtualized List View
                ListView {
                    id: paneListView
                    visible: paneRoot.viewMode === "list" && paneRoot.entriesList.length > 0
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    clip: true
                    spacing: 2
                    cacheBuffer: 240
                    model: visible ? paneRoot.entriesList : []

                    delegate: Rectangle {
                        id: listRow
                        required property int index
                        required property var modelData
                        readonly property string itemPath: String(modelData.path ?? "")
                        readonly property bool sel: paneRoot.isSelected(itemPath)
                        readonly property bool isCursor: paneRoot.isFocusedPane && listRow.index === paneRoot.focusIdx
                        readonly property var gitBadge: paneRoot.gitBadgesMap?.[itemPath] ?? null
                        readonly property int lz: paneRoot.listZoom
                        width: paneListView.width
                        height: lz === 0 ? 28 : (lz === 2 ? 42 : 34)
                        radius: 9
                        color: listFolderDrop.containsDrag
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                            : (sel
                                ? Appearance.colors.colSecondaryContainer
                                : ((rowHover.containsMouse || listRow.isCursor) ? Qt.alpha(Appearance.colors.colLayer2, 0.75) : "transparent"))
                        border.width: listFolderDrop.containsDrag ? 1.5 : 0
                        border.color: Appearance.colors.colPrimary
                        opacity: paneRoot.isCut(itemPath) ? 0.48 : (modelData.is_hidden ? 0.65 : 1.0)

                        DropArea {
                            id: listFolderDrop
                            anchors.fill: parent
                            enabled: Boolean(listRow.modelData.is_dir)
                            keys: ["alis-files/paths", "text/uri-list"]
                            onEntered: drag => {
                                const paths = root._extractDropPaths(drag);
                                if (paths.length === 0 || paths.includes(listRow.itemPath)) {
                                    drag.accepted = false;
                                    return;
                                }
                                drag.accepted = true;
                                root.fileDragHoverTarget = "move";
                            }
                            onExited: {
                                if (root.fileDragHoverTarget === "move")
                                    root.fileDragHoverTarget = "";
                            }
                            onDropped: drop => {
                                if (root.fileDragHoverTarget === "move")
                                    root.fileDragHoverTarget = "";
                                const paths = root._extractDropPaths(drop);
                                if (paths.length > 0 && !paths.includes(listRow.itemPath)) {
                                    drop.accept(Qt.MoveAction);
                                    paneRoot.pathsDropped(paths, listRow.itemPath);
                                }
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            AlisFileArt {
                                entry: listRow.modelData
                                artSize: listRow.lz === 0 ? 16 : (listRow.lz === 2 ? 22 : 18)
                                kindIcon: paneRoot.iconForEntryFn ? paneRoot.iconForEntryFn(listRow.modelData) : "draft"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: String(listRow.modelData.name ?? "")
                                font.pixelSize: Appearance.font.pixelSize.small
                                elide: Text.ElideMiddle
                                color: listRow.sel ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                            }
                            Rectangle {
                                visible: listRow.gitBadge !== null
                                width: 20; height: 18; radius: 5
                                color: Appearance.colors.colPrimary
                                StyledText {
                                    anchors.centerIn: parent
                                    text: String(listRow.gitBadge?.short ?? "")
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnPrimary
                                }
                            }
                            StyledText {
                                visible: paneRoot.showModCol
                                Layout.preferredWidth: 142
                                text: String(listRow.modelData.modified_label ?? "—")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                visible: paneRoot.showSizeCol
                                Layout.preferredWidth: 86
                                horizontalAlignment: Text.AlignRight
                                text: String(listRow.modelData.size_label ?? "—")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                visible: paneRoot.showKindCol
                                Layout.preferredWidth: 112
                                text: String(listRow.modelData.kind_label ?? "File")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: rowHover
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            preventStealing: _leftPressed
                            property bool _leftPressed: false
                            property bool _dragInitiated: false
                            property bool _suppressNextClick: false
                            property real _pressX: 0
                            property real _pressY: 0
                            onPressed: mouse => {
                                if (mouse.button === Qt.LeftButton) {
                                    _pressX = mouse.x;
                                    _pressY = mouse.y;
                                    _leftPressed = true;
                                    _dragInitiated = false;
                                }
                            }
                            onPositionChanged: mouse => {
                                if (!_leftPressed)
                                    return;
                                if (!_dragInitiated) {
                                    if (Math.hypot(mouse.x - _pressX, mouse.y - _pressY) >= 8) {
                                        _dragInitiated = true;
                                        paneRoot.dragStarted(listRow.modelData, listRow, mouse.x, mouse.y);
                                    }
                                } else {
                                    paneRoot.dragMoved(listRow, mouse.x, mouse.y);
                                }
                            }
                            onReleased: mouse => {
                                if (mouse.button === Qt.LeftButton) {
                                    if (_dragInitiated) {
                                        _suppressNextClick = true;
                                        paneRoot.dragEnded();
                                    }
                                    _leftPressed = false;
                                    _dragInitiated = false;
                                }
                            }
                            onCanceled: {
                                if (_dragInitiated)
                                    paneRoot.dragCanceled();
                                _leftPressed = false;
                                _dragInitiated = false;
                            }
                            onClicked: mouse => {
                                if (_suppressNextClick) {
                                    _suppressNextClick = false;
                                    return;
                                }
                                paneRoot.paneFocused();
                                if (mouse.button === Qt.RightButton)
                                    paneRoot.contextRequested(listRow.modelData, listRow, mouse.x, mouse.y);
                                else
                                    paneRoot.selectionRequested(listRow.index, Boolean(mouse.modifiers & Qt.ControlModifier), Boolean(mouse.modifiers & Qt.ShiftModifier));
                            }
                            onDoubleClicked: paneRoot.itemActivated(listRow.modelData)
                        }
                    }
                }

                // Empty Folder / Loading Placeholder (hidden during cold/active directory load)
                ColumnLayout {
                    visible: paneRoot.entriesList.length === 0 && (!paneRoot.loadingDir || paneRoot.errorMessage.length > 0)
                    anchors.centerIn: parent
                    spacing: 8
                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: paneRoot.errorMessage.length > 0 ? "error" : "folder_open"
                        iconSize: 42
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: paneRoot.errorMessage.length > 0
                            ? paneRoot.errorMessage
                            : ((paneRoot.filterText.length > 0 || paneRoot.filterPredicateActive) ? Translation.tr("No matching items") : Translation.tr("This folder is empty"))
                        color: Appearance.colors.colSubtext
                    }
                }

                // Background click + Rubber-band (marquee) drag handler stacked above
                // Flickables so empty-space drags are never stolen; passes clicks on
                // actual items straight through to delegates underneath.
                MouseArea {
                    id: bgMouse
                    anchors.fill: parent
                    z: 5
                    hoverEnabled: false
                    propagateComposedEvents: true
                    preventStealing: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property bool marqueeDragging: false
                    property bool _suppressNextClick: false
                    property real startX: 0
                    property real startY: 0
                    property real curX: 0
                    property real curY: 0
                    function _pointHitsItem(mx: real, my: real): bool {
                        if (paneGridView.visible) {
                            const pt = bgMouse.mapToItem(paneGridView.contentItem, mx, my);
                            if (paneGridView.indexAt(pt.x, pt.y) >= 0)
                                return true;
                        } else if (paneListView.visible) {
                            const pt = bgMouse.mapToItem(paneListView.contentItem, mx, my);
                            if (paneListView.indexAt(pt.x, pt.y) >= 0)
                                return true;
                        }
                        return false;
                    }
                    onPressed: mouse => {
                        if (_pointHitsItem(mouse.x, mouse.y)) {
                            mouse.accepted = false;
                            return;
                        }
                        paneRoot.paneFocused();
                        _suppressNextClick = false;
                        if (mouse.button === Qt.LeftButton) {
                            startX = mouse.x;
                            startY = mouse.y;
                            curX = mouse.x;
                            curY = mouse.y;
                            marqueeDragging = false;
                        }
                    }
                    onPositionChanged: mouse => {
                        if (!(mouse.buttons & Qt.LeftButton))
                            return;
                        if (!paneRoot.multiSelectAllowed)
                            return;
                        curX = Math.max(0, Math.min(width, mouse.x));
                        curY = Math.max(0, Math.min(height, mouse.y));
                        if (!marqueeDragging && Math.hypot(curX - startX, curY - startY) >= 8)
                            marqueeDragging = true;
                        if (marqueeDragging) {
                            const rx = Math.min(startX, curX);
                            const ry = Math.min(startY, curY);
                            paneViewport.selectInRubberBand(rx, ry, Math.abs(curX - startX), Math.abs(curY - startY));
                        }
                    }
                    onReleased: mouse => {
                        if (mouse.button === Qt.LeftButton && marqueeDragging) {
                            _suppressNextClick = true;
                            marqueeDragging = false;
                        }
                    }
                    onCanceled: {
                        marqueeDragging = false;
                        _suppressNextClick = false;
                    }
                    onDoubleClicked: mouse => {
                        mouse.accepted = false;
                    }
                    onClicked: mouse => {
                        if (_suppressNextClick) {
                            _suppressNextClick = false;
                            return;
                        }
                        paneRoot.paneFocused();
                        if (mouse.button === Qt.RightButton)
                            paneRoot.contextRequested(null, bgMouse, mouse.x, mouse.y);
                        else if (!marqueeDragging)
                            paneRoot.clearSelectionRequested();
                    }
                }

                // Rubber-band (marquee) visual selection box
                Rectangle {
                    visible: bgMouse.marqueeDragging
                    z: 30
                    x: Math.min(bgMouse.startX, bgMouse.curX)
                    y: Math.min(bgMouse.startY, bgMouse.curY)
                    width: Math.abs(bgMouse.curX - bgMouse.startX)
                    height: Math.abs(bgMouse.curY - bgMouse.startY)
                    radius: 4
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                    border.width: 1
                    border.color: Appearance.colors.colPrimary
                }
            }
        }
    }

    readonly property real paneExpansionScale: {
        const leftOpen = root.files?.railOpen ?? true;
        const rightOpen = root.files?.inspectorOpen ?? false;
        const left = Math.max(156, Math.min(460, root.files?.railWidth ?? 228));
        const right = Math.max(200, Math.min(560, root.files?.inspectorWidth ?? 296));
        const minimum = (leftOpen ? 156 : 0) + (rightOpen ? 200 : 0);
        const expansion = (leftOpen ? left - 156 : 0) + (rightOpen ? right - 200 : 0);
        const available = Math.max(minimum, root.width - 360);
        return expansion > 0 ? Math.max(0, Math.min(1, (available - minimum) / expansion)) : 1;
    }
    readonly property int railTargetWidth: Math.round(156 + (Math.max(156, Math.min(460, root.files?.railWidth ?? 228)) - 156) * root.paneExpansionScale)
    readonly property int inspectorTargetWidth: Math.round(200 + (Math.max(200, Math.min(560, root.files?.inspectorWidth ?? 296)) - 200) * root.paneExpansionScale)

    readonly property bool activeIsSecondary: root.files?.activeIsSecondary ?? false
    onActiveIsSecondaryChanged: root.markMode = false
    readonly property string activePath: String(root.files?.activePath ?? "")
    onActivePathChanged: {
        root.markMode = false;
        root.focusIndex = -1;
    }
    readonly property var entries: root.files?.activeEntries ?? []
    readonly property var selectedPaths: root.files?.activeSelectedPaths ?? []
    readonly property var cursorEntry: (root.focusIndex >= 0 && root.focusIndex < root.entries.length)
        ? root.entries[root.focusIndex]
        : null
    readonly property var activeEntry: {
        if (root.selectedPaths.length === 1) {
            const target = root.selectedPaths[0];
            for (const e of root.entries) {
                if (String(e.path) === target)
                    return e;
            }
        } else if (root.selectedPaths.length === 0) {
            return root.cursorEntry;
        }
        return null;
    }

    function actionPaths(): var {
        if (root.selectedPaths.length > 0)
            return root.selectedPaths;
        return root.cursorEntry ? [String(root.cursorEntry.path)] : [];
    }

    function ensureActiveIndexVisible(idx: int): void {
        (root.activeIsSecondary ? secondaryPane : primaryPane).ensureIndexVisible(idx);
    }

    readonly property var inspectEntry: root.activeEntry ?? (root.selectedPaths.length === 0 ? (root.files?.activeDirEntry ?? null) : null)
    readonly property string inspectPath: root.selectedPaths.length <= 1 && root.inspectEntry ? String(root.inspectEntry.path ?? "") : ""
    readonly property var liveProps: (root.files && root.inspectPath.length > 0 && root.files.propsTargetPath === root.inspectPath) ? root.files.propsData : null

    onInspectPathChanged: propsLoadTimer.restart()
    onActiveEntryChanged: {
        if (root.files?.inspectorOpen ?? false)
            propsLoadTimer.restart();
    }
    onActivePropsTabChanged: {
        if ((root.files?.inspectorOpen ?? false) && root.activePropsTab !== "companion")
            propsLoadTimer.restart();
    }

    function refreshInspectorProperties(): void {
        if (!root.files || !(root.files.inspectorOpen ?? false)) {
            if (root.files)
                root.files.clearInspectorPreview();
            return;
        }
        root.openWithPickerOpen = false;
        root.verifyHashInput = "";
        if (root.activePropsTab !== "companion" && root.selectedPaths.length <= 1 && root.activeEntry)
            root.files.loadInspectorPreview(root.activeEntry);
        else
            root.files.clearInspectorPreview();
        if (root.inspectPath.length === 0) {
            root.files.loadProperties("", "");
            return;
        }
        const gb = root.files.activeGitBadges?.[root.inspectPath] ?? null;
        root.files.loadProperties(root.inspectPath, String(gb?.desc ?? ""));
    }

    function openPropertiesForSelection(): void {
        if (!root.files) return;
        root.contextMenuOpen = false;
        root.activePropsTab = "general";
        if (!(root.files.inspectorOpen ?? false))
            root.files.setInspectorOpen(true);
        root.refreshInspectorProperties();
        root.focusPrimarySurface();
    }

    function isSelected(path: string): bool {
        return root.selectedPaths.includes(path);
    }

    function isCut(path: string): bool {
        return root.files?.clipboardOp === "cut"
            && (root.files?.clipboardPaths ?? []).includes(path);
    }

    function setActiveSelectedPaths(paths: var): void {
        if (root.files)
            root.files.setPaneSelectedPaths(root.activeIsSecondary, paths);
    }

    function selectPaneIndex(isSecondary: bool, idx: int, toggle: bool, range: bool): void {
        if (!root.files)
            return;
        if (root.files.activeIsSecondary !== isSecondary)
            root.files.setActivePane(isSecondary);
        root.selectIndex(idx, toggle, range);
    }

    function selectIndex(idx: int, toggle: bool, range: bool): void {
        if (!root.files || root.entries.length === 0)
            return;
        if (root.portalActive && !root.portalAllowsMultiple) {
            toggle = false;
            range = false;
        }
        const clamped = Math.max(0, Math.min(root.entries.length - 1, idx));
        const item = root.entries[clamped];
        if (!item) return;
        const p = String(item.path);
        if (range && root.focusIndex >= 0 && root.focusIndex < root.entries.length) {
            root.markMode = false;
            const lo = Math.min(root.focusIndex, clamped);
            const hi = Math.max(root.focusIndex, clamped);
            const next = [];
            for (let i = lo; i <= hi; ++i)
                next.push(String(root.entries[i].path));
            root.setActiveSelectedPaths(next);
        } else if (toggle) {
            const cur = root.selectedPaths.slice();
            const existing = cur.indexOf(p);
            if (existing >= 0) cur.splice(existing, 1);
            else cur.push(p);
            root.setActiveSelectedPaths(cur);
            root.markMode = cur.length > 0;
        } else {
            root.markMode = false;
            root.setActiveSelectedPaths([p]);
        }
        if (root.portalActive && root.portalKind === "save_file" && !Boolean(item.is_dir))
            root.files.portalSaveName = String(item.name ?? "");
        root.focusIndex = clamped;
        root.ensureActiveIndexVisible(clamped);
    }

    function toggleSelectAndAdvance(): void {
        if (!root.files || root.entries.length === 0)
            return;
        const curIdx = (root.focusIndex >= 0 && root.focusIndex < root.entries.length) ? root.focusIndex : 0;
        if (root.portalActive && !root.portalAllowsMultiple) {
            root.selectIndex(curIdx, false, false);
            return;
        }
        const item = root.entries[curIdx];
        if (!item) return;
        const p = String(item.path);
        const cur = root.selectedPaths.slice();
        const existing = cur.indexOf(p);
        const implicitCursorOnly = !root.markMode && existing >= 0 && cur.length === 1;
        if (!implicitCursorOnly) {
            if (existing >= 0) cur.splice(existing, 1);
            else cur.push(p);
        }
        root.setActiveSelectedPaths(cur);
        root.markMode = cur.length > 0;
        const nextIdx = Math.min(root.entries.length - 1, curIdx + 1);
        root.focusIndex = nextIdx;
        root.ensureActiveIndexVisible(nextIdx);
    }

    function moveCursor(delta: int): void {
        if (!root.files || root.entries.length === 0)
            return;
        const curIdx = root.focusIndex >= 0 ? root.focusIndex : (delta > 0 ? -1 : 1);
        const nextIdx = Math.max(0, Math.min(root.entries.length - 1, curIdx + delta));
        if (root.markMode) {
            root.focusIndex = nextIdx;
            root.ensureActiveIndexVisible(nextIdx);
        } else {
            root.selectIndex(nextIdx, false, false);
        }
    }

    function jumpCursor(idx: int): void {
        if (!root.files || root.entries.length === 0)
            return;
        const clamped = Math.max(0, Math.min(root.entries.length - 1, idx));
        if (root.markMode) {
            root.focusIndex = clamped;
            root.ensureActiveIndexVisible(clamped);
        } else {
            root.selectIndex(clamped, false, false);
        }
    }

    function gotoPreset(kind: string): void {
        if (!root.files)
            return;
        const home = String(root.files.homePath || "/");
        const cfg = String(root.files.configHomePath || (home + "/.config"));
        const trash = String(root.files.trashPath || (home + "/.local/share/Trash/files"));
        let dest = "";
        if (kind === "home") dest = home;
        else if (kind === "config") dest = cfg;
        else if (kind === "downloads") dest = home + "/Downloads";
        else if (kind === "documents") dest = home + "/Documents";
        else if (kind === "desktop") dest = home + "/Desktop";
        else if (kind === "pictures") dest = home + "/Pictures";
        else if (kind === "videos") dest = home + "/Videos";
        else if (kind === "music") dest = home + "/Music";
        else if (kind === "trash") dest = trash;
        else if (kind === "root") dest = "/";
        if (dest.length === 0)
            return;
        if (root.focusedRegion === "rail" || root.focusedRegion === "preview" || root.focusedRegion === "properties")
            root.focusRegion(root.activeIsSecondary ? "secondary" : "primary");
        root.files.navigate(dest);
    }

    function entryIsExecutable(entry): bool {
        if (!entry || Boolean(entry.is_dir) || Boolean(entry.is_broken_symlink) || (root.files?.activeIsTrash ?? false))
            return false;
        const p = String(entry.path ?? "");
        if (root.liveProps && p.length > 0 && String(root.liveProps.path ?? "") === p)
            return Boolean(root.liveProps.is_executable);
        return Boolean(entry.is_executable);
    }

    function confirmPortalSelection(): void {
        if (!root.files || !root.portalActive || root.activePath.length === 0)
            return;
        const kind = root.portalKind;
        if (kind === "open_file") {
            if (root.portalDirectoryMode) {
                const dirs = root._selectedPortalEntries(true);
                if (dirs.length > 0)
                    root.files.submitPortalSelection(root.portalAllowsMultiple ? dirs.map(e => String(e.path)) : [String(dirs[0].path)]);
                else
                    root.files.submitPortalSelection([root.activePath]);
                return;
            }
            const fs = root._selectedPortalEntries(false);
            if (fs.length > 0) {
                root.files.submitPortalSelection(root.portalAllowsMultiple ? fs.map(e => String(e.path)) : [String(fs[0].path)]);
                return;
            }
            const dirs = root._selectedPortalEntries(true);
            if (dirs.length === 1)
                root.files.navigate(String(dirs[0].path));
            return;
        }
        if (kind === "save_file") {
            const name = String(root.files.portalSaveName ?? "");
            if (name.trim().length === 0 || name === "." || name === ".."
                    || name.indexOf("/") >= 0 || name.indexOf("\0") >= 0
                    || name.indexOf("\r") >= 0 || name.indexOf("\n") >= 0
                    || name.length > 255) {
                root.files.showToast(Translation.tr("Enter a valid file name without '/'"), false, true);
                return;
            }
            const curDir = root.activePath;
            root.files.checkPortalSavePaths(curDir, [name], true, (data, err) => {
                if (!root.portalActive || root.activePath !== curDir)
                    return;
                if (err || !data) {
                    root.files.showToast(String(err || Translation.tr("Failed to verify destination path")), false, true);
                    return;
                }
                const targets = root._asArray(data.targets);
                if (targets.length === 0)
                    return;
                if (Boolean(data.is_dir)) {
                    root.files.navigate(String(targets[0]));
                    return;
                }
                const existing = root._asArray(data.existing);
                if (existing.length > 0) {
                    root.portalOverwriteTargets = targets;
                    root.portalOverwriteMessage = Translation.tr("“%1” already exists in this folder. Replace it?").arg(name);
                    root.beginPrompt("confirmPortalOverwrite", "", "");
                } else {
                    root.files.submitPortalSelection(targets);
                }
            });
            return;
        }
        if (kind === "save_files") {
            const names = root._asArray(root.portalRequest?.save_files);
            if (names.length === 0)
                return;
            const origActivePath = root.activePath;
            const dirs = root._selectedPortalEntries(true);
            const curDir = dirs.length === 1 ? String(dirs[0].path) : origActivePath;
            root.files.checkPortalSavePaths(curDir, names, false, (data, err) => {
                if (!root.portalActive || root.activePath !== origActivePath)
                    return;
                if (err || !data) {
                    root.files.showToast(String(err || Translation.tr("Failed to verify destination paths")), false, true);
                    return;
                }
                const targets = root._asArray(data.targets);
                const existing = root._asArray(data.existing);
                if (existing.length > 0) {
                    root.portalOverwriteTargets = targets;
                    root.portalOverwriteMessage = existing.length === 1
                        ? Translation.tr("“%1” already exists in this folder. Replace it?").arg(String(existing[0]))
                        : Translation.tr("%1 files already exist in this folder. Replace them?").arg(existing.length);
                    root.beginPrompt("confirmPortalOverwrite", "", "");
                } else {
                    root.files.submitPortalSelection(targets);
                }
            });
        }
    }

    function activateItem(entry): void {
        if (!entry || !root.files) return;
        if (entry.is_broken_symlink) {
            root.files.showToast("Broken symbolic link: " + entry.name, false);
            return;
        }
        if (entry.is_dir) {
            root.files.navigate(String(entry.path));
            return;
        }
        if (root.portalActive) {
            if (root.portalKind === "open_file" && !root.portalDirectoryMode) {
                if (!root.isSelected(String(entry.path)))
                    root.setActiveSelectedPaths([String(entry.path)]);
                root.confirmPortalSelection();
            } else if (root.portalKind === "save_file") {
                root.files.portalSaveName = String(entry.name ?? "");
                root.confirmPortalSelection();
            } else if (root.portalKind === "save_files") {
                root.confirmPortalSelection();
            }
            return;
        }
        if (root.entryIsExecutable(entry))
            root.files.executeFile(String(entry.path));
        else
            root.files.openExternal(String(entry.path));
    }

    function openContextFor(entry, sceneX: real, sceneY: real): void {
        if (!root.files || root.portalActive) return;
        root.driveMenuOpen = false;
        root.portalFilterMenuOpen = false;
        if (entry && !root.isSelected(String(entry.path))) {
            root.setActiveSelectedPaths([String(entry.path)]);
        }
        root.contextEntry = entry;
        root.contextFolderHasAudio = false;
        if (entry && Boolean(entry.is_dir) && AlisIntergration.localMusicEnabled) {
            const targetPath = String(entry.path ?? "");
            root.files.checkFolderAudio(targetPath, hasAudio => {
                if (root.contextEntry && String(root.contextEntry.path ?? "") === targetPath)
                    root.contextFolderHasAudio = Boolean(hasAudio);
            });
        }
        root.contextMenuX = Math.max(8, Math.min(root.width - 244, sceneX));
        root.contextMenuY = Math.max(8, Math.min(root.height - 320, sceneY));
        root.contextMenuOpen = true;
    }

    function openDriveMenu(driveObj, sceneX: real, sceneY: real): void {
        if (!root.files || !driveObj || !driveObj.block_device)
            return;
        root.contextMenuOpen = false;
        root.sortMenuOpen = false;
        root.portalFilterMenuOpen = false;
        root.driveMenuTarget = driveObj;
        root.driveMenuX = Math.max(8, Math.min(root.width - 252, sceneX));
        root.driveMenuY = Math.max(8, Math.min(root.height - 270, sceneY));
        root.driveMenuOpen = true;
    }

    function beginPrompt(mode: string, targetPath: string, initialText: string): void {
        root.contextMenuOpen = false;
        root.sortMenuOpen = false;
        root.driveMenuOpen = false;
        root.portalFilterMenuOpen = false;
        root.compressPassword = "";
        root.promptMode = mode;
        root.promptTargetPath = targetPath;
        root.promptInputText = initialText;
        Qt.callLater(() => {
            if (root._destroyed)
                return;
            const pf = promptModalLoader.item?.promptField ?? null;
            if (pf && pf.visible) {
                pf.forceActiveFocus();
                if (mode === "rename") {
                    const dot = initialText.lastIndexOf(".");
                    if (dot > 0 && !(root.activeEntry?.is_dir ?? false))
                        pf.select(0, dot);
                    else
                        pf.selectAll();
                } else {
                    pf.selectAll();
                }
            }
        });
    }

    function submitPrompt(): void {
        if (!root.files) return;
        const mode = root.promptMode;
        const rawVal = String(root.promptInputText ?? "");
        const val = rawVal.trim();
        const target = root.promptTargetPath;
        const drv = root.promptDriveTarget;
        const compPass = (root.compressFormat === "zip" || root.compressFormat === "7z")
            ? root.compressPassword
            : "";
        root.promptMode = "";
        root.compressPassword = "";
        root.promptInputText = "";
        if (mode === "confirmDelete") {
            root.files.deletePaths(root.actionPaths());
        } else if (mode === "confirmEmptyTrash") {
            root.files.emptyTrash();
        } else if (mode === "confirmRepairDrive" && drv) {
            root.promptDriveTarget = null;
            root.files.repairDrive(
                String(drv.block_device ?? ""),
                String(drv.name ?? ""),
                String(drv.mount_point ?? ""),
                String(drv.uuid ?? ""),
                String(drv.fs_type ?? "")
            );
        } else if (mode === "confirmCheckDrive" && drv) {
            root.promptDriveTarget = null;
            root.files.checkDrive(
                String(drv.block_device ?? ""),
                String(drv.name ?? ""),
                String(drv.mount_point ?? ""),
                String(drv.uuid ?? ""),
                String(drv.fs_type ?? "")
            );
        } else if (mode === "mkdir" && val.length > 0) {
            root.files.createFolder(val);
        } else if (mode === "mkfile" && val.length > 0) {
            root.files.createFile(val);
        } else if (mode === "create" && val.length > 0) {
            root.files.createEntry(val);
        } else if (mode === "rename" && val.length > 0 && target.length > 0) {
            root.files.renamePath(target, val);
        } else if (mode === "compress" && val.length > 0) {
            root.files.compressPaths(root.actionPaths(), val, root.compressFormat, compPass);
        } else if (mode === "symlink" && val.length > 0 && target.length > 0) {
            root.files.createSymlink(target, val);
        } else if (mode === "connectServer" && val.length > 0) {
            root.files.connectServer(val);
        } else if (mode === "extractPassword") {
            if (rawVal.length > 0 && target.length > 0)
                root.files.extractArchive(target, Boolean(root.files.passwordPromptIntoSubfolder), rawVal);
            else
                root.files.cancelPasswordPrompt();
        } else if (mode === "confirmPortalOverwrite") {
            const targets = root._asArray(root.portalOverwriteTargets);
            root.portalOverwriteTargets = [];
            root.portalOverwriteMessage = "";
            if (targets.length > 0)
                root.files.submitPortalSelection(targets);
            return;
        }
        root.focusPrimarySurface();
    }

    function activeGridColumns(): int {
        const p = root.activeIsSecondary ? secondaryPane : primaryPane;
        return Math.max(1, Number(p?.gridColumns ?? 1));
    }

    function handleInternalDrop(drop, destDir: string, isTrash = false): void {
        if (!root.files)
            return;
        const paths = root._extractDropPaths(drop);
        const dest = String(destDir ?? "").trim();
        if (paths.length === 0 || dest.length === 0)
            return;
        if (isTrash || dest === String(root.files.trashPath ?? "")) {
            root.files.trashPaths(paths);
        } else {
            root.files.transferPaths(paths, dest, true, false);
        }
    }

    function openCommandPalette(): void {
        root.contextMenuOpen = false;
        root.sortMenuOpen = false;
        root.driveMenuOpen = false;
        root.portalFilterMenuOpen = false;
        root.paletteQuery = "";
        root.paletteIndex = 0;
        root.paletteOpen = true;
        Qt.callLater(() => { if (!root._destroyed) paletteModalLoader.item?.paletteSearchField?.forceActiveFocus(); });
    }

    function buildPaletteItems(): var {
        const items = [];
        const q = root.paletteQuery.trim().toLowerCase();
        const add = (kind, icon, title, subtitle, fn) => {
            if (q.length > 0 && !title.toLowerCase().includes(q) && !subtitle.toLowerCase().includes(q))
                return;
            items.push({ kind: kind, icon: icon, title: title, subtitle: subtitle, run: fn });
        };

        for (const pl of (root.files?.places ?? [])) {
            const p = String(pl?.path ?? "");
            if (p.length > 0)
                add("place", String(pl.icon ?? "folder"), String(pl.label ?? p), p, () => root.files.navigate(p));
        }
        for (const bm of (root.files?.bookmarks ?? [])) {
            const p = String(bm?.path ?? "");
            if (p.length > 0)
                add("bookmark", "star", String(bm.name ?? p), p, () => root.files.navigate(p));
        }
        for (const d of (root.files?.drives ?? [])) {
            const mp = String(d?.mount_point ?? "");
            if (mp.length > 0 && Boolean(d?.is_mounted))
                add("drive", String(d.icon ?? "hard_drive"), String(d.name ?? mp), mp, () => root.files.navigate(mp));
        }
        for (const rec of (root.files?.recentFolders ?? [])) {
            const p = String(rec ?? "");
            if (p.length > 0 && p !== root.activePath)
                add("recent", "history", p.split("/").filter(Boolean).pop() || p, p, () => root.files.navigate(p));
        }
        for (const ent of (root.entries ?? [])) {
            if (ent && ent.is_dir) {
                const p = String(ent.path ?? "");
                add("folder", "folder", String(ent.name ?? p), p, () => root.files.navigate(p));
            }
        }
        add("cmd", "pie_chart", Translation.tr("Analyze Disk Space"), root.activePath, () => root.openDiskUsageModal(root.activePath));
        add("cmd", "file_copy", Translation.tr("Find Duplicate Files…"), root.activePath, () => root.openDupFinderModal(root.activePath));
        add("cmd", "drive_file_rename_outline", Translation.tr("Bulk Rename Selected…"), Translation.tr("Find/replace, regex, numbering, case"), () => {
            const ps = root.actionPaths();
            if (ps.length > 0) root.openBulkRename(ps);
            else if (root.files) root.files.showToast(Translation.tr("Select item(s) to bulk rename"), false);
        });
        add("cmd", "content_paste_go", Translation.tr("Paste Clipboard as File"), Translation.tr("Save clipboard image or text (Ctrl+Shift+V)"), () => root.files.pasteClipboardAsFile());
        add("cmd", "push_pin", Translation.tr("Pin Selected to Desktop"), Translation.tr("Create Alis desktop shortcut(s)"), () => {
            const ps = root.actionPaths();
            if (ps.length > 0) root.files.pinToDesktop(ps);
            else if (root.files) root.files.showToast(Translation.tr("Select item(s) to pin to Desktop"), false);
        });
        add("cmd", "history", Translation.tr("Reopen Closed Tab (Ctrl+Shift+T)"), Translation.tr("Restore recently closed folder tab"), () => root.files.reopenClosedTab());
        add("cmd", "vertical_split", Translation.tr("Toggle Split View (F3)"), Translation.tr("Side-by-side dual panes"), () => root.files.toggleSplitView());
        add("cmd", "right_panel_open", Translation.tr("Toggle Inspector (Ctrl+I)"), Translation.tr("Preview & live properties"), () => root.files.toggleInspector());
        add("cmd", "visibility", Translation.tr("Toggle Hidden Files (Ctrl+H)"), Translation.tr("Show or hide dotfiles"), () => root.files.toggleHidden());
        add("cmd", "terminal", Translation.tr("Open Terminal Here"), root.activePath, () => root.files.runAlisAction("terminal", [root.activePath]));
        add("cmd", "grid_view", Translation.tr("Grid View (Ctrl+1)"), Translation.tr("Icon & thumbnail grid"), () => root.files.setViewMode("grid"));
        add("cmd", "view_list", Translation.tr("List View (Ctrl+2)"), Translation.tr("Detailed sortable list"), () => root.files.setViewMode("list"));
        add("cmd", "photo_library", Translation.tr("Gallery View (Ctrl+3)"), Translation.tr("Full-bleed media gallery"), () => root.files.setViewMode("gallery"));

        return items.slice(0, 40);
    }

    function openBulkRename(paths: var): void {
        const arr = Array.isArray(paths) ? paths.slice() : root.actionPaths();
        if (arr.length === 0)
            return;
        root.contextMenuOpen = false;
        root.bulkRenamePaths = arr;
        root.brFind = "";
        root.brReplace = "";
        root.brRegex = false;
        root.brPrefix = "";
        root.brSuffix = "";
        root.brNumbering = false;
        root.brNumStart = 1;
        root.brNumPad = 2;
        root.brCase = "none";
        root.brPreviewItems = [];
        root.brConflictCount = 0;
        root.brError = "";
        root.bulkRenameOpen = true;
        root.refreshBulkRenamePreview();
    }

    function currentBulkRenameRule(): var {
        return {
            find: root.brFind,
            replace: root.brReplace,
            use_regex: root.brRegex,
            prefix: root.brPrefix,
            suffix: root.brSuffix,
            add_numbering: root.brNumbering,
            number_start: root.brNumStart,
            number_step: 1,
            number_pad: root.brNumPad,
            number_at_start: false,
            preserve_extension: true,
            case_transform: root.brCase
        };
    }

    function refreshBulkRenamePreview(): void {
        if (!root.files || !root.bulkRenameOpen || root.bulkRenamePaths.length === 0)
            return;
        root.files.previewBulkRename(root.bulkRenamePaths, root.currentBulkRenameRule(), (data, err) => {
            if (err) {
                root.brError = String(err);
                root.brConflictCount = 1;
                return;
            }
            if (data) {
                root.brError = "";
                root.brPreviewItems = Array.isArray(data.items) ? data.items : [];
                root.brConflictCount = Number(data.conflict_count ?? 0);
            }
        });
    }

    function applyBulkRenameModal(): void {
        if (!root.files || root.bulkRenamePaths.length === 0 || root.brConflictCount > 0 || root.brError.length > 0)
            return;
        root.files.applyBulkRename(root.bulkRenamePaths, root.currentBulkRenameRule(), (_data, err) => {
            if (!err) {
                root.bulkRenameOpen = false;
                root.focusPrimarySurface();
            }
        });
    }

    function openDiskUsageModal(path = ""): void {
        if (!root.files)
            return;
        root.contextMenuOpen = false;
        root.diskUsageOpen = true;
        root.files.analyzeDiskUsage(String(path ?? "").trim() || root.activePath);
    }

    function openDupFinderModal(path = ""): void {
        if (!root.files)
            return;
        root.contextMenuOpen = false;
        root.dupFinderOpen = true;
        root.files.findDuplicates(String(path ?? "").trim() || root.activePath);
    }

    function openWithForEntry(entry): void {
        if (!root.files || !entry)
            return;
        root.contextMenuOpen = false;
        root.openWithModalPath = String(entry.path ?? "");
        root.openWithModalName = String(entry.name ?? "");
        root.openWithModalOpen = true;
        root.files.loadOpenWithApps(root.openWithModalPath);
    }

    function handleTypeAheadChar(ch: string): bool {
        if (!root.files || root.entries.length === 0)
            return false;
        const nextBuf = (root.typeAheadBuffer + ch).toLowerCase();
        root.typeAheadBuffer = nextBuf;
        typeAheadTimer.restart();
        const start = Math.max(0, root.focusIndex);
        let found = -1;
        for (let step = 0; step < root.entries.length; ++step) {
            const idx = (start + step) % root.entries.length;
            const nm = String(root.entries[idx]?.name ?? "").toLowerCase();
            if (nm.startsWith(nextBuf)) {
                found = idx;
                break;
            }
        }
        if (found < 0) {
            for (let i = 0; i < root.entries.length; ++i) {
                if (String(root.entries[i]?.name ?? "").toLowerCase().includes(nextBuf)) {
                    found = i;
                    break;
                }
            }
        }
        if (found >= 0) {
            root.selectIndex(found, false, false);
            return true;
        }
        return false;
    }

    function iconForEntry(entry): string {
        if (!entry) return "draft";
        if (entry.is_broken_symlink) return "link_off";
        if (entry.is_dir) {
            const n = String(entry.name ?? "");
            if (n === "Downloads") return "download";
            if (n === "Documents") return "description";
            if (n === "Pictures") return "photo_library";
            if (n === "Music") return "library_music";
            if (n === "Videos") return "video_library";
            return "folder";
        }
        const k = String(entry.kind ?? "");
        if (k === "Image") return "image";
        if (k === "Audio") return "audio_file";
        if (k === "Video") return "movie";
        if (k === "Pdf") return "picture_as_pdf";
        if (k === "Archive") return "folder_zip";
        if (k === "Markdown" || k === "Document") return "article";
        if (k === "Code") return "code";
        if (k === "Executable") return "terminal";
        return "draft";
    }

    function breadcrumbSegments(): var {
        const cur = root.activePath;
        const home = String(root.files?.homePath ?? "");
        const trash = String(root.files?.trashPath ?? "");
        if (cur === trash)
            return [{ label: "Trash", path: trash }];
        const segs = [];
        if (home.length > 0 && (cur === home || cur.startsWith(home + "/"))) {
            segs.push({ label: "Home", path: home });
            const rel = cur.slice(home.length).split("/").filter(Boolean);
            let acc = home;
            for (const part of rel) {
                acc += "/" + part;
                segs.push({ label: part, path: acc });
            }
            return segs;
        }
        segs.push({ label: "Computer", path: "/" });
        let acc = "";
        for (const part of cur.split("/").filter(Boolean)) {
            acc += "/" + part;
            segs.push({ label: part, path: acc });
        }
        return segs;
    }

    function focusPrimarySurface(): void {
        const pf = promptModalLoader.item?.promptField ?? null;
        if (root.promptMode.length > 0 && pf && pf.visible) {
            pf.forceActiveFocus();
        } else if (root.pathEditActive && pathField.visible) {
            pathField.forceActiveFocus();
        } else if (root.filterBarOpen && filterField.visible) {
            filterField.forceActiveFocus();
        } else {
            if (pf) pf.focus = false;
            pathField.focus = false;
            filterField.focus = false;
            const vhf = inspectorPanel.item?.verifyHashField ?? null;
            if (vhf) vhf.focus = false;
            const qlTxt = quickLookLoader.item?.quickLookTextArea ?? null;
            if (qlTxt) qlTxt.focus = false;
            surfaceKeyTarget.forceActiveFocus();
        }
    }

    function focusRegion(region: string): void {
        if (!root.files)
            return;
        let next = region;
        if (next === "rail" && !(root.files.railOpen ?? true))
            next = "primary";
        if (next === "secondary" && !(root.files.splitOpen ?? false))
            next = "primary";
        if ((next === "preview" || next === "properties") && !(root.files.inspectorOpen ?? false))
            next = (root.files.splitOpen && root.files.activeIsSecondary) ? "secondary" : "primary";

        root.focusedRegion = next;
        if (next === "preview" || next === "properties")
            root.lastInspectorRegion = next;
        if (next === "primary")
            root.files.setActivePane(false);
        else if (next === "secondary")
            root.files.setActivePane(true);
        root.focusPrimarySurface();
    }

    function movePaneFocus(dir: string): void {
        if (!root.files)
            return;
        const cur = root.focusedRegion;
        const railOpen = Boolean(root.files.railOpen ?? true);
        const splitOpen = Boolean(root.files.splitOpen ?? false);
        const inspOpen = Boolean(root.files.inspectorOpen ?? false);
        let next = cur;

        if (dir === "left") {
            if (cur === "preview" || cur === "properties")
                next = splitOpen ? "secondary" : "primary";
            else if (cur === "secondary")
                next = "primary";
            else if (cur === "primary" && railOpen)
                next = "rail";
        } else if (dir === "right") {
            if (cur === "rail")
                next = "primary";
            else if (cur === "primary")
                next = splitOpen ? "secondary" : (inspOpen ? root.lastInspectorRegion : cur);
            else if (cur === "secondary" && inspOpen)
                next = root.lastInspectorRegion;
        } else if (dir === "down") {
            if (cur === "preview" && inspOpen)
                next = "properties";
        } else if (dir === "up") {
            if (cur === "properties" && inspOpen)
                next = "preview";
        }
        if (next !== cur)
            root.focusRegion(next);
    }

    function railFlatItems(): var {
        const out = [];
        if (root.placesExpanded) {
            for (const p of (root.files?.places ?? []))
                out.push({ kind: "place", path: String(p.path ?? ""), item: p });
        }
        if (root.bookmarksExpanded) {
            for (const b of (root.files?.bookmarks ?? []))
                out.push({ kind: "bookmark", path: String(b.path ?? ""), item: b });
        }
        if (root.drivesExpanded) {
            for (const d of (root.files?.drives ?? []))
                out.push({ kind: "drive", path: String(d.mount_point ?? ""), item: d });
        }
        return out;
    }

    function stepRailFocus(delta: int): void {
        const items = root.railFlatItems();
        if (items.length === 0)
            return;
        const cur = Math.max(0, Math.min(items.length - 1, root.railFocusIndex));
        root.railFocusIndex = Math.max(0, Math.min(items.length - 1, cur + delta));
    }

    function activateFocusedRailItem(): void {
        const items = root.railFlatItems();
        if (items.length === 0 || !root.files)
            return;
        const idx = Math.max(0, Math.min(items.length - 1, root.railFocusIndex));
        const entry = items[idx];
        if (entry.kind === "drive") {
            const dev = String(entry.item?.block_device ?? "");
            const busyKey = dev.length > 0 ? dev : entry.path;
            if (busyKey.length > 0 && (root.files?.busyDriveDevice ?? "") === busyKey)
                return;
            if (!Boolean(entry.item?.is_mounted)) {
                if (dev.length > 0)
                    root.files.mountDrive(dev);
                root.focusRegion(root.activeIsSecondary ? "secondary" : "primary");
                return;
            }
        }
        if (entry.path.length > 0) {
            root.files.navigate(entry.path);
        }
        root.focusRegion(root.activeIsSecondary ? "secondary" : "primary");
    }

    function cyclePropsTab(delta: int): void {
        const order = ["general", "permissions", "checksums", "details", "companion"];
        const idx = Math.max(0, order.indexOf(root.activePropsTab));
        const next = (idx + delta + order.length) % order.length;
        root.activePropsTab = order[next];
    }

    function _pathToFileUrl(p: string): string {
        const s = String(p ?? "").trim();
        if (!s)
            return "";
        if (s.startsWith("file://"))
            return s;
        return "file://" + s.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function _regularFilePaths(paths, paneEntries = null): var {
        const list = Array.isArray(paths) ? paths : [];
        const entries = Array.isArray(paneEntries) ? paneEntries : root.entries;
        const dirSet = Object.create(null);
        for (const e of entries) {
            if (e && e.is_dir)
                dirSet[String(e.path ?? "")] = true;
        }
        return list.map(p => String(p ?? "").trim()).filter(p => p.length > 0 && !dirSet[p]);
    }

    function _extractDropPaths(drop): var {
        if (!drop)
            return [];
        if (drop.source && Array.isArray(drop.source.dragPaths) && drop.source.dragPaths.length > 0)
            return drop.source.dragPaths.map(p => String(p ?? "").trim()).filter(Boolean);
        if (drop.hasUrls && drop.urls && drop.urls.length > 0) {
            return Array.from(drop.urls, u => {
                let s = String(u ?? "").trim();
                if (s.startsWith("file://")) {
                    try { s = decodeURIComponent(s.slice(7)); } catch (_e) { s = s.slice(7); }
                }
                return s;
            }).filter(Boolean);
        }
        return [];
    }

    function _extractDropFilePaths(drop): var {
        if (!drop)
            return [];
        if (drop.source && Array.isArray(drop.source.dragFilePaths))
            return drop.source.dragFilePaths.map(p => String(p ?? "").trim()).filter(Boolean);
        return root._extractDropPaths(drop);
    }

    function beginOverlayFileDrag(isSecondary: bool, entry, sourceItem: Item, localX: real, localY: real): void {
        if (root.portalActive || !entry || !sourceItem)
            return;
        const clickedPath = String(entry.path ?? "").trim();
        if (!clickedPath)
            return;
        if (root.files) {
            if (root.files.activeIsSecondary !== isSecondary)
                root.files.setActivePane(isSecondary);
            root.focusedRegion = isSecondary ? "secondary" : "primary";
        }
        const curSel = isSecondary ? (root.files?.secondarySelectedPaths ?? []) : (root.files?.selectedPaths ?? []);
        let dragPaths = curSel.includes(clickedPath) ? curSel.slice() : [clickedPath];
        if (!curSel.includes(clickedPath) && root.files)
            root.files.setPaneSelectedPaths(isSecondary, [clickedPath]);
        dragPaths = dragPaths.map(p => String(p ?? "").trim()).filter(Boolean);
        if (dragPaths.length === 0)
            return;
        const paneEntries = isSecondary ? (root.files?.secondaryEntries ?? []) : (root.files?.entries ?? []);
        const filePaths = root._regularFilePaths(dragPaths, paneEntries);
        const pt = sourceItem.mapToItem(root, localX, localY);
        root.fileDragPaths = dragPaths;
        root.fileDragUrls = dragPaths.map(p => root._pathToFileUrl(p)).filter(Boolean);
        root.fileDragFilePaths = filePaths;
        root.fileDragFileUrls = filePaths.map(p => root._pathToFileUrl(p)).filter(Boolean);
        root.fileDragLabel = dragPaths.length === 1
            ? String(entry.name || clickedPath.split("/").pop() || "File")
            : (dragPaths.length + " items");
        root.fileDragIcon = dragPaths.length === 1 ? root.iconForEntry(entry) : "file_copy";
        root.fileDragX = pt.x;
        root.fileDragY = pt.y;
        root.fileDragHoverTarget = "";
        root.fileDragActive = true;
    }

    function updateOverlayFileDrag(sourceItem: Item, localX: real, localY: real): void {
        if (!root.fileDragActive || !sourceItem)
            return;
        const pt = sourceItem.mapToItem(root, localX, localY);
        root.fileDragX = pt.x;
        root.fileDragY = pt.y;
    }

    function finishOverlayFileDrag(): void {
        if (!root.fileDragActive)
            return;
        fileDragProxy.Drag.drop();
        root.cancelOverlayFileDrag();
    }

    function cancelOverlayFileDrag(): void {
        root.fileDragActive = false;
        root.fileDragPaths = [];
        root.fileDragUrls = [];
        root.fileDragFilePaths = [];
        root.fileDragFileUrls = [];
        root.fileDragLabel = "";
        root.fileDragHoverTarget = "";
    }

    function openCompanionAside(attachSelected = false, openPocketAfter = false): void {
        if (!root.files)
            return;
        if (!root.files.inspectorOpen)
            root.files.toggleInspector();
        root.activePropsTab = "companion";
        root.focusedRegion = "properties";
        if (attachSelected) {
            const ps = root.actionPaths();
            if (ps.length > 0 && typeof root.files.attachFilesToCompanionChat === "function")
                root.files.attachFilesToCompanionChat(ps, false);
        }
        Qt.callLater(() => {
            if (root._destroyed)
                return;
            const insp = inspectorPanel.item;
            const loader = insp?.companionAsideLoader ?? null;
            const fallback = insp?.companionFallbackInput ?? null;
            if (openPocketAfter && loader?.item?.cloud && typeof loader.item.cloud.openPocket === "function") {
                loader.item.cloud.openPocket();
                return;
            }
            if (!openPocketAfter && loader?.item?.cloud)
                loader.item.cloud.embeddedPocketOpen = false;
            if (loader?.item && loader.item.inputField)
                loader.item.inputField.forceActiveFocus();
            else if (fallback && fallback.visible)
                fallback.forceActiveFocus();
        });
    }

    function scrollOverlayFlick(flick, deltaPx: real): void {
        if (!flick)
            return;
        const maxY = Math.max(0, flick.contentHeight - flick.height);
        flick.contentY = Math.max(0, Math.min(maxY, flick.contentY + deltaPx));
    }

    function moveFocusedRegion(deltaRows: int, scrollPx: real): void {
        if (root.focusedRegion === "rail") root.stepRailFocus(deltaRows);
        else if (root.focusedRegion === "preview") root.scrollOverlayFlick(inspectorPanel.item?.previewFlick ?? null, scrollPx);
        else if (root.focusedRegion === "properties") root.scrollOverlayFlick(inspectorPanel.item?.propsScroll ?? null, scrollPx);
        else root.moveCursor(deltaRows);
    }

    function handleEscape(): bool {
        if (root.fileDragActive) {
            root.cancelOverlayFileDrag();
            return true;
        }
        if (root.typeAheadBuffer.length > 0) {
            root.typeAheadBuffer = "";
            return true;
        }
        if (root._pendingVimKey.length > 0) {
            root._pendingVimKey = "";
            return true;
        }
        if (root.files?.conflictRequest) {
            root.files.cancelConflictRequest();
            root.focusPrimarySurface();
            return true;
        }
        if (root.paletteOpen) {
            root.paletteOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.bulkRenameOpen) {
            root.bulkRenameOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.diskUsageOpen) {
            if (root.files?.diskUsageBusy)
                root.files.cancelDiskUsage();
            root.diskUsageOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.dupFinderOpen) {
            if (root.files?.dupFinderBusy)
                root.files.cancelDuplicates();
            root.dupFinderOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.files?.ocrResultOpen) {
            root.files.dismissOcrResult();
            root.focusPrimarySurface();
            return true;
        }
        if (root.openWithModalOpen) {
            root.openWithModalOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.files?.quickLookEntry) {
            root.files.closeQuickLook();
            root.focusPrimarySurface();
            return true;
        }
        if (root.openWithPickerOpen) {
            root.openWithPickerOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.promptMode.length > 0) {
            if (root.promptMode === "extractPassword")
                root.files?.cancelPasswordPrompt();
            root.compressPassword = "";
            root.promptInputText = "";
            root.promptMode = "";
            root.focusPrimarySurface();
            return true;
        }
        if (root.contextMenuOpen) {
            root.contextMenuOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.driveMenuOpen) {
            root.driveMenuOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.sortMenuOpen) {
            root.sortMenuOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.portalFilterMenuOpen) {
            root.portalFilterMenuOpen = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.pathEditActive) {
            root.pathEditActive = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.filterBarOpen) {
            root.filterBarOpen = false;
            if (root.files) root.files.setFilter("", false);
            root.focusPrimarySurface();
            return true;
        }
        const vhf = inspectorPanel.item?.verifyHashField ?? null;
        if (vhf && vhf.activeFocus) {
            vhf.focus = false;
            root.focusPrimarySurface();
            return true;
        }
        const asidePane = inspectorPanel.item?.companionAsidePane ?? null;
        if (root.activePropsTab === "companion" && asidePane && asidePane.activeFocus) {
            asidePane.focus = false;
            root.focusPrimarySurface();
            return true;
        }
        if (root.portalActive && root.files) {
            root.files.cancelPortalPicker();
            return true;
        }
        if ((root.selectedPaths.length > 0 || root.markMode) && root.files) {
            root.markMode = false;
            root.setActiveSelectedPaths([]);
            root.focusIndex = -1;
            if (root.files.clipboardOp === "cut") {
                root.files.clipboardPaths = [];
                root.files.clipboardOp = "";
            }
            return true;
        }
        return false;
    }

    function forwardKeyEvent(event): bool {
        if (!event || !root.files)
            return false;
        const key = event.key;
        if (key === Qt.Key_Shift || key === Qt.Key_Control || key === Qt.Key_Alt || key === Qt.Key_Meta)
            return false;
        const mods = event.modifiers ?? Qt.NoModifier;
        const ctrl = Boolean(mods & Qt.ControlModifier);
        const shift = Boolean(mods & Qt.ShiftModifier);
        const alt = Boolean(mods & Qt.AltModifier);

        if (key === Qt.Key_Escape)
            return root.handleEscape();

        const asidePane = inspectorPanel.item?.companionAsidePane ?? null;
        if (ctrl && !alt && key === Qt.Key_K) {
            if (root.portalActive)
                return true;
            root._pendingVimKey = "";
            if (root.activePropsTab === "companion" && asidePane && asidePane.activeFocus && root.files.inspectorOpen) {
                asidePane.focus = false;
                root.focusPrimarySurface();
            } else {
                root.openCompanionAside(false);
            }
            return true;
        }

        if (root.activePropsTab === "companion" && asidePane && asidePane.activeFocus)
            return false;

        if (root.files.quickLookEntry) {
            if (key === Qt.Key_Space) { root.files.closeQuickLook(); return true; }
            if (Boolean(root.files.quickLookIsDoc)) {
                if (key === Qt.Key_PageUp || key === Qt.Key_BracketLeft) { root.files.stepQuickLookPdfPage(-1); return true; }
                if (key === Qt.Key_PageDown || key === Qt.Key_BracketRight) { root.files.stepQuickLookPdfPage(1); return true; }
            }
            if (key === Qt.Key_Left || key === Qt.Key_Up) { root.files.stepQuickLook(-1); return true; }
            if (key === Qt.Key_Right || key === Qt.Key_Down) { root.files.stepQuickLook(1); return true; }
            return false;
        }

        if (root.paletteOpen || root.bulkRenameOpen || root.diskUsageOpen || root.dupFinderOpen || root.openWithModalOpen || Boolean(root.files?.conflictRequest))
            return false;

        const editing = root.pathEditActive
            || root.filterBarOpen
            || root.promptMode.length > 0
            || Boolean(portalBar?.saveNameField?.activeFocus)
            || Boolean(inspectorPanel.item?.verifyHashField?.activeFocus)
            || Boolean(inspectorPanel.item?.companionFallbackInput?.activeFocus);

        if (ctrl && !alt) {
            root._pendingVimKey = "";
            if (key === Qt.Key_P) {
                if (root.portalActive)
                    return true;
                root.openCommandPalette();
                return true;
            }
            if (key === Qt.Key_L) {
                root.pathEditActive = true;
                Qt.callLater(() => { if (!root._destroyed && pathField) { pathField.text = root.activePath; pathField.forceActiveFocus(); pathField.selectAll(); } });
                return true;
            }
            if (key === Qt.Key_F) {
                root.filterBarOpen = true;
                Qt.callLater(() => { if (!root._destroyed && filterField) filterField.forceActiveFocus(); });
                return true;
            }
            if (key === Qt.Key_T && shift) { if (root.portalActive) return true; root.files.reopenClosedTab(); return true; }
            if (key === Qt.Key_T) { if (root.portalActive) return true; root.files.newTab(""); return true; }
            if (key === Qt.Key_W) { if (root.portalActive) return true; root.files.closeTab(root.files.activeTabIndex); return true; }
            if (key === Qt.Key_Backtab) { if (root.portalActive) return true; root.files.prevTab(); return true; }
            if (key === Qt.Key_Tab) { if (root.portalActive) return true; root.files.nextTab(); return true; }
            if (key === Qt.Key_H) { root.files.toggleHidden(); return true; }
            if (key === Qt.Key_1) { root.files.setViewMode("grid"); return true; }
            if (key === Qt.Key_2) { root.files.setViewMode("list"); return true; }
            if (key === Qt.Key_3) { root.files.setViewMode("gallery"); return true; }
            if (key === Qt.Key_I && !editing) { root.files.toggleInspector(); return true; }
            if (!editing) {
                if (key === Qt.Key_C) { if (root.portalActive) return true; const ps = root.actionPaths(); if (ps.length > 0) root.files.copyPaths(ps); return true; }
                if (key === Qt.Key_X) { if (root.portalActive) return true; const ps = root.actionPaths(); if (ps.length > 0) root.files.cutPaths(ps); return true; }
                if (key === Qt.Key_V && shift) { if (root.portalActive) return true; root.files.pasteClipboardAsFile(); return true; }
                if (key === Qt.Key_V) { if (root.portalActive) return true; root.files.paste(); return true; }
                if (key === Qt.Key_Z && !shift) { if (root.portalActive) return true; root.files.undo(); return true; }
                if ((key === Qt.Key_Z && shift) || key === Qt.Key_Y || (key === Qt.Key_R && root.files.vimKeybindings)) { if (root.portalActive) return true; root.files.redo(); return true; }
                if (key === Qt.Key_D && root.files.vimKeybindings) { root.moveFocusedRegion(10, 320); return true; }
                if (key === Qt.Key_U && root.files.vimKeybindings) { root.moveFocusedRegion(-10, -320); return true; }
                if (key === Qt.Key_A) {
                    if (root.portalActive) {
                        if (!root.portalAllowsMultiple)
                            return true;
                        root.setActiveSelectedPaths(
                            root.entries
                                .filter(e => root.portalDirectoryMode ? Boolean(e.is_dir) : !Boolean(e.is_dir))
                                .map(e => String(e.path))
                        );
                        return true;
                    }
                    root.setActiveSelectedPaths(root.entries.map(e => String(e.path)));
                    return true;
                }
                if (key === Qt.Key_N && shift) { root.beginPrompt("mkdir", "", "New Folder"); return true; }
            }
        }

        if (alt && !ctrl) {
            root._pendingVimKey = "";
            if (key === Qt.Key_Left) { root.files.goBack(); return true; }
            if (key === Qt.Key_Right) { root.files.goForward(); return true; }
            if (key === Qt.Key_Up) { root.files.goParent(); return true; }
            if (key === Qt.Key_H) { root.movePaneFocus("left"); return true; }
            if (key === Qt.Key_J) { root.movePaneFocus("down"); return true; }
            if (key === Qt.Key_K) { root.movePaneFocus("up"); return true; }
            if (key === Qt.Key_L) { root.movePaneFocus("right"); return true; }
            if (key === Qt.Key_I) { root.files.toggleInspector(); return true; }
            if (key === Qt.Key_Space && !editing) {
                const target = (root.focusedRegion === "preview" || root.focusedRegion === "properties")
                    ? root.inspectEntry
                    : (root.cursorEntry ?? root.activeEntry ?? root.inspectEntry);
                if (target) {
                    const curDocPage = (String(root.files.inspectorPreviewPath ?? "") === String(target.path ?? "")
                        && String(root.files.inspectorPreviewMode ?? "") === "doc")
                        ? Number(root.files.inspectorDocPage ?? 1)
                        : 1;
                    root.files.openQuickLook(target, curDocPage);
                    return true;
                }
            }
            if (key === Qt.Key_Return || key === Qt.Key_Enter) { if (root.portalActive) return true; root.openPropertiesForSelection(); return true; }
            if (key === Qt.Key_T && shift) { if (root.portalActive) return true; root.files.reopenClosedTab(); return true; }
            if (key === Qt.Key_T) { if (root.portalActive) return true; root.files.newTab(""); return true; }
            if (key === Qt.Key_W) { if (root.portalActive) return true; root.files.closeTab(root.files.activeTabIndex); return true; }
            if (key >= Qt.Key_1 && key <= Qt.Key_9) {
                if (root.portalActive)
                    return true;
                root.files.switchTab(key - Qt.Key_1);
                return true;
            }
        }

        if (key === Qt.Key_F3) { if (root.portalActive) return true; root.files.toggleSplitView(); return true; }
        if (key === Qt.Key_F9) { root.files.toggleRail(); return true; }
        if (key === Qt.Key_F5) { root.files.refresh(); return true; }

        if (editing)
            return false;

        // Pending Yazi two-key chords: gg, g<place>, zh (handled before Space/nav/actions)
        if (!ctrl && !alt && root.files.vimKeybindings && root._pendingVimKey.length > 0) {
            const first = root._pendingVimKey;
            root._pendingVimKey = "";
            if (first === "g") {
                if (key === Qt.Key_G && !shift) { root.jumpCursor(0); return true; }
                if (key === Qt.Key_H && !shift) { root.gotoPreset("home"); return true; }
                if (key === Qt.Key_C && !shift) { root.gotoPreset("config"); return true; }
                if (key === Qt.Key_D && !shift) { root.gotoPreset("downloads"); return true; }
                if (key === Qt.Key_D && shift) { root.gotoPreset("documents"); return true; }
                if (key === Qt.Key_E && !shift) { root.gotoPreset("desktop"); return true; }
                if (key === Qt.Key_P && !shift) { root.gotoPreset("pictures"); return true; }
                if (key === Qt.Key_V && !shift) { root.gotoPreset("videos"); return true; }
                if (key === Qt.Key_M && !shift) { root.gotoPreset("music"); return true; }
                if (key === Qt.Key_T && !shift) { root.gotoPreset("trash"); return true; }
                if (key === Qt.Key_Slash) { root.gotoPreset("root"); return true; }
                if (key === Qt.Key_Space) {
                    root.pathEditActive = true;
                    Qt.callLater(() => { if (!root._destroyed && pathField) { pathField.text = root.activePath; pathField.forceActiveFocus(); pathField.selectAll(); } });
                    return true;
                }
                return true;
            }
            if (first === "z") {
                if (key === Qt.Key_H && !shift) { root.files.toggleHidden(); return true; }
                return true;
            }
        }

        if (key === Qt.Key_Tab && (root.files?.splitOpen ?? false)) {
            root.focusRegion(root.activeIsSecondary ? "primary" : "secondary");
            return true;
        }

        if (root.files.vimKeybindings && !ctrl && !alt && shift) {
            if (key === Qt.Key_J) { root.moveFocusedRegion(5, 180); return true; }
            if (key === Qt.Key_K) { root.moveFocusedRegion(-5, -180); return true; }
        }

        if (root.focusedRegion === "rail") {
            if (key === Qt.Key_Down || (root.files.vimKeybindings && !shift && key === Qt.Key_J)) { root.stepRailFocus(1); return true; }
            if (key === Qt.Key_Up || (root.files.vimKeybindings && !shift && key === Qt.Key_K)) { root.stepRailFocus(-1); return true; }
            if (key === Qt.Key_Return || key === Qt.Key_Enter || (root.files.vimKeybindings && !shift && (key === Qt.Key_L || key === Qt.Key_O))) { root.activateFocusedRailItem(); return true; }
        } else if (root.focusedRegion === "preview") {
            if (key === Qt.Key_Left || key === Qt.Key_PageUp || key === Qt.Key_BracketLeft || (root.files.vimKeybindings && !shift && key === Qt.Key_H)) {
                if ((root.files.inspectorDocPages ?? 1) > 1 && String(root.files.inspectorPreviewMode ?? "") === "doc") {
                    root.files.stepInspectorDocPage(-1);
                    return true;
                }
            }
            if (key === Qt.Key_Right || key === Qt.Key_PageDown || key === Qt.Key_BracketRight || (root.files.vimKeybindings && !shift && key === Qt.Key_L)) {
                if ((root.files.inspectorDocPages ?? 1) > 1 && String(root.files.inspectorPreviewMode ?? "") === "doc") {
                    root.files.stepInspectorDocPage(1);
                    return true;
                }
            }
            if (key === Qt.Key_Home && (root.files.inspectorDocPages ?? 1) > 1 && String(root.files.inspectorPreviewMode ?? "") === "doc") {
                root.files.loadInspectorDocPage(1);
                return true;
            }
            if (key === Qt.Key_End && (root.files.inspectorDocPages ?? 1) > 1 && String(root.files.inspectorPreviewMode ?? "") === "doc") {
                root.files.loadInspectorDocPage(root.files.inspectorDocPages);
                return true;
            }
            if (key === Qt.Key_Down || (root.files.vimKeybindings && !shift && key === Qt.Key_J)) { root.scrollOverlayFlick(inspectorPanel.item?.previewFlick ?? null, 48); return true; }
            if (key === Qt.Key_Up || (root.files.vimKeybindings && !shift && key === Qt.Key_K)) { root.scrollOverlayFlick(inspectorPanel.item?.previewFlick ?? null, -48); return true; }
            if ((key === Qt.Key_Return || key === Qt.Key_Enter || (root.files.vimKeybindings && !shift && key === Qt.Key_O)) && root.inspectEntry) { root.activateItem(root.inspectEntry); return true; }
        } else if (root.focusedRegion === "properties") {
            if (key === Qt.Key_Left || (root.files.vimKeybindings && !shift && key === Qt.Key_H)) { root.cyclePropsTab(-1); return true; }
            if (key === Qt.Key_Right || (root.files.vimKeybindings && !shift && key === Qt.Key_L)) { root.cyclePropsTab(1); return true; }
            if (key === Qt.Key_Down || (root.files.vimKeybindings && !shift && key === Qt.Key_J)) { root.scrollOverlayFlick(inspectorPanel.item?.propsScroll ?? null, 48); return true; }
            if (key === Qt.Key_Up || (root.files.vimKeybindings && !shift && key === Qt.Key_K)) { root.scrollOverlayFlick(inspectorPanel.item?.propsScroll ?? null, -48); return true; }
        }
        const renameEntry = root.cursorEntry ?? root.activeEntry;
        if (key === Qt.Key_F2 && renameEntry) {
            if (root.portalActive)
                return true;
            root.beginPrompt("rename", String(renameEntry.path), String(renameEntry.name));
            return true;
        }
        if (key === Qt.Key_Delete) {
            if (root.portalActive)
                return true;
            const ps = root.actionPaths();
            if (ps.length > 0) {
                if (shift || (root.files?.activeIsTrash ?? false)) {
                    if (root.files.confirmPermanentDelete)
                        root.beginPrompt("confirmDelete", "", "");
                    else
                        root.files.deletePaths(ps);
                } else {
                    root.files.trashPaths(ps);
                }
                return true;
            }
        }
        if (key === Qt.Key_Backspace) { root.files.goParent(); return true; }
        if (key === Qt.Key_Space && (root.focusedRegion === "primary" || root.focusedRegion === "secondary")) {
            root.toggleSelectAndAdvance();
            return true;
        }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            if (root.portalActive) {
                if (root.selectedPaths.length > 1)
                    root.confirmPortalSelection();
                else if (renameEntry)
                    root.activateItem(renameEntry);
                else if (root.portalCanConfirm)
                    root.confirmPortalSelection();
                return true;
            }
            if (renameEntry) {
                root.activateItem(renameEntry);
                return true;
            }
        }
        const isGridMode = (root.files.viewMode !== "list") && (root.focusedRegion === "primary" || root.focusedRegion === "secondary");
        if (isGridMode) {
            if (key === Qt.Key_Right) { root.moveCursor(1); return true; }
            if (key === Qt.Key_Left) { root.moveCursor(-1); return true; }
            if (key === Qt.Key_Down) { root.moveCursor(root.activeGridColumns()); return true; }
            if (key === Qt.Key_Up) { root.moveCursor(-root.activeGridColumns()); return true; }
        }
        if (key === Qt.Key_Down || (root.files.vimKeybindings && !shift && key === Qt.Key_J)) { root.moveCursor(1); return true; }
        if (key === Qt.Key_Up || (root.files.vimKeybindings && !shift && key === Qt.Key_K)) { root.moveCursor(-1); return true; }

        if (!root.files.vimKeybindings) {
            if (!ctrl && !alt && event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32
                    && (root.focusedRegion === "primary" || root.focusedRegion === "secondary")) {
                return root.handleTypeAheadChar(event.text);
            }
            return false;
        }

        // Yazi/Vim single-key commands & chord starters
        if (key === Qt.Key_G && !shift) { root._pendingVimKey = "g"; return true; }
        if (key === Qt.Key_Z && !shift) { root._pendingVimKey = "z"; return true; }
        if (key === Qt.Key_G && shift) { root.jumpCursor(root.entries.length - 1); return true; }
        if (key === Qt.Key_H && shift) { root.files.goBack(); return true; }
        if (key === Qt.Key_L && shift) { root.files.goForward(); return true; }
        if (key === Qt.Key_BracketLeft) { if (root.portalActive) return true; root.files.prevTab(); return true; }
        if (key === Qt.Key_BracketRight) { if (root.portalActive) return true; root.files.nextTab(); return true; }
        if (key === Qt.Key_T && !shift) { if (root.portalActive) return true; root.files.newTab(""); return true; }
        if (!shift && key >= Qt.Key_1 && key <= Qt.Key_9) { if (root.portalActive) return true; root.files.switchTab(key - Qt.Key_1); return true; }
        if (key === Qt.Key_Y && !shift) { if (root.portalActive) return true; const ps = root.actionPaths(); if (ps.length > 0) root.files.copyPaths(ps); return true; }
        if (key === Qt.Key_X && !shift) { if (root.portalActive) return true; const ps = root.actionPaths(); if (ps.length > 0) root.files.cutPaths(ps); return true; }
        if (key === Qt.Key_D && !shift) {
            if (root.portalActive) return true;
            const ps = root.actionPaths();
            if (ps.length > 0) {
                if (root.files?.activeIsTrash ?? false) {
                    if (root.files.confirmPermanentDelete)
                        root.beginPrompt("confirmDelete", "", "");
                    else
                        root.files.deletePaths(ps);
                } else {
                    root.files.trashPaths(ps);
                }
            }
            return true;
        }
        if (key === Qt.Key_D && shift) {
            if (root.portalActive) return true;
            const ps = root.actionPaths();
            if (ps.length > 0) {
                if (root.files.confirmPermanentDelete)
                    root.beginPrompt("confirmDelete", "", "");
                else
                    root.files.deletePaths(ps);
            }
            return true;
        }
        if (key === Qt.Key_A && !shift) { if (root.portalActive) return true; root.beginPrompt("create", "", ""); return true; }
        if ((key === Qt.Key_H && !shift) || key === Qt.Key_Minus) { root.files.goParent(); return true; }
        if (((key === Qt.Key_L && !shift) || key === Qt.Key_O) && renameEntry) { root.activateItem(renameEntry); return true; }
        if (key === Qt.Key_P) { if (root.portalActive) return true; root.files.paste(); return true; }
        if (key === Qt.Key_U) { if (root.portalActive) return true; root.files.undo(); return true; }
        if (key === Qt.Key_R && renameEntry) { if (root.portalActive) return true; root.beginPrompt("rename", String(renameEntry.path), String(renameEntry.name)); return true; }
        if (key === Qt.Key_Period) { root.files.toggleHidden(); return true; }
        if (key === Qt.Key_Slash) {
            root.filterBarOpen = true;
            Qt.callLater(() => { if (!root._destroyed && filterField) filterField.forceActiveFocus(); });
            return true;
        }
        return false;
    }

    Keys.onPressed: event => {
        if (root.forwardKeyEvent(event))
            event.accepted = true;
    }

    MouseArea {
        anchors.fill: parent
        visible: root.contextMenuOpen || root.sortMenuOpen || root.driveMenuOpen || root.portalFilterMenuOpen
        z: 40
        onClicked: {
            root.contextMenuOpen = false;
            root.sortMenuOpen = false;
            root.driveMenuOpen = false;
            root.portalFilterMenuOpen = false;
        }
    }

    // ── Main 3-Column inir-files Layout (Rail | Rounded Canvas Card | Aside) ─
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // 1. Left Smoked Rail
        Rectangle {
            id: railPanel
            visible: root.files?.railOpen ?? true
            Layout.fillHeight: true
            Layout.preferredWidth: root.railTargetWidth
            Layout.minimumWidth: root.railTargetWidth
            Layout.maximumWidth: root.railTargetWidth
            radius: 16
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: root.focusedRegion === "rail"
                ? Qt.alpha(Appearance.colors.colOnSurface, 0.14)
                : "transparent"
            clip: true

            readonly property int bmFlatOffset: root.placesExpanded ? (root.files?.places ?? []).length : 0
            readonly property int drvFlatOffset: bmFlatOffset + (root.bookmarksExpanded ? (root.files?.bookmarks ?? []).length : 0)

            TapHandler {
                onTapped: root.focusRegion("rail")
            }

            Flickable {
                anchors.fill: parent
                anchors.margins: 8
                contentHeight: railCol.implicitHeight
                clip: true

                ColumnLayout {
                    id: railCol
                    width: parent.width
                    spacing: 4

                    Rectangle {
                        Layout.fillWidth: true
                        height: 26
                        radius: 8
                        Layout.topMargin: 2
                        color: placesHdrHov.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.5) : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 4
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Places")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                            MaterialSymbol {
                                text: root.placesExpanded ? "expand_more" : "chevron_right"
                                iconSize: 15
                                color: Appearance.colors.colSubtext
                            }
                        }
                        MouseArea {
                            id: placesHdrHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.placesExpanded = !root.placesExpanded
                        }
                    }

                    Repeater {
                        model: root.placesExpanded ? (root.files?.places ?? []) : []
                        delegate: Rectangle {
                            id: placeRow
                            required property int index
                            required property var modelData
                            readonly property bool activePlace: root.activePath === String(placeRow.modelData.path ?? "")
                            readonly property bool kbdFocused: root.focusedRegion === "rail" && root.railFocusIndex === placeRow.index
                            Layout.fillWidth: true
                            height: 32
                            radius: 9
                            color: placeDropArea.containsDrag
                                ? Qt.alpha(Boolean(placeRow.modelData.is_trash) ? Appearance.colors.colError : Appearance.colors.colPrimary, 0.22)
                                : (activePlace
                                    ? Appearance.colors.colSecondaryContainer
                                    : (placeHover.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.7) : "transparent"))
                            border.width: placeDropArea.containsDrag ? 1.5 : (placeRow.kbdFocused ? 1 : 0)
                            border.color: placeDropArea.containsDrag
                                ? (Boolean(placeRow.modelData.is_trash) ? Appearance.colors.colError : Appearance.colors.colPrimary)
                                : Qt.alpha(Appearance.colors.colOnSurface, 0.18)

                            DropArea {
                                id: placeDropArea
                                anchors.fill: parent
                                keys: ["alis-files/paths", "text/uri-list"]
                                onEntered: drag => {
                                    const paths = root._extractDropPaths(drag);
                                    if (paths.length === 0) {
                                        drag.accepted = false;
                                        return;
                                    }
                                    drag.accepted = true;
                                    root.fileDragHoverTarget = Boolean(placeRow.modelData.is_trash) ? "trash" : "move";
                                }
                                onExited: {
                                    if (root.fileDragHoverTarget === "trash" || root.fileDragHoverTarget === "move")
                                        root.fileDragHoverTarget = "";
                                }
                                onDropped: drop => {
                                    if (root.fileDragHoverTarget === "trash" || root.fileDragHoverTarget === "move")
                                        root.fileDragHoverTarget = "";
                                    drop.accept(Qt.MoveAction);
                                    root.handleInternalDrop(drop, String(placeRow.modelData.path ?? ""), Boolean(placeRow.modelData.is_trash));
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8
                                MaterialSymbol {
                                    text: String(placeRow.modelData.icon ?? "folder")
                                    iconSize: 16
                                    color: activePlace ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: String(placeRow.modelData.label ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: activePlace ? Font.DemiBold : Font.Normal
                                    color: activePlace ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    visible: Boolean(placeRow.modelData.is_trash) && (root.files?.trashCount ?? 0) > 0
                                    text: String(root.files?.trashCount ?? 0)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                            }
                            MouseArea {
                                id: placeHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.railFocusIndex = placeRow.index;
                                    if (root.files) root.files.navigate(String(placeRow.modelData.path));
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 26
                        radius: 8
                        Layout.topMargin: 8
                        color: bmHdrHov.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.5) : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 4
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Bookmarks")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                            MaterialSymbol {
                                text: root.bookmarksExpanded ? "expand_more" : "chevron_right"
                                iconSize: 15
                                color: Appearance.colors.colSubtext
                            }
                        }
                        MouseArea {
                            id: bmHdrHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.bookmarksExpanded = !root.bookmarksExpanded
                        }
                    }

                    StyledText {
                        visible: root.bookmarksExpanded && (root.files?.bookmarks ?? []).length === 0
                        text: Translation.tr("No bookmarks yet")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        Layout.leftMargin: 10
                    }

                    Repeater {
                        model: root.bookmarksExpanded ? (root.files?.bookmarks ?? []) : []
                        delegate: Rectangle {
                            id: bmRow
                            required property int index
                            required property var modelData
                            readonly property bool activeBm: root.activePath === String(bmRow.modelData.path ?? "")
                            readonly property bool kbdFocused: root.focusedRegion === "rail" && root.railFocusIndex === (railPanel.bmFlatOffset + bmRow.index)
                            Layout.fillWidth: true
                            height: 30
                            radius: 9
                            color: bmDropArea.containsDrag
                                ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                : (activeBm
                                    ? Appearance.colors.colSecondaryContainer
                                    : ((bmRowHover.hovered || bmRemoveBtn.buttonHovered) ? Qt.alpha(Appearance.colors.colLayer2, 0.7) : "transparent"))
                            border.width: bmDropArea.containsDrag ? 1.5 : (bmRow.kbdFocused ? 1 : 0)
                            border.color: bmDropArea.containsDrag ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOnSurface, 0.18)

                            DropArea {
                                id: bmDropArea
                                anchors.fill: parent
                                keys: ["alis-files/paths", "text/uri-list"]
                                onEntered: drag => {
                                    if (root._extractDropPaths(drag).length === 0) {
                                        drag.accepted = false;
                                        return;
                                    }
                                    drag.accepted = true;
                                    root.fileDragHoverTarget = "move";
                                }
                                onExited: {
                                    if (root.fileDragHoverTarget === "move")
                                        root.fileDragHoverTarget = "";
                                }
                                onDropped: drop => {
                                    if (root.fileDragHoverTarget === "move")
                                        root.fileDragHoverTarget = "";
                                    drop.accept(Qt.MoveAction);
                                    root.handleInternalDrop(drop, String(bmRow.modelData.path ?? ""), false);
                                }
                            }

                            HoverHandler {
                                id: bmRowHover
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 6
                                spacing: 6
                                MaterialSymbol {
                                    text: "star"
                                    iconSize: 15
                                    color: activeBm ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colPrimary
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: String(modelData.name ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: activeBm ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                    elide: Text.ElideRight
                                }
                                RippleButton {
                                    id: bmRemoveBtn
                                    z: 2
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    buttonRadius: 11
                                    colBackground: "transparent"
                                    colBackgroundHover: Qt.alpha(Appearance.colors.colOnSurface, 0.12)
                                    visible: bmRowHover.hovered || bmRemoveBtn.buttonHovered
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "close"
                                        iconSize: 13
                                        color: Appearance.colors.colSubtext
                                    }
                                    onClicked: if (root.files) root.files.removeBookmark(String(modelData.path))
                                }
                            }
                            MouseArea {
                                id: bmClickArea
                                anchors.fill: parent
                                anchors.rightMargin: 28
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.files) root.files.navigate(String(modelData.path))
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 26
                        radius: 8
                        Layout.topMargin: 8
                        color: drvHdrHov.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.5) : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 4
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Drives")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                            MaterialSymbol {
                                text: root.drivesExpanded ? "expand_more" : "chevron_right"
                                iconSize: 15
                                color: Appearance.colors.colSubtext
                            }
                        }
                        MouseArea {
                            id: drvHdrHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.drivesExpanded = !root.drivesExpanded
                        }
                    }

                    Repeater {
                        model: root.drivesExpanded ? (root.files?.drives ?? []) : []
                        delegate: ColumnLayout {
                            id: drvRow
                            required property int index
                            required property var modelData
                            readonly property string mp: String(drvRow.modelData.mount_point ?? "")
                            readonly property string dev: String(drvRow.modelData.block_device ?? "")
                            readonly property string busyKey: dev.length > 0 ? dev : mp
                            readonly property bool busyThisDrive: busyKey.length > 0 && (root.files?.busyDriveDevice ?? "") === busyKey
                            readonly property bool activeDrv: mp.length > 0 && root.activePath === mp
                            readonly property bool kbdFocused: root.focusedRegion === "rail" && root.railFocusIndex === (railPanel.drvFlatOffset + drvRow.index)
                            Layout.fillWidth: true
                            spacing: 3

                            Rectangle {
                                id: drvPill
                                Layout.fillWidth: true
                                height: 32
                                radius: 9
                                color: drvDropArea.containsDrag
                                    ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                    : (activeDrv
                                        ? Appearance.colors.colSecondaryContainer
                                        : ((drvHover.containsMouse || drvUnmountBtn.buttonHovered || drvMenuBtn.buttonHovered)
                                            ? Qt.alpha(Appearance.colors.colLayer2, 0.7) : "transparent"))
                                border.width: drvDropArea.containsDrag ? 1.5 : (drvRow.kbdFocused ? 1 : 0)
                                border.color: drvDropArea.containsDrag ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOnSurface, 0.18)

                                DropArea {
                                    id: drvDropArea
                                    anchors.fill: parent
                                    enabled: Boolean(drvRow.modelData.is_mounted) && drvRow.mp.length > 0
                                    keys: ["alis-files/paths", "text/uri-list"]
                                    onEntered: drag => {
                                        if (root._extractDropPaths(drag).length === 0) {
                                            drag.accepted = false;
                                            return;
                                        }
                                        drag.accepted = true;
                                        root.fileDragHoverTarget = "copy";
                                    }
                                    onExited: {
                                        if (root.fileDragHoverTarget === "copy")
                                            root.fileDragHoverTarget = "";
                                    }
                                    onDropped: drop => {
                                        if (root.fileDragHoverTarget === "copy")
                                            root.fileDragHoverTarget = "";
                                        const paths = root._extractDropPaths(drop);
                                        if (paths.length > 0 && drvRow.mp.length > 0 && root.files) {
                                            drop.accept(Qt.CopyAction);
                                            root.files.transferPaths(paths, drvRow.mp, false, false);
                                        }
                                    }
                                }

                                MouseArea {
                                    id: drvHover
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    hoverEnabled: true
                                    cursorShape: drvRow.busyThisDrive ? Qt.BusyCursor : Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        root.railFocusIndex = railPanel.drvFlatOffset + drvRow.index;
                                        if (!root.files || drvRow.busyThisDrive) return;
                                        if (mouse.button === Qt.RightButton && drvRow.dev.length > 0) {
                                            const pos = drvHover.mapToItem(root, mouse.x, mouse.y);
                                            root.openDriveMenu(drvRow.modelData, pos.x, pos.y);
                                            return;
                                        }
                                        if (Boolean(drvRow.modelData.is_mounted) && drvRow.mp.length > 0)
                                            root.files.navigate(drvRow.mp);
                                        else if (drvRow.dev.length > 0)
                                            root.files.mountDrive(drvRow.dev);
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 6
                                    spacing: 4
                                    MaterialSymbol {
                                        text: String(drvRow.modelData.icon ?? "hard_drive")
                                        iconSize: 16
                                        color: activeDrv ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: String(drvRow.modelData.name ?? "")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: activeDrv ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                        elide: Text.ElideRight
                                    }
                                    Row {
                                        id: drvTrailingRow
                                        spacing: 2
                                        StyledText {
                                            visible: drvRow.busyThisDrive
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: {
                                                const act = String(root.files?.busyDriveAction ?? "");
                                                if (act === "mount") return Translation.tr("Mounting…");
                                                if (act === "unmount") return Translation.tr("Unmounting…");
                                                if (act === "eject") return Translation.tr("Ejecting…");
                                                if (act === "check") return Translation.tr("Checking…");
                                                return Translation.tr("Repairing…");
                                            }
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colPrimary
                                        }
                                        StyledText {
                                            visible: !drvRow.busyThisDrive && !Boolean(drvRow.modelData.is_mounted)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Translation.tr("Mount")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: Appearance.colors.colPrimary
                                        }
                                        RippleButton {
                                            id: drvUnmountBtn
                                            visible: !drvRow.busyThisDrive && Boolean(drvRow.modelData.can_eject) && Boolean(drvRow.modelData.is_mounted)
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(Appearance.colors.colOnSurface, 0.12)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "eject"
                                                iconSize: 14
                                                color: Appearance.colors.colSubtext
                                            }
                                            StyledToolTip { text: Translation.tr("Unmount") }
                                            onClicked: if (root.files) root.files.unmountDrive(drvRow.mp, drvRow.dev, Boolean(drvRow.modelData.is_removable))
                                        }
                                        RippleButton {
                                            id: drvMenuBtn
                                            visible: !drvRow.busyThisDrive && drvRow.dev.length > 0
                                            opacity: (drvHover.containsMouse || drvUnmountBtn.buttonHovered || drvMenuBtn.buttonHovered
                                                || (root.driveMenuOpen && String(root.driveMenuTarget?.block_device ?? "") === drvRow.dev))
                                                ? 1.0
                                                : 0.45
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(Appearance.colors.colOnSurface, 0.12)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "more_vert"
                                                iconSize: 14
                                                color: Appearance.colors.colSubtext
                                            }
                                            StyledToolTip { text: Translation.tr("Partition options") }
                                            onClicked: {
                                                const pos = drvMenuBtn.mapToItem(root, 0, drvMenuBtn.height + 4);
                                                root.openDriveMenu(drvRow.modelData, pos.x, pos.y);
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: Number(drvRow.modelData.total_bytes ?? 0) > 0
                                Layout.fillWidth: true
                                Layout.leftMargin: 10
                                Layout.rightMargin: 10
                                height: 3
                                radius: 2
                                color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                                Rectangle {
                                    height: parent.height
                                    radius: 2
                                    width: parent.width * Math.max(0, Math.min(1, Number(drvRow.modelData.usage_fraction ?? 0)))
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }
                    }

                    RippleButton {
                        id: connectServerBtn
                        objectName: "alisFilesConnectServerBtn"
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        implicitHeight: 32
                        buttonRadius: 9
                        colBackground: Qt.alpha(Appearance.colors.colLayer2, 0.45)
                        colBackgroundHover: Qt.alpha(Appearance.colors.colLayer2, 0.85)
                        onClicked: root.beginPrompt("connectServer", "", "")
                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8
                            MaterialSymbol {
                                text: "cloud"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Connect to Server…")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurface
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // Left Rail Resize Splitter
        Item {
            id: railSplitter
            visible: root.files?.railOpen ?? true
            Layout.preferredWidth: 8
            Layout.minimumWidth: 8
            Layout.maximumWidth: 8
            Layout.fillHeight: true
            z: 20

            readonly property bool active: railResizeMouse.pressed || railResizeMouse.containsMouse

            Rectangle {
                anchors.centerIn: parent
                width: 3
                height: 48
                radius: 2
                opacity: railSplitter.active ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 130 } }
                color: Appearance.colors.colPrimary
            }

            MouseArea {
                id: railResizeMouse
                anchors.fill: parent
                anchors.leftMargin: -3
                anchors.rightMargin: -3
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SplitHCursor
                property real pressRootX: 0
                property int pressWidth: 228
                onPressed: mouse => {
                    const pt = mapToItem(root, mouse.x, 0);
                    pressRootX = pt.x;
                    pressWidth = railPanel.width;
                }
                onPositionChanged: mouse => {
                    if (!pressed || !root.files)
                        return;
                    const pt = mapToItem(root, mouse.x, 0);
                    const inspW = inspectorPanel.visible ? inspectorPanel.width : 0;
                    const maxW = Math.max(156, Math.min(460, Math.round(root.width - 360 - inspW)));
                    root.files.setRailWidth(Math.max(156, Math.min(maxW, Math.round(pressWidth + (pt.x - pressRootX)))));
                }
                onDoubleClicked: if (root.files) root.files.setRailWidth(228)
            }
        }

        // 2. Center Rounded Canvas Card
        Rectangle {
            id: canvasCard
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: (root.focusedRegion === "primary" || root.focusedRegion === "secondary")
                ? Qt.alpha(Appearance.colors.colOnSurface, 0.14)
                : "transparent"
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Abyss File Picker Header (replaces TabStrip when portal mode is active)
                Rectangle {
                    objectName: "alisFilesPortalHeader"
                    visible: root.portalActive
                    Layout.fillWidth: true
                    height: 42
                    color: Qt.alpha(Appearance.colors.colLayer0, 0.62)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 10

                        MaterialSymbol {
                            text: (root.portalKind === "save_file" || root.portalKind === "save_files")
                                ? "save"
                                : "folder_open"
                            iconSize: 18
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                            text: String(root.portalRequest?.title ?? Translation.tr("Choose File"))
                        }

                        Rectangle {
                            visible: String(root.portalRequest?.app_id ?? "").trim().length > 0
                            implicitWidth: Math.min(180, appIdLabel.implicitWidth + 14)
                            height: 22
                            radius: 7
                            color: Appearance.colors.colLayer2
                            StyledText {
                                id: appIdLabel
                                anchors.centerIn: parent
                                width: Math.min(166, implicitWidth)
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                text: String(root.portalRequest?.app_id ?? "").trim()
                            }
                        }

                        HeadToolButton {
                            iconName: "close"
                            StyledToolTip { text: Translation.tr("Cancel (Esc)") }
                            onClicked: if (root.files) root.files.cancelPortalPicker()
                        }
                    }
                }

                Rectangle {
                    visible: root.portalActive
                    Layout.fillWidth: true
                    height: 1
                    color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25)
                }

                // Auto-hiding Unified TabStrip (shows single tabs + 2-in-1 merged Split Tabs)
                Rectangle {
                    visible: !root.portalActive && ((root.files?.tabs ?? []).length > 1 || (root.files?.splitOpen ?? false))
                    Layout.fillWidth: true
                    height: 38
                    color: Qt.alpha(Appearance.colors.colLayer0, 0.45)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: tabStripRow.implicitWidth
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            RowLayout {
                                id: tabStripRow
                                height: parent.height
                                spacing: 6

                                Repeater {
                                    model: root.files?.tabs ?? []
                                    delegate: Item {
                                        id: tabSlot
                                        required property int index
                                        required property var modelData
                                        readonly property bool isCur: tabSlot.index === (root.files?.activeTab ?? 0)
                                        readonly property bool isSplit: Boolean(tabSlot.modelData?.split)
                                        Layout.preferredWidth: tabSlot.isSplit ? 286 : 168
                                        Layout.minimumWidth: tabSlot.isSplit ? 176 : 104
                                        Layout.maximumWidth: tabSlot.isSplit ? 340 : 210
                                        height: 30
                                        Layout.alignment: Qt.AlignVCenter

                                        // Single Tab Pill
                                        Rectangle {
                                            visible: !tabSlot.isSplit
                                            anchors.fill: parent
                                            radius: 10
                                            color: tabSlot.isCur
                                                ? Appearance.colors.colSecondaryContainer
                                                : (singleTabHover.containsMouse ? Appearance.colors.colLayer2 : Qt.alpha(Appearance.colors.colLayer2, 0.35))
                                            border.width: 1
                                            border.color: tabSlot.isCur
                                                ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                                                : Qt.alpha(Appearance.colors.colOutlineVariant, 0.25)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 4
                                                spacing: 6
                                                MaterialSymbol {
                                                    text: "folder"
                                                    iconSize: 14
                                                    color: tabSlot.isCur ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: String(tabSlot.modelData.title ?? "")
                                                    color: tabSlot.isCur ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    font.weight: tabSlot.isCur ? Font.DemiBold : Font.Normal
                                                    elide: Text.ElideRight
                                                }
                                                HeadToolButton {
                                                    visible: (root.files?.tabs ?? []).length > 1
                                                    implicitWidth: 20
                                                    implicitHeight: 20
                                                    buttonRadius: 10
                                                    iconName: "close"
                                                    btnIconSize: 12
                                                    StyledToolTip { text: Translation.tr("Close tab (Alt+W)") }
                                                    onClicked: if (root.files) root.files.closeTab(tabSlot.index)
                                                }
                                            }
                                            MouseArea {
                                                id: singleTabHover
                                                anchors.fill: parent
                                                anchors.rightMargin: (root.files?.tabs ?? []).length > 1 ? 24 : 0
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: if (root.files) {
                                                    root.files.switchTab(tabSlot.index, false);
                                                    root.focusRegion("primary");
                                                }
                                            }
                                            StyledToolTip {
                                                useParentHover: false
                                                externalHoverState: singleTabHover.containsMouse
                                                externalPressedState: singleTabHover.pressed
                                                text: String(tabSlot.modelData.path ?? "")
                                            }
                                        }

                                        // Merged Split Tab Pill: [ Left Half ✕ | Right Half ✕ ]
                                        Rectangle {
                                            visible: tabSlot.isSplit
                                            anchors.fill: parent
                                            radius: 11
                                            color: tabSlot.isCur
                                                ? Qt.alpha(Appearance.colors.colLayer2, 0.65)
                                                : Qt.alpha(Appearance.colors.colLayer2, 0.25)
                                            border.width: tabSlot.isCur ? 1.5 : 1
                                            border.color: tabSlot.isCur
                                                ? Qt.alpha(Appearance.colors.colPrimary, 0.72)
                                                : Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                spacing: 2

                                                // Left Split Half
                                                Rectangle {
                                                    id: leftHalfPill
                                                    readonly property bool halfActive: tabSlot.isCur && !root.activeIsSecondary
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Layout.minimumWidth: 0
                                                    radius: 8
                                                    color: leftHalfPill.halfActive
                                                        ? Appearance.colors.colSecondaryContainer
                                                        : (leftHalfHover.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.85) : "transparent")

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 7
                                                        anchors.rightMargin: 2
                                                        spacing: 4
                                                        MaterialSymbol {
                                                            text: "folder"
                                                            iconSize: 13
                                                            color: leftHalfPill.halfActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                                                        }
                                                        StyledText {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            text: String(tabSlot.modelData.title ?? "")
                                                            color: leftHalfPill.halfActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                                            font.weight: leftHalfPill.halfActive ? Font.DemiBold : Font.Normal
                                                            elide: Text.ElideRight
                                                        }
                                                        HeadToolButton {
                                                            implicitWidth: 18
                                                            implicitHeight: 18
                                                            buttonRadius: 9
                                                            iconName: "close"
                                                            btnIconSize: 11
                                                            StyledToolTip { text: Translation.tr("Close left pane") }
                                                            onClicked: if (root.files) {
                                                                root.files.closeTabHalf(tabSlot.index, "left");
                                                                root.focusRegion("primary");
                                                            }
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: leftHalfHover
                                                        anchors.fill: parent
                                                        anchors.rightMargin: 20
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: if (root.files) {
                                                            root.files.switchTab(tabSlot.index, false);
                                                            root.focusRegion("primary");
                                                        }
                                                    }
                                                    StyledToolTip {
                                                        useParentHover: false
                                                        externalHoverState: leftHalfHover.containsMouse
                                                        externalPressedState: leftHalfHover.pressed
                                                        text: String(tabSlot.modelData.path ?? "")
                                                    }
                                                }

                                                // Subtle vertical divider inside the merged split tab
                                                Rectangle {
                                                    Layout.preferredWidth: 1
                                                    Layout.fillHeight: true
                                                    Layout.topMargin: 4
                                                    Layout.bottomMargin: 4
                                                    color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.5)
                                                }

                                                // Right Split Half
                                                Rectangle {
                                                    id: rightHalfPill
                                                    readonly property bool halfActive: tabSlot.isCur && root.activeIsSecondary
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Layout.minimumWidth: 0
                                                    radius: 8
                                                    color: rightHalfPill.halfActive
                                                        ? Appearance.colors.colSecondaryContainer
                                                        : (rightHalfHover.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.85) : "transparent")

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 7
                                                        anchors.rightMargin: 2
                                                        spacing: 4
                                                        MaterialSymbol {
                                                            text: "folder"
                                                            iconSize: 13
                                                            color: rightHalfPill.halfActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                                                        }
                                                        StyledText {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            text: String(tabSlot.modelData.split?.title ?? "")
                                                            color: rightHalfPill.halfActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                                            font.weight: rightHalfPill.halfActive ? Font.DemiBold : Font.Normal
                                                            elide: Text.ElideRight
                                                        }
                                                        HeadToolButton {
                                                            implicitWidth: 18
                                                            implicitHeight: 18
                                                            buttonRadius: 9
                                                            iconName: "close"
                                                            btnIconSize: 11
                                                            StyledToolTip { text: Translation.tr("Close right pane") }
                                                            onClicked: if (root.files) {
                                                                root.files.closeTabHalf(tabSlot.index, "right");
                                                                root.focusRegion("primary");
                                                            }
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: rightHalfHover
                                                        anchors.fill: parent
                                                        anchors.rightMargin: 20
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: if (root.files) {
                                                            root.files.switchTab(tabSlot.index, true);
                                                            root.focusRegion("secondary");
                                                        }
                                                    }
                                                    StyledToolTip {
                                                        useParentHover: false
                                                        externalHoverState: rightHalfHover.containsMouse
                                                        externalPressedState: rightHalfHover.pressed
                                                        text: String(tabSlot.modelData.split?.path ?? "")
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        HeadToolButton {
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            iconName: "add"
                            btnIconSize: 16
                            StyledToolTip { text: Translation.tr("New tab (Alt+T)") }
                            onClicked: if (root.files) root.files.newTab("")
                        }
                    }
                }

                // Head Toolbar (Back/Forward/Up | Recessed PathBar | Search | View Segments | Sort | Split | Hidden | Inspector | Open Window)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: 10
                    Layout.bottomMargin: 6
                    spacing: 6

                    HeadToolButton {
                        visible: !(root.files?.railOpen ?? true)
                        iconName: "dock_to_left"
                        StyledToolTip { text: Translation.tr("Show Places (F9)") }
                        onClicked: if (root.files) root.files.toggleRail()
                    }
                    HeadToolButton {
                        iconName: "arrow_back"
                        enabled: Boolean(root.files?.activeTabNode?.backStack?.length > 0)
                        StyledToolTip { text: Translation.tr("Back (Alt+Left)") }
                        onClicked: if (root.files) root.files.goBack()
                    }
                    HeadToolButton {
                        iconName: "arrow_forward"
                        enabled: Boolean(root.files?.activeTabNode?.forwardStack?.length > 0)
                        StyledToolTip { text: Translation.tr("Forward (Alt+Right)") }
                        onClicked: if (root.files) root.files.goForward()
                    }
                    HeadToolButton {
                        iconName: "arrow_upward"
                        enabled: String(root.files?.activeParentPath ?? "").length > 0
                        onClicked: if (root.files) root.files.goParent()
                    }

                    // Recessed Inset PathBar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        height: 34
                        radius: 11
                        color: Appearance.colors.colLayer0
                        border.width: root.pathEditActive ? 1.5 : 1
                        border.color: root.pathEditActive ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutlineVariant, 0.3)

                        RowLayout {
                            visible: !root.pathEditActive
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            spacing: 2

                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentWidth: crumbRow.implicitWidth
                                clip: true
                                Row {
                                    id: crumbRow
                                    height: parent.height
                                    spacing: 2
                                    Repeater {
                                        model: root.breadcrumbSegments()
                                        delegate: Row {
                                            required property int index
                                            required property var modelData
                                            height: parent.height
                                            spacing: 2
                                            StyledText {
                                                visible: index > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "›"
                                                color: Appearance.colors.colSubtext
                                                font.pixelSize: Appearance.font.pixelSize.small
                                            }
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: crumbText.implicitWidth + 14
                                                height: 24
                                                radius: 7
                                                color: crumbMouse.containsMouse ? Appearance.colors.colLayer2 : "transparent"
                                                StyledText {
                                                    id: crumbText
                                                    anchors.centerIn: parent
                                                    text: String(modelData.label)
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    font.weight: Font.Medium
                                                }
                                                MouseArea {
                                                    id: crumbMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (root.files) root.files.navigate(String(modelData.path))
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.preferredWidth: 18
                                Layout.fillHeight: true
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.IBeamCursor
                                    onClicked: {
                                        root.pathEditActive = true;
                                        Qt.callLater(() => { if (!root._destroyed && pathField) { pathField.text = root.activePath; pathField.forceActiveFocus(); pathField.selectAll(); } });
                                    }
                                }
                            }

                            HeadToolButton {
                                implicitWidth: 26
                                implicitHeight: 26
                                buttonRadius: 7
                                iconName: "edit"
                                btnIconSize: 15
                                onClicked: {
                                    root.pathEditActive = true;
                                    Qt.callLater(() => { if (!root._destroyed && pathField) { pathField.text = root.activePath; pathField.forceActiveFocus(); pathField.selectAll(); } });
                                }
                            }
                        }

                        TextField {
                            id: pathField
                            objectName: "alisFilesPathInput"
                            visible: root.pathEditActive
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            background: null
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.small
                            selectByMouse: true
                            Keys.onEscapePressed: event => {
                                if (root.handleEscape())
                                    event.accepted = true;
                            }
                            onAccepted: {
                                const target = text.trim();
                                root.pathEditActive = false;
                                if (root.files && target.length > 0)
                                    root.files.navigate(target);
                                root.focusPrimarySurface();
                            }
                        }
                    }

                    // Filter / Search toggle
                    HeadToolButton {
                        toggled: root.filterBarOpen
                        iconName: "search"
                        onClicked: {
                            root.filterBarOpen = !root.filterBarOpen;
                            if (root.filterBarOpen) Qt.callLater(() => { if (!root._destroyed && filterField) filterField.forceActiveFocus(); });
                            else if (root.files) root.files.setFilter("", false);
                        }
                    }

                    // Compact cycling view button on narrow panes
                    HeadToolButton {
                        visible: root.width < 640
                        iconName: {
                            const m = String(root.files?.viewMode ?? "grid");
                            return m === "list" ? "view_list" : (m === "gallery" ? "photo_library" : "grid_view");
                        }
                        StyledToolTip { text: Translation.tr("Switch View") }
                        onClicked: {
                            if (!root.files) return;
                            const order = ["grid", "list", "gallery"];
                            const cur = String(root.files.viewMode ?? "grid");
                            const next = order[(order.indexOf(cur) + 1) % order.length];
                            root.files.setViewMode(next);
                        }
                    }

                    // Segmented Pill View Switcher (Grid | List | Gallery)
                    Rectangle {
                        visible: root.width >= 640
                        height: 32
                        radius: 10
                        color: Appearance.colors.colLayer0
                        Layout.preferredWidth: segRow.implicitWidth + 6
                        Row {
                            id: segRow
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: [
                                    { mode: "grid", icon: "grid_view" },
                                    { mode: "list", icon: "view_list" },
                                    { mode: "gallery", icon: "photo_library" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool activeMode: (root.files?.viewMode ?? "grid") === modelData.mode
                                    width: 30; height: 26; radius: 8
                                    color: activeMode ? Appearance.colors.colLayer2 : (segHov.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.5) : "transparent")
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.icon
                                        iconSize: 17
                                        color: activeMode || segHov.containsMouse ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant
                                    }
                                    MouseArea {
                                        id: segHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.files) root.files.setViewMode(modelData.mode)
                                    }
                                }
                            }
                        }
                    }

                    HeadToolButton {
                        toggled: root.sortMenuOpen
                        iconName: "swap_vert"
                        onClicked: {
                            root.portalFilterMenuOpen = false;
                            root.sortMenuOpen = !root.sortMenuOpen;
                        }
                    }

                    HeadToolButton {
                        visible: !root.portalActive
                        toggled: root.files?.splitOpen ?? false
                        iconName: "splitscreen_right"
                        StyledToolTip { text: Translation.tr("Split View (F3)") }
                        onClicked: if (root.files) root.files.toggleSplitView()
                    }

                    HeadToolButton {
                        visible: root.portalActive
                        iconName: "create_new_folder"
                        StyledToolTip { text: Translation.tr("New Folder (Ctrl+Shift+N)") }
                        onClicked: root.beginPrompt("mkdir", "", "New Folder")
                    }

                    HeadToolButton {
                        toggled: root.files?.showHidden ?? false
                        iconName: "visibility"
                        onClicked: if (root.files) root.files.toggleHidden()
                    }

                    HeadToolButton {
                        toggled: root.files?.inspectorOpen ?? false
                        iconName: "dock_to_right"
                        onClicked: if (root.files) root.files.toggleInspector()
                    }
                }

                // Inline Filter & Recursive Search Bar
                Rectangle {
                    visible: root.filterBarOpen
                    Layout.fillWidth: true
                    height: 40
                    color: Qt.alpha(Appearance.colors.colLayer0, 0.45)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 17; color: Appearance.colors.colSubtext }
                        TextField {
                            id: filterField
                            objectName: "alisFilesFilterInput"
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Filter folder or toggle Recursive search…")
                            background: null
                            color: Appearance.colors.colOnSurface
                            Keys.onEscapePressed: event => {
                                if (root.handleEscape())
                                    event.accepted = true;
                            }
                            onTextChanged: if (root.files) root.files.setFilter(text, recursiveBtn.toggled)
                        }
                        RippleButton {
                            id: recursiveBtn
                            implicitHeight: 26
                            implicitWidth: 94
                            buttonRadius: 8
                            toggled: root.files?.recursiveSearch ?? false
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.12)
                            contentItem: Item {
                                anchors.fill: parent
                                StyledText {
                                    anchors.centerIn: parent
                                    text: Translation.tr("Recursive")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: recursiveBtn.toggled ? Font.DemiBold : Font.Normal
                                    color: recursiveBtn.toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                                }
                            }
                            onClicked: if (root.files) root.files.setFilter(filterField.text, !root.files.recursiveSearch)
                        }
                        RippleButton {
                            implicitWidth: 26; implicitHeight: 26; buttonRadius: 13
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 15; color: Appearance.colors.colOnSurface }
                            onClicked: {
                                root.filterBarOpen = false;
                                filterField.text = "";
                                if (root.files) root.files.setFilter("", false);
                                root.focusPrimarySurface();
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25) }

                // Dual/Single Content Viewport (Grid/Gallery | List | Empty + Split Divider + Toast Pill)
                Item {
                    id: bodyArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    Row {
                        anchors.fill: parent
                        spacing: 0

                        OverlayFilePane {
                            id: primaryPane
                            width: (root.files?.splitOpen ?? false)
                                ? Math.max(120, Math.round((bodyArea.width - splitDivider.width) * (root.files?.splitRatio ?? 0.5)))
                                : bodyArea.width
                            height: bodyArea.height
                            files: root.files
                            paneDirPath: String(root.files?.currentPath ?? "")
                            multiSelectAllowed: !root.portalActive || root.portalAllowsMultiple
                            filterPredicateActive: Boolean(root.portalActive && (root.portalDirectoryMode || ((root.files?.portalFilters ?? []).length > 0 && ((root.files?.portalFilters?.[root.files?.portalActiveFilterIndex ?? 0]?.patterns ?? []).length > 0))))
                            isSecondary: false
                            splitOpen: root.files?.splitOpen ?? false
                            isActivePane: !root.activeIsSecondary
                            isFocusedPane: root.focusedRegion === "primary"
                            focusIdx: !root.activeIsSecondary ? root.focusIndex : -1
                            viewMode: root.files?.viewMode ?? "grid"
                            gridIconSize: root.files?.gridIconSize ?? 72
                            listZoom: root.files?.listZoom ?? 1
                            entriesList: root.files?.entries ?? []
                            selectedList: root.files?.selectedPaths ?? []
                            gitBadgesMap: root.files?.gitBadges ?? ({})
                            thumbMap: root.files?.thumbMap ?? ({})
                            thumbnailsEnabled: root.files?.thumbnailsEnabled ?? true
                            clipboardPaths: root.files?.clipboardPaths ?? []
                            clipboardOp: root.files?.clipboardOp ?? ""
                            sortField: root.files?.sortField ?? "name"
                            sortOrder: root.files?.sortOrder ?? "asc"
                            filterText: root.files?.filterText ?? ""
                            errorMessage: root.files?.errorMessage ?? ""
                            loadingDir: Boolean(root.files?.primaryLoadingDir ?? root.files?.loadingDir)
                            iconForEntryFn: root.iconForEntry
                            onPaneFocused: root.focusRegion("primary")
                            onSelectionRequested: (idx, toggle, range) => {
                                root.selectPaneIndex(false, idx, toggle, range);
                                root.focusedRegion = "primary";
                            }
                            onItemActivated: entry => {
                                root.focusRegion("primary");
                                root.activateItem(entry);
                            }
                            onContextRequested: (entry, sourceItem, localX, localY) => {
                                root.focusRegion("primary");
                                const pt = sourceItem.mapToItem(root, localX, localY);
                                root.openContextFor(entry, pt.x, pt.y);
                            }
                            onClearSelectionRequested: {
                                root.focusRegion("primary");
                                root.markMode = false;
                                root.focusIndex = -1;
                                if (root.files) root.files.setPaneSelectedPaths(false, []);
                            }
                            onSortRequested: field => {
                                root.focusRegion("primary");
                                if (root.files) root.files.setSort(field);
                            }
                            onDragStarted: (entry, sourceItem, localX, localY) => root.beginOverlayFileDrag(false, entry, sourceItem, localX, localY)
                            onDragMoved: (sourceItem, localX, localY) => root.updateOverlayFileDrag(sourceItem, localX, localY)
                            onDragEnded: root.finishOverlayFileDrag()
                            onDragCanceled: root.cancelOverlayFileDrag()
                            onPathsDropped: (paths, destDir) => {
                                if (root.files) root.files.transferPaths(paths, destDir, true, false);
                            }
                            onRubberBandSelected: paths => {
                                root.focusRegion("primary");
                                if (root.files) root.files.setPaneSelectedPaths(false, paths);
                            }
                        }

                        Item {
                            id: splitDivider
                            visible: root.files?.splitOpen ?? false
                            width: visible ? 6 : 0
                            height: bodyArea.height
                            z: 15

                            Rectangle {
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 1
                                color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 3
                                height: 48
                                radius: 2
                                opacity: (splitDragMouse.containsMouse || splitDragMouse.pressed) ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 130 } }
                                color: Appearance.colors.colPrimary
                            }
                            MouseArea {
                                id: splitDragMouse
                                anchors.fill: parent
                                anchors.leftMargin: -3
                                anchors.rightMargin: -3
                                hoverEnabled: true
                                cursorShape: Qt.SplitHCursor
                                property real _startRatio: 0.5
                                property real _startX: 0
                                onPressed: mouse => {
                                    _startRatio = root.files?.splitRatio ?? 0.5;
                                    _startX = mapToItem(bodyArea, mouse.x, 0).x;
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed || !root.files || bodyArea.width <= 120)
                                        return;
                                    const curX = mapToItem(bodyArea, mouse.x, 0).x;
                                    const avail = Math.max(120, bodyArea.width - splitDivider.width);
                                    root.files.setSplitRatio(_startRatio + (curX - _startX) / avail);
                                }
                                onDoubleClicked: {
                                    if (root.files)
                                        root.files.setSplitRatio(0.5);
                                }
                            }
                        }

                        OverlayFilePane {
                            id: secondaryPane
                            visible: root.files?.splitOpen ?? false
                            width: visible ? Math.max(120, bodyArea.width - primaryPane.width - splitDivider.width) : 0
                            height: bodyArea.height
                            files: root.files
                            paneDirPath: String(root.files?.secondaryPath ?? "")
                            isSecondary: true
                            splitOpen: root.files?.splitOpen ?? false
                            isActivePane: root.activeIsSecondary
                            isFocusedPane: root.focusedRegion === "secondary"
                            focusIdx: root.activeIsSecondary ? root.focusIndex : -1
                            viewMode: root.files?.viewMode ?? "grid"
                            gridIconSize: root.files?.gridIconSize ?? 72
                            listZoom: root.files?.listZoom ?? 1
                            entriesList: root.files?.secondaryEntries ?? []
                            selectedList: root.files?.secondarySelectedPaths ?? []
                            gitBadgesMap: root.files?.secondaryGitBadges ?? ({})
                            thumbMap: root.files?.thumbMap ?? ({})
                            thumbnailsEnabled: root.files?.thumbnailsEnabled ?? true
                            clipboardPaths: root.files?.clipboardPaths ?? []
                            clipboardOp: root.files?.clipboardOp ?? ""
                            sortField: root.files?.sortField ?? "name"
                            sortOrder: root.files?.sortOrder ?? "asc"
                            filterText: root.files?.filterText ?? ""
                            errorMessage: ""
                            loadingDir: Boolean(root.files?.secondaryLoadingDir)
                            iconForEntryFn: root.iconForEntry
                            onPaneFocused: root.focusRegion("secondary")
                            onSelectionRequested: (idx, toggle, range) => {
                                root.selectPaneIndex(true, idx, toggle, range);
                                root.focusedRegion = "secondary";
                            }
                            onItemActivated: entry => {
                                root.focusRegion("secondary");
                                root.activateItem(entry);
                            }
                            onContextRequested: (entry, sourceItem, localX, localY) => {
                                root.focusRegion("secondary");
                                const pt = sourceItem.mapToItem(root, localX, localY);
                                root.openContextFor(entry, pt.x, pt.y);
                            }
                            onClearSelectionRequested: {
                                root.focusRegion("secondary");
                                root.markMode = false;
                                root.focusIndex = -1;
                                if (root.files) root.files.setPaneSelectedPaths(true, []);
                            }
                            onSortRequested: field => {
                                root.focusRegion("secondary");
                                if (root.files) root.files.setSort(field);
                            }
                            onDragStarted: (entry, sourceItem, localX, localY) => root.beginOverlayFileDrag(true, entry, sourceItem, localX, localY)
                            onDragMoved: (sourceItem, localX, localY) => root.updateOverlayFileDrag(sourceItem, localX, localY)
                            onDragEnded: root.finishOverlayFileDrag()
                            onDragCanceled: root.cancelOverlayFileDrag()
                            onPathsDropped: (paths, destDir) => {
                                if (root.files) root.files.transferPaths(paths, destDir, true, false);
                            }
                            onRubberBandSelected: paths => {
                                root.focusRegion("secondary");
                                if (root.files) root.files.setPaneSelectedPaths(true, paths);
                            }
                        }
                    }

                    // Non-Vim Type-Ahead floating jump pill
                    Rectangle {
                        visible: root.typeAheadBuffer.length > 0
                        z: 28
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 12
                        height: 28
                        width: Math.max(54, typeAheadLbl.implicitWidth + 24)
                        radius: 14
                        color: Appearance.colors.colSecondaryContainer
                        border.width: 1
                        border.color: Appearance.colors.colPrimary
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol { text: "search"; iconSize: 13; color: Appearance.colors.colOnSecondaryContainer }
                            StyledText {
                                id: typeAheadLbl
                                text: root.typeAheadBuffer
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }

                // Live Transfer Progress Strip (auto-hidden when idle)
                Rectangle {
                    visible: Boolean(root.files?.transferActive)
                    Layout.fillWidth: true
                    implicitHeight: 34
                    color: Qt.alpha(Appearance.colors.colPrimaryContainer, 0.35)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        MaterialSymbol {
                            text: (root.files?.transferIsMove ?? false) ? "drive_file_move" : "file_copy"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideMiddle
                            text: String(root.files?.transferLabel ?? Translation.tr("Transferring…"))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurface
                        }
                        StyledText {
                            text: String(root.files?.transferDetail ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                        Rectangle {
                            Layout.preferredWidth: 110
                            height: 6
                            radius: 3
                            color: Appearance.colors.colLayer2
                            Rectangle {
                                height: parent.height
                                width: Math.max(6, Math.round(parent.width * Math.max(0, Math.min(1, Number(root.files?.transferFraction ?? 0)))))
                                radius: 3
                                color: Appearance.colors.colPrimary
                            }
                        }
                        RippleButton {
                            implicitHeight: 22
                            implicitWidth: 58
                            buttonRadius: 11
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.18)
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Cancel")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colError
                            }
                            onClicked: if (root.files) root.files.cancelTransfer()
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25) }

                // Bottom Status Bar (inline transient notification replaces item count temporarily)
                RowLayout {
                    visible: !root.portalActive
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    height: 34
                    spacing: 10

                    StyledText {
                        visible: (root.files?.toastMessage ?? "").length === 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideMiddle
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        text: {
                            const total = root.entries.length;
                            const nSel = root.selectedPaths.length;
                            if (nSel === 0)
                                return total + (total === 1 ? " item" : " items");
                            if (nSel === 1 && root.activeEntry)
                                return String(root.activeEntry.name) + " · " + (root.activeEntry.is_dir ? "Folder" : String(root.activeEntry.size_label));
                            return nSel + " of " + total + " chosen";
                        }
                    }

                    RowLayout {
                        visible: (root.files?.toastMessage ?? "").length > 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 8

                        Item {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: 22

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: (root.files?.toastIsError ?? false) ? Font.Medium : Font.Normal
                                color: (root.files?.toastIsError ?? false) ? Appearance.colors.colError : Appearance.colors.colOnSurface
                                text: String(root.files?.toastMessage ?? "")
                            }
                            MouseArea {
                                id: statusToastHover
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }
                            StyledToolTip {
                                useParentHover: false
                                externalHoverState: statusToastHover.containsMouse
                                text: String(root.files?.toastMessage ?? "")
                            }
                        }

                        RippleButton {
                            visible: Boolean(root.files?.toastUndoable)
                            implicitHeight: 20
                            implicitWidth: 48
                            buttonRadius: 10
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Qt.lighter(Appearance.colors.colPrimary, 1.12)
                            colRipple: Qt.alpha(Appearance.colors.colOnPrimary, 0.2)
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Undo")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                            onClicked: if (root.files) root.files.undo()
                        }
                    }

                    StyledText {
                        visible: (root.files?.activeGitBranch ?? "").length > 0
                        text: "git:" + String(root.files?.activeGitBranch ?? "")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colPrimary
                    }

                    Rectangle {
                        visible: root.files?.vimKeybindings ?? false
                        height: 18; width: 32; radius: 9
                        color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                        StyledText {
                            anchors.centerIn: parent
                            text: root._pendingVimKey.length > 0 ? (root._pendingVimKey + "…") : "VIM"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Rectangle {
                        visible: (root.files?.totalBytes ?? 0) > 0
                        Layout.preferredWidth: 44
                        height: 3
                        radius: 2
                        color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                        Rectangle {
                            height: parent.height
                            radius: 2
                            width: parent.width * Math.max(0, Math.min(1, ((root.files?.totalBytes ?? 0) - (root.files?.freeBytes ?? 0)) / Math.max(1, root.files?.totalBytes ?? 1)))
                            color: Appearance.colors.colPrimary
                        }
                    }

                    StyledText {
                        visible: (root.files?.freeLabel ?? "").length > 0
                        text: String(root.files?.freeLabel ?? "") + " free"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }

                    Slider {
                        id: zoomSlider
                        readonly property bool isListView: (root.files?.viewMode ?? "grid") === "list"
                        Layout.preferredWidth: 92
                        implicitHeight: 22
                        from: 0
                        to: isListView ? 2 : 6
                        stepSize: 1
                        snapMode: Slider.SnapAlways
                        value: isListView ? (root.files?.listZoom ?? 1) : root.closestGridStepIndex(root.files?.gridIconSize ?? 72)
                        onMoved: {
                            if (!root.files) return;
                            const step = Math.round(value);
                            if (isListView)
                                root.files.setListZoom(step);
                            else
                                root.files.setGridIconSize(root.gridZoomSteps[Math.max(0, Math.min(root.gridZoomSteps.length - 1, step))]);
                        }
                        background: Rectangle {
                            x: zoomSlider.leftPadding
                            y: zoomSlider.topPadding + zoomSlider.availableHeight / 2 - height / 2
                            width: zoomSlider.availableWidth
                            height: 4
                            radius: 2
                            color: Qt.alpha(Appearance.colors.colOnSurface, 0.14)
                            Rectangle {
                                width: Math.max(0, Math.min(parent.width, zoomSlider.visualPosition * parent.width))
                                height: parent.height
                                radius: 2
                                color: Appearance.colors.colPrimary
                            }
                        }
                        handle: Rectangle {
                            x: zoomSlider.leftPadding + zoomSlider.visualPosition * (zoomSlider.availableWidth - width)
                            y: zoomSlider.topPadding + zoomSlider.availableHeight / 2 - height / 2
                            width: 14
                            height: 14
                            radius: 7
                            color: zoomSlider.pressed
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colLayer3
                            border.width: zoomSlider.hovered || zoomSlider.pressed ? 1.5 : 1
                            border.color: zoomSlider.hovered || zoomSlider.pressed
                                ? Appearance.colors.colPrimary
                                : Qt.alpha(Appearance.colors.colOnSurface, 0.28)
                            antialiasing: true
                        }
                    }
                }

                FilesComp.AlisFilesPortalBar {
                    id: portalBar
                    hostRoot: root
                }
            }
        }

        // Right Preview Inspector Resize Splitter
        Item {
            id: inspectorSplitter
            visible: root.files?.inspectorOpen ?? false
            Layout.preferredWidth: 8
            Layout.minimumWidth: 8
            Layout.maximumWidth: 8
            Layout.fillHeight: true
            z: 20

            readonly property bool active: inspectorResizeMouse.pressed || inspectorResizeMouse.containsMouse

            Rectangle {
                anchors.centerIn: parent
                width: 3
                height: 48
                radius: 2
                opacity: inspectorSplitter.active ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 130 } }
                color: Appearance.colors.colPrimary
            }

            MouseArea {
                id: inspectorResizeMouse
                anchors.fill: parent
                anchors.leftMargin: -3
                anchors.rightMargin: -3
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SplitHCursor
                property real pressRootX: 0
                property int pressWidth: 296
                onPressed: mouse => {
                    const pt = mapToItem(root, mouse.x, 0);
                    pressRootX = pt.x;
                    pressWidth = inspectorPanel.width;
                }
                onPositionChanged: mouse => {
                    if (!pressed || !root.files)
                        return;
                    const pt = mapToItem(root, mouse.x, 0);
                    const rW = railPanel.visible ? railPanel.width : 0;
                    const maxW = Math.max(200, Math.min(560, Math.round(root.width - 360 - rW)));
                    root.files.setInspectorWidth(Math.max(200, Math.min(maxW, Math.round(pressWidth - (pt.x - pressRootX)))));
                }
                onDoubleClicked: if (root.files) root.files.setInspectorWidth(296)
            }
        }

        // 3. Externalized Right Inspector Pane (preview, properties, alisFilesCompanionTabDropArea, Companion aside)
        Loader {
            id: inspectorPanel
            active: Boolean(root.files?.inspectorOpen)
            visible: active
            asynchronous: false
            Layout.fillHeight: true
            Layout.preferredWidth: root.inspectorTargetWidth
            Layout.minimumWidth: root.inspectorTargetWidth
            Layout.maximumWidth: root.inspectorTargetWidth
            function _syncSource(): void {
                if (active && status === Loader.Null)
                    setSource(Qt.resolvedUrl("components/AlisFilesInspectorPane.qml"), { hostRoot: root });
                else if (!active)
                    source = "";
            }
            onActiveChanged: _syncSource()
            Component.onCompleted: _syncSource()
            onLoaded: propsLoadTimer.restart()
        }
    }

    function _tabTitleForInspector(): string {
        const cur = root.activePath;
        const parts = cur.split("/").filter(Boolean);
        return parts.length > 0 ? parts[parts.length - 1] : "/";
    }

    // ── Floating Portal Filter Selector Popover ──────────────────────────
    Rectangle {
        id: portalFilterMenu
        objectName: "alisFilesPortalFilterMenu"
        visible: root.portalActive && root.portalFilterMenuOpen && (root.files?.portalFilters ?? []).length > 0
        z: 55
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: inspectorPanel.visible ? (inspectorPanel.width + 20) : 20
        anchors.bottomMargin: Math.max(58, portalBar.height + 16)
        width: Math.min(280, Math.max(196, portalFilterCol.implicitWidth + 12))
        height: Math.min(260, portalFilterCol.implicitHeight + 12)
        radius: 14
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

        Flickable {
            anchors.fill: parent
            anchors.margins: 6
            contentHeight: portalFilterCol.implicitHeight
            clip: true

            ColumnLayout {
                id: portalFilterCol
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.files?.portalFilters ?? []
                    delegate: RippleButton {
                        id: fltRow
                        required property int index
                        required property var modelData
                        readonly property bool isCurrent: fltRow.index === (root.files?.portalActiveFilterIndex ?? 0)
                        Layout.fillWidth: true
                        implicitHeight: 30
                        buttonRadius: 8
                        colBackground: isCurrent
                            ? Appearance.colors.colSecondaryContainer
                            : "transparent"
                        colBackgroundHover: isCurrent
                            ? Appearance.colors.colSecondaryContainerHover
                            : Appearance.colors.colLayer1Hover
                        onClicked: {
                            root.portalFilterMenuOpen = false;
                            if (root.files)
                                root.files.setPortalFilterIndex(fltRow.index);
                            root.focusPrimarySurface();
                        }
                        contentItem: StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            width: parent.width - 14
                            elide: Text.ElideRight
                            text: (fltRow.isCurrent ? "✓  " : "    ") + String(fltRow.modelData?.name ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: fltRow.isCurrent ? Font.DemiBold : Font.Normal
                            color: fltRow.isCurrent
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnSurface
                        }
                    }
                }
            }
        }
    }

    // ── Externalized Popover Menus (Sort / Context / Drive) ────────────────
    Loader {
        id: contextMenusLoader
        anchors.fill: parent
        z: 50
        active: root.sortMenuOpen || root.contextMenuOpen || (root.driveMenuOpen && root.driveMenuTarget !== null)
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesContextMenus.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
        onLoaded: {
            if (item)
                item.inspectorWidth = Qt.binding(() => inspectorPanel.visible ? inspectorPanel.width : 0);
        }
    }

    // ── Externalized Prompt / Confirmation Modal ───────────────────────────
    // Kept warm via Loader so `alisFilesPromptInput` is ready for instant 'a'/F2/Delete
    // focus handoff and test-qml.py's a -> Esc recovery check.
    Loader {
        id: promptModalLoader
        anchors.fill: parent
        z: 60
        active: true
        visible: root.promptMode.length > 0
        asynchronous: false
        Component.onCompleted: setSource(Qt.resolvedUrl("components/AlisFilesPromptModal.qml"), { hostRoot: root })
    }

    // ── Externalized Quick Look Overlay (imports QtMultimedia lazily) ──────
    Loader {
        id: quickLookLoader
        anchors.fill: parent
        z: 70
        active: root.files?.quickLookEntry !== null && root.files?.quickLookEntry !== undefined
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesQuickLook.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }


    // ── Floating Companion Quick-Drop Dock (visible while dragging files when Companion aside isn't active) ──
    Rectangle {
        id: companionDropDock
        objectName: "alisFilesCompanionDropDock"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 24
        anchors.bottomMargin: 56
        z: 85
        visible: root.fileDragActive
            && Boolean(AlisCompanion?.available)
            && (!Boolean(root.files?.inspectorOpen) || root.activePropsTab !== "companion")
        width: dockRow.implicitWidth + 16
        height: dockRow.implicitHeight + 16
        radius: 16
        color: Qt.alpha(Appearance.colors.colLayer1, 0.96)
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

        RowLayout {
            id: dockRow
            anchors.centerIn: parent
            spacing: 8

            Rectangle {
                id: dropToChatZone
                objectName: "alisFilesDropToChatZone"
                implicitWidth: 158
                implicitHeight: 54
                radius: 12
                color: chatZoneDropArea.containsDrag
                    ? Qt.alpha(Appearance.colors.colPrimaryContainer, 0.92)
                    : Appearance.colors.colLayer2
                border.width: chatZoneDropArea.containsDrag ? 2 : 1
                border.color: chatZoneDropArea.containsDrag
                    ? Appearance.colors.colPrimary
                    : Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8
                    MaterialSymbol {
                        text: "auto_awesome"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: Translation.tr("Companion Chat")
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: Translation.tr("Attach to conversation")
                            font.pixelSize: 10
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }
                }

                DropArea {
                    id: chatZoneDropArea
                    anchors.fill: parent
                    onEntered: drag => {
                        drag.accepted = false;
                        if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0) {
                            drag.accept(Qt.CopyAction);
                            root.fileDragHoverTarget = "chat";
                        }
                    }
                    onPositionChanged: drag => {
                        drag.accepted = false;
                        if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0)
                            drag.accept(Qt.CopyAction);
                    }
                    onExited: {
                        if (root.fileDragHoverTarget === "chat")
                            root.fileDragHoverTarget = "";
                    }
                    onDropped: drop => {
                        drop.accepted = false;
                        root.fileDragHoverTarget = "";
                        const ps = root._extractDropPaths(drop);
                        if (ps.length > 0 && root.files) {
                            root.files.attachFilesToCompanionChat(ps, false);
                            root.openCompanionAside(false, false);
                            drop.accept(Qt.CopyAction);
                        }
                    }
                }
            }

            Rectangle {
                id: dropToPocketZone
                objectName: "alisFilesDropToPocketZone"
                readonly property bool hasRegularFiles: root.fileDragFilePaths.length > 0
                implicitWidth: 162
                implicitHeight: 54
                radius: 12
                opacity: hasRegularFiles ? 1.0 : 0.62
                color: pocketZoneDropArea.containsDrag
                    ? Qt.alpha(Appearance.colors.colSecondaryContainer, 0.92)
                    : Appearance.colors.colLayer2
                border.width: pocketZoneDropArea.containsDrag ? 2 : 1
                border.color: pocketZoneDropArea.containsDrag
                    ? Appearance.colors.colSecondary
                    : Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8
                    MaterialSymbol {
                        text: "inventory_2"
                        iconSize: 18
                        color: dropToPocketZone.hasRegularFiles ? Appearance.colors.colSecondary : Appearance.colors.colSubtext
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: Translation.tr("Companion Pocket")
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: dropToPocketZone.hasRegularFiles
                                ? Translation.tr("Save file reference")
                                : Translation.tr("Regular files only")
                            font.pixelSize: 10
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }
                }

                DropArea {
                    id: pocketZoneDropArea
                    anchors.fill: parent
                    enabled: dropToPocketZone.hasRegularFiles
                    onEntered: drag => {
                        drag.accepted = false;
                        if (root._extractDropFilePaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0) {
                            drag.accept(Qt.CopyAction);
                            root.fileDragHoverTarget = "pocket";
                        }
                    }
                    onPositionChanged: drag => {
                        drag.accepted = false;
                        if (root._extractDropFilePaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0)
                            drag.accept(Qt.CopyAction);
                    }
                    onExited: {
                        if (root.fileDragHoverTarget === "pocket")
                            root.fileDragHoverTarget = "";
                    }
                    onDropped: drop => {
                        drop.accepted = false;
                        root.fileDragHoverTarget = "";
                        const filePs = root._extractDropFilePaths(drop);
                        if (filePs.length > 0 && root.files) {
                            root.files.sendFilesToCompanionPocket(filePs, false);
                            root.openCompanionAside(false, true);
                            drop.accept(Qt.CopyAction);
                        }
                    }
                }
            }
        }
    }

    // ── Externalized Tool Modals (lazy-loaded on demand, sync on open) ─────
    Loader {
        id: conflictModalLoader
        objectName: "alisFilesConflictModalLoader"
        anchors.fill: parent
        z: 75
        active: Boolean(root.files?.conflictRequest)
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesConflictModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: paletteModalLoader
        objectName: "alisFilesCommandPaletteLoader"
        anchors.fill: parent
        z: 72
        active: root.paletteOpen
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesCommandPalette.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: bulkRenameModalLoader
        objectName: "alisFilesBulkRenameModalLoader"
        anchors.fill: parent
        z: 72
        active: root.bulkRenameOpen
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesBulkRenameModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: diskUsageModalLoader
        objectName: "alisFilesDiskUsageModalLoader"
        anchors.fill: parent
        z: 72
        active: root.diskUsageOpen
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesDiskUsageModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: dupFinderModalLoader
        objectName: "alisFilesDuplicateFinderModalLoader"
        anchors.fill: parent
        z: 72
        active: root.dupFinderOpen
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesDuplicateFinderModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: ocrResultModalLoader
        objectName: "alisFilesOcrModalLoader"
        anchors.fill: parent
        z: 72
        active: Boolean(root.files?.ocrResultOpen)
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesOcrModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }

    Loader {
        id: openWithModalLoader
        objectName: "alisFilesOpenWithModalLoader"
        anchors.fill: parent
        z: 72
        active: root.openWithModalOpen
        visible: active
        asynchronous: false
        function _syncSource(): void {
            if (active && status === Loader.Null)
                setSource(Qt.resolvedUrl("components/AlisFilesOpenWithModal.qml"), { hostRoot: root });
            else if (!active)
                source = "";
        }
        onActiveChanged: _syncSource()
        Component.onCompleted: _syncSource()
    }


    // ── Hidden QML Drag.Internal carrier + floating drag ghost ──
    Item {
        id: fileDragProxy
        objectName: "alisFilesDragProxy"
        x: root.fileDragX
        y: root.fileDragY
        width: 2
        height: 2
        property var dragPaths: root.fileDragPaths
        property var dragUrls: root.fileDragUrls
        property var dragFilePaths: root.fileDragFilePaths
        property var dragFileUrls: root.fileDragFileUrls
        Drag.active: root.fileDragActive
        Drag.dragType: Drag.Internal
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
        Drag.keys: ["alis-files/paths", "text/uri-list"]
        Drag.hotSpot.x: 1
        Drag.hotSpot.y: 1
    }

    Rectangle {
        id: fileDragGhost
        objectName: "alisFilesDragGhost"
        visible: root.fileDragActive
        z: 100
        x: Math.max(8, Math.min(root.width - width - 8, root.fileDragX + 14))
        y: Math.max(8, Math.min(root.height - height - 8, root.fileDragY + 14))
        width: Math.min(260, dragGhostRow.implicitWidth + 20)
        height: 32
        radius: 16
        color: Qt.alpha(Appearance.colors.colLayer1, 0.96)
        border.width: 1
        border.color: root.fileDragHoverTarget === "trash" ? Appearance.colors.colError : Appearance.colors.colPrimary

        RowLayout {
            id: dragGhostRow
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                text: root.fileDragHoverTarget === "trash" ? "delete" : root.fileDragIcon
                iconSize: 15
                color: root.fileDragHoverTarget === "trash" ? Appearance.colors.colError : Appearance.colors.colPrimary
            }
            StyledText {
                Layout.maximumWidth: 160
                text: root.fileDragLabel
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
                elide: Text.ElideMiddle
            }
            Rectangle {
                visible: root.fileDragPaths.length > 1
                height: 18
                width: Math.max(18, dragCountLbl.implicitWidth + 8)
                radius: 9
                color: Appearance.colors.colPrimary
                StyledText {
                    id: dragCountLbl
                    anchors.centerIn: parent
                    text: String(root.fileDragPaths.length)
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnPrimary
                }
            }
            Rectangle {
                visible: root.fileDragHoverTarget.length > 0
                height: 18
                width: dragHintLbl.implicitWidth + 10
                radius: 9
                color: root.fileDragHoverTarget === "trash"
                    ? Qt.alpha(Appearance.colors.colError, 0.22)
                    : Appearance.colors.colSecondaryContainer
                StyledText {
                    id: dragHintLbl
                    anchors.centerIn: parent
                    text: {
                        const t = root.fileDragHoverTarget;
                        if (t === "pocket") return Translation.tr("Pocket");
                        if (t === "trash") return Translation.tr("Trash");
                        if (t === "move") return Translation.tr("Move");
                        if (t === "copy") return Translation.tr("Copy");
                        return Translation.tr("Chat");
                    }
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: root.fileDragHoverTarget === "trash"
                        ? Appearance.colors.colError
                        : Appearance.colors.colOnSecondaryContainer
                }
            }
        }
    }
}
