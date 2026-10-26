local fs=require 'nixio.fs';local sys=require 'luci.sys';local w=require 'luci.model.hg633wifi';local m=require 'luci.model.hg633factory'
local base='/tmp/hg633-factory-fixture';assert(not fs.access(base));assert(fs.mkdir(base,700));local checks=0
local function scenario(name)
 local root=base..'/'..name;assert(sys.call('mkdir -p '..root..'/etc/hg633/wifi-config')==0);m.root=root
 local cfg={wl0={enabled='1',ssid='synthetic-2g',key='synthetic-old-key',channel='6'},wl1={enabled='1',ssid='synthetic-5g',key='synthetic-old-key',channel='36'}};assert(w.validate(cfg));local dir=root..'/etc/hg633/wifi-config';w.write(dir..'/wifi',cfg);local before=fs.readfile(dir..'/wifi');w.atomic(dir..'/wifi.factory-seed',before);w.atomic(dir..'/factory.request','HG633_FACTORY_WIFI_V1\n');return dir,before
end
local dir,before=scenario('fresh');local calls=0;m.read_source=function() calls=calls+1;return 'synthetic-factory-key' end
local ok,why=m.provision();assert(ok and why=='FACTORY_LABEL_PROVISIONED' and calls==1);local c=w.read(dir);assert(c.wl0.key=='synthetic-factory-key' and c.wl1.key==c.wl0.key);assert(not fs.access(dir..'/factory.request') and not fs.access(dir..'/wifi.factory-seed'));checks=checks+1
m.read_source=function() error('must not read existing configuration') end;local committed=fs.readfile(dir..'/wifi');assert(m.provision());assert(fs.readfile(dir..'/wifi')==committed);checks=checks+1
assert(not fs.readfile(dir..'/factory-provisioned'):find('synthetic',1,true));checks=checks+1
local dir,before=scenario('changed');w.atomic(dir..'/wifi',before..'\n');assert(m.provision());assert(fs.readfile(dir..'/wifi')==before..'\n');checks=checks+1
local dir,before=scenario('source-failed');m.read_source=function() error('fixture source failed') end;assert(not m.provision());assert(fs.readfile(dir..'/wifi')==before and fs.access(dir..'/factory.request') and not fs.access(dir..'/factory.lock'));checks=checks+1
local dir,before=scenario('invalid-key');m.read_source=function() return 'short' end;assert(not m.provision());assert(fs.readfile(dir..'/wifi')==before);checks=checks+1
local dir,before=scenario('changed-during-read');m.read_source=function() w.atomic(dir..'/wifi',before..'\n');return 'synthetic-factory-key' end;assert(not m.provision());assert(fs.readfile(dir..'/wifi')==before..'\n');checks=checks+1
-- Cleanup only the fixed, newly-created fixture tree, never live settings.
assert(base=='/tmp/hg633-factory-fixture');assert(sys.call('rm -rf '..base)==0)
print('FACTORY_PROVISION_FIXTURES_PASSED '..checks..'; no hardware calls')
