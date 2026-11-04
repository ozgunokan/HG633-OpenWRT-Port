"""Build real, disjoint opkg packages from audited HG633 component ownership."""
from pathlib import Path
import argparse,gzip,hashlib,io,json,runpy,struct,tarfile,tempfile,time

def tar(files):
 out=io.BytesIO()
 with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
  parents=set()
  for name,_,_ in files:
   parent=Path(name).parent
   while parent.as_posix()!='.':parents.add(parent.as_posix());parent=parent.parent
  for name in sorted(parents,key=lambda s:(s.count('/'),s)):
   item=tarfile.TarInfo('./'+name+'/');item.type=tarfile.DIRTYPE;item.mode=493;item.uid=item.gid=0;item.mtime=0;t.addfile(item)
  for name,data,mode in files:
   item=tarfile.TarInfo('./'+name);item.size=len(data);item.mode=mode;item.uid=item.gid=0;item.mtime=0;t.addfile(item,io.BytesIO(data))
 return gzip.compress(out.getvalue(),mtime=0)
def ar(files):
 out=b'!<arch>\n'
 for name,data in files:
  out+=(f'{name+"/":<16}{0:<12}{0:<6}{0:<6}{"100644":<8}{len(data):<10}`\n').encode()+data
  if len(data)%2:out+=b'\n'
 return out
def build(source,repo,output,kernel,previous=None,candidate_firmware=None):
 output.mkdir(parents=True,exist_ok=True)
 previous=json.loads(previous.read_bytes()) if previous and previous.is_file() else {'packages':[]}
 prior={p['id']:p for p in previous['packages']};generation=int(time.time())
 with tempfile.TemporaryDirectory() as temp:
  stage=Path(temp);runpy.run_path(str(repo/'tools/build-component-packages.py'))['build'](source,repo,stage,kernel,candidate_firmware)
  c=json.loads((stage/'catalog.unsigned.json').read_bytes());entries=[];index=[]
  for p in c['packages']:
   raw=(stage/p['filename']).read_bytes();length=struct.unpack_from('>I',raw,8)[0];data=raw[12+length:];offset=0;files=[]
   for f in p['files']:
    files.append((f['path'],data[offset:offset+f['size']],f['mode']));offset+=f['size']
   assert offset==len(data)
   content=p['version'].rsplit('-',1)[-1]
   old=prior.get(p['id'],{});version=old['version'] if old.get('content')==content else '1.'+str(generation)+'.'+content
   filename=p['id']+'_'+version+'_arm.ipk'
   deps=', '.join(key+' (>= 1)' for key in sorted(p['requires']))
   control='Package: '+p['id']+'\nVersion: '+version+'\nArchitecture: arm\nMaintainer: HG633 Port maintainers\nSection: net\nPriority: optional\n'
   if deps:control+='Depends: '+deps+'\n'
   if p['id']=='hg633-core':control+='Essential: yes\n'
   control+='Description: '+p['name']+'. '+p['description']+'\n'
   body=ar([('debian-binary',b'2.0\n'),('control.tar.gz',tar([('control',control.encode(),420)])),('data.tar.gz',tar(files))])
   (output/filename).write_bytes(body);digest=hashlib.sha256(body).hexdigest()
   entry={k:p[k] for k in ['id','name','description','files']};entry.update(version=version,content=content,filename=filename,bytes=len(body),sha256=digest,requires=sorted(p['requires']),architecture='arm')
   entries.append(entry)
   url='https://github.com/ozgunokan/HG633-Packages/releases/download/'+p['id']+'-'+version+'/'+filename
   index.append(control+'Filename: '+url+'\nSize: '+str(len(body))+'\nSHA256sum: '+digest+'\n')
  catalog={'schema':3,'generation':generation,'board':c['board'],'kernel':kernel.strip(),'packages':entries}
  raw=('\n'.join(index)+'\n').encode();(output/'Packages').write_bytes(raw);(output/'Packages.gz').write_bytes(gzip.compress(raw,mtime=0))
  (output/'catalog.unsigned.json').write_bytes((json.dumps(catalog,separators=(',',':'))+'\n').encode())
  assert (output/'catalog.unsigned.json').stat().st_size<=65536
  return {'packages':[{k:p[k] for k in ['id','version','filename','bytes','sha256']} for p in entries],'unique_files':sum(len(p['files']) for p in entries),'format':'real Debian ar/ipk; no install scripts; exact board/kernel checked by adapter'}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',type=Path,required=True);p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1]);p.add_argument('--output',type=Path,required=True);p.add_argument('--kernel-id',type=Path,required=True);p.add_argument('--previous',type=Path);p.add_argument('--candidate-firmware',type=Path);a=p.parse_args();print(json.dumps(build(a.source,a.repo,a.output,a.kernel_id.read_text(),a.previous,a.candidate_firmware),indent=2))
