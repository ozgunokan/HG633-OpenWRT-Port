local M={}
local policy=require 'policy'
local targets={'1.1.1.1','9.9.9.9'}
local function trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
local function quote(s) return "'"..tostring(s):gsub("'","'\\''").."'" end
function M.routes_cleanup(c)
 local complete=true
 for _,ip in ipairs(targets) do
  local owned=(c.state.probe_routes or {})[ip]
  if owned then
   local route=policy.host_route(c.read('/proc/net/route'),ip)
   if route then
    local ours=owned.created and route.device=='ppp-dsltest' and route.gateway=='00000000' and policy.owned_index(owned.ifindex,trim(c.read('/sys/class/net/ppp-dsltest/ifindex'))) and owned.boot==trim(c.read('/proc/sys/kernel/random/boot_id'))
    if ours then c.run('route del -host '..ip..' dev ppp-dsltest',5) else c.event('ROUTE_CLEANUP_REFUSED','Ownership changed for '..ip);complete=false end
    if policy.host_route(c.read('/proc/net/route'),ip) then complete=false else c.state.probe_routes[ip]=nil end
   else c.state.probe_routes[ip]=nil end
  end
 end
 c.save();return complete
end
function M.stop_capture(c)
 for _,n in ipairs({'ppp','lower'}) do
  c.stop_pid(c.root..'/capture-'..n..'.pid','dsl-netprobe\0capture\0')
  local data=c.read(c.root..'/capture-'..n..'.log')
  if data~='' then c.put(c.out..'/capture-'..n..'-metadata.txt',data) end
 end
end
function M.run(c)
 local localip,peer=policy.lease(c.read(c.root..'/lease'));assert(localip,'Invalid test PPP lease')
 local current=c.run('ifconfig ppp-dsltest',5):match('inet addr:([%d.]+)');assert(current==localip,'PPP address differs from IPCP result')
 local index=trim(c.read('/sys/class/net/ppp-dsltest/ifindex'));assert(index:match('^%d+$'),'Test PPP interface is missing')
 local boot=trim(c.read('/proc/sys/kernel/random/boot_id'));assert(boot~='','Boot identity is unavailable')
 local report={format=2,local_ip=localip,peer_ip=peer,interface='ppp-dsltest',scope='Router-local DSL tests only; LAN/default route/DNS unchanged',tests={},skipped={}}
 local snapshot="cat /proc/net/dev; cat /proc/net/route; ifconfig ppp-dsltest; cat /proc/sys/net/ipv4/conf/all/rp_filter; cat /proc/sys/net/ipv4/conf/ppp-dsltest/rp_filter; iptables -n -v -L INPUT; iptables -n -v -L OUTPUT; iptables -t mangle -n -v -L OUTPUT"
 c.put(c.out..'/network-before.txt',c.run(snapshot,10))
 if c.dsl_snapshot then c.put(c.out..'/dsl-before-probes.json',c.encode(c.dsl_snapshot())..'\n') end
 c.state.probe_routes=c.state.probe_routes or {};local available={}
 for _,ip in ipairs(targets) do
  if policy.host_route(c.read('/proc/net/route'),ip) then
   report.skipped[ip]='An existing host route is not owned by this attempt';c.event('PROBE_ROUTE_SKIPPED',ip)
  else
   -- Record intent first, so cleanup remains possible if the process stops.
   c.state.probe_routes[ip]={ifindex=index,boot=boot};c.save()
   local added=c.run('route add -host '..ip..' dev ppp-dsltest; echo FIELD_ROUTE_ADD_EXIT=$?',5)
   local r=policy.host_route(c.read('/proc/net/route'),ip)
   if added:find('FIELD_ROUTE_ADD_EXIT=0',1,true) and r and r.device=='ppp-dsltest' and r.gateway=='00000000' and r.up then
    c.state.probe_routes[ip].created=true;c.save();available[ip]=true
   else report.skipped[ip]='Scoped host route could not be verified' end
  end
 end
 local helper=c.root..'/bin/dsl-netprobe'
 for _,v in ipairs({{'ppp','ppp-dsltest'},{'lower',c.state.device}}) do
  assert(v[2]=='ppp-dsltest' or v[2]=='dsl_field' or v[2]:match('^dsl_field%.%d+$'),'Refused capture interface')
  c.launch(quote(helper)..' capture '..quote(v[2])..' 90 >'..quote(c.root..'/capture-'..v[1]..'.log')..' 2>&1 </dev/null & echo $! >'..quote(c.root..'/capture-'..v[1]..'.pid'))
 end
 local function probe(key,args)
  local text=c.run('exec '..quote(helper)..' '..args,15);report.tests[key]=text;c.put(c.out..'/probe-'..key..'.txt',text)
 end
 c.put(c.out..'/dsl-peer-ping.txt',c.run('exec ping -I ppp-dsltest -c 3 -W 2 '..quote(peer),10))
 if available['1.1.1.1'] then
  c.put(c.out..'/dsl-public-ping.txt',c.run('exec ping -I ppp-dsltest -c 2 -W 2 1.1.1.1',10))
  probe('tcp','tcp ppp-dsltest 1.1.1.1 443');probe('http','http ppp-dsltest');probe('https','https ppp-dsltest '..quote(c.root..'/ca-certificates.crt'))
 end
 if available['9.9.9.9'] then probe('dns_tcp','tcp ppp-dsltest 9.9.9.9 53');probe('dns','dns ppp-dsltest') end
 M.stop_capture(c)
 c.put(c.out..'/network-after.txt',c.run(snapshot,10))
 if c.dsl_snapshot then c.put(c.out..'/dsl-after-probes.json',c.encode(c.dsl_snapshot())..'\n') end
 report.result=policy.probe_result(report.tests);report.host_routes_removed=M.routes_cleanup(c)
 report.certificate_clock_epoch=os.time();c.put(c.out..'/internet-tests.json',c.encode(report)..'\n');c.event('PUBLIC_APPLICATION_RESULT',report.result)
 if c.say then
  c.say('DSL INTERNET SONUCU: '..report.result)
  c.say('Ayrinti: internet-tests.json, probe-*.txt ve capture-*-metadata.txt')
 end
 return report
end
return M
