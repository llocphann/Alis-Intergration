#!/usr/bin/env python3
"""Internal anatomical 30-bone human skeleton, smooth skinning & exact swing-twist IK solver.

Strictly internal to the Blender offline renderer (invisible & non-interactive for users).
Ensures anatomically accurate, continuous, volume-preserving joint articulation across all
3D exercise demos without detached limbs, twisted deltoids, or torn armpit creases.
"""
from __future__ import annotations

from collections import deque
import math

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

import render_body3d as rb

# Canonical 30-bone anatomical skeleton bone list
SPINE_BONES: tuple[str, ...] = (
    "pelvis",
    "spine_lower",
    "spine_upper",
    "chest",
    "neck",
    "head",
)
SIDE_ARM_BONES: tuple[str, ...] = (
    "clavicle",
    "upper_arm",
    "upper_arm_twist",
    "forearm",
    "forearm_twist",
    "hand",
    "fingers",
    "thumb",
)
SIDE_LEG_BONES: tuple[str, ...] = (
    "thigh",
    "shin",
    "foot",
    "toes",
)
ALL_BONE_NAMES: tuple[str, ...] = (
    SPINE_BONES
    + tuple(f"{b}.{s}" for s in ("L", "R") for b in SIDE_ARM_BONES)
    + tuple(f"{b}.{s}" for s in ("L", "R") for b in SIDE_LEG_BONES)
)


def _clamp(val: float, lo: float, hi: float) -> float:
    return lo if val < lo else (hi if val > hi else val)


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-8:
        return 1.0 if x >= edge1 else 0.0
    t = _clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _bbox_mid(pts: list[Vector], fallback: Vector) -> Vector:
    if not pts:
        return fallback.copy()
    return Vector((
        0.5 * (min(p.x for p in pts) + max(p.x for p in pts)),
        0.5 * (min(p.y for p in pts) + max(p.y for p in pts)),
        0.5 * (min(p.z for p in pts) + max(p.z for p in pts)),
    ))


def _mirror_x(v: Vector) -> Vector:
    return Vector((-v.x, v.y, v.z))


def sample_anatomical_joints(
    body: bpy.types.Object,
    target_h: float,
    gender: str = "male",
) -> dict[str, Vector]:
    """Sample symmetric, volume-centered anatomical joint pivots from the rest mesh.

    Uses bounding-box midpoints (immune to facial/hand vertex-density bias) and strict
    limb X-band isolation so hip pivots never capture hanging hand vertices.
    """
    is_female = str(gender or "").strip().lower() == "female"
    verts = [v.co.copy() for v in body.data.vertices]

    def _torso_mid(zn: float, fb_y: float) -> Vector:
        z = zn * target_h
        pts = [v for v in verts if abs(v.z - z) <= 0.018 and abs(v.x) <= 0.13]
        m = _bbox_mid(pts, Vector((0.0, fb_y, z)))
        return Vector((0.0, m.y, z))

    pelvis_head = _torso_mid(0.480, 0.016)
    pelvis_tail = _torso_mid(0.542, 0.010)
    spine_mid = _torso_mid(0.626, -0.004)
    chest_base = _torso_mid(0.728, 0.014)
    neck_base = _torso_mid(0.812, 0.028)
    # Cervical spine center (do not average facial vertices which pull Y far forward)
    neck_slice = [v for v in verts if 0.855 * target_h <= v.z <= 0.875 * target_h and abs(v.x) <= 0.075 and v.y > -0.065]
    neck_top_m = _bbox_mid(neck_slice, Vector((0.0, 0.008, 0.868 * target_h)))
    neck_top = Vector((0.0, _clamp(neck_top_m.y, -0.012, 0.028), 0.868 * target_h))
    head_top = Vector((0.0, neck_top.y - 0.012, 0.992 * target_h))

    # Measure Left side strictly inside anatomical limb bands, then mirror identically to Right
    def _left_leg_mid(zn: float, x_max: float, fb: Vector) -> Vector:
        z = zn * target_h
        pts = [v for v in verts if abs(v.z - z) <= 0.016 and 0.024 < v.x < x_max]
        m = _bbox_mid(pts, fb)
        return Vector((m.x, m.y, z))

    # Hip socket strictly excludes hanging arms/hands!
    hip_L = _left_leg_mid(0.493, 0.195 if is_female else 0.215, Vector((0.095 if is_female else 0.104, 0.015, 0.493 * target_h)))
    hip_L = Vector((
        _clamp(hip_L.x, 0.080 if is_female else 0.092, 0.108 if is_female else 0.114),
        _clamp(hip_L.y, -0.015, 0.035),
        0.493 * target_h,
    ))
    knee_L = _left_leg_mid(0.284, 0.210 if is_female else 0.240, Vector((0.112 if is_female else 0.138, 0.036, 0.284 * target_h)))
    ankle_L = _left_leg_mid(0.055, 0.220 if is_female else 0.250, Vector((0.132 if is_female else 0.183, 0.070, 0.055 * target_h)))

    foot_x_min = 0.085 if is_female else 0.120
    ball_pts = [v for v in verts if v.x > foot_x_min and v.z < 0.065 and -0.068 <= v.y <= -0.015]
    ball_m = _bbox_mid(ball_pts, Vector((0.155 if is_female else 0.236, -0.042, 0.025)))
    ball_L = Vector((ball_m.x, ball_m.y, 0.024))

    toe_pts = [v for v in verts if v.x > foot_x_min and v.z < 0.055 and v.y < -0.072]
    toe_m = _bbox_mid(toe_pts, Vector((0.160 if is_female else 0.244, -0.100, 0.018)))
    toe_tip_L = Vector((toe_m.x, min(toe_m.y, -0.096), 0.018))

    # Left arm & hand (strictly outside torso arm_split_x)
    def _left_arm_mid(zn: float, fb: Vector) -> Vector:
        z = zn * target_h
        sx = rb._arm_split_x(_clamp(zn, 0.44, 0.84), "female" if is_female else "male")
        pts = [v for v in verts if abs(v.z - z) <= 0.016 and v.x > sx]
        m = _bbox_mid(pts, fb)
        return Vector((m.x, m.y, z))

    sternum_L = Vector((0.024 if is_female else 0.028, chest_base.y - 0.020, 0.768 * target_h))
    if is_female:
        sh_pts = [v for v in verts if 0.758 * target_h <= v.z <= 0.788 * target_h and 0.145 <= v.x <= 0.215]
        sh_m = _bbox_mid(sh_pts, Vector((0.172, 0.032, 0.772 * target_h)))
        shoulder_L = Vector((_clamp(sh_m.x, 0.152, 0.188), _clamp(sh_m.y, 0.008, 0.040), 0.772 * target_h))
        elbow_L = _left_arm_mid(0.640, Vector((0.260, 0.050, 0.640 * target_h)))

        wrist_pts = [v for v in verts if 0.858 <= v.z <= 0.890 and v.x > 0.318]
        wrist_L = _bbox_mid(wrist_pts, Vector((0.352, -0.008, 0.874)))

        knuckle_pts = [v for v in verts if 0.785 <= v.z <= 0.812 and v.x > 0.355 and v.y > -0.092]
        knuckles_L = _bbox_mid(knuckle_pts, Vector((0.392, -0.036, 0.798)))

        finger_pts = [v for v in verts if 0.708 <= v.z <= 0.742 and v.x > 0.398]
        finger_tip_L = _bbox_mid(finger_pts, Vector((0.420, -0.042, 0.722)))

        thumb_base_pts = [v for v in verts if 0.828 <= v.z <= 0.858 and v.x > 0.330 and -0.108 <= v.y <= -0.065]
        thumb_base_L = _bbox_mid(thumb_base_pts, Vector((0.365, -0.082, 0.842)))
        thumb_tip_pts = [v for v in verts if 0.792 <= v.z <= 0.828 and v.x > 0.340 and v.y < -0.098]
        thumb_tip_L = _bbox_mid(thumb_tip_pts, Vector((0.378, -0.114, 0.808)))
    else:
        sh_pts = [v for v in verts if 0.758 * target_h <= v.z <= 0.788 * target_h and 0.165 <= v.x <= 0.235]
        sh_m = _bbox_mid(sh_pts, Vector((0.194, 0.026, 0.772 * target_h)))
        shoulder_L = Vector((_clamp(sh_m.x, 0.184, 0.204), _clamp(sh_m.y, 0.008, 0.036), 0.772 * target_h))
        elbow_L = _left_arm_mid(0.640, Vector((0.312, 0.026, 0.640 * target_h)))
        wrist_pts = [v for v in verts if 0.896 <= v.z <= 0.922 and v.x > 0.355]
        wrist_L = _bbox_mid(wrist_pts, Vector((0.398, -0.060, 0.908)))

        knuckle_pts = [v for v in verts if 0.825 <= v.z <= 0.852 and v.x > 0.385 and v.y > -0.118]
        knuckles_L = _bbox_mid(knuckle_pts, Vector((0.436, -0.072, 0.838)))

        finger_pts = [v for v in verts if 0.755 <= v.z <= 0.782 and v.x > 0.420]
        finger_tip_L = _bbox_mid(finger_pts, Vector((0.450, -0.088, 0.766)))

        thumb_base_pts = [v for v in verts if 0.865 <= v.z <= 0.895 and v.x > 0.375 and -0.125 <= v.y <= -0.095]
        thumb_base_L = _bbox_mid(thumb_base_pts, Vector((0.405, -0.106, 0.880)))
        thumb_tip_pts = [v for v in verts if 0.832 <= v.z <= 0.868 and v.x > 0.380 and v.y < -0.132]
        thumb_tip_L = _bbox_mid(thumb_tip_pts, Vector((0.420, -0.148, 0.848)))

    joints: dict[str, Vector] = {
        "pelvis_head": pelvis_head,
        "pelvis_tail": pelvis_tail,
        "spine_mid": spine_mid,
        "chest_base": chest_base,
        "neck_base": neck_base,
        "neck_top": neck_top,
        "head_top": head_top,
    }

    left_pairs = {
        "hip": hip_L,
        "knee": knee_L,
        "ankle": ankle_L,
        "ball": ball_L,
        "toe_tip": toe_tip_L,
        "sternum": sternum_L,
        "shoulder": shoulder_L,
        "upper_arm_mid": shoulder_L.lerp(elbow_L, 0.50),
        "elbow": elbow_L,
        "forearm_mid": elbow_L.lerp(wrist_L, 0.50),
        "wrist": wrist_L,
        "knuckles": knuckles_L,
        "finger_tip": finger_tip_L,
        "thumb_base": thumb_base_L,
        "thumb_tip": thumb_tip_L,
    }
    for key, vec_l in left_pairs.items():
        joints[f"{key}.L"] = vec_l.copy()
        joints[f"{key}.R"] = _mirror_x(vec_l)

    return joints


def _build_mesh_adjacency(mesh: bpy.types.Mesh) -> list[list[int]]:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    adj: list[list[int]] = [[] for _ in range(len(bm.verts))]
    for v in bm.verts:
        adj[v.index] = [e.other_vert(v).index for e in v.link_edges]
    bm.free()
    return adj


def _smooth_and_clean_weights(
    body: bpy.types.Object,
    arm_obj: bpy.types.Object,
    joints: dict[str, Vector],
    target_h: float,
    gender: str = "male",
) -> None:
    """Clean cross-gap leakage with smoothstep feathering and mesh-topology Laplacian smoothing."""
    g_key = "female" if str(gender or "").strip().lower() == "female" else "male"
    is_female = g_key == "female"
    mesh = body.data
    vgroups = body.vertex_groups
    for bname in ALL_BONE_NAMES:
        if bname not in vgroups:
            vgroups.new(name=bname)
    idx_to_name = {vg.index: vg.name for vg in vgroups}
    n_verts = len(mesh.vertices)

    # Read raw heat-diffusion weights into dict per vertex
    weights: list[dict[str, float]] = [{} for _ in range(n_verts)]
    for v in mesh.vertices:
        d: dict[str, float] = {}
        for g in v.groups:
            if g.weight > 1e-6:
                bname = idx_to_name.get(g.group, "")
                if bname:
                    d[bname] = float(g.weight)
        weights[v.index] = d

    torso_set = set(SPINE_BONES)
    arm_names = {
        "L": {f"{b}.L" for b in SIDE_ARM_BONES},
        "R": {f"{b}.R" for b in SIDE_ARM_BONES},
    }
    distal_arm_names = {
        "L": {f"{b}.L" for b in ("upper_arm_twist", "forearm", "forearm_twist", "hand", "fingers", "thumb")},
        "R": {f"{b}.R" for b in ("upper_arm_twist", "forearm", "forearm_twist", "hand", "fingers", "thumb")},
    }
    leg_names = {
        "L": {f"{b}.L" for b in SIDE_LEG_BONES},
        "R": {f"{b}.R" for b in SIDE_LEG_BONES},
    }

    bone_segs = [(b.name, b.head_local.copy(), b.tail_local.copy()) for b in arm_obj.data.bones]

    # 1. Remove impossible cross-air-gap weight leaks using smooth feathering (ZERO cliff cuts!)
    for v in mesh.vertices:
        co = v.co
        zn = co.z / target_h
        ax = abs(co.x)
        side = "L" if co.x >= 0.0 else "R"
        other = "R" if side == "L" else "L"
        split_x = rb._arm_split_x(_clamp(zn, 0.44, 0.84), g_key)
        w = weights[v.index]

        # Never allow opposite-side limb bones to cross the midline past 1.5cm
        if ax > 0.016:
            for b in arm_names[other] | leg_names[other]:
                w.pop(b, None)

        # Arm domain below armpit (strictly zn >= 0.38 so outer feet are never touched!): strip torso & legs
        if ax > split_x + 0.008 and 0.38 <= zn < 0.72:
            keep_torso = _smoothstep(0.665, 0.725, zn)
            for b in list(w.keys()):
                if b in leg_names["L"] or b in leg_names["R"]:
                    w.pop(b, None)
                elif b in torso_set:
                    if keep_torso <= 1e-4:
                        w.pop(b, None)
                    else:
                        w[b] *= keep_torso

        # Torso & legs strictly inside arm split: never let distal arm/hand leak across air gap
        if ax < split_x - 0.006:
            for b in distal_arm_names["L"] | distal_arm_names["R"]:
                w.pop(b, None)

        # C1-continuous anatomical glenoid/axilla separation STRICTLY on the torso side of the air gap!
        # Never touch free-arm vertices (ax > split_x below armpit crease zn < 0.72), while preventing
        # upper_arm from dragging the lateral ribcage/lats sideways during 180 deg overhead poses.
        if 0.56 <= zn <= 0.80 and ax <= split_x + 0.004:
            # Smoothly enable upper_arm only high up near the deltoid/axilla seam (zn > 0.735)
            # and strictly at the outer torso border (ax -> split_x)
            t_x = _smoothstep(split_x - 0.036, split_x + 0.012, ax)
            t_z = _smoothstep(0.732, 0.790, zn)
            ua_cap = 0.45 * t_x * t_z
            ua_name = f"upper_arm.{side}"
            if ua_name in w and w[ua_name] > ua_cap:
                excess = w[ua_name] - ua_cap
                if ua_cap <= 1e-4:
                    w.pop(ua_name, None)
                else:
                    w[ua_name] = ua_cap
                clav_share = 0.38 * _smoothstep(0.700, 0.775, zn)
                chest_share = _smoothstep(0.675, 0.725, zn) * (1.0 - clav_share)
                spine_share = max(0.0, 1.0 - clav_share - chest_share)
                if clav_share > 1e-4:
                    w[f"clavicle.{side}"] = w.get(f"clavicle.{side}", 0.0) + excess * clav_share
                if chest_share > 1e-4:
                    w["chest"] = w.get("chest", 0.0) + excess * chest_share
                if spine_share > 1e-4:
                    w["spine_upper"] = w.get("spine_upper", 0.0) + excess * spine_share
            uat_name = f"upper_arm_twist.{side}"
            if uat_name in w:
                ex_t = w.pop(uat_name)
                w["chest"] = w.get("chest", 0.0) + ex_t * 0.70
                w["spine_upper"] = w.get("spine_upper", 0.0) + ex_t * 0.30

        # Lower body below waist (zn < 0.46): no upper-body or arm weights
        if zn < 0.455 and ax < 0.25:
            for b in list(w.keys()):
                if b in arm_names["L"] or b in arm_names["R"] or b in ("spine_lower", "spine_upper", "chest", "neck", "head"):
                    w.pop(b, None)

        # Head & neck strictly above shoulders (zn > 0.845, ax < 0.13): no arm/clavicle pull
        if zn > 0.845 and ax < 0.13:
            for b in arm_names["L"] | arm_names["R"]:
                w.pop(b, None)

        # Hand / fingers / thumb anatomical refinement so fingers & thumb curl crisply around grips
        hand_ax_min = 0.315 if is_female else 0.355
        hand_z_top = 0.895 if is_female else 0.935
        if ax > hand_ax_min and co.z < hand_z_top:
            # Strip everything except distal forearm & hand bones
            allowed_hand = {f"forearm_twist.{side}", f"hand.{side}", f"fingers.{side}", f"thumb.{side}"}
            for b in list(w.keys()):
                if b not in allowed_hand:
                    w.pop(b, None)
            if is_female:
                if co.z < 0.858:
                    is_thumb = co.y < -0.090 and co.z >= 0.795 and ax <= 0.405
                    if is_thumb:
                        t_th = _smoothstep(-0.085, -0.105, co.y) * _smoothstep(0.792, 0.810, co.z)
                        w.clear()
                        w[f"thumb.{side}"] = t_th
                        w[f"hand.{side}"] = 1.0 - t_th
                    else:
                        t_fing = _smoothstep(0.804, 0.778, co.z)
                        t_wrist = _smoothstep(0.848, 0.878, co.z)
                        w.clear()
                        if t_fing > 1e-3:
                            w[f"fingers.{side}"] = t_fing
                        if t_wrist > 1e-3:
                            w[f"forearm_twist.{side}"] = t_wrist * 0.45
                        w[f"hand.{side}"] = max(0.0, 1.0 - t_fing - t_wrist * 0.45)
            else:
                # Explicit smooth anatomical blend inside hand (keep index finger z<0.842 / ax>0.432 cleanly off thumb!)
                if co.z < 0.898:
                    is_thumb = co.y < -0.118 and co.z >= 0.844 and ax <= 0.434
                    if is_thumb:
                        t_th = _smoothstep(-0.114, -0.132, co.y) * _smoothstep(0.840, 0.854, co.z)
                        w.clear()
                        w[f"thumb.{side}"] = t_th
                        w[f"hand.{side}"] = 1.0 - t_th
                    else:
                        t_fing = _smoothstep(0.846, 0.820, co.z)
                        t_wrist = _smoothstep(0.880, 0.910, co.z)
                        w.clear()
                        if t_fing > 1e-3:
                            w[f"fingers.{side}"] = t_fing
                        if t_wrist > 1e-3:
                            w[f"forearm_twist.{side}"] = t_wrist * 0.45
                        w[f"hand.{side}"] = max(0.0, 1.0 - t_fing - t_wrist * 0.45)

        # Foot / toes anatomical crease refinement at ball of foot (y ~ -0.048)
        if co.z < 0.085 and ax > (0.080 if is_female else 0.100):
            allowed_foot = {f"shin.{side}", f"foot.{side}", f"toes.{side}"}
            for b in list(w.keys()):
                if b not in allowed_foot:
                    w.pop(b, None)
            if co.y < -0.025 and co.z < 0.062:
                t_toe = _smoothstep(-0.032, -0.068, co.y)
                w.clear()
                if t_toe > 1e-3:
                    w[f"toes.{side}"] = t_toe
                if (1.0 - t_toe) > 1e-3:
                    w[f"foot.{side}"] = 1.0 - t_toe

    # 2. Repair any emptied vertices by nearest valid anatomical bone segment
    zero_repaired = 0
    for v in mesh.vertices:
        w = weights[v.index]
        tot = sum(w.values())
        if tot > 1e-5:
            inv = 1.0 / tot
            for k in list(w.keys()):
                w[k] *= inv
            continue
        zero_repaired += 1
        co = v.co
        zn = co.z / target_h
        ax = abs(co.x)
        side = "L" if co.x >= 0.0 else "R"
        split_x = rb._arm_split_x(_clamp(zn, 0.44, 0.84), g_key)
        is_arm = ax > split_x + 0.008 and zn >= 0.36
        best_b = "pelvis"
        best_d2 = 1e9
        for bname, h0, t0 in bone_segs:
            if is_arm and bname not in arm_names[side]:
                continue
            if not is_arm and (bname in arm_names["L"] or bname in arm_names["R"]):
                continue
            seg = t0 - h0
            sl2 = seg.length_squared
            k = _clamp((co - h0).dot(seg) / sl2, 0.0, 1.0) if sl2 > 1e-8 else 0.0
            d2 = (co - (h0 + seg * k)).length_squared
            if d2 < best_d2:
                best_d2 = d2
                best_b = bname
        w[best_b] = 1.0

    # 3. Mesh-topology Laplacian weight smoothing (never leaks across air gaps!)
    adj = _build_mesh_adjacency(mesh)
    # Use extra smoothing strength around major high-ROM joints (shoulders/armpits/hips/elbows/knees)
    joint_centers = [
        joints["shoulder.L"], joints["shoulder.R"],
        joints["hip.L"], joints["hip.R"],
        joints["elbow.L"], joints["elbow.R"],
        joints["knee.L"], joints["knee.R"],
    ]
    smooth_alpha = [0.0] * n_verts
    for v in mesh.vertices:
        co = v.co
        # Keep crisp finger/toe crease transitions lighter, smooth shoulders/hips/elbows/knees generously
        if abs(co.x) > (0.34 if is_female else 0.38) and co.z < (0.85 if is_female else 0.89):
            smooth_alpha[v.index] = 0.12
        elif co.z < 0.075:
            smooth_alpha[v.index] = 0.14
        else:
            d_min = min((co - jc).length for jc in joint_centers)
            smooth_alpha[v.index] = 0.36 if d_min < 0.15 else 0.20

    for _pass in range(5):
        next_weights: list[dict[str, float]] = [{} for _ in range(n_verts)]
        for vi in range(n_verts):
            nbrs = adj[vi]
            if not nbrs:
                next_weights[vi] = dict(weights[vi])
                continue
            alpha = smooth_alpha[vi]
            acc: dict[str, float] = {}
            for k, val in weights[vi].items():
                acc[k] = val * (1.0 - alpha)
            inv_n = alpha / float(len(nbrs))
            for ni in nbrs:
                for k, val in weights[ni].items():
                    acc[k] = acc.get(k, 0.0) + val * inv_n
            # Keep top-4 influences per vertex and re-normalize
            items = sorted(((k, val) for k, val in acc.items() if val > 1e-4), key=lambda kv: kv[1], reverse=True)[:4]
            tot = sum(val for _, val in items)
            if tot > 1e-6:
                inv_t = 1.0 / tot
                next_weights[vi] = {k: val * inv_t for k, val in items}
            else:
                next_weights[vi] = dict(weights[vi])
        weights = next_weights

    # 4. Write cleaned, normalized weights back to Blender vertex groups
    for vg in vgroups:
        vg.remove(list(range(n_verts)))
    for vi, w in enumerate(weights):
        for bname, val in w.items():
            vgroups[bname].add([vi], val, "REPLACE")

    zero_pct = 100.0 * zero_repaired / max(1, n_verts)
    if zero_pct > 2.5:
        raise RuntimeError(f"Skeleton auto-weight fallback too high: {zero_pct:.2f}%")


def build_internal_skeleton(
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    joints: dict[str, Vector],
    target_h: float,
    gender: str = "male",
) -> bpy.types.Object:
    """Build the 30-bone internal anatomical skeleton with Delta-Mush corrective smoothing."""
    scene = bpy.context.scene
    arm_data = bpy.data.armatures.new("DemoArmatureData")
    arm_obj = bpy.data.objects.new("DemoArmature", arm_data)
    scene.collection.objects.link(arm_obj)
    arm_obj.location = (0.0, 0.0, 0.0)
    # Strictly internal: never visible in renders
    arm_obj.hide_render = True

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    # (name, head, tail, parent_name, use_connect, z_roll_hint)
    specs: list[tuple[str, Vector, Vector, str | None, bool, Vector]] = [
        ("pelvis", joints["pelvis_head"], joints["pelvis_tail"], None, False, Vector((0.0, -1.0, 0.0))),
        ("spine_lower", joints["pelvis_tail"], joints["spine_mid"], "pelvis", True, Vector((0.0, -1.0, 0.0))),
        ("spine_upper", joints["spine_mid"], joints["chest_base"], "spine_lower", True, Vector((0.0, -1.0, 0.0))),
        ("chest", joints["chest_base"], joints["neck_base"], "spine_upper", True, Vector((0.0, -1.0, 0.0))),
        ("neck", joints["neck_base"], joints["neck_top"], "chest", True, Vector((0.0, -1.0, 0.0))),
        ("head", joints["neck_top"], joints["head_top"], "neck", True, Vector((0.0, -1.0, 0.0))),
    ]
    for side in ("L", "R"):
        specs.extend([
            # Legs: +Z_local = posterior (+Y world) -> +X_local = Left
            (f"thigh.{side}", joints[f"hip.{side}"], joints[f"knee.{side}"], "pelvis", False, Vector((0.0, 1.0, 0.0))),
            (f"shin.{side}", joints[f"knee.{side}"], joints[f"ankle.{side}"], f"thigh.{side}", True, Vector((0.0, 1.0, 0.0))),
            # Foot & toes: +Z_local = upward (+Z world)
            (f"foot.{side}", joints[f"ankle.{side}"], joints[f"ball.{side}"], f"shin.{side}", True, Vector((0.0, 0.0, 1.0))),
            (f"toes.{side}", joints[f"ball.{side}"], joints[f"toe_tip.{side}"], f"foot.{side}", True, Vector((0.0, 0.0, 1.0))),
            # Arms & hands: +Z_local = posterior / elbow-tip (+Y world)
            (f"clavicle.{side}", joints[f"sternum.{side}"], joints[f"shoulder.{side}"], "chest", False, Vector((0.0, 1.0, 0.0))),
            (f"upper_arm.{side}", joints[f"shoulder.{side}"], joints[f"upper_arm_mid.{side}"], f"clavicle.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"upper_arm_twist.{side}", joints[f"upper_arm_mid.{side}"], joints[f"elbow.{side}"], f"upper_arm.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"forearm.{side}", joints[f"elbow.{side}"], joints[f"forearm_mid.{side}"], f"upper_arm_twist.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"forearm_twist.{side}", joints[f"forearm_mid.{side}"], joints[f"wrist.{side}"], f"forearm.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"hand.{side}", joints[f"wrist.{side}"], joints[f"knuckles.{side}"], f"forearm_twist.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"fingers.{side}", joints[f"knuckles.{side}"], joints[f"finger_tip.{side}"], f"hand.{side}", True, Vector((0.0, 1.0, 0.0))),
            (f"thumb.{side}", joints[f"thumb_base.{side}"], joints[f"thumb_tip.{side}"], f"hand.{side}", False, Vector((0.0, 0.0, 1.0))),
        ])

    ebones = arm_data.edit_bones
    created: dict[str, bpy.types.EditBone] = {}
    for bname, head, tail, parent_name, connected, z_hint in specs:
        eb = ebones.new(bname)
        eb.head = head
        eb.tail = tail if (tail - head).length > 1e-4 else (head + Vector((0.0, 0.0, 0.05)))
        eb.align_roll(z_hint)
        if parent_name and parent_name in created:
            eb.parent = created[parent_name]
            eb.use_connect = connected
        created[bname] = eb

    bpy.ops.object.mode_set(mode="OBJECT")

    # Bind eyes rigidly 100% to head bone
    for eye in eyes:
        eye.parent = arm_obj
        eye.matrix_parent_inverse = Matrix.Identity(4)
        eye.vertex_groups.clear()
        vg_h = eye.vertex_groups.new(name="head")
        vg_h.add(list(range(len(eye.data.vertices))), 1.0, "REPLACE")
        mod_a = eye.modifiers.new("EyeArmature", type="ARMATURE")
        mod_a.object = arm_obj

    # Temporarily set MULTIRES viewport to 0 during heat-diffusion binding
    multires_prev: list[tuple[bpy.types.Modifier, int, int]] = []
    for mod in body.modifiers:
        if mod.type == "MULTIRES":
            multires_prev.append((mod, mod.levels, mod.render_levels))
            mod.levels = 0

    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")

    for mod, lv, rlv in multires_prev:
        mod.levels = lv
        mod.render_levels = rlv

    _smooth_and_clean_weights(body, arm_obj, joints, target_h, gender=gender)

    # Configure Modifier Stack: ARMATURE (LBS) -> CORRECTIVE_SMOOTH (Base-Cage Delta Mush) -> MULTIRES
    # Using LBS + Base-Cage Delta Mush eliminates Dual-Quaternion overhead armpit/lat ballooning while
    # preserving crisp smooth muscle volume across elbows, knees, hips, and shoulders!
    arm_mod = None
    for mod in body.modifiers:
        if mod.type == "ARMATURE":
            mod.use_deform_preserve_volume = False
            arm_mod = mod
            break
    if arm_mod is not None:
        while body.modifiers.find(arm_mod.name) > 0:
            bpy.context.view_layer.objects.active = body
            bpy.ops.object.modifier_move_up(modifier=arm_mod.name)

    cs = body.modifiers.new("CorrectiveSmooth", type="CORRECTIVE_SMOOTH")
    cs.factor = 0.65
    cs.iterations = 10
    cs.smooth_type = "LENGTH_WEIGHTED"
    cs.use_only_smooth = False
    cs.rest_source = "BIND"
    # Exclude distal fingers & thumb from CorrectiveSmooth so multi-joint GripFist Shape Keys
    # preserve razor-crisp closed knuckles & wrapped fingertips around bars/dumbbells!
    cs_excl = _build_grip_shape_keys_and_cs_mask(body, arm_obj, gender=gender)
    cs.vertex_group = cs_excl
    cs.invert_vertex_group = True
    # Place CorrectiveSmooth at index 1 (immediately after ARMATURE, BEFORE MULTIRES) so Delta Mush
    # operates on the 10.5k base cage with strong anatomical crease smoothing and zero bind mismatch!
    bpy.context.view_layer.objects.active = body
    while body.modifiers.find(cs.name) > 1:
        bpy.ops.object.modifier_move_up(modifier=cs.name)
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.correctivesmooth_bind(modifier=cs.name)

    return arm_obj


def _build_grip_shape_keys_and_cs_mask(
    mesh_obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    gender: str = "male",
) -> str:
    """Build anatomical multi-joint (MCP+PIP+DIP+Thumb) GripHalf & GripFist Shape Keys for L/R hands.

    Evaluates in rest pose before Armature so closed fists wrap 360 deg around cylindrical bars,
    dumbbells, kettlebells & handles cleanly while keeping exact 30-bone rig count & zero tearing.
    """
    is_female = str(gender or "").strip().lower() == "female"
    mesh = mesh_obj.data
    if mesh.shape_keys is None:
        mesh_obj.shape_key_add(name="Basis", from_mix=False)

    # Create or reset non-bone CorrectiveSmooth exclusion mask for distal fingers/thumb
    cs_mask_name = "_CS_ExcludeFist"
    if cs_mask_name in mesh_obj.vertex_groups:
        mesh_obj.vertex_groups.remove(mesh_obj.vertex_groups[cs_mask_name])
    cs_vg = mesh_obj.vertex_groups.new(name=cs_mask_name)

    vgroups = {vg.index: vg.name for vg in mesh_obj.vertex_groups}
    # Precompute hand/finger/thumb vertex bone weights
    hand_weights: dict[str, dict[int, float]] = {}
    for side in ("L", "R"):
        for bn in (f"hand.{side}", f"fingers.{side}", f"thumb.{side}"):
            hand_weights[bn] = {}
    for v in mesh.vertices:
        for g in v.groups:
            bn = vgroups.get(g.group, "")
            if bn in hand_weights and g.weight > 1e-4:
                hand_weights[bn][v.index] = float(g.weight)

    def _rot_around(pt: Vector, origin: Vector, axis: Vector, rad: float) -> Vector:
        return origin + (Quaternion(axis, rad) @ (pt - origin))

    for side, s in (("L", 1.0), ("R", -1.0)):
        hb = arm_obj.data.bones[f"hand.{side}"]
        fb = arm_obj.data.bones[f"fingers.{side}"]
        tb = arm_obj.data.bones[f"thumb.{side}"]
        hm = hb.matrix_local.to_3x3().normalized()
        hx = hm.col[0].normalized()   # L: dorsum, R: palm
        hy = hm.col[1].normalized()   # wrist -> knuckles -> fingertips
        hz = hm.col[2].normalized()   # thumb(-Z) -> pinky(+Z)
        palm_in = (-hx if side == "L" else hx).normalized()
        kn = hb.tail_local.copy()
        f_len = max(0.055, (fb.tail_local - fb.head_local).length)
        pip_y = f_len * 0.44
        dip_y = f_len * 0.74
        # Joint axis for curling fingers INWARD toward palm:
        # On L (s=+1): Quaternion(hz, +rad) rotates hy toward -hx = palm_in.
        # On R (s=-1): Quaternion(hz, -rad) rotates hy toward +hx = palm_in.
        curl_axis = (hz * s).normalized()

        # Thumb CMC pivot just inside base of thenar eminence
        th_base = tb.head_local.copy() - palm_in * 0.004 + hz * 0.008

        sk_half = mesh_obj.shape_key_add(name=f"GripHalf.{side}", from_mix=False)
        sk_fist = mesh_obj.shape_key_add(name=f"GripFist.{side}", from_mix=False)
        sk_half.value = 0.0
        sk_fist.value = 0.0

        f_map = hand_weights[f"fingers.{side}"]
        t_map = hand_weights[f"thumb.{side}"]
        h_map = hand_weights[f"hand.{side}"]

        # Finger curl angles (MCP, PIP, DIP) in degrees for Half (relaxed) and Fist (tight bar wrap)
        # Note: female fingers are slightly longer (0.078m vs 0.071m), so slightly tighter PIP wraps snugly
        pip_fist = 92.0 if is_female else 88.0
        configs = (
            (sk_half, 36.0, 44.0, 22.0, 32.0, 14.0),
            (sk_fist, 76.0, pip_fist, 46.0, 66.0, 28.0),
        )

        for v in mesh.vertices:
            vi = v.index
            wf = f_map.get(vi, 0.0)
            wt = t_map.get(vi, 0.0)
            wh = h_map.get(vi, 0.0)
            if wf < 1e-4 and wt < 1e-4 and wh < 1e-4:
                continue

            co = v.co.copy()
            rel = co - kn
            p_dist = rel.dot(hy)
            p_pinky = rel.dot(hz)

            # Determine finger vs thumb blend strictly from weights + anatomical coordinate split
            is_thumb_region = wt > 0.05 and p_dist < 0.008 and p_pinky < -0.028
            is_finger_region = (wf > 0.02 or p_dist > -0.004) and not is_thumb_region and (wf + wh > 0.25)

            if is_finger_region:
                # Smooth ramp across MCP knuckle crease so knuckle skin bends cleanly without pinching
                w_mcp = _smoothstep(-0.006, 0.008, p_dist) * _smoothstep(0.0, 0.20, wf + max(0.0, p_dist * 15.0))
                w_pip = _smoothstep(pip_y - 0.008, pip_y + 0.008, p_dist) * w_mcp
                w_dip = _smoothstep(dip_y - 0.007, dip_y + 0.007, p_dist) * w_mcp
                if w_mcp > 1e-3:
                    cs_vg.add([vi], min(1.0, w_mcp), "REPLACE")
                    for sk_block, mcp_d, pip_d, dip_d, _th_opp, _th_add in configs:
                        p = co.copy()
                        # 1. MCP rotation around knuckle crease
                        mcp_orig = kn + hz * p_pinky
                        p = _rot_around(p, mcp_orig, curl_axis, math.radians(mcp_d * w_mcp))
                        # 2. PIP rotation around transformed PIP crease
                        if w_pip > 1e-3:
                            pip_orig = _rot_around(kn + hy * pip_y + hz * p_pinky, mcp_orig, curl_axis, math.radians(mcp_d))
                            p = _rot_around(p, pip_orig, curl_axis, math.radians(pip_d * w_pip))
                        # 3. DIP rotation around transformed DIP crease
                        if w_dip > 1e-3:
                            pip_orig = _rot_around(kn + hy * pip_y + hz * p_pinky, mcp_orig, curl_axis, math.radians(mcp_d))
                            dip_orig0 = _rot_around(kn + hy * dip_y + hz * p_pinky, mcp_orig, curl_axis, math.radians(mcp_d))
                            dip_orig = _rot_around(dip_orig0, pip_orig, curl_axis, math.radians(pip_d))
                            p = _rot_around(p, dip_orig, curl_axis, math.radians(dip_d * w_dip))
                        sk_block.data[vi].co = p
            elif is_thumb_region:
                # Feather thumb rotation smoothly away from palm/web crease to avoid web-edge stretching
                th_len = max(0.030, (tb.tail_local - tb.head_local).length)
                th_dir = (tb.tail_local - tb.head_local).normalized()
                t_along = _clamp((co - tb.head_local).dot(th_dir) / th_len, 0.0, 1.4)
                w_th = _clamp(wt, 0.0, 1.0) * _smoothstep(-0.08, 0.35, t_along)
                if w_th > 1e-3:
                    cs_vg.add([vi], w_th, "REPLACE")
                    w_ip = _smoothstep(0.48, 0.95, t_along) * w_th
                    for sk_block, _m, _p, _d, th_opp_d, th_add_d in configs:
                        p = co.copy()
                        # 1. Oppose thumb forward into palm space toward bar top
                        p = _rot_around(p, th_base, hy, s * math.radians(th_opp_d * w_th))
                        # 2. Adduct thumb distally/inward across bar toward curled index finger
                        p = _rot_around(p, th_base, palm_in, -s * math.radians(th_add_d * w_th))
                        # 3. Gentle distal thumb IP flexion pressing thumb pad onto bar
                        if w_ip > 1e-3:
                            ip_orig = _rot_around(
                                _rot_around(tb.head_local.lerp(tb.tail_local, 0.55), th_base, hy, s * math.radians(th_opp_d)),
                                th_base, palm_in, -s * math.radians(th_add_d)
                            )
                            p = _rot_around(p, ip_orig, curl_axis, math.radians(22.0 * w_ip))
                        sk_block.data[vi].co = p

    return cs_mask_name


def add_mask_deform_modifiers(mask_obj: bpy.types.Object, arm_obj: bpy.types.Object, gender: str = "male") -> None:
    """Attach matching LBS ARMATURE + GripFist Shape Keys + Delta-Mush CORRECTIVE_SMOOTH to mask mesh."""
    mask_obj.parent = arm_obj
    mask_obj.matrix_parent_inverse = Matrix.Identity(4)
    cs_excl = _build_grip_shape_keys_and_cs_mask(mask_obj, arm_obj, gender=gender)
    arm_mod = mask_obj.modifiers.new("MaskArmature", type="ARMATURE")
    arm_mod.object = arm_obj
    arm_mod.use_deform_preserve_volume = False

    cs = mask_obj.modifiers.new("MaskCorrectiveSmooth", type="CORRECTIVE_SMOOTH")
    cs.factor = 0.65
    cs.iterations = 10
    cs.smooth_type = "LENGTH_WEIGHTED"
    cs.use_only_smooth = False
    cs.rest_source = "ORCO"
    cs.vertex_group = cs_excl
    cs.invert_vertex_group = True


# ---------------------------------------------------------------------------
# Exact Orthonormal Basis Poser + Swing-Twist 2-Bone Arm & Leg IK Solver
# ---------------------------------------------------------------------------

def basis_from_aim_and_z(aim_dir: Vector, z_hint: Vector) -> Matrix:
    """Construct right-handed 3x3 basis with col[1]=+Y=aim_dir and col[2]=+Z aligned to z_hint."""
    y = aim_dir.normalized()
    z = z_hint - y * z_hint.dot(y)
    if z.length < 1e-5:
        fb = Vector((0.0, 1.0, 0.0)) if abs(y.y) < 0.9 else Vector((1.0, 0.0, 0.0))
        z = fb - y * fb.dot(y)
    z.normalize()
    x = y.cross(z).normalized()
    z = x.cross(y).normalized()
    return Matrix((x, y, z)).transposed()


def _qaxis(ax: tuple[float, float, float], deg: float) -> Quaternion:
    return Quaternion(Vector(ax), math.radians(deg))


def _qx(deg: float) -> Quaternion:
    return _qaxis((1.0, 0.0, 0.0), deg)


def _qy(deg: float) -> Quaternion:
    return _qaxis((0.0, 1.0, 0.0), deg)


def _qz(deg: float) -> Quaternion:
    return _qaxis((0.0, 0.0, 1.0), deg)


def _signed_angle_around(v_from: Vector, v_to: Vector, axis: Vector) -> float:
    """Signed angle in radians rotating v_from to v_to around unit axis."""
    u = axis.normalized()
    a = v_from - u * v_from.dot(u)
    b = v_to - u * v_to.dot(u)
    if a.length < 1e-6 or b.length < 1e-6:
        return 0.0
    a.normalize()
    b.normalize()
    sin_v = u.dot(a.cross(b))
    cos_v = _clamp(a.dot(b), -1.0, 1.0)
    return math.atan2(sin_v, cos_v)


class SkeletonPoser:
    """Exact armature-space orthonormal poser with analytical 2-bone arm & leg IK."""

    def __init__(self, arm_obj: bpy.types.Object) -> None:
        self.arm_obj = arm_obj
        self.applied: dict[str, Quaternion] = {}
        self._rest_mat: dict[str, Matrix] = {
            b.name: b.matrix_local.to_3x3().normalized() for b in arm_obj.data.bones
        }
        self._rest_q: dict[str, Quaternion] = {
            name: m.to_quaternion() for name, m in self._rest_mat.items()
        }

    def _set_grip_shape_keys(self, side: str, grip_curl: float) -> bool:
        """Drive GripHalf & GripFist Shape Keys on rigged body & mask meshes; returns True if present."""
        c = _clamp(grip_curl, 0.0, 1.0)
        # Piecewise smooth blend: 0..0.45 -> Basis->GripHalf, 0.45..1.0 -> GripHalf->GripFist (zero chord shrinkage!)
        if c <= 0.45:
            w_half = c / 0.45
            w_fist = 0.0
        else:
            t = (c - 0.45) / 0.55
            w_half = 1.0 - t
            w_fist = t
        found = False
        for obj in bpy.data.objects:
            if obj.type != "MESH" or obj.parent is not self.arm_obj:
                continue
            sk_data = getattr(obj.data, "shape_keys", None)
            if sk_data is None:
                continue
            kb = sk_data.key_blocks
            kh = kb.get(f"GripHalf.{side}")
            kf = kb.get(f"GripFist.{side}")
            if kh is not None and kf is not None:
                kh.value = w_half
                kf.value = w_fist
                found = True
        return found

    def reset(self) -> None:
        self.arm_obj.location = (0.0, 0.0, 0.0)
        self.arm_obj.rotation_euler = (0.0, 0.0, 0.0)
        self.applied.clear()
        for pb in self.arm_obj.pose.bones:
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = Quaternion()
            pb.location = Vector((0.0, 0.0, 0.0))
        for side in ("L", "R"):
            self._set_grip_shape_keys(side, 0.0)

    def sync_deps(self) -> None:
        bpy.context.evaluated_depsgraph_get().update()

    def arm_reach(self, side: str = "L") -> float:
        b = self.arm_obj.data.bones
        ua = (b[f"upper_arm.{side}"].head_local - b[f"upper_arm_twist.{side}"].tail_local).length
        fa = (b[f"forearm.{side}"].head_local - b[f"forearm_twist.{side}"].tail_local).length
        return ua + fa

    def full_arm_reach(self, side: str = "L") -> float:
        """Exact L1+L2 shoulder-to-palm reach used by solve_arm_ik."""
        b = self.arm_obj.data.bones
        l1 = (b[f"upper_arm.{side}"].tail_local - b[f"upper_arm.{side}"].head_local).length + (
            b[f"upper_arm_twist.{side}"].tail_local - b[f"upper_arm_twist.{side}"].head_local
        ).length
        l2 = (
            (b[f"forearm.{side}"].tail_local - b[f"forearm.{side}"].head_local).length
            + (b[f"forearm_twist.{side}"].tail_local - b[f"forearm_twist.{side}"].head_local).length
            + 0.55 * (b[f"hand.{side}"].tail_local - b[f"hand.{side}"].head_local).length
        )
        return l1 + l2

    def full_leg_reach(self, side: str = "L") -> float:
        """Exact L1+L2 hip-to-ankle reach used by solve_leg_ik."""
        b = self.arm_obj.data.bones
        return (
            (b[f"thigh.{side}"].tail_local - b[f"thigh.{side}"].head_local).length
            + (b[f"shin.{side}"].tail_local - b[f"shin.{side}"].head_local).length
        )

    def forearm_len(self, side: str = "L") -> float:
        b = self.arm_obj.data.bones
        return (b[f"forearm.{side}"].head_local - b[f"forearm_twist.{side}"].tail_local).length

    def ankle_rest_z(self, side: str = "L") -> float:
        return float(self.arm_obj.data.bones[f"foot.{side}"].head_local.z)

    def shoulder_rest_x(self, side: str = "L") -> float:
        return abs(float(self.arm_obj.data.bones[f"upper_arm.{side}"].head_local.x))

    def bone_world_pt(self, bname: str, frac: float = 0.0) -> Vector:
        pb = self.arm_obj.pose.bones[bname]
        p0 = self.arm_obj.matrix_world @ pb.head
        p1 = self.arm_obj.matrix_world @ pb.tail
        return p0.lerp(p1, frac)

    def bone_world_basis(self, bname: str) -> Matrix:
        pb = self.arm_obj.pose.bones[bname]
        return (self.arm_obj.matrix_world @ pb.matrix).to_3x3().normalized()

    def set_bone_delta(self, bname: str, q_arm_delta: Quaternion) -> Quaternion:
        """Set armature-space delta rotation from rest pose for bone bname."""
        bone = self.arm_obj.data.bones[bname]
        pb = self.arm_obj.pose.bones[bname]
        pb.rotation_mode = "QUATERNION"
        q_parent = self.applied.get(bone.parent.name, Quaternion()) if bone.parent else Quaternion()
        r_rest = self._rest_q[bname]
        pb.rotation_quaternion = r_rest.inverted() @ (q_parent.inverted() @ q_arm_delta) @ r_rest
        self.applied[bname] = q_arm_delta
        return q_arm_delta

    def set_bone_basis(self, bname: str, target_basis: Matrix) -> Quaternion:
        """Set exact armature-space orthonormal basis (col0=X, col1=Y=aim, col2=Z) for bone bname."""
        q_delta = (target_basis @ self._rest_mat[bname].inverted()).to_quaternion()
        return self.set_bone_delta(bname, q_delta)

    def set_bone_aim(self, bname: str, aim_dir: Vector, z_hint: Vector) -> Quaternion:
        return self.set_bone_basis(bname, basis_from_aim_and_z(aim_dir, z_hint))

    def set_torso_chain(
        self,
        yaw_deg: float = 0.0,
        pelvis_pitch: float = 0.0,
        spine_lo_pitch: float | None = None,
        spine_hi_pitch: float | None = None,
        chest_pitch: float | None = None,
        neck_pitch: float | None = None,
        head_pitch: float | None = None,
        spine_twist_deg: float = 0.0,
        pelvis_roll: float = 0.0,
        head_yaw_deg: float = 0.0,
        head_roll_deg: float = 0.0,
        axial_twist: bool = False,
    ) -> None:
        """Pose pelvis -> spine_lower -> spine_upper -> chest -> neck -> head cleanly.

        Pitch > 0 pitches forward toward -Y (flexion/hinge/plank); pitch < 0 reclines toward +Y
        (-90 = flat supine on bench). Yaw rotates whole body around world +Z (-90 = face -X).
        When axial_twist=True, spine_twist_deg rotates intrinsically around the pitched spine axis
        (pure left/right oblique rotation without sideways tilt when reclined or hinged).
        """
        if spine_lo_pitch is None:
            spine_lo_pitch = pelvis_pitch
        if spine_hi_pitch is None:
            spine_hi_pitch = spine_lo_pitch
        if chest_pitch is None:
            chest_pitch = spine_hi_pitch
        if neck_pitch is None:
            neck_pitch = chest_pitch * 0.65
        if head_pitch is None:
            head_pitch = neck_pitch * 0.65

        q_yaw = _qz(yaw_deg)
        segs = (
            ("pelvis", pelvis_pitch, 0.0, pelvis_roll),
            ("spine_lower", spine_lo_pitch, spine_twist_deg * 0.25, pelvis_roll * 0.5),
            ("spine_upper", spine_hi_pitch, spine_twist_deg * 0.65, 0.0),
            ("chest", chest_pitch, spine_twist_deg, 0.0),
            ("neck", neck_pitch, spine_twist_deg * 0.90 + head_yaw_deg * 0.35, head_roll_deg * 0.35),
            ("head", head_pitch, spine_twist_deg * 0.80 + head_yaw_deg, head_roll_deg),
        )
        for bname, pitch, tw, roll in segs:
            if axial_twist:
                q_seg = q_yaw @ _qx(pitch) @ _qy(roll) @ _qz(tw)
            else:
                q_seg = q_yaw @ _qz(tw) @ _qx(pitch) @ _qy(roll)
            aim = q_seg @ Vector((0.0, 0.0, 1.0))
            fwd = q_seg @ Vector((0.0, -1.0, 0.0))
            self.set_bone_aim(bname, aim, fwd)

    def set_clavicle_for_target(
        self,
        side: str,
        target_dir_world: Vector,
        shrug_boost_deg: float = 0.0,
        protract_deg: float = 0.0,
    ) -> None:
        """Physiological scapulohumeral clavicle elevation & protraction toward arm direction."""
        s = 1.0 if side == "L" else -1.0
        chest_b = self.bone_world_basis("chest")
        c_left = chest_b.col[0].normalized()   # +X chest (Left)
        c_up = chest_b.col[1].normalized()     # +Y chest (Up along spine)
        c_fwd = chest_b.col[2].normalized()    # +Z chest (Forward / sternum)

        # Measure how high and forward the arm aims relative to the chest frame
        d = target_dir_world.normalized()
        up_comp = d.dot(c_up)
        fwd_comp = d.dot(c_fwd)

        # Scapulohumeral rhythm: elevate clavicle smoothly up to ~28 deg when arm goes overhead
        elev_deg = 26.0 * _smoothstep(-0.15, 0.95, up_comp) + shrug_boost_deg
        elev_deg = _clamp(elev_deg, -12.0, 38.0)
        prot_deg = 12.0 * _clamp(fwd_comp, -0.5, 1.0) + protract_deg
        prot_deg = _clamp(prot_deg, -14.0, 22.0)

        # Base clavicle points outward (s * c_left) with slight rest posterior tilt
        elev_r = math.radians(elev_deg)
        prot_r = math.radians(prot_deg)
        aim = (
            c_left * (s * math.cos(elev_r) * math.cos(prot_r))
            + c_up * math.sin(elev_r)
            + c_fwd * (math.sin(prot_r) * math.cos(elev_r) - 0.14)
        ).normalized()
        self.set_bone_aim(f"clavicle.{side}", aim, -c_fwd)

    def _apply_hand_and_grip(
        self,
        side: str,
        fore_dir: Vector,
        fore_twist_z: Vector,
        grip_curl: float = 0.35,
        wrist_ext_deg: float = 0.0,
        wrist_ulnar_deg: float = 0.0,
    ) -> None:
        """Pose hand, fingers & thumb cleanly from the forearm twist frame."""
        s = 1.0 if side == "L" else -1.0
        # Build base hand frame aligned with distal forearm_twist
        base_h = basis_from_aim_and_z(fore_dir, fore_twist_z)
        hx = base_h.col[0].normalized()  # Left: back-of-hand; Right: palm
        hy = base_h.col[1].normalized()  # Along fingers
        hz = base_h.col[2].normalized()  # Pinky / posterior side

        # Wrist extension pitches fingers toward dorsum (back of hand: +X on L, -X on R)
        # Positive wrist_ext_deg bends hand BACKWARD (as in pushup palm-flat on floor)
        q_ext = Quaternion(hz, math.radians(-s * wrist_ext_deg))
        # Ulnar/radial deviation around palm normal
        q_dev = Quaternion(hx, math.radians(s * wrist_ulnar_deg))
        q_wr = q_ext @ q_dev
        h_aim = (q_wr @ hy).normalized()
        h_z = (q_wr @ hz).normalized()
        self.set_bone_aim(f"hand.{side}", h_aim, h_z)

        # Drive multi-joint anatomical GripHalf/GripFist Shape Keys (MCP+PIP+DIP+Thumb 360 deg bar wrap!)
        # Fall back to rigid finger bone bend only if shape keys are absent on legacy rigs.
        c = _clamp(grip_curl, 0.0, 1.0)
        hand_q = self.applied.get(f"hand.{side}", Quaternion())
        if self._set_grip_shape_keys(side, c):
            # Keep finger/thumb bones rigidly aligned with hand so Shape Keys provide clean 3-joint curl
            self.set_bone_aim(f"fingers.{side}", h_aim, h_z)
            self.set_bone_delta(f"thumb.{side}", hand_q)
        else:
            curl_rad = math.radians(c * 86.0)
            q_fcurl = Quaternion(h_z, s * curl_rad)
            f_aim = (q_fcurl @ h_aim).normalized()
            self.set_bone_aim(f"fingers.{side}", f_aim, h_z)
            q_thumb_opp = Quaternion(h_aim, s * math.radians(c * 40.0))
            self.set_bone_delta(f"thumb.{side}", q_thumb_opp @ hand_q)

    def solve_arm_ik(
        self,
        side: str,
        target_world: Vector,
        elbow_pole_world: Vector,
        palm_dir_world: Vector | None = None,
        grip_curl: float = 0.35,
        wrist_ext_deg: float = 0.0,
        shrug_boost_deg: float = 0.0,
        protract_deg: float = 0.0,
        palm_surface_offset: float = 0.0,
        bar_axis_world: Vector | None = None,
        pin_grip: bool = False,
        grip_palm_offset: float = 0.026,
        wrist_ulnar_deg: float = 0.0,
    ) -> None:
        """Analytical 2-bone arm IK with smooth humeral & forearm twist distribution and exact grip pinning.

        Places the curled palm grip center at target_world (optionally pinned to <2mm accuracy via
        bar_axis_world + exact palm-pocket refinement), aligns the elbow along elbow_pole_world,
        and distributes pronation/supination cleanly across upper_arm_twist, forearm_twist & hand.
        """
        s = 1.0 if side == "L" else -1.0
        # 1. Auto-orient clavicle toward target first so shoulder pivot is physiological
        self.sync_deps()
        sternum_pt = self.bone_world_pt(f"clavicle.{side}", 0.0)
        self.set_clavicle_for_target(
            side, target_world - sternum_pt, shrug_boost_deg=shrug_boost_deg, protract_deg=protract_deg
        )
        self.sync_deps()

        # 2. Measure exact upper-arm and forearm+palm bone lengths
        ub1 = self.arm_obj.data.bones[f"upper_arm.{side}"]
        ub2 = self.arm_obj.data.bones[f"upper_arm_twist.{side}"]
        fb1 = self.arm_obj.data.bones[f"forearm.{side}"]
        fb2 = self.arm_obj.data.bones[f"forearm_twist.{side}"]
        hb = self.arm_obj.data.bones[f"hand.{side}"]

        L1 = (ub1.tail_local - ub1.head_local).length + (ub2.tail_local - ub2.head_local).length
        L2 = (
            (fb1.tail_local - fb1.head_local).length
            + (fb2.tail_local - fb2.head_local).length
            + 0.55 * (hb.tail_local - hb.head_local).length
        )

        eff_target = target_world.copy()
        if not pin_grip and palm_surface_offset > 0.0 and palm_dir_world is not None and palm_dir_world.length > 1e-4:
            eff_target -= palm_dir_world.normalized() * palm_surface_offset

        S = self.bone_world_pt(f"upper_arm.{side}", 0.0)
        chest_b = self.bone_world_basis("chest")
        chest_back = (-chest_b.col[2]).normalized()
        chest_up = chest_b.col[1].normalized()
        chest_side = (s * chest_b.col[0]).normalized()
        # Anatomical A-pose rest axis: antipole lies inside opposite ribcage so parallel transport is
        # singularity-free across ALL physiological motions (overhead, forward press, rear dip/row)!
        rest_arm_dir = (chest_side * 0.36 - chest_up * 0.933).normalized()

        def _solve_once(cur_target: Vector) -> float:
            D = cur_target - S
            dist = D.length
            if dist < 1e-4:
                return 0.0
            max_reach = max(0.08, L1 + L2 - 0.005)
            min_reach = abs(L1 - L2) + 0.03
            d = _clamp(dist, min_reach, max_reach)

            u_dir = D / dist
            p_proj = elbow_pole_world - u_dir * elbow_pole_world.dot(u_dir)
            if p_proj.length < 1e-4:
                p_proj = u_dir.cross(Vector((0.0, 0.0, 1.0)))
                if p_proj.length < 1e-4:
                    p_proj = Vector((1.0, 0.0, 0.0))
            v_dir = p_proj.normalized()

            cos_a = _clamp((L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d), -1.0, 1.0)
            sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))

            E = S + u_dir * (L1 * cos_a) + v_dir * (L1 * sin_a)
            T_eff = S + u_dir * d
            d_upper = (E - S).normalized()
            d_fore = (T_eff - E).normalized()

            # 3. Exact anatomical elbow-back (+Z_local) vector & bend-plane hinge axis (+X_local)
            elbow_x = u_dir.cross(v_dir)
            if elbow_x.length < 1e-5:
                elbow_x = Vector((1.0, 0.0, 0.0))
            else:
                elbow_x.normalize()
            upper_hinge_z = elbow_x.cross(d_upper)
            if upper_hinge_z.length < 1e-5:
                upper_hinge_z = v_dir.copy()
            else:
                upper_hinge_z.normalize()

            # Ideal neutral proximal Z via singularity-free shortest-arc parallel transport from A-pose
            # (eliminates 180-deg bowtie shoulder collapse during deep dips, bent rows & tricep kickbacks!)
            q_pt = rest_arm_dir.rotation_difference(d_upper)
            prox_z = q_pt @ chest_back
            prox_z = prox_z - d_upper * prox_z.dot(d_upper)
            if prox_z.length < 1e-4:
                prox_z = upper_hinge_z
            else:
                prox_z.normalize()

            tw_humeral = _signed_angle_around(prox_z, upper_hinge_z, d_upper)
            tw_humeral = _clamp(tw_humeral, math.radians(-135.0), math.radians(135.0))
            upper_z = (Quaternion(d_upper, tw_humeral * 0.42) @ prox_z).normalized()
            upper_tw_z = (Quaternion(d_upper, tw_humeral) @ prox_z).normalized()

            self.set_bone_aim(f"upper_arm.{side}", d_upper, upper_z)
            self.set_bone_aim(f"upper_arm_twist.{side}", d_upper, upper_tw_z)

            # 4. Forearm derives its hinge plane strictly from upper_arm_twist's X_local
            upper_tw_x = basis_from_aim_and_z(d_upper, upper_tw_z).col[0].normalized()
            fore_hinge_z = upper_tw_x.cross(d_fore)
            if fore_hinge_z.length < 1e-4:
                fore_hinge_z = upper_tw_z
            else:
                fore_hinge_z.normalize()
            self.set_bone_aim(f"forearm.{side}", d_fore, fore_hinge_z)

            # 5. Exact pronation / supination target (prefer bar_axis_world -> zero singularity on vertical presses!)
            fore_tw_z = fore_hinge_z
            hand_z = fore_hinge_z
            z_des: Vector | None = None
            if bar_axis_world is not None and bar_axis_world.length > 1e-4:
                b_orth = bar_axis_world - d_fore * bar_axis_world.dot(d_fore)
                if b_orth.length > 1e-4:
                    z_des = b_orth.normalized()
            if z_des is None and palm_dir_world is not None and palm_dir_world.length > 1e-4:
                p_orth = palm_dir_world - d_fore * palm_dir_world.dot(d_fore)
                if p_orth.length > 1e-4:
                    p_orth.normalize()
                    z_des = (d_fore.cross(p_orth) if side == "L" else p_orth.cross(d_fore)).normalized()

            if z_des is not None:
                tw_fore = _signed_angle_around(fore_hinge_z, z_des, d_fore)
                tw_fore = _clamp(tw_fore, math.radians(-135.0), math.radians(135.0))
                fore_tw_z = (Quaternion(d_fore, tw_fore * 0.58) @ fore_hinge_z).normalized()
                hand_z = (Quaternion(d_fore, tw_fore) @ fore_hinge_z).normalized()

            self.set_bone_aim(f"forearm_twist.{side}", d_fore, fore_tw_z)
            self._apply_hand_and_grip(
                side,
                d_fore,
                hand_z,
                grip_curl=grip_curl,
                wrist_ext_deg=wrist_ext_deg,
                wrist_ulnar_deg=wrist_ulnar_deg,
            )
            return dist - d

        reach_shortfall = _solve_once(eff_target)

        # 6. Analytical grip-pocket pinning: compensate exact palm thickness + wrist extension so the
        # curled palm center lands within <2mm of target_world on fixed bars, barbells, & handles!
        if (pin_grip or palm_surface_offset > 0.0) and reach_shortfall < 0.015:
            pin_off = grip_palm_offset if pin_grip else max(0.024, palm_surface_offset + 0.010)
            for _iter in range(2):
                actual_grip, _ = self.hand_grip_transform(side, palm_offset=pin_off)
                err = target_world - actual_grip
                if err.length < 0.002:
                    break
                eff_target = eff_target + err * 0.90
                _solve_once(eff_target)

    def solve_arm_fk(
        self,
        side: str,
        upper_dir: Vector,
        fore_dir: Vector,
        elbow_back_hint: Vector,
        palm_dir_world: Vector | None = None,
        grip_curl: float = 0.35,
        wrist_ext_deg: float = 0.0,
        shrug_boost_deg: float = 0.0,
    ) -> None:
        """Direct twist-safe anatomical arm FK using exact orthonormal bases."""
        d_up = upper_dir.normalized()
        d_fo = fore_dir.normalized()
        self.set_clavicle_for_target(side, d_up, shrug_boost_deg=shrug_boost_deg)
        self.sync_deps()

        # Construct elbow_back from bend plane or hint using singularity-free A-pose parallel transport
        s = 1.0 if side == "L" else -1.0
        chest_b = self.bone_world_basis("chest")
        chest_back = (-chest_b.col[2]).normalized()
        chest_up = chest_b.col[1].normalized()
        chest_side = (s * chest_b.col[0]).normalized()
        rest_arm_dir = (chest_side * 0.36 - chest_up * 0.933).normalized()
        prox_z = rest_arm_dir.rotation_difference(d_up) @ chest_back
        prox_z = prox_z - d_up * prox_z.dot(d_up)
        prox_z = prox_z.normalized() if prox_z.length > 1e-4 else Vector((0.0, 1.0, 0.0))

        eb_u = elbow_back_hint - d_up * elbow_back_hint.dot(d_up)
        eb_u = eb_u.normalized() if eb_u.length > 1e-4 else prox_z
        tw_h = _clamp(_signed_angle_around(prox_z, eb_u, d_up), math.radians(-135.0), math.radians(135.0))
        upper_tw_z = (Quaternion(d_up, tw_h) @ prox_z).normalized()

        self.set_bone_aim(f"upper_arm.{side}", d_up, (Quaternion(d_up, tw_h * 0.42) @ prox_z).normalized())
        self.set_bone_aim(f"upper_arm_twist.{side}", d_up, upper_tw_z)

        # Derive forearm Z strictly from upper_arm_twist's hinge axis (zero twist & zero 180-deg flip!)
        upper_tw_x = basis_from_aim_and_z(d_up, upper_tw_z).col[0].normalized()
        eb_f = upper_tw_x.cross(d_fo)
        eb_f = eb_f.normalized() if eb_f.length > 1e-4 else upper_tw_z
        self.set_bone_aim(f"forearm.{side}", d_fo, eb_f)

        fore_tw_z = eb_f
        hand_z = eb_f
        if palm_dir_world is not None and palm_dir_world.length > 1e-4:
            p_orth = palm_dir_world - d_fo * palm_dir_world.dot(d_fo)
            if p_orth.length > 1e-4:
                p_orth.normalize()
                z_des = (d_fo.cross(p_orth) if side == "L" else p_orth.cross(d_fo)).normalized()
                tw_f = _clamp(_signed_angle_around(eb_f, z_des, d_fo), math.radians(-100.0), math.radians(100.0))
                fore_tw_z = (Quaternion(d_fo, tw_f * 0.60) @ eb_f).normalized()
                hand_z = (Quaternion(d_fo, tw_f) @ eb_f).normalized()

        self.set_bone_aim(f"forearm_twist.{side}", d_fo, fore_tw_z)
        self._apply_hand_and_grip(side, d_fo, hand_z, grip_curl=grip_curl, wrist_ext_deg=wrist_ext_deg)

    def solve_leg_ik(
        self,
        side: str,
        ankle_world: Vector,
        knee_pole_world: Vector,
        foot_dir_world: Vector | None = None,
        toe_dir_world: Vector | None = None,
        foot_up_world: Vector = Vector((0.0, 0.0, 1.0)),
        preserve_foot_pitch: bool = False,
    ) -> None:
        """Analytical 2-bone leg IK planting ankle cleanly with physiological knee tracking & toe bend."""
        self.sync_deps()
        tb = self.arm_obj.data.bones[f"thigh.{side}"]
        sb = self.arm_obj.data.bones[f"shin.{side}"]
        L1 = (tb.tail_local - tb.head_local).length
        L2 = (sb.tail_local - sb.head_local).length

        H = self.bone_world_pt(f"thigh.{side}", 0.0)
        D = ankle_world - H
        dist = D.length
        if dist < 1e-4:
            return
        max_reach = max(0.10, L1 + L2 - 0.005)
        min_reach = abs(L1 - L2) + 0.05
        d = _clamp(dist, min_reach, max_reach)

        u_dir = D / dist
        p_proj = knee_pole_world - u_dir * knee_pole_world.dot(u_dir)
        if p_proj.length < 1e-4:
            p_proj = Vector((0.0, -1.0, 0.0)) - u_dir * (-u_dir.y)
        v_dir = p_proj.normalized()

        cos_a = _clamp((L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d), -1.0, 1.0)
        sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))

        K = H + u_dir * (L1 * cos_a) + v_dir * (L1 * sin_a)
        A_eff = H + u_dir * d
        d_thigh = (K - H).normalized()
        d_shin = (A_eff - K).normalized()

        # Construct exact bend-plane knee hinge axis (+X_local = Left): invariant for all bends 0..179 deg!
        knee_x = u_dir.cross(-v_dir)
        if knee_x.length < 1e-5:
            knee_x = basis_from_aim_and_z(d_thigh, -v_dir).col[0].normalized()
        else:
            knee_x.normalize()
        thigh_z = knee_x.cross(d_thigh)
        thigh_z = thigh_z.normalized() if thigh_z.length > 1e-5 else -v_dir
        shin_z = knee_x.cross(d_shin)
        shin_z = shin_z.normalized() if shin_z.length > 1e-5 else thigh_z
        self.set_bone_aim(f"thigh.{side}", d_thigh, thigh_z)
        self.set_bone_aim(f"shin.{side}", d_shin, shin_z)
        # Zero-twist anatomical ankle hinge axis (+X_local of shin = Left medial-lateral axis)
        shin_x = knee_x

        if foot_dir_world is None:
            # Default: flat sole on ground (anatomical ankle->ball downward slope ~30 deg, horizontal toes!)
            f_h = Vector((knee_pole_world.x, knee_pole_world.y, 0.0))
            h_dir = f_h.normalized() if f_h.length > 1e-4 else Vector((0.0, -1.0, 0.0))
            f_dir = Vector((h_dir.x * 0.866, h_dir.y * 0.866, -0.500)).normalized()
            default_toe = h_dir
        else:
            # If caller supplies a flat horizontal heading (|z| < 0.05) without preserve_foot_pitch,
            # apply anatomical ankle->ball slope so ball touches floor!
            if (not preserve_foot_pitch) and abs(foot_dir_world.z) < 0.05:
                h_dir = Vector((foot_dir_world.x, foot_dir_world.y, 0.0)).normalized()
                f_dir = Vector((h_dir.x * 0.866, h_dir.y * 0.866, -0.500)).normalized()
                default_toe = h_dir
            else:
                f_dir = foot_dir_world.normalized()
                default_toe = f_dir
        # Derive exact twist-free foot instep normal (f_dir x shin_x -> keeps foot X_local == -shin_x -> 0 deg ankle twist!)
        f_up = f_dir.cross(shin_x)
        f_up = f_up.normalized() if f_up.length > 1e-4 else foot_up_world
        self.set_bone_aim(f"foot.{side}", f_dir, f_up)

        t_dir = toe_dir_world.normalized() if toe_dir_world is not None else default_toe
        t_up = t_dir.cross(shin_x)
        t_up = t_up.normalized() if t_up.length > 1e-4 else f_up
        self.set_bone_aim(f"toes.{side}", t_dir, t_up)

    def solve_leg_fk(
        self,
        side: str,
        thigh_dir: Vector,
        shin_dir: Vector,
        knee_fwd_hint: Vector,
        foot_dir: Vector,
        toe_dir: Vector | None = None,
        foot_up: Vector = Vector((0.0, 0.0, 1.0)),
    ) -> None:
        """Direct twist-safe anatomical leg FK using exact orthonormal bases (zero knee & ankle twist)."""
        d_th = thigh_dir.normalized()
        d_sh = shin_dir.normalized()
        k_hint = knee_fwd_hint.normalized() if knee_fwd_hint.length > 1e-5 else Vector((0.0, -1.0, 0.0))
        if abs(d_th.dot(k_hint)) > 0.96 and d_th.cross(d_sh).length > 0.05:
            knee_x = d_th.cross(d_sh).normalized()
            pelv_x = self.bone_world_basis("pelvis").col[0].normalized()
            if knee_x.dot(pelv_x) < 0.0:
                knee_x = -knee_x
            thigh_z = knee_x.cross(d_th).normalized()
        else:
            th_basis = basis_from_aim_and_z(d_th, -k_hint)
            knee_x = th_basis.col[0].normalized()
            thigh_z = th_basis.col[2].normalized()
        # Derive shin Z strictly from thigh's hinge axis (x x y = z) -> ZERO 180-deg flip at deep knee bends!
        shin_z = knee_x.cross(d_sh)
        shin_z = shin_z.normalized() if shin_z.length > 1e-5 else thigh_z
        self.set_bone_aim(f"thigh.{side}", d_th, thigh_z)
        self.set_bone_aim(f"shin.{side}", d_sh, shin_z)
        shin_x = knee_x
        f_dir = foot_dir.normalized()
        f_up = f_dir.cross(shin_x)
        f_up = f_up.normalized() if f_up.length > 1e-4 else foot_up
        self.set_bone_aim(f"foot.{side}", f_dir, f_up)
        t_dir = (toe_dir if toe_dir is not None else foot_dir).normalized()
        t_up = t_dir.cross(shin_x)
        t_up = t_up.normalized() if t_up.length > 1e-4 else f_up
        self.set_bone_aim(f"toes.{side}", t_dir, t_up)

    def hand_grip_transform(
        self,
        side: str,
        palm_offset: float = 0.026,
        palm_frac: float = 0.64,
    ) -> tuple[Vector, Matrix]:
        """Return world grip center inside curled palm pocket & rotation matrix (Y=shaft thumb->pinky, Z=palm out)."""
        self.sync_deps()
        b_mat = self.bone_world_basis(f"hand.{side}")
        hx = b_mat.col[0].normalized()  # L: dorsum, R: palm
        hy = b_mat.col[1].normalized()  # wrist -> knuckles
        hz = b_mat.col[2].normalized()  # thumb(-Z) -> pinky(+Z)
        palm_in = (-hx if side == "L" else hx)
        center = self.bone_world_pt(f"hand.{side}", palm_frac) + palm_in * palm_offset
        # Dumbbell shaft lies along Y_obj = hz (thumb-to-pinky)
        y_axis = hz
        z_axis = palm_in
        x_axis = y_axis.cross(z_axis).normalized()
        z_axis = x_axis.cross(y_axis).normalized()
        rot_m = Matrix((x_axis, y_axis, z_axis)).transposed()
        return center, rot_m


# ---------------------------------------------------------------------------
# Quantitative Skeleton & Joint-Continuity Integrity Verifier
# ---------------------------------------------------------------------------

def validate_skeleton_integrity(
    body: bpy.types.Object,
    arm_obj: bpy.types.Object,
    target_h: float = 1.78,
    gender: str = "male",
) -> dict[str, float | int | bool]:
    """Audit bone placement, symmetry, weight coverage & extreme-pose mesh edge continuity."""
    is_female = str(gender or "").strip().lower() == "female"
    bones = arm_obj.data.bones
    missing = [b for b in ALL_BONE_NAMES if b not in bones]
    if missing:
        raise AssertionError(f"Missing skeleton bones: {missing}")

    # 1. Verify hip sockets sit cleanly inside the pelvis (NEVER outside near hands!)
    sh_min_x = 0.145 if is_female else 0.165
    for side, s in (("L", 1.0), ("R", -1.0)):
        hip_h = bones[f"thigh.{side}"].head_local
        if not (0.075 <= hip_h.x * s <= 0.135):
            raise AssertionError(f"thigh.{side} head X out of anatomical pelvis range: {hip_h}")
        if not (0.45 * target_h <= hip_h.z <= 0.53 * target_h):
            raise AssertionError(f"thigh.{side} head Z out of pelvis range: {hip_h}")
        sh_h = bones[f"upper_arm.{side}"].head_local
        if not (sh_min_x <= sh_h.x * s <= 0.220):
            raise AssertionError(f"upper_arm.{side} head X out of deltoid range: {sh_h}")

    # 2. Verify strict L/R symmetry
    max_sym_err = 0.0
    for base in SIDE_ARM_BONES + SIDE_LEG_BONES:
        bl = bones[f"{base}.L"]
        br = bones[f"{base}.R"]
        err_h = (Vector((-bl.head_local.x, bl.head_local.y, bl.head_local.z)) - br.head_local).length
        err_t = (Vector((-bl.tail_local.x, bl.tail_local.y, bl.tail_local.z)) - br.tail_local).length
        max_sym_err = max(max_sym_err, err_h, err_t)
    if max_sym_err > 1e-3:
        raise AssertionError(f"Skeleton L/R asymmetry too large: {max_sym_err:.5f}m")

    # 3. Verify 100% deforming bone vertex weight coverage & normalization (ignore modifier masks like _CS_ExcludeFist)
    bone_vg_indices = {vg.index for vg in body.vertex_groups if vg.name in ALL_BONE_NAMES}
    zero_verts = 0
    max_norm_err = 0.0
    for v in body.data.vertices:
        tot = sum(g.weight for g in v.groups if g.group in bone_vg_indices and g.weight > 1e-6)
        if tot < 1e-4:
            zero_verts += 1
        else:
            max_norm_err = max(max_norm_err, abs(tot - 1.0))
    if zero_verts > 0:
        raise AssertionError(f"Unweighted mesh vertices detected: {zero_verts}")
    if max_norm_err > 0.02:
        raise AssertionError(f"Unnormalized vertex weights: max_err={max_norm_err:.4f}")

    # 4. Measure base-cage edge-length stretch across extreme test poses (overhead, deep squat, yawed cable pull)
    # Pause MULTIRES only — keep bound base-cage CorrectiveSmooth active since it is part of the base-cage deform stack!
    mod_prev = []
    for mod in body.modifiers:
        if mod.type == "MULTIRES":
            mod_prev.append((mod, mod.show_viewport))
            mod.show_viewport = False

    poser = SkeletonPoser(arm_obj)
    poser.reset()
    poser.sync_deps()
    deps = bpy.context.evaluated_depsgraph_get()
    ev0 = body.evaluated_get(deps)
    m0 = ev0.to_mesh()
    rest_edges = [(e.vertices[0], e.vertices[1], (m0.vertices[e.vertices[0]].co - m0.vertices[e.vertices[1]].co).length) for e in m0.edges]
    ev0.to_mesh_clear()

    def _max_stretch() -> float:
        poser.sync_deps()
        ev = body.evaluated_get(deps)
        m = ev.to_mesh()
        worst = 1.0
        for i0, i1, l0 in rest_edges:
            if l0 < 0.005:
                continue
            l1 = (m.vertices[i0].co - m.vertices[i1].co).length
            ratio = l1 / l0
            if ratio > worst:
                worst = ratio
        ev.to_mesh_clear()
        return worst

    hs = target_h / 1.78
    # Extreme Pose A: Overhead hang (arms straight up with physiological posterior-outward elbow pole)
    poser.reset()
    poser.set_torso_chain(0.0, -3.0)
    for sd, s in (("L", 1.0), ("R", -1.0)):
        poser.solve_arm_ik(sd, Vector((s * 0.30 * hs, -0.02, 2.00 * hs)), Vector((s * 0.72, 0.58, -0.38)), Vector((0.0, -0.88, -0.48)), grip_curl=0.85)
    stretch_overhead = _max_stretch()

    # Extreme Pose B: Yawed -90 deg Face Pull (previously exploded right shoulder!)
    poser.reset()
    poser.set_torso_chain(yaw_deg=-90.0, pelvis_pitch=-6.0)
    poser.solve_arm_ik("L", Vector((-0.18 * hs, -0.26 * hs, 1.54 * hs)), Vector((0.35, -0.90, 0.20)), Vector((0.0, 1.0, 0.0)), grip_curl=0.85)
    poser.solve_arm_ik("R", Vector((-0.18 * hs, 0.26 * hs, 1.54 * hs)), Vector((0.35, 0.90, 0.20)), Vector((0.0, -1.0, 0.0)), grip_curl=0.85)
    stretch_facepull = _max_stretch()

    # Extreme Pose C: Deep Squat
    poser.reset()
    poser.set_torso_chain(0.0, 26.0, 28.0, 28.0, 26.0, 10.0, 2.0)
    poser.arm_obj.location = Vector((0.0, 0.14 * hs, -0.36 * hs))
    ank_z = poser.ankle_rest_z("L")
    for sd, s in (("L", 1.0), ("R", -1.0)):
        poser.solve_leg_ik(sd, Vector((s * 0.19 * hs, 0.04, ank_z)), Vector((s * 0.25, -1.0, 0.15)))
        poser.solve_arm_ik(sd, Vector((s * 0.20 * hs, -0.52 * hs, 0.96 * hs)), Vector((s * 0.4, 0.3, -0.8)), Vector((-s, 0.0, 0.0)), grip_curl=0.35)
    stretch_squat = _max_stretch()

    poser.reset()
    for mod, sv in mod_prev:
        mod.show_viewport = sv
    poser.sync_deps()

    cs_bound = any(m.type == "CORRECTIVE_SMOOTH" and getattr(m, "is_bind", False) for m in body.modifiers)
    return {
        "boneCount": len(bones),
        "maxSymmetryErr": round(max_sym_err, 6),
        "zeroWeightVerts": zero_verts,
        "maxNormErr": round(max_norm_err, 6),
        "correctiveSmoothBound": cs_bound,
        "stretchOverhead": round(stretch_overhead, 3),
        "stretchFacePull": round(stretch_facepull, 3),
        "stretchDeepSquat": round(stretch_squat, 3),
        "armatureHiddenInRender": bool(arm_obj.hide_render),
    }
