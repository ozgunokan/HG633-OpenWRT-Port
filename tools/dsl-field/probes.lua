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
local CAPTURE_NEEDLE='dsl-netprobe\0capture\0'
-- 'owned': our capture helper; 'starting': PID exists but may still be
-- between fork and exec (cmdline is the launching shell's); 'gone': exited;
-- 'unknown': no PID recorded yet.
local function capture_proc(c,n)
 local pid=c.read(c.root..'/capture-'..n..'.pid'):match('^%s*(%d+)%s*$')
 if not pid then return 'unknown' end
 if c.read('/proc/'..pid..'/cmdline'):find(CAPTURE_NEEDLE,1,true) then return 'owned' end
 if c.read('/proc/'..pid..'/stat')~='' then return 'starting' end
 return 'gone'
end
local function capture_alive(c,n) return capture_proc(c,n)=='owned' end
-- ready: socket bound (CAPTURE_STARTED); failed: explicit helper error or
-- the process has exited; nil: still pending (never failed just because the
-- child has not reached exec yet).
function M.capture_state(log,proc)
 log=log or ''
 if log:find('CAPTURE_STARTED',1,true) then return 'ready' end
 if log:find('CAPTURE_UNAVAILABLE',1,true) or log:find('REFUSED_INTERFACE',1,true) or proc=='gone' then return 'failed' end
end
-- Returns per-interface end state; also used by cleanup (result ignored).
function M.stop_capture(c)
 local summary={}
 for _,n in ipairs({'ppp','lower'}) do
  local still=capture_alive(c,n)
  c.stop_pid(c.root..'/capture-'..n..'.pid',CAPTURE_NEEDLE)
  local data=c.read(c.root..'/capture-'..n..'.log')
  if data~='' then c.put(c.out..'/capture-'..n..'-metadata.txt',data) end
  local packets=tonumber(data:match('CAPTURE_FINISHED metadata_packets=(%d+)') or '')
  summary[n]={running_until_probes_ended=still,finished_line=packets~=nil,metadata_packets=packets,packet_limit_reached=packets~=nil and packets>=256}
 end
 return summary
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
  -- v7: empty old log/PID synchronously. The shell redirection below runs
  -- in the background child, so a stale CAPTURE_STARTED could otherwise be
  -- read as "ready" before the new helper truncates the file.
  c.put(c.root..'/capture-'..v[1]..'.log','');c.put(c.root..'/capture-'..v[1]..'.pid','')
  c.launch(quote(helper)..' capture '..quote(v[2])..' 90 >'..quote(c.root..'/capture-'..v[1]..'.log')..' 2>&1 </dev/null & echo $! >'..quote(c.root..'/capture-'..v[1]..'.pid'))
 end
 -- Wait at most 15 x 200 ms for both packet sockets. The outcome is reported
 -- per interface; probes continue either way, but a missing capture means
 -- absent packets prove nothing about the data path.
 report.capture={ppp={},lower={}}
 local waits=0
 while true do
  local pending=false
  for _,n in ipairs({'ppp','lower'}) do
   local k=report.capture[n]
   if not k.status then
    k.status=M.capture_state(c.read(c.root..'/capture-'..n..'.log'),capture_proc(c,n))
    if k.status then k.wait_ms=waits*200 else pending=true end
   end
  end
  if not pending or not c.sleep or waits>=15 then break end
  c.sleep();waits=waits+1
 end
 for _,n in ipairs({'ppp','lower'}) do local k=report.capture[n];if not k.status then k.status='timeout';k.wait_ms=waits*200 end end
 report.capture.lower.interface=c.state.device
 local function probe(key,args)
  local text=c.run('exec '..quote(helper)..' '..args,15);report.tests[key]=text;c.put(c.out..'/probe-'..key..'.txt',text)
 end
 c.put(c.out..'/dsl-peer-ping.txt',c.run('exec ping -I ppp-dsltest -c 3 -W 2 '..quote(peer),10))
 if available['1.1.1.1'] then
  c.put(c.out..'/dsl-public-ping.txt',c.run('exec ping -I ppp-dsltest -c 2 -W 2 1.1.1.1',10))
  probe('tcp','tcp ppp-dsltest 1.1.1.1 443');probe('http','http ppp-dsltest');probe('https','https ppp-dsltest '..quote(c.root..'/ca-certificates.crt'))
 end
 if available['9.9.9.9'] then probe('dns_tcp','tcp ppp-dsltest 9.9.9.9 53');probe('dns','dns ppp-dsltest') end
 local ended=M.stop_capture(c)
 local complete=true
 for _,n in ipairs({'ppp','lower'}) do
  local k=report.capture[n]
  for key,value in pairs(ended[n]) do k[key]=value end
  if k.status~='ready' or not k.running_until_probes_ended or k.packet_limit_reached then complete=false end
 end
 report.capture.complete=complete
 if not complete then report.capture.note='Packet capture incomplete or limited; absence of packets must not be used as data-path evidence' end
 c.put(c.out..'/network-after.txt',c.run(snapshot,10))
 if c.dsl_snapshot then c.put(c.out..'/dsl-after-probes.json',c.encode(c.dsl_snapshot())..'\n') end
 report.result=policy.probe_result(report.tests);report.host_routes_removed=M.routes_cleanup(c)
 -- Raw TLS facts kept separately; no clock verdict is turned into an
 -- Internet verdict. router_clock_before_release_floor=false is NOT proof
 -- that the clock is right.
 report.certificate_clock_epoch=os.time()
 report.router_clock_before_release_floor=policy.clock_before_floor(os.time())
 report.https_failure=policy.tls_failure(report.tests.https)
 c.put(c.out..'/internet-tests.json',c.encode(report)..'\n');c.event('PUBLIC_APPLICATION_RESULT',report.result)
 if c.say then
  c.say('DSL INTERNET SONUCU: '..report.result)
  local f=report.https_failure
  if f and f.certificate_rejected then
   c.say('HTTPS sunucu kimligi DOGRULANMADI (verify_flags='..tostring(f.verify_flags)..'). Bu, dogrulanmis HTTPS veya genel Internet basarisi sayilmaz.')
   if f.router_clock_suspected then c.say('Tek hata sertifika tarihi ve router saati kit tarihinden once: saati duzeltip yeniden deneyin (kesin neden saat oldugu kanitlanmadi).')
   elseif f.certificate_date_check_failed then c.say('Sertifika tarih kontrolu de basarisiz, ancak baska dogrulama hatalari ya da makul saat var; saat tek basina neden sayilmaz.') end
  end
  if not report.capture.complete then
   c.say('PAKET KAYDI EKSIK: ppp='..report.capture.ppp.status..' lower='..report.capture.lower.status..'. Paket yoklugundan veri yolu sonucu cikarmayin.')
  end
  c.say('Ayrinti: internet-tests.json, probe-*.txt ve capture-*-metadata.txt')
 end
 return report
end
return M
