local controller=assert(arg[1])
local fs=require'nixio.fs';nixio=require'nixio';nixio.fs=fs
local http,dispatcher,template,sys={},{context={}}, {},{}
luci=luci or {};luci.http=http;luci.template=template;luci.sys=sys
package.loaded['luci.http']=http;package.loaded['luci.dispatcher']=dispatcher
package.loaded['luci.template']=template;package.loaded['luci.sys']=sys
local fields,method,code,rendered,queued={},'GET',200,nil,{}
http.formvalue=function(name)return fields[name]end
http.getenv=function(name)if name=='REQUEST_METHOD'then return method end end
http.status=function(value)code=value end
template.render=function(name,scope)rendered={name=name,scope=scope}end
sys.reboot=function()error('Real reboot forbidden in test')end
local blocked=false;local access=fs.access
fs.access=function(path)if path=='/tmp/hg633-network-change.lock'or path=='/hg633-reset.pending'then return blocked end;return access(path)end
dispatcher.context.authuser='root';dispatcher.context.urltoken={stok='fixture-token'}
assert(loadfile(controller))()
local system=require'luci.controller.admin.system'
system.fork_exec=function(command)queued[#queued+1]=command end
system.action_reboot();assert(#queued==0 and not rendered.scope.reboot and rendered.name=='hg633/reboot')
fields={confirm='1'};system.action_reboot();assert(rendered.scope.confirm_reboot and #queued==0,'Review GET must not reboot')
fields={reboot='1',token='fixture-token'};system.action_reboot();assert(code==403 and #queued==0)
method='POST';fields.token='wrong';system.action_reboot();assert(code==403 and #queued==0)
fields.token='fixture-token';system.action_reboot();assert(code==400 and #queued==0,'Explicit confirmation is required')
fields.confirm='1'
fields.token='fixture-token';blocked=true;system.action_reboot();assert(code==409 and #queued==0)
blocked=false;code=200;system.action_reboot();assert(code==200 and rendered.scope.reboot and #queued==1)
assert(queued[1]:find('hg633-button --perform REBOOT',1,true))
local menu={}
system.entry=function(path,target,title,order)menu[table.concat(path,'/')]=title;return{}end
system.alias=function(...)return{}end;system.call=function(...)return{}end;system.form=function(...)return{}end;system.template=function(...)return{}end;system._=function(s)return s end
system.index();assert(menu['admin/system/reboot']=='Reboot')
print('SYSTEM_REBOOT_MENU_POST_TOKEN_LOCK_AND_DEFERRED_ACTION_OK; no real reboot')
