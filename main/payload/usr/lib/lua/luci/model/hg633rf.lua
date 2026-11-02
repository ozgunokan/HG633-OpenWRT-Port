-- Own-board factory RF profile recovered before radio initialization.
-- Only radio RAM MIB fields are programmed. No flash/EEPROM/efuse operations.
local M={}
local fs=require 'nixio.fs'
local sys=require 'luci.sys'
local json=require 'luci.model.hg633upgradejson'
local keysets={
 wl0={'pwrlevelCCK_A','pwrlevelCCK_B','pwrlevelHT40_1S_A','pwrlevelHT40_1S_B','pwrdiffHT40_2S','pwrdiffHT20','pwrdiffOFDM','ther','xcap'},
 wl1={'pwrlevel5GHT40_1S_A','pwrlevel5GHT40_1S_B','pwrdiff_5G_20BW1S_OFDM1T_A','pwrdiff_5G_40BW2S_20BW2S_A','pwrdiff_5G_80BW1S_160BW1S_A','pwrdiff_5G_80BW2S_160BW2S_A','pwrdiff_5G_20BW1S_OFDM1T_B','pwrdiff_5G_40BW2S_20BW2S_B','pwrdiff_5G_80BW1S_160BW1S_B','pwrdiff_5G_80BW2S_160BW2S_B','ther','xcap'}
}
local function q(s) return "'"..s:gsub("'","'\\''").."'" end
local profile='/etc/hg633/wifi-rf/profile.json'
local cache='/tmp/hg633-rf/profile.json'
local lock='/tmp/hg633-rf/recovery.lock'
local function read(path)
 local data=fs.readfile(path,8193);if data then assert(#data<=8192,'RF profile too large')end;return data
end
function M.validate(raw)
 local all=json.decode(raw);assert(type(all)=='table' and all.format==2 and all.source=='factory-wlanrf-ro-v1','Invalid RF provenance')
 for k in pairs(all)do assert(k=='format' or k=='source' or k=='radios','Unknown RF metadata')end
 assert(type(all.radios)=='table' and type(all.radios.wl0)=='table' and type(all.radios.wl1)=='table','Both factory radios required')
 for dev in pairs(all.radios)do assert(keysets[dev],'Unknown factory radio')end
 for dev,keys in pairs(keysets)do
  local p=all.radios[dev];local count=0
  for k in pairs(p)do count=count+1;local found=false;for _,key in ipairs(keys)do if k==key then found=true end end;assert(found,'Unknown RF field')end
  assert(count==#keys,'Missing RF fields')
  for _,k in ipairs(keys)do local v=p[k]
   if k=='ther' or k=='xcap'then assert(type(v)=='number' and v==math.floor(v) and v>=0 and v<=63,'Invalid RF scalar')
   else assert(type(v)=='string' and #v==(dev=='wl0'and 28 or 392) and not v:find('[^%x]'),'Invalid RF array')end
  end
 end
 return all
end
function M.provision()
 local current=read(profile);local cached=read(cache)
 if current and cached==current then M.validate(current);return true,'FACTORY_RF_READY' end
 local u=require'luci.model.hg633upgrade'
 u.mkdir('/tmp/hg633-rf');assert(fs.mkdir(lock,700),'Factory RF recovery busy')
 local ok,result=pcall(function()
  -- Read this physical board every boot. Never trust a profile copied with DATA.
  local data=require'luci.model.hg633factory'.read_rf_source();M.validate(data)
  u.mkdir('/etc/hg633/wifi-rf')
  if data~=current then u.atomic(profile,data)end
  u.atomic(cache,data);return 'FACTORY_RF_RECOVERED'
 end)
 fs.rmdir(lock)
 assert(ok,'Factory RF recovery failed; Wi-Fi configuration not applied')
 return true,result
end
local function load(dev)
 assert(keysets[dev],'Invalid radio');return M.validate(assert(read(profile),'Factory RF profile unavailable')).radios[dev]
end
function M.configure(dev)
 M.provision();local p=load(dev)
 for _,k in ipairs(keysets[dev]) do
  assert(sys.call('LD_LIBRARY_PATH=/v /v/wifi/iwpriv '..dev..' set_mib '..q(k..'='..tostring(p[k]))..' >/dev/null 2>&1')==0,'RF driver setting failed')
 end
 return true
end
function M.verify(dev)
 local p=load(dev)
 local text=(fs.readfile('/proc/'..dev..'/mib_rf') or '')..'\n'..(fs.readfile('/proc/'..dev..'/mib_rf_ac') or '')
 for _,k in ipairs(keysets[dev]) do
  local value=assert(text:match('\n%s*'..k..'%s*:%s*([%x]+)'),'Missing RF readback')
  if type(p[k])=='number' then assert(tonumber(value)==p[k],'RF scalar readback differs')
  else assert(value:lower()==p[k]:lower(),'RF array readback differs') end
 end
 return true
end
return M
