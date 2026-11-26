module("luci.controller.hg633firewall",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local http=require "luci.http"
local m=require "luci.model.hg633firewall"
local lan=require "luci.model.hg633lan"
local function ctx() return require("luci.dispatcher").context end
local function json(data,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.hg633json").encode(data)) end
local function post() return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken.stok and http.formvalue("token")==ctx().urltoken.stok end
function offload_policy()
 if not post() then json({error="Authenticated POST required"},403);return end
 local m=require "luci.model.hg633offload";local c={mode=http.formvalue("mode")};local ok,e=m.validate(c)
 if not ok then json({error=e},400);return end
 -- Reject at Save time, not only at Save & Apply, so it never sticks in pending changes.
 if c.mode=='hardware' then local he=m.hardware_error();if he then json({error=he},400);return end end
 if require('luci.model.hg633changes').capture('offload',c,{mode=m.policy()}) then return end
 if fs.access("/tmp/hg633-network-change.lock") then json({error="Another network change is active"},409);return end
 local worked,result=pcall(m.configure,c);if not worked then json({error=(tostring(result):gsub('[^%s;:]*%.lua:%d+: ',''))},409);return end;json(result)
end
function index()
 entry({"admin","network","firewall"},call("page"),_("Firewall"),30)
 entry({"admin","hg633_offload_policy"},call("offload_policy")).leaf=true
 entry({"admin","hg633_firewall_apply"},call("apply")).leaf=true
 entry({"admin","hg633_firewall_status"},call("status")).leaf=true
 entry({"admin","hg633_firewall_confirm"},call("confirm")).leaf=true
end
function page()
 local cfg=require('luci.model.hg633changes').config('firewall',m.read());local s=m.state()
 if (s=="QUEUED" or s=="APPLYING" or s=="AWAITING_CONFIRMATION") and fs.readfile(m.workdir.."/owner")==ctx().authsession then cfg=m.read(m.workdir) end
 http.header("Cache-Control","no-store");require("luci.template").render("hg633/firewall-settings",{settings=cfg})
end
local function count(name,max)
 local v=http.formvalue(name);if not v or not v:match("^%d+$") or #v>2 or tonumber(v)>max then return nil end;return tonumber(v)
end
function apply()
 if not post() then json({error="Authenticated POST required."},403);return end
 local pc,rc=count("pf_count",32),count("rule_count",64);if not pc or not rc then json({error="Invalid rule count."},400);return end
 local c={wan_ping6=http.formvalue("wan_ping6") or "0",wan_ping=http.formvalue("wan_ping") or "",redirects={},rules={}}
 for i=1,pc do local r={};for _,key in ipairs({"enabled","name","proto","external","ip","internal","source"}) do r[key]=http.formvalue("p"..i.."_"..key) or "" end;c.redirects[i]=r end
 for i=1,rc do local r={};for _,key in ipairs({"family","enabled","name","direction","proto","source","destination","port","action"}) do r[key]=http.formvalue("r"..i.."_"..key) or "" end;c.rules[i]=r end
 local ok,err=m.validate(c);if not ok then json({error=err},400);return end
 if require('luci.model.hg633changes').capture('firewall',c,m.read()) then return end
 fs.mkdir(m.workdir,700);if not fs.mkdir(m.workdir.."/lock",700) then json({error="A firewall update is already pending."},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then fs.rmdir(m.workdir.."/lock");json({error="Another network update is in progress."},409);return end
 local id=sys.uniqueid(16)
 local saved=pcall(function() fs.unlink(m.workdir.."/confirm");fs.unlink(m.workdir.."/revert");fs.unlink(m.workdir.."/deadline");m.write(m.workdir.."/firewall",c);lan.atomic(m.workdir.."/id",id);lan.atomic(m.workdir.."/owner",ctx().authsession);m.state("QUEUED") end)
 if not saved then fs.rmdir(m.workdir.."/lock");fs.rmdir("/tmp/hg633-network-change.lock");json({error="Could not stage firewall settings."},500);return end
 sys.call("lua /usr/sbin/hg633-firewall-apply >/tmp/hg633-firewall-apply/worker.log 2>&1 </dev/null &")
 json({id=id,state="QUEUED"})
end
function status()
 local bank=fs.readfile(m.active.."/bank");local raw=""
 if bank=="A" or bank=="B" then
  raw=sys.exec("iptables -n -v -L HG633_FW_"..bank.."_IN; iptables -n -v -L HG633_FW_"..bank.."_FWD; iptables -t nat -n -v -L HG633_FW_"..bank.."_DNAT")
 end
 local now=tonumber(sys.exec("cut -d. -f1 /proc/uptime")) or 0
 json({state=m.state(),id=fs.readfile(m.workdir.."/id"),settings=require('luci.model.hg633changes').config('firewall',m.read()),active_bank=bank,wan_ip=fs.readfile(m.active.."/wanip"),remaining=math.max(0,(tonumber((fs.readfile(m.workdir.."/deadline"))) or 0)-now),can_confirm=fs.readfile(m.workdir.."/owner")==ctx().authsession,active_rules=raw,ipv6_rules=sys.exec("/usr/sbin/hg633-ipv6-ip6tables-multi main -L -n -v 2>/dev/null"),acceleration=require("luci.model.hg633offload").snapshot()})
end
function confirm()
 if not post() then json({error="Authenticated POST required."},403);return end
 if m.state()~="AWAITING_CONFIRMATION" or http.formvalue("id")~=fs.readfile(m.workdir.."/id") or fs.readfile(m.workdir.."/owner")~=ctx().authsession then json({error="No owned firewall update is awaiting confirmation."},409);return end
 lan.atomic(m.workdir..(http.formvalue("revert")=="1" and "/revert" or "/confirm"),http.formvalue("id"));json({accepted=true})
end
