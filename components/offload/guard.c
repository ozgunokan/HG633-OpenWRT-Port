/* Diagnostic learning interlock. Does not forward, drop or alter packets.
 * Returning 1 terminates the vendor learning chain, not the netfilter chain.
 * Diagnostic opt-in is limited to one LAN source and 1.1.1.1 TCP/443.
 * Userspace must separately prepare CFE and set the NAPT capability.
 */
#include <linux/module.h>
#include <linux/skbuff.h>
#include <linux/netdevice.h>
#include <linux/proc_fs.h>
#include <linux/workqueue.h>
#include <linux/in.h>
#include <asm/atomic.h>
#include <net/netfilter/nf_conntrack.h>
#include <net/netfilter/nf_conntrack_helper.h>

extern void *hi_kernel_res_hook_lrn_reg(const char *, unsigned int,
 unsigned int, int (*)(struct sk_buff *, unsigned int), const char *);
extern int hi_kernel_res_hook_lrn_unreg(const char *);
extern int hi_kernel_res_hook_cap_set(const char *, unsigned int);
static atomic_t seen = ATOMIC_INIT(0);
static atomic_t eligible = ATOMIC_INIT(0);
static atomic_t passed = ATOMIC_INIT(0);
static unsigned int test_source;
static unsigned int test_destination=0x01010101U;
static unsigned int permit;
static unsigned long deadline;
static void expire(struct work_struct *work);
static DECLARE_DELAYED_WORK(watchdog, expire);
module_param(test_source,uint,0400);
module_param(test_destination,uint,0400);
MODULE_PARM_DESC(test_source,"Exact diagnostic LAN source in host-order IPv4 integer");
static void expire(struct work_struct *work)
{
 permit=0;
 hi_kernel_res_hook_cap_set("napt",0);
 printk(KERN_INFO "HG633: diagnostic NAPT window closed\n");
}
static int set_permit(const char *value, struct kernel_param *kp)
{
 unsigned int n;
 char *end;
 n=simple_strtoul(value,&end,0);
 if (n>1 || end==value || (*end && *end!='\n')) return -EINVAL;
 if (n && (test_source & 0xffffff00U)!=0xc0a83200U
     && test_source!=0xc0a8000aU) return -EINVAL;
 permit=0;
 cancel_delayed_work_sync(&watchdog);
 if (n) {
  deadline=jiffies+60*HZ;
  schedule_delayed_work(&watchdog,60*HZ);
  permit=1;
 } else hi_kernel_res_hook_cap_set("napt",0);
 return 0;
}
module_param_call(permit,set_permit,param_get_uint,&permit,0600);
static const char service[] = "hg633_napt_interlock";
static int block_learning(struct sk_buff *skb, unsigned int hook)
{
 enum ip_conntrack_info info;
 struct nf_conn *ct;
 const struct nf_conntrack_tuple *tuple;
 atomic_inc(&seen);
 ct=nf_ct_get(skb,&info);
 if (!ct || !nf_ct_is_confirmed(ct) || nf_ct_is_dying(ct)) return 1;
 if (!(ct->status & IPS_SEEN_REPLY) || !(ct->status & IPS_SRC_NAT)
     || (ct->status & IPS_DST_NAT) || nfct_help(ct)) return 1;
 tuple=&ct->tuplehash[IP_CT_DIR_ORIGINAL].tuple;
 if (tuple->src.l3num!=AF_INET || tuple->dst.protonum!=IPPROTO_TCP
     || tuple->src.u3.ip!=htonl(test_source)
     || tuple->dst.u3.ip!=htonl(test_destination)
     || tuple->dst.u.tcp.port!=htons(443)) return 1;
 atomic_inc(&eligible);
 if (permit && time_before(jiffies,deadline)) {
  atomic_inc(&passed);
  return 0;
 }
 return 1;
}
static int status(char *page, char **start, off_t off, int count,
 int *eof, void *data)
{
 int len;
 if (off) { *eof=1; return 0; }
 len=scnprintf(page,count,
  "HG633_NAPT_LEARNING_INTERLOCK\nlearning=%s\n"
  "test_source=%08x\ntest_destination=%08x\ntest_tcp_port=443\n"
  "packets_seen=%d\neligible=%d\npassed_to_learner=%d\n"
  "skb_size=%u\nskb_nfct=%u\nct_h_link=%u\n",
  permit && time_before(jiffies,deadline)?"restricted-test":"blocked",test_source,test_destination,
  atomic_read(&seen),atomic_read(&eligible),atomic_read(&passed),
  (unsigned)sizeof(struct sk_buff),
  (unsigned)offsetof(struct sk_buff,nfct),
  (unsigned)offsetof(struct nf_conn,h_link));
 *eof=1;return len;
}
static int __init start(void)
{
 BUILD_BUG_ON(sizeof(struct sk_buff)!=248);
 BUILD_BUG_ON(offsetof(struct sk_buff,nfct)!=180);
 BUILD_BUG_ON(offsetof(struct nf_conn,h_link)!=236);
 /* Vendor list is descending: priority 255 precedes NAPT priority 2.
  * Verified from hi_kernel_res_hook_lrn_reg d10..d88, not netfilter order. */
 if (!hi_kernel_res_hook_lrn_reg(service,255,13,block_learning,NULL))
  return -EINVAL;
 if (!create_proc_read_entry("hg633_napt_interlock",0400,NULL,status,NULL)) {
  hi_kernel_res_hook_lrn_unreg(service);synchronize_net();return -ENOMEM;
 }
 printk(KERN_INFO "HG633: NAPT learning interlock installed; no offload enabled\n");
 return 0;
}
static void __exit stop(void)
{
 permit=0;
 cancel_delayed_work_sync(&watchdog);
 /* Leave any subsequently registered stock learner disabled on removal. */
 hi_kernel_res_hook_cap_set("napt",0);
 synchronize_net();
 hi_kernel_res_hook_lrn_unreg(service);
 synchronize_net();
 remove_proc_entry("hg633_napt_interlock",NULL);
}
module_init(start);module_exit(stop);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("HG633 diagnostic NAPT learning interlock; acceleration disabled");
