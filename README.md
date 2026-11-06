# Huawei HG633 OpenWrt Port

Huawei HG633 iÃ§in **OpenWrt Backfire 10.03.1 + Huawei Linux 2.6.30 / #52 IPv6** tabanlÄ± port. Vendor Wi-Fi/DSL sÃ¼rÃ¼cÃ¼lerini korur; gÃ¼ncel upstream OpenWrt hedefi deÄŸildir.

## Ä°ndirme ve kurulum

- [DerlenmiÅŸ dosyalar â€” gÃ¼ncel temiz #52 r3 adayÄ±](https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/tag/clean-52-candidate-20261106-r3)
- [Basit gÃ¼ncelleme ve ilk kurulum](docs/INSTALL.md)
- [Stok HG633 iÃ§in sÄ±ralÄ± manuel kurulum â€” yedek, DATA, MAIN ve aÃ§Ä±lÄ±ÅŸ seÃ§imi](docs/MANUAL-INSTALL-52.md)
- [Yeni cihazÄ±n baÅŸlangÄ±Ã§ ayarlarÄ±](docs/CLEAN-DEFAULTS.md)
- [DoÄŸrulanan Ã¶zellikler ve kalan sÄ±nÄ±rlar](docs/STATUS.md)
- [Cihazdan baÄŸÄ±msÄ±z, Ã¼retici tabanÄ±ndan firmware geliÅŸtirme rehberi](docs/PORTING-GUIDE.md) ve [AI baÅŸlangÄ±Ã§ talimatÄ±](docs/AI-PORTING-PROMPT.md) â€” hazÄ±r OpenWrt cihaz portlarÄ± araÅŸtÄ±rÄ±lmaz veya taban alÄ±nmaz.

**`.bin` stok Huawei arayÃ¼zÃ¼ne yÃ¼klenmez.** Bu port zaten kuruluysa eÅŸleÅŸen Ã§ekirdek iÃ§in Firmware updates bÃ¶lÃ¼mÃ¼nden kullanÄ±lÄ±r; mevcut ayarlarÄ± korur. Yeni cihaz iÃ§in ayrÄ± temiz DATA kÃ¶kÃ¼ saÄŸlanÄ±r. Stok NAND/DATA hazÄ±rlÄ±ÄŸÄ±nÄ± otomatik yapan tek tÄ±k kurucu henÃ¼z yok. 6 KasÄ±m 2026 oturumunda ikinci kartÄ±n RAM aÃ§Ä±lÄ±ÅŸÄ± ve DATA/UBI/JFFS2 hazÄ±rlÄ±ÄŸÄ± kullanÄ±cÄ± Ã§Ä±ktÄ±larÄ±yla gÃ¶rÃ¼ldÃ¼; MAIN yazÄ±mÄ± ve kalÄ±cÄ± aÃ§Ä±lÄ±ÅŸÄ±n sonucu henÃ¼z paylaÅŸÄ±lmadÄ±. UÃ§tan uca yeni kart kurulumu tamamlanmÄ±ÅŸ donanÄ±m testi sayÄ±lmadÄ±ÄŸÄ±ndan yayÄ±n **Ã¶n sÃ¼rÃ¼mdÃ¼r**.

## Mevcut Ã¶zellikler

- VDSL PPPoE, WAN VLAN, LAN DHCP; Auto / 1â€“45 dB SNR hedefi. KullanÄ±cÄ± 20 dB hedefini gerÃ§ek hatta doÄŸruladÄ±: marj yÃ¼kseldi, hÄ±z dÃ¼ÅŸtÃ¼.
- LAN4 DSL bridge: saÄŸlayÄ±cÄ± VLAN'Ä±nÄ± modem sonlandÄ±rabilir; aÅŸaÄŸÄ± router yalnÄ±z PPPoE kullanabilir. AyrÄ± etiketli Ã§Ä±kÄ±ÅŸ da desteklenir.
- Ethernet WAN IPv6, DHCPv6-PD, LAN RA, IPv6 firewall; DoH ve Zapret Ã§ift yÄ±ÄŸÄ±n desteÄŸi.
- 2.4/5 GHz Wi-Fi, hedef cihazdan etiket parolasÄ± ve RF kalibrasyonu alma.
- SQM, DoH, Zapret, sistem/kernel loglarÄ±, LED/dÃ¼ÄŸme/USB araÃ§larÄ±; aÃ§Ä±k/koyu tema.
- Save ve Save & Apply, bekleyen deÄŸiÅŸiklikler; sekiz ayrÄ± imzalÄ± uygulama paketi iÃ§in Software kataloÄŸu.
- Overview/Interfaces IPv6; DHCPv4 MAC'leriyle eÅŸleÅŸen NDP IPv6 istemci adresleri; gerÃ§ek Wi-Fi Ã§alÄ±ÅŸma kanalÄ± gÃ¶rÃ¼nÃ¼mÃ¼.
- [DHCP kaydÄ± olmayan LAN cihazlarÄ±, ISS'den baÄŸÄ±msÄ±z yerel IPv6 ve parolasÄ±z ilk SSH/PTY giriÅŸi](docs/LOCAL-CLIENTS-SSH.md); root parolasÄ± yokken LuCI bildirimi.

LAN1 Ethernet WAN; LAN2/LAN3 normal LAN; LAN4 normal modda LAN, bridge modunda aÅŸaÄŸÄ± router Ã§Ä±kÄ±ÅŸÄ±dÄ±r. Kalan LAN/Wi-Fi yÃ¶netim iÃ§indir. `192.168.0.100` kurtarma adresi paylaÅŸÄ±lan LAN bridge Ã¼zerindedir; ayrÄ± MANAGEMENT arayÃ¼zÃ¼ yoktur.

## Temiz cihaz profili

PPPoE, VLAN ve Ã¶zel DNS boÅŸ; WAN/WAN6, Zapret, SQM, DoH ve SSH kapalÄ±dÄ±r. SNR Auto. LAN `192.168.50.1/24`, DHCP aÃ§Ä±k. Wi-Fi etiketi ve RF hedef karttan okunur; baÅŸka cihazdan kopyalanmaz. Fabrika okumasÄ± baÅŸarÄ±sÄ±zsa Wi-Fi yer tutucu parolayla yayÄ±n yapmaz. PaylaÅŸÄ±lan yÃ¶netici parolasÄ±/SSH anahtarÄ± daÄŸÄ±tÄ±lmaz.

## Kaynak ve derleme

Bu depo gÃ¶zden geÃ§irilmiÅŸ kaynaklarÄ±, yamalarÄ±, hash manifestlerini ve araÃ§larÄ± iÃ§erir. KiÅŸisel NAND/root yedekleri, parolalar, RF ve SSH anahtarlarÄ± Git'e eklenmez. Yerel native/vendor girdiler gereklidir; yalnÄ±z klonlayarak genel fabrika imajÄ± Ã¼retildiÄŸi iddia edilmez.

```sh
python3 tools/check-source.py
python3 tools/ipv6/check-source-pins.py
```

[Derleme](docs/BUILD.md) Â· [Kaynaklar](docs/SOURCES.md) Â· [Paket deposu](https://github.com/ozgunokan/HG633-Packages)

## Factory reset

Reset now returns user configuration to clean first-install defaults, without retaining credentials, learned lists or recovery backups. Hardware factory Wi-Fi/RF and installed firmware remain. See [reset behavior and validation](docs/FACTORY-RESET.md).
