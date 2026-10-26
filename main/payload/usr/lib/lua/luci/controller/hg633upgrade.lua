module("luci.controller.hg633upgrade",package.seeall)
local fs=require "nixio.fs"
local http=require "luci.http"
local sys=require "luci.sys"
local m=require "luci.model.hg633upgrade"
local function ctx() return require("luci.dispatcher").context end
local function json(d,code) if code then http.status(code) end;http.header("Cache-Control","no-store");http.prepare_content("application/json");http.write(require("luci.model.hg633upgradejson").encode(d)) end
local function post(header)
 local supplied
 if header then supplied=http.formvalue("token",true) else supplied=http.formvalue("token") end
 return http.getenv("REQUEST_METHOD")=="POST" and ctx().authuser=="root" and ctx().urltoken.stok and supplied==ctx().urltoken.stok
end

function index()
 entry({"admin","hg633_upgrade_upload"},call("upload")).leaf=true
 entry({"admin","hg633_upgrade_status"},call("status")).leaf=true
 entry({"admin","hg633_upgrade_action"},call("action")).leaf=true
end
function page() http.header("Cache-Control","no-store");require("luci.template").render("hg633/upgrade") end
function status() json(m.status()) end
function upload()
 if not post(true) then json({error="Authenticated POST required."},403);return end
 local length=tonumber(http.getenv("CONTENT_LENGTH"));if not length or length<1 or length>8655000 then json({error="Upload must be under 8.25 MiB."},413);return end
 if fs.access(m.pending()) and m.state()~="ROLLED_BACK" then json({error="Finish or cancel the pending update first."},409);return end
 if not fs.mkdir("/tmp/hg633-network-change.lock",700) then json({error="Another network/update operation is in progress."},409);return end
 local tmp="/tmp/hg633-upload-"..sys.uniqueid(16);local output,count,received=nil,0,0
 local ok,result=pcall(function()
  http.setfilehandler(function(meta,chunk,eof)
   assert(meta.name=="package","Only one update package is accepted")
   if not output then count=count+1;assert(count==1,"Multiple uploads rejected");output=assert(require("nixio").open(tmp,"w",600)) end
   if chunk then received=received+#chunk;assert(received<=8650764,"Upload too large");assert(output:writeall(chunk)) end
   if eof then output:close();output=nil end
  end)
  http.formvalue("unused")
  assert(count==1 and not output,"Missing or incomplete package")
  local j=m.prepare(tmp,http.formvalue("sha256",true))
  m.atomic(m.pending().."/owner",ctx().authsession)
  return {id=j.id,release=j.release,files=#j.files,state="PREPARED"}
 end)
 if output then output:close() end;fs.unlink(tmp)
 if not ok then m.release_lock();json({error=tostring(result)},400);return end
 json(result)
end
function action()
 if not post(false) then json({error="Authenticated POST required."},403);return end
 local op=http.formvalue("action");local s=m.state();local id=http.formvalue("id")
 local ok,err=pcall(function()
  assert(fs.access(m.pending()) and m.journal().id==id,"Update identity does not match")
  if op=="apply" or op=="cancel" then
   assert(s=="PREPARED","No verified package is ready")
   if op=="cancel" then
    assert(sys.call("rm -rf "..m.q(m.pending()))==0);m.release_lock()
   else
    -- Reserve the prepared state before launching a single detached worker.
    m.state(nil,"QUEUED")
    assert(sys.call("lua /usr/sbin/hg633-upgrade --apply-staged >/tmp/hg633-upgrade.log 2>&1 </dev/null &")==0)
   end
  elseif op=="confirm" then m.commit(id)
  elseif op=="revert" then assert(s=="AWAITING_CONFIRMATION");m.atomic(m.pending().."/revert",id)
  else error("Unsupported action") end
 end)
 if not ok then json({error=tostring(err)},409);return end
 json({accepted=true})
end
