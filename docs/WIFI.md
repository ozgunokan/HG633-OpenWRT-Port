# Wi-Fi profile and diagnostics (2026-10-27)

Current behavior: the owner reversed the DFS-off request. DFS channels and radar/CAC protection are enabled by default and by the fixed application profile; old saved off flags are normalized to enabled. Settings reset also enables them. No separate DFS enable/protection control is shown. The current installed profile is PA/channel 48/80 MHz, disable_DFS=0 and CAC_enable=1, with credentials, width and power preserved.

LuCI offers all channels in the selected vendor country table, including DFS channels through 140 for PA. Width validation is unchanged: 52 supports 80 MHz; 140 cannot form an 80 MHz block because the vendor country table lacks channel 144. Radar listening and rollback remain active for DFS channels. A protected 52/80 MHz hardware CAC completed during the earlier validation; weather-channel hardware operation is not tested. The old DFS-off experiment and resulting 52-to-36 driver fallback are superseded by this enabled profile.

Failure diagnostics retain only fixed categories and non-secret channel/width/country/runtime metadata. New apply clears stale diagnostics/countdowns. Raw exceptions and credentials are not logged. The original user-reported rollback cause remains unknown because the older worker discarded it.

PA remains the fresh seed, missing-country and reset default. PA and TR share the same vendor domain/channel table; this does not increase transmit power. Country/power restrictions and personal RF data remain unchanged.

Optional local private/factory-wifi-key.txt provisions this board's label key into both radios in a fresh personal seed. The key value and hash must never be committed. Saved Wi-Fi config and this private file are excluded from app packages; updating applications does not overwrite current credentials. Synthetic tests check private seed quoting, country-only changes and key validation.

Automatic label extraction from SLAVE is NOT implemented/verified: generic defaultcfg is encrypted and the per-device /config/factorycfg is absent from extracted root filesystems. No second NAND controller was loaded alongside UBI. These remain private-input personal builds; fresh DATA installation and DSL IP internet access remain unverified. No boot flash/reboot was performed for these changes.

Validation: 16 deterministic no-hardware Lua cases; 8 synthetic private seed checks; live driver readback/credential preservation; 6 light/dark desktop/mobile browser cases, DFS channel-list and 52/80 width checks, no DFS toggle, no settings POSTs and no browser exceptions.


## Automatic label provisioning implemented - 2026-10-27
The earlier unimplemented note is superseded: live factory-page recovery now matches the owner label. Fresh-seed guarded adoption and preservation/error paths pass synthetic tests; actual fresh DATA install remains unverified. See [factory key notes](FACTORY-WIFI.md).


## Automatic own-board RF - 2026-11-02
Radio startup and settings apply now preflight the current board's factory RF source. No personal RF profile is shipped in the seed or shared package; copied DATA profiles are recovered again on the next boot. Factory key provisioning remains separately guarded. See [factory recovery](FACTORY-WIFI.md) for matching layout and validation limits.
