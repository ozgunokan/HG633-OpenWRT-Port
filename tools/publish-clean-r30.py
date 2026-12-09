"""Publish r30 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261209-r30')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r30 maintenance candidate. Guest Wi-Fi: separate 2.4 GHz and 5 GHz guest networks with their own addresses and DHCP, no access to the router, LAN or IPv6. WAN IPv6: the WAN6 page now works (IPv6 connection Disabled/Automatic, off by default); a delegated global prefix is preferred for LAN, and an IPv6 failure is shown on the page but never stops IPv4 WAN. Zapret: IPv6 rules load IPv6 connection tracking. LAN DHCP answers authoritatively. Settings are read without the old libuci path. Includes all r29 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
