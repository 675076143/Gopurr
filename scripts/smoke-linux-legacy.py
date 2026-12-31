import ctypes as c
from http.server import SimpleHTTPRequestHandler,ThreadingHTTPServer
import functools,json,shutil,subprocess as sp,sys,threading,time
from pathlib import Path

assert [n['ifname'] for n in json.loads(sp.check_output(['ip','-j','link']))]==['lo']
assert Path.home()==Path('/root') and not Path('/run/systemd/system').exists()
nsh=Path('.cache/nsh/nsh/bin/nsh').absolute()
base=Path('/tmp/migration')
app=base/'linux'
feed=base/'feed'
feed.mkdir(parents=True)
shutil.copytree(sys.argv[1],app)
cfg=app/'nsh/assets/nsh-updater.json'
old=json.loads(cfg.read_text())
config=json.loads(Path('native/ui/nsh.json').read_text())
assert old['publicKey']==config['updater']['publicKey']
config_original=config.copy()
archive=Path('.cache/release-linux')/f"Gopurr-{config['version']}-linux-x86_64.tar.gz"
shutil.copyfile(archive,feed/archive.name)
sp.run([nsh,'keygen',base/'test'],check=True,stdout=sp.DEVNULL)
server=ThreadingHTTPServer(('127.0.0.1',0),functools.partial(SimpleHTTPRequestHandler,directory=str(feed)))
url=f'http://127.0.0.1:{server.server_port}'
old.pop('github')
old.update(url=url+'/latest.json',publicKey=(base/'test.pub').read_text().strip())
cfg.write_text(json.dumps(old))
mode=sys.argv[2]
previous=[]
if mode in ('delta','fallback'):
    # NSH hashes installed files, including the substituted test feed.
    prev=base/f"Gopurr-{old['version']}-linux-x86_64.tar.gz"
    sp.run(['tar','-czf',prev,'-C',base,'linux'],check=True)
    previous=['--previous',prev]
else:
    assert sys.argv[2]=='full'
config['updater']=dict(publicKey=old['publicKey'],url=old['url'])
(base/'nsh.json').write_text(json.dumps(config))
entry=base/'Desktop.tsx'
entry.touch()
sp.run([nsh,'update-manifest','--entry',entry,'--key',base/'test.secret','--base-url',url,'--out',feed,*previous,feed/archive.name],check=True)
if previous:
    assert list(feed.glob('*.patch'))
    if mode=='delta':
        (feed/archive.name).unlink()
    else:
        # Valid JSON, different bytes. The base must no longer match.
        cfg.write_text(cfg.read_text()+' ')

threading.Thread(target=server.serve_forever,daemon=True).start()
data=Path.home()/'.config/Gopurr'
data.mkdir(parents=True)
(data/'prefs.json').write_text('{"checkAppUpdates":true,"systemProxyStartup":"off","autoUpdateHours":0}')
(data/'prefs.json').chmod(0o600)
(data/'local.yaml').write_text('mode: rule\nproxies: []\nrules: ["MATCH,DIRECT"]\n')
(data/'local.yaml').chmod(0o600)
profile=(data/'local.yaml').read_bytes()
legacy=data/'nsh/io.github.gopurr.nsh.preview'
legacy.mkdir(parents=True,exist_ok=True)
placement={"bounds":{"origin":{"x":0,"y":0},"size":{"width":1100,"height":740}}}
(legacy/'storage.json').write_text(json.dumps({"nsh.window:main":json.dumps(placement)}))
child=sp.Popen([app/'gopurr'])
x=c.CDLL('libX11.so.6')
xt=c.CDLL('libXtst.so.6')
x.XOpenDisplay.restype=c.c_void_p
d=c.c_void_p(x.XOpenDisplay(None))
def window_size():
    x.XDefaultRootWindow.restype=c.c_ulong
    root=c.c_ulong(x.XDefaultRootWindow(d))
    parent,ancestor=c.c_ulong(),c.c_ulong()
    children=c.POINTER(c.c_ulong)()
    count=c.c_uint()
    x.XQueryTree(d,root,c.byref(parent),c.byref(ancestor),c.byref(children),c.byref(count))
    sizes=[]
    for i in range(count.value):
        fields=[c.c_int() for _ in range(6)]
        if x.XGetGeometry(d,c.c_ulong(children[i]),c.byref(parent),*[c.byref(f) for f in fields]):
            sizes.append((fields[2].value,fields[3].value))
    x.XFree(children)
    return max(sizes)

def click(a,b):
    xt.XTestFakeMotionEvent(d,0,a,b,0)
    xt.XTestFakeButtonEvent(d,1,1,0)
    xt.XTestFakeButtonEvent(d,1,0,80)
    x.XSync(d,0)
# English UI at 1x in a fresh Xvfb session. Download, then restart.
time.sleep(5)
width,height=window_size()
print("Legacy size",width,height)
click(width//2+200,height//2+46)
time.sleep(6)
click(width//2+230,height//2+60)
assert child.wait(timeout=30)==0
new=app/'nsh/assets/gopurr-desktop'
for _ in range(100):
    if new.exists() and any(p.readlink()==new for p in Path('/proc').glob('[0-9]*/exe') if p.exists()):
        break
    time.sleep(.2)
else:
    raise RuntimeError('No new Go backend after restart')
assert (app/'gopurr-desktop').samefile(new)
for name in ('README.md','gopurr@.service','icon.png','tray.png'):
    assert (app/name).samefile(app/'nsh/assets'/name)
assert json.loads(cfg.read_text())['publicKey']==config_original['updater']['publicKey']
assert json.loads((app/'nsh/app.json').read_text())['version']==config_original['version']
assert (data/'local.yaml').read_bytes()==profile
assert json.loads((data/'prefs.json').read_text())['systemProxyStartup']=='off'
time.sleep(3)
print("Standalone size",window_size(),list((Path.home()/'.local/share').rglob("storage.*")))
assert window_size()==(width,height)
sp.run([app/'gopurr-desktop' ,'--native-activate','--native-quit'],check=True,timeout=10)
time.sleep(2)
assert not any(p.readlink() in (new,app/'gopurr') for p in Path('/proc').glob('[0-9]*/exe') if p.exists())
print('PASS',sys.argv[2],old['version'],'->',config_original['version'])
