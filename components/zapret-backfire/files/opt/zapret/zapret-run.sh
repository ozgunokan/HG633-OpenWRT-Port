#!/bin/sh
# watchdog for nfqws on OpenWrt Backfire.
# linux 2.6.30 has no NFQUEUE --queue-bypass : if nfqws dies while QUEUE rules exist,
# queued web traffic is dropped. so rules live only while nfqws is alive.

. /opt/zapret/backfire.sh

set -f
trap '' HUP
OPTS="$(zp_build_opts)"
NPID=

cleanup()
{
	trap '' TERM INT
	zp_fw_del
	[ -n "$NPID" ] && kill $NPID 2>/dev/null
	rm -f $NFQPID
	exit 0
}
trap cleanup TERM INT

fails=0
while :; do
	t0=$(date +%s)
	$NFQWS $OPTS </dev/null >/dev/null 2>&1 &
	NPID=$!
	echo $NPID >$NFQPID
	sleep 2
	if kill -0 $NPID 2>/dev/null; then
		if zp_fw_add; then
			zp_log "nfqws running (pid $NPID)"
		else
			kill $NPID 2>/dev/null
		fi
	fi
	wait $NPID
	zp_fw_del
	NPID=
	rm -f $NFQPID
	t1=$(date +%s)
	if [ $((t1 - t0)) -lt 30 ]; then
		fails=$((fails + 1))
	else
		fails=0
	fi
	if [ $fails -ge 5 ]; then
		zp_log "nfqws keeps exiting, giving up. check with: /etc/init.d/zapret check"
		rm -f $RUNPID
		exit 1
	fi
	zp_log "nfqws exited, restarting in 5 seconds"
	sleep 5
done
