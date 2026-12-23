-- HG633 add-on hg633-usb-storage: shared helpers for the LuCI panel, the
-- LAN share CGI and the service script.
-- The firmware's USB watcher (/usr/sbin/hg633-usb) mounts volumes with
-- nodev,nosuid,noexec at /mnt/hg633-usb (first) and /mnt/usb/<device>. This
-- add-on never mounts, formats or executes anything from USB; it only reads
-- and writes files below those mount points and can unmount (eject) them.
module('luci.model.hg633usbstorage',package.seeall)
local fs=require'nixio.fs'

CFG='/etc/config/hg633-usb-storage'
RUN='/tmp/hg633-usb-storage'
MAIN='/mnt/hg633-usb'
PORT=8000
TMP_PREFIX='.hg633-upload-'
-- Optional swap file on the main volume (service script). Hidden from the
-- file manager and the share; name_ok refuses it.
SWAPNAME='.hg633-swap'
SWAPFILE=MAIN..'/'..SWAPNAME
SWAP_SIZES={['64']=true,['128']=true,['256']=true}

local function read(p) return fs.readfile(p) or '' end
-- File type without following symbolic links. nixio.fs.lstat on this
-- firmware follows links (it reports the target), so links are detected
-- with readlink first.
function kind(p)
 if fs.readlink(p) then return 'lnk' end
 local st=fs.lstat(p);return st and st.type or nil
end

-- Settings: own small UCI-format file, parsed without libuci.
local DEFAULTS={enabled='0',upload='0',password='1',folder='share',swap='0',swap_mb='128'}
function settings()
 local s={};for k,v in pairs(DEFAULTS) do s[k]=v end
 for k,v in read(CFG):gmatch("option%s+([%w_]+)%s+'([^'\n]*)'") do if DEFAULTS[k] then s[k]=v end end
 if s.enabled~='1' then s.enabled='0' end
 if s.upload~='1' then s.upload='0' end
 if s.password~='0' then s.password='1' end
 if not folder_ok(s.folder) then s.folder=DEFAULTS.folder end
 if s.swap~='1' then s.swap='0' end
 if not SWAP_SIZES[s.swap_mb] then s.swap_mb=DEFAULTS.swap_mb end
 return s
end
function folder_ok(f) return type(f)=='string' and (f=='' or (#f<=64 and f:match('^[%w][%w _.%-]*$')~=nil and not f:find('..',1,true))) end
function save(s)
 local out={"config share 'share'\n"}
 for _,k in ipairs({'enabled','upload','password','folder','swap','swap_mb'}) do out[#out+1]="\toption "..k.." '"..s[k].."'\n" end
 assert(fs.writefile(CFG..'.new',table.concat(out)),'Could not write settings')
 assert(fs.rename(CFG..'.new',CFG),'Could not write settings')
end

-- A file or folder name: anything but separators, control characters and the
-- dot entries. FAT refuses a few more characters; the kernel reports those.
function name_ok(n)
 return type(n)=='string' and n~='' and n~='.' and n~='..' and #n<=255
  and not n:find('[%z\1-\31\127/\\]') and n:sub(1,#TMP_PREFIX)~=TMP_PREFIX and n:lower()~=SWAPNAME
end

local function disk_info(dev)
 local disk=dev:match('^(sd%a+)')
 local function attr(a) return (read('/sys/block/'..disk..'/device/'..a):gsub('%s+',' '):gsub('^ ',''):gsub(' $','')) end
 return (attr('vendor')..' '..attr('model')):gsub('^ ',''):gsub(' $','')
end

-- File system of a volume that could not be mounted, from its first sectors.
function identify(dev)
 if type(dev)~='string' or not dev:match('^sd%a+%d*$') then return nil end
 local st=fs.stat('/dev/'..dev);if not st or st.type~='blk' then return nil end
 local f=io.open('/dev/'..dev,'rb');if not f then return nil end
 local d=f:read(2048) or '';f:close();return signature(d)
end
function signature(d)
 if #d<2048 then return nil end
 local oem=d:sub(4,11)
 if oem=='NTFS    ' then return 'NTFS' end
 if oem=='EXFAT   ' then return 'exFAT' end
 if oem=='-FVE-FS-' then return 'BitLocker' end
 if d:byte(1081)==0x53 and d:byte(1082)==0xEF then
  -- Incompatible feature bits ext3 does not know (extents, 64bit, flex_bg...).
  local a,b=d:byte(1121,1122);return (a>=64 or b>0) and 'ext4' or 'ext2/ext3'
 end
 local hfs=d:sub(1025,1026);if hfs=='H+' or hfs=='HX' then return 'HFS+' end
 if d:sub(83,87)=='FAT32' or d:sub(55,57)=='FAT' then return 'FAT' end
end

-- Watcher lines about volumes that are not mounted, as text for the panel.
function problems(state,ident)
 local out={};ident=ident or identify
 for line in tostring(state or ''):gmatch('[^\n]+') do
  local dev,what=line:match('^(sd%a+%d*) (%S+)')
  if dev and (what=='NOT_MOUNTED_CHECK_LOG' or what=='RETRY_PENDING') then
   local t=ident(dev)
   if t=='FAT' or t=='ext2/ext3' then out[#out+1]=dev..': the '..t..' file system is damaged and could not be mounted. Check the disk on a computer.'
   elseif t then out[#out+1]=dev..': '..t..' is not supported. Copy the files and format the disk as FAT32 on a computer.'
   else out[#out+1]=dev..': no supported file system found.' end
  elseif what~='MOUNTED' and line~='NO_USB_STORAGE' then out[#out+1]=line end
 end
 return out
end

-- Mounted USB volumes, main volume first.
function volumes()
 local out={}
 for line in read('/proc/mounts'):gmatch('[^\n]+') do
  local dev,path,typ,opts=line:match('^/dev/(%S+)%s+(%S+)%s+(%S+)%s+(%S+)')
  if dev and dev:match('^sd%a+%d*$') and (path==MAIN or path:match('^/mnt/usb/sd%a+%d*$')) then
   local v={device=dev,path=path,type=typ,model=disk_info(dev),readonly=(','..opts..','):find(',ro,',1,true)~=nil,main=path==MAIN}
   local st=fs.statvfs(path)
   if st then v.size=st.blocks*st.frsize;v.free=st.bavail*st.frsize;v.used=(st.blocks-st.bfree)*st.frsize end
   out[#out+1]=v
  end
 end
 table.sort(out,function(a,b) if a.main~=b.main then return a.main end return a.path<b.path end)
 return out
end
function volume(path)
 for _,v in ipairs(volumes()) do if v.path==path then return v end end
end

-- Resolve a relative path below a root without following symbolic links.
-- Every component must exist. Returns the full path and the clean relative path.
function resolve(root,rel)
 rel=rel or ''
 if type(rel)~='string' or #rel>2048 or rel:find('%z') or rel:find('\\',1,true) then return nil end
 local full,parts=root,{}
 for seg in rel:gmatch('[^/]+') do
  if not name_ok(seg) then return nil end
  full=full..'/'..seg
  local k=kind(full)
  if not k or k=='lnk' then return nil end
  parts[#parts+1]=seg
 end
 return full,table.concat(parts,'/')
end

function list(full,limit)
 local rows,more={},false;limit=limit or 2000
 for name in fs.dir(full) or function() end do
  if name~='.' and name~='..' and name:sub(1,#TMP_PREFIX)~=TMP_PREFIX and name:lower()~=SWAPNAME then
   if #rows>=limit then more=true;break end
   local k=kind(full..'/'..name);local st=(k=='dir' or k=='reg') and fs.lstat(full..'/'..name)
   if st then rows[#rows+1]={name=name,dir=k=='dir',size=st.size or 0,mtime=st.mtime or 0} end
  end
 end
 table.sort(rows,function(a,b) if a.dir~=b.dir then return a.dir end return a.name:lower()<b.name:lower() end)
 return rows,more
end

-- Delete a file, or a folder with everything in it. Links are removed, never followed.
-- (kind() reports a link to a folder as 'lnk', so it is unlinked, not entered.)
function remove(path,depth)
 depth=depth or 0;assert(depth<64,'Folder tree is too deep')
 local k=kind(path);if not k then return true end
 if k=='dir' then
  for name in fs.dir(path) or function() end do
   if name~='.' and name~='..' then local ok,err=remove(path..'/'..name,depth+1);if not ok then return nil,err end end
  end
  return fs.rmdir(path) or nil,'Could not delete a folder'
 end
 return fs.unlink(path) or nil,'Could not delete a file'
end

-- A free name in dir: "name (2).ext", "name (3).ext", ...
function unique(dir,name)
 if not kind(dir..'/'..name) then return name end
 local base,ext=name:match('^(.+)(%.[^.]+)$');if not base then base,ext=name,'' end
 for i=2,999 do local n=base..' ('..i..')'..ext;if not kind(dir..'/'..n) then return n end end
end

-- Uploaded file names: last path component, control characters and the
-- characters FAT refuses replaced.
function clean_upload_name(n)
 n=(n or ''):match('([^/\\]*)$') or ''
 n=n:gsub('[%z\1-\31\127<>:"|%?%*]','_'):gsub('^%s+',''):gsub('[%s%.]+$','')
 if #n>200 then local ext=n:match('(%.[^.]+)$') or '';n=n:sub(1,200-#ext)..ext end
 if not name_ok(n) then return nil end
 return n
end

-- Swap file in use: size and used KB from /proc/swaps, or nil.
function swap_usage()
 for line in read('/proc/swaps'):gmatch('[^\n]+') do
  local f,size,used=line:match('^(%S+)%s+%S+%s+(%d+)%s+(%d+)')
  if f==SWAPFILE then return tonumber(size),tonumber(used) end
 end
end

function free_bytes(path)
 local st=fs.statvfs(path);return st and st.bavail*st.frsize or 0
end

function root_has_password()
 local p=read('/etc/passwd'):match('\nroot:([^:]*):') or read('/etc/passwd'):match('^root:([^:]*):')
 return p~=nil and p~='' and p~='!' and p~='*' and p~='x'
end

function share_root(s)
 s=s or settings()
 return s.folder=='' and MAIN or MAIN..'/'..s.folder
end

function lan_address()
 local ip=require('luci.sys').exec('lua /usr/sbin/hg633-lan-apply --address 2>/dev/null'):match('^%s*(%d+%.%d+%.%d+%.%d+)%s*$')
 return ip
end

function share_pid()
 local p=read(RUN..'/share.pid'):match('^%s*([1-9]%d*)%s*$')
 if p and read('/proc/'..p..'/cmdline'):find(RUN..'/www',1,true) then return tonumber(p) end
end

function human(n)
 n=tonumber(n) or 0
 for _,u in ipairs({'B','KB','MB','GB'}) do if n<1024 then return (u=='B' and tostring(math.floor(n)) or string.format('%.1f',n))..' '..u end;n=n/1024 end
 return string.format('%.1f TB',n)
end
