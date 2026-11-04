-- Logical WAN6 configuration shares the physical WAN transaction and PPP link.
local fs=require "nixio.fs"
local M={}
local function plan() return require "luci.model.hg633ipv6plan" end
function M.compact(a)
 local best,blen,start,len=nil,0,nil,0
 for i=1,9 do
  if i<=8 and a[i]==0 then start=start or i;len=len+1
  else if len>blen and len>=2 then best,blen=start,len end;start,len=nil,0 end
 end
 local out={};for i=1,8 do out[i]=string.format('%x',a[i]) end
 if not best then return table.concat(out,':') end
 local left,right={},{};for i=1,best-1 do left[#left+1]=out[i] end;for i=best+blen,8 do right[#right+1]=out[i] end
 return table.concat(left,':')..'::'..table.concat(right,':')
end
function M.dnslist(text)
 if type(text)~='string' or #text>256 then return nil end
 local list,seen={},{}
 for value in text:gmatch('%S+') do
  local ok,a=pcall(function()return plan().address(value)end)
  if not ok or not a or a[1]>=0xff00 or (a[1]>=0xfe80 and a[1]<=0xfebf) then return nil end
  local nonzero=0;for i=1,7 do nonzero=nonzero+a[i] end
  if nonzero==0 and a[8]<=1 then return nil end
  value=M.compact(a)
  if not seen[value] then list[#list+1]=value;seen[value]=true end
  if #list>3 then return nil end
 end
 return list
end
function M.from_wan(c)
 return {ipv6=c.ipv6 or '0',ipv6_address=c.ipv6_address or 'try',ipv6_pd=c.ipv6_pd or 'auto',ipv6_dns_auto=c.ipv6_dns_auto or '1',ipv6_dns=c.ipv6_dns or ''}
end
function M.read()
 local w=require 'luci.model.hg633wan'
 return M.from_wan(w.read(fs.access(w.active..'/network') and w.active or nil))
end
function M.validate(c)
 for k,v in pairs(M.from_wan(c)) do if c[k]==nil then c[k]=v end end
 if c.ipv6_dns_auto~='0' and c.ipv6_dns_auto~='1' then return nil,'Choose automatic or custom IPv6 DNS.' end
 if not ({try=true,force=true,none=true})[c.ipv6_address] then return nil,'Choose a valid IPv6 address request mode.' end
 if not ({auto=true,['48']=true,['56']=true,['60']=true,['64']=true})[c.ipv6_pd] then return nil,'Choose automatic prefix delegation or /48, /56, /60, /64.' end
 local list=M.dnslist(c.ipv6_dns)
 if not list or c.ipv6_dns_auto=='0' and #list==0 then return nil,'Enter one to three IPv6 DNS addresses; link-local and loopback addresses are not supported.' end
 for _,ip in ipairs(list) do
  local a=plan().address(ip);local raw={};for i=1,8 do raw[i]=string.format('%04x',a[i]) end
  if ('\n'..(fs.readfile('/proc/net/if_inet6') or '')):find('\n'..table.concat(raw)..' ',1,true) then return nil,'The router cannot be its own upstream IPv6 DNS server.' end
 end
 c.ipv6_dns=table.concat(list,' ')
 return true
end
function M.selected_dns(c,automatic)
 if c.ipv6_dns_auto=='0' then return M.dnslist(c.ipv6_dns) or {} end
 local list={};for _,value in ipairs(automatic or {}) do local parsed=M.dnslist(value);if parsed then for _,ip in ipairs(parsed)do list[#list+1]=ip end end end
 return list
end
function M.kernel_addresses(text,device)
 local list={}
 for line in (text or ''):gmatch('[^\n]+') do
  local raw,prefix,scope,flags,name=line:match('^(%x+)%s+%x+%s+(%x+)%s+(%x+)%s+(%x+)%s+(%S+)$')
  if raw and #raw==32 and name==device and tonumber(flags,16)%128<64 and math.floor(tonumber(flags,16)/8)%2==0 then
   local a={};for i=1,8 do a[i]=tonumber(raw:sub(i*4-3,i*4),16) end
   list[#list+1]={address=M.compact(a),prefix=tonumber(prefix,16),scope=tonumber(scope,16),linklocal=a[1]>=0xfe80 and a[1]<=0xfebf}
  end
 end
 return list
end
function M.default_route(text,device)
 local best
 for line in (text or ''):gmatch('[^\n]+') do
  local dst,bits,_,_,gateway,metric,_,_,_,name=line:match('^(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%S+)$')
  if dst and dst==string.rep('0',32) and bits=='00' and name==device then
   local n=tonumber(metric,16)
   if n and (not best or n<best.metric) then
    local a={};for i=1,8 do a[i]=tonumber(gateway:sub(i*4-3,i*4),16) end
    if #gateway==32 then best={gateway=M.compact(a),metric=n} end
   end
  end
 end
 return best
end
return M
