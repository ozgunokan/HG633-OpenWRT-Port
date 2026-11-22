# Kurulum ve güncelleme

[Güncel derlenmiş #52 r11 dosyalarını indir](https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/tag/clean-52-candidate-20261122-r11)

r9; boş root parolasıyla SSH/PTY, root parola bildirimi, DHCP kaydı olmayan IPv4 LAN cihazları ve yerel fe80 istemci toplama düzeltmelerini içerir. SSH temiz kurulumda açıktır. Eski r2 dosyaları değiştirilmemiştir. [Ayrıntılar](LOCAL-CLIENTS-SSH.md).

**UART/TFTP ile stok cihazda elle kurulum:** [#52 manuel kurulum sırası](MANUAL-INSTALL-52.md). Yedekleme, DATA/UBI hazırlığı, temiz kökün yerleştirilmesi, MAIN boot/tag yazımı ve `ccs 0` seçimi tek dosyada anlatılır. 6 Kasım oturumundaki ikinci kart RAM/DATA adımlarının kanıt kapsamı da bu dosyada ayrı belirtilir; aşağıdaki yayın notları yayın anındaki durumu anlatır.

## Bu port zaten kuruluysa

1. **System → Backup / Restore** ile ayar yedeğini bilgisayarına al.
2. Çalışan çekirdeğe uygun dosyayı indir: #52 için `HG633-clean-52-from52.bin`, eşleşen #49 için `HG633-clean-52-from49.bin`.
3. **System → Firmware updates** bölümünden dosyayı seç; doğrulama sonucunu inceleyip kurulumu başlat.
4. Yazma bitip cihaz geri gelene kadar bekle; sürümü Status'tan kontrol et.

Güncelleme mevcut PPPoE, VLAN, Wi-Fi ve kullanıcı ayarlarını **korur**. Paket tam çekirdek kimliğini kontrol eder; yalnız #49/#52 numarasının aynı olması yeterli değildir. Uyumsuzlukta kontrol zorlanmaz.

**Stok Huawei arayüzüne bu `.bin` yüklenmez. Generic OpenWrt sysupgrade imajı değildir.**

## Dosyalar

| Dosya | Kullanım |
| --- | --- |
| `HG633-clean-52-from52.bin` | Eşleşen #52 portunun bakım güncellemesi |
| `HG633-clean-52-from49.bin` | Eşleşen #49 bakım çekirdeğinden #52'ye geçiş |
| `HG633-clean-52.uImage` | UART/TFTP ile RAM'den açılış; kalıcı kurulum yapmaz |
| `HG633-clean-DATA-root.tar.gz` | Hazırlanmış boş DATA için temiz sistem kökü |
| `install-clean-data.sh` + `hg633-sha256` | Boş hazırlanmış DATA'ya doğrulanmış kökü açar |
| `HG633-clean-52-20261104-r2.zip` | Dosyaların ve bu anlatımın toplu indirmesi |
| `SHA256SUMS` / `BUILD-VERIFICATION.json` | Dosya bütünlüğü ve kontrol kapsamı |

## Yeni/stok cihaz için sınır

Stok NAND/DATA'yı otomatik hazırlayan tek tık kurucu henüz yok. **Temiz bootstrap açılışı ve ikinci kartta ilk DATA kurulumu donanımda denenmedi.** Derleme, ARM kullanıcı alanı, gizli veri dışlama, ABI, boyut ve CRC kontrolleri geçti; bunlar donanım testi değildir. Yayın bu nedenle ön sürümdür.

Yeni kartın NAND geometrisi, kendi fabrika yedeği ve kurtarma yolu ayrıca doğrulanmalıdır. Başka modemin DATA/NAND yedeği klonlanmaz. Betik format/erase yapmaz; hazırlanmamış veya dolu DATA üzerinde durur. İlk DATA hazırlığı otomatik kurulum kapsamı dışındadır.

## Hazırlanmış boş DATA üzerinde temiz kurulum adayı

Yalnız **128 MiB HG633 düzeni** ve önceden hazırlanmış UBI/JFFS2 `hg633-root` DATA birimi içindir. Mevcut portu güncelleyen kullanıcı yukarıdaki dört adımı kullanır.

1. PC'yi LAN3'e bağla, `192.168.0.10/24` ver. UART: **3.3 V TTL, 115200**. Hi-Boot istemi `hi #`.
2. PC'de TFTP sunucusuyla `HG633-clean-52.uImage` dosyasını sun. Hi-Boot'ta:

```text
setenv ipaddr 192.168.0.100
setenv serverip 192.168.0.10
tftp 0xc3000000 HG633-clean-52.uImage
bootm 0xc3000000
```

Bu adım RAM'den açar; NAND'a yazmaz, ortamı kaydetmek gerekmez.

3. Dosyaların klasörünü PC'de HTTP ile paylaş:

```powershell
python -m http.server 8000 --bind 192.168.0.10
```

4. Cihazın UART Linux kabuğunda:

```sh
cd /tmp
wget http://192.168.0.10:8000/HG633-clean-DATA-root.tar.gz
wget http://192.168.0.10:8000/hg633-sha256
wget http://192.168.0.10:8000/install-clean-data.sh
chmod 700 hg633-sha256
sh install-clean-data.sh HG633-clean-DATA-root.tar.gz
```

Betik SHA-256'yı, DATA aygıt adlarını ve `/dev/mtdblock1 /newroot jffs2` bağlamasını kontrol eder. `/newroot` doluysa dosya açmadan durur. MAIN/SLAVE/bootloader/fabrika alanlarına yazmaz.

5. Aynı uImage'i UART/TFTP ile tekrar RAM'den aç. Sistem temiz DATA'ya geçer; hedef kartın RF ve etiket parolası Wi-Fi başlamadan alınır. PC ağını DHCP'ye geçir, `http://192.168.50.1` adresinde yönetici parolanı belirle.
6. Bu cihazda WAN, Wi-Fi, etiket/RF ve yerel bağlantıları kontrol et. Aynı #52 ortamından **Firmware updates → from52.bin** ile kalıcı MAIN güncellemesi yapılabilir. Uyumluluk kontrolü geçmezse zorlanmaz. Bu son adım da ikinci kartta henüz doğrulanmadı.

[Temiz başlangıç](CLEAN-DEFAULTS.md) · [Doğrulama kapsamı](STATUS.md)
