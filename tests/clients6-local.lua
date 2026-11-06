local files={['/proc/net/if_inet6']='', ['/proc/uptime']='100.0 0', ['/sys/class/net/br-lan/address']='02:00:00:00:00:01\n',['/proc/sys/net/ipv6/conf/default/disable_ipv6']='1\n',['/proc/sys/net/ipv6/conf/all/disable_ipv6']='1\n'}
local links,dirs,calls,writes={},{},{},{}
local exists={['/proc/net/if_inet6']=true,['/usr/sbin/hg633-ipv6-ip']=true,['/usr/sbin/hg633-clients6-probe']=true,['/proc/sys/net/ipv6/conf/br-lan/disable_ipv6']=true}
local fs={access=function(p)return exists[p] or dirs[p] or files[p]~=nil end,readfile=function(p)return files[p]end,readlink=function(p)return links[p]end,mkdir=function(p)dirs[p]=true;return true end,symlink=function(t,p)links[p]=t;return true end,writefile=function(p,v)files[p]=v;return true end}
package.loaded['nixio.fs']=fs
package.loaded['luci.sys']={call=function(s)calls[#calls+1]=s;return 0 end,exec=function(s)calls[#calls+1]=s;return 'fe80::20 lladdr 02:00:00:00:00:20 REACHABLE\n'end}
local m=assert(loadfile(arg[1]))()
local original=io.open
io.open=function(path,mode)assert(path:match('^/proc/sys/net/ipv6/conf/br%-lan/') or path=='/proc/sys/net/ipv6/conf/all/disable_ipv6');return {write=function(_,v)writes[path]=v;files[path]=v..'\n';return true end,close=function()end}end
assert(m.start());assert(links['/tmp/hg633-clients6/ip']=='/usr/sbin/hg633-ipv6-ip')
assert(calls[#calls]:find('addr add fe80::0:ff:fe00:1/64 dev br%-lan'))
assert(writes['/proc/sys/net/ipv6/conf/br-lan/forwarding']=='0')
assert(files['/proc/sys/net/ipv6/conf/default/disable_ipv6']=='1\n')
files['/proc/net/if_inet6']='fe80000000000000000000fffe000001 02 40 20 80 br-lan\n'
local text=m.neighbors();assert(text:find('fe80::20',1,true));local count=#calls
m.neighbors();assert(#calls==count+1,'More than one probe inside a minute')
files['/proc/uptime']='161.0 0';m.neighbors();assert(#calls==count+3)
files['/tmp/hg633-ipv6/config.json']='{}';writes={};assert(m.start());assert(next(writes)==nil,'WAN-managed LAN changed')
exists['/proc/net/if_inet6']=nil;files['/proc/net/if_inet6']=nil;assert(m.neighbors()=='');assert(not m.start())
io.open=original
print('CLIENTS6_LOCAL_ONLY_WAN_OWNERSHIP_NO_ISP_HELPER_AND_RATE_LIMIT_PASSED')
