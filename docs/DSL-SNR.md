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
Further writes are deferred until the restart is understood. No production
payload, driver, kernel, bootloader, factory data or saved WAN settings changed.

## Static check

Both native host and static ARM C11 builds passed -Wall -Wextra -Werror.
The native host codec selftest passed. Compile phy-readonly.c with C11 and warnings enabled. Its --selftest prints the
exact debug GET frame 2374722300000030000000005137 without opening a socket.
Only run the no-argument probe on this matched firmware and an idle debug channel.

The optional Xtensa MINU encoding used to examine the training consumer can be
checked against the [QEMU Xtensa ISA definitions](https://github.com/qemu/qemu/blob/master/target/xtensa/core-dc233c/xtensa-modules.c.inc).
A raw field clamp alone does not establish its effective physical units.
