"""Build a pinned static ARMv7 DoH engine in an isolated Ubuntu directory."""
from pathlib import Path
import subprocess,urllib.request,json,tarfile,hashlib,os,shutil,sys
kit=Path(__file__).resolve().parent
state=kit/'build-state';state.mkdir(exist_ok=True)
prefix=state/'prefix';prefix.mkdir(exist_ok=True)
cc=Path.home()/'hg633/hg633-sqm-review/musl/bin/musl-gcc'
assert cc.is_file()
env={**os.environ,'CC':str(cc),'AR':'arm-linux-gnueabi-ar','RANLIB':'arm-linux-gnueabi-ranlib','CFLAGS':'-Os -march=armv7-a -mfloat-abi=soft -ffunction-sections -fdata-sections','LDFLAGS':'-static -Wl,--gc-sections','CPPFLAGS':'-I'+str(prefix/'include'),'PKG_CONFIG_LIBDIR':str(prefix/'lib/pkgconfig'),'PKG_CONFIG_PATH':str(prefix/'lib/pkgconfig')}
def run(args,cwd=None,extra=None):
 print('+',' '.join(map(str,args)),flush=True)
 subprocess.run(list(map(str,args)),cwd=cwd,env={**env,**(extra or {})},check=True)
def urlopen(url):
 return urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'HG633-build-review/1.0'}),timeout=90)
def api(url):return json.load(urlopen(url))
manifest_path=kit/'source-manifest.json'
manifest=json.loads(manifest_path.read_text()) if manifest_path.exists() else {}
def download(name,url):
 p=state/name
 if not p.exists():
  print('FETCH',name,flush=True)
  with urlopen(url) as src,p.open('wb') as dst:shutil.copyfileobj(src,dst)
 h=hashlib.sha256(p.read_bytes()).hexdigest()
 if name in manifest:assert manifest[name]['sha256']==h,name
 manifest[name]={'url':url,'sha256':h,'bytes':p.stat().st_size}
 manifest_path.write_text(json.dumps(manifest,indent=2)+'\n')
 return p
def extract(p,label):
 dst=state/label
 if not dst.exists():
  dst.mkdir()
  with tarfile.open(p) as tar:
   names=tar.getmembers();top=names[0].name.split('/')[0]
   for m in names:
    assert not m.name.startswith('/') and '..' not in Path(m.name).parts
    if m.issym() or m.islnk():assert not m.linkname.startswith('/')
   tar.extractall(dst)
  roots=[x for x in dst.iterdir() if x.is_dir()]
  assert len(roots)==1
  (dst/'root.txt').write_text(roots[0].name)
 return dst/(dst/'root.txt').read_text()
def latest_asset(repo,suffix,starts):
 release=api('https://api.github.com/repos/'+repo+'/releases/latest')
 for a in release['assets']:
  if a['name'].startswith(starts) and a['name'].endswith(suffix):return a['name'],a['browser_download_url']
 raise RuntimeError(repo)
if not (Path.home()/'.local/bin/cmake').exists() and not shutil.which('cmake'):
 run([sys.executable,'-m','pip','install','--user','cmake'])
cmake=shutil.which('cmake') or str(Path.home()/'.local/bin/cmake')
mb=extract(download('mbedtls-3.6.7.tar.bz2','https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.7/mbedtls-3.6.7.tar.bz2'),'mbedtls')
if not (prefix/'lib/libmbedtls.a').exists():
 run([cmake,'-S',mb,'-B',mb/'build-arm','-DCMAKE_SYSTEM_NAME=Linux','-DCMAKE_C_COMPILER='+str(cc),'-DCMAKE_AR='+shutil.which('arm-linux-gnueabi-ar'),'-DCMAKE_RANLIB='+shutil.which('arm-linux-gnueabi-ranlib'),'-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY','-DCMAKE_INSTALL_PREFIX='+str(prefix),'-DCMAKE_BUILD_TYPE=MinSizeRel','-DENABLE_TESTING=OFF','-DENABLE_PROGRAMS=OFF','-DMBEDTLS_FATAL_WARNINGS=OFF','-DUSE_SHARED_MBEDTLS_LIBRARY=OFF'])
 run([cmake,'--build',mb/'build-arm','-j2']);run([cmake,'--install',mb/'build-arm'])
name,url=latest_asset('nghttp2/nghttp2','.tar.xz','nghttp2-')
ng=extract(download(name,url),'nghttp2')
if not (prefix/'lib/libnghttp2.a').exists():
 run(['./configure','--host=arm-linux-gnueabi','--prefix='+str(prefix),'--enable-lib-only','--disable-shared','--enable-static'],ng)
 run(['make','-j2'],ng);run(['make','install'],ng)
name,url=latest_asset('c-ares/c-ares','.tar.gz','c-ares-')
ca=extract(download(name,url),'cares')
if not (prefix/'lib/libcares.a').exists():
 run(['./configure','--host=arm-linux-gnueabi','--prefix='+str(prefix),'--disable-shared','--enable-static','--disable-tests'],ca)
 run(['make','-j2'],ca);run(['make','install'],ca)
ev=extract(download('libev-4.33.tar.gz','https://dist.schmorp.de/libev/Attic/libev-4.33.tar.gz'),'libev')
if not (prefix/'lib/libev.a').exists():
 run(['./configure','--host=arm-linux-gnueabi','--prefix='+str(prefix),'--disable-shared','--enable-static'],ev)
 run(['make','-j2'],ev);run(['make','install'],ev)
cu=extract(download('curl-8.23.0.tar.xz','https://curl.se/download/curl-8.23.0.tar.xz'),'curl')
if not (prefix/'lib/libcurl.a').exists():
 args=['./configure','--host=arm-linux-gnueabi','--prefix='+str(prefix),'--enable-static','--disable-shared','--with-mbedtls='+str(prefix),'--with-nghttp2='+str(prefix),'--disable-threaded-resolver','--disable-manual','--disable-docs','--with-ca-bundle=/etc/ssl/certs/ca-certificates.crt']
 args+=['--without-'+x for x in ('zlib','brotli','zstd','libpsl','libidn2','libssh','libssh2','librtmp','gssapi')]
 args+=['--disable-'+x for x in ('ftp','file','telnet','tftp','dict','gopher','imap','pop3','smtp','rtsp','smb','mqtt','ldap','ldaps')]
 run(args,cu,{'LIBS':'-lmbedtls -lmbedx509 -lmbedcrypto -lnghttp2 -lm -pthread','LDFLAGS':env['LDFLAGS']+' -L'+str(prefix/'lib')})
 run(['make','-C','lib','-j2'],cu);run(['make','-C','lib','install'],cu);run(['make','-C','include','install'],cu)
commit_file=kit/'engine-commit.txt'
if not commit_file.exists():commit_file.write_text(api('https://api.github.com/repos/aarond10/https_dns_proxy/commits/master')['sha']+'\n')
commit=commit_file.read_text().strip()
proxy=extract(download('https_dns_proxy-'+commit+'.tar.gz','https://codeload.github.com/aarond10/https_dns_proxy/tar.gz/'+commit),'proxy')
dest=kit/'payload/usr/libexec/hg633-doh-engine';dest.parent.mkdir(parents=True,exist_ok=True)
sources=list((proxy/'src').glob('*.c'))
args=[cc,'-std=gnu11','-Os','-march=armv7-a','-mfloat-abi=soft','-ffunction-sections','-fdata-sections','-fstack-protector-strong','-D_FORTIFY_SOURCE=2','-DSW_VERSION="hg633-'+commit[:12]+'"','-I'+str(prefix/'include'),'-I'+str(proxy/'src')]
# Keep the upstream per-source diagnostic filename definition.
objects=[]
for src in sources:
 obj=state/(src.stem+'.o');run(args+['-D__FILENAME__="'+src.name+'"','-c',src,'-o',obj]);objects.append(obj)
run([cc,'-static','-Wl,--gc-sections','-Wl,-z,relro,-z,now','-o',dest,*objects,'-L'+str(prefix/'lib'),'-lcares','-lcurl','-lev','-lnghttp2','-lmbedtls','-lmbedx509','-lmbedcrypto','-lm','-pthread','-Wl,--start-group','-lc','-lgcc','-Wl,--end-group'])
run(['arm-linux-gnueabi-strip',dest])
cert=download('cacert.pem','https://curl.se/ca/cacert.pem')
certdst=kit/'payload/usr/share/hg633-doh/ca-certificates.crt';certdst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(cert,certdst)
version=subprocess.check_output(['qemu-arm',str(dest),'-V'],stderr=subprocess.STDOUT).decode(errors='replace')
report={'engine_commit':commit,'static_ARM_binary':True,'bytes':dest.stat().st_size,'sha256':hashlib.sha256(dest.read_bytes()).hexdigest(),'version':version,'native_router_tested':False,'CA_verification_required':True,'http2_built':True}
(kit/'engine-build.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2),flush=True)
