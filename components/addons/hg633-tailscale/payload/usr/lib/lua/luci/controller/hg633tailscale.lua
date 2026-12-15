module("luci.controller.hg633tailscale", package.seeall)
-- HG633 add-on hg633-tailscale (Services > Tailscale). Service control through
-- /usr/share/hg633-addons/hg633-tailscale/{start,stop} and /usr/sbin/hg633-tailscale.
-- Auth keys are write-only: passed to tailscale through a RAM file that is
-- removed at once, never stored in the settings or sent back to the browser.

local CFG = "/etc/config/hg633-tailscale"
local CTL = "/usr/share/hg633-addons/hg633-tailscale/"
local TOOL = "/usr/sbin/hg633-tailscale"
local RUN = "/tmp/hg633-tailscale/"
local DEFAULTS = { enabled = "0", hostname = "hg633", advertise_lan = "1", exit_node = "0", port = "41641" }

function index()
	entry({"admin", "services", "hg633tailscale"}, template("hg633tailscale/panel"), _("Tailscale"), 66)
	entry({"admin", "services", "hg633tailscale", "action"}, call("action")).leaf = true
end

local function json(data, code)
	local http = require "luci.http"
	if code then http.status(code) end
	http.header("Cache-Control", "no-store")
	http.prepare_content("application/json")
	http.write(require("luci.hg633json").encode(data))
end

function settings()
	local all = require("luci.model.hg633lan").uci_all("/etc/config", "hg633-tailscale") or {}
	local main = all.main or {}
	local out = {}
	for k, v in pairs(DEFAULTS) do out[k] = main[k] or v end
	return out
end

local function save(s)
	local fs = require "nixio.fs"
	local lines = { "config main 'main'" }
	for _, k in ipairs({ "enabled", "hostname", "advertise_lan", "exit_node", "port" }) do
		lines[#lines + 1] = "\toption " .. k .. " '" .. s[k] .. "'"
	end
	local tmp = CFG .. ".new"
	assert(fs.writefile(tmp, table.concat(lines, "\n") .. "\n"), "Could not write the settings.")
	fs.chmod(tmp, 600)
	assert(fs.rename(tmp, CFG), "Could not write the settings.")
end

local function alive(pidfile, pattern)
	local fs = require "nixio.fs"
	local pid = (fs.readfile(RUN .. pidfile) or ""):match("^%s*(%d+)")
	if not pid then return nil end
	local cmd = (fs.readfile("/proc/" .. pid .. "/cmdline") or ""):gsub("%z", " ")
	return cmd:find(pattern, 1, true) and pid or nil
end

local function lan_ip()
	local s = io.popen("ifconfig br-lan 2>/dev/null")
	local t = s and s:read("*a") or ""
	if s then s:close() end
	return t:match("inet addr:(%d+%.%d+%.%d+%.%d+)")
end

local function has_route()
	for line in io.lines("/proc/net/route") do
		local dest, mask = line:match("^%S+%s+(%x+)%s+%x+%s+%x+%s+%d+%s+%d+%s+%d+%s+(%x+)")
		if dest == "00000000" and mask == "00000000" then return true end
	end
	return false
end

local function list(v)
	local out = {}
	if type(v) == "table" then for _, x in ipairs(v) do if type(x) == "string" then out[#out + 1] = x end end end
	return out
end

local function has(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end

-- The firmware JSON reader has no null; tailscale prints null for empty lists.
-- Replace null outside strings with false (every field read here is type-checked).
local function denull(s)
	local out, pos = {}, 1
	while true do
		local q = s:find('"', pos, true)
		local chunk = s:sub(pos, q and q - 1 or #s):gsub("%f[%w]null%f[%W]", "false")
		out[#out + 1] = chunk
		if not q then break end
		local e = q + 1
		while true do
			local c = s:find('[\\"]', e)
			if not c then e = #s; break end
			if s:sub(c, c) == "\\" then e = c + 2 else e = c; break end
		end
		out[#out + 1] = s:sub(q, e)
		pos = e + 1
	end
	return table.concat(out)
end

local function cidr()
	local s = io.popen("ifconfig br-lan 2>/dev/null")
	local t = s and s:read("*a") or ""
	if s then s:close() end
	local ip, mask = t:match("inet addr:(%S+).-Mask:(%S+)")
	if not ip then return nil end
	local a, m, bits = {}, {}, 0
	for x in ip:gmatch("%d+") do a[#a + 1] = tonumber(x) end
	for x in mask:gmatch("%d+") do m[#m + 1] = tonumber(x) end
	local net = {}
	for i = 1, 4 do
		local r, b, x = 0, 128, m[i]
		while b >= 1 do
			if x >= b then x = x - b; bits = bits + 1; if math.floor(a[i] / b) % 2 == 1 then r = r + b end end
			b = b / 2
		end
		net[i] = r
	end
	return table.concat(net, ".") .. "/" .. bits
end

function status()
	local fs = require "nixio.fs"
	local s = settings()
	local tpid = alive("tailscaled.pid", "/usr/libexec/hg633-tailscale/tailscaled")
	local out = {
		settings = s,
		supervisor = alive("supervisor.pid", "hg633-tailscale --supervise") ~= nil,
		running = tpid ~= nil,
		internet = has_route(),
		lan = cidr(),
		lan_ip = lan_ip(),
		peers = {},
	}
	if tpid then
		out.rss_kb = tonumber(((fs.readfile("/proc/" .. tpid .. "/status") or ""):match("VmRSS:%s*(%d+)")))
		local p = io.popen(TOOL .. " status 2>/dev/null")
		local text = p and p:read("*a") or ""
		if p then p:close() end
		local ok, st = pcall(require("luci.model.hg633jsonlib").decode, denull(text))
		if ok and type(st) == "table" then
			out.state = st.BackendState
			out.auth_url = type(st.AuthURL) == "string" and st.AuthURL:match("^https://login%.tailscale%.com/[%w/%-_]+$") or nil
			out.health = list(st.Health)
			out.tailnet = type(st.CurrentTailnet) == "table" and st.CurrentTailnet.Name or nil
			local me = type(st.Self) == "table" and st.Self or {}
			out.name = me.HostName
			out.dns_name = type(me.DNSName) == "string" and me.DNSName:gsub("%.$", "") or nil
			out.ips = list(me.TailscaleIPs)
			local allowed, primary = list(me.AllowedIPs), list(me.PrimaryRoutes)
			out.route_ok = out.lan and (has(primary, out.lan) or has(allowed, out.lan)) or false
			out.exit_ok = has(allowed, "0.0.0.0/0")
			if type(st.Peer) == "table" then
				for _, peer in pairs(st.Peer) do
					if type(peer) == "table" then
						local ips = list(peer.TailscaleIPs)
						out.peers[#out.peers + 1] = {
							name = type(peer.HostName) == "string" and peer.HostName or "?",
							os = type(peer.OS) == "string" and peer.OS or "",
							ip = ips[1] or "",
							online = peer.Online == true,
							direct = type(peer.CurAddr) == "string" and peer.CurAddr ~= "",
							relay = type(peer.Relay) == "string" and peer.Relay or "",
							exit = peer.ExitNodeOption == true,
						}
					end
				end
				table.sort(out.peers, function(a, b)
					if a.online ~= b.online then return a.online end
					return a.name:lower() < b.name:lower()
				end)
			end
		end
	end
	-- Supervisor notes from the log, then tailscaled's current health
	-- warnings (old health lines in the log may no longer apply).
	local log = fs.readfile(RUN .. "log") or ""
	local errs = {}
	for line in log:gmatch("[^\n]+") do
		if line:find("hg633-tailscale:", 1, true) or line:find("[unexpected]", 1, true) then
			errs[#errs + 1] = line:gsub("%s+$", ""):sub(1, 240)
		end
	end
	while #errs > 4 do table.remove(errs, 1) end
	-- The supervisor runs but tailscaled is not up: say why, instead of only
	-- "Starting" (a full RAM disk or a broken program file leave no other trace).
	if out.supervisor and not out.running then
		if not fs.access("/usr/libexec/hg633-tailscale/tailscaled", "x") then
			errs[#errs + 1] = "The tailscaled program is missing or not executable. Reinstall the add-on."
		end
		local d = io.popen("df -k /tmp 2>/dev/null")
		local t = d and d:read("*a") or ""
		if d then d:close() end
		local avail = tonumber(t:match("\n%S+%s+%d+%s+%d+%s+(%d+)"))
		if avail and avail < 2048 then
			errs[#errs + 1] = "The RAM disk /tmp is almost full (" .. avail .. " KB free). Tailscale cannot start."
		end
		local tail = {}
		for line in log:gmatch("[^\n]+") do
			if not line:find("hg633-tailscale:", 1, true) then tail[#tail + 1] = line:gsub("%s+$", ""):sub(1, 240) end
		end
		for i = math.max(1, #tail - 3), #tail do errs[#errs + 1] = tail[i] end
		if log == "" then errs[#errs + 1] = "tailscaled has not written any output yet." end
	end
	for _, h in ipairs(out.health or {}) do
		-- accept-routes stays off on purpose: with userspace networking the
		-- router cannot use other nodes' routes.
		if not h:find("--accept-routes is false", 1, true) then errs[#errs + 1] = h:sub(1, 240) end
	end
	out.errors = errs
	return out
end

local function restart(on)
	local sys = require "luci.sys"
	sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1")
	if on then sys.call("/bin/sh " .. CTL .. "start >/dev/null 2>&1") end
end

function action()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	local sys = require "luci.sys"
	if not (http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root" and ctx.urltoken
		and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok) then
		return json({ error = "Request refused (session expired?)." }, 403)
	end
	local act = http.formvalue("act")
	local ok, res = pcall(function()
		if act == "status" then return status() end
		if act == "save" then
			local s = settings()
			local old = s.enabled
			s.enabled = http.formvalue("enabled") == "1" and "1" or "0"
			s.advertise_lan = http.formvalue("advertise_lan") == "1" and "1" or "0"
			s.exit_node = http.formvalue("exit_node") == "1" and "1" or "0"
			local h = (http.formvalue("hostname") or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
			if h == "" then h = "hg633" end
			assert(#h <= 63 and h:match("^[a-z0-9][a-z0-9-]*$") and not h:match("%-$"), "Invalid device name: use letters, digits and '-'.")
			s.hostname = h
			local port = tonumber(http.formvalue("port") or "")
			assert(port and port >= 1024 and port <= 65535 and port == math.floor(port), "Invalid port (1024-65535).")
			local port_changed = s.port ~= tostring(port)
			s.port = tostring(port)
			save(s)
			if s.enabled ~= old or port_changed then
				restart(s.enabled == "1")
			elseif s.enabled == "1" then
				sys.call("/bin/sh " .. TOOL .. " apply >/dev/null 2>&1")
			end
			return status()
		end
		if act == "login" then
			assert(alive("tailscaled.pid", "/usr/libexec/hg633-tailscale/tailscaled"), "Tailscale is not running. Enable it and save first.")
			local key = (http.formvalue("authkey") or ""):gsub("%s+", "")
			local file = ""
			if key ~= "" then
				assert(#key <= 256 and key:match("^tskey%-[%w%-_]+$"), "Invalid auth key (tskey-...).")
				local fs = require "nixio.fs"
				file = RUN .. "authkey." .. tostring(os.time())
				fs.writefile(file, key)
				fs.chmod(file, 600)
			end
			sys.call("/bin/sh " .. TOOL .. " login " .. file .. " >/dev/null 2>&1")
			sys.call("sleep 3")
			return status()
		end
		if act == "logout" then
			sys.call("/bin/sh " .. TOOL .. " logout >/dev/null 2>&1")
			return status()
		end
		if act == "restart" then
			restart(settings().enabled == "1")
			return status()
		end
		error("Unknown action.")
	end)
	if not ok then return json({ error = (tostring(res):gsub("^[^:]*:%d+: ", "")) }, 400) end
	json(res)
end
