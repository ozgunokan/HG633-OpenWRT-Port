module('luci.model.hg633settings',package.seeall)
local fs=require 'nixio.fs'
local sys=require 'luci.sys'
local nx=require 'nixio'
local app=require 'luci.model.hg633upgrade'
local json=require 'luci.model.hg633jsonlib'
root='' -- isolated test filesystem only
local names={'wifi','wan','lan','firewall','sqm','zapret','doh','time','admin','offload','theme'}
local paths={wifi='wifi-config/wifi',wan='wan-config/network',lan='lan-config/network',firewall='firewall-config/firewall',sqm='sqm-config/sqm',zapret='zapret-config/zapret',doh='doh-config/doh',time='time-config/time',admin='admin-config/ssh',offload='offload-config/offload',theme='theme-config/theme'}
local lists={hosts='hosts-user.txt',exclude='hosts-exclude.txt',google='hosts-google.txt'}
local function mod(k) return require('luci.model.hg633'..k) end
local function clone(v) return json.decode(json.encode(v)) end
function base() return root..'/etc/hg633/settings-recovery' end
function pending() return base()..'/pending' end
local function read(p) return fs.readfile(p) end
local function mkdir(p) if not fs.access(p) then app.mkdir(p) end end
local function atom(p,s,mode) mkdir(p:match('^(.*)/'));assert(not fs.readlink(p..'.new'),'Temporary path is a symlink');app.atomic(p,s,mode) end
local function remove(p)
 assert(p==pending() or p==base()..'/previous','Invalid recovery path')
 assert(sys.call('rm -rf '..app.q(p))==0)
end
function state(s)
 if s then atom(pending()..'/state',s) end
 return read(pending()..'/state') or 'IDLE'
end
function snapshot()
 local s={format=1,board='HG633-UBI-ROOT-V1',settings={},system=mod('time').systemread(),autohosts=read('/etc/hg633/zapret-config/hosts-auto.txt') or ''}
 local ok,a=pcall(function() return require('luci.model.hg633addons').backup() end);if ok and a then s.addons=a end
 for _,k in ipairs(names) do s.settings[k]=assert(k=='offload' and mod(k).readsettings() or mod(k).read()) end
 return s
end
local function shape(v,depth)
 assert(depth<10,'Settings are nested too deeply')
 if type(v)=='string' then assert(#v<=32768 and not v:find('%z'),'Invalid text')
 elseif type(v)=='table' then local n=0;for k,x in pairs(v) do n=n+1;assert(n<=256 and (type(k)=='string' or type(k)=='number'),'Invalid settings object');shape(x,depth+1) end
 else assert(type(v)=='number' or type(v)=='boolean','Invalid settings value') end
end
function validate(s)
 shape(s,0)
 assert(s.format==1 and s.board=='HG633-UBI-ROOT-V1' and type(s.settings)=='table','Backup belongs to a different device/format')
 for k in pairs(s) do assert(k=='format' or k=='board' or k=='settings' or k=='system' or k=='autohosts' or k=='addons','Unknown backup field') end
 for k in pairs(s.settings) do assert(paths[k],'Unknown settings section') end
 if s.settings.theme==nil then s.settings.theme=mod('theme').read() end
 if s.settings.offload==nil then s.settings.offload=mod('offload').readsettings() end
 for _,k in ipairs(names) do
  assert(type(s.settings[k])=='table','Missing '..k..' settings')
  local ok,why=mod(k).validate(s.settings[k],s.settings.lan);assert(ok,k..': '..tostring(why))
 end
 local c=s.system;assert(type(c)=='table','Missing system properties')
 assert(type(c.hostname)=='string' and #c.hostname>0 and #c.hostname<=63 and c.hostname:match('^[%w][%w%-]*$') and c.hostname:sub(-1)~='-','Invalid hostname')
 for _,k in ipairs({'description','notes'}) do assert(type(c[k])=='string' and #c[k]<=(k=='notes' and 2048 or 128),'Invalid system property') end
 for k in pairs(c) do assert(k=='hostname' or k=='description' or k=='notes','Unknown system property') end
 if s.addons~=nil then require('luci.model.hg633addons').validate_backup(s.addons) end
 if s.autohosts~=nil then local z=clone(s.settings.zapret);z.hosts=s.autohosts;assert(mod('zapret').validate(z),'Invalid learned Zapret host list') end
 return true
end
function defaults()
 local s=snapshot()
 for _,k in ipairs(names) do if k~='wifi' then s.settings[k]=mod(k).defaults() end end
 s.settings.offload={mode='off'}
 s.settings.lan.dns='192.168.50.1'
 -- Keep the installed strategy usable, but disable Zapret and clear its lists.
 s.settings.zapret.strategy=snapshot().settings.zapret.strategy
 -- Preserve wireless access credentials; reset radio parameters to the default PA profile.
 for _,dev in ipairs({'wl0','wl1'}) do
  local r=s.settings.wifi[dev];r.country='PA';r.channel=dev=='wl0' and '6' or '36';r.width='20';r.dfs='1';r.dfs_protection='1';r.power='100'
 end
 -- Guest Wi-Fi returns to its default (off, <main SSID>-Guest, no key).
 s.settings.wifi.guest=nil;require('luci.model.hg633wifi').defaults(s.settings.wifi)
 s.system={hostname='HG633',description='',notes=''};s.autohosts='';s.addons=nil
 assert(validate(s));return s
end
local function header(name,size)
 local z=string.char(0)
 local function field(s,n) assert(#s<=n);return s..z:rep(n-#s) end
 local h=field(name,100)..field('0000600',8)..field('0000000',8)..field('0000000',8)..field(string.format('%011o',size),12)..field('00000000000',12)..(' '):rep(8)..'0'..z:rep(100)..'ustar'..z..'00'..z:rep(32+32+8+8+155+12)
 assert(#h==512);local sum=0;for i=1,512 do sum=sum+h:byte(i) end
 return h:sub(1,148)..string.format('%06o',sum)..z..' '..h:sub(157)
end
function pack(s,path)
 assert(validate(s));local data=json.encode(s);assert(#data<=200000,'Backup too large')
 local raw=path..'.tar';atom(raw,header('hg633-settings.json',#data)..data..('\0'):rep((512-#data%512)%512+1024))
 assert(sys.call('gzip -c '..app.q(raw)..' > '..app.q(path))==0);fs.unlink(raw);assert(fs.chmod(path,600))
end
function unpack(path)
 local st=assert(fs.lstat(path));assert(st.type=='reg' and st.size>18 and st.size<=262144,'Backup size/type invalid')
 local f=assert(io.popen('gzip -dc '..app.q(path)..' 2>/dev/null','r'))
 local raw=f:read(262145) or '';f:close();assert(#raw>=1536 and #raw<=262144 and #raw%512==0,'Expanded archive size invalid')
 local h=raw:sub(1,512)
 assert(h:sub(1,100)=='hg633-settings.json'..('\0'):rep(81),'Use an HG633 settings backup')
 assert(h:sub(157,157)=='0' and h:sub(158,257)==('\0'):rep(100),'Links and special files are forbidden')
 assert(h:sub(346,500)==('\0'):rep(155),'Archive prefixes are forbidden')
 local declared=tonumber(h:sub(149,154),8);local sum=0
 for i=1,512 do sum=sum+((i>=149 and i<=156) and 32 or h:byte(i)) end
 assert(declared==sum,'Archive header checksum failed')
 local n=tonumber(h:sub(125,135),8);assert(n and n>0 and n<=200000,'Invalid settings length')
 assert(#raw==512+math.ceil(n/512)*512+1024,'Only one settings document is accepted')
 assert(raw:sub(513+n)==('\0'):rep(#raw-512-n),'Extra archive members or data rejected')
 local s=json.decode(raw:sub(513,512+n));assert(validate(s));return s
end
local function target(p)
 local full=root..'/'..p;local part=root
 for seg in p:gmatch('[^/]+') do
  part=part..'/'..seg;assert(not fs.readlink(part),'Settings path contains a symlink')
 end
 local st=fs.lstat(full);assert(not st or st.type=='reg','Settings target is not a regular file');return full
end
function files(s)
 assert(validate(s));local dir=base()..'/encoding';mkdir(dir)
 local result={}
 for _,k in ipairs(names) do
  local path=dir..'/'..k;local m=mod(k);local c=s.settings[k]
  if k=='wifi' or k=='wan' or k=='lan' or k=='admin' then m.write(path,c)
  elseif k=='firewall' then m.write(path,c,s.settings.lan)
  elseif k=='time' then
   local out={"config time 'main'"};for _,v in ipairs({'enabled','zone','servers'}) do out[#out+1]='\toption '..v..' '..mod('lan').quote(c[v]) end;atom(path,table.concat(out,'\n')..'\n')
  else atom(path,m.encode(c)) end
  result['etc/hg633/'..paths[k]]=assert(read(path));fs.unlink(path)
 end
 for k,v in pairs(lists) do result['etc/hg633/zapret-config/'..v]=s.settings.zapret[k] end
 if s.autohosts~=nil then result['etc/hg633/zapret-config/hosts-auto.txt']=s.autohosts end
 -- Keep unmanaged UCI sections already installed; accept only three public properties.
 local original=read(root..'/etc/config/system') or read('/etc/config/system') or "config system 'main'\n"
 atom(dir..'/system',original)
 local u=require('luci.model.uci').cursor(dir);local section
 u:foreach('system','system',function(c) if not section then section=c['.name'] end end)
 section=section or u:add('system','system')
 for _,k in ipairs({'hostname','description','notes'}) do assert(u:set('system',section,k,s.system[k])) end
 assert(u:set('system',section,'zonename',s.settings.time.zone))
 assert(u:set('system',section,'timezone',mod('time').zones()[s.settings.time.zone]))
 assert(u:save('system'));assert(u:commit('system'))
 result['etc/config/system']=assert(read(dir..'/system'));fs.unlink(dir..'/system')
 fs.rmdir(dir)
 if s.addons~=nil then for p,v in pairs(require('luci.model.hg633addons').restore_files(s.addons))do result[p]=v end end
 return result
end
local function journals(dir) return json.decode(assert(read(dir..'/journal'))) end
function prepare(s,kind)
 assert(state()=='IDLE' or state()=='ROLLED_BACK' or state()=='COMMITTED','Another settings transaction is pending')
 -- Root password, SSH keys/listener and management IP always remain accessible.
 s=clone(s);s.settings.admin=mod('admin').read();assert(validate(s))
 local f=files(s);local j={id=sys.uniqueid(32),kind=kind,files={},lan=s.settings.lan.ip}
 remove(pending());mkdir(pending()..'/old');mkdir(pending()..'/new')
 local i=0
 for p,data in pairs(f) do
  i=i+1;local full=target(p);local old=read(full);local st=fs.lstat(full)
  if old then atom(pending()..'/old/'..i,old) end
  atom(pending()..'/new/'..i,data)
  j.files[#j.files+1]={path=p,slot=i,existed=old~=nil,mode=st and tonumber(tostring(st.modedec),8) or 384,oldhash=old and app.sha(pending()..'/old/'..i) or nil,newhash=app.sha(pending()..'/new/'..i)}
 end
 atom(pending()..'/journal',json.encode(j));state('PREPARED');assert(sys.call('sync')==0);return j
end
function install()
 if root=='' then require('luci.model.hg633offload').before_change('Managed settings or firmware installation') end
 assert(state()=='QUEUED');local j=journals(pending());state('APPLYING')
 for _,f in ipairs(j.files) do local p=pending()..'/new/'..f.slot;assert(app.sha(p)==f.newhash,'Staged settings changed');atom(target(f.path),assert(read(p)));assert(app.sha(target(f.path))==f.newhash,'Settings readback failed') end
 assert(sys.call('sync')==0);state('AWAITING_BOOT');assert(sys.call('sync')==0)
end
function restore()
 local j=journals(pending());state('RESTORING')
 for _,f in ipairs(j.files) do local p=target(f.path);if f.existed then local old=pending()..'/old/'..f.slot;assert(app.sha(old)==f.oldhash,'Recovery copy changed');atom(p,assert(read(old)),f.mode);assert(app.sha(p)==f.oldhash,'Recovery readback failed') else fs.unlink(p) end end
 assert(sys.call('sync')==0);state('ROLLED_BACK');assert(sys.call('sync')==0)
end
function commit()
 assert(state()=='AWAITING_CONFIRMATION');state('COMMITTED');assert(sys.call('sync')==0)
 remove(base()..'/previous');assert(fs.rename(pending(),base()..'/previous'));assert(sys.call('sync')==0);fs.rmdir('/tmp/hg633-network-change.lock')
end
function cancel() assert(state()=='PREPARED');remove(pending());fs.rmdir('/tmp/hg633-network-change.lock') end
function bootrecover()
 local s=state()
 if s=='IDLE' or s=='ROLLED_BACK' then return end
 if s=='COMMITTED' then remove(base()..'/previous');assert(fs.rename(pending(),base()..'/previous'));return end
 if s=='PREPARED' then remove(pending());return end
 if s=='AWAITING_BOOT' then
  assert(fs.mkdir('/tmp/hg633-network-change.lock',700));state('AWAITING_CONFIRMATION');atom(pending()..'/deadline',tostring(math.floor(app.now())+600))
  -- Restored settings are kept without a second confirmation.
  atom(pending()..'/confirm',journals(pending()).id)
  assert(sys.call('lua /usr/sbin/hg633-settings --watch >/tmp/hg633-settings-watch.log 2>&1 </dev/null &')==0);return
 end
 restore();return 'REBOOT'
end
function status()
 local dir=fs.access(pending()..'/journal') and pending() or base()..'/previous'
 local ok,j=pcall(journals,dir);local s=read(dir..'/state') or 'IDLE'
 return {state=s,id=ok and j.id or nil,kind=ok and j.kind or nil,lan=ok and j.lan or nil,remaining=s=='AWAITING_CONFIRMATION' and math.max(0,(tonumber(read(dir..'/deadline')) or 0)-app.now()) or 0,error=read(base()..'/last-error')}
end
