module("luci.controller.hg633", package.seeall)
function index()
 entry({"admin","hg633_status"},call("snapshot")).leaf=true
end
local function read(p) return require("nixio.fs").readfile(p) or "" end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function merge_ipv4_clients(leases,arp)
 local bymac={};for _,row in ipairs(leases)do bymac[row.mac:lower()]=row end
 for line in (arp or ''):gmatch('[^\n]+')do
  local ip,kind,flags,mac,mask,dev=line:match('^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*$')
  local a,b,c,d=(ip or ''):match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
  local flag=flags and tonumber(flags)
  if a and tonumber(a)>0 and tonumber(a)<224 and tonumber(a)~=127 and tonumber(b)<256 and tonumber(c)<256 and tonumber(d)<256 and dev=='br-lan' and flag and math.floor(flag/2)%2==1 and mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$') and tonumber(mac:sub(1,2),16)%2==0 and mac~='00:00:00:00:00:00' then
   mac=mac:lower()
   if not bymac[mac]then local row={name='LAN client',ip=ip,mac=mac};leases[#leases+1]=row;bymac[mac]=row end
  end
 end
 return leases
end
function merge_ipv6_clients(leases,neighbors)
 local ok,plan=pcall(require,'luci.model.hg633ipv6plan');if not ok then return leases end
 local six=require'luci.model.hg633wan6';local bymac,seen,extra={},{},{}
 for _,row in ipairs(leases)do row.ipv6={};bymac[row.mac:lower()]=row;seen[row.mac:lower()]={} end
 local states={REACHABLE=true,STALE=true,DELAY=true,PROBE=true,PERMANENT=true}
 local count=0
 for line in (neighbors or ''):gmatch('[^\n]+')do
  local addr=line:match('^(%S+)');local mac=line:match('lladdr (%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)');local state=line:match('(%u+)%s*$')
  local parsed,a=pcall(plan.address,addr or '')
  -- Include LAN link-local addresses even when the ISP supplies no IPv6.
  -- The caller scopes neighbors to br-lan; multicast/failed entries stay out.
  if parsed and a and a[1]>0 and a[1]<0xff00 and mac and tonumber(mac:sub(1,2),16)%2==0 and mac~='00:00:00:00:00:00' and states[state] and count<512 then
   mac=mac:lower();addr=six.compact(a)
   if not bymac[mac]then bymac[mac]={name='IPv6 client',ip='',mac=mac,ipv6={}};seen[mac]={};extra[#extra+1]=bymac[mac]end
   if not seen[mac][addr]then local row=bymac[mac];row.ipv6[#row.ipv6+1]=addr;seen[mac][addr]=true;count=count+1 end
  end
 end
 table.sort(extra,function(a,b)return a.mac<b.mac end)
 for _,row in ipairs(extra)do leases[#leases+1]=row end
 for _,row in ipairs(leases)do table.sort(row.ipv6)end
 return leases
end
function snapshot()
 local sys=require "luci.sys"
 local data={ports={},radios={},leases={},kernel=trim(sys.exec("uname -r")),wan=trim(read("/tmp/hg633-routing/wan.state")),wifi=trim(read("/tmp/hg633-wifi/state"))}
 data.uptime=tonumber(read("/proc/uptime"):match("^[%d%.]+")) or 0
 data.load=read("/proc/loadavg"):match("^([%d%.]+%s+[%d%.]+%s+[%d%.]+)") or "-"
 data.temperature=require('luci.model.hg633temperature').snapshot()
 local mem=read("/proc/meminfo");local function m(k) return tonumber(mem:match(k..":%s+(%d+)")) or 0 end
 data.memory={total=m("MemTotal"),free=m("MemFree")+m("Buffers")+m("Cached")}
 local total,used,available=sys.exec("df -k / 2>/dev/null"):match("/dev/%S+%s+(%d+)%s+(%d+)%s+(%d+)")
 data.storage={total=tonumber(total) or 0,used=tonumber(used) or 0,free=tonumber(available) or 0}
 local fs=require "nixio.fs"
 local wan=require "luci.model.hg633wan"
 local link=require "luci.model.hg633wanlink"
 local cfg=wan.read(fs.access(wan.active.."/network") and wan.active or nil)
 data.wan_uplink=cfg.uplink or "ethernet"
 data.wan_protocol=cfg.protocol
 data.wan_device=link.logical(cfg)
 data.wan_lower_device=link.lower(cfg)
 data.wan_vlan=cfg.vlan
 local okd,dinfo=pcall(function() return require('luci.model.hg633dnsinfo').info() end)
 data.dns=okd and dinfo or nil
 data.wanip=link.address();if data.wanip=="" then data.wanip="-" end
 local six=require'luci.model.hg633wan6'
 local v6=type(wan.ipv6_status)=='function' and wan.ipv6_status() or {state='UNSUPPORTED_KERNEL'}
 data.ipv6={state=cfg.ipv6=='1' and v6.state or 'DISABLED',connected=cfg.ipv6=='1' and v6.state=='ROUTED' and six.default_route(read('/proc/net/ipv6_route'),data.wan_device)~=nil,wan_addresses={},lan_addresses={}}
 do
  local addresses=read('/proc/net/if_inet6')
  for _,spec in ipairs({{data.wan_device,data.ipv6.wan_addresses},{'br-lan',data.ipv6.lan_addresses}})do
   for _,a in ipairs(six.kernel_addresses(addresses,spec[1]))do
    if a.scope==0 and not a.linklocal then spec[2][#spec[2]+1]=a.address..'/'..a.prefix end
   end
  end
  if data.ipv6.connected and v6.lan and #data.ipv6.lan_addresses>0 then
   local address,bits=v6.lan.prefix:match('^([^/]+)/(%d+)$')
   local parsed=address and require'luci.model.hg633ipv6plan'.address(address)
   data.ipv6.lan_prefix=parsed and six.compact(parsed)..'/'..bits or nil
  end
 end
 local dsl_ok,dsl=pcall(function() return require('luci.model.hg633dsl').overview() end)
 data.dsl=dsl_ok and dsl or {available=false,ready=false,synchronized=false,state='Unavailable'}
 local roles={require("nixio.fs").access("/sys/class/net/br-lan/brif/eth0.2") and "LAN" or "WAN","LAN","LAN","LAN"};local interfaces={"eth0.2","eth0.3","eth0.4","eth0.5"}
 for i=1,4 do
  -- BMSR link is latch-low: the first read clears a previous link-down indication.
  local cmd="/v/hc /v/cli/api/ecs/mdio/read_inner -v phy_addr "..i.." reg_addr 1 2>/dev/null"
  sys.exec(cmd); local out=sys.exec(cmd)
  local value=out:match("alias%(data%s*%)%s*=%s*(%x+)")
  local bits=value and tonumber(value,16)
  local connected=nil
  if bits and bits~=65535 then connected=math.floor(bits/4)%2==1 end
  data.ports[i]={name="LAN"..i,role=roles[i],device=interfaces[i],link=connected}
 end
 for line in read("/tmp/hg633-wifi/summary"):gmatch("[^\n]+") do
  local dev,ssid,ch=line:match("^(%S+)%s+(.+)%s+channel=(%d+)")
  if dev then local live=require("luci.model.hg633wifi").runtime(dev); if live.up and live.txpaused==1 then data.wifi="CAC" end; data.radios[#data.radios+1]={device=dev,ssid=ssid,channel=tostring(live.channel or ch),requested_channel=ch,width=live.width,txpaused=live.txpaused,band=dev=="wl0" and "2.4 GHz" or "5 GHz",security=line:match("channel=%d+%s+(%S+)") or "Unknown",country=line:match("country=(%u%u)"),power=line:match("power=(%d+)"),enabled=line:match("enabled=(%d)")~="0" and live.up} end
 end
 for line in read("/tmp/hg633-routing/lan.leases"):gmatch("[^\n]+") do
  local expiry,mac,ip,name=line:match("^(%d+)%s+(%S+)%s+(%S+)%s+(%S+)")
  if ip then data.leases[#data.leases+1]={ip=ip,mac=mac,name=name=="*" and "Unknown device" or name} end
 end
 data.leases=merge_ipv4_clients(data.leases,read('/proc/net/arp'))
 local neighbors=require('luci.model.hg633clients6').neighbors()
 data.leases=merge_ipv6_clients(data.leases,neighbors)
 local body=require("luci.hg633json").encode(data)
 luci.http.header("Cache-Control","no-store");luci.http.prepare_content("application/json");luci.http.header("Content-Length",tostring(#body));luci.http.write(body)
end
