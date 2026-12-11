# Alis-Intergration

[![Last Commit](https://img.shields.io/github/last-commit/llocphann/Alis-Intergration?style=for-the-badge&label=LAST%20COMMIT&labelColor=1e202b&color=8ad7eb&logo=git&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration/commits)
[![Stars](https://img.shields.io/github/stars/llocphann/Alis-Intergration?style=for-the-badge&label=STARS&labelColor=1e202b&color=86dbd7&logo=starship&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration/stargazers)
[![Repo Size](https://img.shields.io/github/repo-size/llocphann/Alis-Intergration?style=for-the-badge&label=SIZE&labelColor=1e202b&color=86dbce&logo=files&logoColor=cad3f5)](https://github.com/llocphann/Alis-Intergration)
[![License](https://img.shields.io/github/license/llocphann/Alis-Intergration?style=for-the-badge&label=LICENSE&labelColor=1e202b&color=86dbc0&logo=gnu&logoColor=cad3f5)](LICENSE)

Optional workspace, study, fitness, and hardware plugins for [**Alis**](https://github.com/llocphann/Alis) (`hostApi: 1`). Every plugin stays disabled until installed and enabled.

## Included Plugins

- **Nexus Workspace (`nexus`)** — Obsidian-style Markdown workspace (`alis-nexus --serve` with cached `cmd_read`), adaptive Graph modes (`Constellation`, `Cortex` 3D, `Radial`, `Timeline`) with hierarchical multi-level tags, PDF viewer with auto-hiding hover toolbar, local Bases cover cache (`90_System/95_Media_Assets/`), auto-syncing Book/Dossier/Recipe/Game/Vocab Unit views, and `Demo` / `Target Muscle` (3D & 2D) exercise views.
- **Alis Files (`alis_files`)** — Native Rust + GTK4 dual-pane file manager with Abyss Overlay integration, XDG Desktop Portal (`OpenFile`/`SaveFile`/`SaveFiles`), Finder-style multi-page document preview (PDF, DOCX, ODT, RTF, XLSX, PPTX) and instant text/Markdown/HTML preview, async thumbnails, QuickLook, encrypted archive extraction, and live Alis theming.
- **Local Music (`local_music`)** — Sonora-inspired MPD library browser (`alis-mpdd` + built-in MPRIS2 bridge) with live progress/seek, synchronized LRC lyrics, and 10-band Equalizer inside Dashboard.
- **Spaced Repetition (`spaced_repetition`)** — Dashboard vocabulary trainer synced with Nexus Unit notes (CEFR mastery bars, morphology hints, audio, Multiple Choice, 7-day forecast, EN/DE routing, and Undo/Reset sync).
- **Exercises Tracker (`exercises_tracker`)** — Borderless workout planner with **Normal / Drop Set / Superset** (round-aware rest timer, drag-to-reorder superset preservation, Shift/Ctrl multi-select), instant indexed exercise search (`male_thumbs.webp` / `female_thumbs.webp`), Gym & Calisthenics templates, 3D Body Map & Body Metrics (Asian/WHO BMI, WHtR, Navy BFP, FFMI, 9-State Trend), fixed-height **`Demo`** stage (159 Male/Female biomechanically verified rigged archetypes across ~898 exercises), **`Target Muscle`** tab with Settings switch (**3D Target Muscle** | **2D Target Muscle** interactive Front/Back dual-view for Male & Female), Large Demo stage, and two-way Nexus Journal weight sync.
- **TLP & Thinkfan (`tlp` · `thinkfan`)** — Optional battery charge thresholds (including supervised discharge when above limit), `/etc/tlp.conf` safe override editing, power profiles, and managed Thinkfan suspend/resume recovery.

## Visual Showcase

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/nexus-workspace.png" alt="Nexus Workspace" /></td>
    <td width="50%"><img src="docs/screenshots/alis-files.png" alt="Alis Files" /></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/spaced-repetition.png" alt="Spaced Repetition" /></td>
    <td width="50%"><img src="docs/screenshots/exercises-tracker.png" alt="Exercises Tracker" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/exercises-tracker-demo3d.png" alt="Exercises Tracker 3D Demo" /></td>
  </tr>
</table>

## Installation

```sh
python3 scripts/install.py install
python3 scripts/install.py install-all
```

```sh
python3 scripts/install.py install-plugin exercises_tracker
python3 scripts/install.py remove-plugin exercises_tracker
python3 scripts/install.py uninstall
```

## Documentation

- [Compatibility & Host Contract](docs/COMPATIBILITY.md) — host API 1 boundary, `base-v2` release/plugin isolation, saved preference guarantees, and safety defaults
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
