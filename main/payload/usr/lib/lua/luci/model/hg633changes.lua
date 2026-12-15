module('luci.model.hg633changes',package.seeall)
local fs=require 'nixio.fs'
local nx=require 'nixio'
local codec=require 'luci.model.hg633jsonlib'
local function now() return tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d.]+')) or 0 end
root='/tmp/hg633-pending-changes'
order={'system','time','theme','sqm','zapret','doh','firewall','offload','admin','wan','snr','wifi','lan'}
labels={admin='SSH access',system='System identity',time='Time zone and NTP',theme='Theme',sqm='SQM QoS',zapret='Zapret',doh='DNS over HTTPS',firewall='Firewall rules',offload='Acceleration policy',wan='WAN / WAN6',snr='DSL training margin',wifi='Wi-Fi',lan='LAN and DHCP'}
local function mkdir() if not fs.access(root) then assert(fs.mkdir(root,700),'Cannot create pending directory') end;assert(fs.chmod(root,700)) end
local function atomic(path,data)
 local f=assert(nx.open(path..'.new','w',600));assert(f:writeall(data));assert(f:sync());f:close();assert(fs.rename(path..'.new',path))
end
local function locked(fn)
 mkdir();assert(fs.mkdir(root..'/edit.lock',700),'Pending settings are busy; retry shortly')
 local ok,a,b=pcall(fn);fs.rmdir(root..'/edit.lock');if not ok then error(a) end;return a,b
end
function read(kind)
 assert(labels[kind],'Unknown settings section')
 local text=fs.readfile(root..'/'..kind..'.json');if not text then return nil end
 local data=codec.decode(text);assert(type(data)=='table' and data.kind==kind,'Invalid pending record');return data
end
local function differences(a,b,path,out)
 for k,v in pairs(a) do
  local key=path=='' and tostring(k) or path..'.'..tostring(k)
  if type(v)=='table' and type(b[k])=='table' then differences(v,b[k],key,out)
  elseif type(v)=='table' or type(b[k])=='table' or tostring(v)~=tostring(b[k]) then out[#out+1]=key end
 end
 for k in pairs(b) do if a[k]==nil then out[#out+1]=(path=='' and '' or path..'.')..tostring(k) end end
end
function store(kind,fields,cfg,active)
 assert(labels[kind] and type(fields)=='table' and type(cfg)=='table')
 local clean={};local count,total=0,0
 for k,v in pairs(fields) do
  if k~='token' and k~='save_only' then
   assert(type(k)=='string' and k:match('^[%w_]+$') and type(v)=='string','Invalid settings field')
   count=count+1;total=total+#k+#v;assert(count<=1024 and #v<=131072 and total<=360448,'Pending settings too large');clean[k]=v
  end
 end
 local diff={};differences(cfg,active or {},'',diff);table.sort(diff)
 return locked(function()
  assert(not fs.access(root..'/apply.lock'),'An apply is running; wait for it to finish')
  if #diff==0 then fs.unlink(root..'/'..kind..'.json');return {saved=true,changed=false,kind=kind} end
  local version=require('luci.sys').uniqueid(16)
  atomic(root..'/'..kind..'.json',codec.encode({kind=kind,version=version,fields=clean,config=cfg,changed=diff}))
  return {saved=true,changed=true,kind=kind,version=version}
 end)
end
function capture(kind,cfg,active)
 if require('luci.http').formvalue('save_only')~='1' then return false end
 local http=require 'luci.http';local ok,result=pcall(store,kind,http.formvalue(),cfg,active)
 if not ok then http.status(409);result={error='Could not save pending changes: '..tostring(result)} end
 http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.hg633json').encode(result));return true
end
function config(kind,current) local d=read(kind);return d and d.config or current end
-- An apply whose page went away: untouched for 2 minutes and no network,
-- Wi-Fi (also a DFS radar check) or SNR operation is still running.
local function stale()
 return now()-(tonumber(fs.readfile(root..'/touched')) or 0)>120 and not fs.access('/tmp/hg633-network-change.lock') and not fs.access('/tmp/hg633-snr-operation') and not fs.access('/tmp/hg633-snr-web/lock')
end
function list()
 local out={};for _,kind in ipairs(order) do local d=read(kind);if d then out[#out+1]={kind=kind,label=labels[kind],version=d.version,changed=d.changed} end end
 return {items=out,count=#out,applying=fs.access(root..'/apply.lock') and not stale() or false}
end
function begin(owner)
 return locked(function()
  if fs.access(root..'/apply.lock') then
   assert(stale(),'An apply is already running; keep its window open or retry after recovery')
  else assert(fs.mkdir(root..'/apply.lock',700)) end
  atomic(root..'/owner',owner);atomic(root..'/touched',tostring(now()))
  return list()
 end)
end
function owned(owner) return fs.access(root..'/apply.lock') and fs.readfile(root..'/owner')==owner end
function acknowledge(kind,version,owner)
 return locked(function()
  assert(owned(owner),'No owned apply is running');local d=read(kind)
  assert(d and d.version==version,'Pending settings changed; not discarding them')
  assert(fs.unlink(root..'/'..kind..'.json'));atomic(root..'/touched',tostring(now()));return true
 end)
end
function finish(owner) assert(owned(owner),'No owned apply is running');fs.unlink(root..'/owner');fs.unlink(root..'/touched');assert(fs.rmdir(root..'/apply.lock'));return list() end
function discard(kind)
 return locked(function()
  if fs.access(root..'/apply.lock') then
   assert(stale(),'Cannot discard during apply')
   fs.unlink(root..'/owner');fs.unlink(root..'/touched');fs.rmdir(root..'/apply.lock')
  end
  if kind=='all' then for _,k in ipairs(order) do fs.unlink(root..'/'..k..'.json') end else assert(labels[kind]);fs.unlink(root..'/'..kind..'.json') end
  return list()
 end)
end
