-- HG633 add-on hg633-addon-home-panel: settings, per-device Internet block
-- and the WAN traffic history shared by the panel and the background service.
module("luci.model.hg633addon_home_panel", package.seeall)
local fs = require "nixio.fs"

CFG = "/etc/config/hg633-addon-home-panel"
RUN = "/tmp/hg633-addon-home-panel"
LOG = RUN .. "/traffic.log"
CHAIN = "HG633_HOMEPANEL"
MAX_BLOCKS = 64

local function read(p) return fs.readfile(p) or "" end
local function sh(c) local h = io.popen(c); if not h then return "" end; local s = h:read("*a") or ""; h:close(); return s end
function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function ipv4(s)
	local a, b, c, d = (s or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then return false end
	for _, n in ipairs({ a, b, c, d }) do if tonumber(n) > 255 or (#n > 1 and n:sub(1, 1) == "0") then return false end end
	return true
end
function clean_name(s) return ((s or ""):gsub("[%c'\"\\]", ""):sub(1, 48)) end

-- Blocked devices: own small UCI-format file, parsed without libuci.
function blocks()
	local out, cur = {}, nil
	for line in read(CFG):gmatch("[^\n]+") do
		if line:match("^config%s") then
			cur = line:match("^config%s+block%s*$") and {} or nil
			if cur then out[#out + 1] = cur end
		elseif cur then
			local k, v = line:match("^%s*option%s+(%w+)%s+'([^']*)'")
			if k then cur[k] = v end
		end
	end
	local list = {}
	for _, e in ipairs(out) do if ipv4(e.ip) then list[#list + 1] = { ip = e.ip, name = e.name or "" } end end
	return list
end
function save_blocks(list)
	assert(#list <= MAX_BLOCKS, "At most 64 devices can be blocked.")
	local out = {}
	for _, e in ipairs(list) do
		assert(ipv4(e.ip), "Invalid IPv4 address.")
		out[#out + 1] = "config block\n\toption ip '" .. e.ip .. "'\n\toption name '" .. clean_name(e.name) .. "'\n\n"
	end
	if #out == 0 then fs.unlink(CFG); return end
	assert(fs.writefile(CFG .. ".new", table.concat(out)), "Could not save the block list.")
	assert(fs.rename(CFG .. ".new", CFG), "Could not save the block list.")
end

local function ipt(args) return os.execute("iptables " .. args .. " >/dev/null 2>&1") == 0 end
local function jump_first()
	local l = sh("iptables -L FORWARD -n --line-numbers 2>/dev/null")
	return (l:match("\n1%s+(%S+)") or "") == CHAIN, l:find(CHAIN, 1, true) ~= nil
end

-- LAN clients only lose routed (WAN) traffic; LAN-to-LAN stays on the bridge.
-- IPv4 only: this firmware has no ip6tables and no MAC match.
function apply()
	local list = blocks()
	if #list == 0 then
		while ipt("-D FORWARD -j " .. CHAIN) do end
		ipt("-F " .. CHAIN); ipt("-X " .. CHAIN)
		return
	end
	ipt("-N " .. CHAIN)
	ipt("-F " .. CHAIN)
	for _, e in ipairs(list) do
		ipt("-A " .. CHAIN .. " -i br-lan ! -o br-lan -s " .. e.ip .. " -j DROP")
		ipt("-A " .. CHAIN .. " -o br-lan ! -i br-lan -d " .. e.ip .. " -j DROP")
	end
	ensure()
end
-- The firewall may rebuild FORWARD; keep the jump in first place.
function ensure()
	if #blocks() == 0 then return end
	local first, present = jump_first()
	if first then return end
	if present then while ipt("-D FORWARD -j " .. CHAIN) do end end
	if not ipt("-L " .. CHAIN .. " -n") then return apply() end
	ipt("-I FORWARD 1 -j " .. CHAIN)
end

-- Device that carries Internet traffic: the IPv4 default route, or the DSL
-- bridge in bridge mode.
function wan_device()
	for line in read("/proc/net/route"):gmatch("[^\n]+") do
		local dev, dst, _, _, _, _, _, mask = line:match("^(%S+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%x+)")
		if dev and dst == "00000000" and mask == "00000000" and dev ~= "br-lan" then return dev end
	end
	if trim(read("/tmp/hg633-routing/wan.state")) == "BRIDGED" and fs.access("/sys/class/net/br-dsl") then return "br-dsl" end
end
function counters(dev)
	local rx = tonumber(trim(read("/sys/class/net/" .. dev .. "/statistics/rx_bytes")))
	local tx = tonumber(trim(read("/sys/class/net/" .. dev .. "/statistics/tx_bytes")))
	return rx, tx
end

-- One line every 5 minutes, at most 7 days, kept in RAM (lost on reboot).
function sample()
	local dev = wan_device(); if not dev then return end
	local rx, tx = counters(dev); if not rx then return end
	fs.mkdirr(RUN)
	local lines = {}
	for l in read(LOG):gmatch("[^\n]+") do lines[#lines + 1] = l end
	lines[#lines + 1] = os.time() .. " " .. rx .. " " .. tx .. " " .. dev
	local first = math.max(1, #lines - 2100 + 1)
	fs.writefile(LOG .. ".new", table.concat(lines, "\n", first) .. "\n")
	fs.rename(LOG .. ".new", LOG)
end

function history(secs)
	local rows = {}
	for line in read(LOG):gmatch("[^\n]+") do
		local t, rx, tx, dev = line:match("^(%d+)%s+(%d+)%s+(%d+)%s*(%S*)")
		if t then rows[#rows + 1] = { t = tonumber(t), rx = tonumber(rx), tx = tonumber(tx), dev = dev } end
	end
	local cut, pts, prev = os.time() - secs, {}, nil
	for _, r in ipairs(rows) do
		if prev and r.dev == prev.dev then
			local dt = r.t - prev.t
			if dt > 0 and dt < 3600 and r.t >= cut then
				pts[#pts + 1] = { t = r.t, rx = math.floor(math.max(0, r.rx - prev.rx) / dt), tx = math.floor(math.max(0, r.tx - prev.tx) / dt) }
			end
		end
		prev = r
	end
	if #pts > 360 then
		local out, bucket = {}, #pts / 360
		for i = 0, 359 do
			local a, b = math.floor(i * bucket) + 1, math.min(#pts, math.floor((i + 1) * bucket))
			if a <= b then
				local sr, st = 0, 0
				for j = a, b do sr = sr + pts[j].rx; st = st + pts[j].tx end
				out[#out + 1] = { t = pts[b].t, rx = math.floor(sr / (b - a + 1)), tx = math.floor(st / (b - a + 1)) }
			end
		end
		pts = out
	end
	return pts
end
