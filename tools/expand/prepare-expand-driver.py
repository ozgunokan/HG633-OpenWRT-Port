"""Extend the reviewed DATA NAND driver to the SLAVE bank and the unused area
after it (0x02460000..0x07460000). No device I/O; builds sources only.

Behaviour of the produced hg633_data_ubi.ko:
* At probe it reads the first page of every good eraseblock in the extension.
  If every one is erased (0xFF) or carries a UBI erase-counter header
  ("UBI#"), the DATA partition covers 0x00580000..0x07460000 (ext_state=1);
  otherwise (stock SLAVE still present) it stays 0x00580000..0x02460000
  (ext_state=0), exactly as before. force_standard=1 skips the extension.
* With the standard layout, root may expose the extension as a separate
  "hg633-ext" partition (ext_access=1, read-only) and open an explicit write
  window (ext_write_enable=1) to erase it. Nothing below 0x02460000 or at or
  above 0x07460000 becomes writable: factory label, RF calibration, boot flag
  and stock configuration areas stay protected.
* Bad-block markers remain limited to the DATA partition range.
"""
from pathlib import Path
import argparse, shutil

EXT_START, EXT_END = 0x02460000, 0x07460000


def sub(text, old, new, count=1):
    assert text.count(old) == count, (old[:70], text.count(old))
    return text.replace(old, new)


def prepare(source, out):
    out.mkdir(parents=True, exist_ok=True)
    for p in source.iterdir():
        if p.is_file() and p.suffix in ('.c', '.h') or p.name == 'Makefile':
            shutil.copyfile(p, out / p.name)

    g = out / 'hg633_test_guard.h'
    s = g.read_text()
    s = sub(s, 'extern int hg633_main_write;\n',
            'extern int hg633_main_write;\nextern int hg633_ext_write;\n'
            'extern unsigned long long hg633_data_end; /* 0x02460000, or 0x07460000 when extended */\n')
    s = sub(s, '#define HG633_TEST_END   0x02460000ULL\n',
            '#define HG633_TEST_END   hg633_data_end\n'
            '#define HG633_EXT_START  0x02460000ULL\n#define HG633_EXT_END    0x07460000ULL\n')
    s = sub(s, 'static inline int hg633_test_span_ok(unsigned long long addr, unsigned long long len)\n'
               '{ return hg633_data_span_ok(addr,len) || hg633_main_span_ok(addr,len); }',
            'static inline int hg633_ext_span_ok(unsigned long long addr, unsigned long long len)\n'
            '{\n return hg633_ext_write == 1 && len && addr >= HG633_EXT_START &&\n'
            '  addr < HG633_EXT_END && len <= HG633_EXT_END - addr;\n}\n'
            'static inline int hg633_test_span_ok(unsigned long long addr, unsigned long long len)\n'
            '{ return hg633_data_span_ok(addr,len) || hg633_main_span_ok(addr,len) || hg633_ext_span_ok(addr,len); }')
    g.write_text(s)

    p = out / 'hi_nand.c'
    s = p.read_bytes().decode('latin1')
    s = sub(s, 'int hg633_allow_test_write;\n',
            'int hg633_allow_test_write;\n'
            'unsigned long long hg633_data_end = 0x02460000ULL;\n'
            'int hg633_ext_write;\n'
            'static int force_standard;\n'
            'static int ext_state;\n'
            'static int ext_blocks_ubi, ext_blocks_erased, ext_blocks_other, ext_blocks_bad;\n'
            'module_param(force_standard, int, 0400);\n'
            'MODULE_PARM_DESC(force_standard, "Ignore the extension; DATA stays 0x580000..0x2460000");\n'
            'module_param(ext_state, int, 0444);\n'
            'MODULE_PARM_DESC(ext_state, "1 when DATA covers 0x580000..0x7460000");\n'
            'module_param(ext_blocks_ubi, int, 0444);\n'
            'module_param(ext_blocks_erased, int, 0444);\n'
            'module_param(ext_blocks_other, int, 0444);\n'
            'module_param(ext_blocks_bad, int, 0444);\n')
    # Runtime extension window, next to the MAIN maintenance window.
    marker = 'module_param_call(main_access,'
    ext = r'''static int hg633_ext_access;
static struct mtd_partition hg633_ext_part[] = {
 { .name="hg633-ext", .offset=0x02460000, .size=0x05000000, .mask_flags=MTD_WRITEABLE }
};
static int hg633_set_ext_access(const char *value, struct kernel_param *kp)
{
 unsigned long requested;int ret=0;
 if (strict_strtoul(value,0,&requested) || requested!=1) return -EINVAL;
 mutex_lock(&hg633_main_config_lock);
 if (!hg633_main_master) ret=-EAGAIN;
 else if (ext_state) ret=-EBUSY; /* already part of DATA */
 else if (!hg633_ext_access) {
  ret=add_mtd_partitions(hg633_main_master,hg633_ext_part,1);
  if (!ret) hg633_ext_access=1;
 }
 mutex_unlock(&hg633_main_config_lock);return ret;
}
static int hg633_set_ext_write(const char *value, struct kernel_param *kp)
{
 unsigned long requested;struct mtd_info *part;int ret=0;
 if (strict_strtoul(value,0,&requested) || requested>1) return -EINVAL;
 mutex_lock(&hg633_main_config_lock);
 if (!hg633_ext_access || ext_state || hg633_allow_test_write!=1) {ret=-EPERM;goto done;}
 part=get_mtd_device_nm("hg633-ext");
 if (IS_ERR(part)) {ret=PTR_ERR(part);goto done;}
 if (part->size!=0x05000000 || part->erasesize!=0x20000) ret=-EINVAL;
 else if (requested) {part->flags|=MTD_WRITEABLE;smp_wmb();hg633_ext_write=1;}
 else {hg633_ext_write=0;smp_wmb();part->flags&=~MTD_WRITEABLE;}
 put_mtd_device(part);
done:
 mutex_unlock(&hg633_main_config_lock);return ret;
}
module_param_call(ext_access,hg633_set_ext_access,param_get_int,&hg633_ext_access,0600);
module_param_call(ext_write_enable,hg633_set_ext_write,param_get_int,&hg633_ext_write,0600);
MODULE_PARM_DESC(ext_access,"Expose 0x2460000..0x7460000 read-only as hg633-ext (standard layout only)");
MODULE_PARM_DESC(ext_write_enable,"Explicit write window for hg633-ext; default off");
'''
    s = sub(s, marker, ext + marker)
    # Partition size follows the detected layout.
    s = sub(s, '    whole.mask_flags = hg633_allow_test_write == 1 ? 0 : MTD_WRITEABLE;\n',
            '    whole.size = hg633_data_end - 0x00580000ULL;\n'
            '    whole.mask_flags = hg633_allow_test_write == 1 ? 0 : MTD_WRITEABLE;\n')
    detect = r'''
/* Decide the DATA layout before partitions are registered (read-only). */
static hi_void hg633_ext_detect(struct mtd_info *mtd)
{
    unsigned long long off;size_t got;int rc,i,ff;unsigned char *buf;
    if (force_standard) return;
    buf=kmalloc(2048,GFP_KERNEL);if(!buf)return;
    for (off=0x02460000ULL;off<0x07460000ULL;off+=0x20000ULL) {
        if (mtd->block_isbad && mtd->block_isbad(mtd,off)) {ext_blocks_bad++;continue;}
        got=0;rc=mtd->read(mtd,off,2048,&got,buf);
        if ((rc && rc!=-EUCLEAN) || got!=2048) {ext_blocks_other++;continue;}
        if (buf[0]=='U'&&buf[1]=='B'&&buf[2]=='I'&&buf[3]=='#') {ext_blocks_ubi++;continue;}
        for (ff=1,i=0;i<2048;i++) if (buf[i]!=0xff) {ff=0;break;}
        if (ff) ext_blocks_erased++; else ext_blocks_other++;
    }
    kfree(buf);
    if (!ext_blocks_other && (ext_blocks_ubi+ext_blocks_erased)>=600) {
        hg633_data_end=0x07460000ULL;ext_state=1;
    }
    printk(KERN_INFO "HG633 extension: ubi=%d erased=%d other=%d bad=%d -> DATA end 0x%llx\n",
           ext_blocks_ubi,ext_blocks_erased,ext_blocks_other,ext_blocks_bad,hg633_data_end);
}
'''
    s = sub(s, 'static hi_void hi_nand_setup_mtd_partitions(', detect + '\nstatic hi_void hi_nand_setup_mtd_partitions(')
    s = sub(s, '    hi_nand_mtd_contact(pst_mtd);\n', '    hi_nand_mtd_contact(pst_mtd);\n    hg633_ext_detect(pst_mtd);\n')
    if '#include <linux/slab.h>' not in s:
        s = sub(s, '#include <linux/mutex.h>\n', '#include <linux/mutex.h>\n#include <linux/slab.h>\n')
    p.write_bytes(s.encode('latin1'))
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--source', type=Path, required=True)
    a.add_argument('--output', type=Path, required=True)
    o = a.parse_args()
    print(prepare(o.source, o.output))
