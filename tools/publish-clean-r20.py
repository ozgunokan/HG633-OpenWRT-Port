"""Publish r20 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r20')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r20 maintenance candidate. Save & Apply no longer waits for a second confirmation from the browser: WAN, LAN, Wi-Fi, firewall, DNS/DoH, administration settings and restored backups take effect at once. Changing the Wi-Fi name or password used to drop the connection, so the confirmation never arrived and the previous settings returned. A failed apply (driver rejection, DFS, command error) still returns the previous settings; a setting that makes the router unreachable is no longer undone automatically, use the Reset button in that case. Includes all r19 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
