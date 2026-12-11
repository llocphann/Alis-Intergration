pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services as HostServices
import qs.modules.common
import qs.modules.common.functions

Item {
    id: root
    property bool _live: true

    readonly property bool enabled: root._live && Config.ready && (Config.options?.dashboard?.music?.enable ?? true)
    property bool mprisOnlyDemand: false
    property bool libraryLoaded: false
    readonly property bool uiDemand:
        (GlobalStates.dashboardOpen || (GlobalStates.overviewOpen && GlobalStates.overviewMode === "dashboard"))
            && GlobalStates.dashboardPageId === "music"
    readonly property int fallbackPollIntervalMs: root.uiDemand ? 900 : 30000
    onMprisOnlyDemandChanged: {
        if (!root.mprisOnlyDemand && root.enabled && !root.libraryLoaded)
            Qt.callLater(root.ensureLibraryLoaded)
    }
    onUiDemandChanged: {
        if (root.uiDemand) {
            if (!root.libraryLoaded)
                Qt.callLater(root.ensureLibraryLoaded)
            Qt.callLater(root._refreshPresentedStatus)
            if (root.playing)
                root._reanchorLyricsPosition(root.currentPosition, true)
        }
    }

    function _refreshPresentedStatus(): void {
        if (!root.uiDemand || !root.enabled)
            return
        const isFixture = (Quickshell.env("FIXTURE_ROOT") ?? "").length > 0
        if (!root._mpdSubscriptionActive || !isFixture)
            root.refreshStatus()
    }
    readonly property string configuredLibraryFolder:
        Config.options?.sidebar?.music?.libraryFolder ?? ""
    readonly property string configuredHost:
        Config.options?.sidebar?.music?.mpdHost ?? ""
    readonly property int configuredPort:
        Number(Config.options?.sidebar?.music?.mpdPort ?? 6600)
    readonly property string mpdHost: configuredHost.length > 0
        ? configuredHost
        : ((Quickshell.env("MPD_HOST") ?? "").length > 0
            ? Quickshell.env("MPD_HOST") : "127.0.0.1")
    readonly property int mpdPort: {
        const envPort = Number(Quickshell.env("MPD_PORT") ?? 0)
        if (configuredPort > 0) return configuredPort
        return envPort > 0 ? envPort : 6600
    }

    property string detectedLibraryFolder: ""
    readonly property string defaultLibraryFolder:
        FileUtils.trimFileProtocol(Directories.music)
    readonly property string libraryFolder: configuredLibraryFolder.length > 0
        ? configuredLibraryFolder
        : (detectedLibraryFolder.length > 0
            ? detectedLibraryFolder : defaultLibraryFolder)

    readonly property var mprisPlayer: HostServices.MprisController.mpdPlayer
    readonly property bool mprisAvailable: mprisPlayer !== null
    property bool mpdConnected: false
    readonly property bool available: mpdConnected
    property var _pendingExternalFiles: []
    onAvailableChanged: if (available) Qt.callLater(root._flushExternalFiles)

    function openExternalFiles(files): string {
        if (!root.enabled) return "error: Local Music is unavailable"
        if (!Array.isArray(files)) return "error: expected audio paths"
        if (files.length === 0) return "ok"
        root._pendingExternalFiles = root._pendingExternalFiles.concat(files)
        if (root.available) Qt.callLater(root._flushExternalFiles)
        else root.rescan()
        return "ok: queued audio paths"
    }

    function _flushExternalFiles(): void {
        if (!root._live || !root.available || root._pendingExternalFiles.length === 0) return
        const files = root._pendingExternalFiles
        root._pendingExternalFiles = []
        const prefix = root.libraryFolder.replace(/\/+$/, "") + "/"
        files.forEach((raw, index) => {
            let path = String(raw)
            if (path.startsWith("file://")) {
                try { path = decodeURIComponent(path.slice(7)) } catch (e) {}
            }
            // MPD library members use relative database URIs; external local
            // files use MPD's file URI support and retain its failure receipt.
            const uri = path.startsWith(prefix) ? path.slice(prefix.length)
                : path.startsWith("/") ? "file://" + path : path
            root.enqueueTrack({uri: uri}, index === 0)
        })
    }

    property bool scanning: false
    property string error: ""
    property string mpdState: "stop"

    property var libraryTracks: []
    property var playlists: []
    // "Playlists" is semantically reserved for MPD saved playlists. Folder
    // navigation is handled independently by the Songs browser.
    readonly property var collections: playlists

    property var activeQueue: []
    property string activeQueueName: ""
    property int currentIndex: -1
    property int currentQueueId: -1
    property int resumeIndex: -1
    property string currentPath: ""
    property string currentUri: ""
    property string currentTitle: ""
    property string currentArtist: ""
    property string currentAlbum: ""
    property string currentArt: ""
    property real currentDuration: 0
    property real currentPosition: 0
    property real volume: 1
    property bool shuffleMode: false
    property int repeatMode: 0
    property int nextQueueIndex: -1
    property var _queueRequests: []
    property var _enqueueRequests: []
    property var _bulkEnqueueRequests: []
    property var _playlistRequests: []
    property var _commandRequests: []
    property var _mpdMutationKinds: []
    property string _activeMpdMutation: ""
    readonly property bool mpdMutationPending:
        _activeMpdMutation.length > 0 || _mpdMutationKinds.length > 0
    property bool _queuePayloadWriting: false
    property bool _bulkEnqueuePayloadWriting: false
    property bool _playlistPayloadWriting: false
    property bool _nativeMpdEligible: false
    property bool _nativeBackendChecked: false
    property bool _mpdSubscriptionActive: false
    readonly property bool embeddedMprisActive:
        root.enabled && root._nativeMpdEligible && _mpdDaemonProc.running

    // Bulk music actions can easily exceed Linux's per-argument exec limit
    // when thousands of MPD URIs are serialized into one JSON argv entry.
    // File-backed payloads keep Process command lines small and deterministic.
    readonly property string _queuePayloadPath:
        `${Directories.stateUserPath}/local-music-queue-payload.json`
    readonly property string _bulkEnqueuePayloadPath:
        `${Directories.stateUserPath}/local-music-enqueue-payload.json`
    readonly property string _playlistPayloadPath:
        `${Directories.stateUserPath}/local-music-playlist-payload.json`

    // Local-only lyric state. MPD/MPRIS still own playback; this only reads
    // sidecar .lrc/.txt files next to the resolved local track path.
    property var localLyricsLines: []
    property string localLyricsStatus: "idle"
    property string localLyricsPath: ""
    property bool localLyricsSynced: false
    property string _pendingLyricsPath: ""
    property var _wordSyncUpgradedPaths: ({})
    property var _probedDurations: ({})
    property var _durationRefetchKeys: ({})
    property real _lyricsAnchorPos: 0
    property real _lyricsAnchorMs: 0
    property real _lyricsLivePos: 0
    property real _lastMprisNudgeMs: 0
    property real _lastMpdPositionSampleMs: 0
    property real _lastMpdStatusRequestMs: 0
    property real _ignoreMprisUntilMs: 0
    property int _mprisGateVersion: 0
    property bool _statusRefreshQueued: false
    property var _deferredSubscriptionPayload: null
    property real _lyricsFetchedDurationSec: 0
    property string _lyricsFetchedPath: ""

    function _safeValidDuration(value: var): real {
        if (typeof StringUtils !== "undefined")
            return StringUtils.validMediaDuration(value)
        const n = Number(value)
        return Number.isFinite(n) && n > 0 && n <= 86400 ? n : 0
    }

    function _safeBoundedPosition(pos: var, dur: real): real {
        if (typeof StringUtils !== "undefined")
            return StringUtils.boundedMediaPosition(pos, dur)
        const n = Number(pos)
        if (!Number.isFinite(n) || n <= 0)
            return 0
        return dur > 0 ? Math.min(dur, n) : n
    }

    function _putBoundedCache(mapObj, key: string, value, maxEntries = 256): var {
        const next = Object.assign({}, mapObj)
        if (Object.prototype.hasOwnProperty.call(next, key))
            delete next[key]
        next[key] = value
        const keys = Object.keys(next)
        if (keys.length > maxEntries) {
            const excess = keys.length - maxEntries
            for (let i = 0; i < excess; i++)
                delete next[keys[i]]
        }
        return next
    }

    function _normalizedTrackName(value: string): string {
        return String(value ?? "").trim().toLowerCase()
    }

    function mprisMatchesCurrentTrack(): bool {
        void root._mprisGateVersion
        if (!mprisAvailable || !mprisPlayer)
            return false
        if (Date.now() < root._ignoreMprisUntilMs)
            return false
        const meta = mprisPlayer.metadata ?? ({})
        const rawUrl = String(meta["xesam:url"] ?? "").trim()
        if (rawUrl.length > 0) {
            const cleanUrl = FileUtils.trimFileProtocol(rawUrl)
            const localPath = String(currentPath ?? "").trim()
            const localUri = String(currentUri ?? "").trim()
            if (localPath.length > 0 || localUri.length > 0) {
                const matchesPath = localPath.length > 0 && cleanUrl === localPath
                const matchesUri = localUri.length > 0 && (cleanUrl === localUri || cleanUrl.endsWith("/" + localUri))
                if (!matchesPath && !matchesUri)
                    return false
            }
        }
        const mprisTitle = root._normalizedTrackName(mprisPlayer.trackTitle ?? "")
        const localTitle = root._normalizedTrackName(currentTitle ?? "")
        if (mprisTitle.length > 0 && localTitle.length > 0 && mprisTitle !== localTitle)
            return false
        return true
    }

    function _beginTrackTransition(nextTrack = null, nextIndex = -1): void {
        const now = Date.now()
        root._ignoreMprisUntilMs = now + 1800
        mprisGateExpiryTimer.restart()
        root._lastMpdPositionSampleMs = now
        root.currentPosition = 0
        if (nextIndex >= 0) {
            root.currentIndex = nextIndex
            root.resumeIndex = nextIndex
        }
        if (nextTrack) {
            root._applyCurrentTrack(nextTrack, true)
        } else {
            root.currentDuration = 0
        }
        root._reanchorLyricsPosition(0, true)
    }

    function _probeCurrentDuration(path: string): void {
        if (!root._live || !root.enabled)
            return
        const target = String(path ?? "").trim()
        if (!target || target.includes("://") || !target.startsWith("/"))
            return
        if ((Quickshell.env("FIXTURE_ROOT") ?? "").length > 0)
            return
        if (Number(root._probedDurations[target] ?? 0) > 0) {
            if (root.currentPath === target && root.currentDuration <= 0)
                root.currentDuration = root._probedDurations[target]
            return
        }
        if (_durationProbeProc.running && _durationProbeProc.targetPath === target)
            return
        if (_durationProbeProc.running)
            _durationProbeProc.running = false
        _durationProbeProc.targetPath = target
        _durationProbeProc.output = ""
        _durationProbeProc.command = [
            "ffprobe", "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            target
        ]
        _durationProbeProc.running = true
    }

    readonly property real _baseLyricsPosition: {
        const dur = root._safeValidDuration(currentDuration)
        const mprisRaw = Number(mprisPlayer?.position)
        const mpdPosition = root._safeBoundedPosition(currentPosition, dur)
        const mpdSampleFresh = root._lastMpdPositionSampleMs > 0
            && (Date.now() - root._lastMpdPositionSampleMs) < 1500
        const mprisMatched = root.mprisMatchesCurrentTrack()
        if (mprisMatched && Number.isFinite(mprisRaw) && mprisRaw > 0) {
            const mprisPosition = root._safeBoundedPosition(mprisRaw, dur)
            if (mpdSampleFresh && Math.abs(mprisPosition - mpdPosition) > 0.35)
                return mpdPosition
            if (mprisPosition > 0)
                return mprisPosition
        }
        return mpdPosition
    }

    function _reanchorLyricsPosition(pos: real, snap = true): void {
        const cleanPos = Math.max(0, Number(pos) || 0)
        const now = Date.now()
        if (!snap && root.playing && root._lyricsAnchorMs > 0) {
            const predicted = root._lyricsAnchorPos + Math.max(0, (now - root._lyricsAnchorMs) / 1000)
            const drift = cleanPos - predicted
            if (Math.abs(drift) <= 0.04)
                return
            if (Math.abs(drift) <= 0.28) {
                const blended = predicted + drift * 0.45
                root._lyricsAnchorPos = blended
                root._lyricsAnchorMs = now
                root._lyricsLivePos = blended
                return
            }
        }
        root._lyricsAnchorPos = cleanPos
        root._lyricsAnchorMs = now
        root._lyricsLivePos = cleanPos
    }

    property bool _syncingLivePosition: false

    function livePosition(): real {
        if (root.playing && root._lyricsAnchorMs > 0) {
            const elapsed = Math.max(0, (Date.now() - root._lyricsAnchorMs) / 1000)
            const nextPos = root._lyricsAnchorPos + elapsed
            return root.currentDuration > 0
                ? Math.min(root.currentDuration, Math.max(0, nextPos))
                : Math.max(0, nextPos)
        }
        return Math.max(0, Number(root.currentPosition) || 0)
    }

    on_BaseLyricsPositionChanged: {
        if (!root._syncingLivePosition)
            root._reanchorLyricsPosition(root._baseLyricsPosition, false)
    }
    onCurrentPositionChanged: {
        if (!root._syncingLivePosition)
            root._reanchorLyricsPosition(root.currentPosition, false)
    }
    onPlayingChanged: root._reanchorLyricsPosition(root._baseLyricsPosition, true)

    readonly property real lyricsPosition: {
        if (root.playing && root._lyricsAnchorMs > 0) {
            const dur = root.currentDuration
            return dur > 0
                ? Math.min(dur, Math.max(0, root._lyricsLivePos))
                : Math.max(0, root._lyricsLivePos)
        }
        return root._baseLyricsPosition
    }
    readonly property bool hasLocalLyrics: localLyricsLines.length > 0
    readonly property int localLyricsActiveIndex: {
        if (!localLyricsSynced || localLyricsLines.length === 0)
            return -1
        const position = lyricsPosition
        let index = -1
        for (let i = 0; i < localLyricsLines.length; i++) {
            const time = Number(localLyricsLines[i]?.time ?? -1)
            if (!Number.isFinite(time) || time < 0)
                continue
            if (time <= position)
                index = i
            else
                break
        }
        return index
    }

    readonly property bool playing: mprisAvailable
        ? (mprisPlayer?.isPlaying ?? false)
        : mpdState === "play"
    readonly property bool paused: !playing
    readonly property bool hasQueue: activeQueue.length > 0
    readonly property bool hasCurrentTrack:
        currentIndex >= 0 && currentIndex < activeQueue.length
    readonly property bool canGoPrevious:
        hasCurrentTrack && (currentIndex > 0 || repeatMode === 2 || (shuffleMode && activeQueue.length > 1) || currentPosition > 3)
    readonly property bool canGoNext:
        hasCurrentTrack && (currentIndex < activeQueue.length - 1 || repeatMode === 2 || (shuffleMode && activeQueue.length > 1))

    readonly property string mpdDispatchPath:
        FileUtils.trimFileProtocol(String(Qt.resolvedUrl("../scripts/mpd-dispatch")))
    readonly property string nativeDispatchPath: mpdDispatchPath

    function _trackForIdentity(uri: string, path: string): var {
        const wantedUri = String(uri ?? "")
        const wantedPath = String(path ?? "")
        for (const track of activeQueue) {
            if ((wantedUri && String(track?.uri ?? "") === wantedUri)
                    || (wantedPath && String(track?.path ?? "") === wantedPath))
                return track
        }
        for (const track of libraryTracks) {
            if ((wantedUri && String(track?.uri ?? "") === wantedUri)
                    || (wantedPath && String(track?.path ?? "") === wantedPath))
                return track
        }
        return null
    }

    function _applyCurrentTrack(track, forceResetDuration = false): void {
        if (!track) {
            currentTitle = currentPath.length > 0
                ? currentPath.substring(currentPath.lastIndexOf("/") + 1) : ""
            currentArtist = ""
            currentAlbum = ""
            currentArt = ""
            if (forceResetDuration)
                currentDuration = 0
            return
        }
        const nextUri = String(track.uri ?? "")
        const nextPath = String(track.path ?? track.uri ?? "")
        const trackChanged = forceResetDuration
            || (nextUri.length > 0 && nextUri !== currentUri)
            || (nextPath.length > 0 && nextPath !== currentPath)
        currentUri = nextUri
        currentPath = nextPath
        currentTitle = String(track.title ?? "")
        currentArtist = String(track.artist ?? "")
        currentAlbum = String(track.album ?? "")
        currentArt = String(track.art ?? "")
        const probedDur = nextPath.length > 0 ? root._safeValidDuration(root._probedDurations[nextPath] ?? 0) : 0
        const trackDur = root._safeValidDuration(track.duration ?? 0)
        const resolvedDur = trackDur > 0 ? trackDur : probedDur
        if (trackChanged) {
            currentDuration = resolvedDur
        } else if (resolvedDur > 0 || currentDuration <= 0) {
            currentDuration = resolvedDur
        }
    }

    function _applyPayload(payload, includeLibrary = false): void {
        if (!payload || payload.connected === false) {
            mpdConnected = false
            if (payload?.error) error = String(payload.error)
            return
        }

        mpdConnected = true
        HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)
        if (String(payload.musicRoot ?? "").length > 0)
            detectedLibraryFolder = String(payload.musicRoot)

        if (includeLibrary) {
            libraryTracks = payload.tracks ?? []
            playlists = payload.playlists ?? []
        }

        if (Array.isArray(payload.queue))
            activeQueue = payload.queue

        const status = payload.status ?? {}
        // MPD can remain connected while its decoder reports a failure.
        // Keep the server's status error visible instead of treating a
        // successful socket poll as successful audio decoding.
        error = String(status.error ?? "").trim()
        mpdState = String(status.state ?? "stop")
        const prevUri = currentUri
        const prevPath = currentPath
        const prevIndex = currentIndex
        const prevQueueId = currentQueueId
        const prevDuration = root._safeValidDuration(currentDuration)
        currentIndex = Number(status.song ?? -1)
        currentQueueId = Number(status.songid ?? -1)
        if (currentIndex >= 0)
            resumeIndex = currentIndex
        _lastMpdPositionSampleMs = Date.now()
        currentPosition = Math.max(0, Number(status.elapsed ?? 0) || 0)
        const rawStatusDur = Number(status.duration ?? 0) || 0
        const statusDur = root._safeValidDuration(rawStatusDur)
        const mpdVolume = Number(status.volume)
        if (Number.isFinite(mpdVolume) && mpdVolume >= 0)
            volume = Math.max(0, Math.min(1, mpdVolume / 100))
        shuffleMode = String(status.random ?? "0") === "1"
        if (typeof nextQueueIndex === "number") {
            const rawNext = String(status.nextsong ?? "").trim()
            const parsedNext = rawNext.length > 0 ? Number(rawNext) : -1
            nextQueueIndex = Number.isFinite(parsedNext) && parsedNext >= 0 ? Math.floor(parsedNext) : -1
        }
        const mpdRepeat = String(status.repeat ?? "0") === "1"
        const mpdSingle = String(status.single ?? "0") === "1"
        repeatMode = (mpdRepeat && mpdSingle)
            ? 1
            : (mpdRepeat ? 2 : 0)

        const current = payload.current ?? (
            currentIndex >= 0 && currentIndex < activeQueue.length
                ? activeQueue[currentIndex] : null
        )
        if (current) {
            const nextUri = String(current.uri ?? "")
            const nextPath = String(current.path ?? current.uri ?? "")
            const trackChanged = (nextUri.length > 0 && nextUri !== prevUri)
                || (nextPath.length > 0 && nextPath !== prevPath)
                || (currentQueueId >= 0 && prevQueueId >= 0 && currentQueueId !== prevQueueId)
                || (currentIndex >= 0 && prevIndex >= 0 && currentIndex !== prevIndex)
            if (trackChanged) {
                root._ignoreMprisUntilMs = Date.now() + 1800
                mprisGateExpiryTimer.restart()
                root._reanchorLyricsPosition(currentPosition, true)
            }
            _applyCurrentTrack(current, trackChanged)
            const curTrackDur = root._safeValidDuration(current.duration ?? 0)
            const probedDur = nextPath.length > 0
                ? root._safeValidDuration(root._probedDurations[nextPath] ?? 0)
                : 0
            let resolvedDur = statusDur > 0 ? statusDur
                : (curTrackDur > 0 ? curTrackDur
                    : (probedDur > 0 ? probedDur : 0))
            if (resolvedDur <= 0 && !trackChanged && prevDuration > 0)
                resolvedDur = prevDuration
            if (resolvedDur <= 0 && root.mprisMatchesCurrentTrack())
                resolvedDur = root._safeValidDuration(mprisPlayer?.length ?? 0)
            currentDuration = resolvedDur
            if (currentDuration <= 0 && nextPath.length > 0)
                root._probeCurrentDuration(nextPath)
        } else {
            const resumable = mpdState === "stop"
                && resumeIndex >= 0 && resumeIndex < activeQueue.length
                ? activeQueue[resumeIndex] : null
            if (resumable) {
                currentIndex = resumeIndex
                currentPosition = 0
                const resumableChanged = String(resumable.path ?? "") !== prevPath
                    || String(resumable.uri ?? "") !== prevUri
                _applyCurrentTrack(resumable, resumableChanged)
                const resumableDur = root._safeValidDuration(resumable.duration ?? 0)
                const probedDur = currentPath.length > 0
                    ? root._safeValidDuration(root._probedDurations[currentPath] ?? 0)
                    : 0
                const fallbackDur = statusDur > 0 ? statusDur
                    : (resumableDur > 0 ? resumableDur
                        : (probedDur > 0 ? probedDur
                            : (root.mprisMatchesCurrentTrack()
                                ? root._safeValidDuration(mprisPlayer?.length ?? 0)
                                : 0)))
                currentDuration = fallbackDur
                if (currentDuration <= 0 && currentPath.length > 0)
                    root._probeCurrentDuration(currentPath)
            } else {
                currentIndex = -1
                currentQueueId = -1
                currentUri = ""
                currentPath = ""
                currentTitle = ""
                currentArtist = ""
                currentAlbum = ""
                currentArt = ""
                currentDuration = 0
                currentPosition = 0
                if (activeQueue.length === 0)
                    resumeIndex = -1
            }
        }
    }

    function _isCreditOrHeaderLine(text: string): bool {
        const cleaned = String(text ?? "").replace(/<[^>]+>|\[[^\]]+\]/g, " ").replace(/\s+/g, " ").trim()
        if (!cleaned)
            return false
        if (/^\s*\[(?:Verse|Chorus|Hook|Bridge|Intro|Outro|Pre-Chorus|Interlude|Instrumental|Solo|Guitar\s*Solo)[^\]]*\]\s*$/i.test(String(text ?? "").trim()))
            return true
        const m = cleaned.match(/^([^:：]{1,28})\s*[:：]\s*(.+)$/)
        if (!m)
            return false
        const compactHead = m[1].replace(/\s+/g, "").trim()
        if (!compactHead)
            return false
        if (compactHead.length >= 1 && compactHead.length <= 12
                && /^[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af/・·&]+$/.test(compactHead))
            return true
        const lower = compactHead.toLowerCase()
        return [
            "lyricsby", "lyricist", "writtenby", "composedby", "composer", "musicby",
            "producedby", "producer", "arrangedby", "arranger", "mixedby", "mixing",
            "masteredby", "mastering", "recordedby", "vocalsby", "publishedby",
            "copyright", "artist", "artists", "album", "title", "songtitle", "songstitle",
            "singer", "vocal", "vocals", "guitar", "bass", "drums", "piano", "keyboard",
            "strings", "editor", "subtitles", "transcribedby", "syncedby", "lrcby",
            "sángtác", "lời", "nhạc", "hoàâm", "hòaâm", "phốikhí",
            "biêntập", "thựchiện", "casĩ", "trìnhbày", "biểudiễn", "thuâm"
        ].includes(lower)
    }

    function _filterLyricsLines(lines): var {
        if (!Array.isArray(lines))
            return []
        return lines.filter(line => !root._isCreditOrHeaderLine(String(line?.text ?? "")))
    }

    function _clearLocalLyrics(status = "idle"): void {
        localLyricsLines = []
        localLyricsPath = ""
        localLyricsSynced = false
        localLyricsStatus = status
    }

    function refreshLocalLyrics(): void {
        if (!root._live)
            return
        const path = String(currentPath ?? "").trim()
        _pendingLyricsPath = path
        if (_lyricsDownloadProc.running)
            _lyricsDownloadProc.running = false
        if (path.length === 0 || path.includes("://")) {
            if (_lyricsProc.running)
                _lyricsProc.running = false
            _pendingLyricsPath = ""
            _clearLocalLyrics(path.length === 0 ? "idle" : "not_found")
            return
        }
        localLyricsStatus = "loading"
        if (_lyricsProc.running) {
            _lyricsProc.running = false
            return
        }
        _startPendingLyrics()
    }

    function _startPendingLyrics(): void {
        if (!root._live || _lyricsProc.running || _pendingLyricsPath.length === 0)
            return
        const path = _pendingLyricsPath
        _pendingLyricsPath = ""
        _lyricsProc.requestedPath = path
        _lyricsProc.output = ""
        _lyricsProc.command = [root.nativeDispatchPath, "lyrics", path]
        _lyricsProc.running = true
    }

    function _probeNativeMpd(): void {
        if (!enabled || _nativeBackendInfoProc.running)
            return
        _nativeBackendInfoProc.output = ""
        _nativeBackendInfoProc.running = true
    }

    function _startNativeMpdBridge(): void {
        if (!enabled || !_nativeMpdEligible)
            return

        if (!_mpdDaemonProc.running) {
            if (typeof HostServices.MprisController?.yieldMpdMprisToDaemon === "function")
                HostServices.MprisController.yieldMpdMprisToDaemon(mpdHost, mpdPort)
            const command = [
                root.nativeDispatchPath, "mpd-daemon",
                "--host", mpdHost,
                "--port", String(mpdPort)
            ]
            const hostLower = String(mpdHost ?? "").toLowerCase()
            const isLocalDefault = (hostLower === "127.0.0.1" || hostLower === "localhost" || hostLower === "::1")
                && mpdPort === 6600
            if (!isLocalDefault)
                command.push("--mpris-name", "org.mpris.MediaPlayer2.mpd.alis")
            if (configuredLibraryFolder.length > 0)
                command.push("--music-root", configuredLibraryFolder)
            _mpdDaemonProc.command = command
            _mpdDaemonProc.running = true
        }

        mpdSubscribeRetryTimer.restart()
    }

    function _stopNativeMpdBridge(): void {
        _mpdSubscriptionActive = false
        mpdSubscribeRetryTimer.stop()
        mpdDaemonRetryTimer.stop()
        if (_mpdSubscriptionProc.running)
            _mpdSubscriptionProc.running = false
        if (_mpdDaemonProc.running)
            _mpdDaemonProc.running = false
    }

    function _restartNativeMpdBridge(): void {
        if (!_nativeMpdEligible || !enabled)
            return
        _stopNativeMpdBridge()
        Qt.callLater(root._startNativeMpdBridge)
    }

    function _handleMpdEvent(line): void {
        if (!root._live) return
        let event
        try {
            event = JSON.parse(String(line ?? ""))
        } catch (e) {
            return
        }

        const type = String(event?.type ?? "")
        if (type === "subscribed") {
            _mpdSubscriptionActive = true
            statusRefreshTimer.restart()
            return
        }

        if (type === "connection") {
            if (event.connected === false)
                mpdConnected = false
            else
                statusRefreshTimer.restart()
            return
        }

        if (type !== "changed")
            return

        const subsystems = Array.isArray(event.subsystems)
            ? event.subsystems.map(value => String(value)) : []
        if (subsystems.includes("database") || subsystems.includes("stored_playlist")) {
            playlistRescanTimer.restart()
            return
        }

        if (event.payload && typeof event.payload === "object") {
            if (root.mpdMutationPending) {
                root._deferredSubscriptionPayload = event.payload
                statusRefreshTimer.restart()
                return
            }
            root._deferredSubscriptionPayload = null
            root._applyPayload(event.payload, false)
            return
        }

        // Transport/state payload generation is fail-soft in the daemon.
        // Keep the compatibility refresh only when an event arrived without it.
        statusRefreshTimer.restart()
    }

    function _configurationChanged(): void {
        if (!enabled)
            return
        root.libraryLoaded = false
        if (_nativeMpdEligible)
            _restartNativeMpdBridge()
        if (!root.mprisOnlyDemand)
            Qt.callLater(root.rescan)
    }

    function setLibraryFolder(path: string): void {
        const normalized = FileUtils.trimFileProtocol(String(path ?? "")).trim()
        Config.setNestedValue("sidebar.music.libraryFolder", normalized)
        if (enabled) Qt.callLater(root.rescan)
    }

    function ensureLibraryLoaded(): void {
        if (!root._live || !root.enabled || root.libraryLoaded || root.scanning)
            return
        root.rescan()
    }

    function rescan(): void {
        if (!enabled || _scanProc.running) return
        scanning = true
        error = ""
        HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)
        _scanProc.command = [
            root.nativeDispatchPath, "mpd", "snapshot",
            mpdHost, String(mpdPort), configuredLibraryFolder, "--lean"
        ]
        _scanProc.running = true
    }

    function refreshStatus(): void {
        if (!enabled) return
        if (_scanProc.running) {
            root._statusRefreshQueued = true
            return
        }
        if (_statusProc.running) return
        root._statusRefreshQueued = false
        _statusProc.command = [
            root.nativeDispatchPath, "mpd", "status",
            mpdHost, String(mpdPort), configuredLibraryFolder
        ]
        _statusProc.running = true
    }

    function updateDatabase(): void {
        if (!root._live || !root.enabled) return
        _sendMpd("update", [])
        updateRescanTimer.restart()
    }

    function playLibrary(index: int): void {
        playQueue(libraryTracks, index, Translation.tr("Library"))
    }

    function playCollection(collection, index = 0): void {
        if (!collection) return
        playQueue(collection.tracks ?? [], index, String(collection.name ?? "Playlist"))
    }

    function playPath(path: string): void {
        const normalized = FileUtils.trimFileProtocol(String(path ?? "")).trim()
        if (normalized.length === 0) return
        const index = libraryTracks.findIndex(track =>
            String(track?.path ?? "") === normalized
                || String(track?.uri ?? "") === normalized)
        if (index < 0) {
            error = "not_in_mpd_library"
            return
        }
        playLibrary(index)
    }

    function enqueueTrack(track, playNow = true): void {
        if (!available || !track) return
        const uri = String(track?.uri ?? track?.path ?? "").trim()
        if (uri.length === 0) return

        if (playNow === true)
            root._beginTrackTransition(track)
        _enqueueRequests = [..._enqueueRequests, {
            uri: uri,
            playNow: playNow === true
        }]
        _scheduleMpdMutation("enqueue")
    }

    function _drainEnqueueRequests(): void {
        if (_activeMpdMutation !== "enqueue") return
        if (_enqueueProc.running || _enqueueRequests.length === 0) return
        const request = _enqueueRequests[0]
        _enqueueRequests = _enqueueRequests.slice(1)
        _enqueueProc.output = ""
        _enqueueProc.command = [
            root.nativeDispatchPath, "mpd", "enqueue",
            mpdHost, String(mpdPort), configuredLibraryFolder,
            request.playNow ? "1" : "0", String(request.uri)
        ]
        _enqueueProc.running = true
    }

    function _trackUris(tracks): var {
        if (!Array.isArray(tracks)) return []
        const seen = new Set()
        const uris = []
        for (const track of tracks) {
            const uri = String(track?.uri ?? track?.path ?? "").trim()
            if (!uri || seen.has(uri)) continue
            seen.add(uri)
            uris.push(uri)
        }
        return uris
    }

    function enqueueTracks(tracks): void {
        if (!available) return
        const uris = _trackUris(tracks)
        if (uris.length === 0) return
        _bulkEnqueueRequests = [..._bulkEnqueueRequests, uris]
        _scheduleMpdMutation("bulk")
    }

    function _drainBulkEnqueueRequests(): void {
        if (_activeMpdMutation !== "bulk") return
        if (_bulkEnqueueProc.running || _bulkEnqueuePayloadWriting
                || _bulkEnqueueRequests.length === 0) return
        _bulkEnqueuePayloadWriting = true
        _saveMpdPayload(bulkEnqueuePayloadFile, JSON.stringify(_bulkEnqueueRequests[0]), root._startBulkEnqueuePayloadProcess)
    }

    function _startBulkEnqueuePayloadProcess(): void {
        if (!root._live || !_bulkEnqueuePayloadWriting) return
        _bulkEnqueuePayloadWriting = false
        if (_bulkEnqueueRequests.length === 0) return

        _bulkEnqueueRequests = _bulkEnqueueRequests.slice(1)
        _bulkEnqueueProc.output = ""
        _bulkEnqueueProc.command = [
            root.nativeDispatchPath, "mpd", "enqueue-many",
            mpdHost, String(mpdPort), configuredLibraryFolder,
            "@" + _bulkEnqueuePayloadPath
        ]
        _bulkEnqueueProc.running = true
    }

    function _failBulkEnqueuePayloadWrite(_error): void {
        _bulkEnqueuePayloadWriting = false
        if (!root._live) return
        if (_bulkEnqueueRequests.length > 0)
            _bulkEnqueueRequests = _bulkEnqueueRequests.slice(1)
        error = "mpd_bulk_enqueue_payload_failed"
        _finishMpdMutation()
    }

    function createPlaylist(name: string, tracks): void {
        _queuePlaylistRequest("playlist-create", name, tracks)
    }

    function addTracksToPlaylist(name: string, tracks): void {
        _queuePlaylistRequest("playlist-add", name, tracks)
    }

    function _queuePlaylistRequest(mode: string, name: string, tracks): void {
        if (!available) return
        const playlistName = String(name ?? "").trim()
        const uris = _trackUris(tracks)
        if (!playlistName || uris.length === 0) return
        _playlistRequests = [..._playlistRequests, {
            mode: mode,
            name: playlistName,
            uris: uris
        }]
        _scheduleMpdMutation("playlist")
    }

    function _drainPlaylistRequests(): void {
        if (_activeMpdMutation !== "playlist") return
        if (_playlistProc.running || _playlistPayloadWriting
                || _playlistRequests.length === 0) return
        _playlistPayloadWriting = true
        _saveMpdPayload(playlistPayloadFile, JSON.stringify(_playlistRequests[0].uris), root._startPlaylistPayloadProcess)
    }

    function _startPlaylistPayloadProcess(): void {
        if (!root._live || !_playlistPayloadWriting) return
        _playlistPayloadWriting = false
        if (_playlistRequests.length === 0) return

        const request = _playlistRequests[0]
        _playlistRequests = _playlistRequests.slice(1)
        _playlistProc.output = ""
        _playlistProc.command = [
            root.nativeDispatchPath, "mpd", request.mode,
            mpdHost, String(mpdPort), request.name,
            "@" + _playlistPayloadPath
        ]
        _playlistProc.running = true
    }

    function _failPlaylistPayloadWrite(_error): void {
        _playlistPayloadWriting = false
        if (!root._live) return
        if (_playlistRequests.length > 0)
            _playlistRequests = _playlistRequests.slice(1)
        error = "mpd_playlist_payload_failed"
        _finishMpdMutation()
    }

    function playQueue(queue, index = 0, name = ""): void {
        if (!available || !Array.isArray(queue) || queue.length === 0) return
        const valid = queue.filter(track =>
            String(track?.uri ?? track?.path ?? "").length > 0)
        if (valid.length === 0) return

        const rawIndex = Number(index)
        if (Number.isFinite(rawIndex) && rawIndex < 0)
            index = Math.floor(Math.random() * valid.length)
        else
            index = Math.max(0, Math.min(valid.length - 1, Number.isFinite(rawIndex) ? Math.floor(rawIndex) : 0))
        activeQueue = valid
        activeQueueName = String(name ?? "")
        root._beginTrackTransition(valid[index], index)
        error = ""

        _queueRequests = [..._queueRequests, {
            index: index,
            uris: valid.map(track => String(track.uri ?? track.path))
        }]
        _scheduleMpdMutation("queue")
    }

    function _drainQueueRequests(): void {
        if (_activeMpdMutation !== "queue") return
        if (_queueProc.running || _queuePayloadWriting
                || _queueRequests.length === 0) return
        _queuePayloadWriting = true
        _saveMpdPayload(queuePayloadFile, JSON.stringify(_queueRequests[0].uris), root._startQueuePayloadProcess)
    }

    function _saveMpdPayload(file, serialized: string, start): void {
        // An unchanged FileView write emits no saved() signal, including a
        // newly created file whose loaded flag is still false. Only reuse a
        // confirmed write: failed writes can leave new bytes in its cache.
        if (file.committedPayload === serialized) Qt.callLater(start)
        else file.setText(serialized)
    }

    function _resetFailedMpdPayload(file): void {
        file.committedPayload = ""
        // Reset the failed write's cached bytes so an identical retry writes
        // them again instead of silently becoming a FileView no-op.
        const path = file.path
        file.path = ""
        file.path = path
    }

    function _startQueuePayloadProcess(): void {
        if (!root._live || !_queuePayloadWriting) return
        _queuePayloadWriting = false
        if (_queueRequests.length === 0) return

        const request = _queueRequests[0]
        _queueRequests = _queueRequests.slice(1)
        _queueProc.output = ""
        _queueProc.command = [
            root.nativeDispatchPath, "mpd", "queue",
            mpdHost, String(mpdPort), String(request.index),
            "@" + _queuePayloadPath
        ]
        _queueProc.running = true
    }

    function _failQueuePayloadWrite(_error): void {
        _queuePayloadWriting = false
        if (!root._live) return
        if (_queueRequests.length > 0)
            _queueRequests = _queueRequests.slice(1)
        error = "mpd_queue_payload_failed"
        _finishMpdMutation()
    }

    function _scheduleStatusFallback(): void {
        if (!root._mpdSubscriptionActive)
            statusRefreshTimer.restart()
    }

    // Serialize intent before payload writes, not merely after Process starts.
    // A Play/Delete/Enqueue must never overtake Clear/Add from a pending queue.
    function _scheduleMpdMutation(kind: string): void {
        _mpdMutationKinds = [..._mpdMutationKinds, kind]
        _drainMpdMutations()
    }

    function _drainMpdMutations(): void {
        if (!root._live || _activeMpdMutation.length > 0 || _mpdMutationKinds.length === 0) return
        _activeMpdMutation = _mpdMutationKinds[0]
        _mpdMutationKinds = _mpdMutationKinds.slice(1)
        if (_activeMpdMutation === "queue") _drainQueueRequests()
        else if (_activeMpdMutation === "enqueue") _drainEnqueueRequests()
        else if (_activeMpdMutation === "bulk") _drainBulkEnqueueRequests()
        else if (_activeMpdMutation === "playlist") _drainPlaylistRequests()
        else if (_activeMpdMutation === "command") _drainCommandRequests()
    }

    function _finishMpdMutation(): void {
        _activeMpdMutation = ""
        if (_mpdMutationKinds.length === 0 && _deferredSubscriptionPayload) {
            const deferred = _deferredSubscriptionPayload
            _deferredSubscriptionPayload = null
            Qt.callLater(() => {
                if (typeof root !== "undefined" && root && root._live)
                    root._applyPayload(deferred, false)
            })
        }
        Qt.callLater(() => {
            if (typeof root !== "undefined" && root && root._live)
                root._drainMpdMutations()
        })
    }

    function _mutationFailure(output: string, fallback: string): void {
        try {
            error = String(JSON.parse(output || "{}").error ?? fallback)
        } catch (e) { error = fallback }
    }

    function _sendMpd(command: string, args): void {
        if (!root._live) return
        const cleanArgs = Array.isArray(args) ? args.slice() : []
        if (command === "seekcur"
                && _commandRequests.length > 0
                && _commandRequests[_commandRequests.length - 1].command === "seekcur") {
            const updated = _commandRequests.slice()
            updated[updated.length - 1] = { command: command, args: cleanArgs }
            _commandRequests = updated
            return
        }
        _commandRequests = [..._commandRequests, {
            command: command, args: cleanArgs
        }]
        _scheduleMpdMutation("command")
    }

    function _drainCommandRequests(): void {
        if (_activeMpdMutation !== "command" || _commandRequests.length === 0) return
        const request = _commandRequests[0]
        _commandRequests = _commandRequests.slice(1)
        _commandProc.output = ""
        _commandProc.command = [
            root.nativeDispatchPath, "mpd", "command",
            mpdHost, String(mpdPort), request.command, JSON.stringify(request.args)
        ]
        _commandProc.running = true
    }

    function togglePlaying(): void {
        // MPD remains authoritative while stopped. mpd-mpris may disappear
        // after an idle stop, so Play must wake the queue without the bridge.
        if (!playing && mpdState === "stop") {
            const index = currentIndex >= 0 && currentIndex < activeQueue.length
                ? currentIndex
                : (resumeIndex >= 0 && resumeIndex < activeQueue.length
                    ? resumeIndex : (activeQueue.length > 0 ? 0 : -1))
            if (index >= 0) {
                resumeIndex = index
                _sendMpd("play", [index])
                return
            }
        }

        const player = mprisPlayer
        if (!mpdMutationPending && player && (player.canTogglePlaying ?? false)) {
            player.togglePlaying()
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("pause", [playing ? 1 : 0])
    }

    function next(): void {
        let predictedIdx = -1
        let predictedTrack = null
        if (shuffleMode && typeof nextQueueIndex === "number" && nextQueueIndex >= 0 && nextQueueIndex < activeQueue.length) {
            predictedIdx = nextQueueIndex
            predictedTrack = activeQueue[predictedIdx]
        } else if (!shuffleMode && activeQueue.length > 0 && currentIndex >= 0) {
            if (currentIndex + 1 < activeQueue.length)
                predictedIdx = currentIndex + 1
            else if (repeatMode === 2)
                predictedIdx = 0
            if (predictedIdx >= 0)
                predictedTrack = activeQueue[predictedIdx]
        }
        root._beginTrackTransition(predictedTrack, predictedIdx)
        if (mpdConnected) {
            _sendMpd("next", [])
            return
        }
        const player = mprisPlayer
        if (!mpdMutationPending && player && HostServices.MprisController.canGoNextForPlayer(player)) {
            HostServices.MprisController.nextForPlayer(player, false)
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("next", [])
    }

    function previous(): void {
        if (root.livePosition() > 3) {
            seek(0)
            return
        }
        let predictedIdx = -1
        let predictedTrack = null
        if (!shuffleMode && activeQueue.length > 0 && currentIndex >= 0) {
            if (currentIndex > 0)
                predictedIdx = currentIndex - 1
            else if (repeatMode === 2)
                predictedIdx = activeQueue.length - 1
            if (predictedIdx >= 0)
                predictedTrack = activeQueue[predictedIdx]
        }
        root._beginTrackTransition(predictedTrack, predictedIdx)
        if (mpdConnected) {
            _sendMpd("previous", [])
            return
        }
        const player = mprisPlayer
        if (!mpdMutationPending && player && HostServices.MprisController.canGoPreviousForPlayer(player)) {
            HostServices.MprisController.previousForPlayer(player, false)
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("previous", [])
    }

    function jumpTo(index: int): void {
        if (index >= 0 && index < activeQueue.length) {
            root._beginTrackTransition(activeQueue[index], index)
            _sendMpd("play", [index])
        }
    }

    function removeQueueTrack(index: int): void {
        if (index < 0 || index >= activeQueue.length) return
        const track = activeQueue[index]
        const queueId = Number(track?.queueId ?? -1)
        if (Number.isFinite(queueId) && queueId >= 0)
            _sendMpd("deleteid", [Math.trunc(queueId)])
        else
            _sendMpd("delete", [index])
    }

    function clearQueue(): void {
        if (activeQueue.length === 0) return
        _sendMpd("clear", [])
    }

    function seek(seconds: real): void {
        const dur = root._safeValidDuration(currentDuration)
        const target = dur > 0
            ? Math.max(0, Math.min(dur, Number(seconds) || 0))
            : Math.max(0, Number(seconds) || 0)
        root._lastMpdPositionSampleMs = Date.now()
        currentPosition = target
        root._reanchorLyricsPosition(target, true)
        const player = mprisPlayer
        if (!mpdMutationPending && player && (player.canSeek ?? false)
                && (player.positionSupported ?? true)) {
            player.position = target
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("seekcur", [target])
    }

    function setVolume(value: real): void {
        const clamped = Math.max(0, Math.min(1, Number(value) || 0))
        volume = clamped
        const player = mprisPlayer
        if (!mpdMutationPending && player && (player.volumeSupported ?? false) && (player.canControl ?? false)) {
            player.volume = clamped
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("setvol", [Math.round(clamped * 100)])
    }

    function toggleShuffle(): void {
        const target = !shuffleMode
        shuffleMode = target
        _sendMpd("random", [target ? 1 : 0])
    }

    function setRepeatMode(mode: int): void {
        const target = ((Number(mode) || 0) % 3 + 3) % 3
        repeatMode = target
        // MPD expresses track repeat as repeat+single and queue repeat as repeat.
        _sendMpd("repeat", [target === 0 ? 0 : 1, target === 1 ? 1 : 0])
    }

    function cycleRepeatMode(): void {
        setRepeatMode((repeatMode + 1) % 3)
    }

    function pause(): void {
        if (!playing && mpdState !== "play")
            return
        const player = mprisPlayer
        if (!mpdMutationPending && player && (player.canPause ?? false)) {
            player.pause()
            root._scheduleStatusFallback()
            return
        }
        _sendMpd("pause", [1])
    }

    property int sleepTimerRemainingSec: 0
    property double _sleepDeadlineMs: 0
    readonly property bool sleepTimerActive: _sleepDeadlineMs > 0 || sleepTimerRemainingSec > 0

    function startSleepTimer(minutes: int): void {
        const mins = Math.max(1, Math.round(Number(minutes) || 0))
        root._sleepDeadlineMs = Date.now() + mins * 60000
        root.sleepTimerRemainingSec = mins * 60
    }

    function cancelSleepTimer(): void {
        root._sleepDeadlineMs = 0
        root.sleepTimerRemainingSec = 0
    }

    function _syncSleepTimer(): void {
        if (!root._live || root._sleepDeadlineMs <= 0)
            return
        const remMs = root._sleepDeadlineMs - Date.now()
        if (remMs <= 0) {
            root._sleepDeadlineMs = 0
            root.sleepTimerRemainingSec = 0
            root.pause()
        } else {
            root.sleepTimerRemainingSec = Math.max(1, Math.ceil(remMs / 1000))
        }
    }

    Connections {
        target: HostServices.Idle ?? null
        enabled: root._live && root._sleepDeadlineMs > 0
        function onResumed(): void {
            root._syncSleepTimer()
        }
    }

    Timer {
        id: sleepCountdownTimer
        interval: 1000
        repeat: true
        running: root._live && root._sleepDeadlineMs > 0
        onTriggered: root._syncSleepTimer()
    }

    Connections {
        target: HostServices.Idle ?? null
        ignoreUnknownSignals: true
        function onResumed(): void {
            if (!root._live || !root.enabled)
                return
            root.refreshStatus()
            if (root.playing)
                root._reanchorLyricsPosition(root.currentPosition, true)
        }
    }

    Connections {
        target: HostServices.MemoryPressureService ?? null
        ignoreUnknownSignals: true
        function onPressureExceeded(): void {
            if (!root._live || root.uiDemand || root.playing)
                return
            root._wordSyncUpgradedPaths = ({})
            root._probedDurations = ({})
            root._durationRefetchKeys = ({})
        }
    }

    function stop(): void {
        // Keep resume state in the MPD backend even if the MPRIS bridge is
        // reaped while idle.
        if (currentIndex >= 0 && currentIndex < activeQueue.length)
            resumeIndex = currentIndex
        _sendMpd("stop", [])
    }


    Component.onDestruction: {
        root._live = false
        root._pendingExternalFiles = []
        root._pendingLyricsPath = ""
        root._mpdMutationKinds = []
        root._queueRequests = []
        root._enqueueRequests = []
        root._bulkEnqueueRequests = []
        root._playlistRequests = []
        root._commandRequests = []
        root._stopNativeMpdBridge()
        for (const proc of [
            _nativeBackendInfoProc, _mpdDaemonProc, _mpdSubscriptionProc,
            _lyricsProc, _lyricsDownloadProc, _durationProbeProc,
            _scanProc, _statusProc, _commandProc, _queueProc,
            _enqueueProc, _bulkEnqueueProc, _playlistProc
        ]) {
            if (proc && proc.running)
                proc.running = false
        }
        for (const timer of [
            pollTimer, mprisBackgroundNudgeTimer, playbackPositionTimer, lyricsLiveTimer,
            mprisGateExpiryTimer, statusRefreshTimer, updateRescanTimer, playlistRescanTimer,
            sleepCountdownTimer,
            mpdDaemonRetryTimer, mpdSubscribeRetryTimer,
            _nativeBackendInfoFlushTimer, _lyricsFlushTimer, _lyricsDownloadFlushTimer,
            _durationProbeFlushTimer, _scanFlushTimer, _statusFlushTimer, _commandFlushTimer,
            _queueFlushTimer, _enqueueFlushTimer, _bulkEnqueueFlushTimer, _playlistFlushTimer
        ]) {
            if (timer)
                timer.stop()
        }
    }

    Component.onCompleted: {
        if (enabled) {
            HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)
            _probeNativeMpd()
            if ((Quickshell.env("FIXTURE_ROOT") ?? "").length === 0)
                root.refreshStatus()
            if (!root.mprisOnlyDemand)
                Qt.callLater(root.rescan)
        }
    }

    onEnabledChanged: {
        if (enabled) {
            HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)
            _probeNativeMpd()
            if ((Quickshell.env("FIXTURE_ROOT") ?? "").length === 0)
                root.refreshStatus()
            if (!root.mprisOnlyDemand)
                Qt.callLater(root.rescan)
        } else {
            root.libraryLoaded = false
            _stopNativeMpdBridge()
        }
    }

    onConfiguredLibraryFolderChanged: root._configurationChanged()
    onConfiguredHostChanged: root._configurationChanged()
    onConfiguredPortChanged: root._configurationChanged()
    onCurrentPathChanged: {
        root._reanchorLyricsPosition(root.currentPosition, true)
        root._lyricsFetchedPath = ""
        root._lyricsFetchedDurationSec = 0
        Qt.callLater(root.refreshLocalLyrics)
    }

    onCurrentDurationChanged: {
        const dur = root._safeValidDuration(root.currentDuration)
        const path = root.currentPath
        if (dur < 1 || !path || path.includes("://"))
            return
        if ((Quickshell.env("FIXTURE_ROOT") ?? "").length > 0)
            return
        const sameLyricsPath = root._lyricsFetchedPath === path
        const prevDur = sameLyricsPath ? root._lyricsFetchedDurationSec : 0
        const needsSyncRetry = !root.localLyricsSynced || root.localLyricsStatus === "not_found"
        const durDiffers = prevDur <= 0 || Math.abs(dur - prevDur) >= 2
        if (needsSyncRetry && durDiffers && root.localLyricsStatus !== "loading") {
            const refetchKey = path + "::" + String(Math.round(dur))
            if (!root._durationRefetchKeys[refetchKey]) {
                root._durationRefetchKeys = root._putBoundedCache(root._durationRefetchKeys, refetchKey, true, 256)
                if (root._wordSyncUpgradedPaths[path]) {
                    const nextMap = Object.assign({}, root._wordSyncUpgradedPaths)
                    delete nextMap[path]
                    root._wordSyncUpgradedPaths = nextMap
                }
                Qt.callLater(root.refreshLocalLyrics)
            }
        }
    }

    Process {
        id: _nativeBackendInfoProc
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        command: [root.nativeDispatchPath, "backend-info"]

        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _nativeBackendInfoFlushTimer.stop()
            root._nativeBackendChecked = true
            let mode = ""
            let mpdReady = false
            if (_exitCode === 0) {
                const lines = String(_nativeBackendInfoProc.output ?? "").split("\n")
                for (const rawLine of lines) {
                    const line = rawLine.trim()
                    const separator = line.indexOf("=")
                    if (separator <= 0)
                        continue
                    const key = line.substring(0, separator)
                    const value = line.substring(separator + 1)
                    if (key === "mode")
                        mode = value
                    else if (key === "alis-mpdd")
                        mpdReady = value === "ready"
                }
            }

            root._nativeMpdEligible = mpdReady && (mode === "rust" || mode === "auto")
            if (root._nativeMpdEligible && root.enabled) {
                root._startNativeMpdBridge()
            } else {
                root._stopNativeMpdBridge()
                if (root.enabled)
                    HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)
            }
        }

        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _nativeBackendInfoFlushTimer.stop()
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                _nativeBackendInfoProc.output = text ?? ""
                _nativeBackendInfoProc._stdoutDone = true
                if (_nativeBackendInfoProc._exited)
                    _nativeBackendInfoProc._finalize()
            }
        }

        onExited: (code, _status) => {
            if (!root._live) return
            _nativeBackendInfoProc._exited = true
            _nativeBackendInfoProc._exitCode = code
            if (_nativeBackendInfoProc._stdoutDone)
                _nativeBackendInfoProc._finalize()
            else
                _nativeBackendInfoFlushTimer.restart()
        }
    }

    Timer {
        id: _nativeBackendInfoFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_nativeBackendInfoProc._exited && !_nativeBackendInfoProc._finalized)
                _nativeBackendInfoProc._finalize()
        }
    }

    property double _mpdDaemonStartedMs: 0
    property int _mpdDaemonBackoffMs: 1500
    property double _mpdSubscribeStartedMs: 0
    property int _mpdSubscribeBackoffMs: 500

    Process {
        id: _mpdDaemonProc
        onStarted: root._mpdDaemonStartedMs = Date.now()
        onExited: (_code, _status) => {
            root._mpdSubscriptionActive = false
            if (_mpdSubscriptionProc.running)
                _mpdSubscriptionProc.running = false
            if (root._mpdDaemonStartedMs > 0 && (Date.now() - root._mpdDaemonStartedMs) > 10000)
                root._mpdDaemonBackoffMs = 1500
            else
                root._mpdDaemonBackoffMs = Math.min(60000, root._mpdDaemonBackoffMs * 2)
            if (root.enabled && root._nativeMpdEligible)
                mpdDaemonRetryTimer.restart()
        }
    }

    Process {
        id: _mpdSubscriptionProc
        command: [root.nativeDispatchPath, "mpd-subscribe"]

        stdout: SplitParser {
            onRead: line => root._handleMpdEvent(line)
        }

        onStarted: root._mpdSubscribeStartedMs = Date.now()
        onExited: (_code, _status) => {
            root._mpdSubscriptionActive = false
            if (root._mpdSubscribeStartedMs > 0 && (Date.now() - root._mpdSubscribeStartedMs) > 10000)
                root._mpdSubscribeBackoffMs = 500
            else
                root._mpdSubscribeBackoffMs = Math.min(60000, root._mpdSubscribeBackoffMs * 2)
            if (root.enabled && root._nativeMpdEligible)
                mpdSubscribeRetryTimer.restart()
        }
    }

    Timer {
        id: mpdDaemonRetryTimer
        interval: root._mpdDaemonBackoffMs
        repeat: false
        onTriggered: {
            if (root.enabled && root._nativeMpdEligible && !_mpdDaemonProc.running)
                root._startNativeMpdBridge()
        }
    }

    Timer {
        id: mpdSubscribeRetryTimer
        interval: root._mpdSubscribeBackoffMs
        repeat: false
        onTriggered: {
            if (root.enabled && root._nativeMpdEligible && !_mpdSubscriptionProc.running)
                _mpdSubscriptionProc.running = true
        }
    }

    function _advanceLivePosition(now: real): void {
        if (!root._live)
            return
        if (root._lyricsAnchorMs <= 0) {
            root._reanchorLyricsPosition(root._baseLyricsPosition)
            return
        }
        const elapsed = Math.max(0, (now - root._lyricsAnchorMs) / 1000)
        const nextPos = root._lyricsAnchorPos + elapsed
        root._lyricsLivePos = root.currentDuration > 0
            ? Math.min(root.currentDuration, nextPos)
            : nextPos
    }

    Timer {
        id: pollTimer
        interval: root.fallbackPollIntervalMs
        repeat: true
        running: root._live && root.enabled && !root._mpdSubscriptionActive
        onTriggered: root.refreshStatus()
    }

    Timer {
        id: mprisBackgroundNudgeTimer
        interval: 1000
        repeat: true
        running: root._live && root.enabled && root.playing && !root.uiDemand && root.mprisAvailable
        onTriggered: {
            root._lastMprisNudgeMs = Date.now()
            root.mprisPlayer?.positionChanged()
        }
    }

    Timer {
        id: playbackPositionTimer
        interval: 500
        repeat: true
        running: root._live && root.enabled && root.playing && root.uiDemand
        onTriggered: {
            const now = Date.now()
            if (root.mprisAvailable && (now - root._lastMprisNudgeMs) >= 480) {
                root._lastMprisNudgeMs = now
                root.mprisPlayer?.positionChanged()
            }
            if (!root._mpdSubscriptionActive
                    && (Quickshell.env("FIXTURE_ROOT") ?? "").length === 0
                    && (now - root._lastMpdStatusRequestMs) >= 1800) {
                root._lastMpdStatusRequestMs = now
                root.refreshStatus()
            }
            if (!lyricsLiveTimer.running)
                root._advanceLivePosition(now)
            if (root.playing) {
                const syncedPos = root.livePosition()
                if (Math.abs(syncedPos - root.currentPosition) >= 0.05) {
                    root._syncingLivePosition = true
                    root.currentPosition = syncedPos
                    root._syncingLivePosition = false
                }
            }
        }
    }

    property bool lyricsUiVisible: true

    Timer {
        id: lyricsLiveTimer
        interval: 33
        repeat: true
        running: root._live && root.enabled && root.playing && root.uiDemand && root.lyricsUiVisible
            && root.localLyricsSynced && root.localLyricsLines.length > 0
        onTriggered: root._advanceLivePosition(Date.now())
    }

    Timer {
        id: mprisGateExpiryTimer
        interval: 1850
        repeat: false
        onTriggered: root._mprisGateVersion++
    }

    Timer {
        id: statusRefreshTimer
        interval: 180
        repeat: false
        onTriggered: root.refreshStatus()
    }

    Timer {
        id: updateRescanTimer
        interval: 2200
        repeat: false
        onTriggered: root.rescan()
    }

    Timer {
        id: playlistRescanTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (root.mprisOnlyDemand && !root.libraryLoaded)
                return
            if (_scanProc.running) {
                restart()
                return
            }
            root.rescan()
        }
    }

    FileView {
        id: queuePayloadFile
        property string committedPayload: ""
        path: Qt.resolvedUrl(root._queuePayloadPath)
        watchChanges: false
        printErrors: false
        onLoaded: committedPayload = text()
        onSaved: { committedPayload = text(); root._startQueuePayloadProcess() }
        onSaveFailed: error => { root._resetFailedMpdPayload(queuePayloadFile); root._failQueuePayloadWrite(error) }
    }

    FileView {
        id: bulkEnqueuePayloadFile
        property string committedPayload: ""
        path: Qt.resolvedUrl(root._bulkEnqueuePayloadPath)
        watchChanges: false
        printErrors: false
        onLoaded: committedPayload = text()
        onSaved: { committedPayload = text(); root._startBulkEnqueuePayloadProcess() }
        onSaveFailed: error => { root._resetFailedMpdPayload(bulkEnqueuePayloadFile); root._failBulkEnqueuePayloadWrite(error) }
    }

    FileView {
        id: playlistPayloadFile
        property string committedPayload: ""
        path: Qt.resolvedUrl(root._playlistPayloadPath)
        watchChanges: false
        printErrors: false
        onLoaded: committedPayload = text()
        onSaved: { committedPayload = text(); root._startPlaylistPayloadProcess() }
        onSaveFailed: error => { root._resetFailedMpdPayload(playlistPayloadFile); root._failPlaylistPayloadWrite(error) }
    }

    Process {
        id: _lyricsProc
        property string requestedPath: ""
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false

        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _lyricsFlushTimer.stop()
            const code = _exitCode
            const requestedPath = _lyricsProc.requestedPath
            if (requestedPath === root.currentPath) {
                if (code !== 0) {
                    root._clearLocalLyrics("error")
                } else {
                    try {
                        const payload = JSON.parse(_lyricsProc.output || "{}")
                        root.localLyricsStatus = String(payload.status ?? "not_found")
                        root.localLyricsPath = String(payload.path ?? "")
                        root.localLyricsSynced = payload.synced === true
                        root.localLyricsLines = root._filterLyricsLines(payload.lines ?? [])
                        const canFetchOnline = !requestedPath.includes("://")
                            && root.currentTitle.trim().length > 0
                            && (Quickshell.env("FIXTURE_PORT") ?? "").length === 0
                        if (root.localLyricsStatus === "not_found" && canFetchOnline) {
                            root.localLyricsStatus = "loading"
                            root._lyricsFetchedPath = requestedPath
                            root._lyricsFetchedDurationSec = Math.round(root.currentDuration || 0)
                            if (_lyricsDownloadProc.running)
                                _lyricsDownloadProc.running = false
                            _lyricsDownloadProc.upgradeOnly = false
                            _lyricsDownloadProc.requestedPath = requestedPath
                            _lyricsDownloadProc.output = ""
                            _lyricsDownloadProc.command = [
                                "/usr/bin/python3",
                                `${Directories.scriptsPath}/lyrics/lyrics.py`,
                                "--save-lrc",
                                requestedPath,
                                root.currentTitle,
                                root.currentArtist,
                                String(Math.round(root.currentDuration || 0)),
                                root.currentAlbum
                            ]
                            _lyricsDownloadProc.running = true
                        } else if (root.localLyricsStatus === "ok"
                                && payload.wordSynced !== true
                                && canFetchOnline
                                && !root._wordSyncUpgradedPaths[requestedPath]) {
                            root._wordSyncUpgradedPaths = root._putBoundedCache(root._wordSyncUpgradedPaths, requestedPath, true, 256)
                            root._lyricsFetchedPath = requestedPath
                            root._lyricsFetchedDurationSec = Math.round(root.currentDuration || 0)
                            if (_lyricsDownloadProc.running)
                                _lyricsDownloadProc.running = false
                            _lyricsDownloadProc.upgradeOnly = true
                            _lyricsDownloadProc.requestedPath = requestedPath
                            _lyricsDownloadProc.output = ""
                            _lyricsDownloadProc.command = [
                                "/usr/bin/python3",
                                `${Directories.scriptsPath}/lyrics/lyrics.py`,
                                "--upgrade-word-sync",
                                requestedPath,
                                root.currentTitle,
                                root.currentArtist,
                                String(Math.round(root.currentDuration || 0)),
                                root.currentAlbum
                            ]
                            _lyricsDownloadProc.running = true
                        }
                    } catch (e) {
                        root._clearLocalLyrics("error")
                    }
                }
            }
            if (root._pendingLyricsPath.length > 0)
                Qt.callLater(root._startPendingLyrics)
        }

        stdout: StdioCollector {
            onStreamFinished: {
                _lyricsProc.output = text ?? ""
                _lyricsProc._stdoutDone = true
                if (_lyricsProc._exited)
                    _lyricsProc._finalize()
            }
        }

        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _lyricsFlushTimer.stop()
            }
        }

        onStarted: _lyricsProc.output = ""

        onExited: (code, _status) => {
            if (!root._live) return
            _lyricsProc._exited = true
            _lyricsProc._exitCode = code
            if (_lyricsProc._stdoutDone)
                _lyricsProc._finalize()
            else
                _lyricsFlushTimer.restart()
        }
    }

    Timer {
        id: _lyricsFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_lyricsProc._exited && !_lyricsProc._finalized)
                _lyricsProc._finalize()
        }
    }

    Process {
        id: _lyricsDownloadProc
        property string requestedPath: ""
        property bool upgradeOnly: false
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false

        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _lyricsDownloadFlushTimer.stop()
            const code = _exitCode
            const requestedPath = _lyricsDownloadProc.requestedPath
            if (requestedPath !== root.currentPath)
                return
            if (code !== 0) {
                if (!_lyricsDownloadProc.upgradeOnly)
                    root._clearLocalLyrics("not_found")
                return
            }
            try {
                const payload = JSON.parse(_lyricsDownloadProc.output || "{}")
                if (_lyricsDownloadProc.upgradeOnly) {
                    if (payload.status === "ok"
                            && Array.isArray(payload.lines)
                            && payload.lines.length > 0
                            && (payload.wordSynced === true || (!root.localLyricsSynced && payload.synced === true))) {
                        root.localLyricsStatus = "ok"
                        root.localLyricsPath = String(payload.path ?? root.localLyricsPath)
                        root.localLyricsSynced = payload.synced === true
                        root.localLyricsLines = root._filterLyricsLines(payload.lines)
                    }
                    return
                }
                root.localLyricsStatus = String(payload.status ?? "not_found")
                root.localLyricsPath = String(payload.path ?? "")
                root.localLyricsSynced = payload.synced === true
                root.localLyricsLines = root._filterLyricsLines(payload.lines ?? [])
            } catch (e) {
                if (!_lyricsDownloadProc.upgradeOnly)
                    root._clearLocalLyrics("not_found")
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                _lyricsDownloadProc.output = text ?? ""
                _lyricsDownloadProc._stdoutDone = true
                if (_lyricsDownloadProc._exited)
                    _lyricsDownloadProc._finalize()
            }
        }

        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _lyricsDownloadFlushTimer.stop()
            }
        }

        onStarted: _lyricsDownloadProc.output = ""

        onExited: (code, _status) => {
            if (!root._live) return
            _lyricsDownloadProc._exited = true
            _lyricsDownloadProc._exitCode = code
            if (_lyricsDownloadProc._stdoutDone)
                _lyricsDownloadProc._finalize()
            else
                _lyricsDownloadFlushTimer.restart()
        }
    }

    Timer {
        id: _lyricsDownloadFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_lyricsDownloadProc._exited && !_lyricsDownloadProc._finalized)
                _lyricsDownloadProc._finalize()
        }
    }

    Process {
        id: _durationProbeProc
        property string targetPath: ""
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _durationProbeFlushTimer.stop()
            const path = _durationProbeProc.targetPath
            if (_exitCode !== 0 || !path)
                return
            const dur = root._safeValidDuration(parseFloat(_durationProbeProc.output.trim()))
            if (dur <= 0)
                return
            root._probedDurations = root._putBoundedCache(root._probedDurations, path, dur, 256)
            if (root.currentPath === path && root._safeValidDuration(root.currentDuration) <= 0)
                root.currentDuration = dur
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _durationProbeFlushTimer.stop()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _durationProbeProc.output = text ?? ""
                _durationProbeProc._stdoutDone = true
                if (_durationProbeProc._exited)
                    _durationProbeProc._finalize()
            }
        }
        onStarted: _durationProbeProc.output = ""
        onExited: (code, _status) => {
            if (!root._live) return
            _durationProbeProc._exited = true
            _durationProbeProc._exitCode = code
            if (_durationProbeProc._stdoutDone)
                _durationProbeProc._finalize()
            else
                _durationProbeFlushTimer.restart()
        }
    }

    Timer {
        id: _durationProbeFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_durationProbeProc._exited && !_durationProbeProc._finalized)
                _durationProbeProc._finalize()
        }
    }

    Process {
        id: _scanProc
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _scanFlushTimer.stop()
            if (_exitCode !== 0) {
                root.mpdConnected = false
                try {
                    const payload = JSON.parse(_scanProc.output || "{}")
                    root.error = String(payload.error ?? "mpd_unavailable")
                } catch (e) {
                    root.error = "mpd_unavailable"
                }
                _scanProc.output = ""
                root.scanning = false
                if (root._statusRefreshQueued) {
                    root._statusRefreshQueued = false
                    Qt.callLater(root.refreshStatus)
                }
                return
            }
            try {
                const payload = JSON.parse(_scanProc.output || "{}")
                _scanProc.output = ""
                root._applyPayload(payload, true)
                if (payload && payload.connected !== false)
                    root.libraryLoaded = true
            } catch (e) {
                _scanProc.output = ""
                root.error = "mpd_snapshot_parse_failed"
            } finally {
                // Flip scanning=false AFTER libraryTracks/libraryLoaded are populated so
                // onScanningChanged listeners (e.g., AquaMind queued playback) see the loaded library.
                root.scanning = false
            }
            if (root._statusRefreshQueued) {
                root._statusRefreshQueued = false
                Qt.callLater(root.refreshStatus)
            }
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _scanFlushTimer.stop()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _scanProc.output = text ?? ""
                _scanProc._stdoutDone = true
                if (_scanProc._exited)
                    _scanProc._finalize()
            }
        }
        onStarted: _scanProc.output = ""
        onExited: (code, _status) => {
            if (!root._live) return
            _scanProc._exited = true
            _scanProc._exitCode = code
            if (_scanProc._stdoutDone)
                _scanProc._finalize()
            else
                _scanFlushTimer.restart()
        }
    }

    Timer {
        id: _scanFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_scanProc._exited && !_scanProc._finalized)
                _scanProc._finalize()
        }
    }

    Process {
        id: _statusProc
        property string output: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _statusFlushTimer.stop()
            if (_exitCode !== 0) {
                root.mpdConnected = false
                return
            }
            try {
                root._applyPayload(JSON.parse(_statusProc.output || "{}"), false)
            } catch (e) {
                root.error = "mpd_status_parse_failed"
            }
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _statusFlushTimer.stop()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _statusProc.output = text ?? ""
                _statusProc._stdoutDone = true
                if (_statusProc._exited)
                    _statusProc._finalize()
            }
        }
        onStarted: _statusProc.output = ""
        onExited: (code, _status) => {
            if (!root._live) return
            _statusProc._exited = true
            _statusProc._exitCode = code
            if (_statusProc._stdoutDone)
                _statusProc._finalize()
            else
                _statusFlushTimer.restart()
        }
    }

    Timer {
        id: _statusFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_statusProc._exited && !_statusProc._finalized)
                _statusProc._finalize()
        }
    }

    Process {
        id: _commandProc
        property string output: ""
        property bool _startObserved: false
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _commandFlushTimer.stop()
            if (_exitCode !== 0) root._mutationFailure(_commandProc.output, "mpd_command_failed")
            else root._scheduleStatusFallback()
            root._finishMpdMutation()
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _startObserved = false
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _commandFlushTimer.stop()
            } else if (!_startObserved && !_finalized && root._live) {
                _exited = true
                _exitCode = -1
                _stdoutDone = true
                _finalize()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _commandProc.output = text ?? ""
                _commandProc._stdoutDone = true
                if (_commandProc._exited)
                    _commandProc._finalize()
            }
        }
        onStarted: {
            _commandProc._startObserved = true
            _commandProc.output = ""
        }
        onExited: (code, _status) => {
            if (!root._live) return
            _commandProc._exited = true
            _commandProc._exitCode = code
            if (_commandProc._stdoutDone)
                _commandProc._finalize()
            else
                _commandFlushTimer.restart()
        }
    }

    Timer {
        id: _commandFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_commandProc._exited && !_commandProc._finalized)
                _commandProc._finalize()
        }
    }

    Process {
        id: _queueProc
        property string output: ""
        property bool _startObserved: false
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _queueFlushTimer.stop()
            if (_exitCode !== 0)
                root._mutationFailure(_queueProc.output, "mpd_queue_failed")
            else
                root._scheduleStatusFallback()

            root._finishMpdMutation()
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _startObserved = false
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _queueFlushTimer.stop()
            } else if (!_startObserved && !_finalized && root._live) {
                _exited = true
                _exitCode = -1
                _stdoutDone = true
                _finalize()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _queueProc.output = text ?? ""
                _queueProc._stdoutDone = true
                if (_queueProc._exited)
                    _queueProc._finalize()
            }
        }
        onStarted: {
            _queueProc._startObserved = true
            _queueProc.output = ""
        }
        onExited: (code, _status) => {
            if (!root._live) return
            _queueProc._exited = true
            _queueProc._exitCode = code
            if (_queueProc._stdoutDone)
                _queueProc._finalize()
            else
                _queueFlushTimer.restart()
        }
    }

    Timer {
        id: _queueFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_queueProc._exited && !_queueProc._finalized)
                _queueProc._finalize()
        }
    }

    Process {
        id: _enqueueProc
        property string output: ""
        property bool _startObserved: false
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _enqueueFlushTimer.stop()
            if (_exitCode !== 0) {
                root._mutationFailure(_enqueueProc.output, "mpd_enqueue_failed")
            } else {
                try {
                    root._applyPayload(JSON.parse(_enqueueProc.output || "{}"), false)
                } catch (e) {
                    root.error = "mpd_enqueue_parse_failed"
                }
            }
            root._finishMpdMutation()
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _startObserved = false
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _enqueueFlushTimer.stop()
            } else if (!_startObserved && !_finalized && root._live) {
                _exited = true
                _exitCode = -1
                _stdoutDone = true
                _finalize()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _enqueueProc.output = text ?? ""
                _enqueueProc._stdoutDone = true
                if (_enqueueProc._exited)
                    _enqueueProc._finalize()
            }
        }
        onStarted: {
            _enqueueProc._startObserved = true
            _enqueueProc.output = ""
        }
        onExited: (code, _status) => {
            if (!root._live) return
            _enqueueProc._exited = true
            _enqueueProc._exitCode = code
            if (_enqueueProc._stdoutDone)
                _enqueueProc._finalize()
            else
                _enqueueFlushTimer.restart()
        }
    }

    Timer {
        id: _enqueueFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_enqueueProc._exited && !_enqueueProc._finalized)
                _enqueueProc._finalize()
        }
    }

    Process {
        id: _bulkEnqueueProc
        property string output: ""
        property bool _startObserved: false
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _bulkEnqueueFlushTimer.stop()
            if (_exitCode !== 0) {
                root._mutationFailure(_bulkEnqueueProc.output, "mpd_bulk_enqueue_failed")
            } else {
                try {
                    root._applyPayload(JSON.parse(_bulkEnqueueProc.output || "{}"), false)
                } catch (e) {
                    root.error = "mpd_bulk_enqueue_parse_failed"
                }
            }
            root._finishMpdMutation()
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _startObserved = false
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _bulkEnqueueFlushTimer.stop()
            } else if (!_startObserved && !_finalized && root._live) {
                _exited = true
                _exitCode = -1
                _stdoutDone = true
                _finalize()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _bulkEnqueueProc.output = text ?? ""
                _bulkEnqueueProc._stdoutDone = true
                if (_bulkEnqueueProc._exited)
                    _bulkEnqueueProc._finalize()
            }
        }
        onStarted: {
            _bulkEnqueueProc._startObserved = true
            _bulkEnqueueProc.output = ""
        }
        onExited: (code, _status) => {
            if (!root._live) return
            _bulkEnqueueProc._exited = true
            _bulkEnqueueProc._exitCode = code
            if (_bulkEnqueueProc._stdoutDone)
                _bulkEnqueueProc._finalize()
            else
                _bulkEnqueueFlushTimer.restart()
        }
    }

    Timer {
        id: _bulkEnqueueFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_bulkEnqueueProc._exited && !_bulkEnqueueProc._finalized)
                _bulkEnqueueProc._finalize()
        }
    }

    Process {
        id: _playlistProc
        property string output: ""
        property bool _startObserved: false
        property bool _exited: false
        property int _exitCode: -1
        property bool _stdoutDone: false
        property bool _finalized: false
        function _finalize(): void {
            if (_finalized || !root._live)
                return
            _finalized = true
            _playlistFlushTimer.stop()
            if (_exitCode !== 0) {
                try {
                    const payload = JSON.parse(_playlistProc.output || "{}")
                    root.error = String(payload.error ?? "mpd_playlist_failed")
                } catch (e) {
                    root.error = "mpd_playlist_failed"
                }
            } else {
                root.error = ""
                playlistRescanTimer.restart()
            }
            root._finishMpdMutation()
        }
        onRunningChanged: {
            if (running) {
                output = ""
                _startObserved = false
                _exited = false
                _exitCode = -1
                _stdoutDone = false
                _finalized = false
                _playlistFlushTimer.stop()
            } else if (!_startObserved && !_finalized && root._live) {
                _exited = true
                _exitCode = -1
                _stdoutDone = true
                _finalize()
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                _playlistProc.output = text ?? ""
                _playlistProc._stdoutDone = true
                if (_playlistProc._exited)
                    _playlistProc._finalize()
            }
        }
        onStarted: {
            _playlistProc._startObserved = true
            _playlistProc.output = ""
        }
        onExited: (code, _status) => {
            if (!root._live) return
            _playlistProc._exited = true
            _playlistProc._exitCode = code
            if (_playlistProc._stdoutDone)
                _playlistProc._finalize()
            else
                _playlistFlushTimer.restart()
        }
    }

    Timer {
        id: _playlistFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (_playlistProc._exited && !_playlistProc._finalized)
                _playlistProc._finalize()
        }
    }
}
