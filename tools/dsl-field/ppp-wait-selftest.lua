local base=assert(arg[1]);package.path=base..'/?.lua;'..package.path
local p=require 'policy';local checks=0
local function run(cfg)
 local t=0
 local c={now=function() return t end,lease=function() return cfg.lease and cfg.lease(t) or '' end,owned=function() return cfg.owned and cfg.owned(t) or false end,sleep=function() t=t+1 end}
 local r=p.wait_ppp(c,cfg.limit or 12,5);assert(r.reason==cfg.reason and r.elapsed_seconds==cfg.elapsed and r.owned_process_seen==cfg.seen,cfg.name);checks=checks+1;return r
end
-- The previous condition exits immediately at t=0 despite a child starting at t=2.
local old_iterations=0;local old_t=0;while old_t<12 and old_t>=2 do old_iterations=old_iterations+1;old_t=old_t+1 end;assert(old_iterations==0)
run{name='delayed exec reaches IPCP',owned=function(t) return t>=2 end,lease=function(t) return t>=6 and 'ppp-dsltest 10.0.0.2 10.0.0.1' or '' end,reason='IPCP_UP',elapsed=6,seen=true}
run{name='no observed child has grace',reason='PROCESS_NOT_OBSERVED',elapsed=5,seen=false}
run{name='exit after ownership',owned=function(t) return t<3 end,reason='PROCESS_EXITED',elapsed=3,seen=true}
run{name='owned but no IPCP times out',owned=function() return true end,reason='TIMEOUT',elapsed=12,seen=true}
run{name='partial lease is not success',owned=function() return true end,lease=function(t) return t<3 and 'ppp-dsltest 10.0.0.2' or 'ppp-dsltest 10.0.0.2 10.0.0.1' end,reason='IPCP_UP',elapsed=3,seen=true}
run{name='other WAN lease rejected',owned=function() return true end,lease=function() return 'pppoe-wan 10.0.0.2 10.0.0.1' end,reason='TIMEOUT',elapsed=12,seen=true}
assert(p.ppp_result('','',{reason='PROCESS_NOT_OBSERVED'})=='PPPD_START_NOT_CONFIRMED_EMPTY_LOG');checks=checks+1
assert(p.ppp_result('','',{reason='PROCESS_EXITED'})=='PPPD_EXITED_WITHOUT_LOG');checks=checks+1
assert(p.ppp_result('','',{reason='TIMEOUT'})=='PPPD_NO_LOG_BEFORE_TIMEOUT');checks=checks+1
assert(p.ppp_result('unrecognized option ifname','')=='PPPD_CONFIGURATION_OR_PLUGIN_ERROR');checks=checks+1
assert(p.ppp_result('PAP authentication failed','',{reason='PROCESS_EXITED'})=='AUTH_REJECTED');checks=checks+1
assert(p.ppp_result('','malformed lease')~='IPCP_UP_ROUTED_INTERNET_NOT_YET_PROVEN');checks=checks+1
local f=assert(io.open(base..'/field.lua','r'));local source=f:read('*a');f:close()
local expr=assert(source:match("private%(root%.%.'/ppp%-launch',([^\n]+)%)"));local generated=assert(loadstring("local root='/tmp/fixture';return "..expr))()
assert(generated=='#!/bin/sh\ntrap "" HUP\nexec /usr/sbin/pppd file /tmp/fixture/ppp.options\n');checks=checks+1
local body=assert(source:match('(local function alive.-)local function stop_pid'))
local files={['/fixture.pid']='123\n'};local match=assert(loadstring('local read=...; '..body..';return alive'))(function(path) return files[path] or '' end)
local needles={'file\0/tmp/test/ppp.options\0','/bin/sh\0/tmp/test/ppp-launch\0'}
files['/proc/123/cmdline']='/usr/sbin/pppd\0file\0/tmp/test/ppp.options\0';assert(match('/fixture.pid',needles)==123);checks=checks+1
files['/proc/123/cmdline']='/bin/sh\0/tmp/test/ppp-launch\0';assert(match('/fixture.pid',needles)==123);checks=checks+1
files['/proc/123/cmdline']='/usr/sbin/pppd\0file\0/tmp/test/ppp.options-other\0';assert(not match('/fixture.pid',needles));checks=checks+1
files['/proc/123/cmdline']='';assert(not match('/fixture.pid',needles));checks=checks+1
files['/proc/123/cmdline']='/usr/bin/lua\0/fixture/field.lua\0';assert(match('/fixture.pid','/fixture/field.lua')==123);checks=checks+1
print('PPP_WAIT_SELFTEST_OK '..checks..'; delayed startup reproduced; no process/network started')
