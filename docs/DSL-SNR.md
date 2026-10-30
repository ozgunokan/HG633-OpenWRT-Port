# HG633 SNR research: 2026-10-30

No production SNR control is qualified. This is research evidence, not a tuning
recommendation or a production setter.

## New access path verified on the live device

The vendor ipcdrv module registers AF_NETLINK raw protocols 21 and 22 with
tri_dbg_u2k. Type 1 netlink messages forward a DSP debug packet via shared RAM
0x8000e000. This is separate from the ordinary libtriapi parameter namespace.
The DSP debug parser uses #tr# followed by big-endian u16 operation, u16 local
parameter, u32 data length and u16 sequence (14 bytes total). Operation 0 reaches
ProcessDbgGetValueRequest; operation 1 reaches ProcessDbgSetValueRequest.
The local PHY_CONFIG parameter is 48, four bytes. This is NOT ordinary ARM
libtriapi parameter 48 (one-byte trellis).

A live GET returned type 2, parameter 48, length 4, the matching sequence and
01010000: Trellis=1, LOS monitor=1, Training_margin raw=0. The line remained in
ShowTime and DSL-bound ping succeeded. The read-only probe is retained in
[tools/dsl-research/phy-readonly.c](../tools/dsl-research/phy-readonly.c).
It has no DSP SET path or arbitrary parameter/address option. Kernel type 0
unregisters only the matching client PID. Do not run alongside another debug
client: the vendor driver shares one debug-owner PID between these transports.
The probe is a research utility and is not part of a firmware package/startup.

## Authorized reversible trial and limitation

A separate private trial tool copied the existing Trellis/LOS bytes, wrote raw
Training_margin=9 and read back 01010009. It had a 150-second self-restore and
an independent shell cleanup path; no persistent setting or firmware was written.
A normal DSL disable/enable retrain was then requested. Training was observed,
but the device subsequently rebooted. No reboot command was issued. The owner confirmed no power/reset action. The exact restart mechanism
is unresolved. A control retrain at the original value completed without reboot. All RAM trial logs
were lost. Thus neither the trial synchronization result nor the autonomous
restore path survived as verified evidence. Do not report this as a working
9 dB target or as a proven firmware crash caused by the parameter.

After reboot, GET confirmed the exact original 01010000. Normal DSL startup
restored ShowTime, PPPoE CONNECTED, 64864/15353 kbps and 2/2 DSL-bound ping.
The physical meaning, scale and negotiated effect of Training_margin remain
unqualified. This test did not execute the DSP console setvnmargin command;
that command and PHY Training_margin must remain distinct.
The control retrain at original raw 0 reached ShowTime at 65062/15353 kbps
and SNR 8.0/15.5 dB in the same boot. PPP initially received PAP rejections;
restarting only its existing saved-profile client restored CONNECTED and 2/2
DSL-bound ping. Saved and active credentials matched; none were changed.
This narrows the fault but does not establish why the raw9 trial restarted.
Later explicitly authorized, smaller and isolated trials are described below. The
raw9 restart mechanism remains unresolved. No production payload, driver, kernel,
bootloader, factory data or saved WAN settings changed.

## Static check

Both native host and static ARM C11 builds passed -Wall -Wextra -Werror.
The native host codec selftest passed. Compile phy-readonly.c with C11 and warnings enabled. Its --selftest prints the
exact debug GET frame 2374722300000030000000005137 without opening a socket.
Only run the no-argument probe on this matched firmware and an idle debug channel.

The optional Xtensa MINU encoding used to examine the training consumer can be
checked against the [QEMU Xtensa ISA definitions](https://github.com/qemu/qemu/blob/master/target/xtensa/core-dc233c/xtensa-modules.c.inc).
A raw field clamp alone does not establish its effective physical units.

## Follow-up: setvnmargin and isolated runtime field

The matched DSP image contains a setvnmargin handler that reads/writes one signed
byte and prints `Current Vn Margin = %d dB`. A code-fingerprinted reserved-RAM
alias confirmed its live default was 10. An authorized bounded equivalent state
write changed 10 to 9 and restored 10; the console command itself was not invoked.
No immediate rate/SNR change was observed. A retrain reached 64748/15353 kbps,
SNR 8.0/15.5 dB, compared with 65062/15353 before and 64981/15353 after restoration.
The VN byte was not sampled throughout that retrain, so persistence during
training is unverified. This trial does not establish that setvnmargin is a
working target-SNR control, nor that all values are ineffective.

A smaller full-PHY trial at raw Training_margin=1 reached 76795/15353 kbps,
versus about 65 Mbps before and 65086/15353 after restoration. It did not reboot.
Unlike the earlier raw9 tool, this tool also released the debug-owner socket
immediately after SET, so the cause of the earlier restart cannot be isolated
from this comparison. A same-value full-PHY SET at 0 transiently changed reported
SNR to 4.8 dB without a rate change; the full setter has a reporting or runtime
side effect and cannot alone isolate the margin field.

To remove that confound, a separate guarded tool changed only the 16-bit runtime
Training_margin field from 0 to 1, leaving the normal PHY configuration at
01010000. The runtime value was read back as 1 at every retrain poll. Results:

| Phase | Downstream kbps | Upstream kbps | Settled SNR dB |
| --- | ---: | ---: | --- |
| Original runtime 0 | approximately 65000 | 15353 | 8.0 / 15.5 |
| Isolated runtime 1 | 76795 | 15353 | 8.0 / 15.5 |
| Restored runtime 0, retrained | 64775 | 15353 | 8.0 / 15.5 |

The runtime-1 observation lasted only 33 seconds of ShowTime. Downstream CRC,
FEC and errored seconds were zero at its end; inherited upstream CRC/FEC counters
were 1/58. This is short-term synchronization evidence, not a stability or
throughput qualification. No controlled download was performed during this
isolated trial. The earlier runner labeled AFTER_TRAFFIC is only a timed
snapshot, not evidence of a traffic generator. Its first variant aborted on an
overly short PPP-shutdown guard and must not be counted as a negative DSL result.

The original runtime 0 was read-back verified and retrained successfully. PPP
was closed gracefully before each DSL cut and restarted using the unchanged
saved profile after ShowTime. Final state: CONNECTED, 64775/15353 kbps, SNR
8.0/15.5 dB and 2/2 DSL-bound ping, without reboot during these follow-ups.
Temporary research executables and the private memory node were removed.

All writes were temporary, fixed-address, matched-code guarded and independently
restored. The raw value 1 has NOT been established as 1 dB, and the unchanged
reported SNR means a target-SNR adjustment is still unproven. No production SNR
slider, boot-time patch or persistent tuning was added. Further work requires
repeatability, controlled data traffic, longer error observation and clarification
of the DSP field's physical meaning and the earlier raw9 restart.

## Replication with real DSL-bound HTTPS traffic

The isolated runtime-field trials were repeated with fixed raw values 1, 2, 8
and then 6, each from original 0 and followed by verified original 0 restoration
and a normal retrain. The same boot survived all four trials. The matched-code
guard and 150-second automatic restoration remained active. The normal PHY
configuration stayed 01010000. Each trial observed 59 seconds of ShowTime and
automatically completed one 20 MB HTTPS download through the DSL path.

| Runtime raw | Downstream sync kbps | Attainable kbps | Downstream CRC / FEC at end |
| --- | ---: | ---: | --- |
| 1 | 76795 | 97504 | 0 / 0 |
| 2 | 76795 | 94920 | 0 / 3 |
| 6 | 72428 | 80340 | 0 / 1 |
| 8 | 65074 | 72764 | 0 / 0 |

Upstream sync stayed 15353 kbps. Value 8 closely reproduced the approximately
65 Mbps default0 result, while 6 gave an intermediate rate. Thus the response
is graded, not simply a zero/nonzero switch. This supports a training-margin
interpretation; it does not independently establish calibrated dB units. The
reported downstream SNR remained 8.0 dB in every case and must not be relabeled
as the written value. The attainable-rate figure is also a vendor estimate.

The raw6 trial's upstream CRC counter rose 1 to 3 and FEC 58 to 193; downstream
CRC stayed 0 and FEC reached 1. The other trials ended at inherited upstream
CRC/FEC 1/58. These short windows are not long-term stability evidence, and the
upstream counter window remains distinct from the modem's current session.

Every 20 MB transfer returned HTTP200 and curl exit0. Baseline and all trial
samples clustered around 41 Mbps, so faster negotiated sync has NOT yet produced
a demonstrated throughput gain. Lenovo's Wi-Fi link was 866.7 Mbps; HG633 saved
SQM rates were 90000/45000 kbps. A simultaneous raw6 download sample found CPU0
busy for 280 of 301 ticks, including 264 softirq ticks; this suggests a possible
forwarding bottleneck but does not isolate its cause. No queue, offload, wireless,
firewall or WAN-profile settings were changed to improve the benchmark.

After the last trial original runtime 0 was read-back verified, the line
retrained to 65012/15353 kbps, PPP returned CONNECTED and DSL-bound ping succeeded
2/2. Temporary probes, memory node and Lenovo management route were removed
after final checks. No firmware update, production SNR control, persistent tuning
or requested whole-device reboot was involved. Further qualification needs an
independent actual-margin measurement, longer error monitoring, a throughput
path without the observed ceiling, and a robust supported setter/startup lifecycle.

## Second-router SQM removed: real speed and display qualification

The owner identified SQM on the downstream OpenWrt router. Its saved limits were
45000/12000 kbps. At the owner's request that queue was stopped and its enabled
flag persisted as 0, preserving its other settings. NSS shaping qdiscs disappeared;
the HG633's own SQM and all WAN settings stayed unchanged. The earlier approximately
41 Mbps ceiling disappeared, so CPU activity alone did not establish its cause.

Two 20 MB HTTPS downloads per phase were forced over shop Wi-Fi and the HG633 DSL
path, excluding phone USB. All listed samples returned HTTP200, exact byte counts
and curl exit0. A larger 100 MB request returned 403 and is excluded, not treated
as successful throughput evidence; the helper now fails on HTTP errors.

| Runtime field | Sync Mbps | Actual 20 MB download Mbps |
| --- | ---: | --- |
| Original 0 | 65.0 | 55.16, 56.72 |
| 6 | 72.70 | 65.09,65.00 |
| 1 | 76.80 | 68.59,65.85 |
| 6, diagnostic repeat | 72.18 | 63.07,63.28 |

The actual transfer gain is now demonstrated in short samples. A separate 5 MB
zero-filled HTTPS upload measured 13.29 Mbps at original 0 and 13.37 Mbps during the
diagnostic raw6 repeat. The transient upload file and its per-host route were
removed in finally blocks. These short transfers do not establish sustained
maximum throughput or long-term line stability.

Downstream CRC/FEC at approximately one minute were 0/0 for the first raw6 and
raw1 trials, and 0/3 for the diagnostic raw6 repeat. Some upstream diagnostic
fields remained unavailable (-512) during the short raw6 windows, even while
bidirectional HTTPS worked; early zero upstream counters must not be interpreted
as proof of zero errors. The settled raw1 inherited upstream counters were 11 CRC
and 681 FEC, unchanged from that trial's baseline. Counter window semantics and
longer observation remain necessary for a stability assessment.

### The display conversion is corroborated; Training_margin units remain distinct

A fresh authenticated LuCI snapshot during raw6 showed 72703 kbps and SNR 8.0 dB,
with cache age 2.66 seconds. During raw1, the UI's pure transformation was also
checked against the exact same status sample: driver 80 became 8.0 dB at 76795 kbps.
This rules out a stale browser/UI conversion as the explanation for that value.

The matched vendor Average SNR Margin printer at 0x600f7694 reads signed 16-bit
line 0 fields at DSP 0x602d293c (DS) and 0x602d29fc (US). Its recognized load/dataflow
and software floating-point division helper 0x602b4f50 convert by 10.0 before the
%3.1f output. A separate guarded read-only RAM probe observed DS 80 both at
original runtime 0 and during raw6: the vendor diagnostic also corresponds to
8.0 dB. The display's 0.1 dB conversion is therefore corroborated; changing its
text to 6.0 solely because runtime 6 was written would misrepresent the source.
This does not independently calibrate Training_margin's physical units or prove
that the reported margin is an external measurement of the modified target.

The reviewable probe is
[average-margin-readonly.c](../tools/dsl-research/average-margin-readonly.c).
It opens only the operator-owned private /tmp/hg633-snr-mem node read-only, checks
48 exact bytes of the matched diagnostic code, and reads three fixed fields in
reserved DSP RAM. It has no SET, write mapping, arbitrary-address option, firmware
packaging or boot integration. Native and static ARM strict C11 builds passed;
the reviewed probe also passed the matched live read at original 0. Unavailable
-512 fields are printed as Unavailable, not as -51.2 dB. Do not run against an
unmatched firmware or infer generic support for another board/firmware version.

All three SQM-off trial sequences restored runtime 0, retrained and recovered PPP
without a device reboot. Final state was 64748/15353 kbps, 8.0/15.5 dB, CONNECTED
and 2/2 DSL-bound ping. Temporary executables, memory node and management route
were removed. Second-router SQM remains disabled as requested. No production
SNR setter or persistent tuning was introduced.

## 2026-10-31: offset reporting and showtime-monitor distinction

The read-only DSP probe now also accepts --showtime (fixed GET49) and
--selftest-showtime (prints its frame without opening a socket). The original
no-argument GET48 and --selftest behavior is preserved. No arbitrary parameter
or SET path was added. Both native frame tests and strict native/static ARM
builds passed. Live GET49 returned 0000000000: value 0, monitor disabled, timeout 0;
GET48 still returned 01010000. No showtime setter was executed.

Static tracing found the showtime setter's consumer at 0x600f2478. It copies an
enable byte, a threshold byte, and a timeout byte; the latter two use the low 8
bits of their configured 16-bit fields. A consumer at 0x602959c8 skips work when
disabled, otherwise compares a margin, increments a counter and enters a state
intervention path after the timeout. This is evidence of threshold monitoring,
not a second qualified training-target control. Live monitor-enable was 0; its
runtime timeout byte was 255 even though the configuration getter returned 0.
A configuration mirror must not be assumed identical to runtime defaults.

### Active calibration changes explain the apparently unchanged display

The calibration flag at DSP 0x602be834 was 1. The line0 offset bytes starting at
0x602be850 changed during one bounded repeat of the previously tested runtime 6.
No calibration flag/offset or monitor value was written by the research tools.

| Phase | Related initialization field | First signed offset byte | Reported DS | Sync kbps |
| --- | ---: | ---: | ---: | ---: |
| Original 0 | 90 | +10 | 79, then 80 before retrain | 64748 |
| Runtime 6 after retrain | 69 | -11 | 80 | 72424 |
| Original 0 restored/retrained | 89 | +9 | 80 | 64845 |

The full first four offset bytes were 10,10,9,9; then -11,-10,-11,-11; then 9,9,9,9.
The bound float stayed 8.0. At0x601ea4d0 the previously unsupported instruction
00bb23 is SEXT of an 8-bit value, not an unsigned offset. This encoding and its
7-bit sign position were cross-checked against the official
[QEMU Xtensa ISA definition](https://raw.githubusercontent.com/qemu/qemu/master/target/xtensa/core-dc233c/xtensa-modules.c.inc).
The report path integerizes a margin, subtracts that signed byte, adds 2, and has
a nearby comparison that normalizes a result strictly between target and
target+5 to the target. Using the observed initialization fields as the input gives these explanatory
examples (not a reconstruction of every instantaneous floating-point sample):

- 90-(+10)+2=82, then80;
- 69-(-11)+2=82, then80;
- 89-(+9)+2=82, then80.

This static arithmetic and reversible co-change strongly support why reported
8.0 dB can remain near the negotiated bound while training behavior and speed
change. The initialization field is NOT independently proven to be an
instantaneous external physical measurement. The complete live floating-point
source immediately before subtraction was not sampled. Thus this does not yet
justify presenting69 as a calibrated instantaneous 6.9 dB measurement, nor does
it establish a universal Training_margin dB scale. It does establish that using
only the final reported margin to judge the knob's effect is insufficient.
The baseline also reported 7.9 at one sample, so the display is not literally
frozen at 8.0 in all conditions.

A different offset print at 0x602843b0 is guarded by modes 3/5, whose diagnostic
labels are ADSL2/ADSL2+; mode 6 is VDSL2. Its narrow 54..59 correction must not be
mistaken for a generic user offset setter or assumed active on this VDSL line.
The shared calibration flag being 1 alone is not proof of every branch executing.

The repeated raw6 trial reached 72424/15353 kbps. Two 20 MB HTTPS downloads measured
63.72/64.64 Mbps and a 5 MB upload 13.63 Mbps. At 61 seconds of ShowTime downstream
CRC/FEC were 0/0; inherited upstream CRC/FEC remained 11/682. This is short-term
validation, not long-term stability qualification. The original 0 baseline had
11821 seconds of ShowTime with 3 downstream CRC and 27 FEC; that observation
qualifies only the unchanged default session, not the boosted margin setting.

After restoration, normal PHY configuration was 01010000, sync 64845/15353 kbps,
reported margins 8.0/15.4 dB, PPP CONNECTED and DSL-bound ping 2/2. The same device
boot survived this trial. Temporary executables, memory node and owned Lenovo
route were removed. No firmware flash, saved WAN modification, offset/monitor
write or persistent SNR tuning was performed. Sanitized evidence is in
[the margin-path report](../tests/reports/dsl-margin-paths-20261031.json).

### Further target/test-path checks on 2026-10-31

A later read-only baseline snapshot confirmed diagnostic mode 6 (VDSL2), runtime
Training_margin 0, TR100 flag 0 at DSP 0x604e2c16, BT Margin CRC flag 0 at 0x604e2c1a,
and two related case bytes 0. The calibration offset flag remained 1 and its first
four offset bytes were 9/9/9/9. No test flag, margin or line state was written.
Separate flag destinations and setter consumers do not establish that every
indirect algorithmic interaction is absent: these flags were not sampled during
the earlier raw6 retrain, so do not claim that live condition was proven too.

The VDSL margin-field decoder at 0x6023070c forms a context+0x1cf60 pointer and
extracts nine bits from offsets 0x10aa,0x10ac and0x10ae into fields 0x1082,0x1084
and0x1086. Adjacent log labels identify TARSNRMds, MINSNRMds and MAXSNRMds.
After copying MAXSNRMds, instructions at 0x6023081c..0x60230822 overwrite its
stored value with raw 0x1e0 (480). This demonstrates a local firmware policy
write to the maximum-margin field. Its exact physical encoding and live effect
are unqualified; do not call 480 an adjustable 48 dB target or confuse the maximum
limit with TARSNRMds. The decoder is not evidence of a local user target SET API.

The TR100/BT code contains explicit test gates, constants and compatibility
cases. No new generally usable target-margin control was qualified from them.
Searching byte patterns for offset 96 also produced many stack/table/other-struct
loads: decoding an instruction does not prove it addresses Training_margin.
The complete indirect/copy path that consumes that field remains unresolved;
no claim of exhaustive absence or generic control support is justified.

The read-only follow-up left the line at 64845/15353 kbps, ShowTime and PPP
CONNECTED with 2/2 DSL-bound ping. The temporary reader, memory node and owned
Lenovo route were removed. Reviewed production payloads and firmware images
were unchanged.


### Runtime 4 repeat and an exact field reader on 2026-10-31

A bounded runtime-only 0 -> 4 -> 0 trial reproduced the throughput gain while
also sampling the separate test flags during the boosted session. No saved PHY
configuration, calibration offset, monitor flag or firmware image was changed.

| Phase | Sync down/up kbps | Initialization field | First signed offset | Reported DS dB |
| --- | ---: | ---: | ---: | ---: |
| Original 0 | 64845/15353 | 89 | +9 | 8.0 |
| Runtime 4 | 76795/15353 | 58 | -22 | 8.0 |
| Original 0 restored | 64977/15353 | 90 | +10 | 8.0 |

During runtime 4, TR100, BT Margin CRC and both related case bytes were all 0;
mode was 6/VDSL2. Thus the observed gain did not require those test flags to be
set in that sampled session. This does not exclude every indirect interaction.
The first four offset bytes were -22/-30/-31/-14. The negotiated-bound-related
float stayed 8.0. The earlier reporting explanation remains consistent:
58-(-22)+2=82, normalized to80, subject to the previously stated instantaneous
sample limitation.

Two successful 20 MB HTTPS downloads measured 65.66 and 67.65 Mbps; a successful
5 MB HTTPS upload measured12.74 Mbps. At59 seconds of ShowTime downstream CRC,
FEC and ES were1/8/1; inherited upstream CRC/FEC remained11/682. These short
samples establish a real throughput change, not long-term stability. After
restoration, PHY was01010000, runtime Training_margin0, PPP CONNECTED and
DSL-bound ping2/2; the boot identity was unchanged. Temporary tools, the private
memory node and the owned Lenovo route were removed.

The offline LX106 decoder omitted windowed and several arithmetic instructions.
An analysis-only harness using the official QEMU DC233C ISA tables decoded
ENTRY, CALL8/CALLX8, RETW, MINU and SEXT. Linear decoding needs function-boundary
resynchronization and raw-data/literal-pool hits are not control-flow proofs.
A small symbolic scan was used only to find candidates; the important function
was then decoded again from its exact entry. The harness, bulk disassembly and
proprietary DSP image are not part of the source release.

One exact reader of Training_margin was located at0x601be4a0. It computes a
per-line pointer from0x602d236c, adds4 and reads offset0x10, i.e. the same line0
field0x602d2380 written by the previously identified setter. At0x601be636..639
it selects two paths:

- Runtime0: load a context field at offset0x1082, convert unsigned integer to
  double, divide by double10.0 (0x4024000000000000), narrow to float.
- Nonzero runtime: convert that unsigned integer directly to float through
  0x602b73cc and store it in the same local slot at stack+0x2c.

The local value later participates in comparisons against6.0 in the parameter
search. This proves a numerical auto/override distinction in this consumer;
it does NOT by itself prove this is the active VDSL target-setting path or
that every raw value is an externally calibrated physical target in dB.
Direct CALL8 sites include0x601c1993,0x601c1be9 and0x601c1ce7.

A strict native/ARM build and live read of the new fixed-address read-only tool
matched both code fingerprints. Runtime Training_margin was0 and reported DS
margin was80 (later79). The0x60322052 context target/min/max words were all0.
Two explicitly hypothetical VDSL context roots, using base0x602df3e0 plus
0 or0x140, addend0x1cf60 and field offset0x1082, also read0/0/0. These are NOT
validated active VDSL context addresses. The values may belong to unused,
different or transient contexts; zero does not establish which explanation is
correct. In particular, do not equate the0x41bf0 context used by this reader
with the0x1cf60 context in the separately identified VDSL parser. The latter's
actual live pointer and the complete VDSL consumption path remain unresolved.

[margin-context-readonly.c](../tools/dsl-research/margin-context-readonly.c)
contains no SET, write mapping, arbitrary-address option or startup integration.
It prints the hypothetical roots explicitly as candidates. The live follow-up
did not retrain or modify the line. No permanent SNR control or display
substitution was added on the strength of these incomplete context results.


### Qualified native PHY control, 2026-10-31

The later native PHY6 trial and persistent CLI succeeded. See
[the control and its limits](DSL-SNR-CONTROL.md). This supersedes the earlier
statement that no persistent training control had been added; external physical
margin calibration and multi-hour target6 stability are still unqualified.
