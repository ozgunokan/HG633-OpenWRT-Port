-- This unit's original vendor RF profile, recovered from its verified backup.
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
local function load(dev)
 assert(keysets[dev],'Invalid radio')
 local raw=fs.readfile('/usr/share/hg633-routing/wifi-rf.json')
 if not raw then return nil end
 local all=json.decode(raw);assert(type(all)=='table' and all.format==1,'Invalid RF profile')
 local p=all.radios and all.radios[dev];if not p then return nil end
 local count=0;local keys=keysets[dev]
 for k in pairs(p) do count=count+1;local found=false;for _,key in ipairs(keys) do if k==key then found=true end end;assert(found,'Unknown RF field') end
 assert(count==#keys,'Missing RF fields')
 for _,k in ipairs(keys) do local v=p[k]
  if k=='ther' or k=='xcap' then assert(type(v)=='number' and v==math.floor(v) and v>=0 and v<=63,'Invalid RF scalar')
  else assert(type(v)=='string' and #v==(dev=='wl0' and 28 or 392) and not v:find('[^%x]'),'Invalid RF array') end
 end
 return p
end
function M.configure(dev)
 local p=load(dev);if not p then return false end
 for _,k in ipairs(keysets[dev]) do
  assert(sys.call('LD_LIBRARY_PATH=/v /v/wifi/iwpriv '..dev..' set_mib '..q(k..'='..tostring(p[k]))..' >/dev/null 2>&1')==0,'RF driver setting failed')
 end
 return true
end
function M.verify(dev)
 local p=load(dev);if not p then return false end
 local text=(fs.readfile('/proc/'..dev..'/mib_rf') or '')..'\n'..(fs.readfile('/proc/'..dev..'/mib_rf_ac') or '')
 for _,k in ipairs(keysets[dev]) do
  local value=assert(text:match('\n%s*'..k..'%s*:%s*([%x]+)'),'Missing RF readback')
  if type(p[k])=='number' then assert(tonumber(value)==p[k],'RF scalar readback differs')
  else assert(value:lower()==p[k]:lower(),'RF array readback differs') end
 end
 return true
end
return M
