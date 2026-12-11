pragma ComponentBehavior: Bound

import QtQuick
import qs.services as HostServices
import Quickshell
import Quickshell.Io
import qs.modules.common

Item {
    id: root
    property bool _live: true
    Component.onDestruction: {
        root._live = false
        if (dischargeProcess.running) {
            try { Quickshell.execDetached(["/usr/bin/pkexec", root.helperPath, "--discharge-cancel"]) } catch (_) {}
        }
        for (const p of [detector, applyProcess]) {
            try { if (p && p.running) p.running = false } catch (_) {}
        }
        for (const p of [dischargeProcess, cancelDischargeProcess]) {
            try { if (p && p.running) p.running = false } catch (_) {}
        }
        for (const t of [detectorTimeout, applyTimeout, pollTimer]) {
            try { if (t && t.running) t.stop() } catch (_) {}
        }
        try { if (dischargePollTimer && dischargePollTimer.running) dischargePollTimer.stop() } catch (_) {}
    }
    property string helperPath: "/usr/libexec/alis-battery-charge-limit"
    readonly property string packagedHelperPath: decodeURIComponent(String(Qt.resolvedUrl("../assets/helpers/alis-battery-charge-limit")).replace(/^file:\/\//, ""))

    property bool available: false
    property bool supported: false
    property bool adjustable: false
    property bool stateKnown: false
    property bool active: false
    property bool managed: false
    property int currentLimit: -1
    property int currentStart: -1
    property string backend: ""
    property string tlpVersion: ""
    property string statusReason: ""
    property string limitKind: "none"
    property int minimumLimit: 1
    property int maximumLimit: 100
    property int limitStepSize: 1
    property var allowedLimits: []
    property int fixedLimit: -1
    property string configBattery: ""
    property string managedBattery: ""
    property int managedLimit: -1
    property bool forceDischargeSupported: false
    property bool forceDischargeActive: false
    property int dischargeTarget: -1
    readonly property bool dischargingToLimit: dischargeProcess.running || root.forceDischargeActive
    property bool busy: false

    // Config.revision makes nested JsonAdapter writes observable here.
    readonly property int requestedLimit: {
        void Config.revision
        return Config.options?.battery?.chargeLimit?.threshold ?? 80
    }
    readonly property int effectiveRequestedLimit: root._normalizeRequestedLimit(root.requestedLimit)
    readonly property bool enabled: {
        void Config.revision
        return Config.options?.battery?.chargeLimit?.enable ?? false
    }
    readonly property bool discrete: root.limitKind === "discrete"
    readonly property bool continuous: root.limitKind === "continuous"

    property bool _statusSeen: false
    property bool _reconcileAfterDetect: false
    property bool _redetectAfterCurrent: false

    function _log(...args): void {
        if (Quickshell.env("QS_DEBUG") === "1") console.log(...args)
    }

    function _clearStatus(): void {
        root.available = false
        root.supported = false
        root.adjustable = false
        root.stateKnown = false
        root.active = false
        root.managed = false
        root.currentLimit = -1
        root.currentStart = -1
        root.backend = ""
        root.tlpVersion = ""
        root.statusReason = ""
        root.limitKind = "none"
        root.minimumLimit = 1
        root.maximumLimit = 100
        root.limitStepSize = 1
        root.allowedLimits = []
        root.fixedLimit = -1
        root.configBattery = ""
        root.managedBattery = ""
        root.managedLimit = -1
        root.forceDischargeSupported = false
        root.forceDischargeActive = false
    }

    function _detect(): void {
        if (!root._live)
            return
        if (!detector.running)
            detector.running = true
    }

    function refresh(): void {
        if (!root._live)
            return
        if (detector.running) {
            root._redetectAfterCurrent = true
            return
        }
        root._detect()
    }

    function _numberOr(value, fallback: int): int {
        return typeof value === "number" && isFinite(value) ? Math.round(value) : fallback
    }

    function _normalizeRequestedLimit(value: int): int {
        const requested = Number(value)

        if ((root.limitKind === "fixed" || root.limitKind === "mode") && root.fixedLimit >= 0)
            return root.fixedLimit

        if (root.limitKind === "continuous") {
            const minimum = root.minimumLimit >= 0 ? root.minimumLimit : 1
            const maximum = root.maximumLimit >= minimum ? root.maximumLimit : 100
            const step = Math.max(1, root.limitStepSize)
            const clamped = Math.max(minimum, Math.min(maximum, requested))
            return Math.max(minimum, Math.min(maximum,
                minimum + Math.round((clamped - minimum) / step) * step))
        }

        if (root.limitKind === "discrete" && root.allowedLimits.length > 0) {
            let nearest = Number(root.allowedLimits[0])
            let distance = Math.abs(nearest - requested)
            for (let index = 1; index < root.allowedLimits.length; ++index) {
                const candidate = Number(root.allowedLimits[index])
                const candidateDistance = Math.abs(candidate - requested)
                if (candidateDistance < distance) {
                    nearest = candidate
                    distance = candidateDistance
                }
            }
            return nearest
        }

        return isFinite(requested) ? Math.round(requested) : 80
    }

    function _parseStatus(line: string): void {
        if (!root._live)
            return
        let data
        try {
            data = JSON.parse(String(line ?? "").trim())
        } catch (error) {
            root._clearStatus()
            return
        }

        if (data?.schema !== 1) {
            root._clearStatus()
            return
        }

        root.available = data.available === true
        root.supported = data.supported === true
        root.adjustable = data.adjustable === true
        root.stateKnown = data.stateKnown === true
        root.active = data.active === true
        root.currentLimit = root._numberOr(data.currentLimit, -1)
        root.currentStart = root._numberOr(data.currentStart, -1)
        root.backend = String(data.plugin ?? "")
        root.tlpVersion = String(data.tlpVersion ?? "")
        root.statusReason = String(data.reason ?? "")
        root.limitKind = String(data.limitKind ?? "none")
        root.minimumLimit = root._numberOr(data.minimumLimit, 1)
        root.maximumLimit = root._numberOr(data.maximumLimit, 100)
        root.limitStepSize = Math.max(1, root._numberOr(data.stepSize, 1))
        root.allowedLimits = Array.isArray(data.allowedLimits)
            ? data.allowedLimits.filter(value => typeof value === "number" && isFinite(value)).map(value => Math.round(value))
            : []
        root.fixedLimit = root._numberOr(data.fixedLimit, -1)
        root.configBattery = String(data.configBattery ?? "")
        root.managedBattery = String(data.managedBattery ?? "")
        root.managedLimit = root._numberOr(data.managedLimit, -1)
        root.managed = data.managed === true
        root.forceDischargeSupported = data.forceDischargeSupported === true
        root.forceDischargeActive = data.forceDischargeActive === true
        root._statusSeen = true
    }

    function _matchesRequestedPolicy(): bool {
        // Disabled requires only Alis ownership to be absent; user TLP limits may remain.
        if (!root.enabled)
            return !root.managed

        if (!root.supported || !root.managed || !root.stateKnown)
            return false

        if (root.managedBattery !== root.configBattery)
            return false
        if (root.managedLimit !== root.effectiveRequestedLimit)
            return false

        return root.currentLimit === root.effectiveRequestedLimit
    }

    function apply(): void {
        if (!Config.ready)
            return

        // Coalesce config changes while status or apply is in flight.
        if (root.busy || detector.running) {
            root._reconcileAfterDetect = true
            return
        }

        if (root._matchesRequestedPolicy()) {
            root._reconcileAfterDetect = false
            root._log("[TLP] Battery charge policy already matches Alis ownership/state")
            return
        }

        // Enabling needs hardware support; disabling only needs owned state to remove.
        if (root.enabled && !root.supported) {
            root._reconcileAfterDetect = false
            return
        }
        if (!root.enabled && !root.managed) {
            root._reconcileAfterDetect = false
            return
        }

        root._reconcileAfterDetect = false
        if (!root.enabled)
            root.dischargeTarget = -1
        root.busy = true
        applyProcess.command = root.enabled
            ? ["/usr/bin/pkexec", root.helperPath, "--set", String(root.effectiveRequestedLimit)]
            : ["/usr/bin/pkexec", root.helperPath, "--disable"]
        applyProcess.running = true
    }

    function startDischargeToLimit(target: int): void {
        if (!root._live || !root.forceDischargeSupported || root.busy || dischargeProcess.running || cancelDischargeProcess.running)
            return
        const clamped = Math.max(1, Math.min(99, Math.round(Number(target) || 80)))
        root.dischargeTarget = clamped
        dischargeProcess.command = ["/usr/bin/pkexec", root.helperPath, "--discharge-to", String(clamped)]
        dischargeProcess.running = true
    }

    function stopDischargeToLimit(): void {
        if (!root._live)
            return
        root.dischargeTarget = -1
        if ((!root.forceDischargeActive && !dischargeProcess.running) || cancelDischargeProcess.running)
            return
        cancelDischargeProcess.command = ["/usr/bin/pkexec", root.helperPath, "--discharge-cancel"]
        cancelDischargeProcess.running = true
    }

    property string _lastChargeConfigSignature: ""
    readonly property string _chargeConfigSignature: String(root.enabled) + "|" + String(root.requestedLimit)

    Component.onCompleted: {
        root._lastChargeConfigSignature = root._chargeConfigSignature
        root._reconcileAfterDetect = Config.ready
        root._detect()
    }

    Connections {
        target: Config

        function onConfigChanged(): void {
            // Let revision-dependent bindings settle before comparing state.
            Qt.callLater(() => {
                if (!root._live)
                    return
                if (root._chargeConfigSignature === root._lastChargeConfigSignature)
                    return
                root._lastChargeConfigSignature = root._chargeConfigSignature
                root.apply()
            })
        }

        function onReadyChanged(): void {
            if (!Config.ready)
                return
            root._reconcileAfterDetect = true
            root._detect()
        }
    }

    Process {
        id: detector
        property bool timedOut: false
        property bool startObserved: false
        command: [root.helperPath, "--status"]

        stdout: SplitParser {
            onRead: data => root._parseStatus(data)
        }

        onRunningChanged: {
            if (detector.running) {
                detector.startObserved = false
                return
            }
            if (!root._live) {
                detectorTimeout.stop()
                return
            }
            if (detector.startObserved)
                return

            const legacyHelper = "/usr/libexec/" + "i" + "nir-battery-charge-limit"
            if (root.helperPath === "/usr/libexec/alis-battery-charge-limit") {
                root.helperPath = legacyHelper
                Qt.callLater(() => { if (root._live) root._detect() })
                return
            }
            if (root.helperPath === legacyHelper && root.packagedHelperPath.length > 0) {
                root.helperPath = root.packagedHelperPath
                Qt.callLater(() => { if (root._live) root._detect() })
                return
            }

            detectorTimeout.stop()
            root._clearStatus()
            console.warn("[TLP] Failed to start battery charge policy helper")
            if (root._redetectAfterCurrent) {
                root._redetectAfterCurrent = false
                Qt.callLater(() => { if (root._live) root._detect() })
            } else {
                root._reconcileAfterDetect = false
            }
        }

        onStarted: {
            detector.startObserved = true
            root._statusSeen = false
            detector.timedOut = false
            detectorTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            detectorTimeout.stop()
            if (!root._live)
                return
            if (detector.timedOut)
                console.warn("[TLP] Timed out while reading battery charge policy status")
            if (exitCode !== 0 || !root._statusSeen) {
                root._clearStatus()
                if (root._redetectAfterCurrent) {
                    root._redetectAfterCurrent = false
                    Qt.callLater(() => { if (root._live) root._detect() })
                } else {
                    root._reconcileAfterDetect = false
                }
                return
            }

            if (root._redetectAfterCurrent) {
                root._redetectAfterCurrent = false
                Qt.callLater(() => { if (root._live) root._detect() })
                return
            }

            const reconcile = root._reconcileAfterDetect
            root._reconcileAfterDetect = false
            if (reconcile)
                Qt.callLater(() => { if (root._live) root.apply() })
        }
    }

    Timer {
        id: detectorTimeout
        interval: 5000
        repeat: false
        onTriggered: {
            if (!detector.running)
                return
            detector.timedOut = true
            detector.running = false
        }
    }

    Process {
        id: applyProcess
        property bool timedOut: false
        property bool startObserved: false

        onRunningChanged: {
            if (applyProcess.running) {
                applyProcess.startObserved = false
                return
            }
            if (!root._live) {
                applyTimeout.stop()
                return
            }
            if (applyProcess.startObserved || !root.busy)
                return

            applyTimeout.stop()
            root.busy = false
            console.warn("[TLP] Failed to start privileged battery charge policy helper")
            root.refresh()
        }

        onStarted: {
            applyProcess.startObserved = true
            applyProcess.timedOut = false
            applyTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            applyTimeout.stop()
            if (!root._live)
                return
            root.busy = false
            if (applyProcess.timedOut)
                console.warn("[TLP] Timed out while applying battery charge policy")
            else if (exitCode !== 0)
                console.warn("[TLP] Failed to apply battery charge policy (exit code " + exitCode + ")")
            else
                root._log("[TLP] Battery charge policy applied")

            // Re-read status after mutation; preserve any queued reconciliation.
            root.refresh()
        }
    }

    Timer {
        id: applyTimeout
        interval: 60000
        repeat: false
        onTriggered: {
            if (!applyProcess.running)
                return
            applyProcess.timedOut = true
            applyProcess.running = false
        }
    }

    Process {
        id: dischargeProcess
        property bool startObserved: false
        onRunningChanged: {
            if (dischargeProcess.running) {
                dischargeProcess.startObserved = false
                return
            }
            if (!root._live || dischargeProcess.startObserved)
                return
            root.dischargeTarget = -1
            console.warn("[TLP] Failed to start supervised battery discharge helper")
            root.refresh()
        }
        onStarted: dischargeProcess.startObserved = true
        onExited: (exitCode, exitStatus) => {
            if (!root._live)
                return
            root.dischargeTarget = -1
            if (exitCode !== 0)
                console.warn("[TLP] Supervised battery discharge exited with code " + exitCode)
            root.refresh()
        }
    }

    Process {
        id: cancelDischargeProcess
        property bool startObserved: false
        onRunningChanged: {
            if (cancelDischargeProcess.running) {
                cancelDischargeProcess.startObserved = false
                return
            }
            if (!root._live || cancelDischargeProcess.startObserved)
                return
            root.dischargeTarget = -1
            console.warn("[TLP] Failed to start cancel battery discharge helper")
            root.refresh()
        }
        onStarted: cancelDischargeProcess.startObserved = true
        onExited: (exitCode, exitStatus) => {
            if (!root._live)
                return
            root.dischargeTarget = -1
            root.refresh()
        }
    }

    Connections {
        target: HostServices.Idle ?? null
        enabled: root._live
        function onResumed(): void {
            root.refresh()
        }
    }

    Timer {
        id: pollTimer
        interval: 120000
        repeat: true
        // Startup detection remains unconditional. Once settled, keep periodic
        // status verification only while Alis requests or still owns a
        // charge-limit policy, or while an apply operation is in flight.
        running: root.enabled || root.managed || root.busy
        onTriggered: root._detect()
    }

    Timer {
        id: dischargePollTimer
        interval: 5000
        repeat: true
        running: root.dischargingToLimit
        onTriggered: root.refresh()
    }
}
