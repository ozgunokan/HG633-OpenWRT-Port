module("luci.model.hg633wifi", package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local function shellquote(s) return "'"..s:gsub("'", "'\\''").."'" end
configdir="/etc/hg633/wifi-config"
workdir="/tmp/hg633-wifi-apply"
local caps=require "luci.model.hg633wificaps"
local fields={"enabled","ssid","key","channel","country","power","encryption","cipher","wep_auth","width","dfs","dfs_protection"}
local guestfields={"enabled","ssid","key","encryption","band"}
-- Guest Wi-Fi: fixed isolated subnet, internet only (firewall: HG633_GUEST_*).
guestnet={network="192.168.60.0/24",first=3232250880,last=3232251135}
-- One bridge and /25 per band: this kernel has no bridge netfilter, so guests
-- on different bands are kept apart by routing (and the guest firewall).
local guestif={wl0={br="br-guest0",ip="192.168.60.1",range="192.168.60.10,192.168.60.120"},wl1={br="br-guest1",ip="192.168.60.129",range="192.168.60.140,192.168.60.250"}}
local guestdir="/tmp/hg633-guest"
local guestmac={wl0="02:E0:FC:55:55:62",wl1="02:E0:FC:55:55:63"}
local modes={none="No encryption (open)",wep64="WEP-64",wep128="WEP-128",wpa="WPA-Personal",wpa2="WPA2-Personal",["wpa-mixed"]="WPA/WPA2-Personal mixed"}
function capabilities() return caps end
function country(code)
 for _,c in ipairs(caps.countries) do if c.code==code then return c end end
end
function allowed(dev,code,dfs,dfs_protection)
 local c=country(code or "PA");if not c then return {} end
 return (dev=="wl0" and caps.channels2g[c.g] or caps.channels5gFull[c.a]) or {}
end
function channel_catalog()
 local catalog={}
 for _,c in ipairs(caps.countries) do
  catalog[c.code]={wl0=allowed("wl0",c.code),wl1=c.a==0 and {36} or allowed("wl1",c.code),wl1dfs=c.a==0 and {36} or allowed("wl1",c.code,"1"),supports5g=c.a~=0,etsi=c.g==3}
 end
 return catalog
end
function defaults(cfg)
 for _,dev in ipairs({"wl0","wl1"}) do
  local r=cfg[dev]
  if type(r)=="table" then
   r.country=r.country or "PA";r.power=r.power or "100";r.encryption=r.encryption or "wpa2";r.cipher=r.cipher or "ccmp";r.wep_auth=r.wep_auth or "open";r.key=r.key or "";r.width=r.width or "20";r.dfs="1";r.dfs_protection=r.dfs_protection or "1"
  end
 end
 -- Older configurations and backups have no guest section: guest stays off.
 if cfg.guest==nil then cfg.guest={} end
 local g=cfg.guest
 if type(g)=="table" then
  local base=type(cfg.wl0)=="table" and type(cfg.wl0.ssid)=="string" and cfg.wl0.ssid or "HG633"
  -- Default guest name: main name without a band suffix (-2G, _2.4GHz, ...).
  if not g.ssid then
   local lower=base:lower()
   for _,suffix in ipairs({"2.4ghz","2.4g","2ghz","2g"}) do
    if #lower>#suffix and lower:sub(-#suffix)==suffix then base=base:sub(1,-#suffix-1):gsub("[%-_ ]+$","");break end
   end
   if base=="" then base="HG633" end
   g.ssid=base:sub(1,26).."-Guest"
  end
  g.enabled=g.enabled or "0";g.key=g.key or "";g.encryption=g.encryption or "wpa2";g.band=g.band or "wl0"
 end
 return cfg
end
local groups40={{36,40},{44,48},{52,56},{60,64},{100,104},{108,112},{116,120},{124,128},{132,136},{140,144},{149,153},{157,161}}
local groups80={{36,40,44,48},{52,56,60,64},{100,104,108,112},{116,120,124,128},{132,136,140,144},{149,153,157,161}}
local function contains(list,value) for _,v in ipairs(list) do if v==value then return true end end end
function occupied(dev,r)
 local ch=tonumber(r.channel)
 if r.width=="20" then return {ch},1 end
 local available=allowed(dev,r.country,r.dfs,r.dfs_protection)
 if dev=="wl0" then
  if ch<=7 and contains(available,ch+4) then return {ch,ch+4},2 end
  if contains(available,ch-4) then return {ch-4,ch},1 end
  if contains(available,ch+4) then return {ch,ch+4},2 end
  return nil
 end
 for _,g in ipairs(r.width=="80" and groups80 or groups40) do
  if contains(g,ch) then
   for _,n in ipairs(g) do if not contains(available,n) then return nil end end
   -- This driver selects its extended CAC duration by primary channel only.
   -- Do not permit an ETSI bonded channel spanning weather channels if that
   -- primary would only receive the short CAC.
   if country(r.country).g==3 and not (ch>=120 and ch<=132) then
    for _,n in ipairs(g) do if n>=120 and n<=128 then return nil end end
   end
   return g,(ch==g[1] or ch==g[3]) and 2 or 1
  end
 end
end
function widths(dev,r)
 local result={"20"}
 if r.encryption=="wep64" or r.encryption=="wep128" or (r.encryption~="none" and r.cipher=="tkip") then return result end
 for _,width in ipairs(dev=="wl0" and {"40"} or {"40","80"}) do
  local old=r.width;r.width=width;local ok=occupied(dev,r);r.width=old
  if ok then result[#result+1]=width end
 end
 return result
end
function is_dfs(channel) local n=tonumber(channel) or 0;return n>=52 and n<=64 or n>=100 and n<=140 end
function cac_seconds(r)
 if r.enabled~="1" or r.dfs_protection=="0" or not is_dfs(r.channel) then return 0 end
 return country(r.country).g==3 and tonumber(r.channel)>=120 and tonumber(r.channel)<=132 and 602 or 62
end
function security_label(r)
 if r.encryption=="none" then return "Open" end
 if r.encryption=="wep64" then return "WEP-64" end
 if r.encryption=="wep128" then return "WEP-128" end
 return ({wpa="WPA",wpa2="WPA2",["wpa-mixed"]="WPA/WPA2"})[r.encryption].."-"..({ccmp="CCMP",tkip="TKIP",["tkip+ccmp"]="TKIP+CCMP"})[r.cipher]
end
local function wep_hex(key)
 if #key==10 or #key==26 then return key:lower() end
 return (key:gsub(".",function(ch) return string.format("%02x",ch:byte()) end))
end
function validate(cfg)
 if type(cfg)~="table" then return nil,"Invalid configuration." end
 defaults(cfg)
 for _,dev in ipairs({"wl0","wl1"}) do
  local r=cfg[dev]
  if type(r)~="table" then return nil,"Both radio configurations are required." end
  if r.enabled~="0" and r.enabled~="1" then return nil,"Invalid radio state." end
  if r.dfs~="0" and r.dfs~="1" then return nil,"Invalid DFS setting." end
  if r.dfs_protection~="0" and r.dfs_protection~="1" then return nil,"Invalid DFS protection setting." end
  if type(r.ssid)~="string" or #r.ssid<1 or #r.ssid>32 or r.ssid:find("[%z\1-\31\127,]") then return nil,"Network names must be 1-32 bytes, without control characters or commas." end
  if not country(r.country) then return nil,"Unknown country profile." end
  if cfg.wl0 and cfg.wl1 and cfg.wl0.country~=cfg.wl1.country then return nil,"Both radios must use the device's actual country." end
  if not ({["10"]=true,["25"]=true,["50"]=true,["75"]=true,["100"]=true})[r.power] then return nil,"Invalid transmit power percentage." end
  if not modes[r.encryption] then return nil,"Unsupported security mode." end
  if not ({ccmp=true,tkip=true,["tkip+ccmp"]=true})[r.cipher] then return nil,"Unsupported cipher." end
  if not ({open=true,shared=true,auto=true})[r.wep_auth] then return nil,"Invalid WEP authentication mode." end
  if type(r.key)~="string" or #r.key>64 or r.key:find("[^\32-\126]") or r.key:find(",",1,true) then return nil,"Keys must use up to 64 printable ASCII characters without commas." end
  if r.encryption=="wep64" or r.encryption=="wep128" then
   local ascii=r.encryption=="wep64" and 5 or 13
   if #r.key~=ascii and not (#r.key==ascii*2 and r.key:match("^%x+$")) then return nil,"WEP-64 needs 5 ASCII/10 hexadecimal characters; WEP-128 needs 13 ASCII/26 hexadecimal characters." end
  elseif r.encryption~="none" then
   if not (#r.key>=8 and #r.key<=63) and not (#r.key==64 and r.key:match("^%x+$")) then return nil,"WPA keys need 8-63 printable ASCII characters or 64 hexadecimal characters." end
  end
  if dev=="wl1" and country(r.country).a==0 and r.enabled=="1" then return nil,"This firmware country profile does not enable 5 GHz." end
  local valid=false
  for _,ch in ipairs(allowed(dev,r.country,r.dfs,r.dfs_protection)) do if tostring(ch)==tostring(r.channel) then valid=true end end
  if r.enabled=="0" and dev=="wl1" and country(r.country).a==0 and tostring(r.channel)=="36" then valid=true end
  if not valid then return nil,"Channel is not supported in this radio profile." end
  r.channel=tostring(r.channel)
  if not contains(widths(dev,r),r.width) then return nil,"This channel/security/country combination does not support the selected width." end
 end
 local g=cfg.guest
 if type(g)~="table" then return nil,"Invalid guest network configuration." end
 for _,k in ipairs(guestfields) do if type(g[k])~="string" then return nil,"Invalid guest network configuration." end end
 if g.enabled~="0" and g.enabled~="1" then return nil,"Invalid guest network state." end
 if g.band~="wl0" and g.band~="wl1" and g.band~="both" then return nil,"Invalid guest network band." end
 if g.encryption~="wpa2" and g.encryption~="none" then return nil,"Guest network security must be WPA2-Personal or open." end
 if #g.ssid<1 or #g.ssid>32 or g.ssid:find("[%z\1-\31\127,]") then return nil,"Guest network name must be 1-32 bytes, without control characters or commas." end
 if #g.key>64 or g.key:find("[^\32-\126]") or g.key:find(",",1,true) then return nil,"Guest key must use up to 64 printable ASCII characters without commas." end
 if g.enabled=="1" and g.encryption=="wpa2" and not (#g.key>=8 and #g.key<=63) and not (#g.key==64 and g.key:match("^%x+$")) then return nil,"Guest WPA2 key needs 8-63 printable ASCII characters or 64 hexadecimal characters." end
 return true
end
-- Radios that carry the guest SSID now. Radios that are off are skipped, and a
-- LAN that overlaps the guest subnet keeps the guest network down; neither
-- condition may fail the main Wi-Fi configuration.
function guest_bands(cfg)
 local g=cfg.guest;local out={}
 if not g or g.enabled~="1" then return out end
 local lan=require("luci.model.hg633lan");local base,last=lan.subnet(lan.read())
 if base and base<=guestnet.last and last>=guestnet.first then return out end
 for _,dev in ipairs({"wl0","wl1"}) do
  if (g.band==dev or g.band=="both") and cfg[dev].enabled=="1" and not (dev=="wl1" and country(cfg[dev].country).a==0) then out[#out+1]=dev end
 end
 return out
end
function read(dir)
 local all=require("luci.model.hg633lan").uci_all(dir or configdir,"wifi") or {}
 local cfg={}
 for _,dev in ipairs({"wl0","wl1"}) do
  cfg[dev]={};local s=type(all[dev])=="table" and all[dev] or {}
  for _,k in ipairs(fields) do cfg[dev][k]=s[k] end
 end
 if type(all.guest)=="table" then cfg.guest={};for _,k in ipairs(guestfields) do cfg.guest[k]=all.guest[k] end end
 local ok,err=validate(cfg);if not ok then return nil,err end
 return cfg
end
function atomic(path,data)
 local f=require("nixio").open(path..".new","w",600)
 assert(f,"Cannot create protected configuration file")
 assert(f:writeall(data));f:close()
 assert(fs.rename(path..".new",path),"Cannot commit configuration file")
end
function write(path,cfg)
 assert(validate(cfg))
 local out={}
 for _,dev in ipairs({"wl0","wl1"}) do
  out[#out+1]="config radio '"..dev.."'\n"
  for _,key in ipairs(fields) do
   out[#out+1]="\toption "..key.." "..shellquote(cfg[dev][key]).."\n"
  end
 end
 out[#out+1]="config guest 'guest'\n"
 for _,key in ipairs(guestfields) do out[#out+1]="\toption "..key.." "..shellquote(cfg.guest[key]).."\n" end
 atomic(path,table.concat(out))
end
function public(cfg)
 local p={}
 for _,dev in ipairs({"wl0","wl1"}) do
  p[dev]={key_set=#cfg[dev].key>0}
  for _,key in ipairs(fields) do if key~="key" then p[dev][key]=cfg[dev][key] end end
 end
 p.guest={key_set=#cfg.guest.key>0}
 for _,key in ipairs(guestfields) do if key~="key" then p.guest[key]=cfg.guest[key] end end
 return p
end
function state(stage)
 if stage then atomic(workdir.."/state",stage) end
 return (fs.readfile(workdir.."/state") or "IDLE"):gsub("%s+$","")
end
local function exec(cmd)
 local rc=sys.call(cmd.." >/dev/null 2>&1")
 assert(rc==0,"Driver command failed")
end
local function iw(dev,verb,value)
 return "LD_LIBRARY_PATH=/v /v/wifi/iwpriv "..dev.." "..verb.." "..shellquote(value)
end
local function get(dev,key)
 local raw=sys.exec(iw(dev,"get_mib",key).." 2>/dev/null")
 return raw:match("get_mib:(.*)") or ""
end
local function bytes(s)
 local out={}
 for b in s:gmatch("%d+") do
  b=tonumber(b);if b==0 then break end
  assert(b<=255,"Driver readback failed");out[#out+1]=string.char(b)
 end
 return table.concat(out)
end
local function raw_bytes(s,length)
 local out={}
 for b in s:gmatch("%d+") do
  b=tonumber(b);assert(b<=255,"Driver readback failed");out[#out+1]=string.char(b)
  if #out==length then break end
 end
 return table.concat(out)
end
local function cipher(r)
 return ({ccmp=8,tkip=2,["tkip+ccmp"]=10})[r.cipher]
end
function configure(dev,r)
 require('luci.model.hg633rf').configure(dev)
 local profile=assert(country(r.country))
 local psk=({wpa=1,wpa2=2,["wpa-mixed"]=3})[r.encryption] or 0
 local wep=r.encryption=="wep64" or r.encryption=="wep128"
 local enc=psk>0 and 2 or r.encryption=="wep64" and 1 or r.encryption=="wep128" and 5 or 0
 local auth=psk>0 and 2 or wep and ({open=0,shared=1,auto=2})[r.wep_auth] or 0
 local wpa=(psk==1 or psk==3) and cipher(r) or 0
 local wpa2=(psk==2 or psk==3) and cipher(r) or 0
 local width=({["20"]=0,["40"]=1,["80"]=2})[r.width]
 local block,offset=occupied(dev,r);assert(block,"Invalid channel layout")
 -- Driver defaults leave TX aggregation off. Enable it for HT/VHT-safe
 -- security; retain legacy behavior for WEP/TKIP configurations.
 local ampdu=(not wep and (r.encryption=="none" or r.cipher=="ccmp")) and 1 or 0
 exec(iw(dev,"set_mib","ampdu="..ampdu))
 assert(tonumber(get(dev,"ampdu"):match("%d+"))==ampdu,"Aggregation readback failed")
 for _,setting in ipairs({"opmode=16","countrystr="..r.country,"countrycode=1","regdomain="..profile.g,"disable_txpwrlmt=0","powerpercent="..r.power,"authtype="..auth,"encmode="..enc,"psk_enable="..psk,"wpa_cipher="..wpa,"wpa2_cipher="..wpa2,"802_1x=0","wsc_enable=0","hiddenAP=0","use40M="..width,"2ndchoffset="..offset,dev=="wl0" and "band=11" or "band=76","ssid="..r.ssid,"channel="..r.channel}) do exec(iw(dev,"set_mib",setting)) end
 if dev=="wl1" then
  -- Keep the country channel table available. disable_DFS=1 removes DFS channels.
  local bypass=r.dfs_protection=="0"
  local values={disable_DFS=0,CAC_enable=bypass and 0 or 1,det_off=bypass and 1 or 0,dfsdbgmode=bypass and 1 or 0}
  for _,key in ipairs({"disable_DFS","CAC_enable","det_off","dfsdbgmode"}) do exec(iw(dev,"set_mib",key.."="..values[key])) end
  for key,value in pairs(values) do assert(tonumber(get(dev,key):match("%d+"))==value,"Radar policy readback failed") end
 end
 if psk>0 then exec(iw(dev,"set_mib","passphrase="..r.key)) end
 if wep then exec(iw(dev,"set_mib","wepdkeyid=0"));exec(iw(dev,"set_mib","wepkey1="..wep_hex(r.key))) end
 for key,value in pairs({psk_enable=psk,wpa_cipher=wpa,wpa2_cipher=wpa2,authtype=auth,encmode=enc,wsc_enable=0,regdomain=profile.g,countrycode=1,disable_txpwrlmt=0,powerpercent=tonumber(r.power),channel=tonumber(r.channel),use40M=width}) do
  assert(tonumber(get(dev,key):match("%d+"))==value,"Radio/security readback failed")
 end
 assert(bytes(get(dev,"countrystr"))==r.country,"Country readback failed")
 if psk>0 then assert(bytes(get(dev,"passphrase"))==r.key,"Password readback failed") end
 if wep then
  local expected=wep_hex(r.key):gsub("%x%x",function(pair) return string.char(tonumber(pair,16)) end)
  assert(raw_bytes(get(dev,"wepkey1"),#expected)==expected,"WEP key readback failed")
  assert(tonumber(get(dev,"wepdkeyid"):match("%d+"))==0,"WEP index readback failed")
 end
 assert(bytes(get(dev,"ssid"))==r.ssid,"SSID readback failed")
end
-- Every program run rewrites the complete VAP security set while the VAP is
-- down: switching an active VAP between WPA2 and open leaves stale driver state.
local function configure_guest(vap,g)
 local open=g.encryption=="none"
 local psk=open and 0 or 2
 for _,setting in ipairs({"opmode=16","ssid="..g.ssid,"authtype="..(open and 0 or 2),"encmode="..(open and 0 or 2),"psk_enable="..psk,"wpa_cipher=0","wpa2_cipher="..(open and 0 or 8),"802_1x=0","wsc_enable=0","hiddenAP=0","block_relay=1"}) do exec(iw(vap,"set_mib",setting)) end
 if not open then exec(iw(vap,"set_mib","passphrase="..g.key)) end
 for key,value in pairs({psk_enable=psk,wpa2_cipher=open and 0 or 8,encmode=open and 0 or 2,block_relay=1,wsc_enable=0}) do
  assert(tonumber(get(vap,key):match("%d+"))==value,"Guest security readback failed")
 end
 if not open then assert(bytes(get(vap,"passphrase"))==g.key,"Guest password readback failed") end
 assert(bytes(get(vap,"ssid"))==g.ssid,"Guest SSID readback failed")
 -- The VAP keeps the driver defaults (band=3 a/g, no WMM, no aggregation),
 -- so guests joined as legacy 54 Mbps clients: copy the radio's PHY mode.
 local dev=vap:match("^(wl%d+)")
 for _,key in ipairs({"band","qos_enable","ampdu","amsdu"}) do
  local value=get(dev,key):match("%d+")
  if value then
   exec(iw(vap,"set_mib",key.."="..value))
   assert(get(vap,key):match("%d+")==value,"Guest "..key.." readback failed")
  end
 end
end
local function guest_pid()
 local pid=(fs.readfile(guestdir.."/dnsmasq.pid") or ""):match("^%s*(%d+)")
 if pid and (fs.readfile("/proc/"..pid.."/cmdline") or ""):find(guestdir.."/dnsmasq.conf",1,true) then return pid end
end
function guest_stop()
 local pid=guest_pid()
 if pid then
  sys.call("kill "..pid.." >/dev/null 2>&1")
  for i=1,20 do if not fs.access("/proc/"..pid) then break end;require("nixio").nanosleep(0,100000000) end
 end
 for _,dev in ipairs({"wl0","wl1"}) do
  local br=guestif[dev].br
  if fs.access("/sys/class/net/"..dev..".1") then
   sys.call("ifconfig "..dev..".1 down >/dev/null 2>&1")
   if fs.access("/sys/class/net/"..dev..".1/brport") then sys.call("brctl delif "..br.." "..dev..".1 >/dev/null 2>&1") end
  end
  if fs.access("/sys/class/net/"..br) then sys.call("ifconfig "..br.." down >/dev/null 2>&1") end
 end
end
local function guest_start(cfg,bands)
 -- Guest commands carry no secrets; name the failing one for diagnosis.
 local function exec(cmd) assert(sys.call(cmd.." >/dev/null 2>&1")==0,"Guest command failed: "..cmd) end
 fs.mkdir(guestdir,700)
 if #bands==0 then fs.unlink(guestdir.."/active");return end
 local listen,dhcp={},{}
 for _,dev in ipairs(bands) do
  local g,vap=guestif[dev],dev..".1"
  if not fs.access("/sys/class/net/"..g.br) then exec("brctl addbr "..g.br) end
  -- busybox 1.15 brctl reads "stp off" as on; use the numeric form.
  sys.call("brctl stp "..g.br.." 0 >/dev/null 2>&1; brctl setfd "..g.br.." 0 >/dev/null 2>&1")
  -- Guests get IPv4 only; no IPv6 address or forwarding on these segments.
  for _,n in ipairs({g.br,vap}) do
   local p="/proc/sys/net/ipv6/conf/"..n.."/disable_ipv6";if fs.access(p) then fs.writefile(p,"1") end
  end
  exec("ifconfig "..g.br.." "..g.ip.." netmask 255.255.255.128 up")
  exec("ifconfig "..vap.." hw ether "..guestmac[dev])
  if not fs.access("/sys/class/net/"..vap.."/brport") then exec("brctl addif "..g.br.." "..vap) end
  exec("ifconfig "..vap.." up")
  listen[#listen+1]=g.ip;dhcp[#dhcp+1]="dhcp-range="..g.range..",255.255.255.128,3600s"
 end
 -- Gateway and DNS default to the address of the band's own bridge.
 -- Guests use the router's main resolver (encrypted DNS policies apply).
 atomic(guestdir.."/dnsmasq.conf",table.concat({"port=53","listen-address="..table.concat(listen,","),"bind-interfaces","no-resolv","no-hosts","domain-needed","bogus-priv",
  "server=127.0.0.1","cache-size=0","dhcp-authoritative",table.concat(dhcp,"\n"),"dhcp-lease-max=200",
  "dhcp-leasefile="..guestdir.."/leases","pid-file="..guestdir.."/dnsmasq.pid"},"\n").."\n")
 fs.unlink(guestdir.."/dnsmasq.pid")
 exec("/usr/sbin/dnsmasq --conf-file="..guestdir.."/dnsmasq.conf")
 -- The daemon writes its pid file after the launcher has returned.
 for i=1,30 do if guest_pid() then break end;require("nixio").nanosleep(0,100000000) end
 assert(guest_pid(),"Guest DHCP/DNS service did not start")
 atomic(guestdir.."/active",table.concat(bands," ").."\n")
end
function program(cfg)
 assert(validate(cfg))
 require('luci.model.hg633rf').provision() -- before driver load or bringing any radio down
 if not fs.access("/sys/class/net/wl0") then exec("insmod /vendor/modules/rtl8192cd.ko") end
 guest_stop()
 for _,dev in ipairs({"wl0","wl1"}) do exec("ifconfig "..dev.." down") end
 local summary={}
 local bands=guest_bands(cfg);local guesterror
 fs.mkdir(guestdir,700);fs.unlink(guestdir.."/error")
 for _,dev in ipairs({"wl0","wl1"}) do
  local r=cfg[dev]
  if r.enabled=="1" then
   configure(dev,r)
   local guest=contains(bands,dev)
   if guest or fs.access("/sys/class/net/"..dev..".1") then exec(iw(dev,"set_mib","vap_enable="..(guest and 1 or 0))) end
   -- A guest failure never blocks the main networks: that VAP stays off.
   if guest and not pcall(configure_guest,dev..".1",cfg.guest) then
    exec(iw(dev,"set_mib","vap_enable=0"))
    for i,b in ipairs(bands) do if b==dev then table.remove(bands,i);break end end
    guesterror="Guest network could not be configured on "..(dev=="wl0" and "2.4 GHz" or "5 GHz").."."
   end
   exec("ifconfig "..dev.." hw ether "..(dev=="wl0" and "02:E0:FC:55:55:60" or "02:E0:FC:55:55:61"))
   if not fs.access("/sys/class/net/"..dev.."/brport/bridge") then exec("brctl addif br-lan "..dev) end
   if dev=="wl1" and cac_seconds(r)>0 then atomic("/tmp/hg633-wifi/cac.started",(fs.readfile("/proc/uptime") or ""):match("^[%d%.]+") or "0") end
   exec("ifconfig "..dev.." up")
   require('luci.model.hg633rf').verify(dev)
   if dev=="wl1" then
    local bypass=r.dfs_protection=="0"
    for key,value in pairs({disable_DFS=0,CAC_enable=bypass and 0 or 1,det_off=bypass and 1 or 0,dfsdbgmode=bypass and 1 or 0}) do
     assert(tonumber(get(dev,key):match("%d+"))==value,"Active radar policy differs")
    end
    if bypass then
     local active=runtime(dev)
     for attempt=1,3 do
      if active.up and active.channel==tonumber(r.channel) and active.width==tonumber(r.width) and active.txpaused==0 then break end
      sys.call("sleep 1");active=runtime(dev)
     end
     assert(active.up and active.channel==tonumber(r.channel) and active.width==tonumber(r.width) and active.txpaused==0,"Requested radar-off channel did not become active")
    end
   end
   assert(tonumber(get(dev,"regdomain"):match("%d+"))==country(r.country).g,"Active country profile differs")
   assert(tonumber(get(dev,"disable_txpwrlmt"):match("%d+"))==0,"Power limits must remain enabled")
   assert(tonumber(get(dev,"powerpercent"):match("%d+"))==tonumber(r.power),"Active power differs")
  end
  summary[#summary+1]=dev.." "..r.ssid.." channel="..r.channel.." "..security_label(r).." enabled="..r.enabled.." country="..r.country.." power="..r.power.." width="..r.width.."\n"
 end
 local started,why=pcall(guest_start,cfg,bands)
 atomic(guestdir.."/diagnostic",started and "ok\n" or tostring(why):sub(1,300).."\n")
 if not started then
  pcall(guest_stop);fs.unlink(guestdir.."/active");bands={}
  guesterror="Guest network could not be started."
 end
 if guesterror then atomic(guestdir.."/error",guesterror) end
 summary[#summary+1]="guest "..cfg.guest.ssid.." enabled="..cfg.guest.enabled.." active="..(#bands>0 and table.concat(bands,",") or "none").." "..(cfg.guest.encryption=="none" and "Open" or "WPA2-CCMP").."\n"
 atomic("/tmp/hg633-wifi/summary",table.concat(summary))
 atomic("/tmp/hg633-wifi/state",cac_seconds(cfg.wl1)>0 and "CAC\n" or (cfg.wl0.enabled=="1" or cfg.wl1.enabled=="1") and "READY\n" or "DISABLED\n")
 return true
end
function guest_runtime()
 local bands={};local clients=0
 for b in (fs.readfile(guestdir.."/active") or ""):gmatch("wl%d") do
  bands[#bands+1]=b
  for _ in (fs.readfile("/proc/"..b..".1/sta_info") or ""):gmatch("hwaddr:") do clients=clients+1 end
 end
 return {bands=bands,clients=clients,error=fs.readfile(guestdir.."/error")}
end
function runtime(dev)
 local d=fs.readfile("/proc/"..dev.."/mib_dfs") or ""
 local rf=fs.readfile("/proc/"..dev.."/mib_rf") or ""
 local n=fs.readfile("/proc/"..dev.."/mib_11n") or ""
 local flags=tonumber((fs.readfile("/sys/class/net/"..dev.."/flags") or ""):match("0x(%x+)") or "0",16) or 0
 return {up=flags%2==1,channel=tonumber(rf:match("dot11channel:%s*(%d+)")),width=tonumber(n:match("currentWorkingBW:%s*(%d+)M")),txpaused=tonumber(d:match("disable_tx:%s*(%d+)")),radar=tonumber(d:match("DFS_detected:%s*(%d+)")),dfs=tonumber(d:match("disable_DFS:%s*(%d+)")),cac=tonumber(d:match("CAC_enable:%s*(%d+)"))}
end
function wait_cac(cfg,id,progress,watcher)
 local seconds=cac_seconds(cfg.wl1)
 if seconds==0 then return true end
 local start=tonumber((fs.readfile("/tmp/hg633-wifi/cac.started"))) or tonumber((fs.readfile("/proc/uptime") or ""):match("^[%d%.]+")) or 0
 while true do
  if watcher and fs.access(workdir.."/lock") then return false,"superseded" end
  if id and fs.readfile(workdir.."/revert")==id then return false,"cancelled" end
  local now=tonumber((fs.readfile("/proc/uptime") or ""):match("^[%d%.]+")) or start
  local live=runtime("wl1")
  if live.dfs~=0 or live.cac~=1 then return false,"dfs_disabled" end
  if live.channel~=tonumber(cfg.wl1.channel) or live.radar~=0 then return false,"channel_changed" end
  if live.txpaused==0 and now-start>=seconds-1 then
   atomic("/tmp/hg633-wifi/state","READY\n");return true
  end
  if live.txpaused==0 and now-start<seconds-1 then return false,"cac_ended_early" end
  if live.txpaused~=1 then return false,"unknown_cac_state" end
  if now-start>seconds+45 then return false,"cac_timeout" end
  if progress then progress(math.max(0,math.ceil(seconds-(now-start)))) end
  sys.call("sleep 1")
 end
end
