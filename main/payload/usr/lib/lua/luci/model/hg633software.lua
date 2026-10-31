module('luci.model.hg633software',package.seeall)
local fs=require'nixio.fs'
local sys=require'luci.sys'
local json=require'luci.model.hg633upgradejson'
local upgrade=require'luci.model.hg633upgrade'
work='/tmp/hg633-software'
local function read(p)return fs.readfile(p) or '' end
local function q(s)return upgrade.q(s) end
local function write(p,s)upgrade.atomic(p,s)end
local function now()return upgrade.now()end
local function state(value)
 if value then write(work..'/state.json',json.encode(value)) end
 local ok,d=pcall(json.decode,read(work..'/state.json'));return ok and type(d)=='table' and d or {state='IDLE'}
end
local function keys(t,allowed)
 assert(type(t)=='table','Invalid feed metadata')
 for k in pairs(t)do assert(allowed[k],'Unexpected feed field')end
end
function validate(c)
 keys(c,{schema=true,generation=true,board=true,kernel=true,packages=true})
 assert(c.schema==1 and type(c.generation)=='number' and c.generation==math.floor(c.generation) and c.generation>=1 and c.generation<=2147483647,'Invalid feed generation')
 assert(c.board=='HG633-UBI-ROOT-V1' and type(c.kernel)=='string' and #c.kernel<1024,'Invalid compatibility identity')
 assert(type(c.packages)=='table' and #c.packages==1,'Unsupported package catalog')
 local p=c.packages[1];keys(p,{id=true,name=true,version=true,filename=true,bytes=true,sha256=true,description=true})
 assert(p.id=='hg633-applications' and p.name=='HG633 applications','Unsupported package')
 assert(type(p.version)=='string' and p.version:match('^hg633%-apps%-%x%x%x%x%x%x%x%x%x%x%x%x$'),'Invalid package version')
 assert(p.filename==p.version..'.hgu','Invalid package filename')
 assert(type(p.bytes)=='number' and p.bytes==math.floor(p.bytes) and p.bytes>=12 and p.bytes<=8650764,'Invalid package size')
 assert(type(p.sha256)=='string' and #p.sha256==64 and p.sha256:match('^[0-9a-f]+$'),'Invalid package checksum')
 assert(type(p.description)=='string' and #p.description<=256,'Invalid description')
 for k in pairs(c.packages)do assert(k==1,'Invalid package array')end
 return c
end
local function catalog()
 local ok,c=pcall(function()return validate(json.decode(read(work..'/catalog.json')))end)
 return ok and c or nil
end
local function recover()
 if not fs.access(work..'/lock') then return end
 local pid=read(work..'/lock/pid'):match('^(%d+)$');local s=state()
 if pid and read('/proc/'..pid..'/cmdline'):find('/usr/sbin/hg633-software',1,true) then return end
 if not pid and now()-(tonumber(s.started) or now())<30 then return end
 if read(work..'/global-owned')~='' and not fs.access(upgrade.pending()) then upgrade.release_lock()end
 fs.unlink(work..'/global-owned');fs.unlink(work..'/lock/pid');fs.rmdir(work..'/lock')
 state({state='FAILED',error='Previous package operation stopped; retry the operation.'})
end
function status()
 recover()
 local s=state();local c=catalog();local u=upgrade.status();local ident=upgrade.identity()
 if s.state=='PREPARED' and u.state~='PREPARED' then s=state({state='READY',checked=s.checked or 0})end
 return {state=s.state,error=s.error,checked=s.checked or 0,catalog=c,compatible=c and c.board==ident.board and c.kernel==ident.kernel or false,
 installed=u.installed_release=='Initial installation' and 'Locally maintained build' or u.installed_release,update=u,
 repository='https://github.com/ozgunokan/HG633-Packages',signed=c~=nil,scope='HG633 application bundle; settings and RF calibration preserved.'}
end
function queue(mode,owner)
 assert(mode=='check' or mode=='prepare','Unsupported software action')
 upgrade.mkdir(work);recover()
 if not fs.mkdir(work..'/lock',700) then error('Another package operation is running')end
 local ok,err=pcall(function()
  write(work..'/owner',owner or '')
  state({state=mode=='check' and 'CHECKING' or 'DOWNLOADING',started=now()})
  assert(sys.call('lua /usr/sbin/hg633-software '..mode..' >'..q(work..'/worker.log')..' 2>&1 </dev/null &')==0,'Could not start package worker')
 end)
 if not ok then fs.rmdir(work..'/lock');error(err)end
 return {accepted=true}
end
function run(mode)
 local id=sys.uniqueid(16);local temp=work..'/download-'..id;local locked=false
 local ok,err=pcall(function()
  assert(mode=='check' or mode=='prepare','Unsupported worker')
  write(work..'/lock/pid',tostring(require'nixio'.getpid()))
  if mode=='check' then
   assert(sys.call('/usr/sbin/hg633-software-fetch catalog '..q(temp)..' >'..q(work..'/fetch.log')..' 2>&1')==0,'Could not fetch a verified catalog. Check Internet access and router time.')
   local c=validate(json.decode(read(temp)))
   local highest=tonumber(read('/etc/hg633/software-generation')) or 0
   assert(c.generation>=highest,'Older catalog rejected')
   write('/etc/hg633/software-generation',tostring(c.generation))
   assert(fs.rename(temp,work..'/catalog.json'))
   state({state='READY',checked=os.time()})
  else
   local c=assert(catalog(),'Check for updates first');local ident=upgrade.identity()
   assert(c.board==ident.board and c.kernel==ident.kernel,'This package does not match the running kernel')
   assert(fs.mkdir('/tmp/hg633-network-change.lock',700),'Another settings/update operation is running');locked=true;write(work..'/global-owned',id)
   local u=upgrade.status();assert(u.state=='IDLE' or u.state=='COMMITTED' or u.state=='ROLLED_BACK','Finish the existing update first')
   local p=c.packages[1]
   assert(sys.call('/usr/sbin/hg633-software-fetch package '..q(p.filename)..' '..q(p.sha256)..' '..q(tostring(p.bytes))..' '..q(temp)..' >'..q(work..'/fetch.log')..' 2>&1')==0,'Package download or checksum verification failed')
   local result=upgrade.prepare(temp,p.sha256)
   write(upgrade.pending()..'/owner',read(work..'/owner'));locked=false -- Existing updater owns its global lock until cancel/apply.
   state({state='PREPARED',release=result.release})
  end
 end)
 fs.unlink(temp)
 if locked then upgrade.release_lock()end
 if not ok then state({state='FAILED',error=tostring(err):sub(1,256)})end
 fs.unlink(work..'/global-owned');fs.unlink(work..'/lock/pid');fs.rmdir(work..'/lock')
 return ok,err
end
