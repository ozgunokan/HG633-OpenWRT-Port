module("luci.controller.gecikme_haritasi", package.seeall)

-- Backfire LuCI 0.10'daki http.write_json, Lua %q kullandigi icin satir sonlarini
-- JSON'a uygun kacirmiyor; tarayicida "Bad escaped character" hatasi olusuyordu.
-- Gecerli JSON ureten yerel cikis fonksiyonu:
-- HG633 add-on: JSON via the device's own encoders (no luci.jsonc on Backfire).
local jsonc = { stringify = function(v) return require("luci.hg633json").encode(v) end,
  parse = function(t) local ok, v = pcall((function() local ok, m = pcall(require, "luci.model.hg633jsonlib"); return ok and m or require("luci.model.hg633upgradejson") end)().decode, t or ""); return ok and v or nil end }

local function json_out(data)
    local http = require "luci.http"
    http.prepare_content("application/json")
    http.write(jsonc.stringify(data))
end


function index()
    entry({"admin", "services", "gecikme_haritasi"}, template("gecikme_haritasi/panel"), _("Gecikme Haritası"), 90)
    entry({"admin", "services", "gecikme_haritasi", "action"}, call("do_action")).leaf = true
end

function is_running(lock_file)
    local fs = require "nixio.fs"
    local sys = require "luci.sys"

    if fs.access(lock_file) then
        local pid = fs.readfile(lock_file) or ""
        pid = pid:gsub("%s+", "")

        if pid:match("^%d+$") and fs.access("/proc/" .. pid) then
            local cmdline = fs.readfile("/proc/" .. pid .. "/cmdline") or ""
            if cmdline:find("gecikme_haritasi", 1, true) then
                return true, pid
            end
        end

        fs.unlink(lock_file)
        sys.call("rmdir /tmp/gecikme_test.lock.d 2>/dev/null")
    end

    return false, nil
end

function is_probe_running()
    local fs = require "nixio.fs"
    local pid_file = "/tmp/gecikme_probe.pid"

    if not fs.access(pid_file) then
        return false
    end

    local pid = (fs.readfile(pid_file) or ""):gsub("%s+", "")

    if not pid:match("^%d+$") then
        return false
    end

    local cmdline = fs.readfile("/proc/" .. pid .. "/cmdline") or ""

    if cmdline:find("/usr/bin/gecikme_probe.sh", 1, true) then
        return true
    end

    return false
end

function get_cron_config(cron_pref)
    local fs = require "nixio.fs"
    local pref = (fs.readfile(cron_pref) or ""):gsub("%s+", "")
    if pref == "disabled" then
        return "0", "3"
    end
    local d, h = pref:match("^(%d+):(%d+)$")
    if d and h then
        local dn = tonumber(d)
        local hn = tonumber(h)
        if dn and dn >= 3 and dn <= 30 and hn and hn >= 0 and hn <= 23 then
            return tostring(dn), tostring(hn)
        end
    end

    local cron = fs.readfile("/etc/crontabs/root") or ""
    local ch, cd = cron:match("0 (%d+) %*/(%d+) %* %* /usr/bin/gecikme_haritasi%.sh")
    if ch and cd then
        local dn = tonumber(cd) or 5
        if dn < 3 then dn = 3 end
        return tostring(dn), tostring(tonumber(ch) or 3)
    end

    return "5", "3"
end

function update_cron_entry(days, hour, cron_pref)
    local fs = require "nixio.fs"
    local sys = require "luci.sys"
    local cron_file = "/etc/crontabs/root"
    local raw = fs.readfile(cron_file) or ""
    local lines = {}

    for line in raw:gmatch("[^\r\n]+") do
        if not line:find("/usr/bin/gecikme_haritasi.sh", 1, true) then
            table.insert(lines, line)
        end
    end

    local d_num = tonumber(days) or 0
    local h_num = tonumber(hour) or 3
    if h_num < 0 or h_num > 23 then h_num = 3 end

    if d_num >= 3 and d_num <= 30 then
        table.insert(lines, string.format("0 %d */%d * * /usr/bin/gecikme_haritasi.sh >/dev/null 2>&1", h_num, d_num))
        fs.writefile(cron_pref, string.format("%d:%d", d_num, h_num))
    else
        fs.writefile(cron_pref, "disabled")
    end

    local new_content = table.concat(lines, "\n")
    if #lines > 0 then
        new_content = new_content .. "\n"
    end
    fs.writefile(cron_file, new_content)
    sys.call("PATH=/usr/sbin:/usr/bin:/sbin:/bin /etc/init.d/cron restart >/dev/null 2>&1")
end

function parse_tsv(file_path)
    local fs = require "nixio.fs"
    local list = {}
    local raw = fs.readfile(file_path) or ""
    for line in raw:gmatch("[^\r\n]+") do
        local name, ip, ping, loss = line:match("([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)")
        if name then
            table.insert(list, {name = name, ip = ip, ping = tonumber(ping) or 999, loss = tonumber(loss) or 100})
        end
    end
    return list
end

function mask_token(t)
    if not t or #t == 0 then return "" end
    if #t <= 8 then
        return "****"
    end
    return t:sub(1, 4) .. string.rep("*", #t - 8) .. t:sub(-4)
end

-- Same check as the HG633 controllers: authenticated root POST carrying the
-- session URL token. (The original accepted any root POST on this LuCI.)
function verify_csrf()
    local http = require "luci.http"
    local ctx = require("luci.dispatcher").context
    return http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root"
        and ctx.urltoken and ctx.urltoken.stok and http.formvalue("token") == ctx.urltoken.stok or false
end

-- HG633: the upstream "upload installer script and run it" update path is
-- removed; updates come only through the signed add-on catalog (Software).

function do_action()
    local http = require "luci.http"
    local fs = require "nixio.fs"
    local sys = require "luci.sys"
    local act = http.formvalue("act")

    local token_file = "/etc/config/gecikme_haritasi_token"
    local meta_file = "/etc/config/gecikme_haritasi_meta.json"
    local probe_pref = "/etc/config/gecikme_haritasi_probe"
    local probe_state_file = "/tmp/gecikme_probe_status.json"
    local probe_res_file = "/tmp/gecikme_probe_results.tsv"
    local cron_pref = "/etc/config/gecikme_haritasi_cron"
    local results_file = "/tmp/gecikme_results.tsv"
    local log_file = "/tmp/gecikme_webui.log"
    local update_log = "/tmp/gecikme_update.log"
    local lock_file = "/tmp/gecikme_test.lock"
    local script_path = "/usr/bin/gecikme_haritasi.sh"

    http.prepare_content("application/json")

    if act ~= "status" then
        if http.getenv("REQUEST_METHOD") ~= "POST" then
            http.status(405, "Method Not Allowed")
            json_out({status = "err", msg = "Güvenlik nedeniyle bu işlem yalnızca POST metodu ile yapılabilir."})
            return
        end
        if not verify_csrf() then
            http.status(403, "Forbidden")
            json_out({status = "err", msg = "CSRF doğrulaması başarısız oldu. Sayfayı yenileyip tekrar deneyin."})
            return
        end
    end

    if act == "save_token" then
        local token = http.formvalue("api_token") or ""
        token = token:gsub("%s+", "")

        if token == "" then
            json_out({status = "err", msg = "Token boş olamaz!"})
            return
        end

        if token:find("*", 1, true) then
            json_out({status = "err", msg = "Lütfen maskelenmiş token yerine yeni API kodunuzun tamamını girin."})
            return
        end

        if not token:match("^[A-Za-z0-9%.%_%-]+$") or #token > 128 then
            json_out({status = "err", msg = "Geçersiz token formatı! Sadece harf, rakam, nokta, tire ve alt çizgi kullanılabilir."})
            return
        end

        fs.writefile(token_file, token)
        fs.chmod(token_file, "0600")

        local resp = sys.exec("/usr/libexec/gecikme-haritasi/curl -fsS --connect-timeout 5 --max-time 15 --max-filesize 65536 -X POST --data-urlencode auth_token@/etc/config/gecikme_haritasi_token https://gecikmeharitasi.net/admin/il_kontrol.php 2>/dev/null") or ""
        resp = resp:gsub("\r", "")
        if resp:match("^OK|") then
            local parts = {}
            for part in resp:gmatch("([^|]+)") do table.insert(parts, part) end
            local u = (parts[2] or "-"):gsub("[\r\n]", "")
            local c = (parts[3] or "-"):gsub("[\r\n]", "")
            local old_meta = jsonc.parse(fs.readfile(meta_file) or "{}") or {}
            old_meta.user = u
            old_meta.city = c
            fs.writefile(meta_file, jsonc.stringify(old_meta))
            fs.chmod(meta_file, "0600")

            if is_probe_running() then
                sys.call("/bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/stop >/dev/null 2>&1; /bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/start >/dev/null 2>&1")
            end
            json_out({status = "ok", msg = "Token doğrulandı ve kaydedildi! Hoş geldin " .. u .. " (" .. c .. "). İsterseniz Probe servisini panelden aktif edebilirsiniz."})
        else
            json_out({status = "err", msg = "Token kaydedildi fakat sunucudan doğrulanamadı. Lütfen kodu kontrol edin."})
        end

    elseif act == "toggle_probe" then
        local enable = http.formvalue("enable")
        if enable == "1" then
            fs.writefile(probe_pref, "enabled\n")
            fs.writefile(probe_state_file, '{"online":true,"last_hb":"Başlatılıyor...","target_count":0}')
            sys.call("/bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/stop >/dev/null 2>&1; /bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/start >/dev/null 2>&1")
            json_out({status = "ok", msg = "5 Dakikalık Probe servisi etkinleştirildi ve başlatıldı."})
        else
            fs.writefile(probe_pref, "disabled\n")
            sys.call("/bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/stop >/dev/null 2>&1")
            fs.unlink("/tmp/gecikme_probe.pid")
            fs.unlink("/tmp/gecikme_probe_remote.pid")
            fs.unlink(probe_state_file)
            fs.unlink("/tmp/gecikme_telemetry.kv")
            fs.unlink("/tmp/gecikme_pppoe_cache")
            json_out({status = "ok", msg = "Probe servisi durduruldu ve devre dışı bırakıldı."})
        end

    elseif act == "set_cron" then
        local days = http.formvalue("days") or "5"
        local hour = http.formvalue("hour") or "3"
        local d_num = tonumber(days) or 0
        local h_num = tonumber(hour) or 3

        if d_num ~= 0 and d_num < 3 then
            json_out({status = "err", msg = "Kapsamlı rota analizi en az 3 günde bir olacak şekilde ayarlanabilir."})
            return
        end
        if h_num < 0 or h_num > 23 then
            h_num = 3
        end

        update_cron_entry(tostring(d_num), tostring(h_num), cron_pref)
        if d_num == 0 then
            json_out({status = "ok", msg = "Otomatik rota analizi devre dışı bırakıldı."})
        else
            json_out({status = "ok", msg = string.format("Otomatik analiz %d günde bir saat %02d:00 olarak ayarlandı.", d_num, h_num)})
        end

    elseif act == "start_test" then
        -- Güncelleme devam ediyorsa yeni test başlatma
        if fs.access("/tmp/gecikme_update.lock") then
            json_out({
                status = "err",
                msg = "Güncelleme devam ederken yeni analiz başlatılamaz."
            })
            return
        end

        local running = is_running(lock_file)
        if running then
            json_out({status = "running", msg = "Test zaten çalışıyor."})
        else
            if sys.call("command -v setsid >/dev/null 2>&1") == 0 then
                sys.call("setsid " .. script_path .. " < /dev/null > " .. log_file .. " 2>&1 &")
            else
                sys.call("(" .. script_path .. " < /dev/null > " .. log_file .. " 2>&1) &")
            end
            json_out({status = "started", msg = "Kapsamlı analiz başlatıldı."})
        end

    elseif act == "stop_test" then
        local running, pid = is_running(lock_file)
        if not running or not pid or not pid:match("^%d+$") then
            json_out({status = "stopped", msg = "Çalışan test bulunamadı."})
            return
        end

        local cmdline = fs.readfile("/proc/" .. pid .. "/cmdline") or ""
        if not cmdline:find("gecikme_haritasi", 1, true) then
            http.status(409, "Conflict")
            json_out({status = "err", msg = "PID doğrulanamadı."})
            return
        end

        sys.call("pkill -TERM -P " .. pid .. " 2>/dev/null")
        sys.call("kill -TERM -" .. pid .. " 2>/dev/null")
        sys.call("kill -TERM " .. pid .. " 2>/dev/null")

        local stopped = false
        for i = 1, 4 do
            if sys.call("kill -0 " .. pid .. " 2>/dev/null") ~= 0 then
                stopped = true
                break
            end
            sys.call("sleep 1")
        end

        if not stopped then
            sys.call("pkill -KILL -P " .. pid .. " 2>/dev/null")
            sys.call("kill -KILL -" .. pid .. " 2>/dev/null")
            sys.call("kill -KILL " .. pid .. " 2>/dev/null")
        end

        fs.unlink(lock_file)
        sys.call("rmdir /tmp/gecikme_test.lock.d 2>/dev/null")
        sys.call("rm -rf -- /tmp/gecikme_haritasi_" .. pid .. " 2>/dev/null")

        local current_log = fs.readfile(log_file) or ""
        fs.writefile(log_file, current_log .. "\n\n[!] TEST KULLANICI TARAFINDAN DURDURULDU.\n")

        json_out({status = "stopped", msg = "Test ve bağlı süreçleri sonlandırıldı."})

    elseif act == "uninstall" then
        sys.call(script_path .. " --uninstall >/tmp/gecikme_uninstall.log 2>&1 &")
        json_out({status = "ok", msg = "Gecikme Haritası kaldırılıyor. Ana sayfaya yönlendiriliyorsunuz..."})

    elseif act == "status" then
        local running = is_running(lock_file)
        local probe_running = is_probe_running()
        local probe_state = jsonc.parse(fs.readfile(probe_state_file) or "{}") or {}
        local log = fs.readfile(log_file) or "Henüz test çalıştırılmadı. API kodunuzu kaydedip testi başlatabilirsiniz."
        local upd_log = fs.readfile(update_log) or ""
        local raw_token = (fs.readfile(token_file) or ""):gsub("%s+", "")
        local meta = jsonc.parse(fs.readfile(meta_file) or "{}") or {}
        local cron_days, cron_hour = get_cron_config(cron_pref)
        -- Line / PPPoE telemetry written by the probe service (3.2.0).
        local telemetry = {}
        if probe_running then
            for line in (fs.readfile("/tmp/gecikme_telemetry.kv") or ""):gmatch("[^\r\n]+") do
                local k, v = line:match("^([%w_]+)=(.*)$")
                if k then telemetry[k] = v end
            end
        end

        json_out({
            version = "3.2.0",
            telemetry = telemetry,
            running = running,
            probe_running = probe_running,
            probe_state = probe_state,
            probe_results = parse_tsv(probe_res_file),
            log = log,
            update_log = upd_log,
            has_token = (#raw_token > 0),
            token_masked = mask_token(raw_token),
            meta = meta,
            cron_days = cron_days,
            cron_hour = cron_hour,
            results = parse_tsv(results_file)
        })
    else
        http.status(400, "Bad Request")
        json_out({status = "err", msg = "Geçersiz işlem."})
    end
end
