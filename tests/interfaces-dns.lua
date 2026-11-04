assert(loadfile(arg[1]))();local m=require'luci.controller.hg633interfaces'
local lease='ip=192.0.2.1\ndns=192.0.2.53 192.0.2.54\n'
local d=m.dns_view(lease,{upstream_dns={}},nil)
assert(#d.dns4==2 and #d.dns6==0 and d.dns4_label=='IPv4 DNS (ISP)')
d=m.dns_view(lease,{upstream_dns={'2001:db8::53'}},nil,'192.0.2.99',true)
assert(d.dns4[1]=='192.0.2.99' and d.dns4_label=='IPv4 DNS (manual)' and d.dns6_label=='IPv6 DNS (manual)')
for _,family in ipairs({4,6})do
 local e={active=true,state='ENCRYPTED',family=family,addresses={family==6 and '2001:db8::53' or '192.0.2.53'}}
 d=m.dns_view(lease,{upstream_dns={}},e);local key=family==6 and 'dns6' or 'dns4'
 assert(#d[key]==1 and d[key][1]==e.addresses[1] and d[key..'_label']=='IPv'..family..' DNS (DoH)')
 if family==6 then assert(#d.dns4==2 and d.dns4_label=='IPv4 DNS (ISP)')end
 e.state='RETRYING';d=m.dns_view(lease,{upstream_dns={}},e);assert(d[key..'_label']=='IPv'..family..' DNS (DoH reconnecting)')
 e.active=false;d=m.dns_view(lease,{upstream_dns={}},e);assert(#d.dns4==2 and #d.dns6==0)
end
print('INTERFACES_SEPARATE_IPV4_IPV6_ISP_MANUAL_DOH_DNS_PASSED')
