#!/usr/bin/env python3
"""Validation of the HG633 IPv6 userspace candidates (run on the Ubuntu VM after the build).

1. ELF/static checks come from meta/manifest.json (written by the build script).
2. qemu-arm parser/config tests: help/version, valid and invalid inputs with exact exit codes.
   No host network state is touched (ip6tables/ip parser errors happen before any kernel call;
   "valid" ip6tables rules stop at the kernel handle as an unprivileged user).
3. Linux 2.6.30 ARM API audit:
   - syscall table of the #50 candidate (arch/arm/kernel/calls.S): which calls are missing;
   - static: libc wrappers linked into each binary that need a missing call;
   - dynamic: system calls actually made in the qemu runs (qemu-arm -strace).
4. ip6tables <-> kernel ABI: struct sizes/offsets compiled for ARM from the iptables-1.4.6
   headers and from the #50 kernel headers; kernel match/target revisions vs userspace.
5. Isolated netns lab (netns-lab.py under `unshare -rn`), HOST kernel, clearly labelled.

Writes meta/validation.json. Usage: test-ipv6-userspace-claude.py [--no-netns]
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

H = Path.home() / 'hg633'
W = H / 'hg633-ipv6-userspace-claude'
K = H / 'hg633-ipv6-kernel'
KIT = Path(__file__).resolve().parent
OUT = W / 'out'
T = W / 'tests'
LOGS = T / 'logs'
LOGS.mkdir(parents=True, exist_ok=True)
CROSS = 'arm-linux-gnueabi-'
os.environ['LC_ALL'] = 'C'
V = {'kernel_tree': str(K), 'results': {}}


def run(args, stdin=None, timeout=30, env=None):
    r = subprocess.run([str(a) for a in args], input=stdin, capture_output=True, text=True, timeout=timeout, env=env)
    return r.returncode, r.stdout, r.stderr


# ------------------------------------------------------------------ 2. parser tests
STRACE = LOGS / 'qemu-strace'
STRACE.mkdir(exist_ok=True)
cases = []


def case(comp, name, binary, argv, exit, contains=(), absent=(), argv0=None, stdin=None, any_exit_but=None,
         files=None):
    tag = '%s-%02d' % (comp, len([c for c in cases if c['component'] == comp]))
    if comp == 'ip6tables':
        # never let ip6tables exec the HOST modprobe (it tries to load ip6_tables on init failure)
        argv = list(argv)
        argv.insert(1 if argv[:1] == ['main'] else 0, '--modprobe=/bin/false')
    pre = ['qemu-arm', '-strace'] + (['-0', argv0] if argv0 else [])
    r = subprocess.run(pre + [str(binary)] + [str(a) for a in argv], input=stdin, capture_output=True, text=True,
                       timeout=30)
    # qemu -strace writes to stderr: split syscall trace lines from program output
    trace = [l for l in r.stderr.splitlines() if re.match(r'^\d+ \w+\(', l) or re.match(r'^ = ', l)]
    err = '\n'.join(l for l in r.stderr.splitlines() if l not in set(trace) and not re.match(r'^\d+ ', l))
    (STRACE / (tag + '.trace')).write_text('\n'.join(trace) + '\n')
    text = r.stdout + '\n' + err
    ok = (r.returncode == exit) if any_exit_but is None else (r.returncode != any_exit_but)
    ok = ok and all(c in text for c in contains) and not any(a in text for a in absent)
    cases.append({'component': comp, 'name': name, 'argv': [argv0 or Path(binary).name] + [str(a) for a in argv],
                  'expected_exit': exit if any_exit_but is None else 'not %d' % any_exit_but,
                  'exit': r.returncode, 'expect_contains': list(contains), 'output_head': text.strip()[:600],
                  'pass': ok, 'id': tag})


Q6 = OUT / 'odhcp6c'
case('odhcp6c', 'help text, exit 1', Q6, ['-h'], 1, ['Usage: odhcp6c', '-P <[pfx/]len>', '-s <script>'])
case('odhcp6c', 'missing interface -> usage, exit 1', Q6, [], 1, ['Usage: odhcp6c'])
case('odhcp6c', 'invalid -N mode -> usage, exit 1', Q6, ['-N', 'bogus', 'eth0'], 1, ['Usage: odhcp6c'])
case('odhcp6c', 'unknown option -> usage, exit 1', Q6, ['-Z', 'eth0'], 1, ['Usage: odhcp6c'])

RD = OUT / 'radvd'
cf = T / 'conf'
cf.mkdir(exist_ok=True)
GOOD = '''interface br-lan {
	AdvSendAdvert on;
	MinRtrAdvInterval 30;
	MaxRtrAdvInterval 100;
	AdvManagedFlag off;
	AdvOtherConfigFlag on;
	prefix 2001:db8:10::/64 { AdvOnLink on; AdvAutonomous on; AdvValidLifetime 7200; AdvPreferredLifetime 3600; };
	route 2001:db8::/32 { AdvRouteLifetime 1800; };
	RDNSS 2001:db8:10::1 { AdvRDNSSLifetime 300; };
};
'''
BAD = {
    'syntax error (missing semicolon)': GOOD.replace('AdvSendAdvert on;', 'AdvSendAdvert on'),
    'unknown keyword': GOOD.replace('AdvManagedFlag off;', 'AdvBogusFlag off;'),
    'preferred lifetime > valid lifetime': GOOD.replace('AdvPreferredLifetime 3600', 'AdvPreferredLifetime 9000'),
    'MinRtrAdvInterval > 0.75 * MaxRtrAdvInterval': GOOD.replace('MinRtrAdvInterval 30', 'MinRtrAdvInterval 90'),
    'prefix length 129': GOOD.replace('2001:db8:10::/64', '2001:db8:10::/129'),
    'invalid IPv6 address': GOOD.replace('2001:db8:10::1 {', '2001:db8:zz::1 {'),
}
(cf / 'radvd-good.conf').write_text(GOOD)
case('radvd', 'version (upstream exits 1 after printing)', RD, ['--version'], 1, ['Version: 2.20'])
case('radvd', 'help lists --configtest', RD, ['--help'], 0, ['--configtest'], any_exit_but=-999)
case('radvd', 'valid config: --configtest exit 0', RD, ['-c', '-m', 'stderr', '-C', cf / 'radvd-good.conf'], 0,
     absent=['error', 'Error'])
for i, (name, text) in enumerate(BAD.items()):
    p = cf / ('radvd-bad-%d.conf' % i)
    p.write_text(text)
    if name.startswith('MinRtrAdvInterval'):
        # upstream: interval/MTU checks (check_iface) run at interface setup, not in --configtest;
        # the runtime rejection is verified in the netns lab
        case('radvd', 'LIMITATION (upstream): --configtest accepts ' + name, RD, ['-c', '-m', 'stderr', '-C', p], 0,
             ['syntax ok'])
    else:
        case('radvd', 'invalid config rejected: ' + name, RD, ['-c', '-m', 'stderr', '-C', p], 1, any_exit_but=0)
case('radvd', 'missing config file rejected', RD, ['-c', '-m', 'stderr', '-C', cf / 'does-not-exist.conf'], 1,
     any_exit_but=0)

I6 = OUT / 'ip6tables-multi'
case('ip6tables', 'version via argv0 ip6tables', I6, ['-V'], 0, ['ip6tables v1.4.6'], argv0='ip6tables')
case('ip6tables', 'multi subcommand form', I6, ['main', '-V'], 0, ['ip6tables v1.4.6'])
EXT = [
    ('tcp', ['-p', 'tcp', '-h'], ['tcp match options', '--dport']),
    ('udp', ['-p', 'udp', '-h'], ['udp match options', '--sport']),
    ('icmp6', ['-p', 'ipv6-icmp', '-h'], ['icmpv6 match options', '--icmpv6-type']),
    ('state', ['-m', 'state', '-h'], ['--state']),
    ('conntrack', ['-m', 'conntrack', '-h'], ['--ctstate']),
    ('hl', ['-m', 'hl', '-h'], ['--hl-eq']),
    ('REJECT', ['-j', 'REJECT', '-h'], ['--reject-with']),
    ('TCPMSS', ['-j', 'TCPMSS', '-h'], ['--set-mss', '--clamp-mss-to-pmtu']),
]
for name, argv, want in EXT:
    case('ip6tables', 'extension linked: ' + name, I6, argv, 0, want, argv0='ip6tables')
case('ip6tables', 'unbuilt extension (limit) is not available', I6, ['-m', 'limit', '-h'], 2,
     ["Couldn't find match `limit'"], argv0='ip6tables')
case('ip6tables', 'LIMITATION (1.4.6): --hl-eq uses atoi(), "abc" is accepted as 0', I6,
     ['-A', 'INPUT', '-m', 'hl', '--hl-eq', 'abc', '-j', 'ACCEPT'], 3, ['you must be root'], argv0='ip6tables')
INVALID = [
    ('hl without value', ['-A', 'INPUT', '-m', 'hl', '-j', 'ACCEPT']),
    ('prefix length 129', ['-A', 'INPUT', '-s', '2001:db8::/129', '-j', 'ACCEPT']),
    ('unknown icmpv6 type', ['-A', 'INPUT', '-p', 'ipv6-icmp', '--icmpv6-type', 'no-such-type', '-j', 'ACCEPT']),
    ('port out of range', ['-A', 'INPUT', '-p', 'tcp', '--dport', '70000', '-j', 'ACCEPT']),
    ('unknown reject type', ['-A', 'INPUT', '-p', 'tcp', '-j', 'REJECT', '--reject-with', 'icmp-bogus']),
    ('unknown ctstate', ['-A', 'INPUT', '-m', 'conntrack', '--ctstate', 'BOGUS', '-j', 'ACCEPT']),
    ('TCPMSS without option', ['-A', 'FORWARD', '-p', 'tcp', '--tcp-flags', 'SYN,RST', 'SYN', '-j', 'TCPMSS']),
    ('--dport without -p tcp', ['-A', 'INPUT', '--dport', '22', '-j', 'ACCEPT']),
]
for name, argv in INVALID:
    case('ip6tables', 'invalid rule rejected by parser (exit 2): ' + name, I6, argv, 2, argv0='ip6tables')
VALID = [
    ('interface + prefix + tcp + conntrack', ['-A', 'INPUT', '-i', 'ppp0', '-s', '2001:db8::/32', '-p', 'tcp',
                                              '--dport', '22', '-m', 'conntrack', '--ctstate', 'NEW', '-j', 'ACCEPT']),
    ('forward + state', ['-A', 'FORWARD', '-i', 'br-lan', '-o', 'ppp0', '-s', '2001:db8:1::/64', '-m', 'state',
                         '--state', 'ESTABLISHED,RELATED', '-j', 'ACCEPT']),
    ('icmpv6 NS + hop limit 255', ['-A', 'INPUT', '-p', 'ipv6-icmp', '--icmpv6-type', 'neighbour-solicitation', '-m',
                                   'hl', '--hl-eq', '255', '-j', 'ACCEPT']),
    ('dhcpv6 client udp to fe80::/10', ['-A', 'INPUT', '-p', 'udp', '-d', 'fe80::/10', '--dport', '546', '-j',
                                        'ACCEPT']),
    ('TCPMSS clamp', ['-t', 'mangle', '-A', 'FORWARD', '-p', 'tcp', '--tcp-flags', 'SYN,RST', 'SYN', '-j', 'TCPMSS',
                      '--clamp-mss-to-pmtu']),
    ('REJECT tcp-reset', ['-A', 'INPUT', '-p', 'tcp', '-j', 'REJECT', '--reject-with', 'tcp-reset']),
    ('policy', ['-P', 'FORWARD', 'DROP']),
    ('user chain', ['-N', 'wan6_in']),
]
for name, argv in VALID:
    case('ip6tables', 'valid rule passes parser, stops at kernel handle (unprivileged): ' + name, I6, argv, 3,
         ['Permission denied (you must be root)'], argv0='ip6tables')
case('ip6tables', 'ip6tables-save dispatch (unprivileged: stops at table init)', I6, ['-t', 'filter'], 1,
     [], argv0='ip6tables-save', any_exit_but=0)
case('ip6tables', 'ip6tables-restore dispatch: usage (exit 1)', I6, ['-h'], 1, ['Usage: ip6tables-restore'],
     argv0='ip6tables-restore')
case('ip6tables', 'ip6tables-restore --test stops at table init when unprivileged', I6, ['--test'], 2,
     ["unable to initialize table 'filter'"], argv0='ip6tables-restore',
     stdin='*filter\n:INPUT ACCEPT [0:0]\n-A INPUT -p ipv6-icmp -j ACCEPT\nCOMMIT\n')

IP = OUT / 'ip'
case('ip', 'version', IP, ['-V'], 0, ['iproute2-ss'])
case('ip', 'invalid prefix length rejected', IP, ['-6', 'addr', 'add', '2001:db8::1/129', 'dev', 'lo'], 1,
     ['an inet prefix is expected'])
case('ip', 'invalid route destination rejected', IP, ['-6', 'route', 'add', 'not-an-address', 'dev', 'lo'], 1,
     any_exit_but=0)
case('ip', 'invalid lifetime rejected', IP, ['-6', 'addr', 'add', '2001:db8::1/64', 'dev', 'lo', 'valid_lft',
                                             'abc'], 1, any_exit_but=0)
case('ip', 'route help lists table/metric', IP, ['-6', 'route', 'help'], 255, ['table', 'metric'])
V['results']['parser_tests'] = cases

# ------------------------------------------------------------------ 3. 2.6.30 syscall audit
calls = (K / 'arch/arm/kernel/calls.S').read_text()
entries = re.findall(r'CALL\(([^)]+)\)', calls.split('#ifndef syscalls_counted')[0])
entries = [e.split(',')[0].replace('ABI(', '').replace('OBSOLETE(', '').strip() for e in entries]
nr_names = {}
for line in open('/usr/arm-linux-gnueabi/include/asm/unistd-eabi.h'):
    m = re.match(r'#define __NR_(\w+)\s+\(__NR_SYSCALL_BASE \+ (\d+)\)|#define __NR_(\w+)\s+(\d+)', line)
    if m:
        name, num = (m.group(1), m.group(2)) if m.group(1) else (m.group(3), m.group(4))
        nr_names[name] = int(num)
missing_2630 = sorted(n for n, i in nr_names.items() if i >= len(entries) or entries[i] == 'sys_ni_syscall')
V['results']['linux_2_6_30_arm_syscalls'] = {'table_entries': len(entries),
                                             'missing_relevant': [n for n in missing_2630 if n in (
                                                 'ppoll', 'pselect6', 'epoll_pwait', 'accept4', 'recvmmsg',
                                                 'sendmmsg', 'prlimit64', 'getrandom', 'clock_gettime64',
                                                 'ppoll_time64', 'pselect6_time64', 'statx', 'renameat2',
                                                 'memfd_create', 'copy_file_range', 'rt_tgsigqueueinfo')]}
WRAPPERS = {'ppoll': 'ppoll', 'pselect': 'pselect6', 'epoll_pwait': 'epoll_pwait', 'accept4': 'accept4',
            'recvmmsg': 'recvmmsg', 'sendmmsg': 'sendmmsg', 'prlimit': 'prlimit64', 'getrandom': 'getrandom',
            'statx': 'statx', 'renameat2': 'renameat2', 'memfd_create': 'memfd_create',
            'copy_file_range': 'copy_file_range'}
static = {}
for b in sorted(OUT.glob('*.debug')):
    _, nm, _ = run([CROSS + 'nm', b])
    syms = {l.split()[-1] for l in nm.splitlines() if re.search(r' [TtWw] ', l)}
    hits = {w: WRAPPERS[w] for w in WRAPPERS if w in syms and WRAPPERS[w] in missing_2630}
    static[b.name[:-6]] = {'linked_wrappers_needing_missing_syscall': hits,
                           'hg633_ppoll_compat_linked': b'hg633-ppoll-compat-1' in b.read_bytes()}
V['results']['static_wrapper_audit'] = static
V['results']['_static_note'] = ('musl 1.1.24 accept4/pipe2/dup3 have ENOSYS/EINVAL fallbacks; poll() uses SYS_poll '
                                'and select() SYS__newselect on ARM, both present in 2.6.30. musl 1.1.24 has no '
                                'time64 syscalls (introduced in musl 1.2).')

# ------------------------------------------------------------------ qemu ppoll signal-mask probe
# Explains a host-test artefact: qemu-arm 6.2 returns EINTR from ppoll() but leaves the signal
# pending-and-blocked in the guest, so a ppoll()-based loop (radvd on a NEW kernel) misses SIGTERM
# under emulation. The HG633 2.6.30 path is the poll() fallback, tested separately.
pp = T / 'qemu-ppoll-probe'
pp.mkdir(exist_ok=True)
(pp / 'pp.c').write_text(r'''#define _GNU_SOURCE
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
static volatile sig_atomic_t got;
static void h(int s){(void)s;got=1;}
int main(void){sigset_t b,e;sigemptyset(&b);sigaddset(&b,SIGTERM);sigprocmask(SIG_BLOCK,&b,0);
struct sigaction sa;memset(&sa,0,sizeof sa);sa.sa_handler=h;sigaction(SIGTERM,&sa,0);sigemptyset(&e);
struct timespec ts={6,0};int r=ppoll(0,0,&ts,&e);printf("ppoll=%d errno=%d handler_ran=%d\n",r,errno,(int)got);
return 0;}
''')
probe_res = {}
if run([str(H / 'hg633-sqm-review/musl/bin/musl-gcc'), '-static', '-O2', pp / 'pp.c', '-o', pp / 'pp-arm'])[0] == 0 \
        and run(['gcc', '-O2', pp / 'pp.c', '-o', pp / 'pp-host'])[0] == 0:
    for label, cmd in (('native_x86_64_glibc', [str(pp / 'pp-host')]), ('qemu_arm_musl', ['qemu-arm', str(pp / 'pp-arm')])):
        pr = subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True)
        import time as _t
        _t.sleep(1)
        pr.send_signal(15)
        probe_res[label] = pr.communicate(timeout=10)[0].strip()
V['results']['qemu_ppoll_probe'] = probe_res
QEMU_PPOLL_BUG = 'handler_ran=0' in probe_res.get('qemu_arm_musl', '') and 'handler_ran=1' in \
    probe_res.get('native_x86_64_glibc', '')

# ------------------------------------------------------------------ 5. netns lab (host kernel)
if '--no-netns' not in sys.argv:
    r = subprocess.run(['unshare', '-rn', 'python3', '-I', str(KIT / 'netns-lab.py'), str(W), str(KIT)],
                       capture_output=True, text=True, timeout=240)
    (LOGS / 'netns-lab.stdout').write_text(r.stdout + '\n' + r.stderr)
    nr = T / 'netns/netns-results.json'
    V['results']['netns_lab'] = json.loads(nr.read_text()) if nr.exists() and r.returncode == 0 else \
        {'error': (r.stdout + r.stderr)[-3000:], 'exit': r.returncode}
    for f in sorted((T / 'netns').glob('*.log')):
        if f.name.startswith(('odhcp6c', 'radvd')):
            tr = [l for l in f.read_text(errors='replace').splitlines() if re.match(r'^\d+ \w+\(', l)]
            (STRACE / ('netns-' + f.stem + '.trace')).write_text('\n'.join(tr) + '\n')

# dynamic syscalls seen in all qemu traces
seen = {}
for f in sorted(STRACE.glob('*.trace')):
    comp = f.stem.split('-')[0] if not f.stem.startswith('netns-') else f.stem.split('-')[1]
    for l in f.read_text(errors='replace').splitlines():
        m = re.match(r'^\d+ (\w+)\(', l)
        if m:
            seen.setdefault(comp, set()).add(m.group(1))
dyn = {}
for comp, names in seen.items():
    miss = sorted(n for n in names if n in missing_2630)
    unknown = sorted(n for n in names if n not in nr_names and not n.startswith('Unknown'))
    dyn[comp] = {'syscalls_seen': sorted(names), 'missing_on_2_6_30': miss, 'not_in_arm_unistd': unknown}
V['results']['dynamic_syscall_audit'] = dyn

# ------------------------------------------------------------------ 4. ip6tables ABI
probe = r'''
#include <stddef.h>
#include <linux/types.h>
#include <linux/netfilter/x_tables.h>
#include <linux/netfilter_ipv6/ip6_tables.h>
#include <linux/netfilter/xt_tcpudp.h>
#include <linux/netfilter/xt_state.h>
#include <linux/netfilter/xt_conntrack.h>
#include <linux/netfilter/xt_TCPMSS.h>
#include <linux/netfilter_ipv6/ip6t_hl.h>
#include <linux/netfilter_ipv6/ip6t_REJECT.h>
#define S(t) sizeof(struct t)
#define O(t,f) offsetof(struct t,f)
const unsigned int abi[] __attribute__((used,section(".abi"))) = {
 S(ip6t_ip6), S(ip6t_entry), O(ip6t_entry,ipv6), O(ip6t_entry,nfcache), O(ip6t_entry,target_offset),
 O(ip6t_entry,next_offset), O(ip6t_entry,comefrom), O(ip6t_entry,counters), O(ip6t_entry,elems),
 S(ip6t_getinfo), S(ip6t_replace), O(ip6t_replace,counters), O(ip6t_replace,entries), S(ip6t_get_entries),
 S(xt_entry_match), S(xt_entry_target), S(xt_counters), S(xt_counters_info), S(ip6t_icmp), S(xt_tcp), S(xt_udp),
 S(xt_state_info), S(xt_conntrack_mtinfo1), S(ip6t_hl_info), S(ip6t_reject_info), S(xt_tcpmss_info),
 S(xt_standard_target)};
'''
NAMES = ['ip6t_ip6', 'ip6t_entry', 'ip6t_entry.ipv6', 'ip6t_entry.nfcache', 'ip6t_entry.target_offset',
         'ip6t_entry.next_offset', 'ip6t_entry.comefrom', 'ip6t_entry.counters', 'ip6t_entry.elems',
         'ip6t_getinfo', 'ip6t_replace', 'ip6t_replace.counters', 'ip6t_replace.entries', 'ip6t_get_entries',
         'xt_entry_match', 'xt_entry_target', 'xt_counters', 'xt_counters_info', 'ip6t_icmp', 'xt_tcp', 'xt_udp',
         'xt_state_info', 'xt_conntrack_mtinfo1', 'ip6t_hl_info', 'ip6t_reject_info', 'xt_tcpmss_info',
         'xt_standard_target']
PRE = {'iptables-1.4.6': '#include <limits.h>\n#include <sys/types.h>\n#include <sys/socket.h>\n'
                         '#include <netinet/in.h>\n#include <net/if.h>\n',
       'kernel-#50': '#include <limits.h>\n#include <sys/types.h>\n#include <sys/socket.h>\n'
                     '#include <linux/in.h>\n#include <linux/in6.h>\n#include <linux/if.h>\n'}
abi = {}
for label, incs in (('iptables-1.4.6', ['-I', W / 'build/iptables-1.4.6/include', '-isystem', W / 'uapi']),
                    ('kernel-#50', ['-I', K / 'include', '-I', K / 'arch/arm/include'])):
    o = T / ('abi-' + label.replace('#', '') + '.o')
    src = T / ('abi-probe-' + label.replace('#', '') + '.c')
    src.write_text(PRE[label] + probe)
    rc, so, se = run([CROSS + 'gcc', '-D__KERNEL_STRICT_NAMES', '-c', *incs, src, '-o', o])
    if rc:
        abi[label] = {'compile_error': se[-1500:]}
        continue
    raw = T / (o.stem + '.bin')
    run([CROSS + 'objcopy', '-O', 'binary', '--only-section=.abi', o, raw])
    import struct
    vals = struct.unpack('<%dI' % len(NAMES), raw.read_bytes())
    abi[label] = dict(zip(NAMES, vals))
if all('compile_error' not in v for v in abi.values()):
    diff = {k: (abi['iptables-1.4.6'][k], abi['kernel-#50'][k]) for k in NAMES
            if abi['iptables-1.4.6'][k] != abi['kernel-#50'][k]}
    abi['differences'] = diff
    abi['identical'] = not diff
V['results']['ip6tables_kernel_abi'] = abi

# kernel registrations (name, revision, family) for what ip6tables uses
reg = {}
for f, pat in (('net/netfilter/xt_conntrack.c', 'conntrack'), ('net/netfilter/xt_state.c', 'state'),
               ('net/netfilter/xt_hl.c', 'hl'), ('net/netfilter/xt_tcpudp.c', 'tcp|udp'),
               ('net/ipv6/netfilter/ip6t_REJECT.c', 'REJECT'), ('net/ipv6/netfilter/ip6_tables.c', 'icmp6|ERROR'),
               ('net/netfilter/xt_tcpmss_j.c', 'TCPMSS')):
    p = K / f
    reg[f] = p.read_text(errors='replace') if p.exists() else None
regs = {}
for f, txt in reg.items():
    if txt is None:
        regs[f] = 'file not present'
        continue
    blocks = re.findall(r'\{[^{}]*?\.name\s*=\s*"([^"]+)"[^{}]*?\}', txt, re.S)
    out = []
    for blk in re.findall(r'\{([^{}]*?\.name\s*=\s*"[^"]+"[^{}]*?)\}', txt, re.S):
        nm = re.search(r'\.name\s*=\s*"([^"]+)"', blk).group(1)
        rv = re.search(r'\.revision\s*=\s*(\d+)', blk)
        fam = re.search(r'\.family\s*=\s*(\w+)', blk)
        out.append({'name': nm, 'revision': int(rv.group(1)) if rv else 0, 'family': fam.group(1) if fam else None})
    regs[f] = out
mods = (K / 'modules.order').read_text().split()
regs['_built_modules'] = [m for m in mods if 'netfilter' in m]
rc, cfg, _ = run(['grep', '-E', 'CONFIG_(NETFILTER_XT|IP6_NF|NF_CONNTRACK)[A-Z0-9_]*=', K / '.config'])
regs['_kernel_config'] = cfg.split()
V['results']['kernel_xtables_registrations'] = regs
ue = {}
for e in ('libxt_conntrack.c', 'libxt_state.c', 'libip6t_hl.c', 'libxt_tcp.c', 'libxt_udp.c', 'libip6t_REJECT.c',
          'libip6t_icmp6.c', 'libxt_TCPMSS.c'):
    txt = (W / 'src/iptables-1.4.6/extensions' / e).read_text(errors='replace')
    ue[e] = [{'name': n, 'revision': int(r) if r else 0, 'family': f} for n, r, f in
             re.findall(r'\.name\s*=\s*"([^"]+)"(?:[^{}]*?\.revision\s*=\s*(\d+))?(?:[^{}]*?\.family\s*=\s*(\w+))?',
                        txt, re.S)]
V['results']['userspace_extension_registrations'] = ue

# ------------------------------------------------------------------ summary
man = json.loads((W / 'meta/manifest.json').read_text())
V['results']['elf'] = {k: {x: v[x] for x in ('static_arm_eabi_ok', 'file', 'arm_attributes')} for k, v in man.items()}
summary = {
    'parser_tests': '%d/%d pass' % (sum(c['pass'] for c in cases), len(cases)),
    'parser_failures': [c['id'] + ': ' + c['name'] for c in cases if not c['pass']],
    'elf_static_ok': all(v['static_arm_eabi_ok'] for v in man.values()),
    'ip6tables_abi_identical': abi.get('identical'),
    'static_missing_syscall_wrappers': {k: v['linked_wrappers_needing_missing_syscall'] for k, v in static.items()
                                        if v['linked_wrappers_needing_missing_syscall']},
    'dynamic_missing_syscalls': {k: v['missing_on_2_6_30'] for k, v in dyn.items() if v['missing_on_2_6_30']},
}
nl = V['results'].get('netns_lab', {})
if 'checks' in nl:
    summary['netns_lab'] = '%d/%d pass (host kernel %s)' % (sum(c['pass'] for c in nl['checks']),
                                                           len(nl['checks']), nl.get('host_kernel'))
    summary['netns_failures'] = [c['name'] for c in nl['checks'] if not c['pass']]
    summary['netns_failures_explained_by_qemu_ppoll_probe'] = QEMU_PPOLL_BUG and all(
        'real ppoll' in n for n in summary['netns_failures'])
else:
    summary['netns_lab'] = nl.get('error', 'not run')
V['summary'] = summary
report_path=Path(os.environ.get('HG633_IPV6_VALIDATION_REPORT',str(W/'meta/validation.json')))
report_path.write_text(json.dumps(V, indent=1, default=list) + '\n')
print(json.dumps(summary, indent=1))

# Reports keep known emulator failures explicit; unexpected failures must fail CI.
failed=bool(summary['parser_failures']) or not summary['elf_static_ok'] or not summary['ip6tables_abi_identical']
for name,wrappers in summary['static_missing_syscall_wrappers'].items():
 if not(name in ('radvd','radvdump') and set(wrappers)<={'ppoll'} and static[name].get('hg633_ppoll_compat_linked')):failed=True
for name,calls in summary['dynamic_missing_syscalls'].items():
 if not(name in ('radvd','radvdump') and set(calls)<={'ppoll'} and static[name].get('hg633_ppoll_compat_linked')):failed=True
if '--no-netns' not in sys.argv:
 if 'checks' not in nl:failed=True
 else:
  known={'radvd: exits on SIGTERM (real ppoll path under qemu; see qemu_ppoll_probe)','radvd: final RA on shutdown carries router lifetime 0 (real ppoll path under qemu)'}
  if any(not c['pass'] and not(QEMU_PPOLL_BUG and c['name'] in known) for c in nl['checks']):failed=True
if failed:sys.exit('Unexpected IPv6 userspace validation failure; inspect the report')
