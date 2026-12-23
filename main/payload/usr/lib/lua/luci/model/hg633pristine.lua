-- Real factory reset for software: return every firmware-owned program file
-- and package record to the installed firmware, and remove what System >
-- Software added afterwards (optional add-ons).
--
-- The firmware ships usr/share/hg633-routing/factory-files.json (path ->
-- SHA-256 of every file the firmware installs; never part of an IPK). Before
-- Software changes a main package for the first time, the firmware copy of
-- each affected file and the package's opkg record are kept in the store.
-- A reset puts them back and empties the store. A new firmware manifest makes
-- the store stale; it is then emptied before the next save.
local fs=require'nixio.fs'
local nx=require'nixio'
local sys=require'luci.sys'
local app=require'luci.model.hg633upgrade'
local json=require'luci.model.hg633jsonlib'
local M={root=''}
local MANIFEST='/usr/share/hg633-routing/factory-files.json'
local STORE='/usr/share/hg633-pristine'
local OPKG='/usr/lib/opkg'
local MAIN={['hg633-core']=true,['hg633-network']=true,['hg633-wifi']=true,['hg633-dsl']=true,['hg633-sqm']=true,['hg633-zapret']=true,['hg633-doh']=true,['hg633-system']=true}
local function P(p)
 assert(M.root=='' or M.root:match('^/tmp/hg633%-[%w]+%-test[.%-][%w_.%-]+$'),'Invalid test root')
 return M.root..p
end
local function read(p)return fs.readfile(P(p))end
local function sha(p)return app.sha(P(p))end
local function safe(rel)
 return type(rel)=='string' and #rel>0 and #rel<200 and not rel:find('[^%w_./+%-]') and rel:sub(1,1)~='/' and not rel:find('//',1,true)
  and not rel:match('^etc/') and not rel:match('^root/') and not rel:match('%.%.')
end
local function mkdirs(p)
 local acc=''
 for part in p:gmatch('[^/]+')do acc=acc..'/'..part;local st=fs.lstat(acc)
  if not st then assert(fs.mkdir(acc,755))else assert(st.type=='dir' and not fs.readlink(acc),'Unsafe directory: '..acc)end end
end
local function copy(src,dst,mode)
 mkdirs(dst:match('^(.*)/[^/]+$'))
 local input=assert(io.open(src,'rb'));local out=assert(nx.open(dst..'.pristine-new','w',mode or 644))
 while true do local b=input:read(32768);if not b then break end;assert(out:writeall(b))end
 input:close();assert(out:sync());out:close();assert(fs.chmod(dst..'.pristine-new',mode or 644));assert(fs.rename(dst..'.pristine-new',dst))
end
local function rmtree(p)
 if not fs.lstat(p)then return end
 assert(p:sub(1,#P(STORE))==P(STORE),'Refusing to remove outside the store')
 assert(sys.call('rm -rf '..app.q(p))==0)
end
-- nixio takes and reports modes as octal digits (644, 755).
local function octal(st)return st.modedec end

function M.manifest()
 local raw=read(MANIFEST);if not raw then return nil end
 assert(#raw<=262144,'Firmware file list too large')
 local m=json.decode(raw);assert(type(m)=='table' and m.format==1 and type(m.release)=='string' and m.release:match('^[%w_.%-]+$'),'Invalid firmware file list')
 assert(type(m.files)=='table','Invalid firmware file list')
 local n=0;for rel,h in pairs(m.files)do assert(safe(rel) and type(h)=='string' and #h==64 and h:match('^[0-9a-f]+$'),'Invalid firmware file entry');n=n+1 end
 assert(n>0 and n<=256,'Invalid firmware file count')
 m.id=m.release..':'..app.sha(P(MANIFEST));return m
end

-- opkg records ----------------------------------------------------------------
local function records()
 local text=(read(OPKG..'/status')or''):gsub('\r\n','\n')
 local list,byid={},{}
 for record in (text:gsub('%s*$','')..'\n\n'):gmatch('(.-)\n\n')do
  if record:match('%S')then local id=record:match('^Package: ([^\n]+)');list[#list+1]={id=id,text=record};if id then byid[id]=#list end end
 end
 return list,byid
end
local function write_records(list)
 local out={};for _,r in ipairs(list)do if r.text then out[#out+1]=r.text end end
 app.atomic(P(OPKG..'/status'),table.concat(out,'\n\n')..'\n\n',420)
end
local function installed(list,byid,id)
 local i=byid[id];return i and list[i].text:match('\nStatus: [^\n]* installed')~=nil
end
local function files_of(id)
 local out={}
 for line in (read(OPKG..'/info/'..id..'.list')or''):gmatch('[^\n]+')do
  local rel=line:match('^/([^\t]+)');if rel and safe(rel)then out[#out+1]=rel end
 end
 return out
end

-- Called by hg633opkg before installing/upgrading/removing main packages.
-- changes: {id=list of package-relative paths the new version will write}.
function M.preserve(changes)
 local m=M.manifest();if not m then return false end
 local stamp=read(STORE..'/stamp')
 if stamp~=m.id then rmtree(P(STORE));mkdirs(P(STORE));app.atomic(P(STORE..'/stamp'),m.id,420)end
 local list,byid=records()
 local need,todo=0,{}
 for id,newfiles in pairs(changes)do
  if MAIN[id] and not fs.access(P(STORE..'/meta/'..id..'/done'))then
   local paths={};for _,rel in ipairs(files_of(id))do paths[rel]=true end
   for _,rel in ipairs(newfiles or {})do if safe(rel)then paths[rel]=true end end
   todo[#todo+1]={id=id,paths=paths}
   for rel in pairs(paths)do local st=fs.lstat(P('/'..rel));if m.files[rel] and st and st.type=='reg' and not fs.access(P(STORE..'/files/'..rel))then need=need+st.size end end
  end
 end
 if #todo==0 then return true end
 local v=assert(fs.statvfs(M.root=='' and '/' or M.root));assert(v.bavail*v.frsize>need+2097152,'Not enough space to keep the firmware copy of the package files')
 for _,t in ipairs(todo)do
  local dir=STORE..'/meta/'..t.id;mkdirs(P(dir))
  for rel in pairs(t.paths)do
   local st=fs.lstat(P('/'..rel))
   if m.files[rel] and st and st.type=='reg' and not fs.readlink(P('/'..rel)) and not fs.access(P(STORE..'/files/'..rel)) and sha('/'..rel)==m.files[rel] then
    copy(P('/'..rel),P(STORE..'/files/'..rel),octal(st))
   end
  end
  if installed(list,byid,t.id)then
   app.atomic(P(dir..'/status'),list[byid[t.id]].text,420)
   for _,ext in ipairs({'control','list','conffiles'})do local s=read(OPKG..'/info/'..t.id..'.'..ext);if s then app.atomic(P(dir..'/'..ext),s,420)end end
  else app.atomic(P(dir..'/absent'),'1',420)end
  app.atomic(P(dir..'/done'),'1',420)
 end
 assert(sys.call('sync')==0);return true
end

local function remove_file(rel,keep)
 if keep[rel]then return end
 local p=P('/'..rel);local st=fs.lstat(p)
 if st and (st.type~='dir')then fs.unlink(p)end
 -- Drop directories the package left empty (never top-level system ones).
 local dir=rel:match('^(.*)/[^/]+$')
 while dir and select(2,dir:gsub('/',''))>=2 and dir~='usr/share/hg633-addons' do
  if not fs.rmdir(P('/'..dir))then break end;dir=dir:match('^(.*)/[^/]+$')
 end
end
local function drop_info(id)
 for name in fs.dir(P(OPKG..'/info'))or function()end do
  if name:sub(1,#id+1)==id..'.' and name:sub(#id+2):match('^[%w]+$')then fs.unlink(P(OPKG..'/info/'..name))end
 end
end

-- What a package's file list does not name: links an add-on's start script made
-- to its own program, and directories opkg left empty. The add-on's stop script
-- is not run here: at early boot a script that hangs would stop the start.
local function leftovers()
 for _,dir in ipairs({'/usr/bin','/usr/sbin'})do
  local found={}
  for name in fs.dir(P(dir))or function()end do
   local to=fs.readlink(P(dir..'/'..name))
   if to and to:match('^/usr/libexec/hg633%-[%w_%-]+/') and not to:find('..',1,true) and not fs.access(P(to))then found[#found+1]=name end
  end
  for _,name in ipairs(found)do fs.unlink(P(dir..'/'..name))end
 end
 local base,found='/usr/share/hg633-addons',{}
 for name in fs.dir(P(base))or function()end do if name~='.' and name~='..' then found[#found+1]=name end end
 for _,name in ipairs(found)do if not fs.readlink(P(base..'/'..name))then fs.rmdir(P(base..'/'..name))end end -- only empty ones
end

-- Called by the factory reset (early boot, before services) and after an
-- update that was installed with "Reset to factory defaults".
function M.restore()
 local m=M.manifest();local report={removed={},restored=0,kept_newer={}}
 local list,byid=records()
 local firmware_paths={};if m then for rel in pairs(m.files)do firmware_paths[rel]=true end end
 local addons={};pcall(function() for _,id in ipairs(require('luci.model.hg633addons').ids())do addons[id]=true end end)
 -- 1. Packages the firmware does not contain.
 for _,r in ipairs(list)do
  local id=r.id
  if id and not MAIN[id] and (addons[id] or id:match('^hg633%-'))then
   for _,rel in ipairs(files_of(id))do remove_file(rel,firmware_paths)end
   drop_info(id);r.text=nil;report.removed[#report.removed+1]=id
  end
 end
 leftovers()
 local valid=m and read(STORE..'/stamp')==m.id
 if valid then
  -- 2. Main packages changed by Software: back to the firmware record.
  for id in pairs(MAIN)do
   local dir=STORE..'/meta/'..id
   if fs.access(P(dir..'/done'))then
    local old={};for line in (read(dir..'/list')or''):gmatch('[^\n]+')do local rel=line:match('^/([^\t]+)');if rel then old[rel]=true end end
    for _,rel in ipairs(files_of(id))do if not old[rel] and not firmware_paths[rel]then remove_file(rel,firmware_paths)end end
    local i=byid[id]
    if fs.access(P(dir..'/absent'))then drop_info(id);if i then list[i].text=nil end
    else
     for _,ext in ipairs({'control','list','conffiles'})do local s=read(dir..'/'..ext);if s then app.atomic(P(OPKG..'/info/'..id..'.'..ext),s,420)end end
     local s=read(dir..'/status');if i then list[i].text=s else list[#list+1]={id=id,text=s}end
    end
   end
  end
  -- 3. Firmware copies of the files.
  for rel,h in pairs(m.files)do
   local saved=P(STORE..'/files/'..rel);local st=fs.lstat(saved)
   if st and st.type=='reg' then
    if app.sha(saved)==h then copy(saved,P('/'..rel),octal(st));report.restored=report.restored+1 end
   elseif fs.access(P('/'..rel)) and sha('/'..rel)~=h then report.kept_newer[#report.kept_newer+1]=rel end
  end
 end
 write_records(list)
 rmtree(P(STORE));assert(sys.call('sync')==0)
 fs.unlink(P('/tmp/luci-indexcache'))
 return report
end
M.MAIN=MAIN
return M
