-- Firmware updates page helpers that live outside the protected updater
-- files (paths containing "firmware" are never replaced by any update):
--  * optional factory reset with the update (a small flag naming the prepared
--    update journal; the reset runs during the first start of the updated
--    software, hg633updatefinish.early_reset),
--  * the shipped release name,
--  * free space before an update,
--  * preparing the uploaded update in a background job, so a closed page or
--    an HTTP timeout cannot cut the preparation off half way.
module('luci.controller.hg633fwreset',package.seeall)
RELEASE='clean-52-candidate-20261127-r20'
FLAG='/etc/hg633/reset-after-update'
function index()
 entry({'admin','hg633_fwreset'},call('set')).leaf=true
 entry({'admin','hg633_fwreset_status'},call('status')).leaf=true
 entry({'admin','hg633_fwspace'},call('space')).leaf=true
 entry({'admin','hg633_fwprepare'},call('prepare')).leaf=true
 entry({'admin','hg633_fwprepare_status'},call('prepare_status')).leaf=true
end
local fs=require 'nixio.fs'
local http=require 'luci.http'
local JOB='/tmp/hg633-fwprep'
local LOCK='/tmp/hg633-network-change.lock'
local function ctx() return require('luci.dispatcher').context end
local function json(d,c) if c then http.status(c) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.model.hg633upgradejson').encode(d)) end
local function clean(e) return (tostring(e):gsub('^[^:]*%.lua:%d+: ','')) end
local function post(query)
 local c=ctx();return http.getenv('REQUEST_METHOD')=='POST' and c.authuser=='root' and c.urltoken and c.urltoken.stok and http.formvalue('token',query)==c.urltoken.stok
end
function status()
 local id=(fs.readfile(FLAG) or ''):match('^(%x+)%s*$')
 json({reset_id=id or '',release=RELEASE})
end
function set()
 if not post() then json({error='Authenticated POST required'},403);return end
 local id=http.formvalue('id') or ''
 local ok,err=pcall(function()
  assert(id:match('^%x+$') and #id==32,'Invalid update transaction')
  local fw=require 'luci.model.hg633firmware'
  assert(fw.state()=='PREPARED' and fw.journal().id==id,'No verified update is ready')
  if http.formvalue('reset')=='1' then
   require('luci.model.hg633upgrade').atomic(FLAG,id);assert(require('luci.sys').call('sync')==0)
  else fs.unlink(FLAG) end
 end)
 if ok then json({reset_id=(fs.readfile(FLAG) or ''):match('^(%x+)') or ''}) else json({error=clean(err)},409) end
end

-- Free space ---------------------------------------------------------------
-- The update needs room for the new and the current MAIN images plus changed
-- files. An interrupted preparation (staging/) is always removed; the recovery
-- copy of the release before the current one (previous/, kept only for manual
-- UART recovery) is removed when space is short. The update being installed
-- keeps its own rollback.
local MAIN=4325376
local function free() return require('luci.model.hg633updatefinish').free() end
-- minimum: images only (every update); worst case: every file changes.
function needed(size) return 2*MAIN+4194304+1048576,2*MAIN+4194304+2*math.max(0,size-MAIN)+1048576 end
function make_space(size,owned)
 local need,worst=needed(size)
 local fw=require 'luci.model.hg633firmware';local st=fw.state();local base=fw.base();local before=free()
 local idle=(st=='IDLE' or st=='ROLLED_BACK') and (owned or not fs.access(LOCK))
 if idle and fs.access(base..'/staging') then
  assert(require('luci.sys').call("rm -rf '"..base.."/staging' && sync")==0,'Could not remove an interrupted update')
 end
 if idle and free()<worst then
  assert(require('luci.sys').call("rm -rf '"..base.."/previous' && sync")==0,'Could not remove the old recovery copy')
 end
 -- The updater makes the exact check with the files that really change.
 local f=free();return {free=f,need=need,freed=f-before,ok=f>=need}
end
function space()
 if not post() then json({error='Authenticated POST required'},403);return end
 local size=tonumber(http.formvalue('size') or '')
 if not size or size<=0 or size>12845068 or size%1~=0 then json({error='Invalid update size'},400);return end
 local ok,r=pcall(make_space,size)
 if ok then json(r) else json({error=clean(r)},409) end
end

-- Background preparation -----------------------------------------------------
local function writejob(t)
 require('luci.model.hg633upgrade').atomic(JOB..'/status',require('luci.model.hg633upgradejson').encode(t),420)
end
local function readjob()
 local ok,t=pcall(function() return require('luci.model.hg633upgradejson').decode(fs.readfile(JOB..'/status') or '') end)
 if not ok or type(t)~='table' then return {state='IDLE'} end
 if t.state=='PREPARING' then
  local pid=(fs.readfile(JOB..'/pid') or ''):match('^(%d+)')
  if pid and not fs.access('/proc/'..pid) then t={state='FAILED',error='The update preparation stopped unexpectedly. Try again.'};writejob(t);fs.rmdir(LOCK) end
 end
 return t
end
function prepare()
 if not post(true) then json({error='Authenticated POST required'},403);return end
 local fw=require 'luci.model.hg633firmware'
 if not fw.available() then json({error='Maintenance bootstrap must be installed before kernel firmware updates'},409);return end
 local length=tonumber(http.getenv('CONTENT_LENGTH'));if not length or length<1 or length>12850000 then json({error='HG633 firmware must be under 12.25 MiB'},413);return end
 local sha=http.formvalue('sha256',true) or ''
 if not sha:match('^%x+$') or #sha~=64 then json({error='Enter the firmware SHA256'},400);return end
 if fs.access(fw.pending()) and fw.state()~='ROLLED_BACK' then json({error='Another firmware update is pending'},409);return end
 if not fs.mkdir(LOCK,700) then json({error='Another network/update operation is pending'},409);return end
 local sys=require 'luci.sys';sys.call("rm -rf '"..JOB.."'");fs.mkdir(JOB,700)
 local path=JOB..'/upload.bin';local output,count,size=nil,0,0
 local ok,err=pcall(function()
  http.setfilehandler(function(meta,chunk,eof)
   assert(meta.name=='package','Only one firmware package is accepted')
   if not output then count=count+1;assert(count==1,'Multiple uploads rejected');output=assert(require('nixio').open(path,'w',600)) end
   if chunk then size=size+#chunk;assert(size<=12845068,'Firmware too large');assert(output:writeall(chunk)) end
   if eof then output:close();output=nil end
  end)
  http.formvalue('unused');assert(count==1 and not output,'Incomplete firmware upload')
  local app=require 'luci.model.hg633upgrade'
  app.atomic(JOB..'/sha',sha:lower(),384);app.atomic(JOB..'/owner',ctx().authsession or '',384)
  writejob({state='PREPARING'})
  assert(sys.call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.dispatcher]];require[[luci.controller.hg633fwreset]].worker()\"' >"..JOB.."/worker.log 2>&1 </dev/null &")==0,'Could not start the update preparation')
 end)
 if output then output:close() end
 if not ok then fs.unlink(path);fs.rmdir(LOCK);writejob({state='FAILED',error=clean(err)});json({error=clean(err)},400);return end
 json({state='PREPARING'})
end
function worker()
 local fw=require 'luci.model.hg633firmware';local app=require 'luci.model.hg633upgrade'
 app.atomic(JOB..'/pid',tostring(require('nixio').getpid()),420)
 local path=JOB..'/upload.bin'
 local ok,r=pcall(function()
  local st=assert(fs.stat(path),'Upload missing')
  make_space(st.size,true)
  local j=fw.prepare(path,(fs.readfile(JOB..'/sha') or ''):match('^(%x+)'))
  app.atomic(fw.pending()..'/owner',fs.readfile(JOB..'/owner') or '')
  return {id=j.id,state='PREPARED',release=j.release,files=#j.files,kind='firmware',available=true}
 end)
 fs.unlink(path);fs.unlink(JOB..'/owner');fs.unlink(JOB..'/sha')
 if ok then writejob(r) else fs.rmdir(LOCK);writejob({state='FAILED',error=clean(r)}) end
end
function prepare_status()
 if ctx().authuser~='root' then json({error='Authentication required'},403);return end
 json(readjob())
end
