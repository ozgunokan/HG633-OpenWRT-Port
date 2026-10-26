/* Bounded diagnostic: clone two existing NAT classifiers, scoped to 1.1.1.1.
 * Loaded only AFTER a restricted test flow has learned both hardware entries.
 * Optional CPU priority/L3 changes are fully snapshotted and restored.
 * New IDs expire after 25 seconds. No persistent writes.
 */
#include <linux/module.h>
#include <linux/workqueue.h>
#include <linux/proc_fs.h>
extern int hi_kernel_sdk_iflow_get(unsigned int,void *);
extern int hi_kernel_sdk_iflow_set(void *,const char *,unsigned int *);
extern int hi_kernel_sdk_iflow_delete(unsigned int);
extern int hi_kernel_sdk_eflow_get(unsigned int,void *);
extern int hi_kernel_sdk_eflow_set(void *,void *,unsigned int *);
extern int hi_kernel_sdk_eflow_delete(unsigned int);
extern int hi_kernel_sdk_tagact_add_item(void *,unsigned int *);
extern int hi_kernel_sdk_tagact_del_item(unsigned int);
extern int hi_kernel_sd56xx_flow_read_ifc_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_flow_write_ifc_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_l3_read_intf_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_l3_write_intf_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_tag_read_act_table_item(void *,unsigned int,unsigned int *);
static unsigned int allow_test;
module_param(allow_test,uint,0400);
static unsigned int demote_cpu;
module_param(demote_cpu,uint,0400);
static unsigned int ofc_enable;
module_param(ofc_enable,uint,0400);
static unsigned int test_destination=0x01010101U;
module_param(test_destination,uint,0400);
static unsigned int wan_tag=~0U,l3_saved[19],l3_changed;
module_param(wan_tag,uint,0400);
static unsigned int vlan35,owned_tag=~0U;
static unsigned int egress_id=~0U;
module_param(vlan35,uint,0400);
static unsigned int cpu_saved[2][42],cpu_count;
static unsigned int ids[2]={~0U,~0U};
static unsigned char rules[2][472] __attribute__((aligned(4)));
static char report[1024];
static void expire(struct work_struct *work);
static DECLARE_DELAYED_WORK(watchdog,expire);
static DEFINE_MUTEX(lock);
static void expire(struct work_struct *work)
{
 int i;mutex_lock(&lock);
 for(i=0;i<cpu_count;i++){unsigned int bytes=0;int r=hi_kernel_sd56xx_flow_write_ifc_table_item(cpu_saved[i],sizeof(cpu_saved[i]),&bytes);printk(KERN_INFO "HG633 CPU priority restored id=%u result=%d\n",cpu_saved[i][0],r);}
 cpu_count=0;
 if(l3_changed){unsigned int bytes=0;int r=hi_kernel_sd56xx_l3_write_intf_table_item(l3_saved,sizeof(l3_saved),&bytes);printk(KERN_INFO "HG633 L3 VLAN restored id=17 result=%d\n",r);if(!r)l3_changed=0;}
 if(egress_id!=~0U){int r=hi_kernel_sdk_eflow_delete(egress_id);printk(KERN_INFO "HG633 VLAN egress cleanup id=%u result=%d\n",egress_id,r);if(!r)egress_id=~0U;}
 for(i=0;i<2;i++)if(ids[i]!=~0U){int r=hi_kernel_sdk_iflow_delete(ids[i]);printk(KERN_INFO "HG633 NAT diagnostic classifier cleanup id=%u result=%d\n",ids[i],r);if(!r)ids[i]=~0U;}
 if(owned_tag!=~0U&&!l3_changed&&egress_id==~0U&&ids[0]==~0U&&ids[1]==~0U){int r=hi_kernel_sdk_tagact_del_item(owned_tag);printk(KERN_INFO "HG633 VLAN template released id=%u result=%d\n",owned_tag,r);if(!r)owned_tag=~0U;}
 mutex_unlock(&lock);
}
static int read_report(char *page,char **start,off_t off,int count,int *eof,void *data)
{int n;if(off){*eof=1;return 0;}n=scnprintf(page,count,"%snew_ids=%u,%u\n",report,ids[0],ids[1]);*eof=1;return n;}
static int __init start(void)
{
 unsigned int originals[]={264,268};int i,r,len=0;
 for(i=0;i<2;i++) {
  unsigned int *w=(unsigned int *)rules[i];
  r=hi_kernel_sdk_iflow_get(originals[i],rules[i]);if(r)return -EINVAL;
  len+=sprintf(report+len,"original=%u mask=%08x igr=%08x fwd=%u priority=%u ofc=%u dip=%08x dip_mode=%u tag_en=%u tag_idx=%u\n",originals[i],w[0],w[1],w[396/4],w[448/4],w[444/4],w[116/4],w[128/4],w[404/4],w[408/4]);
  printk(KERN_INFO "HG633 NAT original=%u mask=%08x igr=%08x fwd=%u priority=%u\n",originals[i],w[0],w[1],w[396/4],w[448/4]);
  /* Verify the stock NAT classifier shape before allowing a clone. */
  if(allow_test&&(w[396/4]!=3||w[448/4]>7||w[1]!=(i?256U:1024U)||w[0]!=(i?0x20000841U:0x20000041U)))return -EINVAL;
 }
 if(!allow_test) {
  unsigned int fid,raw[118];
  for(fid=2;fid<32;fid++) {
   unsigned int hw[42]={0},bytes=0;
   if(hi_kernel_sdk_iflow_get(fid,raw)||raw[396/4]!=1||(raw[1]!=1024&&raw[1]!=256))continue;
   hw[0]=fid;r=hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes);
   len+=scnprintf(report+len,sizeof(report)-len,"cpu_candidate=%u mask=%x sdk_priority=%u hardware_read=%d hw_priority=%u hw_fwd=%u\n",fid,raw[0],raw[448/4],r,hw[16],hw[34]);
  }
  {unsigned int raw[37],j;r=hi_kernel_sdk_eflow_get(19,raw);len+=scnprintf(report+len,sizeof(report)-len,"egress19 read=%d words=",r);if(!r)for(j=0;j<37;j++)len+=scnprintf(report+len,sizeof(report)-len,"%08x,",raw[j]);len+=scnprintf(report+len,sizeof(report)-len,"\n");}
 }
 if(allow_test) {
  if(vlan35) {
   unsigned int attr[11]={1,1,35,0,0,2,0,0,0,0,0},hw[13]={0},bytes=0;
   if(vlan35==3)attr[0]=5; /* Preserve tag count; replace the existing outer VID. */
   if(vlan35==7){attr[0]=5;attr[1]=0;attr[2]=0;attr[3]=1;attr[4]=35;attr[5]=0;attr[7]=1;}
   if(vlan35==8)attr[0]=6; /* SDK explicitly maps enum 6 to hardware action 5. */
   r=hi_kernel_sdk_tagact_add_item(attr,&owned_tag);
   if(r){owned_tag=~0U;expire(NULL);return -EINVAL;}
   hw[0]=owned_tag;r=hi_kernel_sd56xx_tag_read_act_table_item(hw,sizeof(hw),&bytes);
   len+=scnprintf(report+len,sizeof(report)-len,"OWN_VLAN_TEMPLATE id=%u read=%d valid=%u act=%u svlan=%u\n",owned_tag,r,hw[1],hw[2],hw[6]);
   if(r||owned_tag>=128||hw[1]!=1||hw[2]!=(vlan35==8?5:(vlan35==3||vlan35==7)?0:1)||(vlan35==7?(hw[3]!=1||hw[5]!=35):hw[6]!=35)){expire(NULL);return -EINVAL;}
   if(vlan35==1||vlan35==6)wan_tag=owned_tag;
  }
  if(vlan35==4||vlan35==5) {
   unsigned int raw[37],range[2]={0,256};
   r=hi_kernel_sdk_eflow_get(19,raw);
   if(r||raw[0]!=9||raw[2]!=256||raw[3]!=5){expire(NULL);return -EINVAL;}
   raw[0]|=0x10;raw[3]=0;raw[12]=17;raw[13]=0;raw[14]=0;
   if(vlan35==5){raw[0]=0x88;raw[12]=0;raw[18]=35;raw[19]=0;raw[20]=1;}
   raw[23]=1;raw[24]=owned_tag;raw[33]=7;
   r=hi_kernel_sdk_eflow_set(raw,range,&egress_id);
   if(r||egress_id>255||egress_id==19){egress_id=~0U;expire(NULL);return -EINVAL;}
   len+=scnprintf(report+len,sizeof(report)-len,"VLAN_EGRESS id=%u port=8 mask=%x tag=%u\n",egress_id,raw[0],owned_tag);
  }
  for(i=0;i<2;i++) {
   unsigned int *w=(unsigned int *)rules[i];
   /* SIP match 0x20 / DIP match 0x40: observed SDK branch at 0x5638..0x5648.
    * Raw IP 1.1.1.1 is identical in host and network byte order. */
   w[0]|=i?0x20:0x40;w[(i?100:116)/4]=test_destination;
   w[(i?104:120)/4]=0;w[(i?108:124)/4]=0;w[(i?112:128)/4]=0;
   w[448/4]=7;
   if(ofc_enable)w[444/4]=1;
   if(vlan35==6&&i==0){w[404/4]=0;w[408/4]=0;}
   if((vlan35==2||vlan35==3||vlan35==7||vlan35==8)&&i==0){w[404/4]=1;w[408/4]=owned_tag;}
   if(vlan35==3&&i==1)w[128/4]=0;
   r=hi_kernel_sdk_iflow_set(rules[i],"normal",&ids[i]);
   if(r||ids[i]<2||ids[i]>=384||ids[i]==264||ids[i]==268){ids[i]=~0U;expire(NULL);return -EINVAL;}
   {unsigned int hw[42]={0},bytes=0;hw[0]=ids[i];r=hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes);
    len+=sprintf(report+len,"hardware_ifc=%u read=%d priority=%u fwd=%u ofc=%u tag_en=%u tag=%u\n",ids[i],r,hw[16],hw[34],hw[17],hw[26],hw[27]);}
  }
  if(demote_cpu) {
   unsigned int fid,found=0,raw[118];
   for(fid=2;fid<32;fid++) {
    unsigned int bytes=0,hw[42]={0};
    if(hi_kernel_sdk_iflow_get(fid,raw))continue;
    if(raw[0]!=9||raw[396/4]!=1||raw[448/4]!=7||(raw[1]!=1024&&raw[1]!=256))continue;
    if(found>=2){expire(NULL);return -EINVAL;}
    hw[0]=fid;r=hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes);
    len+=sprintf(report+len,"cpu_ifc=%u read=%d priority=%u fwd=%u\n",fid,r,hw[16],hw[34]);
    printk(KERN_INFO "HG633 CPU candidate=%u read=%d priority=%u fwd=%u\n",fid,r,hw[16],hw[34]);
    if(r||hw[16]!=7||hw[34]!=2){expire(NULL);return -EINVAL;}
    memcpy(cpu_saved[found],hw,sizeof(hw));found++;
   }
   if(found!=2){printk(KERN_INFO "HG633 CPU candidate count=%u\n",found);expire(NULL);return -EINVAL;}
   for(i=0;i<2;i++) {
    unsigned int bytes=0,hw[42];memcpy(hw,cpu_saved[i],sizeof(hw));hw[16]=6;
    cpu_count=i+1;r=hi_kernel_sd56xx_flow_write_ifc_table_item(hw,sizeof(hw),&bytes);
    if(r){expire(NULL);return -EINVAL;}
   }
  }
  if(wan_tag!=~0U) {
   unsigned int bytes=0,hw[19]={0};hw[0]=17;
   if(wan_tag>=128){expire(NULL);return -EINVAL;}
   r=hi_kernel_sd56xx_l3_read_intf_table_item(hw,sizeof(hw),&bytes);
   if(r||hw[1]!=1||hw[3]!=1||hw[4]!=0||!hw[16]){expire(NULL);return -EINVAL;}
   memcpy(l3_saved,hw,sizeof(hw));hw[4]=1;hw[7]=wan_tag;l3_changed=1;
   r=hi_kernel_sd56xx_l3_write_intf_table_item(hw,sizeof(hw),&bytes);
   len+=scnprintf(report+len,sizeof(report)-len,"L3_VLAN_INSERT index=17 tag_action=%u result=%d\n",wan_tag,r);
   if(r){expire(NULL);return -EINVAL;}
   memset(hw,0,sizeof(hw));hw[0]=17;
   r=hi_kernel_sd56xx_l3_read_intf_table_item(hw,sizeof(hw),&bytes);
   len+=scnprintf(report+len,sizeof(report)-len,"L3_READBACK read=%d enabled=%u tag=%u session=%x\n",r,hw[4],hw[7],hw[8]);
   if(r||hw[4]!=1||hw[7]!=wan_tag){expire(NULL);return -EINVAL;}
  }
  schedule_delayed_work(&watchdog,25*HZ);
 }
 if(!create_proc_read_entry("hg633_napt_route",0400,NULL,read_report,NULL)){cancel_delayed_work_sync(&watchdog);expire(NULL);return -ENOMEM;}
 return 0;
}
static void __exit stop(void){cancel_delayed_work_sync(&watchdog);expire(NULL);remove_proc_entry("hg633_napt_route",NULL);}
module_init(start);module_exit(stop);MODULE_LICENSE("GPL");
