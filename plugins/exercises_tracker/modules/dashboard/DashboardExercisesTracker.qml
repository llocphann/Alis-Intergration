pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.services as HostServices
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "components" as ExComp
import qs.modules.abyss.looks
import "ExerciseAnatomyData.js" as ExerciseAnatomyData
import "components/BodyMannequin3DEngine.js" as Mannequin3D

Item {
    id: root
    objectName: "dashboardExercisesTracker"
    focus: true

    property bool presentationActive: false
    property var demo3dManifest: null
    FileView {
        id: demo3dManifestFile
        path: Qt.resolvedUrl("components/demo3d/manifest.json")
        preload: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(demo3dManifestFile.text())
                if (parsed && typeof parsed === "object"
                        && ((parsed.exercises && typeof parsed.exercises === "object")
                            || (parsed.archetypes && typeof parsed.archetypes === "object"))) {
                    root.demo3dManifest = parsed
                } else {
                    root.demo3dManifest = null
                }
            } catch (err) {
                root.demo3dManifest = null
            }
        }
        onLoadFailed: root.demo3dManifest = null
    }
    property var backend: HostServices.AlisIntergration.exercisesTracker
        ?? HostServices.AlisIntergration.session?.exercisesTracker
        ?? null

    readonly property bool abyss: Config.options?.panelFamily === "abyss"
    readonly property bool alisEverywhere: Appearance.alisEverywhere
    readonly property bool auroraEverywhere: Appearance.auroraEverywhere

    // Stepped flat tonal layers anchored on Home Dashboard card color (DashCard / colLayer1Base)
    // with gentle ~2.2% HSL steps for nested layers (Layer 1 -> Layer 2 -> Layer 3 -> Hover).
    readonly property color colSurfaceBase: ColorUtils.applyAlpha(
        Qt.color(Appearance.colors.colLayer1Base).valid
            ? Appearance.colors.colLayer1Base
            : Appearance.colors.colLayer0Base,
        1.0
    )
    readonly property bool isDarkSurface: ColorUtils.relativeLuminance(root.colSurfaceBase) < 0.35
    // Lighten nested layers when headroom exists; subtly step deeper on near-white canvases
    readonly property real tonalDir: Qt.color(root.colSurfaceBase).hslLightness > 0.86 ? -1 : 1

    readonly property color colCard: abyss
        ? ColorUtils.applyAlpha(root.colSurfaceBase, Math.max(0.88, AbyssStyle.cardOpacity))
        : Appearance.angelEverywhere ? Appearance.angel.colGlassCard
        : alisEverywhere ? Appearance.alis.colLayer1
        : auroraEverywhere ? Appearance.aurora.colSubSurface
        : Appearance.colors.colLayer1
    readonly property color colCardElevated: {
        const tonal = ColorUtils.tonalStep(
            root.colSurfaceBase,
            root.tonalDir * 0.022,
            1.04
        )
        const base = abyss
            ? tonal
            : Appearance.angelEverywhere ? Appearance.angel.colGlassCardHover
            : alisEverywhere ? Appearance.alis.colLayer2
            : tonal
        return ColorUtils.applyAlpha(base, Math.max(0.94, root.colCard.a))
    }
    readonly property color colInputBg: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(
            root.colSurfaceBase,
            root.tonalDir * (root.tonalDir > 0 ? 0.068 : 0.055),
            1.09
        ),
        0.96
    )
    readonly property color colInputBorder: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colSurfaceBase, root.tonalDir * 0.22, 1.12),
        root.isDarkSurface ? 0.42 : 0.38
    )
    readonly property color colCardHover: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(
            root.colSurfaceBase,
            root.tonalDir * (root.tonalDir > 0 ? 0.084 : 0.075),
            1.10
        ),
        1.0
    )

    readonly property color _rawText: abyss
        ? (root.isDarkSurface ? AbyssStyle.textColor : "#10141c")
        : Appearance.angelEverywhere ? Appearance.angel.colText
        : alisEverywhere ? Appearance.alis.colText
        : Appearance.colors.colOnLayer0
    readonly property color colText: ColorUtils.ensureReadable(root._rawText, root.colCardElevated, 7.0)
    readonly property color _rawSubtext: abyss
        ? ColorUtils.mix(root.colText, root.colSurfaceBase, 0.72)
        : Appearance.angelEverywhere ? Appearance.angel.colTextSecondary
        : alisEverywhere ? Appearance.alis.colTextSecondary
        : Appearance.colors.colSubtext
    readonly property color colSubtext: ColorUtils.ensureReadable(root._rawSubtext, root.colCardElevated, 4.6)
    readonly property color colBorder: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colSurfaceBase, root.tonalDir * 0.22, 1.10),
        0.07
    )
    readonly property color colAccentFill: ColorUtils.applyAlpha(
        abyss ? AbyssStyle.accent : Appearance.colors.colPrimary,
        1.0
    )
    readonly property color colAccent: ColorUtils.adaptAccent(root.colAccentFill, root.colCardElevated, 4.5)
    readonly property color colOnAccent: ColorUtils.ensureReadable(
        Appearance.colors.colOnPrimary,
        root.colAccentFill,
        5.5
    )
    readonly property color colToggledBg: ColorUtils.applyAlpha(
        Appearance.colors.colSecondaryContainer,
        Math.max(0.92, root.colCardElevated.a)
    )
    readonly property color colOnToggled: ColorUtils.ensureReadable(
        Appearance.colors.colOnSecondaryContainer,
        root.colToggledBg,
        5.5
    )
    readonly property color colErrorText: ColorUtils.ensureReadable(
        Appearance.colors.colError,
        root.colCardElevated,
        4.6
    )
    readonly property color colTrackBg: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colSurfaceBase, root.tonalDir * 0.044, 1.07),
        1.0
    )
    readonly property color colBannerBg: ColorUtils.mix(root.colCardElevated, root.colAccentFill, 0.82)
    readonly property color colOnBanner: ColorUtils.ensureReadable(root.colAccent, root.colBannerBg, 5.5)
    readonly property color colCompletedRowBg: ColorUtils.mix(root.colCardElevated, root.colAccentFill, 0.86)
    readonly property color colSecondaryMuscle: Qt.tint(
        Qt.color("#e0af68"),
        Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.16)
    )
    readonly property color colSecondaryMuscleText: ColorUtils.ensureReadable(
        root.colSecondaryMuscle,
        root.colCardElevated,
        4.6
    )
    readonly property color colSecondaryBannerBg: ColorUtils.mix(root.colCardElevated, root.colSecondaryMuscle, 0.84)
    readonly property color colOnSecondaryBanner: ColorUtils.ensureReadable(root.colSecondaryMuscle, root.colSecondaryBannerBg, 5.5)

    readonly property string preferredWeightUnit: root.backend?.preferences?.weightUnit ?? "kg"
    readonly property bool showBodyMetricsInputs: root.backend?.preferences?.showBodyMetrics ?? true

    function kgToDisplayWeight(kgVal: real, decimals = 1): real {
        const kg = Number(kgVal) || 0
        const raw = root.preferredWeightUnit === "lb" ? (kg * 2.20462262185) : kg
        const factor = Math.pow(10, decimals)
        return Math.round(raw * factor) / factor
    }

    function formatWeightDisplay(kgVal: real, decimals = 1): string {
        const u = root.preferredWeightUnit === "lb" ? "lb" : "kg"
        const val = root.kgToDisplayWeight(kgVal, decimals)
        return (decimals > 0 ? val.toFixed(decimals) : String(Math.round(val))) + " " + u
    }

    function displayInputToKg(inputVal: real): real {
        const v = Number(inputVal) || 0
        if (v <= 0)
            return 0
        if (root.preferredWeightUnit === "lb")
            return Math.round((v / 2.20462262185) * 100) / 100
        return Math.round(v * 100) / 100
    }

    // Composer & UI state
    property string editingExerciseId: ""
    property string draftNameQuery: ""
    property string debouncedSearchQuery: ""
    property bool _suppressFocusSearchOpen: false
    property string draftNexusRelPath: ""
    property var draftNexusMeta: null
    property bool exerciseSearchOpen: false
    onExerciseSearchOpenChanged: {
        if (!exerciseSearchOpen)
            root.clearSearchSelection()
    }
    property bool searchDropdownHovered: false
    property int exerciseSearchIndex: -1
    property string draftCategory: "chest"
    property int draftSets: root.backend?.preferences?.defaultSets ?? 3
    property string draftReps: "10"
    property string draftWeight: ""
    property string draftWeightUnit: ""
    property string draftDurationMin: ""
    property int draftDurationSec: 0
    property int draftRestSec: root.backend?.preferences?.defaultRestSeconds ?? 90
    property string draftSetStyle: "normal"
    property string _editInitialSetStyle: "normal"
    property string _editOriginalName: ""

    // Lifted per-set expansion state (survives delegate rebuilds on dayPlan updates)
    property var expandedSetExerciseIds: ({})
    property var expandedAllChipsIds: ({})

    function isSetDetailsExpanded(exId: string): bool {
        return Boolean(root.expandedSetExerciseIds?.[String(exId ?? "")])
    }

    function toggleSetDetailsExpanded(exId: string): void {
        const key = String(exId ?? "")
        if (!key.length)
            return
        const next = Object.assign({}, root.expandedSetExerciseIds)
        if (next[key])
            delete next[key]
        else
            next[key] = true
        root.expandedSetExerciseIds = next
    }

    function isAllSetChipsExpanded(exId: string): bool {
        return Boolean(root.expandedAllChipsIds?.[String(exId ?? "")])
    }

    function toggleAllSetChipsExpanded(exId: string): void {
        const key = String(exId ?? "")
        if (!key.length)
            return
        const next = Object.assign({}, root.expandedAllChipsIds)
        if (next[key])
            delete next[key]
        else
            next[key] = true
        root.expandedAllChipsIds = next
    }

    Connections {
        target: root.backend
        function onFocusExerciseRequested(exerciseId: string): void {
            const list = root.filteredDayExercises ?? []
            const idx = list.findIndex(item => String(item?.id ?? "") === String(exerciseId ?? ""))
            if (idx >= 0)
                checklistView.positionViewAtIndex(idx, ListView.Contain)
        }
    }

    // Inspected exercise detail state (replaces right-hand Body Tracker temporarily)
    property string inspectedExerciseId: ""
    property var selectedExerciseIds: []
    property int exerciseSelectionAnchor: -1
    property string _selectionDate: ""
    property var selectedSearchItems: []
    property int searchSelectionAnchor: -1
    property bool exerciseDragActive: false
    property string dragSourceId: ""
    property string dragSourceLabel: ""
    property var dragExerciseIds: []
    property int dragFromIndex: -1
    property int dragTargetSlot: -1
    property real dragPointerY: 0
    property real dragGrabOffsetY: 0
    readonly property bool dragReorderEnabled: root.activeMuscleFilter.length === 0 && (root.filteredDayExercises?.length ?? 0) > 1
    onDragReorderEnabledChanged: {
        if (!dragReorderEnabled && root.exerciseDragActive)
            root.cancelExerciseDrag()
    }
    property bool detailDemoPlaying: true
    property var expandedDemoMeta: null
    property string largeDemoStageMode: "demo"
    onExpandedDemoMetaChanged: {
        if (root.expandedDemoMeta !== null) {
            root.largeDemoStageMode = "demo"
            largeDemoStage.showCues = false
        }
    }
    property string activeMuscleFilter: ""

    property string stagedPhotoPath: ""
    property bool bodyComposerOpen: false
    property bool showPhotoPathInput: false
    property bool showMeasurementsDrawer: false
    property string editingCheckinId: ""
    property string bodyGalleryMode: {
        const pref = String(root.backend?.preferences?.defaultGalleryMode ?? "body3d")
        return (pref === "compare" || pref === "progress" || pref === "body3d") ? pref : "body3d"
    } // "body3d" | "compare" | "progress"
    onBodyGalleryModeChanged: root.confirmDeleteCheckinId = ""
    property bool showSaveTemplateBar: false
    property string confirmDeleteCheckinId: ""
    property var previewCheckin: null

    readonly property var filteredDayExercises: {
        const list = root.dayPlan?.exercises ?? []
        const f = Mannequin3D.canonicalMuscle(root.activeMuscleFilter)
        if (!f)
            return list
        return list.filter(ex => {
            const meta = root.backend?.resolveExerciseMetadata ? root.backend.resolveExerciseMetadata(ex) : null
            const combined = (meta?.primaryMuscles ?? []).concat(meta?.secondaryMuscles ?? [])
            for (let i = 0; i < combined.length; i++) {
                if (Mannequin3D.canonicalMuscle(combined[i]) === f)
                    return true
            }
            return Mannequin3D.canonicalMuscle(ex.category) === f
        })
    }

    function toggleMuscleFilter(muscleKey: string): void {
        const clean = Mannequin3D.canonicalMuscle(muscleKey)
        if (!clean)
            return
        root.activeMuscleFilter = (root.activeMuscleFilter === clean) ? "" : clean
    }

    function openMeasurementsForZone(zoneKey: string): void {
        if (!root.showBodyMetricsInputs) {
            if (root.backend)
                root.backend.statusMessage = Translation.tr("Enable Body Metrics in Settings to edit measurements")
            return
        }
        root.bodyComposerOpen = true
        root.showMeasurementsDrawer = true
        if (zoneKey === "waistCm")
            bodyWaistField.forceActiveFocus()
        else if (zoneKey === "neckCm")
            bodyNeckField.forceActiveFocus()
        else if (zoneKey === "hipCm") {
            if ((root.backend?.bodyProfile?.gender ?? "male") === "female")
                bodyHipField.forceActiveFocus()
            else if (root.backend)
                root.backend.statusMessage = Translation.tr("Hip measurement applies when Female profile is active")
        } else if (zoneKey === "chestCm")
            bodyChestField.forceActiveFocus()
        else if (zoneKey === "shouldersCm")
            bodyShouldersField.forceActiveFocus()
        else if (zoneKey === "armCm")
            bodyArmField.forceActiveFocus()
        else if (zoneKey === "thighCm")
            bodyThighField.forceActiveFocus()
        else if (zoneKey === "calfCm")
            bodyCalfField.forceActiveFocus()
    }

    function beginEditBodyCheckin(bc): void {
        if (!bc)
            return
        root.confirmDeleteCheckinId = ""
        root.bodyComposerOpen = true
        root.editingCheckinId = String(bc.id || "")
        bodyWeightField.text = Number(bc.weightKg) > 0 ? String(root.kgToDisplayWeight(bc.weightKg, 1)) : ""
        bodyFatField.text = Number(bc.bodyFatPct) > 0 ? String(bc.bodyFatPct) : ""
        bodyWaistField.text = Number(bc.waistCm) > 0 ? String(bc.waistCm) : ""
        bodyNeckField.text = Number(bc.neckCm) > 0 ? String(bc.neckCm) : ""
        bodyHipField.text = Number(bc.hipCm) > 0 ? String(bc.hipCm) : ""
        bodyChestField.text = Number(bc.chestCm) > 0 ? String(bc.chestCm) : ""
        bodyShouldersField.text = Number(bc.shouldersCm) > 0 ? String(bc.shouldersCm) : ""
        bodyArmField.text = Number(bc.armCm) > 0 ? String(bc.armCm) : ""
        bodyThighField.text = Number(bc.thighCm) > 0 ? String(bc.thighCm) : ""
        bodyCalfField.text = Number(bc.calfCm) > 0 ? String(bc.calfCm) : ""
        bodyNoteField.text = String(bc.note || "")
        if (Number(bc.neckCm) > 0 || Number(bc.hipCm) > 0 || Number(bc.chestCm) > 0
                || Number(bc.shouldersCm) > 0 || Number(bc.armCm) > 0 || Number(bc.thighCm) > 0 || Number(bc.calfCm) > 0)
            root.showMeasurementsDrawer = true
    }

    function cancelEditBodyCheckin(): void {
        root.editingCheckinId = ""
        bodyWeightField.text = ""
        bodyFatField.text = ""
        bodyWaistField.text = ""
        bodyNeckField.text = ""
        bodyHipField.text = ""
        bodyChestField.text = ""
        bodyShouldersField.text = ""
        bodyArmField.text = ""
        bodyThighField.text = ""
        bodyCalfField.text = ""
        bodyNoteField.text = ""
    }

    readonly property var dayPlan: root.backend?.dayPlan ?? ({
        date: "",
        routine: "push",
        routineLabel: "Push",
        title: "Push Strength",
        plannerEventId: 0,
        scheduledStart: "18:00",
        scheduledEnd: "19:00",
        sessionNote: "",
        exercises: [],
        totalExercises: 0,
        completedExercises: 0,
        completionPct: 0,
        volumeKg: 0,
        estimatedDurationMin: 0
    })

    readonly property var summary: root.backend?.todaySummary ?? ({
        currentStreakDays: 0,
        weeklyVolumeKg: 0,
        totalLoggedWorkouts: 0,
        totalBodyCheckins: 0,
        latestWeightKg: 0,
        latestBodyFatPct: 0
    })

    readonly property var checkins: root.backend?.bodyCheckins ?? []
    readonly property var checkinsWithPhotos: root.checkins.filter(item => item.hasPhoto)
    readonly property var latestCheckin: root.checkins.length > 0 ? root.checkins[0] : null
    readonly property var baselineCheckin: root.checkins.length > 1 ? root.checkins[root.checkins.length - 1] : root.latestCheckin

    readonly property var exerciseSearchResults: {
        void root.backend?.revision
        void root.backend?.nexusExercises
        if (!root.exerciseSearchOpen || !root.backend || typeof root.backend.searchExercises !== "function")
            return []
        return root.backend.searchExercises(root.debouncedSearchQuery)
    }

    readonly property var inspectedExercise: {
        if (!root.inspectedExerciseId.length)
            return null
        const list = root.dayPlan?.exercises ?? []
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.id ?? "") === root.inspectedExerciseId)
                return list[i]
        }
        return null
    }

    readonly property var inspectedDetail: {
        void root.backend?._detailRevision
        void root.backend?.nexusExercises
        if (!root.inspectedExercise || !root.backend || typeof root.backend.resolveExerciseMetadata !== "function")
            return null
        return root.backend.resolveExerciseMetadata(root.inspectedExercise)
    }

    readonly property bool allSelectedExercisesDone: {
        if (root.selectedExerciseIds.length === 0)
            return false
        const list = root.filteredDayExercises
        let matched = 0
        for (let i = 0; i < list.length; i++) {
            const ex = list[i]
            if (ex && root.selectedExerciseIds.includes(ex.id)) {
                matched++
                if (!ex.completed)
                    return false
            }
        }
        return matched > 0
    }

    function _pruneSelectedExerciseIds(): void {
        const list = root.filteredDayExercises
        if (root.exerciseSelectionAnchor >= list.length)
            root.exerciseSelectionAnchor = -1
        if (root.selectedExerciseIds.length === 0)
            return
        const validSet = ({})
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.id)
                validSet[String(list[i].id)] = true
        }
        const next = root.selectedExerciseIds.filter(id => Boolean(validSet[String(id)]))
        if (next.length !== root.selectedExerciseIds.length)
            root.selectedExerciseIds = next
        if (next.length === 0)
            root.exerciseSelectionAnchor = -1
    }

    function clearExerciseSelection(): void {
        root.selectedExerciseIds = []
        root.exerciseSelectionAnchor = -1
    }

    function cancelExerciseDrag(): void {
        dragAutoScrollTimer.stop()
        root.exerciseDragActive = false
        root.dragSourceId = ""
        root.dragSourceLabel = ""
        root.dragExerciseIds = []
        root.dragFromIndex = -1
        root.dragTargetSlot = -1
        root.dragPointerY = 0
        root.dragGrabOffsetY = 0
    }

    function computeDropSlotForY(yInList: real): int {
        const total = checklistView.count
        if (total <= 1)
            return 0
        const origin = checklistView.originY
        const contentYPos = Math.max(origin, yInList + checklistView.contentY)
        const probeX = Math.max(4, checklistView.width * 0.5)
        const hitIdx = checklistView.indexAt(probeX, contentYPos)
        if (hitIdx >= 0 && hitIdx < total) {
            const hitItem = checklistView.itemAtIndex(hitIdx)
            if (hitItem)
                return contentYPos < (hitItem.y + Math.max(24, hitItem.height) * 0.5) ? hitIdx : (hitIdx + 1)
        }
        let firstSeen = -1
        let lastSeen = -1
        for (let i = 0; i < total; i++) {
            const rowItem = checklistView.itemAtIndex(i)
            if (!rowItem)
                continue
            if (firstSeen < 0)
                firstSeen = i
            lastSeen = i
            if (contentYPos < rowItem.y + Math.max(24, rowItem.height) * 0.5)
                return i
        }
        if (lastSeen >= 0)
            return Math.min(total, lastSeen + 1)
        const span = Math.max(1, checklistView.contentHeight)
        return Math.max(0, Math.min(total, Math.round(((contentYPos - origin) / span) * total)))
    }

    function dropIndicatorYForSlot(slot: int, scrollY: real): real {
        const total = checklistView.count
        if (total <= 0)
            return 2
        const clampedSlot = Math.max(0, Math.min(total, slot))
        let contentYLine = checklistView.originY
        if (clampedSlot === 0) {
            const firstItem = checklistView.itemAtIndex(0)
            contentYLine = firstItem ? (firstItem.y - 2) : checklistView.originY
        } else if (clampedSlot >= total) {
            const lastItem = checklistView.itemAtIndex(total - 1)
            contentYLine = lastItem ? (lastItem.y + lastItem.height + 2) : (checklistView.originY + checklistView.contentHeight)
        } else {
            const nextItem = checklistView.itemAtIndex(clampedSlot)
            const prevItem = checklistView.itemAtIndex(clampedSlot - 1)
            if (nextItem && prevItem)
                contentYLine = (prevItem.y + prevItem.height + nextItem.y) * 0.5
            else if (nextItem)
                contentYLine = nextItem.y - checklistView.spacing * 0.5
            else if (prevItem)
                contentYLine = prevItem.y + prevItem.height + checklistView.spacing * 0.5
            else
                contentYLine = checklistView.originY + (clampedSlot / total) * Math.max(1, checklistView.contentHeight)
        }
        return Math.max(2, Math.min(Math.max(2, checklistView.height - 4), contentYLine - scrollY))
    }

    function beginExerciseDrag(ex, rowIdx: int, pointerYInList: real, grabOffsetY: real): void {
        if (!ex || !root.dragReorderEnabled)
            return
        const exId = String(ex.id ?? "")
        if (!exId.length)
            return
        let ids = [exId]
        if (root.selectedExerciseIds.length > 0 && root.selectedExerciseIds.includes(exId)) {
            const ordered = []
            const list = root.filteredDayExercises
            for (let i = 0; i < list.length; i++) {
                const rid = String(list[i]?.id ?? "")
                if (rid.length && root.selectedExerciseIds.includes(rid))
                    ordered.push(rid)
            }
            if (ordered.length > 0)
                ids = ordered
        }
        root.dragSourceId = exId
        root.dragSourceLabel = String(ex.name ?? "")
        root.dragExerciseIds = ids
        root.dragFromIndex = rowIdx
        root.dragGrabOffsetY = Math.max(6, Math.min(34, grabOffsetY))
        root.dragPointerY = Math.max(0, Math.min(checklistView.height, pointerYInList))
        root.dragTargetSlot = root.computeDropSlotForY(root.dragPointerY)
        root.exerciseDragActive = true
        dragAutoScrollTimer.start()
        root.forceActiveFocus()
    }

    function updateExerciseDrag(pointerYInList: real): void {
        if (!root.exerciseDragActive)
            return
        root.dragPointerY = Math.max(0, Math.min(checklistView.height, pointerYInList))
        root.dragTargetSlot = root.computeDropSlotForY(root.dragPointerY)
    }

    function finishExerciseDrag(): bool {
        if (!root.exerciseDragActive)
            return false
        const ids = root.dragExerciseIds.slice()
        const sourceId = root.dragSourceId
        const slot = root.dragTargetSlot
        root.cancelExerciseDrag()
        if (ids.length > 0 && slot >= 0 && root.backend && typeof root.backend.reorderExercises === "function") {
            const moved = root.backend.reorderExercises(ids, slot)
            if (moved && root.exerciseSelectionAnchor >= 0) {
                const list = root.filteredDayExercises
                const nextAnchor = list.findIndex(item => String(item?.id ?? "") === sourceId)
                root.exerciseSelectionAnchor = nextAnchor >= 0
                    ? nextAnchor
                    : (root.selectedExerciseIds.length > 0
                        ? list.findIndex(item => root.selectedExerciseIds.includes(String(item?.id ?? "")))
                        : -1)
            }
            return moved
        }
        return false
    }

    function selectAllFilteredExercises(): void {
        const list = root.filteredDayExercises
        const ids = []
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.id)
                ids.push(String(list[i].id))
        }
        root.selectedExerciseIds = ids
        root.exerciseSelectionAnchor = ids.length > 0 ? 0 : -1
    }

    function handleChecklistItemClick(ex, idx: int, modifiers: int): void {
        if (!ex)
            return
        const exId = String(ex.id ?? "")
        if (!exId.length)
            return
        const isShift = Boolean(modifiers & Qt.ShiftModifier)
        const isCtrl = Boolean(modifiers & Qt.ControlModifier)
        const list = root.filteredDayExercises

        if (isShift && list.length > 0) {
            let anchor = root.exerciseSelectionAnchor
            if (anchor < 0 || anchor >= list.length) {
                anchor = list.findIndex(item => String(item?.id ?? "") === root.inspectedExerciseId)
                if (anchor < 0)
                    anchor = idx
                root.exerciseSelectionAnchor = anchor
            }
            const lo = Math.max(0, Math.min(anchor, idx))
            const hi = Math.min(list.length - 1, Math.max(anchor, idx))
            const next = isCtrl ? root.selectedExerciseIds.slice() : []
            const seen = ({})
            for (let k = 0; k < next.length; k++)
                seen[next[k]] = true
            for (let i = lo; i <= hi; i++) {
                const rid = String(list[i]?.id ?? "")
                if (rid.length && !seen[rid]) {
                    seen[rid] = true
                    next.push(rid)
                }
            }
            root.selectedExerciseIds = next
            root.forceActiveFocus()
            return
        }

        if (isCtrl) {
            const next = root.selectedExerciseIds.slice()
            if (next.length === 0 && root.inspectedExerciseId.length > 0 && root.inspectedExerciseId !== exId
                    && list.some(item => String(item?.id ?? "") === root.inspectedExerciseId)) {
                next.push(root.inspectedExerciseId)
            }
            const pos = next.indexOf(exId)
            if (pos >= 0) {
                next.splice(pos, 1)
                if (root.exerciseSelectionAnchor < 0)
                    root.exerciseSelectionAnchor = idx
            } else {
                next.push(exId)
                root.exerciseSelectionAnchor = idx
            }
            root.selectedExerciseIds = next
            root.forceActiveFocus()
            return
        }

        root.selectedExerciseIds = []
        root.exerciseSelectionAnchor = idx
        root.inspectExercise(ex)
    }

    function toggleSelectedExercisesDone(): void {
        if (!root.backend || root.selectedExerciseIds.length === 0)
            return
        const targetDone = !root.allSelectedExercisesDone
        root.backend.setExercisesCompleted(root.selectedExerciseIds.slice(), targetDone)
    }

    readonly property bool allSelectedInSameSuperset: {
        if (root.selectedExerciseIds.length < 2)
            return false
        const list = root.dayPlan?.exercises ?? []
        let firstSs = ""
        let matched = 0
        for (let i = 0; i < list.length; i++) {
            const ex = list[i]
            if (ex && root.selectedExerciseIds.includes(ex.id)) {
                matched++
                const ss = String(ex.supersetId || "")
                if (!ss.length)
                    return false
                if (!firstSs.length)
                    firstSs = ss
                else if (firstSs !== ss)
                    return false
            }
        }
        return matched >= 2 && firstSs.length > 0
    }

    function toggleSelectedExercisesSuperset(): void {
        if (!root.backend || root.selectedExerciseIds.length < 2)
            return
        const ids = root.selectedExerciseIds.slice()
        if (root.allSelectedInSameSuperset)
            root.backend.unlinkSuperset(ids)
        else
            root.backend.linkSuperset(ids)
    }

    function deleteSelectedExercises(): void {
        if (!root.backend || root.selectedExerciseIds.length === 0)
            return
        const ids = root.selectedExerciseIds.slice()
        root.clearExerciseSelection()
        root.backend.removeExercises(ids)
    }

    function _searchItemKey(item): string {
        if (!item)
            return ""
        const rel = String(item.relPath ?? "").trim().toLowerCase()
        if (rel.length > 0)
            return "rel:" + rel
        return "title:" + String(item.title ?? "").trim().toLowerCase()
    }

    function isSearchItemSelected(item): bool {
        const key = root._searchItemKey(item)
        if (!key.length)
            return false
        for (let i = 0; i < root.selectedSearchItems.length; i++) {
            if (root.selectedSearchItems[i]?.key === key)
                return true
        }
        return false
    }

    function clearSearchSelection(): void {
        root.selectedSearchItems = []
        root.searchSelectionAnchor = -1
    }

    function handleSearchResultClick(item, idx: int, modifiers: int): void {
        if (!item)
            return
        const isShift = Boolean(modifiers & Qt.ShiftModifier)
        const isCtrl = Boolean(modifiers & Qt.ControlModifier)
        const results = root.exerciseSearchResults

        if (isShift && results.length > 0) {
            searchCloseTimer.stop()
            root.exerciseSearchOpen = true
            let anchor = root.searchSelectionAnchor
            if (anchor < 0 || anchor >= results.length) {
                anchor = (root.exerciseSearchIndex >= 0 && root.exerciseSearchIndex < results.length)
                    ? root.exerciseSearchIndex
                    : idx
                root.searchSelectionAnchor = anchor
            }
            const lo = Math.max(0, Math.min(anchor, idx))
            const hi = Math.min(results.length - 1, Math.max(anchor, idx))
            const next = isCtrl ? root.selectedSearchItems.slice() : []
            const seen = ({})
            for (let k = 0; k < next.length; k++)
                seen[next[k].key] = true
            for (let i = lo; i <= hi; i++) {
                const candidate = results[i]
                const key = root._searchItemKey(candidate)
                if (key.length && !seen[key]) {
                    seen[key] = true
                    next.push({ key: key, item: candidate })
                }
            }
            root.selectedSearchItems = next
            root.exerciseSearchIndex = idx
            return
        }

        if (isCtrl) {
            searchCloseTimer.stop()
            root.exerciseSearchOpen = true
            const key = root._searchItemKey(item)
            const next = root.selectedSearchItems.slice()
            const pos = next.findIndex(entry => entry.key === key)
            if (pos >= 0) {
                next.splice(pos, 1)
                if (root.searchSelectionAnchor < 0)
                    root.searchSelectionAnchor = idx
            } else if (key.length > 0) {
                next.push({ key: key, item: item })
                root.searchSelectionAnchor = idx
            }
            root.selectedSearchItems = next
            root.exerciseSearchIndex = idx
            return
        }

        root.clearSearchSelection()
        root.searchSelectionAnchor = idx
        root.selectSearchExercise(item)
    }

    function _parseRestSecText(rawText: string, fallbackVal: int): int {
        const trimmed = String(rawText ?? "").trim()
        if (!trimmed.length)
            return Math.max(0, Math.min(600, Math.round(Number(fallbackVal))))
        const parsed = Number(trimmed)
        if (Number.isFinite(parsed) && parsed >= 0)
            return Math.max(0, Math.min(600, Math.round(parsed)))
        return Math.max(0, Math.min(600, Math.round(Number(fallbackVal))))
    }

    function _parseDecimalInput(rawText: string): real {
        const trimmed = String(rawText ?? "").trim()
        if (!trimmed.length)
            return 0
        const parsed = Number(trimmed.replace(",", "."))
        return (Number.isFinite(parsed) && parsed >= 0) ? parsed : 0
    }

    function _payloadFromSearchItem(item): var {
        const title = String(item?.title ?? "").trim()
        if (!title.length)
            return null
        const fallbackSets = Math.max(1, Math.min(30, Number(setsSpinField.text) || root.draftSets || 3))
        const fallbackReps = repsTextField.text.trim() || "10"
        const fallbackRest = root._parseRestSecText(restTextField.text, root.draftRestSec)
        const itemRestRaw = (item.restSec !== undefined && item.restSec !== null) ? Number(item.restSec) : -1
        const resolvedRest = (Number.isFinite(itemRestRaw) && itemRestRaw >= 0)
            ? Math.max(0, Math.min(600, Math.round(itemRestRaw)))
            : fallbackRest
        const payload = {
            name: title,
            category: String(item.category || root.draftCategory || "chest"),
            sets: Number(item.sets) > 0 ? Math.max(1, Math.min(30, Number(item.sets))) : fallbackSets,
            reps: String(item.reps || "").trim().length > 0 ? String(item.reps).trim() : fallbackReps,
            weight: Number(item.weight) > 0 ? Number(item.weight) : root._parseDecimalInput(weightTextField.text),
            weightUnit: (item.weightUnit === "lb" || item.weightUnit === "kg") ? item.weightUnit : root.preferredWeightUnit,
            durationSec: Number(item.durationSec) > 0 ? Math.round(Number(item.durationSec)) : 0,
            restSec: resolvedRest
        }
        if (root.draftSetStyle === "dropset")
            payload.setStyle = "dropset"
        if (String(item.relPath || "").length > 0)
            payload.nexusRelPath = String(item.relPath)
        if (item.equipment)
            payload.equipment = String(item.equipment)
        if (item.level)
            payload.level = String(item.level)
        if (item.force)
            payload.force = String(item.force)
        if (item.mechanic)
            payload.mechanic = String(item.mechanic)
        if (Array.isArray(item.primaryMuscles) && item.primaryMuscles.length > 0)
            payload.primaryMuscles = item.primaryMuscles
        if (Array.isArray(item.secondaryMuscles) && item.secondaryMuscles.length > 0)
            payload.secondaryMuscles = item.secondaryMuscles
        if (item.previewUrl)
            payload.previewUrl = String(item.previewUrl)
        if (item.animationUrl)
            payload.animationUrl = String(item.animationUrl)
        return payload
    }

    function addSelectedSearchExercises(): int {
        if (!root.backend || root.selectedSearchItems.length === 0)
            return 0
        const specs = []
        for (let i = 0; i < root.selectedSearchItems.length; i++) {
            const p = root._payloadFromSearchItem(root.selectedSearchItems[i]?.item)
            if (p)
                specs.push(p)
        }
        if (specs.length === 0)
            return 0
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.exerciseSearchIndex = -1
        const added = root.backend.addExercisesBatch(specs)
        root.resetExerciseDraft()
        return added
    }

    onDayPlanChanged: {
        if (root.exerciseDragActive)
            root.cancelExerciseDrag()
        const curDate = String(root.backend?.selectedDate ?? "")
        if (curDate !== root._selectionDate) {
            root._selectionDate = curDate
            root.clearExerciseSelection()
            root.expandedSetExerciseIds = ({})
            root.expandedAllChipsIds = ({})
        }
        if (root.inspectedExerciseId.length > 0) {
            const exists = (root.dayPlan?.exercises ?? []).some(ex => String(ex?.id ?? "") === root.inspectedExerciseId)
            if (!exists)
                root.inspectedExerciseId = ""
        }
        root._pruneSelectedExerciseIds()
        if (typeof scheduleStartField !== "undefined" && !scheduleStartField.activeFocus
                && scheduleStartField.text !== String(root.dayPlan?.scheduledStart ?? ""))
            scheduleStartField.text = String(root.dayPlan?.scheduledStart ?? "")
        if (typeof scheduleEndField !== "undefined" && !scheduleEndField.activeFocus
                && scheduleEndField.text !== String(root.dayPlan?.scheduledEnd ?? ""))
            scheduleEndField.text = String(root.dayPlan?.scheduledEnd ?? "")
        if (typeof sessionNoteField !== "undefined" && !sessionNoteField.activeFocus
                && sessionNoteField.text !== String(root.dayPlan?.sessionNote ?? ""))
            sessionNoteField.text = String(root.dayPlan?.sessionNote ?? "")
    }

    onActiveMuscleFilterChanged: {
        if (root.exerciseDragActive)
            root.cancelExerciseDrag()
        root.exerciseSelectionAnchor = -1
        root._pruneSelectedExerciseIds()
    }

    function inspectExercise(ex): void {
        if (!ex)
            return
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.inspectedExerciseId = String(ex.id ?? "")
        root.detailDemoPlaying = true
        if (root.backend && typeof root.backend.loadExerciseDetail === "function")
            root.backend.loadExerciseDetail(ex)
    }

    function syncBackendActive(): void {
        if ((!root.presentationActive || !root.visible) && root.exerciseDragActive)
            root.cancelExerciseDrag()
        if (!root.visible && root.exerciseSearchOpen) {
            searchCloseTimer.stop()
            searchDebounceTimer.stop()
            root.exerciseSearchOpen = false
            root.exerciseSearchIndex = -1
        }
        if (root.presentationActive && root.visible
                && HostServices.AlisIntergration
                && typeof HostServices.AlisIntergration.demandExercisesTracker === "function") {
            HostServices.AlisIntergration.demandExercisesTracker()
        }
        if (root.backend && root.backend.presentationActive !== (root.presentationActive && root.visible))
            root.backend.presentationActive = root.presentationActive && root.visible
    }

    onPresentationActiveChanged: root.syncBackendActive()
    onVisibleChanged: root.syncBackendActive()
    onBackendChanged: root.syncBackendActive()
    Component.onCompleted: root.syncBackendActive()

    function formatSecondsClock(sec: int): string {
        const total = Math.max(0, Math.floor(sec))
        const mm = String(Math.floor(total / 60)).padStart(2, "0")
        const ss = String(total % 60).padStart(2, "0")
        return mm + ":" + ss
    }

    function trimFileUrl(raw: string): string {
        const s = String(raw ?? "").trim()
        return s.startsWith("file://") ? decodeURIComponent(s.slice(7)) : s
    }

    function resetExerciseDraft(): void {
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.exerciseSearchIndex = -1
        root.clearSearchSelection()
        root.editingExerciseId = ""
        root._editOriginalName = ""
        root._editInitialSetStyle = "normal"
        root.draftSetStyle = "normal"
        root.draftNameQuery = ""
        root.debouncedSearchQuery = ""
        root.draftNexusRelPath = ""
        root.draftNexusMeta = null
        exerciseNameField.text = ""
        root.draftCategory = "chest"
        root.draftSets = root.backend?.preferences?.defaultSets ?? 3
        root.draftReps = "10"
        root.draftWeight = ""
        root.draftWeightUnit = ""
        root.draftDurationMin = ""
        root.draftDurationSec = 0
        root.draftRestSec = root.backend?.preferences?.defaultRestSeconds ?? 90
        setsSpinField.text = String(root.draftSets)
        repsTextField.text = root.draftReps
        weightTextField.text = ""
        restTextField.text = String(root.draftRestSec)
    }

    function selectSearchExercise(item): void {
        if (!item)
            return
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.exerciseSearchIndex = -1
        const title = String(item.title || "")
        exerciseNameField.text = title
        root.draftNameQuery = title
        root.debouncedSearchQuery = title
        root.draftCategory = String(item.category || root.draftCategory || "chest")
        root.draftNexusRelPath = String(item.relPath || "")
        root.draftNexusMeta = item
        if (Number(item.sets) > 0)
            root.draftSets = Number(item.sets)
        if (String(item.reps || "").length > 0)
            root.draftReps = String(item.reps)
        if (Number(item.weight) > 0)
            root.draftWeight = String(item.weight)
        root.draftWeightUnit = (item.weightUnit === "lb" || item.weightUnit === "kg") ? item.weightUnit : ""
        if (Number(item.durationSec) > 0) {
            root.draftDurationSec = Math.round(Number(item.durationSec))
            root.draftDurationMin = String(Math.round(root.draftDurationSec / 60))
        } else {
            root.draftDurationSec = 0
            root.draftDurationMin = ""
        }
        const itemRest = (item.restSec !== undefined && item.restSec !== null) ? Number(item.restSec) : -1
        if (Number.isFinite(itemRest) && itemRest >= 0)
            root.draftRestSec = Math.max(0, Math.min(600, Math.round(itemRest)))
        setsSpinField.text = String(root.draftSets)
        repsTextField.text = root.draftReps
        weightTextField.text = root.draftWeight
        restTextField.text = String(root.draftRestSec)
    }

    function beginEditExercise(ex): void {
        if (!ex)
            return
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.exerciseSearchIndex = -1
        root.editingExerciseId = String(ex.id ?? "")
        root._editOriginalName = String(ex.name ?? "").trim()
        exerciseNameField.text = String(ex.name ?? "")
        root.draftNameQuery = exerciseNameField.text
        root.debouncedSearchQuery = exerciseNameField.text
        root.draftNexusRelPath = String(ex.nexusRelPath ?? "")
        root.draftNexusMeta = null
        root.draftCategory = String(ex.category ?? "chest")
        root.draftSets = Number(ex.sets) || 3
        root.draftReps = String(ex.reps ?? "10")
        root.draftWeight = Number(ex.weight) > 0 ? String(ex.weight) : ""
        root.draftWeightUnit = (ex.weightUnit === "lb" || ex.weightUnit === "kg") ? ex.weightUnit : root.preferredWeightUnit
        root.draftDurationSec = Number(ex.durationSec) > 0 ? Math.round(Number(ex.durationSec)) : 0
        root.draftDurationMin = root.draftDurationSec > 0 ? String(Math.round(root.draftDurationSec / 60)) : ""
        const rawRest = (ex.restSec !== undefined && ex.restSec !== null) ? Number(ex.restSec) : NaN
        root.draftRestSec = (Number.isFinite(rawRest) && rawRest >= 0) ? Math.max(0, Math.min(600, Math.round(rawRest))) : 90
        const exStyle = (root.backend?.hasDropSet && root.backend.hasDropSet(ex)) ? "dropset" : "normal"
        root.draftSetStyle = exStyle
        root._editInitialSetStyle = exStyle
        setsSpinField.text = String(root.draftSets)
        repsTextField.text = root.draftReps
        weightTextField.text = root.draftWeight
        restTextField.text = String(root.draftRestSec)
        root._suppressFocusSearchOpen = true
        try {
            exerciseNameField.forceActiveFocus()
        } finally {
            root._suppressFocusSearchOpen = false
        }
    }

    function submitExerciseDraft(): void {
        if (!root.backend)
            return
        if (root.editingExerciseId.length === 0 && root.selectedSearchItems.length > 0) {
            root.addSelectedSearchExercises()
            return
        }
        const cleanName = exerciseNameField.text.trim()
        if (!cleanName.length)
            return
        searchCloseTimer.stop()
        searchDebounceTimer.stop()
        root.exerciseSearchOpen = false
        root.exerciseSearchIndex = -1
        const durMin = Number(root.draftDurationMin) || 0
        const resolvedDurationSec = root.draftDurationSec > 0
            ? root.draftDurationSec
            : (durMin > 0 ? Math.round(durMin * 60) : 0)
        const payload = {
            name: cleanName,
            category: root.draftCategory,
            sets: Math.max(1, Math.min(30, Number(setsSpinField.text) || root.draftSets || 3)),
            reps: repsTextField.text.trim() || "10",
            weight: root._parseDecimalInput(weightTextField.text),
            weightUnit: (root.draftWeightUnit === "lb" || root.draftWeightUnit === "kg") ? root.draftWeightUnit : root.preferredWeightUnit,
            durationSec: resolvedDurationSec,
            restSec: root._parseRestSecText(restTextField.text, root.draftRestSec)
        }
        if (root.editingExerciseId.length > 0) {
            const renamedWithoutLookup = !root.draftNexusMeta
                && root._editOriginalName.length > 0
                && cleanName.toLowerCase() !== root._editOriginalName.toLowerCase()
            payload.nexusRelPath = renamedWithoutLookup ? "" : root.draftNexusRelPath
            if (root.draftSetStyle !== root._editInitialSetStyle)
                payload.setStyle = root.draftSetStyle
        } else {
            if (root.draftNexusRelPath.length > 0)
                payload.nexusRelPath = root.draftNexusRelPath
            if (root.draftSetStyle === "dropset")
                payload.setStyle = "dropset"
        }
        if (root.draftNexusMeta) {
            if (root.draftNexusMeta.equipment)
                payload.equipment = String(root.draftNexusMeta.equipment)
            if (root.draftNexusMeta.level)
                payload.level = String(root.draftNexusMeta.level)
            if (root.draftNexusMeta.force)
                payload.force = String(root.draftNexusMeta.force)
            if (root.draftNexusMeta.mechanic)
                payload.mechanic = String(root.draftNexusMeta.mechanic)
            if (Array.isArray(root.draftNexusMeta.primaryMuscles) && root.draftNexusMeta.primaryMuscles.length > 0)
                payload.primaryMuscles = root.draftNexusMeta.primaryMuscles
            if (Array.isArray(root.draftNexusMeta.secondaryMuscles) && root.draftNexusMeta.secondaryMuscles.length > 0)
                payload.secondaryMuscles = root.draftNexusMeta.secondaryMuscles
            if (root.draftNexusMeta.previewUrl)
                payload.previewUrl = String(root.draftNexusMeta.previewUrl)
            if (root.draftNexusMeta.animationUrl)
                payload.animationUrl = String(root.draftNexusMeta.animationUrl)
        }
        if (root.editingExerciseId.length > 0)
            root.backend.updateExercise(root.editingExerciseId, payload)
        else
            root.backend.addExercise(payload)
        root.resetExerciseDraft()
    }

    function _parseOptMetricField(rawText: string, label: string): var {
        const s = String(rawText ?? "").trim()
        if (!s.length)
            return { ok: true, value: 0 }
        const n = Number(s.replace(",", "."))
        if (!Number.isFinite(n) || n < 0)
            return { ok: false, error: Translation.tr("%1 must be a valid positive number").arg(label) }
        return { ok: true, value: n }
    }

    function submitBodyCheckin(): void {
        if (!root.backend)
            return
        const chosenPath = root.stagedPhotoPath.trim() || root.trimFileUrl(bodyPhotoPathField.text)
        const wParsed = root._parseOptMetricField(bodyWeightField.text, Translation.tr("Weight"))
        if (!wParsed.ok) {
            root.backend.errorMessage = wParsed.error
            return
        }
        const bfParsed = root._parseOptMetricField(bodyFatField.text, Translation.tr("Body fat"))
        if (!bfParsed.ok) {
            root.backend.errorMessage = bfParsed.error
            return
        }
        const fieldSpecs = [
            { key: "waistCm", field: bodyWaistField, label: Translation.tr("Waist") },
            { key: "neckCm", field: bodyNeckField, label: Translation.tr("Neck") },
            { key: "hipCm", field: bodyHipField, label: Translation.tr("Hip") },
            { key: "chestCm", field: bodyChestField, label: Translation.tr("Chest") },
            { key: "shouldersCm", field: bodyShouldersField, label: Translation.tr("Shoulders") },
            { key: "armCm", field: bodyArmField, label: Translation.tr("Arm") },
            { key: "thighCm", field: bodyThighField, label: Translation.tr("Thigh") },
            { key: "calfCm", field: bodyCalfField, label: Translation.tr("Calf") }
        ]
        const extraCirc = ({})
        for (let i = 0; i < fieldSpecs.length; i++) {
            const p = root._parseOptMetricField(fieldSpecs[i].field.text, fieldSpecs[i].label)
            if (!p.ok) {
                root.backend.errorMessage = p.error
                return
            }
            extraCirc[fieldSpecs[i].key] = p.value
        }
        const weightKgVal = root.displayInputToKg(wParsed.value)
        const bfVal = bfParsed.value
        const noteVal = bodyNoteField.text.trim()
        if (root.editingCheckinId.length > 0) {
            if (root.backend.updateBodyCheckin(root.editingCheckinId, Object.assign({}, extraCirc, {
                weightKg: weightKgVal,
                bodyFatPct: bfVal,
                note: noteVal
            }))) {
                root.cancelEditBodyCheckin()
                root.bodyComposerOpen = false
            }
            return
        }
        if (root.backend.addBodyCheckin(chosenPath, weightKgVal, bfVal, noteVal, root.backend.selectedDate, extraCirc)) {
            root.stagedPhotoPath = ""
            bodyPhotoPathField.text = ""
            root.showPhotoPathInput = false
            root.cancelEditBodyCheckin()
            root.bodyComposerOpen = false
        }
    }

    function focusPrimarySurface(): void {
        root.forceActiveFocus()
    }

    function handleEscape(): bool {
        if (root.exerciseDragActive) {
            root.cancelExerciseDrag()
            return true
        }
        if (root.expandedDemoMeta !== null) {
            root.expandedDemoMeta = null
            return true
        }
        if (root.previewCheckin !== null) {
            root.previewCheckin = null
            return true
        }
        if (root.exerciseSearchOpen) {
            if (root.selectedSearchItems.length > 0) {
                root.clearSearchSelection()
                return true
            }
            searchCloseTimer.stop()
            searchDebounceTimer.stop()
            root.exerciseSearchOpen = false
            root.exerciseSearchIndex = -1
            return true
        }
        if (root.selectedExerciseIds.length > 0) {
            root.clearExerciseSelection()
            return true
        }
        if (root.inspectedExerciseId.length > 0) {
            root.inspectedExerciseId = ""
            return true
        }
        if (root.editingExerciseId.length > 0) {
            root.resetExerciseDraft()
            return true
        }
        if (root.editingCheckinId.length > 0) {
            root.cancelEditBodyCheckin()
            return true
        }
        if (root.confirmDeleteCheckinId.length > 0) {
            root.confirmDeleteCheckinId = ""
            return true
        }
        if (root.showSaveTemplateBar) {
            root.showSaveTemplateBar = false
            return true
        }
        if (root.showPhotoPathInput) {
            root.showPhotoPathInput = false
            return true
        }
        if (body3dMetricsPanelLoader.item?.profileEditorOpen === true) {
            if (typeof body3dMetricsPanelLoader.item.cancelProfileEditor === "function")
                body3dMetricsPanelLoader.item.cancelProfileEditor()
            else
                body3dMetricsPanelLoader.item.profileEditorOpen = false
            return true
        }
        if (root.bodyComposerOpen) {
            root.bodyComposerOpen = false
            return true
        }
        return false
    }

    Timer {
        id: dragAutoScrollTimer
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            if (!root.exerciseDragActive || checklistView.contentHeight <= checklistView.height)
                return
            const edgeZone = 34
            const originY = checklistView.originY
            const maxY = originY + Math.max(0, checklistView.contentHeight - checklistView.height)
            if (root.dragPointerY < edgeZone && checklistView.contentY > originY) {
                const step = Math.max(2, ((edgeZone - root.dragPointerY) / edgeZone) * 10)
                checklistView.contentY = Math.max(originY, checklistView.contentY - step)
                root.dragTargetSlot = root.computeDropSlotForY(root.dragPointerY)
            } else if (root.dragPointerY > checklistView.height - edgeZone && checklistView.contentY < maxY) {
                const dist = root.dragPointerY - (checklistView.height - edgeZone)
                const step = Math.max(2, (dist / edgeZone) * 10)
                checklistView.contentY = Math.min(maxY, checklistView.contentY + step)
                root.dragTargetSlot = root.computeDropSlotForY(root.dragPointerY)
            }
        }
    }

    Timer {
        id: searchCloseTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.searchDropdownHovered && !exerciseNameField.activeFocus && root.selectedSearchItems.length === 0) {
                searchDebounceTimer.stop()
                root.exerciseSearchOpen = false
                root.exerciseSearchIndex = -1
            }
        }
    }

    Timer {
        id: searchDebounceTimer
        interval: 110
        repeat: false
        onTriggered: {
            if (root.debouncedSearchQuery !== root.draftNameQuery)
                root.debouncedSearchQuery = root.draftNameQuery
        }
    }

    Keys.onEscapePressed: event => {
        event.accepted = root.handleEscape()
    }

    Keys.onPressed: event => {
        const focusItem = root.Window.activeFocusItem || Qt.application.focusObject
        const focusStr = focusItem ? String(focusItem) : ""
        const isTextInput = Boolean(focusItem) && (
            typeof focusItem.cursorPosition === "number"
            || focusStr.indexOf("TextInput") !== -1
            || focusStr.indexOf("TextEdit") !== -1
            || focusStr.indexOf("TextField") !== -1
        )
        if (!isTextInput && (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Z) {
            if (root.backend?.canUndo && root.backend.undoLastAction()) {
                event.accepted = true
                return
            }
        }
        if (!isTextInput && (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
            if (root.filteredDayExercises.length > 0) {
                root.selectAllFilteredExercises()
                event.accepted = true
                return
            }
        }
        if (!isTextInput && (event.modifiers & Qt.ShiftModifier)
                && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
                && root.filteredDayExercises.length > 0) {
            const list = root.filteredDayExercises
            const delta = event.key === Qt.Key_Down ? 1 : -1
            let cur = root.exerciseSelectionAnchor
            if (cur < 0 || cur >= list.length)
                cur = list.findIndex(item => String(item?.id ?? "") === root.inspectedExerciseId)
            if (root.selectedExerciseIds.length > 0) {
                const lastId = root.selectedExerciseIds[root.selectedExerciseIds.length - 1]
                const lastIdx = list.findIndex(item => String(item?.id ?? "") === lastId)
                if (lastIdx >= 0)
                    cur = lastIdx
            }
            if (cur < 0)
                cur = delta > 0 ? -1 : list.length
            const nextIdx = Math.max(0, Math.min(list.length - 1, cur + delta))
            if (root.exerciseSelectionAnchor < 0 || root.exerciseSelectionAnchor >= list.length)
                root.exerciseSelectionAnchor = Math.max(0, Math.min(list.length - 1, cur < 0 ? 0 : cur))
            root.handleChecklistItemClick(list[nextIdx], nextIdx, Qt.ShiftModifier)
            event.accepted = true
            return
        }
        if (!isTextInput && (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_L
                && root.selectedExerciseIds.length >= 2) {
            root.toggleSelectedExercisesSuperset()
            event.accepted = true
            return
        }
        if (!isTextInput && event.key === Qt.Key_Delete && root.selectedExerciseIds.length > 0) {
            root.deleteSelectedExercises()
            event.accepted = true
            return
        }
    }

    component TrackerTextField: TextField {
        id: tf
        property string leadingIcon: ""
        property string unitSuffix: ""
        selectByMouse: true
        verticalAlignment: TextInput.AlignVCenter
        leftPadding: tf.leadingIcon.length > 0 ? 30 : 10
        rightPadding: tf.unitSuffix.length > 0 ? (unitLbl.implicitWidth + 18) : 10
        topPadding: 4
        bottomPadding: 4
        color: root.colText
        placeholderTextColor: ColorUtils.transparentize(root.colSubtext, 0.28)
        selectionColor: Qt.alpha(root.colAccentFill, 0.35)
        selectedTextColor: root.colText
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        background: Rectangle {
            radius: Math.min(10, Math.max(7, Math.round(tf.height * 0.32)))
            color: tf.activeFocus
                ? ColorUtils.mix(root.colInputBg, root.colAccentFill, 0.90)
                : (tf.hovered ? ColorUtils.mix(root.colInputBg, root.colCardHover, 0.45) : root.colInputBg)
            border.width: tf.activeFocus ? 1.5 : 1
            border.color: tf.activeFocus
                ? root.colAccent
                : ColorUtils.transparentize(root.colInputBorder, 0.42)

            Behavior on color {
                enabled: Appearance.animationsEnabled
                ColorAnimation { duration: 120 }
            }
            Behavior on border.color {
                enabled: Appearance.animationsEnabled
                ColorAnimation { duration: 120 }
            }

            MaterialSymbol {
                visible: tf.leadingIcon.length > 0
                anchors.left: parent.left
                anchors.leftMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                text: tf.leadingIcon
                iconSize: 15
                color: tf.activeFocus ? root.colAccent : root.colSubtext
            }

            Rectangle {
                visible: tf.unitSuffix.length > 0
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Math.min(18, Math.max(14, tf.height - 8))
                implicitWidth: unitLbl.implicitWidth + 8
                radius: 5
                color: ColorUtils.tonalStep(root.colInputBg, -root.tonalDir * 0.018, 1.03)

                StyledText {
                    id: unitLbl
                    anchors.centerIn: parent
                    text: tf.unitSuffix
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    color: root.colSubtext
                }
            }
        }
    }

    component PillButton: ExComp.ExercisesPillButton { hostRoot: root }

    FileDialog {
        id: bodyPhotoDialog
        objectName: "exercisesBodyPhotoFileDialog"
        title: Translation.tr("Select progress photo")
        fileMode: FileDialog.OpenFile
        options: FileDialog.ReadOnly | FileDialog.DontResolveSymlinks
        nameFilters: [
            Translation.tr("Images") + " (*.png *.jpg *.jpeg *.webp *.bmp *.avif *.gif)"
        ]
        onAccepted: {
            root.stagedPhotoPath = root.trimFileUrl(String(selectedFile))
            root.bodyComposerOpen = true
        }
    }

    ColumnLayout {
        id: mainTrackerLayout
        objectName: "exercisesMainTrackerLayout"
        anchors.fill: parent
        visible: root.expandedDemoMeta === null
        spacing: 10

        // ── 1. Top Date, Week Strip, Rest Timer & Cross-Surface Bridges ──
        Rectangle {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: topHeaderFlow.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCard
            border.width: 0

            ColumnLayout {
                id: topHeaderFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 8

                    Row {
                        spacing: 4
                        Layout.alignment: Qt.AlignVCenter

                        PillButton {
                            objectName: "exercisesPrevDayButton"
                            iconName: "chevron_left"
                            onClicked: root.backend?.stepDate(-1)
                            StyledToolTip { text: Translation.tr("Previous day") }
                        }

                        PillButton {
                            objectName: "exercisesTodayButton"
                            iconName: "today"
                            label: {
                                const sel = String(root.backend?.selectedDate ?? "")
                                const isToday = sel === String(root.backend?.todayStr ?? "")
                                if (root.width < 680)
                                    return isToday ? Translation.tr("Today") : (sel.length >= 10 ? sel.slice(5) : Translation.tr("Today"))
                                return isToday
                                    ? (Translation.tr("Today") + " · " + sel)
                                    : (sel || Translation.tr("Today"))
                            }
                            toggled: (root.backend?.selectedDate ?? "") === (root.backend?.todayStr ?? "")
                            onClicked: root.backend?.jumpToToday()
                        }

                        PillButton {
                            objectName: "exercisesNextDayButton"
                            iconName: "chevron_right"
                            onClicked: root.backend?.stepDate(1)
                            StyledToolTip { text: Translation.tr("Next day") }
                        }
                    }

                    // 7-day interactive mini strip
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        visible: root.width >= 940
                        spacing: 4

                        Repeater {
                            model: root.backend?.weekStripDays ?? []
                            delegate: RippleButton {
                                id: dayChip
                                required property var modelData
                                objectName: "exercisesWeekDay_" + modelData.date
                                implicitWidth: 46
                                implicitHeight: 32
                                buttonRadius: 10
                                toggled: modelData.isSelected
                                colBackground: modelData.isSelected
                                    ? root.colAccentFill
                                    : modelData.isToday
                                        ? root.colBannerBg
                                        : root.colCardElevated
                                colBackgroundHover: root.colCardHover
                                colBackgroundToggled: root.colAccentFill
                                colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                onClicked: root.backend?.selectDate(modelData.date)
                                contentItem: Item {
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: dayChip.modelData.shortLabel
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: dayChip.modelData.isSelected ? Font.Bold : Font.Medium
                                            color: dayChip.modelData.isSelected ? root.colOnAccent : root.colText
                                        }
                                        MaterialSymbol {
                                            visible: dayChip.modelData.allDone
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "check_circle"
                                            iconSize: 12
                                            color: dayChip.modelData.isSelected ? root.colOnAccent : root.colAccent
                                        }
                                        Rectangle {
                                            visible: dayChip.modelData.hasAny && !dayChip.modelData.allDone
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 5
                                            height: 5
                                            radius: 2.5
                                            color: dayChip.modelData.isSelected ? root.colOnAccent : root.colAccent
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                    }

                    // Rest Timer pill (synced with Timer Edgebar / TimerService)
                    Rectangle {
                        objectName: "exercisesRestTimerPill"
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 32
                        implicitWidth: restRow.implicitWidth + 14
                        radius: 16
                        color: (root.backend?.restRunning ?? false)
                            ? root.colBannerBg
                            : root.colCardElevated
                        border.width: (root.backend?.restRunning ?? false) ? 1 : 0
                        border.color: (root.backend?.restRunning ?? false) ? root.colAccent : "transparent"

                        Row {
                            id: restRow
                            anchors.centerIn: parent
                            spacing: 5

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "timer"
                                iconSize: 16
                                color: root.colAccent
                            }

                            RippleButton {
                                objectName: "exercisesRestMinus15Button"
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 11
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                onClicked: root.backend?.adjustRestTimer(-15)
                                contentItem: StyledText {
                                    anchors.centerIn: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "-15"
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: root.colSubtext
                                }
                                StyledToolTip { text: Translation.tr("Subtract 15s from rest timer") }
                            }

                            StyledText {
                                objectName: "exercisesRestTimerText"
                                anchors.verticalCenter: parent.verticalCenter
                                text: (root.backend?.restRemainingSec ?? 0) > 0
                                    ? root.formatSecondsClock(root.backend.restRemainingSec)
                                    : ((root.width < 680 ? "" : (Translation.tr("Rest") + " ")) + root.formatSecondsClock(root.backend?.restTotalSec ?? 90))
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.colText
                            }

                            RippleButton {
                                objectName: "exercisesRestPlus15Button"
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 11
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                onClicked: root.backend?.adjustRestTimer(15)
                                contentItem: StyledText {
                                    anchors.centerIn: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "+15"
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: root.colAccent
                                }
                                StyledToolTip { text: Translation.tr("Add 15s to rest timer") }
                            }

                            RippleButton {
                                objectName: "exercisesRestToggleButton"
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 11
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                onClicked: root.backend?.toggleRestTimer()
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: (root.backend?.restRunning ?? false) ? "pause" : "play_arrow"
                                        iconSize: 15
                                        color: root.colAccent
                                    }
                                }
                                StyledToolTip { text: (root.backend?.restRunning ?? false) ? Translation.tr("Pause rest timer") : Translation.tr("Start rest timer") }
                            }

                            RippleButton {
                                objectName: "exercisesRestStopButton"
                                visible: (root.backend?.restRemainingSec ?? 0) > 0
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 11
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                onClicked: root.backend?.stopRestTimer()
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "replay"
                                        iconSize: 14
                                        color: root.colSubtext
                                    }
                                }
                                StyledToolTip { text: Translation.tr("Reset rest timer") }
                            }
                        }

                        StyledToolTip {
                            text: (root.backend?.restExerciseName ?? "").length > 0
                                ? (Translation.tr("Synced with Timer Edgebar") + " · " + root.backend.restExerciseName)
                                : Translation.tr("Synced with Timer Edgebar")
                        }
                    }

                    PillButton {
                        objectName: "exercisesUndoButton"
                        iconName: "undo"
                        enabled: root.backend?.canUndo ?? false
                        opacity: enabled ? 1.0 : 0.45
                        onClicked: root.backend?.undoLastAction()
                        StyledToolTip { text: Translation.tr("Undo last action (Ctrl+Z)") }
                    }

                    PillButton {
                        objectName: "exercisesCopyLastSessionButton"
                        iconName: "content_copy"
                        label: root.width >= 1020 ? Translation.tr("Copy Last") : ""
                        onClicked: root.backend?.copyLastSession(root.backend?.selectedDate ?? "")
                        StyledToolTip { text: Translation.tr("Copy exercises from last matching session") }
                    }

                    PillButton {
                        objectName: "exercisesLogToJournalButton"
                        visible: Boolean(HostServices.AlisIntergration?.nexusEnabled)
                        iconName: "edit_note"
                        label: root.width >= 1060 ? Translation.tr("Log Journal") : ""
                        onClicked: root.backend?.logWorkoutToTodayJournal()
                        StyledToolTip { text: Translation.tr("Log today's workout summary into Alis Nexus daily journal") }
                    }

                    PillButton {
                        objectName: "exercisesOpenSettingsButton"
                        iconName: "tune"
                        onClicked: {
                            GlobalStates.dashboardOpen = false
                            GlobalStates.openSettingsSection(38, "exercises_tracker")
                        }
                        StyledToolTip { text: Translation.tr("Exercises Tracker settings") }
                    }
                }

                // Routine template chips + KPI summary bar
                GridLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    columns: root.width >= 720 ? 2 : 1
                    columnSpacing: 8
                    rowSpacing: 5

                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 5

                        Repeater {
                            model: root.backend?.routineOptions ?? []
                            delegate: Row {
                                id: routineWrap
                                required property var modelData
                                spacing: 3

                                RippleButton {
                                    id: routineChip
                                    objectName: "exercisesRoutine_" + routineWrap.modelData.id
                                    implicitHeight: 28
                                    implicitWidth: routineChipRow.implicitWidth + 16
                                    buttonRadius: 14
                                    toggled: root.dayPlan.routine === routineWrap.modelData.id || (routineWrap.modelData.custom === true && root.dayPlan.title === routineWrap.modelData.label)
                                    colBackground: toggled ? root.colAccentFill : root.colCardElevated
                                    colBackgroundHover: root.colCardHover
                                    colBackgroundToggled: root.colAccentFill
                                    colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                    onClicked: root.backend?.applyTemplate(routineWrap.modelData.id, false)
                                    contentItem: Item {
                                        Row {
                                            id: routineChipRow
                                            anchors.centerIn: parent
                                            spacing: 4
                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: routineWrap.modelData.icon
                                                iconSize: 14
                                                color: routineChip.toggled ? root.colOnAccent : root.colSubtext
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: routineWrap.modelData.custom ? routineWrap.modelData.label : Translation.tr(routineWrap.modelData.label)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: routineChip.toggled ? Font.DemiBold : Font.Normal
                                                color: routineChip.toggled ? root.colOnAccent : root.colText
                                            }
                                        }
                                    }
                                }

                                RippleButton {
                                    objectName: "exercisesDeleteTemplate_" + routineWrap.modelData.id
                                    visible: Boolean(routineWrap.modelData.custom)
                                    implicitHeight: 28
                                    implicitWidth: 24
                                    buttonRadius: 12
                                    colBackground: root.colCardElevated
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.deleteCustomTemplate(routineWrap.modelData.id)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "close"
                                        iconSize: 13
                                        color: root.colSubtext
                                    }
                                    StyledToolTip { text: Translation.tr("Delete custom template") }
                                }
                            }
                        }

                        PillButton {
                            objectName: "exercisesSaveTemplateButton"
                            iconName: root.showSaveTemplateBar ? "close" : "bookmark_add"
                            label: Translation.tr("Save Template")
                            toggled: root.showSaveTemplateBar
                            onClicked: root.showSaveTemplateBar = !root.showSaveTemplateBar
                        }
                    }

                    StyledText {
                        objectName: "exercisesSummaryStatsText"
                        Layout.alignment: root.width >= 720 ? Qt.AlignVCenter : Qt.AlignLeft
                        Layout.fillWidth: root.width < 720
                        Layout.minimumWidth: 0
                        wrapMode: root.width < 720 ? Text.WordWrap : Text.NoWrap
                        text: root.dayPlan.completedExercises + "/" + root.dayPlan.totalExercises + " " + Translation.tr("done")
                            + " · " + root.formatWeightDisplay(root.dayPlan.volumeKg, 0)
                            + " · " + root.summary.currentStreakDays + "d " + Translation.tr("streak")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Medium
                        color: root.colSubtext
                    }
                }

                RowLayout {
                    visible: root.showSaveTemplateBar
                    Layout.fillWidth: true
                    spacing: 6

                    TrackerTextField {
                        id: templateNameField
                        objectName: "exercisesTemplateNameField"
                        Layout.fillWidth: true
                        implicitHeight: 30
                        placeholderText: Translation.tr("Template name (e.g. Upper Hypertrophy)…")
                        onAccepted: {
                            if (root.backend?.saveCurrentDayAsTemplate(text)) {
                                text = ""
                                root.showSaveTemplateBar = false
                            }
                        }
                    }

                    PillButton {
                        objectName: "exercisesSaveTemplateConfirmButton"
                        iconName: "check"
                        label: Translation.tr("Save")
                        toggled: root.showSaveTemplateBar
                        onClicked: {
                            if (root.backend?.saveCurrentDayAsTemplate(templateNameField.text)) {
                                templateNameField.text = ""
                                root.showSaveTemplateBar = false
                            }
                        }
                    }
                }

                // Status / error feedback banner
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    visible: (root.backend?.errorMessage?.length ?? 0) > 0 || (root.backend?.statusMessage?.length ?? 0) > 0
                    spacing: 6

                    MaterialSymbol {
                        text: (root.backend?.errorMessage?.length ?? 0) > 0 ? "error" : "check_circle"
                        iconSize: 15
                        color: (root.backend?.errorMessage?.length ?? 0) > 0 ? root.colErrorText : root.colAccent
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        text: (root.backend?.errorMessage?.length ?? 0) > 0
                            ? root.backend.errorMessage
                            : (root.backend?.statusMessage ?? "")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: (root.backend?.errorMessage?.length ?? 0) > 0 ? root.colErrorText : root.colSubtext
                    }
                }
            }
        }

        // ── 2. Main Split Workspace: Left = Daily Exercises Checklist, Right = Body Tracker ──
        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            columns: root.width >= 880 ? 2 : 1
            columnSpacing: 10
            rowSpacing: 10

            // ══════ LEFT COLUMN: TODAY'S WORKOUT & CHECKLIST ══════
            Rectangle {
                objectName: "exercisesWorkoutCard"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: root.width >= 880 ? Math.round(root.width * 0.54) : root.width
                radius: Appearance.rounding.small
                color: root.colCard
                border.width: 0
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    // Workout Title + Progress Bar + Schedule Slot
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 8

                        MaterialSymbol {
                            text: "fitness_center"
                            iconSize: 20
                            color: root.colAccent
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.dayPlan.title
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 5
                                radius: 2.5
                                color: root.colTrackBg

                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1, root.dayPlan.completionPct / 100))
                                    height: parent.height
                                    radius: parent.radius
                                    color: root.colAccent
                                    Behavior on width {
                                        enabled: Appearance.animationsEnabled
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }

                    // Quick Add / Edit Exercise Composer (with Nexus search)
                    Rectangle {
                        objectName: "exercisesComposerCard"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: composerCol.implicitHeight + 16
                        radius: Appearance.rounding.small
                        color: root.colCardElevated
                        border.width: 0

                        ColumnLayout {
                            id: composerCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            GridLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                columns: composerCol.width >= 620 ? 2 : 1
                                columnSpacing: 6
                                rowSpacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: composerCol.width >= 620 ? 180 : 0
                                    spacing: 6

                                    TrackerTextField {
                                        id: exerciseNameField
                                        objectName: "exerciseNameField"
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.preferredHeight: 34
                                        leadingIcon: "search"
                                        placeholderText: Translation.tr("Search Nexus exercises or type new…")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        onActiveFocusChanged: {
                                            if (activeFocus) {
                                                if (root._suppressFocusSearchOpen)
                                                    return
                                                searchCloseTimer.stop()
                                                searchDebounceTimer.stop()
                                                root.draftNameQuery = text
                                                root.debouncedSearchQuery = text
                                                root.exerciseSearchOpen = true
                                            } else {
                                                searchCloseTimer.restart()
                                            }
                                        }
                                        onTextEdited: {
                                            searchCloseTimer.stop()
                                            root.draftNameQuery = text
                                            if (!root.exerciseSearchOpen) {
                                                root.debouncedSearchQuery = text
                                                root.exerciseSearchOpen = true
                                            } else {
                                                searchDebounceTimer.restart()
                                            }
                                            root.exerciseSearchIndex = -1
                                            root.searchSelectionAnchor = -1
                                            if (root.draftNexusMeta && text.trim() !== String(root.draftNexusMeta.title || "")) {
                                                root.draftNexusRelPath = ""
                                                root.draftNexusMeta = null
                                            } else if (root.editingExerciseId.length > 0 && root.draftNexusRelPath.length > 0
                                                    && text.trim().toLowerCase() !== root._editOriginalName.toLowerCase()) {
                                                root.draftNexusRelPath = ""
                                            }
                                        }
                                        onTextChanged: {
                                            if (root.draftNameQuery !== text) {
                                                root.draftNameQuery = text
                                                if (root.exerciseSearchOpen)
                                                    searchDebounceTimer.restart()
                                            }
                                        }
                                        Keys.onDownPressed: event => {
                                            if (searchDebounceTimer.running) {
                                                searchDebounceTimer.stop()
                                                root.debouncedSearchQuery = root.draftNameQuery
                                            }
                                            const count = root.exerciseSearchResults.length
                                            if (count > 0) {
                                                root.exerciseSearchOpen = true
                                                const nextIdx = (root.exerciseSearchIndex + 1) % count
                                                if (event.modifiers & Qt.ShiftModifier)
                                                    root.handleSearchResultClick(root.exerciseSearchResults[nextIdx], nextIdx, Qt.ShiftModifier)
                                                else
                                                    root.exerciseSearchIndex = nextIdx
                                                event.accepted = true
                                            }
                                        }
                                        Keys.onUpPressed: event => {
                                            if (searchDebounceTimer.running) {
                                                searchDebounceTimer.stop()
                                                root.debouncedSearchQuery = root.draftNameQuery
                                            }
                                            const count = root.exerciseSearchResults.length
                                            if (count > 0) {
                                                root.exerciseSearchOpen = true
                                                const nextIdx = root.exerciseSearchIndex <= 0 ? (count - 1) : (root.exerciseSearchIndex - 1)
                                                if (event.modifiers & Qt.ShiftModifier)
                                                    root.handleSearchResultClick(root.exerciseSearchResults[nextIdx], nextIdx, Qt.ShiftModifier)
                                                else
                                                    root.exerciseSearchIndex = nextIdx
                                                event.accepted = true
                                            }
                                        }
                                        Keys.onReturnPressed: event => {
                                            if (root.selectedSearchItems.length > 0) {
                                                root.addSelectedSearchExercises()
                                                event.accepted = true
                                            } else if (root.exerciseSearchOpen && root.exerciseSearchIndex >= 0
                                                    && root.exerciseSearchIndex < root.exerciseSearchResults.length) {
                                                root.selectSearchExercise(root.exerciseSearchResults[root.exerciseSearchIndex])
                                                event.accepted = true
                                            } else {
                                                root.submitExerciseDraft()
                                                event.accepted = true
                                            }
                                        }
                                        Keys.onEnterPressed: event => {
                                            if (root.selectedSearchItems.length > 0) {
                                                root.addSelectedSearchExercises()
                                                event.accepted = true
                                            } else if (root.exerciseSearchOpen && root.exerciseSearchIndex >= 0
                                                    && root.exerciseSearchIndex < root.exerciseSearchResults.length) {
                                                root.selectSearchExercise(root.exerciseSearchResults[root.exerciseSearchIndex])
                                                event.accepted = true
                                            } else {
                                                root.submitExerciseDraft()
                                                event.accepted = true
                                            }
                                        }
                                    }

                                    PillButton {
                                        id: exerciseSearchToggleBtn
                                        objectName: "exerciseSearchToggleButton"
                                        iconName: root.exerciseSearchOpen ? "expand_less" : "search"
                                        toggled: root.exerciseSearchOpen
                                        onClicked: {
                                            searchCloseTimer.stop()
                                            searchDebounceTimer.stop()
                                            if (!root.exerciseSearchOpen) {
                                                root.draftNameQuery = exerciseNameField.text
                                                root.debouncedSearchQuery = exerciseNameField.text
                                                root.exerciseSearchOpen = true
                                                exerciseNameField.forceActiveFocus()
                                            } else {
                                                root.exerciseSearchOpen = false
                                            }
                                        }
                                        StyledToolTip { text: Translation.tr("Search existing exercises") }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: composerCol.width < 620
                                    Layout.minimumWidth: 0
                                    spacing: 6

                                    TrackerTextField {
                                        id: setsSpinField
                                        objectName: "exerciseSetsField"
                                        Layout.preferredWidth: 50
                                        Layout.minimumWidth: 42
                                        Layout.preferredHeight: 34
                                        placeholderText: Translation.tr("Sets")
                                        text: String(root.draftSets)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        onAccepted: root.submitExerciseDraft()
                                    }

                                    StyledText {
                                        text: "×"
                                        color: root.colSubtext
                                        font.pixelSize: Appearance.font.pixelSize.small
                                    }

                                    TrackerTextField {
                                        id: repsTextField
                                        objectName: "exerciseRepsField"
                                        Layout.preferredWidth: 54
                                        Layout.minimumWidth: 44
                                        Layout.preferredHeight: 34
                                        placeholderText: Translation.tr("Reps")
                                        text: root.draftReps
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        onAccepted: root.submitExerciseDraft()
                                    }

                                    TrackerTextField {
                                        id: weightTextField
                                        objectName: "exerciseWeightField"
                                        Layout.preferredWidth: 62
                                        Layout.minimumWidth: 48
                                        Layout.preferredHeight: 34
                                        placeholderText: (root.draftWeightUnit === "lb" || root.draftWeightUnit === "kg")
                                            ? root.draftWeightUnit
                                            : root.preferredWeightUnit
                                        text: root.draftWeight
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        onAccepted: root.submitExerciseDraft()
                                    }

                                    TrackerTextField {
                                        id: restTextField
                                        objectName: "exerciseRestField"
                                        visible: root.width >= 720 && composerCol.width >= 390
                                        Layout.preferredWidth: 54
                                        Layout.minimumWidth: 44
                                        Layout.preferredHeight: 34
                                        placeholderText: "90s"
                                        text: String(root.draftRestSec)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        onAccepted: root.submitExerciseDraft()
                                    }

                                    Item {
                                        visible: composerCol.width < 620
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                    }

                                    PillButton {
                                        objectName: "exerciseSubmitButton"
                                        accentFill: true
                                        iconName: root.editingExerciseId.length > 0 ? "check" : "add"
                                        label: root.editingExerciseId.length > 0
                                            ? Translation.tr("Save")
                                            : (root.selectedSearchItems.length > 0
                                                ? Translation.tr("Add %1").arg(root.selectedSearchItems.length)
                                                : Translation.tr("Add"))
                                        onClicked: root.submitExerciseDraft()
                                    }

                                    PillButton {
                                        visible: root.editingExerciseId.length > 0
                                        iconName: "close"
                                        onClicked: root.resetExerciseDraft()
                                        StyledToolTip { text: Translation.tr("Cancel editing") }
                                    }
                                }
                            }

                            // Search autocomplete dropdown (Nexus library + recent history + presets; supports Ctrl/Shift multi-select)
                            Rectangle {
                                id: exerciseSearchDropdown
                                objectName: "exerciseSearchDropdown"
                                visible: root.exerciseSearchOpen && root.exerciseSearchResults.length > 0
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: Math.min(228, Math.max(44, Math.min(180, searchResultsList.contentHeight + 8) + (searchMultiFooter.visible ? (searchMultiFooter.implicitHeight + 6) : 0)))
                                radius: Appearance.rounding.small
                                color: root.colCard
                                border.width: 1
                                border.color: root.colInputBorder
                                clip: true

                                HoverHandler {
                                    onHoveredChanged: root.searchDropdownHovered = hovered
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    spacing: 4

                                    ListView {
                                        id: searchResultsList
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.minimumWidth: 0
                                        spacing: 3
                                        clip: true
                                        cacheBuffer: 44
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: root.exerciseSearchResults

                                        delegate: RippleButton {
                                            id: searchItemBtn
                                            required property var modelData
                                            required property int index
                                            objectName: "exerciseSearchResult_" + index
                                            focusPolicy: Qt.NoFocus
                                            property int _pressModifiers: Qt.NoModifier
                                            readonly property bool isMultiSelected: {
                                                void root.selectedSearchItems
                                                return root.isSearchItemSelected(searchItemBtn.modelData)
                                            }
                                            width: searchResultsList.width
                                            implicitHeight: 40
                                            buttonRadius: Appearance.rounding.small - 2
                                            toggled: searchItemBtn.isMultiSelected
                                            colBackground: (searchItemBtn.isMultiSelected || index === root.exerciseSearchIndex) ? root.colBannerBg : "transparent"
                                            colBackgroundHover: root.colCardHover
                                            colBackgroundToggled: root.colBannerBg
                                            colBackgroundToggledHover: root.colCardHover
                                            downAction: event => {
                                                searchItemBtn._pressModifiers = event ? event.modifiers : Qt.NoModifier
                                            }
                                            onClicked: {
                                                const mods = searchItemBtn._pressModifiers
                                                searchItemBtn._pressModifiers = Qt.NoModifier
                                                root.handleSearchResultClick(searchItemBtn.modelData, searchItemBtn.index, mods)
                                            }

                                            contentItem: RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 6
                                                anchors.rightMargin: 6
                                                spacing: 8

                                                Rectangle {
                                                    visible: searchItemBtn.isMultiSelected
                                                    Layout.preferredWidth: 18
                                                    Layout.preferredHeight: 18
                                                    radius: 9
                                                    color: root.colAccentFill

                                                    MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "check"
                                                        iconSize: 12
                                                        color: root.colOnAccent
                                                    }
                                                }

                                                Rectangle {
                                                    Layout.preferredWidth: 28
                                                    Layout.preferredHeight: 28
                                                    radius: 6
                                                    color: root.colCardElevated
                                                    clip: true

                                                    ExComp.ExerciseDemo3dThumb {
                                                        objectName: "exerciseSearchThumb_" + index
                                                        anchors.fill: parent
                                                        manifest: root.demo3dManifest
                                                        exerciseMeta: searchItemBtn.modelData
                                                        gender: String(root.backend?.bodyProfile?.gender ?? "male")
                                                        cropFill: true
                                                        loadDelayMs: 120
                                                        fallbackIconColor: root.colAccent
                                                        fallbackIconSize: 14
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    spacing: 0

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: searchItemBtn.modelData.title || ""
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.DemiBold
                                                        color: root.colText
                                                        elide: Text.ElideRight
                                                    }

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: {
                                                            const parts = []
                                                            const prims = searchItemBtn.modelData.primaryMuscles
                                                            if (Array.isArray(prims) && prims.length > 0)
                                                                parts.push(prims.slice(0, 2).join(", "))
                                                            else
                                                                parts.push(String(searchItemBtn.modelData.category || "").toUpperCase())
                                                            if (searchItemBtn.modelData.equipment)
                                                                parts.push(searchItemBtn.modelData.equipment)
                                                            if (Number(searchItemBtn.modelData.weight) > 0) {
                                                                const histUnit = searchItemBtn.modelData.weightUnit === "lb" ? "lb" : "kg"
                                                                parts.push("Last: " + searchItemBtn.modelData.sets + "×" + searchItemBtn.modelData.reps + " · " + searchItemBtn.modelData.weight + " " + histUnit)
                                                            }
                                                            return parts.join(" · ")
                                                        }
                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                        color: root.colSubtext
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                Rectangle {
                                                    radius: 8
                                                    implicitHeight: 20
                                                    implicitWidth: srcTagTxt.implicitWidth + 12
                                                    color: searchItemBtn.modelData.source === "nexus" ? root.colBannerBg : root.colInputBg

                                                    StyledText {
                                                        id: srcTagTxt
                                                        anchors.centerIn: parent
                                                        text: searchItemBtn.modelData.sourceLabel || ""
                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                        font.weight: Font.DemiBold
                                                        color: searchItemBtn.modelData.source === "nexus" ? root.colOnBanner : root.colSubtext
                                                    }
                                                }
                                            }

                                            StyledToolTip { text: Translation.tr("Click to pick · Ctrl/Shift+click for multi-select") }
                                        }
                                    }

                                    Rectangle {
                                        id: searchMultiFooter
                                        objectName: "exerciseSearchMultiBar"
                                        visible: root.selectedSearchItems.length > 0
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        implicitHeight: searchMultiRow.implicitHeight + 8
                                        radius: Appearance.rounding.small - 2
                                        color: root.colBannerBg

                                        RowLayout {
                                            id: searchMultiRow
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 6
                                            anchors.topMargin: 4
                                            anchors.bottomMargin: 4
                                            spacing: 6

                                            StyledText {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: Translation.tr("%1 selected").arg(root.selectedSearchItems.length)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.DemiBold
                                                color: root.colOnBanner
                                                elide: Text.ElideRight
                                            }

                                            RippleButton {
                                                objectName: "exerciseSearchClearSelectedButton"
                                                focusPolicy: Qt.NoFocus
                                                implicitHeight: 24
                                                implicitWidth: clearSearchSelLbl.implicitWidth + 14
                                                buttonRadius: 12
                                                colBackground: root.colCardElevated
                                                colBackgroundHover: root.colCardHover
                                                onClicked: root.clearSearchSelection()
                                                contentItem: Item {
                                                    StyledText {
                                                        id: clearSearchSelLbl
                                                        anchors.centerIn: parent
                                                        horizontalAlignment: Text.AlignHCenter
                                                        text: Translation.tr("Clear")
                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                        font.weight: Font.DemiBold
                                                        color: root.colText
                                                    }
                                                }
                                            }

                                            RippleButton {
                                                objectName: "exerciseSearchAddSelectedButton"
                                                focusPolicy: Qt.NoFocus
                                                implicitHeight: 24
                                                implicitWidth: addSearchSelRow.implicitWidth + 16
                                                buttonRadius: 12
                                                colBackground: root.colAccentFill
                                                colBackgroundHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                                onClicked: root.addSelectedSearchExercises()
                                                contentItem: Item {
                                                    Row {
                                                        id: addSearchSelRow
                                                        anchors.centerIn: parent
                                                        spacing: 3
                                                        MaterialSymbol {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: "add"
                                                            iconSize: 13
                                                            color: root.colOnAccent
                                                        }
                                                        StyledText {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: Translation.tr("Add %1").arg(root.selectedSearchItems.length)
                                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                                            font.weight: Font.DemiBold
                                                            color: root.colOnAccent
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 4

                                Repeater {
                                    model: root.backend?.categories ?? []
                                    delegate: RippleButton {
                                        id: catBtn
                                        required property var modelData
                                        objectName: "exerciseCategory_" + modelData.id
                                        implicitHeight: 24
                                        implicitWidth: catBtnText.implicitWidth + 14
                                        buttonRadius: 12
                                        toggled: root.draftCategory === modelData.id
                                        colBackground: toggled ? root.colBannerBg : root.colCardElevated
                                        colBackgroundHover: root.colCardHover
                                        colBackgroundToggled: root.colBannerBg
                                        colBackgroundToggledHover: ColorUtils.tonalStep(root.colBannerBg, root.tonalDir * 0.04, 1.05)
                                        onClicked: root.draftCategory = modelData.id
                                        contentItem: Item {
                                            StyledText {
                                                id: catBtnText
                                                anchors.centerIn: parent
                                                horizontalAlignment: Text.AlignHCenter
                                                text: Translation.tr(catBtn.modelData.label)
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: catBtn.toggled ? Font.DemiBold : Font.Normal
                                                color: catBtn.toggled ? root.colOnBanner : root.colSubtext
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    width: 1
                                    height: 16
                                    y: 4
                                    color: root.colInputBorder
                                }

                                RippleButton {
                                    id: styleNormalBtn
                                    objectName: "exerciseDraftStyleNormal"
                                    implicitHeight: 24
                                    implicitWidth: styleNormalLbl.implicitWidth + 14
                                    buttonRadius: 12
                                    toggled: root.draftSetStyle === "normal"
                                    colBackground: toggled ? root.colToggledBg : root.colCardElevated
                                    colBackgroundHover: root.colCardHover
                                    colBackgroundToggled: root.colToggledBg
                                    colBackgroundToggledHover: ColorUtils.tonalStep(root.colToggledBg, root.tonalDir * 0.04, 1.05)
                                    onClicked: root.draftSetStyle = "normal"
                                    contentItem: Item {
                                        StyledText {
                                            id: styleNormalLbl
                                            anchors.centerIn: parent
                                            horizontalAlignment: Text.AlignHCenter
                                            text: Translation.tr("Normal")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: styleNormalBtn.toggled ? Font.DemiBold : Font.Normal
                                            color: styleNormalBtn.toggled ? root.colOnToggled : root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Standard straight sets") }
                                }

                                RippleButton {
                                    id: styleDropsetBtn
                                    objectName: "exerciseDraftStyleDropset"
                                    implicitHeight: 24
                                    implicitWidth: styleDropRow.implicitWidth + 14
                                    buttonRadius: 12
                                    toggled: root.draftSetStyle === "dropset"
                                    colBackground: toggled ? root.colSecondaryBannerBg : root.colCardElevated
                                    colBackgroundHover: root.colCardHover
                                    colBackgroundToggled: root.colSecondaryBannerBg
                                    colBackgroundToggledHover: ColorUtils.tonalStep(root.colSecondaryBannerBg, root.tonalDir * 0.04, 1.05)
                                    onClicked: root.draftSetStyle = "dropset"
                                    contentItem: Item {
                                        Row {
                                            id: styleDropRow
                                            anchors.centerIn: parent
                                            spacing: 3
                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "trending_down"
                                                iconSize: 13
                                                color: styleDropsetBtn.toggled ? root.colOnSecondaryBanner : root.colSubtext
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                horizontalAlignment: Text.AlignHCenter
                                                text: Translation.tr("Drop Set")
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: styleDropsetBtn.toggled ? Font.DemiBold : Font.Normal
                                                color: styleDropsetBtn.toggled ? root.colOnSecondaryBanner : root.colSubtext
                                            }
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Auto-create descending drop sets (~80% weight)") }
                                }
                            }
                        }
                    }

                    // Active Muscle Filter Bar (toggled from 3D Muscle Map)
                    Rectangle {
                        objectName: "exercisesMuscleFilterBanner"
                        visible: root.activeMuscleFilter.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 8
                        color: root.colBannerBg

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 6

                            MaterialSymbol {
                                text: "filter_alt"
                                iconSize: 14
                                color: root.colOnBanner
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Muscle filter:") + " " + root.activeMuscleFilter
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.colOnBanner
                                elide: Text.ElideRight
                            }

                            RippleButton {
                                implicitHeight: 20
                                implicitWidth: clearFilterLbl.implicitWidth + 10
                                buttonRadius: 6
                                colBackground: root.colInputBg
                                colBackgroundHover: root.colCardHover
                                onClicked: root.activeMuscleFilter = ""
                                contentItem: StyledText {
                                    id: clearFilterLbl
                                    anchors.centerIn: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    text: Translation.tr("Clear")
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: root.colText
                                }
                            }
                        }
                    }

                    // Multi-Select Bulk Action Bar (Ctrl+click / Shift+click / Ctrl+A on checklist)
                    Rectangle {
                        objectName: "exercisesSelectionBar"
                        visible: root.selectedExerciseIds.length > 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: selectionBarFlow.implicitHeight + 10
                        radius: Appearance.rounding.small
                        color: root.colBannerBg

                        Flow {
                            id: selectionBarFlow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6

                            StyledText {
                                height: 24
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("%1 selected").arg(root.selectedExerciseIds.length)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.colOnBanner
                            }

                            RippleButton {
                                objectName: "exercisesSelectionToggleDoneButton"
                                implicitHeight: 24
                                implicitWidth: selDoneRow.implicitWidth + 14
                                buttonRadius: 12
                                colBackground: root.colAccentFill
                                colBackgroundHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                onClicked: root.toggleSelectedExercisesDone()
                                contentItem: Item {
                                    Row {
                                        id: selDoneRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.allSelectedExercisesDone ? "undo" : "done_all"
                                            iconSize: 13
                                            color: root.colOnAccent
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            horizontalAlignment: Text.AlignHCenter
                                            text: root.allSelectedExercisesDone ? Translation.tr("Undone") : Translation.tr("Done")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.DemiBold
                                            color: root.colOnAccent
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                objectName: "exercisesSelectionSupersetButton"
                                visible: root.selectedExerciseIds.length >= 2
                                implicitHeight: 24
                                implicitWidth: selSsRow.implicitWidth + 14
                                buttonRadius: 12
                                colBackground: root.colCardElevated
                                colBackgroundHover: root.colCardHover
                                onClicked: root.toggleSelectedExercisesSuperset()
                                contentItem: Item {
                                    Row {
                                        id: selSsRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.allSelectedInSameSuperset ? "link_off" : "link"
                                            iconSize: 13
                                            color: root.colAccent
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            horizontalAlignment: Text.AlignHCenter
                                            text: root.allSelectedInSameSuperset ? Translation.tr("Unlink SS") : Translation.tr("Superset")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.DemiBold
                                            color: root.colText
                                        }
                                    }
                                }
                                StyledToolTip { text: Translation.tr("Link or unlink selected exercises as a Superset (Ctrl+L)") }
                            }

                            RippleButton {
                                objectName: "exercisesSelectionDeleteButton"
                                implicitHeight: 24
                                implicitWidth: selDelRow.implicitWidth + 14
                                buttonRadius: 12
                                colBackground: root.colCardElevated
                                colBackgroundHover: root.colCardHover
                                onClicked: root.deleteSelectedExercises()
                                contentItem: Item {
                                    Row {
                                        id: selDelRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "delete"
                                            iconSize: 13
                                            color: root.colErrorText
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            horizontalAlignment: Text.AlignHCenter
                                            text: Translation.tr("Delete")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.DemiBold
                                            color: root.colErrorText
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                objectName: "exercisesSelectionClearButton"
                                implicitHeight: 24
                                implicitWidth: selClearLbl.implicitWidth + 14
                                buttonRadius: 12
                                colBackground: root.colCardElevated
                                colBackgroundHover: root.colCardHover
                                onClicked: root.clearExerciseSelection()
                                contentItem: Item {
                                    StyledText {
                                        id: selClearLbl
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Translation.tr("Clear")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Medium
                                        color: root.colText
                                    }
                                }
                            }
                        }
                    }

                    // Exercise Checklist ListView
                    ListView {
                        id: checklistView
                        objectName: "exercisesChecklistView"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 140
                        clip: true
                        spacing: 6
                        interactive: !root.exerciseDragActive
                        cacheBuffer: root.exerciseDragActive
                            ? Math.min(6000, Math.max(800, Math.ceil(checklistView.contentHeight) + 200))
                            : 320
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.filteredDayExercises

                        // Crisp drop-insertion indicator line while dragging
                        Item {
                            id: exerciseDropIndicator
                            objectName: "exerciseDropIndicator"
                            visible: root.exerciseDragActive && root.dragTargetSlot >= 0
                            z: 19
                            x: 6
                            width: Math.max(24, checklistView.width - 12)
                            height: 10
                            y: root.dropIndicatorYForSlot(root.dragTargetSlot, checklistView.contentY) - 5

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 3
                                radius: 1.5
                                color: root.colAccentFill
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                width: 8
                                height: 8
                                radius: 4
                                color: root.colAccentFill
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                width: 8
                                height: 8
                                radius: 4
                                color: root.colAccentFill
                            }
                        }

                        // Floating drag preview card following pointer
                        Rectangle {
                            id: exerciseDragGhost
                            objectName: "exerciseDragGhost"
                            visible: root.exerciseDragActive && root.dragSourceLabel.length > 0
                            z: 20
                            x: 8
                            width: Math.max(120, checklistView.width - 16)
                            height: 44
                            y: Math.max(2, Math.min(Math.max(2, checklistView.height - height - 2), root.dragPointerY - root.dragGrabOffsetY))
                            radius: Appearance.rounding.small
                            color: root.colBannerBg
                            opacity: 0.96
                            border.width: 1.5
                            border.color: root.colAccent

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                MaterialSymbol {
                                    text: "drag_indicator"
                                    iconSize: 16
                                    color: root.colAccent
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.dragSourceLabel
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: root.colText
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    visible: root.dragExerciseIds.length > 1
                                    implicitHeight: 20
                                    implicitWidth: dragCountLbl.implicitWidth + 12
                                    radius: 10
                                    color: root.colAccentFill

                                    StyledText {
                                        id: dragCountLbl
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Translation.tr("+%1").arg(root.dragExerciseIds.length - 1)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: root.colOnAccent
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(300, checklistView.width - 24)
                            visible: checklistView.count === 0
                            spacing: 8

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: "exercise"
                                iconSize: 30
                                color: root.colSubtext
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: root.activeMuscleFilter.length > 0
                                    ? Translation.tr("No exercises target \"%1\" today.").arg(root.activeMuscleFilter)
                                    : Translation.tr("No exercises scheduled for this day.")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: root.colSubtext
                            }

                            PillButton {
                                objectName: "exercisesSeedRoutineButton"
                                Layout.alignment: Qt.AlignHCenter
                                accentFill: true
                                iconName: root.activeMuscleFilter.length > 0 ? "filter_alt_off" : "bolt"
                                label: root.activeMuscleFilter.length > 0
                                    ? Translation.tr("Clear Muscle Filter")
                                    : Translation.tr("Load Routine Template")
                                onClicked: {
                                    if (root.activeMuscleFilter.length > 0)
                                        root.activeMuscleFilter = ""
                                    else
                                        root.backend?.applyTemplate(root.dayPlan.routine, true)
                                }
                            }
                        }

                        delegate: Rectangle {
                            id: exRow
                            required property var modelData
                            required property int index
                            readonly property string exId: String(modelData.id ?? "")
                            objectName: "exerciseItem_" + exRow.exId
                            readonly property bool isInspected: root.inspectedExerciseId === exRow.exId
                            readonly property bool isMultiSelected: root.selectedExerciseIds.includes(exRow.exId)
                            readonly property bool isBeingDragged: root.exerciseDragActive && root.dragExerciseIds.includes(exRow.exId)
                            ListView.delayRemove: exRow.isBeingDragged
                            readonly property bool showSelectedStyle: root.selectedExerciseIds.length > 0
                                ? exRow.isMultiSelected
                                : exRow.isInspected
                            readonly property var supersetMeta: (root.backend?.daySupersetMeta ?? ({}))[exRow.exId] ?? null
                            readonly property bool isSupersetMember: exRow.supersetMeta !== null
                            readonly property bool isActiveNext: String(root.backend?.activeNextExerciseId ?? "") === exRow.exId
                            readonly property bool hasDropSets: Boolean(root.backend?.hasDropSet && root.backend.hasDropSet(exRow.modelData))
                            readonly property bool setDetailsExpanded: {
                                void root.expandedSetExerciseIds
                                return root.isSetDetailsExpanded(exRow.exId)
                            }
                            readonly property bool allSetChipsExpanded: {
                                void root.expandedAllChipsIds
                                return root.isAllSetChipsExpanded(exRow.exId)
                            }
                            readonly property var rowLastPerf: {
                                void root.backend?.dayLastPerformanceMap
                                return root.backend?.lastPerformanceForExercise
                                    ? root.backend.lastPerformanceForExercise(exRow.modelData.name)
                                    : null
                            }
                            width: checklistView.width
                            implicitHeight: Math.max(50, exCardCol.implicitHeight + 14)
                            radius: Appearance.rounding.small
                            opacity: exRow.isBeingDragged ? 0.36 : 1.0
                            color: exRow.showSelectedStyle
                                ? root.colBannerBg
                                : modelData.completed
                                    ? root.colCompletedRowBg
                                    : root.colCardElevated
                            border.width: exRow.showSelectedStyle ? 1.5 : ((exRow.isBeingDragged || exRow.isActiveNext) ? 1 : 0)
                            border.color: (exRow.showSelectedStyle || exRow.isBeingDragged || exRow.isActiveNext) ? root.colAccent : "transparent"

                            Rectangle {
                                objectName: "exerciseSupersetRail_" + exRow.exId
                                visible: exRow.isSupersetMember
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.topMargin: exRow.supersetMeta?.isFirst ? 6 : 0
                                anchors.bottomMargin: exRow.supersetMeta?.isLast ? 6 : 0
                                width: 3
                                radius: 1.5
                                color: ((exRow.supersetMeta?.groupIndex ?? 0) % 2 === 0) ? root.colAccentFill : root.colSecondaryMuscle
                            }

                            MouseArea {
                                id: exRowBgMouseArea
                                anchors.fill: parent
                                z: -1
                                cursorShape: root.exerciseDragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                property real pressY: 0
                                property int pressModifiers: Qt.NoModifier
                                property bool didDrag: false
                                property bool acceptsDrag: false
                                property bool suppressNextClick: false
                                onPressed: mouse => {
                                    pressY = mouse.y
                                    pressModifiers = mouse.modifiers
                                    didDrag = false
                                    suppressNextClick = false
                                    acceptsDrag = root.dragReorderEnabled && !(mouse.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))
                                    preventStealing = acceptsDrag
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed || !acceptsDrag)
                                        return
                                    const listY = mapToItem(checklistView, mouse.x, mouse.y).y
                                    if (!didDrag && Math.abs(mouse.y - pressY) >= 8) {
                                        didDrag = true
                                        root.beginExerciseDrag(exRow.modelData, exRow.index, listY, mouse.y)
                                    } else if (didDrag) {
                                        root.updateExerciseDrag(listY)
                                    }
                                }
                                onReleased: {
                                    preventStealing = false
                                    if (didDrag) {
                                        didDrag = false
                                        suppressNextClick = true
                                        const moved = root.finishExerciseDrag()
                                        if (!moved) {
                                            Qt.callLater(() => {
                                                if (exRowBgMouseArea)
                                                    exRowBgMouseArea.suppressNextClick = false
                                            })
                                        }
                                    }
                                }
                                onClicked: mouse => {
                                    if (suppressNextClick) {
                                        suppressNextClick = false
                                        return
                                    }
                                    root.handleChecklistItemClick(
                                        exRow.modelData,
                                        exRow.index,
                                        mouse ? mouse.modifiers : pressModifiers
                                    )
                                }
                                onCanceled: {
                                    preventStealing = false
                                    suppressNextClick = false
                                    if (didDrag) {
                                        didDrag = false
                                        root.cancelExerciseDrag()
                                    }
                                }
                            }

                            ColumnLayout {
                                id: exCardCol
                                anchors.fill: parent
                                anchors.leftMargin: root.dragReorderEnabled ? 6 : 10
                                anchors.rightMargin: 8
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 5

                            RowLayout {
                                id: exInnerRow
                                Layout.fillWidth: true
                                spacing: 6

                                Item {
                                    id: dragHandleWrap
                                    visible: root.dragReorderEnabled
                                    implicitWidth: 18
                                    implicitHeight: 28

                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "drag_indicator"
                                        iconSize: 16
                                        color: dragHandleArea.containsMouse || exRow.isBeingDragged
                                            ? root.colAccent
                                            : Qt.alpha(root.colSubtext, 0.72)
                                    }

                                    MouseArea {
                                        id: dragHandleArea
                                        objectName: "exerciseDragHandle_" + exRow.modelData.id
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        property real pressY: 0
                                        property bool didDrag: false
                                        onPressed: mouse => {
                                            pressY = mouse.y
                                            didDrag = false
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed || !root.dragReorderEnabled)
                                                return
                                            const listY = mapToItem(checklistView, mouse.x, mouse.y).y
                                            if (!didDrag && Math.abs(mouse.y - pressY) >= 3) {
                                                didDrag = true
                                                const rowPosY = mapToItem(exRow, mouse.x, mouse.y).y
                                                root.beginExerciseDrag(exRow.modelData, exRow.index, listY, rowPosY)
                                            } else if (didDrag) {
                                                root.updateExerciseDrag(listY)
                                            }
                                        }
                                        onReleased: {
                                            if (didDrag) {
                                                didDrag = false
                                                root.finishExerciseDrag()
                                            }
                                        }
                                        onCanceled: {
                                            if (didDrag) {
                                                didDrag = false
                                                root.cancelExerciseDrag()
                                            }
                                        }

                                        StyledToolTip {
                                            extraVisibleCondition: !root.exerciseDragActive
                                            text: Translation.tr("Drag to reorder")
                                        }
                                    }
                                }

                                RippleButton {
                                    objectName: "exerciseCheck_" + exRow.modelData.id
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    buttonRadius: 14
                                    colBackground: exRow.modelData.completed ? root.colAccentFill : "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.toggleExercise(exRow.modelData.id)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: exRow.modelData.completed ? "check" : "radio_button_unchecked"
                                            iconSize: 17
                                            color: exRow.modelData.completed ? root.colOnAccent : root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: exRow.modelData.completed ? Translation.tr("Mark exercise incomplete") : Translation.tr("Mark exercise complete") }
                                }

                                Item {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    implicitHeight: exNameCol.implicitHeight

                                    ColumnLayout {
                                        id: exNameCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        RowLayout {
                                            id: exTitleRow
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 5

                                            Rectangle {
                                                visible: exRow.isMultiSelected
                                                Layout.alignment: Qt.AlignVCenter
                                                Layout.preferredWidth: 16
                                                Layout.preferredHeight: 16
                                                radius: 8
                                                color: root.colAccentFill

                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "check"
                                                    iconSize: 11
                                                    color: root.colOnAccent
                                                }
                                            }

                                            Rectangle {
                                                id: ssBadge
                                                objectName: "exerciseSupersetBadge_" + exRow.exId
                                                visible: exRow.isSupersetMember
                                                Layout.alignment: Qt.AlignVCenter
                                                implicitHeight: 17
                                                implicitWidth: ssBadgeTxt.implicitWidth + 10
                                                radius: 8
                                                color: ((exRow.supersetMeta?.groupIndex ?? 0) % 2 === 0) ? root.colBannerBg : root.colSecondaryBannerBg

                                                StyledText {
                                                    id: ssBadgeTxt
                                                    anchors.centerIn: parent
                                                    text: "SS " + String(exRow.supersetMeta?.code ?? "")
                                                    font.family: Appearance.font.family.monospace
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: ((exRow.supersetMeta?.groupIndex ?? 0) % 2 === 0) ? root.colOnBanner : root.colOnSecondaryBanner
                                                }
                                            }

                                            StyledText {
                                                id: exTitleText
                                                objectName: "exerciseTitleText_" + exRow.modelData.id
                                                Layout.alignment: Qt.AlignVCenter
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.maximumWidth: exTitleText.implicitWidth
                                                text: exRow.modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                font.strikeout: exRow.modelData.completed
                                                color: exRow.modelData.completed ? root.colSubtext : root.colText
                                                elide: Text.ElideRight
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: String(exRow.modelData.category).toUpperCase()
                                                + " · " + (root.backend?.formatExerciseTarget(exRow.modelData) ?? "")
                                                + (Number(exRow.modelData.restSec) > 0
                                                    ? (" · " + Translation.tr("Rest") + " " + exRow.modelData.restSec + "s")
                                                    : (" · " + Translation.tr("No rest")))
                                                + (exRow.hasDropSets ? (" · " + Translation.tr("Drop")) : "")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colSubtext
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            readonly property var lastPerf: exRow.rowLastPerf
                                            visible: lastPerf !== null
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                if (!lastPerf)
                                                    return ""
                                                const wTxt = lastPerf.weight > 0
                                                    ? (root.formatWeightDisplay(lastPerf.weightUnit === "lb" ? lastPerf.weight * 0.45359237 : lastPerf.weight, 1) + " × ")
                                                    : ""
                                                return Translation.tr("Last (%1):").arg(lastPerf.date.slice(5))
                                                    + " " + lastPerf.sets + " × " + (wTxt + lastPerf.reps)
                                            }
                                            font.pixelSize: 10
                                            color: root.colAccent
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: exInspectMouseArea
                                        objectName: "exerciseInspectArea_" + exRow.modelData.id
                                        anchors.fill: parent
                                        cursorShape: root.exerciseDragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                        property real pressY: 0
                                        property int pressModifiers: Qt.NoModifier
                                        property bool didDrag: false
                                        property bool acceptsDrag: false
                                        property bool suppressNextClick: false
                                        onPressed: mouse => {
                                            pressY = mouse.y
                                            pressModifiers = mouse.modifiers
                                            didDrag = false
                                            suppressNextClick = false
                                            acceptsDrag = root.dragReorderEnabled && !(mouse.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))
                                            preventStealing = acceptsDrag
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed || !acceptsDrag)
                                                return
                                            const listY = mapToItem(checklistView, mouse.x, mouse.y).y
                                            if (!didDrag && Math.abs(mouse.y - pressY) >= 8) {
                                                didDrag = true
                                                const rowPosY = mapToItem(exRow, mouse.x, mouse.y).y
                                                root.beginExerciseDrag(exRow.modelData, exRow.index, listY, rowPosY)
                                            } else if (didDrag) {
                                                root.updateExerciseDrag(listY)
                                            }
                                        }
                                        onReleased: {
                                            preventStealing = false
                                            if (didDrag) {
                                                didDrag = false
                                                suppressNextClick = true
                                                const moved = root.finishExerciseDrag()
                                                if (!moved) {
                                                    Qt.callLater(() => {
                                                        if (exInspectMouseArea)
                                                            exInspectMouseArea.suppressNextClick = false
                                                    })
                                                }
                                            }
                                        }
                                        onClicked: mouse => {
                                            if (suppressNextClick) {
                                                suppressNextClick = false
                                                return
                                            }
                                            root.handleChecklistItemClick(
                                                exRow.modelData,
                                                exRow.index,
                                                mouse ? mouse.modifiers : pressModifiers
                                            )
                                        }
                                        onCanceled: {
                                            preventStealing = false
                                            suppressNextClick = false
                                            if (didDrag) {
                                                didDrag = false
                                                root.cancelExerciseDrag()
                                            }
                                        }
                                    }
                                }

                                // Set progress pill (- 2/4 +)
                                Rectangle {
                                    implicitHeight: 26
                                    implicitWidth: setStepRow.implicitWidth + 10
                                    radius: 13
                                    color: root.colInputBg
                                    border.width: 0

                                    Row {
                                        id: setStepRow
                                        anchors.centerIn: parent
                                        spacing: 3

                                        RippleButton {
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            buttonRadius: 10
                                            colBackground: "transparent"
                                            colBackgroundHover: root.colCardHover
                                            onClicked: root.backend?.stepExerciseSets(exRow.modelData.id, -1)
                                            contentItem: Item {
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "remove"
                                                    iconSize: 13
                                                    color: root.colSubtext
                                                }
                                            }
                                            StyledToolTip { text: Translation.tr("Undo last completed set") }
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: exRow.modelData.completedSets + "/" + exRow.modelData.sets
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colText
                                        }

                                        RippleButton {
                                            objectName: "exerciseStepSetPlus_" + exRow.modelData.id
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            buttonRadius: 10
                                            colBackground: "transparent"
                                            colBackgroundHover: root.colCardHover
                                            onClicked: root.backend?.stepExerciseSets(exRow.modelData.id, 1)
                                            contentItem: Item {
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "add"
                                                    iconSize: 13
                                                    color: root.colAccent
                                                }
                                            }
                                            StyledToolTip { text: Translation.tr("Complete next set") }
                                        }
                                    }
                                }

                                RippleButton {
                                    objectName: "exerciseStartRest_" + exRow.modelData.id
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    buttonRadius: 14
                                    opacity: Number(exRow.modelData.restSec) > 0 ? 1.0 : 0.48
                                    colBackground: "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.startRestTimer(exRow.modelData.restSec, exRow.modelData.name)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "timer"
                                            iconSize: 16
                                            color: Number(exRow.modelData.restSec) > 0 ? root.colAccent : root.colSubtext
                                        }
                                    }
                                    StyledToolTip {
                                        text: Number(exRow.modelData.restSec) > 0
                                            ? Translation.tr("Start rest timer (%1s)").arg(exRow.modelData.restSec)
                                            : Translation.tr("No rest configured for this exercise")
                                    }
                                }

                                RippleButton {
                                    objectName: "exerciseMoveUp_" + exRow.modelData.id
                                    visible: root.activeMuscleFilter.length === 0 && checklistView.count > 1
                                    enabled: exRow.index > 0
                                    opacity: enabled ? 1.0 : 0.32
                                    implicitWidth: 24
                                    implicitHeight: 28
                                    buttonRadius: 12
                                    colBackground: "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.moveExercise(exRow.modelData.id, -1)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "keyboard_arrow_up"
                                            iconSize: 16
                                            color: root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Move exercise up") }
                                }

                                RippleButton {
                                    objectName: "exerciseMoveDown_" + exRow.modelData.id
                                    visible: root.activeMuscleFilter.length === 0 && checklistView.count > 1
                                    enabled: exRow.index < checklistView.count - 1
                                    opacity: enabled ? 1.0 : 0.32
                                    implicitWidth: 24
                                    implicitHeight: 28
                                    buttonRadius: 12
                                    colBackground: "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.moveExercise(exRow.modelData.id, 1)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "keyboard_arrow_down"
                                            iconSize: 16
                                            color: root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Move exercise down") }
                                }

                                RippleButton {
                                    objectName: "exerciseEdit_" + exRow.modelData.id
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    buttonRadius: 14
                                    colBackground: "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.beginEditExercise(exRow.modelData)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "edit"
                                            iconSize: 15
                                            color: root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Edit exercise") }
                                }

                                RippleButton {
                                    objectName: "exerciseDelete_" + exRow.modelData.id
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    buttonRadius: 14
                                    colBackground: "transparent"
                                    colBackgroundHover: root.colCardHover
                                    onClicked: root.backend?.removeExercise(exRow.modelData.id)
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "delete_outline"
                                            iconSize: 16
                                            color: root.colSubtext
                                        }
                                    }
                                    StyledToolTip { text: Translation.tr("Delete exercise") }
                                }
                            }

                            Flow {
                                id: setChipsFlow
                                readonly property int totalSetsCount: Math.max(0, Number(exRow?.modelData?.sets ?? 0))
                                readonly property int visibleChipCount: (totalSetsCount > 12 && !Boolean(exRow?.allSetChipsExpanded)) ? 12 : totalSetsCount
                                visible: totalSetsCount >= 1
                                Layout.fillWidth: true
                                Layout.leftMargin: root.dragReorderEnabled ? 52 : 36
                                spacing: 4

                                Repeater {
                                    model: setChipsFlow.visibleChipCount
                                    delegate: RippleButton {
                                        id: setChipBtn
                                        required property int index
                                        readonly property var rowData: exRow?.modelData ?? null
                                        readonly property string rowExId: String(exRow?.exId ?? "")
                                        readonly property var setEntry: (rowData && Array.isArray(rowData.setLogs)) ? rowData.setLogs[index] : null
                                        readonly property bool setDone: setEntry
                                            ? setEntry.done === true
                                            : (index < Number(rowData?.completedSets ?? 0))
                                        readonly property bool isDropSet: Boolean(setEntry && setEntry.setType === "dropset")
                                        readonly property bool isNextTarget: Boolean(exRow?.isActiveNext) && Number(root.backend?.activeNextSetIndex ?? -1) === index
                                        readonly property string setChipLabel: (rowData && root.backend?.getSetDisplayLabel)
                                            ? root.backend.getSetDisplayLabel(rowData, index)
                                            : ("S" + (index + 1))
                                        objectName: "exerciseSetChip_" + setChipBtn.rowExId + "_" + index
                                        implicitHeight: 20
                                        implicitWidth: Math.max(32, setChipText.implicitWidth + 10)
                                        buttonRadius: 6
                                        toggled: setDone
                                        colBackground: setDone
                                            ? root.colAccentFill
                                            : (isDropSet ? root.colSecondaryBannerBg : (isNextTarget ? root.colBannerBg : root.colInputBg))
                                        colBackgroundHover: root.colCardHover
                                        colBackgroundToggled: root.colAccentFill
                                        colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                        onClicked: {
                                            const targetExId = setChipBtn.rowExId
                                            const targetIdx = setChipBtn.index
                                            if (targetExId.length === 0)
                                                return
                                            let rowPatch = null
                                            if (exRow?.setDetailsExpanded) {
                                                const curItem = setEditRepeater.itemAt(targetIdx)
                                                if (curItem && typeof curItem.pendingEditPatch === "function")
                                                    rowPatch = curItem.pendingEditPatch()
                                                setDetailsEditor.commitPendingEdits(targetIdx)
                                            }
                                            root.backend?.toggleExerciseSetLog(targetExId, targetIdx, rowPatch)
                                        }
                                        contentItem: StyledText {
                                            id: setChipText
                                            anchors.centerIn: parent
                                            text: setChipBtn.setChipLabel
                                            horizontalAlignment: Text.AlignHCenter
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: 10
                                            font.weight: (setChipBtn.setDone || setChipBtn.isDropSet || setChipBtn.isNextTarget) ? Font.Bold : Font.Normal
                                            color: setChipBtn.setDone
                                                ? root.colOnAccent
                                                : (setChipBtn.isDropSet
                                                    ? root.colOnSecondaryBanner
                                                    : (setChipBtn.isNextTarget ? root.colOnBanner : root.colSubtext))
                                        }
                                        StyledToolTip {
                                            text: setChipBtn.isDropSet
                                                ? Translation.tr("Drop set %1 — click to toggle done").arg(setChipBtn.setChipLabel)
                                                : Translation.tr("Set %1 — click to toggle done").arg(setChipBtn.setChipLabel)
                                        }
                                    }
                                }

                                RippleButton {
                                    objectName: "exerciseSetMoreChip_" + (exRow?.exId ?? "")
                                    visible: setChipsFlow.totalSetsCount > 12
                                    implicitHeight: 20
                                    implicitWidth: moreChipLbl.implicitWidth + 10
                                    buttonRadius: 6
                                    colBackground: root.colInputBg
                                    colBackgroundHover: root.colCardHover
                                    onClicked: {
                                        if (exRow?.exId)
                                            root.toggleAllSetChipsExpanded(exRow.exId)
                                    }
                                    contentItem: StyledText {
                                        id: moreChipLbl
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Boolean(exRow?.allSetChipsExpanded) ? Translation.tr("Less") : ("+" + (setChipsFlow.totalSetsCount - 12))
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: root.colAccent
                                    }
                                    StyledToolTip { text: Boolean(exRow?.allSetChipsExpanded) ? Translation.tr("Show fewer set chips") : Translation.tr("Show all sets") }
                                }

                                RippleButton {
                                    objectName: "exerciseSetDetailsToggle_" + (exRow?.exId ?? "")
                                    implicitHeight: 20
                                    implicitWidth: 24
                                    buttonRadius: 6
                                    toggled: Boolean(exRow?.setDetailsExpanded)
                                    colBackground: root.colInputBg
                                    colBackgroundHover: root.colCardHover
                                    colBackgroundToggled: root.colAccentFill
                                    colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                    onClicked: {
                                        if (exRow?.exId)
                                            root.toggleSetDetailsExpanded(exRow.exId)
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: Boolean(exRow?.setDetailsExpanded) ? "expand_less" : "tune"
                                        iconSize: 13
                                        color: Boolean(exRow?.setDetailsExpanded) ? root.colOnAccent : root.colSubtext
                                    }
                                    StyledToolTip { text: Translation.tr("Edit per-set weight, reps & drop sets") }
                                }

                                RippleButton {
                                    id: supersetToggleBtn
                                    objectName: "exerciseSupersetToggle_" + (exRow?.exId ?? "")
                                    visible: Boolean(exRow?.isSupersetMember) || (root.activeMuscleFilter.length === 0 && checklistView.count >= 2)
                                    implicitHeight: 20
                                    implicitWidth: 24
                                    buttonRadius: 6
                                    toggled: Boolean(exRow?.isSupersetMember)
                                    colBackground: root.colInputBg
                                    colBackgroundHover: root.colCardHover
                                    colBackgroundToggled: root.colToggledBg
                                    colBackgroundToggledHover: ColorUtils.tonalStep(root.colToggledBg, root.tonalDir * 0.04, 1.05)
                                    onClicked: {
                                        if (!exRow)
                                            return
                                        if (exRow.isSupersetMember) {
                                            root.backend?.unlinkSuperset(exRow.exId)
                                        } else {
                                            const list = root.filteredDayExercises ?? []
                                            const pairWithNext = exRow.index < list.length - 1
                                            const partnerIdx = pairWithNext ? (exRow.index + 1) : (exRow.index - 1)
                                            const partnerId = (partnerIdx >= 0 && partnerIdx < list.length) ? String(list[partnerIdx]?.id ?? "") : ""
                                            if (partnerId.length > 0) {
                                                const partnerMeta = (root.backend?.daySupersetMeta ?? ({}))[partnerId] ?? null
                                                const partnerMembers = (partnerMeta && Array.isArray(partnerMeta.memberIds) && partnerMeta.memberIds.length >= 2)
                                                    ? partnerMeta.memberIds.slice()
                                                    : [partnerId]
                                                const linkIds = pairWithNext
                                                    ? [exRow.exId].concat(partnerMembers)
                                                    : partnerMembers.concat([exRow.exId])
                                                root.backend?.linkSuperset(linkIds)
                                            }
                                        }
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: Boolean(exRow?.isSupersetMember) ? "link_off" : "link"
                                        iconSize: 13
                                        color: supersetToggleBtn.toggled ? root.colOnToggled : root.colSubtext
                                    }
                                    StyledToolTip {
                                        text: Boolean(exRow?.isSupersetMember)
                                            ? Translation.tr("Unlink from superset")
                                            : ((exRow?.index ?? 0) < checklistView.count - 1
                                                ? Translation.tr("Pair with next exercise as Superset")
                                                : Translation.tr("Pair with previous exercise as Superset"))
                                    }
                                }
                            }

                            ColumnLayout {
                                id: setDetailsEditor
                                objectName: "exerciseSetDetailsEditor_" + (exRow?.exId ?? "")
                                visible: Boolean(exRow?.setDetailsExpanded) && Number(exRow?.modelData?.sets ?? 0) >= 1
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.leftMargin: 36
                                spacing: 4

                                function commitPendingEdits(skipIdx = -1): void {
                                    const pending = []
                                    const n = setEditRepeater.count
                                    for (let k = 0; k < n; k++) {
                                        if (k === skipIdx)
                                            continue
                                        const item = setEditRepeater.itemAt(k)
                                        if (item && typeof item.pendingEditPatch === "function") {
                                            const patch = item.pendingEditPatch()
                                            if (patch && item.rowExId.length > 0)
                                                pending.push({ exId: item.rowExId, idx: item.index, patch: patch })
                                        }
                                    }
                                    for (let j = 0; j < pending.length; j++)
                                        root.backend?.updateExerciseSetLog(pending[j].exId, pending[j].idx, pending[j].patch)
                                }

                                Repeater {
                                    id: setEditRepeater
                                    model: Boolean(exRow?.setDetailsExpanded) ? Math.max(0, Number(exRow?.modelData?.sets ?? 0)) : 0
                                    delegate: RowLayout {
                                        id: setEditRow
                                        required property int index
                                        readonly property var rowData: exRow?.modelData ?? null
                                        readonly property string rowExId: String(exRow?.exId ?? "")
                                        readonly property var setEntry: (rowData && Array.isArray(rowData.setLogs)) ? rowData.setLogs[index] : null
                                        readonly property bool setDone: setEntry
                                            ? setEntry.done === true
                                            : (index < Number(rowData?.completedSets ?? 0))
                                        readonly property bool isDropSet: Boolean(setEntry && setEntry.setType === "dropset")
                                        readonly property string setDisplayLabel: (rowData && root.backend?.getSetDisplayLabel)
                                            ? root.backend.getSetDisplayLabel(rowData, index)
                                            : ("S" + (index + 1))
                                        readonly property real savedWeight: (setEntry && setEntry.weight !== undefined && setEntry.weight !== null)
                                            ? Number(setEntry.weight)
                                            : (Number(rowData?.weight) || 0)
                                        readonly property string savedReps: String(setEntry?.reps ?? rowData?.reps ?? "10")

                                        function pendingEditPatch(): var {
                                            const rawW = setWeightField.text.trim()
                                            const parsedW = rawW.length === 0 ? 0 : Number(rawW.replace(",", "."))
                                            const rawR = setRepsField.text.trim()
                                            const patch = ({})
                                            let hasPatch = false
                                            if (Number.isFinite(parsedW) && parsedW >= 0) {
                                                const roundedW = Math.round(parsedW * 100) / 100
                                                if (roundedW !== setEditRow.savedWeight) {
                                                    patch.weight = roundedW
                                                    hasPatch = true
                                                }
                                            } else {
                                                setWeightField.text = String(setEditRow.savedWeight)
                                            }
                                            if (rawR.length > 0 && rawR !== setEditRow.savedReps) {
                                                patch.reps = rawR
                                                hasPatch = true
                                            } else if (rawR.length === 0) {
                                                setRepsField.text = setEditRow.savedReps
                                            }
                                            return hasPatch ? patch : null
                                        }

                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 5

                                        RippleButton {
                                            objectName: "exerciseSetDoneBtn_" + setEditRow.rowExId + "_" + setEditRow.index
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            toggled: setEditRow.setDone
                                            colBackground: root.colInputBg
                                            colBackgroundHover: root.colCardHover
                                            colBackgroundToggled: root.colAccentFill
                                            colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                            onClicked: {
                                                if (setEditRow.rowExId.length === 0)
                                                    return
                                                const patch = setEditRow.pendingEditPatch()
                                                root.backend?.toggleExerciseSetLog(setEditRow.rowExId, setEditRow.index, patch)
                                            }
                                            contentItem: Item {
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: setEditRow.setDone ? "check" : "radio_button_unchecked"
                                                    iconSize: 13
                                                    color: setEditRow.setDone ? root.colOnAccent : root.colSubtext
                                                }
                                            }
                                            StyledToolTip { text: setEditRow.setDone ? Translation.tr("Mark set incomplete") : Translation.tr("Mark set done") }
                                        }

                                        StyledText {
                                            Layout.preferredWidth: 22
                                            text: setEditRow.setDisplayLabel
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            color: setEditRow.isDropSet ? root.colSecondaryMuscleText : root.colSubtext
                                        }

                                        RippleButton {
                                            id: setTypeBtn
                                            objectName: "exerciseSetTypeBtn_" + setEditRow.rowExId + "_" + setEditRow.index
                                            implicitWidth: 24
                                            implicitHeight: 22
                                            buttonRadius: 6
                                            toggled: setEditRow.isDropSet
                                            colBackground: root.colInputBg
                                            colBackgroundHover: root.colCardHover
                                            colBackgroundToggled: root.colSecondaryBannerBg
                                            colBackgroundToggledHover: ColorUtils.tonalStep(root.colSecondaryBannerBg, root.tonalDir * 0.04, 1.05)
                                            onClicked: {
                                                if (setEditRow.rowExId.length === 0)
                                                    return
                                                const patch = setEditRow.pendingEditPatch()
                                                root.backend?.toggleExerciseSetType(setEditRow.rowExId, setEditRow.index, patch)
                                            }
                                            contentItem: StyledText {
                                                anchors.centerIn: parent
                                                horizontalAlignment: Text.AlignHCenter
                                                text: setEditRow.isDropSet ? "D" : "N"
                                                font.family: Appearance.font.family.monospace
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: setTypeBtn.toggled ? root.colOnSecondaryBanner : root.colSubtext
                                            }
                                            StyledToolTip {
                                                text: setEditRow.isDropSet
                                                    ? Translation.tr("Drop set — click to switch to Normal set")
                                                    : Translation.tr("Normal set — click to switch to Drop set")
                                            }
                                        }

                                        TrackerTextField {
                                            id: setWeightField
                                            objectName: "exerciseSetWeightField_" + setEditRow.rowExId + "_" + setEditRow.index
                                            Layout.preferredWidth: 58
                                            Layout.minimumWidth: 42
                                            Layout.preferredHeight: 26
                                            leftPadding: 6
                                            rightPadding: 6
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                                            text: String(setEditRow.savedWeight)
                                            Connections {
                                                target: setEditRow
                                                function onSavedWeightChanged() {
                                                    if (!setWeightField.activeFocus)
                                                        setWeightField.text = String(setEditRow.savedWeight)
                                                }
                                            }
                                            onEditingFinished: {
                                                if (setEditRow.rowExId.length === 0)
                                                    return
                                                const trimmed = text.trim()
                                                const v = trimmed.length === 0 ? 0 : Number(trimmed.replace(",", "."))
                                                if (Number.isFinite(v) && v >= 0) {
                                                    const rounded = Math.round(v * 100) / 100
                                                    if (rounded !== setEditRow.savedWeight)
                                                        root.backend?.updateExerciseSetLog(setEditRow.rowExId, setEditRow.index, { weight: rounded })
                                                    text = String(rounded)
                                                } else {
                                                    text = String(setEditRow.savedWeight)
                                                }
                                            }
                                        }

                                        StyledText {
                                            text: String(setEditRow.rowData?.weightUnit || root.backend?.preferences?.weightUnit || "kg")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colSubtext
                                        }

                                        StyledText {
                                            text: "×"
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colSubtext
                                        }

                                        TrackerTextField {
                                            id: setRepsField
                                            objectName: "exerciseSetRepsField_" + setEditRow.rowExId + "_" + setEditRow.index
                                            Layout.preferredWidth: 62
                                            Layout.minimumWidth: 42
                                            Layout.preferredHeight: 26
                                            leftPadding: 6
                                            rightPadding: 6
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            text: setEditRow.savedReps
                                            Connections {
                                                target: setEditRow
                                                function onSavedRepsChanged() {
                                                    if (!setRepsField.activeFocus)
                                                        setRepsField.text = setEditRow.savedReps
                                                }
                                            }
                                            onEditingFinished: {
                                                if (setEditRow.rowExId.length === 0)
                                                    return
                                                const clean = text.trim()
                                                if (clean.length > 0) {
                                                    if (clean !== setEditRow.savedReps)
                                                        root.backend?.updateExerciseSetLog(setEditRow.rowExId, setEditRow.index, { reps: clean })
                                                } else {
                                                    text = setEditRow.savedReps
                                                }
                                            }
                                        }

                                        RippleButton {
                                            objectName: "exerciseSetRemoveBtn_" + setEditRow.rowExId + "_" + setEditRow.index
                                            visible: Number(setEditRow.rowData?.sets ?? 1) > 1
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            colBackground: "transparent"
                                            colBackgroundHover: root.colCardHover
                                            onClicked: {
                                                const targetExId = setEditRow.rowExId
                                                const targetIdx = setEditRow.index
                                                if (targetExId.length === 0)
                                                    return
                                                setDetailsEditor.commitPendingEdits(targetIdx)
                                                root.backend?.removeExerciseSet(targetExId, targetIdx)
                                            }
                                            contentItem: Item {
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "close"
                                                    iconSize: 13
                                                    color: root.colSubtext
                                                }
                                            }
                                            StyledToolTip { text: Translation.tr("Remove set") }
                                        }

                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    spacing: 6

                                    RippleButton {
                                        objectName: "exerciseAddNormalSetBtn_" + (exRow?.exId ?? "")
                                        implicitHeight: 22
                                        implicitWidth: addNormSetRow.implicitWidth + 12
                                        buttonRadius: 11
                                        colBackground: root.colInputBg
                                        colBackgroundHover: root.colCardHover
                                        onClicked: {
                                            const targetExId = String(exRow?.exId ?? "")
                                            if (targetExId.length === 0)
                                                return
                                            setDetailsEditor.commitPendingEdits()
                                            root.backend?.addExerciseSet(targetExId, "normal")
                                        }
                                        contentItem: Item {
                                            Row {
                                                id: addNormSetRow
                                                anchors.centerIn: parent
                                                spacing: 3
                                                MaterialSymbol {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "add"
                                                    iconSize: 12
                                                    color: root.colAccent
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: Translation.tr("Set")
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: root.colText
                                                }
                                            }
                                        }
                                        StyledToolTip { text: Translation.tr("Append a normal set") }
                                    }

                                    RippleButton {
                                        objectName: "exerciseAddDropSetBtn_" + (exRow?.exId ?? "")
                                        implicitHeight: 22
                                        implicitWidth: addDropSetRow.implicitWidth + 12
                                        buttonRadius: 11
                                        colBackground: root.colSecondaryBannerBg
                                        colBackgroundHover: ColorUtils.tonalStep(root.colSecondaryBannerBg, root.tonalDir * 0.04, 1.05)
                                        onClicked: {
                                            const targetExId = String(exRow?.exId ?? "")
                                            if (targetExId.length === 0)
                                                return
                                            setDetailsEditor.commitPendingEdits()
                                            root.backend?.addExerciseSet(targetExId, "dropset")
                                        }
                                        contentItem: Item {
                                            Row {
                                                id: addDropSetRow
                                                anchors.centerIn: parent
                                                spacing: 3
                                                MaterialSymbol {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "trending_down"
                                                    iconSize: 12
                                                    color: root.colOnSecondaryBanner
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: Translation.tr("Drop")
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: root.colOnSecondaryBanner
                                                }
                                            }
                                        }
                                        StyledToolTip { text: Translation.tr("Append a drop set (~80% weight)") }
                                    }

                                    RippleButton {
                                        objectName: "exerciseApplyLastBtn_" + (exRow?.exId ?? "")
                                        visible: (exRow?.rowLastPerf ?? null) !== null
                                        implicitHeight: 22
                                        implicitWidth: applyLastRow.implicitWidth + 12
                                        buttonRadius: 11
                                        colBackground: root.colBannerBg
                                        colBackgroundHover: ColorUtils.tonalStep(root.colBannerBg, root.tonalDir * 0.04, 1.05)
                                        onClicked: {
                                            if (exRow?.exId)
                                                root.backend?.applyLastPerformanceToExercise(exRow.exId)
                                        }
                                        contentItem: Item {
                                            Row {
                                                id: applyLastRow
                                                anchors.centerIn: parent
                                                spacing: 3
                                                MaterialSymbol {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "history"
                                                    iconSize: 12
                                                    color: root.colOnBanner
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: Translation.tr("Apply Last")
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: root.colOnBanner
                                                }
                                            }
                                        }
                                        StyledToolTip { text: Translation.tr("Fill sets, weights & reps from last session") }
                                    }
                                }
                            }
                            }
                        }
                    }

                    // Schedule Slot & Session Note Footer
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        MaterialSymbol {
                            text: "schedule"
                            iconSize: 16
                            color: root.colSubtext
                        }

                        TrackerTextField {
                            id: scheduleStartField
                            objectName: "exercisesScheduleStartField"
                            Layout.preferredWidth: 66
                            Layout.preferredHeight: 30
                            text: root.dayPlan.scheduledStart
                            placeholderText: "18:00"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            onEditingFinished: {
                                root.backend?.setDayMetadata({ scheduledStart: text })
                                text = root.dayPlan.scheduledStart
                                scheduleEndField.text = root.dayPlan.scheduledEnd
                            }
                        }

                        StyledText {
                            text: "–"
                            color: root.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smallest
                        }

                        TrackerTextField {
                            id: scheduleEndField
                            objectName: "exercisesScheduleEndField"
                            Layout.preferredWidth: 66
                            Layout.preferredHeight: 30
                            text: root.dayPlan.scheduledEnd
                            placeholderText: "19:00"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            onEditingFinished: {
                                root.backend?.setDayMetadata({ scheduledEnd: text })
                                text = root.dayPlan.scheduledEnd
                            }
                        }

                        TrackerTextField {
                            id: sessionNoteField
                            objectName: "exercisesSessionNoteField"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredHeight: 30
                            text: root.dayPlan.sessionNote
                            placeholderText: Translation.tr("Session note (RPE, PRs, energy)…")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            onEditingFinished: root.backend?.setDayMetadata({ sessionNote: text })
                        }
                    }
                }
            }

            // ══════ RIGHT COLUMN: BODY TRACKER OR INSPECTED EXERCISE DETAIL ══════
            Rectangle {
                objectName: "exercisesBodyTrackerCard"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: root.width >= 880 ? Math.round(root.width * 0.46) : root.width
                radius: Appearance.rounding.small
                color: root.colCard
                border.width: 0
                clip: true

                ColumnLayout {
                    id: bodyTrackerCol
                    visible: root.inspectedExercise === null
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    // Body Tracker Header, Inline Tab Switcher & Composer Toggle
                    RowLayout {
                        id: bodyHeaderRow
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6
                        readonly property bool bodyHeaderWide: width >= 540

                        Item {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: bodyHeaderTitleRow.implicitHeight

                            RowLayout {
                                id: bodyHeaderTitleRow
                                anchors.fill: parent
                                spacing: 6

                                MaterialSymbol {
                                    text: "photo_camera"
                                    iconSize: 20
                                    color: root.colAccent
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: Translation.tr("Body Tracker")
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Bold
                                    color: root.colText
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                                StyledToolTip {
                                    text: root.summary.latestWeightKg > 0
                                        ? (Translation.tr("Latest:") + " " + root.formatWeightDisplay(root.summary.latestWeightKg, 1)
                                            + ((root.backend?.latestBodyMetrics?.bfp ?? 0) > 0
                                                ? (" · " + root.backend.latestBodyMetrics.bfp + "% BF")
                                                : (root.summary.latestBodyFatPct > 0 ? (" · " + root.summary.latestBodyFatPct + "% BF") : "")))
                                        : Translation.tr("Post-workout photo, 3D map & check-ins")
                                }
                            }
                        }

                        Row {
                            objectName: "bodyTrackerTabBar"
                            spacing: 4

                            PillButton {
                                objectName: "bodyViewBody3dButton"
                                iconName: "accessibility_new"
                                label: bodyHeaderRow.bodyHeaderWide ? Translation.tr("3D Body") : ""
                                toggled: root.bodyGalleryMode === "body3d"
                                onClicked: root.bodyGalleryMode = "body3d"
                                StyledToolTip { text: Translation.tr("3D Body") }
                            }

                            PillButton {
                                objectName: "bodyViewCompareButton"
                                iconName: "compare"
                                label: bodyHeaderRow.bodyHeaderWide ? Translation.tr("Compare") : ""
                                toggled: root.bodyGalleryMode === "compare"
                                onClicked: root.bodyGalleryMode = "compare"
                                StyledToolTip { text: Translation.tr("Compare") }
                            }

                            PillButton {
                                objectName: "bodyViewProgressButton"
                                iconName: "monitoring"
                                label: bodyHeaderRow.bodyHeaderWide ? Translation.tr("Progress") : ""
                                toggled: root.bodyGalleryMode === "progress"
                                onClicked: root.bodyGalleryMode = "progress"
                                StyledToolTip { text: Translation.tr("Progress & Timeline") }
                            }
                        }

                        PillButton {
                            objectName: "bodyComposerToggleButton"
                            iconName: root.bodyComposerOpen ? "close" : "add"
                            label: bodyHeaderRow.bodyHeaderWide ? Translation.tr("Check-in") : ""
                            toggled: root.bodyComposerOpen
                            onClicked: root.bodyComposerOpen = !root.bodyComposerOpen
                            StyledToolTip { text: root.bodyComposerOpen ? Translation.tr("Hide check-in inputs") : Translation.tr("New check-in & measurements") }
                        }
                    }

                    // Slide-Out Post-Workout Check-in Composer Card
                    Item {
                        id: bodyComposerSlideWrap
                        clip: true
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        property real slideFactor: root.bodyComposerOpen ? 1.0 : 0.0
                        Behavior on slideFactor {
                            enabled: Appearance.animationsEnabled
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Layout.preferredHeight: Math.round((bodyComposerCol.implicitHeight + 16) * slideFactor)
                        visible: slideFactor > 0.01
                        opacity: slideFactor

                        Rectangle {
                            objectName: "bodyTrackerComposerCard"
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: bodyComposerCol.implicitHeight + 16
                            radius: Appearance.rounding.small
                            color: root.colCardElevated
                            border.width: 0

                        ColumnLayout {
                            id: bodyComposerCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                PillButton {
                                    objectName: "bodyAttachPhotoButton"
                                    iconName: "add_a_photo"
                                    label: root.stagedPhotoPath.length > 0
                                        ? Translation.tr("Change Photo")
                                        : Translation.tr("Upload Photo")
                                    onClicked: bodyPhotoDialog.open()
                                }

                                PillButton {
                                    objectName: "bodyTogglePathInputButton"
                                    iconName: "folder_open"
                                    toggled: root.showPhotoPathInput
                                    onClicked: root.showPhotoPathInput = !root.showPhotoPathInput
                                    StyledToolTip { text: Translation.tr("Paste image file path") }
                                }

                                PillButton {
                                    objectName: "bodyToggleMeasurementsButton"
                                    iconName: "straighten"
                                    toggled: root.showMeasurementsDrawer
                                    label: Translation.tr("Tape")
                                    onClicked: root.showMeasurementsDrawer = !root.showMeasurementsDrawer
                                    StyledToolTip { text: Translation.tr("Neck, hip, chest, arms & leg circumferences (cm)") }
                                }

                                PillButton {
                                    visible: root.stagedPhotoPath.length > 0
                                    iconName: "close"
                                    onClicked: root.stagedPhotoPath = ""
                                    StyledToolTip { text: Translation.tr("Remove staged photo") }
                                }

                                PillButton {
                                    visible: root.editingCheckinId.length > 0
                                    iconName: "close"
                                    label: Translation.tr("Cancel")
                                    onClicked: root.cancelEditBodyCheckin()
                                }

                                PillButton {
                                    objectName: "bodySaveCheckinButton"
                                    accentFill: true
                                    enabled: !(root.backend?.photoImportBusy ?? false)
                                    iconName: "check"
                                    label: (root.backend?.photoImportBusy ?? false)
                                        ? Translation.tr("Saving…")
                                        : (root.editingCheckinId.length > 0 ? Translation.tr("Update") : Translation.tr("Save Check-in"))
                                    onClicked: root.submitBodyCheckin()
                                }
                            }

                            TrackerTextField {
                                id: bodyPhotoPathField
                                objectName: "bodyPhotoPathField"
                                visible: root.showPhotoPathInput
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: 32
                                placeholderText: Translation.tr("/path/to/post-workout-photo.jpg")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                onAccepted: root.submitBodyCheckin()
                            }

                            // Staged photo bounded preview
                            RowLayout {
                                visible: root.stagedPhotoPath.length > 0
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 52
                                    Layout.preferredHeight: 52
                                    radius: 8
                                    color: root.colCard
                                    clip: true

                                    Image {
                                        objectName: "bodyStagedPhotoPreview"
                                        anchors.fill: parent
                                        asynchronous: true
                                        cache: false
                                        sourceSize: Qt.size(200, 200)
                                        fillMode: Image.PreserveAspectCrop
                                        source: root.stagedPhotoPath.length > 0 ? ("file://" + root.stagedPhotoPath) : ""
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    elide: Text.ElideMiddle
                                    text: root.stagedPhotoPath
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                            }

                            GridLayout {
                                visible: root.showBodyMetricsInputs
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                columns: bodyComposerCol.width >= 290 ? 3 : 2
                                columnSpacing: 6
                                rowSpacing: 6

                                ExComp.TrackerMetricField {
                                    id: bodyWeightField
                                    objectName: "bodyWeightField"
                                    hostRoot: root
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    label: Translation.tr("Weight")
                                    unit: root.preferredWeightUnit
                                    placeholderText: "70.0"
                                    onAccepted: root.submitBodyCheckin()
                                }

                                ExComp.TrackerMetricField {
                                    id: bodyWaistField
                                    objectName: "bodyWaistField"
                                    hostRoot: root
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    label: Translation.tr("Waist")
                                    unit: "cm"
                                    placeholderText: "80.0"
                                    tooltipText: (root.backend?.bodyProfile?.gender === "female")
                                        ? Translation.tr("Female U.S. Navy: narrowest waist above navel · WHtR: rib-to-hip midpoint. Measure fasted every 2–4 wks.")
                                        : Translation.tr("Male U.S. Navy: across navel · WHtR: rib-to-hip midpoint. Measure fasted every 2–4 wks.")
                                    onAccepted: root.submitBodyCheckin()
                                }

                                ExComp.TrackerMetricField {
                                    id: bodyFatField
                                    objectName: "bodyFatField"
                                    hostRoot: root
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.columnSpan: bodyComposerCol.width < 290 ? 2 : 1
                                    label: Translation.tr("Body Fat")
                                    unit: "%"
                                    placeholderText: "15.0"
                                    onAccepted: root.submitBodyCheckin()
                                }
                            }

                            TrackerTextField {
                                id: bodyNoteField
                                objectName: "bodyNoteField"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: 34
                                leadingIcon: "edit_note"
                                placeholderText: Translation.tr("Post-workout note…")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                onAccepted: root.submitBodyCheckin()
                            }

                            // Expandable Body Circumference Drawer (Neck, Hip, Chest, Shoulders, Arm, Thigh, Calf)
                            ColumnLayout {
                                visible: root.showBodyMetricsInputs && root.showMeasurementsDrawer
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 5

                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Tape Measurements")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: root.colSubtext
                                }

                                GridLayout {
                                    id: circDrawerFlow
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    columns: bodyComposerCol.width >= 380 ? 3 : 2
                                    columnSpacing: 6
                                    rowSpacing: 6

                                    ExComp.TrackerMetricField {
                                        id: bodyNeckField
                                        objectName: "bodyNeckField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Neck")
                                        unit: "cm"
                                        placeholderText: "38.0"
                                        tooltipText: Translation.tr("Below larynx (20-80 cm)")
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyHipField
                                        objectName: "bodyHipField"
                                        hostRoot: root
                                        visible: (root.backend?.bodyProfile?.gender ?? "male") === "female"
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Hip *")
                                        unit: "cm"
                                        placeholderText: "95.0"
                                        tooltipText: Translation.tr("Widest hip circumference (required for female Navy BFP)")
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyChestField
                                        objectName: "bodyChestField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Chest")
                                        unit: "cm"
                                        placeholderText: "100.0"
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyShouldersField
                                        objectName: "bodyShouldersField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Shoulders")
                                        unit: "cm"
                                        placeholderText: "118.0"
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyArmField
                                        objectName: "bodyArmField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Arm")
                                        unit: "cm"
                                        placeholderText: "36.0"
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyThighField
                                        objectName: "bodyThighField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Thigh")
                                        unit: "cm"
                                        placeholderText: "58.0"
                                        onAccepted: root.submitBodyCheckin()
                                    }

                                    ExComp.TrackerMetricField {
                                        id: bodyCalfField
                                        objectName: "bodyCalfField"
                                        hostRoot: root
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        compact: true
                                        label: Translation.tr("Calf")
                                        unit: "cm"
                                        placeholderText: "37.0"
                                        onAccepted: root.submitBodyCheckin()
                                    }
                                }
                            }
                        }
                        }
                    }

                    // Mode 0 (Default): Externalized 3D Body Map, Composition & 9-State Trend Matrix
                    Loader {
                        id: body3dMetricsPanelLoader
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 180
                        active: root.inspectedExercise === null && root.bodyGalleryMode === "body3d"
                        visible: active
                        asynchronous: false
                        function _syncSource(): void {
                            if (active && status === Loader.Null)
                                setSource(Qt.resolvedUrl("components/Body3DMetricsPanel.qml"), { hostRoot: root });
                            else if (!active)
                                source = "";
                        }
                        onActiveChanged: _syncSource()
                        Component.onCompleted: _syncSource()
                    }

                    // Mode B: Externalized Before / After Side-by-Side Comparison
                    Loader {
                        id: bodyBeforeAfterPanelLoader
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 140
                        active: root.inspectedExercise === null && root.bodyGalleryMode === "compare"
                        visible: active
                        asynchronous: false
                        function _syncSource(): void {
                            if (active && status === Loader.Null)
                                setSource(Qt.resolvedUrl("components/BodyBeforeAfterPanel.qml"), { hostRoot: root });
                            else if (!active)
                                source = "";
                        }
                        onActiveChanged: _syncSource()
                        Component.onCompleted: _syncSource()
                    }

                    // Mode C: Externalized Weekly Volume Chart, Weight Trend & Personal Records
                    Loader {
                        id: bodyProgressPanelLoader
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 160
                        active: root.inspectedExercise === null && root.bodyGalleryMode === "progress"
                        visible: active
                        asynchronous: false
                        function _syncSource(): void {
                            if (active && status === Loader.Null)
                                setSource(Qt.resolvedUrl("components/BodyProgressPanel.qml"), { hostRoot: root });
                            else if (!active)
                                source = "";
                        }
                        onActiveChanged: _syncSource()
                        Component.onCompleted: _syncSource()
                    }
                }

                // Externalized Exercise Detail Panel (Demo, Front/Back Muscle Map, Profile, Instructions & Tips)
                Loader {
                    id: exerciseDetailPanelLoader
                    anchors.fill: parent
                    anchors.margins: 12
                    active: root.inspectedExercise !== null
                    visible: active
                    asynchronous: false
                    function _syncSource(): void {
                        if (active && status === Loader.Null)
                            setSource(Qt.resolvedUrl("components/ExercisesDetailPanel.qml"), { hostRoot: root });
                        else if (!active)
                            source = "";
                    }
                    onActiveChanged: _syncSource()
                    Component.onCompleted: _syncSource()
                }
            }
        }
    }

    // ── Lightbox Modal for Inspecting Body Tracker Photos ──
    Rectangle {
        objectName: "bodyPhotoPreviewModal"
        anchors.fill: parent
        z: 250
        visible: root.previewCheckin !== null
        color: Qt.rgba(0, 0, 0, 0.72)

        MouseArea {
            anchors.fill: parent
            onClicked: root.previewCheckin = null
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 560)
            height: Math.min(parent.height - 40, 620)
            radius: Appearance.rounding.large
            color: root.colCard
            border.width: 1
            border.color: root.colBorder
            clip: true

            MouseArea {
                anchors.fill: parent
                onClicked: {}
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: (root.previewCheckin?.date ?? "")
                            + ((root.previewCheckin?.weightKg ?? 0) > 0 ? (" · " + root.formatWeightDisplay(root.previewCheckin.weightKg, 1)) : "")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Bold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    PillButton {
                        iconName: "close"
                        onClicked: root.previewCheckin = null
                        StyledToolTip { text: Translation.tr("Close preview") }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: "#0A0E14"
                    clip: true

                    Image {
                        anchors.fill: parent
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(960, 960)
                        fillMode: Image.PreserveAspectFit
                        source: root.previewCheckin?.photoUrl ?? ""
                    }
                }

                StyledText {
                    visible: String(root.previewCheckin?.note ?? "").length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.previewCheckin?.note ?? ""
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.colSubtext
                }
            }
        }
    }

    // ── Full-Dashboard Large Exercise Demo View (switches seamlessly from Tracker, zero modal popup) ──
    Item {
        id: largeDemoView
        objectName: "expandedExerciseDemoView"
        anchors.fill: parent
        visible: root.expandedDemoMeta !== null

        readonly property bool compactHeader: root.width < 790
        readonly property bool splitRow: root.width >= 820
        readonly property bool use2DTargetMuscle: String(root.backend?.preferences?.targetMuscleDisplayMode ?? "3d") === "2d"
        readonly property var primaryMusclesList: root.expandedDemoMeta?.primaryMuscles ?? []
        readonly property var secondaryMusclesList: root.expandedDemoMeta?.secondaryMuscles ?? []

        ColumnLayout {
            anchors.fill: parent
            spacing: 10

            // Top View Switcher & Transport Bar
            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: largeHeaderRow.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root.colCard
                border.width: 0

                RowLayout {
                    id: largeHeaderRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    spacing: 8

                    PillButton {
                        objectName: "exercisesLargeDemoBackButton"
                        iconName: "arrow_back"
                        label: largeDemoView.compactHeader ? "" : Translation.tr("Back")
                        onClicked: root.expandedDemoMeta = null
                        StyledToolTip { text: Translation.tr("Return to Exercises Tracker") }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(root.expandedDemoMeta?.name ?? "")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Bold
                            color: root.colText
                            elide: Text.ElideRight
                        }

                        StyledText {
                            visible: String(root.expandedDemoMeta?.subtitle ?? "").length > 0
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(root.expandedDemoMeta?.subtitle ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    // Mode switcher: Demo | Target Muscle
                    Rectangle {
                        objectName: "exercisesLargeDemoModeToggle"
                        implicitHeight: 32
                        implicitWidth: largeModeRow.implicitWidth + 6
                        radius: 16
                        color: root.colCardElevated

                        Row {
                            id: largeModeRow
                            anchors.centerIn: parent
                            spacing: 2

                            RippleButton {
                                id: largeModeDemoBtn
                                objectName: "exercisesLargeDemoModeDemoButton"
                                implicitHeight: 26
                                implicitWidth: largeModeDemoInner.implicitWidth + (largeDemoView.compactHeader ? 10 : 14)
                                buttonRadius: 13
                                toggled: root.largeDemoStageMode === "demo"
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                colBackgroundToggled: root.colAccentFill
                                colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                onClicked: root.largeDemoStageMode = "demo"
                                contentItem: Item {
                                    implicitWidth: largeModeDemoInner.implicitWidth
                                    implicitHeight: largeModeDemoInner.implicitHeight
                                    Row {
                                        id: largeModeDemoInner
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "play_circle"
                                            iconSize: 15
                                            color: largeModeDemoBtn.toggled ? root.colOnAccent : root.colSubtext
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !largeDemoView.compactHeader
                                            text: Translation.tr("Demo")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: largeModeDemoBtn.toggled ? Font.Bold : Font.Medium
                                            color: largeModeDemoBtn.toggled ? root.colOnAccent : root.colText
                                        }
                                    }
                                }
                                StyledToolTip { text: Translation.tr("Animated exercise demonstration") }
                            }

                            RippleButton {
                                id: largeModeOrbitBtn
                                objectName: "exercisesLargeDemoModeOrbitButton"
                                implicitHeight: 26
                                implicitWidth: largeModeOrbitInner.implicitWidth + (largeDemoView.compactHeader ? 10 : 14)
                                buttonRadius: 13
                                toggled: root.largeDemoStageMode === "orbit"
                                colBackground: "transparent"
                                colBackgroundHover: root.colCardHover
                                colBackgroundToggled: root.colAccentFill
                                colBackgroundToggledHover: ColorUtils.tonalStep(root.colAccentFill, root.tonalDir * 0.04, 1.05)
                                onClicked: root.largeDemoStageMode = "orbit"
                                contentItem: Item {
                                    implicitWidth: largeModeOrbitInner.implicitWidth
                                    implicitHeight: largeModeOrbitInner.implicitHeight
                                    Row {
                                        id: largeModeOrbitInner
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "accessibility_new"
                                            iconSize: 15
                                            color: largeModeOrbitBtn.toggled ? root.colOnAccent : root.colSubtext
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !largeDemoView.compactHeader
                                            text: Translation.tr("Target Muscle")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: largeModeOrbitBtn.toggled ? Font.Bold : Font.Medium
                                            color: largeModeOrbitBtn.toggled ? root.colOnAccent : root.colText
                                        }
                                    }
                                }
                                StyledToolTip {
                                    text: largeDemoView.use2DTargetMuscle
                                        ? Translation.tr("Inspect interactive 2D target muscle anatomy")
                                        : Translation.tr("Inspect 3D target muscle anatomy")
                                }
                            }
                        }
                    }

                    PillButton {
                        visible: root.largeDemoStageMode === "demo"
                        objectName: "exercisesLargeDemoPlayPauseButton"
                        iconName: largeDemoStage.effectivePlaying ? "pause" : "play_arrow"
                        toggled: largeDemoStage.effectivePlaying
                        onClicked: {
                            if (largeDemoStage.showCues) {
                                largeDemoStage.showCues = false
                                root.detailDemoPlaying = true
                            } else {
                                root.detailDemoPlaying = !root.detailDemoPlaying
                            }
                        }
                        StyledToolTip { text: largeDemoStage.effectivePlaying ? Translation.tr("Pause demo") : Translation.tr("Play demo") }
                    }

                    PillButton {
                        visible: root.largeDemoStageMode === "demo"
                        objectName: "exercisesLargeDemoCuesButton"
                        iconName: largeDemoStage.showCues ? "pin_drop" : "visibility_off"
                        label: largeDemoView.compactHeader ? "" : Translation.tr("Cues")
                        toggled: largeDemoStage.showCues
                        onClicked: largeDemoStage.showCues = !largeDemoStage.showCues
                        StyledToolTip { text: largeDemoStage.showCues ? Translation.tr("Hide form anchor pins & cues") : Translation.tr("Show form anchor pins & cues") }
                    }

                    PillButton {
                        visible: Number(root.expandedDemoMeta?.restSec ?? 0) > 0
                        iconName: "timer"
                        label: Number(root.expandedDemoMeta?.restSec ?? 0) + "s"
                        onClicked: {
                            if (root.expandedDemoMeta && Number(root.expandedDemoMeta.restSec) > 0)
                                root.backend?.startRestTimer(Number(root.expandedDemoMeta.restSec), String(root.expandedDemoMeta.name || ""))
                        }
                        StyledToolTip { text: Translation.tr("Start rest countdown on Timer Edgebar") }
                    }
                }
            }

            // Full-Dashboard Content Area (Stage + Guidance Sidebar)
            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                columns: largeDemoView.splitRow ? 2 : 1
                columnSpacing: 10
                rowSpacing: 10

                // Main 3D Stage Card (~70% width)
                Rectangle {
                    objectName: "exercisesLargeDemoStageCard"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 240
                    radius: Appearance.rounding.small
                    color: root.colCardElevated
                    border.width: 0
                    clip: true

                    ExComp.ExerciseDemoStage {
                        id: largeDemoStage
                        objectName: "exercisesLargeDemoStage"
                        anchors.fill: parent
                        anchors.margins: 8
                        visible: largeDemoView.visible && root.largeDemoStageMode === "demo"
                        embedded: true
                        hideTopToolbar: true
                        prefer3DArchetype: true
                        gender: String(root.backend?.bodyProfile?.gender ?? "male")
                        topSafeInset: 10
                        exerciseMeta: root.expandedDemoMeta?.exerciseMeta ?? null
                        steps: root.expandedDemoMeta?.steps ?? []
                        primaryMuscles: largeDemoView.primaryMusclesList
                        secondaryMuscles: largeDemoView.secondaryMusclesList
                        playing: largeDemoView.visible && root.largeDemoStageMode === "demo" && root.detailDemoPlaying
                        externalPlayingControl: true
                        allowExpand: false
                        stageBgColor: root.colCardElevated
                        surfaceCardColor: root.colCard
                        pillBgColor: root.colInputBg
                        pillHoverColor: root.colCardHover
                        pillToggledColor: root.colToggledBg
                        pillToggledHoverColor: ColorUtils.mix(root.colAccentFill, root.colToggledBg, 0.16)
                        textColor: root.colText
                        mutedColor: root.colSubtext
                        accentColor: root.colAccent
                        primaryColor: root.colAccent
                        secondaryColor: root.colSecondaryMuscle
                        toggledTextColor: root.colOnToggled
                        activePinColor: root.colErrorText
                        borderColor: root.colBorder
                        onTogglePlayRequested: root.detailDemoPlaying = !root.detailDemoPlaying
                    }

                    ExComp.BodyMannequin3DCanvas {
                        id: largeDemoOrbitCanvas
                        objectName: "exercisesLargeDemoOrbitCanvas"
                        anchors.fill: parent
                        anchors.margins: 10
                        visible: largeDemoView.visible && root.largeDemoStageMode === "orbit" && !largeDemoView.use2DTargetMuscle
                        mode: "muscle"
                        gender: String(root.backend?.bodyProfile?.gender ?? "male")
                        primaryMuscles: largeDemoView.primaryMusclesList
                        secondaryMuscles: largeDemoView.secondaryMusclesList
                        surfaceColor: root.colCardElevated
                        outlineColor: root.colSubtext
                        primaryColor: root.colAccent
                        secondaryColor: root.colSecondaryMuscle
                        accentColor: root.colAccentFill
                        textColor: root.colText
                        labelBgColor: root.colCard
                        onMuscleClicked: muscleKey => {
                            if (typeof root.toggleMuscleFilter === "function")
                                root.toggleMuscleFilter(muscleKey)
                        }
                    }

                    ExComp.TargetMuscle2DCanvas {
                        id: largeDemoTargetMuscle2D
                        objectName: "exercisesLargeDemoTargetMuscle2D"
                        anchors.fill: parent
                        anchors.margins: 10
                        visible: largeDemoView.visible && root.largeDemoStageMode === "orbit" && largeDemoView.use2DTargetMuscle
                        anatomyData: ExerciseAnatomyData
                        gender: String(root.backend?.bodyProfile?.gender ?? "male")
                        primaryMuscles: largeDemoView.primaryMusclesList
                        secondaryMuscles: largeDemoView.secondaryMusclesList
                        selectedMuscle: String(root.activeMuscleFilter ?? "")
                        primaryColor: root.colAccent
                        secondaryColor: root.colSecondaryMuscle
                        surfaceColor: root.colCardElevated
                        textColor: root.colText
                        subtextColor: root.colSubtext
                        borderColor: root.colBorder
                        accentForegroundColor: root.colOnAccent
                        onMuscleClicked: muscleKey => {
                            if (typeof root.toggleMuscleFilter === "function")
                                root.toggleMuscleFilter(muscleKey)
                        }
                    }

                    ExComp.BodyOrbitControls {
                        objectName: "exercisesLargeDemoOrbitControls"
                        target: largeDemoOrbitCanvas
                        visible: largeDemoView.visible && root.largeDemoStageMode === "orbit" && !largeDemoView.use2DTargetMuscle
                        z: 12
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 10
                        anchors.rightMargin: 10
                        surfaceColor: root.colCard
                        iconColor: root.colText
                        hoverColor: root.colCardHover
                        accentColor: root.colAccent
                    }
                }

                // Target Muscles, Equipment & Interactive Form Cues Sidebar
                Rectangle {
                    Layout.preferredWidth: largeDemoView.splitRow ? 310 : -1
                    Layout.preferredHeight: largeDemoView.splitRow ? -1 : 210
                    Layout.fillWidth: !largeDemoView.splitRow
                    Layout.fillHeight: largeDemoView.splitRow
                    Layout.minimumWidth: 0
                    radius: Appearance.rounding.small
                    color: root.colCardElevated
                    border.width: 0
                    clip: true

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 10
                        contentWidth: width
                        contentHeight: largeGuidanceCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        ColumnLayout {
                            id: largeGuidanceCol
                            width: parent.width
                            spacing: 10

                            // Target Muscles Legend + Chips
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Target Muscles")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: root.colText
                                    }

                                    Row {
                                        spacing: 6
                                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: root.colAccent }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Primary"); font.pixelSize: 10; color: root.colSubtext }
                                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: root.colSecondaryMuscle }
                                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Secondary"); font.pixelSize: 10; color: root.colSubtext }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 5

                                    Repeater {
                                        model: largeDemoView.primaryMusclesList
                                        delegate: Rectangle {
                                            required property string modelData
                                            radius: 10
                                            implicitHeight: 22
                                            implicitWidth: lpChipTxt.implicitWidth + 14
                                            color: root.colBannerBg
                                            StyledText {
                                                id: lpChipTxt
                                                anchors.centerIn: parent
                                                text: Translation.tr("Primary") + ": " + modelData
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.Medium
                                                color: root.colOnBanner
                                            }
                                        }
                                    }

                                    Repeater {
                                        model: largeDemoView.secondaryMusclesList
                                        delegate: Rectangle {
                                            required property string modelData
                                            radius: 10
                                            implicitHeight: 22
                                            implicitWidth: lsChipTxt.implicitWidth + 14
                                            color: root.colSecondaryBannerBg
                                            StyledText {
                                                id: lsChipTxt
                                                anchors.centerIn: parent
                                                text: Translation.tr("Secondary") + ": " + modelData
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.Medium
                                                color: root.colOnSecondaryBanner
                                            }
                                        }
                                    }
                                }
                            }

                            // Equipment & Profile Meta
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                implicitHeight: largeMetaFlow.implicitHeight + 12
                                radius: 8
                                color: root.colCard

                                Flow {
                                    id: largeMetaFlow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 6
                                    spacing: 12

                                    Column {
                                        spacing: 1
                                        StyledText { text: Translation.tr("Equipment"); font.pixelSize: 10; color: root.colSubtext }
                                        StyledText {
                                            text: String(root.expandedDemoMeta?.equipment || "") || Translation.tr("Body only")
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.DemiBold
                                            color: root.colText
                                        }
                                    }
                                    Column {
                                        visible: String(root.expandedDemoMeta?.force || "").length > 0
                                        spacing: 1
                                        StyledText { text: Translation.tr("Force"); font.pixelSize: 10; color: root.colSubtext }
                                        StyledText { text: String(root.expandedDemoMeta?.force || ""); font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: Font.DemiBold; color: root.colText }
                                    }
                                    Column {
                                        visible: String(root.expandedDemoMeta?.mechanic || "").length > 0
                                        spacing: 1
                                        StyledText { text: Translation.tr("Mechanic"); font.pixelSize: 10; color: root.colSubtext }
                                        StyledText { text: String(root.expandedDemoMeta?.mechanic || ""); font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: Font.DemiBold; color: root.colText }
                                    }
                                    Column {
                                        visible: String(root.expandedDemoMeta?.level || "").length > 0
                                        spacing: 1
                                        StyledText { text: Translation.tr("Level"); font.pixelSize: 10; color: root.colSubtext }
                                        StyledText { text: String(root.expandedDemoMeta?.level || ""); font.pixelSize: Appearance.font.pixelSize.smallest; font.weight: Font.DemiBold; color: root.colText }
                                    }
                                }
                            }

                            // Interactive Form Steps
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 5

                                StyledText {
                                    text: Translation.tr("Form Steps & Cues")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: root.colText
                                }

                                Repeater {
                                    model: largeDemoStage.pins
                                    delegate: RippleButton {
                                        id: stepCueCard
                                        required property var modelData
                                        readonly property bool isActiveStep: largeDemoStage.clampedStepIndex === modelData.index
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        implicitHeight: stepCueRow.implicitHeight + 12
                                        buttonRadius: 8
                                        colBackground: stepCueCard.isActiveStep ? root.colBannerBg : root.colCard
                                        colBackgroundHover: root.colCardHover
                                        onClicked: {
                                            largeDemoStage.activeStepIndex = modelData.index
                                            largeDemoStage.showCues = true
                                        }
                                        contentItem: Item {
                                            implicitHeight: stepCueRow.implicitHeight
                                            RowLayout {
                                                id: stepCueRow
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.margins: 6
                                                spacing: 8

                                                Rectangle {
                                                    Layout.alignment: Qt.AlignTop
                                                    implicitWidth: 20
                                                    implicitHeight: 20
                                                    radius: 10
                                                    color: stepCueCard.isActiveStep ? root.colAccentFill : root.colInputBg
                                                    StyledText {
                                                        anchors.centerIn: parent
                                                        text: String(stepCueCard.modelData.number)
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: stepCueCard.isActiveStep ? root.colOnAccent : root.colText
                                                    }
                                                }

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: String(stepCueCard.modelData.text || "")
                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                    font.weight: stepCueCard.isActiveStep ? Font.DemiBold : Font.Normal
                                                    color: stepCueCard.isActiveStep ? root.colOnBanner : root.colText
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                        }
                                        StyledToolTip { text: Translation.tr("Pause and inspect this movement cue") }
                                    }
                                }
                            }

                            // Personal Tips & Notes from Nexus
                            Rectangle {
                                objectName: "exercisesLargeDemoTipsCard"
                                visible: (root.expandedDemoMeta?.tips?.length ?? 0) > 0
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                implicitHeight: largeTipsCol.implicitHeight + 14
                                radius: 8
                                color: root.colCard

                                ColumnLayout {
                                    id: largeTipsCol
                                    anchors.fill: parent
                                    anchors.margins: 7
                                    spacing: 4

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Tips & Cues")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: root.colText
                                    }

                                    Repeater {
                                        model: root.expandedDemoMeta?.tips ?? []
                                        delegate: StyledText {
                                            required property string modelData
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            wrapMode: Text.WordWrap
                                            text: "• " + modelData
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colSubtext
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
