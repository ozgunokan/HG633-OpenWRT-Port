"""Publish r17 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r17')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r17 maintenance candidate. Factory reset is a real reset now: besides the settings, add-ons installed from System > Software are removed and packages updated from Software go back to the version of the installed firmware. The Reset to factory defaults option of a firmware update runs during the first start of the new software, so the router restarts only once; if the update fails, the previous software and settings return. Includes all r16 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
