#!/bin/sh
HG633_PPP_IFACE="$1"
HG633_PPP_LOCAL="$4"
HG633_PPP_REMOTE="$5"
HG633_PPP_PARAM="$6"
export HG633_PPP_IFACE HG633_PPP_LOCAL HG633_PPP_REMOTE HG633_PPP_PARAM
exec /usr/bin/lua /usr/sbin/hg633-wan-apply --ppp-event down
