-- Factory reset uses generic clean-profile templates, never a user backup.
local fs=require'nixio.fs'
local sys=require'luci.sys'
local nx=require'nixio'
local app=require'luci.model.hg633upgrade'
local json=require'luci.model.hg633upgradejson'
local M={root=''}
local bundle='/usr/share/hg633-routing/factory-defaults.json'
local intent='/hg633-reset.pending'
local user_roots={'/root','/home','/srv','/data','/logs','/backup','/backups','/usr/local','/var'}
local function path(p)
 assert(M.root=='' or M.root:match('^/tmp/hg633%-reset%-test[.%-][%w_.%-]+$'),'Invalid test root')
 return M.root..p
end
local function read(p)return fs.readfile(path(p))end
local function sync()assert(sys.call('sync')==0)end
local function mkdir(p,mode)
 local st=fs.lstat(p)
 if not st then assert(fs.mkdir(p,mode or 700));st=fs.lstat(p) end
 assert(not fs.readlink(p)and st and st.type=='dir','Non-directory reset target')
end
local function atomic(p,data,mode)
 assert(not fs.readlink(p..'.factory-new'),'Unexpected reset temporary link')
 local f=assert(nx.open(p..'.factory-new','w',mode or 600));assert(f:writeall(data));assert(f:sync());f:close()
 assert(fs.rename(p..'.factory-new',p))
end
local function write_intent(j)atomic(path(intent),json.encode(j));sync()end
local function get_intent()
 local st=fs.lstat(path(intent));if st then assert(not fs.readlink(path(intent))and st.type=='reg','Unexpected reset intent link/type')end
 local s=read(intent);if not s then return nil end
 assert(#s<4096,'Invalid reset intent');local j=json.decode(s)
 assert(j.format==1 and type(j.id)=='string' and j.id:match('^%x+$') and #j.id==32,'Invalid reset identity')
 assert(j.state=='PREPARED' or j.state=='REQUESTED' or j.state=='CLEANING','Invalid reset state')
 return j
end
local function decode(hex)
 assert(type(hex)=='string' and #hex%2==0 and not hex:find('[^%x]'),'Invalid reset template data')
 return (hex:gsub('%x%x',function(v)return string.char(tonumber(v,16))end))
end
function M.defaults()
 local raw=assert(read(bundle),'Factory defaults are not installed');assert(#raw<=1048576,'Reset bundle too large')
 local b=json.decode(raw);assert(b.format==1 and b.board=='HG633-UBI-ROOT-V1' and type(b.entries)=='table','Invalid reset bundle')
 assert(#b.entries>20 and #b.entries<512,'Invalid reset template count')
 local seen,total={},0
 for _,e in ipairs(b.entries)do
  assert(type(e.path)=='string' and (e.path=='etc' or e.path:match('^etc/')) and #e.path<200 and not e.path:find('[^%w_./+%-]'),'Invalid reset template path')
  for s in e.path:gmatch('[^/]+')do assert(s~='.' and s~='..','Reset traversal refused')end
  assert(not seen[e.path],'Duplicate reset path');seen[e.path]=e.kind
  assert(e.kind=='file' or e.kind=='dir' or e.kind=='link','Invalid reset template type')
  assert(type(e.mode)=='number' and e.mode>=0 and e.mode<=511 and e.mode%1==0,'Invalid reset permissions')
  if e.kind=='file'then e.data=decode(e.hex);total=total+#e.data;assert(total<=262144,'Reset templates too large')
  elseif e.kind=='link'then assert(type(e.target)=='string' and #e.target<200 and not e.target:find('[%z\r\n]'),'Invalid reset link')end
 end
 for _,e in ipairs(b.entries)do
  local parent=e.path:match('^(.*)/[^/]+$')
  while parent do assert(seen[parent]=='dir','Reset template below link/file');parent=parent:match('^(.*)/[^/]+$')end
 end
 assert(seen['etc/passwd']=='file' and seen['etc/hg633/wifi-config/factory.request']=='file' and seen['etc/hg633/admin-config/ssh']=='file','Incomplete reset templates')
 table.sort(b.entries,function(a,c)local _,x=a.path:gsub('/','');local _,y=c.path:gsub('/','');if x==y then return a.path<c.path end;return x<y end)
 return b
end
function M.check(resuming)
 if M.root==''then
  if not resuming then assert((read('/etc/hg633/storage-release')or''):match('HG633_UBI_ROOT_V1'),'Persistent HG633 system required')end
  assert((fs.readfile('/proc/mounts')or''):find(' / jffs2 rw',1,true),'Writable persistent root required')
 end
 local b=M.defaults();return {files=#b.entries,sha256=app.sha(path(bundle)),lan='192.168.50.1'}
end
function M.pending()return fs.lstat(path(intent))~=nil end
function M.status()
 local j=get_intent();if not j then return nil end
 return {state=j.state,id=j.id,kind='factory-reset',lan='192.168.50.1',remaining=0}
end
-- update_id: reset during the first start of the firmware update with this
-- journal id (reset-after-update). The update journal is kept so the update
-- can still finish or roll back.
function M.prepare(source,owner,update_id)
 assert(source=='physical' or source=='web','Invalid reset source');assert(not M.pending(),'Factory reset already pending')
 local checked=M.check()
 for _,name in ipairs({'update','firmware-update','settings-recovery'})do
  local s=(read('/etc/hg633/'..name..'/pending/state')or''):gsub('%s+$','')
  local during_update=update_id and name=='firmware-update' and s=='AWAITING_CONFIRMATION'
  assert(s=='' or s=='COMMITTED' or s=='ROLLED_BACK' or during_update,'Another persistent transaction is pending')
 end
 local j={format=1,id=sys.uniqueid(16),source=source,owner=owner,state=source=='physical' and 'REQUESTED' or 'PREPARED',defaults_sha256=checked.sha256}
 if update_id then j.keep_update=true;j.state='REQUESTED' end
 write_intent(j);return M.status()
end
function M.arm(id,owner)
 local j=assert(get_intent());assert(j.state=='PREPARED' and j.id==id and j.owner==owner,'Reset preview is not owned')
 j.state='REQUESTED';write_intent(j)
end
function M.cancel(id,owner)
 local j=assert(get_intent());assert(j.id==id and (j.source=='physical' or j.state=='PREPARED' and j.owner==owner),'Reset cancellation refused')
 assert(fs.unlink(path(intent)));sync()
end
local function remove_tree(p)
 if fs.readlink(p)then assert(fs.unlink(p));return end
 local st=fs.lstat(p);if not st then return end
 if st.type~='dir'then assert(fs.unlink(p));return end
 local entries={};for name in fs.dir(p)do if name~='.'and name~='..'then entries[#entries+1]=name end end
 for _,name in ipairs(entries)do remove_tree(p..'/'..name)end
 assert(fs.rmdir(p))
end
local function mounts_safe()
 if M.root~=''then return end
 for line in (fs.readfile('/proc/mounts')or''):gmatch('[^\n]+')do
  local at=line:match('^%S+%s+(%S+)')
  local bases={'/etc','/opt/zapret'};for _,p in ipairs(user_roots)do bases[#bases+1]=p end
  for _,base in ipairs(bases)do assert(not at or at~=base and at:sub(1,#base+1)~=base..'/','Reset data directory is mounted; refused')end
 end
end
function M.apply()
 local j=assert(get_intent());assert(j.state=='REQUESTED' or j.state=='CLEANING','Reset was not confirmed')
 local checked=M.check(j.state=='CLEANING');assert(checked.sha256==j.defaults_sha256,'Factory defaults changed after reset request')
 local b=M.defaults();mounts_safe();assert(not fs.readlink(path('/etc'))and fs.lstat(path('/etc')).type=='dir','Unexpected /etc link')
 for _,p in ipairs({'/usr','/usr/share','/usr/share/hg633-routing','/opt','/opt/zapret'})do local st=fs.lstat(path(p));assert(not fs.readlink(path(p))and st and st.type=='dir','Unexpected firmware directory link')end
 if j.installed_release==nil then j.installed_release=(read('/etc/hg633/firmware-update/installed-release')or''):gsub('%s+$',''):sub(1,128) end
 j.state='CLEANING';write_intent(j)
 -- Restartable purge; do not keep old settings, keys, logs or recovery archives.
 local children={};for name in fs.dir(path('/etc'))do if name~='.'and name~='..'then children[#children+1]=name end end
 for _,name in ipairs(children)do
  if j.keep_update and name=='hg633' and fs.lstat(path('/etc/hg633')).type=='dir' and not fs.readlink(path('/etc/hg633'))then
   local inner={};for n in fs.dir(path('/etc/hg633'))do if n~='.'and n~='..'and n~='firmware-update'then inner[#inner+1]=n end end
   for _,n in ipairs(inner)do remove_tree(path('/etc/hg633/'..n))end
  else remove_tree(path('/etc/'..name))end
 end
 for _,base in ipairs(user_roots)do remove_tree(path(base))end
 -- Old upstream host lists/config are data; bundled executable/fake files stay.
 for _,base in ipairs({'/opt/zapret/ipset'})do
  local st=fs.lstat(path(base))
  if fs.readlink(path(base))then remove_tree(path(base))
  elseif st and st.type=='dir'then local files={};for name in fs.dir(path(base))do if name:match('%.txt$')or name:match('%.list$')or name:match('%.log$')or name:match('%.bak$')then files[#files+1]=name end end;for _,name in ipairs(files)do remove_tree(path(base..'/'..name))end end
 end
 for _,p in ipairs({'/opt/zapret/config','/opt/zapret/config.bak','/opt/zapret/config.old','/usr/share/hg633-routing/wifi-rf.json'})do remove_tree(path(p))end
 for _,e in ipairs(b.entries)do
  local p=path('/'..e.path)
  if e.kind=='dir'then mkdir(p,tonumber(string.format('%o',e.mode)));assert(fs.chmod(p,tonumber(string.format('%o',e.mode))))
  elseif e.kind=='link'then assert(fs.symlink(e.target,p))
  else atomic(p,e.data,tonumber(string.format('%o',e.mode)));assert(fs.readfile(p)==e.data,'Reset readback mismatch')end
 end
 if not j.keep_update and type(j.installed_release)=='string' and j.installed_release:match('^[%w_.%-]+$') then mkdir(path('/etc/hg633/firmware-update'),700);atomic(path('/etc/hg633/firmware-update/installed-release'),j.installed_release,644) end
 mkdir(path('/root'),700);assert(fs.chmod(path('/root'),700));assert(fs.symlink('/tmp',path('/var')))
 if b.strategy then atomic(path('/opt/zapret/hg633-strategy.txt'),decode(b.strategy),644)end
 -- Programs too: add-ons go, Software package changes return to the firmware
 -- version. During an update this waits until the update has finished.
 if not j.keep_update then
  local pristine=require'luci.model.hg633pristine';pristine.root=M.root
  local ok,why=pcall(pristine.restore)
  if not ok then atomic(path('/etc/hg633/pristine-error'),tostring(why),644)end
 end
 sync();assert(fs.unlink(path(intent)));sync();return true
end
function M.bootrecover()
 if not M.pending()then fs.unlink(path(intent..'.factory-new'));return false end
 local j=get_intent()
 if j.state=='PREPARED'then assert(fs.unlink(path(intent)));sync();return false end
 return M.apply()
end
function M.queue()
 assert(M.root=='','Reboot forbidden in filesystem tests');local j=assert(get_intent());assert(j.state=='REQUESTED','Reset not armed')
 assert(sys.call("sh -c 'trap \"\" HUP; exec lua /usr/sbin/hg633-reset --reboot' >/tmp/hg633-factory-reset.log 2>&1 </dev/null &")==0)
end
return M
