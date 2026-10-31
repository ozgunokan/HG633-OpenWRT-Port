"""Audit actual IPK archives; optionally exercise original ARM opkg in a temp root."""
from pathlib import Path
import argparse,hashlib,io,json,os,subprocess,tarfile,tempfile
p=argparse.ArgumentParser();p.add_argument('stage',type=Path);p.add_argument('--arm-root',type=Path);a=p.parse_args()
c=json.loads((a.stage/'catalog.unsigned.json').read_bytes());assert c['schema']==3 and len(c['packages'])==8
seen={};index=(a.stage/'Packages').read_text();expected={}
for package in c['packages']:
 raw=(a.stage/package['filename']).read_bytes();assert hashlib.sha256(raw).hexdigest()==package['sha256'] and len(raw)==package['bytes']
 assert raw[:8]==b'!<arch>\n';offset=8;members={}
 while offset<len(raw):
  header=raw[offset:offset+60];assert header[-2:]==b'`\n';size=int(header[48:58]);name=header[:16].decode().strip().rstrip('/');offset+=60;members[name]=raw[offset:offset+size];offset+=size+size%2
 assert set(members)=={'debian-binary','control.tar.gz','data.tar.gz'} and members['debian-binary']==b'2.0\n'
 with tarfile.open(fileobj=io.BytesIO(members['control.tar.gz'])) as t:
  assert [f.name for f in t]==['./control'];control=t.extractfile('./control').read().decode()
 assert 'Package: '+package['id']+'\n' in control and 'Version: '+package['version']+'\n' in control
 assert 'Package: '+package['id']+'\n' in index
 with tarfile.open(fileobj=io.BytesIO(members['data.tar.gz'])) as t:
  files={f.name.removeprefix('./'):f for f in t if f.isfile()};assert set(files)=={f['path'] for f in package['files']}
  for f in package['files']:
   path=f['path'];assert path not in seen and path!='usr/share/hg633-routing/wifi-rf.json' and not path.startswith(('etc/','root/'))
   data=t.extractfile(files[path]).read();assert hashlib.sha256(data).hexdigest()==f['sha256'] and files[path].mode==f['mode']
   seen[path]=package['id'];expected[path]=data
if a.arm_root:
 with tempfile.TemporaryDirectory(prefix='hg633-opkg-test-') as tmp:
  base=Path(tmp);root=base/'root';(root/'var/lock').mkdir(parents=True);(root/'var/opkg-lists').mkdir()
  (root/'var/opkg-lists/hg633').write_text(index)
  conf=base/'opkg.conf';conf.write_text('src/gz hg633 https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/v3\ndest root /\nlists_dir ext /var/opkg-lists\narch all 1\narch arm 10\n')
  cmd=['fakeroot','qemu-arm','-U','LD_PRELOAD','-U','LD_LIBRARY_PATH','-L',str(a.arm_root),str(a.arm_root/'bin/opkg'),'-f',str(conf),'-o',str(root)]
  def run(*args,success=True):
   r=subprocess.run(cmd+list(args),capture_output=True,text=True,timeout=90)
   if success:assert r.returncode==0,(r.stdout,r.stderr)
   return r
  available=run('list').stdout;assert all(p['id']+' - '+p['version'] in available for p in c['packages'])
  run('install',*(str((a.stage/p['filename']).resolve()) for p in c['packages']))
  installed=run('list-installed').stdout;assert all(p['id']+' - '+p['version'] in installed for p in c['packages'])
  for path,data in expected.items():assert (root/path).read_bytes()==data,path
  run('remove','hg633-sqm')
  for path,data in expected.items():
   if seen[path]=='hg633-sqm':assert not (root/path).exists(),path
   else:assert (root/path).read_bytes()==data,path
 print('REAL_ARM_OPKG_LIST_INSTALL_FILE_READBACK_AND_INDEPENDENT_REMOVE_PASSED')
print('EIGHT_REAL_IPK_ARCHIVES_'+str(len(seen))+'_DISJOINT_FILES_AND_PRIVATE_INPUT_EXCLUSION_PASSED')
