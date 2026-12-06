#!/usr/bin/env python3
"""Build 3D exercise demo sprite sheets, anatomical muscle masks, legacy pilot WebPs,
calibrated anchors, SOURCE.md attribution, and Exercises Tracker / Nexus mirrors.

Runs strictly sequentially (1 short-lived Blender subprocess per archetype with
nice -n 19 and --threads 2) to keep host CPU/RAM calm and prevent OOM spikes.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BLENDER = Path.home() / ".cache/alis/tools/blender-4.5.17-linux-x64/blender"
DEFAULT_BUNDLE = Path.home() / ".cache/alis/tools/human-base-meshes/human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend"
RENDER_SCRIPT = ROOT / "scripts/blender/render_exercise_demo3d.py"

DEST_DIRS = (
    ROOT / "plugins/exercises_tracker/modules/dashboard/components/demo3d",
    ROOT / "plugins/nexus/modules/nexus/components/demo3d",
)

ALL_ARCHETYPES: tuple[str, ...] = (
    "squat",
    "bicep_curl",
    "lateral_raise",
    "bench_press",
    "incline_press",
    "pushup",
    "dip",
    "chest_fly",
    "split_squat",
    "hinge_rdl",
    "hip_thrust",
    "leg_curl_nordic",
    "calf_raise",
    "pullup_lat",
    "row_bent",
    "face_pull",
    "overhead_press",
    "tricep_pushdown",
    "plank_hold",
    "leg_raise_dragon",
    "woodchopper",
    "ab_wheel",
    "dead_hang",
    "cardio_run_cycle",
    "mobility_stretch",
)

PILOT_EXERCISES: dict[str, str] = {
    "Bodyweight_Squat": "squat",
    "Dumbbell_Bicep_Curl": "bicep_curl",
    "Side_Lateral_Raise": "lateral_raise",
}

SOURCE_MD = """# 3D Exercise Demo & Equipment Assets

All 3D exercise demos combine the CC0 Blender Studio realistic human mannequin with
inspected, cleaned, and metric-normalized 3D gym/calisthenics equipment models shaded
with cohesive matte **Clay Equipment** materials (cool slate-blue & stone-slate AO clay,
roughness `0.64–0.72`) so Body and Equipment remain unmistakably distinct while sharing
the exact same sculptural clay aesthetic as `BodyMannequin3DCanvas`.

Each movement archetype is packed as a frame-synced `4×3` (`12`-frame) neutral-clay beauty
sprite sheet (`*_sheet.webp`) paired with a lossless anatomical muscle-ID mask sheet
(`*_mask.webp`, equipment masked to `0`) so `BodyMuscleTint.frag.qsb` dynamically tints
every exercise's exact Primary and Secondary target muscles using the active Alis theme.

## Human Mannequin & Internal Skeleton
- **Asset:** Blender Studio Human Base Meshes v1.4.1 (`GEO-body_male_realistic`)
- **License:** CC0 1.0 Public Domain
- **URL:** <https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip>
- **Internal Skeleton & Rigging:** Non-interactive 30-bone symmetrical anatomical skeleton (`scripts/blender/human_skeleton_3d.py`, hidden from render & UI) with Linear-Blend Skinning + base-cage Delta-Mush `CORRECTIVE_SMOOTH`, topology-smoothed anatomical joint weights, dual upper-arm/forearm twist bones, zero-twist ankle hinge alignment, finger/thumb grip articulation, toe/metatarsal bend, and exact swing-twist 2-bone arm/leg IK (`scripts/blender/exercise_poses_3d.py`).

## Online 3D Equipment Sources & Blender Optimizations
1. **Dumbbell** by CreativeTrio — **CC0 1.0 Public Domain** (<https://poly.pizza/m/PW9q10xh5g>)
   - *Optimizations:* Rescaled from `0.005m` raw GLB to `0.31m` realistic width, centered grip origin along Y, welded split vertices, recalculated normals, applied edge-split smoothing (`35°`) and dual-tone handle/plate clay shader.
2. **Barbell** by J-Toastie — **CC BY 4.0** (<https://poly.pizza/m/S3myL1W9d7>)
   - *Optimizations:* Normalized to `1.78m` Olympic width aligned along X, welded vertices, recalculated normals, applied edge-split smoothing (`38°`) and dual-tone shaft/plate clay shader.
3. **Kettlebell** by Poly by Google — **CC BY 4.0** (<https://poly.pizza/m/08Gs4e3L1N8>) *(included in `scripts/blender/gym_equipment_3d.py` equipment library)*
   - *Optimizations:* Normalized to `0.26m` height grounded at `Z=0`, welded vertices, smoothed silhouette, applied matte slate clay shader.
4. **Exercise Equipment (Flat Bench extract)** by sirkitree — **CC BY 4.0** (<https://poly.pizza/m/e9qDJpbSTxf>)
   - *Optimizations:* Stripped stray floor dumbbells, extra barbell, and rack uprights; isolated weight bench (`mesh236905106`), welded doubles, recalculated normals, beveled edges, normalized to `1.24m × 0.30m × 0.44m`, applied frame/pad clay split.
5. **Gymmat** by Zsky — **CC BY 4.0** (<https://poly.pizza/m/gHLnNRu37P>)
   - *Optimizations:* Normalized from raw `0.017m` GLB to `1.90m × 0.76m × 0.018m` grounded at `Z=0`, applied matte stone-slate clay shader.
6. **Supplementary Low-Poly Clay Apparatus** (inspired by Sketchfab gym & calisthenics visual references; raw `monkeybars_sirkitree_ccby.glb` was inspected and rejected due to asymmetric shorter leg & skewed overhead overhang):
   - Symmetric calisthenics pull-up station (`2.18m` bar), parallel dip bars, incline weight bench (`38°` backrest), cable pulley tower with stacked weight plates and per-frame dynamic taut cable/handles, ab wheel, and calf block.

## Regeneration Command
```bash
/home/llocphann/.local/share/alis/wallfx-venv/venv/bin/python scripts/build-demo3d-pilot.py --threads 2 --samples 14
```
"""


def _pack_sprite_sheet(frames: list[Image.Image], cols: int, rows: int) -> Image.Image:
    w, h = frames[0].size
    sheet = Image.new("RGBA", (cols * w, rows * h), (0, 0, 0, 0))
    for i, im in enumerate(frames):
        ox = (i % cols) * w
        oy = (i // cols) * h
        sheet.paste(im, (ox, oy))
    return sheet


def _grid_for(frames_count: int) -> tuple[int, int]:
    if frames_count == 12:
        return (4, 3)
    if frames_count == 16:
        return (4, 4)
    cols = min(4, frames_count)
    rows = (frames_count + cols - 1) // cols
    return (cols, rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", type=Path, default=DEFAULT_BLENDER)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--exercises", type=str, default=",".join(ALL_ARCHETYPES))
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_render"))
    parser.add_argument("--rig-cache-dir", type=Path, default=Path("/tmp/alis_demo3d_rig_cache"))
    parser.add_argument("--sheet-dir", type=Path, default=Path("/tmp/alis_demo3d_sheets"))
    parser.add_argument("--log-file", type=Path, default=Path("/tmp/alis_blender_demo3d.log"))
    parser.add_argument("--frames", type=int, default=12)
    parser.add_argument("--width", type=int, default=384)
    parser.add_argument("--height", type=int, default=300)
    parser.add_argument("--samples", type=int, default=14)
    parser.add_argument("--threads", type=int, default=2)
    parser.add_argument("--frame-indices", type=str, default="")
    parser.add_argument("--skip-render", action="store_true")
    parser.add_argument("--resume", action="store_true", help="Skip archetypes that already have complete meta.json + frames")
    parser.add_argument("--disable-manifest", action="store_true")
    args = parser.parse_args()

    work_dir = args.work_dir.expanduser().resolve()
    rig_cache_dir = args.rig_cache_dir.expanduser().resolve()
    sheet_dir = args.sheet_dir.expanduser().resolve()
    blender_bin = args.blender.expanduser().resolve()
    bundle_path = args.bundle.expanduser().resolve()
    req_ids = [x.strip() for x in args.exercises.split(",") if x.strip()]

    t_start = time.time()
    if not args.skip_render:
        args.log_file.parent.mkdir(parents=True, exist_ok=True)
        with args.log_file.open("w", encoding="utf-8") as log_fp:
            for idx, ex_id in enumerate(req_ids, 1):
                ex_dir = work_dir / ex_id
                if args.resume and (ex_dir / "meta.json").is_file() and all(
                    (ex_dir / f"frame_{i:02d}.png").is_file() and (ex_dir / f"mask_{i:02d}.png").is_file()
                    for i in range(args.frames)
                ):
                    print(f"[{idx:02d}/{len(req_ids):02d}] CACHED {ex_id}", flush=True)
                    continue

                cmd = [
                    "nice",
                    "-n",
                    "19",
                    str(blender_bin),
                    "--background",
                    "--factory-startup",
                    "--threads",
                    str(args.threads),
                    "--python",
                    str(RENDER_SCRIPT),
                    "--",
                    "--bundle",
                    str(bundle_path),
                    "--rig-cache-dir",
                    str(rig_cache_dir),
                    "--exercises",
                    ex_id,
                    "--work-dir",
                    str(work_dir),
                    "--frames",
                    str(args.frames),
                    "--width",
                    str(args.width),
                    "--height",
                    str(args.height),
                    "--samples",
                    str(args.samples),
                    "--threads",
                    str(args.threads),
                ]
                if args.frame_indices.strip():
                    cmd.extend(["--frame-indices", args.frame_indices.strip()])
                proc = subprocess.run(cmd, stdout=log_fp, stderr=subprocess.STDOUT, check=False)
                if proc.returncode != 0:
                    print(f"BLENDER_DEMO3D_FAILED ex={ex_id} rc={proc.returncode} see {args.log_file}", file=sys.stderr)
                    return proc.returncode
                print(f"[{idx:02d}/{len(req_ids):02d}] RENDERED {ex_id:18s} elapsed={time.time() - t_start:.1f}s", flush=True)

    sheet_dir.mkdir(parents=True, exist_ok=True)
    stage = work_dir / "stage_demo3d"
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir(parents=True, exist_ok=True)

    archetype_entries: dict[str, dict] = {}
    mask_order: list[str] = []

    for ex_id in req_ids:
        ex_work = work_dir / ex_id
        meta = json.loads((ex_work / "meta.json").read_text(encoding="utf-8"))
        if not mask_order and meta.get("maskOrder"):
            mask_order = list(meta["maskOrder"])

        rendered_idxs = [int(i) for i in meta["renderedIndices"]]
        frames_count = int(meta["frames"])
        cols, rows = _grid_for(frames_count)
        w, h = int(meta["width"]), int(meta["height"])
        mw, mh = int(meta.get("maskWidth", w // 2)), int(meta.get("maskHeight", h // 2))

        # Write inspection sheet for visual audit
        inspect_cols = min(4, len(rendered_idxs))
        inspect_rows = (len(rendered_idxs) + inspect_cols - 1) // inspect_cols
        inspect_img = Image.new("RGB", (inspect_cols * w, inspect_rows * h), (0x16, 0x19, 0x20))
        draw = ImageDraw.Draw(inspect_img)
        for k, fi in enumerate(rendered_idxs):
            im = Image.open(ex_work / f"frame_{fi:02d}.png").convert("RGBA")
            ox, oy = (k % inspect_cols) * w, (k // inspect_cols) * h
            inspect_img.paste(im, (ox, oy), im)
            draw.text((ox + 8, oy + 6), f"{ex_id} f={fi:02d}", fill=(225, 230, 235))
        inspect_img.save(sheet_dir / f"{ex_id}_sheet.png")

        if args.frame_indices.strip():
            continue

        pil_frames = [Image.open(ex_work / f"frame_{i:02d}.png").convert("RGBA") for i in range(frames_count)]
        mask_frames = [Image.open(ex_work / f"mask_{i:02d}.png").convert("RGBA") for i in range(frames_count)]

        beauty_sheet_name = f"{ex_id}_sheet.webp"
        mask_sheet_name = f"{ex_id}_mask.webp"

        beauty_sheet = _pack_sprite_sheet(pil_frames, cols, rows)
        beauty_sheet.save(stage / beauty_sheet_name, format="WEBP", quality=84, method=6)

        mask_sheet = _pack_sprite_sheet(mask_frames, cols, rows)
        mask_sheet.save(stage / mask_sheet_name, format="WEBP", lossless=True, method=6)

        entry = {
            "id": ex_id,
            "sheet": beauty_sheet_name,
            "maskSheet": mask_sheet_name,
            "grid": [cols, rows],
            "tileSize": [w, h],
            "maskTileSize": [mw, mh],
            "frames": frames_count,
            "frameMs": 115,
            "previewIdx": int(meta["previewIdx"]),
            "primaryMuscles": meta["primaryMuscles"],
            "secondaryMuscles": meta["secondaryMuscles"],
            "subjectBbox": meta["subjectBbox"],
            "anchors": meta["anchors"],
            "frameAnchors": meta.get("frameAnchors", []),
            "motionArrow": meta["motionArrow"],
        }
        archetype_entries[ex_id] = entry
        b_kb = (stage / beauty_sheet_name).stat().st_size / 1024
        m_kb = (stage / mask_sheet_name).stat().st_size / 1024
        print(f"PACKED {ex_id:18s} beauty={b_kb:5.1f}KB mask={m_kb:4.1f}KB", flush=True)

    if not args.frame_indices.strip():
        # Build explicit pilot aliases (legacy animated .webp + -preview.webp + .anchors.json + sprite sheet refs)
        exercise_entries: dict[str, dict] = {}
        for pilot_id, arch_id in PILOT_EXERCISES.items():
            if arch_id not in archetype_entries:
                continue
            ex_work = work_dir / arch_id
            meta = json.loads((ex_work / "meta.json").read_text(encoding="utf-8"))
            frames_count = int(meta["frames"])
            pil_frames = [Image.open(ex_work / f"frame_{i:02d}.png").convert("RGBA") for i in range(frames_count)]
            anim_name = f"{pilot_id}.webp"
            prev_name = f"{pilot_id}-preview.webp"
            anch_name = f"{pilot_id}.anchors.json"
            pil_frames[0].save(
                stage / anim_name,
                format="WEBP",
                save_all=True,
                append_images=pil_frames[1:],
                duration=115,
                loop=0,
                quality=84,
                method=6,
            )
            p_idx = max(0, min(frames_count - 1, int(meta["previewIdx"])))
            pil_frames[p_idx].save(stage / prev_name, format="WEBP", quality=86, method=6)
            anchors_doc = {
                "version": 1,
                "id": pilot_id,
                "status": "render3d",
                "size": [int(meta["width"]), int(meta["height"])],
                "subjectBbox": meta["subjectBbox"],
                "anchors": meta["anchors"],
                "motionArrow": meta["motionArrow"],
            }
            (stage / anch_name).write_text(json.dumps(anchors_doc, indent=2) + "\n", encoding="utf-8")

            ex_entry = dict(archetype_entries[arch_id])
            ex_entry.update(
                {
                    "id": pilot_id,
                    "archetype": arch_id,
                    "animation": anim_name,
                    "preview": prev_name,
                    "anchorsFile": anch_name,
                    "anchors": anch_name,
                    "inlineAnchors": meta["anchors"],
                }
            )
            exercise_entries[pilot_id] = ex_entry

        manifest = {
            "version": 2,
            "maskOrder": mask_order,
            "exercises": {} if args.disable_manifest else exercise_entries,
            "archetypes": {} if args.disable_manifest else archetype_entries,
        }
        (stage / "manifest.json").write_text(json.dumps(manifest, separators=(",", ":")) + "\n", encoding="utf-8")
        (stage / "SOURCE.md").write_text(SOURCE_MD.strip() + "\n", encoding="utf-8")

        for dst in DEST_DIRS:
            if dst.exists():
                shutil.rmtree(dst)
            shutil.copytree(stage, dst)
            print(f"SYNCED_DEMO3D dst={dst} files={len(list(dst.iterdir()))}", flush=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
