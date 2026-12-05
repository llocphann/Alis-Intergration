#!/usr/bin/env python3
"""Standardize Obsidian Vault exercise demo GIFs/WebPs on a flat neutral theme surface,
create verified reversible backups first, and add missing modern exercise notes.

Existing .md exercise notes are NEVER modified or overwritten.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ProcessPoolExecutor, as_completed
from datetime import datetime
import math
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

from PIL import Image, ImageDraw

DEFAULT_VAULT_EX_DIR = Path(
    "/home/llocphann/Shared_Documents/Obsidian-Vault/20_Personal_Life/33_Bodybuilding/Gym_n_Calisthenics_Exercises"
)
DEFAULT_BACKUP_ROOT = Path.home() / ".local/share/alis-intergration/backups"
DEFAULT_BACKUP_MEDIA_DIR = DEFAULT_BACKUP_ROOT / "vault-exercises-media-20261205-215238/media"

# Flat uniform neutral canvas (#161920), 520x347 rendered via 2x SSAA (1040x694)
OUT_W = 520
OUT_H = 347
SS = 2
BG_HEX = (22, 25, 32)       # #161920
FLOOR_RGB = (72, 82, 102)
PROP_RGB = (96, 108, 130)
BODY_RGB = (212, 218, 228)
LIMB_ACCENT_RGB = (88, 168, 228)
ARROW_RGB = (222, 104, 88)
MUTED_RGB = (138, 148, 168)

ARCHETYPES: dict[str, dict] = {
    "bench_press": {
        "prop": "bench_bar",
        "poses": [
            {"head": (-0.46, 0.14), "neck": (-0.36, 0.21), "shoulder": (-0.26, 0.21), "elbow": (-0.24, -0.02), "hand": (-0.24, -0.26), "hip": (0.14, 0.22), "knee": (0.42, 0.24), "foot": (0.46, 0.56), "propA": (-0.24, -0.26)},
            {"head": (-0.46, 0.14), "neck": (-0.36, 0.21), "shoulder": (-0.26, 0.21), "elbow": (-0.19, 0.31), "hand": (-0.23, 0.11), "hip": (0.14, 0.22), "knee": (0.42, 0.24), "foot": (0.46, 0.56), "propA": (-0.23, 0.11)},
        ],
        "arrows": [((-0.36, -0.24), (-0.36, 0.10), True)],
    },
    "incline_press": {
        "prop": "incline_bench_bar",
        "poses": [
            {"head": (-0.40, -0.26), "neck": (-0.32, -0.15), "shoulder": (-0.25, -0.08), "elbow": (-0.22, -0.32), "hand": (-0.21, -0.52), "hip": (0.06, 0.26), "knee": (0.34, 0.30), "foot": (0.40, 0.56), "propA": (-0.21, -0.52)},
            {"head": (-0.40, -0.26), "neck": (-0.32, -0.15), "shoulder": (-0.25, -0.08), "elbow": (-0.28, 0.06), "hand": (-0.20, -0.12), "hip": (0.06, 0.26), "knee": (0.34, 0.30), "foot": (0.40, 0.56), "propA": (-0.20, -0.12)},
        ],
        "arrows": [((-0.34, -0.50), (-0.34, -0.12), True)],
    },
    "pushup": {
        "prop": "floor",
        "poses": [
            {"head": (-0.48, 0.02), "neck": (-0.38, 0.09), "shoulder": (-0.31, 0.13), "elbow": (-0.31, 0.34), "hand": (-0.31, 0.55), "hip": (0.10, 0.30), "knee": (0.36, 0.43), "foot": (0.58, 0.55)},
            {"head": (-0.50, 0.31), "neck": (-0.39, 0.37), "shoulder": (-0.31, 0.40), "elbow": (-0.18, 0.43), "hand": (-0.31, 0.55), "hip": (0.10, 0.46), "knee": (0.36, 0.50), "foot": (0.58, 0.55)},
        ],
        "arrows": [((-0.46, 0.10), (-0.46, 0.42), True)],
    },
    "dip": {
        "prop": "dip_bars",
        "poses": [
            {"head": (-0.02, -0.44), "neck": (-0.04, -0.32), "shoulder": (-0.05, -0.22), "elbow": (-0.05, -0.02), "hand": (-0.05, 0.14), "hip": (-0.02, 0.18), "knee": (0.02, 0.42), "foot": (0.08, 0.55)},
            {"head": (-0.08, -0.22), "neck": (-0.09, -0.10), "shoulder": (-0.10, 0.02), "elbow": (0.08, 0.06), "hand": (-0.05, 0.14), "hip": (0.02, 0.32), "knee": (0.05, 0.48), "foot": (0.12, 0.56)},
        ],
        "arrows": [((-0.24, -0.22), (-0.24, 0.06), True)],
    },
    "chest_fly": {
        "prop": "bench_line",
        "poses": [
            {"head": (0.0, -0.40), "neck": (0.0, -0.28), "shoulder": (0.0, -0.16), "elbow": (-0.38, -0.12), "hand": (-0.56, -0.06), "hip": (0.0, 0.16), "knee": (-0.14, 0.38), "foot": (-0.16, 0.56), "handR": (0.56, -0.06), "elbowR": (0.38, -0.12)},
            {"head": (0.0, -0.40), "neck": (0.0, -0.28), "shoulder": (0.0, -0.16), "elbow": (-0.18, -0.14), "hand": (-0.05, -0.14), "hip": (0.0, 0.16), "knee": (-0.14, 0.38), "foot": (-0.16, 0.56), "handR": (0.05, -0.14), "elbowR": (0.18, -0.14)},
        ],
        "arrows": [((-0.54, -0.14), (-0.08, -0.18), True), ((0.54, -0.14), (0.08, -0.18), True)],
    },
    "squat": {
        "prop": "floor",
        "poses": [
            {"head": (0.02, -0.48), "neck": (0.01, -0.36), "shoulder": (0.0, -0.28), "elbow": (-0.08, -0.14), "hand": (-0.04, -0.29), "hip": (-0.02, 0.08), "knee": (0.04, 0.34), "foot": (0.05, 0.56), "propA": (-0.04, -0.30)},
            {"head": (-0.06, -0.14), "neck": (-0.10, -0.02), "shoulder": (-0.12, 0.05), "elbow": (-0.20, 0.18), "hand": (-0.14, 0.04), "hip": (-0.24, 0.30), "knee": (0.16, 0.31), "foot": (0.05, 0.56), "propA": (-0.14, 0.03)},
        ],
        "arrows": [((-0.38, 0.04), (-0.38, 0.32), True)],
    },
    "split_squat": {
        "prop": "floor_bench_rear",
        "poses": [
            {"head": (0.06, -0.44), "neck": (0.05, -0.32), "shoulder": (0.05, -0.22), "elbow": (0.05, -0.04), "hand": (0.06, 0.14), "hip": (0.04, 0.08), "knee": (0.22, 0.34), "foot": (0.24, 0.56), "kneeBack": (-0.14, 0.32), "footBack": (-0.34, 0.30)},
            {"head": (0.04, -0.18), "neck": (0.03, -0.06), "shoulder": (0.03, 0.04), "elbow": (0.03, 0.22), "hand": (0.04, 0.38), "hip": (0.02, 0.32), "knee": (0.24, 0.34), "foot": (0.24, 0.56), "kneeBack": (-0.08, 0.50), "footBack": (-0.34, 0.30)},
        ],
        "arrows": [((-0.08, 0.06), (-0.08, 0.34), True)],
    },
    "hinge_rdl": {
        "prop": "floor",
        "poses": [
            {"head": (0.02, -0.48), "neck": (0.01, -0.36), "shoulder": (0.0, -0.26), "elbow": (0.04, -0.06), "hand": (0.07, 0.14), "hip": (-0.02, 0.06), "knee": (0.02, 0.32), "foot": (0.04, 0.56), "propA": (0.07, 0.14)},
            {"head": (0.26, -0.08), "neck": (0.18, -0.04), "shoulder": (0.12, -0.02), "elbow": (0.13, 0.18), "hand": (0.13, 0.34), "hip": (-0.22, 0.08), "knee": (-0.02, 0.34), "foot": (0.04, 0.56), "propA": (0.13, 0.34)},
        ],
        "arrows": [((-0.02, 0.04), (-0.28, 0.08), True)],
    },
    "hip_thrust": {
        "prop": "bench_floor",
        "poses": [
            {"head": (-0.36, 0.02), "neck": (-0.26, 0.08), "shoulder": (-0.20, 0.14), "elbow": (-0.14, 0.24), "hand": (-0.02, 0.14), "hip": (-0.02, 0.42), "knee": (0.28, 0.26), "foot": (0.30, 0.56), "propA": (-0.02, 0.36)},
            {"head": (-0.34, 0.0), "neck": (-0.24, 0.08), "shoulder": (-0.20, 0.14), "elbow": (-0.12, 0.16), "hand": (0.04, 0.14), "hip": (0.04, 0.14), "knee": (0.28, 0.18), "foot": (0.30, 0.56), "propA": (0.04, 0.08)},
        ],
        "arrows": [((0.02, 0.42), (0.04, 0.12), True)],
    },
    "leg_curl_nordic": {
        "prop": "floor",
        "poses": [
            {"head": (0.24, -0.36), "neck": (0.24, -0.24), "shoulder": (0.24, -0.14), "elbow": (0.20, 0.04), "hand": (0.16, 0.14), "hip": (0.22, 0.16), "knee": (0.22, 0.54), "foot": (0.54, 0.54)},
            {"head": (-0.28, 0.32), "neck": (-0.18, 0.36), "shoulder": (-0.10, 0.38), "elbow": (-0.20, 0.46), "hand": (-0.28, 0.54), "hip": (0.06, 0.46), "knee": (0.22, 0.54), "foot": (0.54, 0.54)},
        ],
        "arrows": [((0.20, -0.28), (-0.22, 0.28), True)],
    },
    "calf_raise": {
        "prop": "block",
        "poses": [
            {"head": (0.0, -0.52), "neck": (0.0, -0.40), "shoulder": (0.0, -0.30), "elbow": (0.04, -0.12), "hand": (0.06, 0.06), "hip": (0.0, 0.04), "knee": (0.02, 0.28), "foot": (0.04, 0.50)},
            {"head": (0.0, -0.60), "neck": (0.0, -0.48), "shoulder": (0.0, -0.38), "elbow": (0.04, -0.20), "hand": (0.06, -0.02), "hip": (0.0, -0.04), "knee": (0.02, 0.20), "foot": (0.04, 0.42)},
        ],
        "arrows": [((-0.18, 0.52), (-0.18, 0.34), True)],
    },
    "pullup_lat": {
        "prop": "overhead_bar",
        "poses": [
            {"head": (0.0, -0.18), "neck": (0.0, -0.06), "shoulder": (0.0, 0.04), "elbow": (-0.12, -0.24), "hand": (-0.14, -0.50), "hip": (0.0, 0.30), "knee": (0.0, 0.48), "foot": (0.02, 0.60), "handR": (0.14, -0.50), "elbowR": (0.12, -0.24)},
            {"head": (0.0, -0.44), "neck": (0.0, -0.32), "shoulder": (0.0, -0.22), "elbow": (-0.18, -0.02), "hand": (-0.14, -0.50), "hip": (0.0, 0.08), "knee": (0.0, 0.30), "foot": (0.02, 0.46), "handR": (0.14, -0.50), "elbowR": (0.18, -0.02)},
        ],
        "arrows": [((-0.28, -0.10), (-0.28, -0.38), True)],
    },
    "row_bent": {
        "prop": "floor",
        "poses": [
            {"head": (0.24, -0.18), "neck": (0.14, -0.12), "shoulder": (0.08, -0.08), "elbow": (0.08, 0.14), "hand": (0.08, 0.32), "hip": (-0.22, 0.06), "knee": (-0.04, 0.32), "foot": (0.02, 0.56), "propA": (0.08, 0.32)},
            {"head": (0.24, -0.18), "neck": (0.14, -0.12), "shoulder": (0.08, -0.08), "elbow": (-0.10, -0.04), "hand": (-0.02, 0.08), "hip": (-0.22, 0.06), "knee": (-0.04, 0.32), "foot": (0.02, 0.56), "propA": (-0.02, 0.08)},
        ],
        "arrows": [((0.18, 0.32), (-0.02, 0.08), True)],
    },
    "face_pull": {
        "prop": "cable_high",
        "poses": [
            {"head": (0.06, -0.44), "neck": (0.05, -0.32), "shoulder": (0.05, -0.22), "elbow": (-0.14, -0.24), "hand": (-0.34, -0.26), "hip": (0.04, 0.10), "knee": (0.08, 0.34), "foot": (0.12, 0.56)},
            {"head": (0.06, -0.44), "neck": (0.05, -0.32), "shoulder": (0.05, -0.22), "elbow": (0.14, -0.26), "hand": (0.06, -0.40), "hip": (0.04, 0.10), "knee": (0.08, 0.34), "foot": (0.12, 0.56)},
        ],
        "arrows": [((-0.34, -0.28), (0.04, -0.40), True)],
    },
    "overhead_press": {
        "prop": "floor",
        "poses": [
            {"head": (-0.02, -0.46), "neck": (-0.02, -0.34), "shoulder": (-0.02, -0.24), "elbow": (0.06, -0.06), "hand": (0.04, -0.22), "hip": (-0.02, 0.10), "knee": (0.0, 0.34), "foot": (0.02, 0.56), "propA": (0.04, -0.22)},
            {"head": (0.02, -0.46), "neck": (0.01, -0.34), "shoulder": (0.0, -0.24), "elbow": (0.0, -0.42), "hand": (0.0, -0.58), "hip": (-0.02, 0.10), "knee": (0.0, 0.34), "foot": (0.02, 0.56), "propA": (0.0, -0.58)},
        ],
        "arrows": [((0.18, -0.20), (0.18, -0.58), True)],
    },
    "lateral_raise": {
        "prop": "floor",
        "poses": [
            {"head": (0.0, -0.46), "neck": (0.0, -0.34), "shoulder": (0.0, -0.24), "elbow": (-0.14, -0.04), "hand": (-0.16, 0.14), "elbowR": (0.14, -0.04), "handR": (0.16, 0.14), "hip": (0.0, 0.10), "knee": (-0.10, 0.34), "foot": (-0.12, 0.56)},
            {"head": (0.0, -0.46), "neck": (0.0, -0.34), "shoulder": (0.0, -0.24), "elbow": (-0.26, -0.24), "hand": (-0.46, -0.22), "elbowR": (0.26, -0.24), "handR": (0.46, -0.22), "hip": (0.0, 0.10), "knee": (-0.10, 0.34), "foot": (-0.12, 0.56)},
        ],
        "arrows": [((-0.20, 0.12), (-0.46, -0.24), True), ((0.20, 0.12), (0.46, -0.24), True)],
    },
    "bicep_curl": {
        "prop": "floor",
        "poses": [
            {"head": (0.0, -0.48), "neck": (0.0, -0.36), "shoulder": (0.0, -0.26), "elbow": (0.0, -0.02), "hand": (0.04, 0.20), "hip": (-0.02, 0.10), "knee": (0.0, 0.34), "foot": (0.02, 0.56)},
            {"head": (0.0, -0.48), "neck": (0.0, -0.36), "shoulder": (0.0, -0.26), "elbow": (0.02, -0.02), "hand": (0.14, -0.22), "hip": (-0.02, 0.10), "knee": (0.0, 0.34), "foot": (0.02, 0.56)},
        ],
        "arrows": [((0.12, 0.18), (0.20, -0.20), True)],
    },
    "tricep_pushdown": {
        "prop": "cable_high",
        "poses": [
            {"head": (0.04, -0.46), "neck": (0.04, -0.34), "shoulder": (0.04, -0.24), "elbow": (-0.04, -0.02), "hand": (-0.14, -0.16), "hip": (0.02, 0.10), "knee": (0.04, 0.34), "foot": (0.06, 0.56)},
            {"head": (0.04, -0.46), "neck": (0.04, -0.34), "shoulder": (0.04, -0.24), "elbow": (-0.04, -0.02), "hand": (-0.14, 0.20), "hip": (0.02, 0.10), "knee": (0.04, 0.34), "foot": (0.06, 0.56)},
        ],
        "arrows": [((-0.24, -0.14), (-0.24, 0.18), True)],
    },
    "plank_hold": {
        "prop": "floor",
        "poses": [
            {"head": (-0.46, 0.26), "neck": (-0.36, 0.32), "shoulder": (-0.28, 0.34), "elbow": (-0.28, 0.53), "hand": (-0.42, 0.55), "hip": (0.10, 0.38), "knee": (0.34, 0.46), "foot": (0.56, 0.54)},
            {"head": (-0.46, 0.24), "neck": (-0.36, 0.30), "shoulder": (-0.28, 0.32), "elbow": (-0.28, 0.53), "hand": (-0.42, 0.55), "hip": (0.10, 0.36), "knee": (0.34, 0.44), "foot": (0.56, 0.54)},
        ],
        "arrows": [((-0.32, 0.22), (0.46, 0.34), True)],
    },
    "leg_raise_dragon": {
        "prop": "overhead_bar",
        "poses": [
            {"head": (0.0, -0.32), "neck": (0.0, -0.20), "shoulder": (0.0, -0.10), "elbow": (0.02, -0.32), "hand": (0.0, -0.54), "hip": (0.0, 0.18), "knee": (0.02, 0.38), "foot": (0.04, 0.56)},
            {"head": (-0.02, -0.32), "neck": (-0.02, -0.20), "shoulder": (0.0, -0.10), "elbow": (0.02, -0.32), "hand": (0.0, -0.54), "hip": (0.04, 0.16), "knee": (0.24, -0.04), "foot": (0.38, -0.18)},
        ],
        "arrows": [((0.12, 0.50), (0.38, -0.10), True)],
    },
    "woodchopper": {
        "prop": "cable_high",
        "poses": [
            {"head": (-0.02, -0.46), "neck": (-0.02, -0.34), "shoulder": (-0.04, -0.24), "elbow": (-0.20, -0.28), "hand": (-0.34, -0.32), "hip": (0.0, 0.10), "knee": (-0.10, 0.34), "foot": (-0.14, 0.56)},
            {"head": (0.06, -0.44), "neck": (0.06, -0.32), "shoulder": (0.06, -0.22), "elbow": (0.20, 0.0), "hand": (0.32, 0.14), "hip": (0.02, 0.10), "knee": (0.12, 0.34), "foot": (0.16, 0.56)},
        ],
        "arrows": [((-0.34, -0.32), (0.32, 0.14), True)],
    },
    "ab_wheel": {
        "prop": "floor",
        "poses": [
            {"head": (0.06, -0.04), "neck": (0.08, 0.06), "shoulder": (0.10, 0.14), "elbow": (0.06, 0.34), "hand": (0.04, 0.52), "hip": (0.22, 0.24), "knee": (0.28, 0.54), "foot": (0.48, 0.54)},
            {"head": (-0.34, 0.30), "neck": (-0.26, 0.34), "shoulder": (-0.20, 0.36), "elbow": (-0.30, 0.44), "hand": (-0.42, 0.52), "hip": (0.06, 0.40), "knee": (0.28, 0.54), "foot": (0.48, 0.54)},
        ],
        "arrows": [((0.02, 0.48), (-0.42, 0.48), True)],
    },
    "dead_hang": {
        "prop": "overhead_bar",
        "poses": [
            {"head": (0.0, -0.18), "neck": (0.0, -0.06), "shoulder": (0.0, 0.04), "elbow": (-0.10, -0.24), "hand": (-0.12, -0.50), "hip": (0.0, 0.30), "knee": (0.0, 0.48), "foot": (0.02, 0.60), "handR": (0.12, -0.50), "elbowR": (0.10, -0.24)},
            {"head": (0.0, -0.22), "neck": (0.0, -0.10), "shoulder": (0.0, 0.00), "elbow": (-0.10, -0.26), "hand": (-0.12, -0.50), "hip": (0.0, 0.26), "knee": (0.0, 0.46), "foot": (0.02, 0.60), "handR": (0.12, -0.50), "elbowR": (0.10, -0.26)},
        ],
        "arrows": [((0.24, -0.06), (0.24, 0.26), True)],
    },
    "cardio_run_cycle": {
        "prop": "floor",
        "poses": [
            {"head": (0.06, -0.46), "neck": (0.04, -0.34), "shoulder": (0.02, -0.24), "elbow": (-0.10, -0.12), "hand": (0.06, -0.08), "hip": (0.0, 0.08), "knee": (0.20, 0.28), "foot": (0.12, 0.54), "kneeBack": (-0.14, 0.34), "footBack": (-0.24, 0.54)},
            {"head": (0.08, -0.48), "neck": (0.06, -0.36), "shoulder": (0.04, -0.26), "elbow": (0.14, -0.12), "hand": (0.22, -0.18), "hip": (0.02, 0.06), "knee": (-0.12, 0.30), "foot": (-0.20, 0.54), "kneeBack": (0.22, 0.28), "footBack": (0.28, 0.52)},
        ],
        "arrows": [((-0.20, -0.34), (0.22, -0.34), False)],
    },
    "mobility_stretch": {
        "prop": "floor",
        "poses": [
            {"head": (-0.12, -0.38), "neck": (-0.12, -0.26), "shoulder": (-0.12, -0.16), "elbow": (-0.24, -0.18), "hand": (-0.28, -0.34), "hip": (-0.12, 0.12), "knee": (0.14, 0.32), "foot": (0.16, 0.54), "kneeBack": (-0.14, 0.52), "footBack": (-0.42, 0.54)},
            {"head": (0.02, -0.40), "neck": (-0.02, -0.28), "shoulder": (-0.04, -0.18), "elbow": (0.14, -0.22), "hand": (0.28, -0.30), "hip": (-0.08, 0.14), "knee": (0.20, 0.34), "foot": (0.20, 0.54), "kneeBack": (-0.14, 0.52), "footBack": (-0.42, 0.54)},
        ],
        "arrows": [((-0.28, -0.34), (0.28, -0.30), True)],
    },
}

MODERN_EXERCISES: list[dict] = [
    {
        "id": "Bulgarian_Split_Squat",
        "name": "Bulgarian Split Squat",
        "level": "intermediate",
        "force": "push",
        "mechanic": "compound",
        "equipment": "dumbbell",
        "category": "strength",
        "primaryMuscles": ["quadriceps", "glutes"],
        "secondaryMuscles": ["hamstrings", "calves"],
        "steps": [
            "Stand roughly two feet in front of a flat bench and place the laces of your rear foot cleanly on the pad.",
            "Lower hips straight down under control until the front thigh reaches parallel while torso stays slightly leaned forward.",
            "Drive through the front midfoot and heel to stand tall without locking out explosively."
        ],
    },
    {
        "id": "Nordic_Hamstring_Curl",
        "name": "Nordic Hamstring Curl",
        "level": "expert",
        "force": "pull",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["hamstrings"],
        "secondaryMuscles": ["glutes", "calves"],
        "steps": [
            "Kneel on a padded surface with ankles firmly anchored under a pad or partner and hips extended in a straight line.",
            "Brace glutes and core, then resist gravity slowly as you hinge forward exclusively from the knee joint.",
            "Catch smoothly with hands on the floor if needed and press lightly back into the hamstring curl."
        ],
    },
    {
        "id": "Cable_Woodchopper",
        "name": "Cable Woodchopper",
        "level": "intermediate",
        "force": "pull",
        "mechanic": "compound",
        "equipment": "cable",
        "category": "strength",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["shoulders"],
        "steps": [
            "Stand sideways to a high cable pulley with an athletic stance and grip the handle with both hands.",
            "Rotate your ribcage and hips smoothly diagonally downward across your body while arms stay long.",
            "Control the return path against cable tension without allowing the shoulders to yank."
        ],
    },
    {
        "id": "Thoracic_Spine_Mobility",
        "name": "Thoracic Spine Mobility",
        "level": "beginner",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "stretching",
        "primaryMuscles": ["middle back", "shoulders"],
        "secondaryMuscles": ["lower back"],
        "steps": [
            "Set into a side-lying open-book or quadruped posture with lower back stable and knees bent.",
            "Exhale smoothly as you rotate your upper shoulder and chest open toward the opposite side.",
            "Pause 2 seconds at gentle end range before returning smoothly with full breath control."
        ],
    },
    {
        "id": "Wall_Sit",
        "name": "Wall Sit",
        "level": "beginner",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["quadriceps"],
        "secondaryMuscles": ["glutes", "calves"],
        "steps": [
            "Press upper and lower back flat against a smooth wall and walk feet out to shoulder width.",
            "Slide down until knees are at 90 degrees with shins vertical and weight centered through heels.",
            "Hold steady isometric tension while breathing evenly without pressing hands onto thighs."
        ],
    },
    {
        "id": "Burpee",
        "name": "Burpee",
        "level": "intermediate",
        "force": "push",
        "mechanic": "compound",
        "equipment": "body only",
        "category": "cardio",
        "primaryMuscles": ["quadriceps", "chest"],
        "secondaryMuscles": ["abdominals", "shoulders"],
        "steps": [
            "Hinge down to plant palms firmly outside feet and hop legs smoothly into a braced high plank.",
            "Touch chest cleanly or maintain strong plank alignment without sagging the lower back.",
            "Snap feet back outside hands and stand or jump vertically under rhythmic control."
        ],
    },
    {
        "id": "Bayesian_Cable_Curl",
        "name": "Bayesian Cable Curl",
        "level": "intermediate",
        "force": "pull",
        "mechanic": "isolation",
        "equipment": "cable",
        "category": "strength",
        "primaryMuscles": ["biceps"],
        "secondaryMuscles": ["forearms"],
        "steps": [
            "Face away from a low cable pulley holding the handle so your arm trails slightly behind your torso.",
            "Keep upper arm pinned behind your side to load the stretched long head of the biceps.",
            "Curl forearm upward smoothly toward shoulder height, then lower slowly into full stretch."
        ],
    },
    {
        "id": "Cable_Lateral_Raise",
        "name": "Cable Lateral Raise",
        "level": "beginner",
        "force": "push",
        "mechanic": "isolation",
        "equipment": "cable",
        "category": "strength",
        "primaryMuscles": ["shoulders"],
        "secondaryMuscles": ["traps"],
        "steps": [
            "Set pulley at wrist height beside your hip and grasp the cable crossing slightly in front.",
            "Lead with your elbow to sweep arm outward in the scapular plane up to shoulder height.",
            "Keep upper traps relaxed downward and control the eccentric all the way across."
        ],
    },
    {
        "id": "Incline_Dumbbell_Y-Raise",
        "name": "Incline Dumbbell Y-Raise",
        "level": "intermediate",
        "force": "pull",
        "mechanic": "isolation",
        "equipment": "dumbbell",
        "category": "strength",
        "primaryMuscles": ["shoulders", "middle back"],
        "secondaryMuscles": ["traps"],
        "steps": [
            "Lie chest-down on a 30-45 degree incline bench holding light dumbbells at full arm hang.",
            "Raise both arms in a Y-shape (~30 degrees outward) with thumbs pointed slightly upward.",
            "Pause cleanly squeezing lower traps and rear delts before lowering slowly."
        ],
    },
    {
        "id": "Pendlay_Row",
        "name": "Pendlay Row",
        "level": "intermediate",
        "force": "pull",
        "mechanic": "compound",
        "equipment": "barbell",
        "category": "strength",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "lower back"],
        "steps": [
            "Hinge torso nearly parallel to the floor over a barbell resting dead-stop on the ground.",
            "Brace spine rigidly and drive bar explosively into lower sternum with elbows sweeping back.",
            "Return plates smoothly all the way to the floor between every single repetition."
        ],
    },
    {
        "id": "Chest-Supported_Dumbbell_Row",
        "name": "Chest-Supported Dumbbell Row",
        "level": "beginner",
        "force": "pull",
        "mechanic": "compound",
        "equipment": "dumbbell",
        "category": "strength",
        "primaryMuscles": ["middle back", "lats"],
        "secondaryMuscles": ["biceps", "shoulders"],
        "steps": [
            "Set chest cleanly onto a 30-45 degree incline bench letting arms hang straight down.",
            "Row dumbbells smoothly back toward your hips while retracting shoulder blades together.",
            "Lower slowly into a deep scapular stretch without lifting your chest off the pad."
        ],
    },
    {
        "id": "Pec_Deck_Fly",
        "name": "Pec Deck Fly",
        "level": "beginner",
        "force": "push",
        "mechanic": "isolation",
        "equipment": "machine",
        "category": "strength",
        "primaryMuscles": ["chest"],
        "secondaryMuscles": ["shoulders"],
        "steps": [
            "Adjust seat so handles or pads line up directly across mid-chest with shoulder blades retracted.",
            "Sweep arms together in a wide hug arc until handles nearly meet at midline.",
            "Control the open stretch back to shoulder alignment without rounding shoulders forward."
        ],
    },
    {
        "id": "Reverse_Pec_Deck_Fly",
        "name": "Reverse Pec Deck Fly",
        "level": "beginner",
        "force": "pull",
        "mechanic": "isolation",
        "equipment": "machine",
        "category": "strength",
        "primaryMuscles": ["shoulders", "middle back"],
        "secondaryMuscles": ["traps"],
        "steps": [
            "Sit facing the chest pad with handles adjusted forward and arms softly bent at shoulder height.",
            "Sweep hands outward and back via rear deltoids rather than pinching traps upward.",
            "Pause cleanly at peak contraction, then control handles smoothly forward."
        ],
    },
    {
        "id": "Copenhagen_Plank",
        "name": "Copenhagen Plank",
        "level": "intermediate",
        "force": "static",
        "mechanic": "compound",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["adductors", "abdominals"],
        "secondaryMuscles": ["glutes"],
        "steps": [
            "Place top lower leg onto a bench while supporting torso on your bottom forearm directly under shoulder.",
            "Lift hips cleanly into a straight lateral plank line engaging inner thighs and obliques.",
            "Hold steady hip alignment without twisting pelvis forward or letting hips drop."
        ],
    },
    {
        "id": "Hollow_Body_Hold",
        "name": "Hollow Body Hold",
        "level": "intermediate",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["lower back"],
        "steps": [
            "Lie supine and press lower back firmly flat against the floor with no arch underneath.",
            "Curl shoulder blades and extended legs smoothly a few inches off the ground into a banana shape.",
            "Reach arms overhead if lower back stays glued to floor, breathing evenly throughout the hold."
        ],
    },
    {
        "id": "Cossack_Squat",
        "name": "Cossack Squat",
        "level": "intermediate",
        "force": "push",
        "mechanic": "compound",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["adductors", "quadriceps"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "steps": [
            "Take a wide stance and shift hips laterally onto one heel while bending that knee deeply.",
            "Keep the opposite leg completely straight with toes rotated upward to stretch the adductors.",
            "Press smoothly back to center through the working heel and alternate sides under control."
        ],
    },
    {
        "id": "Zone_2_Cycling",
        "name": "Zone 2 Cycling",
        "level": "beginner",
        "force": "static",
        "mechanic": "compound",
        "equipment": "machine",
        "category": "cardio",
        "primaryMuscles": ["quadriceps", "calves"],
        "secondaryMuscles": ["glutes", "hamstrings"],
        "steps": [
            "Adjust saddle height so knee retains a slight ~25 degree bend at bottom pedal stroke.",
            "Maintain steady aerobic cadence (75-90 RPM) in conversational Zone 2 heart rate range.",
            "Keep upper torso relaxed and pedal evenly throughout the target duration."
        ],
    },
    {
        "id": "Dragon_Flag",
        "name": "Dragon Flag",
        "level": "expert",
        "force": "pull",
        "mechanic": "compound",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["abdominals"],
        "secondaryMuscles": ["lats", "lower back"],
        "steps": [
            "Lie supine gripping a sturdy bench behind your head and pull weight onto upper shoulders.",
            "Brace full body rigid as a board from shoulders to toes with zero hip fold.",
            "Lower straight body slowly toward bench without arching lumbar spine, then lift smoothly."
        ],
    },
    {
        "id": "Landmine_Press",
        "name": "Landmine Press",
        "level": "intermediate",
        "force": "push",
        "mechanic": "compound",
        "equipment": "barbell",
        "category": "strength",
        "primaryMuscles": ["shoulders", "chest"],
        "secondaryMuscles": ["triceps", "abdominals"],
        "steps": [
            "Stand or half-kneel gripping the sleeve end of a landmine barbell tucked close to shoulder.",
            "Brace abs and glutes so ribs stay stacked vertically over pelvis.",
            "Press bar smoothly upward and forward along its natural arc to slight overhead reach."
        ],
    },
    {
        "id": "Meadows_Row",
        "name": "Meadows Row",
        "level": "intermediate",
        "force": "pull",
        "mechanic": "compound",
        "equipment": "barbell",
        "category": "strength",
        "primaryMuscles": ["lats", "middle back"],
        "secondaryMuscles": ["biceps", "forearms"],
        "steps": [
            "Stand perpendicular to a landmine sleeve in a staggered hinge, bracing non-working forearm on front knee.",
            "Grip the thick end overhand and allow shoulder blade to reach forward for a deep lat stretch.",
            "Drive elbow back and up toward hip pocket, squeezing lats forcefully before slow return."
        ],
    },
    {
        "id": "Dead_Hang",
        "name": "Dead Hang",
        "level": "beginner",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["forearms", "lats"],
        "secondaryMuscles": ["shoulders"],
        "steps": [
            "Wrap full grip with thumbs around an overhead pullup bar slightly wider than shoulder width.",
            "Relax torso vertically to lengthen shoulders and decompress the spine while breathing slowly.",
            "Avoid passive shoulder jamming by keeping a subtle active scapular downward set."
        ],
    },
    {
        "id": "Scapular_Wall_Slide",
        "name": "Scapular Wall Slide",
        "level": "beginner",
        "force": "push",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "stretching",
        "primaryMuscles": ["shoulders", "middle back"],
        "secondaryMuscles": ["traps"],
        "steps": [
            "Stand with lower back, upper back, and forearms resting lightly against a flat wall.",
            "Slide arms overhead into a Y position while keeping ribs down and forearms touching the wall.",
            "Control smooth descent back down into a W position while feeling upward shoulder rotation."
        ],
    },
    {
        "id": "90-90_Hip_Switch",
        "name": "90-90 Hip Switch",
        "level": "beginner",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "stretching",
        "primaryMuscles": ["glutes", "adductors"],
        "secondaryMuscles": ["abductors"],
        "steps": [
            "Sit tall with both knees bent 90 degrees—front shin across midline, rear shin out to side.",
            "Keep heels anchored into the floor and rotate both knees smoothly across center to flip sides.",
            "Maintain upright torso posture throughout the transition to mobilize hip rotation."
        ],
    },
    {
        "id": "Bird_Dog",
        "name": "Bird Dog",
        "level": "beginner",
        "force": "static",
        "mechanic": "compound",
        "equipment": "body only",
        "category": "strength",
        "primaryMuscles": ["lower back", "glutes"],
        "secondaryMuscles": ["abdominals"],
        "steps": [
            "Begin on hands and knees with wrists under shoulders, knees under hips, and neutral spine.",
            "Extend opposite arm forward and opposite leg straight backward simultaneously without pelvis shift.",
            "Pause 2 seconds reaching long, then return smoothly under deep core control."
        ],
    },
    {
        "id": "Pigeon_Stretch",
        "name": "Pigeon Stretch",
        "level": "beginner",
        "force": "static",
        "mechanic": "isolation",
        "equipment": "body only",
        "category": "stretching",
        "primaryMuscles": ["glutes"],
        "secondaryMuscles": ["hamstrings", "adductors"],
        "steps": [
            "Bring one knee forward outside the hip with shin angled comfortably and extend rear leg straight back.",
            "Square hips level toward the mat rather than collapsing completely onto one glute.",
            "Breathe slowly into the glute stretch for 30-60 seconds per side."
        ],
    },
]


def _resolve_arch_key(name: str, category: str = "", equipment: str = "", primary_muscles: str = "") -> str:
    text = str(name or "").strip().lower()
    if not text:
        text = str(category or "").lower()
    checks = [
        (r"\bdead hang\b", "dead_hang"),
        (r"nordic|leg curl|glute ham|hamstring curl", "leg_curl_nordic"),
        (r"hip thrust|glute bridge|glute kickback|pull through|frog pump|\bbridge\b", "hip_thrust"),
        (r"\bcalf\b|\bcalves\b", "calf_raise"),
        (r"pull-?up|pullup|chin-?up|pulldown|muscle-?up", "pullup_lat"),
        (r"face pull|reverse pec|rear delt|pull-?apart|external rotation|internal rotation", "face_pull"),
        (r"lateral raise|y-?raise|front raise|upright row|deltoid raise|scaption|cuban press", "lateral_raise"),
        (r"\bcurls?\b|\bcurl\b|preacher", "bicep_curl"),
        (r"tricep|pushdown|skull\s?crusher|kickback|french press|tate press|jm press", "tricep_pushdown"),
        (r"pec deck|chest fly|cable crossover|dumbbell fly|butterfly|\bflye?s?\b", "chest_fly"),
        (r"\brows?\b|\brow\b|pendlay|meadows|inverted row|t-bar|kroc|seal row", "row_bent"),
        (r"push-?up|pushup", "pushup"),
        (r"\bdips?\b", "dip"),
        (r"overhead press|military press|shoulder press|landmine press|arnold|push press|\bjerk\b|handstand", "overhead_press"),
        (r"\b(incline|decline)\b.*\b(bench|press|chest)\b", "incline_press"),
        (r"bench press|floor press|chest press|guillotine|svend press|hex press", "bench_press"),
        (r"bulgarian|split squat|lunge|step-?up", "split_squat"),
        (r"squat|wall sit|thruster|leg press|leg extension|sissy", "squat"),
        (r"romanian|rdl|deadlift|good morning|kettlebell swing|\bclean\b|\bsnatch\b|hyperextension|back extension|rack pull|\bshrug", "hinge_rdl"),
        (r"ab roller|rollout|ab wheel", "ab_wheel"),
        (r"woodchop|wood chop|pallof|russian twist|oblique|windmill|side bend|heel toucher", "woodchopper"),
        (r"leg raise|dragon flag|toes? to bar|knee raise|v-up|sit-?up|crunch|cocoon|jackknife|flutter", "leg_raise_dragon"),
        (r"plank|dead bug|hollow body|bird dog", "plank_hold"),
        (r"run|jog|cycl|bike|rowing|jump rope|rope jump|burpee|cardio|sprint|sled|mountain climber|box jump|jumping jack|\bjump\b|elliptical|stairmaster", "cardio_run_cycle"),
        (r"stretch|mobility|thoracic|wall slide|90-90|pigeon|hip flexor|foam roll|smr|cat cow|cobra", "mobility_stretch"),
    ]
    for pattern, key in checks:
        if re.search(pattern, text):
            return key
    low_cat = str(category or "").lower()
    low_pri = str(primary_muscles or "").lower()
    if "stretch" in low_cat or "mobility" in low_cat:
        return "mobility_stretch"
    if "cardio" in low_cat or "plyometric" in low_cat:
        return "cardio_run_cycle"
    if re.search(r"quadriceps|adductors|abductors", low_pri):
        return "squat"
    if "glutes" in low_pri:
        return "hip_thrust"
    if "hamstrings" in low_pri:
        return "leg_curl_nordic"
    if "calves" in low_pri:
        return "calf_raise"
    if re.search(r"lats|middle back", low_pri):
        return "row_bent"
    if "lower back" in low_pri:
        return "hinge_rdl"
    if re.search(r"traps|neck|shoulders", low_pri):
        return "overhead_press"
    if re.search(r"biceps|forearms", low_pri):
        return "bicep_curl"
    if "triceps" in low_pri:
        return "tricep_pushdown"
    if re.search(r"abdominals|obliques", low_pri):
        return "leg_raise_dragon"
    if "chest" in low_pri:
        return "bench_press"
    return "bench_press"


def _lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def _lerp_pose(p0: dict, p1: dict, t: float) -> dict[str, tuple[float, float]]:
    out = {}
    for k, v0 in p0.items():
        v1 = p1.get(k, v0)
        out[k] = (_lerp(v0[0], v1[0], t), _lerp(v0[1], v1[1], t))
    return out


def _render_frame(arch_key: str, t: float) -> Image.Image:
    w, h = OUT_W * SS, OUT_H * SS
    img = Image.new("RGB", (w, h), BG_HEX)
    draw = ImageDraw.Draw(img)

    arch = ARCHETYPES.get(arch_key, ARCHETYPES["bench_press"])
    pose = _lerp_pose(arch["poses"][0], arch["poses"][1], t)
    scale = min(w * 0.56, h * 0.72)
    cx = w * 0.50
    cy = h * 0.50
    floor_y = cy + 0.57 * scale

    def pt(xy: tuple[float, float]) -> tuple[float, float]:
        return (cx + xy[0] * scale, cy + xy[1] * scale)

    def line(a: tuple[float, float], b: tuple[float, float], col: tuple[int, int, int], width_px: float) -> None:
        rw = max(2, int(round(width_px)))
        draw.line([a, b], fill=col, width=rw)
        rad = rw * 0.5
        for p in (a, b):
            draw.ellipse((p[0] - rad, p[1] - rad, p[0] + rad, p[1] + rad), fill=col)

    # Subtle horizon line
    draw.line([(cx - 0.82 * scale, floor_y), (cx + 0.82 * scale, floor_y)], fill=FLOOR_RGB, width=3)

    # Minimalist flat props
    prop = arch.get("prop", "floor")
    prop_w = max(4, int(round(scale * 0.018)))
    if prop in ("bench_bar", "bench_floor", "bench_line"):
        by = cy + 0.26 * scale
        line((cx - 0.36 * scale, by), (cx + 0.22 * scale, by), PROP_RGB, prop_w)
        line((cx - 0.30 * scale, by), (cx - 0.30 * scale, floor_y), PROP_RGB, prop_w)
        line((cx + 0.16 * scale, by), (cx + 0.16 * scale, floor_y), PROP_RGB, prop_w)
    elif prop == "incline_bench_bar":
        line((cx - 0.34 * scale, cy - 0.10 * scale), (cx + 0.14 * scale, cy + 0.32 * scale), PROP_RGB, prop_w)
        line((cx - 0.22 * scale, cy + 0.02 * scale), (cx - 0.22 * scale, floor_y), PROP_RGB, prop_w)
    elif prop == "overhead_bar":
        line((cx - 0.45 * scale, cy - 0.52 * scale), (cx + 0.45 * scale, cy - 0.52 * scale), PROP_RGB, prop_w)
    elif prop == "dip_bars":
        line((cx - 0.26 * scale, cy + 0.14 * scale), (cx + 0.20 * scale, cy + 0.14 * scale), PROP_RGB, prop_w)
        line((cx - 0.22 * scale, cy + 0.14 * scale), (cx - 0.22 * scale, floor_y), PROP_RGB, prop_w)
        line((cx + 0.16 * scale, cy + 0.14 * scale), (cx + 0.16 * scale, floor_y), PROP_RGB, prop_w)
    elif prop == "cable_high":
        line((cx - 0.62 * scale, cy - 0.56 * scale), (cx - 0.62 * scale, floor_y), PROP_RGB, prop_w)
        line((cx - 0.62 * scale, cy - 0.32 * scale), pt(pose["hand"]), MUTED_RGB, max(2, prop_w // 2))
    elif prop == "floor_bench_rear":
        line((cx - 0.48 * scale, cy + 0.32 * scale), (cx - 0.28 * scale, cy + 0.32 * scale), PROP_RGB, prop_w)
        line((cx - 0.38 * scale, cy + 0.32 * scale), (cx - 0.38 * scale, floor_y), PROP_RGB, prop_w)
    elif prop == "block":
        draw.rectangle((cx - 0.10 * scale, cy + 0.50 * scale, cx + 0.18 * scale, floor_y), fill=PROP_RGB)

    limb_w = max(8.0, scale * 0.056)

    # Back limbs
    if "kneeBack" in pose and "footBack" in pose:
        line(pt(pose["hip"]), pt(pose["kneeBack"]), MUTED_RGB, limb_w * 0.88)
        line(pt(pose["kneeBack"]), pt(pose["footBack"]), MUTED_RGB, limb_w * 0.80)
    if "elbowR" in pose and "handR" in pose:
        line(pt(pose["shoulder"]), pt(pose["elbowR"]), MUTED_RGB, limb_w * 0.80)
        line(pt(pose["elbowR"]), pt(pose["handR"]), MUTED_RGB, limb_w * 0.72)

    # Primary legs, torso, arms
    line(pt(pose["hip"]), pt(pose["knee"]), BODY_RGB, limb_w * 1.05)
    line(pt(pose["knee"]), pt(pose["foot"]), BODY_RGB, limb_w * 0.90)
    line(pt(pose["hip"]), pt(pose["shoulder"]), BODY_RGB, limb_w * 1.24)
    line(pt(pose["shoulder"]), pt(pose["neck"]), BODY_RGB, limb_w * 0.85)
    line(pt(pose["shoulder"]), pt(pose["elbow"]), LIMB_ACCENT_RGB, limb_w * 0.88)
    line(pt(pose["elbow"]), pt(pose["hand"]), LIMB_ACCENT_RGB, limb_w * 0.78)

    # Weight plate if present
    if "propA" in pose:
        pa = pt(pose["propA"])
        pr = max(11.0, limb_w * 1.15)
        draw.ellipse((pa[0] - pr, pa[1] - pr, pa[0] + pr, pa[1] + pr), fill=ARROW_RGB, outline=BODY_RGB, width=3)

    # Head
    hd = pt(pose["head"])
    hr = max(14.0, scale * 0.088)
    draw.ellipse((hd[0] - hr, hd[1] - hr, hd[0] + hr, hd[1] + hr), fill=BODY_RGB)

    # Movement guide arrows
    for f_xy, t_xy, bi in arch.get("arrows", []):
        p0 = pt(f_xy)
        p1 = pt(t_xy)
        draw.line([p0, p1], fill=ARROW_RGB, width=4)
        ang = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
        hl = max(14.0, scale * 0.065)
        draw.polygon(
            [
                p1,
                (p1[0] - hl * math.cos(ang - 0.48), p1[1] - hl * math.sin(ang - 0.48)),
                (p1[0] - hl * math.cos(ang + 0.48), p1[1] - hl * math.sin(ang + 0.48)),
            ],
            fill=ARROW_RGB,
        )
        if bi:
            rang = ang + math.pi
            draw.polygon(
                [
                    p0,
                    (p0[0] - hl * math.cos(rang - 0.48), p0[1] - hl * math.sin(rang - 0.48)),
                    (p0[0] - hl * math.cos(rang + 0.48), p0[1] - hl * math.sin(rang + 0.48)),
                ],
                fill=ARROW_RGB,
            )

    return img.resize((OUT_W, OUT_H), Image.Resampling.LANCZOS)


def _atomic_write_bytes(dest: Path, writer_fn) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-demo-", suffix=dest.suffix, dir=str(dest.parent))
    os.close(fd)
    tmp_path = Path(tmp_name)
    try:
        writer_fn(tmp_path)
        os.replace(tmp_path, dest)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def _render_exercise_pair(task: tuple[str, str, str, str, str]) -> tuple[str, bool, str]:
    ex_id, arch_key, gif_path_str, webp_path_str, _name = task
    gif_path = Path(gif_path_str)
    webp_path = Path(webp_path_str)
    n_frames = 14
    frames: list[Image.Image] = []
    for i in range(n_frames):
        phase = i / float(n_frames)
        smooth_t = 0.5 - 0.5 * math.cos(phase * math.pi * 2.0)
        frames.append(_render_frame(arch_key, smooth_t))

    pal_frames = [fr.convert("P", palette=Image.Palette.ADAPTIVE, colors=32) for fr in frames]
    _atomic_write_bytes(
        gif_path,
        lambda p: pal_frames[0].save(
            p,
            format="GIF",
            save_all=True,
            append_images=pal_frames[1:],
            duration=100,
            loop=0,
            optimize=True,
        ),
    )
    peak_frame = frames[n_frames // 2]
    _atomic_write_bytes(
        webp_path,
        lambda p: peak_frame.save(p, format="WEBP", quality=88, method=4),
    )
    return ex_id, True, ""


def _parse_frontmatter_scalars(md_path: Path) -> dict[str, str]:
    text = md_path.read_text(encoding="utf-8", errors="replace")
    lines = text.splitlines()
    out: dict[str, str] = {}
    if not lines or lines[0].strip() != "---":
        return out
    current_list_key = ""
    list_vals: list[str] = []
    for line in lines[1:]:
        s = line.strip()
        if s == "---":
            break
        if s.startswith("- ") and current_list_key:
            list_vals.append(s[2:].strip().strip('"').strip("'"))
            continue
        if current_list_key:
            out[current_list_key] = ", ".join(v for v in list_vals if v)
            current_list_key = ""
            list_vals = []
        if ":" in s and not s.startswith("-"):
            k, v = s.split(":", 1)
            key = k.strip()
            val = v.strip().strip('"').strip("'")
            if not val:
                current_list_key = key
                list_vals = []
            else:
                out[key] = val
    if current_list_key and list_vals:
        out[current_list_key] = ", ".join(v for v in list_vals if v)
    return out


def create_backup(vault_ex_dir: Path, backup_root: Path) -> Path:
    ts = datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_dir = backup_root / f"vault-exercises-media-{ts}"
    backup_dir.mkdir(parents=True, exist_ok=False)

    gif_count = 0
    webp_count = 0
    for src in sorted(vault_ex_dir.rglob("*")):
        if not src.is_file() or src.is_symlink():
            continue
        low = src.name.lower()
        if not (low.endswith(".gif") or low.endswith("-preview.webp")):
            continue
        rel = src.relative_to(vault_ex_dir)
        dst = backup_dir / "media" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        if low.endswith(".gif"):
            gif_count += 1
        elif low.endswith("-preview.webp"):
            webp_count += 1

    restore_sh = backup_dir / "RESTORE.sh"
    restore_sh.write_text(
        f"""#!/usr/bin/env bash
set -euo pipefail
SRC_MEDIA="{backup_dir / 'media'}"
DST_VAULT="{vault_ex_dir}"
cp -a "$SRC_MEDIA"/. "$DST_VAULT"/
echo "Restored GIFs and -preview.webp files from {backup_dir} -> $DST_VAULT"
""",
        encoding="utf-8",
    )
    os.chmod(restore_sh, 0o755)
    print(f"BACKUP_VERIFIED dir={backup_dir} gifs={gif_count} webps={webp_count}")
    if gif_count == 0 or webp_count == 0:
        raise RuntimeError(f"Unexpected empty media backup: gifs={gif_count}, webps={webp_count}")
    return backup_dir


def add_missing_modern_exercises(vault_ex_dir: Path, dry_run: bool = False) -> tuple[int, int]:
    """Create missing modern notes with demo_status: placeholder and idempotently tag existing ones."""
    created = 0
    tagged = 0
    for item in MODERN_EXERCISES:
        ex_id = item["id"]
        note_path = vault_ex_dir / f"{ex_id}.md"
        if note_path.exists():
            # Strictly only touch modern project-created notes when missing demo_status
            raw = note_path.read_text(encoding="utf-8", errors="replace")
            lines = raw.splitlines()
            if lines and lines[0].strip() == "---":
                end_idx = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), -1)
                if end_idx > 0 and not any(ln.strip().startswith("demo_status:") for ln in lines[1:end_idx]):
                    insert_idx = next(
                        (i + 1 for i in range(1, end_idx) if lines[i].strip().startswith("animation:")),
                        end_idx,
                    )
                    new_lines = lines[:insert_idx] + ["demo_status: placeholder"] + lines[insert_idx:]
                    updated = "\n".join(new_lines) + ("\n" if raw.endswith("\n") else "")
                    if not dry_run:
                        _atomic_write_bytes(note_path, lambda p, txt=updated: p.write_text(txt, encoding="utf-8"))
                    tagged += 1
            continue
        pri_yaml = "\n".join(f"  - {m}" for m in item["primaryMuscles"]) or "  - chest"
        sec_yaml = (
            "\n" + "\n".join(f"  - {m}" for m in item["secondaryMuscles"])
            if item["secondaryMuscles"]
            else " []"
        )
        steps_md = "\n".join(f"{idx}. {step}" for idx, step in enumerate(item["steps"], 1))
        done_yaml = "\n".join("  - false" for _ in item["steps"])
        content = (
            f"---\n"
            f"id: {ex_id}\n"
            f"name: {item['name']}\n"
            f"level: {item['level']}\n"
            f"force: {item['force']}\n"
            f"mechanic: {item['mechanic']}\n"
            f"equipment: {item['equipment']}\n"
            f"category: {item['category']}\n"
            f"primaryMuscles:\n{pri_yaml}\n"
            f"secondaryMuscles:{sec_yaml}\n"
            f"tags:\n  - calisthenics\n"
            f'preview: "[[{ex_id}-preview.webp]]"\n'
            f'animation: "[[{ex_id}.gif]]"\n'
            f"demo_status: placeholder\n"
            f"images:\n"
            f'  - "[[{ex_id}.gif]]"\n'
            f"instruction_done:\n{done_yaml}\n"
            f"---\n\n"
            f"## How to Perform\n"
            f"{steps_md}\n"
        )
        if not dry_run:
            _atomic_write_bytes(note_path, lambda p, txt=content: p.write_text(txt, encoding="utf-8"))
        created += 1
    return created, tagged


def sync_media(
    vault_ex_dir: Path,
    workers: int,
    backup_media_dir: Path | None = None,
    dry_run: bool = False,
) -> tuple[int, int, int]:
    """Generate clean placeholder diagrams ONLY for modern/missing exercises without backup photos."""
    modern_ids = {item["id"] for item in MODERN_EXERCISES}
    tasks: list[tuple[str, str, str, str, str]] = []
    skipped_backed_up = 0
    for md_path in sorted(vault_ex_dir.glob("*.md")):
        fm = _parse_frontmatter_scalars(md_path)
        ex_id = fm.get("id") or md_path.stem
        has_backup = bool(backup_media_dir and (backup_media_dir / ex_id / f"{ex_id}.gif").is_file())
        if has_backup:
            skipped_backed_up += 1
            continue
        sub_dir = vault_ex_dir / ex_id
        gif_path = sub_dir / f"{ex_id}.gif"
        webp_path = sub_dir / f"{ex_id}-preview.webp"
        is_modern = ex_id in modern_ids or fm.get("demo_status") == "placeholder"
        if not is_modern and gif_path.is_file() and webp_path.is_file():
            continue
        ex_name = fm.get("name") or md_path.stem.replace("_", " ")
        arch_key = _resolve_arch_key(ex_name, fm.get("category", ""), fm.get("equipment", ""), fm.get("primaryMuscles", ""))
        tasks.append((ex_id, arch_key, str(gif_path), str(webp_path), ex_name))

    if dry_run:
        return len(tasks), 0, skipped_backed_up

    done = 0
    if workers <= 1:
        for t in tasks:
            _render_exercise_pair(t)
            done += 1
    else:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            futs = [pool.submit(_render_exercise_pair, t) for t in tasks]
            for f in as_completed(futs):
                f.result()
                done += 1
    return len(tasks), done, skipped_backed_up


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vault-ex-dir", type=Path, default=DEFAULT_VAULT_EX_DIR)
    parser.add_argument("--backup-root", type=Path, default=DEFAULT_BACKUP_ROOT)
    parser.add_argument("--backup-media-dir", type=Path, default=DEFAULT_BACKUP_MEDIA_DIR)
    parser.add_argument("--backup-only", action="store_true")
    parser.add_argument("--sync", action="store_true")
    parser.add_argument("--skip-backup", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--workers", type=int, default=max(2, min(12, os.cpu_count() or 4)))
    args = parser.parse_args()

    vault_ex_dir = args.vault_ex_dir.expanduser().resolve()
    backup_media_dir = args.backup_media_dir.expanduser().resolve()
    if not vault_ex_dir.is_dir():
        print(f"ERROR: Vault exercise directory missing: {vault_ex_dir}", file=sys.stderr)
        return 1

    if args.backup_only or (args.sync and not args.skip_backup and not args.dry_run):
        create_backup(vault_ex_dir, args.backup_root.expanduser().resolve())
        if args.backup_only:
            return 0

    if not args.sync:
        parser.print_help()
        return 0

    created, tagged = add_missing_modern_exercises(vault_ex_dir, dry_run=args.dry_run)
    total, done, skipped = sync_media(
        vault_ex_dir,
        max(1, args.workers),
        backup_media_dir=backup_media_dir if backup_media_dir.is_dir() else None,
        dry_run=args.dry_run,
    )
    print(
        f"SYNC_COMPLETE dry_run={args.dry_run} notes_added={created} notes_tagged={tagged} placeholders={done}/{total} skipped_backed_up={skipped}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
