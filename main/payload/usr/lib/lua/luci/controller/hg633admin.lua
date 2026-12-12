module("luci.controller.hg633admin",package.seeall)
local m=require "luci.model.hg633admin"
local fs=require "nixio.fs"
local http=require "luci.http"
local function ctx() return require("luci.dispatcher").context end
local function json(data,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data)) end
function index()
 entry({"admin","hg633_admin_status"},call("status")).leaf=true
 entry({"admin","hg633_admin_apply"},call("apply")).leaf=true
 entry({"admin","hg633_admin_confirm"},call("confirm")).leaf=true
 -- OpenWrt companion API: no LuCI session; every request carries the key.
 node("hg633api")
 entry({"hg633api","status"},call("api_status")).leaf=true
 entry({"hg633api","time"},call("api_time")).leaf=true
end
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/admin",{snapshot=(function() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('admin',s.settings);return s end)()}) end
function status() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('admin',s.settings);s.can_confirm=fs.readfile(m.workdir.."/owner")==ctx().authsession;json(s) end
local function post() return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken and ctx().urltoken.stok and http.formvalue("token")==ctx().urltoken.stok end
function apply()
 if not post() then json({error="Authenticated POST required"},403);return end
 if http.formvalue('save_only')=='1' then
  if http.formvalue('action')~='ssh' then json({error='This action cannot be staged'},400);return end
  local c={};for _,k in ipairs(m.fields) do c[k]=http.formvalue(k) or '' end
  local valid,why=m.validate(c);if not valid then json({error=why},400);return end
  require('luci.model.hg633changes').capture('admin',c,m.read());return
 end
 local ok,result=pcall(function()
  local action=http.formvalue("action")
  if action=="password" then m.password(http.formvalue("password"),http.formvalue("confirmation"));return {accepted=true}
  elseif action=="keys" then m.savekeys(http.formvalue("keys"));return {accepted=true}
  elseif action=="companion" then return m.companion_set(http.formvalue("op"))
  elseif action~="ssh" then error("Invalid administration action") end
  local c={};for _,k in ipairs(m.fields) do c[k]=http.formvalue(k) or "" end
  local valid,why=m.validate(c);assert(valid,why)
  fs.mkdir(m.workdir,700);assert(fs.mkdir(m.workdir.."/lock",700),"Another SSH change is pending")
  local staged,err=pcall(function()
   for _,n in ipairs({"confirm","revert","deadline"}) do fs.unlink(m.workdir.."/"..n) end
   m.write(m.workdir.."/ssh",c);require("luci.model.hg633lan").atomic(m.workdir.."/owner",ctx().authsession)
   local id=require("luci.sys").uniqueid(16);require("luci.model.hg633lan").atomic(m.workdir.."/id",id);m.state("QUEUED")
   assert(require("luci.sys").call("lua /usr/sbin/hg633-admin --apply >/tmp/hg633-admin/worker.log 2>&1 </dev/null &")==0)
   return {id=id,state="QUEUED"}
  end)
  if not staged then fs.rmdir(m.workdir.."/lock");error(err) end
  return err
 end)
 if not ok then json({error=tostring(result)},400) else json(result) end
end
function confirm()
 if not post() then json({error="Authenticated POST required"},403);return end
 if http.formvalue("id")~=fs.readfile(m.workdir.."/id") or fs.readfile(m.workdir.."/owner")~=ctx().authsession or m.state()~="AWAITING_CONFIRMATION" then json({error="No owned SSH change is awaiting confirmation"},409);return end
 require("luci.model.hg633lan").atomic(m.workdir..(http.formvalue("revert")=="1" and "/revert" or "/confirm"),http.formvalue("id"));json({accepted=true})
end
-- The key comes as the Basic auth password (any user name) or as a Bearer
-- token in the Authorization header, with GET or POST; or as form field
-- "key" with POST. OpenWrt's uclient-fetch sends POST bodies chunked, which
-- this uhttpd does not decode, and resends only a GET after the 401
-- challenge, so luci-app-hg633 uses GET with --user/--password. A key in
-- the URL query is always refused.
local function api_key()
 local a=http.getenv("HTTP_AUTHORIZATION") or ""
 local t=a:match("^Bearer%s+(%x+)%s*$")
 if t then return t,true end
 local b=a:match("^Basic%s+([%w%+/=]+)%s*$")
 local d=b and require("nixio").bin.b64decode(b)
 local k=d and d:match("^[^:]*:(.*)$")
 if k and k~="" then return k,true end
 if http.getenv("REQUEST_METHOD")=="POST" then return http.formvalue("key"),false end
end
local function api(fn)
 local meth=http.getenv("REQUEST_METHOD")
 if (meth~="GET" and meth~="POST") or (http.getenv("QUERY_STRING") or ""):match("key=") then json({error="Companion access denied"},403);return end
 local k=api_key()
 if not k or k=="" then http.header("WWW-Authenticate",'Basic realm="hg633api"');json({error="Companion access denied"},401);return end
 if not m.companion_check(k) then json({error="Companion access denied"},403);return end
 local ok,r=pcall(fn);json(ok and r or {error=tostring(r)},ok and 200 or 500)
end
local function try(fn,...) local ok,r=pcall(fn,...);if ok then return r end end
function api_status() api(function()
 local w=try(function() return require("luci.model.hg633wan").read() end) or {}
 local tm="/tmp/hg633-time"
 local d=try(function() return require("luci.model.hg633dsl").snapshot() end)
 return {api=1,
  release=((fs.readfile("/etc/hg633/firmware-update/installed-release") or ""):gsub("%s+$","")),
  hostname=require("luci.sys").hostname(),uptime=math.floor(m.uptime()),epoch=os.time(),
  clock={ntp=fs.access(tm.."/last-sync") and true or false,set=fs.access(tm.."/manual-sync") and true or false},
  wan={state=((fs.readfile("/tmp/hg633-routing/wan.state") or "UNKNOWN"):gsub("%s+$","")),uplink=w.uplink,dsl_mode=w.dsl_mode,protocol=w.protocol,vlan=w.vlan,bridge_port=w.bridge_port,bridge_mgmt=w.bridge_mgmt,bridge_mgmt_vid=w.bridge_mgmt_vid},
  snr_target=try(function() return require("luci.model.hg633snr").saved() end),
  dsl=try(function() return require("luci.model.hg633dsl").overview() end),
  dsl_groups=d and d.groups or nil,dsl_state=d and d.line_state or nil}
end) end
function api_time() api(function()
 local e=tonumber(http.formvalue("epoch"));assert(e and e==math.floor(e),"Invalid epoch")
 local tm=require "luci.model.hg633time"
 if fs.access(tm.runtime.."/last-sync") then return {set=false,reason="ntp"} end
 if fs.access(tm.runtime.."/manual-sync") and math.abs(e-os.time())<=2 then return {set=false,reason="in-sync"} end
 tm.setepoch(e,nil,"the OpenWrt companion");return {set=true}
end) end
