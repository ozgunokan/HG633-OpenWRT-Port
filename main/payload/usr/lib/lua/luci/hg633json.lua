-- JSON encoding for the device pages. The historical LuCI writer does not
-- correctly escape embedded newlines (DHCP lease text, resolver/static leases).
local M={}
local escapes={['"']='\\"',['\\']='\\\\',['\b']='\\b',['\f']='\\f',['\n']='\\n',['\r']='\\r',['\t']='\\t'}
local function stringvalue(s)
 return '"'..s:gsub('[%z\1-\31\\"]',function(c) return escapes[c] or string.format('\\u%04x',c:byte()) end)..'"'
end
function M.encode(value)
 local t=type(value)
 if t=='nil' then return 'null'
 elseif t=='boolean' then return value and 'true' or 'false'
 elseif t=='number' then return value==value and value~=math.huge and value~=-math.huge and tostring(value) or 'null'
 elseif t=='string' then return stringvalue(value)
 elseif t=='table' then
  local out={};local n=#value;local array=n>0
  for k in pairs(value) do if type(k)~='number' or k<1 or k>n or k%1~=0 then array=false;break end end
  if array then for i=1,n do out[#out+1]=M.encode(value[i]) end;return '['..table.concat(out,',')..']' end
  for k,v in pairs(value) do out[#out+1]=stringvalue(tostring(k))..':'..M.encode(v) end
  return '{'..table.concat(out,',')..'}'
 end
 error('Unsupported JSON value')
end
return M
