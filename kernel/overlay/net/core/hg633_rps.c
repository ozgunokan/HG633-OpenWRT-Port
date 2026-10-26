/*
 * HG633 receive packet steering for Linux 2.6.30 (SD56xx, 2x Cortex-A9).
 * SPDX-License-Identifier: GPL-2.0
 *
 * Why this exists
 * ---------------
 * All SD56xx Ethernet RX interrupts (120/121) are bound to CPU1 by
 * hi_keth.ko.  The vendor chain IRQ -> hi_keth tasklet -> hi_kcfe_res HI
 * tasklet -> netif_rx() runs there, and in stock 2.6.30 every following
 * protocol stage (bridge, PPP, IPv4/IPv6, netfilter, Zapret queueing,
 * forwarding, qdisc enqueue) stays on CPU1 as well.  This file chooses,
 * per packet, which CPU's backlog netif_rx() queues to.
 *
 * Constraints kept
 * ----------------
 *  - no new field in sk_buff, net_device or softnet_data; separate static
 *    and per-CPU objects only; netif_rx()/netif_receive_skb() unchanged ABI;
 *  - default mode 0 is exactly the stock local enqueue;
 *  - modes 1 and 2 keep the #45 placement functions bit for bit;
 *  - one flow (same IPv4/IPv6 addresses, protocol and TCP/UDP ports) maps
 *    to one CPU, so per-flow order is kept in steady state;
 *  - every configuration change goes through a drain barrier: a flow whose
 *    CPU changes keeps its old CPU until that CPU's backlog has emptied,
 *    so changing modes/maps at run time does not reorder a flow;
 *  - packets re-entering netif_rx() from backlog processing (PPP, vendor
 *    re-injection) are never steered again; IFB reinjections (TC_NCLS)
 *    stay local by default and follow the flow map only with scope 0x10;
 *  - only the queue spinlock that already protects input_pkt_queue is used
 *    for producers, the consumer, unregister flushing and CPU teardown.
 *
 * Not addressed (by design): the vendor RX tasklets themselves, qdisc root
 * locks (HTB), the vendor transmit lock, the single PPPoE socket/PPP rlock
 * and the single IFB tasklet all remain serialisation points.
 */
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/init.h>
#include <linux/types.h>
#include <linux/skbuff.h>
#include <linux/netdevice.h>
#include <linux/interrupt.h>
#include <linux/hardirq.h>
#include <linux/smp.h>
#include <linux/cpu.h>
#include <linux/cpumask.h>
#include <linux/percpu.h>
#include <linux/mutex.h>
#include <linux/delay.h>
#include <linux/sysctl.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/rcupdate.h>
#include <linux/pkt_cls.h>
#include <net/net_namespace.h>
#include <net/hg633_rps.h>

int hg633_wan_rx_cpu0;			/* mode, default 0 = off */
int hg633_wan_rx_remote_packets;	/* compat: read through handler */
int hg633_rps_scope = HG633_RPS_SCOPE_DEFAULT;
int hg633_rps_map[HG633_RPS_MAP_MAX] = { 0, 1, -1, -1, -1, -1, -1, -1 };

static DEFINE_MUTEX(hg633_rps_mutex);

#ifdef CONFIG_SMP

#include "hg633-rx-flow.h"

/* kernel/smp.c: enum { CSD_FLAG_LOCK = 0x01 } is private there */
#define HG633_CSD_FLAG_LOCK	0x01

struct hg633_rps_params {
	int mode;
	int scope;
	int map_len;
	u8 map[HG633_RPS_MAP_MAX];
};

/*
 * A configuration is immutable once published, except for the drain
 * barrier fields, which are written only under the queue lock(s) named.
 */
struct hg633_rps_cfg {
	struct hg633_rps_params cur;
	struct hg633_rps_params prev;
	int phase;			/* all queue locks: 1 = drain tracking */
	int switched;			/* all queue locks: 1 = barrier done */
	int superseded;			/* all queue locks: never switch */
	int drained[NR_CPUS];		/* queue lock of that CPU */
};

struct hg633_rps_stat {
	unsigned long to_cpu[NR_CPUS];	/* enqueued by this producer */
	unsigned long dropped[NR_CPUS];	/* backlog full, per target */
	unsigned long ipi;		/* IPIs sent by this producer */
	unsigned long csd_busy;		/* IPI skipped: csd still queued */
	unsigned long held;		/* barrier: kept on previous CPU */
	unsigned long reentry;		/* mode 3 re-entry kept local */
	unsigned long ifb;		/* mode 3 IFB reinjections seen here */
	unsigned long ifb_moved;	/* ... of which queued to another CPU */
};

static struct hg633_rps_cfg hg633_rps_cfgs[2] = {
	[0] = {
		.cur  = { .mode = 0, .scope = HG633_RPS_SCOPE_DEFAULT,
			  .map_len = 2, .map = { 0, 1 } },
		.prev = { .mode = 0, .scope = HG633_RPS_SCOPE_DEFAULT,
			  .map_len = 2, .map = { 0, 1 } },
		.phase = 1,
		.switched = 1,
	},
};
static struct hg633_rps_cfg *hg633_rps_active = &hg633_rps_cfgs[0];
static unsigned long hg633_rps_transitions, hg633_rps_pending_returns;
static cpumask_t hg633_rps_dying = CPU_MASK_NONE;

static DEFINE_PER_CPU(struct hg633_rps_stat, hg633_rps_stats);
static DEFINE_PER_CPU(int, hg633_rps_in_backlog);

static void hg633_rps_backlog_ipi(void *unused)
{
	/* IPI context on the target CPU: queue its own backlog NAPI */
	__napi_schedule(&__get_cpu_var(softnet_data).backlog);
}
/* one csd per target CPU, always used under that CPU's queue lock */
static DEFINE_PER_CPU(struct call_single_data, hg633_rps_csd) = {
	.func = hg633_rps_backlog_ipi,
};

static inline int hg633_rps_cpu_usable(int cpu)
{
	return cpu_online(cpu) && !cpu_isset(cpu, hg633_rps_dying);
}

static int hg633_packet_copy(const void *packet, unsigned offset,
			     void *out, unsigned length)
{
	const void *p = skb_header_pointer(packet, offset, length, out);
	if (!p)
		return 0;
	if (p != out)
		memcpy(out, p, length);
	return 1;
}

/* lazily computed flow hash shared by the old and the new placement */
struct hg633_rps_hash {
	int state;		/* 0 not computed, 1 valid, -1 not hashable */
	unsigned value;
};

static int hg633_rps_hash_get(const struct sk_buff *skb,
			      struct hg633_rps_hash *h)
{
	if (!h->state)
		h->state = hg633_rx_flow_hash(skb, ntohs(skb->protocol),
					      hg633_packet_copy, &h->value)
			   ? 1 : -1;
	return h->state > 0;
}

static int hg633_rps_dev_in_scope(const struct net_device *dev, int scope)
{
	const char *n = dev->name;

	if ((scope & HG633_RPS_SCOPE_ETH) && n[0] == 'e' && n[1] == 't' &&
	    n[2] == 'h')
		return 1;
	if ((scope & HG633_RPS_SCOPE_WL) && n[0] == 'w' && n[1] == 'l')
		return 1;
	if ((scope & HG633_RPS_SCOPE_RA) && n[0] == 'r' && n[1] == 'a')
		return 1;
	if ((scope & HG633_RPS_SCOPE_ATH) && n[0] == 'a' && n[1] == 't' &&
	    n[2] == 'h')
		return 1;
	return 0;
}

/*
 * Placement function for one parameter set.  Modes 1 and 2 are the #45
 * hg633_rx_cpu() unchanged; mode 3 is the map based RPS.
 */
static int hg633_rps_place(const struct hg633_rps_params *p,
			   const struct sk_buff *skb, int local_cpu,
			   struct hg633_rps_hash *h)
{
	const struct net_device *dev = skb->dev;
	int cpu;

	if (!p->mode || !dev)
		return local_cpu;

	if (p->mode == 1 || p->mode == 2) {
		if (local_cpu == 0 || !cpu_online(0))
			return local_cpu;
		if (p->mode == 1) {
			if (!strncmp(dev->name, "eth0.2", 6) &&
			    (!dev->name[6] || dev->name[6] == '.'))
				return 0;
		} else if ((!strncmp(dev->name, "eth", 3) ||
			    !strncmp(dev->name, "wl", 2)) &&
			   hg633_rps_hash_get(skb, h)) {
			return (h->value & 1) ? local_cpu : 0;
		}
		return local_cpu;
	}

	/* mode 3: a netif_rx() issued while this CPU processes a backlog
	 * packet is that packet re-entering (PPP, vendor re-injection), unless
	 * it comes from a hard interrupt that preempted the processing */
	if (__get_cpu_var(hg633_rps_in_backlog) && !in_irq())
		return local_cpu;
#ifdef CONFIG_NET_CLS_ACT
	if (skb->tc_verd & TC_NCLS) {
		/*
		 * IFB ingress reinjection from ifb.c ri_tasklet().  By default it
		 * stays on the CPU running the tasklet, which then carries all
		 * post-shaper work (forwarding, conntrack, NAT, egress) of every
		 * flow, and since the tasklet may run on either CPU over time,
		 * consecutive packets of one flow can land on different backlogs.
		 *
		 * With HG633_RPS_SCOPE_IFB the packet follows the flow map
		 * instead.  The tasklet is a single serialised producer that
		 * emits each flow in its IFB queue order, and a flow always maps
		 * to one backlog, so per-flow order is kept; the reinjected IP
		 * header yields the same hash as the pre-shaper PPPoE frame, so a
		 * flow returns to the CPU that handled it before the shaper.  The
		 * device scope test does not apply: skb->dev is pppoe-wan here.
		 */
		if (!(p->scope & HG633_RPS_SCOPE_IFB))
			return local_cpu;
	} else
#endif
	if (!hg633_rps_dev_in_scope(dev, p->scope))
		return local_cpu;
	if (!hg633_rps_hash_get(skb, h))
		return local_cpu;
	cpu = p->map[(u32)(((u64)h->value * (u32)p->map_len) >> 32)];
	return hg633_rps_cpu_usable(cpu) ? cpu : local_cpu;
}

static void hg633_rps_lock_all(unsigned long *flags)
{
	int cpu;

	local_irq_save(*flags);
	for_each_possible_cpu(cpu)
		spin_lock(&per_cpu(softnet_data, cpu).input_pkt_queue.lock);
}

static void hg633_rps_unlock_all(unsigned long flags)
{
	int cpu;

	for_each_possible_cpu(cpu)
		spin_unlock(&per_cpu(softnet_data, cpu).input_pkt_queue.lock);
	local_irq_restore(flags);
}

/* all queue locks held */
static int hg633_rps_all_drained(const struct hg633_rps_cfg *cfg)
{
	int cpu;

	for_each_possible_cpu(cpu)
		if (cpu_online(cpu) && !cfg->drained[cpu])
			return 0;
	return 1;
}

int hg633_rps_lock_target(struct sk_buff *skb, int this_cpu)
{
	struct hg633_rps_cfg *cfg = ACCESS_ONCE(hg633_rps_active);
	struct hg633_rps_hash h = { 0, 0 };
	struct softnet_data *queue;
	int cpu, old;

	smp_read_barrier_depends();
	cpu = hg633_rps_place(&cfg->cur, skb, this_cpu, &h);
	if (cfg->cur.mode == 3 && cpu == this_cpu &&
	    __get_cpu_var(hg633_rps_in_backlog) && !in_irq())
		__get_cpu_var(hg633_rps_stats).reentry++;
#ifdef CONFIG_NET_CLS_ACT
	if (cfg->cur.mode == 3 && (skb->tc_verd & TC_NCLS)) {
		__get_cpu_var(hg633_rps_stats).ifb++;
		if (cpu != this_cpu)
			__get_cpu_var(hg633_rps_stats).ifb_moved++;
	}
#endif

	if (likely(ACCESS_ONCE(cfg->switched)))
		goto lock;

	/* Drain barrier: a flow that changes CPU keeps the old one until
	 * the old CPU's backlog has emptied after the change was published.
	 */
	old = hg633_rps_place(&cfg->prev, skb, this_cpu, &h);
	if (old == cpu || !hg633_rps_cpu_usable(old))
		goto lock;

	queue = &per_cpu(softnet_data, old);
	spin_lock(&queue->input_pkt_queue.lock);
	if (!cfg->switched) {
		cfg->drained[old] = 0;
		__get_cpu_var(hg633_rps_stats).held++;
		return old;
	}
	spin_unlock(&queue->input_pkt_queue.lock);
lock:
	spin_lock(&per_cpu(softnet_data, cpu).input_pkt_queue.lock);
	return cpu;
}

void hg633_rps_enqueue_done(int cpu, int this_cpu, struct softnet_data *queue)
{
	struct hg633_rps_stat *st = &__get_cpu_var(hg633_rps_stats);
	struct call_single_data *csd;

	st->to_cpu[cpu]++;
	if (!napi_schedule_prep(&queue->backlog))
		return;		/* backlog already scheduled: no IPI needed */
	if (cpu == this_cpu) {
		__napi_schedule(&queue->backlog);
		return;
	}
	/*
	 * We just set NAPI_STATE_SCHED of an idle remote backlog under its
	 * queue lock.  The previous IPI for that CPU must have run (its
	 * __napi_schedule() preceded the backlog run that cleared SCHED), so
	 * the csd is free.  Should it still be queued anyway, that pending
	 * call schedules this backlog by itself, so skip rather than spin
	 * with interrupts off.
	 */
	csd = &per_cpu(hg633_rps_csd, cpu);
	if (unlikely(ACCESS_ONCE(csd->flags) & HG633_CSD_FLAG_LOCK)) {
		st->csd_busy++;
		return;
	}
	st->ipi++;
	__smp_call_function_single(cpu, csd, 0);
}

void hg633_rps_enqueue_drop(int cpu, int this_cpu)
{
	__get_cpu_var(hg633_rps_stats).dropped[cpu]++;
}

void hg633_rps_backlog_enter(void)
{
	__get_cpu_var(hg633_rps_in_backlog) = 1;
}

void hg633_rps_backlog_exit(void)
{
	__get_cpu_var(hg633_rps_in_backlog) = 0;
}

int hg633_rps_backlog_empty(int cpu)
{
	struct hg633_rps_cfg *cfg = ACCESS_ONCE(hg633_rps_active);

	smp_read_barrier_depends();
	if (likely(cfg->switched) || !cfg->phase)
		return 0;
	cfg->drained[cpu] = 1;
	return 1;
}

void hg633_rps_try_complete(void)
{
	struct hg633_rps_cfg *cfg = ACCESS_ONCE(hg633_rps_active);
	unsigned long flags;

	smp_read_barrier_depends();
	if (ACCESS_ONCE(cfg->switched) || !ACCESS_ONCE(cfg->phase))
		return;
	hg633_rps_lock_all(&flags);
	if (!cfg->switched && cfg->phase && !cfg->superseded &&
	    hg633_rps_all_drained(cfg))
		cfg->switched = 1;
	hg633_rps_unlock_all(flags);
}

/* mutex held */
static void hg633_rps_build(struct hg633_rps_params *p, int mode, int scope,
			    const int *umap)
{
	int i;

	memset(p, 0, sizeof(*p));
	p->mode = mode;
	p->scope = scope;
	for (i = 0; i < HG633_RPS_MAP_MAX; i++)
		if (umap[i] >= 0)
			p->map[p->map_len++] = umap[i];
}

/*
 * mutex held.  Publishes a new placement behind a drain barrier and
 * returns without forcing it: until every backlog that may still hold a
 * moving flow's packets has emptied, packets whose CPU would change keep
 * the previous placement, which is always order safe.  The switch then
 * happens in process_backlog() (hg633_rps_try_complete).
 *
 * While a barrier is pending the effective placement is exactly ->prev
 * (flows whose CPU does not change have cur == prev), so a further write
 * chains from ->prev and never needs to wait for the pending one.
 */
static int hg633_rps_apply(int mode, int scope, const int *umap)
{
	struct hg633_rps_cfg *cur = hg633_rps_active;
	struct hg633_rps_cfg *next = (cur == &hg633_rps_cfgs[0]) ?
				     &hg633_rps_cfgs[1] : &hg633_rps_cfgs[0];
	struct hg633_rps_params p;
	unsigned long flags;
	int cpu, i;

	hg633_rps_build(&p, mode, scope, umap);
	if (!p.map_len)
		return -EINVAL;
	if (!memcmp(&p, &cur->cur, sizeof(p)))
		return 0;

	/* @next was last active two writes ago; its readers are gone */
	memset(next, 0, sizeof(*next));
	next->cur = p;
	/* freeze @cur: a pending barrier must not complete after we chose
	 * which placement @next inherits */
	hg633_rps_lock_all(&flags);
	if (cur->switched) {
		next->prev = cur->cur;
	} else {
		cur->superseded = 1;
		next->prev = cur->prev;
	}
	if (!memcmp(&next->cur, &next->prev, sizeof(p)))
		next->phase = next->switched = 1;	/* nothing moves */
	smp_wmb();
	rcu_assign_pointer(hg633_rps_active, next);
	hg633_rps_unlock_all(flags);
	hg633_wan_rx_cpu0 = mode;
	hg633_rps_scope = scope;
	hg633_rps_transitions++;

	/* every netif_rx()/process_backlog() that used @cur ran with irqs
	 * or preemption off; afterwards all producers place with @next */
	synchronize_sched();
	if (next->switched)
		return 0;

	hg633_rps_lock_all(&flags);
	for_each_possible_cpu(cpu) {
		struct softnet_data *sd = &per_cpu(softnet_data, cpu);

		/* idle backlog: everything queued before has been processed */
		next->drained[cpu] = !cpu_online(cpu) ||
			(!sd->input_pkt_queue.qlen &&
			 !test_bit(NAPI_STATE_SCHED, &sd->backlog.state));
	}
	next->phase = 1;
	if (hg633_rps_all_drained(next))
		next->switched = 1;
	hg633_rps_unlock_all(flags);

	/* usually done within a few ms; if not, it completes from the
	 * data path, never by forcing (that could reorder a flow) */
	for (i = 0; i < 20 && !ACCESS_ONCE(next->switched); i++) {
		msleep(5);
		hg633_rps_try_complete();
	}
	if (!ACCESS_ONCE(next->switched))
		hg633_rps_pending_returns++;
	return 0;
}

static int __cpuinit hg633_rps_cpu_callback(struct notifier_block *nb,
					    unsigned long action, void *hcpu)
{
	int cpu = (long)hcpu, i;
	struct call_single_data *csd;

	switch (action & ~CPU_TASKS_FROZEN) {
	case CPU_DOWN_PREPARE:
		/* stop new remote enqueues/IPIs to @cpu, then let the ones
		 * already issued (irq-off sections) finish and be delivered */
		cpu_set(cpu, hg633_rps_dying);
		synchronize_sched();
		csd = &per_cpu(hg633_rps_csd, cpu);
		for (i = 0; i < 100 &&
		     (ACCESS_ONCE(csd->flags) & HG633_CSD_FLAG_LOCK); i++)
			msleep(1);
		break;
	case CPU_DOWN_FAILED:
	case CPU_ONLINE:
		cpu_clear(cpu, hg633_rps_dying);
		break;
	}
	return NOTIFY_OK;
}

static unsigned long hg633_rps_remote_total(void)
{
	unsigned long sum = 0;
	int cpu, t;

	for_each_possible_cpu(cpu)
		for (t = 0; t < NR_CPUS; t++)
			if (t != cpu)
				sum += per_cpu(hg633_rps_stats, cpu).to_cpu[t];
	return sum;
}

static int hg633_rps_seq_show(struct seq_file *seq, void *v)
{
	struct hg633_rps_cfg *cfg;
	int cpu, t, i;

	/* keep the buffer from being recycled by a writer (sched RCU) */
	preempt_disable();
	cfg = ACCESS_ONCE(hg633_rps_active);
	smp_read_barrier_depends();
	seq_printf(seq, "mode %d scope 0x%x map", cfg->cur.mode,
		   cfg->cur.scope);
	for (i = 0; i < cfg->cur.map_len; i++)
		seq_printf(seq, " %d", cfg->cur.map[i]);
	seq_printf(seq, "\nswitched %d prev_mode %d transitions %lu "
		   "pending_returns %lu dying 0x%lx\n",
		   cfg->switched, cfg->prev.mode, hg633_rps_transitions,
		   hg633_rps_pending_returns, cpus_addr(hg633_rps_dying)[0]);
	preempt_enable();
	seq_printf(seq, "cpu  ipi  csd_busy  held  reentry  to_cpu[0..%d]"
		   "  dropped[0..%d]  ifb  ifb_moved\n", NR_CPUS - 1, NR_CPUS - 1);
	for_each_possible_cpu(cpu) {
		struct hg633_rps_stat *st = &per_cpu(hg633_rps_stats, cpu);

		seq_printf(seq, "%d %lu %lu %lu %lu", cpu, st->ipi,
			   st->csd_busy, st->held, st->reentry);
		for (t = 0; t < NR_CPUS; t++)
			seq_printf(seq, " %lu", st->to_cpu[t]);
		for (t = 0; t < NR_CPUS; t++)
			seq_printf(seq, " %lu", st->dropped[t]);
		seq_printf(seq, " %lu %lu\n", st->ifb, st->ifb_moved);
	}
	return 0;
}

static int hg633_rps_seq_open(struct inode *inode, struct file *file)
{
	return single_open(file, hg633_rps_seq_show, NULL);
}

static const struct file_operations hg633_rps_seq_fops = {
	.owner	 = THIS_MODULE,
	.open	 = hg633_rps_seq_open,
	.read	 = seq_read,
	.llseek	 = seq_lseek,
	.release = single_release,
};

static int __init hg633_rps_init(void)
{
	hotcpu_notifier(hg633_rps_cpu_callback, 0);
	if (!proc_net_fops_create(&init_net, "hg633_rps", S_IRUGO,
				  &hg633_rps_seq_fops))
		printk(KERN_WARNING "hg633_rps: /proc/net/hg633_rps failed\n");
	return 0;
}
late_initcall(hg633_rps_init);

#else /* !CONFIG_SMP */

static int hg633_rps_apply(int mode, int scope, const int *umap)
{
	hg633_wan_rx_cpu0 = mode;
	hg633_rps_scope = scope;
	return 0;
}

static unsigned long hg633_rps_remote_total(void)
{
	return 0;
}

#endif /* CONFIG_SMP */

/* ---- sysctl handlers (2.6.30 proc_handler signature) ---- */

static int hg633_rps_zero, hg633_rps_mode_max = HG633_RPS_MODE_MAX;
static int hg633_rps_scope_max = HG633_RPS_SCOPE_ALL;

int hg633_rps_sysctl_mode(struct ctl_table *table, int write,
			  struct file *filp, void __user *buffer,
			  size_t *lenp, loff_t *ppos)
{
	struct ctl_table tmp = *table;
	int val, ret;

	mutex_lock(&hg633_rps_mutex);
	val = hg633_wan_rx_cpu0;
	tmp.data = &val;
	tmp.maxlen = sizeof(int);
	tmp.extra1 = &hg633_rps_zero;
	tmp.extra2 = &hg633_rps_mode_max;
	ret = proc_dointvec_minmax(&tmp, write, filp, buffer, lenp, ppos);
	if (!ret && write)
		ret = hg633_rps_apply(val, hg633_rps_scope, hg633_rps_map);
	mutex_unlock(&hg633_rps_mutex);
	return ret;
}

int hg633_rps_sysctl_scope(struct ctl_table *table, int write,
			   struct file *filp, void __user *buffer,
			   size_t *lenp, loff_t *ppos)
{
	struct ctl_table tmp = *table;
	int val, ret;

	mutex_lock(&hg633_rps_mutex);
	val = hg633_rps_scope;
	tmp.data = &val;
	tmp.maxlen = sizeof(int);
	tmp.extra1 = &hg633_rps_zero;
	tmp.extra2 = &hg633_rps_scope_max;
	ret = proc_dointvec_minmax(&tmp, write, filp, buffer, lenp, ppos);
	if (!ret && write)
		ret = hg633_rps_apply(hg633_wan_rx_cpu0, val, hg633_rps_map);
	mutex_unlock(&hg633_rps_mutex);
	return ret;
}

/* "0 0 1" = two thirds of the flows to CPU0, one third to CPU1 */
int hg633_rps_sysctl_map(struct ctl_table *table, int write,
			 struct file *filp, void __user *buffer,
			 size_t *lenp, loff_t *ppos)
{
	struct ctl_table tmp = *table;
	int val[HG633_RPS_MAP_MAX], i, n = 0, ret;

	mutex_lock(&hg633_rps_mutex);
	if (write)
		for (i = 0; i < HG633_RPS_MAP_MAX; i++)
			val[i] = -1;
	else
		memcpy(val, hg633_rps_map, sizeof(val));
	tmp.data = val;
	tmp.maxlen = sizeof(val);
	ret = proc_dointvec(&tmp, write, filp, buffer, lenp, ppos);
	if (ret || !write)
		goto out;
	for (i = 0; i < HG633_RPS_MAP_MAX; i++) {
		if (val[i] < 0) {
			val[i] = -1;
			continue;
		}
		if (val[i] >= NR_CPUS || !cpu_possible(val[i])) {
			ret = -EINVAL;
			goto out;
		}
		n++;
	}
	if (!n) {
		ret = -EINVAL;
		goto out;
	}
	ret = hg633_rps_apply(hg633_wan_rx_cpu0, hg633_rps_scope, val);
	if (!ret)
		memcpy(hg633_rps_map, val, sizeof(val));
out:
	mutex_unlock(&hg633_rps_mutex);
	return ret;
}

/* compat counter of #45: packets queued to a CPU other than the caller's */
int hg633_rps_sysctl_remote(struct ctl_table *table, int write,
			    struct file *filp, void __user *buffer,
			    size_t *lenp, loff_t *ppos)
{
	struct ctl_table tmp = *table;
	int val;

	if (write)
		return -EPERM;
	val = (int)hg633_rps_remote_total();
	tmp.data = &val;
	tmp.maxlen = sizeof(int);
	return proc_dointvec(&tmp, 0, filp, buffer, lenp, ppos);
}
