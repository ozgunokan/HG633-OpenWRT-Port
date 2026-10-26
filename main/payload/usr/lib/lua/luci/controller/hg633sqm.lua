module("luci.controller.hg633sqm",package.seeall)
local http=require "luci.http"
local m=require "luci.model.hg633sqm"
local function json(data,code)
 if code then http.status(code) end
 http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data))
end
function index()
 entry({"admin","network","sqm"},call("page"),_("SQM QoS"),45)
 entry({"admin","hg633_sqm_apply"},call("apply")).leaf=true
 entry({"admin","hg633_sqm_status"},call("status")).leaf=true
end
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/sqm") end
function status() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('sqm',s.settings);json(s) end
function apply()
 local ctx=require("luci.dispatcher").context
 if http.getenv("REQUEST_METHOD")~="POST" or ctx.authuser~="root" or not ctx.urltoken or not ctx.urltoken.stok or http.formvalue("token")~=ctx.urltoken.stok then json({error="Authenticated POST required."},403);return end
 local c={};for _,k in ipairs(m.fields) do c[k]=http.formvalue(k) or "" end
 local valid,err=m.validate(c);if not valid then json({error=err},400);return end
 if require('luci.model.hg633changes').capture('sqm',c,m.read()) then return end
 local ok,state,why=pcall(m.configure,c)
 if not ok then json({error="SQM update failed. Check SQM status before retrying."},500);return end
 if not state then json({error=why},409);return end
 json({state=state})
end
