"""Publish r32 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261210-r32')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r32 maintenance candidate. System > Software shows installed packages and add-ons that have a newer version (Update, Update all, readable versions such as 2026-12-09 22:32 (b3c882e)). The daily online check also refreshes the package lists and shows a notice on every page; optional automatic updates install packages and add-ons, or also firmware, once a day at a chosen hour (off by default). Add-ons named hg633-addon-* come from a separately signed catalog and need no firmware update; add-ons unknown to the firmware are skipped instead of hiding the whole list. Includes all r31 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
