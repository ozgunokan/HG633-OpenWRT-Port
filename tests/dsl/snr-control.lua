-- Isolated lifecycle regression tests. Mocked I/O; never changes the device.
local source=assert(arg[1],'provide hg633snr.lua source path')
local files,raw,calls,fail,locked,mode,webLocked,proto,clock,wan,driver,rate
local function reset()
 files={};raw='0';calls={};fail=nil;locked=false;mode='dsl';webLocked=false;proto='pppoe';clock=1000;wan={};driver=true;rate=64000
 package.loaded['luci.model.hg633snr']=nil
end
local fs={}
function fs.readfile(p)
 if p=='/proc/uptime' then return clock..'.00 0' end
 -- PPP never comes up in these tests: the target must be kept anyway.
 if p=='/tmp/hg633-routing/wan.state' then return 'CONNECTING' end
 return files[p]
end
function fs.access(p) return p=='/usr/sbin/hg633-dsl-phy' or p=='/usr/sbin/hg633-snr-apply' or p=='/sys/module/tri_ctl' and driver or files[p]~=nil or p=='/tmp/hg633-snr-operation' and locked or p=='/tmp/hg633-snr-web/lock' and webLocked end
function fs.mkdir(p)
 if p=='/tmp/hg633-snr-operation' then if locked then return false end;locked=true end
 if p=='/tmp/hg633-snr-web/lock' then if webLocked then return false end;webLocked=true end
 return true
end
function fs.rmdir(p) if p=='/tmp/hg633-snr-web/lock' then webLocked=false else locked=false end;return true end
local sys={}
function sys.exec(cmd)
 calls[#calls+1]=cmd
 if fail and cmd:find(fail) then return 'SNR_EXIT=1\n' end
 local v=cmd:match('%-%-set (%d+)')
 if v then raw=v;rate=tonumber(v)>0 and 76000 or 64000;return 'PHY_APPLIED training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 if cmd:find('hg633%-dsl%-phy') then return 'PHY_CONFIG training_margin_raw='..raw..'\nSNR_EXIT=0\n' end
 return 'state: ShowTime\nDownstream current rate: '..rate..'\nUpstream current rate: 15353\nSNR_EXIT=0\n'
end
function sys.uniqueid() return string.rep('a',32) end
function sys.call(cmd) assert(not cmd:find('ping'),'no Internet test expected');return 0 end
package.loaded['nixio.fs']=fs
package.loaded['nixio']={nanosleep=function(n) clock=clock+(n or 0) end,kill=function() return true end}
package.loaded['luci.sys']=sys
package.loaded['luci.model.hg633lan']={quote=function(s) return "'"..s.."'" end,atomic=function(p,s) files[p]=s end}
package.loaded['luci.model.hg633changes']={config=function(_,current) return current end}
package.loaded['luci.model.hg633time']={ownedpid=function() return nil end}
package.loaded['luci.model.hg633wan']={read=function() return {uplink=mode,dsl_mode='vdsl',protocol=proto,enabled='1'} end,program=function(_,o) assert(o and o.restart,'explicit WAN restart expected');wan[#wan+1]=true end}
local function load() dofile(source);return package.loaded['luci.model.hg633snr'] end
local checks=0
local function check(v) assert(v);checks=checks+1 end
reset();local m=load()
for _,v in ipairs({'46','99','100','-1','06','6;id','','6.0','00','1e1','10.0',' 1','1 '}) do check(not pcall(m.set,v)) end
check(#calls==0);m.startup();check(#calls==0)
files['/etc/hg633/dsl-snr/target']='6\n';m.startup();check(raw=='6')
reset();m=load();local r=m.set('6');check(r.saved=='6' and raw=='6');check(files['/etc/hg633/dsl-snr/target']=='6\n');check(not locked)
r=m.set('0');check(r.saved=='0' and raw=='0');check(files['/etc/hg633/dsl-snr/target']=='0\n')
local target='/etc/hg633/dsl-snr/target'
-- The change reports the sync rate on both sides and restarts the WAN once.
reset();m=load();r=m.set('6');check(r.from=='0' and r.down_before==64000 and r.down_after==76000 and r.up_after==15353 and not r.warning and #wan==1)
-- Same target again: no retrain.
r=m.set('6');check(#wan==1 and r.saved=='6' and not r.down_before)
-- Bridge mode follows the same path.
reset();m=load();proto='bridge';r=m.set('9');check(raw=='9' and #wan==1 and files[target]=='9\n')
-- Whatever fails, the target stays, the line is enabled and the WAN restarts.
for _,f in ipairs({'%-%-set','get%-dsl%-status','dsl%-line disable','dsl%-line enable'}) do
 reset();m=load();fail=f;r=m.set('6')
 check(files[target]=='6\n' and r.saved=='6');check(type(r.warning)=='string');check(#wan==1 and not locked)
 local on=false;for _,c in ipairs(calls) do if c:find('dsl%-line enable') then on=true end end;check(on)
end
-- No DSL WAN: saved, active at the next training, no line or WAN change.
reset();m=load();mode='ethernet';r=m.set('6');check(files[target]=='6\n' and raw=='6' and #wan==0)
for _,c in ipairs(calls) do check(not c:find('dsl%-line')) end
reset();m=load();mode='ethernet';driver=false;r=m.set('6');check(files[target]=='6\n' and #calls==0 and r.warning)
reset();m=load();locked=true;check(not pcall(m.set,'6'));check(#calls==0 and files[target]==nil)
for i=0,45 do reset();m=load();local v=tostring(i);check(m.validate(v));local result=m.set(v);check(result.saved==v and raw==v) end
reset();m=load();local q=m.queue('10');check(q.state=='QUEUED' and webLocked);check(not pcall(m.queue,'1'));check(m.runtask(q.id));check(raw=='10' and not webLocked);check(m.webstatus().state=='COMMITTED')
local w=m.webstatus();check(w.last.from=='0' and w.last.to=='10' and w.last.down_after==76000)
reset();m=load();q=m.queue('6');fail='get%-dsl%-status';check(m.runtask(q.id));w=m.webstatus();check(w.state=='COMMITTED' and w.saved=='6' and w.warning~=nil)
reset();m=load();q=m.queue('6');locked=true;check(not m.runtask(q.id));check(m.webstatus().error~=nil and not webLocked)
reset();m=load();check(not pcall(m.queue,'46'));check(not webLocked)
reset();m=load();files['/etc/hg633/dsl-snr/target']='45\n';m.startup();check(raw=='45')
reset();m=load();q=m.queue('45');check(m.runtask(q.id));check(raw=='45' and not webLocked)
print('SNR_LIFECYCLE_MOCK_CHECKS_PASSED='..checks)
