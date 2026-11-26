-- DNS actually used for the router and LAN clients, for Interfaces and Status.
-- DoH (when active) replaces the ISP/manual upstream for LAN clients.
module("luci.model.hg633dnsinfo",package.seeall)
local fs=require "nixio.fs"
local function read(p) return fs.readfile(p) or "" end
local function list(text) local out={};for ip in (text or ""):gmatch("%S+") do out[#out+1]=ip end;return out end
local states={ENCRYPTED="encrypted",RETRYING="reconnecting",STARTING="starting",FAILED="failed"}
function info()
 local wan=require "luci.model.hg633wan"
 local wcfg=wan.read(fs.access(wan.active.."/network") and wan.active or nil)
 local lease=read("/tmp/hg633-routing/wan.lease")
 local manual=wcfg.dns and wcfg.dns~=""
 local out={mode=manual and "Manual" or "ISP",servers4=list(manual and wcfg.dns or (lease:match("\ndns=([^\n]*)") or lease:match("^dns=([^\n]*)"))),servers6={}}
 local ok6,v6=pcall(function() return wan.ipv6_status() end)
 if ok6 and type(v6)=="table" and type(v6.upstream_dns)=="table" then out.servers6=v6.upstream_dns end
 local ok,doh=pcall(require,"luci.model.hg633doh")
 if ok and doh.enabled() then
  local c=doh.read();local p=doh.providers()[c.provider]
  local family=read(doh.runtime.."/engine-family")=="6" and 6 or 4
  local eok,ep=pcall(doh.endpoint,c,family)
  local state=doh.state()
  out.isp4=out.servers4;out.mode="DoH";out.provider=p and p.name or "Custom"
  out.doh_state=states[state] or (state or ""):lower()
  out.servers4=family==4 and eok and ep.ips or {};out.servers6=family==6 and eok and ep.ips or {}
 end
 local first=out.mode=="DoH" and ("DoH ("..out.provider..(out.doh_state~="encrypted" and out.doh_state~="" and ", "..out.doh_state or "")..")") or (out.mode=="Manual" and "Manual" or "ISP")
 out.summary=first
 return out
end
