-- Device test for hg633-addon-wol (needs nixio: run on the router). Uses its own files, sends nothing.
-- lua addon-wol.lua [/usr/lib/lua/luci/model/hg633addon_wol.lua]
local fs=require'nixio.fs'
dofile(arg[1] or '/usr/lib/lua/luci/model/hg633addon_wol.lua')
local m=assert(package.loaded['luci.model.hg633addon_wol']);local n=0
local function check(v,msg) assert(v,msg);n=n+1 end
local M='02:1a:2b:3c:4d:5e'
for _,s in ipairs{M,'02-1A-2B-3C-4D-5E','021a.2b3c.4d5e','021A2B3C4D5E',' '..M..' '} do check(m.parse_mac(s)==M,'accepted '..s) end
for _,s in ipairs{'','x','zz '..M,M..':00','02:1a-2b:3c:4d:5e','02:1a:2b:3c:4d','00:00:00:00:00:00','ff:ff:ff:ff:ff:ff','01:00:5e:00:00:01',M..'\n'..M} do check(m.parse_mac(s)==nil,'refused '..s) end
check(m.parse_mac(nil)==nil,'nil refused')
local p=m.packet(M);check(#p==102 and p:sub(1,6)==('\255'):rep(6) and p:sub(7,12)=='\2\26\43\60\77\94' and p:sub(-6)==p:sub(7,12),'packet layout')
local d='/tmp/hg633-wol-test';fs.mkdir(d)
m.CFG,m.LEASES,m.ARP=d..'/cfg',d..'/leases',d..'/arp'
fs.writefile(m.LEASES,'1 '..M..' 192.168.50.175 PC 01\n2 02:00:00:00:00:02 192.168.50.20 * *\n')
fs.writefile(m.ARP,'IP address HW type Flags HW address Mask Device\n192.168.50.175 0x1 0x2 '..M..' * br-lan\n192.168.50.9 0x1 0x2 02:00:00:00:00:09 * eth0.2\n192.168.50.30 0x1 0x0 02:00:00:00:00:30 * br-lan\n')
local l=m.devices();check(#l==2 and l[1].ip=='192.168.50.20' and not l[1].online and l[2].online and l[2].name=='PC','leases and LAN ARP only')
m.remember('02-00-00-00-00-07',"T\195\188rk'\n\"x\\");l=m.devices()
check(#l==3 and l[1].saved and l[1].mac=='02:00:00:00:00:07' and l[1].name=='T\195\188rk x','saved first, name cleaned')
m.remember('020000000007','NAS');check(#m.saved()==1 and m.saved()[1].name=='NAS','rename keeps one entry')
for i=16,46 do m.remember(string.format('0200000000%02x',i),'') end
check(#m.saved()==32 and not pcall(m.remember,'020000000099',''),'limit')
m.forget('020000000007');check(#m.saved()==31,'removed')
for _,f in ipairs{'cfg','leases','arp'} do fs.unlink(d..'/'..f) end;fs.rmdir(d)
print('ADDON_WOL_OK '..n..' checks')
