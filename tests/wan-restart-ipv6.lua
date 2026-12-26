-- An explicit restart must start the WAN even when only IPv6 is unchanged.
-- lua tests/wan-restart-ipv6.lua <overlay>/usr/lib/lua/luci/model/hg633wan.lua
-- Isolated: every file read is mocked and program() stops at its first step.
local source=assert(arg[1],'generated hg633wan.lua required')
local files={['/tmp/hg633-routing/wan.state']='FAILED\n',['/tmp/hg633-ipv6/config.json']='{}'}
local fs=setmetatable({access=function(p) return files[p]~=nil or p:match('/network$')~=nil or p:match('ipv6')~=nil end,readfile=function(p) return files[p] or (p:match('runid$') and 'abcd') or nil end},{__index=function() return function() return true end end})
local any=setmetatable({},{__index=function() return function() return '' end end})
package.loaded['nixio.fs']=fs;package.loaded['nixio']=any;package.loaded['luci.sys']=any
package.loaded['luci.model.hg633lan']=setmetatable({atomic=function() end},{__index=any})
package.loaded['luci.model.hg633wanlink']=any
package.loaded['luci.model.hg633offload']={before_change=function() error('WAN_RESTARTED',0) end}
dofile(source);local wan=package.loaded['luci.model.hg633wan']
local env=getfenv(wan.program)
local c=wan.defaults();c.ipv6='1';c.uplink='dsl';c.protocol='pppoe';c.username='fixture';c.password='fixture'
env.read=function() local r={};for k,v in pairs(c) do r[k]=v end;return r end
env.ipv6_supported=function() return true end;env.validate=function() return true end;env.write=function() end
local function run(o) local ok,why=pcall(wan.program,env.read(),o);return ok and 'shortcut' or tostring(why) end
assert(run(nil)=='shortcut','saving unchanged settings keeps the session: '..run(nil))
assert(run({retrain=false})=='shortcut',run({retrain=false}))
assert(run({restart=true})=='WAN_RESTARTED',run({restart=true}))
assert(run({retrain=true})=='WAN_RESTARTED',run({retrain=true}))
print('WAN_RESTART_IPV6_CHECKS_PASSED=4')
