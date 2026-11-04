# Başka cihazlara portlama: HG633 yöntemi

Bu belge, yeni bir modem/router üzerinde çalışacak mühendise veya yapay zekâya verilecek çalışma yönergesidir. **Yöntem taşınır; HG633 imajı, sürücüleri, flash adresleri ve kart ayarları başka modele taşınmaz.** İlk teslimat firmware değil, cihazın kanıta dayalı uyumluluk raporu olmalıdır.

Yanına [kopyalanabilir AI başlangıç talimatını](AI-PORTING-PROMPT.md) da ekle. Yeni cihazın marka/model/donanım revizyonunu ve mevcut dosyalarını o talimatta doldur.

## 1. HG633'te gerçekte ne yaptık?

Güncel, genel bir OpenWrt çekirdeğini seçip stok `.ko` dosyalarını içine atmadık. **Huawei'nin HG633 için yayımladığı Linux 2.6.30 vendor ağacını temel aldık, gerekli yamalarla yeniden derledik ve donanıma uygun sürücü/ABI düzenini koruyarak OpenWrt Backfire kullanıcı alanını bunun üzerinde çalıştırdık.** Stok firmware'in derlenmiş kernel dosyasını değiştirmeden kullanmakla bu işlem aynı değildir.

```text
Cihazın mevcut bootloader'ı ve fabrika verileri
              ↓
HG633 vendor Linux 2.6.30 + incelenmiş yamalar
              ↓
Uyumlu vendor sürücüleri / firmware verileri + yeniden derlenen modüller
              ↓
Kurtarma/initramfs → kalıcı DATA kullanıcı alanı
              ↓
BusyBox / OpenWrt Backfire / LuCI + bizim servis entegrasyonlarımız
```

| Katman | HG633'te kullanılan yaklaşım | Yeni cihazda yapılacak |
| --- | --- | --- |
| Donanım/boot | Vendor açılış ve flash düzeni korundu | Kendi kartında tespit et |
| Kernel | Huawei GPL `linux/2.6.30`, SD56xx platformu; config'te `sd5610`, ARMv7 EABI | Aynı kaynak/SoC ailesini varsayma |
| Kernel geliştirme | Bakım #49; sonra IPv6 için #52. Bunlar proje derleme numaralarıdır | Config ve ABI değişimini ayrı adayda değerlendir |
| Sürücüler | Eşleşen vendor bileşenleri korundu; kaynaklı ek modüller hedef kernelle derlendi | Her sürücünün kaynağını ve bağımlılığını ayrı envanterle |
| Kullanıcı alanı | Backfire 10.03.1, LuCI ve özel yönetim servisleri | libc/ELF/işletim sistemi API uyumuna göre seç |
| Depolama | HG633'e özel RAM bootstrap ve UBI/JFFS2 DATA entegrasyonu | Kendi NAND/NOR/eMMC düzenini ölç |
| Dağıtım | Genel sysupgrade olmayan, kontrollü HG633FW1 bakım paketi; ayrı temiz DATA kökü | Yeni cihazın kurulum/güncelleme formatını ayrıca tasarla |

Vendor GPL paketi bütün kapalı bileşenleri içermiyordu. Belgelenmiş yerel native/uyumluluk girdileri hâlâ gerekiyor; **yalnız Git klonuyla eksiksiz temiz makine derlemesi doğrulanmış değil.** Kaynaklı kod, kapalı binary ve yerel zorunlu girdiler birbirinden açıkça ayrılır.

Kernel neden eski kaldı? Bu projede donanımı çalıştıran vendor sürücüleri ve özel arayüzler o kernel ailesine bağlıydı. Sırf yeni sürüm numarası için bu bağımlılıklar yok sayılmadı. Bu, başka cihazda da eski kernel seçmek gerektiği anlamına gelmez; yeni cihaz için önce sürdürülen OpenWrt/mainline desteği incelenir. Eski vendor kernel üzerinde yeni kullanıcı alanı çalıştırmak eski kernelin bakım/güvenlik sorunlarını kendiliğinden çözmez.

## 2. Yeni cihazda ilk iş: değişiklik yapmadan keşif

Önce şu bilgileri bir `DEVICE-INVENTORY.md` dosyasında topla. Her satırda kaynağı, tarihi ve doğrulama durumunu belirt; bilinmeyen yere tahmin yazma.

- Tam model, PCB/donanım revizyonu, stok firmware sürümü, SoC, CPU mimarisi/endianness, RAM.
- Bootloader türü/sürümü, UART erişimi, RAM'den yükleme imkânı, gerçek kurtarma yolu. Pin dizilimi ve voltajı fotoğraftan tahmin etme.
- Flash türü ve kapasitesi; bölüm adları, ofset/boyut, NAND sayfa/erase/OOB/ECC/bad-block düzeni. Mantıksal MTD bölümüyle fiziksel NAND ofsetini karıştırma.
- MAC/seri numarası, fabrika Wi-Fi parolası, RF/kalibrasyon alanlarının **konumu ve biçimi**. İçeriklerini herkese açık rapora koyma.
- Stok kernel/config/compiler kimliği, modüller ve bağımlılıkları; Ethernet/switch, Wi-Fi ve DSL kontrol araçları.
- Mevcut OpenWrt desteği: yalnız benzer model adı değil, SoC ve kart revizyonu da eşleşiyor mu? Wi-Fi/DSL dahil ihtiyaç duyulan özellikler destekleniyor mu?

Linux kabuğu varsa başlangıç için salt okunur örnekler:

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

Komut yoksa mevcut BusyBox applet'lerini ve dosya yollarını incele; başka cihazdaki komut setini varsayma. `/proc/config.gz` ve DT dosyaları her cihazda bulunmaz. Logları paylaşmadan önce kişisel verileri ayıkla.

Stok imajı ve yetkili yedekleri PC üzerinde çevrimdışı incele: bölüm/header/CRC/sıkıştırma/dosya sistemi, kernel ve `.ko` ELF özellikleri. Yedek planı NAND/OOB/ECC türüne göre hazırlanır; **başka kartın dump'ı veya ezbere `dd`/erase komutu kurtarma yöntemi değildir.** Kurtarma planı doğrulanmadan kalıcı yazma aşamasına geçme.

## 3. Kernel seçimi için karar sırası

1. **Mevcut, sürdürülen OpenWrt hedefi yeterliyse:** o hedefin kaynak ağacı ve desteklediği sürücüleriyle ilerle. Eski kapalı `.ko` dosyalarını yeni kernele yüklemeyi çözüm sayma.
2. **Platform destekli ama kart eksikse:** kart tanımı, DTS veya eski board dosyaları, switch/PHY ve image recipe ihtiyacını belirle. Benzer kartın desteği başlangıç kanıtıdır, doğrudan flash izni değildir.
3. **Gerekli donanım vendor/kapalı sürücülere bağlıysa:** aynı cihazın yayımlanmış GPL/SDK ağacını ve eşleşen stok firmware'i karşılaştır. HG633 benzeri vendor-kernel + uyumlu kullanıcı alanı yolunu değerlendir.
4. **Gerekli kaynak veya ABI girdisi eksikse:** neyin eksik olduğunu adlandır. Alternatif sürücü, farklı donanım kapsamı veya upstream portlama maliyetini raporla. Genel bir kernel seçip sorunu gizleme.

GPL paketi sürümünün aynı görünmesi tek başına eşleşme kanıtı değildir. Kaynak hashleri, config, board kodu, semboller ve davranış karşılaştırılır. Önce hedef, gerekli özellikler ve seçimin gerekçesi yazılı olsun.

## 4. Sürücüleri nasıl ele alacaksın?

Her gerekli sürücü için şu tabloyu oluştur:

```text
Donanım | modül/built-in | kaynak var mı | firmware blob'u | kernel/ABI
bağımlılıklar | init sırası | fabrika verisi | kontrol API'si | test durumu
```

**Kaynağı olan modül:** seçilen kernelin gerçek hazırlanmış/derlenmiş ağacı ve ilgili config ile yeniden derle. Hedef kernelin ürettiği `Module.symvers` ve generated header'ları kullan. Bir modül başka modülün export'una bağlıysa o bağımlılığı da gerçek girdilerle çöz. `modules_prepare`, gerekli tüm sembol sürümü verisini tek başına üretmez; ilgili kernelin kbuild belgesini esas al.

**Kaynağı olmayan vendor modülü:** uyumlu kernel ailesi/config/ABI olmadan kullanılabilir sayma. `file`, `readelf`, `nm`, `strings` veya `modinfo` ile mimari, vermagic, import/export ve sürüm bilgisini kaydet. Bunlar statik elemedir, donanımda çalışma kanıtı değildir. Envanterde bulunan her `.ko` ilgili kartta kullanılmaz; HG633 vendor paketinde farklı Wi-Fi kartları için modüller de vardı.

**Firmware blob'u ve kalibrasyon:** sürücü kodu, DSP/radyo firmware'i ve karta özgü RF/MAC verisi farklı şeylerdir. Dağıtılabilir ortak firmware ile kişisel kalibrasyonu ayır. Başka kartın RF'sini gömme. Hedef kartın doğrulanmış formatını salt okunur oku; tanınmayan revizyonda tahmini ofsetle okumaya/yazmaya devam etme.

**Vendor kullanıcı alanı:** sürücü yüklenmesi yeterli olmayabilir; ioctl, netlink, özel CLI, switch/CFE veya DSP başlatma sırası gerekebilir. Önce stok akışını gözlemle, sonra aynı donanım işlevi için küçük ve denetlenebilir entegrasyon yaz. Stok binary'yi modern libc ile kendiliğinden uyumlu kabul etme.

**Eksik semboller:** vermagic'i değiştirip zorla yükleme, bilinmeyen fonksiyona sahte `return 0` koyma veya kontrolleri susturma. Gerçek sağlayıcıyı/kaynak eksikliğini bul. Kullanılmayan bir vendor özelliğinin koşullu kapatılması ancak işlevi anlaşılıp ilgili normal kernel davranışı korunduğu gösterilirse yapılır. HG633'te kapalı ATP/CMS kancalarının bir kısmında bu ayrım gerekti; normal IPv6 DAD kapatılmadı.

## 5. ABI ve derleyici kontrolü

`uname -r` veya vermagic eşitliği yeterli değildir. Config seçenekleri yapı boyutlarını/alan ofsetlerini, kilitleri ve fonksiyon sözleşmelerini değiştirebilir. Özellikle paket ve socket yolunu kullanan kapalı modüller için `sk_buff`, `net_device`, `sock`, `inet_sock`, `nf_conn`, `struct net` gibi temas edilen yapılar önemlidir. Liste evrensel/tam değildir; gerçek modülün kullandığı yapılara göre genişlet.

Kontrol sırası:

1. Mimari/endianness, ARM EABI veya ilgili platform ABI'si; kullanıcı alanında soft/hard-float, ELF interpreter ve libc.
2. Kernel release/config; SMP, PREEMPT, MODVERSIONS gibi ABI'yi etkileyen seçenekler.
3. Gerçek kernel ve gerçekten dağıtılacak modüllerin import/export envanteri. Eski build klasöründeki artık `.ko` dosyalarını hesaba katma; `modules.order` ve nihai image manifestini karşılaştır.
4. İlgili yapı boyutları/alanları ve kaynak değişiklikleri. Sembol çözülmesi, ofset güvenliği veya çalışma semantiği demek değildir.
5. Kontrollü donanım testi ve IPv4/IPv6/Wi-Fi/DSL veri yolu regresyonu.

HG633 bakım derlemelerinde GCC 11.4.0 / `arm-linux-gnueabi-` kullanıldı ve eski kaynak için uyumluluk yamaları gerekti. **Bunu her eski SDK için varsayılan reçete sayma.** Önce üreticinin toolchain'iyle taban davranışı yeniden üretmeyi dene; farklı derleyiciyi ancak ayrı build ve kontrollerle kabul et. Kullanıcı alanının statik derlenmesi libc yükleyici sorununu azaltabilir ama kernel syscall/ioctl uyumsuzluğunu çözmez.

HG633 IPv6 çalışmasında yapı düzenleri değiştiği için kaynaklı dış modüller aday kernele göre yeniden derlendi. Kapalı modül taraması ve 99 alanlık ABI denetimi kullanıldı; bu kontroller bütün vendor ABI'sinin matematiksel kanıtı olarak sunulmadı. Bakım yazıcısının beklediği NAND arayüzlerini taşımayan #51 aday, **flash edilmeden** reddedildi; doğru bakım modüllerini içeren #52 hazırlandı.

## 6. Çalışma ağacını baştan düzenle

```text
<cihaz-projesi>/
  evidence-private/     stok dump, UART logu, fabrika verisi; Git dışı
  vendor-original/      değiştirilmeyen kaynak ve hash manifesti
  kernel-baseline/      yeniden üretim / referans build
  kernel-candidates/    her deneme ayrı config, patch ve sonuçlarla
  userspace/            uygulamalar ve servis entegrasyonu
  native-inputs/        kaynağı/lisansı belli gerekli binary girdiler
  tests/                sentetik girdiler ve temizlenmiş sonuçlar
  release-clean/        kişisel ayarı olmayan yayın adayları
  source-repository/    gözden geçirilmiş kaynak ve dokümantasyon
```

Her adayda kaynak commit/hash, config farkı, toolchain sürümü, komutlar, `Module.symvers`, dosya envanteri/hashleri, boyut ve test sonucu kaydedilsin. Çalışan üretim ağacını deney alanı yapma. Başka AI eski logdaki yolu bulamazsa mevcut dizin/SSH host envanterini doğrulasın; erişim bilgisi veya geçmiş yolun hâlâ geçerli olduğunu varsaymasın.

## 7. İlerleme sırası ve aşama kapıları

| Aşama | İlerlemeden önce gereken kanıt |
| --- | --- |
| Keşif | Kart kimliği, flash haritası, yedek ve kurtarma planı |
| Taban build | Doğru kernel/config/toolchain ve açıklanmış eksik girdiler |
| Minimal RAM açılışı | UART, RAM, initramfs/kabuk; watchdog ve kaynak kullanımı gözlemi |
| Yönetim | En az bir güvenilir LAN veya Wi-Fi erişimi; fiziksel port eşlemesi |
| Kalıcı depolama | Doğru flash sınırları, doğru MTD/ECC/UBI davranışı; fabrika alanları korunmuş |
| Temel ağ | LAN DHCP, DNS, WAN DHCP/statik/PPPoE; gerçek istemci interneti |
| Wi-Fi/DSL | RF/etiket, gerçek kanal/genişlik; DSL senkron → PPP → IP → veri yolu |
| Ek özellikler | IPv6/PD/RA/firewall, bridge, SQM, DoH, Zapret ayrı ayrı |
| İlk kurulum | Temiz ikinci kartta hedefin kendi fabrika verisiyle test |
| Yayın | Arşiv incelemesi, gizli veri dışlama, imza/hash, kaynak ve gerçek test kapsamı |

RAM açılışı flash'a göre geri dönüşü kolaylaştırır; bootloader RAM yüklemesini desteklemiyorsa alternatif kurtarma yolu açıkça belirtilir. SSH'deki bir rollback scripti, hiç açılmayan kerneli kurtaramaz. Arayüzde rollback mesajı görmek gerçek kalıcı geri dönüş testi değildir.

DSL'de ShowTime yalnız fiziksel senkrondur; PPP oturumu ve IP almak da tek başına internetin çalıştığını göstermez. İlgili DSL arayüzü üzerinden route, DNS, HTTP/doğrulanmış HTTPS ve LAN istemcisi testi yap; Ethernet/telefon interneti yüzünden yanlış pozitif üretme. ADSL, VDSL ve bridge doğrulamasını birbirine eşitleme. IPv6'yı da kernel desteği → IPv6CP/üst bağlantı → DHCPv6-PD → LAN RA → istemci → firewall/servisler şeklinde ayrı doğrula.

Yerel arayüz internetsiz de çalışmalı. İnternet var/yok, IPv6 var/yok, boş DHCP/NDP/radyo listesi, kablo/port değişimi, config save/apply, yeniden bağlanma ve soğuk açılış senaryolarını ekle. HG633'te boş Lua tablosunun `{}` olarak kodlanması, JavaScript'in `[]` beklemesi nedeniyle bütün yerel status çizimini durdurdu; gerçek API biçimiyle regresyon testi gerekti.

## 8. Her yeni cihaz için tekrar kurulacak parçalar

- Board/boot/clock/interrupt/GPIO bilgisi; eski platformda DTS bulunmayabilir.
- Flash map, RAM yükleme adresleri, boot header/tag/CRC ve kalıcı updater.
- Fiziksel LAN/WAN–PHY/switch/VLAN eşlemesi; bridge CPU portu ve fabrika MAC kaynağı.
- Wi-Fi firmware/MIB/ioctl, RF kalibrasyonu ve ülke/DFS desteği.
- DSL DSP sürümü, kontrol aracı, ATM/PTM/VLAN ve istatistik birimleri.
- LED/düğme pinleri, polarite ve olay eşlemesi; model adına göre GPIO yazılmaz.
- libc/toolchain, userspace servis sırası ve uygun paket feed'i.

HG633'ün LAN4 bridge, VLAN35, 128 MiB NAND, PA ülke seçimi veya etiket alanı **yeni cihazın varsayılanı değildir**. Aynı marka/modelin farklı revizyonu için de yeniden doğrulama gerekir.

## 9. Temiz dağıtım ve ilk kurulum

Güncelleme ve ilk kurulum ayrı ürünlerdir. Çalışan cihazda uygulama paketinin başarıyla kurulması, stoktan ilk kurucunun çalıştığını kanıtlamaz. Boş DATA isteyen bir arşiv, stok firmware'e yüklenebilir fabrika imajı diye adlandırılmaz.

Temiz dağıtımda PPPoE/özel DNS/VLAN ve istemci/domain geçmişi taşınmaz; opsiyonel servisler kapalı başlar. Wi-Fi etiketi ve RF yalnız hedefin doğrulanmış fabrika alanından alınır. Ortak root parolası veya özel SSH anahtarı dağıtılmaz; host anahtarları hedefte üretilir. İmajın initramfs/kurtarma kısmını da denetle; yalnız ana rootfs'i temizlemek yetmez.

Her yayın için kaynak commit'i, derleme girdileri, eksik/kapalı kaynaklar, cihaz uyumluluğu ve dosya hashleri yazılsın. Paket feed'i mimari/kernel/ABI'ye bağlı olsun; normal OpenWrt deposunun aynı CPU adına sahip olması uyumluluk garantisi değildir. Yayınlama/lisans koşullarını bileşen bazında kontrol et; GPL kaynak paketi, içindeki her binary'nin serbestçe dağıtılabildiği anlamına gelmez.

## 10. AI'dan her aşamada istenecek teslimat

1. **Bildiğimiz / bilmediğimiz:** çıkarım ile ölçümü ayır.
2. **Kernel/sürücü kararı:** seçilen yol ve kanıt; alternatiflerin sınırı.
3. **Tam değişiklik listesi:** dosya, amaç, config farkı ve bağımlılıklar.
4. **Tekrarlanabilir build:** girdiler/toolchain/komut/hash; eksik özel girdileri gizleme.
5. **Test tablosu:** statik, emülasyon ve donanım sonuçları ayrı. Derlendi/yüklendi/arayüz açıldı/internet çalıştı aynı sonuç değildir.
6. **Sonraki adım:** neden güvenli/uygun olduğu, hangi soruyu çözeceği, geri dönüş yolu.
7. **Kalıcı kayıt:** kaynak depo, temizlenmiş rapor ve kaldığı yer notu. Kullanıcıya elle uzun kod yazdırmak yerine doğrulanmış tek betik ve kısa kullanım komutu hazırla.

Yetki kapsamındaki salt okunur inceleme ve izole derlemeleri gereksiz tekrar onayı beklemeden tamamla. Kalıcı yazma/bağlantı kesme için kullanıcının mevcut iznini ve kurtarma koşullarını esas al; talep yalnız incelemeyse kendiliğinden flash/reboot yapma. Koruma kontrolü gerçekten yanlışsa kök nedenini düzelt, kontrolü kaldırarak başarılı görünme. Güvenli ilerleme mümkün değilse tam eksik girdiyi söyle.

## Kaynaklar ve HG633 kanıtları

- [OpenWrt: Adding new device support](https://openwrt.org/docs/guide-developer/add.new.device) ve [platform desteği](https://openwrt.org/docs/guide-developer/add.new.platform): cihaz/SoC keşfi ve boot erişimi. Bu genel belgeler HG633 flash talimatı değildir.
- [Linux kbuild: external modules](https://www.kernel.org/doc/html/v6.11/kbuild/modules.html): modülün hedef kernel ağacıyla derlenmesi ve `Module.symvers`. Yeni kernel belgesinin komutlarını 2.6.30'a sorgusuz taşımadan, o ağacın kendi kbuild belgeleriyle karşılaştır.
- [HG633 kaynak kökeni](SOURCES.md), [build ve yerel girdiler](BUILD.md), [gerçek doğrulama kapsamı](STATUS.md).
- [`kernel/overlay-manifest.json`](../kernel/overlay-manifest.json) ve [`kernel/overlay/.config`](../kernel/overlay/.config): vendor tabanı ve kernel düzeni.
- [`kernel/candidates/ipv6-52/review.json`](../kernel/candidates/ipv6-52/review.json), [IPv6 entegrasyonu](../components/ipv6-integration/README.md), [IPv6 araştırma kaydı](IPV6-RESEARCH.md): adaylar ve ABI/çalışma testleri.
- [Fabrika Wi-Fi/RF](FACTORY-WIFI.md), [DSL WAN](DSL-WAN.md), [bridge](DSL-BRIDGE.md), [Software feed](SOFTWARE-FEED.md).
- [Temiz kurulum sınırları](INSTALL.md) ve [r2 yayın manifesti](../releases/clean-52-candidate-20261104-r2.json). HG633'te temiz ikinci kart ilk kurulumu hâlâ ayrıca doğrulama ister.
