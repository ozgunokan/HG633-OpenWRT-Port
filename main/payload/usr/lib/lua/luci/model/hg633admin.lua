module("luci.model.hg633admin",package.seeall)
local fs=require "nixio.fs"
local sys=require "luci.sys"
local nx=require "nixio"
local lan=require "luci.model.hg633lan"
configdir="/etc/hg633/admin-config"
workdir="/tmp/hg633-admin"
fields={"enabled","interface","port","password_auth","root_login","forwarding","keepalive","idle"}
local function mkdir(p) if not fs.access(p) then assert(fs.mkdir(p,700)) end end
function defaults() return {enabled="1",interface="management",port="22",password_auth="1",root_login="1",forwarding="0",keepalive="0",idle="0"} end
function read(dir)
 local c=defaults();local s=(require("luci.model.hg633lan").uci_all(dir or configdir,"ssh") or {}).main or {}
 for _,k in ipairs(fields) do if type(s[k])=="string" then c[k]=s[k] end end
 return c
end
function keytext() return fs.readfile("/etc/dropbear/authorized_keys") or "" end
function root_password_empty()
 local value=('\n'..(fs.readfile('/etc/passwd') or '')):match('\nroot:([^:]*):')
 if value=='x' then value=('\n'..(fs.readfile('/etc/shadow') or '')):match('\nroot:([^:]*):') end
 return value==''
end
function validatekeys(text)
 if type(text)~="string" or #text>32768 or text:find("%z") then return nil,"Invalid SSH public key list." end
 local count=0;local seen={}
 for line in text:gmatch("[^\r\n]+") do
  if line:match("%S") and not line:match("^%s*#") then
   local kind,b64,comment=line:match("^%s*(ssh%-[%w]+)%s+([%w+/=]+)%s*(.-)%s*$")
   -- Fields after the type name: RSA exponent and modulus, or the 32-byte Ed25519 key.
   local fields=({["ssh-rsa"]=2,["ssh-ed25519"]=1})[kind or ""]
   if not fields then return nil,"Unsupported key type. Paste an ssh-ed25519 or ssh-rsa public key." end
   local head="\0\0\0"..string.char(#kind)..kind
   local ok,data=pcall(nx.bin.b64decode,b64 or "")
   if not ok or not data or #data<32 or #data>8192 or data:sub(1,#head)~=head then return nil,"Invalid SSH public key encoding." end
   local pos=#head+1
   for i=1,fields do
    if pos+3>#data then return nil,"Truncated SSH public key." end
    local a,b,c,d=data:byte(pos,pos+3);local len=((a*256+b)*256+c)*256+d;pos=pos+4
    if len<1 or pos+len-1>#data or (kind=="ssh-ed25519" and len~=32) then return nil,"Invalid SSH public key length." end
    pos=pos+len
   end
   if pos~=#data+1 or seen[b64] or comment:find("[%z\1-\31\127]") then return nil,"Duplicate or malformed public key." end
   seen[b64]=true;count=count+1
  end
 end
 if count>32 then return nil,"Maximum 32 public keys." end
 return count
end
function validate(c)
 for _,k in ipairs(fields) do if type(c[k])~="string" then return nil,"Missing SSH setting: "..k end end
 for _,k in ipairs({"enabled","password_auth","root_login","forwarding"}) do if c[k]~="0" and c[k]~="1" then return nil,"Invalid SSH switch." end end
 if c.interface~="management" and c.interface~="lan" and c.interface~="both" then return nil,"Choose management, LAN or both." end
 for _,v in ipairs({{"port",1,65535},{"keepalive",0,3600},{"idle",0,86400}}) do
  local n=tonumber(c[v[1]]);if not n or n~=math.floor(n) or tostring(n)~=c[v[1]] or n<v[2] or n>v[3] then return nil,"Invalid SSH "..v[1].."." end
 end
 if c.port=="80" or c.port=="53" then return nil,"This port is reserved by another router service." end
 if c.enabled=="1" and c.root_login=="1" and c.password_auth=="0" then
  local n=validatekeys(keytext());if not n or n<1 then return nil,"Add a supported public key before disabling password authentication." end
 end
 return true
end
function write(path,c)
 local ok,why=validate(c);assert(ok,why);local out={"config ssh 'main'"}
 for _,k in ipairs(fields) do out[#out+1]="\toption "..k.." "..lan.quote(c[k]) end
 lan.atomic(path,table.concat(out,"\n").."\n")
end
function pid()
 local p=(fs.readfile("/tmp/hg633-ssh/server.pid") or ""):match("^%s*(%d+)%s*$")
 local cmd=p and (fs.readfile("/proc/"..p.."/cmdline") or ""):gsub("%z"," ") or ""
 if (cmd:find("/usr/sbin/dropbear ",1,true)==1 or cmd:find("/usr/sbin/hg633-dropbear ",1,true)==1) and cmd:find("-P /tmp/hg633-ssh/server.pid",1,true) then return tonumber(p) end
end
function addresses(c)
 local a={};if c.interface~="lan" then a[#a+1]="192.168.0.100" end
 if c.interface~="management" then a[#a+1]=lan.read().ip end
 return a
end
function program(c,restart)
 local ok,why=validate(c);assert(ok,why);mkdir(workdir);mkdir("/tmp/hg633-ssh")
 if c.enabled=="1" and c.interface~="management" then
  assert(sys.exec("ifconfig br-lan 2>/dev/null"):find("inet addr:"..lan.read().ip,1,true),"LAN is not ready for its SSH listener")
 end
 local parts={};for _,k in ipairs(fields) do parts[#parts+1]=c[k] end
 local binary=fs.access('/usr/sbin/hg633-dropbear') and '/usr/sbin/hg633-dropbear' or '/usr/sbin/dropbear'
 parts[#parts+1]=table.concat(addresses(c),",");parts[#parts+1]=binary;parts[#parts+1]=root_password_empty() and 'empty-root' or 'password-set';local signature=table.concat(parts,"\n")
 local p=pid()
 if p and not restart and c.enabled=="1" then
  local previous=fs.readfile("/tmp/hg633-ssh/signature")
  if previous==signature then return end
  local legacy=not previous and binary=='/usr/sbin/dropbear'
  for _,k in ipairs(fields) do if c[k]~=defaults()[k] then legacy=false end end
  if legacy then lan.atomic("/tmp/hg633-ssh/signature",signature);return end
 end
 if p then assert(nx.kill(p,15));nx.nanosleep(1,0) end
 if c.enabled=="0" then fs.unlink("/tmp/hg633-ssh/server.pid");return end
 assert(fs.access("/dev/ptmx"),"PTY device missing")
 assert((fs.readfile("/proc/mounts") or ""):find(" /dev/pts devpts ",1,true),"devpts not mounted")
 local key="/etc/hg633/host_rsa"
 if not fs.access(key) then
  key="/tmp/hg633-ssh/host_rsa"
  if not fs.access(key) then assert(sys.call("/usr/bin/dropbearkey -t rsa -s 2048 -f "..key.." >/tmp/hg633-ssh/key.log 2>&1")==0,"Host key generation failed") end
 end
 for _,name in ipairs({"dropbear_rsa_host_key","dropbear_dss_host_key"}) do
  local path="/etc/dropbear/"..name
  if fs.readfile(path)=="" then assert(fs.rename(path,"/tmp/hg633-ssh/"..name..".empty")) end
 end
 local args={binary.." -F -E -r "..key,"-P /tmp/hg633-ssh/server.pid","-K "..c.keepalive,"-I "..c.idle}
 -- savekeys() writes here; Dropbear itself would look in /root/.ssh.
 if binary=='/usr/sbin/hg633-dropbear' then args[#args+1]='-D /etc/dropbear' end
 if binary=='/usr/sbin/hg633-dropbear' and root_password_empty() and c.password_auth=='1' and c.root_login=='1' then args[#args+1]='-B' end
 if c.password_auth=="0" then args[#args+1]="-s" end
 if c.root_login=="0" then args[#args+1]="-w" end
 if c.forwarding=="0" then args[#args+1]="-j -k" end
 for _,a in ipairs(addresses(c)) do args[#args+1]="-p "..a..":"..c.port end
 assert(sys.call(table.concat(args," ").." >/tmp/hg633-ssh/server.log 2>&1 </dev/null &")==0)
 nx.nanosleep(1,0);assert(pid(),"SSH listener failed to start; previous settings will be restored")
 lan.atomic("/tmp/hg633-ssh/signature",signature)
end
function state(s) if s then mkdir(workdir);lan.atomic(workdir.."/state",s) end;return fs.readfile(workdir.."/state") or "IDLE" end
function uptime() return tonumber((fs.readfile("/proc/uptime") or "0"):match("^[%d%.]+")) or 0 end
function snapshot()
 local c=read();local s=state()
 return {settings=c,running=pid()~=nil,addresses=addresses(c),state=s,id=fs.readfile(workdir.."/id"),remaining=math.max(0,math.ceil((tonumber((fs.readfile(workdir.."/deadline") or "0")) or 0)-uptime())),keys=keytext(),companion=companion(),log=(fs.readfile("/tmp/hg633-ssh/server.log") or ""):sub(-4096)}
end
function savekeys(text)
 assert(not fs.access(workdir.."/lock"),"Finish the pending SSH change first")
 local n,why=validatekeys(text);assert(n,why)
 local c=read();assert(n>0 or c.password_auth=="1" or c.enabled=="0" or c.root_login=="0","Keep a public key while password authentication is disabled")
 mkdir("/etc/dropbear");assert(fs.chmod("/etc/dropbear",700));lan.atomic("/etc/dropbear/authorized_keys",text:gsub("\r",""):gsub("%s+$","").."\n")
 sys.call("sync")
end
function password(p1,p2)
 assert(type(p1)=="string" and type(p2)=="string" and p1==p2,"Password confirmation does not match")
 assert(#p1>=1 and #p1<=128 and not p1:find("[%z\1-\31\127]"),"Enter a password of 1 to 128 characters without control characters")
 -- Use a pipe: passwords are neither shell arguments nor temporary files.
 local rd,wr=assert(nx.pipe());local child=assert(nx.fork())
 if child==0 then
  wr:close();nx.dup(rd,nx.stdin);rd:close()
  local null=nx.open("/dev/null","w");nx.dup(null,nx.stdout);nx.dup(null,nx.stderr)
  nx.exec("/usr/bin/passwd","root");os.exit(127)
 end
 rd:close();assert(wr:writeall(p1.."\n"));nx.nanosleep(1,0);wr:writeall(p2.."\n");wr:close()
 local _,kind,code=nx.waitpid(child);assert(kind=="exited" and code==0,"Password was not changed")
 sys.call("sync")
end
-- OpenWrt companion (luci-app-hg633): a router behind this modem reads the
-- status and sets the clock with an access key. No key, no access.
companiondir="/etc/hg633/companion"
function companion()
 local t=(fs.readfile(companiondir.."/key") or ""):match("^(%x+)\n?$")
 return t and #t==32 and t or nil
end
function companion_set(op)
 if op=="disable" then fs.unlink(companiondir.."/key");return {enabled=false} end
 assert(op=="enable" or op=="rotate","Invalid companion action")
 if op=="enable" and companion() then return {enabled=true,key=companion()} end
 mkdir(companiondir)
 local t=sys.uniqueid(16);assert(t:match("^%x+$") and #t==32,"Cannot create an access key")
 lan.atomic(companiondir.."/key",t.."\n");return {enabled=true,key=t}
end
function companion_check(t)
 local k=companion();if not k or type(t)~="string" or #t~=#k then return false end
 local d=0;for i=1,#k do if k:byte(i)~=t:byte(i) then d=d+1 end end
 return d==0
end
