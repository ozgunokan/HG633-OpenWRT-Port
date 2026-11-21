"""Verify real ARM opkg preserves all base records while updating the core IPK."""
from pathlib import Path
import os,subprocess,tarfile,tempfile

def test(seed,arm,core):
    with tempfile.TemporaryDirectory(prefix='hg633-opkg-base-')as temporary:
        root=Path(temporary)/'root'
        with tarfile.open(seed)as archive:
            for member in archive:
                if not member.isfile()or not(member.name=='etc/opkg.conf'or member.name=='usr/lib/opkg/status'or member.name.startswith('usr/lib/opkg/info/')):continue
                target=root/member.name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(archive.extractfile(member).read())
        (root/'var/lock').mkdir(parents=True)
        config=root/'etc/opkg.conf';assert b'arch kirkwood 5\n'in config.read_bytes()
        command=['fakeroot','qemu-arm','-U','LD_PRELOAD','-U','LD_LIBRARY_PATH','-L',str(arm),str(arm/'bin/opkg'),'-f',str(config),'-o',str(root)]
        def run(*args):
            result=subprocess.run(command+list(args),capture_output=True,text=True,timeout=90)
            assert result.returncode==0,(result.stdout,result.stderr)
            return result.stdout
        before=run('list-installed');names=lambda text:{line.split(' - ')[0]for line in text.splitlines()if ' - 'in line}
        assert len(names(before))==59
        run('--force-overwrite','install',str(core))
        after=run('list-installed');assert names(after)==names(before)
        for name in ['busybox','dnsmasq','dropbear','kernel','kmod-ppp','libc']:assert name in names(after)
    print('REAL_ARM_OPKG_CORE_UPDATE_PRESERVES_ALL_59_BASE_AND_COMPONENT_RECORDS')
