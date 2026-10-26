#!/bin/sh
# Only the current managed WAN DHCP instance may update the uplink.
exec /usr/bin/lua /usr/sbin/hg633-wan-apply --dhcp-event "$1"
