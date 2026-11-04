-- Compile the candidate sources and inspect PPP options. No network writes.
local root=assert(arg[1],"isolated overlay path required")
local count=0
local function check(ok,label) count=count+1;assert(ok,label) end
for _,name in ipairs({"plan","policy","engine",""}) do
 check(loadfile(root.."/usr/lib/lua/luci/model/hg633ipv6"..name..".lua"),"candidate Lua syntax: "..name)
end
check(loadfile(root.."/usr/sbin/hg633-ipv6"),"IPv6 service syntax")
check(loadfile(root.."/usr/lib/lua/luci/controller/hg633wan.lua"),"WAN controller syntax")
check(loadfile(root.."/usr/lib/lua/luci/model/hg633dslwan.lua"),"matching DSL adapter loader syntax")
check(loadfile(root.."/usr/sbin/hg633-wan-apply"),"WAN worker syntax")
dofile(root.."/usr/lib/lua/luci/model/hg633wan.lua")
local wan=require "luci.model.hg633wan"
local c=wan.defaults()
check(c.ipv6=="0","old settings remain IPv6-disabled")
check(wan.validate(c),"default WAN remains valid")
c.protocol="pppoe";c.username="fixture";c.password="fixture"
local opts=wan.pppoptions(c,"12345678")
check(opts:find("\nnoipv6\n",1,true),"disabled PPP explicitly declines IPv6CP")
c.ipv6="1"
opts=wan.pppoptions(c,"12345678")
check(opts:find("\n+ipv6\n",1,true) and opts:find("ipv6cp-use-ipaddr",1,true),"IPv6CP options")
check(not opts:find("ipv6-up-script",1,true),"old pppd has no custom IPv6 up-script option")
check(not opts:find("ipv6-down-script",1,true),"old pppd has no custom IPv6 down-script option")
if not wan.ipv6_supported() then check(not wan.validate(c),"wrong kernel refuses IPv6 activation")
else check(wan.validate(c),"matching kernel accepts IPv6 selection") end
c.protocol="bridge";check(not wan.validate(c),"bridge does not start a routed DHCPv6 client")
c.ipv6="garbage";check(not wan.validate(c),"reject malformed IPv6 selection")
c.ipv6=nil;c.protocol="dhcp"
check(wan.validate(c) and c.ipv6=="0","legacy configuration migrates to disabled")
print("IPV6_OVERLAY_READ_ONLY_TESTS_PASSED="..count)
