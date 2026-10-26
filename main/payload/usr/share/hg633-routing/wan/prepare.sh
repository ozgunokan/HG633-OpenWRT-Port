#!/bin/sh
# Isolate a spare interface for an uplink; preserve eth0.4 management.
set -e
base=/tmp/hg633-wan
state=$base/state
[ -d /sys/class/net/eth0.2 ] && [ -d /sys/class/net/br-lan/bridge ] || { echo EXPECTED_LAN_STAGE_MISSING; exit 1; }
[ ! -e /sys/class/net/eth0.4/brport ] || { echo MANAGEMENT_NOT_ISOLATED; exit 1; }
[ -e /sys/class/net/br-lan/brif/eth0.2 ] || { echo EXPECTED_SPARE_MEMBER_MISSING; exit 1; }
[ "$(cat /sys/class/net/eth0.2/address)" = '00:e0:fc:55:55:57' ] || { echo SPARE_MAC_CHANGED; exit 1; }
if ! mkdir "$state" 2>/dev/null; then
    # Only an empty preflight directory may be retried. Never discard flow state.
    rmdir "$state" 2>/dev/null || { echo 'Previous WAN attempt has state; share its logs before retrying.'; exit 1; }
    mkdir "$state"
fi
# Stop only our isolated test DHCP service, not any unknown server.
if [ -r /tmp/hg633-lan-dhcp/started.pid ]; then
    pid=$(cat /tmp/hg633-lan-dhcp/started.pid)
    case "$pid" in ''|*[!0-9]*) echo BAD_DHCP_PID; exit 1 ;; esac
    if [ -r "/proc/$pid/cmdline" ]; then
        grep -q '/tmp/hg633-lan-dhcp/dnsmasq.conf' "/proc/$pid/cmdline" || { echo DHCP_PID_CHANGED; exit 1; }
        kill "$pid"
        n=0
        while [ "$n" -lt 3 ] && kill -0 "$pid" 2>/dev/null; do
            sleep 1
            n=$((n+1))
        done
        if kill -0 "$pid" 2>/dev/null; then
            # Recheck PID identity before forcing this known RAM test server down.
            grep -q '/tmp/hg633-lan-dhcp/dnsmasq.conf' "/proc/$pid/cmdline" || { echo DHCP_PID_CHANGED; exit 1; }
            echo "Test DHCP did not exit after SIGTERM; sending SIGKILL to PID $pid."
            kill -9 "$pid"
            sleep 1
        fi
    fi
fi
if grep -q ':0043 ' /proc/net/udp; then
    echo DHCP_SERVER_STILL_PRESENT_ABORT; exit 1
fi
brctl delif br-lan eth0.2
ifconfig eth0.2 0.0.0.0 up
cli() {
    /v/hc "$@" > "$state/cli.last" 2>&1
    cat "$state/cli.last"
    ! grep -q 'ERROR CODE' "$state/cli.last"
}
cli /v/cli/hg633/local_cpu_set -v mask 9 igr 256 \
    dmac 00:e0:fc:55:55:57 fwd 1 priority 7 srvc_name normal
hex=$(sed -n '/alias(fid[[:space:]]*)/s/.*= *//p' "$state/cli.last" | tail -n 1 | tr -d ' \r\n')
case "$hex" in ''|*[!0-9a-fA-F]*) echo WAN_FID_PARSE_FAILED; exit 1 ;; esac
fid=$((0x$hex))
[ "$fid" -ge 2 ] && [ "$fid" -le 383 ] || { echo UNEXPECTED_WAN_FID; exit 1; }
echo "$fid" > "$state/fid"
# IDs verified against stock g_special_pkt_sta: ARP=1, DHCP=3, ICMP=7.
for proto in 1 3 7; do
    cli /v/cli/debug/sdk/sd56xx/level_0/special_pkt/set_act -v port 8 protoid "$proto" fwd_act 1
done
echo PREPARED > "$state/prepared"
echo "HG633_WAN_PREPARED interface=eth0.2 CFE-port=8 fid=$fid"
brctl show
cat /proc/net/route
echo 'Test DHCP server stopped; SSH management retained on eth0.4.'
echo 'Next: connect upstream router LAN to the candidate LAN1 jack, then run dhcp.sh.'
