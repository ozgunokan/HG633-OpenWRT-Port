"""Build the read-only factory reader for the matching prepared HG633 kernel."""
from pathlib import Path
import argparse,subprocess,shutil,tempfile
p=argparse.ArgumentParser();p.add_argument('--kernel',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--cross',default='arm-linux-gnueabi-');a=p.parse_args()
source=Path(__file__).resolve().parent
with tempfile.TemporaryDirectory(prefix='factory-native-',dir=source) as temp:
 work=Path(temp).resolve();assert work.is_relative_to(source)
 for name in ('factory_ro.c','factory_key.c','factory_rf.c','Makefile'):shutil.copy2(source/name,work/name)
 subprocess.run(['make','-C',str(a.kernel.resolve()),'M='+str(work),'ARCH=arm','CROSS_COMPILE='+a.cross,"HOSTCFLAGS=-O2 -fcommon",'LDFLAGS_BUILD_ID=','-j2','modules'],check=True)
 subprocess.run([a.cross+'gcc','-marm','-march=armv7-a','-mfloat-abi=soft','-O2','-fno-builtin','-fno-stack-protector','-nostdlib','-static','-no-pie',str(work/'factory_key.c'),'-o',str(work/'hg633-factory-key')],check=True)
 subprocess.run(['qemu-arm',str(work/'hg633-factory-key'),'--self-test'],check=True)
 cc=Path.home()/'hg633/hg633-sqm-review/musl/bin/musl-gcc'
 subprocess.run([str(cc),'-std=c99','-Wall','-Wextra','-Werror','-Os','-static',str(work/'factory_rf.c'),'-o',str(work/'hg633-factory-rf')],check=True)
 subprocess.run(['qemu-arm',str(work/'hg633-factory-rf'),'--self-test'],check=True)
 for name,dest in [('hg633_factory_ro.ko','lib/modules/hg633_factory_ro.ko'),('hg633-factory-key','usr/sbin/hg633-factory-key'),('hg633-factory-rf','usr/sbin/hg633-factory-rf')]:
  target=a.output/dest;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(work/name,target)
print('FACTORY_READER_BUILD_OK; no device access')
