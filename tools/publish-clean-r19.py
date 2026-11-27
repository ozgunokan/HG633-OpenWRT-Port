"""Publish r19 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r19')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body='        body=(\'Clean #52 r19 maintenance candidate (includes the unreleased r18 fixes). Firmware updates no longer stop with "Insufficient DATA space": the Firmware updates page frees the space taken by an interrupted preparation and by the old recovery copy, prepares the update in the background so a closed page or a timeout cannot cut it off, and interrupted preparations are removed at every start. System > Software keeps room for firmware updates when installing add-ons, warns when space is short, and now lists the add-ons and newer package versions (the opkg source line was missing). Devices on an older release can update hg633-core from System > Software first, or remove /etc/hg633/firmware-update/staging and /etc/hg633/firmware-update/previous over SSH. Includes all r17 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: \'+head)\n'
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
