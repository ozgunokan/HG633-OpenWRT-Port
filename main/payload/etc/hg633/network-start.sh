#!/bin/sh
# Runs once per RAM boot. UART shell remains available during initialization.
mkdir /tmp/hg633-network.lock 2>/dev/null || exit 0
exec > /tmp/hg633-network.log 2>&1

# Recover interrupted application updates before loading network services.
lua /usr/sbin/hg633-upgrade --boot-recover || { echo HG633_UPDATE_RECOVERY_FAILED; exit 1; }
if [ -f /usr/sbin/hg633-firmware ]; then
 lua /usr/sbin/hg633-firmware --boot-recover || { echo HG633_FIRMWARE_RECOVERY_FAILED; exit 1; }
fi
if [ -f /usr/sbin/hg633-settings ]; then
 lua /usr/sbin/hg633-settings --boot-recover || { echo HG633_SETTINGS_RECOVERY_FAILED; exit 1; }
fi
# USB discovery is independent of WAN/network success and catches boot media.
if [ -f /usr/sbin/hg633-usb ]; then
 lua /usr/sbin/hg633-usb --start >/tmp/hg633-usb-start.log 2>&1 || echo HG633_USB_START_FAILED
fi

echo STARTING > /tmp/hg633-network.state
hg633_stage=begin

hg633_module() {
    grep -q "^$1 " /proc/modules || insmod "/vendor/modules/$1.ko"
}
hg633_cli() {
    /v/hc "$@" > /tmp/hg633-network-cli.last 2>&1
    hg633_cli_status=$?
    cat /tmp/hg633-network-cli.last
    [ "$hg633_cli_status" = 0 ] || return 1
    ! grep -q 'ERROR CODE' /tmp/hg633-network-cli.last
}
hg633_network_setup() {
    hg633_stage=console
    echo 4 > /proc/sys/kernel/printk || return
    hg633_stage=loopback
    ifconfig lo 127.0.0.1 netmask 255.0.0.0 up || return
    hg633_stage=base_modules
    for m in hi_kbasic hi_sdk_l0 hi_sdk_l1; do hg633_module "$m" || return; done
    hg633_stage=flow_ranges
    hg633_cli /v/cli/api/srv/set_flowrange -v srvname qos start 384 stop 511 || return
    hg633_cli /v/cli/api/srv/set_flowrange -v srvname normal start 0 stop 383 || return
    hg633_stage=ethernet_modules
    for m in hi_sdk_l2 hi_keth hi_kmdio hi_kphy hi_kphy_ksz8041 hi_kgpio hi_kport hi_kcfe_res; do
        hg633_module "$m" || return
    done
    # Native NAND boot can leave internal Ethernet PHYs powered down.
    # Mapping indexes 0..3 are the four LAN PHYs; exclude DSL index 4.
    hg633_stage=lan_phy_powerup
    for hg633_phy in 0 1 2 3; do
        hg633_cli /v/cli/api/ecs/kphy/power_up -v index "$hg633_phy" || return
    done
    hg633_stage=forwarding_modules
    for m in hi_kcfe_srv_mark hi_kcfe_srv_qos hi_kcfe_fw_deliver hi_kcfe_sw_normal hi_sdk_l0_dump; do
        hg633_module "$m" || return
    done
    hg633_stage=interface
    ifconfig eth0 0.0.0.0 up || return
    if [ -d /sys/class/net/eth0.4 ]; then
        echo "Unexpected pre-existing eth0.4; refusing duplicate setup."
        return 1
    fi
    hg633_cli /v/cli/api/intf/addroot -v fatherifname eth0 ifname eth0.4 porttype 1 phyport 10 allocwanid 1 || return
    ifconfig eth0.4 192.168.0.100 netmask 255.255.255.0 up || return
    [ "$(cat /sys/class/net/eth0.4/address)" = '00:e0:fc:55:55:56' ] || {
        echo "Unexpected MAC; local CPU rule was not installed."
        return 1
    }
    hg633_stage=local_cpu_rule
    hg633_cli /v/cli/hg633/local_cpu_set -v mask 9 igr 1024 \
        dmac 00:e0:fc:55:55:56 fwd 1 priority 7 srvc_name normal || return
    hg633_net_fid_hex=$(sed -n '/alias(fid[[:space:]]*)/s/.*= *//p' /tmp/hg633-network-cli.last | tail -n 1 | tr -d ' \r\n')
    case "$hg633_net_fid_hex" in ''|*[!0-9a-fA-F]*) echo FID_PARSE_FAILED; return 1 ;; esac
    hg633_net_fid=$((0x$hg633_net_fid_hex))
    [ "$hg633_net_fid" -ge 2 ] && [ "$hg633_net_fid" -le 383 ] || {
        echo "Unexpected returned fid=$hg633_net_fid"; return 1;
    }
    echo "$hg633_net_fid" > /tmp/hg633-network.fid
    # Apply special ICMP capture after general flow programming (board-tested order).
    hg633_stage=icmp_cpu_rule
    hg633_cli /v/cli/debug/sdk/sd56xx/level_0/special_pkt/set_act -v port 10 protoid 7 fwd_act 1 || return
    hg633_stage=complete
    ifconfig eth0.4
    return 0
}

if hg633_network_setup; then
    echo "READY interface=eth0.4 ip=192.168.0.100 fid=$hg633_net_fid" > /tmp/hg633-network.state
    cat /tmp/hg633-network.state
    echo "HG633_NETWORK_READY 192.168.0.100 (hg633-netstatus for details)" > /dev/console
    if /bin/sh /usr/sbin/hg633-ssh-start > /tmp/hg633-ssh-autostart.log 2>&1; then
        echo 'HG633_SSH_STARTUP_COMPLETE (see /tmp/hg633-ssh-autostart.log)' > /dev/console
    else
        echo 'HG633_SSH_FAILED; inspect /tmp/hg633-ssh-autostart.log' > /dev/console
    fi
    /bin/sh /usr/sbin/hg633-time-start > /tmp/hg633-time-start.log 2>&1 || echo HG633_TIME_START_FAILED > /dev/console
    if /bin/sh /usr/sbin/hg633-routing-start > /tmp/hg633-routing-start.log 2>&1; then
        echo 'HG633_ROUTING_SERVICES_STARTED (hg633-routing-status for WAN lease)' > /dev/console
    else
        echo 'HG633_ROUTING_SETUP_FAILED; management shell retained. See /tmp/hg633-routing-start.log' > /dev/console
    fi
    if /bin/sh /usr/sbin/hg633-wifi-start > /tmp/hg633-wifi-start.log 2>&1; then
        echo 'HG633_WIFI_READY (2.4 GHz + 5 GHz WPA2)' > /dev/console
    else
        echo 'HG633_WIFI_FAILED; management retained. See /tmp/hg633-wifi-start.log' > /dev/console
    fi
    if [ -x /usr/sbin/hg633-rps-start ]; then
        lua /usr/sbin/hg633-rps-start > /tmp/hg633-rps-start.log 2>&1 || echo HG633_RPS_SETUP_FAILED > /dev/console
    fi
    if /bin/sh /usr/sbin/hg633-web-start > /tmp/hg633-web-autostart.log 2>&1; then
        echo 'HG633_WEB_READY http://192.168.0.100/' > /dev/console
    else
        echo 'HG633_WEB_FAILED; inspect /tmp/hg633-web-autostart.log' > /dev/console
    fi
else
    echo "FAILED stage=$hg633_stage" > /tmp/hg633-network.state
    cat /tmp/hg633-network.state
    echo "HG633_NETWORK_FAILED stage=$hg633_stage (hg633-netstatus for details)" > /dev/console
    exit 1
fi
