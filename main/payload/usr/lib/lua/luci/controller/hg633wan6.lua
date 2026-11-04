module('luci.controller.hg633wan6',package.seeall)
function index()
 entry({'admin','network','network','wan6'},call('page'),nil).leaf=true
end
function page()
 local wan=require'luci.model.hg633wan'
 local cfg=require'luci.model.hg633changes'.config('wan',wan.read())
 local supported=type(wan.ipv6_supported)=='function' and wan.ipv6_supported()
 luci.http.header('Cache-Control','no-store')
 require'luci.template'.render('hg633/wan6-settings',{settings=require'luci.model.hg633wan6'.from_wan(cfg),supported=supported})
end
