#!/usr/bin/lua
local runtime=dofile("/usr/lib/lua/luci/model/hg633ipv6.lua")
local action=arg[1]
if action=="--prepare" then runtime.prepare(arg[2],arg[3])
elseif action=="--attach" then runtime.attach(arg[2],arg[3])
elseif action=="--detach" then runtime.detach(arg[2],arg[3])
elseif action=="--adopt" then runtime.monitor(arg[2],arg[3],arg[4],true)
elseif action=="--adopt" then runtime.monitor(arg[2],arg[3],arg[4],true)
elseif action=="--monitor" then runtime.monitor(arg[2],arg[3],arg[4])
elseif action=="--event" then runtime.event(arg[2],arg[3])
elseif action=="--stop" then runtime.stop()
else error("Unknown candidate IPv6 operation") end
