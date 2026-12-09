module("luci.model.hg633firewall",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local lan=require "luci.model.hg633lan"
local link=require "luci.model.hg633wanlink"
configdir="/etc/hg633/firewall-config"
workdir="/tmp/hg633-firewall-apply"
active="/tmp/hg633-firewall-active"
local kernellock="/tmp/hg633-firewall-kernel.lock"
local pfields={"enabled","name","proto","external","ip","internal","source"}
local rfields={"family","enabled","name","direction","proto","source","destination","port","action"}
function defaults() return {wan_ping="1",wan_ping6="0",redirects={},rules={}} end
function state(value) if value then lan.atomic(workdir.."/state",value) end;return fs.readfile(workdir.."/state") or "IDLE" end
function read(dir)
 local all=lan.uci_all(dir or configdir,"firewall");local c=defaults()
 local set=all and type(all.settings)=="table" and all.settings[".type"]=="settings" and all.settings or {}
 c.wan_ping=set.wan_ping or "1"
 c.wan_ping6=set.wan_ping6 or "0"
 for _,s in ipairs(lan.uci_sections(all,"redirect")) do local r={};for _,k in ipairs(pfields) do r[k]=s[k] or "" end;c.redirects[#c.redirects+1]=r end
 for _,s in ipairs(lan.uci_sections(all,"rule")) do local r={};for _,k in ipairs(rfields) do r[k]=s[k] or (k=="family" and "ipv4" or "") end;c.rules[#c.rules+1]=r end
 return c
end
function runtime_lan(override)
 if override then return override end
 local text=sys.exec("ifconfig br-lan 2>/dev/null")
 return {ip=text:match("inet addr:([%d%.]+)") or lan.read().ip,netmask=text:match("Mask:([%d%.]+)") or lan.read().netmask}
end
local function wanip() return link.address() end
function cidr(s)
 if s=="" then return true end
 if type(s)~="string" or #s>18 then return false end
 local ip,prefix=s:match("^([%d%.]+)/(%d+)$")
 if not ip then ip=s;prefix="32" end
 local n=lan.ipnum(ip);local p=tonumber(prefix)
 return n and p and p>=0 and p<=32 and tostring(p)==prefix and n%2^(32-p)==0 or false
end
function cidr6(s)
 if s=='' then return true end
 if type(s)~='string' or #s>48 then return false end
 local address,bits=s:match('^([^/]+)/(%d+)$')
 if not address then address=s;bits='128' end
 local n=tonumber(bits);if not n or n<0 or n>128 or tostring(n)~=bits then return false end
 local ok,plan=pcall(require,'luci.model.hg633ipv6plan');if not ok then return false end
 local a=plan.address(address);if not a then return false end
 for i=1,8 do local keep=math.max(0,math.min(16,n-(i-1)*16));if a[i]%2^(16-keep)~=0 then return false end end
 return true
end
local function singleport(s)
 local n=tonumber(s);return n and n>=1 and n<=65535 and tostring(n)==s
end
local function ports(s)
 if s=="" then return true end
 if singleport(s) then return true end
 local a,b=s:match("^(%d+)%-(%d+)$")
 return a and singleport(a) and singleport(b) and tonumber(a)<=tonumber(b) or false
end
local function label(s) return type(s)=="string" and #s>=1 and #s<=48 and not s:find("[%z\1-\31\127]") end
local function strings(row,fields) for _,k in ipairs(fields) do if type(row[k])~="string" then return false end end;return true end
function ipv6_supported()
 local v=fs.readfile('/usr/share/hg633-routing/ipv6-kernel-version')
 return v and v==fs.readfile('/proc/version') or false
end
function validate(c,lc)
 if type(c)=="table" and c.wan_ping6==nil then c.wan_ping6="0" end
 if type(c)~="table" or (c.wan_ping6~="0" and c.wan_ping6~="1") or (c.wan_ping~="0" and c.wan_ping~="1") or type(c.redirects)~="table" or type(c.rules)~="table" or #c.redirects>32 or #c.rules>64 then return nil,"Maximum 32 port forwards and 64 traffic rules." end
 if c.wan_ping6=='1' and not ipv6_supported() then return nil,'IPv6 firewall requires the matching IPv6 firmware.' end
 lc=runtime_lan(lc);local base,last=lan.subnet(lc);local own=lan.ipnum(lc.ip)
 if not base then return nil,"LAN subnet is unavailable." end
 local used={}
 for _,r in ipairs(c.redirects) do
  if not strings(r,pfields) or not label(r.name) or (r.enabled~="0" and r.enabled~="1") or (r.proto~="tcp" and r.proto~="udp" and r.proto~="tcpudp") or not singleport(r.external) or not singleport(r.internal) or not cidr(r.source) then return nil,"Port forward: check name, protocol, single ports and optional source IPv4/CIDR." end
  local ip=lan.ipnum(r.ip)
  if not ip or ip<16777216 or ip>=3758096384 or math.floor(ip/16777216)==127 then return nil,"Invalid internal IPv4 address." end
  if r.enabled=="1" then
   if ip<=base or ip>=last or ip==own then return nil,"Enabled forwards must target a LAN client, not the router. Disable forwards before changing the LAN subnet." end
   for _,p in ipairs(r.proto=="tcpudp" and {"tcp","udp"} or {r.proto}) do
    local key=p..":"..r.external;if used[key] then return nil,"Two enabled forwards use the same external protocol/port." end;used[key]=true
   end
  end
 end
 for _,r in ipairs(c.rules) do
  if r.family==nil or r.family=="" then r.family="ipv4" end
  if r.family=='ipv6' and not ipv6_supported() then return nil,'IPv6 rules require the matching IPv6 firmware.' end
  local address=r.family=="ipv6" and cidr6 or cidr
  if (r.family~="ipv4" and r.family~="ipv6") or not strings(r,rfields) or not label(r.name) or (r.enabled~="0" and r.enabled~="1") or (r.direction~="wan_router" and r.direction~="lan_wan" and r.direction~="wan_lan") or (r.proto~="tcp" and r.proto~="udp" and r.proto~="tcpudp" and r.proto~="icmp" and r.proto~="all") or (r.action~="ACCEPT" and r.action~="DROP") or not address(r.source) or not address(r.destination) or not ports(r.port) then return nil,"Traffic rule: invalid name, direction, protocol, selected IP family/CIDR, port range or action." end
  if (r.proto=="icmp" or r.proto=="all") and r.port~="" then return nil,"ICMP and all-protocol rules cannot have a port." end
  if r.direction=="wan_router" and r.destination~="" then return nil,"WAN to router rules already target the router; leave destination address empty." end
 end
 return true
end
function write(path,c,lc)
 assert(validate(c,lc));local out={"config settings 'settings'","\toption wan_ping "..lan.quote(c.wan_ping),"\toption wan_ping6 "..lan.quote(c.wan_ping6)}
 for _,spec in ipairs({{c.redirects,"redirect",pfields},{c.rules,"rule",rfields}}) do
  for i,r in ipairs(spec[1]) do
   out[#out+1]="config "..spec[2].." '"..spec[2]..i.."'"
   for _,k in ipairs(spec[3]) do out[#out+1]="\toption "..k.." "..lan.quote(r[k]) end
  end
 end
 lan.atomic(path,table.concat(out,"\n").."\n")
end
local function protocols(p) return p=="tcpudp" and {"tcp","udp"} or {p} end
local function options(r)
 local o=""
 if r.source~="" then o=o.." -s "..r.source end
 if r.destination and r.destination~="" then o=o.." -d "..r.destination end
 if r.port and r.port~="" then o=o.." --dport "..r.port:gsub("-",":") end
 return o
end
function compile(c,bank,lc,wi,dev)
 dev=dev or link.logical();assert(link.valid(dev))
 assert(validate(c,lc));assert(bank=="A" or bank=="B");assert(wi=="" or lan.ipnum(wi))
 local base,_,prefix=lan.subnet(lc);local network=lan.ipstr(base).."/"..prefix
 local names={input="HG633_FW_"..bank.."_IN",forward="HG633_FW_"..bank.."_FWD",dnat="HG633_FW_"..bank.."_DNAT"}
 local lines={};local function add(table,chain,rule) lines[#lines+1]={table=table,chain=chain,rule=rule:gsub("eth0%.2",dev)} end
 if dev=="br-dsl"then add("filter",names.input,"-j DROP");add("filter",names.forward,"-j DROP");return names,lines,network end
 add("filter",names.input,"-p udp --sport 67 --dport 68 -j ACCEPT")
 add("filter",names.input,"-s "..network.." -j DROP")
 add("filter",names.input,"-m state --state INVALID -j DROP")
 add("filter",names.input,"-m state --state ESTABLISHED,RELATED -j ACCEPT")
 add("filter",names.forward,"-m state --state INVALID -j DROP")
 add("filter",names.forward,"-i eth0.2 -s "..network.." -j DROP")
 add("filter",names.forward,"-m state --state ESTABLISHED,RELATED -j ACCEPT")
 for _,r in ipairs(c.rules) do if r.enabled=="1" and r.family~="ipv6" then
  local chain=r.direction=="wan_router" and names.input or names.forward
  local direction=r.direction=="lan_wan" and "-i br-lan -o eth0.2" or r.direction=="wan_lan" and "-i eth0.2 -o br-lan" or ""
  for _,p in ipairs(protocols(r.proto)) do
   local proto=p=="all" and "" or " -p "..p
   -- The outer subnet guard is applied in a child chain where a rule adds an
   -- additional source/destination CIDR, avoiding duplicate -s/-d arguments.
   add("filter",chain,direction..proto..options(r).." -j "..r.action)
  end
 end end
 if c.wan_ping=="1" then add("filter",names.input,"-p icmp --icmp-type echo-request -j ACCEPT") end
 add("filter",names.input,"-j DROP")
 -- Every allow path remains scoped to the current LAN subnet. An enabled
 -- redirect additionally requires an actual DNAT conntrack entry with the
 -- original WAN destination and public port, not just a matching LAN port.
 for _,r in ipairs(c.redirects) do if r.enabled=="1" and wi~="" then
  for _,p in ipairs(protocols(r.proto)) do
   local source=r.source~="" and " -s "..r.source or ""
   add("nat",names.dnat,"-d "..wi.." -p "..p.." --dport "..r.external..source.." -j DNAT --to-destination "..r.ip..":"..r.internal)
   add("filter",names.forward,"-i eth0.2 -o br-lan -p "..p.." -d "..r.ip.." --dport "..r.internal..source.." -m conntrack --ctstate DNAT --ctorigdst "..wi.." --ctorigdstport "..r.external.." -j ACCEPT")
  end
 end end
 add("filter",names.forward,"-i br-lan -o eth0.2 -s "..network.." -m state --state NEW -j ACCEPT")
 add("filter",names.forward,"-j DROP")
 for _,d in ipairs(link.devices()) do if d~=dev then
  table.insert(lines,1,{table="filter",chain=names.input,rule="-i "..d.." -j DROP"})
  table.insert(lines,1,{table="filter",chain=names.forward,rule="-i "..d.." -j DROP"})
 end end
 return names,lines,network
end
function compile_ipv6(c)
 local out={input={},outbound={},inbound={}}
 for _,r in ipairs(c.rules or {})do if r.enabled=='1' and r.family=='ipv6' then
  assert(cidr6(r.source) and cidr6(r.destination) and ports(r.port),'Invalid saved IPv6 rule')
  assert(({wan_router=true,lan_wan=true,wan_lan=true})[r.direction] and ({ACCEPT=true,DROP=true})[r.action])
  assert(({tcp=true,udp=true,tcpudp=true,icmp=true,all=true})[r.proto])
  assert((r.proto~='icmp' and r.proto~='all') or r.port=='')
  local list=r.direction=='wan_router' and out.input or r.direction=='lan_wan' and out.outbound or out.inbound
  for _,proto in ipairs(protocols(r.proto))do
   local p=proto=='icmp' and 'ipv6-icmp' or proto
   list[#list+1]=(p=='all' and '' or ' -p '..p)..options(r)..' -j '..r.action
  end
 end end
 if c.wan_ping6=='1' then out.input[#out.input+1]=' -p ipv6-icmp --icmpv6-type 128 -j ACCEPT' end
 return out
end
local function run(cmd) assert(sys.call(cmd.." >>/tmp/hg633-firewall-active/engine.log 2>&1")==0,"Firewall command failed: "..cmd) end
local function remove(table,chain,rule)
 for i=1,64 do if sys.call("iptables -t "..table.." -D "..chain.." "..rule.." >/dev/null 2>&1")~=0 then break end end
end
local function devices(old)
 local out=link.devices();local seen={};for _,d in ipairs(out) do seen[d]=true end
 if old then for d in (fs.readfile(active.."/devices") or ""):gmatch("[^\n]+") do if link.valid(d) and not seen[d] then out[#out+1]=d;seen[d]=true end end end
 return out
end
local function guards()
 local out={{"FORWARD","br-lan"},{"INPUT","br-guest+"},{"FORWARD","br-guest+"}};for _,d in ipairs(devices(true)) do out[#out+1]={"INPUT",d};out[#out+1]={"FORWARD",d} end;return out
end
local function guard()
 if sys.call("iptables -L HG633_FW_GUARD -n >/dev/null 2>&1")~=0 then run("iptables -N HG633_FW_GUARD");run("iptables -A HG633_FW_GUARD -j DROP") end
 for _,spec in ipairs(guards()) do
  run("iptables -I "..spec[1].." 1 -i "..spec[2].." -j HG633_FW_GUARD")
 end
end
local function unguard()
 for _,spec in ipairs(guards()) do remove("filter",spec[1],"-i "..spec[2].." -j HG633_FW_GUARD") end
end
local function detach(bank)
 local prefix="HG633_FW_"..bank
 remove("filter","FORWARD","-i br-lan -j "..prefix.."_FWD")
 for _,dev in ipairs(devices(true)) do remove("filter","INPUT","-i "..dev.." -j "..prefix.."_IN");remove("filter","FORWARD","-i "..dev.." -j "..prefix.."_FWD");remove("nat","PREROUTING","-i "..dev.." -j "..prefix.."_DNAT") end
end
-- Guest Wi-Fi (br-guest0/br-guest1, two /25 halves of 192.168.60.0/24):
-- DHCP/DNS to the router and new
-- connections to the WAN only. Installed on every run, whether or not the
-- guest network is enabled; without guest bridges the rules match nothing.
-- Traffic between the two bridges is routed and dropped here (no -o WAN).
local guestnet,guestips="192.168.60.0/24",{"192.168.60.1","192.168.60.129"}
local guesthooks={{"INPUT","-i br-guest+ -j HG633_GUEST_IN"},{"FORWARD","-i br-guest+ -j HG633_GUEST_FWD"},{"FORWARD","-o br-guest+ -j HG633_GUEST_FWD"}}
local function guest(dev)
 for _,h in ipairs(guesthooks) do remove("filter",h[1],h[2]) end
 for _,chain in ipairs({"HG633_GUEST_IN","HG633_GUEST_FWD"}) do
  if sys.call("iptables -L "..chain.." -n >/dev/null 2>&1")==0 then run("iptables -F "..chain) else run("iptables -N "..chain) end
 end
 run("iptables -A HG633_GUEST_IN -p udp --sport 68 --dport 67 -j ACCEPT")
 for _,ip in ipairs(guestips) do
  for _,p in ipairs({"udp","tcp"}) do run("iptables -A HG633_GUEST_IN -d "..ip.." -p "..p.." --dport 53 -j ACCEPT") end
  run("iptables -A HG633_GUEST_IN -d "..ip.." -p icmp --icmp-type echo-request -j ACCEPT")
 end
 run("iptables -A HG633_GUEST_IN -j DROP")
 run("iptables -A HG633_GUEST_FWD -m state --state INVALID -j DROP")
 if dev~="br-dsl" then
  run("iptables -A HG633_GUEST_FWD -i br-guest+ -o "..dev.." -s "..guestnet.." -j ACCEPT")
  run("iptables -A HG633_GUEST_FWD -i "..dev.." -o br-guest+ -d "..guestnet.." -m state --state ESTABLISHED,RELATED -j ACCEPT")
 end
 run("iptables -A HG633_GUEST_FWD -j DROP")
 for _,h in ipairs(guesthooks) do run("iptables -I "..h[1].." 1 "..h[2]) end
end
local function engine(c)
 local lc=runtime_lan();assert(validate(c,lc))
 local dev=link.logical();local wi=wanip();local previous=fs.readfile(active.."/bank");local bank=previous=="A" and "B" or "A"
 local names,lines,network=compile(c,bank,lc,wi,dev)
 guard()
 -- Remove only the dedicated HG633 hooks. Built-in policies, unrelated
 -- chains/rules and the established outbound masquerade chain stay intact.
 detach("A");detach("B")
 remove("filter","FORWARD","-i br-lan -j HG633_FWD");for _,d in ipairs(devices(true)) do remove("filter","FORWARD","-i "..d.." -j HG633_FWD") end
 for _,spec in ipairs({{"filter",names.input},{"filter",names.forward},{"nat",names.dnat}}) do
  if sys.call("iptables -t "..spec[1].." -L "..spec[2].." -n >/dev/null 2>&1")==0 then run("iptables -t "..spec[1].." -F "..spec[2]) else run("iptables -t "..spec[1].." -N "..spec[2]) end
 end
 for _,line in ipairs(lines) do run("iptables -t "..line.table.." -A "..line.chain.." "..line.rule) end
 -- Disallow routed WAN->non-LAN traffic and spoofed LAN egress before rules.
 run("iptables -I "..names.forward.." 1 -i "..dev.." ! -o br-lan -j DROP")
 run("iptables -I "..names.forward.." 1 -i br-lan ! -o "..dev.." -j DROP")
 run("iptables -I "..names.forward.." 1 -i "..dev.." ! -d "..network.." -j DROP")
 run("iptables -I "..names.forward.." 1 -i br-lan ! -s "..network.." -j DROP")
 run("iptables -I "..names.forward.." 1 -i br-lan -o br-lan -j ACCEPT")
 run("iptables -I FORWARD "..(#devices(true)+2).." -i br-lan -j "..names.forward)
 for _,d in ipairs(devices(false)) do
  run("iptables -I INPUT "..(#devices(true)+1).." -i "..d.." -j "..names.input)
  run("iptables -I FORWARD "..(#devices(true)+2).." -i "..d.." -j "..names.forward)
 end
 run("iptables -t nat -I PREROUTING 1 -i "..dev.." -j "..names.dnat)
 run("iptables -t nat -F HG633_NAT")
 if dev~="br-dsl"then run("iptables -t nat -A HG633_NAT -s "..network.." -o "..dev.." -j MASQUERADE");run("iptables -t nat -A HG633_NAT -s "..guestnet.." -o "..dev.." -j MASQUERADE")end
 guest(dev)
 -- Clamp SYN/SYN-ACK to the routed path MTU before releasing LAN/WAN traffic.
 -- This prevents 1500-byte TCP replies being fragmented on PPPoE (MTU 1492).
 run("/usr/sbin/hg633-mss-apply "..dev.." "..network)
 -- New hooks must stay behind the transaction guard until all tables are ready.
 unguard()
 write(active.."/firewall",c,lc);lan.atomic(active.."/bank",bank);lan.atomic(active.."/wanip",wi);lan.atomic(active.."/lan",network);lan.atomic(active.."/dev",dev);lan.atomic(active.."/devices",table.concat(devices(false),"\n"))
end
function program(c)
 fs.mkdir(active,700)
 local deadline=(tonumber((fs.readfile('/proc/uptime')or''):match('^[%d.]+'))or 0)+5
 while not fs.mkdir(kernellock,700)do
  assert((tonumber((fs.readfile('/proc/uptime')or''):match('^[%d.]+'))or 0)<deadline,'Firewall is updating; retry shortly.')
  require'nixio'.nanosleep(0,100000000)
 end
 local ok,err=pcall(function() require("luci.model.hg633offload").before_change("Firewall policy changed");return engine(c) end)
 fs.rmdir(kernellock)
 if not ok then error(err) end
 -- WAN boot applies IPv4 policy before PPP/IPv6 worker creation.
 -- Acknowledge synchronously only when a live worker can consume the update.
 if fs.access('/tmp/hg633-ipv6/worker.lock') then
  local revision=sys.uniqueid(16);lan.atomic(active..'/ipv6-revision',revision)
  local deadline=(tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+')) or 0)+12
  local applied=false
  repeat
   local raw=fs.readfile('/tmp/hg633-ipv6/status.json') or '{}'
   local good,v=pcall(require('luci.model.hg633jsonlib').decode,raw)
   if good and v.firewall_revision==revision then applied=true;break end
   require'nixio'.nanosleep(0,100000000)
  until (tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+')) or 0)>=deadline
  assert(applied,'IPv6 firewall did not acknowledge the new policy; transaction must roll back')
 end
end
function refresh()
 fs.mkdir(active,700)
 if not fs.access(active.."/bank") then return end
 local lc=runtime_lan();local base,_,prefix=lan.subnet(lc);assert(base)
 if fs.readfile(active.."/dev")==link.logical() and fs.readfile(active.."/wanip")==wanip() and fs.readfile(active.."/lan")==lan.ipstr(base).."/"..prefix then return end
 program(read(active))
end
function queue_refresh()
 if fs.access("/usr/sbin/hg633-firewall-apply") then sys.call("lua /usr/sbin/hg633-firewall-apply --refresh >/tmp/hg633-firewall-refresh.log 2>&1 </dev/null &") end
end
