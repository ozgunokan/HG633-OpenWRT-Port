"""Build bounded HG633 application packages; private settings never included."""
from pathlib import Path
import argparse, json, hashlib, struct, re
MAGIC=b'HG633AP1'
def allowed(p):
 if len(p)>180 or not re.fullmatch(r'[A-Za-z0-9_./-]+',p) or p.startswith('/') or '//' in p or any(x in ('.','..') for x in p.split('/')) or p.endswith('/'):return False
 if p in ('usr/lib/lua/luci/view/admin_system/packages.htm','usr/share/hg633-packages/policy.json','usr/share/hg633-packages/core-abi','usr/share/hg633-packages/network-abi','usr/share/hg633-packages/catalog-channel','opt/zapret/nfq/nfqws') or re.fullmatch(r'opt/zapret/files/fake/[A-Za-z0-9_.-]+\.bin',p):return True
 if p=='lib/modules/hg633_factory_ro.ko':return True # Fixed read-only reader, exact package kernel identity still required.
 if p=='usr/share/hg633-routing/wifi-rf.json':return False # Per-board RF calibration is a private device input.
 if any(x in p for x in ('upgrade','firmware','hg633-sha256','hg633-main-flash')):return False
 return p in ('usr/libexec/hg633-doh-engine','usr/libexec/hg633-haveged','usr/share/hg633-doh/ca-certificates.crt') or bool(re.fullmatch(r'usr/lib/lua/luci/(controller|model)/hg633[\w-]*\.lua',p) or p in ('usr/lib/lua/luci/hg633json.lua','usr/lib/lua/luci/controller/admin/system.lua','usr/lib/lua/luci/controller/admin/network.lua','usr/lib/lua/luci/controller/admin/status.lua') or re.fullmatch(r'usr/lib/lua/luci/view/hg633/[\w-]+\.htm',p) or re.fullmatch(r'usr/lib/lua/luci/view/themes/hg633-modern/[\w-]+\.htm',p) or re.fullmatch(r'www/luci-static/hg633-modern/[\w./-]+',p) or (re.fullmatch(r'usr/sbin/hg633-[\w-]+',p) and 'storage' not in p and 'supervisor' not in p) or re.fullmatch(r'usr/share/hg633-routing/[\w.-]+',p) or re.fullmatch(r'usr/share/hg633-offload/[\w-]+',p))
def build(source,out,release,kernel):
 files=[];blobs=[]
 for f in sorted(source.rglob('*')):
  p=f.relative_to(source).as_posix()
  if not f.is_file() or not allowed(p):continue
  assert not f.is_symlink();data=f.read_bytes();assert len(data)<=(2097152 if p in ("usr/libexec/hg633-doh-engine","usr/sbin/hg633-software-fetch") else 1048576)
  files.append(dict(path=p,size=len(data),mode=493 if p.startswith(('usr/sbin/','usr/libexec/hg633-')) or p=='opt/zapret/nfq/nfqws' or p.endswith('.sh') else 420,sha256=hashlib.sha256(data).hexdigest()));blobs.append(data)
 assert 0<len(files)<=256 and sum(map(len,blobs))<=8388608
 assert re.fullmatch(r'[A-Za-z0-9_.-]{1,64}',release)
 m=dict(format=1,board='HG633-UBI-ROOT-V1',kernel=kernel.strip(),release=release,files=files)
 manifest=json.dumps(m,separators=(',',':'),ensure_ascii=True).encode();assert len(manifest)<=262144
 out.parent.mkdir(parents=True,exist_ok=True);out.write_bytes(MAGIC+struct.pack('>I',len(manifest))+manifest+b''.join(blobs))
 report={'release':release,'package':out.name,'files':len(files),'bytes':out.stat().st_size,'sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'scope':'applications; credentials/configuration/kernel/boot excluded'}
 out.with_suffix('.json').write_bytes((json.dumps(report,indent=2)+'\n').encode());print(json.dumps(report,indent=2));return report
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',type=Path,default=Path(__file__).resolve().parent.parent/'hg633-main-current/payload');p.add_argument('--kernel-id',type=Path,default=Path(__file__).resolve().parent/'kernel-id.txt');p.add_argument('--release',required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args();build(a.source,a.output,a.release,a.kernel_id.read_text())
