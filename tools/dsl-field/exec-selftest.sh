#!/bin/sh
# exec.sh / bounded regression. Runs only sleep/echo/sh/test; no network,
# GPIO, DSL or configuration access. About 25 seconds.
# Usage: sh exec-selftest.sh <kit dir> [exec.sh path override]
set -u
base=$1
runner=${2:-$base/exec.sh}
fail=0;n=0
up() { cut -d. -f1 /proc/uptime; }
check() { n=$((n+1)); if eval "$2"; then :; else echo "EXEC_SELFTEST_FAIL: $1" >&2; fail=1; fi; }
has() { case "$1" in *"$2"*) return 0;; esac; return 1; }
alive() { test -n "$1" && kill -0 "$1" 2>/dev/null; }
sleep 60 & bystander=$!

# v8: kernel ABI probe of the shipped launcher (guards around sigset and
# siginfo buffers), then the RAM copy must match the kit payload.
sh "$runner" 5 /bin/true >/dev/null 2>&1
launcher=${HG633_BOUNDED_LAUNCHER:-/tmp/hg633-dsl-exec/bounded}
out=$("$launcher" --abi-probe 2>&1); rc=$?
check 'launcher kernel ABI probe' '[ $rc -eq 0 ] && has "$out" ABI_PROBE_OK'
echo "$out" | grep -E 'ABI_PROBE' >&2
if [ -z "${HG633_BOUNDED_LAUNCHER:-}" ]; then
 tool=${HG633_SHA256_TOOL:-/usr/sbin/hg633-sha256}
 if [ -x "$tool" ]; then
  a=$("$tool" "$base/payload/bounded" | cut -d' ' -f1); b=$("$tool" "$launcher" | cut -d' ' -f1)
  check 'RAM launcher copy matches kit payload' '[ ${#a} -eq 64 ] && [ "$a" = "$b" ]'
 fi
fi

# Main command exceeds the limit.
t=$(up); out=$(sh "$runner" 2 /bin/sh -c 'sleep 7; echo LATE' 2>&1); d=$(( $(up)-t ))
check 'main timeout bounded' '[ $d -le 4 ]'
check 'main timeout reported' 'has "$out" "FIELD_COMMAND_TIMEOUT stage=main"'
check 'main timeout output cut' '! has "$out" LATE'

# Review v5: main exits early, background keeps the old output pipe.
t=$(up); out=$(sh "$runner" 2 /bin/sh -c 'sleep 6 & exit 0' 2>&1); rc=$?; d=$(( $(up)-t ))
check 'early exit + background bounded' '[ $d -le 4 ]'
check 'early exit + background reported' 'has "$out" "FIELD_COMMAND_BACKGROUND_STOPPED"'
check 'early exit keeps main exit code' '[ $rc -eq 0 ]'

# Review v6 (1): background child changed cwd, main exits.
t=$(up); out=$(sh "$runner" 2 /bin/sh -c '(cd /; sleep 6; echo CWD1) & exit 0' 2>&1); d=$(( $(up)-t ))
check 'cwd-changed background bounded' '[ $d -le 4 ]'
check 'cwd-changed background stopped' 'has "$out" "FIELD_COMMAND_BACKGROUND_STOPPED" && ! has "$out" CWD1'

# Review v6 (2): main changed cwd and waits on a background child.
t=$(up); out=$(sh "$runner" 2 /bin/sh -c 'cd /; (sleep 6; echo CWD2) & wait' 2>&1); d=$(( $(up)-t ))
check 'cwd-changed main + child bounded' '[ $d -le 4 ]'
check 'cwd-changed main + child stopped' 'has "$out" "stage=main" && ! has "$out" CWD2'

# Re-parented grandchild (its parent exits at once).
t=$(up); out=$(sh "$runner" 2 /bin/sh -c '(sh -c "sleep 8; echo DEEP" &) ; exit 0' 2>&1); d=$(( $(up)-t ))
check 're-parented descendant bounded' '[ $d -le 4 ]'
check 're-parented descendant stopped' '! has "$out" DEEP'

# Nested bounded call (prepare.sh pattern): outer limit wins.
t=$(up); out=$(sh "$runner" 2 /bin/sh -c "sh '$runner' 10 /bin/sh -c 'sleep 8; echo INNER_LATE'" 2>&1); d=$(( $(up)-t ))
check 'nested call bounded by outer limit' '[ $d -le 4 ]'
check 'nested inner group stopped' '! has "$out" INNER_LATE && has "$out" "FIELD_COMMAND_NESTED_GROUP_STOPPED"'
# Nested call that finishes normally is not reported as stopped.
out=$(sh "$runner" 10 /bin/sh -c "sh '$runner' 5 /bin/echo inner-ok" 2>&1)
check 'nested normal completion' '[ "$out" = inner-ok ]'

# Contract preserved: caller cwd, relative files, environment.
mark=exec-selftest-marker.$$
here=$(pwd); : >"$mark" 2>/dev/null || { cd /tmp; here=/tmp; : >"$mark"; }
out=$(sh "$runner" 5 /bin/sh -c 'pwd' 2>&1)
check 'caller working directory kept' '[ "$out" = "$here" ]'
sh "$runner" 5 test -f "$mark"; rc=$?
check 'relative file visible' '[ $rc -eq 0 ]'
rm -f "$mark"
out=$(HG633_SELFTEST_VALUE=kept sh "$runner" 5 /bin/sh -c 'echo "$HG633_SELFTEST_VALUE"' 2>&1)
check 'environment kept' '[ "$out" = kept ]'

# Normal results.
t=$(up); out=$(sh "$runner" 5 /bin/sh -c 'echo fast; echo err >&2; exit 3' 2>&1); rc=$?; d=$(( $(up)-t ))
check 'output and stderr delivered' '[ "$out" = "fast
err" ]'
check 'exit code kept' '[ $rc -eq 3 ]'
check 'fast command not delayed' '[ $d -le 1 ]'
out=$(sh "$runner" 5 /bin/sh -c 'i=0; while [ $i -lt 3000 ]; do echo line-$i; i=$((i+1)); done' 2>&1 | tail -n 1)
check 'large output complete' '[ "$out" = line-2999 ]'
out=$(sh "$runner" 5 /nonexistent/command 2>&1); rc=$?
check 'missing command reported' '( [ $rc -eq 127 ] || [ $rc -eq 2 ] ) && has "$out" "not found"'

# A real daemon (own session) is neither waited for nor killed.
# Keep the PID returned by our own launch; never search global sleep processes.
if command -v setsid >/dev/null 2>&1; then
 t=$(up); out=$(sh "$runner" 5 /bin/sh -c 'setsid sleep 30 >/dev/null 2>&1 </dev/null & daemon=$!; sleep 1; echo "started $daemon"' 2>&1); d=$(( $(up)-t ))
 dpid=$(printf '%s\n' "$out" | sed -n 's/^started \([1-9][0-9]*\)$/\1/p')
 check 'own-session daemon not waited for' '[ $d -le 3 ] && ! has "$out" STOPPED'
 check 'own-session daemon PID returned' 'case "$dpid" in ""|*[!0-9]*) false;; *) true;; esac'
 check 'own-session daemon kept running' 'alive "$dpid"'
 # This is the owned PID above, not the first process matching a generic name.
 if alive "$dpid"; then
  case "$(tr '\000' ' ' 2>/dev/null <"/proc/$dpid/cmdline")" in 'sleep 30 ') kill "$dpid";; esac
 fi
fi

check 'unrelated process never signalled' 'alive "$bystander"'
kill "$bystander" 2>/dev/null
check 'invalid limit refused' '! sh "$runner" 3 /bin/true 2>/dev/null'
check 'no temporary files left' '[ -z "$(ls /tmp/hg633-dsl-exec 2>/dev/null | grep -v "^bounded$")" ]'
if [ $fail -eq 0 ]; then echo "EXEC_SELFTEST_OK: $n checks; main/background/cwd-change/re-parent/nested timeouts, cwd+relative+env kept, daemon kept, PID ownership"; else exit 1; fi
