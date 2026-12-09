module("luci.controller.hg633wifi",package.seeall)
function index()
 entry({"admin","network","wireless"},call("page"),_("Wifi"),20)
 entry({"admin","hg633_wifi_apply"},call("apply")).leaf=true
 entry({"admin","hg633_wifi_status"},call("status")).leaf=true
 entry({"admin","hg633_wifi_confirm"},call("confirm")).leaf=true
end
local fs=require "nixio.fs"
local http=require "luci.http"
local m=require "luci.model.hg633wifi"
local function json(data,code)
 if code then http.status(code) end
 http.header("Cache-Control","no-store")
 http.prepare_content("application/json");http.write_json(data)
end
local function post()
 local d=require("luci.dispatcher").context
 return http.getenv("REQUEST_METHOD")=="POST" and d.authuser=="root" and d.urltoken.stok and http.formvalue("token")==d.urltoken.stok
end
function page()
 local cfg,err=m.read();cfg=require('luci.model.hg633changes').config('wifi',cfg)
 local stage=m.state()
 if (stage=="QUEUED" or stage=="APPLYING" or stage=="DFS_CAC" or stage=="AWAITING_CONFIRMATION") and fs.readfile(m.workdir.."/owner")==require("luci.dispatcher").context.authsession then cfg=m.read(m.workdir) or cfg end
 if not cfg then http.status(500);http.write("Wi-Fi configuration unavailable.");return end
 http.header("Cache-Control","no-store")
 local pending=require('luci.model.hg633changes').read('wifi')~=nil
 require("luci.template").render("hg633/wifi-settings",{settings=display_settings(cfg,stage,pending,{wl0=m.runtime('wl0'),wl1=m.runtime('wl1')}),saved_keys={wl0=cfg.wl0.key,wl1=cfg.wl1.key,guest=cfg.guest.key}})
end
function display_settings(cfg,stage,pending,live)
 local out=m.public(cfg)
 if not pending and (stage=='IDLE' or stage=='COMMITTED' or stage=='ROLLED_BACK' or stage=='FAILED_ROLLED_BACK')then
  for _,dev in ipairs({'wl0','wl1'})do
   local r=live[dev]
   if r and r.up and r.channel then out[dev].channel=tostring(r.channel)end
  end
 end
 return out
end
-- Checked only when saving: stored settings never fail to load because of it.
function guest_conflict(cfg)
 local g=cfg.guest;if g.enabled~="1" then return nil end
 if g.ssid==cfg.wl0.ssid or g.ssid==cfg.wl1.ssid then return "The guest network name must differ from the main network names." end
 local selected=false
 for _,dev in ipairs({"wl0","wl1"}) do if (g.band==dev or g.band=="both") and cfg[dev].enabled=="1" then selected=true end end
 if not selected then return "Enable the radio selected for the guest network." end
 local lan=require("luci.model.hg633lan");local base,last=lan.subnet(lan.read())
 if base and base<=m.guestnet.last and last>=m.guestnet.first then return "The LAN subnet overlaps the guest subnet 192.168.60.0/24. Change the LAN address first." end
 local lease=fs.readfile("/tmp/hg633-routing/wan.lease") or ""
 local wi,wm=lease:match("ip=([%d%.]+)"),lease:match("subnet=([%d%.]+)")
 if wi and wm then
  local a,b=lan.ipnum(wi),lan.ipnum(wm)
  if a and b then
   local size=2^32-b;local wb=a-a%size;local wl=wb+size-1
   if wb<=m.guestnet.last and wl>=m.guestnet.first then return "The WAN subnet overlaps the guest subnet 192.168.60.0/24." end
  end
 end
end
function apply()
 if not post() then json({error="A valid authenticated POST is required."},403);return end
 if fs.access("/tmp/hg633-lan-apply/lock") or fs.access("/tmp/hg633-wan-apply/lock") then json({error="Wait for the LAN update to finish."},409);return end
 local current=m.read();if not current then json({error="Current Wi-Fi configuration is unavailable."},500);return end
 local cfg={}
 for _,dev in ipairs({"wl0","wl1"}) do
  local key=http.formvalue(dev.."_key") or ""
  cfg[dev]={enabled=http.formvalue(dev.."_enabled"),ssid=http.formvalue(dev.."_ssid"),channel=http.formvalue(dev.."_channel"),key=key~="" and key or current[dev].key}
  cfg[dev].country=http.formvalue("country") or current[dev].country
  for _,field in ipairs({"power","encryption","cipher","wep_auth","width","dfs","dfs_protection"}) do cfg[dev][field]=http.formvalue(dev.."_"..field) or current[dev][field] end
 end
 cfg.guest={}
 for _,field in ipairs({"enabled","ssid","encryption","band"}) do cfg.guest[field]=http.formvalue("guest_"..field) or current.guest[field] end
 local gkey=http.formvalue("guest_key") or "";cfg.guest.key=gkey~="" and gkey or current.guest.key
 local valid,err=m.validate(cfg);if not valid then json({error=err},400);return end
 err=guest_conflict(cfg);if err then json({error=err},400);return end
 if require('luci.model.hg633changes').capture('wifi',cfg,m.read()) then return end
 if not pcall(require('luci.model.hg633rf').provision) then json({error="Factory RF data is unavailable; current Wi-Fi settings were preserved."},503);return end
 fs.mkdir(m.workdir,700);fs.chmod(m.workdir,700)
 if not fs.mkdir(m.workdir.."/lock",700) then json({error="A Wi-Fi update is already in progress."},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(m.workdir.."/lock");json({error="Another network update is in progress."},409);return end
 local id=require("luci.sys").uniqueid(16)
 local ok=pcall(function()
  fs.unlink(m.workdir.."/confirm");fs.unlink(m.workdir.."/revert")
  for _,name in ipairs({"error","failure_code","diagnostic","deadline","cac_remaining"}) do fs.unlink(m.workdir.."/"..name) end
  m.write(m.workdir.."/wifi",cfg)
  m.atomic(m.workdir.."/id",id)
  m.atomic(m.workdir.."/owner",require("luci.dispatcher").context.authsession)
  m.state("QUEUED")
 end)
 if not ok then fs.rmdir(m.workdir.."/lock");fs.rmdir("/tmp/hg633-network-change.lock");json({error="Could not prepare the Wi-Fi update."},500);return end
 require("luci.sys").call("/usr/bin/lua /usr/sbin/hg633-wifi-apply >/tmp/hg633-wifi-apply/worker.log 2>&1 </dev/null &")
 json({id=id,state="QUEUED"})
end
function status()
 local stage=m.state()
 local remaining=math.max(0,(tonumber((fs.readfile(m.workdir.."/deadline"))) or 0)-os.time())
 local cfg=require('luci.model.hg633changes').config('wifi',m.read())
 local live={wl0=m.runtime('wl0'),wl1=m.runtime('wl1')};local pending=require('luci.model.hg633changes').read('wifi')~=nil
 json({error=fs.readfile(m.workdir.."/error"),failure_code=fs.readfile(m.workdir.."/failure_code"),state=stage,id=fs.readfile(m.workdir.."/id"),remaining=remaining,can_confirm=fs.readfile(m.workdir.."/owner")==require("luci.dispatcher").context.authsession,cac_remaining=tonumber((fs.readfile(m.workdir.."/cac_remaining"))) or 0,pending=pending,settings=cfg and display_settings(cfg,stage,pending,live) or nil,runtime=live,guest=m.guest_runtime()})
end
function confirm()
 if not post() then json({error="A valid authenticated POST is required."},403);return end
 local revert=http.formvalue("revert")=="1"
 local stage=m.state()
 if http.formvalue("id")~=fs.readfile(m.workdir.."/id") or require("luci.dispatcher").context.authsession~=fs.readfile(m.workdir.."/owner") or (stage~="AWAITING_CONFIRMATION" and not (revert and stage=="DFS_CAC")) then json({error="This update is not awaiting confirmation or cancellable CAC."},409);return end
 m.atomic(m.workdir..(revert and "/revert" or "/confirm"),http.formvalue("id"))
 json({state=revert and "REVERTING" or "CONFIRMING"})
end
