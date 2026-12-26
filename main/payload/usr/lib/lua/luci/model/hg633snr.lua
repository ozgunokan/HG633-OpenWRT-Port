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
local function rates()
 local ok,text=pcall(tri,'get-dsl-status')
 if not ok or not text:find('state: ShowTime',1,true) then return {} end
 return {down=tonumber(text:match('Downstream current rate:%s*(%d+)')),up=tonumber(text:match('Upstream current rate:%s*(%d+)'))}
end
-- Retrain with the new target. The line and the WAN are always brought back,
-- whatever fails in between; the first problem is returned as a warning.
local function resync(value,cfg)
 local first
 local function step(fn,...)
  local ok,why=pcall(fn,...)
  if not ok and not first then first=(tostring(why):gsub('^[^:]*%.lua:%d+: ','')) end
  return ok
 end
 step(close_ppp)
 if step(tri,'dsl-line disable') then step(phy,value) end
 if not step(tri,'dsl-line enable') then nx.nanosleep(2,0);step(tri,'dsl-line enable') end
 local deadline,synced=uptime()+120,false
 repeat
  local ok,text=pcall(tri,'get-dsl-status')
  synced=ok and text:find('state: ShowTime',1,true)~=nil
  if not synced then nx.nanosleep(2,0) end
 until synced or uptime()>=deadline
 if not synced and not first then first='The DSL line did not synchronize within 120 seconds. The target is saved; the line keeps trying.' end
 -- pppd keeps redialling by itself, so the WAN is started even without sync.
 step(require('luci.model.hg633wan').program,cfg,{restart=true})
 return first,synced
end
-- The target is saved first and always stays: no Internet test and no
-- automatic return to the previous target, in every WAN mode.
function set(value)
 assert(validate(value),'Select Auto (0) or an integer from 1 to 45')
 local cfg=require('luci.model.hg633wan').read()
 local active=cfg.uplink=='dsl' and cfg.dsl_mode=='vdsl' and (cfg.protocol=='pppoe' or cfg.protocol=='bridge') and cfg.enabled=='1'
 assert(not fs.access('/tmp/hg633-dsl-field/monitor.pid'),'Stop the field test before changing SNR')
 assert(fs.access(helper),'SNR helper is missing')
 assert(fs.mkdir(lock,'700'),'SNR operation already running')
 local ok,result=pcall(function()
  assert(fs.mkdir(dir,'700') or fs.access(dir),'Cannot create SNR settings directory')
  local r={from=saved()}
  lan.atomic(dir..'/target',value..'\n');r.saved=value
  if not fs.access('/sys/module/tri_ctl') then
   r.runtime='inactive';r.warning='Saved. The DSL line is not running; the target is used when it starts.'
   return r
  end
  nx.nanosleep(3,0) -- the read-only query wrapper now excludes new diagnostics
  local read,current=pcall(phy)
  if not active then
   -- No DSL WAN to interrupt: the next training uses the new value.
   local done,why=pcall(phy,value)
   r.runtime=done and value or 'Unavailable';r.warning=not done and tostring(why) or nil
   return r
  end
  if not read or current~=value then
   local before=rates()
   local warning,synced=resync(value,cfg)
   r.warning=warning
   if synced then
    local after=rates()
    r.down_before,r.up_before,r.down_after,r.up_after=before.down,before.up,after.down,after.up
   end
   read,current=pcall(phy)
  end
  r.runtime=read and current or 'Unavailable'
  return r
 end)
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
 s.id=q and q.id or '';s.state=q and q.state or 'IDLE';s.error=q and q.error or nil;s.warning=q and q.warning or nil;s.last=q and q.state=='COMMITTED' and q.last or nil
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
 q.state=ok and 'COMMITTED' or 'FAILED_ROLLED_BACK' -- the dialog's name for "failed"
 q.error=not ok and tostring(result) or nil
 if ok then
  q.warning=result.warning
  q.last={from=result.from,to=q.target,down_before=result.down_before,up_before=result.up_before,down_after=result.down_after,up_after=result.up_after}
 end
 webwrite(q);fs.rmdir(web..'/lock')
 return ok
end
