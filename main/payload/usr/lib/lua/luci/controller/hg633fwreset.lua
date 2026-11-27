-- Optional factory reset after a successful firmware update, and the shipped
-- release name for the Firmware updates page. The protected updater files are
-- never replaced by updates, so this lives outside them: the request is a
-- small flag naming the prepared update journal; the reset runs during the
-- first start of the updated software (hg633updatefinish.early_reset).
module('luci.controller.hg633fwreset',package.seeall)
RELEASE='clean-52-candidate-20261127-r18'
FLAG='/etc/hg633/reset-after-update'
function index()
 entry({'admin','hg633_fwreset'},call('set')).leaf=true
 entry({'admin','hg633_fwreset_status'},call('status')).leaf=true
 entry({'admin','hg633_fwspace'},call('space')).leaf=true
end
local fs=require 'nixio.fs'
local http=require 'luci.http'
local function ctx() return require('luci.dispatcher').context end
local function json(d,c) if c then http.status(c) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.model.hg633upgradejson').encode(d)) end
function status()
 local id=(fs.readfile(FLAG) or ''):match('^(%x+)%s*$')
 json({reset_id=id or '',release=RELEASE})
end
function set()
 local c=ctx()
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local id=http.formvalue('id') or ''
 local ok,err=pcall(function()
  assert(id:match('^%x+$') and #id==32,'Invalid update transaction')
  local fw=require 'luci.model.hg633firmware'
  assert(fw.state()=='PREPARED' and fw.journal().id==id,'No verified update is ready')
  if http.formvalue('reset')=='1' then
   require('luci.model.hg633upgrade').atomic(FLAG,id);assert(require('luci.sys').call('sync')==0)
  else fs.unlink(FLAG) end
 end)
 if ok then json({reset_id=(fs.readfile(FLAG) or ''):match('^(%x+)') or ''}) else json({error=tostring(err):gsub('^[^:]*%.lua:%d+: ','')},409) end
end

-- Free space for a firmware update before the upload. The update needs room
-- for the new and the current MAIN images plus changed files. The recovery
-- copy of the release before the current one (firmware-update/previous) is
-- only kept for manual UART recovery; it is removed when space is short and no
-- update is pending. The update being installed still keeps its own rollback.
local MAIN=4325376
local function free() local v=fs.statvfs('/');return v and v.bavail*v.frsize or 0 end
-- minimum: images only (every update); worst case: every file changes.
function needed(size) return 2*MAIN+4194304+1048576,2*MAIN+4194304+2*math.max(0,size-MAIN)+1048576 end
function make_space(size)
 local need,worst=needed(size);local freed=0
 if free()<worst then
  local fw=require 'luci.model.hg633firmware';local st=fw.state()
  if st=='IDLE' or st=='ROLLED_BACK' then
   local before=free();local base=fw.base()
   assert(require('luci.sys').call("rm -rf '"..base.."/previous' '"..base.."/staging' && sync")==0,'Could not remove the old recovery copy')
   freed=free()-before
  end
 end
 -- The updater makes the exact check with the files that really change.
 local f=free();return {free=f,need=need,freed=freed,ok=f>=need}
end
function space()
 local c=ctx()
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local size=tonumber(http.formvalue('size') or '')
 if not size or size<=0 or size>12845068 or size%1~=0 then json({error='Invalid update size'},400);return end
 local ok,r=pcall(make_space,size)
 if ok then json(r) else json({error=tostring(r):gsub('^[^:]*%.lua:%d+: ','')},409) end
end
