-- Isolated Lua 5.1 lifecycle fixtures: no hardware commands are executed.
local files={['/proc/uptime']='100 0',['/proc/sys/kernel/random/boot_id']='boot-a'}
local encoded={};local serial=0;local queries=0;local background=0;local coreSeen=false;local driver=true
local fs={}
function fs.readfile(p)return files[p] end
function fs.writefile(p,v)files[p]=v;return true end
function fs.rename(a,b)files[b]=files[a];files[a]=nil;return true end
function fs.unlink(p)files[p]=nil;return true end
function fs.mkdir(p)if files[p] then return false end;files[p]=true;return true end
function fs.rmdir(p)files[p]=nil;return true end
function fs.access(p)if p:find('/sys/module/',1,true) or p=='/dev/ipcdrv' or p:find('/tricmd',1,true) then return driver end;return files[p]~=nil end
local function encode(d)serial=serial+1;local key='json-'..serial;encoded[key]=d;return key end
local function decode(s)assert(encoded[s],'invalid json');local t={};for k,v in pairs(encoded[s]) do t[k]=v end;return t end
local sys={call=function()background=background+1;return 0 end}
function sys.exec(cmd)
 queries=queries+1
 if cmd:find('is-dev-ready',1,true) then return 'Yes: 0' end
 if cmd:find('get-dsl-status',1,true) then return 'state: ShowTime\nmode: Vdsl2_ANNEX_B\nDownstream current rate: 66000\nUpstream current rate: 15000\nDownstream attenuation: 64\nSTStart: 300\nTotalStart: 400\n' end
 if cmd:find(' version ',1,true) then return 'Firmware version: 1.02.39\nDSP version: test\n' end
 if cmd:find('get-profile',1,true) then return '17a' end
 assert(files['/tmp/hg633-dsl-status/overview.json'],'core cache must precede detailed queries');coreSeen=true
 return 'DSL_QUERY_TIMEOUT'
end
package.preload['nixio.fs']=function()return fs end
package.preload['nixio']=function()return {getpid=function()return 123 end} end
package.preload['luci.sys']=function()return sys end
package.preload['luci.model.hg633upgradejson']=function()return {decode=decode} end
package.preload['luci.hg633json']=function()return {encode=encode} end
assert(loadfile(arg[1] or 'main/payload/usr/lib/lua/luci/model/hg633dsl.lua'))()
local m=package.loaded['luci.model.hg633dsl'];local n=0
local function check(x)n=n+1;assert(x,'case '..n)end
check(m.queries[1][1]=='status' and m.queries[2][1]=='version' and m.queries[3][1]=='profile')
check(m.collect());check(coreSeen);check(queries==6)
local q=queries;local o=m.overview();check(queries==q);check(o.synchronized);check(o.downstream=='66000 kbps');check(o.profile=='17a');check(o.firmware=='1.02.39');check(o.cache_age==0)
files['/proc/uptime']='120 0';o=m.overview();check(background==1);check(not o.stale)
files['/proc/uptime']='146 0';o=m.overview();check(o.stale and not o.synchronized)
files['/proc/uptime']='100 0';files['/tmp/hg633-dsl-status/lock']=true;o=m.overview();check(o.refreshing)
files['/tmp/hg633-dsl-status/lock']=nil;driver=false;o=m.overview();check(not o.available and not o.ready and not o.synchronized)
driver=true;files['/proc/sys/kernel/random/boot_id']='boot-b';o=m.overview();check(not o.synchronized and o.collected==0)
files['/proc/sys/kernel/random/boot_id']='boot-a';files['/proc/uptime']='90 0';o=m.overview();check(not o.synchronized and o.collected==0)
print('DSL_OVERVIEW_CACHE_'..n..'_CHECKS_PASSED')
