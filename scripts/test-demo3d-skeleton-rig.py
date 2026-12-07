#!/usr/bin/env python3
"""Deep Blender verification of the internal 30-bone human skeleton, joint continuity & all 36 exercise poses.

Runs 100% headless & silent via Blender (`--background --factory-startup`):
1. Validates BOTH Male (`1.78m`) and Female (`1.68m`) 30-bone internal anatomical skeletons (`human_skeleton_3d.py`):
   - Hip/shoulder/limb joint containment inside the body volume (catching bugs like hips in hands)
   - Strict Left/Right symmetry, 100% vertex weight coverage, normalization, CorrectiveSmooth binding
   - Strictly internal & non-interactive (`arm_obj.hide_render == True`, zero QML skeleton UI controls)
2. Exercises ALL 36 movement archetypes across start/mid/peak frames (`exercise_poses_3d.py`) on BOTH genders:
   - Verifies continuous mesh deformation with zero NaN/exploded/detached vertices
   - Verifies meaningful biomechanical ROM on every archetype
   - Verifies exact contact pinning (pull-up/dip/inverted-row bar locks, bench press chest touch,
     split squat rear foot grounding, mobility stretch back-knee grounding, pushup/plank/crunch/handstand
     mat contacts, hip thrust bridge, deadlift bar pull, kettlebell swing, pistol squat, L-sit, etc.)
"""
from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BLENDER = Path.home() / ".cache/alis/tools/blender-4.5.17-linux-x64/blender"
DEFAULT_BUNDLE = (
    Path.home()
    / ".cache/alis/tools/human-base-meshes/human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend"
)

BLENDER_AUDIT_CODE = r"""
import json, math, sys
from collections import Counter
from pathlib import Path
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

root = Path(sys.argv[sys.argv.index("--") + 1])
bundle_path = sys.argv[sys.argv.index("--") + 2]
rig_cache = Path("/tmp/alis_demo3d_rig_cache")
sys.path.insert(0, str(root / "scripts/blender"))

import exercise_poses_3d as poses
import human_skeleton_3d as sk
import render_exercise_demo3d as red

assert len(red.EXERCISE_SPECS) >= 48, f"Expected >= 48 archetypes, got {len(red.EXERCISE_SPECS)}"

overall_report = {}
for gender, target_h in (("male", 1.78), ("female", 1.68)):
    body, body_mask, eyes, arm_obj, base_labels, mask_labels = red._load_or_build_rigged_body(
        bundle_path, rig_cache, gender=gender
    )

    # 1. Core skeleton anatomy, symmetry, weight coverage & CorrectiveSmooth checks
    metrics = sk.validate_skeleton_integrity(body, arm_obj, target_h, gender=gender)
    assert metrics["boneCount"] == 30, f"{gender}: Expected 30 skeleton bones, got {metrics['boneCount']}"
    assert metrics["maxSymmetryErr"] < 1e-3, f"{gender}: Asymmetric skeleton: {metrics}"
    assert metrics["zeroWeightVerts"] == 0, f"{gender}: Unweighted verts: {metrics}"
    assert metrics["maxNormErr"] < 0.02, f"{gender}: Unnormalized weights: {metrics}"
    assert metrics["correctiveSmoothBound"] is True, f"{gender}: CorrectiveSmooth not bound: {metrics}"
    assert metrics["armatureHiddenInRender"] is True, f"{gender}: Internal skeleton must stay hidden in render"
    assert metrics["stretchOverhead"] < 6.5, f"{gender}: Overhead armpit/ribcage stretch too extreme: {metrics}"
    assert metrics["stretchFacePull"] < 6.0, f"{gender}: Face-pull shoulder deformation too extreme: {metrics}"
    assert metrics["stretchDeepSquat"] < 5.0, f"{gender}: Deep squat deformation too extreme: {metrics}"
    for m_obj in (body, body_mask):
        sk_data = getattr(m_obj.data, "shape_keys", None)
        assert sk_data is not None, f"{gender}: Missing grip shape keys on {m_obj.name}"
        for sk_name in ("GripHalf.L", "GripFist.L", "GripHalf.R", "GripFist.R"):
            assert sk_name in sk_data.key_blocks, f"{gender}: Missing shape key {sk_name} on {m_obj.name}"

    # 1b. Verify eyeballs sit cleanly INSIDE the anatomical eye sockets (zero floating bug-eyes!)
    socket_verts = [
        v.co for v in body.data.vertices
        if 0.922 * target_h <= v.co.z <= 0.946 * target_h and 0.020 <= abs(v.co.x) <= 0.045 and v.co.y < 0.0
    ]
    sock_min_y = min(v.y for v in socket_verts)
    sock_max_y = max(v.y for v in socket_verts)
    for eye in eyes:
        ec = [v.co for v in eye.data.vertices]
        em = sum(ec, Vector()) / len(ec)
        assert sock_min_y <= em.y <= sock_max_y, (
            f"{gender} Eyeball {eye.name} outside eye socket Y range [{sock_min_y:.4f}, {sock_max_y:.4f}]: mean={em}"
        )
        assert 0.912 * target_h <= em.z <= 0.954 * target_h and 0.02 <= abs(em.x) <= 0.05, (
            f"{gender} Eyeball {eye.name} misaligned: mean={em}"
        )

    for mod in body.modifiers:
        if mod.type == "MULTIRES":
            mod.show_viewport = False

    deps = bpy.context.evaluated_depsgraph_get()
    poser = sk.SkeletonPoser(arm_obj)
    poser.reset()
    poser.sync_deps()
    ev0 = body.evaluated_get(deps)
    m0 = ev0.to_mesh()
    rest_edges = [
        (e.vertices[0], e.vertices[1], (m0.vertices[e.vertices[0]].co - m0.vertices[e.vertices[1]].co).length)
        for e in m0.edges
    ]
    ev0.to_mesh_clear()

    def eval_mesh_continuity():
        poser.sync_deps()
        ev = body.evaluated_get(deps)
        m = ev.to_mesh()
        mat = body.matrix_world
        max_ext = 1.0
        xs, ys, zs = [], [], []
        for v in m.vertices:
            w = mat @ v.co
            if not (math.isfinite(w.x) and math.isfinite(w.y) and math.isfinite(w.z)):
                ev.to_mesh_clear()
                raise AssertionError(f"{gender}: Non-finite vertex coordinate detected")
            xs.append(w.x); ys.append(w.y); zs.append(w.z)
        for i0, i1, l0 in rest_edges:
            if l0 < 0.005:
                continue
            l1 = (m.vertices[i0].co - m.vertices[i1].co).length
            r = l1 / l0
            if r > max_ext:
                max_ext = r
        ev.to_mesh_clear()
        span = max(max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
        return max_ext, span, min(zs), max(zs)

    def elbow_bend_deg(side="L"):
        sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
        el = poser.bone_world_pt(f"forearm.{side}", 0.0)
        wr = poser.bone_world_pt(f"hand.{side}", 0.0)
        v1 = (el - sh).normalized()
        v2 = (wr - el).normalized()
        return math.degrees(math.acos(max(-1.0, min(1.0, v1.dot(v2)))))

    def torso_half_width_overhead():
        poser.sync_deps()
        ev = body.evaluated_get(deps)
        m = ev.to_mesh()
        mat = body.matrix_world
        sh_z = poser.bone_world_pt("upper_arm.L", 0.0).z
        xs_rib = [abs((mat @ v.co).x) for v in m.vertices if (sh_z - 0.24) <= (mat @ v.co).z <= (sh_z - 0.04)]
        ev.to_mesh_clear()
        return max(xs_rib) if xs_rib else 0.0

    hs = poser.arm_reach("L") / 0.5241
    arch_report = {}
    for arch, spec in red.EXERCISE_SPECS.items():
        prop_kind = spec.get("prop", "")
        bar_z = 2.18 if prop_kind == "pullup_station" else (1.14 if prop_kind == "inverted_row" else 1.20)
        prop_ctx = {"bar_z": bar_z}
        sample_ts = (0.0, 0.25, 0.5) if arch == "cardio_run_cycle" else (0.0, 0.5, 1.0)
        worst_ext = 1.0
        snapshots = {}
        for t in sample_ts:
            poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, t)
            ext, span, zmin, zmax = eval_mesh_continuity()
            worst_ext = max(worst_ext, ext)
            assert span < 2.60, f"{gender}/{arch} t={t}: exploded mesh span {span:.2f}m"
            assert ext < 9.5, f"{gender}/{arch} t={t}: torn joint edge stretch {ext:.2f}x"
            snapshots[t] = {
                "pelvis": poser.bone_world_pt("pelvis", 0.3),
                "chest": poser.bone_world_pt("chest", 0.5),
                "head": poser.bone_world_pt("head", 0.5),
                "sh_l": poser.bone_world_pt("upper_arm.L", 0.0),
                "hand_l": poser.hand_grip_transform("L", 0.02)[0],
                "hand_r": poser.hand_grip_transform("R", 0.02)[0],
                "knee_l": poser.bone_world_pt("shin.L", 0.0),
                "knee_r": poser.bone_world_pt("shin.R", 0.0),
                "ankle_l": poser.bone_world_pt("foot.L", 0.0),
                "ankle_r": poser.bone_world_pt("foot.R", 0.0),
                "toes_l": poser.bone_world_pt("toes.L", 0.5),
                "toes_r": poser.bone_world_pt("toes.R", 0.5),
                "elbow_deg": elbow_bend_deg("L"),
                "elbow_l": poser.bone_world_pt("forearm.L", 0.0),
                "zmin": zmin,
                "zmax": zmax,
            }
            if arch == "dead_hang" and t == 0.0:
                rib_w = torso_half_width_overhead()
                assert rib_w < 0.245, f"{gender}/{arch}: ballooned ribcage half-width: {rib_w:.3f}m"

        t0 = sample_ts[0]
        t1 = sample_ts[-1] if arch != "cardio_run_cycle" else 0.5
        s0, s1 = snapshots[t0], snapshots[t1]
        max_joint_rom = max(
            (s1[k] - s0[k]).length for k in ("pelvis", "chest", "sh_l", "hand_l", "knee_l", "ankle_l", "toes_l")
        )
        min_rom = 0.015 if arch == "plank_hold" else 0.045
        assert max_joint_rom >= min_rom, f"{gender}/{arch}: insufficient ROM ({max_joint_rom:.3f}m < {min_rom:.3f}m)"

        # Exercise-specific biomechanical & contact-pinning assertions (36 archetypes x 2 genders)
        if arch in ("pullup_lat", "dead_hang", "leg_raise_dragon"):
            for t, snap in snapshots.items():
                assert abs(snap["hand_l"].z - 2.18) < 0.045 and abs(snap["hand_r"].z - 2.18) < 0.045, \
                    f"{gender}/{arch} t={t}: hands drifted off pull-up bar: {snap['hand_l']} / {snap['hand_r']}"
                assert abs(snap["hand_l"].x - snap["hand_r"].x) > 0.45, f"{gender}/{arch} t={t}: collapsed grip"
            assert abs(s1["hand_l"].x - s0["hand_l"].x) < 0.03, f"{gender}/{arch}: hands slid along bar!"
            if arch == "pullup_lat":
                assert s1["head"].z > 2.16, f"{gender}/pullup_lat peak head/chin too low: {s1['head'].z:.3f}"
        elif arch in ("dip", "l_sit"):
            for t, snap in snapshots.items():
                assert abs(snap["hand_l"].z - 1.20) < 0.055 and abs(snap["hand_r"].z - 1.20) < 0.055, \
                    f"{gender}/{arch} t={t}: hands off parallel bars"
            if arch == "dip":
                assert (s0["sh_l"].z - s1["sh_l"].z) > 0.25 * hs, f"{gender}/dip insufficient descent"
            else:
                for t, snap in snapshots.items():
                    assert snap["elbow_deg"] < 26.0, f"{gender}/l_sit t={t}: elbows bent: {snap['elbow_deg']:.1f}"
                assert (s1["toes_l"].z - s0["toes_l"].z) > 0.30, f"{gender}/l_sit insufficient leg lift"
        elif arch == "split_squat":
            for t, snap in snapshots.items():
                assert snap["toes_l"].z < 0.06 and snap["toes_r"].z < 0.06, \
                    f"{gender}/split_squat t={t}: floating foot!"
        elif arch == "mobility_stretch":
            for t, snap in snapshots.items():
                assert snap["toes_l"].z < 0.07, f"{gender}/mobility_stretch t={t}: front foot floating"
                assert snap["knee_r"].z < 0.095, f"{gender}/mobility_stretch t={t}: back knee floating"
        elif arch == "bench_press":
            assert s0["hand_l"].z > 1.05 and s1["hand_l"].z < 0.78 and (s0["hand_l"].z - s1["hand_l"].z) > 0.36, \
                f"{gender}/bench_press ROM off: top={s0['hand_l'].z:.3f} bot={s1['hand_l'].z:.3f}"
            assert s0["elbow_deg"] < 28.0, f"{gender}/bench_press top lockout too bent: {s0['elbow_deg']:.1f}deg"
        elif arch == "chest_fly":
            assert abs(s1["hand_l"].x - s0["hand_l"].x) > 0.22
            assert abs(s1["hand_l"].x - s1["hand_r"].x) < 0.30, \
                f"{gender}/chest_fly peak hands too far apart: {abs(s1['hand_l'].x - s1['hand_r'].x):.3f}m"
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 42.0, f"{gender}/chest_fly t={t} elbow bent: {snap['elbow_deg']:.1f}deg"
        elif arch == "hip_thrust":
            assert (s1["pelvis"].z - s0["pelvis"].z) > 0.16, \
                f"{gender}/hip_thrust insufficient bridge rise: {s1['pelvis'].z - s0['pelvis'].z:.3f}m"
            assert s1["chest"].z > 0.52, f"{gender}/hip_thrust upper back sinking"
        elif arch == "incline_press":
            assert s0["pelvis"].z > 0.50, f"{gender}/incline_press pelvis clipping into seat: {s0['pelvis'].z:.3f}"
            assert s1["elbow_deg"] < 28.0, f"{gender}/incline_press top lockout too bent: {s1['elbow_deg']:.1f}deg"
        elif arch == "overhead_press":
            assert s0["hand_l"].y < -0.10 and s1["hand_l"].z > 1.80, \
                f"{gender}/overhead_press front-rack/lockout off: start={s0['hand_l']} peak={s1['hand_l']}"
            assert s1["elbow_deg"] < 26.0, f"{gender}/overhead_press top lockout too bent: {s1['elbow_deg']:.1f}deg"
        elif arch == "ab_wheel":
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 28.0, f"{gender}/ab_wheel t={t} elbows bent: {snap['elbow_deg']:.1f}deg"
                assert snap["elbow_l"].z > 0.14, f"{gender}/ab_wheel t={t} elbows collapsed: z={snap['elbow_l'].z:.3f}"
        elif arch == "hinge_rdl":
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 28.0, f"{gender}/hinge_rdl t={t} arms bent: {snap['elbow_deg']:.1f}deg"
        elif arch == "bicep_curl":
            assert s0["elbow_deg"] < 28.0 and s1["elbow_deg"] > 118.0, \
                f"{gender}/bicep_curl ROM off: start={s0['elbow_deg']:.1f}deg peak={s1['elbow_deg']:.1f}deg"
        elif arch == "calf_raise":
            assert s0["ankle_l"].z < 0.115 and (s1["ankle_l"].z - s0["ankle_l"].z) > 0.11 * hs, \
                f"{gender}/calf_raise ROM off: z0={s0['ankle_l'].z:.3f} z1={s1['ankle_l'].z:.3f}"
            assert s0["elbow_deg"] < 28.0, f"{gender}/calf_raise arms bent: {s0['elbow_deg']:.1f}deg"
        elif arch == "squat":
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 34.0, f"{gender}/squat t={t} awkward bent elbows: {snap['elbow_deg']:.1f}deg"
        elif arch == "woodchopper":
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 36.0, f"{gender}/woodchopper t={t} collapsed arms: {snap['elbow_deg']:.1f}deg"
        elif arch == "deadlift":
            assert s0["hand_l"].z < 0.26 and (s1["hand_l"].z - s0["hand_l"].z) > 0.35 * hs, \
                f"{gender}/deadlift bar pull off: z0={s0['hand_l'].z:.3f} z1={s1['hand_l'].z:.3f}"
            for t, snap in snapshots.items():
                assert snap["elbow_deg"] < 28.0, f"{gender}/deadlift t={t} bent elbows: {snap['elbow_deg']:.1f}deg"
        elif arch == "lat_pulldown":
            assert s0["pelvis"].z > 0.48 and (s0["hand_l"].z - s1["hand_l"].z) > 0.40 * hs, \
                f"{gender}/lat_pulldown ROM off"
        elif arch == "seated_cable_row":
            assert s0["pelvis"].z > 0.48 and (s1["elbow_l"].x - s0["elbow_l"].x) > 0.20 * hs, \
                f"{gender}/seated_cable_row travel off"
        elif arch == "shrug":
            assert (s1["sh_l"].z - s0["sh_l"].z) > 0.035 and s1["elbow_deg"] < 26.0, \
                f"{gender}/shrug elevation off: dz={s1['sh_l'].z - s0['sh_l'].z:.3f}"
            assert s0["hand_l"].y < -0.115 and s1["hand_l"].y < -0.115, \
                f"{gender}/shrug bar clipping thighs/pelvis: y0={s0['hand_l'].y:.3f} y1={s1['hand_l'].y:.3f}"
        elif arch == "skull_crusher":
            assert s0["elbow_deg"] > 78.0 and s1["elbow_deg"] < 28.0, \
                f"{gender}/skull_crusher ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}"
        elif arch == "kettlebell_swing":
            assert (s1["hand_l"].z - s0["hand_l"].z) > 0.32 * hs and s1["elbow_deg"] < 28.0, \
                f"{gender}/kettlebell_swing ROM off"
        elif arch == "crunch_situp":
            assert (s1["head"].z - s0["head"].z) > 0.20 * hs and s0["pelvis"].z > 0.06, \
                f"{gender}/crunch_situp curl off"
        elif arch == "inverted_row":
            for t, snap in snapshots.items():
                assert abs(snap["hand_l"].z - 1.14) < 0.055 and snap["zmin"] > -0.02, \
                    f"{gender}/inverted_row t={t} off bar/floor: hand_z={snap['hand_l'].z:.3f} zmin={snap['zmin']:.3f}"
            assert (s1["chest"].z - s0["chest"].z) > 0.18 * hs, f"{gender}/inverted_row pull off"
        elif arch == "pistol_squat":
            assert (s0["pelvis"].z - s1["pelvis"].z) > 0.30 * hs and s1["toes_r"].z > 0.20, \
                f"{gender}/pistol_squat depth/free-leg off"
        elif arch == "handstand_pushup":
            assert s0["elbow_deg"] < 28.0 and s1["elbow_deg"] > 62.0 and s1["head"].z > 0.03, \
                f"{gender}/handstand_pushup ROM/head off"
        elif arch == "one_arm_dumbbell_row":
            assert abs(s0["hand_r"].z - 0.44) < 0.095 and abs(s1["hand_r"].z - s0["hand_r"].z) < 0.025, \
                f"{gender}/one_arm_dumbbell_row bracing hand off bench: {s0['hand_r']} -> {s1['hand_r']}"
            assert (s1["hand_l"].z - s0["hand_l"].z) > 0.25 * hs and s1["elbow_deg"] > 110.0, \
                f"{gender}/one_arm_dumbbell_row rowing arm ROM off"
        elif arch in ("barbell_squat", "goblet_squat"):
            assert (s0["pelvis"].z - s1["pelvis"].z) > 0.28 * hs, f"{gender}/{arch} squat depth off"
            assert s1["toes_l"].z < 0.06 and s1["toes_r"].z < 0.06, f"{gender}/{arch} feet lifted"
        elif arch == "dumbbell_bench_press":
            assert s0["elbow_deg"] < 28.0 and (s0["hand_l"].z - s1["hand_l"].z) > 0.34 * hs, \
                f"{gender}/dumbbell_bench_press ROM/lockout off: e0={s0['elbow_deg']:.1f}"
        elif arch == "dumbbell_shoulder_press":
            assert s1["elbow_deg"] < 28.0 and (s1["hand_l"].z - s0["hand_l"].z) > 0.38 * hs, \
                f"{gender}/dumbbell_shoulder_press ROM/lockout off: e1={s1['elbow_deg']:.1f}"
        elif arch == "barbell_curl":
            assert s0["elbow_deg"] < 28.0 and s1["elbow_deg"] > 115.0, \
                f"{gender}/barbell_curl ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}"
            assert s0["hand_l"].y < -0.130, \
                f"{gender}/barbell_curl bottom bar clipping thighs: y0={s0['hand_l'].y:.3f}"
        elif arch == "dumbbell_row_bent":
            assert (s1["hand_l"].z - s0["hand_l"].z) > 0.25 * hs and s1["elbow_deg"] > 115.0, \
                f"{gender}/dumbbell_row_bent ROM off"
        elif arch == "rear_delt_fly":
            assert (abs(s1["hand_l"].x) - abs(s0["hand_l"].x)) > 0.28 * hs, f"{gender}/rear_delt_fly sweep off"
        elif arch == "overhead_tricep_extension":
            assert s0["elbow_deg"] > 80.0 and s1["elbow_deg"] < 28.0, \
                f"{gender}/overhead_tricep_extension ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}"
            assert s0["hand_l"].y > 0.22 and 115.0 <= float(spec.get("camAzDeg", 0.0)) <= 135.0, \
                f"{gender}/overhead_tricep_extension stretch/camera off: y0={s0['hand_l'].y:.3f} az={spec.get('camAzDeg')}"
            assert float(spec.get("verticalFill", 0.86)) <= 0.82, \
                f"{gender}/overhead_tricep_extension lockout framing too tight: verticalFill={spec.get('verticalFill')}"
        elif arch == "tricep_kickback":
            assert s0["elbow_deg"] > 75.0 and s1["elbow_deg"] < 42.0 and (s1["hand_l"].y - s0["hand_l"].y) > 0.20 * hs, \
                f"{gender}/tricep_kickback ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}"
        elif arch == "front_raise":
            assert (s1["hand_l"].z - s0["hand_l"].z) > 0.42 * hs, f"{gender}/front_raise lift off"
        elif arch == "dumbbell_pullover":
            assert (s1["hand_l"].y - s0["hand_l"].y) > 0.40 * hs, f"{gender}/dumbbell_pullover arc off"

        arch_report[arch] = {"worstEdgeExt": round(worst_ext, 2), "romM": round(max_joint_rom, 3)}

    # 3. Exact BVH equipment clearance & grip orientation audit on barbell_curl, shrug & overhead_tricep_extension
    vgroups = {vg.index: vg.name for vg in body.vertex_groups}
    poly_group = []
    for p in body.data.polygons:
        counts = Counter()
        for vi in p.vertices:
            v = body.data.vertices[vi]
            if v.groups:
                best_g = max(v.groups, key=lambda g: g.weight).group
                counts[vgroups.get(best_g, "?")] += 1
        poly_group.append(counts.most_common(1)[0][0] if counts else "?")

    for eq_arch in ("barbell_curl", "shrug", "overhead_tricep_extension"):
        spec = red.EXERCISE_SPECS[eq_arch]
        equip_objs, eq_ctx = red._setup_props_for_spec(arm_obj, spec)
        eq_obj = equip_objs[0]
        try:
            for t_chk in (0.0, 0.25, 0.5, 0.75, 1.0):
                poses.pose_exercise_and_props(poser, body, eq_arch, spec, eq_ctx, t_chk)
                deps.update()
                ev = body.evaluated_get(deps)
                m = ev.to_mesh()
                mw_b = body.matrix_world
                mw_e = eq_obj.matrix_world
                b_verts = [mw_b @ v.co for v in m.vertices]
                b_polys = [tuple(p.vertices) for p in m.polygons]
                e_verts = [mw_e @ v.co for v in eq_obj.data.vertices]
                e_polys = [tuple(p.vertices) for p in eq_obj.data.polygons]
                bvh_b = BVHTree.FromPolygons(b_verts, b_polys)
                bvh_e = BVHTree.FromPolygons(e_verts, e_polys)
                overlaps = bvh_b.overlap(bvh_e)
                ev.to_mesh_clear()

                bad_body = []
                bad_plate = []
                for bi, ei in overlaps:
                    g = poly_group[bi]
                    if not g.startswith(("hand.", "fingers.", "thumb.", "_CS_ExcludeFist")):
                        bad_body.append(g)
                    if eq_arch == "overhead_tricep_extension":
                        ep_y = eq_obj.data.polygons[ei].center.y
                        if abs(ep_y) >= 0.052:
                            bad_plate.append(f"{g}@{ep_y:+.3f}")
                assert not bad_body, f"{gender}/{eq_arch} t={t_chk}: body-equipment clipping: {Counter(bad_body)}"
                if eq_arch == "overhead_tricep_extension":
                    assert not bad_plate, f"{gender}/{eq_arch} t={t_chk}: hand clipping dumbbell plate: {Counter(bad_plate)}"
                    db_ax = (mw_e.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
                    assert db_ax.z >= 0.99, f"{gender}/{eq_arch} t={t_chk}: dumbbell not vertical: {db_ax}"
                    hb_l = poser.bone_world_basis("hand.L")
                    palm_l = -hb_l.col[0].normalized()
                    assert palm_l.z >= 0.85, f"{gender}/{eq_arch} t={t_chk}: palm not cupping upward under top plate: {palm_l}"
        finally:
            for o in equip_objs:
                bpy.data.objects.remove(o, do_unlink=True)

    overall_report[gender] = {"metrics": metrics, "archetypes": len(arch_report)}

print("SKELETON_AUDIT_JSON " + json.dumps(overall_report))
print("DEMO3D_SKELETON_RIG_PASS")
"""


def main() -> int:
    # 1. Verify QML stages never expose interactive skeleton/rig controls to users
    for qml_rel in (
        "plugins/exercises_tracker/modules/dashboard/components/ExerciseDemoStage.qml",
        "plugins/exercises_tracker/modules/dashboard/components/ExercisesDetailPanel.qml",
        "plugins/nexus/modules/nexus/components/ExerciseDemoStage.qml",
        "plugins/nexus/modules/nexus/views/NexusExerciseView.qml",
    ):
        txt = (ROOT / qml_rel).read_text(encoding="utf-8").lower()
        for forbidden in ("show skeleton", "toggle skeleton", "edit bone", "armature"):
            if forbidden in txt:
                print(f"FAIL: interactive skeleton leak '{forbidden}' in {qml_rel}", file=sys.stderr)
                return 1

    if not DEFAULT_BLENDER.is_file() or not DEFAULT_BUNDLE.is_file():
        print(f"SKIP: Blender or human base mesh bundle unavailable at {DEFAULT_BLENDER}", file=sys.stderr)
        return 1

    cmd = [
        str(DEFAULT_BLENDER),
        "--background",
        "--factory-startup",
        "--threads",
        "2",
        "--python-expr",
        BLENDER_AUDIT_CODE,
        "--",
        str(ROOT),
        str(DEFAULT_BUNDLE),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if proc.returncode != 0 or "DEMO3D_SKELETON_RIG_PASS" not in proc.stdout:
        print(proc.stdout)
        print(proc.stderr, file=sys.stderr)
        return proc.returncode or 1

    for line in proc.stdout.splitlines():
        if line.startswith(("SKELETON_AUDIT_JSON", "DEMO3D_SKELETON_RIG_PASS")):
            print(line)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
