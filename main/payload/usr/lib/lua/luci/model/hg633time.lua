module("luci.model.hg633time",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local lan=require "luci.model.hg633lan"
local nx=require "nixio"
configdir="/etc/hg633/time-config"
runtime="/tmp/hg633-time"
local function mkdir(p) if not fs.access(p) then assert(fs.mkdir(p,700),"Cannot create time directory") end end
local function atomic(p,s) lan.atomic(p,s) end
function zones()
 local out={};local seen={}
 for _,v in ipairs(require("luci.sys.zoneinfo").TZ) do
  if type(v)=="table" and type(v[1])=="string" and type(v[2])=="string" then
   out[v[1]]=v[2];seen[v[1]]=true
  end
 end
 out["UTC"]="UTC0";out["Europe/Istanbul"]="TRT-3";out["Asia/Istanbul"]="TRT-3"
 return out
end
function defaults() return {enabled="1",zone="Europe/Istanbul",servers="162.159.200.1 162.159.200.123",auto_update="off",auto_hour="4"} end
-- Automatic updates: off, packages (packages and add-ons) or all (also
-- firmware, which restarts the router), at auto_hour local time.
local AUTO={off=true,packages=true,all=true}
local KEYS={"enabled","zone","servers","auto_update","auto_hour"}
function systemread()
 local u=require("luci.model.uci").cursor();local s
 u:foreach("system","system",function(v) if not s then s=v end end)
 s=s or {};return {hostname=s.hostname or "HG633",description=s.description or "",notes=s.notes or ""}
end
function systemvalidate(c)
 assert(type(c.hostname)=="string" and #c.hostname>0 and #c.hostname<=63 and c.hostname:match("^[%w][%w%-]*$") and c.hostname:sub(-1)~="-","Invalid hostname")
 for _,k in ipairs({"description","notes"}) do assert(type(c[k])=="string" and #c[k]<=(k=="notes" and 2048 or 128) and not c[k]:find("%z"),"Invalid "..k) end
 return true
end
function systemconfigure(c)
 systemvalidate(c)
 local u=require("luci.model.uci").cursor();local name
 u:foreach("system","system",function(s) if not name then name=s['.name'] end end)
 name=name or u:add("system","system")
 for _,k in ipairs({"hostname","description","notes"}) do assert(u:set("system",name,k,c[k])) end
 assert(u:save("system"));assert(u:commit("system"));assert(sys.hostname(c.hostname))
end
function read()
 local c=defaults();local s=(require("luci.model.hg633lan").uci_all(configdir,"time") or {}).main or {}
 for _,k in ipairs(KEYS) do if type(s[k])=="string" then c[k]=s[k] end end
 if not AUTO[c.auto_update] then c.auto_update="off" end
 local h=tonumber(c.auto_hour);if not h or h~=math.floor(h) or h<0 or h>23 then c.auto_hour="4" end
 return c
end
function validate(c)
 if c.enabled~="0" and c.enabled~="1" then return nil,"Invalid NTP switch." end
 if c.auto_update~=nil and not AUTO[c.auto_update] then return nil,"Invalid automatic update setting." end
 if c.auto_hour~=nil and not (type(c.auto_hour)=="string" and c.auto_hour:match("^%d%d?$") and tonumber(c.auto_hour)<=23) then return nil,"Invalid automatic update hour." end
 if not zones()[c.zone] then return nil,"Select a supported time zone." end
 if type(c.servers)~="string" or #c.servers>1024 then return nil,"Invalid NTP servers." end
 local n=0
 for s in c.servers:gmatch("%S+") do
  if #s>253 or not s:match("^[%w][%w%.%-]*[%w]$") or s:find("..",1,true) then return nil,"Use IPv4 addresses or DNS hostnames, separated by spaces." end
  if s:match("^[%d%.]+$") then
   local count=0
   for octet in s:gmatch("[^%.]+") do if #octet>3 or tonumber(octet)>255 then return nil,"Invalid NTP IPv4 address." end;count=count+1 end
   if count~=4 then return nil,"Invalid NTP IPv4 address." end
  else
   for label in s:gmatch("[^%.]+") do if #label>63 or label:sub(1,1)=="-" or label:sub(-1)=="-" then return nil,"Invalid NTP hostname." end end
  end
  n=n+1
 end
 if n<1 or n>4 then return nil,"Enter one to four NTP servers." end
 return true
end
function ownedpid(path,needle)
 local p=(fs.readfile(path) or ""):match("^%s*(%d+)%s*$")
 if not p then return nil end
 local cmd=fs.readfile("/proc/"..p.."/cmdline")
 if cmd and cmd:gsub("%z"," "):find(needle,1,true)==1 then return tonumber(p) end
 return nil
end
local function stopntp()
 local p=ownedpid(runtime.."/ntp.pid","/usr/sbin/ntpd -n -S /usr/sbin/hg633-ntp-event")
 if p then nx.kill(p,15) end
 fs.unlink(runtime.."/ntp.pid")
end
function clockvalid() return os.time()>=1704067200 end
-- WAN/DSL event lines written before the first sync of this boot carry the
-- restored clock and a marker; their uptime gives the real time once synced.
local function fix_events(now)
 local p="/etc/hg633/wan-events/log";local t=fs.readfile(p)
 if not t or not t:find(" (clock not synced)",1,true) then return end
 local up=tonumber((fs.readfile("/proc/uptime") or ""):match("^(%d+)"));if not up then return end
 local boot=now-up
 -- Only lines of the current boot: from its last "boot (" line on.
 local start=1;for pos in t:gmatch("()[^\n]* up=%d+s boot %(") do start=pos end
 local head,tail=t:sub(1,start-1),t:sub(start)
 tail=tail:gsub("[^\n]*\n",function(line)
  local u,rest=line:match("^%d+%-%d+%-%d+ %d+:%d+:%d+ up=(%d+)s (.-) %(clock not synced%)\n$")
  if not u or tonumber(u)>up then return line end
  return os.date("%Y-%m-%d %H:%M:%S",boot+tonumber(u)).." up="..u.."s "..rest.."\n"
 end)
 if head..tail~=t then atomic(p,head..tail) end
end
function event()
 mkdir(runtime);mkdir(configdir)
 local stratum=tonumber(os.getenv("stratum") or "")
 local action=arg and arg[1] or ""
 if clockvalid() and (action=="step" or (stratum and stratum>0 and stratum<16)) then
  local now=os.time();local first=not fs.access(runtime.."/last-sync")
  atomic(runtime.."/last-sync",tostring(now).."\n")
  -- Saved every 15 minutes so a restart without network starts close to the
  -- real time (the board has no battery clock).
  local last=tonumber(fs.readfile(configdir.."/last-good-epoch") or "0") or 0
  if now-last>900 or now<last then atomic(configdir.."/last-good-epoch",tostring(now).."\n") end
  if first then
   pcall(fix_events,now)
   pcall(function()
    local off=tonumber(os.getenv("offset") or "")
    sys.call("/bin/busybox logger -t hg633-time "..lan.quote("Clock synchronized by NTP"..(off and string.format(" (moved %+.0f s)",off) or "").."; earlier lines of this boot use the clock restored at start"))
   end)
  end
 end
end
function setepoch(epoch,session,source)
 epoch=tonumber(epoch)
 assert(epoch and epoch==math.floor(epoch) and epoch>=1704067200 and epoch<2147483647,"Time must be between 2024 and January 2038")
 if session and session:match("^%x+$") then
  local path=require("luci.sauth").sessionpath.."/"..session
  if fs.access(path) then fs.utimes(path,epoch,epoch) end
 end
 local stamp=os.date("!%Y-%m-%d %H:%M:%S",epoch)
 local first=not (fs.access(runtime.."/last-sync") or fs.access(runtime.."/manual-sync"))
 local before=os.time()
 assert(sys.call("/bin/busybox date -u -s "..lan.quote(stamp).." >/dev/null")==0,"Could not set system time")
 mkdir(configdir);mkdir(runtime)
 -- Flash write at most every 15 minutes (the companion sets the clock often).
 local last=tonumber(fs.readfile(configdir.."/last-good-epoch") or "0") or 0
 if first or math.abs(epoch-last)>900 then atomic(configdir.."/last-good-epoch",tostring(epoch).."\n") end
 atomic(runtime.."/manual-sync",tostring(epoch).."\n")
 if first then
  pcall(fix_events,epoch)
  pcall(sys.call,"/bin/busybox logger -t hg633-time "..lan.quote(string.format("Clock set from %s (moved %+d s); earlier lines of this boot use the clock restored at start",source or "the browser",epoch-before)))
 end
end
-- ntpd logs every failed send (once a second without internet, as in DSL
-- bridge mode): keep its RAM log small. Only an ntpd started in append mode
-- (marker) is trimmed; an older one would leave a sparse file behind.
local function caplog()
 local p=runtime.."/ntp.log";local st=fs.stat(p)
 if not st or st.size<=65536 or not fs.access(runtime.."/ntp.append") then return end
 local f=io.open(p,"r");if not f then return end
 f:seek("set",st.size-16384);local tail=(f:read("*a") or ""):gsub("^[^\n]*\n","");f:close()
 f=io.open(p,"w");if f then f:write(tail);f:close() end
end
function refresh(force)
 mkdir(runtime)
 pcall(caplog)
 local c=read();assert(validate(c));local sig=c.enabled.."\n"..c.servers
 local host=systemread().hostname
 if host and host~="" and sys.hostname()~=host then sys.hostname(host) end
 local tz=zones()[c.zone]
 if fs.readfile("/etc/TZ")~=tz.."\n" then atomic("/etc/TZ",tz.."\n") end
 if not clockvalid() then
  local epoch=tonumber(fs.readfile(configdir.."/last-good-epoch") or "0") or 0
  if epoch>=1704067200 and epoch<2147483647 then
   local stamp=os.date("!%Y-%m-%d %H:%M:%S",epoch)
   sys.call("/bin/busybox date -u -s "..lan.quote(stamp).." >/dev/null")
  end
 end
 local pid=ownedpid(runtime.."/ntp.pid","/usr/sbin/ntpd -n -S /usr/sbin/hg633-ntp-event")
 if c.enabled=="0" then stopntp();return end
 if force or fs.readfile(runtime.."/signature")~=sig then stopntp();pid=nil;fs.unlink(runtime.."/last-sync") end
 if not pid then
  local args={"/usr/sbin/ntpd -n -S /usr/sbin/hg633-ntp-event"}
  for server in c.servers:gmatch("%S+") do args[#args+1]="-p "..lan.quote(server) end
  fs.writefile(runtime.."/ntp.log","");fs.writefile(runtime.."/ntp.append","1\n")
  local cmd=table.concat(args," ").." >>"..runtime.."/ntp.log 2>&1 </dev/null & echo $! >"..runtime.."/ntp.pid"
  assert(sys.call(cmd)==0,"Could not start NTP client")
  atomic(runtime.."/signature",sig)
 end
end
local function store(c)
 mkdir(configdir)
 local s={"config time 'main'"}
 for _,k in ipairs(KEYS) do s[#s+1]="\toption "..k.." "..lan.quote(c[k]) end
 atomic(configdir.."/time",table.concat(s,"\n").."\n")
end
function configure(c)
 -- Pages and backups without the automatic update options keep the current ones.
 local cur=read();c.auto_update=c.auto_update or cur.auto_update;c.auto_hour=c.auto_hour or cur.auto_hour
 local ok,err=validate(c);if not ok then return nil,err end
 store(c);refresh(true);return true
end
function set_auto(mode,hour)
 local c=read();c.auto_update=mode;c.auto_hour=hour
 local ok,err=validate(c);if not ok then return nil,err end
 store(c);return true
end
function snapshot()
 local c=read();local tz=zones()[c.zone] or "UTC0";local list={}
 for name,_ in pairs(zones()) do list[#list+1]=name end;table.sort(list)
 local sync=tonumber(fs.readfile(runtime.."/last-sync") or "0") or 0
 local manual=tonumber(fs.readfile(runtime.."/manual-sync") or "0") or 0
 local pid=ownedpid(runtime.."/ntp.pid","/usr/sbin/ntpd -n -S /usr/sbin/hg633-ntp-event")
 return {settings=c,system=systemread(),zones=list,epoch=os.time(),utc=os.date("!%Y-%m-%d %H:%M:%S UTC"),localtime=sys.exec("TZ="..lan.quote(tz).." /bin/busybox date '+%Y-%m-%d %H:%M:%S %Z'" ):gsub("%s+$",""),clock_valid=clockvalid(),ntp_running=pid~=nil,last_sync=sync,last_manual=manual,synchronized=sync>0 and os.time()-sync<3600,log=(fs.readfile(runtime.."/ntp.log") or ""):sub(-4096)}
end
