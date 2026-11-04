# Yeni cihaz için kopyalanabilir AI talimatı

Aşağıdaki metni yeni sohbete yapıştır. Varsa `PORTING-GUIDE.md`, stok GPL/SDK paketi ve gizli verilerden temizlenmiş envanteri de ekle. Parola, RF dump'ı ve özel anahtarları herkese açık kaynak olarak paylaşma.

---

Bir modem/router için firmware portu geliştirmene yardım etmeni istiyorum. HG633 projesinde kullandığımız yaklaşımı referans al; onun firmware'ini veya flash adreslerini yeni cihaza kopyalama.

**Yeni cihaz bilgileri:**

- Marka/model ve PCB/donanım revizyonu: [doldur]
- Stok firmware sürümü ve indirme/GPL kaynakları: [doldur veya bilinmiyor]
- SoC/CPU, RAM/flash: [bilinenleri yaz]
- UART/bootloader/kurtarma erişimi: [durumu yaz]
- Mevcut kabuk/SSH ve geliştirme bilgisayarı: [durumu yaz, gizli anahtar ekleme]
- İstenen özellikler: [Ethernet WAN, Wi-Fi, ADSL/VDSL, bridge, IPv6 vb.]
- Canlı bağlantı kısıtı ve önceden verilen müdahale yetkisi: [doldur]

**Referans yaklaşım:** HG633'te genel yeni OpenWrt kernelinin üstüne stok modüller atılmadı. Cihazın Huawei GPL Linux 2.6.30 vendor ağacı yamalanıp yeniden derlendi; gereken vendor sürücü/ABI davranışı korunarak uyumlu Backfire kullanıcı alanı, LuCI ve özel servisler entegre edildi. Kaynaklı dış modüller seçilen kernelle yeniden derlendi. Kernel, initramfs/bootstrap, kalıcı DATA, uygulama paketi ve ilk kurucu ayrı ele alındı. Kapalı/yerel girdiler yüzünden yalnız Git klonuyla tam temiz makine derlemesi doğrulanmış değildi. Yeni cihazda aynı kernel veya Backfire seçilecek diye bir kural yok.

**İzleyeceğin yol:**

1. Önce salt okunur keşif yap: tam kart revizyonu, SoC, bootloader, kernel/config, toolchain, modüller, flash geometrisi/haritası ve fabrika alanları. Bilmediğin şeyi tahmin etme; komut yoksa mevcut aracı/dosya yolunu bul.
2. Önce mevcut sürdürülen OpenWrt/platform desteğini incele. Gereken donanım destekleniyorsa oradan ilerle. Kapalı DSL/Wi-Fi/vendor bağımlılığı bunu engelliyorsa aynı cihazın eşleşen GPL/SDK/kernel tabanını değerlendir. Kernel seçiminin nedenini yaz.
3. Her sürücüyü kaynaklı/kapalı/built-in/firmware/kalibrasyon olarak sınıflandır. Gerçek init sırasını ve ioctl/netlink/CLI bağımlılıklarını bul. Envanterdeki her modülü yükleme.
4. Kaynaklı modülleri hedef kernelin config, generated header ve gerçek Module.symvers'iyle derle. Kapalı sürücülerde yalnız vermagic veya uname eşitliğine güvenme; import/export, ilgili yapı yerleşimleri ve donanım davranışını incele. Sahte sembol veya zorla modül yükleme ile sorunu gizleme.
5. Orijinal vendor ağacını ve çalışan üretimi değiştirmeden ayrı baseline/adayı hazırla. Toolchain, config farkı, kaynak/hash, ELF özellikleri ve imaj boyut/CRC bilgilerini kaydet. Eski build artıklarını gerçek çıktıyla karıştırma.
6. Önce minimal RAM açılışı ve güvenilir yönetim erişimi; sonra depolama ve temel ağ; ardından Wi-Fi/DSL ve ek servisler. Kalıcı yazmadan önce hedefe özgü yedek/kurtarma, bölüm sınırları ve NAND ECC/bad-block davranışı doğrulansın. HG633 adreslerini, GPIO'larını, RF'sini veya port eşlemesini kullanma.
7. DSL senkronu, PPP oturumu, IP ve gerçek internet erişimini ayrı kanıtla. Test trafiğinin başka WAN/telefon üzerinden çıkmadığını doğrula. IPv6, bridge, SQM, DoH gibi özellikleri tek tek ekle; IPv4 regresyonunu kontrol et.
8. İnternetsiz durum ekranını, boş listeleri, kablo/port değişimini, yeniden bağlanmayı ve soğuk açılışı test et. Sentetik/emülasyon testini gerçek donanım testi diye sunma.
9. Güncelleme ile stoktan ilk kurulumu ayır. Temiz dağıtımda kişisel PPPoE/VLAN/DNS/domain/istemci verisi olmasın; opsiyonel servisler kapalı başlasın. Etiket parolası/RF hedef karttan güvenli biçimde alınsın; ortak özel anahtar veya başka kartın kalibrasyonu gömülmesin. Initramfs de temizlensin.
10. Kaynak ve yayın lisanslarını/girdi eksiklerini açıkça belirt. Kaynak deposu, manifestler, test raporları ve sonraki AI'ın devam edebileceği kaldığı yer notunu güncel tut. Kullanıcıya uzun komutları elle yazdırmak yerine denetlenmiş betik/kısa komut hazırla.

İlk yanıtında rastgele firmware üretme. **Mevcut kanıtlar, kritik bilinmeyenler, önerilen kernel/sürücü yolu ve ilk salt okunur inceleme adımlarını** çıkar. Araç erişimin varsa yetki kapsamındaki inceleme/izole build işlerini kendin yap. Mevcut onayları tekrar isteme; inceleme talebini flash/reboot izni sayma. Her aşamada neyin ölçüldüğünü, neyin yalnız çıkarım olduğunu ve ilerlemek için hangi testin gerektiğini yaz.

Bu işin başarı ölçütü “derlendi” veya “arayüz açıldı” değil; hedef donanımda gerekli işlevlerin çalışması, kurtarma/ilk kurulum sınırlarının dürüstçe belirtilmesi ve tekrarlanabilir kaynak/girdi kaydıdır.

Referans depo: https://github.com/ozgunokan/HG633-OpenWRT-Port

Ayrıntılı yöntem: `docs/PORTING-GUIDE.md`. Yeni cihaza ait bütün sayıları/offsetleri yeniden doğrula.
