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

## DFS hardware investigation - 2026-11-22

The earlier live profile above is historical. The currently connected board passed factory RF readback. Channel 100/80 MHz was accepted by the stock 8812E driver (DFS 1.0.21), but the kernel reported `rtl8192cd_dfs_det_chk 592 DFS detected` during CAC and the guarded worker restored the prior settings. This does not distinguish actual radar from a false positive.

Channel 52/80 MHz completed CAC twice with radar=0, disable_DFS=0, CAC_enable=1 and transmission unpaused. The second run was committed and observed for another 30 seconds. Other radio settings and factory RF were preserved. No radar bypass, threshold change, driver/kernel patch, flash or reboot was performed. This establishes a working DFS configuration on this board; it does not resolve channel 100 or prove that every DFS channel works. See [sanitized hardware report](../tests/reports/dfs-investigation-20261122.json).

### Temporary DFS/CAC switch verification - 2026-11-22

An explicitly requested, short, memory-only test set disable_DFS=1 and CAC_enable=0 while requesting channel 100/80 MHz. Both switches read back as requested, but all six samples reported actual channel 36/80 MHz. Thus the switches disable scanning but do not make this stock driver operate on channel 100. No country table, power limit or radar threshold was changed. The exact original Lua module was reloaded, the saved configuration remained byte-identical, and channel 52/80 MHz was restored with DFS enabled and CAC completed. No permanent bypass or new firmware was installed.

### Independent CAC/detector test - 2026-11-22

The fallback result above applies to disable_DFS=1, which also excludes DFS channels. A separate memory-only test kept disable_DFS=0 and independently set CAC_enable=0, det_off=1 and dfsdbgmode=1 before radio startup. All six samples over 12 seconds reported channel 100, currentWorkingBW 80 MHz, interface up and TX unpaused. This verifies a driver test mode that retains the requested channel; it is not a client reception/throughput test or long-term validation. Radar=0 while detection is disabled cannot establish absence of radar.

The exact original module and saved configuration were preserved. Channel 52/80 MHz was restored with DFS/CAC enabled and completed CAC; det_off and dfsdbgmode were read back as zero. No persistent bypass feature, binary driver patch, firmware update or reboot was installed for this investigation.

## Persistent radar policy option - 2026-11-22

The 5 GHz page now has an explicit Radar protection checkbox. New/unspecified profiles default to enabled. Enabled uses disable_DFS=0, CAC_enable=1, det_off=0, dfsdbgmode=0. Explicitly disabled uses disable_DFS=0, CAC_enable=0, det_off=1, dfsdbgmode=1: the country channel list stays available while CAC and detection are independently bypassed. Switching back to enabled resets all four driver controls. Country tables, calibrated power limits and per-board RF remain unchanged.

The saved choice is used by both settings apply and normal Wi-Fi startup. Disabled mode verifies requested runtime channel/width and TX readiness after a bounded startup wait; failure restores the prior profile. The UI describes this as experimental. This mode bypasses radar protection; a zero radar flag in this mode is not evidence that no radar is present. Existing CAC/radar rejection tests still cover enabled mode. Fresh clean-image profiles keep protection enabled.

Persistent-option hardware validation: the saved channel 100/80 MHz with protection explicitly disabled passed guarded apply and a 30-second post-commit observation. Running the normal hg633-wifi-start entry point reapplied the same saved profile with interface up and TX unpaused. Driver controls read back as 0/0/1/1 (disable_DFS/CAC_enable/det_off/dfsdbgmode). Wi-Fi configuration bytes and device boot ID were unchanged by startup; factory RF verification passed. The live LuCI checkbox showed the saved off state. Client throughput and long-term stability remain unverified. The earlier temporary-test-only statements above are historical; the persistent option is now included in r11.
