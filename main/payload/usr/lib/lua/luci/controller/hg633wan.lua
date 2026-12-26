module("luci.controller.hg633wan",package.seeall)
local m=require "luci.model.hg633wan"
local lan=require "luci.model.hg633lan"
local fs=require "nixio.fs"
local http=require "luci.http"
local function ctx() return require("luci.dispatcher").context end
local function json(data,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data)) end
local function post() return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken.stok and http.formvalue("token")==ctx().urltoken.stok end
function index()
 entry({"admin","network","network","wan"},call("page"),nil).leaf=true
 entry({"admin","hg633_wan_apply"},call("apply")).leaf=true
 entry({"admin","hg633_wan_status"},call("status")).leaf=true
 entry({"admin","hg633_wan_confirm"},call("confirm")).leaf=true
end
function page()
 local cfg=require('luci.model.hg633changes').config('wan',m.read());local s=m.state()
 if (s=="QUEUED" or s=="APPLYING" or s=="AWAITING_CONFIRMATION") and fs.readfile(m.workdir.."/owner")==ctx().authsession then cfg=m.read(m.workdir) end
 http.header("Cache-Control","no-store");require("luci.template").render("hg633/wan-settings",{settings=m.public(cfg),saved_password=cfg.password})
end
function apply()
 if not post() then json({error="Authenticated POST required."},403);return end
 if fs.access("/tmp/hg633-lan-apply/lock") or fs.access("/tmp/hg633-wifi-apply/lock") then json({error="Wait for the current network update to finish."},409);return end
 local cfg=m.read();for _,k in ipairs({"uplink","dsl_mode","protocol","ip","netmask","gateway","dns","vlan","username","service","mtu","bridge_port","bridge_tagged","bridge_vid","bridge_mgmt","bridge_mgmt_vid"}) do local v=http.formvalue(k);if v~=nil then cfg[k]=v end end
 local password=http.formvalue("password");if password and password~="" then cfg.password=password end
 local ok,err=m.validate(cfg);if not ok then json({error=err},400);return end
 if require('luci.model.hg633changes').capture('wan',cfg,m.read()) then return end
 fs.mkdir(m.workdir,700);if not fs.mkdir(m.workdir.."/lock",700) then json({error="A WAN change is already pending."},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(m.workdir.."/lock");json({error="Another network update is in progress."},409);return end
 local id=require("luci.sys").uniqueid(16)
 local saved=pcall(function() fs.unlink(m.workdir.."/confirm");fs.unlink(m.workdir.."/revert");fs.unlink(m.workdir.."/deadline");fs.unlink(m.workdir.."/warning");fs.unlink(m.workdir.."/error");m.write(m.workdir.."/network",cfg);lan.atomic(m.workdir.."/id",id);lan.atomic(m.workdir.."/owner",ctx().authsession);m.state("QUEUED") end)
 if not saved then fs.rmdir(m.workdir.."/lock");fs.rmdir("/tmp/hg633-network-change.lock");json({error="Could not stage WAN settings."},500);return end
 require("luci.sys").call("lua /usr/sbin/hg633-wan-apply >/tmp/hg633-wan-apply/worker.log 2>&1 </dev/null &")
 json({id=id,state="QUEUED"})
end
function status()
 local now=tonumber(require("luci.sys").exec("cut -d. -f1 /proc/uptime")) or 0
 json({state=m.state(),warning=fs.readfile(m.workdir.."/warning"),error=fs.readfile(m.workdir.."/error"),id=fs.readfile(m.workdir.."/id"),settings=m.public(require('luci.model.hg633changes').config('wan',m.read())),capabilities=require("luci.model.hg633wanlink").capabilities(),wan_state=fs.readfile("/tmp/hg633-routing/wan.state"),lease=fs.readfile("/tmp/hg633-routing/wan.lease"),remaining=math.max(0,(tonumber((fs.readfile(m.workdir.."/deadline"))) or 0)-now),can_confirm=fs.readfile(m.workdir.."/owner")==ctx().authsession})
end
function confirm()
 if not post() then json({error="Authenticated POST required."},403);return end
 if m.state()~="AWAITING_CONFIRMATION" or http.formvalue("id")~=fs.readfile(m.workdir.."/id") or fs.readfile(m.workdir.."/owner")~=ctx().authsession then json({error="No owned WAN change is awaiting confirmation."},409);return end
 lan.atomic(m.workdir..(http.formvalue("revert")=="1" and "/revert" or "/confirm"),http.formvalue("id"));json({accepted=true})
end
