local m=assert(loadfile(arg[1]))();m=require'luci.controller.hg633interfaces'
local lease='ip=192.0.2.1\ndns=192.0.2.53 192.0.2.54\n'
local wan,label,six,label6=m.dns_view(lease,{upstream_dns={}},nil)
assert(#wan==2 and wan[1]=='192.0.2.53' and #six==2 and label6=='DNS (IPv4 upstream)')
wan,label,six,label6=m.dns_view(lease,{upstream_dns={'2001:db8::53'}},nil)
assert(#wan==3 and #six==1 and six[1]=='2001:db8::53' and label6=='IPv6 DNS')
for _,family in ipairs({4,6})do
 local e={active=true,state='ENCRYPTED',family=family,addresses={family==6 and '2001:db8::53' or '192.0.2.53'}}
 wan,label,six,label6=m.dns_view(lease,{upstream_dns={}},e)
 assert(#wan==1 and wan[1]==e.addresses[1] and six[1]==wan[1] and label=='DNS (DoH over IPv'..family..')' and label6==label)
 e.state='RETRYING';wan,label=m.dns_view(lease,{upstream_dns={}},e);assert(#wan==1 and label=='DNS (DoH reconnecting)')
 e.active=false;wan,label=m.dns_view(lease,{upstream_dns={}},e);assert(#wan==2 and label=='DNS')
end
wan,label,six=m.dns_view('',{upstream_dns={}},nil);assert(#wan==0 and #six==0)
print('INTERFACES_ISP_CUSTOM_DOH_FAMILY_AND_FALLBACK_DNS_PASSED')
