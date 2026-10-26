#!/bin/sh
# Enable only the router's own IPv4 uplink. No forwarding/NAT rules changed.
set -e
state=/tmp/hg633-internet
[ -s /tmp/hg633-wan/state/lease.txt ] || { echo WAN_LEASE_MISSING; exit 1; }
ifconfig eth0.2 | grep -q 'inet addr:192.168.5.' || { echo WAN_IP_MISSING; exit 1; }
[ ! -e /sys/class/net/eth0.2/brport ] || { echo WAN_STILL_BRIDGED; exit 1; }
if awk 'NR>1 && $2=="00000000" && $8=="00000000" { found=1 } END { exit !found }' /proc/net/route; then
    echo 'An existing default route is present; inspect it before changing anything.'
    cat /proc/net/route
    exit 1
fi
mkdir "$state" 2>/dev/null || { echo 'Previous internet-stage attempt exists; inspect it before retrying.'; exit 1; }
if [ -e /etc/resolv.conf ]; then
    cat /etc/resolv.conf > "$state/resolv.conf.before"
else
    : > "$state/resolv.conf.was-absent"
fi
route add default gw 192.168.5.1 dev eth0.2
echo added > "$state/default-route-added"
printf 'nameserver 192.168.5.1\n' > /etc/resolv.conf
echo HG633_INTERNET_ROUTE_DNS_CONFIGURED
route -n
echo '--- External IPv4 ICMP test ---'
ping -c 3 1.1.1.1 || echo 'EXTERNAL_ICMP_FAILED: may indicate routing or ICMP filtering; inspect DNS too.'
echo '--- DNS test via upstream ---'
nslookup openwrt.org 192.168.5.1 || echo DNS_TEST_FAILED
echo '--- DNS resolver file ---'
cat /etc/resolv.conf
echo 'Router uplink test only. LAN NAT, forwarding and DHCP lease renewal are not enabled by this script.'
