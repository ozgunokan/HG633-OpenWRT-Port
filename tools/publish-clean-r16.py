"""Publish r16 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r16')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r16 maintenance candidate. System > Software can now install optional add-ons from a separate signed catalog: NextDNS profiles (per-client NextDNS with health checks; DNS falls back to the normal resolver if an engine stops) and Gecikme Haritasi (latency map; remote probe off by default). Add-ons are not part of the firmware and are confined to their own files. Includes all r15 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
