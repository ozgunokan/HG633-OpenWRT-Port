"""Publish r42 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261223-r42')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r42 maintenance candidate. DSL page: CRC errors of the last 24 hours and their hourly average next to the count since sync (the router reads the counters once an hour; the history is kept in RAM and starts again after a reboot). Encrypted DNS and the NextDNS add-on share one entropy service instead of running two, about 3 MB less RAM. Delivered separately through the add-on feed: htop for the SSH or serial console (r32 or later). Includes all r41 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
