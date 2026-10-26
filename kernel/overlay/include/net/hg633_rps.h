/*
 * HG633 receive packet steering (RPS) for Linux 2.6.30 / SD56xx.
 * SPDX-License-Identifier: GPL-2.0
 *
 * Internal interface between net/core/dev.c, net/core/sysctl_net_core.c
 * and net/core/hg633_rps.c.  Nothing here is exported to modules and no
 * sk_buff, net_device or softnet_data field is added or moved: all state
 * lives in separate static or per-CPU objects so stock vendor blobs keep
 * their ABI.
 *
 * Modes of net.core.hg633_wan_rx_cpu0 (default 0 = off, as in #45):
 *   0  off: every packet stays on the CPU that called netif_rx()
 *   1  #45 behaviour: eth0.2 / eth0.2.* netif_rx work goes to CPU0
 *   2  #45 behaviour: eth* / wl* IPv4/IPv6 flow hash, half stays on the
 *      receiving CPU, half goes to CPU0
 *   3  RPS: flow hash over net.core.hg633_rps_map for the device classes
 *      in net.core.hg633_rps_scope; backlog re-entries never move.  IFB
 *      ingress reinjections stay local unless scope bit 0x10 is set, in
 *      which case they follow the same flow map (see hg633_rps.c).
 */
#ifndef _NET_HG633_RPS_H
#define _NET_HG633_RPS_H

#define HG633_RPS_MODE_MAX	3
#define HG633_RPS_MAP_MAX	8
#define HG633_RPS_SCOPE_ETH	0x1	/* eth*  */
#define HG633_RPS_SCOPE_WL	0x2	/* wl*   */
#define HG633_RPS_SCOPE_RA	0x4	/* ra*   */
#define HG633_RPS_SCOPE_ATH	0x8	/* ath*  */
#define HG633_RPS_SCOPE_IFB	0x10	/* IFB ingress reinjection (mode 3) */
#define HG633_RPS_SCOPE_ALL	0x1f
#define HG633_RPS_SCOPE_DEFAULT	(HG633_RPS_SCOPE_ETH | HG633_RPS_SCOPE_WL)

struct sk_buff;
struct ctl_table;
struct file;

/* sysctl backing values: written only by the handlers below */
extern int hg633_wan_rx_cpu0;
extern int hg633_wan_rx_remote_packets;
extern int hg633_rps_scope;
extern int hg633_rps_map[HG633_RPS_MAP_MAX];

int hg633_rps_sysctl_mode(struct ctl_table *table, int write,
			  struct file *filp, void __user *buffer,
			  size_t *lenp, loff_t *ppos);
int hg633_rps_sysctl_scope(struct ctl_table *table, int write,
			   struct file *filp, void __user *buffer,
			   size_t *lenp, loff_t *ppos);
int hg633_rps_sysctl_map(struct ctl_table *table, int write,
			 struct file *filp, void __user *buffer,
			 size_t *lenp, loff_t *ppos);
int hg633_rps_sysctl_remote(struct ctl_table *table, int write,
			    struct file *filp, void __user *buffer,
			    size_t *lenp, loff_t *ppos);

#ifdef CONFIG_SMP
struct softnet_data;

/*
 * Called by netif_rx() with local interrupts disabled.  Picks the
 * backlog CPU for @skb, takes that CPU's input_pkt_queue lock and
 * returns the CPU number.  The caller enqueues, then must call
 * hg633_rps_enqueue_done() (or hg633_rps_enqueue_drop()) and drop the
 * lock itself.
 */
int hg633_rps_lock_target(struct sk_buff *skb, int this_cpu);
/* queue lock of @cpu held, irqs off; schedules/IPIs the backlog */
void hg633_rps_enqueue_done(int cpu, int this_cpu, struct softnet_data *queue);
void hg633_rps_enqueue_drop(int cpu, int this_cpu);

/* process_backlog() hooks, run on the owning CPU */
void hg633_rps_backlog_enter(void);
void hg633_rps_backlog_exit(void);
/* queue lock held, irqs off, queue found empty; returns 1 to call
 * hg633_rps_try_complete() after the lock is dropped */
int hg633_rps_backlog_empty(int cpu);
void hg633_rps_try_complete(void);
#endif

#endif /* _NET_HG633_RPS_H */
