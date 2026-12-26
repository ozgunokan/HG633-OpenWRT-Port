"""Publish r45 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261227-r45')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r45 maintenance candidate. The provider VLAN of a DSL WAN can be changed without a restart (before, a different VLAN on a running DSL line was always rolled back). WAN settings that cannot be applied now show the reason. Updates started from the OpenWrt companion app no longer wait forever when encrypted DNS is off. Includes all r44 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
