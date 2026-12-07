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
)

PILOT_EXERCISES: dict[str, str] = {
    "Bodyweight_Squat": "squat",
    "Dumbbell_Bicep_Curl": "bicep_curl",
    "Side_Lateral_Raise": "lateral_raise",
}

ARCHS_PER_ATLAS = 2
MAX_WEBP_BYTES = int(1.8 * 1024 * 1024)

SOURCE_MD = """# 3D Exercise Demo & Equipment Assets

All 3D exercise demos combine CC0 Blender Studio realistic Male & Female human mannequins
with inspected, cleaned, and metric-normalized 3D gym/calisthenics equipment models shaded
with cohesive matte **Clay Equipment** materials (cool slate-blue & stone-slate AO clay,
roughness `0.64–0.72`) so Body and Equipment remain unmistakably distinct while sharing
the exact same sculptural clay aesthetic as `BodyMannequin3DCanvas`.

Each of the 48 movement archetypes is rendered for both Male (`1.78m`) and Female (`1.68m`)
rigs at native HD `768×600` (`4×3`, `12` frames) and packed 2-per-atlas (`3072×3600`,
`atlasGrid: [4, 6]`, `rowOffset ∈ {0,3}`) into `male_atlas_{0..23}.webp` /
`female_atlas_{0..23}.webp` paired with 1:1 HD lossless anatomical muscle-ID masks
(`*_mask_{0..23}.webp`, equipment masked to `0`) so `BodyMuscleTint.frag.qsb` dynamically
tints each exercise's Primary and Secondary muscles using the active Alis theme.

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
    expr = (
        "import sys; from pathlib import Path; "
        f"sys.path.insert(0, {str(ROOT / 'scripts/blender')!r}); "
        "import render_exercise_demo3d as red; "
        f"for g in {missing!r}: red._load_or_build_rigged_body({str(bundle_path)!r}, Path({str(rig_cache_dir)!r}), gender=g)"
    )
    print(f"PREWARM_RIG_CACHE genders={missing}", flush=True)
    with log_file.open("a", encoding="utf-8") as log_fp:
        proc = subprocess.run(
            [str(blender_bin), "--background", "--factory-startup", "--threads", "4", "--python-expr", expr],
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


def _extract_existing_male(work_dir: Path, src_dir: Path) -> int:
    mf_path = src_dir / "manifest.json"
    if not mf_path.is_file():
        raise FileNotFoundError(f"Existing manifest missing at {mf_path}")
    mf = json.loads(mf_path.read_text(encoding="utf-8"))
    mask_order = mf.get("maskOrder", [])
    archs = mf.get("archetypes", {})
    male_work = work_dir / "male"
    male_work.mkdir(parents=True, exist_ok=True)
    extracted = 0
    for arch_id, entry in archs.items():
        sheet_path = src_dir / str(entry["sheet"])
        mask_path = src_dir / str(entry["maskSheet"])
        if not sheet_path.is_file() or not mask_path.is_file():
            continue
        cols, rows = int(entry["grid"][0]), int(entry["grid"][1])
        tw, th = int(entry["tileSize"][0]), int(entry["tileSize"][1])
        mw, mh = int(entry["maskTileSize"][0]), int(entry["maskTileSize"][1])
        frames_count = int(entry.get("frames", cols * rows))
        row_off = int(entry.get("rowOffset", 0) or 0)

        out_dir = male_work / arch_id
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
            "gender": "male",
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
            "subjectBbox": _round_nested(entry["subjectBbox"]),
            "anchors": _round_nested(entry["anchors"]),
            "frameAnchors": _round_nested(entry.get("frameAnchors", [])),
            "motionArrow": _round_nested(entry["motionArrow"]),
        }
        (out_dir / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        extracted += 1
        print(f"EXTRACTED_MALE_V4 {arch_id} frames={frames_count}", flush=True)
    return extracted


def _grid_for(frames_count: int) -> tuple[int, int]:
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
        for q in (92, 88, 84, 78):
            img.save(out_path, format="WEBP", quality=q, method=6)
            if out_path.stat().st_size <= MAX_WEBP_BYTES:
                break
    size = out_path.stat().st_size
    if size > MAX_WEBP_BYTES:
        raise RuntimeError(f"Packed WebP {out_path.name} exceeded cap: {size} > {MAX_WEBP_BYTES}")


def _write_inspect_sheet(ex_work: Path, gender: str, ex_id: str, meta: dict, sheet_dir: Path) -> None:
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
) -> tuple[dict[str, dict], list[str]]:
    g_work = work_dir / gender
    packed_meta: dict[str, dict] = {}
    mask_order: list[str] = []

    metas: list[tuple[str, dict]] = []
    for ex_id in arch_ids:
        ex_dir = g_work / ex_id
        meta = json.loads((ex_dir / "meta.json").read_text(encoding="utf-8"))
        if not mask_order and meta.get("maskOrder"):
            mask_order = list(meta["maskOrder"])
        _write_inspect_sheet(ex_dir, gender, ex_id, meta, sheet_dir)
        metas.append((ex_id, meta))

    for atlas_idx in range(0, len(metas), ARCHS_PER_ATLAS):
        chunk = metas[atlas_idx : atlas_idx + ARCHS_PER_ATLAS]
        atlas_num = atlas_idx // ARCHS_PER_ATLAS
        first_meta = chunk[0][1]
        cols, sub_rows = _grid_for(int(first_meta["frames"]))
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

            packed_meta[ex_id] = {
                "sheet": f"{gender}_atlas_{atlas_num}.webp",
                "maskSheet": f"{gender}_mask_{atlas_num}.webp",
                "grid": [cols, sub_rows],
                "atlasGrid": [cols, total_rows],
                "rowOffset": row_offset,
                "tileSize": [w, h],
                "maskTileSize": [mw, mh],
                "frames": frames_count,
                "frameMs": 115,
                "previewIdx": int(meta["previewIdx"]),
                "primaryMuscles": meta["primaryMuscles"],
                "secondaryMuscles": meta["secondaryMuscles"],
                "subjectBbox": _round_nested(meta["subjectBbox"]),
                "anchors": _round_nested(meta["anchors"]),
                "frameAnchors": _round_nested(meta.get("frameAnchors", [])),
                "motionArrow": _round_nested(meta["motionArrow"]),
            }

        beauty_name = f"{gender}_atlas_{atlas_num}.webp"
        mask_name = f"{gender}_mask_{atlas_num}.webp"
        _save_webp_under_cap(beauty_atlas, stage / beauty_name, lossless=False)
        _save_webp_under_cap(mask_atlas, stage / mask_name, lossless=True)
        b_kb = (stage / beauty_name).stat().st_size / 1024
        m_kb = (stage / mask_name).stat().st_size / 1024
        names = ",".join(cid for cid, _ in chunk)
        print(f"PACKED_ATLAS {gender}_atlas_{atlas_num} [{names}] beauty={b_kb:.1f}KB mask={m_kb:.1f}KB", flush=True)

    return packed_meta, mask_order


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", type=Path, default=DEFAULT_BLENDER)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--gender", type=str, default="both", choices=("male", "female", "both"))
    parser.add_argument("--exercises", type=str, default=",".join(ALL_ARCHETYPES))
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_v6"))
    parser.add_argument("--rig-cache-dir", type=Path, default=Path("/tmp/alis_demo3d_rig_cache"))
    parser.add_argument("--sheet-dir", type=Path, default=Path("/tmp/alis_demo3d_sheets_v6"))
    parser.add_argument("--log-file", type=Path, default=Path("/tmp/alis_blender_demo3d.log"))
    parser.add_argument("--frames", type=int, default=12)
    parser.add_argument("--width", type=int, default=768)
    parser.add_argument("--height", type=int, default=600)
    parser.add_argument("--samples", type=int, default=32)
    parser.add_argument("--threads", type=int, default=3)
    parser.add_argument("--workers", type=int, default=3, help="Concurrent Blender worker processes")
    parser.add_argument("--nice", type=int, default=5, help="Process nice value (0-19; lower uses more CPU)")
    parser.add_argument("--min-free-ram-gb", type=float, default=5.0, help="Pause launching new workers if MemAvailable falls below this GiB")
    parser.add_argument("--engine", type=str, default="eevee", choices=("eevee", "cycles"))
    parser.add_argument("--frame-indices", type=str, default="")
    parser.add_argument("--extract-existing-male", action="store_true")
    parser.add_argument("--render-only", action="store_true")
    parser.add_argument("--pack-only", action="store_true")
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
    genders = ["male", "female"] if args.gender == "both" else [args.gender]

    if args.extract_existing_male:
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
                    "--background", "--factory-startup",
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
    male_meta, mask_order = _pack_gender_atlases("male", pack_ids, work_dir, stage, sheet_dir)
    female_meta: dict[str, dict] = {}
    if (work_dir / "female" / pack_ids[0] / "meta.json").is_file():
        female_meta, _ = _pack_gender_atlases("female", pack_ids, work_dir, stage, sheet_dir)

    archetype_entries: dict[str, dict] = {}
    for arch_id in pack_ids:
        entry = {"id": arch_id, **male_meta[arch_id]}
        fm = female_meta.get(arch_id)
        if fm:
            entry.update({
                "femaleSheet": fm["sheet"],
                "femaleMaskSheet": fm["maskSheet"],
                "femaleGrid": fm["grid"],
                "femaleAtlasGrid": fm["atlasGrid"],
                "femaleRowOffset": fm["rowOffset"],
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
            duration=115,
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
