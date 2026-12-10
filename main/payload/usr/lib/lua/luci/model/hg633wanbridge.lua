-- Owned VDSL/PTM <-> LAN4 bridge. Other LAN ports and Wi-Fi stay on br-lan.
local M={}
local fs=require'nixio.fs'
local sys=require'luci.sys'
local lan=require'luci.model.hg633lan'
local json=require'luci.model.hg633jsonlib'
local root='/tmp/hg633-dsl-bridge'
local function read(p)return fs.readfile(p)or''end
local function trim(s)return(s:gsub('%s+$',''))end
local function index(d)return trim(read('/sys/class/net/'..d..'/ifindex'))end
local function boot()return trim(read('/proc/sys/kernel/random/boot_id'))end
local function save(s)lan.atomic(root..'/state.json',json.encode(s))end
local function state()local s=fs.readfile(root..'/state.json');return s and json.decode(s)end
local function run(s)assert(sys.call(s..' >>'..root..'/engine.log 2>&1')==0,'DSL bridge command failed')end
local function cli(path,args)
 local out=sys.exec('/v/hc /v/cli/'..path..' -v '..args..' 2>&1')
 assert(not out:find('ERROR CODE',1,true)and not out:find('invalid filepath',1,true),'DSL bridge CFE command failed')
 return out
end
-- Releases shipped only local_cpu_set; the matching delete descriptor is written
-- on demand (hi_cli format: CRLF text, every byte XOR 0xA5).
local delete_cli='/v/cli/hg633/local_cpu_delete'
local function xa5(t)local o={}for i=1,#t do local b,k,r,v=t:byte(i),165,0,1;for _=1,8 do local x,y=b%2,k%2;if x~=y then r=r+v end;b=(b-x)/2;k=(k-y)/2;v=v*2 end;o[i]=string.char(r)end;return table.concat(o)end
function M.ensure_cli()
 if fs.access(delete_cli)then return true end
 lan.atomic(delete_cli,xa5(table.concat({'[settings]','functionname=hi_kernel_sdk_iflow_deletecmd;','attributenum=1;','attributeflag=1;','[parameter]','attribute=alias<fid> type<uint> range<0,0xffffffff> default<0>;','[help]',''},'\r\n')))
 return true
end
function M.validate(c)
 if c.bridge_port~='lan4'then return nil,'DSL bridge output currently supports LAN4 only.'end
 if c.bridge_tagged~='0'and c.bridge_tagged~='1'then return nil,'Choose tagged or untagged bridge output.'end
 if c.bridge_tagged=='0'then c.bridge_vid=''
 elseif type(c.bridge_vid)~='string'or not c.bridge_vid:match('^%d+$')or tostring(tonumber(c.bridge_vid))~=c.bridge_vid or tonumber(c.bridge_vid)<1 or tonumber(c.bridge_vid)>4094 then return nil,'Bridge output VLAN ID must be 1 to 4094.'end
 if c.bridge_mgmt==nil then c.bridge_mgmt='0'end;if c.bridge_mgmt_vid==nil then c.bridge_mgmt_vid='4000'end
 if c.bridge_mgmt~='0'and c.bridge_mgmt~='1'then return nil,'Choose whether LAN4 management VLAN is enabled.'end
 if type(c.bridge_mgmt_vid)~='string'or not c.bridge_mgmt_vid:match('^%d+$')or tostring(tonumber(c.bridge_mgmt_vid))~=c.bridge_mgmt_vid or tonumber(c.bridge_mgmt_vid)<2 or tonumber(c.bridge_mgmt_vid)>4094 then return nil,'Management VLAN ID must be 2 to 4094.'end
 if c.bridge_mgmt=='1'and c.bridge_tagged=='1'and c.bridge_vid==c.bridge_mgmt_vid then return nil,'Management VLAN ID must differ from the bridge output VLAN.'end
 if c.protocol=='bridge'and(c.uplink~='dsl'or c.dsl_mode~='vdsl')then return nil,'Bridge mode requires VDSL/PTM.'end
 return true
end
function M.preflight(c)
 assert(M.validate(c));assert(index('eth0.5')~=''and index('br-lan')~='','LAN4 or management LAN is unavailable')
 local s=state()
 if s then assert(s.boot==boot()and s.port_index==index('eth0.5'),'Bridge ownership changed')
 else assert(not fs.access('/sys/class/net/br-dsl')and fs.access('/sys/class/net/br-lan/brif/eth0.5'),'LAN4 is owned by another configuration')end
 local child=c.bridge_tagged=='1'and'eth0.5.'..c.bridge_vid or'eth0.5'
 if child~='eth0.5'and fs.access('/sys/class/net/'..child)then assert(s and s.child==child and s.child_index==index(child),'Output VLAN is owned by another configuration')end
 local mgmt=c.bridge_mgmt=='1'and'eth0.5.'..c.bridge_mgmt_vid
 if mgmt and fs.access('/sys/class/net/'..mgmt)then assert(s and s.mgmt==mgmt and s.mgmt_index==index(mgmt),'Management VLAN is owned by another configuration')end
end
local function flow(s,key,ingress)
 assert(not s.pending,'Ambiguous CFE allocation; restore through recovery before retrying')
 s.pending=key;save(s)
 local out=cli('hg633/local_cpu_set','mask 1 igr '..ingress..' dmac 00:00:00:00:00:00 fwd 1 priority 7 srvc_name normal')
 local fid=tonumber(out:match('alias%(fid%s*%)%s*=%s*(%x+)')or'',16)
 assert(fid and fid>=2 and fid<=383,'Bridge CFE ownership is ambiguous')
 s[key]=fid;s.pending=nil;save(s)
end
function M.start(c,lower)
 M.preflight(c);assert(not state(),'Previous bridge was not detached')
 assert(lower=='dsl_wan'or lower:match('^dsl_wan%.%d+$'),'Invalid DSL lower device')
 assert(index(lower)~=''and not fs.access('/sys/class/net/'..lower..'/brport'),'DSL lower device is already bridged')
 assert(fs.mkdir(root,700)or fs.access(root));assert(fs.chmod(root,700))
 local s={boot=boot(),port_index=index('eth0.5'),lower=lower,lower_index=index(lower),child=c.bridge_tagged=='1'and'eth0.5.'..c.bridge_vid or'eth0.5'};save(s)
 run('brctl addbr br-dsl');s.bridge_index=index('br-dsl');save(s)
 run('brctl setfd br-dsl 0')
 -- No management address/DHCP on the DSL bridge; retain the existing br-lan.
 run('ifconfig br-dsl 0.0.0.0 up')
 run('iptables -N HG633_BRIDGE_IN');s.input_chain=true;save(s)
 run('iptables -A HG633_BRIDGE_IN -j DROP');run('iptables -I INPUT 1 -i br-dsl -j HG633_BRIDGE_IN');s.input_hook=true;save(s)
 -- Both directions are required. Special PPP/ICMP traps alone hide missing
 -- ordinary UDP/TCP delivery from LAN4 (CFE port11, ingress bitmap2048).
 M.ensure_cli()
 flow(s,'dsl_fid',1);flow(s,'lan_fid',2048)
 run('brctl delif br-lan eth0.5')
 if s.child~='eth0.5'then
  local mac=trim(read('/sys/class/net/eth0.5/address'));assert(mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'))
  s.child_pending=true;save(s)
  cli('api/intf/add','fatherifname eth0.5 ifname '..s.child..' mapmode 4 matchmode 0 vid '..c.bridge_vid..' dmac '..mac..' pri 0 allocwanid 1')
  assert(index(s.child)~=''and not fs.access('/proc/net/vlan/'..s.child),'Native CFE VLAN was not created')
  s.child_index=index(s.child);s.child_pending=nil;save(s)
  run('ifconfig '..s.child..' down');run('ifconfig '..s.child..' hw ether '..mac);run('ifconfig '..s.child..' 0.0.0.0 up')
 end
 -- Optional tagged management VLAN on LAN4: joins the normal LAN, so the
 -- downstream router reaches the HG633 web/SSH at its LAN address. Ordinary
 -- TCP/UDP from LAN4 needs the lan_fid CPU rule above (ICMP alone is trapped).
 if c.bridge_mgmt=='1'then
  local mac=trim(read('/sys/class/net/eth0.5/address'));assert(mac:match('^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'))
  s.mgmt='eth0.5.'..c.bridge_mgmt_vid;s.mgmt_pending=true;save(s)
  cli('api/intf/add','fatherifname eth0.5 ifname '..s.mgmt..' mapmode 4 matchmode 0 vid '..c.bridge_mgmt_vid..' dmac '..mac..' pri 0 allocwanid 1')
  assert(index(s.mgmt)~=''and not fs.access('/proc/net/vlan/'..s.mgmt),'Management VLAN was not created')
  s.mgmt_index=index(s.mgmt);s.mgmt_pending=nil;save(s)
  run('ifconfig '..s.mgmt..' down');run('ifconfig '..s.mgmt..' hw ether '..mac);run('ifconfig '..s.mgmt..' 0.0.0.0 up')
  -- br-lan keeps its 15 s forward delay; the management port is not part of
  -- bridge readiness and starts forwarding on its own.
  run('brctl addif br-lan '..s.mgmt)
 end
 run('brctl addif br-dsl '..s.child);run('brctl addif br-dsl '..lower)
 -- Do not report success while the kernel still holds either port in learning.
 local n=require'nixio'
 for attempt=1,40 do
  if trim(read('/sys/class/net/'..s.child..'/brport/state'))=='3'and trim(read('/sys/class/net/'..lower..'/brport/state'))=='3'then s.ready=true;save(s);return true end
  n.nanosleep(0,250000000)
 end
 error('DSL bridge ports did not enter forwarding')
end
function M.stop()
 local s=state();if not s then assert(not fs.access('/sys/class/net/br-dsl'),'Foreign DSL bridge exists');return true end
 assert(s.boot==boot()and s.port_index==index('eth0.5'),'Bridge port identity changed')
 assert(not s.pending and not s.child_pending and not s.mgmt_pending,'Bridge allocation ownership is ambiguous')
 if s.mgmt then
  if fs.access('/sys/class/net/br-lan/brif/'..s.mgmt)then assert(s.mgmt_index==index(s.mgmt),'Management VLAN identity changed');run('brctl delif br-lan '..s.mgmt)end
  if s.mgmt_index then assert(s.mgmt_index==index(s.mgmt),'Management VLAN ownership changed');run('ifconfig '..s.mgmt..' down');cli('api/intf/delete','ifname '..s.mgmt);assert(index(s.mgmt)=='','Management VLAN was not deleted')end
  s.mgmt=nil;s.mgmt_index=nil;save(s)
 end
 if s.bridge_index then assert(s.bridge_index==index('br-dsl'),'Bridge identity changed')end
 if fs.access('/sys/class/net/br-dsl/brif/'..s.lower)then assert(s.lower_index==index(s.lower));run('brctl delif br-dsl '..s.lower)end
 if fs.access('/sys/class/net/br-dsl/brif/'..s.child)then
  if s.child_index then assert(s.child_index==index(s.child),'Output VLAN identity changed')end
  run('brctl delif br-dsl '..s.child)
 end
 if s.child_index then
  assert(s.child_index==index(s.child),'Output VLAN ownership changed');run('ifconfig '..s.child..' down');cli('api/intf/delete','ifname '..s.child);assert(index(s.child)=='','Output VLAN was not deleted');s.child_index=nil;save(s)
 end
 if not fs.access('/sys/class/net/br-lan/brif/eth0.5')then assert(not fs.access('/sys/class/net/eth0.5/brport'),'LAN4 was moved elsewhere');run('brctl addif br-lan eth0.5')end
 if s.lan_fid or s.dsl_fid then M.ensure_cli()end
 for _,key in ipairs({'lan_fid','dsl_fid'})do if s[key]then assert(type(s[key])=='number'and s[key]>=2 and s[key]<=383);cli('hg633/local_cpu_delete','fid '..s[key]);s[key]=nil;save(s)end end
 if s.input_hook then run('iptables -D INPUT -i br-dsl -j HG633_BRIDGE_IN');s.input_hook=nil;save(s)end
 if s.input_chain then run('iptables -F HG633_BRIDGE_IN');run('iptables -X HG633_BRIDGE_IN');s.input_chain=nil;save(s)end
 if s.bridge_index then run('ifconfig br-dsl down');run('brctl delbr br-dsl')end
 assert(fs.unlink(root..'/state.json'));return true
end
return M
