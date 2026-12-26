# HG633 training margin control

The matching HG633 1.02.39 / G3_01.52.09 now has a persistent, root-only training
control using the vendor PHY API. It does not patch reserved DSP RAM or firmware.
The selectable range is `auto` (raw0) or canonical integers `1` through `45`.
Other values and noncanonical input are rejected. Live line/throughput qualification
was performed with6; the wider 1..45 software range does not qualify every target on every line. The PHY field is BE16; representability and readback do not prove successful training at a high target.

```
hg633-snr status
hg633-snr set 6
hg633-snr set 10
hg633-snr set auto
```

**Since r44 the target is saved first and always kept, in PPPoE and bridge mode;
see "Direct save (r44)" below.** The paragraph that follows describes r43 and
earlier.

`set` requires the saved active VDSL/PTM PPPoE profile. It closes only the owned
PPP client, disables the DSL line, preserves Trellis/LOS configuration while
changing the training field, checks exact PHY readback, retrains, restarts the
same WAN profile and verifies PPP plus DSL-bound ping. It saves the target only
after these checks. A normal operation error attempts to restore the previous
runtime target and WAN session and reports a rollback failure explicitly.
An OS crash or forced process kill is not an atomic cross-device transaction.

The saved setting is `/etc/hg633/dsl-snr/target`. The existing DSL WAN startup path
applies the saved nonzero target after runtime preparation and before its first line enable.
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


## Browser control added on 2026-10-31

Status -> DSL Statistics now contains a Training margin target card. Its list
contains Auto plus1..45, with the allowed range shown below. Saved target and
active target update from the authenticated status API. The separately reported
physical/normalized SNR table remains driver-sourced.

Save stages only the target in the existing pending-changes queue. Save & Apply
and the upper-right pending dialog use an asynchronous worker and poll its
operation ID until COMMITTED or explicit failure. Applying does not hold the
initial HTTP request open. The buttons are grouped at the right. Normal query
collection is excluded during target changes, and another pending apply cannot
steal the global lock while the SNR operation is running.

The native target parser/BE16 codec passed all0..10 and invalid-input fixtures.
61 mocked Lua checks cover range, lifecycle rollback and asynchronous success/
failure. Live authenticated HTTP checks passed page rendering, JavaScript syntax,
CSRF rejection, invalid-range rejection, Save10 while active6, discard of that
owned fixture, and asynchronous same-target6 completion. The queue response was
0.392 seconds. An explicit JSON Content-Length fixes an initial incomplete
chunked response from the historical HTTP server. The browser visibly showed
saved6, active6, all11 choices and adjacent Save/Save & Apply buttons. This UI
follow-up did not request a different live target or a DSL retrain.


## Software range extension - 2026-11-02
The UI, Lua validation/saved settings, CLI and native canonical parser now accept Auto (0) and integers 1..45. The native baseline guard also accepts 45 so switching back from a high target and rollback are possible. Unknown values above 45 and malformed/noncanonical inputs remain rejected. Trellis/LOS bytes, transport framing, restart verification and rollback behavior are unchanged.

The target is a requested vendor training control, not a promise that the separately reported physical SNR will equal it. High reported margins on other modems do not qualify high target settings on this PHY. Targets above the previously tested range have not been line-qualified; this change must not be described as a successful live 30/40/45 test. The current line target is not changed by deployment.


## Owner field confirmation - 2026-11-03

The owner reports setting the training target to 20 on the live DSL line. The separately displayed SNR margin rose to approximately 20 dB and the synchronization speed decreased. This is a positive owner-observed field result for target20, beyond the earlier target6 tests; the control changes the physical training outcome rather than only the selected UI value.

This observation was supplied by the owner, not independently captured by this agent. Exact before/after rates, direction-specific margins, retrain duration and error/soak measurements were not supplied. It does not qualify targets30/40/45 or guarantee exact target-to-reported-margin equality on other lines. The earlier deployment report records its historical unchanged6 state and is not the current user-selected target.

## DSL bridge mode (r34)

In DSL bridge mode the PPP session belongs to the downstream router, so the modem cannot verify Internet access through it. A bridge-mode change saves the new target first, resynchronizes the line with it and rebuilds the owned bridge after ShowTime. There is no traffic check, no confirmation dialog and no automatic return to the previous target; a missing ShowTime within 120 seconds is reported as a warning in the result while the saved target stays. The PPPoE profile keeps its own Internet verification and rollback.

An earlier r34 build waited for bridge traffic and asked Keep these settings / Revert now with a 120-second countdown; the owner asked to save directly instead (2026-12-12).

## Direct save (r44)

The owner asked for no rollback at all. A user's target kept returning to Auto: in PPPoE mode r43 required ShowTime within 120 seconds, then CONNECTED plus a ping of 1.1.1.1 in about 20 tries, and otherwise restored the old target. With WAN6 enabled this failed every time, because `hg633wan.program()` took its "only IPv6 changed" shortcut and never restarted the closed PPP client.

`set` now writes the target first. If the DSL WAN is active and the value differs, it closes PPP, disables the line, sets the PHY field, enables the line, waits up to 120 seconds and always restarts the WAN (`program(cfg,{restart=true})`, which skips the shortcut). A failing step becomes `warning` in the result; nothing is undone. Without an active DSL WAN the target is only saved (and written to the PHY if the driver is loaded). `last` holds the previous target and the sync rates before and after.

## Why the margin stays at 8 dB

Live VDSL2 line (17a, bridge mode), read on 2026-12-26: with Auto 64169 kbps (attainable 71832), with target 3 76795 kbps (attainable 90304), CRC errors about 20 per hour before and 100 in the first 90 minutes after. Both showed a downstream SNR margin of 8.0 dB. Target 6 earlier: 64993 to 72544 kbps, also 8.0 dB; target 20: about 20 dB. So the target works, and the DSP reports a normalized margin for low targets. With an active nonzero target the SNR row shows the reported downstream margin, labelled as reported, and the selected target beside it. The page also shows the sync rate change.
