-- Exercise the real old LuCI parser with captured-output fixtures.
local fs=require'nixio.fs';local read=fs.readfile
local repo=assert(arg[1])
fs.readfile=function(path,...)
 if path=='/usr/share/hg633-packages/policy.json'then return read(repo..'/main/payload'..path,...)end
 return read(path,...)
end
local original=require'luci.model.ipkg'
package.loaded['luci.model.hg633opkginventory']={ensure=function()end}
local model=require'luci.model.hg633opkg'
local available={'Collected errors:','',' * opkg_conf_load: warning','busybox - 1.15.3 - Utilities','bad name - 1 - invalid','hg633-core - 1.2000000000.123456789abc - LuCI'}
local installed={'','Collected errors:','busybox - 1.15.3','hg633-core - 1.2000000000.123456789abc','local-only - 2.0 - Installed locally','   continuation'}
local popen=io.popen
io.popen=function(command)
 local rows=command:find('list_installed',1,true)and installed or available
 local index=0
 return {read=function()index=index+1;return rows[index]end,close=function()return true end}
end
local set=model.installed_set()
assert(set.busybox and set['hg633-core']and set['local-only'])
local installed_rows={}
model.list_installed(nil,function(name,version)assert(name and version);installed_rows[#installed_rows+1]=name end)
assert(#installed_rows==3)
local all={};model.list_all(nil,function(name,version,description)all[#all+1]={name,version,description}end)
assert(#all==3 and all[1][1]=='busybox'and all[2][1]=='hg633-core'and all[3][1]=='local-only')
assert(all[1][3]=='Utilities','Retain available description when installed row omits it')
available={};installed={}
assert(next(model.installed_set())==nil)
model.list_all('*',function()error('Empty lists must not produce rows')end)
io.popen=popen
print('OPKG_REAL_LEGACY_PARSER_EMPTY_WARNING_AND_INSTALLED_UNION_OK')
