-- Exercise the OS adapter with an in-memory filesystem/process table only.
-- No actual sysctl, route, daemon or firewall operation can reach the device.
local dir=assert(arg[1],"candidate sources required")
local json=require "luci.model.hg633upgradejson"
local real_dofile,real_open=dofile,io.open
local files,dirs,commands,env,links={},{},{},{},{}
local base="/usr/sbin/hg633-ipv6-"
local tmp="/tmp/hg633-ipv6"
local tick,count=100,0
local function check(ok,label) count=count+1;assert(ok,label) end
local function record(s) commands[#commands+1]=s end
files["/usr/share/hg633-routing/ipv6-kernel-version"]="fixture kernel\n";files["/proc/version"]="fixture kernel\n"
files["/proc/modules"]="nf_conntrack_ipv6 1 0\nxt_conntrack 1 0\nxt_hl 1 0\n"
files["/proc/net/if_inet6"]="fe800000000000000000000000000001 01 40 20 00 br-lan\nfe800000000000000000000000000002 02 40 20 00 eth0.2\n"
for _,dev in ipairs({"all","default","lo","br-lan","eth0.2"}) do
 dirs["/proc/sys/net/ipv6/conf/"..dev]=true
 for key,v in pairs({disable_ipv6=1,forwarding=0,accept_ra=1,autoconf=1}) do files["/proc/sys/net/ipv6/conf/"..dev.."/"..key]=tostring(v) end
end
local function opener(path)
 local conf="/proc/sys/net/ipv6/conf/"
 assert(path:sub(1,#tmp)==tmp or path:sub(1,#conf)==conf,"unexpected write: "..path)
 files[path]=""
 return {writeall=function(_,v)files[path]=files[path]..v;record("write "..path.." "..v);return true end,
 write=function(_,v)files[path]=files[path]..v;record("write "..path.." "..v);return true end,close=function()end}
end
local mockfs={readfile=function(p) if p=="/proc/uptime" then return tick.." 0\n" end return files[p] end,
 access=function(p)return files[p]~=nil or dirs[p] or links[p] or false end,
 readlink=function(p)return links[p]end,symlink=function(a,b)links[b]=a;return true end,
 mkdir=function(p)if dirs[p] then return false end;dirs[p]=true;return true end,
 rename=function(a,b)files[b]=assert(files[a]);files[a]=nil;return true end,
 unlink=function(p)files[p]=nil;return true end,rmdir=function(p)dirs[p]=nil;return true end,
 stat=function(p)return files[p] and {size=#files[p]} or nil end,
 dir=function(p)assert(p=="/proc/sys/net/ipv6/conf");local list={"all","default","lo","br-lan","eth0.2"};local i=0;return function()i=i+1;return list[i] end end}
local mocknixio={getpid=function()return 77 end,open=opener,
 nanosleep=function(seconds)
  tick=tick+seconds
  if seconds==1 then files[tmp.."/stop"]="1" end
 end}
local mocksys={uniqueid=function()return "abcdef1234567890" end,
 call=function(command)
  record(command)
  if command:find(" save ",1,true) then files[tmp.."/filter.before"]="fixture original filter" end
  if command:find("-odhcp6c -N",1,true) then files[tmp.."/odhcp6c.pid"]="1234";files["/proc/1234/cmdline"]=base.."odhcp6c\0" end
  if command:find("-radvd -n",1,true) then files[tmp.."/radvd.pid"]="1235";files["/proc/1235/cmdline"]=base.."radvd\0" end
  local pid=command:match("^kill %-%w+ (%d+)$");if pid then files["/proc/"..pid.."/cmdline"]=nil end
  return 0
 end}
package.loaded["nixio.fs"]=mockfs;package.loaded["nixio"]=mocknixio;package.loaded["luci.sys"]=mocksys
package.loaded['luci.model.hg633wan6']={read=function()return {ipv6_address='try',ipv6_pd='auto',ipv6_dns_auto='1',ipv6_dns=''}end,validate=function()return true end,selected_dns=function(_,a)return a end}
package.loaded['luci.model.hg633firewall']={active='/tmp/hg633-firewall-active',configdir='/etc/hg633/firewall-config',read=function()return {}end,compile_ipv6=function()return {input={},outbound={},inbound={}}end}
package.loaded['luci.model.hg633doh']={enabled=function()return false end}
io.open=function(p,mode)assert(mode=="w");return opener(p)end
os.getenv=function(key)return env[key]end
dofile=function(p)
 local name=p:match("^/usr/lib/lua/luci/model/hg633ipv6(%w+)%.lua$")
 if name then return real_dofile(dir.."/"..name..".lua") end
 error("unexpected dofile: "..p)
end
local runtime=real_dofile(dir.."/runtime.lua")
files["/proc/version"]="wrong kernel\n"
check(not pcall(runtime.prepare,"eth0.2","12345678"),"kernel identity mismatch refuses all operations")
check(#commands==0,"wrong kernel produced no commands")
files["/proc/version"]="fixture kernel\n"
runtime.prepare("eth0.2","12345678")
local filter,enable
for i,s in ipairs(commands) do
 if s:find("restore --modprobe",1,true) and not filter then filter=i end
 if s=="write /proc/sys/net/ipv6/conf/default/disable_ipv6 0" then enable=i end
end
check(filter and enable and filter<enable,"filter installed before default IPv6/PPP creation enabled")
check(files["/proc/sys/net/ipv6/conf/br-lan/disable_ipv6"]=="0","existing LAN explicitly enabled")
runtime.attach("eth0.2","12345678")
local c=json.decode(files[tmp.."/config.json"])
env.HG633_IPV6_RUN="12345678";env.HG633_IPV6_SESSION=c.session
env.PREFIXES="2001:db8:100::/56,90,120,45,72";env.RA_ROUTES="::/0,fe80::1,60,512"
runtime.event("eth0.2","bound")
check(json.decode(files[tmp.."/snapshot.json"]).env.PREFIXES==env.PREFIXES,"hook atomically publishes full snapshot")
env.HG633_IPV6_SESSION="00000000"
check(not pcall(runtime.event,"eth0.2","bound"),"stale client hook ignored")
env.HG633_IPV6_SESSION=c.session
env.PREFIXES="bad\nvalue"
check(not pcall(runtime.event,"eth0.2","bound"),"non-ASCII/control hook input refused")
env.PREFIXES="2001:db8:100::/56,90,120,45,72"
runtime.monitor("eth0.2","12345678",c.session)
check(not dirs[tmp.."/worker.lock"],"worker releases ownership after cleanup")
check(json.decode(files[tmp.."/status.json"]).state=="STOPPED","monitor performs journaled stop")
check(not files["/proc/1234/cmdline"] and not files["/proc/1235/cmdline"],"only owned daemon processes stopped")
dirs[tmp..'/worker.lock']=true;files[tmp..'/worker.pid']='8888';files[tmp..'/odhcp6c.pid']='1234';files['/proc/1234/cmdline']=base..'odhcp6c\0';files[tmp..'/stop']=nil
local adopted_at=#commands
runtime.monitor('eth0.2','12345678',c.session,true)
local spawned=false;for i=adopted_at+1,#commands do if commands[i]:find('odhcp6c -N',1,true) then spawned=true end end
check(not spawned,'worker adoption preserves the existing DHCPv6 process instead of reconnecting')
check(not dirs[tmp..'/worker.lock'],'adopted worker still performs owned cleanup on stop')
runtime.stop()
check(files["/proc/sys/net/ipv6/conf/default/disable_ipv6"]=="1" and files["/proc/sys/net/ipv6/conf/eth0.2/disable_ipv6"]=="1","stop disables new and existing interfaces")
check(files["/proc/sys/net/ipv6/conf/all/forwarding"]=="0","previous IPv6 sysctls restored")
check(commands[#commands]:find("restore --modprobe=/bin/true <"..tmp.."/filter.before",1,true),"filter restored only after IPv6 disabled")
check(not files[tmp.."/config.json"],"generation removed after successful stop")
runtime.prepare("pppoe-wan","12345678")
runtime.sync_ppp("pppoe-wan","12345678")
check(json.decode(files[tmp.."/status.json"]).state=="WAITING_IPV6CP","PPP client waits for a negotiated link-local")
files["/sys/class/net/pppoe-wan/ifindex"]="9\n"
files["/proc/net/if_inet6"]=files["/proc/net/if_inet6"].."fe800000000000000000000000000003 09 40 20 80 pppoe-wan\n"
runtime.sync_ppp("pppoe-wan","12345678")
check(json.decode(files[tmp.."/config.json"]).ppp_index=="9","negotiated PPP instance captured before client launch")
local detached=0
runtime.detach=function()detached=detached+1;dirs[tmp.."/worker.lock"]=nil end
dirs[tmp.."/worker.lock"]=true;files["/sys/class/net/pppoe-wan/ifindex"]="10\n"
runtime.sync_ppp("pppoe-wan","12345678")
check(detached==1 and json.decode(files[tmp.."/config.json"]).ppp_index=="10","PPP recreation replaces the owned DHCPv6 session")
dirs[tmp.."/worker.lock"]=true;files["/sys/class/net/pppoe-wan/ifindex"]=nil
runtime.sync_ppp("pppoe-wan","12345678")
check(detached==2 and json.decode(files[tmp.."/status.json"]).state=="WAITING_IPV6CP","PPP loss stops the client and waits")
check(not pcall(runtime.sync_ppp,"pppoe-wan","00000000"),"stale PPP watcher cannot launch a client")
for _,s in ipairs(commands) do check(not s:match("^iptables ") and not s:match("^ifconfig ") and not s:match("^route "),"no IPv4 networking command") end
io.open=real_open
print("IPV6_RUNTIME_MOCK_TESTS_PASSED="..count)
