"""Build disjoint, audited HG633 components and an unsigned v2 catalog."""
from pathlib import Path
import argparse,json,hashlib,struct,re,runpy,time

def matcher(pattern):return re.compile(pattern.replace('[%w_%-]','[A-Za-z0-9_-]').replace('%.',r'\.').replace('%-','-'))
def ownership(policy,path):
 for id,paths in policy['modules'].items():
  if path in paths:return id
 for rule in policy['rules']:
  if matcher(rule['pattern']).search(path):return rule['package']
 return policy['default']
def build(source,repo,output,kernel,candidate_firmware=None):
 candidate={}
 if candidate_firmware:
  raw=candidate_firmware.read_bytes();review=json.loads((repo/'components/ipv6-integration/manifest.json').read_bytes())['private_firmware_matching_live_payload']
  assert hashlib.sha256(raw).hexdigest()==review['sha256'] and len(raw)==review['bytes'],'Unreviewed candidate firmware'
  n=struct.unpack_from('>I',raw,8)[0];m=json.loads(raw[12:12+n]);assert m['target_kernel']==kernel.strip(),'Candidate kernel mismatch'
  candidate={f['path']:f['sha256']for f in m['files']}
 producer=runpy.run_path(str(repo/'main/application-package.py'));allowed=producer['allowed']
 policy=json.loads((source/'usr/share/hg633-packages/policy.json').read_bytes());assert policy['format']==1
 specs={p['id']:p for p in policy['packages']};groups={id:[] for id in specs};blobs={id:[] for id in specs}
 pins={x['path']:x['sha256'] for x in json.loads((repo/'main/required-local-files.json').read_bytes())['files']}
 modules={path for paths in policy['modules'].values() for path in paths};seen=set()
 for path in sorted(source.rglob('*')):
  rel=path.relative_to(source).as_posix()
  if not path.is_file() or not (allowed(rel) or rel in modules):continue
  if rel=='usr/share/hg633-routing/factory-files.json':continue # firmware file list; never in a package
  assert not path.is_symlink() and rel not in seen;seen.add(rel)
  assert rel!='usr/share/hg633-routing/wifi-rf.json' and not rel.startswith(('etc/','root/'))
  data=path.read_bytes();digest=hashlib.sha256(data).hexdigest();reviewed=repo/'main/payload'/rel
  if rel in candidate:assert candidate[rel]==digest,'Candidate payload differs: '+rel
  elif 'main/payload/'+rel in pins:assert pins['main/payload/'+rel]==digest,'Pinned input differs: '+rel
  else:assert reviewed.is_file() and reviewed.read_bytes()==data,'Unreviewed input: '+rel
  assert len(data)<=2097152
  owner=ownership(policy,rel);assert owner in specs
  executable=rel.startswith(('usr/sbin/','usr/libexec/hg633-')) or rel=='opt/zapret/nfq/nfqws' or rel.endswith('.sh')
  groups[owner].append({'path':rel,'size':len(data),'mode':493 if executable else 420,'sha256':digest});blobs[owner].append(data)
 output.mkdir(parents=True,exist_ok=True);entries=[]
 for id,spec in specs.items():
  files=groups[id];assert 0<len(files)<=256
  manifest={'format':2,'board':'HG633-UBI-ROOT-V1','kernel':kernel.strip(),'package':id,'requires':spec['requires'],'files':files}
  version=id+'-'+hashlib.sha256(json.dumps(manifest,sort_keys=True,separators=(',',':')).encode()).hexdigest()[:12]
  manifest['release']=version;raw=json.dumps(manifest,separators=(',',':'),ensure_ascii=True).encode();body=b'HG633AP1'+struct.pack('>I',len(raw))+raw+b''.join(blobs[id]);assert len(body)<=8650764 and len(raw)<=262144
  filename=version+'.hgu';(output/filename).write_bytes(body)
  entries.append({'id':id,'name':spec['name'],'version':version,'filename':filename,'bytes':len(body),'sha256':hashlib.sha256(body).hexdigest(),'description':spec['description'],'requires':spec['requires'],'provides':spec['provides'],'files':files})
 catalog={'schema':2,'generation':int(time.time()),'board':'HG633-UBI-ROOT-V1','kernel':kernel.strip(),'packages':entries}
 raw=(json.dumps(catalog,separators=(',',':'))+'\n').encode();assert len(raw)<=65536
 (output/'catalog.unsigned.json').write_bytes(raw)
 report={'components':{p['id']:{'version':p['version'],'files':len(p['files']),'bytes':p['bytes']} for p in entries},'unique_payload_paths':len(seen),'overlapping_paths':0,'rf_and_settings_excluded':True,'catalog_bytes':len(raw)}
 (output/'review.json').write_bytes((json.dumps(report,indent=2)+'\n').encode());return report
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',type=Path,required=True);p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1]);p.add_argument('--output',type=Path,required=True);p.add_argument('--kernel-id',type=Path,required=True);a=p.parse_args();print(json.dumps(build(a.source,a.repo,a.output,a.kernel_id.read_text()),indent=2))
