"""Publish r7 using the reviewed release and hash verification guards."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-software.py'
    source=path.read_text().replace('clean-52-candidate-20261122-r6','clean-52-candidate-20261122-r7').replace('Clean #52 r6','Clean #52 r7').replace('Fixes the Software listing crash','Recovers missing baseline package records and fixes the Software listing crash')
    namespace={'__name__':'hg633_package_repair_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
