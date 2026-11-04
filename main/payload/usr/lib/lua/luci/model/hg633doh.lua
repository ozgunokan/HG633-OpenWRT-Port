module("luci.model.hg633doh",package.seeall)
local fs=require "nixio.fs"
local nx=require "nixio"
local sys=require "luci.sys"
local lan=require "luci.model.hg633lan"
runtime="/tmp/hg633-doh"
configdir="/etc/hg633/doh-config"
fields={"enabled","provider","redirect","custom_url","custom_primary","custom_secondary"}
local engine="/usr/libexec/hg633-doh-engine"
local entropy="/usr/libexec/hg633-haveged"
local ca="/usr/share/hg633-doh/ca-certificates.crt"
local q=lan.quote
local function mkdir(p) if not fs.access(p) then assert(fs.mkdir(p,700),"Cannot create DNS directory") end end
function atomic(path,data)
 local temp=path..".doh-"..nx.getpid();local f=assert(nx.open(temp,"w",600));assert(f:writeall(data));f:close();assert(fs.rename(temp,path))
end
function providers() return {
 cloudflare={name="Cloudflare",url="https://cloudflare-dns.com/dns-query",ips={"1.1.1.1","1.0.0.1"}},
 google={name="Google",url="https://dns.google/dns-query",ips={"8.8.8.8","8.8.4.4"}},
 quad9={name="Quad9",url="https://dns.quad9.net/dns-query",ips={"9.9.9.9","149.112.112.112"}}}
end
function defaults() return {enabled="0",provider="cloudflare",redirect="1",custom_url="",custom_primary="",custom_secondary=""} end
function read(dir)
 local c=defaults();local s=require("luci.model.uci").cursor(dir or configdir):get_all("doh","main") or {}
 for _,k in ipairs(fields) do if type(s[k])=="string" then c[k]=s[k] end end
 return c
end
function enabled()
 local active=fs.readfile(runtime.."/active")
 if active then return active=="1" end
 return read().enabled=="1"
end
local function ipok(ip)
 local n=lan.ipnum(ip);return n and n>0 and n<3758096384 and math.floor(n/16777216)~=127
end
function validate(c)
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing DNS setting: "..k end end
 for k,max in pairs({custom_url=512,custom_primary=15,custom_secondary=15}) do if #c[k]>max or c[k]:find("[%z\1-\31\127]") then return nil,"Invalid custom resolver field" end end
 for _,k in ipairs({"enabled","redirect"}) do if c[k]~="0" and c[k]~="1" then return nil,"Invalid DNS switch" end end
 if c.provider~="custom" and not providers()[c.provider] then return nil,"Choose a DNS provider" end
 if c.provider=="custom" then
  local host,path=c.custom_url:match("^https://([%w%.%-]+)(/[^%s]*)$")
  if not host or #host>253 or #c.custom_url>512 or c.custom_url:find("[%z\1-\32\127]") or host:find("..",1,true) then return nil,"Use an HTTPS URL with a hostname and path, without credentials or a custom port" end
  if not ipok(c.custom_primary) or (c.custom_secondary~="" and not ipok(c.custom_secondary)) then return nil,"Enter a valid resolver IPv4 address" end
  if c.custom_primary==lan.read().ip or c.custom_primary=="192.168.0.100" then return nil,"The router cannot be its own encrypted upstream" end
 end
 return true
end
function endpoint(c)
 if c.provider~="custom" then return providers()[c.provider] end
 local ips={c.custom_primary};if c.custom_secondary~="" and c.custom_secondary~=c.custom_primary then ips[#ips+1]=c.custom_secondary end
 return {name="Custom",url=c.custom_url,ips=ips}
end
function encode(c)
 local ok,why=validate(c);assert(ok,why);local rows={"config doh 'main'"}
 for _,k in ipairs(fields) do rows[#rows+1]="\toption "..k.." "..q(c[k]) end
 return table.concat(rows,"\n").."\n"
end
function state(s,err)
 if s then mkdir(runtime);atomic(runtime.."/state",s);atomic(runtime.."/error",err or "") end
 return fs.readfile(runtime.."/state") or "STOPPED"
end
local function owned(path,prefix)
 local p=(fs.readfile(path) or ""):match("^%s*(%d+)%s*$")
 local cmd=p and (fs.readfile("/proc/"..p.."/cmdline") or ""):gsub("%z"," ") or ""
 if cmd:find(prefix,1,true)==1 then return tonumber(p) end
end
local function stop(path,prefix)
 local p=owned(path,prefix)
 if p then
  nx.kill(p,15)
  for i=1,10 do if not owned(path,prefix) then break end;nx.nanosleep(0,100000000) end
  if owned(path,prefix)==p then nx.kill(p,9) end
 end
 fs.unlink(path)
end
local function start(path,cmd,log)
 assert(sys.call(cmd.." >>"..q(log).." 2>&1 </dev/null & echo $! >"..q(path))==0,"Could not launch DNS process")
 nx.nanosleep(0,250000000)
end
function upstreams()
 local text=fs.readfile(runtime.."/upstream-dns")
 if not text or text=="" then text=(fs.readfile("/tmp/hg633-routing/wan.lease") or ""):match("\ndns=([^\n]*)") end
 if not text or text=="" then text=lan.read().dns end
 local list,seen={},{};local localip=lan.read().ip
 for ip in (text or ""):gmatch("%S+") do if ipok(ip) and ip~=localip and ip~="192.168.0.100" and not seen[ip] then list[#list+1]=ip;seen[ip]=true end end
 local ok,six=pcall(require,'luci.model.hg633wan6')
 local v6=ok and six.dnslist(fs.readfile('/tmp/hg633-ipv6/upstream-dns') or '') or {}
 if ok and six.read().ipv6_dns_auto=='0' then for i=#(v6 or {}),1,-1 do table.insert(list,1,v6[i]) end
 else for _,ip in ipairs(v6 or {}) do list[#list+1]=ip end end
 return list
end
local function ipv6_listeners()
 local ok,six=pcall(require,'luci.model.hg633wan6');if not ok then return {},nil end
 local text=fs.readfile('/proc/net/if_inet6') or '';local list,lanaddr={},nil
 for _,a in ipairs(six.kernel_addresses(text,'lo')) do if a.address=='::1' then list[#list+1]='::1' end end
 local raw=fs.readfile('/tmp/hg633-ipv6/status.json');local valid,state=pcall(require('luci.model.hg633upgradejson').decode,raw or '{}')
 if valid and state.lan then
  local expected=state.lan.address:match('^([^/]+)')
  local decoded=require('luci.model.hg633ipv6plan').address(expected)
  expected=decoded and six.compact(decoded)
  for _,a in ipairs(six.kernel_addresses(text,'br-lan')) do if a.address==expected then lanaddr=a.address;list[#list+1]=lanaddr end end
 end
 return list,lanaddr
end
local function resolver(encrypted)
 local rows={}
 for _,ip in ipairs(encrypted and {"127.0.0.1"} or upstreams()) do rows[#rows+1]="nameserver "..ip end
 atomic("/etc/resolv.conf",table.concat(rows,"\n").."\n");assert(fs.chmod("/etc/resolv.conf",644))
end
function wan_resolver(list)
 mkdir(runtime);local valid={}
 for _,ip in ipairs(list) do if ipok(ip) then valid[#valid+1]=ip end end
 atomic(runtime.."/upstream-dns",table.concat(valid," "));resolver(enabled())
end
function dhcp_dns(c) return enabled() and {c.ip} or nil end
local function renew_dhcp()
 local c=lan.read();local path="/tmp/hg633-routing/lan.conf";local conf=lan.dhcpconf(c)
 if fs.readfile(path)==conf then return end
 local prefix="/usr/sbin/dnsmasq --no-daemon --conf-file="..path
 stop("/tmp/hg633-routing/lan.started.pid",prefix)
 atomic(path,conf)
 if c.dhcp=="1" then
  assert(sys.call("/usr/sbin/dnsmasq --test --conf-file="..q(path).." >/dev/null 2>&1")==0,"Invalid DHCP configuration")
  start("/tmp/hg633-routing/lan.started.pid",prefix,"/tmp/hg633-routing/lan-dhcp.log")
  assert(owned("/tmp/hg633-routing/lan.started.pid",prefix),"Could not refresh DHCP DNS option")
 end
end
local function entropy_start()
 if not owned(runtime.."/entropy.pid",entropy.." ") then
  start(runtime.."/entropy.pid",entropy.." -F -C -w 1024 -o ta8bcb -v 1 -p "..runtime.."/entropy-service.pid",runtime.."/entropy.log")
  assert(owned(runtime.."/entropy.pid",entropy.." "),"TLS entropy service failed")
 end
end
local function engine_prefix(i) return engine.." -a 127.0.0.1 -p "..(5052+i).." " end
local function engines_stop()
 for i=1,2 do stop(runtime.."/engine"..i..".pid",engine_prefix(i)) end
end
local function engine_start(c)
 local ep=endpoint(c)
 for i=1,2 do
  if ep.ips[i] then
   local prefix=engine_prefix(i)
   if not owned(runtime.."/engine"..i..".pid",prefix) then
    start(runtime.."/engine"..i..".pid",prefix.."-r "..q(ep.url).." -R "..q(ep.ips[i]).." -4 -u nobody -C "..q(ca).." -m 30 -L 10 -v",runtime.."/engine"..i..".log")
    assert(owned(runtime.."/engine"..i..".pid",prefix),"Encrypted DNS listener failed")
   end
  else stop(runtime.."/engine"..i..".pid",engine_prefix(i)) end
 end
end
local function query(port,transport)
 return sys.call("/usr/sbin/hg633-dns-check 127.0.0.1 "..port.." example.com "..transport.." >"..runtime.."/query-"..port.."-"..transport..".log 2>&1")==0
end
local frontprefix="/usr/sbin/dnsmasq --no-daemon --conf-file="..runtime.."/dnsmasq.conf"
local function frontend(c,encrypted)
 local ip=lan.read().ip
 local listeners,lan6=ipv6_listeners();local binds={'127.0.0.1',ip};for _,a in ipairs(listeners) do binds[#binds+1]=a end
 local rows={"port=53","listen-address="..table.concat(binds,','),"bind-interfaces","no-resolv","no-hosts","cache-size=512","domain-needed","bogus-priv","pid-file="..runtime.."/dnsmasq-service.pid"}
 if encrypted then
  for i,_ in ipairs(endpoint(c).ips) do rows[#rows+1]="server=127.0.0.1#"..(5052+i) end
 else for _,addr in ipairs(upstreams()) do rows[#rows+1]="server="..addr end end
 local conf=table.concat(rows,"\n").."\n"
 if fs.readfile(runtime.."/dnsmasq.conf")~=conf then stop(runtime.."/frontend.pid",frontprefix);atomic(runtime.."/dnsmasq.conf",conf) end
 if not owned(runtime.."/frontend.pid",frontprefix) then
  assert(sys.call("/usr/sbin/dnsmasq --test --conf-file="..runtime.."/dnsmasq.conf >"..runtime.."/dnsmasq-test.log 2>&1")==0,"DNS cache configuration failed")
  start(runtime.."/frontend.pid",frontprefix,runtime.."/dnsmasq.log");assert(owned(runtime.."/frontend.pid",frontprefix),"LAN DNS port is already used or unavailable")
 end
 if lan6 then atomic(runtime..'/ipv6-listen',lan6) else fs.unlink(runtime..'/ipv6-listen') end
end
local function nat_remove()
 if not fs.access(runtime.."/nat-owned") then return end
 local cidr=fs.readfile(runtime.."/nat-cidr")
 if cidr and cidr:match("^[%d%.]+/%d+$") then
  for i=1,8 do if sys.call("iptables -t nat -D PREROUTING -i br-lan -s "..cidr.." -j HG633_DNS >/dev/null 2>&1")~=0 then break end end
 end
 assert(sys.call("iptables -t nat -F HG633_DNS >/dev/null 2>&1")==0,"DNS redirect cleanup failed")
 if sys.call("iptables -t nat -X HG633_DNS >/dev/null 2>&1")==0 then fs.unlink(runtime.."/nat-owned");fs.unlink(runtime.."/nat-cidr") end
end
local function nat_apply(c)
 nat_remove()
 if c.enabled~="1" or c.redirect~="1" then return end
 if not fs.access(runtime.."/nat-owned") then
  assert(sys.call("iptables -t nat -N HG633_DNS >/dev/null 2>&1")==0,"An unmanaged HG633_DNS chain exists")
  atomic(runtime.."/nat-owned","1")
 end
 local cfg=lan.read();local base,_,prefix=lan.subnet(cfg);local cidr=lan.ipstr(base).."/"..prefix
 for _,proto in ipairs({"udp","tcp"}) do assert(sys.call("iptables -t nat -A HG633_DNS -p "..proto.." --dport 53 -j DNAT --to-destination "..cfg.ip..":53 >/dev/null 2>&1")==0,"DNS redirect rule failed") end
 atomic(runtime.."/nat-cidr",cidr)
 assert(sys.call("iptables -t nat -I PREROUTING 1 -i br-lan -s "..cidr.." -j HG633_DNS >/dev/null 2>&1")==0,"DNS redirect attachment failed")
end
local function program(c)
 local ok,why=validate(c);assert(ok,why);mkdir(runtime)
 if c.enabled=="1" then
  assert(require("luci.model.hg633time").clockvalid(),"Synchronize the router clock before enabling encrypted DNS")
  entropy_start();engine_start(c)
  assert(query(5053,"udp") and query(5053,"tcp"),"Encrypted primary resolver did not pass UDP/TCP checks")
  frontend(c,true)
  assert(query(53,"udp") and query(53,"tcp"),"Local DNS cache did not pass UDP/TCP checks")
  atomic(runtime.."/active","1");nat_apply(c);resolver(true);renew_dhcp()
  mkdir(configdir);atomic(configdir.."/frontend-used","1")
  atomic(runtime.."/last-check",tostring(os.time()));state("ENCRYPTED")
 else
  nat_apply(c);atomic(runtime.."/active","0")
  if fs.access(configdir.."/frontend-used") or owned(runtime.."/frontend.pid",frontprefix) then frontend(c,false) end
  resolver(false);renew_dhcp();engines_stop();stop(runtime.."/entropy.pid",entropy.." ");state("DISABLED")
 end
end
local function signature(c)
 local listeners=ipv6_listeners()
 return encode(c)..lan.read().ip.."\n"..table.concat(upstreams()," ").."\n"..table.concat(listeners,',').."\n"..(fs.readfile("/tmp/hg633-wan-l3dev") or "").."\n"..(fs.readfile("/tmp/hg633-routing/wan-up-since") or "")
end
function apply(c)
 mkdir(runtime);assert(fs.mkdir(runtime.."/service.lock",700),"DNS service is busy")
 local ok,err=pcall(function()
  if fs.readfile(runtime.."/signature")~=signature(c) then engines_stop();stop(runtime.."/frontend.pid",frontprefix) end
  program(c);atomic(runtime.."/signature",signature(c))
 end)
 fs.rmdir(runtime.."/service.lock");assert(ok,err)
end
local function rotate(path)
 local s=fs.stat(path);if not s or s.size<65536 then return end
 local f=io.open(path,"r");if not f then return end;f:seek("end",-16384);local tail=f:read("*a");f:close()
 f=io.open(path,"w");if f then f:write(tail);f:close() end
end
function refresh()
 mkdir(runtime)
 if fs.access(runtime.."/change.lock") or fs.access(runtime.."/service.lock") then return end
 local c=read();local same=fs.readfile(runtime.."/signature")==signature(c)
 if c.enabled=="0" and not fs.access(configdir.."/frontend-used") and not owned(runtime.."/frontend.pid",frontprefix) then if not same then resolver(false);atomic(runtime..'/signature',signature(c)) end;state("DISABLED");return end
 local ready=owned(runtime.."/frontend.pid",frontprefix) and owned(runtime.."/engine1.pid",engine_prefix(1)) and owned(runtime.."/entropy.pid",entropy.." ")
 if endpoint(c).ips[2] then ready=ready and owned(runtime.."/engine2.pid",engine_prefix(2)) end
 if not same or (c.enabled=="1" and not ready) then
  local ok,err=pcall(apply,c)
  if not ok then
   if c.enabled=="1" then resolver(true) end
   state("RETRYING",tostring(err))
  end
 elseif c.enabled=="1" and os.time()-(tonumber((fs.readfile(runtime.."/last-check") or "0")) or 0)>60 then
  atomic(runtime.."/last-check",tostring(os.time()));local ok=query(5053,"udp");state(ok and "ENCRYPTED" or "RETRYING",ok and "" or "Encrypted upstream query failed; no plaintext fallback")
 end
 for _,name in ipairs({"engine1.log","engine2.log","dnsmasq.log","entropy.log","watch.log"}) do rotate(runtime.."/"..name) end
end
function uptime() return tonumber((fs.readfile("/proc/uptime") or "0"):match("^[%d%.]+")) or 0 end
function snapshot()
 local c=read();return {ipv6_listener=fs.readfile(runtime..'/ipv6-listen'),upstream_transport='IPv4 HTTPS',settings=c,providers=providers(),state=state(),active=enabled(),clock_valid=require("luci.model.hg633time").clockvalid(),lan_ip=lan.read().ip,primary_running=owned(runtime.."/engine1.pid",engine_prefix(1))~=nil,secondary_running=owned(runtime.."/engine2.pid",engine_prefix(2))~=nil,cache_running=owned(runtime.."/frontend.pid",frontprefix)~=nil,error=fs.readfile(runtime.."/error") or "",last_check=tonumber((fs.readfile(runtime.."/last-check") or "0")) or 0,transaction=fs.readfile(runtime.."/transaction") or "IDLE",id=fs.readfile(runtime.."/id"),remaining=math.max(0,math.ceil((tonumber((fs.readfile(runtime.."/deadline") or "0")) or 0)-uptime())),log=((fs.readfile(runtime.."/engine1.log") or "")..(fs.readfile(runtime.."/engine2.log") or "")):sub(-6000)}
end
