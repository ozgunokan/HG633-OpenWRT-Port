assert(loadfile(arg[1]))();local m=require'luci.controller.hg633'
local leases={{name='client',ip='192.0.2.10',mac='02:00:00:00:00:01'}}
local neighbors=[[
2001:db8::10 lladdr 02:00:00:00:00:01 REACHABLE
2001:0db8::10 lladdr 02:00:00:00:00:01 STALE
fd12:3456::10 lladdr 02:00:00:00:00:01 DELAY
2001:db8::20 lladdr 02:00:00:00:00:02 STALE
fe80::10 lladdr 02:00:00:00:00:01 REACHABLE
fe80:0000::10 lladdr 02:00:00:00:00:01 STALE
2001:db8::30 lladdr 02:00:00:00:00:03 FAILED
2001:db8::40 INCOMPLETE
ff02::1 lladdr 02:00:00:00:00:01 PERMANENT
invalid lladdr 02:00:00:00:00:01 STALE
2001:db8::50 lladdr ff:ff:ff:ff:ff:ff REACHABLE
]]
local rows=m.merge_ipv6_clients(leases,neighbors)
assert(#rows==2 and rows[1].name=='client' and rows[1].ip=='192.0.2.10')
assert(#rows[1].ipv6==3 and rows[1].ipv6[1]=='2001:db8::10' and rows[1].ipv6[2]=='fd12:3456::10' and rows[1].ipv6[3]=='fe80::10')
assert(rows[2].name=='IPv6 client' and rows[2].ip=='' and rows[2].mac=='02:00:00:00:00:02' and rows[2].ipv6[1]=='2001:db8::20')
assert(#m.merge_ipv6_clients({},'')==0)
local offline=m.merge_ipv6_clients({{name='offline client',ip='192.0.2.10',mac='02:00:00:00:00:01'}},'fe80::10 lladdr 02:00:00:00:00:01 REACHABLE\n')
assert(#offline==1 and #offline[1].ipv6==1 and offline[1].ipv6[1]=='fe80::10')
print('OVERVIEW_IPV6_MAC_MATCH_DEDUP_LOCAL_IPV6_ONLY_AND_FAILED_NEIGHBOR_FILTER_PASSED')
