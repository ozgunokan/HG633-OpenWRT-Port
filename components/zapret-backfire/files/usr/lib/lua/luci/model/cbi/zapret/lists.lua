--[[
LuCI 0.9 / 0.10 (OpenWrt Backfire) - zapret host listeleri
Kaydetme sonrasi nfqws'e SIGHUP gonderilir (listeleri yeniden yukler)
]]--

local fs = require "nixio.fs"
local dir = "/opt/zapret/ipset/"

local lists = {
	{ "user",    "zapret-hosts-user.txt",         "Atlatilacak siteler (zapret-hosts-user.txt)" },
	{ "exclude", "zapret-hosts-user-exclude.txt", "Haric tutulacak siteler (zapret-hosts-user-exclude.txt)" },
	{ "google",  "zapret-hosts-google.txt",       "Google / YouTube listesi (zapret-hosts-google.txt)" },
	{ "auto",    "zapret-hosts-auto.txt",         "Otomatik bulunanlar (zapret-hosts-auto.txt)" },
}

f = SimpleForm("zapret_lists", "Zapret host listeleri",
	"Her satira bir alan adi. Alt alan adlari otomatik kapsanir (ornek: youtube.com).")

for _, l in ipairs(lists) do
	local key, file = l[1], dir .. l[2]
	local t = f:field(TextValue, key, l[3])
	t.rmempty = true
	t.rows = 10
	function t.cfgvalue()
		return fs.readfile(file) or ""
	end
end

function f.handle(self, state, data)
	if state == FORM_VALID then
		local changed = false
		for _, l in ipairs(lists) do
			local key, file = l[1], dir .. l[2]
			local v = (data[key] or ""):gsub("\r\n", "\n")
			if #v > 0 and v:sub(-1) ~= "\n" then
				v = v .. "\n"
			end
			if v ~= (fs.readfile(file) or "") then
				fs.writefile(file, v)
				changed = true
			end
		end
		if changed then
			luci.sys.call("killall -HUP nfqws >/dev/null 2>&1")
		end
	end
	return true
end

return f
