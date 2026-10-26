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
