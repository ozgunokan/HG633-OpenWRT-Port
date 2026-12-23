# HG633 #52 — UART/TFTP ile manuel kurulum

[Güncel r42 kurulum dosyaları](https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/tag/clean-52-candidate-20261223-r42). r42 temiz DATA; SSH'yi açık başlatır, boş root parolasıyla terminal girişini destekler ve LuCI'de parola belirleme bildirimi gösterir. [Yerel istemci/SSH düzeltmeleri](LOCAL-CLIENTS-SSH.md).

**r37'de değişenler (r36'ya göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- Yeni isteğe bağlı eklenti **Tailscale** (System > Software, yalnız r37 ve sonrası): Services > Tailscale sayfasından yönlendiriciyi Tailscale ağınıza katın; modeme ve isterseniz ev ağına her yerden ulaşın ya da ev bağlantısını çıkış düğümü yapın. Port açmak gerekmez. Çekirdekte TUN olmadığından kullanıcı alanı ağıyla çalışır.
- Genel bakış, DSL köprü modunda "Unknown" ve "reconnecting" yerine köprü durumunu gösterir.
- Firmware gerektirmeyen yeni eklentiler: **LED effects** ve **Home network** paneli.

**r36'da değişenler (r35'e göre):**

- **OpenWrt yardımcısı 2:** [luci-app-hg633](https://github.com/ozgunokan/luci-app-HG633) 1.1 veya sonrası, arkadaki router'dan SNR hedefini değiştirir, WAN/DSL olay kaydını gösterir, modemi ve DSL hattını yeniden başlatır ve firmware güncellemesini kurar. Köprü modunda modemin interneti olmadığından güncellemeyi router indirir; modem imzalı kanalı, sürümü, çekirdeği, boyutu ve SHA256'yı kendisi doğrular. Ayrıntı: `docs/COMPANION-API.md`.

**r35'te değişenler (r34'e göre):**

- **OpenWrt yardımcısı:** modemin arkasındaki OpenWrt router'a [luci-app-hg633](https://github.com/ozgunokan/luci-app-HG633) kurulursa router, yönetim VLAN'ı üzerinden modemin DSL durumunu gösterir ve modemin saatini güncel tutar (köprü modunda modemin kendi interneti yoktur). Modemde System > Administration > **OpenWrt Companion** sekmesinden açılır (varsayılan kapalı); router'a buradaki erişim anahtarı girilir, modemin root parolası kullanılmaz. Ayrıntı: `docs/COMPANION-API.md`.
- **Açılış saati kaydı:** son bilinen saat flash'a en fazla 15 dakikada bir yazılır.

**r34'te değişenler (r33'e göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- **DSL köprü modunda arayüze erişim:** WAN ayarlarında isteğe bağlı yönetim VLAN'ı (varsayılan kapalı, VLAN 4000). LAN4'e bağlı cihaz bu VLAN etiketiyle modemin sayfasına ulaşır; etiketsiz trafik köprüden geçmeye devam eder.
- **Köprüden çıkış:** köprü kapatılırken eksik CPU kuralı tanımı yüzünden takılma düzeltildi.
- **SNR hedefi köprü modunda:** doğrudan kaydedilir; hat yeni hedefle yeniden senkronlanır. Onay penceresi ve otomatik geri dönüş yoktur.
- **Saat (NTP yokken):** köprü modunda modemin kendi interneti yoktur; arayüz açıldığında saat tarayıcıdan alınır ve bu açılışın olay kaydı saatleri düzeltilir.

**r33'te değişenler (r32'ye göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- **Zapret açılmıyordu:** r28'den beri firmware güncellemesi Zapret motorunu (`nfqws`) çalıştırma izni olmadan yazıyordu; Zapret açılırken "nfqws rejected this strategy" hatası veriyordu. Zapret artık başlamadan önce izni kendisi düzeltir.

**r32'de değişenler (r31'e göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- System > Software: daha yeni sürümü olan kurulu paket ve eklentiler üstte "Updates available" kutusunda, **Update** / **Update all** ile; sürümler okunur gösterilir (ör. `2026-12-09 22:32 (b3c882e)`).
- Günlük çevrimiçi kontrol paket listelerini de yeniler; güncelleme varsa her sayfada bildirim çıkar.
- İsteğe bağlı **otomatik güncelleme** (Software sayfası, varsayılan kapalı): paketler ve eklentiler ya da firmware de, günde bir kez seçilen saatte. Firmware güncellemesi yeniden başlatır (~2 dk kesinti).
- `hg633-addon-*` adlı eklentiler ayrı imzalı katalogdan gelir ve firmware güncellemesi gerektirmez. Tanınmayan eklenti artık eklenti listesini boşaltmaz.

**r31'de değişenler (r30'a göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- USB bellek yeniden bağlanıyor (r30 ve öncesinde takılan disk görünmüyordu).
- Yeni isteğe bağlı eklenti **USB storage** (System > Software): Services > USB storage sayfasından disk kullanımı, güvenli çıkarma ve dosya yönetimi (yükleme, indirme, klasör, yeniden adlandırma, silme). İstenirse ev ağına `http://192.168.50.1:8000/` paylaşımı (varsayılan kapalı, root parolası ister). Firmware'e girmez; yalnız r31 ve sonrası çekirdekle indirilir.
- Misafir Wi-Fi artık 802.11n/ac hızında (önceden en fazla 54 Mbps).
- Kernel Log'da sürücülerin `^M` satırları görünmez; WAN kablosu çıkarılıp takıldığında olay kaydına yazılır.
- Cloudflare Tunnel eklentisi bozuk ayar dosyasını onarır (eklentiyi Software'den güncelleyin).

**r30'da değişenler (r29'a göre):**

- **Güncelleme:** r28 veya sonrası kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur.
- Misafir Wi-Fi: Wifi sayfasından 2,4 GHz ve/veya 5 GHz için ayrı misafir ağı; misafirler internete çıkar, router'a ve ev ağına erişemez.
- WAN IPv6: Network > Interfaces > WAN6 sayfasında **IPv6 connection: Automatic** seçilince Ethernet WAN'da IPv6 çalışır (varsayılan kapalı). IPv6 sorunu IPv4 internetini kesmez.
- Zapret IPv6 açıkken de çalışır; LAN DHCP daha hızlı toparlanır.

**r29'da değişenler (r28'e göre):**

- **Güncelleme:** r28 kurulu modemlerde System > Firmware updates sayfasındaki **Install update** ile kurulur; r27 ve öncesinden geçişte dosya yine elle yüklenir.
- Kernel Log satırları saatli gösterilir; bilinen sürücü ve açılış mesajları varsayılan olarak gizlenir (kutu kaldırılınca hepsi görünür, indirilen dosya tamdır). DSL durum satırları ve hatalar görünür kalır.
- System Log artık çekirdek satırlarını tekrar etmez; onlar Kernel Log sayfasındadır.
- Saat: açılışta geri yüklenen saat 15 dakikada bir kaydedilir; ilk NTP senkronundan önce yazılan WAN/DSL olaylarının saati senkronda düzeltilir.
- Update sayfası: oturum süresi dolmuşsa JSON hatası yerine "sayfayı yenileyip yeniden giriş yapın" mesajı gösterilir. r27'deki eski Firmware sayfasında bu hata görülürse sayfayı yenileyip tekrar giriş yapmak yeterlidir.

**r28'de değişenler (r27'ye göre):**

- **Çevrimiçi güncelleme:** modem günde bir kez yeni sürüm olup olmadığına bakar. Yeni sürüm varsa Overview'da ve System > Firmware updates sayfasında görünür; **Install update** düğmesi sürümü indirir, imzasını ve SHA-256'sını doğrular, kurar ve modemi yeniden başlatır. Bu özellik r28'den sonraki sürümlerde çalışır; r28'e geçiş bir kez elle yapılır.
- Arka plan servislerinin bellek kullanımı sabit (ayar okumalarındaki sızıntı giderildi).
- WAN ayarlarında ikinci DNS sunucusu için "+" düğmesi.
- NextDNS eklentisi: yanıt vermeyen DNS sunucusu sağlıksız sayılır (eklentiyi Software'den güncelleyin).
- PPPoE MSS düzeltmesi: veri taşıyan SYN paketleri artık düşürülmüyor, "bad length" log satırları bitti.
- WAN/DSL bağlantı olayları yeniden başlatmadan sonra da System Log'un başında görünür. DSL bridge modunda Internet LED'i bridge açıkken yanar.
- Daha sade System ve Kernel logları: sürücülerin açılış mesajları "warn" görünmüyor, açılıştaki geliştirme izi (paket başlıkları) kapalı.

**r27'de değişenler (r26'ya göre):**

- Türkçe arayüz: System > System > Language & Theme bölümünden **English / Türkçe** seçilebilir (varsayılan English). Eklentiler de bu ayarı izler.
- NextDNS ve Cloudflare Tunnel eklentileri İngilizce yazıldı ve Türkçe sözlükle gelir; Gecikme Haritası Türkçe yazılıdır ve İngilizce sözlükle gelir.
- DSL: Network > Interfaces > Restart artık DSL hattını yeniden senkronlar; DSL bridge ile PPPoE arasında geçişte de hat yeniden senkronlanır (önceden bridge'den PPPoE'ye geçince internet için yeniden başlatma gerekiyordu).

**r26'da değişenler (r25'e göre):**

- System > Software eklentilerine **Cloudflare Tunnel** (hg633-cloudflared) eklendi: port açmadan dışarıdan erişim. Firmware'e girmez; isteyen Software'den kurar. Yaklaşık 12 MB flash ve 9 MB RAM kullanır, bu yüzden genişletilmiş depolama gerekir. Root parolası yokken tünel başlamaz.
- Paket indirici yeni eklentiyi ve 16 MB'a kadar paketleri kabul ediyor.

**r25'te değişenler (r24'e göre):**

- Firewall sayfasındaki eski "120 saniyelik deneme / onaylayın" yazısı kaldırıldı; Save & Apply değişiklikleri hemen uygular.

**r24'te değişenler (r23'e göre):**

- 24 Kasım 2026'dan önce kurulmuş cihazlarda Türkçe karakter içeren ayar yedekleri geri yüklenemiyordu ("Invalid JSON string") ve NextDNS profil/cihaz adları kaydedilemiyordu ("Gecersiz veri"). Düzeltildi.

**r23'te değişenler (r22'ye göre):**

- Status > Realtime Graphs > Load: sayfa betiği hatası giderildi; 15 dakikalık yük artık 1 dakikalık değeri göstermiyor.
- Realtime Graphs > Traffic: giden trafik 0 görünüyordu (bu çekirdeğin /proc/net/dev fazladan sütunu). Düzeltildi; sekmelerde yalnız açık arayüzler var.
- Realtime Graphs > Connections: bu cihazda hep 0 olan Transfer sütunu gizlendi.
- Backup / Restore: her açılışta görünen eski "Settings confirmed." kutusu kaldırıldı; sıfırlama alanı hizalandı.
- NextDNS eklentisi: sayfa yüklenirken eklenen profil/cihaz kaybolmuyor.

**r22'de değişenler (r21'e göre):**

- r21'deki Storage kartı sayfada hiç görünmüyordu (kartın betiği sayfa betiğinin dışında kalmıştı). Düzeltildi; depolama genişletme Firmware updates sayfasından başlatılabilir.

**r21'de değişenler (r20'ye göre):**

- Depolama genişletme: System > Firmware updates > Storage kartından istenirse stok SLAVE yedek sistemi (35 MB) ve stok yazılımın hiç kullanmadığı 45 MB'lık alan silinip sisteme katılır; kök ~30 MB'tan ~106 MB'a çıkar. Stok Huawei yedek sistemi geri gelmez (UART ve yedek gerekir). Wi-Fi etiket anahtarı, RF kalibrasyonu, açılış bayrağı ve stok ayar alanı korunur. İstenmezse hiçbir şey değişmez. Ayrıntı: [STORAGE-EXPANSION.md](STORAGE-EXPANSION.md).
- Genişletilmiş cihazda r21'den eski firmware açılamaz; Firmware updates sayfası onları reddeder.

**r20'de değişenler (r19'a göre):**

- Save & Apply ikinci onay beklemez: WAN, LAN, Wi-Fi, güvenlik duvarı, DNS/DoH, yönetim ayarları ve yedekten geri yükleme uygulandığı anda kalıcı olur. Önceden tarayıcı ayar uygulandıktan sonra router'a yeniden ulaşıp onay göndermek zorundaydı; Wi-Fi adı/şifresi değişince bağlantı koptuğu için onay gidemiyor ve ayar "geri yüklendi" diye eskiye dönüyordu.
- Bunun bedeli: router'a artık ulaşılamayacak bir ayar (ör. yanlış LAN adresi) da kalıcı olur ve kendiliğinden geri alınmaz. Böyle bir durumda Reset düğmesiyle fabrika ayarına dönülür.

**r19'da değişenler (r17'ye göre; r18 ayrıca yayınlanmadı):**

- Firmware güncellemesi artık yükleme bittikten sonra arka planda hazırlanır; sayfa "Verifying and preparing" diye bekler, kapatılsa bile hazırlık tamamlanır ve sayfa yeniden açılınca sonucu gösterir. Önceden hazırlık web isteğinin içinde yapıldığı için zaman aşımında yarıda kesilip 10 MB'a varan kalıntı bırakabiliyordu.
- Her açılışta, bekleyen güncelleme yoksa yarım kalmış güncelleme hazırlığı silinir.
- Firmware güncellemesi her zaman yaklaşık 13,3 MB boş yer ister. System > Software, bir eklenti kurulduktan sonra bu kadar yer kalmayacaksa kurulumu durdurur ve yer azaldığında sayfada uyarı gösterir. Hata mesajlarında Lua dosya yolu görünmez.
- Firmware güncellemesi "Insufficient DATA space for firmware staging and rollback" hatasıyla duruyordu: her güncellemeden sonra bir önceki sürümün kurtarma kopyası (~4,3 MB, `/etc/hg633/firmware-update/previous`) silinmeden kalıyor ve flash dolunca yeni güncellemeye yer kalmıyordu. Firmware updates sayfası artık yüklemeden önce boş yeri denetliyor; yer dar ise bu eski kopyayı kendisi siliyor. Kurulacak güncellemenin kendi geri dönüşü etkilenmez. Yarıda kesilmiş bir hazırlığın bıraktığı `staging` klasörü (~10 MB) de her seferinde silinir; güncelleyici boş yeri bu klasörü temizlemeden önce ölçtüğü için bu kalıntı her denemeyi aynı hatayla durduruyordu. Yine de yetmezse "X MB gerekli, Y MB boş" diye anlaşılır bir mesaj gösterir (Lua dosya yolu görünmez).
- System > Software listesi eklentileri ve ana paketlerin yeni sürümlerini göstermiyordu (yalnız kurulu paketler görünüyordu): opkg ayarında HG633 listesinin kaynağı tanımlı değildi. Çekirdek bu satırı (`src hg633 ...`) artık kendisi ekler; fabrika ayarından sonra da Software sayfası açılınca geri gelir. Eklentiler "Update lists" sonrası listede görünür ve oradan kurulur.
- Eski sürümdeki cihazlar bu düzeltmeyi almak için önce System > Software'den hg633-core'u güncelleyebilir, sonra firmware'i kurar. Ya da bekleyen güncelleme yokken SSH ile `rm -rf /etc/hg633/firmware-update/staging /etc/hg633/firmware-update/previous` çalıştırıp güncellemeyi yeniden dener.

**r17'de değişenler (r16'ya göre):**

- Fabrika ayarına dönüş artık gerçek sıfırlama: ayarların yanında System > Software'den kurulan eklentiler (NextDNS, Gecikme Haritası) kaldırılır, Software'den güncellenen paketler kurulu firmware'in sürümüne döner. Cihazda yalnızca firmware'in getirdiği yazılım kalır. Reset düğmesi, Reboot / Reset sayfası ve güncelleme sonrası sıfırlama için geçerlidir.
- Firmware güncellemesindeki "Reset to factory defaults" seçeneği artık yeni yazılımın ilk açılışında, ağ başlamadan yapılır; cihaz yalnızca bir kez yeniden başlar (önceden açılıp güncellemeyi tamamladıktan sonra bir kez daha yeniden başlıyordu). Güncelleme tutmazsa eski yazılım ve eski ayarlar geri gelir.
- Firmware, kurduğu dosyaların listesini (`factory-files.json`) taşır; Software bir paketi ilk kez değiştirmeden önce firmware'deki asıl dosyaları saklar. Bu yüzden r17 firmware'e güncellemeden yalnız Software'den r17 çekirdeğini kuran cihazlarda sıfırlama eklentileri kaldırır ama paketleri geri alamaz; tam davranış için r17 firmware kurulmalıdır.
- Ayar yedeği (System > Backup / Restore) artık kurulu eklentilerin ayarlarını da içerir: NextDNS profilleri ve istemcileri, Gecikme Haritası token/tercihleri ve zamanlanmış analizi. Geri yüklemede eklenti ayarları yazılır; eklenti kurulu değilse ayarları hazır bekler, kurulunca kullanılır. r17 yedeği eski sürümlere geri yüklenemez (bilinmeyen alan diye reddedilir).

**r16'da değişenler (r15'e göre):**

- System > Software artık isteğe bağlı eklentileri (add-on) ayrı ve imzalı bir katalogdan (`v3-ipv6-52-addons`) listeleyip kurabiliyor. Eklentiler firmware'e dahil değildir; yalnızca isteyen kurar, istediğinde kaldırır.
- **NextDNS profiles** (hg633-nextdns): istemci başına NextDNS profili. Her motor düzenli olarak sınanır; yanıt vermeyen motorun yönlendirmesi kaldırılır (DNS normal çözücüye düşer, internet kesilmez) ve motor yeniden başlatılır. Kurallar DoH yönlendirmesinin önünde tutulur, LAN adresi gelmeden başlamaz, günlükler 64 KB'ta döner. Services > NextDNS.
- **Gecikme Haritası** (hg633-gecikme-haritasi): gecikmeharitasi.net ölçüm aracı. Uzaktan ping/traceroute görevleri varsayılan olarak kapalıdır; açılırsa görevler dakikada bir denetlenir (15 sn yerine). Kendi kendini güncelleme kaldırıldı; güncellemeler System > Software'den gelir.
- Eklenti dosyaları kendi yollarıyla sınırlıdır; `/etc` altına dosya, çekirdek modülü veya başka paketlerin dosyalarını getiren eklenti reddedilir.
- Eklentileri görmek için cihazın r16 çekirdek paketine (hg633-core) veya r16 firmware'e güncellenmesi gerekir; r15 ve öncesi yalnız 8 ana paketi gösterir.

**r15'te değişenler (r14'e göre):**

- System > Firmware updates sayfasında doğrulanan güncellemenin altında isteğe bağlı "Reset to factory defaults (Recommended)" seçeneği var. Sıfırlama, yeni yazılım düzgün açılıp güncelleme otomatik tamamlandıktan hemen sonra yapılır; güncelleme başarısız olursa eski sürüm ve ayarlar geri gelir. Cihazı WAN üzerinden uzaktan yönetiyorsanız seçmeyin (WAN kapalı başlar, LAN 192.168.50.1 olur).
- "Verify update" yalnızca doğrular; sayfa artık bunu açıkça söylüyor. Kurmak için ardından "Install & restart" basılmalıdır. Kurulumdan sonra onay (Keep) adımı yoktur; güncelleme açılış kontrollerinden sonra kendiliğinden tamamlanır.
- Fabrika ayarına dönüş (Reset düğmesi, Reboot / Reset sayfası veya güncelleme sonrası) kurulu sürüm kaydını korur; Firmware updates sayfasında sürüm boş görünmez.

**r14'te değişenler (r13'e göre):**

- Donanım hızlandırma (Acceleration) artık tüm kablolu LAN portlarında çalışıyor: LAN2, LAN3, LAN4 ve WAN DSL iken LAN1. Ethernet PPPoE'nin yanında DSL (PPPoE, VLAN 35) üzerinden de çalışıyor ve UDP'yi de kapsıyor (QUIC, oyun, VPN). Wi-Fi donanım yolunda olmadığı için CPU'da kalır; SQM veya Zapret açıkken hızlandırma devreye girmez.
- WAN DSL iken LAN1 normal bir LAN portu olur; Ethernet WAN'a dönülünce yeniden WAN portu olur.
- Interfaces (WAN kartı) ve Status sayfasında kullanılan DNS gösterilir: DoH açıkken "DoH (sağlayıcı)" ve DoH adresleri, değilse ISP veya elle girilen sunucular.
- Firmware güncellemesinde isteğe bağlı "Reset to factory defaults (Recommended)" seçeneği eklendi; ancak r14'te bu seçenek, güncelleyicinin hiç değiştirmediği dosyalarda olduğu için kurulu cihazlara ulaşmadı. r15'te düzeltildi.
- System > Reboot / Reset sayfasında Reboot'un yanında korumalı "Reset to defaults" (RESET SETTINGS yazıp onaylayarak).
- Internet ışığı WAN trafiği varken yanıp söner (donanım hızlandırmalı trafik dahil).
- DSL sayfası: büyük sayaçlar artık negatif görünmüyor; bant başına SNR marjı dB olarak gösteriliyor.
- Acceleration sebep metinlerinde Lua dosya yolları gösterilmiyor (örneğin "SQM uses the CPU queueing path").

**r13'te değişenler (r12'ye göre):**

- Software sayfasında katalog/paket indirmesi DoH kapalıyken takılmıyor (TLS entropi servisi indirmeden önce başlatılıyor).
- Açılışta SSH, LAN hazır olmadan önce yalnız kurtarma adresinde (192.168.0.100) başlar; LAN adresi birkaç saniye sonra eklenir. Önceki sürümde günlüğe hata düşüyordu.
- Firmware güncellemesinden sonra Software sayfası paket sürümlerini eski gösterebilir; dosyalar günceldir. Kayıtları eşitlemek için ilgili paketleri Software'den kurmak yeterlidir.

**r12'de değişenler (r11'e göre):**

- DSL WAN #52 kernel'inde çalışır (`WRONG_KERNEL_ABORT` giderildi). Save & Apply hat senkronunu beklemez: ayarlar hemen kaydedilir, Interfaces'te `WAITING_FOR_DSL` görünür, hat senkron olunca PPPoE kendiliğinden başlar.
- Interfaces'te WAN için Restart ve Stop/Enable düğmeleri; WAN sayfasındaki Enabled kutusu kaldırıldı.
- DoH kapalıyken modem LAN'a DNS hizmeti verir (önceden istemciler DNS'siz kalabiliyordu); DoH açılışında ilk doğrulama hatası (RETRYING) giderildi.
- Türkçe/özel karakter girilince WAN sayfasının `Invalid JSON string` ile çökmesi giderildi; #52'de donanım hızlandırma kontrolü düzeltildi.
- Aşağıdaki `wget` satırları, Markdown görüntüleyicilerinin adresleri `<...>` içine almasından etkilenmeyecek biçimde yazıldı.

Bu kılavuz stok Huawei yazılımından temiz #52 kurulumu içindir. Kurulum betiği yoktur; aşağıdaki komutlar elle uygulanır. Stok Huawei web arayüzüne bu dosyalar yüklenmez.

**DATA hazırlığı mevcut DATA içeriğini siler.** Önce bu cihazın yedeğini PC'ye alın. Bootloader ve SLAVE yazılmaz. MAIN boot/tag yazılır. Başka cihazın NAND, DATA veya RF yedeğini kullanmayın.

6 Kasım 2026 oturumunda ikinci HG633'te RAM açılışı, DATA hazırlığı, UBI birimi oluşturma, JFFS2 bağlama ve temiz kökü açma kullanıcı çıktılarıyla görüldü. Bu belge hazırlanırken MAIN yazımının başarı çıktısı ve yeni kartın kalıcı açılışı henüz paylaşılmadı. Bunlar tamamlanmış donanım testi olarak sunulmaz.

## 1. Dosyalar ve bağlantı

Manuel kurulum klasöründe şu dosyalar bulunmalıdır:

| Dosya | Kullanımı |
| --- | --- |
| `HG633-clean-52.uImage` | UART/TFTP ile RAM açılışı — 3.690.012 bayt (r24 ve sonrası) |
| `HG633-clean-DATA-root.tar.gz` | Temiz DATA sistem dosyaları |
| `HG633-clean-MAIN-boot.bin` | MAIN'e yazılan JFFS2 boot dosyası — 4.194.304 bayt |
| `HG633-clean-MAIN-tag.bin` | MAIN boot metadata/tag dosyası — 131.072 bayt |
| `initialize_data` | Sınırlandırılmış DATA hazırlama aracı |
| `mkvol_root` | UBI üzerinde `hg633-root` oluşturma aracı |
| `hg633-main-flash` | MAIN yedekleme/yazma ve sayfa sayfa geri okuma aracı |
| `hg633-sha256` | Cihazda SHA-256 hesaplama aracı |
| `SHA256SUMS` | Paketteki dosyaların hash listesi |
| `tftpd64.exe`, `tftpd32.ini` | TFTP sunucusu ve ayarları |

MAIN dosyaları temiz `HG633-clean-52-from52.bin` paketindeki boot/tag bölümleridir; `.uImage` dosyasının adını değiştirerek veya sonuna dolgu ekleyerek üretilmez.

Bağlantı:

- PC Ethernet kablosunu HG633 LAN3'e bağlayın; PC adresi `192.168.0.10`, maske `255.255.255.0` olsun. Bu doğrudan bağlantı için gateway gerekmez.
- UART: **3,3 V TTL, 115200 baud, 8N1**. Adaptörün VCC hattını bağlamayın.
- Hi-Boot istemi `hi #`; RAM Linux istemi `hg633-backfire#` olur. Aşağıdaki kod bloklarında istem karakteri bulunmaz; yalnız komutları yazın.
- Eski kurulumdaki `install-clean-data.sh` bu akışta kullanılmaz: stok DATA'yı hazırlamaz.

### UART pinleri

**Aşağıdaki fotoğrafın bakış yönünde soldan sağa** beşli UART sırası: **1 TX, 2 GND, 3 kullanılmaz, 4 kullanılmaz, 5 RX**. Pin eşlemesi cihaz sahibinin bildirimidir. TX/RX adları HG633 tarafını ifade eder.

![HG633 UART: soldan sağa 1 TX, 2 GND, 5 RX; adaptöre çapraz TX/RX bağlantısı](images/hg633-uart-pinout.png)

Fotoğraf üzerine açıklamalar imagegen ile eklenmiştir. Fiziksel kartı karşılaştırmak için [işaretsiz orijinal fotoğraf](images/hg633-uart-original.jpg) da saklanır; kartı çevirirseniz soldan sağa sırası değişir.

| HG633 pini | USB–TTL adaptörüne bağlantı |
| --- | --- |
| 1 — TX | RX |
| 2 — GND | GND |
| 3 ve 4 | Bağlanmaz |
| 5 — RX | TX |

**3,3 V TTL; 115200 baud, 8N1. VCC bağlanmaz.** 3 ve 4 numaralı pinlere işlev atanmamıştır.

PC'de kurulum klasöründe PowerShell açın. HTTP paylaşımı için şu pencere açık kalsın:

```powershell
python -m http.server 8001 --bind 192.168.0.10
```

Tftpd64 **4.74** çalışsın. Current Directory kurulum klasörü, Server interfaces `192.168.0.10`, Option negotiation açık olsun. Bu PC'deki eski sürüm Hi-Boot'un isteğine yalnız 512 bayt aktarıyordu; güncel sürümle tam aktarım görüldü.

## 2. RAM'den başlat — `hi #`

Cihazı açarken Hi-Boot geri sayımında Ctrl+C ile durdurun:

```text
setenv ipaddr 192.168.0.100
setenv serverip 192.168.0.10
tftp 0xc3000000 HG633-clean-52.uImage
```

Tam aktarım sonucu şu olmalıdır:

```text
bytes transferred=3690012 file size =3690012
```

İki sayı da indirdiğiniz `HG633-clean-52.uImage` dosyasının boyutuyla aynı olmalıdır (Windows: sağ tık > Özellikler > Boyut). 512 bayt veya başka boyut geldiyse `bootm` çalıştırmayın; TFTP dosyasını, klasörünü ve sunucu sürümünü düzeltin.

```text
bootm 0xc3000000
```

`hg633-backfire#` gelmesini bekleyin. Stok DATA'da `UBI layout volume not found` / RAM fallback görülmesi bu aşamada mümkündür. Bu açılış NAND'a kurulum yapmaz. Temiz RAM ortamında SSH'nin açılmaması UART üzerinden bu kuruluma engel değildir.

## 3. Kurulum dosyalarını RAM'e indir — `hg633-backfire#`

```sh
cd /tmp
S=192.168.0.10:8001
wget -O initialize_data http://$S/initialize_data
wget -O mkvol_root http://$S/mkvol_root
wget -O hg633-main-flash http://$S/hg633-main-flash
wget -O hg633-sha256 http://$S/hg633-sha256
wget -O HG633-clean-DATA-root.tar.gz http://$S/HG633-clean-DATA-root.tar.gz
wget -O HG633-clean-MAIN-boot.bin http://$S/HG633-clean-MAIN-boot.bin
wget -O HG633-clean-MAIN-tag.bin http://$S/HG633-clean-MAIN-tag.bin
chmod 700 initialize_data mkvol_root hg633-main-flash hg633-sha256
```

Satırları olduğu gibi kopyalayın; IP:port `S` değişkeninde tutulduğu için Markdown görüntüleyicileri onu `<...>` içine alıp bozamaz. Bilgisayarın IP'si farklıysa yalnızca `S=` satırını değiştirin. Bir indirme hata verirse o dosyayı indirmeden ilerlemeyin. RAM'den tekrar açılış yaparsanız `/tmp` dosyalarını yeniden indirin.

## 4. Yedekle — yedek zaten tamamsa 5. adıma geç

Bu adımda NAND silinmez/yazılmaz. Salt okunur MAIN bölümleri görünür yapılır:

```sh
cat /proc/mtd
[ -c /dev/mtd0 ] || mknod /dev/mtd0 c 90 0
echo 1 > /sys/module/hg633_data_ubi/parameters/main_access
echo 0 > /sys/module/hg633_data_ubi/parameters/main_write_enable
./hg633-main-flash --read boot /tmp/stock-main-boot.bin
./hg633-main-flash --read tag /tmp/stock-main-tag.bin
```

Her okumanın sonunda `MAIN_READ_ONLY_BACKUP_PASSED` olmalıdır. Beklenen DATA satırı:

```text
mtd0: 01ee0000 00020000 "hg633-data-ubi"
```

PC'de **ikinci bir PowerShell penceresinde** yedek klasörü oluşturun. Sonraki PC komutlarında aynı pencereyi kullanın:

```powershell
$b = Join-Path $env:USERPROFILE ('Desktop\HG633-Yedek-' + (Get-Date -Format yyyyMMdd-HHmmss))
New-Item -ItemType Directory -Path $b
```

### DATA yedeği

Önce cihazda aşağıdaki komutu çalıştırın; PC bağlantısını bekler:

```sh
/bin/busybox nc -l -p 9091 < /dev/mtd0
```

Ardından PC'de:

```powershell
$c = [Net.Sockets.TcpClient]::new('192.168.0.100',9091)
$f = [IO.File]::Create((Join-Path $b 'DATA-before.bin'))
$c.GetStream().CopyTo($f)
$f.Close()
$c.Close()
(Get-Item (Join-Path $b 'DATA-before.bin')).Length
```

Boyut **32374784** olmalıdır. Bu DATA bölümü yedeğidir; tam NAND/OOB dökümü değildir.

### MAIN boot yedeği

Cihazda:

```sh
/bin/busybox nc -l -p 9091 < /tmp/stock-main-boot.bin
```

PC'de:

```powershell
$c = [Net.Sockets.TcpClient]::new('192.168.0.100',9091)
$f = [IO.File]::Create((Join-Path $b 'MAIN-boot-before.bin'))
$c.GetStream().CopyTo($f)
$f.Close()
$c.Close()
(Get-Item (Join-Path $b 'MAIN-boot-before.bin')).Length
```

Boyut **4194304** olmalıdır.

### MAIN tag yedeği

Cihazda:

```sh
/bin/busybox nc -l -p 9091 < /tmp/stock-main-tag.bin
```

PC'de:

```powershell
$c = [Net.Sockets.TcpClient]::new('192.168.0.100',9091)
$f = [IO.File]::Create((Join-Path $b 'MAIN-tag-before.bin'))
$c.GetStream().CopyTo($f)
$f.Close()
$c.Close()
(Get-Item (Join-Path $b 'MAIN-tag-before.bin')).Length
Get-ChildItem -LiteralPath $b -Filter '*.bin' | Get-FileHash -Algorithm SHA256
```

Boyut **131072** olmalıdır. Üç yedeği PC'de saklayın; kişisel içerik taşıyabilir, GitHub'a yüklemeyin. Okuma/aktarım hatasında yedek tamam sayılmaz. İsterseniz cihazda aşağıdaki hashleri PC'deki MAIN dosyalarıyla da karşılaştırın:

```sh
./hg633-sha256 /tmp/stock-main-boot.bin
./hg633-sha256 /tmp/stock-main-tag.bin
```

## 5. DATA'yı hazırla — yalnız ilk temiz kurulumda

`enable_write` sürücü yüklenirken ayarlanır; sysfs üzerinden sonradan değiştirilemez. **`echo 1 > .../enable_write` veya `chmod` kullanmayın.** Bu temiz RAM açılışında beklenen değer `1`'dir:

```sh
cat /sys/module/hg633_data_ubi/parameters/enable_write
[ -c /dev/mtd0 ] || mknod /dev/mtd0 c 90 0
```

Değer `0` ise bu açılıştan devam etmeyin. Değer `1`, yedekler tamam ve DATA henüz hazırlanmamışsa:

```sh
cd /tmp
./initialize_data --initialize-hg633-data
```

Beklenen başarı:

```text
FULL_DATA_ERASE_VERIFIED_BY_NATIVE_DRIVER: 0x580000..0x2460000 only.
```

**Bu mesaj olmadan ilerlemeyin. DATA silme komutunu sonraki adımlarda tekrarlamayın.** Araç geometriyi ve sınırları kendi kontrol eder. `ALREADY_UBI_PROVISIONED_REFUSED_NO_ERASE` mevcut UBI olduğunu belirtir; mevcut kurulumu zorla silmek için kullanılmaz.

## 6. UBI sistem birimini oluştur

```sh
insmod /lib/modules/hg633_ubi.ko mtd=0
ubi_dev=$(cat /sys/class/ubi/ubi0/dev)
[ -c /dev/ubi0 ] || mknod /dev/ubi0 c ${ubi_dev%:*} ${ubi_dev#*:}
./mkvol_root --create-root
```

Beklenen mesaj: `UBI_TEST_VOLUME_CREATED`.

Bir adım hata verirse sonraki komutu çalıştırmayın. Birim oluşturulduktan sonra `mkvol_root` veya DATA silme adımını tekrar çalıştırmayın.

## 7. JFFS2'yi bağla ve temiz sistemi yerleştir

MAIN yedek bölümlerinin açılıp açılmamasına göre MTD numarası değişebilir. Aşağıdaki **üç değişken satırını da** yazın:

```sh
root_path=$(grep -l '^hg633-root$' /sys/class/mtd/mtd*/name)
root_num=${root_path%/name}
root_num=${root_num##*/mtd}
[ -b /dev/mtdblock${root_num} ] || mknod /dev/mtdblock${root_num} b 31 ${root_num}
mkdir -p /newroot
mount -t jffs2 -o noatime /dev/mtdblock${root_num} /newroot
```

Mount hatasız dönerse:

```sh
tar -xzf /tmp/HG633-clean-DATA-root.tar.gz -C /newroot
sync
umount /newroot
```

`tar` ve `umount` başarılı olduğunda normalde mesaj yazmaz. Hata görünürse MAIN yazımına geçmeyin.

## 8. MAIN boot ve tag'i yaz

Bu kitteki mevcut temiz MAIN boot/tag çifti kullanılır. Başka model, başka yerleşim veya başka firmware'in rastgele tag dosyası kullanılmaz. Yeni kartlara toplu dağıtım için tag metadata uyumluluğu ayrıca doğrulanmalıdır; bu oturumda kullanılan çiftin her HG633 varyantına uygun olduğu iddia edilmez.

```sh
echo 1 > /sys/module/hg633_data_ubi/parameters/main_access
echo 1 > /sys/module/hg633_data_ubi/parameters/main_write_enable
./hg633-main-flash --write boot /tmp/HG633-clean-MAIN-boot.bin
```

`MAIN_PROGRAM_AND_FULL_PAGE_READBACK_PASSED` görülünce:

```sh
./hg633-main-flash --write tag /tmp/HG633-clean-MAIN-tag.bin
```

Yine `MAIN_PROGRAM_AND_FULL_PAGE_READBACK_PASSED` görülünce:

```sh
echo 0 > /sys/module/hg633_data_ubi/parameters/main_write_enable
sync
reboot -f
```

İki yazmanın da başarı mesajı gerekir. `STOP`, erase/program/readback hatası varsa yeniden başlatma veya diğer yazma komutuyla devam etmeyin.

## 9. MAIN'den açılışı seç — `hi #`

Yeniden başlatırken **Ctrl+C** ile Hi-Boot'u durdurun:

```text
ccs 0
rcs
```

Beklenen çıktı:

```text
GET UPG FLAG:   MAINSS
```

Ardından:

```text
reset
```

`saveenv` gerekmez. Açılışta **`Boot from main system ...`** yazmalıdır. `ccs 1` SLAVE seçer; kurduğumuz sistemi açmak için `ccs 0` kullanılır.

## 10. İlk kullanım

PC Ethernet ayarını otomatik IP/DHCP'ye döndürün. Arayüz: **http://192.168.50.1**.

- Yönetici parolanızı belirleyin.
- WAN başlangıçta kapalıdır; PPPoE, VLAN ve özel DNS temizdir. Kendi bağlantınızı yapılandırın.
- Zapret, SQM ve DoH başlangıçta kapalıdır. SNR Auto'dur.
- RF/etiket Wi-Fi parolası hedef cihazdan ilk açılışta alınır; başka kartın kişisel RF dosyaları kitte bulunmaz. Bu yeni karttaki sonucu ilk açılışta ayrıca doğrulayın.
- Stok Huawei açılırsa kurulum tamamlandı sayılmaz: `rcs` seçimini ve UART'taki MAIN açılış/hata satırlarını inceleyin. DATA'yı yeniden silmeyin.

## Karşılaşılan hatalar

| Çıktı | Yapılacak işlem |
| --- | --- |
| TFTP `bytes transferred=512 file size =0` | Tftpd64 4.74, doğru klasör ve `192.168.0.10` seçimiyle tam aktarımı tekrar yapın. |
| `can't create .../enable_write: Permission denied` | Parametre salt okunurdur. `cat` ile okuyun; `1` ise yazma zaten açıktır. |
| initializer sessizce döndü, `EXIT=1` | Başarı değildir. Bu oturumda neden eksik `/dev/mtd0` idi; `mknod /dev/mtd0 c 90 0` ile düzeldi. |
| `mknod: invalid number '/sys/class/mtd/mtd1'` | `root_num=${root_num##*/mtd}` satırı atlanmıştır; 7. adımdaki değişkenleri yeniden yazın. |
| `PREPARED_HG633_DATA_REQUIRED` | Eski betik hazırlanmış DATA bekler; bu manuel kurulumdaki 5–7. adımları kullanın. |
| `Boot from slave system ...` | MAIN yazımı başarılıysa Hi-Boot'ta `ccs 0`, `rcs`, `reset` uygulayın. |

Bu kılavuz kurtarma için stok yedekleri saklar; farklı NAND geometrisi veya başarısız yazım sonrasında otomatik geri yükleme komutu vermez.

Reset: hold 10 to less than 30 seconds, then release. Clean user defaults, no retained passwords/lists/backups; factory Wi-Fi/RF and firmware stay. See [reset details](FACTORY-RESET.md).
