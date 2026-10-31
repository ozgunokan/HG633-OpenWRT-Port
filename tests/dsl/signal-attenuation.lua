-- Optional SATN display uses the actual scalar field, never substitutes LATN.
package.preload['nixio.fs']=function()return {} end
package.preload['nixio']=function()return {} end
package.preload['luci.sys']=function()return {} end
package.preload['luci.model.hg633upgradejson']=function()return {} end
package.preload['luci.hg633json']=function()return {encode=function()end} end
assert(loadfile(arg[1] or 'main/payload/usr/lib/lua/luci/model/hg633dsl.lua'))()
local m=package.loaded['luci.model.hg633dsl'];local count=0
local function parse(ds,us,state)
 local text='state: '..(state or 'ShowTime')..'\nDownstream attenuation: 64\nUpstream attenuation: 10\n'
 if ds then text=text..'Downstream SignalAttn: '..ds..'\n' end
 if us then text=text..'Upstream SignalAttn: '..us..'\n' end
 return m.parse({status=text})
end
local function row(d,label)for _,g in ipairs(d.groups)do for _,r in ipairs(g.rows)do if r.label==label then return r end end end end
local function check(x)count=count+1;assert(x,'case '..count)end
for _,v in ipairs({'1023','32767','65535','4294967295','-512','-1','unknown','Unknow','bad',''})do
 check(not row(parse(v,v),'Signal attenuation'))
end
check(not row(parse(nil,nil),'Signal attenuation'))
local r=row(parse('64','10'),'Signal attenuation');check(r and r.down=='6.4' and r.up=='1.0' and r.unit=='dB')
r=row(parse('0','0'),'Signal attenuation');check(r and r.down=='0.0' and r.up=='0.0')
r=row(parse('64','1023'),'Signal attenuation');check(r and r.down=='6.4' and r.up=='Unavailable')
r=row(parse('-1','10'),'Signal attenuation');check(r and r.down=='Unavailable' and r.up=='1.0')
for _,state in ipairs({'Training','NoSignal','Disabled'})do check(not row(parse('64','10',state),'Signal attenuation'))end
local d=parse('1023','1023');r=row(d,'Line attenuation');check(r and r.down=='6.4' and r.up=='1.0')
-- Consumed unsupported SATN fields must not reappear as generic rows.
for _,g in ipairs(d.groups)do for _,r in ipairs(g.rows)do check(not (r.label or ''):find('SignalAttn',1,true))end end
print('SIGNAL_ATTENUATION_'..count..'_CHECKS_PASSED')
