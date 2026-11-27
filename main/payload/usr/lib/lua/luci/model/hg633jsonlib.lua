-- Updatable copy of hg633upgradejson. Paths containing "upgrade" are never
-- replaced by firmware updates, so routers first installed before 2026-11-24
-- keep an ASCII-only reader there and reject UTF-8 text (Turkish characters).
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

-- Bounded ASCII JSON reader for update manifests/journals. No Lua evaluation.
function M.decode(s)
 assert(type(s)=="string" and #s<=262144,"Invalid JSON length")
 local pos,count=1,0
 local function ws() local _,e=s:find("^[ \t\r\n]*",pos);pos=(e or pos-1)+1 end
 local function str()
  assert(s:sub(pos,pos)=='"');pos=pos+1;local out={}
  while pos<=#s do
   local c=s:sub(pos,pos);pos=pos+1
   if c=='"' then return table.concat(out) end
   if c=='\\' then
    local e=s:sub(pos,pos);pos=pos+1
    local map={['"']='"',['\\']='\\',['/']='/',b='\b',f='\f',n='\n',r='\r',t='\t'}
    if e=='u' then local h=s:sub(pos,pos+3);assert(#h==4 and h:match('^%x+$'));local v=tonumber(h,16);assert(v<128,"Non-ASCII manifest string");c=string.char(v);pos=pos+4
    else c=assert(map[e],"Invalid JSON escape") end
   else assert(c:byte()>=32,"Invalid JSON string") end
   out[#out+1]=c
  end
  error("Unterminated JSON string")
 end
 local value
 value=function(depth)
  assert(depth<12,"JSON too deep");count=count+1;assert(count<20000,"JSON too complex");ws();local c=s:sub(pos,pos)
  if c=='"' then return str()
  elseif c=='{' or c=='[' then
   local object=c=='{';local close=object and '}' or ']';pos=pos+1;ws();local out,seen={},{}
   if s:sub(pos,pos)==close then pos=pos+1;return out end
   while true do
    local key
    if object then ws();key=str();assert(not seen[key],"Duplicate JSON key");seen[key]=true;ws();assert(s:sub(pos,pos)==':');pos=pos+1 else key=#out+1 end
    out[key]=value(depth+1);ws();local sep=s:sub(pos,pos);pos=pos+1
    if sep==close then return out end;assert(sep==',',"Invalid JSON separator")
   end
  elseif s:sub(pos,pos+3)=='true' then pos=pos+4;return true
  elseif s:sub(pos,pos+4)=='false' then pos=pos+5;return false
  else
   local token=s:match('^%-?%d+%.?%d*[eE]?[+%-]?%d*',pos);assert(token and #token>0,"Invalid JSON value")
   assert(not token:match('^%-?0%d') and not token:match('%.$'),"Invalid JSON number");local v=assert(tonumber(token));assert(v==v and v~=math.huge and v~=-math.huge);pos=pos+#token;return v
  end
 end
 local out=value(0);ws();assert(pos==#s+1,"Trailing JSON data");return out
end
return M
