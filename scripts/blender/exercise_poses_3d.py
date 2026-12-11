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
    return 0.62 * (0.5 - 0.5 * math.cos(math.pi * t)) + 0.38 * t


def _clamp_arm_target(sh: Vector, targ: Vector, max_r: float) -> Vector:
    dv = targ - sh
    if dv.length > max_r:
        return sh + dv.normalized() * max_r
    return targ


def _post_clav_sh(
    poser: sk.SkeletonPoser,
    side: str,
    approx_dir: Vector,
    shrug_boost_deg: float = 0.0,
    protract_deg: float = 0.0,
) -> Vector:
    """Orient clavicle toward approx_dir and return the exact post-clavicle shoulder pivot used by solve_arm_ik."""
    poser.set_clavicle_for_target(side, approx_dir, shrug_boost_deg=shrug_boost_deg, protract_deg=protract_deg)
    poser.sync_deps()
    return poser.bone_world_pt(f"upper_arm.{side}", 0.0)


def _seat_on_incline_backrest(arm_obj: bpy.types.Object, poser: sk.SkeletonPoser, ch_offset: float, pelv_y_target: float, seat_z_target: float, bench_y_offset: float = 0.14) -> None:
    """Position torso flush against 38-deg incline bench backrest plane (at world Y=bench_y_offset) & seat top."""
    rad = math.radians(38.0)
    n_inc = Vector((0.0, -math.sin(rad), math.cos(rad))).normalized()
    t_inc = Vector((0.0, math.cos(rad), math.sin(rad))).normalized()
    p_surf = Vector((0.0, -0.04 + bench_y_offset, 0.44)) + n_inc * 0.034
    pelv_pt = poser.bone_world_pt("pelvis", 0.30)
    arm_obj.location = Vector((0.0, pelv_y_target - pelv_pt.y, seat_z_target - pelv_pt.z))
    poser.sync_deps()
    ch_pt = poser.bone_world_pt("chest", 0.50)
    err_n = ch_offset - (ch_pt - p_surf).dot(n_inc)
    # 1. Shift along incline normal so chest/upper-back sits flush against backrest
    arm_obj.location += n_inc * err_n
    poser.sync_deps()
    # 2. Slide along backrest tangent (keeps chest-to-backrest distance 100% invariant!) so glutes/thighs rest flush on seat
    pelv_now = poser.bone_world_pt("pelvis", 0.30)
    dz_seat = seat_z_target - pelv_now.z
    if dz_seat > 0.0:
        arm_obj.location += t_inc * (dz_seat / max(0.25, t_inc.z))
        poser.sync_deps()


def _body_min_z(body: bpy.types.Object) -> float:
    assert not body.hide_viewport, "Cannot evaluate _body_min_z on a viewport-hidden mesh (causes mask/beauty desync)"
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


def _solve_floor_hand_ik(
    poser: sk.SkeletonPoser,
    side: str,
    target_world: Vector,
    elbow_pole_world: Vector,
    fingers_y: float = -1.0,
    protract_deg: float = 0.0,
    pin_grip: bool = False,
    grip_palm_offset: float = 0.012,
) -> None:
    """Plant open palm flat on horizontal floor/mat/bench with zero upward finger-flipper bend."""
    s = 1.0 if side == "L" else -1.0
    # Pinky axis: lateral (+s*X) when fingers point forward (-Y), medial (-s*X) when fingers point back (+Y)
    bar_ax = Vector((s if fingers_y < 0.0 else -s, 0.0, 0.0))
    poser.solve_arm_ik(
        side, target_world, elbow_pole_world,
        bar_axis_world=bar_ax, grip_curl=0.0, wrist_ext_deg=0.0, protract_deg=protract_deg,
    )
    poser.sync_deps()
    el = poser.bone_world_pt(f"forearm.{side}", 0.0)
    wr = poser.bone_world_pt(f"hand.{side}", 0.0)
    d_fore = (wr - el).normalized()
    horiz = d_fore.y * (1.0 if fingers_y > 0.0 else -1.0)
    vert = -d_fore.z
    ext_deg = max(-35.0, min(118.0, math.degrees(math.atan2(vert, horiz))))
    poser.solve_arm_ik(
        side, target_world, elbow_pole_world,
        bar_axis_world=bar_ax, grip_curl=0.0, wrist_ext_deg=ext_deg, protract_deg=protract_deg,
        pin_grip=pin_grip, grip_palm_offset=grip_palm_offset,
    )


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
    override_m = prop_ctx.get("single_db_matrix")
    if override_m is not None:
        db.matrix_world = override_m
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
    cycle_t: float | None = None,
) -> None:
    """Apply exact biomechanical skeletal pose, contact pinning & equipment sync for rep_t in [0..1]."""
    poser.reset()
    u = _ease(rep_t)
    u_mid = math.sin(math.pi * u)
    ecc_dir = math.sin(2.0 * math.pi * float(cycle_t)) if (cycle_t is not None) else 0.0
    arm_obj = poser.arm_obj
    explicit_bar_pos: Vector | None = None
    single_db_axis: Vector | None = None
    single_db_shift: float = 0.0
    cable_handle_axis: Vector | None = None

    arm_r = poser.arm_reach("L")
    full_arm = poser.full_arm_reach("L")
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
        reach = full_arm * 0.992
        for side, s in (("L", 1.0), ("R", -1.0)):
            arm_d = Vector((0.0, -math.sin(ang), -math.cos(ang))).normalized()
            sh = _post_clav_sh(poser, side, arm_d)
            hand_t = sh + Vector((s * (0.046 - 0.042 * u), -reach * math.sin(ang), -reach * math.cos(ang)))
            hand_t = _clamp_arm_target(sh, hand_t, full_arm * 0.996)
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
        rear_ank = Vector((-0.155 * hs, 0.42 * hs, 0.172 * hs))
        poser.solve_leg_ik(
            "R",
            rear_ank,
            Vector((-0.08, -1.0, -0.15)),
            foot_dir_world=Vector((0.0, -0.34, -0.94)).normalized(),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
            foot_up_world=Vector((0.0, 0.0, 1.0)),
            preserve_foot_pitch=True,
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = _clamp_arm_target(
                sh,
                Vector((s * (sh_x_rest + 0.125 * hs), sh.y + 0.03, max(0.32 * hs, sh.z - full_arm * 0.995))),
                full_arm * 1.02,
            )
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.20, -0.98)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.20, -0.98)))
        bar_y = (sh_l.y - 0.185 * hs) * (1.0 - u) + (sh_l.y - 0.085 * hs) * u
        # Straight hanging arms clearing anterior thighs on BOTH Male & Female!
        bar_z = max(0.22, sh_l.z - full_arm * 0.992)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.080), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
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
        # Flat bench top for hip_thrust is Z=0.430m; seat upper back flush on bench edge across u=0..1 for both M & F
        arm_obj.location = Vector((0.0, (0.04 + 0.04 * u) - ch_pt.y, (0.430 + (0.168 * (1.0 - u) + 0.124 * u) * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.195 * hs, -0.76 * hs, ank_z)),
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
        # Seat barbell snugly in anterior hip crease saddle (<=6mm soft-pad compression, <=15mm gap on BOTH M & F!)
        bar_pt = hip_j + th_dir * ((0.118 * (1.0 - u) + 0.024 * u) * hs) + th_up * ((0.146 + 0.085 * (1.0 - hs)) * hs)
        explicit_bar_pos = bar_pt
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.088), bar_pt.y, bar_pt.z)) + th_up * 0.015,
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
                foot_dir=Vector((0.0, 0.76, -0.65)).normalized(),
                toe_dir=Vector((0.0, 0.99, -0.10)).normalized(),
                foot_up=Vector((0.0, -0.65, -0.76)),
            )
        poser.sync_deps()
        z_min_l = _body_min_z(body)
        if z_min_l < 0.018:
            arm_obj.location.z += (0.018 - z_min_l)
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
        # Calf block top is at Z=0.11, world Y=[-0.20, -0.06]; pin balls of feet flush atop rear deck while heels drop freely behind!
        _fb = arm_obj.data.bones["foot.L"]
        foot_len = (_fb.tail_local - _fb.head_local).length
        ball_y = -0.070
        ball_z = 0.1445 * (1.0 - u) + 0.132 * u
        foot_ang = math.radians(-16.0 + 62.0 * u)
        ankle_y = ball_y + foot_len * math.cos(foot_ang)
        ankle_z = ball_z + foot_len * math.sin(foot_ang)
        arm_obj.location = Vector((0.0, ankle_y - 0.02, ankle_z - ank_z))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, 0.0)
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ball_pt = Vector((s * 0.148 * hs, ball_y, ball_z))
            ank_pt = Vector((s * 0.148 * hs, ankle_y, ankle_z))
            f_dir = (ball_pt - ank_pt).normalized()
            poser.solve_leg_ik(
                side,
                ank_pt,
                Vector((s * 0.08, -1.0, 0.05)),
                foot_dir_world=f_dir,
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                foot_up_world=Vector((0.0, 0.0, 1.0)),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.112 * hs), sh.y - 0.02, sh.z - full_arm * 0.994)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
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
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        mid_y = 0.5 * (ch_pt.y + pelv_pt.y)
        arm_obj.location = Vector((0.0, 0.04 - mid_y, (0.440 + 0.121 * hs) - ch_pt.z))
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
        sh_pt = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        sh_y = sh_pt.y
        top_z = sh_pt.z + full_arm * 0.992
        bot_z = sh_pt.z + 0.126 * hs
        bar_y = sh_y - 0.04 - 0.10 * hs * u
        bar_z = top_z - (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.155 * hs), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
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
        _seat_on_incline_backrest(arm_obj, poser, ch_offset=0.1255 * hs, pelv_y_target=-0.02, seat_z_target=0.464 + 0.122 * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.315 * hs, -0.43 * hs, ank_z)),
                Vector((s * 0.48, -0.35, 0.85)).normalized(),
                foot_dir_world=Vector((s * 0.16, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.16, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_pt = _post_clav_sh(poser, "L", Vector((0.0, -0.25, 0.97)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.25, 0.97)))
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.155 * hs - 0.125 * hs * u)
            hy = sh_pt.y - 0.18 * hs + 0.04 * u
            hz = (sh_pt.z + 0.125 * hs) + (full_arm * 0.992 - 0.125 * hs) * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.72, -0.22, -0.66)).normalized(),
                # Natural ~20 deg ergonomic incline dumbbell press alignment across chest (NEVER longitudinal!)
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=18.0,
            )

    elif arch == "chest_fly":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), (0.440 + 0.121 * hs) - ch_pt.z))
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
        ang = math.radians(76.0 * (1.0 - u) - 6.0 * u)
        # Athletic ~24-30 deg fly elbow bend across entire arc!
        arc_r = full_arm * 0.968
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(ang), 0.0, math.cos(ang))))
            hx = s * (abs(sh.x) + arc_r * math.sin(ang))
            hz = sh.z + arc_r * math.cos(ang)
            hy = sh.y - 0.04 * hs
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
        # Full straight-arm top lockout (~19 deg on BOTH M & F) down to chest near mat (~4.0 deg) with rock-stationary planted palms & toes!
        top_elev = 20.8 + 6.0 * (1.0 - hs)
        plank_elev_deg = top_elev - (top_elev - 4.0) * u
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
        arm_obj.location = Vector((0.0, 0.66 * hs - ball_cur.y, 0.042 - ball_cur.z))
        poser.sync_deps()
        # Pin hands at constant world Y directly under lockout shoulders (<1.2cm slide, wr_ext <= 83 deg!)
        fixed_hand_y = -0.562 * hs - 0.010 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.068), fixed_hand_y, 0.032)),
                Vector((s * 0.58, 0.72, 0.38)),
                fingers_y=-1.0,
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
        _sh_l_dip = _post_clav_sh(poser, "L", Vector((0.15, 0.0, -0.99)), shrug_boost_deg=-4.0 + 4.0 * u, protract_deg=-14.0 * u)
        _sh_r_dip = _post_clav_sh(poser, "R", Vector((-0.15, 0.0, -0.99)), shrug_boost_deg=-4.0 + 4.0 * u, protract_deg=-14.0 * u)
        sh_cur = 0.5 * (_sh_l_dip + _sh_r_dip)
        _dx_dip = max(0.0, 0.280 - abs(_sh_l_dip.x))
        top_sh_off = math.sqrt(max(0.04, (full_arm * 0.990) ** 2 - _dx_dip * _dx_dip))
        target_sh_z = bar_z + (top_sh_off - 0.310 * hs * u)
        target_sh_y = -0.02 - 0.015 * u
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Parallel bars run along Y: thumbs forward (-Y), pinkies back (+Y) -> bar_axis = +Y on both sides!
            poser.solve_arm_ik(
                side,
                Vector((s * 0.280, 0.0, bar_z)),
                Vector((s * 0.52, 0.82, 0.22)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=10.0,
                shrug_boost_deg=-4.0 + 4.0 * u,
                protract_deg=-14.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "overhead_press":
        arm_obj.location = Vector((0.0, 0.006 * hs * ecc_dir, (-0.014 * (1.0 - u) - 0.005 * u - 0.004 * u_mid) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-2.0 + 1.2 * ecc_dir,
            spine_lo_pitch=-2.0 + 1.2 * ecc_dir,
            spine_hi_pitch=-2.5 + 1.5 * ecc_dir,
            chest_pitch=-3.5 + 1.5 * u + 1.5 * ecc_dir,
            neck_pitch=-4.0 * (1.0 - u) - 1.5 * u,
            head_pitch=-2.5 * (1.0 - u) - 1.5 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = -0.195 * hs + 0.18 * hs * u
        bar_z = (sh_pt.z + 0.04) + (0.585 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            pole = Vector((s * (0.38 + 0.44 * u), -0.82 + 1.24 * u, -0.42)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.115), bar_y, bar_z)),
                pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=26.0 - 8.0 * u,
                shrug_boost_deg=8.0 * u,
            )

    elif arch == "lateral_raise":
        arm_obj.location = Vector((0.0, 0.01 + 0.006 * hs * ecc_dir, (-0.015 - 0.005 * u_mid) * hs))
        poser.set_torso_chain(0.0, 3.0 + 1.2 * ecc_dir, 4.0 + 1.4 * ecc_dir, 4.0, 4.0, 1.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        ang = math.radians(14.0 + 75.0 * u)
        reach = full_arm * 0.978
        scap_fwd = math.radians(22.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            lat_r = reach * math.sin(ang)
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(ang) * math.cos(scap_fwd), -math.sin(ang) * math.sin(scap_fwd), -math.cos(ang))), shrug_boost_deg=2.5 * u)
            hx = s * (abs(sh.x) + lat_r * math.cos(scap_fwd))
            hy = sh.y - 0.03 - lat_r * math.sin(scap_fwd)
            hz = sh.z - reach * math.cos(ang)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.992)
            pole = Vector((s * 0.16, 0.88, -0.38 + 0.70 * u)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((-s * math.sin(scap_fwd), math.cos(scap_fwd), 0.0)).normalized(),
                grip_curl=1.0,
                shrug_boost_deg=2.5 * u,
            )

    elif arch == "tricep_pushdown":
        body_x = 0.10
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=6.0 + 1.4 * ecc_dir,
            spine_lo_pitch=8.0 + 1.5 * ecc_dir,
            spine_hi_pitch=10.0,
            chest_pitch=10.0 + 1.5 * ecc_dir,
            neck_pitch=5.0,
            head_pitch=-1.5,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((body_x + 0.006 * hs * ecc_dir, -pelv_pt.y, (-0.024 - 0.005 * u_mid) * hs))
        _pin_standing_feet(
            poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z,
            toe_out_deg=6.0, yaw_deg=-90.0, stagger_y=0.08 * hs, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((-0.25, 0.0, -0.97)))
        _post_clav_sh(poser, "R", Vector((-0.25, 0.0, -0.97)))
        # Full triceps lockout at bottom (~16 deg elbow on BOTH M & F) clearing thighs cleanly!
        theta = math.radians(122.0 - 118.0 * u)
        elbow_x = sh_l.x - 0.092 * hs
        elbow_z = sh_l.z - 0.275 * hs
        fore_len = full_arm * 0.560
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
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), (0.440 + 0.121 * hs) - ch_pt.z))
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
        sh_pt = _post_clav_sh(poser, "L", Vector((0.0, 0.15, 0.99)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.15, 0.99)))
        el_y = sh_pt.y + 0.075 * hs
        el_z = sh_pt.z + 0.275 * hs
        ang_f = math.radians(114.0 * (1.0 - u) + 0.0 * u)
        fore_arc = full_arm * 0.994 - 0.275 * hs
        bar_y = el_y + fore_arc * math.sin(ang_f)
        bar_z = el_z + fore_arc * math.cos(ang_f)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * max(0.145 * hs, sh_x_rest - 0.010 * hs), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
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
        arm_obj.location = Vector((0.0, 0.008 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0 * u + 1.2 * ecc_dir, 2.0 * u + 1.2 * ecc_dir, 1.0 * u, 0.5 * ecc_dir, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.118 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=6.0)
        poser.sync_deps()
        theta = math.radians(28.0 + 108.0 * u)
        ua_len = 0.295 * hs
        fore_len = (0.315 * (1.0 - u) + 0.295 * u) * hs
        hx_bot = max(0.266, sh_x_rest + 0.066 * hs)
        hx_top = sh_x_rest + 0.022 * hs
        tuck_w = (1.0 - u) ** 1.45
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            # Keep elbows tucked cleanly beside ribs throughout strict standing curl;
            # hands clear thighs cleanly (including wider female hip contour + fixed dumbbell plate radius) with zero winging!
            el_y = sh.y - 0.062 * hs - 0.014 * hs * u
            el_z = sh.z - ua_len * 0.98
            hx = s * (hx_bot * tuck_w + hx_top * (1.0 - tuck_w))
            hy = el_y - fore_len * math.sin(theta)
            hz = el_z - fore_len * math.cos(theta)
            pole = Vector((s * 0.03, 0.34 * (1.0 - u) + 0.14 * u, -0.94)).normalized()
            # Natural supination: starts vertical-neutral beside outer thighs at bottom hang, supinating smoothly across full curl arc
            sup_blend = 0.45 * u + 0.55 * _ease(u)
            bar_ax = Vector((-s * (0.04 + 0.96 * sup_blend), (1.0 - sup_blend) * 0.999, 0.0)).normalized()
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
            sh_p = -38.0 - 16.0 * u
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(6.0 + 8.0 * u, s * 2.0),
                shin_dir=_dir_pitch_x(sh_p, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(sh_p + 44.0),
                toe_dir=_dir_pitch_x(sh_p + 44.0),
                foot_up=Vector((0.0, -0.4, 0.9)),
            )
        poser.sync_deps()
        grip_x = max(0.285, sh_x_rest + 0.135)
        _sh_l_pu = _post_clav_sh(poser, "L", Vector((0.18, 0.0, 0.98)), shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u)
        _sh_r_pu = _post_clav_sh(poser, "R", Vector((-0.18, 0.0, 0.98)), shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u)
        sh_cur = 0.5 * (_sh_l_pu + _sh_r_pu)
        _dx_pu = max(0.0, grip_x - abs(_sh_l_pu.x))
        target_sh_y = 0.075 + 0.105 * u
        hang_drop = math.sqrt(max(0.04, (full_arm * 0.992) ** 2 - _dx_pu * _dx_pu - 0.075 * 0.075))
        pull_rise = max(0.32 * hs, hang_drop - 0.135 * hs)
        target_sh_z = bar_z - (hang_drop - pull_rise * u)
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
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
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        # Seat hips flush on Z=0.44 seat pad for BOTH Male & Female!
        arm_obj.location = Vector((0.0, -0.04 - pelv_pt.y, (0.440 + 0.103 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.215 * hs, -0.37 * hs, ank_z)),
                Vector((s * 0.14, -1.0, 0.15)),
                foot_dir_world=Vector((s * 0.08, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.08, -0.99, 0.0)),
            )
        poser.sync_deps()
        # Pre-elevate clavicles overhead so sh_pt matches true grip height (0 overreach)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(side, Vector((s * 0.10, -0.20, 1.0)), shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        top_z = sh_pt.z + full_arm * 0.968
        bot_z = sh_pt.z + 0.045 * hs
        # Anchor lat bar relative to shoulders cleanly ahead of clavicles/chest on both Male & Female!
        bar_y = sh_pt.y - 0.130 * hs - 0.075 * hs * u
        bar_z = top_z - (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.145 * hs), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.78, 0.32, -0.54)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "seated_cable_row":
        body_x = 0.16 * hs + 0.03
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
        arm_obj.location = Vector((body_x - pelv_pt.x, -pelv_pt.y, (0.440 + 0.095 * hs) - pelv_pt.z))
        poser.sync_deps()
        # Footplate plane passes through (-0.552, 0, 0.289) with outward normal (0.899, 0, 0.438); offset ankle by exact sole height!
        fp_n = Vector((0.899, 0.0, 0.438)).normalized()
        fp_ank = Vector((-0.552, 0.0, 0.289)) + fp_n * (0.085 * hs + 0.002)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((fp_ank.x, -s * 0.13 * hs, fp_ank.z)),
                Vector((-0.25, -s * 0.10, 0.95)),
                foot_dir_world=Vector((-0.44, 0.0, 0.90)).normalized(),
                toe_dir_world=Vector((-0.44, 0.0, 0.90)).normalized(),
                foot_up_world=Vector((0.90, 0.0, 0.44)).normalized(),
            )
        poser.sync_deps()
        sh_pt = _post_clav_sh(poser, "L", Vector((-1.0, 0.0, 0.0)), protract_deg=8.0 * (1.0 - u) - 6.0 * u)
        _post_clav_sh(poser, "R", Vector((-1.0, 0.0, 0.0)), protract_deg=8.0 * (1.0 - u) - 6.0 * u)
        hx = (sh_pt.x - full_arm * 0.990) + (0.375 * hs) * u
        hz = (sh_pt.z - 0.20 * hs) + 0.02 * u
        cable_handle_axis = Vector((0.0, 0.0, 1.0))
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hy = -s * 0.078
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            pole = Vector((0.88, -s * 0.36, -0.30)).normalized()
            # Neutral vertical V-bar grip: thumbs UP (+Z), pinkies DOWN (-Z) -> bar_axis = -Z on both hands!
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                protract_deg=8.0 * (1.0 - u) - 6.0 * u,
            )

    elif arch == "inverted_row":
        bar_z = float(prop_ctx.get("bar_z", 1.14))
        # Pivot rigid plank cleanly around FIXED floor foot midpoint so heels NEVER slide, straight-arm bottom hang (~15-22 deg), head clears bar_z=1.14!
        heel_y_fixed = -1.14 * hs
        heel_z_fixed = 0.146
        start_deg = 21.6 + 29.0 * max(0.0, 1.0 - hs)
        end_deg = 33.2 + 20.0 * max(0.0, 1.0 - hs)
        plank_deg = start_deg + (end_deg - start_deg) * u
        torso_p = -(90.0 - plank_deg)
        leg_pitch_fwd = -torso_p
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_p,
            spine_lo_pitch=torso_p,
            spine_hi_pitch=torso_p,
            chest_pitch=torso_p,
            neck_pitch=torso_p + 22.0,
            head_pitch=torso_p + 38.0,
        )
        leg_dir = _dir_pitch_x(leg_pitch_fwd)
        rad_lp = math.radians(leg_pitch_fwd)
        knee_up = Vector((0.0, -math.cos(rad_lp), math.sin(rad_lp))).normalized()
        foot_world_dir = Vector((0.0, -0.45, 0.89)).normalized()
        foot_world_up = Vector((0.0, 0.89, 0.45)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=leg_dir,
                shin_dir=leg_dir,
                knee_fwd_hint=knee_up,
                foot_dir=foot_world_dir,
                toe_dir=foot_world_dir,
                foot_up=foot_world_up,
            )
        poser.sync_deps()
        foot_cur = 0.5 * (poser.bone_world_pt("foot.L", 0.5) + poser.bone_world_pt("foot.R", 0.5))
        arm_obj.location = Vector((0.0, heel_y_fixed - foot_cur.y, heel_z_fixed - foot_cur.z))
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        bar_y = (sh_l.y - 0.06) + 0.10 * u
        bot_z = max(0.24, sh_l.z - full_arm * 0.990)
        top_z = bot_z + 0.34 * hs
        bar_z = bot_z + (top_z - bot_z) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.105), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.38, 0.68, 0.62)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "face_pull":
        body_x = 0.22
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=-3.0 - 4.0 * u + 1.2 * ecc_dir,
            spine_lo_pitch=-4.0 - 6.0 * u + 1.2 * ecc_dir,
            spine_hi_pitch=-4.0 - 7.0 * u,
            chest_pitch=-5.0 - 8.0 * u,
            neck_pitch=-2.0,
            head_pitch=-1.5,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((body_x, -pelv_pt.y, (-0.032 - 0.005 * u_mid) * hs))
        _pin_standing_feet(
            poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z,
            toe_out_deg=8.0, yaw_deg=-90.0, stagger_y=0.12 * hs, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_pt = _post_clav_sh(poser, "L", Vector((-1.0, 0.0, 0.0)))
        _post_clav_sh(poser, "R", Vector((-1.0, 0.0, 0.0)))
        # Extended forward reach at u=0 (~17 deg on BOTH M & F) pulling cleanly beside ears/temples!
        hx = (sh_pt.x - full_arm * 1.018) + (0.48 * hs) * u
        hy_abs = 0.09 + 0.25 * hs * u
        hz = (sh_pt.z + 0.04) + 0.14 * hs * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hy = -s * hy_abs
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 1.022)
            pole = Vector((0.15 + 0.25 * u, -s * 0.86, -0.58 + 0.25 * u)).normalized()
            # Keep forearms angled cleanly below/behind rope tails with neutral thumb orientation
            bar_ax = Vector((-0.35 * u, -s * 0.38 * u, -(1.0 - 0.18 * u))).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=bar_ax,
                grip_curl=1.0,
                wrist_ext_deg=-14.0,
                protract_deg=6.0 * (1.0 - u) - 9.0 * u,
            )

    elif arch == "shrug":
        arm_obj.location = Vector((0.0, 0.02, (-0.016 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 4.0 + 1.0 * ecc_dir, 4.0, 4.0, 4.0 - 1.5 * u, -1.5 * u, -2.5 * u)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        shrug_deg = -8.0 + 34.0 * u
        # Pre-elevate clavicles first so bar target tracks the true post-shrug shoulder position
        # with straight hanging arms and clean forward clearance ahead of thighs & pelvis across all frames!
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(
                side,
                Vector((s * (sh_x_rest + 0.090), -0.155 * hs, -full_arm * 0.94)),
                shrug_boost_deg=shrug_deg,
                protract_deg=4.0,
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = min(sh_l.y - 0.145 * hs, -0.145 * hs)
        bar_z = sh_l.z - full_arm * 0.935
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.090), bar_y, bar_z)), full_arm * 0.985)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.22, 0.96, 0.12)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=shrug_deg,
                protract_deg=4.0,
            )

    elif arch == "deadlift":
        # Conventional Barbell Deadlift: u=0 floor setup (J-Toastie barbell plate radius = 0.155m -> bar Z=0.165m), u=1 upright lockout!
        hinge = 66.0 * (1.0 - u) + 3.0 * u
        arm_obj.location = Vector((0.0, 0.22 * hs * (1.0 - u), (-0.285 * (1.0 - u) - 0.02 * u_mid) * hs))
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.15, -0.98)))
        # Straight hanging arms across full floor-to-lockout pull clearing thighs/pelvis cleanly on M & F!
        bar_z = max(0.165, sh_l.z - full_arm * 0.992)
        bar_y = (sh_l.y - 0.075 * hs) * (1.0 - u) + (sh_l.y - 0.185 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.088 * hs), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.22, 0.95, 0.18)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "kettlebell_swing":
        hinge = 62.0 * (1.0 - u) + 2.0 * u
        arm_obj.location = Vector((0.0, 0.26 * hs * (1.0 - u), (-0.12 * (1.0 - u) - 0.015 * u) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.94,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.78,
            head_pitch=hinge * 0.60 - 2.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.235 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=14.0)
        poser.sync_deps()
        swing_ang = math.radians(-24.0 * (1.0 - u) + 92.0 * u)
        sw_dir = Vector((0.0, -math.sin(swing_ang), -math.cos(swing_ang))).normalized()
        sh_l = _post_clav_sh(poser, "L", sw_dir)
        _post_clav_sh(poser, "R", sw_dir)
        reach = full_arm * 0.992
        hy = sh_l.y - reach * math.sin(swing_ang)
        hz = sh_l.z - reach * math.cos(swing_ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * 0.038, hy, hz)), full_arm * 0.996)
            # Hands seated cleanly inside the 10cm straight top handle bar (±0.038m) with overhand closed fists!
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.24, 0.88, -0.35)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "dead_hang":
        bar_z = float(prop_ctx.get("bar_z", 2.18))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-2.0 - 2.0 * u,
            spine_lo_pitch=-2.0 - 4.0 * u,
            spine_hi_pitch=-2.0 - 5.0 * u,
            chest_pitch=-2.0 - 6.0 * u + 1.2 * ecc_dir,
            neck_pitch=-2.0,
            head_pitch=-1.0,
        )
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh_p = -16.0 - 3.0 * u
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(3.0, s * 1.5),
                shin_dir=_dir_pitch_x(sh_p, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(sh_p + 34.0),
                toe_dir=_dir_pitch_x(sh_p + 34.0),
                foot_up=Vector((0.0, -0.2, 0.98)),
            )
        poser.sync_deps()
        grip_x = max(0.285, sh_x_rest + 0.125)
        _sh_l_dh = _post_clav_sh(poser, "L", Vector((0.18, 0.0, 0.98)), shrug_boost_deg=4.5 * (1.0 - u) - 10.0 * u)
        _sh_r_dh = _post_clav_sh(poser, "R", Vector((-0.18, 0.0, 0.98)), shrug_boost_deg=4.5 * (1.0 - u) - 10.0 * u)
        sh_cur = 0.5 * (_sh_l_dh + _sh_r_dh)
        _dx_dh = max(0.0, grip_x - abs(_sh_l_dh.x))
        hang_drop = math.sqrt(max(0.04, (full_arm * 0.992) ** 2 - _dx_dh * _dx_dh))
        target_sh_z = bar_z - (hang_drop - 0.048 * hs * u)
        arm_obj.location = Vector((0.0, 0.02 - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.72, 0.58, -0.38)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=4.5 * (1.0 - u) - 10.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    # =========================================================================
    # 4. CORE, CALISTHENICS SKILL, CARDIO & MOBILITY
    # =========================================================================
    elif arch == "plank_hold":
        plank_elev_deg = 7.0 + 2.2 * u + 0.5 * ecc_dir
        plank_pitch = 90.0 - plank_elev_deg
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=plank_pitch,
            spine_lo_pitch=plank_pitch,
            spine_hi_pitch=plank_pitch - 1.5 * u,
            chest_pitch=plank_pitch - 2.0 * u,
            neck_pitch=plank_pitch - 7.0,
            head_pitch=plank_pitch - 9.0,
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
        arm_obj.location = Vector((0.0, 0.68 * hs - ball_cur.y, 0.046 - ball_cur.z))
        poser.sync_deps()
        sh_y = poser.bone_world_pt("upper_arm.L", 0.0).y
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.165 * hs, sh_y - 0.31 * hs, 0.056)),
                Vector((s * 0.12, 0.25, -0.96)),
                palm_dir_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=0.06,
                protract_deg=-4.0 * (1.0 - u) + 8.0 * u,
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
        leg_ang = 4.0 + 91.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(leg_ang, s * 1.5),
                shin_dir=_dir_pitch_x(leg_ang - 8.0 * u, s * 1.5),
                knee_fwd_hint=Vector((0.0, -math.cos(math.radians(leg_ang)), math.sin(math.radians(leg_ang)))),
                foot_dir=_dir_pitch_x(leg_ang + 48.0),
                toe_dir=_dir_pitch_x(leg_ang + 48.0),
                foot_up=Vector((0.0, -0.3, 0.95)),
            )
        poser.sync_deps()
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        hang_drop = 0.640 * hs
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
        arm_obj.location = Vector((0.0, 0.18 - pelv_pt.y, 0.145 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.15 * hs, -0.34 * hs, ank_z + 0.032)),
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
            spine_hi_pitch=3.0,
            chest_pitch=2.0,
            neck_pitch=1.0,
            head_pitch=-1.5,
        )
        # u=0: crisp Tuck L-Sit (knees tucked high toward chest, distinct from vertical leg hang); u=1: full horizontal 90 deg straight-leg L-sit!
        th_deg = 98.0 - 6.0 * u
        sh_deg = -32.0 + 124.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Point toes cleanly collinear with shins (plantar-flexed gymnast toes, zero ankle twist!)
            foot_p = sh_deg + 14.0 * (1.0 - u) + 8.0 * u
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
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(side, Vector((s * 0.05, 0.0, -1.0)), shrug_boost_deg=-10.0)
        poser.sync_deps()
        _ab = arm_obj.data.bones
        _arm_tot = (
            (_ab["upper_arm.L"].tail_local - _ab["upper_arm.L"].head_local).length
            + (_ab["upper_arm_twist.L"].tail_local - _ab["upper_arm_twist.L"].head_local).length
            + (_ab["forearm.L"].tail_local - _ab["forearm.L"].head_local).length
            + (_ab["forearm_twist.L"].tail_local - _ab["forearm_twist.L"].head_local).length
            + 0.55 * (_ab["hand.L"].tail_local - _ab["hand.L"].head_local).length
        )
        _sh_l_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        _dx_b = max(0.0, 0.280 - abs(_sh_l_pt.x))
        _dz_b = math.sqrt(max(0.04, (_arm_tot * 0.982) ** 2 - _dx_b * _dx_b))
        sh_cur = 0.5 * (_sh_l_pt + poser.bone_world_pt("upper_arm.R", 0.0))
        arm_obj.location = Vector((0.0, -0.01 - sh_cur.y, (bar_z + _dz_b + 0.036 * hs) - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.280, 0.0, bar_z)),
                Vector((s * 0.20, 0.96, 0.18)),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=8.0,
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
        reach = full_arm * 0.985
        ang = math.radians(32.0 + 54.0 * u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, -math.sin(ang), -math.cos(ang))))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.02), sh.y - reach * math.sin(ang), sh.z - reach * math.cos(ang))), full_arm * 0.994)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.25, 0.45, -0.85)).normalized(),
                palm_dir_world=Vector((-s, 0.0, -0.2)).normalized(),
                grip_curl=0.25,
            )

    elif arch == "handstand_pushup":
        # Vertical inverted Handstand Push-Up on mat: fingers forward (-Y), elbows flaring slightly back (+Y), deep ~115 deg ROM!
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
                foot_dir=Vector((0.0, 0.35, 0.94)).normalized(),
                toe_dir=Vector((0.0, 0.25, 0.97)).normalized(),
                foot_up=Vector((0.0, -0.94, 0.35)).normalized(),
            )
        poser.sync_deps()
        _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        top_sh_z = full_arm * 0.942 + 0.049
        bot_sh_z = top_sh_z - 0.240 * hs
        target_sh_z = top_sh_z * (1.0 - u) + bot_sh_z * u
        arm_obj.location = Vector((0.0, (-0.048 - 0.008 * u) - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        # Guarantee head crown stays comfortably above gym mat top face (Z=0.018) BEFORE pinning hands!
        z_crown = _body_min_z(body)
        if z_crown < 0.024:
            arm_obj.location.z += (0.024 - z_crown)
            poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser,
                side,
                Vector((s * (sh_x_rest + 0.042), -0.055, 0.049)),
                Vector((s * 0.58, 0.64, 0.50)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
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
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = Vector((ch_b.col[2].x, ch_b.col[2].y, 0.0)).normalized()
        elev_ang = math.radians(24.0 - 68.0 * u)
        arm_wc = (ch_fwd * math.cos(elev_ang) + Vector((0.0, 0.0, math.sin(elev_ang)))).normalized()
        sh_l_w = _post_clav_sh(poser, "L", arm_wc)
        sh_r_w = _post_clav_sh(poser, "R", arm_wc)
        sh_mid = 0.5 * (sh_l_w + sh_r_w)
        arc_r = full_arm * 0.992
        grip_c = sh_mid + ch_fwd * (arc_r * math.cos(elev_ang)) + Vector((0.0, 0.0, arc_r * math.sin(elev_ang)))
        pulley_ref = prop_ctx.get("pulley_pt", Vector((-0.72, -0.36, 1.84)))
        pull_vec = (pulley_ref - grip_c).normalized()
        h_ax = Vector((0.0, 0.0, 1.0)) - pull_vec * pull_vec.z
        h_ax = h_ax.normalized() if h_ax.length > 0.2 else Vector((0.0, 1.0, 0.0))
        cable_handle_axis = h_ax
        poser.solve_arm_ik(
            "L", _clamp_arm_target(sh_l_w, grip_c + h_ax * 0.032, full_arm * 0.996), Vector((0.54, 0.24, -0.81)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )
        poser.solve_arm_ik(
            "R", _clamp_arm_target(sh_r_w, grip_c - h_ax * 0.036, full_arm * 0.996), Vector((-0.42, -0.35, -0.84)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )

    elif arch == "ab_wheel":
        knee_y = 0.34 * hs
        knee_z = 0.062
        thigh_lean_deg = 2.0 + 58.0 * u
        torso_pitch_deg = 60.0 + 22.0 * u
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
        z_min_aw = _body_min_z(body)
        if abs(z_min_aw - 0.0145) > 0.003:
            arm_obj.location.z += (0.0145 - z_min_aw)
            poser.sync_deps()
        aw_dir = Vector((0.0, -0.32 - 0.54 * u, -0.94 + 0.34 * u)).normalized()
        sh_l = _post_clav_sh(poser, "L", aw_dir)
        _post_clav_sh(poser, "R", aw_dir)
        wz = 0.018 + 0.095
        dz = sh_l.z - wz
        wheel_x = max(0.126, min(0.150, sh_x_rest * 0.72))
        dx_w = abs(sh_l.x) - wheel_x
        reach_target = full_arm * 0.996
        horiz_reach = math.sqrt(max(0.01, reach_target * reach_target - dz * dz - dx_w * dx_w))
        wheel_y = sh_l.y - horiz_reach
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
        # Running Stride: physiological CoM arc (smooth 24-frame stride step < 17.5cm!)
        phi = 2.0 * math.pi * rep_t
        s_ang = math.cos(phi)    # +1 at f=0 (L forward), -1 at f=12 (R forward)
        c_ang = -math.sin(phi)   # +1 during backward->forward swing recovery, -1 during forward->down stance drive
        arm_obj.location = Vector((0.0, 0.0, (-0.005 + 0.056 * abs(s_ang)) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=8.0,
            spine_lo_pitch=10.0,
            spine_hi_pitch=11.0,
            chest_pitch=11.0,
            neck_pitch=5.0,
            head_pitch=1.0,
            spine_twist_deg=14.0 * s_ang,
            pelvis_roll=2.5 * s_ang,
        )
        for side, sgn in (("L", 1.0), ("R", -1.0)):
            ph = sgn * s_ang
            sw = sgn * c_ang
            thigh_p = 12.0 + 31.0 * ph
            knee_bend = 22.0 + 26.0 * max(0.0, -ph) + 39.0 * max(0.0, sw)
            shin_p = thigh_p - knee_bend
            foot_p = shin_p + 76.0 - 14.0 * max(0.0, -ph)
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(thigh_p, sgn * 1.5),
                shin_dir=_dir_pitch_x(shin_p, sgn * 1.5),
                knee_fwd_hint=Vector((sgn * 0.05, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(foot_p),
                toe_dir=_dir_pitch_x(foot_p + 8.0),
                foot_up=Vector((0.0, 0.15, 0.98)),
            )
            ua_p = -4.0 - 34.0 * ph
            fa_p = ua_p + 92.0 + 8.0 * (-ph)
            poser.solve_arm_fk(
                side,
                upper_dir=_dir_pitch_x(ua_p, sgn * 6.0),
                fore_dir=_dir_pitch_x(fa_p, -sgn * 8.0),
                elbow_back_hint=Vector((sgn * 0.25, math.cos(math.radians(ua_p)), -math.sin(math.radians(ua_p)))),
                palm_dir_world=Vector((-sgn, 0.0, 0.0)),
                grip_curl=0.80,
            )
        poser.sync_deps()

    elif arch == "mobility_stretch":
        # Half-Kneeling Hip Flexor + Open-Book Thoracic Rotation: back knee flush on Z=0.018 mat!
        rot_z = 0.0 + 60.0 * u
        knee_r_y = 0.15 * hs
        knee_r_z = 0.056
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        back_lean = math.radians(2.0 + 8.0 * u)
        hip_y = knee_r_y - L_thigh * math.sin(back_lean)
        hip_z = knee_r_z + L_thigh * math.cos(back_lean)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=3.0,
            spine_lo_pitch=3.0,
            spine_hi_pitch=3.0,
            chest_pitch=3.0,
            neck_pitch=1.5,
            head_pitch=-1.0,
            spine_twist_deg=rot_z,
            head_yaw_deg=0.55 * rot_z,
        )
        poser.sync_deps()
        hr_cur = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, hip_y - hr_cur.y, hip_z - hr_cur.z))
        poser.sync_deps()

        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, math.sin(back_lean), -math.cos(back_lean))).normalized(),
            shin_dir=Vector((0.0, 0.996, 0.06)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.92, -0.26)).normalized(),
            toe_dir=Vector((0.0, 0.998, 0.04)).normalized(),
            foot_up=Vector((0.0, -0.52, -0.85)),
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.40 * hs, ank_z + 0.022)),
            Vector((0.08, -1.0, 0.08)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.018) > 0.004:
            arm_obj.location.z += (0.018 - z_min)
            poser.sync_deps()
            poser.solve_leg_ik(
                "L",
                Vector((0.155 * hs, -0.40 * hs, ank_z + 0.018)),
                Vector((0.08, -1.0, 0.08)),
                foot_dir_world=Vector((0.0, -1.0, 0.0)),
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
            )
            poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        hp_l = poser.bone_world_pt("thigh.L", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        r_targ = hp_l.lerp(kn_l, 0.36) + Vector((0.0, 0.0, 0.05))
        rv = r_targ - sh_r
        if rv.length > 0.47 * hs:
            r_targ = sh_r + rv.normalized() * (0.47 * hs)
        poser.solve_arm_ik(
            "R",
            r_targ,
            Vector((-0.65, 0.15, -0.74)),
            palm_dir_world=Vector((0.65, 0.35, -0.68)),
            grip_curl=0.14,
        )
        open_rad = math.radians(-8.0 + 108.0 * u)
        sweep_r = 0.500 * hs
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        l_target = sh_l + Vector((sweep_r * math.sin(open_rad), -sweep_r * math.cos(open_rad), 0.02))
        l_pole = Vector((0.20 * math.cos(open_rad), 0.20 * math.sin(open_rad), -0.96)).normalized()
        l_palm = Vector((-math.cos(open_rad), -math.sin(open_rad), 0.10)).normalized()
        poser.solve_arm_ik("L", l_target, l_pole, palm_dir_world=l_palm, grip_curl=0.14)
        poser.sync_deps()

    # =========================================================================
    # 5. EXPANDED GYM & DUMBBELL / BARBELL SPECIALIST ARCHETYPES (12 NEW)
    # =========================================================================
    elif arch == "one_arm_dumbbell_row":
        # Classic Bench-Supported One-Arm Dumbbell Row: R knee + straight R supporting arm flush on Z=0.44 bench, L foot planted on floor, L arm straight bottom hang!
        bench_top_z = 0.44
        knee_r_y = 0.28 * hs
        knee_r_z = bench_top_z + 0.044 * hs
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        thigh_fwd = math.radians(22.0)
        hip_y = knee_r_y - L_thigh * math.sin(thigh_fwd)
        hip_z = knee_r_z + L_thigh * math.cos(thigh_fwd)

        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=70.0,
            spine_lo_pitch=72.0,
            spine_hi_pitch=73.0,
            chest_pitch=74.0,
            neck_pitch=58.0,
            head_pitch=46.0,
            spine_twist_deg=4.0 * u,
            axial_twist=True,
        )
        poser.sync_deps()
        hr_cur = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((-0.050 - hr_cur.x, hip_y - hr_cur.y, hip_z - hr_cur.z))
        poser.sync_deps()

        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, math.sin(thigh_fwd), -math.cos(thigh_fwd))).normalized(),
            shin_dir=Vector((0.0, 0.996, 0.04)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.94, -0.34)).normalized(),
            toe_dir=Vector((0.0, 0.98, -0.18)).normalized(),
            foot_up=Vector((0.0, -0.34, -0.94)),
        )
        # Left leg planted flat on Z=0 floor within both Male & Female leg reach!
        poser.solve_leg_ik(
            "L",
            Vector((0.200 * hs, 0.14 * hs, ank_z)),
            Vector((0.20, -0.96, 0.14)).normalized(),
            foot_dir_world=Vector((0.18, -0.98, 0.0)).normalized(),
            toe_dir_world=Vector((0.18, -0.98, 0.0)).normalized(),
        )
        poser.sync_deps()

        # Right hand planted FLAT and flush on top of bench pad (Z=0.440) directly under Right shoulder (straight supporting pillar!)
        sh_r_pre = _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        _solve_floor_hand_ik(
            poser,
            "R",
            Vector((-0.065, -0.38 * hs, bench_top_z + 0.012)),
            Vector((-0.20, 0.94, 0.28)).normalized(),
            fingers_y=-1.0,
            pin_grip=True,
            grip_palm_offset=0.012,
        )
        # Left arm rows single dumbbell from straight bottom hang (~17 deg on BOTH M & F) cleanly OUTSIDE bench edge (+0.08)!
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)), shrug_boost_deg=2.0 * (1.0 - u) - 5.0 * u, protract_deg=6.0 * (1.0 - u) - 8.0 * u)
        hx = max(0.335, sh_l.x + 0.095 - 0.015 * u)
        hy = sh_l.y - 0.02 + 0.14 * hs * u
        bot_hz = max(0.22, sh_l.z - full_arm * 0.990)
        hz = bot_hz + (0.365 * hs) * u
        ht_l = _clamp_arm_target(sh_l, Vector((hx, hy, hz)), full_arm * 0.996)
        poser.solve_arm_ik(
            "L",
            ht_l,
            Vector((0.30, 0.52, 0.80)).normalized(),
            bar_axis_world=Vector((0.0, 1.0, 0.0)),
            grip_curl=1.0,
            shrug_boost_deg=2.0 * (1.0 - u) - 5.0 * u,
            protract_deg=6.0 * (1.0 - u) - 8.0 * u,
        )

    elif arch == "barbell_squat":
        # Barbell Back Squat: Olympic barbell seated flush across upper traps, both closed fists clear of collars!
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
        bar_center = nk_pt + ch_back * (0.092 * hs) + ch_up * (0.032 * hs)
        explicit_bar_pos = bar_center
        grip_x = sh_x_rest + 0.195 * hs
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
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), (0.440 + 0.121 * hs) - ch_pt.z))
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
        sh_pt = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        top_z = sh_pt.z + full_arm * 0.992
        bot_z = sh_pt.z + 0.165 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.015 + 0.155 * hs * u)
            hy = sh_pt.y - 0.05 - 0.07 * hs * u
            hz = top_z - (top_z - bot_z) * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.72, -0.56, -0.40)).normalized(),
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=20.0,
            )

    elif arch == "dumbbell_shoulder_press":
        arm_obj.location = Vector((0.0, 0.005 * hs * ecc_dir, (-0.014 * (1.0 - u) - 0.006 * u - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, -2.0 + 1.2 * ecc_dir, -2.0 + 1.2 * ecc_dir, -2.0, -2.5 + 1.5 * ecc_dir, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.195 * hs - 0.165 * hs * u)
            hy = sh_pt.y - 0.07 * hs + 0.05 * hs * u
            hz = (sh_pt.z + 0.175 * hs) + (0.480 * hs) * u
            pole = Vector((s * (0.78 + 0.08 * u), -0.42 + 0.60 * u, -0.46)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=18.0 - 4.0 * u,
                shrug_boost_deg=4.5 * u,
            )

    elif arch == "barbell_curl":
        arm_obj.location = Vector((0.0, 0.008 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.5 + 1.2 * ecc_dir, 2.5 + 1.2 * ecc_dir, 2.0 - 1.0 * u, 1.5 - 1.5 * u, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        # Keep straight hanging arms slightly forward of thighs at bottom (u=0 -> bar clearly ahead of quads),
        # then sweep elbows back beside ribs as forearms curl cleanly up in front of chest!
        theta = math.radians(6.0 + 118.0 * u)
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.25, -0.97)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.25, -0.97)))
        ua_len = 0.268 * hs
        fore_len = (full_arm * 0.990 - ua_len) * (1.0 - u) + (0.295 * hs) * u
        el_y = sh_l.y - (0.048 * (1.0 - u) + 0.015 * u) * hs
        el_z = sh_l.z - ua_len * (0.98 * (1.0 - u) + 0.97 * u)
        hy = min(el_y - fore_len * math.sin(theta), -0.148 * hs)
        hz = el_z - fore_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.068 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            pole = Vector((s * 0.08, 0.35 * (1.0 - u) + 0.18 * u, -0.92)).normalized()
            # Full underhand supinated grip on barbell: thumbs outward (+X on L), pinkies inward (-X on L)!
            poser.solve_arm_ik(
                side,
                ht,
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)), shrug_boost_deg=-4.0 * u, protract_deg=-6.0 * u)
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)), shrug_boost_deg=-4.0 * u, protract_deg=-6.0 * u)
        hy = (sh_l.y - 0.06) + 0.11 * hs * u
        bot_z = max(0.26, sh_l.z - full_arm * 0.990)
        hz = bot_z + (0.345 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.075 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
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
        sweep = math.radians(14.0 + 72.0 * u)
        reach = full_arm * 0.960
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(sweep), 0.0, -math.cos(sweep))))
            hx = s * (abs(sh.x) * (0.45 + 0.55 * u) + reach * math.sin(sweep))
            hy = sh.y - 0.02 + 0.05 * u
            hz = sh.z - reach * math.cos(sweep)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.975)
            pole = Vector((s * 0.25, 0.45, 0.85)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "overhead_tricep_extension":
        arm_obj.location = Vector((0.0, 0.01 * hs + 0.005 * hs * ecc_dir, (-0.014 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 1.5 + 1.0 * ecc_dir, 1.5, 1.5, 1.5 - 1.5 * u, 2.0, 1.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        # Both hands cup cleanly under top dumbbell flange (X=+-0.078m clears shaft/thumbs 100%, gap <= 5mm, straight top lockout!)
        sh_l_ot = _post_clav_sh(poser, "L", Vector((0.0, 0.12, 0.99)), shrug_boost_deg=6.0 * u)
        sh_r_ot = _post_clav_sh(poser, "R", Vector((0.0, 0.12, 0.99)), shrug_boost_deg=6.0 * u)
        sh_mid = 0.5 * (sh_l_ot + sh_r_ot)
        el_y = sh_mid.y + 0.095 * hs
        el_z = sh_mid.z + 0.275 * hs
        ang_deg = 112.0 * (1.0 - u) + 0.0 * u
        ang = math.radians(ang_deg)
        f_arc = full_arm * 0.994 - 0.275 * hs
        hy = el_y + f_arc * math.sin(ang)
        hz = el_z + f_arc * math.cos(ang)
        single_db_axis = Vector((0.0, 0.0, 1.0))
        # Top inner flange sits at local y=+0.063m; gender-tuned X & shift keep gap <=5mm with 0mm shaft/plate clip on BOTH M & F!
        single_db_shift = -0.0454 - 0.0052 * u - (0.122 + 0.042 * u) * (1.0 - hs)
        ot_x = 0.112 - 0.080 * (1.0 - hs) * max(0.0, 1.0 - 2.2 * max(0.0, u - 0.55))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * ot_x, hy, hz)),
                Vector((-s * 0.06, -0.95, 0.30)).normalized(),
                palm_dir_world=Vector((-s * 0.06, -0.04, 0.997)).normalized(),
                grip_curl=0.04,
                wrist_ext_deg=24.0 * (1.0 - u) + 72.0 * u,
                shrug_boost_deg=6.0 * u,
            )

    elif arch == "tricep_kickback":
        arm_obj.location = Vector((0.0, 0.22 * hs, (-0.115 - 0.005 * u_mid) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=56.0,
            spine_lo_pitch=62.0,
            spine_hi_pitch=64.0,
            chest_pitch=64.0 + 1.5 * ecc_dir,
            neck_pitch=48.0,
            head_pitch=34.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        # Upper arms pinned high & parallel to torso; forearms hinge from vertical hang (u=0) straight back to crisp lockout (u=1)!
        el_y = sh_l.y + 0.240 * hs
        el_z = sh_l.z - 0.005 * hs
        kick_ang = math.radians(6.0 + 84.0 * u)  # 6 = vertical down (-Z), 90 = straight back (+Y)
        fore_arc = 0.335 * hs
        hy = el_y + fore_arc * math.sin(kick_ang)
        hz = el_z - fore_arc * math.cos(kick_ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x_rest + 0.122 * hs)
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.18, 0.45, 0.88)).normalized(),
                bar_axis_world=Vector((0.0, math.cos(kick_ang), math.sin(kick_ang))).normalized(),
                grip_curl=1.0,
            )

    elif arch == "front_raise":
        arm_obj.location = Vector((0.0, 0.01 + 0.006 * hs * ecc_dir, (-0.015 - 0.005 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0 + 1.2 * ecc_dir, 2.0 + 1.2 * ecc_dir, 2.0, 2.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        ang = math.radians(20.0 + 72.0 * u)
        reach = full_arm * 0.985
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, -math.sin(ang), -math.cos(ang))))
            hx = s * (sh_x_rest + 0.088 * hs)
            hy = sh.y - reach * math.sin(ang)
            hz = sh.z - reach * math.cos(ang)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.994)
            pole = Vector((s * 0.28, 0.35, -0.89)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "dumbbell_pullover":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), (0.440 + 0.121 * hs) - ch_pt.z))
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
        # u=0: dumbbell held above chest; u=1: arced smoothly back overhead cleanly clearing crown of head!
        arc_ang = math.radians(-10.0 + 73.0 * u)
        reach = full_arm * 0.985
        hy = sh_pt.y + reach * math.sin(arc_ang)
        hz = sh_pt.z + 0.065 * hs + reach * math.cos(arc_ang)
        # Cup BOTH open flat palms wide (X=+-0.104m) with bar_axis_world locking fingers parallel to sagittal plane (0mm shaft/plate clip, <=11mm gap!)
        single_db_axis = Vector((0.0, math.sin(arc_ang), math.cos(arc_ang))).normalized()
        single_db_shift = -0.0525
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * 0.1005, hy, hz)), full_arm * 1.03)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.48, -math.cos(arc_ang) * 0.75, math.sin(arc_ang) * 0.50 - 0.35)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=0.04,
                wrist_ext_deg=44.0,
            )

    # =========================================================================
    # 5. EXPANDED BIOMECHANICAL ARCHETYPES (49..96)
    # =========================================================================
    elif arch == "incline_barbell_press":
        # Eccentric-first: u=0 top lockout -> u=1 chest touch! Seated flush on 38-deg incline backrest & seat!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-40.0,
            spine_lo_pitch=-52.0,
            spine_hi_pitch=-52.0,
            chest_pitch=-52.0,
            neck_pitch=-40.0,
            head_pitch=-30.0,
        )
        poser.sync_deps()
        _seat_on_incline_backrest(arm_obj, poser, ch_offset=0.1255 * hs, pelv_y_target=-0.02, seat_z_target=0.464 + 0.122 * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.315 * hs, -0.43 * hs, ank_z)),
                Vector((s * 0.48, -0.35, 0.85)).normalized(),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.25, 0.97)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.25, 0.97)))
        hy = sh_l.y - 0.180 * hs + 0.040 * hs * u
        hz = sh_l.z + 0.145 * hs + (full_arm * 0.992 - 0.145 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.165 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.72, -0.18, -0.66)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "decline_bench_press":
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-108.0,
            spine_lo_pitch=-107.0,
            spine_hi_pitch=-108.0,
            chest_pitch=-108.0,
            neck_pitch=-104.0,
            head_pitch=-100.0,
        )
        poser.sync_deps()
        rad_d = math.radians(18.0)
        n_dec = Vector((0.0, math.sin(rad_d), math.cos(rad_d))).normalized()
        p_dec = Vector((0.0, 0.11, 0.40)) + n_dec * 0.033
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.16 - ch_pt.y, 0.56 - ch_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        err_d = (0.125 * hs) - (ch_pt - p_dec).dot(n_dec)
        arm_obj.location += n_dec * err_d
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.635, 0.255)),
                Vector((s * 0.14, -0.55, 0.85)).normalized(),
                foot_dir_world=Vector((0.0, -0.45, -0.89)).normalized(),
                toe_dir_world=Vector((0.0, -0.45, -0.89)).normalized(),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        hy = sh_l.y - 0.085 * hs
        _dx_dbp = 0.145 * hs
        _lock_dz = math.sqrt(max(0.04, (full_arm * 0.988) ** 2 - _dx_dbp * _dx_dbp - (0.085 * hs) ** 2))
        hz = sh_l.z + 0.215 * hs + (_lock_dz - 0.215 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.145 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.74, -0.32, -0.58)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "cable_crossover":
        arm_obj.location = Vector((0.0, -0.18 * hs, (-0.042 - 0.006 * u_mid) * hs))
        poser.set_torso_chain(0.0, 14.0, 18.0, 20.0 + 1.5 * ecc_dir, 20.0 + 1.5 * ecc_dir, 10.0, 2.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=-0.16 * hs, ankle_z=ank_z, toe_out_deg=8.0, stagger_y=0.20 * hs)
        poser.sync_deps()
        reach = full_arm * 0.962
        ang = math.radians(74.0 * (1.0 - u) - 14.0 * u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(ang), -math.cos(ang), -0.15)), protract_deg=-6.0 * (1.0 - u) + 8.0 * u)
            hx = s * (abs(sh.x) + reach * math.sin(ang))
            hy = sh.y - reach * math.cos(ang) * 0.94
            hz = sh.z - 0.06 * hs - 0.18 * hs * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.975)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.72, 0.45, -0.52)).normalized(),
                palm_dir_world=Vector((-s * (0.55 + 0.35 * u), -0.70 * (1.0 - u) - 0.15 * u, -0.40)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=0.0,
                protract_deg=-6.0 * (1.0 - u) + 8.0 * u,
            )

    elif arch == "pec_deck_fly":
        poser.set_torso_chain(0.0, -4.0, -4.0, -4.0 * (1.0 - u), -6.0 * (1.0 - u) + 1.0 * u, 0.0, -1.5)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.06 - pelv_pt.y, (0.450 + 0.124 * hs + 0.260 * (1.0 - hs)) - pelv_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.50)
        arm_obj.location.y += (0.186 - 0.120 * hs) - ch_pt.y
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.19 * hs, -0.35 * hs, ank_z)),
                Vector((s * 0.18, -0.84, 0.52)),
                foot_dir_world=Vector((s * 0.10, -0.99, 0.0)),
            )
        poser.sync_deps()
        ang = math.radians(78.0 * (1.0 - u) - 14.0 * u)
        reach = full_arm * 0.958
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(ang), -math.cos(ang), 0.0)), protract_deg=-7.0 * (1.0 - u) + 8.0 * u)
            hx = s * (abs(sh.x) + reach * math.sin(ang))
            hy = sh.y - reach * math.cos(ang)
            hz = sh.z - 0.025 * hs
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.972)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.85, 0.42, -0.24)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                protract_deg=-7.0 * (1.0 - u) + 8.0 * u,
            )

    elif arch == "cable_chest_press":
        arm_obj.location = Vector((0.0, -0.22 * hs + 0.015 * hs * u, (-0.075 - 0.006 * u_mid) * hs))
        poser.set_torso_chain(0.0, 16.0 + 4.0 * u, 18.0 + 4.0 * u, 18.0 + 4.0 * u, 18.0 + 3.0 * u, 8.0, 2.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=-0.20 * hs, ankle_z=ank_z, toe_out_deg=8.0, stagger_y=0.28 * hs)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -1.0, 0.0)), protract_deg=-6.0 * (1.0 - u) + 8.0 * u)
        _post_clav_sh(poser, "R", Vector((0.0, -1.0, 0.0)), protract_deg=-6.0 * (1.0 - u) + 8.0 * u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.165 * hs - 0.180 * hs * u)
            hy = sh_l.y - (0.180 * hs + (full_arm * 0.988 - 0.180 * hs) * u)
            hz = sh_l.z - 0.055 * hs - 0.020 * hs * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.78, 0.50, -0.38)).normalized(),
                palm_dir_world=Vector((-s * 0.28, -0.94, -0.18)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=18.0,
                protract_deg=-6.0 * (1.0 - u) + 8.0 * u,
            )

    elif arch == "floor_press":
        poser.set_torso_chain(0.0, -90.0, -88.0, -89.0, -90.0, -90.0, -90.0)
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.12 - ch_pt.y, (0.018 + 0.133 * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.19 * hs, -0.84 * hs, 0.018 + ank_z)),
                Vector((s * 0.18, -0.25, 0.95)),
                foot_dir_world=Vector((s * 0.10, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        _lock_fp = math.sqrt(max(0.04, (full_arm * 0.988) ** 2 - (0.155 * hs) ** 2))
        hz = sh_l.z + 0.217 * hs + (_lock_fp - 0.217 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.155 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, sh_l.y - 0.04 * hs, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.70, -0.25, -0.67)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "straight_arm_pulldown":
        poser.set_torso_chain(-90.0, 22.0, 26.0, 28.0 + 1.5 * ecc_dir, 28.0 + 1.5 * ecc_dir, 14.0, 2.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.28 * hs, -pelv_pt.y, (-0.028 - 0.005 * u_mid) * hs))
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.0, ankle_z=ank_z, toe_out_deg=7.0, yaw_deg=-90.0, body_offset_x=0.28 * hs)
        poser.sync_deps()
        ang = math.radians(122.0 * (1.0 - u) + 16.0 * u)  # 122 deg = high overhead, 16 deg = thighs
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(
                side,
                Vector((-math.sin(ang) * 0.55 * hs, -s * (sh_x_rest + 0.045 * hs), -math.cos(ang) * 0.55 * hs)),
                shrug_boost_deg=3.0 * (1.0 - u) - 5.0 * u,
                protract_deg=4.0 * (1.0 - u) - 6.0 * u,
            )
        poser.sync_deps()
        sh_mid = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        reach = 0.550 * hs
        hx = sh_mid.x - reach * math.sin(ang)
        hz = sh_mid.z - reach * math.cos(ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * (sh_x_rest + 0.045 * hs)
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((0.35, -s * 0.25, -0.90)).normalized(),
                bar_axis_world=Vector((0.0, -s, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=3.0 * (1.0 - u) - 5.0 * u,
                protract_deg=4.0 * (1.0 - u) - 6.0 * u,
            )

    elif arch == "chest_supported_row":
        # Lying PRONE chest-down FLUSH ON TOP of 38-deg incline backrest (chest<=8mm, pelvis<=12mm!), neutral thumbs-forward grip, clean elbow pullback (no scapula lump), straight bottom hang!
        poser.set_torso_chain(180.0, 52.0, 52.0, 52.0, 52.0 - 2.0 * u, 30.0, 14.0)
        poser.sync_deps()
        _seat_on_incline_backrest(arm_obj, poser, ch_offset=0.141 * hs + 0.065 * (1.0 - hs), pelv_y_target=0.06, seat_z_target=0.430 + 0.042 * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sx = -s
            poser.solve_leg_ik(
                side,
                Vector((sx * 0.44 * hs, -0.22 * hs, ank_z + 0.010)),
                Vector((sx * 0.88, 0.40, -0.25)).normalized(),
                foot_dir_world=Vector((sx * 0.14, 0.99, 0.0)).normalized(),
                toe_dir_world=Vector((sx * 0.14, 0.99, 0.0)).normalized(),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)), shrug_boost_deg=2.0 * (1.0 - u) - 2.0 * u, protract_deg=4.0 * (1.0 - u) - 2.0 * u)
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)), shrug_boost_deg=2.0 * (1.0 - u) - 2.0 * u, protract_deg=4.0 * (1.0 - u) - 2.0 * u)
        hy = sh_l.y + 0.02 * hs - 0.10 * hs * u
        bot_z = max(0.16, sh_l.z - full_arm * 0.992)
        hz = bot_z + 0.28 * hs * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            sx = -s
            hx = sx * (sh_x_rest + 0.145 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((sx * 0.68, -0.72, -0.10)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),
                grip_curl=1.0,
                shrug_boost_deg=2.0 * (1.0 - u) - 2.0 * u,
                protract_deg=4.0 * (1.0 - u) - 2.0 * u,
            )

    elif arch == "back_extension":
        # 45-degree Roman chair hyperextension: anterior thighs flush on pads + ankles flush under rear rollers on BOTH M & F!
        pelv_p = 92.0 * (1.0 - u) + 45.0 * u
        pitch = 112.0 * (1.0 - u) + 45.0 * u
        poser.set_torso_chain(0.0, pelv_p, pitch * 0.96, pitch, pitch, pitch * 0.85, pitch * 0.72)
        poser.sync_deps()
        hip_mid = 0.5 * (poser.bone_world_pt("thigh.L", 0.0) + poser.bone_world_pt("thigh.R", 0.0))
        arm_obj.location = Vector((0.0, (-0.075 + 0.08 * (1.0 - hs)) - hip_mid.y, (0.891 - 0.330 * (1.0 - hs)) - hip_mid.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.140 * hs, 0.42, 0.21)),
                Vector((s * 0.08, -0.70, -0.71)),
                foot_dir_world=Vector((0.0, -0.68, -0.73)).normalized(),
                toe_dir_world=Vector((0.0, -0.68, -0.73)).normalized(),
            )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = ch_b.col[2].normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            hand_t = ch_pt + ch_fwd * ((0.13 if side == "L" else 0.165) * hs) + Vector((-s * 0.07 * hs, 0.0, 0.0))
            poser.solve_arm_ik(
                side,
                hand_t,
                Vector((s * 0.72, -0.45, -0.52)).normalized(),
                bar_axis_world=(ch_b.col[1] * 0.72 - ch_b.col[0] * (s * 0.68)).normalized(),
                grip_curl=0.35,
            )

    elif arch == "upright_row":
        arm_obj.location = Vector((0.0, 0.008 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0 + 1.0 * ecc_dir, 2.0, 1.5, 1.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.32, -0.95)), shrug_boost_deg=6.0 * u)
        _post_clav_sh(poser, "R", Vector((0.0, -0.32, -0.95)), shrug_boost_deg=6.0 * u)
        hy = sh_l.y - 0.185 * hs - 0.025 * hs * u
        _ur_dz = math.sqrt(max(0.04, (full_arm * 1.015) ** 2 - (0.185 * hs) ** 2))
        hz = (sh_l.z - _ur_dz) + (0.445 * hs) * u
        explicit_bar_pos = Vector((0.0, hy + 0.012, hz - 0.016 * hs * u))
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (0.215 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 1.022)
            pole = Vector((s * 0.78, -0.45 * u, -0.35 + 0.75 * u)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=-38.0 * u,
                wrist_ulnar_deg=0.0,
                shrug_boost_deg=6.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "seated_dumbbell_press":
        poser.set_torso_chain(0.0, -5.0, -6.0, -7.0, -7.0, -2.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.02 - pelv_pt.y, (0.440 + 0.102 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.21 * hs, -0.40 * hs, ank_z)),
                Vector((s * 0.20, -0.92, 0.34)),
                foot_dir_world=Vector((s * 0.12, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.168 * hs - 0.115 * hs * u)
            hy = sh_l.y - 0.075 * hs + 0.04 * hs * u
            hz = sh_l.z + 0.145 * hs + (full_arm * 0.988 - 0.145 * hs) * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            pole = Vector((s * 0.80, -0.35 + 0.55 * u, -0.46)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=Vector((s * 0.94, -0.34, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "landmine_press":
        # Contralateral split-stance diagonal arc press extending to full ~16 deg lockout!
        arm_obj.location = Vector((0.0, 0.04 * hs, (-0.055 - 0.005 * u_mid) * hs))
        poser.set_torso_chain(0.0, 10.0, 11.0, 10.0, 8.0, 2.0, -1.5, spine_twist_deg=-6.0 + 12.0 * u)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0, stagger_y=-0.24 * hs)
        poser.sync_deps()
        press_dir = Vector((-0.04, -0.64, 0.77)).normalized()
        sh_l = _post_clav_sh(poser, "L", press_dir, shrug_boost_deg=10.0 * u)
        hand_l_start = sh_l + Vector((0.075 * hs, -0.210 * hs, 0.040 * hs))
        hand_l_end = sh_l + press_dir * (full_arm * 0.988)
        hand_l = hand_l_start.lerp(hand_l_end, u)
        poser.solve_arm_ik(
            "L",
            hand_l,
            Vector((0.55, 0.72, -0.42)).normalized(),
            bar_axis_world=Vector((0.85, -0.45, -0.25)).normalized(),
            wrist_ext_deg=14.0,
            grip_curl=1.0,
            shrug_boost_deg=10.0 * u,
        )
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((sh_r.x - 0.09 * hs, sh_r.y - 0.06 * hs, sh_r.z - 0.48 * hs)),
            Vector((-0.45, 0.85, -0.25)).normalized(),
            palm_dir_world=Vector((0.88, 0.45, 0.0)).normalized(),
            grip_curl=0.35,
        )
        prop_ctx["landmine_hand"] = poser.hand_grip_transform("L", palm_offset=0.026)[0]

    elif arch == "external_rotation":
        # Standing sideways to mid-height cable tower (at -X), elbow pinned at 90 deg rotating forearm outward!
        arm_obj.location = Vector((0.0, 0.005 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 1.5, 1.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        el_l = Vector((sh_l.x + 0.025 * hs, sh_l.y - 0.030 * hs, sh_l.z - 0.265 * hs))
        rot_ang = math.radians(-26.0 + 92.0 * u)  # -26 deg across front -> +66 deg externally rotated, clearing abdomen!
        f_len = 0.285 * hs
        hand_l = Vector((
            el_l.x + f_len * math.sin(rot_ang),
            el_l.y - f_len * math.cos(rot_ang),
            el_l.z + 0.015 * hs,
        ))
        poser.solve_arm_ik(
            "L",
            hand_l,
            Vector((0.05, 0.25, -0.96)).normalized(),
            palm_dir_world=Vector((-math.cos(rot_ang), -math.sin(rot_ang), 0.0)).normalized(),
            grip_curl=1.0,
            protract_deg=4.0 * (1.0 - u) - 6.0 * u,
        )
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((sh_r.x - 0.06 * hs, sh_r.y - 0.04 * hs, sh_r.z - 0.56 * hs)),
            Vector((-0.38, 0.90, -0.18)).normalized(),
            palm_dir_world=Vector((0.88, 0.45, 0.0)).normalized(),
            grip_curl=0.30,
        )
        prop_ctx["single_cable_hand"] = "L"

    elif arch == "neck_resistance":
        # Seated upright flush on front end of flat bench (Z=0.440)
        n_pitch = -24.0 + 52.0 * u
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, n_pitch * 0.72, n_pitch)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, -0.36 - pelv_pt.y, (0.440 + 0.096 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.19 * hs, -0.76 * hs, ank_z)),
                Vector((s * 0.18, -0.92, 0.32)),
                foot_dir_world=Vector((s * 0.10, -0.99, 0.0)),
            )
        poser.sync_deps()
        hd_pt = poser.bone_world_pt("head", 0.52)
        hd_b = poser.bone_world_basis("head")
        for side, s in (("L", 1.0), ("R", -1.0)):
            hand_t = hd_pt + hd_b.col[2] * (0.095 * hs) + hd_b.col[1] * (0.035 * hs) + hd_b.col[0] * (s * 0.055 * hs)
            poser.solve_arm_ik(
                side,
                hand_t,
                Vector((s * 0.65, -0.35, -0.68)).normalized(),
                palm_dir_world=(-hd_b.col[2]).normalized(),
                grip_curl=0.20,
            )

    elif arch == "hammer_curl":
        arm_obj.location = Vector((0.0, 0.008 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0 + 1.0 * ecc_dir, 2.0 + 1.0 * ecc_dir, 1.5, 1.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.118 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=6.0)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.12, -0.99)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.12, -0.99)))
        theta = math.radians(10.0 + 120.0 * u)
        el_y = sh_l.y - 0.062 * hs - 0.012 * hs * u
        el_z = sh_l.z - 0.270 * hs
        f_len = (full_arm * 0.990 - 0.270 * hs) * (1.0 - u) + (0.285 * hs) * u
        hy = el_y - f_len * math.sin(theta)
        hz = el_z - f_len * math.cos(theta)
        hx_bot = max(0.285, sh_x_rest + 0.088 * hs)
        hx_top = sh_x_rest + 0.032 * hs
        tuck_w = (1.0 - u) ** 1.45
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (hx_bot * tuck_w + hx_top * (1.0 - tuck_w))
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            bar_ax = Vector((0.0, math.cos(theta), -math.sin(theta))).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.03, 0.34 * (1.0 - u) + 0.14 * u, -0.94)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                bar_axis_world=bar_ax,
                grip_curl=1.0,
            )

    elif arch == "preacher_curl":
        # Seated FLUSH on preacher bench seat (Z=0.440) with triceps & elbows resting cleanly ON 44-deg angled pad across full curl on BOTH M & F!
        lean = 18.0 + 2.0 * (1.0 - hs)
        poser.set_torso_chain(0.0, lean - 2.0, lean, lean + 2.0, lean + 2.0, 10.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.06 - pelv_pt.y, (0.440 + 0.093 * hs) - pelv_pt.z))
        poser.sync_deps()
        # Pad plane: 44-deg center=(0,-0.37,0.69), thickness 0.068
        ang_rad = math.radians(44.0)
        pad_up = Vector((0.0, -math.sin(ang_rad), math.cos(ang_rad))).normalized()
        pad_down = Vector((0.0, -math.cos(ang_rad), -math.sin(ang_rad))).normalized()
        p_pad = Vector((0.0, -0.37, 0.69)) + 0.034 * pad_up
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        dy_pad = ((0.058 * hs) - (sh_l - p_pad).dot(pad_up)) / pad_up.y
        arm_obj.location.y += max(-0.22, min(0.22, dy_pad))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.21 * hs, -0.26 * hs, ank_z)),
                Vector((s * 0.22, -0.92, 0.30)),
                foot_dir_world=Vector((s * 0.12, -0.99, 0.0)),
            )
        poser.sync_deps()
        # Use solve_arm_fk with fixed pad-parallel upper_dir so clavicle & elbow never drift across curl sweep!
        sweep = math.radians(-28.0 + 106.0 * u)
        fore_dir = Vector((0.0, -math.cos(sweep), math.sin(sweep))).normalized()
        palm_dir = Vector((0.0, math.sin(sweep), math.cos(sweep))).normalized()
        elbow_back = (-pad_up).normalized()
        for side in ("L", "R"):
            poser.solve_arm_fk(
                side,
                upper_dir=pad_down,
                fore_dir=fore_dir,
                elbow_back_hint=elbow_back,
                palm_dir_world=palm_dir,
                grip_curl=1.0,
                wrist_ext_deg=6.0,
            )

    elif arch == "cable_bicep_curl":
        # Facing low cable pulley (tower at -X, yaw=-90) performing strict standing cable curls
        poser.set_torso_chain(-90.0, 2.0 + 1.2 * ecc_dir, 2.0 + 1.2 * ecc_dir, 1.5, 1.0 - 1.5 * u, 0.0, -1.5)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.008 * hs * ecc_dir, -pelv_pt.y, (-0.016 - 0.004 * u_mid) * hs))
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.0, ankle_z=ank_z, toe_out_deg=7.0, yaw_deg=-90.0)
        poser.sync_deps()
        _sh_l_cc = _post_clav_sh(poser, "L", Vector((-0.25, 0.0, -0.97)))
        _sh_r_cc = _post_clav_sh(poser, "R", Vector((-0.25, 0.0, -0.97)))
        sh_mid = 0.5 * (_sh_l_cc + _sh_r_cc)
        theta = math.radians(14.0 + 110.0 * u)
        el_x = sh_mid.x - 0.045 * hs
        el_z = sh_mid.z - full_arm * 0.502
        f_len = full_arm * 0.492
        hx = el_x - f_len * math.sin(theta)
        hz = el_z - f_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hy = -s * (sh_x_rest + 0.065 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((0.32 * (1.0 - u) + 0.16 * u, -s * 0.04, -0.94)).normalized(),
                bar_axis_world=Vector((0.0, s, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "wrist_curl":
        poser.set_torso_chain(0.0, 28.0, 36.0, 38.0, 38.0, 18.0, 6.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, -0.34 - pelv_pt.y, (0.440 + 0.096 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.74 * hs, ank_z)),
                Vector((s * 0.15, -0.94, 0.30)),
                foot_dir_world=Vector((s * 0.06, -0.99, 0.0)),
            )
        poser.sync_deps()
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = _clamp_arm_target(sh, Vector((s * 0.165 * hs, kn_l.y - 0.078 * hs, kn_l.z + 0.092 * hs)), full_arm * 1.02)
            poser.solve_arm_ik(
                side,
                hand_t,
                Vector((s * 0.20, 0.35, -0.91)).normalized(),
                bar_axis_world=Vector((-s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=46.0 - 94.0 * u,
            )

    elif arch == "leg_press":
        poser.set_torso_chain(0.0, -40.0, -44.0, -45.0, -45.0, -32.0, -22.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.17 - pelv_pt.y, (0.378 + 0.104 * hs - 0.095 * (1.0 - hs)) - pelv_pt.z))
        poser.sync_deps()
        travel = 0.24 * hs * u
        ank_y = -0.22 * hs - travel * 0.707
        ank_z_lp = 0.99 * hs + travel * 0.707
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.175 * hs, ank_y, ank_z_lp)),
                Vector((s * 0.18, 0.35, 0.92)),
                foot_dir_world=Vector((s * 0.06, 0.48, 0.88)).normalized(),
                toe_dir_world=Vector((s * 0.06, 0.48, 0.88)).normalized(),
                foot_up_world=Vector((0.0, 0.88, -0.48)).normalized(),
                preserve_foot_pitch=True,
            )
            poser.solve_arm_ik(
                side,
                Vector((s * 0.32, 0.22, 0.435)),
                Vector((s * 0.78, 0.42, -0.46)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=-14.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )
        poser.sync_deps()
        fl = poser.bone_world_pt("foot.L", 0.55)
        fr = poser.bone_world_pt("foot.R", 0.55)
        prop_ctx["leg_press_foot_mid"] = (fl + fr) * 0.5
        prop_ctx["leg_press_offset"] = 0.068 * hs

    elif arch == "leg_extension":
        poser.set_torso_chain(0.0, -8.0, -10.0, -12.0, -12.0, -4.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.05 - pelv_pt.y, (0.515 + 0.102 * hs) - pelv_pt.z))
        poser.sync_deps()
        ext_ang = math.radians(-4.0 + 92.0 * u)
        shin_l = 0.390 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hip_pt = poser.bone_world_pt(f"thigh.{side}", 0.0)
            knee_pt = Vector((s * 0.145 * hs, hip_pt.y - 0.360 * hs, hip_pt.z + 0.012 * hs))
            ank_pt = Vector((
                s * 0.145 * hs,
                knee_pt.y - shin_l * math.sin(ext_ang),
                knee_pt.z - shin_l * math.cos(ext_ang),
            ))
            f_dir = Vector((0.0, -math.cos(ext_ang), math.sin(ext_ang))).normalized()
            poser.solve_leg_ik(side, ank_pt, Vector((s * 0.08, -0.45, 0.88)), foot_dir_world=f_dir, toe_dir_world=f_dir, preserve_foot_pitch=True)
            poser.solve_arm_ik(
                side,
                Vector((s * 0.28, 0.02, 0.62)),
                Vector((s * 0.58, 0.55, -0.60)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )
        poser.sync_deps()
        al = poser.bone_world_pt("foot.L", 0.0)
        ar = poser.bone_world_pt("foot.R", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        kn_r = poser.bone_world_pt("shin.R", 0.0)
        kn_mid = (kn_l + kn_r) * 0.5
        ank_mid = (al + ar) * 0.5
        shin_dir = (ank_mid - kn_mid).normalized()
        n_front = Vector((0.0, shin_dir.z, -shin_dir.y)).normalized()
        prop_ctx["roller_pivot"] = Vector((0.30, -0.30, 0.54))
        prop_ctx["roller_pt"] = kn_mid.lerp(ank_mid, 0.74) + n_front * 0.068

    elif arch == "lying_leg_curl":
        poser.set_torso_chain(0.0, 90.0, 90.0, 90.0, 90.0, 66.0, 50.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.02 - pelv_pt.y, (0.505 + 0.151 * hs) - pelv_pt.z))
        poser.sync_deps()
        curl_ang = math.radians(-2.0 + 114.0 * u)
        shin_l = 0.390 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hip_pt = poser.bone_world_pt(f"thigh.{side}", 0.0)
            knee_pt = Vector((s * 0.14 * hs, hip_pt.y + 0.365 * hs, hip_pt.z + 0.068 * hs))
            ank_pt = Vector((
                s * 0.14 * hs,
                knee_pt.y + shin_l * math.cos(curl_ang),
                knee_pt.z + shin_l * math.sin(curl_ang),
            ))
            f_dir = Vector((0.0, math.sin(curl_ang), -math.cos(curl_ang))).normalized()
            poser.solve_leg_ik(side, ank_pt, Vector((s * 0.05, 0.15, -0.98)), foot_dir_world=f_dir, toe_dir_world=f_dir, preserve_foot_pitch=True)
            poser.solve_arm_ik(
                side,
                Vector((s * 0.25, -0.74, 0.42)),
                Vector((s * 0.70, -0.25, -0.66)).normalized(),
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )
        poser.sync_deps()
        al = poser.bone_world_pt("foot.L", 0.0)
        ar = poser.bone_world_pt("foot.R", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        kn_r = poser.bone_world_pt("shin.R", 0.0)
        kn_mid = (kn_l + kn_r) * 0.5
        ank_mid = (al + ar) * 0.5
        shin_dir = (ank_mid - kn_mid).normalized()
        n_post = Vector((0.0, -shin_dir.z, shin_dir.y)).normalized()
        prop_ctx["roller_pivot"] = Vector((0.30, 0.44, 0.50))
        prop_ctx["roller_pt"] = kn_mid.lerp(ank_mid, 0.72) + n_post * (0.046 + 0.068 * hs)

    elif arch == "seated_leg_curl":
        poser.set_torso_chain(0.0, -8.0, -10.0, -12.0, -12.0, -4.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, -0.02 - pelv_pt.y, (0.515 + 0.102 * hs) - pelv_pt.z))
        poser.sync_deps()
        ext_ang = math.radians(84.0 * (1.0 - u) - 18.0 * u)
        shin_l = 0.390 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hip_pt = poser.bone_world_pt(f"thigh.{side}", 0.0)
            knee_pt = Vector((s * 0.138 * hs, hip_pt.y - 0.360 * hs, hip_pt.z - 0.025 * hs))
            ank_pt = Vector((
                s * 0.145 * hs,
                knee_pt.y - shin_l * math.sin(ext_ang),
                knee_pt.z - shin_l * math.cos(ext_ang),
            ))
            f_dir = Vector((0.0, -math.cos(ext_ang), math.sin(ext_ang))).normalized()
            poser.solve_leg_ik(side, ank_pt, Vector((s * 0.08, -0.45, 0.88)), foot_dir_world=f_dir, toe_dir_world=f_dir, preserve_foot_pitch=True)
            poser.solve_arm_ik(
                side,
                Vector((s * 0.28, 0.02, 0.62)),
                Vector((s * 0.58, 0.55, -0.60)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )
        poser.sync_deps()
        al = poser.bone_world_pt("foot.L", 0.0)
        ar = poser.bone_world_pt("foot.R", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        kn_r = poser.bone_world_pt("shin.R", 0.0)
        kn_mid = (kn_l + kn_r) * 0.5
        ank_mid = (al + ar) * 0.5
        shin_dir = (ank_mid - kn_mid).normalized()
        n_back = Vector((0.0, -shin_dir.z, shin_dir.y)).normalized()
        prop_ctx["roller_pivot"] = Vector((0.30, -0.30, 0.54))
        prop_ctx["roller_pt"] = kn_mid.lerp(ank_mid, 0.74) + n_back * (0.046 + 0.068 * hs)

    elif arch == "front_squat":
        arm_obj.location = Vector((0.0, 0.16 * hs * u, -0.41 * hs * u))
        poser.set_torso_chain(0.0, 8.0 * u, 11.0 * u, 12.0 * u, 12.0 * u, 4.0 * u, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = sh_l.y - 0.138 * hs
        bar_z = sh_l.z + 0.074 * hs
        explicit_bar_pos = Vector((0.0, bar_y, bar_z))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.025 * hs), bar_y, bar_z)),
                Vector((s * 0.12, -0.98, 0.12)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=0.38,
                wrist_ext_deg=52.0,
                pin_grip=True,
                grip_palm_offset=0.020,
            )

    elif arch == "good_morning":
        hinge = 4.0 + 66.0 * u
        arm_obj.location = Vector((0.0, 0.24 * hs * u, -0.05 * hs * u))
        poser.set_torso_chain(0.0, hinge * 0.94, hinge, hinge, hinge, hinge * 0.80, hinge * 0.65)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        ch_b = poser.bone_world_basis("chest")
        ch_back = (-ch_b.col[2]).normalized()
        ch_up = ch_b.col[1].normalized()
        bar_pos = Vector((0.0, sh_l.y, sh_l.z)) + ch_back * ((0.1045 - 0.050 * (1.0 - hs)) * hs) + ch_up * (0.053 * hs)
        explicit_bar_pos = bar_pos
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                bar_pos + Vector((s * (sh_x_rest + 0.19 * hs), 0.0, 0.0)),
                (-ch_up * 0.72 + ch_back * 0.55 + Vector((s * 0.42, 0.0, 0.0))).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "glute_kickback":
        poser.set_torso_chain(0.0, 82.0, 79.0, 76.0, 74.0, 54.0, 44.0)
        poser.sync_deps()
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        knee_r_z = 0.068
        hip_r = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, 0.16 - hip_r.y, (knee_r_z + L_thigh * 0.990) - hip_r.z))
        poser.sync_deps()
        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, 0.08, -0.996)).normalized(),
            shin_dir=Vector((0.0, 0.998, 0.02)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.992, -0.06)).normalized(),
            toe_dir=Vector((0.0, 1.0, 0.04)).normalized(),
            foot_up=Vector((0.0, -0.06, -0.998)),
        )
        kick_th = Vector((0.04, -0.24 + 1.22 * u, -0.88 + 1.04 * u)).normalized()
        kick_sh = Vector((0.04, 0.96, 0.16 + 0.34 * u)).normalized()
        kick_ft = Vector((0.0, 0.35 * (1.0 - u) + 0.55 * u, -0.94 * (1.0 - u) - 0.83 * u)).normalized()
        poser.solve_leg_fk("L", kick_th, kick_sh, Vector((0.0, -0.60, -0.80)), kick_ft)
        poser.sync_deps()
        z_min = _body_min_z(body)
        if z_min < 0.018:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.015), -0.34 * hs - 0.95 * (1.0 - hs), 0.032)),
                Vector((s * 0.25, 0.94, 0.22)).normalized(),
                fingers_y=-1.0,
            )

    elif arch == "seated_calf_raise":
        poser.set_torso_chain(0.0, 4.0, 4.0, 4.0, 4.0, 0.0, -1.5)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.14 - pelv_pt.y, (0.440 + 0.096 * hs) - pelv_pt.z))
        poser.sync_deps()
        _fb = arm_obj.data.bones["foot.L"]
        foot_len = (_fb.tail_local - _fb.head_local).length
        ball_y = -0.362
        ball_z = 0.145 * (1.0 - u) + 0.134 * u
        foot_ang = math.radians(-10.0 + 54.0 * u)
        ank_y = ball_y + foot_len * math.cos(foot_ang)
        ank_z_sc = ball_z + foot_len * math.sin(foot_ang)
        for side, s in (("L", 1.0), ("R", -1.0)):
            ank_pt = Vector((s * 0.155 * hs, ank_y, ank_z_sc))
            ball_pt = Vector((s * 0.155 * hs, ball_y, ball_z))
            f_dir = (ball_pt - ank_pt).normalized()
            poser.solve_leg_ik(
                side,
                ank_pt,
                Vector((s * 0.10, -0.96, 0.26)),
                foot_dir_world=f_dir,
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                foot_up_world=Vector((0.0, 0.0, 1.0)),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        hp_l = poser.bone_world_pt("thigh.L", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        th_d = (kn_l - hp_l).normalized()
        th_up = Vector((0.0, th_d.z, -th_d.y)).normalized()
        if th_up.z < 0.0:
            th_up = -th_up
        bar_mid_yz = hp_l.lerp(kn_l, 0.78) + th_up * (0.122 * hs)
        bar_pt = Vector((0.0, bar_mid_yz.y, bar_mid_yz.z))
        explicit_bar_pos = bar_pt
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                bar_pt + Vector((s * 0.24 * hs, 0.0, 0.0)),
                Vector((s * 0.55, 0.78, -0.30)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "hip_abduction_adduction":
        poser.set_torso_chain(0.0, -8.0, -10.0, -10.0, -10.0, -3.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.18 - pelv_pt.y, (0.464 + 0.101 * hs) - pelv_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.50)
        arm_obj.location.y += (0.366 - 0.118 * hs) - ch_pt.y
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ank_w = Vector((s * (0.14 + 0.20 * u) * hs, -0.36 * hs, 0.26))
            k_pole = Vector((s * (0.18 + 0.85 * u), -0.92, 0.32)).normalized()
            poser.solve_leg_ik(side, ank_w, k_pole, foot_dir_world=Vector((s * (0.1 + 0.4 * u), -0.95, 0.0)))
            poser.solve_arm_ik(
                side,
                Vector((s * 0.265, 0.12, 0.50)),
                Vector((s * 0.56, 0.58, -0.58)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )
        poser.sync_deps()
        prop_ctx["hip_pads_pts"] = (
            poser.bone_world_pt("thigh.L", 0.0),
            poser.bone_world_pt("thigh.R", 0.0),
            poser.bone_world_pt("shin.L", 0.0),
            poser.bone_world_pt("shin.R", 0.0),
            poser.bone_world_pt("foot.L", 0.0),
            poser.bone_world_pt("foot.R", 0.0),
            poser.bone_world_pt("toes.L", 0.5),
            poser.bone_world_pt("toes.R", 0.5),
            ank_z + 0.016,
        )

    elif arch == "step_up":
        box_h = 0.46
        arm_obj.location = Vector((0.0, (0.13 * (1.0 - u) - 0.25 * u) * hs, -0.04 * hs * (1.0 - u) + (box_h + 0.008) * u))
        poser.set_torso_chain(0.0, 14.0 * (1.0 - u) + 3.0 * u, 16.0 * (1.0 - u) + 3.0 * u, 16.0 * (1.0 - u) + 3.0 * u, 14.0 * (1.0 - u) + 2.0 * u, 4.0, 0.0)
        poser.sync_deps()
        poser.solve_leg_ik(
            "L",
            Vector((0.145 * hs, -0.24, box_h + ank_z + 0.012)),
            Vector((0.12, -1.0, 0.15)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        y_prog = u ** 1.70
        z_lift = box_h * (u ** 0.62) + 0.155 * math.sin(math.pi * u)
        r_ank = Vector((-0.145 * hs, (0.34 * (1.0 - y_prog) - 0.24 * y_prog) * hs, ank_z + 0.012 * u + z_lift))
        poser.solve_leg_ik(
            "R",
            r_ank,
            Vector((-0.12, -1.0, 0.14 + 0.25 * u)),
            foot_dir_world=Vector((0.0, -0.74, -0.67 * (math.sin(math.pi * u) ** 0.45))).normalized(),
            preserve_foot_pitch=True,
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.145 * hs), sh.y + 0.02, sh.z - full_arm * 0.988)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.24, 0.95, -0.20)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "olympic_clean":
        # Continuous cyclic Barbell Power Clean: straight-arm floor setup -> pull -> front-rack catch -> stand -> smooth floor lower!
        p = float(rep_t)
        grip_dx = 0.075 * hs
        if p < 0.22:
            k = 0.75 * (p / 0.22) + 0.25 * _ease(p / 0.22)
            hinge = 66.0 * (1.0 - k) + 8.0 * k
            heel_rise = 0.032 * hs * max(0.0, (k - 0.65) / 0.35)
            arm_obj.location = Vector((0.0, 0.20 * hs * (1.0 - k), -0.340 * hs * (1.0 - k) + heel_rise))
            poser.set_torso_chain(0.0, hinge * 0.92, hinge, hinge, hinge, hinge * 0.6, hinge * 0.4)
            _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z + heel_rise, toe_out_deg=10.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)), shrug_boost_deg=14.0 * k)
            _post_clav_sh(poser, "R", Vector((0.0, -0.15, -0.98)), shrug_boost_deg=14.0 * k)
            bar_z = max(0.165, sh_l.z - full_arm * 0.992)
            bar_y = -0.235 * hs
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 0.996)
                poser.solve_arm_ik(
                    side,
                    ht,
                    Vector((s * (0.34 + 0.30 * k), 0.90 - 0.30 * k, 0.25)).normalized(),
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    shrug_boost_deg=14.0 * k,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        elif p < 0.48:
            k = (p - 0.22) / 0.26
            k_s = 0.65 * k + 0.35 * _ease(k)
            arm_obj.location = Vector((0.0, 0.10 * hs * k_s, -0.20 * hs * k_s))
            poser.set_torso_chain(0.0, 8.0 + 6.0 * k_s, 8.0 + 6.0 * k_s, 8.0 + 6.0 * k_s, 8.0 + 6.0 * k_s, 4.0, 0.0)
            _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
            bar_z = (sh_l.z - full_arm * 0.992) * (1.0 - k_s) + (sh_l.z + 0.085 * hs) * k_s
            bar_y = (-0.235 * hs) * (1.0 - k) + (sh_l.y - 0.172 * hs) * k - 0.234 * hs * (math.sin(math.pi * k) ** 1.75)
            for side, s in (("L", 1.0), ("R", -1.0)):
                sk_s = math.sin(math.pi * k) ** 1.35
                pole = Vector((
                    s * (0.64 * (1.0 - k_s) + 0.14 * k_s + 0.36 * sk_s),
                    0.55 * ((1.0 - k_s) ** 2) - 0.72 * k_s,
                    0.35 * ((1.0 - k_s) ** 2) - 0.68 * k_s - 0.32 * sk_s,
                )).normalized()
                poser.solve_arm_ik(
                    side,
                    Vector((s * (sh_x_rest + grip_dx * (1.0 - k_s) + 0.035 * hs * k_s), bar_y, bar_z)),
                    pole,
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0 - 0.50 * k_s,
                    wrist_ext_deg=36.0 * k_s,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        elif p < 0.525:
            k = _ease(min(1.0, (p - 0.48) / 0.045))
            arm_obj.location = Vector((0.0, 0.10 * hs * (1.0 - k), -0.20 * hs * (1.0 - k) - 0.015 * hs * k))
            poser.set_torso_chain(0.0, 14.0 * (1.0 - k) + 2.0 * k, 14.0 * (1.0 - k) + 2.0 * k, 14.0 * (1.0 - k) + 2.0 * k, 14.0 * (1.0 - k) + 2.0 * k, 4.0 * (1.0 - k), 0.0)
            _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
            bar_y = sh_l.y - 0.172 * hs
            bar_z = sh_l.z + 0.085 * hs
            for side, s in (("L", 1.0), ("R", -1.0)):
                poser.solve_arm_ik(
                    side,
                    Vector((s * (sh_x_rest + 0.035 * hs), bar_y, bar_z)),
                    Vector((s * 0.14, -0.78, -0.60)).normalized(),
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=0.50,
                    wrist_ext_deg=36.0,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        elif p < 0.82:
            k = (p - 0.525) / 0.295
            arm_obj.location = Vector((0.0, 0.04 * hs * k, -0.015 * hs - 0.06 * hs * k))
            hinge = 2.0 + 18.0 * k
            poser.set_torso_chain(0.0, hinge, hinge, hinge, hinge, hinge * 0.5, 0.0)
            _pin_standing_feet(poser, stance_half_x=0.175 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=10.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, 0.2 * (1.0 - k) - 0.98 * k)))
            _post_clav_sh(poser, "R", Vector((0.0, -0.15, 0.2 * (1.0 - k) - 0.98 * k)))
            k_z = _ease(k)
            bar_z = (sh_l.z + 0.085 * hs) * (1.0 - k_z) + (sh_l.z - full_arm * 0.992) * k_z
            bar_y = (sh_l.y - 0.172 * hs) * (1.0 - k) + (-0.235 * hs) * k - 0.185 * hs * (math.sin(math.pi * k) ** 1.6)
            for side, s in (("L", 1.0), ("R", -1.0)):
                kr = 1.0 - k_z
                sk_r = math.sin(math.pi * kr) ** 1.4
                pole = Vector((
                    s * (0.34 * k_z + 0.14 * kr + 0.28 * sk_r),
                    0.90 * k_z - 0.78 * kr,
                    0.25 * k_z - 0.60 * kr - 0.25 * sk_r,
                )).normalized()
                poser.solve_arm_ik(
                    side,
                    Vector((s * (sh_x_rest + 0.035 * hs * kr + grip_dx * k_z), bar_y, bar_z)),
                    pole,
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=0.50 + 0.50 * k_z,
                    wrist_ext_deg=36.0 * kr,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        else:
            k = 0.75 * ((p - 0.82) / 0.18) + 0.25 * _ease((p - 0.82) / 0.18)
            hinge = 20.0 * (1.0 - k) + 66.0 * k
            arm_obj.location = Vector((0.0, (0.04 * (1.0 - k) + 0.20 * k) * hs, (-0.075 * (1.0 - k) - 0.340 * k) * hs))
            poser.set_torso_chain(0.0, hinge * 0.92, hinge, hinge, hinge, hinge * 0.6, hinge * 0.4)
            _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=10.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)))
            _post_clav_sh(poser, "R", Vector((0.0, -0.15, -0.98)))
            bar_z = max(0.165, sh_l.z - full_arm * 0.992)
            bar_y = -0.235 * hs
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 0.996)
                poser.solve_arm_ik(
                    side,
                    ht,
                    Vector((s * 0.34, 0.90, 0.25)).normalized(),
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )

    elif arch == "olympic_snatch":
        # Continuous 4-phase Olympic Snatch: straight-arm pull -> overhead catch -> stand tall (t=0.60 straight!) -> constant-world-speed lower (<=17cm step, clears head)!
        p = float(rep_t)
        grip_dx = 0.155 * hs
        if p < 0.22:
            k = 0.35 * (p / 0.22) + 0.65 * _ease(p / 0.22)
            hinge = 66.0 * (1.0 - k) + 10.0 * k
            heel_rise = 0.030 * hs * max(0.0, (k - 0.65) / 0.35)
            arm_obj.location = Vector((0.0, 0.20 * hs * (1.0 - k), -0.300 * hs * (1.0 - k) + heel_rise))
            poser.set_torso_chain(0.0, hinge * 0.92, hinge, hinge, hinge, hinge * 0.5, 0.0)
            _pin_standing_feet(poser, stance_half_x=0.175 * hs, ankle_y=0.02, ankle_z=ank_z + heel_rise, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)), shrug_boost_deg=12.0 * k)
            _post_clav_sh(poser, "R", Vector((0.0, -0.15, -0.98)), shrug_boost_deg=12.0 * k)
            bar_z = max(0.356 * hs, sh_l.z - full_arm * 0.985)
            bar_y = -0.235 * hs
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 0.996)
                poser.solve_arm_ik(
                    side,
                    ht,
                    Vector((s * (0.48 + 0.34 * k), 0.78 - 0.43 * k, 0.20 * (1.0 - k) - 0.22 * k)).normalized(),
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    shrug_boost_deg=12.0 * k,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        elif p < 0.52:
            k = (p - 0.22) / 0.30
            hinge = 10.0 + 6.0 * k
            arm_obj.location = Vector((0.0, 0.12 * hs * k, -0.24 * hs * k))
            poser.set_torso_chain(0.0, hinge, hinge, hinge, hinge, 4.0, 0.0)
            _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.10, 2.0 * k - 1.0)), shrug_boost_deg=12.0 * (1.0 - k) + 6.0 * k)
            _post_clav_sh(poser, "R", Vector((0.0, -0.10, 2.0 * k - 1.0)), shrug_boost_deg=12.0 * (1.0 - k) + 6.0 * k)
            bar_z = (sh_l.z - full_arm * 0.985) * (1.0 - k) + (sh_l.z + full_arm * 0.996) * k
            bar_y = (-0.235 * hs) * (1.0 - k) + (sh_l.y - 0.045 * hs) * k - 0.245 * hs * math.sin(math.pi * k)
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 0.996)
                pole = Vector((s * (0.82 - 0.12 * k), 0.35 * (1.0 - k) + 0.12 * k, -0.22 - 0.03 * k)).normalized()
                poser.solve_arm_ik(
                    side,
                    ht,
                    pole,
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    shrug_boost_deg=12.0 * (1.0 - k) + 6.0 * k,
                    wrist_ext_deg=12.0 * k,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        elif p < 0.601:
            k = _ease(min(1.0, (p - 0.52) / 0.081))
            hinge = 16.0 * (1.0 - k) + 2.0 * k
            arm_obj.location = Vector((0.0, 0.12 * hs * (1.0 - k), -0.24 * hs * (1.0 - k)))
            poser.set_torso_chain(0.0, hinge, hinge, hinge, hinge, 2.0, 0.0)
            _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)), shrug_boost_deg=6.0)
            _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)), shrug_boost_deg=6.0)
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), sh_l.y - 0.045 * hs, sh_l.z + full_arm * 1.015)), full_arm * 1.02)
                poser.solve_arm_ik(
                    side,
                    ht,
                    Vector((s * 0.70, 0.12, -0.25)).normalized(),
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    shrug_boost_deg=6.0,
                    wrist_ext_deg=12.0,
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )
        else:
            # Constant WORLD-Z lowering across 39.9% (10 frames) clearing forehead cleanly (<=17cm max step, 0mm seam!)
            k = (p - 0.601) / 0.399
            arm_obj.location = Vector((0.0, 0.0, 0.0))
            poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 2.0, 0.0)
            poser.sync_deps()
            sh_top = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)), shrug_boost_deg=6.0)
            bar_z_top = sh_top.z + full_arm * 1.015
            bar_y_top = sh_top.y - 0.045 * hs
            arm_obj.location = Vector((0.0, 0.20 * hs, -0.300 * hs))
            poser.set_torso_chain(0.0, 66.0 * 0.92, 66.0, 66.0, 66.0, 33.0, 0.0)
            poser.sync_deps()
            sh_bot = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)), shrug_boost_deg=0.0)
            bar_z_bot = max(0.356 * hs, sh_bot.z - full_arm * 0.985)
            # Apply current frame torso & feet (chin/head tucks cleanly back as bar passes forehead!)
            k_h = k ** 1.35
            hinge = 2.0 * (1.0 - k_h) + 66.0 * k_h
            arm_obj.location = Vector((0.0, 0.20 * hs * k_h, -0.300 * hs * k_h))
            poser.set_torso_chain(0.0, hinge * 0.92, hinge, hinge, hinge, hinge * 0.5 - 14.0 * math.sin(math.pi * k), -22.0 * math.sin(math.pi * k))
            _pin_standing_feet(poser, stance_half_x=0.175 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=12.0)
            poser.sync_deps()
            sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, 1.0 - 2.0 * k)), shrug_boost_deg=6.0 * (1.0 - k))
            _post_clav_sh(poser, "R", Vector((0.0, -0.15, 1.0 - 2.0 * k)), shrug_boost_deg=6.0 * (1.0 - k))
            bar_z = bar_z_top * (1.0 - k) + bar_z_bot * k
            bar_y = bar_y_top * (1.0 - k) + (-0.235 * hs) * k - 0.145 * hs * math.sin(math.pi * k)
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
                ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 0.996)
                pole = Vector((s * (0.70 - 0.22 * k), 0.12 * (1.0 - k) + 0.78 * k, -0.25 * (1.0 - k) + 0.20 * k)).normalized()
                poser.solve_arm_ik(
                    side,
                    ht,
                    pole,
                    bar_axis_world=Vector((s, 0.0, 0.0)),
                    grip_curl=1.0,
                    shrug_boost_deg=6.0 * (1.0 - k),
                    wrist_ext_deg=12.0 * (1.0 - k),
                    pin_grip=True,
                    grip_palm_offset=0.026,
                )

    elif arch == "farmers_walk":
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        bob = 0.018 * hs * abs(math.cos(ph))
        arm_obj.location = Vector((0.0, 0.0, -0.048 * hs + bob))
        poser.set_torso_chain(0.0, 3.0, 3.0, 2.0, 2.0, 0.0, 0.0, spine_twist_deg=3.5 * sw)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw
            ay = -0.22 * hs * stride
            az = ank_z + max(0.0, 0.07 * hs * math.cos(ph) * sgn)
            poser.solve_leg_ik(side, Vector((s * 0.145 * hs, ay, az)), Vector((s * 0.08, -0.96, 0.22)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.125 * hs), sh.y + 0.02 * stride, sh.z - full_arm * 0.988)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.25, 0.95, -0.18)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "sled_push_drag":
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        arm_obj.location = Vector((0.0, 0.22 * hs, -0.14 * hs))
        poser.set_torso_chain(0.0, 44.0, 46.0, 46.0, 46.0, 24.0, 12.0, spine_twist_deg=4.0 * sw)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw
            ay = 0.30 * hs - 0.20 * hs * stride
            az = ank_z + 0.045 + max(0.0, 0.09 * hs * math.cos(ph) * sgn)
            poser.solve_leg_ik(side, Vector((s * 0.175 * hs, ay, az)), Vector((s * 0.10, -0.95, 0.30)), foot_dir_world=Vector((0.0, -0.76, -0.65)).normalized(), preserve_foot_pitch=True)
            poser.solve_arm_ik(
                side,
                Vector((s * 0.28, -0.52, 0.86)),
                Vector((s * 0.55, 0.45, -0.70)).normalized(),
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "cable_crunch":
        # Kneeling on mat facing high cable tower (at -X, yaw=-90), rope grips PINNED tightly beside temples/ears throughout spinal flexion!
        crunch = 16.0 + 62.0 * u
        poser.set_torso_chain(-90.0, 8.0 + 18.0 * u, crunch * 0.72, crunch * 0.90, crunch, crunch * 1.05, crunch * 1.08)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        arm_obj.location = Vector((0.32 * hs, -pelv_pt.y, 0.062 - kn_l.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=Vector((-0.08, -s * 0.04, -0.99)).normalized(),
                shin_dir=Vector((0.998, 0.0, 0.02)).normalized(),
                knee_fwd_hint=Vector((-1.0, 0.0, 0.0)),
                foot_dir=Vector((0.95, 0.0, -0.28)).normalized(),
                toe_dir=Vector((1.0, 0.0, 0.0)).normalized(),
                foot_up=Vector((-0.28, 0.0, -0.95)),
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.022) > 0.005:
            arm_obj.location.z += (0.022 - z_min)
            poser.sync_deps()
        hd_pt = poser.bone_world_pt("head", 0.50)
        hd_b = poser.bone_world_basis("head")
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Anchored beside temples slightly toward -X pulley so taut cable clears forehead with zero head clip!
            hand_t = hd_pt + hd_b.col[0] * (s * 0.150 * hs) + Vector((-0.145 * hs, 0.0, 0.055 * hs))
            poser.solve_arm_ik(
                side,
                hand_t,
                Vector((-0.28, -s * 0.56, -0.78)).normalized(),
                palm_dir_world=Vector((0.25, s * 0.90, -0.35)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=-16.0,
            )

    elif arch == "lying_leg_raise":
        # Lying supine flat on gym mat: back & flat palms grounded on mat BEFORE solving arms, straight legs lift cleanly!
        poser.set_torso_chain(0.0, -90.0 + 8.0 * u, -90.0, -90.0, -90.0, -82.0, -76.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.14 - pelv_pt.y, 0.13 - pelv_pt.z))
        poser.sync_deps()
        elev = math.radians(8.0 + 76.0 * u)
        leg_dir = Vector((0.0, -math.cos(elev), math.sin(elev))).normalized()
        foot_dir = Vector((0.0, -math.cos(elev + 0.9), math.sin(elev + 0.9))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(side, leg_dir, leg_dir, Vector((0.0, math.sin(elev), math.cos(elev))), foot_dir)
        poser.sync_deps()
        z_min = _body_min_z(body)
        if z_min < 0.023:
            arm_obj.location.z += (0.023 - z_min)
            poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            _solve_floor_hand_ik(
                poser,
                side,
                Vector((s * (sh_x_rest + 0.09 * hs), sh.y - 0.52 * hs, 0.042)),
                Vector((s * 0.85, 0.45, -0.10)).normalized(),
                fingers_y=-1.0,
            )
        poser.sync_deps()
        z_min2 = _body_min_z(body)
        if z_min2 < 0.022:
            arm_obj.location.z += (0.022 - z_min2)
            poser.sync_deps()

    elif arch == "bicycle_crunch":
        # Continuous alternating supine bicycle crunch: strong crunch & opposite knee-to-elbow touch!
        ph = 2.0 * math.pi * float(rep_t)
        tw = math.sin(ph)  # +1 = right elbow to left knee; -1 = left elbow to right knee
        for bname, pitch, tw_loc in (
            ("pelvis", -86.0, 0.0),
            ("spine_lower", -68.0, 12.0 * tw),
            ("spine_upper", -52.0, 32.0 * tw),
            ("chest", -40.0, 46.0 * tw),
            ("neck", -28.0, 40.0 * tw),
            ("head", -22.0, 36.0 * tw),
        ):
            q_seg = sk._qx(pitch) @ sk._qz(tw_loc)
            poser.set_bone_aim(bname, (q_seg @ Vector((0.0, 0.0, 1.0))).normalized(), (q_seg @ Vector((0.0, -1.0, 0.0))).normalized())
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.12 - pelv_pt.y, 0.135 - pelv_pt.z))
        poser.sync_deps()
        ch_b = poser.bone_world_basis("chest")
        ch_left = ch_b.col[0].normalized()
        ch_fwd = ch_b.col[2].normalized()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            k_tuck = 0.5 + 0.5 * (sgn * tw)
            th_d = Vector((s * 0.04, -0.96 + 1.24 * k_tuck, 0.22 + 0.72 * k_tuck)).normalized()
            sh_d = Vector((s * 0.04, -0.96, 0.20 - 0.34 * k_tuck)).normalized()
            poser.solve_leg_fk(side, th_d, sh_d, Vector((0.0, 0.2, 0.98)), Vector((0.0, -0.5, 0.85)))
            hd = poser.bone_world_pt("head", 0.55)
            act = max(0.0, -s * tw)
            pole = Vector((s * (0.78 - 0.75 * act), -0.45 - 0.50 * act, 0.35 + 0.30 * act)).normalized()
            poser.solve_arm_ik(
                side,
                hd + ch_left * (s * 0.105 * hs) + ch_fwd * 0.015,
                pole,
                palm_dir_world=-s * ch_left,
                grip_curl=0.15,
            )
        z_min = _body_min_z(body)
        if abs(z_min - 0.026) > 0.005:
            arm_obj.location.z += (0.026 - z_min)
            poser.sync_deps()

    elif arch == "side_plank":
        # Lateral Side-Plank Hip Dip: keep Right elbow/forearm ROCK-STATIONARY on mat (slide <= 1.0cm!)
        sh_tilt = math.radians(22.0 * (1.0 - u) + 2.0 * u)
        chest_aim = Vector((-math.cos(sh_tilt), 0.0, math.sin(sh_tilt))).normalized()
        pelv_aim = Vector((-math.cos(sh_tilt * 0.5), 0.0, math.sin(sh_tilt * 0.5))).normalized()
        fwd = Vector((0.0, -1.0, 0.0))
        poser.set_bone_aim("pelvis", pelv_aim, fwd)
        for bname, frac in (("spine_lower", 0.65), ("spine_upper", 0.85), ("chest", 1.0), ("neck", 1.0), ("head", 1.0)):
            a = pelv_aim.lerp(chest_aim, frac).normalized()
            poser.set_bone_aim(bname, a, fwd)
        poser.sync_deps()
        L_upper_r = (
            (arm_obj.data.bones["upper_arm.R"].tail_local - arm_obj.data.bones["upper_arm.R"].head_local).length
            + (arm_obj.data.bones["upper_arm_twist.R"].tail_local - arm_obj.data.bones["upper_arm_twist.R"].head_local).length
        )
        sh_r_cur = poser.bone_world_pt("upper_arm.R", 0.0)
        fixed_sh_x = -0.44 * hs
        target_sh_r_z = 0.096 + L_upper_r * 0.94
        arm_obj.location = Vector((fixed_sh_x - sh_r_cur.x, 0.0, target_sh_r_z - sh_r_cur.z))
        poser.sync_deps()
        hp_r = poser.bone_world_pt("thigh.R", 0.0)
        leg_span = 0.84 * hs
        need_s = max(0.02, min(0.65, (hp_r.z - 0.072) / leg_span))
        sl_r = math.asin(need_s)
        for side, sl in (("R", sl_r), ("L", sl_r + math.radians(6.5))):
            ld = Vector((math.cos(sl), 0.0, -math.sin(sl))).normalized()
            poser.solve_leg_fk(side, ld, ld, Vector((0.0, -1.0, 0.0)), Vector((0.0, -1.0, 0.0)))
        poser.sync_deps()
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((fixed_sh_x - 0.015, sh_r.y - 0.24 * hs, 0.052)),
            Vector((0.0, 0.20, -0.98)).normalized(),
            palm_dir_world=Vector((0.0, 0.0, -1.0)),
            grip_curl=0.12,
        )
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        poser.solve_arm_ik(
            "L",
            Vector((sh_l.x, sh_l.y, sh_l.z + full_arm * 0.955)),
            Vector((0.25, 0.90, 0.35)).normalized(),
            palm_dir_world=Vector((0.0, -1.0, 0.0)),
            grip_curl=0.10,
        )
        poser.sync_deps()

    elif arch == "dead_bug_bird_dog":
        # Continuous alternating supine Dead Bug: smooth start/finish (<17cm step), straight arms!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        poser.set_torso_chain(0.0, -90.0, -90.0, -90.0, -90.0, -86.0, -84.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.06 - pelv_pt.y, 0.13 - pelv_pt.z))
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            ext_leg = max(0.0, sgn * sw)
            th_d = Vector((0.0, -0.96 * ext_leg, 0.98 * (1.0 - ext_leg) + 0.24 * ext_leg)).normalized()
            sh_d = Vector((0.0, -0.98, 0.18 * ext_leg)).normalized()
            poser.solve_leg_fk(side, th_d, sh_d, Vector((0.0, 0.0, 1.0)), Vector((0.0, -0.4, 0.92)))
            ext_arm = max(0.0, -sgn * sw)
            a_ang = math.radians(60.0 * ext_arm)
            sh = _post_clav_sh(poser, side, Vector((0.0, math.sin(a_ang), math.cos(a_ang))))
            reach = full_arm * 0.988
            hz_t = max(0.048, sh.z + reach * math.cos(a_ang))
            hand_t = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.02), sh.y + reach * math.sin(a_ang), hz_t)), full_arm * 0.996)
            pole = Vector((s * 0.35, -0.35, -0.86)).normalized()
            poser.solve_arm_ik(
                side, hand_t, pole,
                bar_axis_world=Vector((0.0, -math.cos(a_ang), math.sin(a_ang))).normalized(),
                grip_curl=0.15,
            )
        z_min = _body_min_z(body)
        if z_min < 0.020:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()

    elif arch == "russian_twist":
        # Seated bent-knee V-sit flush on gym mat (Z=0.018) rotating medicine ball side-to-side!
        ph = 2.0 * math.pi * float(rep_t)
        tw = math.sin(ph)
        poser.set_torso_chain(
            0.0, -34.0, -36.0, -36.0, -36.0, -24.0, -14.0,
            spine_twist_deg=42.0 * tw,
            axial_twist=True,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.12 - pelv_pt.y, (0.018 + 0.084 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.11 * hs, -0.45 * hs, 0.18 * hs)),
                Vector((s * 0.08, -0.25, 0.96)),
                foot_dir_world=Vector((0.0, -0.65, 0.76)),
            )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arc_ang = math.radians(52.0 * tw)
        r_arc = 0.45 * hs
        ball_c = Vector((
            r_arc * math.sin(arc_ang),
            ch_pt.y - r_arc * math.cos(arc_ang),
            ch_pt.z + (0.095 - 0.030 * abs(tw)) * hs,
        ))
        side_ax = Vector((math.cos(arc_ang), math.sin(arc_ang), 0.0)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                ball_c + side_ax * (s * 0.168),
                Vector((s * 0.72 * math.cos(arc_ang) - 0.22 * math.sin(arc_ang), 0.35 + 0.35 * s * math.sin(arc_ang), -0.58)).normalized(),
                palm_dir_world=(-s * side_ax).normalized(),
                grip_curl=0.30,
            )
        prop_ctx["med_ball_pos"] = ball_c

    elif arch == "side_bend":
        # Standing with level pelvis & knees holding Left dumbbell hanging vertically under Left shoulder!
        bend = 26.0 * (1.0 - u) - 14.0 * u
        arm_obj.location = Vector((0.0, 0.0, (-0.016 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, -1.0, pelvis_roll=0.0)
        for bname, frac in (("spine_lower", 0.45), ("spine_upper", 0.80), ("chest", 1.0), ("neck", 0.75), ("head", 0.55)):
            q_lat = sk._qy(bend * frac)
            poser.set_bone_aim(bname, (q_lat @ Vector((0.0, 0.0, 1.0))).normalized(), (q_lat @ Vector((0.0, -1.0, 0.0))).normalized())
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        poser.solve_arm_ik(
            "L",
            Vector((max(sh_l.x + 0.095 * hs, 0.315 * hs), sh_l.y - 0.04 * hs, sh_l.z - 0.535 * hs)),
            Vector((0.42, 0.88, -0.22)).normalized(),
            bar_axis_world=Vector((0.25, 0.96, 0.0)).normalized(),
            grip_curl=1.0,
        )
        # Right hand rests behind head with bar_axis=+Y & lower pole -> continuous twist < 60 deg (0 flip!)
        hd = poser.bone_world_pt("head", 0.50)
        poser.solve_arm_ik(
            "R",
            hd + Vector((-0.105 * hs, 0.02, 0.04)),
            Vector((-0.92, 0.22, -0.32)).normalized(),
            bar_axis_world=Vector((0.0, 1.0, 0.0)),
            grip_curl=0.15,
        )

    elif arch == "stationary_bike":
        # Continuous 360-deg cycling: sit-bones FLUSH atop fixed Z=0.771m saddle crest on BOTH Male & Female, ankle <= 112 deg!
        ph = 2.0 * math.pi * float(rep_t)
        poser.set_torso_chain(0.0, 26.0, 30.0, 32.0, 32.0, 15.0, 5.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.28 - pelv_pt.y, (0.771 + 0.098 * hs - 0.130 * (1.0 - hs)) - pelv_pt.z))
        poser.sync_deps()
        fb_l = arm_obj.data.bones["foot.L"]
        L_foot = (fb_l.tail_local - fb_l.head_local).length
        crank_y, crank_z, crank_r = 0.02, 0.34, 0.165
        pedals: dict[str, Vector] = {}
        for side, s, off in (("L", 1.0, 0.0), ("R", -1.0, math.pi)):
            ang = ph + off
            ped_y = crank_y - crank_r * math.cos(ang)
            ped_z = crank_z - crank_r * math.sin(ang)
            ped = Vector((s * 0.205, ped_y, ped_z))
            pedals[side] = ped
            f_dir = Vector((0.0, -0.88, -0.47 + 0.18 * math.sin(ang))).normalized()
            ball_target = Vector((ped.x, ped.y - 0.004, ped.z + 0.044))
            ank_w = ball_target - f_dir * L_foot
            poser.solve_leg_ik(
                side,
                ank_w,
                Vector((s * 0.16, -0.95, 0.24)).normalized(),
                foot_dir_world=f_dir,
                toe_dir_world=Vector((0.0, -0.995, -0.05)).normalized(),
                preserve_foot_pitch=True,
            )
            poser.solve_arm_ik(
                side,
                Vector((s * 0.25, -0.44, 0.992)),
                Vector((s * 0.48, 0.44, -0.76)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=12.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )
        prop_ctx["bike_crank_pts"] = (Vector((0.0, crank_y, crank_z)), pedals["L"], pedals["R"])

    elif arch == "box_jump":
        # Continuous cyclic plyometric box jump + step-down: centered box landing (Y=-0.22 on [-0.56,0.00]), clean arms outside knees, smooth step-down (zero snap/clip)!
        box_h = 0.46
        p = float(rep_t)
        land_y = -0.19
        floor_y = 0.31
        def _bj_arms(ang_deg: float, reach_s: float = 0.94):
            ang_r = math.radians(ang_deg)
            reach = full_arm * reach_s
            pole_z = -0.75 * max(0.0, math.sin(ang_r + 0.35)) + 0.25 * min(0.0, math.sin(ang_r + 0.35))
            for side, s in (("L", 1.0), ("R", -1.0)):
                sh = _post_clav_sh(poser, side, Vector((0.0, -math.sin(ang_r), -math.cos(ang_r))))
                poser.solve_arm_ik(
                    side,
                    Vector((s * (sh_x_rest + 0.088 * hs), sh.y - reach * math.sin(ang_r), sh.z - reach * math.cos(ang_r))),
                    Vector((s * 0.30, 0.72, pole_z)).normalized(),
                    palm_dir_world=Vector((-s, 0.0, 0.0)),
                    grip_curl=0.35,
                )

        if p < 0.06:
            k = 0.5 * (p / 0.06) + 0.5 * _ease(p / 0.06)
            pelv_y = (floor_y + 0.08) * (1.0 - k) + (floor_y + 0.02) * k
            pelv_z = -0.22 * hs * (1.0 - k) - 0.10 * hs * k
            hinge = 34.0 * (1.0 - k) + 24.0 * k
            arm_obj.location = Vector((0.0, pelv_y, pelv_z))
            poser.set_torso_chain(0.0, hinge * 0.85, hinge, hinge, hinge, hinge * 0.5, -2.0)
            poser.sync_deps()
            for side, s in (("L", 1.0), ("R", -1.0)):
                poser.solve_leg_ik(side, Vector((s * 0.165 * hs, floor_y, ank_z)), Vector((s * 0.12, -0.95, 0.28)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
            _bj_arms(-16.0 * (1.0 - k) - 4.0 * k)
        elif p < 0.40:
            k = (p - 0.06) / 0.34
            arc = math.sin(math.pi * k)
            k_y = k ** 1.48
            pelv_y = (floor_y + 0.02) * (1.0 - k_y) + (land_y - 0.02) * k_y
            pelv_z = -0.10 * hs * (1.0 - k) + (box_h - 0.14 * hs) * k + 0.22 * hs * (arc ** 1.12)
            hinge = 24.0 * (1.0 - k) + 26.0 * k
            arm_obj.location = Vector((0.0, pelv_y, pelv_z))
            poser.set_torso_chain(0.0, hinge * 0.85, hinge, hinge, hinge, hinge * 0.5, -2.0)
            poser.sync_deps()
            for side, s in (("L", 1.0), ("R", -1.0)):
                ank_y = floor_y * (1.0 - k_y) + land_y * k_y
                ank_z_j = ank_z * (1.0 - k) + (box_h + ank_z + 0.015) * k + 0.345 * hs * (arc ** 1.25)
                poser.solve_leg_ik(
                    side, Vector((s * 0.165 * hs, ank_y, ank_z_j)),
                    Vector((s * 0.12, -0.95, 0.28)),
                    foot_dir_world=Vector((0.0, -0.92, -0.35 * arc - 0.12 * k)).normalized(),
                    preserve_foot_pitch=True,
                )
            _bj_arms(-4.0 * (1.0 - k) + 40.0 * k)
        elif p < 0.48:
            k = (p - 0.40) / 0.08
            pelv_z = (box_h - 0.14 * hs) * (1.0 - k) + (box_h - 0.01 * hs) * k
            hinge = 26.0 * (1.0 - k) + 4.0 * k
            arm_obj.location = Vector((0.0, (land_y - 0.02) * (1.0 - k) + land_y * k, pelv_z))
            poser.set_torso_chain(0.0, hinge * 0.85, hinge, hinge, hinge, hinge * 0.5, -1.0)
            poser.sync_deps()
            for side, s in (("L", 1.0), ("R", -1.0)):
                poser.solve_leg_ik(side, Vector((s * 0.165 * hs, land_y, box_h + ank_z + 0.015)), Vector((s * 0.12, -0.96, 0.25)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
            _bj_arms(40.0 * (1.0 - k) + 26.0 * k)
        elif p < 0.73:
            k = (p - 0.48) / 0.25
            step_arc = math.sin(math.pi * k)
            pelv_y = land_y * (1.0 - k) + 0.10 * k
            pelv_z = (box_h - 0.01 * hs) * (1.0 - k) - 0.06 * hs * k
            hinge = 4.0 + 14.0 * k
            arm_obj.location = Vector((0.0, pelv_y, pelv_z))
            poser.set_torso_chain(0.0, hinge * 0.85, hinge, hinge, hinge, hinge * 0.5, -1.0)
            poser.sync_deps()
            poser.solve_leg_ik("L", Vector((0.165 * hs, land_y, box_h + ank_z + 0.015)), Vector((0.12, -0.96, 0.25)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
            ky_r = min(1.0, k / 0.66)
            r_y = land_y + (floor_y - land_y) * ky_r
            z_drop_r = max(0.0, (k - 0.34) / 0.66) ** 1.12
            r_z = (box_h + ank_z + 0.015) * (1.0 - z_drop_r) + ank_z * z_drop_r + 0.098 * step_arc
            poser.solve_leg_ik(
                "R", Vector((-0.165 * hs, r_y, r_z)), Vector((-0.12, -0.96, 0.25)),
                foot_dir_world=Vector((0.0, -0.866 + 0.14 * step_arc, -0.500 - 0.18 * step_arc)).normalized(),
                toe_dir_world=Vector((0.0, -1.0, -0.35 * step_arc)).normalized(),
                preserve_foot_pitch=True,
            )
            _bj_arms(26.0 * (1.0 - k) + 4.0 * k)
        else:
            k = (p - 0.73) / 0.27
            step_arc = math.sin(math.pi * k)
            pelv_y = 0.10 * (1.0 - k) + (floor_y + 0.08) * k
            pelv_z = -0.06 * hs * (1.0 - k) - 0.22 * hs * k
            hinge = 18.0 * (1.0 - k) + 34.0 * k
            arm_obj.location = Vector((0.0, pelv_y, pelv_z))
            poser.set_torso_chain(0.0, hinge * 0.85, hinge, hinge, hinge, hinge * 0.5, -2.0)
            poser.sync_deps()
            poser.solve_leg_ik("R", Vector((-0.165 * hs, floor_y, ank_z)), Vector((-0.12, -0.95, 0.28)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
            ky_l = min(1.0, k / 0.66)
            l_y = land_y + (floor_y - land_y) * ky_l
            z_drop_l = max(0.0, (k - 0.34) / 0.66) ** 1.12
            l_z = (box_h + ank_z + 0.015) * (1.0 - z_drop_l) + ank_z * z_drop_l + 0.098 * step_arc
            poser.solve_leg_ik(
                "L", Vector((0.165 * hs, l_y, l_z)), Vector((0.12, -0.95, 0.28)),
                foot_dir_world=Vector((0.0, -0.866 + 0.14 * step_arc, -0.500 - 0.18 * step_arc)).normalized(),
                toe_dir_world=Vector((0.0, -1.0, -0.35 * step_arc)).normalized(),
                preserve_foot_pitch=True,
            )
            _bj_arms(4.0 * (1.0 - k) - 16.0 * k)

    elif arch == "burpee_climber":
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        torso_pitch = 72.0 - 2.2 * (1.0 - hs)
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=64.0,
            head_pitch=56.0,
            pelvis_roll=2.0 * sw,
            axial_twist=True,
        )
        poser.sync_deps()
        # Position plank pelvis using rear-leg reference so torso & shoulders stay 100% steady across cycle!
        pelv_ref = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, -0.15 * hs - pelv_ref.y, (0.470 * hs + 0.028 * (1.0 - hs)) - pelv_ref.z))
        poser.sync_deps()
        hip_l0 = poser.bone_world_pt("thigh.L", 0.0)
        leg_r = poser.full_leg_reach("L") * 0.988
        rear_z = 0.186 * hs
        rear_y = hip_l0.y + math.sqrt(max(0.16, leg_r * leg_r - (hip_l0.z - rear_z) ** 2))
        front_y = hip_l0.y + 0.08 * hs
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            drive = max(0.0, sgn * sw)
            ay = rear_y * (1.0 - drive) + front_y * drive
            az = rear_z + 0.095 * hs * math.sin(math.pi * (0.20 * drive + 0.60 * drive)) + 0.045 * hs * drive
            ax = s * (0.115 * hs + 0.035 * hs * drive)
            f_ang = math.radians(-105.0 * (1.0 - drive) + (-35.0) * drive)
            foot_dir = Vector((0.0, math.cos(f_ang), math.sin(f_ang))).normalized()
            toe_dir = Vector((0.0, -1.0 * (1.0 - drive) + 0.80 * drive, -0.60 * drive)).normalized()
            poser.solve_leg_ik(
                side,
                Vector((ax, ay, az)),
                Vector((s * (0.18 + 0.22 * drive), -0.35 * (1.0 - drive) - 0.72 * drive, -0.92 * (1.0 - drive) - 0.65 * drive)).normalized(),
                foot_dir_world=foot_dir,
                toe_dir_world=toe_dir,
                foot_up_world=Vector((0.0, 0.0, 1.0)),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        # Keep hands fixed in world Y directly under plank shoulders (zero slide, straight support arms M & F, wr_ext <= 83 deg!)
        fixed_bc_y = -0.63 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.04), fixed_bc_y, 0.024)),
                Vector((s * 0.28, 0.90, 0.34)).normalized(),
                fingers_y=-1.0,
            )

    elif arch == "jump_rope":
        # Continuous forward double-leg rhythmic jump rope skip with generous airborne foot clearance above floor rope!
        ph = 2.0 * math.pi * float(rep_t)
        hop = max(0.0, math.cos(ph))  # Airborne when rope passes cleanly under feet at phase=0!
        arm_obj.location = Vector((0.0, 0.0, 0.190 * hs * hop - 0.026 * hs * (1.0 - hop)))
        poser.set_torso_chain(0.0, 4.0, 4.0, 4.0, 3.0, 0.0, -1.5)
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.125 * hs, 0.03, ank_z + 0.175 * hs * hop)),
                Vector((s * 0.08, -0.98, 0.16)),
                foot_dir_world=Vector((0.0, -0.95, -0.31)).normalized(),
                toe_dir_world=Vector((0.0, -0.98, -0.18)).normalized(),
            )
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            wrist_circle_y = -0.18 * hs + 0.055 * math.sin(ph)
            wrist_circle_z = sh.z - 0.37 * hs - 0.055 * math.cos(ph)
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.165 * hs), wrist_circle_y, wrist_circle_z)),
                Vector((s * 0.35, 0.85, -0.38)).normalized(),
                palm_dir_world=Vector((-s * 0.80, -0.40, -0.44)).normalized(),
                grip_curl=1.0,
            )
        prop_ctx["jump_rope_phase"] = ph

    elif arch == "med_ball_slam":
        # Explosive medicine ball overhead slam: straight overhead reach, smooth arc (<17cm step)!
        hinge = -4.0 * (1.0 - u) + 56.0 * u
        arm_obj.location = Vector((0.0, 0.14 * hs * u, -0.22 * hs * u))
        poser.set_torso_chain(0.0, hinge * 0.9, hinge, hinge, hinge, hinge * 0.6, hinge * 0.4)
        _pin_standing_feet(poser, stance_half_x=0.185 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=10.0)
        poser.sync_deps()
        ang = math.radians(122.0 * (1.0 - u) + 32.0 * u)
        _sh_l_ms = _post_clav_sh(poser, "L", Vector((0.0, -math.sin(ang), -math.cos(ang))))
        _sh_r_ms = _post_clav_sh(poser, "R", Vector((0.0, -math.sin(ang), -math.cos(ang))))
        sh_mid = 0.5 * (_sh_l_ms + _sh_r_ms)
        reach = full_arm * 0.988
        ball_c = Vector((0.0, sh_mid.y - reach * math.sin(ang), max(0.18, sh_mid.z - reach * math.cos(ang))))
        prop_ctx["med_ball_pos"] = ball_c
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, ball_c + Vector((s * 0.148, 0.0, 0.0)), full_arm * 0.996)
            pole_v = Vector((s * 0.62, -0.45 * (1.0 - u) + 0.45 * u, 0.35 * (1.0 - u) - 0.65 * u)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole_v,
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.30,
            )

    elif arch == "foam_roll_smr":
        # Posterior thigh/hamstring skin FLUSH on Z=0.162m foam roller crest with >=0.28*hs roll travel, straight legs, tucked elbows & stationary palms!
        roll_y = 0.268 * hs * u
        t_pitch = -62.0 + 16.0 * u
        poser.set_torso_chain(0.0, t_pitch, t_pitch - 2.0, t_pitch - 2.0, t_pitch, -22.0 + 8.0 * u, -10.0 + 4.0 * u)
        poser.sync_deps()
        hip_pt = poser.bone_world_pt("thigh.L", 0.0)
        # Anchor straight thigh flush onto Z=0.162m roller crest (compensate distal-thigh taper as roller rolls toward knee)!
        arm_obj.location = Vector((0.0, -0.145 * hs + roll_y - hip_pt.y, (0.162 + 0.052 * hs - 0.016 * hs * u) - hip_pt.z))
        poser.sync_deps()
        fixed_hand_y = 0.720 * hs - 0.38 * (1.0 - hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.140 * hs, -0.995 * hs + roll_y, 0.190 * hs - 0.022 * hs * u)),
                Vector((s * 0.04, 0.0, 1.0)),
                foot_dir_world=Vector((0.0, -0.48, 0.88)),
                preserve_foot_pitch=True,
            )
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.012 * hs), fixed_hand_y, 0.026)),
                Vector((s * 0.04, 0.14, 0.99)).normalized(),
                fingers_y=+1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )
        roller_y = -0.365 * hs + 0.50 * roll_y
        prop_ctx["foam_roller_y"] = roller_y
        prop_ctx["foam_roller_rot_x"] = -(roller_y + 0.365 * hs) / 0.072

    elif arch == "stretch_upper_body":
        # Standing chest-opener / shoulder & upper-body mobility sweep (arms open wide & back into chest stretch!)
        poser.set_torso_chain(0.0, -1.0, -2.0 - 4.0 * u, -3.0 - 6.0 * u, -4.0 - 8.0 * u, -2.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        ang = math.radians(15.0 + 100.0 * u)  # Sweep smoothly from forward open (+15) back past shoulders (+115)!
        reach = 0.545 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (abs(sh_l.x) + reach * math.sin(ang))
            hy = sh_l.y - reach * math.cos(ang)
            hz = sh_l.z - 0.04 * hs + 0.10 * hs * u
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.35, 0.72, -0.60)).normalized(),
                palm_dir_world=Vector((-s * math.cos(ang), -math.sin(ang), 0.0)).normalized(),
                grip_curl=0.12,
            )

    elif arch == "stretch_hamstring_fold":
        # Seated floor straight-leg hamstring forward fold reaching straight arms smoothly toward toes!
        fold = 12.0 + 54.0 * u
        poser.set_torso_chain(0.0, fold * 0.72, fold * 0.88, fold, fold * 1.05, fold * 0.80, fold * 0.60)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.24 - pelv_pt.y, 0.135 - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ank_target = Vector((s * 0.125 * hs, -0.50 * hs, 0.105))
            poser.solve_leg_ik(
                side,
                ank_target,
                Vector((s * 0.06, 0.0, 1.0)),
                foot_dir_world=Vector((0.0, -0.25, 0.96)),
            )
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            toes_reach = ank_target + Vector((0.0, -0.05 * hs, 0.05))
            d_vec = toes_reach - sh
            reach_len = min(full_arm * 0.96, (0.44 + 0.12 * u) * hs, max(0.32 * hs, d_vec.length))
            dir_v = (d_vec.normalized() * (0.40 + 0.60 * u) + Vector((0.0, -0.90, 0.15)).normalized() * (0.60 * (1.0 - u))).normalized()
            poser.solve_arm_ik(
                side,
                _clamp_arm_target(sh, sh + dir_v * reach_len, full_arm * 0.985),
                Vector((s * 0.35, 0.65, -0.66)).normalized(),
                palm_dir_world=Vector((-s * 0.5, 0.0, -0.86)).normalized(),
                grip_curl=0.15,
            )
        z_min = _body_min_z(body)
        if abs(z_min - 0.018) > 0.005:
            arm_obj.location.z += (0.018 - z_min)
            poser.sync_deps()

    elif arch == "stretch_floor_spine":
        # Floor Child's Pose / Cat-Cow thoracic spine mobility wave on gym mat: hands GLUED stationary on mat (0.0cm slide)!
        pelv_y = -0.02 + 0.14 * hs * u
        pelv_z = 0.52 * hs * (1.0 - u) + 0.25 * hs * u
        pitch = 94.0 * (1.0 - u) + 106.0 * u
        poser.set_torso_chain(0.0, pitch * 0.92, pitch, pitch, pitch, pitch * 0.88, pitch * 0.80)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.30)
        arm_obj.location = Vector((0.0, pelv_y - pelv_pt.y, pelv_z - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            th_d = Vector((s * 0.06, -0.10 - 0.68 * u, -0.99 + 0.42 * u)).normalized()
            sh_d = Vector((0.0, 0.99, -0.06)).normalized()
            poser.solve_leg_fk(side, th_d, sh_d, Vector((0.0, -1.0, 0.0)), Vector((0.0, 0.992, -0.12)).normalized())
        poser.sync_deps()
        kn_cur = 0.5 * (poser.bone_world_pt("shin.L", 0.0) + poser.bone_world_pt("shin.R", 0.0))
        arm_obj.location.z += (0.083 - kn_cur.z)
        poser.sync_deps()
        fixed_hand_y = -0.52 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.02), fixed_hand_y, 0.030)),
                Vector((s * 0.35, 0.85, 0.38)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )

    elif arch == "ball_leg_curl":
        # Supine Stability-Ball Hamstring Curl: heels FLUSH atop Z=0.618m sphere crest (<= 10mm gap)!
        ball_r = 0.30
        mat_top = 0.018
        ball_cz = mat_top + ball_r  # 0.318m (top crest at Z=0.618m)
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-118.0 - 16.0 * u,
            spine_lo_pitch=-114.0 - 14.0 * u,
            spine_hi_pitch=-104.0 - 10.0 * u,
            chest_pitch=-91.0 - 3.0 * u,
            neck_pitch=-84.0,
            head_pitch=-76.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        arm_obj.location = Vector((0.0, 0.50 * hs - ch_pt.y, (0.018 + 0.118 * hs) - ch_pt.z))
        poser.sync_deps()
        hip_j = 0.5 * (poser.bone_world_pt("thigh.L", 0.0) + poser.bone_world_pt("thigh.R", 0.0))
        ank_y0 = hip_j.y - 0.72 * hs
        ank_y1 = hip_j.y - 0.42 * hs
        ank_y = ank_y0 * (1.0 - u) + ank_y1 * u
        ball_y = ank_y - (0.015 * (1.0 - u) + 0.035 * u) * hs
        dx_b = ank_y - ball_y
        prop_ctx["exercise_ball_pos"] = Vector((0.0, ball_y, ball_cz))
        prop_ctx["exercise_ball_rot_x"] = -(ball_y - (ank_y0 - 0.015 * hs)) / ball_r
        ank_z_b = ball_cz + math.sqrt(max(0.01, ball_r * ball_r - dx_b * dx_b)) + ((0.098 + 0.114 * (1.0 - hs)) * (1.0 - u) + (0.060 + 0.098 * (1.0 - hs)) * u) * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            f_dir = Vector((0.0, -0.22 * (1.0 - u) - 0.74 * u, 0.975 * (1.0 - u) + 0.67 * u)).normalized()
            poser.solve_leg_ik(
                side,
                Vector((s * 0.125 * hs, ank_y, ank_z_b)),
                Vector((s * 0.08, -0.18, 0.98)).normalized(),
                foot_dir_world=f_dir,
                toe_dir_world=f_dir,
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.19 * hs), sh_l.y - 0.48 * hs, 0.048)),
                Vector((s * 0.72, 0.35, 0.60)).normalized(),
                fingers_y=-1.0,
            )
        poser.sync_deps()

    # =========================================================================
    # 6. TIER 1-3 DEDICATED BIOMECHANICAL ARCHETYPES (98..119)
    # =========================================================================
    elif arch == "band_pull_apart":
        arm_obj.location = Vector((0.0, 0.01, (-0.015 - 0.003 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0 - 2.0 * u, 2.0 - 4.0 * u, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        az = math.radians(10.0 + 50.0 * u)
        reach = full_arm * 0.988
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(az), -math.cos(az), 0.0)), protract_deg=6.0 * (1.0 - u) - 10.0 * u)
            hx = s * (abs(sh.x) + reach * math.sin(az))
            hy = sh.y - reach * math.cos(az)
            hz = sh.z - 0.025 * hs
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.25, 0.28, -0.93)).normalized(),
                palm_dir_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=0.95,
                protract_deg=6.0 * (1.0 - u) - 10.0 * u,
            )
        prop_ctx["band_fwd_dir"] = Vector((0.0, -1.0, 0.0))

    elif arch == "support_leg_raise":
        bar_z = float(prop_ctx.get("bar_z", 1.20))
        poser.set_torso_chain(0.0, 4.0 - 10.0 * u, 3.0 - 4.0 * u, 2.0, 2.0, 1.0, -1.5)
        leg_ang = 4.0 + 94.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(leg_ang, s * 1.5),
                shin_dir=_dir_pitch_x(leg_ang - 4.0 * u, s * 1.5),
                knee_fwd_hint=Vector((0.0, -math.cos(math.radians(leg_ang)), math.sin(math.radians(leg_ang)))),
                foot_dir=_dir_pitch_x(leg_ang + 50.0),
                toe_dir=_dir_pitch_x(leg_ang + 50.0),
                foot_up=Vector((0.0, -0.3, 0.95)),
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(side, Vector((s * 0.05, 0.0, -1.0)), shrug_boost_deg=-10.0)
        poser.sync_deps()
        _sh_l_sr = poser.bone_world_pt("upper_arm.L", 0.0)
        _dx_sr = max(0.0, 0.280 - abs(_sh_l_sr.x))
        _dz_sr = math.sqrt(max(0.04, (full_arm * 0.982) ** 2 - _dx_sr * _dx_sr))
        sh_cur = 0.5 * (_sh_l_sr + poser.bone_world_pt("upper_arm.R", 0.0))
        arm_obj.location = Vector((0.0, -0.02 - sh_cur.y, (bar_z + _dz_sr + 0.032 * hs) - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.280, 0.0, bar_z)),
                Vector((s * 0.20, 0.96, 0.18)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=10.0,
                shrug_boost_deg=-10.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "pike_pushup":
        # Inverted-V Pike Push-Up: straight-arm start (~18 deg on BOTH M & F), crown lift BEFORE pinning hands/feet (zero slide!)
        pitch = 126.0 + 14.0 * u
        poser.set_torso_chain(0.0, pitch - 4.0, pitch, pitch + 2.0, pitch + 2.0, pitch - 6.0, pitch - 14.0)
        poser.sync_deps()
        _sh_l_pk = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        _sh_r_pk = _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        sh_cur = 0.5 * (_sh_l_pk + _sh_r_pk)
        sh_y = -0.32 * hs - 0.08 * hs * u
        sh_z = (full_arm * 0.967 + 0.032) * (1.0 - u) + (0.29 * hs) * u
        arm_obj.location = Vector((0.0, sh_y - sh_cur.y, sh_z - sh_cur.z))
        poser.sync_deps()
        # Check crown height ONLY using head bone (avoid rest-pose arms/legs polluting _body_min_z!)
        hd_tip = poser.bone_world_pt("head", 1.0)
        if hd_tip.z < 0.095:
            arm_obj.location.z += (0.095 - hd_tip.z)
            poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.145 * hs, 0.28 * hs, ank_z + 0.069)),
                Vector((s * 0.08, -0.85, 0.52)).normalized(),
                foot_dir_world=Vector((0.0, -0.45, -0.89)).normalized(),
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                foot_up_world=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.055), -0.34 * hs, 0.032)),
                Vector((s * 0.62, 0.65, 0.42)).normalized(),
                fingers_y=-1.0,
            )

    elif arch == "plank_pull_through":
        # Continuous alternating High-Plank Dumbbell Pull-Through: straight supporting arms (~16 deg), 0mm seam, zero sweep clip!
        p = float(rep_t)
        torso_pitch = 69.0
        poser.set_torso_chain(0.0, torso_pitch, torso_pitch - 1.0, torso_pitch - 2.0, torso_pitch - 2.0, 56.0, 48.0)
        leg_r = math.radians(torso_pitch - 2.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, knee_hint,
                foot_dir=Vector((0.0, -0.26, -0.96)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.66 * hs - ball_cur.y, 0.044 - ball_cur.z))
        poser.sync_deps()
        z_min_pt = _body_min_z(body)
        if z_min_pt < 0.020:
            arm_obj.location.z += (0.020 - z_min_pt)
            poser.sync_deps()
        sh_y = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0).y + poser.bone_world_pt("upper_arm.R", 0.0).y)
        base_lx = sh_x_rest + 0.055
        rest_y = sh_y - 0.04
        rest_z = 0.032
        db_y = sh_y + 0.06
        db_z = 0.018 + 0.068
        is_left_pull = (p < 0.50)
        ph_u = (p / 0.50) if is_left_pull else ((p - 0.50) / 0.50)
        plant_side = "R" if is_left_pull else "L"
        pull_side = "L" if is_left_pull else "R"
        s_plant = -1.0 if is_left_pull else 1.0
        s_pull = -s_plant
        _solve_floor_hand_ik(
            poser, plant_side,
            Vector((s_plant * base_lx, rest_y, rest_z)),
            Vector((s_plant * 0.45, 0.80, 0.38)).normalized(),
            fingers_y=-1.0,
        )
        # subphases: reach [0..0.40], drag across [0.40..0.60], return hand [0.60..1.0] — exact rest_z match at ph_u=0 & 1!
        x_far = -s_pull * (0.12 * hs)
        x_near = s_pull * (0.24 * hs)
        if ph_u < 0.40:
            k = 0.5 * (ph_u / 0.40) + 0.5 * _ease(ph_u / 0.40)
            hx = (s_pull * base_lx) * (1.0 - k) + x_far * k
            hz = rest_z * (1.0 - k) + (db_z + 0.012) * k + 0.075 * math.sin(math.pi * k)
            hy = rest_y * (1.0 - k) + db_y * k
            db_x = x_far
            grip_w = max(0.0, min(1.0, ph_u / 0.40))
        elif ph_u < 0.60:
            k = 0.5 * ((ph_u - 0.40) / 0.20) + 0.5 * _ease((ph_u - 0.40) / 0.20)
            hx = x_far * (1.0 - k) + x_near * k
            hz = db_z + 0.012
            hy = db_y
            db_x = hx
            grip_w = 1.0
        else:
            k = 0.5 * ((ph_u - 0.60) / 0.40) + 0.5 * _ease((ph_u - 0.60) / 0.40)
            hx = x_near * (1.0 - k) + (s_pull * base_lx) * k
            hz = (db_z + 0.012) * (1.0 - k) + rest_z * k + 0.080 * math.sin(math.pi * k)
            hy = db_y * (1.0 - k) + rest_y * k
            db_x = x_near
            grip_w = max(0.0, min(1.0, 1.0 - (ph_u - 0.60) / 0.40))
        b_ax = Vector((s_pull * (1.0 - grip_w), grip_w, 0.0)).normalized()
        pole_p = Vector((s_pull * (0.45 + 0.40 * grip_w), 0.80 * (1.0 - grip_w) + 0.12 * grip_w, 0.38 + 0.12 * grip_w)).normalized()
        poser.solve_arm_ik(
            pull_side, Vector((hx, hy, hz)), pole_p,
            bar_axis_world=b_ax, grip_curl=grip_w, wrist_ext_deg=0.0,
        )
        poser.sync_deps()
        el_p = poser.bone_world_pt(f"forearm.{pull_side}", 0.0)
        wr_p = poser.bone_world_pt(f"hand.{pull_side}", 0.0)
        df_p = (wr_p - el_p).normalized()
        ext_floor = max(-35.0, min(80.0, math.degrees(math.atan2(-df_p.z, -df_p.y))))
        poser.solve_arm_ik(
            pull_side,
            Vector((hx, hy, hz)),
            pole_p,
            bar_axis_world=b_ax,
            grip_curl=grip_w,
            wrist_ext_deg=ext_floor * (1.0 - grip_w) + 28.0 * grip_w,
            pin_grip=True,
            grip_palm_offset=0.028 * grip_w,
        )
        poser.sync_deps()
        flat_rot_m = Matrix.Identity(3)
        prop_ctx["single_db_matrix"] = Matrix.Translation(Vector((db_x, db_y, db_z))) @ flat_rot_m.to_4x4()

    elif arch == "hollow_body_hold":
        # Supine hollow-body banana hold: anatomical ankle >= 0 deg, straight overhead arms!
        rock = -4.0 + 8.0 * u
        poser.set_torso_chain(0.0, -92.0 + rock, -84.0 + rock, -72.0 + rock, -62.0 + rock, -46.0 + rock, -38.0 + rock)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.14 - pelv_pt.y, 0.12 - pelv_pt.z))
        poser.sync_deps()
        leg_elev = math.radians(22.0 - rock * 1.1)
        leg_dir = Vector((0.0, -math.cos(leg_elev), math.sin(leg_elev))).normalized()
        foot_dir = Vector((0.0, -math.cos(leg_elev + 0.38), math.sin(leg_elev + 0.38))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(side, leg_dir, leg_dir, Vector((0.0, math.sin(leg_elev), math.cos(leg_elev))), foot_dir)
            a_elev = math.radians(24.0 + rock * 1.1)
            sh = _post_clav_sh(poser, side, Vector((0.0, math.cos(a_elev), math.sin(a_elev))))
            reach = full_arm * 0.988
            hand_t = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.015), sh.y + reach * math.cos(a_elev), sh.z + reach * math.sin(a_elev))), full_arm * 0.996)
            poser.solve_arm_ik(
                side, hand_t,
                Vector((s * 0.22, -0.35, -0.90)).normalized(),
                bar_axis_world=Vector((0.0, math.sin(a_elev), -math.cos(a_elev))).normalized(),
                grip_curl=0.10,
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.018) > 0.004:
            arm_obj.location.z += (0.018 - z_min)
            poser.sync_deps()

    elif arch == "suitcase_carry":
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        bob = 0.018 * hs * abs(math.cos(ph))
        arm_obj.location = Vector((0.0, 0.0, -0.048 * hs + bob))
        poser.set_torso_chain(0.0, 3.0, 3.0, 2.0, 2.0, 0.0, 0.0, spine_twist_deg=3.0 * sw)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw
            ay = -0.22 * hs * stride
            az = ank_z + max(0.0, 0.07 * hs * math.cos(ph) * sgn)
            poser.solve_leg_ik(side, Vector((s * 0.145 * hs, ay, az)), Vector((s * 0.08, -0.96, 0.22)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        ht_l = _clamp_arm_target(sh_l, Vector((sh_x_rest + 0.105 * hs, sh_l.y + 0.02 * sw, sh_l.z - full_arm * 0.988)), full_arm * 0.996)
        poser.solve_arm_ik(
            "L",
            ht_l,
            Vector((0.25, 0.95, -0.18)).normalized(),
            bar_axis_world=Vector((0.0, 1.0, 0.0)),
            grip_curl=1.0,
        )
        sh_r = _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        ht_r = _clamp_arm_target(sh_r, Vector((-(sh_x_rest + 0.135 * hs), sh_r.y - 0.04 * sw, sh_r.z - full_arm * 0.975)), full_arm * 0.992)
        poser.solve_arm_ik(
            "R",
            ht_r,
            Vector((-0.38, 0.90, -0.20)).normalized(),
            palm_dir_world=Vector((0.92, 0.35, 0.0)).normalized(),
            grip_curl=0.35,
        )

    elif arch == "glute_bridge":
        # Ground upper back onto Z=0.018 mat BEFORE solving legs so BOTH Male & Female feet sit flush on mat!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0 - 42.0 * u,
            spine_lo_pitch=-90.0 - 36.0 * u,
            spine_hi_pitch=-90.0 - 24.0 * u,
            chest_pitch=-90.0 - 3.0 * u,
            neck_pitch=-86.0,
            head_pitch=-78.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        arm_obj.location = Vector((0.0, 0.42 * hs - ch_pt.y, (0.018 + 0.124 * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.44 * hs, ank_z + 0.018)),
                Vector((s * 0.14, -0.30, 0.94)).normalized(),
                foot_dir_world=Vector((s * 0.08, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.08, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.14 * hs), sh_l.y - 0.50 * hs, 0.032)),
                Vector((s * 0.65, 0.55, 0.45)).normalized(),
                fingers_y=-1.0,
            )

    elif arch == "bird_dog":
        # Continuous alternating Quadruped Bird-Dog: smooth blend (zero branch snap!), straight supporting & extended arms (~18 deg)!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        poser.set_torso_chain(0.0, 82.0, 79.0, 76.0, 74.0, 54.0, 44.0)
        poser.sync_deps()
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        knee_z = 0.068
        hip_r = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, 0.14 - hip_r.y, (knee_z + L_thigh * 0.990) - hip_r.z))
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            ext_leg = max(0.0, sgn * sw)
            th_d = Vector((s * 0.02, 0.08 * (1.0 - ext_leg) + 0.98 * ext_leg, -0.996 * (1.0 - ext_leg) + 0.12 * ext_leg)).normalized()
            sh_d = Vector((s * 0.02 * ext_leg, 0.998, 0.02 * (1.0 - ext_leg) + 0.08 * ext_leg)).normalized()
            k_h = Vector((0.0, -1.0 * (1.0 - ext_leg) - 0.15 * ext_leg, -0.98 * ext_leg)).normalized()
            f_d = Vector((0.0, 0.95 * (1.0 - ext_leg) + 0.55 * ext_leg, -0.28 * (1.0 - ext_leg) - 0.83 * ext_leg)).normalized()
            poser.solve_leg_fk(
                side,
                thigh_dir=th_d,
                shin_dir=sh_d,
                knee_fwd_hint=k_h,
                foot_dir=f_d,
                toe_dir=Vector((0.0, 1.0 * (1.0 - ext_leg) + 0.55 * ext_leg, 0.02 * (1.0 - ext_leg) - 0.83 * ext_leg)).normalized(),
                foot_up=Vector((0.0, -0.28 * (1.0 - ext_leg) - 0.83 * ext_leg, -0.96 * (1.0 - ext_leg) - 0.55 * ext_leg)).normalized(),
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if z_min < 0.018:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            ext_arm = max(0.0, -sgn * sw)
            ang_b = math.radians(74.0 * (ext_arm ** 1.15))
            sh = _post_clav_sh(poser, side, Vector((0.0, -math.sin(ang_b), -math.cos(ang_b))))
            p_floor = Vector((s * (sh_x_rest + 0.015), sh.y - 0.02, 0.032))
            reach = full_arm * 0.990
            if ext_arm <= 1e-4:
                _solve_floor_hand_ik(
                    poser, side,
                    p_floor,
                    Vector((s * 0.25, 0.94, 0.22)).normalized(),
                    fingers_y=-1.0,
                )
            else:
                # Smooth arc blending continuously from p_floor (ext_arm=0) to straight overhead reach (ext_arm=1)!
                z_arc = (sh.z - (sh.z - 0.032) * math.cos(ang_b)) * (1.0 - ext_arm) + (sh.z - reach * math.cos(ang_b)) * ext_arm
                hand_pt = Vector((
                    s * (sh_x_rest + 0.015),
                    sh.y - 0.02 * (1.0 - ext_arm) - reach * math.sin(ang_b),
                    max(0.032, z_arc),
                ))
                pole_b = Vector((s * (0.25 + 0.15 * ext_arm), 0.94 * (1.0 - ext_arm) + 0.25 * ext_arm, 0.22 * (1.0 - ext_arm) - 0.85 * ext_arm)).normalized()
                b_ax = Vector((s * (1.0 - ext_arm), 0.0, -ext_arm)).normalized()
                poser.solve_arm_ik(
                    side,
                    _clamp_arm_target(sh, hand_pt, full_arm * 0.996),
                    pole_b,
                    bar_axis_world=b_ax,
                    wrist_ext_deg=68.0 * (1.0 - ext_arm),
                    grip_curl=0.12 * ext_arm,
                )

    elif arch == "prone_superman":
        # Prone face-down floor spinal & glute extension: anatomical ankle >= 0 deg, straight overhead arms!
        arch_s = u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=90.0,
            spine_lo_pitch=90.0 - 16.0 * arch_s,
            spine_hi_pitch=90.0 - 26.0 * arch_s,
            chest_pitch=90.0 - 34.0 * arch_s,
            neck_pitch=82.0 - 38.0 * arch_s,
            head_pitch=72.0 - 40.0 * arch_s,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.08 - pelv_pt.y, 0.143 - pelv_pt.z))
        poser.sync_deps()
        leg_p = -92.0 - 18.0 * arch_s
        leg_dir = _dir_pitch_x(leg_p)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(side, leg_dir, leg_dir, Vector((0.0, -0.2, -0.98)), _dir_pitch_x(leg_p + 28.0))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            a_el = math.radians(4.0 + 24.0 * arch_s)
            sh = _post_clav_sh(poser, side, Vector((0.0, -math.cos(a_el), math.sin(a_el))))
            reach = full_arm * 0.988
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.025), sh.y - reach * math.cos(a_el), max(0.042, sh.z + reach * math.sin(a_el)))), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.55, 0.25, -0.78)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=0.10,
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if z_min < 0.020:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()

    elif arch == "standing_hip_abduction":
        # Standing upright balancing cleanly on Right leg sweeping straight Left leg smoothly sideways out to 42 deg!
        arm_obj.location = Vector((-0.02 * u, 0.0, 0.004 * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, -1.5)
        poser.sync_deps()
        poser.solve_leg_ik("R", Vector((-0.115 * hs, 0.02, ank_z)), Vector((-0.06, -1.0, 0.08)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
        ab_r = math.radians(4.0 + 38.0 * u)
        th_l = Vector((math.sin(ab_r), 0.0, -math.cos(ab_r))).normalized()
        poser.solve_leg_fk("L", th_l, th_l, Vector((0.0, -1.0, 0.0)), Vector((0.0, -0.96, -0.25)))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.10 * hs), sh.y - 0.04 * hs, sh.z - 0.42 * hs)),
                Vector((s * 0.85, 0.45, -0.24)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.25,
            )

    elif arch == "standing_calf_wall_stretch":
        # Staggered forward lean palms FLUSH & STATIONARY on wall (Y=-0.586): rear R knee LOCKED STRAIGHT (<=12 deg), rear heel FLAT on floor, face clears wall!
        rear_ank_y = 0.275 * hs
        front_ank_y = -0.185 * hs
        hip_y = 0.074 * hs - 0.092 * hs * u
        pitch = 16.0 + 13.0 * u
        # Solve exact hip height so straight rear leg keeps knee straight (<=12 deg) & rear heel 100% flat!
        leg_len = poser.full_leg_reach("R") * 0.992
        dy_rear = rear_ank_y - hip_y
        hip_z_exact = ank_z + math.sqrt(max(0.25, leg_len * leg_len - dy_rear * dy_rear))
        poser.set_torso_chain(0.0, pitch, pitch, pitch, pitch, pitch * 0.45, 0.0)
        poser.sync_deps()
        hip_r0 = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, hip_y - hip_r0.y, hip_z_exact - hip_r0.z))
        poser.sync_deps()
        poser.solve_leg_ik("L", Vector((0.145 * hs, front_ank_y, ank_z)), Vector((0.08, -1.0, 0.14)), foot_dir_world=Vector((0.0, -1.0, 0.0)), preserve_foot_pitch=True)
        poser.solve_leg_ik("R", Vector((-0.145 * hs, rear_ank_y, ank_z)), Vector((-0.08, -1.0, 0.10)), foot_dir_world=Vector((0.0, -1.0, 0.0)), preserve_foot_pitch=True)
        poser.sync_deps()
        fixed_wall_z = 1.46 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.03), -0.588, fixed_wall_z)),
                Vector((s * 0.35, 0.85, -0.38)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                wrist_ext_deg=68.0,
                grip_curl=0.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )

    elif arch == "stretch_supine_floor":
        # Supine floor hamstring & glute stretch pulling one raised leg toward chest while opposite leg rests flat!
        poser.set_torso_chain(0.0, -90.0, -90.0, -88.0, -88.0, -82.0, -76.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.16 - pelv_pt.y, 0.13 - pelv_pt.z))
        poser.sync_deps()
        # Right leg rests straight along mat
        poser.solve_leg_fk("R", Vector((0.0, -0.99, 0.10)).normalized(), Vector((0.0, -0.996, 0.06)).normalized(), Vector((0.0, 0.0, 1.0)), Vector((0.0, -0.3, 0.95)))
        # Left leg lifts smoothly upward toward vertical/chest
        elev = math.radians(18.0 + 68.0 * u)
        th_l = Vector((0.0, -math.cos(elev), math.sin(elev))).normalized()
        poser.solve_leg_fk("L", th_l, th_l, Vector((0.0, math.sin(elev), math.cos(elev))), Vector((0.0, -math.cos(elev + 0.8), math.sin(elev + 0.8))).normalized())
        poser.sync_deps()
        hp_l = poser.bone_world_pt("thigh.L", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        thigh_mid = hp_l.lerp(kn_l, 0.72)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            targ = thigh_mid + Vector((s * 0.055, 0.0, 0.0))
            dv = targ - sh
            if dv.length > 0.54 * hs:
                targ = sh + dv.normalized() * (0.54 * hs)
            poser.solve_arm_ik(
                side, targ,
                Vector((s * 0.72, 0.35, -0.58)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.35,
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.018) > 0.004:
            arm_obj.location.z += (0.018 - z_min)
            poser.sync_deps()

    elif arch == "stretch_prone_quad":
        # Prone face-down quadriceps stretch: Right knee starts flexed 132 -> 158 deg with slight upper-back arch so R hand holds R ankle across ENTIRE rep!
        poser.set_torso_chain(0.0, 90.0, 84.0, 78.0, 72.0, 56.0, 44.0, spine_twist_deg=-14.0, axial_twist=True)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.08 - pelv_pt.y, 0.143 - pelv_pt.z))
        poser.sync_deps()
        poser.solve_leg_fk("L", Vector((0.0, 0.996, -0.06)).normalized(), Vector((0.0, 0.998, 0.04)).normalized(), Vector((0.0, 0.0, -1.0)), Vector((0.0, 0.95, -0.25)))
        # Right knee flexes 132 -> 158 deg toward glutes so R hand grips R ankle throughout u=0..1 (<10cm!)
        k_r = math.radians(132.0 + 26.0 * u)
        sh_r_d = Vector((0.0, math.cos(k_r), math.sin(k_r))).normalized()
        poser.solve_leg_fk("R", Vector((0.0, 0.996, -0.04)).normalized(), sh_r_d, Vector((0.0, 0.0, -1.0)), Vector((0.0, math.cos(k_r - 0.8), math.sin(k_r - 0.8))).normalized())
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        _solve_floor_hand_ik(poser, "L", Vector((0.04, sh_l.y - 0.34 * hs, 0.032)), Vector((0.75, 0.45, 0.45)).normalized(), fingers_y=-1.0)
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        ank_r = poser.bone_world_pt("foot.R", 0.0)
        t_r = _clamp_arm_target(sh_r, ank_r, full_arm * 1.04)
        poser.solve_arm_ik("R", t_r, Vector((-0.45, 0.55, 0.70)).normalized(), palm_dir_world=Vector((1.0, 0.0, 0.0)), grip_curl=0.45)

    elif arch == "stretch_seated_hip":
        # Continuous 90-90 Hip Switch seated on mat: rear floor palms placed further behind hips so wr_ext <= 76 deg!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        poser.set_torso_chain(0.0, -24.0, -28.0, -28.0, -28.0, -14.0, -6.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.14 - pelv_pt.y, (0.018 + 0.095 * hs) - pelv_pt.z))
        poser.sync_deps()
        roll_rad = math.radians(74.0 * sw)
        for side, s in (("L", 1.0), ("R", -1.0)):
            kn_x = s * 0.26 * hs + 0.18 * hs * math.sin(roll_rad)
            kn_z = 0.28 * hs - 0.16 * hs * abs(math.sin(roll_rad))
            kn_y = -0.34 * hs
            ank_x = kn_x - 0.34 * hs * math.sin(roll_rad) - s * 0.06 * hs * (1.0 - abs(sw))
            ank_z_s = max(0.065, kn_z - 0.12 * hs * math.cos(roll_rad))
            ank_y = -0.38 * hs - 0.14 * hs * s * sw
            poser.solve_leg_ik(
                side,
                Vector((ank_x, ank_y, ank_z_s)),
                Vector((kn_x, kn_y, kn_z + 0.35)).normalized(),
                foot_dir_world=Vector((-math.sin(roll_rad) * 0.6, -0.7, 0.2)).normalized(),
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.018) > 0.004:
            arm_obj.location.z += (0.018 - z_min)
            poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.09 * hs), sh_l.y + 0.24 * hs, 0.032)),
                Vector((s * 0.25, 0.92, 0.28)).normalized(),
                fingers_y=+1.0,
            )

    elif arch == "foam_roll_back_quad":
        # Supine upper-back foam rolling over rolling cylinder (chest flush atop Z=0.162m crest, true 0.50x cylinder roll, feet flush on mat!)
        roll_y = -0.10 * hs + 0.22 * hs * u
        poser.set_torso_chain(0.0, -96.0, -92.0, -86.0 - 8.0 * u, -84.0 - 10.0 * u, -72.0, -64.0)
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.06 + roll_y - ch_pt.y, (0.162 + 0.116 * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.16 * hs, -0.52 * hs, ank_z + 0.018)),
                Vector((s * 0.12, -0.30, 0.94)).normalized(),
                foot_dir_world=Vector((0.0, -1.0, 0.0)),
            )
        poser.sync_deps()
        hd = poser.bone_world_pt("head", 0.45)
        hd_b = poser.bone_world_basis("head")
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                hd + hd_b.col[0] * (s * 0.11 * hs) + hd_b.col[2] * 0.03,
                Vector((s * 0.85, -0.15, 0.48)).normalized(),
                palm_dir_world=-hd_b.col[0] * s,
                grip_curl=0.15,
            )
        # True no-slip half-speed cylinder roll!
        roller_y = 0.06 + 0.50 * roll_y
        prop_ctx["foam_roller_y"] = roller_y
        prop_ctx["foam_roller_rot_x"] = -roller_y / 0.072

    elif arch == "reverse_pec_deck":
        # Seated upright facing +Y chest pad FLUSH against pad (Y=0.186) & seat (Z=0.450), wider start grip X >= +-0.30 clearing rear tower!
        poser.set_torso_chain(180.0, 6.0, 6.0, 8.0, 8.0, 2.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.04 - pelv_pt.y, (0.450 + 0.102 * hs) - pelv_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.50)
        arm_obj.location.y += (0.186 - 0.130 * hs - 0.025 * (1.0 - hs)) - ch_pt.y
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sx = -s
            poser.solve_leg_ik(
                side,
                Vector((sx * 0.38 * hs, 0.16 * hs, ank_z)),
                Vector((sx * 0.72, 0.65, 0.25)).normalized(),
                foot_dir_world=Vector((sx * 0.10, 0.99, 0.0)),
            )
        poser.sync_deps()
        ang = math.radians(20.0 + 72.0 * u)  # Starts wide (|X| >= 0.305m) clearing Equip_PecDeck rear tower on both M & F!
        reach = full_arm * 0.962
        for side, s in (("L", 1.0), ("R", -1.0)):
            sx = -s
            sh = _post_clav_sh(poser, side, Vector((sx * math.sin(ang), math.cos(ang), 0.0)), protract_deg=2.0 * (1.0 - u) - 8.0 * u)
            hx = sx * max(0.305, abs(sh.x) + reach * math.sin(ang))
            hy = sh.y + reach * math.cos(ang)
            hz = sh.z - 0.020 * hs
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.975)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((sx * 0.72, -0.58, -0.36)).normalized(),
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                protract_deg=2.0 * (1.0 - u) - 8.0 * u,
            )

    elif arch == "dragon_flag":
        # Supine rigid full-body lever FLUSH on flat bench (Z=0.440) with anatomical gymnast toes (ankle >= 0 deg)!
        lever_p = -144.0 * (1.0 - u) + (-104.0) * u
        pelv_p = lever_p
        lum_p = max(-140.0, lever_p + 4.0 * u)
        poser.set_torso_chain(0.0, pelv_p, lum_p, max(-130.0, lever_p + 8.0), -90.0, -84.0, -76.0)
        leg_dir = _dir_pitch_x(-lever_p)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir,
                Vector((0.0, -math.cos(math.radians(lever_p)), math.sin(math.radians(-lever_p)))).normalized(),
                _dir_pitch_x(-lever_p + 28.0),
            )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        arm_obj.location = Vector((0.0, 0.36 - ch_pt.y, (0.440 + 0.120 * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.16, 0.54, 0.45)),
                Vector((s * 0.35, -0.55, 0.75)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.024,
            )

    elif arch == "bench_dip":
        # Palms FLUSH on transverse flat bench front edge (Z=0.44, 0cm slide, wr_ext <= 74 deg), crisp top lockout (~18 deg), heels FLUSH on floor!
        arm_obj.location = Vector((0.0, -0.02, -0.02))
        poser.set_torso_chain(0.0, -18.0, -14.0, -10.0, -6.0, -2.0, -1.5)
        poser.sync_deps()
        _post_clav_sh(poser, "L", Vector((0.0, 0.10, -0.99)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.10, -0.99)))
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        bench_top_z = 0.44
        target_sh_z = bench_top_z + 0.012 + (full_arm * 0.912 - 0.265 * hs * u)
        arm_obj.location = Vector((0.0, (0.010 - 0.030 * u) - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.145 * hs, -0.68 * hs, ank_z * 0.78)),
                Vector((s * 0.08, -0.95, 0.25)).normalized(),
                foot_dir_world=Vector((0.0, -0.56, 0.83)).normalized(),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.03), 0.068, bench_top_z + 0.012)),
                Vector((s * 0.24, 0.92, 0.28)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )

    elif arch == "single_leg_rdl":
        # Unilateral Single-Leg Dumbbell RDL: anatomical free ankle >= 0 deg + dumbbell hanging vertically under L shoulder!
        hinge = 4.0 + 72.0 * u
        arm_obj.location = Vector((0.0, 0.02, -0.025 * hs - 0.035 * hs * u))
        poser.set_torso_chain(0.0, hinge * 0.95, hinge, hinge, hinge, hinge * 0.80, hinge * 0.65)
        poser.sync_deps()
        poser.solve_leg_ik("R", Vector((-0.095 * hs, 0.02, ank_z)), Vector((-0.06, -1.0, 0.12)), foot_dir_world=Vector((0.0, -1.0, 0.0)))
        free_th_deg = -hinge * 0.95 - 12.0 * (1.0 - u)
        free_sh_deg = -hinge * 0.95 - 58.0 * (1.0 - u)
        poser.solve_leg_fk("L", _dir_pitch_x(free_th_deg), _dir_pitch_x(free_sh_deg), Vector((0.0, -0.2, -0.98)), _dir_pitch_x(free_sh_deg + 45.0))
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        ht_l = _clamp_arm_target(sh_l, Vector((sh_l.x + 0.115 * hs, sh_l.y - 0.135 * hs, max(0.24, sh_l.z - full_arm * 0.988))), full_arm * 0.996)
        poser.solve_arm_ik(
            "L",
            ht_l,
            Vector((0.25, 0.92, 0.25)).normalized(),
            bar_axis_world=Vector((1.0, 0.0, 0.0)),
            grip_curl=1.0,
        )
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((sh_r.x - 0.16 * hs, sh_r.y + 0.02 * hs, sh_r.z - 0.45 * hs)),
            Vector((-0.45, 0.85, 0.20)).normalized(),
            palm_dir_world=Vector((0.90, 0.40, 0.0)).normalized(),
            grip_curl=0.30,
        )

    elif arch == "med_ball_chest_pass":
        # Athletic stance explosive horizontal Medicine Ball Chest Pass to full ~16 deg lockout!
        arm_obj.location = Vector((0.0, -0.05 * hs * u, (-0.055 + 0.015 * u) * hs))
        poser.set_torso_chain(0.0, 12.0 - 4.0 * u, 14.0 - 4.0 * u, 14.0 - 4.0 * u, 14.0 - 4.0 * u, 6.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0, stagger_y=0.18 * hs)
        poser.sync_deps()
        _sh_l_mb = _post_clav_sh(poser, "L", Vector((0.0, -1.0, 0.0)))
        _sh_r_mb = _post_clav_sh(poser, "R", Vector((0.0, -1.0, 0.0)))
        sh_mid = 0.5 * (_sh_l_mb + _sh_r_mb)
        fwd_r = 0.28 * hs + (full_arm * 0.988 - 0.28 * hs) * u
        ball_c = Vector((0.0, sh_mid.y - fwd_r, sh_mid.z - 0.03 * hs))
        prop_ctx["med_ball_pos"] = ball_c
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, ball_c + Vector((s * 0.148, 0.0, 0.0)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.78, 0.45, -0.42)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.30,
            )

    elif arch == "incline_dumbbell_curl":
        # Seated reclined FLUSH on 38-deg incline backrest & seat, full ~16 deg long-head bottom stretch!
        recline = -52.0
        poser.set_torso_chain(0.0, -44.0, recline, recline, recline, -42.0, -34.0)
        poser.sync_deps()
        _seat_on_incline_backrest(arm_obj, poser, ch_offset=0.1255 * hs, pelv_y_target=-0.02, seat_z_target=0.464 + 0.122 * hs)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.315 * hs, -0.43 * hs, ank_z)),
                Vector((s * 0.48, -0.35, 0.85)).normalized(),
                foot_dir_world=Vector((s * 0.16, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.16, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        el_y = sh_l.y + 0.024 * hs
        el_z = sh_l.z - full_arm * 0.502
        theta = math.radians(6.0 + 118.0 * u)
        f_len = full_arm * 0.492
        hy = el_y - f_len * math.sin(theta)
        hz = el_z - f_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.140 * hs), hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.14, 0.42 * (1.0 - u) + 0.22 * u, -0.90)).normalized(),
                bar_axis_world=Vector((-s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "cossack_squat":
        # Continuous wide-stance lateral Cossack Squat: smooth foot pitch blend (zero 40.6 deg snap, 0mm seam, zero slide!)
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        dep = abs(sw)
        stance_x = 0.47 * hs
        arm_obj.location = Vector((0.26 * hs * sw, 0.19 * hs * dep, -0.08 * hs - 0.28 * hs * dep))
        poser.set_torso_chain(0.0, 12.0 * dep, 18.0 * dep, 20.0 * dep, 20.0 * dep, 8.0 * dep, 2.0 * dep)
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            # Smooth continuous trailing weight [0..1] (0 when weight-bearing, rises smoothly from 0 at sw==0 -> zero snap, <=1.4cm slide!)
            trail = max(0.0, -sw * sgn)
            toe_up = 0.15 * trail
            f_d = Vector((s * (0.30 - 0.04 * trail), -0.95 * (1.0 - 0.10 * trail), toe_up)).normalized()
            ank_pt = Vector((s * stance_x, 0.02, ank_z))
            k_pole = Vector((s * (0.40 - 0.22 * trail), -0.90, 0.14 + 0.34 * trail)).normalized()
            poser.solve_leg_ik(
                side, ank_pt, k_pole,
                foot_dir_world=f_d, toe_dir_world=f_d,
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((s * (sh_x_rest + 0.02), sh.y - 0.46 * hs * dep - 0.12 * hs * (1.0 - dep), sh.z - 0.08 * hs * dep - 0.44 * hs * (1.0 - dep))),
                Vector((s * 0.24, 0.45, -0.86)).normalized(),
                palm_dir_world=Vector((-s, 0.0, -0.15)).normalized(),
                grip_curl=0.25,
            )

    # =========================================================================
    # 7. TIER 4 DEDICATED EQUIPMENT & UNILATERAL ARCHETYPES (120..126)
    # =========================================================================
    elif arch == "dumbbell_dead_bug":
        # Continuous alternating supine Dumbbell Dead Bug: smooth start (<17cm step), straight arms!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        poser.set_torso_chain(0.0, -90.0, -90.0, -90.0, -90.0, -86.0, -84.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.06 - pelv_pt.y, 0.13 - pelv_pt.z))
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            ext_leg = max(0.0, sgn * sw)
            th_d = Vector((0.0, -0.96 * ext_leg, 0.98 * (1.0 - ext_leg) + 0.24 * ext_leg)).normalized()
            sh_d = Vector((0.0, -0.98, 0.18 * ext_leg)).normalized()
            poser.solve_leg_fk(side, th_d, sh_d, Vector((0.0, 0.0, 1.0)), Vector((0.0, -0.4, 0.92)))
            ext_arm = max(0.0, -sgn * sw) ** 1.15
            a_ang = math.radians(64.0 * ext_arm)
            sh = _post_clav_sh(poser, side, Vector((0.0, math.sin(a_ang), math.cos(a_ang))))
            reach = full_arm * 0.988
            hz_t = max(0.155, sh.z + reach * math.cos(a_ang))
            hand_t = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.045), sh.y + reach * math.sin(a_ang), hz_t)), full_arm * 0.996)
            pole = Vector((s * 0.35, -0.55 * (1.0 - ext_arm), -0.76 * (1.0 - ext_arm) - 0.35 * ext_arm)).normalized()
            poser.solve_arm_ik(
                side, hand_t, pole,
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )
        z_min = _body_min_z(body)
        if z_min < 0.020:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()

    elif arch == "dumbbell_rdl":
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.18, -0.98)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.18, -0.98)))
        db_y = (sh_l.y - 0.195 * hs) * (1.0 - u) + (sh_l.y - 0.095 * hs) * u
        db_z = max(0.24, sh_l.z - full_arm * 0.992)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.085 * hs), db_y, db_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.22, 0.95, 0.18)),
                palm_dir_world=Vector((0.0, 1.0, 0.0)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "bulgarian_split_squat":
        # Rear-Foot-Elevated Bulgarian Split Squat: rear Right instep FLUSH atop Z=0.44 bench!
        pelvis_z_off = (-0.07 - 0.30 * u) * hs
        arm_obj.location = Vector((0.0, -0.02 * hs, pelvis_z_off))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=8.0 + 7.0 * u,
            spine_lo_pitch=9.0 + 8.0 * u,
            spine_hi_pitch=9.0 + 8.0 * u,
            chest_pitch=8.0 + 7.0 * u,
            neck_pitch=3.0,
            head_pitch=0.0,
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.34 * hs, ank_z)),
            Vector((0.10, -1.0, 0.10)).normalized(),
            foot_dir_world=Vector((0.06, -0.998, 0.0)),
            toe_dir_world=Vector((0.06, -0.998, 0.0)),
        )
        # Rear Right instep resting FLUSH atop Z=0.44 bench (eliminating 5.8-6.3cm gap!)
        poser.solve_leg_ik(
            "R",
            Vector((-0.145 * hs, 0.44, 0.440 + 0.056 * hs)),
            Vector((-0.10, -0.92, -0.38)).normalized(),
            foot_dir_world=Vector((0.0, 0.985, -0.17)).normalized(),
            toe_dir_world=Vector((0.0, 0.995, -0.08)).normalized(),
            foot_up_world=Vector((0.0, 0.17, 0.985)).normalized(),
            preserve_foot_pitch=True,
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.120 * hs), sh.y - 0.02, sh.z - full_arm * 0.988)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.22, 0.94, -0.22)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "single_leg_glute_bridge":
        # Ground back onto Z=0.018 mat BEFORE solving legs so Female planted Left foot sits flush on mat!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-90.0 - 40.0 * u,
            spine_lo_pitch=-90.0 - 34.0 * u,
            spine_hi_pitch=-90.0 - 22.0 * u,
            chest_pitch=-90.0 - 3.0 * u,
            neck_pitch=-86.0,
            head_pitch=-78.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.55)
        arm_obj.location = Vector((0.0, 0.42 * hs - ch_pt.y, (0.018 + 0.129 * hs) - ch_pt.z))
        poser.sync_deps()
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.44 * hs, ank_z + 0.018)),
            Vector((0.14, -0.30, 0.94)).normalized(),
            foot_dir_world=Vector((0.08, -0.99, 0.0)),
            toe_dir_world=Vector((0.08, -0.99, 0.0)),
        )
        leg_el = math.radians(38.0 + 18.0 * u)
        r_dir = Vector((-0.03, -math.cos(leg_el), math.sin(leg_el))).normalized()
        poser.solve_leg_fk(
            "R",
            thigh_dir=r_dir,
            shin_dir=r_dir,
            knee_fwd_hint=Vector((0.0, math.sin(leg_el), math.cos(leg_el))).normalized(),
            foot_dir=Vector((0.0, -math.cos(leg_el + 0.35), math.sin(leg_el + 0.35))).normalized(),
        )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.14 * hs), sh_l.y - 0.50 * hs, 0.032)),
                Vector((s * 0.65, 0.55, 0.45)).normalized(),
                fingers_y=-1.0,
            )

    elif arch == "single_leg_calf_raise":
        # Unilateral Standing Calf Raise: anatomical tucked Right ankle (>= 0 deg), clamped L DB arm (0mm miss)!
        _fb = arm_obj.data.bones["foot.L"]
        foot_len = (_fb.tail_local - _fb.head_local).length
        ball_y = -0.070
        ball_z = 0.1445 * (1.0 - u) + 0.132 * u
        foot_ang = math.radians(-16.0 + 64.0 * u)
        ankle_y = ball_y + foot_len * math.cos(foot_ang)
        ankle_z = ball_z + foot_len * math.sin(foot_ang)
        arm_obj.location = Vector((0.0, ankle_y - 0.02, ankle_z - ank_z))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, 0.0)
        poser.sync_deps()
        ball_pt = Vector((0.105 * hs, ball_y, ball_z))
        ank_pt = Vector((0.105 * hs, ankle_y, ankle_z))
        f_dir = (ball_pt - ank_pt).normalized()
        poser.solve_leg_ik(
            "L",
            ank_pt,
            Vector((0.06, -1.0, 0.05)),
            foot_dir_world=f_dir,
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
            foot_up_world=Vector((0.0, 0.0, 1.0)),
            preserve_foot_pitch=True,
        )
        poser.solve_leg_fk(
            "R",
            thigh_dir=_dir_pitch_x(16.0, -4.0),
            shin_dir=_dir_pitch_x(-68.0, -2.0),
            knee_fwd_hint=Vector((-0.05, -0.98, 0.18)).normalized(),
            foot_dir=_dir_pitch_x(-68.0 + 38.0, -2.0),
        )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        ht_l = _clamp_arm_target(sh_l, Vector((sh_x_rest + 0.095 * hs, sh_l.y - 0.02, sh_l.z - full_arm * 0.988)), full_arm * 0.996)
        poser.solve_arm_ik(
            "L",
            ht_l,
            Vector((0.18, 0.95, -0.22)).normalized(),
            palm_dir_world=Vector((-1.0, 0.0, 0.0)),
            bar_axis_world=Vector((0.0, 1.0, 0.0)),
            grip_curl=1.0,
        )
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((-(sh_x_rest + 0.165 * hs), sh_r.y - 0.04, sh_r.z - 0.44 * hs)),
            Vector((-0.55, 0.78, -0.28)).normalized(),
            palm_dir_world=Vector((0.88, 0.45, 0.0)).normalized(),
            grip_curl=0.25,
        )

    elif arch == "deficit_parallettes_pushup":
        # Deep-ROM Deficit Parallettes Push-Up: straight ~18 deg top lockout on BOTH M & F, FIXED toes (zero slide!), hands locked on parallettes!
        p_z = 0.145
        p_x = 0.28
        p_y = -0.34
        top_p = 65.8 - 8.5 * (1.0 - hs)
        torso_pitch = top_p + (85.5 - top_p) * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=torso_pitch - 14.0,
            head_pitch=torso_pitch - 24.0,
        )
        leg_r = math.radians(torso_pitch - 2.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, knee_hint,
                foot_dir=Vector((0.0, -0.26, -0.96)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        # Pin toes at fixed world position so feet NEVER slide across u=0..1 while chest dips smoothly below handles!
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, (p_y + 1.16 * hs) - ball_cur.y, 0.044 - ball_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * p_x, p_y, p_z + 0.006)),
                Vector((s * 0.58, 0.72, 0.38)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=18.0,
                pin_grip=True,
                grip_palm_offset=0.028,
            )

    elif arch == "band_leg_curl":
        # Prone Band Leg Curl on gym mat: ankle cuffs centered snugly around ankles (<= 10mm gap)!
        poser.set_torso_chain(0.0, 90.0, 88.0, 84.0, 80.0, 62.0, 48.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.30)
        arm_obj.location = Vector((0.0, -0.04 - pelv_pt.y, 0.145 - pelv_pt.z))
        poser.sync_deps()
        curl_deg = 10.0 + 102.0 * u
        cr = math.radians(curl_deg)
        th_d = Vector((0.0, 0.996, -0.09)).normalized()
        sh_d = Vector((0.0, math.cos(cr), math.sin(cr))).normalized()
        f_d = Vector((0.0, math.cos(cr - 0.55), math.sin(cr - 0.55))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=th_d,
                shin_dir=sh_d,
                knee_fwd_hint=Vector((0.0, 0.0, -1.0)),
                foot_dir=f_d,
                toe_dir=f_d,
                foot_up=Vector((0.0, -math.sin(cr), math.cos(cr))).normalized(),
            )
        poser.sync_deps()
        z_min = _body_min_z(body)
        if abs(z_min - 0.020) > 0.004:
            arm_obj.location.z += (0.020 - z_min)
            poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * 0.12 * hs, sh_l.y - 0.34 * hs, 0.032)),
                Vector((s * 0.82, 0.38, 0.42)).normalized(),
                fingers_y=-1.0,
            )
        poser.sync_deps()
        ak_l = poser.bone_world_pt("foot.L", 0.0)
        ak_r = poser.bone_world_pt("foot.R", 0.0)
        prop_ctx["ankle_band_pts"] = (ak_l, ak_r)

    # =========================================================================
    # 7. WAVE B — 33 MULTI-VARIANT SPECIALIST ARCHETYPES (127..159)
    # =========================================================================
    elif arch == "hip_adduction":
        # Opposite of hip_abduction: inner thigh pads (inward=True), thighs start WIDE and squeeze INWARD!
        u_wide = 1.0 - u
        poser.set_torso_chain(0.0, -8.0, -10.0, -10.0, -10.0, -3.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.18 - pelv_pt.y, (0.464 + 0.101 * hs) - pelv_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.50)
        arm_obj.location.y += (0.366 - 0.118 * hs) - ch_pt.y
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ank_w = Vector((s * (0.145 + 0.205 * u_wide) * hs, -0.36 * hs, 0.26))
            k_pole = Vector((s * (0.20 + 0.85 * u_wide), -0.92, 0.32)).normalized()
            poser.solve_leg_ik(side, ank_w, k_pole, foot_dir_world=Vector((s * (0.1 + 0.4 * u_wide), -0.95, 0.0)))
            poser.solve_arm_ik(
                side,
                Vector((s * 0.265, 0.12, 0.50)),
                Vector((s * 0.56, 0.58, -0.58)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
            )
        poser.sync_deps()
        prop_ctx["hip_pads_inward"] = True
        prop_ctx["hip_pads_pts"] = (
            poser.bone_world_pt("thigh.L", 0.0),
            poser.bone_world_pt("thigh.R", 0.0),
            poser.bone_world_pt("shin.L", 0.0),
            poser.bone_world_pt("shin.R", 0.0),
            poser.bone_world_pt("foot.L", 0.0),
            poser.bone_world_pt("foot.R", 0.0),
            poser.bone_world_pt("toes.L", 0.5),
            poser.bone_world_pt("toes.R", 0.5),
            ank_z + 0.016,
        )

    elif arch == "standing_hip_adduction":
        # Standing on R leg; straight L leg starts abducted out and sweeps INWARD across midline ahead of R shin!
        arm_obj.location = Vector((-0.05 * hs, 0.02, -0.014 * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, -1.0)
        poser.sync_deps()
        poser.solve_leg_ik(
            "R",
            Vector((-0.105 * hs, 0.02, ank_z)),
            Vector((-0.08, -0.98, 0.18)).normalized(),
            foot_dir_world=Vector((-0.06, -0.998, 0.0)),
        )
        # Sweep L ankle smoothly from abducted (+0.48*hs) inward across midline (-0.12*hs), cleanly anterior (-0.16*hs) to R shin!
        hp_l = poser.bone_world_pt("thigh.L", 0.0)
        leg_len = poser.full_leg_reach("L") * 0.96
        lat_ang = math.radians(34.0 * (1.0 - u) - 16.0 * u)
        fwd_off = -0.08 * hs - 0.12 * hs * u
        lx = hp_l.x + leg_len * math.sin(lat_ang)
        lz = max(ank_z + 0.04, hp_l.z - leg_len * math.cos(lat_ang))
        poser.solve_leg_ik(
            "L",
            Vector((lx, fwd_off, lz)),
            Vector((0.12, -0.98, 0.14)).normalized(),
            foot_dir_world=Vector((0.0, -0.96, -0.28)).normalized(),
            preserve_foot_pitch=True,
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((sh.x + s * 0.06 * hs, sh.y - 0.06 * hs, sh.z - 0.42 * hs)),
                Vector((s * 0.72, 0.62, -0.32)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.30,
            )

    elif arch == "internal_rotation":
        # Standing sideways to mid-height cable tower (at -X), NEAR arm (R) elbow pinned at 90 deg rotating forearm INWARD across abdomen!
        arm_obj.location = Vector((0.0, 0.005 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 1.5, 1.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        el_r = Vector((sh_r.x - 0.025 * hs, sh_r.y - 0.030 * hs, sh_r.z - 0.265 * hs))
        # Start externally rotated outward toward cable (-X: -62 deg) -> pull INWARD across midline (+24 deg)!
        rot_ang = math.radians(-62.0 * (1.0 - u) + 24.0 * u)
        f_len = 0.285 * hs
        hand_r = Vector((
            el_r.x + f_len * math.sin(rot_ang),
            el_r.y - f_len * math.cos(rot_ang),
            el_r.z + 0.015 * hs,
        ))
        poser.solve_arm_ik(
            "R",
            hand_r,
            Vector((-0.05, 0.25, -0.96)).normalized(),
            palm_dir_world=Vector((math.cos(rot_ang), math.sin(rot_ang), 0.0)).normalized(),
            grip_curl=1.0,
            protract_deg=-5.0 * (1.0 - u) + 5.0 * u,
        )
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        poser.solve_arm_ik(
            "L",
            Vector((sh_l.x + 0.06 * hs, sh_l.y - 0.04 * hs, sh_l.z - 0.56 * hs)),
            Vector((0.38, 0.90, -0.18)).normalized(),
            palm_dir_world=Vector((-0.88, 0.45, 0.0)).normalized(),
            grip_curl=0.30,
        )
        prop_ctx["single_cable_hand"] = "R"

    elif arch == "low_cable_crossover":
        # Low-to-High Cable Fly (upper chest): arms sweep from wide beside hips UP & INWARD to upper sternum, cleanly ahead of low pulley lines!
        arm_obj.location = Vector((0.0, -0.24 * hs, (-0.040 - 0.006 * u_mid) * hs))
        poser.set_torso_chain(0.0, 8.0, 10.0, 11.0 + 1.5 * ecc_dir, 11.0 + 1.5 * ecc_dir, 5.0, 1.0)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=-0.22 * hs, ankle_z=ank_z, toe_out_deg=8.0, stagger_y=0.20 * hs)
        poser.sync_deps()
        reach = full_arm * (0.955 + 0.032 * (u ** 1.8))
        ang = math.radians(62.0 * (1.0 - u) - 8.0 * u)
        elev = math.radians(-38.0 * (1.0 - u) + 12.0 * u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            r_horiz = reach * math.cos(elev)
            sh = _post_clav_sh(poser, side, Vector((s * math.cos(elev) * math.sin(ang), -math.cos(elev) * math.cos(ang), math.sin(elev))), protract_deg=-5.0 * (1.0 - u) + 7.0 * u)
            hx = s * (abs(sh.x) + r_horiz * math.sin(ang))
            hy = sh.y - r_horiz * math.cos(ang) * (0.98 + 0.05 * (u ** 1.8)) - 0.035 * hs * u
            hz = sh.z + reach * math.sin(elev)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.992)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.90, -0.15 - 0.30 * u, -0.35 * (1.0 - u) - 0.24 * u)).normalized(),
                palm_dir_world=Vector((-s * (0.45 + 0.35 * u), -0.45 * (1.0 - u) - 0.15 * u, 0.72)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=0.0,
                protract_deg=-5.0 * (1.0 - u) + 7.0 * u,
            )

    elif arch == "cable_lift_low_to_high":
        # Low-to-High Cable Lift: diagonal rotational chop from LOW cable (-X, Z=0.30) UP & ACROSS to HIGH right!
        body_x = 0.22
        body_y = 0.14
        arm_obj.location = Vector((body_x, body_y, -0.05 * (1.0 - u) - 0.02 * u))
        pelv_yaw = -26.0 + 52.0 * u
        torso_twist = -22.0 + 48.0 * u
        poser.set_torso_chain(
            yaw_deg=pelv_yaw,
            pelvis_pitch=14.0 * (1.0 - u) + 4.0 * u,
            spine_lo_pitch=16.0 * (1.0 - u) + 5.0 * u,
            spine_hi_pitch=16.0 * (1.0 - u) + 5.0 * u,
            chest_pitch=16.0 * (1.0 - u) + 5.0 * u,
            neck_pitch=8.0 * (1.0 - u) + 2.0 * u,
            head_pitch=2.0,
            spine_twist_deg=torso_twist,
        )
        _pin_standing_feet(
            poser, stance_half_x=0.22 * hs, ankle_y=body_y + 0.02, ankle_z=ank_z,
            toe_out_deg=14.0, yaw_deg=0.0, body_offset_x=body_x,
        )
        poser.sync_deps()
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = Vector((ch_b.col[2].x, ch_b.col[2].y, 0.0)).normalized()
        elev_ang = math.radians(-42.0 * (1.0 - u) + 18.0 * u)
        arm_wc = (ch_fwd * math.cos(elev_ang) + Vector((0.0, 0.0, math.sin(elev_ang)))).normalized()
        sh_l_w = _post_clav_sh(poser, "L", arm_wc)
        sh_r_w = _post_clav_sh(poser, "R", arm_wc)
        sh_mid = 0.5 * (sh_l_w + sh_r_w)
        arc_r = full_arm * 0.990
        grip_c = sh_mid + ch_fwd * (arc_r * math.cos(elev_ang)) + Vector((0.0, 0.0, arc_r * math.sin(elev_ang)))
        pulley_ref = prop_ctx.get("pulley_pt", Vector((-0.72, -0.36, 0.30)))
        pull_vec = (pulley_ref - grip_c).normalized()
        h_ax = Vector((0.0, 0.0, 1.0)) - pull_vec * pull_vec.z
        h_ax = h_ax.normalized() if h_ax.length > 0.2 else Vector((0.0, 1.0, 0.0))
        cable_handle_axis = h_ax
        poser.solve_arm_ik(
            "L", _clamp_arm_target(sh_l_w, grip_c - h_ax * 0.032, full_arm * 0.996), Vector((0.54, 0.24, -0.81)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )
        poser.solve_arm_ik(
            "R", _clamp_arm_target(sh_r_w, grip_c + h_ax * 0.036, full_arm * 0.996), Vector((-0.65, -0.45, -0.60)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, pin_grip=True, grip_palm_offset=0.026,
        )

    elif arch == "pallof_press":
        # Anti-rotation Cable Pallof Press: athletic half-squat sideways to mid cable (-X), pressing hands straight forward to full ~18 deg lockout!
        arm_obj.location = Vector((0.14, 0.06, -0.075 * hs))
        poser.set_torso_chain(0.0, 8.0, 10.0, 10.0, 10.0, 4.0, -1.0)
        _pin_standing_feet(poser, stance_half_x=0.22 * hs, ankle_y=0.06, ankle_z=ank_z, toe_out_deg=10.0, body_offset_x=0.14)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -1.0, 0.0)), protract_deg=6.0 * u)
        sh_r = _post_clav_sh(poser, "R", Vector((0.0, -1.0, 0.0)), protract_deg=6.0 * u)
        sh_mid = 0.5 * (sh_l + sh_r)
        reach_y = 0.23 * hs + (full_arm * 1.015 - 0.23 * hs) * u
        grip_c = Vector((sh_mid.x, sh_mid.y - reach_y, sh_mid.z - 0.05 * hs))
        h_ax = Vector((0.0, 0.0, 1.0))
        cable_handle_axis = h_ax
        poser.solve_arm_ik(
            "L", _clamp_arm_target(sh_l, grip_c + Vector((0.028, 0.015, 0.026)), full_arm * 1.045),
            Vector((0.78, 0.35, -0.52)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, protract_deg=6.0 * u,
        )
        poser.solve_arm_ik(
            "R", _clamp_arm_target(sh_r, grip_c + Vector((-0.024, 0.0, -0.024)), full_arm * 1.045),
            Vector((-0.68, 0.45, -0.58)).normalized(),
            bar_axis_world=-h_ax, grip_curl=1.0, protract_deg=6.0 * u,
        )

    elif arch == "reverse_wrist_curl":
        # Pronated (palms-DOWN) forearm-extensor wrist curl cleanly over front of knees!
        poser.set_torso_chain(0.0, 28.0, 36.0, 38.0, 38.0, 18.0, 6.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, -0.34 - pelv_pt.y, (0.440 + 0.096 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.74 * hs, ank_z)),
                Vector((s * 0.15, -0.94, 0.30)),
                foot_dir_world=Vector((s * 0.06, -0.99, 0.0)),
            )
        poser.sync_deps()
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = _clamp_arm_target(sh, Vector((s * 0.165 * hs, kn_l.y - 0.112 * hs, kn_l.z + 0.122 * hs)), full_arm * 1.02)
            poser.solve_arm_ik(
                side,
                hand_t,
                Vector((s * 0.22, 0.35, -0.91)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),  # PRONATED: palms facing DOWN (-Z)!
                grip_curl=1.0,
                wrist_ext_deg=-24.0 + 70.0 * u,
            )

    elif arch == "tibialis_raise":
        # Wall-supported Tibialis Anterior Raise: back/glutes flush on rear wall (front face Y=+0.305), head/shoulders clear, heels pinned ahead, toes lifting UP!
        poser.set_torso_chain(0.0, -14.0, -14.0, -13.0, -12.0, 4.0, 8.0)
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        arm_obj.location = Vector((0.0, (0.305 - 0.148 * hs) - ch_pt.y, -0.055 * hs))
        poser.sync_deps()
        dorsi_f = Vector((0.0, -0.866 - 0.130 * u, -0.500 + 0.720 * u)).normalized()
        dorsi_t = Vector((0.0, -1.0 + 0.04 * u, 0.34 * u)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.155 * hs, -0.26 * hs, ank_z)),
                Vector((s * 0.08, -0.98, 0.18)).normalized(),
                foot_dir_world=dorsi_f,
                toe_dir_world=dorsi_t,
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((sh.x + s * 0.055 * hs, sh.y - 0.18 * hs, sh.z - full_arm * 0.88)),
                Vector((s * 0.38, -0.55, -0.74)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.25,
            )

    elif arch == "chinup_supinated":
        # Supinated underhand Chin-Up: shoulder-width grip, palms facing athlete (+Y), elbows tracking forward!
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
            sh_p = -38.0 - 16.0 * u
            poser.solve_leg_fk(
                side,
                thigh_dir=_dir_pitch_x(6.0 + 8.0 * u, s * 2.0),
                shin_dir=_dir_pitch_x(sh_p, s * 1.0),
                knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
                foot_dir=_dir_pitch_x(sh_p + 44.0),
                toe_dir=_dir_pitch_x(sh_p + 44.0),
                foot_up=Vector((0.0, -0.4, 0.9)),
            )
        poser.sync_deps()
        grip_x = max(0.195, sh_x_rest + 0.025)
        _sh_l_cu = _post_clav_sh(poser, "L", Vector((0.06, 0.0, 0.99)), shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u)
        _sh_r_cu = _post_clav_sh(poser, "R", Vector((-0.06, 0.0, 0.99)), shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u)
        sh_cur = 0.5 * (_sh_l_cu + _sh_r_cu)
        _dx_cu = max(0.0, grip_x - abs(_sh_l_cu.x))
        target_sh_y = 0.085 + 0.105 * u
        hang_drop = math.sqrt(max(0.04, (full_arm * 0.992) ** 2 - _dx_cu * _dx_cu - 0.085 * 0.085))
        pull_rise = max(0.32 * hs, hang_drop - 0.135 * hs)
        target_sh_z = bar_z - (hang_drop - pull_rise * u)
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.30, -0.88, -0.36)).normalized(),
                bar_axis_world=Vector((-s, 0.0, 0.0)),  # SUPINATED UNDERHAND: palms facing athlete (+Y)!
                grip_curl=1.0,
                shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "supinated_inverted_row":
        # Underhand Supinated Inverted Row: fixed heels, straight-arm bottom hang, shoulder-width supinated grip, elbows tucked along ribs, head clears bar!
        bar_z = float(prop_ctx.get("bar_z", 1.14))
        heel_y_fixed = -1.11 * hs
        heel_z_fixed = 0.146
        start_deg = 22.4 + 31.0 * max(0.0, 1.0 - hs)
        end_deg = 33.4 + 20.0 * max(0.0, 1.0 - hs)
        plank_deg = start_deg + (end_deg - start_deg) * u
        torso_p = -(90.0 - plank_deg)
        leg_pitch_fwd = -torso_p
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_p,
            spine_lo_pitch=torso_p,
            spine_hi_pitch=torso_p,
            chest_pitch=torso_p,
            neck_pitch=torso_p + 25.0,
            head_pitch=torso_p + 44.0,
        )
        leg_dir = _dir_pitch_x(leg_pitch_fwd)
        rad_lp = math.radians(leg_pitch_fwd)
        knee_up = Vector((0.0, -math.cos(rad_lp), math.sin(rad_lp))).normalized()
        foot_world_dir = Vector((0.0, -0.45, 0.89)).normalized()
        foot_world_up = Vector((0.0, 0.89, 0.45)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, thigh_dir=leg_dir, shin_dir=leg_dir, knee_fwd_hint=knee_up,
                foot_dir=foot_world_dir, toe_dir=foot_world_dir, foot_up=foot_world_up,
            )
        poser.sync_deps()
        foot_cur = 0.5 * (poser.bone_world_pt("foot.L", 0.5) + poser.bone_world_pt("foot.R", 0.5))
        arm_obj.location = Vector((0.0, heel_y_fixed - foot_cur.y, heel_z_fixed - foot_cur.z))
        poser.sync_deps()
        grip_x = max(0.205, sh_x_rest + 0.035)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * grip_x, 0.0, bar_z)),
                Vector((s * 0.24, -0.45, -0.86)).normalized(),
                bar_axis_world=Vector((-s, 0.0, 0.0)),  # SUPINATED UNDERHAND grip!
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "supinated_band_pull_apart":
        # Underhand (palms-UP) external-rotation Band Pull-Apart!
        arm_obj.location = Vector((0.0, 0.01, (-0.015 - 0.003 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0 - 2.0 * u, 2.0 - 4.0 * u, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=8.0)
        poser.sync_deps()
        az = math.radians(10.0 + 46.0 * u)
        reach = full_arm * 0.988
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((s * math.sin(az), -math.cos(az), 0.0)), protract_deg=6.0 * (1.0 - u) - 10.0 * u)
            hx = s * (abs(sh.x) + reach * math.sin(az))
            hy = sh.y - reach * math.cos(az)
            hz = sh.z - 0.025 * hs
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.18, 0.25, -0.95)).normalized(),
                palm_dir_world=Vector((0.0, 0.0, 1.0)),  # SUPINATED palms-UP!
                grip_curl=0.95,
                protract_deg=6.0 * (1.0 - u) - 10.0 * u,
            )
        prop_ctx["band_fwd_dir"] = Vector((0.0, -1.0, 0.22)).normalized()

    elif arch == "close_grip_bench_press":
        # Eccentric-first Close-Grip Barbell Bench Press (triceps bias: shoulder-width hands, tucked elbows)!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-86.0,
            spine_lo_pitch=-89.0,
            spine_hi_pitch=-92.0,
            chest_pitch=-93.0,
            neck_pitch=-90.0,
            head_pitch=-90.0,
        )
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.5)
        pelv_pt = poser.bone_world_pt("pelvis", 0.5)
        arm_obj.location = Vector((0.0, 0.04 - 0.5 * (ch_pt.y + pelv_pt.y), (0.440 + 0.121 * hs) - ch_pt.z))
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
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        bar_y = sh_l.y - 0.115 * hs * u - 0.03 * hs
        bar_z = sh_l.z + 0.205 * hs + (full_arm * 0.988 - 0.205 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * max(0.155 * hs, sh_x_rest + 0.015 * hs)
            ht = _clamp_arm_target(sh, Vector((hx, bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.30, -0.78, -0.55)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "close_grip_parallettes_pushup":
        # Close-Grip Parallettes Push-Up: narrow handle spacing (0.34m -> X=+-0.17m), straight ~18 deg top lockout, elbows tucked tight to ribs!
        p_z = 0.145
        p_x = 0.17
        p_y = -0.34
        top_p = 65.4 - 10.5 * (1.0 - hs)
        torso_pitch = top_p + (84.5 - top_p) * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=torso_pitch - 14.0,
            head_pitch=torso_pitch - 24.0,
        )
        leg_r = math.radians(torso_pitch - 2.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, knee_hint,
                foot_dir=Vector((0.0, -0.26, -0.96)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, (p_y + 1.16 * hs) - ball_cur.y, 0.044 - ball_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * p_x, p_y, p_z + 0.006)),
                Vector((s * 0.24, 0.88, 0.40)).normalized(),
                bar_axis_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=18.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "incline_pushup":
        # Eccentric-first Incline Bench Push-Up: crisp ~19 deg straight-arm lockout on BOTH M & F, hands stationary on front transverse bench top (Y=-0.35, Z=0.440)!
        top_p = 50.8 - 18.0 * (1.0 - hs)
        torso_pitch = top_p + (68.0 - top_p) * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=torso_pitch - 14.0,
            head_pitch=torso_pitch - 22.0,
        )
        leg_r = math.radians(torso_pitch - 1.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, knee_hint,
                foot_dir=Vector((0.0, -0.45, -0.89)).normalized(),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.76 * hs - ball_cur.y, 0.044 - ball_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.08 * hs), -0.35, 0.440 + 0.022)),
                Vector((s * 0.62, 0.65, 0.44)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )

    elif arch == "decline_pushup":
        # Eccentric-first Decline Feet-Elevated Push-Up: toes elevated on rear transverse bench (Y=+0.66, Z=0.440), palms pinned on floor!
        torso_pitch = 94.0 + 16.0 * u
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=torso_pitch - 16.0,
            head_pitch=torso_pitch - 26.0,
        )
        leg_r = math.radians(torso_pitch - 2.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, knee_hint,
                foot_dir=Vector((0.0, -0.05, -0.998)).normalized(),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.64 - ball_cur.y, (0.440 + 0.036) - ball_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.085 * hs), -0.54 * hs, 0.024)),
                Vector((s * 0.64, 0.64, 0.42)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )

    elif arch == "reverse_curl":
        # Pronated Overhand Reverse Barbell Curl (brachioradialis + forearms): knuckles facing up/forward, cleanly clearing thighs!
        arm_obj.location = Vector((0.0, 0.01 + 0.006 * hs * ecc_dir, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 2.0 * u + 1.2 * ecc_dir, 2.0 * u + 1.2 * ecc_dir, 1.0 * u, 0.5 * ecc_dir, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.145 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        theta = math.radians(14.0 + 122.0 * u)
        ua_len = full_arm * 0.502
        fore_len = full_arm * 0.492
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, -0.30, -0.95)))
            el_y = sh.y - 0.120 * hs - 0.010 * hs * u
            el_z = sh.z - ua_len * 0.985
            hx = s * (sh_x_rest + 0.065 * hs)
            hy = el_y - fore_len * math.sin(theta)
            hz = el_z - fore_len * math.cos(theta)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.14, 0.36 * (1.0 - u) + 0.18 * u, -0.92)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),  # PRONATED OVERHAND grip!
                grip_curl=1.0,
            )

    elif arch == "reverse_grip_pushdown":
        # Supinated Underhand Cable Triceps Pushdown: palms facing UP/FORWARD (+Z/-X) pushing to crisp lockout!
        body_x = 0.10
        poser.set_torso_chain(
            yaw_deg=-90.0,
            pelvis_pitch=6.0 + 1.4 * ecc_dir,
            spine_lo_pitch=8.0 + 1.5 * ecc_dir,
            spine_hi_pitch=10.0,
            chest_pitch=10.0 + 1.5 * ecc_dir,
            neck_pitch=5.0,
            head_pitch=-1.5,
        )
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((body_x + 0.006 * hs * ecc_dir, -pelv_pt.y, (-0.024 - 0.005 * u_mid) * hs))
        _pin_standing_feet(
            poser, stance_half_x=0.155 * hs, ankle_y=0.02, ankle_z=ank_z,
            toe_out_deg=6.0, yaw_deg=-90.0, stagger_y=0.08 * hs, body_offset_x=body_x,
        )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        theta = math.radians(122.0 - 118.0 * u)
        elbow_x = sh_l.x - 0.075 * hs
        elbow_z = sh_l.z - 0.275 * hs
        fore_len = 0.340 * hs
        hx = elbow_x - fore_len * math.sin(theta)
        hz = elbow_z - fore_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * max(0.145, sh_x_rest - 0.015)
            pole = Vector((0.96, -s * 0.16, -0.18)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                bar_axis_world=Vector((0.0, s, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "sumo_deadlift":
        # Sumo Barbell Deadlift: wide stance (0.37*hs), toes flared 32 deg, upright torso, narrow inside-knees grip, zero foot lift at lockout!
        hinge = 44.0 * (1.0 - u) + 3.0 * u
        arm_obj.location = Vector((0.0, 0.18 * hs * (1.0 - u), (-0.310 * (1.0 - u) - 0.068 * u - 0.02 * u_mid) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.90,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.65,
            head_pitch=hinge * 0.45,
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            toe_rad = math.radians(32.0)
            f_dir = Vector((s * math.sin(toe_rad), -math.cos(toe_rad), 0.0)).normalized()
            poser.solve_leg_ik(
                side,
                Vector((s * 0.37 * hs, 0.04, ank_z)),
                Vector((s * 0.62, -0.76, 0.18)).normalized(),
                foot_dir_world=f_dir,
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15, -0.98)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.15, -0.98)))
        bar_z = max(0.165, sh_l.z - full_arm * 0.992)
        bar_y = (sh_l.y - 0.08 * hs) * (1.0 - u) + (sh_l.y - 0.175 * hs) * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * max(0.135 * hs, sh_x_rest - 0.025 * hs), bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.22, 0.95, 0.18)),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "trap_bar_deadlift":
        # Hex/Trap Bar Deadlift: standing inside hex cage gripping raised neutral side handles (X=+-0.32m, Y=0)!
        hinge = 44.0 * (1.0 - u) + 3.0 * u
        arm_obj.location = Vector((0.0, 0.14 * hs * (1.0 - u), (-0.300 * (1.0 - u) - 0.02 * u_mid) * hs))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.90,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.68,
            head_pitch=hinge * 0.48,
        )
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.0, ankle_z=ank_z, toe_out_deg=10.0)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, -1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, -1.0)))
        # Trap bar bottom handles sit at Z = 0.185 (plate radius) + 0.085 (raised handle) = 0.270m!
        bar_z = max(0.270, sh_l.z - full_arm * 0.965)
        bar_y = 0.0
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * 0.32, bar_y, bar_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.30, 0.92, 0.22)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),  # NEUTRAL side handles!
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "reverse_lunge":
        # Eccentric-first Dumbbell Reverse Lunge: u=0 standing tall -> u=1 stepping R foot smoothly BACKWARD into deep lunge!
        step_k = min(1.0, u / 0.55)
        dip_k = max(0.0, (u - 0.22) / 0.78)
        arm_obj.location = Vector((0.0, 0.20 * hs * u, (-0.015 - 0.315 * _ease(dip_k)) * hs))
        poser.set_torso_chain(0.0, 4.0 + 10.0 * u, 4.0 + 12.0 * u, 4.0 + 12.0 * u, 4.0 + 10.0 * u, 2.0 + 4.0 * u, 0.0)
        poser.sync_deps()
        # Front L foot stays ROCK-PLANTED!
        poser.solve_leg_ik(
            "L",
            Vector((0.155 * hs, -0.04 * hs, ank_z)),
            Vector((0.08, -0.98, 0.18)).normalized(),
            foot_dir_world=Vector((0.04, -0.999, 0.0)),
        )
        # Rear R foot lifts slightly and steps BACKWARD to Y=+0.54*hs, dropping heel-raised onto toes!
        r_y = (-0.04 + 0.58 * _ease(step_k)) * hs
        r_z = ank_z + 0.065 * hs * math.sin(math.pi * step_k) + 0.055 * hs * _ease(dip_k)
        r_fdir = Vector((0.0, -0.866 + 0.44 * _ease(dip_k), -0.500 - 0.40 * _ease(dip_k))).normalized()
        poser.solve_leg_ik(
            "R",
            Vector((-0.155 * hs, r_y, r_z)),
            Vector((-0.08, -0.96, 0.25)).normalized(),
            foot_dir_world=r_fdir,
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
            preserve_foot_pitch=(u > 0.01),
        )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.088 * hs), sh.y - 0.02 * hs, sh.z - full_arm * 0.988)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.28, 0.92, 0.24)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "walking_lunge":
        # Continuous cyclic alternating forward lunge stride (t=0 stand -> t=0.25 L forward lunge -> t=0.50 stand -> t=0.75 R forward lunge -> t=1.0 stand)!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)  # +1 at 0.25 (L forward), -1 at 0.75 (R forward)
        dip = abs(sw)
        arm_obj.location = Vector((0.0, 0.0, (-0.020 - 0.285 * (dip ** 1.35)) * hs))
        poser.set_torso_chain(0.0, 4.0 + 10.0 * dip, 4.0 + 12.0 * dip, 4.0 + 12.0 * dip, 4.0 + 10.0 * dip, 2.0 + 4.0 * dip, 0.0)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw  # +1 when this leg is FRONT lunge leg, -1 when REAR trailing leg
            ay = -0.32 * hs * stride
            rear_w = max(0.0, -stride)
            lift_z = 0.05 * hs * max(0.0, math.cos(ph) * sgn) * (1.0 - dip)
            az = ank_z + 0.055 * hs * (rear_w ** 1.3) + lift_z
            f_dir = Vector((0.0, -0.866 + 0.42 * rear_w, -0.500 - 0.38 * rear_w)).normalized()
            poser.solve_leg_ik(
                side,
                Vector((s * 0.160 * hs, ay, az)),
                Vector((s * 0.08, -0.96, 0.25)).normalized(),
                foot_dir_world=f_dir,
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = _post_clav_sh(poser, side, Vector((0.0, 0.0, -1.0)))
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.092 * hs), sh.y - 0.02 * hs, sh.z - full_arm * 0.988)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.28, 0.92, 0.24)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),
                grip_curl=1.0,
            )

    elif arch == "overhead_squat":
        # Eccentric-first Overhead Barbell Squat: wide snatch-grip barbell locked straight overhead across deep upright squat!
        arm_obj.location = Vector((0.0, 0.18 * hs * u, -0.37 * hs * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=10.0 * u,
            spine_lo_pitch=14.0 * u,
            spine_hi_pitch=16.0 * u,
            chest_pitch=16.0 * u,
            neck_pitch=4.0 * u,
            head_pitch=-2.0 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.205 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=14.0)
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)), shrug_boost_deg=8.0)
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)), shrug_boost_deg=8.0)
        grip_dx = 0.215 * hs
        bar_y = sh_l.y + 0.015 * hs
        bar_z = sh_l.z + full_arm * 0.985
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + grip_dx), bar_y, bar_z)), full_arm * 1.015)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.68, 0.18, -0.71)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
                shrug_boost_deg=8.0,
            )

    elif arch == "renegade_row":
        # Cyclic Alternating Renegade Row in Straight-Arm High Plank on Twin Dumbbells (mat Z=0.018 + DB radius 0.085 = 0.103m)!
        p = float(rep_t)
        row_l = _ease(math.sin(math.pi * (p / 0.50))) if p < 0.50 else 0.0
        row_r = _ease(math.sin(math.pi * ((p - 0.50) / 0.50))) if p >= 0.50 else 0.0
        torso_pitch = 68.0 - 8.0 * (1.0 - hs)
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=torso_pitch,
            spine_lo_pitch=torso_pitch - 1.0,
            spine_hi_pitch=torso_pitch - 2.0,
            chest_pitch=torso_pitch - 2.0,
            neck_pitch=torso_pitch - 16.0,
            head_pitch=torso_pitch - 24.0,
            spine_twist_deg=5.0 * (row_l - row_r),
        )
        leg_r = math.radians(torso_pitch - 2.0)
        leg_dir = Vector((0.0, math.sin(leg_r), -math.cos(leg_r))).normalized()
        knee_hint = Vector((0.0, -math.cos(leg_r), -math.sin(leg_r))).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ld = Vector((s * 0.12, leg_dir.y, leg_dir.z)).normalized()
            poser.solve_leg_fk(
                side, ld, ld, knee_hint,
                foot_dir=Vector((0.0, -0.26, -0.96)),
                toe_dir=Vector((0.0, -1.0, 0.0)),
                foot_up=Vector((0.0, 0.0, 1.0)),
            )
        poser.sync_deps()
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.81 * hs - ball_cur.y, 0.044 - ball_cur.z))
        poser.sync_deps()
        db_floor_z = 0.018 + 0.085
        for side, s, rw in (("L", 1.0, row_l), ("R", -1.0, row_r)):
            hx = s * (sh_x_rest + 0.065 * hs)
            hy = -0.34 * hs + 0.16 * hs * rw
            hz = db_floor_z + 0.30 * hs * rw
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.42, 0.78, 0.45)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),
                grip_curl=1.0,
                wrist_ext_deg=12.0 * (1.0 - rw),
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "arnold_press":
        # Seated Arnold Press: starts supinated in front of face/clavicles (u=0), sweeps elbows wide & rotates 180 deg to overhead pronated lockout (u=1)!
        poser.set_torso_chain(0.0, -5.0, -6.0, -7.0, -7.0, -2.0, 0.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        arm_obj.location = Vector((0.0, 0.02 - pelv_pt.y, (0.440 + 0.102 * hs) - pelv_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.21 * hs, -0.40 * hs, ank_z)),
                Vector((s * 0.20, -0.92, 0.34)),
                foot_dir_world=Vector((s * 0.12, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -0.15 * (1.0 - u), 0.25 + 0.75 * u)))
        _post_clav_sh(poser, "R", Vector((0.0, -0.15 * (1.0 - u), 0.25 + 0.75 * u)))
        rot_k = 0.50 * u + 0.50 * _ease(u)
        phi = math.pi * rot_k  # 0 (supinated facing face) -> pi (pronated facing forward)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest - 0.025 * hs + 0.190 * hs * math.sin(math.pi * min(1.0, u * 1.15)) + 0.075 * hs * u)
            hy = sh_l.y - 0.215 * hs * (1.0 - u) - 0.040 * hs * u
            hz = sh_l.z + 0.085 * hs + (full_arm * 0.988 - 0.085 * hs) * u
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            pole = Vector((s * (0.18 + 0.68 * rot_k), -0.82 * (1.0 - rot_k) + 0.20 * rot_k, -0.52)).normalized()
            bar_ax = Vector((-s * math.cos(phi), -math.sin(phi), 0.0)).normalized()
            poser.solve_arm_ik(
                side,
                ht,
                pole,
                bar_axis_world=bar_ax,
                grip_curl=1.0,
                wrist_ext_deg=12.0 * rot_k,
            )

    elif arch == "cable_lateral_raise":
        # Single-arm Cable Lateral Raise: standing cleanly behind pulley line so taut cable clears thighs & forearm across full sweep!
        arm_obj.location = Vector((0.06, 0.24, (-0.015 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 3.0, 3.0, 2.0, 2.0, 0.0, -1.5)
        _pin_standing_feet(poser, stance_half_x=0.165 * hs, ankle_y=0.24, ankle_z=ank_z, toe_out_deg=7.0, body_offset_x=0.06)
        poser.sync_deps()
        ang = math.radians(-10.0 * (1.0 - u) + 86.0 * u)
        sh_l = _post_clav_sh(poser, "L", Vector((math.sin(ang), -0.35, -math.cos(ang))))
        reach = full_arm * (0.985 * (1.0 - u) + 0.958 * u)
        hx = sh_l.x + reach * math.sin(ang)
        hy = sh_l.y - 0.295 * hs * (1.0 - u) - 0.235 * hs * u
        hz = sh_l.z - reach * math.cos(ang)
        ht = _clamp_arm_target(sh_l, Vector((hx, hy, hz)), reach)
        poser.solve_arm_ik(
            "L",
            ht,
            Vector((0.12, 0.96, -0.22)).normalized(),
            palm_dir_world=Vector((-math.cos(ang), 0.0, -math.sin(ang))).normalized(),
            grip_curl=1.0,
        )
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((sh_r.x - 0.055 * hs, sh_r.y - 0.03 * hs, sh_r.z - 0.54 * hs)),
            Vector((-0.38, 0.90, -0.18)).normalized(),
            palm_dir_world=Vector((0.92, 0.38, 0.0)).normalized(),
            grip_curl=0.30,
        )
        prop_ctx["single_cable_hand"] = "L"

    elif arch == "dumbbell_shrug":
        # Neutral-grip Dumbbell Shrug beside outer thighs with pronounced scapular elevation!
        arm_obj.location = Vector((0.0, 0.02, (-0.016 - 0.004 * u_mid) * hs))
        poser.set_torso_chain(0.0, 3.0 + 1.0 * ecc_dir, 3.0, 3.0, 3.0 - 1.5 * u, -1.5 * u, -2.5 * u)
        _pin_standing_feet(poser, stance_half_x=0.145 * hs, ankle_y=0.02, ankle_z=ank_z, toe_out_deg=7.0)
        poser.sync_deps()
        shrug_deg = -8.0 + 34.0 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.set_clavicle_for_target(
                side,
                Vector((s * (sh_x_rest + 0.095), -0.02 * hs, -full_arm * 0.94)),
                shrug_boost_deg=shrug_deg,
                protract_deg=2.0,
            )
        poser.sync_deps()
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        hx_abs = max(0.275, sh_x_rest + 0.095 * hs)
        db_z = sh_l.z - full_arm * 0.988
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * hx_abs, sh_l.y - 0.02 * hs, db_z)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.26, 0.95, 0.14)).normalized(),
                bar_axis_world=Vector((0.0, -1.0, 0.0)),  # NEUTRAL side dumbbells!
                grip_curl=1.0,
                shrug_boost_deg=shrug_deg,
                protract_deg=2.0,
            )

    elif arch == "decline_dumbbell_press":
        # Eccentric-first Decline Dumbbell Bench Press: flush on 18-deg decline bench, twin dumbbells converging at top lockout!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-108.0,
            spine_lo_pitch=-107.0,
            spine_hi_pitch=-108.0,
            chest_pitch=-108.0,
            neck_pitch=-104.0,
            head_pitch=-100.0,
        )
        poser.sync_deps()
        rad_d = math.radians(18.0)
        n_dec = Vector((0.0, math.sin(rad_d), math.cos(rad_d))).normalized()
        p_dec = Vector((0.0, 0.11, 0.40)) + n_dec * 0.033
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.16 - ch_pt.y, 0.56 - ch_pt.z))
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        err_d = (0.125 * hs) - (ch_pt - p_dec).dot(n_dec)
        arm_obj.location += n_dec * err_d
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.165 * hs, -0.635, 0.255)),
                Vector((s * 0.14, -0.55, 0.85)).normalized(),
                foot_dir_world=Vector((0.0, -0.45, -0.89)).normalized(),
                toe_dir_world=Vector((0.0, -0.45, -0.89)).normalized(),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        hy = sh_l.y - 0.080 * hs
        hz = sh_l.z + 0.215 * hs + (full_arm * 0.988 - 0.215 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.045 * hs + 0.135 * hs * u)
            ht = _clamp_arm_target(sh, Vector((hx, hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.74, -0.32, -0.58)).normalized(),
                bar_axis_world=Vector((s * 0.92, -0.38, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "dumbbell_floor_press":
        # Eccentric-first Dumbbell Floor Press on gym mat (neutral-angled DBs converging slightly at top lockout)!
        poser.set_torso_chain(0.0, -90.0, -88.0, -89.0, -90.0, -90.0, -90.0)
        poser.sync_deps()
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.12 - ch_pt.y, (0.018 + 0.133 * hs) - ch_pt.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.19 * hs, -0.84 * hs, 0.018 + ank_z)),
                Vector((s * 0.18, -0.25, 0.95)),
                foot_dir_world=Vector((s * 0.10, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, 0.0, 1.0)))
        _post_clav_sh(poser, "R", Vector((0.0, 0.0, 1.0)))
        hz = sh_l.z + 0.217 * hs + (full_arm * 0.988 - 0.217 * hs) * (1.0 - u)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hx = s * (sh_x_rest + 0.035 * hs + 0.130 * hs * u)
            ht = _clamp_arm_target(sh, Vector((hx, sh_l.y - 0.04 * hs, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.68, -0.25, -0.69)).normalized(),
                bar_axis_world=Vector((s * 0.84, 0.54, 0.0)).normalized(),
                grip_curl=1.0,
                wrist_ext_deg=14.0,
            )

    elif arch == "rowing_ergometer":
        # Cyclic Concept2 Indoor Rowing Machine: catch (t=0) -> leg drive -> body swing & pull to ribs (t=0.50) -> smooth recovery (t=1.0)!
        p = float(rep_t)
        if p <= 0.50:
            kd = 0.45 * (p / 0.50) + 0.55 * _ease(p / 0.50)
            u_leg = min(1.0, kd / 0.78)
            u_back = _ease(max(0.0, min(1.0, (kd - 0.14) / 0.72)))
            arm_raw = max(0.0, (kd - 0.18) / 0.82)
            u_arm = 0.5 * arm_raw + 0.5 * _ease(arm_raw)
        else:
            kr = 0.45 * ((p - 0.50) / 0.50) + 0.55 * _ease((p - 0.50) / 0.50)
            arm_r = min(1.0, kr / 0.52)
            u_arm = 1.0 - (0.5 * arm_r + 0.5 * _ease(arm_r))
            u_back = 1.0 - _ease(max(0.0, min(1.0, (kr - 0.14) / 0.62)))
            u_leg = 1.0 - _ease(max(0.0, (kr - 0.28) / 0.72))
        seat_y = (-0.04 + 0.36 * u_leg) * hs
        t_pitch = 20.0 * (1.0 - u_back) - 16.0 * u_back
        poser.set_torso_chain(0.0, t_pitch * 0.9, t_pitch, t_pitch, t_pitch, t_pitch * 0.4, -2.0)
        poser.sync_deps()
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        # Sliding seat top sits at Z=0.380m (compensate forward/backward pelvic tilt & F hip contour so glutes stay flush <=12mm & <=5mm pen)!
        arm_obj.location = Vector((0.0, seat_y - pelv_pt.y, (0.380 + 0.058 * hs + 0.038 * hs * u_back + 0.065 * (1.0 - hs)) - pelv_pt.z))
        poser.sync_deps()
        prop_ctx["row_erg_seat_y"] = seat_y
        # Foot-stretcher at Y=-0.52, Z=0.28 tilted 40 deg facing +Y athlete
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.115 * hs, -0.398, 0.311)),
                Vector((s * 0.08, -0.18, 0.98)).normalized(),
                foot_dir_world=Vector((0.0, -0.80, 0.60)).normalized(),
                toe_dir_world=Vector((0.0, -0.80, 0.60)).normalized(),
                preserve_foot_pitch=True,
            )
        poser.sync_deps()
        sh_l = _post_clav_sh(poser, "L", Vector((0.0, -1.0, 0.0)))
        _post_clav_sh(poser, "R", Vector((0.0, -1.0, 0.0)))
        hy_reach = sh_l.y - full_arm * 0.992
        hy_pull = sh_l.y - 0.255 * hs
        hy = hy_reach * (1.0 - u_arm) + hy_pull * u_arm
        hz = (sh_l.z - 0.10 * hs) * (1.0 - u_arm) + (sh_l.z - 0.19 * hs) * u_arm
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            ht = _clamp_arm_target(sh, Vector((s * (sh_x_rest + 0.045 * hs), hy, hz)), full_arm * 0.996)
            poser.solve_arm_ik(
                side,
                ht,
                Vector((s * 0.42, 0.72, -0.55)).normalized(),
                bar_axis_world=Vector((s, 0.0, 0.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    elif arch == "foam_roll_prone_quad":
        # Prone Forearm-Plank Quad Foam Roll: anterior thighs flush on Z=0.162m roller crest (<=5mm pen, <=10mm gap), forearms clear mat!
        roll_y = 0.24 * hs * u
        t_pitch = 88.0 - 2.0 * u
        poser.set_torso_chain(0.0, t_pitch, t_pitch - 2.0, t_pitch - 3.0, t_pitch - 4.0, t_pitch - 22.0, t_pitch - 34.0)
        leg_dir = Vector((0.0, 0.998, -0.04)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side, leg_dir, leg_dir, Vector((0.0, 0.0, -1.0)),
                foot_dir=Vector((0.0, 0.96, -0.28)).normalized(),
                toe_dir=Vector((0.0, 0.98, -0.18)).normalized(),
                foot_up=Vector((0.0, 0.28, 0.96)).normalized(),
            )
        poser.sync_deps()
        hip_pt = poser.bone_world_pt("thigh.L", 0.0)
        arm_obj.location = Vector((0.0, -0.02 * hs + roll_y - hip_pt.y, (0.162 + 0.122 * hs) - hip_pt.z))
        poser.sync_deps()
        fixed_hand_y = -0.68 * hs
        for side, s in (("L", 1.0), ("R", -1.0)):
            _solve_floor_hand_ik(
                poser, side,
                Vector((s * (sh_x_rest + 0.015 * hs), fixed_hand_y, 0.092)),
                Vector((s * 0.14, 0.68, -0.72)).normalized(),
                fingers_y=-1.0,
                pin_grip=True,
                grip_palm_offset=0.012,
            )
        roller_y = 0.14 * hs + 0.50 * roll_y
        prop_ctx["foam_roller_y"] = roller_y
        prop_ctx["foam_roller_rot_x"] = (roller_y - 0.14 * hs) / 0.072

    elif arch == "foam_roll_side_itb":
        # Side-Lying Lateral Thigh / IT-Band Foam Roll on Z=0.162m roller crest: Right outer thigh DOWN on roller (facing +X so +X_local=UP=Left!), top Left foot planted cleanly outside roller!
        roll_y = 0.22 * hs * u
        tilt = math.radians(18.0 - 4.0 * u)
        chest_aim = Vector((0.0, -math.cos(tilt), math.sin(tilt))).normalized()
        pelv_aim = Vector((0.0, -math.cos(tilt * 0.4), math.sin(tilt * 0.4))).normalized()
        fwd = Vector((1.0, 0.0, 0.0))  # Facing +X with head toward -Y -> anatomical Left is +Z (UP), Right outer thigh is DOWN on roller!
        poser.set_bone_aim("pelvis", pelv_aim, fwd)
        for bname, frac in (("spine_lower", 0.55), ("spine_upper", 0.80), ("chest", 1.0), ("neck", 1.0), ("head", 1.0)):
            poser.set_bone_aim(bname, pelv_aim.lerp(chest_aim, frac).normalized(), fwd)
        poser.sync_deps()
        hip_r = poser.bone_world_pt("thigh.R", 0.0)
        arm_obj.location = Vector((0.0, -0.02 * hs + roll_y - hip_r.y, (0.162 + 0.088 * hs) - hip_r.z))
        poser.sync_deps()
        # Bottom R leg straight along +Y over roller crest; top L leg bent stepping forward (+X) planting foot outside roller length!
        poser.solve_leg_fk(
            "R", Vector((0.0, 0.998, -0.03)).normalized(), Vector((0.0, 0.998, -0.03)).normalized(),
            Vector((1.0, 0.0, 0.0)), Vector((0.85, 0.45, -0.15)).normalized(),
        )
        poser.solve_leg_ik(
            "L",
            Vector((0.34 * hs, 0.04 * hs + roll_y * 0.35, 0.024 + ank_z)),
            Vector((0.55, 0.05, 0.83)).normalized(),
            foot_dir_world=Vector((0.95, 0.30, 0.0)).normalized(),
        )
        poser.sync_deps()
        sh_r = poser.bone_world_pt("upper_arm.R", 0.0)
        poser.solve_arm_ik(
            "R",
            Vector((sh_r.x + 0.16 * hs, -0.58 * hs, 0.068)),
            Vector((-0.35, -0.55, -0.75)).normalized(),
            palm_dir_world=Vector((0.0, 0.0, -1.0)),
            grip_curl=0.10,
            pin_grip=True,
            grip_palm_offset=0.014,
        )
        poser.solve_arm_ik(
            "L",
            Vector((0.28 * hs, -0.34 * hs + roll_y * 0.35, 0.044)),
            Vector((0.75, 0.60, 0.22)).normalized(),
            palm_dir_world=Vector((0.0, 0.0, -1.0)),
            grip_curl=0.10,
            shrug_boost_deg=-10.0,
        )
        roller_y = 0.16 * hs + 0.50 * roll_y
        prop_ctx["foam_roller_y"] = roller_y
        prop_ctx["foam_roller_rot_x"] = (roller_y - 0.16 * hs) / 0.072

    elif arch == "light_walk":
        # Cyclic Brisk Walking Gait: upright posture, moderate natural stride, relaxed counter-swinging slightly bent arms!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        bob = 0.018 * hs * abs(math.cos(ph))
        arm_obj.location = Vector((0.0, 0.0, -0.025 * hs + bob))
        poser.set_torso_chain(0.0, 3.0, 3.0, 2.0, 2.0, 0.0, -1.0, spine_twist_deg=5.0 * sw)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw
            ay = -0.25 * hs * stride
            lift = max(0.0, math.cos(ph) * sgn)
            az = ank_z + 0.055 * hs * lift
            f_pitch = -0.500 - 0.18 * max(0.0, -stride) + 0.22 * max(0.0, stride)
            poser.solve_leg_ik(
                side,
                Vector((s * 0.135 * hs, ay, az)),
                Vector((s * 0.06, -0.98, 0.18)).normalized(),
                foot_dir_world=Vector((0.0, -0.866, f_pitch)).normalized(),
                toe_dir_world=Vector((0.0, -1.0, 0.10 * max(0.0, stride))).normalized(),
                preserve_foot_pitch=True,
            )
            # Counter-swinging arms with relaxed ~22-deg natural walking bend outside hips (zero groin crossover!)
            arm_sw = -stride
            ang_a = math.radians(22.0 * arm_sw)
            sh = _post_clav_sh(poser, side, Vector((0.0, -math.sin(ang_a), -math.cos(ang_a))))
            reach_a = full_arm * 0.976
            poser.solve_arm_ik(
                side,
                Vector((sh.x + s * 0.055 * hs, sh.y - reach_a * math.sin(ang_a), sh.z - reach_a * math.cos(ang_a))),
                Vector((s * 0.30, 0.90, -0.30)).normalized(),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.25,
            )

    elif arch == "sled_backward_drag":
        # Cyclic Backward Sled Drag: athlete faces sled (-Y), leans slightly BACK (+Y) pulling twin vertical poles with straight arms while stepping backward!
        ph = 2.0 * math.pi * float(rep_t)
        sw = math.sin(ph)
        arm_obj.location = Vector((0.0, 0.04 * hs, -0.155 * hs))
        poser.set_torso_chain(0.0, -14.0, -15.0, -16.0, -16.0, -4.0, 4.0, spine_twist_deg=3.5 * sw)
        poser.sync_deps()
        for side, s, sgn in (("L", 1.0, 1.0), ("R", -1.0, -1.0)):
            stride = sgn * sw
            ay = 0.06 * hs + 0.19 * hs * stride
            az = ank_z + 0.015 + max(0.0, 0.075 * hs * math.cos(ph) * sgn)
            poser.solve_leg_ik(
                side,
                Vector((s * 0.175 * hs, ay, az)),
                Vector((s * 0.10, -0.96, 0.26)).normalized(),
                foot_dir_world=Vector((0.0, -0.866, -0.500)).normalized(),
                toe_dir_world=Vector((0.0, -1.0, 0.0)),
                preserve_foot_pitch=True,
            )
            poser.solve_arm_ik(
                side,
                Vector((s * 0.28, -0.52, 0.90)),
                Vector((s * 0.42, 0.55, -0.72)).normalized(),
                bar_axis_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=1.0,
                pin_grip=True,
                grip_palm_offset=0.026,
            )

    # =========================================================================
    # SYNC DYNAMIC EQUIPMENT (Dumbbells, Barbell, Kettlebell, Ab Wheel, Dynamic Cables, Machines)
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

    if "trap_bar" in prop_ctx:
        tb = prop_ctx["trap_bar"]
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        mid = (pl + pr) * 0.5
        tb.location = Vector((mid.x, mid.y, mid.z - 0.085))
        tb.rotation_euler = (0.0, 0.0, 0.0)

    if "row_erg_seat" in prop_ctx:
        prop_ctx["row_erg_seat"].location = Vector((0.0, float(prop_ctx.get("row_erg_seat_y", 0.0)), 0.0))
    if "row_erg_handle" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        eq.update_rowing_erg_handle(prop_ctx["row_erg_handle"], pl, pr)

    if "ab_wheel" in prop_ctx:
        aw = prop_ctx["ab_wheel"]
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        mid = (pl + pr) * 0.5
        aw.location = Vector((mid.x, mid.y, 0.018 + 0.095))
        aw.rotation_euler = (-mid.y / 0.095, 0.0, 0.0)

    if "cable_line" in prop_ctx:
        out_c: Vector | None = None
        if prop_ctx.get("single_cable_hand") in ("L", "R"):
            sd = prop_ctx["single_cable_hand"]
            ph_pt, _ = poser.hand_grip_transform(sd, palm_offset=0.026)
            hand_pts_c = [ph_pt]
        else:
            pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
            pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
            hand_pts_c = [pl, pr]
            if prop_ctx.get("handle_style", "single") == "single":
                out_c = (
                    (pl - poser.bone_world_pt("hand.L", 0.0)).normalized()
                    + (pr - poser.bone_world_pt("hand.R", 0.0)).normalized()
                )
        eq.update_dynamic_cable(
            prop_ctx["cable_line"],
            prop_ctx["pulley_pt"],
            hand_pts_c,
            handle_style=prop_ctx.get("handle_style", "single"),
            handle_axis=cable_handle_axis,
            out_dir=out_c,
        )

    if "dual_cable_line" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        out_l = (pl - poser.bone_world_pt("hand.L", 0.0)).normalized()
        out_r = (pr - poser.bone_world_pt("hand.R", 0.0)).normalized()
        eq.update_dynamic_dual_cables(
            prop_ctx["dual_cable_line"],
            prop_ctx["pulley_l"],
            prop_ctx["pulley_r"],
            pl,
            pr,
            out_l=out_l,
            out_r=out_r,
        )

    if "pec_deck_arms" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        eq.update_pec_deck_arms(prop_ctx["pec_deck_arms"], pl, pr, reverse=(arch == "reverse_pec_deck"))

    if "resistance_band" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        eq.update_resistance_band(prop_ctx["resistance_band"], pl, pr, forward_dir=prop_ctx.get("band_fwd_dir"))

    if "leg_press_sled" in prop_ctx and "leg_press_foot_mid" in prop_ctx:
        eq.update_leg_press_sled(
            prop_ctx["leg_press_sled"],
            prop_ctx["leg_press_foot_mid"],
            plate_offset=float(prop_ctx.get("leg_press_offset", 0.068 * hs)),
        )

    if "roller_lever" in prop_ctx and "roller_pt" in prop_ctx:
        eq.update_roller_lever(prop_ctx["roller_lever"], prop_ctx["roller_pivot"], prop_ctx["roller_pt"])

    if "hip_pads" in prop_ctx and "hip_pads_pts" in prop_ctx:
        eq.update_seated_hip_pads(
            prop_ctx["hip_pads"],
            *prop_ctx["hip_pads_pts"],
            inward=bool(prop_ctx.get("hip_pads_inward", False)),
        )

    if "bike_cranks" in prop_ctx and "bike_crank_pts" in prop_ctx:
        eq.update_bike_cranks(prop_ctx["bike_cranks"], *prop_ctx["bike_crank_pts"])

    if "med_ball" in prop_ctx and "med_ball_pos" in prop_ctx:
        prop_ctx["med_ball"].location = prop_ctx["med_ball_pos"]

    if "foam_roller" in prop_ctx:
        prop_ctx["foam_roller"].location = Vector((0.0, float(prop_ctx.get("foam_roller_y", -0.10)), 0.018 + 0.072))
        prop_ctx["foam_roller"].rotation_euler = (float(prop_ctx.get("foam_roller_rot_x", 0.0)), 0.0, 0.0)

    if "exercise_ball" in prop_ctx and "exercise_ball_pos" in prop_ctx:
        prop_ctx["exercise_ball"].location = prop_ctx["exercise_ball_pos"]
        prop_ctx["exercise_ball"].rotation_euler = (float(prop_ctx.get("exercise_ball_rot_x", 0.0)), 0.0, 0.0)

    if "jump_rope" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.026)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.026)
        eq.update_jump_rope(prop_ctx["jump_rope"], pl, pr, float(prop_ctx.get("jump_rope_phase", 0.0)))

    if "landmine_bar" in prop_ctx and "landmine_hand" in prop_ctx:
        eq.update_landmine_bar(prop_ctx["landmine_bar"], prop_ctx["landmine_pivot"], prop_ctx["landmine_hand"])

    if "ankle_band" in prop_ctx and "ankle_band_pts" in prop_ctx:
        eq.update_ankle_band(prop_ctx["ankle_band"], prop_ctx["ankle_band_anchor"], *prop_ctx["ankle_band_pts"])

    poser.sync_deps()
