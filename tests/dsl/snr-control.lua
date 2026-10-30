-- Isolated lifecycle regression tests. Mocked I/O; never changes the device.
local source=assert(arg[1],'provide hg633snr.lua source path')
local files,raw,calls,fail_new,locked,mode
local function reset()
 files={};raw='0';calls={};fail_new=false;locked=false;mode='dsl'
 package.loaded['luci.model.hg633snr']=nil
end
local fs={}
function fs.readfile(p)
 if p=='/proc/uptime' then return '1000.00 0' end
 if p=='/tmp/hg633-routing/wan.state' then return 'CONNECTED' end
 return files[p]
end
function fs.access(p) return p=='/usr/sbin/hg633-dsl-phy' or files[p]~=nil end
function fs.mkdir(p)
 if p=='/tmp/hg633-snr-operation' then if locked then return false end;locked=true end
 return true
end
function fs.rmdir() locked=false;return true end
local sys={}
function sys.exec(cmd)
 calls[#calls+1]=cmd
 local v=cmd:match('%-%-set ([06])')
 if v then raw=v;return 'PHY_APPLIED training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 if cmd:find('hg633%-dsl%-phy') then return 'PHY_CONFIG training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 return 'state: ShowTime\nSNR_EXIT=0\n'
end
function sys.call() return fail_new and raw=='6' and 1 or 0 end
package.loaded['nixio.fs']=fs
package.loaded['nixio']={nanosleep=function() end,kill=function() return true end}
package.loaded['luci.sys']=sys
package.loaded['luci.model.hg633lan']={quote=function(s) return "'"..s.."'" end,atomic=function(p,s) files[p]=s end}
package.loaded['luci.model.hg633time']={ownedpid=function() return nil end}
package.loaded['luci.model.hg633wan']={read=function() return {uplink=mode,dsl_mode='vdsl',protocol='pppoe',enabled='1'} end,program=function() end}
local function load() dofile(source);return package.loaded['luci.model.hg633snr'] end
local checks=0
local function check(v) assert(v);checks=checks+1 end
reset();local m=load()
for _,v in ipairs({'9','-1','06','6;id','','6.0'}) do check(not pcall(m.set,v)) end
check(#calls==0);m.startup();check(#calls==0)
files['/etc/hg633/dsl-snr/target']='6\n';m.startup();check(raw=='6')
reset();m=load();local r=m.set('6');check(r.saved=='6' and raw=='6');check(files['/etc/hg633/dsl-snr/target']=='6\n');check(not locked)
r=m.set('0');check(r.saved=='0' and raw=='0');check(files['/etc/hg633/dsl-snr/target']=='0\n')
reset();m=load();fail_new=true;check(not pcall(m.set,'6'));check(raw=='0');check(files['/etc/hg633/dsl-snr/target']==nil);check(not locked)
reset();m=load();mode='ethernet';check(not pcall(m.set,'6'));check(#calls==0)
reset();m=load();locked=true;check(not pcall(m.set,'6'));check(#calls==0)
reset();m=load();raw='9';check(not pcall(m.set,'6'));check(raw=='9' and files['/etc/hg633/dsl-snr/target']==nil)
print('SNR_LIFECYCLE_MOCK_CHECKS_PASSED='..checks)
