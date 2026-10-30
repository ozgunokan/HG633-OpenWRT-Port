# HG633 training margin control

The matching HG633 1.02.39 / G3_01.52.09 now has a persistent, root-only training
control using the vendor PHY API. It does not patch reserved DSP RAM or firmware.
The initial qualified choices are `auto` (raw0) and training target `6`.
Other values are rejected, including experimental values from earlier research.

```
hg633-snr status
hg633-snr set 6
hg633-snr set auto
```

`set` requires the saved active VDSL/PTM PPPoE profile. It closes only the owned
PPP client, disables the DSL line, preserves Trellis/LOS configuration while
changing the training field, checks exact PHY readback, retrains, restarts the
same WAN profile and verifies PPP plus DSL-bound ping. It saves the target only
after these checks. A normal operation error attempts to restore the previous
runtime target and WAN session and reports a rollback failure explicitly.
An OS crash or forced process kill is not an atomic cross-device transaction.

The saved setting is `/etc/hg633/dsl-snr/target`. The existing DSL WAN startup path
applies a saved6 after runtime preparation and before its first line enable.
Default installations without this file retain automatic mode. Runtime application,
saved6, and idempotent startup application were checked on the device. A full
power-cycle with this new hook has NOT been performed; no reboot was needed to
install the feature. ADSL is not qualified by these VDSL tests.

Diagnostics return `DSL_QUERY_BUSY_SNR_CHANGE` while the SNR lifecycle owns its
lock; a three-second drain lets earlier bounded queries finish. This avoids
interleaving normal diagnostics with the vendor debug client, whose owner is
shared between debug transports. Manual stock debug clients must also be kept
out of a change operation.

## Hardware evidence on 2026-10-31

- Native PHY API 0 -> 6 -> 0: 72544/15353 kbps under6, 64993/15353 after restore.
- Two successful20 MB HTTPS downloads under6:64.13/63.94 Mbps;5 MB upload13.69 Mbps.
- The temporary6 trial had0 downstream CRC/FEC/ES at57 seconds of ShowTime.
- Persistent command `set6`:72952/15353 kbps, saved/runtime6, PPP and ping verified.
- At238 seconds of that session, downstream CRC/FEC/ES remained0; reported SNR
  was8.0/15.5 dB. Upstream counters can retain earlier events and were not all0; they did not increase between79 and238 seconds.
-24 isolated Lua lifecycle checks passed, including failed Internet rollback,
  invalid input, locks, saved startup, and Ethernet-profile exclusion. Live query
  exclusion and unsupported-target rejection also passed.

An initial CLI attempt exposed an SSH PATH omission in the old WAN module.
The runtime field returned to0, but PPP restart failed because `ifconfig` was not
found. The CLI now sets its own fixed PATH. PPP was recovered and the corrected
command completed successfully. This failed attempt is not counted as a pass.

These are short hardware checks. Multi-hour stability at target6, fresh DATA
installation and a power-cycle of the new startup hook remain separate tests.

## Target versus reported margin

The firmware can normalize the reported average margin against another bound.
The requested training target and displayed average SNR are separate values;
the feature does not replace the driver's reported8.0 with a fabricated6.0.
Earlier direct-runtime tests and the native PHY6 test both gave a real sync and
throughput increase despite that normalized average. The complete reported
instantaneous physical margin is not externally calibrated by these tests.

Additional exact readers were found at0x6021c580,0x60225410 and0x6023ead8.
They select a default value for raw0 and a numerical override for nonzero input.
The first path passes the float to0x60177a94, which logs `TargetSnrm` in tenths
and uses it in rate-allocation arithmetic. The0x60225410 path also has a mode-bit
branch that ignores the override and keeps the received target. These conditions
must not be described as universal behavior across all modes and lines. Earlier
all-zero candidate context reads did not prove that the feature was unavailable.
The native API live trial is the functional qualification for this VDSL line.

## Source and private build input

- Native transport: `main/native/dsl-phy.c`.
- Lifecycle: `main/payload/usr/lib/lua/luci/model/hg633snr.lua`.
- CLI: `main/payload/usr/sbin/hg633-snr`.
- Startup: existing `hg633dslwan.prepare` after runtime preparation.
- Tests: `tests/dsl/snr-control.lua`; run with the source path as its argument
  using the matching Lua5.1 runtime. All test I/O is mocked.

Compile the native helper with the documented local ARM musl compiler:

```
$CC -std=c11 -Wall -Wextra -Werror -Os -static main/native/dsl-phy.c -o /tmp/hg633-dsl-phy
```

Install that local output into the PRIVATE production payload as
`usr/sbin/hg633-dsl-phy`. The native binary is omitted from Git and pinned in
`main/required-local-files.json` and `main/dsl-wan-dependencies.json`. Existing
local inputs are still required; this does not create a generic fresh-install
image. The application package includes these application files; it does not
include the user's saved target file, WAN account data, RF data or SSH keys.
