-- Inspect routed DSL/ethernet PPP options only. Never run program/prepare/ioctl.
local wan=require'luci.model.hg633wan'
local link=require'luci.model.hg633wanlink'
local json=require'luci.model.hg633upgradejson'
local c=json.decode(json.encode(wan.read()))
local count=0
local function check(v,s)assert(v,s);count=count+1 end
c.enabled='1';c.uplink='dsl';c.dsl_mode='vdsl';c.protocol='pppoe'
c.vlan='35';c.username='fixture';c.password='fixture';c.ipv6='1'
check(wan.validate(c),'matching kernel accepts routed VDSL plus IPv6')
check(link.lower(c)=='dsl_wan.35','DSL VLAN lower device')
check(link.logical(c)=='pppoe-wan','DSL and ethernet share logical PPP interface')
local options=wan.pppoptions(c,'12345678')
check(options:find('nic-dsl_wan.35',1,true),'PPP uses DSL lower device')
check(options:find('\n+ipv6\n',1,true),'DSL PPP negotiates IPv6CP')
check(options:find('ipv6cp-use-ipaddr',1,true),'old pppd compatible IPv6CP options')
check(not options:find('ipv6-up-script',1,true),'unsupported custom hook absent')
c.ipv6='0';check(wan.validate(c),'DSL IPv4-only stays supported')
check(wan.pppoptions(c,'12345678'):find('\nnoipv6\n',1,true),'IPv4-only declines IPv6CP')
c.ipv6='1';c.uplink='ethernet'
check(wan.pppoptions(c,'12345678'):find('nic-eth0.2.35',1,true),'ethernet uses separate lower device')
c.uplink='dsl';c.dsl_mode='adsl'
check(not wan.validate(c),'ADSL/ATM remains explicitly unqualified and disabled')
c.dsl_mode='vdsl';c.protocol='bridge'
check(not wan.validate(c),'bridge delegates routing and IPv6 client to downstream router')
print('IPV6_DSL_ROUTING_READ_ONLY_CHECKS_PASSED='..count)
