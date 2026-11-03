#!/usr/bin/env python3
"""HG633 IPv6 kernel candidate: reviewed resume/verify script (run on the Ubuntu VM).

Default (no flags): read-only preflight + config review, nothing is built.
  --config   apply the candidate config fix (CONFIG_PASS_UP_DAD_PACKETS off) + oldconfig
  --build    --config, then `make zImage modules` with the exact baseline flags
  --verify   post-build inventory/audits only (also runs automatically after --build)

Never touches: the router, the baseline tree (hg633-maintenance-kernel), the
production inputs (hg633-main-current, read-only module scan), private bootstrap
contents (only paths are referenced, nothing is printed or copied out).
Outputs go to ~/hg633/hg633-ipv6-review/resume-<timestamp>/ (private).
"""
import argparse, hashlib, json, os, re, shlex, subprocess, sys, time, zlib
from pathlib import Path

H = Path.home() / 'hg633'
BASE = H / 'hg633-maintenance-kernel'
CAND = H / 'hg633-ipv6-kernel'
REVIEW = H / 'hg633-ipv6-review'
PROD = H / 'hg633-main-current'
CROSS = 'arm-linux-gnueabi-'
MAKE = ['make', 'ARCH=arm', 'CROSS_COMPILE=' + CROSS, 'CONFIG_BUILD_CUSTOM_FMC_PRODUCT=y',
        'STAGING_INC_DIR=' + str(CAND / 'include'), 'HOSTCFLAGS=-O2 -fcommon', 'LDFLAGS_BUILD_ID=']

REQUIRED = {  # brief "Candidate kernel settings"
    'IPV6': 'y', 'IPV6_ROUTER_PREF': 'y', 'IPV6_ROUTE_INFO': 'y',
    'IP6_NF_IPTABLES': 'y', 'IP6_NF_FILTER': 'y', 'NF_CONNTRACK_IPV6': 'm',
    'IP6_NF_MANGLE': 'm', 'IP6_NF_TARGET_REJECT': 'm',
    'NETFILTER_XT_MATCH_CONNTRACK': 'm', 'NETFILTER_XT_MATCH_HL': 'm',
    'NETFILTER_XT_TARGET_TCPMSS': 'm',
}
# Vendor ATP CMS hook: dad_skb_send_up() lives in the omitted
# package/atp/configuration/cmsmain/kernel object. It only reports DAD NS
# packets to the (absent) CMS daemon; ordinary Linux DAD (addrconf/ndisc)
# is unaffected by turning it off.
FORCED_OFF = ['PASS_UP_DAD_PACKETS']
# Must stay exactly as in the #49 baseline (vendor/ATP features, bridge nf, offload ...)
MUST_MATCH_BASELINE = ['SUPPORT_ATP', 'SUPPORT_ATP_IPV6_ENABLE', 'QOS', 'QOS_IPV6', 'IMQ',
                       'MLD_SNOOPING', 'IGMP_SNOOPING', 'FIREWALL_LOG', 'BRIDGE_NETFILTER',
                       'ATP_DROP_ARP', 'BRIDGE_PORT_RELAY', 'IFB', 'NF_CONNTRACK',
                       'NF_CONNTRACK_IPV4', 'IP_NF_IPTABLES', 'SMP', 'PREEMPT',
                       'BUILD_CUSTOM_FMC_PRODUCT', 'LOCALVERSION', 'MODVERSIONS']
GENERATED = {'include/linux/autoconf.h', 'include/linux/compile.h', 'include/linux/utsrelease.h',
             'include/linux/version.h', 'include/asm', 'include/asm-arm/mach-types.h'}
INET6_HASH_EXPORTS = ['__inet6_hash', '__inet6_lookup_established', 'inet6_lookup_listener',
                      'inet6_lookup', 'inet6_hash_connect']
TRACKED_BASELINE = ['.config', 'vmlinux', 'Module.symvers', 'System.map',
                    'net/ipv6/addrconf.c', 'net/ipv6/ip6_input.c',
                    'net/bridge/br_forward.c', 'net/bridge/br_input.c']

def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()

def die(msg):
    print('FAIL: ' + msg, flush=True)
    sys.exit(2)

def parse_config(path):
    vals = {}
    for line in Path(path).read_text(errors='surrogateescape').splitlines():
        m = re.match(r'^CONFIG_(\w+)=(.*)$', line)
        if m:
            vals[m.group(1)] = m.group(2)
        m = re.match(r'^# CONFIG_(\w+) is not set$', line)
        if m:
            vals[m.group(1)] = 'n'
    return vals

def kconfig_symbols(tree, rels):
    syms = set()
    for rel in rels:
        p = tree / rel
        if p.exists():
            syms |= set(re.findall(r'^\s*(?:menu)?config\s+(\w+)', p.read_text(errors='surrogateescape'), re.M))
    return syms

def busy_in(tree):
    """Return pids of processes whose cwd or cmdline refers to the tree."""
    pids = []
    t = str(tree.resolve())
    for d in Path('/proc').iterdir():
        if not d.name.isdigit() or int(d.name) == os.getpid():
            continue
        try:
            cwd = os.readlink(d / 'cwd')
            argv = (d / 'cmdline').read_bytes().split(b'\0')
        except OSError:
            continue
        prog = os.path.basename(argv[0].decode(errors='replace')) if argv and argv[0] else ''
        tool = prog in ('make', 'gcc', 'cc1', 'ld', 'as', 'collect2') or prog.startswith(CROSS)
        cmd = b' '.join(argv).decode(errors='replace')
        if tool and (cwd.startswith(t) or t in cmd):
            pids.append((int(d.name), cmd[:120]))
    return pids

def run(cmd, log, cwd=None, stdin=None):
    with open(log, 'a') as lf:
        lf.write('\n$ ' + ' '.join(shlex.quote(c) for c in cmd) + '\n')
        lf.flush()
        r = subprocess.run(cmd, cwd=cwd, input=stdin, text=True, stdout=lf, stderr=subprocess.STDOUT)
    return r.returncode

def preflight(out):
    if BASE.resolve() == CAND.resolve():
        die('baseline and candidate are the same tree')
    for p in (BASE, CAND, REVIEW):
        if not p.is_dir():
            die(f'missing {p}')
    pids = busy_in(CAND) + busy_in(BASE)
    if pids:
        die('a build is already running, not starting another: ' + json.dumps(pids))
    base_hash = {n: sha(BASE / n) for n in TRACKED_BASELINE if (BASE / n).exists()}
    prev = REVIEW / 'kernel-build.json'
    if prev.exists():
        old = json.loads(prev.read_text()).get('baseline_unchanged', {})
        drift = {k: v for k, v in old.items() if base_hash.get(k) not in (None, v)}
        if drift:
            die('baseline changed since the first candidate preparation: ' + ', '.join(drift))
    cfg = parse_config(CAND / '.config')
    if cfg.get('IPV6') != 'y':
        die('candidate .config is not the IPv6 candidate')
    init = cfg.get('INITRAMFS_SOURCE', '').strip('"')
    if init and not init.startswith(str(REVIEW / 'private')):
        die('candidate CONFIG_INITRAMFS_SOURCE does not point to the private bootstrap staging')
    (out / 'baseline-hashes.json').write_text(json.dumps(base_hash, indent=2) + '\n')
    return base_hash

def review_config(out, strict=True):
    b = parse_config(BASE / '.config')
    c = parse_config(CAND / '.config')
    report = {'required': {}, 'forced_off': {}, 'must_match_baseline': {}, 'unexpected_changes': {}}
    for k, v in REQUIRED.items():
        report['required'][k] = {'want': v, 'have': c.get(k, 'n')}
    for k in FORCED_OFF:
        report['forced_off'][k] = c.get(k, 'n')
    for k in MUST_MATCH_BASELINE:
        if b.get(k, 'n') != c.get(k, 'n'):
            report['must_match_baseline'][k] = {'baseline': b.get(k, 'n'), 'candidate': c.get(k, 'n')}
    allowed = kconfig_symbols(CAND, ['net/ipv6/Kconfig', 'net/ipv6/netfilter/Kconfig'])
    allowed |= set(REQUIRED) | set(FORCED_OFF) | {'INITRAMFS_SOURCE'}
    for k in sorted(set(b) | set(c)):
        if b.get(k, 'n') != c.get(k, 'n') and k not in allowed:
            report['unexpected_changes'][k] = {'baseline': b.get(k, 'n'), 'candidate': c.get(k, 'n')}
    # sanitized diff (private initramfs path hidden)
    lines = []
    for k in sorted(set(b) | set(c)):
        bv, cv = b.get(k, 'n'), c.get(k, 'n')
        if bv != cv:
            if k == 'INITRAMFS_SOURCE':
                bv = cv = '"<private bootstrap manifest>"'
                lines.append(f'~CONFIG_{k} rebased to private review staging (contents not exported)')
                continue
            lines.append(f'-CONFIG_{k}={bv}\n+CONFIG_{k}={cv}')
    (out / 'config-diff-sanitized.txt').write_text('\n'.join(lines) + '\n')
    (out / 'config-review.json').write_text(json.dumps(report, indent=2) + '\n')
    bad = [k for k, v in report['required'].items() if v['want'] != v['have']]
    bad += [k for k, v in report['forced_off'].items() if v != 'n']
    problems = {'required_mismatch': bad, 'baseline_mismatch': list(report['must_match_baseline']),
                'unexpected_changes': list(report['unexpected_changes'])}
    if strict and any(problems.values()):
        die('config review failed: ' + json.dumps(problems))
    return report

RESCUE_KCONFIG = 'lib/Kconfig.rescue-vendor'
# PASS_UP_DAD_PACKETS is a promptless "bool / default y" in the maintained
# rescue Kconfig, so a "# ... is not set" line alone is recomputed back to y by
# oldconfig. Patch the candidate's Kconfig default (exact bytes, candidate only).
DAD_OLD = b'config PASS_UP_DAD_PACKETS\n\tbool\n\tdefault y\n'
DAD_NEW = (b'config PASS_UP_DAD_PACKETS\n\tbool\n\t# IPv6 candidate: vendor CMS DAD reporting hook off;\n'
           b'\t# ordinary Linux DAD (addrconf/ndisc) is unaffected.\n\tdefault n\n')

def patch_rescue_kconfig():
    p = CAND / RESCUE_KCONFIG
    raw = p.read_bytes()
    base = (BASE / RESCUE_KCONFIG).read_bytes()
    if raw == base:
        if raw.count(DAD_OLD) != 1:
            die('unexpected PASS_UP_DAD_PACKETS block in ' + RESCUE_KCONFIG)
        p.write_bytes(raw.replace(DAD_OLD, DAD_NEW))
    elif raw != base.replace(DAD_OLD, DAD_NEW):
        die('foreign changes in candidate ' + RESCUE_KCONFIG)

# addrconf.c compiles three vendor blocks unconditionally that need the ATP
# naming header (atp_interface.h, only included with CONFIG_SUPPORT_ATP=y,
# which #49 keeps off): the fixed "maintenance" link-local fe80::1 on
# ATP_DEFAULT_BRIDGE_NAME (DAD skip + address override) and suppressed
# autoconf on IS_LAN_DEV() ports. Same rule as the bridge guards: keep the
# vendor code when the role macros exist, otherwise standard Linux behaviour
# (EUI-64 link-local, addrconf_dev_config() for every Ethernet-type device).
ADDRCONF = 'net/ipv6/addrconf.c'
ADDRCONF_PATCHES = [
    (rb'#ifndef CONFIG_IFCID_CFG(\r?\n\s*\{\s*\r?\n\s*struct in6_addr stAddr;\s*\r?\n'
     rb'\s*struct inet6_dev \*pstIdev = NULL;)',
     rb'#if !defined(CONFIG_IFCID_CFG) && defined(ATP_DEFAULT_BRIDGE_NAME) /* HG633 IPv6: ATP naming optional */\1'),
    (rb'#else(\r?\n)(\s*if \(idev && idev->dev && !\(strcmp\(idev->dev->name, ATP_DEFAULT_BRIDGE_NAME\)\)\))'
     rb'(\r?\n)#endif',
     rb'#elif defined(ATP_DEFAULT_BRIDGE_NAME)\1\2\3#else\1'
     rb'    if (0) /* HG633 IPv6: no ATP bridge naming, standard EUI-64 link-local */\3#endif'),
    (rb'#if 0(\r?\n\s*addrconf_dev_config\(dev\);\r?\n#else\r?\n\s*if \(!IS_LAN_DEV\(dev->name\)\))',
     rb'#if !defined(IS_LAN_DEV) /* HG633 IPv6: standard autoconf without ATP role names */\1'),
]

def patch_addrconf():
    import re as _re
    base = (BASE / ADDRCONF).read_bytes()
    stage1, n = _re.subn(rb'(\.disable_ipv6\s*=\s*)0(,)', rb'\g<1>1\2', base)
    if n != 2:
        die('baseline addrconf.c: expected 2 disable_ipv6 initializers, found %d' % n)
    final = stage1
    for pat, rep in ADDRCONF_PATCHES:
        final, n = _re.subn(pat, rep, final)
        if n != 1:
            die('addrconf.c ATP-naming patch matched %d times: %r' % (n, pat[:40]))
    cur = (CAND / ADDRCONF).read_bytes()
    if cur == final:
        return 'already-applied'
    if cur != stage1:
        die('foreign changes in candidate ' + ADDRCONF)
    (CAND / ADDRCONF).write_bytes(final)
    return 'applied'

# ndisc_rcv() uses the vendor per-device "enable" knob of
# CONFIG_SUPPORT_ATP_IPV6_ENABLE (#49: off) without a guard; ip6_input.c and
# ip6_output.c guard the same check. Guard it identically. The standard
# per-device disable_ipv6 drop in ipv6_rcv() stays in force.
SOURCE_PATCHES = {
    'net/ipv6/ndisc.c': [
        (rb'(/\*Begin of  DTS2010093001627\.[^\n]*\n)(.*?)(/\*End of  DTS2010093001627\.[^\n]*\n)',
         rb'\1#ifdef CONFIG_SUPPORT_ATP_IPV6_ENABLE /* HG633 IPv6: vendor per-device enable knob */\n\2#endif\n\3'),
    ],
}

def patch_file(rel, patches):
    import re as _re
    base = (BASE / rel).read_bytes()
    final = base
    for pat, rep in patches:
        final, n = _re.subn(pat, rep, final, flags=_re.S)
        if n != 1:
            die('%s patch matched %d times: %r' % (rel, n, pat[:40]))
    cur = (CAND / rel).read_bytes()
    if cur == final:
        return 'already-applied'
    if cur != base:
        die('foreign changes in candidate ' + rel)
    (CAND / rel).write_bytes(final)
    return 'applied'

def apply_config(out, log):
    patch_rescue_kconfig()
    print('addrconf.c ATP-naming guards:', patch_addrconf(), flush=True)
    for rel, patches in SOURCE_PATCHES.items():
        print(rel + ':', patch_file(rel, patches), flush=True)
    cfg = (CAND / '.config').read_text(errors='surrogateescape')
    for sym in FORCED_OFF:
        pat = r'^(?:CONFIG_' + sym + r'=.*|# CONFIG_' + sym + r' is not set)$'
        cfg, n = re.subn(pat, '# CONFIG_' + sym + ' is not set', cfg, flags=re.M)
        if not n:
            cfg += '\n# CONFIG_' + sym + ' is not set\n'
    (CAND / '.config').write_text(cfg, errors='surrogateescape')
    rc = run(MAKE + ['oldconfig'], log, cwd=CAND, stdin='\n' * 4096)
    if rc:
        die(f'oldconfig failed rc={rc}, see {log}')
    review_config(out, strict=True)

def build(out, log, keep_going=False):
    t0 = time.time()
    rc = run(MAKE + ['-j2'] + (['-k'] if keep_going else []) + ['zImage', 'modules'], log, cwd=CAND)
    if rc:
        errs, seen = [], set()
        for l in open(log, errors='replace'):
            if re.search(r'error:|Error \d|undefined reference|Unknown symbol', l) and l not in seen:
                seen.add(l)
                errs.append(l)
        (out / 'build-errors.txt').write_text(''.join(errs))
        die(f'kernel build failed rc={rc}; first errors in {out / "build-errors.txt"}')
    for f in ('vmlinux', 'arch/arm/boot/zImage'):
        p = CAND / f
        if not p.exists() or p.stat().st_mtime < t0:
            die(f'{f} was not (re)linked by this build: refusing to report a stale image')
    return t0

def exported_symbols():
    """Kernel+in-tree module exports from the candidate Module.symvers."""
    ex = {}
    for line in (CAND / 'Module.symvers').read_text(errors='replace').splitlines():
        f = line.split('\t')
        if len(f) >= 3:
            ex[f[1]] = f[2]
    return ex

def nm(path, flag):
    r = subprocess.run([CROSS + 'nm', flag, str(path)], capture_output=True, text=True, check=True)
    rows=[l.split() for l in r.stdout.splitlines() if l.strip()]
    return [v[-1] for v in rows if flag!='-u' or (len(v)>=2 and v[-2]=='U')]

def modinfo(path):
    r = subprocess.run([CROSS + 'objcopy', '-O', 'binary', '--only-section=.modinfo', str(path), '/dev/stdout'],
                       capture_output=True, check=True)
    values=dict(x.split('=', 1) for x in r.stdout.decode(errors='strict').split('\0') if '=' in x)
    if not values.get('vermagic'):die('Missing module vermagic: '+str(path))
    return values

def verify(out):
    rep = {'status': 'CANDIDATE_LINKED_NOT_FLASHED_NOT_HARDWARE_QUALIFIED'}
    img = CAND / 'arch/arm/boot/zImage'
    if not img.exists() or not (CAND / 'vmlinux').exists():
        die('no linked candidate (vmlinux/zImage) to verify')
    data = img.read_bytes()
    rep['zImage'] = {'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
                     'crc32': '%08x' % (zlib.crc32(data) & 0xffffffff)}
    for f in ('vmlinux', 'System.map', 'Module.symvers', '.config', 'arch/arm/boot/Image'):
        if (CAND / f).exists():
            rep.setdefault('artifacts', {})[f] = {'bytes': (CAND / f).stat().st_size, 'sha256': sha(CAND / f)}
    rep['compile_h'] = (CAND / 'include/linux/compile.h').read_text(errors='replace')
    rep['utsrelease'] = (CAND / 'include/linux/utsrelease.h').read_text(errors='replace').strip()
    gcc = subprocess.run([CROSS + 'gcc', '--version'], capture_output=True, text=True).stdout.splitlines()[0]
    rep['compiler'] = gcc
    auto = (CAND / 'include/linux/autoconf.h').read_text(errors='replace')
    rep['autoconf_PASS_UP_DAD_PACKETS_present'] = 'CONFIG_PASS_UP_DAD_PACKETS' in auto
    ex = exported_symbols()
    rep['inet6_hashtables_exports'] = {s: (s in ex) for s in INET6_HASH_EXPORTS}
    base_ex = {l.split('\t')[1] for l in (BASE / 'Module.symvers').read_text(errors='replace').splitlines()
               if l.count('\t') >= 2}
    rep['exports_removed_vs_baseline'] = sorted(base_ex - set(ex))
    rep['exports_added_vs_baseline'] = len(set(ex) - base_ex)
    # in-tree candidate modules
    # modules actually produced by this config/build (modules.order); any other .ko in the
    # vendor tree is a stale prebuilt (e.g. 2015 vendor objects) and is reported separately
    order = CAND / 'modules.order'
    built = []
    if order.exists():
        for line in order.read_text().split():
            rel = line[len('kernel/'):] if line.startswith('kernel/') else line
            built.append(CAND / (rel[:-2] + '.ko' if rel.endswith('.o') else rel))
    built = sorted(set(built))
    rep['stale_prebuilt_ko_not_built_by_this_config'] = sorted(
        str(k.relative_to(CAND)) for k in CAND.rglob('*.ko') if k not in built)
    mods = []
    for ko in built:
        mi = modinfo(ko)
        mods.append({'path': str(ko.relative_to(CAND)), 'bytes': ko.stat().st_size, 'sha256': sha(ko),
                     'vermagic': mi.get('vermagic', ''), 'depends': mi.get('depends', '')})
    rep['candidate_modules'] = mods
    vermagics = {m['vermagic'] for m in mods}
    # external / vendor / maintained modules (read-only scan of production inputs)
    roots=[PROD/'payload/lib/modules', PROD/'payload/usr/share/hg633-dsl-runtime/payload', PROD/'private/verify-root/vendor/modules']
    ext=sorted({p for root in roots if root.is_dir() for p in root.rglob('*.ko')})
    ext_exports = {}
    for ko in ext:
        for s in nm(ko, '--defined-only'):
            if s.startswith('__ksymtab_'):
                ext_exports[s[len('__ksymtab_'):]] = str(ko.relative_to(PROD))
    cand_mod_exports = {}
    for ko in built:
        for s in nm(ko, '--defined-only'):
            if s.startswith('__ksymtab_'):
                cand_mod_exports[s[len('__ksymtab_'):]] = str(ko.relative_to(CAND))
    imports = []
    for ko, root in [(k, PROD) for k in ext] + [(k, CAND) for k in built]:
        und = [s for s in nm(ko, '-u') if s not in ('__this_module',)]
        missing = [s for s in und if s not in ex and s not in ext_exports and s not in cand_mod_exports]
        mi = modinfo(ko)
        imports.append({'module': str(ko.relative_to(root)), 'origin': 'production-input' if root == PROD else 'candidate',
                        'sha256': sha(ko), 'vermagic': mi.get('vermagic', ''), 'imports': len(und),
                        'missing': missing,
                        'missing_from_candidate_kernel_and_modules':sorted(set(und)-set(ex)-set(cand_mod_exports)) if root==CAND else [],
                        # a symbol the #49 baseline exported but the candidate does not = regression
                        'missing_but_exported_by_baseline': [x for x in missing if x in base_ex]})
    rep['import_audit'] = imports
    rep['import_regressions_vs_baseline'] = {i['module']: i['missing_but_exported_by_baseline']
                                             for i in imports if i['missing_but_exported_by_baseline']}
    rep['modules_with_missing_imports'] = [i['module'] for i in imports if i['missing']]
    rep['production_modules_needing_rebuild_review'] = [
        i['module'] for i in imports if i['origin'] == 'production-input']
    rep['candidate_vermagic'] = sorted(vermagics)
    rep['candidate_unresolved_strong_imports']={i['module']:i['missing_from_candidate_kernel_and_modules']for i in imports if i['origin']=='candidate'and i['missing_from_candidate_kernel_and_modules']}
    return rep

def source_patch(out):
    """Exact-byte unified diffs of every source file that differs from the baseline."""
    changed = []
    exts = ('.c', '.h', '.S')
    names = ('Kconfig', 'Makefile', 'Kbuild')
    for p in CAND.rglob('*'):
        if not p.is_file() or not (p.suffix in exts or p.name in names or p.name.startswith('Kconfig')):
            continue
        rel = p.relative_to(CAND)
        srel = str(rel)
        # generated build products, not sources
        if (rel.parts[:2] == ('include', 'config') or srel.endswith('.mod.c') or srel.startswith('usr/')
                or srel in GENERATED or srel.startswith('scripts/kconfig/lxdialog/')
                or rel.name.startswith('.tmp_')
                or rel.name in ('asm-offsets.h', 'bounds.h', 'mach-types.h', 'zconf.tab.c', 'lex.zconf.c',
                                'zconf.hash.c')):
            continue
        b = BASE / rel
        if not b.exists() or b.read_bytes() != p.read_bytes():
            changed.append(rel)
    with open(out / 'candidate-source.patch', 'wb') as f:
        for rel in sorted(changed):
            b = BASE / rel
            r = subprocess.run(['diff', '-u', '--label', 'a/' + str(rel), '--label', 'b/' + str(rel),
                                str(b) if b.exists() else '/dev/null', str(CAND / rel)], capture_output=True)
            f.write(r.stdout)
    return [str(r) for r in sorted(changed)]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--config', action='store_true')
    ap.add_argument('--build', action='store_true')
    ap.add_argument('--verify', action='store_true')
    ap.add_argument('--keep-going', action='store_true',
                    help='diagnostic: make -k to list every remaining error in one pass')
    a = ap.parse_args()
    stamp = time.strftime('%Y%m%d-%H%M%S')
    for i in range(100):
        out = REVIEW / ('resume-' + stamp + ('' if i == 0 else '-%d' % i))
        try:
            out.mkdir(parents=True)
            break
        except FileExistsError:
            continue
    os.chmod(out, 0o700)
    log = out / 'kernel-build.log'
    base_hash = preflight(out)
    print('PREFLIGHT_OK', out, flush=True)
    if a.config or a.build:
        apply_config(out, log)
        print('CONFIG_OK (PASS_UP_DAD_PACKETS off, required symbols present, no unexpected changes)', flush=True)
    else:
        review_config(out, strict=False)
        print('CONFIG_REVIEW_WRITTEN (read-only)', flush=True)
    if a.build:
        build(out, log, keep_going=a.keep_going)
        print('BUILD_LINKED', flush=True)
    if a.build or a.verify:
        rep = verify(out)
        rep['changed_source_files'] = source_patch(out)
        after = {n: sha(BASE / n) for n in base_hash}
        rep['baseline_unchanged'] = after == base_hash
        rep['baseline_hashes'] = after
        (out / 'kernel-candidate-report.json').write_text(json.dumps(rep, indent=2) + '\n')
        print(json.dumps({k: rep[k] for k in ('status', 'zImage', 'utsrelease', 'compiler',
                                              'autoconf_PASS_UP_DAD_PACKETS_present',
                                              'inet6_hashtables_exports', 'exports_removed_vs_baseline',
                                              'modules_with_missing_imports', 'import_regressions_vs_baseline',
                                              'stale_prebuilt_ko_not_built_by_this_config', 'candidate_vermagic',
                                              'baseline_unchanged', 'changed_source_files')}, indent=1), flush=True)
        if not rep['baseline_unchanged']:
            die('BASELINE CHANGED')
        if rep['autoconf_PASS_UP_DAD_PACKETS_present']:
            die('PASS_UP_DAD_PACKETS still in autoconf.h (Kconfig select?)')
        if not all(rep['inet6_hashtables_exports'].values()):
            die('inet6_hashtables exports missing')
        if rep['candidate_vermagic']!=['2.6.30 SMP preempt mod_unload ARMv7 ']:die('Candidate module vermagic mismatch')
        if rep['candidate_unresolved_strong_imports']:die('Candidate modules have unresolved strong imports')
        if rep['exports_removed_vs_baseline'] or rep['import_regressions_vs_baseline']:
            die('export/import regression vs baseline')

if __name__ == '__main__':
    main()
