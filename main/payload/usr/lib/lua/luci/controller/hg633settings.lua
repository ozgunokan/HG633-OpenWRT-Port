module('luci.controller.hg633settings',package.seeall)
local m=require 'luci.model.hg633settings'
local reset=require 'luci.model.hg633reset'
local app=require 'luci.model.hg633upgrade'
local fs=require 'nixio.fs'
local http=require 'luci.http'
local sys=require 'luci.sys'
local function ctx() return require('luci.dispatcher').context end
local function response(s,code) if code then http.status(code) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.model.hg633upgradejson').encode(s)) end
local function post(query) return http.getenv('REQUEST_METHOD')=='POST' and ctx().authuser=='root' and ctx().urltoken and http.formvalue('token',query)==ctx().urltoken.stok end
function index()
 entry({'admin','system','backup'},template('hg633/settings'),_('Backup / Restore'),72)
 entry({'admin','hg633_settings_download'},call('download')).leaf=true
 entry({'admin','hg633_settings_prepare'},call('prepare')).leaf=true
 entry({'admin','hg633_settings_action'},call('action')).leaf=true
 entry({'admin','hg633_settings_status'},call('status')).leaf=true
end
local function current()return reset.status()or m.status()end
function status() response(current()) end
function download()
 if not post(false) then response({error='Authenticated POST required'},403);return end
 if not fs.mkdir('/tmp/hg633-network-change.lock',700) then response({error='Another settings/network update is pending'},409);return end
 local path='/tmp/hg633-settings-download-'..sys.uniqueid(16)..'.tar.gz'
 local ok,data=pcall(function()
  m.pack(m.snapshot(),path)
  return assert(fs.readfile(path))
 end)
 fs.unlink(path);fs.unlink(path..'.tar');fs.rmdir('/tmp/hg633-network-change.lock')
 if not ok then response({error=tostring(data)},500);return end
 http.header('Cache-Control','no-store');http.header('X-Content-Type-Options','nosniff')
 http.header('Content-Disposition','attachment; filename="hg633-settings-'..os.date('%Y%m%d-%H%M')..'.tar.gz"')
 http.prepare_content('application/gzip');http.write(data)
end
function prepare()
 if not post(true) then response({error='Authenticated POST required'},403);return end
 local kind=http.formvalue('kind',true);if kind~='restore' and kind~='reset' then response({error='Invalid operation'},400);return end
 if not fs.mkdir('/tmp/hg633-network-change.lock',700) then response({error='Another settings/network update is pending'},409);return end
 local path='/tmp/hg633-settings-upload-'..sys.uniqueid(16)..'.tar.gz';local output;local count,size=0,0
 local ok,result=pcall(function()
  local settings
  if kind=='restore' then
   local length=tonumber(http.getenv('CONTENT_LENGTH'));assert(length and length>0 and length<=270000,'Upload too large')
   http.setfilehandler(function(meta,chunk,eof)
    assert(meta.name=='backup','Unexpected uploaded field')
    if not output then count=count+1;assert(count==1,'Only one archive is accepted');output=assert(require('nixio').open(path,'w',600)) end
    if chunk then size=size+#chunk;assert(size<=262144,'Archive too large');assert(output:writeall(chunk)) end
    if eof then output:close();output=nil end
   end)
   http.formvalue('unused');assert(count==1 and not output,'Incomplete upload');settings=m.unpack(path)
  else assert(http.formvalue('confirmation',true)=='RESET SETTINGS','Type RESET SETTINGS');return reset.prepare('web',ctx().authsession) end
  local j=m.prepare(settings,kind);app.atomic(m.pending()..'/owner',ctx().authsession)
  return {state='PREPARED',id=j.id,kind=kind,lan=j.lan}
 end)
 if output then output:close() end;fs.unlink(path)
 if not ok then if m.state()=='PREPARED' then pcall(m.cancel) end;fs.rmdir('/tmp/hg633-network-change.lock');response({error=tostring(result)},400) else response(result) end
end
function action()
 if not post(false) then response({error='Authenticated POST required'},403);return end
 local ok,why=pcall(function()
  local s=current();assert(s.id==http.formvalue('id'),'Wrong settings transaction');local a=http.formvalue('action')
  if s.kind=='factory-reset'then
   if a=='cancel'then reset.cancel(s.id,ctx().authsession);fs.rmdir('/tmp/hg633-network-change.lock')
   elseif a=='apply'then reset.arm(s.id,ctx().authsession);reset.queue()
   else error('Unknown factory reset action')end
   return
  end
  if a=='apply' or a=='cancel' then
   assert(s.state=='PREPARED' and fs.readfile(m.pending()..'/owner')==ctx().authsession,'No owned preview is ready')
   if a=='cancel' then m.cancel() else m.state('QUEUED');assert(sys.call('lua /usr/sbin/hg633-settings --apply >/tmp/hg633-settings-worker.log 2>&1 </dev/null &')==0) end
  elseif a=='confirm' or a=='revert' then
   assert(s.state=='AWAITING_CONFIRMATION','No settings await confirmation');app.atomic(m.pending()..'/'..a,s.id)
  else error('Unknown settings action') end
 end)
 if not ok then response({error=tostring(why)},409) else response(current()) end
end
