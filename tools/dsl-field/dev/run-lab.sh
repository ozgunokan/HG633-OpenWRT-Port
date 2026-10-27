#!/bin/bash
# HG633 DSL desktop lab. NOT for the router.
#
# Isolation (v7): the whole lab runs inside NEW network, mount and PID
# namespaces (unshare). Inside them:
#  - the host's interfaces, routes and default WAN are not visible and are
#    never touched; the fake PPP link and fake ISP exist only there;
#  - /tmp is a private tmpfs, so /tmp/hg633-dsl-field, /tmp/hg633-dsl-exec
#    and every work file are private; the kit is bind-mounted read-only;
#  - the ISP side is a child network namespace owned by a lab process
#    (no `ip netns`, nothing under /run/netns);
#  - when the lab ends, the kernel removes all of it (--kill-child).
# Setup is fail-fast; cleanup only touches resources this run created.
# The outer part records host links/routes/runtime dirs before and after
# and fails if anything changed.
#
# Needs: root, util-linux unshare/nsenter, iproute2, lua5.1, qemu-user
# (qemu-arm), net-tools (route/ifconfig), iputils-ping, iptables, openssl,
# python3.
# Usage: sudo bash dev/run-lab.sh <kit dir> [--collision-test]
set -euo pipefail

die() { echo "LAB_SETUP_FAILED: $*" >&2; exit 2; }

if [ "${HG633_LAB_INNER:-}" != 1 ]; then
 [ $# -ge 1 ] || die "usage: run-lab.sh <kit dir> [--collision-test]"
 [ "$(id -u)" = 0 ] || die "root required"
 for t in unshare nsenter ip lua5.1 qemu-arm route ping iptables openssl python3 awk; do
  command -v "$t" >/dev/null 2>&1 || die "missing tool: $t"
 done
 K=$(cd "$1" && pwd) || die "kit not found"
 [ -f "$K/exec.sh" ] && [ -f "$K/probes.lua" ] && [ -f "$K/payload/bounded" ] || die "not a kit directory: $K"
 snap() {
  ip -o link show | awk '{print $2,$3}' | sed 's/@[^:]*:/:/'
  echo '--- routes'; ip route show table all 2>/dev/null | grep -v '^local\|^broadcast' || true
  echo '--- runtime dirs'; ls -la /tmp/hg633-dsl-field /tmp/hg633-dsl-exec 2>&1 | sed 's/ [A-Z][a-z][a-z] .* / /' || true
  echo '--- netns'; ls /run/netns 2>/dev/null || true
 }
 before=$(snap)
 set +e
 unshare --net --mount --pid --fork --kill-child --mount-proc \
  env HG633_LAB_INNER=1 HG633_LAB_KIT="$K" bash "$0" "$@"
 rc=$?
 set -e
 after=$(snap)
 if [ "$before" != "$after" ]; then
  echo "LAB_HOST_CHANGED: host links/routes/runtime dirs differ after the lab" >&2
  diff <(echo "$before") <(echo "$after") >&2 || true
  exit 3
 fi
 echo "LAB_HOST_UNCHANGED: host links, routes, /run/netns and /tmp/hg633-* identical before/after"
 exit $rc
fi

# ---------------- inside the private namespaces ----------------
SRC=$HG633_LAB_KIT
mount --make-rprivate / || die "cannot make mounts private"
mount -t tmpfs hg633lab /mnt || die "cannot mount private /mnt"
mkdir /mnt/kit && mount --bind "$SRC" /mnt/kit && mount -o remount,bind,ro /mnt/kit || die "cannot bind kit read-only"
mount -t tmpfs hg633labtmp /tmp || die "cannot mount private /tmp"
# sysfs shows the network namespace of the mounter: remount it here so
# /sys/class/net lists only lab interfaces.
mount -t sysfs hg633labsys /sys || die "cannot mount lab sysfs"
K=/mnt/kit; D=$K/dev; W=/tmp/lab; R=/tmp/hg633-dsl-field
mkdir -p "$W" "$R/bin"
ip link set lo up

isp_pid=''
created_links=()
cleanup() {
 # Only what this run created; the namespaces vanish anyway on exit.
 if [ -n "$isp_pid" ]; then kill "$isp_pid" 2>/dev/null || true; fi
 for l in "${created_links[@]:-}"; do [ -n "$l" ] && ip link del "$l" 2>/dev/null || true; done
}
trap cleanup EXIT

setup_link() {
 # Pre-flight: refuse to reuse or replace an existing interface name.
 for name in ppp-dsltest ispside; do
  if ip link show "$name" >/dev/null 2>&1; then die "interface $name already exists; refusing to touch it"; fi
 done
 ip link add ppp-dsltest type veth peer name ispside || die "veth create failed"
 created_links+=(ppp-dsltest)
 unshare --net sleep 100000 & isp_pid=$!
 sleep 0.3; kill -0 "$isp_pid" || die "ISP namespace process failed"
 ip link set ispside netns "$isp_pid" || die "move ispside failed"
 ip addr add 10.108.197.162/32 peer 10.108.128.1 dev ppp-dsltest || die "local address failed"
 ip link set ppp-dsltest up || die "link up failed"
 nsenter -t "$isp_pid" -n sh -ec 'ip link set lo up; ip addr add 10.108.128.1/32 peer 10.108.197.162 dev ispside; ip link set ispside up; ip addr add 1.1.1.1/32 dev lo; ip addr add 9.9.9.9/32 dev lo; ip route add default dev ispside' || die "ISP side setup failed"
}

if [ "${2:-}" = --collision-test ]; then
 # A pre-existing interface with the lab name must stop setup and survive.
 ip link add ppp-dsltest type veth peer name preexist0 || die "cannot create pre-existing test interface"
 ip link set ppp-dsltest alias hg633-preexisting || die "cannot mark pre-existing interface"
 set +e; ( setup_link ) 2>"$W/collision.err"; rc=$?; set -e
 if [ $rc -ne 0 ] && grep -q 'already exists' "$W/collision.err" && ip link show ppp-dsltest | grep -q 'alias hg633-preexisting' && ip link show preexist0 >/dev/null 2>&1; then
  echo "LAB_COLLISION_TEST_OK: setup refused; pre-existing ppp-dsltest and its peer kept unchanged"
  exit 0
 fi
 echo "LAB_COLLISION_TEST_FAIL rc=$rc"; cat "$W/collision.err"; exit 1
fi

setup_link
cd "$W"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ca.key -out ca.pem -days 3 -subj /CN=LabRoot 2>/dev/null
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout srv.key.orig -out srv.csr -subj /CN=one.one.one.one 2>/dev/null
printf 'subjectAltName=DNS:one.one.one.one\n' > ext
openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out good.pem -days 2 -extfile ext 2>/dev/null
mkdir ca2; touch ca2/index.txt; echo 01 > ca2/serial
printf '[ca]\ndefault_ca=x\n[x]\ndatabase=ca2/index.txt\nserial=ca2/serial\nnew_certs_dir=ca2\ndefault_md=sha256\npolicy=p\ncopy_extensions=copy\n[p]\ncommonName=supplied\n' > ca.cnf
openssl ca -batch -config ca.cnf -cert ca.pem -keyfile ca.key -in srv.csr -out future.pem -startdate 20300101000000Z -enddate 20310101000000Z -extfile ext >/dev/null 2>&1 || die "future cert"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout self.key -out selfsigned.pem -days 2 -subj /CN=one.one.one.one 2>/dev/null
mkdir -p "$W/real"; cp "$K/payload/dsl-netprobe" "$W/real/dsl-netprobe"; chmod +x "$W/real/dsl-netprobe"
printf '#!/bin/sh\nexec /usr/bin/qemu-arm %s/real/dsl-netprobe "$@"\n' "$W" > "$R/bin/dsl-netprobe"; chmod +x "$R/bin/dsl-netprobe"
printf '#!/bin/sh\nexec /usr/bin/qemu-arm %s/payload/bounded "$@"\n' "$K" > "$W/bounded-arm"; chmod +x "$W/bounded-arm"
export HG633_BOUNDED_LAUNCHER=$W/bounded-arm
cat > "$R/bin/ifconfig" <<'IF'
#!/bin/sh
# busybox-style output for the lab PPP device
if [ $# -eq 1 ]; then a=$(ip -4 -o addr show dev "$1" | awk '{print $4}' | cut -d/ -f1 | head -1); [ -n "$a" ] || exit 1; echo "$1 Link encap:Point-to-Point Protocol"; echo "          inet addr:$a  P-t-P:10.108.128.1  Mask:255.255.255.255"; exit 0; fi
exec /usr/sbin/ifconfig "$@"
IF
chmod +x "$R/bin/ifconfig"
cat "$K/payload/ca-certificates.crt" ca.pem > "$R/ca-certificates.crt"
printf 'ppp-dsltest 10.108.197.162 10.108.128.1\n' > "$R/lease"

server_pid=''
server() {
 [ -n "$server_pid" ] && { kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; }
 cp "$W/$1.pem" "$W/srv.pem"
 if [ "$1" = selfsigned ]; then cp "$W/self.key" "$W/srv.key"; else cp "$W/srv.key.orig" "$W/srv.key"; fi
 nsenter -t "$isp_pid" -n python3 -I "$D/isp.py" "$W" > "$W/isp.log" 2>&1 & server_pid=$!
 sleep 1; kill -0 "$server_pid" || die "ISP server failed"
}
fails=0
scenario() { # name dir expect_result expect_capture expect_lower [lower-device]
 echo "== $1"
 mkdir -p "$W/out-$2"
 line=$(LUA_PATH="$D/stubs/?.lua;;" lua5.1 "$D/harness.lua" "$K" "$W/out-$2" ${6:-} | tee "$W/out-$2.say" | grep LAB_RESULT || true)
 grep -E 'PAKET|DOGRULANMADI|saat' "$W/out-$2.say" || true
 echo "$line"
 case "$line" in *"result=$3 "*"capture_complete=$4 ppp=ready lower=$5 "*) echo "SCENARIO_OK";; *) echo "SCENARIO_FAIL expected result=$3 capture_complete=$4 lower=$5"; fails=$((fails+1));; esac
}
server good; scenario 'working line' good HTTPS_VERIFIED_OVER_DSL true ready
server future; scenario 'certificate dated in the future (lab clock correct)' future HTTP_REACHABLE_HTTPS_NOT_PROVEN true ready
server selfsigned; scenario 'untrusted certificate' untrusted HTTP_REACHABLE_HTTPS_NOT_PROVEN true ready
server good
nsenter -t "$isp_pid" -n iptables -A INPUT -d 1.1.1.1 -j DROP; nsenter -t "$isp_pid" -n iptables -A INPUT -d 9.9.9.9 -j DROP
scenario 'PPP up, public targets silent' silent NO_SUCCESSFUL_PUBLIC_APPLICATION_PROBE true ready
nsenter -t "$isp_pid" -n iptables -F
scenario 'lower capture interface missing' nolower HTTPS_VERIFIED_OVER_DSL false failed dsl_field.99
left=$(ip route | grep -cE '^(1\.1\.1\.1|9\.9\.9\.9)' || true)
echo "probe host routes left in lab namespace: $left"; [ "$left" = 0 ] || fails=$((fails+1))
stray=$(ps -eo args | grep -E '^/usr/bin/qemu-arm .*dsl-netprobe' || true)
[ -z "$stray" ] && echo "no capture helpers left" || { echo "stray: $stray"; fails=$((fails+1)); }
[ "$fails" = 0 ] && echo "LAB_OK: all scenarios as expected" || { echo "LAB_FAIL: $fails"; exit 1; }
