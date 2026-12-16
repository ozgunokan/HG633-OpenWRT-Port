"""Publish r40 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261216-r40')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r40 maintenance candidate. DSL error counters: the DSL processor clears its ShowTime CRC, FEC and errored-second counters every 24 hours of sync without a resync, so the DSL page showed e.g. 280 errors one day and 11 the next. The modem now adds the cleared values up and shows the counts since the start of the sync (with a Complete/Partial note), and the clock watcher reads them once before each daily clear. Also on the r39 branch since r39: Tailscale add-on start diagnostics and optional USB swap (both delivered through the add-on feed). Includes all r39 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
