"""Create a new IPv6 kernel candidate containing the rebuilt DATA boot modules.
All outputs stay private. Never writes production, baseline, #50, DATA or router.
"""
from pathlib import Path
import argparse,hashlib,json,re,shutil,subprocess

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--project',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--modules',type=Path,required=True)
    p.add_argument('--build-number',type=int,default=52)
    a=p.parse_args();project=a.project.resolve();out=a.output.resolve();mods=a.modules.resolve()
    cand=project/'hg633-ipv6-kernel';review=project/'hg633-ipv6-review'
    expected='db812950b0e9baa162366ce09a180591326a2b9805e300c9b4d9c7a69eda04ff'
    assert sha(cand/'arch/arm/boot/zImage')==expected
    report=json.loads((mods/'report.json').read_bytes())
    for rel,row in report['modules'].items():assert sha(mods/rel)==row['sha256'],rel
    assert report['strong_imports_resolved_against_candidate_and_retained_vendor_exports']
    keep=[cand/'.config',cand/'vmlinux',cand/'Module.symvers',cand/'arch/arm/boot/zImage',project/'hg633-main-current/private/main-tag.bin',project/'hg633-main-current/private/main-rootfs.jffs2']
    before={str(x):sha(x) for x in keep}
    assert not out.exists(),'Use a new output directory'
    assert a.build_number>=52, 'Use a distinct build identity for corrected maintenance candidates'
    out.mkdir(parents=True,mode=0o700)
    kernel=out/'kernel';bootstrap=out/'bootstrap'
    shutil.copytree(cand,kernel,symlinks=True)
    (kernel/'.version').write_text(str(a.build_number-1)+'\n')
    shutil.copytree(review/'private/bootstrap',bootstrap,symlinks=True)
    for src,dst in [('nand/hg633_data_ubi.ko','hg633_data_ubi.ko'),('ubi/ubi.ko','hg633_ubi.ko')]:
        shutil.copyfile(mods/src,bootstrap/'lib/modules'/dst)
    data_adapter=(bootstrap/'lib/modules/hg633_data_ubi.ko').read_bytes()
    assert b'parm=main_access:' in data_adapter and b'parm=main_write_enable:' in data_adapter, 'Recovery ABI regression'
    oldlist=(review/'private/initramfs.list').read_bytes()
    listing=out/'initramfs.list'
    listing.write_bytes(oldlist.replace(str(review/'private/bootstrap').encode(),str(bootstrap).encode()))
    config=(kernel/'.config').read_bytes()
    config,n=re.subn(br'^CONFIG_INITRAMFS_SOURCE=.*$',b'CONFIG_INITRAMFS_SOURCE="'+str(listing).encode()+b'"',config,flags=re.M)
    assert n==1
    (kernel/'.config').write_bytes(config)
    cmd=['make','-C',str(kernel),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-',
         'CONFIG_BUILD_CUSTOM_FMC_PRODUCT=y','STAGING_INC_DIR='+str(kernel/'include'),
         'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=','-j4','zImage','modules']
    with (out/'build.log').open('wb') as log:r=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT)
    logtext=(out/'build.log').read_text(errors='replace')
    assert r.returncode==0 and not re.search(r'undefined!|ERROR:',logtext),logtext[-6000:]
    assert before=={str(x):sha(x) for x in keep},'A baseline or production input changed'
    version=(kernel/'include/linux/compile.h').read_text()
    strings=subprocess.run(['arm-linux-gnueabi-strings',str(kernel/'vmlinux')],check=True,capture_output=True,text=True).stdout
    banners=[s for s in strings.splitlines() if s.startswith('Linux version 2.6.30 ')]
    assert len(banners)==1,banners
    (out/'kernel-version').write_text(banners[0]+'\n')
    zimage=kernel/'arch/arm/boot/zImage'
    summary={'status':'BUILT_NOT_BOOTED_NOT_FLASHED','kernel_version':banners[0],
             'zImage':{'sha256':sha(zimage),'bytes':zimage.stat().st_size},
             'Module.symvers_sha256':sha(kernel/'Module.symvers'),
             'bootstrap_modules':{n:sha(bootstrap/'lib/modules'/n) for n in ['hg633_data_ubi.ko','hg633_ubi.ko']},
             'baseline_and_production_inputs_unchanged':True,'contains_private_recovery_inputs':True}
    (out/'report.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps(summary,indent=2))

if __name__=='__main__':main()
