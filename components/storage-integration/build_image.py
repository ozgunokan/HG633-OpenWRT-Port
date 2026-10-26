from pathlib import Path
import shutil,shlex,subprocess,re,json,hashlib,importlib.util,struct
kit=Path(__file__).resolve().parent
src=Path.home()/'hg633/hg633-persistent-kernel'
root=Path.home()/'hg633/hg633-storage-kernel'
state=kit/'private/build-state';state.mkdir(parents=True,exist_ok=True);state.chmod(0o700)
original_config=(src/'.config').read_text();old_manifest=Path(re.search(r'^CONFIG_INITRAMFS_SOURCE="(.*)"$',original_config,re.M).group(1))
entries={}
for line in old_manifest.read_text().splitlines():
 if not line.strip() or line.lstrip().startswith('#'):continue
 f=shlex.split(line);entries[f[1]]=f
for name,f in entries.items():
 if f[0]!='file':continue
 dst=state/'fallback-root'/name.lstrip('/');dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(f[2],dst);f[2]=str(dst)
for name,source,mode in [('/init',kit/'storage_init','0755'),('/etc/hg633/storage-prepare.sh',kit/'storage-prepare.sh','0755'),('/lib/modules/hg633_data_ubi.ko',kit/'nand-module/hg633_data_ubi.ko','0644'),('/lib/modules/hg633_ubi.ko',Path.home()/'hg633/hg633-ubi-stage/ubi/ubi.ko','0644')]:
 entries[name]=['file',name,str(source),mode,'0','0']
 for parent in Path(name).parents:
  if str(parent)!='/':entries.setdefault(str(parent),['dir',str(parent),'0755','0','0'])
entries['/newroot']=['dir','/newroot','0755','0','0']
manifest=state/'initramfs.list';manifest.write_text('\n'.join(' '.join(v) for k,v in sorted(entries.items(),key=lambda kv:(len(Path(kv[0]).parts),kv[0])))+'\n')
if not root.exists():
 def ignore(directory,names):return [n for n in names if 'backup-' in n]
 print('Copying isolated kernel for storage integration',flush=True);shutil.copytree(src,root,symlinks=True,ignore=ignore)
 (root/'hg633-storage-build.json').write_text(json.dumps({'source':str(src)}))
assert json.loads((root/'hg633-storage-build.json').read_text())['source']==str(src)
config=re.sub(r'^CONFIG_INITRAMFS_SOURCE=.*$',lambda m:'CONFIG_INITRAMFS_SOURCE="'+str(manifest)+'"',original_config,flags=re.M);(root/'.config').write_text(config)
def flags(s):return dict(re.findall(r'^CONFIG_(\w+)=(.*)$',s,re.M))
expected=flags(config)
base=['make','ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-','STAGING_INC_DIR='+str(root/'include'),'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=']
with (kit/'kernel-config.log').open('w') as log:
 r=subprocess.run(base+['oldconfig'],cwd=root,input='\n'*4096,text=True,stdout=log,stderr=subprocess.STDOUT)
assert r.returncode==0 and flags((root/'.config').read_text())==expected
with (kit/'kernel-build.log').open('w') as log:r=subprocess.run(base+['-j2','zImage'],cwd=root,stdout=log,stderr=subprocess.STDOUT)
assert r.returncode==0, 'Kernel build failed; inspect kernel-build.log'
assert flags((root/'.config').read_text())==expected
output=kit/'private/hg633-backfire-storage.uImage'
subprocess.run(['mkimage','-A','arm','-O','linux','-T','kernel','-C','none','-a','0x81208000','-e','0x81208000','-n','HG633-Backfire-Storage','-d',str(root/'arch/arm/boot/zImage'),str(output)],check=True)
# Same Hi-Boot compatibility implementation used by installed working firmware.
spec=importlib.util.spec_from_file_location('persistent',Path.home()/'hg633/hg633-persistent-stage/build.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
m.check_uimage(output)
fsroot=kit/'private/boot-filesystem';fsroot.mkdir(exist_ok=True);shutil.copy2(output,fsroot/'uImage')
filesystem=kit/'private/main-storage-rootfs.jffs2'
subprocess.run(['mkfs.jffs2','--little-endian','--eraseblock=0x20000','--pagesize=2048','--no-cleanmarkers','--compression-mode=none','--pad','--root',str(fsroot),'--output',str(filesystem)],check=True)
data=m.hiboot_jffs_compat(filesystem.read_bytes());filesystem.write_bytes(data)
assert len(data)<=0x400000, 'New boot payload would collide with DATA! Do not flash.'
old=Path.home()/'hg633/hg633-main-install/main-phy-tag.bin'
if not old.exists():old=Path.home()/'hg633/hg633-main-install/main-tag-block.bin'
tag=bytearray(old.read_bytes());assert m.crc(tag[:508])==struct.unpack_from('<I',tag,508)[0]
struct.pack_into('<I',tag,0x3c,len(data));struct.pack_into('<I',tag,0x1f4,m.crc(data));struct.pack_into('<I',tag,0x1fc,m.crc(tag[:508]));(kit/'private/main-storage-tag.bin').write_bytes(tag)
# Parse and extract generated JFFS2, compare every uImage byte.
spec=importlib.util.spec_from_file_location('verify',Path.home()/'hg633/hg633-persistent-stage/verify_jffs.py');v=importlib.util.module_from_spec(spec);spec.loader.exec_module(v)
v.extract(data,0,len(data),kit/'private/extracted-boot');assert (kit/'private/extracted-boot/uImage').read_bytes()==output.read_bytes()
report={'status':'BUILT_NOT_BOOTED_NOT_FLASHED','uart_unavailable':True,'feature_flags_changed':['INITRAMFS_SOURCE only'],'fallback':'original RAM network/SSH supervisor if storage preparation fails','data_mount':'UBI gluebi JFFS2 then switch_root; tmpfs /tmp','source_preserved':True,'image_bytes':output.stat().st_size,'boot_fs_bytes':len(data),'boot_fs_max':0x400000,'files':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [output,filesystem,kit/'private/main-storage-tag.bin']}}
(kit/'image-build-report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
