module('luci.controller.hg633firmware',package.seeall)
local fs=require 'nixio.fs'
local http=require 'luci.http'
local sys=require 'luci.sys'
local m=require 'luci.model.hg633firmware'
local app=require 'luci.model.hg633upgrade'
local function ctx() return require('luci.dispatcher').context end
local function json(data,code) if code then http.status(code) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.model.hg633upgradejson').encode(data)) end
local function post(query)
 local token=http.formvalue('token',query)
 return http.getenv('REQUEST_METHOD')=='POST' and ctx().authuser=='root' and ctx().urltoken and ctx().urltoken.stok and token==ctx().urltoken.stok
end
function index()
 entry({'admin','hg633_firmware_upload'},call('upload')).leaf=true
 entry({'admin','hg633_firmware_status'},call('status')).leaf=true
 entry({'admin','hg633_firmware_action'},call('action')).leaf=true
end
-- Optional factory reset after a kept update: flagged in the transaction
-- directory (moves to previous/ on commit) and run by hg633-firmware --watch.
local function resetflag(s)
 for _,dir in ipairs({m.pending(),m.base()..'/previous'}) do if s.id and fs.readfile(dir..'/factory-reset')==s.id then return true end end
 return false
end
function status() local s=m.status();s.factory_reset=resetflag(s);json(s) end
function upload()
 if not post(true) then json({error='Authenticated POST required'},403);return end
 if not m.available() then json({error='Maintenance bootstrap must be installed before kernel firmware updates'},409);return end
 local length=tonumber(http.getenv('CONTENT_LENGTH'));if not length or length<1 or length>12850000 then json({error='HG633 firmware must be under 12.25 MiB'},413);return end
 if fs.access(m.pending()) and m.state()~='ROLLED_BACK' then json({error='Another firmware update is pending'},409);return end
 if not fs.mkdir('/tmp/hg633-network-change.lock',700) then json({error='Another network/update operation is pending'},409);return end
 local path='/tmp/hg633-firmware-upload-'..sys.uniqueid(16);local output,count,size=nil,0,0
 local ok,result=pcall(function()
  http.setfilehandler(function(meta,chunk,eof)
   assert(meta.name=='package','Only one firmware package is accepted')
   if not output then count=count+1;assert(count==1,'Multiple uploads rejected');output=assert(require('nixio').open(path,'w',600)) end
   if chunk then size=size+#chunk;assert(size<=12845068,'Firmware too large');assert(output:writeall(chunk)) end
   if eof then output:close();output=nil end
  end)
  http.formvalue('unused');assert(count==1 and not output,'Incomplete firmware upload')
  local j=m.prepare(path,http.formvalue('sha256',true));app.atomic(m.pending()..'/owner',ctx().authsession)
  return {id=j.id,state='PREPARED',release=j.release,files=#j.files,kind='firmware',available=true}
 end)
 if output then output:close() end;fs.unlink(path)
 if not ok then fs.rmdir('/tmp/hg633-network-change.lock');json({error=tostring(result)},400) else json(result) end
end
function action()
 if not post(false) then json({error='Authenticated POST required'},403);return end
 local action=http.formvalue('action');local id=http.formvalue('id')
 local ok,err=pcall(function()
  assert(fs.access(m.pending()) and m.journal().id==id,'Wrong firmware transaction')
  if action=='apply' or action=='cancel' then
   assert(m.state()=='PREPARED' and fs.readfile(m.pending()..'/owner')==ctx().authsession,'No owned verified firmware is ready')
   if action=='cancel' then m.cancel() else
    if http.formvalue('reset')=='1' then app.atomic(m.pending()..'/factory-reset',id) else fs.unlink(m.pending()..'/factory-reset') end
    m.state('QUEUED');assert(sys.call('lua /usr/sbin/hg633-firmware --apply-staged > /tmp/hg633-firmware-worker.log 2>&1 </dev/null &')==0) end
  elseif action=='confirm' then m.commit(id)
  elseif action=='revert' then assert(m.state()=='AWAITING_CONFIRMATION');app.atomic(m.pending()..'/revert',id)
  else error('Unknown firmware action') end
 end)
 if not ok then json({error=tostring(err)},409) else local s=m.status();s.factory_reset=resetflag(s);json(s) end
end
