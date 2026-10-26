"""Add opt-in MAIN partitions to the reviewed DATA NAND driver; no device I/O."""
from pathlib import Path
import shutil,re,hashlib,json
kit=Path(__file__).resolve().parent
src=kit/'nand-source';out=kit/'nand-maintenance';out.mkdir(exist_ok=True)
for p in src.iterdir():
 if p.is_file():shutil.copyfile(p,out/p.name)
header='''#ifndef HG633_TEST_GUARD_H
#define HG633_TEST_GUARD_H
#include <linux/errno.h>
extern int hg633_allow_test_write;
extern int hg633_main_write;
#define HG633_TEST_START 0x00580000ULL
#define HG633_TEST_END   0x02460000ULL
static inline int hg633_data_span_ok(unsigned long long addr, unsigned long long len)
{
 return hg633_allow_test_write == 1 && addr >= HG633_TEST_START &&
  addr < HG633_TEST_END && len <= HG633_TEST_END - addr;
}
static inline int hg633_main_span_ok(unsigned long long addr, unsigned long long len)
{
 return hg633_main_write == 1 && len &&
  ((addr >= 0x160000ULL && addr < 0x560000ULL && len <= 0x560000ULL-addr) ||
   (addr >= 0x20000ULL && addr < 0x40000ULL && len <= 0x40000ULL-addr));
}
static inline int hg633_test_span_ok(unsigned long long addr, unsigned long long len)
{ return hg633_data_span_ok(addr,len) || hg633_main_span_ok(addr,len); }
static inline int hg633_data_page_ok(unsigned long page)
{ return hg633_data_span_ok((unsigned long long)page<<11,2048); }
static inline int hg633_test_page_ok(unsigned long page)
{ return hg633_test_span_ok((unsigned long long)page<<11,2048); }
#endif
'''
(out/'hg633_test_guard.h').write_text(header)
p=out/'hi_nand.c';s=p.read_bytes().decode('latin1')
marker='static hi_void hi_nand_setup_mtd_partitions('
insert='''/* Boot/tag partitions are absent at boot so DATA stays mtd0 and root mtd1.
 * They are exposed read-only on explicit root request AFTER mounting DATA.
 * No second controller is initialized; all partitions share the vendor lock.
 */
#include <linux/mutex.h>
#include <linux/err.h>
static DEFINE_MUTEX(hg633_main_config_lock);
static struct mtd_info *hg633_main_master;
static int hg633_main_access;
int hg633_main_write;
static struct mtd_partition hg633_main_parts[] = {
 { .name="hg633-main-boot", .offset=0x160000, .size=0x400000, .mask_flags=MTD_WRITEABLE },
 { .name="hg633-main-tag", .offset=0x20000, .size=0x20000, .mask_flags=MTD_WRITEABLE }
};
static int hg633_set_main_access(const char *value, struct kernel_param *kp)
{
 unsigned long requested;int ret=0;
 if (strict_strtoul(value,0,&requested) || requested!=1) return -EINVAL;
 mutex_lock(&hg633_main_config_lock);
 if (!hg633_main_master) ret=-EAGAIN;
 else if (!hg633_main_access) {
  ret=add_mtd_partitions(hg633_main_master,hg633_main_parts,2);
  if (!ret) hg633_main_access=1;
 }
 mutex_unlock(&hg633_main_config_lock);return ret;
}
static int hg633_set_main_write(const char *value, struct kernel_param *kp)
{
 unsigned long requested;struct mtd_info *boot,*tag;int ret=0;
 if (strict_strtoul(value,0,&requested) || requested>1) return -EINVAL;
 mutex_lock(&hg633_main_config_lock);
 if (!hg633_main_access || !hg633_main_master) {ret=-EPERM;goto done;}
 boot=get_mtd_device_nm("hg633-main-boot");
 if (IS_ERR(boot)) {ret=PTR_ERR(boot);goto done;}
 tag=get_mtd_device_nm("hg633-main-tag");
 if (IS_ERR(tag)) {ret=PTR_ERR(tag);put_mtd_device(boot);goto done;}
 if (boot->size!=0x400000 || tag->size!=0x20000 || boot->erasesize!=0x20000 || tag->erasesize!=0x20000) {ret=-EINVAL;goto release;}
 if (!requested) {hg633_main_write=0;smp_wmb();}
 if (requested) {boot->flags|=MTD_WRITEABLE;tag->flags|=MTD_WRITEABLE;smp_wmb();hg633_main_write=1;}
 else {boot->flags&=~MTD_WRITEABLE;tag->flags&=~MTD_WRITEABLE;}
release:
 put_mtd_device(tag);put_mtd_device(boot);
done:
 mutex_unlock(&hg633_main_config_lock);return ret;
}
module_param_call(main_access,hg633_set_main_access,param_get_int,&hg633_main_access,0600);
module_param_call(main_write_enable,hg633_set_main_write,param_get_int,&hg633_main_write,0600);
MODULE_PARM_DESC(main_access,"Expose only MAIN boot/tag read-only after DATA mount; write 1 explicitly");
MODULE_PARM_DESC(main_write_enable,"Explicit temporary MAIN boot/tag write window; default off");
'''
assert marker in s;s=s.replace(marker,insert+'\n'+marker,1)
needle='i_ret = add_mtd_partitions(pst_mtd, pst_parts, i_nparts);'
assert needle in s;s=s.replace(needle,needle+'\n        if (!i_ret) hg633_main_master=pst_mtd;',1)
p.write_bytes(s.encode('latin1'))
# Persisting bad-block markers remains DATA-only, including during maintenance.
for file,name,arg in [('hi_nand.c','hi_nand_block_markbad','ui_addr'),('hi_nand_bbt.c','hi_nand_bbt_block_markbad','ui_block_addr'),('hi_nand_mtd.c','hi_nand_mtd_block_markbad','ull_block_addr')]:
 p=out/file;s=p.read_bytes().decode('latin1');old='!hg633_test_span_ok('+arg+',0x20000)';assert old in s;s=s.replace(old,'!hg633_data_span_ok('+arg+',0x20000)');p.write_bytes(s.encode('latin1'))
p=out/'hi_nand_drv.c';s=p.read_bytes().decode('latin1');start=s.index('hi_int32 hi_nand_drv_write_oob(');end=s.index('\n}',start)+2;fn=s[start:end];assert '!hg633_test_page_ok(ui_dst_addr)' in fn;fn=fn.replace('!hg633_test_page_ok(ui_dst_addr)','!hg633_data_page_ok(ui_dst_addr)');s=s[:start]+fn+s[end:];p.write_bytes(s.encode('latin1'))
report={'default_MAIN_exposed':False,'default_MAIN_writable':False,'DATA_bounds_unchanged':['0x580000','0x2460000'],'MAIN_windows':[['0x160000','0x560000'],['0x20000','0x40000']],'bad_block_marking_still_DATA_only':True,'shares_existing_NAND_controller_and_lock':True,'flash_operations_performed':False,'source_sha256':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in out.iterdir() if p.is_file()}}
(kit/'driver-source-audit.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({k:v for k,v in report.items() if k!='source_sha256'},indent=2))
