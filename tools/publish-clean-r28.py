"""Publish r28 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261208-r28')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r28 maintenance candidate. Online firmware updates: the router checks a signed update channel once a day and shows new releases on Overview and System > Firmware updates; Install update downloads, verifies and installs the release in one step. Also: lower memory use of background services (cached settings reads), second DNS server field with a + button, NextDNS health check, TCPMSS fix for SYN packets with data, persistent WAN/DSL event log, quieter boot and system logs. Includes all r27 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
