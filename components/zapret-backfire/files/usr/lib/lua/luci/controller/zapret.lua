--[[
LuCI 0.9 / 0.10 (OpenWrt Backfire) arayuzu - zapret (nfqws)
]]--

module("luci.controller.zapret", package.seeall)

function index()
	require "nixio.fs"
	if not nixio.fs.access("/etc/config/zapret") then
		return
	end

	entry({"admin", "services", "zapret"}, alias("admin", "services", "zapret", "settings"), "Zapret", 60)
	entry({"admin", "services", "zapret", "settings"}, cbi("zapret/settings"), "Ayarlar", 10)
	entry({"admin", "services", "zapret", "lists"}, form("zapret/lists"), "Host listeleri", 20)
end
