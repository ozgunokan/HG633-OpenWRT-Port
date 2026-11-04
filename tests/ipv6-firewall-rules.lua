assert(loadfile(arg[1]))()
local f=require'luci.model.hg633firewall';local c=f.defaults();local lan={ip='192.168.50.1',netmask='255.255.255.0'}
local n=0;local function check(v,s)assert(v,s);n=n+1 end
local function rule(family,proto,dir,src,dst)return {family=family,enabled='1',name='fixture',direction=dir,proto=proto,source=src or '',destination=dst or '',port=proto=='tcp' and '8443' or '',action='DROP'}end
c.rules={rule('ipv6','tcp','lan_wan','2001:db8::/64','2001:db8:1::1')};check(f.validate(c,lan),'IPv6 rule validation')
local out=f.compile_ipv6(c);check(#out.outbound==1 and out.outbound[1]:find('2001:db8:',1,true),'IPv6 compilation')
local _,v4=f.compile(c,'A',lan,'1.2.3.4','pppoe-wan');for _,v in ipairs(v4)do check(not v.rule:find('2001:db8:',1,true),'IPv6 never enters IPv4 tables')end
for _,bad in ipairs({'2001:db8::1/64','1.2.3.4','::;reboot','2001:db8::/129'})do c.rules[1].source=bad;check(not f.validate(c,lan),'invalid IPv6 rejected')end
c.rules={rule(nil,'tcp','wan_router')};check(f.validate(c,lan) and c.rules[1].family=='ipv4','old rule migrates to IPv4')
c.rules={rule('ipv6','icmp','wan_router')};c.rules[1].action='ACCEPT';c.wan_ping6='1';check(f.validate(c,lan),'IPv6 ICMP')
check(f.compile_ipv6(c).input[1]:find('ipv6-icmp',1,true),'ICMPv6 protocol');check(#f.compile_ipv6(c).input==2,'separate WAN6 ping switch')
local policy=dofile(arg[2]);local s={lan={prefix='2001:db8::/64'},firewall_rules=f.compile_ipv6(c)};local rules=policy.firewall('pppoe-wan','br-lan',s)
check(rules:find('-s 2001:db8::/64 -j HG633_V6_OUT',1,true),'LAN source guard')
check(rules:find('-d 2001:db8::/64 -j HG633_V6_LAN',1,true),'WAN destination guard')
check(rules:find(':FORWARD DROP',1,true) and rules:find(':INPUT DROP',1,true),'default deny remains')
print('IPV6_FIREWALL_RULE_TESTS_PASSED='..n)
