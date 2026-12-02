import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services as HostServices
Item {
 id:root
 property bool _live: true
 Component.onDestruction: root._live = false
 readonly property var options:Config.options?.integrations?.nexus
 readonly property bool enabled:Config.ready && (options?.autoTheme ?? false)
 readonly property bool previewActive:Boolean(HostServices.MaterialThemeLoader?.previewActive) || Boolean(GlobalStates.wallpaperSelectorOpen) || Boolean(GlobalStates.wallpaperLauncherOpen) || Boolean(GlobalStates.coverflowSelectorOpen)
 readonly property string vaultPath:HostServices.Todo.sharedVaultPath
 readonly property string configPath:options?.configPath ?? ""
 readonly property string applicationConfigPath:options?.applicationConfigPath ?? ""
 readonly property var palette:({background:hex(Appearance.m3colors.transparent ? Appearance.m3colors.m3background : Appearance.colors.colLayer0Base),foreground:hex(Appearance.m3colors.m3onSurface),accent:hex(Appearance.m3colors.m3primary)})
 readonly property string signature:JSON.stringify({vault:vaultPath,config:configPath,application:applicationConfigPath,palette:palette})
 // A direct alias preserves Process notifications without evaluating a JS
 // binding after the worker context has been torn down.
 readonly property alias busy:worker.running
 property var info:({})
 property string error:""
 property var queued:null
 property var current:null
 function hex(color):string {return "#"+[color.r,color.g,color.b].map(value=>Math.round(Math.max(0,Math.min(1,value))*255).toString(16).padStart(2,"0")).join("")}
 function request(action):void {
  queued={action:action,vaultPath:vaultPath,configPath:configPath,applicationConfigPath:applicationConfigPath,palette:palette}
  runNext()
 }
 function runNext():void {
  if(worker.running || !queued)return
  current=queued;queued=null;error="";worker.response=""
  worker.command=["python3",decodeURIComponent(String(Qt.resolvedUrl("../scripts/integrations/nexus_theme.py")).replace(/^file:\/\//, ""))]
  worker.running=true;deadline.restart()
 }
 function inspect():void {request("inspect")}
 function apply():void {request("apply")}
 function restore():void {Config.setNestedValue("integrations.nexus.autoTheme",false);request("disable")}
 onEnabledChanged:if(enabled && !previewActive)debounce.restart();else {debounce.stop();if(queued?.action==="apply")queued=null}
 onPreviewActiveChanged:if(previewActive)debounce.stop();else if(enabled)debounce.restart()
 onSignatureChanged:if(enabled && !previewActive)debounce.restart()
 Component.onCompleted:if(enabled && !previewActive)debounce.restart()
 Timer {id:debounce;interval:350;repeat:false;onTriggered:if(root.enabled && !root.previewActive)root.apply()}
 Timer {id:deadline;interval:10000;repeat:false;onTriggered:{root.error="Nexus did not respond in time";worker.running=false}}
 readonly property bool _watchAppearance: root._live && root.enabled && Boolean(root.info && root.info.configPath)
 on_WatchAppearanceChanged: appearanceFile.watchChanges = Boolean(root._watchAppearance)
 FileView {id:appearanceFile;path:root._watchAppearance ? (root.info.configPath+"/appearance.json") : "";preload:false;watchChanges:false;printErrors:false;onFileChanged:if(root.enabled)debounce.restart()}
 Process {
  id:worker
  property string response:""
  stdinEnabled:true
  onStarted:{write(JSON.stringify(root.current));stdinEnabled=false}
  stdout:SplitParser {onRead:data=>{if(worker.response.length<32768)worker.response+=data}}
  onExited:(code,status)=>{
   deadline.stop();stdinEnabled=true
   try {
    const result=JSON.parse(response)
    if(result.ok){root.info=result;root.error=""}
    else root.error=result.error || "Could not update Nexus"
   }catch(e){if(!root.error)root.error="Could not read Nexus configuration"}
   Qt.callLater(() => { if (root._live) root.runNext() })
  }
 }
}
