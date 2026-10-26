"""Check captured live files, maintained sources and both builds agree."""
from pathlib import Path
import hashlib,json,sys,tarfile
sys.path.insert(0,str(Path('work/hg633-connection').resolve()))
import connect as c
kit=Path(__file__).resolve().parent
private=kit/'private'
local=json.loads((private/'root-files.json').read_text())
matches=0;overlays=0;differences=[]
with tarfile.open(private/'running-source.tar.gz') as tar:
 for m in tar:
  name=m.name.removeprefix('./').rstrip('/')
  if m.isfile() and name in local:
   maintained=kit/'payload'/name
   digest=hashlib.sha256(maintained.read_bytes() if maintained.is_file() else tar.extractfile(m).read()).hexdigest()
   if maintained.is_file():overlays+=1
   if digest!=local[name]['sha256']:differences.append(name)
   else:matches+=1
assert not differences,differences
c.show(c.get('vm','/home/dragon/hg633/hg633-main-current/private/root-files.json',private/'vm-root-files.json'))
remote=json.loads((private/'vm-root-files.json').read_text())
assert local==remote,'Root files or modes differ between Windows and Ubuntu'
c.show(c.get('vm','/home/dragon/hg633/hg633-main-current/applications-current.json',private/'vm-applications-current.json'))
app=json.loads((kit/'applications-current.json').read_text())
assert app==json.loads((private/'vm-applications-current.json').read_text())
for path in ['lib/modules/iptable_mangle.ko','lib/modules/xt_TCPMSS.ko','usr/lib/iptables/libxt_TCPMSS.so','usr/sbin/hg633-mss-apply','usr/lib/lua/luci/model/hg633firewall.lua']:
 destination=private/('live-verify-'+Path(path).name)
 c.get('router','/'+path,destination).check_returncode()
 assert hashlib.sha256(destination.read_bytes()).hexdigest()==local[path]['sha256'],path
sqm_count=0
if (kit/'sqm-dependencies.json').exists():
 for path,digest in json.loads((kit/'sqm-dependencies.json').read_text())['files'].items():
  destination=private/('live-sqm-'+Path(path).name)
  c.get('router','/'+path,destination).check_returncode()
  assert hashlib.sha256(destination.read_bytes()).hexdigest()==digest,path
  sqm_count+=1
report={'captured_base_and_maintained_files_matched':matches,'maintained_overlay_files':overlays,'file_content_differences':differences,
 'windows_ubuntu_regular_files_and_modes_match':True,'regular_files':len(local),
 'application_package_sha256_match':True,'application_release':app['release'],
 'boot_kernel_unchanged':not (kit/'sqm-dependencies.json').exists(),'live_sqm_dependencies_verified':sqm_count,'live_mss_files_verified':5,'fresh_root_seed_boot_tested':False}
(kit/'integration-check.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
