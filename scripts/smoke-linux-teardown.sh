#!/usr/bin/env bash
# Exercise VM teardown without invoking Gopurr's explicit shutdown RPC.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp -r .cache/standalone-lab "$tmp/source"
cat >> "$tmp/source/Standalone.tsx" <<'TSX'
void (async()=>{
  for(let i=0;i<120;i++){
    const current=(await request("desktop.snapshot",{page:"overview"})).status;
    if(current.kernel && !current.busy) {
      await request("desktop.systemProxy.set",{enabled:true});
      console.log("fixture proxy enabled");
      await delay(1200);
      Application.quit();
      return;
    }
    await delay(150);
  }
  throw new Error("test core unavailable");
})().catch(e=>{console.error(String(e)); Application.quit();});
TSX
.cache/nsh/nsh/bin/nsh package --target linux "$tmp/source/Standalone.tsx" -o "$tmp/output"
install -m755 "${NSH_LINUX_RUNNER:?provide patched runner}" "$tmp/output/GopurrLab/GopurrLab"
env -i HOME="$tmp" XDG_RUNTIME_DIR="$tmp" XDG_CONFIG_HOME="$tmp/.config" \
  GDK_BACKEND=x11 XDG_CURRENT_DESKTOP=Hyprland LANG=C.UTF-8 LIBGL_ALWAYS_SOFTWARE=1 \
  GOPURR_AUTOSTART=1 PATH="$PATH" HOST_NET="$(readlink /proc/self/ns/net)" \
  unshare -Urn xvfb-run -a dbus-run-session -- timeout 45 python3 -u - <<'PY'
import os, subprocess as sp, json, time
from pathlib import Path
def run(*args):
    return sp.check_output(args,text=True).strip()
if os.readlink('/proc/self/ns/net')==os.environ['HOST_NET'] or [v['ifname'] for v in json.loads(run('ip','-j','link'))]!=['lo']:
    raise SystemExit("Missing network isolation")
for command in ('link set lo up','link add net0 type dummy','addr add 192.0.2.2/24 dev net0','link set net0 up','route add default via 192.0.2.1 dev net0'):
    run('ip',*command.split())
root=Path.home()
data=root/'.config/GopurrLab'
data.mkdir(mode=0o700,parents=True)
(data/'local.yaml').write_text('mode: rule\nproxies: []\nrules: ["MATCH,DIRECT"]\n')
(data/'prefs.json').write_text('{"checkAppUpdates":false,"systemProxyStartup":"off","autoUpdateHours":0}')
for p in data.iterdir():
    p.chmod(0o600)
def proxy():
    return sorted(run('gsettings','list-recursively','org.gnome.system.proxy').splitlines())
before=proxy()
child=sp.Popen([root/'output/GopurrLab/GopurrLab'])
observed=False
while child.poll() is None:
    if run('gsettings','get','org.gnome.system.proxy','mode')=="'manual'":
        observed=True
        break
    time.sleep(.1)
assert child.wait(timeout=15)==0
assert observed, "fixture did not enable proxy"
assert proxy()==before, "VM shutdown failed to restore private proxy"
print('PASS: VM shutdown restored private proxy')
PY
