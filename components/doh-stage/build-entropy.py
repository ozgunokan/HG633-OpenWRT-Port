from pathlib import Path
import urllib.request,tarfile,subprocess,hashlib,os,json
kit=Path(__file__).resolve().parent;state=kit/'build-state';state.mkdir(exist_ok=True)
version='v1.9.27';url='https://codeload.github.com/jirka-h/haveged/tar.gz/refs/tags/'+version
archive=state/('haveged-'+version+'.tar.gz')
if not archive.exists():archive.write_bytes(urllib.request.urlopen(url,timeout=60).read())
folder=state/'entropy-source'
if not folder.exists():
 folder.mkdir()
 with tarfile.open(archive) as t:
  for m in t:
   assert not m.name.startswith('/') and '..' not in Path(m.name).parts
  t.extractall(folder)
src=next(p for p in folder.iterdir() if p.is_dir())
cc=Path.home()/'hg633/hg633-sqm-review/musl/bin/musl-gcc'
env={**os.environ,'CC':str(cc),'AR':'arm-linux-gnueabi-ar','RANLIB':'arm-linux-gnueabi-ranlib','CFLAGS':'-O2 -march=armv7-a -mfloat-abi=soft -idirafter /usr/arm-linux-gnueabi/include','LDFLAGS':'-static -Wl,--start-group -lc -lgcc -Wl,--end-group'}
compat=state/'haveged-pselect-compat.o'
subprocess.run([str(cc),'-std=c99','-Os','-c',str(kit/'haveged-pselect-compat.c'),'-o',str(compat)],check=True)
env['LDFLAGS']+=' '+str(compat)+' -Wl,--wrap=pselect'
def run(a):
 print('+',' '.join(map(str,a)),flush=True);subprocess.run(list(map(str,a)),cwd=src,env=env,check=True)
run(['./configure','--host=arm-linux-gnueabi','--disable-shared','--enable-static','--without-systemd'])
run(['make','clean'])
run(['make','-j2'])
binary=src/'src/haveged'
assert binary.read_bytes().startswith(b'\x7fELF')
dest=kit/'payload/usr/libexec/hg633-haveged';dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(binary.read_bytes())
subprocess.run(['arm-linux-gnueabi-strip',str(dest)],check=True)
report={'version':version,'url':url,'source_sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),'binary_sha256':hashlib.sha256(dest.read_bytes()).hexdigest(),'bytes':dest.stat().st_size,'native_tested':False,'health_tests_not_disabled':True,'old_ARM_pselect_fallback':'bounded select fallback; HAVEGED only'}
(kit/'entropy-build.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2),flush=True)
