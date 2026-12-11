#!/usr/bin/env python3
"""Build 3D exercise demo packed sprite atlases, anatomical muscle masks, pilot compat WebPs,
calibrated anchors, SOURCE.md attribution, and Exercises Tracker / Nexus mirrors for Male & Female.

Runs parallel/resumable short-lived Blender subprocesses with RAM headroom guard (`--min-free-ram-gb`,
default 5.0 GB free) to render 768x600 HD EEVEE beauty frames and pixel-exact Cycles muscle masks.
Packs 2 archetypes vertically per 3072x3600 WebP atlas (atlasGrid=[4,6], rowOffset={0,3})
to keep combined package file inventory compact (<= 512 files total across all plugins).
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import shutil
import subprocess
import sys
import threading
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
    "lat_pulldown",
    "seated_cable_row",
    "deadlift",
    "shrug",
    "skull_crusher",
    "kettlebell_swing",
    "crunch_situp",
    "inverted_row",
    "pistol_squat",
    "handstand_pushup",
    "l_sit",
    # Expanded gym & dumbbell/barbell specialist archetypes (atlases 18..23)
    "one_arm_dumbbell_row",
    "barbell_squat",
    "goblet_squat",
    "dumbbell_bench_press",
    "dumbbell_shoulder_press",
    "barbell_curl",
    "dumbbell_row_bent",
    "rear_delt_fly",
    "overhead_tricep_extension",
    "tricep_kickback",
    "front_raise",
    "dumbbell_pullover",
    # Expanded 48 specialist biomechanical archetypes (total 96 = 24 atlases x 4)
    "incline_barbell_press",
    "decline_bench_press",
    "cable_crossover",
    "pec_deck_fly",
    "cable_chest_press",
    "floor_press",
    "straight_arm_pulldown",
    "chest_supported_row",
    "back_extension",
    "upright_row",
    "seated_dumbbell_press",
    "landmine_press",
    "external_rotation",
    "neck_resistance",
    "hammer_curl",
    "preacher_curl",
    "cable_bicep_curl",
    "wrist_curl",
    "leg_press",
    "leg_extension",
    "lying_leg_curl",
    "seated_leg_curl",
    "front_squat",
    "good_morning",
    "glute_kickback",
    "seated_calf_raise",
    "hip_abduction_adduction",
    "step_up",
    "olympic_clean",
    "olympic_snatch",
    "farmers_walk",
    "sled_push_drag",
    "cable_crunch",
    "lying_leg_raise",
    "bicycle_crunch",
    "side_plank",
    "dead_bug_bird_dog",
    "russian_twist",
    "side_bend",
    "stationary_bike",
    "box_jump",
    "burpee_climber",
    "jump_rope",
    "med_ball_slam",
    "foam_roll_smr",
    "stretch_upper_body",
    "stretch_hamstring_fold",
    "stretch_floor_spine",
    "ball_leg_curl",
    # Tier 1-3 new biomechanical archetypes (98..119, packed cleanly in atlases 24..27)
    "band_pull_apart",
    "support_leg_raise",
    "pike_pushup",
    "plank_pull_through",
    "hollow_body_hold",
    "suitcase_carry",
    "glute_bridge",
    "bird_dog",
    "prone_superman",
    "standing_hip_abduction",
    "standing_calf_wall_stretch",
    "stretch_supine_floor",
    "stretch_prone_quad",
    "stretch_seated_hip",
    "foam_roll_back_quad",
    "reverse_pec_deck",
    "dragon_flag",
    "bench_dip",
    "single_leg_rdl",
    "med_ball_chest_pass",
    "incline_dumbbell_curl",
    "cossack_squat",
    # Tier 4 dedicated equipment & unilateral archetypes (120..126 -> 21 full 6-slot atlases)
    "dumbbell_dead_bug",
    "dumbbell_rdl",
    "bulgarian_split_squat",
    "single_leg_glute_bridge",
    "single_leg_calf_raise",
    "deficit_parallettes_pushup",
    "band_leg_curl",
    # Wave B — 33 Multi-Variant Specialist Archetypes (127..159 -> 20 packed 8-slot atlases)
    "hip_adduction",
    "standing_hip_adduction",
    "internal_rotation",
    "low_cable_crossover",
    "cable_lift_low_to_high",
    "pallof_press",
    "reverse_wrist_curl",
    "tibialis_raise",
    "chinup_supinated",
    "supinated_inverted_row",
    "supinated_band_pull_apart",
    "close_grip_bench_press",
    "close_grip_parallettes_pushup",
    "incline_pushup",
    "decline_pushup",
    "reverse_curl",
    "reverse_grip_pushdown",
    "sumo_deadlift",
    "trap_bar_deadlift",
    "reverse_lunge",
    "walking_lunge",
    "overhead_squat",
    "renegade_row",
    "arnold_press",
    "cable_lateral_raise",
    "dumbbell_shrug",
    "decline_dumbbell_press",
    "dumbbell_floor_press",
    "rowing_ergometer",
    "foam_roll_prone_quad",
    "foam_roll_side_itb",
    "light_walk",
    "sled_backward_drag",
)

PILOT_EXERCISES: dict[str, str] = {
    "Bodyweight_Squat": "squat",
    "Dumbbell_Bicep_Curl": "bicep_curl",
    "Side_Lateral_Raise": "lateral_raise",
}

ARCHS_PER_ATLAS = 8
MAX_WEBP_BYTES = int(1.8 * 1024 * 1024)
THUMB_COLS = 16
THUMB_ROWS = 10
THUMB_TILE_W = 64
THUMB_TILE_H = 50

SOURCE_MD = """# 3D Exercise Demo & Equipment Assets

All 3D exercise demos combine CC0 Blender Studio realistic Male & Female human mannequins
with inspected, cleaned, and metric-normalized 3D gym/calisthenics equipment models shaded
with cohesive matte **Clay Equipment** materials (cool slate-blue & stone-slate AO clay,
roughness `0.64–0.72`) so Body and Equipment remain unmistakably distinct while sharing
the exact same sculptural clay aesthetic as `BodyMannequin3DCanvas`.

Each of the 159 movement archetypes is rendered for both Male (`1.78m`) and Female (`1.68m`)
rigs at native HD `640×500` (`24` frames @ `58ms`) and packed into `male_atlas_{0..19}.webp` /
`female_atlas_{0..19}.webp` (up to 8-per-atlas `12×16` = `7680×8000` to stay strictly within `<= 8192px`
textures, `<= 1.8 MiB` WebP caps, and host package manifest/inventory limits) paired with `320×250`
lossless anatomical muscle-ID masks (`*_mask_{0..19}.webp`, equipment masked to `0`) so
`BodyMuscleTint.frag.qsb` dynamically tints each exercise's Primary and Secondary muscles using
the active Alis theme.

## Human Mannequins & Internal Skeletons
- **Assets:** Blender Studio Human Base Meshes v1.4.1 (`GEO-body_male_realistic`, `GEO-body_female_realistic`)
- **License:** CC0 1.0 Public Domain
- **URL:** <https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip>
- **Internal Skeleton & Rigging:** Non-interactive 30-bone symmetrical anatomical skeletons (`scripts/blender/human_skeleton_3d.py`, hidden from render & UI) with Linear-Blend Skinning + base-cage Delta-Mush `CORRECTIVE_SMOOTH`, gender-tailored joint sampling & topology-smoothed weights, dual twist bones, zero-twist ankles, multi-joint (`MCP+PIP+DIP+Thumb`) closed-fist grip articulation (`GripHalf`/`GripFist` Shape Keys + bar-axis alignment & `<2mm` contact pinning), and swing-twist 2-bone IK (`scripts/blender/exercise_poses_3d.py`).

## Online 3D Equipment Sources & Blender Optimizations
1. **Dumbbell** by CreativeTrio — **CC0 1.0 Public Domain** (<https://poly.pizza/m/PW9q10xh5g>)
   - *Optimizations:* Rescaled from `0.005m` raw GLB to `0.31m` realistic width, centered grip origin along Y, welded split vertices, recalculated normals, applied edge-split smoothing (`35°`) and dual-tone handle/plate clay shader.
2. **Barbell** by J-Toastie — **CC BY 4.0** (<https://poly.pizza/m/S3myL1W9d7>)
   - *Optimizations:* Normalized to `1.78m` Olympic width aligned along X, welded vertices, recalculated normals, applied edge-split smoothing (`38°`) and dual-tone shaft/plate clay shader.
3. **Kettlebell** by Poly by Google — **CC BY 4.0** (<https://poly.pizza/m/08Gs4e3L1N8>)
   - *Optimizations:* Normalized to `0.26m` height grounded at `Z=0`, handle aligned along X for clean two-hand swing grips, welded vertices, matte slate clay shader.
4. **Exercise Equipment (Flat Bench extract)** by sirkitree — **CC BY 4.0** (<https://poly.pizza/m/e9qDJpbSTxf>)
   - *Optimizations:* Stripped stray props; isolated weight bench (`mesh236905106`), welded doubles, recalculated normals, beveled edges, normalized to `1.24m × 0.30m × 0.44m`, applied frame/pad clay split.
5. **Gymmat** by Zsky — **CC BY 4.0** (<https://poly.pizza/m/gHLnNRu37P>)
   - *Optimizations:* Normalized from raw `0.017m` GLB to `1.90m × 0.76m × 0.018m` grounded at `Z=0`, applied matte stone-slate clay shader.
6. **Supplementary Low-Poly Clay Apparatus** (inspired by Sketchfab gym & calisthenics visual references; raw `monkeybars_sirkitree_ccby.glb` was rejected due to asymmetric shorter leg & skewed overhead overhang):
   - Symmetric calisthenics high pull-up station (`2.18m`), inverted row low bar (`0.96m`), parallel dip bars (`1.20m`), incline bench (`38°`), lat pulldown station, low-row seated pulley station with footplates, cable tower with stacked plates and dynamic taut cables/handles, ab wheel, and calf block.

## Regeneration Command
```bash
/home/llocphann/.local/share/alis/wallfx-venv/venv/bin/python scripts/build-demo3d-pilot.py --gender both --engine eevee --width 768 --height 600 --samples 32 --workers 3 --threads 3 --min-free-ram-gb 5.0 --resume
```
"""


def _available_ram_gb() -> float:
    """Return available system memory in GiB from /proc/meminfo (or 99.0 if unavailable)."""
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("MemAvailable:"):
                kb = int(line.split()[1])
                return kb / (1024.0 * 1024.0)
    except Exception:
        pass
    return 99.0


def _prewarm_rig_cache(blender_bin: Path, bundle_path: Path, rig_cache_dir: Path, genders: list[str], log_file: Path) -> None:
    """Build v6 male/female rig caches once serially so parallel workers never race writing cache files."""
    rig_cache_dir.mkdir(parents=True, exist_ok=True)
    missing = [g for g in genders if not (rig_cache_dir / f"rigged_{g}_v6.blend").is_file()]
    if not missing:
        return
    expr = "\n".join([
        "import sys",
        "from pathlib import Path",
        f"sys.path.insert(0, {str(ROOT / 'scripts/blender')!r})",
        "import render_exercise_demo3d as red",
        f"for g in {missing!r}:",
        f"    red._load_or_build_rigged_body({str(bundle_path)!r}, Path({str(rig_cache_dir)!r}), gender=g)",
    ])
    print(f"PREWARM_RIG_CACHE genders={missing}", flush=True)
    with log_file.open("a", encoding="utf-8") as log_fp:
        proc = subprocess.run(
            [str(blender_bin), "--background", "--factory-startup", "--python-exit-code", "1", "--threads", "4", "--python-expr", expr],
            stdout=log_fp,
            stderr=subprocess.STDOUT,
            check=False,
        )
    if proc.returncode != 0:
        raise RuntimeError(f"Failed prewarming rig cache for {missing} (rc={proc.returncode}, see {log_file})")


def _round_nested(val, dec: int = 3):
    if isinstance(val, float):
        return round(val, dec)
    if isinstance(val, list):
        return [_round_nested(v, dec) for v in val]
    if isinstance(val, dict):
        return {k: _round_nested(v, dec) for k, v in val.items()}
    return val


def _chunk_archetypes(arch_ids: list[str]) -> list[list[str]]:
    """Pack archetypes into compact 8-slot atlases (<= 8192px, <= 64 KiB host package manifest)."""
    chunks = [arch_ids[i : i + ARCHS_PER_ATLAS] for i in range(0, len(arch_ids), ARCHS_PER_ATLAS)]
    if len(chunks) >= 2 and len(chunks[-1]) == 1:
        chunks[-2].extend(chunks[-1])
        chunks.pop()
    return chunks


def _extract_existing_gender(
    work_dir: Path,
    src_dir: Path,
    gender: str = "male",
    only_ids: set[str] | None = None,
) -> int:
    mf_path = src_dir / "manifest.json"
    if not mf_path.is_file():
        raise FileNotFoundError(f"Existing manifest missing at {mf_path}")
    mf = json.loads(mf_path.read_text(encoding="utf-8"))
    mask_order = mf.get("maskOrder", [])
    archs = mf.get("archetypes", {})
    g_work = work_dir / gender
    g_work.mkdir(parents=True, exist_ok=True)
    is_f = gender == "female"
    extracted = 0
    for arch_id, entry in archs.items():
        if only_ids is not None and arch_id not in only_ids:
            continue
        sheet_key = "femaleSheet" if is_f else "sheet"
        mask_key = "femaleMaskSheet" if is_f else "maskSheet"
        if sheet_key not in entry or mask_key not in entry:
            continue
        sheet_path = src_dir / str(entry[sheet_key])
        mask_path = src_dir / str(entry[mask_key])
        if not sheet_path.is_file() or not mask_path.is_file():
            continue
        grid = entry.get("femaleGrid" if is_f else "grid", [4, 3])
        cols, rows = int(grid[0]), int(grid[1])
        tw, th = int(entry["tileSize"][0]), int(entry["tileSize"][1])
        mw, mh = int(entry["maskTileSize"][0]), int(entry["maskTileSize"][1])
        frames_count = int(entry.get("frames", cols * rows))
        row_off = int(entry.get("femaleRowOffset" if is_f else "rowOffset", 0) or 0)

        out_dir = g_work / arch_id
        out_dir.mkdir(parents=True, exist_ok=True)
        b_img = Image.open(sheet_path).convert("RGBA")
        m_img = Image.open(mask_path).convert("RGBA")
        for fi in range(frames_count):
            c = fi % cols
            r = row_off + (fi // cols)
            b_img.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th)).save(out_dir / f"frame_{fi:02d}.png")
            m_img.crop((c * mw, r * mh, (c + 1) * mw, (r + 1) * mh)).save(out_dir / f"mask_{fi:02d}.png")

        meta = {
            "id": arch_id,
            "gender": gender,
            "archetype": arch_id,
            "name": arch_id.replace("_", " ").title(),
            "width": tw,
            "height": th,
            "maskWidth": mw,
            "maskHeight": mh,
            "frames": frames_count,
            "renderedIndices": list(range(frames_count)),
            "previewIdx": int(entry.get("previewIdx", 5)),
            "primaryMuscles": entry.get("primaryMuscles", []),
            "secondaryMuscles": entry.get("secondaryMuscles", []),
            "maskOrder": mask_order,
            "subjectBbox": _round_nested(entry.get("femaleSubjectBbox" if is_f else "subjectBbox", entry["subjectBbox"])),
            "anchors": _round_nested(entry.get("femaleAnchors" if is_f else "anchors", entry["anchors"])),
            "frameAnchors": _round_nested(entry.get("femaleFrameAnchors" if is_f else "frameAnchors", [])),
            "motionArrow": _round_nested(entry.get("femaleMotionArrow" if is_f else "motionArrow", entry["motionArrow"])),
        }
        (out_dir / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        extracted += 1
        print(f"EXTRACTED_{gender.upper()} {arch_id} frames={frames_count}", flush=True)
    return extracted


def _extract_existing_male(work_dir: Path, src_dir: Path) -> int:
    return _extract_existing_gender(work_dir, src_dir, "male")


def _grid_for(frames_count: int) -> tuple[int, int]:
    if frames_count == 24:
        return (6, 4)
    if frames_count == 12:
        return (4, 3)
    if frames_count == 16:
        return (4, 4)
    cols = min(4, frames_count)
    rows = (frames_count + cols - 1) // cols
    return (cols, rows)


def _save_webp_under_cap(img: Image.Image, out_path: Path, lossless: bool = False) -> None:
    if lossless:
        img.save(out_path, format="WEBP", lossless=True, method=6)
    else:
        for q in (88, 84, 80, 76, 72):
            img.save(out_path, format="WEBP", quality=q, method=6)
            if out_path.stat().st_size <= MAX_WEBP_BYTES:
                break
    size = out_path.stat().st_size
    if size > MAX_WEBP_BYTES:
        raise RuntimeError(f"Packed WebP {out_path.name} exceeded cap: {size} > {MAX_WEBP_BYTES}")


def _write_inspect_sheet(ex_work: Path, gender: str, ex_id: str, meta: dict, sheet_dir: Path) -> None:
    out_sheet = sheet_dir / f"{gender}_{ex_id}_sheet.png"
    meta_path = ex_work / "meta.json"
    if out_sheet.is_file() and meta_path.is_file() and out_sheet.stat().st_mtime >= meta_path.stat().st_mtime:
        return
    rendered_idxs = [int(i) for i in meta["renderedIndices"]]
    w, h = int(meta["width"]), int(meta["height"])
    inspect_cols = min(4, len(rendered_idxs))
    inspect_rows = (len(rendered_idxs) + inspect_cols - 1) // inspect_cols
    inspect_img = Image.new("RGB", (inspect_cols * w, inspect_rows * h), (0x16, 0x19, 0x20))
    draw = ImageDraw.Draw(inspect_img)
    for k, fi in enumerate(rendered_idxs):
        im = Image.open(ex_work / f"frame_{fi:02d}.png").convert("RGBA")
        ox, oy = (k % inspect_cols) * w, (k // inspect_cols) * h
        inspect_img.paste(im, (ox, oy), im)
        draw.text((ox + 8, oy + 6), f"{gender}/{ex_id} f={fi:02d}", fill=(225, 230, 235))
    inspect_img.save(sheet_dir / f"{gender}_{ex_id}_sheet.png")


def _pack_gender_atlases(
    gender: str,
    arch_ids: list[str],
    work_dir: Path,
    stage: Path,
    sheet_dir: Path,
    reuse_src_dir: Path | None = None,
    dirty_ids: set[str] | None = None,
) -> tuple[dict[str, dict], list[str]]:
    g_work = work_dir / gender
    packed_meta: dict[str, dict] = {}
    mask_order: list[str] = []
    existing_mf: dict = {}
    if reuse_src_dir is not None and (reuse_src_dir / "manifest.json").is_file():
        existing_mf = json.loads((reuse_src_dir / "manifest.json").read_text(encoding="utf-8"))
        if not mask_order and existing_mf.get("maskOrder"):
            mask_order = list(existing_mf["maskOrder"])

    is_f = gender == "female"
    chunks = _chunk_archetypes(arch_ids)
    dirty_jobs: list[tuple[int, list[str]]] = []
    for atlas_num, chunk_ids in enumerate(chunks):
        beauty_name = f"{gender}_atlas_{atlas_num}.webp"
        mask_name = f"{gender}_mask_{atlas_num}.webp"
        chunk_dirty = (dirty_ids is None) or any(cid in dirty_ids for cid in chunk_ids)

        if (
            not chunk_dirty
            and reuse_src_dir is not None
            and (reuse_src_dir / beauty_name).is_file()
            and (reuse_src_dir / mask_name).is_file()
            and all(cid in existing_mf.get("archetypes", {}) for cid in chunk_ids)
        ):
            shutil.copy2(reuse_src_dir / beauty_name, stage / beauty_name)
            shutil.copy2(reuse_src_dir / mask_name, stage / mask_name)
            for cid in chunk_ids:
                ae = existing_mf["archetypes"][cid]
                if is_f:
                    packed_meta[cid] = {
                        "sheet": ae["femaleSheet"],
                        "maskSheet": ae["femaleMaskSheet"],
                        "grid": ae["femaleGrid"],
                        "atlasGrid": ae["femaleAtlasGrid"],
                        "rowOffset": ae["femaleRowOffset"],
                        "tileSize": ae["tileSize"],
                        "maskTileSize": ae["maskTileSize"],
                        "frames": ae["frames"],
                        "frameMs": ae["frameMs"],
                        "previewIdx": ae["previewIdx"],
                        "primaryMuscles": ae["primaryMuscles"],
                        "secondaryMuscles": ae["secondaryMuscles"],
                        "subjectBbox": ae["femaleSubjectBbox"],
                        "anchors": ae["femaleAnchors"],
                        "frameAnchors": ae["femaleFrameAnchors"],
                        "motionArrow": ae["femaleMotionArrow"],
                    }
                else:
                    packed_meta[cid] = {
                        "sheet": ae["sheet"],
                        "maskSheet": ae["maskSheet"],
                        "grid": ae["grid"],
                        "atlasGrid": ae["atlasGrid"],
                        "rowOffset": ae["rowOffset"],
                        "tileSize": ae["tileSize"],
                        "maskTileSize": ae["maskTileSize"],
                        "frames": ae["frames"],
                        "frameMs": ae["frameMs"],
                        "previewIdx": ae["previewIdx"],
                        "primaryMuscles": ae["primaryMuscles"],
                        "secondaryMuscles": ae["secondaryMuscles"],
                        "subjectBbox": ae["subjectBbox"],
                        "anchors": ae["anchors"],
                        "frameAnchors": ae["frameAnchors"],
                        "motionArrow": ae["motionArrow"],
                    }
            print(f"REUSED_ATLAS {gender}_atlas_{atlas_num} [{','.join(chunk_ids)}]", flush=True)
            continue
        dirty_jobs.append((atlas_num, chunk_ids))

    def _pack_one(atlas_num: int, chunk_ids: list[str]) -> tuple[dict[str, dict], list[str]]:
        beauty_name = f"{gender}_atlas_{atlas_num}.webp"
        mask_name = f"{gender}_mask_{atlas_num}.webp"
        local_meta: dict[str, dict] = {}
        local_mask_order: list[str] = []
        chunk: list[tuple[str, dict]] = []
        for ex_id in chunk_ids:
            ex_dir = g_work / ex_id
            if not (ex_dir / "meta.json").is_file() and reuse_src_dir is not None:
                _extract_existing_gender(work_dir, reuse_src_dir, gender, only_ids={ex_id})
            meta = json.loads((ex_dir / "meta.json").read_text(encoding="utf-8"))
            if not local_mask_order and meta.get("maskOrder"):
                local_mask_order = list(meta["maskOrder"])
            _write_inspect_sheet(ex_dir, gender, ex_id, meta, sheet_dir)
            chunk.append((ex_id, meta))

        first_meta = chunk[0][1]
        frames_0 = int(first_meta["frames"])
        # Always use uniform 12x2 per 24-frame archetype (<= 7680x8000 <= 8192px) across all packed atlases!
        if frames_0 == 24:
            cols, sub_rows = (12, 2)
        else:
            cols, sub_rows = _grid_for(frames_0)
        w, h = int(first_meta["width"]), int(first_meta["height"])
        mw, mh = int(first_meta.get("maskWidth", w)), int(first_meta.get("maskHeight", h))
        total_rows = sub_rows * len(chunk)

        beauty_atlas = Image.new("RGBA", (cols * w, total_rows * h), (0, 0, 0, 0))
        mask_atlas = Image.new("RGBA", (cols * mw, total_rows * mh), (0, 0, 0, 0))

        for slot_i, (ex_id, meta) in enumerate(chunk):
            ex_dir = g_work / ex_id
            frames_count = int(meta["frames"])
            row_offset = slot_i * sub_rows
            for fi in range(frames_count):
                c = fi % cols
                r = row_offset + (fi // cols)
                b_tile = Image.open(ex_dir / f"frame_{fi:02d}.png").convert("RGBA")
                m_tile = Image.open(ex_dir / f"mask_{fi:02d}.png").convert("RGBA")
                if b_tile.size != (w, h):
                    b_tile = b_tile.resize((w, h), Image.Resampling.LANCZOS)
                if m_tile.size != (mw, mh):
                    m_tile = m_tile.resize((mw, mh), Image.Resampling.NEAREST)
                beauty_atlas.paste(b_tile, (c * w, r * h))
                mask_atlas.paste(m_tile, (c * mw, r * mh))

            local_meta[ex_id] = {
                "sheet": beauty_name,
                "maskSheet": mask_name,
                "grid": [cols, sub_rows],
                "atlasGrid": [cols, total_rows],
                "rowOffset": row_offset,
                "tileSize": [w, h],
                "maskTileSize": [mw, mh],
                "frames": frames_count,
                "frameMs": 58 if frames_count >= 24 else 115,
                "previewIdx": int(meta["previewIdx"]),
                "primaryMuscles": meta["primaryMuscles"],
                "secondaryMuscles": meta["secondaryMuscles"],
                "subjectBbox": _round_nested(meta["subjectBbox"]),
                "anchors": _round_nested(meta["anchors"]),
                "frameAnchors": _round_nested(meta.get("frameAnchors", [])),
                "motionArrow": _round_nested(meta["motionArrow"]),
            }

        _save_webp_under_cap(beauty_atlas, stage / beauty_name, lossless=False)
        _save_webp_under_cap(mask_atlas, stage / mask_name, lossless=True)
        b_kb = (stage / beauty_name).stat().st_size / 1024
        m_kb = (stage / mask_name).stat().st_size / 1024
        names = ",".join(cid for cid, _ in chunk)
        print(f"PACKED_ATLAS {gender}_atlas_{atlas_num} [{names}] grid={cols}x{total_rows} beauty={b_kb:.1f}KB mask={m_kb:.1f}KB", flush=True)
        return local_meta, local_mask_order

    if dirty_jobs:
        pack_workers = min(4, len(dirty_jobs))
        with ThreadPoolExecutor(max_workers=pack_workers) as pool:
            futs = [pool.submit(_pack_one, anum, cids) for anum, cids in dirty_jobs]
            for fut in futs:
                lm, lmo = fut.result()
                packed_meta.update(lm)
                if not mask_order and lmo:
                    mask_order = lmo

    return packed_meta, mask_order


def _pack_gender_thumbs(
    gender: str,
    arch_ids: list[str],
    packed_meta: dict[str, dict],
    work_dir: Path,
    stage: Path,
    fresh_ids: set[str] | None = None,
    reuse_src_dir: Path | None = None,
) -> str:
    """Pack a single compact 16x10 (64x50 tile -> 1024x500) preview contact sheet per gender."""
    if len(arch_ids) > THUMB_COLS * THUMB_ROWS:
        raise RuntimeError(
            f"Too many archetypes ({len(arch_ids)}) for {THUMB_COLS}x{THUMB_ROWS} thumb sheet"
        )
    out_name = f"{gender}_thumbs.webp"
    out_path = stage / out_name
    if (
        fresh_ids is not None
        and len(fresh_ids) == 0
        and reuse_src_dir is not None
        and (reuse_src_dir / out_name).is_file()
        and (reuse_src_dir / "manifest.json").is_file()
    ):
        existing_mf = json.loads((reuse_src_dir / "manifest.json").read_text(encoding="utf-8"))
        existing_archs = existing_mf.get("archetypes", {})
        if (
            existing_mf.get("thumbGrid") == [THUMB_COLS, THUMB_ROWS]
            and existing_mf.get("thumbTileSize") == [THUMB_TILE_W, THUMB_TILE_H]
            and all(
                aid in existing_archs and existing_archs[aid].get("thumbSlot") == idx
                for idx, aid in enumerate(arch_ids)
            )
        ):
            shutil.copy2(reuse_src_dir / out_name, out_path)
            print(f"REUSED_THUMBS {out_name} slots={len(arch_ids)}", flush=True)
            return out_name

    sheet_w = THUMB_COLS * THUMB_TILE_W
    sheet_h = THUMB_ROWS * THUMB_TILE_H
    sheet = Image.new("RGBA", (sheet_w, sheet_h), (0, 0, 0, 0))
    g_work = work_dir / gender
    atlas_cache: dict[str, Image.Image] = {}
    try:
        for slot, ex_id in enumerate(arch_ids):
            entry = packed_meta[ex_id]
            frames_count = max(1, int(entry.get("frames", 24)))
            p_idx = max(0, min(frames_count - 1, int(entry.get("previewIdx", 5))))
            frame_path = g_work / ex_id / f"frame_{p_idx:02d}.png"
            use_work_frame = (fresh_ids is None or ex_id in fresh_ids) and frame_path.is_file()
            if use_work_frame:
                with Image.open(frame_path) as im:
                    tile = im.convert("RGBA")
            else:
                sheet_name = str(entry["sheet"])
                atlas_img = atlas_cache.get(sheet_name)
                if atlas_img is None:
                    atlas_img = Image.open(stage / sheet_name).convert("RGBA")
                    atlas_cache[sheet_name] = atlas_img
                cols = max(1, int(entry["grid"][0]))
                row_off = int(entry.get("rowOffset", 0) or 0)
                tw, th = int(entry["tileSize"][0]), int(entry["tileSize"][1])
                c = p_idx % cols
                r = row_off + (p_idx // cols)
                tile = atlas_img.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th))
            if tile.size != (THUMB_TILE_W, THUMB_TILE_H):
                tile = tile.resize((THUMB_TILE_W, THUMB_TILE_H), Image.Resampling.LANCZOS)
            ox = (slot % THUMB_COLS) * THUMB_TILE_W
            oy = (slot // THUMB_COLS) * THUMB_TILE_H
            sheet.paste(tile, (ox, oy))
    finally:
        for im in atlas_cache.values():
            im.close()

    sheet.save(out_path, format="WEBP", quality=80, alpha_quality=70, method=6)
    size_bytes = out_path.stat().st_size
    if size_bytes > MAX_WEBP_BYTES:
        raise RuntimeError(f"Packed thumb sheet {out_name} exceeded cap: {size_bytes} > {MAX_WEBP_BYTES}")
    print(
        f"PACKED_THUMBS {out_name} slots={len(arch_ids)} grid={THUMB_COLS}x{THUMB_ROWS} "
        f"tile={THUMB_TILE_W}x{THUMB_TILE_H} size={size_bytes / 1024.0:.1f}KB",
        flush=True,
    )
    return out_name


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", type=Path, default=DEFAULT_BLENDER)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--gender", type=str, default="both", choices=("male", "female", "both"))
    parser.add_argument("--exercises", type=str, default=",".join(ALL_ARCHETYPES))
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_v7"))
    parser.add_argument("--rig-cache-dir", type=Path, default=Path("/tmp/alis_demo3d_rig_cache"))
    parser.add_argument("--sheet-dir", type=Path, default=Path("/tmp/alis_demo3d_sheets_v7"))
    parser.add_argument("--log-file", type=Path, default=Path("/tmp/alis_blender_demo3d.log"))
    parser.add_argument("--frames", type=int, default=24)
    parser.add_argument("--width", type=int, default=640)
    parser.add_argument("--height", type=int, default=500)
    parser.add_argument("--mask-scale", type=float, default=0.5)
    parser.add_argument("--samples", type=int, default=24)
    parser.add_argument("--threads", type=int, default=3)
    parser.add_argument("--workers", type=int, default=4, help="Concurrent Blender worker processes")
    parser.add_argument("--nice", type=int, default=2, help="Process nice value (0-19; lower uses more CPU)")
    parser.add_argument("--min-free-ram-gb", type=float, default=5.0, help="Pause launching new workers if MemAvailable falls below this GiB")
    parser.add_argument("--engine", type=str, default="eevee", choices=("eevee", "cycles"))
    parser.add_argument("--frame-indices", type=str, default="")
    parser.add_argument("--extract-existing-male", action="store_true")
    parser.add_argument("--extract-existing-both", action="store_true")
    parser.add_argument("--render-only", action="store_true")
    parser.add_argument("--pack-only", action="store_true")
    parser.add_argument("--skip-render", action="store_true")
    parser.add_argument("--resume", action="store_true", help="Skip archetypes that already have complete meta.json + frames")
    parser.add_argument("--patch-existing", action="store_true", help="Only re-pack atlases containing --exercises; copy untouched atlases byte-for-byte")
    parser.add_argument("--disable-manifest", action="store_true")
    args = parser.parse_args()

    work_dir = args.work_dir.expanduser().resolve()
    rig_cache_dir = args.rig_cache_dir.expanduser().resolve()
    sheet_dir = args.sheet_dir.expanduser().resolve()
    blender_bin = args.blender.expanduser().resolve()
    bundle_path = args.bundle.expanduser().resolve()
    req_ids = [x.strip() for x in args.exercises.split(",") if x.strip()]
    genders = ["male", "female"] if args.gender == "both" else [args.gender]

    if args.extract_existing_both:
        n_m = _extract_existing_gender(work_dir, DEST_DIRS[0], "male")
        n_f = _extract_existing_gender(work_dir, DEST_DIRS[0], "female")
        print(f"EXTRACTED_TOTAL male={n_m} female={n_f}", flush=True)
        if not args.render_only and not args.pack_only and args.skip_render:
            return 0
    elif args.extract_existing_male:
        n = _extract_existing_male(work_dir, DEST_DIRS[0])
        print(f"EXTRACTED_TOTAL count={n}", flush=True)
        if not args.render_only and not args.pack_only and args.skip_render:
            return 0

    t_start = time.time()
    if not args.skip_render and not args.pack_only:
        args.log_file.parent.mkdir(parents=True, exist_ok=True)
        _prewarm_rig_cache(blender_bin, bundle_path, rig_cache_dir, genders, args.log_file)
        jobs: list[tuple[str, int, str]] = []
        for g in genders:
            g_work = work_dir / g
            g_work.mkdir(parents=True, exist_ok=True)
            for idx, ex_id in enumerate(req_ids, 1):
                ex_dir = g_work / ex_id
                if args.resume and (ex_dir / "meta.json").is_file() and all(
                    (ex_dir / f"frame_{i:02d}.png").is_file() and (ex_dir / f"mask_{i:02d}.png").is_file()
                    for i in range(args.frames)
                ):
                    print(f"[{g} {idx:02d}/{len(req_ids):02d}] CACHED {ex_id}", flush=True)
                    continue
                jobs.append((g, idx, ex_id))

        if jobs:
            workers = max(1, int(args.workers))
            nice_val = max(0, min(19, int(args.nice)))
            min_ram_gb = max(1.0, float(args.min_free_ram_gb))
            log_lock = threading.Lock()
            ram_lock = threading.Lock()
            abort_ev = threading.Event()
            done_count = 0
            total_jobs = len(jobs)

            def _run_job(job: tuple[str, int, str]) -> tuple[str, str, int]:
                nonlocal done_count
                g, idx, ex_id = job
                if abort_ev.is_set():
                    return (g, ex_id, 0)
                with ram_lock:
                    while not abort_ev.is_set() and _available_ram_gb() < min_ram_gb:
                        time.sleep(0.75)
                if abort_ev.is_set():
                    return (g, ex_id, 0)
                g_work = work_dir / g
                cmd = [
                    "nice", "-n", str(nice_val), str(blender_bin),
                    "--background", "--factory-startup", "--python-exit-code", "1",
                    "--threads", str(args.threads),
                    "--python", str(RENDER_SCRIPT),
                    "--",
                    "--gender", g,
                    "--bundle", str(bundle_path),
                    "--rig-cache-dir", str(rig_cache_dir),
                    "--exercises", ex_id,
                    "--work-dir", str(g_work),
                    "--frames", str(args.frames),
                    "--width", str(args.width),
                    "--height", str(args.height),
                    "--mask-scale", str(args.mask_scale),
                    "--samples", str(args.samples),
                    "--threads", str(args.threads),
                    "--engine", str(args.engine),
                ]
                if args.frame_indices.strip():
                    cmd.extend(["--frame-indices", args.frame_indices.strip()])
                proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
                with log_lock:
                    with args.log_file.open("a", encoding="utf-8") as log_fp:
                        log_fp.write(f"\n=== JOB gender={g} ex={ex_id} rc={proc.returncode} ===\n")
                        if proc.stdout:
                            log_fp.write(proc.stdout)
                        if proc.stderr:
                            log_fp.write(proc.stderr)
                    if proc.returncode != 0:
                        abort_ev.set()
                        print(f"BLENDER_DEMO3D_FAILED gender={g} ex={ex_id} rc={proc.returncode} see {args.log_file}", file=sys.stderr, flush=True)
                    else:
                        done_count += 1
                        avail = _available_ram_gb()
                        print(
                            f"[{done_count:02d}/{total_jobs:02d} {g} {idx:02d}/{len(req_ids):02d}] RENDERED {ex_id:26s} "
                            f"elapsed={time.time() - t_start:.1f}s freeRAM={avail:.1f}GiB",
                            flush=True,
                        )
                return (g, ex_id, proc.returncode)

            print(
                f"RENDER_POOL_START jobs={total_jobs} workers={workers} threads={args.threads} "
                f"nice={nice_val} minFreeRam={min_ram_gb:.1f}GiB availRam={_available_ram_gb():.1f}GiB",
                flush=True,
            )
            with ThreadPoolExecutor(max_workers=workers) as ex:
                futs = [ex.submit(_run_job, j) for j in jobs]
                for fut in as_completed(futs):
                    _g, _ex_id, rc = fut.result()
                    if rc != 0:
                        return rc

    if args.render_only or args.frame_indices.strip():
        return 0

    sheet_dir.mkdir(parents=True, exist_ok=True)
    stage = work_dir / "stage_demo3d"
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir(parents=True, exist_ok=True)

    pack_ids = list(ALL_ARCHETYPES)
    reuse_dir = DEST_DIRS[0] if args.patch_existing else None
    male_dirty = (set(req_ids) if "male" in genders else set()) if args.patch_existing else None
    female_dirty = (set(req_ids) if "female" in genders else set()) if args.patch_existing else None
    has_existing_female = bool(reuse_dir is not None and (reuse_dir / "female_atlas_0.webp").is_file())
    male_meta, mask_order = _pack_gender_atlases(
        "male", pack_ids, work_dir, stage, sheet_dir, reuse_src_dir=reuse_dir, dirty_ids=male_dirty
    )
    female_meta: dict[str, dict] = {}
    if args.gender in ("female", "both") or has_existing_female or (work_dir / "female" / pack_ids[0] / "meta.json").is_file():
        female_meta, _ = _pack_gender_atlases(
            "female", pack_ids, work_dir, stage, sheet_dir, reuse_src_dir=reuse_dir, dirty_ids=female_dirty
        )

    male_thumb_sheet = _pack_gender_thumbs(
        "male", pack_ids, male_meta, work_dir, stage, fresh_ids=male_dirty, reuse_src_dir=reuse_dir
    )
    female_thumb_sheet = ""
    if female_meta:
        female_thumb_sheet = _pack_gender_thumbs(
            "female", pack_ids, female_meta, work_dir, stage, fresh_ids=female_dirty, reuse_src_dir=reuse_dir
        )

    archetype_entries: dict[str, dict] = {}
    for slot_idx, arch_id in enumerate(pack_ids):
        entry = {
            "id": arch_id,
            **male_meta[arch_id],
            "thumbSheet": male_thumb_sheet,
            "thumbGrid": [THUMB_COLS, THUMB_ROWS],
            "thumbSlot": slot_idx,
        }
        fm = female_meta.get(arch_id)
        if fm:
            entry.update({
                "femaleSheet": fm["sheet"],
                "femaleMaskSheet": fm["maskSheet"],
                "femaleGrid": fm["grid"],
                "femaleAtlasGrid": fm["atlasGrid"],
                "femaleRowOffset": fm["rowOffset"],
                "femaleThumbSheet": female_thumb_sheet,
                "femaleSubjectBbox": fm["subjectBbox"],
                "femaleAnchors": fm["anchors"],
                "femaleFrameAnchors": fm["frameAnchors"],
                "femaleMotionArrow": fm["motionArrow"],
            })
        archetype_entries[arch_id] = entry

    exercise_entries: dict[str, dict] = {}
    for pilot_id, arch_id in PILOT_EXERCISES.items():
        if arch_id not in archetype_entries:
            continue
        ex_work = work_dir / "male" / arch_id
        if not (ex_work / "meta.json").is_file() and reuse_dir is not None:
            _extract_existing_gender(work_dir, reuse_dir, "male", only_ids={arch_id})
        meta = json.loads((ex_work / "meta.json").read_text(encoding="utf-8"))
        frames_count = int(meta["frames"])
        pil_frames = [
            Image.open(ex_work / f"frame_{i:02d}.png").convert("RGBA").resize((512, 400), Image.Resampling.LANCZOS)
            for i in range(frames_count)
        ]
        anim_name = f"{pilot_id}.webp"
        prev_name = f"{pilot_id}-preview.webp"
        anch_name = f"{pilot_id}.anchors.json"
        pil_frames[0].save(
            stage / anim_name,
            format="WEBP",
            save_all=True,
            append_images=pil_frames[1:],
            duration=58 if frames_count >= 24 else 115,
            loop=0,
            quality=86,
            method=6,
        )
        p_idx = max(0, min(frames_count - 1, int(meta["previewIdx"])))
        pil_frames[p_idx].save(stage / prev_name, format="WEBP", quality=88, method=6)
        anchors_doc = {
            "version": 1,
            "id": pilot_id,
            "status": "render3d",
            "size": [int(meta["width"]), int(meta["height"])],
            "subjectBbox": _round_nested(meta["subjectBbox"]),
            "anchors": _round_nested(meta["anchors"]),
            "motionArrow": _round_nested(meta["motionArrow"]),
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
                "inlineAnchors": _round_nested(meta["anchors"]),
            }
        )
        exercise_entries[pilot_id] = ex_entry

    manifest = {
        "version": 3,
        "maskOrder": mask_order,
        "thumbSheet": male_thumb_sheet,
        "femaleThumbSheet": female_thumb_sheet,
        "thumbGrid": [THUMB_COLS, THUMB_ROWS],
        "thumbTileSize": [THUMB_TILE_W, THUMB_TILE_H],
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
