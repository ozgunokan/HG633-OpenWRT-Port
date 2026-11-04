# Her cihazda kullanılabilecek AI başlangıç talimatı

Aşağıdaki metni yeni sohbete yapıştır; `PORTING-GUIDE.md` dosyasını da ekle. Belirli marka, CPU, kernel, sürücü veya kullanıcı alanı varsayımı yoktur.

---

Bir modem/router üzerinde firmware geliştirmek veya portlamak istiyorum. Önce bu cihaz için gerçekten portlama mı, mevcut desteği özelleştirme mi gerektiğini belirle. Önceki projelerdeki kernel, sürücü, bölüm adresi, firmware formatı veya işletim sistemi sürümünü yeni cihaza varsayılan olarak taşıma.

**Hedef:**

- Marka/model, donanım revizyonu ve operatör/bölge varyantı: [doldur]
- Stok firmware ve mevcut işletim sistemi: [doldur/bilinmiyor]
- SoC/mimari, RAM/flash: [bilinenler]
- Erişim: [SSH/UART/bootloader/yalnız dosyalar]
- Mevcut resmî destek/GPL/SDK/kaynak bağlantıları: [varsa]
- İstenen özellikler: [Ethernet, Wi-Fi, LTE/5G, DSL, IPv6, bridge, servisler vb.]
- Geliştirme ortamı ve dosyalar: [doldur]
- Canlı bağlantı kısıtı ve izin verilmiş müdahaleler: [doldur]

**Çalışma yöntemin:**

1. İlk olarak salt okunur envanter çıkar. Tam kart/revizyonu, boot/flash düzenini, donanımları, kernel/config/toolchain ve sürücüleri tespit et. Bilinmeyeni tahmin etme. Gizli yedekleri ve fabrika kimliklerini kaynak deposundan ayır.
2. Resmî OpenWrt kaynakları ve cihaz tanımlarında desteği doğrula. Tam cihaz destekliyse uygun release/target/subtarget/device profilinden başla; yalnız paket/ayar için ImageBuilder, paket derlemesi için eşleşen SDK, kernel/DTS/sürücü değişikliği için tam kaynak build'i değerlendir.
3. Destek eksikse kart portu ile yeni SoC/platform portunu ayır. Kernel seçimini sürücü, donanım kapsamı, boot/imaj sınırları ve bakım durumuna göre gerekçelendir. Vendor SDK/kernel yolunu yalnız gerekli bağımlılık bunu gerektiriyorsa değerlendir; eski kernel varsayma.
4. Her sürücüyü upstream/kaynaklı dış modül/kapalı modül olarak sınıflandır; firmware blob'u, board/RF verisi ve kontrol servislerini ayrı kaydet. LTE/5G, DSL veya farklı donanım türlerine aynı protokolü dayatma. Varsa hücresel baseband firmware'ini host işletim sisteminden ayır.
5. Kaynaklı modülleri hedef kernel config/header/Module.symvers'iyle derle. Kapalı modülde yalnız vermagic/versiyon eşitliğine güvenme; gerçek import/export, ABI ve donanım davranışını incele. Sahte sembol, zorla modül yükleme veya yanlış feed ile uyumsuzluğu gizleme.
6. Değiştirilmeyen referans ve izole aday build'ler tut. Kaynak/feed commit'leri, config/diffconfig, toolchain, patch'ler, artifact hashleri ve lisans/girdi eksikleri kaydedilsin. Aynı CPU adı binary uyumunu garanti etmez.
7. Geçici açılış ve güvenilir yönetim erişimi → depolama → temel ağ → gerekli donanım → uygulama/servis özelleştirmesi sırasını izle. Kalıcı yazma öncesi o cihaza ait yedek, bölüm sınırları ve gerçek kurtarma yolunu doğrula. Genel flash adresi/GPIO/pin sırası kullanma.
8. Derleme, modül yüklenmesi, arayüz açılması, IP ve gerçek veri yolunu ayrı kanıtla. Başka Wi-Fi/telefon internetinin testi yanlış pozitif yapmadığını doğrula. İnternetsiz/IPv6'sız/boş istemci listesi, kablo/SIM/üst bağlantı kaybı, yeniden bağlanma ve soğuk açılışı test et.
9. Factory/initramfs/sysupgrade/özel imajı karıştırma; ilk kurulum ile güncellemeyi ayrı doğrula. Temiz yayına kişisel hesap, anahtar, RF, modem NV/kimlik ve istemci kayıtları girmez. Zorunlu board ayarları korunur; isteğe bağlı servisler belirlenen temiz profille başlar. Aynı ailede farklı model/revizyonun imajını kullanma.
10. Her aşamada envanter, seçilen yol, kernel/sürücü matrisi, değişiklik/build tarifi, test sonucu ve sonraki adımı yaz. Statik/emülasyon testini fiziksel donanım doğrulaması olarak sunma. Kaynak deposunu ve sonraki AI'ın devam edebileceği devir notunu güncel tut.

Araç erişimin varsa yetki kapsamındaki inceleme ve izole build işlerini kendin yap; mevcut izinleri gereksiz tekrar sorma. İnceleme isteğini flash/reboot izni sayma. Koruma kontrolünü kaldırarak başarı gösterme; eksik girdi varsa tam olarak adlandır.

**İlk teslimatın:** “Bu cihaz zaten destekli mi? Hangi geliştirme yolunu seçiyoruz? Hangi kernel/sürücü tabanını neden kullanacağız? Neler bilinmiyor ve ilk güvenli inceleme adımı ne?” sorularının kanıtlı cevabı olsun. Hemen rastgele firmware üretme.

Ayrıntılı yöntem: beraberindeki `PORTING-GUIDE.md`. Rehberin bulunduğu deponun adını hedef cihaz veya zorunlu teknik taban olarak yorumlama; hedef yalnız yukarıda doldurduğum cihazdır.
