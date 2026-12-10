-- HG633 1.02.39 / G3_01.52.09 qualified training control, not SNR telemetry.
module('luci.model.hg633snr',package.seeall)
local fs=require 'nixio.fs'
local nx=require 'nixio'
local sys=require 'luci.sys'
local lan=require 'luci.model.hg633lan'
local dir='/etc/hg633/dsl-snr'
local helper='/usr/sbin/hg633-dsl-phy'
local lock='/tmp/hg633-snr-operation'
local base='/usr/share/hg633-dsl-runtime'
local function run(command,seconds)
 local text=sys.exec('sh '..lan.quote(base..'/exec.sh')..' '..(seconds or 5)..' /bin/sh -c '..lan.quote(command..'; printf "\\nSNR_EXIT=%s\\n" "$?"')..' 2>&1')
 assert(text:match('SNR_EXIT=0') and not text:find('FIELD_COMMAND_TIMEOUT',1,true),'SNR operation failed: '..text:sub(-600))
 return text
end
local function phy(value)
 local text=run(helper..(value and ' --set '..value or ' --get'))
 local raw=text:match('PHY_APPLIED[^\n]*training_margin_raw=(%d+)') or text:match('PHY_CONFIG[^\n]*training_margin_raw=(%d+)')
 assert(raw and (not value or raw==value),'SNR PHY readback mismatch')
 return raw
end
function validate(v)
 if type(v)~='string' or not v:match('^%d%d?$') then return false end
 local n=tonumber(v);return n>=0 and n<=45 and tostring(n)==v
end
function saved()
 local v=fs.readfile(dir..'/target')
 if not v then return '0' end
 v=v:match('^(%d+)\n?$');assert(validate(v),'Invalid saved SNR target');return v
end
function status() return {saved=saved(),runtime=fs.access(lock) and 'changing' or phy(),note='Training target; the reported average SNR can be vendor-normalized.'} end
-- Called only after runtime preparation, before its first DSL enable.
function startup()
 local v=saved();if v=='0' then return end
 assert(fs.access(helper),'SNR helper is missing')
 assert(fs.mkdir(lock,'700'),'SNR operation already running')
 nx.nanosleep(3,0) -- let an already-running bounded diagnostic finish
 local ok,why=pcall(phy,v);fs.rmdir(lock);assert(ok,why)
end
local function close_ppp()
 local t=require 'luci.model.hg633time'
 local file='/tmp/hg633-routing/wan.started.pid'
 local cmd='/usr/sbin/pppd file /tmp/hg633-routing/ppp.options'
 local p=t.ownedpid(file,cmd)
 if p then
  assert(nx.kill(p,15),'Could not close owned PPP')
  for i=1,80 do if not t.ownedpid(file,cmd) then return end;nx.nanosleep(0,250000000) end
  error('PPP did not close before SNR change')
 end
end
local function tri(cmd) return run('/tmp/hg633-dsl-test/stock/bin/tricmd '..cmd) end
local function uptime() return tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+')) or 0 end
-- DSL bridge: the PPP session belongs to the downstream router, so the modem
-- can only see frames crossing its bridge. Both ports must receive traffic
-- again: the provider side (PPPoE replies) and LAN4 (the router itself).
local bridgestate='/tmp/hg633-dsl-bridge/state.json'
local function bridge_rx()
 local s=require('luci.model.hg633jsonlib').decode(fs.readfile(bridgestate) or 'null')
 assert(type(s)=='table' and s.ready and type(s.lower)=='string' and type(s.child)=='string','DSL bridge is not ready')
 local function rx(d) return tonumber((fs.readfile('/sys/class/net/'..d..'/statistics/rx_packets') or ''):match('%d+')) or 0 end
 return rx(s.lower),rx(s.child)
end
function bridge_verify(seconds)
 local a,b=bridge_rx()
 for i=1,seconds or 90 do
  nx.nanosleep(1,0)
  local c,d=bridge_rx()
  if c-a>=10 and d-b>=10 then return true end
 end
 error('SNR change: no provider traffic through the DSL bridge; check PPPoE on the downstream router')
end
local function resync(value,cfg,verify)
 close_ppp();tri('dsl-line disable');phy(value);tri('dsl-line enable')
 local deadline=uptime()+120
 repeat
  if tri('get-dsl-status'):find('state: ShowTime',1,true) then
   require('luci.model.hg633wan').program(cfg)
   if cfg.protocol=='bridge' then bridge_rx();if verify~=false then bridge_verify() end;return end
   for i=1,20 do
    if (fs.readfile('/tmp/hg633-routing/wan.state') or ''):find('CONNECTED',1,true) then
     if sys.call('ping -I pppoe-wan -c 2 -W 2 1.1.1.1 >/dev/null 2>&1')==0 then return end
    end
    nx.nanosleep(1,0)
   end
   error('SNR change: PPP/Internet verification failed')
  end
  nx.nanosleep(2,0)
 until tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+'))>=deadline
 error('SNR change: DSL sync timeout')
end
-- confirm: optional callback for DSL bridge mode, called after the bridge
-- carries traffic again; it raises an error when the user does not keep the
-- new target, which restores the previous one.
function set(value,confirm)
 assert(validate(value),'Select Auto (0) or an integer from 1 to 45')
 local cfg=require('luci.model.hg633wan').read()
 local bridge=cfg.protocol=='bridge'
 assert(cfg.uplink=='dsl' and cfg.dsl_mode=='vdsl' and (cfg.protocol=='pppoe' or bridge) and cfg.enabled=='1','Active VDSL PPPoE or DSL bridge profile required')
 assert(not fs.access('/tmp/hg633-dsl-field/monitor.pid'),'Stop the field test before changing SNR')
 assert(fs.access(helper),'SNR helper is missing')
 assert(fs.mkdir(lock,'700'),'SNR operation already running')
 local original
 nx.nanosleep(3,0) -- the read-only query wrapper now excludes new diagnostics
 local ok,result=pcall(function()
  original=phy();assert(validate(original),'Unqualified active SNR setting')
  if original~=value then resync(value,cfg);if bridge and confirm then confirm() end end
  assert(fs.mkdir(dir,'700') or fs.access(dir),'Cannot create SNR settings directory')
  if bridge then
   assert((fs.readfile('/tmp/hg633-routing/wan.state') or ''):find('BRIDGED',1,true),'DSL bridge stopped before save');bridge_rx()
  else
   assert((fs.readfile('/tmp/hg633-routing/wan.state') or ''):find('CONNECTED',1,true) and sys.call('ping -I pppoe-wan -c 2 -W 2 1.1.1.1 >/dev/null 2>&1')==0,'Internet verification failed before save')
  end
  local current=phy();assert(current==value,'SNR changed before save')
  lan.atomic(dir..'/target',value..'\n')
  return {saved=value,runtime=current,internet=bridge and 'bridge' or 'verified'}
 end)
 if not ok and original and validate(original) then
  -- The restored target needs DSL sync and a forwarding bridge only: the
  -- downstream router may itself be the reason the change failed.
  local restored,why=pcall(resync,original,cfg,false)
  if not restored then result=tostring(result)..'; ROLLBACK FAILED: '..tostring(why) end
 end
 fs.rmdir(lock);assert(ok,result);return result
end

-- Browser changes are queued so a full DSL retrain never holds an HTTP request.
local web='/tmp/hg633-snr-web'
local codec=require 'luci.model.hg633jsonlib'
local function webread()
 local text=fs.readfile(web..'/state.json');if not text then return nil end
 local d=codec.decode(text);assert(type(d)=='table' and type(d.id)=='string' and d.id:match('^%x+$') and #d.id==32 and validate(d.target),'Invalid SNR operation state')
 return d
end
local function webwrite(d) lan.atomic(web..'/state.json',codec.encode(d)) end
function webstatus()
 local ok,s=pcall(status)
 if not ok then s={saved=saved(),runtime=fs.access(lock) and 'changing' or 'Unavailable'} end
 local q=webread()
 s.id=q and q.id or '';s.state=q and q.state or 'IDLE';s.error=q and q.error or nil
 if q and q.state=='AWAITING_USER' and tonumber(q.deadline) then s.remaining=math.max(0,math.floor(tonumber(q.deadline)-uptime())) end
 s.settings=require('luci.model.hg633changes').config('snr',{target=s.saved})
 return s
end
function queue(value)
 assert(validate(value),'Select Auto or an integer from 1 to 45')
 assert(fs.access('/usr/sbin/hg633-snr-apply'),'SNR worker is not installed')
 assert(fs.mkdir(web,'700') or fs.access(web),'Cannot create SNR operation directory')
 assert(fs.mkdir(web..'/lock','700'),'An SNR change is already running')
 local ok,d=pcall(function()
  local q={id=sys.uniqueid(16),target=value,state='QUEUED'}
  assert(q.id:match('^%x+$') and #q.id==32,'Invalid operation ID')
  webwrite(q)
  assert(sys.call('PATH=/usr/sbin:/usr/bin:/sbin:/bin /usr/sbin/hg633-snr-apply '..lan.quote(q.id)..' >'..web..'/worker.log 2>&1 </dev/null &')==0,'Cannot start SNR worker')
  return {id=q.id,state=q.state}
 end)
 if not ok then fs.rmdir(web..'/lock');error(d) end
 return d
end
function runtask(id)
 assert(type(id)=='string' and id:match('^%x+$') and #id==32,'Invalid operation ID')
 local q=assert(webread());assert(q.id==id and q.state=='QUEUED','SNR operation changed')
 q.state='APPLYING';webwrite(q);fs.unlink(web..'/decision')
 -- DSL bridge: the user keeps the target after checking the downstream
 -- router's Internet access; no answer within 120 seconds restores it.
 local function confirm()
  q.state='AWAITING_USER';q.deadline=uptime()+120;webwrite(q)
  repeat
   local d=fs.readfile(web..'/decision') or ''
   if d==id..' keep\n' then break end
   if d==id..' revert\n' then q.state='APPLYING';q.deadline=nil;webwrite(q);error('Reverted by the user') end
   nx.nanosleep(1,0)
  until uptime()>=q.deadline
  local kept=(fs.readfile(web..'/decision') or '')==id..' keep\n'
  q.state='APPLYING';q.deadline=nil;webwrite(q);fs.unlink(web..'/decision')
  assert(kept,'Not confirmed within 120 seconds')
 end
 local ok,result=pcall(set,q.target,confirm)
 q.state=ok and 'COMMITTED' or (tostring(result):find('ROLLBACK FAILED',1,true) and 'RECOVERY_FAILED' or 'FAILED_ROLLED_BACK')
 q.error=not ok and tostring(result) or nil
 webwrite(q);fs.unlink(web..'/decision');fs.rmdir(web..'/lock')
 return ok
end
function decide(id,action)
 assert(type(id)=='string' and id:match('^%x+$') and #id==32 and (action=='keep' or action=='revert'),'Invalid SNR confirmation')
 local q=assert(webread(),'No SNR change is running')
 assert(q.id==id and q.state=='AWAITING_USER','The SNR change is not waiting for confirmation')
 lan.atomic(web..'/decision',id..' '..action..'\n')
 return {id=id,state=q.state}
end
