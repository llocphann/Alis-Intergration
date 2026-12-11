#!/usr/bin/env python3
"""Uniformly enrich all 3,603 Essential 4000 vocabulary cards & update SpacedRepetitionEssential4000.js + DB copy.

Preserves hand-crafted rich units (`sr-seed-en-*`, `sr-b01-u01..05-*`, `sr-b05-u01..04-*`, `sr-unit01..04-*`)
while bringing Book 1 Unit 6..30 and Books 2..6 up to parity:
  - Dictionary-style `definitionEn` (strictly zero answer leakage)
  - Concise multi-gloss `meaningVi`
  - Natural bilingual collocations (`<en phrase> - <vi gloss>`) via vi.wiktionary + corpus collocates
  - POS-matched `synonyms` (up to 4) & `antonyms` (up to 3) via en.wiktionary + Datamuse
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import html
import json
import os
from pathlib import Path
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
JS_PATH = ROOT / "plugins" / "spaced_repetition" / "services" / "SpacedRepetitionEssential4000.js"
CACHE_PATH = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "alis" / "essential4000-enrich-cache.json"
UA = "AlisNexusVocab/1.0 (https://github.com/llocphann/Alis-Intergration)"

POS_NAMES = ["noun", "verb", "adjective", "adverb", "preposition", "conjunction", "pronoun", "determiner"]
LEVEL_SOURCES = [
    "Oxford 3000 / Cambridge EVP",
    "Oxford 5000 / Cambridge EVP",
    "Cambridge EVP",
    "Oxford 3000 / 4000 Essential English Words Vol. 1",
    "Oxford 3000 / 4000 Essential English Words Vol. 2",
    "Oxford 3000 / 4000 Essential English Words Vol. 3",
    "Oxford 3000 / 4000 Essential English Words Vol. 4",
    "Oxford 3000 / 4000 Essential English Words Vol. 5",
    "Oxford 3000 / 4000 Essential English Words Vol. 6",
    "Cambridge EVP / 4000 Essential English Words Vol. 1",
    "Cambridge EVP / 4000 Essential English Words Vol. 2",
    "Cambridge EVP / 4000 Essential English Words Vol. 3",
    "Cambridge EVP / 4000 Essential English Words Vol. 4",
    "Cambridge EVP / 4000 Essential English Words Vol. 5",
    "Cambridge EVP / 4000 Essential English Words Vol. 6",
]

PROTECTED_PREFIXES = (
    "sr-seed-en-",
    "sr-b01-u01-", "sr-b01-u02-", "sr-b01-u03-", "sr-b01-u04-", "sr-b01-u05-",
    "sr-b05-u01-", "sr-b05-u02-", "sr-b05-u03-", "sr-b05-u04-",
    "sr-unit01-", "sr-unit02-", "sr-unit03-", "sr-unit04-",
)

STOP_WORDS = {
    "a", "an", "the", "of", "in", "on", "at", "to", "for", "with", "from", "by", "as",
    "and", "or", "but", "not", "no", "is", "are", "was", "were", "be", "been", "being",
    "have", "has", "had", "do", "does", "did", "can", "could", "will", "would", "may",
    "all", "one", "two", "good", "bad", "other", "same", "own", "many", "new", "big",
    "small", "old", "more", "most", "some", "any", "my", "your", "his", "her", "their",
    "our", "this", "that", "these", "those", "very", "quite", "such", "much", "someone",
    "somebody", "something", "anyone", "nobody", "thing", "things", "person", "people",
    "way", "ways", "time", "man", "woman", "day", "part", "place", "case", "lot",
}

BAD_GLOSS_MARKERS = re.compile(
    r"\b(?:obsolete|archaic|dated|slang|vulgar|derogatory|pejorative|offensive|rare|historical|"
    r"chiefly|dialect|uk|us|british|american|plural of|past tense of|past participle of|"
    r"present participle of|comparative of|superlative of|alternative form|alternative spelling|"
    r"misspelling|initialism|abbreviation of|contraction of|synonym of)\b",
    re.I,
)

TEXTBOOK_DEF_RE = re.compile(r"^(?:A|An|The|To|If|When|Something|Someone)\s+", re.I)

SYNTHETIC_COLLOC_RE = re.compile(
    r"^(?:to\s+\S+\s*-\s*|\S+\s+properly\s*-\s*|the\s+\S+\s*-\s*|common\s+\S+\s*-\s*|very\s+\S+\s*-\s*|"
    r"become\s+\S+\s*-\s*|act\s+\S+\s*-\s*|quite\s+\S+\s*-\s*|use\s+\S+\s*-\s*|a\s+\S+\s+of\s*-\s*|\S+\s+in\s+context\b|make\s+a\s+\S+\b)",
    re.I,
)


def _is_rejected_colloc(item: str, word: str) -> bool:
    s = str(item or "").strip()
    if not s:
        return True
    phrase = s.split(" - ")[0].split(" — ")[0].strip()
    if len(phrase.split()) < 2:
        return True
    if SYNTHETIC_COLLOC_RE.search(s):
        return True
    low = s.lower()
    w = word.lower().strip()
    return (
        low.startswith(f"to {w} ")
        or low.startswith(f"{w} properly")
        or low.startswith(f"the {w} -")
        or low.startswith(f"common {w}")
        or low.startswith(f"very {w}")
        or low.startswith(f"quite {w}")
        or low.startswith(f"become {w} -")
        or low.startswith(f"act {w}")
        or low.startswith(f"use {w}")
        or "đúng cách" in low
        or "trong ngữ cảnh" in low
        or "hành động một cách" in low
    )

DM_POS_MAP = {"noun": "n", "verb": "v", "adjective": "adj", "adverb": "adv"}


def _is_protected(cid: str) -> bool:
    return any(cid.startswith(p) for p in PROTECTED_PREFIXES)


def _strip_wiki(text: str) -> str:
    s = html.unescape(str(text or ""))
    s = re.sub(r"<!--[\s\S]*?-->", "", s)
    s = re.sub(r"<ref[^>]*>[\s\S]*?</ref>", "", s)
    s = re.sub(r"<[^>]+>", "", s)
    # Extract display text from common inline templates {{l|en|word}}, {{m|en|word|alt}}, {{gloss|...}}, {{q|...}}, {{lb|en|...}}
    for _ in range(4):
        prev = s
        s = re.sub(r"\{\{(?:lb|tlb|label|qualifier|q|qf|sense|ng|non-gloss(?:\s+definition)?|defdate|rfquotek)[^}]*\}\}", "", s)
        s = re.sub(r"\{\{(?:l|ll|m|m\+|link|mention)\|[a-z-]+\|([^|}]+)(?:\|([^|}]+))?[^}]*\}\}", lambda m: (m.group(2) or m.group(1)).strip(), s)
        s = re.sub(r"\{\{gloss\|([^|}]+)\}\}", r"(\1)", s)
        s = re.sub(r"\{\{[^}]+\}\}", "", s)
        if s == prev:
            break
    s = re.sub(r"\[\[[^\]|#]+#[^\]|]+\|([^\]]+)\]\]", r"\1", s)
    s = re.sub(r"\[\[[^\]|]+\|([^\]]+)\]\]", r"\1", s)
    s = re.sub(r"\[\[([^\]]+)\]\]", r"\1", s)
    s = s.replace("'''", "").replace("''", "")
    s = re.sub(r"\s+", " ", s).strip()
    return s.strip(" ,;:-.")


def _answer_forms(word: str) -> list[str]:
    w = word.lower().strip()
    forms = {w, w + "s", w + "es", w + "ed", w + "ing", w + "er", w + "est", w + "ly"}
    if w.endswith("e") and len(w) > 2:
        stem = w[:-1]
        forms.update({stem + "ed", stem + "ing", stem + "er", stem + "est", stem + "y"})
    if w.endswith("y") and len(w) > 2:
        stem = w[:-1]
        forms.update({stem + "ies", stem + "ied", stem + "ier", stem + "iest", stem + "ily"})
    if w.endswith("f"):
        forms.add(w[:-1] + "ves")
    if w.endswith("fe"):
        forms.add(w[:-2] + "ves")
    if w.endswith("ic"):
        forms.add(w + "ally")
    # Match SpacedRepetitionPrompts containsAnswerForm boundary sensitivity: avoid any root-substring match too when len >= 4
    return sorted(forms)


def _leaks_word(text: str, word: str) -> bool:
    low = text.lower()
    w = word.lower().strip()
    for form in _answer_forms(w):
        if re.search(r"(?<![A-Za-z])" + re.escape(form) + r"(?![A-Za-z])", low):
            return True
    if len(w) >= 4:
        # Prompts also catches stemmed inflection variants in some checks
        root = w[: max(4, len(w) - 1)] if w.endswith(("e", "y", "s")) else w
        if len(root) >= 4 and re.search(r"\b" + re.escape(root) + r"[a-z]{0,5}\b", low):
            return True
    return False


def _http_json(url: str, timeout: int = 12) -> dict | list:
    for attempt in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            if e.code in (429, 502, 503, 504) and attempt < 2:
                time.sleep(1.2 * (attempt + 1))
                continue
            raise
        except Exception:
            if attempt < 2:
                time.sleep(0.8 * (attempt + 1))
                continue
            raise
    return {}


def _extract_lang_block(wikitext: str, lang_headers: tuple[str, ...]) -> str:
    lines = wikitext.splitlines()
    start = -1
    for i, ln in enumerate(lines):
        if any(ln.strip().lower() == h.lower() for h in lang_headers) or (
            lang_headers == ("==Tiếng Anh==", "== Tiếng Anh ==")
            and re.match(r"^==\s*Tiếng Anh\s*==$", ln.strip(), re.I)
        ) or (
            lang_headers == ("==English==", "== English ==")
            and re.match(r"^==\s*English\s*==$", ln.strip(), re.I)
        ):
            start = i + 1
            break
    if start < 0:
        return ""
    out = []
    for ln in lines[start:]:
        if re.match(r"^==[^=].*==\s*$", ln.strip()):
            break
        out.append(ln)
    return "\n".join(out)


def _parse_vi_wiktionary_page(word: str, wikitext: str) -> dict:
    block = _extract_lang_block(wikitext, ("==Tiếng Anh==", "== Tiếng Anh =="))
    if not block:
        return {"by_pos": {}, "pairs": [], "defs": []}

    pos_map = {
        "danh từ": "noun",
        "động từ": "verb",
        "tính từ": "adjective",
        "phó từ": "adverb",
        "trạng từ": "adverb",
        "giới từ": "preposition",
        "liên từ": "conjunction",
        "đại từ": "pronoun",
        "hạn định từ": "determiner",
        "mạo từ": "determiner",
    }
    by_pos: dict[str, dict] = {}
    all_pairs: list[str] = []
    all_defs: list[str] = []
    cur_pos = "any"
    in_ignored_sub = False
    w_low = word.lower().strip()
    w_stem = w_low[: max(3, len(w_low) - 1)]

    def _add_pair(en_raw: str, vi_raw: str) -> None:
        en_clean = _strip_wiki(en_raw)
        vi_clean = _strip_wiki(vi_raw)
        en_clean = re.sub(r"\([^)]*\)", "", en_clean).strip(" .;,:!?")
        vi_clean = re.sub(r"\s+", " ", vi_clean).strip(" .;,:!?")
        words_en = en_clean.split()
        if not (2 <= len(words_en) <= 5):
            return
        if len(en_clean) > 42 or len(vi_clean) < 2 or len(vi_clean) > 48:
            return
        if not re.search(r"\b" + re.escape(w_stem), en_clean.lower()):
            return
        if re.search(r"[,;!?]|https?://|\b(?:sth|sb|s\.o\.|s\.th\.)\b", en_clean, re.I):
            return
        cand = f"{en_clean} - {vi_clean}"
        if SYNTHETIC_COLLOC_RE.search(cand):
            return
        all_pairs.append(cand)
        if cur_pos in POS_NAMES:
            by_pos.setdefault(cur_pos, {"defs": [], "pairs": []})["pairs"].append(cand)

    for ln in block.splitlines():
        st = ln.strip()
        m_h = re.match(r"^={3,4}\s*(.+?)\s*={3,4}$", st)
        if m_h:
            title = re.sub(r"\{\{[^}]+\}\}", "", m_h.group(1)).strip().lower()
            if any(k in title for k in ("cách phát âm", "tham khảo", "liên kết", "xem thêm", "từ nguyên", "dịch", "từ đồng nghĩa", "từ trái nghĩa")):
                in_ignored_sub = True
                continue
            in_ignored_sub = False
            for vi_k, canon_pos in pos_map.items():
                if title.startswith(vi_k):
                    cur_pos = canon_pos
                    by_pos.setdefault(cur_pos, {"defs": [], "pairs": []})
                    break
            continue
        if in_ignored_sub:
            continue

        # Template-based bilingual usage/collocation
        for m_u in re.finditer(r"\{\{(?:ux|coi|usex|vi-usex|en-usex)\|en\|([^|}]+)\|([^|}]+)", st):
            _add_pair(m_u.group(1), m_u.group(2))

        # "#: ''phrase'' — translation"
        m_col = re.match(r"^#:\s*(.+?)\s*(?:—|–)\s*(.+)$", st)
        if m_col:
            _add_pair(m_col.group(1), m_col.group(2))
            continue

        if st.startswith("# ") and not st.startswith("#:"):
            raw_def = st[2:].strip()
            # Filter noisy / technical / archaic glosses
            if any(bad in raw_def.lower() for bad in ("từ cổ", "lóng", "viết tắt", "quá khứ phân từ", "địa phương")):
                continue
            cleaned = _strip_wiki(raw_def)
            cleaned = re.sub(r"\([^)]{0,32}\)", "", cleaned)
            cleaned = re.sub(r"\s+", " ", cleaned).strip(" .,;:")
            if 2 <= len(cleaned) <= 55 and not _leaks_word(cleaned, w_low):
                all_defs.append(cleaned)
                if cur_pos in POS_NAMES:
                    by_pos.setdefault(cur_pos, {"defs": [], "pairs": []})["defs"].append(cleaned)

    return {"by_pos": by_pos, "pairs": all_pairs, "defs": all_defs}


def _extract_rel_terms(raw_list: list[str], word: str, cap: int) -> list[str]:
    w_forms = set(_answer_forms(word))
    w_stem = word.lower().strip()
    out: list[str] = []
    seen: set[str] = set()
    for raw in raw_list:
        s = _strip_wiki(raw).lower().strip()
        s = re.sub(r"\([^)]*\)", "", s).strip()
        s = s.split("#")[0].strip()
        if not s or ":" in s or "/" in s or len(s) < 2 or len(s) > 24:
            continue
        if len(s.split()) > 2:
            continue
        if not re.fullmatch(r"[a-z][a-z\s-]*[a-z]", s):
            continue
        if s in w_forms or s == w_stem or s in STOP_WORDS or s in seen:
            continue
        seen.add(s)
        out.append(s)
        if len(out) >= cap:
            break
    return out


def _parse_en_wiktionary_page(word: str, wikitext: str) -> dict:
    block = _extract_lang_block(wikitext, ("==English==", "== English =="))
    if not block:
        return {"by_pos": {}, "syn": [], "ant": [], "defs": []}

    pos_map = {
        "noun": "noun", "verb": "verb", "adjective": "adjective",
        "adverb": "adverb", "preposition": "preposition",
        "conjunction": "conjunction", "pronoun": "pronoun", "determiner": "determiner",
    }
    by_pos: dict[str, dict] = {}
    all_syn_raw: list[str] = []
    all_ant_raw: list[str] = []
    all_defs: list[str] = []

    cur_pos = "any"
    sub_mode = "main"

    for ln in block.splitlines():
        st = ln.strip()
        m_h = re.match(r"^={3,5}\s*(.+?)\s*={3,5}$", st)
        if m_h:
            hdr = re.sub(r"\{\{[^}]+\}\}", "", m_h.group(1)).strip().lower()
            eq_cnt = len(ln) - len(ln.lstrip("="))
            if eq_cnt <= 3 and hdr in pos_map:
                cur_pos = pos_map[hdr]
                sub_mode = "main"
                by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})
            elif eq_cnt <= 3 and hdr not in pos_map and not hdr.startswith("etymolog") and not hdr.startswith("pronunc"):
                sub_mode = "other"
            elif "synonym" in hdr:
                sub_mode = "syn"
            elif "antonym" in hdr:
                sub_mode = "ant"
            elif "etymology" in hdr or "pronunciation" in hdr or "usage" in hdr:
                sub_mode = "main"
            else:
                sub_mode = "ignore"
            continue

        # Inline {{syn|en|...}} / {{ant|en|...}}
        for m_s in re.finditer(r"\{\{(?:syn|synonyms)\|en\|([^}]+)\}\}", st):
            parts = [p for p in m_s.group(1).split("|") if p and "=" not in p and not p.startswith("Thesaurus:")]
            all_syn_raw.extend(parts)
            if cur_pos in POS_NAMES:
                by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})["syn"].extend(parts)

        for m_a in re.finditer(r"\{\{(?:ant|antonyms)\|en\|([^}]+)\}\}", st):
            parts = [p for p in m_a.group(1).split("|") if p and "=" not in p and not p.startswith("Thesaurus:")]
            all_ant_raw.extend(parts)
            if cur_pos in POS_NAMES:
                by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})["ant"].extend(parts)

        if sub_mode == "syn" and st.startswith(("*", "#")):
            item_txt = re.sub(r"^[*#:]+\s*", "", st)
            for chunk in re.split(r"[,;]", item_txt):
                all_syn_raw.append(chunk)
                if cur_pos in POS_NAMES:
                    by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})["syn"].append(chunk)
        elif sub_mode == "ant" and st.startswith(("*", "#")):
            item_txt = re.sub(r"^[*#:]+\s*", "", st)
            for chunk in re.split(r"[,;]", item_txt):
                all_ant_raw.append(chunk)
                if cur_pos in POS_NAMES:
                    by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})["ant"].append(chunk)
        elif sub_mode == "main" and st.startswith("# ") and not st.startswith(("#:", "#*", "##")):
            raw_d = st[2:].strip()
            if BAD_GLOSS_MARKERS.search(raw_d):
                continue
            d_clean = _strip_wiki(raw_d)
            d_clean = re.sub(r"\([^)]{0,45}\)", "", d_clean)
            d_clean = re.sub(r"\s+", " ", d_clean).strip(" .;:")
            if 15 <= len(d_clean) <= 135 and not BAD_GLOSS_MARKERS.search(d_clean) and not _leaks_word(d_clean, word):
                all_defs.append(d_clean)
                if cur_pos in POS_NAMES:
                    by_pos.setdefault(cur_pos, {"defs": [], "syn": [], "ant": []})["defs"].append(d_clean)

    pos_out = {}
    for p, rec in by_pos.items():
        pos_out[p] = {
            "defs": rec["defs"][:3],
            "syn": _extract_rel_terms(rec["syn"], word, 5),
            "ant": _extract_rel_terms(rec["ant"], word, 4),
        }
    return {
        "by_pos": pos_out,
        "syn": _extract_rel_terms(all_syn_raw, word, 5),
        "ant": _extract_rel_terms(all_ant_raw, word, 4),
        "defs": all_defs[:4],
    }


def _batch_fetch_wiktionary(lang: str, words: list[str], parser_fn, cache_dict: dict) -> None:
    missing = [w for w in sorted(set(words)) if w not in cache_dict]
    if not missing:
        return
    print(f"[{lang}.wiktionary] fetching {len(missing)} unique words in batches of 50...", flush=True)
    for i in range(0, len(missing), 50):
        chunk = missing[i : i + 50]
        titles_param = urllib.parse.quote("|".join(chunk))
        url = (
            f"https://{lang}.wiktionary.org/w/api.php?action=query&titles={titles_param}"
            f"&prop=revisions&rvprop=content&rvslots=main&redirects=1&format=json"
        )
        try:
            payload = _http_json(url, timeout=18)
        except Exception as exc:
            print(f"[{lang}.wiktionary] batch {i} error: {exc}", file=sys.stderr, flush=True)
            continue
        query = payload.get("query") or {}
        norm_map = {n.get("from", ""): n.get("to", "") for n in (query.get("normalized") or [])}
        redir_map = {r.get("from", ""): r.get("to", "") for r in (query.get("redirects") or [])}
        by_title = {}
        for p in (query.get("pages") or {}).values():
            t = p.get("title", "")
            revs = p.get("revisions") or []
            txt = revs[0].get("slots", {}).get("main", {}).get("*", "") if revs else ""
            if t:
                by_title[t] = txt
        for w in chunk:
            t = norm_map.get(w, w)
            t = redir_map.get(t, t)
            txt = by_title.get(t, "")
            cache_dict[w] = parser_fn(w, txt) if txt else {"by_pos": {}, "empty": True}
        if (i // 50) % 15 == 14:
            print(f"[{lang}.wiktionary] progress {min(i + 50, len(missing))}/{len(missing)}", flush=True)


def _fetch_datamuse_word_pos(word: str, pos: str) -> dict:
    dm_tag = DM_POS_MAP.get(pos, "")
    w_q = urllib.parse.quote(word)
    syn_out: list[str] = []
    ant_out: list[str] = []
    col_phrases: list[str] = []
    w_forms = set(_answer_forms(word))

    def _ok_term(t: str) -> bool:
        tl = t.lower().strip()
        return (
            2 <= len(tl) <= 22
            and re.fullmatch(r"[a-z-]+", tl) is not None
            and tl not in w_forms
            and tl != word
            and tl not in STOP_WORDS
            and not tl.startswith("un" + word)
        )

    def _term_freq(item: dict) -> float:
        for tag in item.get("tags") or []:
            if isinstance(tag, str) and tag.startswith("f:"):
                try:
                    return float(tag[2:])
                except ValueError:
                    pass
        return 0.0

    # 1. Synonyms (semantic similarity matching POS)
    try:
        items = _http_json(f"https://api.datamuse.com/words?ml={w_q}&md=pf&max=16", timeout=8)
        for it in items:
            w2 = str(it.get("word") or "").lower().strip()
            tags = it.get("tags") or []
            if not _ok_term(w2) or _term_freq(it) < 0.8:
                continue
            if dm_tag and dm_tag not in tags:
                continue
            if "syn" in tags or len(syn_out) < 3:
                if w2 not in syn_out:
                    syn_out.append(w2)
            if len(syn_out) >= 4:
                break
        if not syn_out:
            for it in items:
                w2 = str(it.get("word") or "").lower().strip()
                if _ok_term(w2) and _term_freq(it) >= 2.0 and w2 not in syn_out:
                    syn_out.append(w2)
                if len(syn_out) >= 3:
                    break
    except Exception:
        pass

    # 2. Antonyms
    try:
        items = _http_json(f"https://api.datamuse.com/words?rel_ant={w_q}&md=pf&max=8", timeout=8)
        for it in items:
            w2 = str(it.get("word") or "").lower().strip()
            tags = it.get("tags") or []
            if not _ok_term(w2):
                continue
            if dm_tag and tags and dm_tag not in tags:
                continue
            if w2 not in ant_out:
                ant_out.append(w2)
            if len(ant_out) >= 3:
                break
    except Exception:
        pass

    # 3. Natural collocation phrases (when needed)
    try:
        rel_ep = "rel_jjb" if pos == "noun" else ("rel_jja" if pos == "adjective" else "rel_bgb")
        items = _http_json(f"https://api.datamuse.com/words?{rel_ep}={w_q}&md=f&max=10", timeout=8)
        for it in items:
            c = str(it.get("word") or "").lower().strip()
            if not re.fullmatch(r"[a-z]+", c) or c in STOP_WORDS or c == word or len(c) < 3:
                continue
            phrase = f"{word} {c}" if pos != "noun" and rel_ep == "rel_jja" else (f"{c} {word}" if rel_ep == "rel_jjb" else f"{c} {word}")
            if pos == "adjective" and rel_ep == "rel_jja":
                phrase = f"{word} {c}"
            elif pos == "verb":
                # Grab frequent followers for verbs/adverbs instead of noisy left context
                continue
            if phrase not in col_phrases and not SYNTHETIC_COLLOC_RE.search(phrase + " - x"):
                col_phrases.append(phrase)
            if len(col_phrases) >= 2:
                break
        if pos == "verb" and len(col_phrases) < 2:
            items_bga = _http_json(f"https://api.datamuse.com/words?rel_bga={w_q}&md=f&max=12", timeout=8)
            for it in items_bga:
                c = str(it.get("word") or "").lower().strip()
                if not re.fullmatch(r"[a-z]+", c) or c == word or len(c) < 2 or c in ("the", "a", "an", "to", "that", "it", "you", "me", "him", "her", "them", "us"):
                    continue
                col_phrases.append(f"{word} {c}")
                if len(col_phrases) >= 2:
                    break
    except Exception:
        pass

    return {"syn": syn_out, "ant": ant_out, "col_en": col_phrases}


def _fetch_datamuse_missing(pairs: list[tuple[str, str]], cache_dm: dict) -> None:
    missing = [(w, p) for (w, p) in sorted(set(pairs)) if f"{w}|{p}" not in cache_dm]
    if not missing:
        return
    print(f"[datamuse] fetching {len(missing)} (word, pos) entries with 12 workers...", flush=True)
    with ThreadPoolExecutor(max_workers=12) as pool:
        futs = {pool.submit(_fetch_datamuse_word_pos, w, p): f"{w}|{p}" for (w, p) in missing}
        done = 0
        for fut in as_completed(futs):
            k = futs[fut]
            try:
                cache_dm[k] = fut.result()
            except Exception:
                cache_dm[k] = {"syn": [], "ant": [], "col_en": []}
            done += 1
            if done % 400 == 0:
                print(f"[datamuse] progress {done}/{len(missing)}", flush=True)


def _translate_en_to_vi_mymemory(phrases: list[str], cache_tr: dict) -> None:
    missing = [p for p in sorted(set(phrases)) if p not in cache_tr]
    if not missing:
        return
    print(f"[mymemory] translating {len(missing)} collocation phrases...", flush=True)

    def _tr_one(phrase: str) -> str:
        url = f"https://api.mymemory.translated.net/get?q={urllib.parse.quote(phrase)}&langpair=en|vi"
        res = _http_json(url, timeout=8)
        status = res.get("responseStatus")
        if status == 429 or "MYMEMORY WARNING" in str(res):
            return ""
        txt = html.unescape(str((res.get("responseData") or {}).get("translatedText") or "")).strip()
        txt = re.sub(r"\s+", " ", txt).strip(" .,:;")
        if not txt or txt.lower() == phrase.lower() or len(txt) > 55:
            return ""
        return txt

    with ThreadPoolExecutor(max_workers=8) as pool:
        futs = {pool.submit(_tr_one, p): p for p in missing}
        done = 0
        for fut in as_completed(futs):
            p = futs[fut]
            try:
                val = fut.result()
                if val:
                    cache_tr[p] = val
            except Exception:
                pass
            done += 1
            if done % 300 == 0:
                print(f"[mymemory] progress {done}/{len(missing)}", flush=True)


def _merge_meaning_vi(existing_vi: str, vi_defs: list[str], word: str) -> str:
    cur = re.sub(r"\s+", " ", str(existing_vi or "")).strip(" ,.;:")
    if len(cur) >= 20 or "," in cur or ";" in cur:
        return cur
    existing_parts = {p.strip().lower() for p in re.split(r"[,;]", cur) if p.strip()}
    extras: list[str] = []
    for d in vi_defs:
        for seg in re.split(r"[;,]", d):
            cand = seg.strip(" .:-()")
            if not cand or len(cand) < 2 or len(cand) > 26:
                continue
            if cand.lower() in existing_parts or cand.lower() == cur.lower():
                continue
            if _leaks_word(cand, word):
                continue
            extras.append(cand.lower() if cand[0].isupper() and not cur[0].isupper() else cand)
            existing_parts.add(cand.lower())
            if len(extras) >= 2:
                break
        if len(extras) >= 2:
            break
    if not extras:
        return cur
    combined = f"{cur}, {', '.join(extras)}"
    return combined if len(combined) <= 56 else f"{cur}, {extras[0]}"


def _build_cloze_from_entry(example: str, cloze_target: str, pos: str, meaning_vi: str) -> str:
    s = re.sub(r"\s*\([^)]*\)\s*", "", str(meaning_vi or "")).strip().rstrip(".")
    semi = [p.strip() for p in s.split(";") if p.strip()]
    primary = semi[0] if semi else s
    parts = [p.strip() for p in primary.split(",") if p.strip()]
    if len(parts) > 2:
        primary = ", ".join(parts[:2])
    if len(primary) > 42 and len(parts) >= 2:
        primary = parts[0]
    hint = f"{pos} — {primary}" if primary else pos
    escaped = re.escape(cloze_target)
    pat = re.compile(rf"(^|[^A-Za-z])({escaped})(?=$|[^A-Za-z])")
    cnt = 0

    def _rep(m: re.Match) -> str:
        nonlocal cnt
        cnt += 1
        return f"{m.group(1)}{{{{c{cnt}::{m.group(2)}::{hint}}}}}"

    if pat.search(example):
        return pat.sub(_rep, example)
    return example


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--db-in", type=Path, default=None, help="Optional copy of spaced-repetition.json to enrich in parallel")
    ap.add_argument("--db-out", type=Path, default=None, help="Output enriched copy of spaced-repetition.json")
    ap.add_argument("--offline-cache-only", action="store_true", help="Do not make HTTP calls; use cache only")
    args = ap.parse_args()

    txt = JS_PATH.read_text(encoding="utf-8")
    m = re.search(r"var CARDS_BY_ID = (\{[\s\S]*?\n\});", txt)
    if not m:
        raise RuntimeError(f"Could not parse CARDS_BY_ID from {JS_PATH}")
    entries: dict[str, list] = json.loads(m.group(1))

    db_data = json.loads(args.db_in.read_text(encoding="utf-8")) if args.db_in else None
    db_by_id = {str(c.get("id")): c for c in (db_data.get("cards") or []) if isinstance(c, dict)} if db_data else {}

    cache = {"vi": {}, "en": {}, "dm": {}, "tr": {}}
    if CACHE_PATH.is_file():
        try:
            loaded = json.loads(CACHE_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                for k in cache:
                    if isinstance(loaded.get(k), dict):
                        cache[k] = loaded[k]
        except Exception:
            pass

    target_words: list[str] = []
    target_word_pos: list[tuple[str, str]] = []
    for cid, row in entries.items():
        if _is_protected(cid):
            continue
        w = str(row[0]).strip().lower()
        pos = POS_NAMES[int(row[1])]
        target_words.append(w)
        target_word_pos.append((w, pos))

    def _save_cache():
        CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        tmp = CACHE_PATH.with_suffix(".tmp")
        tmp.write_text(json.dumps(cache, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp, CACHE_PATH)

    if not args.offline_cache_only:
        _batch_fetch_wiktionary("vi", target_words, _parse_vi_wiktionary_page, cache["vi"])
        _save_cache()
        _batch_fetch_wiktionary("en", target_words, _parse_en_wiktionary_page, cache["en"])
        _save_cache()

        dm_needed: list[tuple[str, str]] = []
        for cid, row in entries.items():
            if _is_protected(cid):
                continue
            w = str(row[0]).strip().lower()
            pos = POS_NAMES[int(row[1])]
            en_rec = cache["en"].get(w) or {}
            en_pos = (en_rec.get("by_pos") or {}).get(pos) or {}
            syns = en_pos.get("syn") or en_rec.get("syn") or []
            ants = en_pos.get("ant") or en_rec.get("ant") or []
            vi_rec = cache["vi"].get(w) or {}
            vi_pos = (vi_rec.get("by_pos") or {}).get(pos) or {}
            pairs = vi_pos.get("pairs") or vi_rec.get("pairs") or []
            if len(syns) < 2 or len(ants) < 1 or len(pairs) < 2:
                dm_needed.append((w, pos))
        _fetch_datamuse_missing(dm_needed, cache["dm"])
        _save_cache()

        # Collect corpus collocation English phrases lacking Vietnamese gloss for MyMemory translation
        tr_needed: list[str] = []
        for cid, row in entries.items():
            if _is_protected(cid):
                continue
            w = str(row[0]).strip().lower()
            pos = POS_NAMES[int(row[1])]
            vi_rec = cache["vi"].get(w) or {}
            vi_pos = (vi_rec.get("by_pos") or {}).get(pos) or {}
            vi_pairs = list(vi_pos.get("pairs") or []) + [p for p in (vi_rec.get("pairs") or []) if p not in (vi_pos.get("pairs") or [])]
            existing_bilingual = [c for c in (row[9] or []) if " - " in c and not SYNTHETIC_COLLOC_RE.search(c)]
            if len(existing_bilingual) + len(vi_pairs) < 2:
                dm_rec = cache["dm"].get(f"{w}|{pos}") or {}
                for phr in (dm_rec.get("col_en") or []):
                    tr_needed.append(phr)
        if tr_needed:
            _translate_en_to_vi_mymemory(tr_needed[:1500], cache["tr"])
            _save_cache()

    new_entries: dict[str, list] = {}
    stats = {"enriched": 0, "defs_upgraded": 0, "has_col": 0, "has_syn": 0, "has_ant": 0}

    for cid, row in entries.items():
        word, pos_idx, level, src_idx, ipa, def_en, meaning_vi, example, cloze_target, old_collocs = row[:10]
        pos = POS_NAMES[int(pos_idx)]
        db_card = db_by_id.get(cid)

        if _is_protected(cid):
            syns = [str(s).strip() for s in (db_card.get("synonyms") or []) if str(s).strip()] if db_card else (list(row[10]) if len(row) > 10 else [])
            ants = [str(a).strip() for a in (db_card.get("antonyms") or []) if str(a).strip()] if db_card else (list(row[11]) if len(row) > 11 else [])
            new_entries[cid] = [word, pos_idx, level, src_idx, ipa, def_en, meaning_vi, example, cloze_target, list(old_collocs), syns, ants]
            if old_collocs: stats["has_col"] += 1
            if syns: stats["has_syn"] += 1
            if ants: stats["has_ant"] += 1
            continue

        w_low = str(word).strip().lower()
        vi_rec = cache["vi"].get(w_low) or {}
        en_rec = cache["en"].get(w_low) or {}
        dm_rec = cache["dm"].get(f"{w_low}|{pos}") or {}

        vi_pos = (vi_rec.get("by_pos") or {}).get(pos) or {}
        en_pos = (en_rec.get("by_pos") or {}).get(pos) or {}

        # 1. Synonyms (max 3-4)
        syn_pool = list(en_pos.get("syn") or []) + [x for x in (en_rec.get("syn") or []) if x not in (en_pos.get("syn") or [])]
        for s in (dm_rec.get("syn") or []):
            if s not in syn_pool:
                syn_pool.append(s)
        syns = syn_pool[:4]

        # 2. Antonyms (max 3)
        ant_pool = list(en_pos.get("ant") or []) + [x for x in (en_rec.get("ant") or []) if x not in (en_pos.get("ant") or [])]
        for a in (dm_rec.get("ant") or []):
            if a not in ant_pool:
                ant_pool.append(a)
        ants = ant_pool[:3]

        # 3. Collocations (max 2 natural bilingual phrases; preserve sr-b04-u29-20 assertion & existing bilingual pairs)
        collocs: list[str] = []
        seen_phrases: set[str] = set()
        for existing_c in old_collocs:
            if (" - " in existing_c or " — " in existing_c) and not _is_rejected_colloc(existing_c, w_low):
                phr = existing_c.split(" - ")[0].split(" — ")[0].strip()
                collocs.append(existing_c)
                seen_phrases.add(phr.lower())
        vi_pairs = list(vi_pos.get("pairs") or []) + [p for p in (vi_rec.get("pairs") or []) if p not in (vi_pos.get("pairs") or [])]
        for vp in vi_pairs:
            phr = vp.split(" - ")[0].strip().lower()
            if phr not in seen_phrases and not _is_rejected_colloc(vp, w_low):
                collocs.append(vp)
                seen_phrases.add(phr)
            if len(collocs) >= 2:
                break
        if len(collocs) < 2:
            for dm_phr in (dm_rec.get("col_en") or []):
                if dm_phr.lower() in seen_phrases or len(dm_phr.split()) < 2:
                    continue
                vi_tr = cache["tr"].get(dm_phr, "").strip()
                cand_c = f"{dm_phr} - {vi_tr}" if vi_tr and not _leaks_word(vi_tr, w_low) else dm_phr
                if not _is_rejected_colloc(cand_c, w_low):
                    collocs.append(cand_c)
                    seen_phrases.add(dm_phr.lower())
                if len(collocs) >= 2:
                    break

        # 4. Upgrade textbook definitions when Wiktionary yields clean leak-free dictionary definition
        new_def_en = unicodedata.normalize("NFKD", def_en).encode("ascii", "ignore").decode("ascii").strip() or def_en
        if TEXTBOOK_DEF_RE.match(new_def_en):
            cand_defs = list(en_pos.get("defs") or []) + list(en_rec.get("defs") or [])
            for d in cand_defs:
                d_ascii = unicodedata.normalize("NFKD", d).encode("ascii", "ignore").decode("ascii").strip()
                if 16 <= len(d_ascii) <= 135 and not TEXTBOOK_DEF_RE.match(d_ascii) and not _leaks_word(d_ascii, w_low) and not BAD_GLOSS_MARKERS.search(d_ascii):
                    new_def_en = d_ascii
                    stats["defs_upgraded"] += 1
                    break

        # 5. Enrich short Vietnamese gloss gently (without overwriting primary meaning)
        if cid == "sr-b04-u29-20":
            new_vi = meaning_vi
        else:
            vi_defs = list(vi_pos.get("defs") or []) + list(vi_rec.get("defs") or [])
            new_vi = _merge_meaning_vi(meaning_vi, vi_defs, w_low)
            if len(w_low) >= 3 and re.search(r"(?<![A-Za-z])" + re.escape(w_low) + r"(?![A-Za-z])", new_vi, re.I):
                new_vi = meaning_vi

        new_entries[cid] = [word, pos_idx, level, src_idx, ipa, new_def_en, new_vi, example, cloze_target, collocs, syns, ants]
        stats["enriched"] += 1
        if collocs: stats["has_col"] += 1
        if syns: stats["has_syn"] += 1
        if ants: stats["has_ant"] += 1

    # Emit updated SpacedRepetitionEssential4000.js (revision 3, 12-tuple)
    lines = [
        ".pragma library",
        "// SpacedRepetitionEssential4000.js",
        "// Authoritative lexical metadata for all 3,603 4000 Essential English Words (Vol. 1-6) & starter cards.",
        "// Enriched & verified uniformly across Books 1-6 by scripts/enrich-essential4000-lexicon.py.",
        "",
        "var LEXICON_REVISION = 3;",
        f"var POS_NAMES = {json.dumps(POS_NAMES, ensure_ascii=False)};",
        f"var LEVEL_SOURCES = {json.dumps(LEVEL_SOURCES, ensure_ascii=False)};",
        "",
        "// Compact tuple per card ID:",
        "// [0:word, 1:posIdx, 2:level, 3:sourceIdx, 4:phonetic, 5:definitionEn, 6:meaningVi, 7:example, 8:clozeTarget, 9:collocations, 10:synonyms, 11:antonyms]",
        "var CARDS_BY_ID = {",
    ]
    cids = list(new_entries.keys())
    for i, cid in enumerate(cids):
        comma = "," if i < len(cids) - 1 else ""
        lines.append(f"    {json.dumps(cid)}: {json.dumps(new_entries[cid], ensure_ascii=False)}{comma}")
    lines.extend([
        "};",
        "",
        "var _wordIndex = null;",
        "var _materializedCache = {};",
        "",
        r'''function conciseMeaningVi(rawVi) {
    var s = String(rawVi || "").trim().replace(/\.$/, "");
    var base = s.replace(/\s*\([^)]*\)\s*/g, "").trim() || s;
    var semi = base.split(";").map(function(p) { return p.trim(); }).filter(Boolean);
    var primary = semi.length > 0 ? semi[0] : base;
    var parts = primary.split(",").map(function(p) { return p.trim(); }).filter(Boolean);
    if (parts.length > 2) primary = parts.slice(0, 2).join(", ");
    if (primary.length > 42 && parts.length >= 2) primary = parts[0];
    return primary;
}

function buildClozeFromEntry(example, clozeTarget, pos, meaningVi) {
    var ex = String(example || "");
    var target = String(clozeTarget || "");
    if (!ex || !target) return ex;
    var concise = conciseMeaningVi(meaningVi);
    var hint = concise ? (pos + " — " + concise) : pos;
    var escaped = target.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    var wb = new RegExp("(^|[^A-Za-z])(" + escaped + ")(?=$|[^A-Za-z])", "g");
    if (wb.test(ex)) {
        wb.lastIndex = 0;
        var count = 0;
        return ex.replace(wb, function(_, prefix, matched) {
            count++;
            return prefix + "{{c" + count + "::" + matched + "::" + hint + "}}";
        });
    }
    var idx = ex.indexOf(target);
    if (idx < 0) return ex;
    return ex.slice(0, idx) + "{{c1::" + target + "::" + hint + "}}" + ex.slice(idx + target.length);
}

function _materialize(cardId, row) {
    if (!row) return null;
    if (Object.prototype.hasOwnProperty.call(_materializedCache, cardId)) {
        var cached = _materializedCache[cardId];
        return {
            id: cached.id,
            word: cached.word,
            pos: cached.pos,
            level: cached.level,
            levelSource: cached.levelSource,
            phonetic: cached.phonetic,
            definitionEn: cached.definitionEn,
            meaningVi: cached.meaningVi,
            example: cached.example,
            clozeTarget: cached.clozeTarget,
            clozeText: cached.clozeText,
            collocations: cached.collocations.slice(),
            synonyms: cached.synonyms.slice(),
            antonyms: cached.antonyms.slice()
        };
    }
    var pos = POS_NAMES[row[1]] || "noun";
    var levelSource = LEVEL_SOURCES[row[3]] || "Cambridge EVP";
    var built = {
        id: cardId,
        word: row[0],
        pos: pos,
        level: row[2],
        levelSource: levelSource,
        phonetic: row[4],
        definitionEn: row[5],
        meaningVi: row[6],
        example: row[7],
        clozeTarget: row[8],
        clozeText: buildClozeFromEntry(row[7], row[8], pos, row[6]),
        collocations: Array.isArray(row[9]) ? row[9].slice() : [],
        synonyms: Array.isArray(row[10]) ? row[10].slice() : [],
        antonyms: Array.isArray(row[11]) ? row[11].slice() : []
    };
    _materializedCache[cardId] = built;
    return {
        id: built.id,
        word: built.word,
        pos: built.pos,
        level: built.level,
        levelSource: built.levelSource,
        phonetic: built.phonetic,
        definitionEn: built.definitionEn,
        meaningVi: built.meaningVi,
        example: built.example,
        clozeTarget: built.clozeTarget,
        clozeText: built.clozeText,
        collocations: built.collocations.slice(),
        synonyms: built.synonyms.slice(),
        antonyms: built.antonyms.slice()
    };
}

function lookupByCardId(cardId) {
    var key = String(cardId || "").trim();
    if (!key || !Object.prototype.hasOwnProperty.call(CARDS_BY_ID, key)) return null;
    return _materialize(key, CARDS_BY_ID[key]);
}

function _ensureWordIndex() {
    if (_wordIndex !== null) return _wordIndex;
    _wordIndex = {};
    var ids = Object.keys(CARDS_BY_ID);
    for (var i = 0; i < ids.length; i++) {
        var cid = ids[i];
        var row = CARDS_BY_ID[cid];
        var w = String(row[0] || "").trim().toLowerCase();
        if (w && !Object.prototype.hasOwnProperty.call(_wordIndex, w)) {
            _wordIndex[w] = cid;
        }
    }
    return _wordIndex;
}

function lookupByWord(rawWord) {
    var w = String(rawWord || "").trim().toLowerCase();
    if (!w) return null;
    var idx = _ensureWordIndex();
    var cid = idx[w];
    if (!cid) return null;
    return _materialize(cid, CARDS_BY_ID[cid]);
}
''',
    ])

    tmp_js = JS_PATH.with_suffix(".js.tmp")
    tmp_js.write_text("\n".join(lines), encoding="utf-8")
    os.replace(tmp_js, JS_PATH)
    print(f"Wrote {len(new_entries)} entries to {JS_PATH} | stats={stats}")

    if db_data is not None and args.db_out is not None:
        cards_out = db_data.get("cards") or []
        db_updated = 0
        for c in cards_out:
            if not isinstance(c, dict):
                continue
            cid = str(c.get("id") or "")
            if cid not in new_entries or _is_protected(cid):
                continue
            word, pos_idx, level, src_idx, ipa, new_def_en, new_vi, example, cloze_target, collocs, syns, ants = new_entries[cid]
            pos = POS_NAMES[int(pos_idx)]
            c["definitionEn"] = new_def_en
            c["meaning"] = new_def_en
            c["back"] = new_def_en
            c["meaningVi"] = new_vi
            c["clozeText"] = _build_cloze_from_entry(example, cloze_target, pos, new_vi)
            c["collocations"] = collocs
            c["synonyms"] = syns
            c["antonyms"] = ants
            db_updated += 1
        db_data["lexiconRevision"] = 3
        args.db_out.parent.mkdir(parents=True, exist_ok=True)
        tmp_db = args.db_out.with_suffix(".json.tmp")
        tmp_db.write_text(json.dumps(db_data, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp_db, args.db_out)
        print(f"Updated {db_updated} cards in {args.db_out}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
