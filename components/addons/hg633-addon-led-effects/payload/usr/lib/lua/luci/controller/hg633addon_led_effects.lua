module("luci.controller.hg633addon_led_effects", package.seeall)
-- HG633 add-on hg633-addon-led-effects: System > LED effects.

function index()
	entry({"admin", "system", "hg633addon_led_effects"}, template("hg633addon_led_effects/panel"), _("LED effects"), 85)
	entry({"admin", "system", "hg633addon_led_effects", "action"}, call("action")).leaf = true
end

local function fx()
	-- The effect script doubles as a module: arg is nil when loaded here.
	local env = setmetatable({ arg = false }, { __index = _G })
	local chunk = assert(loadfile("/usr/libexec/hg633-addon-led-effects/ledfx"))
	setfenv(chunk, env)
	chunk()
	return env
end

local function json(data, code)
	local http = require "luci.http"
	if code then http.status(code) end
	http.header("Cache-Control", "no-store")
	http.prepare_content("application/json")
	http.write(require("luci.hg633json").encode(data))
end

function status()
	local m = fx()
	return { saved = m.saved(), running = m.running() }
end

function action()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	local act = http.formvalue("act")
	if act == "status" then return json(status()) end
	if not (http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root" and ctx.urltoken
		and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok) then
		return json({ error = "Request refused (session expired?)." }, 403)
	end
	local m = fx()
	local mode = http.formvalue("mode")
	local ok, err = pcall(function()
		if act == "apply" then m.save(mode); m.apply()
		elseif act == "stop" then m.save("normal"); m.stop()
		else error("Unknown action.") end
	end)
	if not ok then return json({ error = (tostring(err):gsub("^[^:]*:%d+: ", "")) }, 400) end
	json(status())
end
