#!/bin/sh
# Bounded child, for commands invoked by the local root-only field tool.
#
# v7: the work is done by payload/bounded (source: bounded.c, no libc).
#  - the command keeps the caller's working directory and environment;
#  - it runs in its own session/process group; the whole group is bounded
#    by the limit, also descendants that changed cwd or were re-parented;
#  - its stdout/stderr go to a private file, never to the caller's pipe, so
#    the caller always gets EOF when this script ends (at the limit at most);
#  - no PID scanning for signals, no killall; the group id is pinned by the
#    unreaped main child.
# Reports (stderr, after the command output):
#  FIELD_COMMAND_TIMEOUT stage=main            main command exceeded the limit
#  FIELD_COMMAND_BACKGROUND_STOPPED main_exit=N main exited, but descendants in
#                                              its group were still running at
#                                              the limit and were stopped
#  FIELD_COMMAND_NESTED_GROUP_STOPPED pgid=N   inner bounded command stopped by
#                                              an outer timeout
#  FIELD_COMMAND_INTERRUPTED                   INT/TERM/HUP to the launcher
# Long-lived services must not be started through this script.
limit=$1
shift
case "$limit" in 2|5|10|15|35|90) ;; *) exit 64;; esac
unset LD_LIBRARY_PATH LD_PRELOAD
PATH=/tmp/hg633-dsl-field/bin:/tmp/hg633-dsl-test/stock/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
kit=$(CDPATH= cd "$(dirname "$0")" && pwd) || exit 70
work=/tmp/hg633-dsl-exec
mkdir -p "$work" && chmod 700 "$work" || exit 70
# The USB is mounted noexec: run a RAM copy, replaced atomically if it
# differs (a running copy keeps its old inode). Desktop tests may point
# HG633_BOUNDED_LAUNCHER at a native build instead.
launcher=${HG633_BOUNDED_LAUNCHER:-$work/bounded}
# v8: the target BusyBox has no cmp; compare with the firmware's own
# hg633-sha256 (desktop tests may override the tool). Without any usable
# comparer the safe atomic copy below simply runs every time.
sha_tool=${HG633_SHA256_TOOL:-/usr/sbin/hg633-sha256}
same() {
 [ -f "$2" ] || return 1
 if [ -x "$sha_tool" ]; then
  a=$("$sha_tool" "$1" 2>/dev/null | cut -d' ' -f1); b=$("$sha_tool" "$2" 2>/dev/null | cut -d' ' -f1)
  [ ${#a} -eq 64 ] && [ "$a" = "$b" ]; return
 fi
 cmp -s "$1" "$2" 2>/dev/null
}
if [ -z "${HG633_BOUNDED_LAUNCHER:-}" ] && ! same "$kit/payload/bounded" "$launcher"; then
 cp "$kit/payload/bounded" "$work/bounded.$$" && chmod 700 "$work/bounded.$$" && mv -f "$work/bounded.$$" "$launcher" || exit 70
fi
id="$$-$(tr -cd '0-9' </proc/uptime)"
# Nested call: keep its files under the outer registry name, so the outer
# exec.sh removes them even if an outer timeout stops this script.
case "${HG633_BOUNDED_REG:-}" in
 "$work"/o.*.reg) prefix="$HG633_BOUNDED_REG.n$id";;
 *) prefix="$work/o.$id";;
esac
out="$prefix.out";marks="$prefix.marks"
rm -f "$out" "$out.reg" "$marks"
"$launcher" "$limit" "$out" "$@" 2>"$marks"
result=$?
cat "$out" 2>/dev/null
cat "$marks" >&2 2>/dev/null
rm -f "$out" "$marks" "$out.reg" "$out.reg".*
exit "$result"
