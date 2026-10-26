#!/bin/sh
# RAM-only spare LAN interface registration; never enslave or readdress eth0.4.
set -e
stage=/tmp/hg633-spare-lan
[ -d /sys/class/net/eth0.4 ] || { echo MANAGEMENT_INTERFACE_MISSING; exit 1; }
[ -d /sys/class/net/br-lan/bridge ] || { echo BR_LAN_MISSING; exit 1; }
[ ! -e /sys/class/net/eth0.4/brport ] || { echo MANAGEMENT_ALREADY_BRIDGED; exit 1; }
mkdir "$stage" 2>/dev/null || {
    echo 'A previous attempt exists. Share its log before retrying.'
    cat "$stage/log" 2>/dev/null
    exit 1
}
# Reject pre-existing spare interfaces rather than assume their ownership.
for name in eth0.2 eth0.3 eth0.5; do
    [ ! -e "/sys/class/net/$name" ] || { echo "PREEXISTING_INTERFACE $name"; exit 1; }
done
[ -x /v/hc ] && [ -f /v/cli/api/intf/addroot ] || { echo STOCK_CLI_MISSING; exit 1; }
spare() {
    name=$1
    port=$2
    echo "CREATE $name CFE-port=$port" | tee -a "$stage/log"
    /v/hc /v/cli/api/intf/addroot -v fatherifname eth0 ifname "$name" \
        porttype 1 phyport "$port" allocwanid 1 > "$stage/cli.last" 2>&1
    cat "$stage/cli.last" | tee -a "$stage/log"
    if grep -q 'ERROR CODE' "$stage/cli.last" || [ ! -d "/sys/class/net/$name" ]; then
        echo "CREATE_FAILED $name; stopped; existing management retained"
        return 1
    fi
    echo "$name $port" >> "$stage/created"
    ifconfig "$name" 0.0.0.0 up
    brctl addif br-lan "$name"
    echo "$name" >> "$stage/joined"
}
# PHY macindex 0/1/3 correspond to CFE Ethernet port candidates 8/9/11.
# Port 10 / eth0.4 is the already proven management path and is excluded.
spare eth0.2 8
spare eth0.3 9
spare eth0.5 11
# br-lan deliberately remains without an IPv4 address or DHCP service.
echo HG633_SPARE_LAN_REGISTERED
brctl show
cat /proc/net/route
cat /proc/net/dev
echo 'Hardware mapping and inter-port packet delivery still need physical tests.'
echo 'No DHCP started; management remains 192.168.0.100 on eth0.4.'
