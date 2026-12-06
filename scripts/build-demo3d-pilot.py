#!/usr/bin/env python3
"""Build 3D pilot exercise demo WebPs, anchors, contact sheets, and Nexus mirrors."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BLENDER = Path.home() / ".cache/alis/tools/blender-4.5.17-linux-x64/blender"
DEFAULT_BUNDLE = Path.home() / ".cache/alis/tools/human-base-meshes/human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend"
RENDER_SCRIPT = ROOT / "scripts/blender/render_exercise_demo3d.py"

DEST_DIRS = (
    ROOT / "plugins/exercises_tracker/modules/dashboard/components/demo3d",
    ROOT / "plugins/nexus/modules/nexus/components/demo3d",
)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", type=Path, default=DEFAULT_BLENDER)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--exercises", type=str, default="Bodyweight_Squat,Dumbbell_Bicep_Curl,Side_Lateral_Raise")
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_render"))
    parser.add_argument("--sheet-dir", type=Path, default=Path("/tmp/alis_demo3d_sheets"))
    parser.add_argument("--log-file", type=Path, default=Path("/tmp/alis_blender_demo3d.log"))
    parser.add_argument("--frames", type=int, default=16)
    parser.add_argument("--width", type=int, default=480)
    parser.add_argument("--height", type=int, default=360)
    parser.add_argument("--samples", type=int, default=28)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--frame-indices", type=str, default="")
    parser.add_argument("--skip-render", action="store_true")
    parser.add_argument("--disable-manifest", action="store_true")
    args = parser.parse_args()

    work_dir = args.work_dir.expanduser().resolve()
    sheet_dir = args.sheet_dir.expanduser().resolve()
    req_ids = [x.strip() for x in args.exercises.split(",") if x.strip()]

    if not args.skip_render:
        cmd = [
            str(args.blender.expanduser().resolve()),
            "--background",
            str(args.bundle.expanduser().resolve()),
            "--python",
            str(RENDER_SCRIPT),
            "--",
            "--exercises",
            ",".join(req_ids),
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
        args.log_file.parent.mkdir(parents=True, exist_ok=True)
        with args.log_file.open("w", encoding="utf-8") as log_fp:
            proc = subprocess.run(["nice", "-n", "10", *cmd], stdout=log_fp, stderr=subprocess.STDOUT, check=False)
        if proc.returncode != 0:
            print(f"BLENDER_DEMO3D_FAILED rc={proc.returncode} see {args.log_file}", file=sys.stderr)
            return proc.returncode

    sheet_dir.mkdir(parents=True, exist_ok=True)
    manifest_entries: dict[str, dict] = {}
    stage = work_dir / "stage_demo3d"
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir(parents=True, exist_ok=True)

    for ex_id in req_ids:
        ex_work = work_dir / ex_id
        meta = json.loads((ex_work / "meta.json").read_text(encoding="utf-8"))
        rendered_idxs = [int(i) for i in meta["renderedIndices"]]
        cols = min(4, len(rendered_idxs))
        rows = (len(rendered_idxs) + cols - 1) // cols
        w, h = int(meta["width"]), int(meta["height"])
        sheet = Image.new("RGB", (cols * w, rows * h), (0x16, 0x19, 0x20))
        draw = ImageDraw.Draw(sheet)
        for k, fi in enumerate(rendered_idxs):
            im = Image.open(ex_work / f"frame_{fi:02d}.png").convert("RGBA")
            ox, oy = (k % cols) * w, (k // cols) * h
            sheet.paste(im, (ox, oy), im)
            draw.text((ox + 8, oy + 6), f"{ex_id} f={fi:02d}", fill=(225, 230, 235))
        sheet_path = sheet_dir / f"{ex_id}_sheet.png"
        sheet.save(sheet_path)
        print(f"DEMO_SHEET path={sheet_path}", flush=True)

        if args.frame_indices.strip():
            continue

        frames_count = int(meta["frames"])
        pil_frames = [Image.open(ex_work / f"frame_{i:02d}.png").convert("RGBA") for i in range(frames_count)]
        anim_name = f"{ex_id}.webp"
        prev_name = f"{ex_id}-preview.webp"
        anch_name = f"{ex_id}.anchors.json"
        pil_frames[0].save(
            stage / anim_name,
            format="WEBP",
            save_all=True,
            append_images=pil_frames[1:],
            duration=90,
            loop=0,
            quality=86,
            method=6,
        )
        p_idx = max(0, min(frames_count - 1, int(meta["previewIdx"])))
        pil_frames[p_idx].save(stage / prev_name, format="WEBP", quality=88, method=6)
        anchors_doc = {
            "version": 1,
            "id": ex_id,
            "status": "render3d",
            "size": [w, h],
            "subjectBbox": meta["subjectBbox"],
            "anchors": meta["anchors"],
            "motionArrow": meta["motionArrow"],
        }
        (stage / anch_name).write_text(json.dumps(anchors_doc, indent=2) + "\n", encoding="utf-8")
        print(
            f"DEMO_BUILT id={ex_id} anim_kb={(stage / anim_name).stat().st_size / 1024:.1f} "
            f"prev_kb={(stage / prev_name).stat().st_size / 1024:.1f}",
            flush=True,
        )
        manifest_entries[ex_id] = {
            "id": ex_id,
            "animation": anim_name,
            "preview": prev_name,
            "anchors": anch_name,
            "primaryMuscles": meta["primaryMuscles"],
            "secondaryMuscles": meta["secondaryMuscles"],
        }

    if not args.frame_indices.strip():
        manifest = {
            "version": 1,
            "exercises": {} if args.disable_manifest else manifest_entries,
        }
        (stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        for dst in DEST_DIRS:
            if dst.exists():
                shutil.rmtree(dst)
            shutil.copytree(stage, dst)
            print(f"SYNCED_DEMO3D dst={dst}", flush=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
