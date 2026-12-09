-- Device test for the automatic update setting (hg633time auto_update/auto_hour).
-- Restores the time settings file it changes.  lua auto-update-settings.lua
local fs=require'nixio.fs';local t=require'luci.model.hg633time'
local path=t.configdir..'/time';local saved=fs.readfile(path)
local n=0
local function check(v,msg)assert(v,msg);n=n+1 end
local ok,err=pcall(function()
 local c=t.read()
 check(c.auto_update=='off' or c.auto_update=='packages' or c.auto_update=='all','mode read')
 for _,bad in ipairs({{'daily','4'},{'all','24'},{'all','-1'},{'all','4;x'},{'packages',''}})do
  check(not t.set_auto(bad[1],bad[2]),'rejected '..bad[1]..' '..bad[2])
 end
 check(t.set_auto('packages','23'),'valid setting saved')
 c=t.read();check(c.auto_update=='packages' and c.auto_hour=='23','saved values read back')
 -- Time page saves and restored backups without the options keep them.
 local v=t.read();v.auto_update=nil;v.auto_hour=nil
 local validate=t.validate;check(validate(v),'old-style settings still valid')
 local refresh=t.refresh;t.refresh=function()end
 check(t.configure(v),'time settings saved');t.refresh=refresh
 c=t.read();check(c.auto_update=='packages' and c.auto_hour=='23','automatic update kept by a time save')
end)
if saved then require('luci.model.hg633lan').atomic(path,saved) end
assert(ok,err)
print('AUTO_UPDATE_SETTINGS_TESTS_PASSED '..n)
