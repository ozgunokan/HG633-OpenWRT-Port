"""Publish r34 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261211-r34')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r34 maintenance candidate. DSL bridge mode: optional tagged management VLAN on LAN4 so the modem page stays reachable while bridged (off by default), bridge stop no longer fails on a missing CPU rule descriptor, and the SNR target can be changed in bridge mode with a Keep/Revert confirmation. PPPoE and Ethernet WAN behave as in r33. Includes all r33 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
