module("luci.model.hg633zapret",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local nx=require "nixio"
local lan=require "luci.model.hg633lan"
local q=lan.quote
configdir="/etc/hg633/zapret-config"
runtime="/tmp/hg633-zapret"
binary="/opt/zapret/nfq/nfqws"
queue=200
fields={"enabled","mode","tcp_ports","udp_ports","tcp_out","tcp_in","udp_out","udp_in","log","strategy","hosts","exclude","google"}
local outchain="HG633_ZP_OUT"
local inchain="HG633_ZP_IN"
local listnames={hosts="hosts-user.txt",exclude="hosts-exclude.txt",google="hosts-google.txt"}
local private={"0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16","224.0.0.0/4","240.0.0.0/4"}
function defaults()
 return {enabled="0",mode="hostlist",tcp_ports="80,443",udp_ports="443",tcp_out="9",tcp_in="3",udp_out="9",udp_in="0",log="0",strategy="",hosts="",exclude="",google=""}
end
local function normalize(s) return s:gsub("\r\n","\n"):gsub("\r","\n") end
local function domains(s)
 if type(s)~="string" or #s>32768 then return false end
 for line in normalize(s):gmatch("[^\n]+") do
  if not line:match("^%s*#") and not line:match("^%s*$") then
   if #line>253 or not line:match("^[%w][%w%.%-]*[%w]$") or not line:find("%.") or line:find("%.%.") then return false end
   for label in line:gmatch("[^%.]+") do if #label>63 or label:match("^%-") or label:match("%-$") then return false end end
  end
 end
 return true
end
local function ports(s)
 if type(s)~="string" or #s>89 then return false end
 if s=="" then return true end
 local count=0
 for n in s:gmatch("[^,]+") do
  local num=tonumber(n);if not n:match("^%d+$") or not num or tostring(num)~=n or num<1 or num>65535 then return false end
  count=count+1
 end
 return count<=15 and not s:find(",,") and not s:match("^,") and not s:match(",$")
end
function validate(c)
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing setting: "..k end end
 if (c.enabled~="0" and c.enabled~="1") or (c.log~="0" and c.log~="1") then return nil,"Invalid enable or logging setting." end
 if c.mode~="hostlist" and c.mode~="autohostlist" and c.mode~="learn" and c.mode~="none" then return nil,"Invalid host filter mode." end
 if not ports(c.tcp_ports) or not ports(c.udp_ports) or (c.tcp_ports=="" and c.udp_ports=="") then return nil,"Use up to 15 comma-separated ports per protocol." end
 for _,k in ipairs({"tcp_out","tcp_in","udp_out","udp_in"}) do
  local n=tonumber(c[k]);if not c[k]:match("^%d+$") or not n or tostring(n)~=c[k] or n>64 or n<0 then return nil,"Packet limits must be 0 to 64." end
 end
 for _,k in ipairs({"hosts","exclude","google"}) do if not domains(c[k]) then return nil,"Host lists accept one domain per line, comments and at most 32 KiB each; CIDR addresses are not host names." end end
 if #c.strategy<1 or #c.strategy>8192 or c.strategy:find("[^%w%s_%.%-%+%,%=:<>/]") then return nil,"Invalid strategy. Use whitespace-separated options without shell quoting." end
 for token in c.strategy:gmatch("%S+") do
  local valid=token=="<HOSTLIST>" or token=="<HOSTLIST_NOAUTO>" or token=="<GOOGLE>" or token=="--new" or token:match("^%-%-filter%-tcp=[%d,:%-]+$") or token:match("^%-%-filter%-udp=[%d,:%-]+$") or token:match("^%-%-dpi%-desync[%w%-]*[=]?.*$")
  if not valid then return nil,"Strategy option is not permitted: "..token end
  if token:match("^%-%-dpi%-desync%-fwmark") then return nil,"The managed packet mark cannot be overridden." end
  if token:find("/",1,true) then
   local value=token:match("=(.*)$")
   if not value or not value:match("^/opt/zapret/files/fake/[%w_.%-]+$") or value:find("..",1,true) then return nil,"Fake packet paths must name installed files in /opt/zapret/files/fake." end
  end
 end
 return true
end
function read()
 local c=defaults();local t=(require("luci.model.hg633lan").uci_all(configdir,"zapret") or {}).main or {}
 for _,k in ipairs(fields) do c[k]=listnames[k] and (fs.readfile(configdir.."/"..listnames[k]) or "") or t[k] or c[k] end
 return c
end
function encode(c)
 assert(validate(c));local lines={"config zapret 'main'"}
 for _,k in ipairs(fields) do if not listnames[k] then lines[#lines+1]="\toption "..k.." '"..c[k]:gsub("%s+"," ").."'" end end
 return table.concat(lines,"\n").."\n"
end
local function call(cmd) return sys.call(cmd.." >>"..q(runtime.."/engine.log").." 2>&1")==0 end
local sixbin='/usr/sbin/hg633-ipv6-ip6tables-multi'
local function six_ready()
 local version=fs.readfile('/usr/share/hg633-routing/ipv6-kernel-version')
 return fs.readfile('/usr/share/hg633-routing/zapret-ipv6-ready')==version and version and version==fs.readfile('/proc/version') and fs.access(sixbin) and fs.readfile('/proc/sys/net/ipv6/conf/all/disable_ipv6')=='0\n'
end
local function ipt(s,family) return call((family==6 and sixbin..' main' or 'iptables').." -t mangle "..s) end
local function index(dev) return tonumber((fs.readfile("/sys/class/net/"..dev.."/ifindex"))) end
local function stamp(pid)
 local stat=fs.readfile("/proc/"..pid.."/stat") or ""
 local rest=stat:match("^%d+ %b() (.*)$") or "";local n=0
 for v in rest:gmatch("%S+") do n=n+1;if n==20 then return v end end
end
function identity(pid,needle)
 if not pid or not tostring(pid):match("^%d+$") then return false end
 local cmd=(fs.readfile("/proc/"..pid.."/cmdline") or ""):gsub("%z"," ")
 return cmd:find(needle,1,true)~=nil
end
local function pidread() return (fs.readfile(runtime.."/nfqws.pid") or ""):match("^(%d+)%s*$") end
function queue_ready()
 local pid=pidread();if not identity(pid,binary) then return false end
 if (fs.readfile(runtime.."/nfqws.start") or "")~=stamp(pid) then return false end
 for line in (fs.readfile("/proc/net/netfilter/nfnetlink_queue") or ""):gmatch("[^\n]+") do
  local n,p=line:match("^%s*(%d+)%s+(%d+)");if tonumber(n)==queue and p==pid then return true end
 end
 return false
end
local function state(s,e) lan.atomic(runtime.."/status",s);lan.atomic(runtime.."/error",e or "");return s,e end
local function cleanup()
 local dev=fs.readfile(runtime.."/device")
 for _,family in ipairs({4,6}) do
 local function ipt(s)return (family==4 or fs.access(runtime.."/owned6")) and call((family==6 and sixbin.." main" or "iptables").." -t mangle "..s) end
 if dev and require("luci.model.hg633wanlink").valid(dev) then
  for _,p in ipairs({{"POSTROUTING","-o",outchain},{"PREROUTING","-i",inchain},{"FORWARD","-i",inchain},{"INPUT","-i",inchain}}) do
   for n=1,8 do if not ipt("-D "..p[1].." "..p[2].." "..dev.." -j "..p[3]) then break end end
  end
 end
 for _,chain in ipairs({outchain,inchain}) do
  if fs.access(runtime.."/owned") then ipt("-F "..chain);ipt("-X "..chain) end
 end
 end
 fs.unlink(runtime.."/owned6")
 local pid=pidread()
 if identity(pid,binary) and stamp(pid)==fs.readfile(runtime.."/nfqws.start") then
  sys.call("kill "..pid.." 2>/dev/null")
  for n=1,10 do if not identity(pid,binary) then break end;nx.nanosleep(0,100000000) end
  if identity(pid,binary) and stamp(pid)==fs.readfile(runtime.."/nfqws.start") then sys.call("kill -KILL "..pid.." 2>/dev/null") end
 end
 local old=fs.readfile(runtime.."/accounting-before")
 if old and (fs.readfile("/proc/sys/net/netfilter/nf_conntrack_acct") or ""):match("^1") then
  local f=io.open("/proc/sys/net/netfilter/nf_conntrack_acct","w");if f then f:write(old);f:close() end
 end
 for _,f in ipairs({"nfqws.pid","nfqws.start","device","index","signature","owned","accounting-before"}) do fs.unlink(runtime.."/"..f) end
end
local function locked(fn)
 fs.mkdir(runtime,755);fs.chmod(runtime,755)
 if not fs.mkdir(runtime.."/lock",700) then
  local owner=fs.readfile(runtime.."/lock/pid") or ""
  if owner:match("^%d+$") and not fs.access("/proc/"..owner) then fs.unlink(runtime.."/lock/pid");fs.rmdir(runtime.."/lock") end
  if not fs.mkdir(runtime.."/lock",700) then return nil,"Zapret is updating; retry shortly." end
 end
 lan.atomic(runtime.."/lock/pid",tostring(nx.getpid()))
 if not fs.mkdir("/tmp/hg633-firewall-kernel.lock",700) then fs.unlink(runtime.."/lock/pid");fs.rmdir(runtime.."/lock");return nil,"Firewall is updating; retry shortly." end
 lan.atomic("/tmp/hg633-firewall-kernel.lock/zapret.pid",tostring(nx.getpid()))
 local ok,a,b=pcall(fn)
 if not ok then pcall(cleanup) end
 fs.unlink("/tmp/hg633-firewall-kernel.lock/zapret.pid");fs.rmdir("/tmp/hg633-firewall-kernel.lock");fs.unlink(runtime.."/lock/pid");fs.rmdir(runtime.."/lock")
 if not ok then return state("ERROR",tostring(a)) end
 return a,b
end
local function listpaths(dir,c)
 local a={}
 for k,name in pairs(listnames) do lan.atomic(dir.."/"..name,normalize(c[k])) end
 return a
end
function arguments(c,dir)
 assert(validate(c));dir=dir or configdir
 local hp="--hostlist="..dir.."/hosts-user.txt --hostlist-exclude="..dir.."/hosts-exclude.txt"
 local pna=hp
 if c.mode=="none" then hp="";pna=""
 elseif c.mode=="learn" then
  hp="--hostlist-exclude="..dir.."/hosts-exclude.txt --hostlist-auto="..configdir.."/hosts-auto.txt"
  pna="--hostlist="..configdir.."/hosts-auto.txt --hostlist-exclude="..dir.."/hosts-exclude.txt"
 elseif c.mode=="autohostlist" then hp=hp.." --hostlist-auto="..configdir.."/hosts-auto.txt";pna=pna.." --hostlist="..configdir.."/hosts-auto.txt" end
 local strategy=c.strategy:gsub("<HOSTLIST_NOAUTO>",pna):gsub("<HOSTLIST>",hp)
 strategy=strategy:gsub("<GOOGLE>",c.mode=="learn" and pna or "--hostlist="..dir.."/hosts-google.txt")
 -- The managed Google list is the one additional allowed hostlist option.
 local args={"--qnum="..queue,"--user=nobody","--dpi-desync-fwmark=0x40000000","--debug="..(c.log=="1" and "1" or "0")}
 if c.mode=="learn" or c.mode=="autohostlist" then args[#args+1]="--hostlist-auto-debug="..runtime.."/autohostlist.log" end
 for token in strategy:gmatch("%S+") do args[#args+1]=token end
 return args
end
-- The firmware updater (r28-r32 packages, protected validator) writes
-- nfqws as 0644 because only usr/sbin, usr/libexec/hg633-* and *.sh may be
-- executable there; give the execute bit back before every use.
local function executable()
 if fs.access(binary) and not fs.access(binary,"x") then fs.chmod(binary,755) end
end
local function command(c,dir)
 local args=arguments(c,dir);for i,v in ipairs(args) do args[i]=q(v) end
 return q(binary).." "..table.concat(args," ")
end
function check(c)
 local ok,e=validate(c);if not ok then return nil,e end
 executable()
 fs.mkdir(runtime,755);fs.chmod(runtime,755);local dir=runtime.."/validate";fs.mkdir(dir,755);fs.chmod(dir,755);listpaths(dir,c)
 -- Dry-run validates auto mode against an empty temporary list too.
 local cmd=command(c,dir):gsub(configdir.."/hosts%-auto.txt",dir.."/hosts-auto.txt")
 lan.atomic(dir.."/hosts-auto.txt",fs.readfile(configdir.."/hosts-auto.txt") or "")
 assert(call("chmod 644 "..q(dir).."/hosts-*.txt"))
 if not call(cmd.." --dry-run") then return nil,"nfqws rejected this strategy; see runtime diagnostics." end
 return true
end
local function modules()
 if ("\n"..(fs.readfile("/proc/modules") or "")):find("\nhi_kcfe_lrn_napt ",1,true) then return nil,"Vendor acceleration is loaded; disable and drain it before Zapret." end
 for _,m in ipairs({"nfnetlink","nfnetlink_queue","xt_NFQUEUE","xt_connbytes","xt_mark","xt_multiport","hg633_zapret_mark"}) do
  if not fs.access("/sys/module/"..m) and not call("insmod /lib/modules/hg633-zapret/"..m..".ko") then return nil,"Cannot load "..m end
 end
 if not fs.access("/sys/module/iptable_mangle") and not call("insmod /lib/modules/iptable_mangle.ko") then return nil,"Cannot load mangle table." end
 return true
end
function rule_commands(c,dev,family)
 assert(validate(c));assert(require("luci.model.hg633wanlink").valid(dev))
 local commands={"-N "..outchain,"-N "..inchain}
 for _,subnet in ipairs(family==6 and {"::/128","::1/128","fc00::/7","fe80::/10","ff00::/8"} or private) do commands[#commands+1]="-A "..outchain.." -d "..subnet.." -j RETURN";commands[#commands+1]="-A "..inchain.." -s "..subnet.." -j RETURN" end
 for _,p in ipairs({{"tcp",c.tcp_ports,c.tcp_out,c.tcp_in},{"udp",c.udp_ports,c.udp_out,c.udp_in}}) do
  if p[2]~="" then
   local base=" -p "..p[1].." -m multiport "
   local function counter(dir,n) return tonumber(n)>0 and " -m connbytes --connbytes-dir="..dir.." --connbytes-mode=packets --connbytes 1:"..n or "" end
   local target=" -m mark ! --mark 0x40000000/0x40000000 -j NFQUEUE --queue-num "..queue
   commands[#commands+1]="-A "..outchain..base.."--dports "..p[2]..counter("original",p[3])..target
   if tonumber(p[4])>0 then commands[#commands+1]="-A "..inchain..base.."--sports "..p[2]..counter("reply",p[4])..target end
  end
 end
 -- Hook only a fully populated chain after the queue reader is ready.
 commands[#commands+1]="-I POSTROUTING 1 -o "..dev.." -j "..outchain
 -- Pair the pre-SNAT outgoing tuple with the post-DNAT reply tuple.
 -- PREROUTING sees the WAN destination and breaks nfqws auto-host tracking for LAN clients.
 commands[#commands+1]="-I FORWARD 1 -i "..dev.." -j "..inchain
 commands[#commands+1]="-I INPUT 1 -i "..dev.." -j "..inchain
 return commands
end
local function healthy(dev,family)
 local s=sys.exec((family==6 and sixbin.." main" or "iptables").." -t mangle -S 2>/dev/null")
 return (family~=6 or fs.access("/sys/module/hg633_zapret_mark6")) and fs.access("/sys/module/hg633_zapret_mark") and queue_ready() and s:find("-A POSTROUTING -o "..dev.." -j "..outchain,1,true) and s:find("-A FORWARD -i "..dev.." -j "..inchain,1,true) and s:find("-A INPUT -i "..dev.." -j "..inchain,1,true) and not s:find("-A PREROUTING -i "..dev.." -j "..inchain,1,true) and s:find("--queue-num "..queue,1,true)
end
local function apply(c)
 assert(validate(c))
 if c.enabled=="0" then cleanup();return state("DISABLED") end
 executable()
 local link=require "luci.model.hg633wanlink";local dev=link.logical()
 local wan=fs.readfile("/tmp/hg633-routing/wan.state") or ""
 if not (wan:match("^CONNECTED%s*$") or wan:match("^BOUND%s*$") or wan:match("^STATIC%s*$")) or not index(dev) then cleanup();return state("WAITING_FOR_WAN") end
 local six=six_ready() and true or false
 local sig="dual-stack-v3:"..tostring(six).."\0"..encode(c)..c.hosts.."\0"..c.exclude.."\0"..c.google.."\0"..dev..":"..index(dev)
 require("luci.model.hg633offload").incompatible("Zapret requires netfilter")
 local learner=("\n"..(fs.readfile("/proc/modules") or "")):find("\nhi_kcfe_lrn_napt ",1,true)
 if learner then cleanup();return state("BLOCKED","Vendor acceleration must be disabled and drained.") end
 if fs.readfile(runtime.."/signature")==sig and healthy(dev) and (not six or healthy(dev,6)) then return state("ACTIVE") end
 cleanup()
 local ok,e=modules();assert(ok,e)
 if six then
  assert(fs.access('/sys/module/hg633_zapret_mark6') or call('insmod /lib/modules/hg633-ipv6-zapret-mark6.ko'),'Cannot load IPv6 Zapret mark guard')
  assert(fs.access('/sys/module/ip6table_mangle') or call('insmod /lib/modules/hg633-ipv6-ip6table_mangle.ko'),'Cannot load IPv6 mangle table')
  -- connbytes needs IPv6 connection tracking; WAN6 loads it only while IPv6 is active.
  assert(fs.access('/sys/module/nf_conntrack_ipv6') or call('insmod /lib/modules/hg633-ipv6-nf_conntrack_ipv6.ko'),'Cannot load IPv6 connection tracking')
  assert(not ipt('-n -L '..outchain,6) and not ipt('-n -L '..inchain,6),'IPv6 Zapret chain name already in use')
 end
 -- Refuse adopting pre-existing chains or somebody else's queue.
 assert(not ipt("-n -L "..outchain) and not ipt("-n -L "..inchain),"Zapret chain name already in use")
 for line in (fs.readfile("/proc/net/netfilter/nfnetlink_queue") or ""):gmatch("[^\n]+") do assert(tonumber(line:match("^%s*(%d+)"))~=queue,"Queue 200 already has an owner") end
 assert(check(c))
 lan.atomic(runtime.."/device",dev);lan.atomic(runtime.."/owned","hg633-zapret-v1")
 local acct=fs.readfile("/proc/sys/net/netfilter/nf_conntrack_acct");assert(acct,"Connection accounting is missing")
 lan.atomic(runtime.."/accounting-before",acct);local f=assert(io.open("/proc/sys/net/netfilter/nf_conntrack_acct","w"));f:write("1");f:close()
 if not fs.access(configdir.."/hosts-auto.txt") then lan.atomic(configdir.."/hosts-auto.txt","") end
 assert(call("chmod 755 "..q(configdir).."; chmod 644 "..q(configdir).."/hosts-*.txt; chown nobody "..q(configdir.."/hosts-auto.txt")))
 -- Keep config private while allowing the dropped reader to reload host lists.
 assert(call("sh -c "..q(command(c).." </dev/null >>"..q(runtime.."/nfqws.log").." 2>&1 & echo $! >"..q(runtime.."/nfqws.pid"))))
 local pid=pidread();assert(pid,"No nfqws PID")
 for i=1,20 do if identity(pid,binary) then break end;nx.nanosleep(0,50000000) end
 assert(stamp(pid),"nfqws exited during launch");lan.atomic(runtime.."/nfqws.start",stamp(pid))
 for i=1,30 do if queue_ready() then break end;nx.nanosleep(0,100000000) end
 assert(queue_ready(),"nfqws did not bind queue 200; see diagnostics")
 for _,cmd in ipairs(rule_commands(c,dev)) do assert(ipt(cmd),"Zapret rule failed: "..cmd) end
 if six then
  lan.atomic(runtime..'/owned6','hg633-zapret-ipv6-v1')
  for _,cmd in ipairs(rule_commands(c,dev,6))do assert(ipt(cmd,6),'IPv6 Zapret rule failed: '..cmd)end
  assert(healthy(dev,6),'IPv6 Zapret rule readback failed')
 end
 assert(healthy(dev),"Zapret rule readback failed")
 lan.atomic(runtime.."/index",tostring(index(dev)));lan.atomic(runtime.."/signature",sig)
 return state("ACTIVE")
end
function refresh() return locked(function() return apply(read()) end) end
function emergency_stop(reason) return locked(function() cleanup();return state("STOPPED",reason or "Watcher stopped") end) end
function configure(c)
 local ok,e=validate(c);if not ok then return nil,e end
 return locked(function()
  assert(check(c))
  local previous=read();local saved={}
  for _,k in ipairs(fields) do saved[k]=previous[k] end
  fs.mkdir(configdir,755)
  local function commit(v) listpaths(configdir,v);lan.atomic(configdir.."/zapret",encode(v)) end
  local worked,s,why=pcall(function() commit(c);local s,e=apply(c);assert(s=="ACTIVE" or s=="DISABLED" or s=="WAITING_FOR_WAN",e);return s,e end)
  if not worked then
   cleanup();commit(saved);local restored,rs=pcall(apply,saved)
   return nil,tostring(s)..((restored and rs~="ERROR") and "; previous settings restored" or "; check service status")
  end
  return s,why
 end)
end
function snapshot()
 local c=read();local dev=require("luci.model.hg633wanlink").logical()
 local logs=(fs.readfile(runtime.."/nfqws.log") or "")
 local engine=(fs.readfile(runtime.."/engine.log") or "")
 local original=(fs.readfile("/opt/zapret/original-strategy.txt") or ""):gsub("%s+$","")
 local tested=(fs.readfile("/opt/zapret/hg633-strategy.txt") or ""):gsub("%s+$","")
 return {ipv6_active=fs.access(runtime..'/owned6') and healthy(dev,6) or false,settings=c,presets={original=original,discord=tested,fake_split_ttl3=(fs.readfile("/usr/share/hg633-routing/zapret-fake-split-ttl3.txt") or ""):gsub("%s+$","")},state=fs.readfile(runtime.."/status") or "DISABLED",error=fs.readfile(runtime.."/error") or "",device=dev,queue=queue,ready=fs.access("/sys/module/hg633_zapret_mark") and queue_ready() or false,mark_restored_packets=tonumber((fs.readfile("/sys/module/hg633_zapret_mark/parameters/restored_packets"))) or 0,
  learned_hosts=(fs.readfile(configdir.."/hosts-auto.txt") or ""):sub(1,32768),
  scope=(fs.access(runtime.."/owned6") and "Public IPv4 and IPv6 TCP/UDP on the managed WAN." or "Public IPv4 TCP/UDP on the managed WAN; IPv6 requires the qualified IPv6 engine and firmware.").." Private and link-local destinations are excluded.",
  rules=sys.exec("iptables -t mangle -L "..outchain.." -v -n 2>/dev/null; iptables -t mangle -L "..inchain.." -v -n 2>/dev/null")..(fs.access(runtime.."/owned6") and "\nIPv6:\n"..sys.exec(sixbin.." main -t mangle -L "..outchain.." -v -n 2>/dev/null; "..sixbin.." main -t mangle -L "..inchain.." -v -n 2>/dev/null") or ""),
  learning_diagnostics=(fs.readfile(runtime.."/autohostlist.log") or ""):sub(-6000),
  diagnostics=logs:sub(-10000).."\n"..engine:sub(-6000)}
end
