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
 local connected=s.state=='CONNECTED' or s.state=='BOUND' or s.state=='STATIC'
 return s.enabled==true and connected and s.link==true and s.up==true and M.ipv4(s.ip) and s.ip==s.lease_ip and s.default_route==true or false
end
function M.wlan(radios)
 for _,r in ipairs(radios or {})do if r.enabled==true and r.up==true then return true end end
 return false
end
return M
