-- Finish a successfully booted update through the existing journal API.
local fs=require'nixio.fs'
local app=require'luci.model.hg633upgrade'
local firmware=require'luci.model.hg633firmware'
local M={}

function M.request()
 if firmware.state()~='AWAITING_CONFIRMATION'then return false end
 local journal=firmware.journal()
 local root=firmware.root or ''
 assert(root==''or root:match('^/tmp/hg633%-finish%-test[.%-][%w_.%-]+$'),'Invalid update test root')
 local startup=fs.readfile(root..'/tmp/hg633-routing/start.state')or''
 local pid=(fs.readfile(root..'/tmp/hg633-web/server.pid')or''):match('^%s*([1-9]%d*)%s*$')
 local command=pid and(fs.readfile(root..'/proc/'..pid..'/cmdline')or'')or''
 if startup:gsub('%s+$','')~='SERVICES_STARTED'or command:sub(1,17)~='/usr/sbin/uhttpd\0' then return 'WAIT' end
 local kernel=(fs.readfile(root..'/proc/version')or''):gsub('%s+$','')
 assert(kernel==journal.target_kernel,'The expected updated kernel is not running')
 assert(type(journal.files)=='table'and #journal.files>0 and #journal.files<=256,'Invalid update file inventory')
 for _,file in ipairs(journal.files)do
  assert(firmware.allowed(file.path),'Invalid update file path')
  local path=root..'/'..file.path
  local stat=assert(fs.lstat(path),'Updated file missing')
  assert(not fs.readlink(path)and stat.type=='reg'and stat.size==file.size,'Updated file type/size changed')
  assert(app.sha(path)==file.sha256,'Updated file checksum changed')
 end
 assert(firmware.journal().id==journal.id,'Update transaction changed')
 firmware.commit(journal.id)
 return true
end
-- After an automatically completed update, run a factory reset that was
-- requested for exactly this update journal (Firmware updates page option).
function M.reset_after(id)
 local flag='/etc/hg633/reset-after-update'
 local want=(fs.readfile(flag)or''):match('^(%x+)%s*$')
 if not id or not want or want~=id then return false end
 -- previous/ still holds the last committed journal until the watcher
 -- renames this one into place: wait for this journal id, not just the state.
 local base=firmware.base()..'/previous'
 local function done()
  local ok,j=pcall(firmware.journal,base)
  return ok and j.id==id and firmware.state(nil,base)=='COMMITTED'
 end
 for i=1,120 do
  if done() then break end
  require'nixio'.nanosleep(1,0)
 end
 assert(done(),'Update did not finish; factory reset not started')
 fs.unlink(flag)
 local reset=require'luci.model.hg633reset';local owner='update-'..id
 local s=reset.prepare('web',owner);reset.arm(s.id,owner);reset.queue()
 return true
end
return M
