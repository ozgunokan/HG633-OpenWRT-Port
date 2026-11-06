-- Real ARM Lua/nixio filesystem fixture. Never points at the device root.
local fs=require'nixio.fs';local sys=require'luci.sys';local json=require'luci.model.hg633upgradejson'
local app=require'luci.model.hg633upgrade'
app.sha=function(p)return assert(sys.exec('sha256sum '..app.q(p)):match('^(%x+)'))end
local m=require'luci.model.hg633reset'
local root=assert(arg[1]);assert(root:match('^/tmp/hg633%-reset%-test[.%-][%w_.%-]+$'));m.root=root
local function write(p,s)app.mkdir(root..p:match('^(.*)/[^/]+$'));assert(fs.writefile(root..p,s))end
local bundle=assert(fs.readfile(arg[2]));write('/usr/share/hg633-routing/factory-defaults.json',bundle)
for _,p in ipairs({'/etc','/opt/zapret/ipset','/opt/zapret/files/fake','/usr/sbin','/root','/home','/var/log','/etc/hg633/button-recovery'})do app.mkdir(root..p)end
write('/etc/passwd','root:OLD-PASSWORD:0:0:root:/root:/bin/ash\n')
write('/etc/shadow','old-shadow');write('/etc/dropbear/authorized_keys','OLD-KEY');write('/etc/dropbear/host_rsa','OLD-HOST-KEY')
write('/etc/hg633/button-recovery/before-reset.tar.gz','OLD-BACKUP');write('/root/.ash_history','OLD-HISTORY')
write('/home/client/data','OLD-USER-DATA');write('/var/log/client.log','OLD-LOG')
write('/opt/zapret/ipset/hosts-auto.txt','OLD-LEARNED-DOMAIN');write('/opt/zapret/config','OLD-CONFIG')
write('/usr/sbin/program-sentinel','PROGRAM');write('/opt/zapret/files/fake/test.bin','FAKE-PACKET')
write('/external-usb/sentinel','USB');assert(fs.symlink(root..'/external-usb',root..'/etc/usb-link'))
local function check(v,msg)assert(v,msg)end
local function read(p)return fs.readfile(root..p)end
check(m.check().files>20,'valid generic defaults')
local preview=m.prepare('web','fixture-owner');check(preview.state=='PREPARED','web preview')
check(not pcall(m.arm,preview.id,'wrong-owner'),'owner checked');check(not m.bootrecover(),'preview reboot only cancels')
check(read('/etc/shadow')=='old-shadow','preview never deletes')
local request=m.prepare('physical');check(request.state=='REQUESTED','physical long press arms clean reset')
local modified=json.decode(bundle);modified.entries[#modified.entries+1]={path='etc/../escape',kind='file',mode=420,hex='00'}
write('/usr/share/hg633-routing/factory-defaults.json',json.encode(modified))
check(not pcall(m.apply),'invalid template refused');check(read('/etc/shadow')=='old-shadow','failed preflight keeps old data')
write('/usr/share/hg633-routing/factory-defaults.json',bundle)
-- Simulate interrupted early-boot cleanup, including missing storage marker.
local pending=json.decode(read('/hg633-reset.pending'));pending.state='CLEANING';write('/hg633-reset.pending',json.encode(pending));fs.unlink(root..'/etc/passwd')
check(m.bootrecover(),'interrupted reset resumes')
check(read('/etc/passwd'):match('^root::'),'blank root restored');check(not read('/etc/shadow'),'shadow removed')
check(not read('/etc/dropbear/authorized_keys')and not read('/etc/dropbear/host_rsa'),'keys removed')
check(not read('/etc/hg633/button-recovery/before-reset.tar.gz'),'no recovery copy')
check(not read('/root/.ash_history')and not read('/home/client/data')and not read('/var/log/client.log'),'history and user data removed')
check(read('/external-usb/sentinel')=='USB','symlink target untouched')
check(read('/usr/sbin/program-sentinel')=='PROGRAM'and read('/opt/zapret/files/fake/test.bin')=='FAKE-PACKET','firmware and fake packets preserved')
check(not read('/opt/zapret/config')and not read('/opt/zapret/ipset/hosts-auto.txt'),'upstream personal lists removed')
check(read('/etc/hg633/zapret-config/hosts-auto.txt')=='','managed learned list empty')
check(read('/etc/hg633/wan-config/network'):find("option enabled '0'",1,true),'WAN disabled')
check(read('/etc/hg633/admin-config/ssh'):find("option enabled '1'",1,true),'default SSH enabled')
check(read('/etc/hg633/wifi-config/factory.request')=='HG633_FACTORY_WIFI_V1\n','factory label must be reread')
check(not m.pending()and not m.bootrecover(),'reset intent consumed once')
local factory=require'luci.model.hg633factory';factory.root=root;factory.read_source=function()return 'TARGET-BOARD-FACTORY-KEY'end
check(factory.provision(),'factory key provision');local wifi=assert(require'luci.model.hg633wifi'.read(root..'/etc/hg633/wifi-config'))
check(wifi.wl0.key=='TARGET-BOARD-FACTORY-KEY'and wifi.wl1.key==wifi.wl0.key,'target label replaces previous Wi-Fi key')
print('FACTORY_RESET_ARM_FILESYSTEM_OK: purge, preview ownership, power-failure resume, symlink isolation, fresh defaults and label adoption; no device reset')
