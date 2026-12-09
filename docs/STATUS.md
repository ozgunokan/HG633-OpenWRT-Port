# Güncel durum — 4 Kasım 2026

Günlük cihaz HG633, Backfire 10.03.1, vendor Linux 2.6.30 **#52 IPv6**. Sekiz ayrı imzalı paket için `v3-ipv6-52` kanalı vardır; #49 kanalı ayrı tutulur.

## Doğrulananlar

- Gerçek VDSL hatta PPPoE/IP/internet, VLAN35. ADSL/ATM aynı kapsamda doğrulanmadı.
- SNR Auto / 1–45 dB arayüzü. Kullanıcı 20 dB hedefinde marj artışı ve hız düşüşünü gerçek hatta doğruladı; 30/40/45 kabulü garanti edilmez.
- LAN4 DSL bridge: untagged, tagged35 ve sağlayıcı35/çıkış100 ile PPP/IP/DNS/HTTP/doğrulanmış HTTPS. Kalan LAN/Wi-Fi yönetim içindir, internet istemcileri aşağı router'a bağlanır.
- Ethernet WAN'da IPv6, DHCPv6-PD/LAN RA, IPv6 firewall; çift yığın DNS/HTTPS. DoH, Zapret ve SQM IPv6 desteği.
- Software sekiz ayrı paket, imzalı katalog ve gerçek kurulu sürüm gösterimi.
- Hedef karttan fabrika Wi-Fi etiketi/RF okuma ve kullanıcı ayarını koruma kontrolleri.
- Save/Apply, bekleyen değişiklikler, tema/login/log düzenlemeleri; gerçek Wi-Fi çalışma kanalının gösterimi.
- LAN3 normal LAN; ayrı MANAGEMENT kartı kaldırıldı. Kurtarma IP'si LAN bridge üzerinde.
- Overview/Interfaces aktif WAN IPv6'yı gösterir, bağlı değilken gizler. LAN'ın yerel IPv6'sı gösterilebilir. Interfaces DNS özet satırları kaldırıldı. NDP IPv6 adresleri DHCPv4 MAC'leriyle eşleştirilir; DHCPv6 kiralaması olarak sunulmaz.

## Temiz yayın adayı

`clean-52-candidate-20261104-r2` derlenmiş dosyaları da günceller: internet kesildiğinde boş IPv6 tabloları yerel port/Wi-Fi/DHCP görünümünü durdurmaz; gözlenen LAN `fe80::` adresleri istemci tablosunda gösterilir. Bunlar DHCPv6 kiralaması değildir. Sayfa tarama yapmaz; komşuluk kaydı için IPv6 iletişimi gerekir ve kayıt zamanla kaybolabilir. Yeni DATA kökü güncel core sürümünü içerir. #52 çekirdek/ABI aynı kalır; fabrika veri gizliliği ve ilk kurulum sınırları değişmez.

`clean-52-candidate-20261104`: ayrı temiz bootstrap/DATA. Eski kurtarma anahtarı, root hash'i, kişisel PPPoE/Wi-Fi ayarı, RF, domain ve istemci kayıtları dağıtılmaz. #52 kodu/ABI korunarak initramfs temizlendi. Modül sembolleri, CPIO, boyut, CRC, JFFS2 çıkarımı ve ARM testleri geçti. Bu yayın hazırlanırken çalışan modeme erişilmedi.

Bakım `.bin` dosyası mevcut ayarları korur. Temiz profil ayrı DATA kökündedir. Kurucu yalnız hazırlanmış boş DATA'ya açar; format/erase yapmaz.

## Açık kalanlar

- Temiz bootstrap donanım açılışı, ikinci kartta ilk DATA kurulumu; stoktan otomatik DATA hazırlığı.
- LAN3/bridge düzeninin soğuk açılış ve güç kesintisi kapsamının tamamı.
- DSL IPv6 ve ADSL/ATM; canlı IPv6 doğrulaması Ethernet WAN'dadır.
- Her DFS kanal/bölgede 80 MHz garantisi yok; seçili/gerçek kanal farkının sürücü nedeni tam kesinleşmedi.
- Vendor UAS sayacının tutma dönemi/karşı uç kaynağı kesinleşmedi. Büyük toplam tek başına bu oturumda kesinti kanıtı değildir.
- Genel switch/VLAN editörü ve dinamik interface ekleme ertelendi.
- Açılışta kısa WAN–LAN köprüsü (2026-12-09, Ethernet WAN): donanım sıfırlamasından ~4 s sonra LAN bağlantısı ~2 s için kalkar ve bu sırada switch WAN ile LAN portlarını ayırmaz. LAN istemcisi üst router'ın RA'larını görür, DHCPv6 kirasını yeniler, DHCPv4 isteği üst router'dan NAK alır. Pencere Linux başlamadan, önyükleyici/donanım aşamasındadır; Linux aşamasında (PHY'ler `network-start.sh` ile açıldıktan sonra) sızıntı ölçülmedi. Önyükleyiciye dokunulmadığı için kaynağı giderilmedi. Azaltma: LAN DHCP `dhcp-authoritative` ile yabancı kiraları reddeder, böylece pencerede üst router'dan adres alan istemci HG633 açılınca düzelir. DSL WAN'da Ethernet üst bağlantı olmadığından bu yol yoktur.

Kaynak denetimleri donanım testi yerine geçmez. Yalnız kaynak klonuyla eksiksiz fabrika imajı derlemesi doğrulanmış değildir.

2026-11-22: Firewall WAN IPv4/IPv6 ping controls are grouped in General Settings. The IPv6 traffic-rule explanation is scoped to Traffic Rules, so these controls and help texts follow their selected tab.
