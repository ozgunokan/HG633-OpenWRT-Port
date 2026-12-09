module("luci.model.hg633lan",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
configdir="/etc/hg633/lan-config"
workdir="/tmp/hg633-lan-apply"
local fields={"ip","netmask","dhcp","start","stop","lease","dns","hosts"}
function quote(s) return "'"..s:gsub("'","'\\''").."'" end
function atomic(path,data)
 local n=require("nixio").open(path..".new","w",600);assert(n);assert(n:writeall(data));n:close();assert(fs.rename(path..".new",path))
end
function state(s) if s then atomic(workdir.."/state",s) end;return fs.readfile(workdir.."/state") or "IDLE" end
-- The 2011 uci binding leaks C memory on every read through a cursor (about
-- 1 kB per u:get on a new cursor, ~20 bytes per get_all). Settings are read
-- with the pure-Lua parser below (same result as cursor():get_all, checked
-- against libuci on every settings file), and each file is parsed once and
-- handed out as copies until it changes (writes rename: new inode). The
-- binding is used only for a file the parser rejects.
local ucicache,ucicount={},0
local function ucicopy(v) if type(v)~="table" then return v end;local o={};for k,x in pairs(v) do o[k]=ucicopy(x) end;return o end
local function uciwords(line)
 local out,i,n={},1,#line
 while true do
  while i<=n and line:sub(i,i):match("%s") do i=i+1 end
  if i>n or line:sub(i,i)=="#" then break end
  local w={}
  while i<=n and not line:sub(i,i):match("%s") do
   local c=line:sub(i,i)
   if c=="'" then
    local j=line:find("'",i+1,true);if not j then return nil end
    w[#w+1]=line:sub(i+1,j-1);i=j+1
   elseif c=='"' then
    i=i+1;local done=false
    while i<=n do
     local d=line:sub(i,i)
     if d=="\\" and i<n then w[#w+1]=line:sub(i+1,i+1);i=i+2
     elseif d=='"' then i=i+1;done=true;break
     else w[#w+1]=d;i=i+1 end
    end
    if not done then return nil end
   elseif c=="\\" and i<n then w[#w+1]=line:sub(i+1,i+1);i=i+2
   else w[#w+1]=c;i=i+1 end
  end
  out[#out+1]=table.concat(w)
 end
 return out
end
function uci_parse(text)
 local all,sec,index,anon={},nil,0,0
 for line in (text.."\n"):gmatch("([^\n]*)\n") do
  local t=uciwords(line);if not t then return nil,"quote" end
  local kw=t[1]
  if kw==nil or kw=="package" then
  elseif kw=="config" then
   if not t[2] or #t>3 then return nil,"config" end
   local name=t[3];local a=name==nil
   if a then anon=anon+1;name=string.format("cfg%02x%04x",index,anon) end
   sec=all[name]
   if not sec then sec={[".type"]=t[2],[".name"]=name,[".anonymous"]=a,[".index"]=index};index=index+1;all[name]=sec
   else sec[".type"]=t[2] end
  elseif kw=="option" then
   if not sec or not t[2] or #t>3 then return nil,"option" end
   -- libuci drops options whose value is empty.
   if t[3] and t[3]~="" then sec[t[2]]=t[3] else sec[t[2]]=nil end
  elseif kw=="list" then
   if not sec or not t[2] or #t>3 then return nil,"list" end
   local v=sec[t[2]];if type(v)~="table" then v={};sec[t[2]]=v end
   v[#v+1]=t[3] or ""
  else return nil,"keyword" end
 end
 return all
end
function uci_all(dir,pkg)
 local path=dir.."/"..pkg;local st=fs.stat(path)
 if not st then ucicache[path]=nil;return nil end
 local key=st.ino..":"..st.mtime..":"..st.size;local e=ucicache[path]
 if not e or e.key~=key then
  if not e then ucicount=ucicount+1;if ucicount>32 then ucicache={};ucicount=1 end end
  local text=fs.readfile(path);local data=text and uci_parse(text)
  if not data then data=require("luci.model.uci").cursor(dir):get_all(pkg) end
  e={key=key,data=data};ucicache[path]=e
 end
 return ucicopy(e.data)
end
-- Sections of one type in file order (replaces u:foreach on a cached read).
function uci_sections(all,stype)
 local out={};for _,s in pairs(all or {}) do if type(s)=="table" and s[".type"]==stype then out[#out+1]=s end end
 table.sort(out,function(a,b) return (a[".index"] or 0)<(b[".index"] or 0) end);return out
end
function defaults() return {ip="192.168.50.1",netmask="255.255.255.0",dhcp="1",start="192.168.50.100",stop="192.168.50.199",lease="3600",dns="192.168.5.1",hosts=""} end
function read(dir)
 local cfg=(uci_all(dir or configdir,"network") or {}).lan
 if not cfg then return defaults() end
 local out={};for _,k in ipairs(fields) do out[k]=cfg[k] or defaults()[k] end
 return out
end
function ipnum(ip)
 if type(ip)~="string" then return nil end
 local a,b,c,d=ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
 if not a then return nil end
 local n=0
 for _,x in ipairs({a,b,c,d}) do
  if #x>3 or tonumber(x)>255 or tostring(tonumber(x))~=x then return nil end
  n=n*256+tonumber(x)
 end
 return n
end
function ipstr(n) return string.format("%d.%d.%d.%d",math.floor(n/16777216)%256,math.floor(n/65536)%256,math.floor(n/256)%256,n%256) end
function subnet(c)
 local mask=ipnum(c.netmask);if not mask then return nil end
 for prefix=16,30 do
  local size=2^(32-prefix)
  if mask==4294967296-size then
   local ip=ipnum(c.ip);if not ip then return nil end
   local base=math.floor(ip/size)*size
   return base,base+size-1,prefix
  end
 end
end
function validate(c)
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing LAN setting: "..k end end
 local ip=ipnum(c.ip);local base,last,prefix=subnet(c)
 if not base or ip<=base or ip>=last then return nil,"Enter a valid LAN host address and contiguous /16 to /30 netmask." end
 if not ((ip>=167772160 and ip<184549376) or (ip>=2886729728 and ip<2887778304) or (ip>=3232235520 and ip<3232301056)) then return nil,"Use a private IPv4 LAN subnet." end
 -- Protect management and any configured/current WAN subnet.
 if base<=3232235775 and last>=3232235520 then return nil,"LAN overlaps the reserved recovery subnet 192.168.0.0/24." end
 local wan=require("luci.model.hg633wan")
 local w=wan.read();local wi,wm
 if w.enabled=="1" and w.protocol=="static" then wi=w.ip;wm=w.netmask
 else local lease=fs.readfile("/tmp/hg633-routing/wan.lease") or "";wi=lease:match("ip=([%d%.]+)");wm=lease:match("subnet=([%d%.]+)") end
 if wi and wm then local wb,wl=wan.runtime_subnet(wi,wm);if wb and base<=wl and last>=wb then return nil,"LAN overlaps the configured or active WAN subnet." end end

 if c.dhcp~="0" and c.dhcp~="1" then return nil,"Invalid DHCP state." end
 if fs.access("/etc/hg633/firewall-config/firewall") then local fw=require("luci.model.hg633firewall");local valid,err=fw.validate(fw.read(),c);if not valid then return nil,err end end
 local start,stop=ipnum(c.start),ipnum(c.stop)
 if not start or not stop or start<=base or stop>=last or start>stop or (ip>=start and ip<=stop) then return nil,"DHCP range must fit the LAN and exclude the router address." end
 local lease=tonumber(c.lease)
 if not lease or tostring(lease)~=c.lease or lease<120 or lease>604800 then return nil,"Lease time must be 120 to 604800 seconds." end
 local dnscount=0
 for s in c.dns:gmatch("[^ ]+") do
  local n=ipnum(s);if not n or n==0 or n>=3758096384 or math.floor(n/16777216)==127 then return nil,"Invalid DNS server address." end
  dnscount=dnscount+1
 end
 if dnscount<1 or dnscount>3 or not c.dns:match("^[%d%. ]+$") then return nil,"Enter one to three DNS addresses separated by spaces." end
 local macs,ips,names={},{},{};local count=0
 for line in c.hosts:gmatch("[^\r\n]+") do
  if line:match("%S") then
   local mac,addr,name=line:match("^%s*([%x:]+)%s+([%d%.]+)%s*([%w_-]*)%s*$")
   local n=ipnum(addr)
   if not mac or not mac:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") or tonumber(mac:sub(1,2),16)%2~=0 or mac=="00:00:00:00:00:00" or not n or n<=base or n>=last or n==ip or #name>63 then return nil,"Static leases use: unicast MAC, LAN IP, optional hostname (letters/numbers/hyphen/underscore)." end
   mac=mac:lower()
   if macs[mac] or ips[addr] or (name~="" and names[name:lower()]) then return nil,"Static leases contain a duplicate MAC, IP or hostname." end
   macs[mac]=true;ips[addr]=true;if name~="" then names[name:lower()]=true end
   count=count+1;if count>64 then return nil,"Maximum 64 static leases." end
  end
 end
 return true
end
function write(path,c)
 assert(validate(c))
 local out={"config lan 'lan'"}
 for _,k in ipairs(fields) do out[#out+1]="\toption "..k.." "..quote(c[k]) end
 atomic(path,table.concat(out,"\n").."\n")
end
function dhcpconf(c)
 assert(validate(c))
 local dnslist={};for s in c.dns:gmatch("[^ ]+") do dnslist[#dnslist+1]=s end
 if fs.access("/usr/lib/lua/luci/model/hg633doh.lua") then dnslist=require("luci.model.hg633doh").dhcp_dns(c) or dnslist end
 local dns=table.concat(dnslist,",")
 -- Authoritative: NAK a lease from another server. During the first seconds
 -- after a hardware reset the switch briefly joins WAN and LAN ports, and a
 -- LAN client can be NAKed or leased by the upstream router's DHCP server.
 local lines={"port=0","interface=br-lan","except-interface=eth0","except-interface=eth0.2","except-interface=lo","bind-interfaces","no-resolv","no-hosts","dhcp-authoritative",
 "dhcp-range="..c.start..","..c.stop..","..c.netmask..","..c.lease.."s","dhcp-option=3,"..c.ip,"dhcp-option=6,"..dns,
 "dhcp-leasefile=/tmp/hg633-routing/lan.leases","pid-file=/tmp/hg633-routing/lan-dhcp.pid"}
 for line in c.hosts:gmatch("[^\r\n]+") do
  local mac,ip,name=line:match("^%s*([%x:]+)%s+([%d%.]+)%s*([%w_-]*)%s*$")
  if mac then lines[#lines+1]="dhcp-host="..mac:lower()..","..ip..(name~="" and ","..name or "") end
 end
 return table.concat(lines,"\n").."\n"
end
function run(cmd) assert(sys.call(cmd)==0,"LAN operation failed") end
local function ownedpid(path,pattern)
 local p=(fs.readfile(path) or ""):match("^%d+")
 if p and (fs.readfile("/proc/"..p.."/cmdline") or ""):find(pattern,1,true) then return p end
end
function recovery_ready()
 local device=fs.access('/sys/class/net/br-lan/brif/eth0.4') and 'br-lan:rescue' or 'eth0.4'
 return sys.exec('ifconfig '..device..' 2>/dev/null'):find('inet addr:192.168.0.100',1,true)~=nil
end
function program(c)
 require('luci.model.hg633offload').before_change('LAN settings changed')
 assert(validate(c))
 assert(recovery_ready(),"Recovery address is unavailable")
 local base,_,prefix=subnet(c);local cidr=ipstr(base).."/"..prefix
 atomic(workdir.."/dnsmasq.conf",dhcpconf(c))
 run("/usr/sbin/dnsmasq --test --conf-file="..workdir.."/dnsmasq.conf >/dev/null 2>&1")
 local oldip=sys.exec("ifconfig br-lan"):match("inet addr:([%d%.]+)")
 local pids={}
 for p in fs.dir("/proc") do
  if p:match("^%d+$") then
   local cmd=fs.readfile("/proc/"..p.."/cmdline") or ""
   if cmd:find("/usr/sbin/dnsmasq",1,true)==1 and (cmd:find("--conf-file=/tmp/hg633-routing/lan.conf",1,true) or cmd:find("--conf-file=/usr/share/hg633-routing/lan-dhcp.conf",1,true)) then
    pids[#pids+1]=p;sys.call("kill "..p)
   end
  end
 end
 if #pids>0 then
  require("nixio").nanosleep(1,0)
  for _,p in ipairs(pids) do
   local cmd=fs.readfile("/proc/"..p.."/cmdline") or ""
   if cmd:find("/usr/sbin/dnsmasq",1,true)==1 and (cmd:find("--conf-file=/tmp/hg633-routing/lan.conf",1,true) or cmd:find("--conf-file=/usr/share/hg633-routing/lan-dhcp.conf",1,true)) then run("kill -9 "..p) end
  end
 end
 run("ifconfig br-lan "..c.ip.." netmask "..c.netmask.." up")
 if fs.access('/sys/class/net/br-lan/brif/eth0.4') then run('ifconfig br-lan:rescue 192.168.0.100 netmask 255.255.255.0 up')end
 -- Block forwarding while replacing only our dedicated chains.
 if sys.call("iptables -L HG633_LAN_GUARD -n >/dev/null 2>&1")~=0 then
  run("iptables -N HG633_LAN_GUARD");run("iptables -A HG633_LAN_GUARD -j DROP")
 end
 sys.call("iptables -D FORWARD -i br-lan -j HG633_LAN_GUARD 2>/dev/null; iptables -D FORWARD -i eth0.2 -j HG633_LAN_GUARD 2>/dev/null")
 run("iptables -I FORWARD 1 -i br-lan -j HG633_LAN_GUARD");run("iptables -I FORWARD 1 -i eth0.2 -j HG633_LAN_GUARD")
 run("iptables -F HG633_FWD")
 run("iptables -A HG633_FWD -m state --state INVALID -j DROP")
 run("iptables -A HG633_FWD -i br-lan -o "..require("luci.model.hg633wanlink").logical().." -s "..cidr.." -m state --state NEW,ESTABLISHED,RELATED -j ACCEPT")
 run("iptables -A HG633_FWD -i "..require("luci.model.hg633wanlink").logical().." -o br-lan -d "..cidr.." -m state --state ESTABLISHED,RELATED -j ACCEPT")
 run("iptables -A HG633_FWD -j DROP")
 run("iptables -t nat -F HG633_NAT")
 run("iptables -t nat -A HG633_NAT -s "..cidr.." -o "..require("luci.model.hg633wanlink").logical().." -j MASQUERADE")
 atomic("/tmp/hg633-routing/lan.conf",dhcpconf(c))
 if c.dhcp=="1" then
  run("/usr/sbin/dnsmasq --no-daemon --conf-file=/tmp/hg633-routing/lan.conf >/tmp/hg633-routing/lan-dhcp.log 2>&1 </dev/null & echo $! >/tmp/hg633-routing/lan.started.pid")
  require("nixio").nanosleep(1,0)
  assert(ownedpid("/tmp/hg633-routing/lan.started.pid","/usr/sbin/dnsmasq"),"DHCP did not start")
 else fs.unlink("/tmp/hg633-routing/lan.started.pid") end
 if fs.access("/tmp/hg633-firewall-active/bank") then require("luci.model.hg633firewall").refresh() end
 run("iptables -D FORWARD -i br-lan -j HG633_LAN_GUARD");run("iptables -D FORWARD -i eth0.2 -j HG633_LAN_GUARD")
 local live=sys.exec("ifconfig br-lan");assert(live:find("inet addr:"..c.ip,1,true),"LAN address readback failed")
 atomic(workdir.."/active-ip",c.ip)
 if oldip~=c.ip then
  local web=ownedpid("/tmp/hg633-web/server.pid","/usr/sbin/uhttpd")
  if web then run("kill "..web);require("nixio").nanosleep(1,0) end
  run("HG633_LAN_IP="..c.ip.." /usr/sbin/hg633-web-start >/tmp/hg633-web/restart.log 2>&1")
 end
end
