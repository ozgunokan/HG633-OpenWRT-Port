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
