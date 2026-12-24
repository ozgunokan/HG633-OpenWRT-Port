/* HG633 DSL import adapter, exact stock ABI recovered from owner vmlinux.
 * Chip query is read-only. LED requests are observable telemetry, no GPIO writes.
 */
#include <linux/module.h>
#include <linux/proc_fs.h>
#include <asm/atomic.h>
extern unsigned int hi_kernel_sysctrl_get_chip_id(void);
static unsigned int chip;
static atomic_t led_requests=ATOMIC_INIT(0),led_state=ATOMIC_INIT(-1);
unsigned int ATP_BhalGetHisiChipName(void)
{
 unsigned int id=hi_kernel_sysctrl_get_chip_id();
 return id==0?0x56101U:id==1?0x56102U:~0U;
}
EXPORT_SYMBOL(ATP_BhalGetHisiChipName);
void ATP_LED_CtrlLed(unsigned int name,unsigned int state)
{
 if(name==1){atomic_set(&led_state,state);atomic_inc(&led_requests);}
}
EXPORT_SYMBOL(ATP_LED_CtrlLed);
static int report(char *page,char **start,off_t off,int count,int *eof,void *data)
{
 if(off){*eof=1;return 0;}*eof=1;
 return scnprintf(page,count,"HG633_DSL_IMPORT_ADAPTER\nchip=%08x\nDSL_LED_requests=%d\nDSL_LED_last_request=%d\nLED_requests_are_telemetry_only_not_a_line_sync_measurement\nNo firmware upload, GPIO writes or NAND operations by this module.\n",chip,atomic_read(&led_requests),atomic_read(&led_state));
}
static int __init start(void)
{
 chip=ATP_BhalGetHisiChipName();if(chip!=0x56101U&&chip!=0x56102U)return -ENODEV;
 return create_proc_read_entry("hg633_dsl_compat",0400,NULL,report,NULL)?0:-ENOMEM;
}
static void __exit stop(void){remove_proc_entry("hg633_dsl_compat",NULL);}
module_init(start);module_exit(stop);MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("HG633 stock DSL chip identity adapter and LED telemetry");
