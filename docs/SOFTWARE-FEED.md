# HG633 software catalog preparation

## Observed starting point

The legacy Software page delegates to opkg 0.1.8. The device uses the old Backfire 10.03.1 kirkwood feed URL and retains an inherited opkg inventory. Maintained HG633 functionality is also installed outside that inventory through the bounded HG633 application format. An empty/download-failing package list is therefore not proof that every OpenWrt package is incompatible, and the inherited package list is not a complete inventory of the maintained implementation.

Package compatibility depends on target ABI, userspace dependencies and, especially for kernel modules, the exact matching kernel. Do not replace the old feed with an unrelated modern architecture or claim its packages were qualified.

## Prepared candidate, not an enabled feed

`tools/build-app-catalog.py` validates an existing HG633AP1 application bundle against the reviewed text-source bytes and native SHA256 pins in `main/required-local-files.json`. It emits a local `catalog.unsigned.json`, a copied application asset and a non-sensitive review summary. It neither signs nor publishes them and changes no device/opkg configuration. Unsigned output must not be treated as a trusted remote update catalog.

The first candidate represents one real maintained application bundle (143 files: 136 reviewed source files and seven explicitly pinned native files). Those are payload files, not 143 independently installable packages. Additional individually installable components need actual package boundaries, ownership/dependency handling and runtime validation; do not invent package entries or installed versions from the legacy opkg database.

```sh
python3 tools/build-app-catalog.py --package /path/to/applications-current.hgu --output /private/staging/hg633-feed
python3 tests/package-privacy.py
lua tests/update-privacy.lua
```

## Private calibration exclusion

Preparation found `usr/share/hg633-routing/wifi-rf.json` in the pre-existing application bundle. This is board-specific input and cannot be distributed as a shared application artifact. The application builder and receiver allowlists now explicitly reject it. The running device's RF profile is unchanged. Full personal firmware/root images remain private and must not be published as feed assets. These source changes do not imply a live replacement of the protected updater module.

The catalogue validator distinguishes actual embedded private-key blocks from generic PEM parser marker strings in statically linked TLS code. Every payload hash is checked. Native hash pinning is not a substitute for appropriate license notices before publication.

## Live implementation

The owner created the public distribution repository at https://github.com/ozgunokan/HG633-Packages. Source maintenance remains in the separate private source repository. The public feed contains signed versioned catalog metadata, the public verification key, checksums and Release assets for the application bundle and corresponding native source materials. Personal firmware, signing private keys, RF calibration and device/account settings are not published.

System > Software now displays only the maintained HG633 application bundle. Check for updates is a real authenticated POST that queues a bounded worker. The native ARM helper uses the existing pinned static curl/Mbed TLS stack with CA/hostname verification, HTTPS-only redirects, size limits and fixed GitHub destinations. The client verifies an RSA2048/SHA256 catalog signature against a compiled public key, validates its strict metadata/board/kernel identity, and rejects a generation older than the highest already accepted. Package download separately checks exact byte length and SHA256.

Download & review prepares the verified package with the existing ownership/space/path/hash checks and redirects to Application updates. It does not install or restart the router. Applying the prepared application update uses the pre-existing reboot/confirmation/rollback workflow. Tests stopped at preparation and cancelled it; installation and post-install boot of this new release were not performed. Cancelled previews return Software to READY; abandoned worker locks are recovered without releasing a prepared updater's own lock. Manual upload/rollback access remains available.

The old opkg download/install form is no longer routed by the Software page, including its historical configuration subpage. No unrelated modern feed was added. This first version is one managed application bundle, not independent upgrades for all inherited opkg packages or kernel modules. The displayed installed release is the updater's recorded release; maintenance file copies do not create a completed package-install record.

## Validation and reproducibility

- Fourteen catalog schema fixtures and receiver-side private-input rejection passed on the device's Lua 5.1.
- The actual ARM helper accepted a correctly signed fixture and rejected changed catalog bytes on the router.
- The same ARM binary fetched and verified the public catalog/package under QEMU/fakeroot with real HTTPS.
- Authenticated device HTTP tests verified the new page, JavaScript syntax, GET/bad-CSRF refusal, signed compatible catalog, full package download/preparation and cancellation.
- Browser visual inspection verified the source/available-release/compatibility fields and enabled review button. No package was applied.

The initial live test was interrupted by an external power disconnection. The owner confirmed this; no agent reboot/apply command was sent. The test was repeated after power recovery and succeeded. This is separate from any claim about a software-triggered restart.

`tools/build-software-fetch.py` requires the matching local static libraries produced by `components/doh-stage/build-engine.py` and the documented ARM musl compiler; it does not download or guess a new toolchain. Signing uses the private build-host key outside Git; only `main/native/software-feed-key.h` is public. Back up that private key securely. Package publication must run the reviewed-byte/native-pin catalog audit before signing and publishing. Never put a GitHub account token in the router or generated public files.
