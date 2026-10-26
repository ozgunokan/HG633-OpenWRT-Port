#!/bin/sh
set -eu
unset LD_LIBRARY_PATH LD_PRELOAD
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
base=$(CDPATH= cd "$(dirname "$0")" && pwd)
exec /usr/bin/lua "$base/field.lua" "$base" "${1:-menu}" "${2:-}"
