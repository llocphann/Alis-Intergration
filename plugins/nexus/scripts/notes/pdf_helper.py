#!/usr/bin/env python3
"""Pure-stdlib PDF inspection, cached page rendering, text extraction, and highlight-to-note capture."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path


def _pdf_cache_root() -> Path:
    xdg_cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return xdg_cache / "alis" / "nexus-pdf"


def _prune_pdf_cache(cache_root: Path, max_files: int = 300, max_bytes: int = 200 * 1024 * 1024) -> None:
    if not cache_root.is_dir():
        return
    entries = []
    total_bytes = 0
    for pattern in ("*.jpg", "*.png"):
        for p in cache_root.rglob(pattern):
            try:
                st = p.stat()
            except OSError:
                continue
            if not p.is_file():
                continue
            entries.append((st.st_mtime_ns, st.st_size, p))
            total_bytes += st.st_size
    if len(entries) <= max_files and total_bytes <= max_bytes:
        return
    entries.sort(key=lambda item: item[0])
    remaining = len(entries)
    for _mtime, sz, p in entries:
        if remaining <= max_files and total_bytes <= max_bytes:
            break
        try:
            p.unlink(missing_ok=True)
            remaining -= 1
            total_bytes = max(0, total_bytes - sz)
            if p.parent != cache_root:
                try:
                    p.parent.rmdir()
                except OSError:
                    pass
        except OSError:
            pass


def _cache_dir_for_pdf(pdf_path: Path) -> Path:
    st = pdf_path.stat()
    key = hashlib.sha1(f"{pdf_path.resolve()}|{st.st_mtime_ns}|{st.st_size}".encode("utf-8")).hexdigest()[:16]
    out = _pdf_cache_root() / key
    out.mkdir(parents=True, exist_ok=True)
    return out


def _run_pdf_tool(
    cmd: list[str], *, tool_name: str, timeout: int, cleanup_path: Path | None = None
) -> tuple[subprocess.CompletedProcess[str] | None, str]:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return res, ""
    except subprocess.TimeoutExpired:
        if cleanup_path is not None:
            cleanup_path.unlink(missing_ok=True)
        return None, f"{tool_name} timed out"
    except OSError as exc:
        if cleanup_path is not None:
            cleanup_path.unlink(missing_ok=True)
        return None, f"{tool_name} unavailable: {exc}"


def cmd_info(pdf_path: Path) -> dict:
    if not pdf_path.is_file():
        return {"ok": False, "error": f"PDF not found: {pdf_path}"}
    res, err = _run_pdf_tool(["pdfinfo", str(pdf_path)], tool_name="pdfinfo", timeout=15)
    if res is None:
        return {"ok": False, "error": err}
    if res.returncode != 0:
        return {"ok": False, "error": res.stderr.strip() or "pdfinfo failed"}
    pages = 1
    title = pdf_path.stem
    page_size = ""
    for line in res.stdout.splitlines():
        if line.startswith("Pages:"):
            try:
                pages = max(1, int(line.split(":", 1)[1].strip()))
            except ValueError:
                pass
        elif line.startswith("Title:"):
            t = line.split(":", 1)[1].strip()
            if t:
                title = t
        elif line.startswith("Page size:"):
            page_size = line.split(":", 1)[1].strip()
    return {
        "ok": True,
        "absPath": str(pdf_path),
        "title": title,
        "pages": pages,
        "pageSize": page_size,
        "sizeBytes": pdf_path.stat().st_size,
    }


def cmd_render(pdf_path: Path, page: int, dpi: int) -> dict:
    if not pdf_path.is_file():
        return {"ok": False, "error": f"PDF not found: {pdf_path}"}
    p = max(1, int(page))
    d = max(72, min(288, int(dpi)))
    cdir = _cache_dir_for_pdf(pdf_path)
    prefix = cdir / f"p{p}_d{d}"
    img_path = Path(f"{prefix}.jpg")
    if img_path.is_file():
        try:
            os.utime(img_path, None)
        except OSError:
            pass
    else:
        tmp_prefix = cdir / f"p{p}_d{d}.tmp.{os.getpid()}"
        tmp_jpg = Path(f"{tmp_prefix}.jpg")
        res, err = _run_pdf_tool(
            ["pdftoppm", "-jpeg", "-jpegopt", "quality=92", "-f", str(p), "-l", str(p), "-r", str(d), "-singlefile", str(pdf_path), str(tmp_prefix)],
            tool_name="pdftoppm",
            timeout=30,
            cleanup_path=tmp_jpg,
        )
        if res is None:
            return {"ok": False, "error": err}
        if res.returncode != 0 or not tmp_jpg.is_file():
            tmp_jpg.unlink(missing_ok=True)
            return {"ok": False, "error": res.stderr.strip() or "pdftoppm failed"}
        try:
            os.replace(tmp_jpg, img_path)
            os.utime(img_path, None)
        except OSError as exc:
            tmp_jpg.unlink(missing_ok=True)
            return {"ok": False, "error": f"Failed committing cached render: {exc}"}
        _prune_pdf_cache(_pdf_cache_root())
    return {
        "ok": True,
        "page": p,
        "dpi": d,
        "imagePath": str(img_path),
        "fileUrl": img_path.resolve().as_uri(),
    }


def cmd_extract_text(pdf_path: Path, page: int) -> dict:
    if not pdf_path.is_file():
        return {"ok": False, "error": f"PDF not found: {pdf_path}"}
    p = max(1, int(page))
    res, err = _run_pdf_tool(
        ["pdftotext", "-f", str(p), "-l", str(p), "-layout", str(pdf_path), "-"],
        tool_name="pdftotext",
        timeout=20,
    )
    if res is None:
        return {"ok": False, "error": err}
    if res.returncode != 0:
        return {"ok": False, "error": res.stderr.strip() or "pdftotext failed"}
    return {
        "ok": True,
        "page": p,
        "text": res.stdout,
    }


def _safe_resolve_inside_vault(vault: Path, rel_path: str) -> Path:
    v_canon = vault.resolve()
    candidate = (v_canon / rel_path.lstrip("/")).resolve()
    if candidate != v_canon and v_canon not in candidate.parents:
        raise ValueError(f"Path escapes vault: {rel_path}")
    return candidate


def cmd_capture_highlight(vault: Path, pdf_rel: str, page: int, quote: str, note_rel: str) -> dict:
    q = quote.strip()
    if not q:
        return {"ok": False, "error": "Highlight text is empty"}
    p = max(1, int(page))
    v_canon = vault.resolve()
    if note_rel.strip():
        target = _safe_resolve_inside_vault(v_canon, note_rel.strip())
    else:
        stem = Path(pdf_rel).stem
        safe_name = re.sub(r'[\\/:*?"<>|]+', "_", stem).strip() or "PDF Notes"
        folder = v_canon / "00_Capture"
        if not folder.is_dir():
            folder = v_canon
        target = _safe_resolve_inside_vault(v_canon, str((folder / f"{safe_name} - Highlights.md").relative_to(v_canon)))

    target.parent.mkdir(parents=True, exist_ok=True)
    quote_lines = "\n".join(f"> {line}" if line.strip() else ">" for line in q.splitlines())
    snippet = f"\n{quote_lines}\n— [[{pdf_rel}#page={p}]] (p. {p})\n"
    if target.is_file():
        existing = target.read_text(encoding="utf-8")
        new_text = existing.rstrip() + "\n" + snippet
    else:
        new_text = (
            f"---\ntags:\n  - literature\n  - pdf-highlight\nsource: \"[[{pdf_rel}]]\"\n---\n\n"
            f"# {target.stem}\n"
            + snippet
        )
    tmp = target.with_name(f".{target.name}.{os.getpid()}.tmp")
    tmp.write_text(new_text, encoding="utf-8")
    os.replace(tmp, target)
    return {
        "ok": True,
        "relPath": target.relative_to(v_canon).as_posix(),
        "page": p,
    }


def cmd_search(pdf_path: Path, query: str, max_hits: int = 40) -> dict:
    if not pdf_path.is_file():
        return {"ok": False, "error": f"PDF not found: {pdf_path}"}
    needle = query.strip()
    if len(needle) < 2:
        return {"ok": True, "query": needle, "matches": []}
    res, err = _run_pdf_tool(
        ["pdftotext", str(pdf_path), "-"],
        tool_name="pdftotext",
        timeout=30,
    )
    if res is None:
        return {"ok": False, "error": err}
    if res.returncode != 0:
        return {"ok": False, "error": res.stderr.strip() or "pdftotext failed"}
    needle_low = needle.lower()
    pages = res.stdout.split("\x0c")
    matches = []
    cap = max(1, min(100, int(max_hits)))
    for idx, page_text in enumerate(pages, 1):
        if len(matches) >= cap:
            break
        flat = " ".join(page_text.split())
        low = flat.lower()
        pos = low.find(needle_low)
        while pos != -1 and len(matches) < cap:
            start = max(0, pos - 48)
            end = min(len(flat), pos + len(needle) + 64)
            snippet = ("…" if start > 0 else "") + flat[start:end].strip() + ("…" if end < len(flat) else "")
            matches.append({"page": idx, "snippet": snippet})
            pos = low.find(needle_low, pos + max(1, len(needle)))
    return {
        "ok": True,
        "query": needle,
        "matches": matches,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_info = sub.add_parser("info")
    p_info.add_argument("--pdf", required=True)

    p_ren = sub.add_parser("render")
    p_ren.add_argument("--pdf", required=True)
    p_ren.add_argument("--page", type=int, default=1)
    p_ren.add_argument("--dpi", type=int, default=150)

    p_txt = sub.add_parser("extract-text")
    p_txt.add_argument("--pdf", required=True)
    p_txt.add_argument("--page", type=int, default=1)

    p_search = sub.add_parser("search")
    p_search.add_argument("--pdf", required=True)
    p_search.add_argument("--query", required=True)
    p_search.add_argument("--max-hits", type=int, default=40)

    p_cap = sub.add_parser("capture-highlight")
    p_cap.add_argument("--vault", required=True)
    p_cap.add_argument("--pdf-rel", required=True)
    p_cap.add_argument("--page", type=int, default=1)
    p_cap.add_argument("--quote", required=True)
    p_cap.add_argument("--note-rel", default="")

    args = parser.parse_args()
    try:
        if args.cmd == "info":
            out = cmd_info(Path(args.pdf))
        elif args.cmd == "render":
            out = cmd_render(Path(args.pdf), args.page, args.dpi)
        elif args.cmd == "extract-text":
            out = cmd_extract_text(Path(args.pdf), args.page)
        elif args.cmd == "search":
            out = cmd_search(Path(args.pdf), args.query, args.max_hits)
        elif args.cmd == "capture-highlight":
            out = cmd_capture_highlight(Path(args.vault), args.pdf_rel, args.page, args.quote, args.note_rel)
        else:
            out = {"ok": False, "error": f"Unknown subcommand: {args.cmd}"}
    except Exception as exc:
        out = {"ok": False, "error": str(exc)}

    print(json.dumps(out, ensure_ascii=False))
    return 0 if out.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
