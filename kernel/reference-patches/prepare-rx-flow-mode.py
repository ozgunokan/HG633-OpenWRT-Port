"""Add ABI-preserving flow-hash mode to the isolated directional prototype."""
from pathlib import Path
import difflib
base=Path(__file__).resolve().parent;kernel=Path.home()/'hg633-sqm-kernel'
header=(base/'hg633-rx-flow.h').read_bytes();(kernel/'net/core/hg633-rx-flow.h').write_bytes(header)
p=kernel/'net/core/dev.c';old=p.read_text(encoding='latin1');s=old
assert 'static int hg633_packet_copy' not in s,'Flow mode already applied'
marker='static void hg633_rx_backlog_ipi(void *unused)'
helper='''#include "hg633-rx-flow.h"
static int hg633_packet_copy(const void *packet, unsigned offset,
                             void *out, unsigned length)
{
    const void *p = skb_header_pointer(packet, offset, length, out);
    if (!p) return 0;
    if (p != out) memcpy(out, p, length);
    return 1;
}
static int hg633_rx_cpu(const struct sk_buff *skb, int local_cpu)
{
    unsigned hash;
    int mode = ACCESS_ONCE(hg633_wan_rx_cpu0);
    if (!mode || !skb->dev || local_cpu == 0 || !cpu_online(0)) return local_cpu;
    if (mode == 1) {
        if (!strncmp(skb->dev->name, "eth0.2", 6) &&
            (!skb->dev->name[6] || skb->dev->name[6] == '.')) return 0;
    } else if (mode == 2 &&
               (!strncmp(skb->dev->name, "eth", 3) ||
                !strncmp(skb->dev->name, "wl", 2)) &&
               hg633_rx_flow_hash(skb, ntohs(skb->protocol), hg633_packet_copy, &hash)) {
        /* The IRQ CPU retains half the flows; the other half go to boot CPU0.
         * No skb or net_device fields are added, preserving stock blob ABI.
         * Reinjects on PPP/IFB are excluded to avoid steering a packet twice.
         */
        return (hash & 1) ? local_cpu : 0;
    }
    return local_cpu;
}
'''
assert s.count(marker)==1;s=s.replace(marker,helper+marker,1)
oldselect='''\tif (ACCESS_ONCE(hg633_wan_rx_cpu0) && skb->dev && cpu_online(0) &&
\t    !strncmp(skb->dev->name, "eth0.2", 6) &&
\t    (!skb->dev->name[6] || skb->dev->name[6] == '.'))
\t\tcpu = 0;'''
assert s.count(oldselect)==1;s=s.replace(oldselect,'\tcpu = hg633_rx_cpu(skb, cpu);',1)
p.write_text(s,encoding='latin1');patch=''.join(difflib.unified_diff(old.splitlines(True),s.splitlines(True),fromfile='a/net/core/dev.c',tofile='b/net/core/dev.c'))
p=kernel/'net/core/sysctl_net_core.c';old=p.read_text(encoding='latin1');s=old.replace('static int hg633_rx_min, hg633_rx_max = 1;','static int hg633_rx_min, hg633_rx_max = 2;')
assert s!=old;p.write_text(s,encoding='latin1');patch+=''.join(difflib.unified_diff(old.splitlines(True),s.splitlines(True),fromfile='a/net/core/sysctl_net_core.c',tofile='b/net/core/sysctl_net_core.c'))
(base/'wan-rx-flow-hash.patch').write_text(patch,encoding='latin1')
print('RX_FLOW_HASH_MODE_PREPARED_DEFAULT_OFF')
