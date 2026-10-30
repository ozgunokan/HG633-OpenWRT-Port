-- Read-only checks against a provisioned HG633; never prints account data.
local wan=require('luci.model.hg633wan')
local link=require('luci.model.hg633wanlink')
local dsl=require('luci.model.hg633dslwan')
local codec=require('luci.model.hg633upgradejson')
local function copy(c) return codec.decode(codec.encode(c)) end
local c=wan.read();assert(wan.validate(c));local count=1
local function check(ok) assert(ok);count=count+1 end
check(link.valid('dsl_wan'));check(link.valid('dsl_wan.35'))
check(not link.valid('dsl_wan.0'));check(not link.valid('dsl_wan.4095'))
check(not link.valid('dsl_wan.035'));check(not link.valid('dsl_wan.35;id'))
local d=copy(c);d.uplink='dsl';d.dsl_mode='vdsl';d.protocol='dhcp';check(not wan.validate(d))
d.protocol='pppoe';d.username='fixture';d.password='fixture';check(wan.validate(d));check(link.lower(d)=='dsl_wan.35')
d.dsl_mode='adsl';check(not wan.validate(d));d.dsl_mode='vdsl';d.vlan='4095';check(not wan.validate(d))
d=copy(c);d.uplink=nil;d.dsl_mode=nil;check(wan.validate(d));check(d.uplink=='ethernet' and d.dsl_mode=='vdsl');check(link.lower(d)=='eth0.2.35')
if c.uplink=='dsl' then
 check(pcall(dsl.ensure,c));d=copy(c);d.vlan=c.vlan=='35' and '36' or '35';check(not pcall(dsl.ensure,d))
end
print('DSL_WAN_READ_ONLY_CHECKS_PASSED='..count)
