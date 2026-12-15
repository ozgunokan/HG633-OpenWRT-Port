# Paket / eklenti ekleme kontrol listesi

Bu liste bakım yapan kişi ve yapay zekâ ajanları içindir. Bir paket veya
eklenti eklendiğinde, kaldırıldığında ya da dosya kümesi değiştiğinde aşağıdaki
yerlerin **hepsi** birlikte güncellenir. Biri unutulursa sorun genelde sessiz
olur: indirme reddedilir, dosyalar kabul edilmez, ayarlar yedeğe girmez ya da
fabrika ayarı paketi temizlemez.

`tools/check-addons.py` (check-source.py içinden çalışır) statik olarak
denetlenebilen kısmı yakalar; geri kalanı bu listeyle elle kontrol edilir.

## Yeni eklenti (System > Software > add-on)

1. **Kaynak:** `components/addons/<id>/payload/`. `etc/`, `root/` ve `.ko`
   yok; ayarlar çalışırken oluşturulur.
2. **Başlat/durdur:** `usr/share/hg633-addons/<id>/start` ve `stop`. `start`
   ayar kapalıysa hiçbir şey yapmamalı ve tekrar çalıştırılınca ikinci kopya
   açmamalı; `hg633-web-start` her açılışta çağırır.
3. **Tanım:** `main/payload/usr/lib/lua/luci/model/hg633addons.lua`
   - `defs`: ad, `requires`, izinli yol önekleri (`prefixes`).
   - `settings`: yedeğe girecek ayar dosyaları / cron satırı biçimi.
4. **İndirici:** `main/native/software-fetch.c` içindeki `names[]` listesine
   `hg633-` olmadan eklenir. Binary yeniden derlenir, strip edilir,
   `main/required-local-files.json` içindeki hash güncellenir. Bu bir **çekirdek
   değişikliğidir**: yeni hg633-core ve firmware sürümü gerekir; eski çekirdekler
   yeni eklentiyi indiremez. Firmware gerektirmeyen yol için aşağıdaki
   "Basit eklenti" bölümüne bakın. r32'den önceki cihazlar `-addons`
   kataloğunda tanımadıkları bir eklenti görünce bütün kataloğu reddeder: yeni
   yerleşik eklenti yayınlamak onların eklenti listesini boşaltır.
5. **Paketleme:** `tools/build-addon-packages.py` `ADDONS` (açıklama,
   `requires`, varsa kaynaktan derlenmiş `binaries`). Hazır binary kabul
   edilmez; kaynaktan derlenir, tarifi `components/addons/` altına yazılır.
6. **Yayın:** `tools/publish-addons-feed.py` izinli id listesi. Katalog
   `software-feed-signing.pem` ile imzalanır ve cihazda
   `hg633-software-fetch verify-catalog` ile doğrulanır.
7. **Belgeler:** `components/addons/README.md` (kaynak, değişiklikler),
   `docs/MANUAL-INSTALL-52.md`, `docs/SOFTWARE-FEED.md`, `CHANGELOG.md`.
8. **Cihaz testi** (hepsi):
   - Fabrika ayarlı cihazda "Update lists" sonrası eklenti LuCI listesinde görünüyor (yalnız Lua/CLI ile kurup geçmeyin).
   - Software'den kurulum, panel açılıyor, açılışta başlıyor, kapalıyken başlamıyor.
   - Kaldırma: önce `stop`, sonra dosyalar gidiyor.
   - Fabrika ayarı eklentiyi ve dosyalarını kaldırıyor (`hg633pristine`).
   - Backup / Restore eklentinin ayarlarını geri getiriyor.
   - Uzun çalışmada bağlantı kesmiyor (DNS/iptables/cron etkisi).

## Basit eklenti (r32+, firmware gerekmez)

`hg633-addon-<ad>` adlı eklentiler kendi imzalı kataloğunda
(`v3-ipv6-52-extra`) yayınlanır ve r32 ve sonrası cihazlara **firmware
güncellemesi olmadan** kurulur. Ad, açıklama ve bağımlılık katalogdan gelir;
cihaz dosya yollarını addan türetir. r31 ve öncesi bu kataloğu hiç okumaz.

- `<ad>`: küçük harf/rakam, kelimeler tek `-` ile, en fazla 24 karakter.
  `m` = `<ad>` içindeki `-` yerine `_`.
- Kaynak: `components/addons/hg633-addon-<ad>/addon.json`
  (`{"name": "...", "description": "...", "requires": ["hg633-core"]}`;
  `requires` yalnız `hg633-core`, `hg633-network`, `hg633-doh`, `hg633-core` şart;
  ad en fazla 48 karakter) ve `payload/`.
- İzinli dosyalar (başka hiçbir yol kabul edilmez):
  - `usr/lib/lua/luci/controller/hg633addon_<m>.lua`
  - `usr/lib/lua/luci/model/hg633addon_<m>.lua`
  - `usr/lib/lua/luci/view/hg633addon_<m>/`
  - `www/luci-static/hg633addon_<m>/`
  - `usr/libexec/hg633-addon-<ad>/`
  - `usr/share/hg633-addons/hg633-addon-<ad>/` (`start`/`stop` isteğe bağlı;
    varsa `hg633-web-start` açılışta `start`'ı çalıştırır, kaldırmada `stop`)
- Ayar: `/etc/config/hg633-addon-<ad>` (çalışırken oluşturulur, yedeğe girer).
  Pakette `/etc` yok. Dosya başına 2 MB, paket 8,25 MB sınırı.
- Derlenmiş ikili (isteğe bağlı): `addon.json` `binaries` alanı (`{"usr/libexec/hg633-addon-<ad>/<dosya>": "<--binaries içindeki ad>"}`, en fazla 4 dosya, her biri 2 MB'a kadar). Yalnız kaynaktan derlenmiş dosya; tarif eklenti klasöründe `BUILD.md`.
- Firmware listelerine (`hg633addons.lua` defs, `software-fetch.c` names[])
  **eklenmez**; `hg633-addon-` öneki yerleşik eklentilere verilmez.
- Derleme: `tools/build-addon-packages.py --extra --repo … --binaries r16-addons
  --output hg633-rNN-extra/feed --main-catalog HG633-Packages/v3-ipv6-52/catalog.json
  --previous <önceki extra feed>/catalog.unsigned.json` (yollar ve addon.json
  burada denetlenir), imza, sonra `tools/publish-addons-feed.py --extra --stage …
  --packages-repo HG633-Packages --source-archive …` (onayla).
- Güvenlik notu: imzalı katalogdaki eklenti root olarak çalışan kod içerebilir
  (LuCI denetleyicisi, `start`). Güven kaynağı imza anahtarıdır; yol kuralı
  yalnız firmware ve diğer eklentilerin dosyalarının ezilmesini önler.
- Cihaz testi: kurulum, sayfa açılıyor, açılışta `start`, kaldırmada `stop`,
  yedek/geri yükleme, fabrika ayarı kaldırıyor (`hg633pristine`, `hg633-*`).

## Ana paketlerde (8 paket) dosya ekleme / taşıma

1. Yeni dosyanın sahibi `main/payload/usr/share/hg633-packages/policy.json`
   kurallarına göre doğru pakete düşmeli (yoksa `hg633-core`).
2. Firmware güncelleyici yalnız `hg633upgrade.allowed()` yollarını taşır; yolunda
   `firmware`, `upgrade`, `hg633-main-flash`, `hg633-sha256` geçen dosyalar
   **hiçbir güncellemeyle değişmez**.
3. Firmware en fazla 256 dosya taşır (r27'de 256: sınırda; yeni dosya eklemeden önce dosyaları birleştirin). Sınıra yaklaşınca dosyaları
   birleştirin.
4. `factory-files.json` derlemede otomatik üretilir ve hiçbir IPK'ya girmez
   (`tools/build-component-packages.py`); elle eklemeyin.
5. **Derlemeden önce commit edin.** `build-rNN.py` değişen dosyaları
   `git diff <taban>` ile bulur; git'e eklenmemiş yeni dosya firmware'e girmez
   (r17'de `hg633pristine.lua` böyle kaçtı).
6. İlgili `main/*-dependencies.json` hashleri, `/tmp/repin2.py` ve
   `/tmp/relpins.py` (yalnız `source_files`), sonra `tools/check-source.py` ve
   `tools/ipv6/check-source-pins.py`.

## Ayarlar

Yeni bir ayar dosyası `/etc` altına giriyorsa:
- Fabrika ayarı onu siler (`hg633reset.lua`); varsayılan gerekiyorsa
  `factory-defaults.json` şablonuna girer.
- Yedeğe girmesi gerekiyorsa `hg633settings.lua` (ana ayarlar) veya
  `hg633addons.lua` `settings` (eklentiler).
- Güncellemede sıfırlama koruması (`hg633updatefinish.lua` GUARD) aynı yolları
  geri koyar; `/etc` dışına ayar yazılıyorsa oraya da eklenir.

## Düşük boş yer testi (her sürümde)

Firmware güncellemesi ~13,3 MB boş yer ister (`hg633updatefinish.UPDATE_RESERVE`).
Her sürümden önce cihazı yapay olarak doldurup deneyin: güncelleme yine
hazırlanıyor mu, yarım kalan hazırlık açılışta siliniyor mu, Software yeni
eklentiyi reddedip uyarı gösteriyor mu. Yeni bir eklenti eklerken boyutunu
bu bütçeye göre değerlendirin.

## Depolama düzeni

DATA 30,9 MB (standart) ya da ~111 MB (genişletilmiş) olabilir. DATA boyutunu
sabit kabul eden yeni kod yazmayın; `/sys/class/mtd/mtd0/size` ve
`/sys/module/hg633_data_ubi/parameters/ext_state` okuyun. Açılış (MAIN boot)
her zaman `hg633-expand/boot-*` tabanından derlenir; genişletme bilmeyen eski
açılış genişletilmiş cihazı açamaz. Ayrıntı: `docs/STORAGE-EXPANSION.md`.

## Arayüz dili

Sayfalar İngilizce yazılır. Yeni veya değişen görünen metni `tools/i18n/tr_core*.py` sözlüğüne ekleyip `python3 tools/i18n/gen.py` çalıştırın; değişken metin için `tr_patterns.py` kalıbı yazın. Kontrol: Türkçe modda sayfayı `?i18n-collect=1` ile açın, tarayıcı konsolunda `HG633I18n.missing()` boş olmalı (veri, IP, saat dilimi gibi değerler hariç). Kullanıcı verisi gösteren alanlara `data-no-i18n`, satır satır çevrilecek loglara `data-i18n-lines` verin. Eklentiler sözlüklerini `panel.htm` ikinci satırında taşır (`tools/i18n/addons/`).

## Korunan yollar

Yolunda `firmware` veya `upgrade` geçen dosyalar ilk kurulumdaki hâlinde kalır; düzeltme oraya yapılırsa eski cihazlara hiç ulaşmaz. Yeni mantığı ve ortak kütüphaneleri güncellenebilir yollara koyun. JSON için `luci.model.hg633jsonlib` kullanın, `hg633upgradejson` yalnız korunan dosyalarda kalır.

## Arayüz değişiklikleri

Sürümden önce `tools/test/luci-crawl.py` ile tüm menü sayfalarını tarayın (betik hatası, HTTP hatası, takılı "Loading...", Lua hatası sıfır olmalı) ve Status > Realtime Graphs sayfalarını dahil edin. Eklenti değişikliğinde eklentileri kurup sayfalarını da tarayın.

Sayfa betiğine kod eklerken sayfanın kapalı fonksiyon bloğunun (IIFE) içine ekleyin. Sunucu çıktısında öğenin bulunması yetmez: betiği çalıştırıp (tarayıcı veya DOM taklidi) öğenin gerçekten göründüğünü doğrulayın.

## Yayın

Yayın kullanıcının açık onayıyla yapılır. Sıra: kaynak push → `publish-clean-rNN`
→ `publish-rNN-feed` → (eklenti değiştiyse) `publish-addons-feed` →
`publish-firmware-channel` (r28+, cihazlara çevrimiçi güncellemeyi duyurur; en son).
