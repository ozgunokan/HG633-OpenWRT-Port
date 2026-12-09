-- Device test for catalog-defined add-ons (hg633-addon-*, r32+) and for
-- skipping add-ons this firmware does not know. Changes nothing on disk.
-- lua addons-generic.lua
local a=require'luci.model.hg633addons'
local up=require'luci.model.hg633upgrade'
local n=0
local function check(v,msg)assert(v,msg);n=n+1 end
local function refused(fn,msg)check(not pcall(fn),msg)end
local ident=up.identity()
local H=string.rep('a',64)
local function pkg(id,name,files,requires)
 local fl={};for _,p in ipairs(files)do fl[#fl+1]={path=p,size=10,mode=420,sha256=H}end
 return {id=id,name=name,version='1.1796849780.847c80e2f273',filename=id..'_1.1796849780.847c80e2f273_arm.ipk',architecture='arm',
  bytes=500,sha256=H,description='test',requires=requires or {'hg633-core'},files=fl}
end
local function cat(...)return {schema=3,generation=1,board=ident.board,kernel=ident.kernel,packages={...}}end
local ok_files={'usr/lib/lua/luci/controller/hg633addon_my_tool.lua','usr/lib/lua/luci/model/hg633addon_my_tool.lua',
 'usr/lib/lua/luci/view/hg633addon_my_tool/index.htm','www/luci-static/hg633addon_my_tool/app.js',
 'usr/libexec/hg633-addon-my-tool/run','usr/share/hg633-addons/hg633-addon-my-tool/start'}

check(a.generic('hg633-addon-my-tool')=='my-tool','generic id')
for _,bad in ipairs({'hg633-addon-','hg633-addon-My','hg633-addon--x','hg633-addon-x-','hg633-addon-a--b','hg633-addon-'..string.rep('a',25),'hg633-nextdns'})do
 check(not a.generic(bad),'bad id '..bad)
end
local c=a.validate(cat(pkg('hg633-addon-my-tool','My tool',ok_files)),true)
check(#c.packages==1,'extra catalog accepted')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',{'usr/sbin/hg633-evil'})),true)end,'file outside the derived paths')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',{'usr/lib/lua/luci/controller/hg633addon_other.lua'})),true)end,'another add-on\'s controller')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',{'usr/share/hg633-addons/hg633-addon-my-tool/../../../sbin/x'})),true)end,'path with ..')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',{'etc/config/hg633-addon-my-tool'})),true)end,'/etc refused')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',ok_files,{'hg633-network'})),true)end,'must require hg633-core')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','My tool',ok_files,{'hg633-core','hg633-wifi'})),true)end,'only base dependencies')
refused(function()a.validate(cat(pkg('hg633-addon-my-tool','<b>x</b>',ok_files)),true)end,'markup in name')
refused(function()a.validate(cat(pkg('hg633-nextdns','NextDNS profiles',{'usr/sbin/hg633-nextdns'})),true)end,'built-in add-on in the extra catalog')
-- The built-in catalog: unknown add-ons (newer firmware) are skipped.
local ns=pkg('hg633-nextdns','NextDNS profiles',{'usr/sbin/hg633-nextdns'},{'hg633-core','hg633-doh','hg633-network'})
c=a.validate(cat(ns,pkg('hg633-future','Future',{'usr/sbin/hg633-future'}),pkg('hg633-addon-my-tool','My tool',ok_files)))
check(#c.packages==1 and c.packages[1].id=='hg633-nextdns','unknown add-ons skipped, known kept')
-- Backups: settings of unknown add-ons are dropped, generic ones kept.
local b={['hg633-addon-my-tool']={files={['etc/config/hg633-addon-my-tool']='x'}},['hg633-future']={files={['etc/config/future']='y'}}}
check(a.validate_backup(b) and b['hg633-addon-my-tool'] and not b['hg633-future'],'backup: unknown dropped, generic kept')
refused(function()a.validate_backup({['hg633-addon-my-tool']={files={['etc/config/other']='x'}}})end,'backup: other settings file refused')
check(a.restore_files({['hg633-addon-my-tool']={files={['etc/config/hg633-addon-my-tool']='x'}}})['etc/config/hg633-addon-my-tool']=='x','restore writes generic settings')
print('ADDONS_GENERIC_TESTS_PASSED '..n)
