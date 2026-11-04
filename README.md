# Huawei HG633 OpenWRT Port

Huawei HG633 için OpenWrt Backfire 10.03.1 / vendor Linux 2.6.30 tabanlı geliştirme deposu. Güncel upstream OpenWrt hedefi değildir. Son doğrulanan çekirdek **#49 SMP PREEMPT**, kullanıcı alanı kaynak anlık görüntüsü **2026-10-30**.

## Nereden başlamalı?

- [Derleme ve gerekli yerel girdiler](docs/BUILD.md)
- [Kurulum, güncelleme ve kurtarma](docs/INSTALL.md)
- [Desteklenen özellikler ve kalan işler](docs/STATUS.md)
- [DSL saha testi](docs/DSL.md)
- [Kaynakların kökeni](docs/SOURCES.md)
- [Bundan sonraki güncellemeler](CONTRIBUTING.md)
- [Save / Save & Apply ve bekleyen değişiklikler](docs/SETTINGS.md)

## Bu depoda ne var?

| Dizin | İçerik |
| --- | --- |
| `main/payload` | Bakımı yapılan LuCI, tema, ağ ve servis kaynakları |
| `main` | Ana kök dosya sistemi/paket üreticileri, bağımlılık hashleri |
| `kernel/overlay` | Çalışan #49 ağacının HG633 vendor kaynaklarından değişen metin kaynakları ve temizlenmiş `.config` |
| `kernel/reference-patches` | Önceki SQM/ABI/RX düzeltmelerinin kaynak referansları |
| `components` | FQ-CoDel, Zapret, DoH, depolama ve yardımcı araç kaynakları |
| `firmware` | Bootstrap ve sınırlı MAIN güncelleyici kaynakları |
| `tools` | Kaynak doğrulama, girdileri kontrol etme ve DSL saha araçları |

**Bu, tek komutla boş cihaza kurulabilen genel dağıtım değildir.** Üretim derlemesi cihaza özel taban kök dosya sistemi, eşleşen vendor modülleri, bootstrap ve RF kalibrasyonu ister. Kaynak kontrolü bu girdiler olmadan yapılabilir; gerçek firmware üretimi yapılamaz. Eksik dosyalar bilerek hash manifestleriyle tanımlanmıştır; çalışan kişisel imajı yanlışlıkla dağıtmamak için genel bir hazır firmware eklenmemiştir.

## Hızlı kaynak kontrolü

Python 3.10+ ile depo kökünden:

```sh
python3 tools/check-source.py
python3 tools/check-inputs.py
```

İlk komut kaynak bütünlüğünü/özel dosya işaretlerini kontrol eder. İkinci komut özel girdiler bulunmadığında açıkça hata verir; bu beklenen davranıştır. İkisi de cihaza bağlanmaz veya NAND'a yazmaz.

## Donanım ve bağlantı düzeni

128 MiB NAND, 128 KiB silme bloğu, 2048 bayt sayfa, 32 bayt OOB. Üzerinde çalışılan cihazın Ethernet portları 100 Mbps'dir.

| Port | Mevcut rol |
| --- | --- |
| LAN1 / `eth0.2` | Ethernet WAN; PPPoE için isteğe bağlı VLAN |
| LAN2 / `eth0.3` | Normal LAN |
| LAN3 / `eth0.4` | Normal LAN / `br-lan` (2026-11-04); recovery address is shared on the bridge |
| LAN4 / `eth0.5` | Normal LAN |
| `br-lan` | Normal LAN/Wi-Fi, `192.168.50.1/24` |

LAN3 now shares normal LAN DHCP/IPv6 with LAN2/LAN4/Wi-Fi. `192.168.0.100` is a shared bridge recovery alias, not a dedicated port. See [LAN3 integration](docs/LAN3.md). PPPoE and Wi-Fi credentials are not included in this repository.

## Güncel doğrulama özeti

Ethernet PPPoE + VLAN 35, çift bant Wi-Fi, kalıcı DATA, LuCI güncelleme/ayar yönetimi, RPS ve FQ-CoDel SQM kullanılıyor. LAN4 ölçümleri SQM kapalı yaklaşık 92 Mbps; SQM 90/45 açık yaklaşık 84/42 Mbps. Bunlar bu cihaz/hat üzerindeki ölçümlerdir.

DSL VDSL/PTM VLAN35 now passed public DNS and certificate-verified HTTPS, real Wi-Fi client NAT, saved LuCI PPPoE settings and automatic reconnect after reboot (2026-10-30). ADSL and fresh DATA installation remain unverified. See [DSL WAN setup and limits](docs/DSL-WAN.md).

Kaynak dosyalarının mevcut lisans/telif bildirimleri korunur. Üçüncü taraf bileşenler için ilgili dizindeki lisans geçerlidir; tüm ağacı tek lisans altında yeniden lisansladığımız anlamına gelmez.
