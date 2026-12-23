module('luci.model.hg633dsl',package.seeall)
local fs=require 'nixio.fs'
local nx=require 'nixio'
local sys=require 'luci.sys'
local json=require 'luci.model.hg633jsonlib'
local encode=require('luci.hg633json').encode
runtime='/tmp/hg633-dsl-status'
-- DSL runtime in RAM, created by usr/share/hg633-dsl-runtime/prepare.sh when
-- the line starts. Historical names (the USB field-test kit became the DSL
-- runtime): these are NOT test folders and must never be deleted. The
-- names stay because prepare.sh and exec.sh are outside what the online
-- firmware update may replace, so renaming would split the fleet.
stock_dir='/tmp/hg633-dsl-test/stock'   -- vendor tricmd/triboot/xtmcmd, libs, DSP image
helper_dir='/tmp/hg633-dsl-field'       -- hi_cli, read-secret, dsl-netprobe, CA bundle
local NOTE=[[This file is created by the firmware (usr/share/hg633-dsl-runtime/prepare.sh)
every time the DSL line is started. It is NOT a test folder and must not be
deleted: the DSL page, SNR changes, DSL queries and the DSL LED use these
vendor tools from RAM. The name is historical (DSL support began as a USB
field-test kit). The line itself keeps running without it, but DSL status and
SNR stop working until the next reboot or until prepare.sh runs again.
]]
-- Put a README into both runtime folders so nobody mistakes them for leftovers.
function label_runtime()
 for _,d in ipairs({'/tmp/hg633-dsl-test',helper_dir}) do
  if fs.stat(d,'type')=='dir' and not fs.access(d..'/README') then
   if fs.writefile(d..'/README.new',NOTE) then fs.rename(d..'/README.new',d..'/README') end
  end
 end
end
local function read(p) return fs.readfile(p) or '' end
local function trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
local function up() return tonumber(read('/proc/uptime'):match('^[%d%.]+')) or 0 end
function loaded()
 return fs.access('/sys/module/ipcdrv') and fs.access('/sys/module/tri_ctl') and fs.access('/dev/ipcdrv') and
  (fs.access('/usr/libexec/hg633-dsl/tricmd') or fs.access(stock_dir..'/bin/tricmd')) or false
end
-- These are read APIs, not the stock reset/clear/configuration commands.
queries={
 {'status','get-dsl-status','Line status'}, {'version','version','Firmware and DSP'},
 {'profile','get-profile','Active profile'}, {'totals','get-dsl-stats','Cumulative DSL counters'},
 {'showtime','get-dsl-stats-sht','Showtime counters'}, {'layer2','get-layer2-mode','Layer 2 mode'},
 {'bitswap','get-bitswap','Bit swap'}, {'sra','get-sra','Seamless rate adaptation'},
 {'pm','get-pm','Power management'}, {'sos_ds','get-sos ds','Downstream SOS'},
 {'sos_us','get-sos us','Upstream SOS'}, {'ptm','get-ptm-stats','PTM counters'},
 {'atm','get-atm-total-stats','ATM counters'}, {'hardware','get-dfe-info','DSL processor'},
 {'ethernet','eth-status','DSL internal Ethernet'}, {'resources','resource-info','DSL processor resources'},
 {'psd','get-psd','PSD state'}, {'atm_bond','get-atm-bond','ATM bonding'},
 {'ptm_bond','get-ptm-bond','PTM bonding'}, {'supported','print-l2mode','Supported transport modes'},
 {'tone_a','get-hs-tone A43','A43 handshake tone'}, {'tone_b','get-hs-tone B43','B43 handshake tone'},
 {'tone_v','get-hs-tone V43','V43 handshake tone'}
}
for i=0,7 do
 queries[#queries+1]={'conn'..i,'get-conn '..i,'Connection '..i}
 queries[#queries+1]={'atmch'..i,'get-atm-ch-stats '..i,'ATM channel '..i}
end
local function fields(text)
 local out={};local keys={}
 for line in (text or ''):gmatch('[^\r\n]+') do
  local key,value=line:match('^%s*([^:=]+)%s*[:=]%s*(.-)%s*$')
  if key then key=trim(key);out[key]=value;keys[#keys+1]=key end
 end
 return out,keys
end
-- The DSL processor clears its ShowTime counters (CRC, FEC, ES, ...) every
-- 86400 s of sync (seen on a live VDSL2 line: STStart crossed 345600 and the
-- counters fell to 0 with no resync). Add each drop back while STStart keeps
-- growing so the page shows counts since the start of the sync. A lower
-- STStart is a new sync and starts again from zero. "Partial" means a reset
-- passed while the last reading was older than 15 minutes, or the first
-- reading came after the first day of the sync. Pure: state in, state out.
-- hist keeps the CRC sums about every 30 minutes for the last-24-hours row:
-- {seconds of sync, downstream sum, upstream sum}, oldest first.
function fold_showtime(state,status,text)
 local f=fields(status);local st=tonumber(f.STStart)
 if (f.state or ''):lower()~='showtime' or not st or st<0 or type(text)~='string' then return text,nil end
 local old=type(state)=='table' and state or {}
 local same=tonumber(old.st) and st>=old.st and type(old.last)=='table' and type(old.off)=='table'
 local new={st=st,last={},off={}}
 if same then
  new.complete=old.complete
  local day=math.floor(st/86400)
  if day>math.floor(old.st/86400) and day*86400-old.st>900 then new.complete=false end
 else new.complete=st<86400 end
 local out={}
 for line in text:gmatch('[^\r\n]+') do
  local pre,key,sep,val=line:match('^(%s*)([^:=]-)(%s*[:=]%s*)(%-?%d+)%s*$')
  if key and key:match('Errors$') then
   local raw=tonumber(val);if raw<0 then raw=raw+4294967296 end
   local off=same and tonumber(old.off[key]) or 0
   local last=same and tonumber(old.last[key])
   if last and raw<last then off=off+last end
   new.last[key]=raw;new.off[key]=off
   line=pre..key..sep..string.format('%.0f',raw+off)
  end
  out[#out+1]=line
 end
 out[#out+1]='SinceSync: '..(new.complete and 'Complete' or 'Partial')
 local function sum(key) return (new.last[key] or 0)+(new.off[key] or 0) end
 local ds,us=sum('DSCrcErrors'),sum('USCrcErrors')
 -- A sync that is counted from its start begins with a zero sample.
 new.hist={};if not same and new.complete then new.hist[1]={0,0,0} end
 if same then for _,h in ipairs(type(old.hist)=='table' and old.hist or {}) do
  if h[1]<=st and h[1]>=st-90000 then new.hist[#new.hist+1]=h end
 end end
 local base
 for _,h in ipairs(new.hist) do
  if not base or math.abs(st-86400-h[1])<math.abs(st-86400-base[1]) then base=h end
 end
 if base and st-base[1]>=600 then
  out[#out+1]=string.format('RecentSeconds: %.0f',st-base[1])
  out[#out+1]=string.format('RecentDSCrc: %.0f',math.max(0,ds-base[2]))
  out[#out+1]=string.format('RecentUSCrc: %.0f',math.max(0,us-base[3]))
 end
 local newest=new.hist[#new.hist]
 if not newest or st-newest[1]>=1800 then new.hist[#new.hist+1]={st,ds,us} end
 return table.concat(out,'\n')..'\n',new
end
local function save_fold(state)
 local l={}
 if state then
  l[1]='st '..string.format('%.0f',state.st);l[2]='complete '..(state.complete and 1 or 0);l[3]='up '..string.format('%.0f',up())
  for k,v in pairs(state.last) do l[#l+1]='last '..string.format('%.0f',v)..' '..k end
  for k,v in pairs(state.off) do l[#l+1]='off '..string.format('%.0f',v)..' '..k end
  for _,h in ipairs(state.hist or {}) do l[#l+1]=string.format('hist %.0f %.0f %.0f',h[1],h[2],h[3]) end
 end
 fs.writefile(runtime..'/showtime.state.new',table.concat(l,'\n')..'\n')
 fs.rename(runtime..'/showtime.state.new',runtime..'/showtime.state')
end
local function load_fold()
 local t=fs.readfile(runtime..'/showtime.state');if not t then return nil end
 local s={last={},off={},hist={}}
 for line in t:gmatch('[^\n]+') do
  local a,b,c=line:match('^(%S+) (%S+) ?(.*)$')
  if a=='st' then s.st=tonumber(b) elseif a=='up' then s.up=tonumber(b) elseif a=='complete' then s.complete=b=='1'
  elseif (a=='last' or a=='off') and c~='' then s[a][c]=tonumber(b)
  elseif a=='hist' then
   local d,u=c:match('^(%d+) (%d+)$');if tonumber(b) and d then s.hist[#s.hist+1]={tonumber(b),tonumber(d),tonumber(u)} end
  end
 end
 return s.st and s or nil
end
function usable_report(text)
 return type(text)=='string' and #trim(text)>0 and not text:find('Error!!',1,true) and
  not text:find('DSL_QUERY_',1,true) and not text:find('Usage:',1,true) and
  not text:find("can't ",1,true) and not text:find('Killed',1,true)
end
-- Public pure transformation: also used to test no-line/stale/ShowTime fixtures.
function parse(reports)
 local f=fields(reports.status);local state=f.state or 'Unavailable'
 local sync=state:lower()=='showtime'
 local d={line_state=state,showtime=sync,groups={},reports={},units_verified=false}
 local used={};local function use(id,k) used[id..'\0'..k]=true end
 local function get(id,k) local v=fields(reports[id]);return v[k] end
 local function clean(v,line)
  if v==nil or v=='' or v:lower()=='unknown' or v:lower()=='unknow' then return 'Unavailable' end
  if line and (not sync or v=='-512' or v=='1023' or v=='32767' or v=='65535' or v=='4294967295') then return 'Unavailable' end
  return v
 end
 -- Vendor tools print 32-bit counters as signed ints; show them unsigned.
 local function counter(id,v)
  if id~='status' and type(v)=='string' and v:match('^%-%d+$') then local n=tonumber(v);if n and n<0 and n>=-2147483648 then return string.format('%.0f',n+4294967296) end end
  return v
 end
 -- SNRMpb: per-band 16-bit values printed /10, unit 1/256 dB (upstream bands
 -- wrap negative). Decoded bands match the overall SNR margin. Near-zero
 -- entries are bands not used by the profile.
 local function bands(v)
  if type(v)~='string' or v=='Unavailable' then return v end
  local out={}
  for t in v:gmatch('%S+') do local x=tonumber(t)
   if not x then return v end
   local raw=math.floor(x*10+0.5);if raw<0 then raw=raw+65536 end
   local db=raw/2560;out[#out+1]=db<0.5 and '-' or string.format('%.1f',db)
  end
  return table.concat(out,' / ')
 end
 local function group(title,description)
  local g={title=title,description=description,rows={}};d.groups[#d.groups+1]=g;return g
 end
 local function row(g,label,id,key,important,line,unit)
  use(id,key);g.rows[#g.rows+1]={label=label,value=counter(id,clean(get(id,key),line)),important=important or false,unit=unit or '',source=id..': '..key}
 end
 local function pair(g,label,id,ds,us,important,line,unit,optional)
  local function display(key)
   local v=clean(get(id,key),line);local n=tonumber(v)
   if optional and (not n or n~=n or n<0 or n>=1023) then return 'Unavailable' end
   if unit=='dB' then return n and string.format('%.1f',n/10) or 'Unavailable' end
   if unit=='band dB' then return bands(v) end
   return counter(id,v)
  end
  use(id,ds);use(id,us);local down,up=display(ds),display(us)
  if optional and down=='Unavailable' and up=='Unavailable' then return end
  g.rows[#g.rows+1]={label=label,down=down,up=up,important=important or false,unit=unit=='band dB' and 'dB' or unit or '',source=id..': '..ds..' / '..us}
 end
 local g=group('1. Connection and line quality','Downstream is DSLAM to router; upstream is router to DSLAM. Physical readings require ShowTime.')
 row(g,'DSL line state','status','state',true)
 row(g,'DSL modulation and annex','status','mode',true,true)
 pair(g,'Current sync rate','status','Downstream current rate','Upstream current rate',true,true,'kbps')
 pair(g,'Attainable rate','status','Downstream max rate','Upstream max rate',true,true,'kbps')
 pair(g,'SNR margin','status','Downstream SNR margin','Upstream SNR margin',true,true,'dB')
 pair(g,'Line attenuation','status','Downstream attenuation','Upstream attenuation',true,true,'dB')
 pair(g,'Signal attenuation','status','Downstream SignalAttn','Upstream SignalAttn',false,true,'dB',true)
 pair(g,'Transmit power','status','Downstream power','Upstream power',false,true,'vendor raw')
 row(g,'Data path','status','data path',false,true)
 row(g,'DSL power state','status','power state')
 g=group('2. Errors and stability','The DSL processor clears the ShowTime counters every 24 hours of sync; the router adds them up, so CRC and FEC count from the start of the sync. Counters are cumulative or last-ShowTime data. A total alone does not give an error rate. With no line, zero does not prove a healthy circuit.')
 local errors=g
 pair(g,'CRC errors (since sync)','showtime','DSCrcErrors','USCrcErrors',true,false,'errors')
 local span=tonumber(get('showtime','RecentSeconds'))
 for _,k in ipairs({'RecentSeconds','RecentDSCrc','RecentUSCrc'}) do use('showtime',k) end
 if span and span>=600 then
  local down,up=tonumber(get('showtime','RecentDSCrc')) or 0,tonumber(get('showtime','RecentUSCrc')) or 0
  local period=span>=5400 and string.format('%.0f hours',span/3600) or string.format('%.0f minutes',span/60)
  g.rows[#g.rows+1]={label='CRC errors (last '..period..')',down=string.format('%.0f',down),up=string.format('%.0f',up),important=true,unit='errors',source='showtime: Recent'}
  g.rows[#g.rows+1]={label='CRC errors per hour (last '..period..')',down=string.format('%.1f',down*3600/span),up=string.format('%.1f',up*3600/span),important=false,unit='errors/hour',source='showtime: Recent'}
 end
 row(g,'Since-sync count','showtime','SinceSync')
 pair(g,'Errored seconds (ES)','totals','DSTotalES','USTotalES',true,false,'seconds')
 pair(g,'Severely errored seconds (SES)','totals','DSTotalSES','USTotalSES',true,false,'seconds')
 -- Vendor UAS retention epoch is unqualified; retain only in the raw report.
 use('totals','DSTotalUAS');use('totals','USTotalUAS')
 pair(g,'FEC corrections (since sync)','showtime','DSFecErrors','USFecErrors',false,false,'corrections')
 pair(g,'Correctable RS words','totals','DSRSCorrectable','USRSCorrectable',false,false,'words')
 pair(g,'Uncorrectable RS words','totals','DSRSUnCorrectable','USRSUnCorrectable',true,false,'words')
 pair(g,'HEC errors','totals','DSHECErrors','USHECErrors',false,false,'errors')
 row(g,'Initialization timeouts','totals','InitTimeoutErrors',true,false,'errors')
 row(g,'TotalStart (vendor counter)','status','TotalStart')
 row(g,'STStart (vendor counter)','status','STStart')
 g=group('3. Protection, bands and peer identity','Configuration readback is not evidence that a feature is negotiated on a live line.')
 local protection=g
 pair(g,'Trellis','status','Downstream Trellis','Upstream Trellis',false,true)
 pair(g,'Line coding','status','Downstream line coding','Upstream line coding',false,true)
 pair(g,'Actual SNR mode','status','Downstream Actual SNRMode','Upstream Actual SNRMode',false,true)
 pair(g,'SNR margin per band','status','Downstream SNRMpb','Upstream SNRMpb',false,true,'band dB')
 row(g,'Local vendor ID','status','AturVendor');row(g,'Local country code','status','AturCountry')
 row(g,'Remote DSLAM vendor ID','status','AtucVendor',false,true);row(g,'Remote country code','status','AtucCountry',false,true)
 local traffic=group('4. PTM, ATM and internal Ethernet','Transport counters come from the DSL processor. They do not represent your separate Ethernet WAN.')
 local hardware=group('5. DSL firmware and processor','Firmware, hardware and resource readback from the DSL processor.')
 local channels=group('6. Connection and ATM channel details','Readback of all eight connection slots and ATM channels. An empty slot is not an active service.')
 -- Preserve every additional reported field and all queried scalar outputs.
 -- New firmware fields automatically appear here without being silently dropped.
 for _,q in ipairs(queries) do
  local id,cmd,title=q[1],q[2],q[3];local text=reports[id]
  if text then
   local valid=usable_report(text);d.reports[#d.reports+1]={title=title,command=cmd,text=text,supported=valid}
   local map,order=fields(valid and text or '')
   local extras={};for _,key in ipairs(order) do if not used[id..'\0'..key] then extras[#extras+1]=key end end
   if #extras>0 or #order==0 then
    local x=(id:match('^conn') or id:match('^atmch')) and channels or (id=='ptm' or id=='atm' or id=='ethernet') and traffic or (id=='version' or id=='hardware' or id=='resources') and hardware or (id=='totals' or id=='showtime') and errors or protection
    if not valid then x.rows[#x.rows+1]={label=title,value='Unavailable or unsupported',important=false,unit=''}
    elseif #order==0 then x.rows[#x.rows+1]={label=title,value=clean(trim(text),(id=='profile')),important=false,unit=''}
    else
     for _,key in ipairs(extras) do row(x,title..' / '..key,id,key,false,id=='status') end
    end
   end
  end
 end
 -- Keep every section in importance order, retaining original order within rank.
 for i,x in ipairs(d.groups) do x.order=i end
 table.sort(d.groups,function(a,b) local x=tonumber(a.title:sub(1,1)) or 9;local y=tonumber(b.title:sub(1,1)) or 9;return x==y and a.order<b.order or x<y end)
 return d
end
local function acquire()
 if not fs.access(runtime) then fs.mkdir(runtime,700) end
 if fs.mkdir(runtime..'/lock',700) then fs.writefile(runtime..'/lock/pid',tostring(nx.getpid()));return true end
 local pid=read(runtime..'/lock/pid'):match('^(%d+)$')
 if pid and not fs.access('/proc/'..pid) then fs.unlink(runtime..'/lock/pid');fs.rmdir(runtime..'/lock') end
 return false
end
function collect()
 if not loaded() or not acquire() then return false end
 pcall(label_runtime)
 local ok,err=pcall(function()
  local start=up();local reports={};local failures=0;local published=false
  local function publish()
   local d=parse(reports);d.available=true;d.ready=true;d.uptime=start;d.collected=os.time()
   local o=overview_from_snapshot(d);o.boot=trim(read('/proc/sys/kernel/random/boot_id'));o.uptime=start
   assert(fs.writefile(runtime..'/overview.json.new',encode(o)))
   assert(fs.rename(runtime..'/overview.json.new',runtime..'/overview.json'));published=true
  end
  local ready=sys.exec('/usr/sbin/hg633-dsl-query is-dev-ready 2>&1')
  if ready:match('Yes:%s*0') then
   for _,q in ipairs(queries) do
    if up()-start>20 or failures>=2 then break end
    local text=sys.exec('/usr/sbin/hg633-dsl-query '..q[2]..' 2>&1'):sub(1,16384)
    if q[1]=='showtime' and usable_report(text) then
     local ok,t,st=pcall(fold_showtime,load_fold(),reports.status,text)
     if ok then text=t;pcall(save_fold,st) end
    end
    reports[q[1]]=text
    if q[1]=='profile' then publish() end
    if text:find('DSL_QUERY_TIMEOUT',1,true) or text:find('Wait receive response error',1,true) then failures=failures+1 else failures=0 end
   end
  end
  if not published then
   local d=parse(reports);d.available=true;d.ready=ready:match('Yes:%s*0')~=nil;d.uptime=start;d.collected=os.time()
   local o=overview_from_snapshot(d);o.boot=trim(read('/proc/sys/kernel/random/boot_id'));o.uptime=start
   assert(fs.writefile(runtime..'/overview.json.new',encode(o)));assert(fs.rename(runtime..'/overview.json.new',runtime..'/overview.json'))
  end
  local d=parse(reports);d.available=true;d.ready=ready:match('Yes:%s*0')~=nil;d.ready_report=ready
  d.collected=os.time();d.uptime=up();d.started=start;d.boot=trim(read('/proc/sys/kernel/random/boot_id'))
  local dest=runtime..'/snapshot.json';local temp=dest..'.new'
  assert(fs.writefile(temp,encode(d)));assert(fs.rename(temp,dest))
 end)
 fs.unlink(runtime..'/lock/pid');fs.rmdir(runtime..'/lock')
 if not ok then fs.writefile(runtime..'/error',tostring(err));return false end
 fs.unlink(runtime..'/error');return true
end
function snapshot()
 local available=loaded();local text=read(runtime..'/snapshot.json');local ok,d=pcall(json.decode,text)
 if not available or not ok or type(d)~='table' or d.boot~=trim(read('/proc/sys/kernel/random/boot_id')) or not d.uptime or d.uptime>up() then
  d=parse({});d.available=available;d.ready=false;d.collected=0;d.uptime=0
 end
 d.cache_age=math.max(0,up()-(d.uptime or 0));d.stale=(d.collected or 0)>0 and d.cache_age>45
 d.error=read(runtime..'/error'):sub(1,256)
 if available and (d.collected==0 or d.cache_age>15) then
  sys.call('/usr/sbin/hg633-dsl-status --collect >/dev/null 2>&1 </dev/null &')
 end
 d.refreshing=fs.access(runtime..'/lock') or (available and d.collected==0) or false
 if not available then d.line_state='Driver not loaded';d.showtime=false
 elseif not d.ready then d.line_state=d.collected==0 and 'Reading DSL processor' or 'Firmware not ready';d.showtime=false end
 return d
end
-- Compact dashboard view. STStart advances in seconds during ShowTime on the
-- qualified firmware. Distance is a user-requested attenuation heuristic, not a measurement.
function overview_from_snapshot(d)
 local reports=d.reports or {};local byid={}
 for _,r in ipairs(reports) do byid[r.command]=r.text end
 local status=fields(byid['get-dsl-status']);local version=fields(byid.version)
 local active=d.available==true and d.ready==true and d.showtime==true and not d.stale
 local function value(s)
  s=trim(s or '');if s=='' or s:lower()=='unknown' or s:lower()=='unknow' then return 'Unavailable' end;return s
 end
 local function rate(key)
  local n=tonumber(status[key]);return active and n and n>0 and n<4294967295 and string.format('%.0f kbps',n) or 'Unavailable'
 end
 local attenuation=tonumber(status['Downstream attenuation'])
 local mode=(status.mode or ''):lower();local low,high
 if mode:find('vdsl',1,true) then low,high=25,30
 elseif mode:find('adsl',1,true) or mode:find('g.dmt',1,true) or mode:find('g.lite',1,true) then low,high=70,80 end
 local distance='Unavailable'
 if active and low and attenuation and attenuation>0 and attenuation<1023 then
  distance=string.format('Approx. %.0f-%.0f m',attenuation/10*low,attenuation/10*high)
 end
 local seconds=tonumber(status.STStart);local total=tonumber(status.TotalStart)
 local duration='Unavailable'
 if active and seconds and total and seconds>=0 and seconds<=total and total<4294967295 then
  seconds=math.floor(seconds)
  duration=string.format('%dd %02dh %02dm %02ds',math.floor(seconds/86400),math.floor(seconds/3600)%24,math.floor(seconds/60)%60,seconds%60)
 end
 local peer=value(status.AtucVendor)
 if not active or peer=='00000000' or peer=='ffffffff' then peer='Unavailable'
 elseif peer:match('^%x%x%x%x%x%x%x%x$') then
  local ascii=peer:gsub('%x%x',function(h) local b=tonumber(h,16);return b>=32 and b<=126 and string.char(b) or '' end)
  if #ascii==4 then peer=ascii..' ('..peer..')' end
 end
 return {available=d.available==true,ready=d.ready==true,synchronized=active,stale=d.stale==true,
  state=d.line_state or 'Unavailable',firmware=value(version['Firmware version']),dsp=value(version['DSP version']),
  mode=active and value(status.mode) or 'Unavailable',profile=active and value(byid['get-profile']) or 'Unavailable',
  downstream=rate('Downstream current rate'),upstream=rate('Upstream current rate'),peer=peer,
  distance=distance,sync_duration=duration,rate_scale_verified=true,distance_estimated=true,
  collected=d.collected or 0,cache_age=d.cache_age or 0,refreshing=d.refreshing or false}
end
function overview()
 local now=up();local boot=trim(read('/proc/sys/kernel/random/boot_id'))
 local ok,o=pcall(json.decode,read(runtime..'/overview.json'))
 if not ok or type(o)~='table' or o.boot~=boot or type(o.uptime)~='number' or o.uptime>now or type(o.collected)~='number' then
  return overview_from_snapshot(snapshot())
 end
 o.cache_age=math.max(0,now-o.uptime);o.stale=o.cache_age>45
 local available=loaded();o.available=available
 if not available then o.state='Driver not loaded';o.ready=false;o.synchronized=false
 elseif o.stale then o.synchronized=false end
 if available and o.cache_age>15 then sys.call('/usr/sbin/hg633-dsl-status --collect >/dev/null 2>&1 </dev/null &') end
 o.refreshing=fs.access(runtime..'/lock') and true or false
 return o
end
