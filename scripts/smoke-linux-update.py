#!/usr/bin/env python3
"""Exercise the Linux runner, Go shutdown and signed NSH delta on loopback."""
import functools
import io
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import subprocess as sp
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
NSH = ROOT / ".cache/nsh/nsh/bin/nsh"
APP = ROOT / ".cache/standalone-release"
LINUX_ID = "io.github.csic21.Gopurr"

# Only the disposable fixtures include this driver. Go still serves the real
# application snapshots and closes its real data lock on restart.
DRIVER = """
import { call as updateCall } from "./src/desktop/client";
async function phase(want:string) {
  for (let i=0;i<600;i++){
    const current=state().update;
    if(current?.phase===want) return;
    if(current?.phase==="failed") throw new Error(current.error);
    await delay(100);
  }
  throw new Error("Timeout: "+want);
}
async function exercise(){
  for(let i=0;i<150 && !loaded();i++) await delay(100);
  if(!loaded()) throw new Error("Go did not load");
  if (NEXT_VERSION) {
    console.log("new version connected");
    await shutdown();
    return;
  }
  await updateCall("desktop.update.check");
  await phase("failed");
  console.log("invalid signature rejected", state().update?.error);
  await updateCall("desktop.update.check");
  await phase("available");
  await updateCall("desktop.update.install");
  await phase("ready");
  console.log("signed update staged");
  await updateCall("desktop.update.restart");
}
exercise().catch(e=>{ console.error("fixture failed",String(e)); void shutdown(); });
"""


class FixtureFeed(SimpleHTTPRequestHandler):
    # Serve a modified manifest once but keep its original signature.
    corrupt = True

    def send_head(self):
        if self.path == "/latest.json" and FixtureFeed.corrupt:
            FixtureFeed.corrupt = False
            data = Path(self.directory, "latest.json").read_bytes() + b" "
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            return io.BytesIO(data)
        return super().send_head()


def smoke(tmp):
    source, feed = tmp/"app", tmp/"feed"
    shutil.copytree(APP, source)
    feed.mkdir()
    sp.run([NSH,"keygen",tmp/"fixture"],check=True,stdout=sp.DEVNULL)
    config=json.loads((source/"nsh.json").read_text())
    entry=source/"Standalone.tsx"
    original=entry.read_text()
    handler=functools.partial(FixtureFeed,directory=str(feed))
    with ThreadingHTTPServer(("127.0.0.1",0),handler) as server:
        url=f"http://127.0.0.1:{server.server_port}"
        config["updater"]={"url":url+"/latest.json","publicKey":(tmp/"fixture.pub").read_text().strip()}
        archives=[]
        for i in range(2):
            version=f"1.0.{i}"
            config["version"]=version
            config["build"]=i+1
            (source/"nsh.json").write_text(json.dumps(config))
            entry.write_text(original+DRIVER.replace("NEXT_VERSION", "true" if i else "false"))
            out=tmp/version
            sp.run([NSH,"package","--target","linux","--id",LINUX_ID,"--name","gopurr",entry,"-o",out],check=True)
            archive=feed/f"Gopurr-{version}-linux-x86_64.tar.gz"
            shutil.copyfile(out/"gopurr.tar.gz",archive)
            archives.append(archive)
        sp.run([NSH,"update-manifest","--entry",entry,"--key",tmp/"fixture.secret",
                "--base-url",url,"--out",feed,"--previous",archives[0],archives[1]],check=True)
        assert list(feed.glob("*.patch")), "expected a delta"
        # No full archive on the server: success proves the patch was used.
        for archive in archives:
            archive.unlink()
        threading.Thread(target=server.serve_forever,daemon=True).start()
        home=tmp/"home"
        data=home/".config/Gopurr"
        data.mkdir(parents=True)
        (data/"prefs.json").write_text('{"checkAppUpdates":false,"systemProxyStartup":"off"}')
        (data/"prefs.json").chmod(0o600)
        (data/"sentinel").write_text("preserved")
        env=dict(HOME=str(home),XDG_CONFIG_HOME=str(home/".config"),XDG_RUNTIME_DIR=str(home),
                 XDG_CURRENT_DESKTOP="GNOME",GDK_BACKEND="x11",GOPURR_AUTOSTART="0",
                 PATH=os.environ["PATH"],LANG="C.UTF-8",LIBGL_ALWAYS_SOFTWARE="1")
        home.chmod(0o700)
        install=tmp/"1.0.0/gopurr"
        # Keep Xvfb alive while the first runner hands over to its replacement.
        # NSH detaches the new process from the first process's stdout.
        log=home/".local/state"/LINUX_ID/"logs/app.log"
        cmd='''"$1" || exit 1
        for i in $(seq 1 100); do
          if grep -q 'new version connected' "$2" && [ "$(grep -c 'backend exit 0' "$2")" -ge 2 ]; then exit 0; fi
          sleep .1
        done; exit 1'''
        try:
            sp.run(["xvfb-run","-a","dbus-run-session","--","timeout","100","sh","-c",cmd,
                    "fixture",install/"gopurr",log],env=env,check=True,timeout=110)
        finally:
            if log.exists():
                print(log.read_text()[-1800:])
            server.shutdown()
        assert json.loads((install/"nsh/app.json").read_text())["version"]=="1.0.1"
        assert (data/"sentinel").read_text()=="preserved"
        assert "signature does not match" in log.read_text()
        assert "relaunch=true" in log.read_text()
        print("Signed delta, restart, backend reconnect and data preservation passed")


if __name__=="__main__":
    with tempfile.TemporaryDirectory(prefix="gp-update-") as directory:
        smoke(Path(directory))
