pragma ComponentBehavior: Bound

import QtQuick
import qs.services as HostServices
import Quickshell
import Quickshell.Io

Item {
    id: root
    readonly property int safetyRefreshIntervalMs: 30 * 60 * 1000
    property bool _live: true

    property var values: ({})
    property var numberRanges: ({})
    property var numberDefaults: ({})
    property string cpuScalingDriver: ""
    property string intelPstateStatus: ""
    property string amdPstateStatus: ""
    property string kernelRelease: ""
    property string intelGpuDriver: ""
    property bool rdwProbeDone: false
    property bool rdwAvailable: false

    readonly property var cpuDriverModeKeys: [
        "CPU_DRIVER_OPMODE_ON_AC",
        "CPU_DRIVER_OPMODE_ON_BAT",
        "CPU_DRIVER_OPMODE_ON_SAV"
    ]
    readonly property var intelGpuMinKeys: [
        "INTEL_GPU_MIN_FREQ_ON_AC",
        "INTEL_GPU_MIN_FREQ_ON_BAT",
        "INTEL_GPU_MIN_FREQ_ON_SAV"
    ]
    readonly property var intelGpuMaxKeys: [
        "INTEL_GPU_MAX_FREQ_ON_AC",
        "INTEL_GPU_MAX_FREQ_ON_BAT",
        "INTEL_GPU_MAX_FREQ_ON_SAV"
    ]
    readonly property var intelGpuBoostKeys: [
        "INTEL_GPU_BOOST_FREQ_ON_AC",
        "INTEL_GPU_BOOST_FREQ_ON_BAT",
        "INTEL_GPU_BOOST_FREQ_ON_SAV"
    ]

    function _tokens(text: string): var {
        const cleaned = String(text ?? "")
            .replace(/[\[\]]/g, "")
            .trim()
        return cleaned.length > 0 ? cleaned.split(/\s+/) : []
    }

    function _setValues(keys, entries): void {
        const list = Array.from(entries ?? [])
        let changed = false
        for (const key of keys) {
            const current = root.values[key]
            if (!Array.isArray(current) || current.length !== list.length
                    || current.some((item, idx) => item !== list[idx])) {
                changed = true
                break
            }
        }
        if (!changed)
            return
        const next = Object.assign({}, root.values)
        for (const key of keys)
            next[key] = list.slice()
        root.values = next
    }

    function _setNumberRange(keys, minimum: int, maximum: int): void {
        let changed = false
        for (const key of keys) {
            const current = root.numberRanges[key]
            if (!current || current.min !== minimum || current.max !== maximum) {
                changed = true
                break
            }
        }
        if (!changed)
            return
        const next = Object.assign({}, root.numberRanges)
        for (const key of keys)
            next[key] = ({ min: minimum, max: maximum })
        root.numberRanges = next
    }

    function _setNumberDefault(keys, value: int): void {
        let changed = false
        for (const key of keys) {
            if (root.numberDefaults[key] !== value) {
                changed = true
                break
            }
        }
        if (!changed)
            return
        const next = Object.assign({}, root.numberDefaults)
        for (const key of keys)
            next[key] = value
        root.numberDefaults = next
    }

    function _deleteNumberMetadata(keys): void {
        let rangesChanged = false
        let defaultsChanged = false
        for (const key of keys) {
            if (Object.prototype.hasOwnProperty.call(root.numberRanges, key))
                rangesChanged = true
            if (Object.prototype.hasOwnProperty.call(root.numberDefaults, key))
                defaultsChanged = true
        }
        if (!rangesChanged && !defaultsChanged)
            return
        const ranges = Object.assign({}, root.numberRanges)
        const defaults = Object.assign({}, root.numberDefaults)
        for (const key of keys) {
            delete ranges[key]
            delete defaults[key]
        }
        if (rangesChanged)
            root.numberRanges = ranges
        if (defaultsChanged)
            root.numberDefaults = defaults
    }

    function _kernelAtLeast(major: int, minor: int): bool {
        const match = String(root.kernelRelease ?? "").match(/^(\d+)\.(\d+)/)
        if (!match)
            return false
        const currentMajor = Number(match[1])
        const currentMinor = Number(match[2])
        return currentMajor > major || (currentMajor === major && currentMinor >= minor)
    }

    function _refreshCpuDriverModes(): void {
        const driver = String(root.cpuScalingDriver ?? "").trim()
        const intelStatus = String(root.intelPstateStatus ?? "").trim()
        const amdStatus = String(root.amdPstateStatus ?? "").trim()
        let modes = []

        // intel_pstate reports scaling_driver=intel_cpufreq in passive mode,
        // so the status ABI is the authoritative capability signal there.
        if (driver === "intel_pstate" || intelStatus === "active" || intelStatus === "passive") {
            modes = ["active", "passive"]
        } else if (driver === "amd-pstate" || driver === "amd-pstate-epp"
                || amdStatus === "active" || amdStatus === "passive" || amdStatus === "guided") {
            modes = ["active", "passive"]
            // guided mode was added to amd-pstate in the kernel 6.4 era. Also
            // retain it on backported kernels already running in guided mode.
            if (amdStatus === "guided" || root._kernelAtLeast(6, 4))
                modes.push("guided")
        }
        root._setValues(root.cpuDriverModeKeys, modes)
    }

    function _clearGpuCapabilities(): void {
        root.intelGpuDriver = ""
        const keys = root.intelGpuMinKeys.concat(root.intelGpuMaxKeys, root.intelGpuBoostKeys)
        root._setValues(keys, [])
        root._deleteNumberMetadata(keys)
    }

    function _applyGpuCapabilities(payload: string): void {
        const parts = String(payload ?? "").trim().split(/\s+/)
        if (parts.length < 3) {
            root._clearGpuCapabilities()
            return
        }
        const driver = parts[0]
        const minimum = Number(parts[1])
        const maximum = Number(parts[2])
        if ((driver !== "i915" && driver !== "xe" && driver !== "mixed")
                || !Number.isFinite(minimum) || !Number.isFinite(maximum)
                || minimum < 0 || maximum < minimum) {
            root._clearGpuCapabilities()
            return
        }

        root.intelGpuDriver = driver
        root._setValues(root.intelGpuMinKeys.concat(root.intelGpuMaxKeys), ["supported"])
        root._setNumberRange(root.intelGpuMinKeys.concat(root.intelGpuMaxKeys), minimum, maximum)
        root._setNumberDefault(root.intelGpuMinKeys, minimum)
        root._setNumberDefault(root.intelGpuMaxKeys, maximum)

        if (driver === "xe") {
            // xe exposes min/max frequency controls but no boost-frequency
            // control through TLP. Keep stale overrides removable, but do not
            // advertise a new boost override that would only be a no-op.
            root._setValues(root.intelGpuBoostKeys, [])
            root._deleteNumberMetadata(root.intelGpuBoostKeys)
        } else {
            root._setValues(root.intelGpuBoostKeys, ["supported"])
            root._setNumberRange(root.intelGpuBoostKeys, minimum, maximum)
            root._setNumberDefault(root.intelGpuBoostKeys, maximum)
        }
    }

    function isRdwSetting(key: string): bool {
        const name = String(key ?? "")
        return name === "DEVICES_TO_DISABLE_ON_LAN_CONNECT"
            || name === "DEVICES_TO_DISABLE_ON_WIFI_CONNECT"
            || name === "DEVICES_TO_DISABLE_ON_WWAN_CONNECT"
            || name === "DEVICES_TO_ENABLE_ON_LAN_DISCONNECT"
            || name === "DEVICES_TO_ENABLE_ON_WIFI_DISCONNECT"
            || name === "DEVICES_TO_ENABLE_ON_WWAN_DISCONNECT"
            || name === "DEVICES_TO_ENABLE_ON_DOCK"
            || name === "DEVICES_TO_DISABLE_ON_DOCK"
            || name === "DEVICES_TO_ENABLE_ON_UNDOCK"
            || name === "DEVICES_TO_DISABLE_ON_UNDOCK"
    }

    function refreshRdw(): void {
        if (!root._live)
            return
        if (!rdwCapabilityProbe.running)
            rdwCapabilityProbe.running = true
    }

    function refresh(): void {
        if (!root._live)
            return
        governorFile.reload()
        memSleepFile.reload()
        scalingDriverFile.reload()
        if (intelPstateStatusFile.path.length > 0)
            intelPstateStatusFile.reload()
        if (amdPstateStatusFile.path.length > 0)
            amdPstateStatusFile.reload()
        kernelReleaseFile.reload()
        if (!gpuProbe.running)
            gpuProbe.running = true
        root.refreshRdw()
    }

    FileView {
        id: governorFile
        path: "/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors"

        onLoaded: root._setValues([
            "CPU_SCALING_GOVERNOR_ON_AC",
            "CPU_SCALING_GOVERNOR_ON_BAT",
            "CPU_SCALING_GOVERNOR_ON_SAV"
        ], root._tokens(governorFile.text()))

        onLoadFailed: root._setValues([
            "CPU_SCALING_GOVERNOR_ON_AC",
            "CPU_SCALING_GOVERNOR_ON_BAT",
            "CPU_SCALING_GOVERNOR_ON_SAV"
        ], [])
    }

    FileView {
        id: memSleepFile
        path: "/sys/power/mem_sleep"

        onLoaded: root._setValues([
            "MEM_SLEEP_ON_AC",
            "MEM_SLEEP_ON_BAT"
        ], root._tokens(memSleepFile.text()))

        onLoadFailed: root._setValues([
            "MEM_SLEEP_ON_AC",
            "MEM_SLEEP_ON_BAT"
        ], [])
    }

    FileView {
        id: scalingDriverFile
        path: "/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver"
        onLoaded: {
            const driver = scalingDriverFile.text().trim()
            if (driver !== "intel_pstate" && driver !== "intel_cpufreq")
                root.intelPstateStatus = ""
            if (driver !== "amd-pstate" && driver !== "amd-pstate-epp")
                root.amdPstateStatus = ""
            root.cpuScalingDriver = driver
            root._refreshCpuDriverModes()
        }
        onLoadFailed: {
            root.cpuScalingDriver = ""
            root.intelPstateStatus = ""
            root.amdPstateStatus = ""
            root._refreshCpuDriverModes()
        }
    }

    FileView {
        id: intelPstateStatusFile
        // Empty path unloads FileView: an AMD driver must not probe Intel sysfs.
        path: root.cpuScalingDriver === "intel_pstate"
            || root.cpuScalingDriver === "intel_cpufreq"
            ? "/sys/devices/system/cpu/intel_pstate/status" : ""
        printErrors: false
        onLoaded: {
            root.intelPstateStatus = intelPstateStatusFile.text().trim()
            root._refreshCpuDriverModes()
        }
        onLoadFailed: {
            root.intelPstateStatus = ""
            root._refreshCpuDriverModes()
        }
    }

    FileView {
        id: amdPstateStatusFile
        path: root.cpuScalingDriver === "amd-pstate"
            || root.cpuScalingDriver === "amd-pstate-epp"
            ? "/sys/devices/system/cpu/amd_pstate/status" : ""
        printErrors: false
        onLoaded: {
            root.amdPstateStatus = amdPstateStatusFile.text().trim()
            root._refreshCpuDriverModes()
        }
        onLoadFailed: {
            root.amdPstateStatus = ""
            root._refreshCpuDriverModes()
        }
    }

    FileView {
        id: kernelReleaseFile
        path: "/proc/sys/kernel/osrelease"
        onLoaded: {
            root.kernelRelease = kernelReleaseFile.text().trim()
            root._refreshCpuDriverModes()
        }
        onLoadFailed: {
            root.kernelRelease = ""
            root._refreshCpuDriverModes()
        }
    }

    Process {
        id: gpuProbe
        property bool timedOut: false
        property bool startObserved: false
        command: ["/bin/sh", "-c",
            "global_min=''; global_max=''; has_i915=0; has_xe=0; "
            + "for card in /sys/class/drm/card[0-9]*; do "
            + "[ -e \"$card/device/driver\" ] || continue; "
            + "driver=$(basename \"$(readlink -f \"$card/device/driver\")\"); lo=''; hi=''; "
            + "case \"$driver\" in "
            + "i915) [ -r \"$card/gt_RPn_freq_mhz\" ] && [ -r \"$card/gt_RP0_freq_mhz\" ] || continue; "
            + "lo=$(cat \"$card/gt_RPn_freq_mhz\"); hi=$(cat \"$card/gt_RP0_freq_mhz\"); has_i915=1 ;; "
            + "xe) freqdir=''; for candidate in \"$card\"/device/tile*/gt*/freq*; do "
            + "[ -d \"$candidate\" ] || continue; freqdir=$candidate; break; done; "
            + "[ -n \"$freqdir\" ] && [ -r \"$freqdir/rpn_freq\" ] && [ -r \"$freqdir/rp0_freq\" ] || continue; "
            + "lo=$(cat \"$freqdir/rpn_freq\"); hi=$(cat \"$freqdir/rp0_freq\"); has_xe=1 ;; "
            + "*) continue ;; esac; "
            + "case \"$lo\" in ''|*[!0-9]*) continue ;; esac; case \"$hi\" in ''|*[!0-9]*) continue ;; esac; "
            + "if [ -z \"$global_min\" ] || [ \"$lo\" -gt \"$global_min\" ]; then global_min=$lo; fi; "
            + "if [ -z \"$global_max\" ] || [ \"$hi\" -lt \"$global_max\" ]; then global_max=$hi; fi; done; "
            + "[ -n \"$global_min\" ] && [ -n \"$global_max\" ] && [ \"$global_min\" -le \"$global_max\" ] || exit 1; "
            + "if [ \"$has_i915\" -eq 1 ] && [ \"$has_xe\" -eq 1 ]; then kind=mixed; "
            + "elif [ \"$has_i915\" -eq 1 ]; then kind=i915; elif [ \"$has_xe\" -eq 1 ]; then kind=xe; else exit 1; fi; "
            + "printf '%s\\t%s\\t%s\\n' \"$kind\" \"$global_min\" \"$global_max\""]

        stdout: StdioCollector {
            id: gpuOutput
            onStreamFinished: {
                gpuProbe._streamDone = true
                gpuProbe._finalize()
            }
        }

        property bool _exited: false
        property bool _streamDone: false
        property bool _finalized: false
        property int _exitCode: -1

        function _finalize(): void {
            if (!root._live)
                return
            if (!gpuProbe._exited || gpuProbe._finalized)
                return
            if (gpuProbe.timedOut) {
                gpuProbe._finalized = true
                gpuProbe._exited = false
                gpuProbe._streamDone = false
                gpuProbeFlushTimer.stop()
                root._clearGpuCapabilities()
                console.warn("[TLP] Timed out while probing GPU capabilities")
                return
            }
            if (!gpuProbe._streamDone)
                return
            gpuProbe._finalized = true
            gpuProbe._exited = false
            gpuProbe._streamDone = false
            gpuProbeFlushTimer.stop()
            if (gpuProbe._exitCode === 0)
                root._applyGpuCapabilities(gpuOutput.text)
            else
                root._clearGpuCapabilities()
        }

        onRunningChanged: {
            if (!root._live)
                return
            if (gpuProbe.running) {
                gpuProbe.startObserved = false
                gpuProbe._exited = false
                gpuProbe._streamDone = false
                gpuProbe._finalized = false
                gpuProbe._exitCode = -1
                gpuProbeFlushTimer.stop()
                return
            }
            if (gpuProbe.startObserved)
                return

            gpuProbeTimeout.stop()
            gpuProbeFlushTimer.stop()
            root._clearGpuCapabilities()
            console.warn("[TLP] Failed to start GPU capability probe")
        }

        onStarted: {
            gpuProbe.startObserved = true
            gpuProbe.timedOut = false
            gpuProbe._finalized = false
            gpuProbeTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            gpuProbeTimeout.stop()
            if (!root._live)
                return
            gpuProbe._exitCode = exitCode
            gpuProbe._exited = true
            if (gpuProbe._streamDone || gpuProbe.timedOut)
                gpuProbe._finalize()
            else
                gpuProbeFlushTimer.restart()
        }
    }

    Timer {
        id: gpuProbeFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!gpuProbe._exited || gpuProbe._finalized)
                return
            gpuProbe._streamDone = true
            gpuProbe._finalize()
        }
    }

    Timer {
        id: gpuProbeTimeout
        interval: 5000
        repeat: false
        onTriggered: {
            if (!gpuProbe.running)
                return
            gpuProbe.timedOut = true
            gpuProbe.running = false
        }
    }

    Process {
        id: rdwCapabilityProbe
        property bool timedOut: false
        property bool startObserved: false
        command: [
            "/usr/bin/sh", "-c",
            "[ -x /usr/bin/tlp-rdw ] && "
                + "/usr/bin/systemctl is-enabled --quiet NetworkManager-dispatcher.service"
        ]

        onRunningChanged: {
            if (!root._live)
                return
            if (rdwCapabilityProbe.running) {
                rdwCapabilityProbe.startObserved = false
                return
            }
            if (rdwCapabilityProbe.startObserved)
                return

            rdwCapabilityTimeout.stop()
            root.rdwAvailable = false
            root.rdwProbeDone = false
            console.warn("[TLP] Failed to start RDW capability probe")
        }

        onStarted: {
            rdwCapabilityProbe.startObserved = true
            rdwCapabilityProbe.timedOut = false
            rdwCapabilityTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            rdwCapabilityTimeout.stop()
            if (!root._live)
                return
            if (rdwCapabilityProbe.timedOut) {
                root.rdwAvailable = false
                root.rdwProbeDone = false
                console.warn("[TLP] Timed out while probing RDW capabilities")
                return
            }
            root.rdwAvailable = exitCode === 0
            root.rdwProbeDone = true
        }
    }

    Timer {
        id: rdwCapabilityTimeout
        interval: 5000
        repeat: false
        onTriggered: {
            if (!rdwCapabilityProbe.running)
                return
            rdwCapabilityProbe.timedOut = true
            rdwCapabilityProbe.running = false
        }
    }

    Component.onCompleted: root.refresh()

    Component.onDestruction: {
        root._live = false
        safetyRefreshTimer.stop()
        gpuProbeFlushTimer.stop()
        gpuProbeTimeout.stop()
        rdwCapabilityTimeout.stop()
        if (gpuProbe.running)
            gpuProbe.running = false
        if (rdwCapabilityProbe.running)
            rdwCapabilityProbe.running = false
    }

    Timer {
        id: safetyRefreshTimer
        interval: root.safetyRefreshIntervalMs
        repeat: true
        running: root._live
        onTriggered: root.refresh()
    }
}
