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
RELEASE='clean-52-candidate-20261128-r27'
FLAG='/etc/hg633/reset-after-update'
function index()
 entry({'admin','hg633_fwreset'},call('set')).leaf=true
 entry({'admin','hg633_fwreset_status'},call('status')).leaf=true
 entry({'admin','hg633_fwspace'},call('space')).leaf=true
 entry({'admin','hg633_fwprepare'},call('prepare')).leaf=true
 entry({'admin','hg633_fwprepare_status'},call('prepare_status')).leaf=true
 entry({'admin','hg633_storage_status'},call('storage_status')).leaf=true
 entry({'admin','hg633_storage_expand'},call('storage_expand')).leaf=true
 entry({'admin','hg633_fwcheck'},call('online_check')).leaf=true
 entry({'admin','hg633_fwonline'},call('online_install')).leaf=true
end
local fs=require 'nixio.fs'
local http=require 'luci.http'
local JOB='/tmp/hg633-fwprep'
local LOCK='/tmp/hg633-network-change.lock'
local function ctx() return require('luci.dispatcher').context end
local function json(d,c) if c then http.status(c) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.model.hg633jsonlib').encode(d)) end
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
 require('luci.model.hg633upgrade').atomic(JOB..'/status',require('luci.model.hg633jsonlib').encode(t),420)
end
local function readjob()
 local ok,t=pcall(function() return require('luci.model.hg633jsonlib').decode(fs.readfile(JOB..'/status') or '') end)
 if not ok or type(t)~='table' then return {state='IDLE'} end
 if t.state=='PREPARING' or t.state=='DOWNLOADING' then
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
-- Verify and stage the package at path (shared by upload and online install).
local function stage(path,sha,owner)
 local fw=require 'luci.model.hg633firmware';local app=require 'luci.model.hg633upgrade'
 local st=assert(fs.stat(path),'Upload missing')
 make_space(st.size,true)
 if extended() then
  local n=tonumber((package_release(path) or ''):match('%-r(%d+)%-'))
  assert(n and n>=21,'This firmware does not support the expanded storage; the router could not start with it. Use r21 or newer.')
 end
 local j=fw.prepare(path,sha)
 app.atomic(fw.pending()..'/owner',owner or '')
 return j
end
function worker()
 local fw=require 'luci.model.hg633firmware';local app=require 'luci.model.hg633upgrade'
 app.atomic(JOB..'/pid',tostring(require('nixio').getpid()),420)
 local path=JOB..'/upload.bin'
 local ok,r=pcall(function()
  local j=stage(path,(fs.readfile(JOB..'/sha') or ''):match('^(%x+)'),fs.readfile(JOB..'/owner'))
  return {id=j.id,state='PREPARED',release=j.release,files=#j.files,kind='firmware',available=true}
 end)
 fs.unlink(path);fs.unlink(JOB..'/owner');fs.unlink(JOB..'/sha')
 if ok then writejob(r) else fs.rmdir(LOCK);writejob({state='FAILED',error=clean(r)}) end
end

-- Online updates ---------------------------------------------------------------
-- GET: the last check of the signed firmware channel. POST: check again in
-- the background. hg633_fwonline (POST) downloads the offered release,
-- verifies and stages it like an uploaded package and installs it at once:
-- pressing Install is the confirmation; the router restarts and the update
-- completes by itself after startup.
function online_check()
 if ctx().authuser~='root' then json({error='Authentication required'},403);return end
 local finish=require 'luci.model.hg633updatefinish'
 if http.getenv('REQUEST_METHOD')=='POST' then
  if not post() then json({error='Authenticated POST required'},403);return end
  if require('luci.sys').call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.model.hg633updatefinish]].channel_check()\"' >/dev/null 2>&1 </dev/null &")~=0 then json({error='Could not start the check.'},500);return end
  require('nixio').nanosleep(0,300000000)
 end
 json(finish.channel_status())
end
function online_install()
 if not post() then json({error='Authenticated POST required'},403);return end
 local fw=require 'luci.model.hg633firmware'
 if not fw.available() then json({error='Maintenance bootstrap must be installed before kernel firmware updates'},409);return end
 if require('luci.model.hg633updatefinish').channel_status().state~='AVAILABLE' then json({error='No newer firmware is available. Check for updates first.'},409);return end
 if fs.access(fw.pending()) and fw.state()~='ROLLED_BACK' then json({error='Another firmware update is pending'},409);return end
 if not fs.mkdir(LOCK,700) then json({error='Another network/update operation is pending'},409);return end
 local sys=require 'luci.sys';sys.call("rm -rf '"..JOB.."'");fs.mkdir(JOB,700)
 require('luci.model.hg633upgrade').atomic(JOB..'/owner',ctx().authsession or '',384)
 writejob({state='DOWNLOADING'})
 if sys.call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.dispatcher]];require[[luci.controller.hg633fwreset]].online_worker()\"' >"..JOB.."/worker.log 2>&1 </dev/null &")~=0 then
  fs.rmdir(LOCK);writejob({state='FAILED',error='Could not start the download.'});json({error='Could not start the download.'},500);return
 end
 json({state='DOWNLOADING'})
end
-- Automatic update (hg633opkg.auto_update): the Install button's path
-- without a browser session; returns the job state or nil, error.
function auto_install()
 local fw=require 'luci.model.hg633firmware'
 if not fw.available() then return nil,'Maintenance bootstrap is not installed' end
 if require('luci.model.hg633updatefinish').channel_status().state~='AVAILABLE' then return nil,'No newer firmware' end
 if fs.access(fw.pending()) and fw.state()~='ROLLED_BACK' then return nil,'Another firmware update is pending' end
 if not fs.mkdir(LOCK,700) then return nil,'Another network/update operation is running' end
 require('luci.sys').call("rm -rf '"..JOB.."'");fs.mkdir(JOB,700)
 require('luci.model.hg633upgrade').atomic(JOB..'/owner','',384)
 writejob({state='DOWNLOADING'})
 online_worker()
 local j=readjob();if j.state=='FAILED' then return nil,j.error end
 return j
end
function online_worker(download)
 local fw=require 'luci.model.hg633firmware';local app=require 'luci.model.hg633upgrade';local sys=require 'luci.sys'
 app.atomic(JOB..'/pid',tostring(require('nixio').getpid()),420)
 local path=JOB..'/upload.bin'
 local ok,r=pcall(function()
  local sha,bytes,release=(download or require('luci.model.hg633updatefinish').channel_download)(path)
  writejob({state='PREPARING',release=release})
  local j=stage(path,sha,fs.readfile(JOB..'/owner'))
  fs.unlink(FLAG)
  fw.state('QUEUED')
  assert(sys.call('lua /usr/sbin/hg633-firmware --apply-staged > /tmp/hg633-firmware-worker.log 2>&1 </dev/null &')==0,'Could not start the installer')
  return {id=j.id,state='INSTALLING',release=j.release,files=#j.files,kind='firmware',available=true}
 end)
 fs.unlink(path);fs.unlink(JOB..'/owner')
 if ok then writejob(r) else
  pcall(function() if fw.state()=='PREPARED' then fw.cancel() end end)
  fs.rmdir(LOCK);writejob({state='FAILED',error=clean(r)})
 end
end
-- OpenWrt companion (hg633api/update) -------------------------------------------
-- In DSL bridge mode this router has no Internet. The companion router fetches
-- the signed channel and the package from GitHub and serves them over plain
-- HTTP on the management VLAN; everything is verified here as for an online
-- update: channel signature, newer release, running kernel, size, SHA256.
local function companion_download(base,path)
 local finish=require 'luci.model.hg633updatefinish';local sys=require 'luci.sys'
 local q=require('luci.model.hg633lan').quote
 local dir=JOB..'/companion';sys.call("rm -rf '"..dir.."'");fs.mkdir(dir,700)
 -- busybox wget -T bounds reads only; a stopped watchdog bounds the connect.
 local function get(name,dst,max,secs)
  fs.unlink(dst)
  assert(sys.call('U='..q(base..name)..' D='..q(dst)..' T='..secs..' sh -c \'/usr/bin/wget -q -T 30 -O "$D" "$U" & p=$!; (sleep $T; kill $p) >/dev/null 2>&1 & k=$!; wait $p; r=$?; kill $k 2>/dev/null; exit $r\' >/dev/null 2>&1')==0,'Could not download '..name..' from the companion router')
  local st=fs.stat(dst);assert(st and st.size>0 and st.size<=max,'Invalid '..name..' from the companion router')
 end
 get('channel.json',dir..'/channel.json',65536,30);get('channel.sig',dir..'/channel.sig',4096,30)
 -- The verifier reads /dev/random and waits forever on an idle modem without
 -- hg633-haveged (encrypted DNS off, no update check since the start).
 pcall(function() require('luci.model.hg633doh').tls_entropy() end)
 assert(sys.call('/usr/sbin/hg633-software-fetch verify-catalog '..q(dir..'/channel.json')..' '..q(dir..'/channel.sig')..' >/dev/null 2>&1')==0,'Firmware channel signature verification failed')
 local c=finish.validate_channel(require('luci.model.hg633jsonlib').decode(fs.readfile(dir..'/channel.json') or ''))
 local function n(r) r=r or '';return tonumber(r:match('%-r(%d+)%-') or r:match('%-r(%d+)$')) or 0 end
 assert(n(c.release)>n(finish.installed_release()),'No newer firmware is available for this router.')
 local p=assert(finish.channel_package(c),'No firmware package for the running kernel')
 get(p.name,path,12845068,300)
 assert(fs.stat(path).size==p.bytes,'Firmware package size mismatch')
 sys.call("rm -rf '"..dir.."'")
 return p.sha256,p.bytes,c.release
end
function companion_worker(base) online_worker(function(path) return companion_download(base,path) end) end
function companion_install(base)
 assert(type(base)=='string' and base:match('^http://%d+%.%d+%.%d+%.%d+:%d+/$'),'Invalid companion address')
 local fw=require 'luci.model.hg633firmware'
 assert(fw.available(),'Maintenance bootstrap must be installed before kernel firmware updates')
 assert(not (fs.access(fw.pending()) and fw.state()~='ROLLED_BACK'),'Another firmware update is pending')
 assert(fs.mkdir(LOCK,700),'Another network/update operation is running')
 local sys=require 'luci.sys';sys.call("rm -rf '"..JOB.."'");fs.mkdir(JOB,700)
 require('luci.model.hg633upgrade').atomic(JOB..'/owner','',384)
 writejob({state='DOWNLOADING'})
 if sys.call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.dispatcher]];require[[luci.controller.hg633fwreset]].companion_worker([["..base.."]])\"' >"..JOB.."/worker.log 2>&1 </dev/null &")~=0 then
  fs.rmdir(LOCK);writejob({state='FAILED',error='Could not start the download.'});error('Could not start the download.')
 end
 return {state='DOWNLOADING'}
end
function job_status() return readjob() end
function prepare_status()
 if ctx().authuser~='root' then json({error='Authentication required'},403);return end
 json(readjob())
end

-- Storage extension -----------------------------------------------------------
-- The SLAVE bank and the unused 45 MB after it (0x2460000..0x7460000) can be
-- added to DATA: hg633-ext-erase erases them through the driver's explicit
-- window, and at the next start the driver and the boot script use the whole
-- 0x580000..0x7460000 range (the root volume grows before it is mounted).
local PARAM='/sys/module/hg633_data_ubi/parameters/'
local SJOB='/tmp/hg633-storage-expand'
local function param(name) return tonumber((fs.readfile(PARAM..name) or ''):match('^%s*(%-?%d+)')) end
function extended() return param('ext_state')==1 end
function package_release(path)
 local f=io.open(path,'rb');if not f then return nil end
 local magic=f:read(8);local n=f:read(4);local rel
 if magic=='HG633FW1' and n and #n==4 then
  local a,b,c,d=n:byte(1,4);local len=((a*256+b)*256+c)*256+d
  if len>0 and len<=262144 then local raw=f:read(len) or '';rel=raw:match('"release"%s*:%s*"([%w_.%-]+)"') end
 end
 f:close();return rel
end
local function sjob(t) require('luci.model.hg633upgrade').atomic(SJOB..'/status',require('luci.model.hg633jsonlib').encode(t),420) end
function storage_status()
 if ctx().authuser~='root' then json({error='Authentication required'},403);return end
 local v=fs.statvfs('/');local mtd=tonumber(fs.readfile('/sys/class/mtd/mtd0/size') or '') or 0
 local ok,job=pcall(function() return require('luci.model.hg633jsonlib').decode(fs.readfile(SJOB..'/status') or '') end)
 json({supported=param('ext_state')~=nil,extended=extended(),data_bytes=mtd,root_total=v and v.blocks*v.frsize or 0,root_free=v and v.bavail*v.frsize or 0,
  ext_ubi=param('ext_blocks_ubi'),ext_erased=param('ext_blocks_erased'),ext_other=param('ext_blocks_other'),ext_bad=param('ext_blocks_bad'),job=(ok and type(job)=='table') and job or {state='IDLE'}})
end
function storage_expand()
 if not post() then json({error='Authenticated POST required'},403);return end
 if http.formvalue('confirmation')~='EXPAND STORAGE' then json({error='Type EXPAND STORAGE to confirm.'},400);return end
 if param('ext_state')==nil then json({error='Install r21 or newer firmware first.'},409);return end
 if extended() then json({error='Storage is already expanded.'},409);return end
 local fw=require 'luci.model.hg633firmware'
 if fs.access(fw.pending()) and fw.state()~='ROLLED_BACK' then json({error='Finish or cancel the pending firmware update first.'},409);return end
 if not fs.mkdir(LOCK,700) then json({error='Another network/update operation is pending'},409);return end
 local sys=require 'luci.sys';sys.call("rm -rf '"..SJOB.."'");fs.mkdir(SJOB,700);sjob({state='ERASING'})
 if sys.call("sh -c 'trap \"\" HUP; exec lua -e \"require[[luci.dispatcher]];require[[luci.controller.hg633fwreset]].expand_worker()\"' >"..SJOB.."/worker.log 2>&1 </dev/null &")~=0 then fs.rmdir(LOCK);sjob({state='FAILED',error='Could not start.'});json({error='Could not start.'},500);return end
 json({state='ERASING'})
end
function expand_worker()
 local sys=require 'luci.sys'
 local function w(name,v) local f=io.open(PARAM..name,'w');assert(f,'Driver parameter '..name..' unavailable');f:write(v);f:close() end
 local ok,err=pcall(function()
  w('ext_access','1')
  local n
  for i=0,15 do if (fs.readfile('/sys/class/mtd/mtd'..i..'/name') or '')=='hg633-ext\n' then n=i;break end end
  assert(n,'The extension partition did not appear.')
  if not fs.access('/dev/mtd'..n) then assert(sys.call('mknod /dev/mtd'..n..' c 90 '..(2*n))==0,'Device node failed') end
  w('ext_write_enable','1')
  local rc=sys.call('/usr/sbin/hg633-ext-erase --erase >'..SJOB..'/erase.log 2>&1')
  pcall(w,'ext_write_enable','0')
  assert(rc==0,'Erase stopped: '..((fs.readfile(SJOB..'/erase.log') or ''):match('([^\n]+)\n?$') or 'unknown error'))
 end)
 if not ok then fs.rmdir(LOCK);sjob({state='FAILED',error=clean(err)});return end
 sjob({state='REBOOTING',log=fs.readfile(SJOB..'/erase.log') or ''})
 sys.call("sync; sh -c 'trap \"\" HUP; sleep 3; exec /sbin/reboot -f' >/dev/null 2>&1 </dev/null &")
end
