"""Publish r21 maintenance assets using the original release checks."""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py'
    source=path.read_text().replace('clean-52-candidate-20261104','clean-52-candidate-20261127-r21')
    start=source.index('        body=(')
    end=source.index('        release=request',start)
    body="        body=('Clean #52 r21 maintenance candidate. Storage extension: on request (System > Firmware updates > Storage, type EXPAND STORAGE) the stock SLAVE system bank and the unused 45 MB area after it are erased and added to the system, which grows from about 30 MB to about 106 MB. This removes the stock Huawei backup system; the label Wi-Fi key, RF calibration, boot flag and stock configuration areas are not touched. Without the request nothing changes. Firmware older than r21 cannot start on an expanded router and is refused by the update page. Includes all r20 changes. Installation: README.md / docs/MANUAL-INSTALL-52.md. Source commit: '+head)\n"
    source=source[:start]+body+source[end:]
    namespace={'__name__':'hg633_software_publish','__file__':str(path)}
    exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ['repo','assets','manifest']:parser.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args();publish(args.repo,args.assets,args.manifest)
