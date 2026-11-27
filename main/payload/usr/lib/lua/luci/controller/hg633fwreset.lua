-- Optional factory reset after a successful firmware update, and the shipped
-- release name for the Firmware updates page. The protected updater files are
-- never replaced by updates, so this lives outside them: the request is a
-- small flag naming the prepared update journal; the reset runs during the
-- first start of the updated software (hg633updatefinish.early_reset).
module('luci.controller.hg633fwreset',package.seeall)
RELEASE='clean-52-candidate-20261127-r17'
FLAG='/etc/hg633/reset-after-update'
function index()
 entry({'admin','hg633_fwreset'},call('set')).leaf=true
 entry({'admin','hg633_fwreset_status'},call('status')).leaf=true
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
