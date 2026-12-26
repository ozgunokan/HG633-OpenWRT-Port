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
 entry({"hg633api","snr"},call("api_snr")).leaf=true
 entry({"hg633api","events"},call("api_events")).leaf=true
 entry({"hg633api","reboot"},call("api_reboot")).leaf=true
 entry({"hg633api","dslreset"},call("api_dslreset")).leaf=true
 entry({"hg633api","update"},call("api_update")).leaf=true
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
 -- Errors come back as 200 {"error":...}: uclient-fetch drops the body of
 -- any other status, and with it the reason.
 local ok,r=pcall(fn);json(ok and r or {error=(tostring(r):gsub("^[^:]*%.lua:%d+: ",""))})
end
local function try(fn,...) local ok,r=pcall(fn,...);if ok then return r end end
function api_status() api(function()
 local w=try(function() return require("luci.model.hg633wan").read() end) or {}
 local tm="/tmp/hg633-time"
 local d=try(function() return require("luci.model.hg633dsl").snapshot() end)
 return {api=2,features={"snr","events","reboot","dslreset","update"},
  release=((fs.readfile("/etc/hg633/firmware-update/installed-release") or ""):gsub("%s+$","")),
  kernel=((fs.readfile("/proc/version") or ""):gsub("%s+$","")),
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
-- Companion actions (api 2). They use GET like the rest of the API (see
-- api_key); every request still needs the key. Long work runs in the
-- background and is followed with the matching status call.
local function busy() return fs.access("/tmp/hg633-network-change.lock") or fs.access("/hg633-reset.pending") end
local function spawn(code,log)
 assert(require("luci.sys").call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.dispatcher]];"..code.."\"' >"..log.." 2>&1 </dev/null &")==0,"Could not start the operation")
end
-- GET: training target status; ?target=N (0 = Auto, 1-45) applies it at once
-- (the line retrains; the target is kept even if the line does not come back
-- in time, as on the DSL page).
function api_snr() api(function()
 local s=require "luci.model.hg633snr"
 local t=http.formvalue("target")
 if t then assert(s.validate(t),"Select Auto (0) or an integer from 1 to 45");return s.queue(t) end
 -- Not webstatus(): its pending-changes lookup needs a LuCI session.
 local ok,r=pcall(s.status)
 if not ok then r={saved=s.saved(),runtime="Unavailable"} end
 local q=try(function() return require("luci.model.hg633jsonlib").decode(fs.readfile("/tmp/hg633-snr-web/state.json") or "") end)
 r.state=type(q)=="table" and q.state or "IDLE"
 -- Not "error": that would mark the status call itself as failed.
 r.job_error=type(q)=="table" and type(q.error)=="string" and (q.error:gsub("^[^:]*%.lua:%d+: ","")) or nil
 r.job_warning=type(q)=="table" and type(q.warning)=="string" and q.warning or nil
 r.last=type(q)=="table" and type(q.last)=="table" and q.last or nil
 return r
end) end
-- The WAN/DSL event log kept on flash (newest last, at most 200 lines).
function api_events() api(function()
 local lines={}
 for l in (fs.readfile("/etc/hg633/wan-events/log") or ""):gmatch("[^\n]+") do lines[#lines+1]=l end
 local first=math.max(1,#lines-199);local out={}
 for i=first,#lines do out[#out+1]=lines[i] end
 return {lines=out}
end) end
function api_reboot() api(function()
 assert(not busy(),"Another settings or update operation is running. Try again after it finishes.")
 assert(require("luci.sys").call("sh -c 'trap \"\" HUP; sleep 2; exec lua /usr/sbin/hg633-button --perform REBOOT' >/tmp/hg633-reboot.log 2>&1 </dev/null &")==0,"Could not start the reboot")
 return {rebooting=true}
end) end
-- Resynchronize the DSL line like Interfaces > WAN > Restart.
function dsl_retrain()
 local wan=require "luci.model.hg633wan"
 if not fs.mkdir(wan.workdir,700) and not fs.access(wan.workdir) then return end
 if not fs.mkdir(wan.workdir.."/lock",700) then return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(wan.workdir.."/lock");return end
 local ok,err=pcall(function() local c=wan.read();assert(c.uplink=="dsl" and c.enabled=="1","DSL WAN is not enabled");wan.program(c,{retrain=true}) end)
 fs.rmdir("/tmp/hg633-network-change.lock");fs.rmdir(wan.workdir.."/lock")
 assert(ok,err)
end
function api_dslreset() api(function()
 local w=require("luci.model.hg633wan").read()
 assert(w.uplink=="dsl" and w.enabled=="1","The DSL WAN is not enabled")
 assert(not busy() and not fs.access(require("luci.model.hg633wan").workdir.."/lock"),"Another network update is in progress")
 spawn("require[[luci.controller.hg633admin]].dsl_retrain()","/tmp/hg633-dslreset.log")
 return {restarting=true}
end) end
-- GET: firmware job state. ?action=install&port=N: fetch the signed channel and
-- package from http://<requesting router>:N/ and install them (the modem
-- restarts); see hg633fwreset.companion_install.
function api_update() api(function()
 local f=require "luci.controller.hg633fwreset"
 local fw=require "luci.model.hg633firmware"
 if http.formvalue("action")=="install" then
  local ip=http.getenv("REMOTE_ADDR") or ""
  local port=tonumber(http.formvalue("port") or "8633")
  assert(ip:match("^%d+%.%d+%.%d+%.%d+$"),"The companion must use IPv4")
  assert(port and port==math.floor(port) and port>=1024 and port<=65535,"Invalid port")
  return f.companion_install("http://"..ip..":"..port.."/")
 end
 local j=f.job_status()
 return {job=j,firmware=fw.state(),release=((fs.readfile("/etc/hg633/firmware-update/installed-release") or ""):gsub("%s+$",""))}
end) end
