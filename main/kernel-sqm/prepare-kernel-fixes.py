"""Apply reviewed fixes to the isolated SQM development tree, never production.

Run on Ubuntu after preparing the existing scheduler/FQ-CoDel source tree.
Byte-oriented patch processing preserves the vendor header's original encoding.
"""
from pathlib import Path
import subprocess,hashlib,json
kit=Path(__file__).resolve().parent
kernel=Path.home()/'hg633/hg633-sqm-kernel'
assert kernel.is_dir() and kernel.name=='hg633-sqm-kernel'
fixes=[('source/arm-memset-return-contract.patch','arch/arm/lib/memset.S',b'hg633_memset_legacy'),
 ('source/hsan-skb-action-padding.patch','include/linux/skbuff.h',b'tc_verd uses existing padding'),
 ('source/wan-rx-cpu-split.patch','net/core/dev.c',b'int hg633_wan_rx_cpu0;'),
 ('source/wan-rx-flow-hash.patch','net/core/dev.c',b'static int hg633_packet_copy')]
report={}
for patch,target,marker in fixes:
 p=kit/patch;src=kernel/target
 if marker not in src.read_bytes():
  data=p.read_bytes().replace(b'\r\n',b'\n')
  subprocess.run(['patch','--batch','--fuzz=0','--dry-run','-p1'],cwd=kernel,input=data,check=True)
  subprocess.run(['patch','--batch','--fuzz=0','-p1'],cwd=kernel,input=data,check=True)
 assert marker in src.read_bytes()
 report[target]={'sha256':hashlib.sha256(src.read_bytes()).hexdigest(),'patch':patch}
header=(kit/'source/hg633-rx-flow.h').read_bytes()
(kernel/'net/core/hg633-rx-flow.h').write_bytes(header)
assert 'hg633_rx_max = 2' in (kernel/'net/core/sysctl_net_core.c').read_text(encoding='latin1')
for name in ['net/core/hg633-rx-flow.h','net/core/sysctl_net_core.c']:
 report[name]={'sha256':hashlib.sha256((kernel/name).read_bytes()).hexdigest()}
(kit/'kernel-fixes.json').write_text(json.dumps(report,indent=2)+'\n')
print('ISOLATED_SQM_KERNEL_FIXES_PRESENT; no device access')
