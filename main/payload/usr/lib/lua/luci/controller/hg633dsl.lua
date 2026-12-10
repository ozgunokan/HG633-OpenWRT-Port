module('luci.controller.hg633dsl',package.seeall)
function index()
 entry({'admin','status','dsl'},call('page'),_('DSL Statistics'),8).leaf=true
 entry({'admin','hg633_dsl_status'},call('status')).leaf=true
 entry({'admin','hg633_dsl_overview'},call('overview')).leaf=true
 entry({'admin','hg633_snr_status'},call('snrstatus')).leaf=true
 entry({'admin','hg633_snr_apply'},call('snrapply')).leaf=true
 entry({'admin','hg633_snr_confirm'},call('snrconfirm')).leaf=true
end
function page()
 luci.http.header('Cache-Control','no-store')
 require('luci.template').render('hg633/dsl',{snapshot=require('luci.model.hg633dsl').snapshot()})
end
function status()
 luci.http.header('Cache-Control','no-store');luci.http.prepare_content('application/json')
 luci.http.write(require('luci.hg633json').encode(require('luci.model.hg633dsl').snapshot()))
end

local function json(v,code)
 if code then luci.http.status(code) end
 local body=require('luci.hg633json').encode(v)
 luci.http.header('Cache-Control','no-store');luci.http.prepare_content('application/json');luci.http.header('Content-Length',tostring(#body))
 luci.http.write(body)
end
function overview()
 json({dsl=require('luci.model.hg633dsl').overview(),wan_device=require('luci.model.hg633wanlink').logical()})
end
function snrstatus()
 local c=require('luci.dispatcher').context
 if c.authuser~='root' or luci.http.getenv('REQUEST_METHOD')~='GET' then json({error='Authenticated GET required'},403);return end
 local ok,result=pcall(require('luci.model.hg633snr').webstatus)
 json(ok and result or {error='SNR status unavailable'},ok and 200 or 503)
end
function snrapply()
 local http=luci.http;local c=require('luci.dispatcher').context
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local m=require 'luci.model.hg633snr';local value=http.formvalue('target')
 if not m.validate(value) then json({error='Select Auto or an integer from 1 to 10'},400);return end
 local cfg={target=value}
 if require('luci.model.hg633changes').capture('snr',cfg,{target=m.saved()}) then return end
 local ok,result=pcall(m.queue,value);json(ok and result or {error=tostring(result)},ok and 200 or 409)
end
-- DSL bridge: keep or revert a retrained target (see hg633snr.runtask).
function snrconfirm()
 local http=luci.http;local c=require('luci.dispatcher').context
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local ok,result=pcall(require('luci.model.hg633snr').decide,http.formvalue('id'),http.formvalue('action') or 'keep')
 json(ok and result or {error=tostring(result)},ok and 200 or 409)
end
