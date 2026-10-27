-- HG633 offline field tool. Credentials stay in private RAM, never on USB.
local base=assert(arg[1]);local action=arg[2] or 'menu';local extra=arg[3] or ''
package.path=base..'/?.lua;'..package.path
local fs=require 'nixio.fs';local nx=require 'nixio';local sys=require 'luci.sys'
local json=require 'luci.model.hg633upgradejson';local encode=require('luci.hg633json').encode
local policy=require 'policy'
local root='/tmp/hg633-dsl-field';local stock='/tmp/hg633-dsl-test/stock/bin/'
local ppp_needles={'file\0'..root..'/ppp.options\0','/bin/sh\0'..root..'/ppp-launch\0'}
local out;local state={};local username,password='',''
local function read(p) return fs.readfile(p) or '' end
local function trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
local function quote(s) return "'"..tostring(s):gsub("'","'\\''").."'" end
local function uptime() return tonumber(read('/proc/uptime'):match('^[%d%.]+')) or 0 end
local function put(p,s) assert(fs.writefile(p,s),'Write failed: '..p) end
local function private(p,s) put(p..'.new',s);assert(fs.chmod(p..'.new',600));assert(fs.rename(p..'.new',p)) end
local function append(p,s) local f=assert(io.open(p,'a'));assert(f:write(s));f:close() end
local function event(kind,detail)
 if out then append(out..'/events.jsonl',encode({time=os.time(),uptime=uptime(),event=kind,detail=policy.sanitize(detail or '',username,password)})..'\n') end
end
local function save() private(root..'/session.json',encode({output=out,base=base,state=state})) end
local function restore()
 local x=json.decode(read(root..'/session.json'));assert(x.base==base,'Use the same kit path as start')
 out=x.output;state=x.state;assert(type(out)=='string' and type(state)=='table');return x
end
local function run(command,seconds)
 local text=sys.exec('sh '..quote(base..'/exec.sh')..' '..tostring(seconds or 5)..' /bin/sh -c '..quote(command)..' 2>&1')
 local clean=policy.sanitize(text,username,password);event('COMMAND',command..'\n'..clean)
 return text
end
local function tri(args)
 return run(quote(stock..'tricmd')..' '..args,5)
end
local function good(text)
 assert(not text:find('FIELD_COMMAND_TIMEOUT',1,true) and not text:find('Error!!',1,true) and not text:find('ERROR CODE',1,true) and not text:find('not found',1,true) and not text:find('Usage:',1,true) and not text:lower():find('invalid parameter',1,true),'Command refused or timed out; inspect USB log')
 return text
end
local function cli(path,args) return good(run('/v/hc '..quote('/v/cli/'..path)..' -v '..args,5)) end
local function alive(path,needle)
 local pid=read(path):match('^%s*(%d+)%s*$');if not pid then return nil end
 local command=read('/proc/'..pid..'/cmdline')
 for _,part in ipairs(type(needle)=='table' and needle or {needle}) do if command:find(part,1,true) then return tonumber(pid) end end
 return nil
end
local function stop_pid(path,needle)
 local p=alive(path,needle);if p then nx.kill(p,15);nx.nanosleep(1,0);if alive(path,needle) then nx.kill(p,9) end end
 fs.unlink(path)
end
local function usb_check()
 local best
 for line in read('/proc/mounts'):gmatch('[^\n]+') do
  local device,mount,typ,opts=line:match('^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)')
  if mount then mount=mount:gsub('\\040',' ')
   if device:match('^/dev/sd[a-z]%d*$') and (base==mount or base:sub(1,#mount+1)==mount..'/') then
    assert((','..opts..','):find(',rw,',1,true),'USB is read-only')
    best=mount
   end
  end
 end
 assert(best,'Kit must run from a mounted /dev/sdX USB filesystem; RAM fallback is refused')
 local d=sys.exec('df -k '..quote(base));local free
 for line in d:gmatch('[^\n]+') do local _,_,a=line:match('(%d+)%s+(%d+)%s+(%d+)%s+%d+%%');if a then free=tonumber(a) end end
 assert(free and free>=65536,'At least 64 MiB free USB space is required')
 return best
end
local function verify()
 assert(sys.call('test "$(id -u)" = 0')==0,'Run as root on the HG633')
 for line in read(base..'/SHA256SUMS'):gmatch('[^\r\n]+') do
  local h,n=line:match('^(%x+)%s+(%S+)$');assert(h and #h==64 and n and not n:find('..',1,true) and n:sub(1,1)~='/','Invalid manifest')
  local got=sys.exec('/usr/sbin/hg633-sha256 '..quote(base..'/'..n)):match('^(%x+)');assert(got==h,'Kit file checksum mismatch: '..n)
 end
 assert(#read(base..'/SHA256SUMS')>100,'Missing kit manifest')
 print('KIT_HASHES_OK')
end
local function capture(tag)
 local path=out..'/'..tag..'.txt'
 local text=run('cat /proc/version; cat /proc/uptime; cat /proc/modules; cat /proc/net/dev; route -n; cat /proc/interrupts',5)
 put(path,policy.sanitize(text,username,password))
 -- Only DSL-related kernel diagnostics, never configuration files or PPP secrets.
 put(out..'/'..tag..'-kernel-dsl.txt',run("dmesg | grep -Ei 'TRI_IPC|DFE_STATE|dsl down|dsl up|ipcdrv|tri_ctl|HG633 DSL' | tail -n 80",5))
end
local function cfe_evidence()
 local dump='/v/cli/debug/app/res/dump_intf'
 if fs.access(dump) then
  local node=root..'/kmsg'
  if not fs.access(node) then sys.call('mknod '..quote(node)..' c 1 11') end
  local function stamp(s) local f=assert(nx.open(node,'w'));assert(f:writeall('<6>'..s..'\n'));f:close() end
  local marker='HG633_FIELD_'..math.floor(uptime()*100)
  local ok,err=pcall(function()
   stamp(marker..'_BEGIN')
   run('/v/hc '..dump..' -v ifname '..quote(state.device),5)
   stamp(marker..'_END')
   local log=sys.exec('dmesg');local section=log:match(marker..'_BEGIN(.-)'..marker..'_END')
   if section then put(out..'/dsl-cfe-interface.txt',policy.sanitize(section,username,password)) end
  end)
  if not ok then event('CFE_DIAG_WARNING',tostring(err)) end
 end
 local get='/v/cli/debug/sdk/sd56xx/level_0/special_pkt/get_act'
 if fs.access(get) then
  local commands={}
  for port=0,15 do for _,proto in ipairs({32,33,34,35,36,40}) do commands[#commands+1]='/v/hc '..get..' -v port '..port..' protoid '..proto end end
  put(out..'/ppp-cfe-capture-readback.txt',run(table.concat(commands,'; '),15))
 end
end
local function observe(prompt)
 io.write(prompt..' [e=evet / h=hayir / b=bakamiyorum]: ');io.flush()
 local s=io.read('*l') or 'b';event('HUMAN_OBSERVATION',prompt..' = '..s);return s
end
local function spawn(which,pidfile)
 assert(sys.call('sh -c '..quote('trap "" HUP; exec /usr/bin/lua '..quote(base..'/field.lua')..' '..quote(base)..' '..which)..' >'..quote(root..'/'..which..'.log')..' 2>&1 </dev/null & echo $! >'..quote(pidfile))==0)
end
-- v6: read-only front-panel evidence. No GPIO writes, no service signals.
-- PRIVATE USB record: may contain local WAN state/addresses; never publish.
local function led_diagnostics(tag)
 local script=[[
echo "PRIVATE FIELD RECORD: may contain WAN state/addresses. Do not upload."
echo "uptime=$(cut -d' ' -f1 /proc/uptime) epoch=$(date +%s)"
echo "## normal LED service"
p=$(cat /tmp/hg633-leds/watch.pid 2>/dev/null); echo "watch.pid=$p"
if [ -n "$p" ]; then
 if [ -d "/proc/$p" ]; then echo "process=alive"; else echo "process=missing"; fi
 echo "cmdline=$(tr '\000' ' ' <"/proc/$p/cmdline" 2>/dev/null)"
fi
h=$(cat /tmp/hg633-leds/heartbeat 2>/dev/null); echo "heartbeat=$h"
case "$h" in ''|*[!0-9]*) echo "heartbeat_age=unknown";; *) echo "heartbeat_age_seconds=$(( $(date +%s)-h ))";; esac
ls -la /tmp/hg633-leds 2>&1
echo "## LED state file"; cat /tmp/hg633-leds/state 2>&1
for f in /tmp/hg633-leds/*.log /tmp/hg633-leds*.log /tmp/hg633-dsl-field/led-restore.log; do
 [ -f "$f" ] && { echo "## $f (last 40 lines)"; tail -n 40 "$f"; }
done
echo "## LED processes"; ps | grep -i 'hg633-leds' | grep -v grep
echo "## wifi radios"
for d in wl0 wl1; do echo "$d flags=$(cat /sys/class/net/$d/flags 2>/dev/null) operstate=$(cat /sys/class/net/$d/operstate 2>/dev/null)"; done
echo "## WAN decision inputs"
echo "wan.state=$(cat /tmp/hg633-routing/wan.state 2>/dev/null)"
echo "wan.lease=$(head -n 3 /tmp/hg633-routing/wan.lease 2>/dev/null)"
echo "default routes:"; awk '$2=="00000000"' /proc/net/route
echo "## GPIO read-only (79=wlan 88=internet 89=dsl)"
for g in 79 88 89; do
 echo "gpio $g attr: $(/v/hc /v/cli/hg633/leds/attr -v gpio $g 2>&1 | grep -i 'alias' | tr '\n' ' ')"
 echo "gpio $g read: $(/v/hc /v/cli/hg633/leds/read -v gpio $g 2>&1 | grep -i 'alias' | tr '\n' ' ')"
done
]]
 local text=run(script,15)
 local ok,wifi=pcall(function() return require('luci.model.hg633wifi').read() end)
 local enabled={}
 for _,d in ipairs({'wl0','wl1'}) do enabled[#enabled+1]=d..'.enabled='..(ok and type(wifi)=='table' and type(wifi[d])=='table' and tostring(wifi[d].enabled) or 'unreadable') end
 text=text..'## wifi configuration\n'..table.concat(enabled,' ')..(ok and '' or ' error='..tostring(wifi))..'\n'
 put(out..'/led-diagnostics-'..tag..'.txt',policy.sanitize(text,username,password))
 event('LED_DIAGNOSTICS',tag)
end
local function start()
 local mount=usb_check();verify()
 assert(not alive(root..'/monitor.pid',base..'/field.lua'),'Test is already running; use status or stop')
 assert(not alive(root..'/led.pid',base..'/field.lua'),'LED test is still running; use stop first')
 fs.mkdir(root,700)
 fs.unlink(root..'/stop');fs.unlink(root..'/led-override')
 local results=mount..'/HG633-DSL-RESULTS';if not fs.access(results) then assert(fs.mkdir(results,700)) end
 for i=1,99 do
  local candidate=results..'/'..os.date('!%Y%m%d-%H%M%S')..'-u'..math.floor(uptime())..'-'..i
  if fs.mkdir(candidate,700) then out=candidate;break end
 end
 assert(out,'Cannot create results directory');assert(fs.mkdir(out..'/samples',700))
 put(out..'/README.txt','HG633 DSL field results. Wall clock may be unset: compare uptime values. No PPP credentials are intentionally saved. GPIO readback is not proof of visible light. Real DSL Internet and recovery must be judged from the evidence, not from script completion.\n')
 state={started=uptime(),max_seconds=7200};save();event('START','Kernel #49; RAM-only DSL runtime; no raw NAND or MAIN flashing')
 -- v6: record the normal LED service BEFORE the LED source install/restart,
 -- so a pre-existing front-panel fault is not hidden by the install.
 led_diagnostics('before-led-install')
 -- Install only the reviewed LED service; never pause all LEDs for DSL.
 assert(sys.call('/bin/sh '..quote(base..'/led-service/install.sh')..' '..quote(base)..' >'..quote(out..'/led-install.log')..' 2>&1')==0,'LED service update failed; DSL test not started; see led-install.log')
 nx.nanosleep(3,0);led_diagnostics('after-led-install')
 capture('before')
 -- v6: prepare.sh nests its own bounded calls (firmware upload alone may use
 -- 35 s). Now that limits are really enforced, give the whole step 90 s.
 local boot=run('/bin/sh '..quote(base..'/prepare.sh')..' '..quote(base),90)
 assert(boot:find('DSL_RUNTIME_READY_NO_AUTOBOOT',1,true),'DSL bootstrap did not pass readiness checks; inspect USB log')
 local original=policy.line(tri('get-dsl-status'));state.original_line=original
 save()
 spawn('led-watch',root..'/led.pid');spawn('monitor',root..'/monitor.pid')
 if original:lower()~='showtime' then
  good(tri('set-mode 63 1'));good(tri('dsl-line enable'));state.enabled_line=true;save()
 end
 print('TEST_BASLADI. Sonuclar: '..out)
 print('DSL ararken LED yaklasik saniyede bir degisir; ShowTime olunca sabit yanar.')
 print('PPPoE icin: sh start.sh pppoe | LED icin: sh start.sh led-test')
 print('Kabloyu cek/tak testinde mark cable-out ve mark cable-in kullan. Bitir: sh start.sh stop')
end
local function ledwatch()
 restore();local last;local tick=0;local started=uptime()
 local function level(on)
  local attr=run('/v/hc /v/cli/hg633/leds/attr -v gpio 89',2)
  assert(tonumber(attr:match('alias%(mode%s*%)%s*=%s*(%x+)') or '',16)==1,'DSL LED is not an output GPIO')
  good(run('/v/hc /v/cli/hg633/leds/write -v gpio 89 level '..(on and '0' or '1'),2))
  local got=run('/v/hc /v/cli/hg633/leds/read -v gpio 89',2)
  local n=tonumber(got:match('alias%(level%s*%)%s*=%s*(%x+)') or '',16)
  event('LED_GPIO_READBACK','expected='..(on and '0' or '1')..' actual='..tostring(n))
  assert(n==(on and 0 or 1),'LED GPIO readback mismatch')
 end
 local function work()
  -- v5: one failed GPIO write/readback no longer ends the whole watcher
  -- (that silently stopped LINE_SAMPLE records for the rest of the test).
  local failures=0
  while not fs.access(root..'/stop') and uptime()-started<state.max_seconds do
   local text=tri('get-dsl-status');local line=policy.line(text)
   local valid=line~='Unavailable' and not text:find('Error!!',1,true) and not text:find('FIELD_COMMAND_TIMEOUT',1,true)
   local mode,on=policy.led(line,valid,tick);local override=read(root..'/led-override')
   local until_,manual=override:match('^(%d+) (%w+)$')
   if until_ and tonumber(until_)>uptime() then mode=manual;on=manual=='on' or manual=='blink' and tick%2==0 end
   private(root..'/live-line',encode({uptime=uptime(),state=line,valid=valid,led_mode=mode,on=on}))
   if on~=last then
    local ok,err=pcall(level,on)
    if ok then last=on;failures=0 else
     last=nil;failures=failures+1;event('LED_WATCH_ERROR',tostring(err)..' consecutive='..failures)
     assert(failures<30,'DSL LED GPIO failed 30 times in a row')
    end
   end
   event('LINE_SAMPLE',encode({state=line,valid=valid,expected_led=mode,on=on}))
   tick=tick+1;nx.nanosleep(1,0)
  end
 end
 local ok,err=pcall(work);pcall(level,false)
 if state.restart_leds then sys.call('/bin/sh /usr/sbin/hg633-leds-start >/tmp/hg633-dsl-field/led-restore.log 2>&1') end
 if not ok then event('LED_WATCH_FAILED',tostring(err));error(err) end
end
local function monitor()
 restore();local started=uptime();local n=0
 while not fs.access(root..'/stop') and uptime()-started<state.max_seconds do
  local ok,err=pcall(function()
   local model=require 'luci.model.hg633dsl';model.collect();local s=model.snapshot()
   put(out..'/samples/'..string.format('%04d',n)..'.json',encode(s))
   event('SNAPSHOT',s.line_state..' fresh='..tostring(not s.stale)..' ready='..tostring(s.ready))
  end)
  if not ok then event('MONITOR_ERROR',tostring(err)) end
  if n%4==0 then capture('sample-'..string.format('%04d',n)) end
  sys.call('sync');n=n+1
  for _=1,30 do if fs.access(root..'/stop') then break end;nx.nanosleep(1,0) end
 end
 event('MONITOR_FINISHED','bounded collection complete; run stop before removing USB')
end
local function ledtest()
 restore();assert(alive(root..'/led.pid',base..'/field.lua'),'Start the field test first')
 for _,mode in ipairs({'off','on','blink'}) do
  -- The override window is 600 s. It is NOT guaranteed to last until the
  -- answer: validity at answer time is recorded, and a late answer is
  -- marked as not describing the requested mode.
  local until_=math.floor(uptime()+600)
  private(root..'/led-override',tostring(until_)..' '..mode)
  print('DSL LED testi: '..mode..' (en fazla 10 dk). Diger LEDler bu testte degistirilmiyor.');nx.nanosleep(3,0)
  local answer=observe('Fiziksel DSL LED beklenen durumda mi: '..mode)
  local at=uptime();local current=read(root..'/led-override')
  local active=current==tostring(until_)..' '..mode and at<until_
  local live=read(root..'/live-line')
  event('LED_SELFTEST_STEP',encode({requested=mode,answer=answer,answered_uptime=at,override_until=until_,override_active_at_answer=active,live=live}))
  if not active then print('UYARI: Cevap geldiginde override suresi dolmustu; bu cevap '..mode..' durumu icin gecerli sayilmaz.') end
 end
 fs.unlink(root..'/led-override');event('LED_SELFTEST_DONE','Automatic line-state policy resumed')
end
local function prompt(label,default)
 io.write(label..(default and ' ['..default..']' or '')..': ');io.flush()
 local s=io.read('*l');assert(s,'Input ended');if s=='' and default then s=default end;return s
end
local function secret()
 local f=assert(io.popen(quote(root..'/bin/read-secret'),'r'),'Use interactive SSH with a terminal')
 local s=f:read('*l');f:close();io.write('\n');assert(s,'Hidden input failed; use interactive SSH with a terminal');return s
end
local function numeric(s,lo,hi) local n=tonumber(s);assert(n and n%1==0 and n>=lo and n<=hi,'Invalid number');return tostring(n) end
local function pppquote(s)
 assert(type(s)=='string' and #s>0 and #s<=256 and not s:find('[%z\1-\31\127]'),'Invalid PPP field')
 return '"'..s:gsub('[\\"]','\\%0')..'"'
end
local function owns_root()
 local ok,x=pcall(json.decode,read(root..'/native-root.json'))
 return ok and type(x)=='table' and x.ifindex==trim(read('/sys/class/net/nas0/ifindex')) and x.ifindex~='' and x.boot==trim(read('/proc/sys/kernel/random/boot_id'))
end
local function wait_missing(dev)
 for _=1,50 do if not fs.access('/sys/class/net/'..dev) then return true end;nx.nanosleep(0,100000000) end
 return not fs.access('/sys/class/net/'..dev)
end
local probes=require 'probes'
local function probe_context()
 return {root=root,out=out,state=state,read=read,run=run,event=event,put=put,save=save,encode=encode,stop_pid=stop_pid,say=print,
  launch=function(command) assert(sys.call(command)==0,'Could not start bounded capture') end,
  sleep=function() nx.nanosleep(0,200000000) end,
  dsl_snapshot=function() local m=require 'luci.model.hg633dsl';m.collect();return m.snapshot() end}
end
local function cleanup_path()
 local warnings={};local function warn(s) warnings[#warnings+1]=s;event('CLEANUP_WARNING',s) end
 probes.stop_capture(probe_context())
 if not probes.routes_cleanup(probe_context()) then warn('An unverified probe route was left untouched') end
 stop_pid(root..'/ppp.pid',ppp_needles)
 fs.unlink(root..'/ppp.options');fs.unlink(root..'/ppp-launch');fs.unlink(root..'/lease')
 if not wait_missing('ppp-dsltest') then
  warn('Test PPP netdev is still present; lower devices were not removed')
 else
  if state.vlan_created then
   if fs.access('/sys/class/net/'..state.device) then
    if owns_root() and policy.owned_index(state.vlan_ifindex,trim(read('/sys/class/net/'..state.device..'/ifindex'))) then
     run('ifconfig '..quote(state.device)..' down',5)
     local ok,why=pcall(cli,'api/intf/delete','ifname '..state.device);if not ok then warn(tostring(why)) end
    else warn('VLAN ownership changed; refusing removal') end
   end
   if wait_missing(state.device) then state.vlan_created=nil else warn('VLAN removal incomplete; reboot required') end
  end
  if state.xtm_address and not state.vlan_created then
   if fs.access('/sys/class/net/dsl_field') then
    if owns_root() and policy.owned_index(state.dsl_ifindex,trim(read('/sys/class/net/dsl_field/ifindex'))) then
     run('ifconfig dsl_field down',5)
     -- Stock xtmcmd --deletenetdev passes an empty CFE ifname. Name the
     -- owned Linux netdev explicitly, then verify both layers separately.
     local ok,why=pcall(cli,'api/intf/delete','ifname dsl_field');if not ok then warn(tostring(why)) end
    else warn('DSL netdev ownership changed; refusing removal') end
   end
   if wait_missing('dsl_field') then
    run(quote(stock..'xtmcmd')..' conn --delete '..quote(state.xtm_address),5)
    local back=state.connection_id and tri('get-conn '..state.connection_id) or ''
    if back:find('connen: disable',1,true) then state.xtm_address=nil else warn('XTM connection disable readback incomplete; reboot required') end
   else warn('DSL netdev removal incomplete; retained owned state for stop/reboot') end
  end
  if state.qos_index and not state.xtm_address then run(quote(stock..'xtmcmd')..' tdte --delete '..state.qos_index,5);state.qos_index=nil end
 end
 local root_down=not state.root_created
 if state.root_created then
  if owns_root() then
   local down=run('ifconfig nas0 down; echo FIELD_ROOT_DOWN_EXIT=$?',5)
   local flags=tonumber(trim(read('/sys/class/net/nas0/flags')))
   root_down=down:find('FIELD_ROOT_DOWN_EXIT=0',1,true)~=nil and flags~=nil and flags%2==0
   if not root_down then warn('Owned root down-state could not be verified; reboot required') end
  else warn('Root ownership changed; no root link change was made') end
 end
 if not state.xtm_address and not state.vlan_created then
  state.device=nil
  if state.xtm_tables_ours then
   for _,p in ipairs({'/tmp/tri_xtm_devinfo','/tmp/tri_conn_qos','/tmp/tri_xtm_txqt','/tmp/tri_xtm_qost'}) do fs.unlink(p) end
   state.xtm_tables_ours=nil
  end
 end
 state.cleanup_reboot_required=#warnings>0;save()
 put(out..'/cleanup-result.json',encode({complete=#warnings==0,reboot_required=#warnings>0,warnings=warnings,root_left_down_until_reboot=root_down,real_line_cleanup_qualification_pending=true})..'\n')
 if #warnings>0 then print('TEMIZLIK_EKSIK: Kayitlar korundu. Tam RAM temizligi icin stop sonrasi reboot -f gerekir.') end
 return #warnings==0
end
local function pppoe()
 restore();assert(alive(root..'/monitor.pid',base..'/field.lua'),'Run start first')
 print('Deneysel DSL veri yolu testi. Ethernet WAN ayari, varsayilan rota ve LAN NAT degismez.')
 print('Bu test PPP/IPCP ve routerdan DSL uzerinden ping, DNS, TCP, HTTP ve dogrulanmis HTTPS dener; LAN istemcilerine internet aktarmayi kurmaz.')
 assert(not state.xtm_address,'Previous data-path attempt is still owned; use stop then start')
 -- A router without NTP starts in the past; HTTPS can then never verify.
 -- Only a clock before the kit release is certainly wrong; a later clock is
 -- recorded but not treated as proof of correct time.
 event('ROUTER_CLOCK_AT_PPPOE',os.date('!%Y-%m-%dT%H:%M:%SZ')..' epoch='..os.time()..' before_release_floor='..tostring(policy.clock_before_floor(os.time())))
 if policy.clock_before_floor(os.time()) then
  print('UYARI: Router saati kit tarihinden once: '..os.date('!%Y-%m-%d %H:%M UTC')..'. HTTPS sertifika dogrulamasi bu saatle gecemez.')
  print('Duzeltmek icin: LuCI > System > System > Sync with browser, ya da: date -u -s "2026-10-27 08:00:00" (gercek UTC saati yaz).')
  local go=prompt('Yine de devam edilsin mi? (e/h)','h')
  if go~='e' then print('PPP denenmedi. Saati duzeltip tekrar: sh start.sh pppoe');return end
 end
 username=prompt('PPPoE kullanici adi');assert(#username>0 and #username<=128)
 password=secret();pppquote(username);pppquote(password)
 local mode=prompt('Hat tipi: vdsl veya adsl','vdsl');assert(mode=='vdsl' or mode=='adsl')
 local vlan='';local vpi,vci,encap
 if mode=='vdsl' then local v=prompt('VLAN ID (0 = etiketsiz)','35');v=numeric(v,0,4094);if v~='0' then vlan=v end
 else vpi=numeric(prompt('VPI','8'),0,255);vci=numeric(prompt('VCI','35'),32,65535);encap=prompt('EOA kapsulleme: llc veya vc','llc');assert(encap=='llc' or encap=='vc') end
 local config='type='..mode..' vlan='..vlan..' vpi='..tostring(vpi)..' vci='..tostring(vci)..' encapsulation='..tostring(encap)
 event('PPP_TEST_REQUESTED',config..'; credentials omitted')
 local wait_seconds=extra~='' and tonumber(numeric(extra,1,300)) or 300
 print('ShowTime en fazla '..wait_seconds..' saniye bekleniyor...')
 local deadline=uptime()+wait_seconds;local synced=false
 while uptime()<deadline do
  if policy.line(tri('get-dsl-status')):lower()=='showtime' then synced=true;break end
  nx.nanosleep(2,0)
 end
 if not synced then event('PPP_NOT_ATTEMPTED','NO_DSL_SHOWTIME');print('SENKRON_YOK. PPP denenmedi. Sifre hatasi sonucu degildir.');username='';password='';return end
 local l2=tri('get-layer2-mode'):lower()
 assert(mode=='vdsl' and l2:find('ptm',1,true) or mode=='adsl' and l2:find('atm',1,true),'Negotiated transport differs from your selection')
 assert(not fs.access('/sys/class/net/nas0'),'DSL root already exists. Reboot before a new data-path attempt; stock root teardown/reuse is not qualified')
 for _,p in ipairs({'/tmp/tri_xtm_devinfo','/tmp/tri_conn_qos','/tmp/tri_xtm_txqt','/tmp/tri_xtm_qost'}) do assert(not fs.access(p),'Existing vendor DSL/XTM state: '..p) end
 for i=0,7 do assert(tri('get-conn '..i):find('connen: disable',1,true),'Existing or unreadable DSL connection slot; refusing to replace it') end
 -- Same physical root as stock hsanportinit; XTM builds the PVC mapping.
 if not fs.access('/sys/class/net/nas0') then
  cli('api/intf/addroot','fatherifname eth0 ifname nas0 porttype 2 phyport 0')
  assert(fs.access('/sys/class/net/nas0'),'Stock DSL root did not appear')
  private(root..'/native-root.json',encode({ifindex=trim(read('/sys/class/net/nas0/ifindex')),boot=trim(read('/proc/sys/kernel/random/boot_id'))}))
 end
 assert(owns_root(),'DSL root ownership mismatch');state.root_created=true;save()
 run('ifconfig nas0 0.0.0.0 up',5)
 state.xtm_address=mode=='vdsl' and '1.1' or '1.'..vpi..'.'..vci;state.xtm_tables_ours=true;save()
 local args=' 0'
 if mode=='adsl' then
  good(run(quote(stock..'xtmcmd')..' tdte --add ubr',5))
  local tabletext=good(run(quote(stock..'xtmcmd')..' tdte --show',5));local indexes={}
  for line in tabletext:gmatch('[^\r\n]+') do local n=line:match('^%s*(%d+)%s+ubr%s');if n then indexes[#indexes+1]=n end end
  assert(#indexes==1,'Cannot identify the new ATM UBR descriptor');state.qos_index=indexes[1];save()
  args=' aal5 '..state.qos_index..' '..(encap=='llc' and 'llcsnap_eth' or 'vcmux_eth')
 end
 good(run(quote(stock..'xtmcmd')..' conn --add '..quote(state.xtm_address)..args,10))
 local active_ids={}
 for i=0,7 do if tri('get-conn '..i):find('connen: enable',1,true) then active_ids[#active_ids+1]=i end end
 assert(#active_ids==1,'Cannot identify the single new DSL connection');state.connection_id=active_ids[1];save()
 good(run(quote(stock..'xtmcmd')..' conn --createnetdev '..quote(state.xtm_address)..' dsl_field',10))
 assert(fs.access('/sys/class/net/dsl_field'),'XTM netdev did not appear; data path is unproven')
 run('ifconfig dsl_field 0.0.0.0 up',5);state.device='dsl_field';state.dsl_ifindex=trim(read('/sys/class/net/dsl_field/ifindex'));assert(state.dsl_ifindex:match('^%d+$'));save()
 if vlan~='' then
  local mac=trim(read('/sys/class/net/dsl_field/address'));assert(mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'))
  local child='dsl_field.'..vlan
  cli('api/intf/add','fatherifname dsl_field ifname '..child..' mapmode 4 matchmode 0 vid '..vlan..' dmac '..mac..' pri 0 allocwanid 1')
  assert(fs.access('/sys/class/net/'..child),'CFE VLAN netdev did not appear')
  state.device=child;state.vlan_created=true;state.vlan_ifindex=trim(read('/sys/class/net/'..child..'/ifindex'));assert(state.vlan_ifindex:match('^%d+$'));save();run('ifconfig '..child..' 0.0.0.0 up',5)
  -- Determine the newly allocated firmware channel by readback; never guess ID.
  good(tri('set-conn id '..state.connection_id..' vfg enable vid '..vlan..' l2md ptm en enable'))
  local back=tri('get-conn '..state.connection_id);assert(back:find('vid: '..vlan..'\n',1,true),'Firmware VLAN readback mismatch')
 end
 cfe_evidence()
 for _,m in ipairs({{'pppox','/lib/modules/hg633_pppox.ko'},{'pppoe','/lib/modules/hg633_pppoe.ko'}}) do
  if not fs.access('/sys/module/'..m[1]) then good(run('insmod '..m[2],5)) end
 end
 if not fs.access('/dev/ppp') then assert(sys.call('mknod /dev/ppp c 108 0')==0) end
 local options={'nodetach','noauth','hide-password','noipdefault','nodefaultroute','nopersist','maxfail 1','novj','nodeflate','nobsdcomp','ipcp-accept-local','ipcp-accept-remote','ifname ppp-dsltest','linkname hg633-dsl-field','mtu 1492','mru 1492',
 'plugin /usr/lib/pppd/2.4.4/rp-pppoe.so','nic-'..state.device,'user '..pppquote(username),'password '..pppquote(password),
 'ip-up-script '..root..'/ppp-up','ip-down-script /bin/true','logfile '..root..'/ppp.log'}
 private(root..'/ppp-up','#!/bin/sh\n[ "$1" = ppp-dsltest ] || exit 1\nprintf "%s %s %s\\n" "$1" "$4" "$5" >/tmp/hg633-dsl-field/lease\n')
 assert(fs.chmod(root..'/ppp-up',700));private(root..'/ppp.options',table.concat(options,'\n')..'\n')
 assert(not fs.access('/sys/class/net/ppp-dsltest'),'Test PPP interface already exists')
 local default_before=run('route -n | awk \'$1=="0.0.0.0" {print}\'',5)
 private(root..'/ppp.log','');fs.unlink(root..'/lease')
 private(root..'/ppp-launch','#!/bin/sh\ntrap "" HUP\nexec /usr/sbin/pppd file '..root..'/ppp.options\n')
 assert(sys.call('/bin/sh '..root..'/ppp-launch >'..root..'/ppp-console.log 2>&1 </dev/null & echo $! >'..root..'/ppp.pid')==0)
 local waited=policy.wait_ppp({now=uptime,lease=function() return read(root..'/lease') end,owned=function() return alive(root..'/ppp.pid',ppp_needles) end,sleep=function() nx.nanosleep(1,0) end},90,5)
 local lease=read(root..'/lease');if not policy.lease(lease) then lease='' end
 local log=read(root..'/ppp.log')..read(root..'/ppp-console.log')
 put(out..'/ppp-process.json',encode(waited)..'\n');event('PPP_PROCESS_WAIT',encode(waited))
 put(out..'/ppp-sanitized.log',policy.sanitize(log,username,password));event('PPP_RESULT',policy.ppp_result(log,lease,waited))
 if lease~='' then
  event('PPP_LEASE',lease)
  local tested,why=pcall(probes.run,probe_context())
  if not tested then
   event('INTERNET_PROBE_ERROR',tostring(why));put(out..'/internet-probe-error.txt',policy.sanitize(tostring(why),username,password)..'\n')
   print('IPCP_UP, ancak Internet testi tamamlanamadi; internet-probe-error.txt kaydina bak.')
  end
 else print('PPP_IPCP_YOK. Sonuc: '..policy.ppp_result(log,'',waited));print('PADO yoksa hesap sifresi reddedilmis sayilmaz; DSL veri yolu veya servis tarafi olabilir.') end
 local default_after=run('route -n | awk \'$1=="0.0.0.0" {print}\'',5)
 event('DEFAULT_ROUTE_UNCHANGED',tostring(default_before==default_after))
 assert(default_before==default_after,'Unexpected default route change: stop the test and inspect logs')
 local cleaned=cleanup_path();event('PPP_TEST_COMPLETE','cleanup_complete='..tostring(cleaned));username='';password='';sys.call('sync')
 print('Deneme bitti; DSL senkron izleme suruyor. Yeni veri yolu denemesi icin stop ve reboot gerekir.')
end
local function stop()
 restore();event('STOP_REQUESTED','Collecting final evidence')
 private(root..'/stop','1')
 local ppp_ok,ppp_err=pcall(cleanup_path);if not ppp_ok then event('CLEANUP_WARNING',tostring(ppp_err)) end
 nx.nanosleep(2,0)
 stop_pid(root..'/monitor.pid',base..'/field.lua');stop_pid(root..'/led.pid',base..'/field.lua')
 if state.enabled_line then tri('dsl-line disable') end
 -- Daemon start: never inside the bounded runner, whose output-holder
 -- timeout would stop a daemon that keeps the pipe open.
 if state.restart_leds then sys.call('/bin/sh /usr/sbin/hg633-leds-start >/tmp/hg633-dsl-field/led-restore.log 2>&1') end
 fs.unlink(root..'/led-override');capture('after');pcall(led_diagnostics,'at-stop')
 event('STOP_COMPLETE','DSL modules remain RAM-only; do not rmmod ipcdrv. Reboot is complete runtime cleanup.')
 sys.call('sync');print('KAYIT_TAMAMLANDI: '..out)
 print('USB cikarmadan once: cd / ; umount <USB baglama noktasi>')
end
if action=='menu' then
 print('HG633 DSL SAHA TESTI\n1 Baslat\n2 PPPoE sihirbazi\n3 LED fiziksel testi\n4 Durum\n5 Durdur ve kaydet\n6 Paket hash kontrolu')
 local n=prompt('Secim');action=({['1']='start',['2']='pppoe',['3']='led-test',['4']='status',['5']='stop',['6']='verify'})[n] or 'help'
end
local operations={start=start,pppoe=pppoe,['led-test']=ledtest,stop=stop,verify=verify,monitor=monitor,['led-watch']=ledwatch,
 status=function() restore();print('USB: '..out);print('monitor='..tostring(alive(root..'/monitor.pid',base..'/field.lua')));print('led='..tostring(alive(root..'/led.pid',base..'/field.lua')));print(read(root..'/live-line')) end,
 mark=function() restore();assert(#extra<128 and not extra:find('[%z\1-\31]'));event('USER_MARK',extra);print('Isaret kaydedildi: '..extra);sys.call('sync') end,
 help=function() print('sh start.sh [start|pppoe|led-test|status|mark cable-out|mark cable-in|stop|verify]') end}
local fn=operations[action];assert(fn,'Unknown field command')
local ok,err=pcall(fn)
if not ok then
 if fs.access(root..'/bin/read-secret') then sys.call(quote(root..'/bin/read-secret')..' --echo-on >/dev/null 2>&1') end
 event('FAILED',tostring(err))
 if action=='pppoe' then pcall(cleanup_path);fs.unlink(root..'/ppp.options');fs.unlink(root..'/ppp.log');fs.unlink(root..'/ppp-console.log') end
 if action=='start' then
  fs.unlink(root..'/led-override');if fs.access(root) then private(root..'/stop','1') end
  stop_pid(root..'/monitor.pid',base..'/field.lua');stop_pid(root..'/led.pid',base..'/field.lua')
  if state.restart_leds then sys.call('/bin/sh /usr/sbin/hg633-leds-start >/tmp/hg633-dsl-field/led-restore.log 2>&1') end
 end
 io.stderr:write('DURDU: '..policy.sanitize(tostring(err),username,password)..'\n')
 io.stderr:write('USB kaydi varsa korunur. Kurtarma: sh start.sh stop; gerekirse reboot -f.\n');os.exit(1)
end
