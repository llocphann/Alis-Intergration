import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services as HostServices

Item {
    id: root
    property bool isOpen: false
    property bool overlayMode: true
    property bool _hostWarmed: false
    property bool loadingDir: false
    property bool primaryLoadingDir: false
    property bool secondaryLoadingDir: false
    property string _skipNextOpenLoadPane: ""

    // Navigation & listing state
    readonly property string homePath: String(Quickshell?.env?.("HOME") || "/")
    readonly property string configHomePath: String(Quickshell?.env?.("XDG_CONFIG_HOME") || (homePath + "/.config"))
    readonly property string trashPath: String(Quickshell?.env?.("XDG_DATA_HOME") || (homePath + "/.local/share")) + "/Trash/files"
    property string currentPath: homePath
    property string parentPath: ""
    property bool isTrash: false
    property var dirEntry: null
    property var entries: []
    property var tabs: [] // [{ path, title, backStack, forwardStack, split: null | { path, title, backStack, forwardStack } }]
    property int activeTab: 0
    readonly property var currentTabObj: (Array.isArray(root.tabs) && root.tabs.length > 0)
        ? root.tabs[Math.max(0, Math.min(root.activeTab, root.tabs.length - 1))]
        : null
    readonly property bool splitOpen: Boolean(root.currentTabObj && root.currentTabObj.split)
    property bool activeIsSecondary: false
    property real splitRatio: 0.5
    property string secondaryPath: homePath
    property string secondaryParentPath: ""
    property bool secondaryIsTrash: false
    property var secondaryDirEntry: null
    property var secondaryEntries: []
    property var secondarySelectedPaths: []
    property string secondaryGitBranch: ""
    property var secondaryGitBadges: ({})
    readonly property bool _useSec: Boolean(root.splitOpen && root.activeIsSecondary)
    on_UseSecChanged: root._syncLoadingDir()
    function _syncLoadingDir(): void {
        root.loadingDir = root._useSec ? root.secondaryLoadingDir : root.primaryLoadingDir;
    }
    readonly property string activePath: String((_useSec ? root.secondaryPath : root.currentPath) ?? "")
    readonly property string activeParentPath: String((_useSec ? root.secondaryParentPath : root.parentPath) ?? "")
    readonly property bool activeIsTrash: Boolean(_useSec ? root.secondaryIsTrash : root.isTrash)
    readonly property var activeDirEntry: _useSec ? root.secondaryDirEntry : root.dirEntry
    readonly property var activeEntries: _useSec ? root.secondaryEntries : root.entries
    readonly property var activeTabs: root.tabs
    readonly property int activeTabIndex: Number(root.activeTab ?? 0)
    readonly property var activeTabNode: (root.splitOpen && root.activeIsSecondary)
        ? (root.currentTabObj?.split ?? null)
        : root.currentTabObj
    readonly property var activeSelectedPaths: _useSec ? root.secondarySelectedPaths : root.selectedPaths
    readonly property string activeGitBranch: String((_useSec ? root.secondaryGitBranch : root.gitBranch) ?? "")
    readonly property var activeGitBadges: _useSec ? root.secondaryGitBadges : root.gitBadges
    property string _lastSessionJson: ""
    property var places: []
    property var bookmarks: []
    property var drives: []
    property var recentFolders: []

    // View & preference state
    property string viewMode: "grid"
    property bool showHidden: false
    property bool railOpen: true
    property bool inspectorOpen: false
    property int railWidth: 228
    property int inspectorWidth: 296
    property real inspectorPreviewRatio: 0.38
    property var propsData: null
    property bool propsLoading: false
    property string propsTargetPath: ""
    property var propsDirTotals: null
    property bool propsDirLoading: false
    property bool propsDirRequiresDemand: false
    property var propsChecksums: ({})
    property var propsChecksumBusy: ({})
    property int _propsGen: 0
    property bool dirsFirst: true
    property bool gitBadgesEnabled: true
    property bool thumbnailsEnabled: true
    property bool vimKeybindings: true
    property bool confirmPermanentDelete: true
    property string sortField: "name"
    property string sortOrder: "asc"
    property int gridIconSize: 72
    property int listZoom: 1

    // Filter / Search / Selection / Clipboard
    property string filterText: ""
    property bool recursiveSearch: false
    property bool searchBusy: false
    property var selectedPaths: []
    property var clipboardPaths: []
    property string clipboardOp: "" // "" | "copy" | "cut"

    // Git / Thumbnails / Disk / Undo / Toast
    property string gitBranch: ""
    property var gitBadges: ({})
    property var thumbMap: ({})
    readonly property var _thumbInFlight: ({})
    readonly property var _thumbPendingBatch: ({})
    property int _thumbPendingCount: 0
    readonly property int _thumbMapMaxEntries: 480
    property real totalBytes: 0
    property real freeBytes: 0
    property string freeLabel: ""
    property int trashCount: 0
    property bool canUndo: false
    property bool canRedo: false
    property string toastMessage: ""
    property bool toastUndoable: false
    property bool toastIsError: false
    property string errorMessage: ""
    property string busyDriveDevice: ""
    property string busyDriveAction: "" // "" | "mount" | "unmount" | "eject" | "repair" | "check"

    // QuickLook state inside Overlay
    property var quickLookEntry: null
    property string quickLookText: ""
    property bool quickLookLoading: false
    property bool quickLookIsDoc: false
    property int quickLookPdfPage: 1
    property int quickLookPdfPages: 1
    property string quickLookPdfImagePath: ""
    property int _quickLookGen: 0

    // Live Inspector Multi-Page Document & Text Preview state
    property string inspectorPreviewPath: ""
    property string inspectorPreviewMode: "" // "" | "doc" | "image" | "text" | "art"
    property int inspectorDocPage: 1
    property int inspectorDocPages: 1
    property string inspectorDocImagePath: ""
    property bool inspectorDocLoading: false
    property bool inspectorDocConverting: false
    property bool inspectorDocUnavailable: false
    property string inspectorTextPreview: ""
    property string _inspectorPreviewSig: ""
    property int _inspectorPreviewGen: 0
    property var _pendingOfficePreviewArgs: null

    // Transfer progress, conflict resolution, and tool modals
    property bool transferActive: false
    property int transferJobId: 0
    property bool transferIsMove: false
    property real transferFraction: 0.0
    property string transferLabel: ""
    property string transferDetail: ""
    property var conflictRequest: null

    property bool diskUsageBusy: false
    property string diskUsagePath: ""
    property var diskUsageData: null

    property bool dupFinderBusy: false
    property string dupFinderPath: ""
    property var dupFinderData: null

    property string lastOcrText: ""
    property string lastOcrSourcePath: ""
    property bool ocrResultOpen: false

    property string passwordPromptArchivePath: ""
    property bool passwordPromptIntoSubfolder: true
    property bool passwordPromptWrongPassword: false
    property int passwordPromptNonce: 0

    property var openWithApps: []
    property string openWithPath: ""

    // Portal FileChooser state (when Abyss Overlay hosts open/save picker)
    property bool portalActive: false
    property var portalRequest: null
    property var portalFilters: []
    property int portalActiveFilterIndex: 0
    property string portalSaveName: ""
    property var portalChoiceValues: ({})
    property var _portalSavedSession: null
    property bool _portalClosingInternally: false
    property bool _localPortalActive: false
    property var _localPortalCallback: null
    property int _localPortalSeq: 0

    // Daemon state
    property string binaryPath: ""
    property bool daemonReady: false
    property bool _daemonStarted: false
    property bool _live: true
    property int _reqSeq: 1
    property int _primaryListGen: 0
    property int _secondaryListGen: 0
    property int _searchGen: 0
    property int _diskUsageGen: 0
    property int _dupFinderGen: 0
    readonly property var _pendingReqs: ({})
    property int _pendingReqCount: 0
    property var _queuedCalls: []
    property string _pendingOpenPathAfterInit: ""
    property string _pendingRevealPath: ""
    readonly property string _configPath: String(Quickshell?.env?.("XDG_CONFIG_HOME") || (homePath + "/.config")) + "/alis/alis-files.json"

    function pathToFileUrl(rawPath: string): string {
        const s = String(rawPath ?? "");
        if (s.length === 0)
            return "";
        if (s.startsWith("file://"))
            return s;
        return "file://" + s.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    Component.onCompleted: {
        root.tabs = [{ path: root.homePath, title: "Home", backStack: [], forwardStack: [], split: null }];
        binaryResolver.running = true;
    }

    Component.onDestruction: {
        root._live = false;
        root._localPortalActive = false;
        root._localPortalCallback = null;
        thumbFlushTimer.stop();
        sessionSaveTimer.stop();
        prefsReloadTimer.stop();
        paneSizeSaveTimer.stop();
        toastClearTimer.stop();
        rpcTimeoutTimer.stop();
        officePreviewDebounceTimer.stop();
        root._pendingOfficePreviewArgs = null;
        root._pendingReqCount = 0;
        nexusVaultSyncTimer.stop();
        if (binaryResolver.running)
            binaryResolver.running = false;
        if (daemonProc.running)
            daemonProc.running = false;
    }

    Connections {
        target: HostServices.MemoryPressureService ?? null
        enabled: Boolean(root._live && HostServices.MemoryPressureService)
        function onPressureExceeded(): void {
            if (!root._live || root.isOpen)
                return;
            thumbFlushTimer.stop();
            for (const k in root._thumbPendingBatch)
                delete root._thumbPendingBatch[k];
            for (const k in root._thumbInFlight)
                delete root._thumbInFlight[k];
            root._thumbPendingCount = 0;
            root.thumbMap = ({});
        }
    }

    onIsOpenChanged: {
        if (root.isOpen) {
            root._hostWarmed = true;
            root.errorMessage = "";
            if (!root.daemonReady) {
                root.primaryLoadingDir = true;
                root._syncLoadingDir();
            }
            root._ensureDaemonRunning();
            if (root.daemonReady) {
                const skipPane = root._skipNextOpenLoadPane;
                root._skipNextOpenLoadPane = "";
                root._sendRpc("sync_config", {}, data => {
                    if (!data)
                        return;
                    if (Array.isArray(data.bookmarks))
                        root.bookmarks = data.bookmarks;
                    if (Array.isArray(data.recent))
                        root.recentFolders = data.recent;
                    if (typeof data.trash_count === "number")
                        root.trashCount = data.trash_count;
                    if (data.config && typeof data.config === "object") {
                        root._applyConfigJsonText(JSON.stringify(data.config));
                        if (!root.portalActive && data.config.session && typeof data.config.session === "object") {
                            const incomingJson = JSON.stringify(data.config.session);
                            if (incomingJson !== root._lastSessionJson) {
                                const prevCur = root.currentPath;
                                const prevSec = root.secondaryPath;
                                const prevSplit = root.splitOpen;
                                root._applySessionData(data.config.session, false);
                                if (root.currentPath !== prevCur)
                                    root._loadDirFor(root.currentPath, false, "primary");
                                if (root.splitOpen && (!prevSplit || root.secondaryPath !== prevSec))
                                    root._loadDirFor(root.secondaryPath, false, "secondary");
                            }
                        }
                    }
                });
                if (skipPane !== "primary")
                    root._loadDirFor(root.currentPath, false, "primary");
                if (!root.portalActive && root.splitOpen && skipPane !== "secondary")
                    root._loadDirFor(root.secondaryPath, false, "secondary");
                root._sendRpc("drives", {}, null);
            }
        } else {
            root._skipNextOpenLoadPane = "";
            root.closeQuickLook();
            root.clearInspectorPreview();
            if (root.portalActive && !root._portalClosingInternally)
                root.cancelPortalPicker();
            if (root.daemonReady) {
                root._sendRpc("watch", { pane: "primary", path: "" }, null, { silentError: true });
                root._sendRpc("watch", { pane: "secondary", path: "" }, null, { silentError: true });
                root.saveSessionNow();
            }
        }
    }

    Timer {
        id: thumbFlushTimer
        interval: 32
        repeat: false
        onTriggered: root._flushThumbBatch()
    }

    function _flushThumbBatch(): void {
        if (root._thumbPendingCount <= 0)
            return;
        const batch = root._thumbPendingBatch;
        const next = Object.assign({}, root.thumbMap);
        for (const k in batch) {
            next[k] = batch[k];
            delete batch[k];
        }
        root._thumbPendingCount = 0;
        const keys = Object.keys(next);
        if (keys.length > root._thumbMapMaxEntries) {
            const keep = Object.create(null);
            for (const e of (root.entries ?? []))
                keep[String(e?.path ?? "")] = true;
            for (const e of (root.secondaryEntries ?? []))
                keep[String(e?.path ?? "")] = true;
            let excess = keys.length - root._thumbMapMaxEntries;
            for (let i = 0; i < keys.length && excess > 0; ++i) {
                if (!keep[keys[i]]) {
                    delete next[keys[i]];
                    excess--;
                }
            }
        }
        root.thumbMap = next;
    }

    Timer {
        id: sessionSaveTimer
        interval: 250
        repeat: false
        onTriggered: root.saveSessionNow()
    }

    Timer {
        id: prefsReloadTimer
        interval: 80
        repeat: false
        onTriggered: prefsView.reload()
    }

    Timer {
        id: paneSizeSaveTimer
        interval: 180
        repeat: false
        onTriggered: root._saveConfigFields({
            rail_width: root.railWidth,
            inspector_width: root.inspectorWidth,
            inspector_preview_ratio_milli: Math.max(220, Math.min(720, Math.round(root.inspectorPreviewRatio * 1000)))
        })
    }

    Timer {
        id: nexusVaultSyncTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (!root._live)
                return;
            const nx = HostServices.AlisIntergration?.nexus ?? null;
            if (nx && nx.vaultConfigured && typeof nx.refreshVault === "function")
                nx.refreshVault();
        }
    }

    FileView {
        id: prefsView
        path: root._configPath ? ("file://" + root._configPath) : ""
        preload: true
        watchChanges: Boolean(root._live)
        printErrors: false
        onLoaded: root._applyConfigJsonText(prefsView.text())
        onFileChanged: prefsReloadTimer.restart()
        onLoadFailed: {}
    }

    function _applyConfigJsonText(raw): void {
        if (!root._live)
            return;
        try {
            const doc = JSON.parse(String(raw ?? "").trim() || "{}");
            if (!doc || typeof doc !== "object")
                return;
            const prevShowHidden = root.showHidden;
            const prevDirsFirst = root.dirsFirst;
            const prevSortField = root.sortField;
            const prevSortOrder = root.sortOrder;

            if (Array.isArray(doc.bookmarks)) {
                const nextBm = doc.bookmarks
                    .map(b => ({ name: String(b?.name ?? ""), path: String(b?.path ?? "") }))
                    .filter(b => b.path.length > 0);
                if (JSON.stringify(nextBm) !== JSON.stringify(root.bookmarks))
                    root.bookmarks = nextBm;
            }
            if (typeof doc.overlay_mode === "boolean")
                root.overlayMode = doc.overlay_mode;
            if (doc.view_mode === "list" || doc.view_mode === "grid" || doc.view_mode === "gallery")
                root.viewMode = doc.view_mode;
            if (typeof doc.show_hidden === "boolean")
                root.showHidden = doc.show_hidden;
            if (typeof doc.rail_open === "boolean")
                root.railOpen = doc.rail_open;
            if (typeof doc.rail_width === "number")
                root.railWidth = Math.max(156, Math.min(460, Math.round(doc.rail_width)));
            if (typeof doc.inspector_open_default === "boolean")
                root.inspectorOpen = doc.inspector_open_default;
            if (typeof doc.inspector_width === "number")
                root.inspectorWidth = Math.max(200, Math.min(560, Math.round(doc.inspector_width)));
            if (typeof doc.inspector_preview_ratio_milli === "number")
                root.inspectorPreviewRatio = Math.max(0.22, Math.min(0.72, doc.inspector_preview_ratio_milli / 1000.0));
            if (typeof doc.directories_first === "boolean")
                root.dirsFirst = doc.directories_first;
            if (typeof doc.git_badges === "boolean")
                root.gitBadgesEnabled = doc.git_badges;
            if (typeof doc.thumbnails_enabled === "boolean")
                root.thumbnailsEnabled = doc.thumbnails_enabled;
            if (typeof doc.vim_keybindings === "boolean")
                root.vimKeybindings = doc.vim_keybindings;
            if (typeof doc.confirm_permanent_delete === "boolean")
                root.confirmPermanentDelete = doc.confirm_permanent_delete;
            if (typeof doc.sort_field === "string")
                root.sortField = doc.sort_field;
            if (typeof doc.sort_order === "string")
                root.sortOrder = doc.sort_order;
            if (typeof doc.grid_icon_size === "number")
                root.gridIconSize = Math.max(40, Math.min(240, Math.round(doc.grid_icon_size)));
            if (typeof doc.list_zoom === "number")
                root.listZoom = Math.max(0, Math.min(2, Math.round(doc.list_zoom)));

            const listingChanged = (root.showHidden !== prevShowHidden)
                || (root.dirsFirst !== prevDirsFirst)
                || (root.sortField !== prevSortField)
                || (root.sortOrder !== prevSortOrder);
            if (listingChanged && root.isOpen && root.daemonReady && root.currentPath.length > 0)
                root.refresh();
        } catch (_e) {}
    }

    Process {
        id: binaryResolver
        command: ["/bin/sh", "-c", "command -v alis-files || echo \"$HOME/.local/bin/alis-files\""]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._live)
                    return;
                const candidate = String(text ?? "").trim().split("\n")[0]?.trim() || "";
                if (candidate.length > 0)
                    root.binaryPath = candidate;
            }
        }
    }

    function _resolveBin(): string {
        if (root.binaryPath.length > 0)
            return root.binaryPath;
        return root.homePath + "/.local/bin/alis-files";
    }

    function _ensureDaemonRunning(): void {
        if (!root._live || daemonProc.running)
            return;
        root.daemonReady = false;
        root._daemonStarted = false;
        daemonProc.command = [root._resolveBin(), "--overlay-daemon"];
        daemonProc.running = true;
    }

    function _makeTabNode(p: string): var {
        const clean = String(p ?? "").trim() || root.homePath;
        return { path: clean, title: root._tabTitleForPath(clean), backStack: [], forwardStack: [] };
    }

    function _makeTabSlot(p: string, splitPath = ""): var {
        const slot = root._makeTabNode(p);
        const sp = String(splitPath ?? "").trim();
        slot.split = sp.length > 0 ? root._makeTabNode(sp) : null;
        return slot;
    }

    function _applySessionData(sess: var, reloadListings: bool): void {
        if (!sess || typeof sess !== "object")
            return;
        root._lastSessionJson = JSON.stringify(sess);
        const built = [];
        if (Array.isArray(sess.tab_entries) && sess.tab_entries.length > 0) {
            for (const entry of sess.tab_entries) {
                const p = String(entry?.path ?? "").trim();
                if (p.length > 0)
                    built.push(root._makeTabSlot(p, String(entry?.split_path ?? "")));
            }
        } else if (Array.isArray(sess.tabs) && sess.tabs.length > 0) {
            for (const raw of sess.tabs) {
                const p = String(raw ?? "").trim();
                if (p.length > 0)
                    built.push(root._makeTabSlot(p, ""));
            }
        }
        if (built.length === 0)
            built.push(root._makeTabSlot(root.homePath, ""));

        const act = Math.max(0, Math.min(Number(sess.active_tab ?? 0), built.length - 1));
        if (!(Array.isArray(sess.tab_entries) && sess.tab_entries.length > 0) && sess.split_open === true) {
            const secTabs = Array.isArray(sess.secondary_tabs) ? sess.secondary_tabs : [];
            const secIdx = Math.max(0, Math.min(Number(sess.secondary_active_tab ?? 0), Math.max(0, secTabs.length - 1)));
            const secPath = String(secTabs[secIdx] ?? built[act].path);
            built[act].split = root._makeTabNode(secPath);
        }

        root.tabs = built;
        root.activeTab = act;
        root.currentPath = built[act].path;
        root.secondaryPath = built[act].split ? built[act].split.path : root.currentPath;

        if (typeof sess.split_ratio_milli === "number")
            root.splitRatio = Math.max(0.20, Math.min(0.80, Number(sess.split_ratio_milli) / 1000.0));
        root.activeIsSecondary = Boolean(built[act].split) && Boolean(sess.active_is_secondary);

        if (reloadListings && root.daemonReady) {
            root._loadDirFor(root.currentPath, false, "primary");
            if (root.splitOpen)
                root._loadDirFor(root.secondaryPath, false, "secondary");
        }
    }

    function saveSessionNow(): void {
        if (!root.daemonReady || root.portalActive)
            return;
        const curSlot = root.currentTabObj;
        const payload = {
            tabs: root.tabs.map(t => String(t.path)),
            active_tab: root.activeTab,
            split_open: root.splitOpen,
            split_ratio_milli: Math.max(200, Math.min(800, Math.round(root.splitRatio * 1000))),
            secondary_tabs: curSlot?.split ? [String(curSlot.split.path)] : [],
            secondary_active_tab: 0,
            active_is_secondary: root.splitOpen && root.activeIsSecondary,
            tab_entries: root.tabs.map(t => ({
                path: String(t.path),
                split_path: t.split ? String(t.split.path) : null
            }))
        };
        root._lastSessionJson = JSON.stringify(payload);
        root._sendRpc("save_session", payload, null, null);
    }

    function syncConfig(): void {
        if (!root.daemonReady)
            return;
        root._sendRpc("sync_config", {}, data => {
            if (!data)
                return;
            if (Array.isArray(data.bookmarks))
                root.bookmarks = data.bookmarks;
            if (Array.isArray(data.recent))
                root.recentFolders = data.recent;
            if (typeof data.trash_count === "number")
                root.trashCount = data.trash_count;
            if (data.config && typeof data.config === "object")
                root._applyConfigJsonText(JSON.stringify(data.config));
        }, { silentError: true });
    }

    function _sendInitRpc(): void {
        const requestedInitPath = root._pendingOpenPathAfterInit.trim();
        root.primaryLoadingDir = true;
        root._syncLoadingDir();
        const initParams = {
            async_meta: true,
            include_initial_list: true
        };
        if (requestedInitPath.length > 0)
            initParams.path = requestedInitPath;
        root._sendRpc("init", initParams, data => {
            if (!data) {
                root.primaryLoadingDir = false;
                root._syncLoadingDir();
                return;
            }
            root.daemonReady = true;
            root.places = Array.isArray(data.places) ? data.places : [];
            root.bookmarks = Array.isArray(data.bookmarks) ? data.bookmarks : [];
            if (Array.isArray(data.drives) && data.drives.length > 0)
                root.drives = data.drives;
            root.recentFolders = Array.isArray(data.recent) ? data.recent : [];
            if (typeof data.trash_count === "number")
                root.trashCount = data.trash_count;
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            if (data.config && typeof data.config === "object") {
                root._applyConfigJsonText(JSON.stringify(data.config));
                if (!root.portalActive && data.config.session && typeof data.config.session === "object")
                    root._applySessionData(data.config.session, false);
            }
            const explicitOpen = root._pendingOpenPathAfterInit.trim();
            root._pendingOpenPathAfterInit = "";
            const hasInitialList = data.initial_list && typeof data.initial_list === "object";
            const matchesExplicit = explicitOpen.length === 0
                || explicitOpen === requestedInitPath
                || (hasInitialList && String(data.initial_list.path ?? "") === explicitOpen);
            if (root.portalActive) {
                root.activeIsSecondary = false;
                root._loadDirFor(root.currentPath || root.homePath, false, "primary");
            } else if (hasInitialList && matchesExplicit) {
                if (explicitOpen.length > 0)
                    root.activeIsSecondary = false;
                root._applyListResult(data.initial_list, { pane: "primary", gen: ++root._primaryListGen });
            } else if (explicitOpen.length > 0) {
                root.activeIsSecondary = false;
                root._loadDirFor(explicitOpen, false, "primary");
            } else {
                root._loadDirFor(root.currentPath || root.homePath, false, "primary");
            }
            if (root.splitOpen)
                root._loadDirFor(root.secondaryPath || root.homePath, false, "secondary");

            // Flush calls queued before init completed in deterministic order.
            const queued = root._queuedCalls.slice();
            root._queuedCalls = [];
            for (const line of queued)
                daemonProc.write(line);
        });
    }

    Timer {
        id: rpcTimeoutTimer
        interval: 5000
        repeat: true
        running: Boolean(root._live && daemonProc.running && root._pendingReqCount > 0)
        onTriggered: {
            const now = Date.now();
            const keys = Object.keys(root._pendingReqs);
            for (let i = 0; i < keys.length; ++i) {
                const k = keys[i];
                const entry = root._pendingReqs[k];
                if (!entry)
                    continue;
                const lim = Number(entry.timeoutMs ?? 30000);
                if (now - Number(entry.startedAt ?? now) > lim) {
                    delete root._pendingReqs[k];
                    root._pendingReqCount = Math.max(0, root._pendingReqCount - 1);
                    const err = "Operation timed out (" + String(entry.cmd ?? "rpc") + ")";
                    if (entry.cmd === "search")
                        root.searchBusy = false;
                    else if (entry.cmd === "disk_usage")
                        root.diskUsageBusy = false;
                    else if (entry.cmd === "find_duplicates")
                        root.dupFinderBusy = false;
                    else if (entry.cmd === "list" || entry.cmd === "init") {
                        if (entry.meta?.pane === "secondary")
                            root.secondaryLoadingDir = false;
                        else
                            root.primaryLoadingDir = false;
                        root._syncLoadingDir();
                    }
                    if (entry.meta?.silentError !== true)
                        root.showToast(err, false, true);
                    if (typeof entry.cb === "function" && entry.cb.length >= 2) {
                        try {
                            entry.cb(null, err);
                        } catch (_e) {}
                    }
                }
            }
            if (Object.keys(root._pendingReqs).length === 0)
                root._pendingReqCount = 0;
        }
    }

    function _failAllPendingReqs(errMsg: string): void {
        root.daemonReady = false;
        root._daemonStarted = false;
        root._queuedCalls = [];
        root.busyDriveDevice = "";
        root.busyDriveAction = "";
        root.transferActive = false;
        root.searchBusy = false;
        root.diskUsageBusy = false;
        root.dupFinderBusy = false;
        root.primaryLoadingDir = false;
        root.secondaryLoadingDir = false;
        root._syncLoadingDir();
        const keys = Object.keys(root._pendingReqs);
        for (let i = 0; i < keys.length; ++i) {
            const entry = root._pendingReqs[keys[i]];
            delete root._pendingReqs[keys[i]];
            if (root._live && typeof entry?.cb === "function") {
                try {
                    entry.cb(null, errMsg);
                } catch (_e) {}
            }
        }
        root._pendingReqCount = 0;
    }

    Process {
        id: daemonProc
        running: false
        stdinEnabled: true
        property bool startObserved: false
        onRunningChanged: {
            if (daemonProc.running) {
                daemonProc.startObserved = false;
                return;
            }
            if (!daemonProc.startObserved && !root._daemonStarted) {
                root._failAllPendingReqs("Failed to start Alis Files daemon");
                if (root._live && root.isOpen) {
                    const err = String(daemonStderr.text ?? "").trim();
                    root.errorMessage = err.length > 0 ? err : "Failed to start Alis Files daemon";
                }
            }
        }
        onStarted: {
            daemonProc.startObserved = true;
            root._daemonStarted = true;
            // Sequence init strictly before queued RPCs so config/session load first.
            root._sendInitRpc();
        }
        stdout: SplitParser {
            onRead: line => root._handleDaemonLine(line)
        }
        stderr: StdioCollector {
            id: daemonStderr
        }
        onExited: (exitCode, _exitStatus) => {
            root._failAllPendingReqs("Daemon exited");
            if (!root._live)
                return;
            if (exitCode !== 0 && root.isOpen) {
                const err = String(daemonStderr.text ?? "").trim();
                root.errorMessage = err.length > 0 ? err : "Alis Files daemon stopped unexpectedly";
            }
        }
    }

    function _timeoutForCmd(cmd: string): int {
        if (cmd === "copy" || cmd === "move" || cmd === "compress" || cmd === "extract"
                || cmd === "disk_usage" || cmd === "find_duplicates"
                || cmd === "repair_drive" || cmd === "check_drive"
                || cmd === "alis_action" || cmd === "undo" || cmd === "redo") {
            return 180000;
        }
        if (cmd === "doc_preview_page")
            return 45000;
        return 30000;
    }

    function _sendRpc(cmd: string, params: var, cb: var, meta = null): void {
        const id = root._reqSeq++;
        const payload = JSON.stringify({ id: id, cmd: cmd, params: params ?? ({}) }) + "\n";
        root._pendingReqs[String(id)] = {
            cmd: cmd,
            cb: cb,
            meta: meta,
            startedAt: Date.now(),
            timeoutMs: root._timeoutForCmd(cmd)
        };
        root._pendingReqCount += 1;

        if (!daemonProc.running || !root._daemonStarted || (!root.daemonReady && cmd !== "init")) {
            if (cmd !== "init")
                root._queuedCalls = root._queuedCalls.concat([payload]);
            if (!daemonProc.running)
                root._ensureDaemonRunning();
            return;
        }
        daemonProc.write(payload);
    }

    function _handleDaemonLine(line: string): void {
        if (!root._live)
            return;
        const trimmed = String(line ?? "").trim();
        if (trimmed.length === 0)
            return;
        let msg = null;
        try {
            msg = JSON.parse(trimmed);
        } catch (_e) {
            return;
        }
        if (!msg || typeof msg !== "object")
            return;
        if (msg.event === "portal_request") {
            root._beginPortalRequest(msg.data);
            return;
        }
        if (msg.event === "portal_cancel") {
            root._handlePortalCancelEvent(msg.data);
            return;
        }
        if (msg.event === "drives_changed") {
            if (Array.isArray(msg.data?.drives))
                root.drives = msg.data.drives;
            return;
        }
        if (msg.event === "trash_count_changed") {
            if (typeof msg.data?.trash_count === "number")
                root.trashCount = msg.data.trash_count;
            return;
        }
        if (msg.event === "dir_changed") {
            if (!root.isOpen || !root.daemonReady || root.recursiveSearch)
                return;
            const pane = String(msg.data?.pane ?? "primary");
            const watchedPath = String(msg.data?.path ?? "");
            if (pane === "secondary") {
                if (root.splitOpen && (watchedPath.length === 0 || watchedPath === root.secondaryPath))
                    root._loadDirFor(root.secondaryPath, false, "secondary");
            } else if (watchedPath.length === 0 || watchedPath === root.currentPath) {
                root._loadDirFor(root.currentPath, false, "primary");
            }
            return;
        }
        if (msg.event === "transfer_progress") {
            const d = msg.data ?? ({});
            if (Boolean(d.done)) {
                root.transferActive = false;
                root.transferJobId = 0;
                root.transferFraction = 0;
                root.transferLabel = "";
                root.transferDetail = "";
            } else {
                root.transferActive = true;
                root.transferJobId = Number(d.job_id ?? 0);
                root.transferIsMove = Boolean(d.is_move);
                root.transferFraction = Math.max(0, Math.min(1, Number(d.fraction ?? 0)));
                const verb = root.transferIsMove ? "Moving" : "Copying";
                const curItem = String(d.current_item ?? "");
                const doneN = Number(d.items_done ?? 0);
                const totN = Math.max(1, Number(d.items_total ?? 1));
                root.transferLabel = curItem.length > 0 ? (verb + " " + curItem) : (verb + " files…");
                root.transferDetail = doneN + "/" + totN;
            }
            return;
        }
        if (msg.event === "state_changed") {
            const changed = Array.isArray(msg.data?.paths) ? msg.data.paths : [];
            const norm = p => String(p ?? "").replace(/\/+$/, "") || "/";
            const cur = norm(root.currentPath);
            const sec = norm(root.secondaryPath);
            let hitCur = changed.length === 0;
            let hitSec = root.splitOpen && changed.length === 0;
            const nx = HostServices.AlisIntergration?.nexus ?? null;
            const rawVault = String(nx?.configuredVaultPath ?? "").trim();
            const vaultPath = rawVault.length > 0 ? norm(rawVault.startsWith("~/") ? (root.homePath + rawVault.slice(1)) : rawVault) : "";
            let hitVault = false;
            for (const raw of changed) {
                const s = norm(raw);
                const slash = s.lastIndexOf("/");
                const parent = slash > 0 ? s.slice(0, slash) : (slash === 0 ? "/" : "");
                if (s === cur || parent === cur)
                    hitCur = true;
                if (root.splitOpen && (s === sec || parent === sec))
                    hitSec = true;
                if (vaultPath.length > 0 && (s === vaultPath || s.startsWith(vaultPath + "/")))
                    hitVault = true;
            }
            if (!hitVault && vaultPath.length > 0 && changed.length === 0) {
                if (cur === vaultPath || cur.startsWith(vaultPath + "/")
                        || (root.splitOpen && (sec === vaultPath || sec.startsWith(vaultPath + "/")))) {
                    hitVault = true;
                }
            }
            if (hitVault && nx && nx.vaultConfigured && typeof nx.refreshVault === "function")
                nexusVaultSyncTimer.restart();
            if (hitCur)
                root._loadDirFor(root.currentPath, false, "primary");
            if (hitSec)
                root._loadDirFor(root.secondaryPath, false, "secondary");
            root._sendRpc("sync_config", {}, d => {
                if (!d)
                    return;
                if (typeof d.trash_count === "number")
                    root.trashCount = d.trash_count;
                if (typeof d.can_undo === "boolean")
                    root.canUndo = d.can_undo;
                if (typeof d.can_redo === "boolean")
                    root.canRedo = d.can_redo;
                if (Array.isArray(d.bookmarks))
                    root.bookmarks = d.bookmarks;
            }, { silentError: true });
            return;
        }
        const idKey = String(msg.id ?? "");
        const handler = root._pendingReqs[idKey];
        if (handler !== undefined) {
            delete root._pendingReqs[idKey];
            root._pendingReqCount = Math.max(0, root._pendingReqCount - 1);
        }

        if (msg.ok !== true) {
            const err = String(msg.error ?? "Operation failed");
            const failCmd = handler?.cmd ?? "";
            if (failCmd === "search")
                root.searchBusy = false;
            else if (failCmd === "disk_usage")
                root.diskUsageBusy = false;
            else if (failCmd === "find_duplicates")
                root.dupFinderBusy = false;
            else if (failCmd === "list" || failCmd === "init") {
                if (handler?.meta?.pane === "secondary")
                    root.secondaryLoadingDir = false;
                else
                    root.primaryLoadingDir = false;
                root._syncLoadingDir();
            }
            if (handler?.meta?.silentError !== true)
                root.showToast(err, false, true);
            if (handler && typeof handler.cb === "function" && handler.cb.length >= 2)
                handler.cb(null, err);
            return;
        }

        const data = msg.data ?? ({});
        const cmd = handler?.cmd ?? "";
        const meta = handler?.meta ?? null;
        if (cmd === "list")
            root._applyListResult(data, meta);
        else if (cmd === "drives")
            root.drives = Array.isArray(data.drives) ? data.drives : root.drives;
        else if (cmd === "git_status")
            root._applyGitResult(data, meta);
        else if (cmd === "search")
            root._applySearchResult(data, meta);
        else if (cmd === "thumb")
            root._applyThumbResult(data);

        if (handler && typeof handler.cb === "function")
            handler.cb(data, null);
    }

    function _tabTitleForPath(p: string): string {
        if (p === root.trashPath)
            return "Trash";
        if (p === "/")
            return "/";
        if (p === root.homePath)
            return "Home";
        const parts = p.split("/").filter(Boolean);
        return parts.length > 0 ? parts[parts.length - 1] : p;
    }

    function _applyListResult(data, meta = null): void {
        const isSec = meta?.pane === "secondary";
        const expectedGen = isSec ? root._secondaryListGen : root._primaryListGen;
        if (meta && typeof meta.gen === "number" && meta.gen !== expectedGen)
            return;
        if (isSec)
            root.secondaryLoadingDir = false;
        else
            root.primaryLoadingDir = false;
        root._syncLoadingDir();
        const fallbackPath = isSec ? root.secondaryPath : root.currentPath;
        const path = String(data.path ?? fallbackPath);
        const parent = String(data.parent ?? "");
        const trashFlag = Boolean(data.is_trash);
        const dirObj = (data.dir_entry && typeof data.dir_entry === "object") ? data.dir_entry : null;
        const listArr = Array.isArray(data.entries) ? data.entries : [];

        if (typeof data.trash_count === "number")
            root.trashCount = data.trash_count;
        root.canUndo = Boolean(data.can_undo);
        root.canRedo = Boolean(data.can_redo);
        // Clear in-flight thumb markers only for the pane that reloaded so the opposite split pane keeps loading.
        const paneTag = isSec ? "secondary" : "primary";
        for (const k in root._thumbInFlight) {
            if (root._thumbInFlight[k] === paneTag || root._thumbInFlight[k] === true)
                delete root._thumbInFlight[k];
        }
        root.errorMessage = "";

        if (data.recovered_from)
            root.showToast("Folder moved or unavailable; opened " + path, false);

        const validSet = ({});
        for (const e of listArr)
            validSet[String(e.path)] = true;

        if (isSec) {
            root.secondaryPath = path;
            root.secondaryParentPath = parent;
            root.secondaryIsTrash = trashFlag;
            root.secondaryDirEntry = dirObj;
            root.secondaryEntries = listArr;
            root.secondaryGitBranch = "";
            root.secondaryGitBadges = ({});

            const t = root.tabs.slice();
            const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
            if (t.length > 0 && t[idx].split) {
                const updatedSplit = Object.assign({}, t[idx].split, { path: path, title: root._tabTitleForPath(path) });
                t[idx] = Object.assign({}, t[idx], { split: updatedSplit });
                root.tabs = t;
            }
            root.secondarySelectedPaths = root.secondarySelectedPaths.filter(p => validSet[p] === true);
        } else {
            root.currentPath = path;
            root.parentPath = parent;
            root.isTrash = trashFlag;
            root.dirEntry = dirObj;
            root.entries = listArr;
            root.totalBytes = Number(data.total_bytes ?? 0);
            root.freeBytes = Number(data.free_bytes ?? 0);
            root.freeLabel = String(data.free_label ?? "");
            root.gitBranch = "";
            root.gitBadges = ({});

            const t = root.tabs.slice();
            const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
            if (t.length > 0) {
                t[idx] = Object.assign({}, t[idx], { path: path, title: root._tabTitleForPath(path) });
                root.tabs = t;
            }
            root.selectedPaths = root.selectedPaths.filter(p => validSet[p] === true);
        }

        const revealTarget = root._pendingRevealPath.trim();
        if (revealTarget.length > 0 && validSet[revealTarget] === true) {
            root._pendingRevealPath = "";
            if (isSec && root.splitOpen)
                root.secondarySelectedPaths = [revealTarget];
            else
                root.selectedPaths = [revealTarget];
        }

        if (isSec && root._useSec) {
            root.totalBytes = Number(data.total_bytes ?? root.totalBytes);
            root.freeBytes = Number(data.free_bytes ?? root.freeBytes);
            root.freeLabel = String(data.free_label ?? root.freeLabel);
        }

        if (root.gitBadgesEnabled && !trashFlag) {
            root._sendRpc("git_status", { path: path }, null, { pane: isSec ? "secondary" : "primary" });
        }
        sessionSaveTimer.restart();
    }

    function _applyGitResult(data, meta = null): void {
        const isSec = meta?.pane === "secondary";
        const expected = isSec ? root.secondaryPath : root.currentPath;
        if (String(data.path ?? "") !== expected)
            return;
        const br = String(data.branch ?? "");
        const bg = (data.badges && typeof data.badges === "object") ? data.badges : ({});
        if (isSec) {
            root.secondaryGitBranch = br;
            root.secondaryGitBadges = bg;
        } else {
            root.gitBranch = br;
            root.gitBadges = bg;
        }
    }

    function _applySearchResult(data, meta = null): void {
        if (meta && typeof meta.gen === "number" && meta.gen !== root._searchGen)
            return;
        root.searchBusy = false;
        if (!root.recursiveSearch || String(data.query ?? "") !== root.filterText)
            return;
        if (data.cancelled === true)
            return;
        const resArr = Array.isArray(data.entries) ? data.entries : [];
        if (meta?.pane === "secondary") {
            root.secondaryEntries = resArr;
            root.secondarySelectedPaths = [];
        } else {
            root.entries = resArr;
            root.selectedPaths = [];
        }
    }

    function _applyThumbResult(data): void {
        const p = String(data.path ?? "");
        if (p.length === 0)
            return;
        delete root._thumbInFlight[p];
        const tp = String(data.thumb_path ?? "");
        if (tp.length > 0) {
            root._thumbPendingBatch[p] = tp;
            root._thumbPendingCount++;
            if (root._thumbPendingCount >= 8) {
                thumbFlushTimer.stop();
                root._flushThumbBatch();
            } else if (!thumbFlushTimer.running) {
                thumbFlushTimer.start();
            }
        }
    }

    function _activePortalFilterParams(): var {
        if (!root.portalActive || !root.portalRequest)
            return ({});
        if (Boolean(root.portalRequest.directory))
            return ({ directory_only: true });
        const filters = root._asArray(root.portalFilters);
        if (filters.length > 0 && root.portalActiveFilterIndex >= 0 && root.portalActiveFilterIndex < filters.length) {
            const flt = filters[root.portalActiveFilterIndex];
            const pats = root._asArray(flt?.patterns).map(p => (p && typeof p === "object" && typeof p.length === "number") ? root._asArray(p) : p);
            if (pats.length > 0)
                return ({ filter_patterns: pats });
        }
        return ({});
    }

    function _loadDirFor(path: string, clearSel: bool, pane: string): void {
        const isSec = pane === "secondary";
        const paneTag = isSec ? "secondary" : "primary";
        const gen = isSec ? (++root._secondaryListGen) : (++root._primaryListGen);
        const isActive = (isSec && root._useSec) || (!isSec && !root._useSec);
        if (isSec)
            root.secondaryLoadingDir = true;
        else
            root.primaryLoadingDir = true;
        root._syncLoadingDir();
        if (clearSel) {
            if (isSec) root.secondarySelectedPaths = [];
            else root.selectedPaths = [];
        }
        const rpcParams = {
            path: path,
            pane: paneTag,
            show_hidden: root.showHidden,
            sort_field: root.sortField,
            sort_order: root.sortOrder,
            dirs_first: root.dirsFirst,
            filter: (!isActive || root.recursiveSearch) ? "" : root.filterText
        };
        if (root.portalActive && !isSec) {
            const portalFlt = root._activePortalFilterParams();
            const portalPatterns = root._asArray(portalFlt.filter_patterns);
            if (portalFlt.directory_only === true)
                rpcParams.directory_only = true;
            else if (portalPatterns.length > 0)
                rpcParams.filter_patterns = portalPatterns;
        }
        root._sendRpc("list", rpcParams, null, { pane: paneTag, gen: gen });
    }

    function _loadDir(path: string, clearSel: bool): void {
        root._loadDirFor(path, clearSel, root._targetPaneName());
    }

    // ── Public Lifecycle & IPC Methods (matching NexusService API) ────────

    function open(path = ""): void {
        if (!root.overlayMode) {
            root.openWindow(path);
            return;
        }
        root.openOverlay(path);
    }

    function openOverlay(path = ""): void {
        root.overlayMode = true;
        const cleaned = String(path ?? "").trim();
        if (cleaned.length > 0) {
            if (!root.daemonReady)
                root._pendingOpenPathAfterInit = cleaned;
            else {
                if (!root.isOpen)
                    root._skipNextOpenLoadPane = root._targetPaneName();
                root.navigate(cleaned);
            }
        }
        root.isOpen = true;
    }

    function _execDetachedScoped(args, description = ""): void {
        const argv = Array.from(args ?? []).map(a => String(a ?? "")).filter(a => a.length > 0);
        if (argv.length === 0)
            return;
        const script =
            "for _v in MALLOC_CONF MALLOC_ARENA_MAX MALLOC_MMAP_THRESHOLD_ DRIRC_CONFIGDIR "
            + "QT_SCALE_FACTOR QT_SCALE_FACTOR_ROUNDING_POLICY QSG_ATLAS_WIDTH QSG_ATLAS_HEIGHT "
            + "QML_USE_GLYPHCACHE_WORKAROUND QT_ENABLE_GLYPH_CACHE_WORKAROUND; do unset \"$_v\"; done; "
            + "if [ \"${_ALIS_ORIG_MALLOC_CONF_SET:-}\" = \"1\" ] && [ -n \"${_ALIS_ORIG_MALLOC_CONF:-}\" ]; then export MALLOC_CONF=\"${_ALIS_ORIG_MALLOC_CONF}\"; fi; "
            + "if [ \"${_ALIS_ORIG_DRIRC_CONFIGDIR_SET:-}\" = \"1\" ] && [ -n \"${_ALIS_ORIG_DRIRC_CONFIGDIR:-}\" ]; then export DRIRC_CONFIGDIR=\"${_ALIS_ORIG_DRIRC_CONFIGDIR}\"; fi; "
            + "if [ -x /usr/bin/systemd-run ] && [ -S \"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/systemd/private\" ]; then "
            + "exec /usr/bin/systemd-run --user --quiet --collect --same-dir --scope --description=\"$1\" -- \"${@:2}\"; fi; "
            + "exec \"${@:2}\"";
        Quickshell.execDetached(["/usr/bin/bash", "-c", script, "alis-files-scope", String(description || "Alis Files"), ...argv]);
    }

    function openWindow(path = ""): void {
        const target = String(path ?? "").trim() || root.activePath || root.homePath;
        root._execDetachedScoped([root._resolveBin(), "--new", target], "Alis Files Window");
    }

    function popOutToWindow(path = ""): void {
        const target = String(path ?? "").trim() || root.activePath || root.homePath;
        root.close();
        root._execDetachedScoped([root._resolveBin(), "--new", target], "Alis Files Window");
    }

    function ensureDaemon(): bool {
        root._ensureDaemonRunning();
        return daemonProc.running;
    }

    function revealPath(absPath: string): void {
        const cleaned = String(absPath ?? "").trim().replace(/\/+$/, "") || "/";
        if (cleaned.length === 0) {
            root.openOverlay("");
            return;
        }
        const slash = cleaned.lastIndexOf("/");
        const baseName = slash >= 0 ? cleaned.slice(slash + 1) : cleaned;
        const parentDir = slash > 0 ? cleaned.slice(0, slash) : (slash === 0 ? "/" : root.homePath);
        if (root.overlayMode) {
            if (baseName.startsWith(".") && !root.showHidden) {
                root.showHidden = true;
                root._saveConfigFields({ show_hidden: true });
            }
            root._pendingRevealPath = cleaned;
            root.openOverlay(parentDir);
        } else {
            root._execDetachedScoped([root._resolveBin(), "--select", cleaned], "Reveal in Alis Files");
        }
    }

    function _normalizeCompanionPaths(paths): var {
        return Array.isArray(paths)
            ? paths.map(p => String(p ?? "").trim()).filter(p => p.length > 0)
            : (String(paths ?? "").trim().length > 0 ? [String(paths ?? "").trim()] : root.activeSelectedPaths.slice());
    }

    function _companionReady(requirePocket = false): bool {
        const companion = HostServices.AlisCompanion;
        if (typeof companion === "undefined" || !companion || !companion.enabled || companion.session === null) {
            root.showToast("Enable Abyss Companion first to share files", false, true);
            return false;
        }
        if (requirePocket && Config?.options?.abyss?.companion?.pocketEnabled === false) {
            root.showToast("Enable Companion Pocket first to save files", false, true);
            return false;
        }
        return true;
    }

    function sendFilesToCompanion(paths): bool {
        const list = root._normalizeCompanionPaths(paths);
        if (list.length === 0 || !root._companionReady(true))
            return false;
        HostServices.AlisCompanion.sendFiles(JSON.stringify(list));
        return true;
    }

    function attachFilesToCompanionChat(paths, openFloating = false): bool {
        const list = root._normalizeCompanionPaths(paths);
        if (list.length === 0 || !root._companionReady(false))
            return false;
        const payload = JSON.stringify(list);
        if (typeof HostServices.AlisCompanion.attachFiles === "function")
            HostServices.AlisCompanion.attachFiles(payload, openFloating);
        else
            HostServices.AlisCompanion.askWithFiles(payload, "");
        root.showToast("Attached " + list.length + (list.length === 1 ? " file" : " files") + " to Companion Chat", false);
        return true;
    }

    function sendFilesToCompanionPocket(paths, openFloating = false): bool {
        const list = root._normalizeCompanionPaths(paths);
        if (list.length === 0 || !root._companionReady(true))
            return false;
        HostServices.AlisCompanion.sendFiles(JSON.stringify(list), openFloating);
        root.showToast("Saved " + list.length + (list.length === 1 ? " file" : " files") + " to Companion Pocket", false);
        return true;
    }

    function askCompanionWithFiles(paths, promptText = ""): bool {
        const list = root._normalizeCompanionPaths(paths);
        if (list.length === 0 || !root._companionReady(false))
            return false;
        HostServices.AlisCompanion.askWithFiles(JSON.stringify(list), String(promptText ?? ""));
        return true;
    }

    function openExternalPath(absPath: string): void {
        const cleaned = String(absPath ?? "").trim();
        if (cleaned.length === 0) {
            root.openOverlay("");
            return;
        }
        if (root.overlayMode)
            root.openOverlay(cleaned);
        else
            root._execDetachedScoped([root._resolveBin(), "--select", cleaned], "Open in Alis Files");
    }

    function close(): void {
        root.isOpen = false;
    }

    function toggle(): void {
        if (root.isOpen)
            root.close();
        else if (root.overlayMode)
            root.openOverlay("");
        else
            root.openWindow("");
    }

    function setOverlayMode(enabled: bool): void {
        root.overlayMode = Boolean(enabled);
        root._saveConfigFields({ overlay_mode: root.overlayMode });
    }

    // ── XDG Portal FileChooser Mode ───────────────────────────────────────

    function _asArray(val): var {
        if (Array.isArray(val))
            return val.slice();
        if (val && typeof val === "object" && typeof val.length === "number")
            return Array.from(val);
        return [];
    }

    function openFilePicker(options, callback): bool {
        if (!root._live || typeof callback !== "function")
            return false;
        const opts = (options && typeof options === "object") ? options : ({});
        const reqId = "local-" + (++root._localPortalSeq);
        const rawStart = String(opts.startDir ?? opts.start_dir ?? "");
        const req = {
            request_id: reqId,
            kind: String(opts.kind ?? "open_file"),
            title: String(opts.title ?? "Choose files"),
            accept_label: String(opts.acceptLabel ?? opts.accept_label ?? ""),
            multiple: opts.multiple !== false,
            directory: Boolean(opts.directory),
            start_dir: rawStart.trim().length > 0 ? rawStart : root.homePath,
            select_file: String(opts.selectFile ?? opts.select_file ?? ""),
            current_name: String(opts.currentName ?? opts.current_name ?? ""),
            filters: root._asArray(opts.filters),
            active_filter_index: Number(opts.activeFilterIndex ?? opts.active_filter_index ?? 0),
            choices: root._asArray(opts.choices),
            save_files: root._asArray(opts.saveFiles ?? opts.save_files)
        };
        root._beginPortalRequest(req, callback);
        return true;
    }

    function _beginPortalRequest(req, localCallback = null): void {
        if (!req || typeof req !== "object")
            return;
        const reqId = String(req.request_id ?? "").trim();
        if (reqId.length === 0)
            return;

        if (root.portalActive && root.portalRequest && String(root.portalRequest.request_id ?? "") !== reqId) {
            if (root._localPortalActive) {
                const staleCb = root._localPortalCallback;
                root._localPortalActive = false;
                root._localPortalCallback = null;
                if (typeof staleCb === "function") {
                    try { staleCb([], true); } catch (_e) {}
                }
            } else {
                root._sendRpc("portal_respond", {
                    request_id: String(root.portalRequest.request_id),
                    response: 1
                }, null, { silentError: true });
            }
        } else if (!root.portalActive) {
            root._portalSavedSession = {
                wasOpen: (req.woke_overlay === true) ? false : root.isOpen,
                tabs: root._asArray(root.tabs),
                activeTab: root.activeTab,
                currentPath: root.currentPath,
                secondaryPath: root.secondaryPath,
                activeIsSecondary: root.activeIsSecondary,
                selectedPaths: root._asArray(root.selectedPaths),
                overlayMode: root.overlayMode,
                filterText: root.filterText,
                recursiveSearch: root.recursiveSearch
            };
        }
        root._localPortalActive = typeof localCallback === "function";
        root._localPortalCallback = root._localPortalActive ? localCallback : null;

        const flts = root._asArray(req.filters);
        const initIdx = Math.max(0, Math.min(Math.max(0, flts.length - 1), Number(req.active_filter_index ?? 0)));
        const choiceVals = ({});
        const rawChoices = root._asArray(req.choices);
        for (const ch of rawChoices) {
            const cid = String(ch?.id ?? "");
            if (cid.length === 0)
                continue;
            const opts = root._asArray(ch.options);
            if (opts.length === 0) {
                choiceVals[cid] = String(ch.initial ?? "") === "true" ? "true" : "false";
            } else {
                const optIdOf = item => {
                    if (item && typeof item === "object" && item.id !== undefined)
                        return String(item.id ?? "");
                    if (item && typeof item.length === "number" && item.length >= 1)
                        return String(item[0] ?? "");
                    return "";
                };
                const initOpt = String(ch.initial ?? "");
                const hasMatch = opts.some(item => optIdOf(item) === initOpt);
                choiceVals[cid] = hasMatch ? initOpt : optIdOf(opts[0]);
            }
        }

        const rawStartDir = String(req.start_dir ?? "");
        const startDir = rawStartDir.trim().length > 0 ? rawStartDir : root.homePath;
        const rawSelFile = String(req.select_file ?? "");
        const selFile = rawSelFile.trim().length > 0 ? rawSelFile : "";
        root.portalRequest = req;
        root.portalFilters = flts;
        root.portalActiveFilterIndex = initIdx;
        root.portalSaveName = String(req.current_name ?? "");
        root.portalChoiceValues = choiceVals;
        root.portalActive = true;
        root.overlayMode = true;
        root.activeIsSecondary = false;
        root.filterText = "";
        root.recursiveSearch = false;
        root.selectedPaths = [];
        root.tabs = [root._makeTabSlot(startDir, "")];
        root.activeTab = 0;
        root.currentPath = startDir;
        root._pendingRevealPath = selFile;

        if (root.daemonReady) {
            root._skipNextOpenLoadPane = "primary";
            root._loadDirFor(startDir, true, "primary");
        } else {
            root._pendingOpenPathAfterInit = startDir;
        }
        root.isOpen = true;
    }

    function _exitPortalMode(closeOverlay: bool): void {
        const saved = root._portalSavedSession;
        root._portalSavedSession = null;
        root._localPortalActive = false;
        root._localPortalCallback = null;
        root.portalActive = false;
        root.portalRequest = null;
        root.portalFilters = [];
        root.portalActiveFilterIndex = 0;
        root.portalSaveName = "";
        root.portalChoiceValues = ({});
        root._pendingRevealPath = "";
        root.closeQuickLook();

        if (saved && typeof saved === "object") {
            const savedTabs = root._asArray(saved.tabs);
            if (savedTabs.length > 0)
                root.tabs = savedTabs;
            root.activeTab = Number(saved.activeTab ?? 0);
            root.currentPath = String(saved.currentPath ?? root.homePath);
            root.secondaryPath = String(saved.secondaryPath ?? root.currentPath);
            root.activeIsSecondary = Boolean(saved.activeIsSecondary);
            root.filterText = String(saved.filterText ?? "");
            root.recursiveSearch = Boolean(saved.recursiveSearch);
            root.selectedPaths = root._asArray(saved.selectedPaths);
            if (typeof saved.overlayMode === "boolean")
                root.overlayMode = saved.overlayMode;
        }

        const shouldClose = closeOverlay && !(saved && saved.wasOpen === true);
        if (shouldClose && root.isOpen) {
            root._portalClosingInternally = true;
            root.isOpen = false;
            root._portalClosingInternally = false;
        }

        if (saved && typeof saved === "object" && root.isOpen && root.daemonReady && root.currentPath.length > 0) {
            root._loadDirFor(root.currentPath, false, "primary");
            if (root.splitOpen && root.secondaryPath.length > 0)
                root._loadDirFor(root.secondaryPath, false, "secondary");
        }
    }

    function _handlePortalCancelEvent(data): void {
        if (!root.portalActive)
            return;
        const incomingId = String(data?.request_id ?? "");
        const curId = String(root.portalRequest?.request_id ?? "");
        if (incomingId.length > 0 && curId.length > 0 && incomingId !== curId)
            return;
        root._exitPortalMode(true);
    }

    function setPortalFilterIndex(idx: int): void {
        const filters = root._asArray(root.portalFilters);
        if (!root.portalActive || filters.length === 0)
            return;
        const clamped = Math.max(0, Math.min(filters.length - 1, idx));
        if (root.portalActiveFilterIndex === clamped)
            return;
        root.portalActiveFilterIndex = clamped;
        root._loadDirFor(root.currentPath, false, "primary");
    }

    function setPortalChoiceValue(choiceId: string, val: string): void {
        const next = Object.assign({}, root.portalChoiceValues ?? ({}));
        next[String(choiceId ?? "")] = String(val ?? "");
        root.portalChoiceValues = next;
    }

    function checkPortalSavePaths(dir: string, names: var, singleFile: bool, cb): void {
        root._sendRpc("portal_check_paths", {
            dir: String(dir ?? ""),
            names: root._asArray(names),
            single_file: Boolean(singleFile)
        }, cb, { silentError: true });
    }

    function submitPortalSelection(paths: var): void {
        if (!root.portalActive || !root.portalRequest)
            return;
        const reqId = String(root.portalRequest.request_id ?? "");
        const isLocal = root._localPortalActive;
        const localCb = root._localPortalCallback;
        root._localPortalActive = false;
        root._localPortalCallback = null;
        const pathList = root._asArray(paths)
            .map(p => String(p ?? ""))
            .filter(p => p.trim().length > 0);
        if (!isLocal) {
            const filters = root._asArray(root.portalFilters);
            const currentFilter = (root.portalActiveFilterIndex >= 0
                && root.portalActiveFilterIndex < filters.length)
                ? filters[root.portalActiveFilterIndex]
                : null;
            const choices = [];
            const rawSubmitChoices = root._asArray(root.portalRequest.choices);
            for (const ch of rawSubmitChoices) {
                const cid = String(ch?.id ?? "");
                if (cid.length === 0)
                    continue;
                const cval = String(root.portalChoiceValues?.[cid] ?? ch.initial ?? "");
                choices.push([cid, cval]);
            }
            root._sendRpc("portal_respond", {
                request_id: reqId,
                response: 0,
                paths: pathList,
                current_filter: currentFilter,
                choices: choices
            }, null, { silentError: true });
        }
        root._exitPortalMode(true);
        if (isLocal && typeof localCb === "function") {
            try { localCb(pathList, false); } catch (_e) {}
        }
    }

    function cancelPortalPicker(): void {
        if (!root.portalActive || !root.portalRequest)
            return;
        const reqId = String(root.portalRequest.request_id ?? "");
        const isLocal = root._localPortalActive;
        const localCb = root._localPortalCallback;
        root._localPortalActive = false;
        root._localPortalCallback = null;
        if (!isLocal) {
            root._sendRpc("portal_respond", {
                request_id: reqId,
                response: 1
            }, null, { silentError: true });
        }
        root._exitPortalMode(true);
        if (isLocal && typeof localCb === "function") {
            try { localCb([], true); } catch (_e) {}
        }
    }

    // ── Split View & Pane Routing ─────────────────────────────────────────

    function _targetPaneName(): string {
        return root._useSec ? "secondary" : "primary";
    }

    function setActivePane(isSecondary: bool): void {
        const target = Boolean(isSecondary) && root.splitOpen;
        if (root.activeIsSecondary === target)
            return;
        root.activeIsSecondary = target;
        sessionSaveTimer.restart();
    }

    function switchSplitPane(): void {
        if (!root.splitOpen)
            return;
        root.setActivePane(!root.activeIsSecondary);
    }

    function setSplitOpen(enabled: bool): void {
        const next = Boolean(enabled);
        const t = root.tabs.slice();
        if (t.length === 0)
            return;
        const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
        const cur = t[idx];

        if (next) {
            if (cur.split)
                return;
            if (idx + 1 < t.length && !t[idx + 1].split) {
                const neighbor = t.splice(idx + 1, 1)[0];
                const merged = Object.assign({}, cur, { split: { path: neighbor.path, title: neighbor.title, backStack: neighbor.backStack.slice(), forwardStack: neighbor.forwardStack.slice() } });
                t[idx] = merged;
                root.tabs = t;
                root.activeIsSecondary = false;
                root.secondaryPath = merged.split.path;
                if (root.daemonReady)
                    root._loadDirFor(root.secondaryPath, true, "secondary");
            } else if (idx > 0 && !t[idx - 1].split) {
                const prev = t[idx - 1];
                const curHalf = { path: cur.path, title: cur.title, backStack: cur.backStack.slice(), forwardStack: cur.forwardStack.slice() };
                t.splice(idx, 1);
                t[idx - 1] = Object.assign({}, prev, { split: curHalf });
                root.tabs = t;
                root.activeTab = idx - 1;
                root.currentPath = prev.path;
                root.secondaryPath = curHalf.path;
                root.activeIsSecondary = true;
                if (root.daemonReady) {
                    root._loadDirFor(root.currentPath, true, "primary");
                    root._loadDirFor(root.secondaryPath, true, "secondary");
                }
            } else {
                const dupHalf = root._makeTabNode(cur.path || root.currentPath || root.homePath);
                t[idx] = Object.assign({}, cur, { split: dupHalf });
                root.tabs = t;
                root.activeIsSecondary = false;
                root.secondaryPath = dupHalf.path;
                if (root.daemonReady)
                    root._loadDirFor(root.secondaryPath, true, "secondary");
            }
        } else {
            if (!cur.split)
                return;
            const wasSec = root.activeIsSecondary;
            const rightNode = cur.split;
            const leftTab = Object.assign({}, cur, { split: null });
            const rightTab = Object.assign({}, rightNode, { split: null });
            t.splice(idx, 1, leftTab, rightTab);
            const nextIdx = wasSec ? (idx + 1) : idx;
            root.tabs = t;
            root.activeTab = nextIdx;
            root.activeIsSecondary = false;
            root.currentPath = t[nextIdx].path;
            if (root.daemonReady && wasSec)
                root._loadDirFor(root.currentPath, true, "primary");
        }
        sessionSaveTimer.restart();
    }

    function toggleSplitView(): void {
        root.setSplitOpen(!root.splitOpen);
    }

    function setSplitRatio(ratio: real): void {
        const clamped = Math.max(0.20, Math.min(0.80, Number(ratio)));
        if (Math.abs(root.splitRatio - clamped) < 0.002)
            return;
        root.splitRatio = clamped;
        sessionSaveTimer.restart();
    }

    function setPaneSelectedPaths(isSecondary: bool, paths: var): void {
        const arr = Array.isArray(paths) ? paths : [];
        if (isSecondary && root.splitOpen)
            root.secondarySelectedPaths = arr;
        else
            root.selectedPaths = arr;
    }

    // ── Navigation & Tabs ─────────────────────────────────────────────────

    function navigate(path: string): void {
        const dest = String(path ?? "").trim() || root.homePath;
        const isSec = root._useSec;
        const t = root.tabs.slice();
        const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
        if (t.length > 0) {
            if (isSec && t[idx].split) {
                const cur = t[idx].split;
                if (cur.path !== dest) {
                    const bs = cur.backStack.slice();
                    bs.push(cur.path);
                    const nextSec = { path: dest, title: root._tabTitleForPath(dest), backStack: bs, forwardStack: [] };
                    t[idx] = Object.assign({}, t[idx], { split: nextSec });
                    root.tabs = t;
                }
            } else if (t[idx].path !== dest) {
                const cur = t[idx];
                const bs = cur.backStack.slice();
                bs.push(cur.path);
                t[idx] = Object.assign({}, cur, { path: dest, title: root._tabTitleForPath(dest), backStack: bs, forwardStack: [] });
                root.tabs = t;
            }
        }
        root.filterText = "";
        root.recursiveSearch = false;
        root._loadDirFor(dest, true, isSec ? "secondary" : "primary");
    }

    function goBack(): void {
        const isSec = root._useSec;
        const t = root.tabs.slice();
        const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
        if (t.length === 0)
            return;
        const cur = (isSec && t[idx].split) ? t[idx].split : t[idx];
        if (!cur || cur.backStack.length === 0)
            return;
        const bs = cur.backStack.slice();
        const prev = bs.pop();
        const fs = cur.forwardStack.slice();
        fs.push(cur.path);
        const updatedNode = { path: prev, title: root._tabTitleForPath(prev), backStack: bs, forwardStack: fs };
        if (isSec && t[idx].split)
            t[idx] = Object.assign({}, t[idx], { split: updatedNode });
        else
            t[idx] = Object.assign({}, t[idx], updatedNode);
        root.tabs = t;
        root._loadDirFor(prev, true, isSec ? "secondary" : "primary");
    }

    function goForward(): void {
        const isSec = root._useSec;
        const t = root.tabs.slice();
        const idx = Math.max(0, Math.min(root.activeTab, t.length - 1));
        if (t.length === 0)
            return;
        const cur = (isSec && t[idx].split) ? t[idx].split : t[idx];
        if (!cur || cur.forwardStack.length === 0)
            return;
        const fs = cur.forwardStack.slice();
        const next = fs.pop();
        const bs = cur.backStack.slice();
        bs.push(cur.path);
        const updatedNode = { path: next, title: root._tabTitleForPath(next), backStack: bs, forwardStack: fs };
        if (isSec && t[idx].split)
            t[idx] = Object.assign({}, t[idx], { split: updatedNode });
        else
            t[idx] = Object.assign({}, t[idx], updatedNode);
        root.tabs = t;
        root._loadDirFor(next, true, isSec ? "secondary" : "primary");
    }

    function goParent(): void {
        const p = root.activeParentPath;
        if (p.length > 0 && p !== root.activePath)
            root.navigate(p);
    }

    function refresh(): void {
        root._loadDirFor(root.currentPath, false, "primary");
        if (root.splitOpen)
            root._loadDirFor(root.secondaryPath, false, "secondary");
        root._sendRpc("drives", {}, null);
    }

    function newTab(path = ""): void {
        const p = String(path ?? "").trim() || root.activePath || root.homePath;
        const t = root.tabs.slice();
        t.push(root._makeTabSlot(p, ""));
        root.tabs = t;
        root.activeTab = t.length - 1;
        root.activeIsSecondary = false;
        root._loadDirFor(p, true, "primary");
    }

    function switchTab(idx: int, focusSecondary = false): void {
        const t = root.tabs;
        if (idx < 0 || idx >= t.length)
            return;
        const slot = t[idx];
        const hasSplit = Boolean(slot.split);
        root.activeTab = idx;
        root.activeIsSecondary = Boolean(focusSecondary) && hasSplit;
        root.filterText = "";
        root.recursiveSearch = false;
        root._loadDirFor(slot.path, true, "primary");
        if (hasSplit)
            root._loadDirFor(slot.split.path, true, "secondary");
        sessionSaveTimer.restart();
    }

    function nextTab(): void {
        if (root.tabs.length > 1)
            root.switchTab((root.activeTab + 1) % root.tabs.length, false);
    }

    function prevTab(): void {
        if (root.tabs.length > 1)
            root.switchTab((root.activeTab - 1 + root.tabs.length) % root.tabs.length, false);
    }

    property var closedTabs: []
    property bool _reopenTabInFlight: false

    function _pushClosedTab(path: string): void {
        const clean = String(path ?? "").trim();
        if (!clean)
            return;
        const next = Array.isArray(root.closedTabs) ? root.closedTabs.slice() : [];
        next.push(clean);
        if (next.length > 20)
            next.splice(0, next.length - 20);
        root.closedTabs = next;
    }

    function reopenClosedTab(): bool {
        if (root._reopenTabInFlight)
            return true;
        const stack = Array.isArray(root.closedTabs) ? root.closedTabs.slice() : [];
        if (stack.length === 0) {
            root.showToast("No recently closed tabs", false);
            return false;
        }
        if (root.daemonReady) {
            // Validate candidates in the daemon so deleted folders are skipped (parity with GTK4 window).
            root._reopenTabInFlight = true;
            root.closedTabs = [];
            root._sendRpc("resolve_reopen_tab", { paths: stack }, (data, err) => {
                root._reopenTabInFlight = false;
                if (err || !data) {
                    const fallback = stack.slice();
                    const p = String(fallback.pop() ?? "").trim();
                    root.closedTabs = fallback.concat(Array.isArray(root.closedTabs) ? root.closedTabs : []).slice(-20);
                    if (p)
                        root.newTab(p);
                    else
                        root.showToast("No recently closed tabs", false);
                    return;
                }
                const rem = Array.isArray(data.remaining) ? data.remaining.map(x => String(x)) : [];
                const newer = Array.isArray(root.closedTabs) ? root.closedTabs : [];
                root.closedTabs = rem.concat(newer).slice(-20);
                const resolved = String(data.path ?? "").trim();
                if (resolved)
                    root.newTab(resolved);
                else
                    root.showToast("No recently closed tabs", false);
            }, { silentError: true });
            return true;
        }
        const path = String(stack.pop() ?? "").trim();
        root.closedTabs = stack;
        if (!path)
            return false;
        root.newTab(path);
        return true;
    }

    function closeTabHalf(idx: int, side: string): void {
        const t = root.tabs.slice();
        if (idx < 0 || idx >= t.length || !t[idx].split)
            return;
        const slot = t[idx];
        root._pushClosedTab(side === "left" ? String(slot.path ?? "") : String(slot.split?.path ?? ""));
        if (side === "left") {
            const rightNode = slot.split;
            t[idx] = Object.assign({}, rightNode, { split: null });
        } else {
            t[idx] = Object.assign({}, slot, { split: null });
        }
        root.tabs = t;
        if (idx === root.activeTab) {
            root.activeIsSecondary = false;
            root.currentPath = t[idx].path;
            root._loadDirFor(t[idx].path, true, "primary");
        }
        sessionSaveTimer.restart();
    }

    function closeTab(idx: int): void {
        if (idx < 0 || idx >= root.tabs.length)
            return;
        if (idx === root.activeTab && root.splitOpen) {
            root.closeTabHalf(idx, root.activeIsSecondary ? "right" : "left");
            return;
        }
        if (root.tabs.length <= 1)
            return;
        const t = root.tabs.slice();
        const removed = t[idx];
        if (removed?.split?.path)
            root._pushClosedTab(String(removed.split.path));
        root._pushClosedTab(String(removed?.path ?? ""));
        t.splice(idx, 1);
        const curActive = root.activeTab;
        const nextIdx = Math.max(0, Math.min(idx < curActive ? curActive - 1 : curActive, t.length - 1));
        root.tabs = t;
        root.activeTab = nextIdx;
        const nextSlot = t[nextIdx];
        root.activeIsSecondary = false;
        root._loadDirFor(nextSlot.path, true, "primary");
        if (nextSlot.split)
            root._loadDirFor(nextSlot.split.path, true, "secondary");
        sessionSaveTimer.restart();
    }

    // ── View & Filter & Preferences ───────────────────────────────────────

    function _saveConfigFields(fields: var): void {
        if (root.daemonReady)
            root._sendRpc("save_config", fields, null);
    }

    function setViewMode(mode: string): void {
        if (root.viewMode === mode)
            return;
        root.viewMode = mode;
        root._saveConfigFields({ view_mode: mode });
    }

    function setSort(field: string): void {
        if (root.sortField === field)
            root.sortOrder = root.sortOrder === "asc" ? "desc" : "asc";
        else {
            root.sortField = field;
            root.sortOrder = "asc";
        }
        root._saveConfigFields({ sort_field: root.sortField, sort_order: root.sortOrder });
        root.refresh();
    }

    function toggleDirsFirst(): void {
        root.dirsFirst = !root.dirsFirst;
        root._saveConfigFields({ directories_first: root.dirsFirst });
        root.refresh();
    }

    function toggleHidden(): void {
        root.showHidden = !root.showHidden;
        root._saveConfigFields({ show_hidden: root.showHidden });
        root.refresh();
    }

    function toggleRail(): void {
        root.railOpen = !root.railOpen;
        root._saveConfigFields({ rail_open: root.railOpen });
    }

    function toggleInspector(): void {
        root.setInspectorOpen(!root.inspectorOpen);
    }

    function setInspectorOpen(open: bool): void {
        const next = Boolean(open);
        if (root.inspectorOpen === next)
            return;
        root.inspectorOpen = next;
        if (!next)
            root.clearInspectorPreview();
        root._saveConfigFields({ inspector_open_default: root.inspectorOpen });
    }

    function setRailWidth(px: int): void {
        const clamped = Math.max(156, Math.min(460, Math.round(px)));
        if (root.railWidth === clamped)
            return;
        root.railWidth = clamped;
        paneSizeSaveTimer.restart();
    }

    function setInspectorWidth(px: int): void {
        const clamped = Math.max(200, Math.min(560, Math.round(px)));
        if (root.inspectorWidth === clamped)
            return;
        root.inspectorWidth = clamped;
        paneSizeSaveTimer.restart();
    }

    function setInspectorPreviewRatio(ratio: real): void {
        const clamped = Math.max(0.22, Math.min(0.72, Number(ratio)));
        if (Math.abs(root.inspectorPreviewRatio - clamped) < 0.002)
            return;
        root.inspectorPreviewRatio = clamped;
        paneSizeSaveTimer.restart();
    }

    function _isHeavyRootDir(path: string): bool {
        const raw = String(path ?? "").trim();
        if (raw.length === 0)
            return false;
        const norm = raw.length > 1 ? raw.replace(/\/+$/, "") : raw;
        if (["/", "/usr", "/var", "/opt", "/srv", "/proc", "/sys", "/dev", "/run", "/mnt", "/media"].includes(norm))
            return true;
        const home = String(root.homePath ?? "").trim();
        const homeNorm = home.length > 1 ? home.replace(/\/+$/, "") : home;
        return homeNorm.length > 0 && norm === homeNorm;
    }

    function requestPropsDirSize(): void {
        const clean = String(root.propsTargetPath ?? "").trim();
        if (clean.length === 0 || root.propsDirLoading)
            return;
        const seq = root._propsGen;
        root.propsDirRequiresDemand = false;
        root.propsDirLoading = true;
        root._sendRpc("properties_dir_size", { path: clean }, (d2, e2) => {
            if (seq !== root._propsGen)
                return;
            root.propsDirLoading = false;
            if (!e2 && d2 && !d2.cancelled)
                root.propsDirTotals = d2;
        }, { silentError: true });
    }

    function loadProperties(path: string, gitStatus: string): void {
        const clean = String(path ?? "").trim();
        const seq = ++root._propsGen;
        if (clean.length === 0) {
            root.propsTargetPath = "";
            root.propsData = null;
            root.propsLoading = false;
            root.propsDirTotals = null;
            root.propsDirLoading = false;
            root.propsDirRequiresDemand = false;
            root.propsChecksums = ({});
            root.propsChecksumBusy = ({});
            return;
        }
        root.propsTargetPath = clean;
        root.propsLoading = true;
        root.propsDirTotals = null;
        root.propsDirLoading = false;
        root.propsDirRequiresDemand = false;
        root.propsChecksums = ({});
        root.propsChecksumBusy = ({});

        const gs = String(gitStatus ?? "").trim();
        root._sendRpc("properties", {
            path: clean,
            git_status: gs.length > 0 ? gs : null
        }, (data, err) => {
            if (seq !== root._propsGen)
                return;
            root.propsLoading = false;
            if (err || !data?.properties) {
                root.propsData = null;
                return;
            }
            root.propsData = data.properties;
            if (Boolean(data.properties.is_dir) && !Boolean(data.properties.is_broken_symlink)) {
                if (root._isHeavyRootDir(clean)) {
                    root.propsDirRequiresDemand = true;
                } else {
                    root.propsDirLoading = true;
                    root._sendRpc("properties_dir_size", { path: clean }, (d2, e2) => {
                        if (seq !== root._propsGen)
                            return;
                        root.propsDirLoading = false;
                        if (!e2 && d2 && !d2.cancelled)
                            root.propsDirTotals = d2;
                    }, { silentError: true });
                }
            }
        }, { silentError: true });
    }

    function setItemPermissions(path: string, mode: int): void {
        const target = String(path ?? "").trim();
        if (target.length === 0)
            return;
        const seq = root._propsGen;
        root._sendRpc("set_permissions", { path: target, mode: mode }, (data, err) => {
            if (err)
                return;
            if (seq === root._propsGen && data?.properties) {
                const prevGit = root.propsData?.git_status ?? null;
                const nextProps = Object.assign({}, data.properties);
                if (prevGit && !nextProps.git_status)
                    nextProps.git_status = prevGit;
                root.propsData = nextProps;
            }
            root.refresh();
        });
    }

    function setDefaultApp(mimeType: string, appId: string, appName: string): void {
        const mime = String(mimeType ?? "").trim();
        const aid = String(appId ?? "").trim();
        if (mime.length === 0 || aid.length === 0)
            return;
        root._sendRpc("set_default_app", { mime_type: mime, app_id: aid }, (_data, err) => {
            if (err)
                return;
            if (root.propsData && String(root.propsData.mime_type ?? "") === mime) {
                root.propsData = Object.assign({}, root.propsData, {
                    default_app_id: aid,
                    default_app_name: String(appName ?? aid)
                });
            }
            root.showToast("Default app set to " + String(appName ?? aid), false);
        });
    }

    function computeChecksum(path: string, algo: string): void {
        const target = String(path ?? "").trim();
        const key = String(algo ?? "").toLowerCase();
        if (target.length === 0 || key.length === 0)
            return;
        const seq = root._propsGen;
        const busy0 = Object.assign({}, root.propsChecksumBusy);
        busy0[key] = true;
        root.propsChecksumBusy = busy0;
        root._sendRpc("checksum", { path: target, algo: key }, (data, err) => {
            if (seq !== root._propsGen)
                return;
            const busy1 = Object.assign({}, root.propsChecksumBusy);
            busy1[key] = false;
            root.propsChecksumBusy = busy1;
            if (err)
                return;
            if (data?.digest) {
                const sums = Object.assign({}, root.propsChecksums);
                sums[key] = String(data.digest);
                root.propsChecksums = sums;
            }
        });
    }

    function setGridIconSize(px: int): void {
        const clamped = Math.max(40, Math.min(240, Math.round(px)));
        if (root.gridIconSize === clamped)
            return;
        root.gridIconSize = clamped;
        root._saveConfigFields({ grid_icon_size: clamped });
    }

    function setListZoom(level: int): void {
        const clamped = Math.max(0, Math.min(2, Math.round(level)));
        if (root.listZoom === clamped)
            return;
        root.listZoom = clamped;
        root._saveConfigFields({ list_zoom: clamped });
    }

    function setFilter(text: string, recursive: bool): void {
        root.filterText = String(text ?? "");
        root.recursiveSearch = Boolean(recursive);
        const targetPane = root._targetPaneName();
        if (root.recursiveSearch && root.filterText.trim().length > 0) {
            const sgen = ++root._searchGen;
            root.searchBusy = true;
            const searchParams = {
                path: root.activePath,
                query: root.filterText.trim(),
                show_hidden: root.showHidden,
                max_results: 300
            };
            if (root.portalActive && targetPane === "primary") {
                const portalFlt = root._activePortalFilterParams();
                const portalPatterns = root._asArray(portalFlt.filter_patterns);
                if (portalFlt.directory_only === true)
                    searchParams.directory_only = true;
                else if (portalPatterns.length > 0)
                    searchParams.filter_patterns = portalPatterns;
            }
            root._sendRpc("search", searchParams, null, { pane: targetPane, gen: sgen });
        } else {
            root._searchGen++;
            root.searchBusy = false;
            root._loadDirFor(root.activePath, false, targetPane);
        }
    }

    // ── File Operations ───────────────────────────────────────────────────

    function copyPaths(paths: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) return;
        root.clipboardPaths = arr.slice();
        root.clipboardOp = "copy";
        root._sendRpc("clipboard_set", { paths: arr, is_cut: false }, null, { silentError: true });
        root.showToast("Copied " + arr.length + " item(s)", false);
    }

    function cutPaths(paths: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) return;
        root.clipboardPaths = arr.slice();
        root.clipboardOp = "cut";
        root._sendRpc("clipboard_set", { paths: arr, is_cut: true }, null, { silentError: true });
        root.showToast("Cut " + arr.length + " item(s)", false);
    }

    function paste(): void {
        const dest = root.activePath;
        // Prefer live Wayland system clipboard so copies from GTK4/browsers/other apps paste cleanly.
        root._sendRpc("clipboard_get", {}, (data, err) => {
            let sources = [];
            let isMove = false;
            let clearInternal = false;
            if (!err && data && Array.isArray(data.paths) && data.paths.length > 0) {
                sources = data.paths.slice();
                isMove = Boolean(data.is_cut);
                clearInternal = isMove;
            } else if (root.clipboardPaths.length > 0) {
                sources = root.clipboardPaths.slice();
                isMove = root.clipboardOp === "cut";
                clearInternal = isMove;
            }
            if (sources.length === 0) {
                root.showToast("Clipboard is empty", false);
                return;
            }
            root.transferPaths(sources, dest, isMove, clearInternal);
        }, { silentError: true });
    }

    function transferPaths(sources: var, destDir: string, isMove: bool, clearClipboard = false): void {
        const arr = Array.isArray(sources) ? sources.map(p => String(p ?? "")).filter(p => p.length > 0) : [];
        const dest = String(destDir ?? "").trim();
        if (arr.length === 0 || dest.length === 0)
            return;
        if (dest === root.trashPath) {
            root.trashPaths(arr);
            return;
        }
        root._sendRpc("check_conflicts", {
            paths: arr,
            dest_dir: dest,
            is_move: Boolean(isMove)
        }, (data, err) => {
            if (err)
                return;
            const conflicts = Array.isArray(data?.conflicts) ? data.conflicts : [];
            if (conflicts.length > 0) {
                root.conflictRequest = {
                    isMove: Boolean(isMove),
                    sources: arr,
                    destDir: dest,
                    conflicts: conflicts,
                    index: 0,
                    decisions: ({}),
                    clearClipboard: Boolean(clearClipboard)
                };
            } else {
                root._executeTransfer(arr, dest, Boolean(isMove), "keep_both", ({}), Boolean(clearClipboard));
            }
        });
    }

    function resolveConflictStep(policy: string, applyAll: bool): void {
        const req = root.conflictRequest;
        if (!req || !Array.isArray(req.conflicts))
            return;
        const pol = String(policy ?? "keep_both");
        const nextDecisions = Object.assign({}, req.decisions);
        const idx = Number(req.index ?? 0);
        if (applyAll) {
            for (let i = idx; i < req.conflicts.length; ++i) {
                const src = String(req.conflicts[i]?.source ?? "");
                if (src.length > 0)
                    nextDecisions[src] = pol;
            }
            root.conflictRequest = null;
            root._executeTransfer(req.sources, req.destDir, req.isMove, pol, nextDecisions, req.clearClipboard);
            return;
        }
        const curSrc = String(req.conflicts[idx]?.source ?? "");
        if (curSrc.length > 0)
            nextDecisions[curSrc] = pol;
        if (idx + 1 >= req.conflicts.length) {
            root.conflictRequest = null;
            root._executeTransfer(req.sources, req.destDir, req.isMove, "keep_both", nextDecisions, req.clearClipboard);
        } else {
            root.conflictRequest = Object.assign({}, req, {
                index: idx + 1,
                decisions: nextDecisions
            });
        }
    }

    function cancelConflictRequest(): void {
        root.conflictRequest = null;
    }

    function _executeTransfer(sources: var, destDir: string, isMove: bool, defaultPolicy: string, decisions: var, clearClipboard: bool): void {
        const cmd = isMove ? "move" : "copy";
        root._sendRpc(cmd, {
            paths: sources,
            dest_dir: destDir,
            conflict_policy: defaultPolicy,
            conflict_decisions: decisions
        }, (data, err) => {
            root.transferActive = false;
            if (err)
                return;
            if (isMove && clearClipboard) {
                root.clipboardPaths = [];
                root.clipboardOp = "";
                root._sendRpc("clipboard_set", { clear: true }, null, { silentError: true });
            }
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Done"), root.canUndo);
        });
    }

    function cancelTransfer(): void {
        root._sendRpc("cancel_transfer", root.transferJobId > 0 ? { job_id: root.transferJobId } : {}, null, { silentError: true });
        root.transferLabel = "Cancelling transfer…";
    }

    function trashPaths(paths: var, onDone = null): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) return;
        root._sendRpc("trash", { paths: arr }, (data, err) => {
            if (err) {
                root.refresh();
                if (typeof onDone === "function")
                    onDone(null, err);
                return;
            }
            root.trashCount = Number(data.trash_count ?? root.trashCount);
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            const hasErrors = Boolean(data.is_error) || (Array.isArray(data.errors) && data.errors.length > 0);
            root.showToast(String(data.message ?? "Moved to Trash"), root.canUndo, hasErrors);
            if (typeof onDone === "function")
                onDone(data, null);
        });
    }

    function deletePaths(paths: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) return;
        root._sendRpc("delete_permanent", { paths: arr }, (data, err) => {
            if (err) {
                root.refresh();
                return;
            }
            root.trashCount = Number(data.trash_count ?? root.trashCount);
            root.refresh();
            const hasErrors = Boolean(data.is_error) || (Array.isArray(data.errors) && data.errors.length > 0);
            root.showToast(String(data.message ?? "Deleted permanently"), false, hasErrors);
        });
    }

    function restorePaths(paths: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) return;
        root._sendRpc("restore", { paths: arr }, (data, err) => {
            if (err) {
                root.refresh();
                return;
            }
            root.trashCount = Number(data.trash_count ?? root.trashCount);
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Restored"), root.canUndo);
        });
    }

    function emptyTrash(): void {
        root._sendRpc("empty_trash", {}, (data, err) => {
            if (err) {
                root.refresh();
                return;
            }
            root.trashCount = Number(data.trash_count ?? 0);
            root.refresh();
            const hasErrors = Boolean(data.is_error) || (Array.isArray(data.errors) && data.errors.length > 0);
            root.showToast(String(data.message ?? "Trash emptied"), false, hasErrors);
        });
    }

    function renamePath(path: string, newName: string): void {
        root._sendRpc("rename", { path: path, new_name: newName }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo ?? true);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Renamed"), root.canUndo);
        });
    }

    function createFolder(name: string): void {
        root._sendRpc("mkdir", { dir: root.activePath, name: name }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo ?? true);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Created folder"), root.canUndo);
        });
    }

    function createFile(name: string): void {
        root._sendRpc("mkfile", { dir: root.activePath, name: name }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo ?? true);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Created file"), root.canUndo);
        });
    }

    function createEntry(spec: string): void {
        const clean = String(spec ?? "").trim().replace(/\/+$/, "");
        root._sendRpc("create", { dir: root.activePath, name: spec }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo ?? true);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            const isDir = Boolean(data?.is_dir);
            const fallback = isDir ? ("Created folder '" + clean + "'") : ("Created '" + clean + "'");
            root.showToast(String(data?.message ?? fallback), root.canUndo);
        });
    }

    function undo(): void {
        root._sendRpc("undo", {}, (data, err) => {
            if (err) return;
            root.trashCount = Number(data.trash_count ?? root.trashCount);
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Undid action"), false);
        });
    }

    function redo(): void {
        root._sendRpc("redo", {}, (data, err) => {
            if (err) return;
            root.trashCount = Number(data.trash_count ?? root.trashCount);
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Redid action"), root.canUndo);
        });
    }

    function extractArchive(path: string, intoSubfolder: bool, password = ""): void {
        const cleanPass = String(password ?? "");
        const params = { path: path, into_subfolder: intoSubfolder };
        if (cleanPass.length > 0)
            params.password = cleanPass;
        root.showToast("Extracting archive…", false);
        root._sendRpc("extract", params, (data, err) => {
            if (err) {
                if (String(err).indexOf("PASSWORD_REQUIRED:") !== -1) {
                    root.passwordPromptArchivePath = String(path ?? "");
                    root.passwordPromptIntoSubfolder = Boolean(intoSubfolder);
                    root.passwordPromptWrongPassword = cleanPass.length > 0;
                    root.passwordPromptNonce += 1;
                    root.errorMessage = "";
                }
                return;
            }
            root.passwordPromptArchivePath = "";
            root.passwordPromptWrongPassword = false;
            root.canUndo = Boolean(data.can_undo ?? intoSubfolder);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Extracted"), intoSubfolder && root.canUndo);
        }, { silentError: cleanPass.length === 0 });
    }

    function cancelPasswordPrompt(): void {
        root.passwordPromptArchivePath = "";
        root.passwordPromptWrongPassword = false;
    }

    function compressPaths(paths: var, name: string, fmt: string, password = ""): void {
        const cleanPass = String(password ?? "");
        const params = {
            paths: paths,
            dest_dir: root.activePath,
            name: name,
            format: fmt
        };
        if (cleanPass.length > 0)
            params.password = cleanPass;
        root.showToast("Compressing…", false);
        root._sendRpc("compress", params, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo ?? true);
            root.canRedo = Boolean(data.can_redo);
            root.refresh();
            root.showToast(String(data.message ?? "Archive created"), root.canUndo);
        });
    }

    function connectServer(uri: string): void {
        const clean = String(uri ?? "").trim();
        if (clean.length === 0)
            return;
        root.showToast("Connecting to server…", false);
        root._sendRpc("connect_server", { uri: clean }, (data, err) => {
            if (err || !data)
                return;
            const mp = String(data.mount_point ?? "").trim();
            if (Array.isArray(data.drives))
                root.drives = data.drives;
            if (mp.length > 0)
                root.navigate(mp);
            root.showToast(String(data.message ?? "Connected to server"), false);
        });
    }

    function openExternal(path: string): void {
        root._sendRpc("open", { path: path }, null);
    }

    function executeFile(path: string): void {
        root._sendRpc("execute", { path: path }, (data, err) => {
            if (err)
                return;
            root.showToast(String(data.message ?? "Executed"), false);
        });
    }

    function executeInTerminal(path: string): void {
        root._sendRpc("execute_in_terminal", { path: path }, (data, err) => {
            if (err)
                return;
            root.showToast(String(data.message ?? "Executing in terminal"), false);
        });
    }

    function runAlisAction(action: string, paths: var): void {
        root._sendRpc("alis_action", { action: action, paths: paths }, (data, err) => {
            if (err) return;
            root.showToast(String(data.message ?? "Done"), false);
        });
    }

    function addBookmark(path: string): void {
        root._sendRpc("bookmark_add", { path: path }, (data, err) => {
            if (err) return;
            root.bookmarks = Array.isArray(data.bookmarks) ? data.bookmarks : root.bookmarks;
            if (data.added)
                root.showToast("Added bookmark", false);
        });
    }

    function removeBookmark(path: string): void {
        root._sendRpc("bookmark_remove", { path: path }, (data, err) => {
            if (err) return;
            root.bookmarks = Array.isArray(data.bookmarks) ? data.bookmarks : root.bookmarks;
            root.showToast("Removed bookmark", false);
        });
    }

    function _evacuateDrivePanes(mp: string): void {
        if (!mp || mp.length === 0)
            return;
        const prefix = mp.endsWith("/") ? mp : (mp + "/");
        if (root.currentPath === mp || root.currentPath.startsWith(prefix))
            root._loadDirFor(root.homePath, true, "primary");
        if (root.splitOpen && (root.secondaryPath === mp || root.secondaryPath.startsWith(prefix)))
            root._loadDirFor(root.homePath, true, "secondary");
    }

    function _isWindowsHibernationError(errText: string): bool {
        const low = String(errText ?? "").toLowerCase();
        return low.includes("hibernat") || low.includes("fast restart") || low.includes("fast startup")
            || low.includes("unsafe state") || low.includes("metadata kept in windows cache");
    }

    function _findDriveByDevice(dev: string): var {
        for (const d of (root.drives ?? [])) {
            if (String(d?.block_device ?? "") === dev)
                return d;
        }
        return null;
    }

    function _evacuateUnmountedPanes(prevDrives: var, nextDrives: var): void {
        const nextSet = Object.create(null);
        for (const d of (nextDrives ?? [])) {
            const mp = String(d?.mount_point ?? "");
            if (mp.length > 0 && Boolean(d?.is_mounted))
                nextSet[mp] = true;
        }
        for (const d of (prevDrives ?? [])) {
            const mp = String(d?.mount_point ?? "");
            if (mp.length > 0 && mp !== "/" && Boolean(d?.is_mounted) && !nextSet[mp])
                root._evacuateDrivePanes(mp);
        }
    }

    function mountDrive(dev: string): void {
        const cleanDev = String(dev ?? "").trim();
        if (cleanDev.length === 0)
            return;
        if (root.busyDriveDevice.length > 0) {
            root.showToast("Another drive operation is already in progress", false, true);
            return;
        }
        const drvMeta = root._findDriveByDevice(cleanDev);
        const fsLow = String(drvMeta?.fs_type ?? "").toLowerCase();
        const canRepair = Boolean(drvMeta?.can_repair);
        root.busyDriveDevice = cleanDev;
        root.busyDriveAction = "mount";
        root._sendRpc("mount", { block_device: cleanDev }, (data, err) => {
            root.busyDriveDevice = "";
            root.busyDriveAction = "";
            if (err) {
                if (root._isWindowsHibernationError(err)) {
                    root.showToast(String(err), false, true);
                    return;
                }
                const low = String(err).toLowerCase();
                if (low.includes("bad superblock") || low.includes("wrong fs type") || low.includes("dirty")
                        || low.includes("unclean") || low.includes("corrupt") || low.includes("input/output")) {
                    if (fsLow === "ntfs") {
                        root.showToast(
                            "Mount failed (" + cleanDev + "): NTFS volume may be marked dirty or hibernated by Windows Fast Startup. Shut down Windows completely or run Windows chkdsk; use Check Filesystem only to inspect.",
                            false,
                            true
                        );
                    } else if (canRepair && fsLow !== "btrfs") {
                        root.showToast("Mount failed (" + cleanDev + "): Open partition options to Check or Repair Filesystem.", false, true);
                    } else {
                        root.showToast("Mount failed (" + cleanDev + "): Open partition options to Check Filesystem.", false, true);
                    }
                    return;
                }
                root.showToast(String(err), false, true);
                return;
            }
            root.drives = Array.isArray(data.drives) ? data.drives : root.drives;
            const mp = String(data.mount_point ?? "");
            if (mp.length > 0)
                root.navigate(mp);
        }, { silentError: true });
    }

    function unmountDrive(mp: string, dev: string, removable: bool): void {
        const cleanMp = String(mp ?? "").trim();
        const cleanDev = String(dev ?? "").trim();
        const busyKey = cleanDev.length > 0 ? cleanDev : cleanMp;
        if (busyKey.length === 0)
            return;
        if (root.busyDriveDevice.length > 0) {
            root.showToast("Another drive operation is already in progress", false, true);
            return;
        }
        root._evacuateDrivePanes(cleanMp);
        root.busyDriveDevice = busyKey;
        root.busyDriveAction = "unmount";
        root._sendRpc("unmount", {
            mount_point: cleanMp,
            block_device: cleanDev.length > 0 ? cleanDev : null,
            is_removable: removable
        }, (data, err) => {
            root.busyDriveDevice = "";
            root.busyDriveAction = "";
            if (err) return;
            root.drives = Array.isArray(data.drives) ? data.drives : root.drives;
            root.showToast(String(data.message ?? "Unmounted"), false);
        });
    }

    function safelyRemoveDrive(dev: string, name: string, mp: string): void {
        const cleanDev = String(dev ?? "").trim();
        if (cleanDev.length === 0)
            return;
        if (root.busyDriveDevice.length > 0) {
            root.showToast("Another drive operation is already in progress", false, true);
            return;
        }
        const label = String(name ?? "").trim() || cleanDev;
        const prevDrives = (root.drives ?? []).slice();
        root._evacuateDrivePanes(mp);
        root.busyDriveDevice = cleanDev;
        root.busyDriveAction = "eject";
        root.showToast("Safely removing " + label + "…", false);
        root._sendRpc("safely_remove", {
            block_device: cleanDev,
            name: label
        }, (data, err) => {
            root.busyDriveDevice = "";
            root.busyDriveAction = "";
            if (err) return;
            const nextDrives = Array.isArray(data.drives) ? data.drives : root.drives;
            root._evacuateUnmountedPanes(prevDrives, nextDrives);
            root.drives = nextDrives;
            root.showToast(String(data.message ?? ("Safely removed " + label)), false);
        });
    }

    function repairDrive(dev: string, name: string, mp: string, expectedUuid = "", expectedFsType = ""): void {
        const cleanDev = String(dev ?? "").trim();
        if (cleanDev.length === 0)
            return;
        if (root.busyDriveDevice.length > 0) {
            root.showToast("Another drive operation is already in progress", false, true);
            return;
        }
        const label = String(name ?? "").trim() || cleanDev;
        root._evacuateDrivePanes(mp);
        root.busyDriveDevice = cleanDev;
        root.busyDriveAction = "repair";
        root.showToast("Repairing " + label + "…", false);
        root._sendRpc("repair_drive", {
            block_device: cleanDev,
            name: label,
            expected_uuid: String(expectedUuid ?? "").trim(),
            expected_fs_type: String(expectedFsType ?? "").trim()
        }, (data, err) => {
            root.busyDriveDevice = "";
            root.busyDriveAction = "";
            if (err)
                return;
            root.drives = Array.isArray(data.drives) ? data.drives : root.drives;
            root.showToast(String(data.message ?? ("Repaired " + label)), false);
        });
    }

    function checkDrive(dev: string, name: string, mp: string, expectedUuid = "", expectedFsType = ""): void {
        const cleanDev = String(dev ?? "").trim();
        if (cleanDev.length === 0)
            return;
        if (root.busyDriveDevice.length > 0) {
            root.showToast("Another drive operation is already in progress", false, true);
            return;
        }
        const label = String(name ?? "").trim() || cleanDev;
        root._evacuateDrivePanes(mp);
        root.busyDriveDevice = cleanDev;
        root.busyDriveAction = "check";
        root.showToast("Checking " + label + "…", false);
        root._sendRpc("check_drive", {
            block_device: cleanDev,
            name: label,
            expected_uuid: String(expectedUuid ?? "").trim(),
            expected_fs_type: String(expectedFsType ?? "").trim()
        }, (data, err) => {
            root.busyDriveDevice = "";
            root.busyDriveAction = "";
            if (err)
                return;
            root.drives = Array.isArray(data.drives) ? data.drives : root.drives;
            const ok = Boolean(data.consistent);
            root.showToast(String(data.message ?? ("Checked " + label)), false, !ok);
        });
    }

    function requestThumb(path: string, kind: string, pane = ""): void {
        if (!root.thumbnailsEnabled)
            return;
        if (root.thumbMap[path] !== undefined || root._thumbPendingBatch[path] !== undefined || root._thumbInFlight[path] !== undefined)
            return;
        if (!["Image", "Pdf", "Video"].includes(kind))
            return;
        const paneTag = String(pane ?? "").trim() || root._targetPaneName();
        root._thumbInFlight[path] = paneTag;
        root._sendRpc("thumb", { path: path, kind: kind, size: 192, pane: paneTag }, null, { silentError: true });
    }

    Timer {
        id: officePreviewDebounceTimer
        interval: 140
        repeat: false
        onTriggered: {
            const args = root._pendingOfficePreviewArgs;
            root._pendingOfficePreviewArgs = null;
            if (!args || !root._live)
                return;
            if (args.seq !== root._inspectorPreviewGen || args.path !== root.inspectorPreviewPath)
                return;
            root._fetchInspectorDocPage(args.path, args.page, args.seq);
        }
    }

    function _pathExtLower(rawPath: string): string {
        const s = String(rawPath ?? "").trim();
        const slash = s.lastIndexOf("/");
        const base = slash >= 0 ? s.slice(slash + 1) : s;
        const dot = base.lastIndexOf(".");
        return dot > 0 ? base.slice(dot + 1).toLowerCase() : "";
    }

    function entrySupportsDocPreview(entry: var): bool {
        if (!entry || Boolean(entry.is_dir) || Boolean(entry.is_broken_symlink))
            return false;
        if (Boolean(entry.supports_doc_preview))
            return true;
        const k = String(entry.kind ?? "");
        if (k === "Pdf")
            return true;
        const ext = root._pathExtLower(String(entry.path ?? entry.name ?? ""));
        return [
            "pdf", "docx", "doc", "docm", "dotx", "odt", "fodt", "rtf",
            "pptx", "ppt", "pptm", "ppsx", "odp", "fodp",
            "xlsx", "xls", "xlsm", "ods", "fods"
        ].includes(ext);
    }

    function entryIsOfficeDoc(entry: var): bool {
        return root.entrySupportsDocPreview(entry) && root._pathExtLower(String(entry?.path ?? entry?.name ?? "")) !== "pdf";
    }

    function entrySupportsTextPreview(entry: var): bool {
        if (!entry || Boolean(entry.is_dir) || Boolean(entry.is_broken_symlink))
            return false;
        const k = String(entry.kind ?? "");
        if (k === "Text" || k === "Code" || k === "Markdown")
            return true;
        return root._pathExtLower(String(entry.path ?? entry.name ?? "")) === "csv";
    }

    function clearInspectorPreview(): void {
        officePreviewDebounceTimer.stop();
        root._pendingOfficePreviewArgs = null;
        root._inspectorPreviewGen++;
        const hadDoc = root.inspectorPreviewMode === "doc" && (root.inspectorDocLoading || root.inspectorPreviewPath.length > 0);
        root.inspectorPreviewPath = "";
        root.inspectorPreviewMode = "";
        root.inspectorDocPage = 1;
        root.inspectorDocPages = 1;
        root.inspectorDocImagePath = "";
        root.inspectorDocLoading = false;
        root.inspectorDocConverting = false;
        root.inspectorDocUnavailable = false;
        root.inspectorTextPreview = "";
        root._inspectorPreviewSig = "";
        if (hadDoc && root.daemonReady)
            root._sendRpc("cancel_doc_preview", { slot: "inspector" }, null, { silentError: true });
    }

    function loadInspectorPreview(entry: var): void {
        if (!entry || Boolean(entry.is_dir) || Boolean(entry.is_broken_symlink)) {
            root.clearInspectorPreview();
            return;
        }
        const p = String(entry.path ?? "").trim();
        if (p.length === 0) {
            root.clearInspectorPreview();
            return;
        }
        const sig = p + "|" + String(entry.modified_ms ?? "") + "|" + String(entry.size ?? "");
        if (sig === root._inspectorPreviewSig
                && root.inspectorPreviewPath === p
                && (root.inspectorPreviewMode === "doc" || root.inspectorPreviewMode === "text")) {
            return;
        }

        officePreviewDebounceTimer.stop();
        root._pendingOfficePreviewArgs = null;
        const seq = ++root._inspectorPreviewGen;
        root._inspectorPreviewSig = sig;
        root.inspectorPreviewPath = p;
        root.inspectorTextPreview = "";

        const k = String(entry.kind ?? "");
        if (root.entrySupportsDocPreview(entry)) {
            const isOffice = root.entryIsOfficeDoc(entry);
            root.inspectorPreviewMode = "doc";
            root.inspectorDocPage = 1;
            root.inspectorDocPages = 1;
            root.inspectorDocImagePath = "";
            root.inspectorDocLoading = true;
            root.inspectorDocConverting = isOffice;
            root.inspectorDocUnavailable = false;
            if (isOffice) {
                root._pendingOfficePreviewArgs = { path: p, page: 1, seq: seq };
                officePreviewDebounceTimer.restart();
            } else {
                root._fetchInspectorDocPage(p, 1, seq);
            }
            return;
        }

        if (root.daemonReady)
            root._sendRpc("cancel_doc_preview", { slot: "inspector" }, null, { silentError: true });

        root.inspectorDocPage = 1;
        root.inspectorDocPages = 1;
        root.inspectorDocImagePath = "";
        root.inspectorDocLoading = false;
        root.inspectorDocConverting = false;
        root.inspectorDocUnavailable = false;

        if (k === "Image" || k === "Video") {
            root.inspectorPreviewMode = "image";
            root.requestThumb(p, k);
        } else if (root.entrySupportsTextPreview(entry)) {
            root.inspectorPreviewMode = "text";
            root._sendRpc("read_text_preview", { path: p, max_bytes: 3072 }, (data, _err) => {
                if (seq !== root._inspectorPreviewGen || root.inspectorPreviewPath !== p)
                    return;
                if (data && !Boolean(data.binary) && String(data.path ?? "") === p)
                    root.inspectorTextPreview = String(data.text ?? "").replace(/\r/g, "");
            }, { silentError: true });
        } else {
            root.inspectorPreviewMode = "art";
        }
    }

    function _fetchInspectorDocPage(path: string, pageNum: int, seq: int): void {
        if (!root._live || !root.daemonReady)
            return;
        root._sendRpc("doc_preview_page", {
            path: path,
            page: pageNum,
            size: 768,
            slot: "inspector"
        }, (data, err) => {
            if (seq !== root._inspectorPreviewGen || root.inspectorPreviewPath !== path)
                return;
            if (data?.cancelled)
                return;
            root.inspectorDocLoading = false;
            root.inspectorDocConverting = false;
            if (err || !data || Boolean(data.unavailable) || String(data.thumb_path ?? "").length === 0) {
                if (root.inspectorDocImagePath.length === 0)
                    root.inspectorDocUnavailable = true;
                return;
            }
            const total = Math.max(1, Math.round(Number(data.pages ?? 1)));
            root.inspectorDocPages = total;
            root.inspectorDocPage = Math.max(1, Math.min(total, Math.round(Number(data.page ?? pageNum))));
            root.inspectorDocImagePath = String(data.thumb_path);
            root.inspectorDocUnavailable = false;
        }, { silentError: true });
    }

    function loadInspectorDocPage(pageNum: int): void {
        if (root.inspectorPreviewMode !== "doc" || root.inspectorPreviewPath.length === 0)
            return;
        officePreviewDebounceTimer.stop();
        root._pendingOfficePreviewArgs = null;
        const p = root.inspectorPreviewPath;
        const maxP = Math.max(1, root.inspectorDocPages);
        const clamped = Math.max(1, Math.min(maxP, Math.round(pageNum)));
        const seq = root._inspectorPreviewGen;
        root.inspectorDocPage = clamped;
        root.inspectorDocLoading = true;
        root.inspectorDocConverting = false;
        root._fetchInspectorDocPage(p, clamped, seq);
    }

    function stepInspectorDocPage(delta: int): void {
        if (root.inspectorPreviewMode !== "doc" || root.inspectorDocPages <= 1)
            return;
        const next = Math.max(1, Math.min(root.inspectorDocPages, root.inspectorDocPage + Math.round(delta)));
        if (next !== root.inspectorDocPage)
            root.loadInspectorDocPage(next);
    }

    function openQuickLook(entry: var, initialPage = 1): void {
        if (!entry) return;
        const seq = ++root._quickLookGen;
        const startPage = Math.max(1, Math.round(Number(initialPage ?? 1)));
        root.quickLookEntry = entry;
        root.quickLookText = "";
        root.quickLookLoading = false;
        root.quickLookIsDoc = false;
        root.quickLookPdfPage = 1;
        root.quickLookPdfPages = 1;
        root.quickLookPdfImagePath = "";
        const k = String(entry.kind ?? "");
        const p = String(entry.path ?? "");
        if (root.entrySupportsTextPreview(entry)) {
            root.quickLookLoading = true;
            root._sendRpc("read_text_preview", { path: p }, (data, _err) => {
                if (seq !== root._quickLookGen)
                    return;
                root.quickLookLoading = false;
                if (data && root.quickLookEntry?.path === data.path)
                    root.quickLookText = String(data.text ?? "");
            }, { silentError: true });
        } else if (root.entrySupportsDocPreview(entry)) {
            root.quickLookIsDoc = true;
            root.quickLookPdfPage = startPage;
            root.quickLookLoading = true;
            root._fetchQuickLookDocPage(p, startPage, seq);
        } else if (k === "Video" || k === "Image") {
            root.requestThumb(p, k);
        }
    }

    function _fetchQuickLookDocPage(path: string, pageNum: int, seq: int): void {
        if (!root._live || !root.daemonReady)
            return;
        root._sendRpc("doc_preview_page", {
            path: path,
            page: pageNum,
            size: 1440,
            slot: "quicklook"
        }, (data, _err) => {
            if (seq !== root._quickLookGen || String(root.quickLookEntry?.path ?? "") !== path)
                return;
            if (data?.cancelled)
                return;
            root.quickLookLoading = false;
            if (data && String(data.thumb_path ?? "").length > 0) {
                const total = Math.max(1, Math.round(Number(data.pages ?? 1)));
                root.quickLookPdfPages = total;
                root.quickLookPdfPage = Math.max(1, Math.min(total, Math.round(Number(data.page ?? pageNum))));
                root.quickLookPdfImagePath = String(data.thumb_path);
            }
        }, { silentError: true });
    }

    function loadQuickLookPdfPage(pageNum: int): void {
        if (!root.quickLookEntry || !root.quickLookIsDoc)
            return;
        const p = String(root.quickLookEntry.path ?? "");
        const maxKnown = root.quickLookPdfPages > 1 ? root.quickLookPdfPages : Math.max(1, Math.round(pageNum));
        const clamped = Math.max(1, Math.min(maxKnown, Math.round(pageNum)));
        const seq = root._quickLookGen;
        root.quickLookPdfPage = clamped;
        root.quickLookLoading = true;
        root._fetchQuickLookDocPage(p, clamped, seq);
    }

    function stepQuickLookPdfPage(delta: int): void {
        if (!root.quickLookEntry || !root.quickLookIsDoc)
            return;
        const next = Math.max(1, Math.min(root.quickLookPdfPages, root.quickLookPdfPage + Math.round(delta)));
        if (next !== root.quickLookPdfPage)
            root.loadQuickLookPdfPage(next);
    }

    function closeQuickLook(): void {
        const hadDoc = root.quickLookIsDoc;
        root._quickLookGen++;
        root.quickLookEntry = null;
        root.quickLookText = "";
        root.quickLookPdfImagePath = "";
        root.quickLookIsDoc = false;
        root.quickLookPdfPage = 1;
        root.quickLookPdfPages = 1;
        root.quickLookLoading = false;
        if (hadDoc && root.daemonReady)
            root._sendRpc("cancel_doc_preview", { slot: "quicklook" }, null, { silentError: true });
    }

    // ── Power Tools & Alis Ecosystem Actions (Tiers 1–3) ──────────────────

    function previewBulkRename(paths: var, rule: var, cb: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0) {
            if (typeof cb === "function") cb({ items: [], conflict_count: 0, count: 0 }, null);
            return;
        }
        const params = Object.assign({ paths: arr }, rule ?? ({}));
        root._sendRpc("bulk_rename_preview", params, cb, { silentError: true });
    }

    function applyBulkRename(paths: var, rule: var, cb: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0)
            return;
        const params = Object.assign({ paths: arr }, rule ?? ({}));
        root._sendRpc("bulk_rename_apply", params, (data, err) => {
            if (!err && data) {
                root.canUndo = Boolean(data.can_undo);
                root.canRedo = Boolean(data.can_redo);
                root.refresh();
                root.showToast(String(data.message ?? "Renamed"), root.canUndo);
            }
            if (typeof cb === "function")
                cb(data, err);
        });
    }

    function analyzeDiskUsage(path = ""): void {
        const target = String(path ?? "").trim() || root.activePath;
        if (target.length === 0)
            return;
        const gen = ++root._diskUsageGen;
        root.diskUsagePath = target;
        root.diskUsageBusy = true;
        root.diskUsageData = null;
        root._sendRpc("disk_usage", { path: target }, (data, err) => {
            if (!root._live || gen !== root._diskUsageGen)
                return;
            root.diskUsageBusy = false;
            if (!err && data)
                root.diskUsageData = data;
        });
    }

    function cancelDiskUsage(): void {
        root._diskUsageGen += 1;
        root._sendRpc("cancel_disk_usage", {}, null, { silentError: true });
        root.diskUsageBusy = false;
    }

    function findDuplicates(path = ""): void {
        const target = String(path ?? "").trim() || root.activePath;
        if (target.length === 0)
            return;
        const gen = ++root._dupFinderGen;
        root.dupFinderPath = target;
        root.dupFinderBusy = true;
        root.dupFinderData = null;
        root._sendRpc("find_duplicates", { path: target, recursive: true, min_bytes: 1, max_groups: 60 }, (data, err) => {
            if (!root._live || gen !== root._dupFinderGen)
                return;
            root.dupFinderBusy = false;
            if (!err && data)
                root.dupFinderData = data;
        });
    }

    function cancelDuplicates(): void {
        root._dupFinderGen += 1;
        root._sendRpc("cancel_duplicates", {}, null, { silentError: true });
        root.dupFinderBusy = false;
    }

    function loadOpenWithApps(path: string, cb = null): void {
        const p = String(path ?? "").trim();
        root.openWithPath = p;
        root.openWithApps = [];
        if (p.length === 0)
            return;
        root._sendRpc("list_open_with", { path: p }, (data, err) => {
            if (!err && data && Array.isArray(data.apps))
                root.openWithApps = data.apps;
            if (typeof cb === "function")
                cb(root.openWithApps, err);
        }, { silentError: true });
    }

    function openWithApp(path: string, appId: string): void {
        const p = String(path ?? "").trim();
        const aid = String(appId ?? "").trim();
        if (p.length === 0 || aid.length === 0)
            return;
        root._sendRpc("open_with", { path: p, app_id: aid }, (data, err) => {
            if (!err)
                root.showToast(String(data?.message ?? "Opened"), false);
        });
    }

    function createSymlink(targetPath: string, name = ""): void {
        const tgt = String(targetPath ?? "").trim();
        if (tgt.length === 0 || root.activeIsTrash)
            return;
        const params = { target: tgt, dest_dir: root.activePath };
        const cleanName = String(name ?? "").trim();
        if (cleanName.length > 0)
            params.name = cleanName;
        root._sendRpc("create_symlink", params, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            if (data?.created)
                root._pendingRevealPath = String(data.created);
            root.refresh();
            root.showToast(String(data?.message ?? "Created symlink"), root.canUndo);
        });
    }

    function followSymlink(path: string): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        root._sendRpc("resolve_symlink", { path: p }, (data, err) => {
            if (err || !data?.target)
                return;
            if (Boolean(data.is_dir)) {
                root.navigate(String(data.target));
            } else {
                root._pendingRevealPath = String(data.target);
                root.navigate(String(data.parent ?? root.homePath));
            }
        });
    }

    function pasteClipboardAsFile(): void {
        if (root.activeIsTrash) {
            root.showToast("Cannot paste a file inside Trash", false, true);
            return;
        }
        root._sendRpc("paste_clipboard_file", { dir: root.activePath }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            if (data?.created)
                root._pendingRevealPath = String(data.created);
            root.refresh();
            root.showToast(String(data?.message ?? "Saved clipboard as file"), root.canUndo);
        });
    }

    function checkFolderAudio(path: string, cb: var): void {
        const p = String(path ?? "").trim();
        if (p.length === 0) {
            if (typeof cb === "function")
                cb(false);
            return;
        }
        root._sendRpc("folder_has_audio", { path: p }, (data, err) => {
            if (typeof cb === "function")
                cb(!err && Boolean(data?.has_audio));
        }, { silentError: true });
    }

    function pinToDesktop(paths: var): void {
        const arr = Array.isArray(paths) ? paths : root.activeSelectedPaths;
        if (arr.length === 0)
            return;
        const desktopSvc = (typeof HostServices.DesktopItems !== "undefined") ? HostServices.DesktopItems : null;
        if (desktopSvc && desktopSvc.ready && desktopSvc.available
                && typeof desktopSvc.create === "function") {
            const screenObj = (typeof GlobalStates !== "undefined" && GlobalStates?.focusedScreen)
                ? GlobalStates.focusedScreen
                : ((Quickshell.screens && Quickshell.screens.length > 0) ? Quickshell.screens[0] : null);
            const outputName = String(screenObj?.name ?? "");
            const workW = Math.max(640, Number(screenObj?.width ?? 1920));
            const workH = Math.max(480, Number(screenObj?.height ?? 1080));
            const existing = (typeof desktopSvc.listItems === "function") ? desktopSvc.listItems() : [];
            const normTarget = raw => {
                const s = String(raw ?? "").trim();
                return s.startsWith("file://") ? s.slice(7) : s;
            };
            const existingSet = ({});
            for (const it of existing) {
                const nt = normTarget(it?.target);
                if (nt.length > 0)
                    existingSet[nt] = true;
            }
            let added = 0;
            let skipped = 0;
            for (const raw of arr) {
                const p = String(raw ?? "").trim();
                if (p.length === 0) continue;
                if (existingSet[p]) {
                    skipped++;
                    continue;
                }
                const entry = (root.activeEntries ?? []).find(e => String(e?.path ?? "") === p);
                const kind = entry?.is_dir ? "folder" : "file";
                const name = String(entry?.name || root._tabTitleForPath(p) || p);
                const pos = (typeof desktopSvc.arrangePosition === "function")
                    ? desktopSvc.arrangePosition(outputName, 40, 40, workW, workH, 24, true, "")
                    : { x: 40 + added * 96, y: 40 };
                const createdId = desktopSvc.create({
                    kind: kind,
                    target: "file://" + p,
                    label: name,
                    output: outputName,
                    x: Number(pos?.x ?? 40),
                    y: Number(pos?.y ?? 40)
                });
                if (String(createdId ?? "").length > 0) {
                    existingSet[p] = true;
                    added++;
                }
            }
            if (added > 0) {
                root.showToast("Pinned " + added + " item(s) to Desktop", false);
                return;
            }
            if (skipped > 0) {
                root.showToast("Already pinned to Desktop", false);
                return;
            }
        }
        root._sendRpc("alis_action", { action: "pin_to_desktop", paths: arr }, (data, err) => {
            if (!err)
                root.showToast(String(data?.message ?? "Pinned to Desktop"), false);
        });
    }

    function recolorToAlisTheme(path: string): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        root.showToast("Recoloring image to Alis theme…", false);
        root._sendRpc("alis_action", { action: "recolor_theme", paths: [p] }, (data, err) => {
            if (err) return;
            root.canUndo = Boolean(data.can_undo);
            root.canRedo = Boolean(data.can_redo);
            if (data?.created)
                root._pendingRevealPath = String(data.created);
            root.refresh();
            root.showToast(String(data?.message ?? "Recolored to Alis theme"), root.canUndo);
        });
    }

    function ocrImage(path: string): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        root.lastOcrSourcePath = p;
        root.lastOcrText = "";
        root.ocrResultOpen = false;
        root.showToast("Extracting text (OCR)…", false);
        root._sendRpc("alis_action", { action: "ocr", paths: [p] }, (data, err) => {
            if (err)
                return;
            const extracted = String(data?.text ?? "").trim();
            if (extracted.length > 0) {
                root.lastOcrText = extracted;
                root.ocrResultOpen = true;
            }
            root.showToast(String(data?.message ?? "OCR text copied to clipboard"), false);
        });
    }

    function dismissOcrResult(): void {
        root.ocrResultOpen = false;
    }

    function sendOcrToNexusNote(text = "", sourcePath = ""): bool {
        const bodyText = String(text || root.lastOcrText || "").trim();
        const src = String(sourcePath || root.lastOcrSourcePath || "").trim();
        if (bodyText.length === 0)
            return false;
        const nx = HostServices.AlisIntergration?.nexus ?? null;
        if (!nx || !nx.vaultConfigured || typeof nx.createNoteWithContent !== "function") {
            root.showToast("Configure and enable Alis Nexus first", false, true);
            return false;
        }
        const slash = src.lastIndexOf("/");
        const fileName = slash >= 0 ? src.slice(slash + 1) : (src || "Image");
        const dot = fileName.lastIndexOf(".");
        const stem = (dot > 0 ? fileName.slice(0, dot) : fileName).trim() || "Capture";
        const md = "# OCR: " + stem + "\n\n"
            + (src.length > 0 ? ("> Source: `" + src + "`\n\n") : "")
            + bodyText + "\n";
        const rel = nx.createNoteWithContent("00_Capture", "OCR " + stem, md, "alis-files-ocr");
        if (!rel || String(rel).length === 0)
            return false;
        root.ocrResultOpen = false;
        if (typeof nx.open === "function")
            nx.open();
        root.showToast("Created Nexus note from OCR", false);
        return true;
    }

    function sendOcrToFlashcard(text = "", sourcePath = ""): bool {
        const backText = String(text || root.lastOcrText || "").trim();
        const src = String(sourcePath || root.lastOcrSourcePath || "").trim();
        if (backText.length === 0)
            return false;
        const sr = HostServices.AlisIntergration?.spacedRepetition
            ?? HostServices.AlisIntergration?.session?.spacedRepetition ?? null;
        if (!sr || typeof sr.addCard !== "function") {
            if (HostServices.AlisIntergration?.spacedRepetitionEnabled
                    && typeof HostServices.AlisIntergration?.demandSpacedRepetition === "function") {
                HostServices.AlisIntergration.demandSpacedRepetition();
            }
            root.showToast("Enable and load Spaced Repetition first", false, true);
            return false;
        }
        if (typeof sr.ensureLoaded === "function")
            sr.ensureLoaded();
        const slash = src.lastIndexOf("/");
        const fileName = slash >= 0 ? src.slice(slash + 1) : (src || "OCR Image");
        const dot = fileName.lastIndexOf(".");
        const stem = (dot > 0 ? fileName.slice(0, dot) : fileName).trim() || "OCR Capture";
        const firstLine = backText.split(/\r?\n/)[0].trim().slice(0, 80) || stem;
        const term = stem + (firstLine !== stem ? (" — " + firstLine) : "");
        const wasReady = Boolean(sr.ready);
        const card = sr.addCard({
            term: term.slice(0, 140),
            meaning: backText,
            category: "knowledge",
            deck: "OCR Captures",
            notes: src.length > 0 ? ("Source: " + src) : ""
        });
        if (!card && wasReady)
            return false;
        root.ocrResultOpen = false;
        root.showToast("Added OCR flashcard to Spaced Repetition", false);
        return true;
    }

    function quickAnnotateImage(path: string): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        if (typeof GlobalStates !== "undefined" && GlobalStates) {
            GlobalStates.annotationEditorPath = p;
            GlobalStates.annotationEditorOpen = true;
            root.close();
            return;
        }
        root._sendRpc("alis_action", { action: "annotate", paths: [p] }, (data, err) => {
            if (!err) {
                root.showToast(String(data?.message ?? "Opened Annotation Editor"), false);
                root.close();
            }
        });
    }

    function stepQuickLook(delta: int): void {
        const list = root.activeEntries;
        if (!root.quickLookEntry || list.length === 0)
            return;
        const curPath = String(root.quickLookEntry.path ?? "");
        let idx = list.findIndex(e => String(e.path) === curPath);
        if (idx < 0) idx = 0;
        const nextIdx = Math.max(0, Math.min(list.length - 1, idx + delta));
        const next = list[nextIdx];
        if (next) {
            root.setPaneSelectedPaths(root._useSec, [String(next.path)]);
            root.openQuickLook(next);
        }
    }

    function showToast(msg: string, undoable: bool, isError = false): void {
        root.toastMessage = String(msg ?? "");
        root.toastUndoable = Boolean(undoable) && root.canUndo;
        root.toastIsError = Boolean(isError);
        toastClearTimer.interval = root.toastIsError ? 5500 : 4200;
        toastClearTimer.restart();
    }

    Timer {
        id: toastClearTimer
        interval: 4200
        repeat: false
        onTriggered: {
            root.toastMessage = "";
            root.toastUndoable = false;
            root.toastIsError = false;
        }
    }

    Loader {
        id: hostWindowLoader
        asynchronous: status !== Loader.Ready && Quickshell?.env?.("QT_QUICK_BACKEND") !== "software"
        active: Boolean(root._live && (root._hostWarmed || root.isOpen) && Quickshell?.env?.("ALIS_FILES_HEADLESS_SERVICE_ONLY") !== "1")
        source: "../modules/files/AlisFilesHost.qml"
        onLoaded: {
            if (item)
                item.files = root;
        }
    }
}
