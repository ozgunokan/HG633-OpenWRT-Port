module("luci.controller.hg633usbstorage", package.seeall)
-- HG633 add-on hg633-usb-storage: USB disk status, file manager, safe
-- removal and the optional LAN share. Paths are resolved below the mounted
-- USB volumes only (luci.model.hg633usbstorage), symbolic links refused.

function index()
	entry({"admin", "services", "hg633usbstorage"}, template("hg633usbstorage/panel"), _("USB storage"), 64)
	entry({"admin", "services", "hg633usbstorage", "action"}, call("action")).leaf = true
	entry({"admin", "services", "hg633usbstorage", "upload"}, call("upload")).leaf = true
	entry({"admin", "services", "hg633usbstorage", "download"}, call("download")).leaf = true
end

local function json(data, code)
	local http = require "luci.http"
	if code then http.status(code) end
	http.header("Cache-Control", "no-store")
	http.prepare_content("application/json")
	http.write(require("luci.hg633json").encode(data))
end
local function fail(msg, code) json({ ok = false, msg = msg }, code or 400) end

-- Authenticated root POST carrying the session URL token.
local function post(noparse)
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	return http.getenv("REQUEST_METHOD") == "POST" and ctx.authuser == "root" and ctx.urltoken
		and ctx.urltoken.stok and http.formvalue("token", noparse) == ctx.urltoken.stok or false
end

local function share_status(m)
	local fs = require "nixio.fs"
	local s = m.settings()
	local state = (fs.readfile(m.RUN .. "/share.state") or ""):match("^(%S+)") or "OFF"
	local ip = m.lan_address()
	return { enabled = s.enabled == "1", upload = s.upload == "1", password = s.password == "1", folder = s.folder,
		running = m.share_pid() ~= nil, state = state, url = ip and ("http://" .. ip .. ":" .. m.PORT .. "/") or nil,
		root_password = m.root_has_password() }
end

local function swap_status(m)
	local fs = require "nixio.fs"
	local s = m.settings()
	local size, used = m.swap_usage()
	local state = (fs.readfile(m.RUN .. "/swap.state") or ""):match("^(%S+)") or "OFF"
	if size then state = "ACTIVE" elseif state == "ACTIVE" then state = "NO_DISK" end
	if s.swap ~= "1" and state ~= "BUSY" then state = "OFF" end
	return { enabled = s.swap == "1", size_mb = tonumber(s.swap_mb), active = size ~= nil, state = state,
		size_kb = size, used_kb = used, busy = state == "CREATING" and fs.access(m.RUN .. "/swap.lock") or false }
end

local function status(m)
	local fs = require "nixio.fs"
	local vols = {}
	for _, v in ipairs(m.volumes()) do
		vols[#vols + 1] = { path = v.path, device = v.device, type = v.type, model = v.model, main = v.main, readonly = v.readonly,
			size = v.size, free = v.free, used = v.used, size_h = m.human(v.size), free_h = m.human(v.free), used_h = m.human(v.used) }
	end
	local watcher = {}
	for line in (fs.readfile("/tmp/hg633-usb/state") or ""):gmatch("[^\n]+") do watcher[#watcher + 1] = line end
	return { volumes = vols, watcher = watcher, share = share_status(m), swap = swap_status(m) }
end

local function target(m, vol, rel)
	local v = m.volume(vol or "")
	if not v then return nil, "The USB disk is not connected." end
	local full, clean = m.resolve(v.path, rel or "")
	if not full then return nil, "Path not found." end
	return full, clean, v
end

function action()
	local http = require "luci.http"
	local fs = require "nixio.fs"
	local m = require "luci.model.hg633usbstorage"
	if not post() then return fail("Request refused (session expired?).", 403) end
	local cmd = http.formvalue("cmd")
	if cmd == "status" then return json({ ok = true, data = status(m) }) end

	if cmd == "save" then
		local s = m.settings()
		s.enabled = http.formvalue("enabled") == "1" and "1" or "0"
		s.upload = http.formvalue("upload") == "1" and "1" or "0"
		s.password = http.formvalue("password") == "0" and "0" or "1"
		local folder = (http.formvalue("folder") or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if not m.folder_ok(folder) then return fail("Invalid shared folder name. Use letters, digits, space, dot, dash or underscore.") end
		s.folder = folder
		local ok, err = pcall(m.save, s)
		if not ok then return fail(tostring(err)) end
		if s.enabled == "1" and m.volume(m.MAIN) and folder ~= "" and not fs.stat(m.MAIN .. "/" .. folder) then fs.mkdir(m.MAIN .. "/" .. folder, 755) end
		require("luci.sys").call("lua /usr/libexec/hg633-usb-storage/service restart >/dev/null 2>&1 </dev/null")
		local msg = "Saved."
		if s.enabled == "1" and s.password == "1" and not m.root_has_password() then msg = "Saved, but the share does not start while root has no password." end
		return json({ ok = true, msg = msg, data = status(m) })
	end

	if cmd == "swap" then
		local s = m.settings()
		s.swap = http.formvalue("swap") == "1" and "1" or "0"
		local mb = http.formvalue("swap_mb") or ""
		if not m.SWAP_SIZES[mb] then return fail("Invalid swap size.") end
		s.swap_mb = mb
		local ok, err = pcall(m.save, s)
		if not ok then return fail(tostring(err)) end
		-- Creating the file can take a minute on a slow disk: run in the background.
		require("luci.sys").call("sh -c 'trap \"\" HUP; exec lua /usr/libexec/hg633-usb-storage/service swap' >/dev/null 2>&1 </dev/null &")
		require("nixio").nanosleep(1, 0)
		return json({ ok = true, msg = "Saved.", data = status(m) })
	end

	local full, clean, v = target(m, http.formvalue("vol"), http.formvalue("path"))
	if not full then return fail(clean) end

	if cmd == "list" then
		local st = fs.stat(full)
		if not st or st.type ~= "dir" then return fail("Not a folder.") end
		local rows, more = m.list(full)
		for _, r in ipairs(rows) do r.size_h = r.dir and "" or m.human(r.size);r.date = os.date("%Y-%m-%d %H:%M", r.mtime) end
		return json({ ok = true, path = clean, entries = rows, more = more })
	end
	if cmd == "eject" then
		if v.main then require("luci.sys").call("lua /usr/libexec/hg633-usb-storage/service stop >/dev/null 2>&1") end
		require("luci.sys").call("sync")
		if require("luci.sys").call("umount " .. ("'" .. v.path .. "'") .. " >/dev/null 2>&1") ~= 0 then
			if v.main then require("luci.sys").call("lua /usr/libexec/hg633-usb-storage/service start >/dev/null 2>&1 </dev/null") end
			return fail("The disk is in use and was not removed. Close open files and try again.")
		end
		-- The share server keeps running without the disk and serves it again after reinsertion.
		if v.main then require("luci.sys").call("lua /usr/libexec/hg633-usb-storage/service start >/dev/null 2>&1 </dev/null") end
		return json({ ok = true, msg = "The USB disk can be removed now. Unplug and plug it in again to use it.", data = status(m) })
	end
	if v.readonly then return fail("The USB disk is read-only.") end
	local name = http.formvalue("name")
	if not m.name_ok(name) then return fail("Invalid name.") end
	local item = full .. "/" .. name
	if cmd == "mkdir" then
		if m.kind(item) then return fail("This name already exists.") end
		if not fs.mkdir(item, 755) then return fail("Could not create the folder.") end
	elseif cmd == "rename" then
		local new = http.formvalue("newname")
		if not m.name_ok(new) then return fail("Invalid name.") end
		local k = m.kind(item)
		if not k or k == "lnk" then return fail("Not found.") end
		if new ~= name then
			if m.kind(full .. "/" .. new) and new:lower() ~= name:lower() then return fail("This name already exists.") end
			if not fs.rename(item, full .. "/" .. new) then return fail("Could not rename.") end
		end
	elseif cmd == "delete" then
		local k = m.kind(item)
		if not k or k == "lnk" then return fail("Not found.") end
		local ok, err = m.remove(item)
		if not ok then return fail(err or "Could not delete.") end
	else
		return fail("Unknown action.")
	end
	return json({ ok = true })
end

function upload()
	local http = require "luci.http"
	local fs = require "nixio.fs"
	local m = require "luci.model.hg633usbstorage"
	if not post(true) then return fail("Request refused (session expired?).", 403) end
	local full, clean, v = target(m, http.formvalue("vol", true), http.formvalue("path", true))
	if not full then return fail(clean) end
	if v.readonly then return fail("The USB disk is read-only.") end
	local length = tonumber(http.getenv("CONTENT_LENGTH"))
	if not length or length < 1 then return fail("Empty upload.") end
	if length + 1048576 > m.free_bytes(full) then return fail("Not enough free space on the USB disk.", 507) end
	local tmp = full .. "/" .. m.TMP_PREFIX .. require("luci.sys").uniqueid(8)
	local out, count, name
	local ok, err = pcall(function()
		http.setfilehandler(function(meta, chunk, eof)
			if not meta or meta.name ~= "file" then return end
			if not out and not name then
				count = (count or 0) + 1
				assert(count == 1, "Upload one file at a time.")
				name = assert(m.clean_upload_name(meta.file), "Invalid file name.")
				out = assert(io.open(tmp, "wb"), "Could not write to the USB disk.")
			end
			if out and chunk then assert(out:write(chunk), "Could not write to the USB disk (disk full?).") end
			if out and eof then assert(out:close(), "Could not write to the USB disk.");out = false end
		end)
		http.formvalue("unused")
		assert(name and out == false, "The upload did not complete.")
		local final = assert(m.unique(full, name), "Too many files with this name.")
		assert(fs.rename(tmp, full .. "/" .. final), "Could not save the file.")
		name = final
	end)
	if out then pcall(function() out:close() end) end
	fs.unlink(tmp)
	if not ok then return fail((tostring(err):gsub("^[^:]+:%d+: ", ""))) end
	json({ ok = true, name = name })
end

function download()
	local http = require "luci.http"
	local fs = require "nixio.fs"
	local m = require "luci.model.hg633usbstorage"
	local full, clean = target(m, http.formvalue("vol"), http.formvalue("path"))
	local st = full and m.kind(full) == "reg" and fs.stat(full)
	if not st or st.type ~= "reg" then
		http.status(404, "Not Found");http.prepare_content("text/plain");http.write("Not found.\n");return
	end
	local f = io.open(full, "rb")
	if not f then http.status(404, "Not Found");http.prepare_content("text/plain");http.write("Not found.\n");return end
	local name = full:match("[^/]+$")
	http.header("Cache-Control", "no-store")
	http.header("X-Content-Type-Options", "nosniff")
	http.header("Content-Disposition", "attachment; filename*=UTF-8''" .. name:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
	http.header("Content-Length", string.format("%.0f", st.size))
	http.prepare_content("application/octet-stream")
	while true do
		local chunk = f:read(65536)
		if not chunk then break end
		http.write(chunk)
	end
	f:close()
end
