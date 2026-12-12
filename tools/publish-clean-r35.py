"""Publish r35 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261212-r35')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r35 maintenance candidate. Companion API for luci-app-hg633 (https://github.com/ozgunokan/luci-app-HG633) on the OpenWrt router behind the modem: in DSL bridge mode the router shows the DSL status and keeps the modem clock in sync through the management VLAN. Enable it under System > Administration > OpenWrt Companion (off by default). Includes all r34 changes (DSL bridge management VLAN, SNR target in bridge mode, browser clock without NTP); devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
