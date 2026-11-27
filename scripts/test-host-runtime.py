#!/usr/bin/env python3
"""Real extracted workers with scoped vault data and injected hardware helpers."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from integration_test_host import resolve_host_root
ROOT = Path(__file__).resolve().parents[1]
HOST = resolve_host_root(ROOT)
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import run_qs, private_wayland
spec = importlib.util.spec_from_file_location("installer", ROOT / "scripts/install.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)

with tempfile.TemporaryDirectory(prefix="alis-intergration-native-") as name:
    private = Path(name)
    shell = private / "shell"
    shell.mkdir()
    for entry in ("services","modules","GlobalStates.qml","qmldir","scripts","defaults","translations","assets"):
        (shell / entry).symlink_to(HOST / entry)
    calls = private / "helper-calls.jsonl"
    helper = private / "fixture-helper"
    helper.write_text("#!/usr/bin/python3\nimport json,sys\nfrom pathlib import Path\n"
                      + "with Path("+repr(str(calls))+").open('a') as f:f.write(json.dumps(sys.argv[1:])+chr(10))\n"
                      + "print(json.dumps({'schema':1,'available':False,'supported':False,'configAvailable':False,'enabled':False,'active':False,'managed':False,'stateKnown':False,'statusReason':'fixture','reason':'fixture','effective':{},'managedValues':{}}))\n")
    helper.chmod(0o755)
    package = private / "data/alis-intergration/releases/fixture"
    package.parent.mkdir(parents=True)
    installer.assemble(ROOT, package, "f"*40)
    (private / "data/alis-intergration/current").symlink_to("releases/fixture")
    vault = private / "Vault có spaces"
    (vault / ".nexus").mkdir(parents=True)
    (vault / ".nexus/appearance.json").write_text(json.dumps({"cssTheme":"Fixture","enabledCssSnippets":[]}))
    managed = vault / "Managed.md"
    managed.write_text("# Todo\n<!-- alis:todo:start -->\n- [ ] first\n<!-- alis:todo:end -->\n")
    (vault / "Daily.md").write_text("## Tasks\n- [ ] first daily\n## Notes\n")
    sr_dir = private / "state/quickshell/user"
    sr_dir.mkdir(parents=True, exist_ok=True)
    (sr_dir / "spaced-repetition.json").write_text(json.dumps({
        "schemaVersion": 5,
        "lexiconRevision": 2,
        "nextId": 12,
        "retainedStorageFields": {"lexiconRevision": 2},
        "historyByDay": {},
        "cards": [
            {
                "id": "1",
                "category": "vocabulary",
                "language": "en",
                "term": "ubiquitous",
                "meaning": "present everywhere",
                "deck": "General",
                "level": "C1",
                "createdAt": 1700000000000,
                "dueAt": 1700000000000,
            },
            {
                "id": "2",
                "category": "vocabulary",
                "language": "en",
                "term": "ephemeral",
                "meaning": "lasting for a very short time",
                "deck": "General",
                "level": "C2",
                "createdAt": 1700000000000,
                "dueAt": 1700000000000,
            },
        ],
    }))
    config = private / "config/alis"
    config.mkdir(parents=True)
    options = json.loads((HOST / "defaults/config.json").read_text())
    options["integrations"]["alisIntergration"] = {key:False for key in ("tlp","thinkfan","nexus","spaced_repetition","exercises_tracker","alis_files","local_music")}
    options["battery"]["chargeLimit"]["enable"] = False
    options["powerProfiles"]["fanControl"]["enabled"] = False
    options["integrations"]["nexus"]["autoTheme"] = False
    options["todo"]["backend"] = "internal"
    options["todo"]["nexus"]["vaultPath"] = str(vault)
    (config / "config.json").write_text(json.dumps(options))
    (shell / "shell.qml").write_text('''
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
ShellRoot {
 id:root
 NexusTodoBackend {id:managed;active:true;vaultPath:Quickshell.env("FIXTURE_VAULT");notePath:"Managed.md"}
 DailyNoteTodoBackend {id:daily;active:true;vaultPath:Quickshell.env("FIXTURE_VAULT");folder:"";noteFormat:"Daily.md"}
 TlpPowerSettings {id:tlpUi;width:700;visible:false}
 NexusThemeSettings {id:nexusUi;width:700;visible:false}
 Loader {id:srUi;width:900;height:700;visible:false}
 Loader {id:lmUi;width:900;height:700;visible:false}
 TestCase {
  id:test;when:false;optional:true
  function check(value,message){if(!value)throw new Error(message)}
  function runChecks(){try{
   tryCompare(Config,"ready",true,4000)
   tryCompare(AlisIntergration,"available",true,4000)
   check(AlisIntergration.session===null,"package enabled itself")
   Config.setNestedValue("integrations.alisIntergration.nexus",true)
   tryVerify(()=>AlisIntergration.session!==null,2000)
   const session=AlisIntergration.session
   session.batteryHelperPath=Quickshell.env("FIXTURE_HELPER")
   session.fanHelperPath=Quickshell.env("FIXTURE_HELPER")
   Config.setNestedValues({"integrations.alisIntergration.tlp":true,"integrations.alisIntergration.thinkfan":true})
   tryCompare(TlpSettingsService,"schemaLoaded",true,3000)
   check(TlpSettingsService.categories.length>0,"external schema URI did not resolve")
   check(TlpSettingsService._array(TlpSettingsService.categories).length>0,"shared value adapter failed")
   tryVerify(()=>TlpSettingsService.statusReason==="fixture" || TlpSettingsService.statusLoaded===true,3000)
   tryVerify(()=>ThinkFanService.statusReason==="fixture" || ThinkFanService.available===true,3000)
   tryCompare(managed,"ready",true,4000)
   tryCompare(daily,"ready",true,4000)
   check(managed.list.length===1 && daily.list.length===1,"external Todo scan lost tasks")
   check(managed.addTask("added through optional host"),"managed task was not queued")
   tryVerify(()=>managed.list.length===2 && !managed.busy,4000)
   check(daily.addTask("added daily","",""),"daily task was not queued")
   tryVerify(()=>daily.list.length===2 && !daily.busy,4000)
   NexusTheme.inspect()
   tryVerify(()=>NexusTheme.info.activeTheme==="Fixture" && !NexusTheme.busy,4000)
   check(NexusTheme.error==="","external inspection failed")
   Config.setNestedValue("integrations.nexus.autoTheme",true)
   tryVerify(()=>NexusTheme.info.enabled===true && !NexusTheme.busy,4000)
   check(NexusTheme.info.activeTheme==="Fixture","optional theming changed the selected theme")
   NexusTheme.restore()
   tryVerify(()=>!NexusTheme.enabled && NexusTheme.info.enabled===false && !NexusTheme.busy,4000)
   check(Zettelkasten.capture("Fixture note","Only synthetic content"),"capture was not queued")
   tryVerify(()=>Zettelkasten.lastCreatedFullPath.length>0 && !Zettelkasten.busy,4000)
   check(Zettelkasten.lastCreatedFullPath.startsWith(Quickshell.env("FIXTURE_VAULT")+"/"),"capture escaped its synthetic vault")
   Config.setNestedValue("integrations.alisIntergration.spaced_repetition",true)
   AlisIntergration.demandSpacedRepetition()
   tryVerify(()=>AlisIntergration.spacedRepetition!==null,4000)
   AlisIntergration.spacedRepetition.ensureLoaded()
   tryVerify(()=>AlisIntergration.spacedRepetition.ready===true,4000)
   check(AlisIntergration.spacedRepetition.cards.length===2,"pre-existing spaced repetition fixture lost cards: "+AlisIntergration.spacedRepetition.cards.length)
   check(AlisIntergration.spacedRepetition.cards[0].term==="ubiquitous" && AlisIntergration.spacedRepetition.cards[1].term==="ephemeral","pre-existing spaced repetition fixture did not preserve card terms")
   srUi.source=AlisIntergration.spacedRepetitionDashboardSource()
   tryVerify(()=>srUi.status===Loader.Ready && srUi.item!==null,4000)
   check(srUi.item.backend===AlisIntergration.spacedRepetition,"DashboardSpacedRepetition did not bind live SpacedRepetition service")
   check(srUi.item.backend.cards.length===2,"DashboardSpacedRepetition UI lost cards")
   srUi.source=""
   Config.setNestedValue("integrations.alisIntergration.local_music",true)
   AlisIntergration.demandLocalMusic()
   tryVerify(()=>AlisIntergration.localMusic!==null,4000)
   check(LocalMusic.pluginInstalled && LocalMusic.pluginReady,"LocalMusic host proxy did not attach live local_music worker")
   lmUi.setSource(AlisIntergration.localMusicDashboardSource(), { backend: AlisIntergration.localMusic })
   tryVerify(()=>lmUi.status===Loader.Ready && lmUi.item!==null,4000)
   check(lmUi.item.backend===AlisIntergration.localMusic,"DashboardMusic did not bind live LocalMusic service")
   lmUi.source=""
   check(AlisIntergration.session===session,"actions rebuilt the shared session")
   Config.setNestedValues({"integrations.alisIntergration.tlp":false,"integrations.alisIntergration.thinkfan":false,"integrations.alisIntergration.nexus":false,"integrations.alisIntergration.spaced_repetition":false,"integrations.alisIntergration.local_music":false})
   tryVerify(()=>AlisIntergration.session===null && managed.implementation===null && daily.implementation===null && AlisIntergration.spacedRepetition===null && AlisIntergration.localMusic===null,2000)
   check(!managed.ready && !daily.ready && !TlpService.available && !ThinkFanService.available && !LocalMusic.pluginReady,"unload retained a worker")
   console.info("ALIS_INTERGRATION_REAL_HOST_PASS")
  }catch(error){console.error("ALIS_INTERGRATION_REAL_HOST_FAIL",error.message,error.stack,JSON.stringify({nexus:AlisIntergration.nexusEnabled,managed:{active:managed.active,configured:managed.configured,ready:managed.ready,error:managed.errorMessage,implementation:String(managed.implementation),source:AlisIntergration.backendSource("managed"),vault:managed.implementation?.vaultPath,note:managed.implementation?.notePath,helper:managed.implementation?.helperPath,busy:managed.implementation?.busy,list:managed.implementation?.list,capabilityBusy:managed.implementation?.capabilityBusy,queued:managed.implementation?._refreshQueued},daily:{ready:daily.ready,error:daily.errorMessage,implementation:String(daily.implementation)},sr:{enabled:AlisIntergration.spacedRepetitionEnabled,demanded:AlisIntergration.spacedRepetitionDemanded,service:Boolean(AlisIntergration.spacedRepetition),ready:AlisIntergration.spacedRepetition?.ready,cards:AlisIntergration.spacedRepetition?.cards?.length}}))}Qt.quit()}
 }
 Timer {interval:100;running:true;onTriggered:test.runChecks()}
}
''')
    runtime = private / "runtime"
    runtime.mkdir(mode=0o700)
    env = dict(os.environ,QT_QPA_PLATFORM="offscreen",XDG_RUNTIME_DIR=str(runtime),
               XDG_CONFIG_HOME=str(private/"config"),XDG_STATE_HOME=str(private/"state"),
               XDG_CACHE_HOME=str(private/"cache"),XDG_DATA_HOME=str(private/"data"),FIXTURE_VAULT=str(vault),FIXTURE_HELPER=str(helper))
    env.pop("NIRI_SOCKET",None)
    env.pop("HYPRLAND_INSTANCE_SIGNATURE",None)
    with private_wayland(private) as wayland_env:
        if wayland_env is None: raise SystemExit("Private Niri is required for actual integration settings")
        env.update({key:value for key,value in wayland_env.items() if key in ("WAYLAND_DISPLAY","NIRI_SOCKET","DISPLAY","XDG_RUNTIME_DIR")})
        env["QT_QPA_PLATFORM"]="wayland"
        result = run_qs(shell,env,timeout=35)
    if result.returncode or "ALIS_INTERGRATION_REAL_HOST_PASS" not in result.stdout or any(token in result.stdout for token in ("ALIS_INTERGRATION_REAL_HOST_FAIL","Property value set multiple times","TypeError:","ReferenceError:","Binding loop","Unable to assign","Failed to load configuration")):
        print(result.stdout)
        raise SystemExit(1)
    assert "added through optional host" in managed.read_text()
    assert "added daily" in (vault/"Daily.md").read_text()
    assert json.loads((vault/".nexus/appearance.json").read_text())["cssTheme"]=="Fixture"
    invocations = [json.loads(line) for line in calls.read_text().splitlines()]
    assert invocations and all(argv in (["--status"],["--config-status"]) for argv in invocations),invocations
print("ALIS_INTERGRATION_REAL_HOST_PASS real external workers/settings/URI, synthetic vault receipts, only injected status helpers, disable/unload")
