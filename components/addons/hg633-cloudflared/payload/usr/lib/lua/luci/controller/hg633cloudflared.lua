module("luci.controller.hg633cloudflared", package.seeall)
-- HG633 add-on hg633-cloudflared (Cloudflare Tunnel). Service control through
-- /usr/share/hg633-addons/hg633-cloudflared/{start,stop}. The tunnel token is
-- write-only: it is never sent back to the browser.

local CFG = "hg633-cloudflared"
local CTL = "/usr/share/hg633-addons/hg633-cloudflared/"
local RUN = "/tmp/hg633-cloudflared/"

function index()
    entry({"admin", "services", "hg633cloudflared"}, alias("admin", "services", "hg633cloudflared", "panel"), _("Cloudflare Tunnel"), 64)
    entry({"admin", "services", "hg633cloudflared", "panel"}, template("hg633cloudflared/panel"), nil).leaf = true
    entry({"admin", "services", "hg633cloudflared", "action"}, call("action")).leaf = true
end

local function json_out(data)
    local http = require "luci.http"
    http.prepare_content("application/json")
    http.write(require("luci.hg633json").encode(data))
end

local function verify_csrf()
    local http = require "luci.http"
    local ctx = require("luci.dispatcher").context
    return http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root"
        and ctx.urltoken and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok or false
end

local function ensure_config()
    local fs = require "nixio.fs"
    if not fs.access("/etc/config/" .. CFG) then
        fs.writefile("/etc/config/" .. CFG, "config main 'main'\n\toption enabled '0'\n\toption mode 'token'\n\toption target 'http://192.168.50.1:80'\n")
    end
    fs.chmod("/etc/config/" .. CFG, 600)
end

local function cursor() ensure_config(); return require("luci.model.uci").cursor() end

local function alive(pidfile, pattern)
    local fs = require "nixio.fs"
    local pid = (fs.readfile(RUN .. pidfile) or ""):match("^%s*(%d+)")
    if not pid then return nil end
    local cmd = (fs.readfile("/proc/" .. pid .. "/cmdline") or ""):gsub("%z", " ")
    return cmd:find(pattern, 1, true) and pid or nil
end

local function root_has_password()
    for line in io.lines("/etc/passwd") do
        local user, pw = line:match("^([^:]*):([^:]*):")
        if user == "root" then return pw ~= "" and pw ~= "!" and pw ~= "*" end
    end
    return false
end

local function status()
    local fs = require "nixio.fs"
    local u = cursor()
    local log = fs.readfile(RUN .. "log") or ""
    local conns, locs, errs = 0, {}, {}
    for line in log:gmatch("[^\n]+") do
        local loc = line:match("Registered tunnel connection.-location=(%S+)")
        if loc then conns = conns + 1; locs[#locs + 1] = loc end
        if line:find(" ERR ", 1, true) or line:find("hg633-cloudflared:", 1, true) then
            errs[#errs + 1] = line:gsub("%s+$", ""):sub(1, 240)
        end
    end
    while #errs > 6 do table.remove(errs, 1) end
    local cpid = alive("cloudflared.pid", "/usr/libexec/hg633-cloudflared/cloudflared")
    local rss
    if cpid then rss = tonumber(((fs.readfile("/proc/" .. cpid .. "/status") or ""):match("VmRSS:%s*(%d+)"))) end
    local token = u:get(CFG, "main", "token") or ""
    return {
        enabled = u:get(CFG, "main", "enabled") == "1",
        mode = u:get(CFG, "main", "mode") or "token",
        target = u:get(CFG, "main", "target") or "http://192.168.50.1:80",
        token_set = token ~= "",
        supervisor = alive("supervisor.pid", "hg633-cloudflared --supervise") ~= nil,
        running = cpid ~= nil,
        rss_kb = rss,
        connections = conns,
        locations = table.concat(locs, ", "),
        url = ((fs.readfile(RUN .. "url") or ""):match("https://[%w%-]+%.trycloudflare%.com")) or "",
        password = root_has_password(),
        errors = errs,
    }
end

local function valid_token(t)
    return #t >= 80 and #t <= 512 and t:match("^[%w%+/=_%-]+$") ~= nil
end

local function valid_target(t)
    return #t <= 120 and (t:match("^https?://[%w%.%-]+:%d+/?$") or t:match("^https?://[%w%.%-]+/?$")) ~= nil
end

function action()
    if not verify_csrf() then json_out({ ok = false, msg = "Oturum doğrulanamadı; sayfayı yenileyin." }); return end
    local http = require "luci.http"
    local sys = require "luci.sys"
    local cmd = http.formvalue("cmd") or ""
    if cmd == "status" then json_out({ ok = true, data = status() }); return end
    if cmd == "save" then
        local u = cursor()
        local enabled = http.formvalue("enabled") == "1" and "1" or "0"
        local mode = http.formvalue("mode") == "quick" and "quick" or "token"
        local target = (http.formvalue("target") or ""):gsub("^%s+", ""):gsub("%s+$", "")
        local token = (http.formvalue("tunnel_token") or ""):gsub("%s+", "")
        if token:match("^cloudflared") or token:find("install", 1, true) then
            token = token:match("eyJ[%w%+/=_%-]+") or token
        end
        if target == "" then target = "http://192.168.50.1:80" end
        if not valid_target(target) then json_out({ ok = false, msg = "Hedef adres geçersiz (örn. http://192.168.50.1:80)." }); return end
        if token ~= "" and not valid_token(token) then json_out({ ok = false, msg = "Tünel token'ı geçersiz." }); return end
        local current = u:get(CFG, "main", "token") or ""
        if enabled == "1" and mode == "token" and token == "" and current == "" then
            json_out({ ok = false, msg = "Token modunda tünel token'ı gerekli." }); return
        end
        u:set(CFG, "main", "enabled", enabled)
        u:set(CFG, "main", "mode", mode)
        u:set(CFG, "main", "target", target)
        if token ~= "" then u:set(CFG, "main", "token", token) end
        if http.formvalue("clear_token") == "1" then u:delete(CFG, "main", "token") end
        u:commit(CFG)
        require("nixio.fs").chmod("/etc/config/" .. CFG, 600)
        sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1")
        if enabled == "1" then sys.call("/bin/sh " .. CTL .. "start >/dev/null 2>&1") end
        local msg = enabled == "1" and "Kaydedildi; tünel başlatılıyor." or "Kaydedildi; tünel kapalı."
        if enabled == "1" and not root_has_password() then msg = "Kaydedildi, ama root parolası olmadığı için tünel başlamaz." end
        json_out({ ok = true, msg = msg, data = status() })
        return
    end
    if cmd == "restart" then
        sys.call("/bin/sh " .. CTL .. "stop >/dev/null 2>&1")
        sys.call("/bin/sh " .. CTL .. "start >/dev/null 2>&1")
        json_out({ ok = true, msg = "Yeniden başlatıldı.", data = status() })
        return
    end
    json_out({ ok = false, msg = "Bilinmeyen işlem." })
end
