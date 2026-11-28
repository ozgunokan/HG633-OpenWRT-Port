"""Publish r26 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261128-r26')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r26 maintenance candidate. Adds support for the optional Cloudflare Tunnel add-on (System > Software): the package downloader accepts the new add-on and packages up to 16 MiB, with per-add-on size limits. cloudflared itself is not part of the firmware. Includes all r25 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
