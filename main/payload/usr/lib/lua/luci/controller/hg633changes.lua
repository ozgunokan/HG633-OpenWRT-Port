module('luci.controller.hg633changes',package.seeall)
local http=require 'luci.http'
local m=require 'luci.model.hg633changes'
local function ctx() return require('luci.dispatcher').context end
local function json(v,code) if code then http.status(code) end;http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.hg633json').encode(v)) end
function index()
 entry({'admin','hg633_changes_status'},call('status')).leaf=true
 entry({'admin','hg633_changes_action'},call('action')).leaf=true
end
function status()
 if ctx().authuser~='root' or http.getenv('REQUEST_METHOD')~='GET' then json({error='Authenticated GET required'},403);return end
 local ok,s=pcall(m.list)
 -- No NTP or browser time yet this boot (for example DSL bridge mode, where
 -- the modem has no Internet): the page sends the browser clock once.
 if ok then local fs=require 'nixio.fs';s.clock_unsynced=not (fs.access('/tmp/hg633-time/last-sync') or fs.access('/tmp/hg633-time/manual-sync')) or nil end
 json(ok and s or {error='Pending settings are unavailable'},ok and 200 or 500)
end
function action()
 local c=ctx()
 if http.getenv('REQUEST_METHOD')~='POST' or c.authuser~='root' or not c.urltoken or not c.urltoken.stok or http.formvalue('token')~=c.urltoken.stok then json({error='Authenticated POST required'},403);return end
 local ok,result=pcall(function()
  local a=http.formvalue('action');local kind=http.formvalue('kind')
  if a=='begin' then return m.begin(c.authsession)
  elseif a=='next' then
   assert(m.owned(c.authsession),'No owned apply is running')
   local s=m.list();if #s.items==0 then return {complete=true} end
   local d=m.read(s.items[1].kind);return {kind=d.kind,version=d.version,fields=d.fields}
  elseif a=='ack' then m.acknowledge(kind,http.formvalue('version'),c.authsession);return {accepted=true}
  elseif a=='finish' then return m.finish(c.authsession)
  elseif a=='discard' then return m.discard(kind)
  else error('Invalid changes action') end
 end)
 -- Errors reach the page without Lua file positions.
 json(ok and result or {error=(tostring(result):gsub('/[%w_./%-]+%.lua:%d+:%s*',''))},ok and 200 or 409)
end
