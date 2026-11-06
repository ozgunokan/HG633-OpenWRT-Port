# Yeni cihazda temiz başlangıç

Bu profil **temiz DATA köküne** aittir. Mevcut portun firmware güncellemesi mevcut ayarları korur; başka cihazın DATA yedeği yeni cihaza kopyalanmaz.

| Bölüm | Temiz başlangıç |
| --- | --- |
| WAN / WAN6 | Kapalı; kullanıcı yapılandırıp etkinleştirir |
| PPPoE | Kullanıcı, parola ve servis adı boş |
| VLAN | Sağlayıcı ve bridge çıkış ID'leri boş |
| Statik WAN / özel DNS | Boş |
| LAN | `192.168.50.1/24`, DHCP `.100–.199`; statik kiralama yok |
| Zapret | Genel strateji mevcut, kapalı; domain listeleri boş |
| SQM / DoH | Kapalı; özel uç nokta dağıtılmaz |
| SSH — güncel temiz profil | LAN/kurtarmada açık; root parolası boşken giriş ve PTY desteklenir; özel SSH anahtarı dağıtılmaz |
| SNR | Auto |
| Wi-Fi | HG633-OpenWrt-2G/5G, kanal 6/36, 20 MHz, bölge PA |
| Wi-Fi parolası / RF | Hedef kartın kendi fabrika/SLAVE verisinden okunur |
| Yönetim | Ortak root parolası yok; ilk girişte kullanıcı belirler |
| Tema / kimlik | Açık tema, HG633 hostname; açıklama/not boş |

Tohumda kişisel Wi-Fi parolası/RF bulunmaz. `factory.request` ve birebir `wifi.factory-seed` kontrolüyle hedef kartın etiketi alınır. Okuma başarısızsa radyo başlamaz; yer tutucu parola ile yayın yapılmaz. Kullanıcının sonradan değiştirdiği Wi-Fi ayarlarının üzerine fabrika değeri yazılmaz.

RF hedef karttan okunur, fabrika alanı değiştirilmez. Bozuk/uyumsuz fabrika verisi veya farklı kart revizyonunda otomatik uyumluluk garantisi yoktur.

Güncel temiz profil SSH'yi açık başlatır; ilk temiz DATA açılışında o kuruluma özel kalıcı host anahtarı üretilir, imaj içinde ortak özel anahtar yoktur. Root parolası yokken LuCI'de bildirim çıkar. Önceki r2 arşivi SSH'yi kapalı başlatır; eski yayın dosyaları geriye dönük değiştirilmez. [SSH ve yerel istemci düzeltmesi](LOCAL-CLIENTS-SSH.md).

Gerçek ARM Lua/UCI ile boş/kapalı WAN, Wi-Fi varsayılanları, izole sahte hedef etiketiyle parola alma ve ikinci çağrıda ayar koruma testleri geçti. Test etiketi yayın arşivine yazılmaz. İkinci kartta ilk kurulum henüz donanımda doğrulanmadı. [Kurulum kapsamı](INSTALL.md).
