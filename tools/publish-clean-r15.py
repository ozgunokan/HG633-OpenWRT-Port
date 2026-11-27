"""Publish r15 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r15')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r15 maintenance candidate. The Firmware updates page offers an optional Reset to factory defaults (Recommended) that runs right after the update completes automatically, and states clearly that Verify does not install; a factory reset keeps the installed version record. r14 shipped this option in files the updater never replaces, so it did not reach installed devices. Includes all r14 changes (hardware offload on all wired LAN ports, DSL and UDP; LAN1 as LAN port with DSL; WAN DNS display; Reboot / Reset page; Internet LED activity; DSL display fixes). Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
