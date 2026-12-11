#!/usr/bin/env python3
"""Bidirectional idempotent sync between Alis Spaced Repetition DB and Nexus Unit Markdown notes."""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile

CORE_LEXICON_REL = "40_Academics/05_Language_Learning/English/Core_Vocabulary/Unit_01_Personal_Lexicon.md"
ENGLISH_LANG_REL_ROOT = "40_Academics/05_Language_Learning/English"
GERMAN_LANG_REL_ROOT = "40_Academics/05_Language_Learning/German"
GERMAN_CORE_LEXICON_REL = "40_Academics/05_Language_Learning/German/Core_Vocabulary/Unit_01_Personal_Lexicon.md"
ALL_LANG_REL_ROOT = "40_Academics/05_Language_Learning"


def _infer_lang_from_rel(rel_path: str) -> tuple[str, str, str]:
    clean = str(rel_path or "").strip().replace("\\", "/").lstrip("/")
    if clean.startswith(f"{GERMAN_LANG_REL_ROOT}/") or clean == GERMAN_LANG_REL_ROOT:
        return ("de", "German Vocabulary", "german")
    return ("en", "English Vocabulary", "english")

RE_BOOK_UNIT_ID = re.compile(r"^sr-b0?([1-6])-u(\d{2})-", re.IGNORECASE)
RE_LEGACY_UNIT_ID = re.compile(r"^sr-unit(\d{2})-", re.IGNORECASE)
RE_CLOZE_TAG = re.compile(r"\{\{c\d+::([^:}]+?)(?:::([^}]*))?\}\}")
RE_SR_COMMENT = re.compile(r"<!--\s*SR:!(\d{4}-\d{2}-\d{2}),(\d+),(\d+)\s*-->")
RE_HEAD_WORD = re.compile(r"^\*\*(.+?)\*\*(?:\s*\(([A-C][12])\))?(?:\s*\(([^)]+)\))?\s*$")


def _atomic_write_text(path: Path, text: str, mode: int = 0o644) -> bool:
    """Atomically write UTF-8 text to *path* when contents differ."""
    data = text.encode("utf-8")
    if path.exists():
        try:
            if path.read_bytes() == data:
                return False
            mode = stat.S_IMODE(path.stat().st_mode)
        except OSError:
            pass
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as stream:
            os.fchmod(stream.fileno(), mode)
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(tmp_name, path)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
    return True


def _clean_term(card: dict) -> str:
    return str(card.get("term") or card.get("headword") or card.get("front") or "").strip()


def _book_num_from_rel(rel_path: str) -> int | None:
    m = re.search(r"4000_Essential_Words_0?([1-6])/", rel_path, re.IGNORECASE)
    return int(m.group(1)) if m else None


def resolve_unit_meta(card: dict) -> dict:
    """Resolve canonical vault-relative path and unit metadata for a vocabulary card."""
    cid = str(card.get("id") or "").strip()
    existing_rel = str(card.get("sourceRelPath") or "").strip().replace("\\", "/")

    m_book = RE_BOOK_UNIT_ID.match(cid)
    if m_book:
        book_num = int(m_book.group(1))
        unit_num = int(m_book.group(2))
        unit_code = f"Unit_{unit_num:02d}"
        unit_label = f"Unit {unit_num:02d}"
        rel = f"{ENGLISH_LANG_REL_ROOT}/4000_Essential_Words_{book_num:02d}/{unit_code}.md"
        return {
            "relPath": rel,
            "bookTitle": f"4000 Essential English Words {book_num}",
            "bookTag": f"english/vocabulary/4000-essential-words-{book_num}",
            "sourceLink": f"[[4000_English_Words_Volume_{book_num}.pdf]]",
            "unitLabel": unit_label,
            "unitLink": unit_label,
            "title": f"4000 Essential Words {book_num} · {unit_label}",
            "unitCode": unit_code,
        }

    m_leg = RE_LEGACY_UNIT_ID.match(cid)
    if m_leg:
        unit_num = int(m_leg.group(1))
        unit_code = f"Unit_{unit_num:02d}"
        unit_label = f"Unit {unit_num:02d}"
        rel = f"{ENGLISH_LANG_REL_ROOT}/4000_Essential_Words_05/{unit_code}.md"
        return {
            "relPath": rel,
            "bookTitle": "4000 Essential English Words 5",
            "bookTag": "english/vocabulary/4000-essential-words-5",
            "sourceLink": "[[4000_English_Words_Volume_5.pdf]]",
            "unitLabel": unit_label,
            "unitLink": unit_label,
            "title": f"4000 Essential Words 5 · {unit_label}",
            "unitCode": unit_code,
        }

    if existing_rel.startswith(f"{ALL_LANG_REL_ROOT}/") and existing_rel.lower().endswith(".md"):
        stem = Path(existing_rel).stem
        book_num_rel = _book_num_from_rel(existing_rel)
        m_unit = re.match(r"^Unit_0?(\d+)$", stem, re.IGNORECASE)
        if book_num_rel and m_unit:
            unit_num = int(m_unit.group(1))
            unit_code = f"Unit_{unit_num:02d}"
            unit_label = f"Unit {unit_num:02d}"
            return {
                "relPath": existing_rel,
                "bookTitle": f"4000 Essential English Words {book_num_rel}",
                "bookTag": f"english/vocabulary/4000-essential-words-{book_num_rel}",
                "sourceLink": f"[[4000_English_Words_Volume_{book_num_rel}.pdf]]",
                "unitLabel": unit_label,
                "unitLink": unit_label,
                "title": f"4000 Essential Words {book_num_rel} · {unit_label}",
                "unitCode": unit_code,
            }
        parent_raw = Path(existing_rel).parent.name
        _lang_code, _deck_name, lang_slug = _infer_lang_from_rel(existing_rel)
        if parent_raw == "Core_Vocabulary" or existing_rel in (CORE_LEXICON_REL, GERMAN_CORE_LEXICON_REL):
            unit_label = "Unit 01 — Personal Lexicon"
            return {
                "relPath": existing_rel,
                "bookTitle": "German Core Vocabulary Lexicon" if lang_slug == "german" else "Core Vocabulary Lexicon",
                "bookTag": f"{lang_slug}/vocabulary/core-vocabulary",
                "sourceLink": "",
                "unitLabel": unit_label,
                "unitLink": unit_label,
                "title": "Personal German Core Vocabulary" if lang_slug == "german" else "Personal Core Vocabulary",
                "unitCode": stem,
            }
        parent_name = parent_raw.replace("_", " ") or "Core Vocabulary"
        parent_slug = re.sub(r"[^A-Za-z0-9-]+", "-", parent_raw.replace("_", "-")).strip("-").lower() or "core-vocabulary"
        unit_label = stem.replace("_", " ")
        return {
            "relPath": existing_rel,
            "bookTitle": parent_name,
            "bookTag": f"{lang_slug}/vocabulary/{parent_slug}",
            "sourceLink": "",
            "unitLabel": unit_label,
            "unitLink": unit_label,
            "title": unit_label,
            "unitCode": stem,
        }

    card_lang = str(card.get("language") or "").strip().lower().split("-")[0].split("_")[0]
    if card_lang == "de":
        return {
            "relPath": GERMAN_CORE_LEXICON_REL,
            "bookTitle": "German Core Vocabulary Lexicon",
            "bookTag": "german/vocabulary/core-vocabulary",
            "sourceLink": "",
            "unitLabel": "Unit 01 — Personal Lexicon",
            "unitLink": "Unit 01 — Personal Lexicon",
            "title": "Personal German Core Vocabulary",
            "unitCode": "Unit_01_Personal_Lexicon",
        }

    return {
        "relPath": CORE_LEXICON_REL,
        "bookTitle": "Core Vocabulary Lexicon",
        "bookTag": "english/vocabulary/core-vocabulary",
        "sourceLink": "",
        "unitLabel": "Unit 01 — Personal Lexicon",
        "unitLink": "Unit 01 — Personal Lexicon",
        "title": "Personal Core Vocabulary",
        "unitCode": "Unit_01_Personal_Lexicon",
    }


def _short_vi_hint(meaning_vi: str, max_len: int = 44) -> str:
    s = re.sub(r"\([^)]*\)", "", str(meaning_vi or "")).strip()
    if not s:
        return ""
    head = re.split(r"\s*(?:—|–|;|,)\s*", s)[0].strip()
    if len(head) > max_len:
        return head[: max_len - 1].rstrip() + "…"
    return head


def _pos_display(pos_raw: str) -> str:
    p = str(pos_raw or "").strip().lower()
    mapping = {
        "adj": "Adjective",
        "adjective": "Adjective",
        "adv": "Adverb",
        "adverb": "Adverb",
        "n": "Noun",
        "noun": "Noun",
        "v": "Verb",
        "verb": "Verb",
        "prep": "Preposition",
        "conj": "Conjunction",
        "pron": "Pronoun",
    }
    return mapping.get(p, pos_raw.strip().title() if pos_raw.strip() else "Word")


def _build_prompt_line(card: dict, term: str) -> str:
    cloze = re.sub(r"\s+", " ", str(card.get("clozeText") or "").strip())
    if cloze and RE_CLOZE_TAG.search(cloze):
        def _rep(match: re.Match) -> str:
            hint = str(match.group(2) or "").strip()
            return f"**____** ({hint})" if hint else "**____**"

        converted = RE_CLOZE_TAG.sub(_rep, cloze)
        return re.sub(r"\s+", " ", converted).strip()

    pos_str = _pos_display(card.get("pos") or "")
    vi_short = _short_vi_hint(card.get("meaningVi") or "")
    hint_label = f"{pos_str} — {vi_short}" if (pos_str and vi_short) else (pos_str or vi_short)
    blank = f"**____** ({hint_label})" if hint_label else "**____**"
    example = re.sub(r"\s+", " ", str(card.get("example") or "").strip())
    if example and term:
        pattern = re.compile(r"\b" + re.escape(term) + r"(?:s|es|ed|ing|d)?\b", re.IGNORECASE)
        if pattern.search(example):
            return pattern.sub(blank, example, count=1)
        return f"{example} ({blank})"
    return f"Contextual example with {blank}."


def format_sr_comment(card: dict) -> str:
    state = str(card.get("state") or "new").strip().lower()
    reps = int(card.get("reps") or 0)
    last_rev = int(card.get("lastReviewedAt") or 0)
    if state == "new" and reps <= 0 and last_rev <= 0:
        return ""
    due = str(card.get("dueDate") or "").strip()
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", due):
        due_ms = int(card.get("dueAt") or 0)
        if due_ms > 0:
            due = datetime.fromtimestamp(due_ms / 1000.0, tz=timezone.utc).strftime("%Y-%m-%d")
        else:
            due = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    interval = max(1, int(round(float(card.get("interval") or 1))))
    ease = max(130, min(500, int(round(float(card.get("ease") or 250)))))
    return f"<!--SR:!{due},{interval},{ease}-->"


def format_card_block(card: dict) -> str:
    """Format one vocabulary card in full Nexus/Obsidian SR Unit note syntax."""
    term = _clean_term(card)
    if not term:
        return ""
    prompt = _build_prompt_line(card, term)
    level = str(card.get("level") or card.get("cefrLevel") or "").strip().upper()
    phonetic = str(card.get("phonetics") or card.get("phonetic") or "").strip()
    if phonetic and not (phonetic.startswith("(") and phonetic.endswith(")")):
        phonetic_part = f"({phonetic})"
    elif phonetic:
        phonetic_part = phonetic
    else:
        phonetic_part = ""
    head_parts = [f"**{term}**"]
    if level:
        head_parts.append(f"({level})")
    if phonetic_part:
        head_parts.append(phonetic_part)

    lines = [prompt, "?", " ".join(head_parts)]

    def_en = re.sub(r"\s+", " ", str(card.get("definitionEn") or card.get("meaning") or card.get("back") or "").strip())
    if def_en:
        lines.append(f"* **Meaning (EN):** {def_en}")

    meaning_vi = re.sub(r"\s+", " ", str(card.get("meaningVi") or "").strip())
    if meaning_vi:
        lines.append(f"* **Nghĩa:** {meaning_vi}")

    collocs = [re.sub(r"\s+", " ", str(c).strip()) for c in (card.get("collocations") or []) if str(c).strip()]
    if collocs:
        lines.append("* **Collocations:**")
        for c in collocs:
            lines.append(f"* {c}")

    morph = re.sub(r"\s+", " ", str(card.get("morphologyText") or "").strip())
    if morph:
        lines.append(f"* **Morphology:** {morph}")

    syns = [str(s).strip() for s in (card.get("synonyms") or []) if str(s).strip()]
    if syns:
        lines.append(f"* **Synonyms:** {', '.join(syns)}")

    ants = [str(a).strip() for a in (card.get("antonyms") or []) if str(a).strip()]
    if ants:
        lines.append(f"* **Antonyms:** {', '.join(ants)}")

    notes = re.sub(r"\s+", " ", str(card.get("notes") or "").strip())
    if notes:
        lines.append(f"* **Notes:** {notes}")

    sr_comment = format_sr_comment(card)
    if sr_comment:
        lines.append(sr_comment)

    return "\n".join(lines)


def build_unit_header(meta: dict, date_created: str = "") -> str:
    day = date_created or datetime.now(timezone.utc).strftime("%Y-%m-%d")
    book_tag = str(meta.get("bookTag") or "english/vocabulary/core-vocabulary").strip().lower()
    unit_label = str(meta.get("unitLabel") or meta.get("unitLink") or "Unit").strip()
    fm = [
        "---",
        "Type: literature",
    ]
    if meta.get("sourceLink"):
        fm.append(f'Source: "{meta["sourceLink"]}"')
    if meta.get("bookTitle"):
        fm.append(f'Book: "{meta["bookTitle"]}"')
    fm.extend([
        f'Unit: "{unit_label}"',
        f"DateCreated: {day}",
        "tags:",
        f"  - {book_tag}",
        "---",
        f"📝 Danh sách từ vựng: {unit_label}",
        "",
    ])
    return "\n".join(fm)


LEGACY_VOCAB_TAGS_LOWER = {"flashcards/english/vocabulary", "review/english/vocabulary"}


def normalize_unit_header_text(raw_text: str, meta: dict) -> str:
    """Clean cross-book `[[Unit_XX]]` wikilinks and migrate tags to 3-level lowercase `english/vocabulary/<book>` hierarchy."""
    lines = raw_text.splitlines()
    trailing_nl = "\n" if raw_text.endswith("\n") else ""
    if not lines or lines[0].strip() != "---":
        return raw_text
    fm_end = -1
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            fm_end = i
            break
    if fm_end < 0:
        return raw_text

    unit_label = str(meta.get("unitLabel") or "Unit").strip()
    book_title = str(meta.get("bookTitle") or "").strip()
    book_tag = str(meta.get("bookTag") or "english/vocabulary/core-vocabulary").strip().lower()

    fm_lines = lines[1:fm_end]
    new_fm: list[str] = []
    has_book = False
    has_unit = False
    i = 0
    found_tags_key = False
    while i < len(fm_lines):
        ln = fm_lines[i]
        stripped = ln.strip()
        if re.match(r"^Book\s*:", stripped, re.IGNORECASE):
            has_book = True
            new_fm.append(f'Book: "{book_title}"' if book_title else ln)
            i += 1
            continue
        if re.match(r"^Unit\s*:", stripped, re.IGNORECASE):
            has_unit = True
            if book_title and not has_book:
                new_fm.append(f'Book: "{book_title}"')
                has_book = True
            new_fm.append(f'Unit: "{unit_label}"')
            i += 1
            continue
        m_inline_tags = re.match(r"^tags\s*:\s*\[(.*)\]\s*$", stripped, re.IGNORECASE)
        if m_inline_tags:
            found_tags_key = True
            raw_items = [x.strip().strip('"').strip("'").lstrip("#").lower() for x in m_inline_tags.group(1).split(",") if x.strip()]
            kept: list[str] = []
            seen_tags: set[str] = set()
            for t in raw_items:
                if t and t not in LEGACY_VOCAB_TAGS_LOWER and t not in seen_tags:
                    seen_tags.add(t)
                    kept.append(t)
            if book_tag not in seen_tags:
                kept.insert(0, book_tag)
            new_fm.append("tags:")
            for t in kept:
                new_fm.append(f"  - {t}")
            i += 1
            continue
        if re.match(r"^tags\s*:\s*$", stripped, re.IGNORECASE):
            found_tags_key = True
            new_fm.append("tags:")
            j = i + 1
            kept_block: list[str] = []
            seen_block: set[str] = set()
            while j < len(fm_lines):
                sub = fm_lines[j]
                if not sub.strip():
                    j += 1
                    continue
                if re.match(r"^\s+-\s+", sub) or sub.startswith("- "):
                    val = re.sub(r"^\s*-\s*", "", sub).strip().strip('"').strip("'").lstrip("#").lower()
                    if val and val not in LEGACY_VOCAB_TAGS_LOWER and val not in seen_block:
                        seen_block.add(val)
                        kept_block.append(val)
                    j += 1
                    continue
                break
            if book_tag not in seen_block:
                kept_block.insert(0, book_tag)
            for t in kept_block:
                new_fm.append(f"  - {t}")
            i = j
            continue
        new_fm.append(ln)
        i += 1

    if book_title and not has_book:
        new_fm.append(f'Book: "{book_title}"')
    if not has_unit:
        new_fm.append(f'Unit: "{unit_label}"')
    if not found_tags_key:
        new_fm.extend(["tags:", f"  - {book_tag}"])

    body_lines = lines[fm_end + 1 :]
    for bi in range(min(6, len(body_lines))):
        bstrip = body_lines[bi].strip()
        if bstrip.startswith("📝 Danh sách từ vựng:"):
            body_lines[bi] = f"📝 Danh sách từ vựng: {unit_label}"
            break

    out_lines = ["---"] + new_fm + ["---"] + body_lines
    return "\n".join(out_lines) + trailing_nl


def normalize_units(vault_dir: Path, backup_dir: Path | None = None) -> dict:
    """Idempotently normalize Unit notes under 40_Academics/05_Language_Learning/English without altering cards."""
    eng_root = vault_dir / ENGLISH_LANG_REL_ROOT
    if not eng_root.is_dir():
        return {"ok": True, "filesScanned": 0, "unitsUpdated": 0, "unitsUnchanged": 0}
    md_files = sorted(
        p for p in eng_root.rglob("*.md")
        if ".obsidian" not in p.parts and ".stversions" not in p.parts
    )
    snap_dir = None
    if backup_dir is not None and md_files:
        ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        snap_dir = backup_dir / ts
    units_updated = 0
    units_unchanged = 0
    for md_path in md_files:
        rel = md_path.relative_to(vault_dir).as_posix()
        meta = resolve_unit_meta({"sourceRelPath": rel})
        old_text = md_path.read_text(encoding="utf-8")
        new_text = normalize_unit_header_text(old_text, meta)
        if new_text != old_text:
            if snap_dir is not None:
                btarget = snap_dir / rel
                btarget.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(md_path, btarget)
            _atomic_write_text(md_path, new_text, mode=0o644)
            units_updated += 1
        else:
            units_unchanged += 1
    return {
        "ok": True,
        "filesScanned": len(md_files),
        "unitsUpdated": units_updated,
        "unitsUnchanged": units_unchanged,
    }


def _find_card_spans(lines: list[str]) -> list[dict]:
    """Identify `?`-separated card spans and headwords inside a Unit note."""
    spans: list[dict] = []
    n = len(lines)
    i = 0
    while i < n:
        if lines[i].strip() in ("?", "??") and i > 0 and i + 1 < n:
            m_head = RE_HEAD_WORD.match(lines[i + 1].strip())
            if m_head:
                term = m_head.group(1).strip()
                # Walk backwards over contiguous non-empty front lines
                start = i - 1
                while start > 0 and lines[start - 1].strip() != "" and not lines[start - 1].strip().startswith("<!--SR:") and lines[start - 1].strip() != "---":
                    start -= 1
                end = i + 2
                sr_idx = -1
                sr_due = ""
                sr_interval = 0
                sr_ease = 250
                while end < n:
                    s = lines[end].strip()
                    if not s:
                        break
                    if s == "---" or s.startswith("Exercise ") or s.startswith("**Reading Comprehension"):
                        break
                    m_sr = RE_SR_COMMENT.search(s)
                    if m_sr:
                        sr_idx = end
                        sr_due = m_sr.group(1)
                        sr_interval = int(m_sr.group(2))
                        sr_ease = int(m_sr.group(3))
                        end += 1
                        break
                    end += 1
                spans.append({
                    "termLower": term.lower(),
                    "start": start,
                    "q": i,
                    "end": end,
                    "srIdx": sr_idx,
                    "srDue": sr_due,
                    "srInterval": sr_interval,
                    "srEase": sr_ease,
                })
                i = end
                continue
        i += 1
    return spans


def _schedule_for_card_merge(card: dict, sp: dict) -> dict:
    """Keep whichever schedule comment is strictly newer between DB and existing Markdown."""
    merged = dict(card)
    new_sr = format_sr_comment(card)
    m_new = RE_SR_COMMENT.search(new_sr) if new_sr else None
    if sp["srIdx"] >= 0 and sp["srDue"]:
        if not m_new or (sp["srDue"] > m_new.group(1)):
            merged["state"] = "mature" if sp["srInterval"] >= 21 else "young"
            merged["reps"] = max(1, int(card.get("reps") or 1))
            merged["dueDate"] = sp["srDue"]
            merged["interval"] = sp["srInterval"]
            merged["ease"] = sp["srEase"]
    return merged


def merge_cards_into_existing_markdown(
    raw_text: str,
    cards: list[dict],
    refresh_existing: bool = False,
    force_schedule: bool = False,
) -> str:
    """Preserve user's existing Unit note lines while adding missing cards and updating newer SR comments."""
    lines = raw_text.splitlines()
    spans = _find_card_spans(lines)
    by_term = {sp["termLower"]: sp for sp in spans}

    # 1. Replace full card blocks (when refreshing enriched fields) or update SR comments bottom-to-top
    updates: list[tuple[int, int, list[str]]] = []
    for card in cards:
        term_l = _clean_term(card).lower()
        if not term_l or term_l not in by_term:
            continue
        sp = by_term[term_l]
        if refresh_existing:
            card_with_sched = _schedule_for_card_merge(card, sp)
            blk = format_card_block(card_with_sched)
            if blk:
                updates.append((sp["start"], sp["end"] - sp["start"], blk.splitlines()))
            continue
        new_sr = format_sr_comment(card)
        if not new_sr:
            if force_schedule and sp["srIdx"] >= 0:
                updates.append((sp["srIdx"], 1, []))
            continue
        m_new = RE_SR_COMMENT.search(new_sr)
        if not m_new:
            continue
        db_due, db_int, db_ease = m_new.group(1), int(m_new.group(2)), int(m_new.group(3))
        if sp["srIdx"] >= 0:
            if force_schedule:
                if db_due != sp["srDue"] or db_int != sp["srInterval"] or db_ease != sp["srEase"]:
                    updates.append((sp["srIdx"], 1, [new_sr]))
            # Update only if DB schedule is strictly newer (or same due date with updated interval/ease)
            elif db_due > sp["srDue"] or (db_due == sp["srDue"] and (db_int != sp["srInterval"] or db_ease != sp["srEase"])):
                updates.append((sp["srIdx"], 1, [new_sr]))
        else:
            updates.append((sp["end"], 0, [new_sr]))

    for idx, replace_len, repl_lines in sorted(updates, key=lambda x: x[0], reverse=True):
        lines[idx : idx + replace_len] = repl_lines

    # 2. Insert missing cards cleanly right before Exercise 1 / Reading Comprehension / EOF
    missing_blocks = []
    for card in cards:
        term_l = _clean_term(card).lower()
        if term_l and term_l not in by_term:
            blk = format_card_block(card)
            if blk:
                missing_blocks.append(blk)

    if missing_blocks:
        insert_at = len(lines)
        for idx, ln in enumerate(lines):
            st = ln.strip()
            if re.match(r"^Exercise\s+1\b", st, re.IGNORECASE) or st.startswith("**Reading Comprehension"):
                insert_at = idx
                break
        chunk: list[str] = []
        if insert_at > 0 and lines[insert_at - 1].strip() != "":
            chunk.append("")
        for bi, blk in enumerate(missing_blocks):
            chunk.extend(blk.splitlines())
            if bi < len(missing_blocks) - 1:
                chunk.append("")
        if insert_at < len(lines) and lines[insert_at].strip() != "":
            chunk.append("")
        lines[insert_at:insert_at] = chunk

    trailing_nl = "\n" if (raw_text.endswith("\n") or missing_blocks or not raw_text) else ""
    return "\n".join(lines) + trailing_nl


def _card_sort_key(card: dict) -> tuple[str, str]:
    return (str(card.get("id") or "").lower(), _clean_term(card).lower())


HANDCRAFTED_REL_SET = {
    f"{ENGLISH_LANG_REL_ROOT}/4000_Essential_Words_01/Unit_0{u}.md" for u in range(1, 6)
} | {
    f"{ENGLISH_LANG_REL_ROOT}/4000_Essential_Words_05/Unit_0{u}.md" for u in range(1, 5)
} | {CORE_LEXICON_REL}


def export_to_vault(
    vault_dir: Path,
    db_path: Path,
    backup_dir: Path | None = None,
    refresh_cards: bool = False,
) -> dict:
    data = json.loads(db_path.read_text(encoding="utf-8"))
    cards = data.get("cards") or []
    grouped: dict[str, tuple[dict, list[dict]]] = {}
    db_dirty = False
    linked_count = 0

    for card in cards:
        if not isinstance(card, dict):
            continue
        cat = str(card.get("category") or "").lower()
        if cat not in ("vocabulary", "vocab") and not str(card.get("sourceRelPath") or "").startswith(f"{ALL_LANG_REL_ROOT}/"):
            continue
        term = _clean_term(card)
        if not term:
            continue
        meta = resolve_unit_meta(card)
        rel = meta["relPath"]
        if str(card.get("sourceRelPath") or "") != rel:
            card["sourceRelPath"] = rel
            db_dirty = True
        linked_count += 1
        if rel not in grouped:
            grouped[rel] = (meta, [])
        grouped[rel][1].append(card)

    if backup_dir is not None:
        ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        snap_dir = backup_dir / ts
        snap_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(db_path, snap_dir / db_path.name)
        for rel in grouped:
            target = vault_dir / rel
            if target.is_file():
                btarget = snap_dir / rel
                btarget.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(target, btarget)

    units_created = 0
    units_updated = 0
    units_unchanged = 0

    for rel, (meta, unit_cards) in sorted(grouped.items()):
        unit_cards_sorted = sorted(unit_cards, key=_card_sort_key)
        target = vault_dir / rel
        if target.is_file():
            existing_text = target.read_text(encoding="utf-8")
            allow_refresh = refresh_cards and (rel not in HANDCRAFTED_REL_SET)
            merged_text = merge_cards_into_existing_markdown(existing_text, unit_cards_sorted, refresh_existing=allow_refresh)
            if _atomic_write_text(target, merged_text, mode=0o644):
                units_updated += 1
            else:
                units_unchanged += 1
        else:
            date_candidates = [
                datetime.fromtimestamp(int(c["createdAt"]) / 1000.0, tz=timezone.utc).strftime("%Y-%m-%d")
                for c in unit_cards_sorted
                if int(c.get("createdAt") or 0) > 0
            ]
            created_date = min(date_candidates) if date_candidates else ""
            header = build_unit_header(meta, created_date)
            blocks = [blk for blk in (format_card_block(c) for c in unit_cards_sorted) if blk]
            content = header + "\n\n".join(blocks) + "\n"
            _atomic_write_text(target, content, mode=0o644)
            units_created += 1

    if db_dirty:
        _atomic_write_text(db_path, json.dumps(data, ensure_ascii=False), mode=0o600)

    return {
        "ok": True,
        "totalCards": len(cards),
        "cardsLinked": linked_count,
        "unitFiles": len(grouped),
        "unitsCreated": units_created,
        "unitsUpdated": units_updated,
        "unitsUnchanged": units_unchanged,
        "dbUpdated": db_dirty,
    }


def sync_single_card(vault_dir: Path, rel_path: str, card: dict, force_schedule: bool = False) -> dict:
    clean_rel = str(rel_path or "").strip().replace("\\", "/").lstrip("/")
    if not clean_rel:
        clean_rel = resolve_unit_meta(card)["relPath"]
    target = (vault_dir / clean_rel).resolve()
    vault_res = vault_dir.resolve()
    if not (target == vault_res or str(target).startswith(str(vault_res) + os.sep)):
        raise ValueError("Refusing to write outside vault directory")

    meta = resolve_unit_meta(dict(card, sourceRelPath=clean_rel))
    if target.is_file():
        existing = target.read_text(encoding="utf-8")
        updated = merge_cards_into_existing_markdown(existing, [card], force_schedule=force_schedule)
        changed = _atomic_write_text(target, updated, mode=0o644)
    else:
        header = build_unit_header(meta)
        blk = format_card_block(card)
        content = header + (blk + "\n" if blk else "")
        changed = _atomic_write_text(target, content, mode=0o644)
    return {"ok": True, "relPath": clean_rel, "changed": changed}


def parse_unit_markdown_cards(raw_text: str, rel_path: str) -> list[dict]:
    """Parse `?`-separated vocabulary cards from a Nexus Unit Markdown note."""
    lines = raw_text.splitlines()
    spans = _find_card_spans(lines)
    out: list[dict] = []
    for sp in spans:
        front_raw = " ".join(ln.strip() for ln in lines[sp["start"]:sp["q"]] if ln.strip())
        back_lines = [ln.strip() for ln in lines[sp["q"] + 1:sp["end"]] if ln.strip()]
        if not back_lines:
            continue
        m_head = RE_HEAD_WORD.match(back_lines[0])
        if not m_head:
            continue
        term = m_head.group(1).strip()
        level = (m_head.group(2) or "").strip().upper()
        phonetic = (m_head.group(3) or "").strip()

        pos = ""
        short_hint = ""
        m_blank = re.search(r"\*\*____\*\*\s*(?:\(([^)]+)\))?", front_raw)
        if m_blank and m_blank.group(1):
            inside = m_blank.group(1).strip()
            parts = re.split(r"\s*(?:—|–|-)\s*", inside, maxsplit=1)
            if len(parts) == 2:
                pos = parts[0].strip().lower()
                short_hint = parts[1].strip()
            else:
                short_hint = inside

        example = re.sub(r"\s+", " ", re.sub(r"\*\*____\*\*\s*(?:\([^)]+\))?", term, front_raw)).strip()
        cloze_hint = f"{pos} — {short_hint}" if (pos and short_hint) else (short_hint or pos)
        cloze_rep = f"{{{{c1::{term}::{cloze_hint}}}}}" if cloze_hint else f"{{{{c1::{term}}}}}"
        cloze_text = re.sub(r"\s+", " ", re.sub(r"\*\*____\*\*\s*(?:\([^)]+\))?", cloze_rep, front_raw)).strip()

        def_en = ""
        meaning_vi = ""
        collocs: list[str] = []
        morph = ""
        syns: list[str] = []
        ants: list[str] = []
        notes = ""
        in_collocs = False

        for bl in back_lines[1:]:
            if RE_SR_COMMENT.search(bl):
                continue
            m_en = re.match(r"^[-*•]\s*\*\*Meaning\s*(?:\(EN\))?\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            m_vi = re.match(r"^[-*•]\s*\*\*(?:Nghĩa|Meaning|Definition)\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            m_co = re.match(r"^[-*•]\s*\*\*Collocations\s*:\*\*\s*$", bl, re.IGNORECASE)
            m_mo = re.match(r"^[-*•]\s*\*\*Morphology\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            m_sy = re.match(r"^[-*•]\s*\*\*Synonyms\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            m_an = re.match(r"^[-*•]\s*\*\*Antonyms\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            m_no = re.match(r"^[-*•]\s*\*\*Notes?\s*:\*\*\s*(.+)$", bl, re.IGNORECASE)
            if m_en:
                def_en = m_en.group(1).strip()
                in_collocs = False
            elif m_vi:
                meaning_vi = m_vi.group(1).strip()
                in_collocs = False
            elif m_co:
                in_collocs = True
            elif m_mo:
                morph = m_mo.group(1).strip()
                in_collocs = False
            elif m_sy:
                syns = [x.strip() for x in m_sy.group(1).split(",") if x.strip()]
                in_collocs = False
            elif m_an:
                ants = [x.strip() for x in m_an.group(1).split(",") if x.strip()]
                in_collocs = False
            elif m_no:
                notes = m_no.group(1).strip()
                in_collocs = False
            elif in_collocs and re.match(r"^[-*•]\s+(.+)$", bl):
                collocs.append(re.sub(r"^[-*•]\s+", "", bl).strip())

        if short_hint and meaning_vi and short_hint.lower() not in meaning_vi.lower() and "—" not in meaning_vi:
            full_vi = f"{short_hint} — {meaning_vi}"
        else:
            full_vi = meaning_vi or short_hint

        out.append({
            "term": term,
            "pos": pos,
            "level": level,
            "phonetic": phonetic,
            "definitionEn": def_en,
            "meaningVi": full_vi,
            "example": example,
            "clozeText": cloze_text,
            "collocations": collocs,
            "morphologyText": morph,
            "synonyms": syns,
            "antonyms": ants,
            "notes": notes,
            "sourceRelPath": rel_path,
            "srDue": sp["srDue"],
            "srInterval": sp["srInterval"],
            "srEase": sp["srEase"],
        })
    return out


def import_from_vault(vault_dir: Path, db_path: Path) -> dict:
    if not db_path.is_file():
        return {"ok": False, "error": f"DB not found: {db_path}"}
    data = json.loads(db_path.read_text(encoding="utf-8"))
    cards = data.get("cards") or []
    next_id = int(data.get("nextId") or 100)

    by_rel_term: dict[tuple[str, str], dict] = {}
    by_term: dict[str, list[dict]] = {}
    for c in cards:
        if not isinstance(c, dict):
            continue
        t = _clean_term(c).lower()
        rel = str(c.get("sourceRelPath") or "").strip().replace("\\", "/")
        if t:
            by_term.setdefault(t, []).append(c)
            if rel:
                by_rel_term[(rel, t)] = c

    scan_root = vault_dir / ALL_LANG_REL_ROOT
    if not scan_root.is_dir():
        return {"ok": True, "added": 0, "updated": 0, "filesScanned": 0}

    added = 0
    updated = 0
    files_scanned = 0
    now_ms = int(datetime.now(timezone.utc).timestamp() * 1000)

    for md_path in sorted(scan_root.rglob("*.md")):
        if ".obsidian" in md_path.parts or ".stversions" in md_path.parts:
            continue
        files_scanned += 1
        rel = md_path.relative_to(vault_dir).as_posix()
        parsed_cards = parse_unit_markdown_cards(md_path.read_text(encoding="utf-8"), rel)
        for pc in parsed_cards:
            t_low = pc["term"].lower()
            existing = by_rel_term.get((rel, t_low))
            if existing is None and len(by_term.get(t_low, [])) == 1:
                cand = by_term[t_low][0]
                if not cand.get("sourceRelPath") or cand.get("sourceRelPath") == rel:
                    existing = cand

            if existing is not None:
                changed = False
                if not existing.get("sourceRelPath"):
                    existing["sourceRelPath"] = rel
                    changed = True
                for field in ("pos", "level", "phonetic", "definitionEn", "meaningVi", "example", "clozeText", "morphologyText", "notes"):
                    if pc[field] and not existing.get(field):
                        existing[field] = pc[field]
                        changed = True
                        if field == "level":
                            existing["cefrLevel"] = pc[field]
                        elif field == "phonetic":
                            existing["phonetics"] = pc[field]
                        elif field == "definitionEn":
                            existing["meaning"] = pc[field]
                            existing["back"] = pc[field]
                for list_field in ("collocations", "synonyms", "antonyms"):
                    if pc[list_field] and not existing.get(list_field):
                        existing[list_field] = pc[list_field]
                        changed = True
                if pc["srDue"]:
                    old_due = str(existing.get("dueDate") or "")
                    if not old_due or pc["srDue"] > old_due:
                        due_dt = datetime.strptime(pc["srDue"], "%Y-%m-%d").replace(tzinfo=timezone.utc)
                        existing["dueDate"] = pc["srDue"]
                        existing["dueAt"] = int(due_dt.timestamp() * 1000) + 9 * 3600 * 1000
                        existing["interval"] = max(1, int(pc["srInterval"]))
                        existing["ease"] = max(130, min(500, int(pc["srEase"])))
                        if int(existing.get("reps") or 0) <= 0:
                            existing["reps"] = 1
                        if str(existing.get("state") or "new") == "new":
                            existing["state"] = "mature" if existing["interval"] >= 21 else "young"
                        changed = True
                if changed:
                    updated += 1
            else:
                has_sr = bool(pc["srDue"])
                due_ms = now_ms
                due_day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
                interval = max(1, int(pc["srInterval"])) if has_sr else 0
                last_reviewed_ms = 0
                if has_sr:
                    due_dt = datetime.strptime(pc["srDue"], "%Y-%m-%d").replace(tzinfo=timezone.utc)
                    due_ms = int(due_dt.timestamp() * 1000) + 9 * 3600 * 1000
                    due_day = pc["srDue"]
                    today_start_utc = datetime.now(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
                    est_dt = due_dt - timedelta(days=interval)
                    if est_dt < today_start_utc:
                        est_ms = int(est_dt.timestamp() * 1000) + 9 * 3600 * 1000
                        last_reviewed_ms = max(0, min(est_ms, now_ms - 1))
                state = ("mature" if interval >= 21 else "young") if has_sr else "new"
                inferred_lang, inferred_deck, _ = _infer_lang_from_rel(rel)
                new_card = {
                    "id": f"sr-card-{next_id}",
                    "category": "vocabulary",
                    "deck": inferred_deck,
                    "language": inferred_lang,
                    "term": pc["term"],
                    "headword": pc["term"],
                    "front": pc["term"],
                    "pos": pc["pos"],
                    "phonetic": pc["phonetic"],
                    "phonetics": pc["phonetic"],
                    "level": pc["level"],
                    "cefrLevel": pc["level"],
                    "levelSource": "Nexus Unit Note",
                    "cefrSource": "Nexus Unit Note",
                    "meaning": pc["definitionEn"] or pc["meaningVi"],
                    "back": pc["definitionEn"] or pc["meaningVi"],
                    "definitionEn": pc["definitionEn"],
                    "meaningVi": pc["meaningVi"],
                    "example": pc["example"],
                    "clozeText": pc["clozeText"],
                    "notes": pc["notes"],
                    "sourceRelPath": rel,
                    "sourcePage": 0,
                    "collocations": pc["collocations"],
                    "morphologyText": pc["morphologyText"],
                    "synonyms": pc["synonyms"],
                    "antonyms": pc["antonyms"],
                    "tags": [],
                    "bidirectional": True,
                    "state": state,
                    "interval": interval,
                    "ease": max(130, min(500, int(pc["srEase"]))) if has_sr else 250,
                    "reps": 1 if has_sr else 0,
                    "lapses": 0,
                    "isLeech": False,
                    "dueAt": due_ms,
                    "dueDate": due_day,
                    "createdAt": now_ms,
                    "lastReviewedAt": last_reviewed_ms,
                }
                next_id += 1
                cards.append(new_card)
                by_rel_term[(rel, t_low)] = new_card
                by_term.setdefault(t_low, []).append(new_card)
                added += 1

    if added > 0 or updated > 0:
        data["nextId"] = next_id
        data["cards"] = cards
        _atomic_write_text(db_path, json.dumps(data, ensure_ascii=False), mode=0o600)

    return {"ok": True, "added": added, "updated": updated, "filesScanned": files_scanned, "totalCards": len(cards)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_exp = sub.add_parser("export-to-vault", help="Export all SR cards into Nexus Unit Markdown files")
    p_exp.add_argument("--vault", type=Path, required=True)
    p_exp.add_argument("--db", type=Path, required=True)
    p_exp.add_argument("--backup-dir", type=Path, default=None)
    p_exp.add_argument("--normalize-headers", action="store_true")
    p_exp.add_argument("--refresh-cards", action="store_true")

    p_norm = sub.add_parser("normalize-units", help="Clean wikilinks and migrate unit note tags to english/vocabulary/<book>")
    p_norm.add_argument("--vault", type=Path, required=True)
    p_norm.add_argument("--backup-dir", type=Path, default=None)

    p_card = sub.add_parser("sync-card", help="Sync one SR card back to its Nexus Unit note")
    p_card.add_argument("--vault", type=Path, required=True)
    p_card.add_argument("--rel-path", type=str, default="")
    p_card.add_argument("--card-json", type=str, required=True)
    p_card.add_argument("--force-schedule", action="store_true")

    p_imp = sub.add_parser("import-from-vault", help="Import/update cards from Nexus Unit Markdown notes")
    p_imp.add_argument("--vault", type=Path, required=True)
    p_imp.add_argument("--db", type=Path, required=True)

    args = parser.parse_args()
    if args.cmd == "export-to-vault":
        res = export_to_vault(args.vault, args.db, args.backup_dir, refresh_cards=args.refresh_cards)
        if args.normalize_headers:
            norm_res = normalize_units(args.vault, args.backup_dir)
            res["normalizedHeaders"] = norm_res
        print(json.dumps(res, ensure_ascii=False))
        return 0
    if args.cmd == "normalize-units":
        print(json.dumps(normalize_units(args.vault, args.backup_dir), ensure_ascii=False))
        return 0
    if args.cmd == "sync-card":
        card_obj = json.loads(args.card_json)
        print(json.dumps(sync_single_card(args.vault, args.rel_path, card_obj, force_schedule=args.force_schedule), ensure_ascii=False))
        return 0
    if args.cmd == "import-from-vault":
        res = import_from_vault(args.vault, args.db)
        print(json.dumps(res, ensure_ascii=False))
        return 0 if res.get("ok") else 1
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
