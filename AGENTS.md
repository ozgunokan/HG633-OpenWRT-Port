# Ajanlar için kurallar

Genel bakım akışı: [CONTRIBUTING.md](CONTRIBUTING.md).

## Paket ve eklenti değişiklikleri (zorunlu)

Bir paket veya eklenti eklendiğinde, kaldırıldığında ya da dosya kümesi değiştiğinde önce depodaki `docs/PACKAGE-CHECKLIST.md` dosyasını okuyun ve oradaki yerlerin hepsini aynı değişiklikte güncelleyin: `hg633addons.lua` (defs + settings), `software-fetch.c` names[] (binary yeniden derlenip hash'i sabitlenir), `build-addon-packages.py`, `publish-addons-feed.py`, belgeler ve cihaz testleri (kurulum, açılış, kaldırma, fabrika ayarı, yedek/geri yükleme). `tools/check-source.py`, `tools/check-addons.py` ile bu listelerin uyumunu denetler; hata varsa düzeltin, denetimi gevşetmeyin. Derlemeden önce yeni dosyaları commit edin.
