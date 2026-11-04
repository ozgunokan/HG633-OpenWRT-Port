module("luci.model.hg633sqm",package.seeall)

configdir="/etc/hg633/sqm-config"
runtime="/tmp/hg633-sqm"
fields={"enabled","interface","qdisc","script","linklayer","upload","download","overhead","mpu","target","interval","limit","flows","ecn"}
function defaults()
 return {enabled="0",interface="auto",qdisc="fq_codel",script="simplest.qos",linklayer="ethernet",upload="90000",download="90000",overhead="30",mpu="64",target="5",interval="100",limit="1024",flows="1024",ecn="1"}
end
local function validdev(d)
 if type(d)~="string" or #d>15 then return false end
 return d:match("^eth%d+[%d%.]*$")~=nil or d:match("^wl%d+$")~=nil or d:match("^br%-%w[%w%-_]*$")~=nil or d=="pppoe-wan"
end
local bounds={upload={100,100000},download={100,100000},overhead={0,256},mpu={0,256},target={1,100},interval={10,1000},limit={16,4096},flows={16,4096}}
function validate(c)
 if type(c)~="table" then return nil,"Invalid SQM configuration." end
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing SQM field: "..k end end
 if (c.enabled~="0" and c.enabled~="1") or (c.ecn~="0" and c.ecn~="1") then return nil,"Invalid enable/ECN setting." end
 if c.interface~="auto" and not validdev(c.interface) then return nil,"Choose an existing Ethernet, bridge, Wi-Fi or PPP interface." end
 if c.qdisc~="fq_codel" and c.qdisc~="sfq" and c.qdisc~="pfifo" then return nil,"Queue discipline is not included in this kernel bundle." end
 if c.script~="simplest.qos" and c.script~="simple.qos" then return nil,"Queue setup script is not installed." end
 if c.linklayer~="none" and c.linklayer~="ethernet" then return nil,"Link-layer mode is not supported by this bundle." end
 for k,b in pairs(bounds) do
  local s=c[k];local n=tonumber(s)
  if #s>6 or not s:match("^%d+$") or not n or tostring(n)~=s or n<b[1] or n>b[2] then return nil,"Invalid "..k.." ("..b[1].." to "..b[2]..")." end
 end
 if tonumber(c.target)>=tonumber(c.interval) then return nil,"Target must be below interval." end
 return true
end
function read()
 local c=defaults();local u=require("luci.model.uci").cursor(configdir);local row=u:get_all("sqm","main") or {}
 for _,k in ipairs(fields) do if row[k]~=nil then c[k]=row[k] end end
 return c
end
function encode(c)
 assert(validate(c));local lines={"config sqm 'main'"}
 for _,k in ipairs(fields) do lines[#lines+1]="\toption "..k.." '"..c[k].."'" end
 return table.concat(lines,"\n").."\n"
end
local function copy(t) local n={};for k,v in pairs(t) do n[k]=v end;return n end
function commands(c,dev,ifb)
 assert(validate(c));assert(validdev(dev));assert(ifb=="ifbsqm0")
 local function qdisc(d,rate,handle)
  local stab=c.linklayer=="ethernet" and " stab mtu 2048 tsize 512 mpu "..c.mpu.." overhead "..c.overhead.." linklayer ethernet" or ""
  local multi=c.script=="simple.qos"
  local out={"qdisc add dev "..d.." root handle "..handle..":"..stab.." htb default "..(multi and "20" or "10")}
  local function leaf(id,percent,priority,n)
   local share=math.max(1,math.floor(tonumber(rate)*percent/100))
   out[#out+1]="class add dev "..d.." parent "..handle..": classid "..handle..":"..id.." htb rate "..share.."kbit ceil "..rate.."kbit burst 15k cburst 15k quantum 1514 prio "..priority
   local opts=c.qdisc=="fq_codel" and "fq_codel limit "..c.limit.." flows "..c.flows.." target "..c.target.."ms interval "..c.interval.."ms quantum 1514 "..(c.ecn=="1" and "ecn" or "noecn") or c.qdisc=="sfq" and "sfq perturb 10 quantum 1514 limit 127" or "pfifo limit "..c.limit
   out[#out+1]="qdisc add dev "..d.." parent "..handle..":"..id.." handle "..tostring((handle=="6331" and 6333 or 6334)+n)..": "..opts
  end
  if multi then
   leaf("10",20,0,0);leaf("20",70,1,2);leaf("30",10,2,4)
   for _,f in ipairs({{"0xb8","10"},{"0xc0","10"},{"0x20","30"}}) do out[#out+1]="filter add dev "..d.." parent "..handle..": protocol ip prio 2 u32 match ip tos "..f[1].." 0xfc flowid "..handle..":"..f[2]out[#out+1]='filter add dev '..d..' parent '..handle..': protocol ipv6 prio 2 u32 match u32 '..string.format('0x%08x',tonumber(f[1])*1048576)..' 0x0fc00000 at 0 flowid '..handle..':'..f[2] end
  else leaf("10",100,0,0) end
  return out
 end
 local out=qdisc(ifb,c.download,"6332")
 for _,cmd in ipairs(qdisc(dev,c.upload,"6331")) do out[#out+1]=cmd end
 out[#out+1]="qdisc add dev "..dev.." handle ffff: ingress"
 -- Redirect is last: a partially built IFB must never receive live traffic.
 out[#out+1]="filter add dev "..dev.." parent ffff: protocol all prio 1 u32 match u32 0 0 action mirred egress redirect dev "..ifb
 return out
end

-- The engine accepts a driver so failure paths can be exercised without touching
-- network devices. The production driver is implemented below.
function engine(d)
 local e={}
 local function status(s,err) d.status(s,err);return s,err end
 local function cleanup()
  local old=d.owner();if not old then return true end
  -- Verify device identity AND the queue handle before removing each queue.
  -- A recreated PPP interface must not inherit ownership from an old ifindex.
  if d.index(old.dev)==old.index then
   if not d.remove(old.dev,"ingress","ffff:") then return nil,"Could not remove owned ingress queue." end
   if not d.remove(old.dev,"root","6331:") then return nil,"Could not remove owned upload queue." end
  end
  if d.index("ifbsqm0")==old.ifindex then
   if not d.remove("ifbsqm0","root","6332:") then return nil,"Could not remove owned download queue." end
   if not d.delete_ifb(old.ifindex) then return nil,"Could not remove owned IFB device." end
  elseif d.index("ifbsqm0") then return nil,"IFB identity changed; refusing cleanup." end
  d.save_owner(nil);return true
 end
 local function apply(c)
  assert(validate(c))
  if c.enabled=="0" then local ok,err=cleanup();if not ok then return status("ERROR",err) end;return status("DISABLED") end
  local dev=c.interface=="auto" and d.wan() or c.interface
  if not validdev(dev) then return status("ERROR","Invalid shaping interface.") end
  -- A loaded vendor learner is unsupported even when its capability is zero:
  -- it could retain accelerated sessions. Never equate cap=0 with drained.
  if d.learner_loaded() then require("luci.model.hg633offload").incompatible("SQM requires CPU queueing") end
  if d.learner_loaded() then return status("BLOCKED","Vendor acceleration learner is loaded; SQM requires the CPU-only path.") end
  if not d.kernel_ready() then return status("BLOCKED","This kernel does not provide the validated SQM scheduler bundle.") end
  if not d.connected(dev,c.interface=="auto") or not d.index(dev) then
   local ok,err=cleanup();if not ok then return status("ERROR",err) end
   return status("WAITING_FOR_WAN")
  end
  if d.prepare_steering and not d.prepare_steering() then return status("ERROR","Could not prepare ordered IFB receive steering.") end
  local old=d.owner();local signature=encode(c)..dev
  if old and old.signature==signature and old.index==d.index(dev) and old.ifindex==d.index("ifbsqm0") and d.healthy(dev,c) then return status("ACTIVE") end
  local ok,err=cleanup();if not ok then return status("ERROR",err) end
  if not d.load_modules(c) then return status("ERROR","SQM module loading failed.") end
  if not d.available(dev) then return status("BLOCKED","WAN already has another queue owner.") end
  if d.index("ifbsqm0") then return status("BLOCKED","IFB name is already in use.") end
  if not d.create_ifb() then return status("ERROR","Could not create a private IFB device.") end
  local owner={dev=dev,index=d.index(dev),ifindex=d.index("ifbsqm0"),signature=signature}
  if not owner.index or not owner.ifindex then return status("ERROR","Device identity could not be recorded.") end
  d.save_owner(owner)
  local worked,why=pcall(function()
   assert(d.ifb_up(),"Could not bring IFB up.")
   for _,cmd in ipairs(commands(c,dev,"ifbsqm0")) do assert(d.tc(cmd),"Queue operation failed: "..cmd) end
   assert(d.healthy(dev,c),"Queue readback did not match.")
  end)
  if not worked then
   local cleaned,ce=cleanup()
   return status("ERROR",tostring(why)..(cleaned and "" or "; cleanup: "..tostring(ce)))
  end
  return status("ACTIVE")
 end
 function e.apply(c,oncommit)
  if type(c)~="function" then local ok,err=validate(c);if not ok then return nil,err end end
  if not d.lock() then return nil,"SQM operation already in progress." end
  local worked,s,why=pcall(function()
   local cfg=type(c)=="function" and c() or c;assert(validate(cfg))
   local s,err=apply(copy(cfg))
   if oncommit and (s=="ACTIVE" or s=="DISABLED" or s=="WAITING_FOR_WAN") then oncommit() end
   return s,err
  end);d.unlock()
  if not worked then return status("ERROR",tostring(s)) end
  return s,why
 end
 return e
end

function driver()
 local fs=require "nixio.fs";local sys=require "luci.sys";local lan=require "luci.model.hg633lan"
 local function quote(s) return lan.quote(s) end
 fs.mkdir(runtime,700)
 local tc="/usr/sbin/hg633-tc"
 local function call(cmd) return sys.call(cmd.." >>"..runtime.."/engine.log 2>&1")==0 end
 local function stats(dev)
  if sys.call(tc.." -s -d qdisc show dev "..quote(dev).." >"..runtime.."/inspect 2>"..runtime.."/inspect.error")~=0 then return nil end
  return fs.readfile(runtime.."/inspect")
 end
 local function root_free(text)
  if not text then return false end
  if text:find(" ingress ",1,true) then return false end
  for line in text:gmatch("[^\n]+") do
   if line:match("^qdisc ") and not line:match("^qdisc noqueue 0: root") and not line:match("^qdisc pfifo_fast 0: root") then return false end
  end
  return true
 end
 local d={}
 function d.prepare_steering()
  local base="/proc/sys/net/core/"
  local mode=tonumber((fs.readfile(base.."hg633_wan_rx_cpu0") or "0"))
  if mode~=3 or not (fs.readfile("/proc/net/hg633_rps") or ""):find("ifb_moved",1,true) then return true end
  local scope=tonumber((fs.readfile(base.."hg633_rps_scope") or ""))
  if not scope or scope<0 or scope>31 then return false end
  if scope<16 then
   if not fs.writefile(base.."hg633_rps_scope",tostring(scope+16).."\n") then return false end
   return tonumber((fs.readfile(base.."hg633_rps_scope") or ""))==scope+16
  end
  return true
 end
 function d.index(dev) return tonumber((fs.readfile("/sys/class/net/"..dev.."/ifindex"))) end
 function d.wan() return require("luci.model.hg633wanlink").logical() end
 function d.connected(dev,automatic)
  if not automatic then local flags=tonumber((fs.readfile("/sys/class/net/"..dev.."/flags"))) or 0;return flags%2==1 end
  local s=fs.readfile("/tmp/hg633-routing/wan.state") or "";return s:match("^CONNECTED%s*$") or s:match("^BOUND%s*$") or s:match("^STATIC%s*$")
 end
 function d.learner_loaded() return ("\n"..(fs.readfile("/proc/modules") or "")):find("\nhi_kcfe_lrn_napt ",1,true)~=nil end
 function d.kernel_ready() return fs.readfile("/etc/hg633/sqm-kernel-ready")=="hg633-sqm-v1\n" and fs.access("/proc/sys/net/core/hg633_wan_rx_cpu0") and fs.access(tc) and fs.access("/usr/sbin/hg633-ifb") or false end
 function d.lock() return fs.mkdir(runtime.."/lock",700) end
 function d.unlock() fs.rmdir(runtime.."/lock") end
 function d.status(s,err) lan.atomic(runtime.."/status",s);lan.atomic(runtime.."/error",err or "") end
 function d.owner()
  local dev=fs.readfile(runtime.."/device");if not dev then return nil end
  assert(validdev(dev),"Invalid saved SQM device")
  return {dev=dev,index=tonumber((fs.readfile(runtime.."/index"))),ifindex=tonumber((fs.readfile(runtime.."/ifindex"))),signature=fs.readfile(runtime.."/signature")}
 end
 function d.save_owner(o)
  if not o then for _,k in ipairs({"device","index","ifindex","signature"}) do fs.unlink(runtime.."/"..k) end;return end
  -- Device is the commit marker, written last.
  lan.atomic(runtime.."/index",tostring(o.index));lan.atomic(runtime.."/ifindex",tostring(o.ifindex));lan.atomic(runtime.."/signature",o.signature);lan.atomic(runtime.."/device",o.dev)
 end
 function d.tc(cmd) return call(tc.." "..cmd) end
 function d.load_modules(c)
  local modules={"sch_htb","sch_ingress","cls_u32","act_mirred","ifb"};if c.qdisc~="pfifo" then modules[#modules+1]="sch_"..c.qdisc end
  for _,name in ipairs(modules) do
   if not fs.access("/sys/module/"..name) and not call("insmod /lib/modules/"..name..".ko") then return false end
  end
  return true
 end
 function d.available(dev) return root_free(stats(dev)) end
 function d.create_ifb() return call("/usr/sbin/hg633-ifb create") end
 function d.delete_ifb(index) assert(type(index)=="number");return call("/usr/sbin/hg633-ifb delete "..index) end
 function d.ifb_up() return call("ifconfig ifbsqm0 up") end
 function d.remove(dev,kind,handle)
  local text=stats(dev);if not text then return false end;local found=false
  for line in text:gmatch("[^\n]+") do
   if kind=="root" and line:match("^qdisc %S+ %S+ root") then
    if line:find(" "..handle.." root",1,true) then found=true
    elseif not root_free(line) then return false end
   elseif kind=="ingress" and line:match("^qdisc ingress ") then
    if line:find(" "..handle.." ",1,true) then found=true else return false end
   end
  end
  if found then return d.tc("qdisc del dev "..dev.." "..kind) end
  return true
 end
 function d.healthy(dev,c)
  local up,down=stats(dev),stats("ifbsqm0")
  local filters=sys.exec(tc.." filter show dev "..quote(dev).." parent ffff: 2>/dev/null")
  if not (up and down and up:find("qdisc htb 6331: root",1,true) and up:find("qdisc ingress ffff:",1,true) and down:find("qdisc htb 6332: root",1,true) and filters:find("ifbsqm0",1,true)) then return false end
  for i=0,(c.script=="simple.qos" and 4 or 0),2 do if not up:find("qdisc "..c.qdisc.." "..(6333+i)..":",1,true) or not down:find("qdisc "..c.qdisc.." "..(6334+i)..":",1,true) then return false end end
  return true
 end
 return d
end
function refresh() return engine(driver()).apply(read) end
function configure(c)
 local ok,err=validate(c);if not ok then return nil,err end
 local fs=require "nixio.fs";local lan=require "luci.model.hg633lan";local d=driver()
 if c.enabled=="1" and not d.kernel_ready() then return nil,"SQM needs the matching scheduler-enabled firmware first." end
 if c.enabled=="1" then require("luci.model.hg633offload").incompatible("SQM configuration enabled") end
 if c.enabled=="1" and d.learner_loaded() then return nil,"Disable and drain vendor acceleration before enabling SQM." end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then return nil,"Another network update is in progress." end
 local path=configdir.."/sqm";local previous=fs.readfile(path) or encode(defaults())
 local applied,state,why=pcall(function()
  local s,e=engine(d).apply(c,function()
   assert(fs.mkdir(configdir,700) or fs.access(configdir),"Could not create SQM config directory")
   lan.atomic(path,encode(c))
  end)
  if not s then return nil,e end
  assert(s=="ACTIVE" or s=="DISABLED" or s=="WAITING_FOR_WAN",e or s or "SQM worker busy")
  return s
 end)
 if applied and not state then fs.rmdir("/tmp/hg633-network-change.lock");return nil,why end
 if not applied then
  local restored=pcall(function() lan.atomic(path,previous) end)
  local recovered,rs=pcall(refresh)
  fs.rmdir("/tmp/hg633-network-change.lock")
  return nil,tostring(state)..((not restored or not recovered or (rs~="ACTIVE" and rs~="DISABLED" and rs~="WAITING_FOR_WAN")) and "; previous SQM state needs attention" or "; previous settings restored")
 end
 fs.rmdir("/tmp/hg633-network-change.lock");return state,why
end
function queue_refresh()
 local fs=require "nixio.fs"
 if fs.access("/usr/sbin/hg633-sqm") then require("luci.sys").call("/usr/bin/lua /usr/sbin/hg633-sqm --refresh >/tmp/hg633-sqm-refresh.log 2>&1 </dev/null &") end
end
function snapshot()
 local fs=require "nixio.fs";local d=driver();local c=read();local dev=c.interface=="auto" and d.wan() or c.interface;local sys=require "luci.sys";local devices={}
 for name in fs.dir("/sys/class/net") do if validdev(name) then devices[#devices+1]={name=name,index=d.index(name)} end end
 table.sort(devices,function(a,b) return a.name<b.name end)
 return {settings=c,devices=devices,qdiscs={{name="fq_codel",available=true},{name="sfq",available=true},{name="pfifo",available=true},{name="cake",available=false,reason="Requires a separate kernel backport"},{name="codel",available=false,reason="Standalone CoDel is not built"},{name="pie",available=false,reason="Requires a separate kernel backport"}},state=fs.readfile(runtime.."/status") or "DISABLED",error=fs.readfile(runtime.."/error") or "",device=dev,ready=d.kernel_ready(),learner_loaded=d.learner_loaded(),queues=d.kernel_ready() and sys.exec("/usr/sbin/hg633-tc -s -d qdisc show dev "..require("luci.model.hg633lan").quote(dev).." 2>/dev/null; /usr/sbin/hg633-tc -s -d qdisc show dev ifbsqm0 2>/dev/null") or ""}
end
