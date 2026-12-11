#!/usr/bin/env python3
"""Optimized 3D gym & calisthenics equipment library for Alis 3D exercise demos.

Loads freely licensed online GLB models (CC0 / CC-BY 4.0 from Poly Pizza),
inspects and repairs geometry (strips stray sub-objects, welds split vertices,
recalculates inverted normals, applies bevel/auto-smooth cleanup, normalizes
real-world metric dimensions and origins), supplements missing apparatus
(cable tower, parallel dip bars, incline bench, ab wheel, calf block), and
applies cohesive matte Clay Equipment shaders visually distinct from the light
silver-gray human clay body.
"""
from __future__ import annotations

import math
from pathlib import Path
from typing import Iterable

import bmesh
import bpy
from mathutils import Matrix, Vector

DEFAULT_RAW_DIR = Path.home() / ".cache/alis/tools/gym_equipment_raw"

# Asset provenance for demo3d/SOURCE.md
EQUIPMENT_SOURCES: list[dict[str, str]] = [
    {
        "id": "dumbbell",
        "file": "dumbbell_creativetrio_cc0.glb",
        "title": "Dumbbell",
        "author": "CreativeTrio",
        "license": "CC0 1.0 Public Domain",
        "url": "https://poly.pizza/m/PW9q10xh5g",
        "download": "https://static.poly.pizza/a9b5fb20-6ecb-4f20-996f-88743f2519da.glb",
        "optimizations": "Normalized 100x undersized scale to 0.30m width, centered grip origin, welded split verts, recalculated normals, applied bevel/auto-smooth and dual-tone matte slate clay shader.",
    },
    {
        "id": "barbell",
        "file": "barbell_jtoastie_ccby.glb",
        "title": "Barbell",
        "author": "J-Toastie",
        "license": "CC BY 4.0",
        "url": "https://poly.pizza/m/S3myL1W9d7",
        "download": "https://static.poly.pizza/49e1f458-3b13-44da-9b54-230c8860a08e.glb",
        "optimizations": "Normalized scale to 1.82m Olympic bar width, aligned bar shaft along X axis at origin, welded vertices, recalculated normals, separated bar/plate slots for dual-tone matte clay shader.",
    },
    {
        "id": "kettlebell",
        "file": "kettlebell_polygoogle_ccby.glb",
        "title": "Kettlebell",
        "author": "Poly by Google",
        "license": "CC BY 4.0",
        "url": "https://poly.pizza/m/08Gs4e3L1N8",
        "download": "https://static.poly.pizza/9044238c-c3ef-47ae-a8e1-5a140cb64e78.glb",
        "optimizations": "Normalized height to 0.26m, grounded base at Z=0, welded vertices, recalculated normals, smoothed silhouette, applied matte slate clay shader.",
    },
    {
        "id": "flat_bench",
        "file": "exercise_equipment_sirkitree_ccby.glb",
        "title": "Exercise Equipment (Flat Bench extract)",
        "author": "sirkitree",
        "license": "CC BY 4.0",
        "url": "https://poly.pizza/m/e9qDJpbSTxf",
        "download": "https://static.poly.pizza/bb8bd6c6-b960-47de-902b-1fde4f7c4841.glb",
        "optimizations": "Stripped stray dumbbells, floor bar, and rack uprights; isolated bench mesh, welded doubles, recalculated normals, beveled hard edges, normalized to 1.24m x 0.30m x 0.44m, added clean clay pad/frame shader split.",
    },
    {
        "id": "gym_mat",
        "file": "gymmat_zsky_ccby.glb",
        "title": "Gymmat",
        "author": "Zsky",
        "license": "CC BY 4.0",
        "url": "https://poly.pizza/m/gHLnNRu37P",
        "download": "https://static.poly.pizza/d311a88a-68f2-46c9-a8e1-d634a47430d1.glb",
        "optimizations": "Normalized 100x undersized scale to 1.84m x 0.68m x 0.018m, grounded bottom at Z=0, beveled edges, applied matte stone-slate clay shader.",
    },
]


def _make_clay_equipment_material(
    name: str,
    lo_rgb: tuple[float, float, float],
    hi_rgb: tuple[float, float, float],
    roughness: float = 0.64,
    metallic: float = 0.06,
    specular: float = 0.28,
    ao_dist: float = 0.08,
) -> bpy.types.Material:
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf:
        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 8
        ao.only_local = True
        ao.inputs["Distance"].default_value = ao_dist
        ao.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)

        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.18
        ramp.color_ramp.elements[0].color = (lo_rgb[0], lo_rgb[1], lo_rgb[2], 1.0)
        ramp.color_ramp.elements[1].position = 0.94
        ramp.color_ramp.elements[1].color = (hi_rgb[0], hi_rgb[1], hi_rgb[2], 1.0)

        nt.links.new(ao.outputs["AO"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = specular
    return mat


def get_equipment_materials() -> dict[str, bpy.types.Material]:
    """Return cohesive clay-like equipment materials clearly distinct from the silver clay body.

    Body clay is bright neutral silver (0.26..0.54 linear, roughness 0.55).
    Equipment uses deep cool slate-blue clay (0.075..0.185) for heavy frames/plates
    and muted warm stone-slate clay (0.145..0.285) for cushions/handles/mats so
    Body vs Equipment reads unmistakably on both dark and light UI surfaces.
    """
    return {
        "primary": _make_clay_equipment_material(
            "EquipClayPrimary",
            (0.080, 0.108, 0.148),
            (0.182, 0.232, 0.298),
            roughness=0.64,
            metallic=0.05,
            specular=0.28,
            ao_dist=0.085,
        ),
        "accent": _make_clay_equipment_material(
            "EquipClayAccent",
            (0.110, 0.135, 0.165),
            (0.228, 0.264, 0.304),
            roughness=0.72,
            metallic=0.0,
            specular=0.24,
            ao_dist=0.070,
        ),
        "cable": _make_clay_equipment_material(
            "EquipClayCable",
            (0.205, 0.252, 0.315),
            (0.325, 0.382, 0.452),
            roughness=0.56,
            metallic=0.04,
            specular=0.26,
            ao_dist=0.040,
        ),
    }


def _import_glb_meshes(glb_path: Path) -> list[bpy.types.Object]:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))
    added = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in added if o.type == "MESH"]
    empties = [o for o in added if o.type != "MESH"]

    # Bake world transforms into each mesh and detach from GLTF root empties
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.transform(bm, matrix=mw, verts=bm.verts)
        bm.normal_update()
        bm.to_mesh(o.data)
        bm.free()
        o.data.update()

    for emp in empties:
        bpy.data.objects.remove(emp, do_unlink=True)
    return meshes


def _join_and_clean_meshes(
    meshes: list[bpy.types.Object],
    name: str,
    weld_dist: float = 1e-4,
    bevel_width: float = 0.0,
    smooth_angle_deg: float = 38.0,
) -> bpy.types.Object:
    if not meshes:
        raise RuntimeError(f"No meshes to join for {name}")
    bm_all = bmesh.new()
    for o in meshes:
        bm_tmp = bmesh.new()
        bm_tmp.from_mesh(o.data)
        bmesh.ops.transform(bm_tmp, matrix=o.matrix_world, verts=bm_tmp.verts)
        bm_tmp.to_mesh(o.data)
        bm_tmp.free()
        bm_all.from_mesh(o.data)

    # Clean up geometry: weld doubles, remove degenerate faces, fix inverted normals
    if weld_dist > 0:
        bmesh.ops.remove_doubles(bm_all, verts=bm_all.verts, dist=weld_dist)
    bmesh.ops.dissolve_degenerate(bm_all, dist=1e-5, edges=bm_all.edges)
    bmesh.ops.recalc_face_normals(bm_all, faces=bm_all.faces)

    if bevel_width > 0.0:
        sharp_edges = [
            e for e in bm_all.edges
            if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(52.0)
        ]
        if sharp_edges:
            bmesh.ops.bevel(
                bm_all,
                geom=sharp_edges,
                offset=bevel_width,
                segments=2,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
            bmesh.ops.recalc_face_normals(bm_all, faces=bm_all.faces)

    bm_all.normal_update()
    new_mesh = bpy.data.meshes.new(name + "_Mesh")
    bm_all.to_mesh(new_mesh)
    bm_all.free()

    # Smooth-shade curved faces while keeping sharp mechanical edges crisp via EdgeSplit
    for p in new_mesh.polygons:
        p.use_smooth = True

    obj = bpy.data.objects.new(name, new_mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = Matrix.Identity(4)

    if smooth_angle_deg < 179.0:
        es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
        es.use_edge_angle = True
        es.split_angle = math.radians(smooth_angle_deg)

    for o in meshes:
        bpy.data.objects.remove(o, do_unlink=True)
    return obj


def _bbox_world(obj: bpy.types.Object) -> tuple[Vector, Vector]:
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    bmin = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    bmax = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return bmin, bmax


def _bake_transform(obj: bpy.types.Object, mat: Matrix) -> None:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.transform(bm, matrix=mat, verts=bm.verts)
    bm.normal_update()
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()
    obj.matrix_world = Matrix.Identity(4)


def _normalize_box(
    obj: bpy.types.Object,
    target_dims: tuple[float | None, float | None, float | None],
    ground_z: bool = False,
) -> None:
    """Center X/Y and either center Z or ground min-Z at 0, scaling uniformly or per-axis."""
    bmin, bmax = _bbox_world(obj)
    size = bmax - bmin
    cx = 0.5 * (bmin.x + bmax.x)
    cy = 0.5 * (bmin.y + bmax.y)
    cz = bmin.z if ground_z else 0.5 * (bmin.z + bmax.z)
    _bake_transform(obj, Matrix.Translation(Vector((-cx, -cy, -cz))))

    # Compute uniform scale if only one axis is specified, else per-axis scale
    specified = [(i, d) for i, d in enumerate(target_dims) if d is not None and size[i] > 1e-6]
    if len(specified) == 1:
        idx, val = specified[0]
        s = float(val) / max(1e-6, size[idx])
        scale_mat = Matrix.Scale(s, 4)
    else:
        sx = (target_dims[0] / size.x) if (target_dims[0] and size.x > 1e-6) else 1.0
        sy = (target_dims[1] / size.y) if (target_dims[1] and size.y > 1e-6) else 1.0
        sz = (target_dims[2] / size.z) if (target_dims[2] and size.z > 1e-6) else 1.0
        scale_mat = Matrix.Diagonal((sx, sy, sz, 1.0))
    _bake_transform(obj, scale_mat)

    if ground_z:
        bmin2, _ = _bbox_world(obj)
        _bake_transform(obj, Matrix.Translation(Vector((0.0, 0.0, -bmin2.z))))


def _assign_single_mat(obj: bpy.types.Object, mat: bpy.types.Material) -> None:
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.material_index = 0


def _assign_dual_clay_by_radius(
    obj: bpy.types.Object,
    axis: str,
    handle_radius_thresh: float,
    mats: dict[str, bpy.types.Material],
) -> None:
    """Assign accent clay to thinner grip shaft and primary slate clay to heavy weight plates."""
    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for poly in obj.data.polygons:
        c = poly.center
        r = math.hypot(c.y, c.z) if axis == "X" else math.hypot(c.x, c.z)
        poly.material_index = 1 if r <= handle_radius_thresh else 0


def create_dumbbell(name: str = "Equip_Dumbbell", raw_dir: Path = DEFAULT_RAW_DIR) -> bpy.types.Object:
    """Load & optimize CreativeTrio CC0 Dumbbell GLB (grip shaft along Y, 0.30m long)."""
    mats = get_equipment_materials()
    glb = raw_dir / "dumbbell_creativetrio_cc0.glb"
    if glb.is_file():
        meshes = _import_glb_meshes(glb)
        obj = _join_and_clean_meshes(meshes, name, weld_dist=1e-5, smooth_angle_deg=35.0)
        bmin, bmax = _bbox_world(obj)
        size = bmax - bmin
        # Align longest axis along Y (matches hand grip orientation in demo armature)
        if size.x >= size.y and size.x >= size.z:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "Z"))
        elif size.z >= size.y and size.z >= size.x:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "X"))
        _normalize_box(obj, (None, 0.31, None), ground_z=False)
        _assign_dual_clay_by_radius(obj, "Y", 0.028, mats)
        return obj

    # Clean procedural fallback if cache missing
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=18, radius1=0.017, radius2=0.017, depth=0.25,
        matrix=Matrix.Rotation(math.radians(90.0), 4, "X"),
    )
    for dy in (-0.105, 0.105):
        bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=8, radius1=0.068, radius2=0.068, depth=0.044,
            matrix=Matrix.Translation(Vector((0.0, dy, 0.0))) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
        )
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _assign_dual_clay_by_radius(obj, "Y", 0.028, mats)
    return obj


def create_barbell(
    name: str = "Equip_Barbell",
    length_m: float = 1.78,
    raw_dir: Path = DEFAULT_RAW_DIR,
) -> bpy.types.Object:
    """Load & optimize J-Toastie CC-BY Olympic Barbell GLB (bar aligned along X axis at origin)."""
    mats = get_equipment_materials()
    glb = raw_dir / "barbell_jtoastie_ccby.glb"
    if glb.is_file():
        meshes = _import_glb_meshes(glb)
        obj = _join_and_clean_meshes(meshes, name, weld_dist=1e-5, smooth_angle_deg=38.0)
        bmin, bmax = _bbox_world(obj)
        size = bmax - bmin
        # Align longest axis along X
        if size.y >= size.x and size.y >= size.z:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "Z"))
        elif size.z >= size.x and size.z >= size.y:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "Y"))
        _normalize_box(obj, (length_m, None, None), ground_z=False)
        _assign_dual_clay_by_radius(obj, "X", 0.036, mats)
        return obj

    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=20, radius1=0.016, radius2=0.016, depth=length_m,
        matrix=Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )
    for sx in (-1.0, 1.0):
        for off, rad, thk in ((0.62, 0.21, 0.042), (0.68, 0.17, 0.036)):
            bmesh.ops.create_cone(
                bm, cap_ends=True, cap_tris=False, segments=28, radius1=rad, radius2=rad, depth=thk,
                matrix=Matrix.Translation(Vector((sx * off, 0.0, 0.0))) @ Matrix.Rotation(math.radians(90.0), 4, "Y"),
            )
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _assign_dual_clay_by_radius(obj, "X", 0.036, mats)
    return obj


def create_kettlebell(name: str = "Equip_Kettlebell", raw_dir: Path = DEFAULT_RAW_DIR) -> bpy.types.Object:
    """Load & optimize Poly by Google CC-BY Kettlebell GLB (height 0.26m, grounded Z=0)."""
    mats = get_equipment_materials()
    glb = raw_dir / "kettlebell_polygoogle_ccby.glb"
    if glb.is_file():
        meshes = _import_glb_meshes(glb)
        obj = _join_and_clean_meshes(meshes, name, weld_dist=1e-4, smooth_angle_deg=55.0)
        _normalize_box(obj, (None, None, 0.26), ground_z=True)
        _assign_single_mat(obj, mats["primary"])
        return obj
    return create_dumbbell(name, raw_dir)


def create_gym_mat(
    name: str = "Equip_GymMat",
    length_x: float = 1.88,
    width_y: float = 0.72,
    raw_dir: Path = DEFAULT_RAW_DIR,
) -> bpy.types.Object:
    """Load & optimize Zsky CC-BY Gym Mat GLB (aligned X=length, Y=width, bottom at Z=0)."""
    mats = get_equipment_materials()
    glb = raw_dir / "gymmat_zsky_ccby.glb"
    if glb.is_file():
        meshes = _import_glb_meshes(glb)
        obj = _join_and_clean_meshes(meshes, name, weld_dist=1e-5, smooth_angle_deg=35.0)
        bmin, bmax = _bbox_world(obj)
        size = bmax - bmin
        # Ensure thinnest axis is Z and longest axis is X
        if size.y < size.z and size.y < size.x:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "X"))
        bmin, bmax = _bbox_world(obj)
        size = bmax - bmin
        if size.y > size.x:
            _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "Z"))
        _normalize_box(obj, (length_x, width_y, 0.018), ground_z=True)
        _assign_single_mat(obj, mats["accent"])
        return obj

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(length_x, width_y, 0.018), verts=bm.verts)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.006, segments=2, affect="EDGES", clamp_overlap=True)
    bmesh.ops.translate(bm, vec=(0.0, 0.0, 0.009), verts=bm.verts)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _assign_single_mat(obj, mats["accent"])
    return obj


def create_flat_bench(
    name: str = "Equip_FlatBench",
    length_y: float = 1.24,
    width_x: float = 0.30,
    height_z: float = 0.44,
    raw_dir: Path = DEFAULT_RAW_DIR,
) -> bpy.types.Object:
    """Extract & optimize the weight bench from sirkitree CC-BY Exercise Equipment GLB.

    Strips stray dumbbells/barbells/uprights, repairs normals, bevels hard pad edges,
    aligns length along Y, grounds feet at Z=0, and applies dual-tone frame/cushion clay.
    """
    mats = get_equipment_materials()
    glb = raw_dir / "exercise_equipment_sirkitree_ccby.glb"
    if glb.is_file():
        meshes = _import_glb_meshes(glb)
        # Identify the flat bench sub-mesh: wide horizontal low pad (mesh236905106 / lowest mid-length mesh)
        bench_cand = None
        for m in meshes:
            if "236905106" in m.name or "236905106" in m.data.name:
                bench_cand = m
                break
        if bench_cand is None:
            # Fallback heuristic: pick widest low horizontal box with height < 0.55 and width > 0.5
            scored = []
            for m in meshes:
                bmin, bmax = _bbox_world(m)
                sz = bmax - bmin
                if sz.z < 0.55 and max(sz.x, sz.y) > 0.55:
                    scored.append((max(sz.x, sz.y), m))
            if scored:
                scored.sort(key=lambda kv: kv[0], reverse=True)
                bench_cand = scored[0][1]

        if bench_cand is not None:
            for m in meshes:
                if m is not bench_cand:
                    bpy.data.objects.remove(m, do_unlink=True)
            obj = _join_and_clean_meshes([bench_cand], name, weld_dist=5e-4, bevel_width=0.008, smooth_angle_deg=35.0)
            bmin, bmax = _bbox_world(obj)
            size = bmax - bmin
            # Align longest horizontal axis along Y
            if size.x > size.y:
                _bake_transform(obj, Matrix.Rotation(math.radians(90.0), 4, "Z"))
            _normalize_box(obj, (width_x, length_y, height_z), ground_z=True)
            # Cushion top (top 22% of bench height) gets matte stone-slate pad clay; legs get dark slate clay
            obj.data.materials.clear()
            obj.data.materials.append(mats["primary"])
            obj.data.materials.append(mats["accent"])
            for p in obj.data.polygons:
                p.material_index = 1 if p.center.z >= height_z * 0.78 else 0
            return obj

        for m in meshes:
            bpy.data.objects.remove(m, do_unlink=True)

    # Clean procedural bench fallback
    bm = bmesh.new()
    # Cushion pad
    pad_res = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(width_x, length_y, 0.075), verts=pad_res["verts"])
    bmesh.ops.translate(bm, vec=(0.0, 0.0, height_z - 0.0375), verts=pad_res["verts"])
    # Center spine beam + front/back T-legs
    beam = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(0.065, length_y * 0.78, 0.06), verts=beam["verts"])
    bmesh.ops.translate(bm, vec=(0.0, 0.0, height_z - 0.105), verts=beam["verts"])
    for ly in (-length_y * 0.36, length_y * 0.36):
        post = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.065, 0.065, height_z - 0.11), verts=post["verts"])
        bmesh.ops.translate(bm, vec=(0.0, ly, (height_z - 0.11) * 0.5), verts=post["verts"])
        foot = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(width_x * 1.38, 0.07, 0.045), verts=foot["verts"])
        bmesh.ops.translate(bm, vec=(0.0, ly, 0.0225), verts=foot["verts"])
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.008, segments=2, affect="EDGES", clamp_overlap=True)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        p.material_index = 1 if p.center.z >= height_z * 0.78 else 0
    return obj


def create_incline_bench(
    name: str = "Equip_InclineBench",
    backrest_deg: float = 38.0,
) -> bpy.types.Object:
    """Clean studio-clay incline weight bench (seat at Z=0.43m, angled backrest at backrest_deg)."""
    mats = get_equipment_materials()
    bm = bmesh.new()

    def _add_box(dims: tuple[float, float, float], loc: tuple[float, float, float], rot_x_deg: float = 0.0):
        res = bmesh.ops.create_cube(bm, size=1.0)
        m = (
            Matrix.Translation(Vector(loc))
            @ Matrix.Rotation(math.radians(rot_x_deg), 4, "X")
            @ Matrix.Diagonal((dims[0], dims[1], dims[2], 1.0))
        )
        bmesh.ops.transform(bm, matrix=m, verts=res["verts"])

    # Floor T-feet & main spine frame
    _add_box((0.46, 0.065, 0.045), (0.0, -0.46, 0.0225))
    _add_box((0.46, 0.065, 0.045), (0.0, 0.44, 0.0225))
    _add_box((0.065, 0.92, 0.055), (0.0, -0.01, 0.065))
    # Front upright & rear incline support strut
    _add_box((0.060, 0.060, 0.34), (0.0, -0.34, 0.23))
    _add_box((0.055, 0.055, 0.62), (0.0, 0.32, 0.36), rot_x_deg=-18.0)

    # Seat cushion (slight 12 deg upward tilt toward front)
    _add_box((0.30, 0.34, 0.068), (0.0, -0.26, 0.43), rot_x_deg=-10.0)
    # Angled backrest cushion pivoting from (0, -0.06, 0.44) upward toward +Y
    back_len = 0.80
    rad = math.radians(backrest_deg)
    bx_y = -0.04 + 0.5 * back_len * math.cos(rad)
    bx_z = 0.44 + 0.5 * back_len * math.sin(rad)
    _add_box((0.29, back_len, 0.068), (0.0, bx_y, bx_z), rot_x_deg=backrest_deg)

    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.008, segments=2, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        is_pad = (p.center.z > 0.38 and abs(p.center.x) > 0.045) or (p.center.z > 0.42)
        p.material_index = 1 if is_pad else 0
    return obj


def create_pullup_station(
    name: str = "Equip_PullupStation",
    bar_z: float = 2.18,
    width_x: float = 1.24,
    raw_dir: Path = DEFAULT_RAW_DIR,
) -> bpy.types.Object:
    """Create clean symmetric calisthenics pull-up station (supplementary low-poly clay frame).

    The raw online monkeybars_sirkitree_ccby.glb candidate was inspected and rejected due to
    an asymmetric shorter left leg and skewed overhead beam; this builds a symmetric twin-post
    calisthenics portal matching the Sketchfab calisthenics reference with a level grip bar.
    """
    mats = get_equipment_materials()
    # Build clean symmetric twin-post calisthenics portal (matching the Sketchfab calisthenics reference)
    # using clean beveled square uprights, corner gussets, stabilizer feet, and centered tubular pull-up bar.
    bm = bmesh.new()
    half_x = width_x * 0.46
    post_h = bar_z + 0.06

    for sx in (-1.0, 1.0):
        px = sx * half_x
        # Ground stabilizer foot rail (Z=0..0.045)
        foot = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.085, 0.72, 0.045), verts=foot["verts"])
        bmesh.ops.translate(bm, vec=(px, 0.0, 0.0225), verts=foot["verts"])
        # Flush vertical upright post seated directly into stabilizer foot
        post = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.062, 0.062, post_h), verts=post["verts"])
        bmesh.ops.translate(bm, vec=(px, 0.0, post_h * 0.5), verts=post["verts"])
        # Top mounting collar around pull-up bar joint
        collar = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.078, 0.078, 0.075), verts=collar["verts"])
        bmesh.ops.translate(bm, vec=(px, 0.0, bar_z), verts=collar["verts"])

    # Clean cylindrical horizontal pull-up grip bar centered at exact bar_z
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=20,
        radius1=0.021,
        radius2=0.021,
        depth=width_x * 0.94,
        matrix=Matrix.Translation(Vector((0.0, 0.0, bar_z))) @ Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )
    bmesh.ops.bevel(
        bm,
        geom=[e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.2],
        offset=0.004,
        segments=1,
        affect="EDGES",
        clamp_overlap=True,
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        p.material_index = 1 if (abs(p.center.z - bar_z) < 0.032 and abs(p.center.x) < half_x - 0.04) else 0
    return obj


def create_parallel_dip_bars(
    name: str = "Equip_DipBars",
    bar_z: float = 1.20,
    spacing_x: float = 0.54,
    length_y: float = 0.78,
) -> bpy.types.Object:
    """Clean calisthenics parallel dip bars inspired by the low-poly calisthenics reference."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    half_x = spacing_x * 0.5
    half_y = length_y * 0.5

    for sx in (-1.0, 1.0):
        x = sx * half_x
        # Ground foot rail
        foot = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.075, length_y + 0.24, 0.042), verts=foot["verts"])
        bmesh.ops.translate(bm, vec=(x, 0.0, 0.021), verts=foot["verts"])
        # Twin vertical uprights
        for sy in (-1.0, 1.0):
            bmesh.ops.create_cone(
                bm, cap_ends=True, cap_tris=False, segments=16, radius1=0.024, radius2=0.024, depth=bar_z,
                matrix=Matrix.Translation(Vector((x, sy * half_y, bar_z * 0.5))),
            )
        # Top cylindrical grip bar along Y
        bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=18, radius1=0.022, radius2=0.022, depth=length_y + 0.06,
            matrix=Matrix.Translation(Vector((x, 0.0, bar_z))) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
        )
    # Rear stabilizer crossbar at floor level
    cross = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(spacing_x, 0.055, 0.036), verts=cross["verts"])
    bmesh.ops.translate(bm, vec=(0.0, half_y, 0.025), verts=cross["verts"])

    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.2],
                    offset=0.004, segments=1, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(40.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        p.material_index = 1 if p.center.z >= bar_z - 0.03 else 0
    return obj


def create_cable_tower(
    name: str = "Equip_CableTower",
    tower_pos: Vector = Vector((-0.92, 0.0, 0.0)),
    pulley_z: float = 1.58,
    tower_height: float = 2.04,
) -> tuple[bpy.types.Object, Vector]:
    """Clean clay-shaded cable pulley tower inspired by the Gym-Equipments reference.

    Returns (tower_object, pulley_world_origin).
    """
    tower_height = max(float(tower_height), float(pulley_z) + 0.14)
    mats = get_equipment_materials()
    bm = bmesh.new()

    def _box(dims: tuple[float, float, float], loc: tuple[float, float, float]):
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=dims, verts=res["verts"])
        bmesh.ops.translate(bm, vec=loc, verts=res["verts"])

    # Sleek base plate & top cap proportional to athlete stature
    _box((0.36, 0.48, 0.048), (0.0, 0.0, 0.024))
    _box((0.34, 0.44, 0.052), (0.0, 0.0, tower_height - 0.026))
    # Twin vertical frame posts + rear spine
    for sy in (-0.18, 0.18):
        _box((0.055, 0.055, tower_height), (-0.10, sy, tower_height * 0.5))
    # Front adjustable pulley rail facing +X (toward user)
    _box((0.048, 0.055, tower_height), (0.13, 0.0, tower_height * 0.5))

    # Stacked weight plates inside tower (8 distinct beveled bricks)
    for k in range(8):
        z_plate = 0.14 + k * 0.088
        _box((0.22, 0.34, 0.068), (-0.06, 0.0, z_plate))

    # Pulley carriage + wheel at pulley_z on the +X face
    _box((0.12, 0.11, 0.13), (0.18, 0.0, pulley_z))
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=18, radius1=0.048, radius2=0.048, depth=0.028,
        matrix=Matrix.Translation(Vector((0.23, 0.0, pulley_z))) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
    )

    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.2],
                    offset=0.005, segments=1, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = tower_pos
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        # Weight stack plates and pulley wheel get accent stone clay for crisp visual separation
        is_accent = (p.center.x < 0.06 and 0.08 < p.center.z < 0.86) or (p.center.x > 0.16)
        p.material_index = 1 if is_accent else 0

    pulley_world = tower_pos + Vector((0.24, 0.0, pulley_z))
    return obj, pulley_world


def create_dynamic_cable(name: str = "Equip_CableLine") -> bpy.types.Object:
    """Create a taut cylinder + handle assembly updated per frame between pulley and hand."""
    mats = get_equipment_materials()
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mats["cable"])
    obj.data.materials.append(mats["accent"])
    return obj


def update_dynamic_cable(
    cable_obj: bpy.types.Object,
    pulley_pt: Vector,
    hand_pts: list[Vector],
    handle_style: str = "single",
    handle_axis: Vector | None = None,
    out_dir: Vector | None = None,
) -> None:
    """Rebuild taut cable + ergonomic handle geometry from pulley_pt to hand_pts for the current frame."""
    bm = bmesh.new()
    if not hand_pts:
        bm.to_mesh(cable_obj.data)
        bm.free()
        return

    mid_hand = sum(hand_pts, Vector((0.0, 0.0, 0.0))) / float(len(hand_pts))

    def _add_seg(p0: Vector, p1: Vector, radius: float, mat_idx: int):
        vec = p1 - p0
        length = vec.length
        if length < 1e-4:
            return
        mid = (p0 + p1) * 0.5
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=12,
            radius1=radius, radius2=radius, depth=length,
            matrix=Matrix.Translation(mid) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mat_idx

    def _add_cap(pt: Vector, radius: float, mat_idx: int):
        res = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=radius, matrix=Matrix.Translation(pt))
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mat_idx

    if handle_style == "bar" and len(hand_pts) >= 2:
        # Revolving straight pushdown bar with center clevis + end collars
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((0.0, 0.0, 1.0))
        clevis = mid_hand + pull_dir * 0.042
        _add_seg(pulley_pt, clevis, 0.0065, 0)
        _add_seg(clevis, mid_hand, 0.011, 1)
        span = hand_pts[1] - hand_pts[0]
        if span.length > 0.05:
            d = span.normalized()
            p_a = hand_pts[0] - d * 0.075
            p_b = hand_pts[1] + d * 0.075
            _add_seg(p_a, p_b, 0.017, 1)
            _add_cap(p_a, 0.024, 1)
            _add_cap(p_b, 0.024, 1)
    elif handle_style == "lat_bar" and len(hand_pts) >= 2:
        # Ergonomic wide lat-pulldown bar with angled outer tips & center swivel collar
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((0.0, 0.0, 1.0))
        clevis = mid_hand + pull_dir * 0.055
        _add_seg(pulley_pt, clevis, 0.0065, 0)
        _add_seg(clevis, mid_hand, 0.012, 1)
        span = hand_pts[1] - hand_pts[0]
        if span.length > 0.05:
            d = span.normalized()
            p0_in = hand_pts[0] - d * 0.06
            p1_in = hand_pts[1] + d * 0.06
            _add_seg(p0_in, p1_in, 0.017, 1)
            # Subtle 22-deg downward ergonomic tip bend beyond the hands
            tip_a = p0_in - d * 0.12 - Vector((0.0, 0.0, 0.045))
            tip_b = p1_in + d * 0.12 - Vector((0.0, 0.0, 0.045))
            _add_seg(p0_in, tip_a, 0.016, 1)
            _add_seg(p1_in, tip_b, 0.016, 1)
            _add_cap(tip_a, 0.020, 1)
            _add_cap(tip_b, 0.020, 1)
    elif handle_style == "v_bar" and len(hand_pts) >= 2:
        # Close-grip neutral V-bar row triangle: twin parallel grip bars meeting cleanly at front apex
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((-1.0, 0.0, 0.0))
        apex = mid_hand + pull_dir * 0.125
        _add_seg(pulley_pt, apex, 0.0065, 0)
        _add_cap(apex, 0.018, 1)
        g_ax = handle_axis.normalized() if (handle_axis is not None and handle_axis.length > 1e-4) else Vector((0.0, 0.0, 1.0))
        for hp in hand_pts:
            top_p = hp + g_ax * 0.072
            bot_p = hp - g_ax * 0.072
            _add_seg(bot_p, top_p, 0.016, 1)
            _add_seg(apex, top_p, 0.012, 1)
            _add_seg(apex, bot_p, 0.012, 1)
    elif handle_style == "rope" and len(hand_pts) >= 2:
        # Twin braided cable rope with sculpted rubber stopper knobs cleanly outside pinkies
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((-1.0, 0.0, 0.0))
        sep = (hand_pts[1] - hand_pts[0]).length
        junc_dist = max(0.18, min(0.34, 0.16 + sep * 0.48))
        junc = mid_hand + pull_dir * junc_dist
        _add_seg(pulley_pt, junc, 0.0065, 0)
        _add_cap(junc, 0.019, 1)
        for hp in hand_pts:
            hp_grip = hp + pull_dir * 0.022
            seg_d = (hp_grip - junc).normalized() if (hp_grip - junc).length > 1e-4 else -pull_dir
            knob_pt = hp_grip + seg_d * 0.034
            _add_seg(junc, knob_pt, 0.014, 1)
            _add_cap(knob_pt, 0.020, 1)
    else:
        # Oriented D-handle / two-hand woodchopper stirrup aligned with actual hand grip axis
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((-1.0, 0.0, 0.0))
        if handle_axis is not None and handle_axis.length > 1e-4:
            g_ax = handle_axis - pull_dir * handle_axis.dot(pull_dir)
            if g_ax.length < 1e-4:
                g_ax = handle_axis
            g_ax = g_ax.normalized()
        else:
            g_ax = Vector((0.0, 0.0, 1.0))
        grip_c = mid_hand + (out_dir.normalized() * 0.022 if (out_dir is not None and out_dir.length > 1e-4) else pull_dir * 0.022)
        end_a = grip_c - g_ax * 0.068
        end_b = grip_c + g_ax * 0.068
        apex = grip_c + pull_dir * 0.125 + (out_dir.normalized() * 0.048 if (out_dir is not None and out_dir.length > 1e-4) else Vector((0.0, 0.0, 0.0)))
        _add_seg(pulley_pt, apex, 0.0065, 0)
        _add_seg(end_a, end_b, 0.014, 1)
        _add_seg(apex, end_a, 0.008, 1)
        _add_seg(apex, end_b, 0.008, 1)
        _add_cap(apex, 0.013, 1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(cable_obj.data)
    bm.free()
    for p in cable_obj.data.polygons:
        p.use_smooth = True
    cable_obj.data.update()


def create_ab_wheel(name: str = "Equip_AbWheel") -> bpy.types.Object:
    """Clean clay-shaded ab roller wheel (wheel center at local Z=0.095, handle along X)."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Center wheel disc
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=24, radius1=0.095, radius2=0.095, depth=0.055,
        matrix=Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )
    # Grip handles extending along X
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=16, radius1=0.018, radius2=0.018, depth=0.34,
        matrix=Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _assign_dual_clay_by_radius(obj, "X", 0.032, mats)
    return obj


def create_calf_block(name: str = "Equip_CalfBlock") -> bpy.types.Object:
    """Clean clay-shaded calf raise elevation block (grounded Z=0, top at Z=0.11m, local Y=[-0.10,+0.04])."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    res = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(0.56, 0.14, 0.11), verts=res["verts"])
    bmesh.ops.translate(bm, vec=(0.0, -0.03, 0.055), verts=res["verts"])
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.008, segments=2, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _assign_single_mat(obj, mats["primary"])
    return obj


def create_lat_pulldown_station(
    name: str = "Equip_LatPulldown",
    seat_z: float = 0.44,
    pulley_z: float = 2.12,
) -> tuple[bpy.types.Object, Vector]:
    """Create clay-shaded lat pulldown tower + seat pad + knee pads + overhead pulley boom."""
    mats = get_equipment_materials()
    bm = bmesh.new()

    def _box(dims: tuple[float, float, float], loc: tuple[float, float, float]):
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=dims, verts=res["verts"])
        bmesh.ops.translate(bm, vec=loc, verts=res["verts"])

    # Floor center spine rail (narrowed to 0.26m so planted feet rest cleanly on floor beside rail) & tower spine at Y = -0.68
    _box((0.26, 1.12, 0.048), (0.0, -0.34, 0.024))
    _box((0.52, 0.28, 0.048), (0.0, -0.72, 0.024))
    for sx in (-0.18, 0.18):
        _box((0.06, 0.06, pulley_z + 0.08), (sx, -0.74, (pulley_z + 0.08) * 0.5))
    # Overhead top cap & forward pulley cantilever over Y = -0.24 (clears face cleanly!)
    _box((0.46, 0.78, 0.07), (0.0, -0.47, pulley_z + 0.05))
    for k in range(8):
        _box((0.30, 0.22, 0.066), (0.0, -0.70, 0.14 + k * 0.086))
    # Pulley wheel at (0, -0.24, pulley_z)
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=18, radius1=0.052, radius2=0.052, depth=0.028,
        matrix=Matrix.Translation(Vector((0.0, -0.24, pulley_z))) @ Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )
    # Seat post + upholstered seat pad (top at seat_z=0.44)
    _box((0.065, 0.065, seat_z - 0.05), (0.0, -0.02, (seat_z - 0.05) * 0.5))
    _box((0.30, 0.36, 0.068), (0.0, -0.02, seat_z - 0.034))
    # Knee-roller support upright & horizontal thigh rollers (rests cleanly atop seated thighs at Z=0.695)
    _box((0.055, 0.055, 0.685), (0.0, -0.36, 0.3425))
    _box((0.05, 0.14, 0.05), (0.0, -0.29, 0.685))
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=16, radius1=0.038, radius2=0.038, depth=0.42,
        matrix=Matrix.Translation(Vector((0.0, -0.23, 0.695))) @ Matrix.Rotation(math.radians(90.0), 4, "Y"),
    )

    bmesh.ops.bevel(
        bm,
        geom=[e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.2],
        offset=0.005, segments=1, affect="EDGES", clamp_overlap=True,
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        is_pad = (p.center.y > -0.30 and p.center.z > 0.37 and p.center.z < 0.65) or (p.center.y < -0.56 and p.center.z < 0.85)
        p.material_index = 1 if is_pad else 0

    return obj, Vector((0.0, -0.24, pulley_z - 0.04))


def create_low_row_station(
    name: str = "Equip_LowRow",
    seat_z: float = 0.44,
    pulley_z: float = 0.56,
) -> tuple[bpy.types.Object, Vector]:
    """Create clay-shaded seated cable row tower + bench + angled footplates facing -X."""
    mats = get_equipment_materials()
    bm = bmesh.new()

    def _box(dims: tuple[float, float, float], loc: tuple[float, float, float], rot_y_deg: float = 0.0):
        res = bmesh.ops.create_cube(bm, size=1.0)
        m = (
            Matrix.Translation(Vector(loc))
            @ Matrix.Rotation(math.radians(rot_y_deg), 4, "Y")
            @ Matrix.Diagonal((dims[0], dims[1], dims[2], 1.0))
        )
        bmesh.ops.transform(bm, matrix=m, verts=res["verts"])

    # Horizontal main rail along X + rear cable tower at X = -0.96
    _box((1.56, 0.10, 0.05), (-0.22, 0.0, 0.025))
    _box((0.40, 0.54, 0.055), (-0.94, 0.0, 0.0275))
    _box((0.36, 0.50, 0.065), (-0.94, 0.0, 2.04))
    for sy in (-0.20, 0.20):
        _box((0.065, 0.065, 2.06), (-1.04, sy, 1.03))
    _box((0.055, 0.065, 2.06), (-0.80, 0.0, 1.03))
    for k in range(8):
        _box((0.20, 0.34, 0.068), (-0.96, 0.0, 0.14 + k * 0.088))
    # Low pulley carriage & wheel at (-0.74, 0, pulley_z)
    _box((0.12, 0.11, 0.13), (-0.76, 0.0, pulley_z))
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=18, radius1=0.048, radius2=0.048, depth=0.028,
        matrix=Matrix.Translation(Vector((-0.71, 0.0, pulley_z))) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
    )
    # Angled footplates at X = -0.57 (cleanly tilted for feet at Z=0.22..0.46 without sole penetration)
    _box((0.04, 0.42, 0.30), (-0.57, 0.0, 0.28), rot_y_deg=-26.0)
    # Bench post + cushioned row seat (top at Z=seat_z, spanning X=-0.02..+0.46)
    _box((0.065, 0.065, seat_z - 0.05), (0.22, 0.0, (seat_z - 0.05) * 0.5))
    _box((0.52, 0.30, 0.068), (0.22, 0.0, seat_z - 0.034))
    _box((0.07, 0.42, 0.045), (0.44, 0.0, 0.0225))

    bmesh.ops.bevel(
        bm,
        geom=[e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.2],
        offset=0.005, segments=1, affect="EDGES", clamp_overlap=True,
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)

    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    for p in obj.data.polygons:
        is_accent = (p.center.x > -0.06 and p.center.z >= seat_z - 0.07) or (p.center.x < -0.84 and 0.08 < p.center.z < 0.86)
        p.material_index = 1 if is_accent else 0

    return obj, Vector((-0.70, 0.0, pulley_z))


def create_inverted_row_bar(
    name: str = "Equip_InvertedRowBar",
    bar_z: float = 1.14,
    width_x: float = 1.24,
) -> bpy.types.Object:
    """Create sleek low horizontal calisthenics bar matching pullup station geometry."""
    return create_pullup_station(name=name, bar_z=bar_z, width_x=width_x)


# =============================================================================
# Extended Clay Equipment Library (Machines, Functional & Conditioning Props)
# =============================================================================

def _finalize_clay_bmesh(
    bm: bmesh.types.BMesh,
    name: str,
    mats: dict[str, bpy.types.Material],
    accent_fn=None,
    bevel_offset: float = 0.005,
) -> bpy.types.Object:
    """Bevel sharp mechanical edges, finalize smooth-shaded mesh, and split clay materials."""
    if bevel_offset > 0.0:
        sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 1.15]
        if sharp:
            bmesh.ops.bevel(bm, geom=sharp, offset=bevel_offset, segments=1, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    es = obj.modifiers.new("AutoSmoothSplit", type="EDGE_SPLIT")
    es.use_edge_angle = True
    es.split_angle = math.radians(38.0)
    obj.data.materials.clear()
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    if accent_fn is not None:
        for p in obj.data.polygons:
            p.material_index = 1 if accent_fn(p) else 0
    else:
        for p in obj.data.polygons:
            p.material_index = 0
    return obj


def _bm_box(
    bm: bmesh.types.BMesh,
    dims: tuple[float, float, float],
    loc: tuple[float, float, float],
    rot_x_deg: float = 0.0,
    rot_y_deg: float = 0.0,
    rot_z_deg: float = 0.0,
) -> None:
    res = bmesh.ops.create_cube(bm, size=1.0)
    m = (
        Matrix.Translation(Vector(loc))
        @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
        @ Matrix.Rotation(math.radians(rot_y_deg), 4, "Y")
        @ Matrix.Rotation(math.radians(rot_x_deg), 4, "X")
        @ Matrix.Diagonal((dims[0], dims[1], dims[2], 1.0))
    )
    bmesh.ops.transform(bm, matrix=m, verts=res["verts"])


def _bm_cyl(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    radius: float,
    segments: int = 16,
) -> None:
    vec = p1 - p0
    length = vec.length
    if length < 1e-4:
        return
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segments,
        radius1=radius, radius2=radius, depth=length,
        matrix=Matrix.Translation(mid) @ rot,
    )


def create_decline_bench(
    name: str = "Equip_DeclineBench",
    decline_deg: float = 18.0,
) -> bpy.types.Object:
    """Decline weight bench sloping down toward +Y (head lower than hips) with knee/ankle rollers at -Y."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Ground feet & frame spine
    _bm_box(bm, (0.48, 0.08, 0.045), (0.0, -0.58, 0.0225))
    _bm_box(bm, (0.48, 0.08, 0.045), (0.0, 0.52, 0.0225))
    _bm_box(bm, (0.07, 1.12, 0.055), (0.0, -0.03, 0.04))
    # Front tall post (at -Y, supports hips/knees) & rear shorter post (at +Y, head end)
    _bm_box(bm, (0.065, 0.065, 0.58), (0.0, -0.44, 0.29))
    _bm_box(bm, (0.065, 0.065, 0.28), (0.0, 0.44, 0.14))
    # Sloped decline pad (center at Y=+0.11, Z=0.40, front edge ends cleanly behind bent knees at Y=-0.37)
    _bm_box(bm, (0.30, 1.00, 0.066), (0.0, 0.11, 0.40), rot_x_deg=-decline_deg)
    # Knee & ankle leg-lock rollers at high front end (-Y): upper pad tucked behind knees, lower pad ahead of shins
    _bm_cyl(bm, Vector((0.0, -0.44, 0.48)), Vector((0.0, -0.48, 0.56)), 0.024)
    _bm_cyl(bm, Vector((0.0, -0.48, 0.56)), Vector((0.0, -0.71, 0.28)), 0.024)
    _bm_cyl(bm, Vector((-0.22, -0.48, 0.56)), Vector((0.22, -0.48, 0.56)), 0.038)
    _bm_cyl(bm, Vector((-0.22, -0.71, 0.28)), Vector((0.22, -0.71, 0.28)), 0.038)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: (
            (p.center.y > -0.42 and p.center.z > 0.25 and abs(p.center.x) <= 0.18)
            or (p.center.y <= -0.42 and p.center.z > 0.23 and abs(p.center.x) > 0.04)
        ),
    )


def create_upright_bench(
    name: str = "Equip_UprightBench",
    backrest_deg: float = 82.0,
) -> bpy.types.Object:
    """Upright seated shoulder-press bench (seat top Z=0.44m, steep backrest at Y=+0.18m)."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.48, 0.07, 0.045), (0.0, -0.26, 0.0225))
    _bm_box(bm, (0.48, 0.07, 0.045), (0.0, 0.36, 0.0225))
    _bm_box(bm, (0.07, 0.64, 0.05), (0.0, 0.05, 0.04))
    _bm_box(bm, (0.065, 0.065, 0.40), (0.0, -0.04, 0.20))
    _bm_box(bm, (0.065, 0.065, 0.42), (0.0, 0.26, 0.21))
    # Seat pad (top at Z=0.44)
    _bm_box(bm, (0.31, 0.36, 0.068), (0.0, -0.02, 0.406))
    # Steep backrest pad angled slightly back (~82 deg from horizontal)
    tilt = 90.0 - backrest_deg
    _bm_box(bm, (0.28, 0.068, 0.72), (0.0, 0.21, 0.78), rot_x_deg=-tilt)
    _bm_box(bm, (0.055, 0.055, 0.68), (0.0, 0.26, 0.76), rot_x_deg=-tilt)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: (p.center.z > 0.37 and p.center.y < 0.235) and abs(p.center.x) <= 0.17,
    )


def create_dual_cable_crossover(
    name: str = "Equip_DualCable",
    span_x: float = 1.96,
    pulley_z: float = 1.76,
) -> tuple[bpy.types.Object, Vector, Vector]:
    """Twin symmetric cable crossover towers on +X/-X with top bridge and pulley points."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    hx = span_x * 0.5
    # Top overhead crossbeam linking twin towers (sleek 2.06m frame)
    _bm_box(bm, (span_x + 0.14, 0.07, 0.07), (0.0, 0.12, 2.06))
    for s in (-1.0, 1.0):
        tx = s * hx
        _bm_box(bm, (0.34, 0.46, 0.048), (tx, 0.12, 0.024))
        _bm_box(bm, (0.06, 0.06, 2.06), (tx + s * 0.08, 0.12, 1.03))
        _bm_box(bm, (0.05, 0.05, 2.06), (tx - s * 0.10, 0.12, 1.03))
        for k in range(8):
            _bm_box(bm, (0.18, 0.28, 0.068), (tx + s * 0.04, 0.12, 0.14 + k * 0.088))
        # Pulley carriage facing inward toward center
        _bm_box(bm, (0.11, 0.11, 0.13), (tx - s * 0.12, 0.12, pulley_z))
        _bm_cyl(
            bm,
            Vector((tx - s * 0.16, 0.10, pulley_z)),
            Vector((tx - s * 0.16, 0.14, pulley_z)),
            0.044,
        )
    obj = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.x) > (hx - 0.18) and 0.08 < p.center.z < 0.88,
    )
    pulley_l = Vector((hx - 0.16, 0.12, pulley_z))
    pulley_r = Vector((-hx + 0.16, 0.12, pulley_z))
    return obj, pulley_l, pulley_r


def update_dynamic_dual_cables(
    cable_obj: bpy.types.Object,
    pulley_l: Vector,
    pulley_r: Vector,
    hand_l: Vector,
    hand_r: Vector,
    out_l: Vector | None = None,
    out_r: Vector | None = None,
) -> None:
    """Update twin independent taut cables + D-handles from left/right pulleys to left/right hands."""
    bm = bmesh.new()

    def _add_seg(p0: Vector, p1: Vector, radius: float, mat_idx: int):
        vec = p1 - p0
        length = vec.length
        if length < 1e-4:
            return
        mid = (p0 + p1) * 0.5
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=10,
            radius1=radius, radius2=radius, depth=length,
            matrix=Matrix.Translation(mid) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mat_idx

    for pulley, hand, out_v in ((pulley_l, hand_l, out_l), (pulley_r, hand_r, out_r)):
        pull_dir = (pulley - hand).normalized() if (pulley - hand).length > 1e-4 else Vector((0.0, 1.0, 0.0))
        out_n = out_v.normalized() if (out_v is not None and out_v.length > 1e-4) else Vector((0.0, -1.0, 0.0))
        # Seat D-handle grip bar cleanly on finger/knuckle side & arch stirrup apex away from wrist cuff!
        g_ax = Vector((0.0, 0.0, 1.0))
        grip_c = hand + out_n * 0.026
        end_a = grip_c - g_ax * 0.055
        end_b = grip_c + g_ax * 0.055
        z_arch = 0.058 if pull_dir.z >= 0.0 else -0.052
        apex = grip_c + pull_dir * 0.130 + out_n * 0.092 + Vector((0.0, 0.0, z_arch))
        _add_seg(pulley, apex, 0.006, 0)
        _add_seg(end_a, end_b, 0.013, 1)
        _add_seg(apex, end_a, 0.0075, 1)
        _add_seg(apex, end_b, 0.0075, 1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(cable_obj.data)
    bm.free()
    for p in cable_obj.data.polygons:
        p.use_smooth = True
    cable_obj.data.update()


def create_pec_deck_machine(name: str = "Equip_PecDeck", seat_z: float = 0.45) -> tuple[bpy.types.Object, bpy.types.Object]:
    """Seated pec-deck / butterfly machine base + dynamic pivoting arm pads."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Floor base stops behind planted feet (front edge Y=-0.22) so feet sit cleanly on floor
    _bm_box(bm, (0.58, 0.90, 0.05), (0.0, 0.25, 0.025))
    _bm_box(bm, (0.44, 0.34, 1.88), (0.0, 0.58, 0.94))
    _bm_box(bm, (0.64, 0.60, 0.07), (0.0, 0.32, 1.88))
    _bm_box(bm, (0.07, 0.07, seat_z - 0.04), (0.0, -0.02, (seat_z - 0.04) * 0.5))
    _bm_box(bm, (0.34, 0.36, 0.068), (0.0, -0.02, seat_z - 0.034))
    _bm_box(bm, (0.28, 0.068, 0.72), (0.0, 0.22, seat_z + 0.36))
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.y < 0.27 and p.center.z > 0.38,
    )
    arms_mesh = bpy.data.meshes.new(name + "_Arms_Mesh")
    arms_obj = bpy.data.objects.new(name + "_Arms", arms_mesh)
    bpy.context.scene.collection.objects.link(arms_obj)
    arms_obj.data.materials.append(mats["primary"])
    arms_obj.data.materials.append(mats["accent"])
    return base, arms_obj


def update_pec_deck_arms(arms_obj: bpy.types.Object, hand_l: Vector, hand_r: Vector, reverse: bool = False) -> None:
    """Update overhead pivoting pec-deck lever arms tracking both hands cleanly."""
    bm = bmesh.new()

    def _seg(p0: Vector, p1: Vector, r: float, mi: int):
        vec = p1 - p0
        if vec.length < 1e-4:
            return
        mid = (p0 + p1) * 0.5
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=12,
            radius1=r, radius2=r, depth=vec.length,
            matrix=Matrix.Translation(mid) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    for s, hand in ((1.0, hand_l), (-1.0, hand_r)):
        pivot = Vector((s * 0.28, 0.14 if not reverse else -0.14, 1.84))
        # Overhead pivoting turret hub & articulated swing boom + vertical grip handle cleanly clearing forearms
        _seg(pivot - Vector((0.0, 0.0, 0.04)), pivot + Vector((0.0, 0.0, 0.04)), 0.036, 1)
        out_x = hand.x + s * 0.065
        out_y = hand.y + (0.045 if reverse else -0.045)
        top_elbow = Vector((out_x, out_y, 1.84))
        arm_top = Vector((out_x, out_y, hand.z + 0.14))
        arm_bot = Vector((out_x, out_y, hand.z - 0.08))
        _seg(pivot, top_elbow, 0.022, 0)
        _seg(top_elbow, arm_top, 0.020, 0)
        # Contoured upright support stanchion slightly forward-lateral of hand (zero wrist/forearm clipping)
        _seg(arm_bot, arm_top, 0.024, 1)
        # Top bridge strut descending into clean vertical handle grip inside hand palm
        _seg(Vector((out_x, out_y, hand.z + 0.115)), Vector((hand.x, hand.y, hand.z + 0.115)), 0.015, 0)
        _seg(Vector((hand.x, hand.y, hand.z - 0.075)), Vector((hand.x, hand.y, hand.z + 0.115)), 0.018, 1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(arms_obj.data)
    bm.free()
    for p in arms_obj.data.polygons:
        p.use_smooth = True
    arms_obj.data.update()


def create_hyperextension_bench(name: str = "Equip_HyperBench") -> bpy.types.Object:
    """45-degree Roman chair back-extension bench (thigh pads at Y=-0.10, Z=0.69; ankle rollers at Y=+0.42, Z=0.28)."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Ground rails
    _bm_box(bm, (0.58, 0.07, 0.045), (0.0, -0.34, 0.0225))
    _bm_box(bm, (0.58, 0.07, 0.045), (0.0, 0.56, 0.0225))
    _bm_box(bm, (0.07, 0.94, 0.05), (0.0, 0.11, 0.04))
    # Angled main spine tube from rear footplate (Y=+0.48, Z=0.08) up to thigh pad (Y=-0.14, Z=0.66)
    _bm_cyl(bm, Vector((0.0, 0.48, 0.08)), Vector((0.0, -0.14, 0.66)), 0.034)
    _bm_cyl(bm, Vector((0.0, -0.24, 0.04)), Vector((0.0, -0.10, 0.62)), 0.030)
    # Footplate & rear ankle roller pads tucked behind Achilles/calves cleanly
    _bm_box(bm, (0.44, 0.24, 0.038), (0.0, 0.50, 0.11), rot_x_deg=44.0)
    _bm_cyl(bm, Vector((-0.24, 0.46, 0.30)), Vector((0.24, 0.46, 0.30)), 0.040)
    # Twin padded thigh/hip cushions tilted 44 deg cleanly beneath anterior thighs
    for sx in (-0.12, 0.12):
        _bm_box(bm, (0.17, 0.22, 0.068), (sx, -0.12, 0.67), rot_x_deg=-44.0)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > 0.56 or (p.center.y > 0.34 and p.center.z > 0.22),
    )


def create_preacher_bench(name: str = "Equip_PreacherBench") -> bpy.types.Object:
    """Seated preacher curl bench (seat top Z=0.44 at Y=+0.12; 44-deg angled arm pad at Y=-0.37, Z=0.69)."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.54, 0.07, 0.045), (0.0, -0.52, 0.0225))
    _bm_box(bm, (0.54, 0.07, 0.045), (0.0, 0.30, 0.0225))
    _bm_box(bm, (0.07, 0.86, 0.05), (0.0, -0.11, 0.04))
    # Seat post & pad
    _bm_box(bm, (0.065, 0.065, 0.40), (0.0, 0.12, 0.20))
    _bm_box(bm, (0.32, 0.34, 0.068), (0.0, 0.12, 0.406))
    # Front upright & 44-deg angled preacher arm cushion clearly forward of torso & thighs
    _bm_box(bm, (0.065, 0.065, 0.65), (0.0, -0.37, 0.325))
    _bm_box(bm, (0.56, 0.30, 0.068), (0.0, -0.37, 0.69), rot_x_deg=44.0)
    # Bar catch cradle
    _bm_box(bm, (0.48, 0.05, 0.05), (0.0, -0.52, 0.48))
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: (p.center.z > 0.56 and p.center.y < -0.18) or (p.center.z > 0.36 and p.center.y > -0.06),
    )


def create_leg_press_machine(name: str = "Equip_LegPress") -> tuple[bpy.types.Object, bpy.types.Object]:
    """45-degree sled leg press frame + reclined seat + dynamic moving footplate sled."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Ground frame rails along Y
    for sx in (-0.32, 0.32):
        _bm_box(bm, (0.065, 1.72, 0.055), (sx, -0.10, 0.0275))
    _bm_box(bm, (0.70, 0.07, 0.055), (0.0, 0.72, 0.0275))
    _bm_box(bm, (0.70, 0.07, 0.055), (0.0, -0.92, 0.0275))
    # Twin 45-deg guide rails ascending toward -Y
    for sx in (-0.28, 0.28):
        _bm_cyl(bm, Vector((sx, 0.15, 0.18)), Vector((sx, -0.98, 1.32)), 0.026)
        _bm_box(bm, (0.06, 0.06, 1.30), (sx, -0.92, 0.65))
    # Reclined backrest (+44 deg rising smoothly toward +Y directly behind athlete) + seat pad + support struts
    _bm_box(bm, (0.36, 0.34, 0.075), (0.0, 0.16, 0.34), rot_x_deg=14.0)
    _bm_box(bm, (0.34, 0.76, 0.075), (0.0, 0.50, 0.59), rot_x_deg=44.0)
    for sx in (-0.12, 0.12):
        _bm_box(bm, (0.055, 0.055, 0.64), (sx, 0.60, 0.32))
    # Side grip handles connected cleanly to seat frame rails (zero floating cylinders!)
    for sx in (-0.32, 0.32):
        _bm_cyl(bm, Vector((sx, 0.08, 0.42)), Vector((sx, 0.36, 0.42)), 0.019)
        _bm_cyl(bm, Vector((sx, 0.08, 0.04)), Vector((sx, 0.08, 0.42)), 0.018)
        _bm_cyl(bm, Vector((sx, 0.36, 0.04)), Vector((sx, 0.36, 0.42)), 0.018)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.x) < 0.20 and p.center.y > -0.02 and p.center.z > 0.26,
    )
    sled_mesh = bpy.data.meshes.new(name + "_Sled_Mesh")
    sled_obj = bpy.data.objects.new(name + "_Sled", sled_mesh)
    bpy.context.scene.collection.objects.link(sled_obj)
    sled_obj.data.materials.append(mats["primary"])
    sled_obj.data.materials.append(mats["accent"])
    return base, sled_obj


def update_leg_press_sled(sled_obj: bpy.types.Object, foot_mid: Vector, plate_offset: float = 0.068) -> None:
    """Position 45-degree footplate sled flush against both planted soles (zero foot penetration or hover)."""
    bm = bmesh.new()
    # Footplate tilted 45 deg facing the seated athlete (+Y, -Z); offset along plate normal (-Y,+Z) scaled by athlete hs
    plate_center = foot_mid + Vector((0.0, -plate_offset, plate_offset))
    _bm_box(bm, (0.66, 0.052, 0.46), tuple(plate_center), rot_x_deg=-45.0)
    # Side weight plates mounted to the sled carriage
    for sx in (-0.42, 0.42):
        _bm_cyl(
            bm,
            plate_center + Vector((sx - 0.04, -0.14, 0.14)),
            plate_center + Vector((sx + 0.04, -0.14, 0.14)),
            0.19,
            segments=20,
        )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(sled_obj.data)
    bm.free()
    for p in sled_obj.data.polygons:
        p.use_smooth = True
        p.material_index = 1 if abs(p.center.x) < 0.34 else 0
    sled_obj.data.update()


def create_leg_extension_machine(name: str = "Equip_LegExt", lap_pad: bool = False) -> tuple[bpy.types.Object, bpy.types.Object]:
    """Seated leg-extension / seated leg-curl chair + dynamic shin/ankle roller lever."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.62, 1.04, 0.05), (0.0, 0.06, 0.025))
    # Floor tie-plate connecting lateral weight stack cleanly to chair base (zero floating tower!)
    _bm_box(bm, (0.58, 0.42, 0.05), (-0.42, 0.16, 0.025))
    _bm_box(bm, (0.07, 0.07, 0.46), (0.0, 0.06, 0.23))
    # Compact seat pad (front edge Y=-0.16) + front roller pivot housing aligned with (0.30, -0.30, 0.54)
    _bm_box(bm, (0.38, 0.40, 0.070), (0.0, 0.04, 0.48))
    _bm_box(bm, (0.34, 0.072, 0.68), (0.0, 0.28, 0.82), rot_x_deg=-12.0)
    # Place weight stack shroud cleanly lateral (-X=-0.56) grounded on tie-plate
    _bm_box(bm, (0.32, 0.32, 1.38), (-0.56, 0.16, 0.69))
    _bm_cyl(bm, Vector((0.0, 0.06, 0.42)), Vector((0.30, -0.30, 0.54)), 0.022)
    _bm_cyl(bm, Vector((0.30, -0.30, 0.04)), Vector((0.30, -0.30, 0.54)), 0.024)
    for sx in (-0.28, 0.28):
        _bm_cyl(bm, Vector((sx, -0.10, 0.62)), Vector((sx, 0.18, 0.62)), 0.019)
        _bm_cyl(bm, Vector((0.18 * (1.0 if sx > 0 else -1.0), 0.14, 0.48)), Vector((sx, 0.14, 0.62)), 0.016)
        _bm_cyl(bm, Vector((0.18 * (1.0 if sx > 0 else -1.0), -0.06, 0.48)), Vector((sx, -0.06, 0.62)), 0.016)
    if lap_pad:
        # Lateral arm-mounted thigh hold-down bolster anchored cleanly outside ±0.28m thighs
        _bm_cyl(bm, Vector((-0.18, -0.18, 0.48)), Vector((-0.29, -0.18, 0.48)), 0.020)
        _bm_cyl(bm, Vector((-0.29, -0.18, 0.48)), Vector((-0.29, -0.18, 0.80)), 0.020)
        _bm_cyl(bm, Vector((-0.29, -0.18, 0.80)), Vector((0.22, -0.18, 0.80)), 0.040)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: (abs(p.center.x) < 0.22 and p.center.z > 0.43) or (lap_pad and p.center.z > 0.75 and p.center.y < -0.12),
    )
    lever_mesh = bpy.data.meshes.new(name + "_Lever_Mesh")
    lever_obj = bpy.data.objects.new(name + "_Lever", lever_mesh)
    bpy.context.scene.collection.objects.link(lever_obj)
    lever_obj.data.materials.append(mats["primary"])
    lever_obj.data.materials.append(mats["accent"])
    return base, lever_obj


def create_lying_leg_curl_machine(name: str = "Equip_LyingCurl") -> tuple[bpy.types.Object, bpy.types.Object]:
    """Prone lying leg-curl bench + dynamic rear ankle roller lever."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.56, 1.56, 0.05), (0.0, 0.00, 0.025))
    _bm_box(bm, (0.07, 0.07, 0.42), (0.0, -0.44, 0.21))
    _bm_box(bm, (0.07, 0.07, 0.46), (0.0, 0.24, 0.23))
    # Grounded rear roller pivot pedestal at (+0.30, +0.44) connecting cam hub solidly to base plate
    _bm_cyl(bm, Vector((0.30, 0.44, 0.04)), Vector((0.30, 0.44, 0.50)), 0.026)
    _bm_cyl(bm, Vector((0.0, 0.24, 0.38)), Vector((0.30, 0.44, 0.50)), 0.022)
    _bm_cyl(bm, Vector((0.25, 0.44, 0.50)), Vector((0.33, 0.44, 0.50)), 0.036)
    # Front torso pad + slight hip-angle thigh pad (top cleanly at Z=0.49..0.52)
    _bm_box(bm, (0.34, 0.70, 0.070), (0.0, -0.34, 0.47), rot_x_deg=-4.0)
    _bm_box(bm, (0.34, 0.52, 0.070), (0.0, 0.20, 0.46), rot_x_deg=-9.0)
    # Front ergonomic grip handles solidly bracketed to front bench post (zero floating pegs!)
    _bm_cyl(bm, Vector((0.0, -0.44, 0.34)), Vector((0.0, -0.74, 0.34)), 0.022)
    _bm_cyl(bm, Vector((-0.25, -0.74, 0.34)), Vector((0.25, -0.74, 0.34)), 0.020)
    for sx in (-0.25, 0.25):
        _bm_cyl(bm, Vector((sx, -0.74, 0.34)), Vector((sx, -0.74, 0.50)), 0.019)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > 0.40 and abs(p.center.x) < 0.19,
    )
    lever_mesh = bpy.data.meshes.new(name + "_Lever_Mesh")
    lever_obj = bpy.data.objects.new(name + "_Lever", lever_mesh)
    bpy.context.scene.collection.objects.link(lever_obj)
    lever_obj.data.materials.append(mats["primary"])
    lever_obj.data.materials.append(mats["accent"])
    return base, lever_obj


def update_roller_lever(
    lever_obj: bpy.types.Object,
    pivot_pt: Vector,
    roller_pt: Vector,
    roller_width: float = 0.46,
) -> None:
    """Update pivoting leg-extension / leg-curl roller arm connecting pivot_pt to roller_pt."""
    bm = bmesh.new()
    side_x = max(abs(pivot_pt.x), roller_width * 0.5 + 0.05) * (1.0 if pivot_pt.x >= 0.0 else -1.0)
    side_piv = Vector((side_x, pivot_pt.y, pivot_pt.z))
    side_end = Vector((side_x, roller_pt.y, roller_pt.z))
    _bm_cyl(bm, side_piv, side_end, 0.020)
    _bm_cyl(bm, Vector((roller_width * 0.5 * (1.0 if side_x >= 0.0 else -1.0), roller_pt.y, roller_pt.z)), side_end, 0.018)
    _bm_cyl(bm, Vector((-roller_width * 0.5, roller_pt.y, roller_pt.z)), Vector((roller_width * 0.5, roller_pt.y, roller_pt.z)), 0.046)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(lever_obj.data)
    bm.free()
    for p in lever_obj.data.polygons:
        p.use_smooth = True
        p.material_index = 1 if abs(p.center.x) < roller_width * 0.49 else 0
    lever_obj.data.update()


def create_seated_hip_machine(name: str = "Equip_HipAbduct") -> tuple[bpy.types.Object, bpy.types.Object]:
    """Seated hip abductor / adductor chair base + dynamic pivoting thigh resistance pads & footrests."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.64, 0.86, 0.05), (0.0, 0.24, 0.025))
    _bm_box(bm, (0.07, 0.07, 0.42), (0.0, 0.14, 0.21))
    _bm_box(bm, (0.38, 0.38, 0.068), (0.0, 0.14, 0.43))
    _bm_box(bm, (0.34, 0.068, 0.66), (0.0, 0.36, 0.77), rot_x_deg=-10.0)
    # Rear weight stack shroud behind seat so front view of thighs/knees/pads is 100% unobstructed
    _bm_box(bm, (0.44, 0.28, 1.24), (0.0, 0.64, 0.62))
    # Front pivot manifold crossbar welded to center post (grounds twin hip-lever hubs!)
    _bm_cyl(bm, Vector((-0.18, 0.10, 0.24)), Vector((0.18, 0.10, 0.24)), 0.026)
    _bm_cyl(bm, Vector((0.0, 0.14, 0.24)), Vector((0.0, 0.10, 0.24)), 0.026)
    # Side stability handgrips bracketed cleanly to seat underside
    for sx in (-0.28, 0.28):
        _bm_cyl(bm, Vector((sx, 0.04, 0.49)), Vector((sx, 0.24, 0.49)), 0.018)
        _bm_cyl(bm, Vector((0.18 * (1.0 if sx > 0 else -1.0), 0.14, 0.42)), Vector((sx, 0.14, 0.49)), 0.016)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.y > -0.06 and p.center.y < 0.42 and p.center.z > 0.38,
    )
    pads_mesh = bpy.data.meshes.new(name + "_Pads_Mesh")
    pads_obj = bpy.data.objects.new(name + "_Pads", pads_mesh)
    bpy.context.scene.collection.objects.link(pads_obj)
    pads_obj.data.materials.append(mats["primary"])
    pads_obj.data.materials.append(mats["accent"])
    return base, pads_obj


def update_seated_hip_pads(
    pads_obj: bpy.types.Object,
    hip_l: Vector,
    hip_r: Vector,
    knee_l: Vector,
    knee_r: Vector,
    ank_l: Vector,
    ank_r: Vector,
    toe_l: Vector | None = None,
    toe_r: Vector | None = None,
    sole_drop: float = 0.098,
    inward: bool = False,
) -> None:
    """Dynamically pivot twin thigh pads (outer for abduction, inner for adduction) & yaw-aligned footrests."""
    bm = bmesh.new()

    def _seg(p0: Vector, p1: Vector, r: float, mi: int):
        vec = p1 - p0
        if vec.length < 1e-4:
            return
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=12,
            radius1=r, radius2=r, depth=vec.length,
            matrix=Matrix.Translation((p0 + p1) * 0.5) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    for s, hip, knee, ank, toe in (
        (1.0, hip_l, knee_l, ank_l, toe_l),
        (-1.0, hip_r, knee_r, ank_r, toe_r),
    ):
        piv = Vector((s * 0.16, 0.10, 0.24))
        # Lateral normal outward from thigh centerline (horizontal plane)
        th_h = Vector((knee.x - hip.x, knee.y - hip.y, 0.0))
        th_dir = th_h.normalized() if th_h.length > 1e-4 else Vector((0.0, -1.0, 0.0))
        out_n = Vector((s * (-th_dir.y), s * th_dir.x, 0.0)).normalized()
        if out_n.x * s < 0.0:
            out_n = -out_n
        pad_n = -out_n if inward else out_n
        pad_off = 0.104 if inward else 0.118
        pad_c = hip.lerp(knee, 0.78) + pad_n * pad_off
        if inward:
            # Keep inner adductor pads strictly on their own side of X=0 (zero L/R pad overlap!)
            if s > 0.0 and pad_c.x < 0.042:
                pad_c.x = 0.042
            elif s < 0.0 and pad_c.x > -0.042:
                pad_c.x = -0.042
        pad_p0 = pad_c - th_dir * 0.088
        pad_p1 = pad_c + th_dir * 0.088
        arm_elbow = Vector((pad_c.x + pad_n.x * 0.036, pad_c.y + pad_n.y * 0.036, 0.24))
        _seg(piv, arm_elbow, 0.022, 0)
        _seg(arm_elbow, pad_c + pad_n * 0.026, 0.020, 0)
        # Cushioned cylindrical resistance roller flanking outer (abduction) or inner (adduction) thigh
        _seg(pad_p0, pad_p1, 0.032, 1)
        # Footrest plate pivots & yaws WITH the actual foot heading, seated flush beneath the full sole (heel -> toes)!
        if toe is not None:
            fh = Vector((toe.x - ank.x, toe.y - ank.y, 0.0))
            foot_fwd = fh.normalized() if fh.length > 1e-4 else th_dir
            # Top surface of footrest sits ~6mm cleanly below actual lowest sole (zero clipping, zero hovering!)
            foot_top_z = max(0.068, min(ank.z - sole_drop, toe.z - 0.026))
        else:
            foot_fwd = th_dir
            foot_top_z = max(0.068, ank.z - sole_drop)
        foot_yaw = math.atan2(foot_fwd.x, -foot_fwd.y)
        foot_plate_thick = 0.018
        plate_c = Vector((
            ank.x + foot_fwd.x * 0.075,
            ank.y + foot_fwd.y * 0.075,
            foot_top_z - foot_plate_thick * 0.5,
        ))
        arm_drop = Vector((arm_elbow.x, arm_elbow.y, plate_c.z))
        _seg(arm_elbow, arm_drop, 0.015, 0)
        _seg(arm_drop, plate_c, 0.014, 0)
        res = bmesh.ops.create_cube(bm, size=1.0)
        m_fp = (
            Matrix.Translation(plate_c)
            @ Matrix.Rotation(foot_yaw, 4, "Z")
            @ Matrix.Diagonal((0.145, 0.255, foot_plate_thick, 1.0))
        )
        bmesh.ops.transform(bm, matrix=m_fp, verts=res["verts"])
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = 1

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(pads_obj.data)
    bm.free()
    for p in pads_obj.data.polygons:
        p.use_smooth = True
    pads_obj.data.update()


def create_plyo_box(name: str = "Equip_PlyoBox", height_z: float = 0.46) -> bpy.types.Object:
    """Sturdy beveled clay plyometric jump / step-up box grounded at Z=0."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (0.64, 0.56, height_z), (0.0, 0.0, height_z * 0.5))
    # Subtle side hand-cutout accent strips
    for sx in (-0.322, 0.322):
        _bm_box(bm, (0.014, 0.22, 0.065), (sx, 0.0, height_z * 0.72))
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > height_z - 0.015,
        bevel_offset=0.012,
    )


def create_prowler_sled(name: str = "Equip_ProwlerSled") -> bpy.types.Object:
    """Heavy clay prowler push sled with twin floor skis, center weight post & vertical push poles."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Twin skis grounded at Z=0
    for sx in (-0.30, 0.30):
        _bm_box(bm, (0.11, 0.96, 0.035), (sx, 0.0, 0.0175))
    # Crossbars & plate deck
    _bm_box(bm, (0.66, 0.46, 0.045), (0.0, 0.02, 0.06))
    # Center weight post + 2 stacked Olympic clay plates
    _bm_cyl(bm, Vector((0.0, 0.02, 0.06)), Vector((0.0, 0.02, 0.56)), 0.025)
    _bm_cyl(bm, Vector((0.0, 0.02, 0.085)), Vector((0.0, 0.02, 0.22)), 0.22, segments=22)
    # Twin vertical push poles on rear (+Y facing athlete)
    for sx in (-0.28, 0.28):
        _bm_cyl(bm, Vector((sx, 0.32, 0.04)), Vector((sx, 0.32, 1.06)), 0.024)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > 0.60 or (abs(p.center.x) < 0.24 and 0.08 < p.center.z < 0.24),
    )


def create_stationary_bike(name: str = "Equip_Bike") -> tuple[bpy.types.Object, bpy.types.Object]:
    """Sleek clay stationary spin bike aligned along Y (front flywheel at -Y, seat at +Y) + dynamic rotating cranks/pedals."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Base stabilizer bars & narrow main spine
    _bm_box(bm, (0.52, 0.07, 0.045), (0.0, -0.56, 0.0225))
    _bm_box(bm, (0.52, 0.07, 0.045), (0.0, 0.48, 0.0225))
    _bm_box(bm, (0.075, 1.08, 0.060), (0.0, -0.04, 0.050))
    # Grounded structural down-tubes connecting base spine solidly to flywheel fork, bottom bracket & seat mast!
    for sx in (-0.058, 0.058):
        _bm_cyl(bm, Vector((sx, -0.46, 0.055)), Vector((sx, -0.46, 0.40)), 0.018)
    _bm_cyl(bm, Vector((0.0, -0.26, 0.060)), Vector((0.0, -0.38, 0.42)), 0.028)
    _bm_cyl(bm, Vector((0.0, 0.02, 0.060)), Vector((0.0, 0.02, 0.34)), 0.030)
    _bm_cyl(bm, Vector((0.0, 0.36, 0.060)), Vector((0.0, 0.16, 0.62)), 0.024)
    # Front heavy flywheel disc cleanly ahead of pedal sweep (Y=-0.46, Z=0.40, rad=0.22)
    _bm_cyl(bm, Vector((-0.040, -0.46, 0.40)), Vector((0.040, -0.46, 0.40)), 0.22, segments=24)
    # Frame diagonals + seat post + contoured racing saddle (ergonomic height Z=0.75, top=0.771 so both Male & Female reach bottom pedal cleanly!)
    _bm_cyl(bm, Vector((0.0, -0.46, 0.40)), Vector((0.0, 0.02, 0.34)), 0.028)
    _bm_cyl(bm, Vector((0.0, 0.02, 0.34)), Vector((0.0, 0.27, 0.73)), 0.024)
    _bm_box(bm, (0.076, 0.17, 0.042), (0.0, 0.28, 0.75))
    # Handlebar stem & ergonomic cross-bar grips (Y=-0.42, Z=0.98)
    _bm_cyl(bm, Vector((0.0, -0.38, 0.40)), Vector((0.0, -0.42, 0.98)), 0.026)
    _bm_cyl(bm, Vector((-0.25, -0.42, 0.98)), Vector((0.25, -0.42, 0.98)), 0.018)
    for sx in (-0.25, 0.25):
        _bm_cyl(bm, Vector((sx, -0.42, 0.98)), Vector((sx, -0.54, 1.01)), 0.017)
    # Bottom bracket crank axle
    _bm_cyl(bm, Vector((-0.10, 0.02, 0.34)), Vector((0.10, 0.02, 0.34)), 0.022)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > 0.82 or (p.center.y < -0.24 and p.center.z < 0.64),
    )
    crank_mesh = bpy.data.meshes.new(name + "_Cranks_Mesh")
    crank_obj = bpy.data.objects.new(name + "_Cranks", crank_mesh)
    bpy.context.scene.collection.objects.link(crank_obj)
    crank_obj.data.materials.append(mats["primary"])
    crank_obj.data.materials.append(mats["accent"])
    return base, crank_obj


def update_bike_cranks(
    crank_obj: bpy.types.Object,
    crank_center: Vector,
    pedal_l: Vector,
    pedal_r: Vector,
) -> None:
    """Update rotating left & right crank arms + flat horizontal pedals directly under planted soles."""
    bm = bmesh.new()

    def _seg(p0: Vector, p1: Vector, r: float, mi: int):
        vec = p1 - p0
        if vec.length < 1e-4:
            return
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=10,
            radius1=r, radius2=r, depth=vec.length,
            matrix=Matrix.Translation((p0 + p1) * 0.5) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    for s, ped in ((1.0, pedal_l), (-1.0, pedal_r)):
        hub = Vector((s * 0.105, crank_center.y, crank_center.z))
        arm_end = Vector((s * 0.115, ped.y, ped.z))
        spindle_end = Vector((ped.x + s * 0.045, ped.y, ped.z))
        _seg(hub, arm_end, 0.015, 0)
        _seg(arm_end, spindle_end, 0.011, 0)
        # Flat horizontal pedal platform centered cleanly at ped (top surface flush below sole!)
        res = bmesh.ops.create_cube(bm, size=1.0)
        m = Matrix.Translation(ped) @ Matrix.Diagonal((0.10, 0.11, 0.022, 1.0))
        bmesh.ops.transform(bm, matrix=m, verts=res["verts"])
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = 1

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(crank_obj.data)
    bm.free()
    for p in crank_obj.data.polygons:
        p.use_smooth = True
    crank_obj.data.update()


def create_medicine_ball(name: str = "Equip_MedBall", radius: float = 0.135) -> bpy.types.Object:
    """Sculpted matte clay medicine ball centered at local origin."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=radius)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.z) < radius * 0.22,
        bevel_offset=0.0,
    )


def create_exercise_ball(name: str = "Equip_ExerciseBall", radius: float = 0.30) -> bpy.types.Object:
    """Large matte clay Swiss / stability exercise ball (~0.60m diameter) with subtle dual-tone bands so roll reads clearly."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=22, radius=radius)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.z) < radius * 0.16 or abs(p.center.y) < radius * 0.10,
        bevel_offset=0.0,
    )


def create_foam_roller(name: str = "Equip_FoamRoller", length: float = 0.48, radius: float = 0.072) -> bpy.types.Object:
    """Smooth cylindrical clay foam roller aligned along X, resting on Z=radius, with subtle dual-tone grip stripe."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_cyl(bm, Vector((-length * 0.5, 0.0, 0.0)), Vector((length * 0.5, 0.0, 0.0)), radius, segments=24)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.y) < radius * 0.45 or abs(p.center.x) > length * 0.38,
        bevel_offset=0.004,
    )


def create_jump_rope(name: str = "Equip_JumpRope") -> bpy.types.Object:
    """Dynamic jump rope handles + sweeping curved clay rope arc."""
    mats = get_equipment_materials()
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mats["cable"])
    obj.data.materials.append(mats["accent"])
    return obj


def update_jump_rope(rope_obj: bpy.types.Object, hand_l: Vector, hand_r: Vector, phase_rad: float) -> None:
    """Rebuild realistic wide-bowed vertical jump rope arc sweeping smoothly under airborne feet & overhead."""
    bm = bmesh.new()
    mid = (hand_l + hand_r) * 0.5
    # Tall vertical-ellipse arc centered around body axis (Y=0.02) with natural lateral rope bow
    # so the loop sweeps cleanly under airborne feet at phase=0, wide behind at pi/2, overhead at pi, wide in front at 3pi/2!
    r_z_down = max(0.92, mid.z - 0.012)
    r_z_up = 1.02
    c_ph = math.cos(phase_rad)
    s_ph = math.sin(phase_rad)
    r_z = r_z_down if c_ph >= 0.0 else r_z_up
    # Slight upward/downward arch bias on side sweeps prevents a flat waist hula-hoop silhouette!
    apex_y = 0.02 + 0.86 * s_ph
    apex_z = max(0.010, mid.z - r_z * c_ph + 0.16 * (s_ph * s_ph))

    tip_l = hand_l + Vector((0.065, 0.0, 0.0))
    tip_r = hand_r + Vector((-0.065, 0.0, 0.0))
    half_x = max(0.32, 0.5 * abs(tip_l.x - tip_r.x))

    pts: list[Vector] = []
    n_seg = 24
    for i in range(n_seg + 1):
        s = i / float(n_seg)
        u_arc = math.sin(math.pi * s)  # 0 at handles, 1 at rope apex
        # Smooth cubic-outward lateral bow keeps the rope outside hips & shoulders on back/front sweeps
        x_lin = tip_l.x * (1.0 - s) + tip_r.x * s
        x_bow = math.copysign(1.0, 0.5 - s) * (0.24 * math.sin(math.pi * 2.0 * min(s, 1.0 - s))) if abs(0.5 - s) > 1e-4 else 0.0
        px = x_lin + x_bow * (0.45 + 0.55 * abs(s_ph))
        py = (tip_l.y * (1.0 - s) + tip_r.y * s) * (1.0 - u_arc) + apex_y * u_arc
        pz = (tip_l.z * (1.0 - s) + tip_r.z * s) * (1.0 - u_arc) + apex_z * u_arc
        # Flatten bottom apex smoothly along floor when passing beneath airborne feet
        if c_ph > 0.55:
            pz = max(0.010, pz)
        else:
            pz = max(0.012, pz)
        pts.append(Vector((px, py, pz)))

    for a, b in zip(pts, pts[1:]):
        vec = b - a
        if vec.length < 1e-4:
            continue
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=8,
            radius1=0.007, radius2=0.007, depth=vec.length,
            matrix=Matrix.Translation((a + b) * 0.5) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = 0

    # Clean cylindrical handles seated inside both curled hands
    for h, sx in ((hand_l, 1.0), (hand_r, -1.0)):
        p0 = h - Vector((sx * 0.06, 0.0, 0.0))
        p1 = h + Vector((sx * 0.065, 0.0, 0.0))
        vec = p1 - p0
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=10,
            radius1=0.015, radius2=0.015, depth=vec.length,
            matrix=Matrix.Translation((p0 + p1) * 0.5) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = 1

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(rope_obj.data)
    bm.free()
    for p in rope_obj.data.polygons:
        p.use_smooth = True
    rope_obj.data.update()


def create_landmine_bar(name: str = "Equip_LandmineBar") -> bpy.types.Object:
    """Dynamic floor-pivoted landmine Olympic barbell + bumper plate at grip end."""
    mats = get_equipment_materials()
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mats["primary"])
    obj.data.materials.append(mats["accent"])
    return obj


def update_landmine_bar(bar_obj: bpy.types.Object, pivot_pt: Vector, hand_pt: Vector) -> None:
    """Align landmine barbell from floor anchor sleeve cleanly into gripping hand with loaded plate."""
    bm = bmesh.new()
    d = (hand_pt - pivot_pt).normalized() if (hand_pt - pivot_pt).length > 1e-4 else Vector((0.0, 0.7, 0.7))
    # End of Olympic landmine sleeve terminates right inside the gripping palm (never protruding back through the wrist!)
    tip = hand_pt + d * 0.004
    plate_c = hand_pt - d * 0.24

    def _cyl_mat(p0: Vector, p1: Vector, r: float, mi: int, segs: int = 16):
        vec = p1 - p0
        if vec.length < 1e-4:
            return
        rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=r, radius2=r, depth=vec.length,
            matrix=Matrix.Translation((p0 + p1) * 0.5) @ rot,
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    # Floor anchor block
    _bm_box(bm, (0.26, 0.26, 0.06), (pivot_pt.x, pivot_pt.y, 0.03))
    # Barbell shaft from pivot to hand grip
    _cyl_mat(pivot_pt, tip, 0.017, 1, 14)
    # Bumper weight plate loaded cleanly below the hand grip (10kg training diameter avoids face/shoulder clipping)
    _cyl_mat(plate_c - d * 0.032, plate_c + d * 0.032, 0.155, 0, 22)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(bar_obj.data)
    bm.free()
    for p in bar_obj.data.polygons:
        p.use_smooth = True
    bar_obj.data.update()


def create_resistance_band(name: str = "Equip_ResistanceBand") -> bpy.types.Object:
    """Dynamic flat studio-clay resistance band stretching cleanly between both hands."""
    mats = get_equipment_materials()
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mats["accent"])
    obj.data.materials.append(mats["primary"])
    return obj


def update_resistance_band(
    band_obj: bpy.types.Object,
    hand_l: Vector,
    hand_r: Vector,
    forward_dir: Vector | None = None,
) -> None:
    """Update flat elastic band ribbon spanning cleanly between both gripping hands."""
    bm = bmesh.new()
    fwd = (forward_dir if forward_dir is not None else Vector((0.0, -1.0, 0.0))).normalized()
    span = hand_r - hand_l
    if span.length < 1e-4:
        span = Vector((-0.2, 0.0, 0.0))
    n_seg = 12
    w_half = 0.016
    t_half = 0.0025
    pts: list[Vector] = []
    # Extend slightly past hand centers into cupped palms with subtle forward tautness
    p_start = hand_l - span.normalized() * 0.02
    p_end = hand_r + span.normalized() * 0.02
    for i in range(n_seg + 1):
        u = i / float(n_seg)
        p = p_start.lerp(p_end, u)
        # Subtle bow slightly forward of chest clearance when near start width
        bow = math.sin(math.pi * u) * 0.012
        pts.append(p + fwd * bow)

    def _seg_box(p0: Vector, p1: Vector):
        vec = p1 - p0
        if vec.length < 1e-5:
            return
        mid = (p0 + p1) * 0.5
        tangent = vec.normalized()
        up = Vector((0.0, 0.0, 1.0))
        norm = tangent.cross(up)
        if norm.length < 1e-4:
            norm = fwd
        else:
            norm.normalize()
        binorm = norm.cross(tangent).normalized()
        rot = Matrix((
            (norm.x, tangent.x, binorm.x, 0.0),
            (norm.y, tangent.y, binorm.y, 0.0),
            (norm.z, tangent.z, binorm.z, 0.0),
            (0.0, 0.0, 0.0, 1.0),
        ))
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.transform(
            bm,
            matrix=Matrix.Translation(mid) @ rot @ Matrix.Diagonal((t_half * 2.0, vec.length * 1.04, w_half * 2.0, 1.0)),
            verts=res["verts"],
        )

    for i in range(n_seg):
        _seg_box(pts[i], pts[i + 1])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(band_obj.data)
    bm.free()
    for p in band_obj.data.polygons:
        p.use_smooth = True
        p.material_index = 0
    band_obj.data.update()


def create_wall_panel(
    name: str = "Equip_WallPanel",
    y_pos: float = -0.62,
    width_x: float = 1.15,
    height_z: float = 2.00,
) -> bpy.types.Object:
    """Minimal matte studio wall panel with floor baseboard for wall stretches."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    _bm_box(bm, (width_x, 0.06, height_z), (0.0, y_pos - 0.03, height_z * 0.5))
    _bm_box(bm, (width_x + 0.04, 0.09, 0.08), (0.0, y_pos - 0.035, 0.04))
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z < 0.09,
    )


def create_low_parallettes(
    name: str = "Equip_LowParallettes",
    handle_z: float = 0.145,
    spacing_x: float = 0.52,
    length_y: float = 0.36,
    center_y: float = -0.34,
    z_base: float = 0.018,
) -> bpy.types.Object:
    """Pair of low push-up parallettes resting flush atop gym mat for deficit/close-grip push-ups."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    half_x = spacing_x * 0.5
    half_y = length_y * 0.5
    leg_h = max(0.05, handle_z - z_base)
    for sx in (-1.0, 1.0):
        px = sx * half_x
        # Cylindrical top grip bar aligned along Y
        _bm_cyl(
            bm,
            Vector((px, center_y - half_y, handle_z)),
            Vector((px, center_y + half_y, handle_z)),
            radius=0.0155,
            segments=16,
        )
        # Front & rear upright posts + wide non-slip transverse feet on mat
        for sy in (-1.0, 1.0):
            py = center_y + sy * (half_y - 0.025)
            _bm_box(bm, (0.028, 0.028, leg_h), (px, py, z_base + leg_h * 0.5))
            _bm_box(bm, (0.145, 0.042, 0.018), (px, py, z_base + 0.009))
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: p.center.z > (handle_z - 0.024),
        bevel_offset=0.003,
    )


def create_ankle_band(name: str = "Equip_AnkleBand") -> bpy.types.Object:
    """Dynamic anchored resistance band for prone mat band leg curls."""
    mats = get_equipment_materials()
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mats["accent"])
    obj.data.materials.append(mats["primary"])
    return obj


def update_ankle_band(
    band_obj: bpy.types.Object,
    anchor_pt: Vector,
    ankle_l: Vector,
    ankle_r: Vector,
) -> None:
    """Rebuild anchored floor post + twin taut elastic resistance straps clearing feet/toes."""
    bm = bmesh.new()

    # Compact weighted studio anchor block behind mat
    res_base = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation(Vector((anchor_pt.x, anchor_pt.y + 0.05, 0.075))) @ Matrix.Diagonal((0.40, 0.14, 0.15, 1.0)),
        verts=res_base["verts"],
    )
    for v in res_base["verts"]:
        for f in v.link_faces:
            f.material_index = 1

    def _strap(p0: Vector, p1: Vector, w_half: float = 0.014, t_half: float = 0.0035):
        vec = p1 - p0
        if vec.length < 1e-4:
            return
        mid = (p0 + p1) * 0.5
        tangent = vec.normalized()
        up = Vector((0.0, 0.0, 1.0))
        side = tangent.cross(up)
        if side.length < 1e-4:
            side = Vector((1.0, 0.0, 0.0))
        else:
            side.normalize()
        binorm = side.cross(tangent).normalized()
        rot = Matrix((
            (side.x, tangent.x, binorm.x, 0.0),
            (side.y, tangent.y, binorm.y, 0.0),
            (side.z, tangent.z, binorm.z, 0.0),
            (0.0, 0.0, 0.0, 1.0),
        ))
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.transform(
            bm,
            matrix=Matrix.Translation(mid) @ rot @ Matrix.Diagonal((w_half * 2.0, vec.length, t_half * 2.0, 1.0)),
            verts=res["verts"],
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = 0

    for target, sx in ((ankle_l, 1.0), (ankle_r, -1.0)):
        a_start = anchor_pt + Vector((sx * 0.20, 0.0, 0.06))
        # Attach strap snugly onto posterior/lateral ankle cuff centered around ankle (<=10mm contact!)
        cuff_center = target + Vector((sx * 0.038, 0.016, 0.008))
        _strap(a_start, cuff_center)
        # Contoured ankle cuff wrapping cleanly around Achilles/lateral malleolus
        cuff_a = target + Vector((sx * 0.038, -0.028, 0.006))
        cuff_b = target + Vector((sx * 0.038, 0.028, 0.006))
        cuff_back = target + Vector((0.0, 0.042, 0.008))
        _strap(cuff_a, cuff_b, w_half=0.014, t_half=0.005)
        _strap(cuff_b, cuff_back, w_half=0.014, t_half=0.005)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(band_obj.data)
    bm.free()
    for p in band_obj.data.polygons:
        p.use_smooth = True
    band_obj.data.update()


def create_trap_bar(name: str = "Equip_TrapBar") -> bpy.types.Object:
    """Olympic hexagonal trap/hex bar with neutral raised side handles & twin loaded plate sleeves."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Hexagonal center cage (inner clearance X=[-0.31,+0.31], Y=[-0.28,+0.28])
    hx, hy, f_x = 0.32, 0.28, 0.16
    hex_pts = [
        Vector((-hx, -0.14, 0.0)), Vector((-f_x, -hy, 0.0)), Vector((f_x, -hy, 0.0)),
        Vector((hx, -0.14, 0.0)), Vector((hx, 0.14, 0.0)), Vector((f_x, hy, 0.0)),
        Vector((-f_x, hy, 0.0)), Vector((-hx, 0.14, 0.0)),
    ]
    for i in range(len(hex_pts)):
        _bm_cyl(bm, hex_pts[i], hex_pts[(i + 1) % len(hex_pts)], 0.016)
    # Raised neutral side grip handles at X=+-0.32, Z=+0.085 (aligned along Y for neutral hands!)
    for sx in (-1.0, 1.0):
        _bm_cyl(bm, Vector((sx * hx, -0.13, 0.0)), Vector((sx * hx, -0.13, 0.085)), 0.015)
        _bm_cyl(bm, Vector((sx * hx, 0.13, 0.0)), Vector((sx * hx, 0.13, 0.085)), 0.015)
        _bm_cyl(bm, Vector((sx * hx, -0.13, 0.085)), Vector((sx * hx, 0.13, 0.085)), 0.016)
        # Outer weight sleeves & clay bumper plates (radius 0.185m -> grounded center Z=0.185 when resting on floor)
        _bm_cyl(bm, Vector((sx * hx, 0.0, 0.0)), Vector((sx * 0.72, 0.0, 0.0)), 0.022)
        _bm_cyl(bm, Vector((sx * 0.44, 0.0, 0.0)), Vector((sx * 0.51, 0.0, 0.0)), 0.185, segments=22)
        _bm_cyl(bm, Vector((sx * 0.53, 0.0, 0.0)), Vector((sx * 0.58, 0.0, 0.0)), 0.155, segments=22)
    return _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: abs(p.center.x) > 0.40 or p.center.z > 0.06,
    )


def create_rowing_ergometer(name: str = "Equip_RowErg") -> tuple[bpy.types.Object, bpy.types.Object, bpy.types.Object]:
    """Indoor concept-style rowing ergometer: static rail/flywheel/foot-stretcher + dynamic sliding seat + chain/handle."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    # Grounded front/rear stabilizer feet + sleek monorail along Y (flywheel front at -Y, tail at +Y)
    _bm_box(bm, (0.52, 0.07, 0.04), (0.0, -0.96, 0.02))
    _bm_box(bm, (0.48, 0.07, 0.04), (0.0, 0.86, 0.02))
    _bm_box(bm, (0.075, 1.56, 0.055), (0.0, 0.08, 0.30))
    _bm_cyl(bm, Vector((0.0, 0.84, 0.03)), Vector((0.0, 0.84, 0.30)), 0.026)
    _bm_cyl(bm, Vector((0.0, -0.68, 0.03)), Vector((0.0, -0.68, 0.32)), 0.026)
    _bm_cyl(bm, Vector((0.0, -0.94, 0.03)), Vector((0.0, -0.84, 0.48)), 0.028)
    # Front flywheel drum at (0, -0.88, 0.48) + chain exit shroud at (0, -0.66, 0.50)
    _bm_cyl(bm, Vector((-0.09, -0.88, 0.48)), Vector((0.09, -0.88, 0.48)), 0.24, segments=24)
    _bm_box(bm, (0.14, 0.26, 0.12), (0.0, -0.74, 0.48))
    # Angled foot-stretcher plates at Y=-0.52, Z=0.28 (tilted 40 deg facing +Y athlete)
    _bm_box(bm, (0.38, 0.04, 0.30), (0.0, -0.52, 0.28), rot_x_deg=40.0)
    base = _finalize_clay_bmesh(
        bm, name, mats,
        accent_fn=lambda p: (p.center.y < -0.62 and p.center.z > 0.24) or (-0.60 < p.center.y < -0.44 and p.center.z > 0.14),
    )
    # Sliding seat carriage (top at Z=0.38m)
    bm_s = bmesh.new()
    _bm_box(bm_s, (0.32, 0.26, 0.056), (0.0, 0.0, 0.352))
    _bm_box(bm_s, (0.11, 0.18, 0.05), (0.0, 0.0, 0.305))
    seat_obj = _finalize_clay_bmesh(bm_s, name + "_Seat", mats, accent_fn=lambda p: p.center.z > 0.32)
    # Dynamic chain & T-handle
    h_mesh = bpy.data.meshes.new(name + "_Handle_Mesh")
    h_obj = bpy.data.objects.new(name + "_Handle", h_mesh)
    bpy.context.scene.collection.objects.link(h_obj)
    h_obj.data.materials.append(mats["primary"])
    h_obj.data.materials.append(mats["accent"])
    return base, seat_obj, h_obj


def update_rowing_erg_handle(handle_obj: bpy.types.Object, hand_l: Vector, hand_r: Vector) -> None:
    """Update taut rowing ergometer chain from flywheel port (0, -0.64, 0.48) to straight wide handle bar."""
    bm = bmesh.new()
    port = Vector((0.0, -0.64, 0.48))
    mid = (hand_l + hand_r) * 0.5
    h_vec = hand_l - hand_r
    h_ax = h_vec.normalized() if h_vec.length > 0.04 else Vector((1.0, 0.0, 0.0))
    half_len = max(0.22, h_vec.length * 0.5 + 0.06)
    _bm_cyl(bm, port, mid, 0.006, segments=8)
    _bm_cyl(bm, mid - h_ax * half_len, mid + h_ax * half_len, 0.015, segments=12)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(handle_obj.data)
    bm.free()
    for p in handle_obj.data.polygons:
        p.use_smooth = True
        p.material_index = 1 if abs(p.center.y - mid.y) < 0.06 else 0
    handle_obj.data.update()
