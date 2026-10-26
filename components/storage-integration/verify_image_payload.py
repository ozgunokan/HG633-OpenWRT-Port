from pathlib import Path
import shlex,json,hashlib
kit=Path(__file__).resolve().parent
raw=(Path.home()/'hg633/hg633-storage-kernel/usr/initramfs_data.cpio').read_bytes();entries={};pos=0
while raw[pos:pos+6] in (b'070701',b'070702'):
 fields=[int(raw[pos+6+i*8:pos+14+i*8],16) for i in range(13)]
 size,namesize=fields[6],fields[11]
 name=raw[pos+110:pos+110+namesize-1].decode().lstrip('/')
 off=(pos+110+namesize+3)&~3
 if name=='TRAILER!!!':break
 entries[name]=raw[off:off+size];pos=(off+size+3)&~3
count=0
for line in (kit/'private/build-state/initramfs.list').read_text().splitlines():
 f=shlex.split(line)
 if f[0]!='file':continue
 assert entries[f[1].lstrip('/')]==Path(f[2]).read_bytes(),f[1]
 count+=1
report=json.loads((kit/'image-build-report.json').read_text());report['embedded_regular_files_verified']=count;report['embedded_bootstrap_matches_latest_source']=True;report['native_markbad_path']='DATA-scoped vendor provider with real marker readback; generic OOB writes blocked';report['native_hardware_failure_injection_tested']=False
(kit/'image-build-report.json').write_text(json.dumps(report,indent=2)+'\n')
print('ACTUAL_KERNEL_INITRAMFS_ALL_REGULAR_FILES_MATCH: '+str(count))
