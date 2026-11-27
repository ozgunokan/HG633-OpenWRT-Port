#!/bin/sh
# Attach the already provisioned DATA volume. Never format or create volumes.
# DATA is 0x580000..0x2460000, or 0x580000..0x7460000 once the SLAVE bank and
# the unused area after it were erased (decided by hg633_data_ubi at probe).
# Any failure on the new path falls back to the previous standard path.
set -u
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
[ "${1:-}" = --boot ] || exit 2
exec > /tmp/hg633-storage-start.log 2>&1
mkdir -p /newroot
source_addr=$(sed -n 's/^source=\([0-9a-fA-F]*\) checked_read=0.*/0x\1/p' /proc/hg633_flash_tag)
[ -n "$source_addr" ] || exit 1
P=/sys/module/hg633_data_ubi/parameters

data_ok() { [ "$(cat /sys/class/mtd/mtd0/name 2>/dev/null)" = hg633-data-ubi ]; }
root_ok() { [ "$(cat /sys/class/mtd/mtd1/name 2>/dev/null)" = hg633-root ]; }
unload() { rmmod ubi 2>/dev/null; rmmod hg633_data_ubi 2>/dev/null; return 0; }

attach() {
    # $1: driver module, $2: extra parameters
    insmod "$1" enable_probe=1 flash_tag_addr="$source_addr" enable_write=1 $2 || return 1
    data_ok || return 1
    echo "HG633_DATA $(cat /sys/class/mtd/mtd0/size) ext_state=$(cat $P/ext_state 2>/dev/null || echo none)"
    insmod /lib/modules/hg633_ubi.ko mtd=0 || return 1
    root_ok
}

if attach /lib/modules/hg633_data_ubi.ko ""; then
    echo HG633_STORAGE_DRIVER_CURRENT
elif unload && attach /lib/modules/hg633_data_ubi.ko force_standard=1; then
    echo HG633_STORAGE_EXTENSION_SKIPPED
elif unload && attach /lib/modules/hg633_data_ubi_std.ko ""; then
    echo HG633_STORAGE_DRIVER_PREVIOUS
else
    exit 1
fi

if [ "$(cat $P/ext_state 2>/dev/null || echo 0)" = 1 ]; then
    if [ ! -c /dev/ubi0 ]; then
        d=$(cat /sys/class/ubi/ubi0/dev)
        mknod /dev/ubi0 c "${d%:*}" "${d#*:}"
    fi
    grow=$(/sbin/hg633-ubi-grow --grow-root) || grow=HG633_ROOT_GROW_FAILED
    echo "$grow"
    case "$grow" in ROOT_VOLUME_GROWN*)
        # gluebi keeps the old root size until UBI is attached again.
        rmmod ubi && insmod /lib/modules/hg633_ubi.ko mtd=0 && root_ok && echo HG633_UBI_REATTACHED || exit 1
    esac
fi

set -e
[ -b /dev/mtdblock1 ] || mknod /dev/mtdblock1 b 31 1
mount -t jffs2 -o noatime /dev/mtdblock1 /newroot
[ -x /newroot/bin/busybox ]
[ -x /newroot/sbin/hg633-supervisor ]
grep -q '^HG633_UBI_ROOT_V1$' /newroot/etc/hg633/storage-release
/newroot/sbin/hg633-supervisor --self-test
/bin/busybox chroot /newroot /bin/sh -c 'test -x /sbin/hg633-supervisor && test -x /usr/sbin/dropbear'
# /tmp and /var logs remain volatile; settings and packages live on JFFS2.
mount -t tmpfs -o mode=1777,size=24m tmpfs /newroot/tmp
mkdir -p /newroot/tmp/hg633-storage /newroot/tmp/lock /newroot/tmp/run /newroot/tmp/log /newroot/tmp/opkg-lists
printf 'UBI_JFFS2_ROOT_READY\n' > /newroot/tmp/hg633-storage/status
cp /tmp/hg633-storage-start.log /newroot/tmp/hg633-storage-start.log
for surface in proc sys dev/pts; do
    mount -o move "/$surface" "/newroot/$surface"
done
# PID1 invokes BusyBox switch_root only after this script completes.
exit 0
