"""Build HG633 firmware .bin: MAIN boot/tag plus applications/native modules.

No running settings, bootloader, SLAVE or DATA image is included. The owner's
private recovery credentials may be embedded in the boot image: keep it private.
Only a maintenance-capable bootstrap can install this format.
"""
from pathlib import Path
import argparse,json,hashlib,struct,zlib,runpy,re
MAGIC=b'HG633FW1'
CORE_NAMES=('firmware','upgrade','hg633-sha256','hg633-main-flash')
def allowed(path,app_allowed):
 if any(x in path for x in CORE_NAMES):return False
 return app_allowed(path) or bool(re.fullmatch(r'lib/modules/(?:hg633-zapret/)?[A-Za-z0-9_.-]+\.ko',path))
def validate_images(boot,tag,old):
 assert len(boot)==0x400000 and len(tag)==len(old)==0x20000
 crc=lambda b:zlib.crc32(b)^0xffffffff
 assert struct.unpack_from('<I',tag,508)[0]==crc(tag[:508]),'Tag CRC'
 assert struct.unpack_from('<I',tag,0x1f4)[0]==crc(boot),'Boot CRC'
 assert struct.unpack_from('<I',tag,0x3c)[0]==len(boot),'Boot length'
 changes=set(range(0x3c,0x40))|set(range(0x1f4,0x1f8))|set(range(0x1fc,0x200))
 assert all(a==b for i,(a,b) in enumerate(zip(tag,old)) if i not in changes),'Protected metadata changed'
def build(source,main,bootfile,tagfile,oldfile,source_kernel,target_kernel,release,out):
 assert re.fullmatch(r'[A-Za-z0-9_.-]{1,64}',release)
 boot=bootfile.read_bytes();tag=tagfile.read_bytes();validate_images(boot,tag,oldfile.read_bytes())
 app=runpy.run_path(str(main/'application-package.py'));files=[];blobs=[boot,tag]
 for p in sorted(source.rglob('*'),key=lambda p:p.relative_to(source).as_posix()):
  name=p.relative_to(source).as_posix()
  if not p.is_file() or not allowed(name,app['allowed']):continue
  assert not p.is_symlink()
  data=p.read_bytes();assert len(data)<=2097152
  if name.endswith('.ko'):
   assert data[:4]==b'\x7fELF' and data[4:6]==b'\x01\x01' and struct.unpack_from('<H',data,18)[0]==40,'ARM32 module required'
   assert b'vermagic=2.6.30 ' in data,'Module kernel release mismatch'
  mode=493 if name.startswith(('usr/sbin/','usr/libexec/hg633-')) or name.endswith('.sh') else 420
  files.append({'path':name,'size':len(data),'sha256':hashlib.sha256(data).hexdigest(),'mode':mode});blobs.append(data)
 assert 0<len(files)<=256 and sum(map(len,blobs))<=12582912
 manifest={'format':1,'board':'HG633-UBI-ROOT-V1','release':release,'source_kernel':source_kernel.strip(),'target_kernel':target_kernel.strip(),'main_boot':{'size':len(boot),'sha256':hashlib.sha256(boot).hexdigest()},'main_tag':{'size':len(tag),'sha256':hashlib.sha256(tag).hexdigest()},'files':files}
 assert manifest['source_kernel'].startswith('Linux version 2.6.30 ') and manifest['target_kernel'].startswith('Linux version 2.6.30 ')
 meta=json.dumps(manifest,separators=(',',':'),ensure_ascii=True).encode();assert len(meta)<=262144
 out.parent.mkdir(parents=True,exist_ok=True);out.write_bytes(MAGIC+struct.pack('>I',len(meta))+meta+b''.join(blobs))
 report={'file':out.name,'bytes':out.stat().st_size,'sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'release':release,'application_and_module_files':len(files),'native_kernel_modules':sum(f['path'].endswith('.ko') for f in files),'boot_bytes':len(boot),'tag_bytes':len(tag),'running_settings_DATA_SLAVE_bootloader_excluded':True,'private_recovery_material_may_be_embedded_in_bootstrap':True,'device_flash_performed':False}
 out.with_suffix('.json').write_text(json.dumps(report,indent=2)+'\n');return report
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--main',type=Path,required=True);p.add_argument('--boot',type=Path,required=True);p.add_argument('--tag',type=Path,required=True);p.add_argument('--old-tag',type=Path,required=True);p.add_argument('--source-kernel',type=Path,required=True);p.add_argument('--target-kernel',type=Path,required=True);p.add_argument('--release',required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args()
 print(json.dumps(build(a.main/'payload',a.main,a.boot,a.tag,a.old_tag,a.source_kernel.read_text(),a.target_kernel.read_text(),a.release,a.out),indent=2))
