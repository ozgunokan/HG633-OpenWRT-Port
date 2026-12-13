"""Publish r36 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261213-r36')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r36 maintenance candidate. Companion API 2 for luci-app-hg633 1.1 or later (https://github.com/ozgunokan/luci-app-HG633) on the OpenWrt router behind the modem: SNR target, WAN/DSL event log, modem reboot, DSL restart and firmware updates. In DSL bridge mode the modem has no Internet of its own: the router downloads the update and passes it to the modem, which verifies the signed channel, release, kernel, size and SHA256 itself. Includes all r35 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
