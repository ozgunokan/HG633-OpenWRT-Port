local p=dofile(assert(arg[1],"plan.lua path required"))
local count=0
local function check(ok,label) count=count+1;assert(ok,label) end
for _,s in ipairs({"::","::1","fe80::1234","2001:db8:0:0:0:0:0:1","ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"}) do
 check(p.address(s)~=nil,"valid address "..s)
end
for _,s in ipairs({"1::2::3","1:::2","1:2:3","1:2:3:4:5:6:7:8:9","::ffff:192.0.2.1","::1;reboot","fe80::1%br-lan","g::1",":1:2:3:4:5:6:7","1:2:3:4:5:6:7:","10000::"}) do
 check(p.address(s)==nil,"invalid address "..s)
end
local env={ADDRESSES="2001:db8::123/128,90,120,45,72",PREFIXES="2001:db8:100::/56,90,120,45,72",
 RA_ROUTES="::/0,fe80::1,60,512 2001:db8::/64,,30,256",
 RDNSS="2001:4860:4860::8888",RA_DNS="2001:4860:4860::8888 2606:4700:4700::1111"}
local x=p.snapshot(env,"bound",100,110)
check(x.addresses[1].preferred==80 and x.addresses[1].valid==110,"remaining IA_NA lifetime")
check(x.lan.prefix=="2001:db8:100:0:0:0:0:0/64" and x.lan.address=="2001:db8:100:0:0:0:0:1/64","LAN /64 and address")
check(x.routes[1].valid==50 and x.routes[2].gateway==nil,"RA default and onlink route")
check(#x.dns==2,"DNS duplicate removed")
x=p.snapshot(env,"bound",100,220)
check(#x.addresses==0 and #x.routes==0 and not x.lan,"expiry never extends on replay")
x=p.snapshot(env,"unbound",100,110)
check(#x.addresses==0 and not x.lan and #x.routes==2,"unbound withdraws DHCP state, retains live RA")
x=p.snapshot(env,"stopped",100,110)
check(#x.addresses==0 and #x.routes==0 and #x.dns==0 and not x.lan,"stopped withdraws all state")
local function pd(value) return p.snapshot({PREFIXES=value},"bound",100,100).lan end
check(pd("2001:db8:100::/64,10,20,5,8").prefix=="2001:db8:100:0:0:0:0:0/64","/64 delegation")
check(not pd("2001:db8:100::/65,10,20,5,8"),"/65 cannot advertise SLAAC")
check(not pd("2001:db8:100::1/56,10,20,5,8"),"reject noncanonical PD")
check(not pd("2001:db8:100::/56,21,20,5,8"),"preferred cannot exceed valid")
check(not pd("fe80::/56,10,20,5,8"),"reject link-local PD")
check(not pd("ff00::/56,10,20,5,8"),"reject multicast PD")
check(pd("2001:db8:100::/56,10,20,5,8,excluded=2001:db8:100::/64").prefix=="2001:db8:100:1:0:0:0:0/64","skip excluded /64")
check(pd("2001:db8:100::/56,10,20,5,8,excluded=2001:db8:100::/60").prefix=="2001:db8:100:10:0:0:0:0/64","skip excluded /60")
check(pd("2001:db8:100::/56,10,20,5,8,excluded=2001:db8:100:0:1234::/80").prefix=="2001:db8:100:1:0:0:0:0/64","skip whole /64 overlapping excluded /80")
check(not pd("2001:db8:100::/64,10,20,5,8,excluded=2001:db8:100:0:1234::/80"),"no usable SLAAC subnet after exclusion")
check(not pd("2001:db8:100::/56,10,20,5,8,excluded=2001:db8:200::/64"),"reject exclusion outside PD")
check(pd("2001:db8:100::/56,4294967295,4294967295,5,8").valid==4294967295,"infinite lifetime")
x=p.snapshot({RA_ROUTES="::/0,2001:db8::1,60,512 ::/0,fe80::1,60,abc ::/0,fe80::1,60,512;reboot"},"ra-updated",100,100)
check(#x.routes==0,"reject invalid gateways, metrics and injection")
local ok=pcall(p.snapshot,env,"unknown",100,100)
check(not ok,"reject unknown event")
ok=pcall(p.snapshot,env,"bound",101,100)
check(not ok,"reject reversed monotonic time")
print("IPV6_PLAN_TESTS_PASSED="..count)
if arg[2] then
 local policy=dofile(arg[2])
 local snapshot=p.snapshot(env,"bound",100,110)
 local rules=policy.firewall("pppoe-wan","br-lan",snapshot)
 check(rules:find(":INPUT DROP",1,true) and rules:find(":FORWARD DROP",1,true),"deny unsolicited WAN traffic")
 check(rules:find("--hl-eq 255",1,true) and not rules:find("--hl-eq abc",1,true),"numeric ND hop limit")
 check(rules:find("-s "..snapshot.lan.prefix.." -j HG633_V6_OUT",1,true),"forward only delegated LAN source")
 check(not rules:find("*nat",1,true),"no NAT6")
 check(not pcall(policy.firewall,"pppoe-wan;reboot","br-lan",snapshot),"reject interface injection")
 local cfg=policy.radvd("br-lan",snapshot,false)
 check(cfg:find("AdvDefaultLifetime 0;",1,true) and cfg:find("DecrementLifetimes on;",1,true),"no default without WAN route; prefix ages")
 check(policy.radvd("br-lan",snapshot,true):find("AdvDefaultLifetime 90;",1,true),"default with route")
 print("IPV6_PLAN_AND_POLICY_TESTS_PASSED="..count)
end
