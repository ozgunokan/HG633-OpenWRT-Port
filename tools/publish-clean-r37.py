"""Publish r37 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261215-r37')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r37 maintenance candidate. The add-on downloader accepts the new Tailscale add-on (System > Software, then Services > Tailscale): reach the modem, and optionally the home network or the home connection as an exit node, from anywhere without opening ports; userspace networking because the kernel has no TUN driver. The Overview page shows DSL bridge mode (protocol, DSL VLAN to LAN4, IP/DNS on the router behind the modem) instead of Unknown/reconnecting. New add-ons that need no firmware update: LED effects and Home network panel. Includes all r36 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
