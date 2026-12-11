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
MASK_STEP = 12
MASK_GRID = (10, 6)
MASK_TILE_SIZE = (180, 360)
BEAUTY_GRID = (5, 3)
BEAUTY_TILE_SIZE = (360, 720)
FRAMES_PER_SHEET = 15
IDLE_GRID = (10, 5)
IDLE_FRAMES = 50
IDLE_YAW_DEG = 24.0
IDLE_FRAME_MS = 55


def _extract_polygons_and_mask(
    id_png: Path,
    muscle_colors: dict[str, list[int]],
    mask_order: list[str],
) -> tuple[dict[str, list[list[list[int]]]], np.ndarray]:
    rgba = np.asarray(Image.open(id_png).convert("RGBA"))
    alpha_mask = rgba[..., 3] > 200
    rgb = rgba[..., :3].astype(np.int32)
    mask_arr = np.zeros(rgba.shape[:2], dtype=np.uint8)
    best_dist = np.full(rgba.shape[:2], 40 * 40 + 1, dtype=np.int32)

    out: dict[str, list[list[list[int]]]] = {}
    for m_idx, muscle_name in enumerate(mask_order):
        target = np.array(muscle_colors[muscle_name], dtype=np.int32).reshape(1, 1, 3)
        dist_sq = np.sum((rgb - target) ** 2, axis=2)
        hit = (dist_sq <= 40 * 40) & alpha_mask
        closer = hit & (dist_sq < best_dist)
        mask_arr[closer] = (m_idx + 1) * MASK_STEP
        best_dist[closer] = dist_sq[closer]
        mask = hit.astype(np.uint8) * 255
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

    tile_w, tile_h = MASK_TILE_SIZE
    mask_tile = cv2.resize(mask_arr, (tile_w, tile_h), interpolation=cv2.INTER_NEAREST)
    return out, mask_tile


def _load_beauty_rgba(src_png: Path) -> Image.Image:
    with Image.open(src_png) as im:
        return im.convert("RGBA")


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
    sheet_cache: dict[int, Image.Image] = {}

    for col_i, frame_idx in enumerate(SHEET_FRAMES):
        ox = pad + col_i * (cw + pad)
        oy = pad + 24

        single_path = webp_dir / f"{gender}_{frame_idx:02d}.webp"
        if single_path.is_file():
            with Image.open(single_path) as fr:
                rgba = fr.convert("RGBA")
                sheet.paste(rgba, (ox, oy), rgba)
        else:
            s_idx = frame_idx // FRAMES_PER_SHEET
            sheet_path = webp_dir / f"{gender}_beauty_{s_idx}.webp"
            if sheet_path.is_file():
                if s_idx not in sheet_cache:
                    sheet_cache[s_idx] = Image.open(sheet_path).convert("RGBA")
                local_j = frame_idx % FRAMES_PER_SHEET
                bc = local_j % BEAUTY_GRID[0]
                br = local_j // BEAUTY_GRID[0]
                tile = sheet_cache[s_idx].crop((bc * cw, br * ch, (bc + 1) * cw, (br + 1) * ch))
                sheet.paste(tile, (ox, oy), tile)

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
    id_only: bool = False,
    beauty_only: bool = False,
    engine: str = "eevee",
    idle_frames: int = IDLE_FRAMES,
    idle_only: bool = False,
) -> None:
    gender_work = work_dir / gender
    if not skip_render:
        if gender_work.exists() and not resume and not idle_only:
            shutil.rmtree(gender_work)
        if idle_only and not resume:
            for sub in ("idle_beauty", "idle_id"):
                sub_dir = gender_work / sub
                if sub_dir.exists():
                    shutil.rmtree(sub_dir)
        gender_work.mkdir(parents=True, exist_ok=True)
        cmd = [
            str(blender_bin),
            "--background",
            "--factory-startup",
            str(bundle_path),
            "--python",
            str(RENDER_SCRIPT),
            "--",
            "--gender",
            gender,
            "--bundle",
            str(bundle_path),
            "--out",
            str(gender_work),
            "--frames",
            str(frames),
            "--idle-frames",
            str(idle_frames),
            "--idle-yaw",
            str(IDLE_YAW_DEG),
            "--engine",
            engine,
            "--samples",
            str(samples),
            "--threads",
            str(threads),
        ]
        if resume:
            cmd.append("--skip-existing")
        if id_only:
            cmd.append("--skip-beauty")
        if beauty_only:
            cmd.append("--skip-id")
        if idle_only:
            cmd.append("--idle-only")
        print(
            f"RENDER_START gender={gender} frames={frames} idle_frames={idle_frames} idle_only={idle_only} engine={engine} samples={samples} threads={threads} "
            f"resume={resume} id_only={id_only} beauty_only={beauty_only}",
            flush=True,
        )
        proc = subprocess.run(cmd, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"Blender render_body3d failed for {gender} with code {proc.returncode}")

    meta = json.loads((gender_work / f"{gender}_meta.json").read_text(encoding="utf-8"))
    mask_order = sorted(meta["muscleColors"].keys())
    beauty_dir = gender_work / "beauty"
    id_dir = gender_work / "id"
    existing_webp_dir = DEST_DIRS[0]

    cols, rows = MASK_GRID
    tile_w, tile_h = MASK_TILE_SIZE
    mask_sheet_arr = np.zeros((rows * tile_h, cols * tile_w), dtype=np.uint8)

    b_cols, b_rows = BEAUTY_GRID
    bt_w, bt_h = BEAUTY_TILE_SIZE
    num_sheets = (frames + FRAMES_PER_SHEET - 1) // FRAMES_PER_SHEET
    existing_frames_data: list[dict] | None = None
    existing_mask_sheet_src: Path | None = None
    existing_beauty_sheet_srcs: list[Path] = []
    if beauty_only or idle_only:
        existing_json_path = existing_webp_dir / f"{gender}.json"
        existing_mask_path = existing_webp_dir / f"{gender}_masks.webp"
        if not existing_json_path.is_file() or not existing_mask_path.is_file():
            if beauty_only or not (beauty_dir.is_dir() and id_dir.is_dir()):
                raise FileNotFoundError(f"requires existing {existing_json_path} and {existing_mask_path}")
        else:
            existing_meta_json = json.loads(existing_json_path.read_text(encoding="utf-8"))
            existing_frames_data = list(existing_meta_json.get("frames", []))
            if len(existing_frames_data) != frames:
                raise ValueError(f"Existing {gender}.json has {len(existing_frames_data)} frames, expected {frames}")
            mask_order = list(existing_meta_json.get("maskOrder", mask_order))
            existing_mask_sheet_src = existing_mask_path
            existing_beauty_sheet_srcs = [existing_webp_dir / f"{gender}_beauty_{s}.webp" for s in range(num_sheets)]

    reuse_existing_turntable = (
        idle_only
        and existing_frames_data is not None
        and existing_mask_sheet_src is not None
        and len(existing_beauty_sheet_srcs) == num_sheets
        and all(p.is_file() for p in existing_beauty_sheet_srcs)
    )

    beauty_sheet_names: list[str] = []
    frames_data: list[dict] = []
    mask_sheet_name = f"{gender}_masks.webp"
    if reuse_existing_turntable:
        for src_p in existing_beauty_sheet_srcs:
            shutil.copy2(src_p, stage_dir / src_p.name)
            beauty_sheet_names.append(src_p.name)
        shutil.copy2(existing_mask_sheet_src, stage_dir / mask_sheet_name)
        frames_data = existing_frames_data
    else:
        beauty_sheets = [Image.new("RGBA", (b_cols * bt_w, b_rows * bt_h), (0, 0, 0, 0)) for _ in range(num_sheets)]
        existing_sheet_cache: dict[int, Image.Image] = {}
        for i in range(frames):
            beauty_png = beauty_dir / f"{gender}_{i:02d}.png"
            existing_webp = existing_webp_dir / f"{gender}_{i:02d}.webp"
            s_idx = i // FRAMES_PER_SHEET
            local_j = i % FRAMES_PER_SHEET
            bc = local_j % b_cols
            br = local_j // b_cols
            existing_sheet_path = existing_webp_dir / f"{gender}_beauty_{s_idx}.webp"
            id_png = id_dir / f"{gender}_{i:02d}.png"
            if not beauty_only and not id_png.is_file():
                raise FileNotFoundError(f"Missing rendered ID frame {i} for {gender}: {id_png}")
            if beauty_png.is_file():
                tile_rgba = _load_beauty_rgba(beauty_png)
            elif id_only and existing_webp.is_file():
                tile_rgba = _load_beauty_rgba(existing_webp)
            elif id_only and existing_sheet_path.is_file():
                if s_idx not in existing_sheet_cache:
                    existing_sheet_cache[s_idx] = Image.open(existing_sheet_path).convert("RGBA")
                tile_rgba = existing_sheet_cache[s_idx].crop((bc * bt_w, br * bt_h, (bc + 1) * bt_w, (br + 1) * bt_h))
            else:
                raise FileNotFoundError(f"Missing beauty frame {i} for {gender}: {beauty_png}")
            if tile_rgba.size != (bt_w, bt_h):
                tile_rgba = tile_rgba.resize((bt_w, bt_h), Image.Resampling.LANCZOS)
            beauty_sheets[s_idx].paste(tile_rgba, (bc * bt_w, br * bt_h))

            if beauty_only and existing_frames_data is not None:
                frames_data.append(existing_frames_data[i])
            else:
                polys, mask_tile = _extract_polygons_and_mask(id_png, meta["muscleColors"], mask_order)
                c = i % cols
                r = i // cols
                mask_sheet_arr[r * tile_h:(r + 1) * tile_h, c * tile_w:(c + 1) * tile_w] = mask_tile
                frames_data.append({"muscles": polys})

        for s_idx, b_sheet in enumerate(beauty_sheets):
            b_name = f"{gender}_beauty_{s_idx}.webp"
            b_path = stage_dir / b_name
            b_sheet.save(b_path, format="WEBP", quality=90, method=6)
            beauty_sheet_names.append(b_name)
            print(f"BEAUTY_SHEET path={b_name} kb={b_path.stat().st_size / 1024:.1f}", flush=True)

        if beauty_only and existing_mask_sheet_src is not None:
            shutil.copy2(existing_mask_sheet_src, stage_dir / mask_sheet_name)
        else:
            Image.fromarray(mask_sheet_arr, mode="L").save(stage_dir / mask_sheet_name, format="WEBP", lossless=True)

    # Pack 50-frame 3D Relaxed Idle Loop beauty + exact muscle ID mask sheets
    idle_beauty_dir = gender_work / "idle_beauty"
    idle_id_dir = gender_work / "idle_id"
    idle_count = int(meta.get("idleFrames", 0) or 0)
    idle_meta_fields: dict = {}
    if idle_count > 0:
        ic, ir = IDLE_GRID
        idle_sheet_img = Image.new("RGBA", (ic * bt_w, ir * bt_h), (0, 0, 0, 0))
        idle_mask_arr = np.zeros((ir * tile_h, ic * tile_w), dtype=np.uint8)
        idle_ok = True
        for k in range(idle_count):
            ib_png = idle_beauty_dir / f"{gender}_idle_{k:02d}.png"
            im_png = idle_id_dir / f"{gender}_idle_{k:02d}.png"
            if not ib_png.is_file() or (not beauty_only and not im_png.is_file()):
                idle_ok = False
                break
            tile_rgba = _load_beauty_rgba(ib_png)
            if tile_rgba.size != (bt_w, bt_h):
                tile_rgba = tile_rgba.resize((bt_w, bt_h), Image.Resampling.LANCZOS)
            kc = k % ic
            kr = k // ic
            idle_sheet_img.paste(tile_rgba, (kc * bt_w, kr * bt_h))
            if im_png.is_file():
                _polys, im_tile = _extract_polygons_and_mask(im_png, meta["muscleColors"], mask_order)
                idle_mask_arr[kr * tile_h:(kr + 1) * tile_h, kc * tile_w:(kc + 1) * tile_w] = im_tile
        if idle_ok:
            idle_sheet_name = f"{gender}_idle.webp"
            idle_mask_name = f"{gender}_idle_id.webp"
            idle_sheet_path = stage_dir / idle_sheet_name
            idle_sheet_img.save(idle_sheet_path, format="WEBP", quality=90, method=6)
            Image.fromarray(idle_mask_arr, mode="L").save(stage_dir / idle_mask_name, format="WEBP", lossless=True)
            print(
                f"IDLE_SHEET path={idle_sheet_name} kb={idle_sheet_path.stat().st_size / 1024:.1f} "
                f"mask_kb={(stage_dir / idle_mask_name).stat().st_size / 1024:.1f}",
                flush=True,
            )
            idle_meta_fields = {
                "idleSheet": idle_sheet_name,
                "idleMaskSheet": idle_mask_name,
                "idleGrid": [ic, ir],
                "idleTileSize": [bt_w, bt_h],
                "idleMaskTileSize": [tile_w, tile_h],
                "idleFrames": idle_count,
                "idleFrameMs": IDLE_FRAME_MS,
                "idleYawDeg": float(meta.get("idleYawDeg", IDLE_YAW_DEG)),
            }
            # Visual inspection strip (frames 0, 12, 25, 37 on dark background)
            strip = Image.new("RGB", (4 * bt_w + 5 * 12, bt_h + 44), DARK_BG)
            s_draw = ImageDraw.Draw(strip)
            for idx_col, k_show in enumerate((0, 12, 25, 37)):
                if k_show >= idle_count:
                    continue
                kc = k_show % ic
                kr = k_show // ic
                crop = idle_sheet_img.crop((kc * bt_w, kr * bt_h, (kc + 1) * bt_w, (kr + 1) * bt_h))
                ox = 12 + idx_col * (bt_w + 12)
                strip.paste(crop, (ox, 32), crop)
                s_draw.text((ox + 10, 10), f"{gender} idle k={k_show:02d}", fill=(225, 232, 230))
            sheet_dir.mkdir(parents=True, exist_ok=True)
            strip.save(sheet_dir / f"{gender}_idle_sheet.png")

    out_json = {
        "version": 2,
        "gender": gender,
        "poseStyle": str(meta.get("poseStyle", "relaxed_athletic")),
        "frameCount": int(frames),
        "degPerFrame": float(meta["degPerFrame"]),
        "yawSign": int(meta["yawSign"]),
        "imageSize": meta["imageSize"],
        "ortho": meta["ortho"],
        "beautySheets": beauty_sheet_names,
        "beautyGrid": [b_cols, b_rows],
        "beautyTileSize": [bt_w, bt_h],
        "framesPerSheet": FRAMES_PER_SHEET,
        "maskOrder": mask_order,
        "maskStep": MASK_STEP,
        "maskSheet": mask_sheet_name,
        "maskGrid": [cols, rows],
        "maskTileSize": [tile_w, tile_h],
        **idle_meta_fields,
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
    parser.add_argument("--idle-frames", type=int, default=IDLE_FRAMES)
    parser.add_argument("--engine", choices=("eevee", "cycles"), default="eevee")
    parser.add_argument("--samples", type=int, default=32)
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--skip-render", action="store_true", help="Reuse existing PNGs in --work-dir")
    parser.add_argument("--id-only", action="store_true", help="Re-render ID passes and reuse existing beauty WebPs")
    parser.add_argument("--beauty-only", action="store_true", help="Re-render beauty passes and reuse existing ID masks")
    parser.add_argument("--idle-only", action="store_true", help="Render only 50-frame idle loop and reuse existing turntable sheets")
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
                args.id_only,
                args.beauty_only,
                args.engine,
                args.idle_frames,
                args.idle_only,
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
