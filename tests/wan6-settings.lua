local p=dofile(assert(arg[1]));local data=''
package.loaded['luci.model.hg633ipv6plan']=p
package.loaded['nixio.fs']={readfile=function()return data end}
local six=dofile(assert(arg[2]));local n=0
local function check(v,s)n=n+1;assert(v,s)end
check(six.compact(p.address('::'))=='::','all-zero compression')
check(six.compact(p.address('::1'))=='::1','loopback compression')
check(six.compact(p.address('2001:db8:0:1:0:0:0:1'))=='2001:db8:0:1::1','longest zero run')
check(six.compact(p.address('2001:0:0:1:0:0:2:3'))=='2001::1:0:0:2:3','first equal-length zero run')
local c=six.from_wan({ipv6='1'});check(six.validate(c),'legacy WAN6 defaults')
c.ipv6_dns_auto='0';check(not six.validate(c),'custom DNS required')
c.ipv6_dns='2606:4700:4700::1111\n2001:4860:4860::8888';check(six.validate(c),'multiple IPv6 resolvers')
check(c.ipv6_dns=='2606:4700:4700::1111 2001:4860:4860::8888','canonical UCI whitespace')
for _,bad in ipairs({'1.1.1.1','::','::1','fe80::1','ff02::1','2606:4700::1;reboot','2001:db8::1 2001:db8::2 2001:db8::3 2001:db8::4'})do check(not six.dnslist(bad),'invalid resolver '..bad)end
data='20010db8000000000000000000000001 01 40 00 80 br-lan\n'
c.ipv6_dns='2001:db8::1';check(not six.validate(c),'self-resolver loop refused')
data='';c.ipv6_dns='2606:4700:4700::1111';c.ipv6_pd='56;reboot';check(not six.validate(c),'prefix injection refused')
c.ipv6_pd='56';c.ipv6_address='invalid';check(not six.validate(c),'NA mode refused');c.ipv6_address='none';check(six.validate(c),'PD-only client')
local addresses=six.kernel_addresses('20010db8000000000000000000000001 02 40 00 80 pppoe-wan\nfe800000000000000000000000000001 02 40 20 80 pppoe-wan\n20010db8000000000000000000000002 02 40 00 40 pppoe-wan\n','pppoe-wan')
check(#addresses==2 and addresses[1].address=='2001:db8::1' and not addresses[1].linklocal and addresses[2].linklocal,'actual addresses, scope and DAD filtering')
local zero=string.rep('0',32)
local r=six.default_route(zero..' 00 '..zero..' 00 fe800000000000000000000000000001 00000400 00000000 00000000 00000001 pppoe-wan\n'..zero..' 00 '..zero..' 00 fe800000000000000000000000000002 00000200 00000000 00000000 00000001 pppoe-wan\n','pppoe-wan')
check(r.gateway=='fe80::2' and r.metric==512,'lowest-metric kernel IPv6 gateway')
check(six.selected_dns(c,{'2001:db8::99'})[1]=='2606:4700:4700::1111','custom preference')
c.ipv6_dns_auto='1';check(six.selected_dns(c,{'2001:db8::99'})[1]=='2001:db8::99','automatic preference')
print('WAN6_SETTINGS_TESTS_PASSED='..n)
