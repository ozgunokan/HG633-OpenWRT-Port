/* Read-only view of the existing NAND MTD master. Never initializes a controller.
 * Uses the exact Linux 2.6.30 mtd_part prefix; rejects any unexpected geometry.
 * The master->read callback acquires the already-running vendor NAND lock.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/fs.h>
#include <linux/miscdevice.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include <linux/mtd/mtd.h>
#include <linux/err.h>
struct part_prefix { struct mtd_info mtd;struct mtd_info *master;u64 offset; };
static struct mtd_info *part,*master;
static loff_t seek_ro(struct file *file,loff_t off,int whence){
 loff_t pos=whence==0?off:whence==1?file->f_pos+off:whence==2?2048LL+off:-1;
 if(pos<0||pos>2048)return -EINVAL;file->f_pos=pos;return pos;
}
static ssize_t read_ro(struct file *file,char __user *out,size_t count,loff_t *pos){
 unsigned char *buf;size_t got=0,n,within;loff_t page;int rc;
 if(!count||*pos==2048)return 0;
 if(*pos<0||*pos>2048)return -EINVAL;
 within=(unsigned long)*pos&2047;page=*pos-within;n=min(count,(size_t)(2048-within));
 buf=kmalloc(2048,GFP_KERNEL);if(!buf)return -ENOMEM;
 rc=master->read(master,0x07d20000LL+page,2048,&got,buf);
 if((rc&&rc!=-EUCLEAN)||got!=2048){kfree(buf);return rc?rc:-EIO;}
 if(copy_to_user(out,buf+within,n)){kfree(buf);return -EFAULT;}
 memset(buf,0,2048);kfree(buf);*pos+=n;return n;
}
static const struct file_operations ops={.owner=THIS_MODULE,.read=read_ro,.llseek=seek_ro};
static struct miscdevice dev={.minor=MISC_DYNAMIC_MINOR,.name="hg633_factory_ro",.fops=&ops};
static int __init start_ro(void){
 struct part_prefix p;struct mtd_info m;int rc;
 part=get_mtd_device_nm("hg633-data-ubi");if(IS_ERR(part))return PTR_ERR(part);
 if(probe_kernel_read(&p,part,sizeof(p))||p.offset!=0x580000ULL||p.mtd.size!=0x1ee0000ULL||!p.master){rc=-EINVAL;goto bad;}
 if(probe_kernel_read(&m,p.master,sizeof(m))||m.type!=MTD_NANDFLASH||m.size!=0x8000000ULL||m.erasesize!=0x20000||m.writesize!=2048||!m.read||!m.priv||part->priv!=NULL||m.owner!=part->owner){rc=-EINVAL;goto bad;}
 master=p.master;rc=misc_register(&dev);if(rc)goto bad;
 pr_info("HG633 factory RO: shared master read callback only; no NAND init/write/erase.\n");return 0;
 bad:put_mtd_device(part);part=NULL;return rc;
}
static void __exit stop_ro(void){misc_deregister(&dev);put_mtd_device(part);}
module_init(start_ro);module_exit(stop_ro);MODULE_LICENSE("GPL");MODULE_DESCRIPTION("HG633 existing-master read-only factory recovery view");
