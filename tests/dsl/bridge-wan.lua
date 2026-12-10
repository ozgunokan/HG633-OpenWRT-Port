-- Validate WAN integration with hardware methods forbidden.
local source=assert(arg[1]);package.loaded['luci.sys']={call=function()error('Unexpected mutation')end,exec=function()error('Unexpected command')end};package.loaded['nixio.fs']={}
package.loaded['luci.model.hg633dslwan']={bridge_supported=true}
assert(loadfile(source))();local m=package.loaded['luci.model.hg633wan'];local n=0
local function check(v)n=n+1;assert(v,'WAN bridge case '..n)end
local c=m.defaults();check(m.validate(c));check(c.protocol=='dhcp'and c.uplink=='ethernet')
c=m.defaults();c.bridge_port=nil;c.bridge_tagged=nil;c.bridge_vid=nil;check(m.validate(c));check(c.bridge_port=='lan4'and c.bridge_tagged=='0')
c=m.defaults();check(c.bridge_mgmt=='0'and c.bridge_mgmt_vid=='4000');c.bridge_mgmt=nil;c.bridge_mgmt_vid=nil;check(m.validate(c));check(c.bridge_mgmt=='0'and c.bridge_mgmt_vid=='4000');c.bridge_mgmt='1';c.bridge_mgmt_vid='0';check(not m.validate(c))
c=m.defaults();c.uplink='dsl';c.protocol='bridge';check(m.validate(c));check(c.username==''and c.password=='')
local pub=m.public(c);check(pub.password==nil and not pub.password_set and pub.bridge_port=='lan4')
c.bridge_tagged='1';for _,v in ipairs({'1','35','100','4094'})do c.bridge_vid=v;check(m.validate(c))end
for _,v in ipairs({'','0','4095','01','35;reboot'})do c.bridge_vid=v;check(not m.validate(c))end
c=m.defaults();c.protocol='bridge';check(not m.validate(c));c=m.defaults();c.uplink='dsl';c.protocol='dhcp';check(not m.validate(c))
c=m.defaults();c.uplink='dsl';c.protocol='pppoe';check(not m.validate(c));c.username='fixture-user';c.password='fixture-secret';check(m.validate(c))
c.protocol='bridge';package.loaded['luci.model.hg633dslwan'].bridge_supported=nil;check(not m.validate(c))
print('WAN_BRIDGE_COMPATIBILITY_VALIDATION_WITHOUT_COMMANDS_PASSED='..n)
