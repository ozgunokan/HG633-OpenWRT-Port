-- Verify receiver-side rejection without touching the running updater.
package.preload['nixio.fs']=function()return {} end
package.preload['nixio']=function()return {} end
package.preload['luci.sys']=function()return {} end
package.preload['luci.model.hg633upgradejson']=function()return {} end
assert(loadfile(arg[1] or 'main/payload/usr/lib/lua/luci/model/hg633upgrade.lua'))()
local m=package.loaded['luci.model.hg633upgrade']
assert(not m.allowed('usr/share/hg633-routing/wifi-rf.json'))
assert(not m.allowed('etc/hg633/wifi-config/wireless'))
assert(not m.allowed('usr/share/hg633-routing/../wifi-rf.json'))
assert(m.allowed('usr/share/hg633-routing/wifi.sh'))
assert(m.allowed('usr/lib/lua/luci/model/hg633dsl.lua'))
assert(m.allowed('lib/modules/hg633_factory_ro.ko'))
assert(not m.allowed('lib/modules/foreign.ko'))
assert(not m.allowed('etc/hg633/wifi-rf/profile.json'))
print('UPDATE_PRIVATE_INPUT_REJECTION_PASSED')
