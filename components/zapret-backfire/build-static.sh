#!/bin/sh
# Build fully static zapret binaries (nfqws, ip2net, mdig) for OpenWrt Backfire (linux 2.6.30/2.6.32).
# Static musl binaries do not depend on Backfire's old uClibc 0.9.30, so they run on any Backfire build
# of the matching CPU family.
#
# Requirements: python3 -m ziglang (pip install ziglang), zapret source at $ZSRC (patched with patches/*.patch),
#               tarballs of libmnl, libnfnetlink, libnetfilter_queue and zlib source dir in $LIBSRC.
set -e
SELF=$(cd "$(dirname "$0")" && pwd)

ZIG="python3 -m ziglang"
ZSRC=${ZSRC:-$HOME/zsrc}
LIBSRC=${LIBSRC:-$HOME/libsrc}
OUT=${OUT:-$HOME/zapret-backfire/bin}
WORK=${WORK:-$HOME/build}

# name  zig-target  cpu
TARGETS="
mips   mips-linux-musleabi   mips32
mipsel mipsel-linux-musleabi mips32
i386   x86-linux-musl        i486
armv7  arm-linux-musleabi    cortex_a9-vfp2-vfp3-vfp3d16-vfp3d16sp-vfp3sp-fp64-neon-fp16-d32
"

build_one()
{
	name=$1; target=$2; cpu=$3
	pfx=$WORK/$name/sysroot
	mkdir -p $pfx $WORK/$name
	CC="$ZIG cc -target $target -mcpu=$cpu"
	AR="$ZIG ar"
	RANLIB="$ZIG ranlib"
	CFLAGS="-Os -ffunction-sections -fdata-sections"
	export CC AR RANLIB CFLAGS
	host=$(echo $target | sed 's/-linux-.*/-linux-musl/; s/^x86-/i486-/')

	# zlib
	rm -rf $WORK/$name/zlib && cp -a $LIBSRC/zlib $WORK/$name/zlib
	(cd $WORK/$name/zlib && CHOST=$host ./configure --static --prefix=$pfx >/dev/null && make -s libz.a && make -s install >/dev/null)

	for lib in libmnl-1.0.5 libnfnetlink-1.0.2 libnetfilter_queue-1.0.5; do
		rm -rf $WORK/$name/$lib
		tar -C $WORK/$name -xjf $LIBSRC/$(echo $lib | sed 's/libnetfilter_queue-/libnetfilter-queue_/; s/-\([0-9]\)/_\1/').orig.tar.bz2
		(cd $WORK/$name/$lib && \
			PKG_CONFIG_PATH=$pfx/lib/pkgconfig PKG_CONFIG_LIBDIR=$pfx/lib/pkgconfig \
			./configure --host=$host --prefix=$pfx --enable-static --disable-shared >/dev/null && \
			make -s >/dev/null && make -s install >/dev/null)
	done

	mkdir -p $OUT/$name
	ZCF="-Wno-date-time -DZAPRET_GH_VER=72.20260307-backfire -DZAPRET_GH_HASH=ef637c482c7e64f3063f35dc2b10201e98d18e6d -I$SELF/compat -std=gnu99 -Os -ffunction-sections -fdata-sections -static -s -I$pfx/include"
	ZLF="-L$pfx/lib -Wl,--gc-sections"
	(cd $ZSRC/nfq && $CC $ZCF -o $OUT/$name/nfqws *.c crypto/*.c $ZLF -lnetfilter_queue -lnfnetlink -lmnl -lz)
	(cd $ZSRC/ip2net && $CC $ZCF -o $OUT/$name/ip2net *.c $ZLF)
	(cd $ZSRC/mdig && $CC $ZCF -o $OUT/$name/mdig *.c $ZLF -lpthread)
	echo "built $name"
}

echo "$TARGETS" | while read name target cpu; do
	[ -n "$name" ] || continue
	build_one $name $target $cpu
done
