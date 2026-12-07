# Alis-Intergration

[![Last Commit](https://img.shields.io/github/last-commit/llocphann/Alis-Intergration?style=for-the-badge&label=LAST%20COMMIT&labelColor=1e202b&color=8ad7eb&logo=git&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration/commits)
[![Stars](https://img.shields.io/github/stars/llocphann/Alis-Intergration?style=for-the-badge&label=STARS&labelColor=1e202b&color=86dbd7&logo=starship&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration/stargazers)
[![Repo Size](https://img.shields.io/github/repo-size/llocphann/Alis-Intergration?style=for-the-badge&label=SIZE&labelColor=1e202b&color=86dbce&logo=files&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration)
[![License](https://img.shields.io/github/license/llocphann/Alis-Intergration?style=for-the-badge&label=LICENSE&labelColor=1e202b&color=86dbc0&logo=gnu&logoColor=cad3f5)](LICENSE)

Optional workspace, study, fitness, and hardware plugins for [**Alis**](https://github.com/llocphann/Alis) (`hostApi: 1`). Every plugin stays disabled until installed and enabled.

## Included Plugins

- **Nexus Workspace (`nexus`)** — Obsidian-style Markdown workspace (`alis-nexus --serve`), stable tab ordering, 2D/3D Graph, Globe, Calendar, Tag Wrangler+, 3D-only Exercise cards/detail stage (`ExerciseDemo3dThumb` & `ExerciseDemoStage`), and Bases decks.
- **Alis Files (`alis_files`)** — Native Rust + GTK4 dual-pane file manager with Abyss Overlay integration, async thumbnails, QuickLook, and live Alis theming.
- **Local Music (`local_music`)** — Sonora-inspired MPD library browser (`alis-mpdd`) with synchronized LRC lyrics and 10-band Equalizer inside Dashboard.
- **Spaced Repetition (`spaced_repetition`)** — Dashboard vocabulary trainer with CEFR mastery bars, morphology hints, audio, Multiple Choice, and 7-day forecast.
- **Exercises Tracker (`exercises_tracker`)** — Borderless workout planner with drag-to-reorder (single & multi-selected rows with auto-scroll), Shift/Ctrl multi-select, title-adjacent Nexus `hub` badge, Gym & Calisthenics templates, flicker-free 360° 3D Body Map with contour-stopped measurement callouts, top-sliding Profile panel & Body Metrics (Asian/WHO BMI, WHtR, Navy BFP, FFMI, 9-State Trend), 3D-only exercise thumbnails & fixed-height enlarged Detail 3D Target Muscle stage matching workout height with single-row horizontal scrollable muscle chips across 48 rigged archetypes (`36+` Gym & Calisthenics movements with accurate equipment & upturned/closed grips), default-OFF Cues with static pose steps on toggle, full-Dashboard Large Demo stage, and two-way Nexus Journal weight sync.
- **TLP & Thinkfan (`tlp` · `thinkfan`)** — Optional battery charge thresholds, power profiles, and managed fan-curve recovery inside System Monitor.

## Visual Showcase

| Nexus Knowledge Workspace | Alis Files · Abyss Overlay |
| :---: | :---: |
| ![Nexus Workspace](docs/screenshots/nexus-workspace.png) | ![Alis Files](docs/screenshots/alis-files.png) |

| Spaced Repetition | Exercises Tracker · Fixed-Height 3D Demo |
| :---: | :---: |
| ![Spaced Repetition](docs/screenshots/spaced-repetition.png) | ![Exercises Tracker](docs/screenshots/exercises-tracker.png) |

| Exercises Tracker · Large 3D Form Demo | |
| :---: | :---: |
| ![Exercises Tracker 3D Demo](docs/screenshots/exercises-tracker-demo3d.png) | |

## Installation

```sh
python3 scripts/install.py install
python3 scripts/install.py install-all
```

```sh
python3 scripts/install.py install-plugin nexus
python3 scripts/install.py remove-plugin nexus
python3 scripts/install.py uninstall
```

## Documentation & Links

- [Compatibility & Host Contract](docs/COMPATIBILITY.md) — host API boundary, saved preference guarantees, and safety defaults
- [Alis-Intergration GitHub Issues](https://github.com/llocphann/Alis-Intergration/issues) — active integration issues and milestones
- [Alis Core Shell](https://github.com/llocphann/Alis) — Wayland host shell (`dev` / `stable`)

---

## Star History

<a href="https://www.star-history.com/#llocphann/Alis-Intergration&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=llocphann/Alis-Intergration&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=llocphann/Alis-Intergration&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=llocphann/Alis-Intergration&type=Date" />
  </picture>
</a>

---

- **Development Environment:** Developed on a ThinkPad T14 Gen 4 (Arch Linux / Niri) alongside **Alis** (`dev` / `stable`).
- **License:** GPL-3.0-or-later; optional plugin isolation preserved. See [LICENSE](LICENSE).
