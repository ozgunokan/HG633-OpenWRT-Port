module("luci.controller.hg633addon_adblock", package.seeall)
-- HG633 add-on hg633-addon-adblock: Services > Ad blocker.

function index()
	entry({"admin", "services", "hg633addon_adblock"}, template("hg633addon_adblock/panel"), _("Ad blocker"), 64)
	entry({"admin", "services", "hg633addon_adblock", "action"}, call("action")).leaf = true
end

local SERVICE = "/usr/libexec/hg633-addon-adblock/service"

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
	local m = require "luci.model.hg633addon_adblock"
	local act = http.formvalue("act")
	local ok, res = pcall(function()
		if act == "status" then
			-- Add-on services start at boot; after an install or update from
			-- System > Software an enabled filter would stay off until then.
			local st = m.status()
			if st.settings and st.settings.enabled == "1" and not st.service then
				os.execute("lua " .. SERVICE .. " start >/dev/null 2>&1 </dev/null &")
				st = m.status()
				st.starting = true
			end
			return st
		end
		if act == "save" then
			local s = m.settings()
			local list = http.formvalue("list") or ""
			local known = false
			for _, l in ipairs(m.LISTS) do if l.id == list then known = true end end
			assert(known, "Unknown block list.")
			s.enabled = http.formvalue("enabled") == "1" and "1" or "0"
			s.list = list
			s.allow = m.parse_domains(http.formvalue("allow"))
			s.block = m.parse_domains(http.formvalue("block"))
			-- A page cached before an update has no such field: keep the list.
			local bypass = http.formvalue("bypass")
			if bypass then s.bypass = m.parse_ips(bypass) end
			m.save(s)
			os.execute("lua " .. SERVICE .. " " .. (s.enabled == "1" and "start" or "stop") .. " >/dev/null 2>&1")
			if s.enabled == "1" and m.meta().list ~= s.list then
				os.execute("lua " .. SERVICE .. " update >/dev/null 2>&1 </dev/null &")
				require("nixio").nanosleep(0, 300000000)
			end
			return m.status()
		end
		if act == "update" then
			assert(m.settings().enabled == "1", "Enable the ad blocker and save first.")
			os.execute("lua " .. SERVICE .. " update >/dev/null 2>&1 </dev/null &")
			require("nixio").nanosleep(0, 300000000)
			return m.status()
		end
		error("Unknown action.")
	end)
	if not ok then return json({ error = (tostring(res):gsub("^[^:]*:%d+: ", "")) }, 400) end
	json(res)
end
