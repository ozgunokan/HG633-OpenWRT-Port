"""Publish r18 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r18')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body='        body=(\'Clean #52 r18 maintenance candidate. Fixes firmware updates stopping with "Insufficient DATA space for firmware staging and rollback": the recovery copy of the release before the current one (about 4.3 MB) was never removed. The Firmware updates page now frees that space before the upload and shows a clear message if space is still short. System > Software now lists the add-ons and newer package versions (the opkg source line was missing, so only installed packages were shown). Devices on an older release can update hg633-core from System > Software first, or remove /etc/hg633/firmware-update/previous over SSH. Includes all r17 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: \'+head)\n'
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
