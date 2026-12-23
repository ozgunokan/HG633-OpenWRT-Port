#!/bin/sh
# Build the static htop of this add-on (see BUILD.md).
# build.sh WORK SOURCES MUSL_GCC TIC_DIR
#   WORK      new, empty directory      SOURCES  folder with the two archives
#   MUSL_GCC  musl-gcc of the ARM musl  TIC_DIR  tic and infocmp of the same ncurses version
# autoreconf (autoconf, automake) must be on the PATH.
set -e
W=$1; S=$2; CC=$3; TIC=$4; export CC
mkdir "$W"; W=$(cd "$W" && pwd); cd "$W"
(cd "$S" && sha256sum -c -) <<'H'
edf25ee020a5263ffbef9eef5a8c14392bf74e78b3d5c8bc64d9343dd9a82605  htop-3.5.3.tar.gz
a64061953353818a511e2ec7a284e10e89ac5ec62f3cdccc1ab549eb5f2d9c84  ncurses-6.6.20260801.tar.zst
H
tar xzf "$S/htop-3.5.3.tar.gz"; zstd -dc "$S/ncurses-6.6.20260801.tar.zst" | tar xf -
CFLAGS="-Os -march=armv7-a -mfloat-abi=soft -ffunction-sections -fdata-sections"; export CFLAGS
mkdir ncurses-6.6.20260801/b; cd ncurses-6.6.20260801/b
# No terminal database on the router: the common entries are compiled in.
../configure --build=x86_64-linux-gnu --host=arm-linux-gnueabi --prefix="$W/prefix" --enable-widec \
 --without-cxx --without-cxx-binding --without-ada --without-manpages --without-tests --without-progs \
 --without-debug --without-shared --with-normal --disable-database --disable-home-terminfo --without-dlsym \
 --disable-stripping --enable-overwrite --with-build-cc=gcc --with-build-cflags=-O1 \
 --with-tic-path="$TIC/tic" --with-infocmp-path="$TIC/infocmp" \
 --with-fallbacks=xterm-256color,xterm,linux,vt100,vt102,ansi,screen,screen-256color,tmux,tmux-256color,rxvt,dumb
make libs; make install.libs install.includes
cd "$W/htop-3.5.3"; autoreconf -fi
printf '#!/bin/sh\ncase "$1" in --atleast-pkgconfig-version*) exit 0;; esac\nexit 1\n' > "$W/pkg-config-none"; chmod +x "$W/pkg-config-none"
PKG_CONFIG="$W/pkg-config-none" CURSES_CFLAGS="-I$W/prefix/include" CURSES_LIBS=-lncursesw \
CPPFLAGS="-I$W/prefix/include -DNCURSES_STATIC -idirafter /usr/arm-linux-gnueabi/include" LDFLAGS="-L$W/prefix/lib -static -Wl,--gc-sections" \
./configure --build=x86_64-linux-gnu --host=arm-linux-gnueabi --sysconfdir=/etc --enable-unicode --enable-static \
 --disable-capabilities --disable-sensors --disable-delayacct --disable-hwloc --disable-backtrace
make
arm-linux-gnueabi-strip -s htop -o "$W/htop"; sha256sum "$W/htop"
