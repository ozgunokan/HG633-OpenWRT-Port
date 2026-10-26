# Automatic factory Wi-Fi key / consolidated Ubuntu workspace

The key is in a shared factory-data page at physical 0x07d20000, not the encrypted generic SLAVE defaultcfg. Stock getters read two key slots (0x128 and 0x218, 64-byte NUL-terminated fields); associated SSID fields are at 0x108 and 0x1f8 (32 bytes). The running device's repeated reads and both key fields matched the label supplied by the owner. No value or key hash is published. This is verified on this HG633 128 MiB / 2 KiB-page layout; other factory layouts are rejected rather than guessed.

`components/factory-wifi/factory_ro.c` uses the existing Linux 2.6.30 MTD partition's master read callback, with strict geometry/layout checks and its existing vendor lock. It exposes exactly one 2048-byte factory page via a root-only char node. It has no NAND initializer, program/erase callback, or writable interface. It holds the existing MTD device reference; it does not load a second controller alongside UBI. The native decoder compares two full reads and the two key fields, validates SSID/key field bounds, never prints the key and creates the private output with O_EXCL/O_NOFOLLOW/0600.

`hg633factory.lua` automatically loads the matching reader, creates the temporary root-only node, recovers the key, then removes the private temporary key/node and unloads its module. A fresh root seed alone contains factory.request plus an exact private wifi.factory-seed baseline. Before first radio startup, provisioning occurs only if the current settings still equal that fresh baseline. Both radio keys are assigned from that device's factory page. Existing installations or user-modified settings are preserved; application updates do not contain the request/baseline or saved Wi-Fi configuration. A requested fresh provision fails closed if factory reading is unavailable. No radio restart, password change on the running device, NAND boot flash, or reboot was needed to integrate/test this feature.

The build can additionally decode optional local `main/private/factory-wifi-record.bin` (exactly 2048 bytes) using main/factory-wifi.py. This now replaces the manually supplied label input for the owner's personal seed. A legacy optional factory-wifi-key.txt is a private fallback only when no factory record exists; if both exist they must match. Neither file, its content nor a secret-derived hash belongs in Git. Factory records contain other private board data too. Current personal build inputs remain necessary; this is not a generic clean-machine installer.

Build the omitted native inputs from source with:

```
python3 components/factory-wifi/build.py --kernel ~/hg633/hg633-maintenance-kernel --output main/payload
python3 tests/wifi/test-private-seed.py main/build.py
```

The matching prepared kernel/toolchain and other documented local inputs are still required. Native binaries are represented in main/required-local-files.json. Fresh DATA installation on hardware remains unverified; actual source reading and synthetic first-boot adoption/preservation/error paths were verified separately. DSL IP internet access also remains unverified.

Ubuntu organization: 221 project entries moved into `~/hg633/`, with no top-level legacy symlink clutter. Active source checkout is `~/hg633/HG633-OpenWRT-Port`; production is `~/hg633/hg633-main-current`; maintained kernel is `~/hg633/hg633-maintenance-kernel`. 28 cross-tree symlinks were rebased and 11 generated musl/pkg-config path files updated. Top-level inode/size preservation, clean Git source checks, prepared-kernel module compilation, musl/QEMU execution and the production build passed at the new paths. The local Windows SSH helper translates legacy home-root project paths to this workspace. Maintained Python build paths were rebased; pinned kernel overlay and historical reference-patch bytes were preserved. Historical archives retain their original contents and may require path rebasing if separately unpacked/rebuilt.

The private migration journal is ~/hg633/migration-20261027.json. Unreadable historical donor paths were moved intact, not rewritten or permission-changed. No old build archives were deleted.
