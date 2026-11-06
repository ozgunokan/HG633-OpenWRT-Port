-- Long-press resets user data through the clean-profile boot recovery worker.
local M={}
function M.run(kind,c)
 assert(kind=='REBOOT' or kind=='RESET','Unknown button action')
 assert(c.lock(),'Another network/settings/firmware transaction is pending')
 local prepared=false
 local ok,err=pcall(function()
  if kind=='RESET' then
   c.prepare();prepared=true
   c.queue()
  else c.reboot() end
 end)
 if not ok then if prepared then pcall(c.cancel)end;c.unlock();error(err)end
 return true
end
return M
