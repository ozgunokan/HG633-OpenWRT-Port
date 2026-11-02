# DSL bridge qualification ? 2026-10-31

**Historical report:** superseded by the [implemented and live-tested bridge mode](DSL-BRIDGE.md) on 2026-11-03. The remaining text records the earlier discovery-only state.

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

## Requested bridge VLAN behavior

The owner requested a tagged bridge output as well as the untagged output used in the discovery trial. This is an implementation requirement, not an enabled or hardware-qualified setting.

Keep the ISP-facing DSL VLAN separate from the downstream LAN presentation:

| Setting | Planned behavior |
| --- | --- |
| DSL VLAN ID | ISP service VLAN; preserve the configured service (35 on the tested line). |
| Bridge output port | Explicitly selected and removed from the ordinary LAN bridge while active. LAN4 is the only port exercised so far. |
| Output tagging | Untagged or tagged; make the selection visible in the saved changes summary. |
| Output VLAN ID | Required for tagged output, canonical integer 1 through 4094; ignored and cleared for untagged output. |

Examples: DSL VLAN35 to untagged LAN4 means downstream PPPoE runs on the bare WAN port. DSL VLAN35 to tagged VLAN35 on LAN4 means downstream PPPoE runs on its WAN VLAN35 interface. The provider VLAN must be applied exactly once; do not inadvertently produce stacked VLAN35 tags. A different downstream VLAN ID is a translation requirement and must remain unavailable until separately qualified, rather than being inferred from the untagged result.

The tagged path must be tested in both directions, including discovery/session traffic, untagged isolation, rollback and reboot reconstruction. The vendor CFE can strip ingress tags before Linux sees packets (see `hg633wanlink.lua`), so creating a software 802.1Q child alone is not evidence that tagged bridging works. Do not expose an operational tagged selector until its CFE mapping and management/recovery path pass hardware checks. No switch-wide VLAN editor is implied by this request.
