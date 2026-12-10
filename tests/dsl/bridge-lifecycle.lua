-- Isolated lifecycle/ownership fixtures: no networking, CFE, or hardware calls.
local source=assert(arg[1]);local json=require'luci.model.hg633upgradejson'
local files,dirs,commands,fids,nextindex,nextfid,fail,learning
local function reset()
 files={['/proc/sys/kernel/random/boot_id']='fixture-boot\n',['/sys/class/net/eth0.5/ifindex']='5\n',['/sys/class/net/br-lan/ifindex']='6\n',['/sys/class/net/dsl_wan.35/ifindex']='7\n',['/sys/class/net/eth0.5/address']='02:00:00:00:00:05\n'}
 dirs={['/sys/class/net/br-lan/brif/eth0.5']=true,['/sys/class/net/eth0.5/brport']=true};commands={};fids={};nextindex=20;nextfid=30;fail=nil;learning=false
end
local function create(d)files['/sys/class/net/'..d..'/ifindex']=tostring(nextindex)..'\n';nextindex=nextindex+1;dirs['/sys/class/net/'..d]=true end
local function remove(d)files['/sys/class/net/'..d..'/ifindex']=nil;dirs['/sys/class/net/'..d]=nil end
local fs={readfile=function(p)return files[p]end,access=function(p)return files[p]~=nil or dirs[p]or false end,mkdir=function(p)if dirs[p]then return false end;dirs[p]=true;return true end,chmod=function()return true end,unlink=function(p)assert(files[p]);files[p]=nil;return true end}
package.loaded['nixio']={nanosleep=function()end}
package.loaded['nixio.fs']=fs
package.loaded['luci.model.hg633lan']={atomic=function(p,s)files[p]=s end}
package.loaded['luci.sys']={call=function(c)
 commands[#commands+1]=c;if fail and c:find(fail,1,true)then return 1 end
 local d=c:match('^brctl addbr (%S+)');if d then create(d)end
 d=c:match('^brctl delbr (%S+)');if d then remove(d)end
 local b,p=c:match('^brctl addif (%S+) (%S+)');if b then dirs['/sys/class/net/'..b..'/brif/'..p]=true;dirs['/sys/class/net/'..p..'/brport']=true;files['/sys/class/net/'..p..'/brport/state']=learning and '2\n'or'3\n' end
 b,p=c:match('^brctl delif (%S+) (%S+)');if b then dirs['/sys/class/net/'..b..'/brif/'..p]=nil;dirs['/sys/class/net/'..p..'/brport']=nil;files['/sys/class/net/'..p..'/brport/state']=nil end
 return 0
end,exec=function(c)
 commands[#commands+1]=c
 if c:find('local_cpu_set',1,true)then local id=nextfid;nextfid=nextfid+1;fids[id]=true;return string.format('attribute alias(fid ) = %08x\n',id)end
 local id=c:match('local_cpu_delete %-v fid (%d+)');if id then assert(fids[tonumber(id)]);fids[tonumber(id)]=nil;return''end
 local d=c:match('api/intf/add %-v fatherifname eth0%.5 ifname (%S+)');if d then create(d);return''end
 d=c:match('api/intf/delete %-v ifname (%S+)');if d then remove(d);return''end
 error('Unexpected command '..c)
end}
local n=0;local function check(v)n=n+1;assert(v,'Bridge check '..n)end
local function cfg(tag,vid)return{uplink='dsl',dsl_mode='vdsl',protocol='bridge',bridge_port='lan4',bridge_tagged=tag or'0',bridge_vid=vid or''}end
reset();local m=assert(loadfile(source))()
for _,vid in ipairs({'1','35','100','4094'})do check(m.validate(cfg('1',vid)))end
for _,vid in ipairs({'','0','4095','01','-1','1;reboot','1.5'})do check(not m.validate(cfg('1',vid)))end
local c=cfg('0','35');check(m.validate(c));check(c.bridge_vid=='')
c=cfg();c.bridge_port='lan3';check(not m.validate(c));c=cfg();c.uplink='ethernet';check(not m.validate(c));c=cfg();c.dsl_mode='adsl';check(not m.validate(c))
reset();check(m.start(cfg(),'dsl_wan.35'));check(not dirs['/sys/class/net/br-lan/brif/eth0.5']);check(dirs['/sys/class/net/br-dsl/brif/eth0.5']and dirs['/sys/class/net/br-dsl/brif/dsl_wan.35']);local count=0;for _ in pairs(fids)do count=count+1 end;check(count==2);check(m.stop());check(dirs['/sys/class/net/br-lan/brif/eth0.5']and not files['/sys/class/net/br-dsl/ifindex']and not next(fids));check(m.stop())
reset();check(m.ensure_cli());local enc=files['/v/cli/hg633/local_cpu_delete'];local dec={};for i=1,#enc do local b,k,r,v=enc:byte(i),165,0,1;for _=1,8 do local x,y=b%2,k%2;if x~=y then r=r+v end;b=(b-x)/2;k=(k-y)/2;v=v*2 end;dec[i]=string.char(r)end;dec=table.concat(dec);check(dec:find('functionname=hi_kernel_sdk_iflow_deletecmd;\r\n',1,true)and dec:find('alias<fid>',1,true)and not dec:find('[^\r]\n'))
reset();check(m.start(cfg('1','100'),'dsl_wan.35'));check(dirs['/sys/class/net/br-dsl/brif/eth0.5.100']);check(m.stop());check(not files['/sys/class/net/eth0.5.100/ifindex']and dirs['/sys/class/net/br-lan/brif/eth0.5'])
reset();create('br-dsl');local before=#commands;check(not pcall(m.preflight,cfg()));check(#commands==before)
reset();create('eth0.5.35');check(not pcall(m.preflight,cfg('1','35')))
reset();m.start(cfg(),'dsl_wan.35');files['/proc/sys/kernel/random/boot_id']='another-boot';before=#commands;check(not pcall(m.stop));check(#commands==before)
reset();m.start(cfg(),'dsl_wan.35');files['/sys/class/net/eth0.5/ifindex']='foreign';before=#commands;check(not pcall(m.stop));check(#commands==before)
reset();fail='brctl addbr';check(not pcall(m.start,cfg(),'dsl_wan.35'));fail=nil;check(m.stop());check(dirs['/sys/class/net/br-lan/brif/eth0.5'])
reset();learning=true;check(not pcall(m.start,cfg(),'dsl_wan.35'));local saved=json.decode(files['/tmp/hg633-dsl-bridge/state.json']);check(not saved.ready);learning=false;check(m.stop());check(dirs['/sys/class/net/br-lan/brif/eth0.5']and not next(fids))
-- Tagged management VLAN on LAN4 (joins br-lan; untagged LAN4 stays bridged).
for _,v in ipairs({'2','4000','4094'})do local x=cfg();x.bridge_mgmt='1';x.bridge_mgmt_vid=v;check(m.validate(x))end
for _,v in ipairs({'','0','1','4095','04000','4000;reboot'})do local x=cfg();x.bridge_mgmt='1';x.bridge_mgmt_vid=v;check(not m.validate(x))end
c=cfg();c.bridge_mgmt='yes';check(not m.validate(c));c=cfg('1','100');c.bridge_mgmt='1';c.bridge_mgmt_vid='100';check(not m.validate(c))
c=cfg();check(m.validate(c));check(c.bridge_mgmt=='0'and c.bridge_mgmt_vid=='4000')
reset();c=cfg();c.bridge_mgmt='1';check(m.start(c,'dsl_wan.35'));check(dirs['/sys/class/net/br-lan/brif/eth0.5.4000']and dirs['/sys/class/net/br-dsl/brif/eth0.5']and not dirs['/sys/class/net/br-lan/brif/eth0.5'])
check(m.stop());check(not files['/sys/class/net/eth0.5.4000/ifindex']and not dirs['/sys/class/net/br-lan/brif/eth0.5.4000']and dirs['/sys/class/net/br-lan/brif/eth0.5']and not next(fids))
reset();create('eth0.5.4000');c=cfg();c.bridge_mgmt='1';before=#commands;check(not pcall(m.preflight,c));check(#commands==before)
reset();c=cfg('1','100');c.bridge_mgmt='1';check(m.start(c,'dsl_wan.35'));check(dirs['/sys/class/net/br-dsl/brif/eth0.5.100']and dirs['/sys/class/net/br-lan/brif/eth0.5.4000']);check(m.stop());check(not files['/sys/class/net/eth0.5.100/ifindex']and not files['/sys/class/net/eth0.5.4000/ifindex'])
reset();fail='brctl addif br-lan eth0.5.4000';c=cfg();c.bridge_mgmt='1';check(not pcall(m.start,c,'dsl_wan.35'));fail=nil;check(m.stop());check(not files['/sys/class/net/eth0.5.4000/ifindex']and dirs['/sys/class/net/br-lan/brif/eth0.5']and not next(fids))
print('BRIDGE_VALIDATION_OWNERSHIP_AND_LIFECYCLE_FIXTURES_PASSED='..n)
