-- Isolated lifecycle regression tests. Mocked I/O; never changes the device.
local source=assert(arg[1],'provide hg633snr.lua source path')
local files,raw,calls,fail_new,locked,mode,webLocked
local function reset()
 files={};raw='0';calls={};fail_new=false;locked=false;mode='dsl';webLocked=false
 package.loaded['luci.model.hg633snr']=nil
end
local fs={}
function fs.readfile(p)
 if p=='/proc/uptime' then return '1000.00 0' end
 if p=='/tmp/hg633-routing/wan.state' then return 'CONNECTED' end
 return files[p]
end
function fs.access(p) return p=='/usr/sbin/hg633-dsl-phy' or p=='/usr/sbin/hg633-snr-apply' or files[p]~=nil or p=='/tmp/hg633-snr-operation' and locked or p=='/tmp/hg633-snr-web/lock' and webLocked end
function fs.mkdir(p)
 if p=='/tmp/hg633-snr-operation' then if locked then return false end;locked=true end
 if p=='/tmp/hg633-snr-web/lock' then if webLocked then return false end;webLocked=true end
 return true
end
function fs.rmdir(p) if p=='/tmp/hg633-snr-web/lock' then webLocked=false else locked=false end;return true end
local sys={}
function sys.exec(cmd)
 calls[#calls+1]=cmd
 local v=cmd:match('%-%-set (%d+)')
 if v then raw=v;return 'PHY_APPLIED training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 if cmd:find('hg633%-dsl%-phy') then return 'PHY_CONFIG training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 return 'state: ShowTime\nSNR_EXIT=0\n'
end
function sys.uniqueid() return string.rep('a',32) end
function sys.call() return fail_new and raw=='6' and 1 or 0 end
package.loaded['nixio.fs']=fs
package.loaded['nixio']={nanosleep=function() end,kill=function() return true end}
package.loaded['luci.sys']=sys
package.loaded['luci.model.hg633lan']={quote=function(s) return "'"..s.."'" end,atomic=function(p,s) files[p]=s end}
package.loaded['luci.model.hg633changes']={config=function(_,current) return current end}
package.loaded['luci.model.hg633time']={ownedpid=function() return nil end}
package.loaded['luci.model.hg633wan']={read=function() return {uplink=mode,dsl_mode='vdsl',protocol='pppoe',enabled='1'} end,program=function() end}
local function load() dofile(source);return package.loaded['luci.model.hg633snr'] end
local checks=0
local function check(v) assert(v);checks=checks+1 end
reset();local m=load()
for _,v in ipairs({'46','99','100','-1','06','6;id','','6.0','00','1e1','10.0',' 1','1 '}) do check(not pcall(m.set,v)) end
check(#calls==0);m.startup();check(#calls==0)
files['/etc/hg633/dsl-snr/target']='6\n';m.startup();check(raw=='6')
reset();m=load();local r=m.set('6');check(r.saved=='6' and raw=='6');check(files['/etc/hg633/dsl-snr/target']=='6\n');check(not locked)
r=m.set('0');check(r.saved=='0' and raw=='0');check(files['/etc/hg633/dsl-snr/target']=='0\n')
reset();m=load();fail_new=true;check(not pcall(m.set,'6'));check(raw=='0');check(files['/etc/hg633/dsl-snr/target']==nil);check(not locked)
reset();m=load();mode='ethernet';check(not pcall(m.set,'6'));check(#calls==0)
reset();m=load();locked=true;check(not pcall(m.set,'6'));check(#calls==0)
reset();m=load();raw='46';check(not pcall(m.set,'6'));check(raw=='46' and files['/etc/hg633/dsl-snr/target']==nil)
for i=0,45 do reset();m=load();local v=tostring(i);check(m.validate(v));local result=m.set(v);check(result.saved==v and raw==v) end
reset();m=load();local q=m.queue('10');check(q.state=='QUEUED' and webLocked);check(not pcall(m.queue,'1'));check(m.runtask(q.id));check(raw=='10' and not webLocked);check(m.webstatus().state=='COMMITTED')
reset();m=load();q=m.queue('6');fail_new=true;check(not m.runtask(q.id));check(raw=='0' and not webLocked);check(m.webstatus().state=='FAILED_ROLLED_BACK')
reset();m=load();check(not pcall(m.queue,'46'));check(not webLocked)
reset();m=load();files['/etc/hg633/dsl-snr/target']='45\n';m.startup();check(raw=='45')
reset();m=load();raw='45';fail_new=true;check(not pcall(m.set,'6'));check(raw=='45' and not locked)
reset();m=load();q=m.queue('45');check(m.runtask(q.id));check(raw=='45' and not webLocked)
print('SNR_LIFECYCLE_MOCK_CHECKS_PASSED='..checks)
