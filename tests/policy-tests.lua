local p=assert(loadfile(arg[1]))()
local function wan(extra)
 local s={enabled=true,state='CONNECTED',link=true,up=true,ip='10.1.2.3',lease_ip='10.1.2.3',default_route=true}
 for k,v in pairs(extra or {})do s[k]=v end;return p.internet(s)
end
assert(wan())
for _,state in ipairs({'BOUND','STATIC'})do assert(wan({state=state}))end
for _,s in ipairs({{enabled=false},{state='CONNECTING'},{state='WAITING_FOR_LEASE'},{link=false},{up=false},{ip=''},{ip='0.0.0.0',lease_ip='0.0.0.0'},{ip='127.0.0.1',lease_ip='127.0.0.1'},{ip='169.254.1.2',lease_ip='169.254.1.2'},{ip='999.1.2.3',lease_ip='999.1.2.3'},{lease_ip='10.1.2.4'},{default_route=false}})do assert(not wan(s))end
assert(not p.internet({enabled=true,state='CONNECTED',lease_ip='10.1.2.3'}))
assert(p.wlan({{enabled=true,up=true},{enabled=false,up=false}}))
assert(p.wlan({{enabled=false,up=false},{enabled=true,up=true}}))
assert(not p.wlan({{enabled=false,up=true},{enabled=false,up=true}}))
assert(not p.wlan({{enabled=true,up=false},{enabled=true,up=false}}))
assert(not p.wlan({}))
print('LED_POLICY_OK: PPP/DHCP/static, stale state, missing IP, invalid IP, link loss, route loss, radio enable/up combinations')
