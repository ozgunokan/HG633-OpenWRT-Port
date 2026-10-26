"""Ubuntu-only development patch, default off. Does not access the router."""
from pathlib import Path
import difflib
kernel=Path.home()/'hg633-sqm-kernel'
assert kernel.name=='hg633-sqm-kernel'
p=kernel/'net/core/dev.c';old=p.read_text(encoding='latin1');s=old
assert 'hg633_wan_rx_cpu0' not in s,'Already patched; retain the original patch artifact'
marker='int netif_rx(struct sk_buff *skb)\n{'
insert='''/* HG633 directional receive steering: default off; no vendor ABI changes.
 * CPU0 handles WAN protocol work while the Ethernet IRQ stays on CPU1.
 * Stable per-device selection preserves ordering within each WAN device.
 * Only boot CPU0 is a remote target. Secondary CPU hot-unplug uses the
 * existing backlog migration. The queue lock covers producers, consumer,
 * and unregister flushing. This is not a full flow-hashing RPS backport.
 */
int hg633_wan_rx_cpu0;
int hg633_wan_rx_remote_packets;
#ifdef CONFIG_SMP
static void hg633_rx_backlog_ipi(void *unused)
{
    __napi_schedule(&__get_cpu_var(softnet_data).backlog);
}
static struct call_single_data hg633_rx_csd = {
    .func = hg633_rx_backlog_ipi,
};
#endif

'''
assert s.count(marker)==1;s=s.replace(marker,insert+marker,1)
a=s.index(marker);z=s.index('\nint netif_rx_ni(',a);part=s[a:z]
part=part.replace('unsigned long flags;','unsigned long flags;\n\tint cpu;',1)
start=part.index('\tlocal_irq_save(flags);');end=part.index('\n\tkfree_skb(skb);',start)
replacement='''\tlocal_irq_save(flags);
\tcpu = smp_processor_id();
#ifdef CONFIG_SMP
\tif (ACCESS_ONCE(hg633_wan_rx_cpu0) && skb->dev && cpu_online(0) &&
\t    !strncmp(skb->dev->name, "eth0.2", 6) &&
\t    (!skb->dev->name[6] || skb->dev->name[6] == '.'))
\t\tcpu = 0;
#endif
\tqueue = &per_cpu(softnet_data, cpu);
\tspin_lock(&queue->input_pkt_queue.lock);
\tper_cpu(netdev_rx_stat, cpu).total++;
\tif (queue->input_pkt_queue.qlen <= netdev_max_backlog) {
\t\t__skb_queue_tail(&queue->input_pkt_queue, skb);
#ifdef CONFIG_SMP
\t\tif (cpu != smp_processor_id())
\t\t\thg633_wan_rx_remote_packets++;
#endif
\t\tif (napi_schedule_prep(&queue->backlog)) {
#ifdef CONFIG_SMP
\t\t\tif (cpu != smp_processor_id())
\t\t\t\t__smp_call_function_single(cpu, &hg633_rx_csd, 0);
\t\t\telse
#endif
\t\t\t\t__napi_schedule(&queue->backlog);
\t\t}
\t\tspin_unlock(&queue->input_pkt_queue.lock);
\t\tlocal_irq_restore(flags);
\t\treturn NET_RX_SUCCESS;
\t}
\tper_cpu(netdev_rx_stat, cpu).dropped++;
\tspin_unlock(&queue->input_pkt_queue.lock);
\tlocal_irq_restore(flags);
'''
part=part[:start]+replacement+part[end:];s=s[:a]+part+s[z:]
a=s.index('static int process_backlog(');z=s.index('\n/**',a);part=s[a:z]
part=part.replace('\t\tskb = __skb_dequeue','\t\tspin_lock(&queue->input_pkt_queue.lock);\n\t\tskb = __skb_dequeue',1)
part=part.replace('\t\t\t__napi_complete(napi);','\t\t\t__napi_complete(napi);\n\t\t\tspin_unlock(&queue->input_pkt_queue.lock);',1)
part=part.replace('\t\tlocal_irq_enable();\n\n\t\tnetif_receive_skb','\t\tspin_unlock(&queue->input_pkt_queue.lock);\n\t\tlocal_irq_enable();\n\n\t\tnetif_receive_skb',1);s=s[:a]+part+s[z:]
a=s.index('static void flush_backlog(');z=s.index('\nstatic int napi_gro_complete',a);part=s[a:z]
part=part.replace('struct sk_buff *skb, *tmp;','struct sk_buff *skb, *tmp;\n\tunsigned long flags;\n\tspin_lock_irqsave(&queue->input_pkt_queue.lock, flags);',1)
part=part.replace('\n}\n','\n\tspin_unlock_irqrestore(&queue->input_pkt_queue.lock, flags);\n}\n',1);s=s[:a]+part+s[z:]
s=s.replace('while ((skb = __skb_dequeue(&oldsd->input_pkt_queue)))','while ((skb = skb_dequeue(&oldsd->input_pkt_queue)))',1)
p.write_text(s,encoding='latin1');patch=''.join(difflib.unified_diff(old.splitlines(True),s.splitlines(True),fromfile='a/net/core/dev.c',tofile='b/net/core/dev.c'))
p=kernel/'net/core/sysctl_net_core.c';old=p.read_text(encoding='latin1');s=old
prefix='''extern int hg633_wan_rx_cpu0;
extern int hg633_wan_rx_remote_packets;
static int hg633_rx_min, hg633_rx_max = 1;
'''
s=s.replace('static struct ctl_table net_core_table[] = {',prefix+'''static struct ctl_table net_core_table[] = {
    {
        .ctl_name = CTL_UNNUMBERED,
        .procname = "hg633_wan_rx_cpu0",
        .data = &hg633_wan_rx_cpu0,
        .maxlen = sizeof(int),
        .mode = 0644,
        .proc_handler = proc_dointvec_minmax,
        .extra1 = &hg633_rx_min,
        .extra2 = &hg633_rx_max,
    },
    {
        .ctl_name = CTL_UNNUMBERED,
        .procname = "hg633_wan_rx_remote_packets",
        .data = &hg633_wan_rx_remote_packets,
        .maxlen = sizeof(int),
        .mode = 0444,
        .proc_handler = proc_dointvec,
    },''',1)
p.write_text(s,encoding='latin1');patch+=''.join(difflib.unified_diff(old.splitlines(True),s.splitlines(True),fromfile='a/net/core/sysctl_net_core.c',tofile='b/net/core/sysctl_net_core.c'))
out=Path.home()/'hg633-sqm-review/wan-rx-cpu-split.patch';out.write_text(patch,encoding='latin1')
print('WAN_RX_SPLIT_PATCH_PREPARED_DEFAULT_DISABLED')
