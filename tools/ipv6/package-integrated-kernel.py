#!/usr/bin/env python3
"""Package an integrated candidate described by its private build report.
No kernel rebuild, production mutation, router access or flash operation.
"""
from pathlib import Path
import argparse,hashlib,importlib.util,json,os,shutil,struct,subprocess,zlib
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--report',type=Path,required=True)
args=parser.parse_args()
build=json.loads(args.report.read_bytes())
assert build['status']=='BUILT_NOT_BOOTED_NOT_FLASHED'
parent=args.report.resolve().parent
h=Path.home()/'hg633';candidate=parent/'kernel';review=h/'hg633-ipv6-review';prod=h/'hg633-main-current'
expected=build['zImage']['sha256']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
zimage=candidate/'arch/arm/boot/zImage';assert sha(zimage)==expected and zimage.stat().st_size==build['zImage']['bytes']
label=build['kernel_version'].split(' #',1)[1].split()[0]
assert label.isdigit()
baseline=h/'hg633-maintenance-kernel';before={str(p):sha(p)for p in [baseline/'.config',baseline/'vmlinux',candidate/'.config',candidate/'vmlinux',zimage,prod/'private/main-tag.bin',prod/'private/main-rootfs.jffs2']}
private=review/'private';private.mkdir(exist_ok=True);private.chmod(0o700)
out=parent/'boot';assert not out.exists(),'Output already exists; inspect the prior report';out.mkdir(mode=0o700)
image=out/('hg633-ipv6-'+label+'.uImage')
subprocess.run(['mkimage','-A','arm','-O','linux','-T','kernel','-C','none','-a','0x81208000','-e','0x81208000','-n','HG633-IPv6-'+label,'-d',str(zimage),str(image)],check=True,capture_output=True)
raw=image.read_bytes();head=bytearray(raw[:64]);magic,hcrc,stamp,size,load,entry,dcrc=struct.unpack('>7I',head[:28]);head[4:8]=b'\0'*4
assert magic==0x27051956 and load==entry==0x81208000 and size+64==len(raw)
assert zlib.crc32(head)&0xffffffff==hcrc and zlib.crc32(raw[64:])&0xffffffff==dcrc
assert raw[64:]==zimage.read_bytes()
fsroot=out/'boot-filesystem';fsroot.mkdir(mode=0o700);shutil.copyfile(image,fsroot/'uImage')
fs=out/'main-ipv6-rootfs.jffs2'
subprocess.run(['mkfs.jffs2','--little-endian','--eraseblock=0x20000','--pagesize=2048','--no-cleanmarkers','--compression-mode=none','--pad','--root',str(fsroot),'--output',str(fs)],check=True,capture_output=True)
def module(name,path):
 spec=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
existing=h/'hg633-persistent-stage';builder=module('hg633_existing_boot_builder',existing/'build.py');verifier=module('hg633_existing_boot_verifier',existing/'verify_jffs.py')
data=builder.hiboot_jffs_compat(fs.read_bytes());unpad=len(data);assert unpad<=0x400000,'Boot image exceeds existing 4 MiB allocation'
data+=b'\xff'*(0x400000-len(data));fs.write_bytes(data)
original=(prod/'private/main-tag.bin').read_bytes();tag=bytearray(original)
assert len(tag)==0x20000 and builder.crc(tag[:508])==struct.unpack_from('<I',tag,508)[0]
struct.pack_into('<I',tag,0x3c,len(data));struct.pack_into('<I',tag,0x1f4,builder.crc(data));struct.pack_into('<I',tag,0x1fc,builder.crc(tag[:508]))
assert all(a==b for i,(a,b)in enumerate(zip(tag,original))if i not in set(range(0x3c,0x40))|set(range(0x1f4,0x1f8))|set(range(0x1fc,0x200)))
assert builder.crc(tag[:508])==struct.unpack_from('<I',tag,508)[0] and builder.crc(data)==struct.unpack_from('<I',tag,0x1f4)[0]
tagfile=out/'main-ipv6-tag.bin';tagfile.write_bytes(tag)
extract=out/'extracted-boot';verifier.extract(data,0,len(data),extract);assert(extract/'uImage').read_bytes()==raw
assert all(sha(Path(p))==digest for p,digest in before.items()),'Baseline/candidate/production input changed'
report={'status':'PRIVATE_BOOT_PACKAGE_BUILT_HARDWARE_QUALIFICATION_REQUIRED','kernel_build':'#'+label,'zImage_sha256':expected,'kernel_rebuilt':False,'existing_MAIN_boot_offset':'0x160000','existing_MAIN_tag_offset':'0x20000','boot_allocation_bytes':0x400000,'tag_bytes':0x20000,'un_padded_JFFS2_bytes':unpad,'uImage_header_and_payload_CRC':'passed','JFFS2_extracted_uImage_byte_identical':True,'vendor_tag_CRC_and_unrelated_fields':'passed','baseline_candidate_and_production_inputs_unchanged':True,'DATA_SLAVE_bootloader_modified':False,'router_accessed':False,'flashed':False,'hardware_boot_tested':False,'private_artifacts_contain_existing_recovery_bootstrap':True,'files':{p.name:{'bytes':p.stat().st_size,'sha256':sha(p)}for p in [image,fs,tagfile]},'packaging_helper_sources':{p.name:sha(p)for p in[existing/'build.py',existing/'verify_jffs.py']}}
(out/'boot-package-report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
