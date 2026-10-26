"""Ubuntu: matched SQM bootstrap for existing DATA; no device access or flash.

Uses the installed storage initramfs manifest with the reviewed scheduler/RX
kernel. Produces MAIN boot+tag bounded to the existing 4 MiB boot allocation.
The DATA root is updated separately, preserving settings and credentials.
"""
from pathlib import Path
import subprocess,re,shlex,shutil,hashlib,json,struct,zlib,importlib.util
kit=Path(__file__).resolve().parent;kernel=Path.home()/'hg633/hg633-rps47-kernel'
state=kit/'persistent-build';state.mkdir(exist_ok=True)
cfg=kernel/'.config';original=cfg.read_text()
assert 'CONFIG_NET_SCHED=y\n' in original and 'CONFIG_NET_SCH_FQ_CODEL=m\n' in original
assert 'hg633_memset_legacy' in (kernel/'arch/arm/lib/memset.S').read_text()
assert 'hg633_packet_copy' in (kernel/'net/core/hg633_rps.c').read_text(encoding='latin1')
old=(Path.home()/'hg633/hg633-storage-kernel/.config').read_text()
manifest=Path(re.search(r'^CONFIG_INITRAMFS_SOURCE="(.*)"',old,re.M).group(1))
rows={}
for line in manifest.read_text().splitlines():
 if not line.strip() or line.lstrip().startswith('#'):continue
 row=shlex.split(line);name=row[1]
 if row[0]=='file':
  dest=state/'bootstrap'/name.lstrip('/');dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(row[2],dest);row[2]=str(dest)
 rows[name]=row
assert rows['/init'][0]=='file'
# The old recovery manifest duplicates the full Wi-Fi binary even though its
# wired network/SSH fallback never loads or configures Wi-Fi. The normal DATA
# root retains all 42 stock modules. Remove this unused recovery-only copy.
fallback=(state/'bootstrap/etc/hg633/network-start.sh').read_bytes()
assert b'rtl8192cd' not in fallback and b'hg633-wifi-start' not in fallback
rows.pop('/vendor/modules/rtl8192cd.ko')
for d in ['/tmp/run','/tmp/lock']:rows.setdefault(d,['dir',d,'755','0','0'])
newmanifest=state/'initramfs.list';newmanifest.write_text('\n'.join(' '.join(r) for _,r in sorted(rows.items(),key=lambda i:(i[0].count('/'),i[0])))+'\n')
after=re.sub(r'^CONFIG_INITRAMFS_SOURCE=.*$',lambda _:f'CONFIG_INITRAMFS_SOURCE="{newmanifest}"',original,flags=re.M)
cfg.write_text(after)
# This vendor makefile can retain a CPIO after its manifest loses entries.
# Force regeneration of only generated initramfs outputs in the isolated tree.
for name in ['usr/initramfs_data.cpio','usr/initramfs_data.cpio.gz','usr/initramfs_data.o','usr/.initramfs_data.cpio.cmd','usr/.initramfs_data.o.cmd']:
 p=kernel/name
 if p.exists():p.unlink()
flags=['make','ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-','CONFIG_BUILD_CUSTOM_FMC_PRODUCT=y','STAGING_INC_DIR='+str(kernel/'include'),'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=']
with (state/'build.log').open('w') as log:
 subprocess.run(flags+['oldconfig'],cwd=kernel,input='\n'*4096,text=True,stdout=log,stderr=subprocess.STDOUT,check=True)
 def symbols(s):return dict(re.findall(r'^CONFIG_(\w+)=(.*)$',s,re.M))
 assert symbols(cfg.read_text())==symbols(after),'Unexpected kernel configuration change'
 subprocess.run(flags+['-j2','zImage','modules'],cwd=kernel,stdout=log,stderr=subprocess.STDOUT,check=True)
out=kit/'private/persistent';out.mkdir(parents=True,exist_ok=True)
image=out/'hg633-backfire-rps-storage.uImage'
subprocess.run(['mkimage','-A','arm','-O','linux','-T','kernel','-C','none','-a','0x81208000','-e','0x81208000','-n','HG633-RPS-Storage','-d',str(kernel/'arch/arm/boot/zImage'),str(image)],check=True)
data=image.read_bytes();head=bytearray(data[:64]);h=struct.unpack('>7I4B32s',head);head[4:8]=b'\0'*4
assert h[0]==0x27051956 and zlib.crc32(head)&0xffffffff==h[1] and zlib.crc32(data[64:])&0xffffffff==h[6]
assert len(data)==h[3]+64 and h[4]==h[5]==0x81208000
fsroot=state/'boot-filesystem';fsroot.mkdir(exist_ok=True);shutil.copy2(image,fsroot/'uImage')
fs=out/'main-rps-rootfs.jffs2'
subprocess.run(['mkfs.jffs2','--little-endian','--eraseblock=0x20000','--pagesize=2048','--no-cleanmarkers','--compression-mode=none','--pad','--root',str(fsroot),'--output',str(fs)],check=True)
spec=importlib.util.spec_from_file_location('persistent',Path.home()/'hg633/hg633-persistent-stage/build.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
data=m.hiboot_jffs_compat(fs.read_bytes())
assert len(data)<=0x400000,'Boot payload exceeds protected 4 MiB allocation; no candidate tag generated'
data+=b'\xff'*(0x400000-len(data));fs.write_bytes(data)
base=Path.home()/'hg633/hg633-main-current/private/main-tag.bin';tag=bytearray(base.read_bytes());assert len(tag)==0x20000 and m.crc(tag[:508])==struct.unpack_from('<I',tag,508)[0]
struct.pack_into('<I',tag,0x3c,len(data));struct.pack_into('<I',tag,0x1f4,m.crc(data));struct.pack_into('<I',tag,0x1fc,m.crc(tag[:508]));(out/'main-rps-tag.bin').write_bytes(tag)
assert all(tag[i]==base.read_bytes()[i] for i in range(len(tag)) if i not in set(range(0x3c,0x40))|set(range(0x1f4,0x1f8))|set(range(0x1fc,0x200)))
spec=importlib.util.spec_from_file_location('verify',Path.home()/'hg633/hg633-persistent-stage/verify_jffs.py');v=importlib.util.module_from_spec(spec);spec.loader.exec_module(v)
v.extract(data,0,len(data),state/'extracted-boot');assert (state/'extracted-boot/uImage').read_bytes()==image.read_bytes()
(out/'kernel.config').write_bytes(cfg.read_bytes())
report={'status':'PERSISTENT_BOOT_CANDIDATE_BUILT_NOT_FLASHED','boot_offset':'0x160000','boot_bytes':0x400000,'tag_offset':'0x20000','tag_bytes':0x20000,'DATA_preserved':True,'SLAVE_preserved':True,'root':'Existing UBI/gluebi JFFS2 DATA; no format or volume creation','fallback':'Existing RAM network/SSH fallback from storage manifest','sqm_default_enabled':False,'rx_steering_default':0,'rps_mode3_available':True,'hardware_boot_tested':False,'uimage_crc':'passed','jffs2_byte_readback':'passed','boot_payload_fits_DATA_boundary':True,'original_tag_sha256':hashlib.sha256(base.read_bytes()).hexdigest(),'files':{p.name:{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in [image,fs,out/'main-rps-tag.bin']}}
(kit/'persistent-candidate.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
