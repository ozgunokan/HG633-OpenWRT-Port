module("luci.model.hg633wan",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local lan=require "luci.model.hg633lan"
local link=require "luci.model.hg633wanlink"
configdir="/etc/hg633/wan-config"
active="/tmp/hg633-wan-active"
workdir="/tmp/hg633-wan-apply"
local fields={"uplink","dsl_mode","enabled","protocol","ip","netmask","gateway","dns","vlan","username","password","service","mtu","bridge_port","bridge_tagged","bridge_vid","bridge_mgmt","bridge_mgmt_vid"}
function defaults() return {uplink="ethernet",dsl_mode="vdsl",enabled="1",protocol="dhcp",ip="",netmask="255.255.255.0",gateway="",dns="",vlan="",username="",password="",service="",mtu="1492",bridge_port="lan4",bridge_tagged="0",bridge_vid="",bridge_mgmt="0",bridge_mgmt_vid="4000"} end
function read(dir)
 local t=(lan.uci_all(dir or configdir,"network") or {}).wan;local c=defaults()
 if t then for _,k in ipairs(fields) do c[k]=t[k] or c[k] end end
 return c
end
function public(c)
 local out={};for _,k in ipairs(fields) do if k~="password" then out[k]=c[k] end end
 out.password_set=c.password~="";return out
end
local function textvalue(s,max) return type(s)=="string" and #s<=max and not s:find("[%z\1-\31\127]") end
function pppquote(s) assert(textvalue(s,256));return '"'..s:gsub('[\\"]','\\%0')..'"' end
function pppoptions(c,id)
 assert(id:match("^%x+$"))
 local out={"nodetach","noauth","hide-password","noipdefault","nodefaultroute","persist","maxfail 0","holdoff 5","novj","nodeflate","nobsdcomp", "ipcp-accept-local","ipcp-accept-remote",
 "lcp-echo-interval 5","lcp-echo-failure 5","ifname pppoe-wan","linkname hg633-wan","mtu "..c.mtu,"mru "..c.mtu,
 "plugin /usr/lib/pppd/2.4.4/rp-pppoe.so","nic-"..link.lower(c),"user "..pppquote(c.username),"password "..pppquote(c.password),
 "ipparam hg633-"..id,"ip-up-script /usr/share/hg633-routing/ppp-up.sh","ip-down-script /usr/share/hg633-routing/ppp-down.sh","logfile /tmp/hg633-routing/wan-ppp.log"}
 if c.dns=="" then out[#out+1]="usepeerdns" end
 if c.service~="" then out[#out+1]="rp_pppoe_service "..pppquote(c.service) end
 return table.concat(out,"\n").."\n"
end
function state(s) if s then lan.atomic(workdir.."/state",s) end;return fs.readfile(workdir.."/state") or "IDLE" end
local function validhost(s)
 local n=lan.ipnum(s)
 return n and n>=16777216 and n<3758096384 and math.floor(n/16777216)~=127
end
function subnet(ip,mask)
 local n,m=lan.ipnum(ip),lan.ipnum(mask);if not n or not m then return nil end
 for prefix=1,30 do local size=2^(32-prefix);if m==4294967296-size then local base=math.floor(n/size)*size;return base,base+size-1,prefix end end
end
function runtime_subnet(ip,mask)
 if mask=="255.255.255.255" then local n=lan.ipnum(ip);return n,n,32 end
 return subnet(ip,mask)
end
function overlap(ip,mask)
 local base,last=runtime_subnet(ip,mask);if not base then return true end
 local lc=lan.read();local lb,ll=lan.subnet(lc)
 return base<=3232235775 and last>=3232235520 or (lb and base<=ll and last>=lb) or false
end
function dnslist(text)
 local list={}
 if type(text)~="string" or #text>64 or not text:match("^[%d%. ]*$") then return nil end
 for s in text:gmatch("[^ ]+") do if not validhost(s) then return nil end;list[#list+1]=s;if #list>3 then return nil end end
 return list
end
function leasevalid(ip,mask,gateway)
 local base,last=subnet(ip,mask);local n=lan.ipnum(ip)
 if not validhost(ip) or not base or n<=base or n>=last or overlap(ip,mask) then return nil,"WAN address/subnet is invalid or overlaps LAN/management." end
 if gateway~="" then local g=lan.ipnum(gateway);if not validhost(gateway) or g<=base or g>=last or g==n then return nil,"Gateway must be another host in the WAN subnet." end end
 return true
end
function validate(c)
 if c.uplink==nil then c.uplink="ethernet" end;if c.dsl_mode==nil then c.dsl_mode="vdsl" end
 for _,k in ipairs({"bridge_port","bridge_tagged","bridge_vid","bridge_mgmt","bridge_mgmt_vid"})do if c[k]==nil then c[k]=defaults()[k]end end
 local bv,be=require("luci.model.hg633wanbridge").validate(c);if not bv then return nil,be end
 if c.protocol=="bridge"then local ok,d=pcall(require,"luci.model.hg633dslwan");if not ok or not d.bridge_supported then return nil,"Update the matching DSL component before selecting bridge mode."end end
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing WAN field." end end
 if c.uplink~="ethernet" and c.uplink~="dsl" then return nil,"Choose Ethernet or DSL uplink." end
 if c.dsl_mode~="vdsl" then return nil,"This build qualifies VDSL/PTM only; ADSL is not enabled." end
 if c.uplink=="dsl" and c.protocol~="pppoe" and c.protocol~="bridge" then return nil,"DSL requires PPPoE or bridge mode." end
 if c.enabled~="0" and c.enabled~="1" then return nil,"Invalid WAN state." end
 if c.protocol~="dhcp" and c.protocol~="static" and c.protocol~="pppoe" and c.protocol~="bridge" then return nil,"Choose DHCP, static IPv4, PPPoE or DSL bridge." end
 if c.vlan~="" and (not c.vlan:match("^%d+$") or tostring(tonumber(c.vlan))~=c.vlan or tonumber(c.vlan)<1 or tonumber(c.vlan)>4094) then return nil,"VLAN ID must be 1 to 4094, or empty for untagged." end
 if not textvalue(c.username,128) or not textvalue(c.password,256) or not textvalue(c.service,64) then return nil,"PPP account/service fields contain unsupported control characters or are too long." end
 if not c.mtu:match("^%d+$") or tostring(tonumber(c.mtu))~=c.mtu or tonumber(c.mtu)<1280 or tonumber(c.mtu)>1492 then return nil,"PPPoE MTU must be 1280 to 1492." end
 if c.enabled=="1" and c.protocol=="pppoe" and (c.username=="" or c.password=="") then return nil,"Enter the PPPoE username and password." end
 if not dnslist(c.dns) then return nil,"Enter up to three valid DNS addresses separated by spaces, or leave empty for automatic WAN DNS." end
 if c.ip~="" and not validhost(c.ip) then return nil,"Invalid WAN address." end
 if c.gateway~="" and not validhost(c.gateway) then return nil,"Invalid gateway address." end
 if not subnet("1.1.1.1",c.netmask) then return nil,"Use a contiguous IPv4 netmask (/1 to /30)." end
 if c.enabled=="1" and c.protocol=="static" then return leasevalid(c.ip,c.netmask,c.gateway) end
 return true
end
function write(path,c)
 assert(validate(c));local out={"config wan 'wan'"}
 for _,k in ipairs(fields) do out[#out+1]="\toption "..k.." "..lan.quote(c[k]) end
 lan.atomic(path,table.concat(out,"\n").."\n")
end
local function run(cmd) assert(sys.call(cmd)==0,"WAN operation failed") end
-- With a DSL uplink the Ethernet WAN jack (LAN1, eth0.2, CFE port 8) joins
-- br-lan. Like hg633-lan3-start for port 10, a port-8 CPU rule for the bridge
-- MAC is owned under /tmp/hg633-lan1; an Ethernet uplink detaches it again.
local lan1dir="/tmp/hg633-lan1"
local function lan1cfe(args)
 local out=sys.exec("/v/hc /v/cli/"..args.." 2>&1")
 assert(not out:find("ERROR CODE",1,true) and not out:find("invalid filepath",1,true),"LAN1 CFE command failed")
 return out
end
local function brmac() return (fs.readfile("/sys/class/net/br-lan/address") or ""):gsub("%s","") end
function lan1_detach()
 if not fs.access(lan1dir.."/fid") then assert(not fs.access("/sys/class/net/eth0.2/brport"),"WAN is still bridged");return end
 if fs.access("/sys/class/net/br-lan/brif/eth0.2") then run("/usr/sbin/brctl delif br-lan eth0.2") end
 run("ifconfig eth0.2 0.0.0.0 up")
 local fid=tonumber(fs.readfile(lan1dir.."/fid") or "")
 if fid then lan1cfe("hg633/local_cpu_delete -v fid "..fid) end
 fs.unlink(lan1dir.."/joined");fs.unlink(lan1dir.."/fid")
end
function lan1_attach()
 if fs.access(lan1dir.."/joined") then assert(fs.access("/sys/class/net/br-lan/brif/eth0.2"),"LAN1 bridge membership lost");return end
 assert(not fs.access("/sys/class/net/eth0.2/brport") and not fs.access(lan1dir.."/fid"),"LAN1 is owned by another configuration")
 -- Remove a leftover Ethernet WAN VLAN child before eth0.2 becomes a bridge port.
 local owned=(fs.readfile("/tmp/hg633-wan-owned-vlan") or ""):gsub("%s","")
 if owned:match("^eth0%.2%.%d+$") then
  if fs.access("/sys/class/net/"..owned) then
   run("ifconfig "..owned.." down")
   if fs.access("/proc/net/vlan/"..owned) then run("vconfig rem "..owned) else lan1cfe("api/intf/delete -v ifname "..owned) end
  end
  fs.unlink("/tmp/hg633-wan-owned-vlan");fs.unlink("/tmp/hg633-wan-vlan-kind")
 end
 local mac=brmac();assert(mac:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$"),"LAN bridge MAC unavailable")
 fs.mkdir(lan1dir,700)
 -- eth0.2's lower MAC must not replace the live bridge/next-hop MAC.
 run("ifconfig br-lan hw ether "..mac)
 local out=lan1cfe("hg633/local_cpu_set -v mask 9 igr 256 dmac "..mac.." fwd 1 priority 7 srvc_name normal")
 local fid=tonumber(out:match("alias%(fid%s*%)%s*=%s*(%x+)") or "",16)
 assert(fid and fid>=2 and fid<=383,"LAN1 flow id invalid")
 lan.atomic(lan1dir.."/fid",tostring(fid))
 local ok,err=pcall(function()
  run("ifconfig eth0.2 0.0.0.0 up");run("/usr/sbin/brctl addif br-lan eth0.2")
  assert(brmac()==mac,"LAN bridge MAC changed")
 end)
 if not ok then pcall(lan1_detach);error(err,0) end
 lan.atomic(lan1dir.."/joined","1")
end
local function uptime() return tonumber(sys.exec("cut -d. -f1 /proc/uptime")) or 0 end
local function cmdline(pid) return fs.readfile("/proc/"..pid.."/cmdline") or "" end
local function owned(pid)
 local s=cmdline(pid)
 return (s:find("udhcpc",1,true) and s:find("/usr/share/hg633-routing/wan-renew.sh",1,true)) or (s:find("pppd",1,true) and s:find("file\0/tmp/hg633-routing/ppp.options\0",1,true))
end
local function stopclient()
 local pids={}
 for p in fs.dir("/proc") do if p:match("^%d+$") and owned(p) then pids[#pids+1]=p;sys.call("kill "..p) end end
 if #pids>0 then require("nixio").nanosleep(1,0);for _,p in ipairs(pids) do if owned(p) then run("kill -9 "..p) end end end
 fs.unlink("/tmp/hg633-routing/wan.started.pid");fs.unlink("/tmp/hg633-routing/wan-dhcp.pid")
end
local function clearroutes(dev)
 dev=dev or link.logical();assert(link.valid(dev))
 for i=1,16 do
  local found=false;local wanted=dev
  for line in (fs.readfile("/proc/net/route") or ""):gmatch("[^\n]+") do local dev,dst=line:match("^(%S+)%s+(%x+)");if dev==wanted and dst=="00000000" then found=true end end
  if not found then return end
  run("route del default dev "..dev)
 end
 error("Too many WAN routes")
end
local function resolver(list)
 if fs.access("/usr/lib/lua/luci/model/hg633doh.lua") then return require("luci.model.hg633doh").wan_resolver(list) end
 local out={};for _,ip in ipairs(list) do out[#out+1]="nameserver "..ip end
 lan.atomic("/etc/resolv.conf",#out>0 and table.concat(out,"\n").."\n" or "");fs.chmod("/etc/resolv.conf",644)
end
local function sqm_refresh()
 if fs.access("/usr/sbin/hg633-sqm") then require("luci.model.hg633sqm").queue_refresh() end
end
local function firewall_refresh()
 if fs.access("/usr/sbin/hg633-firewall-apply") then require("luci.model.hg633firewall").queue_refresh() end
 sqm_refresh()
end
local function lease(ip,mask,gateway,dns,seconds,mode)
 assert(leasevalid(ip,mask,gateway))
 local dev=link.logical();local before=sys.exec("ifconfig "..dev):match("inet addr:([%d%.]+)")
 clearroutes();run("ifconfig "..dev.." "..ip.." netmask "..mask.." up")
 if gateway~="" then run("route add default gw "..gateway.." dev "..dev) end
 resolver(dns)
 lan.atomic("/tmp/hg633-routing/wan.lease","ip="..ip.."\nsubnet="..mask.."\ngateway="..gateway.."\ndns="..table.concat(dns," ").."\nlease="..seconds.."\n")
 if before~=ip or not fs.access("/tmp/hg633-routing/wan-up-since") then lan.atomic("/tmp/hg633-routing/wan-up-since",tostring(uptime())) end
 lan.atomic("/tmp/hg633-routing/wan.state",mode.."\n");firewall_refresh()
end
function event(action)
 local id=fs.readfile(active.."/runid")
 if not id or os.getenv("HG633_WAN_RUN")~=id or os.getenv("interface")~=link.logical() then print("IGNORED_STALE_OR_FOREIGN_WAN_EVENT");return end
 local c=read(active);assert(validate(c))
 if c.enabled~="1" or c.protocol~="dhcp" then return end
 require("luci.model.hg633offload").before_change("DHCP lease event")
 if action=="deconfig" then
  clearroutes();run("ifconfig "..link.logical().." 0.0.0.0 up");fs.unlink("/tmp/hg633-routing/wan.lease");fs.unlink("/tmp/hg633-routing/wan-up-since");resolver(dnslist(c.dns));lan.atomic("/tmp/hg633-routing/wan.state","WAITING_FOR_LEASE\n");firewall_refresh()
 elseif action=="bound" or action=="renew" then
  local ip=os.getenv("ip") or "";local mask=os.getenv("subnet") or "";local gateway=""
  for s in (os.getenv("router") or ""):gmatch("%S+") do if validhost(s) then gateway=s;break end end
  local valid,err=leasevalid(ip,mask,gateway);if not valid then print("HG633_WAN_LEASE_REJECTED: "..err);return end
  local dns=dnslist(c.dns);if #dns==0 then dns=dnslist(os.getenv("dns") or "");if not dns then print("HG633_WAN_DNS_REJECTED");return end end
  local duration=tonumber(os.getenv("lease") or "") or 0
  if duration<60 or duration>2147483647 then print("HG633_WAN_LEASE_DURATION_REJECTED");return end
  lease(ip,mask,gateway,dns,tostring(math.floor(duration)),"BOUND")
  print("HG633_WAN_"..action:upper().." "..ip.." lease="..duration)
 end
end
local function firewall_sync()
 if not fs.access("/usr/sbin/hg633-firewall-apply") then return end
 for i=1,20 do if not fs.access("/tmp/hg633-firewall-kernel.lock") then break end;require("nixio").nanosleep(0,100000000) end
 local fw=require("luci.model.hg633firewall");fw.program(fw.read(fs.access(fw.active.."/firewall") and fw.active or nil))
 sqm_refresh()
end
function ppp_event(action)
 local id=fs.readfile(active.."/runid");local c=read(active)
 if not id or os.getenv("HG633_PPP_PARAM")~="hg633-"..id or os.getenv("HG633_PPP_IFACE")~="pppoe-wan" or c.protocol~="pppoe" or c.enabled~="1" then print("IGNORED_STALE_OR_FOREIGN_PPP_EVENT");return end
 require("luci.model.hg633offload").before_change("PPP session event")
 if action=="down" then
  clearroutes("pppoe-wan");fs.unlink("/tmp/hg633-routing/wan.lease");fs.unlink("/tmp/hg633-routing/wan-up-since");resolver(dnslist(c.dns));lan.atomic("/tmp/hg633-routing/wan.state","CONNECTING\n");firewall_sync();return
 end
 assert(action=="up","Unknown PPP event")
 local ip=os.getenv("HG633_PPP_LOCAL") or "";local peer=os.getenv("HG633_PPP_REMOTE") or ""
 assert(validhost(ip) and validhost(peer) and ip~=peer and not overlap(ip,"255.255.255.255") and not overlap(peer,"255.255.255.255"),"PPP local/peer address invalid or overlaps local networks")
 local actual=sys.exec("ifconfig pppoe-wan"):match("inet addr:([%d%.]+)");assert(actual==ip,"PPP kernel address does not match event")
 local dns=dnslist(c.dns);if #dns==0 then dns=assert(dnslist(table.concat({os.getenv("DNS1") or "",os.getenv("DNS2") or ""}," ")),"Invalid PPP DNS") end
 clearroutes("pppoe-wan");run("route add default dev pppoe-wan");resolver(dns)
 lan.atomic("/tmp/hg633-routing/wan.lease","ip="..ip.."\nsubnet=255.255.255.255\ngateway="..peer.."\ndns="..table.concat(dns," ").."\nlease=0\n")
 lan.atomic("/tmp/hg633-routing/wan-up-since",tostring(uptime()));lan.atomic("/tmp/hg633-routing/wan.state","CONNECTED\n");firewall_sync();print("HG633_PPPOE_CONNECTED")
end
-- opts.retrain: resynchronize the DSL line (Interfaces > Restart). Switching
-- between DSL bridge and PPPoE always resynchronizes.
function program(c,opts)
 require('luci.model.hg633offload').before_change('WAN settings changed')
 assert(validate(c))
 local prev=fs.access(active.."/network") and read(active) or nil
 local retrain=c.uplink=="dsl" and c.enabled=="1" and ((opts and opts.retrain) or (prev and prev.uplink=="dsl" and prev.enabled=="1" and (prev.protocol=="bridge")~=(c.protocol=="bridge"))) or false
 assert(lan.recovery_ready(),"Recovery address is unavailable")
 if c.uplink~="dsl" then lan1_detach() end
 -- Load and validate capabilities before disturbing the current protocol.
 link.ensure(c)
 if c.protocol=="bridge" and c.enabled=="1" then require("luci.model.hg633wanbridge").preflight(c)end
 fs.mkdir(active,700);local id=sys.uniqueid(16);local olddev=link.logical()
 if c.enabled=="1" and c.protocol=="pppoe" then
  lan.atomic("/tmp/hg633-routing/ppp.check",pppoptions(c,id):gsub("nic%-eth0%.2%.%d+","nic-eth0.2"):gsub("nic%-dsl_wan%.%d+","nic-eth0.2"):gsub("nic%-dsl_wan","nic-eth0.2"))
  local checked=sys.call("/usr/sbin/pppd file /tmp/hg633-routing/ppp.check dryrun >/dev/null 2>&1")==0
  fs.unlink("/tmp/hg633-routing/ppp.check");assert(checked,"PPPoE option validation failed")
 end
 lan.atomic(active.."/runid",id);stopclient();clearroutes(olddev)
 require("luci.model.hg633wanbridge").stop()
 run("ifconfig eth0.2 0.0.0.0 up")
 if c.uplink=="dsl" then lan1_attach() end
 if c.uplink=="dsl" and c.enabled=="1" then require("luci.model.hg633dslwan").switch_vlan(c) end
 if c.uplink=="dsl" and c.enabled=="1" and not require("luci.model.hg633dslwan").ready(c) then
  -- DSL training can take minutes or the line may be unplugged. Keep these
  -- settings active now; a background watcher finishes once DSL is ShowTime.
  fs.unlink("/tmp/hg633-routing/wan.lease");fs.unlink("/tmp/hg633-routing/wan-up-since")
  write(active.."/network",c);resolver(dnslist(c.dns));firewall_sync()
  lan.atomic("/tmp/hg633-routing/wan.state","WAITING_FOR_DSL\n")
  run("lua /usr/sbin/hg633-wan-apply --dsl-watch "..id.." >/tmp/hg633-dsl-wan-watch.log 2>&1 </dev/null &")
  return
 end
 if retrain then require("luci.model.hg633dslwan").line_reset() end
 local lower=link.configure(c);link.capture(c.uplink~="dsl" and c.enabled=="1" and c.protocol=="pppoe")
 fs.unlink("/tmp/hg633-routing/wan.lease");fs.unlink("/tmp/hg633-routing/wan-up-since")
 write(active.."/network",c);resolver(dnslist(c.dns))
 if c.enabled=="1"and c.protocol=="bridge"then require("luci.model.hg633wanbridge").start(c,lower)end
 firewall_sync()
 if c.enabled=="0" then lan.atomic("/tmp/hg633-routing/wan.state","STOPPED\n");return end
 if c.protocol=="bridge"then lan.atomic("/tmp/hg633-routing/wan.state","BRIDGED\n");sqm_refresh();return
 elseif c.protocol=="static" then lease(c.ip,c.netmask,c.gateway,dnslist(c.dns),"0","STATIC")
 elseif c.protocol=="pppoe" then
  assert(not fs.access("/sys/class/net/pppoe-wan"),"PPP interface still owned by another process")
  lan.atomic("/tmp/hg633-routing/wan.state","CONNECTING\n");lan.atomic("/tmp/hg633-routing/ppp.options",pppoptions(c,id));lan.atomic("/tmp/hg633-routing/wan-ppp.log","");lan.atomic("/tmp/hg633-routing/ppp-supervisor.log","")
  run("/usr/sbin/pppd file /tmp/hg633-routing/ppp.options >/tmp/hg633-routing/ppp-supervisor.log 2>&1 </dev/null & echo $! >/tmp/hg633-routing/wan.started.pid")
 else
  lan.atomic("/tmp/hg633-routing/wan.state","WAITING_FOR_LEASE\n")
  run("HG633_WAN_RUN="..id.." /bin/busybox udhcpc -f -i "..lower.." -p /tmp/hg633-routing/wan-dhcp.pid -s /usr/share/hg633-routing/wan-renew.sh >/tmp/hg633-routing/wan-dhcp.log 2>&1 </dev/null & echo $! >/tmp/hg633-routing/wan.started.pid")
 end
 if c.protocol~="static" then
  require("nixio").nanosleep(1,0)
  local p=(fs.readfile("/tmp/hg633-routing/wan.started.pid") or ""):match("^%d+");assert(p and owned(p),"WAN client did not start")
  if c.protocol=="pppoe" then run("lua /usr/sbin/hg633-wan-apply --ppp-watch "..id.." "..p.." >/dev/null 2>&1 </dev/null &") end
 end
end

function dsl_watch(id)
 assert(id:match("^%x+$"))
 local dsl=require("luci.model.hg633dslwan")
 local function alive() return fs.readfile(active.."/runid")==id end
 while alive() do
  local c=read(active)
  local ok,err=pcall(dsl.prepare,c,alive)
  if ok and alive() then
   local done,why=pcall(program,c)
   if done then return end
   print(tostring(why));lan.atomic("/tmp/hg633-routing/wan.state","FAILED\n");return
  end
  if not alive() then return end
  print(tostring(err));lan.atomic("/tmp/hg633-routing/wan.state","WAITING_FOR_DSL\n")
  require("nixio").nanosleep(10,0)
 end
end

function ppp_watch(id,pid)
 assert(id:match("^%x+$") and pid:match("^%d+$"))
 while fs.readfile(active.."/runid")==id and owned(pid) do
  for _,p in ipairs({"/tmp/hg633-routing/wan-ppp.log","/tmp/hg633-routing/ppp-supervisor.log"}) do
   local st=fs.stat(p);if st and st.size>65536 then local f=io.open(p,"w");if f then f:write("[earlier PPP messages rotated]\n");f:close() end end
  end
  require("nixio").nanosleep(5,0)
 end
 if fs.readfile(active.."/runid")==id then
  clearroutes("pppoe-wan");fs.unlink("/tmp/hg633-routing/wan.lease");fs.unlink("/tmp/hg633-routing/wan-up-since");resolver(dnslist(read(active).dns));lan.atomic("/tmp/hg633-routing/wan.state","FAILED\n");firewall_refresh()
 end
end
