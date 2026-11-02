-- A failed RF preflight must precede all radio/driver commands.
local source=assert(arg[1]);local calls=0;local attempts=0
package.loaded['nixio.fs']={}
package.loaded['luci.sys']={call=function()calls=calls+1;return 0 end,exec=function()calls=calls+1;return ''end}
package.loaded['luci.model.hg633wificaps']={}
package.loaded['luci.model.hg633rf']={provision=function()attempts=attempts+1;error('synthetic RF failure')end}
assert(loadfile(source))();local m=require'luci.model.hg633wifi';m.validate=function()return true end
assert(not pcall(m.program,{}));assert(attempts==1 and calls==0)
print('RF_FAILURE_PRECEDES_ALL_RADIO_COMMANDS_PASSED')
