# IPv6 feasibility: read-only inspection, 2026-11-02

IPv6 is not implemented or enabled in the maintained image. No production configuration, PPP option, module, route, firewall rule or live service was changed during this inspection. No new PPP session or IPv6CP negotiation was started. The existing PPP interface remained UP/RUNNING and the boot identity was unchanged before/after inspection. This is a feasibility assessment, not end-to-end qualification.

## Observed baseline

- The reviewed `kernel/overlay/.config` and matching prepared production kernel both contain `# CONFIG_IPV6 is not set`.
- The running device has no `/proc/net/if_inet6`, no IPv6 sysctl tree, and no installed IPv6 module, IPv6 firewall utility, DHCPv6 client/server or RA daemon found by the bounded inventory probe.
- The matching PPP 2.4.4 binary contains `+ipv6`, `noipv6`, `ipv6cp-` and `ipv6-up` option/hook strings. This is evidence of userspace support, not successful kernel or ISP negotiation. Saved/generated WAN options currently do not request IPv6 and no IPv6CP evidence was present in the inspected PPP log.
- `hg633wan.lua` manages an IPv4 WAN configuration. It needs explicit IPv6 lifecycle and PPP up/down integration; adding a checkbox alone provides no connectivity.
- The CFE PPP capture code includes protocol ID36 for IPv6CP. It does not prove forwarding of IPv6 session data or DHCPv6/ICMPv6 operation through the vendor data path.
- The matching kernel IPv6 Makefile also builds `inet6_hashtables.o` into the kernel when IPv6 is modular. Its five exports (`__inet6_hash`, `__inet6_lookup_established`, `inet6_lookup_listener`, `inet6_lookup`, `inet6_hash_connect`) are absent from the current kernel Module.symvers. A normal ipv6.ko built for an IPv6-enabled kernel cannot be assumed to load into this running IPv6-disabled image. No experimental module was loaded.

## Proposed implementation and qualification

1. Prepare a separate kernel candidate with IPv6 and matching IPv6 netfilter/connection tracking support, preserving the vendor ABI. Audit exports, conditional structure layouts, native driver compatibility, bootstrap size and memory requirements before hardware loading. Do not change the active prepared production config merely to build an experiment.
2. Build compatible IPv6 address/route tools, an IPv6 firewall utility, a DHCPv6 client with prefix delegation and an RA/DHCPv6 service for LAN. Select versions/source changes compatible with this Linux 2.6.30/userspace baseline; modern OpenWrt packages cannot be copied unqualified.
3. Integrate PPP IPv6CP and IPv6 up/down hooks on the existing PPP service, DHCPv6-PD, prefix lifetimes, route cleanup, LAN advertisements and downstream prefix delegation as needed for the second router. Keep IPv4 configuration and rollback ownership explicit.
4. Install IPv6 firewall policy before exposing IPv6 forwarding or advertisements. Cover ICMPv6/ND, DHCPv6 and established traffic, with WAN input/forward defaults and PMTU handling. Existing IPv4 firewall/NAT rules do not provide IPv6 policy. Audit CFE/offload, SQM, DNS and Zapret behavior independently; IPv4 feature qualification does not qualify IPv6.
5. Test first in an isolated network, then schedule a hardware kernel/PPP transition with a proven recovery path and an allowed interruption. Loading a new kernel requires a restart; adding negotiation to the current PPP service normally requires reconnecting it. Neither was authorized or performed during this non-disruptive inspection.
6. Qualify ISP IPv6CP acceptance, usable IPv6 address/default route and any delegated prefix, followed by router and LAN-client DNS/TCP/HTTPS, MTU, renewal and reconnect tests. Whether this subscriber/service receives native IPv6 remains unknown. Do not infer ISP rejection from the current stack being absent. Alternative ISP provisioning models must be assessed if PD is not offered.

References: [OpenWrt IPv6 configuration](https://openwrt.org/docs/guide-user/network/ipv6/configuration) describes PPP IPv6 enablement, DHCPv6-PD and downstream configuration. [Linux IPv6 module documentation](https://cdn.kernel.org/doc/html/latest/networking/ipv6.html) is general background; actual compatibility conclusions above come from the matching local 2.6.30 source/config/exports rather than current-kernel assumptions.


## Owner provisioning update and next test - 2026-11-03

The owner reports that the ISP has now activated IPv6 on the home service. The next planned HG633 test uses Internet supplied through Ethernet WAN at home. This supersedes the earlier lack of subscriber provisioning information; actual HG633 IPv6 negotiation, addressing, prefix delegation and client connectivity remain untested.

DSL feature work is considered complete by the owner for the current scope, including the owner-observed SNR20 result. Continue IPv6 with the separate kernel/userspace candidate described above, first identifying the Ethernet WAN provisioning method actually in use. Preserve the working IPv4 route and a recovery path during integration. This planning update performs no device access, installation, reconnect or reboot and does not enable IPv6 by itself.
