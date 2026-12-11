# Alis-Intergration compatibility

The public product name is **Alis-Intergration** and its host is **Alis**.
`manifest.json` exposes these names through `name` and `host`. API 1 keeps its
existing machine identity and file layout. Changing display text requires no
data migration, backfill, directory move, permission change or worker restart.

| Contract | Preserved value and reason |
|---|---|
| Package/API identity | `id: alis-intergration`, API 1 and `AlisSession.qml`; existing hosts validate these exact entrypoints. |
| Release ownership | `$XDG_DATA_HOME/alis-intergration/releases/<sourceSha>`, `current`, `.previous`, `.install.lock`, `installed-plugins.json`, per-plugin `plugins/<id>/plugin-manifest.json`, and bundled `optional/alis-intergration`; one store and one active package. |
| Saved preferences | `integrations.alisIntergration.{tlp,thinkfan,nexus,spaced_repetition,exercises_tracker,alis_files,local_music}` remains authoritative (and optional host bridges such as `AlisCompanion`). An enabled choice survives update/removal; a missing package stays unavailable and never starts workers. |
| IPC | `alis ipc integrations refresh` and `status` are the public commands. Existing `alis ipc alis-intergration` clients address the same singleton and retain identical behavior. Older API 1 hosts can use the legacy target. |
| QML identities | Existing singleton names, `objectName` values, settings/backend entrypoints and machine test receipt tokens remain compatible. |
| Notes and Tasks | Existing `Alis/Todo.md` choices, `alis:todo` section markers, `alis_import_id`, Nexus Tasks protocol tokens and backup/lock names retain their exact bytes and meaning. Custom paths are never renamed. |
| Theme ownership | Recognized `99_Alis_Theme` snippets and their ownership headers remain legacy data contracts; the rebrand never rewrites or deletes a vault. A separately installed theme revision may support `99_Alis_Theme`. |
| Host selection | `ALIS_ROOT` is preferred; `ALIS_ROOT` and a legacy sibling host checkout remain supported test overrides. |
| System helpers | `alis-*` executables, `org.alis.*` action IDs, `/usr/share/alis`, `99-alis-*` overrides, `ALIS_SYSTEM_SHAREDIR` and the `alis-intergration-*` gateway names are installed security/ownership contracts. |

## System Helpers & Policy Pins

The installed Polkit policies (`org.alis.*.policy`) and `tlp-settings-schema.json`
remain byte-identical to the approved fixed-hash payload; their native Polkit
messages still contain legacy names as an explicit compatibility exception rather
than a new public product name. Authorization IDs, active/inactive permissions,
paths, service ownership and gateway allowlists do not change. Installed helpers
(`alis-battery-charge-limit`, `alis-thinkfan`) preserve all API 1 flags and are
SHA-256 pinned in `scripts/test-public-branding.py` (with backward-compatible
additions for supervised `--discharge-to` / `--discharge-cancel` & `forceDischarge`
status, boost `0->1` scaling-freq re-apply, and `/etc/tlp.conf` safe override
editing with rollback on failed reset in TLP, plus stale `/run/thinkfan.pid`
cleanup in Thinkfan). Display-only updates never silently reinstall system policy
or alter fan/charge state.

## Release Layout, `base-v2` Migration & Atomic Swap

Install, update, reinstall, rollback and remove use immutable release inventories
serialized under `.install.lock` (`fcntl.flock`) and an atomic `current` symlink:

- **`base-v2` layout & per-plugin isolation:** `install` / `install-base` stage the
  lightweight base (`AlisSession.qml`, `LICENSE`, `manifest.json` with
  `layout: "base-v2"`), while `install-plugin <id>` stages each plugin under
  `plugins/<id>/` with an atomically written SHA-256 `plugin-manifest.json` and
  updates `installed-plugins.json`. Combined payloads (`install-all` / `split-v2`)
  remain bounded by the host `<= 512` file and `<= 64 KiB` manifest limits.
- **Automatic migration & backfill:** Upgrading an existing `split-v2` installation
  via `install` / `install-base` / `install-plugin` automatically migrates existing
  split plugin payloads into `plugins/<id>/`, backfills missing
  `plugin-manifest.json` files on non-symlink plugin directories, and records the
  prior release SHA in `.previous`.
- **Atomic swap, symlink refusal & rollback:** Base releases and per-plugin
  installs swap directories via `_replace_dir_atomically`, restoring the live backup
  if replacement fails. Symlinked targets (`current` outside `releases/`,
  `releases/<sha>`, `plugins/`, `plugins/<id>`, `installed-plugins.json`,
  `plugin-manifest.json`, and any symlink inside releases or plugin payloads) are
  rejected. `prune_old_releases` keeps `current`, `.previous`, and the newest
  releases.
- **Data preservation:** Removal preserves releases, preferences, Todo/notes,
  credentials, custom profiles, workout/body check-in history (preserving legacy
  fields alongside Normal/Drop Set/Superset schemas), vocabulary decks (migrating
  `spacedRepetitionPath` → `nexusSpacedRepetitionPath` without dropping data), and
  vault data. Failed or interrupted activation preserves the previous owner; an
  explicit retry reuses only a fully verified release. Setup receipts with uncertain
  system effects still require inspection and acknowledgement before another action.

## Runtime Parity & Security Invariants

- **Exercises Tracker & Nexus parity:** Shared anatomy, 3D mannequin, 2D target
  muscle (`TargetMuscle2DCanvas.qml`), and 3D demo components/assets stay
  byte-identical across `plugins/exercises_tracker/` and `plugins/nexus/`
  (`159` movement archetypes / `318` Male & Female rigs across ~898 exercises,
  `male_thumbs.webp` / `female_thumbs.webp`, shared `Demo` | `Target Muscle`
  3D/2D modes), enforced by `scripts/test-parity-and-hygiene.py`.
- **Alis Files hardening:** Symlink-safe copy/move/rename & partial batch Trash
  undo partitioning (`fs_ops.rs`), FIFO-safe `inspect_item` & `0o7000` special-bit
  preservation in `set_mode` (`properties.rs`), Btrfs repair blocking, required
  drive-identity preflight on `repair_drive`, and non-block GVfs unmount guards
  (`mounts.rs` + `overlay_daemon.rs`), validated encrypted `.zip`/`.7z` extraction
  (`archive.rs`), cancellable multi-page document preview
  (`PDF`/`DOCX`/`ODT`/`RTF`/`XLSX`/`PPTX` with bounded disk cache plus text,
  Markdown, code/HTML, and CSV snippets across `doc_preview.rs` + `overlay_daemon.rs`),
  and isolated XDG Desktop Portal (`OpenFile`/`SaveFile`/`SaveFiles`) dialogs
  (`portal.rs`).
- **Nexus, Spaced Repetition & Hardware guards:** `alis-nexus --serve` snapshot
  cache invalidation (`cmd_read`), queued Nexus Unit note sync with Undo/Reset
  propagation (`nexus_vocab_sync.py`), supervised TLP discharge lock/PID cleanup,
  and Thinkfan suspend/resume state guards.

The [identifier inventory](compatibility/INT-R05-identifiers.json) records the
pre-patch source locations, hashes, provenance and replace/retain rationale.
Fixtures in `scripts/fixtures/rebrand-v1/` contain an authentic pre-patch package
and settings/Todo files persisted by the pinned pre-patch host. All records and
vault paths are synthetic; native hardware and Owner acceptance are separate.
