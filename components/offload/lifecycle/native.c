/* HG633 native NAPT lifecycle guard. Disabled at insertion, 15s lease.
 * No skb/net_device/nf_conn ABI changes. LAN Ethernet IPv4 SNAT TCP (+UDP opt-in).
 * Refcounted private slots record the original supported Ethernet ingress.
 * SQM/Zapret must be fenced by userspace before this service may be enabled.
 */
#include <linux/module.h>
#include <linux/skbuff.h>
#include <linux/netdevice.h>
#include <linux/proc_fs.h>
#include <linux/workqueue.h>
#include <linux/in.h>
#include <net/netfilter/nf_conntrack.h>
#include <net/netfilter/nf_conntrack_helper.h>
#include <linux/netfilter/nf_conntrack_tcp.h>
#include <asm/atomic.h>
#include <linux/spinlock.h>
extern void *hi_kernel_res_hook_lrn_reg(const char *,unsigned int,unsigned int,int (*)(struct sk_buff *,unsigned int),const char *);
extern int hi_kernel_res_hook_lrn_unreg(const char *);
extern void *hi_kernel_res_hook_cap_set(const char *,unsigned int);
extern int hi_kernel_sdk_iflow_get(unsigned int,void *);
extern int hi_kernel_sdk_iflow_set(void *,const char *,unsigned int *);
extern int hi_kernel_sdk_iflow_delete(unsigned int);
extern int hi_kernel_sdk_tagact_add_item(void *,unsigned int *);
extern int hi_kernel_sdk_tagact_del_item(unsigned int);
extern int hi_kernel_sd56xx_flow_read_ifc_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_flow_write_ifc_table_item(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_tag_read_act_table_item(void *,unsigned int,unsigned int *);
extern void hi_kernel_res_mng_lock(void);
extern void hi_kernel_res_mng_unlock(void);
extern int hi_kernel_sd56xx_flow_get_udf_attr(void *,unsigned int,unsigned int *);
extern int hi_kernel_sd56xx_flow_set_udf_attr(void *,unsigned int,unsigned int *);
#define MAX_FLOWS 64
#define NONE (~0U)
#define OWN_MARK 0U
static unsigned int lan_net,lan_mask,lan_if1,lan_if2,wan_ip,vlan=35,lan_port1=9,lan_port2=11,cpu_lan_mask=2560;
/* Optional LAN3 (CFE port 10, eth0.4). Its bridged-LAN CPU rule is a separate
 * port-10 local_cpu entry (dmac = br-lan MAC) whose fid userspace passes in;
 * the recovery-address rule on the same port is left untouched. */
static unsigned int lan_if3,lan_port3=10,lan3_cpu_fid;
module_param(lan_if3,uint,0400);module_param(lan_port3,uint,0400);module_param(lan3_cpu_fid,uint,0400);
/* Optional LAN1 (CFE port 8, eth0.2) when the uplink is DSL and the Ethernet
 * WAN jack is bridged into br-lan; same per-port CPU rule handling as LAN3. */
static unsigned int lan_if4,lan_port4=8,lan4_cpu_fid;
module_param(lan_if4,uint,0400);module_param(lan_port4,uint,0400);module_param(lan4_cpu_fid,uint,0400);
static unsigned int extra_port(unsigned int iif)
{
 if(lan_if3&&iif==lan_if3)return lan_port3;
 if(lan_if4&&iif==lan_if4)return lan_port4;
 return 0;
}
static int extra_cpu_rule(unsigned int fid,unsigned int port,unsigned int saved[42])
{
 unsigned int raw[118],bytes=0;
 if(hi_kernel_sdk_iflow_get(fid,raw)||raw[0]!=9||raw[1]!=(1U<<port)||raw[396/4]!=1||raw[448/4]!=7)return -EINVAL;
 memset(saved,0,42*sizeof(unsigned int));saved[0]=fid;
 if(hi_kernel_sd56xx_flow_read_ifc_table_item(saved,42*sizeof(unsigned int),&bytes)||saved[16]!=7||saved[34]!=2)return -EINVAL;
 return 0;
}
/* DSL candidate: WAN ingress port bitmap of the SDK reply/CPU rules (Ethernet
 * WAN port 8 = 256; xDSL/PTM port 0 = 1) and whether the egress VLAN tag
 * action is programmed in hardware (Ethernet: 1). Defaults keep Ethernet. */
static unsigned int wan_port_mask=256,tag_mode=1,wan_rule=0x20000841U;
module_param(wan_port_mask,uint,0400);module_param(tag_mode,uint,0400);
/* SDK WAN->LAN FIN rule id: Ethernet 0x20000841; DSL PPPoE observed 0x28000841. */
module_param(wan_rule,uint,0400);
/* Seconds a tracked flow may wait for both vendor NAPT links. DSL links
 * appear later than on Ethernet; 10 s was validated under sustained load. */
static unsigned int ready_secs=10;
module_param(ready_secs,uint,0600);
module_param(lan_net,uint,0400);module_param(lan_mask,uint,0400);
module_param(lan_if1,uint,0400);module_param(lan_if2,uint,0400);
module_param(wan_ip,uint,0400);
module_param(lan_port1,uint,0400);module_param(lan_port2,uint,0400);module_param(cpu_lan_mask,uint,0400);
module_param(vlan,uint,0400);
static unsigned int ready,enable,active,failures,expired,observed_iif;
static unsigned int tag=NONE,cpu_saved[4][42],cpu_count,base_rules[2][118];
static unsigned int udf_saved[4],udf_owned;
static unsigned int programmed,retired,program_errors,unsupported_ingress;
/* UDP: no close signal and no FIN selector. The flow is handed to the vendor
 * NAPT links once both exist; hi_kcfe_res keeps the conntrack timeout alive
 * through kernel_res_link_refresh_ct while the links carry traffic and ages
 * idle links itself. Opt-in from userspace (default off). */
static unsigned int udp_enable,udp_programmed;
module_param(udp_enable,uint,0400);
static int flow_tcp(const struct nf_conn *ct)
{
 return ct->tuplehash[IP_CT_DIR_ORIGINAL].tuple.dst.protonum==IPPROTO_TCP;
}
static unsigned int last_program_stage,last_program_direction,last_program_id,last_program_hwpri,last_program_hwfwd;
static int last_program_result;
static atomic_t quota_fallback=ATOMIC_INIT(0);
struct tracked_flow { struct nf_conn *ct; unsigned int ids[2],state,igr; unsigned long born; };
static struct tracked_flow flows[MAX_FLOWS];
static DEFINE_SPINLOCK(flow_lock);
static unsigned long deadline,epoch_deadline;
static atomic_t seen=ATOMIC_INIT(0),eligible=ATOMIC_INIT(0),passed=ATOMIC_INIT(0);
static DEFINE_MUTEX(control);
static struct delayed_work watchdog;
static int track(struct nf_conn *ct,int allow_new,unsigned int igr)
{
 unsigned int i,empty=MAX_FLOWS;unsigned long flags;int admitted=0;
 spin_lock_irqsave(&flow_lock,flags);
 if(!active)goto out;
 for(i=0;i<MAX_FLOWS;i++){
  if(flows[i].ct==ct){admitted=1;goto out;}
  if(!flows[i].ct&&empty==MAX_FLOWS)empty=i;
 }
 if(allow_new&&empty<MAX_FLOWS){
  atomic_inc(&ct->ct_general.use);flows[empty].ct=ct;
  flows[empty].ids[0]=flows[empty].ids[1]=NONE;
  flows[empty].igr=igr;flows[empty].born=jiffies;smp_wmb();flows[empty].state=1;admitted=1;
 }
 else if(allow_new)atomic_inc(&quota_fallback);
out:
 spin_unlock_irqrestore(&flow_lock,flags);return admitted;
}
static int global_ip(unsigned int ip)
{
 unsigned int top=ip>>24;
 return top && top!=10 && top!=127 && top<224 &&
  (ip&0xfff00000U)!=0xac100000U && (ip&0xffff0000U)!=0xc0a80000U &&
  (ip&0xffff0000U)!=0xa9fe0000U && (ip&0xffc00000U)!=0x64400000U &&
  (ip&0xfffe0000U)!=0xc6120000U;
}
static int learning(struct sk_buff *skb,unsigned int hook)
{
 enum ip_conntrack_info info;struct nf_conn *ct;const struct nf_conntrack_tuple *t;
 atomic_inc(&seen);
 if(!active||time_after_eq(jiffies,deadline))return 1;
 ct=nf_ct_get(skb,&info);
 if(!ct||!nf_ct_is_confirmed(ct)||nf_ct_is_dying(ct)||nfct_help(ct))return 1;
 if(!(ct->status&IPS_SEEN_REPLY)||!(ct->status&IPS_ASSURED)||
    !(ct->status&IPS_SRC_NAT)||(ct->status&IPS_DST_NAT))return 1;
 t=&ct->tuplehash[IP_CT_DIR_ORIGINAL].tuple;
 if(t->src.l3num!=AF_INET||
    (t->dst.protonum==IPPROTO_TCP?ct->proto.tcp.state!=TCP_CONNTRACK_ESTABLISHED:
     (t->dst.protonum!=IPPROTO_UDP||!udp_enable))||
    ct->tuplehash[IP_CT_DIR_REPLY].tuple.dst.u3.ip!=htonl(wan_ip)||
    (ntohl(t->src.u3.ip)&lan_mask)!=lan_net||!global_ip(ntohl(t->dst.u3.ip)))return 1;
 atomic_inc(&eligible);observed_iif=skb->iif;
 if(CTINFO2DIR(info)==IP_CT_DIR_ORIGINAL){
  if(skb->iif!=lan_if1&&skb->iif!=lan_if2&&!extra_port(skb->iif)){unsupported_ingress++;return 1;}
  if(!track(ct,1,1U<<(skb->iif==lan_if1?lan_port1:skb->iif==lan_if2?lan_port2:extra_port(skb->iif))))return 1;
 }
 /* UDP downloads may send almost nothing LAN->WAN after setup: admit them
  * from the reply direction too (igr is only used by TCP FIN selectors). */
 else if(!track(ct,!flow_tcp(ct),0))return 1;
 atomic_inc(&passed);return 0;
}
/* First return packet selection to CPU, then retire NAPT and owned templates.
 * Disabling the service alone only queues vendor link deletion asynchronously.
 */
static int close_path(void)
{
 unsigned int bytes;unsigned long close_flags;int i,r=0;
 spin_lock_irqsave(&flow_lock,close_flags);
 active=0;enable=0;
 spin_unlock_irqrestore(&flow_lock,close_flags);
 for(i=0;i<cpu_count;i++){
  bytes=0;if(hi_kernel_sd56xx_flow_write_ifc_table_item(cpu_saved[i],sizeof(cpu_saved[i]),&bytes))r=-EIO;
 }
 if(!r)cpu_count=0;
 for(i=0;i<MAX_FLOWS;i++){
  unsigned int d;struct nf_conn *ct;unsigned long flags;
  for(d=0;d<2;d++)if(flows[i].ids[d]!=NONE){
   if(hi_kernel_sdk_iflow_delete(flows[i].ids[d]))r=-EIO;else flows[i].ids[d]=NONE;
  }
  if(flows[i].ids[0]!=NONE||flows[i].ids[1]!=NONE)continue;
  spin_lock_irqsave(&flow_lock,flags);ct=flows[i].ct;flows[i].ct=NULL;flows[i].state=0;spin_unlock_irqrestore(&flow_lock,flags);
  if(ct)nf_ct_put(ct);
 }
 hi_kernel_res_hook_cap_set("napt",0);
 if(!r&&udf_owned){
  unsigned int check[4]={3,0,0,0};bytes=0;
  if(hi_kernel_sd56xx_flow_set_udf_attr(udf_saved,sizeof(udf_saved),&bytes)||
     hi_kernel_sd56xx_flow_get_udf_attr(check,sizeof(check),&bytes)||memcmp(check,udf_saved,sizeof(check)))r=-EIO;
  else udf_owned=0;
 }
 if(!r&&tag!=NONE){
  if(hi_kernel_sdk_tagact_del_item(tag))r=-EIO;else tag=NONE;
 }
 if(r)failures++;
 return r;
}
static int open_path(void)
{
 unsigned int originals[2]={NONE,NONE},raw[118],rules[2][118],hw[42],bytes;
 unsigned int fid,i,found=0,attr[11]={6,1,0,0,0,2,0,0,0,0,0},th[13]={0};
 if(active)return 0;
 if(failures||cpu_count||tag!=NONE)return -EIO;
 /* Re-discover IDs for this WAN generation; never assume diagnostic IDs. */
 for(fid=2;fid<512;fid++){
  if(hi_kernel_sdk_iflow_get(fid,raw))continue;
  /* The FIN classifier uses global UDF 3. Refuse another SDK owner. */
  if(raw[0]&0x40000000U)return -EBUSY;
  if(raw[396/4]==3&&raw[116/4]==0xe0000000U&&raw[128/4]==1&&raw[448/4]<=7){
   if(raw[0]==0x20000041U&&raw[1]==1024U){
    if(originals[0]!=NONE)return -EINVAL;originals[0]=fid;memcpy(rules[0],raw,sizeof(raw));
   }
   if(raw[0]==wan_rule&&raw[1]==wan_port_mask){
    if(originals[1]!=NONE)return -EINVAL;originals[1]=fid;memcpy(rules[1],raw,sizeof(raw));
   }
  }
  if(fid<32&&raw[0]==9&&raw[396/4]==1&&raw[448/4]==7&&(raw[1]==cpu_lan_mask||raw[1]==wan_port_mask)){
   if(found>=2)return -EINVAL;
   memset(hw,0,sizeof(hw));hw[0]=fid;bytes=0;
   if(hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes)||hw[16]!=7||hw[34]!=2)return -EINVAL;
   memcpy(cpu_saved[found++],hw,sizeof(hw));
  }
 }
 if(originals[0]==NONE||originals[1]==NONE||found!=2)return -EINVAL;
 if(lan_if3){if(extra_cpu_rule(lan3_cpu_fid,lan_port3,cpu_saved[found]))return -EINVAL;found++;}
 if(lan_if4){if(extra_cpu_rule(lan4_cpu_fid,lan_port4,cpu_saved[found]))return -EINVAL;found++;}
 memset(udf_saved,0,sizeof(udf_saved));udf_saved[0]=3;bytes=0;
 if(hi_kernel_sd56xx_flow_get_udf_attr(udf_saved,sizeof(udf_saved),&bytes))return -EIO;
 udf_owned=1;
 attr[2]=vlan;
 if(tag_mode){
 if(hi_kernel_sdk_tagact_add_item(attr,&tag)){tag=NONE;return -EIO;}
 th[0]=tag;bytes=0;
 if(tag>=128||hi_kernel_sd56xx_tag_read_act_table_item(th,sizeof(th),&bytes)||th[1]!=1||th[2]!=5||th[6]!=vlan)goto fail;
 }
 /* Do not install wildcard NAT selectors: misses drop initial packets.
  * Selectors are created only for complete learned, assured 5-tuples. */
 memcpy(base_rules,rules,sizeof(base_rules));
 for(i=0;i<found;i++){
  memcpy(hw,cpu_saved[i],sizeof(hw));hw[16]=6;bytes=0;cpu_count=i+1;
  if(hi_kernel_sd56xx_flow_write_ifc_table_item(hw,sizeof(hw),&bytes))goto fail;
 }
 deadline=jiffies+15*HZ;epoch_deadline=jiffies+60*HZ;smp_wmb();active=1;return 0;
fail:
 close_path();return -EIO;
}
/* Read-only discovery report for a new WAN type: no SDK table writes. */
#define PROBE_MAX 24
static unsigned int probe_rows[PROBE_MAX][8],probe_count,probe_runs;
static int set_probe(const char *value,struct kernel_param *kp)
{
 unsigned int fid,raw[118],hw[42],bytes;
 if(!ready)return -EAGAIN;
 mutex_lock(&control);probe_count=0;probe_runs++;
 for(fid=2;fid<512&&probe_count<PROBE_MAX;fid++){
  if(hi_kernel_sdk_iflow_get(fid,raw))continue;
  if((raw[396/4]==3&&raw[116/4]==0xe0000000U)||(fid<32&&raw[0]==9)){
   unsigned int *r=probe_rows[probe_count++];
   r[0]=fid;r[1]=raw[0];r[2]=raw[1];r[3]=raw[396/4];r[4]=raw[128/4];r[5]=raw[448/4];r[6]=NONE;r[7]=NONE;
   if(fid<32&&raw[0]==9){memset(hw,0,sizeof(hw));hw[0]=fid;bytes=0;if(!hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes)){r[6]=hw[16];r[7]=hw[34];}}
  }
 }
 mutex_unlock(&control);return 0;
}
module_param_call(probe,set_probe,param_get_uint,&probe_runs,0600);
static int set_enable(const char *value,struct kernel_param *kp)
{
 char *end;unsigned long n=simple_strtoul(value,&end,10);int r=0;
 if(end==value||(*end&&*end!='\n')||n>1)return -EINVAL;
 if(!ready)return -EAGAIN;
 mutex_lock(&control);
 if(n){r=open_path();if(!r){deadline=jiffies+15*HZ;enable=1;}}
 else r=close_path();
 mutex_unlock(&control);return r;
}
module_param_call(enable,set_enable,param_get_uint,&enable,0600);
/* h_link layout is pinned to this owner's stock hi_kcfe_res:
 * magic@8, state bits@0 and hardware handle@180 (dump_simplenode@8954).
 * The vendor management lock protects link lifetime; no pointer escapes it.
 */
static int links_ready(struct nf_conn *ct)
{
 unsigned int d,good=1;hi_kernel_res_mng_lock();
 if(nf_ct_is_dying(ct)||(flow_tcp(ct)&&ct->proto.tcp.state!=TCP_CONNTRACK_ESTABLISHED))good=0;
 if(good&&!flow_tcp(ct)){
  /* UDP: at least one complete vendor link (often only the reply leg of a
   * download); the other leg stays on the CPU until the vendor learns it. */
  unsigned int legs=0;
  for(d=0;d<2;d++){
   unsigned int *p=(unsigned int *)ct->h_link[d];
   /* An unused leg may hold a stale non-link pointer: skip it. */
   if(!p||p[2]!=0x68776877U||p[70]!=(unsigned int)ct)continue;
   if((p[0]&3)==3&&p[45])legs++;
  }
  hi_kernel_res_mng_unlock();return legs>0;
 }
 for(d=0;good&&d<2;d++){
  unsigned int *p=(unsigned int *)ct->h_link[d];
  if(!p||p[2]!=0x68776877U||(p[0]&3)!=3||!p[45]||p[70]!=(unsigned int)ct)good=0;
 }
 if(good){
  unsigned int *a=(unsigned int *)ct->h_link[0],*b=(unsigned int *)ct->h_link[1];
  if(a==b||!((a[1]==1&&b[1]==2)||(a[1]==2&&b[1]==1)))good=0;
 }
 hi_kernel_res_mng_unlock();return good;
}
static int release_flow(struct tracked_flow *f)
{
 unsigned int d;struct nf_conn *ct;unsigned long flags;int r=0;
 for(d=0;d<2;d++)if(f->ids[d]!=NONE){
  if(hi_kernel_sdk_iflow_delete(f->ids[d]))r=-EIO;else f->ids[d]=NONE;
 }
 if(r){failures++;return r;}
 spin_lock_irqsave(&flow_lock,flags);ct=f->ct;f->ct=NULL;f->state=0;spin_unlock_irqrestore(&flow_lock,flags);
 if(ct)nf_ct_put(ct);retired++;return 0;
}
static int select_flow(struct tracked_flow *f)
{
 unsigned int d,raw[118],hw[42],bytes;
 for(d=0;d<2;d++){
  const struct nf_conntrack_tuple *t=&f->ct->tuplehash[d].tuple;
  memcpy(raw,base_rules[d],sizeof(raw));
  if(!d)raw[1]=f->igr;
  raw[0]|=0x20U|0x40U|0x80U|0x100U|0x2000U|0x40000000U;
  raw[372/4]=raw[376/4]=raw[380/4]=0;
  raw[100/4]=ntohl(t->src.u3.ip);raw[104/4]=raw[108/4]=raw[112/4]=0;
  raw[116/4]=ntohl(t->dst.u3.ip);raw[120/4]=raw[124/4]=raw[128/4]=0;
  raw[76/4]=6;raw[80/4]=raw[84/4]=0;
  raw[180/4]=raw[184/4]=ntohs(t->src.u.tcp.port);raw[188/4]=raw[192/4]=0;
  raw[196/4]=raw[200/4]=ntohs(t->dst.u.tcp.port);raw[204/4]=raw[208/4]=0;
  raw[448/4]=7;
  if(!d&&tag_mode){raw[404/4]=1;raw[408/4]=tag;}
  last_program_direction=d;last_program_stage=1;
  last_program_result=hi_kernel_sdk_iflow_set(raw,"normal",&f->ids[d]);
  if(last_program_result){f->ids[d]=NONE;goto fail;}
  /* SDK's FIN helper selects flags byte (L4+13). Also exclude RST.
   * Mask bits mean ignored bits: 0xfa leaves FIN and RST significant. */
  { unsigned int attr[4]={3,0xfa,3,13},check[4]={3,0,0,0};
   last_program_stage=5;bytes=0;
   last_program_result=hi_kernel_sd56xx_flow_set_udf_attr(attr,sizeof(attr),&bytes);
   if(last_program_result||hi_kernel_sd56xx_flow_get_udf_attr(check,sizeof(check),&bytes)||memcmp(attr,check,sizeof(attr)))goto fail;
  }
  last_program_id=f->ids[d];last_program_stage=2;
  if(f->ids[d]<2||f->ids[d]>=512){f->ids[d]=NONE;goto fail;}
  memset(hw,0,sizeof(hw));hw[0]=f->ids[d];bytes=0;
  last_program_stage=3;last_program_result=hi_kernel_sd56xx_flow_read_ifc_table_item(hw,sizeof(hw),&bytes);
  last_program_hwpri=hw[16];last_program_hwfwd=hw[34];
  if(last_program_result||hw[16]!=7||hw[34]!=7)goto fail;
 }
 last_program_stage=4;
 if(!links_ready(f->ct))goto fail;
 f->state=2;programmed++;return 0;
fail:
 printk(KERN_INFO "HG633_OFFLOAD_PROGRAM_ERROR stage=%u dir=%u result=%d id=%u pri=%u fwd=%u\n",last_program_stage,last_program_direction,last_program_result,last_program_id,last_program_hwpri,last_program_hwfwd);
 program_errors++;return release_flow(f);
}
static void refresh_flows(void)
{
 unsigned int i;
 for(i=0;i<MAX_FLOWS;i++){
  struct tracked_flow *f=&flows[i];
  if(!f->ct)continue;
  if(f->state==1&&time_after_eq(jiffies,f->born+(ready_secs<1?1:ready_secs>30?30:ready_secs)*HZ)){if(release_flow(f))break;continue;}
  if(nf_ct_is_dying(f->ct)||(flow_tcp(f->ct)&&f->ct->proto.tcp.state!=TCP_CONNTRACK_ESTABLISHED)||
     (f->state==2&&!links_ready(f->ct))){if(release_flow(f))break;continue;}
  if(f->state==1&&links_ready(f->ct)){
   if(flow_tcp(f->ct))select_flow(f);
   else{f->state=2;udp_programmed++;}
  }
 }
 if(failures)close_path();
}
static void tick(struct work_struct *work)
{
 mutex_lock(&control);
 if(active&&(time_after_eq(jiffies,deadline)||time_after_eq(jiffies,epoch_deadline))){expired++;close_path();}
 else if(active)refresh_flows();
 mutex_unlock(&control);schedule_delayed_work(&watchdog,HZ/10 ? HZ/10 : 1);
}
static int report(char *page,char **start,off_t off,int count,int *eof,void *data)
{
 unsigned int i;int n;if(off){*eof=1;return 0;}
 mutex_lock(&control);
 n=scnprintf(page,count,"HG633_OFFLOAD_LIFECYCLE\nactive=%u\nlease_seconds=%lu\nfailures=%u\nexpired=%u\nseen=%d\neligible=%d\npassed=%d\nobserved_iif=%u\nct_mark=%08x\n",
 active,active&&time_before(jiffies,deadline)?(deadline-jiffies)/HZ:0,failures,expired,atomic_read(&seen),atomic_read(&eligible),atomic_read(&passed),observed_iif,OWN_MARK);
 n+=scnprintf(page+n,count-n,"programmed=%u\nretired=%u\nprogram_errors=%u\nunsupported_ingress=%u\nudp_enable=%u\nudp_programmed=%u\n",programmed,retired,program_errors,unsupported_ingress,udp_enable,udp_programmed);
 n+=scnprintf(page+n,count-n,"quota_fallback=%d\nwan_port_mask=%u\ntag_mode=%u\nwan_rule=%08x\nprobe_runs=%u\nlan_if3=%u\nlan3_cpu_fid=%u\nlan_if4=%u\nlan4_cpu_fid=%u\ncpu_rules=%u\n",atomic_read(&quota_fallback),wan_port_mask,tag_mode,wan_rule,probe_runs,lan_if3,lan3_cpu_fid,lan_if4,lan4_cpu_fid,cpu_count);
 for(i=0;i<probe_count&&n<count-120;i++)n+=scnprintf(page+n,count-n,"probe fid=%u raw0=%08x igr=%08x a396=%u a128=%u pri=%u hwpri=%d hwfwd=%d\n",probe_rows[i][0],probe_rows[i][1],probe_rows[i][2],probe_rows[i][3],probe_rows[i][4],probe_rows[i][5],(int)probe_rows[i][6],(int)probe_rows[i][7]);
 hi_kernel_res_mng_lock();
 for(i=0;i<MAX_FLOWS&&n<count-140;i++)if(flows[i].ct){
  unsigned int *a=(unsigned int *)flows[i].ct->h_link[0],*b=(unsigned int *)flows[i].ct->h_link[1];
  unsigned int af=a&&a[2]==0x68776877U?a[0]:0,bf=b&&b[2]==0x68776877U?b[0]:0;
  n+=scnprintf(page+n,count-n,"flow=%u state=%u flags=%x,%x hw=%x,%x\n",i,flows[i].state,af,bf,af?a[45]:0,bf?b[45]:0);
  n+=scnprintf(page+n,count-n,"tuple=%u proto=%u sport=%u tcp=%u\n",i,flows[i].ct->tuplehash[0].tuple.dst.protonum,ntohs(flows[i].ct->tuplehash[0].tuple.src.u.tcp.port),flow_tcp(flows[i].ct)?flows[i].ct->proto.tcp.state:0);
  if(i==0){
   unsigned int d;
   for(d=0;d<2&&n<count-200;d++){
    unsigned int *node=d?b:a,*def,*ig,*eg;
    if(!node||node[2]!=0x68776877U||!node[42])continue;
    def=(unsigned int *)node[42];ig=(unsigned int *)def[37];eg=(unsigned int *)def[38];
    n+=scnprintf(page+n,count-n,"layout=%u type=%u ig=%08x,%08x,%08x eg=%08x,%08x,%08x\n",d,def[10],ig?ig[0]:0,ig?ig[1]:0,ig?ig[2]:0,eg?eg[0]:0,eg?eg[1]:0,eg?eg[2]:0);
   }
  }
 }
 hi_kernel_res_mng_unlock();mutex_unlock(&control);*eof=1;return n;
}
static int __init start(void)
{
 unsigned int i;
 BUILD_BUG_ON(sizeof(struct sk_buff)!=248);
 BUILD_BUG_ON(offsetof(struct sk_buff,nfct)!=180);
 BUILD_BUG_ON(offsetof(struct nf_conn,h_link)!=236);
 if(udp_enable>1)return -EINVAL;
 if(enable||!wan_ip||!lan_mask||(lan_net&lan_mask)!=lan_net||lan_if1<=1||lan_if2<=1||vlan<1||vlan>4094||!wan_port_mask||tag_mode>1||(wan_rule&0x841U)!=0x841U)return -EINVAL;
 if(lan_port1<9||lan_port1>11||lan_port2<9||lan_port2>11)return -EINVAL;
 if(cpu_lan_mask!=((1U<<lan_port1)|(1U<<lan_port2))&&!(lan_port1==11&&lan_port2==11&&cpu_lan_mask==2560))return -EINVAL;
 if(lan_if3&&(lan_if3<=1||lan_if3==lan_if1||lan_if3==lan_if2||lan_port3!=10||lan3_cpu_fid<2||lan3_cpu_fid>383))return -EINVAL;
 /* Port 8 is the Ethernet WAN port: LAN1 only with a non-Ethernet uplink. */
 if(lan_if4&&(lan_if4<=1||lan_if4==lan_if1||lan_if4==lan_if2||lan_if4==lan_if3||lan_port4!=8||wan_port_mask==256||lan4_cpu_fid<2||lan4_cpu_fid>383||lan4_cpu_fid==lan3_cpu_fid))return -EINVAL;
 for(i=0;i<MAX_FLOWS;i++)flows[i].ids[0]=flows[i].ids[1]=NONE;
 if(!hi_kernel_res_hook_lrn_reg("hg633_offload_guard",255,13,learning,NULL))return -EINVAL;
 if(!create_proc_read_entry("hg633_offload_lifecycle",0400,NULL,report,NULL)){
  hi_kernel_res_hook_lrn_unreg("hg633_offload_guard");synchronize_net();return -ENOMEM;
 }
 INIT_DELAYED_WORK(&watchdog,tick);ready=1;schedule_delayed_work(&watchdog,HZ/10 ? HZ/10 : 1);
 return 0;
}
static void __exit stop(void)
{
 ready=0;cancel_delayed_work_sync(&watchdog);mutex_lock(&control);close_path();mutex_unlock(&control);
 hi_kernel_res_hook_lrn_unreg("hg633_offload_guard");synchronize_net();remove_proc_entry("hg633_offload_lifecycle",NULL);
}
module_init(start);module_exit(stop);MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("HG633 fail-closed SNAT TCP/UDP hardware forwarding lifecycle (Ethernet/DSL PPPoE; LAN2-LAN4, LAN1 with DSL)");

