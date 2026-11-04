#!/usr/bin/env python3
"""Reproducible, isolated build of the HG633 IPv6 userspace candidates (run on the Ubuntu VM).

Work area (new, owned by this script): ~/hg633/hg633-ipv6-userspace-claude
  src/     pinned, verified copies of the inputs (never edited)
  build/   per-component working copies (patched here)
  out/     PRIVATE static ARM binaries (mode 0700, never leaves the VM)
  logs/    configure/make logs with full compiler command lines (V=1)
  patches/ the exact local source patches that were applied
  meta/    source-inputs.json, toolchain.json, manifest.json

Read-only inputs: hg633-ipv6-review/sources (git repos, radvd tarball, pkgconf host tool),
hg633-firewall-build/iptables-1.4.6.tar.bz2, hg633-sqm-review/iproute2-2.6.29-1.tar.bz2,
hg633-sqm-review/musl (musl 1.1.24 static, ARM EABI soft-float). Nothing is installed into the
system or the router; no network access is needed (all inputs are already on the VM).

Usage: build-ipv6-userspace-claude.py prepare|odhcp6c|radvd|ip6tables|ip|manifest|all
"""
import fcntl
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tarfile
import time
from pathlib import Path

H = Path.home() / 'hg633'
W = H / 'hg633-ipv6-userspace-claude'
REVIEW = H / 'hg633-ipv6-review'
MUSL = H / 'hg633-sqm-review/musl'
CC = MUSL / 'bin/musl-gcc'
CROSS = 'arm-linux-gnueabi-'

PINS = {
    'odhcp6c': {'repo': REVIEW / 'sources/odhcp6c', 'upstream': 'https://github.com/openwrt/odhcp6c',
                'commit': '10a52220aec9d45803518d8cc4d63e552484ed61'},
    'libubox': {'repo': REVIEW / 'sources/libubox', 'upstream': 'https://github.com/openwrt/libubox',
                'commit': 'a396f38a8568a1d670c240465cd8d24fdfdf6463'},
}
ARCHIVES = {
    'radvd-2.20': {'file': REVIEW / 'sources/radvd-2.20.tar.xz',
                   'url': 'https://radvd.litech.org/dist/radvd-2.20.tar.xz',
                   'sha256': '25d2960fb977ac35c45a8d85b71db22ed8af325db7dbf4a562fb03eab2848dcd'},
    'iptables-1.4.6': {'file': H / 'hg633-firewall-build/iptables-1.4.6.tar.bz2',
                       'url': 'https://www.netfilter.org/projects/iptables/files/iptables-1.4.6.tar.bz2',
                       'sha256': '6e732798cad62163d6e033aa52e22b771246556a230c0f66cd33fe69e96d72a4'},
    'iproute2-2.6.29-1': {'file': H / 'hg633-sqm-review/iproute2-2.6.29-1.tar.bz2',
                          'url': 'https://source.ipfire.org/source-3.x/iproute2-2.6.29-1.tar.bz2',
                          'sha256': '13ffb0ffe5404c9dcc8bed8c692f07d934aa3fd44661df79dd1efbb37f83fb9b'},
}
PKGCONF = REVIEW / 'host/bin/pkgconf'
# Linux UAPI headers only (linux/, asm/, asm-generic/) from the Ubuntu armel cross package.
# Unlike `-idirafter /usr/arm-linux-gnueabi/include`, this does NOT expose glibc headers to musl.
UAPI_SRC = Path('/usr/arm-linux-gnueabi/include')
UAPI = W / 'uapi'

# ip6tables extensions that the #50 kernel can actually service (see README):
#   x_tables core: standard, tcp, udp | ip6_tables core: icmp6 | STATE=y CONNTRACK=m HL=m TCPMSS=m
#   ip6t REJECT=m. #52 external Zapret modules also provide mark, connbytes,
#   multiport and NFQUEUE for the IPv6 mangle table.
IPT_PFX = 'standard tcp udp state conntrack TCPMSS mark connbytes multiport NFQUEUE'
IPT_PF6 = 'icmp6 hl REJECT'


def die(msg):
    sys.stderr.write('FATAL: ' + msg + '\n')
    sys.exit(2)


def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def run(args, cwd, log, env=None, check=True):
    args = [str(a) for a in args]
    with open(W / 'logs' / (log + '.log'), 'a') as f:
        f.write('\n### %s  cwd=%s\n### %s\n' % (time.strftime('%F %T'), cwd, ' '.join(args)))
        f.flush()
        r = subprocess.run(args, cwd=str(cwd), env=env, stdout=f, stderr=subprocess.STDOUT)
    if check and r.returncode:
        die('%s failed (exit %d), see logs/%s.log' % (args[0], r.returncode, log))
    return r.returncode


def busy_check():
    """Refuse if another process works inside W (other than this one and its parents)."""
    me, pid = set(), os.getpid()
    while pid > 1:  # this process and all its ancestors (shell, timeout, sshd) are not "another build"
        me.add(pid)
        try:
            pid = int(open('/proc/%d/stat' % pid).read().rsplit(')', 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    for pid in os.listdir('/proc'):
        if not pid.isdigit() or int(pid) in me:
            continue
        try:
            cwd = os.readlink('/proc/%s/cwd' % pid)
        except OSError:
            continue
        try:
            argv = open('/proc/%s/cmdline' % pid, 'rb').read().split(b'\0')
        except OSError:
            continue
        prog = os.path.basename(argv[0].decode(errors='replace'))
        builder = (prog in ('make', 'gcc', 'cc1', 'as', 'ld', 'collect2', 'musl-gcc', 'libtool', 'configure')
                   or prog.startswith(CROSS) or any(b'build-ipv6-userspace-claude' in a for a in argv))
        if builder and (cwd.startswith(str(W)) or any(b'build-ipv6-userspace-claude' in a for a in argv)):
            die('build process %s (%s) already active (cwd %s)' % (pid, prog, cwd))


def lock():
    W.mkdir(exist_ok=True)
    os.chmod(W, 0o700)
    for d in ('src', 'build', 'out', 'logs', 'patches', 'meta', 'tests'):
        (W / d).mkdir(exist_ok=True)
    os.chmod(W / 'out', 0o700)
    f = open(W / '.lock', 'w')
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        die('another build-ipv6-userspace-claude run holds the lock')
    busy_check()
    return f


def env_base():
    e = dict(os.environ)
    e.update({'CC': str(CC), 'AR': CROSS + 'ar', 'RANLIB': CROSS + 'ranlib', 'STRIP': CROSS + 'strip',
              'PKG_CONFIG': str(PKGCONF), 'PKG_CONFIG_LIBDIR': str(W / 'build/empty-pkgconfig'),
              'PKG_CONFIG_PATH': '', 'LC_ALL': 'C'})
    return e


# ---------------------------------------------------------------- prepare
def prepare():
    inputs = {}
    for name, p in PINS.items():
        repo = p['repo']
        head = subprocess.check_output(['git', '-C', str(repo), 'rev-parse', 'HEAD'], text=True).strip()
        dirty = subprocess.check_output(['git', '-C', str(repo), 'status', '--porcelain'], text=True)
        dst = W / 'src' / name
        if not dst.exists():
            subprocess.run(['git', 'clone', '--quiet', '--no-hardlinks', '--no-checkout', str(repo), str(dst)],
                           check=True)
            subprocess.run(['git', '-C', str(dst), '-c', 'advice.detachedHead=false', 'checkout', '--quiet',
                            p['commit']], check=True)
        got = subprocess.check_output(['git', '-C', str(dst), 'rev-parse', 'HEAD'], text=True).strip()
        if got != p['commit']:
            die('%s pin mismatch: %s != %s' % (name, got, p['commit']))
        tree = subprocess.check_output(['git', '-C', str(dst), 'rev-parse', 'HEAD^{tree}'], text=True).strip()
        inputs[name] = {'upstream': p['upstream'], 'commit': p['commit'], 'tree': tree,
                        'local_mirror': str(repo), 'mirror_head': head, 'mirror_worktree_dirty': bool(dirty.strip())}
    for name, a in ARCHIVES.items():
        h = sha(a['file'])
        if h != a['sha256']:
            die('%s sha256 mismatch %s' % (a['file'], h))
        dst = W / 'src' / name
        if not dst.exists():
            with tarfile.open(a['file']) as t:
                for m in t.getmembers():
                    if Path(m.name).is_absolute() or '..' in Path(m.name).parts or not (m.isfile() or m.isdir() or m.issym()):
                        die('unsafe archive member %s' % m.name)
                    if m.issym() and (Path(m.linkname).is_absolute() or '..' in Path(m.linkname).parts):
                        die('unsafe symlink %s' % m.name)
                t.extractall(W / 'src')
            if not dst.is_dir():
                die('archive did not produce %s' % dst)
        inputs[name] = {'url': a['url'], 'sha256': h, 'archive_bytes': a['file'].stat().st_size,
                        'local_copy': str(a['file'])}
    inputs['pkgconf_host_tool'] = {'path': str(PKGCONF), 'sha256': sha(PKGCONF),
                                   'source': json.loads((REVIEW / 'userspace-source-inputs.json').read_text())
                                   .get('pkgconf_host_tool')}
    inputs['musl'] = {'version': '1.1.24', 'libc.a_sha256': sha(MUSL / 'lib/libc.a'),
                      'specs_sha256': sha(MUSL / 'lib/musl-gcc.specs'), 'wrapper': str(CC),
                      'source_sha256': '1370c9a812b2cf2a7d92802510cca0058cc37e66a7bedd70051f0a34015022a3'}
    # UAPI-only include dir
    if not UAPI.exists():
        UAPI.mkdir()
        for d in ('linux', 'asm', 'asm-generic'):
            os.symlink(UAPI_SRC / d, UAPI / d)
    ver = (UAPI_SRC / 'linux/version.h').read_text()
    inputs['uapi_headers'] = {'path': str(UAPI_SRC), 'linux_version_h': ver.strip().splitlines()[0],
                              'package': subprocess.run(['dpkg-query', '-W', 'linux-libc-dev-armel-cross'],
                                                        capture_output=True, text=True).stdout.strip()}
    (W / 'build/empty-pkgconfig').mkdir(parents=True, exist_ok=True)
    tool = {
        'gcc': subprocess.check_output([CROSS + 'gcc', '--version'], text=True).splitlines()[0],
        'gcc_target_defaults': subprocess.check_output([CROSS + 'gcc', '-Q', '--help=target'], text=True)
        .split('\n'),
        'binutils': subprocess.check_output([CROSS + 'ld', '--version'], text=True).splitlines()[0],
        'musl_gcc_wrapper': (CC.read_text()),
        'qemu_arm': subprocess.check_output(['qemu-arm', '--version'], text=True).splitlines()[0],
        'host': os.uname().release,
    }
    tool['gcc_target_defaults'] = [l.strip() for l in tool['gcc_target_defaults']
                                   if any(k in l for k in ('-march=', '-mfloat-abi=', '-mfpu=', '-mabi=',
                                                           '-mtune=', '-mthumb ', '-marm '))]
    (W / 'meta/source-inputs.json').write_text(json.dumps(inputs, indent=2) + '\n')
    (W / 'meta/toolchain.json').write_text(json.dumps(tool, indent=2) + '\n')
    print('PREPARE_OK', flush=True)


def fresh(name, srcname=None):
    b = W / 'build' / name
    if b.exists():
        shutil.rmtree(b)
    shutil.copytree(W / 'src' / (srcname or name), b, symlinks=True)
    return b


def patch(b, name, rel, old, new, count=1):
    """Exact-byte replace with a recorded unified diff."""
    p = b / rel
    data = p.read_bytes()
    if data.count(old) != count:
        die('%s: expected %d match(es) in %s, found %d' % (name, count, rel, data.count(old)))
    orig = W / 'build' / ('.orig-' + name + '-' + rel.replace('/', '_'))
    orig.write_bytes(data)
    p.write_bytes(data.replace(old, new))
    d = subprocess.run(['diff', '-u', '--label', 'a/' + rel, '--label', 'b/' + rel, str(orig), str(p)],
                       capture_output=True).stdout
    with open(W / 'patches' / (name + '.patch'), 'ab') as f:
        f.write(d)
    orig.unlink()


def reset_patch(name):
    for p in (W / 'patches' / (name + '.patch'), W / 'logs' / (name + '.log')):
        if p.exists():
            p.unlink()


def install(src, name):
    dst = W / 'out' / name
    shutil.copyfile(src, dst)
    os.chmod(dst, 0o700)
    unstripped = W / 'out' / (name + '.debug')
    shutil.copyfile(src, unstripped)
    os.chmod(unstripped, 0o600)
    subprocess.run([CROSS + 'strip', str(dst)], check=True)
    return dst


# ---------------------------------------------------------------- odhcp6c
ODHCP6C_FLAGS = ['-std=gnu11', '-D_GNU_SOURCE', '-Os', '-Wall', '-Werror', '-Wextra',
                 '-Werror=implicit-function-declaration', '-Wformat', '-Werror=format-security',
                 '-Werror=format-nonliteral', '-Wimplicit-fallthrough=5', '-Wno-shadow=compatible-local',
                 '-Wno-unused-parameter', '-Wmissing-declarations', '-Wshadow=local']


def build_odhcp6c():
    reset_patch('odhcp6c')
    b = fresh('odhcp6c')
    inc = W / 'build/odhcp6c-inc/libubox'
    if inc.parent.exists():
        shutil.rmtree(inc.parent)
    inc.mkdir(parents=True)
    for f in ('md5.h', 'utils.h'):
        shutil.copyfile(W / 'src/libubox' / f, inc / f)
    objs = []
    srcs = ['src/config.c', 'src/dhcpv6.c', 'src/odhcp6c.c', 'src/ra.c', 'src/script.c']
    for s in srcs:
        o = b / (s[:-2] + '.o')
        run([CC, *ODHCP6C_FLAGS, '-I', inc.parent, '-isystem', UAPI, '-c', s, '-o', o], b, 'odhcp6c')
        objs.append(o)
    # libubox md5.c is compiled with the same warnings, but it is foreign code: no -Werror
    md5o = b / 'libubox-md5.o'
    run([CC, '-std=gnu11', '-D_GNU_SOURCE', '-Os', '-Wall', '-I', inc.parent, '-isystem', UAPI, '-c',
         W / 'src/libubox/md5.c', '-o', md5o], b, 'odhcp6c')
    run([CC, '-static', '-Os', *objs, md5o, '-o', b / 'odhcp6c', '-lresolv'], b, 'odhcp6c')
    install(b / 'odhcp6c', 'odhcp6c')
    print('ODHCP6C_OK', flush=True)


# ---------------------------------------------------------------- radvd
RADVD_BSD_OLD = b'#ifndef __FreeBSD__\n#include <bsd/string.h> // strlcpy\n#endif\n'
RADVD_BSD_NEW = (b'#if !defined(__FreeBSD__) && defined(__has_include)\n'
                 b'/* HG633: libbsd is only needed where libc lacks strlcpy; musl declares it in\n'
                 b' * <string.h> (_BSD_SOURCE/_GNU_SOURCE). The build uses\n'
                 b' * -Werror=implicit-function-declaration, so a libc without it still fails. */\n'
                 b'#if __has_include(<bsd/string.h>)\n#include <bsd/string.h> // strlcpy\n#endif\n#endif\n')


KIT = Path(__file__).resolve().parent
COMPAT = 'hg633-ppoll-compat.c'
RADVDUMP_OLD = b'printf("\\tAdvTimestamp \\"%lu secs, %hu fracs\\";\\n", secs, fracs);'
RADVDUMP_NEW = b'printf("\\tAdvTimestamp \\"%" PRIu64 " secs, %hu fracs\\";\\n", secs, fracs); /* HG633: 32-bit */'


def compat_obj(b, out, defines=()):
    run([CC, '-std=gnu11', '-Os', '-Wall', '-Wextra', '-Werror', *defines, '-isystem', UAPI, '-c',
         W / 'patches' / COMPAT, '-o', b / out], b, 'radvd')
    return out


def build_radvd():
    reset_patch('radvd')
    b = fresh('radvd-2.20')
    patch(b, 'radvd', 'includes.h', RADVD_BSD_OLD, RADVD_BSD_NEW)
    patch(b, 'radvd', 'radvdump.c', RADVDUMP_OLD, RADVDUMP_NEW)
    shutil.copyfile(KIT / COMPAT, W / 'patches' / COMPAT)
    e = env_base()
    e.update({'CFLAGS': '-Os -Werror=implicit-function-declaration',
              'CPPFLAGS': '-isystem ' + str(UAPI), 'LDFLAGS': '-static'})
    run(['sh', './configure', '--host=arm-linux-gnueabi', '--build=x86_64-pc-linux-gnu', '--prefix=/usr',
         '--sysconfdir=/etc', '--localstatedir=/var', '--without-check', '--without-systemdsystemunitdir',
         '--with-pidfile=/var/run/radvd.pid'], b, 'radvd', e)
    cfg = (b / 'config.log').read_text(errors='replace')
    (W / 'logs/radvd-config.log').write_text(cfg)
    if 'ac_cv_func_ppoll=yes' not in cfg:
        die('radvd configure did not select ppoll; the 2.6.30 compat would be bypassed')
    obj = compat_obj(b, 'hg633-ppoll-compat.o')
    run(['make', '-j2', 'V=1', 'LIBS=' + obj], b, 'radvd', e)
    for f in ('radvd', 'radvdump'):
        install(b / f, f)
    if b'hg633-ppoll-compat-1' not in (W / 'out/radvd.debug').read_bytes():
        die('ppoll compat not linked into radvd')
    # test-only variants (tests/, never out/): fallback forced, and plain-musl-on-2.6.30 simulation
    for name, defs in (('radvd-ppoll-fallback-forced', ['-DHG633_PPOLL_FORCE_FALLBACK']),
                       ('radvd-unpatched-2.6.30-sim', ['-DHG633_PPOLL_SIMULATE_ENOSYS'])):
        o = compat_obj(b, name + '.o', defs)
        (b / 'radvd').unlink()
        run(['make', 'V=1', 'LIBS=' + o, 'radvd'], b, 'radvd', e)
        shutil.copyfile(b / 'radvd', W / 'tests' / name)
        os.chmod(W / 'tests' / name, 0o700)
    (b / 'radvd').unlink()
    run(['make', 'V=1', 'LIBS=' + obj, 'radvd'], b, 'radvd', e)
    if sha(b / 'radvd') != sha(W / 'out/radvd.debug'):
        die('radvd relink is not reproducible')
    print('RADVD_OK', flush=True)


# ---------------------------------------------------------------- ip6tables
def build_ip6tables():
    reset_patch('ip6tables')
    b = fresh('iptables-1.4.6')
    # musl is a modern libc, not libc5: take the libc header branch (same intent as OpenWrt's
    # musl fix for iptables). Without it, kernel <linux/if.h>/<linux/ip.h> clash with musl.
    patch(b, 'ip6tables', 'include/libiptc/ipt_kernel_headers.h',
          b'#if defined(__GLIBC__) && __GLIBC__ == 2\n',
          b'#if (defined(__GLIBC__) && __GLIBC__ == 2) || defined(__HG633_MUSL__) /* HG633: musl libc */\n')
    e = env_base()
    # iptables 1.4.6 ships pre-UAPI include/linux/types.h; __KERNEL_STRICT_NAMES keeps it from
    # redefining libc's fd_set/dev_t/... (same convention as iproute2 2.6.29). The extensions
    # GNUmakefile ignores CPPFLAGS, so the UAPI include goes into CFLAGS as well.
    flags = '-D__HG633_MUSL__ -D__KERNEL_STRICT_NAMES -isystem ' + str(UAPI)
    e.update({'CFLAGS': '-Os ' + flags, 'CPPFLAGS': flags, 'LDFLAGS': '-static'})
    run(['sh', './configure', '--host=arm-linux-gnueabi', '--build=x86_64-pc-linux-gnu', '--prefix=/usr',
         '--enable-static', '--disable-shared', '--disable-ipv4', '--enable-ipv6', '--disable-libipq',
         '--disable-devel'], b, 'ip6tables', e)
    mk = ['make', '-j2', 'V=1', 'pfx_build_mod=' + IPT_PFX, 'pf6_build_mod=' + IPT_PF6, 'pf4_build_mod=']
    run(mk, b, 'ip6tables', e)
    out = b / 'ip6tables-multi'
    if not out.is_file():
        die('ip6tables-multi not produced')
    install(out, 'ip6tables-multi')
    print('IP6TABLES_OK', flush=True)


# ---------------------------------------------------------------- iproute2 ip
IPR_COMPAT = (b'#include <linux/types.h>\n#ifndef __aligned_u64\n'
              b'#define __aligned_u64 __u64 __attribute__((aligned(8)))\n#endif\n')


def build_ip():
    reset_patch('iproute2')
    b = fresh('iproute2-2.6.29-1')
    (b / 'include/hg633-musl-compat.h').write_bytes(IPR_COMPAT)
    d = subprocess.run(['diff', '-u', '--label', 'a/include/hg633-musl-compat.h', '--label',
                        'b/include/hg633-musl-compat.h', '/dev/null', str(b / 'include/hg633-musl-compat.h')],
                       capture_output=True).stdout
    (W / 'patches/iproute2.patch').write_bytes(d)
    opts = ('-D_GNU_SOURCE -D__GLIBC__=2 -D__KERNEL_STRICT_NAMES -include sys/types.h -include sys/param.h '
            '-include stdio.h -include stdlib.h -include string.h -include limits.h -include asm/param.h '
            '-include ' + str(b / 'include/hg633-musl-compat.h') + ' -Os -fcommon -isystem ' + str(UAPI))
    e = env_base()
    run(['sh', './configure'], b, 'iproute2', e)
    args = ['make', '-j2', 'CC=' + str(CC), 'AR=' + CROSS + 'ar', 'CCOPTS=' + opts, 'SHARED_LIBS=no',
            'LDFLAGS=-static', 'SUBDIRS=lib ip']
    run(args, b, 'iproute2', e)
    # the file MUST be invoked with basename "ip": ip.c treats any longer argv0 as "ip<object>"
    # (strlen(basename) > 2 -> do_cmd(basename + 2)), e.g. "hg633-ip" -> object "633-ip".
    # Install it as <private dir>/ip (e.g. /usr/lib/hg633-ipv6/ip), not over the live ip.
    install(b / 'ip/ip', 'ip')
    print('IP_OK', flush=True)


# ---------------------------------------------------------------- manifest
def manifest():
    os.environ['LC_ALL'] = 'C'  # readelf/file messages are matched below (VM locale is tr_TR)
    m = {}
    for p in sorted((W / 'out').iterdir()):
        if p.name.endswith('.debug'):
            continue
        ro = subprocess.check_output([CROSS + 'readelf', '-hlA', str(p)], text=True)
        dyn = subprocess.run([CROSS + 'readelf', '-d', str(p)], capture_output=True, text=True).stdout
        m[p.name] = {
            'vm_path': str(p), 'bytes': p.stat().st_size, 'sha256': sha(p),
            'unstripped_sha256': sha(str(p) + '.debug'),
            'file': subprocess.check_output(['file', '-b', str(p)], text=True).strip(),
            'interp_present': 'INTERP' in ro, 'dynamic_section': 'There is no dynamic section' not in dyn,
            'arm_attributes': [l.strip() for l in ro.splitlines() if l.strip().startswith('Tag_')],
            'flags': [l.strip() for l in ro.splitlines() if 'Flags:' in l],
        }
        ok = ('ELF 32-bit LSB' in m[p.name]['file'] and 'ARM' in m[p.name]['file'] and
              'statically linked' in m[p.name]['file'] and not m[p.name]['interp_present'] and
              not m[p.name]['dynamic_section'])
        m[p.name]['static_arm_eabi_ok'] = ok
        if not ok:
            die('%s is not a static ARM ELF32: %s' % (p.name, m[p.name]['file']))
    (W / 'meta/manifest.json').write_text(json.dumps(m, indent=2) + '\n')
    print(json.dumps({k: {x: v[x] for x in ('bytes', 'sha256', 'static_arm_eabi_ok')} for k, v in m.items()},
                     indent=1), flush=True)


def main():
    os.environ['LC_ALL'] = 'C'
    steps = sys.argv[1:] or ['all']
    if steps == ['all']:
        steps = ['prepare', 'odhcp6c', 'radvd', 'ip6tables', 'ip', 'manifest']
    _l = lock()
    fns = {'prepare': prepare, 'odhcp6c': build_odhcp6c, 'radvd': build_radvd, 'ip6tables': build_ip6tables,
           'ip': build_ip, 'manifest': manifest}
    for s in steps:
        if s not in fns:
            die('unknown step ' + s)
        fns[s]()


if __name__ == '__main__':
    main()
