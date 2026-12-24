/* SPDX-License-Identifier: GPL-2.0
 * HG633 vendor raw_send_hdrinc drops socket mark bits above 0x7 under DT_QOS.
 * Restore ONLY the reserved nfqws self-generated-packet bit before netfilter.
 * No layout changes, packet allocation, routing changes or NAND operations.
 */
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/netfilter.h>
#include <linux/netfilter_ipv4.h>
#include <linux/skbuff.h>
#include <net/sock.h>
#include <asm/atomic.h>

#define ZAPRET_MARK 0x40000000U
static atomic_t restored = ATOMIC_INIT(0);
static int get_restored(char *buf, struct kernel_param *kp)
{
    (void)kp;
    return sprintf(buf, "%u", (unsigned int)atomic_read(&restored));
}
module_param_call(restored_packets, NULL, get_restored, NULL, 0444);

static unsigned int restore_socket_mark(unsigned int hook, struct sk_buff *skb,
        const struct net_device *in, const struct net_device *out,
        int (*okfn)(struct sk_buff *))
{
    (void)hook; (void)in; (void)out; (void)okfn;
    if (skb->sk && (skb->sk->sk_mark & ZAPRET_MARK) &&
            !(skb->mark & ZAPRET_MARK)) {
        skb->mark |= ZAPRET_MARK;
        atomic_inc(&restored);
    }
    return NF_ACCEPT;
}

static struct nf_hook_ops mark_hook = {
    .hook = restore_socket_mark,
    .owner = THIS_MODULE,
    .pf = NFPROTO_IPV4,
    .hooknum = NF_INET_LOCAL_OUT,
    .priority = NF_IP_PRI_FIRST,
};
static int __init mark_init(void) { return nf_register_hook(&mark_hook); }
static void __exit mark_exit(void) { nf_unregister_hook(&mark_hook); }
module_init(mark_init);
module_exit(mark_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Restore only nfqws SO_MARK bit lost by HG633 raw sockets");
