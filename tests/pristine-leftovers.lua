-- Run on the router: lua pristine-leftovers.lua [path of hg633pristine.lua]
-- A factory reset must also remove an add-on's dangling program link and empty
-- add-on directories, and nothing else. Works in a test root under /tmp.
local fs=require'nixio.fs';local sys=require'luci.sys'
local p=arg[1] and assert(loadfile(arg[1]))() or require'luci.model.hg633pristine'
local R='/tmp/hg633-pr-test.left';assert(sys.call('rm -rf '..R)==0)
local function put(rel,s)assert(sys.call('mkdir -p '..R..rel:match('^(.*)/'))==0);assert(fs.writefile(R..rel,s or 'x'))end
local bad=0;local function ok(n,v)print((v and 'OK   ' or 'FAIL ')..n);if not v then bad=bad+1 end end
put('/usr/share/hg633-routing/factory-files.json','{"format":1,"release":"test","files":{"usr/sbin/hg633-keep":"'..('0'):rep(64)..'"}}')
put('/usr/sbin/hg633-keep');put('/usr/libexec/hg633-haveged/run');put('/usr/libexec/hg633-addon-htop/htop')
put('/usr/share/hg633-addons/hg633-addon-htop/stop','#!/bin/sh\ntouch '..R..'/stop-ran\n')
put('/usr/share/hg633-addons/manual/file')
assert(sys.call('mkdir -p '..R..'/usr/bin '..R..'/usr/share/hg633-addons/hg633-nextdns '..R..'/tmp')==0)
put('/usr/lib/opkg/info/hg633-addon-htop.list','/usr/libexec/hg633-addon-htop/htop\n/usr/share/hg633-addons/hg633-addon-htop/stop\n')
put('/usr/lib/opkg/status','Package: hg633-core\nVersion: 1\nStatus: install user installed\n\nPackage: hg633-addon-htop\nVersion: 1\nStatus: install user installed\n\n')
local function link(to,at)assert(fs.symlink(to,R..at))end
link('/usr/libexec/hg633-addon-htop/htop','/usr/bin/htop')
link('/usr/libexec/hg633-old/tool','/usr/sbin/old-tool')
link('/usr/libexec/hg633-haveged/run','/usr/bin/live')
link('/opt/user/tool','/usr/bin/user-dangling')
link('/usr/libexec/hg633-x/../../bin/y','/usr/bin/dotdot')
p.root=R;local r=p.restore()
local L=function(x)return fs.readlink(R..x)~=nil end
ok('add-on removed',#r.removed==1 and not fs.access(R..'/usr/libexec/hg633-addon-htop'))
ok('its link removed',not L'/usr/bin/htop')
ok('link of an earlier removal removed',not L'/usr/sbin/old-tool')
ok('empty add-on directory removed',not fs.access(R..'/usr/share/hg633-addons/hg633-nextdns'))
ok('working link kept',L'/usr/bin/live');ok('foreign dangling link kept',L'/usr/bin/user-dangling');ok('odd target kept',L'/usr/bin/dotdot')
ok('directory with files kept',fs.access(R..'/usr/share/hg633-addons/manual/file'))
ok('firmware file and hg633-core kept',fs.access(R..'/usr/sbin/hg633-keep') and (fs.readfile(R..'/usr/lib/opkg/status')or''):find('hg633-core',1,true)~=nil)
ok('no add-on script was run',not fs.access(R..'/stop-ran'))
p.root='';sys.call('rm -rf '..R);print(bad==0 and 'PRISTINE_LEFTOVERS_PASSED' or bad..' FAILED');os.exit(bad==0 and 0 or 1)
