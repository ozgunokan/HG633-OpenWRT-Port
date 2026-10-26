"""Build missing PPPoE and software VLAN modules against the running HG633 tree.

Run on the existing Ubuntu build VM. This never loads modules or changes the
kernel configuration. Runtime/wire tests are separate acceptance requirements.
"""
from pathlib import Path
import argparse,subprocess,shutil,hashlib,json,re
p=argparse.ArgumentParser()
p.add_argument('--kernel',type=Path,default=Path.home()/'hg633/hg633-wifi-kernel')
p.add_argument('--output',type=Path,default=Path.home()/'hg633/hg633-pppoe-build')
a=p.parse_args();kernel=a.kernel.resolve();out=a.output.resolve();out.mkdir(parents=True,exist_ok=True)
assert (kernel/'Module.symvers').is_file() and (kernel/'include/linux/autoconf.h').is_file(), 'Use the exact configured running-kernel build tree'
config=hashlib.sha256((kernel/'.config').read_bytes()).hexdigest()
sourcepins={}
def copy(relative,destination):
 src=kernel/relative;assert src.is_file(),relative
 shutil.copy2(src,destination);sourcepins[relative]=hashlib.sha256(src.read_bytes()).hexdigest()
ppp=out/'ppp';ppp.mkdir(exist_ok=True)
for name in ['pppox.c','pppoe.c']:copy('drivers/net/'+name,ppp/name)
(ppp/'Makefile').write_text('obj-m += pppox.o pppoe.o\n')
vlan=out/'vlan';vlan.mkdir(exist_ok=True)
for src in (kernel/'net/8021q').iterdir():
 if src.suffix in ['.c','.h']:copy(src.relative_to(kernel).as_posix(),vlan/src.name)
# vlan_core is normally linked into the kernel even for modular 8021q. The
# running kernel disabled VLAN, so include that exact source in this module.
# Hardware-accelerated receive needs a core function not exported by this
# kernel. Keep the actual software VLAN path and its two real helpers; reject
# hardware-offload parents instead of inserting a no-op compatibility stub.
core=(vlan/'vlan_core.c').read_text()
helpers=core[core.index('struct net_device *vlan_dev_real_dev'):core.index('static int vlan_gro_common')]
(vlan/'vlan_helpers.c').write_text('#include <linux/module.h>\n#include <linux/netdevice.h>\n#include <linux/if_vlan.h>\n#include "vlan.h"\n'+helpers)
f=vlan/'vlan.c';text=f.read_text();needle='\tif (real_dev->features & NETIF_F_VLAN_CHALLENGED) {';assert text.count(needle)==1
text=text.replace(needle,'\tif (real_dev->features & (NETIF_F_HW_VLAN_RX | NETIF_F_HW_VLAN_TX | NETIF_F_HW_VLAN_FILTER))\n\t\treturn -EOPNOTSUPP;\n\n'+needle)
f.write_text(text)
(vlan/'Makefile').write_text('obj-m += 8021q.o\n8021q-y := vlan.o vlan_dev.o vlan_netlink.o vlanproc.o vlan_helpers.o\nccflags-y += -DCONFIG_VLAN_8021Q_MODULE\n')
results=[]
for module in [ppp,vlan]:
 log=out/(module.name+'-build.log')
 cmd=['make','-C',str(kernel),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-',
      'STAGING_INC_DIR='+str(kernel/'include'),'HOSTCFLAGS=-O2 -fcommon',
      'LDFLAGS_BUILD_ID=','M='+str(module),'modules']
 with log.open('w') as f:r=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT)
 text=log.read_text(errors='replace')
 assert r.returncode==0,text[-5000:]
 assert not re.search(r'undefined!|ERROR:.*undefined|Unknown symbol',text),text[-5000:]
 results.extend(module.glob('*.ko'))
assert hashlib.sha256((kernel/'.config').read_bytes()).hexdigest()==config,'Kernel configuration changed unexpectedly'
report={'status':'BUILD_ONLY_NOT_LOADED_NOT_RUNTIME_TESTED','kernel':str(kernel),
        'kernel_config_sha256':config,'kernel_config_unchanged':True,'vlan_mode':'software only; hardware-offload parents refused; real helper bodies retained',
        'source_sha256':sourcepins,
        'modules':{x.name:{'bytes':x.stat().st_size,'sha256':hashlib.sha256(x.read_bytes()).hexdigest()} for x in results}}
(out/'build-report.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
