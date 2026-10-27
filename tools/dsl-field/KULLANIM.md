# HG633 DSL saha testi v2 — 27 Ekim 2026

Bu kit **mevcut #49 çekirdek ve bu HG633 portu** içindir. Sürücüler RAM'de hazırlanır; MAIN/NAND yazılmaz. Normal Ethernet WAN, varsayılan rota, DNS ve LAN NAT ayarları değiştirilmez. Test PPP arayüzü `ppp-dsltest` adını kullanır.

## Bu sürümde yeni ne var?

- PPP/IPCP sonrası **DNS, TCP, HTTP ve sertifika doğrulamalı HTTPS** denemeleri.
- Yalnız test arayüzüne bağlı soketler; iki geçici hedef rotası: `1.1.1.1/32` ve `9.9.9.9/32`. Mevcut aynı hedef rotaları varsa dokunulmadan ilgili test atlanır.
- PPP ve alt DSL arayüzünde **gidiş/dönüş paket başlık bilgileri**. Paket gövdesi, PPP kimlik doğrulama paketleri ve video/web içeriği kaydedilmez.
- Deneme öncesi/sonrası DSL istatistikleri, IP/firewall sayaçları ve rota kaydı.
- Eski boş arayüz adıyla silme çağrısının yerine, sahibi olduğumuz `dsl_field` adıyla CFE silme ve ayrı XTM readback kontrolü. Tamamlanmazsa **temizlik eksik / reboot gerekli** açıkça yazılır.

**Doğrulama sınırı:** önceki gerçek hatta VDSL ShowTime, PPP kimlik doğrulama ve IP alma başarılıydı. İnternet erişimi kanıtlanmamıştı. Yeni ağ yardımcısı HTTP/TLS yerel testlerini, gerçek router loopback ve çift yönlü başlık kaydını geçti. **Yeni HTTPS yolu ve düzeltilmiş temizleme gerçek DSL hattında henüz sınanmadı.** Bu saha turunun amacı bunları doğrulamak.

## Yanına al

HG633 ve adaptörü, RJ11 kablo, bu USB, SSH açabilen telefon/laptop ve hattın PPPoE kullanıcı adı/şifresi. VDSL için VLAN ID; ADSL için VPI/VCI/LLC veya VC bilgisi gerekir. PPPoA bu kitte yok.

## 1. Router'a bağlan ve saati kontrol et

LAN/Wi-Fi üzerinden `192.168.50.1`; ayrı LAN3 yönetim portundan `192.168.0.100`. LAN3 için PC adresi `192.168.0.10/24` olabilir. Komutlar router'ın **Linux SSH kabuğunda** çalıştırılır; PowerShell veya `hi #` içinde değil.

Eski SSH algoritmaları gerekiyorsa Windows PowerShell:

```powershell
ssh -tt -o KexAlgorithms=+diffie-hellman-group14-sha1 -o HostKeyAlgorithms=+ssh-rsa -o MACs=+hmac-sha1 root@192.168.0.100
```

`-tt`, gizli parola girişi için gereklidir. Hesabı komut satırına yazma; sihirbazın sormasını bekle.

**HTTPS sertifikaları için saat doğru olmalı.** İnternet olmasa da LuCI → System → System → **Sync with browser** ile telefon/laptop saatinden eşitleyebilirsin. Saat yanlışken TLS hatası, tek başına DSL arızası demek değildir. Test kaydı saat/uptime ve TLS hata bilgisini de içerir.

## 2. USB'yi bağla

```sh
cat /proc/partitions
cat /proc/mounts
```

Bu SanDisk'te `sda1` major/minor **8 1**. Aynı aygıt görünüyorsa ve henüz bağlı değilse:

```sh
[ -b /dev/sda1 ] || mknod /dev/sda1 b 8 1
mkdir -p /mnt/hg633-usb
mount -t vfat -o rw,nosuid,nodev,noexec /dev/sda1 /mnt/hg633-usb
cd /mnt/hg633-usb/HG633-DSL
```

Zaten bağlıysa `/proc/mounts` içindeki gerçek bağlama noktasını kullan. Başka aygıt adı/sayı görürsen tahmin ederek `mknod` yapma. USB biçimlendirilmez. Sonuç yazabilmek için en az 64 MiB boş alan ve yazılabilir mount gerekir.

## 3. Kontrol et ve başlat

DSL hattını tak:

```sh
sh start.sh verify
lua selftest.lua /mnt/hg633-usb/HG633-DSL
lua probe-selftest.lua /mnt/hg633-usb/HG633-DSL
sh start.sh start
sh start.sh status
```

`KIT_HASHES_OK`, öz testlerde `...SELFTEST_OK` ve ardından `TEST_BASLADI` beklenir. **Öz testler gerçek hat başarısı değildir.** `start` eşleşen çekirdek/loader/çipi ve firmware hazır olmasını ayrıca kontrol eder. İlk hazırlık yaklaşık 10–30 saniye sürebilir.

`status`, USB sonuç dizinini ve izleyici PID'lerini gösterir. Gerçek hat için `NoSignal` → `Hankshake`/`Training` → **ShowTime** beklenir. Senkron için birkaç dakika bekle. İzleme arka planda en fazla iki saat sürer; sonunda yine `stop` çalıştır.

## 4. DSL LED ve kablo testi

```sh
sh start.sh led-test
```

DSL LED sırasıyla off/on/blink sınanır; sorulara `e` evet, `h` hayır, `b` bakamıyorum yaz. Diğer ışıklara göre değil, **DSL etiketli** ışığa bak.

| Hat durumu | Beklenen DSL ışığı |
| --- | --- |
| Disabled, sürücü yok veya geçersiz durum | Sönük |
| NoSignal / Handshake / Training | Yaklaşık saniyelik yanıp sönme |
| ShowTime | Sabit yanık |
| ShowTime var, PPP hesabı hatalı veya internet yok | Yine sabit; fiziksel DSL senkronunu gösterir |

Mümkünse **PPPoE testinden önce** kabloyu çıkarıp tak; her adımı işaretle:

```sh
sh start.sh mark cable-out
# DSL kablosunu çıkar; status ve fiziksel DSL LED'i kontrol et.
sh start.sh status
sh start.sh mark cable-in
# DSL kablosunu tak; tekrar ShowTime bekle.
sh start.sh status
```

GPIO geri okuması fiziksel ışığı gördüğümüz anlamına gelmez; gözlem soruları bu yüzden var. Kit normal LED daemon'unu test boyunca duraklatır, sonunda geri açar. **Internet LED'i bu izole PPP denemesinin başarı göstergesi değildir.**

## 5. PPPoE ve internet testini çalıştır

```sh
sh start.sh pppoe
```

Sırayla kullanıcı adı, gizli şifre, `vdsl`/`adsl`, ardından VDSL VLAN ID (örnek `35`, etiketsiz `0`) veya ADSL VPI/VCI/LLC-VC sorulur. Şifre USB'ye yazılmaz; özel RAM dosyasında geçici kullanılır. ShowTime en fazla 5 dakika beklenir; daha kısa sınır için `sh start.sh pppoe 120` kullanılabilir.

Senkron yoksa PPP başlatılmaz. PPP/IPCP açılırsa ağ testleri **otomatik** gelir; ayrı bir hesap girişi veya komut gerekmez. Süreli DNS/TCP/HTTP/HTTPS denemelerinin bitmesini bekle. Normal WAN rotası kullanılmadan `ppp-dsltest` ve sahipliği doğrulanan iki hedef rotası kullanılır.

| Sonuç | Anlamı |
| --- | --- |
| `HTTPS_VERIFIED_OVER_DSL` | DSL test yolunda sertifikası doğrulanmış HTTPS yanıtı alındı |
| `HTTP_REACHABLE_HTTPS_NOT_PROVEN` | HTTP yanıtı var; TLS/sertifika/saat kaydına bakılmalı |
| `DNS_RESPONSE_NO_HTTP_PROOF` | DNS cevabı var; web erişimi henüz kanıtlanmadı |
| `TCP_CONNECTED_NO_HTTP_PROOF` | TCP bağlantısı kuruldu; HTTP yanıtı doğrulanmadı |
| `NO_SUCCESSFUL_PUBLIC_APPLICATION_PROBE` | Paket yönleri, sayaçlar ve hata dosyaları incelenmeli |
| `PPP_IPCP_YOK` | Hesap/PPPoE/veri yolu sonucu ayrı kayıtlarda; PADO zaman aşımı şifre reddi demek değildir |

Bu kit LAN/Wi-Fi istemcilerine DSL internetini dağıtmaz. Telefondaki normal Speedtest bu deneyin DSL yolunu ölçmez. **Her boot'ta bir veri yolu kurma denemesi** sınırı sürüyor; yeni denemeden önce stop ve reboot gerekir.

## 6. Durdur ve USB'yi güvenle çıkar

```sh
sh start.sh stop
cd /
sync
umount /mnt/hg633-usb
```

`KAYIT_TAMAMLANDI` ve başarılı `umount` sonrası USB çıkarılabilir. `TEMIZLIK_EKSIK` / `reboot_required` varsa, önce bu adımlarla kaydı tamamla ve USB'yi ayır; ardından `reboot -f` kullan. Root nas0 bilinçli olarak down bırakılabilir; `ipcdrv` modülünü elle kaldırma. Modüllerin tam RAM temizliği reboot ile yapılır.

## Döndüğünde bakacağımız dosyalar

USB kökünde `HG633-DSL-RESULTS/<zaman-uptime>/`:

- **`internet-tests.json`**, **`cleanup-result.json`**;
- `probe-tcp.txt`, `probe-http.txt`, `probe-https.txt`, `probe-dns.txt`, `probe-dns_tcp.txt`;
- `capture-ppp-metadata.txt`, `capture-lower-metadata.txt`;
- `network-before.txt`, `network-after.txt`, `dsl-before-probes.json`, `dsl-after-probes.json`;
- `ppp-sanitized.log`, `events.jsonl`, `samples/` ve LED gözlem kayıtları.

Bir adım erken durursa her dosyanın oluşması beklenmez; mevcut kayıtları silme. Eski test sonuçları ayrı dizinlerde korunur. Kaynak/özel binary kit yedeği ve ham saha kayıtları GitHub'a yüklenmez.


## v3: PPP baslangic izleme duzeltmesi (2026-10-27)
Saha kaydi, ilk PID/cmdline kontrolu henuz exec tamamlanmadan basarisizsa eski testin 90 saniyeyi beklemeden bitebildigini gosterdi; kesin saha nedenini eski bos logla belirleyemiyoruz. Yeni kit 5 saniye baslangic toleransi, sahipli launcher/pppd takibi ve ppp-process.json ekler. Bu dosyadaki PROCESS_NOT_OBSERVED / PROCESS_EXITED / TIMEOUT sonuclari kullanici adi/sifre reddi degildir. AUTH_REJECTED ancak PPP gunlugunde acik PAP/CHAP reddi varsa raporlanir. Gecersiz/kismi lease, IPCP basarisi sayilmaz.

Bir bootta tek DSL veri-yolu denemesi siniri suruyor. Tekrar denemeden once stop, sync, reboot -f; ardindan USB baglaninca start ve pppoe. HG633-DSL-RESULTS klasorunu silme. Kayit temizligi bir onceki gercek hat denemesinde gecti; DSL uzerinden genel internet ve root reuse henuz dogrulanmis degil.


## v4: DSL disindaki LEDlerin donmasini onleme (2026-10-27)
Eski kit DSL testi baslarken tum normal LED yoneticisini durduruyordu. Internet eski durumda kalabiliyor, WLAN guncellenmiyordu. v4 yalniz DSL GPIO89'u canli led-watch surecine devreder; Power/Internet/WLAN/LAN/USB normal yonetici tarafindan guncellenir. Internet isigi WAN IP/lease/default route/fiziksel link durumunu gosterir; her sitenin Internet uzerinden erisilebilir oldugunu kanitlamaz. WLAN en az bir etkin ve UP radyo varsa yanar, bagli istemci gerektirmez.

Kitin start komutu hash kontrolunden sonra yalniz iki incelenmis LED kaynak dosyasini gerektiginde cihaza kurar ve sadece LED servisini yeniler. Eski kaynaklar /tmp/hg633-leds/*.before-v4 altinda RAM yedeginde kalir. WAN/Wi-Fi/DSL ayarlarini degistirmez ve yeniden baslatmaz. Bu kaynak guncellemesi NAND bolumlerini silmez veya firmware flash islemi yapmaz; dosya sistemine normal LED dosyalarini yazar. Ayni kaynak varsa yeniden yazmaz. Yeni kiti mevcut test durduktan sonra kopyala; HG633-DSL-RESULTS klasorunu koru.

24 ARM Lua regresyon kontrolu ve onceki 18 PPP izleme testi donanima dokunmadan gecti. Internet/WLAN isiklarinin fiziksel v4 kontrolu ve DSL uzerinden IP Internet henuz dogrulanmadi. Manuel led-test zorunlu degildir. Normal komutlar: verify, start, pppoe, stop, sync. Bir bootta bir DSL veri-yolu denemesi korumasi devam eder.
