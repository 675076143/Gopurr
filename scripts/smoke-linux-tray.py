"""Run under a private D-Bus session, isolated network and fresh Xvfb."""
import json
import os
from pathlib import Path
import subprocess as sp
import time

from gi.repository import Gio, GLib
from PIL import ImageGrab

assert [n['ifname'] for n in json.loads(sp.check_output(['ip','-j','link']))]==['lo']
assert os.environ.get('GOPURR_AUTOSTART')=='0'
bus=Gio.bus_get_sync(Gio.BusType.SESSION)
watcher='org.kde.StatusNotifierWatcher'
xml=f"""<node><interface name="{watcher}">
<method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
</interface></node>"""
items=[]
active=True

def register(conn,sender,path,iface,method,args,invocation):
    service=args.unpack()[0]
    items.append((sender,service) if service.startswith('/') else (service,'/StatusNotifierItem'))
    invocation.return_value(None)

bus.register_object('/StatusNotifierWatcher',Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0],
                    register,lambda *_:GLib.Variant('b',active),None)
owner=Gio.bus_own_name_on_connection(bus,watcher,Gio.BusNameOwnerFlags.NONE,None,None)
ctx=GLib.MainContext.default()

def wait(check,description):
    for _ in range(120):
        while ctx.pending():
            ctx.iteration(False)
        if check():
            print(description,flush=True)
            return
        time.sleep(.05)
    raise RuntimeError(description)

def snapshot(name):
    image=ImageGrab.grab(xdisplay=os.environ['DISPLAY'])
    if os.environ.get('GOPURR_CAPTURE_TEST')=='1':
        image.thumbnail((720,520))
        image.save('.cache/tray-'+name+'.png')
    return image.tobytes()

def visible():
    return ImageGrab.grab(xdisplay=os.environ['DISPLAY']).getbbox() is not None

app=Path('.cache/lab-out/GopurrLab/GopurrLab').absolute()
prefs=Path.home()/'.config/GopurrLab/prefs.json'
prefs.parent.mkdir(parents=True,exist_ok=True)
prefs.write_text('{"checkAppUpdates":false,"closeToTrayAcknowledged":true,"systemProxyStartup":"off"}')
prefs.chmod(0o600)
child=sp.Popen([app,'--autostart'])
try:
    wait(lambda:items,'Tray registered')
    time.sleep(.5)
    wait(lambda:not visible(),'Autostart hidden')
    if os.environ.get("NSH_TEST_LIFECYCLE")=="1":
        active=False
        bus.emit_signal(None,'/StatusNotifierWatcher',watcher,'StatusNotifierHostUnregistered',None)
        wait(visible,'Panel disappeared, hidden window restored')
        active=True
        bus.emit_signal(None,'/StatusNotifierWatcher',watcher,'StatusNotifierHostRegistered',None)
        Gio.bus_unown_name(owner)
        time.sleep(.25)
        owner=Gio.bus_own_name_on_connection(bus,watcher,Gio.BusNameOwnerFlags.NONE,None,None)
        wait(lambda:len(items)>=2,'Watcher replaced, tray registered again')
    bus.call_sync(*items[-1],'org.kde.StatusNotifierItem','Activate',GLib.Variant('(ii)',(0,0)),
                  None,Gio.DBusCallFlags.NONE,3000,None)
    wait(visible,'Tray activated')
    sp.run([app,'--gopurr-page','rules'],check=True,timeout=5)
    time.sleep(.7)
    before=snapshot('rules')
    sp.run([app,'gopurr://install-config?url=https%3A%2F%2Fexample.invalid%2Fsub'],check=True,timeout=5)
    time.sleep(1)
    assert child.poll() is None and len(set(items))==1 and visible()
    assert before!=snapshot('import')
    print('Second launch and import changed the existing window')
finally:
    if child.poll() is None:
        sp.run([app.parent/'nsh/assets/gopurr-desktop','--native-activate','--gopurr-home',prefs.parent,'--native-quit'],timeout=5)
        child.wait(timeout=6)
