-- Device test: hg633lan.uci_parse must equal libuci get_all on every
-- settings file, and re-reads must not grow memory.
-- Run on the router: lua uci-parse-compare.lua
local fs=require "nixio.fs"
local lan=require "luci.model.hg633lan"
local function norm(all)
 local out={}
 for name,s in pairs(all or {}) do
  local key=s[".anonymous"] and ("#"..tostring(s[".index"])) or name
  local c={};for k,v in pairs(s) do if not (k==".name" and s[".anonymous"]) then c[k]=type(v)=="table" and table.concat(v,"\1") or tostring(v) end end
  out[key]=c
 end
 return out
end
local function same(a,b,path,bad)
 for k,v in pairs(a) do
  if type(v)=="table" then if type(b[k])~="table" then bad[#bad+1]=path..k else same(v,b[k],path..k..".",bad) end
  elseif v~=b[k] then bad[#bad+1]=path..k end
 end
 for k in pairs(b) do if a[k]==nil then bad[#bad+1]=path..k end end
end
local dirs={"/etc/config"};for d in fs.glob("/etc/hg633/*-config") do dirs[#dirs+1]=d end
local files,diff=0,0
for _,dir in ipairs(dirs) do
 for f in fs.dir(dir) or function() end do
  local path=dir.."/"..f;local st=fs.stat(path)
  if st and st.type=="reg" and not f:find("[%.%-]") then
   files=files+1
   local mine,err=lan.uci_parse(fs.readfile(path) or "")
   local ref=require("luci.model.uci").cursor(dir):get_all(f)
   local bad={};if mine then same(norm(mine),norm(ref),"",bad) else bad={"parse:"..tostring(err)} end
   if #bad>0 then diff=diff+1;print("DIFF",path,table.concat(bad," ",1,math.min(#bad,6))) end
  end
 end
end
-- Re-read a changing copy of one file: RSS must stay flat.
local src=fs.readfile("/etc/hg633/wifi-config/wifi") or "config radio 'wl0'\n"
fs.mkdir("/tmp/uci-parse-test",700)
local function rss() collectgarbage("collect");return tonumber((fs.readfile("/proc/self/status") or ""):match("VmRSS:%s*(%d+)")) end
local start
for i=1,2000 do
 fs.writefile("/tmp/uci-parse-test/t.new",src.."# "..i.."\n");fs.rename("/tmp/uci-parse-test/t.new","/tmp/uci-parse-test/t")
 assert(lan.uci_all("/tmp/uci-parse-test","t"))
 if i==200 then start=rss() end
end
local grow=rss()-start
print("UCI_PARSE files="..files.." diff="..diff.." rss_growth_kB="..grow)
os.exit((diff==0 and grow<=16) and 0 or 1)
