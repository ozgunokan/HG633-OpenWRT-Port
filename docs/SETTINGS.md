# Save, Save & Apply ve bekleyen değişiklikler

Normal ayar sayfalarında iki düğme bulunur:

- **Save:** değerleri doğrular, RAM'deki özel taslağa kaydeder. Canlı bağlantı/servis değişmez.
- **Save & Apply:** sayfadaki değerleri kaydeder ve **tüm sayfalarda bekleyen değişiklikleri** sırayla uygular.

Bekleyen ayar varsa sağ üstte **Unsaved changes (N)** görünür. N bekleyen bölüm sayısıdır. Tıklayınca hangi bölümlerin ve alanların değişeceği açılır. Bu pencerede **Save & Apply** ve **Discard changes** bulunur. Özet parola veya alan değerlerini içermez. Başka sayfaya gidip geri dönmek taslağı kaybettirmez; reboot bekleyen RAM taslaklarını temizler.

Kapsam: System identity, saat/NTP, tema, SQM, Zapret, DoH, firewall kuralları, hızlandırma, SSH erişimi, WAN, Wi-Fi, LAN/DHCP. Parola değiştirme/SSH public key kaydetme tek seferlik açık işlemler olarak kalır. Firmware kurma, yedek geri yükleme ve fabrika sıfırlama ayrı inceleme/kurulum akışlarıdır.

## Uygulama ve geri alma

Servis ayarları önce, bağlantıyı değiştirebilen WAN/Wi-Fi/LAN en son uygulanır. Ağ değişikliğinde pencereyi açık tutun; bağlantı koptuysa yeniden bağlanın. Tarayıcı aynı, sahip olunan işlem kimliği için router'dan kimlik doğrulanmış yanıt aldığında korumalı işlemi otomatik tamamlar. Ek **Keep these settings** düğmesine basılmaz. DFS kanalında radar dinleme süresi ayrıca beklenir.

Hata veya tekrar bağlantı kurulamaması halinde mevcut ağ worker'larının geri alma süreleri korunur. Sonraki bir bölüm hata verirse önce tamamlanan bölümler uygulanmış kalır; kalan taslaklar silinmez ve hata pencerede gösterilir. Pencere kapatılır/koparsa worker geri almasını bekleyip yeniden bağlandıktan sonra tekrar uygulayın. Eş zamanlı iki uygulama engellenir; bırakılmış kilit, aktif ağ worker'ı kalmadıktan ve bekleme süresi geçtikten sonra yeniden alınabilir.

## Doğrulama

- 12 bölümde HTTP Save-only ve Discard; canlı yapılandırmalar/PPP değişmedi.
- Gerçek ayrı headless Chrome'da form Save, sayfalar arası sayaç, pencere ve sayfa Save & Apply, tema Save/Discard.
- 390 px mobil değişiklik penceresinde taşma yok, tarayıcı JS istisnası yok.
- Trafiği etkilemeyen kapalı firewall kuralı ile iki gerçek korumalı uygulama ve otomatik onay; orijinal firewall/sistem ayarları geri kondu.
- Lua fixture'ları: 0600 dosya modu, kimlik/işlem sürümü, boyut, eş zamanlı kayıt ve iptal korumaları.
- Cihazdaki 27 kaynak dosya ana derleme ile birebir eşleşti; Windows/Ubuntu üretim manifestleri eşleşti.

WAN/LAN/Wi-Fi fiziksel bağlantı koparma veya tam reboot testi bu değişiklikte yapılmadı. Sonuç özeti `tests/reports/pending-settings-20261026.json` içindedir. `tests/pending-queue.lua`, nixio/LuCI bulunan ortamda yalnız ayrı geçici fixture dizini kullanır; gerçek ayarları uygulamaz.


## Görünüm düzeltmesi — 2026-10-27
Save/Save & Apply ve yanlarındaki Reset/Cancel, sağda aynı düğme grubu içinde 8 px aralıkla tutulur. Wi-Fi uygulama metnindeki bozuk karakterler kaldırıldı; dış JavaScript durum metinleri ASCII kullanır. Derleme/kaynak kontrolü artık dış JS/CSS kodlama bozulmalarını da reddeder. 72 görünüm / 78 düğme grubu, üç genişlik ve açık/koyu tema kontrolü geçti; uygulama metni testte sahte transport ile gösterildi, gerçek ayarlara POST gönderilmedi. Test: tests/reports/action-layout-20261027.json.


2026-11-03: WAN bridge drafts include protocol, output tagging and output VID in the existing pending summary. Final signed-package HTTP tests verified Save-only, apply/commit and routed rollback while preserving an unrelated SNR draft. No extra user confirmation step was added. See [bridge checks](DSL-BRIDGE.md).
