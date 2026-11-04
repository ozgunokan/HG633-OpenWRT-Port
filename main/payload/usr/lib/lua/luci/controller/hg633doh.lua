module("luci.controller.hg633doh",package.seeall)
local fs=require "nixio.fs"
local http=require "luci.http"
local m=require "luci.model.hg633doh"
local function ctx() return require("luci.dispatcher").context end
local function json(s,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(s)) end
local function post() return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken and ctx().urltoken.stok and http.formvalue("token")==ctx().urltoken.stok end
function index()
 entry({"admin","network","dns"},call("page"),_("DNS"),25)
 entry({"admin","hg633_doh_status"},call("status")).leaf=true
 entry({"admin","hg633_doh_apply"},call("apply")).leaf=true
 entry({"admin","hg633_doh_confirm"},call("confirm")).leaf=true
end
function page()
 local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('doh',s.settings)
 if fs.readfile(m.runtime.."/owner")==ctx().authsession and fs.access(m.runtime.."/change.lock") then s.settings=m.read(m.runtime) end
 http.header("Cache-Control","no-store");require("luci.template").render("hg633/dns",{snapshot=s})
end
function status() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('doh',s.settings);s.can_confirm=fs.readfile(m.runtime.."/owner")==ctx().authsession;json(s) end
function apply()
 if not post() then json({error="Authenticated POST required"},403);return end
 local c=require('luci.model.hg633changes').config('doh',m.read());for _,k in ipairs(m.fields) do local v=http.formvalue(k);if v~=nil then c[k]=v end end
 local ok,why=m.validate(c);if not ok then json({error=why},400);return end
 if require('luci.model.hg633changes').capture('doh',c,m.read()) then return end
 fs.mkdir(m.runtime,700)
 if not fs.mkdir(m.runtime.."/change.lock",700) then json({error="A DNS update is already pending"},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(m.runtime.."/change.lock");json({error="Another network update is pending"},409);return end
 local success,result=pcall(function()
  for _,p in ipairs({"confirm","revert","deadline"}) do fs.unlink(m.runtime.."/"..p) end
  m.atomic(m.runtime.."/doh",m.encode(c));m.atomic(m.runtime.."/owner",ctx().authsession)
  local id=require("luci.sys").uniqueid(16);m.atomic(m.runtime.."/id",id);m.atomic(m.runtime.."/transaction","QUEUED")
  assert(require("luci.sys").call("lua /usr/sbin/hg633-doh --apply >>/tmp/hg633-doh/worker.log 2>&1 </dev/null &")==0)
  return {id=id,state="QUEUED"}
 end)
 if not success then fs.rmdir(m.runtime.."/change.lock");fs.rmdir("/tmp/hg633-network-change.lock");json({error=tostring(result)},500) else json(result) end
end
function confirm()
 if not post() then json({error="Authenticated POST required"},403);return end
 if http.formvalue("id")~=fs.readfile(m.runtime.."/id") or fs.readfile(m.runtime.."/owner")~=ctx().authsession or fs.readfile(m.runtime.."/transaction")~="AWAITING_CONFIRMATION" then json({error="No owned DNS update awaits confirmation"},409);return end
 m.atomic(m.runtime..(http.formvalue("revert")=="1" and "/revert" or "/confirm"),http.formvalue("id"));json({accepted=true})
end
