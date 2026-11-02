# VDSL/PTM bridge mode

Implemented 2026-11-03. In Network > Interfaces > WAN choose DSL / VDSL (PTM), then DSL bridge. LAN4 is the dedicated downstream port. Wi-Fi, LAN2 and LAN3 remain on the management LAN; LAN3 retains its recovery address. The separate configurable switch/port editor remains deferred.

The provider VLAN is independent of LAN output tagging. Untagged output uses the downstream bare WAN port. Tagged output requires the corresponding VLAN interface on the downstream router. Output VID accepts canonical integers 1..4094; untagged mode clears it. The PPPoE account belongs on the downstream router. The modem has no Internet IPv4 lease, default route, NAT or MSS rewriting on `br-dsl`; it is not a routed Internet uplink for its management clients.

## Implementation

The owned bridge joins the existing PTM lower device and either `eth0.5` or a native CFE VLAN child. Preserve the stock port tagging behavior: changing ingress tagging to zero diverted tagged frames to the aggregate interface. A software 802.1Q child alone did not receive the required traffic.

Two owned normal CPU-delivery rules cover DSL ingress0 and physical LAN4 ingress11. Special PPP/ICMP traps can allow authentication/ping while hiding a broken UDP/TCP path; both ordinary directions are necessary. CFE handles and native children are journaled with boot/interface identities. A foreign bridge, moved port or ambiguous allocation is refused. Stop removes owned resources and returns LAN4 to `br-lan`.

Set the two-port bridge forwarding delay to zero, and verify BOTH kernel bridge-port states equal forwarding before reporting success. Earlier fast discovery trials ran during learning and produced false failures. Management INPUT is denied on `br-dsl`; the bridge has no management address or DHCP server. The matching kernel has bridge netfilter disabled, so the routed firewall does not filter transparent PPPoE frames. Automatic WAN SQM waits rather than shaping the bridge. Hardware routed acceleration is drained before WAN changes.

Save stages a draft; the upper-right pending summary includes protocol, output tagging and VID. The existing Save & Apply transaction applies, confirms after management reconnection, and commits. Failure/timeout restores the old WAN configuration; switching back to PPPoE tears down the owned bridge and restarts the modem PPP client. Existing DSL topology is reused for the same provider VLAN; the documented running-provider-VLAN-change restriction still applies.

## Hardware qualification

On the installed VDSL/PTM VLAN35 line:

- Untagged LAN4: downstream PPP authentication/IPCP, public ping, external DNS, HTTP and certificate-verified HTTPS passed. A downstream Wi-Fi client also passed DNS and HTTPS through a destination-specific route that excluded the laptop phone uplink.
- Tagged LAN4 VID35: downstream PPP IP, public ping, DNS, HTTP and certificate-verified HTTPS passed, including a repeat using the actual production WAN model.
- Provider VID35 to output VID100: the same actual-model PPP/IP/DNS/HTTP/verified-HTTPS checks passed. This qualifies translation for this pairing, not every possible VID/provider.
- Independent Wi-Fi management remained reachable. Automatic rollback restored LAN4 membership and the original modem PPP session. No firmware flash, reboot or SNR target adjustment was requested by these bridge trials.

ADSL/ATM, PPPoA, arbitrary output ports, every VID, bridge boot/power-cut reconstruction and long-duration bridge soak remain unqualified. Boot uses the existing DSL worker and the same bridge start path, but that is source coverage rather than a bridge-mode reboot test. Generated personal firmware, account files and client captures are not published.

Historical discovery-only results: [earlier bridge research](DSL-BRIDGE-RESEARCH.md). Sanitized checks: [hardware report](../tests/reports/dsl-bridge-20261103.json).

The bridge module is named `hg633wanbridge.lua` so existing signed-feed ownership rules already classify it as network code. No policy migration is needed to validate the new catalog on an older installation.

The installed signed core/network/DSL packages passed 97 live file hash checks. Authenticated HTTP tests exercised Save-only staging, summary fields, bridge commit, acknowledgement and return to connected routed PPP on the final package files. An unrelated pending SNR draft was preserved and not applied. Windows and Ubuntu private builds produced identical application and firmware hashes; neither personal image was published or flashed. [Package checks](../tests/reports/dsl-bridge-packages-20261103.json), [HTTP checks](../tests/reports/dsl-bridge-http-20261103.json).


WAN UI clarification: selecting DSL bridge shows a dedicated information panel before applying, identifying LAN4 as the bridge output, LAN4-to-router-WAN wiring, downstream PPPoE/VLAN setup, downstream Internet services and retained HG633 management DHCP. The uplink subtitle has an explicit DOM target so protocol changes can update it and toggle the bridge fields without an exception.
