"""Publish r41 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261223-r41')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r41 maintenance candidate. USB storage: a disk is mounted even if files were left in the mount folder while no disk was connected; a disk pulled out while in use (open file, share, idle swap) no longer blocks its mount path, so it works again when it is plugged back in; the mount log in RAM is limited to 16 KB. Delivered separately through the add-on feeds: Wake on LAN add-on, devices excluded from the ad blocker, and the reason a USB disk could not be mounted on the USB storage page. Includes all r40 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
