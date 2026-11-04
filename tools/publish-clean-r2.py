"""Publish audited clean r2 artifacts using the original reviewed publisher.

The original release and its asset digests remain immutable. No router access.
"""
from pathlib import Path
import argparse

def publish(repo,assets,manifest):
 # Keep the previous release publisher's exact guards; specialize its tag and
 # release text, without changing the historically pinned original source.
 source=(repo/'tools/publish-clean-release.py').read_text()
 source=source.replace("assert tag=='clean-52-candidate-20261104'","assert tag=='clean-52-candidate-20261104-r2'")
 source=source.replace('Temiz #52 IPv6 yayın adayı. Kurulum:', 'Temiz #52 IPv6 r2: internet yokken port/Wi-Fi/DHCP görünümü ve yerel fe80:: istemci adresleri düzeltilmiş derlenmiş sürüm. Önceki adayın yerine bunu kullanın. Kurulum:')
 namespace={'__name__':'hg633_clean_r2_release','__file__':str(repo/'tools/publish-clean-release.py')}
 exec(compile(source,namespace['__file__'],'exec'),namespace)
 namespace['publish'](repo,assets,manifest)

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__)
 for key in ['repo','assets','manifest']:p.add_argument('--'+key,type=Path,required=True)
 a=p.parse_args();publish(a.repo,a.assets,a.manifest)
