#!/bin/sh
# Build Backfire-style .ipk packages (outer tar.gz container like "ipkg-build -c -o 0 -g 0")
# usage: sh mkipk.sh   -> ipk/*.ipk
set -e
SELF=$(cd "$(dirname "$0")" && pwd)
VER=72.20260307-bf1
OUT=$SELF/ipk
LISTS=${LISTS:-$SELF/lists}
FAKE=${FAKE:-$SELF/upstream/zapret-ef637c48-patched/files/fake}
WORK=$(mktemp -d)
TAR="tar --format=ustar --owner=0 --group=0 --numeric-owner --sort=name --mtime=@1772841600"
mkdir -p $OUT

ipk()
{
	# $1 - pkg dir (with data/ and control/), $2 - output file
	d=$1
	sz=$(du -sk $d/data | cut -f1)
	echo "Installed-Size: $((sz * 1024))" >>$d/control/control
	echo "2.0" >$d/debian-binary
	(cd $d/data && $TAR -czf ../data.tar.gz .)
	(cd $d/control && $TAR -czf ../control.tar.gz .)
	(cd $d && $TAR -czf $2 ./debian-binary ./data.tar.gz ./control.tar.gz)
	echo "created $2"
}

for arch in mips mipsel i386 armv7; do
	d=$WORK/zapret-$arch
	mkdir -p $d/data $d/control
	cp -a $SELF/files/etc $SELF/files/opt $d/data/
	rm -rf $d/data/usr
	mkdir -p $d/data/opt/zapret/nfq $d/data/opt/zapret/ipset $d/data/opt/zapret/files/fake
	install -m 755 $SELF/bin/$arch/nfqws $d/data/opt/zapret/nfq/nfqws
	install -m 644 $LISTS/zapret-hosts-user.txt $LISTS/zapret-hosts-user-exclude.txt $LISTS/zapret-hosts-google.txt $d/data/opt/zapret/ipset/
	install -m 644 $FAKE/* $d/data/opt/zapret/files/fake/
	chmod 755 $d/data/etc/init.d/zapret $d/data/etc/hotplug.d/iface/90-zapret $d/data/opt/zapret/zapret-run.sh
	chmod 644 $d/data/opt/zapret/backfire.sh $d/data/etc/config/zapret
	cat >$d/control/control <<EOF
Package: zapret
Version: $VER
Depends: iptables, kmod-nfnetlink-queue, kmod-ipt-conntrack-extra, iptables-mod-conntrack-extra, kmod-ipt-ipopt, iptables-mod-ipopt
Source: https://github.com/remittor/zapret-openwrt
Section: net
Priority: optional
Maintainer: bol-van, remittor (Backfire port)
Architecture: all
Description: zapret nfqws DPI bypass, v72 ported to OpenWrt Backfire 10.03 (linux 2.6.30).
 Static $arch build. Uses iptables -j QUEUE (queue 0), watchdog instead of --queue-bypass.
EOF
	cat >$d/control/conffiles <<EOF
/etc/config/zapret
/opt/zapret/ipset/zapret-hosts-user.txt
/opt/zapret/ipset/zapret-hosts-user-exclude.txt
/opt/zapret/ipset/zapret-hosts-google.txt
EOF
	cat >$d/control/postinst <<EOF
#!/bin/sh
[ -n "\${IPKG_INSTROOT}" ] && exit 0
if ! /opt/zapret/nfq/nfqws --version >/dev/null 2>&1; then
	echo "!!! /opt/zapret/nfq/nfqws bu islemcide calismiyor."
	echo "!!! Yanlis paket: bu ipk '$arch' icin. Router islemcinize uygun olani kurun"
	echo "!!! (ar71xx/atheros/ramips = mips, brcm47xx/brcm63xx = mipsel, x86 = i386, ARMv7 = armv7)."
	exit 0
fi
/etc/init.d/zapret enable
/etc/init.d/zapret start
exit 0
EOF
	cat >$d/control/prerm <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/zapret stop >/dev/null 2>&1
/etc/init.d/zapret disable >/dev/null 2>&1
exit 0
EOF
	chmod 755 $d/control/postinst $d/control/prerm
	ipk $d $OUT/zapret_${VER}_${arch}.ipk
done

# LuCI 0.9 / 0.10 app (architecture independent)
d=$WORK/luci
mkdir -p $d/data $d/control
cp -a $SELF/files/usr $d/data/
find $d/data -type f -exec chmod 644 {} +
cat >$d/control/control <<EOF
Package: luci-app-zapret
Version: $VER
Depends: zapret
Source: https://github.com/remittor/zapret-openwrt
Section: luci
Priority: optional
Maintainer: remittor (Backfire port)
Architecture: all
Description: LuCI 0.9/0.10 (Backfire) web interface for zapret
EOF
cat >$d/control/postinst <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
if ! uci show ucitrack 2>/dev/null | grep -q "init=zapret"; then
	uci add ucitrack zapret >/dev/null
	uci set ucitrack.@zapret[-1].init=zapret
	uci commit ucitrack
fi
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
exit 0
EOF
cat >$d/control/postrm <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
exit 0
EOF
chmod 755 $d/control/postinst $d/control/postrm
ipk $d $OUT/luci-app-zapret_${VER}_all.ipk

rm -rf $WORK
