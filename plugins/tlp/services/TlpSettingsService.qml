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
        for (const p of [statusProcess, mutationProcess]) {
            try { if (p && p.running) p.running = false } catch (_) {}
        }
        for (const t of [statusFlushTimer, statusTimeout, mutationFlushTimer, mutationTimeout]) {
            try { if (t && t.running) t.stop() } catch (_) {}
        }
    }

    signal mutationFinished(string kind, bool success)
    signal changesDiscarded()

    property string helperPath: "/usr/libexec/alis-battery-charge-limit"
    readonly property string packagedHelperPath: decodeURIComponent(String(Qt.resolvedUrl("../assets/helpers/alis-battery-charge-limit")).replace(/^file:\/\//, ""))
    readonly property string schemaPath: decodeURIComponent(String(Qt.resolvedUrl("../assets/tlp/tlp-settings-schema.json")).replace(/^file:\/\//, ""))

    // Keep the parsed schema as a plain JavaScript array. A QML list<var>
    // coerces nested arrays into sequence wrappers, for which Array.isArray()
    // is false; that made every category appear empty in the settings UI.
    property var categories: []
    readonly property var navigationCategories: {
        const preferredOrder = [
            "battery-care", "general", "processor", "graphics", "disks",
            "pcie", "usb", "network", "radio", "radio-device-wizard", "audio"
        ]
        const result = root._array(root.categories).slice()
        result.sort((left, right) => {
            const leftRank = preferredOrder.indexOf(String(left?.id ?? ""))
            const rightRank = preferredOrder.indexOf(String(right?.id ?? ""))
            return (leftRank < 0 ? preferredOrder.length : leftRank)
                - (rightRank < 0 ? preferredOrder.length : rightRank)
        })
        return result
    }
    property var effectiveValues: ({})
    property var managedValues: ({})
    // Platform-profile choices are runtime firmware capabilities, not a fixed list.
    property var runtimeValues: ({})
    property var pendingValues: ({})
    property var pendingChargePolicy: null
    property bool schemaLoaded: false
    readonly property int safetyRefreshIntervalMs: 30 * 60 * 1000
    property var _uiConsumers: ({})
    readonly property bool _hasUiDemand: Object.keys(root._uiConsumers).length > 0

    function setUiDemand(key: string, active: bool): void {
        const k = String(key ?? "").trim()
        if (!k.length)
            return
        const had = Boolean(root._uiConsumers[k])
        const want = Boolean(active)
        if (had === want)
            return
        const next = Object.assign({}, root._uiConsumers)
        if (want)
            next[k] = true
        else
            delete next[k]
        root._uiConsumers = next
    }
    property bool statusLoaded: false
    property bool available: false
    property bool supported: false
    property bool configAvailable: false
    property bool enabled: false
    property bool busy: false
    property string tlpVersion: ""
    property string statusReason: ""
    property string configFile: "/etc/tlp.conf"
    property string lastError: ""
    property bool _refreshPending: false
    property string _mutationKind: ""

    readonly property bool hasPendingChanges: Object.keys(root.pendingValues).length > 0
        || root.pendingChargePolicy !== null
    readonly property int pendingCount: Object.keys(root.pendingValues).length
        + (root.pendingChargePolicy !== null ? 1 : 0)
    readonly property int managedCount: Object.keys(root.managedValues).length
    readonly property bool managedConfigPresent: root.managedCount > 0
        || root.statusReason === "managed-config-invalid"
    readonly property bool canResetOverrides: root.managedConfigPresent
        && !root.hasPendingChanges
        && !root.busy

    function _clone(value): var {
        return JSON.parse(JSON.stringify(value ?? {}))
    }

    function _sameStringMap(left, right): bool {
        if (left === right)
            return true
        if (!left || !right || typeof left !== "object" || typeof right !== "object")
            return false
        const leftKeys = Object.keys(left)
        const rightKeys = Object.keys(right)
        if (leftKeys.length !== rightKeys.length)
            return false
        for (const key of leftKeys) {
            if (!Object.prototype.hasOwnProperty.call(right, key))
                return false
            const lv = left[key]
            const rv = right[key]
            if (Array.isArray(lv) || Array.isArray(rv)) {
                if (!Array.isArray(lv) || !Array.isArray(rv) || lv.length !== rv.length)
                    return false
                for (let idx = 0; idx < lv.length; idx++) {
                    if (lv[idx] !== rv[idx])
                        return false
                }
            } else if (lv !== rv) {
                return false
            }
        }
        return true
    }

    readonly property var _categoryLabels: ({
        "battery-care": "Battery care",
        "disks": "Storage",
        "pcie": "PCIe devices",
        "radio": "Radios",
        "radio-device-wizard": "Radio events"
    })

    readonly property var _conciseSettingLabels: ({
        CPU_SCALING_MIN_FREQ_ON_AC: "Min frequency",
        CPU_SCALING_MAX_FREQ_ON_AC: "Max frequency",
        CPU_SCALING_MIN_FREQ_ON_BAT: "Min frequency",
        CPU_SCALING_MAX_FREQ_ON_BAT: "Max frequency",
        CPU_SCALING_MIN_FREQ_ON_SAV: "Min frequency",
        CPU_SCALING_MAX_FREQ_ON_SAV: "Max frequency",
        CPU_MIN_PERF_ON_AC: "Min performance",
        CPU_MAX_PERF_ON_AC: "Max performance",
        CPU_MIN_PERF_ON_BAT: "Min performance",
        CPU_MAX_PERF_ON_BAT: "Max performance",
        CPU_MIN_PERF_ON_SAV: "Min performance",
        CPU_MAX_PERF_ON_SAV: "Max performance",
        INTEL_GPU_MIN_FREQ_ON_AC: "Min frequency",
        INTEL_GPU_MIN_FREQ_ON_BAT: "Min frequency",
        INTEL_GPU_MIN_FREQ_ON_SAV: "Min frequency",
        INTEL_GPU_MAX_FREQ_ON_AC: "Max frequency",
        INTEL_GPU_MAX_FREQ_ON_BAT: "Max frequency",
        INTEL_GPU_MAX_FREQ_ON_SAV: "Max frequency",
        INTEL_GPU_BOOST_FREQ_ON_AC: "Boost frequency",
        INTEL_GPU_BOOST_FREQ_ON_BAT: "Boost frequency",
        INTEL_GPU_BOOST_FREQ_ON_SAV: "Boost frequency",
        RUNTIME_PM_ENABLE: "Force enable",
        RUNTIME_PM_DISABLE: "Force disable",
        DEVICES_TO_ENABLE_ON_AC: "Enable",
        DEVICES_TO_DISABLE_ON_AC: "Disable",
        DEVICES_TO_DISABLE_ON_BAT: "Disable",
        DEVICES_TO_ENABLE_ON_BAT: "Enable",
        DEVICES_TO_DISABLE_ON_SAV: "Disable",
        DEVICES_TO_ENABLE_ON_SAV: "Enable",
        DEVICES_TO_DISABLE_ON_AC_NOT_IN_USE: "Disable idle",
        DEVICES_TO_DISABLE_ON_BAT_NOT_IN_USE: "Disable idle",
        DEVICES_TO_DISABLE_ON_SAV_NOT_IN_USE: "Disable idle",
        DEVICES_TO_DISABLE_ON_LAN_CONNECT: "LAN connect",
        DEVICES_TO_DISABLE_ON_WIFI_CONNECT: "Wi-Fi connect",
        DEVICES_TO_DISABLE_ON_WWAN_CONNECT: "WWAN connect",
        DEVICES_TO_ENABLE_ON_LAN_DISCONNECT: "LAN disconnect",
        DEVICES_TO_ENABLE_ON_WIFI_DISCONNECT: "Wi-Fi disconnect",
        DEVICES_TO_ENABLE_ON_WWAN_DISCONNECT: "WWAN disconnect",
        DEVICES_TO_ENABLE_ON_DOCK: "Enable",
        DEVICES_TO_DISABLE_ON_DOCK: "Disable",
        DEVICES_TO_ENABLE_ON_UNDOCK: "Enable",
        DEVICES_TO_DISABLE_ON_UNDOCK: "Disable"
    })

    readonly property var _settingAcronyms: ({
        TLP: "TLP", CPU: "CPU", GPU: "GPU", AMDGPU: "AMD GPU",
        USB: "USB", PCIE: "PCIe", WIFI: "Wi-Fi", WOL: "Wake-on-LAN",
        SATA: "SATA", AHCI: "AHCI", APM: "APM", PM: "PM",
        NMI: "NMI", HWP: "HWP", DPM: "DPM", IOSCHED: "I/O scheduler"
    })

    readonly property var _groupLabels: ({
        TLP_ENABLE: "TLP power management",
        TLP_DISABLE_DEFAULTS: "Intrinsic defaults",
        TLP_WARN_LEVEL: "Warnings",
        TLP_MSG_COLORS: "Message colors",
        TLP_AUTO_SWITCH: "Automatic profile switching",
        TLP_PROFILE: "Power profiles",
        TLP_PS_IGNORE: "Power-source detection",
        SOUND_POWER_SAVE: "Audio power saving",
        SOUND_POWER_SAVE_CONTROLLER: "Audio controller",
        DISK_IDLE_SECS: "Disk idle sync",
        MAX_LOST_WORK_SECS: "Writeback interval",
        DISK_DEVICES: "Target disks",
        DISK_APM_LEVEL: "Disk APM level",
        DISK_APM_CLASS_DENYLIST: "APM exclusions",
        DISK_SPINDOWN_TIMEOUT: "Disk spin-down",
        DISK_IOSCHED: "I/O scheduler",
        SATA_LINKPWR: "SATA link power",
        SATA_LINKPWR_DENYLIST: "SATA link exclusions",
        AHCI_RUNTIME_PM: "Disk runtime power",
        AHCI_RUNTIME_PM_TIMEOUT: "Runtime suspend delay",
        BAY_POWEROFF: "Optical-drive power",
        BAY_DEVICE: "Optical-drive device",
        INTEL_GPU_POWER_PROFILE: "Intel GPU power profile",
        INTEL_GPU_FREQ: "Intel GPU frequencies",
        RADEON_DPM_PERF_LEVEL: "AMD GPU performance level",
        AMDGPU_ABM_LEVEL: "AMD panel power saving",
        WIFI_PWR: "Wi-Fi power saving",
        WOL_DISABLE: "Wake-on-LAN",
        PCIE_ASPM: "PCIe link power",
        RUNTIME_PM: "PCIe runtime power",
        RUNTIME_PM_DENYLIST: "PCIe device exclusions",
        RUNTIME_PM_DRIVER_DENYLIST: "PCIe driver exclusions",
        RUNTIME_PM_DEVICE: "Forced PCIe runtime state",
        CPU_DRIVER_OPMODE: "CPU driver mode",
        CPU_SCALING_GOVERNOR: "CPU scaling governor",
        CPU_SCALING_FREQ: "CPU frequency limits",
        CPU_ENERGY_PERF_POLICY: "CPU energy policy",
        CPU_PERF: "CPU performance limits",
        CPU_BOOST: "CPU boost",
        CPU_HWP_DYN_BOOST: "Intel HWP dynamic boost",
        NMI_WATCHDOG: "NMI watchdog",
        PLATFORM_PROFILE: "Platform profile",
        MEM_SLEEP: "Suspend mode",
        DEVICES_TO_DISABLE_ON_STARTUP: "Disable radios at startup",
        DEVICES_TO_ENABLE_ON_STARTUP: "Enable radios at startup",
        DEVICES_TO_ENABLE_ON_AC: "Radios on AC",
        DEVICES_TO_DISABLE_ON_BAT: "Radios on battery",
        DEVICES_TO_DISABLE_ON_BAT_NOT_IN_USE: "Idle radios on battery",
        PROFILE_RADIO: "Profile-based radio rules",
        DEVICES_TO_DISABLE_ON_CONNECT: "On network connect",
        DEVICES_TO_ENABLE_ON_DISCONNECT: "On network disconnect",
        DEVICES_ON_DOCK: "On dock",
        DEVICES_ON_UNDOCK: "On undock",
        USB_AUTOSUSPEND: "USB autosuspend",
        USB_DENYLIST: "USB autosuspend exclusions",
        USB_EXCLUDE_AUDIO: "USB audio",
        USB_EXCLUDE_BTUSB: "USB Bluetooth",
        USB_EXCLUDE_PHONE: "USB phones",
        USB_EXCLUDE_PRINTER: "USB printers",
        USB_EXCLUDE_WWAN: "USB WWAN",
        USB_ALLOWLIST: "USB autosuspend allowlist",
        RESTORE_THRESHOLDS_ON_BAT: "Restore charge thresholds"
    })

    readonly property var _exampleValues: ({
        TLP_MSG_COLORS: "91 93 1 92",
        DISK_DEVICES: "nvme0n1 sda",
        DISK_APM_LEVEL_ON_AC: "254 254",
        DISK_APM_LEVEL_ON_BAT: "128 128",
        DISK_SPINDOWN_TIMEOUT_ON_AC: "0 0",
        DISK_SPINDOWN_TIMEOUT_ON_BAT: "0 0",
        DISK_IOSCHED: "keep",
        SATA_LINKPWR_DENYLIST: "host1",
        BAY_DEVICE: "sr0",
        RUNTIME_PM_DENYLIST: "11:22.3 44:55.6",
        RUNTIME_PM_DRIVER_DENYLIST: "amdgpu mei_me nouveau nvidia xhci_hcd",
        RUNTIME_PM_ENABLE: "11:22.3",
        RUNTIME_PM_DISABLE: "44:55.6",
        CPU_SCALING_MIN_FREQ_ON_AC: "0",
        CPU_SCALING_MAX_FREQ_ON_AC: "0",
        CPU_SCALING_MIN_FREQ_ON_BAT: "0",
        CPU_SCALING_MAX_FREQ_ON_BAT: "0",
        CPU_SCALING_MIN_FREQ_ON_SAV: "0",
        CPU_SCALING_MAX_FREQ_ON_SAV: "0",
        USB_DENYLIST: "1111:2222 3333:4444",
        USB_ALLOWLIST: "1111:2222 3333:4444"
    })

    readonly property var _commonDisplayLabels: ({
        "0": "Disabled", "1": "Enabled", N: "No", Y: "Yes",
        off: "Off", on: "On", auto: "Automatic", default: "System default",
        power_saving: "Power saving", powersave: "Power saving",
        powersupersave: "Maximum power saving", performance: "Performance",
        balanced: "Balanced", "balanced-performance": "Balanced performance",
        "low-power": "Low power", quiet: "Quiet", cool: "Cool",
        balance_performance: "Balanced performance", balance_power: "Balanced power",
        power: "Maximum power saving", active: "Active", passive: "Passive",
        guided: "Guided", s2idle: "s2idle (light sleep)",
        deep: "deep (suspend to RAM)", min_power: "Minimum power",
        med_power_with_dipm: "Medium power with DIPM",
        medium_power: "Medium power", max_performance: "Maximum performance",
        bluetooth: "Bluetooth", nfc: "NFC", wifi: "Wi-Fi", wwan: "WWAN",
        userspace: "Userspace", keep: "Keep current/default", _: "Keep current/default"
    })

    function _clearStatus(reason: string): void {
        root.statusLoaded = false
        root.available = false
        root.supported = false
        root.configAvailable = false
        root.enabled = false
        root.tlpVersion = ""
        root.statusReason = reason
        root.effectiveValues = ({})
        root.managedValues = ({})
        root.runtimeValues = ({})
    }

    function _array(value): var {
        if (value === undefined || value === null)
            return []
        try {
            return Array.from(value)
        } catch (error) {
            return []
        }
    }

    function _versionMinor(version: string): int {
        const parts = String(version ?? "").split(".")
        if (parts.length < 2 || Number(parts[0]) !== 1)
            return -1
        const minor = Number(parts[1])
        return Number.isFinite(minor) ? minor : -1
    }

    function _keepUnavailableSetting(key: string): bool {
        return root.isManaged(key)
            || Object.prototype.hasOwnProperty.call(root.pendingValues, key)
    }

    function settingAvailable(definition): bool {
        const key = String(definition?.key ?? "")
        const required = String(definition?.minVersion ?? "")
        if (required) {
            const currentMinor = root._versionMinor(root.tlpVersion)
            const requiredMinor = root._versionMinor(required)
            if (currentMinor < 0 || requiredMinor < 0 || currentMinor < requiredMinor)
                return false
        }

        if (key.startsWith("DISK_IDLE_SECS_")) {
            // TLP 1.10 discourages this legacy setting and kernel 7.0 ignores it;
            // keep only an owned/staged row so an old override remains removable.
            return root._keepUnavailableSetting(key)
        }

        if (key.startsWith("PLATFORM_PROFILE_")
                && root.statusLoaded
                && Object.prototype.hasOwnProperty.call(root.runtimeValues, key)
                && root._array(root.runtimeValues[key]).length === 0) {
            // Intrinsic defaults can exist without firmware support; keep only
            // owned/staged rows so stale overrides remain removable.
            return root._keepUnavailableSetting(key)
        }

        const capabilityValues = HostServices.TlpRuntimeCapabilities.values
        if (Object.prototype.hasOwnProperty.call(capabilityValues, key)
                && root._array(capabilityValues[key]).length === 0)
            return root._keepUnavailableSetting(key)

        if (HostServices.TlpRuntimeCapabilities.isRdwSetting(key)
                && HostServices.TlpRuntimeCapabilities.rdwProbeDone
                && !HostServices.TlpRuntimeCapabilities.rdwAvailable)
            return root._keepUnavailableSetting(key)

        return true
    }

    function settingsForCategory(category): var {
        const settings = root._array(category?.settings)
        let write = 0
        for (let read = 0; read < settings.length; read++) {
            const setting = settings[read]
            if (root.settingAvailable(setting))
                settings[write++] = setting
        }
        settings.length = write
        return settings.map(setting => {
            const multipleFrom = String(setting?.multipleFromVersion ?? "")
            if (!multipleFrom)
                return setting
            const currentMinor = root._versionMinor(root.tlpVersion)
            const requiredMinor = root._versionMinor(multipleFrom)
            if (currentMinor < requiredMinor)
                return setting
            const adapted = Object.assign({}, setting)
            adapted.type = "list"
            return adapted
        })
    }

    function categoryLabel(category): string {
        const id = String(category?.id ?? "")
        return root._categoryLabels[id] ?? String(category?.name ?? id)
    }

    function groupsForCategory(category, filterText): var {
        const settings = root.settingsForCategory(category)
        const metadata = root._array(category?.groups)
        const metadataById = ({})
        for (const entry of metadata)
            metadataById[String(entry?.id ?? "")] = entry

        const orderedIds = []
        const grouped = ({})
        for (const setting of settings) {
            const groupId = String(setting?.group ?? setting?.key ?? "")
            if (!Object.prototype.hasOwnProperty.call(grouped, groupId)) {
                const meta = metadataById[groupId] ?? ({})
                grouped[groupId] = {
                    id: groupId,
                    title: root.groupLabel(groupId, String(meta.title ?? "")),
                    description: String(meta.description ?? ""),
                    settings: []
                }
                orderedIds.push(groupId)
            }
            grouped[groupId].settings.push(setting)
        }

        for (const groupId of orderedIds) {
            if (groupId === "TLP_PROFILE")
                continue
            const group = grouped[groupId]
            let profiledCount = 0
            for (const setting of group.settings) {
                const profile = String(setting?.profile ?? "")
                if (profile === "AC" || profile === "BAT" || profile === "SAV") {
                    profiledCount++
                    if (profiledCount >= 2)
                        break
                }
            }
            if (profiledCount < 2)
                continue
            const guidance = "When overriding this group, set every shown profile together to avoid values spilling between TLP profiles."
            group.description = group.description.length > 0
                ? group.description + " " + guidance
                : guidance
        }

        const query = String(filterText ?? "").trim().toLowerCase()
        const groups = orderedIds.map(groupId => {
            const group = grouped[groupId]
            if (!query)
                return group

            const groupMatches = group.id.toLowerCase().includes(query)
                || group.title.toLowerCase().includes(query)
                || group.description.toLowerCase().includes(query)
            if (groupMatches)
                return group

            const adapted = Object.assign({}, group)
            adapted.settings = group.settings.filter(setting =>
                String(setting?.key ?? "").toLowerCase().includes(query)
                || String(setting?.description ?? "").toLowerCase().includes(query)
                || root.settingLabel(setting).toLowerCase().includes(query))
            return adapted
        })
        let write = 0
        for (let read = 0; read < groups.length; read++) {
            const group = groups[read]
            if (group.settings.length > 0)
                groups[write++] = group
        }
        groups.length = write
        return groups
    }

    function settingLabel(definition): string {
        const rawKey = String(definition?.key ?? "")
        if (Object.prototype.hasOwnProperty.call(root._conciseSettingLabels, rawKey))
            return root._conciseSettingLabels[rawKey]

        let key = rawKey
        if (key.startsWith("TLP_PROFILE_") && String(definition?.profile ?? "").length > 0)
            key = "TLP_PROFILE"
        key = key.replace(/_ON_(AC|BAT|SAV)/, "")
            .replace(/_DEFAULT$/, "")
        return key.split("_").filter(Boolean).map(word => {
            if (Object.prototype.hasOwnProperty.call(root._settingAcronyms, word))
                return root._settingAcronyms[word]
            if (word === "MIN") return "Minimum"
            if (word === "MAX") return "Maximum"
            if (word === "PWR") return "Power"
            if (word === "FREQ") return "Frequency"
            if (word === "SECS") return "Seconds"
            if (word === "OPMODE") return "Mode"
            if (word === "PERF") return "Performance"
            if (word === "POWEROFF") return "Power off"
            return word.charAt(0) + word.slice(1).toLowerCase()
        }).join(" ")
    }

    function groupLabel(groupId: string, fallbackTitle: string): string {
        if (Object.prototype.hasOwnProperty.call(root._groupLabels, groupId))
            return root._groupLabels[groupId]
        const generated = root.settingLabel({ key: groupId })
        return generated.length > 0 ? generated : String(fallbackTitle ?? "")
    }

    function _settingsUseCompactProfileRows(settings): bool {
        if (settings.length < 2)
            return false
        const firstLabel = root.settingLabel(settings[0])
        if (!firstLabel)
            return false
        return settings.every(setting =>
            String(setting?.profile ?? "").length > 0
            && root.settingLabel(setting) === firstLabel)
    }

    function groupUsesCompactProfileRows(group): bool {
        return root._settingsUseCompactProfileRows(root._array(group?.settings))
    }

    function exampleValue(definition): string {
        return String(root._exampleValues[String(definition?.key ?? "")] ?? "")
    }

    function optionValues(definition): var {
        const key = String(definition?.key ?? "")
        const capabilityValues = HostServices.TlpRuntimeCapabilities.values
        const hasCapabilityValues = Object.prototype.hasOwnProperty.call(capabilityValues, key)
        const hasHelperRuntimeValues = Object.prototype.hasOwnProperty.call(root.runtimeValues, key)
        const result = hasCapabilityValues
            ? root._array(capabilityValues[key]).map(value => String(value))
            : hasHelperRuntimeValues
                ? root._array(root.runtimeValues[key]).map(value => String(value))
                : root._array(definition?.values).map(value => String(value))

        // TLP documents "userspace" here even though TLPUI 1.10 omits it.
        if (!hasCapabilityValues
                && key.startsWith("CPU_SCALING_GOVERNOR_")
                && !result.includes("userspace"))
            result.push("userspace")

        // Preserve stale owned/staged values so users can still unset them.
        const current = String(root.value(key) ?? "").trim()
        if (current.length > 0) {
            for (const token of current.split(/\s+/)) {
                if (token.length > 0 && !result.includes(token))
                    result.push(token)
            }
        }
        return result
    }

    function profileLabel(profile): string {
        switch (String(profile ?? "")) {
        case "AC": return "AC"
        case "BAT": return "Battery"
        case "SAV": return "Power saver"
        case "DEFAULT": return "Fallback"
        default: return ""
        }
    }

    function displayValue(definition, value): string {
        const raw = String(value ?? "")
        const key = String(definition?.key ?? "")
        if (key === "TLP_WARN_LEVEL") {
            const labels = ({
                "0": "Disabled", "1": "Background only",
                "2": "Commands only", "3": "Background and commands"
            })
            return labels[raw] ?? raw
        }
        if (key === "TLP_AUTO_SWITCH") {
            const labels = ({ "0": "Disabled", "1": "Automatic", "2": "Smart" })
            return labels[raw] ?? raw
        }
        if (key === "TLP_DISABLE_DEFAULTS")
            return raw === "1" ? "Disable intrinsic defaults" : "Use intrinsic defaults"
        if (key === "WOL_DISABLE") {
            const labels = ({ N: "Allow Wake-on-LAN", Y: "Disable Wake-on-LAN" })
            return labels[raw] ?? raw
        }
        if (key === "SOUND_POWER_SAVE_CONTROLLER") {
            const labels = ({ N: "Keep controller active", Y: "Power down controller" })
            return labels[raw] ?? raw
        }
        if (key.startsWith("BAY_POWEROFF_")) {
            const labels = ({ "0": "Keep drive powered", "1": "Power off drive" })
            return labels[raw] ?? raw
        }
        if (key.startsWith("USB_EXCLUDE_")) {
            const labels = ({ "0": "Allow autosuspend", "1": "Exclude from autosuspend" })
            return labels[raw] ?? raw
        }
        if (key.startsWith("TLP_PROFILE_")) {
            const labels = ({
                AC: "AC (legacy)", PRF: "Performance", BAT: "Battery (legacy)",
                BAL: "Balanced", SAV: "Power saver"
            })
            return labels[raw] ?? raw
        }
        return root._commonDisplayLabels[raw] ?? raw.replace(/_/g, " ")
    }

    function settingNotice(definition): string {
        const key = String(definition?.key ?? "")
        const current = String(root.value(key) ?? "")
        const driver = String(HostServices.TlpRuntimeCapabilities.cpuScalingDriver ?? "")
        const profileMatch = key.match(/_ON_(AC|BAT|SAV)$/)
        const prof = profileMatch ? profileMatch[1] : ""

        if (driver === "amd-pstate-epp" && prof.length > 0) {
            if (key.startsWith("CPU_SCALING_GOVERNOR_ON_") && current === "performance") {
                const epp = String(root.value("CPU_ENERGY_PERF_POLICY_ON_" + prof) ?? "").trim()
                if (epp.length > 0 && epp !== "performance")
                    return "On amd-pstate-epp, the performance governor forces EPP to performance. Use Power saving so Energy policy applies."
            }
            if (key.startsWith("CPU_ENERGY_PERF_POLICY_ON_")
                    && current.trim().length > 0 && current.trim() !== "performance") {
                const gov = String(root.value("CPU_SCALING_GOVERNOR_ON_" + prof) ?? "").trim()
                if (gov === "performance")
                    return "On amd-pstate-epp, the performance governor forces EPP to performance. Use Power saving so Energy policy applies."
            }
        }
        if (key.startsWith("CPU_SCALING_MAX_FREQ_ON_") && prof.length > 0) {
            const trimmed = current.trim()
            const khz = /^\d+$/.test(trimmed) ? Number.parseInt(trimmed, 10) : 0
            if (Number.isFinite(khz) && khz > 0
                    && String(root.value("CPU_BOOST_ON_" + prof) ?? "").trim() === "0")
                return "CPU boost is disabled for this profile, so max frequency is clamped to base clock. Enable CPU boost to use a boost ceiling."
        }
        if ((key.startsWith("CPU_MIN_PERF_ON_") || key.startsWith("CPU_MAX_PERF_ON_"))
                && driver.startsWith("amd-pstate"))
            return "Intel P-State only: ignored on AMD CPUs. Disable this override and use CPU frequency limits instead."
        if (key === "TLP_ENABLE" && current === "0")
            return "A reboot is required for complete restoration after disabling TLP."
        if (key === "WOL_DISABLE" && current === "N")
            return "Allowing Wake-on-LAN requires a reboot before the new setting is fully effective."
        if (key.startsWith("DISK_IDLE_SECS_"))
            return "Legacy laptop-mode setting: TLP recommends not changing it, and kernel 7.0 ignores it. Disable this override unless you explicitly need legacy behavior."
        if (key.startsWith("MEM_SLEEP_"))
            return "Changing the system suspend mode can cause instability or data loss on unsupported hardware."
        return ""
    }

    function isManaged(key: string): bool {
        const pending = root.pendingValues[key]
        if (pending !== undefined)
            return pending.managed === true
        return Object.prototype.hasOwnProperty.call(root.managedValues, key)
    }

    function value(key: string): string {
        const pending = root.pendingValues[key]
        if (pending !== undefined) {
            if (pending.managed === true)
                return String(pending.value ?? "")
            // Inherited post-Apply state is authoritative only after TLP re-reads config.
            return String(root.effectiveValues[key] ?? root.managedValues[key] ?? "")
        }
        if (Object.prototype.hasOwnProperty.call(root.managedValues, key))
            return String(root.managedValues[key] ?? "")
        return String(root.effectiveValues[key] ?? "")
    }

    function effectiveValue(key: string): string {
        return String(root.effectiveValues[key] ?? "")
    }

    function chargeEnabled(): bool {
        void Config.revision
        if (root.pendingChargePolicy !== null)
            return root.pendingChargePolicy.enabled === true
        return Config.options?.battery?.chargeLimit?.enable ?? false
    }

    function chargeThreshold(): int {
        void Config.revision
        if (root.pendingChargePolicy !== null)
            return Number(root.pendingChargePolicy.threshold ?? 80)
        return Number(Config.options?.battery?.chargeLimit?.threshold ?? 80)
    }

    function _stageChargePolicy(enabled: bool, threshold: int): void {
        void Config.revision
        const originalEnabled = Config.options?.battery?.chargeLimit?.enable ?? false
        const originalThreshold = Number(Config.options?.battery?.chargeLimit?.threshold ?? 80)
        const normalizedThreshold = Math.max(1, Math.min(100, Math.round(Number(threshold))))
        if (enabled === originalEnabled && normalizedThreshold === originalThreshold)
            root.pendingChargePolicy = null
        else
            root.pendingChargePolicy = {
                enabled: enabled,
                threshold: normalizedThreshold
            }
        root.lastError = ""
    }

    function stageChargeEnabled(enabled: bool, threshold: int): void {
        root._stageChargePolicy(enabled, threshold)
    }

    function stageChargeThreshold(threshold: int): void {
        root._stageChargePolicy(root.chargeEnabled(), threshold)
    }

    function stageSet(key: string, value): void {
        const next = root._clone(root.pendingValues)
        const normalized = String(value ?? "")
        if (Object.prototype.hasOwnProperty.call(root.managedValues, key)
                && String(root.managedValues[key] ?? "") === normalized)
            delete next[key]
        else
            next[key] = { managed: true, value: normalized }
        root.pendingValues = next
        root.lastError = ""
    }

    function stageUnset(key: string): void {
        const next = root._clone(root.pendingValues)
        if (Object.prototype.hasOwnProperty.call(root.managedValues, key))
            next[key] = { managed: false, value: "" }
        else
            delete next[key]
        root.pendingValues = next
        root.lastError = ""
    }

    function discard(): void {
        root.pendingValues = ({})
        root.pendingChargePolicy = null
        root.lastError = ""
        root.changesDiscarded()
    }

    function refresh(): void {
        if (statusProcess.running || root.busy) {
            root._refreshPending = true
            return
        }
        root._refreshPending = false
        statusProcess.running = true
    }

    function _startApply(kind: string): bool {
        if (root.busy || !root.hasPendingChanges)
            return false

        const command = ["/usr/bin/pkexec", root.helperPath, "--config-apply"]
        if (root.pendingChargePolicy !== null) {
            if (root.pendingChargePolicy.enabled === true)
                command.push("--charge-set", String(root.pendingChargePolicy.threshold ?? 80))
            else
                command.push("--charge-disable")
        }
        const ops = root._clone(root.pendingValues)
        if ((Object.prototype.hasOwnProperty.call(ops, "TLP_PROFILE_AC")
                || Object.prototype.hasOwnProperty.call(ops, "TLP_PROFILE_BAT"))
                && !Object.prototype.hasOwnProperty.call(ops, "TLP_AUTO_SWITCH")
                && String(root.managedValues.TLP_AUTO_SWITCH ?? "") === "0") {
            ops["TLP_AUTO_SWITCH"] = { managed: false, value: "" }
        }
        const keys = Object.keys(ops).sort()
        for (const key of keys) {
            const operation = ops[key]
            if (operation.managed === true)
                command.push("--set", key, String(operation.value ?? ""))
            else
                command.push("--unset", key)
        }

        root.busy = true
        root.lastError = ""
        root._mutationKind = kind
        mutationProcess.command = command
        mutationProcess.running = true
        return true
    }

    function apply(): bool {
        return root._startApply("apply")
    }

    function reset(): void {
        if (root.busy)
            return
        root.busy = true
        root.lastError = ""
        root._mutationKind = "reset"
        mutationProcess.command = ["/usr/bin/pkexec", root.helperPath, "--config-reset"]
        mutationProcess.running = true
    }

    function _parseStatus(payload: string): void {
        let data
        try {
            data = JSON.parse(String(payload ?? "").trim())
        } catch (error) {
            root._clearStatus("invalid-status")
            return
        }

        if (data?.schema !== 1) {
            root._clearStatus("invalid-status")
            return
        }

        root.available = data.available === true
        root.supported = data.supported === true
        root.configAvailable = data.configAvailable === true
        root.enabled = data.enabled === true
        root.tlpVersion = String(data.tlpVersion ?? "")
        root.statusReason = String(data.reason ?? "")
        root.configFile = String(data.configFile ?? root.configFile)
        const nextEffective = data.effective && typeof data.effective === "object" ? root._clone(data.effective) : ({})
        const nextManaged = data.managed && typeof data.managed === "object" ? root._clone(data.managed) : ({})
        const nextRuntime = data.runtimeValues && typeof data.runtimeValues === "object" ? data.runtimeValues : ({})
        if (!root._sameStringMap(root.effectiveValues, nextEffective))
            root.effectiveValues = nextEffective
        if (!root._sameStringMap(root.managedValues, nextManaged))
            root.managedValues = nextManaged
        if (!root._sameStringMap(root.runtimeValues, nextRuntime))
            root.runtimeValues = nextRuntime
        root.statusLoaded = true
    }

    FileView {
        id: schemaFile
        path: root.schemaPath
        printErrors: false

        onLoaded: {
            try {
                const data = JSON.parse(schemaFile.text())
                if (data?.schema !== 1 || !Array.isArray(data.categories))
                    throw new Error("unsupported schema")
                root.categories = data.categories
                root.schemaLoaded = true
                root.refresh()
            } catch (error) {
                root.categories = []
                root.schemaLoaded = false
                root._clearStatus("schema-invalid")
                console.warn("[TLP Settings] Failed to load schema:", error)
            }
        }

        onLoadFailed: error => {
            root.categories = []
            root.schemaLoaded = false
            root._clearStatus("schema-unavailable")
            console.warn("[TLP Settings] Schema is unavailable:", error)
        }
    }

    Timer {
        id: statusFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root._live || !statusProcess._exited || statusProcess._finalized)
                return
            statusProcess._stdoutDone = true
            statusProcess._stderrDone = true
            statusProcess._finalize()
        }
    }

    Process {
        id: statusProcess
        property bool timedOut: false
        property bool startObserved: false
        property bool _exited: false
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _finalized: false
        property int _exitCode: -1
        command: [root.helperPath, "--config-status"]

        function _finalize(): void {
            if (!statusProcess._exited || statusProcess._finalized)
                return
            if (statusProcess.timedOut) {
                statusProcess._finalized = true
                statusProcess._exited = false
                statusProcess._stdoutDone = false
                statusProcess._stderrDone = false
                statusFlushTimer.stop()
                root._clearStatus("status-timeout")
                root.lastError = "TLP settings status helper timed out"
                console.warn("[TLP Settings]", root.lastError)
                if (root._refreshPending)
                    Qt.callLater(() => { if (root._live) root.refresh() })
                return
            }
            if (!statusProcess._stdoutDone || !statusProcess._stderrDone)
                return
            statusProcess._finalized = true
            statusProcess._exited = false
            statusProcess._stdoutDone = false
            statusProcess._stderrDone = false
            statusFlushTimer.stop()
            if (statusProcess._exitCode === 0) {
                root._parseStatus(statusOutput.text)
            } else {
                root._clearStatus("status-failed")
                root.lastError = statusError.text.trim()
            }

            if (root._refreshPending)
                Qt.callLater(() => { if (root._live) root.refresh() })
        }

        stdout: StdioCollector {
            id: statusOutput
            onStreamFinished: {
                statusProcess._stdoutDone = true
                statusProcess._finalize()
            }
        }

        stderr: StdioCollector {
            id: statusError
            onStreamFinished: {
                statusProcess._stderrDone = true
                statusProcess._finalize()
            }
        }

        onRunningChanged: {
            if (statusProcess.running) {
                statusProcess.startObserved = false
                statusProcess._exited = false
                statusProcess._stdoutDone = false
                statusProcess._stderrDone = false
                statusProcess._finalized = false
                statusProcess._exitCode = -1
                statusFlushTimer.stop()
                return
            }
            if (statusProcess.startObserved)
                return

            const legacyHelper = "/usr/libexec/" + "i" + "nir-battery-charge-limit"
            if (root.helperPath === "/usr/libexec/alis-battery-charge-limit") {
                root.helperPath = legacyHelper
                Qt.callLater(() => { if (root._live) root.refresh() })
                return
            }
            if (root.helperPath === legacyHelper && root.packagedHelperPath.length > 0) {
                root.helperPath = root.packagedHelperPath
                Qt.callLater(() => { if (root._live) root.refresh() })
                return
            }

            if (!root._live)
                return
            statusTimeout.stop()
            statusFlushTimer.stop()
            root._clearStatus("helper-unavailable")
            root.lastError = "TLP settings status helper failed to start"
            console.warn("[TLP Settings]", root.lastError)
            if (root._refreshPending)
                Qt.callLater(() => { if (root._live) root.refresh() })
        }

        onStarted: {
            statusProcess.startObserved = true
            statusProcess.timedOut = false
            statusProcess._finalized = false
            statusTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            statusTimeout.stop()
            if (!root._live)
                return
            statusProcess._exitCode = exitCode
            statusProcess._exited = true
            if ((statusProcess._stdoutDone && statusProcess._stderrDone) || statusProcess.timedOut)
                statusProcess._finalize()
            else
                statusFlushTimer.restart()
        }
    }

    Timer {
        id: statusTimeout
        interval: 5000
        repeat: false
        onTriggered: {
            if (!statusProcess.running)
                return
            statusProcess.timedOut = true
            statusProcess.running = false
        }
    }

    Timer {
        id: mutationFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root._live || !mutationProcess._exited || mutationProcess._finalized)
                return
            mutationProcess._stdoutDone = true
            mutationProcess._stderrDone = true
            mutationProcess._finalize()
        }
    }

    Process {
        id: mutationProcess
        property bool timedOut: false
        property bool startObserved: false
        property bool _exited: false
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _finalized: false
        property int _exitCode: -1
        property string _pendingKind: ""
        property var _pendingAppliedChargePolicy: null

        function _finalize(): void {
            if (!mutationProcess._exited || mutationProcess._finalized)
                return
            if (!mutationProcess.timedOut && (!mutationProcess._stdoutDone || !mutationProcess._stderrDone))
                return
            mutationProcess._finalized = true
            mutationProcess._exited = false
            mutationProcess._stdoutDone = false
            mutationProcess._stderrDone = false
            mutationFlushTimer.stop()
            const kind = mutationProcess._pendingKind.length > 0 ? mutationProcess._pendingKind : root._mutationKind
            const exitCode = mutationProcess._exitCode
            const success = exitCode === 0 && !mutationProcess.timedOut
            const appliedChargePolicy = mutationProcess._pendingAppliedChargePolicy !== undefined
                ? mutationProcess._pendingAppliedChargePolicy
                : (root.pendingChargePolicy === null ? null : root._clone(root.pendingChargePolicy))
            mutationProcess._pendingKind = ""
            mutationProcess._pendingAppliedChargePolicy = undefined
            root.busy = false
            if (success) {
                if (root.helperPath === root.packagedHelperPath)
                    root.helperPath = "/usr/libexec/alis-battery-charge-limit"
                root.pendingValues = ({})
                if (kind === "apply") {
                    root.pendingChargePolicy = null
                    if (appliedChargePolicy !== null) {
                        // Refresh authoritative status before Config can reconcile again.
                        if (HostServices.TlpService && "dischargeTarget" in HostServices.TlpService)
                            HostServices.TlpService.dischargeTarget = -1
                        HostServices.TlpService.refresh()
                        Config.setNestedValues({
                            "battery.chargeLimit.enable": appliedChargePolicy.enabled === true,
                            "battery.chargeLimit.threshold": Number(appliedChargePolicy.threshold ?? 80)
                        })
                    }
                }
                root.lastError = ""
            } else if (mutationProcess.timedOut) {
                root.lastError = "TLP settings operation timed out"
                console.warn("[TLP Settings]", root.lastError)
            } else {
                const detail = mutationError.text.trim() || mutationOutput.text.trim()
                root.lastError = detail || "TLP settings operation failed (exit code " + exitCode + ")"
                console.warn("[TLP Settings]", root.lastError)
            }
            root._mutationKind = ""
            root.refresh()
            root.mutationFinished(kind, success)
        }

        stdout: StdioCollector {
            id: mutationOutput
            onStreamFinished: {
                mutationProcess._stdoutDone = true
                mutationProcess._finalize()
            }
        }

        stderr: StdioCollector {
            id: mutationError
            onStreamFinished: {
                mutationProcess._stderrDone = true
                mutationProcess._finalize()
            }
        }

        onRunningChanged: {
            if (mutationProcess.running) {
                mutationProcess.startObserved = false
                mutationProcess._exited = false
                mutationProcess._stdoutDone = false
                mutationProcess._stderrDone = false
                mutationProcess._finalized = false
                mutationProcess._exitCode = -1
                mutationFlushTimer.stop()
                mutationProcess._pendingKind = root._mutationKind
                mutationProcess._pendingAppliedChargePolicy = root.pendingChargePolicy === null
                    ? null : root._clone(root.pendingChargePolicy)
                return
            }
            if (mutationProcess.startObserved || !root.busy)
                return

            if (!root._live)
                return
            mutationTimeout.stop()
            mutationFlushTimer.stop()
            const kind = root._mutationKind
            mutationProcess._pendingKind = ""
            mutationProcess._pendingAppliedChargePolicy = undefined
            root.busy = false
            root.lastError = "TLP settings operation failed to start"
            root._mutationKind = ""
            console.warn("[TLP Settings]", root.lastError)
            root.refresh()
            root.mutationFinished(kind, false)
        }

        onStarted: {
            mutationProcess.startObserved = true
            mutationProcess.timedOut = false
            mutationProcess._finalized = false
            mutationTimeout.restart()
        }

        onExited: (exitCode, exitStatus) => {
            mutationTimeout.stop()
            if (!root._live)
                return
            mutationProcess._exitCode = exitCode
            mutationProcess._exited = true
            if ((mutationProcess._stdoutDone && mutationProcess._stderrDone) || mutationProcess.timedOut)
                mutationProcess._finalize()
            else
                mutationFlushTimer.restart()
        }
    }

    Timer {
        id: mutationTimeout
        interval: 60000
        repeat: false
        onTriggered: {
            if (!mutationProcess.running)
                return
            mutationProcess.timedOut = true
            mutationProcess.running = false
        }
    }

    Timer {
        id: safetyRefreshTimer
        interval: root.safetyRefreshIntervalMs
        repeat: true
        running: root._live && root.schemaLoaded && root._hasUiDemand
        onTriggered: root.refresh()
    }
}
