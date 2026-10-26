from pathlib import Path
import subprocess,json,hashlib
k=Path.home()/'hg633/hg633-wifi-kernel'
out=Path.home()/'hg633/hg633-offload-abi';out.mkdir(exist_ok=True)
source='''#include <linux/module.h>
#include <linux/skbuff.h>
#include <linux/netdevice.h>
#include <net/netfilter/nf_conntrack.h>
const unsigned long hg633_offsets[] = {
 sizeof(struct sk_buff), offsetof(struct sk_buff,nfct),
 offsetof(struct sk_buff,iif), offsetof(struct sk_buff,dev),
 sizeof(struct nf_conn), offsetof(struct nf_conn,h_link),
 offsetof(struct nf_conn,status), offsetof(struct nf_conn,proto),
 offsetof(struct net_device,type), offsetof(struct net_device,flags),
 offsetof(struct net_device,ip_ptr), offsetof(struct net_device,refcnt)
};
MODULE_LICENSE("GPL");
'''
(out/'abi.c').write_text(source)
(out/'Makefile').write_text('obj-m += abi.o\n')
cmd=['make','-C',str(k),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-',
 'STAGING_INC_DIR='+str(k/'include'),'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=',
 'M='+str(out),'modules']
r=subprocess.run(cmd,capture_output=True,text=True)
(out/'build.log').write_text(r.stdout+r.stderr)
if r.returncode: print((r.stdout+r.stderr)[-5000:]);raise SystemExit(r.returncode)
subprocess.run(['arm-linux-gnueabi-objcopy','-O','binary','--only-section=.rodata',str(out/'abi.o'),str(out/'offsets.bin')],check=True)
import struct
names=['skb_size','skb_nfct','skb_iif','skb_dev','ct_size','ct_h_link','ct_status','ct_proto','dev_type','dev_flags','dev_ip_ptr','dev_refcnt']
data=(out/'offsets.bin').read_bytes()
report=dict(zip(names,struct.unpack('<12I',data)))
report['kernel_config_sha256']=hashlib.sha256((k/'.config').read_bytes()).hexdigest()
(out/'abi.json').write_text(json.dumps(report,indent=2))
print(json.dumps(report,indent=2))
