#!/bin/sh
# Bounded child, for commands invoked by the local root-only field tool.
limit=$1
shift
case "$limit" in 2|5|10|15|35) ;; *) exit 64;; esac
unset LD_LIBRARY_PATH LD_PRELOAD
PATH=/tmp/hg633-dsl-field/bin:/tmp/hg633-dsl-test/stock/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
"$@" &
child=$!
(
 sleeper=''
 trap 'test -z "$sleeper" || kill "$sleeper" 2>/dev/null; exit 0' TERM HUP INT
 sleep "$limit" & sleeper=$!;wait "$sleeper"
 if [ -r "/proc/$child/cmdline" ]; then echo FIELD_COMMAND_TIMEOUT >&2;kill -KILL "$child";fi
) &
watch=$!
wait "$child";result=$?
kill "$watch" 2>/dev/null || :
exit "$result"
