-- Pure status decisions; no GPIO, interface or network operations.
local M={}
function M.ipv4(s)
 if type(s)~='string' then return false end
 local a,b,c,d=s:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
 if not a then return false end
 a,b,c,d=tonumber(a),tonumber(b),tonumber(c),tonumber(d)
 return a>0 and a<224 and a~=127 and b<=255 and c<=255 and d<=255 and not(a==169 and b==254)
end
function M.internet(s)
 -- DSL bridge: the downstream router owns the session. Light while the line
 -- is in sync and the bridge is up.
 if s.state=='BRIDGED' then return s.enabled==true and s.link==true and s.up==true end
 local connected=s.state=='CONNECTED' or s.state=='BOUND' or s.state=='STATIC'
 return s.enabled==true and connected and s.link==true and s.up==true and M.ipv4(s.ip) and s.ip==s.lease_ip and s.default_route==true or false
end
function M.wlan(radios)
 for _,r in ipairs(radios or {})do if r.enabled==true and r.up==true then return true end end
 return false
end
-- Exact argv ownership, not a substring/PID-only match. A dead/stale PID
-- or an unrelated field command must never suppress the normal DSL LED.
function M.dsl_owner(pid,command)
 if type(pid)~='string' or not pid:match('^%s*[1-9]%d*%s*$') or type(command)~='string' then return false end
 local argv={};for value in command:gmatch('([^%z]+)%z') do argv[#argv+1]=value end
 return #argv==4 and (argv[1]=='/usr/bin/lua' or argv[1]=='lua') and
  argv[3]:sub(1,1)=='/' and argv[2]==argv[3]..'/field.lua' and argv[4]=='led-watch' and
  command==table.concat(argv,'\0')..'\0' or false
end
function M.safe(fn)
 local ok,on,reason=pcall(fn)
 if not ok then return false,'Status unavailable' end
 return on==true,tostring(reason or '')
end
function M.drive(name,on,delegated,cache,write,reconcile)
 if name=='dsl' and delegated then cache.dsl=nil;return 'delegated' end
 local level=on and 0 or 1
 if cache[name]~=level or reconcile then write(name,on);cache[name]=level end
 return on and 'on' or 'off'
end
return M
