-- LAN link-local discovery is independent of the ISP/WAN IPv6 client.
local fs=require'nixio.fs'
local sys=require'luci.sys'
local M={}
local dir='/tmp/hg633-clients6'
local binary='/usr/sbin/hg633-ipv6-ip'
local function helper()
 if not fs.access('/proc/net/if_inet6') or not fs.access(binary) then return nil end
 if fs.readlink(dir) then return nil end
 if not fs.access(dir) and not fs.mkdir(dir,700) then return nil end
 local path=dir..'/ip';local target=fs.readlink(path)
 if target~=binary then
  if target or fs.access(path) or not fs.symlink(binary,path) then return nil end
 end
 return path
end
local function local_address()
 for line in (fs.readfile('/proc/net/if_inet6') or ''):gmatch('[^\n]+') do
  local raw,flags,dev=line:match('^(%x+)%s+%x+%s+%x+%s+%x+%s+(%x+)%s+(%S+)$')
  if dev=='br-lan' and raw:sub(1,4)=='fe80' and tonumber(flags,16)%128<64 and math.floor(tonumber(flags,16)/8)%2==0 then return true end
 end
 return false
end
function M.start()
 local ip=helper();if not ip or not fs.access('/proc/sys/net/ipv6/conf/br-lan/disable_ipv6') then return false end
 -- A prepared WAN generation owns forwarding/RA and must not be modified.
 if fs.access('/tmp/hg633-ipv6/config.json') then return true end
 -- This vendor kernel also checks all.disable_ipv6 on explicit address add.
 -- Clear that gate only: keep default and every WAN device disabled.
 if fs.readfile('/proc/sys/net/ipv6/conf/default/disable_ipv6')~='1\n' then return false end
 if fs.readfile('/proc/sys/net/ipv6/conf/all/disable_ipv6')~='0\n' then
  local f=assert(io.open('/proc/sys/net/ipv6/conf/all/disable_ipv6','w'));assert(f:write('0'));f:close()
 end
 assert(fs.writefile(dir..'/stack-owned','LOCAL6_V1\n'))
 for _,key in ipairs({'accept_ra','autoconf','forwarding','disable_ipv6'}) do
  local path='/proc/sys/net/ipv6/conf/br-lan/'..key
  if fs.readfile(path)~='0\n' then local f=assert(io.open(path,'w'));assert(f:write('0'));f:close() end
 end
 if not local_address() then
  local mac=(fs.readfile('/sys/class/net/br-lan/address') or ''):match('^([%x:]+)');local a={}
  if mac then for byte in mac:gmatch('%x%x') do a[#a+1]=tonumber(byte,16) end end
  if #a~=6 then return false end
  a[1]=a[1]+(math.floor(a[1]/2)%2==0 and 2 or -2)
  local addr=string.format('fe80::%x:%x:%x:%x/64',a[1]*256+a[2],a[3]*256+255,254*256+a[4],a[5]*256+a[6])
  return sys.call(ip..' -6 addr add '..addr..' dev br-lan >/dev/null 2>&1')==0
 end
 return true
end
function M.neighbors()
 local ip=helper();if not ip then return '' end
 local text=sys.exec(ip..' -6 neigh show dev br-lan 2>/dev/null')
 -- One background multicast echo per minute, only on the local LAN. The
 -- snapshot never waits for responses and never fabricates client addresses.
 local now=tonumber((fs.readfile('/proc/uptime') or ''):match('^[%d%.]+'))
 local previous=tonumber(fs.readfile(dir..'/last-probe') or '')
 local refresh={}
 -- Keep recently observed addresses through short kernel NDP cache gaps.
 -- RAM-only, ten-minute expiry; explicit failed/incomplete entries evict them.
 if now then
  local cache={};local raw=fs.readfile(dir..'/neighbors') or ''
  if #raw<=131072 then
   for line in raw:gmatch('[^\n]+')do
    local stamp,value=line:match('^(%d+)%s+(.+)$');stamp=tonumber(stamp)
    if stamp and stamp<=now and now-stamp<=600 then local addr=value:match('^(%S+)');if addr then cache[addr]={stamp=stamp,line=value} end end
   end
  end
  for line in text:gmatch('[^\n]+')do
   local addr=line:match('^(%S+)');local state=line:match('(%u+)%s*$')
   if state=='FAILED' or state=='INCOMPLETE' then cache[addr]=nil
   elseif ({REACHABLE=true,STALE=true,DELAY=true,PROBE=true,PERMANENT=true})[state] and line:find('lladdr ',1,true) and #line<=200 then cache[addr]={stamp=math.floor(now),line=line} end
  end
  local keys={};for addr in pairs(cache)do keys[#keys+1]=addr end;table.sort(keys)
  local stored,lines={},{};for i=1,math.min(#keys,512)do local row=cache[keys[i]];stored[#stored+1]=row.stamp..'\t'..row.line;lines[#lines+1]=row.line;if keys[i]:match('^fe[89ab]%x:') and keys[i]:match('^[%x:]+$') then refresh[#refresh+1]=keys[i] end end
  fs.writefile(dir..'/neighbors',table.concat(stored,'\n'));text=table.concat(lines,'\n')
 end
 if now and local_address() and fs.access('/usr/sbin/hg633-clients6-probe') and (not previous or previous>now or now-previous>=60) then
  local args={};for i=1,math.min(#refresh,64)do args[#args+1]=refresh[((math.floor(now/60)*64+i-1)%#refresh)+1] end
  if fs.writefile(dir..'/last-probe',tostring(now)) then sys.call('/usr/sbin/hg633-clients6-probe '..table.concat(args,' ')..' >/dev/null 2>&1 </dev/null &') end
 end
 return text
end
return M
