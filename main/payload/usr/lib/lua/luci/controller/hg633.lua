module("luci.controller.hg633", package.seeall)
function index()
 entry({"admin","hg633_status"},call("snapshot")).leaf=true
end
local function read(p) return require("nixio.fs").readfile(p) or "" end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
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
 data.wanip=link.address();if data.wanip=="" then data.wanip="-" end
 local dsl_ok,dsl=pcall(function() return require('luci.model.hg633dsl').overview() end)
 data.dsl=dsl_ok and dsl or {available=false,ready=false,synchronized=false,state='Unavailable'}
 local roles={"WAN","LAN","Management","LAN"};local interfaces={"eth0.2","eth0.3","eth0.4","eth0.5"}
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
 local body=require("luci.hg633json").encode(data)
 luci.http.header("Cache-Control","no-store");luci.http.prepare_content("application/json");luci.http.header("Content-Length",tostring(#body));luci.http.write(body)
end
