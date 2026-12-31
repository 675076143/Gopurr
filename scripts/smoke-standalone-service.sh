#!/usr/bin/env bash
# Run a second copy of the installed core with no access to the login home,
# host network, system bus or systemd. The enabled-unit marker is private.
set -euo pipefail
cd "$(dirname "$0")/.."
backend=$PWD/.cache/production-out/Gopurr/nsh/assets/gopurr-desktop
core=${1:-/usr/local/lib/gopurr/gopurr-desktop}
bwrap --unshare-all --die-with-parent --clearenv --uid 0 --gid 0 \
  --cap-add CAP_NET_ADMIN --ro-bind /usr /usr --symlink usr/bin /bin \
  --symlink usr/lib /lib --symlink usr/lib /lib64 --ro-bind /etc/passwd /etc/passwd \
  --proc /proc --dev /dev --dev-bind /dev/net/tun /dev/net/tun --tmpfs /root \
  --dir /tmp --dir /etc/systemd/system/multi-user.target.wants \
  --ro-bind "$backend" /desktop --ro-bind "$core" /core \
  --setenv PATH /usr/bin --setenv HOME /root --setenv LANG C.UTF-8 \
  --chdir /root -- /usr/bin/timeout 90 python3 -u - <<'PY'
import json, os, subprocess as sp, time
from pathlib import Path

def run(*args):
    return sp.check_output(args, text=True).strip()

assert [n['ifname'] for n in json.loads(run("ip","-j","link"))] == ["lo"]
for cmd in ("link set lo up", "link add net0 type dummy", "addr add 192.0.2.2/24 dev net0",
            "link set net0 up", "route add default via 192.0.2.1 dev net0"):
    run("ip",*cmd.split())
home = Path("/root/.config/Gopurr")
home.mkdir(mode=0o700,parents=True)
(home/"local.yaml").write_text('mode: rule\nproxies: []\nrules: ["MATCH,DIRECT"]\n')
(home/"prefs.json").write_text('{"checkAppUpdates":false,"systemProxyStartup":"off","autoUpdateHours":0}')
for path in home.iterdir():
    path.chmod(0o600)

def start():
    return sp.Popen(["/desktop","--native-backend","--stdio"],stdin=sp.PIPE,stdout=sp.PIPE,text=True)

def rpc(method,**params):
    print(json.dumps(dict(id=1,method=method,params=params)),file=child.stdin,flush=True)
    reply=json.loads(child.stdout.readline())
    if reply.get("error"):
        raise RuntimeError(f"{method}: {reply['error']}")
    return reply["result"]

def ready():
    for _ in range(120):
        value=rpc("desktop.snapshot",page="overview")
        if value["status"]["kernel"] and not value["status"]["busy"]:
            return value
        time.sleep(.15)
    raise RuntimeError("Kernel startup timed out")

def shutdown():
    rpc("host.shutdown")
    assert child.wait(timeout=10)==0

# Bootstrap private configuration with the normal first-launch path.
child=start()
ready()
assert (home/"runtime.yaml").exists()
shutdown()
Path("/etc/systemd/system/multi-user.target.wants/gopurr@0.service").touch()
daemon=sp.Popen(["/core","--core","--config",".config/Gopurr/runtime.yaml",
    "--home",".config/Gopurr/mihomo","--socket",".config/Gopurr/core.sock",
    "--secret-file",".config/Gopurr/core.secret","--status",".config/Gopurr/core.json"])
try:
    for _ in range(120):
        if (home/"core.sock").is_socket() and (home/"core.json").exists():
            break
        assert daemon.poll() is None
        time.sleep(.1)
    child=start()
    current=ready()
    print("service",current["service"])
    assert current["service"]["installed"]
    assert json.loads((home/"core.json").read_text())["pid"]==daemon.pid
    duplicate=start()
    assert duplicate.wait(timeout=6)==23
    assert any(e["kind"]=="show" for e in rpc("host.events",after=0,waitMs=1000))
    for enabled in (True,False):
        rpc("desktop.tun.set",enabled=enabled)
        dev=json.loads(run("ip","-j","route","get","203.0.113.1"))[0]["dev"]
        assert dev==("Meta" if enabled else "net0"),dev
        print("TUN",enabled,dev)
    shutdown()
    assert daemon.poll() is None
    child=start()
    assert ready()["service"]["installed"]
    assert json.loads((home/"core.json").read_text())["pid"]==daemon.pid
    shutdown()
    assert daemon.poll() is None
    print("Activation, detach and reconnect passed",run("/core","--version"))
finally:
    daemon.terminate()
    daemon.wait(timeout=8)
PY
