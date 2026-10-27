"""Package a complete LOCAL device kit; never downloads or flashes anything."""
from pathlib import Path
import argparse,hashlib,json,zipfile
p=argparse.ArgumentParser();p.add_argument('complete_kit',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args();kit=a.complete_kit.resolve()
required=json.loads(Path(__file__).with_name('required-local-files.json').read_text())['files']
for row in required:
 f=kit/row['path'];assert f.is_file(),row['path'];assert hashlib.sha256(f.read_bytes()).hexdigest()==row['sha256'],row['path']
for name in ['bounded.c','exec.sh','exec-selftest.sh','dev/bounded.pin','field.lua','policy.lua','probes.lua','selftest.lua','probe-selftest.lua','ppp-wait-selftest.lua','led-owner-selftest.lua','led-service/hg633-leds','led-service/hg633ledpolicy.lua','led-service/install.sh','prepare.sh','start.sh','KULLANIM.md']:assert (kit/name).is_file(),name
assert not any(x in a.output.resolve().parents for x in [kit]),'Output must be outside the source kit'
manifest={}
for f in sorted(kit.rglob('*')):
 if not f.is_file():continue
 assert not f.is_symlink();rel=f.relative_to(kit).as_posix()
 assert not any(x in rel.split('/') for x in ('private','HG633-DSL-RESULTS','authorized_keys','shadow','passwd'))
 if rel not in ('SHA256SUMS','package.json'):manifest[rel]=hashlib.sha256(f.read_bytes()).hexdigest()
(kit/'SHA256SUMS').write_bytes(''.join(h+'  '+n+'\n' for n,h in manifest.items()).encode())
meta={'format':2,'release':'dsl-field-v8-device-ready-20261027','kernel':'#49','files':manifest,'real_line_qualification_pending':True,'locally_repackaged':True}
(kit/'package.json').write_text(json.dumps(meta,indent=2)+'\n')
a.output.parent.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(a.output,'w',zipfile.ZIP_DEFLATED) as z:
 for f in sorted(kit.rglob('*')):
  if f.is_file():z.write(f,'HG633-DSL/'+f.relative_to(kit).as_posix())
print('LOCAL_KIT_PACKAGED_NOT_FLASHED',len(manifest),'files')
