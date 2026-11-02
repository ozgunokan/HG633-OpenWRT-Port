-- Pure mocked filesystem/driver calls; no NAND or radio access.
local source=assert(arg[1]);local files,calls,reads,fail,recovery,locks
local keys2={'pwrlevelCCK_A','pwrlevelCCK_B','pwrlevelHT40_1S_A','pwrlevelHT40_1S_B','pwrdiffHT40_2S','pwrdiffHT20','pwrdiffOFDM'}
local keys5={'pwrlevel5GHT40_1S_A','pwrlevel5GHT40_1S_B','pwrdiff_5G_20BW1S_OFDM1T_A','pwrdiff_5G_40BW2S_20BW2S_A','pwrdiff_5G_80BW1S_160BW1S_A','pwrdiff_5G_80BW2S_160BW2S_A','pwrdiff_5G_20BW1S_OFDM1T_B','pwrdiff_5G_40BW2S_20BW2S_B','pwrdiff_5G_80BW1S_160BW1S_B','pwrdiff_5G_80BW2S_160BW2S_B'}
local json=require'luci.model.hg633upgradejson'
local function profile(byte)
 local p={format=2,source='factory-wlanrf-ro-v1',radios={wl0={ther=32,xcap=32},wl1={ther=32,xcap=32}}}
 for _,k in ipairs(keys2)do p.radios.wl0[k]=string.rep(byte,14)end
 for _,k in ipairs(keys5)do p.radios.wl1[k]=string.rep(byte,196)end
 return json.encode(p)
end
local fs={readfile=function(path,len)local v=files[path];return v and (len and v:sub(1,len)or v)end,mkdir=function(path)if locks[path]then return false end;locks[path]=true;return true end,rmdir=function(path)locks[path]=nil;return true end}
package.loaded['nixio.fs']=fs
package.loaded['luci.sys']={call=function(cmd)calls[#calls+1]=cmd;return 0 end}
package.loaded['luci.model.hg633upgrade']={mkdir=function()end,atomic=function(path,data)files[path]=data end}
package.loaded['luci.model.hg633factory']={read_rf_source=function()reads=reads+1;if fail then error('fixture source error')end;return recovery end}
local function reset()files={};calls={};reads=0;fail=false;recovery=profile('12');locks={};return assert(loadfile(source))()end
local n=0;local function check(v)n=n+1;assert(v,'RF fixture '..n)end
local p='/etc/hg633/wifi-rf/profile.json';local cache='/tmp/hg633-rf/profile.json'
local m=reset();check(m.provision());check(files[p]==recovery and files[cache]==recovery and reads==1 and #calls==0)
check(m.provision());check(reads==1);m.configure('wl0');check(reads==1 and #calls==9)
-- Clone/power-cycle simulation: persisted old profile must never replace this board's NAND source.
m=reset();files[p]=profile('34');check(m.provision());check(files[p]==recovery and reads==1 and #calls==0)
m=reset();files[p]=profile('34');local original=files[p];fail=true;check(not pcall(m.provision));check(files[p]==original and not files[cache]and #calls==0 and not next(locks))
check(not pcall(m.configure,'wl0'));check(#calls==0)
m=reset();files['/usr/share/hg633-routing/wifi-rf.json']='legacy donor';check(m.provision());check(files[p]==recovery)
m=reset();recovery='{"format":1}';check(not pcall(m.provision));check(not files[p]and #calls==0)
m=reset();local valid=json.decode(recovery);valid.radios.wl1=nil;check(not pcall(m.validate,json.encode(valid)))
valid=json.decode(recovery);valid.radios.wl0.ther=64;check(not pcall(m.validate,json.encode(valid)))
valid=json.decode(recovery);valid.radios.wl1.extra='12';check(not pcall(m.validate,json.encode(valid)))
valid=json.decode(recovery);valid.radios.wl0.pwrlevelCCK_A='bad';check(not pcall(m.validate,json.encode(valid)))
m=reset();locks['/tmp/hg633-rf/recovery.lock']=true;check(not pcall(m.provision));check(reads==0 and #calls==0)
print('FACTORY_RF_PROVISION_CACHE_CLONE_AND_FAIL_CLOSED_CHECKS_PASSED='..n)
