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
-- Vendor tool in the DSL runtime made by prepare.sh (historical name, not a
-- test folder; see hg633dsl.lua).
local function tri(cmd) return run('/tmp/hg633-dsl-test/stock/bin/tricmd '..cmd) end
local function uptime() return tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+')) or 0 end
local function resync(value,cfg)
 close_ppp();tri('dsl-line disable');phy(value);tri('dsl-line enable')
 local deadline=uptime()+120
 repeat
  if tri('get-dsl-status'):find('state: ShowTime',1,true) then
   require('luci.model.hg633wan').program(cfg)
   if cfg.protocol=='bridge' then return end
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
function set(value)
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
  assert(fs.mkdir(dir,'700') or fs.access(dir),'Cannot create SNR settings directory')
  -- DSL bridge: the PPP session belongs to the downstream router. The target
  -- is saved first and the line retrains with it; there is no verification
  -- and no automatic return to the previous target.
  if bridge then
   lan.atomic(dir..'/target',value..'\n')
   local synced,why=true,nil
   if original~=value then synced,why=pcall(resync,value,cfg) end
   local read,current=pcall(phy)
   return {saved=value,runtime=read and current or 'changing',internet='bridge',warning=not synced and tostring(why) or nil}
  end
  if original~=value then resync(value,cfg) end
  assert((fs.readfile('/tmp/hg633-routing/wan.state') or ''):find('CONNECTED',1,true) and sys.call('ping -I pppoe-wan -c 2 -W 2 1.1.1.1 >/dev/null 2>&1')==0,'Internet verification failed before save')
  local current=phy();assert(current==value,'SNR changed before save')
  lan.atomic(dir..'/target',value..'\n')
  return {saved=value,runtime=current,internet='verified'}
 end)
 if not ok and not bridge and original and validate(original) then
  local restored,why=pcall(resync,original,cfg)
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
 q.state='APPLYING';webwrite(q)
 local ok,result=pcall(set,q.target)
 q.state=ok and 'COMMITTED' or (tostring(result):find('ROLLBACK FAILED',1,true) and 'RECOVERY_FAILED' or 'FAILED_ROLLED_BACK')
 q.error=not ok and tostring(result) or nil
 webwrite(q);fs.rmdir(web..'/lock')
 return ok
end
