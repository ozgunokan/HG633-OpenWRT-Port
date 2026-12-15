-- Optional add-on packages: a separately signed catalog (<channel>-addons)
-- next to the fixed eight-package catalog. Only the add-ons listed here are
-- accepted, each confined to its own paths; nothing under /etc or /root and
-- no kernel modules. A second signed catalog (<channel>-extra, r32+) holds
-- add-ons defined by the catalog itself (hg633-addon-<slug>): their paths
-- follow from the slug, so a new one needs no firmware update. Add-ons this
-- firmware does not know are skipped, never a reason to refuse the catalog. Services start from /usr/share/hg633-addons/<id>/start
-- (hg633-web-start) and stop through .../stop before removal.
module('luci.model.hg633addons',package.seeall)
local fs=require'nixio.fs'
local sys=require'luci.sys'
local upgrade_model=require'luci.model.hg633upgrade'
local defs={
 ['hg633-nextdns']={name='NextDNS profiles',requires={'hg633-core','hg633-network','hg633-doh'},
  prefixes={'usr/sbin/hg633-nextdns','usr/lib/lua/luci/controller/hg633nextdns.lua','usr/lib/lua/luci/view/hg633nextdns/','usr/share/hg633-addons/hg633-nextdns/'}},
 ['hg633-gecikme-haritasi']={name='Gecikme Haritasi',requires={'hg633-core','hg633-network','hg633-doh'},
  prefixes={'usr/bin/gecikme_','usr/libexec/gecikme-haritasi/','usr/lib/lua/luci/controller/gecikme_haritasi.lua','usr/lib/lua/luci/view/gecikme_haritasi/','usr/share/hg633-addons/hg633-gecikme-haritasi/'}},
 -- cloudflared is one static Go binary (about 25 MB, 11 MB packed).
 ['hg633-cloudflared']={name='Cloudflare Tunnel',requires={'hg633-core','hg633-network','hg633-doh'},max_bytes=16777216,max_file=33554432,
  prefixes={'usr/sbin/hg633-cloudflared','usr/libexec/hg633-cloudflared/','usr/lib/lua/luci/controller/hg633cloudflared.lua','usr/lib/lua/luci/view/hg633cloudflared/','usr/share/hg633-addons/hg633-cloudflared/'}},
 -- tailscaled with the CLI linked in: one static Go binary (about 17 MB, 7 MB packed).
 ['hg633-tailscale']={name='Tailscale',requires={'hg633-core','hg633-network'},max_bytes=16777216,max_file=33554432,
  prefixes={'usr/sbin/hg633-tailscale','usr/libexec/hg633-tailscale/','usr/lib/lua/luci/controller/hg633tailscale.lua','usr/lib/lua/luci/view/hg633tailscale/','usr/share/hg633-addons/hg633-tailscale/'}},
 -- File manager, safe removal and LAN share for USB disks mounted by /usr/sbin/hg633-usb.
 ['hg633-usb-storage']={name='USB storage',requires={'hg633-core','hg633-network'},
  prefixes={'usr/lib/lua/luci/controller/hg633usbstorage.lua','usr/lib/lua/luci/model/hg633usbstorage.lua','usr/lib/lua/luci/view/hg633usbstorage/','usr/libexec/hg633-usb-storage/','usr/share/hg633-addons/hg633-usb-storage/'}},
}
-- hg633-addon-<slug>: slug is lower-case words joined by single '-', at
-- most 24 characters (the downloader accepts the same names).
function generic(id)
 local slug=type(id)=='string' and id:match('^hg633%-addon%-([a-z0-9%-]+)$')
 if not slug or #slug>24 or slug:find('^%-') or slug:find('%-$') or slug:find('%-%-') then return nil end
 return slug
end
local BASE={['hg633-core']=true,['hg633-network']=true,['hg633-doh']=true}
local function generic_def(p)
 local slug=generic(p.id);local m=slug:gsub('%-','_');local L='usr/lib/lua/luci/'
 return {name=p.name,requires=type(p.requires)=='table' and p.requires or {},
  prefixes={L..'controller/hg633addon_'..m..'.lua',L..'model/hg633addon_'..m..'.lua',L..'view/hg633addon_'..m..'/',
   'www/luci-static/hg633addon_'..m..'/','usr/libexec/'..p.id..'/','usr/share/hg633-addons/'..p.id..'/'}}
end
function definition(id)return defs[id]end
local function installed_generic()
 local out={}
 for name in fs.dir('/usr/lib/opkg/info')or function()end do
  local id=name:match('^(hg633%-addon%-[a-z0-9%-]+)%.list$');if id and generic(id)then out[#out+1]=id end
 end
 return out
end
function ids()
 local out={};for id in pairs(defs)do out[#out+1]=id end
 for _,id in ipairs(installed_generic())do out[#out+1]=id end
 table.sort(out);return out
end
local function owned(def,path)
 for _,p in ipairs(def.prefixes)do if path:sub(1,#p)==p then return true end end
 return false
end
local function hash(s)return type(s)=='string' and #s==64 and s:match('^[0-9a-f]+$')end
-- extra: the <channel>-extra catalog, which may hold only hg633-addon-*.
function validate(c,extra)
 assert(type(c)=='table' and c.schema==3 and type(c.generation)=='number' and c.generation==math.floor(c.generation) and c.generation>0 and c.generation<=2147483647,'Invalid add-on catalog')
 local ident=upgrade_model.identity();assert(c.board==ident.board and c.kernel==ident.kernel,'Add-on feed does not match this board/kernel')
 assert(type(c.packages)=='table' and #c.packages>=1 and #c.packages<=16,'Invalid add-on count')
 local seen,paths,keep={},{},{}
 for _,p in ipairs(c.packages)do
  assert(type(p)=='table' and type(p.id)=='string','Invalid add-on entry')
  assert(not seen[p.id],'Duplicate add-on');seen[p.id]=true
  local def
  if extra then
   assert(generic(p.id),'Only hg633-addon-* add-ons belong to the extra catalog')
   assert(type(p.name)=='string' and #p.name>0 and #p.name<=48 and not p.name:find('[%c<>&"\']'),'Invalid add-on name')
   assert(type(p.requires)=='table' and #p.requires<=3,'Invalid add-on dependencies')
   local core=false;for _,id in ipairs(p.requires)do assert(BASE[id],'Invalid add-on dependency');core=core or id=='hg633-core' end
   assert(core,'Add-ons require hg633-core')
   def=generic_def(p)
  else def=defs[p.id] end
  -- An add-on unknown here is for newer firmware: skip it.
  if def then keep[#keep+1]=p
  assert(p.name==def.name and type(p.version)=='string' and p.version:match('^1%.%d%d%d%d%d%d%d%d%d%d%.[0-9a-f]+$') and #p.version==25,'Invalid add-on version')
  assert(p.filename==p.id..'_'..p.version..'_arm.ipk' and p.architecture=='arm','Invalid add-on IPK identity')
  assert(type(p.bytes)=='number' and p.bytes==math.floor(p.bytes) and p.bytes>100 and p.bytes<=(def.max_bytes or 8650764) and hash(p.sha256),'Invalid add-on checksum/size')
  assert(type(p.description)=='string' and #p.description<=256 and not p.description:find('[\r\n]'),'Invalid add-on description')
  local expected={};for _,id in ipairs(def.requires)do expected[id]=true end
  assert(type(p.requires)=='table','Missing add-on dependencies')
  for _,id in ipairs(p.requires)do assert(expected[id],'Invalid add-on dependency');expected[id]=nil end
  assert(next(expected)==nil,'Missing add-on dependency')
  assert(type(p.files)=='table' and #p.files>0 and #p.files<=64,'Invalid add-on payload inventory')
  for _,f in ipairs(p.files)do
   assert(type(f.path)=='string' and not f.path:find('..',1,true) and f.path:sub(1,1)~='/' and owned(def,f.path) and not paths[f.path],'Invalid add-on file ownership: '..tostring(f.path));paths[f.path]=true
   assert(not f.path:match('^etc/') and not f.path:match('^root/') and not f.path:match('%.ko$'),'Add-on path refused')
   assert(hash(f.sha256) and type(f.size)=='number' and f.size>=0 and f.size<=(def.max_file or 2097152) and (f.mode==420 or f.mode==493),'Invalid add-on file metadata')
  end
  end
 end
 c.packages=keep
 return c
end
-- Stop an add-on's services before its files are removed.
function stop(id)
 if not defs[id] and not generic(id) then return end
 local script='/usr/share/hg633-addons/'..id..'/stop'
 if fs.access(script) then sys.call('/bin/sh '..script..' >/tmp/hg633-addon-stop.log 2>&1 </dev/null') end
end

-- Settings of add-ons in System > Backup / Restore. Each add-on has fixed
-- settings files; Gecikme Haritasi also has its scheduled analysis line.
local settings={
 ['hg633-nextdns']={files={'etc/config/nextdns-hg633'}},
 ['hg633-cloudflared']={files={'etc/config/hg633-cloudflared'}},
 ['hg633-usb-storage']={files={'etc/config/hg633-usb-storage'}},
 ['hg633-tailscale']={files={'etc/config/hg633-tailscale'}},
 ['hg633-gecikme-haritasi']={prefix='etc/config/gecikme_haritasi',cron='^0 %d%d? %*/%d%d? %* %* /usr/bin/gecikme_haritasi%.sh >/dev/null 2>&1$'},
}
-- hg633-addon-* keep their settings in /etc/config/<id>.
local function setting(id)
 return settings[id] or (generic(id) and {files={'etc/config/'..id}}) or nil
end
local CRON='etc/crontabs/root'
local function text(v)return type(v)=='string' and #v<=32768 and not v:find('%z')end
local function allowed_file(id,path)
 local d=setting(id);if not d or type(path)~='string' then return false end
 for _,f in ipairs(d.files or {})do if path==f then return true end end
 return d.prefix~=nil and path:sub(1,#d.prefix)==d.prefix and path:sub(#d.prefix+1):match('^[%w_.]*$')~=nil and not path:find('..',1,true)
end
local function installed(id)return fs.access('/usr/lib/opkg/info/'..id..'.list')end
function backup()
 local out,n={},0
 local all={};for id,d in pairs(settings)do all[id]=d end
 for _,id in ipairs(installed_generic())do all[id]=setting(id) end
 for id,d in pairs(all)do
  if installed(id)then
   local e={files={},cron={}}
   for _,f in ipairs(d.files or {})do local v=fs.readfile('/'..f);if text(v)then e.files[f]=v end end
   if d.prefix then
    local dir,base=d.prefix:match('^(.*)/([^/]+)$')
    for name in fs.dir('/'..dir)or function()end do local f=dir..'/'..name
     if allowed_file(id,f)then local v=fs.readfile('/'..f);if text(v)then e.files[f]=v end end end
   end
   if d.cron then for line in (fs.readfile('/'..CRON)or''):gmatch('[^\r\n]+')do if line:match(d.cron)then e.cron[#e.cron+1]=line end end end
   out[id]=e;n=n+1
  end
 end
 return n>0 and out or nil
end
function validate_backup(a)
 assert(type(a)=='table','Invalid add-on settings')
 -- Settings of add-ons this firmware does not know are left out.
 for id in pairs(a)do if not setting(id) then a[id]=nil end end
 for id,e in pairs(a)do
  local d=setting(id)
  assert(type(e)=='table' and type(e.files)=='table' and (e.cron==nil or type(e.cron)=='table'),'Invalid add-on settings')
  for k in pairs(e)do assert(k=='files' or k=='cron','Unknown add-on settings field')end
  local n=0;for path,v in pairs(e.files)do n=n+1;assert(n<=16 and allowed_file(id,path) and text(v),'Invalid add-on settings file')end
  for _,line in ipairs(e.cron or {})do assert(d.cron and type(line)=='string' and line:match(d.cron),'Invalid add-on schedule')end
 end
 return true
end
-- Files to write for a restore. Settings files are written even when the
-- add-on is not installed (it picks them up once installed); the schedule
-- only for installed add-ons.
function restore_files(a)
 validate_backup(a);local out={};local cron={}
 for id,e in pairs(a)do
  for path,v in pairs(e.files)do out[path]=v end
  if installed(id)then for _,line in ipairs(e.cron or {})do cron[#cron+1]=line end end
 end
 local current=fs.readfile('/'..CRON)
 if #cron>0 or current then
  local lines={};for line in (current or ''):gmatch('[^\r\n]+')do if not line:find('/usr/bin/gecikme_haritasi.sh',1,true)then lines[#lines+1]=line end end
  for _,line in ipairs(cron)do lines[#lines+1]=line end
  local v=#lines>0 and table.concat(lines,'\n')..'\n' or ''
  if v~=(current or '') then out[CRON]=v end
 end
 return out
end
