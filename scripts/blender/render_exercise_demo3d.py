#!/usr/bin/env python3
"""Headless Blender 4.5+ 3D animated demo renderer for pilot exercises.

Renders isometric/30-deg three-quarter orthographic loop WebPs, static previews,
calibrated 2D anatomical anchors (.anchors.json with status="render3d"), and
visual contact sheets from the CC0 male sculpted mesh with skeletal rigging and
subtle primary/secondary muscle shading.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import shutil
import sys

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Quaternion, Vector

BLENDER_DIR = Path(__file__).resolve().parent
if str(BLENDER_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_DIR))

import render_body3d as rb  # noqa: E402

# Soft anatomical clay tint colors (linear RGB for Cycles Principled BSDF)
PRIMARY_CLAY_RGB = (0.85, 0.42, 0.36)
SECONDARY_CLAY_RGB = (0.86, 0.64, 0.30)

PILOT_EXERCISES: dict[str, dict] = {
    "Bodyweight_Squat": {
        "name": "Bodyweight Squat",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "none",
        "previewFraction": 0.44,
        "motionArrowJoint": "hip",
    },
    "Dumbbell_Bicep_Curl": {
        "name": "Dumbbell Bicep Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "dumbbell",
        "previewFraction": 0.44,
        "motionArrowJoint": "hand.L",
    },
    "Side_Lateral_Raise": {
        "name": "Side Lateral Raise",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": [],
        "prop": "dumbbell",
        "previewFraction": 0.44,
        "motionArrowJoint": "hand.L",
    },
}


def _parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exercises", type=str, default="Bodyweight_Squat,Dumbbell_Bicep_Curl,Side_Lateral_Raise")
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_render"))
    parser.add_argument("--frames", type=int, default=16)
    parser.add_argument("--width", type=int, default=480)
    parser.add_argument("--height", type=int, default=360)
    parser.add_argument("--samples", type=int, default=28)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--frame-indices", type=str, default="", help="Optional subset for quick validation sheet")
    return parser.parse_args(argv)


def _bake_body_world(pivot: bpy.types.Object, body: bpy.types.Object, eyes: list[bpy.types.Object]) -> None:
    """Apply pivot normalization directly into mesh data so armature binding uses Identity."""
    body_mat = body.matrix_world.copy()
    body.parent = None
    body.matrix_world = Matrix.Identity(4)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.transform(bm, matrix=body_mat, verts=bm.verts)
    bm.normal_update()
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()

    for eye in eyes:
        eye_mat = eye.matrix_world.copy()
        eye.parent = None
        eye.matrix_world = eye_mat


def _apply_exercise_clay_materials(
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    target_h: float,
    primary_muscles: list[str],
    secondary_muscles: list[str],
) -> None:
    """Assign sculpted clay, primary, and secondary materials on rest-pose faces with bmesh smoothing."""
    from collections import Counter, deque

    def _make_clay_mat(name: str, lo_col: tuple[float, float, float], hi_col: tuple[float, float, float]) -> bpy.types.Material:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        nt = mat.node_tree
        bsdf = nt.nodes.get("Principled BSDF")
        if bsdf:
            ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
            ao.samples = 8
            ao.only_local = True
            ao.inputs["Distance"].default_value = 0.055
            ao.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)

            ramp = nt.nodes.new("ShaderNodeValToRGB")
            ramp.color_ramp.elements[0].position = 0.22
            ramp.color_ramp.elements[0].color = (lo_col[0], lo_col[1], lo_col[2], 1.0)
            ramp.color_ramp.elements[1].position = 0.96
            ramp.color_ramp.elements[1].color = (hi_col[0], hi_col[1], hi_col[2], 1.0)

            nt.links.new(ao.outputs["AO"], ramp.inputs["Fac"])
            nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
            bsdf.inputs["Roughness"].default_value = 0.55
            if "Specular IOR Level" in bsdf.inputs:
                bsdf.inputs["Specular IOR Level"].default_value = 0.35
        return mat

    base_mat = _make_clay_mat("DemoClayBase", (0.26, 0.265, 0.275), (0.54, 0.545, 0.555))
    pri_mat = _make_clay_mat(
        "DemoClayPrimary",
        (PRIMARY_CLAY_RGB[0] * 0.42, PRIMARY_CLAY_RGB[1] * 0.42, PRIMARY_CLAY_RGB[2] * 0.42),
        PRIMARY_CLAY_RGB,
    )
    sec_mat = _make_clay_mat(
        "DemoClaySecondary",
        (SECONDARY_CLAY_RGB[0] * 0.44, SECONDARY_CLAY_RGB[1] * 0.44, SECONDARY_CLAY_RGB[2] * 0.44),
        SECONDARY_CLAY_RGB,
    )

    body.data.materials.clear()
    body.data.materials.append(base_mat)
    body.data.materials.append(pri_mat)
    body.data.materials.append(sec_mat)

    eye_mat = bpy.data.materials.new("DemoClayEye")
    eye_mat.use_nodes = True
    eb = eye_mat.node_tree.nodes.get("Principled BSDF")
    if eb:
        eb.inputs["Base Color"].default_value = (0.56, 0.565, 0.575, 1.0)
        eb.inputs["Roughness"].default_value = 0.50
    for eye in eyes:
        eye.data.materials.clear()
        eye.data.materials.append(eye_mat)

    mesh = body.data
    labels: list[str] = []
    locked_neutral: list[bool] = []
    for poly in mesh.polygons:
        labels.append(rb._classify_face(poly.center, poly.normal, target_h, "male"))
        locked_neutral.append(rb._is_neutral_extremity(poly.center, target_h, "male"))

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    neighbors: list[list[int]] = [[] for _ in bm.faces]
    for f in bm.faces:
        nbrs: set[int] = set()
        for e in f.edges:
            for nf in e.link_faces:
                if nf.index != f.index:
                    nbrs.add(nf.index)
        neighbors[f.index] = list(nbrs)
    bm.free()

    for _pass in range(4):
        next_labels = list(labels)
        for fi, cur in enumerate(labels):
            if locked_neutral[fi]:
                continue
            counts = Counter([cur])
            for ni in neighbors[fi]:
                counts[labels[ni]] += 1
            best_lbl, best_cnt = max(counts.items(), key=lambda kv: (kv[1], kv[0] == cur, kv[0]))
            if best_cnt >= 3:
                next_labels[fi] = best_lbl
        labels = next_labels

    visited = [False] * len(labels)
    for start in range(len(labels)):
        lbl = labels[start]
        if visited[start] or not lbl:
            visited[start] = True
            continue
        comp: list[int] = []
        ext_counts: Counter[str] = Counter()
        q = deque([start])
        visited[start] = True
        while q:
            u = q.popleft()
            comp.append(u)
            for v in neighbors[u]:
                if labels[v] == lbl:
                    if not visited[v]:
                        visited[v] = True
                        q.append(v)
                else:
                    ext_counts[labels[v]] += 1
        if len(comp) < 20 and ext_counts:
            rep_lbl = ext_counts.most_common(1)[0][0]
            for u in comp:
                if not locked_neutral[u]:
                    labels[u] = rep_lbl

    pri_set = set(primary_muscles)
    sec_set = set(secondary_muscles) - pri_set
    for fi, poly in enumerate(mesh.polygons):
        lbl = labels[fi]
        if lbl in pri_set:
            poly.material_index = 1
        elif lbl in sec_set:
            poly.material_index = 2
        else:
            poly.material_index = 0


def _sample_joint_positions(body: bpy.types.Object, target_h: float) -> dict[str, Vector]:
    verts = [v.co.copy() for v in body.data.vertices]

    def _avg(pts: list[Vector], fallback: Vector) -> Vector:
        if not pts:
            return fallback
        acc = Vector((0.0, 0.0, 0.0))
        for p in pts:
            acc += p
        return acc / float(len(pts))

    def _torso_pt(z_lo: float, z_hi: float, fb_y: float) -> Vector:
        pts = [v for v in verts if z_lo * target_h <= v.z <= z_hi * target_h and abs(v.x) < 0.08]
        p = _avg(pts, Vector((0.0, fb_y, 0.5 * (z_lo + z_hi) * target_h)))
        return Vector((0.0, p.y, 0.5 * (z_lo + z_hi) * target_h))

    pelvis = _torso_pt(0.49, 0.53, 0.0)
    waist = _torso_pt(0.57, 0.61, 0.0)
    chest = _torso_pt(0.71, 0.75, 0.0)
    neck_base = _torso_pt(0.81, 0.84, 0.0)
    neck_top = _torso_pt(0.865, 0.885, 0.0)
    head_top = Vector((0.0, neck_top.y, 0.99 * target_h))

    joints: dict[str, Vector] = {
        "pelvis": pelvis,
        "waist": waist,
        "chest": chest,
        "neck_base": neck_base,
        "neck_top": neck_top,
        "head_top": head_top,
    }

    for side, s in (("L", 1.0), ("R", -1.0)):
        def _side_leg(z_lo: float, z_hi: float, fb: Vector) -> Vector:
            pts = [v for v in verts if z_lo * target_h <= v.z <= z_hi * target_h and v.x * s > 0.025]
            return _avg(pts, fb)

        hip = _side_leg(0.47, 0.51, Vector((s * 0.095, 0.0, 0.49 * target_h)))
        hip = Vector((hip.x * 0.95, hip.y, 0.495 * target_h))
        knee = _side_leg(0.272, 0.298, Vector((s * 0.095, 0.0, 0.285 * target_h)))
        knee = Vector((knee.x, knee.y, 0.285 * target_h))
        ankle = _side_leg(0.045, 0.068, Vector((s * 0.092, 0.01, 0.055 * target_h)))
        ankle = Vector((ankle.x, ankle.y, 0.055 * target_h))
        foot_pts = [v for v in verts if v.z <= 0.035 * target_h and v.x * s > 0.025]
        toe_y = min((v.y for v in foot_pts), default=-0.12) * 0.85
        toe = Vector((ankle.x, toe_y, 0.014 * target_h))

        def _side_arm(z_lo: float, z_hi: float, fb: Vector) -> Vector:
            pts = [
                v
                for v in verts
                if z_lo * target_h <= v.z <= z_hi * target_h
                and v.x * s > rb._arm_split_x(v.z / target_h, "male")
            ]
            return _avg(pts, fb)

        sh_pts = [
            v
            for v in verts
            if 0.765 * target_h <= v.z <= 0.805 * target_h
            and 0.160 <= v.x * s <= 0.220
        ]
        shoulder = _avg(sh_pts, Vector((s * 0.185, 0.01, 0.785 * target_h)))
        shoulder = Vector((s * max(0.175, abs(shoulder.x)), shoulder.y, 0.785 * target_h))
        elbow = _side_arm(0.625, 0.655, Vector((s * 0.265, 0.02, 0.640 * target_h)))
        wrist = _side_arm(0.495, 0.525, Vector((s * 0.340, 0.0, 0.510 * target_h)))
        hand_pts = [
            v
            for v in verts
            if 0.360 * target_h <= v.z <= 0.465 * target_h
            and v.x * s > 0.220
        ]
        if hand_pts:
            lowest_hand = sorted(hand_pts, key=lambda p: p.z)[:max(3, len(hand_pts) // 4)]
            hand_tip = _avg(lowest_hand, wrist + Vector((s * 0.04, 0.0, -0.14 * target_h)))
        else:
            hand_tip = wrist + Vector((s * 0.04, 0.0, -0.14 * target_h))

        joints[f"hip.{side}"] = hip
        joints[f"knee.{side}"] = knee
        joints[f"ankle.{side}"] = ankle
        joints[f"toe.{side}"] = toe
        joints[f"shoulder.{side}"] = shoulder
        joints[f"elbow.{side}"] = elbow
        joints[f"wrist.{side}"] = wrist
        joints[f"hand_tip.{side}"] = hand_tip

    return joints


def _build_armature(
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    joints: dict[str, Vector],
    target_h: float,
) -> bpy.types.Object:
    scene = bpy.context.scene
    arm_data = bpy.data.armatures.new("DemoArmatureData")
    arm_obj = bpy.data.objects.new("DemoArmature", arm_data)
    scene.collection.objects.link(arm_obj)
    arm_obj.location = (0.0, 0.0, 0.0)

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    specs = [
        ("pelvis", joints["pelvis"], joints["waist"], None, False),
        ("spine", joints["waist"], joints["chest"], "pelvis", True),
        ("chest", joints["chest"], joints["neck_base"], "spine", True),
        ("neck", joints["neck_base"], joints["neck_top"], "chest", True),
        ("head", joints["neck_top"], joints["head_top"], "neck", True),
    ]
    for side in ("L", "R"):
        specs.extend([
            (f"thigh.{side}", joints[f"hip.{side}"], joints[f"knee.{side}"], "pelvis", False),
            (f"shin.{side}", joints[f"knee.{side}"], joints[f"ankle.{side}"], f"thigh.{side}", True),
            (f"foot.{side}", joints[f"ankle.{side}"], joints[f"toe.{side}"], f"shin.{side}", True),
            (f"clavicle.{side}", joints["chest"], joints[f"shoulder.{side}"], "chest", False),
            (f"upper_arm.{side}", joints[f"shoulder.{side}"], joints[f"elbow.{side}"], f"clavicle.{side}", True),
            (f"forearm.{side}", joints[f"elbow.{side}"], joints[f"wrist.{side}"], f"upper_arm.{side}", True),
            (f"hand.{side}", joints[f"wrist.{side}"], joints[f"hand_tip.{side}"], f"forearm.{side}", True),
        ])

    ebones = arm_data.edit_bones
    created: dict[str, bpy.types.EditBone] = {}
    for bname, head, tail, parent_name, connected in specs:
        eb = ebones.new(bname)
        eb.head = head
        eb.tail = tail if (tail - head).length > 1e-4 else (head + Vector((0.0, 0.0, 0.05)))
        eb.roll = 0.0
        if parent_name and parent_name in created:
            eb.parent = created[parent_name]
            eb.use_connect = connected
        created[bname] = eb

    bpy.ops.object.mode_set(mode="OBJECT")

    # Parent eyes rigidly to the head bone so eyeballs track cranial motion without tearing
    bpy.ops.object.mode_set(mode="OBJECT")
    for eye in eyes:
        bpy.ops.object.select_all(action="DESELECT")
        eye.select_set(True)
        arm_obj.select_set(True)
        bpy.context.view_layer.objects.active = arm_obj
        arm_obj.data.bones.active = arm_obj.data.bones["head"]
        bpy.ops.object.parent_set(type="BONE", keep_transform=True)

    # Bind body mesh with ARMATURE_AUTO (heat weights on base cage while MULTIRES smooths on top)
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

    # Move Armature modifier BEFORE Multires if needed so subdivision happens post-skinning
    for idx, mod in enumerate(body.modifiers):
        if mod.type == "ARMATURE" and idx > 0:
            while body.modifiers.find(mod.name) > 0:
                bpy.context.view_layer.objects.active = body
                bpy.ops.object.modifier_move_up(modifier=mod.name)

    # Strip cross-gap heat-weight bleed between hanging arms/hands and torso/thighs
    vgroups = body.vertex_groups
    idx_to_name = {vg.index: vg.name for vg in vgroups}
    name_to_idx = {vg.name: vg.index for vg in vgroups}
    for v in body.data.vertices:
        zn = v.co.z / target_h
        ax = abs(v.co.x)
        split_x = rb._arm_split_x(min(0.84, max(0.44, zn)), "male")
        side = "L" if v.co.x >= 0.0 else "R"
        other = "R" if side == "L" else "L"
        arm_bones_self = {f"clavicle.{side}", f"upper_arm.{side}", f"forearm.{side}", f"hand.{side}"}
        arm_bones_all = {f"{b}.{sd}" for b in ("upper_arm", "forearm", "hand") for sd in ("L", "R")}

        if zn >= 0.34 and zn < 0.75 and ax > split_x + 0.008:
            # Hanging arm / forearm / hand: forbid torso, legs, and opposite side weights
            for g in list(v.groups):
                bname = idx_to_name.get(g.group, "")
                if bname not in arm_bones_self or other in bname:
                    vgroups[bname].remove([v.index])
        elif zn < 0.68 and ax < split_x - 0.006:
            # Thighs / hips / waist: forbid hanging arm weights
            for g in list(v.groups):
                bname = idx_to_name.get(g.group, "")
                if bname in arm_bones_all:
                    vgroups[bname].remove([v.index])

    # Normalize surviving weights & rescue any zero-weight vertices via domain-safe closest bone
    bone_segs = [
        (b.name, b.head_local.copy(), b.tail_local.copy())
        for b in arm_obj.data.bones
    ]
    zero_count = 0
    for v in body.data.vertices:
        zn = v.co.z / target_h
        ax = abs(v.co.x)
        split_x = rb._arm_split_x(min(0.84, max(0.44, zn)), "male")
        side = "L" if v.co.x >= 0.0 else "R"
        is_arm_dom = zn >= 0.34 and zn < 0.75 and ax > split_x + 0.008
        is_body_dom = zn < 0.68 and ax < split_x - 0.006

        cur_weights = [(idx_to_name.get(g.group, ""), g.weight) for g in v.groups if g.weight > 1e-5]
        total_w = sum(w for _, w in cur_weights)
        if total_w > 1e-4:
            for bname, w in cur_weights:
                if bname in name_to_idx:
                    vgroups[bname].add([v.index], w / total_w, "REPLACE")
            continue

        zero_count += 1
        best_name = "pelvis"
        best_d2 = 1e9
        for bname, h0, t0 in bone_segs:
            if is_arm_dom and bname not in {f"upper_arm.{side}", f"forearm.{side}", f"hand.{side}"}:
                continue
            if is_body_dom and bname.startswith(("upper_arm.", "forearm.", "hand.")):
                continue
            seg = t0 - h0
            sl2 = seg.length_squared
            k = max(0.0, min(1.0, (v.co - h0).dot(seg) / sl2)) if sl2 > 1e-8 else 0.0
            d2 = (v.co - (h0 + seg * k)).length_squared
            if d2 < best_d2:
                best_d2 = d2
                best_name = bname
        vg = vgroups.get(best_name) or vgroups.new(name=best_name)
        vg.add([v.index], 1.0, "REPLACE")
    zero_pct = 100.0 * zero_count / max(1, len(body.data.vertices))
    print(f"ARMATURE_BOUND verts={len(body.data.vertices)} zero_weight_rescued={zero_count} ({zero_pct:.2f}%)", flush=True)
    if zero_pct > 2.0:
        raise RuntimeError(f"Auto-weight coverage too low: {zero_pct:.2f}% zero-weight vertices")

    return arm_obj


def _create_dumbbell_prop(name: str) -> bpy.types.Object:
    bm = bmesh.new()
    # Cylindrical handle along Y (local grip axis -> palm-to-wrist perpendicular when hanging)
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=16,
        radius1=0.016,
        radius2=0.016,
        depth=0.22,
        matrix=Matrix.Rotation(math.radians(90.0), 4, "X"),
    )
    for dy in (-0.095, 0.095):
        bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=8,
            radius1=0.068,
            radius2=0.068,
            depth=0.036,
            matrix=Matrix.Translation(Vector((0.0, dy, 0.0))) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
        )
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)

    mat = bpy.data.materials.new(name + "_Mat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.14, 0.16, 0.19, 1.0)
        bsdf.inputs["Metallic"].default_value = 0.65
        bsdf.inputs["Roughness"].default_value = 0.35
    mesh.materials.append(mat)
    return obj


def _attach_dumbbells(arm_obj: bpy.types.Object) -> list[bpy.types.Object]:
    props: list[bpy.types.Object] = []
    for side, s in (("L", 1.0), ("R", -1.0)):
        db = _create_dumbbell_prop(f"Dumbbell_{side}")
        bone = arm_obj.data.bones[f"hand.{side}"]
        mid = bone.head_local.lerp(bone.tail_local, 0.45) + Vector((-s * 0.018, 0.0, 0.0))
        db.matrix_world = arm_obj.matrix_world @ Matrix.Translation(mid)
        bpy.ops.object.select_all(action="DESELECT")
        db.select_set(True)
        arm_obj.select_set(True)
        bpy.context.view_layer.objects.active = arm_obj
        arm_obj.data.bones.active = bone
        bpy.ops.object.parent_set(type="BONE", keep_transform=True)
        props.append(db)
    return props


def _qaxis(ax: tuple[float, float, float], deg: float) -> Quaternion:
    return Quaternion(Vector(ax), math.radians(deg))


def _exercise_world_orientations(ex_id: str, rep_t: float) -> dict[str, Quaternion]:
    """Return absolute armature-space target orientation quaternions per bone for rep_t in [0..1]."""
    u = 0.5 - 0.5 * math.cos(math.pi * max(0.0, min(1.0, rep_t)))
    out: dict[str, Quaternion] = {}

    if ex_id == "Bodyweight_Squat":
        # Squat down: knees slightly outward over toes, torso forward counterbalance, feet flat on floor
        pelvis_pitch = _qaxis((1, 0, 0), 10.0 * u)
        spine_pitch = _qaxis((1, 0, 0), 22.0 * u)
        out["pelvis"] = pelvis_pitch
        out["spine"] = spine_pitch
        out["chest"] = _qaxis((1, 0, 0), 26.0 * u)
        out["neck"] = _qaxis((1, 0, 0), 8.0 * u)
        out["head"] = Quaternion()
        for side, s in (("L", 1.0), ("R", -1.0)):
            # Thigh pitches forward toward horizontal (-Y) and rotates gently outward (+/-Z)
            thigh_q = _qaxis((0, 0, 1), s * 10.0 * u) @ _qaxis((1, 0, 0), -82.0 * u)
            shin_q = _qaxis((0, 0, 1), s * 6.0 * u) @ _qaxis((1, 0, 0), 18.0 * u)
            foot_q = _qaxis((0, 0, 1), s * 6.0 * u)
            out[f"thigh.{side}"] = thigh_q
            out[f"shin.{side}"] = shin_q
            out[f"foot.{side}"] = foot_q
            # Raise arms comfortably forward for counterbalance
            out[f"clavicle.{side}"] = _qaxis((1, 0, 0), 8.0 * u)
            out[f"upper_arm.{side}"] = _qaxis((0, 1, 0), s * -6.0 * u) @ _qaxis((1, 0, 0), -58.0 * u)
            out[f"forearm.{side}"] = _qaxis((0, 1, 0), s * -8.0 * u) @ _qaxis((1, 0, 0), -72.0 * u)
            out[f"hand.{side}"] = out[f"forearm.{side}"]
    elif ex_id == "Dumbbell_Bicep_Curl":
        # Standing curl: upper arms stay calm beside torso while forearms curl up toward anterior delts
        out["pelvis"] = _qaxis((1, 0, 0), 2.0 * u)
        out["spine"] = _qaxis((1, 0, 0), 2.0 * u)
        out["chest"] = Quaternion()
        for side, s in (("L", 1.0), ("R", -1.0)):
            out[f"upper_arm.{side}"] = _qaxis((1, 0, 0), -8.0 * u)
            out[f"forearm.{side}"] = _qaxis((0, 0, 1), s * -8.0 * u) @ _qaxis((1, 0, 0), -114.0 * u)
            out[f"hand.{side}"] = out[f"forearm.{side}"]
    elif ex_id == "Side_Lateral_Raise":
        # Standing lateral raise: athletic 4-deg lean, arms abduct outward to shoulder height (~78 deg)
        out["pelvis"] = _qaxis((1, 0, 0), 4.0)
        out["spine"] = _qaxis((1, 0, 0), 6.0)
        out["chest"] = _qaxis((1, 0, 0), 6.0)
        for side, s in (("L", 1.0), ("R", -1.0)):
            out[f"thigh.{side}"] = _qaxis((1, 0, 0), -5.0)
            out[f"shin.{side}"] = _qaxis((1, 0, 0), 5.0)
            out[f"foot.{side}"] = Quaternion()
            out[f"clavicle.{side}"] = _qaxis((0, 1, 0), s * -8.0 * u)
            arm_q = _qaxis((0, 1, 0), s * -76.0 * u) @ _qaxis((1, 0, 0), -12.0 * u)
            out[f"upper_arm.{side}"] = arm_q
            out[f"forearm.{side}"] = _qaxis((0, 1, 0), s * -70.0 * u) @ _qaxis((1, 0, 0), -26.0 * u)
            out[f"hand.{side}"] = out[f"forearm.{side}"]
    return out


def _apply_pose_orientations(arm_obj: bpy.types.Object, target_quats: dict[str, Quaternion]) -> None:
    """Apply exact armature-space rotations top-down and keep lowest body vertex grounded at Z=0."""
    applied_arm: dict[str, Quaternion] = {}
    for bone in arm_obj.data.bones:
        pbone = arm_obj.pose.bones[bone.name]
        pbone.rotation_mode = "QUATERNION"
        q_parent_arm = applied_arm.get(bone.parent.name, Quaternion()) if bone.parent else Quaternion()
        q_target_arm = target_quats.get(bone.name, q_parent_arm)
        r_rest = bone.matrix_local.to_quaternion()
        pbone.rotation_quaternion = r_rest.inverted() @ (q_parent_arm.inverted() @ q_target_arm) @ r_rest
        applied_arm[bone.name] = q_target_arm


def _ground_armature_z(arm_obj: bpy.types.Object, body: bpy.types.Object) -> float:
    arm_obj.location = (0.0, 0.0, 0.0)
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = body.evaluated_get(deps)
    mesh = ev.to_mesh()
    mat = body.matrix_world
    min_z = min((mat @ v.co).z for v in mesh.vertices)
    ev.to_mesh_clear()
    arm_obj.location = (0.0, 0.0, -min_z)
    deps.update()
    return -min_z


def _setup_demo_camera_and_lights(
    target_h: float, width: int, height: int, samples: int, threads: int
) -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = True
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = max(4, int(samples))
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
    scene.cycles.filter_width = 1.4
    scene.render.threads_mode = "FIXED"
    scene.render.threads = max(1, int(threads))

    scene.display_settings.display_device = "sRGB"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.view_settings.gamma = 1.0

    if scene.world is None:
        scene.world = bpy.data.worlds.new("DemoWorld")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.045, 0.047, 0.052, 1.0)
        bg.inputs[1].default_value = 0.35

    # Camera at 30 deg azimuth looking at mid-body so sagittal & frontal motion read cleanly
    az = math.radians(30.0)
    dist = 6.0
    aim = Vector((0.0, 0.0, target_h * 0.50))
    cam_pos = Vector((dist * math.sin(az), -dist * math.cos(az), target_h * 0.50))
    cam_data = bpy.data.cameras.new("DemoCam")
    cam_data.type = "ORTHO"
    cam_data.sensor_fit = "VERTICAL"
    cam_data.ortho_scale = target_h * 1.18
    cam_data.clip_start = 0.1
    cam_data.clip_end = 50.0
    cam_obj = bpy.data.objects.new("DemoCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = cam_pos
    cam_obj.rotation_euler = (aim - cam_pos).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    def _light(name: str, loc: tuple[float, float, float], aim_pt: Vector, energy: float, size: float, col=(1.0, 1.0, 1.0)):
        ld = bpy.data.lights.new(name=name, type="AREA")
        ld.energy = energy
        ld.size = size
        ld.color = col
        lo = bpy.data.objects.new(name=name, object_data=ld)
        scene.collection.objects.link(lo)
        lo.location = Vector(loc)
        lo.rotation_euler = (aim_pt - lo.location).to_track_quat("-Z", "Y").to_euler()

    _light("DemoKey", (-2.4, -2.2, 2.55), aim, 68.0, 1.20, (1.0, 0.99, 0.98))
    _light("DemoFill", (2.6, -2.0, 1.25), aim, 28.0, 2.60, (0.92, 0.96, 1.0))
    _light("DemoRim", (1.2, 2.5, 2.25), aim, 60.0, 1.20, (0.98, 1.0, 1.0))
    return cam_obj


def _project_pt(scene: bpy.types.Scene, cam_obj: bpy.types.Object, pt_world: Vector) -> list[float]:
    co = world_to_camera_view(scene, cam_obj, pt_world)
    u = max(0.02, min(0.98, float(co.x)))
    v = max(0.02, min(0.98, 1.0 - float(co.y)))
    return [round(u, 4), round(v, 4)]


def _extract_frame_anchors_and_bbox(
    scene: bpy.types.Scene,
    cam_obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    body: bpy.types.Object,
    ex_id: str,
) -> tuple[dict[str, list[float]], list[float]]:
    def _bone_mid(bname: str, frac: float = 0.5) -> Vector:
        pb = arm_obj.pose.bones[bname]
        p0 = arm_obj.matrix_world @ pb.head
        p1 = arm_obj.matrix_world @ pb.tail
        return p0.lerp(p1, frac)

    anchors = {
        "head": _project_pt(scene, cam_obj, _bone_mid("head", 0.55)),
        "neck": _project_pt(scene, cam_obj, _bone_mid("neck", 0.5)),
        "shoulder": _project_pt(scene, cam_obj, _bone_mid("upper_arm.L", 0.05)),
        "chest": _project_pt(scene, cam_obj, _bone_mid("chest", 0.45)),
        "elbow": _project_pt(scene, cam_obj, _bone_mid("forearm.L", 0.05)),
        "hand": _project_pt(scene, cam_obj, _bone_mid("hand.L", 0.45)),
        "hip": _project_pt(scene, cam_obj, _bone_mid("pelvis", 0.25)),
        "knee": _project_pt(scene, cam_obj, _bone_mid("shin.L", 0.05)),
        "foot": _project_pt(scene, cam_obj, _bone_mid("foot.L", 0.45)),
    }

    deps = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(deps)
    mesh = ev.to_mesh()
    mat = body.matrix_world
    us: list[float] = []
    vs: list[float] = []
    for v in mesh.vertices:
        co = world_to_camera_view(scene, cam_obj, mat @ v.co)
        us.append(float(co.x))
        vs.append(1.0 - float(co.y))
    ev.to_mesh_clear()
    bbox = [
        round(max(0.0, min(us)), 4),
        round(max(0.0, min(vs)), 4),
        round(min(1.0, max(us)), 4),
        round(min(1.0, max(vs)), 4),
    ]
    return anchors, bbox


def render_exercise(ex_id: str, args: argparse.Namespace) -> dict:
    spec = PILOT_EXERCISES[ex_id]
    bpy.ops.wm.open_mainfile(filepath=bpy.data.filepath)
    pivot, body, eyes, target_h, _r_max = rb._clear_scene_and_prepare("male")
    _bake_body_world(pivot, body, eyes)
    _apply_exercise_clay_materials(
        body, eyes, target_h, spec["primaryMuscles"], spec["secondaryMuscles"]
    )
    joints = _sample_joint_positions(body, target_h)
    arm_obj = _build_armature(body, eyes, joints, target_h)
    if spec.get("prop") == "dumbbell":
        _attach_dumbbells(arm_obj)
    cam_obj = _setup_demo_camera_and_lights(
        target_h, args.width, args.height, args.samples, args.threads
    )

    scene = bpy.context.scene
    work_ex = args.work_dir / ex_id
    if work_ex.exists():
        shutil.rmtree(work_ex)
    work_ex.mkdir(parents=True, exist_ok=True)

    frames = max(4, int(args.frames))
    if args.frame_indices.strip():
        indices = [int(x.strip()) for x in args.frame_indices.split(",") if x.strip()]
    else:
        indices = list(range(frames))

    def _rep_t_for(idx: int) -> float:
        # Smooth symmetric half-cycle 0..1..0 across `frames` frames
        half = frames / 2.0
        if idx <= half:
            return float(idx) / max(1.0, half)
        return float(frames - idx) / max(1.0, frames - half)

    # Record start/peak motion arrow positions from poses t=0 and t=1
    _apply_pose_orientations(arm_obj, _exercise_world_orientations(ex_id, 0.0))
    _ground_armature_z(arm_obj, body)
    a0, _ = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body, ex_id)

    _apply_pose_orientations(arm_obj, _exercise_world_orientations(ex_id, 1.0))
    _ground_armature_z(arm_obj, body)
    a1, _ = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body, ex_id)

    preview_idx = max(0, min(frames - 1, int(round(frames * spec.get("previewFraction", 0.44)))))
    if preview_idx not in indices:
        indices_to_render = sorted(set(indices + [preview_idx]))
    else:
        indices_to_render = indices

    preview_anchors = a0
    preview_bbox = [0.25, 0.05, 0.75, 0.95]

    for idx in indices_to_render:
        t_val = _rep_t_for(idx)
        _apply_pose_orientations(arm_obj, _exercise_world_orientations(ex_id, t_val))
        _ground_armature_z(arm_obj, body)
        if idx == preview_idx:
            preview_anchors, preview_bbox = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body, ex_id)
        out_png = work_ex / f"frame_{idx:02d}.png"
        scene.render.filepath = str(out_png)
        bpy.ops.render.render(write_still=True)

    arrow_key = "hip" if ex_id == "Bodyweight_Squat" else "hand"
    meta_doc = {
        "version": 1,
        "id": ex_id,
        "status": "render3d",
        "width": args.width,
        "height": args.height,
        "frames": frames,
        "renderedIndices": indices_to_render,
        "previewIdx": preview_idx,
        "primaryMuscles": spec["primaryMuscles"],
        "secondaryMuscles": spec["secondaryMuscles"],
        "subjectBbox": preview_bbox,
        "anchors": preview_anchors,
        "motionArrow": {
            "from": a0[arrow_key],
            "to": a1[arrow_key],
        },
    }
    (work_ex / "meta.json").write_text(json.dumps(meta_doc, indent=2) + "\n", encoding="utf-8")
    print(f"RENDER_DEMO3D_OK id={ex_id} frames={len(indices_to_render)} out={work_ex}", flush=True)
    return meta_doc


def main() -> int:
    args = _parse_args()
    req_ids = [x.strip() for x in args.exercises.split(",") if x.strip()]
    for ex_id in req_ids:
        if ex_id not in PILOT_EXERCISES:
            raise ValueError(f"Unsupported pilot exercise id: {ex_id}")
        render_exercise(ex_id, args)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
