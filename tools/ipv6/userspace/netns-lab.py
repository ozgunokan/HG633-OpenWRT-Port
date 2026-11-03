#!/usr/bin/env python3
"""Isolated network-namespace lab for the HG633 IPv6 userspace candidates (HOST-KERNEL TEST).

Run ONLY as:  unshare -rn python3 netns-lab.py <workdir> <kitdir>
`unshare -rn` gives a new user + network namespace; inside it only `lo` exists, and nothing
done here (veth/dummy links, addresses, routes, sysctls) is visible to the host. The ARM
binaries run under qemu-arm user emulation, so every system call is executed by the Ubuntu
host kernel (6.8), NOT by the HG633 Linux 2.6.30 kernel. Results prove parser/protocol/format
behaviour of these builds, not HG633 hardware behaviour.

Topology:  [radvd + dhcpv6-lab-server] v0 <--veth--> v1 [odhcp6c, radvdump]
           dummy0: ARM `ip` address/route tests
"""
import json
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

W, KIT = Path(sys.argv[1]), Path(sys.argv[2])
OUT = W / 'tests/netns'
OUT.mkdir(parents=True, exist_ok=True)
BIN = W / 'out'
TBIN = W / 'tests'
HOSTIP = '/usr/sbin/ip' if os.path.exists('/usr/sbin/ip') else '/sbin/ip'
R = {'kind': 'host-kernel network-namespace test under qemu-arm (NOT HG633 Linux 2.6.30 hardware)',
     'host_kernel': os.uname().release, 'checks': []}


def check(name, ok, **detail):
    R['checks'].append({'name': name, 'pass': bool(ok), **detail})
    return ok


def run(args, timeout=20, **kw):
    r = subprocess.run([str(a) for a in args], capture_output=True, text=True, timeout=timeout, **kw)
    return r.returncode, r.stdout, r.stderr


def q(binary, *args, strace=None):
    pre = ['qemu-arm'] + (['-strace'] if strace else [])
    return pre + [str(binary)] + [str(a) for a in args]


def sysctl(path, val):
    with open('/proc/sys/' + path, 'w') as f:
        f.write(str(val))


def cpu_seconds(pid):
    f = open('/proc/%d/stat' % pid).read().rsplit(')', 1)[1].split()
    return (int(f[11]) + int(f[12])) / os.sysconf('SC_CLK_TCK')


def stop(p, sig=signal.SIGTERM, wait=5.0):
    t0 = time.time()
    p.send_signal(sig)
    try:
        p.wait(wait)
        return round(time.time() - t0, 2), p.returncode
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        return None, p.returncode


# ------------------------------------------------------------------ isolation guard
rc, links, _ = run([HOSTIP, '-o', 'link'])
names = [l.split(':')[1].strip() for l in links.splitlines()]
if names != ['lo'] or os.getuid() != 0:
    sys.exit('refusing: not inside a fresh unshare -rn namespace (links=%s uid=%d)' % (names, os.getuid()))
check('isolation: fresh netns with only lo, uid 0 inside user namespace', True, links=names)

# ------------------------------------------------------------------ topology
sysctl('net/ipv6/conf/all/accept_dad', 0)
sysctl('net/ipv6/conf/default/accept_dad', 0)
run([HOSTIP, 'link', 'set', 'lo', 'up'])
run([HOSTIP, 'link', 'add', 'v0', 'address', '02:00:00:00:00:01', 'type', 'veth', 'peer', 'name', 'v1',
     'address', '02:00:00:00:00:02'])
sysctl('net/ipv6/conf/all/forwarding', 1)
sysctl('net/ipv6/conf/v1/forwarding', 0)
run([HOSTIP, 'link', 'set', 'v0', 'up'])
run([HOSTIP, 'link', 'set', 'v1', 'up'])
time.sleep(1.5)

# ------------------------------------------------------------------ ARM ip on dummy0
IP = BIN / 'ip'
ip_log = []


def aip(*a):
    rc, o, e = run(q(IP, *a))
    ip_log.append({'argv': ['ip'] + list(a), 'exit': rc, 'stdout': o[-1500:], 'stderr': e[-500:]})
    return rc, o, e


aip('link', 'add', 'dummy0', 'type', 'dummy')
aip('link', 'set', 'dummy0', 'up')
rc, _, _ = aip('-6', 'addr', 'add', '2001:db8:5::1/64', 'dev', 'dummy0', 'valid_lft', '300', 'preferred_lft', '200')
check('ip: addr add with valid_lft/preferred_lft', rc == 0)
rc, o, _ = aip('-6', 'addr', 'show', 'dev', 'dummy0')
m = re.search(r'inet6 2001:db8:5::1/64 .*?valid_lft (\d+)sec preferred_lft (\d+)sec', o, re.S)
check('ip: addr show reports prefix and finite lifetimes', m and 290 <= int(m.group(1)) <= 300
      and 190 <= int(m.group(2)) <= 200, lifetimes=m.groups() if m else None)
_, ho, _ = run([HOSTIP, '-6', 'addr', 'show', 'dev', 'dummy0'])
check('ip: host iproute2 sees the same address (kernel state really changed)', '2001:db8:5::1/64' in ho)
rc, _, _ = aip('-6', 'route', 'add', '2001:db8:6::/64', 'via', '2001:db8:5::2', 'dev', 'dummy0', 'metric', '256',
               'table', '100')
rc2, o, _ = aip('-6', 'route', 'show', 'table', '100')
check('ip: route add with gateway/metric/table', rc == 0 and rc2 == 0 and
      re.search(r'2001:db8:6::/64 via 2001:db8:5::2 dev dummy0 .*metric 256', o) is not None, show=o.strip())
rc, _, _ = aip('-6', 'route', 'replace', '2001:db8:6::/64', 'via', '2001:db8:5::3', 'dev', 'dummy0', 'metric',
               '256', 'table', '100')
_, o, _ = aip('-6', 'route', 'show', 'table', '100')
check('ip: route replace changes the gateway in place', rc == 0 and '2001:db8:5::3' in o and
      '2001:db8:5::2 ' not in o, show=o.strip())
rc, _, e = aip('-6', 'route', 'add', '2001:db8:6::/64', 'via', '2001:db8:5::3', 'dev', 'dummy0', 'metric', '256',
               'table', '100')
check('ip: duplicate route add is rejected by the kernel with non-zero exit', rc != 0 and 'File exists' in e,
      exit=rc, stderr=e.strip())
rc, _, _ = aip('-6', 'route', 'add', 'default', 'via', '2001:db8:5::2', 'dev', 'dummy0', 'metric', '1024')
_, o, _ = aip('-6', 'route', 'show')
check('ip: default route add/show in main table', rc == 0 and
      re.search(r'default via 2001:db8:5::2 dev dummy0 .*metric 1024', o) is not None, show=o.strip())
rc, _, _ = aip('-6', 'route', 'del', '2001:db8:6::/64', 'table', '100')
rc2, _, _ = aip('-6', 'route', 'del', 'default', 'via', '2001:db8:5::2', 'dev', 'dummy0')
_, o, _ = aip('-6', 'route', 'show', 'table', '100')
_, o2, _ = aip('-6', 'route', 'show')
check('ip: route del (table and default)', rc == 0 and rc2 == 0 and '2001:db8:6::' not in o and
      'default' not in o2)
rc, _, _ = aip('-6', 'addr', 'del', '2001:db8:5::1/64', 'dev', 'dummy0')
_, o, _ = aip('-6', 'addr', 'show', 'dev', 'dummy0')
check('ip: addr del', rc == 0 and '2001:db8:5::1' not in o)
rc, o, _ = aip('link', 'show', 'dummy0')
check('ip: link show', rc == 0 and 'dummy0' in o and 'UP' in o, show=o.strip())
rc, o, e = aip('-6', 'neigh', 'show')
# qemu-user's rtnetlink translation only knows LINK/ADDR/ROUTE messages: RTM_GETNEIGH is refused by
# the emulator itself ("Not supported"), so neighbour inspection cannot be judged here.
R['ip_neigh_show_under_qemu'] = {'exit': rc, 'stderr': e.strip(),
                                 'note': 'qemu-user netlink translation limit, not an ip/kernel result'}
aip('link', 'del', 'dummy0')
(OUT / 'ip-commands.json').write_text(json.dumps(ip_log, indent=1) + '\n')

# ------------------------------------------------------------------ RA + DHCPv6 lab
radvd_conf = OUT / 'radvd-lab.conf'
radvd_conf.write_text('''interface v0 {
	AdvSendAdvert on;
	MinRtrAdvInterval 3;
	MaxRtrAdvInterval 5;
	AdvManagedFlag on;
	AdvOtherConfigFlag on;
	AdvDefaultLifetime 180;
	prefix 2001:db8:1::/64 { AdvOnLink on; AdvAutonomous on; AdvValidLifetime 600; AdvPreferredLifetime 300; };
	route 2001:db8:99::/48 { AdvRoutePreference high; AdvRouteLifetime 400; };
	RDNSS 2001:db8:1::53 { AdvRDNSSLifetime 200; };
	DNSSL lab.example { AdvDNSSLLifetime 200; };
};
''')
hook = OUT / 'hook.sh'
hook.write_text('#!/bin/sh\nd="%s/events"\nmkdir -p "$d"\nn=$(ls "$d" | wc -l)\n'
                'f="$d/$(printf %%03d "$n")-$2"\n{ echo "ARGC=$#"; echo "ARG1=$1"; echo "ARG2=$2"; '
                'env | LC_ALL=C sort; } > "$f"\n' % OUT)
os.chmod(hook, 0o755)
ev_dir = OUT / 'events'
if ev_dir.exists():
    for f in ev_dir.iterdir():
        f.unlink()

srv = subprocess.Popen(['python3', '-I', str(KIT / 'dhcpv6-lab-server.py'), 'v0', '02:00:00:00:00:01',
                        str(OUT / 'dhcpv6-server.jsonl')], stdout=subprocess.DEVNULL, stderr=open(OUT / 'dhcpv6-server.err', 'w'))


def radvd(binary, tag, strace=False):
    return subprocess.Popen(q(binary, '-n', '-m', 'stderr', '-d', '1', '-C', radvd_conf, '-p', OUT / (tag + '.pid'),
                              strace=strace), stdout=subprocess.DEVNULL, stderr=open(OUT / (tag + '.log'), 'w'))


def radvdump(tag):
    return subprocess.Popen(q(BIN / 'radvdump'), stdout=open(OUT / (tag + '.radvdump.txt'), 'w'),
                            stderr=subprocess.STDOUT)


dump = radvdump('main')
rd = radvd(BIN / 'radvd', 'radvd-main', strace=True)
time.sleep(1)
od = subprocess.Popen(q(BIN / 'odhcp6c', '-e', '-l', '7', '-s', hook, '-P', '56', '-N', 'try', '-t', '30', 'v1',
                        strace=True), stdout=subprocess.DEVNULL, stderr=open(OUT / 'odhcp6c.log', 'w'))
time.sleep(24)   # > T1 (8 s) and > T2 (12 s): RENEW must have happened
od_lat, od_rc = stop(od)
time.sleep(1)
rd_cpu = cpu_seconds(rd.pid)
rd_lat, rd_rc = stop(rd)
time.sleep(1)
stop(dump)
check('odhcp6c: exits on SIGTERM', od_lat is not None, seconds=od_lat, exit=od_rc)
check('radvd: exits on SIGTERM (real ppoll path under qemu; see qemu_ppoll_probe)', rd_lat is not None,
      seconds=rd_lat, exit=rd_rc)

# events
events = []
for f in sorted(ev_dir.iterdir()) if ev_dir.exists() else []:
    env = {}
    for line in f.read_text().splitlines():
        if '=' in line:
            k, v = line.split('=', 1)
            env[k] = v
    events.append({'file': f.name, 'event': env.get('ARG2'), 'argc': env.get('ARGC'), 'ifname': env.get('ARG1'),
                   'env': {k: env[k] for k in sorted(env) if k.isupper() and k not in
                           ('PATH', 'HOME', 'PWD', 'SHLVL', 'OLDPWD', 'TERM', 'LANG', 'LANGUAGE', 'USER', 'LOGNAME',
                            'SHELL', 'MAIL', 'XDG_RUNTIME_DIR', 'XDG_SESSION_ID', 'XDG_SESSION_TYPE',
                            'XDG_SESSION_CLASS', 'XDG_DATA_DIRS', 'DBUS_SESSION_BUS_ADDRESS', 'SSH_CLIENT',
                            'SSH_CONNECTION', 'MOTD_SHOWN', 'LC_ALL', 'LESSOPEN', 'LESSCLOSE', 'LS_COLORS')}})
(OUT / 'odhcp6c-events.json').write_text(json.dumps(events, indent=1) + '\n')
names = [e['event'] for e in events]
check('odhcp6c: hook argv is <ifname> <event> (argc 2)', events and all(e['argc'] == '2' and e['ifname'] == 'v1'
                                                                          for e in events), sequence=names)
for need in ('ra-updated', 'bound', 'unbound', 'stopped'):
    check('odhcp6c: event "%s" delivered' % need, need in names)
# upstream script_call() SIGTERMs a hook that is still running when the next event arrives, so the
# "started" hook is usually superseded by the first "ra-updated" (informational, not a pass/fail item)
R['started_event_seen'] = 'started' in names
check('odhcp6c: lease renewal reported (updated/rebound after bound)',
      any(n in ('updated', 'rebound') for n in names[names.index('bound') + 1:] if 'bound' in names),
      sequence=names)
bound = next((e['env'] for e in events if e['event'] == 'bound'), {})
num = r'\d+'
check('odhcp6c: ADDRESSES = addr/128,preferred,valid,t1,t2',
      re.fullmatch(r'2001:db8:1::1000/128,%s,%s,%s,%s' % (num, num, num, num), bound.get('ADDRESSES', '')),
      value=bound.get('ADDRESSES'))
check('odhcp6c: PREFIXES = prefix/56,preferred,valid,t1,t2',
      re.fullmatch(r'2001:db8:ff00::/56,%s,%s,%s,%s' % (num, num, num, num), bound.get('PREFIXES', '')),
      value=bound.get('PREFIXES'))
m = re.fullmatch(r'2001:db8:1::1000/128,(\d+),(\d+),(\d+),(\d+)', bound.get('ADDRESSES', ''))
check('odhcp6c: lease lifetimes are remaining seconds (<= server 60/120/8/12)',
      m and int(m.group(1)) <= 60 and int(m.group(2)) <= 120 and int(m.group(3)) <= 8 and int(m.group(4)) <= 12,
      value=m.groups() if m else None)
check('odhcp6c: RDNSS from DHCPv6', bound.get('RDNSS') == '2001:db8:1::53', value=bound.get('RDNSS'))
ra = next((e['env'] for e in reversed(events) if e['event'] in ('ra-updated', 'bound', 'updated')
           and e['env'].get('RA_ROUTES')), {})
routes = ra.get('RA_ROUTES', '').split()
check('odhcp6c: RA_ROUTES entries = dest/len,gateway,valid,metric',
      routes and all(re.fullmatch(r'[0-9a-f:]+/\d+,[0-9a-f:]*,\d+,\d+', r) for r in routes), value=routes)
check('odhcp6c: RA default route via router link-local', any(re.match(r'::/0,fe80::', r) for r in routes),
      value=routes)
check('odhcp6c: RA route-information option (2001:db8:99::/48)', any(r.startswith('2001:db8:99::/48,fe80::')
                                                                     for r in routes), value=routes)
check('odhcp6c: on-link prefix route (2001:db8:1::/64 with empty gateway)',
      any(r.startswith('2001:db8:1::/64,,') for r in routes), value=routes)
check('odhcp6c: RA_ADDRESSES (SLAAC) = addr/64,preferred,valid,t1,t2',
      re.fullmatch(r'2001:db8:1:[0-9a-f:]+/64,\d+,\d+,\d+,\d+', ra.get('RA_ADDRESSES', '')),
      value=ra.get('RA_ADDRESSES'))
check('odhcp6c: RA_DNS / RA_DOMAINS', ra.get('RA_DNS') == '2001:db8:1::53' and 'lab.example' in
      ra.get('RA_DOMAINS', ''), dns=ra.get('RA_DNS'), domains=ra.get('RA_DOMAINS'))
srvlog = [json.loads(l) for l in (OUT / 'dhcpv6-server.jsonl').read_text().splitlines()] \
    if (OUT / 'dhcpv6-server.jsonl').exists() else []
msgs = [x['msg'] for x in srvlog]
check('dhcpv6: client sent SOLICIT, REQUEST, RENEW and RELEASE (on stop)',
      all(m in msgs for m in ('SOLICIT', 'REQUEST', 'RENEW', 'RELEASE')), sequence=msgs)
sol = next((x for x in srvlog if x['msg'] == 'SOLICIT'), {})
check('dhcpv6: SOLICIT carries IA_NA(3) and IA_PD(25)', 3 in sol.get('options', []) and 25 in sol.get('options', []),
      options=sol.get('options'))
dumptxt = (OUT / 'main.radvdump.txt').read_text(errors='replace')
check('radvd/radvdump: RA with prefix, route, RDNSS, DNSSL decoded',
      all(s in dumptxt for s in ('prefix 2001:db8:1::/64', 'route 2001:db8:99::/48', 'RDNSS 2001:db8:1::53',
                                 'DNSSL lab.example')), excerpt=dumptxt[:1200])
check('radvd: final RA on shutdown carries router lifetime 0 (real ppoll path under qemu)',
      'AdvDefaultLifetime 0;' in dumptxt)
R['radvd_main_cpu_seconds_whole_run'] = rd_cpu


# ------------------------------------------------------------------ 2.6.30 ppoll behaviour
def ppoll_case(binary, tag, seconds):
    d = radvdump(tag)
    p = radvd(binary, tag, strace=(tag == 'radvd-fallback'))
    time.sleep(seconds)
    c0 = cpu_seconds(p.pid)
    time.sleep(3)
    c1 = cpu_seconds(p.pid)
    lat, rc = stop(p, wait=4)
    time.sleep(1)
    stop(d)
    txt = (OUT / (tag + '.radvdump.txt')).read_text(errors='replace')
    return {'ras_seen': len(re.findall(r'based on Router Advertisement', txt)), 'cpu_seconds_per_3s': round(c1 - c0, 2),
            'sigterm_exit_seconds': lat, 'exit': rc,
            'final_ra_lifetime0': 'AdvDefaultLifetime 0;' in txt}


fb = ppoll_case(TBIN / 'radvd-ppoll-fallback-forced', 'radvd-fallback', 9)
un = ppoll_case(TBIN / 'radvd-unpatched-2.6.30-sim', 'radvd-unpatched-sim', 6)
R['ppoll'] = {'fallback_forced': fb, 'unpatched_2_6_30_simulation': un}
check('radvd ppoll fallback: periodic RAs still sent (>=2 in ~12 s)', fb['ras_seen'] >= 2, **fb)
check('radvd ppoll fallback: idle CPU < 0.5 s per 3 s', fb['cpu_seconds_per_3s'] < 0.5, **fb)
check('radvd ppoll fallback: SIGTERM handled within 2 s', fb['sigterm_exit_seconds'] is not None and
      fb['sigterm_exit_seconds'] <= 2.0, **fb)
check('radvd without compat on ppoll=ENOSYS (2.6.30 simulation) is broken: busy loop, no periodic RA, '
      'SIGTERM ignored', un['cpu_seconds_per_3s'] > 1.0 and un['sigterm_exit_seconds'] is None, **un)

# runtime interface check that --configtest does not perform (upstream design)
bad = OUT / 'radvd-bad-interval.conf'
bad.write_text(radvd_conf.read_text().replace('MinRtrAdvInterval 3;', 'MinRtrAdvInterval 4.5;'))
d = radvdump('bad-interval')
p = subprocess.Popen(q(TBIN / 'radvd-ppoll-fallback-forced', '-n', '-m', 'stderr', '-C', bad, '-p',
                       OUT / 'bad.pid'), stdout=subprocess.DEVNULL, stderr=open(OUT / 'radvd-bad-interval.log', 'w'))
time.sleep(4)
stop(p)
stop(d)
blog = (OUT / 'radvd-bad-interval.log').read_text(errors='replace')
check('radvd: MinRtrAdvInterval > 0.75*Max (accepted by --configtest) is rejected at interface setup, '
      'no RA sent', 'must be at least' in blog and
      'based on Router Advertisement' not in (OUT / 'bad-interval.radvdump.txt').read_text(errors='replace'),
      log=[l for l in blog.splitlines() if 'MinRtrAdvInterval' in l or 'setup_iface' in l][:3])

srv.terminate()
srv.wait()
R['all_pass'] = all(c['pass'] for c in R['checks'])
(OUT / 'netns-results.json').write_text(json.dumps(R, indent=1) + '\n')
print(json.dumps({'checks': len(R['checks']), 'failed': [c['name'] for c in R['checks'] if not c['pass']]},
                 indent=1))
