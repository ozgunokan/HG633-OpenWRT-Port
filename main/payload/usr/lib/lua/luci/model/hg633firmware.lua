module('luci.model.hg633firmware',package.seeall)
local fs=require 'nixio.fs'
local nx=require 'nixio'
local sys=require 'luci.sys'
local app=require 'luci.model.hg633upgrade'
local json=require 'luci.model.hg633upgradejson'
root='' -- isolated filesystem tests only
local flash='/usr/sbin/hg633-main-flash'
local access='/sys/module/hg633_data_ubi/parameters/main_access'
local writeparam='/sys/module/hg633_data_ubi/parameters/main_write_enable'
local function read(p) return fs.readfile(p) or '' end
local function trim(s) return (s:gsub('%s+$','')) end
function base() return root..'/etc/hg633/firmware-update' end
function pending() return base()..'/pending' end
function state(s,dir) dir=dir or pending();if s then app.atomic(dir..'/state',s);assert(sys.call('sync')==0) end;return read(dir..'/state')~='' and read(dir..'/state') or 'IDLE' end
local function remove(dir)
 assert(dir==pending() or dir==base()..'/previous' or dir==base()..'/staging')
 assert(sys.call('rm -rf '..app.q(dir))==0)
end
function allowed(p)
 if type(p)~='string' or p:find('firmware',1,true) or p:find('upgrade',1,true) or p:find('hg633-main-flash',1,true) or p:find('hg633-sha256',1,true) then return false end
 if app.allowed(p) then return true end
 return p:match('^lib/modules/[%w_.%-]+%.ko$')~=nil or p:match('^lib/modules/hg633%-zapret/[%w_.%-]+%.ko$')~=nil
end
local function target(p)
 assert(allowed(p),'Protected firmware file path')
 local parent=root
 local parts={};for part in p:gmatch('[^/]+') do parts[#parts+1]=part end
 for i=1,#parts-1 do parent=parent..'/'..parts[i];local st=fs.lstat(parent);assert(not fs.readlink(parent) and (not st or st.type=='dir'),'Unsafe firmware parent') end
 local path=root..'/'..p;local st=fs.lstat(path)
 assert(not fs.readlink(path) and (not st or st.type=='reg'),'Unsafe firmware target')
 return path,st
end
local function exact(t,keys)
 assert(type(t)=='table','Invalid firmware object');for k in pairs(t) do assert(keys[k],'Unknown firmware field') end
end
local function digest(s) return type(s)=='string' and #s==64 and s:match('^[0-9a-f]+$') end
function manifestcheck(m)
 exact(m,{format=true,board=true,release=true,source_kernel=true,target_kernel=true,main_boot=true,main_tag=true,files=true})
 assert(m.format==1 and m.board=='HG633-UBI-ROOT-V1','Wrong firmware format or board')
 assert(m.source_kernel==app.identity().kernel,'Firmware was built for a different current kernel')
 assert(type(m.target_kernel)=='string' and #m.target_kernel<512 and m.target_kernel:match('^Linux version 2%.6%.30 ') and not m.target_kernel:find('[%z\r\n]'),'Unsupported target kernel')
 assert(type(m.release)=='string' and #m.release>0 and #m.release<=64 and m.release:match('^[%w_.%-]+$'),'Invalid firmware release')
 for name,size in pairs({main_boot=4194304,main_tag=131072}) do exact(m[name],{size=true,sha256=true});assert(m[name].size==size and digest(m[name].sha256),'Wrong MAIN component size/hash') end
 assert(type(m.files)=='table' and #m.files>0 and #m.files<=256,'Invalid firmware file count')
 local total,seen=4325376,{}
 for _,f in ipairs(m.files) do
  exact(f,{path=true,size=true,mode=true,sha256=true});assert(allowed(f.path) and not seen[f.path],'Protected or duplicate firmware file')
  assert(type(f.size)=='number' and f.size==math.floor(f.size) and f.size>=0 and f.size<=2097152 and digest(f.sha256),'Invalid firmware file size/hash')
  local exec=f.path:match('^usr/sbin/') or f.path:match('^usr/libexec/hg633%-') or f.path:match('%.sh$')
  assert(f.mode==(exec and 493 or 420),'Wrong firmware file permissions');seen[f.path]=true;total=total+f.size
 end
 local count=0;for k in pairs(m.files) do assert(type(k)=='number' and k==math.floor(k) and k>=1 and k<=#m.files,'Invalid firmware file array');count=count+1 end
 assert(count==#m.files and total<=12582912,'Oversized firmware');return total
end
function validate(package,expected)
 assert(type(expected)=='string' and #expected==64 and expected:match('^[0-9a-fA-F]+$'),'Enter the firmware SHA256')
 local st=assert(fs.lstat(package));assert(st.type=='reg' and st.size>4325388 and st.size<=12845068,'Invalid firmware upload size/type')
 assert(app.sha(package)==expected:lower(),'Firmware SHA256 mismatch')
 local f=assert(io.open(package,'rb'));assert(f:read(8)=='HG633FW1','Use an HG633 firmware .bin file')
 local n=assert(f:read(4));assert(#n==4);local a,b,c,d=n:byte(1,4);local length=((a*256+b)*256+c)*256+d
 assert(length>0 and length<=262144,'Invalid firmware manifest length')
 local raw=assert(f:read(length));assert(#raw==length);f:close();local m=assert(json.decode(raw));local total=manifestcheck(m)
 assert(st.size==12+length+total,'Truncated or trailing firmware data');return m,12+length,expected:lower()
end
local function parameter(path,value)
 local f=assert(nx.open(path,'w'));local ok,why=f:writeall(value..'\n');f:close();assert(ok,why)
end
function available() return not not (fs.access(access) and fs.access(writeparam)) end
local function expose()
 assert(available(),'One-time maintenance bootstrap installation is required before network firmware upgrades')
 parameter(access,'1');assert(tonumber(read(writeparam))==0,'An unmanaged MAIN write window is already open')
 assert(read('/sys/class/mtd/mtd0/name'):match('^hg633%-data%-ubi') and read('/sys/class/mtd/mtd1/name'):match('^hg633%-root'),'DATA/root MTD identity changed')
end
local function command(args)
 assert(sys.call(flash..' '..args..' >>'..app.q(base()..'/engine.log')..' 2>&1')==0,'MAIN helper failed; inspect firmware diagnostics')
end
local function copy(src,dst,mode)
 local input=assert(io.open(src,'rb'));local out=assert(nx.open(dst..'.new','w',tonumber(string.format('%o',mode))))
 while true do local b=input:read(32768);if not b then break end;assert(out:writeall(b)) end
 input:close();assert(out:sync());out:close();assert(fs.chmod(dst..'.new',tonumber(string.format('%o',mode))));assert(fs.rename(dst..'.new',dst))
end
local function extract(input,dest,size,hash)
 local out=assert(nx.open(dest,'w',600));local remaining=size
 while remaining>0 do local b=assert(input:read(math.min(remaining,32768)));assert(#b>0);assert(out:writeall(b));remaining=remaining-#b end
 assert(out:sync());out:close();assert(app.sha(dest)==hash,'Firmware component hash mismatch')
end
function journal(dir) return assert(json.decode(assert(fs.readfile((dir or pending())..'/journal')))) end
function prepare(package,hash)
 app.mkdir(base());if state()=='ROLLED_BACK' then remove(pending()) end
 assert(not fs.access(pending()),'A firmware update is already pending')
 local m,offset,digest=validate(package,hash);expose()
 local bytes=2*4325376+4194304;local plan={}
 for _,f in ipairs(m.files) do
  local dst,st=target(f.path);local oldhash=st and app.sha(dst) or nil
  local oldmode=st and assert(tonumber(tostring(st.modedec),8)) or nil
  local unchanged=oldhash==f.sha256 and oldmode==f.mode
  plan[#plan+1]={path=f.path,mode=f.mode,size=f.size,sha256=f.sha256,existed=st~=nil,oldhash=oldhash,oldmode=oldmode,unchanged=unchanged}
  if not unchanged then bytes=bytes+f.size+(st and st.size or 0) end
 end
 local v=assert(fs.statvfs(root=='' and '/' or root));assert(v.bavail*v.frsize>bytes,'Insufficient DATA space for firmware staging and rollback')
 local dir=base()..'/staging';remove(dir);app.mkdir(dir);app.mkdir(dir..'/new');app.mkdir(dir..'/old')
 local input=assert(io.open(package,'rb'));assert(input:seek('set',offset))
 local j={id=sys.uniqueid(16),release=m.release,before_release=read(base()..'/installed-release'),source_kernel=m.source_kernel,target_kernel=m.target_kernel,sha256=digest,main_boot=m.main_boot,main_tag=m.main_tag,files=plan}
 local ok,err=pcall(function()
  extract(input,dir..'/new-boot',4194304,m.main_boot.sha256);extract(input,dir..'/new-tag',131072,m.main_tag.sha256)
  command('--read boot '..app.q(dir..'/old-boot'));command('--read tag '..app.q(dir..'/old-tag'))
  j.old_boot_sha256=app.sha(dir..'/old-boot');j.old_tag_sha256=app.sha(dir..'/old-tag')
  command('--check-images '..app.q(dir..'/old-boot')..' '..app.q(dir..'/old-tag'))
  command('--check-images '..app.q(dir..'/new-boot')..' '..app.q(dir..'/new-tag')..' '..app.q(dir..'/old-tag'))
  for i,f in ipairs(plan) do
   local staged=dir..'/new/'..i;extract(input,staged,f.size,f.sha256)
   if f.path:match('%.lua$') or f.path:match('^usr/sbin/') and read(staged):sub(1,16):find('lua',1,true) then assert(loadfile(staged),'Invalid firmware Lua source') end
   if f.path:match('%.sh$') or read(staged):sub(1,12):find('/bin/sh',1,true) then assert(sys.call('/bin/sh -n '..app.q(staged))==0,'Invalid firmware shell source') end
   if f.path:match('%.ko$') then local data=read(staged);assert(data:sub(1,6)=='\127ELF\1\1' and data:byte(19)==40 and data:byte(20)==0 and data:find('vermagic=2.6.30 ',1,true),'Invalid native ARM module') end
   if f.unchanged then assert(fs.unlink(staged))
   elseif f.existed then copy(root..'/'..f.path,dir..'/old/'..i,f.oldmode);assert(app.sha(dir..'/old/'..i)==f.oldhash) end
  end
  app.atomic(dir..'/journal',json.encode(j));state('PREPARED',dir)
 end)
 input:close();if not ok then remove(dir);error(err) end
 assert(fs.rename(dir,pending()));fs.unlink(base()..'/last-error');assert(sys.call('sync')==0);return j
end
local function flashpair(dir,old)
 local j=journal(dir);local boot=dir..(old and '/old-boot' or '/new-boot');local tag=dir..(old and '/old-tag' or '/new-tag')
 assert(app.sha(boot)==(old and j.old_boot_sha256 or j.main_boot.sha256) and app.sha(tag)==(old and j.old_tag_sha256 or j.main_tag.sha256),'Staged MAIN images changed')
 expose() -- after reboot the additional partitions are deliberately absent
 assert(tonumber(read(writeparam))==0,'MAIN write window already open');parameter(writeparam,'1')
 local ok,err=pcall(function()
  state(old and 'RESTORING_BOOT' or 'WRITING_BOOT',dir);command('--write boot '..app.q(boot))
  state(old and 'RESTORING_TAG' or 'WRITING_TAG',dir);command('--write tag '..app.q(tag))
 end)
 local closed,why=pcall(parameter,writeparam,'0');assert(closed,why);assert(ok,err)
end
function install()
 if root=='' then require('luci.model.hg633offload').before_change('Managed settings or firmware installation') end
 local dir=pending();local j=journal();state('APPLYING_FILES')
 for i,f in ipairs(j.files) do local dst=target(f.path);if f.unchanged then assert(app.sha(dst)==f.sha256,'An unchanged firmware file changed after verification') else assert(app.sha(dir..'/new/'..i)==f.sha256);assert(sys.call('mkdir -p '..app.q(dst:match('^(.*)/[^/]+$')))==0);copy(dir..'/new/'..i,dst,f.mode);assert(app.sha(dst)==f.sha256) end end
 flashpair(dir,false);state('AWAITING_BOOT');return j
end
function restore()
 local dir=pending();local j=journal();state('RESTORING');flashpair(dir,true)
 for i,f in ipairs(j.files) do if not f.unchanged then local dst=target(f.path);if f.existed then assert(app.sha(dir..'/old/'..i)==f.oldhash);copy(dir..'/old/'..i,dst,f.oldmode);assert(app.sha(dst)==f.oldhash) else assert(not fs.access(dst) or fs.unlink(dst)) end end end
 app.atomic(base()..'/installed-release',j.before_release or '');state('ROLLED_BACK')
end
function commit(id)
 assert(state()=='AWAITING_CONFIRMATION' and journal().id==id and app.now()<tonumber(read(pending()..'/deadline')),'No matching firmware awaits confirmation')
 app.atomic(pending()..'/confirm',id)
end
function prune_previous()
 local dir=base()..'/previous';assert(state(nil,dir)=='COMMITTED','No confirmed firmware journal')
 local j=journal(dir);assert(trim(read('/proc/version'))==j.target_kernel,'Only prune the confirmed running release')
 -- Keep old images/files for recovery; the confirmed new images are on NAND.
 for _,name in ipairs({'new-boot','new-tag'}) do if fs.access(dir..'/'..name) then assert(fs.unlink(dir..'/'..name)) end end
 if fs.access(dir..'/new') then
  for name in fs.dir(dir..'/new') do assert(name:match('^%d+$') and fs.lstat(dir..'/new/'..name).type=='reg');assert(fs.unlink(dir..'/new/'..name)) end
  assert(fs.rmdir(dir..'/new'))
 end
 assert(sys.call('sync')==0)
end
function finishcommit()
 local j=journal();assert(read(pending()..'/confirm')==j.id);state('COMMITTED');app.atomic(base()..'/installed-release',j.release);remove(base()..'/previous');assert(fs.rename(pending(),base()..'/previous'));assert(sys.call('sync')==0)
 local ok,why=pcall(prune_previous);if not ok then app.atomic(base()..'/cleanup-warning',tostring(why)) end
end
function bootrecover()
 if not fs.access(pending()) then return 'NONE' end
 local s=state()
 if s=='COMMITTED' then finishcommit();return 'COMMITTED' end
 if s=='PREPARED' then remove(pending());return 'CANCELLED' end
 if s=='ROLLED_BACK' then return s end
 if s=='AWAITING_BOOT' and journal().target_kernel==trim(read('/proc/version')) then
  assert(fs.mkdir('/tmp/hg633-network-change.lock',700),'Another network operation is running')
  state('AWAITING_CONFIRMATION');app.atomic(pending()..'/deadline',tostring(math.floor(app.now())+600))
  assert(sys.call('lua /usr/sbin/hg633-firmware --watch >/tmp/hg633-firmware-watch.log 2>&1 </dev/null &')==0)
  return 'AWAITING_CONFIRMATION'
 end
 restore();return 'RESTORED_REBOOT_REQUIRED'
end
function cancel()
 assert(state()=='PREPARED');remove(pending());fs.rmdir('/tmp/hg633-network-change.lock')
end
function status()
 local dir=fs.access(pending()) and pending() or base()..'/previous';local ok,j=pcall(journal,dir);local s=state(nil,dir)
 return {kind='firmware',state=s,available=available(),id=ok and j.id or nil,release=ok and j.release or nil,files=ok and #j.files or 0,remaining=s=='AWAITING_CONFIRMATION' and math.max(0,(tonumber(read(dir..'/deadline')) or 0)-app.now()) or 0,installed_release=read(base()..'/installed-release'),has_previous=state(nil,base()..'/previous')=='COMMITTED',error=read(base()..'/last-error'),scope='MAIN kernel/bootstrap, native kernel modules and applications; settings, DATA filesystem, SLAVE and bootloader preserved.',early_boot_failure='Recovery before Linux starts requires UART; no automatic recovery is claimed for that case.'}
end
