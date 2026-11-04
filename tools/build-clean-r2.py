"""Build clean #52 r2 assets from reviewed UI and native inputs. No device access.

Reuses the audited credential-free #52 bootstrap; rebuilds the DATA seed and
maintenance bundles. Outputs remain candidates until hardware qualification.
"""
from pathlib import Path
import argparse,hashlib,json,os,runpy,subprocess,zipfile

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def build(project,repo,staged,bootstrap,output):
 assert not output.exists();output.mkdir(parents=True,mode=0o700)
 tag='clean-52-candidate-20261104-r2';catalog=project/'HG633-Packages/v3-ipv6-52/catalog.json'
 c=json.loads(catalog.read_bytes());core=next(p for p in c['packages']if p['id']=='hg633-core')
 assert core['version']=='1.1793817295.23194024bc4e'
 ui=['usr/lib/lua/luci/controller/hg633.lua','usr/lib/lua/luci/view/hg633/overview.htm']
 for rel in ui:assert (staged/'payload'/rel).read_bytes()==(repo/'main/payload'/rel).read_bytes()
 root=output/'clean-root';kernel=bootstrap/'kernel-version'
 runpy.run_path(str(repo/'tools/build-clean-root.py'))['build'](project/'hg633-main-current/private/root-seed-current.tar.gz',staged/'payload',repo,catalog,kernel,root)
 testroot=output/'arm-test'
 runpy.run_path(str(repo/'tests/clean-root.py'))['test'](root/'HG633-clean-DATA-root.tar.gz',testroot)
 env=dict(os.environ,LUA_PATH=str(testroot/'usr/lib/lua/?.lua')+';'+str(testroot/'usr/lib/lua/?/init.lua'),LUA_CPATH=str(testroot/'usr/lib/lua/?.so'),LD_LIBRARY_PATH=str(testroot/'lib')+':'+str(testroot/'usr/lib'))
 subprocess.run(['qemu-arm','-L',str(testroot),str(testroot/'usr/bin/lua'),str(repo/'tests/overview-ipv6-clients.lua'),str(testroot/'usr/lib/lua/luci/controller/hg633.lua')],env=env,check=True)
 assets=output/'assets'
 runpy.run_path(str(repo/'tools/package-clean-release.py'))['package'](project,repo,assets,bootstrap,root,staged)
 reportpath=assets/'BUILD-VERIFICATION.json';report=json.loads(reportpath.read_bytes());report.update(release=tag,core_package_version=core['version'],offline_empty_Lua_table_and_linklocal_UI_fixes_included=True,real_ARM_linklocal_client_merge_and_factory_key_tests='passed')
 reportpath.write_text(json.dumps(report,indent=2)+'\n')
 # Verify the actual archived files and opkg seed, not just the stage directory.
 import tarfile
 with tarfile.open(assets/'HG633-clean-DATA-root.tar.gz')as t:
  for rel in ui:assert t.extractfile(rel).read()==(staged/'payload'/rel).read_bytes()
  assert core['version'].encode()in t.extractfile('usr/lib/opkg/status').read()
 for label in ['from49','from52']:
  raw=(assets/('HG633-clean-52-'+label+'.bin')).read_bytes();n=int.from_bytes(raw[8:12],'big');m=json.loads(raw[12:12+n]);offset=12+n+m['main_boot']['size']+m['main_tag']['size']
  for f in m['files']:
   body=raw[offset:offset+f['size']];offset+=f['size'];assert hashlib.sha256(body).hexdigest()==f['sha256']
   if f['path']in ui:assert body==(staged/'payload'/f['path']).read_bytes()
  assert offset==len(raw)
 for name,src in [('README-INSTALL.md','INSTALL.md'),('CLEAN-DEFAULTS.md','CLEAN-DEFAULTS.md'),('STATUS.md','STATUS.md')]:
  (assets/name).write_bytes((repo/'docs'/src).read_bytes())
 snapshot={'release':tag,'core_package_version':core['version'],'ui_files':{n:sha(staged/'payload'/n)for n in ui},'matching_signed_package_repository_commit':'7d20412ded6e2d8337376d0a263b5dfbfbfbb7a0','contains_personal_RF_or_credentials':False,'fresh_hardware_installation_tested':False}
 (assets/'UI-SOURCE-SNAPSHOT.json').write_text(json.dumps(snapshot,indent=2)+'\n')
 bundle=assets/'HG633-clean-52-20261104-r2.zip'
 with zipfile.ZipFile(bundle,'w',compression=zipfile.ZIP_DEFLATED)as z:
  for p in sorted(assets.iterdir()):
   if p!=bundle:z.write(p,p.name)
  assert z.testzip()is None
 rows={p.name:{'bytes':p.stat().st_size,'sha256':sha(p)}for p in sorted(assets.iterdir())}
 (assets/'SHA256SUMS').write_text(''.join(v['sha256']+'  '+k+'\n'for k,v in rows.items()))
 p=assets/'SHA256SUMS';rows[p.name]={'bytes':p.stat().st_size,'sha256':sha(p)}
 sources=['tools/build-clean-root.py','tools/build-clean-bootstrap.py','tools/clean-firstboot.sh','tools/package-clean-release.py','tools/build-clean-r2.py','tools/publish-clean-release.py','tools/publish-clean-r2.py','tests/clean-root.py','main/firmware-package.py','main/opkg-seed.py','tools/ipv6/package-integrated-kernel.py']
 docs=['README.md','docs/INSTALL.md','docs/CLEAN-DEFAULTS.md','docs/STATUS.md','docs/BUILD.md','docs/SOURCES.md']
 manifest={'release':tag,'date':'2026-11-04','repository':'https://github.com/ozgunokan/HG633-OpenWRT-Port','prerelease':True,'supersedes':'clean-52-candidate-20261104','stock_web_flash_supported':False,'fresh_hardware_installation_tested':False,'existing_port_update_preserves_settings':True,'hardware_not_accessed_for_release_build':True,'personal_firmware_or_RF_published':False,'verification':report,'ui_source_snapshot':snapshot,'source_files':{n:sha(repo/n)for n in sources},'documentation_snapshots':{n:sha(repo/n)for n in docs},'assets':rows}
 (repo/('releases/'+tag+'.json')).write_text(json.dumps(manifest,indent=2)+'\n')
 subprocess.run(['sh','-n',str(assets/'install-clean-data.sh')],check=True)
 subprocess.run(['sha256sum','-c','SHA256SUMS'],cwd=assets,check=True)
 print(json.dumps({'status':'CLEAN_R2_ARCHIVES_AUDITED_NOT_FLASHED','release':tag,'assets':rows},indent=2))

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__)
 for k in ['project','repo','staged','bootstrap','output']:p.add_argument('--'+k,type=Path,required=True)
 a=p.parse_args();build(a.project,a.repo,a.staged,a.bootstrap,a.output)
