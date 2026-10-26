local M={}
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
