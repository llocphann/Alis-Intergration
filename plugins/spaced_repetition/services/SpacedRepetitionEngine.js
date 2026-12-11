.pragma library
.import "SpacedRepetitionEssential4000.js" as Essential4000
.import "SpacedRepetitionPrompts.js" as Prompts

// SpacedRepetitionEngine.js
// Pure scheduling, automated syntax parsing, queue construction, and storage migration
// for the Alis Dashboard Spaced Repetition system.
// Inspired by Markdown spaced-repetition workflows with enhancements:
// - Automated syntax & zero-markup structured cards (no <!--SR:...--> pollution)
// - Vocabulary-first (CEFR A1-C2, EN/DE gender/plural/IPA) + General Knowledge & Auto-Cloze
// - Configurable boost multiplier, lapse retention, load balancing, and leech detection.

var SCHEMA_VERSION = 5;
var CURRENT_LEXICON_REVISION = (typeof Essential4000 !== "undefined" && Essential4000 && Number(Essential4000.LEXICON_REVISION) > 0)
    ? Number(Essential4000.LEXICON_REVISION)
    : 2;
var DAY_MS = 86400000;
var MINUTE_MS = 60000;
var CEFR_ORDER = { "A1": 1, "A2": 2, "B1": 3, "B2": 4, "C1": 5, "C2": 6 };
var ACTIVE_STUDY_MODES = ["matching", "mc", "cloze"];
var FALLBACK_STUDY_MODE = "flashcard";
var ALL_STUDY_MODES = ["matching", "mc", "cloze", "flashcard"];

function normalizeStudyMode(rawMode) {
    var m = String(rawMode || "").trim().toLowerCase();
    if (m === "matching" || m === "match" || m === "rmc" || m === "reverse_mcq"
            || m === "reversemultiplechoice" || m === "reverse"
            || m === "reverse_flashcard" || m === "reverseflashcard") {
        return "matching";
    }
    if (m === "mc" || m === "mcq" || m === "multiple_choice" || m === "multiplechoice") {
        return "mc";
    }
    if (m === "cloze" || m === "cloze_reading" || m === "clozereading") {
        return "cloze";
    }
    if (m === "flashcard" || m === "forward") {
        return "flashcard";
    }
    return "matching";
}

function defaultOptions() {
    return {
        enable: true,
        dailyNewLimit: 20,
        dailyReviewLimit: 100,
        baseEase: 250,
        easyBonus: 1.3,
        hardMultiplier: 1.2,
        lapseMultiplier: 0.5,
        maximumInterval: 3650,
        loadBalance: true,
        leechThreshold: 6,
        boostMultiplier: 1.0,
        defaultLanguage: "en",
        studyDirection: "both",
        prioritizeOrder: "due_first",
        autoLookupLevel: true,
        autoLookupOnline: true,
        autoCloze: true,
        dailyGoalCards: 20,
        weekendsEnabled: true
    };
}

function clampNumber(val, minVal, maxVal, fallback) {
    var n = Number(val);
    if (!Number.isFinite(n)) return fallback;
    return Math.max(minVal, Math.min(maxVal, n));
}

function finiteNumOr(val, fallback) {
    if (val === null || val === undefined || val === "")
        return fallback;
    var n = Number(val);
    return Number.isFinite(n) ? n : fallback;
}

function normalizeRatio(val, minRatio, maxRatio, fallback) {
    var n = Number(val);
    if (!Number.isFinite(n)) return fallback;
    if (n > maxRatio && n <= maxRatio * 100) n = n / 100;
    return Math.max(minRatio, Math.min(maxRatio, n));
}

function normalizeOptions(raw) {
    var d = defaultOptions();
    var src = (raw && typeof raw === "object") ? raw : {};
    var lang = String(src.defaultLanguage || d.defaultLanguage).toLowerCase();
    if (["en", "de", "general", "other"].indexOf(lang) < 0) lang = "en";
    var dir = String(src.studyDirection || src.reviewMode || src.studyMode || d.studyDirection).toLowerCase();
    if (dir === "reverse" || dir === "reverse_flashcard" || dir === "reverseflashcard"
            || dir === "rmc" || dir === "reverse_mcq" || dir === "reversemultiplechoice") {
        dir = "matching";
    } else if (dir === "mcq" || dir === "multiple_choice" || dir === "multiplechoice") {
        dir = "mc";
    } else if (dir === "cloze_reading" || dir === "clozereading") {
        dir = "cloze";
    } else if (dir === "flashcard") {
        dir = "forward";
    } else if (dir === "auto" || dir === "smart") {
        dir = "both";
    }
    if (["forward", "matching", "mc", "both", "cloze"].indexOf(dir) < 0) dir = "both";
    var prio = String(src.prioritizeOrder || d.prioritizeOrder).toLowerCase().replace(/-/g, "_");
    if (prio === "hard_first") prio = "hardest_first";
    if (["due_first", "level_asc", "hardest_first", "new_first", "interleaved"].indexOf(prio) < 0) prio = "due_first";

    var out = {
        enable: src.enable !== false,
        dailyNewLimit: Math.round(clampNumber(src.dailyNewLimit, 1, 200, d.dailyNewLimit)),
        dailyReviewLimit: Math.round(clampNumber(src.dailyReviewLimit, 10, 1000, d.dailyReviewLimit)),
        baseEase: Math.round(clampNumber(src.baseEase, 130, 500, d.baseEase)),
        easyBonus: normalizeRatio(src.easyBonus, 1.0, 2.5, d.easyBonus),
        hardMultiplier: normalizeRatio(src.hardMultiplier, 0.5, 1.5, d.hardMultiplier),
        lapseMultiplier: normalizeRatio(src.lapseMultiplier, 0.0, 1.0, d.lapseMultiplier),
        maximumInterval: Math.round(clampNumber(src.maximumInterval, 7, 36525, d.maximumInterval)),
        loadBalance: src.loadBalance !== false,
        leechThreshold: Math.round(clampNumber(src.leechThreshold, 2, 20, d.leechThreshold)),
        boostMultiplier: normalizeRatio(src.boostMultiplier, 0.5, 2.5, d.boostMultiplier),
        defaultLanguage: lang,
        studyDirection: dir,
        prioritizeOrder: prio,
        autoLookupLevel: src.autoLookupLevel !== false,
        autoLookupOnline: src.autoLookupOnline !== false,
        autoCloze: src.autoCloze !== false,
        dailyGoalCards: Math.round(clampNumber(src.dailyGoalCards, 1, 500, d.dailyGoalCards)),
        weekendsEnabled: src.weekendsEnabled !== undefined ? Boolean(src.weekendsEnabled) : d.weekendsEnabled
    };
    try {
        Object.defineProperty(out, "_normalized", { value: true, enumerable: false, configurable: true });
    } catch (e) {}
    return out;
}

function civilDayKey(ms) {
    var d = new Date(Number.isFinite(Number(ms)) ? Number(ms) : Date.now());
    var year = d.getFullYear();
    var month = String(d.getMonth() + 1).padStart(2, "0");
    var day = String(d.getDate()).padStart(2, "0");
    return year + "-" + month + "-" + day;
}

function escapeRegExp(str) {
    return String(str || "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function normalizeClozeMarkup(text) {
    var s = String(text || "");
    var counter = 1;
    // Convert Nexus ==highlight== into {{c1::highlight}}
    s = s.replace(/==([^=\n]+)==/g, function(_, inner) {
        return "{{c" + (counter++) + "::" + inner.trim() + "}}";
    });
    return s;
}

function buildUmlautStemPattern(str) {
    return escapeRegExp(str)
        .replace(/a/gi, "[aäAÄ]")
        .replace(/o/gi, "[oöOÖ]")
        .replace(/u/gi, "[uüUÜ]");
}

function autoGenerateCloze(term, sentence, article) {
    var rawSentence = normalizeClozeMarkup(sentence);
    if (!rawSentence.trim()) return "";
    if (/\{\{c\d+::[^}]+\}\}/.test(rawSentence)) return rawSentence;

    var cleanTerm = String(term || "").trim();
    if (!cleanTerm) return rawSentence;
    var bareTerm = cleanTerm
        .replace(/^(?:der|die|das|sich)\s+/i, "")
        .replace(/\s+(?:mit|an|auf|über|für|von|zu|in|um|nach|vor|aus|bei|gegen|durch|unter|zwischen|to|on|with|for|from|about|of|at)$/i, "")
        .trim();
    if (!bareTerm) return rawSentence;

    var wbStart = "(^|[^a-zA-ZäöüÄÖÜß])";
    var wbEnd = "(?=$|[^a-zA-ZäöüÄÖÜß])";

    // 1. Try matching optional article + word or exact/umlaut-inflected word
    var artPrefix = article && /^(?:der|die|das)$/i.test(article)
        ? "(?:(?:der|die|das|den|dem|des|ein|eine|einen|einem|eines)\\s+)?"
        : "";
    var exactRegex = new RegExp(wbStart + "(" + artPrefix + buildUmlautStemPattern(bareTerm) + "[a-zA-ZäöüÄÖÜß]{0,3})" + wbEnd, "i");
    if (exactRegex.test(rawSentence)) {
        return rawSentence.replace(exactRegex, "$1{{c1::$2}}");
    }

    // 2. Try stem prefix if bareTerm >= 5 chars (handles inflected verbs/nouns and umlauts)
    if (bareTerm.length >= 5) {
        var stem = bareTerm.replace(/(?:en|ern|eln|ing|ed|es)$/i, "");
        if (stem.length < 4) stem = bareTerm.slice(0, Math.max(4, bareTerm.length - 2));
        var stemRegex = new RegExp(wbStart + "(" + buildUmlautStemPattern(stem) + "[a-zA-ZäöüÄÖÜß]{0,5})" + wbEnd, "i");
        if (stemRegex.test(rawSentence)) {
            return rawSentence.replace(stemRegex, "$1{{c1::$2}}");
        }
    }

    // 3. Try German separable verb split across clause (e.g. widerspiegeln -> "spiegeln ... wider", auseinandersetzen -> "setzt ... auseinander")
    var sepMatch = bareTerm.match(/^(auseinander|zusammen|zurück|zurecht|zwischen|gegenüber|entgegen|entlang|entzwei|herunter|herüber|heraus|herein|herauf|heran|herab|herbei|hervor|herum|hinunter|hinüber|hinaus|hinein|hinauf|hinab|hinweg|hinzu|vorüber|vorbei|voraus|voran|vorher|weiter|wieder|wider|nieder|empor|statt|unter|über|nach|teil|fort|fest|frei|fern|gleich|heim|hoch|rein|raus|weg|mit|vor|auf|aus|ein|bei|los|her|hin|dar|ab|an|um|zu)([a-zäöüß]{3,}?)(?:en|eln|ern)$/i);
    if (sepMatch) {
        var prefix = sepMatch[1];
        var verbStem = sepMatch[2];
        var splitRegex = new RegExp(
            wbStart + "(" + buildUmlautStemPattern(verbStem) + "[a-zA-ZäöüÄÖÜß]{0,4})" + wbEnd
            + "([\\s\\S]+?\\s)(" + escapeRegExp(prefix) + ")" + wbEnd,
            "i"
        );
        if (splitRegex.test(rawSentence)) {
            return rawSentence.replace(splitRegex, "$1{{c1::$2}}$3{{c2::$4}}");
        }
    }

    return rawSentence;
}

function renderClozeFront(clozeText, fallbackTerm) {
    var s = normalizeClozeMarkup(clozeText);
    if (!s) return "";
    var fbLower = String(fallbackTerm || "").trim().toLowerCase();
    if (/\{\{c\d+::/.test(s)) {
        return s.replace(/\{\{c\d+::([^:}]+)(?:::([^}]+))?\}\}/g, function(_, answer, hint) {
            var cleanHint = String(hint || "").trim();
            var ansLower = String(answer || "").trim().toLowerCase();
            if (!cleanHint || cleanHint.toLowerCase() === ansLower || (fbLower && cleanHint.toLowerCase() === fbLower)) {
                return "[ ... ]";
            }
            return "[ " + cleanHint + " ]";
        });
    }
    if (fallbackTerm) {
        var generated = autoGenerateCloze(fallbackTerm, s, "");
        if (/\{\{c\d+::/.test(generated)) {
            return renderClozeFront(generated, "");
        }
    }
    return s;
}

function renderClozeBack(clozeText) {
    var s = normalizeClozeMarkup(clozeText);
    return s.replace(/\{\{c\d+::([^:}]+)(?:::[^}]+)?\}\}/g, "$1");
}

function extractFirstClozeTarget(clozeText) {
    var s = normalizeClozeMarkup(clozeText);
    var m = s.match(/\{\{c\d+::([^:}]+)(?:::([^}]+))?\}\}/);
    return m ? { target: m[1].trim(), hint: (m[2] || "").trim() } : null;
}

function extractAllClozeTargets(clozeText) {
    var s = normalizeClozeMarkup(clozeText);
    var targets = [];
    var re = /\{\{c\d+::([^:}]+)(?:::([^}]+))?\}\}/g;
    var m;
    while ((m = re.exec(s)) !== null) {
        if (m[1] && m[1].trim()) targets.push(m[1].trim());
    }
    return targets;
}

function formatIntervalLabel(days) {
    var d = Number(days);
    if (!Number.isFinite(d) || d <= 0.05) return "<10m";
    if (d < 1) return Math.max(1, Math.round(d * 24)) + "h";
    var rounded = Math.round(d);
    if (rounded < 30) return rounded + "d";
    if (rounded < 365) return (Math.round((rounded / 30) * 10) / 10) + "mo";
    return (Math.round((rounded / 365) * 10) / 10) + "y";
}

function formatMorphology(cardOrMorphology) {
    if (!cardOrMorphology) return "";
    if (typeof cardOrMorphology === "string") return cardOrMorphology.trim();
    var list = Array.isArray(cardOrMorphology)
        ? cardOrMorphology
        : (Array.isArray(cardOrMorphology.morphology) ? cardOrMorphology.morphology : []);
    if (!list || list.length === 0) {
        return typeof cardOrMorphology.morphologyText === "string" ? cardOrMorphology.morphologyText.trim() : "";
    }
    var parts = [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item) continue;
        if (typeof item === "string") {
            if (item.trim()) parts.push(item.trim());
            continue;
        }
        var p = String(item.part || "").trim();
        var m = String(item.meaning || "").trim();
        if (!p) continue;
        parts.push(m ? (p + " (" + m + ")") : p);
    }
    return parts.join(" + ");
}

function containsVietnameseDiacritics(str) {
    return /[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]/i.test(String(str || ""));
}

function cleanVietnameseMeaning(raw) {
    var s = String(raw || "").trim();
    if (!s || s.indexOf(" — ") < 0) return s;
    var parts = s.split(" — ");
    var left = String(parts[0] || "").trim();
    var right = parts.slice(1).join(" — ").trim();
    if (!left) return right;
    if (!right) return left;
    if (right.toLowerCase().indexOf(left.toLowerCase()) >= 0) {
        return right;
    }
    return left + ", " + right;
}

function _lookupEssentialCardById(cardId) {
    if (typeof Essential4000 !== "undefined" && Essential4000 && typeof Essential4000.lookupByCardId === "function") {
        return Essential4000.lookupByCardId(cardId);
    }
    return null;
}

function applyEssential4000Canonical(card, canon, lexiconAnalyzer) {
    if (!card || !canon) return card;
    var word = String(canon.word || card.term || "").trim();
    var meaningVi = cleanVietnameseMeaning(canon.meaningVi || "");
    var lex = (typeof lexiconAnalyzer === "function" && word)
        ? lexiconAnalyzer(word, "en")
        : null;
    var morph = (lex && Array.isArray(lex.morphology) && lex.morphology.length > 0)
        ? lex.morphology.slice()
        : (typeof inferMorphology === "function" ? inferMorphology(word, "en") : []);
    card.term = word;
    card.headword = word;
    card.front = word;
    card.article = "";
    card.gender = "";
    card.pos = canon.pos;
    card.level = canon.level;
    card.cefrLevel = canon.level;
    card.levelSource = canon.levelSource;
    card.cefrSource = canon.levelSource;
    card.phonetic = canon.phonetic;
    card.phonetics = canon.phonetic;
    card.definitionEn = canon.definitionEn;
    card.meaning = canon.definitionEn;
    card.back = canon.definitionEn;
    card.meaningVi = meaningVi;
    card.example = canon.example;
    card.clozeText = canon.clozeText;
    card.collocations = Array.isArray(canon.collocations) ? canon.collocations.slice() : [];
    if (Array.isArray(canon.synonyms) && canon.synonyms.length > 0 && (!Array.isArray(card.synonyms) || card.synonyms.length === 0)) {
        card.synonyms = canon.synonyms.slice();
    }
    if (Array.isArray(canon.antonyms) && canon.antonyms.length > 0 && (!Array.isArray(card.antonyms) || card.antonyms.length === 0)) {
        card.antonyms = canon.antonyms.slice();
    }
    if (morph.length > 0) {
        card.morphology = morph;
        card.morphologyText = formatMorphology(morph);
    }
    return card;
}

function normalizeCard(raw, indexFallback, nowMs, rawOptions, lexiconAnalyzer) {
    // Allow calling normalizeCard(raw, nowMs[, rawOptions]) with 2 or 3 arguments
    if (typeof indexFallback === "number" && indexFallback > 1000000000 && (nowMs === undefined || (nowMs && typeof nowMs === "object"))) {
        if (nowMs && typeof nowMs === "object" && rawOptions === undefined) {
            rawOptions = nowMs;
        }
        nowMs = indexFallback;
        indexFallback = 1;
    }
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var src = (raw && typeof raw === "object") ? raw : {};

    var category = String(src.category || "").toLowerCase();
    if (category === "vocab") category = "vocabulary";
    if (["vocabulary", "knowledge", "cloze"].indexOf(category) < 0) {
        category = (src.clozeText && !src.term && !src.front) ? "cloze" : "vocabulary";
    }

    var rawTerm = String(src.term || src.front || src.word || "").trim();
    var rawMeaning = String(src.meaning || src.back || src.answer || "").trim();
    var rawExample = String(src.example || src.context || "").trim();
    var rawCloze = String(src.clozeText || "").trim();

    if (!rawTerm && rawCloze) {
        var extracted = extractFirstClozeTarget(rawCloze);
        if (extracted && extracted.target) {
            rawTerm = extracted.target;
        }
    }

    var analyzer = typeof lexiconAnalyzer === "function"
        ? lexiconAnalyzer
        : (typeof analyzeTerm === "function" ? analyzeTerm : null);
    var lex = null;
    if (category === "vocabulary" && typeof analyzer === "function" && rawTerm) {
        lex = analyzer(rawTerm, src.language || "");
    }

    var language = String((lex && lex.language) || src.language || (category === "vocabulary" ? opts.defaultLanguage : "general")).toLowerCase();
    if (["en", "de", "general", "other"].indexOf(language) < 0) language = "en";

    var article = String(src.article || src.gender || (lex && lex.article) || "").trim();
    var plural = String(src.plural !== undefined && src.plural !== "" ? src.plural : ((lex && lex.plural) || "")).trim();
    var rawSrcPos = String(src.pos !== undefined ? src.pos : "").trim();
    var pos = (rawSrcPos !== "" && rawSrcPos.toLowerCase() !== "word")
        ? rawSrcPos
        : String((lex && lex.pos) || "").trim();
    var phonetic = String(src.phonetic || src.phonetics || (lex && lex.phonetic) || "").trim();

    // Clean bogus noun article on German non-nouns (e.g. adjectives like "nachhaltig" previously inferred as "der")
    if (language === "de"
            && pos
            && ["adj", "adjective", "adv", "adverb", "verb", "v"].indexOf(pos.toLowerCase()) >= 0
            && ["der", "die", "das"].indexOf(article.toLowerCase()) >= 0
            && !(lex && lex.article)) {
        article = "";
    }

    var rawLevel = String(src.level || src.cefrLevel || (opts.autoLookupLevel !== false && lex && lex.level) || "").toUpperCase().trim();
    if (["A1", "A2", "B1", "B2", "C1", "C2"].indexOf(rawLevel) < 0) {
        rawLevel = (category === "vocabulary" && opts.autoLookupLevel !== false) ? "B1" : "";
    }
    var levelSource = String(src.levelSource || src.cefrSource || (opts.autoLookupLevel !== false && lex && lex.levelSource) || (rawLevel ? "Manual / Heuristic" : "")).trim();

    var term = (lex && lex.word && !src.keepRawTerm) ? lex.word : rawTerm;
    var rawFrontFallback = String(src.front || term).trim();
    if (language === "de" && !article && ["adj", "adjective", "adv", "adverb", "verb", "v"].indexOf(pos.toLowerCase()) >= 0) {
        rawFrontFallback = rawFrontFallback.replace(/^(der|die|das)\s+/i, "").trim() || term;
    }
    var displayFront = (language === "de" && article && ["der", "die", "das", "sich"].indexOf(article.toLowerCase()) >= 0 && !new RegExp("^" + escapeRegExp(article) + "\\s+", "i").test(term))
        ? (article + " " + term)
        : rawFrontFallback;
    var explicitDefinitionEn = String(src.definitionEn || "").trim();
    var explicitMeaningVi = String(src.meaningVi || "").trim();
    var lexMeaningEn = String((lex && (lex.definitionEn || lex.meaning)) || "").trim();
    var lexMeaningVi = String((lex && lex.meaningVi) || "").trim();

    if (category === "vocabulary") {
        if (containsVietnameseDiacritics(rawMeaning)) {
            if (!explicitMeaningVi) explicitMeaningVi = rawMeaning;
            if (explicitDefinitionEn && !containsVietnameseDiacritics(explicitDefinitionEn)) {
                rawMeaning = explicitDefinitionEn;
            } else if (lexMeaningEn && !containsVietnameseDiacritics(lexMeaningEn)) {
                rawMeaning = lexMeaningEn;
            }
        } else {
            if (!rawMeaning && lexMeaningEn) rawMeaning = lexMeaningEn;
            if (!explicitDefinitionEn && rawMeaning) explicitDefinitionEn = rawMeaning;
        }
        if (!explicitMeaningVi && lexMeaningVi) explicitMeaningVi = lexMeaningVi;
        if (!explicitDefinitionEn && lexMeaningEn && !containsVietnameseDiacritics(lexMeaningEn)) {
            explicitDefinitionEn = lexMeaningEn;
        }
        if (!rawMeaning && explicitDefinitionEn) rawMeaning = explicitDefinitionEn;
        if (!rawMeaning && explicitMeaningVi) rawMeaning = explicitMeaningVi;
    } else {
        if (!rawMeaning && lexMeaningEn) rawMeaning = lexMeaningEn;
    }
    var definitionEn = explicitDefinitionEn || rawMeaning;
    var meaningVi = cleanVietnameseMeaning(explicitMeaningVi);
    if (!rawExample && lex && lex.example) rawExample = lex.example;

    var clozeText = rawCloze;
    if (!clozeText && opts.autoCloze && rawExample && term) {
        clozeText = autoGenerateCloze(term, rawExample, article);
    } else if (clozeText) {
        clozeText = normalizeClozeMarkup(clozeText);
    }

    var reps = Math.max(0, Math.round(Number(src.reps) || 0));
    var lapses = Math.max(0, Math.round(Number(src.lapses) || 0));
    var interval = Math.max(0, Number(src.interval) || 0);
    var ease = Math.round(clampNumber(src.ease, 130, 500, opts.baseEase));
    var dueAt = now;
    var hasValidDueDate = typeof src.dueDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(src.dueDate.trim());
    var parsedDueAt = finiteNumOr(src.dueAt, NaN);
    var hasFiniteDueAt = Number.isFinite(parsedDueAt);
    if (hasValidDueDate && (!hasFiniteDueAt || (interval >= 1 && civilDayKey(parsedDueAt) !== src.dueDate.trim()))) {
        var parsedDue = parseCivilDayLocalMs(src.dueDate.trim(), 9);
        if (Number.isFinite(parsedDue)) dueAt = parsedDue;
    } else if (hasFiniteDueAt) {
        dueAt = parsedDueAt;
    }
    var dueDate = hasValidDueDate
        ? src.dueDate.trim()
        : civilDayKey(dueAt);
    var createdAt = finiteNumOr(src.createdAt, now);
    var lastReviewedAt = finiteNumOr(src.lastReviewedAt, 0);

    var state = String(src.state || "").toLowerCase();
    if (["new", "learning", "review", "relearning", "young", "mature"].indexOf(state) < 0) {
        state = reps === 0 ? "new" : (interval < 1 ? "learning" : (interval >= 21 ? "mature" : "young"));
    }

    var synonyms = [];
    if (Array.isArray(src.synonyms)) {
        synonyms = src.synonyms.map(function(s) { return String(s || "").trim(); }).filter(Boolean);
    } else if (typeof src.synonyms === "string" && src.synonyms.trim()) {
        synonyms = src.synonyms.split(/[,;]/).map(function(s) { return s.trim(); }).filter(Boolean);
    }
    if (synonyms.length === 0 && lex && Array.isArray(lex.synonyms)) {
        synonyms = lex.synonyms.slice();
    }

    var antonyms = [];
    if (Array.isArray(src.antonyms)) {
        antonyms = src.antonyms.map(function(s) { return String(s || "").trim(); }).filter(Boolean);
    } else if (typeof src.antonyms === "string" && src.antonyms.trim()) {
        antonyms = src.antonyms.split(/[,;]/).map(function(s) { return s.trim(); }).filter(Boolean);
    }
    if (antonyms.length === 0 && lex && Array.isArray(lex.antonyms)) {
        antonyms = lex.antonyms.slice();
    }

    var collocations = [];
    if (Array.isArray(src.collocations)) {
        collocations = src.collocations.map(function(c) { return String(c || "").trim(); }).filter(Boolean);
    } else if (typeof src.collocations === "string" && src.collocations.trim()) {
        collocations = src.collocations.split(/[\n;]/).map(function(c) { return c.trim(); }).filter(Boolean);
    }
    if (collocations.length > 0 && category === "vocabulary") {
        var posLower = pos.toLowerCase();
        collocations = collocations.filter(function(col) {
            var phrasePart = col.split(/\s+(?:—|–|-)\s+/)[0].trim().toLowerCase();
            if (!phrasePart) return false;
            if (/\bproperly$/.test(phrasePart)) return false;
            if (posLower && posLower !== "verb" && posLower !== "v" && phrasePart.indexOf("to " + term.toLowerCase()) === 0) return false;
            if ((posLower === "verb" || posLower === "v") && (phrasePart === "a " + term.toLowerCase() || phrasePart === "an " + term.toLowerCase())) return false;
            return true;
        });
    }
    if (collocations.length === 0 && lex && Array.isArray(lex.collocations)) {
        collocations = lex.collocations.slice();
    }

    var morphology = [];
    if (Array.isArray(src.morphology) && src.morphology.length > 0) {
        morphology = src.morphology.map(function(m) {
            if (!m || typeof m !== "object") return null;
            return {
                part: String(m.part || "").trim(),
                kind: String(m.kind || "root").trim(),
                meaning: String(m.meaning || "").trim()
            };
        }).filter(function(m) { return m && m.part; });
    }
    if (morphology.length === 0 && lex && Array.isArray(lex.morphology) && lex.morphology.length > 0) {
        morphology = lex.morphology.slice();
    }
    if (morphology.length === 0 && category === "vocabulary" && term && typeof inferMorphology === "function") {
        morphology = inferMorphology(term, language);
    }
    var morphologyText = String(src.morphologyText || formatMorphology(morphology) || (lex && lex.morphologyText) || "").trim();

    var tags = [];
    if (Array.isArray(src.tags)) {
        tags = src.tags.map(function(t) { return String(t || "").trim(); }).filter(Boolean);
    }

    var isLeech = Boolean(src.isLeech) || lapses >= opts.leechThreshold;

    return {
        id: String(src.id || ("sr-card-" + (indexFallback || 1))),
        category: category,
        deck: (function() {
            var d = String(src.deck || "").trim();
            if (category === "vocabulary" && (!d || /^(?:Default|Unit\s*\d+)$/i.test(d))) {
                return language === "de" ? "German Vocabulary" : "English Vocabulary";
            }
            return d || (category === "vocabulary" ? (language === "de" ? "German Vocabulary" : "English Vocabulary") : "Knowledge & Concepts");
        })(),
        language: language,
        term: term,
        headword: term,
        front: displayFront,
        article: article,
        gender: article,
        plural: plural,
        pos: pos,
        phonetic: phonetic,
        phonetics: phonetic,
        level: rawLevel,
        cefrLevel: rawLevel,
        levelSource: levelSource,
        cefrSource: levelSource,
        meaning: rawMeaning,
        back: rawMeaning,
        definitionEn: definitionEn,
        meaningVi: meaningVi,
        example: rawExample,
        clozeText: clozeText,
        notes: String(src.notes || "").trim(),
        sourceRelPath: String(src.sourceRelPath || "").trim(),
        sourcePage: Math.max(0, Math.trunc(Number(src.sourcePage) || 0)),
        collocations: collocations,
        morphology: morphology,
        morphologyText: morphologyText,
        synonyms: synonyms,
        antonyms: antonyms,
        tags: tags,
        bidirectional: src.bidirectional !== undefined ? Boolean(src.bidirectional) : (category === "vocabulary"),
        state: state,
        interval: interval,
        ease: ease,
        reps: reps,
        lapses: lapses,
        lapseReturnInterval: Math.max(0, Number(src.lapseReturnInterval) || 0),
        isLeech: isLeech,
        suspended: Boolean(src.suspended),
        buriedUntilDay: String(src.buriedUntilDay ?? ""),
        dueAt: dueAt,
        dueDate: dueDate,
        createdAt: createdAt,
        lastReviewedAt: lastReviewedAt
    };
}

function chooseBalancedInterval(rawDays, nowMs, dueCountsByDay, maxInterval) {
    var base = Math.max(1, Math.min(maxInterval, Math.round(rawDays)));
    if (!dueCountsByDay || typeof dueCountsByDay !== "object" || base < 4) {
        return base;
    }
    var span = base <= 14 ? 1 : 2;
    var minOffset = base <= 7 ? 0 : -span;
    var todayStr = civilDayKey(nowMs);
    var bestOffset = 0;
    var bestLoad = Infinity;
    for (var offset = minOffset; offset <= span; offset++) {
        var candidate = base + offset;
        if (candidate < 2 || candidate > maxInterval) continue;
        var key = addDaysKey(todayStr, candidate, nowMs);
        var load = Number(dueCountsByDay[key]) || 0;
        // Tie-break toward the exact base interval (offset === 0)
        if (load < bestLoad || (load === bestLoad && Math.abs(offset) < Math.abs(bestOffset))) {
            bestLoad = load;
            bestOffset = offset;
        }
    }
    return base + bestOffset;
}

function computePositiveRatingDays(c, opts, now, dueCountsByDay) {
    var ease = c.ease;
    var reps = c.reps;
    var oldInterval = Math.max(0, Number(c.interval) || 0);
    var boost = opts.boostMultiplier;
    var maxInt = opts.maximumInterval;

    if (c.state === "relearning" && Number(c.lapseReturnInterval) >= 1 && reps === 0 && oldInterval < 1) {
        var retGood = Math.min(maxInt, Math.max(1, Math.round(Number(c.lapseReturnInterval) * boost)));
        var retHard = Math.min(maxInt, Math.max(1, Math.round(retGood * 0.7)));
        var retEasy = Math.min(maxInt, Math.max(retGood + 1, Math.round(retGood * opts.easyBonus)));
        return { hard: retHard, good: retGood, easy: retEasy };
    }

    if (reps === 0 && oldInterval < 1) {
        var initHard = Math.min(maxInt, Math.max(1, Math.round(1 * boost)));
        var initGood = Math.min(maxInt, Math.max(initHard + 1, Math.round(2 * boost)));
        var initEasy = Math.min(maxInt, Math.max(initGood + 1, Math.round(3 * boost)));
        return { hard: initHard, good: initGood, easy: initEasy };
    }

    var baseInt = Math.max(1, oldInterval);
    var hardRaw = Math.max(baseInt + 1, baseInt * opts.hardMultiplier * boost);
    var hardDays = Math.min(maxInt, Math.round(hardRaw));

    var goodEaseFactor = Math.max(1.3, ease / 100);
    var goodRaw = Math.max(hardDays + 1, baseInt * goodEaseFactor * boost);
    var goodDays = (opts.loadBalance && reps >= 2)
        ? Math.min(maxInt, Math.max(hardDays + 1, chooseBalancedInterval(goodRaw, now, dueCountsByDay, maxInt)))
        : Math.min(maxInt, Math.max(hardDays + 1, Math.round(goodRaw)));

    var easyEaseFactor = Math.max(1.3, Math.min(500, ease + 15) / 100);
    var easyRaw = Math.max(goodDays + 1, baseInt * easyEaseFactor * opts.easyBonus * boost);
    var easyDays = (opts.loadBalance && reps >= 2)
        ? Math.min(maxInt, Math.max(goodDays + 1, chooseBalancedInterval(easyRaw, now, dueCountsByDay, maxInt)))
        : Math.min(maxInt, Math.max(goodDays + 1, Math.round(easyRaw)));

    return { hard: hardDays, good: goodDays, easy: easyDays };
}

function _shiftOffWeekend(dueMs, intervalDays, maxInt) {
    if (intervalDays < 1)
        return { dueMs: dueMs, intervalDays: intervalDays };
    var dt = new Date(dueMs);
    var dow = dt.getDay(); // 0=Sun, 6=Sat
    var extraDays = dow === 6 ? 2 : (dow === 0 ? 1 : 0);
    if (extraDays <= 0)
        return { dueMs: dueMs, intervalDays: intervalDays };
    var shiftedInterval = Math.min(maxInt, intervalDays + extraDays);
    var appliedExtra = shiftedInterval - intervalDays;
    return {
        dueMs: dueMs + appliedExtra * DAY_MS,
        intervalDays: shiftedInterval
    };
}

function computeNextSchedule(card, rating, nowMs, rawOptions, dueCountsByDay) {
    // Support both (card, rating, nowMs, rawOptions, dueCountsByDay)
    // and (card, rating, rawOptions, dueCountsByDay, nowMs)
    if (nowMs && typeof nowMs === "object") {
        var tmpOpts = nowMs;
        var tmpCounts = rawOptions;
        var tmpNow = dueCountsByDay;
        rawOptions = tmpOpts;
        dueCountsByDay = tmpCounts;
        nowMs = tmpNow;
    }
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var c = normalizeCard(card, 1, now, opts, null);
    var r = (rating === undefined || rating === null || String(rating).trim() === "")
        ? "good"
        : String(rating).trim().toLowerCase();

    var ease = c.ease;
    var reps = c.reps;
    var lapses = c.lapses;
    var oldInterval = Math.max(0, Number(c.interval) || 0);
    var nextInterval = 1;
    var nextDueMs = now + DAY_MS;
    var nextState = "young";
    var nextLapseReturn = 0;
    var positiveDays = computePositiveRatingDays(c, opts, now, dueCountsByDay);

    if (r === "again" || r === "0" || r === "reset") {
        lapses += 1;
        ease = Math.max(130, ease - 20);
        nextLapseReturn = (reps >= 2 && oldInterval > 2 && opts.lapseMultiplier > 0)
            ? Math.max(1, Math.round(oldInterval * opts.lapseMultiplier))
            : 0;
        nextInterval = 0.01;
        nextDueMs = now + 10 * MINUTE_MS;
        nextState = reps === 0 ? "learning" : "relearning";
        reps = 0;
    } else if (r === "hard" || r === "1") {
        ease = Math.max(130, ease - 15);
        nextInterval = positiveDays.hard;
        nextDueMs = now + nextInterval * DAY_MS;
        reps += 1;
        nextState = nextInterval >= 21 ? "mature" : "young";
    } else if (r === "easy" || r === "3" || r === "4") {
        ease = Math.min(500, ease + 15);
        nextInterval = positiveDays.easy;
        nextDueMs = now + nextInterval * DAY_MS;
        reps += 1;
        nextState = nextInterval >= 21 ? "mature" : "young";
    } else {
        // "good" / "normal" / "2" (default)
        nextInterval = positiveDays.good;
        nextDueMs = now + nextInterval * DAY_MS;
        reps += 1;
        nextState = nextInterval >= 21 ? "mature" : "young";
    }

    if (nextInterval >= 1 && opts.weekendsEnabled === false) {
        var shifted = _shiftOffWeekend(nextDueMs, nextInterval, opts.maximumInterval);
        nextDueMs = shifted.dueMs;
        nextInterval = shifted.intervalDays;
        nextState = nextInterval >= 21 ? "mature" : "young";
    }

    var nextDueDate = nextInterval >= 1
        ? addDaysKey(civilDayKey(now), Math.round(nextInterval), now)
        : civilDayKey(now);
    var isLeech = lapses >= opts.leechThreshold;
    var updated = Object.assign({}, c, {
        ease: ease,
        reps: reps,
        lapses: lapses,
        lapseReturnInterval: nextLapseReturn,
        isLeech: isLeech,
        interval: nextInterval,
        dueAt: nextDueMs,
        dueDate: nextDueDate,
        lastReviewedAt: now,
        state: nextState
    });

    return Object.assign({}, updated, {
        card: updated,
        intervalDays: nextInterval,
        nextDueMs: nextDueMs,
        label: formatIntervalLabel(nextInterval),
        state: nextState,
        isLeech: isLeech
    });
}

function scheduleReview(card, rating, nowMs, rawOptions, dueCountsByDay) {
    return computeNextSchedule(card, rating, nowMs, rawOptions, dueCountsByDay);
}

function previewIntervals(card, nowMs, rawOptions, dueCountsByDay) {
    if (!card || typeof card !== "object") {
        return { again: "<10m", hard: "1d", good: "2d", easy: "3d" };
    }
    return {
        again: computeNextSchedule(card, "again", nowMs, rawOptions, dueCountsByDay).label,
        hard: computeNextSchedule(card, "hard", nowMs, rawOptions, dueCountsByDay).label,
        good: computeNextSchedule(card, "good", nowMs, rawOptions, dueCountsByDay).label,
        easy: computeNextSchedule(card, "easy", nowMs, rawOptions, dueCountsByDay).label
    };
}

function parseNexusSrComment(text) {
    // Matches <!--SR:!2026-11-05,4,270-->
    var m = String(text || "").match(/<!--\s*SR:!(\d{4}-\d{2}-\d{2}),(\d+),(\d+)\s*-->/);
    var cleaned = String(text || "").replace(/<!--\s*SR:![\s\S]*?-->/g, "").trim();
    if (!m) {
        return { cleaned: cleaned, schedule: null };
    }
    var dueMs = Date.parse(m[1] + "T09:00:00Z");
    var interval = Math.max(1, parseInt(m[2], 10) || 1);
    var ease = clampNumber(parseInt(m[3], 10), 130, 500, 250);
    return {
        cleaned: cleaned,
        schedule: {
            dueAt: Number.isFinite(dueMs) ? dueMs : Date.now(),
            dueDate: m[1],
            interval: interval,
            ease: ease,
            reps: 1,
            state: "review"
        }
    };
}

function parseNexusUnitCard(frontLines, backLines, deck, prefLang, schedule, opts, lexiconAnalyzer) {
    var headLine = String(backLines[0] || "").trim();
    var headMatch = headLine.match(/^\*\*(.+?)\*\*\s*(?:\(([A-C][12])\))?\s*(?:\(([^)]+)\))?/i);
    if (!headMatch) return null;

    var word = headMatch[1].trim();
    var cefr = (headMatch[2] || "").toUpperCase();
    var ipa = (headMatch[3] || "").trim();

    var hintMatch = frontLines.match(/\*\*____\*\*\s*(?:\(([^)]+)\))?/);
    var pos = "";
    var shortMeaning = "";
    if (hintMatch && hintMatch[1]) {
        var inside = hintMatch[1].trim();
        var sepParts = inside.split(/\s*(?:—|–|-)\s*/);
        if (sepParts.length >= 2) {
            var rawPos = sepParts[0].trim().toLowerCase();
            if (rawPos === "adjective") pos = "adj";
            else if (rawPos === "adverb") pos = "adv";
            else if (rawPos === "noun" || rawPos === "verb") pos = rawPos;
            else pos = rawPos;
            shortMeaning = sepParts.slice(1).join(" — ").trim();
        } else {
            shortMeaning = inside;
        }
    }

    var cleanExample = frontLines.replace(/\*\*____\*\*\s*(?:\([^)]+\))?/g, word).replace(/\s+/g, " ").trim();
    var clozeHint = (pos && shortMeaning) ? (pos + " — " + shortMeaning) : (shortMeaning || pos);
    var clozeReplacement = clozeHint ? ("{{c1::" + word + "::" + clozeHint + "}}") : ("{{c1::" + word + "}}");
    var clozeText = frontLines.replace(/\*\*____\*\*\s*(?:\([^)]+\))?/g, clozeReplacement).replace(/\s+/g, " ").trim();

    var meaningEn = "";
    var meaningDetail = "";
    var collocations = [];
    var morphologyText = "";
    var synonyms = [];
    var antonyms = [];
    var notes = "";
    var inCollocs = false;
    for (var i = 1; i < backLines.length; i++) {
        var bl = String(backLines[i] || "").trim();
        if (!bl) continue;
        if (/^[-*•]\s*\*\*Meaning\s*(?:\(EN\))?\s*:\*\*/i.test(bl)) {
            meaningEn = bl.replace(/^[-*•]\s*\*\*Meaning\s*(?:\(EN\))?\s*:\*\*\s*/i, "").trim();
            inCollocs = false;
        } else if (/^[-*•]\s*\*\*(?:Nghĩa|Meaning|Definition)\s*:\*\*/i.test(bl)) {
            meaningDetail = bl.replace(/^[-*•]\s*\*\*(?:Nghĩa|Meaning|Definition)\s*:\*\*\s*/i, "").trim();
            inCollocs = false;
        } else if (/^[-*•]\s*\*\*Collocations\s*:\*\*/i.test(bl)) {
            inCollocs = true;
            continue;
        } else if (/^[-*•]\s*\*\*Morphology\s*:\*\*/i.test(bl)) {
            morphologyText = bl.replace(/^[-*•]\s*\*\*Morphology\s*:\*\*\s*/i, "").trim();
            inCollocs = false;
        } else if (/^[-*•]\s*\*\*Synonyms\s*:\*\*/i.test(bl)) {
            synonyms = bl.replace(/^[-*•]\s*\*\*Synonyms\s*:\*\*\s*/i, "").split(",").map(function(s) { return s.trim(); }).filter(Boolean);
            inCollocs = false;
        } else if (/^[-*•]\s*\*\*Antonyms\s*:\*\*/i.test(bl)) {
            antonyms = bl.replace(/^[-*•]\s*\*\*Antonyms\s*:\*\*\s*/i, "").split(",").map(function(s) { return s.trim(); }).filter(Boolean);
            inCollocs = false;
        } else if (/^[-*•]\s*\*\*Notes?\s*:\*\*/i.test(bl)) {
            notes = bl.replace(/^[-*•]\s*\*\*Notes?\s*:\*\*\s*/i, "").trim();
            inCollocs = false;
        } else if (inCollocs && /^[-*•]\s+/.test(bl) && !/^[-*•]\s*\*\*/.test(bl)) {
            collocations.push(bl.replace(/^[-*•]\s+/, "").trim());
        }
    }

    var fullMeaning = cleanVietnameseMeaning((shortMeaning && meaningDetail && shortMeaning.toLowerCase() !== meaningDetail.toLowerCase())
        ? (shortMeaning + " — " + meaningDetail)
        : (meaningDetail || shortMeaning));

    var resolvedDeck = (deck && !/^(?:Default|Unit\s*\d+)$/i.test(deck))
        ? deck
        : ((prefLang || "en") === "de" ? "German Vocabulary" : "English Vocabulary");
    var now = Date.now();
    var payload = {
        category: "vocabulary",
        deck: resolvedDeck,
        language: prefLang || "en",
        term: word,
        pos: pos,
        phonetic: ipa,
        level: cefr,
        levelSource: cefr ? "4000 Essential English Words Vol. 5" : "",
        meaning: meaningEn,
        definitionEn: meaningEn,
        meaningVi: fullMeaning,
        example: cleanExample,
        clozeText: clozeText,
        collocations: collocations,
        morphologyText: morphologyText,
        synonyms: synonyms,
        antonyms: antonyms,
        notes: notes,
        bidirectional: true,
        state: (schedule && schedule.state) ? String(schedule.state) : "new",
        interval: (schedule && finiteNumOr(schedule.interval, -1) >= 0) ? Math.max(0, finiteNumOr(schedule.interval, 0)) : 0,
        ease: (schedule && finiteNumOr(schedule.ease, -1) > 0) ? clampNumber(schedule.ease, 130, 500, opts.baseEase) : opts.baseEase,
        reps: (schedule && finiteNumOr(schedule.reps, -1) >= 0) ? Math.max(0, Math.round(finiteNumOr(schedule.reps, 0))) : 0,
        lapses: (schedule && finiteNumOr(schedule.lapses, -1) >= 0) ? Math.max(0, Math.round(finiteNumOr(schedule.lapses, 0))) : 0,
        dueAt: (schedule && Number.isFinite(finiteNumOr(schedule.dueAt, NaN))) ? finiteNumOr(schedule.dueAt, now) : now,
        dueDate: (schedule && typeof schedule.dueDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(schedule.dueDate.trim())) ? schedule.dueDate.trim() : civilDayKey(now),
        lastReviewedAt: (schedule && finiteNumOr(schedule.lastReviewedAt, -1) >= 0) ? finiteNumOr(schedule.lastReviewedAt, 0) : 0
    };
    return normalizeCard(payload, 1, now, opts, lexiconAnalyzer);
}

function parseSingleQuickEntry(rawBlock, defaults, lexiconAnalyzer) {
    var srParsed = parseNexusSrComment(rawBlock);
    var text = srParsed.cleaned.trim();
    if (!text || /^#+$/.test(text)) return null;

    var opts = normalizeOptions(defaults);
    var deck = String((defaults && defaults.deck) || "").trim();
    var prefLang = String((defaults && defaults.language) || opts.defaultLanguage);
    var category = String((defaults && defaults.category) || "auto").toLowerCase();

    // Check multi-line ? or ?? separator (Nexus SR multi-line card)
    var lines = text.split(/\r?\n/).map(function(l) { return l.trim(); }).filter(Boolean);
    var qIndex = lines.indexOf("?");
    var qqIndex = lines.indexOf("??");
    if (qIndex > 0 || qqIndex > 0) {
        var sepIdx = qqIndex > 0 ? qqIndex : qIndex;
        var frontLines = lines.slice(0, sepIdx).join(" ");
        var backLines = lines.slice(sepIdx + 1);
        if (/\*\*____\*\*/.test(frontLines) && backLines.length > 0 && /^\*\*.+?\*\*/.test(backLines[0])) {
            var unitCard = parseNexusUnitCard(frontLines, backLines, deck, prefLang, srParsed.schedule, opts, lexiconAnalyzer);
            if (unitCard) return unitCard;
        }
        var meaningLine = backLines[0] || "";
        var exampleLine = backLines.slice(1).join(" ");
        return buildParsedEntry(frontLines, meaningLine, exampleLine, qqIndex > 0, category, deck, prefLang, srParsed.schedule, opts, lexiconAnalyzer);
    }

    // Check if the block is a pure cloze line (contains ==...== or {{c1::...}} without separator)
    var hasClozeMarkup = /==[^=\n]+==|\{\{c\d+::[^}]+\}\}/.test(text);
    var hasInlineSep = /\s(?:::|::|—|–|-|\||=)\s|\t/.test(text);
    if (hasClozeMarkup && !hasInlineSep) {
        var normCloze = normalizeClozeMarkup(text);
        var targetObj = extractFirstClozeTarget(normCloze);
        var targetWord = targetObj ? targetObj.target : "";
        var cardCat = category === "vocab" ? "vocab" : "cloze";
        return normalizeCard({
            category: cardCat,
            deck: deck || "Cloze & Context",
            language: prefLang,
            term: targetWord || normCloze.slice(0, 40),
            meaning: targetObj && targetObj.hint ? targetObj.hint : targetWord,
            example: renderClozeBack(normCloze),
            clozeText: normCloze,
            bidirectional: false,
            dueAt: srParsed.schedule ? srParsed.schedule.dueAt : undefined,
            interval: srParsed.schedule ? srParsed.schedule.interval : 0,
            ease: srParsed.schedule ? srParsed.schedule.ease : opts.baseEase,
            reps: srParsed.schedule ? srParsed.schedule.reps : 0,
            state: srParsed.schedule ? srParsed.schedule.state : "new"
        }, 1, Date.now(), opts, lexiconAnalyzer);
    }

    // Check single-line or multi-line natural entry
    var singleLine = lines[0] || "";
    var extraLines = lines.slice(1);
    var bidirectional = false;
    var leftPart = "";
    var rightPart = "";

    if (singleLine.indexOf(":::") >= 0) {
        var parts3 = singleLine.split(":::");
        leftPart = parts3[0].trim();
        rightPart = parts3.slice(1).join(":::").trim();
        bidirectional = true;
    } else if (singleLine.indexOf("::") >= 0) {
        var parts2 = singleLine.split("::");
        leftPart = parts2[0].trim();
        rightPart = parts2.slice(1).join("::").trim();
    } else if (singleLine.indexOf("\t") >= 0) {
        var tabParts = singleLine.split("\t");
        leftPart = tabParts[0].trim();
        rightPart = tabParts.slice(1).join(" ").trim();
    } else {
        var dashMatch = singleLine.match(/^(.+?)\s+(?:—|–|-|:|=)\s+(.+)$/);
        if (dashMatch) {
            leftPart = dashMatch[1].trim();
            rightPart = dashMatch[2].trim();
        } else if (extraLines.length > 0) {
            leftPart = singleLine;
            rightPart = extraLines[0];
            extraLines = extraLines.slice(1);
        } else {
            // Bare word or phrase! Automatically enrich from Lexicon!
            leftPart = singleLine;
            rightPart = "";
        }
    }

    // Extract inline example from rightPart if separated by "//" or "| Ex:" or "|"
    var inlineExample = extraLines.join(" ").trim();
    if (rightPart) {
        var exSplit = rightPart.split(/\s*(?:\/\/|\|\s*(?:ex|e\.g\.|bsp)\s*:?|\|)\s*/i);
        if (exSplit.length > 1) {
            rightPart = exSplit[0].trim();
            if (!inlineExample) inlineExample = exSplit.slice(1).join(" ").trim();
        }
    }

    return buildParsedEntry(leftPart, rightPart, inlineExample, bidirectional, category, deck, prefLang, srParsed.schedule, opts, lexiconAnalyzer);
}

function buildParsedEntry(rawLeft, rawRight, rawExample, isBidir, category, deck, prefLang, schedule, opts, lexiconAnalyzer) {
    var left = String(rawLeft || "").replace(/^[-*•\d.)\s]+/, "").trim();
    if (!left) return null;

    var explicitLevel = "";
    var explicitPos = "";
    var explicitPhonetic = "";

    // Extract optional [A1..C2] badge from left or right
    var levelMatch = left.match(/\[(A1|A2|B1|B2|C1|C2)\]/i) || String(rawRight || "").match(/\[(A1|A2|B1|B2|C1|C2)\]/i);
    if (levelMatch) {
        explicitLevel = levelMatch[1].toUpperCase();
        left = left.replace(/\s*\[(A1|A2|B1|B2|C1|C2)\]\s*/gi, " ").trim();
        rawRight = String(rawRight || "").replace(/\s*\[(A1|A2|B1|B2|C1|C2)\]\s*/gi, " ").trim();
    }

    // Extract optional /phonetic/ from left
    var phonMatch = left.match(/\/([^/]{1,40})\//);
    if (phonMatch) {
        explicitPhonetic = "/" + phonMatch[1].trim() + "/";
        left = left.replace(phonMatch[0], " ").trim();
    }

    // Extract optional (noun/verb/adj/adv/phrase/n/v/adj.) from left
    var posMatch = left.match(/\((noun|verb|adj\.?|adv\.?|phrase|idiom|prep\.?|conj\.?|n\.|v\.)\)/i);
    if (posMatch) {
        explicitPos = posMatch[1].toLowerCase().replace(/\.$/, "");
        if (explicitPos === "n") explicitPos = "noun";
        if (explicitPos === "v") explicitPos = "verb";
        left = left.replace(posMatch[0], " ").trim();
    }

    left = left.replace(/\s+/g, " ").trim();

    var wordCount = left.split(/\s+/).length;
    var effectiveCategory = category;
    if (effectiveCategory === "auto" || !effectiveCategory) {
        effectiveCategory = (wordCount <= 4 && !/\?$/.test(left)) ? "vocabulary" : "knowledge";
    } else if (effectiveCategory === "vocab" || effectiveCategory === "vocabulary") {
        effectiveCategory = (wordCount <= 4 && !/\?$/.test(left)) ? "vocabulary" : "knowledge";
    }

    var basePayload = {
        category: effectiveCategory,
        deck: deck || "",
        language: prefLang,
        term: left,
        meaning: String(rawRight || "").trim(),
        example: String(rawExample || "").trim(),
        level: explicitLevel,
        pos: explicitPos,
        phonetic: explicitPhonetic,
        bidirectional: isBidir || (effectiveCategory === "vocabulary")
    };
    if (schedule) {
        basePayload.dueAt = schedule.dueAt;
        basePayload.dueDate = schedule.dueDate;
        basePayload.interval = schedule.interval;
        basePayload.ease = schedule.ease;
        basePayload.reps = schedule.reps;
        basePayload.state = schedule.state;
    }

    var primaryCard = normalizeCard(basePayload, 1, Date.now(), opts, lexiconAnalyzer);
    if (isBidir && rawRight) {
        var reversePayload = Object.assign({}, basePayload, {
            term: String(rawRight || "").trim(),
            front: String(rawRight || "").trim(),
            meaning: left,
            back: left,
            keepRawTerm: true
        });
        var reverseCard = normalizeCard(reversePayload, 2, Date.now(), opts, null);
        primaryCard._reverseCompanion = reverseCard;
    }
    return primaryCard;
}

function parseCivilDayLocalMs(dayKeyStr, hour) {
    if (typeof dayKeyStr !== "string") return NaN;
    var m = dayKeyStr.trim().match(/^(\d{4})-(\d{2})-(\d{2})$/);
    if (!m) return NaN;
    var y = parseInt(m[1], 10);
    var mo = parseInt(m[2], 10) - 1;
    var d = parseInt(m[3], 10);
    var h = Number.isFinite(Number(hour)) ? Number(hour) : 9;
    return new Date(y, mo, d, h, 0, 0, 0).getTime();
}

function todayKey(nowMs) {
    return civilDayKey(nowMs);
}

function addDaysKey(dayKeyStr, days, fallbackMs) {
    var delta = Math.round(Number(days) || 0);
    if (typeof dayKeyStr === "string") {
        var m = dayKeyStr.trim().match(/^(\d{4})-(\d{2})-(\d{2})$/);
        if (m) {
            var dt = new Date(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10) + delta, 12, 0, 0, 0);
            return civilDayKey(dt.getTime());
        }
    }
    var baseMs = Number.isFinite(Number(fallbackMs)) ? Number(fallbackMs) : Date.now();
    return civilDayKey(baseMs + delta * DAY_MS);
}

function parseQuickInput(rawText, defaultsOrDeck, langOrAnalyzer, categoryOpt, analyzerOpt) {
    var text = String(rawText || "").trim();
    if (!text) return [];

    var defaults = {};
    var lexiconAnalyzer = null;
    if (typeof defaultsOrDeck === "string") {
        defaults = {
            deck: defaultsOrDeck,
            language: typeof langOrAnalyzer === "string" ? langOrAnalyzer : "en",
            category: typeof categoryOpt === "string" ? categoryOpt : "auto"
        };
        lexiconAnalyzer = typeof analyzerOpt === "function" ? analyzerOpt : (typeof analyzeTerm === "function" ? analyzeTerm : null);
    } else {
        defaults = (defaultsOrDeck && typeof defaultsOrDeck === "object") ? Object.assign({}, defaultsOrDeck) : {};
        lexiconAnalyzer = typeof langOrAnalyzer === "function" ? langOrAnalyzer : (typeof analyzeTerm === "function" ? analyzeTerm : null);
    }

    var results = [];
    var rawLines = text.split(/\r?\n/);
    var inYaml = false;
    var inTemplateGuide = false;
    var skipExerciseSection = false;
    var activeDeck = String(defaults.deck || "").trim();

    for (var i = 0; i < rawLines.length; i++) {
        var rawLine = rawLines[i];
        var line = rawLine.trim();

        if (line === "---") {
            inYaml = !inYaml;
            if (inYaml) {
                skipExerciseSection = false;
                inTemplateGuide = false;
            }
            continue;
        }
        if (inYaml) {
            continue;
        }

        var unitHeaderMatch = line.match(/\[\[Unit[_\s]?(\d+)\]\]/i);
        if (unitHeaderMatch && (/Danh sách/i.test(line) || /^📝/.test(line) || /^#/.test(line))) {
            if (!activeDeck || /^Unit\s*\d+$/i.test(activeDeck)) {
                activeDeck = "English Vocabulary";
            }
            skipExerciseSection = false;
            inTemplateGuide = false;
            continue;
        }

        if (/^ℹ️\s*Hướng dẫn/i.test(line)) {
            inTemplateGuide = true;
            continue;
        }
        if (/^📥\s*Khu vực nhập/i.test(line)) {
            inTemplateGuide = false;
            continue;
        }
        if (inTemplateGuide) {
            continue;
        }

        var cleanHeading = line.replace(/^[#>*\s]+|\*+$/g, "").trim();
        if (/^(?:Exercise\s+\d+|Reading Comprehension|Part\s+[AB]\b)/i.test(cleanHeading)) {
            skipExerciseSection = true;
            continue;
        }
        if (skipExerciseSection) {
            continue;
        }

        if (!line || /^#+\s/.test(line) || /^\/\//.test(line) || /^[📝ℹ️📥]/.test(line) || /^Ví dụ cho câu mới\s*:/i.test(line)) {
            continue;
        }

        // Gather multi-line block if followed by standalone ? or ??
        var probeIdx = i + 1;
        var prefixLines = [line];
        while (probeIdx < rawLines.length
                && rawLines[probeIdx].trim().length > 0
                && rawLines[probeIdx].trim() !== "?"
                && rawLines[probeIdx].trim() !== "??"
                && !/\s(?:::|::|—|–|-|\||=)\s|\t/.test(line)) {
            // Check if a nearby line is ? or ??
            if (probeIdx + 1 < rawLines.length && (rawLines[probeIdx + 1].trim() === "?" || rawLines[probeIdx + 1].trim() === "??")) {
                prefixLines.push(rawLines[probeIdx].trim());
                probeIdx++;
                break;
            }
            break;
        }

        var nextLine = (probeIdx < rawLines.length) ? rawLines[probeIdx].trim() : "";
        var entryDefaults = activeDeck ? Object.assign({}, defaults, { deck: activeDeck }) : defaults;

        if (nextLine === "?" || nextLine === "??") {
            var blockLines = prefixLines.concat([nextLine]);
            i = probeIdx + 1;
            while (i < rawLines.length && rawLines[i].trim().length > 0) {
                blockLines.push(rawLines[i].trim());
                i++;
            }
            var mlCard = parseSingleQuickEntry(blockLines.join("\n"), entryDefaults, lexiconAnalyzer);
            if (mlCard && (mlCard.term || mlCard.clozeText)) {
                var mlComp = mlCard._reverseCompanion;
                delete mlCard._reverseCompanion;
                mlCard.id = "sr-import-" + (results.length + 1);
                results.push(mlCard);
                if (mlComp) {
                    mlComp.id = "sr-import-" + (results.length + 1);
                    results.push(mlComp);
                }
            }
            continue;
        }

        var parsed = parseSingleQuickEntry(line, entryDefaults, lexiconAnalyzer);
        if (parsed && (parsed.term || parsed.clozeText)) {
            var comp = parsed._reverseCompanion;
            delete parsed._reverseCompanion;
            parsed.id = "sr-import-" + (results.length + 1);
            results.push(parsed);
            if (comp) {
                comp.id = "sr-import-" + (results.length + 1);
                results.push(comp);
            }
        }
    }
    return results;
}

function parseBulkText(rawText, defaultsOrDeck, langOrAnalyzer, categoryOpt, analyzerOpt) {
    return parseQuickInput(rawText, defaultsOrDeck, langOrAnalyzer, categoryOpt, analyzerOpt);
}

function effectiveCardDueDate(card, nowMs, todayStr) {
    if (!card || typeof card !== "object") return todayStr || civilDayKey(nowMs);
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var today = (typeof todayStr === "string" && /^\d{4}-\d{2}-\d{2}$/.test(todayStr))
        ? todayStr
        : civilDayKey(now);
    var interval = Math.max(0, Number(card.interval) || 0);
    var lastRev = Number(card.lastReviewedAt) || 0;
    var dueAt = Number(card.dueAt);
    var dueDateStr = (typeof card.dueDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(card.dueDate.trim()))
        ? card.dueDate.trim()
        : (Number.isFinite(dueAt) ? civilDayKey(dueAt) : today);

    if (interval >= 1 && lastRev > 0 && lastRev <= now) {
        var lastRevDay = civilDayKey(lastRev);
        var minScheduledDay = addDaysKey(lastRevDay, Math.max(1, Math.round(interval)), lastRev);
        if (dueDateStr && dueDateStr > minScheduledDay) {
            return dueDateStr;
        }
        return minScheduledDay;
    }
    return dueDateStr || today;
}

function isCardDueOnDay(card, nowMs, todayStr) {
    if (!card || typeof card !== "object") return false;
    var reps = Number(card.reps) || 0;
    if (reps === 0 && card.state === "new") return false;
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var today = (typeof todayStr === "string" && /^\d{4}-\d{2}-\d{2}$/.test(todayStr))
        ? todayStr
        : civilDayKey(now);
    var interval = Math.max(0, Number(card.interval) || 0);
    var lastRev = Number(card.lastReviewedAt) || 0;
    var dueAt = Number(card.dueAt);
    var dueDateStr = (typeof card.dueDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(card.dueDate.trim()))
        ? card.dueDate.trim()
        : (Number.isFinite(dueAt) ? civilDayKey(dueAt) : "");

    if (interval > 0 && interval < 1) {
        return !Number.isFinite(dueAt) || dueAt <= now || Boolean(dueDateStr && dueDateStr <= today);
    }

    if (interval >= 1 && lastRev > 0 && lastRev <= now) {
        var lastRevDay = civilDayKey(lastRev);
        if (lastRevDay === today) return false;
        return effectiveCardDueDate(card, now, today) <= today;
    }

    if (dueDateStr) {
        return dueDateStr <= today;
    }
    return Number.isFinite(dueAt) && dueAt <= now;
}

function buildStudyQueue(cards, filters, statsToday, nowMs, rawOptions) {
    // Allow 3-argument call: buildStudyQueue(cards, filtersWithOptions, nowMs)
    if (typeof statsToday === "number" && nowMs === undefined) {
        nowMs = statsToday;
        rawOptions = filters && filters.options ? filters.options : undefined;
        statsToday = filters && filters.statsToday ? filters.statsToday : {};
    }
    var opts = normalizeOptions(rawOptions || (filters && filters.options));
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var f = (filters && typeof filters === "object") ? filters : {};
    var catFilter = String(f.category || "all").toLowerCase();
    if (catFilter === "vocab") catFilter = "vocabulary";
    var langFilter = String(f.language || "all").toLowerCase();
    var levelFilter = String(f.level || f.cefrLevel || "all").toUpperCase();
    var deckFilter = String(f.deck || "all");
    var leechesOnly = Boolean(f.leechesOnly);
    var query = String(f.searchQuery || "").trim().toLowerCase();
    var boostMode = String(f.boostMode || "").toLowerCase(); // "", "ahead", "hard", "cram"
    var aheadDays = Math.max(1, Number(f.aheadDays) || 3);
    var todayStr = civilDayKey(now);

    var source = Array.isArray(cards) ? cards : [];
    var filtered = [];
    for (var i = 0; i < source.length; i++) {
        var c = source[i];
        if (!c || typeof c !== "object") continue;
        if (c.suspended === true) continue;
        if (typeof c.buriedUntilDay === "string" && c.buriedUntilDay.length > 0 && c.buriedUntilDay >= todayStr) continue;
        var cCat = c.category === "vocab" ? "vocabulary" : c.category;
        if (catFilter !== "all" && cCat !== catFilter) continue;
        if (langFilter !== "all" && c.language !== langFilter) continue;
        if (levelFilter !== "ALL") {
            if (levelFilter === "UNLEVELED" && (c.level || c.cefrLevel)) continue;
            if (levelFilter !== "UNLEVELED" && String(c.level || c.cefrLevel || "").toUpperCase() !== levelFilter) continue;
        }
        if (deckFilter !== "all" && c.deck !== deckFilter) continue;
        if (leechesOnly && !c.isLeech && (Number(c.lapses) || 0) < opts.leechThreshold) continue;
        if (query) {
            var hay = (String(c.term || c.front || "") + " " + String(c.meaning || c.back || "") + " " + String(c.example || "") + " " + String(c.deck || "")).toLowerCase();
            if (hay.indexOf(query) < 0) continue;
        }
        filtered.push(c);
    }

    var newTodayDone = Math.max(0, Number(statsToday && statsToday.newStudied) || 0);
    var revTodayDone = Math.max(0, Number(statsToday && statsToday.reviewsDone) || 0);
    var remNew = boostMode ? 9999 : Math.max(0, opts.dailyNewLimit - newTodayDone);
    var remRev = boostMode ? 9999 : Math.max(0, opts.dailyReviewLimit - revTodayDone);

    var aheadCutoffStr = addDaysKey(todayStr, aheadDays, now);

    var allDueReviews = [];
    var allPendingLearning = [];
    var allDueNew = [];
    var aheadPool = [];

    for (var j = 0; j < filtered.length; j++) {
        var item = filtered[j];
        var isNew = (Number(item.reps) || 0) === 0 && item.state === "new";
        var itemInterval = Math.max(0, Number(item.interval) || 0);
        var itemDueMs = Number(item.dueAt);
        var isDue = isCardDueOnDay(item, now, todayStr);
        if (isNew) {
            allDueNew.push(item);
        } else if (isDue) {
            if (itemInterval > 0 && itemInterval < 1 && Number.isFinite(itemDueMs) && itemDueMs > now) {
                allPendingLearning.push(item);
            } else {
                allDueReviews.push(item);
            }
        } else {
            aheadPool.push(item);
        }
    }

    var sorter = function(a, b) {
        if (opts.prioritizeOrder === "level_asc") {
            var la = CEFR_ORDER[a.level || a.cefrLevel] || 99;
            var lb = CEFR_ORDER[b.level || b.cefrLevel] || 99;
            if (la !== lb) return la - lb;
        } else if (opts.prioritizeOrder === "hardest_first") {
            var ea = Number(a.ease) || 250;
            var eb = Number(b.ease) || 250;
            if (ea !== eb) return ea - eb;
        }
        return (Number(a.dueAt) || 0) - (Number(b.dueAt) || 0);
    };

    allDueReviews.sort(sorter);
    allDueNew.sort(sorter);
    allPendingLearning.sort(function(a, b) {
        return (Number(a.dueAt) || 0) - (Number(b.dueAt) || 0);
    });

    var dueReviews = allDueReviews.slice(0, remRev);
    var remLearningSlots = Math.max(0, remRev - dueReviews.length);
    var pendingLearning = allPendingLearning.slice(0, remLearningSlots);
    var dueNew = allDueNew.slice(0, remNew);
    aheadPool = aheadPool.concat(
        allDueReviews.slice(remRev),
        allPendingLearning.slice(remLearningSlots),
        allDueNew.slice(remNew)
    );

    var queue = [];
    if (opts.prioritizeOrder === "interleaved") {
        var rIdx = 0, nIdx = 0;
        while (rIdx < dueReviews.length || nIdx < dueNew.length) {
            if (rIdx < dueReviews.length) queue.push(dueReviews[rIdx++]);
            if (rIdx < dueReviews.length) queue.push(dueReviews[rIdx++]);
            if (nIdx < dueNew.length) queue.push(dueNew[nIdx++]);
        }
    } else if (opts.prioritizeOrder === "new_first") {
        queue = dueNew.concat(dueReviews);
    } else {
        queue = dueReviews.concat(dueNew);
    }
    if (pendingLearning.length > 0) {
        queue = queue.concat(pendingLearning);
    }

    if (boostMode === "hard") {
        var hardCards = filtered.filter(function(c) {
            return Boolean(c.isLeech) || (Number(c.lapses) || 0) > 0 || (Number(c.ease) || 250) < 230;
        });
        hardCards.sort(function(a, b) {
            var lapseDiff = (Number(b.lapses) || 0) - (Number(a.lapses) || 0);
            if (lapseDiff !== 0) return lapseDiff;
            return (Number(a.ease) || 250) - (Number(b.ease) || 250);
        });
        return hardCards.slice(0, 25);
    } else if (boostMode === "ahead") {
        var aheadCandidates = aheadPool.filter(function(c) {
            if (typeof c.dueDate === "string") return c.dueDate <= aheadCutoffStr;
            return (Number(c.dueAt) || 0) <= now + aheadDays * DAY_MS;
        });
        aheadCandidates.sort(sorter);
        return queue.concat(aheadCandidates).slice(0, 25);
    } else if (boostMode === "cram") {
        aheadPool.sort(sorter);
        return queue.concat(aheadPool).slice(0, 30);
    }

    return queue;
}

function buildYearHeatmap(historyByDay, yearArg, nowMs, goalCardsArg) {
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var nowDate = new Date(now);
    var todayStr = civilDayKey(now);
    var year = Number.isFinite(Number(yearArg)) && Number(yearArg) > 1970 ? Math.round(Number(yearArg)) : nowDate.getFullYear();
    var goalCards = Math.max(1, Math.round(Number(goalCardsArg) || 20));
    var hist = (historyByDay && typeof historyByDay === "object") ? historyByDay : {};

    var t1 = Math.max(3, Math.round(goalCards * 0.35));
    var t2 = Math.max(t1 + 2, Math.round(goalCards * 0.75));
    var t3 = Math.max(t2 + 2, Math.round(goalCards * 1.25));

    var startDate = new Date(year, 0, 1);
    var startDow = (startDate.getDay() + 6) % 7; // 0=Mon .. 6=Sun
    var cursor = new Date(year, 0, 1 - startDow);
    var endOfYear = new Date(year, 11, 31);

    var monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    var weeks = [];
    var currentMonth = -1;
    var maxReviewed = 1;
    var activeDays = 0;
    var totalReviewedYear = 0;

    while (cursor <= endOfYear) {
        var weekDays = [];
        var monthLabel = "";
        for (var d = 0; d < 7; d++) {
            var y = cursor.getFullYear();
            var m = cursor.getMonth();
            var day = cursor.getDate();
            var dateStr = y + "-" + String(m + 1).padStart(2, "0") + "-" + String(day).padStart(2, "0");
            var inYear = (y === year);
            var isFuture = dateStr > todayStr;
            var entry = inYear ? hist[dateStr] : null;
            var rev = (entry && typeof entry === "object") ? (Number(entry.reviewed) || 0) : 0;
            var pass = (entry && typeof entry === "object") ? (Number(entry.passed) || 0) : 0;
            var newS = (entry && typeof entry === "object") ? (Number(entry.newStudied) || 0) : 0;

            if (inYear && m !== currentMonth && day <= 7) {
                monthLabel = monthNames[m];
                currentMonth = m;
            }
            if (inYear && rev > 0) {
                activeDays++;
                totalReviewedYear += rev;
                if (rev > maxReviewed) maxReviewed = rev;
            }

            var lvl = 0;
            if (rev > 0) {
                if (rev <= t1) lvl = 1;
                else if (rev <= t2) lvl = 2;
                else if (rev <= t3) lvl = 3;
                else lvl = 4;
            }

            weekDays.push({
                dateStr: dateStr,
                reviewed: rev,
                passed: pass,
                newStudied: newS,
                inYear: inYear,
                isFuture: isFuture,
                isToday: dateStr === todayStr,
                level: lvl
            });
            cursor.setDate(cursor.getDate() + 1);
        }
        weeks.push({
            monthLabel: monthLabel,
            days: weekDays
        });
    }

    return {
        year: year,
        weeks: weeks,
        maxReviewed: maxReviewed,
        activeDays: activeDays,
        totalReviewedYear: totalReviewedYear
    };
}

function computeAnalytics(cards, historyByDay, nowMs, rawOptions) {
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var todayKeyStr = civilDayKey(now);
    var list = Array.isArray(cards) ? cards : [];
    var hist = (historyByDay && typeof historyByDay === "object") ? historyByDay : {};

    var counts = {
        total: list.length,
        due: 0,
        newCards: 0,
        learning: 0,
        young: 0,
        mature: 0,
        leeches: 0,
        vocab: 0,
        knowledge: 0,
        cloze: 0,
        suspendedCount: 0,
        buriedCount: 0
    };
    var levels = { "A1": 0, "A2": 0, "B1": 0, "B2": 0, "C1": 0, "C2": 0 };
    var masteredLevels = { "A1": 0, "A2": 0, "B1": 0, "B2": 0, "C1": 0, "C2": 0 };
    var languages = { "en": 0, "de": 0, "general": 0 };
    var deckMap = {};
    var dueCountsByDay = {};
    var easeSum = 0;

    for (var i = 0; i < list.length; i++) {
        var c = list[i];
        if (!c || typeof c !== "object") continue;
        var reps = Number(c.reps) || 0;
        var interval = Number(c.interval) || 0;
        var lapses = Number(c.lapses) || 0;
        var dueAt = Number(c.dueAt) || 0;
        var isSuspended = c.suspended === true;
        var isBuried = typeof c.buriedUntilDay === "string" && c.buriedUntilDay.length > 0 && c.buriedUntilDay >= todayKeyStr;
        if (isSuspended) counts.suspendedCount++;
        if (isBuried) counts.buriedCount++;
        var isNewCard = reps === 0 && c.state === "new";
        var isDueToday = !isSuspended && !isBuried && !isNewCard && isCardDueOnDay(c, now, todayKeyStr);

        easeSum += (Number(c.ease) || opts.baseEase);
        if (isDueToday) counts.due++;
        if (isNewCard) counts.newCards++;
        else if (interval < 1 || c.state === "learning" || c.state === "relearning") counts.learning++;
        else if (interval < 21) counts.young++;
        else counts.mature++;

        if (c.isLeech || lapses >= opts.leechThreshold) counts.leeches++;
        if (c.category === "vocab" || c.category === "vocabulary") counts.vocab++;
        else if (c.category === "cloze") counts.cloze++;
        else counts.knowledge++;

        var lvl = String(c.level || c.cefrLevel || "").toUpperCase();
        if (levels[lvl] !== undefined) {
            levels[lvl]++;
            if (reps >= 1 && interval >= 3) masteredLevels[lvl]++;
        }

        var lang = c.language === "de" ? "de" : (c.language === "en" ? "en" : "general");
        languages[lang] = (languages[lang] || 0) + 1;

        var dName = String(c.deck || "General");
        if (!deckMap[dName]) deckMap[dName] = { name: dName, total: 0, due: 0, newCount: 0 };
        deckMap[dName].total++;
        if (isDueToday) deckMap[dName].due++;
        if (reps === 0) deckMap[dName].newCount++;

        if (!isNewCard) {
            var dayKey = effectiveCardDueDate(c, now, todayKeyStr);
            dueCountsByDay[dayKey] = (dueCountsByDay[dayKey] || 0) + 1;
        }
    }

    var todayEntry = hist[todayKeyStr] || { reviewed: 0, passed: 0, newStudied: 0, reviewsDone: 0 };
    var totalReviewedAllTime = 0;
    var totalPassedAllTime = 0;
    var totalNewAllTime = 0;
    var activeDaysAllTime = 0;

    var nowObj = new Date(now);
    var dayOfWeek = (nowObj.getDay() + 6) % 7; // 0=Mon..6=Sun
    var mondayObj = new Date(nowObj.getFullYear(), nowObj.getMonth(), nowObj.getDate() - dayOfWeek);
    var mondayStr = civilDayKey(mondayObj.getTime());
    var monthPrefix = todayKeyStr.slice(0, 7);

    var weekReviewed = 0, weekPassed = 0, weekNew = 0, weekActiveDays = 0;
    var monthReviewed = 0, monthPassed = 0, monthNew = 0, monthActiveDays = 0;

    var dayKeys = Object.keys(hist);
    for (var k = 0; k < dayKeys.length; k++) {
        var dKey = dayKeys[k];
        var h = hist[dKey];
        if (h && typeof h === "object") {
            var rCount = Number(h.reviewed) || 0;
            var pCount = Number(h.passed) || 0;
            var nCount = Number(h.newStudied) || 0;
            totalReviewedAllTime += rCount;
            totalPassedAllTime += pCount;
            totalNewAllTime += nCount;
            if (rCount > 0) activeDaysAllTime++;

            if (dKey >= mondayStr && dKey <= todayKeyStr) {
                weekReviewed += rCount;
                weekPassed += pCount;
                weekNew += nCount;
                if (rCount > 0) weekActiveDays++;
            }
            if (dKey.slice(0, 7) === monthPrefix && dKey <= todayKeyStr) {
                monthReviewed += rCount;
                monthPassed += pCount;
                monthNew += nCount;
                if (rCount > 0) monthActiveDays++;
            }
        }
    }

    // Calculate consecutive day streak (DST-safe calendar day stepping)
    var streak = 0;
    var probeDate = new Date(now);
    probeDate.setHours(12, 0, 0, 0);
    if ((Number(todayEntry.reviewed) || 0) === 0) {
        probeDate.setDate(probeDate.getDate() - 1);
    }
    for (var s = 0; s < 3650; s++) {
        var key = civilDayKey(probeDate.getTime());
        var entry = hist[key];
        if (entry && (Number(entry.reviewed) || 0) > 0) {
            streak++;
            probeDate.setDate(probeDate.getDate() - 1);
        } else {
            break;
        }
    }

    // Study-Tracker Consistency Tracker (Mon-Sun strip, Goal Streak, 30d Hit Rate)
    var goalCards = opts.dailyGoalCards;
    var weekendsEnabled = opts.weekendsEnabled;
    var dayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    var weeklyDays = [];
    var weeklyMet = 0;
    var weeklyTarget = weekendsEnabled ? 7 : 5;

    for (var wd = 0; wd < 7; wd++) {
        var dDate = new Date(mondayObj.getFullYear(), mondayObj.getMonth(), mondayObj.getDate() + wd);
        var dStr = civilDayKey(dDate.getTime());
        var dEntry = hist[dStr];
        var dRev = (dEntry && typeof dEntry === "object") ? (Number(dEntry.reviewed) || 0) : 0;
        var dPass = (dEntry && typeof dEntry === "object") ? (Number(dEntry.passed) || 0) : 0;
        var isRestDay = !weekendsEnabled && (wd === 5 || wd === 6);
        var isFuture = dStr > todayKeyStr;
        var met = dRev >= goalCards;
        if (met && (!isRestDay || weekendsEnabled)) {
            weeklyMet++;
        }
        weeklyDays.push({
            label: dayLabels[wd],
            dateStr: dStr,
            reviewed: dRev,
            passed: dPass,
            met: met,
            active: dRev > 0,
            isFuture: isFuture,
            isRestDay: isRestDay,
            isToday: dStr === todayKeyStr
        });
    }

    // Goal streak & 30d hit rate
    var goalStreak = 0;
    var cursorGoal = new Date(nowObj.getFullYear(), nowObj.getMonth(), nowObj.getDate());
    if ((Number(todayEntry.reviewed) || 0) < goalCards) {
        cursorGoal.setDate(cursorGoal.getDate() - 1);
    }
    for (var gs = 0; gs < 365; gs++) {
        var gStr = civilDayKey(cursorGoal.getTime());
        var gDow = (cursorGoal.getDay() + 6) % 7;
        var gRest = !weekendsEnabled && (gDow === 5 || gDow === 6);
        var gRev = hist[gStr] ? (Number(hist[gStr].reviewed) || 0) : 0;
        if (gRev >= goalCards) {
            goalStreak++;
            cursorGoal.setDate(cursorGoal.getDate() - 1);
        } else if (gRest) {
            cursorGoal.setDate(cursorGoal.getDate() - 1);
        } else {
            break;
        }
    }

    var metDays30d = 0;
    var totalTargetDays30d = 0;
    var cursor30 = new Date(nowObj.getFullYear(), nowObj.getMonth(), nowObj.getDate());
    for (var d30 = 0; d30 < 30; d30++) {
        var s30 = civilDayKey(cursor30.getTime());
        var dow30 = (cursor30.getDay() + 6) % 7;
        var rest30 = !weekendsEnabled && (dow30 === 5 || dow30 === 6);
        var rev30 = hist[s30] ? (Number(hist[s30].reviewed) || 0) : 0;
        if (!rest30) {
            totalTargetDays30d++;
            if (rev30 >= goalCards) metDays30d++;
        } else if (rev30 >= goalCards) {
            totalTargetDays30d++;
            metDays30d++;
        }
        cursor30.setDate(cursor30.getDate() - 1);
    }
    var hitRate30d = totalTargetDays30d > 0 ? Math.round((metDays30d / totalTargetDays30d) * 100) : 0;

    var scopedStats = {
        today: {
            reviewed: Number(todayEntry.reviewed) || 0,
            passed: Number(todayEntry.passed) || 0,
            newStudied: Number(todayEntry.newStudied) || 0,
            retention: (Number(todayEntry.reviewed) || 0) > 0
                ? Math.round(((Number(todayEntry.passed) || 0) / (Number(todayEntry.reviewed) || 1)) * 100) : 100,
            activeDays: (Number(todayEntry.reviewed) || 0) > 0 ? 1 : 0
        },
        week: {
            reviewed: weekReviewed,
            passed: weekPassed,
            newStudied: weekNew,
            retention: weekReviewed > 0 ? Math.round((weekPassed / weekReviewed) * 100) : 100,
            activeDays: weekActiveDays
        },
        month: {
            reviewed: monthReviewed,
            passed: monthPassed,
            newStudied: monthNew,
            retention: monthReviewed > 0 ? Math.round((monthPassed / monthReviewed) * 100) : 100,
            activeDays: monthActiveDays
        },
        total: {
            reviewed: totalReviewedAllTime,
            passed: totalPassedAllTime,
            newStudied: totalNewAllTime,
            retention: totalReviewedAllTime > 0 ? Math.round((totalPassedAllTime / totalReviewedAllTime) * 100) : 100,
            activeDays: activeDaysAllTime
        }
    };

    var totalCardsSafe = Math.max(1, counts.total);
    var maturityTiers = {
        mature: {
            count: counts.mature,
            pct: counts.total > 0 ? Math.round((counts.mature / totalCardsSafe) * 100) : 0
        },
        young: {
            count: counts.young,
            pct: counts.total > 0 ? Math.round((counts.young / totalCardsSafe) * 100) : 0
        },
        learning: {
            count: counts.learning + counts.newCards,
            pct: counts.total > 0 ? Math.max(0, 100 - Math.round((counts.mature / totalCardsSafe) * 100) - Math.round((counts.young / totalCardsSafe) * 100)) : 0
        }
    };

    return {
        counts: counts,
        total: counts.total,
        dueToday: counts.due,
        newCount: counts.newCards,
        learningCount: counts.learning,
        youngCount: counts.young,
        matureCount: counts.mature,
        leechCount: counts.leeches,
        levels: levels,
        cefrCounts: levels,
        masteredLevels: masteredLevels,
        cefrMastered: masteredLevels,
        languages: languages,
        decks: Object.keys(deckMap).sort().map(function(name) { return deckMap[name]; }),
        dueCountsByDay: dueCountsByDay,
        averageEase: list.length > 0 ? Math.round(easeSum / list.length) : opts.baseEase,
        retentionRate: totalReviewedAllTime > 0 ? Math.round((totalPassedAllTime / totalReviewedAllTime) * 100) : 100,
        streakDays: streak,
        streak: streak,
        todayReviewed: Number(todayEntry.reviewed) || 0,
        todayNewStudied: Number(todayEntry.newStudied) || 0,
        todayReviewsDone: Number(todayEntry.reviewsDone) || 0,
        consistency: {
            goalCards: goalCards,
            weekendsEnabled: weekendsEnabled,
            weeklyDays: weeklyDays,
            weeklyMet: weeklyMet,
            weeklyTarget: Math.min(weeklyTarget, Math.max(weeklyMet, weeklyTarget)),
            goalStreak: goalStreak,
            hitRate30d: hitRate30d,
            metDays30d: metDays30d,
            totalTargetDays30d: totalTargetDays30d
        },
        scopedStats: scopedStats,
        maturityTiers: maturityTiers,
        heatmap: buildYearHeatmap(hist, nowObj.getFullYear(), now, goalCards)
    };
}

function starterCards(nowMs, rawOptions, lexiconAnalyzer) {
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);
    var seeds = [
        {
            id: "sr-seed-en-1",
            category: "vocab",
            deck: "English Vocabulary",
            language: "en",
            term: "ephemeral",
            pos: "adj",
            phonetic: "/ɪˈfem.ər.əl/",
            level: "C1",
            levelSource: "Cambridge EVP",
            meaning: "lasting for only a very short time; fleeting",
            example: "Short-term cramming creates ephemeral memories that fade within days.",
            collocations: ["ephemeral nature - bản chất phù du", "ephemeral fame - danh tiếng thoáng qua"],
            synonyms: ["transient", "fleeting", "short-lived"],
            notes: "Greek ephemeros — lasting only one day.",
            bidirectional: true,
            dueAt: now - 300000
        },
        {
            id: "sr-seed-de-1",
            category: "vocab",
            deck: "German Vocabulary",
            language: "de",
            term: "Zeitraum",
            article: "der",
            plural: "Zeiträume",
            pos: "noun",
            phonetic: "/ˈt͡saɪ̯tˌʁaʊ̯m/",
            level: "B1",
            levelSource: "Goethe-Zertifikat B1 / DWDS",
            meaning: "period of time, time span, interval",
            example: "Über einen längeren Zeitraum bleibt das Wissen im Gedächtnis.",
            synonyms: ["Zeitspanne", "Periode"],
            notes: "Compound: die Zeit (time) + der Raum (space).",
            bidirectional: true,
            dueAt: now - 240000
        },
        {
            id: "sr-seed-en-2",
            category: "vocab",
            deck: "English Vocabulary",
            language: "en",
            term: "ubiquitous",
            pos: "adj",
            phonetic: "/juːˈbɪk.wɪ.təs/",
            level: "C1",
            levelSource: "Cambridge EVP / Oxford 5000",
            meaning: "seeming to be everywhere or in several places at the same time",
            example: "Digital flashcards have become ubiquitous in modern language learning.",
            synonyms: ["omnipresent", "pervasive", "universal"],
            bidirectional: true,
            dueAt: now - 180000
        },
        {
            id: "sr-seed-de-2",
            category: "vocab",
            deck: "German Vocabulary",
            language: "de",
            term: "nachhaltig",
            article: "",
            plural: "",
            pos: "adj",
            phonetic: "/ˈnaːxˌhaltɪç/",
            level: "B2",
            levelSource: "DWDS / Telc B2",
            meaning: "sustainable, lasting, enduring in effect",
            example: "Spaced Repetition sorgt für einen nachhaltigen Lernerfolg.",
            synonyms: ["dauerhaft", "langfristig"],
            notes: "Noun form: die Nachhaltigkeit [B2].",
            bidirectional: true,
            dueAt: now - 120000
        },
        {
            id: "sr-seed-de-3",
            category: "vocab",
            deck: "German Vocabulary",
            language: "de",
            term: "gewährleisten",
            article: "",
            plural: "",
            pos: "verb",
            phonetic: "/ɡəˈvɛːɐ̯ˌlaɪ̯stn̩/",
            level: "C1",
            levelSource: "DWDS / TestDaF C1",
            meaning: "to guarantee, to ensure, to warrant",
            example: "Regelmäßige Intervalle gewährleisten eine hohe Behaltensquote.",
            synonyms: ["sicherstellen", "garantieren"],
            notes: "Inseparable verb: er gewährleistet, hat gewährleistet.",
            bidirectional: true,
            dueAt: now - 60000
        },
        {
            id: "sr-seed-en-3",
            category: "vocab",
            deck: "English Vocabulary",
            language: "en",
            term: "pragmatic",
            pos: "adj",
            phonetic: "/præɡˈmæt.ɪk/",
            level: "C1",
            levelSource: "Oxford 5000 / Cambridge EVP",
            meaning: "solving problems in a sensible, practical way rather than following fixed theories",
            example: "Automating card syntax is a pragmatic improvement over manual markup.",
            synonyms: ["practical", "realistic", "matter-of-fact"],
            bidirectional: true,
            dueAt: now - 30000
        },
        {
            id: "sr-seed-know-1",
            category: "knowledge",
            deck: "Cognitive Science & Learning",
            language: "general",
            term: "Why does the Spacing Effect outperform massed cramming?",
            meaning: "Allowing partial forgetting between retrieval attempts forces deeper synaptic reconsolidation, multiplying interval stability with each successful recall.",
            example: "Reviewing at expanding intervals (1d → 3d → 7d → 18d) builds durable long-term memory.",
            clozeText: "Allowing partial forgetting between retrieval attempts forces deeper {{c1::synaptic reconsolidation}}.",
            notes: "Ebbinghaus Forgetting Curve & Bjork's Desirable Difficulties.",
            bidirectional: false,
            dueAt: now - 20000
        },
        {
            id: "sr-seed-know-2",
            category: "cloze",
            deck: "Linux & Systems Architecture",
            language: "general",
            term: "Wayland frame callback lifecycle",
            meaning: "Offscreen or hidden surfaces suspend frame callbacks (0 FPS) so GPU/CPU resources stay idle until presented.",
            example: "In Wayland/Quickshell, hidden Dashboard tabs suspend animations and frame timers to maintain 0 FPS idle power.",
            clozeText: "In Wayland/Quickshell, hidden Dashboard tabs suspend animations and frame timers to maintain {{c1::0 FPS}} idle power.",
            bidirectional: false,
            dueAt: now - 10000
        }
    ];
    var baseCards = seeds.map(function(s, idx) {
        var norm = normalizeCard(s, idx + 1, now, opts, lexiconAnalyzer);
        var canon = _lookupEssentialCardById(norm.id);
        return canon ? applyEssential4000Canonical(norm, canon, lexiconAnalyzer) : norm;
    });
    return baseCards.concat(unitVocabularyCards(now, opts, lexiconAnalyzer));
}

function unitVocabularyCards(nowMs, rawOptions, lexiconAnalyzer) {
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);
    var cardsById = (typeof Essential4000 !== "undefined" && Essential4000 && Essential4000.CARDS_BY_ID)
        ? Essential4000.CARDS_BY_ID
        : null;
    if (!cardsById) return [];
    var unitIds = Object.keys(cardsById).filter(function(k) { return k.indexOf("sr-unit") === 0; });
    return unitIds.map(function(id, idx) {
        var canon = _lookupEssentialCardById(id);
        var seed = canon ? Object.assign({
            id: id,
            category: "vocabulary",
            deck: "English Vocabulary",
            language: "en",
            bidirectional: true,
            interval: 0,
            ease: 250,
            reps: 0,
            lapses: 0,
            state: "new"
        }, canon) : { id: id };
        var norm = normalizeCard(seed, 100 + idx + 1, now, opts, lexiconAnalyzer);
        return canon ? applyEssential4000Canonical(norm, canon, lexiconAnalyzer) : norm;
    });
}

function _trailingInt(str) {
    if (typeof str !== "string" || !str.length) return -1;
    var end = str.length;
    var pos = end;
    while (pos > 0) {
        var ch = str.charCodeAt(pos - 1);
        if (ch < 48 || ch > 57) break;
        pos--;
    }
    if (pos === end) return -1;
    var n = parseInt(str.slice(pos), 10);
    return Number.isFinite(n) ? n : -1;
}

function _isCanonicalCardFast(item, opts) {
    if (!item || typeof item !== "object" || Array.isArray(item)) return false;
    var id = item.id;
    if (typeof id !== "string" || !id) return false;
    if (!item.term && !item.clozeText) return false;
    var cat = item.category;
    if (cat !== "vocabulary" && cat !== "knowledge" && cat !== "cloze") return false;
    if (typeof item.language !== "string" || !item.language) return false;
    var deck = item.deck;
    if (typeof deck !== "string" || !deck) return false;
    if (cat === "vocabulary" && (deck === "Default" || /^Unit\s*\d+$/i.test(deck))) return false;
    if (typeof item.level !== "string" || typeof item.cefrLevel !== "string") return false;
    if (typeof item.pos !== "string" || typeof item.meaning !== "string" || typeof item.front !== "string") return false;
    if (typeof item.definitionEn !== "string") return false;
    if (typeof item.dueDate !== "string" || item.dueDate.length !== 10) return false;
    if (typeof item.dueAt !== "number" || !Number.isFinite(item.dueAt)) return false;
    if (typeof item.state !== "string" || !item.state) return false;
    if (typeof item.isLeech !== "boolean") return false;
    var expectedLeech = item.isLeech || (Number(item.lapses) || 0) >= opts.leechThreshold;
    if (item.isLeech !== expectedLeech) return false;
    return true;
}

function _withNeedsSave(out, flag) {
    try {
        Object.defineProperty(out, "needsSave", { value: Boolean(flag), enumerable: false, configurable: true });
    } catch (e) {
        out.needsSave = Boolean(flag);
    }
    return out;
}

function migrateStorage(rawPayload, nowMs, rawOptions, lexiconAnalyzer) {
    var now = Number.isFinite(Number(nowMs)) ? Number(nowMs) : Date.now();
    var opts = (rawOptions && rawOptions._normalized === true) ? rawOptions : normalizeOptions(rawOptions);

    if (!rawPayload || typeof rawPayload !== "object" || Array.isArray(rawPayload)) {
        return _withNeedsSave({
            schemaVersion: SCHEMA_VERSION,
            nextId: 200,
            cards: starterCards(now, opts, lexiconAnalyzer),
            historyByDay: {},
            retainedStorageFields: { lexiconRevision: CURRENT_LEXICON_REVISION }
        }, true);
    }

    var retained = (rawPayload.retainedStorageFields && typeof rawPayload.retainedStorageFields === "object" && !Array.isArray(rawPayload.retainedStorageFields))
        ? Object.assign({}, rawPayload.retainedStorageFields)
        : {};
    var knownKeys = ["schemaVersion", "nextId", "cards", "historyByDay", "retainedStorageFields"];
    var keys = Object.keys(rawPayload);
    var needsSave = Number(rawPayload.schemaVersion) !== SCHEMA_VERSION;
    for (var k = 0; k < keys.length; k++) {
        var key = keys[k];
        if (knownKeys.indexOf(key) < 0) {
            retained[key] = rawPayload[key];
        }
    }
    if (typeof retained.reviewMode === "string") {
        var normRM = normalizeStudyMode(retained.reviewMode);
        if (normRM !== retained.reviewMode) needsSave = true;
        retained.reviewMode = normRM;
    }
    if (typeof retained.studyMode === "string") {
        var normSM = normalizeStudyMode(retained.studyMode);
        if (normSM !== retained.studyMode) needsSave = true;
        retained.studyMode = normSM;
    }
    var prevLexRev = Number(retained.lexiconRevision || rawPayload.lexiconRevision) || 0;
    var prevSchema = Number(rawPayload.schemaVersion) || 0;
    if (prevSchema < SCHEMA_VERSION || prevLexRev < CURRENT_LEXICON_REVISION) {
        needsSave = true;
    }

    var rawCards = Array.isArray(rawPayload.cards) ? rawPayload.cards : [];
    var canFastPath = prevSchema >= SCHEMA_VERSION && prevLexRev >= CURRENT_LEXICON_REVISION;
    var cards = [];
    var seenIds = {};
    var maxNumericId = Math.max(1, Number(rawPayload.nextId) || 1);

    for (var i = 0; i < rawCards.length; i++) {
        var item = rawCards[i];
        if (!item || typeof item !== "object" || Array.isArray(item)) {
            needsSave = true;
            continue;
        }
        var norm;
        if (canFastPath && _isCanonicalCardFast(item, opts)) {
            norm = item;
            if (seenIds[norm.id]) {
                norm = Object.assign({}, norm, { id: norm.id + "-" + (i + 1) });
                needsSave = true;
            }
        } else {
            norm = normalizeCard(item, i + 1, now, opts, lexiconAnalyzer);
            needsSave = true;
            if (!norm.term && !norm.clozeText) continue;
            if (seenIds[norm.id]) {
                norm.id = norm.id + "-" + (i + 1);
            }
        }
        seenIds[norm.id] = true;
        var num = _trailingInt(norm.id);
        if (num >= maxNumericId) maxNumericId = num + 1;
        cards.push(norm);
    }

    var hasUserStarterDeck = cards.some(function(c) { return c && (c.id === "sr-seed-en-1" || /^sr-unit\d+/i.test(c.id)); }) || Boolean(rawPayload.includeUnitVocabulary);
    if (prevSchema < 4 && hasUserStarterDeck) {
        needsSave = true;
        var seenTerms = {};
        for (var st = 0; st < cards.length; st++) {
            var existingTerm = String(cards[st].term || "").trim().toLowerCase();
            if (existingTerm) seenTerms[existingTerm] = true;
        }
        var unitCards = unitVocabularyCards(now, opts, lexiconAnalyzer);
        for (var u = 0; u < unitCards.length; u++) {
            var uc = unitCards[u];
            var uTerm = String(uc.term || "").trim().toLowerCase();
            if (seenIds[uc.id] || (uTerm && seenTerms[uTerm])) continue;
            seenIds[uc.id] = true;
            if (uTerm) seenTerms[uTerm] = true;
            cards.push(uc);
        }
        for (var rc = 0; rc < cards.length; rc++) {
            var cardItem = cards[rc];
            if (cardItem && (/^sr-unit\d+/i.test(cardItem.id) || /^sr-seed-/i.test(cardItem.id)) && !(Number(cardItem.lastReviewedAt) > 0)) {
                cardItem.state = "new";
                cardItem.interval = 0;
                cardItem.ease = opts.baseEase;
                cardItem.reps = 0;
                cardItem.lapses = 0;
                cardItem.isLeech = false;
                cardItem.dueAt = now;
                cardItem.dueDate = civilDayKey(now);
                cardItem.lastReviewedAt = 0;
            }
        }
        if (maxNumericId < 200) maxNumericId = 200;
    }

    if (prevSchema < 5 || prevLexRev < CURRENT_LEXICON_REVISION) {
        needsSave = true;
        for (var ec = 0; ec < cards.length; ec++) {
            var eCard = cards[ec];
            if (!eCard) continue;
            var canonEntry = _lookupEssentialCardById(eCard.id);
            if (canonEntry) {
                applyEssential4000Canonical(eCard, canonEntry, lexiconAnalyzer);
            }
        }
    }
    if (Number(retained.lexiconRevision) !== CURRENT_LEXICON_REVISION) {
        retained.lexiconRevision = CURRENT_LEXICON_REVISION;
        needsSave = true;
    }

    var historyByDay = {};
    if (rawPayload.historyByDay && typeof rawPayload.historyByDay === "object" && !Array.isArray(rawPayload.historyByDay)) {
        var dayKeys = Object.keys(rawPayload.historyByDay);
        for (var d = 0; d < dayKeys.length; d++) {
            var dk = dayKeys[d];
            var entry = rawPayload.historyByDay[dk];
            if (entry && typeof entry === "object") {
                historyByDay[dk] = {
                    reviewed: Math.max(0, Math.round(Number(entry.reviewed) || 0)),
                    passed: Math.max(0, Math.round(Number(entry.passed) || 0)),
                    newStudied: Math.max(0, Math.round(Number(entry.newStudied) || 0)),
                    reviewsDone: Math.max(0, Math.round(Number(entry.reviewsDone) || 0))
                };
            } else {
                needsSave = true;
            }
        }
    }

    return _withNeedsSave({
        schemaVersion: SCHEMA_VERSION,
        nextId: maxNumericId,
        cards: cards,
        historyByDay: historyByDay,
        retainedStorageFields: retained
    }, needsSave);
}

function shuffleWithRng(arr, randomFn) {
    var rng = typeof randomFn === "function" ? randomFn : Math.random;
    var copy = Array.isArray(arr) ? arr.slice() : [];
    for (var i = copy.length - 1; i > 0; i--) {
        var j = Math.floor(rng() * (i + 1));
        if (j < 0) j = 0;
        if (j > i) j = i;
        var tmp = copy[i];
        copy[i] = copy[j];
        copy[j] = tmp;
    }
    return copy;
}

function selectNextStudyMode(studyQueue, allCards, stateObj, randomFn) {
    var queue = Array.isArray(studyQueue) ? studyQueue : [];
    var cards = Array.isArray(allCards) ? allCards : [];
    var prev = (stateObj && typeof stateObj === "object") ? stateObj : {};
    var prevBag = Array.isArray(prev.bag) ? prev.bag.slice() : [];
    var lastMode = String(prev.lastMode || "");

    if (prev.exhaustedActiveModes === true) {
        return {
            mode: FALLBACK_STUDY_MODE,
            state: { bag: [], lastMode: FALLBACK_STUDY_MODE, exhaustedActiveModes: true }
        };
    }

    var target = queue.length > 0 ? queue[0] : (cards.length > 0 ? cards[0] : null);
    if (!target) {
        return {
            mode: "matching",
            state: { bag: [], lastMode: "matching" }
        };
    }

    var validDefCards = 0;
    for (var i = 0; i < cards.length && validDefCards < 5; i++) {
        var c = cards[i];
        if (!c || typeof c !== "object") continue;
        var f = String(c.front || c.headword || c.term || "").trim();
        var d = String(c.definitionEn || c.back || c.meaning || "").trim();
        if (f.length > 0 && d.length > 0) validDefCards++;
    }

    var queueValidDefCards = 0;
    for (var qi = 0; qi < queue.length && queueValidDefCards < 5; qi++) {
        var qc = queue[qi];
        if (!qc || typeof qc !== "object") continue;
        var qf = String(qc.front || qc.headword || qc.term || "").trim();
        var qd = String(qc.definitionEn || qc.back || qc.meaning || "").trim();
        if (qf.length > 0 && qd.length > 0) queueValidDefCards++;
    }

    var targetDef = String(target.definitionEn || target.back || target.meaning || "").trim();
    var targetCloze = String(target.clozeText || target.example || "").trim();

    // When multiple cards are due/new on the same day, randomly combine the 3 active-recall modes:
    // Matching ("matching"), Multiple Choice ("mc"), and Cloze Reading ("cloze").
    // Matching renders a 5-word left column, so in Smart Mix only include Matching when at least 5 due/new
    // cards are in the queue (avoiding padding the left column with already-reviewed cards from yesterday),
    // or when neither Multiple Choice nor Cloze Reading is available.
    // Flashcard ("flashcard") is strictly the last resort when none of the 3 active modes can be used.
    var canMc = validDefCards >= 2 && targetDef.length > 0;
    var canCloze = targetCloze.length > 0;
    var canMatching = queueValidDefCards >= 5
        || (!canMc && !canCloze && ((queue.length > 1 && validDefCards >= 2) || validDefCards >= 5));

    var eligible = [];
    if (canMatching) eligible.push("matching");
    if (canMc) eligible.push("mc");
    if (canCloze) eligible.push("cloze");

    if (eligible.length === 0) {
        return {
            mode: FALLBACK_STUDY_MODE,
            state: { bag: [], lastMode: FALLBACK_STUDY_MODE }
        };
    }

    if (eligible.length === 1) {
        var single = eligible[0];
        return {
            mode: single,
            state: { bag: [], lastMode: single }
        };
    }

    var nextBag = prevBag.filter(function(m) { return eligible.indexOf(m) >= 0; });
    if (nextBag.length === 0) {
        nextBag = shuffleWithRng(eligible, randomFn);
        if (nextBag.length > 1 && nextBag[0] === lastMode) {
            var swapTmp = nextBag[0];
            nextBag[0] = nextBag[1];
            nextBag[1] = swapTmp;
        }
    }

    var chosen = nextBag.shift();
    return {
        mode: chosen,
        state: {
            bag: nextBag,
            lastMode: chosen
        }
    };
}

function buildMatchingRound(studyQueue, allCards, randomFn) {
    var queue = Array.isArray(studyQueue) ? studyQueue : [];
    var deckPool = Array.isArray(allCards) ? allCards : [];
    var rng = typeof randomFn === "function" ? randomFn : Math.random;

    var usedIds = Object.create(null);
    var usedFronts = Object.create(null);
    var usedDefs = Object.create(null);
    var usedCues = Object.create(null);
    var leftWords = [];

    var addWordCandidate = function(card, inQueueFlag) {
        if (!card || typeof card !== "object" || leftWords.length >= 5) return false;
        var cid = String(card.id || "");
        var front = String(card.front || card.headword || card.term || "").trim();
        var defEn = String(card.definitionEn || card.back || card.meaning || "").trim();
        if (!cid || !front || !defEn) return false;
        var fKey = front.toLowerCase();
        var dKey = defEn.toLowerCase();
        if (usedIds[cid] || usedFronts[fKey] || usedDefs[dKey]) return false;
        var cue = Prompts.visibleDefinitionKey(defEn, { front: front });
        if (usedCues[cue]) return false;
        usedIds[cid] = true;
        usedFronts[fKey] = true;
        usedDefs[dKey] = true;
        usedCues[cue] = true;
        leftWords.push({
            id: cid,
            front: front,
            headword: String(card.headword || card.term || front).trim(),
            gender: String(card.gender || card.article || "").trim(),
            phonetics: String(card.phonetics || card.phonetic || "").trim(),
            pos: String(card.pos || "").trim(),
            cefrLevel: String(card.cefrLevel || card.level || "").trim(),
            category: String(card.category || "vocabulary").trim(),
            language: String(card.language || "en").trim(),
            definitionEn: defEn,
            meaningVi: String(card.meaningVi || "").trim(),
            inQueue: Boolean(inQueueFlag),
            matched: false,
            mistakeCount: 0
        });
        return true;
    };

    for (var i = 0; i < queue.length && leftWords.length < 5; i++) {
        addWordCandidate(queue[i], true);
    }

    if (leftWords.length === 0) {
        return {
            leftWords: [],
            rightDefs: [],
            rightDefinitions: []
        };
    }

    var anchor = leftWords[0];
    var sameLangAndCat = null;
    var sameCat = null;
    var others = null;
    var ensurePartitioned = function() {
        if (sameLangAndCat !== null) return;
        sameLangAndCat = [];
        sameCat = [];
        others = [];
        for (var j = 0; j < deckPool.length; j++) {
            var cand = deckPool[j];
            if (!cand || typeof cand !== "object") continue;
            if (anchor && cand.category === anchor.category && cand.language === anchor.language) {
                sameLangAndCat.push(cand);
            } else if (anchor && cand.category === anchor.category) {
                sameCat.push(cand);
            } else {
                others.push(cand);
            }
        }
    };

    if (leftWords.length < 5 && deckPool.length > 0) {
        ensurePartitioned();
        var orderForPadding = function(group) {
            var unreviewed = [];
            var reviewed = [];
            for (var gi = 0; gi < group.length; gi++) {
                var gc = group[gi];
                if (!(Number(gc.lastReviewedAt) > 0) && (Number(gc.reps) || 0) === 0) {
                    unreviewed.push(gc);
                } else {
                    reviewed.push(gc);
                }
            }
            var shuffledRev = shuffleWithRng(reviewed, randomFn);
            shuffledRev.sort(function(a, b) {
                return (Number(a.lastReviewedAt) || 0) - (Number(b.lastReviewedAt) || 0);
            });
            return shuffleWithRng(unreviewed, randomFn).concat(shuffledRev);
        };

        var orderedPadCandidates = orderForPadding(sameLangAndCat)
            .concat(orderForPadding(sameCat))
            .concat(orderForPadding(others));

        for (var k = 0; k < orderedPadCandidates.length && leftWords.length < 5; k++) {
            addWordCandidate(orderedPadCandidates[k], false);
        }
    }

    var tryDistractorCandidate = function(dc) {
        if (!dc || typeof dc !== "object") return null;
        var dId = String(dc.id || "");
        var dFront = String(dc.front || dc.headword || dc.term || "").trim();
        var dDef = String(dc.definitionEn || dc.back || dc.meaning || "").trim();
        if (!dDef) return null;
        var dfKey = dFront.toLowerCase();
        var ddKey = dDef.toLowerCase();
        if ((dId && usedIds[dId]) || (dfKey && usedFronts[dfKey]) || usedDefs[ddKey]) return null;
        if (usedCues[Prompts.visibleDefinitionKey(dDef, { front: dFront })]) return null;
        return {
            defId: "distractor-" + (dId || "extra"),
            targetCardId: "",
            pairId: "",
            definitionEn: dDef,
            meaningVi: String(dc.meaningVi || "").trim(),
            front: dFront,
            isDistractor: true,
            matched: false
        };
    };

    var distractorDef = null;
    if (deckPool.length > 24 && sameLangAndCat === null) {
        for (var p1 = 0; p1 < 32 && !distractorDef; p1++) {
            var probeA = deckPool[Math.floor(rng() * deckPool.length)];
            if (probeA && anchor && probeA.category === anchor.category && probeA.language === anchor.language) {
                distractorDef = tryDistractorCandidate(probeA);
            }
        }
        for (var p2 = 0; p2 < 16 && !distractorDef; p2++) {
            var probeB = deckPool[Math.floor(rng() * deckPool.length)];
            distractorDef = tryDistractorCandidate(probeB);
        }
    }

    if (!distractorDef && deckPool.length > 0) {
        ensurePartitioned();
        var orderedDeckCandidates = shuffleWithRng(sameLangAndCat, randomFn)
            .concat(shuffleWithRng(sameCat, randomFn))
            .concat(shuffleWithRng(others, randomFn));
        for (var m = 0; m < orderedDeckCandidates.length && !distractorDef; m++) {
            distractorDef = tryDistractorCandidate(orderedDeckCandidates[m]);
        }
    }

    if (!distractorDef && typeof starterCards === "function") {
        var fallbackPool = shuffleWithRng(starterCards(Date.now(), defaultOptions(), null), randomFn);
        for (var fm = 0; fm < fallbackPool.length && !distractorDef; fm++) {
            distractorDef = tryDistractorCandidate(fallbackPool[fm]);
        }
    }

    if (!distractorDef) {
        distractorDef = {
            defId: "distractor-fallback",
            targetCardId: "",
            pairId: "",
            definitionEn: "a supplementary hypothesis introduced only to prevent falsification of a theory",
            meaningVi: "giả thuyết phụ bổ sung chỉ nhằm tránh việc lý thuyết bị bác bỏ",
            front: "ad hoc hypothesis",
            isDistractor: true,
            matched: false
        };
    }

    var matchingDefs = leftWords.map(function(w) {
        return {
            defId: "def-" + w.id,
            targetCardId: w.id,
            pairId: w.id,
            definitionEn: w.definitionEn,
            meaningVi: w.meaningVi,
            front: w.front,
            isDistractor: false,
            matched: false
        };
    });

    var rightDefs = shuffleWithRng(matchingDefs.concat([distractorDef]), randomFn);
    return {
        leftWords: leftWords,
        rightDefs: rightDefs,
        rightDefinitions: rightDefs
    };
}

function _escapeCsvCell(val) {
    var s = String(val === undefined || val === null ? "" : val);
    if (/[",\r\n]/.test(s))
        return '"' + s.replace(/"/g, '""') + '"';
    return s;
}

function _sanitizeTsvCell(val) {
    return String(val === undefined || val === null ? "" : val).replace(/[\t\r\n]+/g, " ").trim();
}

function exportCardsTabular(cards, format) {
    var list = Array.isArray(cards) ? cards : [];
    var fmt = String(format || "csv").trim().toLowerCase();
    if (fmt === "tsv" || fmt === "anki") {
        var tsvRows = [];
        for (var i = 0; i < list.length; i++) {
            var c = list[i];
            if (!c || typeof c !== "object") continue;
            var front = _sanitizeTsvCell(c.front || c.term || c.clozeText || "");
            var defEn = _sanitizeTsvCell(c.definitionEn || c.meaning || c.back || "");
            var meaningVi = _sanitizeTsvCell(c.meaningVi || "");
            var example = _sanitizeTsvCell(c.example || "");
            var cloze = _sanitizeTsvCell(c.clozeText || "");
            var backParts = [];
            if (defEn) backParts.push(defEn);
            if (meaningVi && meaningVi !== defEn) backParts.push(meaningVi);
            if (example) backParts.push("Ex: " + example);
            if (cloze && cloze !== front) backParts.push("Cloze: " + cloze);
            var back = backParts.join(" — ");
            var tags = [];
            if (c.cefrLevel || c.level) tags.push(String(c.cefrLevel || c.level).toUpperCase());
            if (c.deck) tags.push(String(c.deck).trim().replace(/\s+/g, "_"));
            if (Array.isArray(c.tags)) {
                for (var t = 0; t < c.tags.length; t++) {
                    var tg = String(c.tags[t] || "").trim().replace(/\s+/g, "_");
                    if (tg && tags.indexOf(tg) < 0) tags.push(tg);
                }
            }
            tsvRows.push([front, back, _sanitizeTsvCell(tags.join(" "))].join("\t"));
        }
        return tsvRows.join("\n");
    }

    var header = ["term", "meaning", "meaningVi", "example", "clozeText", "cefrLevel", "deck", "state", "interval", "ease", "reps", "lapses", "suspended"];
    var lines = [header.join(",")];
    for (var j = 0; j < list.length; j++) {
        var item = list[j];
        if (!item || typeof item !== "object") continue;
        lines.push([
            _escapeCsvCell(item.term || item.front || ""),
            _escapeCsvCell(item.meaning || item.definitionEn || item.back || ""),
            _escapeCsvCell(item.meaningVi || ""),
            _escapeCsvCell(item.example || ""),
            _escapeCsvCell(item.clozeText || ""),
            _escapeCsvCell(item.cefrLevel || item.level || ""),
            _escapeCsvCell(item.deck || ""),
            _escapeCsvCell(item.state || "new"),
            _escapeCsvCell(Number(item.interval) || 0),
            _escapeCsvCell(Number(item.ease) || 250),
            _escapeCsvCell(Number(item.reps) || 0),
            _escapeCsvCell(Number(item.lapses) || 0),
            _escapeCsvCell(Boolean(item.suspended))
        ].join(","));
    }
    return lines.join("\n");
}


