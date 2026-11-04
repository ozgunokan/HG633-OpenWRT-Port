# IPv6 research and hardware qualification

Current owner-device status (2026-11-04): **#52 installed; Ethernet PPPoE IPv6 and
wired LAN IPv6 verified**, including HTTPS, DHCPv6 renewal and reboot autostart.
The source `main/payload` remains the #49 reproduction baseline; use the candidate
overlay for #52. [Current evidence](../tests/reports/ipv6-live-20261104.json),
[build and lifecycle](../components/ipv6-integration/README.md).

## Initial read-only inspection, 2026-11-02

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


## Linked #50 candidate and independent boot packaging review

The isolated kernel now links with IPv6, the requested filter support, and the vendor-only PASS_UP_DAD_PACKETS hook disabled through its hidden Kconfig default. Source changes are isolated in [the candidate patch](../kernel/candidates/ipv6-50/candidate-source.patch); the production #49 overlay/configuration is unchanged. Vendor ATP naming and per-device enable blocks are conditional; ordinary Linux DAD is retained.

Independent VM readback matched zImage/vmlinux/Module.symvers and all14 modules listed in modules.order to the supplied report. The image size and CRC matched. All strong undefined symbols in those14 modules resolved against only the actual candidate kernel and candidate modules, without historical production copies supplying symbols. The99-field audit records struct net and socket changes; unchanged packet/netdev/conntrack fields do not prove opaque vendor ABI compatibility. See [sanitized review](../kernel/candidates/ipv6-50/review.json).

The reviewed resume tool now fails on nm/objcopy errors, missing module metadata, wrong candidate vermagic, removed exports and candidate-only unresolved strong imports. Its production scan excludes historical development/bootstrap copies. These checks were rerun without a rebuild or router access. Binary-only vendor modules cannot be rebuilt from absent source: separate maintained-source recompilation from opaque module review/qualification. RPS is already built into this kernel; CAKE is not a deployed feature of this port.

The verified existing #50 zImage was wrapped without recompilation using the prior mkimage/JFFS2/tag helpers. uImage payload/header CRCs, vendor tag fields/CRCs and extracted-uImage byte identity passed. The unpadded JFFS2 image is3932160 bytes and fits the existing4194304-byte MAIN boot allocation. The artifact remains private because it contains the existing recovery bootstrap. No image was flashed, DATA/SLAVE modified or device contacted during this review. [Packager](../tools/ipv6/package-prebuilt.py), [source pin check](../tools/ipv6/check-source-pins.py).

This is not a deployable IPv6 release yet. The remaining work includes matching external maintained modules, userspace tools/services, lifecycle and firewall integration, then controlled recovery/boot and IPv4/IPv6 hardware tests. Linux2.6.30 requires all/default IPv6 gates opened after firewall setup but before PPP device creation; existing Ethernet/loopback devices also require explicit address initialization or a permitted down/up. Kernel RA acceptance while forwarding differs from modern accept_ra=2; use validated userspace route handling rather than assuming that setting exists.


## Userspace candidates independently reviewed, 2026-11-04

The four required components (plus radvdump diagnostics) now exist as private static ARM binaries: odhcp6c, radvd2.20, ip6tables1.4.6 and iproute2 ip. Their five hashes/sizes/static ELF properties were independently matched on the VM.50/50 parser/config tests were rerun successfully, and the27-field legacy ip6tables/kernel ABI comparison matched. No device or production change was made. [Sources and integration contract](../components/ipv6-userspace/README.md), [sanitized results](../tests/reports/ipv6-userspace-review.json).

The ARM2.6.30 syscall table lacks ppoll/pselect6. A radvd-only ppoll compatibility implementation attempts the real syscall and falls back only on ENOSYS, using a bounded poll wait and signal-mask restoration. Long slices return EINTR so radvd recomputes its monotonic timer rather than announcing early. The supplied host-netns results remain36/38, with the two newer-kernel real-ppoll/qemu signal failures retained explicitly; the simulated2.6.30 fallback path sent periodic RAs, stayed idle and handled termination. Real HG633 behavior remains unqualified.

The native tools alone configure no production IPv6 service. PPP/firewall/LAN lifecycle and maintained external module integration remain pending, followed by controlled boot and real ISP/client tests. Hook serialization, full-snapshot reconciliation, prefix/lifetime parsing, RA/default-route handling and deterministic module/revision setup are required. The reviewed import preserves source pins and tests without publishing binaries, private inputs or raw client captures.


## Integrated #51 candidate assembled, hardware test pending, 2026-11-04

The maintained external module set, PPP/VLAN modules and IPv6 userspace now have
an isolated lifecycle integration. #51 replaces the old DATA/UBI modules inside a
private copy of #50's recovery bootstrap. zImage is3685360 bytes; Module.symvers is
unchanged from #50. Rebuilding against #51 reproduced the bootstrap module bytes.
The guarded firmware candidate contains227 application/module files, including29
native modules, and fits the existing HG633FW1 and MAIN boot/tag limits. CRC,
protected-tag and extracted-uImage checks passed. No personal image or native
binary was committed or uploaded. [Review](../kernel/candidates/ipv6-51/review.json),
[integration source and reproduction](../components/ipv6-integration/README.md).

WAN gains an opt-in Automatic IPv6 selection in the isolated overlay, separate
IPv6CP hooks, IPv6-only firewall-before-enable ordering, journaled ::1/WAN/LAN
addresses, DHCPv6-PD and remaining-lifetime handling, userspace RA routes and LAN
radvd/RDNSS. The single worker owns mutations; short hooks publish full snapshots.
The existing #49 package validator accepted the candidate manifest without an
image upload, install or flash. The existing updater path contract was not widened.
The target Lua tests passed189 assertions (pure parser/policy/lifecycle, mocked OS
adapter and read-only overlay). IPv6 form serialization and the existing DSL35 to
untagged-LAN4 form regression also passed. Native argv0/multicall and radvd syntax
were checked under qemu; these are not HG633 network tests.

The owner confirmed Ethernet-only recovery twice. Production remains #49,
connected over its existing IPv4 WAN; no settings, SNR, flash or reboot was changed.
The documented first-kernel RAM boot needs UART/HiBoot. Userspace rollback cannot
recover an early boot failure, so the private candidate was not deployed. Actual
boot, opaque vendor/Wi-Fi compatibility, IPv4 regression, IPv6CP, ISP RA/PD/NA,
LAN SLAAC/DNS/PMTU, lease renewal and reconnect remain unqualified. The public
#49 package feed was intentionally unchanged. IPv6-specific Zapret/SQM and hardware
acceleration need their own qualification; this candidate does not claim them.


## Corrected #52 installed and tested, 2026-11-04

The owner explicitly authorized Ethernet-only installation and TTL recovery if an
untested kernel failed. Pre-flash inspection caught a regression in #51: its
rebuilt DATA adapter was taken from the old storage-only tree, so MAIN maintenance
parameters were absent. #51 was cancelled while PREPARED and never flashed.
The builders now use the current bounded maintenance adapter and reject a missing
MAIN recovery ABI before packaging. The guard test passed1001024 span checks plus
page-boundary checks. #52 boot/tag CRC and extraction checks passed, then the
existing updater installed and confirmed #52 with private #49 backups on PC/VM.

The first full IPv6 apply exposed an old-pppd incompatibility: custom IPv6 script
options were unrecognized. IPv4 was restored, the unsupported options removed,
and the existing PPP watcher adapted to negotiated link-local/interface-index
lifecycle. Stock canonical PPP scripts were preserved. The installed source then
obtained IPv6CP/WAN addressing and PD, advertised a LAN /64, and passed IPv6 router
ping and direct Windows-Ethernet IPv6 HTTPS to Cloudflare and Google with verified
TLS certificates/hostnames. A256KiB TLS transfer passed. Forced DHCPv6 renewal
produced an updated snapshot with the same PPP process and IPv4 still CONNECTED.
A subsequent real reboot changed boot identity and restored IPv6 automatically;
both HTTPS tests passed again.

Read-only MAIN backup under #52 matched its packaged boot/tag hashes, with the
write window0 throughout that test. All227 live package files match the refreshed
private package, and26 selected pre-existing Wi-Fi/SNR/LAN/etc config files match
the before-installation backup. The source tests now pass222 Lua assertions and
two form tests. The actual DATA GC emitted one CRC notice per observed #52 boot;
its origin is not established. No kernel Oops/panic or unknown module symbols were
seen. File hash checks passed and no unrelated filesystem repair was attempted.

See [#52 review](../kernel/candidates/ipv6-52/review.json) and
[sanitized live evidence](../tests/reports/ipv6-live-20261104.json). Personal firmware,
keys, RF and raw client logs remain private. The public #49 package feed is unchanged;
DSL/Wi-Fi-client/bridge IPv6, IPv6-specific SQM/Zapret and long-term qualification
remain separate work. The maintained source baseline is not mislabeled as a
fresh-install #52 image.
