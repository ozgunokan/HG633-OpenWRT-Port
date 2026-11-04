"""Repack the reviewed #52 kernel with credential-free RAM recovery.

Only INITRAMFS_SOURCE changes. The kernel build identity and ABI must match the
existing #52 modules/catalog. This builds and audits; it never flashes a device.
"""
from pathlib import Path
import argparse,gzip,hashlib,json,os,re,shlex,shutil,subprocess

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def build(source,output):
    assert not output.exists(),'Use a new isolated directory'
    output.mkdir(parents=True,mode=0o700);boot=output/'bootstrap';boot.mkdir()
    original=source/'kernel';kernel=output/'kernel'
    baseline={name:sha(original/name)for name in ['.config','Module.symvers','vmlinux','arch/arm/boot/zImage']}
    rows={};denied=[]
    for line in(source/'initramfs.list').read_text().splitlines():
        if not line.strip()or line.startswith('#'):continue
        row=shlex.split(line);name=row[1]
        if row[0]=='file':
            data=Path(row[2]).read_bytes()
            if name=='/etc/passwd':
                denied.extend(v.split(b':')[1]for v in data.splitlines()if len(v.split(b':'))>1 and v.split(b':')[1].startswith(b'$'))
                data=b'\n'.join(b':'.join([v.split(b':')[0],b'!',*v.split(b':')[2:]])for v in data.splitlines()if v)+b'\n'
            if any(s in name for s in ['host_rsa','authorized_keys','dropbear_rsa_host_key','dropbear_dss_host_key']):
                if data:denied.append(data)
                continue
            if name.startswith(('/root/','/tmp/')):continue
            if name.startswith('/etc/hg633/')and name not in ['/etc/hg633/network-start.sh','/etc/hg633/storage-prepare.sh']:continue
            if name in ['/etc/shadow','/etc/ppp/chap-secrets','/etc/ppp/pap-secrets']:continue
            if name in ['/etc/config/network','/etc/config/dropbear','/etc/config/firewall','/etc/config/dhcp','/etc/ppp/options','/etc/firewall.user']:data=b''
            if name=='/etc/config/system':data=b"config system 'system'\n option hostname 'HG633'\n"
            if name=='/etc/hosts':data=b'127.0.0.1 localhost\n'
            dest=boot/name.lstrip('/');dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(data);row[2]=str(dest)
        rows[name]=row
    for name,row in rows.items():
        if row[0]=='file':
            data=Path(row[2]).read_bytes();assert not any(v in data for v in denied if len(v)>20),'Recovery credential in '+name
            assert not re.search(br'ssh-(?:rsa|ed25519) AAAA[A-Za-z0-9+/]{60}|(?m:^root:\$[156]\$)',data),name
    listing=output/'initramfs.list';listing.write_text('\n'.join(' '.join(v)for _,v in sorted(rows.items(),key=lambda kv:(kv[0].count('/'),kv[0])))+'\n')
    subprocess.run(['cp','-a','--reflink=auto',str(original),str(kernel)],check=True)
    config=(kernel/'.config').read_bytes();new,n=re.subn(br'^CONFIG_INITRAMFS_SOURCE=.*$',b'CONFIG_INITRAMFS_SOURCE="'+str(listing).encode()+b'"',config,flags=re.M);assert n==1
    (kernel/'.config').write_bytes(new)
    for name in ['usr/initramfs_data.cpio','usr/initramfs_data.cpio.gz','usr/initramfs_data.o','usr/.initramfs_data.cpio.cmd','usr/.initramfs_data.o.cmd']:
        p=kernel/name
        if p.exists():p.unlink()
    env=dict(os.environ,KBUILD_BUILD_VERSION='52',KBUILD_BUILD_TIMESTAMP='Wed Nov 4 08:15:09 +03 2026',KBUILD_BUILD_USER='dragon',KBUILD_BUILD_HOST='dragon-virtual-machine')
    cmd=['make','-C',str(kernel),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-','CONFIG_BUILD_CUSTOM_FMC_PRODUCT=y','STAGING_INC_DIR='+str(kernel/'include'),'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=','-j4','zImage','modules']
    with (output/'build.log').open('wb')as log:r=subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
    assert r.returncode==0,'See private build.log'
    assert (kernel/'.config').read_bytes()==new,'Unexpected config drift'
    assert sha(kernel/'Module.symvers')==baseline['Module.symvers'],'ABI/export drift'
    assert baseline=={name:sha(original/name)for name in baseline},'Input tree changed'
    lines=subprocess.check_output(['arm-linux-gnueabi-strings',str(kernel/'vmlinux')],text=True).splitlines();banner=[s for s in lines if s.startswith('Linux version 2.6.30 ')]
    assert banner==[(source/'kernel-version').read_text().strip()],'Exact catalog kernel identity drift'
    # Audit the actual generated CPIO, rather than only its input directory.
    archive=kernel/'usr/initramfs_data.cpio';raw=archive.read_bytes()if archive.exists()else gzip.decompress((kernel/'usr/initramfs_data.cpio.gz').read_bytes())
    pos=0;count=0
    while True:
        assert raw[pos:pos+6]==b'070701';v=[int(raw[pos+6+i*8:pos+14+i*8],16)for i in range(13)];size,namesize=v[6],v[11];pos+=110
        name=raw[pos:pos+namesize-1].decode();pos=(pos+namesize+3)&~3
        data=raw[pos:pos+size];pos=(pos+size+3)&~3
        if name=='TRAILER!!!':break
        assert not any(s in name for s in ['host_rsa','authorized_keys','wifi-rf.json','wifi-config/wifi']),name
        assert not any(secret in data for secret in denied if len(secret)>20),'Credential in generated CPIO'
        count+=1
    report={'status':'BUILT_NOT_BOOTED_NOT_FLASHED','kernel_version':banner[0],'zImage':{'bytes':(kernel/'arch/arm/boot/zImage').stat().st_size,'sha256':sha(kernel/'arch/arm/boot/zImage')},'Module.symvers_sha256':sha(kernel/'Module.symvers'),'bootstrap_CPIO_entries_audited':count,'existing_kernel_code_identity_and_ABI_preserved':True,'contains_private_recovery_inputs':False,'baseline_and_production_inputs_unchanged':True,'fresh_hardware_boot_tested':False}
    (output/'kernel-version').write_text(banner[0]+'\n');(output/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args();build(a.source,a.output)
