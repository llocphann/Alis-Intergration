#!/usr/bin/env python3
"""Biomechanically accurate 3D pose & contact-pinning choreography for all 36 exercise archetypes.

Drives the internal 30-bone anatomical skeleton (`human_skeleton_3d.SkeletonPoser`) with exact
2-bone arm/leg IK, physiological scapulohumeral clavicle glide, pronation/supination twist
distribution, wrapped finger grips, gender-proportional scaling, and floor/mat/bench/bar contact pinning.
"""
from __future__ import annotations

import math

import bpy
from mathutils import Matrix, Vector

import gym_equipment_3d as eq
import human_skeleton_3d as sk


def _ease(rep_t: float) -> float:
    t = max(0.0, min(1.0, float(rep_t)))
    return 0.5 - 0.5 * math.cos(math.pi * t)


def _body_min_z(body: bpy.types.Object) -> float:
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = body.evaluated_get(deps)
    mesh = ev.to_mesh()
    mat = body.matrix_world
    min_z = min((mat @ v.co).z for v in mesh.vertices)
    ev.to_mesh_clear()
    return min_z


def _dir_pitch_x(deg_from_down: float, side_deg: float = 0.0) -> Vector:
    """Direction starting from -Z pitched forward (-Y) by deg_from_down (>0 forward, <0 back)."""
    r = math.radians(deg_from_down)
    sr = math.radians(side_deg)
    return Vector((math.sin(sr), -math.sin(r) * math.cos(sr), -math.cos(r) * math.cos(sr))).normalized()


def _pin_standing_feet(
    poser: sk.SkeletonPoser,
    stance_half_x: float = 0.165,
    ankle_y: float = 0.02,
    ankle_z: float = 0.098,
    toe_out_deg: float = 8.0,
    yaw_deg: float = 0.0,
    stagger_y: float = 0.0,
    body_offset_x: float = 0.0,
) -> None:
    """Plant both feet flat and stationary on Z=0 floor via exact 2-bone leg IK."""
    qz = sk._qz(yaw_deg)
    origin = Vector((body_offset_x, 0.0, 0.0))
    for side, s in (("L", 1.0), ("R", -1.0)):
        sy = (-stagger_y if side == "L" else stagger_y)
        local_ank = Vector((s * stance_half_x, ankle_y + sy, ankle_z))
        ank_w = origin + (qz @ local_ank)
        rad = math.radians(s * toe_out_deg)
        f_dir = (qz @ Vector((math.sin(rad), -math.cos(rad), 0.0))).normalized()
        k_pole = (qz @ Vector((math.sin(rad) * 0.9, -math.cos(rad), 0.12))).normalized()
        poser.solve_leg_ik(side, ank_w, k_pole, foot_dir_world=f_dir, toe_dir_world=f_dir)


def _sync_dumbbells(poser: sk.SkeletonPoser, prop_ctx: dict) -> None:
    dbs = prop_ctx.get("dumbbells")
    if not dbs:
        return
    for side in ("L", "R"):
        db = dbs.get(side)
        if db is None:
            continue
        center, rot_m = poser.hand_grip_transform(side, palm_offset=0.026)
        db.matrix_world = Matrix.Translation(center) @ rot_m.to_4x4()


def _sync_single_dumbbell(
    poser: sk.SkeletonPoser,
    prop_ctx: dict,
    axis_y: Vector | None = None,
    shift_along_y: float = 0.0,
) -> None:
    """Position a single shared dumbbell cleanly between both hands (goblet, overhead tricep, pullover)."""
    db = prop_ctx.get("single_dumbbell")
    if db is None:
        return
    pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
    pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
    mid = (pl + pr) * 0.5
    y_ax = axis_y.normalized() if (axis_y is not None and axis_y.length > 1e-4) else Vector((0.0, 0.0, 1.0))
    ref = Vector((1.0, 0.0, 0.0)) if abs(y_ax.x) < 0.9 else Vector((0.0, 1.0, 0.0))
    z_ax = ref.cross(y_ax).normalized()
    x_ax = y_ax.cross(z_ax).normalized()
    rot_m = Matrix((x_ax, y_ax, z_ax)).transposed()
    db.matrix_world = Matrix.Translation(mid + y_ax * shift_along_y) @ rot_m.to_4x4()


def _sync_barbell_at(prop_ctx: dict, center: Vector, axis_x: Vector = Vector((1.0, 0.0, 0.0))) -> None:
    bb = prop_ctx.get("barbell")
    if bb is None:
        return
    bb.location = center
    rot = axis_x.normalized().to_track_quat("X", "Z").to_euler()
    bb.rotation_euler = rot


def _sync_barbell_from_hands(poser: sk.SkeletonPoser, prop_ctx: dict, palm_offset: float = 0.026) -> None:
    bb = prop_ctx.get("barbell")
    if bb is None:
        return
    pl, _ = poser.hand_grip_transform("L", palm_offset=palm_offset)
    pr, _ = poser.hand_grip_transform("R", palm_offset=palm_offset)
    mid = (pl + pr) * 0.5
    axis = pl - pr
    if axis.length > 0.05:
        _sync_barbell_at(prop_ctx, mid, axis.normalized())
    else:
        _sync_barbell_at(prop_ctx, mid)


def _sync_kettlebell(poser: sk.SkeletonPoser, prop_ctx: dict) -> None:
    kb = prop_ctx.get("kettlebell")
    if kb is None:
        return
    pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
    pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
    grip_mid = (pl + pr) * 0.5
    sh_mid = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
    # Handle points back toward shoulders so heavy bell swings radially outward;
    # measured KB top-handle centerline is exact local Z=0.244m
    z_axis = sh_mid - grip_mid
    if z_axis.length < 1e-4:
        z_axis = Vector((0.0, 0.0, 1.0))
    z_axis.normalize()
    x_axis = pl - pr
    if x_axis.length < 1e-4:
        x_axis = Vector((1.0, 0.0, 0.0))
    y_axis = z_axis.cross(x_axis)
    if y_axis.length < 1e-4:
        y_axis = Vector((0.0, 1.0, 0.0))
    y_axis.normalize()
    x_axis = y_axis.cross(z_axis).normalized()
    rot_m = Matrix((x_axis, y_axis, z_axis)).transposed()
    kb.matrix_world = Matrix.Translation(grip_mid - z_axis * 0.244) @ rot_m.to_4x4()


def pose_exercise_and_props(
    poser: sk.SkeletonPoser,
    body: bpy.types.Object,
    arch: str,
    spec: dict,
    prop_ctx: dict,
    rep_t: float,
) -> None:
    """Apply exact biomechanical skeletal pose, contact pinning & equipment sync for rep_t in [0..1]."""
    poser.reset()
    u = _ease(rep_t)
    arm_obj = poser.arm_obj
    explicit_bar_pos: Vector | None = None
    single_db_axis: Vector | None = None
    single_db_shift: float = 0.0
    cable_handle_axis: Vector | None = None

    arm_r = poser.arm_reach("L")
    fore_l = poser.forearm_len("L")
    ank_z = poser.ankle_rest_z("L")
    sh_x_rest = poser.shoulder_rest_x("L")
    hs = arm_r / 0.5241

    # =========================================================================
    # 1. LOWER BODY & FULL-BODY COMPOUND LIFTS
    # =========================================================================
    if arch == "squat":
        arm_obj.location = Vector((0.0, 0.21 * hs * u, -0.39 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=18.0 * u,
            spine_lo_pitch=24.0 * u,
            spine_hi_pitch=27.0 * u,
            chest_pitch=27.0 * u,
            neck_pitch=10.0 * u,
            head_pitch=2.0 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=11.0)
        poser.sync_deps()
        ang = math.radians(10.0 + 78.0 * u)
        reach = 0.635 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = Vector((
                s * (sh_x_rest + 0.046 - 0.042 * u),
                sh.y - reach * math.sin(ang),
                sh.z - reach * math.cos(ang),
            ))
            pole = Vector((s * 0.24, 0.45, -0.86)).normalized()
            palm = Vector((-s, 0.0, -0.15)).normalized()
            poser.solve_arm_ik(side, hand_t, pole, palm_dir_world=palm, grip_curl=0.30)

    elif arch == "split_squat":
        pelvis_z_off = (-0.09 - 0.30 * u) * hs
        arm_obj.location = Vector((0.0, 0.03 * hs, pelvis_z_off))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=6.0 + 4.0 * u,
            spine_lo_pitch=7.0 + 5.0 * u,
            spine_hi_pitch=7.0 + 5.0 * u,
            chest_pitch=6.0 + 5.0 * u,
            neck_pitch=2.0,
            head_pitch=0.0,
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.29 * hs, ank_z)),
            Vector((0.10, -1.0, 0.10)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        rear_ank = Vector((-0.155 * hs, 0.42 * hs, (0.148 + 0.028 * u) * hs))
        poser.solve_leg_ik(
            "R",
            rear_ank,
            Vector((-0.08, -1.0, -0.15)),
            foot_dir_world=Vector((0.0, -0.42, -0.91)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
            foot_up_world=Vector((0.0, 0.0, 1.0)),
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = Vector((s * (sh_x_rest + 0.125 * hs), sh.y + 0.03, max(0.32 * hs, sh.z - 0.560 * hs)))
            poser.solve_arm_ik(
                side, hand_t, Vector((s * 0.24, 0.95, -0.20)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "hinge_rdl":
        hinge = 3.0 + 70.0 * u
        arm_obj.location = Vector((0.0, 0.01 + 0.27 * hs * u, -0.005 - 0.055 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.94,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.85,
            head_pitch=hinge * 0.72,
        )
        _pin_standing_feet(poser, stance_half_x=0.148 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=5.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = min(sh_l.y - 0.03, -0.135 - 0.018 * u)
        # Full straight-arm reach while barbell syncs directly from curled hands (0.0mm detachment!)
        bar_z = max(0.22, sh_l.z - 0.655 * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.080), bar_y, bar_z)),
                Vector((s * 0.22, 0.95, 0.18)),
                palm_dir_world=Vector((0.0, 1.0, 0.0)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "hip_thrust":
        torso_deg = -42.0 - 46.0 * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_deg,
            spine_lo_pitch=torso_deg,
            spine_hi_pitch=torso_deg,
            chest_pitch=torso_deg - 2.0,
            neck_pitch=4.0 - 20.0 * u,
            head_pitch=14.0 - 16.0 * u,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.06 - ch_pt.y, 0.588 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.195 * hs, -0.66 * hs, ank_z)),
                Vector((s * 0.15, -0.35, 0.92)),
                foot_dir_world=Vector((s * 0.12, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.12, -0.99, 0.0)),
            )
        poser.sync_deps()
        hip_j = 0.5 * (poser.bone_world_pt("thigh.L", 0.0) + poser.bone_world_pt("thigh.R", 0.0))
        kn_j = 0.5 * (poser.bone_world_pt("shin.L", 0.0) + poser.bone_world_pt("shin.R", 0.0))
        th_dir = (kn_j - hip_j).normalized()
        th_up = Vector((0.0, th_dir.z, -th_dir.y)).normalized()
        if th_up.z < 0.0:
            th_up = -th_up
        # Seat barbell squarely ON TOP of the anterior hip crease right above skin surface (ZERO thigh clipping, easy arm reach!)
        bar_pt = hip_j + th_dir * ((0.115 * (1.0 - u) + 0.045 * u) * hs) + th_up * ((0.148 * (1.0 - u) + 0.192 * u) * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.105), bar_pt.y, bar_pt.z)),
                Vector((s * 0.62, 0.48, -0.62)).normalized(),
                palm_dir_world=(-th_up).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "leg_curl_nordic":
        # Nordic Hamstring Curl: knees pinned solidly on mat (Z=0.068), straight thigh-torso pivots at knees
        lean_deg = 10.0 + 54.0 * u
        lean_r = math.radians(lean_deg)
        L_thigh = (arm_obj.data.bones["thigh.L"].tail_local - arm_obj.data.bones["thigh.L"].head_local).length
        knee_y = 0.04
        knee_z = 0.078
        # Compute exact hip position rotating straight forward around fixed knee pivot
        hip_y = knee_y - L_thigh * math.sin(lean_r)
        hip_z = knee_z + L_thigh * math.cos(lean_r)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=lean_deg,
            spine_lo_pitch=lean_deg,
            spine_hi_pitch=lean_deg,
            chest_pitch=lean_deg,
            neck_pitch=lean_deg * 0.82,
            head_pitch=lean_deg * 0.68,
        )
        poser.sync_deps()
        h_cur = 0.5 * (poser.bone_world_pt("thigh.L", 0.0) + poser.bone_world_pt("thigh.R", 0.0))
        arm_obj.location = Vector((0.0, hip_y - h_cur.y, hip_z - h_cur.z))
        poser.sync_deps()
        # Thighs align collinear with torso down to fixed knee; shins & plantar-flexed feet rest atop mat
        thigh_dir = Vector((0.0, math.sin(lean_r), -math.cos(lean_r))).normalized()
        shin_dir = Vector((0.0, 1.0, 0.02)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=thigh_dir,
                shin_dir=shin_dir,
                knee_fwd_hint=Vector((0.0, -math.cos(lean_r), -math.sin(lean_r))),
                foot_dir=Vector((0.0, 0.96, -0.28)).normalized(),
                toe_dir=Vector((0.0, 1.0, -0.02)).normalized(),
                foot_up=Vector((0.0, -0.28, -0.96)),
            )
        poser.sync_deps()
        # Arms held bent ready in front of chest (natural athletic catch guard)
        ch_pt = poser.bone_world_pt("chest", 0.45)
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = ch_b.col[2].normalized()
        ch_down = (-ch_b.col[1]).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ht = ch_pt + Vector((s * (sh_x_rest + 0.015), 0.0, 0.0)) + ch_fwd * (0.30 * hs) + ch_down * (0.08 * hs)
            poser.solve_arm_ik(
                side, ht, (Vector((s * 0.45, 0.0, 0.0)) - ch_fwd * 0.65 + ch_down * 0.60).normalized(),
                palm_dir_world=ch_fwd, grip_curl=0.35,
            )

    elif arch == "calf_raise":
        ankle_z = (ank_z + 0.008) + 0.130 * hs * u
        ankle_y = 0.030 - 0.032 * u
        arm_obj.location = Vector((0.0, -0.032 * u, ankle_z - ank_z))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, 0.0)
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ball_pt = Vector((s * 0.148 * hs, -0.095, 0.132))
            ank_pt = Vector((s * 0.148 * hs, ankle_y, ankle_z))
            f_dir = (ball_pt - ank_pt).normalized()
            poser.solve_leg_ik(
                side,
                ank_pt,
                Vector((s * 0.08, -1.0, 0.05)),
                foot_dir_world=f_dir,
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                foot_up_world=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.074), sh.y - 0.02, sh.z - 0.618 * hs)),
                Vector((s * 0.18, 0.95, -0.22)),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    # =========================================================================
    # 2. UPPER BODY PUSHING (CHEST, SHOULDERS, TRICEPS)
    # =========================================================================
    elif arch == "bench_press":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0,
            spine_lo_pitch=-86.0,
            spine_hi_pitch=-88.0,
            chest_pitch=-90.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        mid_y = 0.5 * (ch_pt.y + pelv_pt.y)
        arm_obj.location = Vector((0.0, 0.04 - mid_y, 0.565 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24 * hs, -0.64 * hs, ank_z)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        sh_y = sh_pt.y
        top_z = sh_pt.z + 0.648 * hs
        bot_z = sh_pt.z + 0.195 * hs
        bar_y = sh_y - 0.04 - 0.10 * hs * u
        bar_z = top_z - (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.165), bar_y, bar_z)),
                Vector((s * 0.70, -0.58, -0.42)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=22.0,
            )

    elif arch == "incline_press":
        recline = -52.0
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-44.0,
            spine_lo_pitch=recline,
            spine_hi_pitch=recline,
            chest_pitch=recline,
            neck_pitch=-42.0,
            head_pitch=-34.0,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.35)
        arm_obj.location = Vector((0.0, -0.13 - pelv_pt.y, 0.575 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.22 * hs, -0.60 * hs, ank_z)),
                Vector((s * 0.22, -0.45, 0.88)),
                foot_dir_world=Vector((s * 0.16, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.16, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.155 - 0.125 * hs * u)
            hy = sh_pt.y - 0.22 * hs + 0.03 * u
            hz = (sh_pt.z + 0.09 * hs) + (0.525 * hs) * u
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.72, -0.22, -0.66)).normalized(),
                # Natural ~20 deg ergonomic incline dumbbell press alignment across chest (NEVER longitudinal!)
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=18.0,
            )

    elif arch == "chest_fly":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0,
            spine_lo_pitch=-86.0,
            spine_hi_pitch=-88.0,
            chest_pitch=-90.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), 0.565 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24 * hs, -0.64 * hs, ank_z)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        sh_x = abs(sh_pt.x)
        ang = math.radians(76.0 * (1.0 - u) - 6.0 * u)
        arc_r = 0.578 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x + arc_r * math.sin(ang))
            hz = sh_pt.z + 0.05 + arc_r * math.cos(ang)
            hy = sh_pt.y - 0.08 * hs
            pole = Vector((s * (0.42 + 0.42 * u), -0.18, -0.85 + 0.32 * u)).normalized()
            # Neutral palms facing inward toward each other: thumbs point toward head (+Y), pinkies toward feet (-Y)!
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((0.0, -1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "pushup":
        plank_elev_deg = 25.0 - 16.0 * u
        plank_pitch = 90.0 - plank_elev_deg
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=plank_pitch,
            spine_lo_pitch=plank_pitch,
            spine_hi_pitch=plank_pitch,
            chest_pitch=plank_pitch,
            neck_pitch=plank_pitch - 8.0,
            head_pitch=plank_pitch - 12.0,
        )
        leg_r = math.radians(plank_pitch)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=leg_dir,
                shin_dir=leg_dir,
                knee_fwd_hint=knee_hint,
                foot_dir=Vector((0.0, -0.26, -0.96)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.66 * hs - ball_cur.y, 0.032 - ball_cur.z))
        poser.sync_deps()
        sh_y = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0).y + poser.bone_world_pt("upper_arm.R", 0.0).y)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.076), sh_y - 0.02, 0.032)),
                Vector((s * 0.58, 0.72, 0.38)),
                palm_dir_world=Vector((-s * 0.12, 0.99, 0.0)).normalized(),
                grip_curl=0.0,
                wrist_ext_deg=76.0 - 20.0 * u,
                protract_deg=6.0 * (1.0 - u),
            )

    elif arch == "dip":
        lean = 12.0 + 10.0 * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=lean,
            spine_lo_pitch=lean + 3.0,
            spine_hi_pitch=lean + 3.0,
            chest_pitch=lean + 3.0,
            neck_pitch=lean * 0.4,
            head_pitch=0.0,
        )
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(-10.0, s * 2.0),
                shin_dir=_dir_pitch_x(-84.0, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(-84.0),
                toe_dir=_dir_pitch_x(-84.0),
                foot_up=Vector((0.0, -0.2, 0.98)),
            )
        poser.sync_deps()
        bar_z = float(prop_ctx.get("bar_z", 1.20))
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        top_sh_off = 0.565 * hs
        target_sh_z = bar_z + (top_sh_off - 0.282 * hs * u)
        target_sh_y = -0.02 - 0.015 * u
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Parallel bars run along Y: thumbs forward (-Y), pinkies back (+Y) -> bar_axis = +Y on both sides!
            poser.solve_arm_ik(
                side,
                Vector((s * 0.280, 0.0, bar_z)),
                Vector((s * 0.40, 0.88, 0.24)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=22.0,
                shrug_boost_deg=-4.0 + 4.0 * u,
                protract_deg=-14.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "overhead_press":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-2.0,
            spine_lo_pitch=-2.0,
            spine_hi_pitch=-2.0,
            chest_pitch=-3.0 + 2.0 * u,
            neck_pitch=-4.0 * (1.0 - u),
            head_pitch=-2.0 * (1.0 - u),
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = -0.195 * hs + 0.18 * hs * u
        bar_z = (sh_pt.z + 0.04) + (0.60 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            pole = Vector((s * (0.38 + 0.44 * u), -0.82 + 1.24 * u, -0.42)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.115), bar_y, bar_z)),
                pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=26.0 - 8.0 * u,
            )

    elif arch == "lateral_raise":
        arm_obj.location = Vector((0.0, 0.01, -0.005))
        poser.set_torso_chain(0.0, 3.0, 4.0, 4.0, 4.0, 1.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        ang = math.radians(14.0 + 75.0 * u)
        reach = 0.555 * hs
        scap_fwd = math.radians(22.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            lat_r = reach * math.sin(ang)
            hx = s * (abs(sh_pt.x) + lat_r * math.cos(scap_fwd))
            hy = sh_pt.y - 0.03 - lat_r * math.sin(scap_fwd)
            hz = sh_pt.z - reach * math.cos(ang)
            pole = Vector((s * 0.16, 0.88, -0.38 + 0.70 * u)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((-s * math.sin(scap_fwd), math.cos(scap_fwd), 0.0)).normalized(),
                grip_curl=1.0,
            )

    elif arch == "tricep_pushdown":
        body_x = 0.10
        arm_obj.location = Vector((body_x, 0.0, -0.02))
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=6.0,
            spine_lo_pitch=8.0,
            spine_hi_pitch=10.0,
            chest_pitch=10.0,
            neck_pitch=5.0,
            head_pitch=2.0,
        )
        _pin_standing_feet(
            poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z,
            toe_out_deg=6.0, yaw_deg=-90.0, stagger_y=0.08 * hs, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        # Keep pushdown lockout cleanly forward of thighs/groin (~9cm clearance) with elbows anchored beside ribs!
        theta = math.radians(122.0 - 96.0 * u)
        elbow_x = sh_l.x - 0.025 * hs
        elbow_z = sh_l.z - 0.275 * hs
        fore_len = 0.295 * hs
        hx = elbow_x - fore_len * math.sin(theta)
        hz = elbow_z - fore_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * max(0.145, sh_x_rest - 0.015)
            pole = Vector((0.96, -s * 0.20, -0.18)).normalized()
            # Facing -X (yaw=-90): body Left is -Y, Right is +Y -> overhand bar axis is -s * Y!
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((0.0, -s, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "skull_crusher":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0,
            spine_lo_pitch=-86.0,
            spine_hi_pitch=-88.0,
            chest_pitch=-90.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), 0.565 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24 * hs, -0.64 * hs, ank_z)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        el_y = sh_pt.y + 0.085 * hs
        el_z = sh_pt.z + 0.295 * hs
        ang_f = math.radians(96.0 * (1.0 - u) + 16.0 * u)
        fore_arc = 0.355 * hs
        bar_y = el_y + fore_arc * math.sin(ang_f)
        bar_z = el_z + fore_arc * math.cos(ang_f)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * max(0.145, sh_x_rest - 0.010), bar_y, bar_z)),
                Vector((s * 0.18, -0.95, 0.22)),
                # Exact overhand pronated barbell axis along +/-X (eliminates back-of-hand flip!)
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    # =========================================================================
    # 3. UPPER BODY PULLING (BACK, LATS, REAR DELTS, BICEPS, GRIP)
    # =========================================================================
    elif arch == "bicep_curl":
        poser.set_torso_chain(0.0, 2.0 * u, 2.0 * u, 1.0 * u, 0.0, 0.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        theta = math.radians(6.0 + 130.0 * u)
        ua_len = 0.285 * hs
        fore_len = (0.320 * (1.0 - u) + 0.295 * u) * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            el_y = sh.y + 0.01 - 0.020 * u
            el_z = sh.z - ua_len * 0.96
            hx = s * (sh_x_rest + 0.042 * hs - 0.014 * hs * u)
            hy = el_y - fore_len * math.sin(theta)
            hz = el_z - fore_len * math.cos(theta)
            pole = Vector((s * 0.14, 0.98, -0.16)).normalized()
            # Natural supination: starts semi-neutral at bottom hang and supinates cleanly across curl arc
            sup_blend = min(1.0, u * 2.2)
            bar_ax = Vector((-s * (0.55 + 0.45 * sup_blend), (1.0 - sup_blend) * 0.80, 0.0)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=bar_ax,
                grip_curl=1.0,
            )

    elif arch == "pullup_lat":
        bar_z = float(prop_ctx.get("bar_z", 2.18))
        chest_arch = -4.0 - 10.0 * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-4.0 - 6.0 * u,
            spine_lo_pitch=-4.0 - 8.0 * u,
            spine_hi_pitch=chest_arch,
            chest_pitch=chest_arch,
            neck_pitch=-8.0 - 6.0 * u,
            head_pitch=-10.0 - 6.0 * u,
        )
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(6.0 + 8.0 * u, s * 2.0),
                shin_dir=_dir_pitch_x(-38.0 - 16.0 * u, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(-48.0),
                toe_dir=_dir_pitch_x(-48.0),
                foot_up=Vector((0.0, -0.4, 0.9)),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        hang_drop = 0.595 * hs
        target_sh_z = bar_z - (hang_drop - 0.445 * hs * u)
        target_sh_y = 0.03 + 0.07 * u
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        grip_x = max(0.285, sh_x_rest + 0.135)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.86, 0.32, -0.40)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "lat_pulldown":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-4.0 - 4.0 * u,
            spine_lo_pitch=-8.0 - 5.0 * u,
            spine_hi_pitch=-11.0 - 6.0 * u,
            chest_pitch=-12.0 - 6.0 * u,
            neck_pitch=-6.0 - 4.0 * u,
            head_pitch=-3.0,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.30)
        # Seat hips slightly forward on bench pad so overhead pulley (Y=-0.24) drops vertically straight to upper chest!
        arm_obj.location = Vector((0.0, -0.07 - pelv_pt.y, 0.555 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.37 * hs, ank_z)),
                Vector((s * 0.14, -1.0, 0.15)),
                foot_dir_world=Vector((s * 0.08, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.08, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        top_z = sh_pt.z + 0.555 * hs
        bot_z = sh_pt.z - 0.04 * hs
        # Anchor lat bar relative to shoulders so elbows pull DOWN beside ribs to collarbone (NEVER straight forward!)
        bar_y = sh_pt.y - 0.16 * hs - 0.04 * hs * u
        bar_z = top_z - (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.165), bar_y, bar_z)),
                Vector((s * 0.78, 0.32, -0.54)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "seated_cable_row":
        body_x = 0.22 * hs + 0.06
        lean = 10.0 - 16.0 * u  # 10 deg fwd stretch -> -6 deg upright tall pull
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=lean,
            spine_lo_pitch=lean + 2.0 * (1.0 - u),
            spine_hi_pitch=lean,
            chest_pitch=lean,
            neck_pitch=lean * 0.4,
            head_pitch=0.0,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((body_x - pelv_pt.x, -pelv_pt.y, 0.555 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((-0.44, -s * 0.13 * hs, 0.33)),
                Vector((-0.25, -s * 0.10, 0.95)),
                foot_dir_world=Vector((-0.65, 0.0, 0.76)).normalized(),
                toe_dir_world=Vector((-0.65, 0.0, 0.76)).normalized(),
                foot_up_world=Vector((0.76, 0.0, 0.65)).normalized(),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        hx = (sh_pt.x - 0.51 * hs) + (0.37 * hs) * u
        hz = (sh_pt.z - 0.18 * hs) + 0.03 * u
        cable_handle_axis = Vector((0.0, 0.0, 1.0))
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * 0.078
            pole = Vector((0.88, -s * 0.36, -0.30)).normalized()
            # Neutral vertical V-bar grip: thumbs UP (+Z), pinkies DOWN (-Z) -> bar_axis = -Z on both hands!
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                protract_deg=8.0 * (1.0 - u) - 6.0 * u,
            )

    elif arch == "inverted_row":
        bar_z = float(prop_ctx.get("bar_z", 0.94))
        arm_drop = (0.52 * (1.0 - u) + 0.22 * u) * hs
        target_sh_z = bar_z - arm_drop
        body_span = 1.34 * hs
        plank_deg = math.degrees(math.asin(max(0.18, min(0.75, (target_sh_z - 0.065) / max(0.5, body_span)))))
        torso_p = -(90.0 - plank_deg)
        leg_pitch_fwd = -torso_p
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_p,
            spine_lo_pitch=torso_p,
            spine_hi_pitch=torso_p,
            chest_pitch=torso_p,
            neck_pitch=torso_p + 12.0,
            head_pitch=torso_p + 18.0,
        )
        leg_dir = _dir_pitch_x(leg_pitch_fwd)
        rad_lp = math.radians(leg_pitch_fwd)
        knee_up = Vector((0.0, -math.cos(rad_lp), math.sin(rad_lp))).normalized()
        foot_dorsal = Vector((0.0, math.sin(rad_lp), math.cos(rad_lp))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=leg_dir,
                shin_dir=leg_dir,
                knee_fwd_hint=knee_up,
                foot_dir=knee_up,
                toe_dir=knee_up,
                foot_up=foot_dorsal,
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        foot_cur = 0.5 * (poser.bone_world_pt("foot.L", 0.0) + poser.bone_world_pt("foot.R", 0.0))
        sh_above_foot = sh_cur.z - foot_cur.z
        final_sh_z = max(sh_above_foot + 0.045, target_sh_z)
        arm_obj.location = Vector((0.0, 0.01 - sh_cur.y, final_sh_z - sh_cur.z))
        poser.sync_deps()
        grip_x = max(0.28, sh_x_rest + 0.12)
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Clean overhand pronated grip: thumbs inward (-X on L), pinkies outward (+X on L), palms facing feet (-Y)!
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.50, -0.25, -0.82)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "row_bent":
        arm_obj.location = Vector((0.0, 0.19 * hs, -0.09 * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=46.0,
            spine_lo_pitch=52.0,
            spine_hi_pitch=54.0,
            chest_pitch=54.0,
            neck_pitch=38.0,
            head_pitch=26.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = (sh_l.y - 0.11) + 0.10 * u
        bot_z = max(0.34, sh_l.z - 0.55 * hs)
        top_z = bot_z + 0.32 * hs
        bar_z = bot_z + (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.105), bar_y, bar_z)),
                Vector((s * 0.38, 0.68, 0.62)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "face_pull":
        body_x = 0.14
        arm_obj.location = Vector((body_x, 0.0, -0.03))
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=-3.0 - 4.0 * u,
            spine_lo_pitch=-4.0 - 6.0 * u,
            spine_hi_pitch=-4.0 - 7.0 * u,
            chest_pitch=-5.0 - 8.0 * u,
            neck_pitch=-2.0,
            head_pitch=0.0,
        )
        _pin_standing_feet(
            poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z,
            toe_out_deg=8.0, yaw_deg=-90.0, stagger_y=0.12 * hs, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        # Keep hands cleanly beside temples/ears (slightly forward of head X) so rope clears face cleanly!
        hx = (sh_pt.x - 0.52 * hs) + (0.42 * hs) * u
        hy_abs = 0.09 + 0.22 * hs * u
        hz = (sh_pt.z + 0.04) + 0.14 * hs * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * hy_abs
            pole = Vector((0.30 + 0.42 * u, -s * 0.88, -0.25 + 0.50 * u)).normalized()
            # Neutral rope grip with thumbs rotating back toward ears as elbows externally rotate
            bar_ax = Vector((-0.65 * u, 0.0, -(1.0 - 0.35 * u))).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=bar_ax,
                grip_curl=1.0,
            )

    elif arch == "shrug":
        arm_obj.location = Vector((0.0, 0.02, -0.005))
        poser.set_torso_chain(0.0, 4.0, 4.0, 4.0, 4.0, -1.5 * u, -2.5 * u)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        shrug_deg = -12.0 + 50.0 * u
        # Pre-elevate clavicles first so bar target tracks the true post-shrug shoulder position
        # with straight hanging arms and clean forward clearance ahead of thighs & pelvis across all frames!
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(
                side,
                Vector((s * (sh_x_rest + 0.090), -0.175 * hs, -0.585 * hs)),
                shrug_boost_deg=shrug_deg,
                protract_deg=4.0,
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = min(sh_l.y - 0.172 * hs, -0.168 * hs)
        bar_z = sh_l.z - 0.585 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.090), bar_y, bar_z)),
                Vector((s * 0.22, 0.96, 0.12)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=shrug_deg,
                protract_deg=4.0,
            )

    elif arch == "deadlift":
        # Conventional Barbell Deadlift: u=0 floor setup (Olympic plate radius Z=0.225m), u=1 tall upright lockout!
        # Slightly deeper hip drop (-0.305*hs) guarantees hands reach bar at u=0..0.5 with ZERO detachment!
        hinge = 62.0 * (1.0 - u) + 3.0 * u
        arm_obj.location = Vector((0.0, 0.23 * hs * (1.0 - u), -0.275 * hs * (1.0 - u)))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.92,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.78,
            head_pitch=hinge * 0.62,
        )
        _pin_standing_feet(poser, stance_half_x=0.155 * hs, ankle_y=0.04, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        # Straight hanging arms across full floor-to-lockout pull; barbell syncs directly from curled palms!
        top_z = max(0.45, sh_l.z - 0.625 * hs)
        bot_z = 0.225
        bar_z = bot_z * (1.0 - u) + top_z * u
        bar_y = (sh_l.y - 0.03) * (1.0 - u) + (sh_l.y - 0.135) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.088), bar_y, bar_z)),
                Vector((s * 0.22, 0.95, 0.18)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "kettlebell_swing":
        hinge = 54.0 * (1.0 - u) + 2.0 * u
        arm_obj.location = Vector((0.0, 0.23 * hs * (1.0 - u), -0.09 * hs * (1.0 - u)))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.94,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.80,
            head_pitch=hinge * 0.65,
        )
        _pin_standing_feet(poser, stance_half_x=0.235 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=14.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        swing_ang = math.radians(-14.0 * (1.0 - u) + 84.0 * u)
        reach = 0.628 * hs
        hy = sh_l.y - reach * math.sin(swing_ang)
        hz = sh_l.z - reach * math.cos(swing_ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Hands seated cleanly inside the 10cm straight top handle bar (±0.038m) with overhand closed fists!
            poser.solve_arm_ik(
                side,
                Vector((s * 0.038, hy, hz)),
                Vector((s * 0.24, 0.88, -0.35)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "dead_hang":
        bar_z = float(prop_ctx.get("bar_z", 2.18))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-2.0,
            spine_lo_pitch=-2.0 - 3.0 * u,
            spine_hi_pitch=-2.0 - 4.0 * u,
            chest_pitch=-2.0 - 5.0 * u,
            neck_pitch=-2.0,
            head_pitch=0.0,
        )
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(3.0, s * 1.5),
                shin_dir=_dir_pitch_x(-16.0, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(-24.0),
                toe_dir=_dir_pitch_x(-24.0),
                foot_up=Vector((0.0, -0.2, 0.98)),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        hang_drop = 0.595 * hs
        target_sh_z = bar_z - (hang_drop - 0.060 * u)
        arm_obj.location = Vector((0.0, 0.02 - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        grip_x = max(0.285, sh_x_rest + 0.125)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.72, 0.58, -0.38)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=10.0 * (1.0 - u) - 10.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    # =========================================================================
    # 4. CORE, CALISTHENICS SKILL, CARDIO & MOBILITY
    # =========================================================================
    elif arch == "plank_hold":
        plank_elev_deg = 7.2 + 1.4 * u
        plank_pitch = 90.0 - plank_elev_deg
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=plank_pitch,
            spine_lo_pitch=plank_pitch,
            spine_hi_pitch=plank_pitch,
            chest_pitch=plank_pitch,
            neck_pitch=plank_pitch - 6.0,
            head_pitch=plank_pitch - 8.0,
        )
        leg_r = math.radians(plank_pitch)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=leg_dir,
                shin_dir=leg_dir,
                knee_fwd_hint=knee_hint,
                foot_dir=Vector((0.0, -0.25, -0.97)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.68 * hs - ball_cur.y, 0.030 - ball_cur.z))
        poser.sync_deps()
        sh_y = poser.bone_world_pt("upper_arm.L", 0.0).y
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.165 * hs, sh_y - 0.31 * hs, 0.052)),
                Vector((s * 0.12, 0.25, -0.96)),
                palm_dir_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=0.06,
            )

    elif arch == "leg_raise_dragon":
        bar_z = float(prop_ctx.get("bar_z", 2.18))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-4.0 - 20.0 * u,
            spine_lo_pitch=-4.0 - 10.0 * u,
            spine_hi_pitch=-4.0 - 3.0 * u,
            chest_pitch=-4.0,
            neck_pitch=-2.0,
            head_pitch=0.0,
        )
        leg_ang = 4.0 + 98.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(leg_ang, s * 1.5),
                shin_dir=_dir_pitch_x(leg_ang - 8.0 * u, s * 1.5),
                knee_fwd_hint=Vector((0.0, -math.cos(math.radians(leg_ang)), math.sin(math.radians(leg_ang)))),
                foot_dir=_dir_pitch_x(leg_ang - 24.0),
                toe_dir=_dir_pitch_x(leg_ang - 24.0),
                foot_up=Vector((0.0, -0.3, 0.95)),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        hang_drop = 0.595 * hs
        arm_obj.location = Vector((0.0, 0.02 - sh_cur.y, (bar_z - hang_drop) - sh_cur.z))
        poser.sync_deps()
        grip_x = max(0.280, sh_x_rest + 0.110)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.72, 0.58, -0.38)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=4.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "crunch_situp":
        # Floor Crunch on Gym Mat (Z_mat=0.018): knees bent flat feet, spinal curl u=0 -> u=1!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-88.0 + 12.0 * u,
            spine_lo_pitch=-88.0 + 30.0 * u,
            spine_hi_pitch=-88.0 + 48.0 * u,
            chest_pitch=-88.0 + 56.0 * u,
            neck_pitch=-80.0 + 52.0 * u,
            head_pitch=-76.0 + 50.0 * u,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.18 - pelv_pt.y, 0.115 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.15 * hs, -0.58 * hs, ank_z + 0.018)),
                Vector((s * 0.16, -0.25, 0.96)),
                foot_dir_world=Vector((s * 0.08, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.08, -0.99, 0.0)),
            )
        poser.sync_deps()
        hd_pt = poser.bone_world_pt("head", 0.35)
        hd_b = poser.bone_world_basis("head")
        hd_fwd = hd_b.col[2].normalized()
        hd_left = hd_b.col[0].normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                hd_pt + hd_left * (s * 0.115) + hd_fwd * 0.04,
                Vector((s * 0.85, -0.15, 0.48)).normalized(),
                palm_dir_world=-hd_left * s,
                grip_curl=0.15,
            )

    elif arch == "l_sit":
        bar_z = float(prop_ctx.get("bar_z", 1.20))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=6.0 - 12.0 * u,
            spine_lo_pitch=4.0 - 4.0 * u,
            spine_hi_pitch=4.0,
            chest_pitch=4.0,
            neck_pitch=2.0,
            head_pitch=0.0,
        )
        # u=0: tucked prep hang; u=1: full horizontal 90 deg straight-leg L-sit!
        th_deg = 42.0 + 48.0 * u
        sh_deg = -26.0 + 116.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Point toes cleanly collinear with shins (plantar-flexed gymnast toes, zero ankle twist!)
            foot_p = sh_deg + 16.0 * (1.0 - u) + 6.0 * u
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(th_deg, s * 1.0),
                shin_dir=_dir_pitch_x(sh_deg, s * 1.0),
                knee_fwd_hint=Vector((0.0, -math.cos(math.radians(th_deg)), math.sin(math.radians(th_deg)))),
                foot_dir=_dir_pitch_x(foot_p, s * 1.0),
                toe_dir=_dir_pitch_x(foot_p, s * 1.0),
                foot_up=Vector((0.0, -0.2, 0.98)),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        arm_obj.location = Vector((0.0, -0.01 - sh_cur.y, (bar_z + 0.652 * hs) - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.280, 0.0, bar_z)),
                Vector((s * 0.20, 0.96, 0.18)),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=24.0,
                shrug_boost_deg=-10.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "pistol_squat":
        # Single-Leg Pistol Squat on planted Left foot; Right leg extends straight forward!
        arm_obj.location = Vector((-0.05, 0.16 * hs * u, -0.42 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=6.0 + 22.0 * u,
            spine_lo_pitch=8.0 + 26.0 * u,
            spine_hi_pitch=8.0 + 28.0 * u,
            chest_pitch=8.0 + 28.0 * u,
            neck_pitch=4.0 + 12.0 * u,
            head_pitch=2.0 + 4.0 * u,
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.04, -0.02, ank_z)),
            Vector((0.04, -1.0, 0.12)),
            foot_dir_world=Vector((0.03, -0.99, 0.0)),
            toe_dir_world=Vector((0.03, -0.99, 0.0)),
        )
        # Right free leg held clearly above floor (32 deg -> 90 deg horizontal) with dorsiflexed ankle!
        r_ang = 32.0 + 58.0 * u
        poser.solve_leg_fk(
            "R",
            thigh_dir=_dir_pitch_x(r_ang, -2.0),
            shin_dir=_dir_pitch_x(r_ang, -2.0),
            knee_fwd_hint=Vector((0.0, -math.cos(math.radians(r_ang)), math.sin(math.radians(r_ang)))),
            foot_dir=_dir_pitch_x(r_ang + 78.0, -2.0),
            toe_dir=_dir_pitch_x(r_ang + 78.0, -2.0),
            foot_up=Vector((0.0, -0.2, 0.98)),
        )
        poser.sync_deps()
        reach = 0.585 * hs
        ang = math.radians(32.0 + 54.0 * u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.02), sh.y - reach * math.sin(ang), sh.z - reach * math.cos(ang))),
                Vector((s * 0.25, 0.45, -0.85)).normalized(),
                palm_dir_world=Vector((-s, 0.0, -0.2)).normalized(),
                grip_curl=0.25,
            )

    elif arch == "handstand_pushup":
        # Vertical inverted Handstand Push-Up on mat: torso inverted 180 deg around X, hands planted at Z=0.036!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=176.0,
            spine_lo_pitch=178.0,
            spine_hi_pitch=178.0,
            chest_pitch=178.0,
            neck_pitch=168.0,
            head_pitch=162.0,
        )
        up_leg = Vector((0.0, 0.04, 0.999)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=up_leg,
                shin_dir=up_leg,
                knee_fwd_hint=Vector((0.0, 1.0, 0.0)),
                foot_dir=Vector((0.0, 0.25, 0.97)).normalized(),
                toe_dir=Vector((0.0, 0.15, 0.99)).normalized(),
                foot_up=Vector((0.0, -0.98, 0.15)).normalized(),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        top_sh_z = 0.625 * hs + 0.036
        bot_sh_z = top_sh_z - 0.200 * hs
        target_sh_z = top_sh_z * (1.0 - u) + bot_sh_z * u
        arm_obj.location = Vector((0.0, 0.04 * u - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.038), 0.0, 0.036)),
                Vector((s * 0.62, -0.60, 0.50)).normalized(),
                palm_dir_world=Vector((-s * 0.12, -0.99, 0.0)).normalized(),
                grip_curl=0.0,
                wrist_ext_deg=78.0,
            )

    elif arch == "woodchopper":
        body_x = 0.12
        body_y = 0.14
        arm_obj.location = Vector((body_x, body_y, -0.04))
        pelv_yaw = -26.0 + 52.0 * u
        torso_twist = -22.0 + 48.0 * u
        poser.set_torso_chain(
            yaw_deg=pelv_yaw,
            pelvis_pitch=5.0 + 7.0 * u,
            spine_lo_pitch=6.0 + 9.0 * u,
            spine_hi_pitch=6.0 + 10.0 * u,
            chest_pitch=6.0 + 10.0 * u,
            neck_pitch=3.0 + 5.0 * u,
            head_pitch=2.0,
            spine_twist_deg=torso_twist,
        )
        _pin_standing_feet(
            poser, stance_half_x=0.22 * hs, ankle_y=body_y + 0.02, ankle_z=ank_z,
            toe_out_deg=14.0, yaw_deg=0.0, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_mid = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = Vector((ch_b.col[2].x, ch_b.col[2].y, 0.0)).normalized()
        elev_ang = math.radians(24.0 - 58.0 * u)
        # Anchor D-handle along chest forward heading so L & R shoulders stay equidistant -> straight arms & zero hand drop!
        arc_r = 0.620 * hs
        grip_c = sh_mid + ch_fwd * (arc_r * math.cos(elev_ang)) + Vector((0.0, 0.0, arc_r * math.sin(elev_ang)))
        # Align both hands along the stirrup D-handle axis orthogonal to the diagonal cable pull!
        pulley_ref = prop_ctx.get("pulley_pt", Vector((-0.72, -0.36, 1.84)))
        pull_vec = (pulley_ref - grip_c).normalized()
        h_ax = Vector((0.0, 0.0, 1.0)) - pull_vec * pull_vec.z
        h_ax = h_ax.normalized() if h_ax.length > 0.2 else Vector((0.0, 1.0, 0.0))
        cable_handle_axis = h_ax
        poser.solve_arm_ik(
            "L", grip_c + h_ax * 0.032, Vector((0.42, 0.26, -0.87)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )
        poser.solve_arm_ik(
            "R", grip_c - h_ax * 0.032, Vector((-0.42, 0.26, -0.87)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )

    elif arch == "ab_wheel":
        knee_y = 0.34 * hs
        knee_z = 0.078
        thigh_lean_deg = 6.0 + 58.0 * u
        torso_pitch_deg = 54.0 + 28.0 * u
        L_thigh = (arm_obj.data.bones["thigh.L"].tail_local - arm_obj.data.bones["thigh.L"].head_local).length
        tl_r = math.radians(thigh_lean_deg)
        hip_y = knee_y - L_thigh * math.sin(tl_r)
        hip_z = knee_z + L_thigh * math.cos(tl_r)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch_deg - 4.0,
            spine_lo_pitch=torso_pitch_deg,
            spine_hi_pitch=torso_pitch_deg + 2.0,
            chest_pitch=torso_pitch_deg + 2.0,
            neck_pitch=torso_pitch_deg - 10.0,
            head_pitch=torso_pitch_deg - 14.0,
        )
        poser.sync_deps()
        h_cur = 0.5 * (poser.bone_world_pt("thigh.L", 0.0) + poser.bone_world_pt("thigh.R", 0.0))
        arm_obj.location = Vector((0.0, hip_y - h_cur.y, hip_z - h_cur.z))
        poser.sync_deps()
        thigh_dir = Vector((0.0, math.sin(tl_r), -math.cos(tl_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=thigh_dir,
                shin_dir=Vector((0.0, 1.0, 0.02)).normalized(),
                knee_fwd_hint=Vector((0.0, -math.cos(tl_r), -math.sin(tl_r))),
                foot_dir=Vector((0.0, 0.96, -0.28)).normalized(),
                toe_dir=Vector((0.0, 1.0, -0.02)).normalized(),
                foot_up=Vector((0.0, -0.28, -0.96)),
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        wz = 0.018 + 0.095
        dz = sh_l.z - wz
        reach_target = 0.665 * hs
        horiz_reach = math.sqrt(max(0.01, reach_target * reach_target - dz * dz))
        wheel_y = sh_l.y - horiz_reach
        wheel_x = max(0.112, min(0.138, sh_x_rest * 0.64))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * wheel_x, wheel_y, wz)),
                Vector((s * 0.72, 0.42, 0.54)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "cardio_run_cycle":
        # Running Stride: cyclic contralateral arm-leg gait with ~88 deg bent elbows & relaxed fists (zero hand waving!)
        phi = 2.0 * math.pi * rep_t
        s_ang = math.cos(phi)  # +1 at f=0, -1 at f=6
        c_ang = math.sin(phi)
        # Subtle natural vertical stride bounce peaking twice per full stride cycle
        bounce_z = 0.04 * abs(c_ang)
        arm_obj.location = Vector((0.0, 0.0, bounce_z))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=8.0,
            spine_lo_pitch=10.0,
            spine_hi_pitch=11.0,
            chest_pitch=11.0,
            neck_pitch=5.0,
            head_pitch=1.0,
            spine_twist_deg=-14.0 * s_ang,
            pelvis_roll=2.5 * s_ang,
        )
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            ph = sgn * s_ang
            # Phase-shifted knee recovery gives natural trailing heel kick!
            sw = sgn * c_ang
            thigh_p = 14.0 + 40.0 * ph  # +54 deg forward drive -> -26 deg rear push-off
            knee_bend = 34.0 + 36.0 * max(0.0, -ph) + 28.0 * max(0.0, sw)
            shin_p = thigh_p - knee_bend
            foot_p = shin_p + 76.0 - 16.0 * max(0.0, -ph)
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(thigh_p, sgn * 1.5),
                shin_dir=_dir_pitch_x(shin_p, sgn * 1.5),
                knee_fwd_hint=Vector((sgn * 0.05, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(foot_p),
                toe_dir=_dir_pitch_x(foot_p + 8.0),
                foot_up=Vector((0.0, 0.15, 0.98)),
            )
            # Contralateral arm swing: upper arm swings -38..+32 deg, forearm ALWAYS stays ~92 deg bent!
            ua_p = -4.0 - 36.0 * ph  # opposite to leg! (when leg forward ph=+1, arm swings BACK ua_p=-40!)
            fa_p = ua_p + 92.0 + 8.0 * (-ph)  # forearm flexed ~92-100 deg forward!
            poser.solve_arm_fk(
                side,
                upper_dir=_dir_pitch_x(ua_p, sgn * 6.0),
                fore_dir=_dir_pitch_x(fa_p, -sgn * 8.0),
                elbow_back_hint=Vector((sgn * 0.25, math.cos(math.radians(ua_p)), -math.sin(math.radians(ua_p)))),
                palm_dir_world=Vector((-sgn, 0.0, 0.0)),
                grip_curl=0.80,  # relaxed athletic running fists!
            )
        poser.sync_deps()
        # Ground lowest stance foot cleanly at Z=0 + stride lift
        min_z = _body_min_z(body)
        arm_obj.location.z += (-min_z + bounce_z)

    elif arch == "mobility_stretch":
        # Half-Kneeling Hip Flexor + Open-Book Thoracic Rotation:
        # Front Left foot planted FLAT on mat AND Back Right knee + shin resting SOLIDLY on mat (ZERO floating knee!)
        rot_z = -14.0 + 74.0 * u  # -14 deg closed -> +60 deg open-book chest rotation!
        knee_r_y = 0.14 * hs
        knee_r_z = 0.078
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        back_lean = math.radians(10.0 + 14.0 * u)
        hip_y = knee_r_y - L_thigh * math.sin(back_lean)
        hip_z = knee_r_z + L_thigh * math.cos(back_lean)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=4.0,
            spine_lo_pitch=4.0,
            spine_hi_pitch=4.0,
            chest_pitch=4.0,
            neck_pitch=2.0,
            head_pitch=0.0,
            spine_twist_deg=rot_z,
        )
        poser.sync_deps()
        hr_cur = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, hip_y - hr_cur.y, hip_z - hr_cur.z))
        poser.sync_deps()

        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, math.sin(back_lean), -math.cos(back_lean))).normalized(),
            shin_dir=Vector((0.0, 1.0, 0.02)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.96, -0.28)).normalized(),
            toe_dir=Vector((0.0, 1.0, -0.02)).normalized(),
            foot_up=Vector((0.0, -0.28, -0.96)),
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.46 * hs, ank_z + 0.018)),
            Vector((0.08, -1.0, 0.08)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        poser.solve_arm_ik(
            "R",
            kn_l + Vector((0.04, -0.02, 0.04)),
            Vector((-0.65, 0.15, -0.74)),
            palm_dir_world=Vector((0.65, 0.35, -0.68)),
            grip_curl=0.25,
        )
        open_rad = math.radians(-12.0 + 132.0 * u)
        sweep_r = 0.570 * hs
        l_target = sh_l + Vector((sweep_r * math.sin(open_rad), -sweep_r * math.cos(open_rad), 0.02))
        l_pole = Vector((0.20 * math.cos(open_rad), 0.20 * math.sin(open_rad), -0.96)).normalized()
        l_palm = Vector((-math.cos(open_rad), -math.sin(open_rad), 0.10)).normalized()
        poser.solve_arm_ik("L", l_target, l_pole, palm_dir_world=l_palm, grip_curl=0.22)

    # =========================================================================
    # 5. EXPANDED GYM & DUMBBELL / BARBELL SPECIALIST ARCHETYPES (12 NEW)
    # =========================================================================
    elif arch == "one_arm_dumbbell_row":
        # Classic Bench-Supported One-Arm Dumbbell Row:
        # Right knee + Right shin/hand braced solidly on flat bench (top Z=0.44m),
        # Left foot planted wide on floor, flat neutral back, Left arm rowing single dumbbell!
        bench_top_z = 0.44
        knee_r_y = 0.25 * hs
        knee_r_z = bench_top_z + 0.062
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        thigh_fwd = math.radians(10.0)
        hip_y = knee_r_y - L_thigh * math.sin(thigh_fwd)
        hip_z = knee_r_z + L_thigh * math.cos(thigh_fwd)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=76.0,
            spine_lo_pitch=78.0,
            spine_hi_pitch=78.0,
            chest_pitch=78.0,
            neck_pitch=62.0,
            head_pitch=48.0,
            spine_twist_deg=4.0 * u,
        )
        poser.sync_deps()
        hr_cur = poser.bone_world_pt("thigh.R", 0.0)
        # Center Right hip/knee solidly on bench pad (X≈+0.015) so Left rowing arm & dumbbell clear bench edge with zero clipping!
        arm_obj.location = Vector((0.015 - hr_cur.x, hip_y - hr_cur.y, hip_z - hr_cur.z))
        poser.sync_deps()

        # Right leg kneeling cleanly along bench pad
        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, math.sin(thigh_fwd), -math.cos(thigh_fwd))).normalized(),
            shin_dir=Vector((0.0, 0.996, 0.04)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.94, -0.34)).normalized(),
            toe_dir=Vector((0.0, 0.98, -0.18)).normalized(),
            foot_up=Vector((0.0, -0.34, -0.94)),
        )
        # Left leg planted wide & stable on Z=0 floor outside the bench
        poser.solve_leg_ik(
            "L",
            Vector((0.43 * hs, 0.08 * hs, ank_z)),
            Vector((0.28, -0.95, 0.14)).normalized(),
            foot_dir_world=Vector((0.22, -0.97, 0.0)).normalized(),
            toe_dir_world=Vector((0.22, -0.97, 0.0)).normalized(),
        )
        poser.sync_deps()

        # Right hand braced FLAT on top of bench pad directly under Right shoulder (zero upward finger tilt!)
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((0.01, sh_r.y - 0.02, bench_top_z + 0.016)),
            Vector((-0.20, 0.95, 0.24)).normalized(),
            palm_dir_world=Vector((0.0, 0.99, 0.0)).normalized(),
            grip_curl=0.0,
            wrist_ext_deg=66.0,
        )
        # Left arm rows single dumbbell cleanly OUTSIDE the bench edge (X>=0.325) from hang (u=0) up to ribs (u=1)!
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        hx = max(0.325, sh_l.x + 0.055 - 0.015 * u)
        hy = sh_l.y - 0.02 + 0.15 * hs * u
        hz = (sh_l.z - 0.600 * hs) + (0.375 * hs) * u
        poser.solve_arm_ik(
            "L",
            Vector((hx, hy, hz)),
            Vector((0.28, 0.52, 0.81)).normalized(),
            bar_axis_world=Vector((0.0, 1.0, 0.0)),
            grip_curl=1.0,
            shrug_boost_deg=-3.0 * u,
        )

    elif arch == "barbell_squat":
        # Barbell Back Squat: Olympic barbell seated snugly across upper traps, both closed fists clear of collars!
        arm_obj.location = Vector((0.0, 0.21 * hs * u, -0.39 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=18.0 * u,
            spine_lo_pitch=24.0 * u,
            spine_hi_pitch=28.0 * u,
            chest_pitch=28.0 * u,
            neck_pitch=10.0 * u,
            head_pitch=2.0 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.195 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=14.0)
        poser.sync_deps()
        ch_b = poser.bone_world_basis("chest")
        ch_back = (-ch_b.col[2]).normalized()
        ch_up = ch_b.col[1].normalized()
        nk_pt = poser.bone_world_pt("neck", 0.02)
        bar_center = nk_pt + ch_back * (0.088 * hs) + ch_up * (0.004 * hs)
        grip_x = sh_x_rest + 0.175 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, bar_center.y, bar_center.z)),
                Vector((s * 0.48, 0.64, -0.60)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=16.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "goblet_squat":
        # Goblet Squat: Single vertical dumbbell held cleanly forward of sternum with both palms cupping top bell!
        arm_obj.location = Vector((0.0, 0.19 * hs * u, -0.39 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=14.0 * u,
            spine_lo_pitch=18.0 * u,
            spine_hi_pitch=20.0 * u,
            chest_pitch=20.0 * u,
            neck_pitch=8.0 * u,
            head_pitch=2.0 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.205 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=15.0)
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = ch_b.col[2].normalized()
        ch_up = ch_b.col[1].normalized()
        hold_pt = ch_pt + ch_fwd * (0.268 * hs) - ch_up * (0.04 * hs)
        single_db_axis = ch_up
        single_db_shift = -0.072
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                hold_pt + Vector((s * 0.050, 0.0, 0.0)),
                Vector((s * 0.26, -0.25, -0.93)).normalized(),
                palm_dir_world=Vector((-s * 0.85, 0.25, 0.45)).normalized(),
                grip_curl=0.80,
                pin_grip=True,
                grip_palm_offset=0.024,
            )

    elif arch == "dumbbell_bench_press":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0,
            spine_lo_pitch=-86.0,
            spine_hi_pitch=-88.0,
            chest_pitch=-90.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), 0.565 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24 * hs, -0.64 * hs, ank_z)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        top_z = sh_pt.z + 0.645 * hs
        bot_z = sh_pt.z + 0.165 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.015 + 0.155 * hs * u)
            hy = sh_pt.y - 0.05 - 0.07 * hs * u
            hz = top_z - (top_z - bot_z) * u
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.72, -0.56, -0.40)).normalized(),
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=20.0,
            )

    elif arch == "dumbbell_shoulder_press":
        poser.set_torso_chain(0.0, -2.0, -2.0, -2.0, -2.0, 0.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.145 * hs - 0.115 * hs * u)
            hy = sh_pt.y - 0.07 * hs + 0.05 * hs * u
            hz = (sh_pt.z + 0.11 * hs) + (0.515 * hs) * u
            pole = Vector((s * (0.78 + 0.08 * u), -0.42 + 0.60 * u, -0.46)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=18.0 - 4.0 * u,
            )

    elif arch == "barbell_curl":
        poser.set_torso_chain(0.0, 2.5, 2.5, 2.0 - 1.0 * u, 1.5 - 1.5 * u, 0.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        # Keep straight hanging arms slightly forward of thighs at bottom (u=0 -> bar clearly ahead of quads),
        # then sweep elbows back beside ribs as forearms curl cleanly up in front of chest!
        theta = math.radians(17.0 + 118.0 * u)
        ua_len = 0.285 * hs
        fore_len = (0.335 * (1.0 - u) + 0.295 * u) * hs
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        el_y = sh_l.y - (0.064 * (1.0 - u) + 0.015 * u) * hs
        el_z = sh_l.z - ua_len * (0.96 * (1.0 - u) + 0.97 * u)
        hy = min(el_y - fore_len * math.sin(theta), -0.148 * hs)
        hz = el_z - fore_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.068 * hs)
            pole = Vector((s * 0.14, 0.98, -0.16)).normalized()
            # Full underhand supinated grip on barbell: thumbs outward (+X on L), pinkies inward (-X on L)!
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((-s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "dumbbell_row_bent":
        arm_obj.location = Vector((0.0, 0.19 * hs, -0.09 * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=48.0,
            spine_lo_pitch=54.0,
            spine_hi_pitch=56.0,
            chest_pitch=56.0,
            neck_pitch=38.0,
            head_pitch=26.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        hy = (sh_l.y - 0.06) + 0.11 * hs * u
        bot_z = max(0.32, sh_l.z - 0.595 * hs)
        hz = bot_z + (0.315 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.075 * hs)
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.34, 0.58, 0.74)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=-4.0 * u,
                protract_deg=-6.0 * u,
            )

    elif arch == "rear_delt_fly":
        arm_obj.location = Vector((0.0, 0.22 * hs, -0.09 * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=56.0,
            spine_lo_pitch=62.0,
            spine_hi_pitch=64.0,
            chest_pitch=64.0,
            neck_pitch=48.0,
            head_pitch=36.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        sweep = math.radians(10.0 + 78.0 * u)
        reach = 0.585 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (abs(sh_l.x) * (0.65 + 0.35 * u) + reach * math.sin(sweep))
            hy = sh_l.y - 0.02 + 0.05 * u
            hz = sh_l.z - reach * math.cos(sweep)
            pole = Vector((s * 0.25, 0.45, 0.85)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "overhead_tricep_extension":
        poser.set_torso_chain(0.0, 1.5, 1.5, 1.5, 1.5, 2.5, 2.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        # Pre-elevate clavicles overhead so sh_l reflects the true elevated shoulder pivot height
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(side, Vector((s * 0.08, 0.06 * (1.0 - u), 1.0)))
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bones = arm_obj.data.bones
        l1 = (
            (bones["upper_arm.L"].tail_local - bones["upper_arm.L"].head_local).length
            + (bones["upper_arm_twist.L"].tail_local - bones["upper_arm_twist.L"].head_local).length
        )
        l2 = (
            (bones["forearm.L"].tail_local - bones["forearm.L"].head_local).length
            + (bones["forearm_twist.L"].tail_local - bones["forearm_twist.L"].head_local).length
        )
        lh = (bones["hand.L"].tail_local - bones["hand.L"].head_local).length
        # Upper arms stay near-vertical beside ears; forearms sweep smoothly from deep behind-head
        # stretch (u=0, ~115 deg) to clean overhead lockout (u=1, ~15-16 deg) with zero head collision.
        # Dumbbell ALWAYS hangs vertically under gravity with both upturned palms cupping underneath top plate!
        el_y = sh_l.y + (0.024 * (1.0 - u) + 0.024 * u) * hs
        el_z = sh_l.z + l1 * 0.99
        ang_deg = 120.0 * (1.0 - u) + 15.0 * u  # 0 deg = straight UP (+Z), 120 deg = behind neck (+Y, -Z)
        ang = math.radians(ang_deg)
        fore_arc = l2 + lh * (0.42 * (1.0 - u) + 0.56 * u)
        hy = el_y + fore_arc * math.sin(ang)
        hz = el_z + fore_arc * math.cos(ang)
        # Gravity-vertical dumbbell (+Z) with continuous upturned-palm wrist extension so palms cup flat
        # underneath the top plate (local y=+0.055..+0.095) with ZERO plate penetration across all 12 frames!
        db_tilt_y = 0.07 * (1.0 - u) + 0.02 * u
        single_db_axis = Vector((0.0, db_tilt_y, 1.0)).normalized()
        single_db_shift = -0.014 - 0.010 * u
        db_tilt_deg = math.degrees(math.atan2(db_tilt_y, 1.0))
        w_ext = max(-22.0, min(68.0, 88.0 - ang_deg + db_tilt_deg))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.042, hy, hz)),
                Vector((s * 0.36, -0.66, 0.66)).normalized(),
                bar_axis_world=Vector((s * 0.98, -0.16 * u, 0.0)).normalized(),
                grip_curl=0.30,
                wrist_ext_deg=w_ext,
                pin_grip=True,
                grip_palm_offset=0.020,
            )

    elif arch == "tricep_kickback":
        arm_obj.location = Vector((0.0, 0.22 * hs, -0.09 * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=58.0,
            spine_lo_pitch=64.0,
            spine_hi_pitch=66.0,
            chest_pitch=66.0,
            neck_pitch=50.0,
            head_pitch=38.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        # Upper arms pinned parallel to torso; forearms hinge from vertical hang (u=0) straight back to lockout (u=1)!
        el_y = sh_l.y + 0.235 * hs
        el_z = sh_l.z - 0.01 * hs
        kick_ang = math.radians(8.0 + 80.0 * u)  # 0 = straight down (-Z), 88 = straight back (+Y)
        fore_arc = 0.335 * hs
        hy = el_y + fore_arc * math.sin(kick_ang)
        hz = el_z - fore_arc * math.cos(kick_ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.085 * hs)
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.18, 0.45, 0.88)).normalized(),
                bar_axis_world=Vector((0.0, math.cos(kick_ang), math.sin(kick_ang))).normalized(),
                grip_curl=1.0,
            )

    elif arch == "front_raise":
        arm_obj.location = Vector((0.0, 0.01, -0.005))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        ang = math.radians(14.0 + 78.0 * u)
        reach = 0.618 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.025 * hs)
            hy = sh_l.y - reach * math.sin(ang)
            hz = sh_l.z - reach * math.cos(ang)
            pole = Vector((s * 0.28, 0.35, -0.89)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "dumbbell_pullover":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0,
            spine_lo_pitch=-86.0,
            spine_hi_pitch=-88.0,
            chest_pitch=-90.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), 0.565 - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24 * hs, -0.64 * hs, ank_z)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        # u=0: dumbbell held above chest; u=1: arced smoothly back overhead past crown of head!
        arc_ang = math.radians(-10.0 + 106.0 * u)  # 0 = straight UP (+Z), +96 deg = past head (+Y, slightly below bench)
        reach = 0.595 * hs
        hy = sh_pt.y + reach * math.sin(arc_ang)
        hz = sh_pt.z + 0.04 + reach * math.cos(arc_ang)
        # Cup BOTH hands cleanly underneath top plate (center shifted -0.072m toward shoulders, ZERO torch overhang!)
        single_db_axis = Vector((0.0, math.sin(arc_ang), math.cos(arc_ang))).normalized()
        single_db_shift = -0.072
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.044, hy, hz)),
                Vector((s * 0.45, -math.cos(arc_ang) * 0.75, math.sin(arc_ang) * 0.50 - 0.35)).normalized(),
                palm_dir_world=Vector((-s * 0.82, math.sin(arc_ang) * 0.52, math.cos(arc_ang) * 0.52)).normalized(),
                grip_curl=0.84,
            )

    # =========================================================================
    # SYNC DYNAMIC EQUIPMENT (Dumbbells, Barbell, Kettlebell, Ab Wheel, Dynamic Cables)
    # =========================================================================
    poser.sync_deps()
    _sync_dumbbells(poser, prop_ctx)
    _sync_single_dumbbell(poser, prop_ctx, axis_y=single_db_axis, shift_along_y=single_db_shift)
    _sync_kettlebell(poser, prop_ctx)

    if "barbell" in prop_ctx:
        if explicit_bar_pos is not None:
            _sync_barbell_at(prop_ctx, explicit_bar_pos)
        else:
            _sync_barbell_from_hands(poser, prop_ctx)

    if "ab_wheel" in prop_ctx:
        aw = prop_ctx["ab_wheel"]
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        mid = (pl + pr) * 0.5
        aw.location = Vector((mid.x, mid.y, 0.018 + 0.095))
        aw.rotation_euler = (0.0, 0.0, 0.0)

    if "cable_line" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        eq.update_dynamic_cable(
            prop_ctx["cable_line"],
            prop_ctx["pulley_pt"],
            [pl, pr],
            handle_style=prop_ctx.get("handle_style", "single"),
            handle_axis=cable_handle_axis,
        )

    poser.sync_deps()
