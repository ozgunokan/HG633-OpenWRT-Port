#!/usr/bin/env python3
"""ABI layout audit v2 (baseline #49 vs IPv6 candidate), run on the Ubuntu VM.

Same method as work/audit-ipv6-layout.py (probe compiled with each tree's exact
kernel/.fork.o.cmd flags, dependency-output flags removed, baseline read-only),
extended with the structures IPv6 is known to reshape in 2.6.30:

  struct net        netns_ipv6 sits between ipv4 and xt/ct/xfrm/gen
  inet_connection_sock / tcp_sock / udp_sock / raw_sock (embed inet_sock)
  ipv6_devconf / inet6_dev (new users), sock base fields

Result: ~/hg633/hg633-ipv6-review/abi-layout-v2.json
Exit status 1 only for changes in packet/netdev/sock-base/conntrack layouts
("critical"); expected IPv6 reshapes are listed separately for vendor review.
"""
from pathlib import Path
import subprocess, shlex, json, struct, sys

h = Path.home() / 'hg633'
s = h / 'hg633-ipv6-review'
s.mkdir(exist_ok=True)
fields = {
    'sk_buff': ['next', 'prev', 'sk', 'tstamp', 'dev', 'dst', 'sp', 'cb', 'hi_cb', 'lanindev', 'len',
                'data_len', 'mac_len', 'hdr_len', 'csum', 'priority', 'protocol', 'destructor', 'nfct',
                'nfct_reasm', 'iif', 'queue_mapping', 'tc_index', 'accelmark', 'mark', 'vlan_tci',
                'transport_header', 'network_header', 'mac_header', 'tail', 'end', 'head', 'data',
                'truesize', 'users'],
    'net_device': ['name', 'ifindex', 'flags', 'mtu', 'hard_header_len', 'dev_addr', 'addr_len',
                   'ip_ptr', 'ip6_ptr'],
    'sock': ['sk_prot', 'sk_rcvbuf', 'sk_sndbuf', 'sk_receive_queue', 'sk_write_queue', 'sk_mark'],
    'nf_conn': ['tuplehash', 'status', 'timeout', 'master', 'mark', 'ext'],
    'inet_sock': ['daddr', 'rcv_saddr', 'dport', 'num', 'saddr'],
    'inet_request_sock': ['loc_port', 'loc_addr', 'rmt_addr', 'rmt_port'],
    'net': ['count', 'list', 'proc_net', 'loopback_dev', 'dev_base_head', 'dev_name_head',
            'dev_index_head', 'rtnl', 'core', 'mib', 'ipv4', 'xt', 'ct', 'gen'],
    'inet_connection_sock': ['icsk_inet', 'icsk_accept_queue', 'icsk_bind_hash', 'icsk_ca_ops'],
    'tcp_sock': ['inet_conn', 'tcp_header_len', 'rcv_nxt', 'snd_una'],
    'udp_sock': ['inet', 'pending'],
}
includes = ['linux/module.h', 'linux/netdevice.h', 'linux/skbuff.h', 'net/sock.h', 'net/inet_sock.h',
            'net/netfilter/nf_conntrack.h', 'net/net_namespace.h', 'net/inet_connection_sock.h',
            'linux/tcp.h', 'linux/udp.h']
# fields whose shift is the expected consequence of CONFIG_IPV6
# (vanilla 2.6.30 ARMv7 SMP measurement: net 744->956 bytes; netns_mib gains the
#  IPv6 MIB pointers, so net.ipv4 moves 180->224 and xt/ct/gen move by 212)
EXPECTED_PREFIX = ('inet_sock.', 'inet_request_sock.', 'inet_connection_sock.', 'tcp_sock.', 'udp_sock.',
                   'net.ipv4', 'net.xt', 'net.ct', 'net.gen', 'net.sizeof')
names, values = [], []
for t, fs in fields.items():
    names.append(t + '.sizeof')
    values.append('sizeof(struct ' + t + ')')
    for f in fs:
        names.append(t + '.' + f)
        values.append('offsetof(struct ' + t + ',' + f + ')')
code = ('\n'.join('#include <' + x + '>' for x in includes) +
        '\nconst unsigned int ipv6_layout[] __attribute__((used,section(".layout")))={' +
        ','.join(values) + '};\n')
source = s / 'abi-layout-v2.c'
source.write_text(code)
result = {}
for label, root in [('baseline', h / 'hg633-maintenance-kernel'), ('ipv6', h / 'hg633-ipv6-kernel')]:
    cmd = (root / 'kernel/.fork.o.cmd').read_text().split(':=', 1)[1].splitlines()[0]
    args = shlex.split(cmd)
    args = [x.replace('/home/dragon/hg633-maintenance-kernel', str(h / 'hg633-maintenance-kernel')) for x in args]
    args = args[:args.index('-c')]
    args = [x for x in args if not x.startswith('-Wp,-MD,')]
    obj = s / (label + '-layout-v2.o')
    r = subprocess.run(args + ['-c', '-o', str(obj), str(source)], cwd=root, capture_output=True, text=True)
    if r.returncode:
        sys.stderr.write(r.stderr[-4000:])
        sys.exit('probe compile failed for ' + label + ' (a listed field may not exist in this tree)')
    raw = s / (label + '-layout-v2.bin')
    subprocess.run(['arm-linux-gnueabi-objcopy', '--dump-section', '.layout=' + str(raw), str(obj)], check=True)
    data = raw.read_bytes()
    assert len(data) == 4 * len(names)
    result[label] = dict(zip(names, struct.unpack('<' + 'I' * len(names), data)))
changed = {k: {'baseline': result['baseline'][k], 'IPv6': result['ipv6'][k]}
           for k in names if result['baseline'][k] != result['ipv6'][k]}
expected = {k: v for k, v in changed.items() if k.startswith(EXPECTED_PREFIX)}
critical = {k: v for k, v in changed.items() if k not in expected}
report = {'layouts': result, 'differences': changed, 'expected_ipv6_reshapes': expected,
          'critical_packet_netdev_sock_conntrack_layout_changes': critical,
          'note': ('Vendor stock firmware was built with CONFIG_IPV6=y, so vendor blobs were compiled '
                   'against the IPv6-on layout; compare expected reshapes against the stock layout too.'),
          'baseline_compiled_read_only': True, 'hardware_vendor_module_validation': False}
(s / 'abi-layout-v2.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps({'layout_fields': len(names), 'expected_ipv6_reshapes': expected, 'critical_changes': critical},
                 indent=1), flush=True)
sys.exit(1 if critical else 0)
