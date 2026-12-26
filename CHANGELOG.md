# Değişiklikler

## r45 — clean-52-candidate-20261227-r45

- **DSL'de VLAN değiştirilemiyordu:** hat bir kez başka VLAN'la (veya boş) kurulduysa yeni VLAN `FAILED_ROLLED_BACK` ile geri alınıyordu ve yeniden başlatmak da çözmüyordu. VLAN artık hat senkronu düşmeden, yeniden başlatmadan değişiyor; bu olmazsa ayar kaydedilir ve sayfa modemi yeniden başlatmayı söyler. WAN hatalarında nedeni de yazıyor.
- **OpenWrt router'dan güncelleme "SENDING" adımında takılabiliyordu:** modem açıldıktan sonra şifreli DNS veya güncelleme kontrolü çalışmadıysa imza denetimi rastgelelik bekleyip hiç bitmiyordu. Modem artık önce entropi servisini başlatır.

## r44 — clean-52-candidate-20261226-r44

- **SSH, güncel istemcilerle ek ayar gerekmeden çalışır:** sunucu Dropbear 0.53.1'den 2026.95'e geçti. Eskisi yalnız SHA-1'li algoritmalar sunduğu için güncel OpenSSH "No matching algo kex / hostkey" ile bağlanamıyordu. Modemin SSH kimliği (parmak izi) değişmez. SHA-1 kaldırıldı; çok eski SSH programları güncellenmelidir.
- **Administration sayfasından eklenen SSH anahtarları çalışmıyordu:** sayfa `/etc/dropbear/authorized_keys` dosyasına yazıyor, sunucu `/root/.ssh` altına bakıyordu. Düzeltildi. Sayfa artık yalnız RSA değil, Ed25519 anahtarlarını da kabul eder.
- **DSL SNR hedefi artık geri alınmaz:** PPPoE modunda da hedef önce kaydedilir. İnternet testi ve eski hedefe (Auto) otomatik dönüş kaldırıldı; hat 120 saniyede senkron olmazsa yalnız uyarı gösterilir. DSL kapalıyken de kaydedilebilir.
- **IPv6 (WAN6) açıkken "Restart" ve SNR değişikliği PPPoE'yi yeniden başlatmıyordu:** ayarlar aynı olduğu için erken çıkıyordu; SNR değişikliği bu yüzden başarısız sayılıp geri alınıyordu. Düzeltildi.
- **DSL sayfası, SNR neden hep 8 dB:** DSL işlemcisi düşük hedeflerde SNR payını hep 8 dB civarında bildiriyor. Satır artık bildirilen değerin yanında seçilen hedefi de gösterir ("8.0 (DSL işlemcisinin bildirdiği), Seçilen hedef: 3"); sayfa son değişiklikten önceki/sonraki indirme senkron hızını gösterir.

## Kaynaktan derleme (r43 sonrası, firmware değişmedi)

- **Depo klonlanıp derlenebiliyor:** `tools/fetch-inputs.py` ve `tools/build.py` ile. Değişmemiş kaynakla çıktı yayınlanmış r43 ile bayt bayt aynı.
- **Çekirdek:** `kernel/overlay` #49'dan çalışan #52'ye güncellendi; depoda eksik olan `lib/Kconfig.rescue-vendor` ve modül kaynakları eklendi. `tools/build-kernel.py`, paket deposunda yayınlanmış Huawei GPL kaynağından uImage, MAIN açılış dosyaları ve modülleri üretir.
- **Eksik kaynaklar:** `hg633-sha256` ve iptables eklentileri. Kapalı sürücülerin sınırları `docs/BUILD.md` içinde.
- `main/required-local-files.json`: beş eski hash yayınlanan dosyalara göre düzeltildi.

## r43 — clean-52-candidate-20261224-r43

- **Fabrika ayarı:** Eklentilerin bıraktığı boş kısayollar (ör. `/usr/bin/htop`) ve boş eklenti klasörleri de silinir.

## Eklentiler (r42 sonrası)

- **htop:** Software sayfasından kurulunca `htop` komutu ancak yeniden başlatmadan sonra oluşuyordu; artık kurulumdan sonra açılan ilk sayfayla oluşur. Firmware gerekmez.

## r42 — clean-52-candidate-20261223-r42

- **Şifreli DNS + NextDNS: tek entropi servisi:** DoH yalnız kendi başlattığı `hg633-haveged` kopyasını tanıyordu; NextDNS çalışırken DoH açılınca ya da Software sayfası kullanılınca ikinci kopya kalıyordu (~3 MB RAM). Artık çalışan kopya paylaşılır; sahibi durursa DoH, çözücüyü yeniden kurmadan kendi kopyasını başlatır.
- **htop eklentisi (`hg633-addon-htop`, `v3-ipv6-52-extra`, r32+; firmware gerekmez):** SSH veya seri konsolda `htop` yazarak işlemleri, CPU ve bellek kullanımını gösterir. htop 3.5.3, kaynaktan statik derleme (446 KB); arka planda çalışan bir şey yok, web sayfası yok.
- **DSL sayfası, son 24 saatin CRC sayısı:** senkrondan beri toplam (r40) uzun süren hatlarda büyüdüğü için hattın durumu anlaşılmıyordu. Artık son 24 saatin CRC sayısı ve saatlik ortalaması da gösterilir. Hat 24 saatten yenidir ya da kayıt yeni başladıysa satır gerçek süreyi yazar (ör. "son 3 saat"). Bunun için modem sayaçları saatte bir okur; kayıt RAM'dedir, yeniden başlatmada silinir.

## r41 — clean-52-candidate-20261223-r41

- **Wake on LAN eklentisi (`hg633-addon-wol`, `v3-ipv6-52-extra`, r32+; firmware gerekmez):** ev ağındaki bir cihazı uyandırma paketiyle açar. Topluluk sürümünün yeniden yazımı: orijinal, paketi arayüze bağlanmamış soketten gönderiyordu; 255.255.255.255 varsayılan rotayı izlediği için paket WAN'a çıkıyor, varsayılan rota yokken (DSL köprü modu) "Network is unreachable" ile gönderilemiyordu. Soket artık `br-lan`'a bağlı. Kapalı cihaz ARP tablosundan düştüğü için listeye DHCP kiralamaları ve adla kaydedilen cihazlar eklendi. Services > Wake on LAN.
- **Reklam engelleyici: süzülmeyecek cihazlar:** IPv4 adresi yazılan cihazlar engellemeden etkilenmez (topluluk katkısı). Katkıdaki sürüm adres başına iki kural yazıp bir kural beklediği için iptables zincirini her 10 saniyede bir silip yeniden kuruyordu; düzeltildi. Eklenti paketiyle gelir.
- **USB depolama, bağlanamayan disk:** sayfa artık nedenini yazar (NTFS, exFAT, ext4, BitLocker, HFS+ desteklenmiyor / dosya sistemi bozuk); önce yalnız "CHECK_LOG" yazıyor ve aynı anda "disk bağlı değil" diyordu. Eklenti paketiyle gelir.
- **USB bağlama (firmware ile gelir):** `/mnt/hg633-usb` klasöründe disk yokken yazılmış dosya kaldıysa disk hiç bağlanmıyordu; artık üzerine bağlanır (dosyalar silinmez, disk çıkana kadar görünmez). Kullanımdayken (swap, açık dosya) çekilen diskin eski bağlantısı kalıyor, geri takılan disk ana yola bağlanamıyordu; artık eski bağlantı ayrılır. Diskte swap açıksa önce swap kapatılır ve disk geri gelince yeniden açılır; swap'ta veri varsa bağlantı ayrılmaz. `/tmp/hg633-usb/mount.log` 16 KB ile sınırlandı (bağlanamayan disk takılıyken 30 saniyede bir büyüyordu).

## r40 — clean-52-candidate-20261216-r40

- **USB depolama eklentisi: takas alanı (swap):** İsteğe bağlı (varsayılan kapalı) "USB diski takas alanı olarak kullan": ilk USB diskte 64/128/256 MB'lık `.hg633-swap` dosyası açılır, RAM dolunca az kullanılan bellek oraya taşınır; 100 MB RAM'de bellek yetmediği için açılırken öldürülen Tailscale gibi eklentiler için. Açılışta ve disk yeniden takıldığında kendiliğinden açılır (swap açıkken küçük bir kabuk döngüsü diski bekler), Güvenli çıkar'dan önce kapanır; dosya, dosya yöneticisinde ve paylaşımda görünmez. FAT32, ext2, ext3. Bu çekirdekte zram/zswap yok; USB portu 2.0. Eklenti paketiyle gelir (firmware gerekmez).
- **DSL hata sayaçları her gün sıfırlanıyordu:** DSL işlemcisi "ShowTime" sayaçlarını (CRC, FEC, ES) hat kopmadan senkronun her 24 saatinde sıfırlıyor (canlı VDSL2 hattında doğrulandı: senkron süresi 345 600 sn'yi geçince sayaçlar 0'a düştü, hat ShowTime'da kaldı). Sayfa bir gün 280, ertesi gün 11 hata gösteriyordu. Modem artık her okumada düşüşü ekleyip senkronun başından beri toplamı gösteriyor ("CRC hataları (senkrondan beri)"); sayfa açık değilken de her sıfırlamadan önceki 10 dakikada bir kez okunur (`hg633-time`). "Senkrondan beri sayım: Kısmi" ilk okuma senkronun ilk gününden sonra yapıldıysa veya bir sıfırlama kaçırıldıysa görünür. Yeni senkron ve yeniden başlatma sayımı sıfırlar. Test: `tests/dsl/display-fixtures.lua`.

## r39 — clean-52-candidate-20261216-r39

- **Koyu temada eklenti sayfaları okunmuyordu:** Ev ağı paneli, Reklam engelleyici ve Tailscale kartları sabit beyaz arka planla çiziliyordu; koyu temada açık renkli yazılar beyaz kartta kayboluyordu. Kartlar, tablolar, etiketler, grafik ızgarası ve durum rengi artık temanın renklerini kullanıyor (açık tema değişmedi). Eklenti paketleriyle gelir.
- **Koyu temada güncelleme bandı:** "Firmware/Paket güncellemesi var" bandı koyu temada da açık yeşil kalıyordu; artık koyu temaya uygun (`dark.css`, firmware ile gelir).
- **Koyu temada düğmeler ve grafikler:** Arayüzler sayfasındaki Düzenle / Yeniden başlat düğmeleri ve WAN DNS "+" düğmesi açık turkuaz zemin üzerinde beyaz yazıyla okunmuyordu; koyu temanın düğme rengini alıyor. Canlı grafikler (Yük, Trafik, Bağlantılar) koyu temada beyaz kutu olarak çıkıyordu; koyulaştırıldı.
- **Gecikme Haritası:** "Probe Servisini Başlat" düğmesi açık yeşil üzerinde beyaz yazıyla okunmuyordu (iki temada da); koyu yeşil.

## r38 — clean-52-candidate-20261215-r38

- **Reklam engelleyici eklentisi (`hg633-addon-adblock`, `v3-ipv6-52-extra`, r32+; firmware gerekmez):** LAN cihazlarının modeme giden DNS sorgularında listedeki alan adlarını ve alt alan adlarını NXDOMAIN ile engeller; diğer sorgular değişmeden modemin DNS'ine (dnsmasq, DoH, NextDNS) gider. dnsmasq 2.55 büyük listelerde alt alan adı eşleştiremediği için küçük bir C DNS süzgeci (`hg633-adblockd`, ~50 KB statik; HaGeZi Light 91 000 alan adıyla ~3 MB RAM) kullanılır. Yönlendirme (nat `HG633_ADBLOCK`, DNAT; bu iptables'ta REDIRECT yok) yalnız süzgeç sağlık sorgusunu yanıtlarken açık kalır; yanıt yoksa DNS doğrudan modeme gider. Listeler: HaGeZi Light (varsayılan), HaGeZi Normal, OISD Small, StevenBlack, AdAway; günlük HTTPS indirme (eklentideki statik curl), derlenmiş liste `/etc/hg633-addon-adblock`'ta (açılışta indirmeden çalışır). İzin/engel listeleri ayarlarda (yedeğe girer). DoH yönlendirmesi açıkken başka DNS sunucusu kullanan cihazlar da süzülür. Süzülmeyenler: IPv6 ve TCP DNS, misafir Wi-Fi. Services > Ad blocker; Türkçe sözlük `tools/i18n/addons/adblock_tr.py`.
- **"Değişiklikleri at" uygulama sürerken ham hata veriyordu:** 5 GHz DFS kanalında (ör. 124) radar taraması 10 dakikaya kadar sürer; başka bir sayfadan açılan değişiklik penceresi bunu bilmediği için düğmeler açık kalıyor ve Lua dosya yollu bir hata çıkıyordu. Pencere artık sürmekte olan uygulamayı gösterip düğmeleri kapatır; hata metinleri dosya yolsuz gelir. Uygulamayı başlatan sayfa kapanırsa kalan kilit (2 dk hareketsiz ve sürmekte olan ağ/Wi-Fi/SNR işlemi yoksa) "Değişiklikleri at" ile temizlenir.
- **DSL çalışma klasörleri etiketlendi:** `/tmp/hg633-dsl-test` ve `/tmp/hg633-dsl-field` adlarına rağmen test artığı değil, DSL araçlarının RAM kopyası (USB saha testi aracından kalma adlar; `prepare.sh` güncellemeyle değiştirilemediği için ad korunuyor). DSL durum toplayıcısı ikisine de "silme" açıklaması yazan bir `README` koyuyor; kod ve `docs/DSL-WAN.md` açıklandı.
- **Saat servisi günlüğü RAM'i dolduruyordu:** modemin interneti yokken (DSL köprü modu) ntpd her saniye "Network is unreachable" yazıyor ve `/tmp/hg633-time/ntp.log` sınırsız büyüyordu (günde ~1,4 MB; 24 MB'lık `/tmp` yaklaşık 10 günde dolar). ntpd artık ekleme kipinde başlıyor ve günlük 64 KB'ı geçince son 16 KB'a kırpılıyor. Okan'ın köprü modundaki r34 modeminde 4,4 günde 4,9 MB olmuştu.
- **Reklam engelleyici, kurulumdan sonra:** System > Software'den kaldırıp yeniden kurunca ya da güncelleyince (eklentiler yalnız açılışta başlar) ayarı açık engelleyici sayfa açıldığında kendiliğinden başlar.
- **Gecikme Haritası 3.2.0 (`hg633-gecikme-haritasi`, `v3-ipv6-52-addons`):** topluluk sürümündeki hat / PPPoE telemetrisi kartı bu cihaza göre yeniden yazıldı (ubus, iproute2, logread yok): WAN IP varsayılan rotadan, PPPoE oturum numarası `/proc/net/pppoe`'dan bayt sırası düzeltilerek (topluluk sürümü ters gösteriyordu), oturum süresi yeni oturumda sıfırlanır (pppd `persist` ile aynı süreçte yeniden bağlandığı için süreç yaşı yanlış veriyordu). Telemetri yalnız isteğe bağlı probe servisi açıkken toplanır ve gönderilir; probe uyarısı gönderilen ek alanları (WAN IP, oturum numarası ve süresi, erişim yoğunlaştırıcısı MAC) yazar. İlk hop tespitinde cihazda olmayan `ip` yerine `ifconfig`.
- **Basit eklentilerde derlenmiş dosya:** `addon.json` `binaries` (yalnız `usr/libexec/<id>/`, en fazla 4 dosya, 2 MB), tarif eklenti klasöründe `BUILD.md`.
- Menüde "Ad blocker" Türkçesi çekirdek sözlüğe eklendi (firmware ile gelir; önceki sürümlerde menü adı İngilizce kalır, sayfa Türkçe).

## r37 — clean-52-candidate-20261215-r37

- **Genel bakış, DSL köprü modu:** Internet kartı köprü modunda protokolü "DSL bridge", aygıtı `DSL (VLAN n) → LAN4`, rozeti "Bridged"/"Starting bridge"/"Disabled" gösterir; IPv4 adresi ve DNS "On the router behind the modem" olur (önce "Unknown", "Waiting for lease" ve "DoH (…, reconnecting)" yazıyordu).
- **Tailscale eklentisi (`hg633-tailscale`, `v3-ipv6-52-addons`):** Tailscale 1.106.6, cihaza göre kaynaktan derlendi (`components/addons/TAILSCALE-BUILD.md`; yeni Go yaması `go-accept4-arm.patch`: 2.6.30 ARM çekirdeğinde `accept4` yok). TUN sürücüsü olmadığı için kullanıcı alanı ağıyla çalışır: modeme Tailscale adresinden erişim, LAN'ı alt ağ yolu olarak paylaşma ve çıkış düğümü. Services > Tailscale: aç/kapat, cihaz adı, giriş bağlantısı veya kaydedilmeyen auth key, çıkış, tailnet cihaz listesi. Yerleşik eklenti olduğu için indirici (`software-fetch.c` names[]) yeniden derlendi; r37 öncesi cihazlar bu eklentiyi indiremez.
- **Yeni eklentiler (`v3-ipv6-52-extra`):** `hg633-addon-led-effects` (ön panel LED efektleri) ve `hg633-addon-home-panel` (Ev ağı paneli: istemciler, internet engelleme, trafik geçmişi, Wi-Fi, portlar). Topluluk paketlerinin yeniden yazımı; ayrıntı `components/addons/README.md`. Firmware değişikliği gerektirmez (r32+).

## r36 — clean-52-candidate-20261213-r36

- **OpenWrt yardımcısı API'si 2 (luci-app-hg633 1.1.0 için):** `status` artık `api: 2`, `features` ve `kernel` döndürür. Yeni uçlar: `snr` (SNR eğitim hedefinin durumu; `?target=N` ile hemen uygular), `events` (WAN/DSL olay kaydının son 200 satırı), `reboot`, `dslreset` (DSL hattını yeniden senkronlar) ve `update`. `update?action=install&port=N` ile modem, isteği yapan router'dan `channel.json`, `channel.sig` ve paketi indirir; kanal imzasını, daha yeni sürümü, çekirdeği, boyutu ve SHA256'yı kendisi doğrular, sonra firmware sayfasındaki **Install update** gibi kurar. Köprü modunda modemin interneti olmadığından güncellemeyi router getirir; modem router'dan gelen hiçbir hash'e güvenmez. Uç içindeki hatalar artık HTTP 200 + `{"error":...}` ile döner (uclient-fetch hata durumunda gövdeyi atıyordu). Ayrıntı: `docs/COMPANION-API.md`.

## r35 — clean-52-candidate-20261212-r35

- **OpenWrt yardımcısı API'si (luci-app-hg633 için):** System > Administration > **OpenWrt Companion** sekmesi erişimi açar/kapatır ve 32 karakterlik bir erişim anahtarı üretir (varsayılan kapalı). Modemin arkasındaki OpenWrt router'daki [luci-app-hg633](https://github.com/ozgunokan/luci-app-HG633) bu anahtarla `/cgi-bin/luci/hg633api/status` (sürüm, WAN/köprü durumu, saat, SNR hedefi, DSL tabloları; kimlik bilgisi yok) ve `/cgi-bin/luci/hg633api/time` (NTP yoksa saati ayarlar) adreslerini kullanır. Anahtar Basic auth parolası, Bearer ya da POST form alanı olarak gelir; anahtarsız istek 401, yanlış anahtar ve adres satırındaki anahtar 403 alır. LuCI yönetim sayfaları yine oturum ister. Ayrıntı: `docs/COMPANION-API.md`.
- **Açılış saati kaydı:** `last-good-epoch` en fazla 15 dakikada bir yazılır (saat her ayarlandığında flash'a yazılmaz); System Log satırı saati kimin ayarladığını yazar.

## r34 — clean-52-candidate-20261211-r34 (yayınlanmadı; değişiklikleri r35'te)

- **DSL köprü modunda SNR (eğitim payı) ayarı:** önceden yalnız modemin kendi PPPoE profilinde değiştirilebiliyordu. Köprü modunda hedef doğrudan kaydedilir ve hat yeni hedefle yeniden senkronlanır; trafik kontrolü, Keep/Revert onayı ve otomatik geri dönüş yoktur (PPP oturumu alttaki yönlendiricide). Senkron 120 saniyede gelmezse hedef yine kayıtlı kalır. PPPoE profilindeki davranış (İnternet doğrulaması ve geri dönüş) değişmedi.
- **NTP yokken saat tarayıcıdan:** köprü modunda modemin kendi interneti olmadığından NTP hiç senkronlanmıyor, saat son kayıtlı değerde (fabrika ayarından sonra 2010) kalıyordu. Bu açılışta NTP ya da tarayıcı saati alınmadıysa, oturum açılmış herhangi bir sayfa tarayıcının saatini bir kez gönderir; olay kaydındaki bu açılışın "(clock not synced)" satırları düzeltilir ve System Log'a bir satır yazılır. NTP sonradan erişilebilirse saati yine NTP yönetir.
- **DSL köprüsünden çıkış ve LAN3 geri alma takılıyordu:** köprü LAN4/DSL için CPU'ya iletim kuralı ekliyor, çıkarken bunları `local_cpu_delete` ile siliyordu; ancak bu komut tanımı hiçbir sürümde cihaza konmamıştı (`invalid filepath`). Köprüden PPPoE'ye dönüş "DSL bridge CFE command failed" ile yarıda kalıyordu. Tanım artık gerektiğinde `/v/cli/hg633/` altına yazılıyor (SDK `hi_kernel_sdk_iflow_deletecmd`); test cihazında kural ekleme/silme ve numaranın yeniden kullanılması doğrulandı. Gerçek DSL köprüsünden çıkış henüz denenmedi.
- **Köprü modunda LAN4'ten modem arayüzüne erişim (yönetim VLAN'ı):** WAN sayfasında DSL köprüsü seçiliyken "Management access from LAN4" açılabilir (varsayılan kapalı, VLAN ID 4000). Bu VLAN ile etiketli çerçeveler normal HG633 LAN'ına katılır; alttaki yönlendirici aynı kablo üzerinden web/SSH'a 192.168.50.1 ile ulaşır, etiketsiz LAN4 trafiği DSL köprüsünde kalır. Alttaki yönlendiricide WAN portu üzerinde bu VLAN'ı ağ geçidi olmadan sabit adresle (ya da varsayılan rota ve DNS kapalı DHCP ile) açın. Test cihazında DSL yerine LAN1 kullanılarak gerçek köprüyle denendi (PC VLAN 4000: ping, SSH, web; köprü açma/kapama temiz). Gerçek DSL hattında denenmedi.

## r33 — clean-52-candidate-20261210-r33

- **Zapret açılmıyordu (r28–r32 firmware güncellemesiyle kurulan cihazlar):** firmware güncelleyicisi `/opt/zapret/nfq/nfqws`'u çalıştırma izni olmadan (0644) yazıyor; cihazdaki korumalı doğrulayıcı bu yol için 0755'e izin vermediğinden paketten düzeltilemiyor. Zapret açılırken deneme çalıştırması `Permission denied` alıyor, sayfa "nfqws rejected this strategy" deyip ayarı geri alıyordu. `hg633zapret` artık denemeden ve başlatmadan önce izni geri veriyor.

## r32 — clean-52-candidate-20261210-r32

- Software sayfası: kurulu bir HG633 paketinin veya eklentinin doğrulanmış listelerde daha yeni sürümü varsa üstte "Updates available" kutusu, satırında **Update** bağlantısı ve "kurulu → yeni" sürüm gösterilir; birden fazlaysa **Update all**. Önceden yalnız soluk "Installed" yazıyordu, güncelleme ancak paket adını elle yazınca oluyordu.
- Sürümler okunur gösterilir: `1.1796844731.b3c882e79db8` yerine `2026-12-09 22:32 (b3c882e)` (tam sürüm üzerine gelince görünür). Katalogdaki sürüm biçimi değişmedi; eski cihazlar etkilenmez.
- Firmware güncellemesiyle dosyaları zaten yenilenen ana paketler güncelleme olarak gösterilmez ve "Update all" onları yeniden indirmez (kurulu firmware'in dosya listesiyle karşılaştırılır); listede firmware'in getirdiği sürüm görünür.
- Günlük çevrimiçi kontrol (saat ayarlandıktan sonra 24 saatte bir) artık paket listelerini de yeniler; güncellenebilir paket/eklenti varsa her sayfanın üstünde "Package updates available: N" bildirimi çıkar (Software sayfası açıldığında da tazelenir). `/etc/hg633/software-generation` yalnız değişince yazılır.
- İsteğe bağlı **otomatik güncelleme** (System > Software, varsayılan kapalı): "Packages and add-ons" veya "Packages, add-ons and firmware", günde bir kez seçilen saatte. Firmware kipi Firmware updates sayfasındaki Install ile aynı yoldan kurar ve yönlendiriciyi yeniden başlatır (~2 dk kesinti). Sonuçlar System Log'a `hg633-update` etiketiyle yazılır. Ayar saat ayarlarıyla (`/etc/hg633/time-config/time`, `auto_update`/`auto_hour`) saklanır, yedeğe girer; eski firmware bu alanları yok sayar.
- **Firmware gerektirmeyen eklentiler:** `hg633-addon-<ad>` adlı eklentiler ayrı imzalı `v3-ipv6-52-extra` kataloğundan gelir; adları ve bağımlılıkları katalogdan alınır, dosya yolları addan türetilir (LuCI denetleyici/model/görünüm, statik dosyalar, `usr/libexec/<id>/`, `usr/share/hg633-addons/<id>/`), ayarları `/etc/config/<id>` ile yedeğe girer. Yeni böyle bir eklenti firmware ya da indirici değişikliği istemez. İndirici (`hg633-software-fetch`, sha `72580277…`) bu adları ve `extra-catalog` komutunu kabul eder.
- Tanınmayan eklenti artık kataloğu düşürmüyor, atlanıyor; yedekteki bilinmeyen eklenti ayarları da geri yüklemeyi durdurmuyor. (r31 ve öncesi `-addons` kataloğunda tanımadığı eklenti görünce tüm eklenti listesini reddeder; r31'de yayınlanan USB eklentisi r30 ve öncesi cihazların eklenti listesini bu yüzden boşaltmış olabilir.)

## r31 — clean-52-candidate-20261209-r31

- Yeni eklenti **USB storage** (`hg633-usb-storage`, System > Software): USB diskin dosyaları LuCI'den (Services > USB storage) yönetilir: kullanım, güvenli çıkarma, klasör oluşturma, yükleme/indirme, yeniden adlandırma, silme. İsteğe bağlı LAN paylaşımı (port 8000, varsayılan kapalı, yalnız LAN; misafir Wi-Fi ve WAN erişemez; root parolası ister). Firmware'e girmez. Arkadaşın HG633-USB projesinden yeniden yazıldı; /usr'nin USB'ye taşınması (extroot) güncellemeleri bozduğu için alınmadı.
- USB izleyici: cihazda mdev/hotplug olmadığından `/dev/sdX` düğümleri oluşmuyor ve disk bağlanmıyordu (RETRY_PENDING). İzleyici düğümü `/sys/block` bilgisinden kendisi oluşturur.
- Paket indirici yeni eklentiyi kabul eder (eski çekirdekler bu eklentiyi indiremez).
- Misafir Wi-Fi: misafir ağları ana radyonun kipini (802.11n/ac, WMM, toplama) alır; önceden sürücü varsayılanında kalıyor, istemciler eski 54 Mbps a/g ile bağlanıyordu (test: 5 GHz'de 54 → 360 Mbps).
- Kernel Log: sürücülerin satır başı `^M` karakterleri silinir; "Hide known boot messages" yalnız `^M`'den oluşan satırları da gizler.
- WAN/DSL olay kaydı: Ethernet WAN kablosu çıkarılıp takıldığında `wan port up -> down` / `down -> up` yazılır (DHCP kiralaması sürdüğü için önceden iz kalmıyordu); açılış satırında `port=` durumu.
- Cloudflare Tunnel eklentisi: ayar dosyası bozuksa veya başka bir paketin düzenindeyse panel onu varsayılanla değiştirir (eski dosya `/tmp/hg633-cloudflared.invalid`); önceden Save "Saved" deyip hiçbir şey yazmıyordu (eklenti feed'i ile gelir).

## r30 — clean-52-candidate-20261209-r30

- Misafir Wi-Fi: 2,4 GHz ve 5 GHz için ayrı misafir ağları (`br-guest0` 192.168.60.1/25, `br-guest1` 192.168.60.129/25), kendi DHCP/DNS'leri. Misafirler router'a, LAN'a ve IPv6'ya erişemez; DoH, SQM, offload ve Zapret misafir ağlarında da çalışır. Bir misafir ağı açılamazsa ana Wi-Fi etkilenmez, hata sayfada gösterilir.
- WAN IPv6 (WAN6): temiz sürümlerde WAN6 sayfası vardı ama WAN modeli IPv6 içermediği için hep "desteklenmiyor" görünüyordu (r14–r29). İnceleme overlay'i (`tools/ipv6/prepare-integration-overlay.py`) artık derlemede firmware'e giriyor; IPv6 bağlantısı Disabled/Automatic, varsayılan kapalı. Yeni firmware dosyası eklenmedi.
- IPv6: LAN için upstream'in verdiği genel önek ULA'ya tercih edilir. IPv6 hazırlığı/bağlanması başarısız olursa hata WAN6 durumunda gösterilir, IPv6 temizlenir ve IPv4 WAN çalışmaya devam eder (önceden açılışta geçici link-local adresi yüzünden WAN hiç başlamayabiliyordu). Kapat/aç döngüsünde `::1` korunur.
- Zapret: IPv6 kuralları için IPv6 bağlantı takibi (`nf_conntrack_ipv6`) yüklenir; önceden IPv6 açıkken Zapret kuralı reddediliyordu.
- LAN DHCP `dhcp-authoritative`: açılışta donanımın WAN ile LAN'ı ~2 sn köprülediği pencerede başka sunucudan adres alan istemciler hemen düzeltilir.
- Ayar okuma: `hg633lan.uci_all` dosyaları saf Lua ile ayrıştırır (libuci'ye girmez).
- Gecikme Haritası eklentisi: açılışta "can't open … gecikme_haritasi_probe" satırı yazılmaz (eklenti feed'i ile gelir).

## r29 — clean-52-candidate-20261209-r29

- Kernel Log çekirdek mesajlarını saatleriyle gösteriyor (klogd'nin System Log'a kopyaladığı satırlardan; çekirdek tamponunda zaman damgası yok ve geçmişi kısa). System Log yalnız servis mesajlarını gösteriyor; vendor sürücülerin `^M` karakterleri ve boş satırları temizlendi. syslogd çalışmıyorsa Kernel Log eskisi gibi `dmesg` okur.

- Update: oturum süresi dolmuşken yükleme/kurulum yapılırsa "Unexpected token '<' … is not valid JSON" yerine "Oturumunuzun süresi doldu; sayfayı yenileyip yeniden giriş yapın" mesajı gösterilir. (r27 ve öncesindeki Firmware sayfası güncellemeyle değişmez; orada sayfayı yenileyip yeniden giriş yapmak yeterli.)
- Kernel Log: "Hide known boot messages" (varsayılan açık) Wi-Fi sürücüsü, Huawei SDK ve standart çekirdek açılış dökümünü ve VDSL cihazda DSL sürücüsü (tri_ctl), köprü/port açılışı ve HG633 flash modüllerinin satırlarını görünümden gizler (VDSL cihazda 387 satırın 375'i); çekirdek sürümü, açılış sebebi, DSL durum satırları (handshake/training/up/down), port hızı, JFFS2 CRC bildirimleri ve bilinmeyen satırlar görünür kalır. Satırlar logdan ve indirilen dosyadan silinmez. Renklendirme satırın gerçek seviyesine göre (yalnız kelimeye göre değil).
- Açılış saati: kartta pilli saat yok; açılışta son kaydedilen saat geri yüklenir. Bu saat 6 saatte bir kaydediliyordu, açılış logları saatlerce geride başlıyordu. Artık 15 dakikada bir kaydediliyor (test: 3 saat yerine 2,5 dk fark). NTP ilk senkronda System Log'a "Clock synchronized by NTP (moved +N s)" yazar. WAN/DSL olay kaydında senkrondan önce yazılan satırlar "(clock not synced)" işaretiyle yazılır ve senkronda açılıştan geçen süreye göre gerçek saatle düzeltilir.

## r28 — clean-52-candidate-20261208-r28

- Ayar okumaları: 2011 `uci.so` her cursor okumasında C belleği sızdırıyordu. `hg633lan.uci_all()` dosya değişmedikçe ayrıştırılmış kopyayı veriyor; servislerin belleği sabit kalıyor.
- WAN ayarları: tek DNS kutusu, "+" düğmesiyle ikinci kutu.
- NextDNS eklentisi: SERVFAIL, REFUSED ve zaman aşımı sağlıksız sayılıyor.
- `xt_TCPMSS`: veri taşıyan SYN paketleri "bad length" ile düşürülmüyor (upstream 3.x davranışı).
- WAN/DSL durum değişiklikleri `/etc/hg633/wan-events/log` dosyasında kalıcı, System Log'un başında gösteriliyor. DSL bridge modunda Internet LED'i senkron + bridge açıkken yanıyor.
- Log temizliği: vendor sürücüler (Huawei SDK, Realtek, PHY) mesajlarını seviyesiz yazdığı için hepsi `warn` görünüyordu; açılışta varsayılan printk seviyesi 6 (info) yapılıyor. Kernel #52'de kalmış RXTRACE izinin (açılışta 2×192 paket başlığı, IP'ler dahil) bütçe sayaçları sürücüler yüklenmeden `/dev/kmem` ile sıfırlanıyor; yalnız tam #52 derlemesinde ve okunan değer 0..192 iken. Kernel yeniden derlenmiyor. dnsmasq `log-dhcp` kaldırıldı (istemci başına seçenek dökümü).
- Çevrimiçi firmware güncellemesi: cihaz günde bir kez (saat senkronundan sonra; hata olursa 1 saat sonra) HG633-Packages deposundaki imzalı `firmware/channel.json` dosyasını okur. Yeni sürüm varsa Overview'da ve System > Firmware updates sayfasında bildirir. "Install update" düğmesi paketi GitHub sürümünden indirir, imzalı kanaldaki SHA-256 ve boyutla doğrular, mevcut güncelleme akışıyla kurar ve yeniden başlatır; başka onay istenmez. Kanal yalnız cihazdaki feed anahtarıyla imzalıysa kabul edilir; paket cihazın tam `/proc/version` değerine göre seçilir.
- `hg633-software-fetch`: `firmware-channel` ve `firmware` kipleri (yalnız sabit depo adresleri, düz dosya/etiket adları, 4.3–12.8 MB `.bin`, 15 dk zaman aşımı). Yeni ikili sha256 `a60d0eb7…d70d`, 1.059.168 bayt (musl-gcc).
- Kanalı yayınlama: `tools/publish-firmware-channel.py` (sürüm paketlerinin başlıklarından kanal dosyasını yazar, imzalar ve doğrular; push etmez).

## 2026-11-28 — clean-52-candidate-20261128-r27

- Arayüz dili: System > System > Language & Theme altında English / Türkçe (`/etc/hg633/lang-config/lang`, varsayılan English). Sayfalar İngilizce yazılı kalır; `changes.js` içindeki çevirmen görünen metni `i18n-tr.js` sözlüğünden (yaklaşık 1000 metin ve 30 kalıp) çevirir, sonradan eklenen metni, sunucu mesajlarını ve alert/confirm pencerelerini de kapsar. Giriş alanları, loglar ve kod çevrilmez. Sözlük kaynağı `tools/i18n/`.
- Eklentiler sözlüklerini kendi sayfalarında taşır: NextDNS ve Cloudflare Tunnel İngilizceye çevrildi (+Türkçe sözlük), Gecikme Haritası Türkçe kaldı (+İngilizce sözlük, canlı terminal satır satır).
- DSL: Interfaces > Restart hattı yeniden senkronlar (`hg633dslwan.line_reset`, `program(c,{retrain=true})`). DSL bridge ile PPPoE arasındaki geçişte de hat yeniden senkronlanır; senkron kesilmediği için operatör bridge modundaki router'ın PPPoE oturumunu/MAC'ini tutuyor ve cihazın kendi PPPoE'si yeniden başlatmaya kadar bağlanmıyordu.
- İki dilde tüm sayfalar tarandı (35 sayfa, hata yok); çevrilmemiş metinler `?i18n-collect=1` ile toplanıp sözlüğe eklendi.

## 2026-11-28 — clean-52-candidate-20261128-r26

- Yeni isteğe bağlı eklenti `hg633-cloudflared` (Cloudflare Tunnel). Topluluk paketi (cloudflared 2022.11.0) bu cihazda çalışmıyordu: start/stop betikleri bozuktu, `luci.jsonc`/`curl` yoktu. cloudflared 2026.11.2 kaynaktan derlendi: FPU'suz ARMv7 için GOARM=5, 2.6.30 çekirdeği için Go çalışma zamanında `epoll_pwait` -> `epoll_wait`, QUIC (`recvmmsg`) olmadığı için yalnız HTTP/2 (`components/addons/CLOUDFLARED-BUILD.md`).
- Eklenti root parolası yokken başlamaz, token LuCI'ye geri gönderilmez, ayarları yedeğe girer. Ev cihazında 4 bağlantı, yaklaşık 8.5 MB özel bellek + 11.8 MB program sayfası ölçüldü.
- `hg633-software-fetch`: yeni eklenti adı ve 16 MiB'e kadar paket; `hg633addons.lua`: eklenti başına boyut sınırı.

## 2026-11-28 — clean-52-candidate-20261128-r25

- Firewall sayfası: r20'den kalan "Save & apply starts a 120-second trial. Confirm to keep changes…" yazısı güncel davranışa göre değiştirildi.

## 2026-11-27 — clean-52-candidate-20261127-r24

- `hg633upgradejson.lua` yolunda "upgrade" geçtiği için firmware güncellemeleri bu dosyayı hiç değiştirmiyor. 24 Kasım'dan önce kurulan cihazlarda okuyucu yalnız ASCII kabul ediyordu: Türkçe karakterli ayar yedeği "Invalid JSON string" ile reddediliyor, NextDNS kaydı "Gecersiz veri" veriyordu. Okuyucunun güncellenebilir kopyası `luci.model.hg633jsonlib` eklendi; güncellenebilir tüm modüller onu kullanıyor. Eklentiler yeni modül yoksa eskisine düşüyor.
- Eski okuyucu ev cihazında taklit edilerek iki hata tekrarlandı, düzeltmeyle ikisinin de geçtiği doğrulandı.

## 2026-11-27 — clean-52-candidate-20261127-r23

- Tüm LuCI sayfaları başsız tarayıcıyla (`tools/test/luci-crawl.py`) hem evdeki hem DSL'li cihazda tarandı; sekmeler tıklandı, eklenti sayfaları kurulu hâlde denendi.
- Realtime Load: stok Backfire betiğindeki tanımsız `update_graph` çağrısı ve boş veri hatası giderildi; 15 dakikalık anlık değer 15 dakikalık veriden okunuyor.
- Realtime Traffic: HG633 çekirdeği /proc/net/dev'e fazladan RX "broadcast" sütunu ekliyor; luci-bwc gönderilen baytı 0 okuyordu. Denetleyici satırları düzeltiyor. Sekmelerde yalnız açık arayüzler (wds/kapalı SSID/tunl0 yok).
- Realtime Connections: conntrack sayaçları kapalıyken Transfer sütunu gizleniyor.
- Backup / Restore: kalıcı COMMITTED durumu her açılışta "Settings confirmed." gösteriyordu; not yalnızca sayfada durum değişince çıkıyor. Sıfırlama metin kutusu hizalandı.
- NextDNS eklentisi: ilk durum yanıtı gelmeden eklenen profil/cihaz silinmiyor.

## 2026-11-27 — clean-52-candidate-20261127-r22

- Storage kartı: düğme betiği sayfa betiğinin kapsamı dışına eklenmişti, `el` tanımsız olduğu için kart gizli kalıyordu. Betik sayfa kapsamına taşındı. Sayfa betiği bir DOM taklidiyle çalıştırılıp kartın ve düğmenin göründüğü doğrulandı.

## 2026-11-27 — clean-52-candidate-20261127-r21

- Depolama genişletme (`docs/STORAGE-EXPANSION.md`): genişletmeyi bilen `hg633_data_ubi.ko`, `hg633-ext-erase`, `hg633-ubi-grow`, geri dönüşlü `storage-prepare.sh`, iki DATA boyutunu kabul eden `hg633_factory_ro.ko`, Firmware updates sayfasında Storage kartı ve genişletilmiş cihazda r21 öncesi firmware reddi. Aynı #52 kernel; yalnız initramfs değişti.
- Evdeki cihazda: standart açılış, SLAVE silme/doğrulama (640 blok), 106 MB kök, UBI yeniden bağlama ve eski firmware reddi denendi.

## 2026-11-27 — clean-52-candidate-20261127-r20

- İkinci onay kaldırıldı: `hg633-admin`, `hg633-doh`, `hg633-firewall-apply`, `hg633-lan-apply`, `hg633-wan-apply`, `hg633-wifi-apply` uygulama başarılı olunca onay dosyasını kendileri yazar; `hg633settings.bootrecover` geri yüklenen ayarları yeniden başlatmadan sonra kendisi onaylar. Uygulama başarısız olursa (sürücü reddi, DFS, komut hatası) eski ayara dönüş aynen çalışır; yalnız tarayıcıdan onay gelmemesi artık geri dönüş sebebi değildir. Arayüz metinlerinden "onaylamazsanız geri döner" ifadeleri çıkarıldı.
- Evdeki cihazda: güvenlik duvarı ve Wi-Fi uygulaması tarayıcı onayı olmadan COMMITTED oldu; yedekten geri yükleme yeniden başlatmadan sonra kendiliğinden COMMITTED oldu; internet her adımda çalıştı. NextDNS kaydı Türkçe karakterli profil/istemci adlarıyla (ı, İ, ü, ş, Ç, Ğ) web uç noktası üzerinden sorunsuz kaydedildi.

## 2026-11-27 — clean-52-candidate-20261127-r19

r18 yayın sırasında durduruldu; düzeltmeleri bu sürümde.

- Firmware güncellemesi arka planda hazırlanır: `hg633_fwprepare` yüklemeyi `/tmp/hg633-fwprep` altına alır, `prepare`'i HUP'a bağışık ayrı bir işlemde çalıştırır, sayfa `hg633_fwprepare_status` ile bekler. İşlem ölürse durum FAILED olur ve kilit bırakılır. Korumalı denetleyiciler değişmediği için iptal/kurulum aynı `hg633_firmware_action` ile devam eder (sahip kaydı aynı).
- `hg633-settings --boot-recover` her açılışta, bekleyen güncelleme yoksa yarım kalmış `staging` klasörünü siler.
- Yer koruması: `hg633updatefinish.UPDATE_RESERVE` (~13,3 MB) ve `update_free` (boş yer + silinebilir `staging`/`previous`). Software yeni bir eklentiyi bu sınırın altına düşürecekse kurmaz; Software sayfası sınırın altında uyarı gösterir; hata metinlerinden Lua yolları atılır.
- Evdeki cihazda: HTTP yüklemesi 4 sn'de döndü, hazırlık arka planda ~30 sn'de bitti ve iptal edildi; hazırlık işlemi öldürülünce durum FAILED oldu, kilit kalktı, kalan 4 MB `staging` sonraki açılışta silindi; flash doldurulunca Gecikme Haritası kurulumu reddedildi ve Software sayfası uyarı gösterdi.

## 2026-11-27 — clean-52-candidate-20261127-r18 (yayınlanmadı, r19'a dahil)

- Firmware güncellemesinde yer sorunu: `hg633firmware.prepare` yeni ve mevcut MAIN imajları ile değişen dosyalar için ~13 MB boş yer ister; bir önceki güncellemenin kurtarma kopyası (`firmware-update/previous`, ~4,3 MB) hiç silinmediği için eklentiler ve Software kopyalarıyla birlikte cihazlar bu sınırın altına düşüyordu. Güncelleyici dosyaları kendini güncelleyemediğinden düzeltme `hg633fwreset.lua` içindeki yeni `hg633_fwspace` uç noktasında: yüklemeden önce, bekleyen güncelleme ve kilit yoksa yarıda kalmış hazırlığın `staging` klasörü her zaman, en kötü durum için yer yoksa `previous` de silinir (bir kullanıcı cihazında kesilmiş hazırlık 10 MB `staging` bırakmış, boş yer 7,2 MB'a düşmüştü; `prepare` yeri `staging`'i temizlemeden ölçtüğü için her deneme aynı hatayı veriyordu); en az gereken yer yine yoksa yükleme başlamaz. Sayfa hata metinlerinden Lua yolunu atar.
- Software listesi: `/etc/opkg.conf` içinde `src hg633` olmadığı için opkg `/var/opkg-lists/hg633` dosyasını hiç okumuyor, LuCI yalnız kurulu paketleri gösteriyordu (eklentiler ve ana paket güncellemeleri görünmüyordu). `hg633opkginventory.repair` satırı ekliyor (her Software işleminde, fabrika ayarından sonra da). Evdeki cihazda: fabrika ayarlı cihazda liste 8 paket gösterirken düzeltmeden sonra iki eklenti ve üç güncel ana paket sürümü göründü; NextDNS listeden kurulup kaldırıldı.
- Evdeki cihazda: 11,9 MB boşken r17 dosyasının hazırlanması aynı hatayla durdu; uç nokta eski kopyayı sildi (15,8 MB boş), aynı dosya hazırlandı ve iptal edildi.

## 2026-11-27 — clean-52-candidate-20261127-r17

- Gerçek fabrika ayarı: `hg633pristine.lua`. Firmware, güncellenebilir dosyalarının SHA-256 listesini `usr/share/hg633-routing/factory-files.json` olarak taşır (hiçbir IPK'ya girmez). Software bir ana paketi ilk kez kurmadan/güncellemeden/kaldırmadan önce etkilenen dosyaların firmware kopyası ve paketin opkg kaydı `/usr/share/hg633-pristine` altında saklanır. Sıfırlama (açılışta, ağdan önce) eklentileri ve dosyalarını kaldırır, saklanan dosyaları ve kayıtları geri koyar, deposu boşaltır. Yeni firmware listesi eski depoyu geçersiz kılar.
- Güncellemede sıfırlama tek açılışta: `hg633-settings --boot-recover` yeni sürümün ilk açılışında güncelleme günlüğünü koruyarak ayarları sıfırlar; önceki ayarlar günlükte tar olarak tutulur ve `network-start.sh` içine geçici bir koruma eklenir. Güncelleme tamamlanınca koruma ve yedek silinir, eklentiler kaldırılır; tamamlanmazsa (geri alma, elektrik kesintisi) koruma eski ayarları geri koyar ve açılışı eski betikle sürdürür.
- Ayar yedeği eklenti ayarlarını da taşır (`addons` alanı; `hg633addons.backup/restore_files`): NextDNS `/etc/config/nextdns-hg633`, Gecikme Haritası `/etc/config/gecikme_haritasi_*` ve crontab satırı. Yollar ve zamanlama satırı biçimi sabit listeyle denetlenir; geri yükleme mevcut ayar günlüğüyle (onay/geri alma) yapılır. Evdeki cihazda yedek alındı, eklenti ayarları silindi, geri yüklendi, onaylandı; ayarlar ve zamanlama aynen geri geldi.
- Evdeki cihazda denendi: r17 adayı "Reset to factory defaults" ile kuruldu, tek açılışta tamamlandı, ayarlar sıfırlandı, NextDNS kaldırıldı, koruma ve yedek silindi. Reboot / Reset yolu: Software'den değiştirilmiş hg633-system ve kurulu NextDNS ile sıfırlama; paket kaydı firmware sürümüne döndü, 251 firmware dosyasının hepsi listeyle eşleşti, eklenti kaldırıldı. Geri alma koruması ROLLED_BACK durumunda eski ayarları geri koydu ve cihaz eski ayarlarla internete çıktı.

## 2026-11-27 — clean-52-candidate-20261127-r16

- İsteğe bağlı eklentiler: System > Software ayrıca imzalı `v3-ipv6-52-addons` kataloğunu okur (bulunamazsa ana paket güncellemesi etkilenmez). `hg633addons.lua` şema, kart/çekirdek kimliği, sürüm biçimi, boyut, dosya modu ve eklenti başına yol listesini denetler; `etc/`, `root/` ve `.ko` reddedilir. Eklentiler `/usr/share/hg633-addons/<id>/start|stop` ile `hg633-web-start` tarafından başlatılır, kaldırılırken önce durdurulur. `hg633-software-fetch` eklenti kataloğu ve paket adlarını tanıyacak şekilde yeniden derlendi (9c6a7fc6…).
- hg633-nextdns (topluluk paketi nextdns-hg633 1.0.0-4 temelli): bağlantı kesintisinin nedeni olan "motor ölünce DNS'in kara deliğe gitmesi" giderildi (sağlık denetimi, sağlıksız profilin DNAT'tan çıkarılması, yeniden başlatma); LAN adresi beklenir; NEXTDNS kuralları DoH yönlendirmesinin önünde tutulur; günlük döndürme; CSRF urltoken ile; init.d yerine eklenti başlatıcısı.
- hg633-gecikme-haritasi (topluluk paketi 3.1.5-2 temelli): uzaktan görev sorgusu 15 sn → 60 sn, uzaktan ölçüm varsayılan kapalı ve uyarılı; busybox `tr '[:space:]'` "enabled/disabled" bayrağını bozuyordu (kapatma hiç algılanmıyordu), düzeltildi; dosya yükleme/kendini güncelleme kaldırıldı; entropi bekleyen ve DoH CA paketini kullanan curl sarmalayıcısı; denetlenmemiş hazır curl yerine kaynaktan derlenmiş curl 8.23.0.
- Evdeki r15 cihazda denendi: katalog doğrulama ve imza, iki eklentinin kurulumu, NextDNS motoru dondurulunca DNAT'ın 8 sn içinde kalkması ve yeniden başlatma, yabancı kuralın önüne geçme, Gecikme Haritası ölçümünün başlatma/tekrar başlatma/kendiliğinden durma/durdurma, hg633-web-start ile başlatma.

## 2026-11-27 — clean-52-candidate-20261127-r15

- r14'teki "güncellemeden sonra fabrika ayarı" seçeneği kurulu cihazlara ulaşmıyordu: güncelleyici adında "firmware"/"upgrade" geçen yolları hiç değiştirmez ve Firmware updates menüsü `hg633/update.htm` sayfasını açar. firmware.htm, hg633firmware.lua ve hg633-firmware r13 haline döndürüldü; seçenek update.htm, yeni hg633fwreset denetleyicisi ve hg633-finish-update içinde yeniden yapıldı. İstek `/etc/hg633/reset-after-update` dosyasında hazırlanan güncelleme kimliğiyle tutulur; otomatik tamamlamadan sonra bu kimlik kalıcı kayda geçince sıfırlama başlatılır (önceki kayıtla yarış durumu giderildi).
- Fabrika ayarı kurulu sürüm kaydını (`installed-release`) korur. Kayıt yoksa sayfa gömülü sürüm adını gösterir.
- Verify sonrası kart "not installed yet" diyor ve ne yapılacağını söylüyor.
- Evdeki fabrika ayarlı cihazda uçtan uca denendi: r15 firmware sıfırlama isteğiyle kuruldu, kendiliğinden tamamlandı, ardından sıfırlama çalıştı, sürüm kaydı korundu; sayfa uç noktası (yetkisiz/hazırlanmamış/ayarla/kaldır) ayrıca denendi.

## 2026-11-27 — clean-52-candidate-20261127-r14

- Donanım hızlandırma: hg633_offload_lifecycle modülü (952b3681…) DSL WAN (port maskesi/kural/tag parametreleri), LAN3 (port 10; yalnız köprülenmiş LAN CPU kuralı, kurtarma kuralına dokunulmaz), DSL uplink'te LAN1 (port 8) ve isteğe bağlı UDP'yi destekliyor. UDP için FIN seçicisi yok; akış her iki yönden kabul edilir, vendor NAPT bağlantılarının ct tazelemesi ve 60 sn'lik epoch ömrü sınırlar. 64 akış yuvası.
- Ölçümler (DSL, LAN2): TCP 100 MB indirmede CPU'dan geçen PPPoE verisi 63–68 MB → 0 MB, CPU %19–20 → %8; UDP iperf3'te CPU %21–34 → %9, softirq %12–13 → %0; 240 sn UDP yüklemede 0 kayıp (epoch geçişleri dahil).
- DSL uplink'te LAN1 br-lan'a kendi port 8 CPU kuralıyla katılıyor; Ethernet uplink'e dönüşte ayrılıyor.
- Arayüz: Interfaces/Status'ta WAN DNS (DoH/ISP/Manual); güncelleme sonrasında isteğe bağlı fabrika ayarı; Reboot / Reset sayfası; DSL sayaçları işaretsiz, bant SNR marjı çözülmüş; Acceleration sebeplerinde Lua yolu yok.
- Internet LED'i WAN alt cihaz sayacıyla (donanım yolunu da sayar) trafik varken yanıp söner.
- Kaynak/sürüm sabitleri güncellendi; 20b4d0a'dan beri eski kalan r12/r13 entegrasyon manifesti sabitleri düzeltildi.

## 2026-11-26 — Acceleration ayarı Save'de doğrulanıyor

- "Hardware" modu yalnızca SQM/Zapret kapalıyken ve WAN Ethernet PPPoE VLAN 35 iken kullanılabiliyor; bu koşullar önceden yalnızca Save & Apply'da kontrol ediliyor, değişiklik bekleyenlerde takılı kalıyordu. Artık Save anında açık bir mesajla reddediliyor (`hardware_blockers`/`hardware_error`), Acceleration sayfasında Hardware seçeneği uygun değilken devre dışı görünüyor ve sebebi yazıyor.
- Bekleyen değişiklikler penceresi hata metinlerinden Lua dosya yollarını temizliyor.
- DSL için donanım hızlandırma ayrı bir aday çalışma olarak hazırlanıyor; bu sürümde DSL'de Hardware seçilemez, Automatic CPU yolunu kullanır. (r14'te DSL desteklendi.)

## 2026-11-25 — clean-52-candidate-20261125-r13

- Açılışta SSH, routing-start br-lan adresini vermeden önce çalıştığı için `LAN is not ready for its SSH listener` hatası günlüğe düşüyordu. Artık LAN hazır değilse SSH önce yalnız kurtarma adresinde (192.168.0.100) başlar; hg633-web-start uzlaştırması LAN dinleyicisini ekler. Cihazda iki dal da denendi.
- r13: r12 + Software indirme entropi düzeltmesi + SSH açılış düzeltmesi. Değişen paketler: hg633-core, hg633-doh.
- Kurulum belgesine (sürüm README'si) r13 notları ve firmware sonrası paket kayıtları açıklaması eklendi.

## 2026-11-25 — Software indirmeleri DoH kapalıyken takılmıyor

- `hg633-software-fetch` TLS tohumunu `/dev/random`'dan okuyor; çekirdek entropisi 0 iken ve entropi servisi yalnızca DoH açıkken çalıştığından Software katalog/paket indirmesi süresiz bekliyordu. `hg633opkg` artık indirmeden önce DoH modülündeki aynı entropi servisini (`tls_entropy`) başlatıyor. Cihazda: entropi 0 → 3328, imzalı katalog ve dört paket indirildi.
- Not: firmware güncellemesi opkg paket kayıtlarını güncellemiyor; r12 firmware sonrası core/network/dsl/doh eski sürümde görünüyordu. Bu cihazda kayıtlar Software kurulum yoluyla eşitlendi.

## 2026-11-25 — clean-52-candidate-20261125-r12

- r11 + bu tarihteki DSL/WAN/DNS/Interfaces düzeltmeleri ile derlenmiş temiz #52 adayı (from49/from52 .bin, temiz DATA kökü, MAIN boot/tag) ve imzalı v3-ipv6-52 paket katalogu.
- Kurulum belgelerindeki `wget` satırları `S=IP:port` + `http://$S/...` biçimine çevrildi; Markdown görüntüleyicilerinin adresleri `<...>` içine alıp kabukta `syntax error: unexpected newline` hatasına yol açması engellendi.
- Sürüm README'sine (docs/MANUAL-INSTALL-52.md) r12 değişiklik özeti eklendi; README/INSTALL bağlantıları r12'ye güncellendi.
- r12 uygulama değişiklikleri çalışan cihazda denendi; tam firmware flaşı, yeniden başlatma, DSL hat senkronu ve yeni DATA kurulumu bu sürüm için yapılmadı.

## 2026-11-25 — WAN Restart / Stop / Enable Interfaces'te

- WAN ayar sayfasındaki Enabled kutusu kaldırıldı; WAN formu ve bekleyen değişiklikler artık açık/kapalı durumunu değiştirmiyor.
- Interfaces'teki WAN kartında Edit'in yanına Restart ve Stop/Enable düğmeleri eklendi (`hg633_wan_action`, yetkili POST). WAN açıkken düğme Stop, durdurulunca Enable gösteriyor; Stop/Enable kayıtlı durumu kalıcı değiştiriyor, başarısız olursa önceki durum geri yükleniyor.
- Kod varsayılanı WAN açık. Fabrika sıfırlama şablonu (özel yerel girdi) hâlâ `enabled '0'` üretiyor; değiştirmek için `tools/generate-factory-defaults.py` ve tohum dosyası güncellenmeli.

## 2026-11-25 — DSL WAN uygulaması senkron beklemeden kaydediliyor

- DSL seçiliyken Save & Apply artık hat senkronunu (ShowTime) beklemiyor: ayarlar hemen uygulanıp onaylanıyor ve kalıcı kaydediliyor. WAN durumu `WAITING_FOR_DSL` olarak Interfaces'te görünüyor.
- Arka plandaki `hg633-wan-apply --dsl-watch` hat senkron olana kadar süre sınırı olmadan bekliyor, ShowTime gelince PPPoE/bridge'i başlatıyor. Yeni bir WAN değişikliği gelirse bekleme iptal ediliyor. Hazırlık hatalarında 10 saniyede bir yeniden deniyor.
- Açılışta da DSL senkronu 120 saniyede gelmezse WAN artık kalıcı olarak düşmüyor; aynı izleyici devreye giriyor.
- Bekleyen değişiklikler Save & Apply ile başarıyla uygulanınca WAN/WAN6 sayfasından Interfaces sayfasına dönülüyor.
- Not: `clean-52-candidate-20261122-r11` kaydındaki kaynak sabitleri güncellendi; o sürümün paketleri yeniden üretilmedi.

## 2026-11-24 — #52 kernel uyum ve LAN DNS düzeltmeleri

- DSL WAN: `prepare.sh` artık kurulu IPv6 kernel'inde (#52, `ipv6-kernel-version`) #52 için derlenmiş `hg633-ipv6-dsl-compat.ko` modülünü seçiyor; #49 ile WAN enable'ı `WRONG_KERNEL_ABORT` ile geri alınmıyor. ipcdrv/tri_ctl içe aktarımları #52 System.map `__ksymtab` kayıtlarıyla doğrulandı; cihazda `DSL_RUNTIME_READY_NO_AUTOBOOT` alındı (hat bağlı değilken).
- Offload: kernel/modül kontrolü #49 + 5b8abc… veya IPv6 kernel + 2ff73a… çiftini kabul ediyor (önceden #52'de hızlandırma hiç etkinleşemiyordu).
- JSON okuyucu: kodlayıcının yazdığı UTF-8 metinleri (Türkçe karakter, • vb.) kabul ediyor; bekleyen WAN kaydı yüzünden `/admin/network/network/wan` sayfasının `Invalid JSON string` ile çökmesi giderildi. Kontrol karakterleri hâlâ reddediliyor.
- DoH kapalıyken LAN DHCP modemin kendi adresini DNS olarak dağıtıyorsa yerel düz DNS yönlendiricisi (port 53, WAN DNS'lerine) her durumda çalışıyor ve düşerse yeniden başlatılıyor; önceden yalnızca DoH bir kez açılmışsa çalışıyordu ve istemciler DNS'siz kalıyordu.
- DoH tanılamasında https-dns-proxy'nin zararsız "HTTP/3 is not supported by current libcurl" başlangıç notu gizleniyor (motor HTTP/2 kullanıyor).

## 2026-10-26 — İlk kaynak aktarımı

- #49 kernel kaynak farkları ve yapılandırma; RPS/SQM/ABI referansları.
- Mevcut LuCI light/dark/auto tema, ağ/Wi-Fi/firewall/SQM/Zapret/DoH sayfaları.
- System/Administration/NTP, uygulama ve firmware güncelleme, ayar yönetimi kaynakları.
- RAM system/kernel log görünümü ve servis başlatıcıları.
- Internet/WLAN LED'lerinin gerçek ağ/radyo durumuna bağlanması.
- DSL saha bulguları ve açık hata/kısıtlar.
- Özel yerel girdilerin hash manifestleri; kaynak denetim ve overlay uygulama araçları.


## 2026-10-26 — Ortak Save / Save & Apply

- Save canlı servislere dokunmadan bekleyen değişiklikleri kaydeder.
- Sağ üstte Unsaved changes sayacı ve alan/bölüm listesi; Save & Apply ve Discard.
- Sayfadaki Save & Apply tüm bekleyen bölümleri uygular; manuel Keep düğmesi gerekmez.
- Ağ işlemlerinde sahiplik/işlem kimliği kontrolüyle otomatik onay ve başarısızlık geri alması korunur.
- 12 bölümde Save-only API testleri, mobil/masaüstü gerçek tarayıcı akışları ve iki korumalı firewall uygulama/geri yükleme testi geçti.
- Windows/Ubuntu üretim manifestleri eşleşti; WAN/LAN/Wi-Fi fiziksel koparma veya reboot testi yapılmadı.


## 2026-10-27 — DSL USB saha testi v2

- USB güncellendi; eski kit ve sonuçlar korundu.
- Arayüze bağlı DNS/TCP/HTTP/doğrulanmış HTTPS, sahipli hedef rotaları ve iki yönlü başlık metadatası.
- Sahiplik/readback kontrollü CFE/XTM temizliği ve açık reboot-gerekli sonucu.
- ARM/QEMU TLS ve router loopback/rota/temizleme fixture testleri geçti; gerçek DSL v2 sonucu bekleniyor.
- Kullanım notu, helper derleyici ve yerel paketleyici eklendi; private/vendor binary ve ham sonuçlar paylaşılmadı.


## 2026-10-27 — Save düğmeleri ve uygulama metni

- Ayar düğmeleri sağda tek grup; Save/Save & Apply arasında sabit 8 px boşluk.
- Bozuk uygulama durum metni düzeltildi; açık Wi-Fi/bölüm adları kullanılıyor.
- Dış JS/CSS için kodlama koruması; 72 görünüm / 78 grup kontrolü.


## Wi-Fi profile and DFS diagnostics - 2026-10-27
Owner-requested DFS-off default, non-DFS channel list, PA default and private per-board label seed input. Detailed behavior, migration limits, failure diagnostics and test evidence: [Wi-Fi notes](docs/WIFI.md). Automatic SLAVE label extraction remains unverified/unimplemented; no private key value/hash or generated firmware is published.


## Current Wi-Fi profile: DFS enabled - 2026-10-27
The owner reversed the earlier off request. Radar/CAC and all country-supported channels are enabled; there is no separate DFS toggle. Existing saved off fields and reset defaults normalize to enabled. Current device: PA/channel 48/80 MHz, driver disable_DFS=0 / CAC_enable=1. Browser checks cover the restored DFS list and 52/80 MHz. Earlier off notes are historical. See [Wi-Fi notes](docs/WIFI.md).


## Automatic factory key and Ubuntu organization - 2026-10-27
Live factory key extraction now matches the owner label without printing it; fresh-seed-only adoption guards and existing-setting preservation are integrated. No current password change/reboot/flash. Ubuntu project files now live under ~/hg633; source/build/toolchain checks passed after migration. Actual fresh DATA install and DSL IP internet remain unverified. [Details](docs/FACTORY-WIFI.md).


## Responsive light/dark login - 2026-10-27
Anonymous login now uses a centered card without dashboard sidebar spacing, mobile 16 px fields and 44 px buttons. Sixteen responsive light/dark cases plus auto-theme, focus and error checks passed with zero POSTs/exceptions. Authentication and saved settings unchanged. [Details](docs/UI.md).


## DSL USB v3 review - 2026-10-27
Returned #49/v2 field evidence shows VDSL2 Annex B ShowTime, manual cable retrain and affirmative physical LED selftest; owned VLAN/child deletion, XTM disable and root-down cleanup completed without warnings. Latest PPP attempt produced no IPCP and an empty log with an early result. A first fork/exec ownership miss can prematurely end the old wait; unit tests reproduce that path, but the exact hardware cause is not proved. v3 adds bounded startup grace, launcher/pppd ownership, validated lease handling and ppp-process.json diagnostics. 18 ARM Lua wait/classification tests pass. No new live DSL/network test or reboot. DSL IP internet and root reuse remain unverified; the once-per-boot data-path guard remains. Raw field logs/accounts/IPs/captures are not committed. [Usage](tools/dsl-field/KULLANIM.md).


## DSL LED coexistence / field kit v4 - 2026-10-27
The field test stopped the complete normal LED watcher, which could freeze Internet at its old state and leave WLAN dark. It now delegates only GPIO89 to an exact, live field `led-watch` process. The normal service keeps all other indicators current; model and per-pin failures are isolated. A stale/dead/foreign owner cannot retain the pin and cached state is cleared while delegated so release forces reconciliation. The v4 kit checks and installs the two reviewed LED source files when needed, preserving RAM backups; only the LED watcher restarts. No WAN/Wi-Fi/DSL configuration or network restart. 24 offline ARM Lua regressions plus the prior 18 PPP startup checks pass. Device SSH was unreachable; visible LEDs, live v4 DSL interaction and DSL IP internet remain unverified. GPIO mapping, kernel and factory RF data unchanged.


## USB automount and field v8 target qualification - 2026-10-27
Added a two-second USB-only block-device watcher independent of vendor hotplug/network readiness. First supported volume mounts at /mnt/hg633-usb, additional volumes at /mnt/usb/<device>; vfat/ext3/ext2 only. No formatting, fsck, autorun or NAND access. Existing/manual mounts and ejects are respected; busy removed mounts are not forced. Both boot and web/app startup retain the watcher. Actual FAT shortname=mixed mount, idempotent start and 20 injected policy checks passed on the device. Cold boot and physical unplug/replug remain unverified.
Field v8 ABI and all available target selftests now pass. Old BusyBox ash returns 2 for missing command, handled only with the not-found diagnostic in that negative test. The guide's original hash matched: FAT short-name case presentation, not changed content, caused the apparent mismatch. No integrity bypass, WAN/DSL restart, reboot or flash. Reviewed bounded.c and source/binary pins are included; native payload remains a required local input. DSL IP internet and physical Internet/WLAN LED fault remain unverified.


## Physical Internet/WLAN LED mapping correction - 2026-10-27
A WAN cable removal extinguished the LED labelled WLAN. An isolated GPIO79 blink was then physically identified as WLAN by the user. Corrected the front-panel mapping to Internet=GPIO88, WLAN=GPIO79, both active-low. Prior software labels were reversed; the pre-DSL photo fault is separate from the field watcher coexistence issue. Device service and companion policy, production source/hash records, LED regression fixtures and USB field diagnostic labels are kept consistent. Other LED pins and all WAN/Wi-Fi settings unchanged. Actual WAN-disconnect physical follow-up remains pending.


## Physical reset button - 2026-10-27
GPIO25 short/long press recognition physically verified in non-destructive test mode (1.84 / 11.80 s); 21 policy/action fixtures passed on the target Lua. Added normal watcher startup, short-release reboot and 10-second-release journalled settings reset with private backup and exact journal confirmation. Held-at-boot, debounce, stuck/input-failure and update-lock protections apply. Existing Wi-Fi/admin/management access is retained. Actual settings reset/recovery and physical power cycling remain untested; real reboot and service autostart were verified in the follow-up below. See [button documentation](docs/BUTTONS.md).


Reset-button follow-up: the real reboot action completed; a new boot identity and SSH return were observed, with normal button watcher and USB mount automatically restored (68.1 s). Settings remained IDLE and were not reset. Actual settings reset/recovery, mains power cycling and physical USB reinsertion remain untested.
