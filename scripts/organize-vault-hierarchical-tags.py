#!/usr/bin/env python3
"""Organize remaining flat Obsidian Vault tags into clean hierarchical tags (backup-first, idempotent)."""
from __future__ import annotations

import argparse
from collections import Counter
import os
from pathlib import Path
import re
import shutil
import sys

CALISTHENICS_MUSCLE_MAP = {
    "quadriceps": "calisthenics/legs/quadriceps",
    "hamstrings": "calisthenics/legs/hamstrings",
    "calves": "calisthenics/legs/calves",
    "glutes": "calisthenics/legs/glutes",
    "adductors": "calisthenics/legs/adductors",
    "abductors": "calisthenics/legs/abductors",
    "triceps": "calisthenics/arms/triceps",
    "biceps": "calisthenics/arms/biceps",
    "forearms": "calisthenics/arms/forearms",
    "shoulders": "calisthenics/shoulders/deltoids",
    "neck": "calisthenics/shoulders/neck",
    "lats": "calisthenics/back/lats",
    "middle back": "calisthenics/back/middle-back",
    "lower back": "calisthenics/back/lower-back",
    "traps": "calisthenics/back/traps",
    "abdominals": "calisthenics/core",
    "chest": "calisthenics/chest",
}

STICKMAN_ERA_MAP = {
    "era/bac-thuoc": "bac-thuoc-va-tu-chu",
    "era/tien-ly": "bac-thuoc-va-tu-chu",
    "era/tu-chu": "bac-thuoc-va-tu-chu",
    "era/tien-ngo": "bac-thuoc-va-tu-chu",
    "era/nha-dinh": "dinh-tien-le",
    "era/tien-le": "dinh-tien-le",
    "era/nha-ly": "nha-ly",
    "era/nha-tran": "nha-tran",
    "era/hau-tran": "nha-tran",
    "era/nha-ho": "nha-ho",
    "era/le-so": "hau-le",
    "era/hau-le": "hau-le",
    "era/le-trung-hung": "hau-le",
    "era/nha-mac": "nam-bac-trieu-trinh-nguyen",
    "era/nam-bac-trieu": "nam-bac-trieu-trinh-nguyen",
    "era/trinh-nguyen": "nam-bac-trieu-trinh-nguyen",
    "era/tay-son": "tay-son",
    "era/cuoi-le-tay-son": "tay-son",
    "era/nha-nguyen": "nha-nguyen",
}

MOVIE_GENRE_MAP = {
    "action": "action",
    "drama": "drama",
    "science fiction": "sci-fi",
    "sci-fi": "sci-fi",
    "crime": "crime",
    "adventure": "adventure",
    "comedy": "comedy",
    "thriller": "thriller",
    "family": "family",
    "horror": "horror",
    "animation": "animation",
    "romance": "romance",
    "mystery": "mystery",
    "fantasy": "fantasy",
    "documentary": "documentary",
}

TV_GENRE_MAP = {
    "drama": "drama",
    "animation": "animation",
    "sci-fi & fantasy": "sci-fi-fantasy",
    "action & adventure": "action-adventure",
    "comedy": "comedy",
    "mystery": "mystery",
    "crime": "crime",
    "kids": "kids",
    "family": "family",
    "documentary": "documentary",
}

RECIPE_CAT_MAP = {
    "asian": "asian",
    "vietnamese": "asian",
    "chinese": "asian",
    "japanese": "asian",
    "korean": "asian",
    "thai": "asian",
    "american": "western",
    "mediterranean": "western",
    "italian": "western",
    "french": "western",
    "mexican": "western",
    "beef": "main-dishes",
    "soup": "main-dishes",
    "lunch": "main-dishes",
    "dinner": "main-dishes",
    "breakfast": "breakfast",
    "dessert": "desserts",
}

SKIP_TOP_PREFIXES = (
    "10_Projects/Alis",
    "99_Archives",
    ".obsidian",
    ".nexus",
    ".git",
    ".trash",
    ".stversions",
)

TEMPLATE_PREFIX = "90_System/91_Templates/"
_INLINE_TAG_RE = re.compile(
    r"(?<![A-Za-z0-9_/`])#([A-Za-z0-9_\u00C0-\u024F\u1E00-\u1EFF][A-Za-z0-9_\-/\u00C0-\u024F\u1E00-\u1EFF]*)"
)
_HEX_OR_NUM_RE = re.compile(r"^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8}|[0-9]+)$")


def _split_frontmatter(text: str) -> tuple[str, str, str, str] | None:
    """Return (newline, fm_body, delim_end, rest) or None if no YAML frontmatter at byte 0."""
    nl = "\r\n" if text.startswith("---\r\n") else "\n"
    if not (text.startswith("---\n") or text.startswith("---\r\n")):
        return None
    start = 3 + len(nl)
    m = re.search(r"(?m)^---[ \t]*(?:\r?\n|$)", text[start:])
    if not m:
        return None
    fm_body = text[start : start + m.start()]
    delim_end = text[start + m.start() : start + m.end()]
    rest = text[start + m.end() :]
    return nl, fm_body, delim_end, rest


def _parse_fm_list(fm_body: str, keys: tuple[str, ...]) -> list[str]:
    lines = fm_body.splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"^([A-Za-z0-9_-]+)[ \t]*:[ \t]*(.*)$", line)
        if not m:
            continue
        k = m.group(1).strip().lower()
        if k not in {x.lower() for x in keys}:
            continue
        val = m.group(2).strip()
        if val.startswith("[") and val.endswith("]"):
            inner = val[1:-1].strip()
            if not inner:
                return []
            return [
                item.strip().strip('"').strip("'").strip("[]").strip()
                for item in inner.split(",")
                if item.strip()
            ]
        if val:
            return [val.strip().strip('"').strip("'").strip("[]").strip()]
        out: list[str] = []
        j = i + 1
        while j < len(lines):
            nxt = lines[j]
            im = re.match(r"^[ \t]*-[ \t]*(.+)$", nxt)
            if im:
                item = im.group(1).strip().strip('"').strip("'").strip("[]").strip()
                if item:
                    out.append(item)
                j += 1
            elif not nxt.strip():
                j += 1
            else:
                break
        return out
    return []


def _parse_fm_scalar(fm_body: str, keys: tuple[str, ...]) -> str:
    vals = _parse_fm_list(fm_body, keys)
    return vals[0] if vals else ""


def _clean_tag(t: str) -> str:
    return t.strip().strip('"').strip("'").lstrip("#").strip("/")


def _normalize_single_tag(tag: str) -> str:
    clean = _clean_tag(tag)
    if not clean or "<%" in clean:
        return clean
    low = clean.lower()
    if low == "daily-notes" or low.startswith("daily-notes/"):
        return "daily-notes"
    return low


def _rewrite_fm_tags(
    fm_body: str,
    nl: str,
    replace_lower: set[str],
    new_tag: str,
    add_if_missing: bool = False,
    lowercase_all: bool = False,
) -> tuple[str, bool]:
    """Update `tags:` in YAML frontmatter cleanly without touching any other YAML key or body."""
    lines = fm_body.splitlines(keepends=True)
    tag_header_idx = None
    for i, line in enumerate(lines):
        if re.match(r"^tags?[ \t]*:[ \t]*(?:.*)?(?:\r?\n|$)", line, re.I):
            tag_header_idx = i
            break

    if tag_header_idx is None:
        if not add_if_missing:
            return fm_body, False
        suffix = "" if (not fm_body or fm_body.endswith("\n")) else nl
        norm_new = _normalize_single_tag(new_tag) if lowercase_all else new_tag
        updated = f"{fm_body}{suffix}tags:{nl}  - {norm_new}{nl}"
        return updated, True

    header = lines[tag_header_idx]
    hm = re.match(r"^(tags?[ \t]*:)[ \t]*(.*?)(\r?\n|$)", header, re.I)
    assert hm is not None
    key_prefix, raw_inline, line_nl = hm.group(1), hm.group(2).strip(), hm.group(3)
    norm_new = _normalize_single_tag(new_tag) if lowercase_all else new_tag

    def _map_token(c: str) -> tuple[str, bool]:
        cl = c.lower()
        if cl in replace_lower or (cl == "daily-notes" or cl.startswith("daily-notes/")):
            if cl in replace_lower:
                return norm_new, (c != norm_new)
            if lowercase_all:
                return "daily-notes", (c != "daily-notes")
        if lowercase_all:
            norm = _normalize_single_tag(c)
            return norm, (c != norm)
        return c, False

    if raw_inline:
        if raw_inline == "[]":
            if not add_if_missing:
                return fm_body, False
            lines[tag_header_idx : tag_header_idx + 1] = [f"{key_prefix} [{norm_new}]{line_nl or nl}"]
            return "".join(lines), True

        # Inline array `[a, b]` or single scalar `Foo`
        if raw_inline.startswith("[") and raw_inline.endswith("]"):
            items_raw = [x.strip() for x in raw_inline[1:-1].split(",") if x.strip()]
            was_array = True
        else:
            items_raw = [raw_inline]
            was_array = False

        orig_tokens = [x.strip().strip('"').strip("'") for x in items_raw if _clean_tag(x)]
        items_clean = [_clean_tag(x) for x in items_raw if _clean_tag(x)]
        has_new = any(x.lower() == norm_new.lower() for x in items_clean) if norm_new else False
        replaced_any = False
        next_items: list[str] = []
        seen_exact: set[str] = set()
        for c in items_clean:
            target, rep = _map_token(c)
            if rep:
                replaced_any = True
            key_cmp = target if lowercase_all else target.lower()
            if key_cmp not in seen_exact:
                seen_exact.add(key_cmp)
                next_items.append(target)
        if not replaced_any and not has_new and add_if_missing and norm_new:
            key_cmp = norm_new if lowercase_all else norm_new.lower()
            if key_cmp not in seen_exact:
                next_items.append(norm_new)

        if next_items == orig_tokens and not replaced_any:
            return fm_body, False

        if was_array:
            new_line = f"{key_prefix} [{', '.join(next_items)}]{line_nl or nl}"
            lines[tag_header_idx : tag_header_idx + 1] = [new_line]
        else:
            block = [f"{key_prefix}{line_nl or nl}"] + [f"  - {t}{nl}" for t in next_items]
            lines[tag_header_idx : tag_header_idx + 1] = block
        return "".join(lines), True

    # Block list under `tags:`
    j = tag_header_idx + 1
    existing_raw: list[str] = []
    existing_items: list[str] = []
    indent = "  "
    while j < len(lines):
        nxt = lines[j]
        im = re.match(r"^([ \t]*)-\s*(.*?)(?:\r?\n|$)", nxt)
        if im:
            if im.group(1):
                indent = im.group(1)
            raw_token = im.group(2).strip().strip('"').strip("'")
            item_clean = _clean_tag(im.group(2))
            if item_clean:
                existing_raw.append(raw_token)
                existing_items.append(item_clean)
            j += 1
        elif not nxt.strip():
            # Blank line inside or trailing tags block: stop before non-list lines
            if j + 1 < len(lines) and re.match(r"^[ \t]*-", lines[j + 1]):
                j += 1
            else:
                break
        else:
            break

    replaced_any = False
    has_new = False
    next_items = []
    seen_exact = set()
    for c in existing_items:
        cl = c.lower()
        if norm_new and cl == norm_new.lower():
            has_new = True
        target, rep = _map_token(c)
        if rep:
            replaced_any = True
        key_cmp = target if lowercase_all else target.lower()
        if key_cmp not in seen_exact:
            seen_exact.add(key_cmp)
            next_items.append(target)

    if not replaced_any and not has_new and add_if_missing and norm_new:
        key_cmp = norm_new if lowercase_all else norm_new.lower()
        if key_cmp not in seen_exact:
            next_items.append(norm_new)

    if next_items == existing_raw:
        return fm_body, False

    new_block = [f"{indent}- {t}{nl}" for t in next_items]
    lines[tag_header_idx + 1 : j] = new_block
    return "".join(lines), True


def _book_hierarchical_tag(fm_body: str) -> str:
    genres = _parse_fm_list(fm_body, ("Genre", "genre"))
    norm = [g.strip().strip("[]") for g in genres if g.strip()]
    lows = [g.lower().replace("_", " ").replace("-", " ").strip() for g in norm]

    is_non_fiction = any(x in ("non fiction", "nonfiction", "self help", "history", "business", "economics", "health", "philosophy", "science", "data visualization") for x in lows)
    if any(x in ("fiction", "young adult") for x in lows) and not any(x in ("non fiction", "nonfiction") for x in lows):
        is_non_fiction = False

    if is_non_fiction:
        sub = "general"
        for l in lows:
            if "history" in l:
                sub = "history"; break
            if "self help" in l:
                sub = "self-help"; break
            if "business" in l or "economics" in l:
                sub = "business-economics"; break
            if "health" in l:
                sub = "health"; break
            if "philosophy" in l or "science" in l or "data visualization" in l:
                sub = "philosophy-science"; break
        return f"book/non-fiction/{sub}"

    sub = "general"
    for l in lows:
        if "fantasy" in l:
            sub = "fantasy"; break
        if "classic" in l:
            sub = "classic"; break
        if "romance" in l:
            sub = "romance"; break
        if "sci fi" in l or "science fiction" in l:
            sub = "sci-fi"; break
        if "mystery" in l or "thriller" in l:
            sub = "mystery-thriller"; break
        if "historical" in l:
            sub = "historical"; break
    return f"book/fiction/{sub}"


def _resolve_note_rule(rel: str, fm_body: str) -> tuple[str, set[str], str, bool] | None:
    """Return (rule_name, replace_lower_set, new_tag, add_if_missing) or None."""
    parts = Path(rel).parts

    if rel.startswith("20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises/"):
        pm = _parse_fm_scalar(fm_body, ("primaryMuscles", "primarymuscles")).lower()
        target = CALISTHENICS_MUSCLE_MAP.get(pm, "calisthenics/general")
        return "calisthenics", {"calisthenics"}, target, False

    if rel.startswith("00_Capture/01_Journal/"):
        return "daily-notes", {"daily-notes", "journal", "daily"}, "daily-notes", False

    if rel.startswith("10_Projects/Stickman-History/"):
        if "01_Templates" in parts:
            return None
        if rel == "10_Projects/Stickman-History/00_MOC_Stickman_History.md":
            return None
        if rel.startswith("10_Projects/Stickman-History/03_Kich_Ban_Mau/"):
            return "stickman-scripts", {"project/stickman-history"}, "project/stickman-history/scripts", False
        if rel.startswith("10_Projects/Stickman-History/02_Ho_So_Nhan_Vat/"):
            cur_tags = [_clean_tag(t).lower() for t in _parse_fm_list(fm_body, ("tags",))]
            period = "other"
            for t in cur_tags:
                if t in STICKMAN_ERA_MAP:
                    period = STICKMAN_ERA_MAP[t]
                    break
            target = f"project/stickman-history/characters/{period}"
            return "stickman-characters", {"project/stickman-history"}, target, False
        return None

    if rel.startswith("20_Personal_Life/24_Book_Tracker/Books/"):
        target = _book_hierarchical_tag(fm_body)
        return "book", {"book", "books"}, target, False

    if rel.startswith("20_Personal_Life/25_Media_Tracker/Movies/"):
        g0 = _parse_fm_scalar(fm_body, ("genres", "genre")).lower()
        sub = MOVIE_GENRE_MAP.get(g0, "general")
        return "movies", {"movie", "movies"}, f"movies/{sub}", True

    if rel.startswith("20_Personal_Life/25_Media_Tracker/TV_Series/"):
        g0 = _parse_fm_scalar(fm_body, ("genres", "genre")).lower()
        sub = TV_GENRE_MAP.get(g0, "general")
        return "tv-series", {"tv", "tv-series", "tv series"}, f"tv-series/{sub}", True

    if rel.startswith("70_Interests_&_Research/78_Onion_Sites/"):
        cat = _parse_fm_scalar(fm_body, ("Category", "category")).strip().lower()
        if not cat and len(parts) >= 4:
            cat = parts[2].lower()
        cat = re.sub(r"[^a-z0-9_-]", "", cat) or "general"
        return "onionsite", {"onionsite"}, f"onionsite/{cat}", False

    if rel.startswith("20_Personal_Life/27_Game_Tracker/Games/"):
        g0 = _parse_fm_scalar(fm_body, ("Genre", "genre")).strip().lower()
        sub = re.sub(r"[^a-z0-9_-]", "-", g0).strip("-") or "general"
        return "game", {"game", "games"}, f"game/{sub}", False

    if rel.startswith("70_Interests_&_Research/76_Scholarships/") and len(parts) >= 4:
        country = parts[2].replace("_", "-").replace(" ", "-").lower()
        return "scholarships", {"scholarships"}, f"scholarships/{country}", True

    if rel.startswith("20_Personal_Life/26_Food_&_Drinks/Recipes/"):
        raw_cat = _parse_fm_scalar(fm_body, ("cuisine", "recipe_category")).lower()
        sub = RECIPE_CAT_MAP.get(raw_cat, "general")
        return "recipes", {"recipe", "recipes"}, f"recipes/{sub}", True

    if rel.startswith("40_Academics/03_Exam_Prep/CAE/"):
        return "english-cae", {"english"}, "english/exam-prep/cae", False

    return None


def _backup_and_write(vault: Path, fp: Path, new_text: str, backup_dir: Path | None) -> None:
    rel = fp.relative_to(vault)
    if backup_dir is not None:
        b_dst = backup_dir / rel
        b_dst.parent.mkdir(parents=True, exist_ok=True)
        if not b_dst.exists():
            shutil.copy2(fp, b_dst)
    tmp = fp.with_name(fp.name + ".tmp.hier")
    tmp.write_text(new_text, encoding="utf-8")
    os.replace(tmp, fp)


def _normalize_inline_tags(body: str) -> tuple[str, bool]:
    """Lowercase inline `#tags` and flatten `#daily-notes/...` outside code blocks, inline code, URLs, and Templater tags."""
    if "#" not in body:
        return body, False

    protected_re = re.compile(r"```[\s\S]*?```|`[^`\n]+`|<%[\s\S]*?%>|https?://\S+", re.M)
    changed = False

    def _replace_segment(seg: str) -> str:
        nonlocal changed

        def _repl(m: re.Match) -> str:
            nonlocal changed
            raw_tag = m.group(1)
            if _HEX_OR_NUM_RE.fullmatch(raw_tag) or not any(ch.isalpha() for ch in raw_tag):
                return m.group(0)
            low = raw_tag.lower()
            norm = "daily-notes" if (low == "daily-notes" or low.startswith("daily-notes/")) else low
            if norm != raw_tag:
                changed = True
                return f"#{norm}"
            return m.group(0)

        return _INLINE_TAG_RE.sub(_repl, seg)

    out: list[str] = []
    pos = 0
    for pm in protected_re.finditer(body):
        if pm.start() > pos:
            out.append(_replace_segment(body[pos : pm.start()]))
        out.append(pm.group(0))
        pos = pm.end()
    if pos < len(body):
        out.append(_replace_segment(body[pos:]))

    res = "".join(out)
    return res, (changed and res != body)


def run(vault: Path, backup_dir: Path | None, apply: bool) -> dict:
    rule_counts: Counter = Counter()
    changed_files: list[str] = []

    for fp in sorted(vault.rglob("*.md")):
        rel = fp.relative_to(vault).as_posix()
        if any(rel.startswith(p) for p in SKIP_TOP_PREFIXES):
            continue
        raw = fp.read_text(encoding="utf-8", errors="ignore")
        updated = raw
        file_rules: list[str] = []

        if rel == f"{TEMPLATE_PREFIX}Journal_Template.md" and r"\ntags:\n  - Daily-notes\n" in updated:
            updated = updated.replace(r"\ntags:\n  - Daily-notes\n", r"\ntags:\n  - daily-notes\n")
            file_rules.append("journal-template")

        split = _split_frontmatter(updated)
        if split is not None:
            nl, fm_body, delim_end, rest = split
            if rel.startswith(TEMPLATE_PREFIX):
                new_fm, fm_changed = _rewrite_fm_tags(fm_body, nl, set(), "", add_if_missing=False, lowercase_all=True)
                if fm_changed:
                    updated = f"---{nl}{new_fm}{delim_end}{rest}"
                    file_rules.append("template-lowercase")
            else:
                resolved = _resolve_note_rule(rel, fm_body)
                if resolved is not None:
                    rule_name, replace_set, target_tag, add_missing = resolved
                else:
                    rule_name, replace_set, target_tag, add_missing = "lowercase-tags", set(), "", False
                new_fm, fm_changed = _rewrite_fm_tags(
                    fm_body, nl, replace_set, target_tag, add_if_missing=add_missing, lowercase_all=True
                )
                if fm_changed:
                    updated = f"---{nl}{new_fm}{delim_end}{rest}"
                    file_rules.append(rule_name)

        if not rel.startswith(TEMPLATE_PREFIX):
            split2 = _split_frontmatter(updated)
            if split2 is not None:
                nl2, fm2, delim2, body2 = split2
                new_body, body_changed = _normalize_inline_tags(body2)
                if body_changed:
                    updated = f"---{nl2}{fm2}{delim2}{new_body}"
                    file_rules.append("inline-lowercase")
            else:
                new_body, body_changed = _normalize_inline_tags(updated)
                if body_changed:
                    updated = new_body
                    file_rules.append("inline-lowercase")

        if updated != raw:
            for r in set(file_rules):
                rule_counts[r] += 1
            changed_files.append(rel)
            if apply:
                _backup_and_write(vault, fp, updated, backup_dir)

    # Also keep Obsidian `.base` files compatible with lowercase tags
    book_base = vault / "20_Personal_Life/24_Book_Tracker/Book_Tracker.base"
    if book_base.is_file():
        b_raw = book_base.read_text(encoding="utf-8", errors="ignore")
        b_new = b_raw.replace('file.tags == ["#Book"]', 'file.hasTag("book")').replace('file.hasTag("Book")', 'file.hasTag("book")')
        if b_new != b_raw:
            rule_counts["book_base"] += 1
            changed_files.append("20_Personal_Life/24_Book_Tracker/Book_Tracker.base")
            if apply:
                _backup_and_write(vault, book_base, b_new, backup_dir)

    contact_base = vault / "20_Personal_Life/29_Contact/Contact_Tracker.base"
    if contact_base.is_file():
        c_raw = contact_base.read_text(encoding="utf-8", errors="ignore")
        c_new = c_raw.replace('file.tags.contains("#Contact")', 'file.tags.contains("#contact")')
        if c_new != c_raw:
            rule_counts["contact_base"] += 1
            changed_files.append("20_Personal_Life/29_Contact/Contact_Tracker.base")
            if apply:
                _backup_and_write(vault, contact_base, c_new, backup_dir)

    return {
        "ok": True,
        "apply": apply,
        "changedFiles": len(changed_files),
        "byRule": dict(sorted(rule_counts.items())),
        "sample": changed_files[:20],
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--vault", type=Path, required=True)
    ap.add_argument("--backup-dir", type=Path, default=None)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true")
    mode.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    vault = args.vault.resolve()
    if not vault.is_dir():
        print(f"Vault directory not found: {vault}", file=sys.stderr)
        return 1
    if args.apply and args.backup_dir is None:
        print("--backup-dir is required when passing --apply", file=sys.stderr)
        return 1

    import json
    summary = run(vault, args.backup_dir, apply=args.apply)
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
