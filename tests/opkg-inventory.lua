local fs=require'nixio.fs';local app=require'luci.model.hg633upgrade'
local inventory=require'luci.model.hg633opkginventory';local base=require'luci.model.hg633opkgbase'
local root=assert(arg[1]);assert(root:match('^/tmp/hg633%-inventory%-test[.%-][%w_.%-]+$'))
local function put(name,value)app.mkdir(root..name:match('^(.*)/[^/]+$'));assert(fs.writefile(root..name,value))end
put('/etc/opkg.conf','dest root /\narch all 1\narch arm 10\n')
put('/usr/lib/opkg/status','Package: hg633-core\nVersion: 1.9999999999.123456789abc\nArchitecture: arm\nStatus: install ok installed\n\nPackage: busybox\nVersion: custom\nArchitecture: arm\nStatus: install ok installed\n\n')
local expected=0
for _,record in ipairs(base)do
 if record.package~='dropbear'then
  put('/usr/lib/opkg/info/'..record.package..'.list','')
  put('/usr/lib/opkg/info/'..record.package..'.control','Package: '..record.package..'\nVersion: '..record.version..'\nArchitecture: '..record.architecture..'\nStatus: unknown ok not-installed\nDescription: Fixture\n More text\n \n Last paragraph\n')
  if record.package~='busybox'then expected=expected+1 end
 end
end
-- A removed package has no info markers and must stay removed.
assert(inventory.repair(root)==expected)
local status=assert(fs.readfile(root..'/usr/lib/opkg/status'))
assert(status:find('Version: custom',1,true)and status:find('1.9999999999.123456789abc',1,true))
assert(not status:find('Package: dropbear\n',1,true))
assert(status:find('Status: install user installed\nVersion:',1,true),'Status must precede multiline descriptions for legacy opkg')
assert(fs.readfile(root..'/etc/opkg.conf'):find('arch kirkwood 5',1,true))
assert(inventory.repair(root)==0 and fs.readfile(root..'/usr/lib/opkg/status')==status,'Migration must be idempotent')
assert(fs.mkdir(root..'/tmp/hg633-opkg/lock',700));assert(inventory.repair(root)==false,'Concurrent opkg operation must be respected')
print('BASE_INVENTORY_ARCHITECTURE_RECOVERY_REMOVED_AND_CUSTOM_PACKAGES_PRESERVED_OK',expected)
