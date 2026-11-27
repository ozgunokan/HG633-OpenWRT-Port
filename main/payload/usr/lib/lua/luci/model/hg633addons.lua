-- Optional add-on packages: a separately signed catalog (<channel>-addons)
-- next to the fixed eight-package catalog. Only the add-ons listed here are
-- accepted, each confined to its own paths; nothing under /etc or /root and
-- no kernel modules. Services start from /usr/share/hg633-addons/<id>/start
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
}
function definition(id)return defs[id]end
function ids()local out={};for id in pairs(defs)do out[#out+1]=id end;table.sort(out);return out end
local function owned(id,path)
 for _,p in ipairs(defs[id].prefixes)do if path:sub(1,#p)==p then return true end end
 return false
end
local function hash(s)return type(s)=='string' and #s==64 and s:match('^[0-9a-f]+$')end
function validate(c)
 assert(type(c)=='table' and c.schema==3 and type(c.generation)=='number' and c.generation==math.floor(c.generation) and c.generation>0 and c.generation<=2147483647,'Invalid add-on catalog')
 local ident=upgrade_model.identity();assert(c.board==ident.board and c.kernel==ident.kernel,'Add-on feed does not match this board/kernel')
 assert(type(c.packages)=='table' and #c.packages>=1 and #c.packages<=16,'Invalid add-on count')
 local seen,paths={},{}
 for _,p in ipairs(c.packages)do
  local def=assert(defs[p.id],'Unknown add-on');assert(not seen[p.id],'Duplicate add-on');seen[p.id]=true
  assert(p.name==def.name and type(p.version)=='string' and p.version:match('^1%.%d%d%d%d%d%d%d%d%d%d%.[0-9a-f]+$') and #p.version==25,'Invalid add-on version')
  assert(p.filename==p.id..'_'..p.version..'_arm.ipk' and p.architecture=='arm','Invalid add-on IPK identity')
  assert(type(p.bytes)=='number' and p.bytes==math.floor(p.bytes) and p.bytes>100 and p.bytes<=8650764 and hash(p.sha256),'Invalid add-on checksum/size')
  assert(type(p.description)=='string' and #p.description<=256 and not p.description:find('[\r\n]'),'Invalid add-on description')
  local expected={};for _,id in ipairs(def.requires)do expected[id]=true end
  assert(type(p.requires)=='table','Missing add-on dependencies')
  for _,id in ipairs(p.requires)do assert(expected[id],'Invalid add-on dependency');expected[id]=nil end
  assert(next(expected)==nil,'Missing add-on dependency')
  assert(type(p.files)=='table' and #p.files>0 and #p.files<=64,'Invalid add-on payload inventory')
  for _,f in ipairs(p.files)do
   assert(type(f.path)=='string' and not f.path:find('..',1,true) and f.path:sub(1,1)~='/' and owned(p.id,f.path) and not paths[f.path],'Invalid add-on file ownership: '..tostring(f.path));paths[f.path]=true
   assert(not f.path:match('^etc/') and not f.path:match('^root/') and not f.path:match('%.ko$'),'Add-on path refused')
   assert(hash(f.sha256) and type(f.size)=='number' and f.size>=0 and f.size<=2097152 and (f.mode==420 or f.mode==493),'Invalid add-on file metadata')
  end
 end
 return c
end
-- Stop an add-on's services before its files are removed.
function stop(id)
 if not defs[id] then return end
 local script='/usr/share/hg633-addons/'..id..'/stop'
 if fs.access(script) then sys.call('/bin/sh '..script..' >/tmp/hg633-addon-stop.log 2>&1 </dev/null') end
end
