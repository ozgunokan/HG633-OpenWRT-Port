--[[
LuCI - Lua Configuration Interface

Copyright 2008 Steven Barth <steven@midlink.org>
Copyright 2011 Jo-Philipp Wich <xm@subsignal.org>

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

	http://www.apache.org/licenses/LICENSE-2.0

$Id: status.lua 7810 2011-10-28 15:15:27Z jow $
]]--

module("luci.controller.admin.status", package.seeall)

function index()
	entry({"admin", "status"}, alias("admin", "status", "overview"), _("Status"), 20).index = true
	entry({"admin", "status", "overview"}, template("hg633/overview"), _("Overview"), 1)
	entry({"admin", "status", "iptables"}, call("action_iptables"), _("Firewall"), 2).leaf = true
	entry({"admin", "status", "routes"}, template("admin_status/routes"), _("Routes"), 3)
	entry({"admin", "status", "syslog"}, call("action_syslog"), _("System Log"), 4)
	entry({"admin", "status", "dmesg"}, call("action_dmesg"), _("Kernel Log"), 5)
	entry({"admin", "status", "processes"}, cbi("admin_status/processes"), _("Processes"), 6)

	entry({"admin", "status", "realtime"}, alias("admin", "status", "realtime", "load"), _("Realtime Graphs"), 7)

	entry({"admin", "status", "realtime", "load"}, call("action_realtime_load"), _("Load"), 1).leaf = true
	entry({"admin", "status", "realtime", "load_status"}, call("action_load")).leaf = true

	entry({"admin", "status", "realtime", "bandwidth"}, call("action_realtime_bandwidth"), _("Traffic"), 2).leaf = true
	entry({"admin", "status", "realtime", "bandwidth_status"}, call("action_bandwidth")).leaf = true


	entry({"admin", "status", "realtime", "connections"}, call("action_realtime_connections"), _("Connections"), 4).leaf = true
	entry({"admin", "status", "realtime", "connections_status"}, call("action_connections")).leaf = true
end

function action_syslog()
	require('luci.controller.hg633logs').page('system')
end

function action_dmesg()
	require('luci.controller.hg633logs').page('kernel')
end

function action_iptables()
 luci.template.render("hg633/firewall")
end

function action_bandwidth()
	local path  = luci.dispatcher.context.requestpath
	local iface = path[#path]

	luci.http.prepare_content("application/json")

	-- The HG633 kernel adds an RX "broadcast" column to /proc/net/dev, so
	-- luci-bwc reports it as TX bytes and TX bytes as TX packets.
	local shifted = (require("nixio.fs").readfile("/proc/net/dev") or ""):find("broadcast|", 1, true)
	local bwc = io.popen("luci-bwc -i %q 2>/dev/null" % iface)
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			if shifted then
				ln = ln:gsub("^(%s*%[%s*%d+,%s*%d+,%s*%d+,%s*)%d+,%s*(%d+)", "%1%2, 0")
			end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_wireless()
	local path  = luci.dispatcher.context.requestpath
	local iface = path[#path]

	luci.http.prepare_content("application/json")

	local bwc = io.popen("luci-bwc -r %q 2>/dev/null" % iface)
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_load()
	luci.http.prepare_content("application/json")

	local bwc = io.popen("luci-bwc -l 2>/dev/null")
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_connections()
	local sys = require "luci.sys"

	luci.http.prepare_content("application/json")

	luci.http.write("{ connections: ")
	luci.http.write_json(sys.net.conntrack())

	local bwc = io.popen("luci-bwc -c 2>/dev/null")
	if bwc then
		luci.http.write(", statistics: [")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end

	luci.http.write(" }")
end

-- Realtime pages render hg633/realtime.htm (updatable path, one file for the
-- three graphs) with the same scope as a template() target.
local function realtime(mode)
	local tpl = require "luci.template"
	tpl.render("hg633/realtime", setmetatable({hg633_realtime = mode}, {__index = require "luci.dispatcher"}))
end
function action_realtime_load() realtime("load") end
function action_realtime_bandwidth() realtime("bandwidth") end
function action_realtime_connections() realtime("connections") end
