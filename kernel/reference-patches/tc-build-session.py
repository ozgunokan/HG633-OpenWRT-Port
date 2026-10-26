from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1];sys.path.insert(0,str(root/'work/hg633-connection'));import connect as c
r=c.run('vm', '''set -e
cd /home/dragon/hg633-sqm-review
python3 - <<'PY'
import urllib.request,tarfile,pathlib,hashlib,json
items=[('https://musl.libc.org/releases/musl-1.1.24.tar.gz','musl-1.1.24.tar.gz'),('https://source.ipfire.org/source-3.x/iproute2-2.6.29-1.tar.bz2','iproute2-2.6.29-1.tar.bz2')]
manifest={}
for url,name in items:
 p=pathlib.Path(name)
 if not p.exists():
  print('FETCH '+url,flush=True)
  p.write_bytes(urllib.request.urlopen(url,timeout=20).read())
 data=p.read_bytes()
 if name.startswith('iproute2'):assert hashlib.md5(data).hexdigest()=='c1bc258a6c345905e79935ac7a3cc582'
 manifest[name]={'url':url,'sha256':hashlib.sha256(data).hexdigest()}
 with tarfile.open(p) as t:
  for m in t.getmembers():
   q=pathlib.PurePosixPath(m.name);assert not q.is_absolute() and '..' not in q.parts
   assert m.isfile() or m.isdir() or m.issym() or m.islnk(),m.name
  if not pathlib.Path(t.getmembers()[0].name.split('/')[0]).exists():t.extractall('.',members=[m for m in t.getmembers() if m.isfile() or m.isdir()])
pathlib.Path('tc-source-manifest.json').write_text(json.dumps(manifest,indent=2))
PY
if [ ! -f musl/lib/libc.a ]; then
 cd musl-1.1.24
 CC=arm-linux-gnueabi-gcc ./configure --target=arm-linux-gnueabi --prefix=/home/dragon/hg633-sqm-review/musl --disable-shared > ../musl-build.log 2>&1
 make -j2 >> ../musl-build.log 2>&1
 make install >> ../musl-build.log 2>&1
 cd ..
fi
cd iproute2-2.6.29-1
patchfile=../3-fq_codel-backfire/fq_codel-backfire/backfire/package/iproute2/patches/210-add_fq_codel.patch
python3 - <<'PY'
from pathlib import Path
import subprocess
original=Path('../3-fq_codel-backfire/fq_codel-backfire/backfire/package/iproute2/patches/210-add_fq_codel.patch').read_text()
header=original[original.index('--- a/include/linux/pkt_sched.h'):original.index('--- a/tc/Makefile')]
if 'TCA_FQ_CODEL_UNSPEC' not in Path('include/linux/pkt_sched.h').read_text():subprocess.run(['patch','-p1'],input=header,text=True,check=True)
source=Path('../reviewed/fq_codel/src/tc/q_fq_codel.c')
Path('tc/q_fq_codel.c').write_bytes(source.read_bytes())
p=Path('tc/Makefile');s=p.read_text()
if 'TCMODULES += q_fq_codel.o' not in s:s=s.replace('TCMODULES :=','TCMODULES :=\\nTCMODULES += q_fq_codel.o',1)
p.write_text(s)
PY
cat > include/hg633-musl-compat.h <<'EOF'
#include <linux/types.h>
#ifndef __aligned_u64
#define __aligned_u64 __u64 __attribute__((aligned(8)))
#endif
EOF
CC=/home/dragon/hg633-sqm-review/musl/bin/musl-gcc ./configure > ../tc-config.log 2>&1
python3 - <<'PY'
import subprocess,re
from pathlib import Path
symbols=subprocess.check_output(['arm-linux-gnueabi-nm','-g','--defined-only','tc/tc'],text=True)
names=sorted(set(re.findall(r'\\b([A-Za-z0-9_]+_(?:qdisc|filter|action|ematch)_util)$',symbols,re.M)))
assert 'fq_codel_qdisc_util' in names and 'mirred_action_util' in names
lines=['#include <string.h>']+['extern char '+n+';' for n in names]
lines += ['static char body;', 'void *__wrap_dlopen(const char *p,int f){(void)f;return p ? 0 : &body;}', 'void *__wrap_dlsym(void *h,const char *s){(void)h;']
lines += ['if(!strcmp(s,"'+n+'")) return &'+n+';' for n in names]
lines += ['return 0;}']
Path('tc/hg633_static_registry.c').write_text('\\n'.join(lines)+'\\n')
p=Path('tc/Makefile');data=p.read_text()
if 'TCOBJ += hg633_static_registry.o' not in data:data=data.replace('include ../Config','TCOBJ += hg633_static_registry.o\\ninclude ../Config')
p.write_text(data)
PY
make SUBDIRS='lib tc' clean > /dev/null 2>&1
make -j2 CC=/home/dragon/hg633-sqm-review/musl/bin/musl-gcc AR=arm-linux-gnueabi-ar CCOPTS='-D_GNU_SOURCE -D__GLIBC__=2 -D__KERNEL_STRICT_NAMES -include sys/types.h -include sys/param.h -include stdio.h -include stdlib.h -include string.h -include limits.h -include asm/param.h -include /home/dragon/hg633-sqm-review/iproute2-2.6.29-1/include/hg633-musl-compat.h -Os -fcommon -idirafter /usr/arm-linux-gnueabi/include' SHARED_LIBS=no LDFLAGS='-static -Wl,--wrap=dlopen,--wrap=dlsym' SUBDIRS='lib tc' > ../tc-build.log 2>&1
file tc/tc
qemu-arm tc/tc -V
qemu-arm tc/tc qdisc add dev lo root fq_codel help > ../tc-parser-help.txt 2>&1 || :
cat ../tc-parser-help.txt
grep -q 'Usage:.*fq_codel' ../tc-parser-help.txt
''',timeout=300)
(root/'work/sqm-user-review/tc-build.txt').write_text(r.stdout+r.stderr,encoding='utf-8');c.show(r)


