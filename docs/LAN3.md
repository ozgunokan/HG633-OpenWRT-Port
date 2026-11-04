# LAN3 normal LAN integration

Implemented on the running #52 device, 2026-11-04. LAN3 / eth0.4 is now a
member of br-lan alongside LAN2, LAN4 and Wi-Fi. Interfaces contains only LAN,
WAN and WAN6; Overview/Devices label LAN3 as LAN. DSL bridge mode still reserves
LAN4 for the downstream router and leaves LAN2/LAN3/Wi-Fi on br-lan.

The existing 192.168.0.100/24 recovery address moves from eth0.4 to the
br-lan:rescue alias. It is accessible through the shared LAN, not an isolated
port. Existing SSH binding choices and the guarded LAN-address-change workflow
remain valid; UI help describes the shared address. This reserves the existing
recovery subnet and does not add WAN listeners or change authentication.

`hg633-lan3-start` pins the existing bridge MAC before adding the lower-MAC
eth0.4. Without this, automatic bridge MAC selection would invalidate the
existing CFE next-hop flows. The exact kernel has BR_SET_MAC_ADDR support.
An owned ingress1024 / bridge-DMAC CPU flow and ARP/DHCP/ICMP traps are added
for hardware port10. LAN3's own IPv4 address is cleared; it shares the existing
bridge DHCP/IPv6 services. The initial bootstrap recovery flow is retained.

Routing startup invokes the helper after the original bridge/port registration
and before DHCP/WAN setup. Runtime state prevents duplicate flow allocation;
failed helper operations attempt to restore the original dedicated recovery
interface. The hot migration also used an independent accepted-marker rollback
timer. No flash, reboot, PPP reconnect or DHCPv6/RA/Zapret restart was needed.

Live checks verified forwarding bridge membership, unchanged bridge MAC and
process identities, helper idempotence, DHCP configuration syntax, authenticated
normal/shared-recovery HTTP access, no Management card, and IPv4/IPv6 UDP/TCP
DNS plus certificate-verified HTTPS. All234 packaged files matched the private
prepared target. Physical LAN3 client DHCP/IPv6 RA delivery, inter-port traffic
and cold reboot are not yet hardware-qualified. This is not a generic fresh
DATA installation qualification. See `tests/reports/lan3-20261104.json`.
