#!/bin/sh
set -e
base=/tmp/hg633-wan
[ -f "$base/state/prepared" ] || { echo RUN_PREPARE_FIRST; exit 1; }
[ ! -e /sys/class/net/eth0.2/brport ] || { echo WAN_STILL_BRIDGED; exit 1; }
[ ! -e /sys/class/net/eth0.4/brport ] || { echo MANAGEMENT_BRIDGED; exit 1; }
chmod 700 "$base/udhcpc-hook.sh"
# One-shot lease test, bounded retries. No background renewal daemon yet.
/bin/busybox udhcpc -f -n -q -i eth0.2 -t 3 -T 3 -s "$base/udhcpc-hook.sh"
[ -s "$base/state/lease.txt" ] || { echo NO_VALIDATED_WAN_LEASE; exit 1; }
cat "$base/state/lease.txt"
ifconfig eth0.2
cat /proc/net/route
ping -c 3 192.168.5.1
echo HG633_WAN_GATEWAY_TEST_PASSED
echo 'One-shot lease test only. Internet routing, DNS, NAT and lease renewal are not configured yet.'
