-- Active-low GPIO25 policy. Caller supplies monotonic uptime; no I/O here.
local M={SHORT=0.4,RESET=10,MAX=30,DEBOUNCE=0.12,ARM=1}
function M.new()return {armed=false}end
function M.sample(s,level,now)
 if level~=0 and level~=1 then
  s.armed=false;s.press=nil;s.candidate=nil;s.stable=nil;s.high=nil
  return 'INPUT_UNAVAILABLE'
 end
 if s.candidate~=level then s.candidate=level;s.since=now;return end
 if now-s.since<M.DEBOUNCE then return end
 if s.stable~=level then
  s.stable=level
  if level==0 then
   s.high=nil
   if s.armed then s.press=s.since;s.ready=false end
   s.armed=false
  else
   s.high=now
   local began=s.press;s.press=nil;s.armed=false
   if began then
    local held=s.since-began
    if held>=M.RESET and held<M.MAX then return 'RESET',held end
    if held>=M.SHORT and held<M.RESET then return 'REBOOT',held end
    return 'IGNORED',held
   end
  end
 end
 if level==1 and s.high and now-s.high>=M.ARM then s.armed=true end
 if level==0 and s.press then
  local held=now-s.press
  if held>=M.MAX then s.press=nil;return 'HOLD_CANCELLED',held end
  if held>=M.RESET and not s.ready then s.ready=true;return 'RESET_READY',held end
 end
end
return M
