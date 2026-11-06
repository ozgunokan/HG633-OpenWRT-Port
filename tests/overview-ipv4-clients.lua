assert(loadfile(arg[1]))();local m=require'luci.controller.hg633'
local leases={{name='named client',ip='192.0.2.10',mac='02:00:00:00:00:01'}}
local rows=m.merge_ipv4_clients(leases,[[
IP address HW type Flags HW address Mask Device
192.0.2.10 0x1 0x2 02:00:00:00:00:01 * br-lan
192.0.2.20 0x1 0x2 02:00:00:00:00:02 * br-lan
192.0.2.20 0x1 0x2 02:00:00:00:00:02 * br-lan
192.0.2.30 0x1 0x0 00:00:00:00:00:00 * br-lan
192.0.2.40 0x1 0x2 02:00:00:00:00:04 * eth0.2
999.0.0.1 0x1 0x2 02:00:00:00:00:05 * br-lan
192.0.2.60 0x1 0x2 ff:ff:ff:ff:ff:ff * br-lan
]])
assert(#rows==2 and rows[1].name=='named client' and rows[2].ip=='192.0.2.20' and rows[2].name=='LAN client')
assert(#m.merge_ipv4_clients({},'')==0)
print('OVERVIEW_IPV4_ARP_FALLBACK_DHCP_NAME_DEDUP_WAN_AND_INCOMPLETE_FILTER_PASSED')
