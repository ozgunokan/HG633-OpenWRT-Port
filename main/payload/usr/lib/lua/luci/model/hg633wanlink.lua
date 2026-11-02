module("luci.model.hg633wanlink",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local function q(s) return "'"..s:gsub("'","'\\''").."'" end
local function run(s) assert(sys.call(s)==0,"WAN link operation failed") end
local function atomic(p,s)
 local f=assert(require("nixio").open(p..".new","w",600));assert(f:writeall(s));f:close();assert(fs.rename(p..".new",p))
end
function valid(dev)
 if dev=="eth0.2" or dev=="dsl_wan" or dev=="pppoe-wan" or dev=="br-dsl" then return true end
 local v=type(dev)=="string" and (dev:match("^eth0%.2%.(%d+)$") or dev:match("^dsl_wan%.(%d+)$"))
 return v and tostring(tonumber(v))==v and tonumber(v)>=1 and tonumber(v)<=4094 or false
end
function lower(c) local p=c.uplink=="dsl" and "dsl_wan" or "eth0.2";return c.vlan and c.vlan~="" and p.."."..c.vlan or p end
function logical(c) if c and c.protocol=="bridge"then return "br-dsl"end;if c then return c.protocol=="pppoe" and "pppoe-wan" or lower(c) end;local d=fs.readfile("/tmp/hg633-wan-l3dev");return valid(d) and d or "eth0.2" end
function devices()
 local out,seen={},{}
 local function add(d) if valid(d) and not seen[d] then out[#out+1]=d;seen[d]=true end end
 add("eth0.2");add(fs.readfile("/tmp/hg633-wan-lowerdev"));add(logical())
 return out
end
function address() return sys.exec("ifconfig "..q(logical()).." 2>/dev/null"):match("inet addr:([%d%.]+)") or "" end
function capabilities()
 return {pppoe=fs.access("/usr/sbin/pppd") and fs.access("/usr/lib/pppd/2.4.4/rp-pppoe.so") and fs.access("/lib/modules/hg633_pppox.ko") and fs.access("/lib/modules/hg633_pppoe.ko") or false,
  vlan=fs.access("/lib/modules/hg633_8021q.ko") or false,dsl=fs.access("/usr/share/hg633-dsl-runtime/prepare.sh") and true or false}
end
local function load(name,path)
 local modules="\n"..(fs.readfile("/proc/modules") or "");if not modules:find("\n"..name.." ",1,true) then run("insmod "..path) end
end
function ensure(c)
 if c.uplink=="dsl" and c.enabled=="1" then require("luci.model.hg633dslwan").ensure(c) end
 local caps=capabilities()
 if c.protocol=="pppoe" then
  assert(caps.pppoe,"PPPoE modules are missing")
  load("pppox","/lib/modules/hg633_pppox.ko");load("pppoe","/lib/modules/hg633_pppoe.ko")
  assert(fs.access("/proc/net/pppoe"),"PPPoE socket support did not register")
  if not fs.access("/dev/ppp") then run("mknod /dev/ppp c 108 0") end
 end
 if c.vlan~="" then
  assert(fs.access("/v/cli/api/intf/add") and fs.access("/v/cli/api/intf/delete"),"CFE VLAN command definitions are missing")
 end
end
local function cfe(command)
 local out=sys.exec("/v/hc "..command)
 assert(not out:find("ERROR CODE",1,true),"CFE VLAN operation failed")
end
local function waitdev(dev,present)
 for i=1,50 do
  if (fs.access("/sys/class/net/"..dev) and true or false)==present then return true end
  require("nixio").nanosleep(0,100000000)
 end
 return false
end
function configure(c)
 require('luci.model.hg633offload').before_change('WAN VLAN/device changed')
 if c.uplink=="dsl" then
  local want=lower(c)
  if c.enabled=="1" then want=require("luci.model.hg633dslwan").prepare(c) else require("luci.model.hg633dslwan").pause() end
  atomic("/tmp/hg633-wan-lowerdev",want);atomic("/tmp/hg633-wan-l3dev",logical(c));return want
 end
 if fs.access("/tmp/hg633-dsl-wan/state.json") then require("luci.model.hg633dslwan").pause() end
 local want=lower(c);local owned=fs.readfile("/tmp/hg633-wan-owned-vlan")
 -- CFE strips incoming VLAN headers before delivering to Linux. A software
 -- 8021q child therefore misses PADO/session replies. Use the stock CFE child
 -- mapping: bit 2 matches VID; native TX supplies the configured VLAN tag.
 local software=owned and fs.access("/proc/net/vlan/"..owned)
 if owned and valid(owned) and owned~="eth0.2" and owned~="pppoe-wan" and (owned~=want or software) then
  if fs.access("/sys/class/net/"..owned) then
   run("ifconfig "..owned.." down")
   if software then run("vconfig rem "..owned)
   else cfe("/v/cli/api/intf/delete -v ifname "..owned) end
   assert(waitdev(owned,false),"Old WAN VLAN was not removed")
  end
  fs.unlink("/tmp/hg633-wan-owned-vlan");fs.unlink("/tmp/hg633-wan-vlan-kind");owned=nil
 end
 if want~="eth0.2" then
  local mac=(fs.readfile("/sys/class/net/eth0.2/address") or ""):gsub("%s","")
  assert(mac:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$"),"Invalid WAN parent MAC")
  if fs.access("/sys/class/net/"..want) then assert(owned==want,"VLAN interface already exists outside HG633 WAN ownership")
  else
   cfe("/v/cli/api/intf/add -v fatherifname eth0.2 ifname "..want.." mapmode 4 matchmode 0 vid "..c.vlan.." dmac "..mac.." pri 0 allocwanid 1")
   assert(waitdev(want,true),"CFE VLAN interface did not register")
   atomic("/tmp/hg633-wan-owned-vlan",want)
   atomic("/tmp/hg633-wan-vlan-kind","cfe")
  end
  assert(not fs.access("/proc/net/vlan/"..want) and fs.readfile("/tmp/hg633-wan-vlan-kind")=="cfe","WAN VLAN is not owned by CFE")
  -- Preserve the parent MAC covered by the proven CPU delivery rule. CFE's
  -- automatically allocated child MAC otherwise only receives special packets.
  if (fs.readfile("/sys/class/net/"..want.."/address") or ""):gsub("%s","")~=mac then
   run("ifconfig "..want.." down");run("ifconfig "..want.." hw ether "..mac)
  end
  assert((fs.readfile("/sys/class/net/"..want.."/address") or ""):gsub("%s","")==mac,"WAN VLAN MAC mismatch")
  run("ifconfig "..want.." 0.0.0.0 up")
 end
 atomic("/tmp/hg633-wan-lowerdev",want);atomic("/tmp/hg633-wan-l3dev",logical(c))
 return want
end

-- Protocol IDs are from the stock g_special_pkt_sta array: LCP 32, IPCP 33,
-- CHAP 34, PAP 35, IPv6CP 36, PPPoE discovery 40. Restrict changes to WAN port 8.
local capture_fields={"smac_chk_en","sip_chk_en","vlan_chk_en","car_en","fwd_act"}
local function capture_read(id)
 local out=sys.exec("/v/hc /v/cli/debug/sdk/sd56xx/level_0/special_pkt/get_act -v port 8 protoid "..id)
 assert(not out:find("ERROR CODE",1,true),"Could not read PPP capture action")
 local vals={};for _,k in ipairs(capture_fields) do local v=out:match("alias%("..k.."%s*%)%s*=%s*(%x+)");local n=v and tonumber(v,16);assert(n and n>=0 and n<=(k=="fwd_act" and 3 or 1),"PPP capture readback invalid");vals[#vals+1]=n end
 return vals
end
function capture(on)
 run("mkdir -p /tmp/hg633-ppp-capture")
 for _,id in ipairs({32,33,34,35,36,40}) do
  local path="/tmp/hg633-ppp-capture/"..id;local old=fs.readfile(path)
  if on and not old then local v=capture_read(id);old=table.concat(v," ");atomic(path,old) end
  if old then
   local vals={};for v in old:gmatch("%d+") do vals[#vals+1]=tonumber(v) end;assert(#vals==5)
   if on then vals={0,0,0,0,1} end
   local cmd="/v/hc /v/cli/debug/sdk/sd56xx/level_0/special_pkt/set_act -v port 8 protoid "..id
   for i,k in ipairs(capture_fields) do assert(vals[i]>=0 and vals[i]<=(i==5 and 3 or 1));cmd=cmd.." "..k.." "..vals[i] end
   local out=sys.exec(cmd);assert(not out:find("ERROR CODE",1,true),"PPP capture configuration failed")
   local got=capture_read(id);for i=1,5 do assert(got[i]==vals[i],"PPP capture action did not match") end
  end
 end
end
