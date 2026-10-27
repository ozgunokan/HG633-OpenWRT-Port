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
-- Kit release floor (2026-10-01T00:00:00Z). A clock BEFORE this is certainly
-- wrong. A clock after it is only "not obviously wrong", never proof.
M.CLOCK_FLOOR=1790812800
function M.clock_before_floor(epoch) return type(epoch)=='number' and epoch<M.CLOCK_FLOOR end
-- mbedTLS date flags: BADCERT_EXPIRED 0x01, BADCRL_EXPIRED 0x20,
-- BADCERT_FUTURE 0x200, BADCRL_FUTURE 0x400. 0xFFFFFFFF = no verification ran.
local DATE_BITS={1,32,512,1024}
local NOT_VERIFIED=4294967295
-- Parse a dsl-netprobe HTTPS_FAILED line into separate facts. Certificate
-- date failure and router clock suspicion are kept apart: a really expired
-- or future certificate, a broken server or an extra trust failure must not
-- be reported as "only the clock is wrong".
function M.tls_failure(text)
 local line=(text or ''):match('HTTPS_FAILED[^\n]*');if not line then return nil end
 local flags=tonumber(line:match('verify_flags=(%d+)'))
 local epoch=tonumber(line:match('clock_epoch=(%d+)'))
 local r={tls_code=tonumber(line:match('tls_code=(%-?%d+)')),verify_flags=flags,probe_clock_epoch=epoch,
  -- 0 = no certificate checked yet (or it passed and a later step failed);
  -- non-zero = a presented certificate was checked and rejected.
  certificate_rejected=flags~=nil and flags~=0 and flags~=NOT_VERIFIED,
  router_clock_before_release_floor=M.clock_before_floor(epoch)}
 if r.certificate_rejected then
  local date=0;for _,b in ipairs(DATE_BITS) do if math.floor(flags/b)%2==1 then date=date+b end end
  r.certificate_date_check_failed=date>0
  r.other_verify_flags=flags-date
  -- Clock is only *suspected* when the date bits are the sole failure AND
  -- the router clock is before the kit release floor.
  r.router_clock_suspected=date>0 and flags-date==0 and r.router_clock_before_release_floor
 end
 return r
end
function M.probe_result(t)
 if (t.https or ''):find('HTTPS_VERIFIED ',1,true) then return 'HTTPS_VERIFIED_OVER_DSL' end
 if (t.http or ''):find('HTTP_RESPONSE ',1,true) then return 'HTTP_REACHABLE_HTTPS_NOT_PROVEN' end
 -- A certificate was presented and checked, but the server identity was
 -- NOT verified: this is neither verified HTTPS nor general Internet proof.
 local tls=M.tls_failure(t.https)
 if tls and tls.certificate_rejected then return 'TLS_CERTIFICATE_RECEIVED_IDENTITY_NOT_VERIFIED' end
 if (t.dns or ''):find('DNS_RESPONSE rcode=0 ',1,true) then return 'DNS_RESPONSE_NO_HTTP_PROOF' end
 if (t.tcp or ''):find('SOCKET_CONNECTED ',1,true) or (t.dns_tcp or ''):find('SOCKET_CONNECTED ',1,true) then return 'TCP_CONNECTED_NO_HTTP_PROOF' end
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
-- The child can still be between fork and exec when the parent returns.
-- Never turn that first ownership miss into an immediate PPP failure.
function M.wait_ppp(c,seconds,grace)
 local start=c.now();local deadline=start+(seconds or 90);local startup=start+(grace or 5);local seen=false
 local function result(reason) return {reason=reason,owned_process_seen=seen,elapsed_seconds=math.max(0,c.now()-start)} end
 while c.now()<deadline do
  if M.lease(c.lease()) then return result('IPCP_UP') end
  if c.owned() then seen=true
  elseif seen then return result('PROCESS_EXITED')
  elseif c.now()>=startup then return result('PROCESS_NOT_OBSERVED') end
  c.sleep()
 end
 return result('TIMEOUT')
end
function M.ppp_result(log,lease,wait)
 if M.lease(lease or '') then return 'IPCP_UP_ROUTED_INTERNET_NOT_YET_PROVEN' end
 local s=(log or ''):lower()
 if s:find('authentication failed',1,true) or s:find('pap authentication failed',1,true) or s:find('chap authentication failed',1,true) then return 'AUTH_REJECTED' end
 if s:find('pado',1,true) and (s:find('timeout',1,true) or s:find('timed out',1,true)) then return 'NO_PADO_DSL_DATA_PATH_OR_PROVIDER' end
 if s:find('unrecognized option',1,true) or s:find('unknown option',1,true) or s:find('couldn\'t load plugin',1,true) then return 'PPPD_CONFIGURATION_OR_PLUGIN_ERROR' end
 if s:match('^%s*$') and wait then
  if wait.reason=='PROCESS_NOT_OBSERVED' then return 'PPPD_START_NOT_CONFIRMED_EMPTY_LOG' end
  if wait.reason=='PROCESS_EXITED' then return 'PPPD_EXITED_WITHOUT_LOG' end
  if wait.reason=='TIMEOUT' then return 'PPPD_NO_LOG_BEFORE_TIMEOUT' end
 end
 return 'NO_IPCP_SEE_SANITIZED_LOG'
end
function M.sanitize(s,user,password)
 for _,secret in ipairs({user or '',password or ''}) do
  if #secret>0 then s=s:gsub(secret:gsub('([^%w])','%%%1'),'[REDACTED]') end
 end
 return s
end
return M
