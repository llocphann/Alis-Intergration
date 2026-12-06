#!/usr/bin/env python3
"""Headless Blender 4.5+ turntable renderer for CC0 realistic human bodies.

Renders 360x720 orthographic beauty RGBA PNGs, exact flat-color anatomical
muscle ID pass PNGs, and 3D bisected measurement loops into an output directory
for consumption by scripts/build-body3d-frames.py.
"""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

TARGET_HEIGHTS = {
    "male": 1.78,
    "female": 1.68,
}

# Match BodyMannequin3DEngine.js _project(): positive yawDeg rotates the front
# (-Y) toward screen right (+X) and brings anatomical Right (-X) forward (-Y).
YAW_SIGN = 1

# Exact sRGB-quantized triples (levels 0, 128, 255) for crisp ID separation.
# (128, 128, 128) is reserved for neutral unmapped body regions.
MUSCLE_ID_RGB: dict[str, tuple[int, int, int]] = {
    "chest": (255, 0, 0),
    "abdominals": (0, 255, 0),
    "obliques": (0, 0, 255),
    "shoulders": (255, 255, 0),
    "biceps": (255, 0, 255),
    "triceps": (0, 255, 255),
    "forearms": (255, 128, 0),
    "traps": (128, 255, 0),
    "lats": (0, 128, 255),
    "middle back": (128, 0, 255),
    "lower back": (255, 0, 128),
    "glutes": (0, 255, 128),
    "quadriceps": (255, 128, 128),
    "hamstrings": (128, 255, 128),
    "adductors": (128, 128, 255),
    "abductors": (255, 255, 128),
    "calves": (255, 128, 255),
}
UNMAPPED_RGB = (128, 128, 128)

RING_SPECS: list[tuple[str, float, str]] = [
    ("neckCm", 0.855, "center"),
    ("shouldersCm", 0.790, "center"),
    ("chestCm", 0.715, "center"),
    ("waistCm", 0.585, "center"),
    ("hipCm", 0.495, "center"),
    ("armCm", 0.675, "arm_pos_x"),
    ("thighCm", 0.365, "limb_pos_x"),
    ("calfCm", 0.175, "limb_pos_x"),
]


def _srgb_chan_to_linear(u8: int) -> float:
    c = float(u8) / 255.0
    if c <= 0.04045:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def _parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gender", choices=("male", "female"), required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--frames", type=int, default=60)
    parser.add_argument("--frame-indices", type=str, default="", help="Optional comma subset e.g. 0,15,30")
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--samples", type=int, default=48)
    parser.add_argument("--skip-id", action="store_true")
    parser.add_argument("--skip-beauty", action="store_true")
    parser.add_argument("--skip-existing", action="store_true")
    return parser.parse_args(argv)


def _arm_split_x(zn: float, gender: str) -> float:
    # Smooth threshold separating torso from hanging arms across zn=[0.44..0.85]
    if gender == "male":
        stops = [(0.44, 0.21), (0.55, 0.19), (0.65, 0.185), (0.74, 0.195), (0.82, 0.185)]
    else:
        stops = [(0.44, 0.20), (0.55, 0.175), (0.65, 0.162), (0.74, 0.168), (0.82, 0.160)]
    if zn <= stops[0][0]:
        return stops[0][1]
    for (z0, x0), (z1, x1) in zip(stops, stops[1:]):
        if zn <= z1:
            t = (zn - z0) / max(1e-6, z1 - z0)
            return x0 + (x1 - x0) * t
    return stops[-1][1]


def _is_neutral_extremity(center: Vector, height_m: float, gender: str) -> bool:
    zn = center.z / height_m
    ax = abs(center.x)
    wscale = 1.0 if gender == "male" else 0.90
    if zn > 0.885 or zn < 0.065:
        return True
    if zn < 0.54 and ax > (0.34 * wscale):
        return True
    return False


def _classify_face(center: Vector, normal: Vector, height_m: float, gender: str) -> str:
    zn = center.z / height_m
    fx = center.x
    ax = abs(fx)
    fy = center.y
    is_male = gender == "male"
    wscale = 1.0 if is_male else 0.90

    # Head, face, hands, and feet stay neutral sculpted clay
    if _is_neutral_extremity(center, height_m, gender):
        return ""

    arm_x = _arm_split_x(zn, gender)
    sh_x = 0.160 if is_male else 0.138

    # 1. Deltoids (curved ellipsoid cap) & Arms
    sh_jx = sh_x + 0.035 * wscale
    sh_rx = 0.075 * wscale
    sh_rz = 0.060
    in_shoulder = (
        ax >= (sh_x - 0.010 * wscale)
        and (((ax - sh_jx) / sh_rx) ** 2 + ((zn - 0.795) / sh_rz) ** 2) <= 1.0
    )
    if in_shoulder:
        return "shoulders"

    if zn >= 0.495 and zn < 0.775 and ax >= arm_x:
        forearm_top = 0.640 - 0.010 * max(0.0, min(1.0, (ax - arm_x) / 0.08))
        if zn < forearm_top:
            return "forearms"
        if fy <= 0.022 and normal.y < 0.25:
            return "biceps"
        return "triceps"

    # 2. Lower body (Legs)
    if zn < 0.455:
        if zn < 0.292:
            in_back_calf = 0.120 <= zn <= 0.290 and (fy > 0.016 or normal.y > 0.14)
            in_side_calf = 0.160 <= zn <= 0.270 and abs(normal.x) > 0.55 and fy > -0.025
            if in_back_calf or in_side_calf:
                return "calves"
            return ""
        leg_cx = 0.095 if is_male else 0.088
        if zn >= 0.292:
            # Inner thigh (softened teardrop cutoff)
            ad_limit = leg_cx - 0.012 - 0.010 * max(0.0, (0.37 - zn) / 0.08)
            if ax < ad_limit and zn >= 0.318 and fy <= 0.055:
                return "adductors"
            # Lateral hip abductors stay above mid-thigh (no rectangular bite into anterior quads)
            if ax > leg_cx + (0.068 * wscale) and zn >= 0.432 and abs(normal.x) > 0.65 and fy > -0.020:
                return "abductors"
            if fy > 0.016 or normal.y > 0.20:
                return "hamstrings"
            u_quad = min(1.0, max(0.0, (ax - leg_cx) / max(0.03, 0.075 * wscale)))
            quad_bottom = 0.300 + 0.008 * abs(ax - leg_cx) / 0.06
            quad_top = 0.440 + 0.020 * u_quad
            if quad_bottom <= zn <= quad_top:
                return "quadriceps"
            return ""
        return ""

    # 3. Pelvis & Glutes band (curved per-side ellipse on back/rear)
    if zn < 0.555:
        if fy > 0.015 or normal.y > 0.18:
            gl_cx = 0.075 * wscale
            gl_rx = 0.095 * wscale
            gl_rz = 0.060
            if (((ax - gl_cx) / gl_rx) ** 2 + ((zn - 0.500) / gl_rz) ** 2) <= 1.0 or (
                ax < 0.030 * wscale and 0.455 <= zn <= 0.540
            ):
                return "glutes"
        if ax >= (0.135 * wscale) and zn >= 0.455 and fy >= -0.030 and abs(normal.x) > 0.50:
            return "abductors"
        # Anterior pelvis stays neutral until lower abs start
        if zn >= 0.525 and ax < (0.068 * wscale) and fy <= 0.012 and normal.y <= 0.22:
            return "abdominals"
        return ""

    # 4. Torso, Back & Lateral Obliques/Lats
    # Traps: lateral/posterior neck slope (keep front larynx neutral) + upper posterior diamond [0.715..0.835]
    if 0.818 <= zn <= 0.865 and ax < sh_x + 0.025 * wscale:
        if fy > -0.015 or ax >= 0.042 * wscale:
            return "traps"
    is_back = fy > 0.015 or normal.y > 0.18
    if is_back and 0.715 <= zn <= 0.835:
        trap_half = (0.145 * wscale) * ((zn - 0.715) / (0.835 - 0.715))
        if ax < trap_half:
            return "traps"

    # Anterior Chest (2 rounded pec lobes with curved lower edge) & Abs
    u_pec = min(1.0, ax / max(0.05, sh_x + 0.020 * wscale))
    pec_bottom = (0.700 + 0.030 * (u_pec ** 2)) if is_male else (0.705 + 0.025 * (u_pec ** 2))
    pec_top = 0.808 + 0.012 * u_pec

    if fy <= 0.012 and normal.y <= 0.22:
        if 0.006 < ax < (arm_x - 0.005 * wscale) and pec_bottom <= zn < pec_top:
            return "chest"
        if 0.525 <= zn < pec_bottom:
            t_ab = max(0.0, min(1.0, (zn - 0.525) / max(0.05, pec_bottom - 0.525)))
            abs_half = (0.082 * wscale) * (0.72 + 0.28 * min(1.0, t_ab * 1.4))
            if ax < abs_half:
                return "abdominals"
            if fy < 0.030:
                return "obliques"
        return ""

    # Lateral obliques wrapping onto the side waist while fy < 0.028
    if 0.525 <= zn < pec_bottom and fy < 0.028 and (normal.y <= 0.32 or abs(normal.x) > 0.55) and ax < (arm_x - 0.004 * wscale) and ax >= (0.075 * wscale):
        return "obliques"

    # Posterior torso & lateral V-taper Lats (continuous sweep to arm_x, curved scapular upper border)
    if is_back and 0.675 <= zn <= 0.775:
        t_mb = max(0.0, min(1.0, (zn - 0.675) / 0.100))
        mb_half = (0.088 * wscale) * math.sin(math.pi * t_mb)
        if ax < mb_half:
            return "middle back"

    lat_top = 0.785 - 0.035 * max(0.0, min(1.0, (ax - 0.095 * wscale) / max(0.02, arm_x - 0.095 * wscale)))
    if (is_back or (abs(normal.x) > 0.36 and fy >= -0.022)) and 0.595 <= zn < lat_top and ax < (arm_x - 0.002 * wscale):
        t_lat = max(0.0, min(1.0, (zn - 0.595) / (0.745 - 0.595)))
        s_lat = t_lat * t_lat * (3.0 - 2.0 * t_lat)
        lat_half = (0.068 * wscale) * (1.0 - s_lat) + (arm_x - 0.002 * wscale) * s_lat
        if ax < lat_half or (abs(normal.x) > 0.42 and zn >= 0.635):
            return "lats"
    if is_back and 0.555 <= zn < 0.635 and ax < (0.068 * wscale):
        return "lower back"
    return ""


def _clear_scene_and_prepare(gender: str) -> tuple[bpy.types.Object, bpy.types.Object, list[bpy.types.Object], float, float]:
    target_body = f"GEO-body_{gender}_realistic"
    keep_names = {target_body, f"{target_body}.eye.L", f"{target_body}.eye.R"}

    # Remove unneeded objects completely
    for obj in list(bpy.data.objects):
        if obj.name not in keep_names:
            bpy.data.objects.remove(obj, do_unlink=True)

    scene = bpy.context.scene
    for obj_name in keep_names:
        obj = bpy.data.objects[obj_name]
        if obj.animation_data:
            obj.animation_data_clear()
        if obj.name not in scene.collection.objects:
            scene.collection.objects.link(obj)
        obj.hide_render = False
        obj.hide_viewport = False

    body = bpy.data.objects[target_body]
    eyes = [bpy.data.objects[f"{target_body}.eye.L"], bpy.data.objects[f"{target_body}.eye.R"]]

    for mod in body.modifiers:
        if mod.type == "MULTIRES":
            mod.levels = 2
            mod.render_levels = 2

    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    raw_body_mw = body.matrix_world.copy()
    raw_eye_mws = [eye.matrix_world.copy() for eye in eyes]
    ev = body.evaluated_get(deps)
    mesh = ev.to_mesh()
    pts = [raw_body_mw @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()

    min_x = min(p.x for p in pts)
    max_x = max(p.x for p in pts)
    min_z = min(p.z for p in pts)
    max_z = max(p.z for p in pts)
    raw_h = max_z - min_z
    cx = 0.5 * (min_x + max_x)
    spine_ys = [p.y for p in pts if abs(p.x - cx) < 0.10 and 0.45 * raw_h < (p.z - min_z) < 0.85 * raw_h]
    cy = sum(spine_ys) / max(1, len(spine_ys))

    target_h = TARGET_HEIGHTS[gender]
    scale = target_h / raw_h

    # Rebase body and eyes identically using captured raw world matrices so parent resets never snap eyes away
    xform = Matrix.Scale(scale, 4) @ Matrix.Translation(Vector((-cx, -cy, -min_z)))
    pivot = bpy.data.objects.new("TurntablePivot", None)
    scene.collection.objects.link(pivot)
    pivot.location = (0.0, 0.0, 0.0)
    pivot.rotation_euler = (0.0, 0.0, 0.0)

    body.parent = pivot
    body.matrix_parent_inverse = Matrix.Identity(4)
    body.matrix_world = xform @ raw_body_mw
    for eye, raw_eye_mw in zip(eyes, raw_eye_mws):
        eye.parent = None
        eye.parent = pivot
        eye.matrix_parent_inverse = Matrix.Identity(4)
        eye.matrix_world = xform @ raw_eye_mw

    deps.update()
    # Sanity check: verify both eyes remain seated inside the head's upper-front eye-socket region
    for eye in eyes:
        e_pts = [eye.matrix_world @ v.co for v in eye.data.vertices]
        e_mid = sum(e_pts, Vector()) / max(1, len(e_pts))
        if not (0.895 <= e_mid.z / target_h <= 0.965 and abs(e_mid.x) < 0.06 and -0.125 <= e_mid.y <= -0.065):
            raise RuntimeError(
                f"Eye socket alignment failed for {eye.name}: mid={tuple(round(c, 4) for c in e_mid)} target_h={target_h}"
            )
    ev2 = body.evaluated_get(deps)
    mesh2 = ev2.to_mesh()
    pts2 = [body.matrix_world @ v.co for v in mesh2.vertices]
    ev2.to_mesh_clear()
    r_max = max(math.hypot(p.x, p.y) for p in pts2)
    return pivot, body, eyes, target_h, r_max


def _setup_camera_and_lights(target_h: float, r_max: float, threads: int) -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.resolution_x = 360
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = True

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.threads_mode = "FIXED"
    scene.render.threads = max(1, int(threads))

    scene.display_settings.display_device = "sRGB"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.view_settings.gamma = 1.0

    # Subtle cool bounce ambient (alpha background remains transparent)
    if scene.world is None:
        scene.world = bpy.data.worlds.new("TurntableWorld")
    scene.world.use_nodes = True
    bg_node = scene.world.node_tree.nodes.get("Background")
    if bg_node:
        bg_node.inputs[0].default_value = (0.045, 0.047, 0.052, 1.0)
        bg_node.inputs[1].default_value = 0.35

    # Fit vertical height H AND horizontal turntable envelope (width = 0.5 * ortho_scale)
    ortho_scale = 1.06 * max(target_h, 4.0 * r_max)

    cam_data = bpy.data.cameras.new("TurntableCam")
    cam_data.type = "ORTHO"
    cam_data.sensor_fit = "VERTICAL"
    cam_data.ortho_scale = ortho_scale
    cam_data.clip_start = 0.1
    cam_data.clip_end = 50.0
    cam_obj = bpy.data.objects.new("TurntableCam", cam_data)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = (0.0, -10.0, target_h * 0.5)
    cam_obj.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    scene.camera = cam_obj

    def _add_area_light(name: str, loc: tuple[float, float, float], aim: tuple[float, float, float], energy: float, size: float, color=(1.0, 1.0, 1.0)):
        ldata = bpy.data.lights.new(name=name, type="AREA")
        ldata.energy = energy
        ldata.size = size
        ldata.color = color
        lobj = bpy.data.objects.new(name=name, object_data=ldata)
        scene.collection.objects.link(lobj)
        lobj.location = Vector(loc)
        direction = Vector(aim) - lobj.location
        lobj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        return lobj

    mid_z = target_h * 0.54
    _add_area_light("KeyLight", (-2.60, -1.85, 2.55), (0.0, 0.0, mid_z), energy=68.0, size=1.10, color=(1.0, 0.99, 0.98))
    _add_area_light("FillLight", (2.45, -2.15, 1.25), (0.0, 0.0, target_h * 0.48), energy=26.0, size=2.60, color=(0.92, 0.96, 1.0))
    _add_area_light("RimLight", (1.25, 2.40, 2.25), (0.0, 0.0, target_h * 0.58), energy=62.0, size=1.15, color=(0.98, 1.0, 1.0))

    return cam_obj


def _assign_clay_materials(body: bpy.types.Object, eyes: list[bpy.types.Object]) -> None:
    clay = bpy.data.materials.new("ClaySculpt")
    clay.use_nodes = True
    nt = clay.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf:
        # Studio clay sculpt shader: balanced silver-gray albedo (~0.62..0.72 sRGB)
        # gently shaded in tight anatomical grooves via Ambient Occlusion.
        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 8
        ao.only_local = True
        ao.inputs["Distance"].default_value = 0.055
        ao.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)

        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.20
        ramp.color_ramp.elements[0].color = (0.26, 0.265, 0.275, 1.0)
        ramp.color_ramp.elements[1].position = 0.96
        ramp.color_ramp.elements[1].color = (0.54, 0.545, 0.555, 1.0)

        nt.links.new(ao.outputs["AO"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.55
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.35
    body.data.materials.clear()
    body.data.materials.append(clay)

    eye_mat = bpy.data.materials.new("ClayEye")
    eye_mat.use_nodes = True
    eb = eye_mat.node_tree.nodes.get("Principled BSDF")
    if eb:
        eb.inputs["Base Color"].default_value = (0.56, 0.565, 0.575, 1.0)
        eb.inputs["Roughness"].default_value = 0.50
    for eye in eyes:
        eye.data.materials.clear()
        eye.data.materials.append(eye_mat)


def _extract_bisected_rings(body: bpy.types.Object, target_h: float) -> dict[str, list[list[float]]]:
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = body.evaluated_get(deps)
    mesh = ev.to_mesh()
    mat = body.matrix_world.copy()

    bm_base = bmesh.new()
    bm_base.from_mesh(mesh)
    bmesh.ops.transform(bm_base, matrix=mat, verts=bm_base.verts)
    bm_base.normal_update()
    ev.to_mesh_clear()

    rings_out: dict[str, list[list[float]]] = {}

    for zone_key, frac, mode in RING_SPECS:
        z_plane = frac * target_h
        bm = bm_base.copy()
        res = bmesh.ops.bisect_plane(
            bm,
            geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
            plane_co=Vector((0.0, 0.0, z_plane)),
            plane_no=Vector((0.0, 0.0, 1.0)),
            dist=1e-5,
            clear_inner=False,
            clear_outer=False,
        )
        cut_edges = [g for g in res["geom_cut"] if isinstance(g, bmesh.types.BMEdge)]
        adj: dict[int, list[int]] = {}
        coord_map: dict[int, Vector] = {}
        for e in cut_edges:
            v0, v1 = e.verts[0], e.verts[1]
            coord_map[v0.index] = v0.co.copy()
            coord_map[v1.index] = v1.co.copy()
            adj.setdefault(v0.index, []).append(v1.index)
            adj.setdefault(v1.index, []).append(v0.index)

        # Extract connected edge loops ordered smoothly along the bisected perimeter
        visited: set[int] = set()
        loops: list[list[Vector]] = []
        for start_vid in adj:
            if start_vid in visited:
                continue
            stack = [start_vid]
            comp_set: set[int] = set()
            visited.add(start_vid)
            while stack:
                cur = stack.pop()
                comp_set.add(cur)
                for nxt in adj.get(cur, ()):
                    if nxt not in visited:
                        visited.add(nxt)
                        stack.append(nxt)
            if len(comp_set) < 6:
                continue
            # Walk degree-2 loop along connected edges; fall back to angle order if branched
            walked: list[int] = [start_vid]
            walked_set: set[int] = {start_vid}
            cur_v = start_vid
            while len(walked) < len(comp_set):
                cands = [n for n in adj.get(cur_v, ()) if n in comp_set and n not in walked_set]
                if not cands:
                    break
                cur_v = cands[0]
                walked.append(cur_v)
                walked_set.add(cur_v)
            if len(walked) == len(comp_set) and start_vid in adj.get(cur_v, ()):
                pts_comp = [coord_map[vid] for vid in walked]
            else:
                pts_comp = [coord_map[vid] for vid in comp_set]
                cx_l = sum(p.x for p in pts_comp) / len(pts_comp)
                cy_l = sum(p.y for p in pts_comp) / len(pts_comp)
                pts_comp.sort(key=lambda p: math.atan2(p.y - cy_l, p.x - cx_l))
            loops.append(pts_comp)

        if not loops:
            bm.free()
            continue

        chosen: list[Vector]
        if mode == "center":
            # Largest perimeter loop centered near spine X=0
            def _torso_score(lp: list[Vector]) -> float:
                cx_l = sum(p.x for p in lp) / len(lp)
                perim = sum((lp[(i + 1) % len(lp)] - lp[i]).length for i in range(len(lp)))
                return perim - abs(cx_l) * 3.0

            chosen = max(loops, key=_torso_score)
        elif mode == "arm_pos_x":
            pos_loops = [lp for lp in loops if (sum(p.x for p in lp) / len(lp)) > 0.17]
            candidates = pos_loops or loops
            chosen = min(candidates, key=lambda lp: abs((sum(p.x for p in lp) / len(lp)) - 0.27))
        else:
            # +X leg loop (thigh / calf)
            pos_loops = [lp for lp in loops if (sum(p.x for p in lp) / len(lp)) > 0.025]
            candidates = pos_loops or loops
            chosen = min(candidates, key=lambda lp: abs((sum(p.x for p in lp) / len(lp)) - 0.11))

        # Arc-length resample to exactly 32 points
        n_pts = len(chosen)
        cum = [0.0]
        for i in range(n_pts):
            seg = (chosen[(i + 1) % n_pts] - chosen[i]).length
            cum.append(cum[-1] + seg)
        total_len = max(1e-6, cum[-1])
        resampled: list[list[float]] = []
        for s_idx in range(32):
            target_d = (s_idx / 32.0) * total_len
            seg_i = 0
            while seg_i < n_pts - 1 and cum[seg_i + 1] < target_d:
                seg_i += 1
            seg_len = max(1e-8, cum[seg_i + 1] - cum[seg_i])
            k = max(0.0, min(1.0, (target_d - cum[seg_i]) / seg_len))
            p0 = chosen[seg_i]
            p1 = chosen[(seg_i + 1) % n_pts]
            pt = p0.lerp(p1, k)
            resampled.append([round(pt.x, 5), round(pt.y, 5), round(pt.z, 5)])

        rings_out[zone_key] = resampled
        bm.free()

    bm_base.free()
    return rings_out


def _build_id_mesh(body: bpy.types.Object, pivot: bpy.types.Object, target_h: float, gender: str) -> bpy.types.Object:
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = body.evaluated_get(deps)
    mesh = bpy.data.meshes.new_from_object(ev)
    id_obj = bpy.data.objects.new("BodyIDMesh", mesh)
    bpy.context.scene.collection.objects.link(id_obj)

    # Bake normalized transforms into ID mesh vertices directly so pivot rotation stays clean
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.transform(bm, matrix=pivot.matrix_world.inverted() @ body.matrix_world, verts=bm.verts)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()

    id_obj.matrix_world = Matrix.Identity(4)
    id_obj.parent = pivot
    id_obj.matrix_parent_inverse = Matrix.Identity(4)

    # Create emission material per muscle ID + unmapped slot
    id_names = [""] + sorted(MUSCLE_ID_RGB.keys())
    mat_idx_map: dict[str, int] = {}
    mesh.materials.clear()
    for idx, m_name in enumerate(id_names):
        rgb = MUSCLE_ID_RGB[m_name] if m_name else UNMAPPED_RGB
        mat = bpy.data.materials.new(f"IDMat_{m_name or 'unmapped'}")
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out_node = nt.nodes.new("ShaderNodeOutputMaterial")
        emit_node = nt.nodes.new("ShaderNodeEmission")
        emit_node.inputs["Color"].default_value = (
            _srgb_chan_to_linear(rgb[0]),
            _srgb_chan_to_linear(rgb[1]),
            _srgb_chan_to_linear(rgb[2]),
            1.0,
        )
        emit_node.inputs["Strength"].default_value = 1.0
        nt.links.new(emit_node.outputs["Emission"], out_node.inputs["Surface"])
        mesh.materials.append(mat)
        mat_idx_map[m_name] = idx

    from collections import Counter, deque

    labels: list[str] = []
    locked_neutral: list[bool] = []
    for poly in mesh.polygons:
        labels.append(_classify_face(poly.center, poly.normal, target_h, gender))
        locked_neutral.append(_is_neutral_extremity(poly.center, target_h, gender))

    # Build edge-shared face adjacency via bmesh for majority smoothing & island cleanup
    bm_adj = bmesh.new()
    bm_adj.from_mesh(mesh)
    bm_adj.faces.ensure_lookup_table()
    neighbors: list[list[int]] = [[] for _ in bm_adj.faces]
    for f in bm_adj.faces:
        nbr_set: set[int] = set()
        for e in f.edges:
            for nf in e.link_faces:
                if nf.index != f.index:
                    nbr_set.add(nf.index)
        neighbors[f.index] = list(nbr_set)
    bm_adj.free()

    # 4 majority-vote passes over self + adjacent faces; >= 3 votes wins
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

    # Reassign connected islands smaller than 30 faces to dominant neighbor label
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
        if len(comp) < 30 and ext_counts:
            rep_lbl = ext_counts.most_common(1)[0][0]
            for u in comp:
                if not locked_neutral[u]:
                    labels[u] = rep_lbl

    for fi, poly in enumerate(mesh.polygons):
        poly.material_index = mat_idx_map.get(labels[fi], 0)

    return id_obj


def main() -> int:
    args = _parse_args()
    out_dir = args.out.expanduser().resolve()
    beauty_dir = out_dir / "beauty"
    id_dir = out_dir / "id"
    beauty_dir.mkdir(parents=True, exist_ok=True)
    id_dir.mkdir(parents=True, exist_ok=True)

    pivot, body, eyes, target_h, r_max = _clear_scene_and_prepare(args.gender)
    cam_obj = _setup_camera_and_lights(target_h, r_max, args.threads)
    _assign_clay_materials(body, eyes)
    rings = _extract_bisected_rings(body, target_h)

    ortho_scale = cam_obj.data.ortho_scale
    px_per_m = 720.0 / ortho_scale
    cx_px = 180.0
    ground_y_px = 360.0 + target_h * 0.5 * px_per_m

    meta = {
        "gender": args.gender,
        "heightM": target_h,
        "frameCount": args.frames,
        "degPerFrame": 360.0 / float(args.frames),
        "yawSign": YAW_SIGN,
        "imageSize": [360, 720],
        "ortho": {
            "orthoScaleM": round(ortho_scale, 6),
            "pxPerM": round(px_per_m, 4),
            "cxPx": round(cx_px, 4),
            "groundYPx": round(ground_y_px, 4),
        },
        "muscleColors": {k: list(v) for k, v in MUSCLE_ID_RGB.items()},
        "unmappedColor": list(UNMAPPED_RGB),
        "rings": rings,
    }
    (out_dir / f"{args.gender}_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")

    if args.frame_indices.strip():
        indices = [int(x.strip()) for x in args.frame_indices.split(",") if x.strip()]
    else:
        indices = list(range(args.frames))

    scene = bpy.context.scene
    # 1. Beauty Pass
    if not args.skip_beauty:
        scene.cycles.samples = max(4, int(args.samples))
        scene.cycles.use_denoising = True
        scene.cycles.denoiser = "OPENIMAGEDENOISE"
        scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
        scene.cycles.filter_width = 1.4
        for i in indices:
            beauty_out = beauty_dir / f"{args.gender}_{i:02d}.png"
            if args.skip_existing and beauty_out.is_file() and beauty_out.stat().st_size > 0:
                continue
            deg = YAW_SIGN * i * (360.0 / float(args.frames))
            pivot.rotation_euler = (0.0, 0.0, math.radians(deg))
            scene.render.filepath = str(beauty_out)
            bpy.ops.render.render(write_still=True)

    # 2. Exact Muscle ID Pass
    if not args.skip_id:
        pivot.rotation_euler = (0.0, 0.0, 0.0)
        bpy.context.view_layer.update()
        id_obj = _build_id_mesh(body, pivot, target_h, args.gender)
        body.hide_render = True
        for eye in eyes:
            eye.hide_render = True
        id_obj.hide_render = False
        for obj in scene.objects:
            if obj.type == "LIGHT":
                obj.hide_render = True

        # Disable world background emission during ID pass so alpha edges stay pure black
        bg_node = scene.world.node_tree.nodes.get("Background") if scene.world and scene.world.use_nodes else None
        if bg_node:
            bg_node.inputs[1].default_value = 0.0

        scene.cycles.samples = 1
        scene.cycles.use_denoising = False
        scene.cycles.pixel_filter_type = "BOX"
        scene.cycles.filter_width = 0.01

        for i in indices:
            id_out = id_dir / f"{args.gender}_{i:02d}.png"
            if args.skip_existing and id_out.is_file() and id_out.stat().st_size > 0:
                continue
            deg = YAW_SIGN * i * (360.0 / float(args.frames))
            pivot.rotation_euler = (0.0, 0.0, math.radians(deg))
            scene.render.filepath = str(id_out)
            bpy.ops.render.render(write_still=True)

    print(f"RENDER_BODY3D_OK gender={args.gender} frames={len(indices)} rings={len(rings)} out={out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
