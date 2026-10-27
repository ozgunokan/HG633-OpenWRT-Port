local M={}
local function enc(v)
 local t=type(v)
 if t=='table' then
  if #v>0 or next(v)==nil then local r={} for i,x in ipairs(v) do r[i]=enc(x) end return '['..table.concat(r,',')..']' end
  local ks={} for k in pairs(v) do ks[#ks+1]=tostring(k) end table.sort(ks)
  local r={} for _,k in ipairs(ks) do r[#r+1]=string.format('%q',k)..':'..enc(v[k]) end return '{'..table.concat(r,',')..'}'
 elseif t=='string' then return string.format('%q',v) else return tostring(v) end
end
M.encode=enc;return M
