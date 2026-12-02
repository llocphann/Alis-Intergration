pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.settings
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

SettingsCardSection {
    id: root
    objectName: "alisIntergrationAlisFilesSettings"
    settingsTaskSection: "alisFiles"
    expanded: true
    icon: "folder_open"
    title: Translation.tr("Alis Files")

    readonly property string configPath: `${Directories.configPath}/alis/alis-files.json`
    readonly property string installerScriptPath: AlisIntergration.resolveEntryPath("plugins/alis_files/scripts/install_alis_files.py")

    property bool prefsLoaded: false
    property bool overlayMode: true
    property string viewMode: "grid"
    property bool showHidden: false
    property bool confirmPermanentDelete: true
    property bool splitViewDefault: false
    property bool inspectorOpenDefault: false
    property bool vimKeybindings: true
    property bool gitBadges: true
    property bool thumbnailsEnabled: true
    property bool directoriesFirst: true
    property var extraPrefs: ({})

    property bool binaryInstalled: false
    property string binaryPath: ""
    property bool buildBusy: false
    property string buildMessage: ""
    property string buildError: ""

    function loadPrefsFromText(raw: string): void {
        try {
            const doc = JSON.parse(String(raw ?? "").trim() || "{}")
            if (doc && typeof doc === "object") {
                root.extraPrefs = doc
                root.overlayMode = doc.overlay_mode !== false
                root.viewMode = (doc.view_mode === "list" || doc.view_mode === "gallery") ? doc.view_mode : "grid"
                root.showHidden = doc.show_hidden === true
                root.confirmPermanentDelete = doc.confirm_permanent_delete !== false
                root.splitViewDefault = doc.split_view_default === true
                root.inspectorOpenDefault = doc.inspector_open_default === true
                root.vimKeybindings = doc.vim_keybindings !== false
                root.gitBadges = doc.git_badges !== false
                root.thumbnailsEnabled = doc.thumbnails_enabled !== false
                root.directoriesFirst = doc.directories_first !== false
            }
        } catch (_e) {}
        root.prefsLoaded = true
    }

    function savePrefs(): void {
        if (!root.prefsLoaded)
            return
        const patch = {
            overlay_mode: root.overlayMode,
            view_mode: root.viewMode,
            show_hidden: root.showHidden,
            confirm_permanent_delete: root.confirmPermanentDelete,
            split_view_default: root.splitViewDefault,
            inspector_open_default: root.inspectorOpenDefault,
            vim_keybindings: root.vimKeybindings,
            git_badges: root.gitBadges,
            thumbnails_enabled: root.thumbnailsEnabled,
            directories_first: root.directoriesFirst
        }
        root.extraPrefs = Object.assign({}, root.extraPrefs, patch)
        saveDirProc.pendingPatchJson = JSON.stringify(patch)
        if (!saveDirProc.running) {
            saveDirProc.flushNext()
        }
    }

    function checkBinaryStatus(): void {
        if (statusProc.running || root.installerScriptPath.length === 0)
            return
        statusProc.command = ["/usr/bin/python3", root.installerScriptPath, "--status"]
        statusProc.running = true
    }

    function rebuildBinary(): void {
        if (root.buildBusy || root.installerScriptPath.length === 0)
            return
        root.buildBusy = true
        root.buildError = ""
        root.buildMessage = Translation.tr("Building Alis Files locally…")
        const cmd = ["/usr/bin/python3", root.installerScriptPath]
        if (root.binaryInstalled)
            cmd.push("--force")
        buildProc.command = cmd
        buildProc.running = true
    }

    FileView {
        id: prefsFileView
        path: "file://" + root.configPath
        preload: true
        watchChanges: true
        printErrors: false
        onLoaded: root.loadPrefsFromText(prefsFileView.text())
        onFileChanged: prefsFileView.reload()
        onLoadFailed: root.prefsLoaded = true
    }

    Process {
        id: saveDirProc
        property string pendingPatchJson: ""
        running: false

        function flushNext(): void {
            if (saveDirProc.pendingPatchJson.length === 0)
                return
            const patchJson = saveDirProc.pendingPatchJson
            saveDirProc.pendingPatchJson = ""
            const pyScript = "import json, os, sys; cfg_path, patch_raw = sys.argv[1], sys.argv[2]; os.makedirs(os.path.dirname(cfg_path), exist_ok=True); cur = {}; \ntry:\n  with open(cfg_path, 'r', encoding='utf-8') as f: cur = json.load(f)\nexcept Exception: cur = {}\nif not isinstance(cur, dict): cur = {}\ncur.update(json.loads(patch_raw)); tmp = f'{cfg_path}.tmp.{os.getpid()}'; \nwith open(tmp, 'w', encoding='utf-8') as f: json.dump(cur, f, indent=2); f.write('\\n')\nos.replace(tmp, cfg_path)"
            saveDirProc.command = ["/usr/bin/python3", "-c", pyScript, root.configPath, patchJson]
            saveDirProc.running = true
        }

        onExited: {
            if (saveDirProc.pendingPatchJson.length > 0) {
                saveDirProc.flushNext()
            } else {
                const svc = AlisIntergration.alisFiles
                if (svc && typeof svc.syncConfig === "function")
                    svc.syncConfig()
            }
        }
    }

    Process {
        id: statusProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const doc = JSON.parse(String(text ?? "").trim())
                    root.binaryInstalled = doc.installed === true
                    root.binaryPath = String(doc.binaryPath ?? "")
                } catch (_e) {}
            }
        }
    }

    Process {
        id: buildProc
        running: false
        stdout: StdioCollector { id: buildStdout }
        stderr: StdioCollector { id: buildStderr }
        onExited: exitCode => {
            root.buildBusy = false
            if (exitCode === 0) {
                root.buildError = ""
                root.buildMessage = Translation.tr("Alis Files built and installed.")
                root.checkBinaryStatus()
            } else {
                const errText = String(buildStderr.text || buildStdout.text || "").trim()
                root.buildError = errText.length > 0 ? errText.slice(-240) : Translation.tr("Build failed")
                root.buildMessage = ""
            }
        }
    }

    Component.onCompleted: root.checkBinaryStatus()

    SettingsGroup {
        ContentSubsection {
            title: Translation.tr("Application")

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    text: root.binaryInstalled
                        ? Translation.tr("Installed at %1").arg(root.binaryPath || "~/.local/bin/alis-files")
                        : Translation.tr("Alis Files binary is not built yet. Build it locally to launch.")
                    color: root.binaryInstalled ? Appearance.colors.colSubtext : Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.WordWrap
                }

                DialogButton {
                    objectName: "alisFilesLaunchOverlayButton"
                    buttonText: Translation.tr("Open Overlay")
                    enabled: root.binaryInstalled && !root.buildBusy
                    onClicked: Quickshell.execDetached(["alis", "files", "toggle"])
                }

                DialogButton {
                    objectName: "alisFilesLaunchButton"
                    buttonText: Translation.tr("Open Window")
                    enabled: root.binaryInstalled && !root.buildBusy
                    onClicked: Quickshell.execDetached(["alis", "files", "--new"])
                }

                DialogButton {
                    objectName: "alisFilesRebuildButton"
                    buttonText: root.buildBusy
                        ? Translation.tr("Building…")
                        : (root.binaryInstalled ? Translation.tr("Rebuild") : Translation.tr("Build & Install"))
                    enabled: !root.buildBusy && root.installerScriptPath.length > 0
                    onClicked: root.rebuildBinary()
                }
            }

            StyledText {
                visible: root.buildMessage.length > 0 || root.buildError.length > 0
                Layout.fillWidth: true
                text: root.buildError.length > 0 ? root.buildError : root.buildMessage
                color: root.buildError.length > 0 ? Appearance.colors.colError : Appearance.colors.colPrimary
                font.pixelSize: Appearance.font.pixelSize.smaller
                wrapMode: Text.WordWrap
            }
        }

        ContentSubsection {
            title: Translation.tr("Default layout")

            SettingsSwitch {
                objectName: "alisFilesOverlayModeSwitch"
                Layout.fillWidth: true
                buttonIcon: "dock_to_bottom"
                text: Translation.tr("Open in Abyss Bottom-Edge Overlay mode on Super+E")
                autoToggle: false
                checked: root.overlayMode
                onToggledByUser: nextChecked => {
                    if (root.overlayMode !== nextChecked) {
                        root.overlayMode = nextChecked
                        root.savePrefs()
                    }
                }
            }

            ConfigSelectionArray {
                objectName: "alisFilesViewModeSelector"
                currentValue: root.viewMode
                onSelected: value => {
                    root.viewMode = value
                    root.savePrefs()
                }
                options: [
                    { displayName: Translation.tr("Grid view"), icon: "grid_view", value: "grid" },
                    { displayName: Translation.tr("List view"), icon: "view_list", value: "list" },
                    { displayName: Translation.tr("Gallery view"), icon: "photo_library", value: "gallery" }
                ]
            }

            SettingsSwitch {
                objectName: "alisFilesSplitDefaultSwitch"
                Layout.fillWidth: true
                buttonIcon: "vertical_split"
                text: Translation.tr("Open with Split View enabled by default (F3)")
                autoToggle: false
                checked: root.splitViewDefault
                onToggledByUser: nextChecked => {
                    if (root.splitViewDefault !== nextChecked) {
                        root.splitViewDefault = nextChecked
                        root.savePrefs()
                    }
                }
            }

            SettingsSwitch {
                objectName: "alisFilesInspectorDefaultSwitch"
                Layout.fillWidth: true
                buttonIcon: "right_panel_open"
                text: Translation.tr("Show right Preview Inspector by default (Alt+I)")
                autoToggle: false
                checked: root.inspectorOpenDefault
                onToggledByUser: nextChecked => {
                    if (root.inspectorOpenDefault !== nextChecked) {
                        root.inspectorOpenDefault = nextChecked
                        root.savePrefs()
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Behavior & power features")

            SettingsSwitch {
                objectName: "alisFilesShowHiddenSwitch"
                Layout.fillWidth: true
                buttonIcon: "visibility"
                text: Translation.tr("Show hidden files by default (Ctrl+H)")
                autoToggle: false
                checked: root.showHidden
                onToggledByUser: nextChecked => {
                    if (root.showHidden !== nextChecked) {
                        root.showHidden = nextChecked
                        root.savePrefs()
                    }
                }
            }

            SettingsSwitch {
                objectName: "alisFilesVimKeysSwitch"
                Layout.fillWidth: true
                buttonIcon: "keyboard"
                text: Translation.tr("Enable Vim navigation keybindings (j/k/h/l, gg/G, yy, dd, p)")
                autoToggle: false
                checked: root.vimKeybindings
                onToggledByUser: nextChecked => {
                    if (root.vimKeybindings !== nextChecked) {
                        root.vimKeybindings = nextChecked
                        root.savePrefs()
                    }
                }
            }

            SettingsSwitch {
                objectName: "alisFilesGitBadgesSwitch"
                Layout.fillWidth: true
                buttonIcon: "commit"
                text: Translation.tr("Show Git status badges in repositories")
                autoToggle: false
                checked: root.gitBadges
                onToggledByUser: nextChecked => {
                    if (root.gitBadges !== nextChecked) {
                        root.gitBadges = nextChecked
                        root.savePrefs()
                    }
                }
            }

            SettingsSwitch {
                objectName: "alisFilesThumbnailsSwitch"
                Layout.fillWidth: true
                buttonIcon: "image"
                text: Translation.tr("Generate image, PDF, and video thumbnails")
                autoToggle: false
                checked: root.thumbnailsEnabled
                onToggledByUser: nextChecked => {
                    if (root.thumbnailsEnabled !== nextChecked) {
                        root.thumbnailsEnabled = nextChecked
                        root.savePrefs()
                    }
                }
            }

            SettingsSwitch {
                objectName: "alisFilesConfirmDeleteSwitch"
                Layout.fillWidth: true
                buttonIcon: "delete_forever"
                text: Translation.tr("Ask confirmation before permanent deletion")
                autoToggle: false
                checked: root.confirmPermanentDelete
                onToggledByUser: nextChecked => {
                    if (root.confirmPermanentDelete !== nextChecked) {
                        root.confirmPermanentDelete = nextChecked
                        root.savePrefs()
                    }
                }
            }
        }
    }
}
