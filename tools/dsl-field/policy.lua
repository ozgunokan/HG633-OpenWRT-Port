local M={}
function M.ipv4(s)
 if type(s)~='string' or not s:match('^%d+%.%d+%.%d+%.%d+$') then return false end
 local a={};for v in s:gmatch('%d+') do if #v>3 or tonumber(v)>255 then return false end;a[#a+1]=tonumber(v) end
 return #a==4 and a[1]>0 and a[1]<224 and a[1]~=127 and s~='255.255.255.255'
end
function M.lease(text)
 local a,b=(text or ''):match('^ppp%-dsltest%s+([%d.]+)%s+([%d.]+)%s*$')
 if M.ipv4(a) and M.ipv4(b) and a~=b then return a,b end
end
function M.host_route(text,ip)
 if not M.ipv4(ip) then return nil end
 local a,b,c,d=ip:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$');local hex=string.format('%02X%02X%02X%02X',d,c,b,a)
 for line in (text or ''):gmatch('[^\r\n]+') do
  local dev,dest,gateway,flags,ref,use,metric,mask=line:match('^(%S+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(%x+)')
  if dest and dest:upper()==hex and mask:upper()=='FFFFFFFF' then return {device=dev,gateway=gateway,up=tonumber(flags,16)%2==1} end
 end
end
function M.owned_index(expected,current)
 return type(expected)=='string' and expected:match('^%d+$')~=nil and expected==current
end
function M.probe_result(t)
 if (t.https or ''):find('HTTPS_VERIFIED ',1,true) then return 'HTTPS_VERIFIED_OVER_DSL' end
 if (t.http or ''):find('HTTP_RESPONSE ',1,true) then return 'HTTP_REACHABLE_HTTPS_NOT_PROVEN' end
 if (t.dns or ''):find('DNS_RESPONSE rcode=0 ',1,true) then return 'DNS_RESPONSE_NO_HTTP_PROOF' end
 if (t.tcp or ''):find('SOCKET_CONNECTED ',1,true) then return 'TCP_CONNECTED_NO_HTTP_PROOF' end
 return 'NO_SUCCESSFUL_PUBLIC_APPLICATION_PROBE'
end
function M.line(text)
 return (text or ''):match('\nstate:%s*([^\r\n]+)') or (text or ''):match('^state:%s*([^\r\n]+)') or 'Unavailable'
end
function M.led(state,valid,tick)
 state=(state or ''):lower()
 if not valid then return 'off',false end
 if state=='showtime' then return 'solid',true end
 if state=='nosignal' or state=='training' or state=='hankshake' or state=='handshake' then return 'blink',tick%2==0 end
 return 'off',false
end
function M.ppp_result(log,lease)
 if lease and lease~='' then return 'IPCP_UP_ROUTED_INTERNET_NOT_YET_PROVEN' end
 local s=(log or ''):lower()
 if s:find('authentication failed',1,true) or s:find('pap authentication failed',1,true) or s:find('chap authentication failed',1,true) then return 'AUTH_REJECTED' end
 if s:find('pado',1,true) and (s:find('timeout',1,true) or s:find('timed out',1,true)) then return 'NO_PADO_DSL_DATA_PATH_OR_PROVIDER' end
 return 'NO_IPCP_SEE_SANITIZED_LOG'
end
function M.sanitize(s,user,password)
 for _,secret in ipairs({user or '',password or ''}) do
  if #secret>0 then s=s:gsub(secret:gsub('([^%w])','%%%1'),'[REDACTED]') end
 end
 return s
end
return M
