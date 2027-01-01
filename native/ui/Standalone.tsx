import process from "process";
import { mount, UrlScheme, Clipboard, Storage } from "nsh";
import { Application, currentWindow, Tray, FileDialog } from "nsh/desktop";
import { DesktopApp, hasUnsavedDesktopDraft } from "./src/desktop/app";
import { chromeInset, page, isDesktopPage, navigate, desktopPlatform, useDesktopTransport, loaded, error, state, handleDesktopEvent } from "./src/desktop/client";
import { signedUpdates } from "./src/desktop/standalone-build";
import { startBackend } from "./src/desktop/stdio";
import { tr } from "./src/i18n";
import icon from "./assets/tray.png";

desktopPlatform.set(process.platform === "windows" ? "windows" : process.platform === "linux" ? "linux" : "darwin");
chromeInset.set(0);
const first=Application.launch();
function launchPage(args:string[]) {
  const index=args.indexOf("--gopurr-page");
  const target=index<0 ? undefined : args[index+1];
  return isDesktopPage(target) ? target : undefined;
}
const initialPage=launchPage(first.args);
if (initialPage) page.set(initialPage);
const delay = (ms:number) => new Promise<void>(resolve => setTimeout(resolve,ms));
let closing = false;
let restart = false;
let stopped = false;
let showEvents = 0;
let win:ReturnType<typeof currentWindow>;
const request = startBackend(code=>{
  stopped=true;
  if (code===23) return Application.quit();
  console.log("backend exit",code);
  if (closing && code===0) {
    if (restart) Application.restart();
    else Application.quit();
    return;
  }
  closing=false;
  win?.focus();
  error.set(tr("后台进程已退出，请重新启动。","Backend exited. Please restart.")+" ("+code+")");
}, first.args);

function report(e:unknown) {
  error.set(String(e));
  win.focus();
}

async function shutdown(relaunch=false) {
  if (closing) return;
  if (hasUnsavedDesktopDraft()) {
    Application.cancelQuitRequest();
    report(tr("请先保存或放弃未完成的编辑。","Save or discard pending edits before quitting."));
    return;
  }
  if (stopped) return relaunch ? Application.restart() : Application.quit();
  closing=true;
  restart=relaunch;
  try { await request("host.shutdown",{relaunch}); }
  catch(e) {
    if (stopped) return;
    closing=false;
    restart=false;
    Application.cancelQuitRequest();
    report(e);
  }
}

const reportsTray=(Tray as typeof Tray & {supportsAvailability?:boolean}).supportsAvailability;
let firstTrayState:(value:boolean)=>void;
const trayReady=new Promise<boolean>(resolve=>{firstTrayState=resolve;});
let trayAvailable:boolean|undefined;
let hidden=false;
async function hasTray() {
  if (trayAvailable!==undefined) return trayAvailable;
  if (!reportsTray) return request("host.tray.available");
  // Never hide on the strength of a panel alone. Wait for this icon's registration.
  await Promise.race([trayReady,delay(2500)]);
  return trayAvailable===true;
}
function trayChanged(available:boolean) {
  trayAvailable=available;
  firstTrayState(available);
  if (!available && hidden && !closing) show();
}
let activated=false;
function show() {
  activated=true;
  hidden=false;
  win.focus();
  if (!stopped) void request("host.visible",{visible:true}).catch(report);
}
async function closeWindow(confirmed=false) {
  if (closing) return;
  if (stopped || !await hasTray()) return shutdown();
  if (!confirmed && !state().prefs.closeToTrayAcknowledged) {
    handleDesktopEvent({kind:"closeRequested"});
    return;
  }
  await request("host.visible",{visible:false});
  if (trayAvailable===false) return show();
  hidden=true;
  win.hide();
}

const fileTypes = {
  backup: {name: "Gopurr", extensions: ["gopurr","zip"]},
  yaml: {name: "YAML", extensions: ["yaml","yml"]},
  profile: {name: "YAML", extensions: ["yaml","yml"]},
  logs: {name: "Logs", extensions: ["txt","log"]},
};

async function chooseFile(save:boolean, params:{kind:string;name?:string;content?:string}) {
  const {kind,name}=params;
  if (kind!=="application" && !Object.prototype.hasOwnProperty.call(fileTypes,kind)) {
    throw new Error("Unknown file kind: "+kind);
  }
  // Executables on Linux have no required extension.
  const options = kind==="application" ? {} : {filters:[fileTypes[kind as keyof typeof fileTypes]]};
  if (!save) return {path:await FileDialog.openFile(options)};
  const fileName=name?.split(/[\\/]/).pop();
  const path=await FileDialog.saveFile(fileName ? {...options,fileName} : options);
  // Logs and backups have separate export commands. Profiles arrive as YAML.
  if (path && kind==="profile") {
    await request("host.profile.save",{path,content:params.content});
  }
  return {path};
}

useDesktopTransport(request,async (method,params)=>{
  switch(method) {
    case "desktop.window.close": return closeWindow(true);
    case "desktop.window.restart": return shutdown(true);
    case "desktop.window.repaint": return;
    case "desktop.clipboard.write":
      if (desktopPlatform() !== "linux") return request("host.clipboard.write",params);
      if (await Clipboard.writeText(params.text)==="failed") throw new Error(tr("复制失败","Copy failed"));
      return {ok:true};
    case "desktop.file.open": return chooseFile(false,params);
    case "desktop.file.save": return chooseFile(true,params);
    case "desktop.openURL": case "desktop.reveal":
      return request(method.replace(/^desktop\./,"host."),params);
    default: throw new Error("Unknown desktop operation: "+method);
  }
},signedUpdates);

async function events() {
  let after=0;
  while (!stopped) {
    try {
      const batch = await request("host.events",{after,waitMs:15000});
      for (const event of batch) {
        if (event.id<=after) continue;
        after=event.id;
        if (event.kind==="quit") { closing=true; return; }
        if (event.kind==="show") { showEvents++; show(); }
        if (event.kind==="error") win.focus();
        handleDesktopEvent(event);
        if (event.kind==="prefs") refreshTray();
      }
    } catch(e) {
      if (stopped) return;
      report(e);
      await delay(1000);
    }
  }
}

async function restoreStartup() {
  const startup=await request("host.startup");
  if (startup.legacySize && !await Storage.getItem("gopurr.legacySizeImported")) {
    if (!await Storage.getItem("nsh.window:main")) win.setBounds({size:startup.legacySize});
    await Storage.setItem("gopurr.legacySizeImported","1");
  }
  if (!first.args.includes("--autostart") || initialPage || startup.showWindow) return;
  if (!await hasTray() || activated || closing) return;
  await request("host.visible",{visible:false});
  if (trayAvailable===false) return show();
  if (!activated && !closing) {
    hidden=true;
    win.hide();
  }
}

type BackendItem = {
  id?:string; label:string; type?:string; command?:string;
  disabled?:boolean; checked?:boolean; submenu?:BackendItem[];
};
function trayItems(items:BackendItem[]):import("nsh/desktop").MenuItem[] {
  return items.map(item=>{
    if (item.type==="separator") return {type:"separator" as const};
    return {
      label:item.label, disabled:item.disabled,
      checked:item.type==="checkbox" || item.type==="radio" ? !!item.checked : undefined,
      submenu:item.submenu ? trayItems(item.submenu) : undefined,
      onSelect:item.id==="quit" ? ()=>void shutdown() :
        item.command ? ()=>void activateTray(item.command!) : undefined,
    };
  });
}
async function activateTray(command:string) {
  try { await request("host.tray.activate",{command}); }
  catch (e) { report(e); }
  refreshTray();
}
let refreshing=false;
let refreshAgain=false;
function refreshTray() {
  if (closing || stopped || desktopPlatform()==="linux") return;
  if (refreshing) { refreshAgain=true; return; }
  refreshing=true;
  void request("host.tray.menu").then(items=>{
    if (!closing && !stopped) Tray.set({...trayOptions(),menu:trayItems(items)});
  }).catch(report).finally(()=>{
    refreshing=false;
    if (refreshAgain) { refreshAgain=false; refreshTray(); }
  });
}

function trayOptions() {
  return {icon,tooltip:"Gopurr",onClick:show,
    onAvailable:()=>trayChanged(true),onUnavailable:()=>trayChanged(false)};
}

function Root() {
  win=currentWindow();
  win.on("closePress",()=>void closeWindow().catch(report));
  Application.on("quitRequest",()=>void shutdown());
  UrlScheme.on("open",({url})=>{
    if (/^(gopurr|clash):\/\//i.test(url)) void request("host.importURL",{url}).catch(report);
  });
  Application.on("secondInstance",({args})=>{
    const target=launchPage(args);
    if (target) {
      navigate(target);
      void request("desktop.page.set",{page:target}).catch(report);
    }
  });
  Application.on("reopen",show);
  const tray={...trayOptions(),menu:[
    {label:"Gopurr",onSelect:show},
    {label:tr("退出 Gopurr","Quit Gopurr"),onSelect:()=>void shutdown()},
  ]};
  Tray.set(tray);
  refreshTray();
  void events();
  if (initialPage) void request("desktop.page.set",{page:initialPage}).catch(report);

  void restoreStartup().catch(report);
  return <DesktopApp/>;
}
mount(Root);

if (!signedUpdates && first.args.includes("--smoke")) {
  void (async()=>{
    console.log("initial page",page());
    console.log("Go version",(await request("host.ping")).version);
    await request("host.activate");
    const large = await request("host.ping",{padding:"节点🐾".repeat(220000)});
    console.log("large request",large.ready);
    const apps=await request("desktop.applications.scan");
    console.log("application scan",Array.isArray(apps));
    for(let i=0;i<100 && (!loaded() || !showEvents);i++) await delay(100);
    console.log("snapshot loaded",loaded(),error());
    console.log("show events",showEvents);
    await delay(2500);
    await closeWindow();
  })().catch(e=>{ console.error(String(e)); report(e); });
}
