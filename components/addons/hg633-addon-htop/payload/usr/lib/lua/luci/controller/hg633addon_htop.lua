module("luci.controller.hg633addon_htop",package.seeall)
-- No page. System > Software does not run an add-on's start script after an
-- installation, only the next boot does. The web interface calls index() with
-- the page that follows, so htop gets its /usr/bin link right away.
function index()
 local fs=require "nixio.fs"
 if not fs.access("/usr/bin/htop") and not fs.readlink("/usr/bin/htop") then
  require("luci.sys").call("/bin/sh /usr/share/hg633-addons/hg633-addon-htop/start >/dev/null 2>&1 </dev/null")
 end
end
