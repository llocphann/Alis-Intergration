#!/usr/bin/env python3
"""Deep Blender verification of the internal 30-bone human skeleton, joint continuity & all exercise poses.

Runs 100% headless & silent via Blender (`--background --factory-startup`):
1. Validates BOTH Male (`1.78m`) and Female (`1.68m`) 30-bone internal anatomical skeletons (`human_skeleton_3d.py`)
2. Exercises ALL movement archetypes across full 24-frame rep pacing on BOTH genders:
   - Continuous mesh deformation, zero NaN/exploded/detached vertices, biomechanical ROM
   - Global biomechanical gates: grip polarity, ankle sagittal bounds [-10, +120 deg], wrist bend <= 85 deg,
     planted hand/foot sliding <= 1.8cm, cyclic t=0 vs t=1 seam <= 6mm, max single-frame step <= 18cm,
     non-zero projected motionArrow length
3. Exhaustive BVH equipment clearance & contact-gap audit across ALL archetypes x BOTH genders:
   - Soft-pad realistic indentation <= 6.0mm on upholstered benches/seats/backrests/rollers/balls/mats/saddles
   - Strict 0mm clearance on rigid columns/towers/frames/weight-plates/non-handle hand collisions
   - Maximum contact gap <= 15mm (<= 5mm DB cup, <= 8mm incline prone chest) on all supporting contacts
4. Pixel-level beauty-vs-mask alignment audit across ALL rendered Male + Female atlases.
"""
from __future__ import annotations

import argparse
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

argv_tail = sys.argv[sys.argv.index("--") + 1 :]
root = Path(argv_tail[0])
bundle_path = argv_tail[1]
skip_rendered_mask = "--skip-rendered-mask" in argv_tail
only_archs_arg = ""
for a in argv_tail:
    if a.startswith("--only="):
        only_archs_arg = a.split("=", 1)[1].strip()
only_archs = {x.strip() for x in only_archs_arg.split(",") if x.strip()} if only_archs_arg else None

rig_cache = Path("/tmp/alis_demo3d_rig_cache")
sys.path.insert(0, str(root / "scripts/blender"))

import exercise_poses_3d as poses
import human_skeleton_3d as sk
import render_exercise_demo3d as red

assert len(red.EXERCISE_SPECS) >= 159, f"Expected >= 159 archetypes, got {len(red.EXERCISE_SPECS)}"

# Planted contact anchors verified across full 24-frame cycles (max slide <= 0.018m)
PLANTED_HAND_SPECS = {
    "pushup": ("L", "R"),
    "pike_pushup": ("L", "R"),
    "deficit_parallettes_pushup": ("L", "R"),
    "incline_pushup": ("L", "R"),
    "decline_pushup": ("L", "R"),
    "close_grip_parallettes_pushup": ("L", "R"),
    "handstand_pushup": ("L", "R"),
    "plank_hold": ("L", "R"),
    "burpee_climber": ("L", "R"),
    "glute_kickback": ("L", "R"),
    "stretch_floor_spine": ("L", "R"),
    "foam_roll_smr": ("L", "R"),
    "standing_calf_wall_stretch": ("L", "R"),
    "bench_dip": ("L", "R"),
    "inverted_row": ("L", "R"),
    "supinated_inverted_row": ("L", "R"),
    "pullup_lat": ("L", "R"),
    "chinup_supinated": ("L", "R"),
    "dead_hang": ("L", "R"),
    "leg_raise_dragon": ("L", "R"),
    "dip": ("L", "R"),
    "l_sit": ("L", "R"),
    "one_arm_dumbbell_row": ("R",),
}
PLANTED_ELBOW_SPECS = {
    "side_plank": ("R",),
}
PLANTED_FOOT_SPECS = {
    "squat": ("L", "R"),
    "barbell_squat": ("L", "R"),
    "front_squat": ("L", "R"),
    "goblet_squat": ("L", "R"),
    "overhead_squat": ("L", "R"),
    "deadlift": ("L", "R"),
    "sumo_deadlift": ("L", "R"),
    "trap_bar_deadlift": ("L", "R"),
    "hinge_rdl": ("L", "R"),
    "dumbbell_rdl": ("L", "R"),
    "good_morning": ("L", "R"),
    "kettlebell_swing": ("L", "R"),
    "split_squat": ("L", "R"),
    "bulgarian_split_squat": ("L", "R"),
    "inverted_row": ("L", "R"),
    "supinated_inverted_row": ("L", "R"),
    "pushup": ("L", "R"),
    "pike_pushup": ("L", "R"),
    "deficit_parallettes_pushup": ("L", "R"),
    "incline_pushup": ("L", "R"),
    "decline_pushup": ("L", "R"),
    "close_grip_parallettes_pushup": ("L", "R"),
    "glute_bridge": ("L", "R"),
    "single_leg_glute_bridge": ("L",),
    "hip_thrust": ("L", "R"),
    "standing_calf_wall_stretch": ("L", "R"),
    "cossack_squat": ("L", "R"),
    "foam_roll_back_quad": ("L", "R"),
    "bench_dip": ("L", "R"),
    "one_arm_dumbbell_row": ("L",),
}

# Soft-pad support contact gap gates: arch -> list of (eq_name_substr, body_vgroups_tuple, max_gap_m)
# Each check evaluates min Euclidean surface distance between specified body region and supporting prop mesh!
CONTACT_GAP_SPECS = {
    "bench_press": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "close_grip_bench_press": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "dumbbell_bench_press": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "chest_fly": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "skull_crusher": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "dragon_flag": [("Equip_FlatBench", ("chest", "spine_upper"), 0.015)],
    "dumbbell_pullover": [
        ("Equip_FlatBench", ("chest", "spine_upper"), 0.015),
        ("Equip_Dumbbell", ("hand.L", "fingers.L", "thumb.L"), 0.012),
    ],
    "overhead_tricep_extension": [
        ("Equip_Dumbbell", ("hand.L", "fingers.L", "thumb.L"), 0.005),
    ],
    "incline_barbell_press": [
        ("Equip_InclineBench", ("chest", "spine_upper"), 0.015),
        ("Equip_InclineBench", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "incline_press": [
        ("Equip_InclineBench", ("chest", "spine_upper"), 0.015),
        ("Equip_InclineBench", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "incline_dumbbell_curl": [
        ("Equip_InclineBench", ("chest", "spine_upper"), 0.015),
        ("Equip_InclineBench", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "chest_supported_row": [
        ("Equip_InclineBench", ("chest", "spine_upper"), 0.008),
        ("Equip_InclineBench", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "preacher_curl": [
        ("Equip_PreacherBench", ("upper_arm.L", "upper_arm.R", "upper_arm_twist.L", "upper_arm_twist.R"), 0.015),
        ("Equip_PreacherBench", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "decline_bench_press": [
        ("Equip_DeclineBench", ("chest", "spine_upper"), 0.015),
        ("Equip_DeclineBench", ("shin.L", "foot.L"), 0.015),
    ],
    "decline_dumbbell_press": [
        ("Equip_DeclineBench", ("chest", "spine_upper"), 0.015),
        ("Equip_DeclineBench", ("shin.L", "foot.L"), 0.015),
    ],
    "reverse_pec_deck": [
        ("Equip_PecDeck", ("chest", "spine_upper"), 0.015),
        ("Equip_PecDeck", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "pec_deck_fly": [
        ("Equip_PecDeck", ("chest", "spine_upper"), 0.015),
        ("Equip_PecDeck", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "stationary_bike": [
        ("Equip_Bike", ("pelvis", "thigh.L", "thigh.R"), 0.015),
    ],
    "seated_cable_row": [
        ("Equip_LowRow", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_LowRow", ("foot.L", "toes.L"), 0.015),
    ],
    "hip_abduction_adduction": [
        ("Equip_HipAbduct", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_HipAbduct", ("chest", "spine_upper"), 0.015),
    ],
    "hip_adduction": [
        ("Equip_HipAbduct", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_HipAbduct", ("chest", "spine_upper"), 0.015),
    ],
    "lat_pulldown": [("Equip_LatPulldown", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "seated_dumbbell_press": [("Equip_UprightBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "arnold_press": [("Equip_UprightBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "neck_resistance": [("Equip_FlatBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "seated_calf_raise": [("Equip_FlatBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "wrist_curl": [("Equip_FlatBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "reverse_wrist_curl": [("Equip_FlatBench", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "seated_leg_curl": [
        ("Equip_SeatedCurl", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_SeatedCurl_Lever", ("shin.L", "foot.L"), 0.015),
    ],
    "leg_extension": [
        ("Equip_LegExt", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_LegExt_Lever", ("shin.L", "foot.L"), 0.015),
    ],
    "lying_leg_curl": [
        ("Equip_LyingCurl", ("pelvis", "chest", "thigh.L"), 0.015),
        ("Equip_LyingCurl_Lever", ("shin.L", "foot.L"), 0.015),
    ],
    "leg_press": [
        ("Equip_LegPress", ("pelvis", "chest", "spine_upper"), 0.015),
        ("Equip_LegPress_Sled", ("foot.L", "toes.L"), 0.015),
    ],
    "front_squat": [("Equip_Barbell", ("chest", "clavicle.L", "upper_arm.L", "neck"), 0.015)],
    "barbell_squat": [("Equip_Barbell", ("chest", "spine_upper", "clavicle.L", "neck"), 0.015)],
    "good_morning": [("Equip_Barbell", ("chest", "spine_upper", "clavicle.L", "neck"), 0.015)],
    "hip_thrust": [
        ("Equip_FlatBench", ("chest", "spine_upper"), 0.015),
        ("Equip_Barbell", ("pelvis", "thigh.L", "spine_lower"), 0.015),
    ],
    "glute_bridge": [("Equip_GymMat", ("foot.L", "toes.L"), 0.015)],
    "single_leg_glute_bridge": [("Equip_GymMat", ("foot.L", "toes.L"), 0.015)],
    "one_arm_dumbbell_row": [("Equip_FlatBench", ("hand.R", "fingers.R"), 0.015)],
    "bench_dip": [("Equip_FlatBench", ("hand.L", "fingers.L"), 0.015)],
    "foam_roll_smr": [
        ("Equip_FoamRoller", ("thigh.L", "pelvis"), 0.015),
        ("Equip_GymMat", ("hand.L", "fingers.L"), 0.015),
    ],
    "foam_roll_back_quad": [
        ("Equip_FoamRoller", ("chest", "spine_upper"), 0.015),
        ("Equip_GymMat", ("foot.L", "toes.L"), 0.015),
    ],
    "foam_roll_prone_quad": [
        ("Equip_FoamRoller", ("thigh.L",), 0.015),
    ],
    "foam_roll_side_itb": [
        ("Equip_FoamRoller", ("thigh.R",), 0.015),
    ],
    "ball_leg_curl": [("Equip_ExerciseBall", ("foot.L", "shin.L"), 0.015)],
    "bulgarian_split_squat": [("Equip_FlatBench", ("foot.R", "toes.R"), 0.015)],
    "standing_calf_wall_stretch": [("Equip_WallPanel", ("hand.L", "fingers.L"), 0.015)],
    "band_leg_curl": [("Equip_AnkleBand", ("foot.L", "shin.L"), 0.015)],
    "russian_twist": [("Equip_GymMat", ("pelvis", "thigh.L", "thigh.R"), 0.015)],
    "ab_wheel": [("Equip_GymMat", ("shin.L", "thigh.L"), 0.015)],
    "mobility_stretch": [("Equip_GymMat", ("shin.R", "thigh.R"), 0.015)],
    "back_extension": [
        ("Equip_HyperBench", ("thigh.L", "pelvis"), 0.015),
        ("Equip_HyperBench", ("shin.L", "foot.L"), 0.015),
    ],
    "incline_pushup": [("Equip_FlatBench", ("hand.L", "fingers.L"), 0.015)],
    "decline_pushup": [("Equip_FlatBench", ("foot.L", "toes.L"), 0.015)],
    "tibialis_raise": [("Equip_WallPanel", ("chest", "spine_upper", "pelvis"), 0.015)],
    "rowing_ergometer": [
        ("Equip_RowErg_Seat", ("pelvis", "thigh.L", "thigh.R"), 0.015),
        ("Equip_RowErg", ("foot.L", "toes.L"), 0.015),
    ],
}

SOFT_PAD_MAX_PEN_M = 0.0060  # Up to 6.0mm realistic upholstered skin/foam compression

# Strict minimum elbow extension (lockout / bottom stretch / straight-arm) gates across all 24 frames
ELBOW_LOCKOUT_MAX_DEG = {
    # Presses & pushups (top lockout)
    "bench_press": 22.0,
    "close_grip_bench_press": 22.0,
    "dumbbell_bench_press": 22.0,
    "incline_barbell_press": 22.0,
    "incline_press": 22.0,
    "decline_bench_press": 22.0,
    "decline_dumbbell_press": 22.0,
    "floor_press": 22.0,
    "dumbbell_floor_press": 22.0,
    "cable_chest_press": 22.0,
    "landmine_press": 22.0,
    "med_ball_chest_pass": 22.0,
    "overhead_press": 22.0,
    "dumbbell_shoulder_press": 22.0,
    "seated_dumbbell_press": 22.0,
    "arnold_press": 22.0,
    "tricep_pushdown": 22.0,
    "reverse_grip_pushdown": 26.0,
    "bench_dip": 22.0,
    "dip": 28.0,
    "pushup": 25.0,
    "incline_pushup": 25.0,
    "pike_pushup": 28.0,
    "deficit_parallettes_pushup": 26.0,
    "close_grip_parallettes_pushup": 22.0,
    # Hangs, rows & curls (bottom stretch / lockout)
    "dead_hang": 25.0,
    "pullup_lat": 26.0,
    "chinup_supinated": 25.0,
    "lat_pulldown": 22.0,
    "rowing_ergometer": 24.0,
    "seated_cable_row": 22.0,
    "one_arm_dumbbell_row": 22.0,
    "row_bent": 22.0,
    "dumbbell_row_bent": 22.0,
    "chest_supported_row": 24.0,
    "face_pull": 24.0,
    "upright_row": 24.0,
    "reverse_curl": 22.0,
    "cable_bicep_curl": 22.0,
    "incline_dumbbell_curl": 22.0,
    "barbell_curl": 24.0,
    "bicep_curl": 26.0,
    "hammer_curl": 26.0,
    "olympic_clean": 22.0,
    # Straight-arm / athletic soft-elbow holds & sweeps
    "light_walk": 26.0,
    "bird_dog": 26.0,
    "dead_bug_bird_dog": 26.0,
    "dumbbell_dead_bug": 26.0,
    "hollow_body_hold": 26.0,
    "prone_superman": 26.0,
    "glute_kickback": 26.0,
    "band_pull_apart": 26.0,
    "supinated_band_pull_apart": 26.0,
    "front_raise": 26.0,
    "lateral_raise": 28.0,
    "cable_lateral_raise": 28.0,
    "med_ball_slam": 26.0,
    "farmers_walk": 26.0,
    "suitcase_carry": 26.0,
    "dumbbell_shrug": 26.0,
    "pec_deck_fly": 38.0,
    "reverse_pec_deck": 36.0,
    "cable_crossover": 36.0,
    "low_cable_crossover": 36.0,
    "rear_delt_fly": 36.0,
    "renegade_row": 26.0,
    "walking_lunge": 26.0,
    "reverse_lunge": 26.0,
    "bulgarian_split_squat": 26.0,
    "single_leg_calf_raise": 26.0,
    "single_leg_rdl": 26.0,
    "step_up": 26.0,
    "pistol_squat": 26.0,
}

def _is_soft_pad_contact_allowed(arch: str, eq_name: str, g: str, ep_local: Vector, ep_world: Vector) -> bool:
    # Return True ONLY when body group `g` is making expected contact with a soft pad/support surface.
    # Rigid towers, weight stacks, bench steel legs, and non-contact limbs stay strictly 0mm!
    if eq_name.startswith("Equip_GymMat"):
        return ep_world.z <= 0.025
    if eq_name.startswith("Equip_FlatBench"):
        return ep_world.z >= 0.365 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "neck", "head",
            "clavicle.L", "clavicle.R",
            "thigh.L", "thigh.R", "shin.L", "shin.R", "foot.L", "foot.R", "toes.L", "toes.R",
            "upper_arm.L", "upper_arm.R", "forearm.L", "forearm.R",
            "hand.L", "hand.R", "fingers.L", "fingers.R", "thumb.L", "thumb.R",
        )
    if eq_name.startswith("Equip_InclineBench"):
        return ep_world.z >= 0.365 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "neck", "head",
            "thigh.L", "thigh.R", "clavicle.L", "clavicle.R", "upper_arm.L", "upper_arm.R",
        )
    if eq_name.startswith("Equip_DeclineBench"):
        return ep_world.z >= 0.22 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "neck", "head",
            "clavicle.L", "clavicle.R",
            "thigh.L", "thigh.R", "shin.L", "shin.R", "foot.L", "foot.R",
        )
    if eq_name.startswith("Equip_UprightBench"):
        return ep_world.z >= 0.365 and ep_world.y < 0.25 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "neck", "head",
            "clavicle.L", "clavicle.R", "thigh.L", "thigh.R",
        )
    if eq_name.startswith("Equip_FoamRoller"):
        return g in ("thigh.L", "thigh.R", "shin.L", "shin.R", "pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R")
    if eq_name.startswith("Equip_ExerciseBall"):
        return g in ("foot.L", "foot.R", "shin.L", "shin.R", "toes.L", "toes.R", "pelvis", "spine_lower", "spine_upper", "chest")
    if eq_name.startswith("Equip_HyperBench"):
        return ep_world.z >= 0.12 and g in ("thigh.L", "thigh.R", "pelvis", "spine_lower", "shin.L", "shin.R", "foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name.startswith("Equip_PreacherBench"):
        return ep_world.z >= 0.36 and g in ("pelvis", "thigh.L", "thigh.R", "upper_arm.L", "upper_arm.R", "upper_arm_twist.L", "upper_arm_twist.R", "forearm.L", "forearm.R", "chest")
    if eq_name == "Equip_Bike":
        # Saddle (Y > 0.16, Z > 0.70) or handlebar grips (Y < -0.36, Z > 0.90)
        if ep_world.y > 0.16 and ep_world.z > 0.70:
            return g in ("pelvis", "thigh.L", "thigh.R")
        if ep_world.y < -0.36 and ep_world.z > 0.90:
            return g.startswith(("hand.", "fingers.", "thumb."))
        return False
    if eq_name == "Equip_Bike_Cranks":
        return g in ("foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name == "Equip_PecDeck":
        # Seat/backrest pads ONLY (Y < 0.27, Z > 0.37) — NEVER hands or rear tower (Y >= 0.27)!
        return ep_world.y < 0.27 and ep_world.z > 0.37 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R", "thigh.L", "thigh.R", "neck", "head",
        )
    if eq_name == "Equip_LowRow":
        if ep_world.x > -0.06 and ep_world.z > 0.36:
            return g in ("pelvis", "thigh.L", "thigh.R")
        if -0.66 <= ep_world.x <= -0.48 and ep_world.z < 0.50:
            return g in ("foot.L", "foot.R", "toes.L", "toes.R")
        return False
    if eq_name == "Equip_LatPulldown":
        if ep_world.y > -0.25 and 0.36 < ep_world.z < 0.50:
            return g in ("pelvis", "thigh.L", "thigh.R")
        if ep_world.y > -0.32 and ep_world.z > 0.62:
            return g in ("thigh.L", "thigh.R")
        return False
    if eq_name == "Equip_HipAbduct":
        return ep_world.y < 0.42 and ep_world.z > 0.37 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R", "thigh.L", "thigh.R", "neck", "head",
        )
    if eq_name == "Equip_HipAbduct_Pads":
        return g in ("thigh.L", "thigh.R", "shin.L", "shin.R", "foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name in ("Equip_LegExt", "Equip_SeatedCurl"):
        if abs(ep_world.x) < 0.24 and ep_world.z > 0.42:
            return g in ("pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R", "thigh.L", "thigh.R", "neck", "head")
        if ep_world.z > 0.72 and ep_world.y < -0.10:
            return g in ("thigh.L", "thigh.R")
        return False
    if eq_name in ("Equip_LegExt_Lever", "Equip_SeatedCurl_Lever", "Equip_LyingCurl_Lever"):
        return g in ("shin.L", "shin.R", "foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name == "Equip_LyingCurl":
        return abs(ep_world.x) < 0.21 and ep_world.z > 0.39 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R", "thigh.L", "thigh.R",
        )
    if eq_name == "Equip_LegPress":
        return abs(ep_world.x) < 0.22 and ep_world.y > -0.04 and ep_world.z > 0.24 and g in (
            "pelvis", "spine_lower", "spine_upper", "chest", "clavicle.L", "clavicle.R", "neck", "head", "thigh.L", "thigh.R",
        )
    if eq_name == "Equip_LegPress_Sled":
        return abs(ep_world.x) < 0.35 and g in ("foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name.startswith("Equip_CalfBlock"):
        return ep_world.z > 0.03 and g in ("foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name.startswith("Equip_PlyoBox"):
        return ep_world.z > 0.38 and g in ("foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name.startswith("Equip_WallPanel"):
        return g.startswith(("hand.", "fingers.", "thumb.")) or g in ("pelvis", "spine_upper", "chest")
    if eq_name.startswith("Equip_AnkleBand"):
        return g in ("shin.L", "shin.R", "foot.L", "foot.R")
    if eq_name == "Equip_RowErg":
        return ep_world.y < -0.35 and g in ("foot.L", "foot.R", "toes.L", "toes.R")
    if eq_name == "Equip_RowErg_Seat":
        return ep_world.z > 0.32 and g in ("pelvis", "thigh.L", "thigh.R")
    if eq_name.startswith("Equip_Barbell") and arch in ("barbell_squat", "good_morning", "front_squat", "hip_thrust", "olympic_clean"):
        return abs(ep_local.x) < 0.45 and g in (
            "chest", "spine_upper", "spine_lower", "clavicle.L", "clavicle.R", "neck", "upper_arm.L", "upper_arm.R",
            "pelvis", "thigh.L", "thigh.R",
        )
    if eq_name.startswith("Equip_Dumbbell") and arch in ("overhead_tricep_extension", "dumbbell_pullover"):
        # Only palm cupping right under top inner flange (0.052 <= y_local <= 0.068), NEVER central shaft or plates!
        return 0.052 <= ep_local.y <= 0.068 and g.startswith(("hand.", "fingers.", "thumb."))
    return False

overall_report = {}
all_bvh_failures = []
all_biomech_failures = []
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
    body_mask.hide_viewport = True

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

    # Pre-index vertex indices by dominant vertex group for fast contact-gap measurements
    vgroups = {vg.index: vg.name for vg in body.vertex_groups}
    group_vert_indices = {}
    for v in body.data.vertices:
        if v.groups:
            best_g = max(v.groups, key=lambda g: g.weight)
            if best_g.weight >= 0.35:
                group_vert_indices.setdefault(vgroups.get(best_g.group, "?"), []).append(v.index)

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

    def knee_bend_deg(side="L"):
        hp = poser.bone_world_pt(f"thigh.{side}", 0.0)
        kn = poser.bone_world_pt(f"shin.{side}", 0.0)
        ak = poser.bone_world_pt(f"foot.{side}", 0.0)
        v1 = (kn - hp).normalized()
        v2 = (ak - kn).normalized()
        return math.degrees(math.acos(max(-1.0, min(1.0, v1.dot(v2)))))

    def ankle_sagittal_deg(side="L"):
        sb = poser.bone_world_basis(f"shin.{side}")
        fb = poser.bone_world_basis(f"foot.{side}")
        ft_d = fb.col[1].normalized()
        return math.degrees(math.atan2(ft_d.dot(-sb.col[2].normalized()), ft_d.dot(sb.col[1].normalized())))

    def wrist_bend_deg(side="L"):
        fb = poser.bone_world_basis(f"forearm.{side}")
        hb = poser.bone_world_basis(f"hand.{side}")
        return math.degrees(math.acos(max(-1.0, min(1.0, fb.col[1].normalized().dot(hb.col[1].normalized())))))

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
    target_specs = {k: v for k, v in red.EXERCISE_SPECS.items() if only_archs is None or k in only_archs}
    for arch, spec in target_specs.items():
        prop_kind = spec.get("prop", "")
        bar_z = 2.18 if prop_kind == "pullup_station" else (1.14 if prop_kind == "inverted_row" else 1.20)
        prop_ctx = {"bar_z": bar_z}
        is_cyclic = arch in getattr(red, "CYCLIC_ARCHETYPES", {"cardio_run_cycle"})
        sample_ts = (0.0, 0.25, 0.35, 0.5, 0.60, 0.75) if arch == "olympic_snatch" else ((0.0, 0.25, 0.5, 0.75) if is_cyclic else (0.0, 0.45, 0.5, 1.0))
        worst_ext = 1.0
        snapshots = {}
        for t in sample_ts:
            poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, t)
            ext, span, zmin, zmax = eval_mesh_continuity()
            worst_ext = max(worst_ext, ext)
            assert span < 2.60, f"{gender}/{arch} t={t}: exploded mesh span {span:.2f}m"
            assert ext < 9.5, f"{gender}/{arch} t={t}: torn joint edge stretch {ext:.2f}x"
            hb_l = poser.bone_world_basis("hand.L")
            hb_r = poser.bone_world_basis("hand.R")
            # Global anatomical ankle [-10, +120 deg] and wrist bend <= 85 deg checks
            for sd in ("L", "R"):
                ank_a = ankle_sagittal_deg(sd)
                if not (-10.0 <= ank_a <= 120.0):
                    all_biomech_failures.append(f"{gender}/{arch} t={t} ankle.{sd} out of bounds [-10,120]: {ank_a:.1f}deg")
                wr_a = wrist_bend_deg(sd)
                if wr_a > 85.0:
                    all_biomech_failures.append(f"{gender}/{arch} t={t} wrist.{sd} hyper-bent > 85deg: {wr_a:.1f}deg")
            snapshots[t] = {
                "pelvis": poser.bone_world_pt("pelvis", 0.3),
                "chest": poser.bone_world_pt("chest", 0.5),
                "head": poser.bone_world_pt("head", 0.5),
                "sh_l": poser.bone_world_pt("upper_arm.L", 0.0),
                "sh_r": poser.bone_world_pt("upper_arm.R", 0.0),
                "hand_l": poser.hand_grip_transform("L", 0.02)[0],
                "hand_r": poser.hand_grip_transform("R", 0.02)[0],
                "db_axis_l": poser.hand_grip_transform("L", 0.026)[1].col[1].normalized(),
                "db_axis_r": poser.hand_grip_transform("R", 0.026)[1].col[1].normalized(),
                "wrist_l": poser.bone_world_pt("hand.L", 0.0),
                "wrist_r": poser.bone_world_pt("hand.R", 0.0),
                "palm_l": -hb_l.col[0].normalized(),
                "palm_r": hb_r.col[0].normalized(),
                "fingers_dir_l": poser.bone_world_pt("fingers.L", 1.0) - poser.bone_world_pt("hand.L", 0.0),
                "fingers_dir_r": poser.bone_world_pt("fingers.R", 1.0) - poser.bone_world_pt("hand.R", 0.0),
                "knee_l": poser.bone_world_pt("shin.L", 0.0),
                "knee_r": poser.bone_world_pt("shin.R", 0.0),
                "ankle_l": poser.bone_world_pt("foot.L", 0.0),
                "ankle_r": poser.bone_world_pt("foot.R", 0.0),
                "toes_l": poser.bone_world_pt("toes.L", 0.5),
                "toes_r": poser.bone_world_pt("toes.R", 0.5),
                "elbow_deg": elbow_bend_deg("L"),
                "elbow_deg_r": elbow_bend_deg("R"),
                "knee_deg_l": knee_bend_deg("L"),
                "knee_deg_r": knee_bend_deg("R"),
                "elbow_l": poser.bone_world_pt("forearm.L", 0.0),
                "elbow_r": poser.bone_world_pt("forearm.R", 0.0),
                "zmin": zmin,
                "zmax": zmax,
            }
            if arch == "dead_hang" and t == 0.0:
                rib_w = torso_half_width_overhead()
                if rib_w >= 0.245:
                    all_biomech_failures.append(f"{gender}/{arch}: ballooned ribcage half-width: {rib_w:.3f}m")

        # 2a. Full 24-frame temporal continuity, planted slide <= 1.8cm, cyclic seam <= 6mm & motionArrow check
        # Temporarily disable CorrectiveSmooth viewport mod for bone-only kinematics (exact match to render_exercise_demo3d.py)
        cs_mods = [m for m in body.modifiers if m.type == "CORRECTIVE_SMOOTH"]
        for cm in cs_mods:
            cm.show_viewport = False
        step_bones = ("pelvis", "chest", "head", "hand.L", "hand.R", "foot.L", "foot.R", "forearm.L", "forearm.R", "shin.L", "shin.R")
        ang_bones = ("upper_arm.L", "upper_arm.R", "forearm.L", "forearm.R", "hand.L", "hand.R", "thigh.L", "thigh.R", "shin.L", "shin.R", "foot.L", "foot.R")
        prev_pts = None
        prev_quats = None
        max_step_m = 0.0
        max_step_info = ""
        max_ang_step_deg = 0.0
        max_ang_step_info = ""
        min_elbow_l = 180.0
        min_elbow_r = 180.0
        hand_pts_track = {"L": [], "R": []}
        elbow_pts_track = {"L": [], "R": []}
        foot_pts_track = {"L": [], "R": []}
        for fi in range(25):
            f_idx = fi % 24
            t_f = red.rep_t_for(arch, f_idx, 24)
            poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, t_f, cycle_t=f_idx / 24.0)
            poser.sync_deps()
            cur_pts = {b: poser.bone_world_pt(b, 0.5).copy() for b in step_bones}
            cur_quats = {}
            for ab in ang_bones:
                pb_a = arm_obj.pose.bones.get(ab)
                if pb_a is not None:
                    cur_quats[ab] = (arm_obj.matrix_world @ pb_a.matrix).to_quaternion().normalized()
            if fi < 24:
                min_elbow_l = min(min_elbow_l, elbow_bend_deg("L"))
                min_elbow_r = min(min_elbow_r, elbow_bend_deg("R"))
                for sd in ("L", "R"):
                    hand_pts_track[sd].append(poser.bone_world_pt(f"hand.{sd}", 0.5).copy())
                    elbow_pts_track[sd].append(poser.bone_world_pt(f"forearm.{sd}", 0.0).copy())
                    foot_pts_track[sd].append(poser.bone_world_pt(f"foot.{sd}", 0.5).copy())
                for sd in ("L", "R"):
                    ank_a = ankle_sagittal_deg(sd)
                    if not (-10.0 <= ank_a <= 120.0):
                        all_biomech_failures.append(f"{gender}/{arch} f{fi} ankle.{sd} out of bounds: {ank_a:.1f}deg")
                    wr_a = wrist_bend_deg(sd)
                    if wr_a > 85.0:
                        all_biomech_failures.append(f"{gender}/{arch} f{fi} wrist.{sd} hyper-bent: {wr_a:.1f}deg")
            if prev_pts is not None:
                for b in step_bones:
                    d_step = (cur_pts[b] - prev_pts[b]).length
                    if d_step > max_step_m:
                        max_step_m = d_step
                        max_step_info = f"{b} f{fi-1}->f{f_idx}"
            if prev_quats is not None:
                for ab, q_cur in cur_quats.items():
                    q_prev = prev_quats.get(ab)
                    if q_prev is not None:
                        q_adj = -q_cur if q_prev.dot(q_cur) < 0.0 else q_cur
                        ang_d = math.degrees(q_prev.rotation_difference(q_adj).angle)
                        if ang_d > max_ang_step_deg:
                            max_ang_step_deg = ang_d
                            max_ang_step_info = f"{ab} f{fi-1}->f{f_idx}"
            prev_pts = cur_pts
            prev_quats = cur_quats
        if max_step_m > 0.180:
            all_biomech_failures.append(f"{gender}/{arch}: single-frame step > 18cm ({max_step_m*100:.1f}cm on {max_step_info})")
        if max_ang_step_deg > 38.0:
            all_biomech_failures.append(f"{gender}/{arch}: single-frame angular snap > 38deg ({max_ang_step_deg:.1f}deg on {max_ang_step_info})")
        if arch in ELBOW_LOCKOUT_MAX_DEG:
            el_lim = ELBOW_LOCKOUT_MAX_DEG[arch]
            if min_elbow_l > el_lim:
                all_biomech_failures.append(f"{gender}/{arch}: elbow.L min bend {min_elbow_l:.1f}deg > {el_lim:.1f}deg lockout/straight-arm gate")

        if is_cyclic:
            poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, 0.0, cycle_t=0.0)
            poser.sync_deps()
            pts_c0 = {b: poser.bone_world_pt(b, 0.5).copy() for b in step_bones}
            poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, 1.0, cycle_t=1.0)
            poser.sync_deps()
            pts_c1 = {b: poser.bone_world_pt(b, 0.5).copy() for b in step_bones}
            seam_err = max((pts_c1[b] - pts_c0[b]).length for b in step_bones)
            if seam_err > 0.006:
                all_biomech_failures.append(f"{gender}/{arch}: cyclic t=0 vs t=1 seam > 6mm ({seam_err*1000:.1f}mm)")

        for sd in PLANTED_HAND_SPECS.get(arch, ()):
            p0 = hand_pts_track[sd][0]
            slide = max((p - p0).length for p in hand_pts_track[sd])
            if slide > 0.018:
                all_biomech_failures.append(f"{gender}/{arch}: planted hand.{sd} slid {slide*100:.2f}cm (> 1.8cm)")
        for sd in PLANTED_ELBOW_SPECS.get(arch, ()):
            p0 = elbow_pts_track[sd][0]
            slide = max((p - p0).length for p in elbow_pts_track[sd])
            if slide > 0.018:
                all_biomech_failures.append(f"{gender}/{arch}: planted elbow.{sd} slid {slide*100:.2f}cm (> 1.8cm)")
        for sd in PLANTED_FOOT_SPECS.get(arch, ()):
            p0 = foot_pts_track[sd][0]
            slide = max((p - p0).length for p in foot_pts_track[sd])
            if slide > 0.018:
                all_biomech_failures.append(f"{gender}/{arch}: planted foot.{sd} slid {slide*100:.2f}cm (> 1.8cm)")

        # Motion arrow non-zero displacement check (preserving .L/.R side!)
        mj_spec = str(spec.get("motionArrowJoint", "hand.L"))
        poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, 0.0, cycle_t=0.0)
        poser.sync_deps()
        mj_p0 = red._motion_joint_world_pt(arm_obj, mj_spec).copy()
        peak_t_arr = red._peak_t_for_archetype(arch)
        poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, peak_t_arr, cycle_t=peak_t_arr)
        poser.sync_deps()
        mj_p1 = red._motion_joint_world_pt(arm_obj, mj_spec).copy()
        arrow_world_len = (mj_p1 - mj_p0).length
        min_arrow_m = 0.010 if arch == "plank_hold" else 0.040
        if arrow_world_len < min_arrow_m:
            all_biomech_failures.append(
                f"{gender}/{arch}: motionArrowJoint '{mj_spec}' near-zero travel {arrow_world_len:.4f}m (< {min_arrow_m:.3f}m)"
            )
        for cm in cs_mods:
            cm.show_viewport = True

        t0 = sample_ts[0]
        t_mid = 0.25 if is_cyclic else sample_ts[2]
        t1 = 0.5 if is_cyclic else sample_ts[-1]
        s0, sm, s1 = snapshots[t0], snapshots[t_mid], snapshots[t1]
        rom_keys = ("pelvis", "chest", "head", "sh_l", "hand_l", "knee_l", "ankle_l", "toes_l", "hand_r", "knee_r", "ankle_r", "toes_r")
        max_joint_rom = max(
            max((s1[k] - s0[k]).length, (sm[k] - s0[k]).length) for k in rom_keys
        )
        min_rom = 0.015 if arch == "plank_hold" else 0.045
        if max_joint_rom < min_rom:
            all_biomech_failures.append(f"{gender}/{arch}: insufficient ROM ({max_joint_rom:.3f}m < {min_rom:.3f}m)")

        # Grip polarity & archetype-specific biomechanical assertions
        if arch == "handstand_pushup":
            for t_h, snap_h in snapshots.items():
                fd_l = snap_h["fingers_dir_l"].normalized()
                if fd_l.y > -0.50 or snap_h["palm_l"].z > -0.70:
                    all_biomech_failures.append(f"{gender}/handstand_pushup t={t_h}: grip/fingers inverted fd={fd_l} palm={snap_h['palm_l']}")
        elif arch == "chest_supported_row":
            for t_c, snap_c in snapshots.items():
                if snap_c["db_axis_l"].y > -0.60:
                    all_biomech_failures.append(f"{gender}/chest_supported_row t={t_c}: 180deg inverted grip db_axis={snap_c['db_axis_l']}")
            if s0["elbow_deg"] > 28.0:
                all_biomech_failures.append(f"{gender}/chest_supported_row bottom hang bent: {s0['elbow_deg']:.1f}deg")
        elif arch == "stretch_prone_quad":
            for t_q, snap_q in snapshots.items():
                d_ha = (snap_q["hand_r"] - snap_q["ankle_r"]).length
                if d_ha > 0.145:
                    all_biomech_failures.append(f"{gender}/stretch_prone_quad t={t_q}: hand.R detached from ankle.R ({d_ha*100:.1f}cm)")
        elif arch == "chinup_supinated":
            if s0["palm_l"].y < 0.45:
                all_biomech_failures.append(f"{gender}/chinup_supinated palms not facing athlete (+Y): {s0['palm_l']}")
        elif arch == "reverse_curl":
            if s0["palm_l"].y < 0.45:
                all_biomech_failures.append(f"{gender}/reverse_curl grip not pronated overhand: {s0['palm_l']}")
        elif arch == "reverse_grip_pushdown":
            if s0["palm_l"].z < 0.35:
                all_biomech_failures.append(f"{gender}/reverse_grip_pushdown grip not supinated palms-up: {s0['palm_l']}")
        elif arch == "reverse_wrist_curl":
            if s0["palm_l"].z > -0.45:
                all_biomech_failures.append(f"{gender}/reverse_wrist_curl grip not pronated palms-down: {s0['palm_l']}")

        # Exercise-specific biomechanical & contact-pinning assertions (all checked & reported together)
        def _chk(cond, msg):
            if not cond:
                all_biomech_failures.append(msg)

        if arch in ("pullup_lat", "dead_hang", "leg_raise_dragon"):
            for t, snap in snapshots.items():
                _chk(abs(snap["hand_l"].z - 2.18) < 0.045 and abs(snap["hand_r"].z - 2.18) < 0.045,
                     f"{gender}/{arch} t={t}: hands drifted off pull-up bar: {snap['hand_l']} / {snap['hand_r']}")
                _chk(abs(snap["hand_l"].x - snap["hand_r"].x) > 0.45, f"{gender}/{arch} t={t}: collapsed grip")
            _chk(abs(s1["hand_l"].x - s0["hand_l"].x) < 0.03, f"{gender}/{arch}: hands slid along bar!")
            if arch == "pullup_lat":
                _chk(s1["head"].z > 2.16, f"{gender}/pullup_lat peak head/chin too low: {s1['head'].z:.3f}")
        elif arch in ("dip", "l_sit"):
            for t, snap in snapshots.items():
                _chk(abs(snap["hand_l"].z - 1.20) < 0.055 and abs(snap["hand_r"].z - 1.20) < 0.055,
                     f"{gender}/{arch} t={t}: hands off parallel bars")
            if arch == "dip":
                _chk((s0["sh_l"].z - s1["sh_l"].z) > 0.25 * hs, f"{gender}/dip insufficient descent")
            else:
                for t, snap in snapshots.items():
                    _chk(snap["elbow_deg"] < 26.0, f"{gender}/l_sit t={t}: elbows bent: {snap['elbow_deg']:.1f}")
                _chk((s1["toes_l"].z - s0["toes_l"].z) > 0.30, f"{gender}/l_sit insufficient leg lift")
        elif arch == "split_squat":
            for t, snap in snapshots.items():
                _chk(snap["toes_l"].z < 0.06 and snap["toes_r"].z < 0.06,
                     f"{gender}/split_squat t={t}: floating foot!")
        elif arch == "mobility_stretch":
            for t, snap in snapshots.items():
                _chk(snap["toes_l"].z < 0.07, f"{gender}/mobility_stretch t={t}: front foot floating")
                _chk(snap["knee_r"].z < 0.095, f"{gender}/mobility_stretch t={t}: back knee floating")
        elif arch == "bench_press":
            _chk(s0["hand_l"].z > 1.05 and s1["hand_l"].z < 0.78 and (s0["hand_l"].z - s1["hand_l"].z) > 0.36,
                 f"{gender}/bench_press ROM off: top={s0['hand_l'].z:.3f} bot={s1['hand_l'].z:.3f}")
            _chk(s0["elbow_deg"] < 28.0, f"{gender}/bench_press top lockout too bent: {s0['elbow_deg']:.1f}deg")
        elif arch == "chest_fly":
            _chk(abs(s1["hand_l"].x - s0["hand_l"].x) > 0.22, f"{gender}/chest_fly X travel off")
            _chk(abs(s1["hand_l"].x - s1["hand_r"].x) < 0.30,
                 f"{gender}/chest_fly peak hands too far apart: {abs(s1['hand_l'].x - s1['hand_r'].x):.3f}m")
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 42.0, f"{gender}/chest_fly t={t} elbow bent: {snap['elbow_deg']:.1f}deg")
        elif arch == "hip_thrust":
            _chk((s1["pelvis"].z - s0["pelvis"].z) > 0.16,
                 f"{gender}/hip_thrust insufficient bridge rise: {s1['pelvis'].z - s0['pelvis'].z:.3f}m")
            _chk(s1["chest"].z > 0.52, f"{gender}/hip_thrust upper back sinking")
            for t, snap in snapshots.items():
                bar_yz_dist = math.hypot(snap["hand_l"].y - snap["pelvis"].y, snap["hand_l"].z - snap["pelvis"].z)
                _chk(bar_yz_dist <= 0.25 * hs,
                     f"{gender}/hip_thrust t={t} bar drifted from hip crease toward knees ({bar_yz_dist:.3f}m)")
        elif arch == "incline_press":
            _chk(s0["pelvis"].z > 0.50, f"{gender}/incline_press pelvis clipping into seat: {s0['pelvis'].z:.3f}")
            _chk(s1["elbow_deg"] < 28.0, f"{gender}/incline_press top lockout too bent: {s1['elbow_deg']:.1f}deg")
        elif arch == "overhead_press":
            _chk(s0["hand_l"].y < -0.10 and s1["hand_l"].z > 1.80,
                 f"{gender}/overhead_press front-rack/lockout off: start={s0['hand_l']} peak={s1['hand_l']}")
            _chk(s1["elbow_deg"] < 26.0, f"{gender}/overhead_press top lockout too bent: {s1['elbow_deg']:.1f}deg")
        elif arch == "ab_wheel":
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 28.0, f"{gender}/ab_wheel t={t} elbows bent: {snap['elbow_deg']:.1f}deg")
                _chk(snap["elbow_l"].z > 0.14, f"{gender}/ab_wheel t={t} elbows collapsed: z={snap['elbow_l'].z:.3f}")
        elif arch == "hinge_rdl":
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 28.0, f"{gender}/hinge_rdl t={t} arms bent: {snap['elbow_deg']:.1f}deg")
        elif arch == "bicep_curl":
            _chk(s0["elbow_deg"] < 32.0 and s1["elbow_deg"] > 118.0,
                 f"{gender}/bicep_curl ROM off: start={s0['elbow_deg']:.1f}deg peak={s1['elbow_deg']:.1f}deg")
            _chk(abs(s1["elbow_l"].x) < poser.shoulder_rest_x() + 0.085 * hs,
                 f"{gender}/bicep_curl peak elbow flared laterally: x={s1['elbow_l'].x:.3f}")
        elif arch == "hammer_curl":
            _chk(s0["elbow_deg"] < 32.0 and s1["elbow_deg"] > 112.0,
                 f"{gender}/hammer_curl ROM off: start={s0['elbow_deg']:.1f}deg peak={s1['elbow_deg']:.1f}deg")
            _chk(abs(s1["elbow_l"].x) < poser.shoulder_rest_x() + 0.075 * hs,
                 f"{gender}/hammer_curl peak elbow flared laterally: x={s1['elbow_l'].x:.3f}")
            for t, snap in snapshots.items():
                _chk(abs(snap["db_axis_l"].x) < 0.08 and abs(snap["db_axis_r"].x) < 0.08,
                     f"{gender}/hammer_curl t={t} dumbbell twisted out of neutral sagittal plane: L={snap['db_axis_l']} R={snap['db_axis_r']}")
        elif arch == "calf_raise":
            _chk(s0["ankle_l"].z < 0.115 and (s1["ankle_l"].z - s0["ankle_l"].z) > 0.11 * hs,
                 f"{gender}/calf_raise ROM off: z0={s0['ankle_l'].z:.3f} z1={s1['ankle_l'].z:.3f}")
            _chk(s0["elbow_deg"] < 28.0, f"{gender}/calf_raise arms bent: {s0['elbow_deg']:.1f}deg")
        elif arch == "squat":
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 34.0, f"{gender}/squat t={t} awkward bent elbows: {snap['elbow_deg']:.1f}deg")
        elif arch == "woodchopper":
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 36.0, f"{gender}/woodchopper t={t} collapsed arms: {snap['elbow_deg']:.1f}deg")
        elif arch == "deadlift":
            _chk(s0["hand_l"].z < 0.26 and (s1["hand_l"].z - s0["hand_l"].z) > 0.35 * hs,
                 f"{gender}/deadlift bar pull off: z0={s0['hand_l'].z:.3f} z1={s1['hand_l'].z:.3f}")
            for t, snap in snapshots.items():
                _chk(snap["elbow_deg"] < 28.0, f"{gender}/deadlift t={t} bent elbows: {snap['elbow_deg']:.1f}deg")
        elif arch == "lat_pulldown":
            _chk(s0["pelvis"].z > 0.48 and (s0["hand_l"].z - s1["hand_l"].z) > 0.40 * hs,
                 f"{gender}/lat_pulldown ROM off")
        elif arch == "seated_cable_row":
            _chk(s0["pelvis"].z > 0.48 and (s1["elbow_l"].x - s0["elbow_l"].x) > 0.20 * hs,
                 f"{gender}/seated_cable_row travel off")
        elif arch == "shrug":
            _chk((s1["sh_l"].z - s0["sh_l"].z) > 0.035 and s1["elbow_deg"] < 26.0,
                 f"{gender}/shrug elevation off: dz={s1['sh_l'].z - s0['sh_l'].z:.3f}")
            _chk(s0["hand_l"].y < -0.115 and s1["hand_l"].y < -0.115,
                 f"{gender}/shrug bar clipping thighs/pelvis: y0={s0['hand_l'].y:.3f} y1={s1['hand_l'].y:.3f}")
        elif arch == "skull_crusher":
            _chk(s0["elbow_deg"] > 78.0 and s1["elbow_deg"] < 28.0,
                 f"{gender}/skull_crusher ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}")
        elif arch == "kettlebell_swing":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.32 * hs and s1["elbow_deg"] < 28.0,
                 f"{gender}/kettlebell_swing ROM off")
        elif arch == "crunch_situp":
            _chk((s1["head"].z - s0["head"].z) > 0.20 * hs and s0["pelvis"].z > 0.06,
                 f"{gender}/crunch_situp curl off")
        elif arch == "inverted_row":
            for t, snap in snapshots.items():
                _chk(abs(snap["hand_l"].z - 1.14) < 0.055 and snap["zmin"] > -0.02,
                     f"{gender}/inverted_row t={t} off bar/floor: hand_z={snap['hand_l'].z:.3f} zmin={snap['zmin']:.3f}")
            _chk((s1["chest"].z - s0["chest"].z) > 0.18 * hs, f"{gender}/inverted_row pull off")
        elif arch == "pistol_squat":
            _chk((s0["pelvis"].z - s1["pelvis"].z) > 0.30 * hs and s1["toes_r"].z > 0.20,
                 f"{gender}/pistol_squat depth/free-leg off")
        elif arch == "handstand_pushup":
            _chk(s0["elbow_deg"] < 28.0 and s1["elbow_deg"] > 62.0 and s1["head"].z > 0.03,
                 f"{gender}/handstand_pushup ROM/head off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f} hz={s1['head'].z:.3f}")
            for t, snap in snapshots.items():
                _chk(snap["zmin"] >= 0.015,
                     f"{gender}/handstand_pushup t={t} head clipping gym mat: zmin={snap['zmin']:.3f}")
        elif arch == "one_arm_dumbbell_row":
            _chk(abs(s0["hand_r"].z - 0.44) < 0.095 and abs(s1["hand_r"].z - s0["hand_r"].z) < 0.025,
                 f"{gender}/one_arm_dumbbell_row bracing hand off bench: {s0['hand_r']} -> {s1['hand_r']}")
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.25 * hs and s1["elbow_deg"] > 110.0,
                 f"{gender}/one_arm_dumbbell_row rowing arm ROM off: dz={s1['hand_l'].z - s0['hand_l'].z:.3f} e1={s1['elbow_deg']:.1f}")
        elif arch in ("barbell_squat", "goblet_squat"):
            _chk((s0["pelvis"].z - s1["pelvis"].z) > 0.28 * hs, f"{gender}/{arch} squat depth off")
            _chk(s1["toes_l"].z < 0.06 and s1["toes_r"].z < 0.06, f"{gender}/{arch} feet lifted")
        elif arch == "dumbbell_bench_press":
            _chk(s0["elbow_deg"] < 28.0 and (s0["hand_l"].z - s1["hand_l"].z) > 0.34 * hs,
                 f"{gender}/dumbbell_bench_press ROM/lockout off: e0={s0['elbow_deg']:.1f}")
        elif arch == "dumbbell_shoulder_press":
            _chk(s1["elbow_deg"] < 28.0 and (s1["hand_l"].z - s0["hand_l"].z) > 0.38 * hs,
                 f"{gender}/dumbbell_shoulder_press ROM/lockout off: e1={s1['elbow_deg']:.1f}")
        elif arch == "barbell_curl":
            _chk(s0["elbow_deg"] < 28.0 and s1["elbow_deg"] > 115.0,
                 f"{gender}/barbell_curl ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}")
            _chk(s0["hand_l"].y < -0.130,
                 f"{gender}/barbell_curl bottom bar clipping thighs: y0={s0['hand_l'].y:.3f}")
        elif arch == "dumbbell_row_bent":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.25 * hs and s1["elbow_deg"] > 115.0,
                 f"{gender}/dumbbell_row_bent ROM off")
        elif arch == "rear_delt_fly":
            _chk((abs(s1["hand_l"].x) - abs(s0["hand_l"].x)) > 0.28 * hs, f"{gender}/rear_delt_fly sweep off")
        elif arch == "overhead_tricep_extension":
            _chk(s0["elbow_deg"] > 80.0 and s1["elbow_deg"] < 28.0,
                 f"{gender}/overhead_tricep_extension ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}")
            _chk(s0["hand_l"].y > 0.22 and 115.0 <= float(spec.get("camAzDeg", 0.0)) <= 135.0,
                 f"{gender}/overhead_tricep_extension stretch/camera off: y0={s0['hand_l'].y:.3f} az={spec.get('camAzDeg')}")
            _chk(float(spec.get("verticalFill", 0.86)) <= 0.82,
                 f"{gender}/overhead_tricep_extension lockout framing too tight: verticalFill={spec.get('verticalFill')}")
        elif arch == "tricep_kickback":
            _chk(s0["elbow_deg"] > 75.0 and s1["elbow_deg"] < 42.0 and (s1["hand_l"].y - s0["hand_l"].y) > 0.20 * hs,
                 f"{gender}/tricep_kickback ROM off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}")
        elif arch == "front_raise":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.42 * hs, f"{gender}/front_raise lift off")
        elif arch == "dumbbell_pullover":
            _chk((s1["hand_l"].y - s0["hand_l"].y) > 0.40 * hs, f"{gender}/dumbbell_pullover arc off")
        elif arch == "preacher_curl":
            _chk((s1["elbow_l"] - s0["elbow_l"]).length < 0.045 and s1["elbow_deg"] > 105.0,
                 f"{gender}/preacher_curl elbow/ROM off: d={(s1['elbow_l'] - s0['elbow_l']).length:.3f} e1={s1['elbow_deg']:.1f}")
        elif arch == "side_plank":
            for t, snap in snapshots.items():
                _chk(snap["elbow_r"].z < 0.13,
                     f"{gender}/side_plank t={t} right elbow lifted off mat: z={snap['elbow_r'].z:.3f}")
            _chk((s1["pelvis"].z - s0["pelvis"].z) >= 0.10,
                 f"{gender}/side_plank insufficient hip dip-to-lift ROM: dz={s1['pelvis'].z - s0['pelvis'].z:.3f}")
        elif arch == "seated_calf_raise":
            _chk((s1["ankle_l"].z - s0["ankle_l"].z) > 0.10 * hs,
                 f"{gender}/seated_calf_raise heel rise off: dz={s1['ankle_l'].z - s0['ankle_l'].z:.3f}")
        elif arch == "wrist_curl":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.06 * hs,
                 f"{gender}/wrist_curl travel off: dz={s1['hand_l'].z - s0['hand_l'].z:.3f}")
        elif arch == "side_bend":
            _chk(abs(s1["sh_l"].x - s0["sh_l"].x) > 0.12 * hs,
                 f"{gender}/side_bend lateral flexion off: dx={s1['sh_l'].x - s0['sh_l'].x:.3f}")
        elif arch == "foam_roll_smr":
            _chk((s1["pelvis"].y - s0["pelvis"].y) > 0.26 * hs,
                 f"{gender}/foam_roll_smr roll travel off: dy={s1['pelvis'].y - s0['pelvis'].y:.3f}")
            _chk((s1["wrist_l"] - s0["wrist_l"]).length < 0.045,
                 f"{gender}/foam_roll_smr planted hands slid along mat: d={(s1['wrist_l'] - s0['wrist_l']).length:.3f}")
            for t, snap in snapshots.items():
                _chk(abs(snap["elbow_l"].x - snap["sh_l"].x) < 0.045,
                     f"{gender}/foam_roll_smr t={t} elbows flared sideways (crab pose): el.x={snap['elbow_l'].x:.3f} sh.x={snap['sh_l'].x:.3f}")
                for sk_dir, sk_wr in (("fingers_dir_l", "wrist_l"), ("fingers_dir_r", "wrist_r")):
                    fd = snap[sk_dir].normalized()
                    _chk(fd.y > 0.25 and abs(fd.z) < 0.25,
                         f"{gender}/foam_roll_smr t={t} {sk_dir} support hand not flat back: {fd}")
                    _chk(snap[sk_wr].z <= 0.095,
                         f"{gender}/foam_roll_smr t={t} {sk_wr} floating off mat: z={snap[sk_wr].z:.3f}")
        elif arch == "ball_leg_curl":
            _chk(s0["knee_deg_l"] < 25.0 and s1["knee_deg_l"] > 65.0,
                 f"{gender}/ball_leg_curl knee curl ROM off: k0={s0['knee_deg_l']:.1f} k1={s1['knee_deg_l']:.1f}")
            _chk(s0["pelvis"].z > 0.20 and s1["pelvis"].z > s0["pelvis"].z + 0.03,
                 f"{gender}/ball_leg_curl supine hip bridge off: p0={s0['pelvis'].z:.3f} p1={s1['pelvis'].z:.3f}")
            _chk((s1["ankle_l"].y - s0["ankle_l"].y) > 0.24 * hs,
                 f"{gender}/ball_leg_curl ball roll travel off: dy={s1['ankle_l'].y - s0['ankle_l'].y:.3f}")
        elif arch == "russian_twist":
            s25, s75 = snapshots[0.25], snapshots[0.75]
            sym_sh = (Vector((-s25["sh_l"].x, s25["sh_l"].y, s25["sh_l"].z)) - s75["sh_r"]).length
            sym_h = (Vector((-s25["hand_l"].x, s25["hand_l"].y, s25["hand_l"].z)) - s75["hand_r"]).length
            _chk(sym_sh < 0.015 and sym_h < 0.015,
                 f"{gender}/russian_twist asymmetric L/R twist: sh_err={sym_sh:.4f} hand_err={sym_h:.4f}")
        elif arch == "box_jump":
            _chk((sm["pelvis"].z - s0["pelvis"].z) > 0.32 * hs and (s1["toes_l"].z - s0["toes_l"].z) > 0.35 * hs,
                 f"{gender}/box_jump flight/landing off")
            _chk(abs(snapshots[0.75]["ankle_l"].z - snapshots[0.75]["ankle_r"].z) > 0.25,
                 f"{gender}/box_jump step-down missing: l={snapshots[0.75]['ankle_l'].z:.3f} r={snapshots[0.75]['ankle_r'].z:.3f}")
        elif arch == "jump_rope":
            _chk((s0["toes_l"].z - s1["toes_l"].z) > 0.08 * hs,
                 f"{gender}/jump_rope hop ROM off: dz={s0['toes_l'].z - s1['toes_l'].z:.3f}")
            _chk(snapshots[0.25]["hand_l"].y > snapshots[0.75]["hand_l"].y + 0.05,
                 f"{gender}/jump_rope wrist spin reversed: y25={snapshots[0.25]['hand_l'].y:.3f} y75={snapshots[0.75]['hand_l'].y:.3f}")
        elif arch == "stationary_bike":
            _chk(snapshots[0.25]["ankle_l"].z < s0["ankle_l"].z - 0.10,
                 f"{gender}/stationary_bike pedaling reversed: z0={s0['ankle_l'].z:.3f} z25={snapshots[0.25]['ankle_l'].z:.3f}")
            for t_b in (0.0, 0.25, 0.5, 0.75):
                poses.pose_exercise_and_props(poser, body, "stationary_bike", spec, prop_ctx, t_b)
                poser.sync_deps()
                _, pl_b, pr_b = prop_ctx["bike_crank_pts"]
                bl_b = poser.bone_world_pt("foot.L", 1.0)
                br_b = poser.bone_world_pt("foot.R", 1.0)
                for lbl_s, ball_p, ped_p in (("L", bl_b, pl_b), ("R", br_b, pr_b)):
                    _chk(abs(ball_p.y - ped_p.y) < 0.025 and 0.020 <= (ball_p.z - ped_p.z) <= 0.068,
                         f"{gender}/stationary_bike t={t_b} {lbl_s} foot off pedal: ball={ball_p} ped={ped_p}")
        elif arch == "cardio_run_cycle":
            _chk(s0["sh_r"].y < s0["sh_l"].y - 0.015,
                 f"{gender}/cardio_run_cycle contralateral chest twist off: yR={s0['sh_r'].y:.3f} yL={s0['sh_l'].y:.3f}")
            _chk(snapshots[0.25]["knee_deg_r"] > snapshots[0.25]["knee_deg_l"] + 18.0,
                 f"{gender}/cardio_run_cycle t=0.25 swing-leg bend reversed: kR={snapshots[0.25]['knee_deg_r']:.1f} kL={snapshots[0.25]['knee_deg_l']:.1f}")
            _chk(snapshots[0.75]["knee_deg_l"] > snapshots[0.75]["knee_deg_r"] + 18.0,
                 f"{gender}/cardio_run_cycle t=0.75 swing-leg bend reversed: kL={snapshots[0.75]['knee_deg_l']:.1f} kR={snapshots[0.75]['knee_deg_r']:.1f}")
        elif arch == "olympic_clean":
            _chk(s1["hand_l"].z > s1["chest"].z and s1["pelvis"].z > s0["pelvis"].z + 0.14 * hs,
                 f"{gender}/olympic_clean tall front-rack catch off: h1z={s1['hand_l'].z:.3f} p0={s0['pelvis'].z:.3f} p1={s1['pelvis'].z:.3f}")
            _chk(s1["palm_l"].z > 0.35, f"{gender}/olympic_clean palm inverted: {s1['palm_l']}")
        elif arch == "olympic_snatch":
            _chk(snapshots[0.35]["hand_l"].y < snapshots[0.35]["sh_l"].y - 0.04,
                 f"{gender}/olympic_snatch bar behind shoulders mid-pull: hy={snapshots[0.35]['hand_l'].y:.3f} sy={snapshots[0.35]['sh_l'].y:.3f}")
            _chk(snapshots[0.35]["elbow_deg"] > 38.0 and snapshots[0.60]["elbow_deg"] < 26.0,
                 f"{gender}/olympic_snatch high-pull/lockout off: mid={snapshots[0.35]['elbow_deg']:.1f} peak={snapshots[0.60]['elbow_deg']:.1f}")
        elif arch == "front_squat":
            _chk(s0["palm_l"].z > 0.35 and s1["palm_l"].z > 0.35,
                 f"{gender}/front_squat palms inverted: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "leg_press":
            _chk((s0["toes_l"].y - s0["ankle_l"].y) > 0.03 and (s0["toes_l"].z - s0["ankle_l"].z) > 0.03,
                 f"{gender}/leg_press foot pointing through sled instead of flat along 45-deg plate: ankle={s0['ankle_l']} toes={s0['toes_l']}")
        elif arch == "bicycle_crunch":
            _chk(sm["sh_r"].z > sm["sh_l"].z + 0.015 and (sm["elbow_r"] - sm["knee_l"]).length < (sm["elbow_l"] - sm["knee_l"]).length,
                 f"{gender}/bicycle_crunch contralateral axial twist off: sh_r_z={sm['sh_r'].z:.3f} sh_l_z={sm['sh_l'].z:.3f}")
        elif arch in ("glute_kickback", "burpee_climber", "stretch_floor_spine", "pushup"):
            for t, snap in snapshots.items():
                for sk_dir, sk_wr in (("fingers_dir_l", "wrist_l"), ("fingers_dir_r", "wrist_r")):
                    fd = snap[sk_dir].normalized()
                    _chk(fd.y < -0.25 and abs(fd.z) < 0.25,
                         f"{gender}/{arch} t={t} {sk_dir} floor hand not flat forward: {fd}")
                    _chk(snap[sk_wr].z <= 0.090,
                         f"{gender}/{arch} t={t} {sk_wr} floating off mat: z={snap[sk_wr].z:.3f}")
        elif arch == "dumbbell_dead_bug":
            _chk(abs(snapshots[0.25]["hand_l"].y - snapshots[0.75]["hand_l"].y) > 0.25 * hs,
                 f"{gender}/dumbbell_dead_bug arm overhead reach ROM off")
            _chk(abs(snapshots[0.25]["ankle_r"].y - snapshots[0.75]["ankle_r"].y) > 0.25 * hs,
                 f"{gender}/dumbbell_dead_bug alternating leg extension ROM off")
        elif arch == "dumbbell_rdl":
            _chk((s0["hand_l"].z - s1["hand_l"].z) > 0.28 * hs and (s0["chest"].z - s1["chest"].z) > 0.20 * hs,
                 f"{gender}/dumbbell_rdl hip hinge ROM off")
        elif arch == "bulgarian_split_squat":
            _chk((s0["pelvis"].z - s1["pelvis"].z) > 0.22 * hs, f"{gender}/bulgarian_split_squat drop ROM off")
            _chk(s0["ankle_r"].z > 0.42 and s1["ankle_r"].z > 0.42, f"{gender}/bulgarian_split_squat rear foot off bench")
            _chk(s0["toes_l"].z < 0.08 and s1["toes_l"].z < 0.08, f"{gender}/bulgarian_split_squat front foot floating")
        elif arch == "single_leg_glute_bridge":
            _chk((s1["pelvis"].z - s0["pelvis"].z) > 0.14 * hs, f"{gender}/single_leg_glute_bridge hip bridge lift off")
            _chk(s1["ankle_r"].z > s1["ankle_l"].z + 0.30 * hs, f"{gender}/single_leg_glute_bridge free leg not raised")
        elif arch == "single_leg_calf_raise":
            _chk((s1["ankle_l"].z - s0["ankle_l"].z) > 0.10 * hs, f"{gender}/single_leg_calf_raise heel lift off")
            _chk(s0["ankle_r"].z > s0["ankle_l"].z + 0.12 * hs, f"{gender}/single_leg_calf_raise free foot not tucked")
        elif arch == "deficit_parallettes_pushup":
            _chk((s0["chest"].z - s1["chest"].z) > 0.24 * hs, f"{gender}/deficit_parallettes_pushup deep descent ROM off")
            for t, snap in snapshots.items():
                _chk(abs(snap["hand_l"].z - 0.15) < 0.055 and abs(snap["hand_r"].z - 0.15) < 0.055,
                     f"{gender}/deficit_parallettes_pushup t={t} hands drifted off parallettes")
        elif arch == "band_leg_curl":
            _chk((s1["ankle_l"].z - s0["ankle_l"].z) > 0.24 * hs, f"{gender}/band_leg_curl hamstring curl ROM off")
        elif arch == "cossack_squat":
            for t, snap in snapshots.items():
                _chk(snap["ankle_l"].z < 0.16 and snap["ankle_r"].z < 0.16,
                     f"{gender}/cossack_squat t={t} trailing foot floating off floor: L={snap['ankle_l'].z:.3f} R={snap['ankle_r'].z:.3f}")
        # Wave B multi-variant directional & grip-polarity gates
        elif arch == "hip_adduction":
            _chk(s0["ankle_l"].x > s1["ankle_l"].x + 0.14 * hs,
                 f"{gender}/hip_adduction must squeeze INWARD (start wide -> end narrow): x0={s0['ankle_l'].x:.3f} x1={s1['ankle_l'].x:.3f}")
        elif arch == "standing_hip_adduction":
            _chk(s0["ankle_l"].x > s1["ankle_l"].x + 0.30 * hs,
                 f"{gender}/standing_hip_adduction must sweep L leg INWARD across midline: x0={s0['ankle_l'].x:.3f} x1={s1['ankle_l'].x:.3f}")
        elif arch == "internal_rotation":
            _chk(s1["hand_r"].x > s0["hand_r"].x + 0.24 * hs,
                 f"{gender}/internal_rotation must rotate R hand INWARD toward midline: x0={s0['hand_r'].x:.3f} x1={s1['hand_r'].x:.3f}")
        elif arch == "low_cable_crossover":
            _chk(s1["hand_l"].z > s0["hand_l"].z + 0.28 * hs and s1["hand_l"].x < s0["hand_l"].x - 0.30 * hs,
                 f"{gender}/low_cable_crossover must sweep LOW-to-HIGH & INWARD: z0={s0['hand_l'].z:.3f} z1={s1['hand_l'].z:.3f}")
        elif arch == "cable_lift_low_to_high":
            _chk(s1["hand_l"].z > s0["hand_l"].z + 0.35 * hs,
                 f"{gender}/cable_lift_low_to_high must sweep LOW-to-HIGH: z0={s0['hand_l'].z:.3f} z1={s1['hand_l'].z:.3f}")
        elif arch == "pallof_press":
            _chk((s0["hand_l"].y - s1["hand_l"].y) > 0.24 * hs and s1["elbow_deg"] < 30.0,
                 f"{gender}/pallof_press straight-forward lockout off: dy={s0['hand_l'].y - s1['hand_l'].y:.3f} el1={s1['elbow_deg']:.1f}")
        elif arch == "reverse_wrist_curl":
            _chk(s0["palm_l"].z < -0.45 and s1["palm_l"].z < -0.25,
                 f"{gender}/reverse_wrist_curl must use PRONATED palms-down grip: p0={s0['palm_l']} p1={s1['palm_l']}")
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.05 * hs,
                 f"{gender}/reverse_wrist_curl wrist extension lift off: dz={s1['hand_l'].z - s0['hand_l'].z:.3f}")
        elif arch == "tibialis_raise":
            _chk((s1["toes_l"].z - s0["toes_l"].z) > 0.055 * hs,
                 f"{gender}/tibialis_raise dorsiflexion toe lift off: dz={s1['toes_l'].z - s0['toes_l'].z:.3f}")
            _chk((s1["ankle_l"] - s0["ankle_l"]).length < 0.015,
                 f"{gender}/tibialis_raise planted heel/ankle slid: d={(s1['ankle_l'] - s0['ankle_l']).length:.3f}")
        elif arch == "chinup_supinated":
            _chk((s1["chest"].z - s0["chest"].z) > 0.32 * hs,
                 f"{gender}/chinup_supinated vertical pull ROM off")
            _chk(s0["palm_l"].y > 0.45 and s1["palm_l"].y > 0.35,
                 f"{gender}/chinup_supinated must use SUPINATED palms-facing-athlete grip: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "supinated_inverted_row":
            _chk((s1["chest"].z - s0["chest"].z) > 0.14 * hs,
                 f"{gender}/supinated_inverted_row chest pull ROM off")
            _chk(s0["palm_l"].y > 0.40 and s1["palm_l"].y > 0.30,
                 f"{gender}/supinated_inverted_row must use SUPINATED underhand grip: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "supinated_band_pull_apart":
            _chk(s1["hand_l"].x > s0["hand_l"].x + 0.25 * hs,
                 f"{gender}/supinated_band_pull_apart horizontal spread ROM off")
            _chk(s0["palm_l"].z > 0.55 and s1["palm_l"].z > 0.55,
                 f"{gender}/supinated_band_pull_apart must use SUPINATED palms-up grip: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "close_grip_bench_press":
            _chk((s0["hand_l"].z - s1["hand_l"].z) > 0.25 * hs and s0["hand_l"].x < 0.24 * hs,
                 f"{gender}/close_grip_bench_press narrow grip or ROM off: hx={s0['hand_l'].x:.3f} dz={s0['hand_l'].z - s1['hand_l'].z:.3f}")
        elif arch == "close_grip_parallettes_pushup":
            _chk((s0["chest"].z - s1["chest"].z) > 0.22 * hs and s0["hand_l"].x < 0.21,
                 f"{gender}/close_grip_parallettes_pushup narrow grip or ROM off")
        elif arch in ("incline_pushup", "decline_pushup"):
            _chk((s0["chest"].z - s1["chest"].z) > 0.18 * hs,
                 f"{gender}/{arch} pushup depth ROM off: dz={s0['chest'].z - s1['chest'].z:.3f}")
        elif arch == "reverse_curl":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.34 * hs,
                 f"{gender}/reverse_curl curl ROM off")
            _chk(s1["palm_l"].y < -0.35 or s1["palm_l"].z < -0.25,
                 f"{gender}/reverse_curl must use PRONATED overhand grip (palms away/down): p1={s1['palm_l']}")
        elif arch == "reverse_grip_pushdown":
            _chk((s0["hand_l"].z - s1["hand_l"].z) > 0.30 * hs and s1["elbow_deg"] < 30.0,
                 f"{gender}/reverse_grip_pushdown triceps lockout ROM off: el1={s1['elbow_deg']:.1f}")
            _chk(s0["palm_l"].z > 0.25 or s1["palm_l"].x < -0.45,
                 f"{gender}/reverse_grip_pushdown must use SUPINATED underhand grip: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "sumo_deadlift":
            _chk((s1["pelvis"].z - s0["pelvis"].z) > 0.20 * hs and s0["ankle_l"].x > 0.30 * hs and s0["hand_l"].x < s0["ankle_l"].x - 0.10 * hs,
                 f"{gender}/sumo_deadlift wide stance + inside-knees grip off: ank_x={s0['ankle_l'].x:.3f} hand_x={s0['hand_l'].x:.3f}")
        elif arch == "trap_bar_deadlift":
            _chk((s1["pelvis"].z - s0["pelvis"].z) > 0.20 * hs and abs(s0["palm_l"].x) > 0.65,
                 f"{gender}/trap_bar_deadlift neutral side grip or lift ROM off: palm={s0['palm_l']}")
        elif arch == "reverse_lunge":
            _chk((s0["pelvis"].z - s1["pelvis"].z) > 0.22 * hs and (s1["ankle_r"].y - s0["ankle_r"].y) > 0.40 * hs,
                 f"{gender}/reverse_lunge backward step or lunge depth off")
        elif arch == "walking_lunge":
            _chk((snapshots[0.0]["pelvis"].z - snapshots[0.25]["pelvis"].z) > 0.20 * hs and (snapshots[0.75]["ankle_l"].y - snapshots[0.25]["ankle_l"].y) > 0.40 * hs,
                 f"{gender}/walking_lunge alternating forward stride ROM off")
        elif arch == "overhead_squat":
            _chk((s0["pelvis"].z - s1["pelvis"].z) > 0.26 * hs and s1["hand_l"].z > s1["chest"].z + 0.40 * hs and s1["elbow_deg"] < 28.0,
                 f"{gender}/overhead_squat overhead lockout or squat depth off: el1={s1['elbow_deg']:.1f}")
        elif arch == "renegade_row":
            _chk((snapshots[0.25]["hand_l"].z - snapshots[0.0]["hand_l"].z) > 0.22 * hs and (snapshots[0.75]["hand_r"].z - snapshots[0.0]["hand_r"].z) > 0.22 * hs,
                 f"{gender}/renegade_row alternating plank row ROM off")
        elif arch == "arnold_press":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.36 * hs and s0["palm_l"].y > 0.45 and s1["palm_l"].y < -0.45,
                 f"{gender}/arnold_press 180-deg supinated-to-pronated rotation off: p0={s0['palm_l']} p1={s1['palm_l']}")
        elif arch == "cable_lateral_raise":
            _chk((s1["hand_l"].z - s0["hand_l"].z) > 0.38 * hs and (s1["hand_l"].x - s0["hand_l"].x) > 0.35 * hs,
                 f"{gender}/cable_lateral_raise lateral abduction ROM off")
        elif arch == "dumbbell_shrug":
            _chk((s1["sh_l"].z - s0["sh_l"].z) > 0.040 * hs and abs(s0["palm_l"].x) > 0.65,
                 f"{gender}/dumbbell_shrug neutral grip or trap elevation off: dz={s1['sh_l'].z - s0['sh_l'].z:.3f} palm={s0['palm_l']}")
        elif arch in ("decline_dumbbell_press", "dumbbell_floor_press"):
            _chk((s0["hand_l"].z - s1["hand_l"].z) > 0.24 * hs,
                 f"{gender}/{arch} press ROM off: dz={s0['hand_l'].z - s1['hand_l'].z:.3f}")
        elif arch == "rowing_ergometer":
            _chk((snapshots[0.5]["pelvis"].y - snapshots[0.0]["pelvis"].y) > 0.26 * hs and (snapshots[0.5]["hand_l"].y - snapshots[0.0]["hand_l"].y) > 0.55 * hs,
                 f"{gender}/rowing_ergometer seat slide or handle pull ROM off")
        elif arch in ("foam_roll_prone_quad", "foam_roll_side_itb"):
            _chk((s1["pelvis"].y - s0["pelvis"].y) > 0.18 * hs,
                 f"{gender}/{arch} foam roll travel off: dy={s1['pelvis'].y - s0['pelvis'].y:.3f}")
        elif arch in ("light_walk", "sled_backward_drag"):
            _chk(abs(snapshots[0.25]["ankle_l"].y - snapshots[0.75]["ankle_l"].y) > 0.30 * hs,
                 f"{gender}/{arch} stride ROM off")
        elif arch == "standing_calf_wall_stretch":
            for t, snap in snapshots.items():
                _chk(snap["knee_deg_r"] < 22.0,
                     f"{gender}/standing_calf_wall_stretch t={t} rear knee bent: {snap['knee_deg_r']:.1f}deg")
                _chk(snap["ankle_r"].z < 0.115,
                     f"{gender}/standing_calf_wall_stretch t={t} rear heel lifted off floor: z={snap['ankle_r'].z:.3f}")
        elif arch == "bench_dip":
            _chk(s0["elbow_deg"] < 22.0 and s1["elbow_deg"] > 95.0,
                 f"{gender}/bench_dip ROM/lockout off: e0={s0['elbow_deg']:.1f} e1={s1['elbow_deg']:.1f}")
            for t, snap in snapshots.items():
                _chk(snap["ankle_l"].z < 0.115 and snap["ankle_r"].z < 0.115,
                     f"{gender}/bench_dip t={t} heels lifted off floor: L={snap['ankle_l'].z:.3f} R={snap['ankle_r'].z:.3f}")

        for t, snap in snapshots.items():
            _chk(snap["zmin"] >= -0.012, f"{gender}/{arch} t={t}: floor clip zmin={snap['zmin']:.3f}")
            _chk(snap["elbow_deg"] < 158.0, f"{gender}/{arch} t={t}: extreme elbow pinch {snap['elbow_deg']:.1f}deg")

        arch_report[arch] = {"worstEdgeExt": round(worst_ext, 2), "romM": round(max_joint_rom, 3)}

    # 2b. Verify smooth 24-frame knee continuity, under-torso knee clearance, flat palms & crisp ROM on burpee_climber
    cs_mods_g = [m for m in body.modifiers if m.type == "CORRECTIVE_SMOOTH"]
    for cm in cs_mods_g:
        cm.show_viewport = False
    bc_spec = red.EXERCISE_SPECS["burpee_climber"]
    bc_prev = None
    bc_kys = []
    for fi in range(24):
        poses.pose_exercise_and_props(poser, body, "burpee_climber", bc_spec, {}, fi / 24.0)
        poser.sync_deps()
        cur_k = (poser.bone_world_pt("shin.L", 0.0).copy(), poser.bone_world_pt("shin.R", 0.0).copy())
        pelv_bc = poser.bone_world_pt("pelvis", 0.5)
        chest_bc = poser.bone_world_pt("chest", 0.5)
        torso_mid_z = 0.5 * (pelv_bc.z + chest_bc.z)
        for si_k, s_lbl in ((0, "L"), (1, "R")):
            if cur_k[si_k].z > torso_mid_z - 0.08:
                all_biomech_failures.append(
                    f"{gender}/burpee_climber f{fi} knee.{s_lbl} pokes toward torso: knee.z={cur_k[si_k].z:.3f} torso_mid={torso_mid_z:.3f}"
                )
            hl_bc = poser.bone_world_pt(f"hand.{s_lbl}", 0.6)
            if hl_bc.z > 0.088:
                all_biomech_failures.append(f"{gender}/burpee_climber f{fi} hand.{s_lbl} floating off mat: z={hl_bc.z:.3f}")
        bc_kys.append(cur_k[0].y)
        if bc_prev is not None:
            for si_k in (0, 1):
                step_d = (cur_k[si_k] - bc_prev[si_k]).length
                if step_d >= 0.35:
                    all_biomech_failures.append(f"{gender}/burpee_climber f{fi-1}->f{fi} knee teleport: {step_d:.3f}m")
        bc_prev = cur_k
    if (max(bc_kys) - min(bc_kys)) < 0.32 * hs:
        all_biomech_failures.append(f"{gender}/burpee_climber knee drive ROM too small: {max(bc_kys) - min(bc_kys):.3f}m")

    # 2c. Verify smooth 24-frame elbow/wrist turnover continuity on olympic_clean (zero f9->f10 / f15->f16 flip!)
    oc_spec = red.EXERCISE_SPECS["olympic_clean"]
    oc_prev = None
    for fi in range(24):
        poses.pose_exercise_and_props(poser, body, "olympic_clean", oc_spec, {}, fi / 24.0)
        poser.sync_deps()
        el_c = poser.bone_world_pt("forearm.L", 0.0).copy()
        palm_c = -poser.bone_world_basis("hand.L").col[0].normalized()
        if oc_prev is not None:
            de_c = (el_c - oc_prev[0]).length
            dp_c = math.degrees(math.acos(max(-1.0, min(1.0, palm_c.dot(oc_prev[1])))))
            if de_c >= 0.25 or dp_c >= 75.0:
                all_biomech_failures.append(f"{gender}/olympic_clean f{fi-1}->f{fi} turnover snap: dElbow={de_c:.3f}m dPalm={dp_c:.1f}deg")
        oc_prev = (el_c, palm_c)
    for cm in cs_mods_g:
        cm.show_viewport = True

    # 3. Exhaustive BVH equipment clearance & soft-pad contact-gap audit across ALL archetypes x BOTH genders
    poly_group = []
    for p in body.data.polygons:
        counts = Counter()
        for vi in p.vertices:
            v = body.data.vertices[vi]
            if v.groups:
                best_g = max(v.groups, key=lambda g: g.weight).group
                counts[vgroups.get(best_g, "?")] += 1
        poly_group.append(counts.most_common(1)[0][0] if counts else "?")

    bvh_failures = []
    contact_gap_failures = []
    dense_odd_archs = {"olympic_clean", "olympic_snatch", "russian_twist", "box_jump", "bicep_curl", "hammer_curl", "stationary_bike", "calf_raise", "single_leg_calf_raise", "seated_calf_raise", "ball_leg_curl", "one_arm_dumbbell_row", "burpee_climber", "plank_pull_through", "band_leg_curl", "deficit_parallettes_pushup"}
    for eq_arch, spec in target_specs.items():
        equip_objs, eq_ctx = red._setup_props_for_spec(arm_obj, spec)
        if not equip_objs:
            continue
        is_cyc = eq_arch in getattr(red, "CYCLIC_ARCHETYPES", {"cardio_run_cycle"})
        if eq_arch in dense_odd_archs:
            chk_ts = tuple(fi / 24.0 if is_cyc else 0.5 * (1.0 - math.cos(2.0 * math.pi * fi / 24.0)) for fi in range(24))
        else:
            chk_ts = (0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875) if is_cyc else (0.0, 0.15, 0.25, 0.5, 0.75, 0.85, 1.0)
        gap_specs = CONTACT_GAP_SPECS.get(eq_arch, [])
        static_bvh_cache = {}
        try:
            for t_chk in chk_ts:
                poses.pose_exercise_and_props(poser, body, eq_arch, spec, eq_ctx, t_chk)
                deps.update()
                ev = body.evaluated_get(deps)
                m = ev.to_mesh()
                mw_b = body.matrix_world
                b_verts = [mw_b @ v.co for v in m.vertices]
                b_polys = [tuple(p.vertices) for p in m.polygons]
                bvh_b = BVHTree.FromPolygons(b_verts, b_polys, all_triangles=False)
                ev.to_mesh_clear()

                eq_bvh_map = []
                for eq_obj in equip_objs:
                    if eq_obj is None or eq_obj.type != "MESH" or not eq_obj.data.polygons:
                        continue
                    mw_e = eq_obj.matrix_world
                    can_cache = not any(tok in eq_obj.name for tok in ("Cable", "Band", "Rope", "Sled", "Arms", "Bike", "Lever", "Pads", "Handle", "Cranks", "RowErg"))
                    mw_key = tuple(round(x, 6) for row in mw_e for x in row) if can_cache else None
                    cached = static_bvh_cache.get(eq_obj.name) if can_cache else None
                    if cached is not None and cached[0] == mw_key:
                        bvh_e, e_bbox = cached[1], cached[2]
                    else:
                        e_verts = [mw_e @ v.co for v in eq_obj.data.vertices]
                        e_polys = [tuple(p.vertices) for p in eq_obj.data.polygons]
                        bvh_e = BVHTree.FromPolygons(e_verts, e_polys, all_triangles=False)
                        xs_e = [v.x for v in e_verts]
                        ys_e = [v.y for v in e_verts]
                        zs_e = [v.z for v in e_verts]
                        e_bbox = (min(xs_e), min(ys_e), min(zs_e), max(xs_e), max(ys_e), max(zs_e))
                        if can_cache:
                            static_bvh_cache[eq_obj.name] = (mw_key, bvh_e, e_bbox)
                    eq_bvh_map.append((eq_obj, bvh_e, e_bbox))
                    overlaps = bvh_b.overlap(bvh_e)

                    bad_body = []
                    bad_hand_nonhandle = []
                    bad_plate = []
                    # Non-handle machine columns & pullover/tricep DB shaft NEVER get blind hand exemption
                    strict_no_hand_exempt = (
                        eq_obj.name == "Equip_PecDeck"
                        or (eq_arch in ("overhead_tricep_extension", "dumbbell_pullover") and eq_obj.name.startswith("Equip_Dumbbell"))
                    )
                    for bi, ei in overlaps:
                        g = poly_group[bi]
                        ep_local = eq_obj.data.polygons[ei].center
                        ep_world = mw_e @ ep_local
                        is_hand_grp = g.startswith(("hand.", "fingers.", "thumb.", "_CS_ExcludeFist"))
                        if is_hand_grp and not strict_no_hand_exempt:
                            continue

                        # Measure exact Euclidean penetration depth into closed equipment surface
                        max_pen = 0.0
                        for vi in b_polys[bi]:
                            pv = b_verts[vi]
                            hit_loc, hit_norm, _hi, h_dist = bvh_e.find_nearest(pv)
                            if hit_loc is not None and (hit_loc - pv).dot(hit_norm) > 0.0:
                                if h_dist > max_pen:
                                    max_pen = h_dist

                        if _is_soft_pad_contact_allowed(eq_arch, eq_obj.name, g, ep_local, ep_world):
                            if max_pen <= SOFT_PAD_MAX_PEN_M:
                                continue

                        if is_hand_grp:
                            if eq_arch in ("overhead_tricep_extension", "dumbbell_pullover") and eq_obj.name.startswith("Equip_Dumbbell"):
                                bad_plate.append(f"{g}@y={ep_local.y:+.3f}(pen={max_pen*1000:.1f}mm)")
                            else:
                                bad_hand_nonhandle.append(f"{eq_obj.name}:{g}(pen={max_pen*1000:.1f}mm)")
                        else:
                            bad_body.append(f"{eq_obj.name}:{g}(pen={max_pen*1000:.1f}mm)")

                    if bad_body:
                        bvh_failures.append(f"{gender}/{eq_arch} t={t_chk:.3f}: {dict(Counter(bad_body))}")
                    if bad_hand_nonhandle:
                        bvh_failures.append(f"{gender}/{eq_arch} t={t_chk:.3f} non-handle hand clip: {dict(Counter(bad_hand_nonhandle))}")
                    if bad_plate:
                        bvh_failures.append(f"{gender}/{eq_arch} t={t_chk:.3f} DB shaft/plate hand clip: {dict(Counter(bad_plate))}")
                    if eq_arch == "overhead_tricep_extension" and eq_obj.name.startswith("Equip_Dumbbell"):
                        db_ax = (mw_e.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
                        if db_ax.z < 0.99:
                            bvh_failures.append(f"{gender}/{eq_arch} t={t_chk}: dumbbell not vertical: {db_ax}")
                        hb_l = poser.bone_world_basis("hand.L")
                        palm_l = -hb_l.col[0].normalized()
                        if palm_l.z < 0.80:
                            bvh_failures.append(f"{gender}/{eq_arch} t={t_chk}: palm not cupping upward under top plate: {palm_l}")

                # Maximum contact-gap gate across key frames (t=0, mid, peak)
                if gap_specs and (t_chk in (0.0, 0.25, 0.5, 1.0) or abs(t_chk - chk_ts[0]) < 1e-6 or abs(t_chk - chk_ts[-1]) < 1e-6):
                    for eq_substr, vg_names, max_gap_m in gap_specs:
                        matched_bvhs = [(bv, bb) for eo, bv, bb in eq_bvh_map if eq_substr in eo.name]
                        if not matched_bvhs:
                            continue
                        cand_vis = []
                        for vn in vg_names:
                            cand_vis.extend(group_vert_indices.get(vn, ()))
                        if not cand_vis:
                            continue
                        min_gap = 9.9
                        for vi in cand_vis:
                            pv = b_verts[vi]
                            for bv, (bx0, by0, bz0, bx1, by1, bz1) in matched_bvhs:
                                dx = max(0.0, bx0 - pv.x, pv.x - bx1)
                                dy = max(0.0, by0 - pv.y, pv.y - by1)
                                dz = max(0.0, bz0 - pv.z, pv.z - bz1)
                                if dx * dx + dy * dy + dz * dz >= min_gap * min_gap:
                                    continue
                                hit_loc, hit_norm, _hi, h_dist = bv.find_nearest(pv)
                                if hit_loc is not None:
                                    # Inside pad = 0 gap (contacting!); outside = Euclidean gap
                                    g_d = 0.0 if (hit_loc - pv).dot(hit_norm) > 0.0 else h_dist
                                    if g_d < min_gap:
                                        min_gap = g_d
                                    if min_gap == 0.0:
                                        break
                            if min_gap == 0.0:
                                break
                        if min_gap > max_gap_m:
                            contact_gap_failures.append(
                                f"{gender}/{eq_arch} t={t_chk:.3f}: {'/'.join(vg_names)} floats {min_gap*1000:.1f}mm off {eq_substr} (max {max_gap_m*1000:.0f}mm)"
                            )

                if eq_arch == "one_arm_dumbbell_row" and len(equip_objs) >= 2:
                    b_o, d_o = equip_objs[0], equip_objs[1]
                    bvh_b1 = BVHTree.FromPolygons([b_o.matrix_world @ v.co for v in b_o.data.vertices], [tuple(p.vertices) for p in b_o.data.polygons], all_triangles=False)
                    bvh_d1 = BVHTree.FromPolygons([d_o.matrix_world @ v.co for v in d_o.data.vertices], [tuple(p.vertices) for p in d_o.data.polygons], all_triangles=False)
                    if bvh_b1.overlap(bvh_d1):
                        bvh_failures.append(f"{gender}/one_arm_dumbbell_row t={t_chk}: dumbbell clipping flat bench!")
                if eq_arch in ("calf_raise", "single_leg_calf_raise", "seated_calf_raise") and t_chk >= 0.99:
                    blk_o = next((o for o in equip_objs if "CalfBlock" in o.name), None)
                    if blk_o is not None:
                        blk_z = max((blk_o.matrix_world @ v.co).z for v in blk_o.data.vertices)
                        blk_y_max = max((blk_o.matrix_world @ v.co).y for v in blk_o.data.vertices)
                        vg_toe_l = body.vertex_groups["toes.L"].index
                        toe_zs = [b_verts[v.index].z for v in body.data.vertices if any(g.group == vg_toe_l and g.weight > 0.35 for g in v.groups)]
                        ball_y_chk = poser.bone_world_pt("foot.L", 1.0).y
                        peak_gap = min(toe_zs) - blk_z
                        if not (peak_gap <= 0.008 and ball_y_chk <= blk_y_max - 0.008):
                            contact_gap_failures.append(
                                f"{gender}/{eq_arch} forefoot floating off calf block at peak: gap={peak_gap:.4f}m ballY={ball_y_chk:.4f} blkMaxY={blk_y_max:.4f}"
                            )
        finally:
            for o in equip_objs:
                bpy.data.objects.remove(o, do_unlink=True)
    all_bvh_failures.extend(bvh_failures)
    all_biomech_failures.extend(contact_gap_failures)
    overall_report[gender] = {"metrics": metrics, "archetypes": len(arch_report)}

def _summarize_failures(items, max_per_key=2, max_total=120):
    seen = {}
    out = []
    for line in items:
        key = line.split(":", 1)[0].split(" ", 1)[0]
        cnt = seen.get(key, 0)
        if cnt < max_per_key:
            out.append(line)
            seen[key] = cnt + 1
            if len(out) >= max_total:
                break
    return out, len(seen)

if all_biomech_failures or all_bvh_failures:
    parts = []
    if all_biomech_failures:
        s_bio, n_bio = _summarize_failures(all_biomech_failures, max_per_key=2, max_total=300)
        parts.append(f"Biomechanical/contact-gap failures ({len(all_biomech_failures)} across {n_bio} gender/arch):\n" + "\n".join(s_bio))
    if all_bvh_failures:
        s_bvh, n_bvh = _summarize_failures(all_bvh_failures, max_per_key=2, max_total=300)
        parts.append(f"BVH clipping failures ({len(all_bvh_failures)} across {n_bvh} gender/arch):\n" + "\n".join(s_bvh))
    raise AssertionError("\n\n".join(parts))

# 4. Pixel-level beauty-vs-mask alignment audit across ALL rendered Male + Female atlases
# (catches viewport-hidden depsgraph desync where muscle masks float off the mannequin!)
if not skip_rendered_mask:
    import numpy as np
    demo3d_dir = root / "plugins/exercises_tracker/modules/dashboard/components/demo3d"
    mf_doc = json.loads((demo3d_dir / "manifest.json").read_text(encoding="utf-8"))
    sheet_pairs = {}
    for ak, av in mf_doc["archetypes"].items():
        if only_archs is not None and ak not in only_archs:
            continue
        sheet_pairs.setdefault((av["sheet"], av["maskSheet"]), []).append((ak, "male", av["grid"], av["atlasGrid"], av.get("rowOffset", 0)))
        sheet_pairs.setdefault((av["femaleSheet"], av["femaleMaskSheet"]), []).append((ak, "female", av.get("femaleGrid", av["grid"]), av.get("femaleAtlasGrid", av["atlasGrid"]), av.get("femaleRowOffset", av.get("rowOffset", 0))))
    mask_align_failures = []
    for (b_name, m_name), items in sorted(sheet_pairs.items()):
        ib = bpy.data.images.load(str(demo3d_dir / b_name))
        im = bpy.data.images.load(str(demo3d_dir / m_name))
        bw, bh = ib.size
        mw, mh = im.size
        bp = np.empty(bw * bh * 4, dtype=np.float32)
        ib.pixels.foreach_get(bp)
        bp = bp.reshape((bh, bw, 4))[::-1]
        mp = np.empty(mw * mh * 4, dtype=np.float32)
        im.pixels.foreach_get(mp)
        mp = mp.reshape((mh, mw, 4))[::-1]
        for ak, gd, grid, agrid, roff in items:
            ac, ar = agrid
            sc, _sr = grid
            tw, th = bw // ac, bh // ar
            mtw, mth = mw // ac, mh // ar
            for fidx in (0, 12):
                col = fidx % sc
                row = roff + (fidx // sc)
                ba = bp[row * th : (row + 1) * th : 2, col * tw : (col + 1) * tw : 2, 3] > 0.25
                ma = mp[row * mth : (row + 1) * mth, col * mtw : (col + 1) * mtw, 0] > 0.02
                m_px = int(ma.sum())
                b_px = int(ba.sum())
                out_ratio = int((ma & ~ba).sum()) / max(1, m_px)
                if m_px < 100 or b_px < 100 or out_ratio > 0.08:
                    mask_align_failures.append(f"{gd}/{ak} f{fidx}: b_px={b_px} m_px={m_px} out_ratio={out_ratio:.3f}")
        bpy.data.images.remove(ib)
        bpy.data.images.remove(im)
    assert not mask_align_failures, f"Beauty-vs-mask misalignment ({len(mask_align_failures)}):\n" + "\n".join(mask_align_failures[:30])

print("SKELETON_AUDIT_JSON " + json.dumps(overall_report))
print("DEMO3D_SKELETON_RIG_PASS")

"""


def main() -> int:
    ap = argparse.ArgumentParser(description="Deep Blender biomechanical, BVH & pixel-alignment audit.")
    ap.add_argument("--skip-rendered-mask", action="store_true", help="Skip step 4 rendered WebP mask alignment during pre-render dev iteration.")
    ap.add_argument("--only", default="", help="Comma-separated archetype subset for fast dev iteration.")
    args = ap.parse_args()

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
        "4",
        "--python-expr",
        BLENDER_AUDIT_CODE,
        "--",
        str(ROOT),
        str(DEFAULT_BUNDLE),
    ]
    if args.skip_rendered_mask:
        cmd.append("--skip-rendered-mask")
    if args.only.strip():
        cmd.append(f"--only={args.only.strip()}")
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
