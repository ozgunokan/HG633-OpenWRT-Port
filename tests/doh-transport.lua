-- Read-only validation and address-family policy checks; no service changes.
assert(loadfile(assert(arg[1])))()
local m=require'luci.model.hg633doh'
local fs=require'nixio.fs'
local count=0
local function check(v,label)assert(v,label);count=count+1 end
local c=m.defaults()
c.transport=nil;c.custom_primary6=nil;c.custom_secondary6=nil
check(m.validate(c) and c.transport=='auto','legacy config upgrades to automatic')
for _,provider in ipairs({'cloudflare','google','quad9'})do
 c.provider=provider
 for i=1,2 do
  local six=m.engine_command(c,i,6)
  check(six:find(' -R ',1,true) and not six:find(' -4',1,true),'IPv6 literal without IPv4-only flag')
  check(six:find(' -C ',1,true) and six:find('https://',1,true) and not six:find(' -k',1,true),'certificate and hostname verification retained')
  check(m.engine_command(c,i,4):find(' -4',1,true),'IPv4 forced only for IPv4 transport')
 end
end
c.provider='custom';c.custom_url='https://cloudflare-dns.com/dns-query'
c.transport='ipv6';c.custom_primary6='2606:4700:4700::1111'
check(m.validate(c),'IPv6-only custom endpoint needs no IPv4 address')
for _,bad in ipairs({'::1','fe80::1','ff02::1','2001:db8::1;echo bad','1.1.1.1'})do
 c.custom_primary6=bad;check(not m.validate(c),'reject invalid or local IPv6 resolver')
end
c.custom_primary6='2606:4700:4700::1111';c.transport='auto'
check(not m.validate(c),'automatic custom endpoint needs IPv4 fallback')
c.custom_primary='1.1.1.1';check(m.validate(c),'dual-stack custom resolver')
local read,uptime=fs.readfile,m.uptime
local ready,retry=true,0
fs.readfile=function(p)
 if p=='/tmp/hg633-ipv6/status.json' then return ready and '{"state":"ROUTED","addresses":[{}]}' or '{"state":"WAITING_FOR_PREFIX"}' end
 if p==m.runtime..'/ipv6-retry-key' then return m.retry_key(c) end
 if p==m.runtime..'/ipv6-retry-after' then return tostring(retry) end
 return read(p)
end
m.uptime=function()return 100 end
check(m.selected_family(c)==6,'automatic prefers working IPv6')
retry=400;check(m.selected_family(c)==4,'failed IPv6 cooldown selects encrypted IPv4')
retry=99;check(m.selected_family(c)==6,'cooldown expires and IPv6 is retried')
ready=false;check(m.selected_family(c)==4,'no IPv6 lease keeps encrypted IPv4')
c.transport='ipv6';check(m.selected_family(c)==6,'IPv6-only never silently downgrades')
c.transport='ipv4';ready=true;check(m.selected_family(c)==4,'explicit IPv4 override')
fs.readfile=read;m.uptime=uptime
check(m.encode(c):find("option transport 'ipv4'",1,true),'transport persists in canonical config')
c.transport='anything';check(not m.validate(c),'unknown transport rejected')
print('DOH_TRANSPORT_TESTS_PASSED='..count)
