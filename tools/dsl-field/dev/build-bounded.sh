#!/bin/sh
# Rebuild payload/bounded from bounded.c and compare with the pinned hashes
# in dev/bounded.pin. Desktop only. Needs arm-linux-gnueabi-gcc and
# qemu-arm (for the ABI probe).
# Usage: sh dev/build-bounded.sh <kit dir> [--update]
set -eu
K=$(cd "$1" && pwd); pin=$K/dev/bounded.pin; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
CFLAGS="-O2 -nostdlib -static -ffreestanding -fno-builtin -fno-stack-protector -fno-pie -no-pie -Wall -Wno-misleading-indentation -Wl,--build-id=none -march=armv7-a -marm -Wl,-e,_start"
arm-linux-gnueabi-gcc $CFLAGS -o "$tmp/bounded" "$K/bounded.c"
arm-linux-gnueabi-strip "$tmp/bounded"
src=$(sha256sum "$K/bounded.c" | cut -d' ' -f1); bin=$(sha256sum "$tmp/bounded" | cut -d' ' -f1)
cc="arm-linux-gnueabi-gcc $(arm-linux-gnueabi-gcc -dumpversion)"
probe=$(qemu-arm "$tmp/bounded" --abi-probe) || { echo "BUILD_FAIL: ABI probe failed"; exit 1; }
echo "$probe"
if [ "${2:-}" = --update ]; then
 printf 'source_sha256=%s\nbinary_sha256=%s\ncompiler=%s\ncflags=%s\n' "$src" "$bin" "$cc" "$CFLAGS" >"$pin"
 cp "$tmp/bounded" "$K/payload/bounded"; chmod 755 "$K/payload/bounded"
 echo "PIN_UPDATED binary=$bin"; exit 0
fi
want_src=$(sed -n 's/^source_sha256=//p' "$pin"); want_bin=$(sed -n 's/^binary_sha256=//p' "$pin"); want_cc=$(sed -n 's/^compiler=//p' "$pin")
shipped=$(sha256sum "$K/payload/bounded" | cut -d' ' -f1)
[ "$src" = "$want_src" ] || { echo "PIN_MISMATCH: bounded.c changed ($src)"; exit 1; }
[ "$shipped" = "$want_bin" ] || { echo "PIN_MISMATCH: payload/bounded differs from pin"; exit 1; }
if [ "$bin" = "$want_bin" ]; then echo "REBUILD_IDENTICAL: $bin ($cc)"
else echo "REBUILD_DIFFERENT_COMPILER: got $bin with $cc; pinned build used $want_cc (source pin matched; ABI probe passed)"; fi
