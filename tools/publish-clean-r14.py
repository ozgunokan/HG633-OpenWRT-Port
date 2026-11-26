"""Publish r14 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r14')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r14 maintenance candidate. Hardware offload on all wired LAN ports (LAN1 when DSL is the WAN), over DSL as well as Ethernet PPPoE, now including UDP; LAN1 is a LAN port in DSL mode; WAN DNS (DoH/ISP/Manual) on Interfaces and Status; optional factory reset after a kept firmware update and a Reboot / Reset page; Internet LED blinks with traffic; DSL counter and per-band SNR display fixes. Includes all r13 fixes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
