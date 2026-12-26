"""Build the HG633 SSH server: Dropbear 2026.95, static ARM musl.
Requires the ARM musl 1.1.24 CC, make and arm-linux-gnueabi binutils.
Only writes a new output directory; no device or system configuration access.
Explicit blank-password login (-B) and the key directory (-D) are upstream
options now, so no source patch is needed.
"""
from pathlib import Path
import argparse,hashlib,json,os,subprocess,tarfile,urllib.request
VERSION='2026.95'
URL='https://github.com/mkj/dropbear/archive/refs/tags/DROPBEAR_'+VERSION+'.tar.gz'
SHA='cf7de5b2e250a95046db6b2881a4220db7ca574bce2a9f8224dbcea79bec304b'
# No re-exec: the router starts one static binary and follows its pid file.
OPTIONS='''#define INETD_MODE 0
#define DROPBEAR_REEXEC 0
#define DROPBEAR_SK_KEYS 0
#define DROPBEAR_SMALL_CODE 1
'''
def build(output,cc,source=None):
    assert not output.exists();output.mkdir(parents=True)
    data=source.read_bytes() if source else urllib.request.urlopen(URL,timeout=60).read()
    assert hashlib.sha256(data).hexdigest()==SHA
    archive=output/'source.tar.gz';archive.write_bytes(data)
    with tarfile.open(archive) as t:
        for item in t:
            assert not Path(item.name).is_absolute() and '..' not in Path(item.name).parts
        t.extractall(output,filter='data')
    src=output/('dropbear-DROPBEAR_'+VERSION)
    (src/'localoptions.h').write_text(OPTIONS)
    # libgcc's division helper needs raise() from libc: name libc on both
    # sides, or every configure link test fails and features go missing.
    env=dict(os.environ,CC=str(cc),CFLAGS='-Os -fno-strict-aliasing -ffunction-sections -fdata-sections',LDFLAGS='-Wl,--gc-sections',LIBS='-lc -lgcc -lc')
    subprocess.run(['./configure','--host=arm-linux-gnueabi','--enable-static','--disable-harden','--disable-zlib','--disable-lastlog','--disable-utmp','--disable-utmpx','--disable-wtmp','--disable-wtmpx'],cwd=src,env=env,check=True)
    config=(src/'config.h').read_text()
    for name in ['HAVE_CRYPT','HAVE_GETADDRINFO','HAVE_GETSPNAM','HAVE_OPENPTY']:
        assert '#define '+name+' ' in config,name+' was not detected'
    subprocess.run(['make','-j4','PROGRAMS=dropbear','STATIC=1'],cwd=src,check=True)
    subprocess.run(['arm-linux-gnueabi-strip',str(src/'dropbear')],check=True)
    binary=output/'hg633-dropbear';binary.write_bytes((src/'dropbear').read_bytes());binary.chmod(0o755)
    report={'version':VERSION,'upstream_url':URL,'upstream_sha256':SHA,'bytes':binary.stat().st_size,'sha256':hashlib.sha256(binary.read_bytes()).hexdigest(),'device_accessed':False}
    (output/'build-report.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--output',type=Path,required=True);p.add_argument('--cc',type=Path,required=True);p.add_argument('--source',type=Path,help='already downloaded source archive');a=p.parse_args()
    build(a.output.resolve(),a.cc.resolve(),a.source and a.source.resolve())
