"""Build a private dual-stack Zapret bundle using retained local build inputs.

No device access, installation or firmware flashing. This requires the documented
private #52 kernel, cached musl/iptables sources and static Zapret dependencies.
"""
from pathlib import Path
import argparse, hashlib, importlib.util, json, os, shutil, subprocess


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    for key in ('project', 'kernel', 'output'):
        ap.add_argument('--'+key, type=Path, required=True)
    a = ap.parse_args()
    repo = Path(__file__).resolve().parents[2]
    out, kernel = a.output.resolve(), a.kernel.resolve()
    assert not out.exists(), 'Use a new private output directory'
    inputs = {n: sha(kernel/n) for n in ('.config', 'Module.symvers', 'arch/arm/boot/zImage')}
    assert b'CONFIG_IPV6=y' in (kernel/'.config').read_bytes()
    out.mkdir(parents=True)
    source_files = {}

    def copy_source(src, dst):
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dst)
        source_files[src.relative_to(repo).as_posix()] = sha(src)

    copy_source(repo/'components/ipv6-integration/zapret-mark6.c', out/'hg633_zapret_mark6.c')
    (out/'Makefile').write_text('obj-m += hg633_zapret_mark6.o\n')
    cmd = ['make', '-C', str(kernel), 'ARCH=arm', 'CROSS_COMPILE=arm-linux-gnueabi-',
           'STAGING_INC_DIR='+str(kernel/'include'), 'HOSTCFLAGS=-O2 -fcommon',
           'LDFLAGS_BUILD_ID=', 'M='+str(out), '-j2', 'modules']
    with (out/'module-build.log').open('wb') as log:
        subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, check=True)
    assert 'undefined!' not in (out/'module-build.log').read_text(errors='replace')
    exports = {line.split()[1] for line in (kernel/'Module.symvers').read_text().splitlines() if len(line.split()) > 1}
    imports = subprocess.check_output(['arm-linux-gnueabi-nm', '--undefined-only', str(out/'hg633_zapret_mark6.ko')], text=True)
    assert not {line.split()[-1] for line in imports.splitlines()} - exports
    zroot = repo/'components/zapret-backfire'
    for src in (zroot/'upstream/zapret-ef637c48-patched/nfq').rglob('*'):
        if src.is_file():
            copy_source(src, out/'nfq'/src.relative_to(zroot/'upstream/zapret-ef637c48-patched/nfq'))
    for src in (zroot/'compat').rglob('*'):
        if src.is_file():
            copy_source(src, out/'compat'/src.relative_to(zroot/'compat'))
    stage = a.project/'hg633-zapret-stage'
    pfx = stage/'rebuild-work/armv7/sysroot'
    dependency_hashes = {str(p.relative_to(pfx)): sha(p) for p in sorted(pfx.rglob('*')) if p.is_file()}
    env = dict(os.environ, PYTHONPATH=str(stage/'python-deps'))
    cmd = ['make', '-C', str(out/'nfq'), '-B',
           'CC=python3 -m ziglang cc -target arm-linux-musleabi -mcpu=cortex_a9',
           'CFLAGS=-std=gnu99 -Os -I'+str(out/'compat')+' -I'+str(pfx/'include')+
           ' -DZAPRET_GH_VER=72.20260307-backfire-ipv6 -DZAPRET_GH_HASH=ef637c482c7e64f3063f35dc2b10201e98d18e6d',
           'LDFLAGS=-static -L'+str(pfx/'lib')]
    with (out/'nfq-build.log').open('wb') as log:
        subprocess.run(cmd, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
    builder = repo/'tools/ipv6/userspace/build-ipv6-userspace-claude.py'
    spec = importlib.util.spec_from_file_location('userspace', builder)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    assert sha(mod.ARCHIVES['iptables-1.4.6']['file']) == mod.ARCHIVES['iptables-1.4.6']['sha256']
    old = mod.W
    mod.W = out/'userspace'
    for name in ('build', 'patches', 'logs', 'out'):
        (mod.W/name).mkdir(parents=True)
    (mod.W/'src').symlink_to(old/'src', target_is_directory=True)
    mod.build_ip6tables()
    source_files[builder.relative_to(repo).as_posix()] = sha(builder)
    for n, digest in inputs.items():
        assert sha(kernel/n) == digest, 'Kernel input changed: '+n
    files = {}
    for name in ('nfq/nfqws', 'hg633_zapret_mark6.ko', 'userspace/out/ip6tables-multi'):
        p = out/name
        files[name] = {'sha256': sha(p), 'bytes': p.stat().st_size}
    report = {'kernel_version': (kernel.parent/'kernel-version').read_text().strip(),
              'kernel_inputs': inputs, 'source_files': source_files,
              'dependency_hashes': dependency_hashes, 'files': files,
              'status': 'PRIVATE_BUILD_NOT_INSTALLED_OR_HARDWARE_TESTED'}
    (out/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps({'status': report['status'], 'files': files}, indent=2))


if __name__ == '__main__':
    main()
