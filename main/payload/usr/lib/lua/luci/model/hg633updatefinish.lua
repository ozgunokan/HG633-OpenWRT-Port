-- Finish a successfully booted update through the existing journal API.
local fs=require'nixio.fs'
local app=require'luci.model.hg633upgrade'
local firmware=require'luci.model.hg633firmware'
local M={}

function M.request()
 if firmware.state()~='AWAITING_CONFIRMATION'then return false end
 local journal=firmware.journal()
 local root=firmware.root or ''
 assert(root==''or root:match('^/tmp/hg633%-finish%-test[.%-][%w_.%-]+$'),'Invalid update test root')
 local startup=fs.readfile(root..'/tmp/hg633-routing/start.state')or''
 local pid=(fs.readfile(root..'/tmp/hg633-web/server.pid')or''):match('^%s*([1-9]%d*)%s*$')
 local command=pid and(fs.readfile(root..'/proc/'..pid..'/cmdline')or'')or''
 if startup:gsub('%s+$','')~='SERVICES_STARTED'or command:sub(1,17)~='/usr/sbin/uhttpd\0' then return 'WAIT' end
 local kernel=(fs.readfile(root..'/proc/version')or''):gsub('%s+$','')
 assert(kernel==journal.target_kernel,'The expected updated kernel is not running')
 assert(type(journal.files)=='table'and #journal.files>0 and #journal.files<=256,'Invalid update file inventory')
 for _,file in ipairs(journal.files)do
  assert(firmware.allowed(file.path),'Invalid update file path')
  local path=root..'/'..file.path
  local stat=assert(fs.lstat(path),'Updated file missing')
  assert(not fs.readlink(path)and stat.type=='reg'and stat.size==file.size,'Updated file type/size changed')
  assert(app.sha(path)==file.sha256,'Updated file checksum changed')
 end
 assert(firmware.journal().id==journal.id,'Update transaction changed')
 firmware.commit(journal.id)
 return true
end
-- After an automatically completed update, run a factory reset that was
-- requested for exactly this update journal (Firmware updates page option).
function M.reset_after(id)
 local flag='/etc/hg633/reset-after-update'
 local want=(fs.readfile(flag)or''):match('^(%x+)%s*$')
 if not id or not want or want~=id then return false end
 -- previous/ still holds the last committed journal until the watcher
 -- renames this one into place: wait for this journal id, not just the state.
 local base=firmware.base()..'/previous'
 local function done()
  local ok,j=pcall(firmware.journal,base)
  return ok and j.id==id and firmware.state(nil,base)=='COMMITTED'
 end
 for i=1,120 do
  if done() then break end
  require'nixio'.nanosleep(1,0)
 end
 assert(done(),'Update did not finish; factory reset not started')
 fs.unlink(flag)
 local reset=require'luci.model.hg633reset';local owner='update-'..id
 local s=reset.prepare('web',owner);reset.arm(s.id,owner);reset.queue()
 return true
end
-- Reset-after-update in one start: during the first start of the updated
-- software (before networking, from hg633-settings --boot-recover) the
-- settings are reset in place. The update journal stays, and the settings
-- from before are kept in it; network-start.sh puts them back if this update
-- does not finish (rollback, power loss), and they are dropped once it has.
local GUARD_BEGIN='# hg633-update-reset-guard begin'
local GUARD_END='# hg633-update-reset-guard end'
local GUARD=GUARD_BEGIN..[[

P=/etc/hg633/firmware-update/pending
if [ -f $P/settings-before-reset.tar ]; then
 case "$(cat $P/state 2>/dev/null)" in
 AWAITING_CONFIRMATION|ROLLED_BACK|RESTORING*|RECOVERY_FAILED)
  for f in /etc/* /etc/.[!.]*; do { [ -e "$f" ] || [ -L "$f" ]; } || continue; [ "$f" = /etc/hg633 ] || rm -rf "$f"; done
  for f in /etc/hg633/* /etc/hg633/.[!.]*; do { [ -e "$f" ] || [ -L "$f" ]; } || continue; [ "$f" = /etc/hg633/firmware-update ] || rm -rf "$f"; done
  rm -rf /root /home /srv /data /logs /backup /backups /usr/local /var /opt/zapret/config /opt/zapret/config.bak /opt/zapret/config.old /opt/zapret/hg633-strategy.txt /usr/share/hg633-routing/wifi-rf.json
  rm -f /opt/zapret/ipset/*.txt /opt/zapret/ipset/*.list /opt/zapret/ipset/*.log /opt/zapret/ipset/*.bak
  if tar -xf $P/settings-before-reset.tar -C /; then
   rm -f $P/settings-before-reset.tar; sync; echo HG633_SETTINGS_BEFORE_UPDATE_RESTORED
   rmdir /tmp/hg633-network.lock; exec /bin/sh /etc/hg633/network-start.sh
  fi
 ;;
 esac
fi
]]..GUARD_END..'\n'
local function q(v)return app.q(v)end
local function settings_paths()
 local out={'etc'}
 for _,p in ipairs({'root','home','srv','data','logs','backup','backups','usr/local','var','opt/zapret/config','opt/zapret/config.bak','opt/zapret/config.old','opt/zapret/hg633-strategy.txt','usr/share/hg633-routing/wifi-rf.json'})do
  if fs.lstat('/'..p)then out[#out+1]=p end
 end
 for name in fs.dir('/opt/zapret/ipset')or function()end do
  if name:match('%.txt$')or name:match('%.list$')or name:match('%.log$')or name:match('%.bak$')then out[#out+1]='opt/zapret/ipset/'..name end
 end
 return out
end
function M.early_reset()
 local want=(fs.readfile('/etc/hg633/reset-after-update')or''):match('^(%x+)%s*$')
 if not want or firmware.state()~='AWAITING_CONFIRMATION' then return false end
 local j=firmware.journal();if j.id~=want then return false end
 if (fs.readfile('/proc/version')or''):gsub('%s+$','')~=j.target_kernel then return false end
 local reset=require'luci.model.hg633reset';if reset.pending()then return false end
 local dir=firmware.pending();local tar=dir..'/settings-before-reset.tar'
 local ex='/tmp/hg633-reset-exclude';app.atomic(ex,'etc/hg633/firmware-update\netc/hg633/reset-after-update\n',420)
 local args={};for _,p in ipairs(settings_paths())do args[#args+1]=q(p)end
 fs.unlink(tar..'.new')
 assert(require'luci.sys'.call('tar -cf '..q(tar..'.new')..' -X '..q(ex)..' -C / '..table.concat(args,' '))==0,'Could not keep the current settings')
 assert(fs.rename(tar..'.new',tar));app.atomic(dir..'/reset-during-update',want,420);assert(require'luci.sys'.call('sync')==0)
 local owner='update-'..want;reset.prepare('web',owner,want);reset.apply()
 local script='/etc/hg633/network-start.sh';local s=assert(fs.readfile(script))
 local at=s:find('exec > /tmp/hg633-network.log 2>&1\n',1,true)
 if at then local e=at+#'exec > /tmp/hg633-network.log 2>&1\n';app.atomic(script,s:sub(1,e-1)..GUARD..s:sub(e),493)end
 assert(require'luci.sys'.call('sync')==0)
 return true
end
local function committed(id)
 local base=firmware.base()..'/previous'
 local ok,j=pcall(firmware.journal,base)
 return ok and j.id==id and firmware.state(nil,base)=='COMMITTED'
end
-- After the update finished: drop the kept settings and the guard, then put
-- programs back to the firmware (add-ons removed). No restart.
function M.after_update(id)
 if not id then return false end
 local prev=firmware.base()..'/previous'
 local marker=(fs.readfile(firmware.pending()..'/reset-during-update')or fs.readfile(prev..'/reset-during-update')or''):match('^(%x+)')
 if marker~=id then return M.reset_after(id)end
 for i=1,120 do if committed(id)then break end;require'nixio'.nanosleep(1,0)end
 assert(committed(id),'Update did not finish')
 fs.unlink(prev..'/settings-before-reset.tar')
 -- The request is still there: the reset did not run at start; do it now.
 if fs.access('/etc/hg633/reset-after-update')then fs.unlink(prev..'/reset-during-update');return M.reset_after(id)end
 local script='/etc/hg633/network-start.sh';local s=fs.readfile(script)or''
 local a=s:find(GUARD_BEGIN,1,true);local b=s:find(GUARD_END..'\n',1,true)
 if a and b then app.atomic(script,s:sub(1,a-1)..s:sub(b+#GUARD_END+1),493)end
 local lock='/tmp/hg633-opkg/lock';app.mkdir('/tmp/hg633-opkg')
 for i=1,60 do if fs.mkdir(lock,700)then break end;require'nixio'.nanosleep(1,0);if i==60 then error('Package manager busy')end end
 local ok,why=pcall(require('luci.model.hg633pristine').restore)
 fs.rmdir(lock);fs.unlink(prev..'/reset-during-update');assert(require'luci.sys'.call('sync')==0)
 assert(ok,why);return 'RESET'
end
-- Flash space ----------------------------------------------------------------
-- Every firmware update needs room for two MAIN image sets (~13.3 MB). Before
-- an update the interrupted staging/ and the old recovery copy previous/ are
-- removed when needed, so they count as free for an update.
local MAIN=4325376
M.UPDATE_RESERVE=2*MAIN+4194304+1048576
local function dirsize(p)
 local st=fs.lstat(p);if not st then return 0 end
 if st.type~='dir' then return st.size or 0 end
 local total=0;for n in fs.dir(p) or function()end do if n~='.' and n~='..' then total=total+dirsize(p..'/'..n) end end
 return total
end
function M.free() local v=fs.statvfs('/');return v and v.bavail*v.frsize or 0 end
function M.update_free() local b=firmware.base();return M.free()+dirsize(b..'/staging')+dirsize(b..'/previous') end
-- At every start (before networking): an interrupted preparation leaves
-- staging/ behind (up to ~10 MB); remove it when no update is pending.
function M.boot_cleanup()
 local b=firmware.base()..'/staging'
 if fs.access(firmware.pending()) or not fs.access(b) then return false end
 assert(require'luci.sys'.call("rm -rf '"..b.."' && sync")==0,'Could not remove an interrupted update')
 return true
end
-- Online firmware updates ----------------------------------------------------
-- A small channel file in the HG633-Packages repository, signed with the
-- software feed key, names the newest release and one firmware package per
-- running kernel. The router checks it after the clock is set and then once a
-- day (hg633-time --watch) and shows a newer release on every page. Nothing is
-- downloaded until the administrator presses Install on the Firmware updates
-- page; the package then goes through the same preparation and installer as
-- an uploaded one and completes by itself after the restart.
M.CHECK='/tmp/hg633-fwcheck'
local function trim(s)return (s or ''):gsub('%s+$','')end
local function plain(s,max)return type(s)=='string' and #s>0 and #s<=max and s:match('^[%w_.%-]+$') and not s:match('^[.%-]') end
-- Release number rNN: tags end in -rNN, package names read clean-52-rNN-fromKK.
local function number(release)release=release or '';return tonumber(release:match('%-r(%d+)%-') or release:match('%-r(%d+)$'))end
function M.validate_channel(c)
 assert(type(c)=='table' and c.schema==1,'Invalid firmware channel')
 assert(plain(c.release,80) and plain(c.tag,80) and number(c.release),'Invalid release name')
 assert(type(c.notes)=='string' and #c.notes<=200 and c.notes:match('^https://github%.com/ozgunokan/HG633%-OpenWRT%-Port/[%w_.%-/]+$'),'Invalid release notes link')
 assert(c.summary==nil or (type(c.summary)=='string' and #c.summary<=600 and not c.summary:find('[%z\1-\31]')),'Invalid release summary')
 assert(type(c.packages)=='table' and #c.packages>=1 and #c.packages<=4,'Invalid firmware package list')
 for _,p in ipairs(c.packages)do
  assert(type(p)=='table' and type(p.kernel)=='string' and #p.kernel<=200 and plain(p.name,64) and p.name:match('%.bin$'),'Invalid firmware package')
  assert(type(p.bytes)=='number' and p.bytes==math.floor(p.bytes) and p.bytes>4325388 and p.bytes<=12845068,'Invalid firmware package size')
  assert(type(p.sha256)=='string' and #p.sha256==64 and p.sha256:match('^[0-9a-f]+$'),'Invalid firmware package checksum')
 end
 return c
end
function M.installed_release()
 local r=trim(fs.readfile(firmware.base()..'/installed-release'))
 if r~='' then return r end
 local ok,c=pcall(require,'luci.controller.hg633fwreset');return ok and c.RELEASE or ''
end
-- The package for the running kernel from a validated channel, or nil.
function M.channel_package(c)
 local kernel=trim(fs.readfile('/proc/version'))
 for _,p in ipairs(c.packages)do if p.kernel==kernel then return p end end
end
local function save(t)
 t.checked=os.time();app.mkdir(M.CHECK);app.atomic(M.CHECK..'/status.json',require('luci.model.hg633jsonlib').encode(t),420)
 app.atomic(M.CHECK..'/last-try',t.state=='ERROR' and 'fail' or 'ok',420)
 return t
end
-- Fetch and verify the channel; returns the saved status.
function M.channel_check()
 app.mkdir(M.CHECK)
 if not fs.mkdir(M.CHECK..'/lock',700)then return M.channel_status()end
 local ok,r=pcall(function()
  pcall(function()require('luci.model.hg633doh').tls_entropy()end)
  local tmp=M.CHECK..'/channel.new';fs.unlink(tmp)
  if require'luci.sys'.call('/usr/sbin/hg633-software-fetch firmware-channel '..q(tmp)..' >'..q(M.CHECK..'/fetch.log')..' 2>&1')~=0 then
   fs.unlink(tmp);error('Could not reach the update server. Check the internet connection.')
  end
  local c=M.validate_channel(require('luci.model.hg633jsonlib').decode(fs.readfile(tmp)or''))
  assert(fs.rename(tmp,M.CHECK..'/channel.json'))
  local installed=M.installed_release();local p=M.channel_package(c)
  local t={release=c.release,notes=c.notes,summary=c.summary,installed=installed}
  if (number(c.release) or 0)<=(number(installed) or 0) then t.state='CURRENT'
  elseif not p then t.state='NO_PACKAGE'
  else t.state='AVAILABLE';t.bytes=p.bytes end
  return t
 end)
 fs.rmdir(M.CHECK..'/lock')
 if not ok then return save({state='ERROR',error=(tostring(r):gsub('^[^:]*%.lua:%d+: ','')),installed=M.installed_release()})end
 return save(r)
end
function M.channel_status()
 local ok,t=pcall(function()return require('luci.model.hg633jsonlib').decode(fs.readfile(M.CHECK..'/status.json')or'')end)
 t=(ok and type(t)=='table') and t or {state='UNKNOWN'}
 t.checking=fs.access(M.CHECK..'/lock')~=nil
 -- An update installed since the check is no longer offered.
 if t.state=='AVAILABLE' and (number(t.release) or 0)<=(number(M.installed_release()) or 0) then t.state='CURRENT' end
 return t
end
-- Download the package named by a freshly verified channel to path; returns
-- its SHA256 and size for the updater.
function M.channel_download(path)
 local t=M.channel_check();assert(t.state=='AVAILABLE',t.error or 'No newer firmware is available for this router.')
 local c=M.validate_channel(require('luci.model.hg633jsonlib').decode(fs.readfile(M.CHECK..'/channel.json')or''))
 local p=assert(M.channel_package(c),'No firmware package for the running kernel')
 fs.unlink(path)
 if require'luci.sys'.call('/usr/sbin/hg633-software-fetch firmware '..q(c.tag)..' '..q(p.name)..' '..q(p.sha256)..' '..q(tostring(p.bytes))..' '..q(path)..' >'..q(M.CHECK..'/download.log')..' 2>&1')~=0 then
  fs.unlink(path);error('Download failed. Check the internet connection and try again.')
 end
 return p.sha256,p.bytes,c.release
end
return M
