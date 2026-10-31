# DSL status display

The dashboard and line-statistics page display sync/attainable rates in kbps.
Scalar SNR margin and attenuation use the firmware's tenths-of-a-dB convention:
80 becomes 8.0 dB, 151 becomes 15.1 dB, and 67 becomes 6.7 dB.
The original reports remain available for diagnostics. This does not validate
transmit-power units or the visibly invalid per-band SNR output of this firmware.

`Synchronized for` displays the ShowTime `STStart` counter in days, hours, minutes
and seconds. On the qualified live firmware, `TotalStart` and `STStart` advanced
by 34 seconds between samples while their difference remained 35 seconds.
Only a current, ready ShowTime sample with nonnegative STStart <= TotalStart is
accepted. It is neither router uptime nor the PPP session duration.

Estimated line distance uses downstream attenuation and the user-requested
heuristic: VDSL 25-30 m/dB, ADSL 70-80 m/dB. It is explicitly approximate;
wire gauge, frequency, joints and the reported attenuation definition affect it.
These coefficients are a configurable-code heuristic, not a measured cable length
or a universally validated VDSL conversion. No estimate is shown for missing,
zero, negative or sentinel attenuation, unknown modulation, stale or unsynchronized
samples. ADSL formatting fixtures do not qualify ADSL/ATM Internet forwarding.

[SpeedGuide's calculator](https://www.speedguide.net/dsl_speed_calc.php) describes
the effects of gauge/material/frequency and assumes 13.81 dB/km by default; it
does not establish a universal 25-30 m/dB VDSL conversion.

Run `lua5.1 tests/dsl/display-fixtures.lua` from the repository root. These pure
fixtures cover units, duration, technology selection, sentinel/missing values,
negative SNR, inactive lines and stale samples. They perform no network changes.


## Dashboard loading - 2026-10-31

The overview card now renders the last valid cached sample in the initial page and polls a separate compact authenticated JSON endpoint. Port MDIO and Wi-Fi queries in the full dashboard no longer delay the DSL card. Both dashboard JSON endpoints send an explicit Content-Length for the historical HTTP server.

The collector queries line status, firmware/DSP version and profile first, atomically publishes `overview.json`, and then collects the detailed counters. The compact cache uses the start of that measurement batch as its monotonic timestamp. It rejects another boot or future timestamps and marks samples stale after 45 seconds; collection refresh remains 15 seconds. It does not use a stale sample as proof of current synchronization. Detailed statistics keep their full snapshot and existing collection lock/time budget. No additional concurrent driver query path is introduced.

Live authenticated HTTP/1.1 checks after deployment returned complete DSL JSON in 0.286 seconds and full dashboard JSON in 0.481 seconds through the remote SSH route. An authenticated overview page check completed in 0.312 seconds. These are individual post-change observations, not a timing guarantee or measured before/after speedup. The isolated lifecycle tests verify that compact publication precedes slow detailed queries, cache reads issue no synchronous driver query, and driver removal, boot changes, future timestamps and stale samples are handled. A DOM fixture verifies the DSL card updates while the general dashboard request is still pending.

Run `lua tests/dsl/overview-cache.lua` (Lua 5.1) and `node tests/dsl/overview-loading.js` from the repository root. Existing display fixtures remain applicable. The device stayed connected, SNR target 6 was preserved, and no reboot or DSL configuration change was performed.


## UAS interpretation
UAS is copied from vendor cumulative totals, not measured PPP/Internet downtime. A read-only investigation confirmed the original CLI field mapping, unchanged UAS during continuous ShowTime and an upstream total larger than router uptime. Its vendor epoch remains unresolved. See [UAS investigation](DSL-UAS-COUNTERS.md).


## Optional signal attenuation
The Signal attenuation row uses the vendor Downstream/Upstream SignalAttn fields. The live firmware returned the unsupported sentinel 1023 in both directions while synchronized. The row is now omitted when both directions lack a valid reading; valid nonnegative readings, including zero, remain visible in dB with the existing divide-by-ten convention. If only one direction is valid, that reading is shown and the other remains Unavailable. No line-attenuation value is substituted. The original raw report stays available in diagnostics. This applies on each collection, so the row can return if the firmware later supplies a supported measurement.

Run `lua tests/dsl/signal-attenuation.lua`; the fixtures cover missing/unknown/sentinel/negative readings, valid zero and one-sided values, non-ShowTime states, unchanged line attenuation, and consumed fields not reappearing as generic rows. No line configuration is changed.

The owner-requested UAS presentation now hides the unqualified cumulative totals from the formatted table. Original values remain in the raw get-dsl-stats report; all other stability counters remain visible. Hiding this row does not resolve or reset vendor accounting.
