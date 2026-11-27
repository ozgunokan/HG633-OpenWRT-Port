module("luci.controller.hg633nextdns", package.seeall)
-- HG633 add-on hg633-nextdns. JSON via the device's own encoders; service
-- control through /usr/share/hg633-addons/hg633-nextdns/{start,stop}.

local jsonc = { stringify = function(v) return require("luci.hg633json").encode(v) end,
  parse = function(s) local ok, v = pcall((function() local ok, m = pcall(require, "luci.model.hg633jsonlib"); return ok and m or require("luci.model.hg633upgradejson") end)().decode, s or ""); return ok and v or nil end }
local BIN = "/usr/sbin/hg633-nextdns"
local CTL = "/usr/share/hg633-addons/hg633-nextdns/"
local CFG = "nextdns-hg633"

local function json_out(data)
    local http = require "luci.http"
    http.prepare_content("application/json")
    http.write(jsonc.stringify(data))
end

function index()
    entry({"admin", "services", "nextdns_hg633"}, alias("admin", "services", "nextdns_hg633", "panel"), _("NextDNS"), 63)
    entry({"admin", "services", "nextdns_hg633", "panel"}, template("hg633nextdns/panel"), nil).leaf = true
    entry({"admin", "services", "nextdns_hg633", "action"}, call("action")).leaf = true
end

-- Same check as the HG633 controllers: authenticated root POST carrying the
-- session URL token. (The original accepted any root POST when authtoken was
-- empty, which it always is on this LuCI.)
local function verify_csrf()
    local http = require "luci.http"
    local ctx = require("luci.dispatcher").context
    return http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root"
        and ctx.urltoken and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok or false
end

-- Package files never live under /etc (factory reset removes /etc); create
-- the UCI file on first use.
local function ensure_config()
    local fs = require "nixio.fs"
    if not fs.access("/etc/config/" .. CFG) then
        fs.writefile("/etc/config/" .. CFG, "config main 'main'\n\toption enabled '0'\n\toption watch '1'\n\toption default_profile ''\n")
    end
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function valid_id(v) return v:match("^[%w%-_]+$") ~= nil and #v >= 4 and #v <= 32 end
local function valid_ip(v)
    local a, b, c, d = v:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return false end
    for _, n in ipairs({ a, b, c, d }) do
        if tonumber(n) > 255 then return false end
    end
    return true
end

local function read_leases()
    local out = {}
    local seenip = {}
    local paths = { "/tmp/hg633-routing/lan.leases", "/tmp/dhcp.leases", "/var/lib/misc/dnsmasq.leases" }
    for _, path in ipairs(paths) do
        local f = io.open(path, "r")
        if f then
            for line in f:lines() do
                local _, mac, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
                if ip and not seenip[ip] then
                    seenip[ip] = true
                    out[#out + 1] = { mac = mac, ip = ip, host = (host and host ~= "*" and host or "") }
                end
            end
            f:close()
            if #out > 0 then break end
        end
    end
    if #out == 0 then
        local arp = io.open("/proc/net/arp", "r")
        if arp then
            for line in arp:lines() do
                local ip, _, _, mac, _, dev = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
                if ip and mac and dev == "br-lan" and mac ~= "00:00:00:00:00:00" and not seenip[ip] then
                    seenip[ip] = true
                    out[#out + 1] = { mac = mac, ip = ip, host = "" }
                end
            end
            arp:close()
        end
    end
    return out
end

local function read_config()
    ensure_config()
    local uci = require "luci.model.uci".cursor()
    local sv = uci:get_all(CFG, "main") or {}
    local profiles, clients = {}, {}

    uci:foreach(CFG, "profile", function(s)
        profiles[#profiles + 1] = { name = s.name or "", id = s.id or "" }
    end)
    uci:foreach(CFG, "client", function(s)
        clients[#clients + 1] = { name = s.name or "", ip = s.ip or "", profile = s.profile or "" }
    end)

    return {
        enabled = (sv.enabled == "1"),
        default_profile = sv.default_profile or "",
        profiles = profiles,
        clients = clients
    }
end

local function get_status()
    local sys = require "luci.sys"
    local raw = sys.exec("lua " .. BIN .. " --status 2>/dev/null")
    local st = jsonc.parse(raw or "") or {}
    local cfg = read_config()

    st.enabled = cfg.enabled
    st.default_profile = cfg.default_profile
    st.config_profiles = cfg.profiles
    st.config_clients = cfg.clients
    st.leases = read_leases()
    st.service_log = (function()
        local f = io.open("/tmp/nextdns-hg633d/service.log", "r")
        if not f then return "" end
        local data = f:read("*a") or ""
        f:close()
        if #data > 4000 then data = data:sub(-4000) end
        return data
    end)()
    return st
end

local function save_config(data)
    if type(data) ~= "table" then return false, "Gecersiz veri." end
    if type(data.profiles) ~= "table" or type(data.clients) ~= "table" then
        return false, "Profil/istemci listesi gecersiz."
    end
    if #data.profiles > 8 then return false, "En fazla 8 profil tanimlanabilir." end
    if #data.clients > 32 then return false, "En fazla 32 istemci tanimlanabilir." end

    local seen, ids = {}, {}
    for _, p in ipairs(data.profiles) do
        local id = trim(p.id)
        local name = trim(p.name)
        if not valid_id(id) then
            return false, "Profil ID gecersiz: '" .. id .. "' (4-32 harf/rakam)."
        end
        if seen[id] then return false, "Ayni profil ID iki kez girilmis: " .. id end
        seen[id] = true
        ids[#ids + 1] = id
        if name == "" then
            return false, "Profil adi bos olamaz (" .. id .. ")."
        end
        if #name > 48 or name:find("[\r\n]") then
            return false, "Profil adi gecersiz: " .. name
        end
    end

    local def = trim(data.default_profile)
    if def ~= "" and not seen[def] then
        return false, "Varsayilan profil listede yok."
    end

    local ipseen = {}
    local clients = {}
    for _, cl in ipairs(data.clients) do
        local ip = trim(cl.ip)
        local pid = trim(cl.profile)
        local name = trim(cl.name)
        if not valid_ip(ip) then return false, "Istemci IP gecersiz: " .. ip end
        if ipseen[ip] then return false, "Ayni IP iki kez girilmis: " .. ip end
        ipseen[ip] = true
        if not seen[pid] then return false, "Istemci icin profil secilmemis: " .. ip end
        if #name > 48 or name:find("[\r\n]") then return false, "Istemci adi gecersiz." end
        clients[#clients + 1] = { name = name, ip = ip, profile = pid }
    end

    local enabled = (data.enabled == true or data.enabled == "1")
    ensure_config()
    local uci = require "luci.model.uci".cursor()
    uci:set(CFG, "main", "enabled", enabled and "1" or "0")
    uci:set(CFG, "main", "default_profile", def)

    local remove = {}
    uci:foreach(CFG, "profile", function(s) remove[#remove + 1] = s[".name"] end)
    uci:foreach(CFG, "client", function(s) remove[#remove + 1] = s[".name"] end)
    for _, sec in ipairs(remove) do uci:delete(CFG, sec) end

    for _, p in ipairs(data.profiles) do
        uci:section(CFG, "profile", nil, { name = trim(p.name), id = trim(p.id) })
    end
    for _, cl in ipairs(clients) do
        uci:section(CFG, "client", nil, { name = cl.name, ip = cl.ip, profile = cl.profile })
    end
    uci:commit(CFG)

    return true
end

function action()
    local http = require "luci.http"
    local sys = require "luci.sys"

    if not verify_csrf() then
        http.status(403, "Forbidden")
        json_out({ status = "err", msg = "CSRF dogrulamasi basarisiz. Sayfayi yenileyin." })
        return
    end

    local act = http.formvalue("act") or ""

    if act == "status" then
        json_out({ status = "ok", data = get_status() })

    elseif act == "save" then
        local data = jsonc.parse(http.formvalue("data") or "")
        local ok, err = save_config(data)
        if not ok then
            json_out({ status = "err", msg = err })
            return
        end
        local enabled = (data.enabled == true or data.enabled == "1")
        if enabled then
            sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1; /bin/sh " .. CTL .. "start >/dev/null 2>&1")
        else
            sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1")
        end
        json_out({ status = "ok", msg = "Kaydedildi ve uygulandi.", data = get_status() })

    elseif act == "restart" then
        sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1; /bin/sh " .. CTL .. "start >/dev/null 2>&1")
        json_out({ status = "ok", msg = "Servis yeniden baslatildi.", data = get_status() })

    elseif act == "test" then
        local id = trim(http.formvalue("profile") or "")
        if not valid_id(id) then
            json_out({ status = "err", msg = "Profil ID gecersiz." })
            return
        end
        local out = sys.exec("lua " .. BIN .. " --test " .. id .. " 2>&1")
        out = trim(out or "")
        if out:find("^OK") then
            json_out({ status = "ok", msg = out })
        else
            json_out({ status = "err", msg = out ~= "" and out or "Test basarisiz." })
        end

    else
        http.status(400, "Bad Request")
        json_out({ status = "err", msg = "Gecersiz islem." })
    end
end
