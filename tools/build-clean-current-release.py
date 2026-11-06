"""Package the current #52 clean seed and manual MAIN files. No device access.
Uses an audited clean bootstrap and exact signed catalog; private base inputs
remain local and are sanitized by build-clean-root-current.py.
"""
from pathlib import Path
import argparse,hashlib,json,runpy,shutil,struct,zipfile
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def build(project,repo,staged,bootstrap,catalog,output):
    assert not output.exists();output.mkdir(parents=True)
    tag='clean-52-candidate-20261106-r3';assets=output/'assets';assets.mkdir()
    root=output/'clean-root';kernel=bootstrap/'kernel-version';payload=staged/'payload'
    seed=runpy.run_path(str(repo/'tools/build-clean-root-current.py'))['build'](project/'hg633-main-current/private/root-seed-current.tar.gz',payload,repo,catalog,kernel,root)
    runpy.run_path(str(repo/'tests/clean-root-current.py'))['test'](seed,output/'arm-test',repo)
    shutil.copyfile(seed,assets/'HG633-clean-DATA-root.tar.gz')
    for name,source in [('HG633-clean-52.uImage',bootstrap/'boot/hg633-ipv6-52.uImage'),('HG633-clean-MAIN-boot.bin',bootstrap/'boot/main-ipv6-rootfs.jffs2'),('HG633-clean-MAIN-tag.bin',bootstrap/'boot/main-ipv6-tag.bin'),('hg633-sha256',payload/'usr/sbin/hg633-sha256'),('hg633-main-flash',payload/'usr/sbin/hg633-main-flash')]:shutil.copyfile(source,assets/name)
    builder=runpy.run_path(str(repo/'main/firmware-package.py'))['build']
    old=project/'hg633-main-current/private/main-tag.bin'
    assert len(old.read_bytes())==131072 and all(x in (0,255)for x in old.read_bytes()[512:])
    for source,label in [(repo/'main/kernel-id.txt','from49'),(kernel,'from52')]:
        file=assets/('HG633-clean-52-'+label+'.bin')
        builder(payload,repo/'main',assets/'HG633-clean-MAIN-boot.bin',assets/'HG633-clean-MAIN-tag.bin',old,source.read_text(),kernel.read_text(),'clean-52-r3-'+label,file)
        file.with_suffix('.json').unlink()
    for name,source in [('README.md',repo/'docs/MANUAL-INSTALL-52.md'),('CLEAN-DEFAULTS.md',repo/'docs/CLEAN-DEFAULTS.md'),('LOCAL-CLIENTS-SSH.md',repo/'docs/LOCAL-CLIENTS-SSH.md')]:shutil.copyfile(source,assets/name)
    (assets/'images').mkdir();shutil.copyfile(repo/'docs/images/hg633-uart-pinout.png',assets/'images/hg633-uart-pinout.png');shutil.copyfile(repo/'docs/images/hg633-uart-original.jpg',assets/'images/hg633-uart-original.jpg')
    report=json.loads((root/'clean-root-report.json').read_bytes());report.update(release=tag,stock_web_flash_supported=False,fresh_hardware_installation_tested=False,hardware_scope='Earlier #52 clean bootstrap and manual DATA preparation observed on second board; current SSH/PTTY/local-client payload live tested through guarded app update. Exact r3 seed not erased/reinstalled for release.',kernel_rebuilt=False,contains_personal_credentials_or_RF=False,core_package_version=next(p['version']for p in json.loads(catalog.read_bytes())['packages']if p['id']=='hg633-core'))
    (assets/'BUILD-VERIFICATION.json').write_text(json.dumps(report,indent=2)+'\n')
    return assets,report
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['project','repo','staged','bootstrap','catalog','output']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();build(a.project,a.repo,a.staged,a.bootstrap,a.catalog,a.output)
