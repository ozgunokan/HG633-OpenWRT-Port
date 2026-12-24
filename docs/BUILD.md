# Derleme

Bu depoyu klonlayan herkes firmware'i yeniden üretebilir. Kişisel yedek, parola, RF kalibrasyonu veya imza anahtarı gerekmez.

## 1. Firmware (arayüz, betikler, ayarlar)

Linux, Python 3.10+ ve internet yeterlidir:

```sh
git clone https://github.com/ozgunokan/HG633-OpenWRT-Port
cd HG633-OpenWRT-Port
python3 tools/fetch-inputs.py inputs/base
python3 tools/build.py --base inputs/base --output build/firmware
```

- `fetch-inputs.py`, `main/base-release.json` içinde yazan yayınlanmış sürümü (taban sürüm) GitHub'dan indirir ve SHA256 ile denetler.
- `build.py` sayfaları, betikleri ve modelleri bu depodan alır. Yerel programları, çekirdek modüllerini ve üretici sürücülerini hash'leri sabitlenmiş taban sürümden alır.
- `build/firmware` içinde: güncelleme paketleri (`HG633-clean-52-from52.bin`, `from49`), MAIN açılış dosyaları, ilk kurulum için DATA kökü, imzasız paket listesi ve `SHA256SUMS`.
- `--label ADIM` modemde görünen sürüm adını belirler. Hiçbir şey cihaza yazılmaz veya yüklenmez.

Denetim: değişmemiş kaynakla `--label r43 --date 20261224` verildiğinde çıktı, yayınlanmış r43 ile bayt bayt aynıdır.

Güncelleme paketi, bu port zaten kuruluysa Firmware updates sayfasından yüklenir. Stok Huawei arayüzüne yüklenmez; ilk kurulum [ayrı adımlarla](MANUAL-INSTALL-52.md) yapılır. Kendi derlemeniz donanımda denenmemiş sayılır.

## 2. Çekirdek ve modüller

Yalnız `kernel/` altını değiştirdiyseniz gerekir. Ubuntu 22.04, yaklaşık 2 GB boş yer:

```sh
sudo apt install build-essential patch gcc-arm-linux-gnueabi u-boot-tools mtd-utils
python3 tools/fetch-inputs.py inputs/base --kernel
python3 tools/build-kernel.py --base inputs/base --work build/kernel
python3 tools/build.py --base inputs/base --kernel build/kernel/out --output build/firmware
```

`--kernel`, çekirdek kaynağını da indirir: paket deposunda [yayınlanmış kaynak arşivi](https://github.com/ozgunokan/HG633-Packages/releases/tag/sources-opkg-20261031) (91 MB), içindeki `linux-baseline` Huawei'nin HG633 GPL paketindeki 2.6.30 ağacıdır. Huawei'nin özgün paketi elinizdeyse `--source "HUAWEI HG633 Open source software package.tgz"` ile o da kullanılabilir; sonuç aynıdır. İkisi de SHA256 ile denetlenir.

Betik `kernel/overlay` değişikliklerini uygular, zImage ve modülleri derler, uImage ile MAIN açılış dosyalarını paketler. Değişmemiş kaynakla ve GCC 11.4.0 ile sonuç:

- uImage, MAIN boot ve MAIN tag yayınlanmış r43 ile bayt bayt aynı,
- modüllerin kodu ve verisi aynı; dosyalar yalnız sembol/derleyici sürüm bilgisi kadar farklı (`hg633_8021q.ko` içinde ayrıca `WARN` satır numaraları).

Çekirdek kimliği (`/proc/version` satırı) imzalı paket listesiyle birebir eşleşmelidir. Başka GCC sürümüyle kimlik değişir ve modem yayınlanmış paketleri kabul etmez.

## 3. Yerel programlar

Taban sürümdeki program yerine kendi derlemenizi koymak için dosyayı modemdeki yoluyla bir klasöre koyup `build.py --native KLASÖR` verin.

| Program | Kaynak / betik |
|---|---|
| `hg633-software-fetch` | `main/native/software-fetch.c`, `tools/build-software-fetch.py` |
| `hg633-sha256` | `main/native/sha256.c` |
| `hg633-main-flash` | `firmware/flash-helper.c` |
| `libxt_{conntrack,NFQUEUE,connbytes,mark}.so` | iptables 1.4.6, `tools/build-iptables-plugins.py` |
| nfqws, ip2net, mdig | `components/zapret-backfire/build-static.sh` |
| DoH motoru, haveged, DNS denetimi | `components/doh-stage` |
| dropbear (boş parola yaması) | `components/ssh-empty-password` |
| IPv6 kullanıcı alanı | `components/ipv6-userspace`, `tools/ipv6/userspace` |
| `hg633-tc` | `kernel/reference-patches/tc-hg633-static-fq.patch` |
| Eklentiler | `components/addons` |

Bu bileşen betiklerinin bir bölümü yukarı akış kaynak arşivlerini ve statik derleyiciyi (musl, zig) kendiniz hazırlamanızı bekler. Hepsi temiz bir makinede baştan denenmedi; bu yüzden varsayılan derleme taban sürümdeki hash'li dosyaları kullanır.

## 4. Kaynaktan derlenemeyenler

- Üreticinin kapalı sürücüleri (`hi_*`, `rtl8192cd`, `tri_*`, DSL programları): kaynakları hiç yayımlanmadı. Taban sürümden değişmeden gelir.
- Çekirdeğe bağlanan iki küçük Huawei nesnesinin de kaynağı yoktur. `kernel/closed-objects` yalnız tarifini içerir; `build-kernel.py` bunları taban sürümün uImage dosyasından çıkarır ve hash'ini denetler.
- OpenWrt Backfire'dan gelen temel sistem (busybox, uhttpd, dnsmasq, opkg, Lua) DATA kökünden hazır alınır.
- Paket listesi imzasız üretilir. Modem yalnız bu projenin anahtarıyla imzalı listeyi kabul eder; anahtar yayımlanmaz.

## 5. Yeni sürümden sonra (bakımcı)

Yerel dosyalar veya temel sistem değiştiyse `main/base-release.json` yeni sürümün dosyalarına, `kernel/closed-objects` tarifleri de yeni uImage'a (`tools/make-object-recipe.py`) güncellenir. Sonra 1. ve 2. bölümdeki derlemeler yayınla karşılaştırılır. Kaynak denetimi: `python3 tools/check-source.py`.

---

# Bakımcının tarihsel derleme zinciri

Aşağıdaki adımlar yayınların bugüne kadar hazırlandığı yerel çalışma ağacını (`~/hg633`) anlatır. Klondan derlemek için gerekmez.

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

## Çekirdek kaynakları (tarihsel #49 zinciri)

Taban: `HUAWEI HG633 Open source software package/linux/2.6.30`.
`kernel/overlay-manifest.json` değişen dosyaların hem taban hem son SHA256 değerini içerir. `python3 tools/apply-kernel-overlay.py /path/to/copied/vendor/linux/2.6.30` önce dry-run doğrulama yapar; aynı komuta `--apply` eklemek değişiklikleri **ayrı kopyaya** uygular. Ardından gereken eşleşen vendor/uyumluluk girdileri ve bootstrap manifesti üretim ortamından sağlanmalıdır.

`.config` içindeki `CONFIG_INITRAMFS_SOURCE` paylaşımda boşaltılmıştır. Bu nedenle yalnız bu ağacı `make` ile derlemek, çalışan kalıcı depolama bootstrap'ını yeniden üretmez. Tarihsel sıralama: RPS47 tabanı → `firmware/build-bootstrap.py` ile maintenance #49 bootstrap → `main/build.py` ile DATA/uygulama paketleri. Bu betikler mevcut yerel `~/hg633/hg633-*` çalışma ağaçlarını bekler. Bu eski zincirin yerini 2. bölümdeki `tools/build-kernel.py` aldı; `kernel/overlay` artık #52 kaynağıdır.

`kernel/reference-patches` açıklama/referanstır; #49 overlay üzerine tüm eski yamalar tekrar uygulanmaz. Vendor ABI, `sk_buff` düzeni, exported semboller ve NAND sınırları korunmadan modül yüklenmez.


## Consolidated Ubuntu workspace - 2026-10-27
All current HG633 trees are under `~/hg633/`. Repository: `~/hg633/HG633-OpenWRT-Port`; production: `~/hg633/hg633-main-current`. Maintained script defaults were rebased; historical reference patches keep their original bytes. See [factory/workspace verification](FACTORY-WIFI.md).


## Component package inventory in images
Before `main/build.py`, regenerate the audited IPK feed for changed payload files and promote the matching published catalog to `main/opkg-catalog.json` (and the production counterpart). Preserve unchanged package versions with `tools/build-opkg-feed.py --previous`. Refresh the catalog/source dependency hashes. The image builder verifies bytes, sizes and modes before seeding standard opkg records; stale package metadata stops the build. This does not remove the existing private/native inputs or qualify a generic fresh DATA installer.
