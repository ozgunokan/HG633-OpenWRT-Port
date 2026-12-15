"""Publish r38 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261215-r38')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r38 maintenance candidate. The time service keeps the NTP client log small (in DSL bridge mode the modem has no Internet, ntpd failed every second and its log filled the RAM disk). The DSL runtime folders in RAM carry a README so they are not mistaken for test leftovers. The Unsaved changes window shows an apply that is still running (a 5 GHz DFS channel waits up to 10 minutes for its radar check), clears an apply whose page was closed when you press Discard, and shows errors without Lua file paths. Turkish menu name for the new Ad blocker add-on. Includes all r37 changes; devices on r28 or later can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
