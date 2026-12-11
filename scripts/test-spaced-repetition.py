#!/usr/bin/env python3
"""Headless verification suite for Alis-Intergration Spaced Repetition:
1. Removal of Reverse Flashcard & Reverse Multiple Choice and legacy migration to Matching.
2. 2-column Matching mode (5 vocabulary words on left, 6 definitions on right with 1 distractor).
3. Smart Mix mode selector (randomly combines Matching, Multiple Choice, Cloze Reading; Flashcard as last resort).
4. Analytics column darker, Appearance.colors-derived component backgrounds with strict luminance hierarchy.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run_engine_verification() -> None:
    node_script = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const essentialCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionEssential4000.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "");
const promptsCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionPrompts.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "");
const lexiconCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionLexicon.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionEssential4000\.js"\s+as\s+Essential4000\s*$/m, "");
const engineCode = fs.readFileSync("plugins/spaced_repetition/services/SpacedRepetitionEngine.js", "utf8")
    .replace(/^\.pragma\s+library\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionPrompts\.js"\s+as\s+Prompts\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionEssential4000\.js"\s+as\s+Essential4000\s*$/m, "")
    .replace(/^\.import\s+"SpacedRepetitionLexicon\.js"\s+as\s+Lexicon\s*$/m, "");

const essentialSandbox = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(essentialSandbox);
vm.runInContext(essentialCode, essentialSandbox, { filename: "SpacedRepetitionEssential4000.js" });

const promptsSandbox = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp };
vm.createContext(promptsSandbox);
vm.runInContext(promptsCode, promptsSandbox, { filename: "SpacedRepetitionPrompts.js" });

const sandbox = { console, Math, Date, JSON, Array, Object, String, Number, Boolean, RegExp, Essential4000: essentialSandbox, Prompts: promptsSandbox };
vm.createContext(sandbox);
vm.runInContext(lexiconCode, sandbox, { filename: "SpacedRepetitionLexicon.js" });
sandbox.Lexicon = sandbox;
vm.runInContext(engineCode, sandbox, { filename: "SpacedRepetitionEngine.js" });

const nowMs = Date.UTC(2026, 10, 8, 12, 0, 0);
const seeded = sandbox.migrateStorage(null, nowMs);

// 1. Legacy Mode Normalization
for (const legacy of ["reverse", "reverse_flashcard", "reverseFlashcard", "rmc", "reverse_mcq", "reverseMultipleChoice", "matching"]) {
    assert.strictEqual(sandbox.normalizeStudyMode(legacy), "matching", `Expected ${legacy} -> matching`);
}
assert.strictEqual(sandbox.normalizeStudyMode("mcq"), "mc");
assert.strictEqual(sandbox.normalizeStudyMode("cloze"), "cloze");
assert.strictEqual(sandbox.normalizeStudyMode("flashcard"), "flashcard");

const migratedLegacy = sandbox.migrateStorage({
    schemaVersion: 4,
    reviewMode: "reverse_flashcard",
    studyMode: "reverse_mcq",
    cards: seeded.cards.slice(0, 6)
}, nowMs);
assert.strictEqual(migratedLegacy.retainedStorageFields.reviewMode, "matching");
assert.strictEqual(migratedLegacy.retainedStorageFields.studyMode, "matching");
assert.strictEqual(sandbox.normalizeOptions({ studyDirection: "reverse_mcq" }).studyDirection, "matching");

// 2. Matching Round Builder (5 Left Words + 6 Right Definitions with 1 Distractor + Padding when <5 Due)
const dueSix = seeded.cards.slice(0, 6);
const roundFull = sandbox.buildMatchingRound(dueSix, seeded.cards);
assert.strictEqual(roundFull.leftWords.length, 5, "Expected 5 left words");
assert.strictEqual(roundFull.rightDefs.length, 6, "Expected 6 right definitions");
assert.strictEqual(roundFull.leftWords.filter(w => w.inQueue).length, 5);
assert.strictEqual(roundFull.rightDefs.filter(d => d.isDistractor).length, 1, "Expected 1 distractor definition");
for (const w of roundFull.leftWords) {
    assert.ok(roundFull.rightDefs.some(d => !d.isDistractor && d.targetCardId === w.id));
}

// Edge case: only 2 due cards in queue -> pads 3 cards from deck so left column still has 5 words and right column has 6 definitions
const dueTwo = seeded.cards.slice(0, 2);
const roundPadded = sandbox.buildMatchingRound(dueTwo, seeded.cards);
assert.strictEqual(roundPadded.leftWords.length, 5);
assert.strictEqual(roundPadded.leftWords.filter(w => w.inQueue).length, 2);
assert.strictEqual(roundPadded.leftWords.filter(w => !w.inQueue).length, 3);
assert.strictEqual(roundPadded.rightDefs.length, 6);
assert.strictEqual(roundPadded.rightDefs.filter(d => d.isDistractor).length, 1);

// Edge case: deck with <5 total cards (e.g. 3 cards) -> 3 left words + 4 right definitions (3 matching + 1 distractor)
const tinyDeck = seeded.cards.slice(0, 3);
const roundTiny = sandbox.buildMatchingRound(tinyDeck, tinyDeck);
assert.strictEqual(roundTiny.leftWords.length, 3);
assert.strictEqual(roundTiny.rightDefs.length, 4);
assert.strictEqual(roundTiny.rightDefs.filter(d => d.isDistractor).length, 1);

// Edge case: empty studyQueue (0 due/new cards for active filter) -> must return empty round so caught-up state is shown
const roundEmpty = sandbox.buildMatchingRound([], seeded.cards);
assert.strictEqual(roundEmpty.leftWords.length, 0, "Empty studyQueue must not pad non-due cards into a phantom round");
assert.strictEqual(roundEmpty.rightDefs.length, 0);

// The learner sees the masked definition, including for the extra distractor.
const smallPair = ["huge", "massive"].map(front => ({
    id: front, front, definitionEn: "If something is " + front + ", it is very big."
}));
const fillers = seeded.cards.slice(10, 14);
for (const [first, twin] of [smallPair, smallPair.slice().reverse()]) {
    for (const queue of [[first, twin, ...fillers], [first], [first, ...fillers]]) {
        const before = JSON.stringify(queue);
        const round = sandbox.buildMatchingRound(queue, [first, twin, ...fillers], () => 0.32);
        assert(round.leftWords.some(w => w.id === first.id && w.inQueue));
        assert(!round.rightDefs.some(d => d.front === twin.front));
        const cues = round.rightDefs.map(d => promptsSandbox.maskAnswer(d.definitionEn, d, false));
        assert.strictEqual(new Set(cues).size, cues.length);
        assert.strictEqual(round.leftWords.length, 5);
        assert.strictEqual(round.rightDefs.length, 6);
        assert.strictEqual(JSON.stringify(queue), before);
    }
}
assert.strictEqual(promptsSandbox.maskAnswer("A constructor builds objects.", {front: "constructor"}, false),
    "A [...] builds objects.");

// 3. Smart Mode Selection (Combines Matching, Multiple Choice, Cloze Reading; Flashcard as Last Resort)
let state = { bag: [], lastMode: "" };
const seen = new Set();
for (let i = 0; i < 12; i++) {
    const pick = sandbox.selectNextStudyMode(dueSix, seeded.cards, state);
    state = pick.state;
    assert.ok(["matching", "mc", "cloze"].includes(pick.mode), `Unexpected mode ${pick.mode}`);
    assert.notStrictEqual(pick.mode, "flashcard");
    seen.add(pick.mode);
}
assert.strictEqual(seen.size, 3, "Expected all 3 active modes (matching, mc, cloze) to be combined");

// When < 5 cards remain in studyQueue, Smart Mix must use mc/cloze instead of 5-word matching
let tailState = { bag: ["matching", "mc", "cloze"], lastMode: "" };
for (let i = 0; i < 8; i++) {
    const pick = sandbox.selectNextStudyMode(tinyDeck, seeded.cards, tailState);
    tailState = pick.state;
    assert.ok(["mc", "cloze"].includes(pick.mode), `Expected mc/cloze for <5 remaining queue, got ${pick.mode}`);
}

// Last-resort fallback to Flashcard when only 1 bare card without cloze/example exists in deck
const bareSingle = [{
    id: "only-1",
    term: "monad",
    front: "monad",
    meaning: "single unit",
    back: "single unit",
    definitionEn: "single unit",
    example: "",
    clozeText: ""
}];
const fallback = sandbox.selectNextStudyMode(bareSingle, bareSingle, { bag: [], lastMode: "" });
assert.strictEqual(fallback.mode, "flashcard");

// 4. Civil-day interval scheduling & sub-day midnight learning preservation
const baseOpts = sandbox.normalizeOptions({});
const day0EveningMs = new Date(2026, 10, 7, 22, 0, 0).getTime();
const day1MorningMs = new Date(2026, 10, 8, 8, 30, 0).getTime();
const day2MorningMs = new Date(2026, 10, 9, 9, 0, 0).getTime();
const cardHard = sandbox.scheduleReview(Object.assign({}, seeded.cards[0], { id: "c-hard", dueAt: day0EveningMs, dueDate: "2026-11-07" }), "hard", day0EveningMs, baseOpts, {}).card;
const cardGood = sandbox.scheduleReview(Object.assign({}, seeded.cards[1], { id: "c-good", dueAt: day0EveningMs, dueDate: "2026-11-07" }), "good", day0EveningMs, baseOpts, {}).card;
assert.strictEqual(cardHard.interval, 1);
assert.strictEqual(cardGood.interval, 2);
const nextMorningQueue = sandbox.buildStudyQueue([cardHard, cardGood], { options: baseOpts }, day1MorningMs);
assert.strictEqual(JSON.stringify(nextMorningQueue.map(c => c.id)), JSON.stringify(["c-hard"]));
const day2Queue = sandbox.buildStudyQueue([cardGood], { options: baseOpts }, day2MorningMs);
assert.strictEqual(JSON.stringify(day2Queue.map(c => c.id)), JSON.stringify(["c-good"]));

// 5. Schema v5 Essential 4000 lexical repair + lossless user schedule preservation + idempotency
assert.strictEqual(sandbox.SCHEMA_VERSION, 5, "Expected SCHEMA_VERSION === 5");
const v4Corrupted = {
    schemaVersion: 4,
    nextId: 5000,
    historyByDay: { "2026-11-14": { reviewed: 5, passed: 5, newStudied: 2, reviewsDone: 3 } },
    cards: [
        {
            id: "sr-b04-u29-20",
            category: "vocabulary",
            deck: "English Vocabulary",
            language: "en",
            term: "transportation",
            pos: "verb",
            level: "C1",
            meaning: "Transportation is any type of vehicle that can carry people or things.",
            meaningVi: "vận chuyển",
            collocations: [
                "to transportation - vận chuyển",
                "transportation properly - vận chuyển đúng cách"
            ],
            clozeText: "I don’t have a car, so my normal {{c1::transportation::verb — vận chuyển}} is the train.",
            state: "young",
            reps: 1,
            interval: 3,
            ease: 265,
            lapses: 0,
            dueAt: 1794900000000,
            dueDate: "2026-11-17",
            lastReviewedAt: 1794600000000
        }
    ]
};
const upgradedV5 = sandbox.migrateStorage(v4Corrupted, nowMs, baseOpts, sandbox.analyzeTerm);
assert.strictEqual(upgradedV5.schemaVersion, 5);
const fixedTransport = upgradedV5.cards.find(c => c.id === "sr-b04-u29-20");
assert.ok(fixedTransport, "Expected upgraded sr-b04-u29-20");
assert.strictEqual(fixedTransport.pos, "noun", `Expected transportation pos=noun, got ${fixedTransport.pos}`);
assert.strictEqual(fixedTransport.level, "A2", `Expected transportation level=A2, got ${fixedTransport.level}`);
assert.ok(String(fixedTransport.meaningVi || "").includes("phương tiện giao thông"), `Unexpected meaningVi: ${fixedTransport.meaningVi}`);
assert.ok(Array.isArray(fixedTransport.collocations) && fixedTransport.collocations.some(c => /public transportation/i.test(c)),
    `Expected real collocation public transportation, got ${JSON.stringify(fixedTransport.collocations)}`);
assert.ok(!fixedTransport.collocations.some(c => /^to transportation/i.test(c)),
    "Fake collocation 'to transportation' must be removed");
assert.ok(fixedTransport.clozeText.includes("{{c1::transportation::noun"), `Unexpected clozeText: ${fixedTransport.clozeText}`);
assert.strictEqual(fixedTransport.reps, 1);
assert.strictEqual(fixedTransport.interval, 3);
assert.strictEqual(fixedTransport.ease, 265);
assert.strictEqual(fixedTransport.dueDate, "2026-11-17");
assert.strictEqual(fixedTransport.state, "young");
assert.strictEqual(fixedTransport.lastReviewedAt, 1794600000000);
assert.strictEqual(upgradedV5.historyByDay["2026-11-14"].reviewed, 5);

// Idempotency: subsequent reloads at schemaVersion=5 + lexiconRevision=2 preserve manual user edits
const editedAtV5 = Object.assign({}, upgradedV5, {
    cards: [Object.assign({}, fixedTransport, { notes: "user custom note", meaningVi: "user edited meaning" })]
});
const reloadedV5 = sandbox.migrateStorage(editedAtV5, nowMs, baseOpts, sandbox.analyzeTerm);
assert.strictEqual(reloadedV5.cards[0].notes, "user custom note");
assert.strictEqual(reloadedV5.cards[0].meaningVi, "user edited meaning");

// 6. Existing user already on schemaVersion=5 (pre-lexiconRevision=2) gets circular-definition & broken-cloze repairs without losing review history
const preRev2UserV5 = {
    schemaVersion: 5,
    nextId: 5100,
    historyByDay: { "2026-11-17": { reviewed: 12, passed: 11, newStudied: 5, reviewsDone: 7 } },
    cards: [
        {
            id: "sr-b01-u01-10",
            category: "vocabulary",
            deck: "English Vocabulary",
            language: "en",
            term: "hide",
            pos: "verb",
            level: "A2",
            meaning: "To hide is to try not to let others see you.",
            definitionEn: "To hide is to try not to let others see you.",
            meaningVi: "trốn",
            clozeText: "The other children will {{c1::hide::verb — trốn}} while you count to a hundred.",
            state: "young",
            reps: 3,
            lapses: 1,
            interval: 7,
            ease: 245,
            dueAt: 1795000000000,
            dueDate: "2026-11-18",
            lastReviewedAt: 1794400000000,
            notes: "irregular hid/hidden"
        },
        {
            id: "sr-b02-u10-09",
            category: "vocabulary",
            deck: "English Vocabulary",
            language: "en",
            term: "impression",
            pos: "noun",
            level: "B1",
            meaning: "the way of thinking about someone or something",
            definitionEn: "the way of thinking about someone or something",
            meaningVi: "ấn tượng",
            clozeText: "Most people think that most monsters are {{c1::mean::noun — ấn tượng}}.",
            state: "mature",
            reps: 6,
            lapses: 0,
            interval: 28,
            ease: 280,
            dueAt: 1796800000000,
            dueDate: "2026-12-09",
            lastReviewedAt: 1794300000000
        },
        {
            id: "sr-b03-u01-14",
            category: "vocabulary",
            deck: "English Vocabulary",
            language: "en",
            term: "magic",
            pos: "noun",
            level: "A2",
            meaning: "the power to make impossible things happen",
            definitionEn: "the power to make impossible things happen",
            meaningVi: "phép thuật",
            clozeText: "The {{c1::magic::noun — phép thuật}}ian made a rabbit appear.",
            state: "new",
            reps: 0,
            lapses: 0,
            interval: 0,
            ease: 250,
            dueAt: 1794000000000,
            dueDate: "2026-11-08",
            lastReviewedAt: 0
        }
    ]
};
const upgradedRev2 = sandbox.migrateStorage(preRev2UserV5, nowMs, baseOpts, sandbox.analyzeTerm);
assert.strictEqual(upgradedRev2.retainedStorageFields.lexiconRevision, sandbox.Essential4000.LEXICON_REVISION);
assert.ok(upgradedRev2.retainedStorageFields.lexiconRevision >= 3, "Lexicon revision must advance to backfill enriched Book 1 U6+..Book 6 cards");
const advCheck = sandbox.Essential4000.lookupByCardId("sr-b01-u06-01");
assert.ok(advCheck && Array.isArray(advCheck.collocations) && advCheck.collocations.length >= 1 && Array.isArray(advCheck.synonyms) && advCheck.synonyms.length >= 1, "Book 1 Unit 6 advantage must have enriched collocations & synonyms");
const repairedHide = upgradedRev2.cards.find(c => c.id === "sr-b01-u01-10");
assert.strictEqual(sandbox.Prompts.containsAnswerForm(repairedHide.definitionEn, { term: "hide" }), false);
assert.strictEqual(repairedHide.reps, 3);
assert.strictEqual(repairedHide.lapses, 1);
assert.strictEqual(repairedHide.interval, 7);
assert.strictEqual(repairedHide.ease, 245);
assert.strictEqual(repairedHide.notes, "irregular hid/hidden");
const repairedImp = upgradedRev2.cards.find(c => c.id === "sr-b02-u10-09");
assert.ok(repairedImp.clozeText.includes("{{c1::impression::noun"), `Expected impression cloze target repaired, got: ${repairedImp.clozeText}`);
assert.strictEqual(repairedImp.reps, 6);
assert.strictEqual(repairedImp.interval, 28);
const repairedMagic = upgradedRev2.cards.find(c => c.id === "sr-b03-u01-14");
assert.ok(!repairedMagic.clozeText.includes("}}ian"), `Mid-word cloze slice must be repaired, got: ${repairedMagic.clozeText}`);

// 7. Verify 0 pre-answer leaks across all 3,603 Essential 4000 cards (definitions + cloze fronts)
for (const cid of Object.keys(sandbox.Essential4000.CARDS_BY_ID)) {
    const entry = sandbox.Essential4000.lookupByCardId(cid);
    const probe = { id: cid, term: entry.word, front: entry.word, headword: entry.word, clozeText: entry.clozeText };
    const maskedDef = sandbox.Prompts.maskAnswer(entry.definitionEn, probe, false);
    assert.strictEqual(sandbox.Prompts.containsAnswerForm(maskedDef, probe), false, `Leak in ${cid}: ${maskedDef}`);
    const front = sandbox.Prompts.maskAnswer(sandbox.renderClozeFront(entry.clozeText, entry.word), probe, false);
    assert.strictEqual(sandbox.Prompts.containsAnswerForm(front, probe), false, `Cloze leak in ${cid}: ${front}`);
}

// 8. Verify unitVocabularyCards count (78), Again in-session relearning + lapseReturnInterval graduation, and weekendsEnabled=false
const unitCards = sandbox.unitVocabularyCards(nowMs, baseOpts, sandbox.analyzeTerm);
assert.strictEqual(unitCards.length, 78);
assert.strictEqual(unitCards[0].id, "sr-unit01-01");
assert.ok(unitCards[0].term && unitCards[0].meaningVi && unitCards[0].definitionEn && unitCards[0].collocations.length > 0);

const matureSample = {
    id: "sr-test-lapse-1",
    category: "vocabulary",
    language: "en",
    term: "resilient",
    meaning: "able to recover",
    reps: 4,
    interval: 20,
    ease: 250,
    lapses: 0,
    state: "mature"
};
const lapsed = sandbox.computeNextSchedule(matureSample, "again", nowMs, { lapseMultiplier: 0.5, leechThreshold: 6, weekendsEnabled: true });
assert.strictEqual(lapsed.state, "relearning");
assert.strictEqual(lapsed.label, "<10m");
assert.strictEqual(lapsed.intervalDays, 0.01);
assert.strictEqual(lapsed.card.lapseReturnInterval, 10);
const graduated = sandbox.computeNextSchedule(lapsed.card, "good", nowMs + 600000, { lapseMultiplier: 0.5, leechThreshold: 6, weekendsEnabled: true });
assert.strictEqual(graduated.intervalDays, 10);
assert.strictEqual(graduated.card.lapseReturnInterval, 0);

// Friday 2026-11-27 12:00 UTC -> +1d lands on Saturday; weekendsEnabled=false must shift to Monday (+3d)
const fridayNoonMs = Date.UTC(2026, 10, 27, 12, 0, 0);
const noWeekendCard = { id: "sr-test-wknd", category: "knowledge", language: "en", term: "Q", meaning: "A", reps: 0, interval: 0, ease: 250, state: "new" };
const wkndSched = sandbox.computeNextSchedule(noWeekendCard, "hard", fridayNoonMs, { weekendsEnabled: false });
const wkndDow = new Date(wkndSched.nextDueMs).getDay();
assert.ok(wkndDow !== 0 && wkndDow !== 6, `Expected non-weekend due day, got dow=${wkndDow}`);

// Wave 2B: suspend / bury filtering, analytics counts, & CSV/Anki TSV export
const activeC = sandbox.normalizeCard({ id: "c-act", term: "activeWord", meaning: "still due", reps: 1, interval: 1, dueAt: nowMs - 1000, state: "young" }, nowMs);
const suspC = sandbox.normalizeCard({ id: "c-susp", term: "suspendedWord", meaning: "paused", reps: 1, interval: 1, dueAt: nowMs - 1000, state: "young", suspended: true }, nowMs);
const todayKeyNow = sandbox.civilDayKey(nowMs);
const buriedC = sandbox.normalizeCard({ id: "c-bur", term: "buriedWord", meaning: "tomorrow", reps: 1, interval: 1, dueAt: nowMs - 1000, state: "young", buriedUntilDay: todayKeyNow }, nowMs);
assert.strictEqual(suspC.suspended, true);
assert.strictEqual(buriedC.buriedUntilDay, todayKeyNow);

const qToday = sandbox.buildStudyQueue([activeC, suspC, buriedC], {}, {}, nowMs, { dailyNewLimit: 20, dailyReviewLimit: 50 });
assert.deepStrictEqual(Array.from(qToday.map(c => c.id)), ["c-act"]);

const qTomorrow = sandbox.buildStudyQueue([activeC, suspC, buriedC], {}, {}, nowMs + 86400000, { dailyNewLimit: 20, dailyReviewLimit: 50 });
assert.strictEqual(qTomorrow.some(c => c.id === "c-bur"), true);
assert.strictEqual(qTomorrow.some(c => c.id === "c-susp"), false);

const anCounts = sandbox.computeAnalytics([activeC, suspC, buriedC], {}, nowMs, {});
assert.strictEqual(anCounts.counts.suspendedCount, 1);
assert.strictEqual(anCounts.counts.buriedCount, 1);
assert.strictEqual(anCounts.counts.due, 1);

const csvOut = sandbox.exportCardsTabular([
    { term: 'hello, "world"', meaning: "hi there", meaningVi: "xin chào", example: 'Hello, "world"!', cefrLevel: "A1", deck: "General", state: "new", interval: 0, ease: 250, reps: 0, lapses: 0, suspended: false }
], "csv");
assert.ok(csvOut.startsWith("term,meaning,meaningVi,"), "Expected CSV header");
assert.ok(csvOut.includes('"hello, ""world""' + '"'), "Expected RFC 4180 escaped comma & quote");

const tsvOut = sandbox.exportCardsTabular([activeC], "tsv");
const tsvCols = tsvOut.split("\t");
assert.strictEqual(tsvCols.length, 3);
assert.ok(tsvCols[0].includes("activeWord"));

console.log("ALIS_INTERGRATION_SR_ENGINE_PASS");
"""
    res = subprocess.run(["node", "-e", node_script], cwd=ROOT, capture_output=True, text=True, check=False)
    if res.returncode != 0 or "ALIS_INTERGRATION_SR_ENGINE_PASS" not in res.stdout:
        print(res.stdout, file=sys.stderr)
        print(res.stderr, file=sys.stderr)
        raise AssertionError("Alis-Intergration SpacedRepetitionEngine verification failed")


def verify_qml_contracts() -> None:
    sr_qml = (ROOT / "plugins" / "spaced_repetition" / "modules" / "dashboard" / "DashboardSpacedRepetition.qml").read_text(encoding="utf-8")
    sr_service = (ROOT / "plugins" / "spaced_repetition" / "services" / "SpacedRepetition.qml").read_text(encoding="utf-8")
    sr_settings = (ROOT / "plugins" / "spaced_repetition" / "modules" / "settings" / "DashboardSpacedRepetitionSettings.qml").read_text(encoding="utf-8")

    for required in (
        'objectName: "srMatchingBoard"',
        'objectName: "srMatchingLeftColumn"',
        'objectName: "srMatchingCorridor"',
        'objectName: "srMatchingRightColumn"',
        'objectName: "srMatchingLinesCanvas"',
        'objectName: "srMatchingContinueButton"',
        'objectName: "srClozeWordBank"',
        'objectName: "srStudyMode-smart"',
        'objectName: "srStudyMode-" + modelData.id',
        '{ id: "matching",',
        '{ id: "mc",',
        '{ id: "cloze",',
        '{ id: "flashcard",',
        'property bool _suppressMatchingQueueSync: false',
        'function _shouldResetMatchingRoundFromQueue(): bool',
        'function onStudyQueueChanged(): void',
        'function maskedClozeMeaningCue(card): string',
        'maskedClozeMeaningCue(root.backend.currentCard)',
        'readonly property bool isClozeMode: root.backend.studyMode === "cloze"',
        'readonly property bool studyDigitShortcutsActive:',
        'readonly property bool clozeNumericTypingActive:',
        'property string _lastShortcutAction: ""',
        'readonly property color matchedStrokeColor: ColorUtils.mix(Appearance.colors.colPrimary, "#10b981", 0.45)',
        'readonly property color mismatchStrokeColor: Appearance.colors.colError',
        'readOnly: root.answerRevealed',
        'function selectClozeChoice(index: int): bool',
        'readonly property color colAnalyticsColumnBg:',
        'readonly property color colAnalyticsCardBg:',
        'readonly property color colAnalyticsSubBoxBg:',
        'function relativeLuminance(',
        'Appearance.colors.colLayer1Base',
        'Appearance.colors.colLayer2Base',
        'Appearance.colors.colLayer0Base',
        'Appearance.colors.colOutlineVariant',
    ):
        assert required in sr_qml, f"Missing {required} in DashboardSpacedRepetition.qml"

    for forbidden in (
        'objectName: "srStudyMode-reverse"',
        'objectName: "srStudyMode-rmc"',
        'Translation.tr("Reverse MC")',
    ):
        assert forbidden not in sr_qml, f"Forbidden legacy mode token {forbidden} found in DashboardSpacedRepetition.qml"

    assert "function rateCardById(" in sr_service
    assert "function rollNextStudyMode(" in sr_service
    assert "function buildMatchingRound(" in sr_service
    assert "function syncConfiguredStudyDirection(" in sr_service
    assert "function refreshClock(" in sr_service
    assert "function buryCard(" in sr_service
    assert "function suspendCard(" in sr_service
    assert "function unburyAll(" in sr_service
    assert "function exportFilteredCards(" in sr_service
    assert "alis/sr-tts" in sr_service
    assert 'value: "matching"' in sr_settings
    assert '"reverse_flashcard"' in sr_settings
    assert '"reverse_mcq"' in sr_settings


def verify_python_sync_and_wiktionary() -> None:
    import importlib.util
    import json
    import tempfile
    from datetime import datetime, timedelta, timezone

    sync_path = ROOT / "plugins/spaced_repetition/scripts/integrations/nexus_vocab_sync.py"
    spec = importlib.util.spec_from_file_location("nexus_vocab_sync", sync_path)
    sync_mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sync_mod)

    lookup_path = ROOT / "plugins/spaced_repetition/scripts/integrations/lookup_word_level.py"
    spec2 = importlib.util.spec_from_file_location("lookup_word_level", lookup_path)
    lookup_mod = importlib.util.module_from_spec(spec2)
    spec2.loader.exec_module(lookup_mod)

    # 1. German Wiktionary regex does not crash on Substantiv-Tabelle with or without Genus
    parsed_m = lookup_mod.parse_german_wiktionary_wikitext("{{Substantiv-Tabelle\n|Genus=m\n|Nominativ Plural=Tische\n}}")
    assert parsed_m.get("article") == "der" and parsed_m.get("pos") == "noun", parsed_m
    parsed_missing = lookup_mod.parse_german_wiktionary_wikitext("{{Substantiv-Tabelle\n|Nominativ Singular=Auto\n}}")
    assert isinstance(parsed_missing, dict) and "article" not in parsed_missing, parsed_missing

    with tempfile.TemporaryDirectory(prefix="alis-sr-sync-test-") as td:
        vault = Path(td) / "vault"
        db_path = Path(td) / "sr.json"
        db_path.write_text(json.dumps({"schemaVersion": 5, "nextId": 10, "cards": []}), encoding="utf-8")

        # 2. Overdue vault card reconstructs past lastReviewedAt (not now_ms); German path infers language="de"
        de_unit = vault / "40_Academics/05_Language_Learning/German/Core_Vocabulary/Unit_01_Personal_Lexicon.md"
        de_unit.parent.mkdir(parents=True, exist_ok=True)
        tomorrow = (datetime.now(timezone.utc) + timedelta(days=1)).strftime("%Y-%m-%d")
        de_unit.write_text(
            "Der **____** (Noun — cái bàn) ist groß.\n?\n**Tisch** (A1) (/tɪʃ/)\n"
            "* **Meaning (EN):** table\n<!--SR:!2025-01-10,7,250-->\n\n"
            "Das **____** (Noun — ngôi nhà) ist alt.\n?\n**Haus** (A1) (/haʊs/)\n"
            "* **Meaning (EN):** house\n"
            f"<!--SR:!{tomorrow},1,250-->\n",
            encoding="utf-8",
        )
        res = sync_mod.import_from_vault(vault, db_path)
        assert res["ok"] and res["added"] == 2, res
        saved = json.loads(db_path.read_text(encoding="utf-8"))
        by_term = {c["term"]: c for c in saved["cards"]}
        tisch = by_term["Tisch"]
        haus = by_term["Haus"]
        assert tisch["language"] == "de" and tisch["deck"] == "German Vocabulary", tisch
        expected_est_ms = int(datetime(2025, 1, 3, 9, 0, tzinfo=timezone.utc).timestamp() * 1000)
        assert tisch["lastReviewedAt"] == expected_est_ms, (tisch["lastReviewedAt"], expected_est_ms)
        assert haus["lastReviewedAt"] == 0, haus["lastReviewedAt"]

        # 3. German card without sourceRelPath routes to German personal lexicon
        de_meta = sync_mod.resolve_unit_meta({"id": "sr-card-99", "term": "Buch", "language": "de"})
        assert de_meta["relPath"] == "40_Academics/05_Language_Learning/German/Core_Vocabulary/Unit_01_Personal_Lexicon.md", de_meta

        # 4. --force-schedule reverts undone review and removes SR comment on reset, while default sync stays monotonic
        # Normal sync with earlier date does NOT downgrade SR comment
        sync_mod.sync_single_card(vault, de_meta["relPath"], {
            "term": "Haus", "state": "young", "reps": 1, "interval": 1, "ease": 250,
            "dueDate": "2025-02-01", "lastReviewedAt": 1700000000000
        }, force_schedule=False)
        assert f"<!--SR:!{tomorrow},1,250-->" in de_unit.read_text(encoding="utf-8")
        # Force sync reverts schedule (undoLastReview)
        sync_mod.sync_single_card(vault, de_meta["relPath"], {
            "term": "Haus", "state": "young", "reps": 1, "interval": 2, "ease": 240,
            "dueDate": "2025-02-01", "lastReviewedAt": 1700000000000
        }, force_schedule=True)
        assert "<!--SR:!2025-02-01,2,240-->" in de_unit.read_text(encoding="utf-8")
        # Force sync on reset card (state=new, reps=0, lastReviewedAt=0) removes SR comment cleanly
        sync_mod.sync_single_card(vault, de_meta["relPath"], {
            "term": "Haus", "state": "new", "reps": 0, "interval": 0, "ease": 250,
            "dueDate": "2026-12-10", "lastReviewedAt": 0
        }, force_schedule=True)
        assert "<!--SR:!2025-02-01,2,240-->" not in de_unit.read_text(encoding="utf-8")
        assert "<!--SR:!2025-01-10,7,250-->" in de_unit.read_text(encoding="utf-8")


def main() -> None:
    run_engine_verification()
    verify_qml_contracts()
    verify_python_sync_and_wiktionary()
    print("ALIS_INTERGRATION_SPACED_REPETITION_PASS")


if __name__ == "__main__":
    main()
