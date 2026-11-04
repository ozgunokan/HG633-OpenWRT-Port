local fs=require'nixio.fs'
local src=assert(arg[1]);assert(loadfile(src))()
local m=require'luci.model.hg633zapret';local c=m.read();assert(m.validate(c))
local rules=table.concat(m.rule_commands(c,'pppoe-wan',6),'\n')
assert(rules:find('fc00::/7',1,true) and rules:find('fe80::/10',1,true) and rules:find('ff00::/8',1,true))
assert(not rules:find('192.168.',1,true));assert(rules:find('--queue-num 200',1,true));assert(rules:find('0x40000000/0x40000000',1,true))
assert(rules:find('-I FORWARD 1 -i pppoe-wan',1,true));assert(not rules:find('-I PREROUTING',1,true))
assert(table.concat(m.rule_commands(c,'pppoe-wan'),'\n'):find('192.168.0.0/16',1,true))
print('ZAPRET_IPV6_RULES_FAMILY_AND_RECURSION_GUARD_PASSED')
