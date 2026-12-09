-- Device test for the Software page update list (hg633opkg.updates/version_label).
-- Needs verified package lists (System > Software > Update lists); changes nothing.
-- lua opkg-updates.lua
local fs=require'nixio.fs';local json=require'luci.model.hg633jsonlib'
local o=require'luci.model.hg633opkg'
local n=0
local function check(v,msg)assert(v,msg);n=n+1 end
local c=json.decode(assert(fs.readfile('/tmp/hg633-opkg/catalog.json'),'update the package lists first'))
local a=json.decode(assert(fs.readfile('/tmp/hg633-opkg/addons.json'),'add-on list missing'))
local main,addon=c.packages[1],a.packages[1]
local function older(v)local s,h=v:match('^1%.(%d+)%.(%x+)$');return '1.'..(tonumber(s)-86400)..'.'..h end

check(o.version_label('1.1796844731.b3c882e79db8'):match('^2026%-12%-%d%d %d%d:%d%d %(b3c882e%)$'),'readable label')
check(o.version_label('4.3.3+cs-43.32')=='4.3.3+cs-43.32','foreign versions unchanged')

local installed,factory={},{}
o.list_installed=function(_,cb)for name,v in pairs(installed)do cb(name,v,'')end end
local read=fs.readfile
fs.readfile=function(p,...)if p=='/usr/share/hg633-routing/factory-files.json'then return json.encode({format=1,files=factory})end;return read(p,...)end

installed[main.id]=older(main.version);installed[addon.id]=older(addon.version)
local list,current=o.updates()
local names={};for _,u in ipairs(list)do names[u.name]=u end
check(names[main.id] and names[addon.id],'older main package and add-on are listed')
check(names[addon.id].installed==installed[addon.id] and names[addon.id].available==addon.version,'versions reported')

for _,f in ipairs(main.files)do factory[f.path]=f.sha256 end
list,current=o.updates();names={};for _,u in ipairs(list)do names[u.name]=true end
check(not names[main.id] and current[main.id]==main.version,'files current with the firmware: no update, firmware version shown')
check(names[addon.id],'add-on still listed')

factory[main.files[1].path]=string.rep('0',64)
list=o.updates();names={};for _,u in ipairs(list)do names[u.name]=true end
check(names[main.id],'one changed file means an update')

installed={[main.id]=main.version,[addon.id]=addon.version}
check(#o.updates()==0,'current versions: nothing listed')
installed={[addon.id]='1.9999999999.00'}
check(#o.updates()==0,'newer installed version is not a downgrade offer')
fs.readfile=read
print('OPKG_UPDATES_TESTS_PASSED '..n)
