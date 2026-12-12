# VDSL/PTM bridge mode

Implemented 2026-11-03. In Network > Interfaces > WAN choose DSL / VDSL (PTM), then DSL bridge. LAN4 is the dedicated downstream port. Wi-Fi, LAN2 and LAN3 remain on the management LAN; the recovery address is now a shared br-lan alias, not a dedicated LAN3 interface (2026-11-04). The separate configurable switch/port editor remains deferred.

The simplified WAN page displays one DSL VLAN ID (35 on the tested line) and sends untagged output on LAN4. Configure PPPoE on the downstream bare WAN port without a VLAN ID. The backend retains separately tested tagged/translation support, but this page does not expose that advanced presentation. The PPPoE account belongs on the downstream router. The modem has no Internet IPv4 lease, default route, NAT or MSS rewriting on `br-dsl`; it is not a routed Internet uplink for its management clients.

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


## Simplified bridge page: untagged downstream - 2026-11-03

The owner clarified the intended default: enter provider DSL VLAN35 only on HG633, then use plain PPPoE without a VLAN ID on the downstream router. The WAN page now displays a single DSL VLAN field and always stages untagged LAN4 output (`bridge_tagged=0`, empty output VID) for bridge submissions. It does not expose the separate output-tagging/output-VID controls described in the earlier implementation sections. The information panel explicitly describes tag removal and the downstream bare-WAN PPPoE setup. Backend tagged/translation support and its historical tests remain intact, but this simplified page submits the owner's untagged presentation.

Existing saved/pending runtime settings are not applied or rewritten just by loading the page. A bridge Save/Apply submission selects this untagged presentation. The form fixture executes initialization, switching and actual request serialization, including a previously tagged value being replaced by untagged output while provider VLAN35 is retained.

## Management VLAN on LAN4 (r34)

Optional and off by default (`bridge_mgmt=0`, `bridge_mgmt_vid=4000`, valid 2-4094, different from a tagged output VID). When enabled, the bridge creates a native CFE child `eth0.5.<vid>` (`api/intf/add ... mapmode 4 matchmode 0`) with the LAN4 MAC and adds it to `br-lan`. Tagged frames with that VID from the downstream router reach the normal HG633 LAN (web, SSH, DHCP); untagged LAN4 traffic stays in `br-dsl`, whose INPUT is still dropped. Ordinary TCP/UDP from LAN4 depends on the bridge's existing `lan_fid` CPU rule (`mask 1 igr 2048`); without it only ICMP reaches the CPU, which was the cause of the first trial's TCP timeouts. `br-lan` keeps its 15 s forward delay, so the management port is not part of bridge readiness. Teardown removes it from `br-lan` and deletes the child before the bridge.

### Downstream OpenWrt setup

The management interface must use a VLAN device. An address on the plain `wan` device is sent untagged, crosses `br-dsl` to the DSL line and never reaches 192.168.50.1.

LuCI steps (OpenWrt 21.02 or later):

1. Network > Interfaces > Devices > Add device configuration: type `VLAN (802.1q)`, base device `wan` (the port that goes to HG633 LAN4), VLAN ID `4000` (the HG633 management VID). Save. The device is named `wan.4000`.
2. Network > Interfaces > Add new interface (for example `hg633`): protocol `Static address`, device `wan.4000`, IPv4 address `192.168.50.2`, netmask `255.255.255.0`. Leave the gateway and DNS empty: the default route stays on the PPPoE interface.
3. DHCP Server tab: tick `Ignore interface`. Otherwise dnsmasq offers leases on the HG633 LAN.
4. Firewall Settings tab: zone `wan` (LAN clients reach HG633 through masquerading) or `lan`.
5. Save & Apply, then check from the router: `ping -c3 -I wan.4000 192.168.50.1`. The web interface is at `http://192.168.50.1/`.

Older routers with a swconfig switch (Network > Switch page; `wan` is a switch VLAN such as `eth0.2`) also need the VID in the switch table, otherwise the switch drops the tagged frames and the interface shows RX 0:

1. Network > Switch > Add VLAN: VLAN ID `4000`, the CPU port that carries `wan` (for example `CPU (eth0)`) `tagged`, `WAN` `tagged`, all LAN ports `off`. Leave the existing WAN VLAN (for example VLAN 2: CPU tagged, WAN untagged) unchanged, or PPPoE stops. Save & Apply (the link may drop for a few seconds).
2. Use the switch VLAN device `eth0.4000` (CPU port name plus VID) for the interface instead of `wan.4000`; remove any separately added software VLAN device with the same name.
3. If the switch rejects VID 4000, tick `Enable 4K VLANs` when offered, or choose a small VID such as `100` on both HG633 and the switch.

UCI equivalent for step 1: `config switch_vlan` with `device 'switch0'`, `vlan '<next index>'`, `vid '4000'`, `ports '<cpu>t <wan>t'` (port numbers from the Switch page).

PPPoE keeps running untagged on `wan`; the VLAN device does not change it. Equivalent UCI (DSA routers):

```
uci set network.hg633dev=device
uci set network.hg633dev.type='8021q'
uci set network.hg633dev.ifname='wan'
uci set network.hg633dev.vid='4000'
uci set network.hg633dev.name='wan.4000'
uci set network.hg633=interface
uci set network.hg633.proto='static'
uci set network.hg633.device='wan.4000'
uci set network.hg633.ipaddr='192.168.50.2'
uci set network.hg633.netmask='255.255.255.0'
uci set dhcp.hg633=dhcp
uci set dhcp.hg633.interface='hg633'
uci set dhcp.hg633.ignore='1'
uci add_list firewall.@zone[1].network='hg633'
uci commit; /etc/init.d/network reload; /etc/init.d/firewall reload
```

(`@zone[1]` is `wan` in the default configuration; check it first.) A `dhcp` client on `wan.4000` also works when `defaultroute 0` and `peerdns 0` are set.

Clock: in bridge mode the modem itself has no Internet, so NTP never synchronizes. While neither NTP nor a browser has set the clock in this boot, `hg633_changes_status` reports `clock_unsynced` and any authenticated page sends the browser clock once (`hg633_time_apply` action `browser`); the current boot's WAN/DSL event lines are corrected as after a first NTP sync. NTP still runs and takes over if it becomes reachable.

Teardown deletes the CPU flow rules through `/v/cli/hg633/local_cpu_delete` (`hi_kernel_sdk_iflow_deletecmd`). Earlier releases never installed this descriptor, so leaving bridge mode failed with `invalid filepath`; the bridge module now writes it on demand. Flow rules are reference counted: adding the same key twice returns the same fid and needs two deletes.

Hardware check (2026-12-11, test device, LAN1 standing in for the DSL lower device): bridge start/stop with management VLAN 4000, PC tagged VLAN 4000 on LAN4 reached ping/SSH/HTTP at 192.168.50.1, all three bridge ports forwarding, clean teardown.

Real DSL check (2026-12-11, r34 candidate on a VDSL line, downstream OpenWrt): PPPoE on untagged `wan` carried internet while `wan.4000` with 192.168.50.2/24 opened the HG633 login page at 192.168.50.1. The first attempt failed because the static address was on the untagged `wan` device.

Second downstream router (2026-12-12, swconfig switch, `wan` = `eth0.2`): a software VLAN `eth0.4000` alone received nothing (RX 0); adding switch VLAN 4000 with CPU eth0 and WAN tagged made 192.168.50.1 reachable.
