"""Publish r39 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261216-r39')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r39 maintenance candidate. Dark appearance fixes: the firmware and package update notices, the Edit and Restart buttons on the Interfaces page and the WAN DNS add button were light teal or light green with white text; the realtime load, traffic and connection graphs were white boxes. Add-on pages (home panel, ad blocker, Tailscale, latency map) were fixed in their own packages. Includes all r38 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
