"""Publish immutable r6 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261122-r8')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r8 maintenance candidate. Adds a separate Reboot confirmation page and automatically completes firmware updates after kernel, payload and service startup checks. Install instructions: docs/MANUAL-INSTALL-52.md. Changes and validation: docs/SOFTWARE-REBOOT.md. ARM legacy-parser, reboot-handler and LuCI template tests passed. Full fresh DATA installation remains separately qualified. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
