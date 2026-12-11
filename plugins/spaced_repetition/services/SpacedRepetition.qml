pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.services
import qs.services as HostServices
import QtQuick
import Quickshell
import Quickshell.Io
import "SpacedRepetitionEngine.js" as Engine
import "SpacedRepetitionLexicon.js" as Lexicon
import "SpacedRepetitionPrompts.js" as Prompts

Item {
    id: root

    property string filePath: Directories.nexusSpacedRepetitionPath
    readonly property string legacyFilePath: Directories.spacedRepetitionPath
    property bool _usingCustomPath: false
    property bool _legacyMigrationChecked: false
    property string lookupScriptPath: (HostServices.AlisIntergration?.spacedRepetitionLookupScriptPath?.() ?? "")
        || decodeURIComponent(String(Qt.resolvedUrl("../scripts/integrations/lookup_word_level.py")).replace(/^file:\/\//, ""))
    property string vocabSyncScriptPath: decodeURIComponent(String(Qt.resolvedUrl("../scripts/integrations/nexus_vocab_sync.py")).replace(/^file:\/\//, ""))
    property var cards: []
    property var historyByDay: ({})
    property var retainedStorageFields: ({})
    property int nextId: 100
    property bool ready: false
    property bool lookupBusy: false
    property bool pronouncing: false
    property var lastLookupResult: null
    property string errorMessage: ""

    // Active filters & session state
    property string filterCategory: "all"
    property string filterLanguage: "all"
    property string filterLevel: "all"
    property string filterDeck: "all"
    property alias selectedCategory: root.filterCategory
    property alias selectedLanguage: root.filterLanguage
    property alias selectedCefrLevel: root.filterLevel
    property alias selectedDeck: root.filterDeck
    property bool leechesOnly: false
    property string searchQuery: ""
    property string boostMode: ""
    property int boostAheadDays: 3
    property string studyMode: "matching" // "matching", "mc", "cloze", "flashcard"
    property bool smartMixEnabled: true
    property var _smartModeState: ({ bag: [], lastMode: "" })
    property bool _rollingSmartMode: false
    property bool cardRevealed: false
    property bool presentationActive: false
    property bool interactionLocked: false
    property string _lastCurrentCardId: ""
    property var _undoStack: []
    property var _pendingAddCards: []
    property real _sessionClockMs: Date.now()
    property double _lastClockRefreshMs: 0

    readonly property bool canUndoReview: root._undoStack.length > 0
    readonly property bool boostActive: root.boostMode.length > 0
    readonly property string configuredStudyDirection: String(
        Config.options?.dashboard?.spacedRepetition?.studyDirection
        ?? Config.options?.dashboard?.spacedRepetition?.reviewMode
        ?? "both"
    ).toLowerCase()

    onStudyModeChanged: {
        const normalized = Engine.normalizeStudyMode(root.studyMode)
        if (root.studyMode !== normalized) {
            root.studyMode = normalized
            return
        }
        root.cardRevealed = false
    }

    function syncConfiguredStudyDirection(allowRoll = true): void {
        const raw = String(root.configuredStudyDirection ?? "both").trim().toLowerCase()
        if (raw === "reverse"
                || raw === "reverse_flashcard"
                || raw === "reverseflashcard"
                || raw === "rmc"
                || raw === "reverse_mcq"
                || raw === "reversemultiplechoice"
                || raw === "matching") {
            root.smartMixEnabled = false
            root.studyMode = "matching"
        } else if (raw === "mc"
                || raw === "mcq"
                || raw === "multiple_choice"
                || raw === "multiplechoice") {
            root.smartMixEnabled = false
            root.studyMode = "mc"
        } else if (raw === "cloze" || raw === "cloze_reading") {
            root.smartMixEnabled = false
            root.studyMode = "cloze"
        } else if (raw === "flashcard" || raw === "forward") {
            root.smartMixEnabled = false
            root.studyMode = "flashcard"
        } else {
            root.smartMixEnabled = true
            if (allowRoll)
                root.rollNextStudyMode()
        }
    }

    onConfiguredStudyDirectionChanged: root.syncConfiguredStudyDirection()

    readonly property var options: Engine.normalizeOptions({
        enable: Config.options?.dashboard?.spacedRepetition?.enable ?? true,
        dailyNewLimit: Config.options?.dashboard?.spacedRepetition?.dailyNewLimit ?? 20,
        dailyReviewLimit: Config.options?.dashboard?.spacedRepetition?.dailyReviewLimit ?? 100,
        baseEase: Config.options?.dashboard?.spacedRepetition?.baseEase ?? 250,
        easyBonus: Config.options?.dashboard?.spacedRepetition?.easyBonus ?? 1.3,
        hardMultiplier: Config.options?.dashboard?.spacedRepetition?.hardMultiplier ?? 1.2,
        lapseMultiplier: Config.options?.dashboard?.spacedRepetition?.lapseMultiplier ?? 0.5,
        maximumInterval: Config.options?.dashboard?.spacedRepetition?.maximumInterval ?? 3650,
        loadBalance: Config.options?.dashboard?.spacedRepetition?.loadBalance ?? true,
        leechThreshold: Config.options?.dashboard?.spacedRepetition?.leechThreshold ?? 6,
        boostMultiplier: Config.options?.dashboard?.spacedRepetition?.boostMultiplier ?? 1.0,
        defaultLanguage: Config.options?.dashboard?.spacedRepetition?.defaultLanguage ?? "en",
        studyDirection: Config.options?.dashboard?.spacedRepetition?.studyDirection ?? "both",
        prioritizeOrder: Config.options?.dashboard?.spacedRepetition?.prioritizeOrder ?? "due_first",
        autoLookupLevel: Config.options?.dashboard?.spacedRepetition?.autoLookupLevel ?? true,
        autoLookupOnline: Config.options?.dashboard?.spacedRepetition?.autoLookupOnline ?? true,
        autoCloze: Config.options?.dashboard?.spacedRepetition?.autoCloze ?? true,
        dailyGoalCards: Config.options?.dashboard?.spacedRepetition?.dailyGoalCards ?? 20,
        weekendsEnabled: Config.options?.dashboard?.spacedRepetition?.weekendsEnabled ?? true
    })

    function getYearHeatmap(year: int): var {
        return Engine.buildYearHeatmap(
            root.historyByDay,
            year,
            root._sessionClockMs,
            root.options.dailyGoalCards
        )
    }

    readonly property var _batchGuard: ({ active: false })
    property int _dataRevision: 0
    property var _cachedAnalytics: ({ dueCountsByDay: ({}), counts: ({}), decks: [], streakDays: 0, todayReviewed: 0, retentionRate: 100, averageEase: 250, levels: ({}), masteredLevels: ({}) })
    property var _cachedStudyQueue: []

    function _applyDataState(nextCards, nextHistory): void {
        root._batchGuard.active = true
        if (nextHistory !== undefined)
            root.historyByDay = nextHistory
        if (nextCards !== undefined)
            root.cards = nextCards
        root._batchGuard.active = false
        root._dataRevision = root._dataRevision + 1
    }

    readonly property var analytics: {
        const _rev = root._dataRevision
        if (root._batchGuard.active)
            return root._cachedAnalytics
        const res = Engine.computeAnalytics(
            root.cards,
            root.historyByDay,
            root._sessionClockMs,
            root.options
        )
        root._cachedAnalytics = res
        return res
    }

    readonly property var decks: root.analytics.decks ?? []
    readonly property int totalCount: root.analytics.counts?.total ?? 0
    readonly property int dueCount: root.analytics.counts?.due ?? 0
    readonly property int newCount: root.analytics.counts?.newCards ?? 0
    readonly property int learningCount: root.analytics.counts?.learning ?? 0
    readonly property int youngCount: root.analytics.counts?.young ?? 0
    readonly property int matureCount: root.analytics.counts?.mature ?? 0
    readonly property int leechCount: root.analytics.counts?.leeches ?? 0
    readonly property int vocabCount: root.analytics.counts?.vocab ?? 0
    readonly property int knowledgeCount: root.analytics.counts?.knowledge ?? 0
    readonly property int clozeCount: root.analytics.counts?.cloze ?? 0
    readonly property int suspendedCount: root.analytics.counts?.suspendedCount ?? 0
    readonly property int buriedCount: root.analytics.counts?.buriedCount ?? 0
    readonly property int streakDays: root.analytics.streakDays ?? 0
    readonly property int todayReviewedCount: root.analytics.todayReviewed ?? 0
    readonly property int retentionRate: root.analytics.retentionRate ?? 100
    readonly property int averageEase: root.analytics.averageEase ?? 250
    readonly property var levelBreakdown: root.analytics.levels ?? ({})
    readonly property var masteredLevelBreakdown: root.analytics.masteredLevels ?? ({})

    readonly property var studyQueue: {
        const _rev = root._dataRevision
        if (root._batchGuard.active)
            return root._cachedStudyQueue
        const todayKey = Engine.civilDayKey(root._sessionClockMs)
        const todayStats = root.historyByDay[todayKey] ?? { newStudied: 0, reviewsDone: 0 }
        const res = Engine.buildStudyQueue(
            root.cards,
            {
                category: root.filterCategory,
                language: root.filterLanguage,
                level: root.filterLevel,
                deck: root.filterDeck,
                leechesOnly: root.leechesOnly,
                searchQuery: root.searchQuery,
                boostMode: root.boostMode,
                aheadDays: root.boostAheadDays
            },
            todayStats,
            root._sessionClockMs,
            root.options
        )
        root._cachedStudyQueue = res
        return res
    }

    readonly property var currentCard: root.studyQueue.length > 0 ? root.studyQueue[0] : null
    readonly property bool hasActiveCard: root.currentCard !== null
    readonly property var currentIntervals: Engine.previewIntervals(
        root.currentCard,
        root._sessionClockMs,
        root.options,
        root.analytics.dueCountsByDay
    )

    readonly property var filteredLibraryCards: {
        const cat = root.filterCategory.toLowerCase()
        const lang = root.filterLanguage.toLowerCase()
        const lvl = root.filterLevel.toUpperCase()
        const dName = root.filterDeck
        const q = root.searchQuery.trim().toLowerCase()
        return root.cards.filter(card => {
            if (!card) return false
            if (cat !== "all" && card.category !== cat) return false
            if (lang !== "all" && card.language !== lang) return false
            if (lvl !== "ALL") {
                if (lvl === "UNLEVELED" && card.level) return false
                if (lvl !== "UNLEVELED" && String(card.level ?? "").toUpperCase() !== lvl) return false
            }
            if (dName !== "all" && card.deck !== dName) return false
            if (root.leechesOnly && !card.isLeech && (Number(card.lapses) || 0) < root.options.leechThreshold) return false
            if (q.length > 0) {
                let hay = card._searchHay
                if (typeof hay !== "string") {
                    hay = `${card.term ?? ""} ${card.front ?? ""} ${card.meaning ?? ""} ${card.back ?? ""} ${card.definitionEn ?? ""} ${card.meaningVi ?? ""} ${card.example ?? ""} ${card.cefrLevel ?? ""} ${card.deck ?? ""} ${card.notes ?? ""} ${card.morphologyText ?? ""} ${(card.collocations ?? []).join(" ")}`.toLowerCase()
                    try {
                        Object.defineProperty(card, "_searchHay", { value: hay, enumerable: false, configurable: true })
                    } catch (e) {}
                }
                if (!hay.includes(q)) return false
            }
            return true
        })
    }

    signal cardsPersisted(int count)
    signal cardReviewed(var card, string rating, string nextLabel)
    signal onlineLookupFinished(var result)

    property bool _saving: false
    property bool _saveQueued: false
    property string _lastSavedJson: ""
    property bool _loadStarted: false

    function ensureLoaded(): void {
        if (!root._loadStarted)
            root.loadFromFile()
    }

    Component.onCompleted: {
        if (HostServices.AlisIntergration?.spacedRepetitionDemanded)
            root.ensureLoaded()
    }

    onPresentationActiveChanged: {
        if (root.presentationActive)
            root.ensureLoaded()
    }

    Timer {
        id: deferredBootLoadTimer
        interval: 2500
        repeat: false
        running: !root._destroyed && !root._loadStarted && Boolean(GlobalStates?.deferredPanelsReady ?? false)
        onTriggered: {
            if (!root._destroyed)
                root.ensureLoaded()
        }
    }

    onCurrentCardChanged: {
        const nextId = String(root.currentCard?.id ?? "")
        if (nextId !== root._lastCurrentCardId) {
            root._lastCurrentCardId = nextId
            root.cardRevealed = false
        }
    }

    Timer {
        id: clockRefreshTimer
        interval: 60000
        running: !root._destroyed && root.presentationActive && !root.interactionLocked && !root.cardRevealed
        repeat: true
        onTriggered: {
            if (root._destroyed || root.interactionLocked || root.cardRevealed)
                return
            const now = Date.now()
            if (Engine.civilDayKey(now) !== Engine.civilDayKey(root._sessionClockMs)) {
                root._lastClockRefreshMs = now
                root._sessionClockMs = now
                return
            }
            const hasExpiredStep = root.cards.some(c => {
                if (!c) return false
                const iv = Number(c.interval) || 0
                const due = Number(c.dueAt) || 0
                return iv > 0 && iv < 1 && due > root._sessionClockMs && due <= now
            })
            if (hasExpiredStep) {
                root._lastClockRefreshMs = now
                root._sessionClockMs = now
            }
        }
    }

    readonly property string _hostTodayKey: {
        const d = HostServices.DateTime?.todayDate
        return d ? Qt.formatDate(d, "yyyy-MM-dd") : ""
    }
    on_HostTodayKeyChanged: {
        if (root._destroyed || !root.ready || root._hostTodayKey.length === 0)
            return
        root.refreshClock(!(root.interactionLocked || root.cardRevealed))
    }

    Connections {
        target: HostServices.Idle ?? null
        enabled: !root._destroyed && root.ready
        function onResumed(): void {
            root.refreshClock(false)
        }
    }

    function refreshClock(force = false): void {
        if (!force && (root.interactionLocked || root.cardRevealed))
            return
        const now = Date.now()
        if (!force && root._lastClockRefreshMs > 0 && (now - root._lastClockRefreshMs) < 30000)
            return
        if (force || root._lastClockRefreshMs === 0)
            root._lastClockRefreshMs = now
        if (!force) {
            if (Engine.civilDayKey(now) !== Engine.civilDayKey(root._sessionClockMs)) {
                root._lastClockRefreshMs = now
                root._sessionClockMs = now
                return
            }
            const hasExpiredStep = root.cards.some(c => {
                if (!c) return false
                const iv = Number(c.interval) || 0
                const due = Number(c.dueAt) || 0
                return iv > 0 && iv < 1 && due > root._sessionClockMs && due <= now
            })
            if (!hasExpiredStep)
                return
        }
        root._lastClockRefreshMs = now
        root._sessionClockMs = now
    }

    function formatMorphology(cardOrMorphology): string {
        return Engine.formatMorphology(cardOrMorphology)
    }

    function analyzeDraft(termOrPayload, language = "", exampleSentence = "", explicitArticle = ""): var {
        let term = termOrPayload
        let lang = language
        let ex = exampleSentence
        let artExplicit = explicitArticle
        let explicitPos = ""
        let explicitPhonetics = ""
        let explicitLevel = ""
        let explicitPlural = ""
        let explicitSynonyms = null
        let explicitAntonyms = null
        if (termOrPayload && typeof termOrPayload === "object") {
            term = termOrPayload.term ?? termOrPayload.front ?? termOrPayload.headword ?? ""
            lang = termOrPayload.language ?? language
            ex = termOrPayload.example ?? exampleSentence
            artExplicit = termOrPayload.article ?? termOrPayload.gender ?? explicitArticle
            explicitPos = termOrPayload.pos ?? ""
            explicitPhonetics = termOrPayload.phonetics ?? termOrPayload.phonetic ?? ""
            explicitLevel = termOrPayload.cefrLevel ?? termOrPayload.level ?? ""
            explicitPlural = termOrPayload.plural ?? ""
            explicitSynonyms = termOrPayload.synonyms ?? null
            explicitAntonyms = termOrPayload.antonyms ?? null
        }
        let lex = Lexicon.analyzeTerm(String(term ?? ""), lang || root.options.defaultLanguage)
        if (root.lastLookupResult
                && String(root.lastLookupResult.word || "").toLowerCase() === String(lex.word || "").toLowerCase()
                && String(lex.word || "").length > 0) {
            lex = Lexicon.mergeOnlineLookup(lex, root.lastLookupResult)
        }
        const art = String(artExplicit || lex.article || "").trim()
        const pos = String(explicitPos || lex.pos || "").trim()
        const phon = String(explicitPhonetics || lex.phonetics || lex.phonetic || "").trim()
        const lvl = String(explicitLevel || lex.cefrLevel || lex.level || "").toUpperCase().trim()
        const pl = String(explicitPlural || lex.plural || "").trim()
        const syns = Array.isArray(explicitSynonyms) && explicitSynonyms.length > 0
            ? explicitSynonyms
            : (Array.isArray(lex.synonyms) ? lex.synonyms : [])
        const ants = Array.isArray(explicitAntonyms) && explicitAntonyms.length > 0
            ? explicitAntonyms
            : (Array.isArray(lex.antonyms) ? lex.antonyms : [])
        const morph = Array.isArray(lex.morphology) ? lex.morphology : []
        const morphText = String(lex.morphologyText || Engine.formatMorphology(morph)).trim()
        const cloze = Engine.autoGenerateCloze(lex.word || String(term ?? ""), ex || lex.example || "", art)
        return Object.assign({}, lex, {
            pos: pos,
            phonetic: phon,
            phonetics: phon,
            level: lvl || lex.level,
            cefrLevel: lvl || lex.cefrLevel,
            article: art,
            gender: art,
            plural: pl,
            synonyms: syns,
            antonyms: ants,
            morphology: morph,
            morphologyText: morphText,
            clozeText: cloze
        })
    }

    function renderClozeQuestion(card): string {
        if (!card) return ""
        const front = Engine.renderClozeFront(card.clozeText || card.example || "", card.term || card.front || "")
        return Prompts.maskAnswer(front, card, false)
    }

    function renderClozeAnswer(card): string {
        if (!card) return ""
        return Engine.renderClozeBack(card.clozeText || card.example || "")
    }

    function renderClozeFront(card): string {
        return root.renderClozeQuestion(card)
    }

    function renderClozeBack(card): string {
        return root.renderClozeAnswer(card)
    }

    function extractClozeTargets(card): var {
        if (!card) return []
        const rawCloze = card.clozeText || Engine.autoGenerateCloze(card.term || card.front || "", card.example || "", card.article || card.gender || "")
        return Engine.extractAllClozeTargets(rawCloze)
    }

    function extractClozeTarget(card): string {
        if (!card) return ""
        const targets = root.extractClozeTargets(card)
        return (targets && targets.length > 0) ? String(targets[0]) : String(card.headword || card.term || card.front || "")
    }

    function normalizeStudyMode(rawMode: string): string {
        return Engine.normalizeStudyMode(rawMode)
    }

    function rollNextStudyMode(): string {
        if (!root.smartMixEnabled)
            return root.studyMode
        const picked = Engine.selectNextStudyMode(root.studyQueue, root.cards, root._smartModeState)
        root._smartModeState = picked.state
        root._rollingSmartMode = true
        root.studyMode = picked.mode
        root._rollingSmartMode = false
        return picked.mode
    }

    function buildMatchingRound(): var {
        return Engine.buildMatchingRound(root.studyQueue, root.cards)
    }

    function revealCard(): void {
        if (root.currentCard)
            root.cardRevealed = true
    }

    function submitRating(rating: string): bool {
        return root.rateCurrentCard(rating)
    }

    function rateCardById(cardId: string, rating: string, advanceMode = true): bool {
        const cleanId = String(cardId ?? "").trim()
        const active = cleanId ? root.cards.find(item => item && item.id === cleanId) : root.currentCard
        if (!active) return false
        const now = Date.now()
        root._lastClockRefreshMs = now
        root._sessionClockMs = now
        const wasNew = (Number(active.reps) || 0) === 0 && active.state === "new"
        const prevCardSnapshot = JSON.parse(JSON.stringify(active))
        const prevHistorySnapshot = JSON.parse(JSON.stringify(root.historyByDay))
        const prevModeSnapshot = root.studyMode
        const prevSmartStateSnapshot = JSON.parse(JSON.stringify(root._smartModeState ?? ({ bag: [], lastMode: "" })))

        const scheduled = Engine.scheduleReview(
            active,
            rating,
            now,
            root.options,
            root.analytics.dueCountsByDay
        )

        const nextCards = root.cards.map(item => item.id === active.id ? scheduled.card : item)
        const dayKey = Engine.civilDayKey(now)
        const nextHistory = Object.assign({}, root.historyByDay)
        const prevDay = nextHistory[dayKey] ?? { reviewed: 0, passed: 0, newStudied: 0, reviewsDone: 0 }
        const passed = rating !== "again" && rating !== "0" && rating !== "reset"

        nextHistory[dayKey] = {
            reviewed: (Number(prevDay.reviewed) || 0) + 1,
            passed: (Number(prevDay.passed) || 0) + (passed ? 1 : 0),
            newStudied: (Number(prevDay.newStudied) || 0) + (wasNew ? 1 : 0),
            reviewsDone: (Number(prevDay.reviewsDone) || 0) + (wasNew ? 0 : 1)
        }

        root._undoStack = root._undoStack.slice(-19).concat([{
            card: prevCardSnapshot,
            historyByDay: prevHistorySnapshot,
            studyMode: prevModeSnapshot,
            smartModeState: prevSmartStateSnapshot
        }])
        root._applyDataState(nextCards, nextHistory)
        root.cardRevealed = false
        if (advanceMode && root.smartMixEnabled) {
            root.rollNextStudyMode()
        }
        root.scheduleSave()
        root._queueVaultCardSync(scheduled.card)
        root.cardReviewed(scheduled.card, rating, scheduled.label)
        return true
    }

    function reviewCard(cardId: string, rating: string): bool {
        return root.rateCardById(cardId, rating, true)
    }

    function rateCurrentCard(rating: string): bool {
        const active = root.currentCard
        if (!active) return false
        return root.rateCardById(active.id, rating, true)
    }

    function undoLastReview(): bool {
        if (root._undoStack.length === 0) return false
        const stack = root._undoStack.slice()
        const last = stack.pop()
        root._undoStack = stack
        root._applyDataState(root.cards.map(item => item.id === last.card.id ? last.card : item), last.historyByDay)
        if (last.smartModeState)
            root._smartModeState = last.smartModeState
        if (last.studyMode)
            root.studyMode = Engine.normalizeStudyMode(last.studyMode)
        root.cardRevealed = false
        root._sessionClockMs = Date.now()
        root.scheduleSave()
        root._queueVaultCardSync(last.card, true)
        return true
    }

    function _flushPendingAddCards(): void {
        if (root._destroyed || !root.ready || root._pendingAddCards.length === 0)
            return
        const queued = root._pendingAddCards.slice()
        root._pendingAddCards = []
        for (let i = 0; i < queued.length; i++)
            root.addCard(queued[i])
    }

    function addCard(payload): var {
        if (!root.ready) {
            root._pendingAddCards = root._pendingAddCards.concat([Object.assign({}, payload ?? {})])
            if (!root._loadStarted)
                root.ensureLoaded()
            return null
        }
        const now = Date.now()
        root._lastClockRefreshMs = now
        root._sessionClockMs = now
        const allocatedId = `sr-card-${root.nextId++}`
        let normalized = Engine.normalizeCard(
            Object.assign({}, payload ?? {}, { id: allocatedId, createdAt: now, dueAt: now - 1000 }),
            root.nextId,
            now,
            root.options,
            root.options.autoLookupLevel ? Lexicon.analyzeTerm : null
        )
        if (!normalized.term && !normalized.clozeText)
            return null
        if (normalized.category === "vocabulary" && !normalized.sourceRelPath && root._resolveVaultDir().length > 0)
            normalized = Object.assign({}, normalized, { sourceRelPath: root._defaultPersonalLexiconPath(normalized.language) })
        root.cards = [normalized].concat(root.cards)
        root.scheduleSave()
        root._queueVaultCardSync(normalized)
        if (root.options.autoLookupOnline
                && normalized.category === "vocabulary"
                && (!normalized.phonetics || !normalized.synonyms?.length || !normalized.antonyms?.length)) {
            Qt.callLater(() => {
                if (!root._destroyed)
                    root.enrichCardOnline(normalized.id)
            })
        }
        return normalized
    }

    function updateCard(id: string, patch: var, forceSchedule = false): bool {
        const index = root.cards.findIndex(item => item.id === id)
        if (index < 0) return false
        const current = root.cards[index]
        const merged = Object.assign({}, current, patch ?? {}, { id: current.id })
        let normalized = Engine.normalizeCard(
            merged,
            index + 1,
            Date.now(),
            root.options,
            root.options.autoLookupLevel ? Lexicon.analyzeTerm : null
        )
        const copy = root.cards.slice()
        copy[index] = normalized
        root.cards = copy
        root.scheduleSave()
        root._queueVaultCardSync(normalized, forceSchedule === true)
        return true
    }

    function deleteCard(id: string): bool {
        const before = root.cards.length
        const next = root.cards.filter(item => item.id !== id)
        if (next.length === before) return false
        root.cards = next
        root.scheduleSave()
        return true
    }

    function resetCardProgress(id: string): bool {
        const now = Date.now()
        return root.updateCard(id, {
            state: "new",
            interval: 0,
            reps: 0,
            lapses: 0,
            isLeech: false,
            ease: root.options.baseEase,
            dueAt: now,
            dueDate: Engine.civilDayKey(now),
            lastReviewedAt: 0
        }, true)
    }

    function buryCard(id: string): bool {
        if (!id) return false
        const today = Engine.civilDayKey(Date.now())
        root._applyDataState(root.cards.map(c => (c && c.id === id) ? Object.assign({}, c, { buriedUntilDay: today }) : c))
        root.scheduleSave()
        return true
    }

    function unburyAll(): int {
        let count = 0
        const next = root.cards.map(c => {
            if (c && typeof c.buriedUntilDay === "string" && c.buriedUntilDay.length > 0) {
                count++
                return Object.assign({}, c, { buriedUntilDay: "" })
            }
            return c
        })
        if (count > 0) {
            root._applyDataState(next)
            root.scheduleSave()
        }
        return count
    }

    function suspendCard(id: string, suspended: bool): bool {
        if (!id) return false
        const flag = suspended === true
        let changed = false
        const next = root.cards.map(c => {
            if (c && c.id === id) {
                if (Boolean(c.suspended) !== flag) {
                    changed = true
                    return Object.assign({}, c, { suspended: flag })
                }
            }
            return c
        })
        if (changed) {
            root._applyDataState(next)
            root.scheduleSave()
        }
        return changed
    }

    function exportFilteredCards(format: string, cardsOverride = null): string {
        const list = Array.isArray(cardsOverride) ? cardsOverride : root.filteredLibraryCards
        if (!Array.isArray(list) || list.length === 0)
            return ""
        const out = Engine.exportCardsTabular(list, format)
        if (!out)
            return ""
        try {
            Quickshell.clipboardText = out
        } catch (_e) {}
        return out
    }

    function previewQuickText(rawText: string, deckName: string, language: string, category: string): var {
        return Engine.parseQuickInput(
            rawText,
            {
                deck: deckName,
                language: language || root.options.defaultLanguage,
                category: category || "auto",
                baseEase: root.options.baseEase,
                autoCloze: root.options.autoCloze
            },
            root.options.autoLookupLevel ? Lexicon.analyzeTerm : null
        )
    }

    function _cardDedupKey(card): string {
        if (!card || typeof card !== "object")
            return ""
        const deck = String(card.deck ?? "").trim().toLowerCase()
        const cloze = String(card.clozeText ?? "").trim().toLowerCase()
        const front = String(card.term ?? card.front ?? "").trim().toLowerCase()
        const back = String(card.meaning ?? card.definitionEn ?? card.back ?? "").trim().toLowerCase()
        if (cloze.length > 0 && front.length === 0)
            return deck + "\u0000cloze\u0000" + cloze
        return deck + "\u0000" + front + "\u0000" + back + "\u0000" + cloze
    }

    function importQuickText(rawText: string, deckName: string, language: string, category: string, extraFields = null): int {
        const parsed = root.previewQuickText(rawText, deckName, language, category)
        if (!Array.isArray(parsed) || parsed.length === 0)
            return 0
        const extra = (extraFields && typeof extraFields === "object") ? ({
            sourceRelPath: String(extraFields.sourceRelPath ?? "").trim(),
            sourcePage: Math.max(0, Math.trunc(Number(extraFields.sourcePage ?? 0) || 0))
        }) : null
        const seen = Object.create(null)
        const existing = Array.isArray(root.cards) ? root.cards : []
        for (let i = 0; i < existing.length; i++) {
            const k = root._cardDedupKey(existing[i])
            if (k.length > 0)
                seen[k] = true
        }
        const now = Date.now()
        root._lastClockRefreshMs = now
        root._sessionClockMs = now
        const created = []
        const hasVaultDir = root._resolveVaultDir().length > 0
        for (let i = 0; i < parsed.length; i++) {
            const candidate = extra ? Object.assign({}, parsed[i], extra) : parsed[i]
            const key = root._cardDedupKey(candidate)
            if (key.length > 0 && seen[key])
                continue
            if (key.length > 0)
                seen[key] = true
            const defaultRel = (candidate.category === "vocabulary" && !candidate.sourceRelPath && hasVaultDir)
                ? root._defaultPersonalLexiconPath(candidate.language)
                : String(candidate.sourceRelPath ?? "")
            const item = Object.assign({}, candidate, {
                id: `sr-card-${root.nextId++}`,
                createdAt: now - created.length,
                sourceRelPath: defaultRel
            })
            created.push(item)
        }
        if (created.length === 0)
            return 0
        root.cards = created.concat(root.cards)
        root.scheduleSave()
        for (let i = 0; i < created.length; i++)
            root._queueVaultCardSync(created[i])
        if (root.options.autoLookupOnline) {
            Qt.callLater(() => {
                if (root._destroyed)
                    return
                for (let i = 0; i < created.length; i++) {
                    const card = created[i]
                    if (card.category === "vocabulary"
                            && (!card.phonetics || !card.meaning || !card.synonyms?.length || !card.antonyms?.length)) {
                        root.enrichCardOnline(card.id)
                    }
                }
            })
        }
        return created.length
    }

    function startBoostSession(mode: string): void {
        root.boostMode = String(mode ?? "").trim()
        root._sessionClockMs = Date.now()
        root.cardRevealed = false
    }

    function startBoost(mode = "ahead", days = 3): void {
        const cleanMode = String(mode ?? "ahead").trim()
        root.boostAheadDays = Math.max(1, Number(days) || 3)
        root.startBoostSession(cleanMode || "ahead")
    }

    function stopBoost(): void {
        root.startBoostSession("")
    }

    function clearFilters(): void {
        root.filterCategory = "all"
        root.filterLanguage = "all"
        root.filterLevel = "all"
        root.filterDeck = "all"
        root.leechesOnly = false
        root.searchQuery = ""
        root.boostMode = ""
    }

    property var _lookupQueue: []

    function _applyLookupToCard(targetId: string, merged: var): void {
        const existing = root.cards.find(item => item && item.id === targetId)
        if (!existing || !merged) return
        const existingMeaning = String(existing.meaning || existing.back || "").trim()
        const existingExample = String(existing.example || "").trim()
        const patch = {
            level: existing.level || merged.level,
            levelSource: existing.levelSource || merged.levelSource,
            pos: existing.pos || merged.pos,
            phonetic: existing.phonetics || existing.phonetic || merged.phonetic,
            article: existing.article || merged.article,
            plural: existing.plural || merged.plural
        }
        if ((!existingMeaning || existingMeaning === "...") && merged.meaning) {
            patch.meaning = merged.meaning
            patch.back = merged.meaning
            patch.definitionEn = merged.definitionEn || merged.meaning
        }
        if (!existing.meaningVi && merged.meaningVi) {
            patch.meaningVi = merged.meaningVi
        }
        if (!existingExample && merged.example) {
            patch.example = merged.example
        }
        if ((!Array.isArray(existing.synonyms) || existing.synonyms.length === 0)
                && Array.isArray(merged.synonyms) && merged.synonyms.length > 0) {
            patch.synonyms = merged.synonyms
        }
        if ((!Array.isArray(existing.antonyms) || existing.antonyms.length === 0)
                && Array.isArray(merged.antonyms) && merged.antonyms.length > 0) {
            patch.antonyms = merged.antonyms
        }
        if (Array.isArray(merged.morphology) && merged.morphology.length > 0) {
            patch.morphology = merged.morphology
            patch.morphologyText = merged.morphologyText || Engine.formatMorphology(merged.morphology)
        }
        root.updateCard(targetId, patch)
    }

    function _startNextQueuedLookup(): void {
        if (lookupProc.running || root._lookupQueue.length === 0) return
        const nextReq = root._lookupQueue[0]
        root._lookupQueue = root._lookupQueue.slice(1)
        if (!nextReq || !nextReq.term) {
            root._startNextQueuedLookup()
            return
        }
        const local = Lexicon.analyzeTerm(nextReq.term, nextReq.language || root.options.defaultLanguage)
        if (!root.options.autoLookupOnline) {
            if (nextReq.cardId) {
                root._applyLookupToCard(nextReq.cardId, local)
            } else {
                root.lastLookupResult = local
                root.onlineLookupFinished(local)
            }
            root._startNextQueuedLookup()
            return
        }
        lookupProc.pendingLocal = local
        lookupProc.pendingCardId = String(nextReq.cardId || "")
        lookupProc._exited = false
        lookupProc._stdoutDone = false
        lookupProc._finalized = false
        lookupProc._exitCode = -1
        lookupFlushTimer.stop()
        lookupProc.command = [
            "/usr/bin/python3",
            root.lookupScriptPath,
            nextReq.term,
            "--lang",
            local.language || "auto"
        ]
        root.lookupBusy = true
        lookupProc.running = true
    }

    function enrichCardOnline(cardId: string): void {
        const card = root.cards.find(item => item && item.id === cardId)
        if (!card) return
        const term = String(card.term || card.front || card.headword || "").trim()
        if (!term) return
        const lang = card.language || root.options.defaultLanguage
        if (!root.options.autoLookupOnline) {
            const local = Lexicon.analyzeTerm(term, lang)
            root._applyLookupToCard(cardId, local)
            return
        }
        if (!root._lookupQueue.some(r => r && r.cardId === cardId)) {
            root._lookupQueue = root._lookupQueue.concat([{
                term: term,
                language: lang,
                cardId: cardId
            }])
        }
        root._startNextQueuedLookup()
    }

    function lookupWordOnline(term: string, language: string): void {
        const clean = String(term ?? "").trim()
        if (!clean) return
        const lang = language || root.options.defaultLanguage
        const local = Lexicon.analyzeTerm(clean, lang)
        root.lastLookupResult = local
        if (!root.options.autoLookupOnline) {
            root.onlineLookupFinished(local)
            return
        }
        // Keep only the latest interactive lookup at the head of the queue
        const remainingBg = root._lookupQueue.filter(r => r && Boolean(r.cardId))
        root._lookupQueue = [{
            term: clean,
            language: local.language || lang || "auto",
            cardId: ""
        }].concat(remainingBg)
        root._startNextQueuedLookup()
    }

    Timer {
        id: lookupFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!lookupProc._exited || lookupProc._finalized)
                return
            lookupProc._stdoutDone = true
            lookupProc._finalizeLookup()
        }
    }

    Process {
        id: lookupProc
        property var pendingLocal: null
        property string pendingCardId: ""
        property bool _exited: false
        property bool _stdoutDone: false
        property bool _finalized: false
        property int _exitCode: -1
        function _finalizeLookup(): void {
            if (root._destroyed || !lookupProc._exited || lookupProc._finalized || !lookupProc._stdoutDone)
                return
            lookupProc._finalized = true
            lookupProc._exited = false
            lookupProc._stdoutDone = false
            lookupFlushTimer.stop()
            let merged = lookupProc.pendingLocal ?? ({})
            const rawText = String(lookupStdoutCollector.text ?? "").trim()
            if (lookupProc._exitCode === 0 && rawText.length > 0) {
                try {
                    const online = JSON.parse(rawText)
                    merged = Lexicon.mergeOnlineLookup(merged, online)
                } catch (e) {
                    // Fallback to offline analysis
                }
            }
            const targetId = lookupProc.pendingCardId
            lookupProc.pendingCardId = ""
            if (targetId) {
                root._applyLookupToCard(targetId, merged)
            } else {
                root.lastLookupResult = merged
                root.onlineLookupFinished(merged)
            }
            if (root._lookupQueue.length > 0) {
                root._startNextQueuedLookup()
            } else {
                root.lookupBusy = false
            }
        }
        stdout: StdioCollector {
            id: lookupStdoutCollector
            onStreamFinished: {
                lookupProc._stdoutDone = true
                lookupProc._finalizeLookup()
            }
        }
        onStarted: {
            lookupProc._exited = false
            lookupProc._stdoutDone = false
            lookupProc._finalized = false
            lookupProc._exitCode = -1
            lookupFlushTimer.stop()
        }
        onExited: (exitCode) => {
            lookupProc._exitCode = exitCode
            lookupProc._exited = true
            if (lookupProc._stdoutDone)
                lookupProc._finalizeLookup()
            else
                lookupFlushTimer.restart()
        }
    }

    property bool _savePending: false
    property string _pendingSavedJson: ""
    property bool _loadError: false
    property bool _destroyed: false
    property bool _vaultImportPending: false
    property bool _reloadingAfterVaultImport: false
    readonly property bool persistenceBusy: root._saving || root._saveQueued || root._savePending

    function scheduleSave(): void {
        if (root._saving || initDirProc.running || nexusVocabImportProc.running) {
            root._saveQueued = true
            return
        }
        root._savePending = true
        saveTimer.restart()
    }

    Timer {
        id: saveTimer
        interval: 180
        repeat: false
        onTriggered: root.saveToFile()
    }

    function serializeStorage(): string {
        const payload = Object.assign({}, root.retainedStorageFields, {
            schemaVersion: Engine.SCHEMA_VERSION,
            nextId: root.nextId,
            cards: root.cards,
            historyByDay: root.historyByDay
        })
        return JSON.stringify(payload)
    }

    function loadFromFile(): void {
        if (!root._loadStarted)
            root._loadStarted = true
        srFileView.reload()
    }

    function saveToFile(): void {
        saveTimer.stop()
        if (!root.ready) {
            root._savePending = false
            return
        }
        if (root._loadError) {
            return
        }
        if (root._saving || initDirProc.running || nexusVocabImportProc.running) {
            root._saveQueued = true
            return
        }
        const parentDir = root.filePath.substring(0, root.filePath.lastIndexOf('/'))
        if (parentDir.length > 0 && !initDirProc.attempted) {
            root._savePending = true
            initDirProc.command = ["/usr/bin/mkdir", "-p", parentDir]
            initDirProc.attempted = true
            initDirProc.running = true
            return
        }
        const snapshot = root.serializeStorage()
        if (snapshot === root._lastSavedJson && !root._saveQueued) {
            root._savePending = false
            return
        }
        root._savePending = false
        root._saveQueued = false
        root._saving = true
        root._pendingSavedJson = snapshot
        srFileView.setText(snapshot)
    }

    Process {
        id: initDirProc
        property bool attempted: false
        onExited: (exitCode) => {
            if (root._destroyed)
                return
            if (exitCode !== 0) {
                root._savePending = false
                root._saveQueued = false
                root.errorMessage = Translation.tr("Could not save Spaced Repetition progress.")
                return
            }
            root.saveToFile()
        }
    }

    Component.onDestruction: {
        if (root._savePending && !root._loadError && !root._saving)
            root.saveToFile()
        root._destroyed = true
        saveTimer.stop()
        deferredBootLoadTimer.stop()
        clockRefreshTimer.stop()
        lookupFlushTimer.stop()
        lookupProc.running = false
        initDirProc.running = false
        nexusVocabSyncProc.running = false
        nexusVocabImportProc.running = false
        root.stopPronouncing()
    }

    onFilePathChanged: {
        if (root.filePath !== Directories.nexusSpacedRepetitionPath)
            root._usingCustomPath = true
        root._legacyMigrationChecked = false
        initDirProc.attempted = false
        if (root._loadStarted)
            srFileView.reload()
    }

    Connections {
        target: Config
        function onReadyChanged(): void {
            if (Config.ready && root._loadStarted && !root.ready && !root._usingCustomPath)
                srFileView.reload()
        }
    }

    FileView {
        id: srFileView
        path: (root._loadStarted && (root._usingCustomPath || Config.ready)) ? Qt.resolvedUrl(root.filePath) : ""
        watchChanges: true
        printErrors: false
        onLoaded: {
            const fromImport = root._reloadingAfterVaultImport
            root._reloadingAfterVaultImport = false
            if (root._saving || (!fromImport && (root._saveQueued || root._savePending))) return
            const rawText = srFileView.text()
            if (!rawText || rawText.trim() === "") {
                if (root.ready && root.cards.length > 0) {
                    root.scheduleSave()
                    return
                }
                const seeded = Engine.migrateStorage(null, Date.now(), root.options, Lexicon.analyzeTerm)
                root.retainedStorageFields = seeded.retainedStorageFields
                root.nextId = seeded.nextId
                root._applyDataState(seeded.cards, seeded.historyByDay)
                root.syncConfiguredStudyDirection(false)
                root.ready = true
                root._flushPendingAddCards()
                if (root.smartMixEnabled)
                    root.rollNextStudyMode()
                root.scheduleSave()
                return
            }
            const trimmedRaw = rawText.trim()
            if ((rawText === root._lastSavedJson || (root._lastSavedJson && trimmedRaw === root._lastSavedJson.trim())) && root.ready) {
                if (fromImport && root._saveQueued) {
                    root._saveQueued = false
                    root.scheduleSave()
                }
                return
            }
            try {
                const parsed = JSON.parse(rawText)
                // File watcher echoes and formatting-only saves must not restart
                // Smart Mix or discard the answer currently staged by the user.
                if (root.ready && root._lastSavedJson
                        && JSON.stringify(parsed) === root._lastSavedJson.trim()) {
                    root._lastSavedJson = rawText
                    root.errorMessage = ""
                    if (fromImport && root._saveQueued) {
                        root._saveQueued = false
                        root.scheduleSave()
                    }
                    return
                }
                const migrated = Engine.migrateStorage(parsed, Date.now(), root.options, Lexicon.analyzeTerm)
                if (root.ready && root.cards.length > 0) {
                    let maxMemRev = 0
                    for (let i = 0; i < root.cards.length; i++) {
                        const r = Number(root.cards[i]?.lastReviewedAt) || 0
                        if (r > maxMemRev) maxMemRev = r
                    }
                    let maxDiskRev = 0
                    for (let j = 0; j < migrated.cards.length; j++) {
                        const dr = Number(migrated.cards[j]?.lastReviewedAt) || 0
                        if (dr > maxDiskRev) maxDiskRev = dr
                    }
                    if (maxMemRev > maxDiskRev || (fromImport && (root._saveQueued || root._savePending))) {
                        const seenIds = Object.create(null)
                        const seenKeys = Object.create(null)
                        for (let i = 0; i < root.cards.length; i++) {
                            const c = root.cards[i]
                            if (c?.id) seenIds[String(c.id)] = true
                            const dk = root._cardDedupKey(c)
                            if (dk.length > 0) seenKeys[dk] = true
                        }
                        const diskAdditions = []
                        for (let j = 0; j < migrated.cards.length; j++) {
                            const dc = migrated.cards[j]
                            if (!dc) continue
                            const idStr = dc.id ? String(dc.id) : ""
                            const dk = root._cardDedupKey(dc)
                            if ((idStr && seenIds[idStr]) || (dk.length > 0 && seenKeys[dk]))
                                continue
                            if (idStr) seenIds[idStr] = true
                            if (dk.length > 0) seenKeys[dk] = true
                            diskAdditions.push(dc)
                        }
                        if (diskAdditions.length > 0) {
                            root.nextId = Math.max(root.nextId, Number(migrated.nextId) || root.nextId)
                            root._applyDataState(root.cards.concat(diskAdditions), root.historyByDay)
                        }
                        root._saveQueued = false
                        root.scheduleSave()
                        return
                    }
                }
                root.retainedStorageFields = migrated.retainedStorageFields
                root.nextId = migrated.nextId
                root._applyDataState(migrated.cards, migrated.historyByDay)
                root._lastSavedJson = rawText
                root._loadError = false
                root.errorMessage = ""
                if (!root.ready) {
                    root.syncConfiguredStudyDirection(false)
                    if (root.retainedStorageFields?.reviewMode || root.retainedStorageFields?.studyMode) {
                        const legacyMode = Engine.normalizeStudyMode(root.retainedStorageFields.reviewMode || root.retainedStorageFields.studyMode)
                        const shouldRollSmart = root.smartMixEnabled && (
                            (legacyMode === "flashcard" && root.studyQueue.length > 1)
                            || (legacyMode === "matching" && root.studyQueue.length > 0 && root.studyQueue.length < 5)
                        )
                        if (!shouldRollSmart) {
                            root.studyMode = legacyMode
                        } else {
                            root.rollNextStudyMode()
                        }
                    } else if (root.smartMixEnabled) {
                        root.rollNextStudyMode()
                    }
                }
                root.ready = true
                root._flushPendingAddCards()
                if (migrated.needsSave) {
                    root.scheduleSave()
                }
            } catch (e) {
                root.errorMessage = Translation.tr("Could not parse Spaced Repetition storage file.")
                if (!root.ready) {
                    root._loadError = true
                    const fallback = Engine.migrateStorage(null, Date.now(), root.options, Lexicon.analyzeTerm)
                    root.nextId = fallback.nextId
                    root._applyDataState(fallback.cards, fallback.historyByDay)
                    root.syncConfiguredStudyDirection(false)
                    if (root.smartMixEnabled)
                        root.rollNextStudyMode()
                    root.ready = true
                    root._flushPendingAddCards()
                }
            }
        }
        onLoadFailed: (error) => {
            const fromImport = root._reloadingAfterVaultImport
            root._reloadingAfterVaultImport = false
            if (root.ready && root.cards.length > 0) {
                if (error === FileViewError.FileNotFound || (fromImport && root._saveQueued)) {
                    root._saveQueued = false
                    root.scheduleSave()
                } else {
                    root.errorMessage = Translation.tr("Could not reload Spaced Repetition storage file.")
                }
                return
            }
            if (error === FileViewError.FileNotFound) {
                if (!root._usingCustomPath && !root._legacyMigrationChecked
                        && root.legacyFilePath.length > 0 && root.legacyFilePath !== root.filePath) {
                    root._legacyMigrationChecked = true
                    const legacyUrl = Qt.resolvedUrl(root.legacyFilePath)
                    if (legacySrFileView.path === legacyUrl)
                        legacySrFileView.reload()
                    else
                        legacySrFileView.path = legacyUrl
                    return
                }
                root._loadError = false
                const seeded = Engine.migrateStorage(null, Date.now(), root.options, Lexicon.analyzeTerm)
                root.retainedStorageFields = seeded.retainedStorageFields
                root.nextId = seeded.nextId
                root._applyDataState(seeded.cards, seeded.historyByDay)
                root.syncConfiguredStudyDirection(false)
                if (root.smartMixEnabled)
                    root.rollNextStudyMode()
                root.ready = true
                root._flushPendingAddCards()
                root.scheduleSave()
                return
            }
            root._loadError = true
            root.ready = true
            root._flushPendingAddCards()
        }
        onSaved: {
            root._saving = false
            root._loadError = false
            if (root._pendingSavedJson.length > 0)
                root._lastSavedJson = root._pendingSavedJson
            root._pendingSavedJson = ""
            root.errorMessage = ""
            root.cardsPersisted(root.cards.length)
            if (root._saveQueued) {
                root._saveQueued = false
                root.saveToFile()
                return
            }
            root._maybeStartPendingVaultImport()
        }
        onSaveFailed: (error) => {
            root._saving = false
            root._pendingSavedJson = ""
            root.errorMessage = Translation.tr("Could not save Spaced Repetition progress.")
            if (root._saveQueued) {
                root._saveQueued = false
                root.scheduleSave()
            } else {
                root._vaultImportPending = false
            }
        }
    }

    // One-time read-only migration from legacy ~/.local/state/quickshell/user/spaced-repetition.json
    // into Nexus database (<nexusVault>/.nexus/db/spaced-repetition.json).
    FileView {
        id: legacySrFileView
        printErrors: false
        onLoaded: {
            const rawText = legacySrFileView.text()
            if (rawText && rawText.trim().length > 0) {
                try {
                    const parsed = JSON.parse(rawText)
                    const migrated = Engine.migrateStorage(parsed, Date.now(), root.options, Lexicon.analyzeTerm)
                    root.retainedStorageFields = migrated.retainedStorageFields
                    root.nextId = migrated.nextId
                    root._applyDataState(migrated.cards, migrated.historyByDay)
                    root._lastSavedJson = ""
                    root._loadError = false
                    root.errorMessage = ""
                    root.syncConfiguredStudyDirection(false)
                    if (root.smartMixEnabled)
                        root.rollNextStudyMode()
                    root.ready = true
                    root._flushPendingAddCards()
                    root.scheduleSave()
                    return
                } catch (e) {
                    console.warn("[SpacedRepetition] Failed to parse legacy store during Nexus DB migration:", e)
                }
            }
            root._loadError = false
            const seeded = Engine.migrateStorage(null, Date.now(), root.options, Lexicon.analyzeTerm)
            root.retainedStorageFields = seeded.retainedStorageFields
            root.nextId = seeded.nextId
            root._applyDataState(seeded.cards, seeded.historyByDay)
            root.syncConfiguredStudyDirection(false)
            if (root.smartMixEnabled)
                root.rollNextStudyMode()
            root.ready = true
            root._flushPendingAddCards()
            root.scheduleSave()
        }
        onLoadFailed: {
            root._loadError = false
            const seeded = Engine.migrateStorage(null, Date.now(), root.options, Lexicon.analyzeTerm)
            root.retainedStorageFields = seeded.retainedStorageFields
            root.nextId = seeded.nextId
            root._applyDataState(seeded.cards, seeded.historyByDay)
            root.syncConfiguredStudyDirection(false)
            if (root.smartMixEnabled)
                root.rollNextStudyMode()
            root.ready = true
            root._flushPendingAddCards()
            root.scheduleSave()
        }
    }

    property string _pendingPronounceText: ""

    function stopPronouncing(): void {
        root._pendingPronounceText = ""
        if (pronounceProc.running) {
            try { pronounceProc.signal(15) } catch (_e) { pronounceProc.running = false }
        }
        root.pronouncing = false
    }

    function _voiceForLanguage(langCode: string): string {
        const clean = String(langCode || root.options?.defaultLanguage || "en").trim().toLowerCase().split(/[-_]/)[0]
        switch (clean) {
        case "de": return "de-DE-KatjaNeural"
        case "vi": return "vi-VN-HoaiMyNeural"
        case "fr": return "fr-FR-DeniseNeural"
        case "es": return "es-ES-ElviraNeural"
        case "ja": return "ja-JP-NanamiNeural"
        case "zh": return "zh-CN-XiaoxiaoNeural"
        default: return "en-US-AvaMultilingualNeural"
        }
    }

    function _launchPronounce(cleaned: string, language = ""): void {
        const voice = root._voiceForLanguage(language)
        const script = [
            "set -u",
            "text=\"$1\"",
            "voice=\"${2:-en-US-AvaMultilingualNeural}\"",
            "cache_dir=\"${XDG_CACHE_HOME:-$HOME/.cache}/alis/sr-tts\"",
            "mkdir -p \"$cache_dir\" >/dev/null 2>&1 || true",
            "cache_key=\"$(printf '%s\\0%s' \"$voice\" \"$text\" | sha256sum | cut -c1-24)\"",
            "cache_file=\"$cache_dir/$cache_key.mp3\"",
            "tmp=\"\"",
            "child=\"\"",
            "cleanup() { if [ -n \"$child\" ]; then kill -TERM \"$child\" 2>/dev/null || true; child=\"\"; fi; if [ -n \"$tmp\" ]; then rm -f -- \"$tmp\"; fi; }",
            "trap cleanup EXIT",
            "trap 'cleanup; exit 0' TERM INT HUP",
            "if [ ! -s \"$cache_file\" ]; then",
            "  tts_bin=\"\"",
            "  if command -v edge-tts >/dev/null 2>&1; then tts_bin=\"$(command -v edge-tts)\"",
            "  elif [ -x \"$HOME/.local/bin/edge-tts\" ]; then tts_bin=\"$HOME/.local/bin/edge-tts\"",
            "  elif [ -x \"$HOME/.local/state/quickshell/.venv/bin/edge-tts\" ]; then tts_bin=\"$HOME/.local/state/quickshell/.venv/bin/edge-tts\"",
            "  fi",
            "  tmp=\"$(mktemp \"$cache_dir/.tmp.XXXXXX.mp3\" 2>/dev/null || true)\"",
            "  [ -n \"$tmp\" ] || exit 0",
            "  if [ -n \"$tts_bin\" ]; then \"$tts_bin\" --voice \"$voice\" --text=\"$text\" --write-media \"$tmp\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || exit 0; child=\"\"",
            "  elif command -v python3 >/dev/null 2>&1 && python3 -c 'import edge_tts' >/dev/null 2>&1; then python3 -m edge_tts --voice \"$voice\" --text=\"$text\" --write-media \"$tmp\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || exit 0; child=\"\"",
            "  else exit 0; fi",
            "  [ -s \"$tmp\" ] || exit 0",
            "  mv -f -- \"$tmp\" \"$cache_file\"",
            "  tmp=\"\"",
            "  # Keep TTS audio cache bounded to 500 entries safely (NUL-delimited)",
            "  find \"$cache_dir\" -maxdepth 1 -type f -name '*.mp3' -printf '%T@\\t%p\\0' 2>/dev/null | sort -z -rn | tail -z -n +501 | cut -z -f2- | xargs -0 -r rm -f -- 2>/dev/null || true",
            "fi",
            "if command -v mpv >/dev/null 2>&1; then mpv --no-video --really-quiet \"$cache_file\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || true",
            "elif command -v ffplay >/dev/null 2>&1; then ffplay -nodisp -autoexit -loglevel quiet \"$cache_file\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || true",
            "elif command -v pw-play >/dev/null 2>&1; then pw-play \"$cache_file\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || true",
            "elif command -v paplay >/dev/null 2>&1; then paplay \"$cache_file\" >/dev/null 2>&1 & child=$!; wait \"$child\" 2>/dev/null || true",
            "fi"
        ].join("\n")
        pronounceProc.command = ["/usr/bin/bash", "-c", script, "alis-sr-tts", cleaned, voice]
        root.pronouncing = true
        pronounceProc.running = true
    }

    property string _pendingPronounceLanguage: ""

    function pronounceWord(rawText: string, language = ""): void {
        const cleaned = String(rawText ?? "").replace(/\s+/g, " ").trim().slice(0, 180)
        if (!cleaned.length)
            return
        const resolvedLang = String(language || root.currentCard?.language || root.options?.defaultLanguage || "en")
        if (pronounceProc.running) {
            root._pendingPronounceText = cleaned
            root._pendingPronounceLanguage = resolvedLang
            try { pronounceProc.signal(15) } catch (_e) { pronounceProc.running = false }
            return
        }
        root._launchPronounce(cleaned, resolvedLang)
    }

    property var _vaultSyncQueue: []

    function _resolveVaultDir(): string {
        if (root._usingCustomPath)
            return ""
        const raw = String(
            HostServices.Todo?.sharedVaultPath
            || Config.options?.todo?.nexus?.vaultPath
            || Directories.nexusVaultPath
            || ""
        ).trim().replace(/^file:\/\//, "")
        return raw.length > 0 ? raw : ""
    }

    function _defaultPersonalLexiconPath(language: string): string {
        const lang = String(language ?? "").trim().toLowerCase().split(/[-_]/)[0]
        if (lang === "de")
            return "40_Academics/05_Language_Learning/German/Core_Vocabulary/Unit_01_Personal_Lexicon.md"
        return "40_Academics/05_Language_Learning/English/Core_Vocabulary/Unit_01_Personal_Lexicon.md"
    }

    function _queueVaultCardSync(card, forceSchedule = false): void {
        if (root._destroyed || root._usingCustomPath || !card)
            return
        if (String(card.category ?? "") !== "vocabulary")
            return
        const vaultDir = root._resolveVaultDir()
        if (!vaultDir.length || !root.vocabSyncScriptPath.length)
            return
        const rel = String(card.sourceRelPath ?? "").trim()
        root._vaultSyncQueue = root._vaultSyncQueue.concat([{
            vault: vaultDir,
            relPath: rel,
            cardJson: JSON.stringify(card),
            forceSchedule: forceSchedule === true
        }])
        root._startNextVaultSync()
    }

    function _startNextVaultSync(): void {
        if (root._destroyed || nexusVocabSyncProc.running || root._vaultSyncQueue.length === 0)
            return
        const job = root._vaultSyncQueue[0]
        root._vaultSyncQueue = root._vaultSyncQueue.slice(1)
        if (!job || !job.cardJson) {
            root._startNextVaultSync()
            return
        }
        const cmd = [
            "/usr/bin/python3",
            root.vocabSyncScriptPath,
            "sync-card",
            "--vault", job.vault,
            "--rel-path", job.relPath,
            "--card-json", job.cardJson
        ]
        if (job.forceSchedule)
            cmd.push("--force-schedule")
        nexusVocabSyncProc.command = cmd
        nexusVocabSyncProc.running = true
    }

    function _maybeStartPendingVaultImport(): void {
        if (!root._vaultImportPending || root._destroyed)
            return
        if (root._saving || initDirProc.running || saveTimer.running || root._savePending || root._saveQueued
                || nexusVocabSyncProc.running || root._vaultSyncQueue.length > 0 || nexusVocabImportProc.running)
            return
        root._vaultImportPending = false
        root.syncVaultUnits()
    }

    function syncVaultUnits(): bool {
        if (root._destroyed || root._usingCustomPath || !root.ready || nexusVocabImportProc.running)
            return false
        const vaultDir = root._resolveVaultDir()
        if (!vaultDir.length || !root.vocabSyncScriptPath.length)
            return false
        const dbPath = String(root.filePath ?? "").replace(/^file:\/\//, "")
        if (!dbPath.length)
            return false
        if (saveTimer.running || root._savePending || root._saveQueued) {
            saveTimer.stop()
            root.saveToFile()
        }
        if (root._saving || initDirProc.running || nexusVocabSyncProc.running || root._vaultSyncQueue.length > 0) {
            root._vaultImportPending = true
            return true
        }
        root._vaultImportPending = false
        nexusVocabImportProc.command = [
            "/usr/bin/python3",
            root.vocabSyncScriptPath,
            "import-from-vault",
            "--vault", vaultDir,
            "--db", dbPath
        ]
        nexusVocabImportProc.running = true
        return true
    }

    Process {
        id: nexusVocabSyncProc
        onExited: {
            if (root._destroyed)
                return
            if (root._vaultSyncQueue.length > 0)
                Qt.callLater(() => root._startNextVaultSync())
            else
                Qt.callLater(() => root._maybeStartPendingVaultImport())
        }
    }

    Process {
        id: nexusVocabImportProc
        onExited: (exitCode) => {
            if (root._destroyed)
                return
            if (exitCode === 0 && !root._saving) {
                root._reloadingAfterVaultImport = true
                srFileView.reload()
                return
            }
            if (root._saveQueued) {
                root._saveQueued = false
                root.scheduleSave()
            }
        }
    }

    Process {
        id: pronounceProc
        onExited: {
            if (root._destroyed)
                return
            const queued = root._pendingPronounceText
            const queuedLang = root._pendingPronounceLanguage
            root._pendingPronounceText = ""
            root._pendingPronounceLanguage = ""
            if (queued.length > 0) {
                Qt.callLater(() => {
                    if (!root._destroyed)
                        root._launchPronounce(queued, queuedLang)
                })
                return
            }
            root.pronouncing = false
        }
        onRunningChanged: {
            if (!running && !root._destroyed && root._pendingPronounceText.length === 0)
                root.pronouncing = false
        }
    }
}
