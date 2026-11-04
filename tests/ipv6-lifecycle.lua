local dir=assert(arg[1],"candidate directory required")
local plan=dofile(dir.."/plan.lua")
local policy=dofile(dir.."/policy.lua")
local engine=dofile(dir.."/engine.lua")
local count=0
local function check(ok,label) count=count+1;assert(ok,label) end
local saved,actions,current
actions={}
local function record(name) return function(v) actions[#actions+1]={name,v} end end
local b={read_journal=function() return saved end,
 write_journal=function(v) saved=v;actions[#actions+1]={"journal"} end,
 add=function(kind,v) check(saved[kind][v.device.." "..(v.address or v.destination)..(kind=="routes" and " "..(v.gateway or "").." "..v.metric or "")]~=nil,"intent journaled before add");actions[#actions+1]={"add",v} end,
 remove=record("remove"),firewall=record("firewall"),stop_ra=record("stop_ra"),ra=record("ra"),status=function(v)current=v end}
local e=engine.new(plan,policy,b,"pppoe-wan","br-lan")
local env={ADDRESSES="2001:db8::123/128,90,120,45,72",PREFIXES="2001:db8:100::/56,90,120,45,72",RA_ROUTES="::/0,fe80::1,60,512"}
e.reconcile(env,"bound",100,100)
check(current.state=="ROUTED","routed only with prefix and default")
check(actions[1][1]=="firewall","firewall precedes address/route assignment")
local adds,ras=0,0
for _,a in ipairs(actions) do if a[1]=="add" then adds=adds+1 elseif a[1]=="ra" then ras=ras+1 end end
check(adds==4 and ras==1,"loopback/WAN/LAN addresses, route and advertisement")
actions={};e.reconcile(env,"bound",100,105)
check(#actions==0,"timer does not renew lifetimes or replace an unchanged firewall")
actions={};e.reconcile(env,"updated",110,110)
check(current.lan.preferred==90,"new snapshot renews prefix lifetime")
local seen_ra=false
for _,a in ipairs(actions) do if a[1]=="ra" then seen_ra=true end end
check(seen_ra,"new snapshot updates advertisement")
actions={};e.reconcile(env,"bound",100,161)
check(current.state=="PREFIX_WITHOUT_DEFAULT","expired RA default withdrawn")
check(actions[#actions][1]=="journal","changed default journaled")
actions={};env.PREFIXES="2001:db8:200::/56,90,120,45,72";e.reconcile(env,"rebound",170,170)
check(actions[1][1]=="stop_ra","renumber withdraws old advertisement before deleting old address")
check(current.lan.prefix=="2001:db8:200:0:0:0:0:0/64","renumber selects new prefix")
actions={};e.reconcile(env,"unbound",170,170)
check(not current.lan and current.state=="WAITING_FOR_PREFIX","unbound removes DHCP addresses and LAN prefix")
local n=0;for _ in pairs(saved.addresses) do n=n+1 end
check(n==1 and saved.addresses['lo 0:0:0:0:0:0:0:1/128'] and next(saved.routes)~=nil,"live RA route and loopback retained independently")
actions={};e.stop(true)
check(saved.addresses['lo 0:0:0:0:0:0:0:1/128']~=nil and next(saved.routes)==nil,'DHCPv6 restart retains loopback and PPP host-local routes')
for _,a in ipairs(actions) do check(not (a[1]=='remove' and a[2]=='addresses' and a[3].device=='lo'),'restart does not delete last loopback address') end
actions={};e.stop()
check(current.state=="STOPPED" and next(saved.addresses)==nil and next(saved.routes)==nil,"stop removes only journaled resources")
check(actions[1][1]=="stop_ra","stop withdraws RA first")
-- A crash after intent is persisted but before add completes is recoverable.
saved={addresses={x={device="br-lan",address="2001:db8::1/64"}},routes={}}
actions={};e=engine.new(plan,policy,b,"pppoe-wan","br-lan");e.stop()
check(actions[2][1]=="remove","pending intent included in recovery cleanup")
saved=nil;actions={}
b.add=function() return false end
e=engine.new(plan,policy,b,"pppoe-wan","br-lan")
local ok=pcall(e.reconcile,env,"bound",200,200)
check(not ok and next(saved.addresses)==nil,"refused foreign resource does not become owned")
saved=nil;actions={};b.add=record("add")
e=engine.new(plan,policy,b,"pppoe-wan","br-lan")
e.reconcile({RA_ADDRESSES="2001:db8::123/64,90,120,0,0",RA_ROUTES="2001:db8::/64,,60,256"},"ra-updated",200,200)
check(next(saved.routes)==nil,"SLAAC connected route is not duplicated or independently owned")
saved=nil;actions={}
e=engine.new(plan,policy,b,"pppoe-wan","br-lan")
e.reconcile({PREFIXES="2001:db8:100::/56,90,120,45,72",PPP_READY="1"},"bound",300,300)
check(current.state=="ROUTED","IPv6CP point-to-point default works without ISP RA default")
local found=false;for _,r in pairs(saved.routes) do if r.destination=="0:0:0:0:0:0:0:0/0" and not r.gateway then found=true end end
check(found,"PPP fallback default is journaled, not a foreign route replacement")
e.reconcile({PREFIXES="2001:db8:100::/56,90,120,45,72",PPP_READY="0"},"updated",301,301)
check(current.state=="PREFIX_WITHOUT_DEFAULT" and next(saved.routes)==nil,"IPv6CP loss withdraws PPP fallback")
print("IPV6_LIFECYCLE_TESTS_PASSED="..count)
