"""Ubuntu-only isolated bootstrap with opt-in MAIN maintenance, no flashing."""
from pathlib import Path
import subprocess,shutil,json,hashlib,re
kit=Path(__file__).resolve().parent
kernel=Path.home()/'hg633/hg633-maintenance-kernel'
baseline=Path.home()/'hg633/hg633-rps47-kernel'
if not kernel.exists():subprocess.run(['cp','-a','--reflink=auto',str(baseline),str(kernel)],check=True)
builder=(Path.home()/'hg633/hg633-main-current/kernel-rps47/build-persistent-candidate.py').read_text()
builder=builder.replace("kernel=Path.home()/'hg633/hg633-rps47-kernel'","kernel=Path.home()/'hg633/hg633-maintenance-kernel'")
needle="newmanifest=state/'initramfs.list';"
addition="""module=kit/'nand-maintenance/hg633_data_ubi.ko'
assert module.is_file()
assert rows['/lib/modules/hg633_data_ubi.ko'][0]=='file'
rows['/lib/modules/hg633_data_ubi.ko'][2]=str(module)
newmanifest=state/'initramfs.list';"""
assert needle in builder;builder=builder.replace(needle,addition)
(kit/'build-candidate-generated.py').write_text(builder)
subprocess.run(['python3',str(kit/'build-candidate-generated.py')],check=True)
before=subprocess.check_output(['arm-linux-gnueabi-nm',str(baseline/'vmlinux')],text=True)
after=subprocess.check_output(['arm-linux-gnueabi-nm',str(kernel/'vmlinux')],text=True)
def exports(s):return sorted(re.findall(r'\b__ksymtab_(\w+)$',s,re.M))
assert exports(before)==exports(after)
headers=['include/linux/skbuff.h','include/linux/netdevice.h','include/linux/interrupt.h','include/linux/smp.h','include/linux/netfilter.h','include/linux/mtd/mtd.h','include/linux/mtd/hi_nand.h']
assert all((kernel/p).read_bytes()==(baseline/p).read_bytes() for p in headers)
print('MAINTENANCE_BOOTSTRAP_CORE_EXPORTS_AND_ABI_HEADERS_UNCHANGED')
