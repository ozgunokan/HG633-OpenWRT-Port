module('luci.model.hg633theme',package.seeall)
local fs=require 'nixio.fs'
local app=require 'luci.model.hg633upgrade'
configdir='/etc/hg633/theme-config'
function defaults() return {mode='light'} end
function validate(c)
 if type(c)~='table' or (c.mode~='light' and c.mode~='dark' and c.mode~='auto') then return nil,'Choose Light, Dark or Automatic' end
 for k in pairs(c) do if k~='mode' then return nil,'Unknown theme setting' end end
 return true
end
function read()
 local c={mode=(fs.readfile(configdir..'/theme') or ''):match('^(%a+)\n?$')}
 return validate(c) and c or defaults()
end
function encode(c) assert(validate(c));return c.mode..'\n' end
function configure(c) assert(validate(c));app.mkdir(configdir);app.atomic(configdir..'/theme',encode(c));return read() end
