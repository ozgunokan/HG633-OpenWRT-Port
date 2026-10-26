# Kurulum, güncelleme ve kurtarma

## Mevcut kurulumu güncelleme

Bu portun doğrulanmış kalıcı DATA düzeni ve maintenance bootstrap'ı zaten kuruluysa LuCI **System → Application updates** uygulamalar içindir; **System → Firmware updates** eşleşen özel HG633 `.bin` paketini doğrular. Paket preflight/çekirdek ve imaj kontrollerinden geçmeden yazım başlatılmamalı. Başka OpenWrt cihazının `.bin`/sysupgrade dosyası uyumlu değildir.

Uygulama paketi dahili olarak HG633AP1 (`.hgu`), firmware paketi HG633FW1 (`.bin`) biçimindedir. Sadece dosya uzantısını değiştirmek dönüşüm sağlamaz. Kurulacak paketler repo kaynaklarından ve eşleşen yerel girdilerden üretilir; bu kaynak deposu hazır genel kurulum imajı içermez.

Önce **System → Backup / Restore** üzerinden ayar yedeği alın. Yedek özel bilgi içerir; bilgisayarda saklayın. Restore/fabrika sıfırlama bu portun özel DATA düzenini kullanır. Generic ham MTD sıfırlama komutlarını kullanmayın.

## UART/TFTP ile RAM testi

İlk kurulum veya çekirdek değişikliği önce RAM'de sınanır. UART 115200; Hi-Boot istemi `hi #`. PC, çalışan kurtarma düzeninde LAN3 üzerinde `192.168.0.10/24`, router `192.168.0.100`:

```text
setenv ipaddr 192.168.0.100
setenv serverip 192.168.0.10
tftp 0xc3000000 hg633-backfire-storage.uImage
bootm 0xc3000000
```

TFTP sunucusu **PC'de** başlatılır. Python/PowerShell komutları Hi-Boot'a yazılmaz. Transferin beklenen dosya boyutuyla tamamlanması gerekir. Adresler bu cihazın doğrulanmış RAM düzeni içindir. uImage `bootm` ile açılır; `go` ile değil. Bu adımlar NAND'a yazmaz.

## MAIN seçimi ve kurtarma notu

Bu cihazda MAIN'e bootloader üzerinden yazmak için SLAVE seçimi **reset sonrasında** etkili olmuştur:

```text
ccs 1
reset
```

Autoboot tekrar durdurulur ve `rcs` ile SLAVESS görülür. **Reset RAM'deki TFTP dosyalarını kaybettirir:** rootfs ve tag yeniden yüklenmeden `nand write` yapılmaz.

Doğrulanmış eski MAIN düzeninde tag `0x20000` boyut `0x20000`, boot rootfs `0x160000` boyut `0x400000` idi. Bu adresler tüm NAND'ın haritası veya başka revizyonlar için kurulum tarifi değildir. Cihaza ait güncel bölüm haritası ve sağlam geri dönüş yedeği yoksa elle erase/write uygulanmaz. Bootloader/BBT/SLAVE/DATA korunmalıdır.

MAIN'e dönmek için doğrulanmış imaj mevcutken `ccs 0`, `rcs` (MAINSS), `reset` kullanılır. Linux tarafında bu cihazda gerekirse `reboot -f` kullanılmıştır; yazma işlemi veya restore sürerken güç kesilmez.

## İlk kez boş DATA hazırlama

Bu depodaki mevcut üretim paketi **zaten kurulmuş DATA** için doğrulanmıştır. Fabrika stok cihazdan otomatik, genel ilk kurulum ve sıfır DATA provisioning prosedürü henüz yayınlanmış/doğrulanmış bir akış değildir. Tarihsel NAND/OOB deneylerini kurulum adımı olarak tekrarlamayın. Yerel orijinal NAND/metadata yedeği ve kart revizyonuna uygun girdiler korunur.
