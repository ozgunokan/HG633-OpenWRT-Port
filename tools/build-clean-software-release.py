"""Build the #52 r6 Software/Reboot maintenance release with existing guards."""
from pathlib import Path
import argparse

def build(project,repo,staged,bootstrap,catalog,output):
    path=repo/'tools/build-clean-current-release.py'
    source=path.read_text().replace('clean-52-candidate-20261106-r3','clean-52-candidate-20261122-r6').replace('clean-52-r3-','clean-52-r6-')
    namespace={'__name__':'hg633_software_release','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    return namespace['build'](project,repo,staged,bootstrap,catalog,output)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['project','repo','staged','bootstrap','catalog','output']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();build(args.project,args.repo,args.staged,args.bootstrap,args.catalog,args.output)
