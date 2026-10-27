-- Desktop lab only: runs the real probes.lua with the real exec.sh, route,
-- ifconfig (busybox-format wrapper), ping and dsl-netprobe (via qemu-arm).
local base,out=arg[1],arg[2]
package.path=base..'/?.lua;'..package.path
local fs=require 'nixio.fs';local sys=require 'luci.sys';local encode=require('luci.hg633json').encode
local root='/tmp/hg633-dsl-field'
local function read(p) return fs.readfile(p) or '' end
local function quote(s) return "'"..tostring(s):gsub("'","'\\''").."'" end
local function run(command,seconds) return sys.exec('sh '..quote(base..'/exec.sh')..' '..tostring(seconds or 5)..' /bin/sh -c '..quote(command)..' 2>&1') end
local function stop_pid(path,needle)
 local pid=read(path):match('^%s*(%d+)%s*$')
 if pid and read('/proc/'..pid..'/cmdline'):find(needle,1,true) then os.execute('kill '..pid..'; sleep 1') end
 os.remove(path)
end
local c={root=root,out=out,state={device=arg[3] or 'ppp-dsltest'},read=read,run=run,event=function() end,
 put=function(p,s) local f=assert(io.open(p,'w'));f:write(s);f:close() end,save=function() end,encode=encode,stop_pid=stop_pid,say=print,
 launch=function(command) assert(os.execute(command)==0) end,sleep=function() os.execute('sleep 0.2') end}
local r=require('probes').run(c)
print('LAB_RESULT result='..r.result..' capture_complete='..tostring(r.capture.complete)..' ppp='..r.capture.ppp.status..' lower='..r.capture.lower.status..' routes_removed='..tostring(r.host_routes_removed)
 ..(r.https_failure and (' verify_flags='..tostring(r.https_failure.verify_flags)..' clock_suspected='..tostring(r.https_failure.router_clock_suspected)) or ''))
