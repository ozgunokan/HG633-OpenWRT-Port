# Genel modem/router firmware geliştirme ve portlama rehberi

Bu yönerge **herhangi bir marka/modelle** çalışacak mühendise veya yapay zekâya verilebilir. Belirli kernel sürümü, CPU mimarisi, üretici SDK'sı, kullanıcı alanı veya flash düzeni varsaymaz. İlk görev doğru teknik yolu seçmektir; her yeni cihaz sıfırdan portlama gerektirmez.

Yeni sohbette [AI başlangıç talimatını](AI-PORTING-PROMPT.md) kullan; bu rehberi de ekle. Model, donanım revizyonu ve istenen özellikler her projede yeniden doldurulur.

## 1. Önce işin türünü belirle

| Cihazın durumu | Yapılacak iş | Kernel/sürücü yaklaşımı |
| --- | --- | --- |
| Tam kart/revizyon zaten OpenWrt destekli | Hazır desteği kullanma veya özelleştirilmiş firmware | Uyumlu OpenWrt sürümünün target/subtarget/device profilini kullan |
| SoC destekli, kart henüz tanımlı değil | Yeni kart desteği | DTS/board, portlar, kalibrasyon ve image recipe ekle |
| SoC/platform desteklenmiyor | Yeni platform portu | Boot, timer, interrupt, clock, flash, Ethernet gibi temel desteği geliştir |
| Gerekli işlev yalnız vendor kernel/kapalı sürücüyle çalışıyor | Vendor SDK/kernel tabanlı alternatif | Eşleşen vendor kaynak/config/ABI ve uyumlu kullanıcı alanını değerlendir |
| Yalnız arayüz veya servis isteniyor | Paket/uygulama geliştirme | Önce kernel değiştirmeden mevcut sistem üzerinde çöz |

İlk rapor bu satırlardan hangisinin seçildiğini kanıtlarıyla belirtmelidir. **Vendor kernel yolu bir seçenektir; genel varsayılan değildir.** Aynı şekilde destekli bir cihazda kernel uyarlamasını ve sürücü yazımını baştan yapmak gerekmez.

## 2. Cihazı değişiklik yapmadan tanı

Bir `DEVICE-INVENTORY.md` hazırla. Bilgileri ölçüm, resmî kaynak ve çıkarım olarak ayır; bilinmeyenleri açık bırak.

- Tam model, bölgesel/operatör varyantı, PCB/donanım revizyonu ve stok firmware.
- SoC/CPU, mimari/endianness, RAM, flash tipi/kapasitesi, varsa ayrı yardımcı işlemciler.
- Bootloader ve kurtarma yolu; UART voltajı/pinleri, RAM'den yükleme imkânı. Bunları benzer modelin fotoğrafından varsayma.
- Bölümler, kernel/rootfs biçimi, imza/header/CRC; NAND ise ECC/OOB/bad-block ve erase/page geometrisi.
- Ethernet switch/PHY ve fiziksel portlar, Wi-Fi yongaları, USB/PCIe aygıtları, varsa LTE/5G veya DSL modem.
- Fabrika MAC/seri, radyo kalibrasyonu ve cihaz anahtarlarının konumu/biçimi. Özel içerikleri kaynak deposuna koyma.
- Stok kernel/config, modüller, libc/toolchain ve donanımı başlatan servisler.
- Mevcut resmî OpenWrt profil/DTS/image tanımı ve o revizyondaki işlev/kısıtlar. Yalnız wiki başlığını değil kaynak ağacını da doğrula.

Linux kabuğunda salt okunur başlangıç örnekleri:

```sh
uname -a
cat /proc/cpuinfo
cat /proc/meminfo
cat /proc/mtd
cat /proc/partitions
cat /proc/mounts
cat /proc/cmdline
cat /proc/modules
dmesg
```

Araç mevcutsa `ubus call system board`, `ip link`, `lsusb`, `lspci` ve sysfs de kullanılır. Komutun bulunmaması o donanımın bulunmadığı anlamına gelmez. Dump/loglarda kişisel veriyi ayıkla. Yedek yöntemi flash türüne göre seçilir; başka cihazın dump'ını veya ezbere `dd`/erase komutunu kurtarma planı sayma.

## 3. Kernel nasıl seçilir?

**Hazır OpenWrt desteğinde:** ihtiyaçları karşılayan ve bakım durumu doğrulanan sürüm dalını seç. Kernel ve toolchain'i o target'ın build sistemi belirlesin. Paket/servis eklemek için ImageBuilder yeterli olabilir; uygulama derlemesi için eşleşen SDK, kernel/driver/DTS değişikliği için tam kaynak build'i gerekebilir. ImageBuilder yeni sürücü kaynak kodunu derleyen bir kernel geliştirme ortamı değildir.

**Yeni kart veya platformda:** önce SoC'nin upstream/OpenWrt durumunu ve yakın kartların ilgili kaynaklarını incele. Kernel seçimini çalışan platform desteği, sürücü kaynakları, bootloader/imaj sınırları, bakım ve istenen işlevlere göre gerekçelendir. Yeni kernel numarasını rastgele seçme; aynı SoC'nin farklı kartına ait imajı doğrudan yazma.

**Vendor bağımlılığında:** aynı donanım/firmware ile eşleşen GPL/SDK ağacını bul. Önce taban config/toolchain ile davranışı yeniden üret. Sonra gereken değişiklikleri ayrı adayda yap. Eski kernelin üstüne yeni arayüz eklemek kernelin güvenlik/bakım sorunlarını çözmez. Gerekli kapalı bileşen yüzünden bir işlevin upstream portta desteklenmeyebileceğini açıkla.

Kernel, kullanıcı alanı ve baseband firmware'i farklı katmanlardır. Bir LTE router'ın router işlemcisi ve hücresel modeminin ayrı firmware'i olabilir. Host OpenWrt güncellemesi, hücresel modem firmware'inin de değiştirileceği anlamına gelmez.

## 4. Sürücüler nasıl seçilir ve kullanılır?

Her işlev için şu envanteri oluştur:

```text
Donanım → bus/aygıt kimliği → kernel sürücüsü → firmware/board verisi
        → bağımlılıklar/init sırası → kullanıcı alanı kontrolü → test
```

1. **Upstream/OpenWrt sürücüsü varsa:** eşleşen hedefin standart sürücüsünü ve cihazın firmware/board verisini kullan. Çalışan profilin sürücü tercihini ölçüm olmadan değiştirme.
2. **Kaynak var ama ağaç dışında:** seçilen kernelin gerçek config, generated header ve `Module.symvers` girdileriyle derle. API farklarını kaynakta uyarlayıp regresyon testi yap.
3. **Yalnız kapalı kernel modülü varsa:** onu yeni kernele kopyalayıp çalışacağını varsayma. Mimari, kernel/config, import/export ve kullanılan yapıların ABI'sini incele. Uyumlu ortam yoksa alternatif sürücü, vendor tabanı veya işlev kısıtı gerekir.
4. **Firmware blob'u gerekiyorsa:** sürücüden ayrı kaydet; sürüm, uygun donanım ve dağıtım lisansını doğrula. Blob ile karta özel kalibrasyonu karıştırma.
5. **Özel kontrol aracı gerekiyorsa:** ioctl/netlink/AT/başka protokolü ve başlatma sırasını belirle. Kernelde aygıt görünmesi hizmetin çalıştığı anlamına gelmez.

Hücresel modemlerde gerçek USB arayüzleri ve çalışma modu incelenir; QMI, MBIM, NCM, RNDIS, seri/AT veya PPP seçeneklerinden hangisinin gerektiği kanıtla seçilir. Bütün cihazlarda QMI veya DSL/PTM varmış gibi davranma. SIM/PIN/APN, veri oturumu ve modem yeniden bağlanması ayrıca test edilir; radyo/NV/kalibrasyon verisi başka cihazdan kopyalanmaz.

## 5. ABI, toolchain ve paket uyumu

`uname -r` veya vermagic aynı olması tek başına kapalı modül uyumluluğu değildir. Mimari/endianness, kernel config, SMP/PREEMPT/MODVERSIONS, export'lar, veri yapısı yerleşimleri ve gerçek çalışma davranışı birlikte önemlidir. Yalnız temas edilen yapıları değil ilgili bağımlılık zincirini de incele.

- `file`, `readelf`, `nm`, `modinfo` veya uygun alternatiflerle binary/import/export envanteri çıkar.
- Modülleri seçilen kernel ağacının çıktılarıyla derle; başka build'in `Module.symvers` dosyasını kopyalayarak uyuşmazlığı gizleme. `modules_prepare` gerekli tüm sembol sürümü verisini tek başına üretmez.
- Kaynaklı dış modülleri kernel/config değişiminde yeniden değerlendir/derle. Eski klasörde kalan `.ko` dosyalarını yeni build çıktısı sayma.
- Kullanıcı alanında ELF interpreter, libc, soft/hard-float ve syscall/ioctl uyumunu doğrula. Statik link, kernel API uyumsuzluğunu çözmez.
- OpenWrt `kmod` paketlerinde yalnız CPU mimarisini değil kernel ABI bağımlılığını da eşleştir. Farklı release/target/SDK feed'lerini karıştırma; sürüm kontrollerini zorla geçme.
- Eksik sembole anlamını bilmeden sahte fonksiyon yazma; vermagic'i değiştirerek zorla modül yükleme. Gerçek sağlayıcıyı veya kullanılmayan özelliğin doğru config koşulunu bul.

## 6. Tekrarlanabilir build düzeni

```text
project/
  inventory/             cihaz/özellik ve uyumluluk raporları
  vendor-original/       değiştirilmeyen vendor kaynakları, varsa
  source/                seçilmiş OpenWrt/kernel kaynak commit'i
  profiles/<board>/      cihaza özel config, DTS/patch ve image ayarları
  packages/              mümkün olduğunca cihazdan bağımsız uygulamalar
  builds/<candidate>/   izole build çıktıları ve loglar
  tests/                 sentetik girdiler ve temizlenmiş sonuçlar
  private/               yedek, anahtar, fabrika/NV verisi; Git dışı
  releases/              temiz dağıtım manifestleri ve yönergeler
```

Her aday için kaynak commit/feed commit'leri, config/diffconfig, toolchain, patch'ler, komutlar ve artifact hashlerini kaydet. Hazır build sisteminde onun standart iş akışını kullan; gerekmedikçe özel firmware formatı veya özel package manager icat etme. Üretim çalışan ağacı değiştirmeden ayrı aday üret.

## 7. Aşamalar ve geçiş koşulları

| Aşama | Sonraki adımdan önce doğrula |
| --- | --- |
| Keşif | Tam revizyon, resmî destek, flash haritası, yedek/kurtarma |
| Değiştirilmemiş taban | Doğru profil/config/toolchain ile build veya uygun resmî imaj |
| Geçici açılış | Destekleniyorsa RAM/initramfs, UART ve kaynak kullanımı |
| Yönetim | En az bir güvenilir port/Wi-Fi erişimi; gerçek port/GPIO eşlemesi |
| Depolama | Doğru bölüm/ECC/UBI/dosya sistemi; fabrika alanları korunmuş |
| Temel ağ | LAN, DHCP/DNS, ilgili WAN türü ve gerçek istemci trafiği |
| Donanıma özgü işler | Wi-Fi, LTE/5G, DSL veya diğer gerekli işlevler ayrı ayrı |
| Özelleştirme | Arayüz/servisler ve gerekiyorsa kernel özellikleri tek tek |
| Dayanıklılık | İnternetsiz açılış, kablo/SIM/üst bağlantı kaybı, tekrar bağlanma, reboot/soğuk açılış |
| Yayın | Temiz ilk kurulum ile güncelleme ayrı doğrulanmış; kaynak/hash/kapsam kayıtlı |

Bootloader RAM açılışını desteklemiyorsa başka kurtarma yolunu açıkla; “her cihazda aynı bootm/TFTP adresi” diye reçete verme. Kernel hiç açılmıyorsa SSH rollback scripti çalışamaz. Bölüm sınırları/geri dönüş doğrulanmadan kalıcı yazma aşamasına geçme.

“Derlendi”, “modül yüklendi”, “arayüz açıldı”, “IP aldı” ve “internete çıktı” farklı sonuçlardır. Test trafiğinin hangi arayüzden çıktığını kanıtla; bilgisayarın başka Wi-Fi/telefon interneti yanlış pozitif üretmesin. DNS, HTTP/doğrulanmış HTTPS ve bağlı istemciyi ilgili veri yolu üzerinden test et.

IPv6 gerekiyorsa kernel ve firewall → üst bağlantı → adres/PD/route → LAN RA/DHCPv6 → istemci ve servisler zincirini doğrula. Bridge, NAT, offload ve SQM davranışını varsayma. İnternetsiz/IPv6'sız/boş istemci listesinde yerel arayüz çalışmaya devam etsin. Emülasyon ve sentetik test sonuçlarını fiziksel donanım testi olarak sunma.

## 8. Kurulum, güncelleme ve temiz dağıtım

Factory, initramfs, sysupgrade veya üreticiye özel imajın kullanım yeri farklı olabilir. Dosya uzantısından kullanım amacı çıkarma. Hazır OpenWrt hedefinde önce o cihazın belgelenmiş yolunu kullan. İlk kurulumda bölüm değişiyorsa bunun nedenini ve geri dönüşünü ayrıca göster.

Donanım uyumunu doğrulamadan aynı ürün ailesindeki farklı harf/revizyonun imajını kullanma. Kalibrasyon, MAC, SIM/NV/IMEI gibi cihaz kimlikleri, etiket parolası, bootloader ortamı ve özel anahtarlar korunur. Başka cihazın rootfs/dump'ını kişisel ayarlarla klonlama.

Temiz yayında hesap/APN/PPPoE/özel DNS/VLAN gibi kullanıcının belirleyeceği değerleri bilinçli varsayılanlara getir; hedef donanımın çalışması için zorunlu board ayarlarını “her şey boş olsun” diye silme. Opsiyonel servisler talep edilen temiz profile göre başlasın. RF hedef karttan alınsın; ortak yönetici parolası/özel host anahtarı gömülmesin. Initramfs dahil arşivin tamamını incele. Kaynak ve binary lisanslarını bileşen bazında kontrol et.

## 9. Cihazlar arasında paylaşılabilecek ve yeniden yapılacak işler

Genellikle paylaşılabilecekler: arayüz tasarımı, servislerin genel mantığı, test yaklaşımı ve paket kaynakları. Bunların binary'leri mimari/libc/API değişirse yeniden derlenir.

Yeniden doğrulanacaklar: target/device profili, DTS/board, kernel ve sürücü bağımlılığı, boot/flash formatı, RF/MAC kaynağı, port/GPIO eşlemesi, modem protokolü, ilk kurulum/güncelleme ve kurtarma. Ülke/kanal/VLAN/APN gibi bir önceki projenin tercihleri evrensel varsayılan değildir.

## 10. AI'dan beklenen çıktı

1. **Envanter:** kanıt, bilinmeyen ve kritik erişim/girdi eksikleri.
2. **Yol seçimi:** hazır desteği özelleştirme / kart portu / platform portu / vendor alternatifi.
3. **Kernel ve sürücü matrisi:** gerekçe, kaynak, bağımlılık ve kısıtlar.
4. **Build tarifi:** tekrar üretilebilir kaynak/config/toolchain/komut/hash kaydı.
5. **Test matrisi:** statik, emülasyon ve donanım ayrı; başarısızlıklar gizlenmeden.
6. **Kurulum ve geri dönüş:** gerçekten test edilen adımlar; güncelleme ile ilk kurulum ayrılmış.
7. **Devir notu:** tamamlananlar, açık işler ve bir sonraki somut test.

AI, yetki kapsamındaki salt okunur keşif ve izole build'i kendisi yapmalı; kullanıcıya gereksiz uzun kod yazdırmamalı. İnceleme talebini kendiliğinden flash/reboot izni saymamalı. Kontrol başarısızsa kontrolü silerek başarılı görünmek yerine kök nedeni bulmalı. Eksik girdiden dolayı ilerlenemiyorsa gereken dosya/kanıtı açıkça adlandırmalı.

## Kısa örnek: önceden desteklenen cihaz

4 Kasım 2026 kontrolünde OpenWrt'nin kaynak ağacında **ZTE MF286R** için `ath79/nand` altında `zte_mf286r` cihaz tanımı ve resmî indirme dizininde imaj bulunuyor. Dolayısıyla bu cihazdaki ilk araştırma, destekli profilin tam donanım revizyonuyla eşleşmesi ve istenen işlevleri karşılayıp karşılamamasıdır; doğrudan eski vendor kernele dönmek değildir. Bu, bu belgeyle cihazın kurulduğu veya bütün işlevlerinin tarafımızdan test edildiği anlamına gelmez. [Resmî device recipe](https://github.com/openwrt/openwrt/blob/main/target/linux/ath79/image/nand.mk), [resmî imaj dizini](https://downloads.openwrt.org/snapshots/targets/ath79/nand/). Hareketli branch/snapshot üretimde kullanılacaksa gerçek commit/sürüm ve hash ayrıca sabitlenir.

## Birincil kaynaklar

- [OpenWrt yeni cihaz desteği](https://openwrt.org/docs/guide-developer/add.new.device) ve [yeni platform desteği](https://openwrt.org/docs/guide-developer/add.new.platform).
- [OpenWrt ImageBuilder](https://openwrt.org/docs/guide-user/additional-software/imagebuilder), [SDK](https://openwrt.org/docs/guide-developer/toolchain/using_the_sdk), [build sistemi](https://openwrt.org/docs/guide-developer/toolchain/use-buildsystem).
- [Linux kbuild dış modüller](https://www.kernel.org/doc/html/v6.11/kbuild/modules.html). Uygulamada seçilen kernel ağacının kendi sürümüne ait belgeler de okunur.

Bu rehber genel yöntemdir; içindeki hiçbir örnek tek başına bir cihaza flash komutu veya uyumluluk onayı değildir.
