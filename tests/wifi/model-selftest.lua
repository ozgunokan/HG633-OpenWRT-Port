-- Deterministic model tests: no radio commands or actual filesystem mutations.
local clock,mode=0,'normal'
local fakefs={readfile=function(p) if p=='/proc/uptime' then return tostring(clock) end;if p=='/tmp/hg633-wifi/cac.started' then return '0' end;if p:match('/revert$') and mode=='cancel' then return 'test' end end,access=function(p) return mode=='superseded' end}
local fakesys={call=function(cmd) assert(cmd=='sleep 1');clock=clock+1;return 0 end}
package.loaded['nixio.fs']=fakefs;package.loaded['luci.sys']=fakesys
local m=dofile(arg[1]) or package.loaded['luci.model.hg633wifi']
assert(m)
m.atomic=function() end
local cfg={wl1={enabled='1',channel='52',country='PA',dfs_protection='1'}}
local count=0
local function check(name,kind,expected,reason)
 clock=0;mode=kind
 m.runtime=function()
  local r={channel=tonumber(cfg.wl1.channel),radar=0,dfs=0,cac=1,txpaused=clock>=m.cac_seconds(cfg.wl1) and 0 or 1}
  if kind=='radar' then r.radar=1 elseif kind=='channel' then r.channel=48 elseif kind=='early' then r.txpaused=0 elseif kind=='dfs_disabled' then r.dfs=1 elseif kind=='timeout' then r.txpaused=1 elseif kind=='unknown' then r.txpaused=nil end
  return r
 end
 local ok,why=m.wait_cac(cfg,'test',nil,kind=='superseded');assert(ok==expected and why==reason,name..': '..tostring(why));count=count+1
end
check('ordinary CAC','normal',true)
check('radar','radar',false,'channel_changed')
check('channel switch','channel',false,'channel_changed')
check('early finish','early',false,'cac_ended_early')
check('DFS disabled','dfs_disabled',false,'dfs_disabled')
check('timeout','timeout',false,'cac_timeout')
check('invalid state','unknown',false,'unknown_cac_state')
check('cancelled','cancel',false,'cancelled')
check('superseded','superseded',false,'superseded')
cfg.wl1.channel='124';assert(m.cac_seconds(cfg.wl1)==602);check('weather CAC','normal',true)
local defaults=m.defaults({wl0={},wl1={country='TR'}});assert(defaults.wl0.country=='PA' and defaults.wl1.country=='TR');count=count+1
local r={enabled='1',country='PA',channel='140',width='80',dfs='1',encryption='wpa2',cipher='ccmp',dfs_protection='1'};assert(not m.occupied('wl1',r));count=count+1
r.channel='52';assert(m.occupied('wl1',r));count=count+1
local a,b=m.allowed('wl1','PA','1','1'),m.allowed('wl1','TR','1','1');assert(#a==#b);for i,v in ipairs(a) do assert(v==b[i]) end;count=count+1
local d=m.defaults({wl0={},wl1={dfs='0',dfs_protection='0'}});assert(d.wl1.dfs=='1' and d.wl1.dfs_protection=='0');count=count+1
local all=m.allowed('wl1','PA');local found=false;for _,ch in ipairs(all) do if ch==140 then found=true end end;assert(found);count=count+1
print('WIFI_MODEL_TESTS_PASSED '..count..'; no hardware access')

assert(m.cac_seconds({enabled='1',channel='100',country='PA',dfs_protection='0'})==0)
assert(m.cac_seconds({enabled='1',channel='100',country='PA',dfs_protection='1'})==62)
assert(m.defaults({wl0={},wl1={}}).wl1.dfs_protection=='1')
print('RADAR_PROFILE_MISSING_DEFAULT_ON_EXPLICIT_OFF_AND_CAC_TIMING_PASSED')
