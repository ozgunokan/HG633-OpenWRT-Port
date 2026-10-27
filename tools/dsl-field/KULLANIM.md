# HG633 DSL saha testi v8 — 27 Ekim 2026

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
sh start.sh start
sh start.sh status
```

`KIT_HASHES_OK`, öz testin sonunda `ALL_OFFLINE_SELFTESTS_OK` (tek komut tüm çevrimdışı testleri, orkestrasyon/temizlik ve `payload/bounded` başlatıcı testleri dahil, çalıştırır; yaklaşık 30 sn, yalnız `sleep`/`echo`/`sh`/`test` süreçleri başlatır) ve ardından `TEST_BASLADI` beklenir. **Öz testler gerçek hat başarısı değildir.** `start` eşleşen çekirdek/loader/çipi ve firmware hazır olmasını ayrıca kontrol eder. İlk hazırlık yaklaşık 10–30 saniye sürebilir.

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

GPIO geri okuması fiziksel ışığı gördüğümüz anlamına gelmez; gözlem soruları bu yüzden var. v4'ten beri kit normal LED daemon'unu duraklatmaz; yalnız DSL GPIO89 test izleyicisine devredilir. **Internet LED'i bu izole PPP denemesinin başarı göstergesi değildir.**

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
| `TLS_CERTIFICATE_RECEIVED_IDENTITY_NOT_VERIFIED` | (v6) Sunucu bir sertifika sundu ama kimliği doğrulanmadı. **Doğrulanmış HTTPS veya genel internet başarısı sayılmaz.** Ayrıntı `internet-tests.json` → `https_failure` |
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

- **`internet-tests.json`** (`capture`, `https_failure` alanları dahil), **`cleanup-result.json`**;
- `led-diagnostics-before-led-install.txt`, `led-diagnostics-after-led-install.txt`, `led-diagnostics-at-stop.txt`, `led-install.log` (**özel kayıt**: WAN durumu/adresleri içerebilir, GitHub'a yükleme);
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


## v5: Zaman asimi, saat ve LED izleme duzeltmeleri (2026-10-27)
- **exec.sh zaman asimi (v6'da yeniden yazildi, asagiya bak).** Eski surum yalniz ara `/bin/sh -c` surecini olduruyordu; takilan `tricmd` / `hc` torun sureci cikis borusunu acik tuttugu icin arac sinir dolsa bile beklemeye devam ediyordu (2 sn sinir 8 sn+ surdu; takilan komutta suresiz). Bu, kayitlarin yarim kalmasinin muhtemel nedenlerinden biriydi. v5 yalniz canli alt agaci durduruyordu; ana surec erken cikip arka planda boruyu tutan torun birakirsa yine bekliyordu. v6 bunu duzeltir.
- **Router saati kontrolu.** Uzakta internetsiz acilan router'da saat genelde yanlistir ve HTTPS hic dogrulanamaz. `pppoe` baslamadan saat 2026-10-01 oncesindeyse uyarir ve onay ister. Duzeltmek icin LuCI > System > System > Sync with browser veya `date -u -s "YYYY-MM-DD hh:mm:ss"` (gercek UTC).
- ~~`TLS_REACHED_CLOCK_WRONG_HTTPS_NOT_VERIFIED`~~ **v6'da kaldirildi.** v5 tarih bitini dogrudan saat hatasi ve Internet kaniti sayiyordu; bu fazla kesindi (gercekten suresi dolmus sertifika, yanlis sunucu veya ek guven hatasi da ayni sonuca gidiyordu).
- **DSL LED izleyici** tek bir GPIO hatasinda tamamen durmuyor; hata `LED_WATCH_ERROR` olarak kaydedilir ve tekrar denenir (30 ardisik hatada durur). Eskiden tek hata LINE_SAMPLE kayitlarini testin geri kalaninda kesiyordu.
- **led-test**: override 600 sn surer (eskiden 60 sn). Cevaba kadar surecegi garanti edilmez; v6 cevap anindaki gecerliligi kaydeder. Her cevap `LED_SELFTEST_STEP` ile canli hat durumuyla birlikte kaydedilir.
- **Paket kaydi**: problar baslamadan iki yakalama surecinin hazir olmasi en fazla 3 sn beklenir (v5 sonucu raporlamiyordu; v6 raporlar). DNS-over-TCP baglantisi da TCP kaniti sayilir.

Masaustu dogrulama: tum oz testler; `dsl-netprobe` ARM emulatorunde sahte bir `ppp-dsltest` arayuzu ve 1.1.1.1 / 9.9.9.9 gibi davranan sahte ISP'ye karsi (TCP, HTTP, TLS 1.2/1.3 HTTPS, DNS, paket kaydi, cevapsiz hat, yanlis saat) ve `probes.lua` gercek route/ifconfig/ping/exec.sh ile calistirildi. **Gercek DSL hattinda henuz sinanmadi.**


## v6: Inceleme duzeltmeleri (2026-10-27)
v5 incelemesindeki 1-4. maddeler ve kucuk notlar. Korunanlar aynen: bir bootta tek veri-yolu denemesi, varsayilan WAN rotasina dokunmama, sahipligi degismis arayuz/rotayi silmeme, sertifika dogrulamasini kapatmama.

**1. (v7'de DEGISTIRILDI — asagidaki v7 bolumune bak.)** v6 yontemi: her sinirli komut kendine ait bos bir calisma dizininde (`/tmp/hg633-dsl-exec/r...`) baslar. Torunlar bu dizini miras alir, init'e yeniden ebeveynlenseler de tek `ls /proc/*/cwd` ile bulunur; ayni PID'i alan ilgisiz bir surec bu dizinde olmadigindan asla sinyal almaz ve sahiplik her sinyalden hemen once yeniden kontrol edilir. Ana surec ayrica "ebeveyni bu exec.sh" kontrolu ile izlenir. killall/pkill yok.
- `FIELD_COMMAND_TIMEOUT stage=main`: ana komut siniri asti; sahip olunan tum surecler durduruldu.
- `FIELD_COMMAND_TIMEOUT stage=output_held`: ana komut cikti ama arka planda cikti borusunu tutan torun vardi (inceleme ornegi `sleep 6 & exit 0`); yalniz boruyu tutanlar durduruldu, cikis kodu 124.
- `FIELD_COMMAND_BACKGROUND_LEFT pids=...`: boruyu tutmayan arka plan surecleri (daemon) oldurulmez, yalniz raporlanir.
- Ic ice cagri (prepare.sh icindeki exec.sh) dis dizinin altinda olusur; dis zaman asimi ic komutlari da kapsar.
- Sinir: kendi dizinini degistiren bir torun (orn. `cd /` yapan daemon) taninmaz ve sinyal almaz.
- **Dikkat:** sinir artik gercekten uygulandigi icin `prepare.sh` adimina 90 sn verildi (icindeki firmware yuklemesi tek basina 35 sn'ye kadar surebilir; v5'te 35 sn dis sinir bu adimi yarida kesebilirdi). `stop` icindeki LED servis baslatmasi sinirli calistiricinin disina alindi.
- Test: `exec-selftest.sh` (21 kontrol; `selftest.lua` icinden de calisir).

**2. TLS tarih hatasi saat kaniti sayilmaz.** `internet-tests.json` → `https_failure`: ham `verify_flags`, `tls_code`, `probe_clock_epoch`, `certificate_rejected`, `certificate_date_check_failed`, `other_verify_flags`, `router_clock_before_release_floor`, `router_clock_suspected`. `router_clock_suspected` yalniz tek hata tarih bitleriyse **ve** probe saati kit tarihinden (2026-10-01) onceyse dogrudur; bu bile kesin neden kaniti degildir. Saatin bu tarihten sonra olmasi dogru saat kaniti degildir. Sertifika sunuldu ama kimlik dogrulanmadiysa sonuc `TLS_CERTIFICATE_RECEIVED_IDENTITY_NOT_VERIFIED`; bu dogrulanmis HTTPS veya genel Internet basarisi sayilmaz ve HTTP yanitinin altinda siralanir. `verify_flags` 0 veya 4294967295 ise sertifika kontrolu olmamis sayilir. Testler: gecerli saat + expired / future / untrusted / expired+untrusted / future+CN; eski saat + yalniz tarih / tarih+untrusted.

**3. Paket kaydi hazirligi raporlanir.** `internet-tests.json` → `capture.ppp` ve `capture.lower`: `status` (`ready` / `failed` / `timeout`), `wait_ms`, `running_until_probes_ended`, `metadata_packets`, `packet_limit_reached`; ayrica `capture.complete` ve eksikse `capture.note`. Problar devam eder, ancak kayit eksikse ekranda `PAKET KAYDI EKSIK` yazar ve paket yoklugundan veri yolu sonucu cikarilmamalidir. `failed` yalniz acik hata mesajinda veya surec bittiginde verilir (fork-exec arasindaki an "olu" sayilmaz; bu yaris laboratuvarda yakalandi ve teste eklendi). Testler: ikisi hazir, biri hazir/biri sessiz, ikisi zaman asimi, biri olu, gec baglanan, 256 paket siniri.

**4. LED on-kaydi (salt okunur).** `start`, LED kaynak kurulumu/yeniden baslatmasindan **once** `led-diagnostics-before-led-install.txt` yazar; kurulumdan 3 sn sonra ve `stop` sirasinda tekrarlar. Icerik: normal LED servisinin PID + tam cmdline + canli mi, heartbeat ve yasi, state dosyasi, LED log kuyrugu, wl0/wl1 flags/operstate ve konfigurasyondaki enabled, WAN karar girdileri (wan.state, lease, varsayilan rotalar), GPIO79/88/89 mode/level okumasi. GPIO yazmaz, servise sinyal gondermez, GPIO eslemesini degistirmez. **Ozel saha kaydidir** (yerel IP icerebilir); GitHub'a yuklenmez. LED kurulum ciktisi `led-install.log` dosyasina gider.

**Acik takip maddesi — test oncesi LED fotografi:** DSL testi baslamadan cekilen fotograftaki "Internet yaniyor / WLAN sonuk" durumu **cozulmus sayilmaz**. v6'nin LED servis kaynaklari v4 ile aynidir; DSL watcher duzeltmesi bu durumu aciklamaz. Yeni on-kayit yalniz tani verisi toplar.

**Kucuk duzeltmeler.** led-test cevap anindaki override gecerliligini (`override_active_at_answer`) kaydeder ve suresi dolmussa uyarir; `selftest.lua` artik `probe-selftest.lua`'yi da calistirir; oz testteki kabuk yollari tirnaklidir (bosluklu USB klasorunde denendi).

**Dogrulama siniri (v6).** v6 ciktilari bu pakette yok; guncel ciktilar `TEST-SONUCLARI-v7.txt` icindedir: tum cevrimdisi oz testler (Lua 5.1, masaustu stub'lari ile; uretim ARM Lua'da degil), exec.sh regresyonu busybox 1.36 araclari ve dash ile, masaustu laboratuvari (`dev/run-lab.sh`; gercek `probes.lua`, gercek exec.sh/route/ping ve qemu-arm altinda kitteki `dsl-netprobe`). **Gercek DSL hatti, gercek router busybox surumu, fiziksel LED ve DSL uzerinden IP Internet erisimi dogrulanmadi.** `dev/` klasoru yalniz masaustu icindir, router'da calistirilmaz.


## v7: Sinirli calistirici ve laboratuvar izolasyonu (2026-10-27)
v6 incelemesindeki iki yuksek oncelikli madde. TLS, paket kaydi ve LED on-tanilamasi degismedi. Korunanlar aynen: bir bootta tek veri-yolu denemesi, varsayilan WAN rotasina dokunmama, sahipligi degismis arayuz/rotayi silmeme, sertifika dogrulamasini kapatmama.

**1. Yeni sinirli calistirici: `payload/bounded` (kaynak `bounded.c`).** v6'nin cwd tabanli sahipligi kaldirildi; cwd bir sahiplik mekanizmasi degildi ve chdir yapan alt surec kacabiliyordu.
- Komut **cagiranin calisma dizininde ve ortam degiskenleriyle** calisir (v4 sozlesmesi geri geldi; goreli dosyalar calisir).
- Komut kendi oturumunda (`setsid`) baslar; surec grubu = komutun PID'i. Tum grup sinirlidir: cwd degistiren, yeniden ebeveynlenen, arka plana atilan torunlar dahil.
- Komutun stdout/stderr'i **cagiranin borusuna degil ozel bir dosyaya** gider; stdin `/dev/null`, diger tum tanimlayicilar kapatilir. Hicbir alt surec cagiranin borusunu acik tutamaz; cagiran en gec sinirda EOF alir.
- Ana surec `waitid(WNOWAIT)` ile izlenir ve sonuna kadar zombi tutulur; bu yuzden grup kimligi (PGID) baska bir surece verilemez. PID taramasiyla sinyal yok, killall yok.
- Raporlar: `FIELD_COMMAND_TIMEOUT stage=main` (ana komut sinira takildi, tum grup durduruldu), `FIELD_COMMAND_BACKGROUND_STOPPED main_exit=N` (ana komut bitti ama gruptaki arka plan surecleri sinira kadar surdu ve durduruldu; ana cikis kodu korunur), `FIELD_COMMAND_NESTED_GROUP_STOPPED pgid=N` (ic ice cagri dis zaman asimiyla durduruldu), `FIELD_COMMAND_INTERRUPTED` (baslatici INT/TERM/HUP aldi; grup durduruldu).
- Ic ice cagri (`prepare.sh` icindeki `exec.sh`): ic baslaticilar kendi gruplarini dis baslaticinin kayit dosyasina yazar; dis zaman asimi once kendi grubunu dondurur, sonra kayitli ic gruplari, sonra kendi grubunu oldurur. Ic cagri yalniz kendi grubunu sinirlar.
- **Sinir / sozlesme:** kendi oturumunu acan programlar (gercek daemon'lar, `setsid`) gruptan cikar; beklenmez ve sinyal almaz. Uzun omurlu servisler bu calistiriciyla baslatilmamalidir (`stop` icindeki LED servis baslatmasi v6'dan beri disarida). Oturum acmayan arka plan surecleri artik sinirda durdurulur; `prepare.sh` kaydinda `FIELD_COMMAND_BACKGROUND_STOPPED` gorulurse vendor yardimcisinin arka planda kaldigi anlasilir.
- USB `noexec` oldugu icin `exec.sh` ikiliyi `/tmp/hg633-dsl-exec/bounded` (700, root) altina kopyalar; ayni ise yeniden yazmaz, farkliysa gecici adla kopyalayip atomik `mv` ile degistirir.
- Derleme (libc yok, ARMv7-A, 2.6.30 EABI sistem cagrilari; iki derleme ayni hash'i verdi):
  `arm-linux-gnueabi-gcc 13 -O2 -nostdlib -static -ffreestanding -fno-builtin -fno-stack-protector -fno-pie -no-pie -Wall -Wno-misleading-indentation -Wl,--build-id=none -march=armv7-a -marm -Wl,-e,_start -o payload/bounded bounded.c && arm-linux-gnueabi-strip payload/bounded`
  v7 `payload/bounded` SHA-256 (v8'de degisti, asagiya bak): `f2fee31180d249fe14fe45953e872922629bf28833c0367c6bad75ffabf7024c`. Ayni kaynak masaustu testleri icin x86_64'e de derlenebilir.
- Test: `exec-selftest.sh` 28 kontrol (v6'nin 21'ine ek olarak: cwd degistiren arka plan, cwd degistiren ana surec + cocuk, cagiran dizini, goreli dosya, ortam, ic ice normal bitis, eksik komut, buyuk cikti, kendi oturumundaki daemon'un korunmasi). Inceleme yeniden uretimleri `'(cd /; sleep 6) & exit 0'` ve `'cd /; sleep 6 & wait'` 2 sn'de bitiyor.

**2. Masaustu laboratuvari izole.** `dev/run-lab.sh` artik tum isini yeni ag + mount + PID namespace'lerinde yapar: ana makinenin arayuzleri, rotalari, varsayilan WAN'i, `/run/netns` ve `/tmp/hg633-dsl-*` dizinleri gorunmez ve degismez. `/tmp` ve `/sys` laboratuvar icinde ozeldir, kit salt okunur baglanir, ISP tarafi `ip netns` yerine laboratuvar surecine ait bir namespace'tir. Kurulum hatasinda hemen durur; mevcut isimli arayuz varsa ona dokunmadan durur. Dis kisim calismadan once ve sonra ana makinenin arayuz/rota/runtime dizin durumunu karsilastirir (`LAB_HOST_UNCHANGED`). `--collision-test` onceden var olan `ppp-dsltest` ile kurulumun reddettigini ve onu korudugunu dogrular.

**Laboratuvarin yakaladigi iki ek duzeltme.** (a) Paket kaydi gunlugu arka planda kesildigi icin onceki calistirmadan kalan `CAPTURE_STARTED` satiri yeni surec baslamadan "hazir" okunabiliyordu; gunluk ve PID dosyasi artik baslatmadan once eszamanli bosaltiliyor. (b) Ic ice zaman asiminda icteki `exec.sh`'nin gecici dosyalari kaliyordu; artik dis cagri temizliyor.

**Dogrulama siniri (v7).** v7 ciktilari bu pakette yok; guncel ciktilar `TEST-SONUCLARI-v8.txt` icinde. Gonderilen ARM `bounded` ikilisi qemu-arm altinda busybox 1.36 araclari ve dash ile test edildi; **router'daki BusyBox 1.15.3, uretim ARM Lua ve 2.6.30 cekirdekte calistirilmadi.** Ilk is router'da `lua selftest.lua <kit>` calistirip `EXEC_SELFTEST_OK` ve `ALL_OFFLINE_SELFTESTS_OK` gorulmeli. Gercek DSL IP Internet erisimi ve fotograftaki fiziksel Internet/WLAN LED davranisi hala saha kaydi gerektirir; ham saha kayitlari GitHub'a konmaz.


## v8: ARM32 sinyal tamponu duzeltmesi (2026-10-27)
v7 incelemesinin tek kritik bulgusu dogruydu: `bounded.c` sinyal kumelerini `unsigned long` ile ayiriyordu. Bu ARM32'de 4 bayttir, ama ham `rt_sigprocmask` / `rt_sigpending` cagrilarina 8 bayt bildiriliyordu; `rt_sigpending` degiskenin yanindaki 4 bayti eziyordu. x86_64'te `unsigned long` 8 bayt oldugu icin masaustu testleri bunu gostermedi.
- Inceleme yamasi (`v7-arm-abi-fix.patch`) aynen uygulandi: sigset `unsigned int[2]` (8 bayt), bit kontrolu `pending[0] & block[0]`, siginfo tamponu 128 bayt.
- Ek koruma: boyutlar `KSIGSET_BYTES=8` ve `SIGINFO_BYTES=128` sabitlerinden gelir; sigset 8 bayt degilse derleme `_Static_assert` ile durur.
- Ek test: `bounded --abi-probe` gonderilen ikilinin icinde, tamponlarin iki yanina koruma degerleri koyup `rt_sigprocmask`, `rt_sigpending`, `waitid(WNOWAIT)` ve `wait4` cagrilarini gercekten yapar. `exec-selftest.sh` bunu calistirir; boylece router'da `lua selftest.lua` ayni kontrolu **gercek 2.6.30 cekirdekte** yapar. v7 tarzi 4 baytlik bir derlemede probe `ABI_PROBE_FAIL sigset guard overwritten` verdi; duzeltilmis derlemede `ABI_PROBE_OK`.
- `exec.sh` RAM kopyasini artik `/usr/sbin/hg633-sha256` ile karsilastirir (hedef BusyBox'ta `cmp` yok); o yoksa `cmp`, ikisi de yoksa her calistirmada guvenli atomik kopya. Uc durum da test edildi. `exec-selftest.sh` RAM kopyasinin kit ikilisiyle ayni oldugunu da `hg633-sha256` ile kontrol eder.
- Kaynak ve ikili pinlendi: `dev/bounded.pin` (kaynak SHA-256 `da01974b28ce6679d62beca0c6162186625527c863cd55852d78e952481119b7`, ikili SHA-256 `3daaa1c442a0ebf89b30ac12e59b15a9fc708f5f8a80ccf3808831d2e9be7292`, derleyici, bayraklar). `dev/build-bounded.sh <kit>` yeniden derler, ABI probe'u calistirir ve pin'le karsilastirir; farkli derleyicide kaynak pin'i ve probe yine dogrulanir.
- `payload/bounded` zip icinde calistirilabilir (755) olarak paketlendi.
- Surec mimarisi, TLS, paket kaydi, LED on-tanilamasi ve laboratuvar degismedi. `exec-selftest.sh` 30 kontrol (ABI probe ve RAM kopya dogrulamasi eklendi).

**Router'da ilk is:** `lua selftest.lua <kit>`; ciktida `ABI_PROBE_OK`, `EXEC_SELFTEST_OK` ve `ALL_OFFLINE_SELFTESTS_OK` gorulmeli. Bu, baslaticinin gercek BusyBox 1.15.3 / 2.6.30 uzerindeki ilk kanitidir; NAND'a yazmaz. Gercek DSL IP Internet erisimi ve fotograftaki fiziksel Internet/WLAN LED davranisi hala saha kaydi gerektirir; v6 ile eklenen LED on-kayitlari korunuyor.


## Gercek cihaz takibi - 2026-10-27
USB otomatik baglama eklendi: ilk desteklenen USB birimi /mnt/hg633-usb, digerleri /mnt/usb/<aygit>. vfat, ext3 ve ext2 kullanilir; bilinmeyen dosya sistemleri bicimlendirilmez. FAT shortname=mixed, 8.3 KULLANIM.md adinin sessizce kucuk harfle gorunmesi nedeniyle olusan yalanci dosya-yok/hash hatasini giderdi; orijinal icerik SHA256 eslesti. FAT mount root-only, nodev,nosuid,noexec; USB betikleri otomatik calismaz.
Eski BusyBox ash olmayan komut icin 127 yerine 2 donduruyor. Oz test yalniz bu negatif ornekte 2 veya 127 ile birlikte not-found mesaji arar. Genel komut basarisizligi yutulmaz. Paket butunlugu ve tum oz testler gercek #49 cihazda gecti; ABI sigset=8/siginfo=128, 28 mevcut exec kontrolu, PPP 18, LED 24 ve probe/cleanup fixture'lari tamamlandi. setsid araci bulunmayan cihazda istege bagli daemon kontrolleri atlanir. Gercek DSL hatti/IP Internet ve fiziksel LED sorunu henuz dogrulanmadi.
Manuel umount sonrasi servis ayni takili belleği hemen yeniden baglamaz; fiziksel cikar/tak sonrasi yeniden dener. Yogun/busy mount zorla veya lazy umount edilmez. Gercek tak/cikar ve reboot takili-bellek testi henuz yapilmadi.
