-- Maintenance-only: verified existing payload, normal opkg dry-run/install, no service restart.
-- Place the signed catalog.json/catalog.sig under /tmp/hg633-opkg-enrol first.
local fs=require'nixio.fs';local sys=require'luci.sys';local j=require'luci.model.hg633upgradejson';local u=require'luci.model.hg633upgrade';local m=require'luci.model.hg633opkg'
local base='/tmp/hg633-opkg-enrol';local q=u.q
assert(sys.call('/usr/sbin/hg633-software-fetch verify-catalog '..q(base..'/catalog.json')..' '..q(base..'/catalog.sig'))==0,'Catalog signature rejected')
local c=m.validate(j.decode(assert(fs.readfile(base..'/catalog.json'))));assert(c.generation>=(tonumber(fs.readfile('/etc/hg633/software-generation'))or 0))
local state=u.status().state;assert(state=='IDLE' or state=='COMMITTED' or state=='ROLLED_BACK','Active update')
assert(fs.mkdir('/tmp/hg633-network-change.lock',700),'Network operation active')
local owned=false
local ok,err=pcall(function()
 assert(fs.mkdir('/tmp/hg633-opkg/lock',700),'Package operation active');owned=true
 local disk=assert(fs.statvfs('/'));assert(disk.bavail*disk.frsize>8388608,'Insufficient root storage')
 local missing_ok={['usr/share/hg633-packages/core-abi']=true,['usr/share/hg633-packages/network-abi']=true}
 local checked=0;local downloads={}
 for _,p in ipairs(c.packages)do
  for _,f in ipairs(p.files)do
   if not fs.access('/'..f.path)then assert(missing_ok[f.path],'Missing live file: '..f.path)
   else assert(u.sha('/'..f.path)==f.sha256,'Live file differs: '..f.path)end
   checked=checked+1
  end
  local path=base..'/'..p.filename;fs.unlink(path)
  assert(sys.call('/usr/sbin/hg633-software-fetch package '..q(p.filename)..' '..q(p.sha256)..' '..q(tostring(p.bytes))..' '..q(path))==0,'Download failed: '..p.id)
  downloads[#downloads+1]=q(path)
 end
 print('MATCHING_LIVE_PAYLOAD_FILES='..checked);io.stdout:flush()
 local args=table.concat(downloads,' ')
 local before=assert(fs.readfile('/usr/lib/opkg/status'))
 assert(sys.call('opkg --force-overwrite --noaction install '..args..' >'..q(base..'/dry-run.log')..' 2>&1')==0,'opkg dry run failed')
 assert(fs.readfile('/usr/lib/opkg/status')==before,'Dry-run changed status')
 assert(sys.call('opkg --force-overwrite install '..args..' >'..q(base..'/install.log')..' 2>&1')==0,'opkg registration failed; inspect local log')
 local ipkg=require'luci.model.ipkg'
 for _,p in ipairs(c.packages)do
  local status=ipkg.status(p.id)[p.id];assert(status and status.Status.installed and status.Version==p.version,'Registry mismatch: '..p.id)
  for _,f in ipairs(p.files)do assert(u.sha('/'..f.path)==f.sha256,'Readback differs: '..f.path)end
 end
 u.atomic('/tmp/hg633-opkg/catalog.json',assert(fs.readfile(base..'/catalog.json')))
 u.atomic('/etc/hg633/software-generation',tostring(c.generation));fs.unlink('/tmp/luci-indexcache')
 for _,p in ipairs(c.packages)do fs.unlink(base..'/'..p.filename)end
 print('EIGHT_EXISTING_HG633_COMPONENTS_RECORDED_BY_REAL_OPKG_NO_SERVICE_RESTART')
end)
if owned then fs.rmdir('/tmp/hg633-opkg/lock')end;fs.rmdir('/tmp/hg633-network-change.lock')
assert(ok,err)
