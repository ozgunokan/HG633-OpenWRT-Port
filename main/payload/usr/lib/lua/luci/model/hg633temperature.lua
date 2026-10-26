module('luci.model.hg633temperature',package.seeall)
function snapshot()
 local raw=tonumber(require('luci.sys').exec('/usr/sbin/hg633-temperature --read 2>/dev/null'))
 if not raw or raw<=0 or raw>=255 or raw~=math.floor(raw) then
  return {available=false,estimated=true,assumption='raw-as-fahrenheit',unit_verified=false}
 end
 return {available=true,raw=raw,celsius=(raw-32)*5/9,estimated=true,assumption='raw-as-fahrenheit',unit_verified=false}
end
