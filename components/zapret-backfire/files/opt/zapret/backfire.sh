# zapret for OpenWrt Backfire (linux 2.6.30 / 2.6.32, iptables 1.4.x, busybox ash)
# shared functions, sourced by /etc/init.d/zapret, zapret-run.sh and the hotplug script
#
# Backfire differences handled here:
#  - no xt_NFQUEUE target in Backfire kernels and no libxt_NFQUEUE in its iptables
#    -> use the built-in "-j QUEUE" target, which delivers to nfnetlink_queue queue 0
#  - no --queue-bypass (needs linux 2.6.39) -> rules are added only while nfqws is alive
#    and removed by the watchdog (zapret-run.sh) as soon as nfqws exits
#  - no nftables, no procd, no fw3/fw4

ZBASE=/opt/zapret
NFQWS=$ZBASE/nfq/nfqws
LISTDIR=$ZBASE/ipset
RUNPID=/var/run/zapret-run.pid
NFQPID=/var/run/zapret-nfqws.pid
IPT=iptables
# QUEUE target always uses queue 0
QNUM=0

zp_cfg()
{
	# $1 - option, $2 - default
	local v
	v="$(uci get zapret.config.$1 2>/dev/null)"
	[ -n "$v" ] && echo "$v" || echo "$2"
}

zp_log()
{
	logger -t zapret "$*"
	[ -t 1 ] && echo "zapret: $*"
	return 0
}

zp_wan_devs()
{
	local w
	w="$(zp_cfg wan_ifaces)"
	[ -n "$w" ] || w="$(uci -P /var/state get network.wan.ifname 2>/dev/null)"
	[ -n "$w" ] || w="$(uci get network.wan.ifname 2>/dev/null)"
	echo $w
}

zp_nfqws_alive()
{
	local p
	[ -f "$NFQPID" ] && p="$(cat $NFQPID)" && [ -n "$p" ] && kill -0 $p 2>/dev/null
}

zp_runner_alive()
{
	local p
	[ -f "$RUNPID" ] && p="$(cat $RUNPID)" && [ -n "$p" ] && kill -0 $p 2>/dev/null
}

zp_load_modules()
{
	local m
	# ip_queue grabs the AF_INET queue handler. nfnetlink_queue must own it.
	grep -q "^ip_queue " /proc/modules 2>/dev/null && rmmod ip_queue 2>/dev/null
	for m in nfnetlink nfnetlink_queue x_tables iptable_mangle xt_multiport ipt_multiport xt_connbytes ipt_connbytes xt_mark ipt_mark; do
		grep -q "^$m " /proc/modules 2>/dev/null || insmod $m >/dev/null 2>&1
	done
	# connbytes needs conntrack accounting
	[ -w /proc/sys/net/netfilter/nf_conntrack_acct ] && echo 1 >/proc/sys/net/netfilter/nf_conntrack_acct
	return 0
}

zp_check_kernel()
{
	local ok=1
	if ! grep -q "^nfnetlink_queue " /proc/modules 2>/dev/null && [ ! -e /proc/net/netfilter/nfnetlink_queue ]; then
		zp_log "nfnetlink_queue kernel module missing. install: opkg install kmod-nfnetlink-queue"
		ok=0
	fi
	if grep -q "^ip_queue " /proc/modules 2>/dev/null; then
		zp_log "ip_queue module is loaded and could not be removed. remove kmod-ipt-queue or reboot"
		ok=0
	fi
	[ $ok = 1 ]
}

zp_connbytes()
{
	# $1 - original|reply, $2 - packet count
	[ -n "$2" ] && [ "$2" -ge 1 ] 2>/dev/null && echo "-m connbytes --connbytes-dir=$1 --connbytes-mode=packets --connbytes 1:$2"
}

zp_fw_del()
{
	local pair chain target n
	for pair in POSTROUTING:zapret_out PREROUTING:zapret_in; do
		chain=${pair%%:*}
		target=${pair##*:}
		for n in $($IPT -t mangle -L $chain -n --line-numbers 2>/dev/null | awk -v t=$target '$2==t {print $1}' | sort -rn); do
			$IPT -t mangle -D $chain $n 2>/dev/null
		done
		$IPT -t mangle -F $target 2>/dev/null
		$IPT -t mangle -X $target 2>/dev/null
	done
	return 0
}

zp_fw_add()
{
	local mark pt pu to ti uo ui d devs err=0

	zp_fw_del

	mark="$(zp_cfg desync_mark 0x40000000)"
	pt="$(zp_cfg ports_tcp 80,443)"
	pu="$(zp_cfg ports_udp 443)"
	to="$(zp_cfg tcp_pkt_out 9)"
	ti="$(zp_cfg tcp_pkt_in 3)"
	uo="$(zp_cfg udp_pkt_out 9)"
	ui="$(zp_cfg udp_pkt_in 0)"

	$IPT -t mangle -N zapret_out || err=1
	$IPT -t mangle -N zapret_in || err=1

	if [ -n "$pt" ]; then
		$IPT -t mangle -A zapret_out -p tcp -m multiport --dports $pt $(zp_connbytes original $to) -m mark ! --mark $mark/$mark -j QUEUE || err=1
		if [ -n "$ti" ] && [ "$ti" -ge 1 ] 2>/dev/null; then
			$IPT -t mangle -A zapret_in -p tcp -m multiport --sports $pt $(zp_connbytes reply $ti) -j QUEUE || err=1
		fi
	fi
	if [ -n "$pu" ]; then
		$IPT -t mangle -A zapret_out -p udp -m multiport --dports $pu $(zp_connbytes original $uo) -m mark ! --mark $mark/$mark -j QUEUE || err=1
		if [ -n "$ui" ] && [ "$ui" -ge 1 ] 2>/dev/null; then
			$IPT -t mangle -A zapret_in -p udp -m multiport --sports $pu $(zp_connbytes reply $ui) -j QUEUE || err=1
		fi
	fi

	devs="$(zp_wan_devs)"
	if [ -n "$devs" ]; then
		for d in $devs; do
			$IPT -t mangle -I POSTROUTING 1 -o $d -j zapret_out || err=1
			$IPT -t mangle -I PREROUTING 1 -i $d -j zapret_in || err=1
		done
	else
		zp_log "WAN device unknown, applying to all interfaces. set wan_ifaces in /etc/config/zapret"
		$IPT -t mangle -I POSTROUTING 1 -j zapret_out || err=1
		$IPT -t mangle -I PREROUTING 1 -j zapret_in || err=1
	fi

	if [ $err = 1 ]; then
		zp_log "iptables rules failed. need: kmod-ipt-conntrack-extra iptables-mod-conntrack-extra kmod-ipt-ipopt iptables-mod-ipopt"
		zp_fw_del
		return 1
	fi
	return 0
}

zp_hostlist_params()
{
	# prints "<HOSTLIST> replacement|<HOSTLIST_NOAUTO> replacement"
	local mf user excl auto p pna
	mf="$(zp_cfg mode_filter hostlist)"
	[ "$mf" = hostlist -o "$mf" = autohostlist ] || { echo "|"; return; }
	user=$LISTDIR/zapret-hosts-user.txt
	excl=$LISTDIR/zapret-hosts-user-exclude.txt
	auto=$LISTDIR/zapret-hosts-auto.txt
	[ -f $user ] && p="--hostlist=$user"
	[ -f $excl ] && p="$p --hostlist-exclude=$excl"
	pna="$p"
	if [ "$mf" = autohostlist ]; then
		p="$p --hostlist-auto=$auto"
		p="$p --hostlist-auto-fail-threshold=$(zp_cfg autohostlist_fail_threshold 3)"
		p="$p --hostlist-auto-fail-time=$(zp_cfg autohostlist_fail_time 60)"
		p="$p --hostlist-auto-retrans-threshold=$(zp_cfg autohostlist_retrans_threshold 3)"
		pna="$pna --hostlist=$auto"
	fi
	echo "$p|$pna"
}

zp_build_opts()
{
	local mark opt u uopt hp p pna dbg
	mark="$(zp_cfg desync_mark 0x40000000)"
	opt="$(zp_cfg nfqws_opt)"
	u="$(zp_cfg user nobody)"
	uopt=
	[ -n "$u" ] && grep -q "^$u:" /etc/passwd && uopt="--user=$u"
	hp="$(zp_hostlist_params)"
	p="${hp%%|*}"
	pna="${hp##*|}"
	opt="$(echo "$opt" | sed -e "s|<HOSTLIST_NOAUTO>|$pna|g" -e "s|<HOSTLIST>|$p|g")"
	dbg=
	[ "$(zp_cfg log 0)" = 1 ] && dbg="--debug=syslog"
	echo "--qnum=$QNUM $uopt --dpi-desync-fwmark=$mark $dbg $opt"
}

zp_prepare_files()
{
	local u auto=$LISTDIR/zapret-hosts-auto.txt
	[ "$(zp_cfg mode_filter hostlist)" = autohostlist ] || return 0
	[ -f $auto ] || : >$auto
	u="$(zp_cfg user nobody)"
	[ -n "$u" ] && grep -q "^$u:" /etc/passwd && chown $u $auto 2>/dev/null
	return 0
}
