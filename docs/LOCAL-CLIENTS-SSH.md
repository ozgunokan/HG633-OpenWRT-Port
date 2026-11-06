# LAN clients and empty-root SSH — 2026-11-06

The Overview table combines DHCPv4 leases, complete unicast ARP entries on
`br-lan`, and observed IPv6 neighbours matched by MAC. DHCP names and addresses
win when the same MAC has an ARP record. WAN, incomplete and multicast ARP
records are excluded. An existing/static IPv4 client can appear before the new
router has issued a DHCP lease. These rows are LAN observations, not invented
DHCP leases.

LAN IPv6 collection no longer depends on `/tmp/hg633-ipv6/ip` being created by
an ISP IPv6 session. Its separate private helper uses the reviewed iproute2
binary under the required `ip` basename. Only local `br-lan` IPv6 is enabled:
`default.disable_ipv6` and WAN devices stay disabled, no RA/default route or
forwarding is enabled. This vendor kernel additionally requires clearing the
`all.disable_ipv6` gate before adding a LAN link-local address. WAN preparation
accepts this state only when the LAN helper owns it and all other interfaces
remain disabled. WAN stop restores local-only LAN IPv6.

The table reads NDP without waiting for probes. Once per minute a background
helper sends one link-local multicast echo and refreshes at most 64 previously
observed link-local peers, always scoped to `br-lan`. It never generates an
address from a client's MAC. Recently observed entries survive short NDP cache
gaps in a private RAM-only cache, capped at 512 and expiring after ten minutes;
explicit FAILED/INCOMPLETE neighbours evict cached addresses. Silent/firewalled
clients may need IPv6 traffic before their first address is discoverable.

The current clean seed enables SSH on LAN/recovery, allows an actually empty
root account through the reviewed explicit `-B` server build, and shows a root
password notice with an Administration link. Locked/missing account records are
not treated as empty passwords. Host keys are generated per installation; no
private maintenance key or default password is shipped.

Live evidence: new-board root SSH `none` authentication worked; forced PTY
stdin was `/dev/pts/0`; authenticated LuCI showed the notice; the same real PC
row contained IPv4 and fe80 IPv6 after one local ping. Default/WAN IPv6 remained
disabled and LAN forwarding/RA remained off. That ping established discovery;
it is not evidence that every silent device answers multicast probes. The first
PTY-less candidate was corrected, not included in the final artifacts. ARM
account, ARP merge and LAN-only ownership/rate-limit fixtures passed. No kernel
flash was needed; the guarded application update rebooted once, and the PTY
correction only restarted SSH. DSL/bridge IPv6 was not retested here.
