"""Seed real component ownership for files already verified in a firmware image."""
import hashlib,re,tarfile

def seed(entries,catalog,kernel):
 assert catalog['schema']==3 and catalog['board']=='HG633-UBI-ROOT-V1' and catalog['kernel']==kernel.strip()
 ids={'hg633-'+n for n in ['core','network','wifi','dsl','sqm','zapret','doh','system']}
 assert len(catalog['packages'])==8 and {p['id']for p in catalog['packages']}==ids
 owned=set();controls={}
 for p in catalog['packages']:
  assert re.fullmatch(r'1\.\d{10}\.[0-9a-f]{12}',p['version']) and p['architecture']=='arm'
  for f in p['files']:
   path=f['path'];assert path not in owned and path in entries and not path.startswith(('etc/','root/','usr/lib/opkg/'))
   member,data=entries[path];assert len(data)==f['size'] and member.mode==f['mode'] and hashlib.sha256(data).hexdigest()==f['sha256'],'Regenerate component catalog: '+path
   owned.add(path)
  control='Package: '+p['id']+'\nVersion: '+p['version']+'\nArchitecture: arm\nMaintainer: HG633 Port maintainers\nSection: net\nPriority: optional\n'
  if p['requires']:control+='Depends: '+', '.join(dep+' (>= 1)'for dep in p['requires'])+'\n'
  if p['id']=='hg633-core':control+='Essential: yes\n'
  control+='Description: '+p['name']+'. '+p['description']+'\n';controls[p['id']]=control
 def put(path,data):
  if isinstance(data,str):data=data.encode()
  m=tarfile.TarInfo(path);m.uid=m.gid=m.mtime=0;m.mode=420;m.size=len(data);entries[path]=(m,data)
 status='usr/lib/opkg/status';old=entries[status][1].decode()
 blocks=[b for b in old.strip().split('\n\n')if b.strip()and re.search(r'(?m)^Package: (.+)$',b)[1]not in ids]
 blocks.extend(controls[p['id']]+'Status: install ok installed\n'for p in catalog['packages']);put(status,'\n\n'.join(b.rstrip()for b in blocks)+'\n\n')
 # A regular payload file has one package owner, even when replacing legacy LuCI files.
 for path,(_,data)in list(entries.items()):
  if path.startswith('usr/lib/opkg/info/')and path.endswith('.list'):
   name=path.rsplit('/',1)[1][:-5]
   if name not in ids:put(path,''.join(line+'\n'for line in data.decode().splitlines()if line.lstrip('/')not in owned))
 for p in catalog['packages']:
  put('usr/lib/opkg/info/'+p['id']+'.control',controls[p['id']])
  put('usr/lib/opkg/info/'+p['id']+'.list',''.join('/'+f['path']+'\n'for f in p['files']))
 return len(ids)
