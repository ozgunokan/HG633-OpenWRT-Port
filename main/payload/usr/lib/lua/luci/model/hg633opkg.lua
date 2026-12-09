-- Preserve the stock LuCI/opkg interface; verify the maintained HTTPS feed first.
module('luci.model.hg633opkg',package.seeall)
local fs=require'nixio.fs'
local sys=require'luci.sys'
local json=require'luci.model.hg633jsonlib'
local original=require'luci.model.ipkg'
local upgrade_model=require'luci.model.hg633upgrade'
local policy=require'luci.model.hg633packages'
local work='/tmp/hg633-opkg'
local function q(v)return upgrade_model.q(v)end
local function read(path)return fs.readfile(path) or ''end
local function write(path,value)upgrade_model.atomic(path,value)end
local function hash(s)return type(s)=='string' and #s==64 and s:match('^[0-9a-f]+$')end
function validate(c)
 assert(type(c)=='table' and c.schema==3 and type(c.generation)=='number' and c.generation==math.floor(c.generation) and c.generation>0 and c.generation<=2147483647,'Invalid package catalog')
 local ident=upgrade_model.identity();assert(c.board==ident.board and c.kernel==ident.kernel,'Feed does not match this board/kernel')
 assert(type(c.packages)=='table' and #c.packages==8,'Expected eight HG633 packages')
 local seen,paths={},{}
 for _,p in ipairs(c.packages)do
  local def=assert(policy.definition(p.id),'Unknown package');assert(not seen[p.id],'Duplicate package');seen[p.id]=true
  assert(p.name==def.name and type(p.version)=='string' and p.version:match('^1%.%d%d%d%d%d%d%d%d%d%d%.[0-9a-f]+$') and #p.version==25,'Invalid package version')
  assert(p.filename==p.id..'_'..p.version..'_arm.ipk' and p.architecture=='arm','Invalid IPK identity')
  assert(type(p.bytes)=='number' and p.bytes==math.floor(p.bytes) and p.bytes>100 and p.bytes<=8650764 and hash(p.sha256),'Invalid IPK checksum/size')
  assert(type(p.description)=='string' and #p.description<=256 and not p.description:find('[\r\n]'),'Invalid description')
  local expected={};for id in pairs(def.requires)do expected[id]=true end
  assert(type(p.requires)=='table','Missing dependencies')
  for _,id in ipairs(p.requires)do assert(expected[id],'Invalid dependency');expected[id]=nil end
  assert(next(expected)==nil,'Missing dependency')
  assert(type(p.files)=='table' and #p.files>0 and #p.files<=256,'Invalid payload inventory')
  for _,f in ipairs(p.files)do
   assert(type(f.path)=='string' and not f.path:find('..',1,true) and f.path:sub(1,1)~='/' and policy.owner(f.path)==p.id and not paths[f.path],'Invalid file ownership');paths[f.path]=true
   assert(f.path~='usr/share/hg633-routing/wifi-rf.json' and not f.path:match('^etc/') and not f.path:match('^root/'),'Private input refused')
   assert(hash(f.sha256) and type(f.size)=='number' and f.size>=0 and f.size<=2097152 and (f.mode==420 or f.mode==493),'Invalid file metadata')
  end
 end
 return c
end
local function loadcatalog()return validate(json.decode(read(work..'/catalog.json')))end
-- Optional add-ons: separately signed catalog, validated by hg633addons.
local function loadaddons()
 local addons=require('luci.model.hg633addons')
 local ok,c=pcall(function() return addons.validate(json.decode(read(work..'/addons.json'))) end)
 local okx,x=pcall(function() return addons.validate(json.decode(read(work..'/extras.json')),true) end)
 if not ok then c=nil end
 if okx and #x.packages>0 then
  c=c or {packages={}}
  for _,p in ipairs(x.packages)do c.packages[#c.packages+1]=p end
 end
 return c
end
local function listentry(p)
 local entry='Package: '..p.id..'\nVersion: '..p.version..'\nArchitecture: arm\nDescription: '..p.name..'. '..p.description..'\n'
 if #p.requires>0 then local deps={};for _,id in ipairs(p.requires)do deps[#deps+1]=id..' (>= 1)'end;entry=entry..'Depends: '..table.concat(deps,', ')..'\n'end
 return entry..'Filename: https://github.com/ozgunokan/HG633-Packages/releases/download/'..p.id..'-'..p.version..'/'..p.filename..'\nSize: '..p.bytes..'\nSHA256sum: '..p.sha256..'\n'
end
local function locked(fn)
 upgrade_model.mkdir(work)
 if not fs.mkdir(work..'/lock',700)then return 1,'','Another package operation is running.\n'end
 local ok,a,b,c=pcall(fn)
 fs.rmdir(work..'/lock')
 if not ok then local msg=tostring(a);repeat local n;msg,n=msg:gsub('^[^:%s]*%.lua:%d+: ','') until n==0;return 1,'',msg..'\n' end
 return a,b or '',c or ''
end
function update()
 require('luci.model.hg633opkginventory').ensure();pcall(function() require('luci.model.hg633doh').tls_entropy() end)
 return locked(function()
  local temp=work..'/catalog.new';fs.unlink(temp)
  local rc=sys.call('/usr/sbin/hg633-software-fetch catalog '..q(temp)..' >'..q(work..'/fetch.log')..' 2>&1')
  if rc~=0 then fs.unlink(temp);return 1,'',read(work..'/fetch.log')end
  local c=validate(json.decode(read(temp)));assert(c.generation>=(tonumber(read('/etc/hg633/software-generation')) or 0),'Older catalog rejected')
  local lines={}
  -- Add-on catalog failures never block the main HG633 packages.
  local atemp=work..'/addons.new';fs.unlink(atemp);local addons=0
  if sys.call('/usr/sbin/hg633-software-fetch addons-catalog '..q(atemp)..' >'..q(work..'/fetch-addons.log')..' 2>&1')==0 then
   local ok,a=pcall(function() return require('luci.model.hg633addons').validate(json.decode(read(atemp))) end)
   if ok then assert(fs.rename(atemp,work..'/addons.json'));for _,p in ipairs(a.packages)do lines[#lines+1]=listentry(p)end;addons=#a.packages
   else fs.unlink(atemp);fs.unlink(work..'/addons.json') end
  else fs.unlink(atemp);fs.unlink(work..'/addons.json') end
  -- Catalog-defined add-ons (hg633-addon-*), signed separately.
  local xtemp=work..'/extras.new';fs.unlink(xtemp)
  if sys.call('/usr/sbin/hg633-software-fetch extra-catalog '..q(xtemp)..' >'..q(work..'/fetch-extra.log')..' 2>&1')==0 then
   local ok,x=pcall(function() return require('luci.model.hg633addons').validate(json.decode(read(xtemp)),true) end)
   if ok then assert(fs.rename(xtemp,work..'/extras.json'));for _,p in ipairs(x.packages)do lines[#lines+1]=listentry(p)end;addons=addons+#x.packages
   else fs.unlink(xtemp);fs.unlink(work..'/extras.json') end
  else fs.unlink(xtemp);fs.unlink(work..'/extras.json') end
  for _,p in ipairs(c.packages)do
   local entry='Package: '..p.id..'\nVersion: '..p.version..'\nArchitecture: arm\nDescription: '..p.name..'. '..p.description..'\n'
   if #p.requires>0 then local deps={};for _,id in ipairs(p.requires)do deps[#deps+1]=id..' (>= 1)'end;entry=entry..'Depends: '..table.concat(deps,', ')..'\n'end
   entry=entry..'Filename: https://github.com/ozgunokan/HG633-Packages/releases/download/'..p.id..'-'..p.version..'/'..p.filename..'\nSize: '..p.bytes..'\nSHA256sum: '..p.sha256..'\n'
   lines[#lines+1]=entry
  end
  upgrade_model.mkdir('/var/opkg-lists');write('/var/opkg-lists/hg633',table.concat(lines,'\n')..'\n')
  assert(fs.rename(temp,work..'/catalog.json'))
  if read('/etc/hg633/software-generation')~=tostring(c.generation) then write('/etc/hg633/software-generation',tostring(c.generation)) end
  return 0,'Downloading HG633 package lists...\nSignature verified. Updated list of available packages in /var/opkg-lists/hg633 (8 packages'..(addons>0 and ', '..addons..' add-ons' or '')..').\n',''
 end)
end
function install(id)
 require('luci.model.hg633opkginventory').ensure();pcall(function() require('luci.model.hg633doh').tls_entropy() end)
 return locked(function()
  local c=loadcatalog();local byid={};for _,p in ipairs(c.packages)do byid[p.id]=p end
  local a=loadaddons();local all={};for _,p in ipairs(c.packages)do all[#all+1]=p end
  if a then for _,p in ipairs(a.packages)do byid[p.id]=p;all[#all+1]=p end end
  if not byid[id]then
   for _,p in ipairs(all)do
    local url='https://github.com/ozgunokan/HG633-Packages/releases/download/'..p.id..'-'..p.version..'/'..p.filename
    if id==p.filename or id==url then id=p.id;break end
   end
  end
  assert(byid[id],'Only packages from the verified HG633 feed can be installed')
  assert(fs.mkdir('/tmp/hg633-network-change.lock',700),'Another settings/update operation is running')
  local downloaded={};local ok,a,b,d=pcall(function()
   local ordered,seen={},{}
   local function add(name,dependency)
    if seen[name]then return end;seen[name]=true;local p=assert(byid[name],'Missing dependency')
    local installed=original.status(name)[name]
    if dependency and installed and installed.Status and installed.Status.installed and installed.Version:match('^[1-9]')then return end
    for _,dep in ipairs(p.requires)do add(dep,true)end;ordered[#ordered+1]=p
   end
   add(id)
   local args,changes={},{}
   for _,p in ipairs(ordered)do
    local current=original.status(p.id)[p.id]
    if not current or not current.Status or not current.Status.installed or current.Version~=p.version then
     local path=work..'/'..p.filename;fs.unlink(path);downloaded[#downloaded+1]=path
     assert(sys.call('/usr/sbin/hg633-software-fetch package '..q(p.filename)..' '..q(p.sha256)..' '..q(tostring(p.bytes))..' '..q(path)..' >'..q(work..'/fetch.log')..' 2>&1')==0,'Verified package download failed: '..p.id)
     args[#args+1]=q(path);changes[p.id]={};for _,f in ipairs(p.files)do changes[p.id][#changes[p.id]+1]=f.path end
    end
   end
   if #args==0 then return 0,id..' is already up to date.\n',''end
   -- New add-ons must leave room for the next firmware update.
   local adding=0;local addon=a and {} or nil
   if a then for _,p in ipairs(a.packages)do addon[p.id]=true end end
   for _,p in ipairs(ordered)do if addon and addon[p.id] and not original.installed(p.id)then for _,f in ipairs(p.files)do adding=adding+f.size end end end
   if adding>0 then
    local space=require'luci.model.hg633updatefinish';local left=space.update_free()-adding
    local mb=function(v)return string.format('%.1f MB',v/1048576)end
    assert(left>=space.UPDATE_RESERVE,'Not enough flash space: after installing this add-on '..mb(math.max(0,left))..' would be left, but firmware updates need '..mb(space.UPDATE_RESERVE)..'. Remove add-ons you do not use first.')
   end
   -- Keep the firmware copy of what this changes, for a real factory reset.
   require('luci.model.hg633pristine').preserve(changes)
   local rc=sys.call('opkg --force-overwrite install '..table.concat(args,' ')..' >'..q(work..'/stdout')..' 2>'..q(work..'/stderr'))
   fs.unlink('/tmp/luci-indexcache');return rc,read(work..'/stdout'),read(work..'/stderr')
  end)
  for _,path in ipairs(downloaded)do fs.unlink(path)end
  fs.rmdir('/tmp/hg633-network-change.lock')
  if not ok then error(a)end;return a,b,d
 end)
end
function remove(id)
 pcall(function() require('luci.model.hg633addons').stop(id) end)
 local ok,err=pcall(function() require('luci.model.hg633pristine').preserve({[id]={}}) end)
 if not ok then return 1,'',tostring(err):gsub('^[^:]*%.lua:%d+: ','')..'\n' end
 return original.remove(id)
end
function overlay_root()return original.overlay_root()end
local function package_callback(callback)
 return function(name,version,description)
  -- Old LuCI calls back even for empty lines and opkg diagnostic messages.
  if type(name)=='string' and name:match('^[%w][%w.+_%-]*$') and type(version)=='string' and version~='' then
   callback(name,version,type(description)=='string' and description or '')
  end
 end
end
function list_installed(pattern,callback)
 require('luci.model.hg633opkginventory').ensure()
 return original.list_installed(pattern,package_callback(callback))
end
function installed_set()
 local installed={};list_installed(nil,function(name)installed[name]=true end);return installed
end
function list_all(pattern,callback)
 require('luci.model.hg633opkginventory').ensure()
 local rows={}
 original.list_all(pattern,package_callback(function(name,version,description)rows[name]={version=version,description=description}end))
 list_installed(pattern,function(name,version,description)
  local row=rows[name] or {};row.version=version
  if description and description~=''then row.description=description end;rows[name]=row
 end)
 local names={};for name in pairs(rows)do names[#names+1]=name end;table.sort(names)
 for _,name in ipairs(names)do local row=rows[name];callback(name,row.version,row.description or '')end
end
-- HG633 package versions are 1.<build time>.<content hash>; the build time
-- orders them. Other versions (stock opkg packages) are shown unchanged.
local function stamp(v)
 local n,h=tostring(v or ''):match('^1%.(%d%d%d%d%d%d%d%d%d%d)%.([0-9a-f]+)$')
 return tonumber(n),h
end
function version_label(v)
 local n,h=stamp(v)
 if not n then return v end
 return os.date('%Y-%m-%d %H:%M',n)..' ('..h:sub(1,7)..')'
end
-- Installed HG633 packages and add-ons with a newer version in the verified
-- package lists: {{name=,installed=,available=},...} sorted by name, and a
-- table of packages whose files came current with the firmware (name ->
-- catalog version; their opkg record still names the older version).
function updates()
 local list={}
 local ok,c=pcall(loadcatalog);if ok then for _,p in ipairs(c.packages)do list[#list+1]=p end end
 local a=loadaddons();if a then for _,p in ipairs(a.packages)do list[#list+1]=p end end
 if #list==0 then return {},{} end
 local have={};list_installed(nil,function(name,version)have[name]=version end)
 -- A firmware update replaces package files but not the opkg record, so an
 -- old recorded version can carry current files: compare them with the
 -- installed firmware's file list instead.
 local fw=nil
 local function firmware_current(p)
  if fw==nil then
   local ok,m=pcall(function() return json.decode(read('/usr/share/hg633-routing/factory-files.json')).files end)
   fw=ok and type(m)=='table' and m or false
  end
  if not fw or type(p.files)~='table' or #p.files==0 then return false end
  for _,f in ipairs(p.files)do if fw[f.path]~=f.sha256 then return false end end
  return true
 end
 local out,current={},{}
 for _,p in ipairs(list)do
  local cur=have[p.id];local old,new=stamp(cur),stamp(p.version)
  if cur and new and cur~=p.version and (not old or new>old) then
   if firmware_current(p) then current[p.id]=p.version else out[#out+1]={name=p.id,installed=cur,available=p.version} end
  end
 end
 table.sort(out,function(x,y)return x.name<y.name end)
 return out,current
end
-- Shown on every page by the theme header; rewritten by the daily check and
-- whenever the Software page lists updates.
UPDATES_FILE='/tmp/hg633-fwcheck/packages.json'
function save_updates(list)
 local names={};for _,u in ipairs(list or {})do names[#names+1]=u.name end
 upgrade_model.mkdir('/tmp/hg633-fwcheck')
 upgrade_model.atomic(UPDATES_FILE,json.encode({checked=os.time(),count=#names,names=names}),420)
end
-- Daily check: refresh the verified lists, then record what can be updated.
function check_updates()
 local rc,_,err=update()
 if rc~=0 then return nil,err end
 local list=updates();save_updates(list);return list
end
-- Automatic update (hg633-time, once a day at the chosen hour): refresh the
-- verified lists, install newer packages and add-ons, then with "all" a newer
-- firmware release, which restarts the router. Results go to the System Log.
function auto_update()
 local mode=require('luci.model.hg633time').read().auto_update
 if mode~='packages' and mode~='all' then return end
 local function log(msg)sys.call('logger -t hg633-update '..q(msg))end
 local list,err=check_updates()
 if not list then log('Automatic update: package lists could not be updated: '..(tostring(err or ''):gsub('%s+$','')))
 elseif #list==0 then log('Automatic update: packages are up to date')
 else
  local names={};for _,u in ipairs(list)do names[#names+1]=u.name end
  local rc,_,e=upgrade()
  if rc==0 then log('Automatic update: updated '..table.concat(names,', '))
  else log('Automatic update failed: '..(tostring(e or ''):gsub('%s+$',''))) end
  save_updates(updates())
 end
 if mode~='all' then return end
 local fin=require('luci.model.hg633updatefinish')
 local t=fin.channel_check()
 if t.state~='AVAILABLE' then return end
 log('Automatic update: installing firmware '..tostring(t.release)..'; the router restarts')
 require('luci.dispatcher')
 local ok,r=pcall(function()return require('luci.controller.hg633fwreset').auto_install()end)
 if not ok or not r then log('Automatic firmware update failed: '..tostring(ok and 'not started' or r)) end
end
-- Update all: only packages with a newer version (see updates()); packages
-- whose files the firmware already brought are not downloaded again.
function upgrade()
 local ok=pcall(loadcatalog);if not ok then return 1,'','Update package lists first.\n'end
 local out,err={},{}
 local list=updates()
 if #list==0 then return 0,'All packages are up to date.\n','' end
 for _,u in ipairs(list)do local rc,o,e=install(u.name);out[#out+1]=o;err[#err+1]=e;if rc~=0 then return rc,table.concat(out),table.concat(err)end end
 return 0,table.concat(out),table.concat(err)
end
