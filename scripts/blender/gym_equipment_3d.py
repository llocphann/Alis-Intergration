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
    tower_height: float = 2.15,
) -> tuple[bpy.types.Object, Vector]:
    """Clean clay-shaded cable pulley tower inspired by the Gym-Equipments reference.

    Returns (tower_object, pulley_world_origin).
    """
    mats = get_equipment_materials()
    bm = bmesh.new()

    def _box(dims: tuple[float, float, float], loc: tuple[float, float, float]):
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=dims, verts=res["verts"])
        bmesh.ops.translate(bm, vec=loc, verts=res["verts"])

    # Heavy base plate & top cap
    _box((0.42, 0.56, 0.055), (0.0, 0.0, 0.0275))
    _box((0.38, 0.52, 0.065), (0.0, 0.0, tower_height - 0.0325))
    # Twin vertical frame posts + rear spine
    for sy in (-0.21, 0.21):
        _box((0.065, 0.065, tower_height), (-0.11, sy, tower_height * 0.5))
    # Front adjustable pulley rail facing +X (toward user)
    _box((0.055, 0.065, tower_height), (0.14, 0.0, tower_height * 0.5))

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
        # Twin braided cable rope with sculpted rubber stopper knobs outside each pinky
        pull_dir = (pulley_pt - mid_hand).normalized() if (pulley_pt - mid_hand).length > 1e-4 else Vector((-1.0, 0.0, 0.0))
        sep = (hand_pts[1] - hand_pts[0]).length
        junc_dist = max(0.16, min(0.32, 0.14 + sep * 0.45))
        junc = mid_hand + pull_dir * junc_dist
        _add_seg(pulley_pt, junc, 0.0065, 0)
        _add_cap(junc, 0.020, 1)
        for hp in hand_pts:
            seg_d = (hp - junc).normalized() if (hp - junc).length > 1e-4 else -pull_dir
            knob_pt = hp + seg_d * 0.068
            _add_seg(junc, knob_pt, 0.016, 1)
            _add_cap(knob_pt, 0.029, 1)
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
        end_a = mid_hand - g_ax * 0.095
        end_b = mid_hand + g_ax * 0.095
        apex = mid_hand + pull_dir * 0.115
        _add_seg(pulley_pt, apex, 0.0065, 0)
        _add_seg(end_a, end_b, 0.017, 1)
        _add_seg(apex, end_a, 0.010, 1)
        _add_seg(apex, end_b, 0.010, 1)
        _add_cap(apex, 0.014, 1)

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
    """Clean clay-shaded calf raise elevation block (grounded Z=0, top at Z=0.11m)."""
    mats = get_equipment_materials()
    bm = bmesh.new()
    res = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(0.56, 0.20, 0.11), verts=res["verts"])
    bmesh.ops.translate(bm, vec=(0.0, -0.06, 0.055), verts=res["verts"])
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

    # Floor rails & tower spine at Y = -0.68
    _box((0.52, 1.10, 0.05), (0.0, -0.34, 0.025))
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
    # Knee-roller support upright & horizontal thigh rollers (rests cleanly atop seated thighs at Z=0.65)
    _box((0.055, 0.055, 0.64), (0.0, -0.34, 0.32))
    _box((0.05, 0.14, 0.05), (0.0, -0.27, 0.64))
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=16, radius1=0.044, radius2=0.044, depth=0.42,
        matrix=Matrix.Translation(Vector((0.0, -0.21, 0.65))) @ Matrix.Rotation(math.radians(90.0), 4, "Y"),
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
    # Angled footplates at X = -0.52 (cleanly tilted for feet at Z=0.22..0.46)
    _box((0.04, 0.42, 0.30), (-0.54, 0.0, 0.28), rot_y_deg=-26.0)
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
