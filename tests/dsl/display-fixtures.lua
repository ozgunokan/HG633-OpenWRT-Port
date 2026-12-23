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
-- ShowTime counters cleared every 86400 s of sync are added back.
local function sht(crc,fec) return 'DSCrcErrors: '..crc..'\nUSCrcErrors: 2\nDSFecErrors: '..fec..'\nUSFecErrors: 0\nDSESErrors: 3\n' end
local function fold(state,st,crc,fec) return m.fold_showtime(state,report('ShowTime','Vdsl2',67,80,st,st+70),sht(crc,fec)) end
local t,s=fold(nil,345300,155,1305)
check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='155');check(row(m.parse({showtime=t}),'Since-sync count').value=='Partial')
t,s=fold(s,345633,0,0);local r=m.parse({showtime=t})
check(row(r,'CRC errors (since sync)').down=='155');check(row(r,'FEC corrections (since sync)').down=='1305');check(row(r,'CRC errors (since sync)').up=='2')
t,s=fold(s,345937,4,10);check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='159')
t,s=fold(s,120,1,1);check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='1');check(row(m.parse({showtime=t}),'Since-sync count').value=='Complete')
t,s=fold(s,86300,50,60);t,s=fold(s,86500,3,4);check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='53');check(row(m.parse({showtime=t}),'Since-sync count').value=='Complete')
t,s=fold(s,90000,9,9);t,s=fold(s,173000,2,2);check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='61');check(row(m.parse({showtime=t}),'Since-sync count').value=='Partial')
check(m.fold_showtime(s,report('Training','Vdsl2',67,80,10,80),sht(1,1))==sht(1,1));check(select(2,m.fold_showtime(s,report('Training','Vdsl2',67,80,10,80),sht(1,1)))==nil)
t,s=fold(nil,100,-1,0);check(row(m.parse({showtime=t}),'CRC errors (since sync)').down=='4294967295')
-- CRC count of the last 24 hours, across a counter reset, with hourly readings.
local function at(id,want,up) local v=row(m.parse({showtime=t}),id);check(v and v.down==want and (not up or v.up==up)) end
s=nil;for h=0,30 do local d=math.floor(h/24);t,s=fold(s,h*3600+60,(h-d*24)*10,0) end
-- 10 per hour; the 230 errors read at hour 23 stay after the reset at hour 24.
at('CRC errors (since sync)','290');at('CRC errors (last 24 hours)','230','0');at('CRC errors per hour (last 24 hours)','9.6')
check(#s.hist<=27);local n=#s.hist;t,s=fold(s,30*3600+120,60,0);check(#s.hist==n-1)
t,s=fold(s,700,7,0);at('CRC errors (last 12 minutes)','7')
t,s=fold(s,300,1,0);check(not t:find('Recent'))
t,s=fold(nil,200000,500,0);check(not t:find('Recent'));t,s=fold(s,207200,520,0);at('CRC errors (last 2 hours)','20');at('CRC errors per hour (last 2 hours)','10.0')
s.hist=nil;t,s=fold(s,210000,530,0);check(not t:find('Recent') and #s.hist==1)
print('DSL_DISPLAY_FIXTURES_OK '..count)
