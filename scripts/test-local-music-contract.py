#!/usr/bin/env python3
"""Backend contract for the Dashboard MPD/MPRIS Music player."""
from __future__ import annotations
import importlib.util
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from integration_test_host import resolve_host_root

ROOT = Path(__file__).resolve().parents[1]
HOST = resolve_host_root(ROOT)
PLUGIN = ROOT / "plugins/local_music"

def read_plugin(path: str) -> str:
    return (PLUGIN / path).read_text(encoding="utf-8")
def read_host(path: str) -> str:
    return (HOST / path).read_text(encoding="utf-8")
def require(source: str, token: str, message: str) -> None:
    if token not in source:
        raise SystemExit(message)
def forbid(source: str, token: str, message: str) -> None:
    if token in source:
        raise SystemExit(message)

service = read_plugin("services/LocalMusic.qml")
view = read_plugin("modules/dashboard/DashboardMusic.qml")
sidebar = read_host("modules/sidebarLeft/SidebarLeftContent.qml")
settings = read_plugin("modules/settings/DashboardMusicSettings.qml")
config = read_host("modules/common/Config.qml")
defaults = json.loads(read_host("defaults/config.json"))
mpd = read_plugin("scripts/local_music_mpd.py")
lyrics = read_plugin("scripts/local_music_lyrics.py")
dispatch = read_plugin("scripts/mpd-dispatch")

require(config, "property JsonObject music: JsonObject {", "Config must expose sidebar.music.")
music_defaults = defaults.get("sidebar", {}).get("music", {})
for key in ("enable", "libraryFolder", "mpdHost", "mpdPort"):
    if key not in music_defaults:
        raise SystemExit(f"default config missing sidebar.music.{key}")
left_order = defaults.get("sidebar", {}).get("left", {}).get("tabOrder", [])
if "music" in left_order or "ytmusic" in left_order:
    raise SystemExit("Music navigation must belong to Dashboard.")
assert isinstance(defaults["dashboard"]["music"]["enable"],bool)
assert defaults["integrations"]["alisIntergration"]["local_music"] is True

for token in (
    'readonly property string mpdDispatchPath:',
    'readonly property string nativeDispatchPath: mpdDispatchPath',
    'root.nativeDispatchPath, "mpd", "snapshot",',
    'root.nativeDispatchPath, "mpd", "status",',
    'root.nativeDispatchPath, "mpd-daemon",',
    'command: [root.nativeDispatchPath, "mpd-subscribe"]',
    'if (event.payload && typeof event.payload === "object")',
    'function _scheduleStatusFallback(): void',
    '_lyricsProc.command = [root.nativeDispatchPath, "lyrics", path]',
    'readonly property var mprisPlayer: HostServices.MprisController.mpdPlayer',
    'HostServices.MprisController.ensureMpdMprisBridge(mpdHost, mpdPort)',
    'GlobalStates.dashboardPageId === "music"',
    'id: playbackPositionTimer',
    'function _putBoundedCache(',
    'Component.onDestruction:',
    'property var localLyricsLines: []',
    'readonly property int localLyricsActiveIndex:',
    'function enqueueTracks(tracks): void',
    'function createPlaylist(name: string, tracks): void',
    'function addTracksToPlaylist(name: string, tracks): void',
    'function startSleepTimer(minutes: int): void',
    'function cancelSleepTimer(): void',
    'id: sleepCountdownTimer',
):
    require(service, token, f"LocalMusic backend contract missing: {token}")
for forbidden in ("yt-dlp", "youtube.com", "InnerTube", "YtMusic", "--input-ipc-server", "pragma Singleton"):
    forbid(service, forbidden, f"LocalMusic backend must remain disposable MPD/local-only: {forbidden}")

require(settings, 'objectName: "alisIntergrationLocalMusicSettings"', "LocalMusic settings missing canonical objectName")

for token in (
    'exec /usr/bin/python3 "$SCRIPT_DIR/local_music_mpd.py" "$@"',
    'exec /usr/bin/python3 "$SCRIPT_DIR/local_music_lyrics.py" "$track"',
):
    require(dispatch, token, f"mpd-dispatch must retain reversible Python fallback: {token}")

# The previous Songs/Queue/Playlists tab spelling is superseded by the requested
# five-column browser. Native navigation/actions are exercised independently in
# test-dashboard-music-runtime.py; model selection/search/identity is behavioral.
subprocess.run(["node",str(ROOT/"scripts/test-dashboard-music-model.cjs")],cwd=ROOT,check=True)
for forbidden in ("YtMusic", "InnerTune", "yt-dlp", "youtube"):
    forbid(view, forbidden, f"Local Music frontend must stay local-only: {forbidden}")
forbid(sidebar,"LocalMusicView", "Sidebar must not instantiate a second Music surface.")

for token in ('client.command("listallinfo")', 'client.command("listplaylists")',
              'client.command("playlistinfo")', "def replace_queue(",
              'client.command("playlistadd", playlist_name, uri)',
              'def _load_json_list_argument(value: str)',
              'if mode in ("playlist-create", "playlist-add")',
              'if mode == "enqueue-many"'):
    require(mpd, token, f"MPD library contract missing: {token}")
for token in ("STAMP_RE", 'track.with_suffix(".lrc")',
              'track.with_suffix(".txt")', '"synced": synced'):
    require(lyrics, token, f"local lyrics helper missing: {token}")

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    track = root / "song.flac"
    track.touch()
    (root / "song.lrc").write_text(
        "[00:01.00][00:02.50]First line\n[00:04.00]Second line\n",
        encoding="utf-8",
    )
    raw = subprocess.check_output(
        [sys.executable, str(PLUGIN / "scripts/local_music_lyrics.py"), str(track)],
        text=True,
    )
    payload = json.loads(raw)
    if payload.get("status") != "ok" or payload.get("synced") is not True:
        raise SystemExit("local lyrics helper did not recognize synchronized LRC.")
    if [round(float(line["time"]), 2) for line in payload["lines"]] != [1.0, 2.5, 4.0]:
        raise SystemExit("local lyrics timestamp parsing regressed.")

spec = importlib.util.spec_from_file_location("alis_local_music_mpd", PLUGIN / "scripts/local_music_mpd.py")
if spec is None or spec.loader is None:
    raise SystemExit("could not import local_music_mpd helper")
mpd_helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mpd_helper)

with tempfile.TemporaryDirectory() as tmp:
    payload_path = Path(tmp) / "bulk-selection.json"
    bulk_uris = [
        f"Artist {i:04d}/Album {i:04d}/" + ("track-" + "x" * 72) + f"-{i:04d}.flac"
        for i in range(3000)
    ]
    encoded = json.dumps(bulk_uris)
    if len(encoded.encode("utf-8")) <= 131072:
        raise SystemExit("bulk payload fixture must exceed Linux's common per-argument limit")
    payload_path.write_text(encoded, encoding="utf-8")
    loaded = mpd_helper._load_json_list_argument("@" + str(payload_path))
    if loaded != bulk_uris:
        raise SystemExit("file-backed MPD bulk payload transport corrupted the selection")
    if mpd_helper._load_json_list_argument(json.dumps(["a.flac", "b.flac"])) != ["a.flac", "b.flac"]:
        raise SystemExit("inline MPD JSON payload compatibility regressed")

print("Local Music MPD/MPRIS + local lyrics source contract: OK")
