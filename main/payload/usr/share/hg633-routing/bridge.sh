#!/bin/sh
# Prepare an empty Linux bridge; retain the live eth0.4 management interface.
set -e
[ -d /sys/class/net/eth0.4 ] || { echo MANAGEMENT_INTERFACE_MISSING; exit 1; }
[ -r /tmp/hg633-network.state ] || { echo NETWORK_STATE_MISSING; exit 1; }
grep -q '^READY ' /tmp/hg633-network.state || { echo NETWORK_NOT_READY; exit 1; }
if [ -e /sys/class/net/br-lan ]; then
    echo 'br-lan already exists; no changes made.'
    brctl show
    exit 0
fi
command -v brctl >/dev/null 2>&1 || { echo BRCTL_MISSING; exit 1; }
brctl addbr br-lan
[ -d /sys/class/net/br-lan/bridge ] || { echo BRIDGE_CREATION_FAILED; exit 1; }
echo HG633_EMPTY_BRIDGE_CREATED
brctl show
echo '--- Management remains on eth0.4 ---'
ifconfig eth0.4
cat /proc/net/route
echo 'No member ports or IP assigned to br-lan; no DHCP started.'
echo 'Rollback for this empty bridge: brctl delbr br-lan'
