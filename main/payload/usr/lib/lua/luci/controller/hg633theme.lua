module('luci.controller.hg633theme',package.seeall)
local http=require 'luci.http'
local m=require 'luci.model.hg633theme'
function index()
 entry({'admin','system','themes'},call('page')).leaf=true
 entry({'admin','hg633_theme_apply'},call('apply')).leaf=true
 entry({'admin','hg633_lang_apply'},call('lang')).leaf=true
end
function page() http.redirect(require('luci.dispatcher').build_url('admin','system','system')..'#themes') end
local function json(data,code) if code then http.status(code) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.hg633json').encode(data)) end
function apply()
 local c=require('luci.dispatcher').context
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local v={mode=http.formvalue('mode')};local ok,why=m.validate(v)
 if not ok then json({error=why},400);return end
 if require('luci.model.hg633changes').capture('theme',v,m.read()) then return end
 local worked,result=pcall(m.configure,v);if not worked then json({error='Could not save theme'},500);return end
 json(result)
end
function lang()
 local c=require('luci.dispatcher').context
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local ok,v=pcall(m.lang_configure,http.formvalue('lang') or '')
 if not ok then json({error='Choose English or Türkçe'},400);return end
 json({lang=v})
end
