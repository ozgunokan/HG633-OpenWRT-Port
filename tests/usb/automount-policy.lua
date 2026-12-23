local p=assert(loadfile(arg[1]))();local n=0
local function check(v,msg)assert(v,msg);n=n+1 end
local function fixture()
 local c={volumes={},mounted={},clock=0,calls={},allow=true,clean=true,can_unmount=true};local s={}
 c.now=function()return c.clock end;c.devices=function()return c.volumes end;c.mounts=function()return c.mounted end
 c.point=function(path)c.calls[#c.calls+1]='point '..path;return c.clean end
 c.block=function(name)return c.allow end;c.types=function()return {'vfat','ext3','ext2'}end
 c.mount=function(name,path,t)c.calls[#c.calls+1]='mount '..name..' '..path..' '..t;if c.fail_mount then return false end;c.mounted[#c.mounted+1]={device='/dev/'..name,path=path};return true end
 c.unmount=function(path)c.calls[#c.calls+1]='umount '..path;if not c.can_unmount then return false end;for i,r in ipairs(c.mounted)do if r.path==path then table.remove(c.mounted,i);break end end;return true end
 return c,s
end
local function dev(name,id)return {name=name or'sda1',id=id or'A',physical='/sys/devices/platform/usb1/1-1/host0'}end
check(p.name('sda1') and p.name('sdaa12') and not p.name('mtdblock1') and not p.name('../sda1'),'only validated USB block names')
check(p.usb('/sys/devices/usb1/1-1/') and not p.usb('/sys/devices/ata1/'),'physical USB ancestry required')
local m=p.mounts('/dev/sda1 /mnt/a\\040b vfat rw 0 0\n');check(m[1].path=='/mnt/a b','mount escaping')
local c,s=fixture();check(p.scan(c,s):find('NO_USB_STORAGE',1,true),'no medium')
c.volumes={dev()};local out=p.scan(c,s);check(out:find('/mnt/hg633-usb',1,true) and #c.mounted==1,'boot-inserted USB mounts at fixed path')
local before=#c.calls;p.scan(c,s);check(#c.calls==before,'idempotent repeat')
c.mounted={};out=p.scan(c,s);check(out:find('EJECTED_UNTIL_REINSERT',1,true) and #c.mounted==0,'manual unmount respected')
c.volumes={};p.scan(c,s);c.volumes={dev()};p.scan(c,s);check(#c.mounted==1,'physical reinsert permits remount')
c.volumes={};p.scan(c,s);check(#c.mounted==0,'removed owned mount detached normally')
c.volumes={dev()};p.scan(c,s);c.can_unmount=false;c.volumes={};out=p.scan(c,s);check(out:find('REMOVED_BUT_BUSY',1,true) and #c.mounted==1,'busy mount never force-unmounted')
local c,s=fixture();c.volumes={dev()};p.scan(c,s);c.can_unmount=false;c.detach=function(path)c.calls[#c.calls+1]='detach '..path;c.mounted={};return true end
c.volumes={dev('sdb1','B')};out=p.scan(c,s);check(c.calls[#c.calls-2]=='detach /mnt/hg633-usb' and out=='sdb1 MOUNTED /mnt/hg633-usb\n','vanished busy disk detached, reinserted disk gets the main path')
local c,s=fixture();c.volumes={dev()};c.mounted={{device='/dev/sda1',path='/mnt/manual'}};p.scan(c,s);check(#c.calls==0 and not s.owned.sda1,'existing manual mount preserved without ownership claim')
c.mounted={};p.scan(c,s);check(#c.mounted==0,'manual mount eject not undone')
local c,s=fixture();c.volumes={dev(),dev('sdb1','B')};p.scan(c,s);check(#c.mounted==2 and c.mounted[2].path=='/mnt/usb/sdb1','second device uses distinct mount path')
local c,s=fixture();c.volumes={{name='mtdblock1',id='A',physical='/sys/usb1/x'},{name='sda1',id='B',physical='/sys/ata1/x'}};p.scan(c,s);check(#c.calls==0,'NAND and internal SCSI excluded')
local c,s=fixture();c.volumes={dev()};c.allow=false;p.scan(c,s);check(#c.mounted==0,'non-block node refused')
local c,s=fixture();c.volumes={dev()};c.clean=false;p.scan(c,s);check(#c.mounted==0,'nonempty or unsafe target refused')
local c,s=fixture();c.volumes={dev()};c.fail_mount=true;p.scan(c,s);local before=#c.calls;p.scan(c,s);check(#c.calls==before,'failed filesystem retries throttled')
c.clock=31;p.scan(c,s);check(#c.calls>before,'retry after delay')
local c,s=fixture();c.volumes={dev()};c.types=function()return {'jffs2','ubifs','exfat','ntfs'}end;p.scan(c,s);check(#c.mounted==0,'unsupported filesystem never guessed/formatted')
local c,s=fixture();c.volumes={dev()};p.scan(c,s);c.volumes={dev('sda1','replacement')};p.scan(c,s);check(#c.mounted==1 and s.owned.sda1.id=='replacement','replacement identity causes old detach and new mount')
print('USB_AUTOMOUNT_POLICY_OK '..n..' checks; no real mount or device operations')
