"""Publish r24 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r24')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r24 maintenance candidate. Routers first installed before 2026-11-24 kept an ASCII-only JSON reader on a path that firmware updates never replace: settings backups containing Turkish characters failed with Invalid JSON string and NextDNS saves answered Gecersiz veri. r24 adds an updatable UTF-8 reader used by all updatable modules. Includes all r23 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
