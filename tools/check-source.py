"""Offline checks only; no device access, compilation, or package installation."""
from pathlib import Path
import ast,hashlib,json,re,sys
root=Path(__file__).resolve().parents[1]
errors=[];count=0
secret=re.compile(br'-----BEGIN (?:RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----|ssh-(?:rsa|ed25519) AAAA[A-Za-z0-9+/]{60}|(?m:^root:\$[156]\$)')
for f in root.rglob('*'):
 if not f.is_file() or any(x in ('.git','__pycache__','private','dist','local-inputs') for x in f.relative_to(root).parts) or f.relative_to(root).parts[0] in ('build','inputs'):continue
 r=f.relative_to(root).as_posix();count+=1;data=f.read_bytes()
 if secret.search(data):errors.append('Credential marker: '+r)
 if data.startswith(b'\x7fELF'):errors.append('Unexpected native binary: '+r)
 if f.name in ('authorized_keys','known_hosts','shadow','passwd','host_rsa','wifi-rf.json'):errors.append('Private input path: '+r)
 if '/etc/hg633/wifi-rf/'in '/'+r or f.name=='legacy-own-board-wifi-rf.json':errors.append('Private RF recovery output: '+r)
 if r.startswith('main/payload/') and f.suffix in ('.js','.css','.htm'):
  try:
   decoded=data.decode('utf8')
   if any(x in decoded for x in ('\u00c2\u00b7','\u00e2\u20ac','\u00e2\u2020','\ufffd')):errors.append('Corrupted UI text: '+r)
  except UnicodeDecodeError:errors.append('Non-UTF8 UI source: '+r)
 if r=='main/payload/www/luci-static/hg633-modern/changes.js' and not data.isascii():errors.append('Use ASCII or Unicode escapes in changes.js')
 if f.suffix=='.json':
  try:json.loads(data)
  except Exception as e:errors.append(r+': '+str(e))
 if f.suffix=='.py' and not r.startswith(('components/','kernel/')):
  try:ast.parse(data,filename=r)
  except Exception as e:errors.append(r+': '+str(e))
m=json.loads((root/'kernel/overlay-manifest.json').read_text())
for r,row in m['files'].items():
 f=root/'kernel/overlay'/r
 if not f.is_file() or hashlib.sha256(f.read_bytes()).hexdigest()!=row['sha256']:errors.append('Kernel overlay mismatch: '+r)
if b'CONFIG_INITRAMFS_SOURCE=""' not in (root/'kernel/overlay/.config').read_bytes():errors.append('Private initramfs path retained')
dependencies=0
for f in (root/'main').glob('*-dependencies.json'):
 for name,digest in json.loads(f.read_text()).get('files',{}).items():
  src=root/'main/payload'/name
  if src.is_file() and isinstance(digest,str) and len(digest)==64:
   dependencies+=1
   if hashlib.sha256(src.read_bytes()).hexdigest()!=digest:errors.append('Production source hash mismatch: '+name)
 for name,digest in json.loads(f.read_text()).get('source_files',{}).items():
  src=root/'main'/name
  dependencies+=1
  if not src.is_file() or hashlib.sha256(src.read_bytes()).hexdigest()!=digest:errors.append('Build source hash mismatch: '+name)
for key in ['build.py','application-package.py','firmware-package.py','required-local-files.json']:
 if not (root/'main'/key).is_file():errors.append('Missing main source: '+key)
release_pins=0
for manifest in (root/'releases').glob('clean-*.json'):
 release=json.loads(manifest.read_bytes())
 for name,digest in release['source_files'].items():
  path=Path(name)
  if path.is_absolute() or '..' in path.parts:
   errors.append('Unsafe release source path: '+name);continue
  source=root/path;release_pins+=1
  if not source.is_file() or hashlib.sha256(source.read_bytes()).hexdigest()!=digest:errors.append('Release source pin mismatch: '+name)
 if release.get('stock_web_flash_supported') or release.get('fresh_hardware_installation_tested'):errors.append('Clean candidate qualification drift: '+manifest.name)
 for name,row in release['assets'].items():
  if Path(name).name!=name or row['bytes']<=0 or not re.fullmatch('[0-9a-f]{64}',row['sha256']):errors.append('Invalid release asset: '+name)
 for name,digest in release.get('documentation_snapshots',{}).items():
  if Path(name).is_absolute() or '..' in Path(name).parts or not name.endswith('.md') or not re.fullmatch('[0-9a-f]{64}',digest):errors.append('Invalid historical release documentation: '+name)
# Every list of add-ons must name the same add-ons (docs/PACKAGE-CHECKLIST.md).
import runpy as _runpy
errors+=_runpy.run_path(str(Path(__file__).with_name('check-addons.py')))['check'](Path(__file__).resolve().parents[1])
print(json.dumps({'checked_files':count,'kernel_overlay_files':len(m['files']),'production_source_checks':dependencies,'clean_release_source_pins':release_pins,'errors':errors},indent=2))
sys.exit(bool(errors))
