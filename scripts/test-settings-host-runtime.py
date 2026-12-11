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
                      + "print(json.dumps({'schema':1,'available':True,'supported':True,'configAvailable':True,'enabled':True,'tlpVersion':'1.11.0','active':False,'managed':False,'stateKnown':False,'statusReason':'fixture','reason':'fixture','effective':{'CPU_BOOST_ON_AC':'1','CPU_BOOST_ON_BAT':'0'},'managed':{}}))\n")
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
    (shell / "shell.qml").write_text(r"""
import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.settings
import qs.modules.waffle.settings as WSettings
ShellRoot {
 id:root
 readonly property var waffle:waffleHost.item
 readonly property var waffleIntegrations:waffleIntegrationHost.item
 Component.onCompleted:Quickshell.watchFiles=false
 FloatingWindow {
  id:window;visible:true;implicitWidth:1100;implicitHeight:900;color:"#111820"
  IntegrationsConfig {id:integrations;width:1100;height:parent.height}
  Loader {id:waffleIntegrationHost;width:320;height:600;visible:false;source:Quickshell.shellPath("modules/waffle/settings/pages/WIntegrationsPage.qml")}
  Loader {id:waffleHost;anchors.fill:parent;source:Quickshell.shellPath("modules/waffle/settings/pages/WTlpPage.qml");onLoaded:item.visible=false}
  ThinkfanSettings {id:fanUi;width:800;visible:false}
  TlpPowerSettings {id:classic;width:800;visible:false}
  TlpSettingRow {id:classicRow;width:800;visible:false;definition:({key:"CPU_BOOST_ON_AC",type:"select",profile:"AC",options:["0","1"]})}
  WSettings.WTlpSettingRow {id:waffleRow;width:800;visible:false;definition:classicRow.definition}
 }
 TestCase {
  id:test;when:false;optional:true
  function check(v,m){if(!v)throw new Error(m)}
  function capture(name){
   const directory=Quickshell.env("ALIS_INTEGRATION_CAPTURE_DIR")
   if(!directory)return
   wait(300)
   let finished=false
   check(integrations.grabToImage(result=>{result.saveToFile(directory+"/"+name+".png");finished=true}),"capture failed")
   tryVerify(()=>finished,2000)
  }
  function ownedRow(host,name){const item=findChild(host,name);check(item!==null,"missing optional row "+name);return item}
  function runChecks(){try{
   tryCompare(Config,"ready",true,4000);tryCompare(AlisIntergration,"available",true,4000)
   tryCompare(waffleHost,"status",Loader.Ready,2000)
   tryCompare(waffleIntegrationHost,"status",Loader.Ready,2000)
   check(AlisIntergration.session===null,"default-off package started workers")
   check(findChild(integrations,"alisIntergrationNexusTodoSettings")===null,"disabled Nexus rendered owned controls")
   const installed = AlisIntergration.installedPlugins
   const installedIds = AlisIntergration.installedPluginIds
   check(findChild(integrations,"integrationPrimaryTabs")===null,"top plugin sub-tabs should be replaced by Management cards + drill-down")
   check(waffleIntegrations.primaryTabs.length===installed.length+1,"Waffle plugin metadata count mismatch")
   check(installed.length===7 && integrations.primaryTabs.length===8,"N installed plugins must have N+1 entries")
   AlisIntergration.installedPlugins=[]
   AlisIntergration.installedPluginIds=[]
   check(integrations.primaryTabs.length===1 && integrations.activePlugin==="management","empty package did not fall back to Management")
   AlisIntergration.installedPlugins=installed.slice(0,1)
   AlisIntergration.installedPluginIds=[installed[0].id]
   check(integrations.primaryTabs.length===2,"single plugin must expose only 1 installed entry plus management")
   check(AlisIntergration.isPluginInstalled(installed[0].id) && !AlisIntergration.isPluginInstalled("nexus"),"per-plugin installed check failed")
   integrations.openPluginSettings(installed[0].id)
   check(integrations.detailOpen && integrations.selectedPluginId===installed[0].id,"opening installed plugin drill-down failed")
   AlisIntergration.installedPlugins=[]
   AlisIntergration.installedPluginIds=[]
   check(!integrations.detailOpen && findChild(integrations,"integrationInstall_"+installed[0].id)!==null,"uninstalled plugin must close detail and offer Download & Install CTA")
   integrations.openPluginSettings(installed[0].id)
   check(!integrations.detailOpen,"uninstalled plugin must NOT slide into Settings")
   AlisIntergration.installedPlugins=installed
   AlisIntergration.installedPluginIds=installedIds
   integrations.openPluginSettings(installed[0].id)
   check(integrations.detailOpen && integrations.handleEscape()===true && !integrations.detailOpen && integrations.activePlugin==="management","Escape did not close plugin drill-down")
   for(const width of [320,500,800]){
    integrations.width=width
    tryCompare(integrations,"width",width,1000);wait(50)
    const pkg=findChild(integrations,"integrationOptionalPluginsCard")
    check(pkg!==null && pkg.width>0 && pkg.width<=integrations.width+.1,"Optional Plugins card missing or overflows width "+width)
    for(const pid of ["alis_files","local_music","nexus","spaced_repetition","exercises_tracker","tlp","thinkfan"]){
     const card=findChild(integrations,"integrationPluginCard_"+pid)
     check(card!==null && card.width>0,"plugin card "+pid+" missing at width "+width)
     const rightEdge=card.mapToItem(integrations,card.width,0).x
     check(rightEdge<=integrations.width+.5,"plugin card "+pid+" visual edge "+rightEdge+" overflows width "+width)
    }
   }
   integrations.width=1100;tryCompare(integrations,"width",1100,1000)
   capture("management")
   const preferences=JSON.stringify(Config.options)
   check(classicRow.implicitHeight===0 && waffleRow.implicitHeight===0,"disabled rows started an editor")
   waffle.visible=true;wait(100);waffle.visible=false
   check(JSON.stringify(Config.options)===preferences,"disabled settings mutated preferences")
   const savedSource=JSON.stringify(Config.options.todo.nexus)
   check(Todo.backend==="nexus" && findChild(integrations,"integrationRestoreInternalTodos")===null,"built-in Nexus backend should stay canonical without obsolete internal-todo restore button")
   const enableNexus=findChild(integrations,"integrationEnableNexusButton")
   tryVerify(()=>enableNexus!==null && enableNexus.visible && enableNexus.enabled,3000)
   check(JSON.stringify(Config.options.todo.nexus)===savedSource && AlisIntergration.session===null,"disabled built-in Nexus banner changed source paths or started workers")
   enableNexus.clicked()
   tryCompare(Config.options.integrations.alisIntergration,"nexus",true,1500)
   tryVerify(()=>AlisIntergration.session!==null,2000)
   const session=AlisIntergration.session
   session.batteryHelperPath=Quickshell.env("FIXTURE_HELPER");session.fanHelperPath=Quickshell.env("FIXTURE_HELPER")
   integrations.activateSettingsSearchSection("Nexus Todo")
   check(integrations.detailOpen && integrations.selectedPluginId==="nexus","Nexus deep link failed to open detail view")
   check(integrations.capabilityTabs.length===0,"Nexus should not expose separate capability tabs")
   const capTabsRail=findChild(integrations,"integrationCapabilityTabs")
   check(!capTabsRail || !capTabsRail.visible,"Nexus capability tabs bar must stay hidden")
   tryVerify(()=>findChild(integrations,"alisIntergrationNexusSettings")!==null && findChild(integrations,"alisIntergrationNexusTodoSettings")!==null,3000)
   const vault=findChild(integrations,"nexusVaultPath"),pattern=findChild(integrations,"nexusTodoNotePattern"),heading=findChild(integrations,"nexusTodoHeading"),folder=findChild(integrations,"nexusQuickNoteFolder")
   check(vault && pattern && heading && folder,"owned Nexus/Todo/capture editors missing")
   check(vault.visible && pattern.visible && heading.visible && folder.visible,"Unified Nexus single-tab view must show vault, Todo, and Quicknotes controls together")
   capture("nexus-todo")
   pattern.text=" /Capture/My Tasks.md/ ";pattern.editingFinished()
   heading.text=" New tasks ";heading.editingFinished()
   folder.text=" Capture/Fleeting ";folder.editingFinished()
   tryCompare(Config.options.todo.nexus.dailyNote,"folder","Capture",1000)
   check(Config.options.todo.nexus.dailyNote.format==="My Tasks.md" && Config.options.todo.nexus.dailyNote.plannerHeading==="New tasks","extracted task fields lost parsing/save behavior")
   check(Config.options.notes.zettelkasten.folder==="Capture/Fleeting","extracted capture field did not save")
   integrations.activateSettingsSearchSection("Management")
   tryVerify(()=>findChild(integrations,"alisIntergrationNexusTodoSettings")===null,1000)
   integrations.activateSettingsSearchSection("Nexus Todo")
   tryVerify(()=>findChild(integrations,"nexusTodoNotePattern")!==null,2000)
   check(findChild(integrations,"nexusTodoNotePattern").text==="Capture/My Tasks.md","reopening task fields lost saved state")
   check(findChild(integrations,"nexusQuickNoteFolder").text==="Capture/Fleeting","reopening quicknotes field lost saved state")
   Config.setNestedValue("integrations.alisIntergration.exercises_tracker",true)
   integrations.openPluginSettings("exercises_tracker")
   tryVerify(()=>findChild(integrations,"alisIntergrationExercisesTrackerSettings")!==null,3000)
   integrations.closePluginDetail()
   Config.setNestedValue("integrations.alisIntergration.exercises_tracker",false)
   Config.setNestedValue("integrations.alisIntergration.alis_files",true)
   integrations.openPluginSettings("alis_files")
   tryVerify(()=>findChild(integrations,"alisIntergrationAlisFilesSettings")!==null,3000)
   integrations.closePluginDetail()
   Config.setNestedValue("integrations.alisIntergration.alis_files",false)
   const savedPageOrder=Array.from(Config.options.dashboard.pageOrder ?? ["dashboard","music","weeklyPlanner"])
   Config.setNestedValue("dashboard.pageOrder",["dashboard","weeklyPlanner"])
   Config.setNestedValue("integrations.alisIntergration.local_music",true)
   integrations.openPluginSettings("local_music")
   tryVerify(()=>findChild(integrations,"alisIntergrationLocalMusicSettings")!==null,3000)
   wait(80)
   check(!Config.options.dashboard.pageOrder.includes("music"),"opening Local Music settings mutated dashboard.pageOrder without user toggle")
   integrations.closePluginDetail()
   Config.setNestedValue("dashboard.pageOrder",savedPageOrder)
   Config.setNestedValue("integrations.alisIntergration.local_music",false)
   Config.setNestedValue("integrations.alisIntergration.tlp",true)
   tryCompare(TlpSettingsService,"schemaLoaded",true,3000)
   tryCompare(TlpSettingsService,"statusReason","fixture",3000)
   tryCompare(TlpSettingsService,"busy",false,2000)
   const previousFamily=Config.options.panelFamily
   Config.setNestedValue("panelFamily","abyss")
   classic.visible=true
   tryVerify(()=>findChild(classic,"alisIntergrationTlpPowerSettings")!==null,3000)
   const classicBody=findChild(classic,"alisIntergrationTlpPowerSettings")
   const tlpNav=findChild(classicBody,"tlpCategoryNavigator")
   const tlpRail=findChild(classicBody,"tlpCategoryRail")
   const tlpTabs=findChild(classicBody,"tlpCategoryTabs")
   check(tlpNav!==null && tlpNav.parent===classicBody && tlpRail!==null && tlpRail.visible && tlpTabs!==null && tlpTabs.taskNavigation && !tlpTabs.useAbyssPillShape,"TLP category sub-tabs did not render directly as an Abyss Panel Style rail")
   tryVerify(()=>tlpTabs.width>200,2000)
   for(const width of [360,520,800]){
    classic.width=width
    tryCompare(classic,"width",width,1000);wait(50)
    const buttons=tlpTabs.children.filter(item=>item.hasOwnProperty("modelData") && item.hasOwnProperty("toggled"))
    check(buttons.length===10 && buttons.every(button=>button.buttonText.length>0 && button.x>=-.01 && button.x+button.width<=tlpTabs.width+.1),"TLP category tabs overflow width "+width)
    check(buttons[5].width<buttons[4].width,"TLP category tabs did not size naturally to tab label content")
   }
   classicBody.filterText="CPU"
   const tlpButtons=tlpTabs.children.filter(item=>item.hasOwnProperty("modelData") && item.hasOwnProperty("toggled"))
   tlpButtons[4].clicked()
   tryCompare(classic,"selectedCategoryIndex",4,1000)
   check(tlpButtons[4].toggled && classicBody.filterText==="","TLP category tab selection did not update category or clear filter")
   classic.selectedCategoryIndex=0
   classic.visible=false
   Config.setNestedValue("panelFamily",previousFamily)
   let c=ownedRow(classicRow,"alisIntergrationTlpSettingRow"),w=ownedRow(waffleRow,"alisIntergrationWaffleTlpSettingRow")
   check(c.definition.key==="CPU_BOOST_ON_AC" && w.definition.key===c.definition.key,"required row definition lost at load")
   classicRow.definition=({key:"CPU_BOOST_ON_BAT",type:"select",profile:"BAT",options:["0","1"]})
   tryCompare(c,"settingKey","CPU_BOOST_ON_BAT",1000);tryCompare(w,"settingKey","CPU_BOOST_ON_BAT",1000)
   c.setValue("1");check(TlpSettingsService.pendingValues.CPU_BOOST_ON_BAT?.value==="1","Classic edit did not stage")
   w.unsetValue();check(TlpSettingsService.pendingValues.CPU_BOOST_ON_BAT===undefined,"Waffle unset did not inherit")
   integrations.visible=false;waffle.visible=true
   tryVerify(()=>findChild(waffle,"alisIntergrationWaffleTlpSettings")!==null,3000)
   const contents=findChild(waffle,"alisIntergrationWaffleTlpSettings")
   waffle.selectedCategoryIndex=2;tryCompare(contents,"selectedCategoryIndex",2,1000)
   contents.filterText="CPU";tryCompare(waffle,"filterText","CPU",1000)
   waffle.visible=false
   tryVerify(()=>findChild(waffle,"alisIntergrationWaffleTlpSettings")===null,1000)
   waffle.visible=true
   tryVerify(()=>findChild(waffle,"alisIntergrationWaffleTlpSettings")!==null,3000)
   check(findChild(waffle,"alisIntergrationWaffleTlpSettings").selectedCategoryIndex===2 && findChild(waffle,"alisIntergrationWaffleTlpSettings").filterText==="CPU","Waffle reopen lost category/filter")
   waffle.visible=false
   Config.setNestedValue("panelFamily","waffle")
   waffleIntegrationHost.visible=true;waffleIntegrations.activePlugin="tlp"
   tryVerify(()=>findChild(waffleIntegrations,"alisIntergrationWaffleTlpSettings")!==null,2000)
   waffleIntegrationHost.visible=false
   tryVerify(()=>findChild(waffleIntegrations,"alisIntergrationWaffleTlpSettings")===null,1000)
   Config.setNestedValue("integrations.alisIntergration.thinkfan",true)
   fanUi.visible=true
   tryVerify(()=>findChild(fanUi,"alisIntergrationThinkfanSettings")!==null,2000)
   const fanLevel=findChild(fanUi,"balancedFanLevel")
   check(fanLevel && fanLevel.from===0 && fanLevel.to===7,"owned fan editor lost safe bounds")
   fanLevel.value=2
   fanLevel.valueModified(2)
   tryCompare(Config.options.powerProfiles.fanControl,"balanced",2,1000)
   check(Config.options.powerProfiles.fanControl.enabled===false,"editing a saved level enabled hardware policy")
   fanUi.visible=false
   tryVerify(()=>findChild(fanUi,"alisIntergrationThinkfanSettings")===null,1000)
   check(AlisIntergration.session===session,"UI routes rebuilt shared workers")
   // Pending/editor notifications immediately followed by unload must be safe.
   TlpSettingsService.discard()
   Config.setNestedValues({"integrations.alisIntergration.tlp":false,"integrations.alisIntergration.nexus":false,"integrations.alisIntergration.thinkfan":false})
   tryVerify(()=>AlisIntergration.session===null,2000);wait(150)
   check(findChild(classicRow,"alisIntergrationTlpSettingRow")===null && findChild(waffleRow,"alisIntergrationWaffleTlpSettingRow")===null,"disabled rows survived")
   check(findChild(waffle,"alisIntergrationWaffleTlpSettings")===null,"disabled Waffle page survived")
   check(Config.options.todo.nexus.dailyNote.folder==="Capture" && Config.options.notes.zettelkasten.folder==="Capture/Fleeting","unload lost saved settings")
   console.info("ALIS_INTERGRATION_SETTINGS_HOST_PASS")
  }catch(e){console.error("ALIS_INTERGRATION_SETTINGS_HOST_FAIL",e.message,e.stack)}Qt.quit()}
 }
 Timer {interval:100;running:true;onTriggered:test.runChecks()}
}
""")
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
        result = run_qs(shell,env,timeout=50)
    if result.returncode or "ALIS_INTERGRATION_SETTINGS_HOST_PASS" not in result.stdout or any(token in result.stdout for token in ("ALIS_INTERGRATION_SETTINGS_HOST_FAIL","TypeError:","ReferenceError:","Binding loop","Unable to assign","Failed to load configuration","Invalid property assignment","invalid context")):
        print(result.stdout)
        raise SystemExit(1)
    invocations = [json.loads(line) for line in calls.read_text().splitlines()]
    assert invocations and all(argv in (["--status"],["--config-status"]) for argv in invocations),invocations
print("ALIS_INTERGRATION_SETTINGS_HOST_PASS Classic/Waffle rows, owned Todo/capture fields, routes, reopen and disable; injected status-only helpers")
