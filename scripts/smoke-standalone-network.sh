#!/usr/bin/env bash
# Never run the network fixture on the host network or in the login bus.
set -euo pipefail
cd "$(dirname "$0")/.."
home=$(mktemp -d)
trap 'rm -rf -- "$home"' EXIT
env -i PATH="$PATH" HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_RUNTIME_DIR="$home" XDG_CACHE_HOME="$home/cache" XDG_DATA_HOME="$home/data" \
  XDG_CURRENT_DESKTOP=Hyprland GOPURR_AUTOSTART=1 GOPURR_TUN=0 \
  HOST_NET="$(readlink /proc/self/ns/net)" \
  unshare -Urn dbus-run-session -- timeout 90 python3 -u - <<'PY'
import json
import os
from pathlib import Path
import subprocess as sp
import time

def run(*args):
    return sp.check_output(args, text=True).strip()

if os.readlink("/proc/self/ns/net") == os.environ["HOST_NET"] or os.getuid() != 0:
    raise SystemExit("Expected private user and network namespaces")
if [link["ifname"] for link in json.loads(run("ip","-j","link"))] != ["lo"]:
    raise SystemExit("Expected only loopback")
for command in ("link set lo up", "link add net0 type dummy",
                "addr add 192.0.2.2/24 dev net0", "link set net0 up",
                "route add default via 192.0.2.1 dev net0"):
    run("ip", *command.split())

def proxy():
    return sorted(run("gsettings","list-recursively","org.gnome.system.proxy").splitlines())

def route():
    return json.loads(run("ip","-j","route","get","203.0.113.1"))[0]["dev"]

home = Path(os.environ["XDG_CONFIG_HOME"]) / "GopurrLab"
home.mkdir(mode=0o700, parents=True)
(home/"local.yaml").write_text('mode: rule\nproxies: []\nrules: ["MATCH,DIRECT"]\n')
(home/"prefs.json").write_text('{"checkAppUpdates":false,"systemProxyStartup":"off","autoUpdateHours":0}')
for path in home.iterdir():
    path.chmod(0o600)
backend = ".cache/lab-out/GopurrLab/nsh/assets/gopurr-desktop"
child = sp.Popen([backend,"--native-backend","--stdio"], stdin=sp.PIPE, stdout=sp.PIPE, text=True)

def rpc(method, **params):
    print(json.dumps(dict(id=1, method=method, params=params)), file=child.stdin, flush=True)
    reply = json.loads(child.stdout.readline())
    if reply.get("error"):
        raise RuntimeError(f"{method}: {reply['error']}")
    return reply["result"]

def status():
    return rpc("desktop.snapshot",page="overview")["status"]

try:
    for _ in range(120):
        current = status()
        if current["kernel"] and not current["busy"]:
            break
        time.sleep(0.2)
    else:
        raise RuntimeError("Kernel failed to start")
    old_proxy, old_rules = proxy(), run("ip","rule")
    assert route() == "net0"
    for key in ("systemProxy","tun"):
        for enabled in (True,False):
            rpc("desktop."+key+".set",enabled=enabled)
            assert status()[key] == enabled
            if key == "systemProxy":
                if enabled:
                    assert run("gsettings","get","org.gnome.system.proxy","mode") == "'manual'"
                else:
                    assert proxy() == old_proxy
            else:
                assert route() == ("Meta" if enabled else "net0")
            print(key, enabled, "route", route())
    # Linux can release the TUN device shortly after removing its routes.
    for _ in range(50):
        if "Meta" not in run("ip","-br","link"):
            break
        time.sleep(0.1)
    assert old_rules == run("ip","rule")
    assert "Meta" not in run("ip","-br","link"), run("ip","-br","link")
finally:
    rpc("host.shutdown")
    assert child.wait(timeout=12) == 0
PY
