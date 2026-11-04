module("luci.model.hg633upgrade",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local n=require "nixio"
local json=require "luci.model.hg633upgradejson"
root="" -- only changed by the isolated native test harness
function base() return root.."/etc/hg633/update" end
function pending() return base().."/pending" end
function q(s) return "'"..s:gsub("'","'\\''").."'" end
local function read(p) return fs.readfile(p) end
function now() return tonumber((read("/proc/uptime") or ""):match("^[%d%.]+")) or 0 end
local function permissions(bits) return tonumber(string.format("%o",bits)) end
function atomic(p,s,mode)
 local f=assert(n.open(p..".new","w",mode and permissions(mode) or 600));assert(f:writeall(s));assert(f:sync());f:close();assert(fs.rename(p..".new",p))
end
local function sync() assert(sys.call("sync")==0) end
function mkdir(p) assert(sys.call("mkdir -p "..q(p))==0);assert(fs.chmod(p,700)) end
local function wipe(p)
 assert(p==pending() or p==base().."/previous" or p==base().."/staging")
 assert(sys.call("rm -rf "..q(p))==0)
end
function sha(p)
 local h=sys.exec("/usr/sbin/hg633-sha256 "..q(p)):match("^(%x+)")
 assert(h and #h==64,"SHA256 failed");return h
end
function allowed(p)
 if type(p)~="string" or #p>180 or p:find("[^%w_./%-]") or p:find("//",1,true) or p:sub(1,1)=="/" then return false end
 for part in p:gmatch("[^/]+") do if part=="." or part==".." then return false end end
 if p:sub(-1)=="/" then return false end
 -- Recovery, updater, authentication, personal settings, boot and NAND code
 -- cannot be replaced by an application update.
 if p=='usr/lib/lua/luci/view/admin_system/packages.htm' or p=='usr/share/hg633-packages/policy.json' or p=='usr/share/hg633-packages/core-abi' or p=='usr/share/hg633-packages/network-abi' or p=='usr/share/hg633-packages/catalog-channel' or p=='opt/zapret/nfq/nfqws' or p:match('^opt/zapret/files/fake/[%w_.%-]+%.bin$') then return true end
 if p=='lib/modules/hg633_factory_ro.ko'then return true end -- Fixed RO factory reader; manifest still pins exact board/kernel.
 if p=="usr/share/hg633-routing/wifi-rf.json" then return false end -- Device-specific calibration is never an application update.
 if p:find("upgrade",1,true) or p:find("firmware",1,true) or p:find("hg633-main-flash",1,true) or p:find("hg633-sha256",1,true) then return false end
 return p=="usr/libexec/hg633-doh-engine" or p=="usr/libexec/hg633-haveged" or p=="usr/share/hg633-doh/ca-certificates.crt"
  or p:match("^usr/lib/lua/luci/controller/hg633[%w_%-]*%.lua$")~=nil
  or p:match("^usr/lib/lua/luci/model/hg633[%w_%-]*%.lua$")~=nil
  or p=="usr/lib/lua/luci/hg633json.lua"
  or p=="usr/lib/lua/luci/controller/admin/system.lua"
  or p=="usr/lib/lua/luci/controller/admin/network.lua"
  or p=="usr/lib/lua/luci/controller/admin/status.lua"
  or p:match("^usr/lib/lua/luci/view/hg633/[%w_%-]+%.htm$")~=nil
  or p:match("^usr/lib/lua/luci/view/themes/hg633%-modern/[%w_%-]+%.htm$")~=nil
  or p:match("^www/luci%-static/hg633%-modern/[%w_./%-]+$")~=nil
  or (p:match("^usr/sbin/hg633%-%w[%w_%-]*$")~=nil and not p:find("storage",1,true) and not p:find("supervisor",1,true))
  or p:match("^usr/share/hg633%-routing/[%w_.%-]+$")~=nil
  or p:match("^usr/share/hg633%-offload/[%w_%-]+$")~=nil
end
local function parents(p)
 local accum=root
 for part in p:gmatch("[^/]+") do
  accum=accum.."/"..part
  assert(not fs.readlink(accum),"Symlink in target path")
  local st=fs.lstat(accum)
  if st then assert(st.type=="dir","Non-directory or symlink in target path") end
 end
end
local function target(p)
 assert(allowed(p),"Protected or invalid application path: "..tostring(p))
 parents(p:match("^(.*)/[^/]+$"));assert(not fs.readlink(root.."/"..p),"Symlink target refused");local st=fs.lstat(root.."/"..p)
 assert(not st or st.type=="reg","Only regular application files can be replaced")
 return root.."/"..p,st
end
function identity()
 if root=="" then assert((read("/etc/hg633/storage-release") or ""):match("HG633_UBI_ROOT_V1"),"Persistent HG633 root required");assert((read("/proc/mounts") or ""):find("/dev/mtdblock1 / jffs2 rw",1,true),"Writable persistent root required") end
 return {board="HG633-UBI-ROOT-V1",kernel=(read("/proc/version") or ""):gsub("%s+$","")}
end
local function exactkeys(t,keys)
 assert(type(t)=="table","Invalid manifest object");for k in pairs(t) do assert(keys[k],"Unexpected manifest field") end
end
function manifestcheck(m)
 exactkeys(m,{format=true,board=true,kernel=true,release=true,files=true})
 local ident=identity()
 assert(m.format==1 and m.board==ident.board and m.kernel==ident.kernel,"Package does not match this device/kernel")
 assert(type(m.release)=="string" and #m.release>0 and #m.release<=64 and m.release:match("^[%w_.%-]+$"),"Invalid release label")
 assert(type(m.files)=="table" and #m.files>0 and #m.files<=256,"Package must contain 1 to 256 files")
 local seen,total={},0
 for i,f in ipairs(m.files) do
  exactkeys(f,{path=true,size=true,sha256=true,mode=true})
  assert(allowed(f.path) and not seen[f.path],"Protected, duplicate or invalid application path")
  assert(type(f.size)=="number" and f.size==math.floor(f.size) and f.size>=0 and f.size<=((f.path=="usr/libexec/hg633-doh-engine" or f.path=="usr/sbin/hg633-software-fetch") and 2097152 or 1048576),"Invalid file size")
  assert(type(f.sha256)=="string" and #f.sha256==64 and f.sha256:match("^[0-9a-f]+$"),"Invalid file hash")
  assert(f.mode==420 or f.mode==493,"Invalid file permissions")
  local expected=f.path:match("^usr/libexec/hg633%-") or f.path:match("^usr/sbin/") or f.path:match("%.sh$")
  assert(f.mode==(expected and 493 or 420),"Wrong application file permissions")
  seen[f.path]=true;total=total+f.size
 end
 local count=0;for k in pairs(m.files) do assert(type(k)=="number" and k==math.floor(k) and k>=1 and k<=#m.files,"Invalid file list");count=count+1 end
 assert(count==#m.files and total<=8388608,"Oversize package");return total
end
function validate(package,expected)
 assert(type(expected)=="string" and #expected==64 and expected:match("^[0-9a-fA-F]+$"),"Paste the release SHA256 from the build report")
 local st=assert(fs.lstat(package),"Upload missing");assert(st.type=="reg" and st.size>=12 and st.size<=8650764,"Package size/type invalid")
 assert(sha(package)==expected:lower(),"Package SHA256 does not match")
 local f=assert(io.open(package,"rb"));assert(f:read(8)=="HG633AP1","Use an HG633 application update package; kernel/raw firmware is not accepted")
 local b=assert(f:read(4));assert(#b==4);local a,c,d,e=b:byte(1,4);local len=((a*256+c)*256+d)*256+e
 assert(len>0 and len<=262144,"Invalid manifest length")
 local raw=assert(f:read(len));assert(#raw==len,"Truncated manifest");local m=assert(json.decode(raw),"Invalid package manifest")
 local total=manifestcheck(m);assert(st.size==12+len+total,"Truncated or trailing package data")
 f:close();return m,12+len,expected:lower()
end
local function copy(src,dst,mode)
 local input=assert(io.open(src,"rb"));local out=assert(n.open(dst..".new","w",permissions(mode)));while true do local chunk=input:read(32768);if not chunk then break end;assert(out:writeall(chunk)) end
 input:close();assert(out:sync());out:close();assert(fs.chmod(dst..".new",permissions(mode)));assert(fs.rename(dst..".new",dst))
end
function state(dir,s) dir=dir or pending();if s then atomic(dir.."/state",s);sync() end;return read(dir.."/state") or "IDLE" end
function clearrolled() if state()=="ROLLED_BACK" then wipe(pending()) end end
function prepare(package,hash)
 clearrolled()
 assert(not fs.access(pending()),"An update is already pending")
 local m,offset,digest=validate(package,hash)
 local required=2097152
 for _,f in ipairs(m.files) do local _,st=target(f.path);required=required+f.size+(st and st.size or 0) end
 local v=assert(fs.statvfs(root=="" and "/" or root));assert(v.bavail*v.frsize>required,"Insufficient persistent storage for update and rollback")
 mkdir(base());wipe(base().."/staging");mkdir(base().."/staging")
 local dir=base().."/staging";mkdir(dir.."/new");mkdir(dir.."/old")
 local input=assert(io.open(package,"rb"));assert(input:seek("set",offset))
 local prevok,prev=pcall(journal,base().."/previous")
 local journal={before_release=read(base().."/installed-release") or (prevok and prev.release or "Initial installation"),release=m.release,id=sys.uniqueid(16),files={},sha256=digest}
 local ok,err=pcall(function()
  for i,f in ipairs(m.files) do
   local dst=dir.."/new/"..i;local out=assert(n.open(dst,"w",permissions(f.mode)));local left=f.size
   while left>0 do local chunk=assert(input:read(math.min(left,32768)));assert(#chunk>0);assert(out:writeall(chunk));left=left-#chunk end
   assert(out:sync());out:close();assert(sha(dst)==f.sha256,"Payload hash mismatch")
   if f.path:match("%.lua$") or f.path:match("^usr/sbin/") and read(dst):sub(1,15):find("lua",1,true) then assert(loadfile(dst),"Invalid Lua syntax") end
   if f.path:match("%.sh$") or read(dst):sub(1,12):find("/bin/sh",1,true) then assert(sys.call("/bin/sh -n "..q(dst))==0,"Invalid shell syntax") end
   local path,st=target(f.path)
   local j={path=f.path,mode=f.mode,sha256=f.sha256,existed=st~=nil}
   if st then j.oldmode=assert(tonumber(tostring(st.modedec),8));copy(path,dir.."/old/"..i,j.oldmode);j.oldhash=sha(dir.."/old/"..i) end
   journal.files[i]=j
  end
  atomic(dir.."/journal",require("luci.model.hg633upgradejson").encode(journal));state(dir,"PREPARED")
 end)
 input:close();if not ok then wipe(dir);error(err) end
 assert(fs.rename(dir,pending()));fs.unlink(base().."/last-error");sync();return journal
end
function journal(dir) return assert(json.decode(assert(read((dir or pending()).."/journal"))),"Missing update journal") end
function install(dir)
 if root=='' then require('luci.model.hg633offload').before_change('Managed settings or firmware installation') end
 dir=dir or pending();local j=journal(dir);state(dir,"APPLYING")
 for i,f in ipairs(j.files) do
  local p=target(f.path);assert(sha(dir.."/new/"..i)==f.sha256,"Staged file changed")
  local parent=p:match("^(.*)/[^/]+$");assert(sys.call("mkdir -p "..q(parent))==0)
  copy(dir.."/new/"..i,p,f.mode);assert(sha(p)==f.sha256,"Installed file mismatch")
 end
 state(dir,"AWAITING_BOOT");return j
end
function restore(dir)
 dir=dir or pending();local j=journal(dir);state(dir,"RESTORING")
 for i,f in ipairs(j.files) do
  local p=target(f.path)
  if f.existed then assert(sha(dir.."/old/"..i)==f.oldhash,"Rollback copy changed");copy(dir.."/old/"..i,p,f.oldmode);assert(sha(p)==f.oldhash,"Rollback readback mismatch")
  else assert(not fs.access(p) or fs.unlink(p),"Rollback removal failed") end
  fs.unlink(p..".new")
 end
 atomic(base().."/installed-release",j.before_release or "Initial installation");state(dir,"ROLLED_BACK");return j
end
function commit(id)
 assert(state()=="AWAITING_CONFIRMATION" and journal().id==id,"No matching update to confirm")
 assert(now()<tonumber(assert(read(pending().."/deadline"))),"Confirmation deadline expired")
 atomic(pending().."/confirm",id)
end
function finishcommit()
 local j=journal();assert(read(pending().."/confirm")==j.id)
 state(nil,"COMMITTED");atomic(base().."/installed-release",j.release);wipe(base().."/previous");assert(fs.rename(pending(),base().."/previous"));sync()
end
function release_lock() fs.rmdir("/tmp/hg633-network-change.lock") end
function status()
 local dir=fs.access(pending()) and pending() or base().."/previous"
 local s=state(dir);local ok,j=pcall(journal,dir)
 local previous_ok,previous=pcall(journal,base().."/previous")
 return {state=s,id=ok and j.id or nil,release=ok and j.release or nil,files=ok and #j.files or 0,
  remaining=s=="AWAITING_CONFIRMATION" and math.max(0,(tonumber((read(dir.."/deadline"))) or 0)-now()) or 0,
  installed_release=read(base().."/installed-release") or (previous_ok and previous.release or "Initial installation"),
  has_previous=state(base().."/previous")=="COMMITTED",error=read(base().."/last-error"),
  scope="Applications only; settings, credentials, kernel and boot metadata are preserved."}
end
function bootrecover()
 if not fs.access(pending()) then return end
 local s=state()
 if s=="COMMITTED" then finishcommit();return end
 if s=="PREPARED" then wipe(pending());return end
 if s=="ROLLED_BACK" then return end
 if s~="AWAITING_BOOT" then restore();return end
 assert(fs.mkdir("/tmp/hg633-network-change.lock",700),"Network operation already running")
 state(nil,"AWAITING_CONFIRMATION");atomic(pending().."/deadline",tostring(math.floor(now())+180));sync()
 assert(sys.call("lua /usr/sbin/hg633-upgrade --watch >/tmp/hg633-upgrade-watch.log 2>&1 </dev/null &")==0)
end
