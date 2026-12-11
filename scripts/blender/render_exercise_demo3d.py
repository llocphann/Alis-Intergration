#!/usr/bin/env python3
"""Headless Blender 4.5+ 3D animated exercise demo renderer with optimized clay equipment.

Renders studio neutral-clay 3D exercise demos + matching lossless anatomical muscle-ID
mask passes (compatible with BodyMuscleTint.frag.qsb for dynamic live theme coloring),
calibrated 2D joint anchors, and motion vectors for all exercise archetypes.
"""
from __future__ import annotations

import argparse
from collections import Counter, deque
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

import gym_equipment_3d as eq  # noqa: E402
import exercise_poses_3d as poses  # noqa: E402
import human_skeleton_3d as sk  # noqa: E402
import render_body3d as rb  # noqa: E402

# Canonical muscle order identical to body3d/male.json & BodyMuscleTint.frag (1..17, 0=unmapped/equipment)
MASK_ORDER: list[str] = list(rb.MUSCLE_ID_RGB.keys())
MASK_INDEX_MAP: dict[str, int] = {name: i + 1 for i, name in enumerate(MASK_ORDER)}

# Legacy pilot bake colors (only used when --bake-muscles is passed for standalone pilot .webp)
PRIMARY_CLAY_RGB = (0.85, 0.42, 0.36)
SECONDARY_CLAY_RGB = (0.86, 0.64, 0.30)

# Complete 25-archetype 3D movement catalog matching ExerciseDemoEngine.js keys
# plus the 3 explicit pilot IDs.
EXERCISE_SPECS: dict[str, dict] = {
    "squat": {
        "name": "Squat",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 36.0,
        "camElDeg": 8.0,
        "orthoScale": 2.15,
        "aimZ": 0.86,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "bicep_curl": {
        "name": "Dumbbell Bicep Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 34.0,
        "camElDeg": 6.0,
        "orthoScale": 2.12,
        "aimZ": 0.90,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "lateral_raise": {
        "name": "Side Lateral Raise",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": [],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 22.0,
        "camElDeg": 6.0,
        "orthoScale": 2.25,
        "aimZ": 0.92,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "bench_press": {
        "name": "Barbell Bench Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "flat_bench_barbell",
        "ground": "bench_supine",
        "camAzDeg": 54.0,
        "camElDeg": 18.0,
        "orthoScale": 2.24,
        "aimZ": 0.68,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "incline_press": {
        "name": "Incline Dumbbell Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders", "triceps"],
        "prop": "incline_bench_dumbbells",
        "ground": "bench_incline",
        "camAzDeg": 48.0,
        "camElDeg": 14.0,
        "orthoScale": 2.34,
        "aimZ": 0.78,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "pushup": {
        "name": "Push-Ups",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders", "abdominals"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 58.0,
        "camElDeg": 16.0,
        "orthoScale": 2.18,
        "aimZ": 0.38,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "dip": {
        "name": "Parallel Bar Dips",
        "primaryMuscles": ["triceps", "chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "dip_bars",
        "ground": "dip_hands",
        "camAzDeg": 38.0,
        "camElDeg": 10.0,
        "orthoScale": 2.46,
        "aimZ": 1.06,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "chest_fly": {
        "name": "Dumbbell Chest Fly",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "flat_bench_dumbbells",
        "ground": "bench_supine",
        "camAzDeg": 42.0,
        "camElDeg": 24.0,
        "orthoScale": 2.48,
        "aimZ": 0.68,
        "previewFraction": 0.35,
        "motionArrowJoint": "hand.L",
    },
    "split_squat": {
        "name": "Dumbbell Split Squat",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 56.0,
        "camElDeg": 8.0,
        "orthoScale": 2.15,
        "aimZ": 0.84,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "hinge_rdl": {
        "name": "Romanian Deadlift",
        "primaryMuscles": ["hamstrings", "glutes"],
        "secondaryMuscles": ["lower back"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 52.0,
        "camElDeg": 8.0,
        "orthoScale": 2.22,
        "aimZ": 0.86,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "hip_thrust": {
        "name": "Barbell Hip Thrust",
        "primaryMuscles": ["glutes"],
        "secondaryMuscles": ["hamstrings", "quadriceps"],
        "prop": "flat_bench_hip_barbell",
        "ground": "bench_hip_thrust",
        "camAzDeg": 62.0,
        "camElDeg": 14.0,
        "orthoScale": 2.62,
        "aimY": -0.10,
        "aimZ": 0.44,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "leg_curl_nordic": {
        "name": "Nordic Hamstring Curl",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["glutes", "calves"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 12.0,
        "orthoScale": 2.05,
        "aimZ": 0.56,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "calf_raise": {
        "name": "Standing Calf Raise",
        "primaryMuscles": ["calves"],
        "secondaryMuscles": [],
        "prop": "calf_block_dumbbells",
        "ground": "calf_block",
        "camAzDeg": 54.0,
        "camElDeg": 6.0,
        "orthoScale": 2.18,
        "aimZ": 0.94,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "pullup_lat": {
        "name": "Pull-Ups",
        "primaryMuscles": ["lats"],
        "secondaryMuscles": ["biceps", "middle back"],
        "prop": "pullup_station",
        "ground": "bar_hands",
        "camAzDeg": 30.0,
        "camElDeg": 6.0,
        "orthoScale": 2.74,
        "aimZ": 1.18,
        "previewFraction": 0.45,
        "motionArrowJoint": "chest",
    },
    "row_bent": {
        "name": "Barbell Bent-Over Row",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "lower back"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 52.0,
        "camElDeg": 12.0,
        "orthoScale": 2.22,
        "aimZ": 0.84,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "face_pull": {
        "name": "Cable Face Pull",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["middle back", "traps"],
        "prop": "cable_face_pull",
        "ground": "feet",
        "camAzDeg": -22.0,
        "camElDeg": 10.0,
        "orthoScale": 2.66,
        "aimZ": 1.12,
        "aimX": -0.28,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "overhead_press": {
        "name": "Overhead Barbell Press",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["triceps"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 34.0,
        "camElDeg": 6.0,
        "orthoScale": 2.68,
        "aimZ": 1.21,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "tricep_pushdown": {
        "name": "Cable Triceps Pushdown",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "cable_pushdown",
        "ground": "feet",
        "camAzDeg": -38.0,
        "camElDeg": 8.0,
        "orthoScale": 2.48,
        "aimZ": 1.08,
        "aimX": -0.24,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "plank_hold": {
        "name": "Forearm Plank",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["shoulders", "glutes"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 60.0,
        "camElDeg": 15.0,
        "orthoScale": 2.16,
        "aimZ": 0.36,
        "previewFraction": 0.35,
        "motionArrowJoint": "hip",
    },
    "leg_raise_dragon": {
        "name": "Hanging Leg Raise",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["forearms", "quadriceps"],
        "prop": "pullup_station",
        "ground": "bar_hands",
        "camAzDeg": 48.0,
        "camElDeg": 8.0,
        "orthoScale": 2.74,
        "aimZ": 1.18,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "woodchopper": {
        "name": "Cable Woodchopper",
        "primaryMuscles": ["obliques", "abdominals"],
        "secondaryMuscles": ["shoulders"],
        "prop": "cable_woodchopper",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 8.0,
        "orthoScale": 2.68,
        "aimZ": 1.14,
        "aimX": -0.28,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "ab_wheel": {
        "name": "Ab Wheel Rollout",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["lats", "shoulders"],
        "prop": "gym_mat_ab_wheel",
        "ground": "mat_knees",
        "camAzDeg": 60.0,
        "camElDeg": 14.0,
        "orthoScale": 2.62,
        "aimY": -0.40,
        "aimZ": 0.44,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "dead_hang": {
        "name": "Dead Hang",
        "primaryMuscles": ["forearms", "lats"],
        "secondaryMuscles": ["shoulders"],
        "prop": "pullup_station",
        "ground": "bar_hands",
        "camAzDeg": 28.0,
        "camElDeg": 6.0,
        "orthoScale": 2.74,
        "aimZ": 1.18,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "cardio_run_cycle": {
        "name": "Running Stride",
        "primaryMuscles": ["quadriceps", "calves"],
        "secondaryMuscles": ["hamstrings", "glutes"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.15,
        "aimZ": 0.90,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
    "mobility_stretch": {
        "name": "Thoracic & Hip Mobility",
        "primaryMuscles": ["hamstrings", "lower back"],
        "secondaryMuscles": ["glutes", "shoulders"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 46.0,
        "camElDeg": 14.0,
        "orthoScale": 2.12,
        "aimZ": 0.56,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "lat_pulldown": {
        "name": "Wide-Grip Lat Pulldown",
        "primaryMuscles": ["lats", "middle back"],
        "secondaryMuscles": ["biceps", "shoulders"],
        "prop": "lat_pulldown",
        "ground": "floor",
        "camAzDeg": 38.0,
        "camElDeg": 10.0,
        "orthoScale": 2.38,
        "aimZ": 1.12,
        "previewFraction": 0.50,
        "motionArrowJoint": "elbow.L",
    },
    "seated_cable_row": {
        "name": "Seated Cable Row",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "shoulders", "lower back"],
        "prop": "seated_cable_row",
        "ground": "floor",
        "camAzDeg": 28.0,
        "camElDeg": 12.0,
        "orthoScale": 2.36,
        "aimZ": 0.72,
        "previewFraction": 0.50,
        "motionArrowJoint": "elbow.L",
    },
    "deadlift": {
        "name": "Conventional Barbell Deadlift",
        "primaryMuscles": ["lower back", "hamstrings", "glutes"],
        "secondaryMuscles": ["quadriceps", "traps", "forearms"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 48.0,
        "camElDeg": 10.0,
        "orthoScale": 2.18,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "shrug": {
        "name": "Barbell Shrug",
        "primaryMuscles": ["traps"],
        "secondaryMuscles": ["forearms", "shoulders"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 32.0,
        "camElDeg": 12.0,
        "orthoScale": 2.02,
        "aimZ": 1.02,
        "previewFraction": 0.50,
        "motionArrowJoint": "shoulder.L",
    },
    "skull_crusher": {
        "name": "Lying Barbell Skull Crusher",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["forearms", "shoulders"],
        "prop": "flat_bench_barbell",
        "ground": "floor",
        "camAzDeg": 72.0,
        "camElDeg": 18.0,
        "orthoScale": 2.12,
        "aimZ": 0.68,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "kettlebell_swing": {
        "name": "Kettlebell Swing",
        "primaryMuscles": ["glutes", "hamstrings"],
        "secondaryMuscles": ["lower back", "shoulders", "abdominals"],
        "prop": "kettlebell",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 10.0,
        "orthoScale": 2.18,
        "aimZ": 0.92,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "crunch_situp": {
        "name": "Floor Crunch",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": [],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 68.0,
        "camElDeg": 16.0,
        "orthoScale": 2.00,
        "aimZ": 0.34,
        "previewFraction": 0.50,
        "motionArrowJoint": "head",
    },
    "inverted_row": {
        "name": "Inverted Body Row",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "forearms", "shoulders"],
        "prop": "inverted_row",
        "ground": "floor",
        "camAzDeg": 74.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimZ": 0.54,
        "previewFraction": 0.50,
        "motionArrowJoint": "chest",
    },
    "pistol_squat": {
        "name": "Single-Leg Pistol Squat",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings", "calves", "abdominals"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 54.0,
        "camElDeg": 10.0,
        "orthoScale": 2.08,
        "aimZ": 0.84,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "handstand_pushup": {
        "name": "Handstand Push-Up",
        "primaryMuscles": ["shoulders", "triceps"],
        "secondaryMuscles": ["chest", "traps", "abdominals"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 46.0,
        "camElDeg": 8.0,
        "orthoScale": 2.42,
        "aimZ": 1.02,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "l_sit": {
        "name": "Parallel Bar L-Sit Hold",
        "primaryMuscles": ["abdominals", "quadriceps"],
        "secondaryMuscles": ["shoulders", "triceps", "forearms"],
        "prop": "dip_bars",
        "ground": "floor",
        "camAzDeg": 52.0,
        "camElDeg": 12.0,
        "orthoScale": 2.32,
        "aimZ": 1.14,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "one_arm_dumbbell_row": {
        "name": "One-Arm Dumbbell Row",
        "primaryMuscles": ["lats", "middle back"],
        "secondaryMuscles": ["biceps", "shoulders", "forearms"],
        "prop": "flat_bench_dumbbell_left",
        "ground": "floor",
        "camAzDeg": 52.0,
        "camElDeg": 14.0,
        "orthoScale": 2.15,
        "aimZ": 0.62,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "barbell_squat": {
        "name": "Barbell Back Squat",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings", "lower back"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 42.0,
        "camElDeg": 10.0,
        "orthoScale": 2.28,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "goblet_squat": {
        "name": "Goblet Squat",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings", "abdominals"],
        "prop": "single_dumbbell",
        "ground": "feet",
        "camAzDeg": 36.0,
        "camElDeg": 10.0,
        "orthoScale": 2.15,
        "aimZ": 0.86,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "dumbbell_bench_press": {
        "name": "Dumbbell Bench Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "flat_bench_dumbbells",
        "ground": "bench_supine",
        "camAzDeg": 52.0,
        "camElDeg": 20.0,
        "orthoScale": 2.24,
        "aimZ": 0.68,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_shoulder_press": {
        "name": "Dumbbell Shoulder Press",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["triceps"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 30.0,
        "camElDeg": 8.0,
        "orthoScale": 2.58,
        "aimZ": 1.18,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "barbell_curl": {
        "name": "Barbell Bicep Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 38.0,
        "camElDeg": 8.0,
        "orthoScale": 2.24,
        "aimZ": 0.90,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_row_bent": {
        "name": "Bent-Over Dumbbell Row",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "lower back"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 54.0,
        "camElDeg": 12.0,
        "orthoScale": 2.12,
        "aimZ": 0.82,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "rear_delt_fly": {
        "name": "Bent-Over Rear Delt Fly",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["middle back", "traps"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 128.0,
        "camElDeg": 16.0,
        "orthoScale": 2.28,
        "aimZ": 0.84,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "overhead_tricep_extension": {
        "name": "Overhead Triceps Extension",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["shoulders"],
        "prop": "single_dumbbell",
        "ground": "feet",
        "camAzDeg": 132.0,
        "camElDeg": 10.0,
        "orthoScale": 2.62,
        "verticalFill": 0.80,
        "aimZ": 1.12,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "tricep_kickback": {
        "name": "Dumbbell Tricep Kickback",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["shoulders"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 66.0,
        "camElDeg": 10.0,
        "orthoScale": 2.12,
        "aimZ": 0.82,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "front_raise": {
        "name": "Dumbbell Front Raise",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["chest"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 52.0,
        "camElDeg": 8.0,
        "orthoScale": 2.22,
        "aimZ": 0.92,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_pullover": {
        "name": "Dumbbell Pullover",
        "primaryMuscles": ["lats", "chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "flat_bench_single_dumbbell",
        "ground": "bench_supine",
        "camAzDeg": 64.0,
        "camElDeg": 18.0,
        "orthoScale": 2.28,
        "aimZ": 0.66,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    # =========================================================================
    # Expanded 48 Biomechanical Specialist Archetypes (49..96)
    # =========================================================================
    "incline_barbell_press": {
        "name": "Incline Barbell Bench Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders", "triceps"],
        "prop": "incline_bench_barbell",
        "ground": "bench_incline",
        "camAzDeg": 48.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimZ": 0.80,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "decline_bench_press": {
        "name": "Decline Barbell Bench Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "decline_bench_barbell",
        "ground": "bench_decline",
        "camAzDeg": 54.0,
        "camElDeg": 16.0,
        "orthoScale": 2.30,
        "aimZ": 0.64,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "cable_crossover": {
        "name": "Cable Crossover",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "dual_cable_crossover",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 10.0,
        "orthoScale": 2.65,
        "aimZ": 1.05,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "pec_deck_fly": {
        "name": "Pec Deck Butterfly Fly",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "pec_deck_machine",
        "ground": "seated",
        "camAzDeg": 32.0,
        "camElDeg": 12.0,
        "orthoScale": 2.48,
        "aimZ": 0.96,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "cable_chest_press": {
        "name": "Standing Cable Chest Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "dual_cable_chest_press",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 10.0,
        "orthoScale": 2.58,
        "aimZ": 1.02,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "floor_press": {
        "name": "Barbell Floor Press",
        "primaryMuscles": ["chest", "triceps"],
        "secondaryMuscles": ["shoulders"],
        "prop": "gym_mat_barbell",
        "ground": "mat",
        "camAzDeg": 54.0,
        "camElDeg": 20.0,
        "orthoScale": 2.26,
        "aimZ": 0.42,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "straight_arm_pulldown": {
        "name": "Straight-Arm Lat Pulldown",
        "primaryMuscles": ["lats"],
        "secondaryMuscles": ["triceps", "abdominals"],
        "prop": "cable_high_bar",
        "ground": "feet",
        "camAzDeg": -42.0,
        "camElDeg": 10.0,
        "orthoScale": 2.52,
        "aimZ": 1.06,
        "aimX": -0.22,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "chest_supported_row": {
        "name": "Chest-Supported Incline Row",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "shoulders"],
        "prop": "incline_bench_dumbbells",
        "ground": "bench_incline",
        "camAzDeg": 118.0,
        "camElDeg": 16.0,
        "orthoScale": 2.24,
        "aimZ": 0.72,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "back_extension": {
        "name": "45-Degree Back Extension",
        "primaryMuscles": ["lower back"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "hyperextension_bench",
        "ground": "hyperextension",
        "camAzDeg": 66.0,
        "camElDeg": 10.0,
        "orthoScale": 2.18,
        "aimZ": 0.72,
        "previewFraction": 0.45,
        "motionArrowJoint": "chest",
    },
    "upright_row": {
        "name": "Upright Barbell Row",
        "primaryMuscles": ["shoulders", "traps"],
        "secondaryMuscles": ["biceps"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 28.0,
        "camElDeg": 6.0,
        "orthoScale": 2.24,
        "aimZ": 0.92,
        "previewFraction": 0.45,
        "motionArrowJoint": "elbow.L",
    },
    "seated_dumbbell_press": {
        "name": "Seated Dumbbell Shoulder Press",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["triceps"],
        "prop": "upright_bench_dumbbells",
        "ground": "seated",
        "camAzDeg": 34.0,
        "camElDeg": 10.0,
        "orthoScale": 2.28,
        "aimZ": 0.96,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "landmine_press": {
        "name": "Landmine Press",
        "primaryMuscles": ["shoulders", "chest"],
        "secondaryMuscles": ["triceps", "abdominals"],
        "prop": "landmine_bar",
        "ground": "feet",
        "camAzDeg": 60.0,
        "camElDeg": 10.0,
        "orthoScale": 2.64,
        "aimZ": 1.08,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "external_rotation": {
        "name": "Cable External Rotation",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["middle back"],
        "prop": "cable_mid_single",
        "ground": "feet",
        "camAzDeg": 26.0,
        "camElDeg": 8.0,
        "orthoScale": 2.38,
        "verticalFill": 0.88,
        "aimZ": 1.04,
        "aimX": -0.20,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "neck_resistance": {
        "name": "Seated Neck Resistance",
        "primaryMuscles": ["neck"],
        "secondaryMuscles": ["traps"],
        "prop": "flat_bench",
        "ground": "seated",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 1.98,
        "aimZ": 0.86,
        "previewFraction": 0.45,
        "motionArrowJoint": "head",
    },
    "hammer_curl": {
        "name": "Dumbbell Hammer Curl",
        "primaryMuscles": ["biceps", "forearms"],
        "secondaryMuscles": [],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 36.0,
        "camElDeg": 6.0,
        "orthoScale": 2.12,
        "aimZ": 0.90,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "preacher_curl": {
        "name": "Preacher Barbell Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "preacher_bench_barbell",
        "ground": "seated",
        "camAzDeg": 54.0,
        "camElDeg": 12.0,
        "orthoScale": 2.10,
        "aimZ": 0.78,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "cable_bicep_curl": {
        "name": "Standing Cable Bicep Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "cable_low_bar",
        "ground": "feet",
        "camAzDeg": -46.0,
        "camElDeg": 8.0,
        "orthoScale": 2.44,
        "aimZ": 0.98,
        "aimX": -0.20,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "wrist_curl": {
        "name": "Seated Barbell Wrist Curl",
        "primaryMuscles": ["forearms"],
        "secondaryMuscles": [],
        "prop": "flat_bench_barbell",
        "ground": "seated",
        "camAzDeg": 60.0,
        "camElDeg": 12.0,
        "orthoScale": 1.98,
        "verticalFill": 0.88,
        "aimZ": 0.72,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "leg_press": {
        "name": "45-Degree Sled Leg Press",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "leg_press_machine",
        "ground": "seated",
        "camAzDeg": 68.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimZ": 0.72,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "leg_extension": {
        "name": "Seated Leg Extension",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": [],
        "prop": "leg_extension_machine",
        "ground": "seated",
        "camAzDeg": 62.0,
        "camElDeg": 12.0,
        "orthoScale": 2.34,
        "aimZ": 0.82,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "lying_leg_curl": {
        "name": "Lying Machine Leg Curl",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["calves"],
        "prop": "lying_leg_curl_machine",
        "ground": "prone",
        "camAzDeg": 68.0,
        "camElDeg": 14.0,
        "orthoScale": 2.16,
        "aimZ": 0.62,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "seated_leg_curl": {
        "name": "Seated Machine Leg Curl",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["calves"],
        "prop": "seated_leg_curl_machine",
        "ground": "seated",
        "camAzDeg": 62.0,
        "camElDeg": 12.0,
        "orthoScale": 2.34,
        "aimZ": 0.82,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "front_squat": {
        "name": "Barbell Front Squat",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "abdominals"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 8.0,
        "orthoScale": 2.26,
        "aimZ": 0.88,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "good_morning": {
        "name": "Barbell Good Morning",
        "primaryMuscles": ["hamstrings", "lower back"],
        "secondaryMuscles": ["glutes"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.24,
        "aimZ": 0.88,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "glute_kickback": {
        "name": "Glute Kickback",
        "primaryMuscles": ["glutes"],
        "secondaryMuscles": ["hamstrings"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 66.0,
        "camElDeg": 14.0,
        "orthoScale": 2.12,
        "aimZ": 0.46,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "seated_calf_raise": {
        "name": "Seated Calf Raise",
        "primaryMuscles": ["calves"],
        "secondaryMuscles": [],
        "prop": "seated_calf_bench",
        "ground": "seated",
        "camAzDeg": 56.0,
        "camElDeg": 12.0,
        "orthoScale": 2.08,
        "aimZ": 0.68,
        "previewFraction": 0.45,
        "motionArrowJoint": "knee.L",
    },
    "hip_abduction_adduction": {
        "name": "Seated Hip Abductor / Adductor",
        "primaryMuscles": ["abductors", "adductors"],
        "secondaryMuscles": ["glutes"],
        "prop": "seated_hip_machine",
        "ground": "seated",
        "camAzDeg": 24.0,
        "camElDeg": 16.0,
        "orthoScale": 2.18,
        "aimZ": 0.72,
        "previewFraction": 0.50,
        "motionArrowJoint": "knee.L",
    },
    "step_up": {
        "name": "Dumbbell Box Step-Up",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings", "calves"],
        "prop": "plyo_box_dumbbells",
        "ground": "feet",
        "camAzDeg": 64.0,
        "camElDeg": 12.0,
        "orthoScale": 2.48,
        "aimZ": 1.06,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "olympic_clean": {
        "name": "Barbell Power Clean",
        "primaryMuscles": ["hamstrings", "quadriceps"],
        "secondaryMuscles": ["glutes", "traps", "shoulders"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 8.0,
        "orthoScale": 2.34,
        "aimZ": 0.90,
        "previewFraction": 0.48,
        "motionArrowJoint": "hand.L",
    },
    "olympic_snatch": {
        "name": "Barbell Power Snatch",
        "primaryMuscles": ["quadriceps", "hamstrings", "shoulders"],
        "secondaryMuscles": ["glutes", "traps"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 38.0,
        "camElDeg": 8.0,
        "orthoScale": 2.52,
        "aimZ": 1.08,
        "previewFraction": 0.55,
        "motionArrowJoint": "hand.L",
    },
    "farmers_walk": {
        "name": "Farmer's Walk",
        "primaryMuscles": ["forearms", "traps"],
        "secondaryMuscles": ["abdominals", "quadriceps"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 8.0,
        "orthoScale": 2.18,
        "aimZ": 0.90,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "sled_push_drag": {
        "name": "Prowler Sled Push",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["calves", "abdominals"],
        "prop": "prowler_sled",
        "ground": "feet",
        "camAzDeg": 62.0,
        "camElDeg": 12.0,
        "orthoScale": 2.48,
        "aimZ": 0.74,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "cable_crunch": {
        "name": "Kneeling Cable Crunch",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["obliques"],
        "prop": "cable_high_rope_mat",
        "ground": "mat",
        "camAzDeg": -14.0,
        "camElDeg": 12.0,
        "orthoScale": 2.58,
        "aimZ": 0.90,
        "aimX": -0.12,
        "previewFraction": 0.45,
        "motionArrowJoint": "head",
    },
    "lying_leg_raise": {
        "name": "Lying Straight-Leg Raise",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["quadriceps"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 66.0,
        "camElDeg": 18.0,
        "orthoScale": 2.12,
        "aimZ": 0.44,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "bicycle_crunch": {
        "name": "Air Bike / Bicycle Crunch",
        "primaryMuscles": ["abdominals", "obliques"],
        "secondaryMuscles": [],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 54.0,
        "camElDeg": 24.0,
        "orthoScale": 2.04,
        "aimZ": 0.36,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
    "side_plank": {
        "name": "Side Plank / Side Bridge",
        "primaryMuscles": ["obliques", "abdominals"],
        "secondaryMuscles": ["shoulders", "abductors"],
        "prop": "gym_mat_x",
        "ground": "mat",
        "camAzDeg": 22.0,
        "camElDeg": 14.0,
        "orthoScale": 2.26,
        "aimZ": 0.54,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "dead_bug_bird_dog": {
        "name": "Dead Bug Core Stability",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["lower back"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 62.0,
        "camElDeg": 20.0,
        "orthoScale": 2.12,
        "aimZ": 0.42,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "russian_twist": {
        "name": "Seated Russian Twist",
        "primaryMuscles": ["abdominals", "obliques"],
        "secondaryMuscles": [],
        "prop": "gym_mat_medball",
        "ground": "mat",
        "camAzDeg": 34.0,
        "camElDeg": 20.0,
        "orthoScale": 1.98,
        "aimZ": 0.48,
        "previewFraction": 0.25,
        "motionArrowJoint": "hand.L",
    },
    "side_bend": {
        "name": "Dumbbell Side Bend",
        "primaryMuscles": ["obliques"],
        "secondaryMuscles": ["abdominals"],
        "prop": "dumbbell_left",
        "ground": "feet",
        "camAzDeg": 22.0,
        "camElDeg": 6.0,
        "orthoScale": 2.14,
        "aimZ": 0.90,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "stationary_bike": {
        "name": "Stationary Cycling",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["calves", "hamstrings"],
        "prop": "stationary_bike",
        "ground": "seated",
        "camAzDeg": 62.0,
        "camElDeg": 12.0,
        "orthoScale": 2.20,
        "aimZ": 0.86,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "box_jump": {
        "name": "Plyometric Box Jump",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["calves", "hamstrings"],
        "prop": "plyo_box",
        "ground": "feet",
        "camAzDeg": 80.0,
        "camElDeg": 12.0,
        "orthoScale": 2.66,
        "aimZ": 1.08,
        "previewFraction": 0.25,
        "motionArrowJoint": "hip",
    },
    "burpee_climber": {
        "name": "Mountain Climbers",
        "primaryMuscles": ["abdominals", "quadriceps"],
        "secondaryMuscles": ["shoulders", "chest"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 62.0,
        "camElDeg": 16.0,
        "orthoScale": 2.14,
        "aimZ": 0.42,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
    "jump_rope": {
        "name": "Jump Rope Skipping",
        "primaryMuscles": ["calves", "quadriceps"],
        "secondaryMuscles": ["shoulders", "forearms"],
        "prop": "jump_rope",
        "ground": "feet",
        "camAzDeg": 46.0,
        "camElDeg": 8.0,
        "orthoScale": 2.48,
        "aimZ": 1.00,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "med_ball_slam": {
        "name": "Medicine Ball Overhead Slam",
        "primaryMuscles": ["abdominals", "lats"],
        "secondaryMuscles": ["shoulders", "quadriceps"],
        "prop": "medicine_ball",
        "ground": "feet",
        "camAzDeg": 48.0,
        "camElDeg": 8.0,
        "orthoScale": 2.48,
        "aimZ": 1.06,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "foam_roll_smr": {
        "name": "Foam Roller Myofascial Release",
        "primaryMuscles": ["hamstrings", "glutes"],
        "secondaryMuscles": ["quadriceps", "calves"],
        "prop": "foam_roller_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 18.0,
        "orthoScale": 2.08,
        "aimZ": 0.42,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "stretch_upper_body": {
        "name": "Upper Body Mobility Stretch",
        "primaryMuscles": ["chest", "shoulders"],
        "secondaryMuscles": ["lats", "triceps"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 26.0,
        "camElDeg": 6.0,
        "orthoScale": 2.22,
        "aimZ": 0.92,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "stretch_hamstring_fold": {
        "name": "Seated Hamstring & Calf Stretch",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["calves", "lower back"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 16.0,
        "orthoScale": 1.98,
        "aimZ": 0.46,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "stretch_floor_spine": {
        "name": "Floor Spine & Child's Pose Stretch",
        "primaryMuscles": ["lower back", "lats"],
        "secondaryMuscles": ["shoulders", "glutes"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 16.0,
        "orthoScale": 2.02,
        "aimZ": 0.42,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "ball_leg_curl": {
        "name": "Stability Ball Leg Curl",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["glutes", "calves"],
        "prop": "gym_mat_exercise_ball",
        "ground": "mat",
        "camAzDeg": 66.0,
        "camElDeg": 16.0,
        "orthoScale": 2.26,
        "aimZ": 0.42,
        "previewFraction": 0.45,
        "motionArrowJoint": "knee.L",
    },
    # Tier 1-3 new biomechanical archetypes (98..119)
    "band_pull_apart": {
        "name": "Band Pull-Apart",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["middle back", "traps"],
        "prop": "resistance_band",
        "ground": "feet",
        "camAzDeg": 32.0,
        "camElDeg": 10.0,
        "orthoScale": 2.28,
        "aimZ": 0.96,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "support_leg_raise": {
        "name": "Parallel Bar Straight-Leg Raise",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["quadriceps", "obliques"],
        "prop": "dip_bars",
        "ground": "bars",
        "camAzDeg": 62.0,
        "camElDeg": 10.0,
        "orthoScale": 2.38,
        "aimZ": 0.96,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "pike_pushup": {
        "name": "Pike Push-Up",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["triceps", "chest"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 14.0,
        "orthoScale": 2.15,
        "aimZ": 0.46,
        "previewFraction": 0.45,
        "motionArrowJoint": "head",
    },
    "plank_pull_through": {
        "name": "Plank Dumbbell Pull-Through",
        "primaryMuscles": ["abdominals", "obliques"],
        "secondaryMuscles": ["shoulders", "lats"],
        "prop": "gym_mat_single_dumbbell",
        "ground": "mat",
        "camAzDeg": 32.0,
        "camElDeg": 22.0,
        "orthoScale": 2.15,
        "aimZ": 0.42,
        "previewFraction": 0.35,
        "motionArrowJoint": "hand.L",
    },
    "hollow_body_hold": {
        "name": "Hollow Body Hold",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["obliques", "quadriceps"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 72.0,
        "camElDeg": 14.0,
        "orthoScale": 2.28,
        "aimZ": 0.30,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "suitcase_carry": {
        "name": "Single-Arm Suitcase Carry",
        "primaryMuscles": ["obliques", "forearms"],
        "secondaryMuscles": ["traps", "abdominals"],
        "prop": "dumbbell_left",
        "ground": "feet",
        "camAzDeg": 34.0,
        "camElDeg": 8.0,
        "orthoScale": 2.18,
        "aimZ": 0.90,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "glute_bridge": {
        "name": "Supine Glute Bridge",
        "primaryMuscles": ["glutes"],
        "secondaryMuscles": ["hamstrings", "lower back"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 68.0,
        "camElDeg": 14.0,
        "orthoScale": 2.14,
        "aimZ": 0.36,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "bird_dog": {
        "name": "Quadruped Bird Dog",
        "primaryMuscles": ["lower back", "abdominals"],
        "secondaryMuscles": ["glutes", "shoulders"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 58.0,
        "camElDeg": 14.0,
        "orthoScale": 2.18,
        "aimZ": 0.44,
        "previewFraction": 0.25,
        "motionArrowJoint": "hand.L",
    },
    "prone_superman": {
        "name": "Prone Floor Superman",
        "primaryMuscles": ["lower back"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 68.0,
        "camElDeg": 14.0,
        "orthoScale": 2.28,
        "aimZ": 0.30,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "standing_hip_abduction": {
        "name": "Standing Leg Hip Abduction",
        "primaryMuscles": ["abductors", "glutes"],
        "secondaryMuscles": ["adductors"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 8.0,
        "orthoScale": 2.24,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "standing_calf_wall_stretch": {
        "name": "Standing Wall Calf Stretch",
        "primaryMuscles": ["calves"],
        "secondaryMuscles": ["hamstrings"],
        "prop": "wall_panel",
        "ground": "feet",
        "camAzDeg": 74.0,
        "camElDeg": 10.0,
        "orthoScale": 2.24,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "stretch_supine_floor": {
        "name": "Supine Floor Leg & Hamstring Stretch",
        "primaryMuscles": ["hamstrings", "glutes"],
        "secondaryMuscles": ["lower back", "adductors"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 68.0,
        "camElDeg": 16.0,
        "orthoScale": 2.22,
        "aimZ": 0.42,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "stretch_prone_quad": {
        "name": "Prone Floor Quadriceps Stretch",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": -68.0,
        "camElDeg": 16.0,
        "orthoScale": 2.22,
        "aimZ": 0.36,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.R",
    },
    "stretch_seated_hip": {
        "name": "Seated 90-90 Hip Switch",
        "primaryMuscles": ["glutes", "abductors"],
        "secondaryMuscles": ["adductors"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 28.0,
        "camElDeg": 26.0,
        "orthoScale": 2.12,
        "aimZ": 0.36,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
    "foam_roll_back_quad": {
        "name": "Thoracic Back Foam Roll SMR",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["lower back", "traps"],
        "prop": "foam_roller_mat",
        "ground": "mat",
        "camAzDeg": 66.0,
        "camElDeg": 16.0,
        "orthoScale": 2.16,
        "aimZ": 0.34,
        "previewFraction": 0.50,
        "motionArrowJoint": "chest",
    },
    "reverse_pec_deck": {
        "name": "Reverse Machine Pec-Deck Fly",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["middle back", "traps"],
        "prop": "pec_deck_machine",
        "ground": "seated",
        "camAzDeg": 42.0,
        "camElDeg": 18.0,
        "orthoScale": 2.46,
        "aimZ": 0.96,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "dragon_flag": {
        "name": "Supine Bench Dragon Flag",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["obliques", "lower back"],
        "prop": "flat_bench",
        "ground": "bench_supine",
        "camAzDeg": 68.0,
        "camElDeg": 14.0,
        "orthoScale": 2.52,
        "aimZ": 0.82,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "bench_dip": {
        "name": "Bench Triceps Dip",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["chest", "shoulders"],
        "prop": "flat_bench_transverse",
        "ground": "bench",
        "camAzDeg": 58.0,
        "camElDeg": 12.0,
        "orthoScale": 2.18,
        "aimZ": 0.54,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "single_leg_rdl": {
        "name": "Single-Leg Dumbbell RDL",
        "primaryMuscles": ["hamstrings", "glutes"],
        "secondaryMuscles": ["lower back"],
        "prop": "dumbbell_left",
        "ground": "feet",
        "camAzDeg": 64.0,
        "camElDeg": 10.0,
        "orthoScale": 2.24,
        "aimZ": 0.78,
        "previewFraction": 0.50,
        "motionArrowJoint": "chest",
    },
    "med_ball_chest_pass": {
        "name": "Medicine Ball Chest Pass",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "medicine_ball",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 10.0,
        "orthoScale": 2.18,
        "aimZ": 0.92,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "incline_dumbbell_curl": {
        "name": "Incline Dumbbell Bicep Curl",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "incline_bench_dumbbells",
        "ground": "bench_incline",
        "camAzDeg": 54.0,
        "camElDeg": 14.0,
        "orthoScale": 2.22,
        "aimZ": 0.72,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "cossack_squat": {
        "name": "Cossack Lateral Squat",
        "primaryMuscles": ["quadriceps", "adductors"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 12.0,
        "orthoScale": 2.24,
        "aimZ": 0.78,
        "previewFraction": 0.25,
        "motionArrowJoint": "hip",
    },
    "dumbbell_dead_bug": {
        "name": "Dumbbell Dead Bug",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["obliques", "shoulders", "lower back"],
        "prop": "gym_mat_dumbbells",
        "ground": "mat",
        "camAzDeg": 58.0,
        "camElDeg": 18.0,
        "orthoScale": 2.38,
        "aimZ": 0.36,
        "previewFraction": 0.25,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_rdl": {
        "name": "Dumbbell Romanian Deadlift",
        "primaryMuscles": ["hamstrings", "glutes"],
        "secondaryMuscles": ["lower back"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 52.0,
        "camElDeg": 8.0,
        "orthoScale": 2.22,
        "aimZ": 0.86,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "bulgarian_split_squat": {
        "name": "Bulgarian Split Squat",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings"],
        "prop": "flat_bench_rear_dumbbells",
        "ground": "feet",
        "camAzDeg": 62.0,
        "camElDeg": 10.0,
        "orthoScale": 2.38,
        "aimY": 0.08,
        "aimZ": 0.82,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "single_leg_glute_bridge": {
        "name": "Single-Leg Glute Bridge",
        "primaryMuscles": ["glutes"],
        "secondaryMuscles": ["hamstrings", "abdominals"],
        "prop": "gym_mat",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 14.0,
        "orthoScale": 2.26,
        "aimZ": 0.44,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "single_leg_calf_raise": {
        "name": "Single-Leg Standing Calf Raise",
        "primaryMuscles": ["calves"],
        "secondaryMuscles": [],
        "prop": "calf_block_dumbbell_left",
        "ground": "calf_block",
        "camAzDeg": 58.0,
        "camElDeg": 6.0,
        "orthoScale": 2.20,
        "aimZ": 0.94,
        "previewFraction": 0.45,
        "motionArrowJoint": "foot.L",
    },
    "deficit_parallettes_pushup": {
        "name": "Deficit Parallettes Push-Up",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders", "abdominals"],
        "prop": "gym_mat_low_parallettes",
        "ground": "mat",
        "camAzDeg": 56.0,
        "camElDeg": 16.0,
        "orthoScale": 2.22,
        "aimZ": 0.40,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "band_leg_curl": {
        "name": "Prone Band Leg Curl",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["glutes", "calves"],
        "prop": "gym_mat_ankle_band",
        "ground": "mat",
        "camAzDeg": 64.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimY": 0.14,
        "aimZ": 0.36,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    # Wave B — 33 Multi-Variant Specialist Archetypes (127..159 -> 20 packed 8-slot atlases)
    "hip_adduction": {
        "name": "Seated Hip Adduction",
        "primaryMuscles": ["adductors"],
        "secondaryMuscles": ["glutes"],
        "prop": "seated_hip_machine",
        "ground": "floor",
        "camAzDeg": 24.0,
        "camElDeg": 16.0,
        "orthoScale": 2.18,
        "aimZ": 0.64,
        "previewFraction": 0.50,
        "motionArrowJoint": "knee.L",
    },
    "standing_hip_adduction": {
        "name": "Standing Hip Adduction",
        "primaryMuscles": ["adductors"],
        "secondaryMuscles": ["glutes", "abdominals"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 22.0,
        "camElDeg": 10.0,
        "orthoScale": 2.26,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "internal_rotation": {
        "name": "Cable Internal Rotation",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["chest"],
        "prop": "cable_mid_single",
        "ground": "feet",
        "camAzDeg": 28.0,
        "camElDeg": 10.0,
        "orthoScale": 2.34,
        "aimZ": 1.06,
        "aimX": -0.22,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.R",
    },
    "low_cable_crossover": {
        "name": "Low-to-High Cable Fly",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "dual_cable_low_crossover",
        "ground": "feet",
        "camAzDeg": 26.0,
        "camElDeg": 12.0,
        "orthoScale": 2.68,
        "aimZ": 1.04,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "cable_lift_low_to_high": {
        "name": "Low-to-High Cable Lift",
        "primaryMuscles": ["obliques", "abdominals"],
        "secondaryMuscles": ["shoulders", "glutes"],
        "prop": "cable_low_lift",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 8.0,
        "orthoScale": 2.68,
        "aimZ": 1.12,
        "aimX": -0.28,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "pallof_press": {
        "name": "Cable Pallof Press",
        "primaryMuscles": ["obliques", "abdominals"],
        "secondaryMuscles": ["shoulders"],
        "prop": "cable_mid_single",
        "ground": "feet",
        "camAzDeg": 28.0,
        "camElDeg": 10.0,
        "orthoScale": 2.48,
        "aimZ": 1.04,
        "aimX": -0.22,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "reverse_wrist_curl": {
        "name": "Reverse Barbell Wrist Curl",
        "primaryMuscles": ["forearms"],
        "secondaryMuscles": [],
        "prop": "flat_bench_barbell",
        "ground": "floor",
        "camAzDeg": 48.0,
        "camElDeg": 16.0,
        "orthoScale": 1.98,
        "aimZ": 0.68,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "tibialis_raise": {
        "name": "Wall Tibialis Raise",
        "primaryMuscles": ["calves"],
        "secondaryMuscles": ["quadriceps"],
        "prop": "wall_panel_rear",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.24,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "foot.L",
    },
    "chinup_supinated": {
        "name": "Supinated Chin-Up",
        "primaryMuscles": ["lats", "biceps"],
        "secondaryMuscles": ["middle back", "forearms"],
        "prop": "pullup_station",
        "ground": "bar_hands",
        "camAzDeg": 28.0,
        "camElDeg": 6.0,
        "orthoScale": 2.74,
        "aimZ": 1.18,
        "previewFraction": 0.45,
        "motionArrowJoint": "chest",
    },
    "supinated_inverted_row": {
        "name": "Underhand Inverted Row",
        "primaryMuscles": ["middle back", "biceps"],
        "secondaryMuscles": ["lats", "forearms"],
        "prop": "inverted_row",
        "ground": "bar_hands",
        "camAzDeg": 52.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimY": -0.44,
        "aimZ": 0.66,
        "previewFraction": 0.45,
        "motionArrowJoint": "chest",
    },
    "supinated_band_pull_apart": {
        "name": "Underhand Band Pull-Apart",
        "primaryMuscles": ["shoulders", "middle back"],
        "secondaryMuscles": ["traps", "biceps"],
        "prop": "resistance_band",
        "ground": "feet",
        "camAzDeg": 30.0,
        "camElDeg": 10.0,
        "orthoScale": 2.16,
        "aimZ": 1.06,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "close_grip_bench_press": {
        "name": "Close-Grip Barbell Bench Press",
        "primaryMuscles": ["triceps", "chest"],
        "secondaryMuscles": ["shoulders"],
        "prop": "flat_bench_barbell",
        "ground": "bench_supine",
        "camAzDeg": 44.0,
        "camElDeg": 20.0,
        "orthoScale": 2.48,
        "aimZ": 0.68,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "close_grip_parallettes_pushup": {
        "name": "Close-Grip Parallettes Push-Up",
        "primaryMuscles": ["triceps", "chest"],
        "secondaryMuscles": ["shoulders", "abdominals"],
        "prop": "gym_mat_narrow_parallettes",
        "ground": "mat",
        "camAzDeg": 54.0,
        "camElDeg": 16.0,
        "orthoScale": 2.22,
        "aimZ": 0.40,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "incline_pushup": {
        "name": "Incline Bench Push-Up",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders", "abdominals"],
        "prop": "flat_bench_front_pushup",
        "ground": "floor",
        "camAzDeg": 58.0,
        "camElDeg": 14.0,
        "orthoScale": 2.38,
        "aimY": 0.08,
        "aimZ": 0.58,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "decline_pushup": {
        "name": "Decline Feet-Elevated Push-Up",
        "primaryMuscles": ["chest", "shoulders"],
        "secondaryMuscles": ["triceps", "abdominals"],
        "prop": "flat_bench_rear_pushup",
        "ground": "floor",
        "camAzDeg": 58.0,
        "camElDeg": 14.0,
        "orthoScale": 2.42,
        "aimY": 0.14,
        "aimZ": 0.46,
        "previewFraction": 0.45,
        "motionArrowJoint": "shoulder.L",
    },
    "reverse_curl": {
        "name": "Reverse-Grip Barbell Curl",
        "primaryMuscles": ["forearms", "biceps"],
        "secondaryMuscles": [],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 36.0,
        "camElDeg": 8.0,
        "orthoScale": 2.14,
        "aimZ": 0.96,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "reverse_grip_pushdown": {
        "name": "Reverse-Grip Triceps Pushdown",
        "primaryMuscles": ["triceps"],
        "secondaryMuscles": ["forearms"],
        "prop": "cable_pushdown",
        "ground": "feet",
        "camAzDeg": -38.0,
        "camElDeg": 8.0,
        "orthoScale": 2.48,
        "aimZ": 1.08,
        "aimX": -0.24,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "sumo_deadlift": {
        "name": "Sumo Barbell Deadlift",
        "primaryMuscles": ["glutes", "adductors", "hamstrings"],
        "secondaryMuscles": ["quadriceps", "lower back", "traps"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 34.0,
        "camElDeg": 10.0,
        "orthoScale": 2.24,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "trap_bar_deadlift": {
        "name": "Trap Bar Deadlift",
        "primaryMuscles": ["quadriceps", "glutes", "hamstrings"],
        "secondaryMuscles": ["lower back", "traps", "forearms"],
        "prop": "trap_bar",
        "ground": "feet",
        "camAzDeg": 44.0,
        "camElDeg": 10.0,
        "orthoScale": 2.26,
        "aimZ": 0.88,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "reverse_lunge": {
        "name": "Dumbbell Reverse Lunge",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings", "calves"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.24,
        "aimZ": 0.86,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "walking_lunge": {
        "name": "Dumbbell Walking Lunge",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings", "calves"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.28,
        "aimZ": 0.86,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
    "overhead_squat": {
        "name": "Barbell Overhead Squat",
        "primaryMuscles": ["quadriceps", "glutes", "shoulders"],
        "secondaryMuscles": ["hamstrings", "lower back", "abdominals"],
        "prop": "barbell",
        "ground": "feet",
        "camAzDeg": 40.0,
        "camElDeg": 8.0,
        "orthoScale": 2.74,
        "aimZ": 1.12,
        "previewFraction": 0.45,
        "motionArrowJoint": "hip",
    },
    "renegade_row": {
        "name": "Alternating Renegade Row",
        "primaryMuscles": ["lats", "middle back", "abdominals"],
        "secondaryMuscles": ["biceps", "shoulders", "triceps"],
        "prop": "gym_mat_dumbbells",
        "ground": "mat",
        "camAzDeg": 48.0,
        "camElDeg": 18.0,
        "orthoScale": 2.24,
        "aimZ": 0.42,
        "previewFraction": 0.25,
        "motionArrowJoint": "hand.L",
    },
    "arnold_press": {
        "name": "Seated Arnold Press",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["triceps"],
        "prop": "upright_bench_dumbbells",
        "ground": "floor",
        "camAzDeg": 32.0,
        "camElDeg": 10.0,
        "orthoScale": 2.34,
        "aimZ": 1.02,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "cable_lateral_raise": {
        "name": "Single-Arm Cable Lateral Raise",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["traps"],
        "prop": "cable_low_single",
        "ground": "feet",
        "camAzDeg": 24.0,
        "camElDeg": 10.0,
        "orthoScale": 2.48,
        "aimZ": 1.04,
        "aimX": -0.22,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_shrug": {
        "name": "Dumbbell Shrug",
        "primaryMuscles": ["traps"],
        "secondaryMuscles": ["forearms", "shoulders"],
        "prop": "dumbbells",
        "ground": "feet",
        "camAzDeg": 32.0,
        "camElDeg": 12.0,
        "orthoScale": 2.04,
        "aimZ": 1.02,
        "previewFraction": 0.50,
        "motionArrowJoint": "shoulder.L",
    },
    "decline_dumbbell_press": {
        "name": "Decline Dumbbell Bench Press",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["triceps", "shoulders"],
        "prop": "decline_bench_dumbbells",
        "ground": "floor",
        "camAzDeg": 48.0,
        "camElDeg": 20.0,
        "orthoScale": 2.48,
        "aimZ": 0.62,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "dumbbell_floor_press": {
        "name": "Dumbbell Floor Press",
        "primaryMuscles": ["chest", "triceps"],
        "secondaryMuscles": ["shoulders"],
        "prop": "gym_mat_dumbbells",
        "ground": "mat",
        "camAzDeg": 52.0,
        "camElDeg": 20.0,
        "orthoScale": 2.28,
        "aimZ": 0.42,
        "previewFraction": 0.45,
        "motionArrowJoint": "hand.L",
    },
    "rowing_ergometer": {
        "name": "Indoor Rowing Machine",
        "primaryMuscles": ["middle back", "lats", "quadriceps"],
        "secondaryMuscles": ["hamstrings", "glutes", "biceps"],
        "prop": "rowing_ergometer",
        "ground": "floor",
        "camAzDeg": 58.0,
        "camElDeg": 14.0,
        "orthoScale": 2.52,
        "aimY": -0.06,
        "aimZ": 0.64,
        "previewFraction": 0.50,
        "motionArrowJoint": "hand.L",
    },
    "foam_roll_prone_quad": {
        "name": "Prone Quad Foam Roll",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["abdominals"],
        "prop": "foam_roller_mat",
        "ground": "mat",
        "camAzDeg": 62.0,
        "camElDeg": 14.0,
        "orthoScale": 2.34,
        "aimZ": 0.34,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "foam_roll_side_itb": {
        "name": "Side IT-Band Foam Roll",
        "primaryMuscles": ["abductors", "quadriceps"],
        "secondaryMuscles": ["glutes", "obliques"],
        "prop": "foam_roller_mat",
        "ground": "mat",
        "camAzDeg": 48.0,
        "camElDeg": 18.0,
        "orthoScale": 2.34,
        "aimZ": 0.36,
        "previewFraction": 0.50,
        "motionArrowJoint": "hip",
    },
    "light_walk": {
        "name": "Brisk Walk",
        "primaryMuscles": ["quadriceps", "calves"],
        "secondaryMuscles": ["hamstrings", "glutes"],
        "prop": "none",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 8.0,
        "orthoScale": 2.15,
        "aimZ": 0.90,
        "previewFraction": 0.25,
        "motionArrowJoint": "foot.L",
    },
    "sled_backward_drag": {
        "name": "Backward Sled Drag",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["calves", "middle back", "forearms"],
        "prop": "prowler_sled",
        "ground": "feet",
        "camAzDeg": 58.0,
        "camElDeg": 10.0,
        "orthoScale": 2.52,
        "aimY": -0.18,
        "aimZ": 0.78,
        "previewFraction": 0.25,
        "motionArrowJoint": "knee.L",
    },
}

CYCLIC_ARCHETYPES: frozenset[str] = frozenset({
    "cardio_run_cycle",
    "stationary_bike",
    "farmers_walk",
    "sled_push_drag",
    "bicycle_crunch",
    "burpee_climber",
    "jump_rope",
    "russian_twist",
    "dead_bug_bird_dog",
    "dumbbell_dead_bug",
    "box_jump",
    "olympic_clean",
    "olympic_snatch",
    "plank_pull_through",
    "suitcase_carry",
    "bird_dog",
    "stretch_seated_hip",
    "cossack_squat",
    "walking_lunge",
    "renegade_row",
    "rowing_ergometer",
    "light_walk",
    "sled_backward_drag",
})

ECCENTRIC_FIRST_ARCHETYPES: frozenset[str] = frozenset({
    "squat",
    "split_squat",
    "bulgarian_split_squat",
    "hinge_rdl",
    "dumbbell_rdl",
    "leg_curl_nordic",
    "bench_press",
    "incline_barbell_press",
    "pushup",
    "deficit_parallettes_pushup",
    "dip",
    "ab_wheel",
    "pistol_squat",
    "handstand_pushup",
    "barbell_squat",
    "goblet_squat",
    "dumbbell_bench_press",
    "dumbbell_pullover",
    "decline_bench_press",
    "floor_press",
    "front_squat",
    "good_morning",
    "pike_pushup",
    "dragon_flag",
    "bench_dip",
    "single_leg_rdl",
    "close_grip_bench_press",
    "close_grip_parallettes_pushup",
    "incline_pushup",
    "decline_pushup",
    "reverse_lunge",
    "overhead_squat",
    "decline_dumbbell_press",
    "dumbbell_floor_press",
})

# Explicit pilot aliases kept for 100% compatibility with existing demo3d manifest tests
PILOT_ALIASES: dict[str, str] = {
    "Bodyweight_Squat": "squat",
    "Dumbbell_Bicep_Curl": "bicep_curl",
    "Side_Lateral_Raise": "lateral_raise",
}


def _parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exercises", type=str, default="woodchopper")
    parser.add_argument("--gender", type=str, default="male", choices=("male", "female"))
    parser.add_argument("--bundle", type=str, default="")
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/alis_demo3d_render"))
    parser.add_argument("--rig-cache-dir", type=Path, default=Path("/tmp/alis_demo3d_rig_cache"))
    parser.add_argument("--frames", type=int, default=24)
    parser.add_argument("--width", type=int, default=640)
    parser.add_argument("--height", type=int, default=500)
    parser.add_argument("--mask-scale", type=float, default=0.5, help="Scale factor for 1-sample mask resolution relative to beauty")
    parser.add_argument("--samples", type=int, default=24)
    parser.add_argument("--threads", type=int, default=2)
    parser.add_argument("--engine", type=str, default="eevee", choices=("eevee", "cycles"))
    parser.add_argument("--skip-mask", action="store_true")
    parser.add_argument("--bake-muscles", action="store_true", help="Bake fixed primary/secondary colors into beauty (legacy pilot mode)")
    parser.add_argument("--frame-indices", type=str, default="", help="Optional subset for quick validation")
    return parser.parse_args(argv)


def _bake_body_world(
    pivot: bpy.types.Object,
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    norm_xform: Matrix | None = None,
    raw_eye_mws: dict[str, Matrix] | None = None,
) -> None:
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
        # Unlink shared mesh datablock so .eye.L and .eye.R bake their own transforms independently
        eye.data = eye.data.copy()
        if norm_xform is not None and raw_eye_mws and eye.name in raw_eye_mws:
            # Apply the exact same world normalization matrix that normalized the body mesh
            # (fixes raw-bundle parent reparenting bug that left eyeballs 2.7cm in front of eye sockets)
            eye_mat = norm_xform @ raw_eye_mws[eye.name]
        else:
            eye_mat = eye.matrix_world.copy()
        eye.parent = None
        eye.matrix_world = Matrix.Identity(4)
        bm_e = bmesh.new()
        bm_e.from_mesh(eye.data)
        bmesh.ops.transform(bm_e, matrix=eye_mat, verts=bm_e.verts)
        bm_e.normal_update()
        bm_e.to_mesh(eye.data)
        bm_e.free()
        eye.data.update()


def _classify_body_faces(
    body: bpy.types.Object,
    target_h: float,
    min_island: int = 8,
    gender: str = "male",
) -> list[str]:
    """Classify each rest-pose polygon into canonical muscle groups with bmesh smoothing.

    Preserves all 17 canonical muscle groups (never lets island pruning erase an entire group).
    """
    g_key = "female" if str(gender or "").strip().lower() == "female" else "male"
    mesh = body.data
    labels: list[str] = []
    locked_neutral: list[bool] = []
    for poly in mesh.polygons:
        labels.append(rb._classify_face(poly.center, poly.normal, target_h, g_key))
        locked_neutral.append(rb._is_neutral_extremity(poly.center, target_h, g_key))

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

    # Track total polygon counts per label so small real muscle groups are never wiped out
    total_counts = Counter(labels)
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
        if len(comp) < min_island and ext_counts and (total_counts[lbl] - len(comp)) >= 6:
            rep_lbl = ext_counts.most_common(1)[0][0]
            for u in comp:
                if not locked_neutral[u]:
                    labels[u] = rep_lbl
                    total_counts[lbl] -= 1
                    total_counts[rep_lbl] += 1

    missing = [m for m in MASK_ORDER if total_counts.get(m, 0) == 0]
    if missing:
        raise RuntimeError(f"Muscle classification missing canonical groups: {missing}")
    return labels


def _make_body_clay_material(name: str, lo_col: tuple[float, float, float], hi_col: tuple[float, float, float]) -> bpy.types.Material:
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
        ramp.color_ramp.elements[0].position = 0.20
        ramp.color_ramp.elements[0].color = (lo_col[0], lo_col[1], lo_col[2], 1.0)
        ramp.color_ramp.elements[1].position = 0.96
        ramp.color_ramp.elements[1].color = (hi_col[0], hi_col[1], hi_col[2], 1.0)

        nt.links.new(ao.outputs["AO"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.55
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.35
    return mat


def _apply_body_beauty_materials(
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    face_labels: list[str],
    bake_muscles: bool,
    primary_muscles: list[str],
    secondary_muscles: list[str],
) -> None:
    """Assign pure studio silver clay (for live shader tinting) or baked clay."""
    base_mat = _make_body_clay_material("DemoClayBase", (0.26, 0.265, 0.275), (0.54, 0.545, 0.555))
    body.data.materials.clear()
    body.data.materials.append(base_mat)

    if bake_muscles:
        pri_mat = _make_body_clay_material(
            "DemoClayPrimary",
            (PRIMARY_CLAY_RGB[0] * 0.42, PRIMARY_CLAY_RGB[1] * 0.42, PRIMARY_CLAY_RGB[2] * 0.42),
            PRIMARY_CLAY_RGB,
        )
        sec_mat = _make_body_clay_material(
            "DemoClaySecondary",
            (SECONDARY_CLAY_RGB[0] * 0.44, SECONDARY_CLAY_RGB[1] * 0.44, SECONDARY_CLAY_RGB[2] * 0.44),
            SECONDARY_CLAY_RGB,
        )
        body.data.materials.append(pri_mat)
        body.data.materials.append(sec_mat)
        pri_set = set(primary_muscles)
        sec_set = set(secondary_muscles) - pri_set
        for fi, poly in enumerate(body.data.polygons):
            lbl = face_labels[fi]
            if lbl in pri_set:
                poly.material_index = 1
            elif lbl in sec_set:
                poly.material_index = 2
            else:
                poly.material_index = 0
    else:
        for poly in body.data.polygons:
            poly.material_index = 0

    eye_mat = bpy.data.materials.new("DemoClayEye")
    eye_mat.use_nodes = True
    eb = eye_mat.node_tree.nodes.get("Principled BSDF")
    if eb:
        eb.inputs["Base Color"].default_value = (0.56, 0.565, 0.575, 1.0)
        eb.inputs["Roughness"].default_value = 0.50
    for eye in eyes:
        eye.data.materials.clear()
        eye.data.materials.append(eye_mat)


def _make_emission_id_mat(name: str, r_u8: int) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission")
    lin_r = rb._srgb_chan_to_linear(r_u8)
    em.inputs["Color"].default_value = (lin_r, 0.0, 0.0, 1.0)
    em.inputs["Strength"].default_value = 1.0
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return mat


def _apply_mask_materials(
    body: bpy.types.Object,
    eyes: list[bpy.types.Object],
    equip_objs: list[bpy.types.Object],
    face_labels: list[str],
) -> None:
    """Paint anatomical muscle IDs (R = idx * 12) onto body and pure 0 onto eyes & equipment."""
    zero_mat = _make_emission_id_mat("MaskID_0", 0)
    body.data.materials.clear()
    body.data.materials.append(zero_mat)
    for m_name in MASK_ORDER:
        idx = MASK_INDEX_MAP[m_name]
        body.data.materials.append(_make_emission_id_mat(f"MaskID_{idx}", idx * 12))

    for fi, poly in enumerate(body.data.polygons):
        idx = MASK_INDEX_MAP.get(face_labels[fi], 0)
        poly.material_index = idx

    for obj in list(eyes) + list(equip_objs):
        if obj and obj.data and hasattr(obj.data, "materials"):
            obj.data.materials.clear()
            obj.data.materials.append(zero_mat)
            for p in obj.data.polygons:
                p.material_index = 0


def _bone_world_pt(arm_obj: bpy.types.Object, bname: str, frac: float = 0.5) -> Vector:
    pb = arm_obj.pose.bones[bname]
    p0 = arm_obj.matrix_world @ pb.head
    p1 = arm_obj.matrix_world @ pb.tail
    return p0.lerp(p1, frac)


def _create_dumbbells() -> tuple[list[bpy.types.Object], dict[str, bpy.types.Object]]:
    props: list[bpy.types.Object] = []
    db_map: dict[str, bpy.types.Object] = {}
    for side in ("L", "R"):
        db = eq.create_dumbbell(f"Equip_Dumbbell_{side}")
        props.append(db)
        db_map[side] = db
    return props, db_map


def _setup_props_for_spec(arm_obj: bpy.types.Object, spec: dict) -> tuple[list[bpy.types.Object], dict]:
    prop_kind = spec.get("prop", "none")
    equip_objs: list[bpy.types.Object] = []
    ctx: dict = {}

    if prop_kind == "dumbbells":
        objs, db_map = _create_dumbbells()
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "single_dumbbell":
        db = eq.create_dumbbell("Equip_Dumbbell_Single")
        equip_objs.append(db)
        ctx["single_dumbbell"] = db
    elif prop_kind == "flat_bench_dumbbell_left":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((-0.07, 0.06, 0.0))
        db = eq.create_dumbbell("Equip_Dumbbell_L")
        equip_objs.extend([bench, db])
        ctx["dumbbells"] = {"L": db}
    elif prop_kind == "flat_bench_single_dumbbell":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.06, 0.0))
        db = eq.create_dumbbell("Equip_Dumbbell_Single")
        equip_objs.extend([bench, db])
        ctx["single_dumbbell"] = db
    elif prop_kind == "barbell":
        bb = eq.create_barbell("Equip_Barbell")
        equip_objs.append(bb)
        ctx["barbell"] = bb
    elif prop_kind == "flat_bench_barbell":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.06, 0.0))
        bb = eq.create_barbell("Equip_Barbell", length_m=1.68)
        equip_objs.extend([bench, bb])
        ctx["barbell"] = bb
    elif prop_kind == "flat_bench_dumbbells":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.06, 0.0))
        objs, db_map = _create_dumbbells()
        equip_objs.append(bench)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "flat_bench_hip_barbell":
        bench = eq.create_flat_bench("Equip_FlatBench", length_y=0.92, width_x=0.44, height_z=0.43)
        bench.location = Vector((0.0, 0.48, 0.0))
        bb = eq.create_barbell("Equip_Barbell", length_m=1.78)
        equip_objs.extend([bench, bb])
        ctx["barbell"] = bb
    elif prop_kind == "incline_bench_dumbbells":
        bench = eq.create_incline_bench("Equip_InclineBench", backrest_deg=38.0)
        bench.location = Vector((0.0, 0.14, 0.0))
        objs, db_map = _create_dumbbells()
        equip_objs.append(bench)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "gym_mat":
        # Long axis strictly along Y (X=0.78m wide, Y=1.96m long) so toes-to-hands fit fully on mat!
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.78, width_y=1.96)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        equip_objs.append(mat_obj)
    elif prop_kind == "gym_mat_ab_wheel":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.78, width_y=2.36)
        mat_obj.location = Vector((0.0, -0.40, 0.0))
        aw = eq.create_ab_wheel("Equip_AbWheel")
        equip_objs.extend([mat_obj, aw])
        ctx["ab_wheel"] = aw
    elif prop_kind == "calf_block_dumbbells":
        blk = eq.create_calf_block("Equip_CalfBlock")
        # Rear edge of block sits cleanly at Y=-0.06 so balls of feet rest on edge while heels drop freely behind!
        blk.location = Vector((0.0, -0.10, 0.0))
        objs, db_map = _create_dumbbells()
        equip_objs.append(blk)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "pullup_station":
        st = eq.create_pullup_station("Equip_PullupStation", bar_z=2.18, width_x=1.24)
        equip_objs.append(st)
        ctx["bar_z"] = 2.18
    elif prop_kind == "dip_bars":
        dbars = eq.create_parallel_dip_bars("Equip_DipBars", bar_z=1.20, spacing_x=0.56, length_y=0.78)
        equip_objs.append(dbars)
        ctx["bar_z"] = 1.20
    elif prop_kind in ("cable_woodchopper", "cable_face_pull", "cable_pushdown"):
        pulley_z = 1.84 if prop_kind in ("cable_woodchopper", "cable_pushdown") else 1.54
        tower_x = -0.96 if prop_kind == "cable_woodchopper" else -0.92
        tower_y = -0.36 if prop_kind == "cable_woodchopper" else 0.0
        tower, pulley_pt = eq.create_cable_tower(
            "Equip_CableTower", tower_pos=Vector((tower_x, tower_y, 0.0)), pulley_z=pulley_z
        )
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([tower, cable_line])
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = (
            "single" if prop_kind == "cable_woodchopper"
            else ("rope" if prop_kind == "cable_face_pull" else "bar")
        )
    elif prop_kind == "lat_pulldown":
        st, pulley_pt = eq.create_lat_pulldown_station("Equip_LatPulldown", seat_z=0.44, pulley_z=2.12)
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([st, cable_line])
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = "lat_bar"
    elif prop_kind == "seated_cable_row":
        st, pulley_pt = eq.create_low_row_station("Equip_LowRow", seat_z=0.44, pulley_z=0.78)
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([st, cable_line])
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = "v_bar"
    elif prop_kind == "inverted_row":
        st = eq.create_inverted_row_bar("Equip_InvertedRowBar", bar_z=1.14, width_x=1.52)
        equip_objs.append(st)
        ctx["bar_z"] = 1.14
    elif prop_kind == "kettlebell":
        kb = eq.create_kettlebell("Equip_Kettlebell")
        equip_objs.append(kb)
        ctx["kettlebell"] = kb
    elif prop_kind == "flat_bench":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.06, 0.0))
        equip_objs.append(bench)
    elif prop_kind == "incline_bench_barbell":
        bench = eq.create_incline_bench("Equip_InclineBench", backrest_deg=38.0)
        bench.location = Vector((0.0, 0.14, 0.0))
        bb = eq.create_barbell("Equip_Barbell", length_m=1.68)
        equip_objs.extend([bench, bb])
        ctx["barbell"] = bb
    elif prop_kind == "decline_bench_barbell":
        bench = eq.create_decline_bench("Equip_DeclineBench", decline_deg=18.0)
        bb = eq.create_barbell("Equip_Barbell", length_m=1.68)
        equip_objs.extend([bench, bb])
        ctx["barbell"] = bb
    elif prop_kind == "upright_bench_dumbbells":
        bench = eq.create_upright_bench("Equip_UprightBench", backrest_deg=82.0)
        objs, db_map = _create_dumbbells()
        equip_objs.append(bench)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind in ("dual_cable_crossover", "dual_cable_chest_press"):
        pz = 1.76 if prop_kind == "dual_cable_crossover" else 1.22
        frame, pl, pr = eq.create_dual_cable_crossover("Equip_DualCable", span_x=1.96, pulley_z=pz)
        cables = eq.create_dynamic_cable("Equip_DualCableLine")
        equip_objs.extend([frame, cables])
        ctx["dual_cable_line"] = cables
        ctx["pulley_l"] = pl
        ctx["pulley_r"] = pr
    elif prop_kind == "pec_deck_machine":
        base, arms = eq.create_pec_deck_machine("Equip_PecDeck")
        equip_objs.extend([base, arms])
        ctx["pec_deck_arms"] = arms
    elif prop_kind == "gym_mat_barbell":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.78, width_y=1.96)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        bb = eq.create_barbell("Equip_Barbell", length_m=1.68)
        equip_objs.extend([mat_obj, bb])
        ctx["barbell"] = bb
    elif prop_kind == "gym_mat_x":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=2.04, width_y=0.78)
        mat_obj.location = Vector((0.0, 0.0, 0.0))
        equip_objs.append(mat_obj)
    elif prop_kind in ("cable_high_bar", "cable_low_bar", "cable_mid_single", "cable_high_rope_mat"):
        pulley_z = 1.88 if "high" in prop_kind else (0.24 if "low" in prop_kind else 1.06)
        tower_x = -0.96 if prop_kind == "cable_high_rope_mat" else -0.92
        tower_y = -0.28 if prop_kind == "cable_mid_single" else 0.0
        tower_h = 2.04 if "high" in prop_kind else 1.96
        tower, pulley_pt = eq.create_cable_tower(
            "Equip_CableTower", tower_pos=Vector((tower_x, tower_y, 0.0)), pulley_z=pulley_z, tower_height=tower_h
        )
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([tower, cable_line])
        if prop_kind == "cable_high_rope_mat":
            mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=1.50, width_y=0.78)
            mat_obj.location = Vector((0.18, 0.0, 0.0))
            equip_objs.append(mat_obj)
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = "rope" if "rope" in prop_kind else ("single" if "single" in prop_kind else "bar")
    elif prop_kind == "hyperextension_bench":
        equip_objs.append(eq.create_hyperextension_bench("Equip_HyperBench"))
    elif prop_kind == "preacher_bench_barbell":
        pb = eq.create_preacher_bench("Equip_PreacherBench")
        bb = eq.create_barbell("Equip_Barbell", length_m=1.16)
        equip_objs.extend([pb, bb])
        ctx["barbell"] = bb
    elif prop_kind == "leg_press_machine":
        base, sled = eq.create_leg_press_machine("Equip_LegPress")
        equip_objs.extend([base, sled])
        ctx["leg_press_sled"] = sled
    elif prop_kind == "leg_extension_machine":
        base, lever = eq.create_leg_extension_machine("Equip_LegExt")
        equip_objs.extend([base, lever])
        ctx["roller_lever"] = lever
    elif prop_kind == "seated_leg_curl_machine":
        base, lever = eq.create_leg_extension_machine("Equip_SeatedCurl", lap_pad=True)
        equip_objs.extend([base, lever])
        ctx["roller_lever"] = lever
    elif prop_kind == "lying_leg_curl_machine":
        base, lever = eq.create_lying_leg_curl_machine("Equip_LyingCurl")
        equip_objs.extend([base, lever])
        ctx["roller_lever"] = lever
    elif prop_kind == "seated_calf_bench":
        bench = eq.create_flat_bench("Equip_FlatBench", length_y=0.96)
        bench.location = Vector((0.0, 0.40, 0.0))
        blk = eq.create_calf_block("Equip_CalfBlock")
        blk.location = Vector((0.0, -0.39, 0.0))
        bb = eq.create_barbell("Equip_Barbell", length_m=1.42)
        equip_objs.extend([bench, blk, bb])
        ctx["barbell"] = bb
    elif prop_kind == "seated_hip_machine":
        base, pads = eq.create_seated_hip_machine("Equip_HipAbduct")
        equip_objs.extend([base, pads])
        ctx["hip_pads"] = pads
    elif prop_kind == "plyo_box":
        box = eq.create_plyo_box("Equip_PlyoBox", height_z=0.46)
        box.location = Vector((0.0, -0.28, 0.0))
        equip_objs.append(box)
    elif prop_kind == "plyo_box_dumbbells":
        box = eq.create_plyo_box("Equip_PlyoBox", height_z=0.46)
        box.location = Vector((0.0, -0.34, 0.0))
        objs, db_map = _create_dumbbells()
        equip_objs.append(box)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "prowler_sled":
        sled = eq.create_prowler_sled("Equip_ProwlerSled")
        sled.location = Vector((0.0, -0.84, 0.0))
        equip_objs.append(sled)
    elif prop_kind == "stationary_bike":
        base, cranks = eq.create_stationary_bike("Equip_Bike")
        equip_objs.extend([base, cranks])
        ctx["bike_cranks"] = cranks
    elif prop_kind == "gym_mat_medball":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.78, width_y=1.96)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        mb = eq.create_medicine_ball("Equip_MedBall")
        equip_objs.extend([mat_obj, mb])
        ctx["med_ball"] = mb
    elif prop_kind == "medicine_ball":
        mb = eq.create_medicine_ball("Equip_MedBall")
        equip_objs.append(mb)
        ctx["med_ball"] = mb
    elif prop_kind == "dumbbell_left":
        db = eq.create_dumbbell("Equip_Dumbbell_L")
        equip_objs.append(db)
        ctx["dumbbells"] = {"L": db}
    elif prop_kind == "jump_rope":
        jr = eq.create_jump_rope("Equip_JumpRope")
        equip_objs.append(jr)
        ctx["jump_rope"] = jr
    elif prop_kind == "foam_roller_mat":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.84, width_y=2.24)
        mat_obj.location = Vector((0.0, 0.12, 0.0))
        fr = eq.create_foam_roller("Equip_FoamRoller")
        equip_objs.extend([mat_obj, fr])
        ctx["foam_roller"] = fr
    elif prop_kind == "gym_mat_exercise_ball":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.88, width_y=2.36)
        mat_obj.location = Vector((0.0, -0.06, 0.0))
        eb = eq.create_exercise_ball("Equip_ExerciseBall", radius=0.30)
        equip_objs.extend([mat_obj, eb])
        ctx["exercise_ball"] = eb
    elif prop_kind == "landmine_bar":
        lb = eq.create_landmine_bar("Equip_LandmineBar")
        equip_objs.append(lb)
        ctx["landmine_bar"] = lb
        ctx["landmine_pivot"] = Vector((0.28, -1.62, 0.05))
    elif prop_kind == "resistance_band":
        band = eq.create_resistance_band("Equip_ResistanceBand")
        equip_objs.append(band)
        ctx["resistance_band"] = band
    elif prop_kind == "gym_mat_single_dumbbell":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.86, width_y=1.96)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        db = eq.create_dumbbell("Equip_Dumbbell_Single")
        equip_objs.extend([mat_obj, db])
        ctx["single_dumbbell"] = db
    elif prop_kind == "wall_panel":
        wall = eq.create_wall_panel("Equip_WallPanel", y_pos=-0.62)
        equip_objs.append(wall)
    elif prop_kind == "flat_bench_transverse":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.22, 0.0))
        bench.rotation_euler = (0.0, 0.0, math.pi * 0.5)
        equip_objs.append(bench)
    elif prop_kind == "gym_mat_dumbbells":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.84, width_y=2.04)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        objs, db_map = _create_dumbbells()
        equip_objs.append(mat_obj)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "flat_bench_rear_dumbbells":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.58, 0.0))
        bench.rotation_euler = (0.0, 0.0, math.pi * 0.5)
        objs, db_map = _create_dumbbells()
        equip_objs.append(bench)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "calf_block_dumbbell_left":
        blk = eq.create_calf_block("Equip_CalfBlock")
        blk.location = Vector((0.0, -0.10, 0.0))
        db = eq.create_dumbbell("Equip_Dumbbell_L")
        equip_objs.extend([blk, db])
        ctx["dumbbells"] = {"L": db}
    elif prop_kind == "gym_mat_low_parallettes":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.86, width_y=2.04)
        mat_obj.location = Vector((0.0, 0.04, 0.0))
        p_obj = eq.create_low_parallettes(
            "Equip_LowParallettes", handle_z=0.145, spacing_x=0.56, length_y=0.38, center_y=-0.34, z_base=0.018
        )
        equip_objs.extend([mat_obj, p_obj])
    elif prop_kind == "gym_mat_ankle_band":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.82, width_y=2.04)
        mat_obj.location = Vector((0.0, -0.02, 0.0))
        ab = eq.create_ankle_band("Equip_AnkleBand")
        equip_objs.extend([mat_obj, ab])
        ctx["ankle_band"] = ab
        ctx["ankle_band_anchor"] = Vector((0.0, 1.24, 0.14))
    elif prop_kind == "dual_cable_low_crossover":
        frame, pl, pr = eq.create_dual_cable_crossover("Equip_DualCable", span_x=1.96, pulley_z=0.28)
        cables = eq.create_dynamic_cable("Equip_DualCableLine")
        equip_objs.extend([frame, cables])
        ctx["dual_cable_line"] = cables
        ctx["pulley_l"] = pl
        ctx["pulley_r"] = pr
    elif prop_kind == "cable_low_lift":
        tower, pulley_pt = eq.create_cable_tower(
            "Equip_CableTower", tower_pos=Vector((-0.96, -0.36, 0.0)), pulley_z=0.30
        )
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([tower, cable_line])
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = "single"
    elif prop_kind == "cable_low_single":
        tower, pulley_pt = eq.create_cable_tower(
            "Equip_CableTower", tower_pos=Vector((-0.92, 0.0, 0.0)), pulley_z=0.26
        )
        cable_line = eq.create_dynamic_cable("Equip_CableLine")
        equip_objs.extend([tower, cable_line])
        ctx["pulley_pt"] = pulley_pt
        ctx["cable_line"] = cable_line
        ctx["handle_style"] = "single"
    elif prop_kind == "wall_panel_rear":
        wall = eq.create_wall_panel("Equip_WallPanel", y_pos=0.34)
        equip_objs.append(wall)
    elif prop_kind == "gym_mat_narrow_parallettes":
        mat_obj = eq.create_gym_mat("Equip_GymMat", length_x=0.86, width_y=2.04)
        mat_obj.location = Vector((0.0, 0.04, 0.0))
        p_obj = eq.create_low_parallettes(
            "Equip_LowParallettes", handle_z=0.145, spacing_x=0.34, length_y=0.38, center_y=-0.34, z_base=0.018
        )
        equip_objs.extend([mat_obj, p_obj])
    elif prop_kind == "flat_bench_front_pushup":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, -0.46, 0.0))
        bench.rotation_euler = (0.0, 0.0, math.pi * 0.5)
        equip_objs.append(bench)
    elif prop_kind == "flat_bench_rear_pushup":
        bench = eq.create_flat_bench("Equip_FlatBench")
        bench.location = Vector((0.0, 0.72, 0.0))
        bench.rotation_euler = (0.0, 0.0, math.pi * 0.5)
        equip_objs.append(bench)
    elif prop_kind == "decline_bench_dumbbells":
        bench = eq.create_decline_bench("Equip_DeclineBench", decline_deg=18.0)
        objs, db_map = _create_dumbbells()
        equip_objs.append(bench)
        equip_objs.extend(objs)
        ctx["dumbbells"] = db_map
    elif prop_kind == "trap_bar":
        tb = eq.create_trap_bar("Equip_TrapBar")
        equip_objs.append(tb)
        ctx["trap_bar"] = tb
    elif prop_kind == "rowing_ergometer":
        base, seat, handle = eq.create_rowing_ergometer("Equip_RowErg")
        equip_objs.extend([base, seat, handle])
        ctx["row_erg_seat"] = seat
        ctx["row_erg_handle"] = handle

    return equip_objs, ctx

def _setup_demo_camera_and_lights(
    spec: dict, width: int, height: int, samples: int, threads: int, engine: str = "eevee"
) -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = True
    scene.render.threads_mode = "FIXED"
    scene.render.threads = max(1, int(threads))
    if str(engine).lower() == "eevee":
        scene.render.engine = "BLENDER_EEVEE_NEXT"
        scene.eevee.taa_render_samples = max(16, int(samples))
        if hasattr(scene.eevee, "use_raytracing"):
            scene.eevee.use_raytracing = True
        if hasattr(scene.eevee, "ray_tracing_options") and hasattr(scene.eevee.ray_tracing_options, "resolution_scale"):
            scene.eevee.ray_tracing_options.resolution_scale = "2"
        if hasattr(scene.eevee, "shadow_ray_count"):
            scene.eevee.shadow_ray_count = 4
        if hasattr(scene.eevee, "shadow_step_count"):
            scene.eevee.shadow_step_count = 10
    else:
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = max(4, int(samples))
        scene.cycles.use_denoising = True
        scene.cycles.denoiser = "OPENIMAGEDENOISE"
        scene.cycles.max_bounces = 2
        scene.cycles.diffuse_bounces = 1
        scene.cycles.glossy_bounces = 1
        scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
        scene.cycles.filter_width = 1.4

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

    az = math.radians(float(spec.get("camAzDeg", 32.0)))
    el = math.radians(float(spec.get("camElDeg", 8.0)))
    dist = 6.5
    aim = Vector((float(spec.get("aimX", 0.0)), float(spec.get("aimY", 0.0)), float(spec.get("aimZ", 0.90))))
    cam_pos = aim + Vector((
        dist * math.cos(el) * math.sin(az),
        -dist * math.cos(el) * math.cos(az),
        dist * math.sin(el),
    ))
    cam_data = bpy.data.cameras.new("DemoCam")
    cam_data.type = "ORTHO"
    cam_data.sensor_fit = "VERTICAL"
    cam_data.ortho_scale = float(spec.get("orthoScale", 2.18))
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

    _light("DemoKey", (-2.4, -2.2, 2.75), aim, 70.0, 1.25, (1.0, 0.99, 0.98))
    _light("DemoFill", (2.6, -2.0, 1.35), aim, 30.0, 2.60, (0.92, 0.96, 1.0))
    _light("DemoRim", (1.2, 2.6, 2.35), aim, 62.0, 1.20, (0.98, 1.0, 1.0))
    return cam_obj


def _project_pt(scene: bpy.types.Scene, cam_obj: bpy.types.Object, pt_world: Vector) -> list[float]:
    co = world_to_camera_view(scene, cam_obj, pt_world)
    u = max(0.03, min(0.97, float(co.x)))
    v = max(0.04, min(0.96, 1.0 - float(co.y)))
    return [round(u, 4), round(v, 4)]


def _motion_joint_world_pt(arm_obj: bpy.types.Object, joint_spec: str) -> Vector:
    """Resolve motionArrowJoint preserving exact .L/.R side suffix (e.g. foot.R on stretch_prone_quad)."""
    raw = str(joint_spec or "hand.L").strip()
    parts = raw.split(".")
    base = parts[0]
    side = parts[1] if len(parts) > 1 and parts[1] in ("L", "R") else "L"
    mapping = {
        "head": ("head", 0.55),
        "neck": ("neck", 0.50),
        "chest": ("chest", 0.45),
        "hip": ("pelvis", 0.25),
        "shoulder": (f"upper_arm.{side}", 0.05),
        "elbow": (f"forearm.{side}", 0.05),
        "hand": (f"hand.{side}", 0.45),
        "knee": (f"shin.{side}", 0.05),
        "foot": (f"foot.{side}", 0.45),
    }
    bname, frac = mapping.get(base, (f"hand.{side}", 0.45))
    return _bone_world_pt(arm_obj, bname, frac)


def _peak_t_for_archetype(arch: str) -> float:
    if arch == "olympic_snatch":
        return 0.55
    if arch in ("bird_dog", "dumbbell_dead_bug"):
        return 0.75
    if arch in ("box_jump", "olympic_clean", "rowing_ergometer"):
        return 0.50
    if arch in CYCLIC_ARCHETYPES:
        return 0.25
    return 1.0


def rep_t_for(arch: str, idx: int, frames: int = 24) -> float:
    """Canonical 24-frame pacing curve shared by Blender renderer and biomechanical audit."""
    p = float(idx) / float(max(1, frames))
    if arch in CYCLIC_ARCHETYPES:
        return p
    if arch in ECCENTRIC_FIRST_ARCHETYPES:
        # Controlled weighted eccentric descent -> brief bottom turnaround -> smooth concentric drive -> top lockout
        if p < 0.47:
            q = max(0.0, min(1.0, p / 0.47))
            return q ** 1.03
        if p <= 0.53:
            return 1.0
        if p < 0.96:
            q = max(0.0, min(1.0, (0.96 - p) / (0.96 - 0.53)))
            return q ** 0.97
        return 0.0
    # Concentric-first: smooth concentric -> brief isometric peak hold -> controlled eccentric -> turnaround
    if p < 0.46:
        q = max(0.0, min(1.0, p / 0.46))
        return q ** 0.97
    if p <= 0.54:
        return 1.0
    if p < 0.98:
        q = max(0.0, min(1.0, (0.98 - p) / (0.98 - 0.54)))
        return q ** 1.03
    return 0.0


def _extract_frame_anchors_and_bbox(
    scene: bpy.types.Scene,
    cam_obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    body: bpy.types.Object,
) -> tuple[dict[str, list[float]], list[float]]:
    anchors = {
        "head": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "head", 0.55)),
        "neck": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "neck", 0.50)),
        "shoulder": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "upper_arm.L", 0.05)),
        "chest": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "chest", 0.45)),
        "elbow": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "forearm.L", 0.05)),
        "hand": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "hand.L", 0.45)),
        "hip": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "pelvis", 0.25)),
        "knee": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "shin.L", 0.05)),
        "foot": _project_pt(scene, cam_obj, _bone_world_pt(arm_obj, "foot.L", 0.45)),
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


def _build_mask_mesh(
    body: bpy.types.Object,
    arm_obj: bpy.types.Object,
    gender: str = "male",
) -> bpy.types.Object:
    """Create a 1-level subdivided companion mesh (~42k quads) for razor-smooth anatomical masks."""
    prev_states: list[tuple[bpy.types.Modifier, bool, bool, int, int]] = []
    for mod in body.modifiers:
        lv = getattr(mod, "levels", 0)
        rlv = getattr(mod, "render_levels", 0)
        prev_states.append((mod, mod.show_viewport, mod.show_render, lv, rlv))
        if mod.type in ("ARMATURE", "CORRECTIVE_SMOOTH"):
            mod.show_viewport = False
            mod.show_render = False
        elif mod.type == "MULTIRES":
            mod.show_viewport = True
            mod.show_render = True
            mod.levels = 1
            mod.render_levels = 1

    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = body.evaluated_get(deps)
    mask_mesh = bpy.data.meshes.new_from_object(ev)
    mask_mesh.name = "BodyMaskMesh_Data"
    mask_obj = bpy.data.objects.new("BodyMaskMesh", mask_mesh)
    bpy.context.scene.collection.objects.link(mask_obj)
    mask_obj.matrix_world = Matrix.Identity(4)

    for mod, sv, sr, lv, rlv in prev_states:
        mod.show_viewport = sv
        mod.show_render = sr
        if mod.type == "MULTIRES":
            mod.levels = lv
            mod.render_levels = rlv
    deps.update()

    # Transfer exact bone vertex weights via barycentric face interpolation from rigged body
    for vg in body.vertex_groups:
        mask_obj.vertex_groups.new(name=vg.name)
    dt = mask_obj.modifiers.new("TransferWeights", type="DATA_TRANSFER")
    dt.object = body
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.select_all(action="DESELECT")
    mask_obj.select_set(True)
    bpy.context.view_layer.objects.active = mask_obj
    bpy.ops.object.modifier_apply(modifier=dt.name)

    sk.add_mask_deform_modifiers(mask_obj, arm_obj, gender=gender)
    mask_obj.hide_render = True
    return mask_obj


def _load_or_build_rigged_body(
    bundle_path: str, rig_cache_dir: Path, gender: str = "male"
) -> tuple[bpy.types.Object, bpy.types.Object, list[bpy.types.Object], bpy.types.Object, list[str], list[str]]:
    """Cache the auto-rigged body mesh + Level-1 anatomical mask mesh per gender."""
    g_key = "female" if str(gender or "").strip().lower() == "female" else "male"
    body_name = f"GEO-body_{g_key}_realistic"
    rig_cache_dir.mkdir(parents=True, exist_ok=True)
    cached_blend = rig_cache_dir / f"rigged_{g_key}_v6.blend"
    cached_labels = rig_cache_dir / f"rigged_{g_key}_v6_labels.json"

    if cached_blend.is_file() and cached_labels.is_file():
        bpy.ops.wm.open_mainfile(filepath=str(cached_blend))
        body = bpy.data.objects[body_name]
        body_mask = bpy.data.objects["BodyMaskMesh"]
        eyes = [bpy.data.objects[f"{body_name}.eye.L"], bpy.data.objects[f"{body_name}.eye.R"]]
        arm_obj = bpy.data.objects["DemoArmature"]
        doc = json.loads(cached_labels.read_text(encoding="utf-8"))
        return body, body_mask, eyes, arm_obj, doc["base"], doc["mask"]

    bpy.ops.wm.open_mainfile(filepath=bundle_path)
    bpy.context.view_layer.update()
    raw_body_mw = bpy.data.objects[body_name].matrix_world.copy()
    raw_eye_mws = {
        name: bpy.data.objects[name].matrix_world.copy()
        for name in (f"{body_name}.eye.L", f"{body_name}.eye.R")
        if name in bpy.data.objects
    }
    pivot, body, eyes, target_h, _r_max = rb._clear_scene_and_prepare(g_key)
    norm_xform = body.matrix_world @ raw_body_mw.inverted()
    _bake_body_world(pivot, body, eyes, norm_xform=norm_xform, raw_eye_mws=raw_eye_mws)
    base_labels = _classify_body_faces(body, target_h, min_island=4, gender=g_key)
    joints = sk.sample_anatomical_joints(body, target_h, gender=g_key)
    arm_obj = sk.build_internal_skeleton(body, eyes, joints, target_h, gender=g_key)
    metrics = sk.validate_skeleton_integrity(body, arm_obj, target_h, gender=g_key)
    print(f"SKELETON_V5_READY gender={g_key} {json.dumps(metrics)}", flush=True)
    body_mask = _build_mask_mesh(body, arm_obj, gender=g_key)
    mask_labels = _classify_body_faces(body_mask, target_h, min_island=10, gender=g_key)
    bpy.data.objects.remove(pivot, do_unlink=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(cached_blend))
    cached_labels.write_text(json.dumps({"base": base_labels, "mask": mask_labels}), encoding="utf-8")
    return body, body_mask, eyes, arm_obj, base_labels, mask_labels


def _load_or_build_rigged_male(
    bundle_path: str, rig_cache_dir: Path
) -> tuple[bpy.types.Object, bpy.types.Object, list[bpy.types.Object], bpy.types.Object, list[str], list[str]]:
    return _load_or_build_rigged_body(bundle_path, rig_cache_dir, gender="male")


def render_exercise(ex_key: str, args: argparse.Namespace, bundle_path: str) -> dict:
    arch = PILOT_ALIASES.get(ex_key, ex_key)
    if arch not in EXERCISE_SPECS:
        raise KeyError(f"Unknown exercise/archetype key: {ex_key}")
    spec = EXERCISE_SPECS[arch]
    g_key = "female" if str(getattr(args, "gender", "male") or "").strip().lower() == "female" else "male"

    body, body_mask, eyes, arm_obj, base_labels, mask_labels = _load_or_build_rigged_body(
        bundle_path, args.rig_cache_dir, gender=g_key
    )
    body.hide_render = False
    body_mask.hide_render = True
    _apply_body_beauty_materials(
        body, eyes, base_labels, args.bake_muscles, spec["primaryMuscles"], spec["secondaryMuscles"]
    )
    equip_objs, prop_ctx = _setup_props_for_spec(arm_obj, spec)
    cam_obj = _setup_demo_camera_and_lights(
        spec, args.width, args.height, args.samples, args.threads, getattr(args, "engine", "eevee")
    )

    scene = bpy.context.scene
    work_ex = args.work_dir / ex_key
    if work_ex.exists():
        shutil.rmtree(work_ex)
    work_ex.mkdir(parents=True, exist_ok=True)

    frames = max(4, int(args.frames))
    if args.frame_indices.strip():
        indices = [int(x.strip()) for x in args.frame_indices.split(",") if x.strip()]
    else:
        indices = list(range(frames))

    def _rep_t_for(idx: int) -> float:
        return rep_t_for(arch, idx, frames)

    poser = sk.SkeletonPoser(arm_obj)

    def _pose_frame(t_val: float, cycle_t: float | None = None) -> None:
        poses.pose_exercise_and_props(poser, body, arch, spec, prop_ctx, t_val, cycle_t=cycle_t)

    # Disable viewport-only high-poly subdivision/smoothing modifiers during IK/FK posing & bbox scans
    # while keeping show_render=True and render_levels untouched so final beauty & mask outputs stay 100% HD!
    for obj_vp in (body, body_mask):
        for mod in obj_vp.modifiers:
            if mod.type in ("MULTIRES", "SUBSURF", "CORRECTIVE_SMOOTH"):
                mod.show_viewport = False
    body_mask.hide_viewport = True

    # Auto-fit orthographic camera center & scale to the full motion union bbox (body + equipment)
    # across the entire rep cycle so heads, feet, hands, and props NEVER clip the viewport edges!
    bpy.context.view_layer.update()
    cam_inv = cam_obj.matrix_world.inverted()
    deps_fit = bpy.context.evaluated_depsgraph_get()
    min_cx = min_cy = 1e9
    max_cx = max_cy = -1e9
    fit_ts = (0.0, 0.167, 0.333, 0.5, 0.667, 0.833) if arch in CYCLIC_ARCHETYPES else (0.0, 0.25, 0.5, 0.75, 1.0)
    for t_fit in fit_ts:
        _pose_frame(t_fit)
        deps_fit.update()
        ev_b = body.evaluated_get(deps_fit)
        m_b = ev_b.to_mesh()
        m_w = body.matrix_world
        for v in m_b.vertices:
            c = cam_inv @ (m_w @ v.co)
            if c.x < min_cx:
                min_cx = c.x
            if c.x > max_cx:
                max_cx = c.x
            if c.y < min_cy:
                min_cy = c.y
            if c.y > max_cy:
                max_cy = c.y
        ev_b.to_mesh_clear()
        for eq_obj in equip_objs:
            if eq_obj is None or eq_obj.type != "MESH" or eq_obj.hide_render:
                continue
            eq_mw = eq_obj.matrix_world
            for v in eq_obj.data.vertices:
                c = cam_inv @ (eq_mw @ v.co)
                if c.x < min_cx:
                    min_cx = c.x
                if c.x > max_cx:
                    max_cx = c.x
                if c.y < min_cy:
                    min_cy = c.y
                if c.y > max_cy:
                    max_cy = c.y
    if max_cx > min_cx and max_cy > min_cy:
        cx_mid = 0.5 * (min_cx + max_cx)
        cy_mid = 0.5 * (min_cy + max_cy)
        cam_rot = cam_obj.matrix_world.to_3x3()
        cam_obj.location = cam_obj.location + cam_rot @ Vector((cx_mid, cy_mid, 0.0))
        aspect = float(args.width) / max(1.0, float(args.height))
        span_x = max_cx - min_cx
        span_y = max_cy - min_cy
        # Guaranteed >= 7% vertical margin (or per-spec verticalFill) & >= 10% horizontal margin (outer gutter for form-cue pins!)
        # With sensor_fit="VERTICAL", ortho_scale is exact viewport height in world meters.
        v_fill = float(spec.get("verticalFill", 0.86))
        cam_obj.data.ortho_scale = max(1.45, span_y / v_fill, span_x / (aspect * 0.80))
        bpy.context.view_layer.update()

    # Measure motion arrow start (t=0) and peak (t=1 or archetype-specific cyclic peak), preserving .L/.R side!
    motion_joint_spec = str(spec.get("motionArrowJoint", "hand.L"))
    _pose_frame(0.0)
    a0, _ = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body)
    arrow_from = _project_pt(scene, cam_obj, _motion_joint_world_pt(arm_obj, motion_joint_spec))

    peak_t = _peak_t_for_archetype(arch)
    _pose_frame(peak_t)
    a1, _ = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body)
    arrow_to = _project_pt(scene, cam_obj, _motion_joint_world_pt(arm_obj, motion_joint_spec))

    preview_idx = max(0, min(frames - 1, int(round(frames * spec.get("previewFraction", 0.45)))))
    indices_to_render = sorted(set(indices + ([preview_idx] if not args.frame_indices.strip() else [])))

    preview_anchors = a0
    preview_bbox = [0.25, 0.05, 0.75, 0.95]
    frame_anchors: list[dict[str, list[float]]] = [{} for _ in range(frames)]

    # 1. Beauty pass
    for idx in indices_to_render:
        t_val = _rep_t_for(idx)
        c_val = float(idx) / float(frames)
        _pose_frame(t_val, cycle_t=c_val)
        cur_anchors, cur_bbox = _extract_frame_anchors_and_bbox(scene, cam_obj, arm_obj, body)
        if 0 <= idx < frames:
            frame_anchors[idx] = {k: [round(v[0], 3), round(v[1], 3)] for k, v in cur_anchors.items()}
        if idx == preview_idx:
            preview_anchors, preview_bbox = cur_anchors, cur_bbox
        out_png = work_ex / f"frame_{idx:02d}.png"
        scene.render.filepath = str(out_png)
        bpy.ops.render.render(write_still=True)

    # 2. Crisp emission anatomical muscle-ID mask pass using Level-1 BodyMaskMesh (1 sample, 0 bounces)
    m_scale = max(0.25, min(1.0, float(getattr(args, "mask_scale", 0.5))))
    mask_w = max(64, int(round(int(args.width) * m_scale)))
    mask_h = max(64, int(round(int(args.height) * m_scale)))
    if not args.skip_mask:
        body.hide_render = True
        # Keep body.hide_viewport = False so _body_min_z(body) evaluates the posed Armature identically
        # between beauty and mask passes (hiding body from viewport freezes its evaluated mesh and desyncs floor/mat poses!).
        body.hide_viewport = False
        body_mask.hide_viewport = False
        body_mask.hide_render = False
        _apply_mask_materials(body_mask, eyes, equip_objs, mask_labels)
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.render.threads_mode = "FIXED"
        scene.render.threads = max(1, int(args.threads))
        scene.render.resolution_x = mask_w
        scene.render.resolution_y = mask_h
        scene.cycles.samples = 1
        scene.cycles.use_denoising = False
        scene.cycles.max_bounces = 0
        scene.cycles.pixel_filter_type = "BOX"
        scene.cycles.filter_width = 0.01
        scene.render.dither_intensity = 0.0
        for idx in indices_to_render:
            t_val = _rep_t_for(idx)
            c_val = float(idx) / float(frames)
            _pose_frame(t_val, cycle_t=c_val)
            out_mask = work_ex / f"mask_{idx:02d}.png"
            scene.render.filepath = str(out_mask)
            bpy.ops.render.render(write_still=True)

    meta = {
        "id": ex_key,
        "gender": g_key,
        "archetype": arch,
        "name": spec["name"],
        "width": args.width,
        "height": args.height,
        "maskWidth": mask_w,
        "maskHeight": mask_h,
        "frames": frames,
        "renderedIndices": indices_to_render,
        "previewIdx": preview_idx,
        "primaryMuscles": spec["primaryMuscles"],
        "secondaryMuscles": spec["secondaryMuscles"],
        "maskOrder": MASK_ORDER,
        "subjectBbox": preview_bbox,
        "anchors": preview_anchors,
        "frameAnchors": frame_anchors if not args.frame_indices.strip() else [],
        "motionArrow": {"from": arrow_from, "to": arrow_to},
    }
    (work_ex / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"RENDERED_DEMO3D id={ex_key} frames={len(indices_to_render)} mask={not args.skip_mask}", flush=True)
    return meta


def main() -> int:
    args = _parse_args()
    args.work_dir.mkdir(parents=True, exist_ok=True)
    bundle_path = args.bundle.strip() or str(bpy.data.filepath)
    req_ids = [x.strip() for x in args.exercises.split(",") if x.strip()]
    for ex_key in req_ids:
        render_exercise(ex_key, args, bundle_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
