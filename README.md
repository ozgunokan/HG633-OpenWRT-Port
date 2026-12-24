# Huawei HG633 OpenWrt Port

Huawei HG633 için **OpenWrt Backfire 10.03.1 + Huawei Linux 2.6.30 / #52 IPv6** tabanlı port. Vendor Wi-Fi/DSL sürücülerini korur; güncel upstream OpenWrt hedefi değildir.

## İndirme ve kurulum

- [Derlenmiş dosyalar — güncel temiz #52 r43 adayı](https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/tag/clean-52-candidate-20261224-r43)
- [Basit güncelleme ve ilk kurulum](docs/INSTALL.md)
- [Stok HG633 için sıralı manuel kurulum — yedek, DATA, MAIN ve açılış seçimi](docs/MANUAL-INSTALL-52.md)
- [Yeni cihazın başlangıç ayarları](docs/CLEAN-DEFAULTS.md)
- [Doğrulanan özellikler ve kalan sınırlar](docs/STATUS.md)
- [Cihazdan bağımsız, üretici tabanından firmware geliştirme rehberi](docs/PORTING-GUIDE.md) ve [AI başlangıç talimatı](docs/AI-PORTING-PROMPT.md) — hazır OpenWrt cihaz portları araştırılmaz veya taban alınmaz.

**`.bin` stok Huawei arayüzüne yüklenmez.** Bu port zaten kuruluysa eşleşen çekirdek için Firmware updates bölümünden kullanılır; mevcut ayarları korur. Yeni cihaz için ayrı temiz DATA kökü sağlanır. Stok NAND/DATA hazırlığını otomatik yapan tek tık kurucu henüz yok. 6 Kasım 2026 oturumunda ikinci kartın RAM açılışı ve DATA/UBI/JFFS2 hazırlığı kullanıcı çıktılarıyla görüldü; MAIN yazımı ve kalıcı açılışın sonucu henüz paylaşılmadı. Uçtan uca yeni kart kurulumu tamamlanmış donanım testi sayılmadığından yayın **ön sürümdür**.

## Mevcut özellikler

- VDSL PPPoE, WAN VLAN, LAN DHCP; Auto / 1–45 dB SNR hedefi. DSL WAN ayarları hat senkronunu beklemeden kaydedilir; senkron gelince PPPoE kendiliğinden başlar. Interfaces'ten WAN Restart ve Stop/Enable. Kullanıcı 20 dB hedefini gerçek hatta doğruladı: marj yükseldi, hız düştü.
- LAN4 DSL bridge: sağlayıcı VLAN'ını modem sonlandırabilir; aşağı router yalnız PPPoE kullanabilir. Ayrı etiketli çıkış da desteklenir.
- Ethernet WAN IPv6, DHCPv6-PD, LAN RA, IPv6 firewall; DoH ve Zapret çift yığın desteği.
- 2.4/5 GHz Wi-Fi, hedef cihazdan etiket parolası ve RF kalibrasyonu alma.
- SQM, DoH, Zapret, sistem/kernel logları, LED/düğme/USB araçları; açık/koyu tema.
- Save ve Save & Apply, bekleyen değişiklikler; sekiz ayrı imzalı uygulama paketi için Software kataloğu.
- Overview/Interfaces IPv6; DHCPv4 MAC'leriyle eşleşen NDP IPv6 istemci adresleri; gerçek Wi-Fi çalışma kanalı görünümü.
- [DHCP kaydı olmayan LAN cihazları, ISS'den bağımsız yerel IPv6 ve parolasız ilk SSH/PTY girişi](docs/LOCAL-CLIENTS-SSH.md); root parolası yokken LuCI bildirimi.

LAN1 Ethernet WAN; LAN2/LAN3 normal LAN; LAN4 normal modda LAN, bridge modunda aşağı router çıkışıdır. Kalan LAN/Wi-Fi yönetim içindir. `192.168.0.100` kurtarma adresi paylaşılan LAN bridge üzerindedir; ayrı MANAGEMENT arayüzü yoktur.

## Temiz cihaz profili

PPPoE, VLAN ve özel DNS boş; WAN/WAN6, Zapret, SQM ve DoH kapalıdır. SSH, LAN ve kurtarma adresinde açıktır. SNR Auto. LAN `192.168.50.1/24`, DHCP açık. Wi-Fi etiketi ve RF hedef karttan okunur; başka cihazdan kopyalanmaz. Fabrika okuması başarısızsa Wi-Fi yer tutucu parolayla yayın yapmaz. Paylaşılan yönetici parolası/SSH anahtarı dağıtılmaz.

## Kaynak ve derleme

Firmware bu depodan derlenebilir:

```sh
python3 tools/fetch-inputs.py inputs/base
python3 tools/build.py --base inputs/base --output build/firmware
```

Sayfalar, betikler ve ayarlar depodan; hazır programlar ve üreticinin kapalı sürücüleri hash'leri sabitlenmiş yayından gelir. Çekirdek `tools/build-kernel.py` ile kaynaktan derlenir (Huawei'nin GPL paketi ayrıca gerekir). Kapalı Wi-Fi/DSL sürücülerinin kaynağı yoktur. Kişisel NAND/root yedekleri, parolalar, RF ve SSH anahtarları Git'e eklenmez.

[Derleme](docs/BUILD.md) · [Kaynaklar](docs/SOURCES.md) · [Paket deposu](https://github.com/ozgunokan/HG633-Packages)

## Fabrika ayarlarına dönme

Sıfırlama, kullanıcı ayarlarını temiz kurulum değerlerine döndürür. Parolalar, öğrenilen listeler ve kurtarma yedekleri silinir. Fabrika Wi-Fi bilgileri ve RF kalibrasyonu cihazdan yeniden okunur. [Sıfırlama ve test ayrıntıları](docs/FACTORY-RESET.md).

Software package-list crash and System Reboot maintenance notes: [Software / Reboot](docs/SOFTWARE-REBOOT.md).
