# Wi-Fi profile and diagnostics (2026-10-27)

The owner explicitly requested DFS radar detection/CAC disabled by default, without an extra UI toggle. The installed profile is PA, channel 48, 80 MHz, disable_DFS=1 and CAC_enable=0. The driver moved a DFS-channel candidate to channel 36 when DFS was disabled; that candidate was NOT committed and was rolled back. Non-DFS channels are therefore offered for the disabled default profile. This is separate from channel-bonding availability: channel 140 cannot form 80 MHz with this vendor table because channel 144 is absent. Country/power limits and personal RF calibration remain unchanged.

Before the override, a protected 52/80 MHz candidate completed hardware CAC. The old reported rollback cannot be attributed conclusively because the old worker discarded the cause. New failures use fixed, non-secret reason categories, clear stale state and show the reason in LuCI. No raw exception text or key material is logged by this diagnostic.

New/missing normal profiles default to DFS protection off. An old saved DFS-channel configuration with no new field is interpreted as protected for migration/rollback compatibility; this prevents invalidating an old config before a replacement is confirmed. This device was explicitly migrated and confirmed to the disabled non-DFS profile. Settings reset restores off.

Country defaults to PA for fresh seed, reset and missing-country values. PA and TR map to the same vendor domain/channel table; this does not increase transmit power.

Optional `private/factory-wifi-key.txt` in the production build directory provisions this board's label key into both radios in a fresh personal seed. Only printable 8-63 byte keys are accepted, UCI quoting is escaped, and only the two key fields change. This private file, its value and its hash must never be committed. App packages exclude saved Wi-Fi config and this input, so updating the running application does not replace credentials. Existing private seed keys are retained if the input is absent. These are local-input personal releases, not generic fresh-install images.

Automatic extraction of the label key from SLAVE is NOT implemented/verified. Extracted defaultcfg is encrypted; the per-device `/config/factorycfg` is not present in the extracted root filesystem. No second NAND-controller module was loaded while UBI is mounted. No NAND boot flash/reboot or fresh DATA-install validation was performed.

Validation: 16 deterministic Lua model cases without hardware access, 8 private seed cases with synthetic keys, real driver readback/credential preservation, and 6 desktop/mobile light/dark UI cases with zero settings POSTs and zero browser exceptions. Weather DFS operation remains untested. DSL IP internet and fresh DATA installation remain unverified.
