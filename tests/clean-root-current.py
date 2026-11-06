from pathlib import Path
import argparse,runpy,tarfile
def test(archive,output,repo):
    runpy.run_path(str(repo/'tests/clean-root.py'))['test'](archive,output)
    with tarfile.open(archive)as t:
        ssh=t.extractfile('etc/hg633/admin-config/ssh').read()
        assert b"option enabled '1'"in ssh and b"option interface 'both'"in ssh
        for name in ['usr/sbin/hg633-dropbear','usr/sbin/hg633-clients6-probe']:
            item=t.getmember(name);assert item.mode&0o111 and t.extractfile(item).read(4)==b'\x7fELF'
        assert b'root-password-warning'in t.extractfile('usr/lib/lua/luci/view/themes/hg633-modern/header.htm').read()
        assert b"hg633clients6"in t.extractfile('usr/lib/lua/luci/controller/hg633.lua').read()
    print('CURRENT_CLEAN_SEED_SSH_ENABLED_EMPTY_ROOT_NOTICE_AND_LOCAL_IPV6_PASSED')
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('archive',type=Path);p.add_argument('output',type=Path);a=p.parse_args();test(a.archive,a.output,Path(__file__).resolve().parents[1])
