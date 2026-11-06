"""Publish immutable r3 assets with the original clean-release safety guards."""
from pathlib import Path
import argparse
def publish(repo,assets,manifest):
    path=repo/'tools/publish-clean-release.py';source=path.read_text()
    source=source.replace("assert tag=='clean-52-candidate-20261104'","assert tag=='clean-52-candidate-20261106-r3'")
    source=source.replace('Temiz #52 IPv6 yayın adayı. Kurulum:', 'Temiz #52 r3: SSH boş parola/PTY, root parola bildirimi, IPv4/yerel IPv6 istemci listesi. Kurulum:')
    source=source.replace('Zapret/SQM/DoH/SSH kapalı;', 'Zapret/SQM/DoH kapalı, SSH LAN/kurtarmada açık;')
    source=source.replace('temiz bootstrap ve ikinci kartta ilk DATA kurulumu henüz donanımda denenmedi.', 'önceki temiz bootstrap ve manuel DATA hazırlığı ikinci kartta görüldü; r3 uygulamaları canlı doğrulandı, ancak bu tam r3 DATA arşivi yeniden silinerek kurulmadı.')
    source=source.replace('Boş-DATA betiği hazırlanmış UBI/JFFS2 gerektirir; NAND formatı veya stoktan otomatik DATA hazırlığı yapmaz.', 'UART/TFTP ve elle yedek/DATA/MAIN adımları docs/MANUAL-INSTALL-52.md içindedir; otomatik kurulum betiği içermez.')
    source=source.replace('Çalışan modeme bu yayın için dokunulmadı.', 'Uygulamalar yeni kartta güncellendi; kernel veya MAIN/SLAVE flash yeniden yazılmadı.')
    namespace={'__name__':'hg633_current_release','__file__':str(path)};exec(compile(source,str(path),'exec'),namespace)
    namespace['publish'](repo,assets,manifest)
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['repo','assets','manifest']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();publish(a.repo,a.assets,a.manifest)
