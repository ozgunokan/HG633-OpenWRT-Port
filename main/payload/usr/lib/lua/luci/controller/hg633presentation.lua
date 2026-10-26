module("luci.controller.hg633presentation",package.seeall)
function index()
 entry({"admin","about"},template("hg633/about"),_("About"),1000)
end
