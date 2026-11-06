"""Publish immutable r4 clean-reset assets using the reviewed release guards."""
from pathlib import Path
import argparse
def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-current.py'
    source=path.read_text().replace('clean-52-candidate-20261106-r3','clean-52-candidate-20261106-r4')
    namespace={'__name__':'hg633_reset_publish','__file__':str(path)};exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['repo','assets','manifest']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();publish(a.repo,a.assets,a.manifest)
