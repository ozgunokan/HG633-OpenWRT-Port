-- Run under the original ARM Lua with fixture paths; never touches the live root.
local base=assert(arg[1]);local fs=require'nixio.fs';local read=fs.readfile
fs.readfile=function(path,...)
 if path=='/usr/share/hg633-packages/policy.json'then return read(base..'/policy.json',...)end
 return read(path,...)
end
assert(#fs.readfile(base..'/policy.json',16)==16,'Read byte bound must be forwarded')
assert(loadfile(base..'/packages.lua'))();assert(loadfile(base..'/opkg.lua'))()
local json=require'luci.model.hg633upgradejson';local c=json.decode(assert(read(base..'/catalog.json')))
require'luci.model.hg633upgrade'.identity=function()return {board=c.board,kernel=c.kernel}end
local m=require'luci.model.hg633opkg';local n=0
local function check(value)n=n+1;assert(value,'case '..n)end
check(pcall(m.validate,c));check(#c.packages==8)
for _,p in ipairs(c.packages)do for _,f in ipairs(p.files)do check(require'luci.model.hg633packages'.owner(f.path)==p.id)end end
for _,edit in ipairs({
 function(t)t.schema=2 end,
 function(t)t.board='other'end,
 function(t)t.kernel='different'end,
 function(t)t.packages[1].filename='../escape.ipk'end,
 function(t)t.packages[2].id=t.packages[1].id end,
 function(t)t.packages[2].requires={}end,
 function(t)t.packages[2].requires={'hg633-core','hg633-core'}end,
 function(t)t.packages[1].sha256='bad'end,
 function(t)t.packages[1].bytes=9000000 end,
 function(t)t.packages[1].architecture='mips'end,
 function(t)t.packages[1].description='bad\nPackage: injected'end,
 function(t)t.packages[1].files[1].path='usr/share/hg633-routing/wifi-rf.json'end,
 function(t)t.packages[1].files[1].path='etc/shadow'end,
 function(t)t.packages[1].files[1].path='../../tmp/escape'end,
 function(t)t.packages[3].files[1]=t.packages[4].files[1]end
})do local changed=json.decode(json.encode(c));edit(changed);check(not pcall(m.validate,changed))end
print('OPKG_CATALOG_'..n..'_CHECKS_PASSED')
