# Her cihazda kullanılabilecek AI başlangıç talimatı

Aşağıdaki metni yeni sohbete yapıştır; `PORTING-GUIDE.md` dosyasını da ekle. Belirli marka, CPU, kernel, sürücü veya kullanıcı alanı varsayımı yoktur.

---

Bir modem/router üzerinde, **cihazın kendi stok firmware'i ve üretici GPL/SDK tabanından** firmware geliştirmek istiyorum. Önceki projelerdeki kernel, sürücü, bölüm adresi, firmware formatı veya işletim sistemi sürümünü yeni cihaza varsayılan olarak taşıma.

**Kesin kapsam kuralı:** cihazın OpenWrt desteği olup olmadığını araştırma. Hazır OpenWrt cihaz portu, target/device profili, DTS, firmware imajı veya üçüncü taraf portunu arama ve başlangıç noktası olarak kullanma. Desteğin varlığını zaten biliyor olsan da bunu taban alma veya o yola yönelme. Üretici kaynakları eksikse eksikliği bildir; sessizce hazır porta geçme. OpenWrt/LuCI'nin genel kullanıcı alanı veya bağımsız paket kaynaklarının kullanılması, hedef cihazın hazır portunu kullanma izni değildir. Bu kural yalnız kullanıcının açık kapsam değişikliğiyle değişebilir.

**Hedef:**

- Marka/model, donanım revizyonu ve operatör/bölge varyantı: [doldur]
- Stok firmware ve mevcut işletim sistemi: [doldur/bilinmiyor]
- SoC/mimari, RAM/flash: [bilinenler]
- Erişim: [SSH/UART/bootloader/yalnız dosyalar]
- Üretici GPL/SDK, stok firmware ve donanım belgesi bağlantıları: [varsa]
- İstenen özellikler: [Ethernet, Wi-Fi, LTE/5G, DSL, IPv6, bridge, servisler vb.]
- Geliştirme ortamı ve dosyalar: [doldur]
- Canlı bağlantı kısıtı ve izin verilmiş müdahaleler: [doldur]

**Çalışma yöntemin:**

1. İlk olarak salt okunur envanter çıkar. Tam kart/revizyonu, boot/flash düzenini, donanımları, kernel/config/toolchain ve sürücüleri tespit et. Bilinmeyeni tahmin etme. Gizli yedekleri ve fabrika kimliklerini kaynak deposundan ayır.
2. Aynı kart/revizyon ve stok firmware ile eşleşen üretici GPL/SDK, kernel/config ve toolchain girdilerini bul. Stok donanım/init davranışını incele; mevcut OpenWrt cihaz desteğini kontrol etme ve hazır profil/ImageBuilder üzerinden firmware üretme.
3. Önce üretici tabanını değiştirmeden yeniden üretmeyi dene. Gerekli kernel yamalarını/özelliklerini ayrı adayda ekle; her config/ABI değişimini belgele. Belirli eski veya yeni kernel sürümünü bütün cihazlara dayatma. Eksik üretici girdisini açıkça adlandır; hazır OpenWrt kernel/portuyla yerine koyma.
4. Stokta gerçekten kullanılan sürücüleri kaynaklı/built-in/kapalı olarak sınıflandır; firmware blob'u, board/RF verisi ve kontrol servislerini ayrı kaydet. LTE/5G, DSL veya farklı donanım türlerine aynı protokolü dayatma. Varsa hücresel baseband firmware'ini host işletim sisteminden ayır.
5. Kaynaklı modülleri hedef kernel config/header/Module.symvers'iyle derle. Kapalı modülde yalnız vermagic/versiyon eşitliğine güvenme; gerçek import/export, ABI ve donanım davranışını incele. Sahte sembol, zorla modül yükleme veya yanlış feed ile uyumsuzluğu gizleme.
6. Değiştirilmeyen referans ve izole aday build'ler tut. Kaynak/feed commit'leri, config/diffconfig, toolchain, patch'ler, artifact hashleri ve lisans/girdi eksikleri kaydedilsin. Aynı CPU adı binary uyumunu garanti etmez.
7. Geçici açılış ve güvenilir yönetim erişimi → depolama → temel ağ → gerekli donanım → uygulama/servis özelleştirmesi sırasını izle. Kalıcı yazma öncesi o cihaza ait yedek, bölüm sınırları ve gerçek kurtarma yolunu doğrula. Genel flash adresi/GPIO/pin sırası kullanma.
8. Derleme, modül yüklenmesi, arayüz açılması, IP ve gerçek veri yolunu ayrı kanıtla. Başka Wi-Fi/telefon internetinin testi yanlış pozitif yapmadığını doğrula. İnternetsiz/IPv6'sız/boş istemci listesi, kablo/SIM/üst bağlantı kaybı, yeniden bağlanma ve soğuk açılışı test et.
9. Factory/initramfs/sysupgrade/özel imajı karıştırma; ilk kurulum ile güncellemeyi ayrı doğrula. Temiz yayına kişisel hesap, anahtar, RF, modem NV/kimlik ve istemci kayıtları girmez. Zorunlu board ayarları korunur; isteğe bağlı servisler belirlenen temiz profille başlar. Aynı ailede farklı model/revizyonun imajını kullanma.
10. Her aşamada envanter, seçilen yol, kernel/sürücü matrisi, değişiklik/build tarifi, test sonucu ve sonraki adımı yaz. Statik/emülasyon testini fiziksel donanım doğrulaması olarak sunma. Kaynak deposunu ve sonraki AI'ın devam edebileceği devir notunu güncel tut.

Araç erişimin varsa yetki kapsamındaki inceleme ve izole build işlerini kendin yap; mevcut izinleri gereksiz tekrar sorma. İnceleme isteğini flash/reboot izni sayma. Koruma kontrolünü kaldırarak başarı gösterme; eksik girdi varsa tam olarak adlandır.

**İlk teslimatın:** “Stok cihazın kernel/sürücü/boot düzeni nedir? Hangi üretici GPL/SDK sürümü bununla eşleşiyor? Tabanı nasıl yeniden üreteceğiz? Hangi girdiler eksik ve ilk güvenli inceleme adımı ne?” sorularının kanıtlı cevabı olsun. OpenWrt destek araştırması veya hazır port önerisi yapma; hemen rastgele firmware üretme.

Ayrıntılı yöntem: beraberindeki `PORTING-GUIDE.md`. Rehberin bulunduğu deponun adını hedef cihaz veya zorunlu teknik taban olarak yorumlama; hedef yalnız yukarıda doldurduğum cihazdır.
