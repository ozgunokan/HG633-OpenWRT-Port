#!/bin/sh
# Fresh clean DATA only: create this installation's persistent SSH host key.
# This does not enable SSH or set a shared/default password.
set -eu
key=/etc/hg633/host_rsa
[ ! -s "$key" ] || exit 0
umask 077
mkdir -p /tmp/hg633-firstboot
[ ! -L "$key" ] && [ ! -L "$key.new" ] || exit 1
if [ -f "$key.new" ]; then rm -f "$key.new"; fi
/usr/bin/dropbearkey -t rsa -s 2048 -f "$key.new" >/tmp/hg633-firstboot/key.log 2>&1
chmod 600 "$key.new"
mv "$key.new" "$key"
sync
