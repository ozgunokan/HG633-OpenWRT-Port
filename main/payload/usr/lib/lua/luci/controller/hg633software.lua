module('luci.controller.hg633software',package.seeall)
local function reply(v,code)
 local h=require'luci.http';local body=require('luci.model.hg633upgradejson').encode(v)
 if code then h.status(code)end
 h.header('Cache-Control','no-store');h.prepare_content('application/json');h.header('Content-Length',tostring(#body));h.write(body)
end
function index()
 entry({'admin','hg633_software_status'},call('status')).leaf=true
 entry({'admin','hg633_software_action'},call('action')).leaf=true
end
function status()reply(require('luci.model.hg633software').status())end
function action()
 local h=require'luci.http';local c=require('luci.dispatcher').context
 if h.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or h.formvalue('token')~=c.urltoken.stok then reply({error='Authenticated POST required'},403);return end
 local op=h.formvalue('action')
 if op~='check' and op~='prepare' then reply({error='Unsupported software action'},400);return end
 local ok,value=pcall(require('luci.model.hg633software').queue,op,c.authsession);reply(ok and value or {error=tostring(value)},ok and 200 or 409)
end
