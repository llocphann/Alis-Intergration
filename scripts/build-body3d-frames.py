#!/usr/bin/env python3
"""Build 60-frame WebP turntables, muscle polygons, and 3D measurement rings.

Invokes Blender 4.5.17 headless with scripts/blender/render_body3d.py for both
male and female CC0 base meshes, converts RGBA beauty PNGs to compact WebPs,
extracts cv2 contours + approxPolyDP muscle polygons from the ID passes, writes
male.json / female.json + SOURCE.md byte-identically into both plugins
(exercises_tracker and nexus), and renders visual contact sheets on dark/light
backgrounds for verification.
"""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BLENDER = Path.home() / ".cache/alis/tools/blender-4.5.17-linux-x64/blender"
DEFAULT_BUNDLE = Path.home() / ".cache/alis/tools/human-base-meshes/human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend"
RENDER_SCRIPT = ROOT / "scripts/blender/render_body3d.py"

DEST_DIRS = (
    ROOT / "plugins/exercises_tracker/modules/dashboard/components/body3d",
    ROOT / "plugins/nexus/modules/nexus/components/body3d",
)

SHEET_FRAMES = (0, 8, 15, 23, 30, 45)
DARK_BG = (0x1A, 0x1F, 0x1D)
LIGHT_BG = (0xF0, 0xEA, 0xF6)


def _extract_polygons_for_frame(
    id_png: Path,
    muscle_colors: dict[str, list[int]],
) -> dict[str, list[list[list[int]]]]:
    rgba = np.asarray(Image.open(id_png).convert("RGBA"))
    alpha_mask = rgba[..., 3] > 200
    rgb = rgba[..., :3].astype(np.int32)

    out: dict[str, list[list[list[int]]]] = {}
    for muscle_name in sorted(muscle_colors.keys()):
        target = np.array(muscle_colors[muscle_name], dtype=np.int32).reshape(1, 1, 3)
        dist_sq = np.sum((rgb - target) ** 2, axis=2)
        mask = ((dist_sq <= 40 * 40) & alpha_mask).astype(np.uint8) * 255
        if int(mask.sum()) == 0:
            continue
        contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        polys: list[list[list[int]]] = []
        for cnt in contours:
            area = cv2.contourArea(cnt)
            if area < 12.0:
                continue
            approx = cv2.approxPolyDP(cnt, 1.2, True)
            if len(approx) < 3:
                continue
            pts = [[int(pt[0][0]), int(pt[0][1])] for pt in approx]
            if len(pts) >= 3:
                polys.append(pts)
        if polys:
            out[muscle_name] = polys
    return out


def _convert_beauty_webp(src_png: Path, dst_webp: Path) -> None:
    with Image.open(src_png) as im:
        rgba = im.convert("RGBA")
        rgba.save(dst_webp, format="WEBP", quality=82, method=6)


def _project_ring(ring_pts: list[list[float]], yaw_deg: float, yaw_sign: int, ortho: dict) -> list[tuple[float, float, float]]:
    rad = math.radians(yaw_sign * yaw_deg)
    c = math.cos(rad)
    s = math.sin(rad)
    px_per_m = float(ortho["pxPerM"])
    cx_px = float(ortho["cxPx"])
    ground_y_px = float(ortho["groundYPx"])
    out: list[tuple[float, float, float]] = []
    for x, y, z in ring_pts:
        x_rot = x * c - y * s
        y_rot = x * s + y * c
        px = cx_px + x_rot * px_per_m
        py = ground_y_px - z * px_per_m
        # Front faces -Y -> y_rot < 0 is closer to viewer
        out.append((px, py, -y_rot))
    return out


def _render_contact_sheet(
    gender: str,
    meta: dict,
    frames_muscles: list[dict],
    webp_dir: Path,
    out_png: Path,
    bg_rgb: tuple[int, int, int],
) -> None:
    cols = len(SHEET_FRAMES)
    cw, ch = 360, 720
    pad = 16
    sheet_w = cols * cw + (cols + 1) * pad
    sheet_h = ch + pad * 2 + 28
    sheet = Image.new("RGB", (sheet_w, sheet_h), bg_rgb)
    draw = ImageDraw.Draw(sheet, "RGBA")

    highlight_colors = {
        "chest": (72, 185, 130, 140),
        "lats": (72, 155, 225, 140),
        "quadriceps": (235, 145, 70, 140),
    }

    rings = meta.get("rings", {})
    ortho = meta["ortho"]
    yaw_sign = int(meta["yawSign"])
    deg_per_frame = float(meta["degPerFrame"])

    for col_i, frame_idx in enumerate(SHEET_FRAMES):
        ox = pad + col_i * (cw + pad)
        oy = pad + 24

        webp_path = webp_dir / f"{gender}_{frame_idx:02d}.webp"
        if webp_path.is_file():
            with Image.open(webp_path) as fr:
                rgba = fr.convert("RGBA")
                sheet.paste(rgba, (ox, oy), rgba)

        # Draw sample muscle polygons at alpha ~0.55
        if frame_idx < len(frames_muscles):
            muscles = frames_muscles[frame_idx].get("muscles", {})
            for m_name, fill_rgba in highlight_colors.items():
                for poly in muscles.get(m_name, []):
                    pts = [(ox + p[0], oy + p[1]) for p in poly]
                    if len(pts) >= 3:
                        draw.polygon(pts, fill=fill_rgba, outline=(fill_rgba[0], fill_rgba[1], fill_rgba[2], 220))

        # Draw projected 3D rings
        yaw_deg = frame_idx * deg_per_frame
        ring_col = (110, 220, 175, 220) if sum(bg_rgb) < 380 else (35, 130, 90, 220)
        for zone_key, pts3d in rings.items():
            proj = _project_ring(pts3d, yaw_deg, yaw_sign, ortho)
            for idx_p in range(len(proj)):
                p0 = proj[idx_p]
                p1 = proj[(idx_p + 1) % len(proj)]
                if (p0[2] + p1[2]) * 0.5 >= -0.005 or idx_p % 2 == 0:
                    draw.line(
                        [(ox + p0[0], oy + p0[1]), (ox + p1[0], oy + p1[1])],
                        fill=ring_col,
                        width=2 if (p0[2] + p1[2]) >= 0 else 1,
                    )

        txt_col = (225, 232, 230) if sum(bg_rgb) < 380 else (30, 35, 40)
        draw.text((ox + 12, pad), f"{gender} f={frame_idx:02d} ({int(round(yaw_deg))} deg)", fill=txt_col)

    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png)


def _source_markdown(frames: int, samples: int, bundle_path: Path) -> str:
    return (
        "# 3D Body Turntable Assets\n\n"
        "- **Asset Source:** Blender Studio Human Base Meshes v1.4.1 (`GEO-body_male_realistic`, `GEO-body_female_realistic` + eye meshes)\n"
        "- **License:** CC0 1.0 Public Domain (`README Important Info` inside `human_base_meshes_bundle.blend`)\n"
        "- **Download URL:** <https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip>\n"
        f"- **Renderer:** Blender 4.5.17 LTS (`Cycles CPU`, {samples} samples, OpenImageDenoise, transparent film, `Standard` view transform, `0.62` gray matte clay roughness `0.55` with crevice AO, 3-point soft area lighting, ortho `360x720`, `{frames}` frames x `{360 // frames}°`)\n"
        "- **Regeneration Command:**\n"
        "  ```bash\n"
        "  /home/llocphann/.local/share/alis/wallfx-venv/venv/bin/python scripts/build-body3d-frames.py \\\n"
        f"    --bundle {bundle_path} --frames {frames} --samples {samples}\n"
        "  ```\n"
    )


def build_gender(
    gender: str,
    blender_bin: Path,
    bundle_path: Path,
    work_dir: Path,
    stage_dir: Path,
    sheet_dir: Path,
    frames: int,
    samples: int,
    threads: int,
    skip_render: bool,
    resume: bool,
) -> None:
    gender_work = work_dir / gender
    if not skip_render:
        if gender_work.exists() and not resume:
            shutil.rmtree(gender_work)
        gender_work.mkdir(parents=True, exist_ok=True)
        cmd = [
            str(blender_bin),
            "--background",
            str(bundle_path),
            "--python",
            str(RENDER_SCRIPT),
            "--",
            "--gender",
            gender,
            "--out",
            str(gender_work),
            "--frames",
            str(frames),
            "--samples",
            str(samples),
            "--threads",
            str(threads),
        ]
        if resume:
            cmd.append("--skip-existing")
        print(f"RENDER_START gender={gender} frames={frames} samples={samples} threads={threads} resume={resume}", flush=True)
        proc = subprocess.run(cmd, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"Blender render_body3d failed for {gender} with code {proc.returncode}")

    meta = json.loads((gender_work / f"{gender}_meta.json").read_text(encoding="utf-8"))
    beauty_dir = gender_work / "beauty"
    id_dir = gender_work / "id"

    frames_data: list[dict] = []
    for i in range(frames):
        beauty_png = beauty_dir / f"{gender}_{i:02d}.png"
        id_png = id_dir / f"{gender}_{i:02d}.png"
        if not beauty_png.is_file() or not id_png.is_file():
            raise FileNotFoundError(f"Missing rendered frame {i} for {gender}: {beauty_png} / {id_png}")
        _convert_beauty_webp(beauty_png, stage_dir / f"{gender}_{i:02d}.webp")
        polys = _extract_polygons_for_frame(id_png, meta["muscleColors"])
        frames_data.append({"muscles": polys})

    out_json = {
        "version": 1,
        "gender": gender,
        "frameCount": int(frames),
        "degPerFrame": float(meta["degPerFrame"]),
        "yawSign": int(meta["yawSign"]),
        "imageSize": meta["imageSize"],
        "ortho": meta["ortho"],
        "frames": frames_data,
        "rings": meta["rings"],
    }
    json_path = stage_dir / f"{gender}.json"
    json_path.write_text(json.dumps(out_json, separators=(",", ":")) + "\n", encoding="utf-8")
    print(
        f"BUILT_GENDER gender={gender} json_kb={json_path.stat().st_size / 1024:.1f} frames={len(frames_data)} rings={len(meta['rings'])}",
        flush=True,
    )

    _render_contact_sheet(gender, meta, frames_data, stage_dir, sheet_dir / f"{gender}_dark_sheet.png", DARK_BG)
    _render_contact_sheet(gender, meta, frames_data, stage_dir, sheet_dir / f"{gender}_light_sheet.png", LIGHT_BG)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", type=Path, default=DEFAULT_BLENDER)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_body3d_render"))
    parser.add_argument("--sheet-dir", type=Path, default=Path("/tmp/alis_body3d_sheets"))
    parser.add_argument("--frames", type=int, default=60)
    parser.add_argument("--samples", type=int, default=48)
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--skip-render", action="store_true", help="Reuse existing PNGs in --work-dir")
    parser.add_argument("--resume", action="store_true", help="Preserve existing PNGs and skip rendered frames")
    args = parser.parse_args()

    blender_bin = args.blender.expanduser().resolve()
    bundle_path = args.bundle.expanduser().resolve()
    work_dir = args.work_dir.expanduser().resolve()
    sheet_dir = args.sheet_dir.expanduser().resolve()

    if not args.skip_render:
        if not blender_bin.is_file():
            print(f"ERROR: Blender binary missing: {blender_bin}", file=sys.stderr)
            return 1
        if not bundle_path.is_file():
            print(f"ERROR: Human Base Meshes bundle missing: {bundle_path}", file=sys.stderr)
            return 1

    with tempfile.TemporaryDirectory(prefix="alis-body3d-stage-") as tmp:
        stage_dir = Path(tmp) / "body3d"
        stage_dir.mkdir(parents=True, exist_ok=True)
        for gender in ("male", "female"):
            build_gender(
                gender,
                blender_bin,
                bundle_path,
                work_dir,
                stage_dir,
                sheet_dir,
                args.frames,
                args.samples,
                args.threads,
                args.skip_render,
                args.resume,
            )
        (stage_dir / "SOURCE.md").write_text(_source_markdown(args.frames, args.samples, bundle_path), encoding="utf-8")

        total_bytes = sum(p.stat().st_size for p in stage_dir.iterdir() if p.is_file())
        file_count = len(list(stage_dir.iterdir()))
        print(f"STAGE_READY files={file_count} total_mb={total_bytes / (1024 * 1024):.2f}", flush=True)

        # Mirror byte-identical outputs atomically into both plugins
        for dst_dir in DEST_DIRS:
            if dst_dir.exists():
                shutil.rmtree(dst_dir)
            shutil.copytree(stage_dir, dst_dir)
            print(f"SYNCED_BODY3D dst={dst_dir}", flush=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
