-- Reuse journalled settings reset. No raw flash, firstboot, or credential wipe.
local M={}
function M.run(kind,c)
 assert(kind=='REBOOT' or kind=='RESET','Unknown button action')
 assert(c.lock(),'Another network/settings/firmware transaction is pending')
 local prepared=false
 local ok,err=pcall(function()
  if kind=='RESET' then
   c.backup()
   local j=c.prepare();prepared=true
   -- Physical long-press explicitly confirms this reset. Existing boot-recovery
   -- watcher commits this exact journal id; web restore confirmation is unchanged.
   c.confirm(j.id)
   c.queue()
  else c.reboot() end
 end)
 if not ok then if prepared then pcall(c.cancel)end;c.unlock();error(err)end
 return true
end
return M
