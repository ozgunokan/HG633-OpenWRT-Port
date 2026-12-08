module('luci.controller.hg633logs',package.seeall)
local http=require 'luci.http'
local fs=require 'nixio.fs'
local sys=require 'luci.sys'
local function allowed() return require('luci.dispatcher').context.authuser=='root' end
local function source()
 local v=http.formvalue('source') or 'system'
 if v~='system' and v~='kernel' then return nil end
 return v
end
local function capture(kind)
 -- Fixed commands and bounded results; no browser input reaches a shell command.
 -- klogd copies every kernel message into syslog with a time stamp, and the
 -- kernel ring buffer has neither time stamps nor much history. Kernel Log
 -- shows the kernel lines from syslog; System Log shows everything else.
 local syslog=sys.call('/bin/busybox pidof syslogd >/dev/null 2>&1')==0
 local command
 if kind=='kernel' then command=syslog and "/bin/busybox logread | /bin/busybox grep ' kernel: '" or '/bin/busybox dmesg'
 else command="/bin/busybox logread | /bin/busybox grep -v ' kernel: '" end
 local text=sys.exec(command..' 2>&1 | /bin/busybox tail -n 1500'):gsub('\r','')
 -- Vendor drivers put CR in their lines, which syslogd writes as a literal ^M.
 text=('\n'..text..'\n'):gsub('%^M',''):gsub('\n[^\n]* kernel: *%f[\n]',''):gsub('^\n',''):gsub('\n\n$','\n')
 if #text>196608 then text=text:sub(-196608);text=text:gsub('^[^\n]*\n','',1) end
 -- WAN/DSL changes kept on flash by hg633-leds; the RAM log is lost on reboot.
 local events=kind=='system' and fs.readfile('/etc/hg633/wan-events/log') or ''
 if events~='' then text='=== WAN/DSL events (kept across reboots) ===\n'..events..'=== System log (current boot) ===\n'..text end
 return {source=kind,text=text,updated=os.date('!%Y-%m-%d %H:%M:%S UTC'),syslog_running=syslog}
end
function index()
 entry({'admin','hg633_log_data'},call('data')).leaf=true
 entry({'admin','hg633_log_download'},call('download')).leaf=true
end
function page(kind)
 if not allowed() then http.status(403);return end
 http.header('Cache-Control','no-store');require('luci.template').render('hg633/logs',{logsource=kind})
end
function data()
 if not allowed() then http.status(403);return end
 local kind=source();if not kind then http.status(400);return end
 http.header('Cache-Control','no-store');http.prepare_content('application/json');http.write(require('luci.hg633json').encode(capture(kind)))
end
function download()
 if not allowed() then http.status(403);return end
 local kind=source();if not kind then http.status(400);return end
 http.header('Cache-Control','no-store');http.header('Content-Disposition','attachment; filename="hg633-'..kind..'-log.txt"');http.prepare_content('text/plain; charset=UTF-8');http.write(capture(kind).text)
end
