# HG633 IPv6 integration (#52)

**Owner hardware status, 2026-11-04:** #52 was installed and confirmed over Ethernet
with explicit owner authorization. Ethernet-WAN PPPoE IPv6CP, DHCPv6-PD, a LAN /64,
Windows SLAAC/default route, verified IPv6 HTTPS, renewal and reboot autostart
passed. IPv4 remains connected. See [hardware results](../../tests/reports/ipv6-live-20261104.json).

The reviewed `main/payload` remains the #49 reproduction baseline. The isolated
overlay tools create the installed #52 source counterpart without overwriting that
baseline. This is not a generic fresh-install image: the documented owner-local
vendor, recovery, compiler and production inputs are still required. Personal
images, keys, RF calibration and raw client logs are never repository inputs.

## Lifecycle

- `prepare-integration-overlay.py` creates a separate source overlay. WAN gains
  Disabled/Automatic IPv6 through the existing saved-changes transaction. Bridge
  disables this routed service; the downstream router owns bridged IPv6.
- PPPd2.4.4 accepts `+ipv6` and `ipv6cp-use-ipaddr` but **does not accept** the newer
  `ipv6-up-script`/`ipv6-down-script` options. The existing PPP supervisor instead
  observes the negotiated link-local and interface index. Interface loss/recreation
  detaches the old DHCPv6 client and creates a new owned session. Stock `/etc/ppp`
  scripts are preserved. An owned point-to-point default also covers PPP providers
  which delegate a prefix without advertising an RA default.
- Before pppd creates its interface, an IPv6-only deny policy is installed, then
  `all/default.disable_ipv6` are cleared. Existing interfaces are separately enabled.
  Owned `::1` is initialized without bouncing lo. This ordering avoids2.6.30 IPv6CP
  `EACCES`; kernel RA acceptance stays off and odhcp6c supplies RA routes.
- Short DHCP hooks atomically publish bounded full snapshots and hold no persistent
  lock. One worker owns journaled addresses/routes, monotonic remaining lifetimes,
  PD exclusions, LAN /64, radvd and RDNSS. Renumbering/loss withdraws the old
  advertisement before address removal. Existing kernel-connected SLAAC routes
  are not duplicated, and EEXIST refusals do not acquire ownership.
- INPUT/FORWARD default to DROP, with established traffic, DHCPv6, essential ICMPv6,
  hop-limit-255 ND and delegated-LAN forwarding. No NAT6. Stop disables existing
  and future IPv6 interfaces before restoring the saved filter/sysctls.
- iproute2 requires basename `ip`; its packaged executable uses the existing
  approved HG633 sbin path and an owned private basename-ip symlink. No updater
  path whitelist was widened.

## Build with the owner's existing VM inputs

From `~/hg633/HG633-OpenWRT-Port` on Ubuntu:

1. `build-external-modules.py` builds in a new directory against the reviewed #50
   kernel. **NAND must come from the current `development-firmware/nand-maintenance`
   inputs**, not the old storage-only adapter. Actual retained vendor exports are
   inventoried; no import functions are faked. Build PPP/VLAN separately with
   `components/pppoe/build_modules_vm.py`.
2. `complete-private-kernel.py --build-number 52` clones #50 privately, embeds the
   rebuilt DATA/UBI modules, and checks that `main_access` and `main_write_enable`
   exist. #49, #50 and production images remain hash-checked/read-only. #51 used
   the wrong older DATA adapter, was withdrawn and was **never flashed**.
3. Rebuild maintained and PPP/VLAN modules against #52. Bootstrap DATA/UBI bytes
   must match final module outputs. `package-integrated-kernel.py` checks the owner
   HiBoot/JFFS2 format, CRCs, tag fields, size and extracted-uImage identity.
4. Generate a new source overlay, then use `stage-private-candidate.py` to assemble
   it with the pinned native tools and modules into the existing guarded HG633FW1
   format. Run each tool's `--help` for its private input/output paths. The old #51
   adapter is rejected before staging output is created.
5. Run `python3 tools/check-source.py`, `python3 tools/ipv6/check-source-pins.py`,
   Lua `tests/ipv6-{plan,lifecycle,runtime,overlay}.lua` and both form tests against
   the overlay. The final source tests passed222 assertions on device Lua, including
   a mocked OS adapter; hardware evidence is reported separately.

The owner accepted Ethernet-only installation risk and retained private #49 boot,
tag and configuration backups on PC/VM. The confirmed updater also retains #49
recovery images/files. Actual #52 read-only MAIN readback matched the packaged
boot/tag hashes with the write window remaining0. An early kernel failure still
requires physical recovery; UART was not attached during this installation.

Wi-Fi radio load/bridge membership was observed, but Wi-Fi-client IPv6, DSL IPv6,
bridge IPv6, IPv6-specific SQM and long-term stability remain unqualified.
Dual-stack Zapret queue traversal and public IPv6 HTTPS are now covered by the
separate WAN6 report; this does not qualify every DPI strategy or blocked site.
Opaque vendor module scans/vermagic are not general ABI proof. The public package
feed still targets #49 and was not silently relabeled for #52. Publish compatible
package catalogs separately. A pre-existing-or-unknown JFFS2 GC CRC notice is
recorded transparently; all227 live payload files and26 selected existing config
files passed their independent hash checks. No filesystem repair was attempted.


### WAN6 and dual-stack services (2026-11-04)

Interfaces now shows kernel-assigned WAN/LAN IPv6 addresses, the advertised LAN
/64, provider delegated prefix, default gateway and DNS. WAN6 is a logical client
on the existing WAN device; counters are shared. Its address request mode,
prefix length and DNS settings use the existing WAN Save/Save & Apply transaction.
DNS-only updates write the active settings without restarting the IPv4 PPP
session. Address/PD request changes restart DHCPv6 only. The ISP chooses whether
it grants the requested address/prefix.

The #52 runtime keeps its owned ::1 during DHCPv6 restarts. On this old kernel,
deleting the last loopback IPv6 address flushes other host-local IPv6 routes,
including the negotiated PPP link-local route, which prevents DHCPv6 replies
from reaching the client. Full IPv6 shutdown still cleans up the owned address.
Tests cover the retained journal and a live restart with unchanged IPv4 PPP.

DoH's DNS cache now listens on ::1 and the ready LAN global IPv6 address. Router
advertisements advertise that address only after the listener is confirmed.
A/AAAA queries over IPv6 UDP/TCP and verified IPv6 HTTPS from a wired LAN client
passed. The encrypted HTTPS upstream now supports Automatic (prefer IPv6), IPv6-only
and IPv4-only modes. Automatic probes a separate loopback port before replacing
working IPv4 engines. Failed IPv6 endpoints retain certificate-verified IPv4
HTTPS and are retried after five minutes; the cooldown is scoped to the endpoint.
IPv6-only fails closed instead of silently using IPv4. Built-in providers have
pinned IPv4/IPv6 addresses and custom endpoints accept separate IPv6 addresses.
WAN6 custom DNS is retained and used when DoH is disabled; enabling DoH keeps
its encrypted provider in control. IPv4 DNS redirect does not redirect queries
to hardcoded external IPv6 resolvers.

Dual-stack Zapret requires the matching private native bundle: the old kernel
needs an explicit AF_INET6 NFQUEUE registration, an IPv6 SO_MARK restoration
hook, and userspace ip6tables connbytes/multiport/mark/NFQUEUE extensions. The
same strategy and host lists serve both families; link-local, multicast and
private destinations are excluded. Rules are attached only after the queue
reader is ready and removed before stopping it. See `network-runtime-review.json`
and `tests/reports/wan6-dual-stack-20261104.json` for hashes and scoped evidence.

Build with `tools/ipv6/build-network-runtime.py --help`; it uses the retained
local static dependencies and a private #52 kernel. It preserves kernel hashes
and writes a kernel/source-pinned `report.json`. Supply its output directory as
`stage-private-candidate.py --network-runtime PATH` when assembling a new private
candidate. The exact-kernel activation marker is created only with that bundle.
The public #49 feed and the historical userspace binary manifest are retained.
This is not a generic fresh-install image or a qualification of DSL/bridge IPv6.


The follow-up DoH transport implementation is covered by
`tests/reports/doh-transport-20261104.json`, `tests/doh-transport.lua` and
`tests/doh-transport-form.js`. Live authenticated Save and apply/confirm exercised
IPv6-only, IPv4-only and Automatic. A deliberately unreachable documentation IPv6
endpoint fell back to encrypted IPv4 without replacing the working IPv4 engine;
22 concurrent uncached DNS queries completed with no failure. Final saved mode
is Automatic and the active upstream is IPv6 HTTPS. LAN IPv6 UDP/TCP AAAA and
verified IPv6 HTTPS passed afterward; the IPv4 PPP process remained unchanged.
This is scoped feature verification, not the final whole-firmware integrity audit.


### Integration audit and DSL scope (2026-11-04)

`tests/reports/ipv6-integrity-20261104.json` records the subsequent audit. All232
packaged live files matched after an owner-confirmed electricity cut and power
on; the saved IPv6/DoH configuration recovered. IPv4/IPv6 UDP/TCP DNS and
certificate-verified HTTPS to two public endpoints passed. No reboot or flash
was requested by the audit. Before the power cut, two watcher processes were
observed from the earlier manual deployment; after normal boot there was one
recorded watcher and one guard. The cleanup check removed zero processes.
Use `hg633-zapret-start` for managed starts instead of launching bare unrecorded
watchers during future maintenance. The radvd parent/child pair is expected.

`tests/ipv6-dsl-readonly.lua` checks VDSL/PTM PPPoE plus IPv6 on the actual device
without calling prepare/program/ioctl. DSL and Ethernet use different lower
devices but share pppoe-wan, IPv6CP and the DHCPv6-PD supervisor. This proves the
configuration path, not ISP connectivity on DSL. Live DSL IPv6 remains pending;
ADSL/ATM is still explicitly disabled/unqualified. In bridge mode the downstream
router owns PPP/IPv6; HG633 does not start the routed IPv6 client.

### Completion of optional integration (2026-11-04)

The separate signed `v3-ipv6-52` Software catalog supplies eight individual IPKs
for the exact #52 kernel; the original #49 `v3` channel is preserved. The stock
OpenWrt Software UI and Update lists flow remain in use. Catalog signatures,
package hashes, board/kernel identity and file ownership are checked before
installation. The per-candidate marker selects the channel; it does not change
the #49 reproduction baseline. Private firmware and calibration are not public.

Custom firewall rules now select IPv4 or IPv6. IPv6 rules support LAN-to-WAN,
WAN-to-LAN and router input, with strict canonical IPv6 CIDRs and a separate
WAN IPv6 echo setting. Essential ICMPv6/ND/DHCPv6 and established traffic stay
in the base policy. Forward rules are restricted to the delegated LAN prefix;
IPv6 port forwarding/NAT is not introduced. Save keeps a pending draft, and
guarded Apply waits for the IPv6 worker to acknowledge the firewall revision.
The boot path does not wait before the worker exists. A live source-bound TCP
DROP rule was saved/applied/confirmed, blocked only the chosen new test flow,
and was restored afterward without changing PPP, DHCPv6 or radvd processes.

Optional `simple.qos` DSCP filters now classify IPv6 traffic-class bits as well
as IPv4 TOS, ignoring ECN. 768 model assertions and temporary nonmatching native
filters in both directions passed. The existing `simplest.qos` configuration
and rates were retained. `--adopt` allows a controlled worker-code handover
without restarting PPP/DHCPv6/RA; normal cold starts still use `--monitor`.

See `tests/reports/ipv6-completion-20261104.json` for final publication and live
verification. Real DSL IPv6, ADSL/ATM, physical bridge IPv6, wireless-client
IPv6 and generic fresh DATA installation remain outside this qualification.

### Interface summary DNS display

The LAN summary hides its empty IPv4 gateway and DNS row. WAN/WAN6 show the
active DoH endpoint addresses with their actual IPv4/IPv6 HTTPS transport label.
When DoH is off, learned/custom upstream DNS is shown; an IPv4-only upstream
is explicitly labeled on WAN6. A reconnecting encrypted resolver is not presented
as a plaintext fallback. These are display changes only. See
`tests/reports/interfaces-dns-20261104.json` and `tests/interfaces-dns.lua`.

The Status/Overview Internet card also shows IPv6 state, current global WAN/LAN
addresses and the LAN /64 prefix. Disabled IPv6 clears displayed addresses.
Its existing independent DSL update remains intact. See
`tests/reports/overview-ipv6-20261104.json` and `tests/dsl/overview-loading.js`.

### LAN3 role update (2026-11-04)

LAN3 now joins br-lan; its former recovery address is a shared bridge alias.
Interfaces no longer exposes a dedicated Management record. Existing IPv6 RA
and DHCP services remain on br-lan. See `docs/LAN3.md` and
`tests/reports/lan3-20261104.json` for live evidence and physical-test limits.

### Conditional IPv6 and client status

Overview and Interfaces hide WAN IPv6 data and the WAN6 card when the owned
status is not ROUTED or the current IPv6 default route is missing. Local LAN
ULA/global addresses remain visible when present. IPv4/IPv6 DNS have separate
rows identifying ISP, manual or active DoH endpoints; an encrypted IPv6 upstream
does not erase the configured/learned IPv4 DNS display.

The client table merges observed br-lan IPv6 neighbors by MAC with DHCPv4 rows
and also includes IPv6-only neighbors. These are detected addresses, not DHCPv6
leases. Failed/incomplete/link-local/multicast entries are excluded and duplicate
addresses are canonicalized. No scan or active probe is run by the UI; clients
appear after traffic and can disappear when the neighbor cache expires. The
IPv6 column is hidden when empty. See `tests/reports/status-clients-20261104.json`,
`tests/overview-ipv6-clients.lua`, `tests/interfaces-dns.lua` and the render tests.

### Wi-Fi active channel display

The Wi-Fi form now projects the running radio channel when idle, matching the
Overview and Active readout. A saved pending draft, active transaction or local
unsaved edit retains its chosen target. Display refresh does not write the radio
configuration or restart Wi-Fi. The observed saved100/running36 discrepancy is
not diagnosed as radar by this UI change. See
`tests/reports/wifi-channel-display-20261104.json` and the channel-display tests.

### Interfaces summary cleanup

At the owner's request, all DNS rows were removed from the Interfaces summary.
DNS/WAN6 configuration and resolver behavior are unchanged; the status API stays
compatible. The existing render test still covers IPv6 hide/reconnect and local
LAN addresses with no DNS DOM cells. Authenticated live HTML contained zero DNS
rows. A stale raw-GitHub catalog was replaced with the current published catalog
only after device RSA verification, exact kernel/policy validation and generation
checks; the normal adapter then installed network 1.1793809937.193cde47d185.

### Offline Overview local status

Legacy Lua encodes empty tables as JSON objects. When WAN IPv6 addresses
vanished, the Overview called join on an object and stopped before rendering
ports, radios and leases. Normalize address, client, port and radio collections
at the render boundary. Regression tests use the actual empty-object wire shape,
local connected clients while offline, empty lists and IPv6 reconnect. No network
configuration or service restart is required. See
`tests/reports/overview-offline-20261104.json`.

### Link-local IPv6 clients without Internet

The observed-client table now includes br-lan fe80:: link-local neighbors as
well as ULA/global addresses. Link-local works without ISP IPv6 and is locally
self-assigned, not a DHCPv6 lease. Match by MAC, canonicalize/deduplicate and
exclude multicast/failed/incomplete entries. The page remains passive: a client
must have exchanged IPv6 traffic with the router before its address is known;
expired neighbor entries can disappear. No persistent address or client log is
shipped. See `tests/reports/overview-linklocal-20261104.json`.
