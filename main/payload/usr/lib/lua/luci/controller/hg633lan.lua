module("luci.controller.hg633lan",package.seeall)
local m=require "luci.model.hg633lan"
local fs=require "nixio.fs"
local http=require "luci.http"
local function json(data,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data)) end
local function ctx() return require("luci.dispatcher").context end
local function post() return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken.stok and http.formvalue("token")==ctx().urltoken.stok end
function index()
 entry({"admin","network","lan"},call("legacy"),nil).leaf=true
 entry({"admin","network","network","lan"},call("page"),nil).leaf=true
 entry({"admin","hg633_lan_apply"},call("apply")).leaf=true
 entry({"admin","hg633_lan_status"},call("status")).leaf=true
 entry({"admin","hg633_lan_confirm"},call("confirm")).leaf=true
end
function legacy() http.redirect(require("luci.dispatcher").build_url("admin","network","network","lan")) end
function page()
 local cfg=require('luci.model.hg633changes').config('lan',m.read());local stage=m.state()
 if (stage=="QUEUED" or stage=="APPLYING" or stage=="AWAITING_CONFIRMATION") and fs.readfile(m.workdir.."/owner")==ctx().authsession then cfg=m.read(m.workdir) end
 http.header("Cache-Control","no-store");require("luci.template").render("hg633/lan-settings",{settings=cfg})
end
function apply()
 if not post() then json({error="Authenticated POST required."},403);return end
 local cfg={};for _,k in ipairs({"ip","netmask","dhcp","start","stop","lease","dns","hosts"}) do cfg[k]=http.formvalue(k) or "" end
 local valid,err=m.validate(cfg);if not valid then json({error=err},400);return end
 do local base,last=m.subnet(cfg);local ok,w=pcall(require("luci.model.hg633wifi").read)
  if ok and w and w.guest.enabled=="1" and base and base<=3232251135 and last>=3232250880 then json({error="The LAN subnet overlaps the guest Wi-Fi subnet 192.168.60.0/24. Disable the guest network first."},400);return end end
 if require('luci.model.hg633changes').capture('lan',cfg,m.read()) then return end
 local old=m.read()
 local host=http.getenv("HTTP_HOST") or ""
 if (cfg.ip~=old.ip or cfg.netmask~=old.netmask) and host~="192.168.0.100" and host~="192.168.0.100:80" then json({error="Open this page through http://192.168.0.100 before changing the LAN address or netmask."},409);return end
 if fs.access("/tmp/hg633-wifi-apply/lock") or fs.access("/tmp/hg633-wan-apply/lock") then json({error="Wait for the Wi-Fi update to finish."},409);return end
 fs.mkdir(m.workdir,700)
 if not fs.mkdir(m.workdir.."/lock",700) then json({error="A LAN change is already pending."},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(m.workdir.."/lock");json({error="Another network update is in progress."},409);return end
 local id=require("luci.sys").uniqueid(16)
 local ok=pcall(function()
  fs.unlink(m.workdir.."/confirm");fs.unlink(m.workdir.."/revert");fs.unlink(m.workdir.."/deadline")
  m.write(m.workdir.."/network",cfg);m.atomic(m.workdir.."/id",id);m.atomic(m.workdir.."/owner",ctx().authsession);m.state("QUEUED")
 end)
 if not ok then fs.rmdir(m.workdir.."/lock");fs.rmdir("/tmp/hg633-network-change.lock");json({error="Could not stage LAN changes."},500);return end
 require("luci.sys").call("lua /usr/sbin/hg633-lan-apply >/tmp/hg633-lan-apply/worker.log 2>&1 </dev/null &")
 json({id=id,state="QUEUED"})
end
function status()
 local uptime=tonumber(require("luci.sys").exec("cut -d. -f1 /proc/uptime")) or 0
 json({state=m.state(),id=fs.readfile(m.workdir.."/id"),remaining=math.max(0,(tonumber((fs.readfile(m.workdir.."/deadline"))) or 0)-uptime),can_confirm=fs.readfile(m.workdir.."/owner")==ctx().authsession,settings=require('luci.model.hg633changes').config('lan',m.read()),active_ip=fs.readfile(m.workdir.."/active-ip")})
end
function confirm()
 if not post() then json({error="Authenticated POST required."},403);return end
 if http.formvalue("id")~=fs.readfile(m.workdir.."/id") or fs.readfile(m.workdir.."/owner")~=ctx().authsession or m.state()~="AWAITING_CONFIRMATION" then json({error="No owned update is awaiting confirmation."},409);return end
 m.atomic(m.workdir..(http.formvalue("revert")=="1" and "/revert" or "/confirm"),http.formvalue("id"));json({accepted=true})
end
