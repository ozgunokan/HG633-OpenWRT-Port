#!/bin/sh
set -eu
base=$1
service=/usr/sbin/hg633-leds
model=/usr/lib/lua/luci/model/hg633ledpolicy.lua
lua - "$base/led-service/hg633-leds" "$base/led-service/hg633ledpolicy.lua" <<'LUA'
assert(loadfile(arg[1])); assert(loadfile(arg[2]))
LUA
# start.sh verify has checked every bundled source before reaching this file.
if lua - "$base" <<'LUA'
local b=arg[1]
local function read(p)local f=io.open(p,'rb');if not f then return nil end;local s=f:read('*a');f:close();return s end
os.exit(read(b..'/led-service/hg633-leds')==read('/usr/sbin/hg633-leds') and read(b..'/led-service/hg633ledpolicy.lua')==read('/usr/lib/lua/luci/model/hg633ledpolicy.lua') and 0 or 1)
LUA
then
 /bin/sh /usr/sbin/hg633-leds-start
 printf '%s\n' LED_SERVICE_V4_ALREADY_CURRENT
 exit 0
fi
# Preserve exact old bytes locally for recovery, never copy them onto USB.
mkdir -p /tmp/hg633-leds
for pair in "hg633-leds:$service" "hg633ledpolicy.lua:$model"; do
 name=${pair%%:*}; dest=${pair#*:}
 if [ -f "$dest" ] && [ ! -f "/tmp/hg633-leds/$name.before-v4" ]; then cp "$dest" "/tmp/hg633-leds/$name.before-v4"; fi
 cp "$base/led-service/$name" "$dest.new"
 chmod 644 "$dest.new"
 mv "$dest.new" "$dest"
done
chmod 755 "$service"
# Only the exact standard LED watcher may be signalled. No broad killall.
lua - <<'LUA'
local fs=require 'nixio.fs';local nx=require 'nixio'
local pid=(fs.readfile('/tmp/hg633-leds/watch.pid') or ''):match('^%s*([1-9]%d*)%s*$')
if pid then
 local cmd=fs.readfile('/proc/'..pid..'/cmdline') or ''
 if cmd=='lua\0/usr/sbin/hg633-leds\0--watch\0' or cmd=='/usr/bin/lua\0/usr/sbin/hg633-leds\0--watch\0' then
  assert(nx.kill(tonumber(pid),15));nx.nanosleep(1,0)
  assert(not fs.access('/proc/'..pid..'/cmdline'),'LED watcher did not stop')
 end
end
LUA
/bin/sh /usr/sbin/hg633-leds-start
printf '%s\n' LED_SERVICE_V4_INSTALLED_NO_NETWORK_RESTART
