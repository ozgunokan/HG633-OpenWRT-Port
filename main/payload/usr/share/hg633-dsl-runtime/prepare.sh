#!/bin/sh
# Runtime only: no raw NAND/MAIN flash, boot installation or WAN config changes.
set -eu
base=$1
state=/tmp/hg633-dsl-field
stock=/tmp/hg633-dsl-test/stock
unset LD_LIBRARY_PATH LD_PRELOAD
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
# Baseline kernel uses the payload module; the installed IPv6 kernel uses its
# rebuilt compat module (same exports; vendor imports verified against it).
compat="$base/payload/hg633_dsl_compat.ko"
if [ "$(cat /proc/version)" != "$(cat "$base/payload/kernel-id.txt")" ]; then
 test -f /usr/share/hg633-routing/ipv6-kernel-version && test "$(cat /proc/version)" = "$(cat /usr/share/hg633-routing/ipv6-kernel-version)" && test -f /lib/modules/hg633-ipv6-dsl-compat.ko || { echo WRONG_KERNEL_ABORT;exit 1; }
 compat=/lib/modules/hg633-ipv6-dsl-compat.ko
fi
test -e /proc/hg633_flash_tag || { echo EXPECTED_HG633_ENVIRONMENT_MISSING;exit 1; }
test "$(/usr/sbin/hg633-sha256 /v/ld-uClibc.so.0 | cut -d' ' -f1)" = 6028452c7cd2cd8841688059633cabd9d244766d9c2a59069231e37ac71aff55 || { echo STOCK_LOADER_HASH_MISMATCH;exit 1; }
mkdir -p "$state/bin" "$state/cli" "$stock/bin" "$stock/lib" "$stock/etc"
chmod 700 "$state" /tmp/hg633-dsl-test
# Copy into RAM even when the USB filesystem is mounted noexec.
for rel in api/intf/addroot api/intf/add api/intf/delete api/ecs/chip/set_chip_attr; do
 test -f "/v/cli/$rel" || { echo "REQUIRED_CLI_DEFINITION_MISSING: /v/cli/$rel";exit 1; }
 want=$(/usr/sbin/hg633-sha256 "$base/cli/$rel" | cut -d' ' -f1)
 got=$(/usr/sbin/hg633-sha256 "/v/cli/$rel" | cut -d' ' -f1)
 test "$want" = "$got" || { echo "CLI_DEFINITION_HASH_MISMATCH: $rel";exit 1; }
done
cp "$base/bin/hi_cli" "$state/bin/hi_cli.new";chmod 700 "$state/bin/hi_cli.new";mv "$state/bin/hi_cli.new" "$state/bin/hi_cli"
cp "$base/payload/read-secret" "$state/bin/read-secret.new";chmod 700 "$state/bin/read-secret.new";mv "$state/bin/read-secret.new" "$state/bin/read-secret"
cp "$base/payload/dsl-netprobe" "$state/bin/dsl-netprobe.new";chmod 700 "$state/bin/dsl-netprobe.new";mv "$state/bin/dsl-netprobe.new" "$state/bin/dsl-netprobe"
cp "$base/payload/ca-certificates.crt" "$state/ca-certificates.crt"
"$state/bin/dsl-netprobe" selftest || { echo NETWORK_HELPER_SELFTEST_FAILED;exit 1; }
for file in "$base"/payload/lib/*; do
 name=${file##*/};cp "$file" "$stock/lib/$name.new";mv "$stock/lib/$name.new" "$stock/lib/$name"
done
for name in tricmd triboot xtmcmd; do
 cp "$base/payload/$name" "$stock/bin/$name.new";chmod 700 "$stock/bin/$name.new";mv "$stock/bin/$name.new" "$stock/bin/$name"
done
cp "$base/payload/tri_image.bin" "$stock/etc/tri_image.bin"
if [ ! -d /sys/module/hg633_dsl_compat ]; then insmod "$compat";fi
grep -q '^chip=00056101$' /proc/hg633_dsl_compat || { echo WRONG_CHIP_ABORT;exit 1; }
if [ ! -d /sys/module/ipcdrv ]; then insmod "$base/payload/ipcdrv.ko";fi
if [ ! -d /sys/module/tri_ctl ]; then insmod "$base/payload/tri_ctl.ko";fi
major=$(awk '$2=="ipcdrv" {print $1}' /proc/devices)
test "$major" = 251 || { echo UNEXPECTED_IPC_MAJOR;exit 1; }
if [ ! -e /dev/ipcdrv ]; then mknod /dev/ipcdrv c "$major" 0;chmod 600 /dev/ipcdrv;fi
ready=$(sh "$base/exec.sh" 5 "$stock/bin/tricmd" is-dev-ready 2>&1 || :)
if ! printf '%s\n' "$ready" | grep -q 'Yes: 0'; then
 # The stock loader maps physical 0x80000000..0x80800000. Reject overlap.
 awk '/: System RAM$/ {split($1,a,"-"); print a[1],a[2]}' /proc/iomem >"$state/ram-ranges"
 lua - "$state/ram-ranges" <<'LUA'
local n=0
for line in io.lines(arg[1]) do local a,b=line:match('(%x+)%s+(%x+)');a=tonumber(a,16);b=tonumber(b,16);assert(a and b and (b<0x80000000 or a>=0x80800000),'DSL RAM overlaps Linux');n=n+1 end
assert(n>0,'Cannot validate Linux RAM')
LUA
 if [ ! -e /dev/mem ]; then mknod /dev/mem c 1 1;chmod 600 /dev/mem;touch "$state/created-mem";fi
 test ! -e /tmp/dsl-field.bin
 ln -s "$stock/etc/tri_image.bin" /tmp/dsl-field.bin
 # Use a short path: stock upload-image has a 64-byte command buffer.
 PATH="$state/bin:$stock/bin:$PATH";export PATH
 sh "$base/exec.sh" 35 "$stock/bin/tricmd" upload-image /tmp/dsl-field.bin repeat 1 || :
 rm -f /tmp/dsl-field.bin
 if [ -f "$state/created-mem" ]; then rm -f /dev/mem "$state/created-mem";fi
fi
sh "$base/exec.sh" 5 "$stock/bin/tricmd" is-dev-ready | grep -q 'Yes: 0' || { echo DSL_FIRMWARE_NOT_READY;exit 1; }
sh "$base/exec.sh" 5 "$stock/bin/tricmd" version
echo DSL_RUNTIME_READY_NO_AUTOBOOT
