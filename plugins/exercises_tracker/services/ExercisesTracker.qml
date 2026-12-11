pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.services as HostServices
import QtQuick
import Quickshell
import Quickshell.Io
import "ExercisesTrackerEngine.js" as Engine
import "BodyMetricsEngine.js" as BodyMetrics

Item {
    id: root
    objectName: "exercisesTrackerService"

    property string stateDir: Directories.nexusDbPath
    property string filePath: Directories.nexusExercisesTrackerPath
    readonly property string legacyFilePath: `${Directories.stateUserPath}/exercises-tracker/state.json`
    property string photosDir: Directories.nexusExercisesPhotosPath
    property bool _usingCustomPath: false
    property bool _legacyMigrationChecked: false
    property string resolvedPhotosDir: ""
    property string resolvedPhotosSource: "nexus-auto"
    property string resolvedPhotosVaultRelDir: ""
    property string resolvedPhotosReason: ""
    readonly property string bodyPhotosStorageMode: "auto"
    readonly property string bodyPhotosCustomDir: ""
    readonly property string effectivePhotosDir: root.resolvedPhotosDir.length > 0 ? root.resolvedPhotosDir : root.photosDir
    property string helperScriptPath: (HostServices.AlisIntergration?.exercisesTrackerHelperPath?.() ?? "")
        || decodeURIComponent(String(Qt.resolvedUrl("../scripts/integrations/exercises_tracker.py")).replace(/^(?:file:\/\/|qs:)/, ""))

    property bool ready: false
    property int revision: 0
    property bool presentationActive: false
    property var state: Engine.createEmptyState()

    readonly property string todayStr: Engine.formatDateStr(HostServices.DateTime?.todayDate ?? new Date())
    property string _lastTodayStr: todayStr
    property string selectedDate: Engine.formatDateStr(HostServices.DateTime?.todayDate ?? new Date())

    onTodayStrChanged: {
        const prev = root._lastTodayStr
        root._lastTodayStr = root.todayStr
        if (root.selectedDate === prev && root.selectedDate !== root.todayStr)
            root.selectedDate = root.todayStr
        root.revision += 1
    }

    readonly property var _workoutWriter: HostServices.AlisIntergration?.session?.zettelkasten ?? null
    property string _exportVaultPath: ""
    readonly property bool workoutExportPending: root._exportVaultPath.length > 0
    property bool photoImportBusy: false
    property string statusMessage: ""
    property string errorMessage: ""

    // Rest timer state synced 2-way with TimerService (Timer Edgebar & Bar indicator)
    property int _lastRestTotalSec: 90
    property string _lastRestExerciseName: ""
    property bool _wasCountdownRunning: false
    readonly property var _timerService: HostServices.TimerService ?? null
    readonly property bool _countdownActiveOnService: Boolean(
        root._timerService && (
            root._timerService.countdownRunning
            || (root._timerService.countdownSecondsLeft > 0
                && root._timerService.countdownSecondsLeft < root._timerService.countdownDuration)
        )
    )
    readonly property int restTotalSec: root._countdownActiveOnService
        ? Number(root._timerService.countdownDuration || root._lastRestTotalSec)
        : root._lastRestTotalSec
    readonly property int restRemainingSec: root._countdownActiveOnService
        ? Number(root._timerService.countdownSecondsLeft || 0)
        : 0
    readonly property bool restRunning: Boolean(
        root._timerService && root._timerService.countdownRunning && !root._timerService.countdownPaused
    )
    readonly property bool restPaused: Boolean(
        root._timerService && root._timerService.countdownRunning && root._timerService.countdownPaused
    )
    readonly property string restExerciseName: String(root._timerService?.countdownLabel ?? "").trim()
        || (root._countdownActiveOnService ? root._lastRestExerciseName : "")

    // Nexus exercise catalog & on-demand detail cache
    readonly property var _nexusService: HostServices.AlisIntergration?.nexus
        ?? HostServices.AlisIntergration?.session?.nexus
        ?? null
    readonly property string configuredVaultPath: {
        const fromNexus = String(root._nexusService?.configuredVaultPath ?? "").trim()
        if (fromNexus.length > 0)
            return fromNexus
        return String(Directories.nexusVaultPath ?? "").trim()
    }
    property var _vaultScannedExercises: []
    property string _lastScannedVaultPath: ""
    property var _exerciseDetailCache: ({})
    property int _detailRevision: 0
    property string _loadingDetailRelPath: ""
    property string _pendingDetailRelPath: ""
    function _toArray(v): var {
        if (Array.isArray(v))
            return v
        if (v && typeof v === "object" && typeof v.length === "number") {
            const out = []
            for (let i = 0; i < v.length; i++)
                out.push(v[i])
            return out
        }
        return []
    }

    property string activeNextExerciseId: ""
    property int activeNextSetIndex: -1

    readonly property var nexusExercises: {
        const fromService = root._toArray(root._nexusService?.collections?.exercises)
        if (fromService.length > 0)
            return fromService
        return root._vaultScannedExercises
    }

    property bool _dirEnsured: false
    property bool _loadError: false
    property bool _destroyed: false
    property bool _savePending: false
    property bool _writing: false
    property string _lastSavedText: ""
    property var _pendingPhotoRequest: null
    property var _deletePhotoQueue: []
    property bool _photoDirResolveQueued: false
    property int _plannerTrigger: 0
    property bool _syncingPlanner: false
    property bool _initialPlannerReconciled: false
    property var _pendingPlannerSyncDates: []
    property bool _syncingJournalWeight: false
    property string _lastSyncedJournalWeight: ""

    signal stateUpdated()
    signal workoutLogged(string dateStr)
    signal bodyCheckinAdded(var checkin)
    signal focusExerciseRequested(string exerciseId)

    onPresentationActiveChanged: {
        if (root.presentationActive)
            root._maybeScanVaultExercises()
    }

    onConfiguredVaultPathChanged: {
        root._exerciseDetailCache = ({})
        root._detailRevision++
        root._vaultScannedExercises = []
        root._lastScannedVaultPath = ""
        root.refreshPhotosDir()
        if (root.presentationActive)
            root._maybeScanVaultExercises()
    }

    onReadyChanged: {
        if (root.ready) {
            root.refreshPhotosDir()
            const ci = Persistent.states?.aquaCheckIn
            if (ci && String(ci.date || "") === root.todayStr && String(ci.weight || "").trim().length > 0)
                journalWeightSyncTimer.restart()
        }
    }
    onBodyPhotosStorageModeChanged: root.refreshPhotosDir()
    onBodyPhotosCustomDirChanged: root.refreshPhotosDir()

    onFilePathChanged: {
        if (root.filePath !== Directories.nexusExercisesTrackerPath)
            root._usingCustomPath = true
        root._legacyMigrationChecked = false
        root._dirEnsured = false
        if (root.filePath.length > 0 && (root._usingCustomPath || Config.ready))
            stateFileView.reload()
    }

    Connections {
        target: Config
        function onReadyChanged(): void {
            if (Config.ready && !root.ready && !root._usingCustomPath && root.filePath.length > 0)
                stateFileView.reload()
        }
    }

    readonly property var categories: Engine.CATEGORIES
    readonly property var routineOptions: {
        void root.revision
        const base = [
            { id: "upper_1", label: "Upper 1", icon: "fitness_center", custom: false },
            { id: "lower_1", label: "Lower 1", icon: "directions_run", custom: false },
            { id: "core_a", label: "Core A", icon: "self_improvement", custom: false },
            { id: "upper_2", label: "Upper 2", icon: "accessibility_new", custom: false },
            { id: "lower_2", label: "Lower 2", icon: "sports_martial_arts", custom: false },
            { id: "core_b", label: "Core B", icon: "flash_on", custom: false },
            { id: "rest", label: "Rest", icon: "spa", custom: false },
            { id: "custom", label: "Custom", icon: "tune", custom: false }
        ]
        const customList = root._toArray(root.state?.customTemplates)
        const extra = customList.map(t => ({
            id: String(t.id ?? ""),
            label: String(t.label ?? t.title ?? "Template"),
            icon: String(t.icon || "bookmark"),
            custom: true
        }))
        return base.concat(extra)
    }

    readonly property var personalRecords: {
        void root.revision
        return Engine.computePersonalRecords(root.state)
    }

    readonly property var weightTrend: {
        void root.revision
        return Engine.computeWeightTrend(root.state, 14)
    }

    readonly property var weeklyVolumeTrend: {
        void root.revision
        return Engine.computeRecentVolumeTrend(root.state, root.todayStr, 7)
    }

    readonly property var preferences: {
        void root.revision
        return root.state?.preferences ?? Engine.normalizePreferences({})
    }

    readonly property var bodyProfile: {
        void root.revision
        return root.state?.bodyProfile ?? Engine.normalizeBodyProfile({})
    }

    readonly property var circumferenceTrend: {
        void root.revision
        return Engine.computeCircumferenceTrend(root.state, 14)
    }

    readonly property var latestMeasurementSnapshot: {
        void root.revision
        const list = root._toArray(root.state?.bodyCheckins)
        const snap = {
            date: "",
            weightKg: 0,
            waistCm: 0,
            neckCm: 0,
            hipCm: 0,
            chestCm: 0,
            shouldersCm: 0,
            armCm: 0,
            thighCm: 0,
            calfCm: 0
        }
        const fields = ["weightKg", "waistCm", "neckCm", "hipCm", "chestCm", "shouldersCm", "armCm", "thighCm", "calfCm"]
        for (let i = 0; i < list.length; i++) {
            const bc = list[i]
            if (!bc)
                continue
            if (!snap.date && bc.date)
                snap.date = String(bc.date)
            for (let f = 0; f < fields.length; f++) {
                const k = fields[f]
                if (!(snap[k] > 0) && Number(bc[k]) > 0)
                    snap[k] = Number(bc[k])
            }
        }
        return snap
    }

    readonly property var latestBodyMetrics: {
        void root.revision
        const prof = root.bodyProfile
        const snap = root.latestMeasurementSnapshot
        return BodyMetrics.calculateMetrics({
            birthYear: prof.birthYear,
            gender: prof.gender,
            heightCm: prof.heightCm,
            bmiStandard: prof.bmiStandard,
            weightKg: snap.weightKg,
            waistCm: snap.waistCm,
            neckCm: snap.neckCm,
            hipCm: snap.hipCm
        })
    }

    readonly property var bodyTrendMatrix: {
        void root.revision
        const list = root._toArray(root.state?.bodyCheckins)
        const valid = list.filter(bc => bc && Number(bc.weightKg) > 0 && Number(bc.waistCm) > 0)
        if (valid.length < 2)
            return BodyMetrics.analyzeTrend(null, null)
        const latest = valid[0]
        let baseline = valid[1]
        for (let i = 1; i < valid.length; i++) {
            const cand = valid[i]
            const sameDay = String(latest.date || "") === String(cand.date || "")
            const latestMs = BodyMetrics.parseDateMs(sameDay ? (latest.createdAt || latest.date) : (latest.date || latest.createdAt))
            const cMs = BodyMetrics.parseDateMs(sameDay ? (cand.createdAt || cand.date) : (cand.date || cand.createdAt))
            if (Number.isFinite(latestMs) && Number.isFinite(cMs) && Math.abs(latestMs - cMs) >= 14 * 86400000) {
                baseline = cand
                break
            }
        }
        return BodyMetrics.analyzeTrend(baseline, latest)
    }

    readonly property var weeklyTemplates: {
        void root.revision
        return root.state?.weeklyTemplates ?? Engine.DEFAULT_WEEKLY_TEMPLATES
    }

    readonly property var todaySummary: {
        void root.revision
        return Engine.computeGlobalSummary(root.state, root.todayStr)
    }

    readonly property int streakDays: Number(root.todaySummary?.currentStreakDays ?? 0)
    readonly property real weeklyVolumeKg: Number(root.todaySummary?.weeklyVolumeKg ?? 0)

    readonly property var dayPlan: {
        void root.revision
        return Engine.computeDaySummary(root.state, root.selectedDate)
    }

    readonly property var daySupersetMeta: {
        void root.revision
        return Engine.computeSupersetMeta(root.dayPlan?.exercises ?? [])
    }

    readonly property var dayLastPerformanceMap: {
        void root.revision
        return Engine.buildDayLastPerformanceMap(root.state, root.selectedDate)
    }

    readonly property var weekStripDays: {
        void root.revision
        const anchor = Engine.parseLocalDate(root.selectedDate)
        const dow = anchor.getDay()
        const mondayOffset = dow === 0 ? -6 : (1 - dow)
        const mondayStr = Engine.addDaysStr(root.selectedDate, mondayOffset)
        const labels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        const items = []
        for (let i = 0; i < 7; i++) {
            const dStr = Engine.addDaysStr(mondayStr, i)
            const info = Engine.computeDaySummary(root.state, dStr)
            items.push({
                date: dStr,
                dayNumber: dStr.slice(8, 10),
                shortLabel: labels[i],
                isToday: dStr === root.todayStr,
                isSelected: dStr === root.selectedDate,
                totalExercises: info.totalExercises,
                completedExercises: info.completedExercises,
                allDone: info.totalExercises > 0 && info.completedExercises >= info.totalExercises,
                hasAny: info.totalExercises > 0,
                routineLabel: info.routineLabel
            })
        }
        return items
    }

    readonly property var bodyCheckins: {
        void root.revision
        const list = root._toArray(root.state?.bodyCheckins)
        return list.map((bc, idx) => {
            let prevWeight = 0
            for (let j = idx + 1; j < list.length; j++) {
                if (Number(list[j]?.weightKg) > 0) {
                    prevWeight = Number(list[j].weightKg)
                    break
                }
            }
            const delta = (Number(bc.weightKg) > 0 && prevWeight > 0)
                ? Math.round((Number(bc.weightKg) - prevWeight) * 100) / 100
                : 0
            const hasDelta = Number(bc.weightKg) > 0 && prevWeight > 0
            return Object.assign({}, bc, {
                photoUrl: bc.photoPath ? ("file://" + bc.photoPath) : "",
                hasPhoto: Boolean(bc.photoPath && String(bc.photoPath).length > 0),
                hasWeightDelta: hasDelta,
                weightDeltaKg: delta
            })
        })
    }

    readonly property var plannerWorkouts: {
        void root.revision
        void root._plannerTrigger
        if (!root.presentationActive)
            return []
        const dateObj = Engine.parseLocalDate(root.selectedDate)
        const results = []
        const seenKeys = ({})
        const localEvents = (HostServices.Events?.ready && typeof HostServices.Events.getAllEventsForDate === "function")
            ? (HostServices.Events.getAllEventsForDate(dateObj) || [])
            : []
        for (let i = 0; i < localEvents.length; i++) {
            const ev = localEvents[i]
            const parsed = Engine.parsePlannerWorkoutEvent(ev)
            if (parsed) {
                const key = "local:" + String(ev.id ?? i)
                if (!seenKeys[key]) {
                    seenKeys[key] = true
                    results.push(Object.assign({}, parsed, { source: "local", rawEvent: ev }))
                }
            }
        }
        const extEvents = (typeof HostServices.CalendarSync?.getEventsForDate === "function")
            ? (HostServices.CalendarSync.getEventsForDate(dateObj) || [])
            : []
        for (let j = 0; j < extEvents.length; j++) {
            const extEv = extEvents[j]
            const parsedExt = Engine.parsePlannerWorkoutEvent(extEv)
            if (parsedExt) {
                const extKey = "ext:" + String(extEv.uid ?? extEv.id ?? j)
                if (!seenKeys[extKey]) {
                    seenKeys[extKey] = true
                    results.push(Object.assign({}, parsedExt, { source: "external", rawEvent: extEv }))
                }
            }
        }
        return results
    }

    Connections {
        target: root.ready ? HostServices.Events : null
        function onEventAdded(ev) {
            root._plannerTrigger++
            if (!root._syncingPlanner && (root.preferences?.autoSyncPlanner ?? true))
                root._reconcileSinglePlannerEvent(ev)
        }
        function onEventUpdated(ev) {
            root._plannerTrigger++
            if (!root._syncingPlanner && (root.preferences?.autoSyncPlanner ?? true))
                root._reconcileSinglePlannerEvent(ev)
        }
        function onEventRemoved(id) {
            root._plannerTrigger++
            if (!root._syncingPlanner)
                root._handlePlannerEventRemoved(id)
        }
        function onReadyChanged() {
            root._plannerTrigger++
            if (HostServices.Events?.ready)
                root._maybeReconcileInitialPlannerEvents()
        }
    }

    Connections {
        target: root.presentationActive ? HostServices.CalendarSync : null
        function onEventsUpdated() { root._plannerTrigger++ }
    }

    Connections {
        target: root._timerService
        function onCountdownRunningChanged(): void {
            const nowRunning = Boolean(root._timerService?.countdownRunning)
            if (root._wasCountdownRunning && !nowRunning && Number(root._timerService?.countdownSecondsLeft ?? 0) <= 0) {
                root.statusMessage = root._lastRestExerciseName.length > 0
                    ? ("Rest finished · Ready for next set (" + root._lastRestExerciseName + ")")
                    : "Rest timer complete"
            }
            root._wasCountdownRunning = nowRunning
        }
    }

    Timer {
        id: plannerAutoSyncTimer
        interval: 90
        repeat: false
        onTriggered: if (!root._destroyed) root._runPendingPlannerSyncs()
    }

    Timer {
        id: saveDebounceTimer
        interval: 80
        repeat: false
        onTriggered: if (!root._destroyed) root._performSave()
    }

    Process {
        id: vaultExercisesScanProc
        running: false
        property string _scanVault: ""
        stdout: StdioCollector {
            id: vaultExercisesScanOut
            onStreamFinished: {
                if (root._destroyed)
                    return
                try {
                    const payload = JSON.parse(String(vaultExercisesScanOut.text ?? "").trim())
                    const scannedList = root._toArray(payload?.exercises)
                    if (payload && payload.ok === true && payload.exercises !== undefined && payload.exercises !== null)
                        root._vaultScannedExercises = scannedList
                } catch (_err) {}
            }
        }
    }

    Timer {
        id: detailFlushTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (root._destroyed)
                return
            if (detailProc._exited && !detailProc._finalized) {
                detailProc._stdoutDone = true
                detailProc._maybeFinalize()
            }
        }
    }

    Process {
        id: detailProc
        running: false
        property string _activeRelPath: ""
        property bool _exited: false
        property int _exitCode: 0
        property bool _stdoutDone: false
        property bool _finalized: false
        stdout: StdioCollector {
            id: detailOut
            onStreamFinished: {
                detailProc._stdoutDone = true
                detailProc._maybeFinalize()
            }
        }
        stderr: StdioCollector { id: detailErr }
        onStarted: {
            detailProc._exited = false
            detailProc._exitCode = 0
            detailProc._stdoutDone = false
            detailProc._finalized = false
            detailFlushTimer.stop()
        }
        onExited: exitCode => {
            detailProc._exited = true
            detailProc._exitCode = exitCode
            if (detailProc._stdoutDone)
                detailProc._maybeFinalize()
            else
                detailFlushTimer.restart()
        }
        function _maybeFinalize(): void {
            if (root._destroyed || !detailProc._exited || detailProc._finalized || !detailProc._stdoutDone)
                return
            detailProc._finalized = true
            detailFlushTimer.stop()
            const exitCode = detailProc._exitCode
            const rel = detailProc._activeRelPath
            if (root._loadingDetailRelPath === rel)
                root._loadingDetailRelPath = ""
            try {
                const payload = JSON.parse(String(detailOut.text ?? "").trim())
                if (rel && exitCode === 0 && payload && payload.ok === true) {
                    const nextCache = Object.assign({}, root._exerciseDetailCache)
                    nextCache[rel] = payload
                    root._exerciseDetailCache = nextCache
                    root._detailRevision++
                }
            } catch (_err) {
                // Transient parse or interrupted stdio errors are intentionally not cached.
            }
            if (root._pendingDetailRelPath.length > 0) {
                const queued = root._pendingDetailRelPath
                root._pendingDetailRelPath = ""
                root._startDetailFetch(queued)
            }
        }
    }

    FileView {
        id: stateFileView
        path: (root.filePath.length > 0 && (root._usingCustomPath || Config.ready)) ? ("file://" + root.filePath) : ""
        preload: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            root._dirEnsured = true
            if (root._writing)
                return
            const rawText = stateFileView.text()
            if (!rawText || rawText.trim().length === 0) {
                root._loadError = false
                root.state = Engine.createEmptyState()
                root._lastSavedText = ""
                root.ready = true
                root.revision++
                Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
                return
            }
            try {
                const parsed = JSON.parse(rawText)
                root._loadError = false
                root.state = Engine.normalizeState(parsed, root.todayStr)
                root._lastSavedText = rawText
                root.errorMessage = ""
                root.ready = true
                root.revision++
                root.stateUpdated()
                Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
            } catch (err) {
                console.warn("[ExercisesTracker] Failed to parse state.json:", err)
                root._loadError = true
                root.errorMessage = "Could not read Exercises Tracker state"
                root.ready = true
                root.revision++
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                if (!root._usingCustomPath && !root._legacyMigrationChecked
                        && root.legacyFilePath.length > 0 && root.legacyFilePath !== root.filePath) {
                    root._legacyMigrationChecked = true
                    const legacyUrl = "file://" + root.legacyFilePath
                    if (legacyStateFileView.path === legacyUrl)
                        legacyStateFileView.reload()
                    else
                        legacyStateFileView.path = legacyUrl
                    return
                }
                root._loadError = false
                root.state = Engine.createEmptyState()
                root._lastSavedText = ""
                root.errorMessage = ""
                root.ready = true
                root.revision++
                Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
            } else {
                console.warn("[ExercisesTracker] Load failed:", err)
                root._loadError = true
                root.errorMessage = "Could not load Exercises Tracker data"
                root.ready = true
                root.revision++
            }
        }
        onSaved: {
            root._writing = false
            if (root._savePending)
                saveDebounceTimer.restart()
        }
        onSaveFailed: err => {
            root._writing = false
            root._lastSavedText = ""
            const parentDir = root.filePath.substring(0, root.filePath.lastIndexOf("/"))
            if (!root._dirEnsured && parentDir.length > 0 && !mkdirProc.running) {
                root._savePending = true
                mkdirProc.command = ["/usr/bin/mkdir", "-p", parentDir]
                mkdirProc.running = true
                return
            }
            console.warn("[ExercisesTracker] Save failed:", err)
            root.errorMessage = "Could not save Exercises Tracker state"
        }
    }

    // One-time read-only migration from legacy ~/.local/state/quickshell/user/exercises-tracker/state.json
    // into Nexus database (<nexusVault>/.nexus/db/exercises-tracker.json).
    FileView {
        id: legacyStateFileView
        printErrors: false
        onLoaded: {
            const rawText = legacyStateFileView.text()
            if (rawText && rawText.trim().length > 0) {
                try {
                    const parsed = JSON.parse(rawText)
                    root._loadError = false
                    root.state = Engine.normalizeState(parsed, root.todayStr)
                    root._lastSavedText = ""
                    root.errorMessage = ""
                    root.ready = true
                    root.revision++
                    root.stateUpdated()
                    root._savePending = true
                    if (!root._dirEnsured && root.stateDir.length > 0 && !mkdirProc.running) {
                        mkdirProc.command = ["/usr/bin/mkdir", "-p", root.stateDir]
                        mkdirProc.running = true
                    } else {
                        saveDebounceTimer.restart()
                    }
                    Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
                    return
                } catch (err) {
                    console.warn("[ExercisesTracker] Failed to parse legacy state.json during Nexus DB migration:", err)
                }
            }
            root._loadError = false
            root.state = Engine.createEmptyState()
            root._lastSavedText = ""
            root.errorMessage = ""
            root.ready = true
            root.revision++
            Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
        }
        onLoadFailed: {
            root._loadError = false
            root.state = Engine.createEmptyState()
            root._lastSavedText = ""
            root.errorMessage = ""
            root.ready = true
            root.revision++
            Qt.callLater(() => { if (!root._destroyed) root._maybeReconcileInitialPlannerEvents() })
        }
    }

    Process {
        id: mkdirProc
        running: false
        onExited: exitCode => {
            if (root._destroyed)
                return
            if (exitCode === 0) {
                root._dirEnsured = true
                root._savePending = false
                root._writeSerializedNow()
            } else {
                root._savePending = false
                root._writing = false
                root.errorMessage = "Could not create Exercises Tracker state directory"
            }
        }
    }

    Process {
        id: photosDirMkdirProc
        running: false
        property string _pendingUrl: ""
        onExited: exitCode => {
            if (root._destroyed)
                return
            const url = photosDirMkdirProc._pendingUrl
            photosDirMkdirProc._pendingUrl = ""
            if (exitCode === 0 && url.length > 0)
                Qt.openUrlExternally(url)
        }
    }

    Timer {
        id: photoImportFlushTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (root._destroyed)
                return
            if (photoImportProc._exited && !photoImportProc._finalized) {
                photoImportProc._stdoutDone = true
                photoImportProc._maybeFinalize()
            }
        }
    }

    Process {
        id: photoImportProc
        running: false
        property bool _exited: false
        property int _exitCode: 0
        property bool _stdoutDone: false
        property bool _finalized: false
        stdout: StdioCollector {
            id: photoImportOut
            onStreamFinished: {
                photoImportProc._stdoutDone = true
                photoImportProc._maybeFinalize()
            }
        }
        stderr: StdioCollector { id: photoImportErr }
        onStarted: {
            photoImportProc._exited = false
            photoImportProc._exitCode = 0
            photoImportProc._stdoutDone = false
            photoImportProc._finalized = false
            photoImportFlushTimer.stop()
        }
        onExited: exitCode => {
            photoImportProc._exited = true
            photoImportProc._exitCode = exitCode
            if (photoImportProc._stdoutDone)
                photoImportProc._maybeFinalize()
            else
                photoImportFlushTimer.restart()
        }
        function _maybeFinalize(): void {
            if (root._destroyed || !photoImportProc._exited || photoImportProc._finalized || !photoImportProc._stdoutDone)
                return
            photoImportProc._finalized = true
            photoImportFlushTimer.stop()
            const exitCode = photoImportProc._exitCode
            root.photoImportBusy = false
            const req = root._pendingPhotoRequest
            root._pendingPhotoRequest = null
            try {
                const payload = JSON.parse(String(photoImportOut.text ?? "").trim())
                if (exitCode !== 0 || payload.ok !== true) {
                    root.errorMessage = String(payload.error || "Could not import photo")
                    return
                }
                const extra = req?.extraMetrics ?? ({})
                const added = Engine.addBodyCheckin(root.state, Object.assign({}, extra, {
                    id: req?.checkinId ?? "",
                    date: req?.dateStr ?? root.selectedDate,
                    photoPath: String(payload.photoPath ?? ""),
                    photoRel: String(payload.photoRel ?? ""),
                    photoVaultRel: String(payload.photoVaultRel ?? ""),
                    weightKg: Number(req?.weightKg) || 0,
                    bodyFatPct: Number(req?.bodyFatPct) || 0,
                    note: String(req?.note ?? "")
                }))
                if (payload.photosDir && String(payload.photosDir).length > 0)
                    root.resolvedPhotosDir = String(payload.photosDir)
                if (payload.storageSource && String(payload.storageSource).length > 0)
                    root.resolvedPhotosSource = String(payload.storageSource)
                root.errorMessage = ""
                root.statusMessage = "Body check-in saved"
                root._commitState(added.state)
                if (added.checkin) {
                    root._maybeSyncWeightToJournal(added.checkin.date, added.checkin.weightKg)
                    root.bodyCheckinAdded(added.checkin)
                }
            } catch (_err) {
                root.errorMessage = String(photoImportErr.text || "Failed to import body tracker photo").trim().slice(0, 200)
            }
        }
    }

    Timer {
        id: photosDirResolveFlushTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (root._destroyed)
                return
            if (photosDirResolveProc._exited && !photosDirResolveProc._finalized) {
                photosDirResolveProc._stdoutDone = true
                photosDirResolveProc._maybeFinalize()
            }
        }
    }

    Process {
        id: photosDirResolveProc
        running: false
        property bool _exited: false
        property int _exitCode: 0
        property bool _stdoutDone: false
        property bool _finalized: false
        stdout: StdioCollector {
            id: photosDirResolveOut
            onStreamFinished: {
                photosDirResolveProc._stdoutDone = true
                photosDirResolveProc._maybeFinalize()
            }
        }
        stderr: StdioCollector { id: photosDirResolveErr }
        onStarted: {
            photosDirResolveProc._exited = false
            photosDirResolveProc._exitCode = 0
            photosDirResolveProc._stdoutDone = false
            photosDirResolveProc._finalized = false
            photosDirResolveFlushTimer.stop()
        }
        onExited: exitCode => {
            photosDirResolveProc._exited = true
            photosDirResolveProc._exitCode = exitCode
            if (photosDirResolveProc._stdoutDone)
                photosDirResolveProc._maybeFinalize()
            else
                photosDirResolveFlushTimer.restart()
        }
        function _maybeFinalize(): void {
            if (root._destroyed || !photosDirResolveProc._exited || photosDirResolveProc._finalized || !photosDirResolveProc._stdoutDone)
                return
            photosDirResolveProc._finalized = true
            photosDirResolveFlushTimer.stop()
            const exitCode = photosDirResolveProc._exitCode
            try {
                const payload = JSON.parse(String(photosDirResolveOut.text ?? "").trim())
                if (exitCode === 0 && payload && payload.ok === true && payload.photosDir) {
                    root.resolvedPhotosDir = String(payload.photosDir)
                    root.resolvedPhotosSource = String(payload.source || "local-fallback")
                    root.resolvedPhotosVaultRelDir = String(payload.vaultRelDir || "")
                    root.resolvedPhotosReason = String(payload.reason || "")
                } else if (payload && payload.error) {
                    root.resolvedPhotosReason = String(payload.error)
                }
            } catch (_err) {
                const errText = String(photosDirResolveErr.text ?? "").trim()
                if (errText.length > 0)
                    root.resolvedPhotosReason = errText.slice(0, 160)
            }
            if (root._photoDirResolveQueued) {
                root._photoDirResolveQueued = false
                root.refreshPhotosDir()
            }
        }
    }

    function refreshPhotosDir(): void {
        if (!root.helperScriptPath.length || !root.photosDir.length)
            return
        if (photosDirResolveProc.running) {
            root._photoDirResolveQueued = true
            return
        }
        root._photoDirResolveQueued = false
        photosDirResolveProc.command = [
            "/usr/bin/python3",
            root.helperScriptPath,
            "resolve-photos-dir",
            "--photos-dir", root.photosDir,
            "--vault", root.configuredVaultPath,
            "--storage-mode", root.bodyPhotosStorageMode,
            "--custom-dir", root.bodyPhotosCustomDir
        ]
        photosDirResolveProc.running = true
    }

    Process {
        id: photoDeleteProc
        running: false
        onExited: () => {
            if (!root._destroyed)
                root._drainPhotoDeleteQueue()
        }
    }

    function _drainPhotoDeleteQueue(): void {
        if (photoDeleteProc.running || root._deletePhotoQueue.length === 0)
            return
        const nextPath = root._deletePhotoQueue.shift()
        if (!nextPath || !root.helperScriptPath.length)
            return
        const cmd = [
            "/usr/bin/python3",
            root.helperScriptPath,
            "delete-photo",
            "--photo-path", String(nextPath),
            "--photos-dir", root.effectivePhotosDir,
            "--allowed-dir", root.photosDir
        ]
        if (root.resolvedPhotosDir.length > 0 && root.resolvedPhotosDir !== root.effectivePhotosDir) {
            cmd.push("--allowed-dir")
            cmd.push(root.resolvedPhotosDir)
        }
        photoDeleteProc.command = cmd
        photoDeleteProc.running = true
    }

    property var _undoStack: []
    readonly property bool canUndo: _undoStack.length > 0

    function _commitState(nextState, loggedWorkoutDate = "", skipUndo = false): void {
        if (!skipUndo && root.state) {
            try {
                const snap = JSON.parse(JSON.stringify(root.state))
                root._undoStack = root._undoStack.concat([snap]).slice(-20)
            } catch (_e) {}
        }
        root.state = Engine.normalizeState(nextState, root.todayStr)
        root.revision++
        root._savePending = true
        if (!root._dirEnsured && root.stateDir.length > 0 && !mkdirProc.running) {
            mkdirProc.command = ["/usr/bin/mkdir", "-p", root.stateDir]
            mkdirProc.running = true
        } else {
            saveDebounceTimer.restart()
        }
        root.stateUpdated()
        if (loggedWorkoutDate.length > 0)
            root.workoutLogged(loggedWorkoutDate)
    }

    function undoLastAction(): bool {
        if (root._undoStack.length === 0)
            return false
        const beforeDays = root.state?.days ?? ({})
        const copy = root._undoStack.slice()
        const prev = copy.pop()
        root._undoStack = copy
        root.activeNextExerciseId = ""
        root.activeNextSetIndex = -1
        root.statusMessage = "Undid last workout change"
        root._commitState(prev, "", true)
        const afterDays = root.state?.days ?? ({})
        const syncDates = ({})
        syncDates[root.selectedDate] = true
        const allKeys = Object.keys(beforeDays).concat(Object.keys(afterDays))
        for (let i = 0; i < allKeys.length; i++) {
            const dk = allKeys[i]
            if (syncDates[dk])
                continue
            if (JSON.stringify(beforeDays[dk] ?? null) !== JSON.stringify(afterDays[dk] ?? null))
                syncDates[dk] = true
        }
        const toSync = Object.keys(syncDates)
        for (let j = 0; j < toSync.length; j++)
            root._schedulePlannerSync(toSync[j])
        return true
    }

    function copyLastSession(targetDateStr = ""): bool {
        const target = Engine.formatDateStr(targetDateStr || root.selectedDate)
        const logs = root.state?.days || {}
        const prevDates = Object.keys(logs)
            .filter(d => d < target && root._toArray(logs[d]?.exercises).length > 0)
            .sort()
        if (prevDates.length === 0) {
            root.statusMessage = "No previous session to copy"
            return false
        }
        const srcDay = logs[prevDates[prevDates.length - 1]]
        const baseStamp = Date.now()
        let nextSeq = Math.max(1, Number(root.state?.nextSeq) || 1)
        const ssRemap = ({})
        const clonedExercises = root._toArray(srcDay.exercises).map((ex, idx) => {
            const copy = Object.assign({}, ex, {
                id: "ex-" + String(baseStamp + idx) + "-" + String(Math.floor(Math.random() * 1000000)),
                completedSets: 0,
                completed: false,
                completedAt: ""
            })
            if (ex.supersetId) {
                const rawSs = String(ex.supersetId)
                if (!ssRemap[rawSs])
                    ssRemap[rawSs] = "ss-" + String(nextSeq++)
                copy.supersetId = ssRemap[rawSs]
            } else {
                delete copy.supersetId
            }
            const rawSetLogs = root._toArray(ex.setLogs)
            if (rawSetLogs.length > 0) {
                copy.setLogs = ex.setLogs.map(s => Object.assign({}, s, {
                    done: false,
                    completedAt: ""
                }))
            } else {
                delete copy.setLogs
            }
            return copy
        })
        const nextDays = Object.assign({}, logs)
        const prevTargetDay = logs[target]
        const targetWasEmpty = !prevTargetDay || root._toArray(prevTargetDay.exercises).length === 0
        const curDay = Object.assign({}, prevTargetDay || {})
        if (targetWasEmpty) {
            if (srcDay.routine)
                curDay.routine = srcDay.routine
            if (srcDay.title)
                curDay.title = srcDay.title
            if (srcDay.sessionNote && !curDay.sessionNote)
                curDay.sessionNote = srcDay.sessionNote
        }
        curDay.exercises = clonedExercises
        delete curDay.plannerDetached
        nextDays[target] = curDay
        const nextState = Object.assign({}, root.state, { days: nextDays, nextSeq: nextSeq })
        root.activeNextExerciseId = ""
        root.activeNextSetIndex = -1
        root.statusMessage = "Copied session from " + prevDates[prevDates.length - 1]
        root._commitState(nextState, target)
        root._schedulePlannerSync(target)
        return true
    }

    function _performSave(): void {
        if (!root._savePending && !saveDebounceTimer.running)
            return
        if (root._writing || mkdirProc.running) {
            root._savePending = true
            return
        }
        root._savePending = false
        root._writeSerializedNow()
    }

    function _writeSerializedNow(): void {
        if (root._loadError || root.filePath.length === 0)
            return
        const serialized = Engine.serializeState(root.state, root.todayStr)
        if (serialized === root._lastSavedText)
            return
        root._lastSavedText = serialized
        root._writing = true
        stateFileView.setText(serialized)
    }

    function flushSave(): void {
        if (saveDebounceTimer.running) {
            saveDebounceTimer.stop()
            root._savePending = true
        }
        if (root._savePending)
            root._performSave()
    }

    // ── Navigation & Date Selection ──

    function selectDate(dateStr: string): void {
        root.selectedDate = Engine.formatDateStr(dateStr)
        root.activeNextExerciseId = ""
        root.activeNextSetIndex = -1
        root.statusMessage = ""
        root.errorMessage = ""
    }

    function stepDate(deltaDays: int): void {
        root.selectDate(Engine.addDaysStr(root.selectedDate, deltaDays))
    }

    function jumpToToday(): void {
        root.selectDate(root.todayStr)
    }

    // ── Daily Workout & Checklist Actions ──

    function applyTemplate(routineKey: string, replaceExisting = false): void {
        let next = Engine.applyRoutineTemplate(root.state, root.selectedDate, routineKey, replaceExisting)
        next = Engine.updateDayMetadata(next, root.selectedDate, { plannerDetached: false })
        root.activeNextExerciseId = ""
        root.activeNextSetIndex = -1
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function addExercise(spec): bool {
        const name = String(spec?.name ?? "").trim()
        if (!name.length)
            return false
        let next = Engine.addExercise(root.state, root.selectedDate, spec)
        next = Engine.updateDayMetadata(next, root.selectedDate, { plannerDetached: false })
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return true
    }

    function addExercisesBatch(specs): int {
        const arr = root._toArray(specs)
        if (arr.length === 0)
            return 0
        const res = Engine.addExercisesBatch(root.state, root.selectedDate, arr)
        if (!res || res.addedCount <= 0)
            return 0
        const next = Engine.updateDayMetadata(res.state, root.selectedDate, { plannerDetached: false })
        root.statusMessage = res.addedCount === 1
            ? HostServices.Translation.tr("Added 1 exercise")
            : HostServices.Translation.tr("Added %1 exercises").arg(res.addedCount)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return res.addedCount
    }

    function updateExercise(exerciseId: string, patch): void {
        const next = Engine.updateExercise(root.state, root.selectedDate, exerciseId, patch)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function toggleExercise(exerciseId: string): void {
        root.toggleExerciseForDate(root.selectedDate, exerciseId)
    }

    function toggleExerciseForDate(dateStr: string, exerciseId: string): void {
        const target = String(dateStr || "").trim() || root.selectedDate
        const next = Engine.toggleExercise(root.state, target, exerciseId, new Date().toISOString())
        if (root.activeNextExerciseId === exerciseId) {
            root.activeNextExerciseId = ""
            root.activeNextSetIndex = -1
        }
        root._commitState(next, target)
        root._schedulePlannerSync(target)
    }

    function _applyPostSetAction(nextState, exerciseId: string, completedSetIdx: int): void {
        const dayInfo = Engine.computeDaySummary(nextState, root.selectedDate)
        const act = Engine.resolvePostSetAction(dayInfo, exerciseId, completedSetIdx)
        if (!act || act.action === "none")
            return
        root.activeNextExerciseId = String(act.nextExerciseId || "")
        root.activeNextSetIndex = Number.isFinite(Number(act.nextSetIndex)) ? Number(act.nextSetIndex) : -1
        if (act.statusMessage && act.statusMessage.length > 0) {
            root.statusMessage = act.statusMessage
        } else if (root.statusMessage.indexOf("Drop set next") === 0 || root.statusMessage.indexOf("Superset ") === 0) {
            root.statusMessage = ""
        }
        if ((act.action === "dropset" || act.action === "superset_next") && root.restRunning)
            root.stopRestTimer()
        if (act.action === "superset_next" && act.nextExerciseId && act.nextExerciseId !== exerciseId)
            root.focusExerciseRequested(act.nextExerciseId)
        if (act.startRest && act.restSec > 0 && (root.preferences?.autoStartRestOnSet ?? true) && root.presentationActive)
            root.startRestTimer(act.restSec, act.restLabel || "")
    }

    function stepExerciseSets(exerciseId: string, delta: int): void {
        const beforeEx = (root.dayPlan?.exercises ?? []).find(item => item && item.id === exerciseId)
        const prevCompleted = Number(beforeEx?.completedSets ?? 0)
        const next = Engine.stepCompletedSets(root.state, root.selectedDate, exerciseId, delta, new Date().toISOString())
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        if (delta > 0) {
            const afterEx = (root.dayPlan?.exercises ?? []).find(item => item && item.id === exerciseId)
            const newCompleted = Number(afterEx?.completedSets ?? 0)
            if (afterEx && newCompleted > prevCompleted)
                root._applyPostSetAction(next, exerciseId, Math.max(0, newCompleted - 1))
        } else if (delta < 0) {
            root.activeNextExerciseId = ""
            root.activeNextSetIndex = -1
        }
    }

    function toggleExerciseSetLog(exerciseId: string, setIndex: int, pendingPatch = null): void {
        const next = Engine.toggleExerciseSetLog(root.state, root.selectedDate, exerciseId, setIndex, new Date().toISOString(), pendingPatch)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        const ex = (Engine.computeDaySummary(next, root.selectedDate).exercises || []).find(item => item.id === exerciseId)
        if (ex && ex.setLogs?.[setIndex]?.done) {
            root._applyPostSetAction(next, exerciseId, setIndex)
        } else {
            root.activeNextExerciseId = ""
            root.activeNextSetIndex = -1
        }
    }

    function updateExerciseSetLog(exerciseId: string, setIndex: int, patch): void {
        const next = Engine.updateExerciseSetLog(root.state, root.selectedDate, exerciseId, setIndex, patch)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function toggleExerciseSetType(exerciseId: string, setIndex: int, pendingPatch = null): void {
        const next = Engine.toggleExerciseSetType(root.state, root.selectedDate, exerciseId, setIndex, pendingPatch)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function addExerciseSet(exerciseId: string, setType = "normal", afterIdx = -1): void {
        const afterArg = (afterIdx !== undefined && afterIdx !== null && Number(afterIdx) >= 0) ? Number(afterIdx) : undefined
        const next = Engine.addExerciseSet(root.state, root.selectedDate, exerciseId, setType, afterArg)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function removeExerciseSet(exerciseId: string, setIndex = -1): void {
        const idxArg = (setIndex !== undefined && setIndex !== null && Number(setIndex) >= 0) ? Number(setIndex) : undefined
        const next = Engine.removeExerciseSet(root.state, root.selectedDate, exerciseId, idxArg)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function applyLastPerformanceToExercise(exerciseId: string): bool {
        const ex = (root.dayPlan?.exercises ?? []).find(item => item && item.id === exerciseId)
        if (!ex)
            return false
        const lastPerf = root.lastPerformanceForExercise(ex.name)
        if (!lastPerf)
            return false
        const next = Engine.applyLastPerformanceToExercise(root.state, root.selectedDate, exerciseId)
        root.statusMessage = HostServices.Translation.tr("Applied last session (%1)").arg(String(lastPerf.date || "").slice(5))
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return true
    }

    function linkSuperset(exerciseIds): bool {
        const rawIds = root._toArray(exerciseIds)
        const unique = []
        for (let i = 0; i < rawIds.length; i++) {
            const cid = String(rawIds[i] ?? "").trim()
            if (cid.length > 0 && unique.indexOf(cid) === -1)
                unique.push(cid)
        }
        if (unique.length < 2)
            return false
        const next = Engine.linkSuperset(root.state, root.selectedDate, unique)
        root.statusMessage = HostServices.Translation.tr("Linked %1 exercises as Superset").arg(unique.length)
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return true
    }

    function unlinkSuperset(idOrIds): bool {
        const isStr = typeof idOrIds === "string"
        const arg = isStr ? idOrIds.trim() : root._toArray(idOrIds)
        if ((isStr && arg.length === 0) || (!isStr && arg.length === 0))
            return false
        const next = Engine.unlinkSuperset(root.state, root.selectedDate, arg)
        root.statusMessage = HostServices.Translation.tr("Unlinked Superset")
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return true
    }

    function getSetDisplayLabel(ex, setIndex: int): string {
        return Engine.getSetDisplayLabel(ex, setIndex)
    }

    function hasDropSet(ex): bool {
        return Engine.hasDropSet(ex)
    }

    function suggestDropWeight(prevWeight: real): real {
        return Engine.suggestDropWeight(prevWeight)
    }

    function lastPerformanceForExercise(exerciseName: string): var {
        const key = Engine.normalizeExerciseLookupKey(exerciseName)
        if (!key)
            return null
        return root.dayLastPerformanceMap?.[key] ?? null
    }

    function logWorkoutToTodayJournal(): bool {
        root.statusMessage = ""
        const nx = HostServices.AlisIntergration?.nexus ?? HostServices.AlisIntergration?.session?.nexus ?? null
        if (!nx || typeof nx.appendToDailyJournal !== "function") {
            root.errorMessage = HostServices.Translation.tr("Enable Alis Nexus in Settings → Integrations first")
            return false
        }
        if (!nx.vaultConfigured) {
            root.errorMessage = HostServices.Translation.tr("Configure a Nexus vault path before logging to your journal")
            return false
        }
        const targetDate = Engine.formatDateStr(root.selectedDate || root.todayStr)
        const info = Engine.computeDaySummary(root.state, targetDate)
        if (!info || info.exercises.length === 0) {
            root.errorMessage = HostServices.Translation.tr("Add at least one exercise before logging to today's journal")
            return false
        }
        const unit = String(root.preferences?.weightUnit ?? "kg")
        const ssMeta = Engine.computeSupersetMeta(info.exercises)
        const lines = [
            "## Workout · " + String(info.title || "Session") + " (" + info.completedExercises + "/" + info.totalExercises + " done)",
            ""
        ]
        for (let i = 0; i < info.exercises.length; i++) {
            const ex = info.exercises[i]
            const mark = ex.completed ? "x" : " "
            const ss = ssMeta[String(ex.id)]
            const ssPrefix = ss ? ("[SS " + ss.code + "] ") : ""
            const durText = ex.durationSec > 0
                ? (ex.durationSec < 60
                    ? (ex.durationSec + "s")
                    : (ex.durationSec % 60 === 0
                        ? (Math.round(ex.durationSec / 60) + " min")
                        : (Math.floor(ex.durationSec / 60) + "m " + (ex.durationSec % 60) + "s")))
                : ""
            let detail = ex.durationSec > 0
                ? (ex.sets + " × " + durText)
                : (ex.sets + " × " + ex.reps)
            let effectiveWeight = Number(ex.weight) || 0
            const exSetLogs = root._toArray(ex.setLogs)
            if (effectiveWeight <= 0 && exSetLogs.length > 0) {
                for (let s = 0; s < exSetLogs.length; s++) {
                    const sw = Number(exSetLogs[s]?.weight) || 0
                    if (sw > effectiveWeight)
                        effectiveWeight = sw
                }
            }
            if (effectiveWeight > 0) {
                const exUnit = String(ex.weightUnit || "kg").toLowerCase() === "lb" ? "lb" : "kg"
                const exKg = exUnit === "lb" ? (effectiveWeight * 0.45359237) : effectiveWeight
                const displayWeight = exUnit === unit
                    ? effectiveWeight
                    : (unit === "lb" ? Math.round(exKg * 2.20462262) : Math.round(exKg * 10) / 10)
                detail += " @ " + displayWeight + " " + unit
            }
            if (Engine.hasDropSet(ex)) {
                const dropParts = []
                for (let d = 0; d < ex.setLogs.length; d++) {
                    const sl = ex.setLogs[d]
                    if (sl && Engine.normalizeSetType(sl.setType) === "dropset")
                        dropParts.push(Engine.getSetDisplayLabel(ex, d) + ":" + (Number(sl.weight) > 0 ? (sl.weight + String(ex.weightUnit || unit)) : "BW") + "×" + sl.reps)
                }
                detail += dropParts.length > 0 ? (" · Drop [" + dropParts.join(", ") + "]") : " · Drop"
            }
            lines.push("- [" + mark + "] " + ssPrefix + ex.name + " (" + detail + ")")
        }
        if (info.volumeKg > 0) {
            const volText = unit === "lb"
                ? (Math.round(info.volumeKg * 2.20462262) + " lb")
                : (Math.round(info.volumeKg) + " kg")
            lines.push("", "_Volume: " + volText + "_")
        }
        if (info.sessionNote && String(info.sessionNote).trim().length > 0)
            lines.push("", "> " + String(info.sessionNote).trim())
        if (!nx.appendToDailyJournal(lines.join("\n"), targetDate, "workout-log")) {
            root.errorMessage = HostServices.Translation.tr("Could not append workout to today's Nexus journal")
            return false
        }
        root.errorMessage = ""
        root.statusMessage = HostServices.Translation.tr("Logged workout to Nexus daily journal (%1)").arg(targetDate)
        return true
    }

    function saveCurrentDayAsTemplate(label: string): bool {
        const res = Engine.saveCustomTemplate(root.state, label, root.selectedDate)
        if (!res.template) {
            root.errorMessage = HostServices.Translation.tr("Add at least one exercise before saving a template")
            return false
        }
        root.errorMessage = ""
        root.statusMessage = HostServices.Translation.tr("Saved routine template: %1").arg(res.template.label)
        root._commitState(res.state, "", false)
        return true
    }

    function deleteCustomTemplate(templateId: string): bool {
        const next = Engine.deleteCustomTemplate(root.state, templateId)
        root.statusMessage = HostServices.Translation.tr("Removed custom template")
        root._commitState(next, "", false)
        return true
    }

    function updatePreferences(patch): void {
        const next = Engine.updatePreferences(root.state, patch, root.todayStr)
        root._commitState(next)
        if (patch && (patch.bodyPhotosStorageMode !== undefined || patch.bodyPhotosCustomDir !== undefined))
            root.refreshPhotosDir()
        if (patch && (patch.workoutReminderMinutes !== undefined || patch.workoutDefaultHour !== undefined || patch.workoutDefaultDurationMin !== undefined)) {
            const info = Engine.computeDaySummary(next, root.todayStr)
            if (info && (info.exercises.length > 0 || Number(info.plannerEventId) > 0))
                root._schedulePlannerSync(root.todayStr)
        }
    }

    function updateBodyProfile(patch): void {
        const next = Engine.updateBodyProfile(root.state, patch)
        root._commitState(next)
    }

    function analyzeBodyTrend(earlier, later): var {
        return BodyMetrics.analyzeTrend(earlier, later)
    }

    function findLastExercisePerformance(exerciseName: string, beforeDateStr = ""): var {
        void root.revision
        return Engine.findLastExercisePerformance(root.state, exerciseName, beforeDateStr || root.selectedDate)
    }

    function setWeekdayRoutine(weekdayKey: string, routineKey: string): void {
        const next = Engine.updateWeeklyTemplate(root.state, weekdayKey, routineKey, root.todayStr)
        root._commitState(next)
    }

    function applySplitPreset(presetKey: string): void {
        const next = Engine.applyWeeklySplitPreset(root.state, presetKey, root.todayStr)
        root._commitState(next)
    }

    function openPhotosFolder(): void {
        const targetDir = root.effectivePhotosDir
        if (!targetDir.length)
            return
        photosDirMkdirProc._pendingUrl = "file://" + targetDir
        if (!photosDirMkdirProc.running) {
            photosDirMkdirProc.command = ["/usr/bin/mkdir", "-p", targetDir]
            photosDirMkdirProc.running = true
        }
    }

    function removeExercise(exerciseId: string): void {
        const next = Engine.removeExercise(root.state, root.selectedDate, exerciseId)
        if (root.activeNextExerciseId === exerciseId) {
            root.activeNextExerciseId = ""
            root.activeNextSetIndex = -1
        }
        root._commitState(next, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
    }

    function removeExercises(exerciseIds): int {
        const arr = root._toArray(exerciseIds)
        if (arr.length === 0)
            return 0
        const res = Engine.removeExercises(root.state, root.selectedDate, arr)
        if (!res || res.removedCount <= 0)
            return 0
        if (arr.indexOf(root.activeNextExerciseId) !== -1) {
            root.activeNextExerciseId = ""
            root.activeNextSetIndex = -1
        }
        root.statusMessage = res.removedCount === 1
            ? HostServices.Translation.tr("Removed 1 exercise")
            : HostServices.Translation.tr("Removed %1 exercises").arg(res.removedCount)
        root._commitState(res.state, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return res.removedCount
    }

    function setExercisesCompleted(exerciseIds, completed: bool): int {
        const arr = root._toArray(exerciseIds)
        if (arr.length === 0)
            return 0
        const res = Engine.setExercisesCompleted(root.state, root.selectedDate, arr, completed, new Date().toISOString())
        if (!res || res.updatedCount <= 0)
            return 0
        root.statusMessage = completed
            ? HostServices.Translation.tr("Marked %1 done").arg(res.updatedCount)
            : HostServices.Translation.tr("Marked %1 undone").arg(res.updatedCount)
        root._commitState(res.state, root.selectedDate)
        root._schedulePlannerSync(root.selectedDate)
        return res.updatedCount
    }

    function moveExercise(exerciseId: string, delta: int): void {
        const next = Engine.moveExercise(root.state, root.selectedDate, exerciseId, delta)
        root._commitState(next)
        root._schedulePlannerSync(root.selectedDate)
    }

    function reorderExercises(exerciseIds, insertIndex: int): bool {
        const arr = root._toArray(exerciseIds)
        if (arr.length === 0)
            return false
        const res = Engine.reorderExercises(root.state, root.selectedDate, arr, insertIndex)
        if (!res || !res.moved)
            return false
        root._commitState(res.state)
        root._schedulePlannerSync(root.selectedDate)
        return true
    }

    function reorderExercise(exerciseId: string, toIndex: int): bool {
        const list = root.dayPlan?.exercises ?? []
        const curIdx = list.findIndex(ex => String(ex?.id ?? "") === String(exerciseId ?? ""))
        if (curIdx < 0 || list.length < 2)
            return false
        const clampedTo = Math.max(0, Math.min(list.length - 1, Math.trunc(Number(toIndex) || 0)))
        if (clampedTo === curIdx)
            return false
        const slot = clampedTo > curIdx ? (clampedTo + 1) : clampedTo
        return root.reorderExercises([exerciseId], slot)
    }

    function setDayMetadata(patch): void {
        const next = Engine.updateDayMetadata(root.state, root.selectedDate, patch)
        root._commitState(next)
        root._schedulePlannerSync(root.selectedDate)
    }

    function formatExerciseTarget(ex): string {
        return Engine.formatExerciseTarget(ex)
    }

    // ── Rest Timer Controls (Synced with Timer Edgebar / TimerService) ──

    function startRestTimer(seconds = -1, exerciseName = ""): void {
        const raw = Number(seconds)
        if (Number.isFinite(raw) && raw === 0) {
            root.statusMessage = HostServices.Translation.tr("No rest configured for this exercise")
            return
        }
        const resolved = (Number.isFinite(raw) && raw > 0)
            ? raw
            : (root.state.preferences?.defaultRestSeconds || 90)
        const total = Math.max(5, Math.min(600, Math.round(resolved)))
        root._lastRestTotalSec = total
        root._lastRestExerciseName = String(exerciseName ?? "").trim()
        if (root._timerService && typeof root._timerService.startCountdown === "function") {
            root._timerService.startCountdown(total, root._lastRestExerciseName)
            root._wasCountdownRunning = true
        }
    }

    function toggleRestTimer(): void {
        if (!root._timerService)
            return
        if (root._timerService.countdownRunning
                || (root.restRemainingSec > 0 && root.restRemainingSec < Number(root._timerService.countdownDuration))) {
            root._timerService.toggleCountdown()
            return
        }
        root.startRestTimer(root._lastRestTotalSec, root._lastRestExerciseName)
    }

    function stopRestTimer(): void {
        root._lastRestExerciseName = ""
        root._wasCountdownRunning = false
        if (root._timerService && typeof root._timerService.stopCountdown === "function")
            root._timerService.stopCountdown()
    }

    function adjustRestTimer(deltaSeconds: int): void {
        const delta = Math.trunc(Number(deltaSeconds) || 0)
        if (delta === 0)
            return
        if (root._countdownActiveOnService && root._timerService) {
            const rawNext = Math.round(root.restRemainingSec + delta)
            if (rawNext <= 0) {
                root.stopRestTimer()
                root.statusMessage = HostServices.Translation.tr("Rest timer finished")
                return
            }
            const nextLeft = Math.min(600, rawNext)
            const label = root.restExerciseName || root._lastRestExerciseName
            root._lastRestTotalSec = Math.max(root._lastRestTotalSec, nextLeft)
            if (typeof root._timerService.startCountdown === "function") {
                const wasPaused = Boolean(root._timerService.countdownPaused)
                root._timerService.startCountdown(nextLeft, label)
                if (wasPaused && typeof root._timerService.toggleCountdown === "function")
                    root._timerService.toggleCountdown()
            }
            return
        }
        root._lastRestTotalSec = Math.max(5, Math.min(600, Math.round(root._lastRestTotalSec + delta)))
    }

    // ── Nexus Exercise Catalog & Detail Helpers ──

    function _maybeScanVaultExercises(): void {
        const nxList = root._toArray(root._nexusService?.collections?.exercises)
        if (nxList.length > 0)
            return
        const vault = root.configuredVaultPath
        if (!vault.length || !root.helperScriptPath.length)
            return
        if (vaultExercisesScanProc.running || root._lastScannedVaultPath === vault)
            return
        root._lastScannedVaultPath = vault
        vaultExercisesScanProc._scanVault = vault
        vaultExercisesScanProc.command = [
            "/usr/bin/python3",
            root.helperScriptPath,
            "scan-exercises",
            "--vault", vault
        ]
        vaultExercisesScanProc.running = true
    }

    readonly property var _searchCatalogIndex: {
        void root.revision
        return Engine.buildSearchCatalogIndex(root.nexusExercises, root.state)
    }

    function searchExercises(query: string): var {
        return Engine.searchExercisesCatalog(query, root.nexusExercises, root.state, 20, root._searchCatalogIndex)
    }

    function _effectiveNexusRelPath(ex, matched): string {
        const rawRel = String(ex?.nexusRelPath || "").trim()
        if (rawRel.length > 0) {
            const stem = rawRel.replace(/^.*\//, "").replace(/\.md$/i, "").replace(/_/g, " ")
            const exName = String(ex?.name || ex?.title || "").trim()
            const cachedRaw = root._exerciseDetailCache[rawRel] ?? null
            const titleHint = String(cachedRaw?.name || stem)
            if (!exName.length || Engine.isLinkedNexusNoteCompatible(exName, titleHint))
                return rawRel
        }
        return String(matched?.relPath || "").trim()
    }

    function resolveExerciseMetadata(ex): var {
        void root._detailRevision
        void root.nexusExercises
        if (!ex)
            return null
        const matched = Engine.matchNexusExercise(ex, root.nexusExercises)
        const builtin = Engine.lookupBuiltinExerciseMetadata(ex)
        const relPath = root._effectiveNexusRelPath(ex, matched)
        const cached = relPath ? (root._exerciseDetailCache[relPath] ?? null) : null
        const basePrimary = Engine.normalizeStringList(
            (ex.primaryMuscles?.length ?? 0) > 0 ? ex.primaryMuscles
            : ((cached?.primaryMuscles?.length ?? 0) > 0 ? cached.primaryMuscles
            : ((matched?.primaryMuscles?.length ?? 0) > 0 ? matched.primaryMuscles
            : ((matched?.muscleGroup?.length ?? 0) > 0 ? matched.muscleGroup : builtin?.primaryMuscles)))
        )
        const baseSecondary = Engine.normalizeStringList(
            (ex.secondaryMuscles?.length ?? 0) > 0 ? ex.secondaryMuscles
            : ((cached?.secondaryMuscles?.length ?? 0) > 0 ? cached.secondaryMuscles
            : ((matched?.secondaryMuscles?.length ?? 0) > 0 ? matched.secondaryMuscles : builtin?.secondaryMuscles))
        )
        const primary = basePrimary.length > 0 ? basePrimary : Engine.fallbackMusclesForCategory(ex.category)
        const previewUrl = String(matched?.posterUrl || cached?.previewUrl || ex.previewUrl || "")
        const animationUrl = String(matched?.featuredImageUrl || cached?.animationUrl || ex.animationUrl || "")
        return {
            name: String(ex.name || cached?.name || matched?.title || ""),
            category: String(ex.category || cached?.category || matched?.category || "chest"),
            nexusRelPath: relPath,
            isLinkedToNexus: Boolean(relPath.length > 0),
            primaryMuscles: primary,
            secondaryMuscles: baseSecondary,
            equipment: String(ex.equipment || builtin?.equipment || cached?.equipment || matched?.equipment || ""),
            level: String(ex.level || cached?.level || matched?.level || builtin?.level || ""),
            force: String(ex.force || cached?.force || matched?.force || builtin?.force || ""),
            mechanic: String(ex.mechanic || cached?.mechanic || matched?.mechanic || builtin?.mechanic || ""),
            previewUrl: previewUrl,
            animationUrl: animationUrl,
            steps: root._toArray(cached?.steps),
            tips: root._toArray(cached?.tips),
            loading: Boolean(relPath.length > 0 && root._loadingDetailRelPath === relPath && !cached),
            error: String(cached?.error || "")
        }
    }

    function _startDetailFetch(relPath: string): void {
        const cleanRel = String(relPath ?? "").trim()
        const vault = root.configuredVaultPath
        if (!cleanRel.length || !vault.length || !root.helperScriptPath.length)
            return
        if (root._exerciseDetailCache[cleanRel])
            return
        if (detailProc.running) {
            root._pendingDetailRelPath = cleanRel
            return
        }
        root._loadingDetailRelPath = cleanRel
        detailProc._activeRelPath = cleanRel
        detailProc.command = [
            "/usr/bin/python3",
            root.helperScriptPath,
            "exercise-detail",
            "--vault", vault,
            "--rel-path", cleanRel
        ]
        detailProc.running = true
    }

    function loadExerciseDetail(ex): void {
        if (!ex)
            return
        const matched = Engine.matchNexusExercise(ex, root.nexusExercises)
        const relPath = root._effectiveNexusRelPath(ex, matched)
        if (relPath.length > 0)
            root._startDetailFetch(relPath)
        else
            root._maybeScanVaultExercises()
    }

    // ── Body Tracker Check-ins (User-Explicit Photo Import Only) ──

    function _hasPositiveCirc(extra): bool {
        if (!extra || typeof extra !== "object")
            return false
        const keys = ["waistCm", "neckCm", "hipCm", "chestCm", "shouldersCm", "armCm", "thighCm", "calfCm"]
        for (let i = 0; i < keys.length; i++) {
            if (Number(extra[keys[i]]) > 0)
                return true
        }
        return false
    }

    function addBodyCheckin(sourcePhotoPath: string, weightKg: real, bodyFatPct: real, note: string, dateStr = "", extraMetrics = null): bool {
        const cleanPath = String(sourcePhotoPath ?? "").trim()
        const targetDate = Engine.formatDateStr(dateStr || root.selectedDate)
        const w = Number(weightKg) || 0
        const bf = Number(bodyFatPct) || 0
        const cleanNote = String(note ?? "").trim()
        const extra = (extraMetrics && typeof extraMetrics === "object") ? extraMetrics : ({})

        const validation = Engine.validateBodyCheckinInput(Object.assign({}, extra, {
            weightKg: w,
            bodyFatPct: bf
        }))
        if (!validation.valid) {
            root.errorMessage = validation.error
            return false
        }

        if (cleanPath.length === 0) {
            if (w <= 0 && bf <= 0 && cleanNote.length === 0 && !root._hasPositiveCirc(extra)) {
                root.errorMessage = "Select a photo or enter body metrics first"
                return false
            }
            const added = Engine.addBodyCheckin(root.state, Object.assign({}, extra, {
                date: targetDate,
                photoPath: "",
                photoRel: "",
                weightKg: w,
                bodyFatPct: bf,
                note: cleanNote
            }))
            root.errorMessage = ""
            root.statusMessage = "Body metrics logged"
            root._commitState(added.state)
            if (added.checkin) {
                root._maybeSyncWeightToJournal(added.checkin.date, added.checkin.weightKg)
                root.bodyCheckinAdded(added.checkin)
            }
            return added.checkin !== null
        }

        if (photoImportProc.running || root.helperScriptPath.length === 0) {
            root.errorMessage = "Photo import is already in progress"
            return false
        }

        const checkinId = "bc-" + String(Math.max(1, Number(root.state?.nextSeq) || 1))
        root._pendingPhotoRequest = {
            checkinId: checkinId,
            dateStr: targetDate,
            weightKg: w,
            bodyFatPct: bf,
            note: cleanNote,
            extraMetrics: extra
        }
        root.errorMessage = ""
        root.photoImportBusy = true
        photoImportProc.command = [
            "/usr/bin/python3",
            root.helperScriptPath,
            "import-photo",
            "--source", cleanPath,
            "--photos-dir", root.photosDir,
            "--checkin-id", checkinId,
            "--date", targetDate,
            "--vault", root.configuredVaultPath,
            "--storage-mode", root.bodyPhotosStorageMode,
            "--custom-dir", root.bodyPhotosCustomDir
        ]
        photoImportProc.running = true
        return true
    }

    function updateBodyCheckin(checkinId: string, patch): bool {
        const validation = Engine.validateBodyCheckinInput(patch)
        if (!validation.valid) {
            root.errorMessage = validation.error
            return false
        }
        const res = Engine.updateBodyCheckin(root.state, checkinId, patch)
        if (!res.checkin)
            return false
        root.errorMessage = ""
        root.statusMessage = "Check-in updated"
        root._commitState(res.state)
        if (patch && patch.weightKg !== undefined && Number(res.checkin.weightKg) > 0) {
            const latestToday = (res.state.bodyCheckins || []).find(bc => bc && bc.date === res.checkin.date && Number(bc.weightKg) > 0)
            if (latestToday && latestToday.id === res.checkin.id)
                root._maybeSyncWeightToJournal(res.checkin.date, res.checkin.weightKg)
        }
        return true
    }

    function _maybeSyncWeightToJournal(dateStr: string, weightKg: real): void {
        if ((root.preferences?.syncWeightWithJournal ?? true) === false)
            return
        if (root._syncingJournalWeight)
            return
        const w = Number(weightKg)
        if (!Number.isFinite(w) || w < 20 || w > 300)
            return
        const dk = Engine.formatDateStr(dateStr || root.todayStr)
        if (dk !== root.todayStr)
            return
        const roundedStr = String(Math.round(w * 10) / 10)
        root._syncingJournalWeight = true
        root._lastSyncedJournalWeight = roundedStr
        try {
            const ciObj = Persistent.states?.aquaCheckIn ?? null
            if (ciObj) {
                ciObj.date = root.todayStr
                ciObj.weight = roundedStr
            }
            if (root._nexusService && typeof root._nexusService.syncCompanionCheckIn === "function")
                root._nexusService.syncCompanionCheckIn(dk, undefined, undefined, roundedStr)
        } finally {
            root._syncingJournalWeight = false
        }
    }

    function _syncWeightFromJournal(rawWeight: string, sourceDate = ""): void {
        if (!root.ready || root._syncingJournalWeight)
            return
        if ((root.preferences?.syncWeightWithJournal ?? true) === false)
            return
        const dk = Engine.formatDateStr(sourceDate || root.todayStr)
        if (dk !== root.todayStr)
            return
        const rawStr = String(rawWeight ?? "").trim()
        const isLb = /\blbs?\b/i.test(rawStr)
        const cleaned = rawStr.replace(/[^0-9.,]/g, "").replace(",", ".")
        const parsed = Number(cleaned)
        if (!Number.isFinite(parsed) || parsed <= 0)
            return
        const w = isLb ? (parsed / 2.20462262) : parsed
        if (!Number.isFinite(w) || w < 20 || w > 300)
            return
        const wRounded = Math.round(w * 10) / 10
        const list = root._toArray(root.state?.bodyCheckins)
        const todayList = list.filter(bc => bc && bc.date === dk && Number(bc.weightKg) > 0)
        if (todayList.length > 0 && Math.abs(Number(todayList[0].weightKg) - wRounded) < 0.05)
            return
        // Guard against stale async journal write echoes from an earlier check-in on the same day
        if (todayList.some(bc => Math.abs(Number(bc.weightKg) - wRounded) < 0.05)
                && root._lastSyncedJournalWeight.length > 0
                && Math.abs(Number(root._lastSyncedJournalWeight) - Number(todayList[0]?.weightKg || 0)) < 0.05)
            return
        root._syncingJournalWeight = true
        try {
            const journalSynced = list.find(bc => bc && bc.date === dk && bc.journalSync === true)
            if (journalSynced) {
                const upd = Engine.updateBodyCheckin(root.state, journalSynced.id, { weightKg: wRounded })
                if (upd.checkin)
                    root._commitState(upd.state)
            } else {
                const added = Engine.addBodyCheckin(root.state, {
                    date: dk,
                    weightKg: wRounded,
                    journalSync: true,
                    note: "Synced from Daily Journal"
                })
                if (added.checkin) {
                    root._commitState(added.state)
                    root.bodyCheckinAdded(added.checkin)
                }
            }
        } finally {
            root._syncingJournalWeight = false
        }
    }

    Timer {
        id: journalWeightSyncTimer
        interval: 600
        repeat: false
        onTriggered: {
            if (root._destroyed)
                return
            const ci = Persistent.states?.aquaCheckIn
            const dStr = String(ci?.date ?? "").trim()
            const wStr = String(ci?.weight ?? "").trim()
            if (wStr.length > 0 && dStr === root.todayStr)
                root._syncWeightFromJournal(wStr, dStr)
        }
    }

    Connections {
        target: Persistent.states?.aquaCheckIn ?? null
        function onWeightChanged() {
            if (!root._syncingJournalWeight)
                journalWeightSyncTimer.restart()
        }
    }

    Connections {
        target: root._nexusService
        function onCollectionsChanged() {
            root._exerciseDetailCache = ({})
            root._detailRevision++
        }
        function onTodayJournalInfoChanged() {
            const tj = root._nexusService?.todayJournalInfo
            if (tj && tj.exists && tj.date === root.todayStr && String(tj.weight || "").trim().length > 0)
                root._syncWeightFromJournal(String(tj.weight), String(tj.date))
        }
    }

    function deleteBodyCheckin(checkinId: string): bool {
        const res = Engine.removeBodyCheckin(root.state, checkinId)
        if (!res.removed)
            return false
        root._commitState(res.state)
        if (res.removed.photoPath && String(res.removed.photoPath).length > 0) {
            root._deletePhotoQueue.push(String(res.removed.photoPath))
            root._drainPhotoDeleteQueue()
        }
        root.statusMessage = "Removed check-in"
        return true
    }

    // ── Two-Way Weekly Planner Sync ──

    function _schedulePlannerSync(dateStr = ""): void {
        if ((root.preferences?.autoSyncPlanner ?? true) === false)
            return
        const dk = Engine.formatDateStr(dateStr || root.selectedDate)
        if (!root._pendingPlannerSyncDates.includes(dk))
            root._pendingPlannerSyncDates = root._pendingPlannerSyncDates.concat([dk])
        plannerAutoSyncTimer.restart()
    }

    function _runPendingPlannerSyncs(): void {
        if (root._pendingPlannerSyncDates.length === 0)
            return
        if (!HostServices.Events?.ready || (root.preferences?.autoSyncPlanner ?? true) === false)
            return
        const dates = root._pendingPlannerSyncDates.slice()
        root._pendingPlannerSyncDates = []
        for (let i = 0; i < dates.length; i++) {
            const dk = dates[i]
            const dayInfo = Engine.computeDaySummary(root.state, dk)
            const evId = Number(dayInfo?.plannerEventId) || 0
            if (dayInfo && dayInfo.exercises.length > 0) {
                root.syncDayToWeeklyPlanner(dk, true, true)
            } else if (evId > 0) {
                const evListNow = root._toArray(HostServices.Events.list)
                if (evListNow.some(ev => Number(ev?.id) === evId)) {
                    root._syncingPlanner = true
                    try {
                        HostServices.Events.removeEvent(evId)
                    } finally {
                        root._syncingPlanner = false
                    }
                }
                const cleared = Engine.updateDayMetadata(root.state, dk, { plannerEventId: 0, plannerDetached: false })
                root._commitState(cleared, "", true)
                root._plannerTrigger++
            }
        }
    }

    function _handlePlannerEventRemoved(eventId): void {
        const eid = Number(eventId) || 0
        if (eid <= 0 || !root.state?.days)
            return
        const keys = Object.keys(root.state.days)
        for (let i = 0; i < keys.length; i++) {
            const dk = keys[i]
            if (Number(root.state.days[dk]?.plannerEventId) === eid) {
                const next = Engine.updateDayMetadata(root.state, dk, { plannerEventId: 0, plannerDetached: true })
                root._commitState(next, "", true)
                root._plannerTrigger++
            }
        }
    }

    function _reconcileSinglePlannerEvent(ev): void {
        if (!ev || !root.ready || root._syncingPlanner)
            return
        const evId = Number(ev.id) || 0
        const newDk = Engine.formatDateStr(ev.startDate || ev.dateTime)
        let workingState = root.state
        let touchedOld = false
        if (evId > 0 && workingState?.days) {
            const keys = Object.keys(workingState.days)
            for (let i = 0; i < keys.length; i++) {
                const dk = keys[i]
                if (dk !== newDk && Number(workingState.days[dk]?.plannerEventId) === evId) {
                    workingState = Engine.updateDayMetadata(workingState, dk, { plannerEventId: 0 })
                    touchedOld = true
                }
            }
        }
        const isTracked = Engine.isWorkoutPlannerEvent(ev)
            || Boolean(evId > 0 && workingState?.days?.[newDk] && Number(workingState.days[newDk].plannerEventId) === evId)
        if (!isTracked) {
            if (touchedOld)
                root._commitState(workingState, "", true)
            return
        }
        const parsed = Engine.parsePlannerWorkoutEvent(ev)
        if (!parsed) {
            if (touchedOld)
                root._commitState(workingState, "", true)
            return
        }
        const res = Engine.reconcilePlannerWorkoutEvent(workingState, newDk, parsed)
        if (res.changed || touchedOld)
            root._commitState(res.state, "", true)
    }

    function _maybeReconcileInitialPlannerEvents(): void {
        if (!root.ready || !HostServices.Events?.ready)
            return
        if (root._initialPlannerReconciled)
            return
        root._initialPlannerReconciled = true
        if ((root.preferences?.autoSyncPlanner ?? true) === false)
            return
        const evList = root._toArray(HostServices.Events.list)
        for (let i = 0; i < evList.length; i++) {
            const ev = evList[i]
            if (Engine.isWorkoutPlannerEvent(ev))
                root._reconcileSinglePlannerEvent(ev)
        }
    }

    function getPlannerFallbackEvents(existingLocalEvents): var {
        void root.revision
        if ((root.preferences?.autoSyncPlanner ?? true) === false)
            return []
        return Engine.buildUnsyncedPlannerEvents(root.state, existingLocalEvents)
    }

    function importPlannerWorkout(workoutItem): bool {
        const parsed = (workoutItem && workoutItem.exercises !== undefined && workoutItem.exercises !== null && typeof workoutItem.exercises.length === "number")
            ? workoutItem
            : Engine.parsePlannerWorkoutEvent(workoutItem)
        if (!parsed)
            return false
        let next = Engine.importPlannerWorkoutIntoDay(root.state, root.selectedDate, parsed)
        next = Engine.updateDayMetadata(next, root.selectedDate, { plannerDetached: false })
        root.statusMessage = "Imported workout from Weekly Planner"
        root._commitState(next, root.selectedDate)
        return true
    }

    function syncDayToWeeklyPlanner(dateStr = "", skipUndo = false, silent = false): int {
        if (!HostServices.Events?.ready) {
            if (!silent)
                root.errorMessage = "Weekly Planner store is not ready yet"
            return 0
        }
        const targetDate = Engine.formatDateStr(dateStr || root.selectedDate)
        const dayInfo = Engine.computeDaySummary(root.state, targetDate)
        if (!dayInfo || dayInfo.exercises.length === 0)
            return 0
        const payload = Engine.buildPlannerEventPayload(root.state, targetDate)
        let eventId = Number(payload.plannerEventId) || 0

        const eventsList = root._toArray(HostServices.Events.list)
        let existingEv = (eventId > 0 && eventsList.length > 0)
            ? eventsList.find(ev => Number(ev?.id) === eventId)
            : null
        if (!existingEv && eventsList.length > 0) {
            existingEv = eventsList.find(ev =>
                Engine.isWorkoutPlannerEvent(ev)
                && Engine.formatDateStr(ev.startDate || ev.dateTime) === targetDate
            ) ?? null
            if (existingEv)
                eventId = Number(existingEv.id) || 0
        }

        const nowMs = Date.now()
        const payStartMs = new Date(payload.startIso).getTime()
        const payEndMs = new Date(payload.endIso).getTime()
        const allCompleted = dayInfo.totalExercises > 0 && dayInfo.completedExercises >= dayInfo.totalExercises
        const alreadyPastOrDone = !Number.isFinite(payStartMs) || payStartMs <= nowMs || allCompleted
        const effectiveReminder = alreadyPastOrDone ? 0 : Math.max(0, Number(payload.reminderMinutes ?? 15))

        if (existingEv && eventId > 0) {
            const exStartMs = new Date(existingEv.startDate || existingEv.dateTime || "").getTime()
            const exEndMs = new Date(existingEv.endDate || "").getTime()
            const startChanged = exStartMs !== payStartMs
            const endChanged = exEndMs !== payEndMs
            const exRem = Number(existingEv.reminderMinutes ?? 15)
            const existingNotifiedOk = !alreadyPastOrDone
                || (existingEv.notified === true && existingEv.reminderNotified === true)
            const sameContent = String(existingEv.title || "") === payload.title
                && String(existingEv.description || "") === payload.description
                && !startChanged
                && !endChanged
                && exRem === effectiveReminder
                && existingNotifiedOk
            const needLinkPatch = Number(dayInfo.plannerEventId) !== eventId
                || Boolean(root.state?.days?.[targetDate]?.plannerDetached)
            if (!sameContent) {
                const patch = {
                    title: payload.title,
                    description: payload.description,
                    reminderMinutes: effectiveReminder,
                    allDay: false,
                    notified: alreadyPastOrDone ? true : (startChanged ? false : (existingEv.notified === true)),
                    reminderNotified: alreadyPastOrDone ? true : (startChanged ? false : (existingEv.reminderNotified === true))
                }
                if (startChanged || endChanged) {
                    patch.dateTime = payload.startIso
                    patch.startDate = payload.startIso
                    patch.endDate = payload.endIso
                }
                root._syncingPlanner = true
                try {
                    HostServices.Events.updateEvent(eventId, patch)
                } finally {
                    root._syncingPlanner = false
                }
            }
            if (needLinkPatch) {
                const next = Engine.updateDayMetadata(root.state, targetDate, { plannerEventId: eventId, plannerDetached: false })
                root._commitState(next, "", skipUndo)
            }
            if (!silent)
                root.statusMessage = "Updated workout block in Weekly Planner"
            root._plannerTrigger++
            return eventId
        }

        let created = null
        root._syncingPlanner = true
        try {
            created = HostServices.Events.addEvent(
                payload.title,
                payload.description,
                payload.startIso,
                payload.category,
                payload.priority,
                effectiveReminder,
                "none",
                payload.endIso,
                false
            )
            if (created && Number(created.id) > 0 && alreadyPastOrDone) {
                HostServices.Events.updateEvent(Number(created.id), {
                    notified: true,
                    reminderNotified: true
                })
            }
        } finally {
            root._syncingPlanner = false
        }
        if (created && Number(created.id) > 0) {
            eventId = Number(created.id)
            const next = Engine.updateDayMetadata(root.state, targetDate, { plannerEventId: eventId, plannerDetached: false })
            if (!silent)
                root.statusMessage = "Scheduled workout in Weekly Planner"
            root._commitState(next, "", skipUndo)
            root._plannerTrigger++
            return eventId
        }
        return 0
    }

    function openInWeeklyPlanner(dateStr = ""): void {
        const targetDate = Engine.formatDateStr(dateStr || root.selectedDate)
        const dt = Engine.parseLocalDate(targetDate)
        GlobalStates.dashboardPlannerBrowser = {
            date: dt.toISOString(),
            followToday: targetDate === root.todayStr,
            sideView: ""
        }
        GlobalStates.dashboardPageId = "weeklyPlanner"
        GlobalStates.dashboardOpen = true
    }

    // ── Nexus Contract & Export ──

    function getDaySummary(dateStr: string): var {
        return Engine.computeDaySummary(root.state, dateStr || root.todayStr)
    }

    function getRecentCheckins(limit = 6): var {
        const maxItems = Math.max(1, Math.min(50, Math.round(Number(limit) || 6)))
        return root.bodyCheckins.slice(0, maxItems)
    }

    function exportWorkoutMarkdown(dateStr = ""): string {
        return Engine.exportWorkoutMarkdown(root.state, dateStr || root.selectedDate)
    }

    function openDashboardTracker(dateStr = ""): void {
        if (dateStr && String(dateStr).trim().length > 0)
            root.selectDate(dateStr)
        GlobalStates.dashboardSelectionRestored = true
        GlobalStates.dashboardPageId = "exercisesTracker"
        GlobalStates.dashboardOpen = true
    }

    function openInNexus(): bool {
        const nx = HostServices.AlisIntergration?.nexus ?? HostServices.AlisIntergration?.session?.nexus ?? null
        if (!nx || typeof nx.open !== "function") {
            root.errorMessage = "Enable Alis Nexus in Settings → Integrations first"
            return false
        }
        GlobalStates.dashboardOpen = false
        nx.open()
        return true
    }

    on_WorkoutWriterChanged: {
        if (root.workoutExportPending) {
            root._exportVaultPath = ""
            root.errorMessage = "Nexus was disconnected before the workout export was confirmed"
        }
    }

    Connections {
        target: root._workoutWriter
        function onCaptureFinished(requester, notePath, message) {
            if (requester !== root || !root.workoutExportPending)
                return
            const vault = root._exportVaultPath
            root._exportVaultPath = ""
            if (!notePath.length) {
                root.errorMessage = message || "Could not export workout to Nexus"
                return
            }
            root.errorMessage = ""
            root.statusMessage = "Exported workout note to Alis Nexus"
            const nx = HostServices.AlisIntergration.nexus
            if (nx?.configuredVaultPath === vault && GlobalStates.dashboardOpen
                    && GlobalStates.dashboardPageId === "exercisesTracker" && nx.openNote(notePath))
                GlobalStates.dashboardOpen = false
        }
    }

    function sendWorkoutLogToNexus(dateStr = ""): bool {
        if (root.workoutExportPending)
            return false
        root.statusMessage = ""
        const nx = HostServices.AlisIntergration.nexus
        const writer = root._workoutWriter
        if (!nx || !writer) {
            root.errorMessage = "Enable Alis Nexus in Settings → Integrations first"
            return false
        }
        if (!nx.vaultConfigured) {
            root.errorMessage = "Configure a Nexus vault path before exporting notes"
            return false
        }
        const targetDate = Engine.formatDateStr(dateStr || root.selectedDate)
        const info = Engine.computeDaySummary(root.state, targetDate)
        const title = "Workout " + targetDate + " " + info.title
        root.errorMessage = ""
        root._exportVaultPath = nx.configuredVaultPath
        if (writer.captureFor(root, title, Engine.exportWorkoutMarkdown(root.state, targetDate), root._exportVaultPath))
            return true
        root._exportVaultPath = ""
        root.errorMessage = writer.errorMessage || "Could not start workout export"
        return false
    }

    Component.onDestruction: {
        plannerAutoSyncTimer.stop()
        photoImportFlushTimer.stop()
        detailFlushTimer.stop()
        photosDirResolveFlushTimer.stop()
        journalWeightSyncTimer.stop()
        root._runPendingPlannerSyncs()
        if (saveDebounceTimer.running || root._savePending) {
            saveDebounceTimer.stop()
            root._savePending = false
            root._writeSerializedNow()
        }
        root._destroyed = true
        root._pendingDetailRelPath = ""
        root._photoDirResolveQueued = false
        root._deletePhotoQueue = []
        const procs = [vaultExercisesScanProc, detailProc, mkdirProc, photosDirMkdirProc, photoImportProc, photosDirResolveProc, photoDeleteProc]
        for (const p of procs) {
            if (p && p.running) {
                try { p.signal(15) } catch (_e) { p.running = false }
            }
        }
    }
}
