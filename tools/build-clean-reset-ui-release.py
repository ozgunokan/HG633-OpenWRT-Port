"""Immutable r5 packaging wrapper: current clean root plus clean reset templates."""
from pathlib import Path
import argparse

def build(project,repo,staged,bootstrap,catalog,output):
    template=staged/'payload/usr/share/hg633-routing/factory-defaults.json'
    assert template.is_file(),'Generate the audited generic factory defaults first'
    path=repo/'tools/build-clean-current-release.py'
    source=path.read_text().replace('clean-52-candidate-20261106-r3','clean-52-candidate-20261106-r5').replace('clean-52-r3-','clean-52-r5-')
    ns={'__name__':'hg633_reset_release','__file__':str(path)};exec(compile(source,str(path),'exec'),ns)
    return ns['build'](project,repo,staged,bootstrap,catalog,output)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['project','repo','staged','bootstrap','catalog','output']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();build(a.project,a.repo,a.staged,a.bootstrap,a.catalog,a.output)
