-- Restore base package metadata lost when the legacy architecture was omitted.
local fs=require'nixio.fs'
local app=require'luci.model.hg633upgrade'
local base=require'luci.model.hg633opkgbase'
local M={}
local ready=false
local function status_before_description(text)
 local records={}
 for record in (text:gsub('\r\n','\n'):gsub('%s*$','')..'\n\n'):gmatch('(.-)\n\n')do
  local name,rest=record:match('^(Package: [^\n]+)\n(.*)$')
  local value=('\n'..record):match('\nStatus: ([^\n]+)')
  if name and value then
   rest=rest:gsub('^Status:[^\n]*\n?',''):gsub('\nStatus:[^\n]*','')
   record=name..'\nStatus: '..value..'\n'..rest
  end
  if record~=''then records[#records+1]=record end
 end
 return table.concat(records,'\n\n')..'\n\n'
end

function M.repair(root)
 root=root or ''
 assert(root==''or root:match('^/tmp/hg633%-inventory%-test[.%-][%w_.%-]+$'),'Invalid inventory test root')
 local function path(name)return root..name end
 local work=path('/tmp/hg633-opkg')
 app.mkdir(work)
 if not fs.mkdir(work..'/lock',700)then return false end
 local ok,result=pcall(function()
  local config=assert(fs.readfile(path('/etc/opkg.conf')),'opkg configuration missing')
  assert(#config<=32768,'opkg configuration too large')
  if not ('\n'..config):match('\n%s*arch%s+kirkwood%s+%d+')then
   config=config:gsub('%s*$','')..'\narch kirkwood 5\n';app.atomic(path('/etc/opkg.conf'),config,420)
  end
  -- opkg reads /var/opkg-lists/<name> only for a configured source. Without
  -- it LuCI Software showed installed packages only: no add-ons, no updates.
  -- The list itself is written by hg633opkg.update after the signature check.
  if not ('\n'..config):match('\n%s*src/?g?z?%s+hg633%s')then
   config=config:gsub('%s*$','')..'\nsrc hg633 https://github.com/ozgunokan/HG633-Packages\n';app.atomic(path('/etc/opkg.conf'),config,420)
  end
  local status=assert(fs.readfile(path('/usr/lib/opkg/status')),'opkg status missing')
  assert(#status<=1048576,'opkg status too large')
  local original_status=status
  status=status_before_description(status)
  local present={}
  for name in ('\n'..status):gmatch('\nPackage: ([^\r\n]+)')do present[name]=true end
  local added={}
  for _,record in ipairs(base)do
   local prefix=path('/usr/lib/opkg/info/'..record.package)
   -- Removed packages lose these markers. Never overwrite an existing record.
   if not present[record.package]and fs.access(prefix..'.list')and not fs.readlink(prefix..'.control')then
    local control=fs.readfile(prefix..'.control')
    if control and #control<=16384 then
     local fields={}
     for key,value in ('\n'..control):gmatch('\n([%w-]+): ([^\r\n]*)')do fields[key]=value end
     if fields.Package==record.package and fields.Version==record.version and fields.Architecture==record.architecture then
      control=control:gsub('\r\n','\n'):gsub('\nStatus:[^\n]*',''):gsub('%s*$','')
      added[#added+1]=status_before_description(control..'\nStatus: '..record.status):gsub('%s*$','')
     end
    end
   end
  end
  if #added>0 then
   app.atomic(path('/usr/lib/opkg/status'),status:gsub('%s*$','')..'\n\n'..table.concat(added,'\n\n')..'\n\n',420)
  elseif status~=original_status then
   app.atomic(path('/usr/lib/opkg/status'),status,420)
  end
  return #added
 end)
 fs.rmdir(work..'/lock')
 assert(ok,result)
 return result
end

function M.ensure()
 if not ready then ready=M.repair()~=false end
end
return M
