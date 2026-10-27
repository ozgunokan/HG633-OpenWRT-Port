-- Offline regression: no GPIO, network, files or process signalling.
local base=assert(arg[1]);local p=assert(loadfile(base..'/led-service/hg633ledpolicy.lua'))()
local tests=0
local function check(value,label) assert(value,label);tests=tests+1 end
local cmd='/usr/bin/lua\0/mnt/usb/HG633-DSL/field.lua\0/mnt/usb/HG633-DSL\0led-watch\0'
check(p.dsl_owner('123\n',cmd),'live exact watcher')
check(not p.dsl_owner('123',''),'dead PID')
check(not p.dsl_owner('123',cmd:gsub('led%-watch','monitor')),'monitor is not LED owner')
check(not p.dsl_owner('123',cmd:gsub('led%-watch','led-watch-extra')),'prefix attack')
check(not p.dsl_owner('123',cmd:sub(1,-2)),'missing NUL boundary')
check(not p.dsl_owner('123',cmd..'extra\0'),'foreign trailing argument')
check(not p.dsl_owner('123',cmd:gsub('/mnt/usb/HG633%-DSL/field.lua','/other/field.lua')),'base mismatch')
check(not p.dsl_owner('../1',cmd),'invalid PID')
local cache={dsl=1};local writes={}
local function write(n,on) writes[#writes+1]={n,on} end
check(p.drive('dsl',false,true,cache,write,false)=='delegated' and #writes==0 and cache.dsl==nil,'delegation clears stale cache and never drives GPIO89')
p.drive('internet',false,true,cache,write,false)
p.drive('wlan',true,true,cache,write,false)
check(#writes==2 and writes[1][1]=='internet' and not writes[1][2] and writes[2][1]=='wlan' and writes[2][2],'other LEDs remain live during DSL test')
p.drive('dsl',false,false,cache,write,false)
check(#writes==3 and writes[3][1]=='dsl' and not writes[3][2],'owner exit forces off even if previously cached off')
local on=p.safe(function() error('bad configuration') end);check(on==false,'status read failure turns that indicator off')
check(p.safe(function() return true,'radio up' end),'healthy radio remains on')
-- Execute the actual daemon with isolated fake adapters for one refresh.
local saved={};local names={'nixio.fs','nixio','luci.sys','luci.model.hg633ledpolicy','luci.model.hg633wan','luci.model.hg633wanlink','luci.model.hg633wifi'}
for _,name in ipairs(names) do saved[name]=package.loaded[name] end
local previous_arg=arg
local INTERNET,WLAN=88,79
local function scenario(options)
 local written,values,files={},{},{}
 local reads={['/tmp/hg633-dsl-field/led.pid']=options.owner and '123' or '',['/proc/123/cmdline']=options.owner and cmd or '',
 ['/tmp/hg633-routing/wan.state']=options.connected and 'CONNECTED' or 'WAITING_FOR_LEASE',
 ['/tmp/hg633-routing/wan.lease']='ip=192.0.2.2',
 ['/proc/net/route']='pppoe-wan 00000000 010200C0 0003',
 ['/sys/class/net/pppoe-wan/flags']='0x1',['/sys/class/net/wl0/flags']='0x1',['/sys/class/net/wl1/flags']='0x1'}
 package.loaded['nixio.fs']={readfile=function(path)return reads[path]end,mkdir=function()return true end,access=function()return false end,dir=function()return function()end end,rename=function(a,b) files[b]=files[a];return true end}
 package.loaded.nixio={getifaddrs=function()return {{name='pppoe-wan',family='inet',flags={up=true},addr='192.0.2.2'}}end,
 open=function(path)return {writeall=function(_,s)files[path]=s;return true end,close=function()end}end,
 nanosleep=function()error('END_OF_ONE_REFRESH')end}
 package.loaded['luci.sys']={exec=function(command)
  if command:find('mdio/read_inner',1,true) then return 'alias(data) = 00000004' end
  local pin=tonumber(command:match('gpio (%d+)'))
  if command:find('/leds/attr',1,true) then return 'alias(mode) = 00000001' end
  if command:find('/leds/write',1,true) then
   if options.fail_pin==pin then return 'ERROR CODE' end
   written[pin]=(written[pin] or 0)+1;values[pin]=tonumber(command:match('level (%d+)'));return ''
  end
  return 'alias(level) = '..string.format('%08x',values[pin] or 1)
 end}
 package.loaded['luci.model.hg633ledpolicy']=p
 package.loaded['luci.model.hg633wan']={read=function()if options.bad_wan then return nil,'invalid' end;return {enabled='1'} end}
 package.loaded['luci.model.hg633wanlink']={logical=function()return 'pppoe-wan'end,valid=function()return true end}
 package.loaded['luci.model.hg633wifi']={read=function()if options.bad_wifi then error('invalid wifi')end;return {wl0={enabled='1'},wl1={enabled='0'}}end}
 arg={'--watch'};local ok,err=pcall(assert(loadfile(base..'/led-service/hg633-leds')))
 check(not ok and tostring(err):find('END_OF_ONE_REFRESH',1,true),'daemon completes refresh before test boundary')
 return values,written,files['/tmp/hg633-leds/state'] or ''
end
local v,w,s=scenario({owner=true,connected=false})
check(v[INTERNET]==1 and v[WLAN]==0 and not w[89] and s:find('state=delegated',1,true),'offline WAN off, WLAN on, DSL delegated in real daemon')
v,w,s=scenario({owner=false,connected=true})
check(v[INTERNET]==0 and v[WLAN]==0 and v[89]==1,'connected WAN on, idle DSL off')
v,w,s=scenario({owner=true,bad_wan=true})
check(v[INTERNET]==1 and v[WLAN]==0 and not w[89],'nil WAN configuration does not freeze WLAN')
v,w,s=scenario({owner=true,connected=true,bad_wifi=true})
check(v[INTERNET]==0 and v[WLAN]==1,'Wi-Fi read exception does not freeze Internet LED')
v,w,s=scenario({owner=true,connected=true,fail_pin=INTERNET})
check(not w[INTERNET] and v[WLAN]==0 and not w[89] and s:find('internet_error=',1,true),'one GPIO fault does not block remaining LEDs')
for _,name in ipairs(names)do package.loaded[name]=saved[name]end;arg=previous_arg
local f=assert(io.open(base..'/field.lua'));local source=f:read('*a');f:close()
check(not source:find("nx.kill(ledpid",1,true) and source:find('led-service/install.sh',1,true),'field tool no longer pauses general LED service')
print('LED_OWNER_SELFTEST_OK: '..tests..' checks; no hardware touched')
