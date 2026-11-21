"""Verify real ARM opkg preserves all base records while updating the core IPK."""
from pathlib import Path
import os,re,subprocess,tarfile,tempfile

def test(seed,arm,core):
    with tempfile.TemporaryDirectory(prefix='hg633-inventory-test.')as temporary:
        root=Path(temporary)
        with tarfile.open(seed)as archive:
            for member in archive:
                if not member.isfile()or not(member.name=='etc/opkg.conf'or member.name=='usr/lib/opkg/status'or member.name.startswith('usr/lib/opkg/info/')):continue
                target=root/member.name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(archive.extractfile(member).read())
        (root/'var/lock').mkdir(parents=True)
        config=root/'etc/opkg.conf';assert b'arch kirkwood 5\n'in config.read_bytes()
        status=root/'usr/lib/opkg/status'
        records=status.read_text().strip().split('\n\n')
        status.write_text('\n\n'.join(record for record in records if 'Architecture: kirkwood'not in record)+'\n\n')
        config.write_bytes(config.read_bytes().replace(b'arch kirkwood 5\n',b''))
        repo=Path(__file__).resolve().parents[1]
        script=root/'migrate.lua';script.write_text("assert(require'luci.model.hg633opkginventory'.repair(arg[1])==49)")
        env=dict(os.environ,LUA_PATH=str(repo/'main/payload/usr/lib/lua/?.lua')+';'+str(arm/'usr/lib/lua/?.lua')+';'+str(arm/'usr/lib/lua/?/init.lua'),LUA_CPATH=str(arm/'usr/lib/lua/?.so'),LD_LIBRARY_PATH=str(arm/'lib')+':'+str(arm/'usr/lib'))
        subprocess.run(['qemu-arm','-L',str(arm),str(arm/'usr/bin/lua'),str(script),str(root)],env=env,check=True)
        command=['fakeroot','qemu-arm','-U','LD_PRELOAD','-U','LD_LIBRARY_PATH','-L',str(arm),str(arm/'bin/opkg'),'-f',str(config),'-o',str(root)]
        def run(*args):
            result=subprocess.run(command+list(args),capture_output=True,text=True,timeout=90)
            assert result.returncode==0,(result.stdout,result.stderr)
            return result.stdout
        before=run('list-installed');names=lambda text:set(re.findall(r'^([A-Za-z0-9][A-Za-z0-9+_.-]*) - ',text,re.M))
        assert len(names(before))==59
        run('--force-overwrite','install',str(core))
        after=run('list-installed');assert names(after)==names(before)
        for name in ['busybox','dnsmasq','dropbear','kernel','kmod-ppp','libc']:assert name in names(after)
    print('REAL_ARM_OPKG_CORE_UPDATE_PRESERVES_ALL_59_BASE_AND_COMPONENT_RECORDS')
