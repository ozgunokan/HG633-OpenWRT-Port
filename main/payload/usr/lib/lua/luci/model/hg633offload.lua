module('luci.model.hg633offload',package.seeall)
local fs=require 'nixio.fs'
local nx=require 'nixio'
local sys=require 'luci.sys'
local lan=require 'luci.model.hg633lan'
local app=require 'luci.model.hg633upgrade'
runtime='/tmp/hg633-offload'
module_path='/lib/modules/hg633_offload_lifecycle.ko'
cli_source='/usr/share/hg633-offload'
configdir='/etc/hg633/offload-config'
local parameter='/sys/module/hg633_offload_lifecycle/parameters/enable'
local function read(p) return fs.readfile(p) or '' end
local function mkdir() if not fs.access(runtime) then assert(fs.mkdir(runtime,700)) end end
local function acquire(wait)
 mkdir()
 for i=1,(wait and 120 or 1) do
  if fs.mkdir(runtime..'/lock',700) then app.atomic(runtime..'/lock/pid',tostring(nx.getpid()));return true end
  local pid=read(runtime..'/lock/pid'):match('^(%d+)$')
  if pid and not fs.access('/proc/'..pid) then fs.unlink(runtime..'/lock/pid');fs.rmdir(runtime..'/lock') end
  if wait then nx.nanosleep(0,100000000) end
 end
 return false
end
-- User-facing reasons: drop Lua 'file.lua:NN: ' error prefixes (nested too).
local function plain(s) return (tostring(s or ''):gsub('[^%s;:]*%.lua:%d+: ','')) end
local function unlock() fs.unlink(runtime..'/lock/pid');fs.rmdir(runtime..'/lock') end
local function atomic(p,s) app.atomic(p,s) end
local function loaded(name) return ('\n'..read('/proc/modules')):find('\n'..name..' ',1,true)~=nil end
local function command(c) assert(sys.call(c..' >>'..runtime..'/commands.log 2>&1')==0,'Acceleration command failed') end
local function cli(path,args)
 local dump=path:match('/dump_')~=nil;local marker
 local function stamp(text)
  local node=runtime..'/kmsg'
  if not fs.access(node) then command('mknod '..node..' c 1 11');assert(fs.chmod(node,600)) end
  assert(fs.lstat(node).type=='chr','Invalid audit device')
  local f=assert(nx.open(node,'w'));assert(f:writeall('<6>'..text..'\n'));f:close()
 end
 if dump then marker='HG633_OFFLOAD_'..sys.uniqueid(16);stamp(marker..'_BEGIN') end
 local out=sys.exec('/v/hc '..path..(args~='' and ' -v '..args or '')..' 2>&1; printf "\\nHG633_HC_EXIT=%s\\n" "$?"')
 local exit=out:match('HG633_HC_EXIT=(%d+)');out=out:gsub('\nHG633_HC_EXIT=%d+\n','')
 if dump then
  stamp(marker..'_END');local log=sys.exec('dmesg')
  local section=log:match(marker..'_BEGIN(.-)'..marker..'_END');assert(section,'CFE audit markers missing')
  out=out..section
 end
 assert(exit=='0' and not out:find('ERROR CODE',1,true) and not out:find('not found',1,true),'CFE command rejected: '..path..' '..out:sub(1,256))
 return out
end
local function cap() local out=cli('/v/cli/debug/app/res/getcap','srvname napt');return tonumber(out:match('alias%(cap%s*%)%s*=%s*(%x+)') or '',16) end
local function install_cli()
 for _,name in ipairs({'getcap','setcap','dump_link_srv','dump_intf','set_napt_limit','offload_up_port_set','get_up_port','setppp','setip','setfwd'}) do
  local api=name=='setppp' or name=='setip' or name=='setfwd'
  local dst=api and '/v/cli/api/intf/'..name or name=='offload_up_port_set' and '/v/cli/hg633/'..name or name=='get_up_port' and '/v/cli/debug/sdk/sd56xx/level_0/port/'..name or '/v/cli/debug/app/res/'..name
  if not fs.access(dst) then app.mkdir(dst:match('^(.*)/'));atomic(dst,assert(fs.readfile(cli_source..'/'..name))) end
 end
end
function policy()
 local u=require('luci.model.uci').cursor(configdir)
 return u:get('offload','main','mode') or 'auto'
end
local function empty_links()
 local s=cli('/v/cli/debug/app/res/dump_link_srv','name napt')
 assert(s:find('srv(napt)',1,true) and s:find('indx',1,true),'NAPT table readback missing')
 return not s:match('\n%s*%d+%s+[12]%s+0x')
end
local function native_off()
 if fs.access(parameter) then assert(fs.writefile(parameter,'0\n'));local status=read('/proc/hg633_offload_lifecycle');assert(status:match('active=0\n') and status:match('failures=0\n'),'Native CPU fence did not close cleanly') end
 if loaded('hi_kcfe_lrn_napt') then
  cli('/v/cli/debug/app/res/setcap','srvname napt cap 0');assert(cap()==0,'NAPT capability did not close')
  local drained=false
  for i=1,50 do if empty_links() then drained=true;break end;nx.nanosleep(0,100000000) end
  assert(drained,'Vendor accelerated links did not drain')
  command('rmmod hi_kcfe_lrn_napt')
 end
 assert(not loaded('hi_kcfe_lrn_napt'),'Learner is still loaded')
end
local function stop_unlocked(reason)
 native_off()
 local s=read(runtime..'/context')
 if s~='' then
  local c=require('luci.model.hg633upgradejson').decode(s)
  assert((c.lower=='eth0.2.35' or c.lower=='dsl_wan.35') and c.up_port==4097,'Unexpected saved acceleration context')
  cli('/v/cli/api/intf/setppp','ifname '..c.lower..' pppname pppoe-wan enable 0 sessionid 65535')
  cli('/v/cli/api/intf/setfwd','ifname '..c.lower..' fwd 0')
  cli('/v/cli/api/intf/setip','ifname '..c.lower..' ip 0.0.0.0')
  if c.lower=='eth0.2.35' then cli('/v/cli/hg633/offload_up_port_set','port '..c.up_port) end
  if c.lan_mode then
   assert(c.lan_mode==1 or c.lan_mode==2,'Invalid saved LAN context')
   for _,dev in ipairs(c.lan_devs or {'eth0.5'}) do
    assert(dev=='eth0.2' or dev=='eth0.3' or dev=='eth0.4' or dev=='eth0.5','Invalid saved LAN device')
    cli('/v/cli/api/intf/setfwd','ifname '..dev..' fwd 0')
    cli('/v/cli/api/intf/setip','ifname '..dev..' ip 0.0.0.0')
   end
  end
  fs.unlink(runtime..'/context')
 end
 if loaded('hg633_offload_lifecycle') then command('rmmod hg633_offload_lifecycle') end
 fs.unlink(runtime..'/signature');atomic(runtime..'/state','DISABLED');atomic(runtime..'/reason',plain(reason or 'Disabled'))
end
function fence(reason)
 assert(acquire(true),'Acceleration state is changing; retry')
 local ok,why=pcall(function() atomic(runtime..'/not-before',tostring(app.now()+10));stop_unlocked(reason) end)
 unlock();assert(ok,why)
end
local function candidate(ignore_features)
 assert(policy()=='auto' or policy()=='hardware','Acceleration is disabled by the user')
 assert(read('/tmp/hg633-wifi/state'):match('^READY'),'Waiting for bridge initialization')
 -- Reviewed pairs: baseline #49 kernel/module, or the installed IPv6 kernel
 -- (/usr/share/hg633-routing/ipv6-kernel-version) with its rebuilt module.
 local kernel=read('/proc/version'):gsub('%s+$','');local ipv6=read('/usr/share/hg633-routing/ipv6-kernel-version'):gsub('%s+$','')
 local module=sys.exec('/usr/sbin/hg633-sha256 '..module_path):match('^(%x+)')
 assert(kernel=="Linux version 2.6.30 (dragon@dragon-virtual-machine) (gcc version 11.4.0 (Ubuntu 11.4.0-1ubuntu1~22.04.3) ) #49 SMP PREEMPT Sat Oct 24 21:19:01 +03 2026" or ipv6~='' and kernel==ipv6,'Matching offload kernel required')
 -- 2ff73a…: Ethernet/LAN4 build; b8c7b7a8…: Ethernet+DSL, LAN2+LAN4, 32 flows;
 -- 45ea707b…: adds LAN3 (eth0.4, CFE port 10); 3bb2bd26…: also LAN1 (eth0.2,
 -- port 8) when DSL is the uplink; 952b3681…: also UDP (vendor link refresh).
 assert(kernel==ipv6 and (module=='2ff73a486f0332ddfa96f10b8609a8beb9389b2a7c62ebad282cd3fc7cd9c1b7' or module=='b8c7b7a8ad23da39261b2718805aaa5f6727f038a5be90c3c98befe8598b2476' or module=='45ea707b848766d91c1f45739c334f9b969c9c8f8e193c2e93fd2243bf4a74ff' or (module=='3bb2bd2660cd92efd468291caa6c91bb617cd10143f28fb4f47aae1b1dfec326' or module=='952b36811c8e6fd1470686b3e9794b5ad470dd5e75c33f85d3fd3113d936f203')) or kernel~=ipv6 and module=='5b8abcd37f44e122a5167b5fe6f1f886940ab4cbb5f32b50f783d07b80b511fc','Matching native offload module required')
 assert(not fs.access('/tmp/hg633-network-change.lock') and not fs.access('/tmp/hg633-firewall-kernel.lock'),'Network transaction is active')
 assert((tonumber(read(runtime..'/not-before')) or 0)<=app.now(),'Network state is settling')
 if not ignore_features then
  assert(require('luci.model.hg633sqm').read().enabled=='0','SQM uses the CPU queueing path')
  assert(require('luci.model.hg633zapret').read().enabled=='0','Zapret needs the netfilter packet path')
 end
 local w=require('luci.model.hg633wan').read();local c=lan.read()
 assert(w.enabled=='1' and w.protocol=='pppoe' and w.vlan=='35','Hardware path needs PPPoE on VLAN 35 (Ethernet or DSL)')
 local dsl=w.uplink=='dsl'
 -- DSL needs the rebuilt module (WAN port/rule parameters).
 if dsl then assert(module=='b8c7b7a8ad23da39261b2718805aaa5f6727f038a5be90c3c98befe8598b2476' or module=='45ea707b848766d91c1f45739c334f9b969c9c8f8e193c2e93fd2243bf4a74ff' or (module=='3bb2bd2660cd92efd468291caa6c91bb617cd10143f28fb4f47aae1b1dfec326' or module=='952b36811c8e6fd1470686b3e9794b5ad470dd5e75c33f85d3fd3113d936f203'),'DSL hardware path needs the updated acceleration module') end
 local want=dsl and 'dsl_wan.35' or 'eth0.2.35'
 assert(read('/tmp/hg633-routing/wan.state'):match('^CONNECTED'),'WAN is not connected')
 local lower=read('/tmp/hg633-wan-lowerdev'):gsub('%s+$','');assert(lower==want,'WAN lower device changed')
 local ip=sys.exec('ifconfig pppoe-wan'):match('inet addr:([%d%.]+)');assert(lan.ipnum(ip),'WAN address missing')
 local sid=read('/proc/net/pppoe'):match('(%x+)%s+[%x:]+%s+'..want:gsub('%.','%%.'))
 assert(sid and tonumber(sid,16)>0 and tonumber(sid,16)<65535,'PPP session missing')
 local n=tonumber(sid,16);local session=(n%256)*256+math.floor(n/256)
 assert(lan.validate(c));local net=lan.subnet(c);local mask=lan.ipnum(c.netmask);assert(net and mask)
 local function index(dev) return assert(tonumber(read('/sys/class/net/'..dev..'/ifindex')),'Interface absent: '..dev) end
 local value={lower=lower,ip=ip,wan_ip=lan.ipnum(ip),session=session,net=net,mask=mask,lan1=index('eth0.3'),lan2=index('eth0.5'),port1=9,port2=11,cpu_lan_mask=2560,wan=index('pppoe-wan'),up_port=4097,dsl=dsl}
 -- LAN2 (eth0.3, CFE port 9) + LAN4 (eth0.5, port 11). Wi-Fi is not in the
 -- CFE switch path and stays on the CPU.
 value.lan1=index('eth0.3');value.port1=9;value.lan2=index('eth0.5');value.port2=11;value.lan_devs={'eth0.3','eth0.5'}
 -- LAN3 (eth0.4, port 10) joins only once hg633-lan3-start committed it to
 -- br-lan; its bridged-LAN CPU rule fid is recorded there. The recovery
 -- address rule on port 10 is not touched.
 if (module=='45ea707b848766d91c1f45739c334f9b969c9c8f8e193c2e93fd2243bf4a74ff' or (module=='3bb2bd2660cd92efd468291caa6c91bb617cd10143f28fb4f47aae1b1dfec326' or module=='952b36811c8e6fd1470686b3e9794b5ad470dd5e75c33f85d3fd3113d936f203')) and fs.access('/sys/class/net/br-lan/brif/eth0.4') and fs.access('/tmp/hg633-lan3/committed') then
  local fid=tonumber(read('/tmp/hg633-lan3/fid'):match('^(%d+)%s*$') or '')
  if fid and fid>=2 and fid<=383 then value.lan3=index('eth0.4');value.lan3_fid=fid;value.lan_devs[#value.lan_devs+1]='eth0.4' end
 end
 -- LAN1 (eth0.2, port 8) is a LAN port only while DSL is the uplink and
 -- hg633wan has bridged it (owned CPU rule fid under /tmp/hg633-lan1).
 if dsl and (module=='3bb2bd2660cd92efd468291caa6c91bb617cd10143f28fb4f47aae1b1dfec326' or module=='952b36811c8e6fd1470686b3e9794b5ad470dd5e75c33f85d3fd3113d936f203') and fs.access('/sys/class/net/br-lan/brif/eth0.2') and fs.access('/tmp/hg633-lan1/joined') then
  local fid=tonumber(read('/tmp/hg633-lan1/fid'):match('^(%d+)%s*$') or '')
  if fid and fid>=2 and fid<=383 and fid~=value.lan3_fid then value.lan4=index('eth0.2');value.lan4_fid=fid;value.lan_devs[#value.lan_devs+1]='eth0.2' end
 end
 value.udp=module=='952b36811c8e6fd1470686b3e9794b5ad470dd5e75c33f85d3fd3113d936f203' or nil
 value.lan_mode=1;value.lan_ip=c.ip
 return value
end
function refresh()
 if not acquire(false) then return end
 local ok,why=pcall(function()
  local good,c=pcall(candidate)
  if not good then stop_unlocked(tostring(c));return end
  local signature=require('luci.model.hg633upgradejson').encode(c)
  if read(runtime..'/signature')~=signature or not fs.access(parameter) or not read('/proc/hg633_offload_lifecycle'):match('active=1\n') then
   stop_unlocked('Preparing new WAN generation');install_cli()
   local ctx=cli('/v/cli/debug/app/res/dump_intf','ifname '..c.lower)
   assert(ctx:match('fwd mode%s+0') and ctx:match('IPv4 addr%s+0%.0%.0%.0') and ctx:match('ppp_en%s+0') and ctx:match('session%s+65535'),'CFE WAN context already owned')
   local up=cli('/v/cli/debug/sdk/sd56xx/level_0/port/get_up_port','')
   assert(tonumber(up:match('alias%(port%s*%)%s*=%s*(%x+)') or '',16)==c.up_port,'Unexpected WAN uplink bitmap')
   atomic(runtime..'/context',require('luci.model.hg633upgradejson').encode(c))
   if c.lan_mode then
    for _,dev in ipairs(c.lan_devs) do
     local before=cli('/v/cli/debug/app/res/dump_intf','ifname '..dev)
     assert(before:match('fwd mode%s+0') and before:match('IPv4 addr%s+0%.0%.0%.0'),'LAN context already owned: '..dev)
     cli('/v/cli/api/intf/setip','ifname '..dev..' ip '..c.lan_ip)
     cli('/v/cli/api/intf/setfwd','ifname '..dev..' fwd '..c.lan_mode)
    end
   end
   command('insmod '..module_path..' lan_net='..c.net..' lan_mask='..c.mask..' lan_if1='..c.lan1..' lan_if2='..c.lan2..' lan_port1='..c.port1..' lan_port2='..c.port2..' cpu_lan_mask='..c.cpu_lan_mask..' wan_ip='..c.wan_ip..' vlan=35'..(c.lan3 and ' lan_if3='..c.lan3..' lan_port3=10 lan3_cpu_fid='..c.lan3_fid or '') ..(c.udp and ' udp_enable=1' or '')..(c.lan4 and ' lan_if4='..c.lan4..' lan_port4=8 lan4_cpu_fid='..c.lan4_fid or '')..(c.dsl and ' wan_port_mask=1 tag_mode=1 wan_rule=671090753' or ''))
   command('insmod /vendor/modules/hi_kcfe_lrn_napt.ko')
   cli('/v/cli/debug/app/res/setcap','srvname napt cap 0');assert(cap()==0)
   -- SDK creates the SNAT L3 object only when this is already an uplink.
   -- Setting the bitmap after setip/setfwd leaves only a downlink HW handle.
   -- xDSL port 0 is already an uplink (bitmap 0x1001); Ethernet adds port 8.
   if not c.dsl then cli('/v/cli/hg633/offload_up_port_set','port 4353') end
   cli('/v/cli/api/intf/setppp','ifname '..c.lower..' pppname pppoe-wan enable 1 sessionid '..c.session)
   cli('/v/cli/api/intf/setip','ifname '..c.lower..' ip '..c.ip)
   cli('/v/cli/api/intf/setfwd','ifname '..c.lower..' fwd 1')
   cli('/v/cli/debug/app/res/set_napt_limit','mode 2 packets 6')
   cli('/v/cli/debug/app/res/setcap','srvname napt cap 1');assert(cap()==1)
   assert(fs.writefile(parameter,'1\n'),'Native classifier activation failed')
   atomic(runtime..'/generation',tostring((tonumber(read(runtime..'/generation')) or 0)+1))
   atomic(runtime..'/signature',signature)
  else assert(fs.writefile(parameter,'1\n'),'Native heartbeat failed') end
  assert(read('/proc/hg633_offload_lifecycle'):match('active=1\n'),'Native acceleration inactive')
  atomic(runtime..'/state','ACTIVE');atomic(runtime..'/reason',((c.lan4 and 'LAN1+' or '')..(c.lan3 and 'LAN2+LAN3+LAN4' or 'LAN2+LAN4'))..' IPv4 SNAT '..(c.udp and 'TCP/UDP' or 'TCP')..' hardware path ('..(c.dsl and 'DSL' or 'Ethernet')..' WAN); Wi-Fi'..(c.lan3 and '' or ', LAN3')..' and other traffic use CPU')
 end)
 if not ok then
  local closed,err=pcall(stop_unlocked,'Activation failed')
  atomic(runtime..'/state',closed and 'DISABLED' or 'RECOVERY_FAILED');atomic(runtime..'/reason',plain(tostring(why)..(closed and '' or '; '..tostring(err))))
 end
 unlock()
end
function snapshot()
 return {generation=tonumber(read(runtime..'/generation')) or 0,mode=policy(),state=read(runtime..'/state')~='' and read(runtime..'/state') or 'DISABLED',reason=plain(read(runtime..'/reason')),native=read('/proc/hg633_offload_lifecycle'),rps=read('/proc/sys/net/core/hg633_wan_rx_cpu0'),learner_loaded=loaded('hi_kcfe_lrn_napt'),hardware_blocked=hardware_error() or ''}
end
function cfe_snapshot(name)
 assert(name=='eth0.2.35' or name=='eth0.3' or name=='eth0.4' or name=='eth0.5','Unsupported CFE diagnostic interface')
 mkdir();install_cli();return cli('/v/cli/debug/app/res/dump_intf','ifname '..name)
end


function defaults() return {mode='auto'} end
function readsettings() return {mode=policy()} end
function validate(c)
 if type(c)~='table' or (c.mode~='auto' and c.mode~='hardware' and c.mode~='off') then return nil,'Choose automatic, hardware or disabled; software flow offloading is unavailable' end
 for k in pairs(c) do if k~='mode' then return nil,'Unknown acceleration setting' end end
 return true
end
function encode(c) assert(validate(c));return "config offload 'main'\n\toption mode '"..c.mode.."'\n" end
-- Reasons the explicit hardware mode cannot be selected now. The native
-- path supports PPPoE on VLAN 35 over Ethernet (eth0.2.35) or DSL (dsl_wan.35).
function hardware_blockers()
 local out={}
 if require('luci.model.hg633sqm').read().enabled~='0' then out[#out+1]='SQM is enabled' end
 if require('luci.model.hg633zapret').read().enabled~='0' then out[#out+1]='Zapret is enabled' end
 local w=require('luci.model.hg633wan').read()
 if not (w.enabled=='1' and w.protocol=='pppoe' and w.vlan=='35') then out[#out+1]='WAN is not PPPoE with VLAN 35 (Ethernet or DSL)' end
 return out
end
function hardware_error()
 local b=hardware_blockers();if #b==0 then return nil end
 return 'Hardware mode is unavailable: '..table.concat(b,'; ')..'. Use Automatic; it enables hardware forwarding by itself when compatible.'
end
function configure(c)
 assert(validate(c));if c.mode=='hardware' then
  local e=hardware_error();assert(not e,e)
 end;fence('Acceleration policy changed');app.mkdir(configdir);app.atomic(configdir..'/offload',encode(c));refresh();return snapshot()
end
function before_change(reason)
 fence(reason)
end
function incompatible(reason)
 if loaded('hg633_offload_lifecycle') or loaded('hi_kcfe_lrn_napt') or read(runtime..'/context')~='' then fence(reason) end
end
