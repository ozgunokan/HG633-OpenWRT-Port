module("luci.controller.hg633addon_home_panel", package.seeall)
-- HG633 add-on hg633-addon-home-panel: Status > Home network.
-- Read-only status plus the per-device Internet block (IPv4, routed traffic).

function index()
	entry({"admin", "status", "hg633addon_home_panel"}, template("hg633addon_home_panel/panel"), _("Home network"), 15)
	entry({"admin", "status", "hg633addon_home_panel", "status"}, call("action_status")).leaf = true
	entry({"admin", "status", "hg633addon_home_panel", "action"}, call("action_do")).leaf = true
end

local fs = require "nixio.fs"
local function read(p) return fs.readfile(p) or "" end
local function sh(c) local h = io.popen(c); if not h then return "" end; local s = h:read("*a") or ""; h:close(); return s end
local function model() return require "luci.model.hg633addon_home_panel" end
local function trim(s) return model().trim(s) end

local function json(t, code)
	local http = require "luci.http"
	if code then http.status(code) end
	http.header("Cache-Control", "no-store")
	http.prepare_content("application/json")
	http.write(require("luci.hg633json").encode(t))
end

-- Byte counters from /proc/net/dev (the vendor layout has extra rx fields).
local function devcounters()
	local m = {}
	for line in read("/proc/net/dev"):gmatch("[^\n]+") do
		local iface, rest = line:match("^%s*([%w_%.%-]+):%s*(.*)$")
		if iface then
			local n = {}
			for x in rest:gmatch("(%d+)") do n[#n + 1] = tonumber(x) end
			local tx = (#n >= 19) and 10 or 9
			if #n >= tx then m[iface] = { rx = n[1], tx = n[tx], rxp = n[2], txp = n[tx + 1] } end
		end
	end
	return m
end

local function meminfo()
	local s = read("/proc/meminfo")
	local function g(k) return tonumber(s:match(k .. ":%s*(%d+)")) or 0 end
	local t = g("MemTotal")
	local used = math.max(0, t - g("MemFree") - g("Buffers") - g("Cached"))
	return { total = t, used = used, pct = t > 0 and math.floor(used * 100 / t) or 0 }
end

local function cpuinfo(run)
	local v = {}
	for x in (read("/proc/stat"):match("^cpu%s+([%d%s]+)") or ""):gmatch("%d+") do v[#v + 1] = tonumber(x) end
	if #v < 5 then return { pct = 0 } end
	local idle, total = v[4] + v[5], 0
	for _, x in ipairs(v) do total = total + x end
	local lt, li = read(run .. "/cpu.prev"):match("(%d+)%s+(%d+)")
	fs.writefile(run .. "/cpu.prev", total .. " " .. idle)
	lt, li = tonumber(lt), tonumber(li)
	if not lt or total <= lt then return { pct = 0 } end
	local pct = math.floor((1 - (idle - li) / (total - lt)) * 100 + 0.5)
	return { pct = math.max(0, math.min(100, pct)) }
end

local function storageinfo()
	local out = {}
	for _, mount in ipairs({ "/", "/tmp", "/mnt/hg633-usb" }) do
		local blocks, used, avail, pct, mp = sh("df -k " .. mount .. " 2>/dev/null"):match("\n%S+%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%%%s+(%S+)")
		if blocks and mp == mount then out[#out + 1] = { total = tonumber(blocks), used = tonumber(used), avail = tonumber(avail), pct = tonumber(pct), mount = mp } end
	end
	return out
end

local function waninfo(m)
	local state = trim(read("/tmp/hg633-routing/wan.state"))
	local dev = m.wan_device()
	local out = { state = state, device = dev or "", bridged = state == "BRIDGED", ip = "", gw = "", dns = "" }
	if dev and not out.bridged then
		local text = sh("ifconfig " .. dev .. " 2>/dev/null")
		out.ip = text:match("inet addr:(%S+)") or ""
		for line in read("/proc/net/route"):gmatch("[^\n]+") do
			local d, dst, gw = line:match("^(%S+)%s+(%x+)%s+(%x+)")
			if d == dev and dst == "00000000" and gw ~= "00000000" then
				local a, b, c, e = gw:match("(%x%x)(%x%x)(%x%x)(%x%x)")
				out.gw = tonumber(e, 16) .. "." .. tonumber(c, 16) .. "." .. tonumber(b, 16) .. "." .. tonumber(a, 16)
			end
		end
		if out.gw == "" then out.gw = text:match("P%-t%-P:(%S+)") or "" end
	end
	if not out.bridged then
		local ok, d = pcall(function() return require("luci.model.hg633dnsinfo").info() end)
		if ok and d then
			local list = {}
			for _, x in ipairs(d.servers4 or {}) do list[#list + 1] = x end
			for _, x in ipairs(d.servers6 or {}) do list[#list + 1] = x end
			out.dns = d.summary .. (#list > 0 and (": " .. table.concat(list, " ")) or "")
		end
	end
	return out
end

local function lanaddr()
	local text = sh("ifconfig br-lan 2>/dev/null")
	return text:match("inet addr:(%S+)") or "", text:match("Mask:(%S+)") or ""
end

local function stations()
	local res = {}
	for _, dev in ipairs({ "wl0", "wl1", "wl0.1", "wl1.1" }) do
		local cur
		for line in read("/proc/" .. dev .. "/sta_info"):gmatch("[^\n]+") do
			local hw = line:match("^%s*hwaddr:%s*(%x+)")
			if hw then
				cur = { mac = hw:lower():gsub("(%x%x)(%x%x)(%x%x)(%x%x)(%x%x)(%x%x)", "%1:%2:%3:%4:%5:%6"), dev = dev,
					band = dev:sub(1, 3) == "wl1" and "5 GHz" or "2.4 GHz", guest = dev:find(".", 1, true) ~= nil }
				res[#res + 1] = cur
			elseif cur then
				local k, v = line:match("^%s*([%w_]+):%s*(.-)%s*$")
				if k == "rssi" then cur.rssi = tonumber(v:match("%-?%d+"))
				elseif k == "link_time" then cur.link_time = v
				elseif k == "tx_bytes" then cur.tx_bytes = tonumber(v)
				elseif k == "rx_bytes" then cur.rx_bytes = tonumber(v)
				elseif k == "current_tx_rate" then cur.tx_rate = tonumber(v:match("([%d%.]+)%s*$"))
				elseif k == "current_rx_rate" then cur.rx_rate = tonumber(v:match("([%d%.]+)%s*$")) end
			end
		end
	end
	return res
end

local function wifiinfo()
	local res = { radios = {}, stations = stations() }
	for _, dev in ipairs({ "wl0", "wl1" }) do
		if fs.access("/proc/" .. dev .. "/mib_all") then
			local ssid = read("/proc/" .. dev .. "/mib_all"):match("dot11DesiredSSID:%s*%([^%)]-%)%s*([^\r\n]*)") or ""
			local flags = tonumber(trim(read("/sys/class/net/" .. dev .. "/flags")):match("0x(%x+)") or "0", 16) or 0
			local n = 0
			for _, s in ipairs(res.stations) do if s.dev:sub(1, 3) == dev then n = n + 1 end end
			res.radios[#res.radios + 1] = { band = dev == "wl1" and "5 GHz" or "2.4 GHz", ssid = ssid, device = dev,
				channel = tonumber(read("/proc/" .. dev .. "/mib_rf"):match("dot11channel:%s*(%d+)")), up = flags % 2 == 1, stations = n }
		end
	end
	return res
end

-- KSZ8041 BMSR bit 2 = link up; latch-low, so the first read is discarded.
local function portsinfo(run)
	local cache, cached = run .. "/ports", {}
	local st = fs.stat(cache)
	local fresh = st and os.time() - st.mtime < 4
	if fresh then for k, v in read(cache):gmatch("(%d)=(%a+)") do cached[tonumber(k)] = v end end
	local out, lines = {}, {}
	for phy = 1, 4 do
		local link = cached[phy]
		if not fresh then
			local cmd = "/v/hc /v/cli/api/ecs/mdio/read_inner -v phy_addr " .. phy .. " reg_addr 1 2>/dev/null"
			sh(cmd)
			local n = tonumber(sh(cmd):match("alias%(data%s*%)%s*=%s*(%x+)") or "", 16)
			link = (not n or n == 65535) and "unknown" or (math.floor(n / 4) % 2 == 1 and "up" or "down")
			lines[#lines + 1] = phy .. "=" .. link
		end
		out[#out + 1] = { port = "LAN" .. phy, iface = "eth0." .. (phy + 1), link = link }
	end
	if not fresh then fs.writefile(cache, table.concat(lines, "\n")) end
	return out
end

local function usbinfo()
	local out = {}
	for dev in (fs.dir("/sys/bus/usb/devices") or function() end) do
		if dev:match("^%d+%-%d+$") then
			local p = "/sys/bus/usb/devices/" .. dev .. "/"
			out[#out + 1] = { dev = dev, product = trim(read(p .. "product")), manufacturer = trim(read(p .. "manufacturer")), speed = trim(read(p .. "speed")) }
		end
	end
	return { devices = out, storage_mounted = read("/proc/mounts"):find(" /mnt/hg633-usb ", 1, true) ~= nil }
end

local function clientsinfo(blocked)
	local leases, byip = {}, {}
	for line in read("/tmp/hg633-routing/lan.leases"):gmatch("[^\n]+") do
		local mac, ip, name = line:match("^%d+%s+(%S+)%s+(%S+)%s+(%S+)")
		if mac then leases[mac:lower()] = { ip = ip, name = name ~= "*" and name or "" } end
	end
	for _, e in ipairs(blocked) do byip[e.ip] = true end
	local conns = {}
	for line in read("/proc/net/nf_conntrack"):gmatch("[^\n]+") do
		local src = line:match("src=(%d+%.%d+%.%d+%.%d+)")
		if src then conns[src] = (conns[src] or 0) + 1 end
	end
	local list, seen = {}, {}
	for line in read("/proc/net/arp"):gmatch("[^\n]+") do
		local ip, flags, mac, dev = line:match("^(%d+%.%d+%.%d+%.%d+)%s+%S+%s+(%S+)%s+(%S+)%s+%S+%s+(%S+)")
		if ip and dev == "br-lan" and mac ~= "00:00:00:00:00:00" then
			mac = mac:lower(); seen[mac] = true
			local l = leases[mac]
			list[#list + 1] = { ip = ip, mac = mac, name = l and l.name or "", online = flags == "0x2", source = "arp", conns = conns[ip] or 0, blocked = byip[ip] == true }
		end
	end
	for mac, l in pairs(leases) do
		if not seen[mac] then
			list[#list + 1] = { ip = l.ip, mac = mac, name = l.name, online = false, source = "lease", conns = conns[l.ip] or 0, blocked = byip[l.ip] == true }
		end
	end
	for _, e in ipairs(blocked) do
		local found = false
		for _, c in ipairs(list) do if c.ip == e.ip then found = true end end
		if not found then list[#list + 1] = { ip = e.ip, mac = "", name = e.name, online = false, source = "block", conns = 0, blocked = true } end
	end
	local function n(ip) local a, b, c, d = ip:match("(%d+)%.(%d+)%.(%d+)%.(%d+)"); return ((tonumber(a) * 256 + tonumber(b)) * 256 + tonumber(c)) * 256 + tonumber(d) end
	table.sort(list, function(a, b) if a.online ~= b.online then return a.online end; return n(a.ip) < n(b.ip) end)
	return list
end

local function rates(run, dc, dev)
	local now = os.time()
	local prev = {}
	for name, rx, tx in read(run .. "/rates"):gmatch("(%S+) (%d+) (%d+)\n") do prev[name] = { rx = tonumber(rx), tx = tonumber(tx) } end
	local pts = tonumber(read(run .. "/rates"):match("^ts=(%d+)")) or 0
	local lines = { "ts=" .. now }
	local out = {}
	for name, c in pairs(dc) do
		lines[#lines + 1] = name .. " " .. c.rx .. " " .. c.tx
		local p = prev[name]
		if p and pts > 0 then
			local dt = math.max(1, now - pts)
			out[name] = { rx_bps = math.floor(math.max(0, c.rx - p.rx) / dt), tx_bps = math.floor(math.max(0, c.tx - p.tx) / dt) }
		end
	end
	fs.writefile(run .. "/rates", table.concat(lines, "\n") .. "\n")
	return out
end

function action_status()
	local m = model()
	fs.mkdirr(m.RUN)
	local dc = devcounters()
	local wan = waninfo(m)
	local lanip, mask = lanaddr()
	local temp = require("luci.model.hg633temperature").snapshot()
	local ifaces = {}
	for name, c in pairs(dc) do
		if name ~= "lo" and not name:match("^tunl") and not name:match("^gre") and not name:match("^sit") then
			ifaces[#ifaces + 1] = { name = name, rx = c.rx, tx = c.tx, rxp = c.rxp, txp = c.txp }
		end
	end
	table.sort(ifaces, function(a, b) return a.name < b.name end)
	local la, lb, lc = read("/proc/loadavg"):match("^(%S+)%s+(%S+)%s+(%S+)")
	local blocked = m.blocks()
	json({
		ok = true,
		hostname = trim(read("/proc/sys/kernel/hostname")),
		uptime = math.floor(tonumber(read("/proc/uptime"):match("^[%d%.]+")) or 0),
		mem = meminfo(), cpu = cpuinfo(m.RUN), load = { la or "-", lb or "-", lc or "-" },
		temp = { ok = temp.available == true, c = type(temp.celsius) == "number" and math.floor(temp.celsius * 10 + 0.5) / 10 or nil },
		storage = storageinfo(), wan = wan, lan = { ip = lanip, mask = mask },
		wifi = wifiinfo(), ifaces = ifaces, ports = portsinfo(m.RUN), usb = usbinfo(),
		clients = clientsinfo(blocked), rates = rates(m.RUN, dc, wan.device), block = blocked
	})
end

function action_do()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	if not (http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root" and ctx.urltoken
		and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok) then
		return json({ ok = false, error = "Request refused (session expired?)." }, 403)
	end
	local m = model()
	local act = http.formvalue("act") or ""
	if act == "block" or act == "unblock" then
		local ip = trim(http.formvalue("ip"))
		if not m.ipv4(ip) then return json({ ok = false, error = "Invalid IPv4 address." }, 400) end
		if ip == (lanaddr()) then return json({ ok = false, error = "The router itself cannot be blocked." }, 400) end
		local list = {}
		for _, e in ipairs(m.blocks()) do if e.ip ~= ip then list[#list + 1] = e end end
		if act == "block" then list[#list + 1] = { ip = ip, name = http.formvalue("name") } end
		local ok, err = pcall(function() m.save_blocks(list); m.apply() end)
		if not ok then return json({ ok = false, error = (tostring(err):gsub("^[^:]*:%d+: ", "")) }, 400) end
		return json({ ok = true, block = m.blocks() })
	elseif act == "ping" then
		local wan = waninfo(m)
		if not m.ipv4(wan.gw) then return json({ ok = false, error = "No gateway" }) end
		local avg = sh("ping -c 3 -W 1 " .. wan.gw .. " 2>/dev/null"):match("min/avg/max%s*=%s*[%d%.]+/([%d%.]+)/")
		return json({ ok = avg ~= nil, host = wan.gw, ms = tonumber(avg) })
	elseif act == "history" then
		local rng = http.formvalue("range")
		local secs = rng == "7d" and 604800 or 86400
		return json({ ok = true, range = rng == "7d" and "7d" or "24h", points = m.history(secs) })
	end
	json({ ok = false, error = "Unknown action." }, 400)
end
