module("luci.controller.hg633interfaces",package.seeall)
function index()
 entry({"admin","hg633_interfaces_status"},call("snapshot")).leaf=true
 entry({"admin","network","network","devices"},template("hg633/devices"),nil).leaf=true
 entry({"admin","network","network","globals"},template("hg633/network-globals"),nil).leaf=true
end
local fs=require "nixio.fs"
local sys=require "luci.sys"
local link=require "luci.model.hg633wanlink"
local function read(p) return fs.readfile(p) or "" end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function dns_view(lease,v6,encrypted)
 local four={};for ip in ((lease or ''):match('\ndns=([^\n]*)') or (lease or ''):match('^dns=([^\n]*)') or ''):gmatch('%S+')do four[#four+1]=ip end
 local six=v6.upstream_dns or {}
 if encrypted and encrypted.active and #encrypted.addresses>0 then
  local label=encrypted.state=='ENCRYPTED' and 'DNS (DoH over IPv'..encrypted.family..')' or 'DNS (DoH reconnecting)'
  return encrypted.addresses,label,encrypted.addresses,label
 end
 local all={};for _,ip in ipairs(four)do all[#all+1]=ip end;for _,ip in ipairs(six)do all[#all+1]=ip end
 return all,'DNS',#six>0 and six or four,#six>0 and 'IPv6 DNS' or 'DNS (IPv4 upstream)'
end
function data()
 local devices={}
 local links={}
 for i=1,4 do
  local cmd="/v/hc /v/cli/api/ecs/mdio/read_inner -v phy_addr "..i.." reg_addr 1 2>/dev/null"
  sys.exec(cmd);local out=sys.exec(cmd);local hex=out:match("alias%(data%s*%)%s*=%s*(%x+)")
  local n=hex and tonumber(hex,16)
  if n and n~=65535 then links["eth0."..(i+1)]=math.floor(n/4)%2==1 end
 end
 local names={"br-lan","eth0.2","eth0.3","eth0.4","eth0.5","wl0","wl1"};local seen={};for _,d in ipairs(names) do seen[d]=true end;for _,d in ipairs(link.devices()) do if not seen[d] then names[#names+1]=d;seen[d]=true end end
 for _,name in ipairs(names) do
  if fs.access("/sys/class/net/"..name) then
   local text=sys.exec("ifconfig "..name.." 2>/dev/null")
   local flags=tonumber(trim(read("/sys/class/net/"..name.."/flags"))) or 0
   local d={name=name,mac=trim(read("/sys/class/net/"..name.."/address")),mtu=tonumber(trim(read("/sys/class/net/"..name.."/mtu"))),up=flags%2==1,link=links[name],ip=text:match("inet addr:([%d%.]+)"),netmask=text:match("Mask:([%d%.]+)"),counters={},ports={}}
   if name=="br-lan" and fs.access("/sys/class/net/br-lan/brif") then for port in fs.dir("/sys/class/net/br-lan/brif") do if port~="." and port~=".." then d.ports[#d.ports+1]=port end end;table.sort(d.ports) end
   devices[name]=d
   -- Vendor /proc/net/dev has extra multicast/broadcast columns. Named
   -- sysfs attributes avoid shifting TX fields and work for PPP/bridge too.
   for _,key in ipairs({"rx_bytes","rx_packets","rx_errors","tx_bytes","tx_packets","tx_errors"}) do
    d.counters[key]=tonumber(trim(read("/sys/class/net/"..name.."/statistics/"..key)))
   end
  end
 end
 local wan=require("luci.model.hg633wan")
 local wcfg=wan.read(fs.access(wan.active.."/network") and wan.active or nil)
 local wan_carrier=links["eth0.2"];if wcfg.uplink=="dsl" then wan_carrier=require("luci.model.hg633dslwan").line()=="ShowTime" end
 local interfaces={{name="lan",device="br-lan",protocol="Static address",state=devices["br-lan"] and devices["br-lan"].up and "UP" or "DOWN",role="LAN2, LAN4, Wi-Fi",editable=true},
  {name="wan",device=link.logical(),carrier=wan_carrier,protocol=wcfg.protocol=="pppoe" and "PPPoE" or wcfg.protocol=="static" and "Static address" or wcfg.protocol=="bridge" and "DSL bridge" or "DHCP client",state=trim(read("/tmp/hg633-routing/wan.state")),role=wcfg.uplink=="dsl" and "DSL / VDSL" or "LAN1",editable=true},
  {name="management",device="eth0.4",protocol="Static address",state=devices["eth0.4"] and devices["eth0.4"].up and "UP" or "DOWN",role="LAN3",editable=false}}
 local lease=read("/tmp/hg633-routing/wan.lease");local gateway=lease:match("gateway=([%d%.]+)")
 local uptime=tonumber(read("/proc/uptime"):match("^[%d%.]+")) or 0
 local since=tonumber((fs.readfile("/tmp/hg633-routing/wan-up-since")))
 interfaces[2].uptime=since and math.max(0,uptime-since) or nil;interfaces[2].gateway=gateway
 local lower=link.lower(wcfg)
 interfaces[2].mac_device=lower
 interfaces[2].mac=devices[lower] and devices[lower].mac or devices["eth0.2"] and devices["eth0.2"].mac
 local six=require'luci.model.hg633wan6';local v6=type(wan.ipv6_status)=='function' and wan.ipv6_status() or {state='UNSUPPORTED_KERNEL'}
 local addresses=read('/proc/net/if_inet6')
 for _,intf in ipairs(interfaces) do
  intf.ipv6={};for _,a in ipairs(six.kernel_addresses(addresses,intf.device)) do if a.scope==0 and not a.linklocal then intf.ipv6[#intf.ipv6+1]=a.address..'/'..a.prefix end end
 end
 local function cidr(text)
  local address,bits=(text or ''):match('^([^/]+)/(%d+)$');if not address then return text end
  local ok,p=pcall(require,'luci.model.hg633ipv6plan');local a=ok and p.address(address)
  return a and six.compact(a)..'/'..bits or text
 end
 interfaces[1].prefixes=v6.lan and {cidr(v6.lan.prefix)} or {}
 local route=six.default_route(read('/proc/net/ipv6_route'),link.logical())
 interfaces[2].gateway6=route and (route.gateway=='::' and 'Point-to-point' or route.gateway) or nil
 local encrypted
 local ok,doh=pcall(require,'luci.model.hg633doh')
 if ok then
  local family=read(doh.runtime..'/engine-family')=='6' and 6 or 4
  encrypted={active=doh.enabled(),state=doh.state(),family=family,addresses=doh.endpoint(doh.read(),family).ips}
 end
 local dns,label,dns6,label6=dns_view(lease,v6,encrypted)
 interfaces[2].dns=dns;interfaces[2].dns_label=label
 local w6={name='wan6',device=link.logical(),protocol='DHCPv6 client',state=wcfg.ipv6=='1' and v6.state or 'DISABLED',role='IPv6 on WAN',editable=true,carrier=wan_carrier,ipv6=interfaces[2].ipv6,gateway6=interfaces[2].gateway6,dns=dns6,dns_label=label6,prefixes={},mac=interfaces[2].mac,uptime=interfaces[2].uptime}
 for _,p in ipairs(v6.delegated_prefixes or {})do w6.prefixes[#w6.prefixes+1]=cidr(p.text) end
 table.insert(interfaces,3,w6)
 return {interfaces=interfaces,devices=devices,forwarding=trim(read("/proc/sys/net/ipv4/ip_forward")),dns=read("/etc/resolv.conf")}
end
function snapshot()
 luci.http.header("Cache-Control","no-store");luci.http.prepare_content("application/json");luci.http.write(require("luci.hg633json").encode(data()))
end
