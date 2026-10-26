local base=assert(arg[1]);package.path=base..'/?.lua;'..package.path
local probes=require 'probes';local policy=require 'policy'
local function fixture(existing)
 local routes=existing or {};local files,commands,events={},{},{}
 local c={root='/fixture',out='/output',state={device='dsl_field.35'},encode=require('luci.hg633json').encode}
 c.read=function(path)
  if path=='/proc/net/route' then local s='eth0.2 00000000 010005C0 0003 0 0 0 00000000\n';for ip,dev in pairs(routes) do s=s..dev..' '..(ip=='1.1.1.1' and '01010101' or '09090909')..' 00000000 0005 0 0 0 FFFFFFFF\n' end;return s end
  if path=='/fixture/lease' then return 'ppp-dsltest 10.108.197.162 10.108.128.1\n' end
  if path=='/sys/class/net/ppp-dsltest/ifindex' then return '17\n' end
  if path=='/proc/sys/kernel/random/boot_id' then return 'fixture-boot\n' end
  return ''
 end
 c.run=function(cmd)
  commands[#commands+1]=cmd
  assert(not cmd:find('route add default',1,true) and not cmd:find('ifconfig eth',1,true))
  if cmd=='ifconfig ppp-dsltest' then return 'inet addr:10.108.197.162' end
  local ip=cmd:match('^route add %-host ([%d.]+) dev ppp%-dsltest');if ip then routes[ip]='ppp-dsltest';return 'FIELD_ROUTE_ADD_EXIT=0\n' end
  ip=cmd:match('^route del %-host ([%d.]+) dev ppp%-dsltest');if ip then assert(routes[ip]=='ppp-dsltest');routes[ip]=nil;return '' end
  if cmd:find(' https ',1,true) then return 'HTTPS_VERIFIED status=200 certificate_verified=1\n' end
  if cmd:find(' http ',1,true) then return 'HTTP_RESPONSE status=301\n' end
  if cmd:find(' dns ',1,true) then return 'DNS_RESPONSE rcode=0 answers=1\n' end
  if cmd:find(' tcp ',1,true) then return 'SOCKET_CONNECTED protocol=tcp\n' end
  return ''
 end
 c.event=function(a,b) events[#events+1]={a,b} end;c.put=function(p,s) files[p]=s end
 c.save=function() end;c.launch=function(s) assert(s:find('dsl%-netprobe.* capture ') and not s:find('eth0',1,true));commands[#commands+1]=s end;c.stop_pid=function() end
 return c,routes,files,commands,events
end
local c,r,files=fixture();local s=probes.run(c)
assert(s.result=='HTTPS_VERIFIED_OVER_DSL' and s.host_routes_removed and next(r)==nil)
assert(files['/output/network-before.txt'] and files['/output/network-after.txt'] and files['/output/internet-tests.json'])
local c,r=fixture({['1.1.1.1']='eth0.2'});local s=probes.run(c)
assert(s.skipped['1.1.1.1'] and not s.tests.http and not s.tests.https and r['1.1.1.1']=='eth0.2' and r['9.9.9.9']==nil)
local c,r=fixture({['1.1.1.1']='ppp-dsltest'});c.state.probe_routes={['1.1.1.1']={ifindex='18',boot='fixture-boot',created=true}}
assert(not probes.routes_cleanup(c) and r['1.1.1.1']=='ppp-dsltest')
c.state.probe_routes['1.1.1.1'].ifindex='17';c.state.probe_routes['1.1.1.1'].created=nil
assert(not probes.routes_cleanup(c) and r['1.1.1.1']=='ppp-dsltest')
c.state.probe_routes['1.1.1.1'].created=true;c.state.probe_routes['1.1.1.1'].boot='other-boot'
assert(not probes.routes_cleanup(c) and r['1.1.1.1']=='ppp-dsltest')
print('PROBE_ORCHESTRATION_SELFTEST_OK: scoped routes, foreign route preservation, interface/boot ownership, no WAN/default mutation')

-- Execute the actual cleanup function against injected filesystem/CLI stubs.
local fs=require 'nixio.fs';local source=assert(fs.readfile(base..'/field.lua'))
local body=assert(source:match('(local function cleanup_path%(%)%s.-)local function pppoe%(%)'))
local function cleanup_fixture(changed_index,ppp_stuck)
 local present={dsl_field=true,['dsl_field.35']=true};if ppp_stuck then present['ppp-dsltest']=true end
 local calls={};local env={state={root_created=true,vlan_created=true,device='dsl_field.35',vlan_ifindex='19',dsl_ifindex='18',xtm_address='1.1',connection_id=0},root='/fixture',out='/output',stock='/stock/',policy=policy}
 env.fs={access=function(p)return present[p:match('/sys/class/net/(.+)')] or false end,unlink=function()end}
 env.probes={stop_capture=function()end,routes_cleanup=function()return true end};env.probe_context=function()return {} end
 env.stop_pid=function()end;env.wait_missing=function(dev)return not present[dev] end;env.owns_root=function()return true end
 env.read=function(p) if p=='/sys/class/net/nas0/flags' then return '0x1002' end;if p:find('dsl_field.35/ifindex',1,true) then return '19' end;return changed_index and '20' or '18' end
 env.trim=function(s)return s end;env.quote=function(s)return "'"..s.."'" end
 env.run=function(cmd) calls[#calls+1]=cmd;assert(not cmd:find('--deletenetdev',1,true) and not cmd:find('eth0',1,true));return cmd:find('FIELD_ROOT_DOWN_EXIT',1,true) and 'FIELD_ROOT_DOWN_EXIT=0' or '' end
 env.cli=function(path,args) assert(path=='api/intf/delete');local dev=args:match('^ifname ([%w_.]+)$');assert(dev=='dsl_field' or dev=='dsl_field.35');calls[#calls+1]='delete '..dev;present[dev]=nil end
 env.tri=function()return 'connen: disable\n' end;env.event=function()end;env.save=function()end;env.put=function()end;env.encode=function()return '{}' end;env.print=function()end
 setmetatable(env,{__index=_G});local chunk=assert(loadstring(body..'\nreturn cleanup_path'));setfenv(chunk,env);local result=chunk()()
 return result,env.state,present,calls
end
local ok,state,present,calls=cleanup_fixture(false,false);assert(ok and not state.xtm_address and not present.dsl_field and calls[2]=='delete dsl_field.35')
local ok,state,present=cleanup_fixture(true,false);assert(not ok and state.xtm_address and present.dsl_field and state.cleanup_reboot_required)
local ok,state,present,calls=cleanup_fixture(false,true);assert(not ok and present.dsl_field and present['dsl_field.35']);for _,cmd in ipairs(calls) do assert(not cmd:match('^delete ')) end
print('OWNED_CLEANUP_SELFTEST_OK: explicit VLAN/netdev names, failed ownership/stuck PPP refusal, no legacy empty-name deletion')
