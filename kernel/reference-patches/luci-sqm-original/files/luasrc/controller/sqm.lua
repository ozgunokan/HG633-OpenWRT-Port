--[[
luci-app-sqm-backfire - LuCI 0.10 front end for sqm-backfire
Licensed under the Apache License, Version 2.0
]]--

module("luci.controller.sqm", package.seeall)

function index()
	if not nixio.fs.access("/etc/config/sqm") then
		return
	end

	local page = entry({"admin", "network", "sqm"}, cbi("sqm"), _("SQM"), 60)
	page.dependent = true
end
