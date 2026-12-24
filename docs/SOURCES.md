# Kaynak kökeni ve dış girdiler

- `main/payload`: HG633 portu için bakımı yapılan uygulama kaynakları; mevcut LuCI/OpenWrt bildirimleri korunur.
- `kernel/overlay`: çalışan #52 çekirdek ağacının Huawei 2.6.30 tabanından farkı. Her dosyanın taban ve son SHA256 değeri `kernel/overlay-manifest.json` içindedir. `kernel/COPYING` vendor kernel kaynağındaki GPL metnidir.
- Huawei 2.6.30 taban ağacı: HG633-Packages `sources-opkg-20261031` sürümündeki `linux-baseline`; adres ve hash `main/base-release.json` içinde.
- `kernel/modules`: ayrı derlenen modüllerin kaynak listesi ve yamaları; `modules.json` her dosyanın Huawei ağacından mı bu depodan mı geldiğini yazar.
- `kernel/closed-objects`: kaynağı olmayan iki küçük Huawei nesnesinin yayınlanmış uImage'dan çıkarılma tarifi. Nesnelerin kendisi depoda yoktur.
- `main/base-release.json`: derlemenin başladığı yayınlanmış sürümün adresleri ve hash'leri.
- `components/fq-codel`: Backfire FQ-CoDel/CoDel kaynakları, ABI/quantum düzeltmeleri ve referans yamalar. Başlıklardaki upstream telif/lisanslar korunur.
- `components/zapret-backfire`: sağlanan kaynak paketindeki zapret `ef637c48` kaynakları, kütüphaneler, Linux 2.6.30 uyumluluk yaması ve statik derleme betikleri. Bunun eski `files/` dizini üretim LuCI'sinin yerine kullanılmaz; güncel entegrasyon `main/payload` içindedir.
- `components/doh-stage`: motor/entropy derleme betikleri ve DNS kontrol kaynağı; upstream commit/kaynak manifesti beraberindedir.
- `components/storage-integration`, `firmware`: özel DATA/bootstrap ve sınırlandırılmış MAIN yazma kaynakları. İlk kurulum için otomatik onay anlamına gelmez.

Vendor `.ko` dosyaları, kişisel cihaz firmware/root seed arşivleri ve karta ait RF profili bu depoya alınmadı. Native çıktı listesi `main/required-local-files.json`, vendor modül hashleri `main/vendor-module-sha256.json` içindedir. #52 çekirdeği Huawei paketinden bayt bayt yeniden üretilebilir; kapalı sürücüler ve yerel programların bir bölümü taban sürümden hazır gelir. Sınırlar: [Derleme](BUILD.md).

Temiz #52 yayın araçları `tools/build-clean-bootstrap.py`, `tools/build-clean-root.py`, `tools/clean-firstboot.sh` ve `tools/package-clean-release.py` altındadır. Mevcut yerel girdilerden türetilen temiz çıktılar, ayrı hash/kontrol manifestiyle Release varlıkları olarak sunulur; özel taban root/firmware girdileri yayımlanmaz. Bu araçlar eksik vendor/native girdileri yerine geçmez.

Bu deponun tamamı için yeni bir ortak lisans seçilmedi. Mevcut dosya başlıkları ve bileşen lisansları geçerlidir; kaynak kökeni belirsiz dosya/binary eklemeden önce kökenini kaydedin.
