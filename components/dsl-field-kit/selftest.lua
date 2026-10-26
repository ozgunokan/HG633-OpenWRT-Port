local base=assert(arg[1]);package.path=base..'/?.lua;'..package.path
local p=require 'policy'
for _,n in ipairs({'field.lua','policy.lua','selftest.lua'}) do assert(loadfile(base..'/'..n)) end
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
print('FIELD_POLICY_SELFTEST_OK: DSL LED, stale/no-state, PPP failure classification, literal credential redaction')
