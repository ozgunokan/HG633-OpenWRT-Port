"""Build the existing 0.53.1 SSH server with explicit blank-password support.
Requires ARM musl 1.1.24 CC, autoconf/autoheader, make, patch and qemu-arm.
Only writes a new output directory; no device or system configuration access.
"""
from pathlib import Path
import argparse,hashlib,json,os,subprocess,tarfile,urllib.request
URL='https://github.com/mkj/dropbear/archive/refs/tags/DROPBEAR_0.53.1.tar.gz'
SHA='e81f8e4caf0f2503477eae33778e34932e0097a1d4abd62edbf6f362a3934241'
def build(output,cc):
    assert not output.exists();output.mkdir(parents=True)
    data=urllib.request.urlopen(URL,timeout=60).read();assert hashlib.sha256(data).hexdigest()==SHA
    archive=output/'source.tar.gz';archive.write_bytes(data)
    with tarfile.open(archive)as t:
        for item in t:
            assert not Path(item.name).is_absolute() and '..'not in Path(item.name).parts
        t.extractall(output,filter='data')
    src=output/'dropbear-DROPBEAR_0.53.1'
    subprocess.run(['patch','-p1','-i',str(Path(__file__).with_name('blank-password.patch').resolve())],cwd=src,check=True)
    subprocess.run(['autoconf'],cwd=src,check=True);subprocess.run(['autoheader'],cwd=src,check=True)
    env=dict(os.environ,CC=str(cc),CFLAGS='-Os -fcommon -fno-strict-aliasing')
    subprocess.run(['./configure','--host=arm-linux-gnueabi','--disable-zlib','--disable-lastlog','--disable-utmp','--disable-utmpx','--disable-wtmp','--disable-wtmpx'],cwd=src,env=env,check=True)
    # Old configure misses musl declarations; verify actual ARM API behaviour
    # before selecting matching libc allocation/free and Linux PTY support.
    probe=output/'libc-probe.c';probe.write_text('''#include <sys/socket.h>
#include <netdb.h>
#include <pty.h>
#include <unistd.h>
int main(void){struct addrinfo*a=0;char host[128],serv[32],name[128];int m,s;
if(getaddrinfo("127.0.0.1","22",0,&a))return 1;
int r=getnameinfo(a->ai_addr,a->ai_addrlen,host,sizeof(host),serv,sizeof(serv),NI_NUMERICHOST|NI_NUMERICSERV);freeaddrinfo(a);if(r)return 2;
if(openpty(&m,&s,name,0,0))return 3;close(m);close(s);return 0;}
''')
    subprocess.run([str(cc),'-static',str(probe),'-o',str(output/'libc-probe')],check=True)
    subprocess.run(['qemu-arm',str(output/'libc-probe')],check=True)
    config=src/'config.h';text=config.read_text()
    for name in ['HAVE_GETADDRINFO','HAVE_GETNAMEINFO','HAVE_OPENPTY']:
        text=text.replace('/* #undef '+name+' */','#define '+name+' 1')
    config.write_text(text)
    subprocess.run(['make','-j4','PROGRAMS=dropbear','STATIC=1'],cwd=src,check=True)
    subprocess.run(['arm-linux-gnueabi-strip',str(src/'dropbear')],check=True)
    binary=output/'hg633-dropbear';binary.write_bytes((src/'dropbear').read_bytes());binary.chmod(0o755)
    report={'upstream_url':URL,'upstream_sha256':SHA,'bytes':binary.stat().st_size,'sha256':hashlib.sha256(binary.read_bytes()).hexdigest(),'ARM_netdb_and_openpty_probe':True,'device_accessed':False}
    (output/'build-report.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--output',type=Path,required=True);p.add_argument('--cc',type=Path,required=True);a=p.parse_args();build(a.output.resolve(),a.cc.resolve())
