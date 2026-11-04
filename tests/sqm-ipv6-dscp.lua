assert(loadfile(arg[1]))()
local m=require'luci.model.hg633sqm';local c=m.defaults();c.enabled='1';c.script='simple.qos';local all=m.commands(c,'pppoe-wan','ifbsqm0');local count=0
for _,line in ipairs(all)do if line:find('protocol ipv6',1,true) then count=count+1;assert(line:find('0x0fc00000 at 0',1,true))end end
assert(count==6,'three IPv6 DSCP classes in each direction')
local n=0
for dscp=0,63 do for ecn=0,3 do
 local header=0x60000000+(dscp*4+ecn)*1048576
 for _,target in ipairs({0xb8,0xc0,0x20})do
  local extracted=math.floor(header/1048576)%256;local match=math.floor(extracted/4)==math.floor(target/4)
  assert(match==(dscp==math.floor(target/4)));n=n+1
 end
end end
c.script='simplest.qos';for _,line in ipairs(m.commands(c,'pppoe-wan','ifbsqm0'))do assert(not line:find('protocol ipv6',1,true),'single shared queue needs no DSCP filters')end
print('SQM_IPV6_DSCP_ASSERTIONS_PASSED='..n)
