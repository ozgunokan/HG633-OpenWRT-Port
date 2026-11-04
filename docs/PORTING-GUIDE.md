# Genel modem/router firmware geliştirme ve portlama rehberi

Bu yönerge **herhangi bir marka/modelle, cihazın kendi üretici tabanından** çalışacak mühendise veya yapay zekâya verilebilir. Belirli kernel sürümü, CPU mimarisi veya flash düzeni varsaymaz. Teknik başlangıç noktası hedefin stok firmware'i, ona ait üretici GPL/SDK kaynakları, kernel yapılandırması ve sürücüleridir.

Yeni sohbette [AI başlangıç talimatını](AI-PORTING-PROMPT.md) kullan; bu rehberi de ekle. Model, donanım revizyonu ve istenen özellikler her projede yeniden doldurulur.

## 1. Zorunlu kapsam: hazır OpenWrt portunu araştırma veya taban alma

**Kullanıcının açık tercihi:** cihazın OpenWrt desteği olup olmadığını inceleme. Table of Hardware, Firmware Selector, hazır device/DTS/image profili veya üçüncü taraf hazır OpenWrt portu arama. Böyle bir desteğin varlığı zaten biliniyor veya sonradan görülüyorsa da onu proje tabanı, sürücü seçimi, board tanımı, bölüm haritası ya da kurulum reçetesi olarak kullanma. Bu yöntem yalnız desteksiz cihazlar için bir geri dönüş seçeneği değildir; bu projenin seçilmiş çalışma yoludur.

| Girdi | Yapılacak iş | Teknik esas |
| --- | --- | --- |
| Hedef cihazın stok firmware'i | Açılış, donanım ve imaj biçimini incele | Gerçek cihaz ve stok davranışı |
| Eşleşen üretici GPL/SDK ağacı | Kernel/config/toolchain tabanını yeniden üret | Hedef firmware ve kart revizyonuyla eşleşme |
| Stok sürücüler ve kontrol servisleri | Kaynak, ABI ve başlatma bağımlılıklarını çıkar | Donanım işlevlerini koruma |
| Yeni kullanıcı alanı/servisler | Hedef kernel/ABI ile uyumlu bileşenleri entegre et | Gerekli mimari ve API uyumu |
| Eksik üretici girdisi | Eksik dosya/işlevi açıkça raporla | Hazır OpenWrt portuna sessizce yönelmeme |

OpenWrt'nin genel kullanıcı alanı, LuCI veya bağımsız paket kaynakları kullanılabilir; **bu, hedef cihaza ait mevcut OpenWrt portunu veya o portun kernelini kullanma izni değildir.** Donanım/boot/sürücü kararları hedefin kendi üretici girdilerinden çıkarılır. Kaynak eksikse sessizce yöntem değiştirmek yerine eksikliği bildir.

## 2. Cihazı değişiklik yapmadan tanı

Bir `DEVICE-INVENTORY.md` hazırla. Bilgileri ölçüm, resmî kaynak ve çıkarım olarak ayır; bilinmeyenleri açık bırak.

- Tam model, bölgesel/operatör varyantı, PCB/donanım revizyonu ve stok firmware.
- SoC/CPU, mimari/endianness, RAM, flash tipi/kapasitesi, varsa ayrı yardımcı işlemciler.
- Bootloader ve kurtarma yolu; UART voltajı/pinleri, RAM'den yükleme imkânı. Bunları benzer modelin fotoğrafından varsayma.
- Bölümler, kernel/rootfs biçimi, imza/header/CRC; NAND ise ECC/OOB/bad-block ve erase/page geometrisi.
- Ethernet switch/PHY ve fiziksel portlar, Wi-Fi yongaları, USB/PCIe aygıtları, varsa LTE/5G veya DSL modem.
- Fabrika MAC/seri, radyo kalibrasyonu ve cihaz anahtarlarının konumu/biçimi. Özel içerikleri kaynak deposuna koyma.
- Stok kernel/config, modüller, libc/toolchain ve donanımı başlatan servisler.
- Üretici GPL/SDK arşivleri, stok board/DTS kodu ve sürücü girdilerinin bu revizyonla eşleşmesi. Mevcut OpenWrt cihaz desteğini araştırma.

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

**Başlangıç:** hedef cihazın stok kernel kimliğini/config'ini, boot parametrelerini, üretici kaynak ağacını ve toolchain bilgisini eşleştir. Aynı sayısal Linux sürümüne sahip genel bir ağacın vendor yamalarını içerdiğini varsayma. Kernel kaynağını üretici GPL/SDK tabanından yeniden derlemek ile stok derlenmiş kernel dosyasını aynen kullanmayı ayrı seçenekler olarak belgele.

**Taban doğrulaması:** mümkünse üreticinin config/toolchain'iyle değiştirilmemiş tabanı yeniden üret. SoC/board, flash, Ethernet, Wi-Fi ve modem başlatma kodlarını stok davranışıyla karşılaştır. Başka cihazın kernelini veya mevcut OpenWrt target'ını başlangıç noktası yapma.

**Değişiklik:** gereken özellikleri/backport'ları ayrı adayda ekle; kaynaklı modülleri o adayla derle, kapalı sürücülerde ABI davranışını koru ve yeniden doğrula. Belirli eski veya yeni kernel numarasını bütün cihazlara dayatma. Kernel ailesini değiştirmek gerekecekse üretici tabanından hangi bağımlılığın nasıl taşınacağını ve çalışma kapsamındaki değişikliği önce açıkla; bunu hazır OpenWrt portuna geçiş gibi ele alma. Eski kernel üstüne yeni arayüz eklemek bakım/güvenlik sorunlarını kendiliğinden çözmez.

Kernel, kullanıcı alanı ve baseband firmware'i farklı katmanlardır. Bir LTE router'ın router işlemcisi ve hücresel modeminin ayrı firmware'i olabilir. Host işletim sistemini değiştirmek, hücresel modem firmware'inin de değiştirileceği anlamına gelmez.

## 4. Sürücüler nasıl seçilir ve kullanılır?

Her işlev için şu envanteri oluştur:

```text
Donanım → bus/aygıt kimliği → kernel sürücüsü → firmware/board verisi
        → bağımlılıklar/init sırası → kullanıcı alanı kontrolü → test
```

1. **Stok/üretici sürücüsü:** cihazda gerçekten kullanılan sürücüyü ve firmware/board verisini tespit et. Kaynağı varsa eşleşen üretici kernel tabanıyla derle; çalışan donanım davranışını koru. Mevcut OpenWrt cihaz profilinden sürücü listesi alma.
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
- Dağıtılan modül/paketlerin kendi kernel ABI bağımlılığını kaydet. Hazır OpenWrt `kmod` veya target feed'lerinin bu üretici kernelinde çalışacağını varsayma; CPU adı eşitliği yeterli değildir. Uygun bileşenleri hedef ortam için üret, sürüm kontrollerini zorla geçme.
- Eksik sembole anlamını bilmeden sahte fonksiyon yazma; vermagic'i değiştirerek zorla modül yükleme. Gerçek sağlayıcıyı veya kullanılmayan özelliğin doğru config koşulunu bul.

## 6. Tekrarlanabilir build düzeni

```text
project/
  inventory/             cihaz/özellik ve uyumluluk raporları
  vendor-original/       değiştirilmeyen üretici GPL/SDK kaynakları
  source/                üretici tabanından türetilmiş kernel ve kullanıcı alanı
  profiles/<board>/      cihaza özel config, DTS/patch ve image ayarları
  packages/              mümkün olduğunca cihazdan bağımsız uygulamalar
  builds/<candidate>/   izole build çıktıları ve loglar
  tests/                 sentetik girdiler ve temizlenmiş sonuçlar
  private/               yedek, anahtar, fabrika/NV verisi; Git dışı
  releases/              temiz dağıtım manifestleri ve yönergeler
```

Her aday için üretici arşiv hashleri, kaynak commit'leri, config/diffconfig, toolchain, patch'ler, komutlar ve artifact hashlerini kaydet. Kullanılabilir üretici build sistemini önce yeniden üret; gerekli kullanıcı alanı araçlarını ayrıca hedefle. Hazır OpenWrt cihaz profili/ImageBuilder üzerinden firmware üretme. Üretim çalışan ağacı değiştirmeden ayrı aday üret.

## 7. Aşamalar ve geçiş koşulları

| Aşama | Sonraki adımdan önce doğrula |
| --- | --- |
| Keşif | Tam revizyon, üretici kaynakları, flash haritası, yedek/kurtarma |
| Değiştirilmemiş taban | Eşleşen üretici kernel/config/toolchain ve stok davranış karşılaştırması |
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

Factory, initramfs, sysupgrade veya üreticiye özel imajın kullanım yeri farklı olabilir. Dosya uzantısından kullanım amacı çıkarma; kendi çıktını doğrulanmış üretici boot/flash düzenine göre hazırla. Hazır OpenWrt portunun bölüm/kurulum reçetesini kopyalama. İlk kurulumda bölüm değişiyorsa bunun nedenini ve geri dönüşünü ayrıca göster.

Donanım uyumunu doğrulamadan aynı ürün ailesindeki farklı harf/revizyonun imajını kullanma. Kalibrasyon, MAC, SIM/NV/IMEI gibi cihaz kimlikleri, etiket parolası, bootloader ortamı ve özel anahtarlar korunur. Başka cihazın rootfs/dump'ını kişisel ayarlarla klonlama.

Temiz yayında hesap/APN/PPPoE/özel DNS/VLAN gibi kullanıcının belirleyeceği değerleri bilinçli varsayılanlara getir; hedef donanımın çalışması için zorunlu board ayarlarını “her şey boş olsun” diye silme. Opsiyonel servisler talep edilen temiz profile göre başlasın. RF hedef karttan alınsın; ortak yönetici parolası/özel host anahtarı gömülmesin. Initramfs dahil arşivin tamamını incele. Kaynak ve binary lisanslarını bileşen bazında kontrol et.

## 9. Cihazlar arasında paylaşılabilecek ve yeniden yapılacak işler

Genellikle paylaşılabilecekler: arayüz tasarımı, servislerin genel mantığı, test yaklaşımı ve paket kaynakları. Bunların binary'leri mimari/libc/API değişirse yeniden derlenir.

Yeniden doğrulanacaklar: üretici kaynak/config eşleşmesi, DTS/board, kernel ve sürücü bağımlılığı, boot/flash formatı, RF/MAC kaynağı, port/GPIO eşlemesi, modem protokolü, ilk kurulum/güncelleme ve kurtarma. Ülke/kanal/VLAN/APN gibi bir önceki projenin tercihleri evrensel varsayılan değildir.

## 10. AI'dan beklenen çıktı

1. **Envanter:** kanıt, bilinmeyen ve kritik erişim/girdi eksikleri.
2. **Üretici tabanı:** stok firmware ile GPL/SDK/config eşleşmesi, yeniden üretim planı ve eksik girdiler.
3. **Kernel ve sürücü matrisi:** gerekçe, kaynak, bağımlılık ve kısıtlar.
4. **Build tarifi:** tekrar üretilebilir kaynak/config/toolchain/komut/hash kaydı.
5. **Test matrisi:** statik, emülasyon ve donanım ayrı; başarısızlıklar gizlenmeden.
6. **Kurulum ve geri dönüş:** gerçekten test edilen adımlar; güncelleme ile ilk kurulum ayrılmış.
7. **Devir notu:** tamamlananlar, açık işler ve bir sonraki somut test.

AI, yetki kapsamındaki salt okunur keşif ve izole build'i kendisi yapmalı; kullanıcıya gereksiz uzun kod yazdırmamalı. İnceleme talebini kendiliğinden flash/reboot izni saymamalı. Kontrol başarısızsa kontrolü silerek başarılı görünmek yerine kök nedeni bulmalı. Eksik girdiden dolayı ilerlenemiyorsa gereken dosya/kanıtı açıkça adlandırmalı.

## Başvurulacak teknik kaynaklar

- Hedef cihazın üretici GPL/SDK arşivleri, stok firmware'i ve gerçek karttan alınan temizlenmiş ölçümler. İlk raporda tam sürüm, kaynak adresi ve hashlerini kaydet.
- Seçilen üretici ağacının kendi kernel/build belgeleri ve donanım/control API kaynakları. Erişilmeyen belgeyi okunmuş gibi gösterme.
- [Linux kbuild dış modüller](https://www.kernel.org/doc/html/v6.11/kbuild/modules.html). Uygulamada seçilen kernel ağacının kendi sürümüne ait belgeler de okunur.

Bu rehber modelden bağımsız **üretici tabanından geliştirme** yöntemidir. Hazır OpenWrt desteği olup olmadığı bu iş akışında karar kriteri değildir; böyle bir portu kullanmak için kapsamın kullanıcı tarafından açıkça değiştirilmesi gerekir. Rehber tek başına bir cihaza flash komutu veya uyumluluk onayı değildir.
