#!/bin/sh
# Invoked only by the isolated udhcpc test; never import stock UCI/hotplug scripts.
set -e
state=/tmp/hg633-wan/state
[ "$interface" = eth0.2 ] || exit 1
case "$1" in
    deconfig)
        ifconfig eth0.2 0.0.0.0 up
        ;;
    bound|renew)
        # Expected uplink is 192.168.5.0/24 with router 192.168.5.1.
        case "$ip" in 192.168.5.*) ;; *) echo "UNEXPECTED_LEASE_IP $ip"; exit 1 ;; esac
        last=${ip##*.}
        case "$last" in ''|*[!0-9]*) exit 1 ;; esac
        [ "$last" -ge 2 ] && [ "$last" -le 254 ] || exit 1
        [ "$subnet" = 255.255.255.0 ] || { echo "UNEXPECTED_SUBNET $subnet"; exit 1; }
        gateway_seen=no
        for gw in $router; do [ "$gw" != 192.168.5.1 ] || gateway_seen=yes; done
        [ "$gateway_seen" = yes ] || { echo "UNEXPECTED_GATEWAY $router"; exit 1; }
        ifconfig eth0.2 "$ip" netmask "$subnet" up
        printf 'ip=%s\nsubnet=%s\nrouter=%s\ndns=%s\nlease=%s\n' "$ip" "$subnet" "$router" "$dns" "$lease" > "$state/lease.txt"
        echo "HG633_WAN_LEASE_ACCEPTED $ip"
        # Initial test does not change default route, DNS, NAT or forwarding.
        ;;
esac
