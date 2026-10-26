/* Minimal userspace mock of the 2.6.30 kernel APIs used by
 * sch_fq_codel.c + codel.h, for behavioural testing only. */
#pragma once
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <assert.h>
#include <arpa/inet.h>
#include <errno.h>

typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef int32_t s32; typedef int64_t s64;
typedef uint16_t __be16; typedef uint32_t __be32;
typedef uint32_t __u32; typedef int32_t __s32;
#undef s6_addr
#undef s6_addr32

#define __force
#define __read_mostly
#define __init
#define __exit
#define THIS_MODULE NULL
#define module_init(x)
#define module_exit(x)
#define MODULE_AUTHOR(x)
#define MODULE_LICENSE(x)
#define unlikely(x) (x)
#define likely(x) (x)
#define BUILD_BUG_ON(c) ((void)sizeof(char[1 - 2*!!(c)]))
#define max(a,b) ((a) > (b) ? (a) : (b))
#define NSEC_PER_USEC 1000L
#define NSEC_PER_MSEC 1000000L
#define __constant_htons(x) ((u16)((((x) & 0xff) << 8) | (((x) >> 8) & 0xff)))
#define container_of(ptr, type, member) ((type *)((char *)(ptr) - offsetof(type, member)))
#define do_div(n, base) ({ u32 __r = (n) % (base); (n) /= (base); __r; })

/* lists */
struct list_head { struct list_head *next, *prev; };
static inline void INIT_LIST_HEAD(struct list_head *l) { l->next = l->prev = l; }
static inline int list_empty(const struct list_head *h) { return h->next == h; }
static inline void __list_add(struct list_head *n, struct list_head *p, struct list_head *nx)
{ nx->prev = n; n->next = nx; n->prev = p; p->next = n; }
static inline void list_add_tail(struct list_head *n, struct list_head *h) { __list_add(n, h->prev, h); }
static inline void __list_del(struct list_head *p, struct list_head *n) { n->prev = p; p->next = n; }
static inline void list_del_init(struct list_head *e) { __list_del(e->prev, e->next); INIT_LIST_HEAD(e); }
static inline void list_move_tail(struct list_head *e, struct list_head *h) { __list_del(e->prev, e->next); list_add_tail(e, h); }
#define list_first_entry(ptr, type, member) container_of((ptr)->next, type, member)
#define list_for_each(pos, head) for (pos = (head)->next; pos != (head); pos = pos->next)

/* time */
static u64 mock_now_ns;
typedef s64 ktime_t;
static inline ktime_t ktime_get(void) { return (ktime_t)mock_now_ns; }
static inline s64 ktime_to_ns(ktime_t t) { return t; }
static inline u32 reciprocal_divide(u32 A, u32 R) { return (u32)(((u64)A * R) >> 32); }

/* skb */
#define ETH_P_IP 0x0800
#define ETH_P_IPV6 0x86DD
#define ETH_P_ARP 0x0806
struct sk_buff {
	struct sk_buff *next;
	char cb[48];
	__be16 protocol;
	u32 priority;
	void *sk;
	unsigned char *data;
	unsigned int len;
	int network_offset;
	int ect;		/* mock: ECN capable transport */
	int ce;			/* mock: CE marked */
	int id;
};
static int skbs_alive;
static inline void kfree_skb(struct sk_buff *skb) { if (skb) { free(skb->data); free(skb); skbs_alive--; } }
static inline int skb_network_offset(const struct sk_buff *skb) { return skb->network_offset; }
static inline void *skb_header_pointer(const struct sk_buff *skb, int off, int len, void *buf)
{ if (off < 0 || off + len > (int)skb->len) return NULL; memcpy(buf, skb->data + off, len); return buf; }
static inline int INET_ECN_set_ce(struct sk_buff *skb) { if (skb->ect) { skb->ce = 1; return 1; } return 0; }

/* headers (kernel layout) */
struct iphdr { u8 ihl:4, version:4; u8 tos; u16 tot_len; u16 id; u16 frag_off; u8 ttl; u8 protocol; u16 check; u32 saddr; u32 daddr; };
struct in6_addr_k { union { u8 s6_addr[16]; u32 s6_addr32[4]; }; };
struct ipv6hdr { u32 vtcfl; u16 payload_len; u8 nexthdr; u8 hop_limit; struct in6_addr_k saddr, daddr; };
#define IP_MF 0x2000
#define IP_OFFSET 0x1FFF
enum { IPPROTO_IP_=0 };
#ifndef IPPROTO_UDPLITE
#define IPPROTO_UDPLITE 136
#endif

/* qdisc */
struct gnet_stats_queue { u32 qlen, backlog, drops, requeues, overlimits; };
struct gnet_stats_basic { u64 bytes; u32 packets; };
struct sk_buff_head { u32 qlen; };
struct Qdisc {
	u32 handle; u32 parent;
	struct sk_buff_head q;
	struct gnet_stats_queue qstats;
	struct gnet_stats_basic bstats;
	struct sk_buff *gso_skb;
	struct sk_buff *(*dequeue)(struct Qdisc *);
	unsigned long priv[1024] __attribute__((aligned(64)));
};
static inline void *qdisc_priv(struct Qdisc *q) { return q->priv; }
struct qdisc_skb_cb { unsigned int pkt_len; char data[]; };
static inline struct qdisc_skb_cb *qdisc_skb_cb(struct sk_buff *skb) { return (struct qdisc_skb_cb *)skb->cb; }
static inline unsigned int qdisc_pkt_len(struct sk_buff *skb) { return qdisc_skb_cb(skb)->pkt_len; }
static inline int qdisc_drop(struct sk_buff *skb, struct Qdisc *sch) { kfree_skb(skb); sch->qstats.drops++; return 1; }
static u32 tree_decreased;
static inline void qdisc_tree_decrease_qlen(struct Qdisc *sch, unsigned int n) { tree_decreased += n; }
static inline struct sk_buff *qdisc_peek_dequeued(struct Qdisc *sch) { if (!sch->gso_skb) sch->gso_skb = sch->dequeue(sch); return sch->gso_skb; }
struct net_device { unsigned mtu, hard_header_len; };
static struct net_device mock_dev = { 1500, 14 };
static inline struct net_device *qdisc_dev(struct Qdisc *q) { return &mock_dev; }
static inline unsigned psched_mtu(const struct net_device *dev) { return dev->mtu + dev->hard_header_len; }
static inline void sch_tree_lock(struct Qdisc *q) {}
static inline void sch_tree_unlock(struct Qdisc *q) {}
#define net_random() 0x12345678u

#define NET_XMIT_SUCCESS 0
#define NET_XMIT_DROP 1
#define NET_XMIT_CN 2
#define __NET_XMIT_STOLEN 0x00010000
#define __NET_XMIT_BYPASS 0x00020000
#define TC_H_MAJ(h) ((h)&0xFFFF0000U)
#define TC_H_MIN(h) ((h)&0x0000FFFFU)
struct tcf_proto; struct tcf_result { unsigned long class; u32 classid; };
static inline int tc_classify(struct sk_buff *skb, struct tcf_proto *tp, struct tcf_result *r) { return -1; }
static inline void tcf_destroy_chain(struct tcf_proto **fl) {}

/* jhash: any decent mixing is fine for the harness */
static inline u32 jhash_3words(u32 a, u32 b, u32 c, u32 iv)
{ u64 h = 1469598103934665603ULL ^ iv; u32 v[3] = {a,b,c};
  for (int i = 0; i < 3; i++) { h ^= v[i]; h *= 1099511628211ULL; h ^= h >> 29; } return (u32)(h ^ (h >> 32)); }
static inline u32 jhash_2words(u32 a, u32 b, u32 iv) { return jhash_3words(0, a, b, iv); }

/* alloc */
#define GFP_KERNEL 0
#define __GFP_NOWARN 0
static inline void *kzalloc(size_t s, int f) { return calloc(1, s); }
static inline void *vmalloc(size_t s) { return malloc(s); }
static inline int is_vmalloc_addr(const void *p) { return 0; }
static inline void kfree(void *p) { free(p); }
static inline void vfree(void *p) { free(p); }

/* netlink (only for compilation; change() is exercised via mock attrs) */
struct nlattr { u16 nla_len, nla_type; u32 val; };
enum { NLA_U32 = 3 };
struct nla_policy { u16 type; u16 len; };
#define TCA_OPTIONS 2
static struct nlattr *mock_attrs; static int mock_nattrs;
static inline int nla_parse_nested(struct nlattr **tb, int maxtype, struct nlattr *nla, const struct nla_policy *p)
{ memset(tb, 0, sizeof(*tb) * (maxtype + 1));
  for (int i = 0; i < mock_nattrs; i++) if (mock_attrs[i].nla_type <= maxtype) tb[mock_attrs[i].nla_type] = &mock_attrs[i];
  return 0; }
static inline u32 nla_get_u32(const struct nlattr *a) { return a->val; }
static inline struct nlattr *nla_nest_start(struct sk_buff *skb, int t) { return NULL; }
static inline int nla_nest_end(struct sk_buff *skb, struct nlattr *a) { return 0; }
static inline void nla_nest_cancel(struct sk_buff *skb, struct nlattr *a) {}
static inline int nla_put_u32(struct sk_buff *skb, int t, u32 v) { return 0; }
struct gnet_dump;
static inline int gnet_stats_copy_app(struct gnet_dump *d, void *st, int len) { return 0; }
static inline int gnet_stats_copy_queue(struct gnet_dump *d, struct gnet_stats_queue *q) { return 0; }
struct tcmsg { u32 tcm_handle; };
struct qdisc_walker { int stop, skip, count; int (*fn)(struct Qdisc *, unsigned long, struct qdisc_walker *); };
struct Qdisc_class_ops {
	struct Qdisc *(*leaf)(struct Qdisc *, unsigned long);
	unsigned long (*get)(struct Qdisc *, u32);
	void (*put)(struct Qdisc *, unsigned long);
	struct tcf_proto **(*tcf_chain)(struct Qdisc *, unsigned long);
	unsigned long (*bind_tcf)(struct Qdisc *, unsigned long, u32);
	void (*unbind_tcf)(struct Qdisc *, unsigned long);
	int (*dump)(struct Qdisc *, unsigned long, struct sk_buff *, struct tcmsg *);
	int (*dump_stats)(struct Qdisc *, unsigned long, struct gnet_dump *);
	void (*walk)(struct Qdisc *, struct qdisc_walker *);
};
struct Qdisc_ops {
	const struct Qdisc_class_ops *cl_ops; char id[16]; int priv_size;
	int (*enqueue)(struct sk_buff *, struct Qdisc *);
	struct sk_buff *(*dequeue)(struct Qdisc *);
	struct sk_buff *(*peek)(struct Qdisc *);
	unsigned int (*drop)(struct Qdisc *);
	int (*init)(struct Qdisc *, struct nlattr *);
	void (*reset)(struct Qdisc *);
	void (*destroy)(struct Qdisc *);
	int (*change)(struct Qdisc *, struct nlattr *);
	int (*dump)(struct Qdisc *, struct sk_buff *);
	int (*dump_stats)(struct Qdisc *, struct gnet_dump *);
	void *owner;
};
static inline int register_qdisc(struct Qdisc_ops *o) { return 0; }
static inline void unregister_qdisc(struct Qdisc_ops *o) {}
