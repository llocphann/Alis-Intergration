# 3D Exercise Demo & Equipment Assets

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
