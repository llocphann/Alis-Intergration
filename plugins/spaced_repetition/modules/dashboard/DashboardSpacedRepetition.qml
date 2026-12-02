pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import "components" as SrComp
import "../../services/SpacedRepetitionPrompts.js" as Prompts
import qs
import qs.services
import qs.services as HostServices
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.abyss.looks

Item {
    id: root
    objectName: "dashboardSpacedRepetition"
    focus: true

    property bool presentationActive: false
    readonly property var _emptyBackend: ({
        cards: [], historyByDay: ({}), retainedStorageFields: ({}),
        ready: false, lookupBusy: false, lastLookupResult: null, errorMessage: "",
        filterCategory: "all", filterLanguage: "all", filterLevel: "all", filterDeck: "all",
        selectedCategory: "all", selectedLanguage: "all", selectedCefrLevel: "all", selectedDeck: "all",
        leechesOnly: false, searchQuery: "", boostMode: "", boostAheadDays: 3,
        studyMode: "matching", smartMixEnabled: true, cardRevealed: false,
        presentationActive: false, interactionLocked: false, canUndoReview: false, boostActive: false,
        options: ({}), analytics: ({ dueCountsByDay: ({}), counts: ({}), decks: [], total: 0, cefrCounts: ({}) }),
        decks: [], totalCount: 0, dueCount: 0, newCount: 0, learningCount: 0, youngCount: 0, matureCount: 0,
        leechCount: 0, vocabCount: 0, knowledgeCount: 0, clozeCount: 0, streakDays: 0, todayReviewedCount: 0,
        retentionRate: 100, averageEase: 250, levelBreakdown: ({}), masteredLevelBreakdown: ({}),
        studyQueue: [], currentCard: null, hasActiveCard: false, currentIntervals: ({}), filteredLibraryCards: [],
        getYearHeatmap: function() { return { weeks: [] } },
        refreshClock: function() {},
        ensureLoaded: function() {},
        formatMorphology: function() { return "" },
        analyzeDraft: function() { return ({}) },
        renderClozeFront: function() { return "" },
        buildMatchingRound: function() { return { pairs: [] } },
        previewQuickText: function() { return [] }
    })
    property var backend: ((HostServices.AlisIntergration?.spacedRepetitionEnabled ?? false)
        ? (HostServices.AlisIntergration?.spacedRepetition ?? HostServices.AlisIntergration?.session?.spacedRepetition)
        : (HostServices.AlisIntergration?.spacedRepetition ?? HostServices.AlisIntergration?.session?.spacedRepetition ?? HostServices.SpacedRepetition))
        ?? _emptyBackend

    property bool _captureLoaded: false
    property bool _libraryLoaded: false
    property bool _matchingViewLoaded: false
    property bool _singleCardViewLoaded: false
    property bool _clozeViewLoaded: false
    property bool _mcViewLoaded: false
    property bool _revealedViewLoaded: false
    property var clozeInputField: null
    property var matchingLinesCanvas: null
    property var librarySearchField: null
    property var composerFrontField: null
    property var composerBackField: null
    property var composerExampleField: null
    property var composerDeckField: null
    property var composerPhoneticsField: null
    property var composerPosField: null
    property var composerCefrField: null
    property var composerSynonymsField: null
    property var composerAntonymsField: null
    property var bulkInputArea: null

    // Sub-navigation: "study" | "capture" | "library"
    property string subTab: "study"
    property alias activeSubTab: root.subTab
    property var editingLibraryCard: null
    property string _armedCardId: ""
    property string _armedCardAction: ""
    property string librarySearch: ""
    onLibrarySearchChanged: {
        if (root.backend && root.backend.searchQuery !== root.librarySearch)
            root.backend.searchQuery = root.librarySearch
        if (librarySearchField && librarySearchField.text !== root.librarySearch)
            librarySearchField.text = root.librarySearch
    }
    property bool libraryLeechesOnly: false

    // Study session UI state
    property bool answerRevealed: false
    onAnswerRevealedChanged: {
        root.syncLazyLoaderFlags()
        if (root.backend && root.backend.cardRevealed !== root.answerRevealed)
            root.backend.cardRevealed = root.answerRevealed
        if (root.answerRevealed && clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
        if (root.presentationActive && root.visible && root.subTab === "study")
            root.focusPrimarySurface()
    }
    readonly property bool isMatchingMode: root.backend.studyMode === "matching"
    readonly property bool isMultipleChoiceMode: root.backend.studyMode === "mc"
    readonly property bool isClozeMode: root.backend.studyMode === "cloze"
    onIsMatchingModeChanged: root.syncLazyLoaderFlags()
    onIsMultipleChoiceModeChanged: root.syncLazyLoaderFlags()
    onIsClozeModeChanged: root.syncLazyLoaderFlags()

    function syncLazyLoaderFlags(): void {
        if (root.subTab === "capture")
            root._captureLoaded = true
        else if (root.subTab === "library")
            root._libraryLoaded = true
        if (root.isMatchingMode) {
            root._matchingViewLoaded = true
        } else {
            root._singleCardViewLoaded = true
            if (root.isClozeMode)
                root._clozeViewLoaded = true
            if (root.isMultipleChoiceMode)
                root._mcViewLoaded = true
            if (root.answerRevealed)
                root._revealedViewLoaded = true
        }
    }
    readonly property bool showStudyArenaCard: root.backend.hasActiveCard
        || (root.isMatchingMode && (root._matchingRoundActive || root.matchingRoundComplete) && root.matchingLeftWords.length > 0)
    property var multipleChoiceOptions: []
    property int pendingChoiceIndex: -1
    property int selectedChoiceIndex: -1
    property var matchingLeftWords: []
    property var matchingRightDefs: []
    property int selectedMatchingLeftIndex: -1
    property int selectedMatchingRightIndex: -1
    property int mismatchLeftIndex: -1
    property int mismatchRightIndex: -1
    property bool matchingRoundComplete: false
    property int matchingMatchedCount: 0
    property bool _matchingRoundActive: false
    property bool _suppressMatchingQueueSync: false
    property bool _submittingReview: false
    property string _activeStudyCardId: ""
    property string typedClozeAttempt: ""
    property string clozeCheckState: "" // "" | "exact" | "close" | "miss"
    property string statusBannerText: ""

    readonly property bool backendSessionActive: root.presentationActive && root.visible
    readonly property bool studyInteractionInProgress: root.backendSessionActive
        && root.subTab === "study"
        && (root.answerRevealed
            || root.pendingChoiceIndex >= 0
            || root.typedClozeAttempt.length > 0
            || (root.isMatchingMode && root.matchingMatchedCount > 0 && !root.matchingRoundComplete))

    function syncBackendActivityFlags(): void {
        if (!root.backend) return
        if (root.backend.presentationActive !== undefined && root.backend.presentationActive !== root.backendSessionActive)
            root.backend.presentationActive = root.backendSessionActive
        if (root.backend.interactionLocked !== undefined && root.backend.interactionLocked !== root.studyInteractionInProgress)
            root.backend.interactionLocked = root.studyInteractionInProgress
    }

    onBackendChanged: {
        root.syncBackendActivityFlags()
        if (!root.backend)
            return
        if (typeof root.backend.ensureLoaded === "function" && (root.presentationActive || root.visible))
            root.backend.ensureLoaded()
        root._activeStudyCardId = String(root.backend?.currentCard?.id ?? "")
        if (root.isMultipleChoiceMode || root.isClozeMode)
            root.rebuildMultipleChoiceOptions()
        if (root.isMatchingMode)
            root.rebuildMatchingRound()
    }
    onBackendSessionActiveChanged: {
        root.syncBackendActivityFlags()
        if (!root.backendSessionActive) {
            autoLookupTimer.stop()
            matchingMismatchTimer.stop()
            matchingLinesRepaintTimer.stop()
        }
    }
    onStudyInteractionInProgressChanged: root.syncBackendActivityFlags()

    Timer {
        id: matchingMismatchTimer
        interval: 420
        repeat: false
        onTriggered: {
            root.mismatchLeftIndex = -1
            root.mismatchRightIndex = -1
            root.requestMatchingLinesRepaint()
        }
    }

    Timer {
        id: matchingLinesRepaintTimer
        interval: 32
        repeat: false
        onTriggered: {
            if (matchingLinesCanvas)
                matchingLinesCanvas.requestPaint()
        }
    }

    function requestMatchingLinesRepaint(): void {
        if (matchingLinesCanvas)
            matchingLinesCanvas.requestPaint()
        matchingLinesRepaintTimer.restart()
    }

    // Smart Composer state
    property string composerCategory: "vocabulary"
    property string composerLanguage: ""
    property string composerDeck: ""
    property string composerFront: ""
    property string composerBack: ""
    property string composerExample: ""
    property string composerPhonetics: ""
    property string composerPos: ""
    property string composerGender: ""
    property string composerPlural: ""
    property string composerCefrOverride: ""
    property string composerSynonyms: ""
    property string composerAntonyms: ""
    property string composerNotes: ""
    property bool composerShowManualOverrides: false
    property bool composerBackUserEdited: false
    property bool composerExampleUserEdited: false
    property string bulkInputText: ""
    property bool bulkShowSyntaxGuide: false

    // Study-Tracker Analytics & Activity Heatmap column state
    property string analyticsScope: "week" // "today" | "week" | "month" | "total"
    property bool consistencySettingsOpen: false
    property int heatmapYear: (new Date()).getFullYear()
    property var hoveredHeatmapCell: null
    property string hoveredCefrLevel: ""
    readonly property var currentHeatmapData: {
        const currentYear = (new Date()).getFullYear()
        if (root.heatmapYear === currentYear && root.backend?.analytics?.heatmap)
            return root.backend.analytics.heatmap
        if (root.backend && typeof root.backend.getYearHeatmap === "function")
            return root.backend.getYearHeatmap(root.heatmapYear)
        return root.backend?.analytics?.heatmap ?? ({ year: root.heatmapYear, weeks: [], maxReviewed: 1, activeDays: 0, totalReviewedYear: 0 })
    }
    readonly property var activeScopeStats: {
        const scoped = root.backend?.analytics?.scopedStats
        if (!scoped) return ({ reviewed: 0, passed: 0, newStudied: 0, retention: 100, activeDays: 0 })
        return scoped[root.analyticsScope] ?? scoped.week ?? ({ reviewed: 0, passed: 0, newStudied: 0, retention: 100, activeDays: 0 })
    }
    readonly property var upcomingForecast7d: {
        const dueByDay = root.backend?.analytics?.dueCountsByDay ?? ({})
        const dueToday = Number(root.backend?.analytics?.dueToday ?? 0)
        const now = new Date(root.backend?._sessionClockMs ?? Date.now())
        const dayNames = ["S", "M", "T", "W", "T", "F", "S"]
        const days = []
        let maxCount = 1
        let total7d = 0
        for (let i = 0; i < 7; i++) {
            const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i)
            const y = d.getFullYear()
            const m = String(d.getMonth() + 1).padStart(2, "0")
            const day = String(d.getDate()).padStart(2, "0")
            const key = `${y}-${m}-${day}`
            const cnt = i === 0 ? dueToday : Math.max(0, Number(dueByDay[key] ?? 0))
            if (cnt > maxCount) maxCount = cnt
            total7d += cnt
            days.push({
                label: i === 0 ? "Now" : dayNames[d.getDay()],
                dateStr: key,
                count: cnt,
                isToday: i === 0
            })
        }
        return { days: days, maxCount: maxCount, total7d: total7d }
    }

    function relativeLuminance(c): real {
        if (!c) return 0
        const chan = v => {
            const x = Math.max(0, Math.min(1, Number(v) || 0))
            return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * chan(c.r) + 0.7152 * chan(c.g) + 0.0722 * chan(c.b)
    }

    readonly property color _heatFutureColor: ColorUtils.applyAlpha(Appearance.colors.colLayer2Base, 0.22)
    readonly property color _heatEmptyColor: ColorUtils.tonalStep(root.colAnalyticsSubBoxBg, root.tonalDir * 0.014, 1.04)
    readonly property color _heatLevel1Color: ColorUtils.mix(root.colAnalyticsSubBoxBg, Appearance.colors.colPrimary, 0.68)
    readonly property color _heatLevel2Color: ColorUtils.mix(root.colAnalyticsSubBoxBg, Appearance.colors.colPrimary, 0.46)
    readonly property color _heatLevel3Color: ColorUtils.mix(root.colAnalyticsSubBoxBg, Appearance.colors.colPrimary, 0.24)
    readonly property color _heatLevel4Color: Appearance.colors.colPrimary

    function heatmapCellColor(cell): color {
        if (!cell || !cell.inYear) return "transparent"
        if (cell.isFuture) return root._heatFutureColor
        const lvl = Number(cell.level) || 0
        if (lvl <= 0) return root._heatEmptyColor
        if (lvl === 1) return root._heatLevel1Color
        if (lvl === 2) return root._heatLevel2Color
        if (lvl === 3) return root._heatLevel3Color
        return root._heatLevel4Color
    }

    readonly property bool abyss: Config.options?.panelFamily === "abyss"
    readonly property bool alisEverywhere: Appearance.alisEverywhere
    readonly property bool auroraEverywhere: Appearance.auroraEverywhere

    // Anchor Layer 1 directly on Home Dashboard card color (DashCard / colLayer1Base)
    // and gently lift nested tiers by ~2.0% HSL so inner layers stay cohesive and restful.
    readonly property color colCardBase: ColorUtils.applyAlpha(
        Qt.color(Appearance.colors.colLayer1Base).valid
            ? Appearance.colors.colLayer1Base
            : Appearance.colors.colLayer0Base,
        1.0
    )
    readonly property bool isDarkSurface: Appearance.m3colors.darkmode
        || ColorUtils.relativeLuminance(root.colCardBase) < 0.35
    // Step lighter while headroom exists; subtly step deeper on near-white canvases
    readonly property real tonalDir: Qt.color(root.colCardBase).hslLightness > 0.86 ? -1 : 1

    // Layer 1 (main cards): matches Home Dashboard DashCard (AbyssStyle.contentLayer / colLayer1)
    readonly property color colSurface: abyss
        ? AbyssStyle.contentLayer
        : Appearance.angelEverywhere ? Appearance.angel.colGlassCard
        : alisEverywhere ? Appearance.alis.colLayer1
        : auroraEverywhere ? Appearance.aurora.colSubSurface
        : Appearance.colors.colLayer1
    // Layer 3+ (elevated options, chips, composer inputs): +5.2% HSL from Home Dashboard card base
    readonly property color colSurfaceElevated: abyss
        ? ColorUtils.applyAlpha(ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.052, 1.08), Math.max(0.92, root.colSurface.a))
        : Appearance.angelEverywhere ? Appearance.angel.colGlassCardHover
        : alisEverywhere ? Appearance.alis.colLayer2
        : ColorUtils.applyAlpha(ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.052, 1.08), Math.max(0.92, root.colSurface.a))
    // Layer 4 (hover & micro-badges inside elevated boxes): +7.4% HSL
    readonly property color colBoxHover: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.074, 1.10),
        Math.max(0.95, root.colSurface.a)
    )
    readonly property color colActivePillInk: ColorUtils.ensureReadable(
        Appearance.colors.colOnPrimary,
        Appearance.colors.colPrimary,
        5.0
    )
    // Stepped flat tonal layers for Analytics column:
    // colAnalyticsColumnBg (Layer 1) <= colAnalyticsCardBg (Layer 2) <= colAnalyticsSubBoxBg (Layer 3) < colSurfaceElevated
    readonly property color colAnalyticsColumnBg: ColorUtils.applyAlpha(
        root.colCardBase,
        root.colSurface.a
    )
    readonly property color colAnalyticsCardBg: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.020, 1.04),
        root.colSurface.a
    )
    readonly property color colAnalyticsSubBoxBg: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.040, 1.07),
        root.colSurface.a
    )
    readonly property color colAnalyticsBorder: ColorUtils.applyAlpha(
        Appearance.colors.colOutlineVariant,
        0.24
    )
    readonly property color colBorder: ColorUtils.applyAlpha(
        ColorUtils.tonalStep(root.colCardBase, root.tonalDir * 0.22, 1.10),
        0.07
    )
    readonly property color colText: abyss
        ? (Appearance.m3colors.darkmode ? AbyssStyle.textColor : "#000000")
        : Appearance.angelEverywhere ? Appearance.angel.colText
        : alisEverywhere ? Appearance.alis.colText
        : Appearance.colors.colOnLayer0
    readonly property color colSubtext: abyss
        ? (Appearance.m3colors.darkmode ? AbyssStyle.textColorMuted : Qt.alpha("#000000", 0.66))
        : Appearance.angelEverywhere ? Appearance.angel.colTextSecondary
        : alisEverywhere ? Appearance.alis.colTextSecondary
        : Appearance.colors.colSubtext

    readonly property var draftPreview: root.subTab === "capture"
        ? root.backend.analyzeDraft({
            front: root.composerFront,
            example: root.composerExampleUserEdited ? root.composerExample : "",
            category: root.composerCategory,
            language: root.composerLanguage || (root.backend.options?.defaultLanguage ?? "en"),
            deck: root.composerDeck,
            phonetics: root.composerPhonetics,
            pos: root.composerPos,
            gender: root.composerGender,
            plural: root.composerPlural,
            cefrLevel: root.composerCefrOverride,
            lookupSnapshot: root.backend.lastLookupResult,
            synonyms: root.composerSynonyms.trim().length > 0
                ? root.composerSynonyms.split(",").map(s => s.trim()).filter(Boolean)
                : null,
            antonyms: root.composerAntonyms.trim().length > 0
                ? root.composerAntonyms.split(",").map(s => s.trim()).filter(Boolean)
                : null
        })
        : null
    readonly property string draftAutoCefr: String(root.draftPreview?.cefrLevel ?? "")
    onDraftPreviewChanged: root.applyAutoSuggestionsFromDraft()

    readonly property var bulkPreviewCards: root.subTab === "capture" && root.bulkInputText.trim().length > 0
        ? root.backend.previewQuickText(
            root.bulkInputText,
            root.composerDeck.trim(),
            root.composerLanguage || (root.backend.options?.defaultLanguage ?? "en"),
            root.composerCategory || "vocabulary"
        )
        : []

    readonly property var filteredLibraryCards: {
        if (root.subTab !== "library")
            return []
        const q = String(root.librarySearch || root.backend.searchQuery || "").trim().toLowerCase()
        const onlyLeeches = root.libraryLeechesOnly || root.backend.leechesOnly
        const bq = String(root.backend.searchQuery ?? "").trim().toLowerCase()
        if (q === bq && Boolean(onlyLeeches) === Boolean(root.backend.leechesOnly)
                && Array.isArray(root.backend.filteredLibraryCards)) {
            return root.backend.filteredLibraryCards
        }
        const list = root.backend.cards ?? []
        const cat = String(root.backend.selectedCategory ?? "all").toLowerCase()
        const lang = String(root.backend.selectedLanguage ?? "all").toLowerCase()
        const cefr = String(root.backend.selectedCefrLevel ?? "all").toUpperCase()
        const deck = root.backend.selectedDeck
        const leechThresh = root.backend.options?.leechThreshold ?? 6
        return list.filter(card => {
            if (!card) return false
            if (cat !== "all" && card.category !== cat) return false
            if (lang !== "all" && card.language !== lang) return false
            if (cefr !== "ALL" && String(card.cefrLevel ?? "").toUpperCase() !== cefr) return false
            if (deck !== "all" && card.deck !== deck) return false
            if (onlyLeeches && !card.isLeech && (Number(card.lapses) || 0) < leechThresh) return false
            if (!q.length) return true
            let hay = card._searchHay
            if (typeof hay !== "string") {
                hay = `${card.term ?? ""} ${card.front ?? ""} ${card.meaning ?? ""} ${card.back ?? ""} ${card.definitionEn ?? ""} ${card.meaningVi ?? ""} ${card.example ?? ""} ${card.cefrLevel ?? ""} ${card.deck ?? ""} ${card.notes ?? ""} ${card.morphologyText ?? ""} ${(card.collocations ?? []).join(" ")}`.toLowerCase()
                try {
                    Object.defineProperty(card, "_searchHay", { value: hay, enumerable: false, configurable: true })
                } catch (e) {}
            }
            return hay.includes(q)
        })
    }

    function formatCardMorphology(card): string {
        if (!card) return ""
        if (typeof card.morphologyText === "string" && card.morphologyText.trim().length > 0)
            return card.morphologyText.trim()
        return root.backend.formatMorphology(card)
    }

    function escapeHtml(raw): string {
        return String(raw ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
    }

    function maskedStudyText(raw, card, revealed = false): string {
        return Prompts.maskAnswer(raw, card, revealed)
    }

    function maskedClozeMeaningCue(card): string {
        const raw = String(card?.back || card?.definitionEn || card?.meaning || "")
        return root.maskedStudyText(raw, card, root.answerRevealed)
    }

    function formatContextExampleRich(card, revealed): string {
        if (!card) return ""
        const rawCloze = String(card.clozeText || card.example || "").trim()
        if (!rawCloze.length) return ""
        const highlightColor = "#38bdf8"
        const maskColor = "#94a3b8"
        if (/\{\{c\d+::/.test(rawCloze)) {
            if (revealed) {
                const escaped = root.escapeHtml(rawCloze)
                return escaped.replace(/\{\{c\d+::([^:}]+)(?:::([^}]+))?\}\}/g, (_, answer) => {
                    return `<b><font color="${highlightColor}"><u>${answer.trim()}</u></font></b>`
                })
            }
            const parts = rawCloze.split(/(\{\{c\d+::[^}]+\}\})/g)
            return parts.map(part => {
                const m = part.match(/^\{\{c\d+::([^:}]+)(?:::([^}]+))?\}\}$/)
                if (m) {
                    let safeHint = m[2] ? m[2].trim() : ""
                    if (safeHint.includes("—"))
                        safeHint = safeHint.split("—")[0].trim()
                    else if (safeHint.includes(" - "))
                        safeHint = safeHint.split(" - ")[0].trim()
                    if (safeHint && Prompts.containsAnswerForm(safeHint, card))
                        safeHint = ""
                    const label = safeHint ? `[ ${root.escapeHtml(safeHint)} ]` : "[ ... ]"
                    return `<b><font color="${maskColor}">${label}</font></b>`
                }
                const maskedSeg = Prompts.maskAnswer(part, card, false)
                return root.escapeHtml(maskedSeg).replace(/\[\.\.\.\]/g, `<b><font color="${maskColor}">[ ... ]</font></b>`)
            }).join("")
        }
        if (!revealed) {
            const maskedPlain = Prompts.maskAnswer(String(card.example || rawCloze), card, false)
            return root.escapeHtml(maskedPlain).replace(/\[\.\.\.\]/g, `<b><font color="${maskColor}">[ ... ]</font></b>`)
        }
        const plain = root.escapeHtml(card.example || rawCloze)
        const term = String(card.headword || card.term || card.front || "").replace(/^(der|die|das|sich)\s+/i, "").trim()
        if (!term.length) return plain
        const escTerm = term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
        const re = new RegExp(`(\\b${escTerm}[a-zA-ZäöüÄÖÜß]{0,3}\\b)`, "gi")
        return plain.replace(re, `<b><font color="${highlightColor}"><u>$1</u></font></b>`)
    }

    function parseCollocation(raw): var {
        const clean = String(raw ?? "").replace(/\*+/g, "").trim()
        if (!clean.length) return { phrase: "", gloss: "" }
        const sepMatch = clean.match(/^(.+?)\s+(?:—|–|-)\s+(.+)$/)
        if (sepMatch) {
            return {
                phrase: sepMatch[1].trim(),
                gloss: sepMatch[2].trim()
            }
        }
        return { phrase: clean, gloss: "" }
    }

    function cefrColor(level): color {
        switch (String(level ?? "").toUpperCase()) {
        case "A1": return "#10b981"
        case "A2": return "#84cc16"
        case "B1": return "#eab308"
        case "B2": return "#f97316"
        case "C1": return "#f43f5e"
        case "C2": return "#a855f7"
        default: return Appearance.colors.colPrimary
        }
    }

    function genderColor(article): color {
        const lower = String(article ?? "").toLowerCase()
        if (lower === "der") return "#3b82f6"
        if (lower === "die") return "#ec4899"
        if (lower === "das") return "#10b981"
        return Appearance.colors.colPrimary
    }

    function languageLabel(code): string {
        if (code === "en") return "EN"
        if (code === "de") return "DE"
        if (code === "general") return Translation.tr("General")
        return String(code ?? "").toUpperCase()
    }

    function formatPosLabel(posCode): string {
        const p = String(posCode ?? "").trim().toLowerCase()
        if (p === "noun" || p === "n") return Translation.tr("Noun")
        if (p === "verb" || p === "v") return Translation.tr("Verb")
        if (p === "adj" || p === "adjective") return Translation.tr("Adjective")
        if (p === "adv" || p === "adverb") return Translation.tr("Adverb")
        if (p === "phrase") return Translation.tr("Phrase")
        if (p === "idiom") return Translation.tr("Idiom")
        if (p === "word") return Translation.tr("Term")
        return p.length > 0 ? (p.charAt(0).toUpperCase() + p.slice(1)) : ""
    }

    function storeBrowserState(): void {
        GlobalStates.dashboardSpacedRepetitionBrowser = {
            subTab: root.subTab,
            studyMode: root.backend.studyMode,
            smartMixEnabled: root.backend.smartMixEnabled,
            category: root.backend.selectedCategory,
            language: root.backend.selectedLanguage,
            cefrLevel: root.backend.selectedCefrLevel,
            deck: root.backend.selectedDeck
        }
    }

    function restoreBrowserState(): void {
        const saved = GlobalStates.dashboardSpacedRepetitionBrowser
        if (!saved || typeof saved !== "object") return
        if (typeof saved.subTab === "string" && ["study", "capture", "library"].includes(saved.subTab))
            root.subTab = saved.subTab
        if (typeof saved.smartMixEnabled === "boolean")
            root.backend.smartMixEnabled = saved.smartMixEnabled
        if (typeof saved.category === "string")
            root.backend.selectedCategory = saved.category
        if (typeof saved.language === "string")
            root.backend.selectedLanguage = saved.language
        if (typeof saved.cefrLevel === "string")
            root.backend.selectedCefrLevel = saved.cefrLevel
        if (typeof saved.deck === "string")
            root.backend.selectedDeck = saved.deck
        if (typeof saved.studyMode === "string") {
            const norm = typeof root.backend.normalizeStudyMode === "function"
                ? root.backend.normalizeStudyMode(saved.studyMode)
                : saved.studyMode
            if (["matching", "mc", "cloze", "flashcard"].includes(norm)) {
                const queueLen = root.backend.studyQueue?.length ?? 0
                const shouldRollSmart = root.backend.smartMixEnabled && typeof root.backend.rollNextStudyMode === "function" && (
                    (norm === "flashcard" && queueLen > 1)
                    || (norm === "matching" && queueLen > 0 && queueLen < 5)
                )
                if (shouldRollSmart) {
                    root.backend.rollNextStudyMode()
                } else {
                    root.backend.studyMode = norm
                }
            }
        }
    }

    function rebuildMatchingRound(): void {
        if (!root.backend || typeof root.backend.buildMatchingRound !== "function") {
            root.matchingLeftWords = []
            root.matchingRightDefs = []
            root.selectedMatchingLeftIndex = -1
            root.selectedMatchingRightIndex = -1
            root.mismatchLeftIndex = -1
            root.mismatchRightIndex = -1
            root.matchingRoundComplete = false
            root.matchingMatchedCount = 0
            root._matchingRoundActive = false
            root.requestMatchingLinesRepaint()
            return
        }
        const round = root.backend.buildMatchingRound()
        root.matchingLeftWords = Array.from(round?.leftWords ?? [])
        root.matchingRightDefs = Array.from(round?.rightDefs ?? [])
        root.selectedMatchingLeftIndex = -1
        root.selectedMatchingRightIndex = -1
        root.mismatchLeftIndex = -1
        root.mismatchRightIndex = -1
        root.matchingRoundComplete = false
        root.matchingMatchedCount = 0
        root._matchingRoundActive = root.matchingLeftWords.length > 0
        root.requestMatchingLinesRepaint()
    }

    function selectMatchingLeft(index: int): bool {
        if (!root.isMatchingMode || root.matchingRoundComplete) return false
        if (index < 0 || index >= root.matchingLeftWords.length) return false
        const wordItem = root.matchingLeftWords[index]
        if (!wordItem || wordItem.matched) return false
        matchingMismatchTimer.stop()
        root.mismatchLeftIndex = -1
        root.mismatchRightIndex = -1
        root.selectedMatchingLeftIndex = (root.selectedMatchingLeftIndex === index ? -1 : index)
        if (root.selectedMatchingLeftIndex >= 0 && root.selectedMatchingRightIndex >= 0) {
            root.evaluateMatchingSelection(root.selectedMatchingLeftIndex, root.selectedMatchingRightIndex)
        }
        root.requestMatchingLinesRepaint()
        root.focusPrimarySurface()
        return true
    }

    function selectMatchingRight(index: int): bool {
        if (!root.isMatchingMode || root.matchingRoundComplete) return false
        if (index < 0 || index >= root.matchingRightDefs.length) return false
        const defItem = root.matchingRightDefs[index]
        if (!defItem || defItem.matched) return false
        matchingMismatchTimer.stop()
        root.mismatchLeftIndex = -1
        root.mismatchRightIndex = -1
        root.selectedMatchingRightIndex = (root.selectedMatchingRightIndex === index ? -1 : index)
        if (root.selectedMatchingLeftIndex >= 0 && root.selectedMatchingRightIndex >= 0) {
            root.evaluateMatchingSelection(root.selectedMatchingLeftIndex, root.selectedMatchingRightIndex)
        }
        root.requestMatchingLinesRepaint()
        root.focusPrimarySurface()
        return true
    }

    function evaluateMatchingSelection(leftIdx: int, rightIdx: int): bool {
        if (leftIdx < 0 || leftIdx >= root.matchingLeftWords.length) return false
        if (rightIdx < 0 || rightIdx >= root.matchingRightDefs.length) return false
        const leftItem = root.matchingLeftWords[leftIdx]
        const rightItem = root.matchingRightDefs[rightIdx]
        if (!leftItem || !rightItem || leftItem.matched || rightItem.matched) return false

        const isMatch = !rightItem.isDistractor && String(rightItem.targetCardId) === String(leftItem.id)
        if (isMatch) {
            const nextLeft = root.matchingLeftWords.slice()
            nextLeft[leftIdx] = Object.assign({}, leftItem, { matched: true })
            const nextRight = root.matchingRightDefs.slice()
            nextRight[rightIdx] = Object.assign({}, rightItem, { matched: true })
            root.matchingLeftWords = nextLeft
            root.matchingRightDefs = nextRight
            root.selectedMatchingLeftIndex = -1
            root.selectedMatchingRightIndex = -1
            root.mismatchLeftIndex = -1
            root.mismatchRightIndex = -1

            if (leftItem.inQueue && root.backend && typeof root.backend.rateCardById === "function") {
                const mistakes = Number(leftItem.mistakeCount) || 0
                const srsRating = mistakes <= 1 ? "good" : (mistakes === 2 ? "hard" : "again")
                root._suppressMatchingQueueSync = true
                root.backend.rateCardById(leftItem.id, srsRating, false)
                root._suppressMatchingQueueSync = false
            }

            const matchedNow = nextLeft.filter(w => w && w.matched).length
            root.matchingMatchedCount = matchedNow
            if (matchedNow >= nextLeft.length && nextLeft.length > 0) {
                root.matchingRoundComplete = true
                root._matchingRoundActive = false
            }
            root.requestMatchingLinesRepaint()
            return true
        } else {
            const nextLeft = root.matchingLeftWords.slice()
            nextLeft[leftIdx] = Object.assign({}, leftItem, {
                mistakeCount: (Number(leftItem.mistakeCount) || 0) + 1
            })
            root.matchingLeftWords = nextLeft
            root.selectedMatchingLeftIndex = -1
            root.selectedMatchingRightIndex = -1
            root.mismatchLeftIndex = leftIdx
            root.mismatchRightIndex = rightIdx
            matchingMismatchTimer.restart()
            root.requestMatchingLinesRepaint()
            return false
        }
    }

    function finishMatchingRound(): void {
        root._matchingRoundActive = false
        root.matchingRoundComplete = false
        if (root.backend && root.backend.smartMixEnabled && typeof root.backend.rollNextStudyMode === "function") {
            root.backend.rollNextStudyMode()
        }
        root.resetCardInteraction(true)
    }

    function toMultipleChoiceOption(c, targetId): var {
        if (!c) return null
        return {
            id: String(c.id ?? ""),
            front: String(c.front || c.headword || c.term || ""),
            headword: String(c.headword || c.term || c.front || ""),
            gender: String(c.gender || c.article || ""),
            phonetics: String(c.phonetics || c.phonetic || ""),
            pos: String(c.pos || ""),
            cefrLevel: String(c.cefrLevel || c.level || ""),
            definitionEn: String(c.definitionEn || c.back || c.meaning || ""),
            meaningVi: String(c.meaningVi || ""),
            isCorrect: String(c.id ?? "") === String(targetId ?? "")
        }
    }

    function rebuildMultipleChoiceOptions(): void {
        const target = root.backend?.currentCard
        if (!target) {
            root.multipleChoiceOptions = []
            root.selectedChoiceIndex = -1
            return
        }
        const allCards = root.backend?.cards ?? []
        const deckLen = Number(allCards.length) || 0
        const normPos = rawP => {
            const s = String(rawP ?? "").trim().toLowerCase()
            if (s === "adj") return "adjective"
            if (s === "adv") return "adverb"
            return s
        }
        const targetId = String(target.id ?? "")
        const targetPos = normPos(target.pos)
        const correctOption = root.toMultipleChoiceOption(target, targetId)
        const usedFronts = [correctOption.front.trim().toLowerCase()]
        const usedDefs = [correctOption.definitionEn.trim().toLowerCase()]
        const usedCues = [Prompts.visibleDefinitionKey(correctOption.definitionEn, correctOption)]

        const shuffle = arr => {
            const copy = arr.slice()
            for (let i = copy.length - 1; i > 0; i--) {
                const j = Math.floor(Math.random() * (i + 1))
                const tmp = copy[i]
                copy[i] = copy[j]
                copy[j] = tmp
            }
            return copy
        }

        const distractors = []
        const tryAddDistractor = cand => {
            if (!cand || distractors.length >= 3) return false
            const cid = String(cand.id ?? "")
            if (cid === targetId) return false
            const option = root.toMultipleChoiceOption(cand, targetId)
            const f = option.front.trim()
            const d = option.definitionEn.trim()
            if (!f.length || !d.length) return false
            const fKey = f.toLowerCase()
            const dKey = d.toLowerCase()
            if (usedFronts.includes(fKey) || usedDefs.includes(dKey)) return false
            if (Prompts.containsAnswerForm(f, target) || Prompts.containsAnswerForm(d, target)) return false
            const cue = Prompts.visibleDefinitionKey(d, option)
            if (usedCues.includes(cue)) return false
            usedFronts.push(fKey)
            usedDefs.push(dKey)
            usedCues.push(cue)
            distractors.push(option)
            return true
        }

        if (deckLen > 32) {
            if (targetPos.length > 0) {
                for (let p = 0; p < 64 && distractors.length < 3; p++) {
                    const cand = allCards[Math.floor(Math.random() * deckLen)]
                    if (cand
                            && cand.category === target.category
                            && cand.language === target.language
                            && normPos(cand.pos) === targetPos) {
                        tryAddDistractor(cand)
                    }
                }
            }
            for (let p = 0; p < 48 && distractors.length < 3; p++) {
                const cand = allCards[Math.floor(Math.random() * deckLen)]
                if (cand && cand.category === target.category && cand.language === target.language)
                    tryAddDistractor(cand)
            }
            for (let p = 0; p < 24 && distractors.length < 3; p++) {
                tryAddDistractor(allCards[Math.floor(Math.random() * deckLen)])
            }
        }

        if (distractors.length < 3) {
            const samePosLangCat = []
            const sameLangAndCat = []
            const sameCat = []
            const others = []
            for (let i = 0; i < deckLen; i++) {
                const c = allCards[i]
                if (!c || String(c.id ?? "") === targetId) continue
                const f = String(c.front || c.headword || c.term || "").trim()
                const d = String(c.definitionEn || c.back || c.meaning || "").trim()
                if (!f.length || !d.length) continue
                if (c.category === target.category && c.language === target.language) {
                    if (targetPos.length > 0 && normPos(c.pos) === targetPos)
                        samePosLangCat.push(c)
                    else
                        sameLangAndCat.push(c)
                } else if (c.category === target.category) {
                    sameCat.push(c)
                } else {
                    others.push(c)
                }
            }
            const fallbackDistractors = [
                { id: "fallback-1", front: "ubiquitous", headword: "ubiquitous", pos: "adj", cefrLevel: "C1", definitionEn: "present, appearing, or found everywhere", meaningVi: "phổ biến khắp nơi" },
                { id: "fallback-2", front: "ephemeral", headword: "ephemeral", pos: "adj", cefrLevel: "C1", definitionEn: "lasting for a very short time", meaningVi: "phù du, chóng tàn" },
                { id: "fallback-3", front: "resilient", headword: "resilient", pos: "adj", cefrLevel: "B2", definitionEn: "able to recover quickly from difficult conditions", meaningVi: "kiên cường, phục hồi nhanh" },
                { id: "fallback-4", front: "alleviate", headword: "alleviate", pos: "verb", cefrLevel: "C1", definitionEn: "to make suffering or a problem less severe", meaningVi: "làm dịu bớt, giảm nhẹ" }
            ]
            const candidatePool = [
                ...shuffle(samePosLangCat),
                ...shuffle(sameLangAndCat),
                ...shuffle(sameCat),
                ...shuffle(others),
                ...shuffle(fallbackDistractors)
            ]
            for (const cand of candidatePool) {
                if (distractors.length >= 3) break
                tryAddDistractor(cand)
            }
        }

        const combined = shuffle([correctOption, ...distractors])
        root.pendingChoiceIndex = -1
        root.selectedChoiceIndex = -1
        root.multipleChoiceOptions = combined
    }

    function stageMultipleChoiceOption(index): bool {
        if (!root.isMultipleChoiceMode || root.answerRevealed) return false
        if (index < 0 || index >= root.multipleChoiceOptions.length) return false
        root.pendingChoiceIndex = index
        root.focusPrimarySurface()
        return true
    }

    function selectMultipleChoiceOption(index): void {
        if (index < 0 || index >= root.multipleChoiceOptions.length) return
        root.pendingChoiceIndex = index
        root.selectedChoiceIndex = index
        root.answerRevealed = true
        root.focusPrimarySurface()
    }

    function selectClozeChoice(index: int): bool {
        if (!root.isClozeMode || root.answerRevealed) return false
        if (index < 0 || index >= root.multipleChoiceOptions.length) return false
        if (clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
        const opt = root.multipleChoiceOptions[index]
        const chosenTerm = String(opt?.headword || opt?.front || "").trim()
        root.pendingChoiceIndex = index
        root.selectedChoiceIndex = index
        root.typedClozeAttempt = chosenTerm
        if (clozeInputField && clozeInputField.text !== chosenTerm)
            clozeInputField.text = chosenTerm
        root.checkClozeAttempt()
        return true
    }

    function resetCardInteraction(forceRebuildMatching = false): void {
        if (clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
        root._activeStudyCardId = String(root.backend?.currentCard?.id ?? "")
        root.answerRevealed = false
        root.pendingChoiceIndex = -1
        root.selectedChoiceIndex = -1
        root.typedClozeAttempt = ""
        if (clozeInputField && clozeInputField.text !== "")
            clozeInputField.text = ""
        root.clozeCheckState = ""
        if (root.isMultipleChoiceMode || root.isClozeMode)
            root.rebuildMultipleChoiceOptions()
        if (root.isMatchingMode && (forceRebuildMatching || (!root._matchingRoundActive && !root.matchingRoundComplete))) {
            root.rebuildMatchingRound()
        }
        if (root.presentationActive && root.visible && root.subTab === "study")
            root.focusPrimarySurface()
    }

    function checkClozeAttempt(): void {
        const card = root.backend.currentCard
        if (!card) return
        if (clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
        const rawActual = (root.typedClozeAttempt || clozeInputField?.text || "").trim().toLowerCase()
        const actualStripped = rawActual.replace(/^(der|die|das|sich)\s+/i, "").trim()
        if (!rawActual.length) {
            root.clozeCheckState = ""
            root.answerRevealed = true
            root.forceActiveFocus()
            return
        }

        const candidates = []
        const addCandidate = val => {
            const clean = String(val ?? "").trim().toLowerCase()
            if (clean && !candidates.includes(clean))
                candidates.push(clean)
            const stripped = clean.replace(/^(der|die|das|sich)\s+/i, "").trim()
            if (stripped && !candidates.includes(stripped))
                candidates.push(stripped)
        }
        const clozeTargets = Array.from(root.backend.extractClozeTargets(card) ?? [])
        for (const t of clozeTargets)
            addCandidate(t)
        if (clozeTargets.length > 1)
            addCandidate(clozeTargets.join(" "))
        addCandidate(card.headword)
        addCandidate(card.front)
        addCandidate(card.term)

        if (candidates.includes(rawActual) || (actualStripped.length > 0 && candidates.includes(actualStripped))) {
            root.clozeCheckState = "exact"
        } else if (actualStripped.length >= 3 && candidates.some(c => c.length >= 4 && (c.startsWith(actualStripped) || actualStripped.startsWith(c)))) {
            root.clozeCheckState = "close"
        } else {
            root.clozeCheckState = "miss"
        }
        root.answerRevealed = true
        root.forceActiveFocus()
    }

    function submitReviewRating(rating): void {
        if (!root.backend.hasActiveCard) return
        root._submittingReview = true
        root._activeStudyCardId = ""
        root.backend.submitRating(rating)
        root._submittingReview = false
        root.resetCardInteraction()
    }

    function syncComposerFieldsFromState(): void {
        if (composerFrontField && composerFrontField.text !== root.composerFront) composerFrontField.text = root.composerFront
        if (composerBackField && composerBackField.text !== root.composerBack) composerBackField.text = root.composerBack
        if (composerExampleField && composerExampleField.text !== root.composerExample) composerExampleField.text = root.composerExample
        if (composerDeckField && composerDeckField.text !== root.composerDeck) composerDeckField.text = root.composerDeck
        if (composerPhoneticsField && composerPhoneticsField.text !== root.composerPhonetics) composerPhoneticsField.text = root.composerPhonetics
        if (composerPosField && composerPosField.text !== root.composerPos) composerPosField.text = root.composerPos
        if (composerCefrField && composerCefrField.text !== root.composerCefrOverride) composerCefrField.text = root.composerCefrOverride
        if (composerSynonymsField && composerSynonymsField.text !== root.composerSynonyms) composerSynonymsField.text = root.composerSynonyms
        if (composerAntonymsField && composerAntonymsField.text !== root.composerAntonyms) composerAntonymsField.text = root.composerAntonyms
    }

    function applyAutoSuggestionsFromDraft(): void {
        const preview = root.draftPreview
        if (!preview || !root.composerFront.trim().length) return
        const nextBack = String(preview.meaning ?? "")
        if (!root.composerBackUserEdited && nextBack.length > 0 && root.composerBack !== nextBack) {
            root.composerBack = nextBack
        }
        const nextEx = String(preview.example ?? "")
        if (!root.composerExampleUserEdited && nextEx.length > 0 && root.composerExample !== nextEx) {
            root.composerExample = nextEx
        }
        root.syncComposerFieldsFromState()
    }

    Timer {
        id: autoLookupTimer
        interval: 420
        repeat: false
        onTriggered: {
            const term = root.composerFront.trim()
            if (!term.length || root.composerCategory !== "vocabulary")
                return
            root.applyAutoSuggestionsFromDraft()
            if (root.backend.options?.autoLookupOnline) {
                root.backend.lookupWordOnline(
                    term,
                    root.composerLanguage || (root.backend.options?.defaultLanguage ?? "en")
                )
            }
        }
    }

    onComposerFrontChanged: {
        if (!root.composerFront.trim().length) {
            autoLookupTimer.stop()
            if (!root.composerBackUserEdited) root.composerBack = ""
            if (!root.composerExampleUserEdited) root.composerExample = ""
            root.syncComposerFieldsFromState()
            return
        }
        root.applyAutoSuggestionsFromDraft()
        autoLookupTimer.restart()
    }

    function submitComposerCard(): void {
        const front = root.composerFront.trim()
        let back = (root.composerBack.trim() || String(root.draftPreview?.meaning ?? "").trim())
        if (!front.length) return
        if (!back.length) {
            if (root.composerCategory === "vocabulary") {
                back = "..."
            } else {
                return
            }
        }
        const syns = root.composerSynonyms.trim().length > 0
            ? root.composerSynonyms.split(",").map(s => s.trim()).filter(Boolean)
            : Array.from(root.draftPreview?.synonyms ?? [])
        const ants = root.composerAntonyms.trim().length > 0
            ? root.composerAntonyms.split(",").map(s => s.trim()).filter(Boolean)
            : Array.from(root.draftPreview?.antonyms ?? [])
        const created = root.backend.addCard({
            front: front,
            back: back,
            example: root.composerExample.trim() || String(root.draftPreview?.example ?? "").trim(),
            category: root.composerCategory,
            language: root.composerLanguage || String(root.draftPreview?.language ?? "") || (root.backend.options?.defaultLanguage ?? "en"),
            deck: root.composerDeck.trim(),
            phonetics: root.composerPhonetics.trim() || String(root.draftPreview?.phonetics ?? "").trim(),
            pos: root.composerPos.trim() || String(root.draftPreview?.pos ?? "").trim(),
            gender: root.composerGender.trim() || String(root.draftPreview?.gender ?? "").trim(),
            plural: root.composerPlural.trim() || String(root.draftPreview?.plural ?? "").trim(),
            cefrLevel: root.composerCefrOverride.trim() || String(root.draftPreview?.cefrLevel ?? "").trim(),
            morphology: Array.from(root.draftPreview?.morphology ?? []),
            morphologyText: String(root.draftPreview?.morphologyText ?? "").trim(),
            synonyms: syns,
            antonyms: ants,
            notes: root.composerNotes.trim()
        })
        if (created) {
            root.statusBannerText = Translation.tr("Added \"%1\" (%2)").arg(created.front).arg(created.cefrLevel || "B1")
            root.composerFront = ""
            root.composerBack = ""
            root.composerExample = ""
            root.composerPhonetics = ""
            root.composerPos = ""
            root.composerGender = ""
            root.composerPlural = ""
            root.composerCefrOverride = ""
            root.composerSynonyms = ""
            root.composerAntonyms = ""
            root.composerNotes = ""
            root.composerBackUserEdited = false
            root.composerExampleUserEdited = false
            root.syncComposerFieldsFromState()
        }
    }

    function submitBulkImport(): void {
        if (!root.bulkInputText.trim().length) return
        const count = root.backend.importQuickText(
            root.bulkInputText,
            root.composerDeck.trim(),
            root.composerLanguage || (root.backend.options?.defaultLanguage ?? "en"),
            root.composerCategory || "vocabulary"
        )
        if (count > 0) {
            root.statusBannerText = Translation.tr("Imported %1 cards with automatic CEFR & cloze syntax").arg(count)
            root.bulkInputText = ""
            if (bulkInputArea && bulkInputArea.text !== "")
                bulkInputArea.text = ""
        }
    }

    function loadSampleBatch(): void {
        const sample = [
            "ubiquitous - present, appearing, or found everywhere // Smartphones have become ubiquitous in modern life.",
            "die Herausforderung - challenge; demanding task // Der Klimawandel ist eine globale Herausforderung.",
            "alleviate - make suffering, deficiency, or a problem less severe // Measures to alleviate traffic congestion.",
            "nachhaltig - sustainable; lasting // Wir brauchen eine nachhaltige Energiepolitik.",
            "What is the spacing effect in cognitive psychology? :: Long-term retention improves when study sessions are spaced apart rather than massed."
        ].join("\n")
        root.bulkInputText = sample
        if (bulkInputArea && bulkInputArea.text !== sample)
            bulkInputArea.text = sample
    }

    function restartArmConfirmTimer(): void { armConfirmTimer.restart() }
    function stopArmConfirmTimer(): void { armConfirmTimer.stop() }

    Timer {
        id: armConfirmTimer
        interval: 4000
        repeat: false
        onTriggered: {
            root._armedCardId = ""
            root._armedCardAction = ""
        }
    }

    function openLibraryCardEditor(card): void {
        if (!card || !card.id)
            return
        root._armedCardId = ""
        root._armedCardAction = ""
        root.editingLibraryCard = {
            id: String(card.id),
            term: String(card.term || card.front || ""),
            pos: String(card.pos || ""),
            cefrLevel: String(card.cefrLevel || card.level || ""),
            deck: String(card.deck || ""),
            definitionEn: String(card.definitionEn || card.back || card.meaning || ""),
            meaningVi: String(card.meaningVi || ""),
            example: String(card.example || ""),
            clozeText: String(card.clozeText || ""),
            tagsText: Array.isArray(card.tags) ? card.tags.join(", ") : ""
        }
    }

    function handleEscape(): bool {
        if (root.subTab === "library" && root.editingLibraryCard !== null) {
            root.editingLibraryCard = null
            return true
        }
        if (root.subTab === "library" && root._armedCardId.length > 0) {
            root._armedCardId = ""
            root._armedCardAction = ""
            return true
        }
        if (root.subTab === "capture" && root.bulkShowSyntaxGuide) {
            root.bulkShowSyntaxGuide = false
            return true
        }
        if (root.subTab === "capture" && root.composerShowManualOverrides) {
            root.composerShowManualOverrides = false
            return true
        }
        return false
    }

    function panHorizontally(_amount): bool {
        return false
    }

    readonly property bool nonClozeTextInputFocused: Boolean(
        (sidebarQuickInput?.visible && sidebarQuickInput?.activeFocus)
        || (root.subTab === "capture" && (
            composerFrontField?.activeFocus
            || composerBackField?.activeFocus
            || composerExampleField?.activeFocus
            || composerDeckField?.activeFocus
            || composerPhoneticsField?.activeFocus
            || composerPosField?.activeFocus
            || composerCefrField?.activeFocus
            || composerSynonymsField?.activeFocus
            || composerAntonymsField?.activeFocus
            || bulkInputArea?.activeFocus))
        || (root.subTab === "library" && librarySearchField?.activeFocus))
    readonly property bool textInputFocused: Boolean((clozeInputField && clozeInputField.activeFocus && !clozeInputField.readOnly)
        || root.nonClozeTextInputFocused)
    readonly property bool windowNonClozeTextInputFocused: {
        const item = root.Window.activeFocusItem
        if (!item || item === clozeInputField) return false
        return Boolean(item.visible && item.enabled && item.readOnly === false
            && item.cursorPosition !== undefined)
    }
    readonly property bool windowTextInputFocused: {
        const item = root.Window.activeFocusItem
        return Boolean(item && item.visible && item.enabled && item.readOnly === false
            && item.cursorPosition !== undefined)
    }
    readonly property bool clozeNumericTypingActive: Boolean(root.isClozeMode
        && !root.answerRevealed
        && clozeInputField
        && clozeInputField.activeFocus
        && !clozeInputField.readOnly
        && clozeInputField.text.trim().length > 0
        && /\d/.test(String(root.backend.currentCard?.front || root.backend.currentCard?.term || root.backend.currentCard?.clozeText || "")))
    readonly property bool studyShortcutsActive: root.presentationActive
        && root.visible
        && root.subTab === "study"
        && !root.textInputFocused
        && !root.windowTextInputFocused
    readonly property bool studyDigitShortcutsActive: root.presentationActive
        && root.visible
        && root.subTab === "study"
        && !root.nonClozeTextInputFocused
        && !root.windowNonClozeTextInputFocused
        && !root.clozeNumericTypingActive
    property double _lastShortcutMs: 0
    property string _lastShortcutAction: ""

    function clearInactiveSubTabFocus(): void {
        if (root.subTab !== "library" && librarySearchField && (librarySearchField.focus || librarySearchField.activeFocus))
            librarySearchField.focus = false
        if (root.subTab !== "capture") {
            const captureFields = [
                composerFrontField, composerBackField, composerExampleField,
                composerDeckField, composerPhoneticsField, composerPosField,
                composerCefrField, composerSynonymsField, composerAntonymsField,
                bulkInputArea
            ]
            for (const f of captureFields) {
                if (f && (f.focus || f.activeFocus))
                    f.focus = false
            }
        }
        if (root.subTab !== "study" && clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
    }

    function focusPrimarySurface(): void {
        root.clearInactiveSubTabFocus()
        if ((!root.isClozeMode || root.answerRevealed) && clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
            clozeInputField.focus = false
        if (!root.textInputFocused)
            root.forceActiveFocus()
    }

    function triggerStudyShortcut(action, allowFromClozeInput = false): bool {
        if (!root.presentationActive || !root.visible || root.subTab !== "study") return false
        const isDigitAction = action === "again" || action === "hard" || action === "good" || action === "easy"
            || action === "cloze-reveal" || action.startsWith("cloze-pick-")
            || action.startsWith("pick-") || action.startsWith("match-left-")
        if (allowFromClozeInput || isDigitAction) {
            if (root.nonClozeTextInputFocused || root.windowNonClozeTextInputFocused) return false
            if (clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
                clozeInputField.focus = false
        } else {
            if (root.textInputFocused || root.windowTextInputFocused) return false
        }
        const now = Date.now()
        if (action === root._lastShortcutAction && (now - root._lastShortcutMs < 40)) return true
        if (action === "undo") {
            if (root.backend.undoLastReview()) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                root._matchingRoundActive = false
                root.matchingRoundComplete = false
                root.resetCardInteraction(true)
                root.focusPrimarySurface()
                return true
            }
            return false
        }
        if (!root.showStudyArenaCard) return false
        if (action === "space") {
            if (root.isMatchingMode) {
                if (root.matchingRoundComplete) {
                    root._lastShortcutMs = now
                    root._lastShortcutAction = action
                    root.finishMatchingRound()
                }
                root.focusPrimarySurface()
                return true
            }
            if (!root.answerRevealed) {
                if (root.isMultipleChoiceMode) {
                    if (root.pendingChoiceIndex >= 0 && root.pendingChoiceIndex < root.multipleChoiceOptions.length) {
                        root._lastShortcutMs = now
                        root._lastShortcutAction = action
                        root.selectMultipleChoiceOption(root.pendingChoiceIndex)
                        return true
                    }
                    root.focusPrimarySurface()
                    return true
                }
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                root.answerRevealed = true
            }
            root.focusPrimarySurface()
            return true
        }
        if (action === "enter") {
            if (root.isMatchingMode) {
                if (root.matchingRoundComplete) {
                    root._lastShortcutMs = now
                    root._lastShortcutAction = action
                    root.finishMatchingRound()
                    return true
                }
                return false
            }
            if (!root.answerRevealed && !root.isMultipleChoiceMode) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                if (root.isClozeMode)
                    root.checkClozeAttempt()
                else
                    root.answerRevealed = true
                root.focusPrimarySurface()
                return true
            }
            return false
        }
        if (action === "cloze-reveal" && !root.answerRevealed && root.isClozeMode) {
            root._lastShortcutMs = now
            root._lastShortcutAction = action
            root.checkClozeAttempt()
            root.focusPrimarySurface()
            return true
        }
        if (action.startsWith("cloze-pick-") && !root.answerRevealed && root.isClozeMode) {
            const idx = parseInt(action.slice(11), 10)
            if (root.selectClozeChoice(idx)) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                return true
            }
            return false
        }
        if (action.startsWith("match-left-") && root.isMatchingMode && !root.matchingRoundComplete) {
            const idx = parseInt(action.slice(11), 10)
            if (root.selectMatchingLeft(idx)) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                return true
            }
            return false
        }
        if (action.startsWith("match-right-") && root.isMatchingMode && !root.matchingRoundComplete) {
            const idx = parseInt(action.slice(12), 10)
            if (root.selectMatchingRight(idx)) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                return true
            }
            return false
        }
        if (action.startsWith("pick-") && !root.answerRevealed && root.isMultipleChoiceMode) {
            const idx = parseInt(action.slice(5), 10)
            if (root.stageMultipleChoiceOption(idx)) {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                return true
            }
            return false
        }
        if (action === "noop-mc-letter" && root.isMultipleChoiceMode) {
            root.focusPrimarySurface()
            return true
        }
        if (action === "mode") {
            root._lastShortcutMs = now
            root._lastShortcutAction = action
            const modes = ["matching", "mc", "cloze", "flashcard"]
            const next = modes[(modes.indexOf(root.backend.studyMode) + 1) % modes.length]
            root.backend.smartMixEnabled = false
            root.backend.studyMode = next
            root._matchingRoundActive = false
            root.matchingRoundComplete = false
            root.resetCardInteraction(true)
            root.storeBrowserState()
            root.focusPrimarySurface()
            return true
        }
        if (action === "pronounce") {
            const word = String(root.backend?.currentCard?.headword || root.backend?.currentCard?.front || "").trim()
            if (word.length > 0 && typeof root.backend?.pronounceWord === "function") {
                root._lastShortcutMs = now
                root._lastShortcutAction = action
                const lang = String(root.backend?.currentCard?.language ?? "")
                root.backend.pronounceWord(word, lang)
                root.focusPrimarySurface()
                return true
            }
            return false
        }
        if (root.answerRevealed && !root.isMatchingMode && (action === "again" || action === "hard" || action === "good" || action === "easy")) {
            root._lastShortcutMs = now
            root._lastShortcutAction = action
            root.submitReviewRating(action)
            root.focusPrimarySurface()
            return true
        }
        return false
    }

    function _shouldResetMatchingRoundFromQueue(): bool {
        if (root.matchingRoundComplete)
            return false
        const queueList = root.backend?.studyQueue ?? []
        const inQueueWords = (root.matchingLeftWords ?? []).filter(w => w && w.inQueue)
        if (root.matchingMatchedCount === 0) {
            const currentQueueIds = queueList.slice(0, 5).map(c => String(c?.id ?? "")).join(",")
            const roundQueueIds = inQueueWords.map(w => String(w.id ?? "")).join(",")
            return currentQueueIds !== roundQueueIds
        }
        const queueIdSet = new Set(queueList.map(c => String(c?.id ?? "")))
        const unmatchedInQueue = inQueueWords.filter(w => !w.matched)
        return unmatchedInQueue.some(w => !queueIdSet.has(String(w.id ?? "")))
    }

    onSubTabChanged: {
        root.clearInactiveSubTabFocus()
        root.syncLazyLoaderFlags()
        root.storeBrowserState()
        if (root.presentationActive)
            root.focusPrimarySurface()
    }
    property bool _canvasesSettled: false
    Timer {
        id: _canvasSettleTimer
        interval: 160
        repeat: false
        onTriggered: {
            root._canvasesSettled = true
        }
    }

    onPresentationActiveChanged: {
        if (root.presentationActive && root.backend && typeof root.backend.ensureLoaded === "function")
            root.backend.ensureLoaded()
        if (root.presentationActive && root.backend && typeof root.backend.refreshClock === "function")
            root.backend.refreshClock()
        if (root.presentationActive && !root._canvasesSettled)
            _canvasSettleTimer.restart()
        if (root.presentationActive && root.subTab === "study")
            root.focusPrimarySurface()
    }
    onVisibleChanged: {
        if (root.visible && root.backend && typeof root.backend.ensureLoaded === "function")
            root.backend.ensureLoaded()
        if (root.visible && root.backend && typeof root.backend.refreshClock === "function")
            root.backend.refreshClock()
        if (root.visible && !root._canvasesSettled)
            _canvasSettleTimer.restart()
        if (root.visible && root.presentationActive && root.subTab === "study")
            Qt.callLater(() => {
                if (typeof root !== "undefined" && root && root.visible && root.presentationActive)
                    root.focusPrimarySurface()
            })
    }

    Connections {
        target: root.backend !== root._emptyBackend ? root.backend : null
        function onCurrentCardChanged(): void {
            if (root._suppressMatchingQueueSync)
                return
            if (root.isMatchingMode) {
                if (root._shouldResetMatchingRoundFromQueue()) {
                    root._matchingRoundActive = false
                    root.matchingRoundComplete = false
                    root.resetCardInteraction(true)
                    return
                }
                if (root._matchingRoundActive || root.matchingRoundComplete)
                    return
            } else {
                const nextCardId = String(root.backend?.currentCard?.id ?? "")
                if (nextCardId.length > 0
                        && nextCardId === root._activeStudyCardId
                        && (!root.isMultipleChoiceMode || root.multipleChoiceOptions.length > 0)) {
                    return
                }
            }
            root.resetCardInteraction()
        }
        function onCardReviewed(): void {
            if (root._suppressMatchingQueueSync || root._submittingReview)
                return
            root._activeStudyCardId = ""
            root.resetCardInteraction()
        }
        function onStudyQueueChanged(): void {
            if (root._suppressMatchingQueueSync)
                return
            if (root.isMatchingMode) {
                if (root._shouldResetMatchingRoundFromQueue()) {
                    root._matchingRoundActive = false
                    root.matchingRoundComplete = false
                    const queueLen = root.backend?.studyQueue?.length ?? 0
                    if (root.backend?.smartMixEnabled && queueLen > 0 && queueLen < 5 && typeof root.backend.rollNextStudyMode === "function") {
                        root.backend.rollNextStudyMode()
                    }
                    root.resetCardInteraction(true)
                }
            }
        }
        function onCardsChanged(): void {
            if (root._suppressMatchingQueueSync)
                return
            if ((root.isMultipleChoiceMode || root.isClozeMode)
                    && !root.answerRevealed
                    && root.pendingChoiceIndex < 0
                    && (root.multipleChoiceOptions.length < 4 || root.multipleChoiceOptions.some(o => String(o?.id ?? "").startsWith("fallback-"))))
                root.rebuildMultipleChoiceOptions()
            if (root.isMatchingMode && !root._matchingRoundActive && !root.matchingRoundComplete && root.matchingLeftWords.length === 0)
                root.rebuildMatchingRound()
        }
        function onStudyModeChanged(): void {
            root.typedClozeAttempt = ""
            if (clozeInputField && clozeInputField.text !== "")
                clozeInputField.text = ""
            root.clozeCheckState = ""
            if (clozeInputField && (clozeInputField.focus || clozeInputField.activeFocus))
                clozeInputField.focus = false
            root._matchingRoundActive = false
            root.matchingRoundComplete = false
            if (root.isMultipleChoiceMode || root.isClozeMode)
                root.rebuildMultipleChoiceOptions()
            if (root.isMatchingMode)
                root.rebuildMatchingRound()
            if (root.presentationActive && root.visible && root.subTab === "study")
                root.focusPrimarySurface()
        }
        function onCardRevealedChanged(): void {
            if (root.answerRevealed !== root.backend.cardRevealed)
                root.answerRevealed = root.backend.cardRevealed
        }
        function onSearchQueryChanged(): void {
            if (root.librarySearch !== root.backend.searchQuery)
                root.librarySearch = root.backend.searchQuery
        }
        function onOnlineLookupFinished(result): void {
            if (!result || !result.found) {
                root.statusBannerText = Translation.tr("Offline CEFR heuristic used")
                return
            }
            const currentHead = String(root.draftPreview?.word || root.composerFront.trim().replace(/^(der|die|das|sich)\s+/i, "")).trim().toLowerCase()
            const resultHead = String(result.word || result.headword || "").trim().toLowerCase()
            if (root.subTab === "capture" && currentHead.length > 0 && (!resultHead.length || currentHead === resultHead)) {
                if (result.definition && (!root.composerBackUserEdited || !root.composerBack.trim().length))
                    root.composerBack = result.definition
                if (result.example && (!root.composerExampleUserEdited || !root.composerExample.trim().length))
                    root.composerExample = result.example
                root.syncComposerFieldsFromState()
            }
            root.statusBannerText = Translation.tr("Resolved %1 (%2)").arg(result.cefrLevel || "B1").arg(result.cefrSource || "Dictionary")
        }
    }

    Component.onCompleted: {
        root.syncBackendActivityFlags()
        if (root.backend && typeof root.backend.ensureLoaded === "function")
            root.backend.ensureLoaded()
        if (root.backend && typeof root.backend.refreshClock === "function")
            root.backend.refreshClock()
        root.restoreBrowserState()
        root.syncLazyLoaderFlags()
        root._activeStudyCardId = String(root.backend?.currentCard?.id ?? "")
        if (root.isMultipleChoiceMode || root.isClozeMode)
            root.rebuildMultipleChoiceOptions()
        if (root.isMatchingMode)
            root.rebuildMatchingRound()
        _canvasSettleTimer.restart()
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape && root.handleEscape()) {
            event.accepted = true
            return
        }
        if (!root.presentationActive || root.subTab !== "study") return
        if (root.nonClozeTextInputFocused || root.windowNonClozeTextInputFocused) return
        if (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_Z) {
            if (root.triggerStudyShortcut("undo"))
                event.accepted = true
            return
        }
        if (!root.showStudyArenaCard) return
        const isDigitKey = event.key === Qt.Key_0 || event.key === Qt.Key_1 || event.key === Qt.Key_2 || event.key === Qt.Key_3 || event.key === Qt.Key_4 || event.key === Qt.Key_5
        if (isDigitKey && root.clozeNumericTypingActive) return
        if (!isDigitKey && (root.textInputFocused || root.windowTextInputFocused)) return
        if (event.key === Qt.Key_Space) {
            if (root.triggerStudyShortcut("space"))
                event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.triggerStudyShortcut("enter"))
                event.accepted = true
        } else if (root.isMatchingMode && !root.matchingRoundComplete) {
            if (event.key === Qt.Key_1) {
                if (root.triggerStudyShortcut("match-left-0")) event.accepted = true
            } else if (event.key === Qt.Key_2) {
                if (root.triggerStudyShortcut("match-left-1")) event.accepted = true
            } else if (event.key === Qt.Key_3) {
                if (root.triggerStudyShortcut("match-left-2")) event.accepted = true
            } else if (event.key === Qt.Key_4) {
                if (root.triggerStudyShortcut("match-left-3")) event.accepted = true
            } else if (event.key === Qt.Key_5) {
                if (root.triggerStudyShortcut("match-left-4")) event.accepted = true
            } else if (event.key === Qt.Key_A || event.key === Qt.Key_Q) {
                if (root.triggerStudyShortcut("match-right-0")) event.accepted = true
            } else if (event.key === Qt.Key_B || event.key === Qt.Key_W) {
                if (root.triggerStudyShortcut("match-right-1")) event.accepted = true
            } else if (event.key === Qt.Key_C) {
                if (root.triggerStudyShortcut("match-right-2")) event.accepted = true
            } else if (event.key === Qt.Key_D || event.key === Qt.Key_R) {
                if (root.triggerStudyShortcut("match-right-3")) event.accepted = true
            } else if (event.key === Qt.Key_E || event.key === Qt.Key_T) {
                if (root.triggerStudyShortcut("match-right-4")) event.accepted = true
            } else if (event.key === Qt.Key_F || event.key === Qt.Key_Y) {
                if (root.triggerStudyShortcut("match-right-5")) event.accepted = true
            } else if (event.key === Qt.Key_M && !(event.modifiers & Qt.ControlModifier)) {
                if (root.triggerStudyShortcut("mode")) event.accepted = true
            }
        } else if (!root.answerRevealed && root.isClozeMode && event.key === Qt.Key_0) {
            if (root.triggerStudyShortcut("cloze-reveal"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isClozeMode && event.key === Qt.Key_1) {
            if (root.triggerStudyShortcut("cloze-pick-0"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isClozeMode && event.key === Qt.Key_2) {
            if (root.triggerStudyShortcut("cloze-pick-1"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isClozeMode && event.key === Qt.Key_3) {
            if (root.triggerStudyShortcut("cloze-pick-2"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isClozeMode && event.key === Qt.Key_4) {
            if (root.triggerStudyShortcut("cloze-pick-3"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isMultipleChoiceMode && (event.key === Qt.Key_1 || event.key === Qt.Key_A)) {
            if (root.triggerStudyShortcut("pick-0"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isMultipleChoiceMode && (event.key === Qt.Key_2 || event.key === Qt.Key_B)) {
            if (root.triggerStudyShortcut("pick-1"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isMultipleChoiceMode && (event.key === Qt.Key_3 || event.key === Qt.Key_C)) {
            if (root.triggerStudyShortcut("pick-2"))
                event.accepted = true
        } else if (!root.answerRevealed && root.isMultipleChoiceMode && (event.key === Qt.Key_4 || event.key === Qt.Key_D)) {
            if (root.triggerStudyShortcut("pick-3"))
                event.accepted = true
        } else if (root.answerRevealed && root.isMultipleChoiceMode
                && (event.key === Qt.Key_A || event.key === Qt.Key_B || event.key === Qt.Key_C || event.key === Qt.Key_D)) {
            if (root.triggerStudyShortcut("noop-mc-letter"))
                event.accepted = true
        } else if (root.answerRevealed && event.key === Qt.Key_0) {
            if (root.triggerStudyShortcut("again"))
                event.accepted = true
        } else if (root.answerRevealed && event.key === Qt.Key_1) {
            if (root.triggerStudyShortcut("hard"))
                event.accepted = true
        } else if (root.answerRevealed && event.key === Qt.Key_2) {
            if (root.triggerStudyShortcut("good"))
                event.accepted = true
        } else if (root.answerRevealed && (event.key === Qt.Key_3 || event.key === Qt.Key_4)) {
            if (root.triggerStudyShortcut("easy"))
                event.accepted = true
        } else if (event.key === Qt.Key_M && !(event.modifiers & Qt.ControlModifier)) {
            if (root.triggerStudyShortcut("mode"))
                event.accepted = true
        } else if (event.key === Qt.Key_P && !(event.modifiers & Qt.ControlModifier)) {
            if (root.triggerStudyShortcut("pronounce"))
                event.accepted = true
        } else if (event.key === Qt.Key_B && (event.modifiers & Qt.ShiftModifier)) {
            const cid = root.backend.currentCard?.id ?? ""
            if (cid && root.backend.buryCard(cid)) {
                root.resetCardInteraction(true)
                root.statusBannerText = Translation.tr("Card buried until tomorrow")
                event.accepted = true
            }
        } else if (event.key === Qt.Key_S && (event.modifiers & Qt.ShiftModifier)) {
            const cid = root.backend.currentCard?.id ?? ""
            if (cid && root.backend.suspendCard(cid, true)) {
                root.resetCardInteraction(true)
                root.statusBannerText = Translation.tr("Card suspended")
                event.accepted = true
            }
        } else if (event.key === Qt.Key_R && !(event.modifiers & Qt.ControlModifier) && !(root.isMatchingMode && !root.matchingRoundComplete)) {
            if (root.triggerStudyShortcut("pronounce"))
                event.accepted = true
        }
    }

    Shortcut {
        sequences: ["Space"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard
        onActivated: root.triggerStudyShortcut("space")
    }
    Shortcut {
        sequences: ["Return", "Enter"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && ((!root.answerRevealed && !root.isMultipleChoiceMode && !root.isMatchingMode) || (root.isMatchingMode && root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut("enter")
    }
    Shortcut {
        sequences: ["0"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.backend.hasActiveCard && !root.isMatchingMode && (root.answerRevealed || root.isClozeMode)
        onActivated: root.triggerStudyShortcut(root.answerRevealed ? "again" : "cloze-reveal")
    }
    Shortcut {
        sequences: ["1"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.showStudyArenaCard && (root.answerRevealed || root.isMultipleChoiceMode || root.isClozeMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-left-0" : (root.answerRevealed ? "hard" : (root.isClozeMode ? "cloze-pick-0" : "pick-0")))
    }
    Shortcut {
        sequences: ["2"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.showStudyArenaCard && (root.answerRevealed || root.isMultipleChoiceMode || root.isClozeMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-left-1" : (root.answerRevealed ? "good" : (root.isClozeMode ? "cloze-pick-1" : "pick-1")))
    }
    Shortcut {
        sequences: ["3"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.showStudyArenaCard && (root.answerRevealed || root.isMultipleChoiceMode || root.isClozeMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-left-2" : (root.answerRevealed ? "easy" : (root.isClozeMode ? "cloze-pick-2" : "pick-2")))
    }
    Shortcut {
        sequences: ["4"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.showStudyArenaCard && (root.answerRevealed || (!root.answerRevealed && (root.isMultipleChoiceMode || root.isClozeMode)) || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-left-3" : (root.answerRevealed ? "easy" : (root.isClozeMode ? "cloze-pick-3" : "pick-3")))
    }
    Shortcut {
        sequences: ["5"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyDigitShortcutsActive && root.showStudyArenaCard && root.isMatchingMode && !root.matchingRoundComplete
        onActivated: root.triggerStudyShortcut("match-left-4")
    }
    Shortcut {
        sequences: ["A", "Shift+A"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && (root.isMultipleChoiceMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-right-0" : (root.answerRevealed ? "noop-mc-letter" : "pick-0"))
    }
    Shortcut {
        sequences: ["B", "Shift+B"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && (root.isMultipleChoiceMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-right-1" : (root.answerRevealed ? "noop-mc-letter" : "pick-1"))
    }
    Shortcut {
        sequences: ["C", "Shift+C"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && (root.isMultipleChoiceMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-right-2" : (root.answerRevealed ? "noop-mc-letter" : "pick-2"))
    }
    Shortcut {
        sequences: ["D", "Shift+D"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && (root.isMultipleChoiceMode || (root.isMatchingMode && !root.matchingRoundComplete))
        onActivated: root.triggerStudyShortcut(root.isMatchingMode ? "match-right-3" : (root.answerRevealed ? "noop-mc-letter" : "pick-3"))
    }
    Shortcut {
        sequences: ["E"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && root.isMatchingMode && !root.matchingRoundComplete
        onActivated: root.triggerStudyShortcut("match-right-4")
    }
    Shortcut {
        sequences: ["F"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && root.isMatchingMode && !root.matchingRoundComplete
        onActivated: root.triggerStudyShortcut("match-right-5")
    }
    Shortcut {
        sequences: ["M"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard
        onActivated: root.triggerStudyShortcut("mode")
    }
    Shortcut {
        sequences: ["P"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard
        onActivated: root.triggerStudyShortcut("pronounce")
    }
    Shortcut {
        sequences: ["R"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.showStudyArenaCard && !(root.isMatchingMode && !root.matchingRoundComplete)
        onActivated: root.triggerStudyShortcut("pronounce")
    }
    Shortcut {
        sequences: ["Ctrl+Z"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.studyShortcutsActive && root.backend.canUndoReview
        onActivated: root.triggerStudyShortcut("undo")
    }

    component FilterChip: SrComp.SrFilterChipBase { srRoot: root }
    component StyledTextField: SrComp.SrStyledTextFieldBase { srRoot: root }
    component MorphologyStrip: SrComp.SrMorphologyStripBase { srRoot: root }
    component DetailTag: SrComp.SrDetailTagBase { srRoot: root }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // 1. Top Navigation & Status Bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: topBarLayout.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colSurface
            border.width: 0

            RowLayout {
                id: topBarLayout
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                // Sub-tab switcher: Study | Capture | Library
                RowLayout {
                    spacing: 6
                    FilterChip {
                        objectName: "srSubTabStudy"
                        iconName: "school"
                        label: Translation.tr("Study") + " · " + (root.backend.studyQueue?.length ?? 0)
                        tooltipText: Translation.tr("Active recall study queue")
                        activeChip: root.subTab === "study"
                        onClicked: root.subTab = "study"
                    }
                    FilterChip {
                        objectName: "srSubTabCapture"
                        iconName: "auto_awesome"
                        label: Translation.tr("Capture")
                        tooltipText: Translation.tr("Smart vocabulary composer & bulk auto-syntax importer")
                        activeChip: root.subTab === "capture"
                        onClicked: root.subTab = "capture"
                    }
                    FilterChip {
                        objectName: "srSubTabLibrary"
                        iconName: "library_books"
                        label: Translation.tr("Library") + " · " + (root.backend.analytics?.total ?? 0)
                        tooltipText: Translation.tr("Browse, search, and manage all cards")
                        activeChip: root.subTab === "library"
                        onClicked: root.subTab = "library"
                    }
                }

                Item { Layout.fillWidth: true }

                // Status message toast pill
                Rectangle {
                    visible: root.statusBannerText.length > 0
                    implicitHeight: 28
                    implicitWidth: Math.min(280, bannerLabel.implicitWidth + 20)
                    radius: Appearance.rounding.full
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                    StyledText {
                        id: bannerLabel
                        anchors.centerIn: parent
                        width: parent.width - 16
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        text: root.statusBannerText
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colPrimary
                    }
                }

                // Compact Streak pill (icon + number)
                Rectangle {
                    id: streakBadge
                    implicitHeight: 30
                    implicitWidth: streakRow.implicitWidth + 18
                    radius: Appearance.rounding.full
                    color: Qt.alpha("#f97316", 0.12)
                    Row {
                        id: streakRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "local_fire_department"
                            iconSize: 16
                            color: "#f97316"
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "%1d".arg(root.backend.analytics?.streak ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                        }
                    }
                    HoverHandler { id: streakHover }
                    StyledToolTip {
                        visible: streakHover.hovered
                        text: Translation.tr("Study streak: %1 consecutive days").arg(root.backend.analytics?.streak ?? 0)
                    }
                }

                // Compact Today's reviewed pill (icon + number)
                Rectangle {
                    id: todayBadge
                    implicitHeight: 30
                    implicitWidth: todayRow.implicitWidth + 18
                    radius: Appearance.rounding.full
                    color: root.colSurfaceElevated
                    Row {
                        id: todayRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "check_circle"
                            iconSize: 15
                            color: "#10b981"
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.backend.todayReviewedCount ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.colText
                        }
                    }
                    HoverHandler { id: todayHover }
                    StyledToolTip {
                        visible: todayHover.hovered
                        text: Translation.tr("Reviewed today: %1 cards").arg(root.backend.todayReviewedCount ?? 0)
                    }
                }

                // Undo Review icon button
                FilterChip {
                    objectName: "srUndoButton"
                    visible: root.backend.canUndoReview
                    iconName: "undo"
                    label: ""
                    tooltipText: Translation.tr("Undo last review (Ctrl+Z)")
                    onClicked: {
                        root.backend.undoLastReview()
                        root._matchingRoundActive = false
                        root.matchingRoundComplete = false
                        root.resetCardInteraction(true)
                    }
                }

                // Boost session icon/compact toggle
                FilterChip {
                    objectName: "srBoostToggleButton"
                    iconName: "bolt"
                    label: root.backend.boostActive
                        ? (root.backend.boostMode === "ahead"
                            ? "+3d"
                            : root.backend.boostMode === "hard"
                            ? Translation.tr("Hard")
                            : Translation.tr("Cram"))
                        : ""
                    tooltipText: root.backend.boostActive
                        ? Translation.tr("Boost active (%1) — click to cycle mode or turn off").arg(root.backend.boostMode)
                        : Translation.tr("Boost Study: practice ahead (+3d), drill hard/leeches, or cram")
                    activeChip: root.backend.boostActive
                    badgeColor: "#f59e0b"
                    onClicked: {
                        if (!root.backend.boostActive) {
                            root.backend.startBoost("ahead")
                        } else if (root.backend.boostMode === "ahead") {
                            root.backend.startBoost("hard")
                        } else if (root.backend.boostMode === "hard") {
                            root.backend.startBoost("cram", Math.max(7, root.backend.boostAheadDays))
                        } else {
                            root.backend.stopBoost()
                        }
                        root.subTab = "study"
                    }
                }

                // Quick shortcut to Spaced Repetition Settings
                FilterChip {
                    objectName: "srOpenSettingsButton"
                    iconName: "tune"
                    label: ""
                    tooltipText: Translation.tr("Spaced Repetition settings")
                    onClicked: GlobalStates.openSettingsSection(38, Translation.tr("Spaced Repetition"))
                }
            }
        }

        // 2. Filter Bar (Icon-first Category, Language, CEFR A1-C2)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: filterBarLayout.implicitHeight + 14
            radius: Appearance.rounding.small
            color: root.colSurface
            border.width: 0

            RowLayout {
                id: filterBarLayout
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6

                // Category icon filters
                Repeater {
                    model: [
                        { id: "all", tip: Translation.tr("All categories"), icon: "layers" },
                        { id: "vocabulary", tip: Translation.tr("Vocabulary"), icon: "translate" },
                        { id: "knowledge", tip: Translation.tr("Knowledge & Q/A"), icon: "psychology" },
                        { id: "cloze", tip: Translation.tr("Cloze deletion"), icon: "short_text" }
                    ]
                    delegate: FilterChip {
                        required property var modelData
                        label: ""
                        iconName: modelData.icon
                        tooltipText: modelData.tip
                        activeChip: root.backend.selectedCategory === modelData.id
                        onClicked: {
                            root.backend.selectedCategory = modelData.id
                            root.storeBrowserState()
                        }
                    }
                }

                Rectangle { width: 1; Layout.fillHeight: true; Layout.topMargin: 4; Layout.bottomMargin: 4; color: root.colBorder }

                // Language filters
                Repeater {
                    model: [
                        { id: "all", label: "", icon: "language", tip: Translation.tr("All languages") },
                        { id: "en", label: "EN", icon: "", tip: Translation.tr("English") },
                        { id: "de", label: "DE", icon: "", tip: Translation.tr("German (Deutsch)") },
                        { id: "general", label: "", icon: "public", tip: Translation.tr("General knowledge") }
                    ]
                    delegate: FilterChip {
                        required property var modelData
                        label: modelData.label
                        iconName: modelData.icon
                        tooltipText: modelData.tip
                        activeChip: root.backend.selectedLanguage === modelData.id
                        onClicked: {
                            root.backend.selectedLanguage = modelData.id
                            root.storeBrowserState()
                        }
                    }
                }

                Rectangle { width: 1; Layout.fillHeight: true; Layout.topMargin: 4; Layout.bottomMargin: 4; color: root.colBorder }

                // CEFR Level filters (A1 - C2)
                FilterChip {
                    label: Translation.tr("All")
                    tooltipText: Translation.tr("All CEFR levels")
                    activeChip: root.backend.selectedCefrLevel === "all"
                    onClicked: {
                        root.backend.selectedCefrLevel = "all"
                        root.storeBrowserState()
                    }
                }
                Repeater {
                    model: ["A1", "A2", "B1", "B2", "C1", "C2"]
                    delegate: FilterChip {
                        required property string modelData
                        objectName: "srCefrFilter-" + modelData
                        label: modelData
                        tooltipText: Translation.tr("Filter CEFR level %1").arg(modelData)
                        showDot: true
                        badgeColor: root.cefrColor(modelData)
                        activeChip: root.backend.selectedCefrLevel === modelData
                        onClicked: {
                            root.backend.selectedCefrLevel = (root.backend.selectedCefrLevel === modelData ? "all" : modelData)
                            root.storeBrowserState()
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                FilterChip {
                    visible: root.backend.selectedCategory !== "all"
                        || root.backend.selectedLanguage !== "all"
                        || root.backend.selectedCefrLevel !== "all"
                        || root.backend.boostActive
                    iconName: "filter_alt_off"
                    label: ""
                    tooltipText: Translation.tr("Clear active filters")
                    onClicked: {
                        root.backend.clearFilters()
                        root.storeBrowserState()
                    }
                }
            }
        }

        // 3. Main Content Stack
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // =================================================================
            // SUB-TAB 1: STUDY ARENA
            // =================================================================
            RowLayout {
                anchors.fill: parent
                visible: root.subTab === "study"
                spacing: 12

                // Left / Center Flashcard Surface
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // Study Mode Bar (compact icon modes + live telemetry)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: Appearance.rounding.small
                        color: root.colSurface
                        border.width: 0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 6

                            FilterChip {
                                objectName: "srStudyMode-smart"
                                iconName: "auto_awesome"
                                label: Translation.tr("Smart Mix")
                                tooltipText: Translation.tr("Randomly combine Matching, Multiple Choice, and Cloze Reading when multiple cards are due (Flashcard as last resort)")
                                activeChip: root.backend.smartMixEnabled
                                badgeColor: Appearance.colors.colPrimary
                                onClicked: {
                                    root.backend.smartMixEnabled = true
                                    root._matchingRoundActive = false
                                    root.matchingRoundComplete = false
                                    if (typeof root.backend.rollNextStudyMode === "function")
                                        root.backend.rollNextStudyMode()
                                    root.resetCardInteraction(true)
                                    root.storeBrowserState()
                                }
                            }

                            Rectangle {
                                width: 1
                                Layout.fillHeight: true
                                Layout.topMargin: 6
                                Layout.bottomMargin: 6
                                color: root.colBorder
                            }

                            Repeater {
                                model: [
                                    { id: "matching", label: Translation.tr("Matching Mode (5 Words → 6 Definitions with 1 Distractor)"), icon: "join_inner" },
                                    { id: "mc", label: Translation.tr("Multiple Choice Mode (1 Term → 4 Definitions)"), icon: "quiz" },
                                    { id: "cloze", label: Translation.tr("Cloze Reading / Type-Check Mode"), icon: "edit_note" },
                                    { id: "flashcard", label: Translation.tr("Flashcard Mode (Fallback / Last Resort)"), icon: "style" }
                                ]
                                delegate: FilterChip {
                                    required property var modelData
                                    objectName: "srStudyMode-" + modelData.id
                                    iconName: modelData.icon
                                    label: ""
                                    tooltipText: modelData.label
                                    activeChip: root.backend.studyMode === modelData.id
                                    onClicked: {
                                        if (!root.backend.smartMixEnabled && root.backend.studyMode === modelData.id) {
                                            root.backend.smartMixEnabled = true
                                            root._matchingRoundActive = false
                                            root.matchingRoundComplete = false
                                            if (typeof root.backend.rollNextStudyMode === "function")
                                                root.backend.rollNextStudyMode()
                                        } else {
                                            root.backend.smartMixEnabled = false
                                            root._matchingRoundActive = false
                                            root.matchingRoundComplete = false
                                            root.backend.studyMode = modelData.id
                                        }
                                        root.resetCardInteraction(true)
                                        root.storeBrowserState()
                                    }
                                }
                            }

                            StyledText {
                                objectName: "srActiveStudyModeLabel"
                                text: root.backend.studyMode === "matching"
                                    ? Translation.tr("Matching")
                                    : root.backend.studyMode === "mc"
                                    ? Translation.tr("Multiple Choice")
                                    : root.backend.studyMode === "cloze"
                                    ? Translation.tr("Cloze Reading")
                                    : Translation.tr("Flashcard")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colSubtext
                            }

                            Item { Layout.fillWidth: true }

                            StyledText {
                                visible: root.width >= 680
                                text: Translation.tr("Due %1 · New %2 · Learning %3")
                                    .arg(root.backend.analytics?.dueToday ?? 0)
                                    .arg(root.backend.analytics?.newCount ?? 0)
                                    .arg(root.backend.analytics?.learningCount ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                        }
                    }

                    // Active Study Box
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: root.showStudyArenaCard
                        radius: Appearance.rounding.small
                        color: root.colSurface
                        border.width: 0
                        clip: true

                        TapHandler {
                            onTapped: {
                                if (root.subTab === "study" && !root.textInputFocused)
                                    root.focusPrimarySurface()
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 20
                            spacing: 14

                            // Card Metadata Header (hidden in Matching mode where 5 cards are shown side-by-side)
                            RowLayout {
                                Layout.fillWidth: true
                                visible: !root.isMatchingMode
                                spacing: 8

                                // CEFR Badge (A1-C2)
                                Rectangle {
                                    visible: Boolean(root.backend.currentCard?.cefrLevel)
                                    implicitHeight: 26
                                    implicitWidth: cefrBadgeRow.implicitWidth + 18
                                    radius: Appearance.rounding.full
                                    color: Qt.alpha(root.cefrColor(root.backend.currentCard?.cefrLevel), 0.16)
                                    Row {
                                        id: cefrBadgeRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 7
                                            height: 7
                                            radius: 3.5
                                            color: root.cefrColor(root.backend.currentCard?.cefrLevel)
                                        }
                                        StyledText {
                                            objectName: "srCurrentCardCefrBadge"
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.backend.currentCard?.cefrLevel ?? ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Bold
                                            color: root.cefrColor(root.backend.currentCard?.cefrLevel)
                                        }
                                    }
                                }

                                // Language Pill
                                Rectangle {
                                    implicitHeight: 24
                                    implicitWidth: langText.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: root.colSurfaceElevated
                                    StyledText {
                                        id: langText
                                        anchors.centerIn: parent
                                        text: root.languageLabel(root.backend.currentCard?.language)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.DemiBold
                                        color: root.colSubtext
                                    }
                                }

                                // Part of Speech Pill
                                Rectangle {
                                    visible: Boolean(root.backend.currentCard?.pos)
                                    implicitHeight: 24
                                    implicitWidth: posCardText.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: root.colSurfaceElevated
                                    StyledText {
                                        id: posCardText
                                        anchors.centerIn: parent
                                        text: root.formatPosLabel(root.backend.currentCard?.pos)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Medium
                                        color: root.colSubtext
                                    }
                                }

                                // Deck Pill (only if non-default)
                                Rectangle {
                                    visible: Boolean(root.backend.currentCard?.deck)
                                        && (root.backend.currentCard?.deck ?? "Default") !== "Default"
                                    implicitHeight: 24
                                    implicitWidth: deckCatText.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: root.colSurfaceElevated
                                    StyledText {
                                        id: deckCatText
                                        anchors.centerIn: parent
                                        text: root.backend.currentCard?.deck ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.colSubtext
                                    }
                                }

                                // Leech warning badge
                                Rectangle {
                                    visible: Boolean(root.backend.currentCard?.isLeech)
                                    implicitHeight: 24
                                    implicitWidth: leechRow.implicitWidth + 16
                                    radius: Appearance.rounding.full
                                    color: Qt.alpha("#ef4444", 0.16)
                                    Row {
                                        id: leechRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "warning"
                                            iconSize: 14
                                            color: "#ef4444"
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Translation.tr("Leech (%1)").arg(root.backend.currentCard?.lapses ?? 0)
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: "#ef4444"
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                // Word pronunciation TTS button (edge-tts en-US-AvaMultilingualNeural)
                                FilterChip {
                                    objectName: "srPronounceCurrentCardButton"
                                    visible: Boolean(root.backend.currentCard && (root.backend.currentCard.headword || root.backend.currentCard.front))
                                    iconName: (root.backend.pronouncing ?? false) ? "stop_circle" : "volume_up"
                                    label: ""
                                    tooltipText: (root.backend.pronouncing ?? false)
                                        ? Translation.tr("Stop pronunciation")
                                        : Translation.tr("Pronounce word")
                                    onClicked: {
                                        if (root.backend.pronouncing) {
                                            if (typeof root.backend.stopPronouncing === "function")
                                                root.backend.stopPronouncing()
                                            return
                                        }
                                        const word = String(root.backend.currentCard?.headword || root.backend.currentCard?.front || "").trim()
                                        if (word.length > 0 && typeof root.backend.pronounceWord === "function")
                                            root.backend.pronounceWord(word, String(root.backend.currentCard?.language ?? ""))
                                    }
                                }

                                // Online Dictionary Enrich button (icon-only with tooltip)
                                FilterChip {
                                    objectName: "srEnrichCurrentCardButton"
                                    visible: root.backend.currentCard?.category === "vocabulary"
                                    iconName: root.backend.lookupBusy ? "sync" : "travel_explore"
                                    label: ""
                                    tooltipText: root.backend.lookupBusy
                                        ? Translation.tr("Looking up online dictionary...")
                                        : Translation.tr("Verify IPA, CEFR, Synonyms & Antonyms online (Cambridge / DWDS / Wiktionary)")
                                    onClicked: {
                                        if (root.backend.currentCard?.id)
                                            root.backend.enrichCardOnline(root.backend.currentCard.id)
                                    }
                                }

                                FilterChip {
                                    objectName: "srOpenSourceButton"
                                    visible: String(root.backend.currentCard?.sourceRelPath ?? "").length > 0
                                        && Boolean(HostServices.AlisIntergration?.nexusEnabled)
                                    iconName: Number(root.backend.currentCard?.sourcePage ?? 0) > 0 ? "picture_as_pdf" : "description"
                                    label: Number(root.backend.currentCard?.sourcePage ?? 0) > 0
                                        ? Translation.tr("p.%1").arg(root.backend.currentCard.sourcePage)
                                        : Translation.tr("Source")
                                    tooltipText: String(root.backend.currentCard?.sourceRelPath ?? "")
                                    onClicked: {
                                        const nx = HostServices.AlisIntergration?.nexus ?? HostServices.AlisIntergration?.session?.nexus ?? null
                                        const rel = String(root.backend.currentCard?.sourceRelPath ?? "").trim()
                                        const page = Math.max(0, Math.trunc(Number(root.backend.currentCard?.sourcePage ?? 0) || 0))
                                        if (nx && rel.length > 0 && typeof nx.openSourceTarget === "function") {
                                            GlobalStates.dashboardOpen = false
                                            nx.openSourceTarget(rel, page)
                                        }
                                    }
                                }

                                FilterChip {
                                    objectName: "srBuryCurrentCardButton"
                                    visible: Boolean(root.backend.currentCard?.id)
                                    iconName: "visibility_off"
                                    label: ""
                                    tooltipText: Translation.tr("Bury card until tomorrow (Shift+B)")
                                    onClicked: {
                                        const cid = root.backend.currentCard?.id ?? ""
                                        if (cid && root.backend.buryCard(cid)) {
                                            root.resetCardInteraction(true)
                                            root.statusBannerText = Translation.tr("Card buried until tomorrow")
                                        }
                                    }
                                }

                                FilterChip {
                                    objectName: "srSuspendCurrentCardButton"
                                    visible: Boolean(root.backend.currentCard?.id)
                                    iconName: "pause_circle"
                                    label: ""
                                    badgeColor: "#f59e0b"
                                    tooltipText: Translation.tr("Suspend card from queue (Shift+S)")
                                    onClicked: {
                                        const cid = root.backend.currentCard?.id ?? ""
                                        if (cid && root.backend.suspendCard(cid, true)) {
                                            root.resetCardInteraction(true)
                                            root.statusBannerText = Translation.tr("Card suspended")
                                        }
                                    }
                                }
                            }

                            // =========================================================
                            // MATCHING MODE BOARD (2 Columns: 5 Words Left, 6 Definitions Right)
                            // =========================================================
                            Loader {
                                id: matchingBoardLoader
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                active: root._matchingViewLoaded
                                visible: root.isMatchingMode
                                sourceComponent: Component {
                                    ColumnLayout {
                                        id: srMatchingBoard
                                        objectName: "srMatchingBoard"
                                        spacing: 10

                                // Matching Header & Progress
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    MaterialSymbol {
                                        text: "join_inner"
                                        iconSize: 18
                                        color: Appearance.colors.colPrimary
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: Translation.tr("Match each vocabulary word on the left (1–5) with its definition on the right (A–F). One extra definition is a distractor.")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: root.colSubtext
                                    }

                                    Rectangle {
                                        objectName: "srMatchingProgressBadge"
                                        implicitHeight: 24
                                        implicitWidth: matchProgText.implicitWidth + 16
                                        radius: Appearance.rounding.full
                                        color: root.matchingRoundComplete
                                            ? Qt.alpha("#10b981", 0.18)
                                            : Qt.alpha(Appearance.colors.colPrimary, 0.14)

                                        StyledText {
                                            id: matchProgText
                                            anchors.centerIn: parent
                                            text: Translation.tr("%1 / %2 matched").arg(root.matchingMatchedCount).arg(root.matchingLeftWords.length)
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Bold
                                            color: root.matchingRoundComplete ? "#10b981" : Appearance.colors.colPrimary
                                        }
                                    }
                                }

                                // 2-Column Matching Arena with Middle Line-Drawing Corridor
                                Item {
                                    id: matchingArenaContainer
                                    objectName: "srMatchingArenaContainer"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    RowLayout {
                                        id: matchingColumnsRow
                                        anchors.fill: parent
                                        spacing: 0

                                        // LEFT COLUMN: 5 Compact Vocabulary Words
                                        ColumnLayout {
                                            id: srMatchingLeftColumn
                                            objectName: "srMatchingLeftColumn"
                                            Layout.fillWidth: false
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: Math.round(Math.min(240, Math.max(155, matchingColumnsRow.width * 0.27)))
                                            Layout.minimumWidth: 150
                                            Layout.maximumWidth: Math.round(Math.max(190, matchingColumnsRow.width * 0.30))
                                            spacing: 6
                                            onXChanged: root.requestMatchingLinesRepaint()
                                            onWidthChanged: root.requestMatchingLinesRepaint()

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                StyledText {
                                                    text: Translation.tr("VOCABULARY · TỪ VỰNG (%1)").arg(root.matchingLeftWords.length)
                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                    font.weight: Font.Bold
                                                    font.letterSpacing: 0.5
                                                    color: root.colSubtext
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            Repeater {
                                                id: matchingLeftRepeater
                                                model: root.matchingLeftWords
                                                delegate: RippleButton {
                                                    id: matchWordBtn
                                                    focusPolicy: Qt.NoFocus
                                                    required property var modelData
                                                    required property int index
                                                    objectName: "srMatchingLeftWord-" + index
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Layout.minimumHeight: 38
                                                    implicitHeight: Math.max(40, matchWordRow.implicitHeight + 12)
                                                    buttonRadius: Appearance.rounding.small
                                                    enabled: !Boolean(modelData.matched) && !root.matchingRoundComplete
                                                    opacity: modelData.matched ? 0.68 : 1.0
                                                    readonly property bool isSelected: root.selectedMatchingLeftIndex === index
                                                    readonly property bool isMismatch: root.mismatchLeftIndex === index
                                                    readonly property color stateAccent: modelData.matched
                                                        ? ColorUtils.mix(Appearance.colors.colPrimary, "#10b981", 0.45)
                                                        : isMismatch
                                                        ? Appearance.colors.colError
                                                        : isSelected
                                                        ? Appearance.colors.colPrimary
                                                        : root.colSubtext

                                                    colBackground: modelData.matched
                                                        ? Qt.alpha("#10b981", 0.14)
                                                        : isMismatch
                                                        ? Qt.alpha(Appearance.colors.colError, 0.18)
                                                        : isSelected
                                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.16)
                                                        : root.colSurfaceElevated
                                                    colBackgroundHover: modelData.matched
                                                        ? colBackground
                                                        : Qt.alpha(Appearance.colors.colPrimary, isSelected ? 0.22 : 0.12)

                                                    onClicked: root.selectMatchingLeft(index)
                                                    onXChanged: root.requestMatchingLinesRepaint()
                                                    onYChanged: root.requestMatchingLinesRepaint()
                                                    onWidthChanged: root.requestMatchingLinesRepaint()
                                                    onHeightChanged: root.requestMatchingLinesRepaint()

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        radius: matchWordBtn.buttonRadius
                                                        color: "transparent"
                                                        border.width: (matchWordBtn.modelData.matched || matchWordBtn.isSelected || matchWordBtn.isMismatch) ? 1.5 : 1
                                                        border.color: (matchWordBtn.modelData.matched || matchWordBtn.isSelected || matchWordBtn.isMismatch)
                                                            ? matchWordBtn.stateAccent
                                                            : root.colBorder
                                                    }

                                                    contentItem: Item {
                                                        RowLayout {
                                                            id: matchWordRow
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.leftMargin: 8
                                                            anchors.rightMargin: 8
                                                            spacing: 6

                                                            Rectangle {
                                                                Layout.alignment: Qt.AlignVCenter
                                                                implicitWidth: 20
                                                                implicitHeight: 20
                                                                radius: 5
                                                                color: (matchWordBtn.modelData.matched || matchWordBtn.isSelected || matchWordBtn.isMismatch)
                                                                    ? Qt.alpha(matchWordBtn.stateAccent, 0.24)
                                                                    : root.colBoxHover
                                                                StyledText {
                                                                    anchors.centerIn: parent
                                                                    text: String(matchWordBtn.index + 1)
                                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                                    font.weight: Font.Bold
                                                                    color: (matchWordBtn.modelData.matched || matchWordBtn.isSelected || matchWordBtn.isMismatch)
                                                                        ? matchWordBtn.stateAccent
                                                                        : root.colSubtext
                                                                }
                                                            }

                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                Layout.alignment: Qt.AlignVCenter
                                                                spacing: 1

                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 5

                                                                    Rectangle {
                                                                        visible: Boolean(matchWordBtn.modelData.gender)
                                                                        implicitHeight: 16
                                                                        implicitWidth: mwGenderTxt.implicitWidth + 8
                                                                        radius: 4
                                                                        color: Qt.alpha(root.genderColor(matchWordBtn.modelData.gender), 0.16)
                                                                        StyledText {
                                                                            id: mwGenderTxt
                                                                            anchors.centerIn: parent
                                                                            text: matchWordBtn.modelData.gender ?? ""
                                                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                                                            font.weight: Font.Bold
                                                                            color: root.genderColor(matchWordBtn.modelData.gender)
                                                                        }
                                                                    }

                                                                    StyledText {
                                                                        objectName: "srMatchingLeftWordText-" + matchWordBtn.index
                                                                        Layout.fillWidth: true
                                                                        wrapMode: Text.WordWrap
                                                                        text: matchWordBtn.modelData.front ?? ""
                                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                                        font.weight: Font.Bold
                                                                        color: root.colText
                                                                    }
                                                                }

                                                                RowLayout {
                                                                    visible: Boolean(matchWordBtn.modelData.phonetics || matchWordBtn.modelData.pos || matchWordBtn.modelData.cefrLevel)
                                                                    spacing: 5

                                                                    StyledText {
                                                                        visible: Boolean(matchWordBtn.modelData.phonetics)
                                                                        text: matchWordBtn.modelData.phonetics ?? ""
                                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                                        color: Appearance.colors.colPrimary
                                                                    }

                                                                    StyledText {
                                                                        visible: Boolean(matchWordBtn.modelData.pos)
                                                                        text: root.formatPosLabel(matchWordBtn.modelData.pos)
                                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                                        color: root.colSubtext
                                                                    }

                                                                    StyledText {
                                                                        visible: Boolean(matchWordBtn.modelData.cefrLevel)
                                                                        text: matchWordBtn.modelData.cefrLevel ?? ""
                                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                                        font.weight: Font.Bold
                                                                        color: root.cefrColor(matchWordBtn.modelData.cefrLevel)
                                                                    }
                                                                }
                                                            }

                                                            MaterialSymbol {
                                                                visible: Boolean(matchWordBtn.modelData.matched) || matchWordBtn.isMismatch
                                                                Layout.alignment: Qt.AlignVCenter
                                                                text: matchWordBtn.modelData.matched ? "check_circle" : "cancel"
                                                                iconSize: 16
                                                                color: matchWordBtn.stateAccent
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // MIDDLE CORRIDOR: Dedicated space for connecting match lines
                                        Item {
                                            id: srMatchingCorridor
                                            objectName: "srMatchingCorridor"
                                            Layout.fillWidth: false
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: Math.round(Math.min(124, Math.max(76, matchingColumnsRow.width * 0.13)))
                                            Layout.minimumWidth: 72
                                            onXChanged: root.requestMatchingLinesRepaint()
                                            onWidthChanged: root.requestMatchingLinesRepaint()
                                        }

                                        // RIGHT COLUMN: 6 Definitions (5 Matches + 1 Distractor)
                                        ColumnLayout {
                                            id: srMatchingRightColumn
                                            objectName: "srMatchingRightColumn"
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: Math.max(240, matchingColumnsRow.width - srMatchingLeftColumn.width - srMatchingCorridor.width)
                                            spacing: 6
                                            onXChanged: root.requestMatchingLinesRepaint()
                                            onWidthChanged: root.requestMatchingLinesRepaint()

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                StyledText {
                                                    text: Translation.tr("DEFINITIONS · ĐỊNH NGHĨA (%1)").arg(root.matchingRightDefs.length)
                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                    font.weight: Font.Bold
                                                    font.letterSpacing: 0.5
                                                    color: root.colSubtext
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            Repeater {
                                                id: matchingRightRepeater
                                                model: root.matchingRightDefs
                                                delegate: RippleButton {
                                                    id: matchDefBtn
                                                    focusPolicy: Qt.NoFocus
                                                    required property var modelData
                                                    required property int index
                                                    objectName: "srMatchingRightDef-" + index
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Layout.minimumHeight: 42
                                                    implicitHeight: Math.max(44, matchDefRow.implicitHeight + 14)
                                                    buttonRadius: Appearance.rounding.small
                                                    enabled: !Boolean(modelData.matched) && !root.matchingRoundComplete
                                                    opacity: modelData.matched
                                                        ? 0.68
                                                        : (root.matchingRoundComplete && modelData.isDistractor ? 0.48 : 1.0)
                                                    readonly property bool isSelected: root.selectedMatchingRightIndex === index
                                                    readonly property bool isMismatch: root.mismatchRightIndex === index
                                                    readonly property color stateAccent: modelData.matched
                                                        ? ColorUtils.mix(Appearance.colors.colPrimary, "#10b981", 0.45)
                                                        : isMismatch
                                                        ? Appearance.colors.colError
                                                        : isSelected
                                                        ? Appearance.colors.colPrimary
                                                        : root.colSubtext

                                                    colBackground: modelData.matched
                                                        ? Qt.alpha("#10b981", 0.14)
                                                        : isMismatch
                                                        ? Qt.alpha(Appearance.colors.colError, 0.18)
                                                        : isSelected
                                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.16)
                                                        : root.colSurfaceElevated
                                                    colBackgroundHover: modelData.matched
                                                        ? colBackground
                                                        : Qt.alpha(Appearance.colors.colPrimary, isSelected ? 0.22 : 0.12)

                                                    onClicked: root.selectMatchingRight(index)
                                                    onXChanged: root.requestMatchingLinesRepaint()
                                                    onYChanged: root.requestMatchingLinesRepaint()
                                                    onWidthChanged: root.requestMatchingLinesRepaint()
                                                    onHeightChanged: root.requestMatchingLinesRepaint()

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        radius: matchDefBtn.buttonRadius
                                                        color: "transparent"
                                                        border.width: (matchDefBtn.modelData.matched || matchDefBtn.isSelected || matchDefBtn.isMismatch) ? 1.5 : 1
                                                        border.color: (matchDefBtn.modelData.matched || matchDefBtn.isSelected || matchDefBtn.isMismatch)
                                                            ? matchDefBtn.stateAccent
                                                            : root.colBorder
                                                    }

                                                    contentItem: Item {
                                                        RowLayout {
                                                            id: matchDefRow
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 10
                                                            spacing: 8

                                                            Rectangle {
                                                                Layout.alignment: Qt.AlignVCenter
                                                                implicitWidth: 22
                                                                implicitHeight: 22
                                                                radius: 6
                                                                color: (matchDefBtn.modelData.matched || matchDefBtn.isSelected || matchDefBtn.isMismatch)
                                                                    ? Qt.alpha(matchDefBtn.stateAccent, 0.24)
                                                                    : root.colBoxHover
                                                                StyledText {
                                                                    anchors.centerIn: parent
                                                                    text: ["A", "B", "C", "D", "E", "F"][matchDefBtn.index] ?? String(matchDefBtn.index + 1)
                                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                                    font.weight: Font.Bold
                                                                    color: (matchDefBtn.modelData.matched || matchDefBtn.isSelected || matchDefBtn.isMismatch)
                                                                        ? matchDefBtn.stateAccent
                                                                        : root.colSubtext
                                                                }
                                                            }

                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                Layout.alignment: Qt.AlignVCenter
                                                                spacing: 2

                                                                StyledText {
                                                                    objectName: "srMatchingRightDefText-" + matchDefBtn.index
                                                                    Layout.fillWidth: true
                                                                    wrapMode: Text.WordWrap
                                                                    text: root.maskedStudyText(matchDefBtn.modelData.definitionEn, matchDefBtn.modelData, matchDefBtn.modelData.matched || root.matchingRoundComplete)
                                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                                    font.weight: Font.Medium
                                                                    color: root.colText
                                                                }

                                                                StyledText {
                                                                    visible: Boolean(matchDefBtn.modelData.meaningVi)
                                                                    Layout.fillWidth: true
                                                                    wrapMode: Text.WordWrap
                                                                    text: root.maskedStudyText(matchDefBtn.modelData.meaningVi, matchDefBtn.modelData, matchDefBtn.modelData.matched || root.matchingRoundComplete)
                                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                                    color: root.colSubtext
                                                                }
                                                            }

                                                            Rectangle {
                                                                visible: root.matchingRoundComplete && Boolean(matchDefBtn.modelData.isDistractor)
                                                                Layout.alignment: Qt.AlignVCenter
                                                                implicitWidth: distractorBadgeText.implicitWidth + 10
                                                                implicitHeight: 20
                                                                radius: 5
                                                                color: root.colBoxHover
                                                                StyledText {
                                                                    id: distractorBadgeText
                                                                    anchors.centerIn: parent
                                                                    text: Translation.tr("Distractor")
                                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                                    color: root.colSubtext
                                                                }
                                                            }

                                                            MaterialSymbol {
                                                                visible: Boolean(matchDefBtn.modelData.matched) || matchDefBtn.isMismatch
                                                                Layout.alignment: Qt.AlignVCenter
                                                                text: matchDefBtn.modelData.matched ? "check_circle" : "cancel"
                                                                iconSize: 18
                                                                color: matchDefBtn.stateAccent
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Connecting Lines Canvas across the Middle Corridor
                                    Canvas {
                                        id: matchingLinesCanvas
                                        objectName: "srMatchingLinesCanvas"
                                        anchors.fill: parent
                                        z: 5
                                        antialiasing: true
                                        Component.onCompleted: root.matchingLinesCanvas = matchingLinesCanvas

                                        readonly property int matchedLinesCount: root.matchingMatchedCount
                                        readonly property bool hasMismatchLine: root.mismatchLeftIndex >= 0 && root.mismatchRightIndex >= 0
                                        readonly property color matchedStrokeColor: ColorUtils.mix(Appearance.colors.colPrimary, "#10b981", 0.45)
                                        readonly property color mismatchStrokeColor: Appearance.colors.colError
                                        property int paintedMatchedLinesCount: 0
                                        property bool paintedMismatchLine: false
                                        property var paintedSegments: []

                                        onWidthChanged: root.requestMatchingLinesRepaint()
                                        onHeightChanged: root.requestMatchingLinesRepaint()
                                        onVisibleChanged: if (visible) root.requestMatchingLinesRepaint()
                                        onMatchedStrokeColorChanged: root.requestMatchingLinesRepaint()
                                        onMismatchStrokeColorChanged: root.requestMatchingLinesRepaint()

                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)

                                            const leftCount = matchingLeftRepeater.count
                                            const rightCount = matchingRightRepeater.count
                                            const leftWords = root.matchingLeftWords ?? []
                                            const rightDefs = root.matchingRightDefs ?? []

                                            // 1. Draw port anchors on right edge of left cards & left edge of right cards
                                            for (let i = 0; i < leftCount; i++) {
                                                const leftBtn = matchingLeftRepeater.itemAt(i)
                                                if (!leftBtn) continue
                                                const pt = leftBtn.mapToItem(matchingLinesCanvas, leftBtn.width, leftBtn.height * 0.5)
                                                const wItem = leftWords[i]
                                                const isMatched = Boolean(wItem?.matched)
                                                const isErr = root.mismatchLeftIndex === i
                                                const isSel = root.selectedMatchingLeftIndex === i
                                                ctx.beginPath()
                                                ctx.arc(pt.x, pt.y, (isMatched || isSel || isErr) ? 4.2 : 3.0, 0, Math.PI * 2)
                                                ctx.fillStyle = isMatched
                                                    ? matchedStrokeColor
                                                    : isErr
                                                    ? mismatchStrokeColor
                                                    : isSel
                                                    ? Appearance.colors.colPrimary
                                                    : Qt.alpha(root.colSubtext, 0.42)
                                                ctx.fill()
                                            }

                                            for (let j = 0; j < rightCount; j++) {
                                                const rightBtn = matchingRightRepeater.itemAt(j)
                                                if (!rightBtn) continue
                                                const pt = rightBtn.mapToItem(matchingLinesCanvas, 0, rightBtn.height * 0.5)
                                                const dItem = rightDefs[j]
                                                const isMatched = Boolean(dItem?.matched)
                                                const isErr = root.mismatchRightIndex === j
                                                const isSel = root.selectedMatchingRightIndex === j
                                                ctx.beginPath()
                                                ctx.arc(pt.x, pt.y, (isMatched || isSel || isErr) ? 4.2 : 3.0, 0, Math.PI * 2)
                                                ctx.fillStyle = isMatched
                                                    ? matchedStrokeColor
                                                    : isErr
                                                    ? mismatchStrokeColor
                                                    : isSel
                                                    ? Appearance.colors.colPrimary
                                                    : Qt.alpha(root.colSubtext, 0.42)
                                                ctx.fill()
                                            }

                                            const drawConnector = (p1, p2, strokeColor, glowColor, isDashed) => {
                                                const dx = Math.max(24, (p2.x - p1.x) * 0.48)
                                                ctx.save()
                                                ctx.lineCap = "round"
                                                ctx.lineJoin = "round"

                                                // Outer soft glow
                                                ctx.beginPath()
                                                ctx.setLineDash([])
                                                ctx.moveTo(p1.x, p1.y)
                                                ctx.bezierCurveTo(p1.x + dx, p1.y, p2.x - dx, p2.y, p2.x, p2.y)
                                                ctx.strokeStyle = glowColor
                                                ctx.lineWidth = 6.0
                                                ctx.stroke()

                                                // Crisp inner curve
                                                ctx.beginPath()
                                                if (isDashed)
                                                    ctx.setLineDash([5, 4])
                                                else
                                                    ctx.setLineDash([])
                                                ctx.moveTo(p1.x, p1.y)
                                                ctx.bezierCurveTo(p1.x + dx, p1.y, p2.x - dx, p2.y, p2.x, p2.y)
                                                ctx.strokeStyle = strokeColor
                                                ctx.lineWidth = 2.4
                                                ctx.stroke()

                                                // Crisp endpoint port circles on top of glow
                                                ctx.setLineDash([])
                                                ctx.beginPath()
                                                ctx.arc(p1.x, p1.y, 4.2, 0, Math.PI * 2)
                                                ctx.arc(p2.x, p2.y, 4.2, 0, Math.PI * 2)
                                                ctx.fillStyle = strokeColor
                                                ctx.fill()

                                                ctx.restore()
                                            }

                                            // 2. Draw smooth Bezier curves for all matched pairs
                                            let drawnMatched = 0
                                            const segments = []
                                            for (let i = 0; i < leftWords.length; i++) {
                                                const wItem = leftWords[i]
                                                if (!wItem || !wItem.matched) continue
                                                const leftBtn = matchingLeftRepeater.itemAt(i)
                                                if (!leftBtn) continue
                                                let matchedRightIdx = -1
                                                for (let j = 0; j < rightDefs.length; j++) {
                                                    const dItem = rightDefs[j]
                                                    if (dItem && dItem.matched && !dItem.isDistractor && String(dItem.targetCardId) === String(wItem.id)) {
                                                        matchedRightIdx = j
                                                        break
                                                    }
                                                }
                                                if (matchedRightIdx < 0) continue
                                                const rightBtn = matchingRightRepeater.itemAt(matchedRightIdx)
                                                if (!rightBtn) continue

                                                const p1 = leftBtn.mapToItem(matchingLinesCanvas, leftBtn.width, leftBtn.height * 0.5)
                                                const p2 = rightBtn.mapToItem(matchingLinesCanvas, 0, rightBtn.height * 0.5)
                                                drawConnector(p1, p2, matchedStrokeColor, Qt.alpha(matchedStrokeColor, 0.22), false)
                                                drawnMatched++
                                                segments.push({
                                                    leftIndex: i,
                                                    rightIndex: matchedRightIdx,
                                                    x1: p1.x,
                                                    y1: p1.y,
                                                    x2: p2.x,
                                                    y2: p2.y
                                                })
                                            }

                                            // 3. Draw error Bezier curve for active mismatch
                                            let drawnMismatch = false
                                            if (root.mismatchLeftIndex >= 0 && root.mismatchRightIndex >= 0) {
                                                const errLeftBtn = matchingLeftRepeater.itemAt(root.mismatchLeftIndex)
                                                const errRightBtn = matchingRightRepeater.itemAt(root.mismatchRightIndex)
                                                if (errLeftBtn && errRightBtn) {
                                                    const p1 = errLeftBtn.mapToItem(matchingLinesCanvas, errLeftBtn.width, errLeftBtn.height * 0.5)
                                                    const p2 = errRightBtn.mapToItem(matchingLinesCanvas, 0, errRightBtn.height * 0.5)
                                                    drawConnector(p1, p2, mismatchStrokeColor, Qt.alpha(mismatchStrokeColor, 0.24), true)
                                                    drawnMismatch = true
                                                }
                                            }

                                            paintedMatchedLinesCount = drawnMatched
                                            paintedMismatchLine = drawnMismatch
                                            paintedSegments = segments
                                        }
                                    }
                                }

                                // Round Complete Action Bar
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: root.matchingRoundComplete
                                    spacing: 10

                                    MaterialSymbol {
                                        text: "verified"
                                        iconSize: 18
                                        color: "#10b981"
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Round complete! All %1 vocabulary words matched.").arg(root.matchingLeftWords.length)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: "#10b981"
                                    }

                                    RippleButton {
                                        objectName: "srMatchingContinueButton"
                                        focusPolicy: Qt.NoFocus
                                        implicitWidth: Math.max(170, matchContinueRow.implicitWidth + 28)
                                        implicitHeight: 38
                                        buttonRadius: Appearance.rounding.full
                                        colBackground: Appearance.colors.colPrimaryContainer
                                        colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                                        onClicked: root.finishMatchingRound()

                                        contentItem: Item {
                                            Row {
                                                id: matchContinueRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: Translation.tr("Continue (Space)")
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    font.weight: Font.DemiBold
                                                    color: Appearance.colors.colOnPrimaryContainer
                                                }
                                                MaterialSymbol {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "arrow_forward"
                                                    iconSize: 16
                                                    color: Appearance.colors.colOnPrimaryContainer
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                                }
                            }

                            // Prompt Section (Single-Card Modes: Multiple Choice, Cloze Reading, Flashcard)
                            Loader {
                                id: singleCardViewLoader
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                active: root._singleCardViewLoaded
                                visible: !root.isMatchingMode
                                sourceComponent: Component {
                                    ColumnLayout {
                                        spacing: 14

                            ColumnLayout {
                                id: promptSectionLayout
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                spacing: 8

                                // Mode prompt subtitle
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: root.backend.studyMode !== "flashcard"
                                    text: root.backend.studyMode === "mc"
                                        ? Translation.tr("Choose the correct definition for:")
                                        : Translation.tr("Complete the missing cloze term:")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }

                                // Main Front Display (Word/Prompt + Inline Example Box on the same row)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    // German der/die/das color pill (shown on front in Flashcard & MC mode)
                                    Rectangle {
                                        visible: (root.backend.studyMode === "flashcard" || root.backend.studyMode === "mc")
                                            && Boolean(root.backend.currentCard?.gender)
                                        implicitHeight: 30
                                        implicitWidth: genderBadgeText.implicitWidth + 18
                                        radius: Appearance.rounding.small
                                        color: Qt.alpha(root.genderColor(root.backend.currentCard?.gender), 0.16)
                                        StyledText {
                                            id: genderBadgeText
                                            anchors.centerIn: parent
                                            text: root.backend.currentCard?.gender ?? ""
                                            font.pixelSize: Appearance.font.pixelSize.normal
                                            font.weight: Font.Bold
                                            color: root.genderColor(root.backend.currentCard?.gender)
                                        }
                                    }

                                    StyledText {
                                        objectName: "srCardPromptText"
                                        Layout.fillWidth: !topExampleBox.visible
                                        Layout.maximumWidth: topExampleBox.visible
                                            ? Math.max(150, Math.round(promptSectionLayout.width * 0.36))
                                            : Math.max(150, promptSectionLayout.width)
                                        wrapMode: Text.WordWrap
                                        text: {
                                            const card = root.backend.currentCard
                                            if (!card) return ""
                                            if (root.backend.studyMode === "cloze")
                                                return root.maskedStudyText(root.backend.renderClozeFront(card), card)
                                            return card.headword || card.front || ""
                                        }
                                        font.pixelSize: (root.backend.studyMode === "flashcard" || root.backend.studyMode === "mc") ? 26 : 20
                                        font.weight: Font.Bold
                                        color: root.colText
                                    }

                                    // Inline Contextual Example sentence with EX badge (same row as word)
                                    Rectangle {
                                        id: topExampleBox
                                        objectName: "srStudyTopExampleBox"
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        visible: (root.backend.studyMode === "flashcard"
                                                || root.backend.studyMode === "mc"
                                                || (root.answerRevealed && root.backend.studyMode !== "cloze"))
                                            && Boolean(root.backend.currentCard?.example || root.backend.currentCard?.clozeText)
                                        implicitHeight: Math.max(34, topExampleRow.implicitHeight + 14)
                                        radius: Appearance.rounding.small
                                        color: ColorUtils.applyAlpha(ColorUtils.mix(root.colSurfaceElevated, Appearance.colors.colPrimary, 0.88), Math.max(0.92, root.colSurface.a))
                                        border.width: 1
                                        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.24)

                                        RowLayout {
                                            id: topExampleRow
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            anchors.topMargin: 7
                                            anchors.bottomMargin: 7
                                            spacing: 8

                                            DetailTag {
                                                Layout.alignment: Qt.AlignTop
                                                Layout.topMargin: 1
                                                label: "EX"
                                                color: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                                            }

                                            StyledText {
                                                id: contextClozeText
                                                objectName: "srStudyTopExampleText"
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                textFormat: Text.StyledText
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: Qt.alpha(root.colText, 0.90)
                                                text: root.formatContextExampleRich(root.backend.currentCard, root.answerRevealed)
                                            }
                                        }
                                    }
                                }

                                // Phonetics (IPA) + Plural + Prefix/Root/Suffix Morphology on the same row
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: (root.backend.studyMode === "flashcard" || root.backend.studyMode === "mc")
                                        && Boolean((root.backend.currentCard?.phonetics ?? "").length
                                            || (root.backend.currentCard?.plural ?? "").length
                                            || root.formatCardMorphology(root.backend.currentCard).length)
                                    spacing: 10

                                    StyledText {
                                        visible: Boolean(root.backend.currentCard?.phonetics)
                                        text: root.backend.currentCard?.phonetics ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.normal
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        visible: Boolean(root.backend.currentCard?.plural)
                                        text: "Pl.: " + (root.backend.currentCard?.plural ?? "")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: root.colSubtext
                                    }
                                    MorphologyStrip {
                                        objectName: "srStudyMorphologyStrip"
                                        Layout.fillWidth: false
                                        visible: morphText.length > 0
                                        morphText: root.formatCardMorphology(root.backend.currentCard)
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // Meaning cue + Type-to-check input + Quick 1-4 / 0 word choices in Cloze mode
                                Loader {
                                    id: clozeSectionLoader
                                    Layout.fillWidth: true
                                    active: root._clozeViewLoaded
                                    visible: root.backend.studyMode === "cloze"
                                    sourceComponent: Component {
                                        ColumnLayout {
                                            spacing: 8

                                    StyledText {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: Translation.tr("Meaning cue: %1").arg(root.maskedClozeMeaningCue(root.backend.currentCard))
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: root.colSubtext
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        StyledTextField {
                                            id: clozeInputField
                                            objectName: "srClozeInput"
                                            Layout.fillWidth: true
                                            Component.onCompleted: root.clozeInputField = clozeInputField
                                            readOnly: root.answerRevealed
                                            placeholderText: Translation.tr("Type the missing word or press 1–4 to pick (0 to reveal)...")
                                            text: root.typedClozeAttempt
                                            onTextEdited: root.typedClozeAttempt = text
                                            onTextChanged: if (root.typedClozeAttempt !== text) root.typedClozeAttempt = text
                                            onAccepted: if (!root.answerRevealed) root.checkClozeAttempt()
                                            Keys.onPressed: event => {
                                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Z && (root.answerRevealed || clozeInputField.text.length === 0)) {
                                                    clozeInputField.focus = false
                                                    root.forceActiveFocus()
                                                    root.triggerStudyShortcut("undo", true)
                                                    event.accepted = true
                                                    return
                                                }
                                                if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                                                    if (event.key === Qt.Key_Space && (root.answerRevealed || clozeInputField.text.trim().length === 0)) {
                                                        clozeInputField.focus = false
                                                        root.forceActiveFocus()
                                                        root.triggerStudyShortcut("space", true)
                                                        event.accepted = true
                                                        return
                                                    }
                                                    let shortcutAction = ""
                                                    if (event.key === Qt.Key_0) {
                                                        shortcutAction = root.answerRevealed ? "again" : "cloze-reveal"
                                                    } else if (event.key === Qt.Key_1) {
                                                        shortcutAction = root.answerRevealed ? "hard" : "cloze-pick-0"
                                                    } else if (event.key === Qt.Key_2) {
                                                        shortcutAction = root.answerRevealed ? "good" : "cloze-pick-1"
                                                    } else if (event.key === Qt.Key_3) {
                                                        shortcutAction = root.answerRevealed ? "easy" : "cloze-pick-2"
                                                    } else if (event.key === Qt.Key_4) {
                                                        shortcutAction = root.answerRevealed ? "easy" : "cloze-pick-3"
                                                    }
                                                    if (shortcutAction.length > 0 && !root.clozeNumericTypingActive) {
                                                        clozeInputField.focus = false
                                                        root.forceActiveFocus()
                                                        root.triggerStudyShortcut(shortcutAction, true)
                                                        event.accepted = true
                                                        return
                                                    }
                                                }
                                            }
                                        }

                                        FilterChip {
                                            objectName: "srCheckClozeButton"
                                            iconName: "check"
                                            label: Translation.tr("Check")
                                            enabled: !root.answerRevealed
                                            activeChip: !root.answerRevealed
                                            onClicked: root.checkClozeAttempt()
                                        }
                                    }

                                    // Cloze Quick Word Choices (1–4) + 0 Reveal
                                    Flow {
                                        id: srClozeWordBank
                                        objectName: "srClozeWordBank"
                                        Layout.fillWidth: true
                                        visible: root.multipleChoiceOptions.length > 0
                                        spacing: 6

                                        Repeater {
                                            model: root.multipleChoiceOptions
                                            delegate: RippleButton {
                                                id: clozeChoiceChip
                                                focusPolicy: Qt.NoFocus
                                                required property var modelData
                                                required property int index
                                                objectName: "srClozeOption-" + index
                                                implicitHeight: 28
                                                implicitWidth: clozeChoiceRow.implicitWidth + 18
                                                buttonRadius: Appearance.rounding.full
                                                enabled: !root.answerRevealed
                                                readonly property bool isChosen: root.selectedChoiceIndex === index
                                                readonly property bool isRight: Boolean(modelData.isCorrect)
                                                opacity: (!root.answerRevealed || isRight || isChosen) ? 1.0 : 0.55
                                                colBackground: !root.answerRevealed
                                                    ? root.colSurfaceElevated
                                                    : isRight
                                                    ? Qt.alpha("#10b981", 0.18)
                                                    : isChosen
                                                    ? Qt.alpha("#ef4444", 0.18)
                                                    : root.colSurfaceElevated
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                                                onClicked: root.selectClozeChoice(index)

                                                contentItem: Item {
                                                    Row {
                                                        id: clozeChoiceRow
                                                        anchors.centerIn: parent
                                                        spacing: 5
                                                        StyledText {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: String(clozeChoiceChip.index + 1) + " ·"
                                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                                            font.weight: Font.Bold
                                                            color: Appearance.colors.colPrimary
                                                        }
                                                        StyledText {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: clozeChoiceChip.modelData.headword || clozeChoiceChip.modelData.front || ""
                                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                                            font.weight: Font.DemiBold
                                                            color: root.colText
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        RippleButton {
                                            objectName: "srClozeRevealShortcutChip"
                                            focusPolicy: Qt.NoFocus
                                            visible: !root.answerRevealed
                                            implicitHeight: 28
                                            implicitWidth: clozeZeroRow.implicitWidth + 18
                                            buttonRadius: Appearance.rounding.full
                                            colBackground: root.colSurfaceElevated
                                            colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                                            onClicked: root.triggerStudyShortcut("cloze-reveal", true)

                                            contentItem: Item {
                                                Row {
                                                    id: clozeZeroRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "0 · " + Translation.tr("Reveal")
                                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                                        font.weight: Font.Medium
                                                        color: root.colSubtext
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Cloze feedback badge
                                    StyledText {
                                        visible: root.clozeCheckState.length > 0
                                        text: root.clozeCheckState === "exact"
                                            ? Translation.tr("Exact match!")
                                            : root.clozeCheckState === "close"
                                            ? Translation.tr("Close match — check spelling/article below.")
                                            : Translation.tr("Not quite — review the target term below.")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: root.clozeCheckState === "exact"
                                            ? "#10b981"
                                            : root.clozeCheckState === "close" ? "#f59e0b" : "#ef4444"
                                    }
                                }
                                    }
                                }
                            }

                            // Externalized 4-Option Multiple Choice Grid (remains visible before & after selection)
                            Loader {
                                id: mcGridLoader
                                Layout.fillWidth: true
                                active: root._mcViewLoaded
                                visible: root.isMultipleChoiceMode
                                asynchronous: false
                                function _syncSource(): void {
                                    if (active && status === Loader.Null)
                                        setSource(Qt.resolvedUrl("views/SrMcOptionsView.qml"), { hostRoot: root });
                                    else if (!active)
                                        source = "";
                                }
                                onActiveChanged: _syncSource()
                                Component.onCompleted: _syncSource()
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: !root.answerRevealed && root.isMultipleChoiceMode
                            }

                            // Reveal Button (when answer is still hidden in non-MC, non-Matching modes)
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: !root.answerRevealed && !root.isMultipleChoiceMode && !root.isMatchingMode

                                RippleButton {
                                    objectName: "srRevealButton"
                                    focusPolicy: Qt.NoFocus
                                    anchors.centerIn: parent
                                    implicitWidth: Math.max(220, revealRow.implicitWidth + 36)
                                    implicitHeight: 42
                                    buttonRadius: Appearance.rounding.full
                                    colBackground: Appearance.colors.colPrimaryContainer
                                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                                    onClicked: {
                                        root.answerRevealed = true
                                        root.focusPrimarySurface()
                                    }
                                    contentItem: Item {
                                        Row {
                                            id: revealRow
                                            anchors.centerIn: parent
                                            spacing: 8
                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "visibility"
                                                iconSize: 19
                                                color: Appearance.colors.colOnPrimaryContainer
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Translation.tr("Reveal Answer (Space)")
                                                font.pixelSize: Appearance.font.pixelSize.normal
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnPrimaryContainer
                                            }
                                        }
                                    }
                                }
                            }

                            // Externalized Revealed Answer Panel
                            Loader {
                                id: revealedPanelLoader
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                active: root._revealedViewLoaded
                                visible: root.answerRevealed && !root.isMatchingMode
                                asynchronous: false
                                function _syncSource(): void {
                                    if (active && status === Loader.Null)
                                        setSource(Qt.resolvedUrl("views/SrRevealedPanelView.qml"), { hostRoot: root });
                                    else if (!active)
                                        source = "";
                                }
                                onActiveChanged: _syncSource()
                                Component.onCompleted: _syncSource()
                            }
                                    }
                                }
                            }
                        }
                    }

                    // Caught-up / Empty Queue View
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: !root.showStudyArenaCard
                        radius: Appearance.rounding.small
                        color: root.colSurface
                        border.width: 0

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(480, parent.width - 40)
                            spacing: 12

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: "task_alt"
                                iconSize: 40
                                color: "#10b981"
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("You're all caught up for this filter!")
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                                color: root.colText
                            }

                            StyledText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("Use Boost to practice ahead of schedule, drill difficult vocabulary, or capture new terms with automatic IPA, POS, CEFR, and synonym detection.")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: root.colSubtext
                            }

                            Flow {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                FilterChip {
                                    objectName: "srEmptyBoostAhead"
                                    iconName: "bolt"
                                    label: Translation.tr("Practice Ahead (+3d)")
                                    activeChip: true
                                    badgeColor: "#f59e0b"
                                    onClicked: root.backend.startBoost("ahead")
                                }
                                FilterChip {
                                    objectName: "srEmptyBoostHard"
                                    iconName: "local_fire_department"
                                    label: Translation.tr("Hard & Leeches")
                                    badgeColor: "#ef4444"
                                    onClicked: root.backend.startBoost("hard")
                                }
                                FilterChip {
                                    objectName: "srEmptyBoostCram"
                                    iconName: "all_inclusive"
                                    label: Translation.tr("Cram All")
                                    badgeColor: "#a855f7"
                                    onClicked: root.backend.startBoost("cram", Math.max(7, root.backend.boostAheadDays))
                                }
                                FilterChip {
                                    objectName: "srEmptyGoCapture"
                                    iconName: "add_circle"
                                    label: Translation.tr("Capture")
                                    onClicked: root.subTab = "capture"
                                }
                            }
                        }
                    }
                }

                // Right Sidebar: CEFR Mastery & Instant Quick-Add
                Rectangle {
                    Layout.preferredWidth: 276
                    Layout.fillHeight: true
                    visible: root.width >= 860
                    radius: Appearance.rounding.small
                    color: root.colSurface
                    border.width: 0

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        StyledText {
                            text: Translation.tr("CEFR Mastery")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Bold
                            color: root.colText
                        }

                        // A1 - C2 Progress Bars
                        Repeater {
                            model: ["A1", "A2", "B1", "B2", "C1", "C2"]
                            delegate: ColumnLayout {
                                required property string modelData
                                Layout.fillWidth: true
                                spacing: 3
                                readonly property int totalAtLevel: root.backend.analytics?.cefrCounts?.[modelData] ?? 0
                                readonly property int masteredAtLevel: root.backend.analytics?.cefrMastered?.[modelData] ?? 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Rectangle {
                                        width: 28
                                        height: 18
                                        radius: 4
                                        color: Qt.alpha(root.cefrColor(modelData), 0.18)
                                        StyledText {
                                            anchors.centerIn: parent
                                            text: modelData
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Bold
                                            color: root.cefrColor(modelData)
                                        }
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("%1 / %2 mastered").arg(masteredAtLevel).arg(totalAtLevel)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.colSubtext
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 6
                                    radius: 3
                                    color: root.colSurfaceElevated
                                    Rectangle {
                                        width: parent.width * (parent.parent.totalAtLevel > 0
                                            ? Math.min(1, parent.parent.masteredAtLevel / parent.parent.totalAtLevel)
                                            : 0)
                                        height: parent.height
                                        radius: 3
                                        color: root.cefrColor(modelData)
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: root.colBorder }

                        // Maturity Summary
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 4
                            columnSpacing: 8

                            StyledText {
                                text: Translation.tr("New: %1").arg(root.backend.analytics?.newCount ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: Translation.tr("Young: %1").arg(root.backend.analytics?.youngCount ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                            StyledText {
                                text: Translation.tr("Mature: %1").arg(root.backend.analytics?.matureCount ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: "#10b981"
                            }
                            StyledText {
                                text: Translation.tr("Leeches: %1").arg(root.backend.analytics?.leechCount ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: "#ef4444"
                            }
                        }

                        Item { Layout.fillHeight: true }

                        Rectangle { Layout.fillWidth: true; height: 1; color: root.colBorder }

                        // Instant One-Line Capture
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MaterialSymbol {
                                text: "flash_on"
                                iconSize: 15
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Quick Capture")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: root.colText
                            }
                        }

                        StyledTextField {
                            id: sidebarQuickInput
                            objectName: "srQuickAddField"
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("word - meaning // example")
                            onAccepted: {
                                if (!text.trim().length) return
                                const count = root.backend.importQuickText(
                                    text,
                                    root.backend.selectedDeck === "all" ? "Default" : root.backend.selectedDeck,
                                    root.backend.selectedLanguage === "all"
                                        ? (root.backend.options?.defaultLanguage ?? "en")
                                        : root.backend.selectedLanguage,
                                    "vocabulary"
                                )
                                if (count > 0) {
                                    root.statusBannerText = Translation.tr("Captured %1 card").arg(count)
                                    text = ""
                                }
                            }
                        }
                    }
                }

                // Externalized Right Sidebar 2: Study-Tracker Analytics & Activity Heatmap
                Loader {
                    id: analyticsColumnLoader
                    Layout.preferredWidth: 276
                    Layout.fillHeight: true
                    active: root.subTab === "study" && root.width >= 860
                    visible: active
                    asynchronous: false
                    function _syncSource(): void {
                        if (active && status === Loader.Null)
                            setSource(Qt.resolvedUrl("views/SrAnalyticsColumn.qml"), { hostRoot: root });
                        else if (!active)
                            source = "";
                    }
                    onActiveChanged: _syncSource()
                    Component.onCompleted: _syncSource()
                }
            }

            // =================================================================
            // SUB-TAB 2: AUTO-SYNTAX & SMART COMPOSER
            // =================================================================
            // =================================================================
            // SUB-TAB 2: AUTO-SYNTAX & SMART COMPOSER
            // =================================================================
            Loader {
                id: capturePaneLoader
                anchors.fill: parent
                active: root._captureLoaded
                visible: root.subTab === "capture"
                asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
                function _ensureSource() {
                    if (active && status === Loader.Null)
                        setSource("views/SrCaptureView.qml", { hostRoot: root })
                }
                onActiveChanged: {
                    if (active)
                        _ensureSource()
                    else
                        source = ""
                }
                Component.onCompleted: _ensureSource()
                onLoaded: root.syncComposerFieldsFromState()
            }

            // =================================================================
            // SUB-TAB 3: LIBRARY & DECK BROWSER
            // =================================================================
            Loader {
                id: libraryPaneLoader
                anchors.fill: parent
                active: root._libraryLoaded
                visible: root.subTab === "library"
                asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
                function _ensureSource() {
                    if (active && status === Loader.Null)
                        setSource("views/SrLibraryView.qml", { hostRoot: root })
                }
                onActiveChanged: {
                    if (active)
                        _ensureSource()
                    else
                        source = ""
                }
                Component.onCompleted: _ensureSource()
            }
        }
    }
}
