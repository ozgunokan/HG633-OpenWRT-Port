# Depolama genişletme (SLAVE + kullanılmayan alan)

HG633'ün 128 MB NAND'ında OpenWrt kökü (DATA) normalde 0x0580000–0x2460000 (30,9 MB) aralığındadır. Hemen arkasında stok Huawei yedek sistemi (SLAVE, 0x2460000–0x4760000, 35 MB) ve stok yazılımın hiç kullanmadığı 45 MB'lık boş alan (0x4760000–0x7460000) gelir. r21 ile bu iki bölge istek üzerine DATA'ya katılır; kök yaklaşık 106 MB olur.

| Bölge | Adres | Genişletmede |
|---|---|---|
| Bootloader, MAIN/SLAVE etiketleri | 0x0000000–0x0160000 | dokunulmaz |
| MAIN kernel/açılış | 0x0160000–0x0560000 | dokunulmaz |
| DATA (kök) | 0x0580000–0x2460000 | korunur, büyür |
| SLAVE (stok sistem) | 0x2460000–0x4760000 | **silinir**, DATA'ya katılır |
| Kullanılmayan alan | 0x4760000–0x7460000 | silinir, DATA'ya katılır |
| Stok `/config`, fabrika etiketi (Wi-Fi anahtarı), RF kalibrasyonu, açılış bayrağı | 0x7460000–0x8000000 | **dokunulmaz, yazma korumalı** |

## Kullanım

System > Firmware updates > Storage kartında `EXPAND STORAGE` yazıp düğmeye basın. Router SLAVE ve boş alanı siler, her bloğu geri okuyarak doğrular ve bir kez yeniden başlar. Geri dönüşü yoktur: stok Huawei yedek sistemi ancak UART ve önceden alınmış yedekle geri gelir. Wi-Fi etiket anahtarı ve RF kalibrasyonu ayrı fabrika alanlarındadır, etkilenmez.

Genişletilmiş cihazda r21'den eski firmware açılamaz; Firmware updates sayfası onları reddeder.

## Nasıl çalışır

- `hg633_data_ubi.ko` (`tools/expand/prepare-expand-driver.py`) açılışta genişletme bölgesindeki her sağlam bloğun ilk sayfasını okur. Hepsi silinmiş ya da UBI ise DATA 0x0580000–0x7460000 olur (`ext_state=1`), değilse eskisi gibi kalır. `force_standard=1` genişletmeyi yok sayar. Yazma koruması DATA'nın gerçek sonuna göre çalışır; 0x7460000 ve sonrası hiçbir zaman yazılabilir değildir.
- Standart düzende `ext_access=1` bölgeyi `hg633-ext` olarak salt okunur açar; `ext_write_enable=1` yalnız bu bölge için yazma penceresi açar. `hg633-ext-erase` bu pencereden siler ve geri okur.
- Açılış betiği (`components/storage-integration/storage-prepare-expand.sh`) yeni sürücüyü yükler; başarısız olursa `force_standard=1` ile, o da olmazsa önceki sürücüyle (`hg633_data_ubi_std.ko`) dener. Genişletilmiş düzende `hg633-ubi-grow` kök UBI birimini kalan bütün bloklara büyütür ve UBI'yi bir kez yeniden bağlar; JFFS2 bağlandığında yeni boyutu görür.
- Fabrika okuyucusu (`hg633_factory_ro.ko`) iki DATA boyutunu da kabul eder.

## Doğrulama (evdeki cihaz)

r21 kurulumu standart düzende açıldı (SLAVE: 107 dolu, 533 boş blok). Genişletme 640 bloğu sildi ve doğruladı (bozuk blok yok); yeniden başlatmadan sonra UBI 887 blok, kök birimi 241→875 LEB, kök 108500 KB (90 MB boş). UBI yeniden bağlama yolu ve eski firmware reddi ayrıca denendi. İnternet, Wi-Fi ve güncellemeler genişletilmiş düzende çalıştı.
