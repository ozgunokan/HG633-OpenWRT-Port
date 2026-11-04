"""Inspect clean root defaults and validate its Wi-Fi UCI with real ARM Lua.
No device access, NAND operations, radio startup or configuration application.
"""
from pathlib import Path
import argparse,os,subprocess,tarfile

def test(archive,output):
    assert not output.exists();output.mkdir(parents=True)
    files={};links=[]
    with tarfile.open(archive)as t:
        for m in t:
            assert not m.name.startswith('/')and'..'not in Path(m.name).parts
            if m.isfile():
                data=t.extractfile(m).read();files[m.name]=data;p=output/m.name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data);p.chmod(m.mode)
            elif m.issym():links.append((m.name,m.linkname))
    for name,target in links:
        path=output/name;path.parent.mkdir(parents=True,exist_ok=True)
        if target.startswith('/'):target=os.path.relpath(output/target.lstrip('/'),path.parent)
        resolved=(path.parent/target).resolve();assert resolved.is_relative_to(output.resolve())
        if not path.exists():path.symlink_to(target)
    assert files['etc/hg633/wifi-config/wifi']==files['etc/hg633/wifi-config/wifi.factory-seed']
    assert files['etc/hg633/wifi-config/factory.request']==b'HG633_FACTORY_WIFI_V1\n'
    assert b"option password ''"in files['etc/hg633/wan-config/network']and b"option username ''"in files['etc/hg633/wan-config/network']and b"option vlan ''"in files['etc/hg633/wan-config/network']
    for name in ['wan','zapret','sqm','doh']:assert b"option enabled '0'"in files['etc/hg633/'+name+'-config/'+('network'if name=='wan'else name)]
    assert files['etc/hg633/dsl-snr/target']==b'0\n'
    assert files['etc/passwd'].splitlines()[0].startswith(b'root::')
    assert not any('authorized_keys'in n or 'host_rsa'in n or 'wifi-rf.json'in n or 'wifi-rf/'in n for n in files)
    (output/'etc/ld.so.cache').write_bytes(b'ld.so-1.7.0\0'+bytes(4))
    script=output/'validate-seed.lua';script.write_text("""local root=arg[1]
local u=require'luci.model.uci'.cursor(root..'/etc/hg633/wan-config');assert(u:get('network','wan','enabled')=='0','WAN enabled='..tostring(u:get('network','wan','enabled')));assert((u:get('network','wan','username')or'')=='');assert((u:get('network','wan','vlan')or'')=='')
local w=require'luci.model.hg633wifi';local cfg,err=w.read(root..'/etc/hg633/wifi-config');assert(cfg,err);assert(cfg.wl0.country=='PA'and cfg.wl1.country=='PA');assert(cfg.wl0.key=='UNPROVISIONED-FACTORY-READ-REQUIRED'and cfg.wl1.key==cfg.wl0.key)
for _,dev in ipairs({'wl0','wl1'})do assert(cfg[dev].enabled=='1'and cfg[dev].width=='20')end
local factory=require'luci.model.hg633factory';factory.root=root;local calls=0;factory.read_source=function()calls=calls+1;return 'TEST-TARGET-BOARD-LABEL' end
local ok,status=factory.provision();assert(ok and status=='FACTORY_LABEL_PROVISIONED');local adopted=assert(w.read(root..'/etc/hg633/wifi-config'));assert(adopted.wl0.key=='TEST-TARGET-BOARD-LABEL'and adopted.wl1.key==adopted.wl0.key)
assert(factory.provision());assert(calls==1)
print('CLEAN_ROOT_ARM_FIRSTBOOT_TARGET_KEY_ADOPTION_AND_PRESERVATION_PASSED')
print('CLEAN_ROOT_ARM_UCI_WIFI_DEFAULTS_AND_BLANK_WAN_PASSED')
""")
    env=dict(os.environ,LUA_PATH=str(output/'usr/lib/lua/?.lua')+';'+str(output/'usr/lib/lua/?/init.lua'),LUA_CPATH=str(output/'usr/lib/lua/?.so'),LD_LIBRARY_PATH=str(output/'lib')+':'+str(output/'usr/lib'))
    subprocess.run(['qemu-arm','-L',str(output),str(output/'usr/bin/lua'),str(script),str(output)],env=env,check=True)
    print('CLEAN_ROOT_SETTINGS_FACTORY_GUARD_AND_CREDENTIAL_EXCLUSION_PASSED',len(files))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('archive',type=Path);p.add_argument('output',type=Path);a=p.parse_args();test(a.archive,a.output)
