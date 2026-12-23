module("luci.model.hg633addon_wol", package.seeall)
-- HG633 add-on hg633-addon-wol: Wake-on-LAN magic packets for the LAN.
--
-- The packet is a UDP broadcast on br-lan. The socket is bound to br-lan:
-- an unbound broadcast to 255.255.255.255 follows the default route, so it
-- would leave through the WAN, or fail when there is no default route (DSL
-- bridge mode). A sleeping device drops out of the ARP table, so the list
-- also has the DHCP leases and the devices saved by the user.
-- Settings: /etc/config/hg633-addon-wol (in backups).

local fs = require "nixio.fs"
local nixio = require "nixio"

CFG = "/etc/config/hg633-addon-wol"
LEASES = "/tmp/hg633-routing/lan.leases"
ARP = "/proc/net/arp"
LAN = "br-lan"
MAXSAVED = 32

local function read(p) return fs.readfile(p) or "" end

-- aa:bb:cc:dd:ee:ff, aa-bb-cc-dd-ee-ff, aabb.ccdd.eeff or aabbccddeeff;
-- nil for anything else and for addresses that are not one device.
function parse_mac(s)
	s = tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local hex
	if s:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then hex = s:gsub(":", "")
	elseif s:match("^%x%x%-%x%x%-%x%x%-%x%x%-%x%x%-%x%x$") then hex = s:gsub("%-", "")
	elseif s:match("^%x%x%x%x%.%x%x%x%x%.%x%x%x%x$") then hex = s:gsub("%.", "")
	elseif #s == 12 and s:match("^%x+$") then hex = s end
	if not hex or hex == "000000000000" or tonumber(hex:sub(1, 2), 16) % 2 == 1 then return nil end
	return (hex:gsub("(%x%x)", "%1:"):sub(1, 17))
end

function packet(mac)
	local raw = parse_mac(mac):gsub("(%x%x):?", function(b) return string.char(tonumber(b, 16)) end)
	return string.rep("\255", 6) .. string.rep(raw, 16)
end

function wake(text)
	local mac = parse_mac(text)
	assert(mac, "Invalid MAC address.")
	local pkt = packet(mac)
	local s = assert(nixio.socket("inet", "dgram"), "Could not send the packet.")
	local sent = 0
	if s:setsockopt("socket", "broadcast", 1) and s:setsockopt("socket", "bindtodevice", LAN) then
		-- UDP gives no confirmation: send three times.
		for i = 1, 3 do
			if s:sendto(pkt, "255.255.255.255", 9) == #pkt then sent = sent + 1 end
			if i < 3 then nixio.nanosleep(0, 100000000) end
		end
	end
	s:close()
	assert(sent > 0, "Could not send the packet.")
	return mac
end

-- Text for a name: no control characters, quotes or backslashes.
function clean_name(s)
	s = tostring(s or ""):gsub("[%z\1-\31\127'\"\\]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if #s > 48 then s = s:sub(1, 48):gsub("[\192-\255][\128-\191]*$", "") end
	return s
end

function saved()
	local out = {}
	for mac, name in read(CFG):gmatch("list%s+device%s+'(%x%x:%x%x:%x%x:%x%x:%x%x:%x%x) ?([^'\n]*)'") do
		if parse_mac(mac) and #out < MAXSAVED then out[#out + 1] = { mac = parse_mac(mac), name = clean_name(name) } end
	end
	return out
end

local function store(list)
	local lines = { "config main 'main'" }
	for _, d in ipairs(list) do lines[#lines + 1] = "\tlist device '" .. d.mac .. (d.name ~= "" and " " .. d.name or "") .. "'" end
	assert(fs.writefile(CFG .. ".new", table.concat(lines, "\n") .. "\n") and fs.rename(CFG .. ".new", CFG), "Could not save.")
end

function remember(text, name)
	local mac = parse_mac(text)
	assert(mac, "Invalid MAC address.")
	local list, found = saved(), false
	name = clean_name(name)
	for _, d in ipairs(list) do if d.mac == mac then found = true; d.name = name end end
	if not found then
		assert(#list < MAXSAVED, "At most 32 devices can be saved.")
		list[#list + 1] = { mac = mac, name = name }
	end
	store(list)
end

function forget(text)
	local mac, list = parse_mac(text), {}
	assert(mac, "Invalid MAC address.")
	for _, d in ipairs(saved()) do if d.mac ~= mac then list[#list + 1] = d end end
	store(list)
end

local function ipkey(ip)
	local a, b, c, d = tostring(ip):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	return a and string.format("%03d%03d%03d%03d", a, b, c, d) or "~"
end

-- Saved devices first, then the rest by address.
function devices()
	local by, out = {}, {}
	local function get(mac)
		if not by[mac] then by[mac] = { mac = mac, ip = "", name = "", online = false, saved = false }; out[#out + 1] = by[mac] end
		return by[mac]
	end
	for _, d in ipairs(saved()) do local e = get(d.mac); e.saved = true; e.name = d.name end
	for line in read(LEASES):gmatch("[^\n]+") do
		local mac, ip, name = line:match("^%d+%s+(%S+)%s+(%d+%.%d+%.%d+%.%d+)%s+(%S+)")
		mac = parse_mac(mac)
		if mac then
			local e = get(mac)
			e.ip = ip
			if e.name == "" and name ~= "*" then e.name = clean_name(name) end
		end
	end
	for line in read(ARP):gmatch("[^\n]+") do
		local ip, flags, mac, dev = line:match("^(%d+%.%d+%.%d+%.%d+)%s+%S+%s+(%S+)%s+(%S+)%s+%S+%s+(%S+)")
		mac = parse_mac(mac)
		if mac and dev == LAN and flags ~= "0x0" then
			local e = get(mac)
			if not e.online then e.ip = ip; e.online = true end
		end
	end
	table.sort(out, function(a, b)
		if a.saved ~= b.saved then return a.saved end
		local x, y = ipkey(a.ip), ipkey(b.ip)
		if x ~= y then return x < y end
		return a.mac < b.mac
	end)
	return out
end
