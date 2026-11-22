-- Verify the driver policy and off-to-on restoration without radio access.
local values,calls={},{}
package.loaded['nixio.fs']={}
package.loaded['luci.model.hg633rf']={configure=function()end}
package.loaded['luci.sys']={
 call=function(cmd)
  local key,value=cmd:match("set_mib '([^=]+)=([^']*)'")
  assert(key and value,cmd);values[key]=value;calls[#calls+1]={key,value};return 0
 end,
 exec=function(cmd)
  local key=assert(cmd:match("get_mib '([^']+)'") ,cmd)
  local value=assert(values[key],key)
  if key=='countrystr'or key=='ssid'or key=='passphrase'then
   local bytes={};for i=1,#value do bytes[#bytes+1]=value:byte(i)end
   return 'get_mib:'..table.concat(bytes,' ')..' 0'
  end
  return 'get_mib:'..value
 end
}
assert(loadfile(arg[1]))();local m=require'luci.model.hg633wifi'
local cfg={country='PA',power='100',encryption='wpa2',cipher='ccmp',wep_auth='open',key='fixture-password',ssid='fixture',channel='100',width='80',dfs_protection='1'}
local function check(mode,cac,det,debug)
 cfg.dfs_protection=mode;m.configure('wl1',cfg)
 assert(values.disable_DFS=='0','DFS channel list must stay available')
 assert(values.CAC_enable==cac and values.det_off==det and values.dfsdbgmode==debug)
 assert(values.channel=='100'and values.use40M=='2')
end
check('1','1','0','0')
check('0','0','1','1')
check('1','1','0','0')
for _,call in ipairs(calls)do assert(call[1]~='disable_DFS'or call[2]=='0')end
print('RADAR_POLICY_ON_OFF_ON_READBACK_AND_DFS_CHANNEL_RETENTION_PASSED')
