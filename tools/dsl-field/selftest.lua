local base=assert(arg[1]);package.path=base..'/?.lua;'..package.path
local p=require 'policy'
for _,n in ipairs({'field.lua','policy.lua','probes.lua','probe-selftest.lua','ppp-wait-selftest.lua','selftest.lua'}) do assert(loadfile(base..'/'..n)) end
local mode,on=p.led('ShowTime',true,1);assert(mode=='solid' and on)
local a,b=p.led('Training',true,0);local c,d=p.led('Training',true,1);assert(a=='blink' and c=='blink' and b and not d)
assert(p.led('NoSignal',true,0)=='blink')
assert(p.led('Disabled',true,0)=='off')
assert(p.led('ShowTime',false,0)=='off')
assert(p.line('mode: Unknown\nstate: ShowTime\npower: 0')=='ShowTime')
assert(p.ppp_result('PAP authentication failed','')=='AUTH_REJECTED')
assert(p.ppp_result('Timeout waiting for PADO packets','')=='NO_PADO_DSL_DATA_PATH_OR_PROVIDER')
assert(p.ppp_result('','ppp-dsltest 10.0.0.2 10.0.0.1')=='IPCP_UP_ROUTED_INTERNET_NOT_YET_PROVEN')
assert(p.sanitize('user@example.net p!ss[] user@example.net','user@example.net','p!ss[]')=='[REDACTED] [REDACTED] [REDACTED]')
assert(p.lease('ppp-dsltest 10.108.197.162 10.108.128.1\n')=='10.108.197.162')
assert(not p.lease('pppoe-wan 10.0.0.2 10.0.0.1'))
assert(not p.lease('ppp-dsltest 999.1.1.1 10.0.0.1'))
assert(not p.lease('ppp-dsltest 10.0.0.1 10.0.0.1'))
local r=p.host_route('ppp-dsltest\t01010101\t00000000\t0005\t0\t0\t0\tFFFFFFFF\t0\t0\t0','1.1.1.1');assert(r.device=='ppp-dsltest' and r.up)
assert(not p.host_route('ppp-dsltest 01010101 00000000 0005 0 0 0 00FFFFFF','1.1.1.1'))
assert(p.owned_index('12','12') and not p.owned_index('12','13') and not p.owned_index('',''))
assert(p.probe_result({https='HTTPS_VERIFIED status=200'})=='HTTPS_VERIFIED_OVER_DSL')
assert(p.probe_result({https='HTTPS_FAILED tls_code=-1',http='HTTP_RESPONSE status=301'})=='HTTP_REACHABLE_HTTPS_NOT_PROVEN')
assert(p.probe_result({https='HTTPS_FAILED tls_code=-1'})=='NO_SUCCESSFUL_PUBLIC_APPLICATION_PROBE')
print('FIELD_POLICY_SELFTEST_OK: DSL LED, stale/no-state, PPP failure classification, literal credential redaction')
print('FIELD_V2_SELFTEST_OK: lease validation, exact host routes, interface ownership, independent HTTP/TLS results')

dofile(base..'/ppp-wait-selftest.lua')

dofile(base..'/led-owner-selftest.lua')
