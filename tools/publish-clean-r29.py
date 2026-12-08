"""Publish r29 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261209-r29')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r29 maintenance candidate. Logs: Kernel Log shows time stamps and hides known driver and boot messages by default (one click shows them; the log and download keep everything), System Log no longer repeats kernel lines. Clock: the restored boot time is saved every 15 minutes and WAN/DSL events written before the first NTP sync are corrected. Update page: a clear message when the sign-in session has expired. Includes all r28 changes; devices on r28 can use Install update. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
