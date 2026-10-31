# DSL bridge qualification ? 2026-10-31

This is a research result, not a production bridge mode. No persistent bridge setting or UI selector was enabled.

The physical LAN4 port is `eth0.5`; the currently qualified VDSL/PTM VLAN35 endpoint is `dsl_wan.35`. A temporary Linux bridge between these two endpoints carried a PADI sent by the downstream OpenWrt router and its matching ISP PADO reply. Two trials returned PADO on the first attempt (83-byte received frame). A baseline without the DSL bridge returned no PADO.

A temporary, explicitly owned CFE CPU delivery rule for the downstream router's destination MAC was used. Its numeric rule handle was retained and deleted during rollback. This does not establish a general hardware forwarding implementation or arbitrary switch/VLAN support.

## Management and rollback

The regular SSH daemon listens on the saved LAN and LAN3 recovery addresses, not all local addresses. Adding a bridge IP alone therefore does not create an SSH management endpoint. A second trial started a separately bound SSH listener, but TCP connection establishment to that bridge address still failed while ICMP and PPPoE discovery succeeded. The remaining packet path/filter cause is unresolved; do not describe the listener binding alone as a complete fix.

The independent 240-second watchdog restored LAN4 to `br-lan`, removed the owned CFE rule and temporary input chain/bridge, and restarted the original DSL PPP connection. A separate Wi-Fi management connection confirmed the completed rollback and connected WAN. After returning the laptop to its original Wi-Fi network, the downstream router reached both HG633 and the public ping target with 3/3 replies each (public RTT 6.4?7.9 ms in the final check). Temporary downstream management aliases and PPP test option files were removed. No reboot, flash, saved WAN change, or SNR adjustment was performed.

On this historical nixio build, `open` permissions use octal text such as `"600"`; file duplication uses nixio descriptor objects (`nixio.stdout`, etc.). A launcher that returns a PID is insufficient evidence: verify the worker, its log and a successful rollback. Wi-Fi network discovery may require a disconnect and fresh scan; a scan while associated only showed the current network.

## Still required

- Keep a verified independent management route throughout transition; diagnose TCP access with interface-specific firewall counters and listener state before another PPP session trial.
- Establish PPP authentication and IPCP on the downstream router, then verify DNS, TCP, HTTPS and LAN client forwarding through that PPP interface. Discovery alone proves none of these.
- Define ownership, apply/rollback, startup, DHCP isolation, management isolation and routing/offload/SQM interaction before integrating a persistent UI mode.
- Qualify tagged/untagged presentation and reconnect behavior. Only the temporary VDSL/PTM VLAN35/LAN4 pairing was exercised; ADSL/ATM and arbitrary ports remain unqualified.

The separate port/VLAN switch editor remains deferred. Private live scripts, addresses, client MACs, credentials and raw captures are not part of this repository.

## Discovery probe

`tools/dsl-research/pppoe-discovery.c` is an optional research executable for a downstream Linux/OpenWrt host. It uses the fixed `eth0.2` interface, needs raw-packet privileges, sends no credentials and never creates a PPP session or changes routes. It accepts only bounded PADO frames addressed to its own MAC with matching Host-Uniq and a zero discovery session ID. It is not a generic network configuration command.

Build and validate without device access:

```sh
cc -D_DEFAULT_SOURCE -std=c99 -Wall -Wextra -Werror tests/dsl/pppoe-discovery.c -o /tmp/hg633-pado-test
/tmp/hg633-pado-test
```

The refactored reviewed probe is covered by ten reply-validation checks. The live PADO observations used its earlier private equivalent; they do not claim a deployment of the refactored source. No generated binary is committed.
