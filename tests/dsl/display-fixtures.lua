-- lua5.1 tests/dsl/display-fixtures.lua [path/to/hg633dsl.lua]
package.preload['nixio.fs']=function() return {} end
package.preload['nixio']=function() return {} end
package.preload['luci.sys']=function() return {} end
package.preload['luci.model.hg633upgradejson']=function() return {} end
package.preload['luci.hg633json']=function() return {encode=function() end} end
assert(loadfile(arg[1] or 'main/payload/usr/lib/lua/luci/model/hg633dsl.lua'))()
local m=package.loaded['luci.model.hg633dsl'];local count=0
local function check(ok) count=count+1;assert(ok,'case '..count) end
local function row(d,name)
 for _,g in ipairs(d.groups) do for _,r in ipairs(g.rows) do if r.label==name then return r end end end
 error(name)
end
local function report(state,mode,att,snr,seconds,total)
 return string.format('state: %s\nmode: %s\nDownstream current rate: 66522\nUpstream current rate: 15353\nDownstream attenuation: %s\nUpstream attenuation: 1\nDownstream SNR margin: %s\nUpstream SNR margin: 151\nSTStart: %s\nTotalStart: %s\n',state,mode,att,snr,seconds,total)
end
local function overview(text,stale)
 return m.overview_from_snapshot({available=true,ready=true,showtime=text:find('state: ShowTime',1,true)~=nil,stale=stale,reports={{command='get-dsl-status',text=text}}})
end
local text=report('ShowTime','Vdsl2_ANNEX_B',67,80,90061,90100)
local d=m.parse({status=text});local o=overview(text)
check(row(d,'SNR margin').down=='8.0');check(row(d,'SNR margin').up=='15.1')
check(row(d,'Line attenuation').down=='6.7');check(row(d,'Line attenuation').up=='0.1')
check(row(d,'SNR margin').unit=='dB');check(row(d,'Current sync rate').unit=='kbps')
check(o.downstream=='66522 kbps');check(o.upstream=='15353 kbps')
check(o.distance=='Approx. 168-201 m');check(o.sync_duration=='1d 01h 01m 01s')
check(overview(report('ShowTime','ADSL2+',100,80,0,35)).distance=='Approx. 700-800 m')
check(overview(report('ShowTime','Unknown',67,80,1,35)).distance=='Unavailable')
for _,state in ipairs({'Training','NoSignal','Disabled'}) do
 local t=report(state,'Vdsl2',67,80,100,135);local x=overview(t)
 check(x.downstream=='Unavailable' and x.distance=='Unavailable' and x.sync_duration=='Unavailable')
 check(row(m.parse({status=t}),'SNR margin').down=='Unavailable')
end
check(overview(text,true).sync_duration=='Unavailable')
check(overview(report('ShowTime','Vdsl2',1023,80,0,35)).distance=='Unavailable')
check(overview(report('ShowTime','Vdsl2',-1,80,0,35)).distance=='Unavailable')
check(overview(report('ShowTime','Vdsl2',0,80,0,35)).distance=='Unavailable')
check(overview(report('ShowTime','Vdsl2',67,80,36,35)).sync_duration=='Unavailable')
check(overview(report('ShowTime','Vdsl2',67,80,-1,35)).sync_duration=='Unavailable')
check(overview(report('ShowTime','Vdsl2',67,80,'unknown',35)).sync_duration=='Unavailable')
check(row(m.parse({status=report('ShowTime','Vdsl2',1023,-512,0,35)}),'SNR margin').down=='Unavailable')
check(row(m.parse({status=report('ShowTime','Vdsl2',1023,-10,0,35)}),'SNR margin').down=='-1.0')
print('DSL_DISPLAY_FIXTURES_OK '..count)
