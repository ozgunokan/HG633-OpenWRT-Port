local base=assert(arg[1]);package.path=base..'/?.lua;'..package.path
local p=require 'policy'
local function quote(s) return "'"..tostring(s):gsub("'","'\\''").."'" end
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
-- v6: certificate date failure and router clock suspicion are separate.
local GOOD=1793000000;local OLD=3600
local function tls(flags,epoch) return 'SOCKET_CONNECTED protocol=tcp\nHTTPS_FAILED tls_code=-9984 verify_flags='..flags..' clock_epoch='..epoch end
local tlscases={
 -- name, flags, epoch, rejected, date_failed, other_flags, clock_suspected
 {'valid clock + expired',1,GOOD,true,true,0,false},
 {'valid clock + future',512,GOOD,true,true,0,false},
 {'valid clock + untrusted',8,GOOD,true,false,8,false},
 {'valid clock + expired+untrusted',9,GOOD,true,true,8,false},
 {'valid clock + future+cn mismatch',516,GOOD,true,true,4,false},
 {'old clock + future only',512,OLD,true,true,0,true},
 {'old clock + expired only',1,OLD,true,true,0,true},
 {'old clock + future+untrusted',520,OLD,true,true,8,false},
}
for _,k in ipairs(tlscases) do
 local f=p.tls_failure(tls(k[2],k[3]))
 assert(f.verify_flags==k[2] and f.probe_clock_epoch==k[3] and f.tls_code==-9984,k[1]..': raw values kept')
 assert(f.certificate_rejected==k[4] and f.certificate_date_check_failed==k[5] and f.other_verify_flags==k[6] and f.router_clock_suspected==k[7],k[1])
 local result=p.probe_result({https=tls(k[2],k[3])})
 assert(result=='TLS_CERTIFICATE_RECEIVED_IDENTITY_NOT_VERIFIED',k[1]..': never verified HTTPS or Internet')
 assert(p.probe_result({https=tls(k[2],k[3]),http='HTTP_RESPONSE status=301'})=='HTTP_REACHABLE_HTTPS_NOT_PROVEN',k[1]..': HTTP ranks above unverified TLS')
end
-- No certificate checked: flags 0 (failed before Certificate) or 0xFFFFFFFF.
for _,flags in ipairs({0,4294967295}) do
 local f=p.tls_failure(tls(flags,GOOD));assert(not f.certificate_rejected and f.router_clock_suspected==nil)
 assert(p.probe_result({https=tls(flags,GOOD)})=='NO_SUCCESSFUL_PUBLIC_APPLICATION_PROBE')
end
assert(p.tls_failure('PROBE_FAILED stage=connect errno=110')==nil)
assert(p.tls_failure('HTTPS_VERIFIED status=200')==nil)
assert(p.probe_result({dns_tcp='SOCKET_CONNECTED interface=ppp-dsltest protocol=tcp'})=='TCP_CONNECTED_NO_HTTP_PROOF')
assert(p.clock_before_floor(OLD) and not p.clock_before_floor(GOOD) and not p.clock_before_floor(nil))
print('FIELD_V6_TLS_SELFTEST_OK: '..#tlscases..' flag/clock cases; raw flags kept; unverified TLS never counted as HTTPS/Internet')
-- v7: bounded launcher regression (payload/bounded; only sleep/echo/sh/test; about 25 s).
do
 local h=io.popen('sh '..quote(base..'/exec-selftest.sh')..' '..quote(base)..' 2>&1');local s=h:read('*a');h:close()
 io.write(s);assert(s:find('EXEC_SELFTEST_OK',1,true),'exec.sh ownership/timeout regression failed')
end
print('FIELD_POLICY_SELFTEST_OK: DSL LED, stale/no-state, PPP failure classification, literal credential redaction')
print('FIELD_V2_SELFTEST_OK: lease validation, exact host routes, interface ownership, independent HTTP/TLS results')

dofile(base..'/ppp-wait-selftest.lua')

dofile(base..'/led-owner-selftest.lua')

-- v6: one command runs every offline check, including orchestration/cleanup.
dofile(base..'/probe-selftest.lua')
print('ALL_OFFLINE_SELFTESTS_OK')
