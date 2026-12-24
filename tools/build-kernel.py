#!/usr/bin/env python3
"""Build the HG633 #52 kernel, its modules and the MAIN boot files from source.

    python3 tools/build-kernel.py --base inputs/base --work build/kernel

1. unpacks linux/2.6.30 from the source archive that
   tools/fetch-inputs.py --kernel downloads, or from Huawei's original GPL
   package (--source); both are SHA256 pinned,
2. applies kernel/overlay (every file is checked before and after),
3. takes the credential-free initramfs of the base release (public asset),
4. compiles zImage and the in-tree modules, then kernel/modules,
5. packs uImage, MAIN boot (JFFS2) and MAIN tag.

It never accesses a device. The closed vendor modules (hi_*, rtl8192cd, tri_*)
are not compiled: their sources were never released. They stay as they are in
the initramfs and DATA root of the base release.
"""
from pathlib import Path
import argparse, hashlib, json, os, re, runpy, shutil, subprocess, sys, tarfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import hg633_boot as bootfmt

HUAWEI_SHA256 = 'd53c2562d9e86c3789a41fd82c169417a49f002257fdfb15613bcc62bd7c1cbe'
PREFIX = 'HUAWEI HG633 Open source software package/linux/2.6.30/'
# The same kernel tree in this project's published source archive. It already
# holds part of the overlay and lacks firmware/, which this kernel does not use.
PUBLISHED_SHA256 = '5f0a4e1b4b2a87d5c4ca973b7df4c32b37ec6f985c0c4185a2c52551b823e826'
PUBLISHED_PREFIX = 'hg633-opkg-sources/linux-baseline/'
CROSS = 'arm-linux-gnueabi-'
IDENTITY = dict(KBUILD_BUILD_VERSION='52', KBUILD_BUILD_TIMESTAMP='Wed Nov 4 08:15:09 +03 2026',
                KBUILD_BUILD_USER='dragon', KBUILD_BUILD_HOST='dragon-virtual-machine')
# Same compiler release, whatever the Ubuntu package revision: the modem compares
# the whole version line with the package catalog.
COMPILER = 'gcc version 11.4.0 (Ubuntu 11.4.0-1ubuntu1~22.04.3) '
GZIP_TIME = 0x6b097cad  # time stamp inside zImage, fixed so that builds are repeatable
sha = lambda b: hashlib.sha256(b).hexdigest()


def file_sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def fix_identity(kernel):
    version = subprocess.check_output([CROSS + 'gcc', '-dumpfullversion'], text=True).strip()
    if version != '11.4.0':
        print('NOTE: tested with GCC 11.4.0, this is ' + version + '. The kernel identity will differ, so the '
              'signed package feed will not accept this kernel.')
        return
    p = kernel / 'scripts/mkcompile_h'; text = p.read_text()
    old = "`$CC -v 2>&1 | tail -n 1`"
    assert text.count(old) == 1, 'scripts/mkcompile_h'
    p.write_text(text.replace(old, "'" + COMPILER + "'"))


def need_tools():
    tools = [CROSS + 'gcc', CROSS + 'ld', CROSS + 'strings', 'make', 'gcc', 'patch', 'mkimage', 'mkfs.jffs2']
    missing = [t for t in tools if not shutil.which(t)]
    if missing:
        sys.exit('Missing tools: ' + ', '.join(missing) + '\nUbuntu 22.04: sudo apt install build-essential patch '
                 'gcc-11-arm-linux-gnueabi gcc-arm-linux-gnueabi u-boot-tools mtd-utils')


def members(package):
    """(tar member, path, data) of every kernel source file; compiled files are left out."""
    digest = file_sha(package)
    if digest == HUAWEI_SHA256:
        prefix = PREFIX
    elif digest == PUBLISHED_SHA256:
        prefix = PUBLISHED_PREFIX
    else:
        sys.exit('Unexpected kernel package: sha256 ' + digest)
    output = ('.o', '.ko', '.cmd', '.mod.c', '.order', '.symvers', '.a')
    built = {'vmlinux', 'System.map', 'arch/arm/boot/Image', 'arch/arm/boot/zImage', 'arch/arm/boot/compressed/piggy.gz', '.version',
             'arch/arm/kernel/asm-offsets.s', 'arch/arm/kernel/vmlinux.lds', 'include/asm-arm/asm-offsets.h',
             'include/linux/compile.h', 'kernel/bounds.s', 'kernel/fork.s', 'scripts/mod/elfconfig.h'}
    with tarfile.open(package, 'r|*') as t:
        for m in t:
            name = m.name[2:] if m.name.startswith('./') else m.name
            rel = name[len(prefix):]
            if not name.startswith(prefix) or not rel or '..' in Path(rel).parts or rel.startswith('/') or m.isdev():
                continue
            if m.issym() and (Path(m.linkname).is_absolute() or '..' in Path(m.linkname).parts):
                continue  # driver, package: parts of Huawei's SDK that are not in the package
            data = t.extractfile(m).read() if m.isfile() else None
            if data is not None and (rel.endswith(output) or Path(rel).name.startswith('.tmp_') or '.before-' in rel or rel.endswith('.orig') or rel in built or data[:4] == b'\x7fELF' or data[:8] == b'!<arch>\n'):
                continue
            yield m, rel, data


def extract(package, kernel):
    for m, rel, data in members(package):
        path = kernel / rel; path.parent.mkdir(parents=True, exist_ok=True)
        if m.isdir():
            path.mkdir(exist_ok=True)
        elif m.issym():
            path.symlink_to(m.linkname)
        elif data is not None:
            path.write_bytes(data); path.chmod(m.mode & 0o755 | 0o600); os.utime(path, (m.mtime, m.mtime))


def overlay(kernel, published):
    manifest = json.loads((ROOT / 'kernel/overlay-manifest.json').read_text())
    for name, row in manifest['files'].items():
        data = (ROOT / 'kernel/overlay' / name).read_bytes(); target = kernel / name
        assert sha(data) == row['sha256'], 'Overlay file differs from its manifest: ' + name
        actual = sha(target.read_bytes()) if target.is_file() else None
        # The published archive as a whole is pinned; some of these files are already changed there.
        assert published or actual == row['baseline_sha256'], 'Unexpected vendor source: ' + name
        target.parent.mkdir(parents=True, exist_ok=True); target.write_bytes(data)


def closed_objects(kernel, uimage):
    """Two Huawei objects without source: taken from the published kernel itself."""
    image = bootfmt.kernel_image(uimage); restore = runpy.run_path(str(ROOT / 'tools/make-object-recipe.py'))['restore']
    for p in sorted((ROOT / 'kernel/closed-objects').glob('*.json')):
        recipe = json.loads(p.read_text())
        assert recipe['uImage_sha256'] == sha(uimage), p.name + ' belongs to another base release'
        (kernel / recipe['object']).write_bytes(restore(recipe, image))


def run(command, log, env=None):
    with open(log, 'ab') as f:
        r = subprocess.run(command, stdout=f, stderr=subprocess.STDOUT, env=env)
    if r.returncode:
        print(Path(log).read_text(errors='replace')[-3000:]); sys.exit('Build failed, see ' + str(log))


def compile_kernel(kernel, cpio, log, jobs):
    config = (kernel / '.config').read_text()
    config, n = re.subn(r'^CONFIG_INITRAMFS_SOURCE=.*$', 'CONFIG_INITRAMFS_SOURCE="' + str(cpio) + '"', config, flags=re.M)
    assert n == 1
    (kernel / '.config').write_text(config)
    base = ['make', '-C', str(kernel), 'ARCH=arm', 'CROSS_COMPILE=' + CROSS, 'CONFIG_BUILD_CUSTOM_FMC_PRODUCT=y',
            'STAGING_INC_DIR=' + str(kernel / 'include'), 'HOSTCFLAGS=-O2 -fcommon', 'LDFLAGS_BUILD_ID=']
    run(base + ['-j' + str(jobs), 'zImage', 'modules'], log, dict(os.environ, **IDENTITY))
    assert (kernel / '.config').read_text() == config, 'The kernel configuration changed during the build'
    return base


def vendor_symbols(cpio, work):
    """Export list of the closed vendor modules, read from the modules themselves."""
    rows = set(); d = work / 'vendor-modules'; d.mkdir()
    for name, data in bootfmt.cpio_files(cpio):
        if name.startswith('vendor/modules/') and name.endswith('.ko'):
            p = d / Path(name).name; p.write_bytes(data)
            for line in subprocess.check_output([CROSS + 'nm', '--defined-only', str(p)], text=True).splitlines():
                m = re.search(r' [A-Za-z] __ksymtab_(.*)$', line)
                if m:
                    rows.add('0x00000000\t' + m[1] + '\t' + p.name + '\tEXPORT_SYMBOL')
    out = work / 'vendor.symvers'; out.write_text('\n'.join(sorted(rows)) + '\n'); return out


def compile_modules(kernel, base, work, log, vendor):
    """External modules: kernel/modules/modules.json says where each file comes from."""
    result = {}
    for name, row in json.loads((ROOT / 'kernel/modules/modules.json').read_text())['modules'].items():
        d = work / 'modules' / name; d.mkdir(parents=True)
        for dest, origin in row['files'].items():
            kind, path = origin.split(':', 1)
            data = (ROOT / path if kind == 'repo' else kernel / path).read_bytes()
            if kind == 'kernel-lf':
                data = data.replace(b'\r\n', b'\n')
            (d / dest).parent.mkdir(parents=True, exist_ok=True); (d / dest).write_bytes(data)
        for p in row.get('patches', []):
            run(['patch', '--binary', '-d', str(d), '-p1', '--fuzz=0', '-i', str(ROOT / p)], log)
        for f, digest in row.get('patched_sha256', {}).items():
            assert sha((d / f).read_bytes()) == digest, 'Patched source differs: ' + f
        extra = ['KBUILD_EXTRA_SYMBOLS=' + str(vendor)] if row.get('vendor_symbols') else []
        run(base + row.get('make', []) + extra + ['M=' + str(d), 'modules'], log)
        for built, installed in row['outputs'].items():
            for path in installed:
                result[path] = d / built
    return result


def build(source, work, base, jobs):
    need_tools(); work = work.resolve(); assert not work.exists() or not any(work.iterdir()), 'Use an empty work directory'
    work.mkdir(parents=True, exist_ok=True); kernel = work / 'kernel'; kernel.mkdir(); log = work / 'build.log'
    print('1/5 Huawei kernel source'); extract(source, kernel)
    print('2/5 HG633 overlay'); overlay(kernel, file_sha(source) == PUBLISHED_SHA256); fix_identity(kernel)
    print('3/5 initramfs and closed objects of the base release')
    uimage = (base / 'HG633-clean-52.uImage').read_bytes(); cpio = work / 'initramfs.cpio'
    cpio.write_bytes(bootfmt.initramfs(uimage)); closed_objects(kernel, uimage)
    print('4/5 kernel and modules (log: ' + str(log) + ')')
    make = compile_kernel(kernel, cpio, log, jobs)
    modules = compile_modules(kernel, make, work, log, vendor_symbols(cpio.read_bytes(), work))
    for path, source in json.loads((ROOT / 'kernel/modules/modules.json').read_text())['in_tree'].items():
        modules[path] = kernel / source
    print('5/5 MAIN boot files')
    out = work / 'out'; (out / 'modules').mkdir(parents=True)
    for path, source in modules.items():
        dest = out / 'modules' / path; dest.parent.mkdir(parents=True, exist_ok=True); shutil.copyfile(source, dest)
    zimage = bytearray((kernel / 'arch/arm/boot/zImage').read_bytes()); at = zimage.index(b'\x1f\x8b\x08\0')
    zimage[at + 4:at + 8] = GZIP_TIME.to_bytes(4, 'little'); zimage = bytes(zimage)
    banner = [s for s in subprocess.check_output([CROSS + 'strings', str(kernel / 'vmlinux')], text=True).splitlines()
              if s.startswith('Linux version 2.6.30 ')]
    assert len(banner) == 1; (out / 'kernel-version').write_text(banner[0] + '\n')
    shutil.copyfile(kernel / 'Module.symvers', out / 'Module.symvers')
    released = bootfmt.zimage(uimage)
    if zimage == released:  # same kernel: the published boot files are exactly this build
        for name in ['HG633-clean-52.uImage', 'HG633-clean-MAIN-boot.bin', 'HG633-clean-MAIN-tag.bin']:
            shutil.copyfile(base / name, out / name)
    else:
        bootfmt.package(zimage, (base / 'HG633-clean-MAIN-tag.bin').read_bytes(), out, stamp=bootfmt.stamp(uimage))
    report = {'kernel': banner[0], 'zImage_identical_to_base_release': zimage == released,
              'files': {p.relative_to(out).as_posix(): sha(p.read_bytes()) for p in sorted(out.rglob('*')) if p.is_file()}}
    (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({k: v for k, v in report.items() if k != 'files'}, indent=2)); print('Output: ' + str(out))
    return report


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--source', type=Path, help="kernel source; default: the archive in --base")
    p.add_argument('--work', type=Path, required=True, help='new directory, about 1.5 GB')
    p.add_argument('--base', type=Path, required=True, help='directory filled by tools/fetch-inputs.py')
    p.add_argument('--jobs', type=int, default=os.cpu_count() or 2)
    a = p.parse_args(); build(a.source or a.base / 'hg633-opkg-sources-20261031.tar.gz', a.work, a.base, a.jobs)
