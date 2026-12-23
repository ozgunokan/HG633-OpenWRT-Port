-- USB mount policy. No format/fsck, autorun, NAND or network operations.
local M={}
function M.name(s) return type(s)=='string' and (s:match('^sd[a-z]+%d+$') or s:match('^sd[a-z]+$'))~=nil end
function M.usb(path) return type(path)=='string' and path:find('/usb%d+/')~=nil end
function M.mounts(text)
 local rows={};for line in (text or ''):gmatch('[^\n]+')do
  local d,p,t,o=line:match('^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)')
  if d then rows[#rows+1]={device=d,path=p:gsub('\\040',' '),type=t,options=o} end
 end;return rows
end
function M.scan(c,s)
 s.owned=s.owned or {};s.seen=s.seen or {};s.ejected=s.ejected or {};s.failed=s.failed or {}
 local devices=c.devices();local present={};local mounts=c.mounts();local bydev,bypath={},{}
 for _,r in ipairs(mounts)do bydev[r.device]=r;bypath[r.path]=r end
 local rows={}
 for _,d in ipairs(devices)do if M.name(d.name) and M.usb(d.physical) then present[d.name]=d end end
 for name,old in pairs(s.owned)do
  if not present[name] or present[name].id~=old.id then
   local r=bypath[old.path]
   if r and r.device=='/dev/'..name then
    -- The disk is gone, so a busy mount (swap, open share file) is only
    -- detached: otherwise the reinserted disk cannot use this path.
    if c.unmount(old.path) or (c.detach and c.detach(old.path)) then bypath[old.path]=nil;bydev[r.device]=nil;s.owned[name]=nil
    else rows[#rows+1]=name..' REMOVED_BUT_BUSY' end
   else s.owned[name]=nil end
  end
 end
 for name in pairs(s.seen)do if not present[name] then s.seen[name]=nil;s.ejected[name]=nil;s.failed[name]=nil end end
 for _,d in ipairs(devices)do if present[d.name] then
  local name=d.name;local r=bydev['/dev/'..name]
  if r then s.seen[name]=d.id;rows[#rows+1]=name..' MOUNTED '..r.path
  elseif s.seen[name]==d.id or s.ejected[name]==d.id then
   s.ejected[name]=d.id;s.owned[name]=nil;rows[#rows+1]=name..' EJECTED_UNTIL_REINSERT'
  elseif s.failed[name] and s.failed[name].id==d.id and c.now()-s.failed[name].time<30 then
   rows[#rows+1]=name..' RETRY_PENDING'
  else
   local path='/mnt/hg633-usb'
   if bypath[path] then path='/mnt/usb/'..name end
   local ok=false;local typ
   if not bypath[path] and c.point(path) and c.block(name) then
    for _,fs in ipairs(c.types())do
     if fs=='vfat' or fs=='ext3' or fs=='ext2' then
      if c.mount(name,path,fs) then ok=true;typ=fs;break end
     end
    end
   end
   if ok then
    s.owned[name]={id=d.id,path=path};s.seen[name]=d.id;s.failed[name]=nil
    r={device='/dev/'..name,path=path,type=typ};bypath[path]=r;bydev[r.device]=r
    rows[#rows+1]=name..' MOUNTED '..path
   else s.failed[name]={id=d.id,time=c.now()};rows[#rows+1]=name..' NOT_MOUNTED_CHECK_LOG' end
  end
 end end
 if #rows==0 then rows[1]='NO_USB_STORAGE' end
 return table.concat(rows,'\n')..'\n'
end
return M
