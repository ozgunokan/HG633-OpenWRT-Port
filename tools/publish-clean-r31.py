"""Publish r31 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261209-r31')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r31 maintenance candidate. USB: disks are mounted again (the device has no hotplug, so the USB watcher now creates the /dev/sdX node), and the new optional USB storage add-on (System > Software, r31 or later) manages the disk from LuCI with an optional LAN share. Guest Wi-Fi uses the radio PHY mode (802.11n/ac, WMM, aggregation) instead of legacy 54 Mbps. Kernel Log no longer shows driver ^M lines. The WAN/DSL event log records Ethernet WAN cable pulls. Includes all r30 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
