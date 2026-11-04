assert(loadfile(arg[1]))();local c=require'luci.controller.hg633wifi';local m=require'luci.model.hg633wifi'
local cfg=m.read();cfg.wl1.channel='100'
local live={wl0={up=true,channel=6},wl1={up=true,channel=36}}
assert(c.display_settings(cfg,'IDLE',false,live).wl1.channel=='36')
assert(cfg.wl1.channel=='100')
assert(c.display_settings(cfg,'IDLE',true,live).wl1.channel=='100')
assert(c.display_settings(cfg,'APPLYING',false,live).wl1.channel=='100')
assert(c.display_settings(cfg,'COMMITTED',false,live).wl1.channel=='36')
live.wl1.up=false;assert(c.display_settings(cfg,'IDLE',false,live).wl1.channel=='100')
assert(c.display_settings(cfg,'IDLE',false,live).wl1.key==nil)
print('WIFI_ACTIVE_CHANNEL_DISPLAY_DRAFT_TRANSACTION_AND_CONFIG_PRESERVATION_PASSED')
