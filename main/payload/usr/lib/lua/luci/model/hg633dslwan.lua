-- VDSL/PTM PPPoE lower-device lifecycle. Existing Ethernet WAN stays the default.
module('luci.model.hg633dslwan',package.seeall)
bridge_supported=true
local fs=require 'nixio.fs'
local nx=require 'nixio'
local sys=require 'luci.sys'
local json=require 'luci.model.hg633jsonlib'
local lan=require 'luci.model.hg633lan'
base='/usr/share/hg633-dsl-runtime'
root='/tmp/hg633-dsl-wan'
-- DSL runtime made by prepare.sh (historical name, not a test folder; never
-- delete it). See stock_dir/helper_dir in hg633dsl.lua.
local stock='/tmp/hg633-dsl-test/stock/bin/'
local function read(p) return fs.readfile(p) or '' end
local function trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
local function q(s) return lan.quote(s) end
local function boot() return trim(read('/proc/sys/kernel/random/boot_id')) end
local function idx(d) return trim(read('/sys/class/net/'..d..'/ifindex')) end
local function state()
 local text=fs.readfile(root..'/state.json');if not text then return nil end
 return json.decode(text)
end
local function save(s) lan.atomic(root..'/state.json',json.encode(s)) end
local function run(command,seconds,preparing)
 local text=sys.exec('sh '..q(base..'/exec.sh')..' '..(seconds or 5)..' /bin/sh -c '..q(command..'; printf "\\nDSL_COMMAND_EXIT=%s\\n" "$?"')..' 2>&1')
 assert(text:match('DSL_COMMAND_EXIT=0') and not text:find('FIELD_COMMAND_TIMEOUT',1,true) and not text:find('ERROR CODE',1,true) and (not text:find('Error!!',1,true) or preparing and text:find('DSL_RUNTIME_READY_NO_AUTOBOOT',1,true)) and not text:find('Usage:',1,true),'DSL command failed: '..text:sub(-700))
 return text
end
local function tri(args) return run(q(stock..'tricmd')..' '..args) end
local function cli(name,args) return run('/v/hc /v/cli/'..name..' -v '..args) end
local function own(s)
 return s and s.boot==boot() and s.root_index==idx('nas0') and s.parent_index==idx('dsl_wan') and s.lower_index==idx(s.lower) and s.lower_index~=''
end
function lower(c) return c.vlan~='' and 'dsl_wan.'..c.vlan or 'dsl_wan' end
local function rooted(s) return s and s.boot==boot() and s.root_index==idx('nas0') and s.parent_index==idx('dsl_wan') and s.parent_index~='' end
-- True when the running DSL device carries another VLAN than c asks for.
function vlan_differs(c)
 if c.uplink~='dsl' or c.enabled~='1' then return false end
 local s=state();return s and (s.lower~=lower(c) or s.stage=='switching') or false
end
function ensure(c)
 assert((c.protocol=='pppoe'or c.protocol=='bridge')and c.dsl_mode=='vdsl','DSL currently supports VDSL/PTM PPPoE')
 assert(fs.access(base..'/prepare.sh') and fs.access(base..'/payload/bounded'),'DSL runtime is not installed')
 local s=state()
 if s then assert(rooted(s) and (own(s) or vlan_differs(c)),'DSL device changed; restart the modem')
 else assert(not fs.access('/sys/class/net/nas0'),'A field-test DSL root exists; stop the test and reboot first') end
end
local function install_delete()
 local plain='[settings]\r\nfunctionname=hi_kernel_sdk_iflow_deletecmd;\r\nattributenum=1;\r\nattributeflag=1;\r\n[parameter]\r\nattribute=alias<fid> type<uint> range<0,511> default<0>;\r\n[help]\r\n'
 local bytes={}
 for i=1,#plain do
  local a,b,v,p=plain:byte(i),165,0,1
  for k=1,8 do if a%2~=b%2 then v=v+p end;a=math.floor(a/2);b=math.floor(b/2);p=p*2 end
  bytes[i]=string.char(v)
 end
 lan.atomic('/v/cli/hg633/local_cpu_delete',table.concat(bytes))
end
local function cpu(s)
 if s.fid then return end
 assert(not s.rule_pending,'Ambiguous previous DSL flow allocation; reboot required')
 local mac=trim(read('/sys/class/net/'..s.lower..'/address'))
 assert(mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'),'Invalid DSL MAC')
 install_delete();s.rule_pending=true;save(s)
 local answer=cli('hg633/local_cpu_set','mask 9 igr 1 dmac '..mac..' fwd 1 priority 7 srvc_name normal')
 local fid=tonumber(answer:match('alias%(fid%s*%)%s*=%s*(%x+)') or '',16)
 assert(fid and fid>=2 and fid<=383,'Invalid DSL CPU flow ID; reboot required')
 s.fid=fid;s.rule_pending=nil;save(s)
end
local function add_vlan(s,vid)
 local dev='dsl_wan.'..vid
 local mac=trim(read('/sys/class/net/dsl_wan/address'));assert(mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'),'Invalid DSL MAC')
 cli('api/intf/add','fatherifname dsl_wan ifname '..dev..' mapmode 4 matchmode 0 vid '..vid..' dmac '..mac..' pri 0 allocwanid 1')
 run('ifconfig '..dev..' down');run('ifconfig '..dev..' hw ether '..mac);run('ifconfig '..dev..' 0.0.0.0 up')
 assert(trim(read('/sys/class/net/'..dev..'/address'))==mac,'DSL VLAN MAC mismatch')
 tri('set-conn id '..s.connection_id..' vfg enable vid '..vid..' l2md ptm en enable')
 assert(tri('get-conn '..s.connection_id):find('vid: '..vid..'\n',1,true),'PTM VLAN readback mismatch')
end
-- Move the running DSL device to the VLAN of c; the line stays synchronized.
-- Only the VLAN child is replaced (as on the Ethernet WAN). The CPU flow rule
-- matches the port and the MAC, which every child shares, so it stays valid.
-- The caller has stopped the PPP client/bridge that used the old child.
function switch_vlan(c)
 local s=state();if not s or not vlan_differs(c) then return false end
 assert(rooted(s) and s.connection_id,'DSL device changed; restart the modem')
 assert(fs.mkdir(root..'/lock',700),'DSL lifecycle is busy')
 local ok,err=pcall(function()
  local want=lower(c);s.stage='switching';save(s)
  for _,dev in ipairs({s.lower,want}) do
   if dev~='dsl_wan' and fs.access('/sys/class/net/'..dev) then
    run('ifconfig '..dev..' down');cli('api/intf/delete','ifname '..dev)
    for i=1,50 do if not fs.access('/sys/class/net/'..dev) then break end;nx.nanosleep(0,100000000) end
    assert(not fs.access('/sys/class/net/'..dev),'Old DSL VLAN was not removed')
   end
  end
  if c.vlan~='' then add_vlan(s,c.vlan)
  else
   tri('set-conn id '..s.connection_id..' vfg disable l2md ptm en enable')
   assert(tri('get-conn '..s.connection_id):find('vlanflag: disable',1,true),'PTM VLAN readback mismatch')
  end
  s.lower=want;s.lower_index=idx(want);assert(s.lower_index~='','DSL VLAN device missing')
  s.stage='ready';save(s)
 end)
 fs.rmdir(root..'/lock');assert(ok,err);return true
end
-- alive: optional callback; when given, wait for ShowTime without a deadline
-- until it returns false (a newer WAN change took over).
function prepare(c,alive)
 ensure(c);fs.mkdir(root,700)
 assert(fs.mkdir(root..'/lock',700),'DSL lifecycle is busy')
 local ok,result=pcall(function()
  local s=state()
  if not s then
   assert(not fs.access('/tmp/hg633-dsl-field/monitor.pid'),'Stop the USB field test before using DSL WAN')
   run('/bin/sh '..q(base..'/prepare.sh')..' '..q(base),90,true)
   tri('set-mode 63 1');require('luci.model.hg633snr').startup();tri('dsl-line enable')
   local deadline=tonumber(read('/proc/uptime'):match('^[%d.]+'))+120
   while true do
    local report=tri('get-dsl-status')
    if report:find('state: ShowTime',1,true) then break end
    if alive then assert(alive(),'DSL wait cancelled by a newer WAN change')
    else assert(tonumber(read('/proc/uptime'):match('^[%d.]+'))<deadline,'DSL sync timeout; check the telephone line') end
    nx.nanosleep(2,0)
   end
   assert(tri('get-layer2-mode'):lower():find('ptm',1,true),'Negotiated DSL transport is not PTM')
   for i=0,7 do assert(tri('get-conn '..i):find('connen: disable',1,true),'Existing XTM connection; reboot required') end
   cli('api/intf/addroot','fatherifname eth0 ifname nas0 porttype 2 phyport 0')
   s={boot=boot(),root_index=idx('nas0'),lower=lower(c),stage='root'};save(s)
   run('ifconfig nas0 0.0.0.0 up')
   run(q(stock..'xtmcmd')..' conn --add 1.1 0',10)
   local ids={};for i=0,7 do if tri('get-conn '..i):find('connen: enable',1,true) then ids[#ids+1]=i end end
   assert(#ids==1,'Cannot identify the new PTM connection');s.connection_id=ids[1];save(s)
   run(q(stock..'xtmcmd')..' conn --createnetdev 1.1 dsl_wan',10)
   s.parent_index=idx('dsl_wan');assert(s.parent_index~='','DSL netdev missing');save(s)
   run('ifconfig dsl_wan 0.0.0.0 up')
   if c.vlan~='' then
    add_vlan(s,c.vlan)
   end
   s.lower_index=idx(s.lower);assert(s.lower_index~='');s.stage='ready';save(s)
  else
   assert(own(s),'DSL device ownership changed');tri('dsl-line enable')
   run('ifconfig nas0 up');run('ifconfig dsl_wan up');run('ifconfig '..s.lower..' up')
  end
  cpu(s);return s.lower
 end)
 fs.rmdir(root..'/lock');assert(ok,result);return result
end
-- Drop DSL sync; prepare() enables the line again and the PPP client waits
-- for ShowTime. A resync makes the DSLAM/BNG forget the previous user of
-- the line (the downstream router's PPPoE session and MAC in bridge mode),
-- which otherwise blocks the router's own PPPoE until those time out.
function line_reset()
 local s=state();if not s or not own(s) then return false end
 tri('dsl-line disable');nx.nanosleep(3,0)
 return true
end
function ready(c)
 local s=state();return s and s.stage=='ready' and s.lower==lower(c) and own(s) or false
end
function pause()
 local s=state();if not s then return end
 assert(s.boot==boot(),'DSL boot ownership changed')
 if s.fid then
  install_delete();cli('hg633/local_cpu_delete','fid '..s.fid);s.fid=nil;save(s)
 end
 tri('dsl-line disable')
 -- Keep the owned XTM devices until reboot. Same-VLAN PPP reconnect does
 -- not exercise the still-unqualified root teardown/recreation path.
end
local cached_at,cached_line=0,'Unavailable'
function line()
 if not fs.access('/sys/module/tri_ctl') then return 'Disabled' end
 local now=tonumber(read('/proc/uptime'):match('^[%d.]+')) or 0
 if now-cached_at>2 then
  local ok,text=pcall(tri,'get-dsl-status');cached_line=ok and (text:match('state:%s*([^\r\n]+)') or 'Unavailable') or 'Unavailable';cached_at=now
 end
 return cached_line
end
