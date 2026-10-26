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
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/time",{snapshot=m.snapshot()}) end
function status() json(m.snapshot()) end
function apply()
 local ctx=require("luci.dispatcher").context
 if http.getenv("REQUEST_METHOD")~="POST" or ctx.authuser~="root" or not ctx.urltoken or not ctx.urltoken.stok or http.formvalue("token")~=ctx.urltoken.stok then json({error="Authenticated POST required."},403);return end
 local ok,err=pcall(function()
  local action=http.formvalue("action")
  if action=="system" then m.systemconfigure({hostname=http.formvalue("hostname"),description=http.formvalue("description"),notes=http.formvalue("notes")})
  elseif action=="browser" then m.setepoch(http.formvalue("epoch"),ctx.authsession)
  elseif action=="sync" then m.refresh(true)
  elseif action=="save" then local yes,why=m.configure({enabled=http.formvalue("enabled"),zone=http.formvalue("zone"),servers=http.formvalue("servers")});assert(yes,why)
  else error("Invalid time action") end
 end)
 if not ok then json({error=tostring(err)},400);return end
 json({accepted=true})
end
