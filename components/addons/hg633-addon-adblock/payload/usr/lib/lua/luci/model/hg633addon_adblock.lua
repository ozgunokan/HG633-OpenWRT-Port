module("luci.model.hg633addon_adblock", package.seeall)
-- HG633 add-on hg633-addon-adblock: DNS ad and tracker blocking for the LAN.
--
-- hg633-adblockd listens on the LAN address, port 5391; a nat PREROUTING
-- rule (chain HG633_ADBLOCK, kept first) sends LAN DNS queries for the
-- router to it. Blocked names get NXDOMAIN, other queries go unchanged to
-- the router DNS on 127.0.0.1:53 (dnsmasq, DoH, NextDNS). The redirect is
-- added only after the filter answers a health query and is removed as
-- soon as it stops answering, so DNS falls back to the router directly.
--
-- The selected list is downloaded once a day with the bundled curl
-- (HTTPS, firmware CA bundle), compiled to one domain per line and kept in
-- /etc/hg633-addon-adblock/domains, so blocking starts at boot without a
-- download. Settings: /etc/config/hg633-addon-adblock (in backups).

local fs = require "nixio.fs"
local nixio = require "nixio"

ID = "hg633-addon-adblock"
CFG = "/etc/config/" .. ID
RUN = "/tmp/" .. ID
DATA = "/etc/" .. ID
LIB = "/usr/libexec/" .. ID
BIN = LIB .. "/hg633-adblockd"
CURL = LIB .. "/curl"
CA = "/usr/share/hg633-doh/ca-certificates.crt"
PORT = 5391
CHAIN = "HG633_ADBLOCK"
MAXDOMAINS = 300000
MAXCUSTOM = 500
MAXBYPASS = 64

LISTS = {
	{ id = "hagezi-light", name = "HaGeZi Light", size = "about 90 000 domains",
	  url = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/light-onlydomains.txt",
	  about = "Ads, trackers, malware; very few false blocks. Recommended." },
	{ id = "hagezi-normal", name = "HaGeZi Normal", size = "about 180 000 domains",
	  url = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/multi-onlydomains.txt",
	  about = "Blocks more; uses about twice the memory." },
	{ id = "oisd-small", name = "OISD Small", size = "about 70 000 domains",
	  url = "https://small.oisd.nl/domainswild2",
	  about = "Ads and trackers, tuned not to break sites." },
	{ id = "stevenblack", name = "StevenBlack Unified", size = "about 90 000 domains",
	  url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts",
	  about = "Classic hosts list of ads and malware." },
	{ id = "adaway", name = "AdAway", size = "about 6 500 domains",
	  url = "https://adaway.org/hosts.txt",
	  about = "Small list of mobile ad servers." },
}

local function listdef(id)
	for _, l in ipairs(LISTS) do if l.id == id then return l end end
end

local function read(p) return fs.readfile(p) or "" end
local function sh(c) local h = io.popen(c); if not h then return "" end; local s = h:read("*a") or ""; h:close(); return s end
local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

local function atomic(path, data, mode)
	local tmp = path .. ".new"
	assert(fs.writefile(tmp, data), "Could not write " .. path)
	if mode then fs.chmod(tmp, mode) end
	assert(fs.rename(tmp, path), "Could not write " .. path)
end

function valid_domain(d)
	return type(d) == "string" and #d >= 3 and #d <= 253 and d:find(".", 1, true) and not d:find("..", 1, true)
		and d:match("^[a-z0-9_][a-z0-9_%.%-]*[a-z0-9]$") and d:find("[a-z_%-]") and true or false
end

-- Domains from user text: one per line (or separated by spaces/commas);
-- returns the cleaned list or raises an error naming the bad entry.
function parse_domains(text)
	local out, seen = {}, {}
	for w in tostring(text or ""):lower():gmatch("[^%s,;]+") do
		w = w:gsub("^https?://", ""):gsub("/.*$", ""):gsub("^%*%.", ""):gsub("^%.+", ""):gsub("%.+$", "")
		assert(valid_domain(w), "Invalid domain: " .. w:sub(1, 64))
		if not seen[w] then seen[w] = true; out[#out + 1] = w end
	end
	assert(#out <= MAXCUSTOM, "At most " .. MAXCUSTOM .. " domains per list.")
	return out
end

-- One device address without leading zeros, or nil.
function valid_ip(v)
	local a, b, c, d = tostring(v or ""):match("^(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
	if not a then return nil end
	a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
	if a < 1 or a > 223 or a == 127 or b > 255 or c > 255 or d > 255 then return nil end
	return a .. "." .. b .. "." .. c .. "." .. d
end

-- Addresses of LAN devices that are not filtered, from user text.
function parse_ips(text)
	local out, seen = {}, {}
	for w in tostring(text or ""):gmatch("[^%s,;]+") do
		local ip = valid_ip(w)
		assert(ip, "Invalid IP address: " .. w:sub(1, 64))
		if not seen[ip] then seen[ip] = true; out[#out + 1] = ip end
	end
	assert(#out <= MAXBYPASS, "At most " .. MAXBYPASS .. " unfiltered devices.")
	return out
end

function settings()
	local all = require("luci.model.hg633lan").uci_all("/etc/config", ID) or {}
	local m = all.main or {}
	local function lst(v, valid)
		local out = {}
		if type(v) == "table" then for _, x in ipairs(v) do if valid(x) then out[#out + 1] = x end end
		elseif valid(v) then out[1] = v end
		return out
	end
	return {
		enabled = m.enabled == "1" and "1" or "0",
		list = listdef(m.list) and m.list or "hagezi-light",
		allow = lst(m.allow, valid_domain),
		block = lst(m.block, valid_domain),
		bypass = lst(m.bypass, valid_ip),
	}
end

function save(s)
	local lines = { "config main 'main'", "\toption enabled '" .. s.enabled .. "'", "\toption list '" .. s.list .. "'" }
	for _, d in ipairs(s.allow) do lines[#lines + 1] = "\tlist allow '" .. d .. "'" end
	for _, d in ipairs(s.block) do lines[#lines + 1] = "\tlist block '" .. d .. "'" end
	for _, ip in ipairs(s.bypass) do lines[#lines + 1] = "\tlist bypass '" .. ip .. "'" end
	atomic(CFG, table.concat(lines, "\n") .. "\n", 600)
end

function lan_ip()
	return sh("ifconfig br-lan 2>/dev/null"):match("inet addr:(%d+%.%d+%.%d+%.%d+)")
end

function has_route()
	for line in read("/proc/net/route"):gmatch("[^\n]+") do
		local dest, mask = line:match("^%S+%s+(%x+)%s+%x+%s+%x+%s+%d+%s+%d+%s+%d+%s+(%x+)")
		if dest == "00000000" and mask == "00000000" then return true end
	end
	return false
end

function daemon_pid()
	local pid = read(RUN .. "/daemon.pid"):match("^(%d+)")
	if pid and read("/proc/" .. pid .. "/cmdline"):gsub("%z", " "):find(BIN .. " -l", 1, true) then return tonumber(pid) end
end

local function write_custom(s)
	fs.mkdirr(RUN)
	atomic(RUN .. "/allow.txt", table.concat(s.allow, "\n") .. "\n")
	atomic(RUN .. "/block.txt", table.concat(s.block, "\n") .. "\n")
end

local function start_daemon(ip)
	local cmd = BIN .. " -l " .. ip .. " -p " .. PORT .. " -u 127.0.0.1:53 -b " .. DATA .. "/domains -b " .. RUN
		.. "/block.txt -a " .. RUN .. "/allow.txt -s " .. RUN .. "/stats -m " .. MAXDOMAINS
	os.execute(cmd .. " >" .. RUN .. "/daemon.log 2>&1 </dev/null & echo $! >" .. RUN .. "/daemon.pid")
	atomic(RUN .. "/daemon.ip", ip)
	nixio.nanosleep(1, 0)
end

local function stop_daemon()
	local pid = daemon_pid()
	if pid then
		nixio.kill(pid, 15)
		for _ = 1, 20 do if not daemon_pid() then break end; nixio.nanosleep(0, 100000000) end
		if daemon_pid() then nixio.kill(pid, 9) end
	end
	fs.unlink(RUN .. "/daemon.pid")
end

-- One DNS query for the health name; true when the filter answers it.
function health(ip)
	local s = nixio.socket("inet", "dgram")
	if not s then return false end
	local qn = ""
	for l in ("health.hg633-adblock.invalid"):gmatch("[^.]+") do qn = qn .. string.char(#l) .. l end
	local id = math.random(0, 255)
	s:sendto(string.char(id, 0x47, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0) .. qn .. "\0\0\1\0\1", ip, PORT)
	local ok = false
	local n = nixio.poll({ { fd = s, events = nixio.poll_flags("in") } }, 1500)
	if n and n > 0 then
		local r = s:recv(512)
		ok = r and #r >= 12 and r:byte(1) == id and r:byte(2) == 0x47 and r:byte(4) % 16 == 0 or false
	end
	s:close()
	return ok
end

local function ipt(args) return os.execute("iptables -t nat " .. args .. " >/dev/null 2>&1") == 0 end

local function jump_state()
	local first, count = nil, 0
	for line in sh("iptables -t nat -S PREROUTING 2>/dev/null"):gmatch("[^\n]+") do
		if line:match("^%-A PREROUTING ") then
			if not first then first = line end
			if line:find("-j " .. CHAIN, 1, true) then count = count + 1 end
		end
	end
	return first and first:find("-j " .. CHAIN, 1, true) and true or false, count
end

-- LAN queries for the router go to the filter; when the router DNS redirect
-- of hg633-doh is on (clients' own DNS servers sent to the router), all LAN
-- DNS is filtered, because that redirect is bypassed by the first match.
-- Devices in bypass leave the chain first and use the router DNS as before.
local function redirect_on(ip, bypass)
	local force = fs.access("/tmp/hg633-doh/nat-owned") and true or false
	local want = ip .. (force and " force" or "") .. (#bypass > 0 and " bypass " .. table.concat(bypass, " ") or "")
	-- The chain itself is checked too: a firewall rebuild may flush it.
	local rules, returns = 0, 0
	for line in sh("iptables -t nat -S " .. CHAIN .. " 2>/dev/null"):gmatch("[^\n]+") do
		if line:find("--to-destination " .. ip .. ":" .. PORT, 1, true) then rules = rules + 1 end
		if line:find("-j RETURN", 1, true) then returns = returns + 1 end
	end
	if read(RUN .. "/redirect") ~= want or rules ~= (force and 2 or 1) or returns ~= #bypass then
		-- iptables 1.4.6 here has no REDIRECT target; DNAT as hg633-doh does.
		local to = " -j DNAT --to-destination " .. ip .. ":" .. PORT
		ipt("-N " .. CHAIN)
		ipt("-F " .. CHAIN)
		local ok = true
		for _, b in ipairs(bypass) do ok = ok and ipt("-A " .. CHAIN .. " -s " .. b .. " -p udp --dport 53 -j RETURN") end
		ok = ok and ipt("-A " .. CHAIN .. " -p udp -d " .. ip .. " --dport 53" .. to)
		if ok and force then ok = ipt("-A " .. CHAIN .. " -p udp --dport 53" .. to) end
		if not ok then redirect_off(); return end
		atomic(RUN .. "/redirect", want)
	end
	local first, count = jump_state()
	if not first or count ~= 1 then
		for _ = 1, count do ipt("-D PREROUTING -i br-lan -j " .. CHAIN) end
		ipt("-I PREROUTING 1 -i br-lan -j " .. CHAIN)
	end
end

function redirect_off()
	for _ = 1, 8 do if not ipt("-D PREROUTING -i br-lan -j " .. CHAIN) then break end end
	ipt("-F " .. CHAIN)
	ipt("-X " .. CHAIN)
	fs.unlink(RUN .. "/redirect")
end

function redirect_active()
	local first = jump_state()
	return first and fs.access(RUN .. "/redirect") and true or false
end

function meta()
	local m = {}
	for k, v in read(DATA .. "/meta"):gmatch("(%w+)=([^\n]*)") do m[k] = v end
	return m
end

-- Download and compile the selected list; replaces the stored list only
-- when it changed. Returns true or raises an error with a short reason.
function update(s)
	s = s or settings()
	local l = listdef(s.list)
	fs.mkdirr(RUN)
	assert(fs.mkdir(RUN .. "/update.lock"), "An update is already running.")
	local ok, err = pcall(function()
		assert(os.time() > 1704067200, "The router clock is not set yet.")
		assert(has_route(), "The modem has no Internet route.")
		fs.unlink(RUN .. "/list.dl")
		local rc = os.execute(CURL .. " -fsSL --retry 2 --connect-timeout 20 --max-time 240 --max-filesize 16000000 --cacert " .. CA
			.. " -o " .. RUN .. "/list.dl " .. q(l.url) .. " >" .. RUN .. "/curl.log 2>&1")
		assert(rc == 0 and fs.access(RUN .. "/list.dl"), "Download failed: " .. (read(RUN .. "/curl.log"):match("curl: %(%d+%)[^\n]*") or "no answer"))
		local out = sh(BIN .. " -m " .. MAXDOMAINS .. " -c " .. RUN .. "/list.new " .. RUN .. "/list.dl 2>&1")
		fs.unlink(RUN .. "/list.dl")
		local n = tonumber(out:match("domains (%d+)"))
		assert(n and n >= 1000, "The downloaded list has too few domains.")
		fs.mkdirr(DATA)
		if read(DATA .. "/domains") ~= read(RUN .. "/list.new") then
			assert(fs.rename(RUN .. "/list.new", DATA .. "/domains") or
				(fs.writefile(DATA .. "/domains", read(RUN .. "/list.new")) and fs.unlink(RUN .. "/list.new")),
				"Could not store the list.")
		end
		fs.unlink(RUN .. "/list.new")
		atomic(DATA .. "/meta", "list=" .. l.id .. "\ntime=" .. os.time() .. "\ndomains=" .. n
			.. "\ntruncated=" .. (out:match("truncated (%d)") or "0") .. "\n")
		fs.unlink(RUN .. "/update.err")
		local pid = daemon_pid()
		if pid then nixio.kill(pid, 1) end
	end)
	fs.rmdir(RUN .. "/update.lock")
	fs.unlink(RUN .. "/list.dl")
	fs.unlink(RUN .. "/list.new")
	if not ok then
		err = tostring(err):gsub("^[^:]*:%d+: ", "")
		atomic(RUN .. "/update.err", os.time() .. " " .. err)
		error(err, 0)
	end
	return true
end

-- Start (or keep) everything for the current settings; stop when disabled.
function apply()
	local s = settings()
	if s.enabled ~= "1" then
		redirect_off()
		stop_daemon()
		return
	end
	fs.mkdirr(RUN)
	write_custom(s)
	if not fs.access(DATA .. "/domains") then fs.mkdirr(DATA); fs.writefile(DATA .. "/domains", "") end
	local ip = lan_ip()
	if not ip then redirect_off(); return end
	local pid = daemon_pid()
	if pid and read(RUN .. "/daemon.ip") ~= ip then redirect_off(); stop_daemon(); pid = nil end
	if pid then nixio.kill(pid, 1) else start_daemon(ip) end
	if health(ip) or health(ip) then redirect_on(ip, s.bypass) else redirect_off() end
end

function stop()
	redirect_off()
	stop_daemon()
end

-- Every 10 s from the service loop: keep the redirect first, fall back to
-- the router DNS when the filter does not answer, update the list daily.
local fails = 0
function ensure()
	local s = settings()
	if s.enabled ~= "1" then
		if daemon_pid() or fs.access(RUN .. "/redirect") then stop() end
		return
	end
	local ip = lan_ip()
	if not ip then redirect_off(); return end
	if not daemon_pid() or read(RUN .. "/daemon.ip") ~= ip then
		redirect_off(); stop_daemon(); write_custom(s); start_daemon(ip); fails = 0
	end
	if health(ip) then
		fails = 0
		redirect_on(ip, s.bypass)
	else
		fails = fails + 1
		redirect_off()
		if fails >= 3 then stop_daemon(); fails = 0 end
	end
	local m = meta()
	local age = os.time() - (tonumber(m.time) or 0)
	local st = fs.stat(RUN .. "/update.err")
	local retry = not st or os.time() - st.mtime > 3600 or os.time() < st.mtime
	if (m.list ~= s.list or age > 86400 or age < 0) and retry and os.time() > 1704067200 and has_route() then
		pcall(update, s)
	end
end

local function stats()
	local t = { recent = {} }
	for line in read(RUN .. "/stats"):gmatch("[^\n]+") do
		local k, v = line:match("^(%w+) (.*)$")
		if k == "recent" then
			if valid_domain(v) then t.recent[#t.recent + 1] = v end
		elseif k then t[k] = tonumber(v) end
	end
	return t
end

-- The background loop (service script), not the filter itself.
function service_running()
	local pid = (read(RUN .. "/service.pid") or ""):match("^(%d+)")
	return pid ~= nil and ((fs.readfile("/proc/" .. pid .. "/cmdline") or ""):gsub("%z", " "):find("adblock/service loop", 1, true)) ~= nil
end

function status()
	local s = settings()
	local pid = daemon_pid()
	if pid then nixio.kill(pid, 10); nixio.nanosleep(0, 150000000) end
	local m = meta()
	local l = listdef(s.list)
	local err = read(RUN .. "/update.err")
	local rss
	if pid then rss = tonumber(read("/proc/" .. pid .. "/status"):match("VmRSS:%s*(%d+)")) end
	local lists = {}
	for _, x in ipairs(LISTS) do lists[#lists + 1] = { id = x.id, name = x.name, size = x.size, about = x.about } end
	return {
		settings = s,
		lists = lists,
		running = pid ~= nil,
		service = service_running(),
		active = pid ~= nil and redirect_active(),
		updating = fs.access(RUN .. "/update.lock") and true or false,
		stats = stats(),
		list = { id = m.list or "", name = listdef(m.list) and listdef(m.list).name or "", time = tonumber(m.time),
			domains = tonumber(m.domains), truncated = m.truncated == "1", current = m.list == s.list },
		error = err ~= "" and err:gsub("^%d+ ", ""):sub(1, 200) or nil,
		error_time = tonumber(err:match("^(%d+)")),
		rss_kb = rss,
		internet = has_route(),
		ipv6 = fs.access("/tmp/hg633-doh/ipv6-listen") and true or false,
		force = fs.access("/tmp/hg633-doh/nat-owned") and true or false,
		now = os.time(),
	}
end
