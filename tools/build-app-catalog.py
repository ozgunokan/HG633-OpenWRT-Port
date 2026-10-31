"""Prepare an unsigned, compatibility-pinned HG633 application feed candidate.

Does not publish, sign, configure opkg, or install anything. Only reviewed source
bytes and explicitly pinned local native binaries are accepted.
"""
from pathlib import Path
import argparse,hashlib,json,re,runpy,shutil,struct,time

def build(package,repo,output):
 allowed=runpy.run_path(str(repo/'main/application-package.py'))['allowed']
 b=package.read_bytes();assert b[:8]==b'HG633AP1','Wrong package format'
 length=struct.unpack_from('>I',b,8)[0];assert 0<length<=262144
 m=json.loads(b[12:12+length]);assert m['board']=='HG633-UBI-ROOT-V1'
 assert re.fullmatch(r'[A-Za-z0-9_.-]{1,64}',m['release'])
 assert isinstance(m['kernel'],str) and m['kernel'] and len(m['kernel'])<1024
 pins={x['path']:x['sha256'] for x in json.loads((repo/'main/required-local-files.json').read_bytes())['files']}
 pos=12+length;seen=set();native=0;text=0
 private_key=re.compile(br'-----BEGIN (?:RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----[\r\n]+[A-Za-z0-9+/=\r\n]{40,}-----END ')
 assert 0<len(m['files'])<=256 and len(b)<=8650764
 for f in m['files']:
  path=f['path'];assert allowed(path) and path not in seen,'Disallowed/duplicate path';seen.add(path)
  assert type(f['size']) is int and 0<=f['size']<=2097152
  data=b[pos:pos+f['size']];pos+=f['size'];digest=hashlib.sha256(data).hexdigest()
  assert len(data)==f['size'] and digest==f['sha256'],'Payload hash mismatch'
  assert not private_key.search(data),'Embedded private key'
  local=repo/'main/payload'/path
  if data.startswith(b'\x7fELF'):
   assert pins.get('main/payload/'+path)==digest,'Native binary lacks reviewed input pin';native+=1
  else:
   assert local.is_file() and local.read_bytes()==data,'Payload differs from reviewed source';text+=1
 assert pos==len(b),'Trailing or truncated payload'
 output.mkdir(parents=True,exist_ok=True);filename=m['release']+'.hgu'
 shutil.copyfile(package,output/filename)
 catalog={'schema':1,'generation':int(time.time()),'board':m['board'],'kernel':m['kernel'],'packages':[{'id':'hg633-applications','name':'HG633 applications','version':m['release'],'filename':filename,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'description':'Reviewed HG633 application bundle; device settings, calibration and boot excluded.'}]}
 (output/'catalog.unsigned.json').write_bytes((json.dumps(catalog,indent=2)+'\n').encode())
 report={'status':'CANDIDATE_NOT_SIGNED_NOT_PUBLISHED','release':m['release'],'reviewed_source_files':text,'pinned_native_files':native,'payload_files':len(seen),'protected_paths_excluded':True,'payload_hashes_verified':True,'device_configuration_changed':False}
 (output/'review.json').write_bytes((json.dumps(report,indent=2)+'\n').encode());return report

if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--package',required=True,type=Path);p.add_argument('--output',required=True,type=Path);p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1]);a=p.parse_args();print(json.dumps(build(a.package,a.repo,a.output),indent=2))
