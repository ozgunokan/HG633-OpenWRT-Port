module("luci.controller.hg633time",package.seeall)
local http=require "luci.http"
local m=require "luci.model.hg633time"
local function json(data,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data)) end
function index()
 entry({"admin","system","system"},call("page"),_("System"),1)
 entry({"admin","system","time"},alias("admin","system","system")).leaf=true
 entry({"admin","hg633_time_status"},call("status")).leaf=true
 entry({"admin","hg633_time_apply"},call("apply")).leaf=true
end
local function snapshot() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('time',s.settings);s.system=require('luci.model.hg633changes').config('system',s.system);return s end
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/time",{snapshot=snapshot()}) end
function status() json(snapshot()) end
function apply()
 local ctx=require("luci.dispatcher").context
 if http.getenv("REQUEST_METHOD")~="POST" or ctx.authuser~="root" or not ctx.urltoken or not ctx.urltoken.stok or http.formvalue("token")~=ctx.urltoken.stok then json({error="Authenticated POST required."},403);return end
 local action=http.formvalue("action")
 if http.formvalue('save_only')=='1' then
  local c,kind,current,valid,why
  if action=='system' then
   c={hostname=http.formvalue('hostname'),description=http.formvalue('description'),notes=http.formvalue('notes')};kind='system';current=m.systemread();valid,why=pcall(m.systemvalidate,c)
  elseif action=='save' then
   c={enabled=http.formvalue('enabled'),zone=http.formvalue('zone'),servers=http.formvalue('servers')};kind='time';current=m.read();valid,why=m.validate(c)
  else json({error='This clock action cannot be staged'},400);return end
  if not valid then json({error=tostring(why)},400);return end
  require('luci.model.hg633changes').capture(kind,c,current);return
 end
 local ok,err=pcall(function()
  local action=http.formvalue("action")
  if action=="system" then local c={hostname=http.formvalue("hostname"),description=http.formvalue("description"),notes=http.formvalue("notes")};m.systemvalidate(c);m.systemconfigure(c)
  elseif action=="browser" then m.setepoch(http.formvalue("epoch"),ctx.authsession)
  elseif action=="sync" then m.refresh(true)
  elseif action=="save" then local c={enabled=http.formvalue("enabled"),zone=http.formvalue("zone"),servers=http.formvalue("servers")};local yes,why=m.validate(c);assert(yes,why);local yes,why=m.configure(c);assert(yes,why)
  else error("Invalid time action") end
 end)
 if not ok then json({error=tostring(err)},400);return end
 if err~='saved' then json({accepted=true}) end
end
