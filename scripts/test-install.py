#!/usr/bin/env python3
"""Owned-link, exact-source, lightweight base, per-plugin isolation and helper staging contracts."""
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("installer", ROOT / "scripts/install.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)

with tempfile.TemporaryDirectory(prefix="alis-intergration-install-") as name:
    private = Path(name)
    source = private / "source"
    shutil.copytree(ROOT, source, ignore=shutil.ignore_patterns(".git", "__pycache__", "*.pyc"))
    for args in (("init", "-b", "main"), ("add", "."),
                 ("-c", "user.name=Fixture", "-c", "user.email=fixture@invalid", "commit", "-m", "fixture")):
        subprocess.run(["git", *args], cwd=source, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # 1. Default install() installs lightweight base only; zero plugins pre-installed.
    data = private / "data/alis-intergration"
    data.mkdir(parents=True)
    release = installer.install(data, source)
    assert (data / "current").resolve() == release
    before = (release / "manifest.json").read_bytes()
    assert installer.install(data, source) == release
    assert (release / "manifest.json").read_bytes() == before
    manifest = json.loads(before)
    assert manifest["layout"] == "base-v2"
    assert set(manifest["files"]) == {"AlisSession.qml", "LICENSE"}
    assert all(installer.digest(release / path) == digest for path, digest in manifest["files"].items())
    assert not (release / "plugins").exists()
    assert not (data / "plugins").exists()
    assert json.loads((data / "installed-plugins.json").read_text()) == {"schemaVersion": 1, "plugins": []}

    # 2. Full assemble() bundles plugins/<id>/ with exact inventories.
    full_stage = private / "full-bundle"
    installer.assemble(source, full_stage, "f" * 40)
    full_manifest = json.loads((full_stage / "manifest.json").read_text())
    assert all(installer.digest(full_stage / path) == digest for path, digest in full_manifest["files"].items())
    for required_et in (
        "plugins/exercises_tracker/modules/dashboard/DashboardExercisesTracker.qml",
        "plugins/exercises_tracker/services/ExercisesTracker.qml",
        "plugins/exercises_tracker/services/ExercisesTrackerEngine.js",
        "plugins/exercises_tracker/scripts/integrations/exercises_tracker.py",
        "plugins/local_music/modules/dashboard/DashboardMusic.qml",
        "plugins/local_music/modules/dashboard/DashboardMusicModel.js",
        "plugins/local_music/modules/settings/DashboardMusicSettings.qml",
        "plugins/local_music/services/LocalMusic.qml",
        "plugins/local_music/scripts/mpd-dispatch",
        "plugins/local_music/scripts/local_music_mpd.py",
        "plugins/local_music/scripts/local_music_lyrics.py",
        "plugins/local_music/scripts/install_local_music.py",
        "plugins/local_music/assets/alis-local-music.desktop",
    ):
        assert required_et in full_manifest["files"], f"missing {required_et} in assembled release manifest"

    def expect_reinstall_rejected(reason):
        try:
            installer.install(data, source)
        except ValueError:
            return
        raise AssertionError(reason)

    original_manifest = (release / "manifest.json").read_text()
    omitted = dict(manifest)
    omitted["files"] = {name: value for name, value in manifest["files"].items()
                        if name != "AlisSession.qml"}
    (release / "manifest.json").write_text(json.dumps(omitted))
    expect_reinstall_rejected("missing mandatory digest entry accepted")
    (release / "manifest.json").write_text(original_manifest)
    (release / "unexpected.qml").write_text("unlisted")
    expect_reinstall_rejected("unlisted release payload accepted")
    (release / "unexpected.qml").unlink()
    (release / "plugins" / "unlisted").mkdir(parents=True)
    (release / "plugins" / "unlisted" / "bad.qml").symlink_to(source / "README.md")
    expect_reinstall_rejected("linked release payload accepted")
    shutil.rmtree(release / "plugins")

    original_source_manifest = (source / "manifest.json").read_text()
    for field, value in (("hostApi", 2), ("session", "Untrusted.qml")):
        incompatible = json.loads(original_source_manifest)
        incompatible[field] = value
        (source / "manifest.json").write_text(json.dumps(incompatible))
        try:
            installer.assemble(source, private / ("invalid-" + field), "a" * 40)
            raise AssertionError("incompatible manifest accepted: " + field)
        except ValueError:
            pass
    (source / "manifest.json").write_text(original_source_manifest)

    installer.uninstall(data)
    assert not (data / "current").exists() and release.exists()
    foreign = private / "foreign"
    foreign.mkdir()
    (data / "current").symlink_to(foreign)
    for action in (lambda: installer.install(data, source), lambda: installer.uninstall(data)):
        try:
            action()
            raise AssertionError("unowned link accepted")
        except ValueError:
            pass
    assert foreign.exists()
    (data / "current").unlink()

    # 3. Independent per-plugin install/remove copies ONLY that single plugin's files.
    plugin_data = private / "plugin-data"
    rel_single, enabled = installer.install_plugin(plugin_data, "nexus", source)
    assert rel_single.is_dir() and enabled == ["nexus"]
    assert json.loads((plugin_data / "installed-plugins.json").read_text()) == {"schemaVersion": 1, "plugins": ["nexus"]}
    assert sorted(p.name for p in (plugin_data / "plugins").iterdir()) == ["nexus"]
    nexus_manifest = json.loads((plugin_data / "plugins/nexus/plugin-manifest.json").read_text())
    assert nexus_manifest["id"] == "nexus"
    assert all(installer.digest(plugin_data / "plugins/nexus" / path) == digest for path, digest in nexus_manifest["files"].items())

    _, enabled = installer.install_plugin(plugin_data, "spaced_repetition", source)
    assert enabled == ["nexus", "spaced_repetition"]
    assert sorted(p.name for p in (plugin_data / "plugins").iterdir()) == ["nexus", "spaced_repetition"]
    _, enabled = installer.install_plugin(plugin_data, "exercises_tracker", source)
    assert enabled == ["nexus", "spaced_repetition", "exercises_tracker"]
    # Simulate an older installed base manifest that predates local_music:
    # install_plugin must read source/manifest.json and auto-upgrade the stale base.
    cur_manifest_path = (plugin_data / "current").resolve() / "manifest.json"
    stale_manifest = json.loads(cur_manifest_path.read_text())
    stale_manifest["integrations"] = [k for k in stale_manifest["integrations"] if k != "local_music"]
    stale_manifest["plugins"] = [p for p in stale_manifest["plugins"] if p["id"] != "local_music"]
    stale_manifest["settings"].pop("localMusic", None)
    stale_manifest["views"].pop("localMusicDashboard", None)
    stale_manifest["scripts"].pop("localMusicInstaller", None)
    stale_manifest["sourceSha"] = "0" * 40
    cur_manifest_path.write_text(json.dumps(stale_manifest, indent=2) + "\n")
    _, enabled = installer.install_plugin(plugin_data, "local_music", source)
    assert enabled == ["nexus", "spaced_repetition", "exercises_tracker", "local_music"]
    upgraded_manifest = json.loads(((plugin_data / "current").resolve() / "manifest.json").read_text())
    assert "local_music" in upgraded_manifest["integrations"]
    assert "localMusicLoader" in ((plugin_data / "current").resolve() / "AlisSession.qml").read_text()
    lm_manifest = json.loads((plugin_data / "plugins/local_music/plugin-manifest.json").read_text())
    assert lm_manifest["id"] == "local_music"
    assert all(installer.digest(plugin_data / "plugins/local_music" / path) == digest for path, digest in lm_manifest["files"].items())
    # Verify local_music desktop asset install/uninstall never mutates plugins/local_music/
    lm_data_home = private / "lm-data-home"
    lm_bin_dir = private / "lm-bin"
    lm_cache_home = private / "lm-cache"
    lm_installer = plugin_data / "plugins/local_music/scripts/install_local_music.py"
    subprocess.run(
        ["python3", str(lm_installer), "--install", "--assets-only",
         "--bin-dir", str(lm_bin_dir), "--data-home", str(lm_data_home), "--cache-home", str(lm_cache_home)],
        check=True, stdout=subprocess.DEVNULL,
    )
    assert (lm_data_home / "applications/alis-local-music.desktop").is_file()
    assert not (plugin_data / "plugins/local_music/native/target").exists()
    assert all(installer.digest(plugin_data / "plugins/local_music" / path) == digest for path, digest in lm_manifest["files"].items())
    subprocess.run(
        ["python3", str(lm_installer), "--uninstall",
         "--bin-dir", str(lm_bin_dir), "--data-home", str(lm_data_home), "--cache-home", str(lm_cache_home)],
        check=True, stdout=subprocess.DEVNULL,
    )
    assert not (lm_data_home / "applications/alis-local-music.desktop").exists()
    enabled = installer.remove_plugin(plugin_data, "local_music")
    assert enabled == ["nexus", "spaced_repetition", "exercises_tracker"]
    assert not (plugin_data / "plugins/local_music").exists()
    try:
        installer.remove_plugin(plugin_data, "nexus")
        raise AssertionError("Built-in nexus plugin removal should be rejected")
    except ValueError:
        pass
    assert (plugin_data / "plugins/nexus").exists()
    enabled = installer.remove_plugin(plugin_data, "spaced_repetition")
    assert enabled == ["nexus", "exercises_tracker"]
    assert not (plugin_data / "plugins/spaced_repetition").exists()
    assert sorted(p.name for p in (plugin_data / "plugins").iterdir()) == ["exercises_tracker", "nexus"]
    assert (plugin_data / "current").exists()
    installer.uninstall(plugin_data)
    assert not (plugin_data / "current").exists() and not (plugin_data / "installed-plugins.json").exists()
    assert not (plugin_data / "plugins").exists()

    # Reject symlinked installed-plugins.json, symlinked plugin dir, and unknown plugin ids.
    installer.install_base(plugin_data, source)
    (plugin_data / "plugins").mkdir(exist_ok=True)
    (plugin_data / "plugins/tlp").symlink_to(foreign)
    for bad in (lambda: installer.install_plugin(plugin_data, "tlp", source),
                lambda: installer.remove_plugin(plugin_data, "tlp"),
                lambda: installer.install_plugin(plugin_data, "unknown-plugin", source)):
        try:
            bad()
            raise AssertionError("unsafe or unknown plugin action accepted")
        except ValueError:
            pass
    (plugin_data / "plugins/tlp").unlink()
    (plugin_data / "installed-plugins.json").unlink()
    (plugin_data / "installed-plugins.json").symlink_to(foreign)
    for bad in (lambda: installer.install_plugin(plugin_data, "nexus", source),
                lambda: installer.remove_plugin(plugin_data, "nexus")):
        try:
            bad()
            raise AssertionError("symlinked installed-plugins.json accepted")
        except ValueError:
            pass

    (release / "AlisSession.qml").write_text("modified")
    try:
        installer.install(data, source)
        raise AssertionError("modified release accepted")
    except ValueError:
        pass
    (source / "README.md").write_text("uncommitted")
    try:
        installer.install(data, source)
        raise AssertionError("dirty source accepted")
    except ValueError:
        pass

    # 4. Separate Makefile helper installation targets (tlp and thinkfan independently + combined).
    stage_tlp = private / "system-tlp"
    subprocess.run(["make", "install-helpers-tlp", "DESTDIR=" + str(stage_tlp), "LIBEXECDIR=/custom/libexec",
                    "POLKIT_ACTIONS_DIR=/custom/share/polkit-1/actions", "ALIS_SYSTEM_SHAREDIR=/custom/share/alis",
                    "TLP_CONFDIR=/custom/etc/tlp.d"], cwd=source, check=True, stdout=subprocess.DEVNULL)
    assert (stage_tlp / "custom/libexec/alis-battery-charge-limit").is_file()
    assert not (stage_tlp / "custom/libexec/alis-thinkfan").exists()

    stage_fan = private / "system-fan"
    subprocess.run(["make", "install-helpers-thinkfan", "DESTDIR=" + str(stage_fan), "LIBEXECDIR=/custom/libexec",
                    "POLKIT_ACTIONS_DIR=/custom/share/polkit-1/actions"], cwd=source, check=True, stdout=subprocess.DEVNULL)
    assert (stage_fan / "custom/libexec/alis-thinkfan").is_file()
    assert not (stage_fan / "custom/libexec/alis-battery-charge-limit").exists()

    stage = private / "system"
    subprocess.run(["make", "install-helpers", "DESTDIR=" + str(stage), "LIBEXECDIR=/custom/libexec",
                    "POLKIT_ACTIONS_DIR=/custom/share/polkit-1/actions", "ALIS_SYSTEM_SHAREDIR=/custom/share/alis",
                    "TLP_CONFDIR=/custom/etc/tlp.d"], cwd=source, check=True, stdout=subprocess.DEVNULL)
    assert (stage / "custom/libexec/alis-thinkfan").is_file()
    battery = stage / "custom/libexec/alis-battery-charge-limit"
    result = subprocess.run(["sh", "-ec", '. "$1"; printf "%s\\n" "$config_dir" "$config_file" "$tlp_settings_config_file" "$tlp_settings_schema"',
                             "fixture", str(battery)], check=True, text=True, capture_output=True)
    assert result.stdout.splitlines() == ["/custom/etc/tlp.d", "/custom/etc/tlp.d/99-alis-battery-charge-limit.conf",
                                          "/custom/etc/tlp.d/99-alis-tlp-settings.conf", "/custom/share/alis/tlp-settings-schema.json"]
    for feature, helper in (("battery-charge-limit", "alis-battery-charge-limit"), ("thinkfan", "alis-thinkfan")):
        policy = ET.parse(stage / "custom/share/polkit-1/actions" / ("org.alis." + feature + ".policy"))
        assert policy.find('.//annotate[@key="org.freedesktop.policykit.exec.path"]').text == "/custom/libexec/" + helper
        assert policy.find('.//allow_any').text == "no"
        assert policy.find('.//allow_inactive').text == "no"
        assert policy.find('.//allow_active').text == "yes"
    assert (stage / "custom/share/alis/tlp-settings-schema.json").is_file()
    assert not (stage / "etc").exists() and not (stage / "custom/etc").exists()

    # 5. Wave 1 installer fixes: install-all rebuilds after base-v2 at same SHA, rollback preserves backup, and prune keeps current/.previous
    subprocess.run(["git", "-C", str(source), "checkout", "--", "README.md"], check=True)
    sha_data = private / "install-all-after-base"
    base_rel = installer.install_base(sha_data, source)
    assert not (base_rel / "plugins/nexus").exists()
    full_rel = installer.install(sha_data, source, include_all_plugins=True)
    assert (full_rel / "plugins/nexus").is_dir() and json.loads((full_rel / "manifest.json").read_text())["layout"] == "split-v2"

    # Simulate failed swap in install_plugin and verify existing plugin_dest stays intact via rollback
    plugin_data2 = private / "rollback-data"
    installer.install_plugin(plugin_data2, "nexus", source)
    marker = plugin_data2 / "plugins/nexus/.rollback-marker"
    marker.write_text("keep-me", encoding="utf-8")
    real_replace = installer.os.replace
    def failing_replace(src_p, dst_p):
        if Path(dst_p) == (plugin_data2 / "plugins/nexus") and "old" not in str(src_p):
            raise OSError("Simulated swap failure")
        return real_replace(src_p, dst_p)
    installer.os.replace = failing_replace
    try:
        try:
            installer.install_plugin(plugin_data2, "nexus", source, force=True)
            raise AssertionError("Expected simulated swap failure")
        except OSError:
            pass
    finally:
        installer.os.replace = real_replace
    assert marker.is_file() and marker.read_text(encoding="utf-8") == "keep-me"

    # Prune old releases keeps current, .previous (text SHA & symlink), and newest N releases
    prune_root = private / "prune-root"
    rel_dir = prune_root / "releases"
    rel_dir.mkdir(parents=True)
    for idx in range(6):
        d = rel_dir / f"rel-{idx}"
        d.mkdir()
        (d / "f").write_text(str(idx))
    (prune_root / "current").symlink_to("releases/rel-0")
    (prune_root / ".previous").write_text("rel-1\n", encoding="utf-8")
    installer.prune_old_releases(prune_root, keep=2)
    remaining = sorted(p.name for p in rel_dir.iterdir())
    assert "rel-0" in remaining and "rel-1" in remaining and len(remaining) <= 4, remaining

    # Upgrading split-v2 -> base-v2 preserves split plugins with valid plugin-manifest.json and records .previous
    mig_data = private / "split-to-base"
    split_rel = installer.install(mig_data, source, include_all_plugins=True)
    base_rel2 = installer.install_base(mig_data, source, force=True)
    if split_rel != base_rel2:
        assert (mig_data / ".previous").read_text(encoding="utf-8").strip() == split_rel.name
    assert (mig_data / "plugins/nexus").is_dir() and (mig_data / "plugins/thinkfan").is_dir()
    for pid in ("nexus", "thinkfan"):
        pm_path = mig_data / "plugins" / pid / "plugin-manifest.json"
        assert pm_path.is_file(), f"missing migrated plugin-manifest.json for {pid}"
        pm_doc = json.loads(pm_path.read_text(encoding="utf-8"))
        assert pm_doc["schemaVersion"] == 1 and pm_doc["id"] == pid and pm_doc["hostApi"] == 1
        assert pm_doc["sourceSha"] == split_rel.name
        assert pm_doc["files"] == installer.payload_inventory(mig_data / "plugins" / pid, ignore_names=("plugin-manifest.json",))
    installed_after, explicit_after = installer.load_installed_plugins(mig_data)
    assert explicit_after and "nexus" in installed_after and "thinkfan" in installed_after

    # Backfill missing plugin-manifest.json on already-migrated non-symlink plugin dirs
    (mig_data / "plugins/thinkfan/plugin-manifest.json").unlink()
    installer.install_base(mig_data, source)
    backfilled = json.loads((mig_data / "plugins/thinkfan/plugin-manifest.json").read_text(encoding="utf-8"))
    assert backfilled["schemaVersion"] == 1 and backfilled["id"] == "thinkfan"
    assert backfilled["files"] == installer.payload_inventory(mig_data / "plugins/thinkfan", ignore_names=("plugin-manifest.json",))

    # install_plugin from split-v2 auto-upgrades layout to base-v2
    split_to_plugin = private / "split-to-plugin"
    installer.install(split_to_plugin, source, include_all_plugins=True)
    assert json.loads(((split_to_plugin / "current").resolve() / "manifest.json").read_text())["layout"] == "split-v2"
    installer.install_plugin(split_to_plugin, "thinkfan", source)
    assert json.loads(((split_to_plugin / "current").resolve() / "manifest.json").read_text())["layout"] == "base-v2"
    assert (split_to_plugin / "plugins/nexus/plugin-manifest.json").is_file()

    # Atomic rollback in install_base(force=True) preserves existing live release if swap fails
    base_rb_data = private / "base-rollback-data"
    live_base_rel = installer.install_base(base_rb_data, source)
    live_session_before = (live_base_rel / "AlisSession.qml").read_bytes()
    real_replace2 = installer.os.replace
    def failing_base_replace(src_p, dst_p):
        if Path(dst_p) == live_base_rel and "old" not in str(src_p):
            raise OSError("Simulated base swap failure")
        return real_replace2(src_p, dst_p)
    installer.os.replace = failing_base_replace
    try:
        try:
            installer.install_base(base_rb_data, source, force=True)
            raise AssertionError("Expected simulated base swap failure")
        except OSError:
            pass
    finally:
        installer.os.replace = real_replace2
    assert (live_base_rel / "AlisSession.qml").read_bytes() == live_session_before

    # 6. Dirty install_plugin records payload-hashed sourceSha in plugin-manifest.json and detects dirty manifest.json
    dirty_plugin_data = private / "dirty-plugin-sha"
    head_sha = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
    (source / "plugins/thinkfan/services/ThinkFanService.qml").write_text(
        (source / "plugins/thinkfan/services/ThinkFanService.qml").read_text(encoding="utf-8") + "\n// dirty-check\n",
        encoding="utf-8",
    )
    rel_dirty1, _ = installer.install_plugin(dirty_plugin_data, "thinkfan", source, allow_dirty=True)
    pm = json.loads((dirty_plugin_data / "plugins/thinkfan/plugin-manifest.json").read_text(encoding="utf-8"))
    assert pm["sourceSha"] != head_sha and len(pm["sourceSha"]) == 40, pm["sourceSha"]
    # Second dirty install_plugin with unchanged base does NOT reinstall base
    base_mtime_before = (rel_dirty1 / "manifest.json").stat().st_mtime_ns
    rel_dirty2, _ = installer.install_plugin(dirty_plugin_data, "thinkfan", source, allow_dirty=True)
    assert rel_dirty2 == rel_dirty1
    assert (rel_dirty1 / "manifest.json").stat().st_mtime_ns == base_mtime_before
    # Editing manifest.json in dirty tree produces a distinct dirty base sourceSha
    manifest_orig = (source / "manifest.json").read_text(encoding="utf-8")
    manifest_mod = json.loads(manifest_orig)
    manifest_mod["version"] = manifest_mod["version"] + "-dirtytest"
    (source / "manifest.json").write_text(json.dumps(manifest_mod, indent=2) + "\n", encoding="utf-8")
    rel_dirty3, _ = installer.install_plugin(dirty_plugin_data, "thinkfan", source, allow_dirty=True)
    assert rel_dirty3 != rel_dirty1
    (source / "manifest.json").write_text(manifest_orig, encoding="utf-8")
    subprocess.run(["git", "-C", str(source), "checkout", "--", "plugins/thinkfan/services/ThinkFanService.qml"], check=True)

print("ALIS_INTERGRATION_INSTALL_PASS base-v2 per-plugin-isolation exact-source immutable-release split-helpers")
