-- Real template parser with LuCI's fallback to global names, including error().
local dispatcher={context={urltoken={stok='test-token'}}}
dispatcher.build_url=function(...)return '/admin/system/reboot'end
package.loaded['luci.dispatcher']=dispatcher
local fn,line,message=require'luci.template.parser'.parse(assert(arg[1]))
assert(type(fn)=='function',tostring(line)..':'..tostring(message))
for _,case in ipairs({{},{error=''},{error='Operation is busy.'},{reboot=true}})do
 local chunks={}
 local scope={reboot=case.reboot,error=case.error,include=function()end}
 scope.write=function(value)chunks[#chunks+1]=tostring(value)end
 scope.pcdata=function(value)assert(type(value)=='string');return value end
 scope.luci={http={write_json=function(value)scope.write('"'..value..'"')end}}
 setfenv(fn,setmetatable(scope,{__index=_G}));fn()
 local body=table.concat(chunks)
 assert(not body:find('function: 0x',1,true),'Global error function leaked into HTML')
 if case.error and case.error~=''then assert(body:find('Operation is busy.',1,true))
 else assert(not body:find('role="alert"',1,true),'Empty warning rendered')end
 if case.reboot then assert(body:find('Reboot requested.',1,true))end
end
print('REBOOT_REAL_LUCI_RENDER_EMPTY_STRING_MESSAGE_AND_SUCCESS_OK')
