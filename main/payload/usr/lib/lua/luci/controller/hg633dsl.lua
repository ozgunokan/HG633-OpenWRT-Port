module('luci.controller.hg633dsl',package.seeall)
function index()
 entry({'admin','status','dsl'},call('page'),_('DSL Statistics'),8).leaf=true
 entry({'admin','hg633_dsl_status'},call('status')).leaf=true
end
function page()
 luci.http.header('Cache-Control','no-store')
 require('luci.template').render('hg633/dsl',{snapshot=require('luci.model.hg633dsl').snapshot()})
end
function status()
 luci.http.header('Cache-Control','no-store');luci.http.prepare_content('application/json')
 luci.http.write(require('luci.hg633json').encode(require('luci.model.hg633dsl').snapshot()))
end
