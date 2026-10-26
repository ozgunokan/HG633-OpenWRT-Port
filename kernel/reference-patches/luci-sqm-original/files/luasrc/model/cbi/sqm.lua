--[[
luci-app-sqm-backfire - LuCI 0.10 front end for sqm-backfire
Licensed under the Apache License, Version 2.0
]]--

local sys  = require "luci.sys"
local util = require "luci.util"

local function int_between(lo, hi)
	return function(self, value)
		local n = tonumber(value)
		if n and n == math.floor(n) and n >= lo and n <= hi then
			return value
		end
		return nil
	end
end

local function port_list(self, value)
	if value == nil or value == "" then return value end
	for p in value:gmatch("%S+") do
		local n = tonumber(p)
		if not n or n < 1 or n > 65535 or n ~= math.floor(n) then return nil end
	end
	return value
end

local m, s, o

m = Map("sqm", translate("SQM - Smart Queue Management"),
	translate("Shapes WAN traffic slightly below the line rate so queues build up in the router " ..
	          "instead of the modem, and gives small and interactive packets priority. " ..
	          "Measure your line speed with SQM disabled, enter it below, then fine-tune " ..
	          "with <code>sqm-latency-test</code>."))

s = m:section(NamedSection, "main", "sqm")
s.addremove = false
s.anonymous = true

s:tab("general",  translate("General Settings"))
s:tab("link",     translate("Link Layer"))
s:tab("classify", translate("Classification"))
s:tab("status",   translate("Status"))

-- general ---------------------------------------------------------------

o = s:taboption("general", Flag, "enabled", translate("Enable SQM"))
o.rmempty = false

o = s:taboption("general", Value, "network", translate("WAN network"),
	translate("Logical network name; SQM restarts when it comes up (e.g. after a PPPoE reconnect)."))
o.default = "wan"
o.rmempty = false

o = s:taboption("general", Value, "interface", translate("Interface to shape"),
	translate("The IP-level WAN device: <code>ppp0</code> for PPPoE."))
o.default = "ppp0"
o.rmempty = false
for _, dev in ipairs(sys.net.devices()) do
	if dev ~= "lo" and not dev:match("^ifb") then o:value(dev) end
end

o = s:taboption("general", Value, "download", translate("Download speed (kbit/s)"),
	translate("Measured line rate. 0 disables download shaping."))
o.default = "0"
o.rmempty = false
o.validate = int_between(0, 10000000)

o = s:taboption("general", Value, "upload", translate("Upload speed (kbit/s)"),
	translate("Measured line rate. Required."))
o.default = "0"
o.rmempty = false
o.validate = int_between(0, 10000000)

o = s:taboption("general", Value, "down_pct", translate("Download shaping (%)"),
	translate("Shape to this share of the download rate. Lower it if latency rises during downloads."))
o.default = "85"
o.rmempty = false
o.validate = int_between(50, 100)

o = s:taboption("general", Value, "up_pct", translate("Upload shaping (%)"),
	translate("Shape to this share of the upload rate. Lower it if latency rises during uploads."))
o.default = "90"
o.rmempty = false
o.validate = int_between(50, 100)

-- link layer ------------------------------------------------------------

o = s:taboption("link", ListValue, "linklayer", translate("Link layer"),
	translate("Per-packet overhead compensation. Skipped automatically if tc does not support it."))
o:value("none",     translate("None (Ethernet WAN)"))
o:value("ethernet", translate("VDSL2 / PTM"))
o:value("atm",      translate("ADSL / ATM"))
o.default = "none"

o = s:taboption("link", Value, "overhead", translate("Overhead (bytes)"),
	translate("VDSL2 + PPPoE: 30, ADSL + PPPoE: 40."))
o.default = "0"
o.validate = int_between(0, 256)
o:depends("linklayer", "ethernet")
o:depends("linklayer", "atm")

-- classification --------------------------------------------------------

o = s:taboption("classify", Value, "interactive_ports", translate("Interactive ports"),
	translate("Space-separated TCP/UDP ports that get the interactive class (e.g. 22 for SSH)."))
o.default = "22"
o.validate = port_list

o = s:taboption("classify", Value, "bulk_ports", translate("Bulk ports"),
	translate("Space-separated local ports treated as bulk, e.g. your torrent port."))
o.validate = port_list

o = s:taboption("classify", Value, "sfq_limit", translate("Queue length (packets)"),
	translate("Packets per SFQ queue (8-127). Smaller values keep latency lower on slow lines."))
o.default = "64"
o.validate = int_between(8, 127)

-- status ----------------------------------------------------------------

o = s:taboption("status", DummyValue, "_status", translate("Current state"))
o.rawhtml = true
function o.cfgvalue(self, section)
	local out = sys.exec("/etc/init.d/sqm status 2>&1")
	if not out or not out:match("%S") then
		out = translate("SQM is not running.")
	end
	return "<pre>" .. util.pcdata(out) .. "</pre>"
end

return m
