module("luci.controller.hg633zapret",package.seeall)
local http=require "luci.http"
local m=require "luci.model.hg633zapret"
local function json(data,code)
 if code then http.status(code) end
 http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data))
end
function index()
 entry({"admin","services"},firstchild(),_("Services"),60).dependent=false
 entry({"admin","services","zapret"},call("page"),_("Zapret"),60)
 entry({"admin","hg633_zapret_status"},call("status")).leaf=true
 entry({"admin","hg633_zapret_apply"},call("apply")).leaf=true
end
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/zapret") end
function status() local s=m.snapshot();s.settings=require('luci.model.hg633changes').config('zapret',s.settings);json(s) end
function apply()
 local ctx=require("luci.dispatcher").context
 if http.getenv("REQUEST_METHOD")~="POST" or ctx.authuser~="root" or not ctx.urltoken or not ctx.urltoken.stok then json({error="Authenticated POST required."},403);return end
 local length=tonumber(http.getenv("CONTENT_LENGTH"))
 if not length or length<1 or length>360448 then json({error="Zapret settings exceed the upload limit."},413);return end
 -- Backfire defaults to 8 KiB; three bounded host lists exceed that limit.
 local protocol=require "luci.http.protocol";local previous_limit=protocol.HTTP_MAX_CONTENT
 protocol.HTTP_MAX_CONTENT=360448
 local supplied=http.formvalue("token")
 protocol.HTTP_MAX_CONTENT=previous_limit
 if supplied~=ctx.urltoken.stok then json({error="Authenticated POST required."},403);return end
 local c={};for _,k in ipairs(m.fields) do c[k]=http.formvalue(k) or "" end
 local ok,e=m.validate(c);if not ok then json({error=e},400);return end
 if require('luci.model.hg633changes').capture('zapret',c,m.read()) then return end
 local worked,s,why=pcall(m.configure,c)
 if not worked then json({error="Zapret update failed; inspect runtime diagnostics."},500);return end
 if not s then json({error=why},409);return end
 json({state=s})
end
