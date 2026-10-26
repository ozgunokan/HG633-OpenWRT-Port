module('luci.model.hg633factory',package.seeall)
local fs=require 'nixio.fs'
local sys=require 'luci.sys'
local wifi=require 'luci.model.hg633wifi'
root='' -- isolated filesystem tests only
local function base() return root..'/etc/hg633/wifi-config' end
local function unlink(p) if fs.access(p) then assert(fs.unlink(p)) end end
function read_source()
 assert(root=='','Hardware access forbidden in filesystem fixtures')
 local dir='/tmp/hg633-factory-provision';local node='/dev/hg633_factory_ro'
 assert(not fs.access(node) and not fs.access('/sys/module/hg633_factory_ro'),'Factory reader busy')
 assert(fs.mkdir(dir,700),'Factory recovery already in progress')
 local loaded,node_created=false,false
 local ok,key=pcall(function()
  assert(sys.call('insmod /lib/modules/hg633_factory_ro.ko >/dev/null 2>&1')==0,'Factory reader unavailable');loaded=true
  local minor=(fs.readfile('/proc/misc') or ''):match('(%d+)%s+hg633_factory_ro')
  assert(minor and tonumber(minor)>0 and tonumber(minor)<256,'Factory reader node unavailable')
  local created=sys.call('umask 077; mknod '..node..' c 10 '..minor..' && chmod 400 '..node)==0;node_created=fs.access(node) and true or false
  assert(created,'Factory node failed')
  assert(sys.call('/usr/sbin/hg633-factory-key --recover '..dir..'/key >/dev/null 2>&1')==0,'Factory fields rejected')
  return assert(fs.readfile(dir..'/key'),'Factory key unavailable')
 end)
 unlink(dir..'/key');if node_created then unlink(node) end
 local unloaded=not loaded or sys.call('rmmod hg633_factory_ro >/dev/null 2>&1')==0
 fs.rmdir(dir);assert(ok and unloaded,'Factory recovery failed; configuration preserved')
 return key
end
function provision()
 local dir=base();local request=dir..'/factory.request';local seed=dir..'/wifi.factory-seed'
 if not fs.access(request) then return true,'PRESERVED_EXISTING' end
 assert((fs.readfile(request) or '')=='HG633_FACTORY_WIFI_V1\n','Unknown factory request')
 assert(fs.mkdir(dir..'/factory.lock',700),'Factory provisioning busy')
 local ok,result=pcall(function()
  if not fs.readfile(seed) or fs.readfile(seed)~=fs.readfile(dir..'/wifi') then
   unlink(request);unlink(seed);return 'PRESERVED_CHANGED_CONFIGURATION'
  end
  local key=read_source()
  assert(type(key)=='string' and #key>=8 and #key<=63 and not key:find('[^\32-\126]') and not key:find(',',1,true),'Invalid factory key')
  local cfg=assert(wifi.read(dir),'Wi-Fi seed unavailable')
  cfg.wl0.key=key;cfg.wl1.key=key;assert(wifi.validate(cfg))
  -- The exact fresh-seed guard is checked again immediately before committing.
  assert(fs.readfile(seed)==fs.readfile(dir..'/wifi'),'Configuration changed during recovery')
  wifi.write(dir..'/wifi',cfg)
  wifi.atomic(dir..'/factory-provisioned','HG633_FACTORY_WIFI_V1 factory-page=0x07d20000 verified-two-fields\n')
  unlink(request);unlink(seed);assert(sys.call('sync')==0)
  return 'FACTORY_LABEL_PROVISIONED'
 end)
 fs.rmdir(dir..'/factory.lock')
 if not ok then return false,'FACTORY_PROVISION_FAILED_CONFIGURATION_PRESERVED' end
 return true,result
end
