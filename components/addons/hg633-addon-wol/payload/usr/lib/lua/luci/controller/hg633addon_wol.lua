module("luci.controller.hg633addon_wol", package.seeall)
-- HG633 add-on hg633-addon-wol: Services > Wake on LAN.

function index()
	entry({"admin", "services", "hg633addon_wol"}, template("hg633addon_wol/panel"), _("Wake on LAN"), 65)
	entry({"admin", "services", "hg633addon_wol", "action"}, call("action")).leaf = true
end

local function json(data, code)
	local http = require "luci.http"
	if code then http.status(code) end
	http.header("Cache-Control", "no-store")
	http.prepare_content("application/json")
	http.write(require("luci.hg633json").encode(data))
end

function action()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	if not (http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root" and ctx.urltoken
		and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok) then
		return json({ error = "Request refused (session expired?)." }, 403)
	end
	local m = require "luci.model.hg633addon_wol"
	local act = http.formvalue("act")
	local ok, res = pcall(function()
		if act == "status" then return { devices = m.devices() } end
		if act == "wake" then
			local mac = m.wake(http.formvalue("mac"))
			return { mac = mac, devices = m.devices() }
		end
		if act == "save" then
			m.remember(http.formvalue("mac"), http.formvalue("name"))
			return { devices = m.devices() }
		end
		if act == "forget" then
			m.forget(http.formvalue("mac"))
			return { devices = m.devices() }
		end
		error("Unknown action.")
	end)
	if not ok then return json({ error = (tostring(res):gsub("^[^:]*:%d+: ", "")) }, 400) end
	json(res)
end
