#!/usr/bin/env python3
"""Offline AI background cutout pipeline for backed-up Vault exercise GIFs/WebPs.

Restores real-person exercise demos from backup onto a flat #161920 background using
the local pre-cached rembg `birefnet-general-lite` ONNX model (strictly offline:
verifies the local ONNX file exists before creating a session and never downloads).
Writes atomic <id>.gif, 520x347 <id>-preview.webp, and <id>.anchors.json sidecars
with quality gates that preserve the original photo when cutout quality drops.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ProcessPoolExecutor, as_completed
from datetime import datetime, timezone
import json
import multiprocessing
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time

import numpy as np
from PIL import Image, ImageFilter, ImageOps, ImageSequence

DEFAULT_BACKUP_MEDIA_DIR = Path(
    "/home/llocphann/.local/share/alis-intergration/backups/vault-exercises-media-20261205-215238/media"
)
DEFAULT_VAULT_EX_DIR = Path(
    "/home/llocphann/Shared_Documents/Obsidian-Vault/20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises"
)
DEFAULT_MODEL_DIR = Path("/home/llocphann/.local/share/alis/wallfx-venv/models")
DEFAULT_PROGRESS_FILE = Path.home() / ".local/state/alis-intergration/vault-demo-cutout/progress.json"

BG_RGB = (22, 25, 32)  # #161920
PREVIEW_SIZE = (520, 347)

_SESSION = None


def _expected_model_file(model_dir: Path) -> Path:
    return model_dir / "models" / "birefnet-general-lite" / "birefnet-general-lite.onnx"


def _verify_offline_model(model_dir: Path) -> Path:
    model_file = _expected_model_file(model_dir)
    if not model_file.is_file() or model_file.stat().st_size < 10_000_000:
        raise FileNotFoundError(
            f"Offline rembg model missing or incomplete (refusing to download): {model_file}"
        )
    os.environ["U2NET_HOME"] = str(model_dir)
    from rembg.sessions.birefnet_general_lite import BiRefNetSessionGeneralLite

    resolved = BiRefNetSessionGeneralLite.resolve_existing("birefnet-general-lite.onnx")
    if not resolved or not Path(resolved).is_file():
        raise FileNotFoundError(
            f"rembg could not resolve local birefnet-general-lite.onnx under U2NET_HOME={model_dir}"
        )
    return Path(resolved)


def _get_session(model_dir: Path, threads: int):
    global _SESSION
    if _SESSION is not None:
        return _SESSION
    _verify_offline_model(model_dir)
    import onnxruntime as ort
    from rembg import new_session

    sess_opts = ort.SessionOptions()
    sess_opts.intra_op_num_threads = max(1, int(threads))
    sess_opts.inter_op_num_threads = 1
    sess_opts.enable_cpu_mem_arena = False
    sess_opts.enable_mem_pattern = False
    _SESSION = new_session(
        "birefnet-general-lite",
        providers=["CPUExecutionProvider"],
        sess_opts=sess_opts,
    )
    return _SESSION


def _atomic_write_bytes(dest: Path, writer_fn) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-cutout-", suffix=dest.suffix, dir=str(dest.parent))
    os.close(fd)
    tmp_path = Path(tmp_name)
    try:
        writer_fn(tmp_path)
        os.replace(tmp_path, dest)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def _atomic_write_json(dest: Path, data: dict) -> None:
    payload = json.dumps(data, indent=2, sort_keys=True) + "\n"
    _atomic_write_bytes(dest, lambda p: p.write_text(payload, encoding="utf-8"))


def _refine_alpha_and_composite(rgb_img: Image.Image, raw_mask: Image.Image) -> tuple[Image.Image, np.ndarray]:
    """Smooth matte edge by ~1px, decontaminate bright halo fringes, composite onto #161920."""
    mask_l = raw_mask.convert("L")
    if mask_l.size != rgb_img.size:
        mask_l = mask_l.resize(rgb_img.size, Image.Resampling.BILINEAR)

    raw_np = np.asarray(mask_l, dtype=np.float32) / 255.0
    blurred_l = mask_l.filter(ImageFilter.GaussianBlur(radius=0.8))
    blur_np = np.asarray(blurred_l, dtype=np.float32) / 255.0

    # Keep interior solid while applying a gentle 1px feather only along the transition band
    edge_band = (raw_np > 0.04) & (raw_np < 0.94)
    alpha = np.where(edge_band, blur_np, raw_np)
    alpha = np.clip((alpha - 0.05) / 0.92, 0.0, 1.0)

    fg_rgb = np.asarray(rgb_img, dtype=np.float32)
    # Slightly suppress washed white fringes in semi-transparent transition pixels
    rim = (alpha > 0.02) & (alpha < 0.72)
    luma = fg_rgb.mean(axis=2, keepdims=True)
    defringe = np.where(rim[..., None] & (luma > 185.0), fg_rgb * 0.72, fg_rgb)

    bg = np.array(BG_RGB, dtype=np.float32).reshape(1, 1, 3)
    comp = defringe * alpha[..., None] + bg * (1.0 - alpha[..., None])
    comp_u8 = np.clip(np.rint(comp), 0, 255).astype(np.uint8)
    return Image.fromarray(comp_u8, mode="RGB"), (alpha * 255.0).astype(np.uint8)


def _bbox_from_alpha(alpha_u8: np.ndarray) -> tuple[float, float, float, float, float]:
    h, w = alpha_u8.shape
    fg = alpha_u8 >= 110
    ratio = float(fg.mean())
    ys, xs = np.where(fg)
    if ys.size == 0 or xs.size == 0:
        return ratio, 0.0, 0.0, 0.0, 0.0
    x0 = float(xs.min()) / float(w)
    x1 = float(xs.max() + 1) / float(w)
    y0 = float(ys.min()) / float(h)
    y1 = float(ys.max() + 1) / float(h)
    return ratio, x0, y0, x1, y1


def _evaluate_quality_gate(frame_stats: list[tuple[float, float, float, float, float]]) -> tuple[bool, str]:
    if not frame_stats:
        return False, "no_frames"
    ratios = []
    b_widths = []
    for ratio, x0, y0, x1, y1 in frame_stats:
        bh = y1 - y0
        bw = x1 - x0
        if ratio < 0.04 or ratio > 0.85:
            return False, f"fg_ratio_out_of_range:{ratio:.3f}"
        if bh < 0.15 or bw < 0.08:
            return False, f"bbox_too_small:{bw:.3f}x{bh:.3f}"
        ratios.append(ratio)
        b_widths.append(bw)
    if len(ratios) >= 2:
        r_ratio = max(ratios) / max(1e-6, min(ratios))
        if r_ratio > 2.2:
            return False, f"ratio_jump:{r_ratio:.2f}"
        if min(b_widths) < 0.15 and (max(b_widths) - min(b_widths)) > 0.45:
            return False, "equipment_width_drop"
    return True, "ok"


def _slice_centroid(fg_mask: np.ndarray, x0: float, y0: float, x1: float, y1: float, y_a: float, y_b: float, bias_x: float = 0.0) -> list[float]:
    h, w = fg_mask.shape
    ya_px = max(0, min(h - 1, int(round((y0 + (y1 - y0) * y_a) * h))))
    yb_px = max(ya_px + 1, min(h, int(round((y0 + (y1 - y0) * y_b) * h))))
    band = fg_mask[ya_px:yb_px, :]
    ys, xs = np.where(band)
    if xs.size == 0:
        cx = (x0 + x1) * 0.5 + bias_x * (x1 - x0)
        cy = y0 + (y1 - y0) * ((y_a + y_b) * 0.5)
        return [round(float(np.clip(cx, 0.06, 0.94)), 4), round(float(np.clip(cy, 0.06, 0.94)), 4)]
    cx = float(xs.mean()) / float(w)
    if abs(bias_x) > 1e-3:
        spread = max(0.04, float(xs.std()) / float(w))
        cx += bias_x * min(0.14, spread * 1.1)
    cy = (float(ya_px) + float(ys.mean())) / float(h)
    return [round(float(np.clip(cx, 0.05, 0.95)), 4), round(float(np.clip(cy, 0.05, 0.95)), 4)]


def _compute_motion_arrow(
    frames_rgb: list[np.ndarray],
    alphas: list[np.ndarray] | None,
    bbox: tuple[float, float, float, float],
) -> dict | None:
    if len(frames_rgb) < 2:
        return None
    f0 = frames_rgb[0].astype(np.float32)
    f1 = frames_rgb[len(frames_rgb) // 2 if len(frames_rgb) > 2 else 1].astype(np.float32)
    diff = np.mean(np.abs(f1 - f0), axis=2)
    h, w = diff.shape

    x0, y0, x1, y1 = bbox
    roi = np.zeros((h, w), dtype=bool)
    roi[
        max(0, int(y0 * h)) : min(h, int(y1 * h) + 1),
        max(0, int(x0 * w)) : min(w, int(x1 * w) + 1),
    ] = True
    masked_diff = diff * roi
    if float(masked_diff.max()) < 18.0:
        return None

    if alphas and len(alphas) >= 2:
        fg0 = (alphas[0] >= 110) & roi
        fg1 = (alphas[len(alphas) // 2 if len(alphas) > 2 else 1] >= 110) & roi
        pure0 = fg0 & ~fg1
        pure1 = fg1 & ~fg0
        if pure0.sum() >= 60 and pure1.sum() >= 60:
            y0s, x0s = np.where(pure0)
            y1s, x1s = np.where(pure1)
            p_from = [round(float(x0s.mean() / w), 4), round(float(y0s.mean() / h), 4)]
            p_to = [round(float(x1s.mean() / w), 4), round(float(y1s.mean() / h), 4)]
            dist = ((p_to[0] - p_from[0]) ** 2 + (p_to[1] - p_from[1]) ** 2) ** 0.5
            if dist >= 0.035:
                return {"from": p_from, "to": p_to}

    thresh = max(18.0, float(np.percentile(masked_diff[roi], 90))) if roi.any() else 20.0
    hot = masked_diff >= thresh
    if int(hot.sum()) < 24:
        return None

    # Fallback: contrast weighted energy center in frame 0 vs frame 1 inside hot ROI
    g0 = np.mean(f0, axis=2)
    g1 = np.mean(f1, axis=2)
    score0 = np.maximum(0.0, np.abs(g0 - np.median(g0[roi])) * hot)
    score1 = np.maximum(0.0, np.abs(g1 - np.median(g1[roi])) * hot)
    s0 = float(score0.sum())
    s1 = float(score1.sum())
    if s0 <= 1e-3 or s1 <= 1e-3:
        return None
    yy, xx = np.mgrid[0:h, 0:w]
    p_from = [round(float((score0 * xx).sum() / (s0 * w)), 4), round(float((score0 * yy).sum() / (s0 * h)), 4)]
    p_to = [round(float((score1 * xx).sum() / (s1 * w)), 4), round(float((score1 * yy).sum() / (s1 * h)), 4)]
    dist = ((p_to[0] - p_from[0]) ** 2 + (p_to[1] - p_from[1]) ** 2) ** 0.5
    if dist < 0.035:
        return None
    return {"from": p_from, "to": p_to}


def _build_anchors_payload(
    ex_id: str,
    status: str,
    size: tuple[int, int],
    frames_rgb: list[np.ndarray],
    alphas: list[np.ndarray] | None,
    frame_stats: list[tuple[float, float, float, float, float]] | None,
) -> dict:
    w, h = size
    if status == "cutout" and alphas and frame_stats:
        xs0 = [s[1] for s in frame_stats if s[3] > s[1]]
        ys0 = [s[2] for s in frame_stats if s[4] > s[2]]
        xs1 = [s[3] for s in frame_stats if s[3] > s[1]]
        ys1 = [s[4] for s in frame_stats if s[4] > s[2]]
        bbox = (
            max(0.02, min(xs0) if xs0 else 0.18),
            max(0.02, min(ys0) if ys0 else 0.08),
            min(0.98, max(xs1) if xs1 else 0.82),
            min(0.98, max(ys1) if ys1 else 0.92),
        )
        union_fg = np.zeros_like(alphas[0], dtype=bool)
        for a in alphas:
            union_fg |= a >= 110
    else:
        bbox = (0.18, 0.08, 0.82, 0.92)
        union_fg = np.zeros((h, w), dtype=bool)

    x0, y0, x1, y1 = bbox
    anchors = {
        "head": _slice_centroid(union_fg, x0, y0, x1, y1, 0.02, 0.14),
        "neck": _slice_centroid(union_fg, x0, y0, x1, y1, 0.13, 0.19),
        "shoulder": _slice_centroid(union_fg, x0, y0, x1, y1, 0.18, 0.30, bias_x=-0.45),
        "chest": _slice_centroid(union_fg, x0, y0, x1, y1, 0.24, 0.38),
        "elbow": _slice_centroid(union_fg, x0, y0, x1, y1, 0.32, 0.48, bias_x=0.55),
        "hand": _slice_centroid(union_fg, x0, y0, x1, y1, 0.36, 0.56, bias_x=0.75),
        "hip": _slice_centroid(union_fg, x0, y0, x1, y1, 0.46, 0.60),
        "knee": _slice_centroid(union_fg, x0, y0, x1, y1, 0.63, 0.79, bias_x=-0.25),
        "foot": _slice_centroid(union_fg, x0, y0, x1, y1, 0.84, 0.97, bias_x=0.20),
    }
    arrow = _compute_motion_arrow(frames_rgb, alphas if status == "cutout" else None, bbox)
    return {
        "version": 1,
        "id": ex_id,
        "status": status,
        "size": [int(w), int(h)],
        "subjectBbox": [round(v, 4) for v in bbox],
        "anchors": anchors,
        "motionArrow": arrow,
    }


def _fit_preview_rgb(frame_rgb: Image.Image) -> Image.Image:
    return ImageOps.pad(frame_rgb, PREVIEW_SIZE, method=Image.Resampling.LANCZOS, color=BG_RGB)


def _read_mem_available_kib() -> int:
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("MemAvailable:"):
                return int(line.split()[1])
    except Exception:
        pass
    return 16 * 1024 * 1024


def _wait_for_memory_headroom(min_gib: float = 6.0, max_wait_s: int = 600) -> None:
    min_kib = int(min_gib * 1024 * 1024)
    waited = 0
    while _read_mem_available_kib() < min_kib:
        if waited >= max_wait_s:
            raise RuntimeError("low memory")
        time.sleep(5)
        waited += 5


def process_one_exercise(
    ex_id: str,
    src_gif: Path,
    src_webp: Path,
    dst_dir: Path,
    model_dir: Path,
    threads: int,
    dry_run: bool,
) -> dict:
    _wait_for_memory_headroom(min_gib=6.0, max_wait_s=600)
    t0 = time.monotonic()
    from rembg import remove

    session = _get_session(model_dir, threads)

    orig_frames_rgba: list[Image.Image] = []
    durations: list[int] = []
    loop = 0
    with Image.open(src_gif) as im:
        loop = int(im.info.get("loop", 0) or 0)
        for frame in ImageSequence.Iterator(im):
            rgba = frame.convert("RGBA")
            # Composite any transparent original against BG_RGB cleanly
            bg_layer = Image.new("RGBA", rgba.size, BG_RGB + (255,))
            merged = Image.alpha_composite(bg_layer, rgba).convert("RGB")
            orig_frames_rgba.append(merged)
            dur = int(frame.info.get("duration", im.info.get("duration", 500)) or 500)
            durations.append(max(40, dur))

    if not orig_frames_rgba:
        raise RuntimeError(f"Empty GIF: {src_gif}")

    w, h = orig_frames_rgba[0].size
    comp_frames: list[Image.Image] = []
    alphas: list[np.ndarray] = []
    frame_stats: list[tuple[float, float, float, float, float]] = []

    for rgb_frame in orig_frames_rgba:
        raw_mask = remove(rgb_frame, session=session, only_mask=True)
        comp_rgb, alpha_u8 = _refine_alpha_and_composite(rgb_frame, raw_mask)
        comp_frames.append(comp_rgb)
        alphas.append(alpha_u8)
        frame_stats.append(_bbox_from_alpha(alpha_u8))

    gate_ok, gate_reason = _evaluate_quality_gate(frame_stats)
    status = "cutout" if gate_ok else "kept_original"
    frames_np = [np.asarray(fr) for fr in (comp_frames if gate_ok else orig_frames_rgba)]
    anchors_payload = _build_anchors_payload(
        ex_id,
        status,
        (w, h),
        frames_np,
        alphas if gate_ok else None,
        frame_stats if gate_ok else None,
    )

    dst_gif = dst_dir / f"{ex_id}.gif"
    dst_webp = dst_dir / f"{ex_id}-preview.webp"
    dst_anchors = dst_dir / f"{ex_id}.anchors.json"

    if not dry_run:
        if gate_ok:
            pal_frames = [
                fr.quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.FLOYDSTEINBERG)
                for fr in comp_frames
            ]
            _atomic_write_bytes(
                dst_gif,
                lambda p: pal_frames[0].save(
                    p,
                    format="GIF",
                    save_all=True,
                    append_images=pal_frames[1:],
                    duration=durations if len(durations) == len(pal_frames) else 500,
                    loop=loop,
                    optimize=True,
                ),
            )
            peak_idx = len(comp_frames) // 2 if len(comp_frames) > 2 else 0
            preview_img = _fit_preview_rgb(comp_frames[peak_idx])
            _atomic_write_bytes(
                dst_webp,
                lambda p: preview_img.save(p, format="WEBP", quality=88, method=4),
            )
        else:
            # Copy pristine backup files verbatim
            _atomic_write_bytes(dst_gif, lambda p: shutil.copyfile(src_gif, p))
            if src_webp.is_file():
                _atomic_write_bytes(dst_webp, lambda p: shutil.copyfile(src_webp, p))
            else:
                preview_img = _fit_preview_rgb(orig_frames_rgba[0])
                _atomic_write_bytes(
                    dst_webp,
                    lambda p: preview_img.save(p, format="WEBP", quality=88, method=4),
                )

        _atomic_write_json(dst_anchors, anchors_payload)

    elapsed_ms = int(round((time.monotonic() - t0) * 1000))
    return {
        "id": ex_id,
        "status": status,
        "reason": gate_reason,
        "frames": len(orig_frames_rgba),
        "size": [w, h],
        "fg_ratios": [round(s[0], 4) for s in frame_stats],
        "hasMotionArrow": anchors_payload["motionArrow"] is not None,
        "elapsed_ms": elapsed_ms,
    }


def _discover_backup_exercises(backup_media_dir: Path, only_ids: set[str] | None, limit: int) -> list[tuple[str, Path, Path]]:
    items: list[tuple[str, Path, Path]] = []
    for sub in sorted(backup_media_dir.iterdir()):
        if not sub.is_dir():
            continue
        ex_id = sub.name
        if only_ids is not None and ex_id not in only_ids:
            continue
        gif = sub / f"{ex_id}.gif"
        if not gif.is_file():
            continue
        webp = sub / f"{ex_id}-preview.webp"
        items.append((ex_id, gif, webp))
    if limit > 0:
        items = items[:limit]
    return items


def _load_progress(path: Path) -> dict:
    if path.is_file():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("entries"), dict):
                return data
        except Exception:
            pass
    return {
        "version": 1,
        "model": "birefnet-general-lite",
        "startedAt": datetime.now(timezone.utc).isoformat(),
        "updatedAt": "",
        "counts": {"total": 0, "done": 0, "cutout": 0, "kept_original": 0, "failed": 0},
        "entries": {},
    }


def _save_progress(path: Path, progress: dict, total_expected: int) -> None:
    entries = progress.get("entries", {})
    cutout = sum(1 for v in entries.values() if isinstance(v, dict) and v.get("status") == "cutout")
    kept = sum(1 for v in entries.values() if isinstance(v, dict) and v.get("status") == "kept_original")
    failed = sum(1 for v in entries.values() if isinstance(v, dict) and v.get("status") == "failed")
    progress["updatedAt"] = datetime.now(timezone.utc).isoformat()
    progress["counts"] = {
        "total": total_expected,
        "done": cutout + kept,
        "cutout": cutout,
        "kept_original": kept,
        "failed": failed,
    }
    _atomic_write_json(path, progress)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backup-media-dir", type=Path, default=DEFAULT_BACKUP_MEDIA_DIR)
    parser.add_argument("--vault-ex-dir", type=Path, default=DEFAULT_VAULT_EX_DIR)
    parser.add_argument("--model-dir", type=Path, default=DEFAULT_MODEL_DIR)
    parser.add_argument("--progress-file", type=Path, default=DEFAULT_PROGRESS_FILE)
    parser.add_argument("--only", type=str, default="", help="Comma-separated list of exercise IDs to process")
    parser.add_argument("--limit", type=int, default=0, help="Max number of exercises to process")
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--threads", type=int, default=4, help="ONNX intra-op CPU threads per worker")
    parser.add_argument("--force", action="store_true", help="Re-process even if present in progress.json")
    parser.add_argument("--dry-run", action="store_true", help="Evaluate cutout quality without writing Vault media")
    args = parser.parse_args()

    backup_media_dir = args.backup_media_dir.expanduser().resolve()
    vault_ex_dir = args.vault_ex_dir.expanduser().resolve()
    model_dir = args.model_dir.expanduser().resolve()
    progress_file = args.progress_file.expanduser().resolve()

    if not backup_media_dir.is_dir():
        print(f"ERROR: Backup media directory missing: {backup_media_dir}", file=sys.stderr)
        return 1
    if not vault_ex_dir.is_dir():
        print(f"ERROR: Vault exercises directory missing: {vault_ex_dir}", file=sys.stderr)
        return 1

    try:
        resolved_model = _verify_offline_model(model_dir)
        print(f"OFFLINE_MODEL_OK path={resolved_model}", flush=True)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    only_ids = {s.strip() for s in args.only.split(",") if s.strip()} if args.only.strip() else None
    all_items = _discover_backup_exercises(backup_media_dir, only_ids, args.limit)
    progress = _load_progress(progress_file)

    pending: list[tuple[str, Path, Path]] = []
    for ex_id, gif, webp in all_items:
        prev = progress["entries"].get(ex_id)
        if (
            not args.force
            and not args.dry_run
            and isinstance(prev, dict)
            and prev.get("status") in ("cutout", "kept_original")
            and (vault_ex_dir / ex_id / f"{ex_id}.anchors.json").is_file()
        ):
            continue
        pending.append((ex_id, gif, webp))

    print(
        f"CUTOUT_START total={len(all_items)} pending={len(pending)} dry_run={args.dry_run} workers={args.workers} threads={args.threads}",
        flush=True,
    )
    if not pending:
        if not args.dry_run:
            _save_progress(progress_file, progress, len(all_items))
        return 0

    processed = 0
    if args.workers <= 0:
        for ex_id, gif, webp in pending:
            try:
                res = process_one_exercise(ex_id, gif, webp, vault_ex_dir / ex_id, model_dir, args.threads, args.dry_run)
                if not args.dry_run:
                    progress["entries"][ex_id] = res
                print(
                    f"[{processed + 1}/{len(pending)}] {ex_id} status={res['status']} reason={res['reason']} ratios={res['fg_ratios']} ms={res['elapsed_ms']}",
                    flush=True,
                )
            except Exception as exc:
                if not args.dry_run:
                    progress["entries"][ex_id] = {"id": ex_id, "status": "failed", "reason": str(exc)}
                print(f"[{processed + 1}/{len(pending)}] {ex_id} FAILED: {exc}", file=sys.stderr, flush=True)
            processed += 1
            if not args.dry_run:
                _save_progress(progress_file, progress, len(all_items))
    else:
        with ProcessPoolExecutor(
            max_workers=args.workers,
            mp_context=multiprocessing.get_context("spawn"),
            max_tasks_per_child=8,
        ) as pool:
            futs = {
                pool.submit(
                    process_one_exercise,
                    ex_id,
                    gif,
                    webp,
                    vault_ex_dir / ex_id,
                    model_dir,
                    args.threads,
                    args.dry_run,
                ): ex_id
                for ex_id, gif, webp in pending
            }
            for fut in as_completed(futs):
                ex_id = futs[fut]
                try:
                    res = fut.result()
                    if not args.dry_run:
                        progress["entries"][ex_id] = res
                    print(
                        f"[{processed + 1}/{len(pending)}] {ex_id} status={res['status']} reason={res['reason']} ratios={res['fg_ratios']} ms={res['elapsed_ms']}",
                        flush=True,
                    )
                except Exception as exc:
                    if not args.dry_run:
                        progress["entries"][ex_id] = {"id": ex_id, "status": "failed", "reason": str(exc)}
                    print(f"[{processed + 1}/{len(pending)}] {ex_id} FAILED: {exc}", file=sys.stderr, flush=True)
                processed += 1
                if not args.dry_run:
                    _save_progress(progress_file, progress, len(all_items))

    if not args.dry_run:
        _save_progress(progress_file, progress, len(all_items))
    print(f"CUTOUT_FINISHED processed={processed} counts={progress.get('counts')}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
