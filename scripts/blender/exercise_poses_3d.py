#!/usr/bin/env python3
"""Biomechanically accurate 3D pose & contact-pinning choreography for all 25 exercise archetypes.

Drives the internal 30-bone anatomical skeleton (`human_skeleton_3d.SkeletonPoser`) with exact
2-bone arm/leg IK, physiological scapulohumeral clavicle glide, pronation/supination twist
distribution, wrapped finger grips, and floor/mat/bench/bar contact pinning.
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
        center, rot_m = poser.hand_grip_transform(side, palm_offset=0.024)
        db.matrix_world = Matrix.Translation(center) @ rot_m.to_4x4()


def _sync_barbell_at(prop_ctx: dict, center: Vector, axis_x: Vector = Vector((1.0, 0.0, 0.0))) -> None:
    bb = prop_ctx.get("barbell")
    if bb is None:
        return
    bb.location = center
    rot = axis_x.normalized().to_track_quat("X", "Z").to_euler()
    bb.rotation_euler = rot


def _sync_barbell_from_hands(poser: sk.SkeletonPoser, prop_ctx: dict) -> None:
    bb = prop_ctx.get("barbell")
    if bb is None:
        return
    pl, _ = poser.hand_grip_transform("L", palm_offset=0.022)
    pr, _ = poser.hand_grip_transform("R", palm_offset=0.022)
    mid = (pl + pr) * 0.5
    axis = pl - pr
    if axis.length > 0.05:
        _sync_barbell_at(prop_ctx, mid, axis.normalized())
    else:
        _sync_barbell_at(prop_ctx, mid)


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

    # =========================================================================
    # 1. LOWER BODY & FULL-BODY COMPOUND LIFTS
    # =========================================================================
    if arch == "squat":
        # Full parallel bodyweight squat: hips push back & down while feet stay 100% pinned flat
        arm_obj.location = Vector((0.0, 0.21 * u, -0.39 * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=18.0 * u,
            spine_lo_pitch=24.0 * u,
            spine_hi_pitch=27.0 * u,
            chest_pitch=27.0 * u,
            neck_pitch=10.0 * u,
            head_pitch=2.0 * u,
        )
        _pin_standing_feet(poser, stance_half_x=0.185, ankle_y=0.02, ankle_z=0.098, toe_out_deg=11.0)
        poser.sync_deps()
        # Arms hang relaxed at sides when upright and sweep smoothly forward on a constant-radius
        # straight-arm counterbalance arc to shoulder height at bottom (zero mid-squat elbow kink!)
        ang = math.radians(10.0 + 78.0 * u)  # 10 deg down -> 88 deg forward horizontal
        reach = 0.635
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = Vector((
                s * (0.245 - 0.045 * u),
                sh.y - reach * math.sin(ang),
                sh.z - reach * math.cos(ang),
            ))
            pole = Vector((s * 0.24, 0.45, -0.86)).normalized()
            palm = Vector((-s, 0.0, -0.15)).normalized()
            poser.solve_arm_ik(side, hand_t, pole, palm_dir_world=palm, grip_curl=0.30)

    elif arch == "split_squat":
        # True Dumbbell Split Squat: BOTH front foot flat AND rear ball-of-foot/toes pinned on floor!
        pelvis_z_off = -0.09 - 0.30 * u  # hip drops smoothly from 0.79m -> 0.49m (both legs strictly within reach!)
        arm_obj.location = Vector((0.0, 0.03, pelvis_z_off))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=6.0 + 4.0 * u,
            spine_lo_pitch=7.0 + 5.0 * u,
            spine_hi_pitch=7.0 + 5.0 * u,
            chest_pitch=6.0 + 5.0 * u,
            neck_pitch=2.0,
            head_pitch=0.0,
        )
        # Front Left foot planted flat at Y=-0.29, Z_sole=0
        poser.solve_leg_ik(
            "L",
            Vector((0.155, -0.29, 0.098)),
            Vector((0.10, -1.0, 0.10)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        # Rear Right foot: ball of foot planted on Z=0.024 at Y=+0.38, heel lifted, toes bent flat on floor!
        rear_ank = Vector((-0.155, 0.42, 0.148 + 0.028 * u))
        poser.solve_leg_ik(
            "R",
            rear_ank,
            Vector((-0.08, -1.0, -0.15)),
            foot_dir_world=Vector((0.0, -0.42, -0.91)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
            foot_up_world=Vector((0.0, 0.0, 1.0)),
        )
        poser.sync_deps()
        # Arms hang straight vertically outside hips/thighs holding dumbbells (zero thigh clipping!)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            hand_t = Vector((s * 0.278, sh.y - 0.02, max(0.32, sh.z - 0.575)))
            poser.solve_arm_ik(
                side, hand_t, Vector((s * 0.18, 0.95, -0.22)),
                palm_dir_world=Vector((-s, 0.0, 0.0)), grip_curl=0.92,
            )

    elif arch == "hinge_rdl":
        # Romanian Deadlift: stand tall locked out at top -> push hips far back with soft knees,
        # neutral flat spine, dead-straight vertical arms gliding barbell closely along thighs/shins!
        hinge = 3.0 + 70.0 * u
        arm_obj.location = Vector((0.0, 0.01 + 0.27 * u, -0.005 - 0.055 * u))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=hinge * 0.94,
            spine_lo_pitch=hinge,
            spine_hi_pitch=hinge,
            chest_pitch=hinge,
            neck_pitch=hinge * 0.85,
            head_pitch=hinge * 0.72,
        )
        _pin_standing_feet(poser, stance_half_x=0.148, ankle_y=0.02, ankle_z=0.098, toe_out_deg=5.0)
        poser.sync_deps()
        # Barbell hangs straight down under gravity right along front of thighs/shins (elbows straight!)
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        bar_y = min(sh_l.y - 0.03, -0.135 - 0.018 * u)
        bar_z = max(0.24, sh_l.z - 0.630)
        explicit_bar_pos = Vector((0.0, bar_y, bar_z))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.275, bar_y, bar_z)),
                Vector((s * 0.22, 0.95, 0.18)),
                palm_dir_world=Vector((0.0, 1.0, 0.0)),
                grip_curl=0.92,
                palm_surface_offset=0.020,
            )

    elif arch == "hip_thrust":
        # Barbell Hip Thrust: upper back anchored cleanly ON TOP of flat bench edge (Z=0.43),
        # chin tucked / gaze forward, feet flat with vertical shins (90 deg knees) at tabletop bridge!
        torso_deg = -42.0 - 46.0 * u  # -42 deg (hips low) -> -88 deg (full horizontal bridge!)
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
        # Anchor mid-chest / inferior scapulae cleanly ABOVE bench top Z=0.43 (zero pad penetration!)
        ch_pt = poser.bone_world_pt("chest", 0.45)
        arm_obj.location = Vector((0.0, 0.12 - ch_pt.y, 0.558 - ch_pt.z))
        poser.sync_deps()
        # Plant both feet flat on floor so shins are vertical at top bridge
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.195, -0.66, 0.098)),
                Vector((s * 0.15, -0.35, 0.92)),
                foot_dir_world=Vector((s * 0.12, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.12, -0.99, 0.0)),
            )
        poser.sync_deps()
        # Place barbell cleanly ON TOP of front hip crease (zero thigh clipping!) & lock hands onto bar!
        pelv_pt = poser.bone_world_pt("pelvis", 0.25)
        pelv_b = poser.bone_world_basis("pelvis")
        pelv_fwd = pelv_b.col[2].normalized()  # anterior hip surface direction (+Z_local of pelvis)
        bar_pos = pelv_pt + pelv_fwd * 0.138 + Vector((0.0, -0.02, 0.04))
        explicit_bar_pos = bar_pos
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.29, bar_pos.y, bar_pos.z)),
                Vector((s * 0.48, 0.68, -0.55)),
                palm_dir_world=-pelv_fwd,
                grip_curl=0.92,
                palm_surface_offset=0.020,
            )

    elif arch == "leg_curl_nordic":
        # Nordic Hamstring Curl: knees pinned solidly on mat (Z=0.068), straight thigh-torso pivots at knees
        lean_deg = 10.0 + 54.0 * u
        lean_r = math.radians(lean_deg)
        L_thigh = (arm_obj.data.bones["thigh.L"].tail_local - arm_obj.data.bones["thigh.L"].head_local).length
        knee_y = 0.04
        knee_z = 0.068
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
        # Thighs align collinear with torso down to fixed knee; shins rest flat along mat to +Y
        thigh_dir = Vector((0.0, math.sin(lean_r), -math.cos(lean_r))).normalized()
        shin_dir = Vector((0.0, 1.0, 0.01)).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_fk(
                side,
                thigh_dir=thigh_dir,
                shin_dir=shin_dir,
                knee_fwd_hint=Vector((0.0, -math.cos(lean_r), -math.sin(lean_r))),
                foot_dir=Vector((0.0, 0.15, -0.99)),
                toe_dir=Vector((0.0, 0.98, -0.18)),
                foot_up=Vector((0.0, 0.98, 0.15)),
            )
        poser.sync_deps()
        # Arms held bent ready in front of chest (natural athletic catch guard)
        ch_pt = poser.bone_world_pt("chest", 0.45)
        ch_b = poser.bone_world_basis("chest")
        ch_fwd = ch_b.col[2].normalized()
        ch_down = (-ch_b.col[1]).normalized()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ht = ch_pt + Vector((s * 0.21, 0.0, 0.0)) + ch_fwd * 0.30 + ch_down * 0.08
            poser.solve_arm_ik(
                side, ht, (Vector((s * 0.45, 0.0, 0.0)) - ch_fwd * 0.65 + ch_down * 0.60).normalized(),
                palm_dir_world=ch_fwd, grip_curl=0.35,
            )

    elif arch == "calf_raise":
        # Standing Calf Raise on elevated block (Z_top=0.110, rear edge Y=-0.06):
        # Balls of feet pinned on block edge (Y=-0.095, Z=0.132); heels drop BELOW block top at u=0
        # and drive high onto tiptoes at u=1 for a full unmistakable 13.5cm vertical ROM!
        ankle_z = 0.106 + 0.136 * u
        ankle_y = 0.030 - 0.032 * u
        arm_obj.location = Vector((0.0, -0.032 * u, ankle_z - 0.098))
        poser.set_torso_chain(0.0, 2.0, 2.0, 2.0, 2.0, 0.0, 0.0)
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            ball_pt = Vector((s * 0.148, -0.095, 0.132))
            ank_pt = Vector((s * 0.148, ankle_y, ankle_z))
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
        # Arms hang straight down cleanly outside thighs holding dumbbells (zero thigh clip, straight elbows!)
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            poser.solve_arm_ik(
                side,
                Vector((s * 0.272, sh.y - 0.02, sh.z - 0.578)),
                Vector((s * 0.18, 0.95, -0.22)),
                palm_dir_world=Vector((-s, 0.0, 0.0)),
                grip_curl=0.92,
            )

    # =========================================================================
    # 2. UPPER BODY PUSHING (CHEST, SHOULDERS, TRICEPS)
    # =========================================================================
    elif arch == "bench_press":
        # Barbell Bench Press: supine on flat bench (Z_top=0.44), feet flat on floor,
        # full straight-arm lockout at u=0 (Z=1.19) descending smoothly to touch mid-sternum at u=1 (Z=0.73)!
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
        # Back surface lies flush atop flat bench Z=0.44 (torso centerline at Z=0.565)
        arm_obj.location = Vector((0.0, 0.04 - mid_y, 0.565 - ch_pt.z))
        poser.sync_deps()
        # Both feet planted solidly flat on floor Z=0
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_leg_ik(
                side,
                Vector((s * 0.24, -0.64, 0.098)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_y = poser.bone_world_pt("upper_arm.L", 0.0).y
        # Bar travels from true straight-arm lockout (Z=1.19) down to touch mid-sternum (Z=0.73)!
        bar_y = sh_y - 0.03 - 0.11 * u
        bar_z = 1.19 - 0.46 * u
        explicit_bar_pos = Vector((0.0, bar_y, bar_z))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.36, bar_y, bar_z)),
                Vector((s * 0.70, -0.58, -0.42)),  # healthy 45 deg elbow tuck toward hips
                palm_dir_world=Vector((0.0, -0.18, 0.98)),
                grip_curl=0.92,
                palm_surface_offset=0.020,
            )

    elif arch == "incline_press":
        # Incline Dumbbell Press: seated cleanly ABOVE seat pad (ZERO pelvis clipping!), back flush on 38 deg pad,
        # dumbbells press from chest/shoulder level cleanly up to full straight-arm lockout above upper chest!
        recline = -52.0  # matches 38 deg backrest from horizontal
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
                Vector((s * 0.22, -0.60, 0.098)),
                Vector((s * 0.22, -0.45, 0.88)),
                foot_dir_world=Vector((s * 0.16, -0.99, 0.0)),
                toe_dir_world=Vector((s * 0.16, -0.99, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        # u=0: dumbbells down at upper-chest/shoulder height; u=1: full straight-arm lockout above chest!
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (0.35 - 0.15 * u)
            hy = sh_pt.y - 0.19 + 0.05 * u
            hz = (sh_pt.z + 0.03) + 0.60 * u
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                Vector((s * 0.72, -0.35, -0.60)),  # 45 deg tucked elbows
                palm_dir_world=Vector((0.0, -0.92, 0.38)),  # forward-up palm -> horizontal dumbbells!
                grip_curl=0.92,
            )

    elif arch == "chest_fly":
        # Dumbbell Chest Fly: true shoulder-centered semicircular hug arc with consistent soft ~22 deg elbow bend
        # sweeping from wide horizontal pec stretch to hands meeting smoothly above mid-sternum!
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
                Vector((s * 0.24, -0.64, 0.098)),
                Vector((s * 0.28, -0.35, 0.90)),
                foot_dir_world=Vector((s * 0.18, -0.98, 0.0)),
                toe_dir_world=Vector((s * 0.18, -0.98, 0.0)),
            )
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        sh_x = abs(sh_pt.x)
        # Shoulder-centered hug arc: ang = 82 deg (wide stretch) -> -9 deg (inward convergence over sternum!)
        ang = math.radians(82.0 * (1.0 - u) - 9.0 * u)
        arc_r = 0.585
        for side, s in (("L", 1.0), ("R", -1.0)):
            hx = s * (sh_x + arc_r * math.sin(ang))
            hz = sh_pt.z + 0.04 + arc_r * math.cos(ang)
            hy = sh_pt.y - 0.08
            pole = Vector((s * (0.42 + 0.48 * u), -0.18, -0.82 + 0.36 * u)).normalized()
            palm = Vector((-s * math.cos(max(0.0, ang)), 0.0, -math.sin(max(0.0, ang)))).normalized()
            poser.solve_arm_ik(side, Vector((hx, hy, hz)), pole, palm_dir_world=palm, grip_curl=0.92)

    elif arch == "pushup":
        # Push-Ups: rigid straight plank pivoting smoothly around toes pinned on mat; hands 100% pinned flat on mat!
        plank_elev_deg = 25.0 - 16.0 * u  # 25 deg high plank -> 9 deg bottom (chest ~8cm above mat!)
        plank_pitch = 90.0 - plank_elev_deg  # 65 deg -> 81 deg forward from vertical
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=plank_pitch,
            spine_lo_pitch=plank_pitch,
            spine_hi_pitch=plank_pitch,
            chest_pitch=plank_pitch,
            neck_pitch=plank_pitch - 8.0,
            head_pitch=plank_pitch - 12.0,
        )
        # Legs stay collinear with straight plank torso; balls of feet & toes bent flat against mat!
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
        # Pin ball-of-foot (toes.L head) strictly at Y=+0.66, Z=0.030 (mat top=0.018 + ball radius)
        ball_cur = 0.5 * (poser.bone_world_pt("toes.L", 0.0) + poser.bone_world_pt("toes.R", 0.0))
        arm_obj.location = Vector((0.0, 0.66 - ball_cur.y, 0.032 - ball_cur.z))
        poser.sync_deps()
        # Pin both hands flat on mat directly beneath chest/shoulders (Y=-0.52, Z=0.032)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.27, -0.52, 0.036)),
                Vector((s * 0.58, 0.72, 0.38)),  # 45 deg elbow tuck -> ZERO trap spike!
                palm_dir_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=0.0,
                wrist_ext_deg=76.0,
                protract_deg=6.0 * (1.0 - u),
            )

    elif arch == "dip":
        # Parallel Bar Dips: hands 100% locked onto parallel bars (X=±0.28, Y=0, Z=1.20) while torso drops 34cm!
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
        # Legs tucked neatly behind (slight hip extension, knees bent ~78 deg)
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
        # Position shoulders vertically relative to fixed dip bar height (1.20m):
        # u=0 (locked arms straight down): shoulder Z = 1.74m; u=1 (deep 95 deg dip): shoulder Z = 1.38m!
        bar_z = float(prop_ctx.get("bar_z", 1.20))
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        target_sh_z = bar_z + (0.54 - 0.34 * u)
        target_sh_y = -0.02 - 0.04 * u
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        # Lock BOTH hands squarely onto parallel bars at (±0.28, 0.0, 1.20)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.28, 0.0, bar_z + 0.015)),
                Vector((s * 0.24, 0.94, 0.22)),  # elbows drive straight back cleanly!
                palm_dir_world=Vector((-s, 0.0, -0.25)),
                grip_curl=0.92,
                wrist_ext_deg=20.0,
                shrug_boost_deg=-4.0 + 10.0 * u,
            )

    elif arch == "overhead_press":
        # Overhead Barbell Press: starts in proper FRONT RACK at collarbones (never behind head!) -> full vertical lockout!
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=-2.0,
            spine_lo_pitch=-2.0,
            spine_hi_pitch=-2.0,
            chest_pitch=-3.0 + 2.0 * u,
            neck_pitch=-4.0 * (1.0 - u),
            head_pitch=-2.0 * (1.0 - u),
        )
        _pin_standing_feet(poser, stance_half_x=0.165, ankle_y=0.02, ankle_z=0.098, toe_out_deg=7.0)
        poser.sync_deps()
        # Bar clears face from collarbones (Y=-0.19, Z=1.41) straight to full vertical lockout (Y=-0.02, Z=2.08)!
        bar_y = -0.19 + 0.17 * u
        bar_z = 1.41 + 0.67 * u
        explicit_bar_pos = Vector((0.0, bar_y, bar_z))
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Elbows sit in front of bar at bottom and rotate smoothly outward-posterior on overhead lockout
            pole = Vector((s * (0.38 + 0.44 * u), -0.82 + 1.24 * u, -0.42)).normalized()
            palm = Vector((0.0, -0.82 + 0.72 * u, 0.58 + 0.38 * u)).normalized()
            poser.solve_arm_ik(
                side,
                Vector((s * 0.30, bar_y, bar_z)),
                pole,
                palm_dir_world=palm,
                grip_curl=0.92,
                palm_surface_offset=0.018,
            )

    elif arch == "lateral_raise":
        # Side Lateral Raise: tall athletic stance, scapular plane (~22 deg forward), consistent soft ~20 deg elbow bend!
        arm_obj.location = Vector((0.0, 0.01, -0.005))
        poser.set_torso_chain(0.0, 3.0, 4.0, 4.0, 4.0, 1.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.165, ankle_y=0.02, ankle_z=0.098, toe_out_deg=7.0)
        poser.sync_deps()
        sh_pt = poser.bone_world_pt("upper_arm.L", 0.0)
        # Circular scapular-plane arc from cleanly outside thighs -> shoulder level (consistent ~20 deg soft bend!)
        ang = math.radians(14.0 + 75.0 * u)  # 14 deg -> 89 deg from -Z
        reach = 0.580
        scap_fwd = math.radians(22.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            lat_r = reach * math.sin(ang)
            hx = s * (abs(sh_pt.x) + lat_r * math.cos(scap_fwd))
            hy = sh_pt.y - 0.03 - lat_r * math.sin(scap_fwd)
            hz = sh_pt.z - reach * math.cos(ang)
            pole = Vector((s * 0.16, 0.88, -0.38 + 0.70 * u)).normalized()
            palm = Vector((-s * math.cos(ang), 0.0, -math.sin(ang))).normalized()
            poser.solve_arm_ik(side, Vector((hx, hy, hz)), pole, palm_dir_world=palm, grip_curl=0.92)

    elif arch == "tricep_pushdown":
        # Cable Triceps Pushdown: facing -X toward tower, elbows PINNED strictly beside ribs,
        # OVERHAND pronated grip pushing straight bar from ~115 deg flexion down to full vertical lockout!
        body_x = 0.08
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
            poser, stance_half_x=0.155, ankle_y=0.02, ankle_z=0.098,
            toe_out_deg=6.0, yaw_deg=-90.0, stagger_y=0.08, body_offset_x=body_x,
        )
        poser.sync_deps()
        # Facing -X: Left shoulder is on -Y side, Right shoulder is on +Y side!
        # Pin elbows beside ribs around x = body_x - 0.04 = +0.04, z = 1.10; arc forearm cleanly!
        # theta = angle of forearm from straight down (-Z) toward front (-X): 112 deg -> 10 deg!
        theta = math.radians(112.0 - 102.0 * u)
        elbow_x = body_x - 0.03
        elbow_z = 1.11
        fore_len = 0.305
        hx = elbow_x - fore_len * math.sin(theta)
        hz = elbow_z - fore_len * math.cos(theta)
        for side, s in (("L", 1.0), ("R", -1.0)):
            hy = -s * 0.175
            # Elbow pole points BACKWARD (+X in world since facing -X!)
            pole = Vector((0.96, -s * 0.20, -0.18)).normalized()
            # Overhand pronated grip: palms face DOWN and slightly toward body (+X, -Z) perpendicular to forearm!
            palm = Vector((math.cos(theta), 0.0, -math.sin(theta))).normalized()
            poser.solve_arm_ik(
                side,
                Vector((hx, hy, hz)),
                pole,
                palm_dir_world=palm,
                grip_curl=0.92,
                palm_surface_offset=0.018,
            )

    # =========================================================================
    # 3. UPPER BODY PULLING (BACK, LATS, REAR DELTS, BICEPS, GRIP)
    # =========================================================================
    elif arch == "bicep_curl":
        # Dumbbell Bicep Curl: elbows PINNED beside ribs, full straight-arm bottom extension -> full supinated curl!
        poser.set_torso_chain(0.0, 2.0 * u, 2.0 * u, 1.0 * u, 0.0, 0.0, 0.0)
        _pin_standing_feet(poser, stance_half_x=0.155, ankle_y=0.02, ankle_z=0.098, toe_out_deg=7.0)
        poser.sync_deps()
        # Stationary elbow hinge cleanly outside thighs (zero dumbbell-plate thigh clip, full extension ROM!)
        theta = math.radians(6.0 + 130.0 * u)  # 6 deg (straight hang) -> 136 deg (full bicep peak!)
        fore_len = 0.305
        for side, s in (("L", 1.0), ("R", -1.0)):
            sh = poser.bone_world_pt(f"upper_arm.{side}", 0.0)
            el_y = sh.y + 0.01 - 0.025 * u
            el_z = sh.z - 0.285
            hx = s * (0.262 - 0.032 * u)
            hy = el_y - fore_len * math.sin(theta)
            hz = el_z - fore_len * math.cos(theta)
            pole = Vector((s * 0.18, 0.96, -0.22)).normalized()
            sup_palm = Vector((-s * 0.22 * (1.0 - u), math.cos(theta), math.sin(theta))).normalized()
            poser.solve_arm_ik(
                side, Vector((hx, hy, hz)), pole, palm_dir_world=sup_palm, grip_curl=0.92
            )

    elif arch == "pullup_lat":
        # Pull-Ups: hands 100% LOCKED to fixed bar grip points (±0.34, 0, 2.18), full dead hang -> CHIN OVER BAR!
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
        # Drive shoulders vertically from full straight dead hang up to top pull (chin clearly over 2.18m bar!)
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        target_sh_z = bar_z - (0.625 - 0.465 * u)
        target_sh_y = 0.03 + 0.07 * u  # chest glides slightly behind bar so chin clears cleanly!
        arm_obj.location = Vector((0.0, target_sh_y - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        # Lock BOTH hands onto fixed bar grip points (±0.34, 0.0, 2.18) with natural posterior-outward elbow pole (zero armpit twist!)
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.34, 0.0, bar_z)),
                Vector((s * 0.86, 0.32, -0.40)),  # natural posterior-outward olecranon -> smooth armpit & clean lat pull!
                palm_dir_world=Vector((0.0, -0.88, -0.48)),
                grip_curl=0.92,
                shrug_boost_deg=4.0 * (1.0 - u) - 8.0 * u,
                palm_surface_offset=0.018,
            )

    elif arch == "row_bent":
        # Barbell Bent-Over Row: flat 52 deg torso hinge, full straight-arm hang -> pulled smoothly to lower chest/ribs!
        arm_obj.location = Vector((0.0, 0.19, -0.09))
        poser.set_torso_chain(
            yaw_deg=0.0,
            pelvis_pitch=46.0,
            spine_lo_pitch=52.0,
            spine_hi_pitch=54.0,
            chest_pitch=54.0,
            neck_pitch=38.0,
            head_pitch=26.0,
        )
        _pin_standing_feet(poser, stance_half_x=0.165, ankle_y=0.02, ankle_z=0.098, toe_out_deg=7.0)
        poser.sync_deps()
        # Crisp 34cm rowing travel from straight-arm hang (Z=0.51) up into lower ribs/sternum (Z=0.85)!
        bar_y = -0.30 + 0.12 * u
        bar_z = 0.51 + 0.34 * u
        explicit_bar_pos = Vector((0.0, bar_y, bar_z))
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.30, bar_y, bar_z)),
                Vector((s * 0.38, 0.68, 0.62)),  # elbows drive cleanly back & up beside ribs!
                palm_dir_world=Vector((0.0, 0.72, 0.69)),
                grip_curl=0.92,
                palm_surface_offset=0.018,
            )

    elif arch == "face_pull":
        # Cable Face Pull: facing -X at clean distance from tower, pulling rope back to forehead/temples
        # with HIGH ELBOWS & external rotation — 100% twist-safe shoulders (zero deltoid bulge!)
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
            poser, stance_half_x=0.165, ankle_y=0.02, ankle_z=0.098,
            toe_out_deg=8.0, yaw_deg=-90.0, stagger_y=0.12, body_offset_x=body_x,
        )
        poser.sync_deps()
        # u=0: arms extended forward toward pulley (X=-0.42); u=1: pulled apart beside ears/temples (X=+0.06, Y=±0.28)!
        hx = -0.42 + 0.48 * u
        hy_abs = 0.09 + 0.19 * u
        hz = 1.44 + 0.14 * u
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Facing -X: L is -Y, R is +Y
            hy = -s * hy_abs
            # Elbows start relaxed low-outward and lift HIGH outward symmetrically at shoulder height on pull!
            pole = Vector((0.30 + 0.42 * u, -s * 0.88, -0.25 + 0.50 * u)).normalized()
            # Neutral rope grip: palms face INWARD toward centerline (+Y for L, -Y for R)
            palm = Vector((0.20, s * 0.96, 0.0)).normalized()
            poser.solve_arm_ik(
                side, Vector((hx, hy, hz)), pole, palm_dir_world=palm, grip_curl=0.90
            )

    elif arch == "dead_hang":
        # Active-to-Passive Scapular Dead Hang: fixed bar grip, smooth visible scapular depression/elevation!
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
        # u=0: passive relaxed straight hang; u=1: active scapular pack lifts body +6.5cm cleanly!
        sh_cur = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        target_sh_z = bar_z - (0.630 - 0.065 * u)
        arm_obj.location = Vector((0.0, 0.02 - sh_cur.y, target_sh_z - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.32, 0.0, bar_z)),
                Vector((s * 0.72, 0.58, -0.38)),  # posterior-outward olecranon -> zero armpit twist!
                palm_dir_world=Vector((0.0, -0.88, -0.48)),
                grip_curl=0.92,
                shrug_boost_deg=10.0 * (1.0 - u) - 10.0 * u,
                palm_surface_offset=0.018,
            )

    # =========================================================================
    # 4. CORE, CARDIO & MOBILITY
    # =========================================================================
    elif arch == "plank_hold":
        # Forearm Plank: elbows/forearms/flat pronated palms AND toes planted flush ON TOP of gym mat!
        plank_elev_deg = 7.2 + 1.4 * u  # low athletic forearm plank so elbows rest flush on mat!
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
        arm_obj.location = Vector((0.0, 0.68 - ball_cur.y, 0.030 - ball_cur.z))
        poser.sync_deps()
        # Upper arms drop straight down to elbows resting FLUSH on mat, forearms & pronated palms flat forward!
        sh_y = poser.bone_world_pt("upper_arm.L", 0.0).y
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.165, sh_y - 0.31, 0.052)),
                Vector((s * 0.12, 0.25, -0.96)),  # elbows press directly DOWN onto mat!
                palm_dir_world=Vector((0.0, 0.0, -1.0)),  # pronated palms flat down on mat!
                grip_curl=0.06,
            )

    elif arch == "leg_raise_dragon":
        # Hanging Leg Raise: locked cleanly on pull-up bar, straight legs curl upward past 95 deg with pelvic tilt!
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
        # Legs swing cleanly forward-and-up from straight hang (4 deg) to above horizontal (102 deg!)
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
        arm_obj.location = Vector((0.0, 0.02 - sh_cur.y, (bar_z - 0.625) - sh_cur.z))
        poser.sync_deps()
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.30, 0.0, bar_z)),
                Vector((s * 0.72, 0.58, -0.38)),  # posterior-outward olecranon -> smooth slim armpit!
                palm_dir_world=Vector((0.0, -0.88, -0.48)),
                grip_curl=0.92,
                shrug_boost_deg=4.0,
                palm_surface_offset=0.018,
            )

    elif arch == "woodchopper":
        # High-to-Low Cable Woodchopper: athletic rotational stance sideways to high pulley (-X),
        # full thoracic & pelvic rotation chopping straight-armed from high pulley diagonally past opposite hip!
        body_x = 0.12
        arm_obj.location = Vector((body_x, 0.0, -0.04))
        pelv_yaw = -34.0 + 66.0 * u
        torso_twist = -28.0 + 58.0 * u
        poser.set_torso_chain(
            yaw_deg=pelv_yaw,
            pelvis_pitch=6.0 + 8.0 * u,
            spine_lo_pitch=8.0 + 10.0 * u,
            spine_hi_pitch=8.0 + 12.0 * u,
            chest_pitch=8.0 + 12.0 * u,
            neck_pitch=4.0 + 6.0 * u,
            head_pitch=2.0,
            spine_twist_deg=torso_twist,
        )
        _pin_standing_feet(
            poser, stance_half_x=0.22, ankle_y=0.02, ankle_z=0.098,
            toe_out_deg=14.0, yaw_deg=0.0, body_offset_x=body_x,
        )
        poser.sync_deps()
        # Long-lever outer circular chop arc: keeps BOTH arms straight (< 25 deg) & cable cleanly in front of torso!
        sh_mid = 0.5 * (poser.bone_world_pt("upper_arm.L", 0.0) + poser.bone_world_pt("upper_arm.R", 0.0))
        chop_ang = math.radians(-58.0 + 116.0 * u)  # -58 deg toward pulley -> +58 deg across opposite hip!
        elev_ang = math.radians(24.0 - 70.0 * u)    # +24 deg high -> -46 deg low outside hip!
        arc_r = 0.585
        grip_c = sh_mid + Vector((
            arc_r * math.sin(chop_ang) * math.cos(elev_ang),
            -arc_r * math.cos(chop_ang) * math.cos(elev_ang) - 0.04,
            arc_r * math.sin(elev_ang),
        ))
        poser.solve_arm_ik(
            "L", grip_c + Vector((0.0, 0.0, 0.032)), Vector((0.40, 0.30, -0.86)),
            palm_dir_world=Vector((-0.7, 0.7, 0.0)), grip_curl=0.92,
        )
        poser.solve_arm_ik(
            "R", grip_c + Vector((0.0, 0.0, -0.032)), Vector((-0.40, 0.30, -0.86)),
            palm_dir_world=Vector((0.7, 0.7, 0.0)), grip_curl=0.92,
        )

    elif arch == "ab_wheel":
        # Ab Wheel Rollout: knees 100% PINNED on mat (Y=+0.34, Z=0.068), STRAIGHT LOCKED ARMS
        # rolling cleanly from under shoulders out to full overhead hollow-body rollout!
        knee_y = 0.34
        knee_z = 0.068
        thigh_lean_deg = 6.0 + 58.0 * u   # 6 deg (kneeling tabletop) -> 64 deg (extended hollow plank!)
        torso_pitch_deg = 54.0 + 28.0 * u  # 54 deg -> 82 deg (long extended rollout!)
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
                foot_dir=Vector((0.0, 0.25, -0.97)),
                toe_dir=Vector((0.0, 0.96, -0.25)),
                foot_up=Vector((0.0, 0.95, 0.30)),
            )
        poser.sync_deps()
        # Solve exact straight-arm wheel position along mat from current shoulder world height!
        # Guarantees locked straight arms (elbow < 18 deg) & elevated elbows on EVERY frame!
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        wz = 0.018 + 0.095
        dz = sh_l.z - wz
        reach_target = 0.665
        horiz_reach = math.sqrt(max(0.01, reach_target * reach_target - dz * dz))
        # At u=0 wheel sits slightly ahead under shoulders; at u=1 full overhead rollout ahead of head!
        wheel_y = sh_l.y - horiz_reach
        for side, s in (("L", 1.0), ("R", -1.0)):
            poser.solve_arm_ik(
                side,
                Vector((s * 0.135, wheel_y, wz)),
                Vector((s * 0.72, 0.42, 0.54)).normalized(),  # outward-posterior elbow pole -> NEVER drops to mat!
                palm_dir_world=Vector((0.0, 0.0, -1.0)),
                grip_curl=0.92,
                palm_surface_offset=0.018,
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
        knee_r_y = 0.14
        knee_r_z = 0.068
        L_thigh = (arm_obj.data.bones["thigh.R"].tail_local - arm_obj.data.bones["thigh.R"].head_local).length
        # Back thigh pitches gently forward into hip-flexor stretch (10 -> 24 deg) around pinned back knee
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

        # Back Right leg: knee pinned on mat, shin flat along mat to +Y!
        poser.solve_leg_fk(
            "R",
            thigh_dir=Vector((0.0, math.sin(back_lean), -math.cos(back_lean))).normalized(),
            shin_dir=Vector((0.0, 1.0, 0.01)).normalized(),
            knee_fwd_hint=Vector((0.0, -1.0, 0.0)),
            foot_dir=Vector((0.0, 0.20, -0.98)),
            toe_dir=Vector((0.0, 0.96, -0.22)),
            foot_up=Vector((0.0, 0.95, 0.25)),
        )
        # Front Left foot planted FLAT on mat at Y=-0.46, Z_ankle=0.116 (sole at Z=0.018 mat top!)
        poser.solve_leg_ik(
            "L",
            Vector((0.155, -0.46, 0.116)),
            Vector((0.08, -1.0, 0.08)),
            foot_dir_world=Vector((0.0, -1.0, 0.0)),
            toe_dir_world=Vector((0.0, -1.0, 0.0)),
        )
        poser.sync_deps()
        # Textbook Half-Kneeling Thoracic Open-Book Rotation:
        # Right hand anchors on outside of front Left knee; Left arm sweeps straight & wide open behind torso!
        sh_l = poser.bone_world_pt("upper_arm.L", 0.0)
        kn_l = poser.bone_world_pt("shin.L", 0.0)
        poser.solve_arm_ik(
            "R",
            kn_l + Vector((0.04, -0.02, 0.04)),
            Vector((-0.65, 0.15, -0.74)),
            palm_dir_world=Vector((0.65, 0.35, -0.68)),
            grip_curl=0.25,
        )
        open_rad = math.radians(-12.0 + 132.0 * u)  # sweeps straight-arm from front-left all the way open behind!
        l_target = sh_l + Vector((0.57 * math.sin(open_rad), -0.57 * math.cos(open_rad), 0.02))
        l_pole = Vector((0.20 * math.cos(open_rad), 0.20 * math.sin(open_rad), -0.96)).normalized()
        l_palm = Vector((-math.cos(open_rad), -math.sin(open_rad), 0.10)).normalized()
        poser.solve_arm_ik("L", l_target, l_pole, palm_dir_world=l_palm, grip_curl=0.22)

    # =========================================================================
    # SYNC DYNAMIC EQUIPMENT (Dumbbells, Barbell, Ab Wheel, Dynamic Cables)
    # =========================================================================
    poser.sync_deps()
    _sync_dumbbells(poser, prop_ctx)

    if "barbell" in prop_ctx:
        if explicit_bar_pos is not None:
            _sync_barbell_at(prop_ctx, explicit_bar_pos)
        else:
            _sync_barbell_from_hands(poser, prop_ctx)

    if "ab_wheel" in prop_ctx:
        aw = prop_ctx["ab_wheel"]
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.020)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.020)
        mid = (pl + pr) * 0.5
        aw.location = Vector((mid.x, mid.y, 0.018 + 0.095))
        aw.rotation_euler = (0.0, 0.0, 0.0)

    if "cable_line" in prop_ctx:
        pl, _ = poser.hand_grip_transform("L", palm_offset=0.020)
        pr, _ = poser.hand_grip_transform("R", palm_offset=0.020)
        eq.update_dynamic_cable(
            prop_ctx["cable_line"],
            prop_ctx["pulley_pt"],
            [pl, pr],
            handle_style=prop_ctx.get("handle_style", "single"),
        )

    poser.sync_deps()
