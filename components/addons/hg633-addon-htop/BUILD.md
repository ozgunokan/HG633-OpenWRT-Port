# hg633-addon-htop build

Catalog-defined add-on (r32+, `v3-ipv6-52-extra`), no firmware update needed.
It ships one native file taken from `--binaries` (see `addon.json`): htop
3.5.3 (GPL-2.0-or-later), unmodified, linked statically with ncurses
6.6.20260801 (MIT-X11) and musl (MIT).

Sources:

| File | SHA-256 | From |
|---|---|---|
| `htop-3.5.3.tar.gz` | `edf25ee020a5263ffbef9eef5a8c14392bf74e78b3d5c8bc64d9343dd9a82605` | `https://codeload.github.com/htop-dev/htop/tar.gz/3.5.3` |
| `ncurses-6.6.20260801.tar.zst` | `a64061953353818a511e2ec7a284e10e89ac5ec62f3cdccc1ab549eb5f2d9c84` | tag `v6_6_20260801` of `https://github.com/ThomasDickey/ncurses-snapshots`, packed by the OpenWrt download step (its `PKG_MIRROR_HASH`) |

`build.sh` in this folder checks the hashes and builds the binary (455948
bytes, SHA-256 `e18c23b29cd4f7fcd85173666e966e86d25c95ff6f38e1e3e68d9cb5f02ba1aa`;
two builds in different folders were identical). It needs `musl-gcc` for ARM (the
one used for `hg633-software-fetch`), autoconf/automake, and `tic`/`infocmp` of
the same ncurses version: version 6.3 rejects its terminfo source.

The router has no terminfo database, so common terminals (xterm, linux, vt100,
screen, tmux, rxvt, ...) are compiled in. Delay accounting, sensors and
capabilities are off: they need newer kernels or extra libraries.

Runtime: add-on files may not be placed in `/usr/bin`, so `start` (boot; after an
installation, the first web page through `hg633addon_htop.lua`) makes the link
`/usr/bin/htop` and `stop` (removal) deletes it. Nothing
runs in the background. A factory reset removes the add-on without `stop`; the
link may then stay behind without a target, which is harmless.
Changed htop settings are stored in `/root/.config/htop/htoprc`.
