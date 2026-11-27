"""Publish r23 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r23')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r23 maintenance candidate. LuCI page fixes after a full page check on two routers: Status > Realtime Graphs Load (script error, 15-minute value), Traffic (sent bytes shown as 0, interface tabs returning 404, closed interfaces listed) and Connections (always-zero Transfer column hidden); Backup / Restore no longer shows an old Settings confirmed box. Includes all r22 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
