# HG633 Software feed

System > Software retains the original Backfire/OpenWrt `admin_system/packages` template: Actions, Configuration, Installed packages, Available packages, alphabet navigation and filtering. Update lists refreshes the repository index and selects Available packages. Available defaults to All; the alphabet tabs and search remain available. The former custom cards and single bundle are no longer routed. Update lists remains visible at the top right even when the existing list is fresh; it submits the normal form and remains available after updating.

The public repository is https://github.com/ozgunokan/HG633-Packages. Its current standard opkg index is `v3/Packages.gz`; each of eight actual `.ipk` archives has its own version and Release asset:

- hg633-core: LuCI/theme, shared management and the feed adapter
- hg633-network: network/firewall services
- hg633-wifi: Wi-Fi and the read-only factory-key reader
- hg633-dsl: DSL/SNR and DSL WAN integration
- hg633-sqm: SQM tools and matching scheduler modules
- hg633-zapret: DPI engine, immutable fake packets and matching queue modules
- hg633-doh: DNS-over-HTTPS resolver and certificates
- hg633-system: logs, clock, sensors, LEDs/buttons and USB services

There are 197 unique regular payload files with disjoint component ownership. `tools/build-opkg-feed.py` audits source bytes and native pins through the ownership producer before generating real Debian-ar IPKs, control/data tar archives and Packages metadata. Explicit parent-directory entries are required by this old opkg. Unchanged component content retains its version when rebuilding with `--previous`; new versions are monotonic epoch/content identifiers. Settings, factory RF, learned host lists, signing keys, proprietary DSP firmware and complete personal firmware are excluded.

## Original UI, verified downloads

The controller uses `hg633opkg` for update/install actions; the stock template uses its filtered list callback. Installed packages remain the genuine opkg database. Available packages combine the verified HG633 feed with every real installed inventory entry, deduplicated and sorted. Installed rows show their actual installed version and plain noninteractive Installed text with no button background, border, link or click handler. Installed-only records are visible as installed, not advertised as remotely downloadable IPK archives. There are no invented installed versions or fake package registrations.

The old opkg/wget lacks the required current HTTPS transport. The existing small ARM TLS helper verifies CA/hostname, fixed GitHub destinations, HTTPS redirects, exact size and SHA256. Catalogs are RSA2048/SHA256 signed with a pinned public key. The adapter checks the exact persistent board/kernel identity and monotonic catalog generation, then writes the standard `/var/opkg-lists/hg633` index. It downloads only the selected IPK and missing dependencies before invoking real opkg. A satisfied installed dependency is retained, rather than forcing an unrelated component update. The manual URL field accepts exact URLs/filenames from the signed feed; unverified arbitrary URLs are refused.

The existing opkg build defaults to the inherited `kirkwood` architecture name. Explicit `arm` registration is added for these locally compiled ARM packages while retaining the inherited architecture for existing inventory. This does not qualify any unrelated ARM/OpenWrt feed; the exact board/kernel guard still applies. The old feed configuration is backed up locally before replacement. No GitHub credential is stored on the router.

IPK installation uses normal opkg ownership/dependency records. Packages contain no post-install service restart or automatic reboot scripts. Running long-lived services may need a separately requested reload/reboot after an update. IPKs do not have the former bundle's reboot/confirmation rollback transaction; manual HG633 Application updates retain their separate existing workflow. Do not describe opkg remove as an automatic rollback.

## Validation

- Original ARM opkg under QEMU installed all eight IPKs into a disposable root; all 197 file bytes were read back and compared. Removing SQM preserved all other component files.
- ARM Lua passed 214 catalog/ownership/dependency/privacy cases, including a regression that preserves optional `readfile` byte limits in the test wrapper.
- The actual ARM TLS helper fetched the public signed catalog and all eight IPKs using real HTTPS and exact hashes; changed catalog bytes were rejected.
- Authenticated live HTTP verified the original template, Update lists, eight Available rows, search filtering and the retained Installed tab. A follow-up live check verified all 51 installed packages in the 59-row Available list, disabled Installed actions, matching installed versions, All navigation and search. These initial checks performed no live installation. Subsequently, the eight already-present HG633 components were recorded through real opkg after signed-catalog/hash verification, a successful dry-run and pre/post readback of all 197 files. Only two missing ABI metadata files were added; no configuration/RF, network restart or reboot occurred. All 59 installed records now show plain Installed text, including the eight HG633 entries.
- The classic template preserves LF source bytes required by this old LuCI template parser. Windows CRLF conversion was caught and corrected during live rendering checks.

During earlier component-HGU test development, a test-only filesystem wrapper dropped the optional read-length argument. `uniqueid` consequently attempted to read an unbounded `/dev/urandom`, reproducing memory exhaustion under QEMU and coinciding with a real device restart. No reboot command was issued, but the test likely caused the interruption. That target transaction helper is no longer used; transaction tests are kept off the live router. The production feed adapter does not monkey-patch filesystem APIs. No v2 component-HGU feed was published.

## Firmware image inventory

`main/opkg-catalog.json` is the published component catalog used for the personal image build. `main/opkg-seed.py` verifies every catalog file byte, size and permission in the assembled image before adding the corresponding standard opkg status/control/file-ownership records. Existing unrelated inventory is retained; replaced regular files have a single owner. A stale catalog or changed payload stops the build rather than claiming a version that does not match the files. Regenerate and promote the audited component catalog before building a changed image. Original ARM opkg recognizes the seeded inventory; ownership lookup and stale-payload rejection passed in an isolated root. This metadata check does not qualify a generic fresh DATA installation.

Existing installations can use the reviewed `tools/register-existing-components.lua` maintenance script with a matching signed catalog staged under `/tmp/hg633-opkg-enrol`. It refuses differing live files, verifies downloads, runs the normal opkg dry-run/install and confirms versions/file hashes without restarting services. It does not rewrite the opkg database manually.

## Source distribution and remaining limits

Corresponding native/TLS sources, known matching Linux baseline plus reviewed module/build overlays and Zapret source materials accompany public Releases. Every new archive member was checked against reviewed or known upstream source bytes; the embedded historical native archive was verified identical to its existing public Release. Personal inputs and proprietary DSP firmware are excluded.

The public feed supplies maintained components for an already compatible firmware. It is not a generic fresh installer or a promise that arbitrary OpenWrt packages work. Automatic per-board RF recovery before radio initialization is now implemented with private per-boot cache binding; factory-label password extraction remains a separate guarded step. Live same-board source/readback and synthetic clone/error tests passed; second-board/fresh DATA hardware validation remains pending. Source-only clones still require their documented native/local inputs.

## İsteğe bağlı eklentiler (r16)

`v3-ipv6-52-addons` kanalı aynı anahtarla imzalanır ve ana 8 paketlik kataloğu değiştirmez. Çekirdek bu kataloğu yalnız #52 kanalında ve hata olursa sessizce atlayarak okur. Her eklenti `luci/model/hg633addons.lua` içinde tanımlı yollarla sınırlıdır. Paketler `tools/build-addon-packages.py` ile `components/addons/` kaynaklarından üretilir; ayrıntılar `components/addons/README.md`. `hg633-usb-storage` (r31) yalnız r31 ve sonrası, `hg633-tailscale` (r37) yalnız r37 ve sonrası çekirdeklerin indiricisiyle indirilebilir.

## Çevrimiçi firmware güncellemeleri (r28)

Cihaz `https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/firmware/channel.json`
ve `channel.sig` dosyalarını `hg633-software-fetch firmware-channel` ile indirir; imza
`software-feed-signing.pem` anahtarıyla (RSA-2048, SHA-256) doğrulanmazsa kanal yok sayılır.

```json
{"schema":1,"release":"clean-52-candidate-20261128-r27","tag":"clean-52-candidate-20261128-r27",
 "notes":"https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/tag/…","summary":"…",
 "packages":[{"kernel":"<tam /proc/version>","name":"….bin","bytes":10226892,"sha256":"…"}]}
```

- Cihaz kendi `/proc/version` değerine eşit `kernel` alanlı paketi seçer; yoksa "bu cihaz için paket yok" der.
- Sürüm numarası (`-rNN`) kurulu sürümden büyük değilse güncel sayılır.
- Paket `https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/download/<tag>/<name>` adresinden indirilir; boyut ve SHA-256 kanaldakiyle aynı olmalı. Sonra elle yüklemeyle aynı hazırlık ve kurulum yolu kullanılır.
- Kontrol `hg633-time --watch` içinde, saat senkronlandıktan sonra 24 saatte bir (hatada 1 saatte bir) yapılır; sonuç `/tmp/hg633-fwcheck/status.json`.

Yayın: sürüm varlıkları GitHub'a yüklendikten **sonra**

```
python3 HG633-OpenWRT-Port/tools/publish-firmware-channel.py \
  --assets hg633-rNN-…/clean-release/assets --release clean-52-candidate-…-rNN \
  --tag clean-52-candidate-…-rNN --key hg633-main-current/private/software-feed-signing.pem \
  --packages-repo HG633-Packages --summary "…" --commit
```

ve HG633-Packages push edilir. Kanal varlıklardan önce yayınlanırsa cihazlar 404 alır.

## Catalog-defined add-ons (`v3-ipv6-52-extra`, r32+)

`hg633-software-fetch extra-catalog` fetches `v3-ipv6-52-extra/catalog.json`
and `.sig` (same key). It may hold only `hg633-addon-<slug>` packages; the
downloader accepts that name form and fetches the IPK from the
`hg633-addon-<slug>-<version>` release of HG633-Packages, verified by the size
and SHA256 in the signed catalog. `hg633addons.validate(c, true)` checks name,
dependencies (`hg633-core` plus optionally `hg633-network`, `hg633-doh`) and
that every file is inside the slug's paths. From r32 on, an add-on the
firmware does not know in either catalog is skipped instead of failing the
whole catalog. Build with `tools/build-addon-packages.py --extra`, publish with
`tools/publish-addons-feed.py --extra`.
Add-ons in this channel: `hg633-addon-led-effects`, `hg633-addon-home-panel`,
`hg633-addon-adblock` (DNS ad blocker; ships its own built `hg633-adblockd`
and static curl through `addon.json` `binaries`), `hg633-addon-wol`
(Wake on LAN), `hg633-addon-htop` (htop for the console, no page).
