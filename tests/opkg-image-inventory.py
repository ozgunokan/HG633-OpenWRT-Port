"""Verify image inventory with original ARM opkg and stale-payload rejection."""
from pathlib import Path
import argparse,copy,json,runpy,subprocess,tarfile,tempfile
p=argparse.ArgumentParser();p.add_argument('--payload',type=Path,required=True);p.add_argument('--arm-root',type=Path,required=True);a=p.parse_args()
repo=Path(__file__).resolve().parents[1];catalog=json.loads((repo/'main/opkg-catalog.json').read_bytes());seed=runpy.run_path(str(repo/'main/opkg-seed.py'))['seed'];entries={}
def add(path,data):
 m=tarfile.TarInfo(path);m.size=len(data);m.mode=420;entries[path]=(m,data)
add('usr/lib/opkg/status',(a.arm_root/'usr/lib/opkg/status').read_bytes())
for f in (a.arm_root/'usr/lib/opkg/info').glob('*'):
 if f.is_file()and f.suffix in ['.list','.control']:add('usr/lib/opkg/info/'+f.name,f.read_bytes())
for package in catalog['packages']:
 for f in package['files']:
  add(f['path'],(a.payload/f['path']).read_bytes());entries[f['path']][0].mode=f['mode']
bad=copy.deepcopy(catalog);bad['packages'][0]['files'][0]['sha256']='0'*64
try:seed(dict(entries),bad,catalog['kernel']);raise RuntimeError('Stale payload accepted')
except AssertionError:pass
assert seed(entries,catalog,catalog['kernel'])==8
with tempfile.TemporaryDirectory(prefix='hg633-image-inventory-')as tmp:
 root=Path(tmp)/'root'
 for path,(_,data)in entries.items():
  f=root/path;f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(data)
 (root/'var/lock').mkdir(parents=True)
 conf=Path(tmp)/'opkg.conf';conf.write_text('dest root /\nlists_dir ext /var/opkg-lists\narch all 1\narch noarch 1\narch kirkwood 10\narch arm 20\n')
 cmd=['fakeroot','qemu-arm','-U','LD_PRELOAD','-U','LD_LIBRARY_PATH','-L',str(a.arm_root),str(a.arm_root/'bin/opkg'),'-f',str(conf),'-o',str(root)]
 r=subprocess.run(cmd+['list-installed'],capture_output=True,text=True,timeout=30);assert r.returncode==0,r.stderr
 for p in catalog['packages']:assert p['id']+' - '+p['version']in r.stdout
 r=subprocess.run(cmd+['search','*hg633opkg.lua'],capture_output=True,text=True,timeout=30);assert r.returncode==0 and 'hg633-core' in r.stdout and 'luci-admin-full'not in r.stdout
print('ARM_OPKG_IMAGE_COMPONENT_INVENTORY_OWNERSHIP_AND_STALE_PAYLOAD_REJECTION_PASSED')
