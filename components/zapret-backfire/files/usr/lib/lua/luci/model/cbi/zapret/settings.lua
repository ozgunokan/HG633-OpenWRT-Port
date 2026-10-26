--[[
LuCI 0.9 / 0.10 (OpenWrt Backfire) - zapret ayarlari
Kaydet & Uygula -> ucitrack -> /etc/init.d/zapret restart
]]--

require "luci.sys"

local function nfqws_status()
	local f = io.open("/var/run/zapret-nfqws.pid", "r")
	local pid = f and f:read("*l")
	if f then f:close() end
	if pid and #pid > 0 and luci.sys.call("kill -0 " .. pid .. " 2>/dev/null") == 0 then
		return "Calisiyor (pid " .. pid .. ")"
	end
	return "Durdu"
end

m = Map("zapret", "Zapret (nfqws)",
	"DPI atlatma. Backfire icin: -j QUEUE (kuyruk 0) kullanilir. " ..
	"Gerekli paketler: kmod-nfnetlink-queue, kmod-ipt-conntrack-extra, iptables-mod-conntrack-extra, kmod-ipt-ipopt, iptables-mod-ipopt.")

s = m:section(NamedSection, "config", "main", "Genel")
s.anonymous = true
s.addremove = false

st = s:option(DummyValue, "_status", "Durum")
function st.cfgvalue(self, section)
	return nfqws_status()
end

o = s:option(Flag, "enabled", "Etkin")
o.rmempty = false

o = s:option(Value, "wan_ifaces", "WAN cihazi",
	"Bos birakilirsa network.wan kullanilir. Ornek: eth1, pppoe-wan. Birden fazla icin bosluk.")
o.rmempty = true

o = s:option(ListValue, "mode_filter", "Filtre modu",
	"&lt;HOSTLIST&gt; isaretcilerinin neye donusecegi")
o:value("hostlist", "hostlist (sadece listedeki siteler)")
o:value("autohostlist", "autohostlist (liste + otomatik tespit)")
o:value("none", "none (tum trafik)")

o = s:option(Value, "ports_tcp", "TCP portlari")
o = s:option(Value, "ports_udp", "UDP portlari")

o = s:option(Value, "tcp_pkt_out", "TCP giden paket sayisi", "Baglanti basina kuyruga alinan ilk paket sayisi. 0 = sinirsiz")
o = s:option(Value, "tcp_pkt_in", "TCP gelen paket sayisi", "0 = gelen kural yok")
o = s:option(Value, "udp_pkt_out", "UDP giden paket sayisi")
o = s:option(Value, "udp_pkt_in", "UDP gelen paket sayisi")

o = s:option(Value, "user", "nfqws kullanicisi", "Bos = root")
o.rmempty = true

o = s:option(Flag, "log", "Syslog'a kaydet", "logread ile okunur")
o.rmempty = false

o = s:option(TextValue, "nfqws_opt", "NFQWS_OPT",
	"nfqws stratejisi. Her --new yeni satirda gosterilir; kaydederken tek satira cevrilir.")
o.rows = 14
function o.cfgvalue(self, section)
	local v = m.uci:get("zapret", section, "nfqws_opt") or ""
	return (v:gsub("%s+%-%-new%s+", "\n--new "))
end
function o.write(self, section, value)
	value = value:gsub("[\r\n]+", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	return m.uci:set("zapret", section, "nfqws_opt", value)
end

return m
