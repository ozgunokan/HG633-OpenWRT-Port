module('luci.model.hg633factory',package.seeall)
local fs=require 'nixio.fs'
local sys=require 'luci.sys'
local wifi=require 'luci.model.hg633wifi'
root='' -- isolated filesystem tests only
local function base() return root..'/etc/hg633/wifi-config' end
local function unlink(p) if fs.access(p) then assert(fs.unlink(p)) end end
local function recover(kind)
 assert(root=='','Hardware access forbidden in filesystem fixtures')
 assert(kind=='key' or kind=='rf','Invalid factory reader')
 local dir='/tmp/hg633-factory-provision'
 local nodes={'/dev/hg633_factory_ro','/dev/hg633_rf_ro'}
 assert(not fs.access(nodes[1]) and not fs.access(nodes[2]) and not fs.access('/sys/module/hg633_factory_ro'),'Factory reader busy')
 assert(fs.mkdir(dir,700),'Factory recovery already in progress')
 local loaded=false
 local ok,value=pcall(function()
  assert(sys.call('/sbin/insmod /lib/modules/hg633_factory_ro.ko >/dev/null 2>&1')==0,'Factory reader unavailable');loaded=true
  local name=kind=='key' and 'hg633_factory_ro' or 'hg633_rf_ro'
  local node='/dev/'..name
  local minor=(fs.readfile('/proc/misc') or ''):match('(%d+)%s+'..name..'%s')
  assert(minor and tonumber(minor)>0 and tonumber(minor)<256,'Factory reader node unavailable')
  assert(sys.call('umask 077; mknod '..node..' c 10 '..minor..' && chmod 400 '..node)==0,'Factory node failed')
  local program=kind=='key' and 'hg633-factory-key' or 'hg633-factory-rf'
  assert(sys.call('/usr/sbin/'..program..' --recover '..dir..'/result >/dev/null 2>&1')==0,'Factory fields rejected')
  local data=assert(fs.readfile(dir..'/result',8193),'Factory output unavailable');assert(#data<=8192,'Factory output too large');return data
 end)
 unlink(dir..'/result');if loaded then for _,node in ipairs(nodes)do unlink(node)end end
 local unloaded=not loaded or sys.call('/sbin/rmmod hg633_factory_ro >/dev/null 2>&1')==0
 fs.rmdir(dir);assert(ok and unloaded,'Factory recovery failed; configuration preserved')
 return value
end
function read_source()return recover('key')end
function read_rf_source()return recover('rf')end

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
