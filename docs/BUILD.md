# Derleme

## Temiz #52 yayın adayı

Mevcut üretim girdileri değiştirilmeden ayrı bir dizinde hazırlanır:

1. `tools/build-clean-bootstrap.py --source <integrated-52> --output <clean-boot>`: yalnız initramfs'i temizler, #52 kimliğini ve Module.symvers'i korur; gerçek CPIO çıktısını denetler.
2. `tools/ipv6/package-integrated-kernel.py --report <clean-boot>/report.json`: temiz uImage, boyut/CRC ve MAIN/JFFS2 paketleme kontrolleri.
3. `tools/build-clean-root.py --base <local-root-seed> --payload <reviewed-52-payload> --repo . --catalog <signed-52-catalog> --kernel <kernel-version> --output <clean-root>`: açık temiz ayarlar, fabrika Wi-Fi koruması ve kişisel veri dışlama. `tools/clean-firstboot.sh` hedefte benzersiz SSH host anahtarı üretir; SSH'yi açmaz.
4. `python3 tests/clean-root.py <clean-root>/HG633-clean-DATA-root.tar.gz <isolated-test-directory>`: qemu-arm ile gerçek ARM Lua/UCI ve fabrika parola alma/koruma testi.
5. `tools/package-clean-release.py --project <local-project-root> --repo . --bootstrap <clean-boot> --clean-root <clean-root> --staged <reviewed-52-stage> --output <assets>`: temiz bakım .bin ve sınırlı boş-DATA kurucusu. Paketler çekirdek kimliğine bağlıdır.

Yayın hashleri ve kaynak pinleri `releases/clean-52-candidate-20261104.json` içindedir. Derlenmiş dosyalar Git ağacına değil GitHub Release'e eklenir. Kaynak deposu eksik yerel/vendor girdileri otomatik sağlamaz. Mevcut özel üretim imajı doğrudan yüklenmez. [Kurulum sınırları](INSTALL.md).

## Üç ayrı iş

1. **Kaynak denetimi:** `python3 tools/check-source.py`. Donanım/özel girdi gerektirmez.
2. **Uygulama paketi:** yalnız mevcut HG633 DATA düzeni ve aynı çekirdek için LuCI/servis güncellemesi.
3. **Firmware/bootstrap:** MAIN boot/rootfs/tag ile DATA üzerindeki uygulamaların birlikte eşleşmesi gerekir. Generic OpenWrt `sysupgrade.bin` değildir.

## Yerel girdiler

`main/required-local-files.json` kaynak ağacından çıkarılan native dosyaların ve cihaza özel `wifi-rf.json` dosyasının yollarını/SHA256 değerlerini tanımlar. Bu dosyalar aynı üretim girdilerinden yeniden derlenmeli veya yetkili yerel arşivden sağlanmalıdır. Başka cihaza ait RF profili kullanılmaz.

`main/private/` altında beklenen sabit girdiler `main/input-sha256.json` içindedir:

- `base-root-seed.tar.gz`: eşleşen taban kök dosya sistemi;
- `running-source.tar.gz`: üretim tabanı anlık görüntüsü;
- `hg633-backfire-main.uImage`;
- `main-rootfs.jffs2`;
- `main-tag.bin`.

Bu arşivler parola, SSH host anahtarı ve özel cihaz ayarları içerebilir. Git'e eklenmez. Vendor modül eşleşmeleri ayrıca `main/vendor-module-sha256.json` ile kontrol edilir. `tools/check-inputs.py` bütün eksik/farklı dosyaları listeler. Hash değiştirmek uyumsuz girdiyi uyumlu yapmaz.

## Mevcut üretim derlemesi

Üretim ortamında Python 3.10+ kullanılır. Mevcut native bileşenler ARM EABI/GCC 11.4 ve ilgili bileşene özel statik derleyicilerle hazırlanmıştır. Ubuntu üzerindeki tarihsel çalışma dizinleri build betiklerinde açıkça görünür; bunlar otomatik indirilen SDK değildir.

Eşleşen yerel girdiler tamamlandıktan sonra:

```sh
python3 tools/check-inputs.py
python3 main/build.py
```

`build.py` hashleri, korunmuş metadata CRC'lerini ve kritik dosyaları kontrol eder; DATA kök tohum arşivi ve uygulama/firmware paketleri üretir. **Flash işlemi yapmaz.** Çıktılar özel girdilerden kişisel bilgi devralabilir; Git'e/Release'e otomatik yüklenmez.

Yalnız uygulama paketi üretmek için de önce bütün yerel girdileri tamamlayın; eksik kaynak ağacından kısmi paket üretip cihazda denemeyin:

```sh
python3 tools/check-inputs.py
python3 main/application-package.py --source main/payload --kernel-id main/kernel-id.txt --release hg633-local-review --output dist/applications-local.hgu
```

Uygulama paketi kernel/bootstrap/ayar yedeği değildir. Her native modül ve yardımcı program yeniden üretildiğinde kaynak sürümü, araç zinciri ve hashleri birlikte kaydedilmelidir.

## #49 çekirdek kaynakları

Taban: `HUAWEI HG633 Open source software package/linux/2.6.30`.
`kernel/overlay-manifest.json` değişen dosyaların hem taban hem son SHA256 değerini içerir. `python3 tools/apply-kernel-overlay.py /path/to/copied/vendor/linux/2.6.30` önce dry-run doğrulama yapar; aynı komuta `--apply` eklemek değişiklikleri **ayrı kopyaya** uygular. Ardından gereken eşleşen vendor/uyumluluk girdileri ve bootstrap manifesti üretim ortamından sağlanmalıdır.

`.config` içindeki `CONFIG_INITRAMFS_SOURCE` paylaşımda boşaltılmıştır. Bu nedenle yalnız bu ağacı `make` ile derlemek, çalışan kalıcı depolama bootstrap'ını yeniden üretmez. Tarihsel sıralama: RPS47 tabanı → `firmware/build-bootstrap.py` ile maintenance #49 bootstrap → `main/build.py` ile DATA/uygulama paketleri. Bu betikler mevcut yerel `~/hg633/hg633-*` çalışma ağaçlarını bekler. Tam temiz makinede uçtan uca yeniden derleme henüz doğrulanmamıştır.

`kernel/reference-patches` açıklama/referanstır; #49 overlay üzerine tüm eski yamalar tekrar uygulanmaz. Vendor ABI, `sk_buff` düzeni, exported semboller ve NAND sınırları korunmadan modül yüklenmez.


## Consolidated Ubuntu workspace - 2026-10-27
All current HG633 trees are under `~/hg633/`. Repository: `~/hg633/HG633-OpenWRT-Port`; production: `~/hg633/hg633-main-current`. Maintained script defaults were rebased; historical reference patches keep their original bytes. See [factory/workspace verification](FACTORY-WIFI.md).


## Component package inventory in images
Before `main/build.py`, regenerate the audited IPK feed for changed payload files and promote the matching published catalog to `main/opkg-catalog.json` (and the production counterpart). Preserve unchanged package versions with `tools/build-opkg-feed.py --previous`. Refresh the catalog/source dependency hashes. The image builder verifies bytes, sizes and modes before seeding standard opkg records; stale package metadata stops the build. This does not remove the existing private/native inputs or qualify a generic fresh DATA installer.
