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

## Remaining decisions and implementation

The source repository is private. GitHub release assets in a private repository require authenticated read access; public assets can be read without a token ([GitHub documentation](https://docs.github.com/en/rest/releases/assets)). The owner has been asked whether to keep sources private and use a separate public package repository, or keep packages private too. No repository visibility was changed, no personal Git credential was copied to the router and no artifact was published.

After choosing access: add signed catalog verification and bounded verified-TLS fetching; configure the permitted feed; implement the Software catalog UI with installed/available version, compatibility and real check/install actions; reuse package staging and rollback where applicable. Preserve manual application-update access. The current Software page has not yet been replaced and online package checking/installing is not implemented by this preparation commit.
