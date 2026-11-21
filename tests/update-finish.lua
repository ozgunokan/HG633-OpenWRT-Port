local fs=require'nixio.fs';local app=require'luci.model.hg633upgrade'
local firmware=require'luci.model.hg633firmware';local json=require'luci.model.hg633upgradejson'
local finish=require'luci.model.hg633updatefinish'
local root=assert(arg[1]);assert(root:match('^/tmp/hg633%-finish%-test[.%-][%w_.%-]+$'));firmware.root=root
local function put(path,value)app.mkdir(root..path:match('^(.*)/[^/]+$'));assert(fs.writefile(root..path,value))end
local digest=string.rep('a',64)
app.sha=function(path)return fs.readfile(path)=='NEW-PAYLOAD'and digest or string.rep('b',64)end
app.now=function()return 10 end
put('/proc/version','Linux fixture #52\n');put('/usr/share/hg633-routing/test.txt','NEW-PAYLOAD')
put('/etc/hg633/firmware-update/pending/state','AWAITING_CONFIRMATION')
put('/etc/hg633/firmware-update/pending/deadline','600')
local journal={id='fixture-id',target_kernel='Linux fixture #52',release='fixture-release',files={{path='usr/share/hg633-routing/test.txt',size=11,sha256=digest}}}
put('/etc/hg633/firmware-update/pending/journal',json.encode(journal))
assert(finish.request()=='WAIT','Wait for network and web startup')
put('/tmp/hg633-routing/start.state','SERVICES_STARTED\n');put('/tmp/hg633-web/server.pid','321\n');put('/proc/321/cmdline','/usr/sbin/uhttpd\0-f\0')
put('/proc/version','Wrong kernel\n');assert(not pcall(finish.request));assert(not fs.access(firmware.pending()..'/confirm'))
put('/proc/version','Linux fixture #52\n');put('/usr/share/hg633-routing/test.txt','BAD-PAYLOAD');assert(not pcall(finish.request));assert(not fs.access(firmware.pending()..'/confirm'))
put('/usr/share/hg633-routing/test.txt','NEW-PAYLOAD');assert(finish.request());assert(fs.readfile(firmware.pending()..'/confirm')=='fixture-id')
firmware.prune_previous=function()end;firmware.finishcommit()
assert(fs.readfile(firmware.base()..'/previous/state')=='COMMITTED')
assert(fs.readfile(firmware.base()..'/installed-release')=='fixture-release')
assert(not finish.request(),'Completed update must be idempotent')
print('AUTOMATIC_UPDATE_FINISH_KERNEL_HASH_GUARDS_AND_EXISTING_JOURNAL_COMMIT_OK')
