package.preload['nixio.fs']=function()return {}end
package.preload['luci.sys']=function()return {}end
package.preload['luci.model.hg633upgradejson']=function()return {}end
package.preload['luci.model.hg633upgrade']=function()return {}end
assert(loadfile(arg[1] or 'main/payload/usr/lib/lua/luci/model/hg633software.lua'))()
local m=package.loaded['luci.model.hg633software'];local n=0
local function valid()
 return {schema=1,generation=1,board='HG633-UBI-ROOT-V1',kernel='fixture',packages={{id='hg633-applications',name='HG633 applications',version='hg633-apps-012345abcdef',filename='hg633-apps-012345abcdef.hgu',bytes=5000,sha256=string.rep('a',64),description='Application bundle'}}}
end
local function check(ok)n=n+1;assert(ok,'case '..n)end
check(pcall(m.validate,valid()))
for _,edit in ipairs({function(c)c.schema=2 end,function(c)c.generation=-1 end,function(c)c.generation=1.5 end,function(c)c.board='wrong' end,function(c)c.packages={}end,function(c)c.packages[2]=c.packages[1]end,function(c)c.url='http://untrusted'end,function(c)c.packages[1].filename='../escape'end,function(c)c.packages[1].version='bad'end,function(c)c.packages[1].sha256=string.rep('z',64)end,function(c)c.packages[1].bytes=8650765 end,function(c)c.packages[1].id='kernel'end,function(c)c.packages[1].extra='x'end})do local c=valid();edit(c);check(not pcall(m.validate,c))end
print('SOFTWARE_CATALOG_'..n..'_CHECKS_PASSED')
