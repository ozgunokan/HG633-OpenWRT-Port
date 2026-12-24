#!/usr/bin/env python3
"""Build HG633 firmware from a clone of this repository.

    python3 tools/fetch-inputs.py inputs/base
    python3 tools/build.py --base inputs/base --output build/firmware

Pages, scripts and settings models come from this repository. Native programs,
kernel modules and vendor drivers come from the public base release, each one
checked against its pinned SHA256. With --kernel (output of
tools/build-kernel.py) the kernel, boot files and modules are your own build;
with --native DIR any file under DIR (same paths as on the modem) replaces the
one of the base release.

The result is a complete set: update packages for the Firmware page, the
MAIN boot files and the DATA root of a first installation. Nothing is flashed
or uploaded, and no personal data is involved.
"""
from pathlib import Path
import argparse, datetime, hashlib, io, json, re, runpy, shutil, subprocess, sys, tarfile, tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import hg633_boot as bootfmt

sha = lambda b: hashlib.sha256(b).hexdigest()
FILE_LIST = 'usr/share/hg633-routing/factory-files.json'
KERNEL_ID = 'usr/share/hg633-routing/ipv6-kernel-version'


def load_base(directory):
    base = json.loads((ROOT / 'main/base-release.json').read_text())
    for name, row in base['files'].items():
        path = directory / name
        if not path.is_file() or sha(path.read_bytes()) != row['sha256']:
            sys.exit('Missing or different: ' + str(path) + '\nRun: python3 tools/fetch-inputs.py ' + str(directory))
    files = {}
    with tarfile.open(directory / 'HG633-clean-DATA-root.tar.gz') as t:
        for m in t:
            if m.isfile():
                files[m.name] = t.extractfile(m).read()
    return base, files


def make_payload(out, base, files, native, kernel, work):
    """All files a firmware package may contain, from pinned or reviewed sources only."""
    def put(name, data):
        p = out / name; p.parent.mkdir(parents=True, exist_ok=True); p.write_bytes(data)
    pins = {r['path'][len('main/payload/'):]: r['sha256'] for r in json.loads((ROOT / 'main/required-local-files.json').read_text())['files']}
    pins.update(base['kept_files'])
    replaced = {}
    for tree in [kernel / 'modules' if kernel else None, native]:
        if tree:
            for p in sorted(tree.rglob('*')):
                if p.is_file():
                    replaced[p.relative_to(tree).as_posix()] = p.read_bytes()
    for name, digest in pins.items():
        if name in base['root_only']:
            continue
        if name in replaced:
            put(name, replaced.pop(name)); continue
        assert name in files, 'Not in the base release, use --native: ' + name
        assert sha(files[name]) == digest, 'The base release has another version, use --native: ' + name
        put(name, files[name])
    if replaced:
        sys.exit('These files are not part of the firmware: ' + ', '.join(sorted(replaced)))
    source = ROOT / 'main/payload'
    for p in sorted(source.rglob('*')):
        if p.is_file() and '__pycache__' not in p.parts and p.relative_to(source).as_posix() not in pins:
            put(p.relative_to(source).as_posix(), p.read_bytes())
    for name, origin in base['component_files'].items():
        put(name, (ROOT / origin).read_bytes())
    overlay = work / 'ipv6-overlay'
    subprocess.run([sys.executable, str(ROOT / 'tools/ipv6/prepare-integration-overlay.py'), '--output', str(overlay)],
                   check=True, stdout=subprocess.DEVNULL)
    for name in json.loads((overlay / 'overlay-manifest.json').read_text())['files']:
        put(name, (overlay / name).read_bytes())


def clean_base_root(source, target):
    """Base root without the settings and the start hook that build-clean-root.py adds again."""
    hook = b'/bin/sh /usr/sbin/hg633-firstboot > /tmp/hg633-firstboot.log 2>&1 || echo HG633_FIRSTBOOT_KEY_FAILED > /dev/console\n    '
    keep = {'etc/hg633/network-start.sh', 'etc/hg633/storage-release', 'etc/hg633/sqm-kernel-ready'}
    with tarfile.open(source) as old, tarfile.open(target, 'w:gz', compresslevel=1) as new:
        for m in old:
            if m.name.startswith('etc/hg633/') and m.name not in keep:
                continue
            data = old.extractfile(m).read() if m.isfile() else None
            if m.name == 'etc/hg633/network-start.sh':
                assert data.count(hook) == 1; data = data.replace(hook, b''); m.size = len(data)
            new.addfile(m, io.BytesIO(data) if data is not None else None)


def build(basedir, output, label, date, kernel, native):
    if output.exists():
        sys.exit('Use a new output directory: ' + str(output))
    base, files = load_base(basedir)
    output.mkdir(parents=True)
    with tempfile.TemporaryDirectory(dir=output) as temp:
        work = Path(temp); payload = work / 'payload'; make_payload(payload, base, files, native, kernel, work)
        boot = kernel if kernel else basedir
        bootfmt.check_tag((boot / 'HG633-clean-MAIN-tag.bin').read_bytes(), (boot / 'HG633-clean-MAIN-boot.bin').read_bytes())
        version = (kernel / 'kernel-version').read_text() if kernel else json.loads((basedir / 'catalog.json').read_text())['kernel'] + '\n'
        (work / 'kernel-version').write_text(version); (payload / KERNEL_ID).write_text(version)
        # Firmware file list: used by the factory reset on the modem.
        firmware = runpy.run_path(str(ROOT / 'main/firmware-package.py')); app = runpy.run_path(str(ROOT / 'main/application-package.py'))
        names = [p.relative_to(payload).as_posix() for p in sorted(payload.rglob('*')) if p.is_file()]
        listed = {n: sha((payload / n).read_bytes()) for n in names if firmware['allowed'](n, app['allowed'])}
        if len(listed) > 255:
            sys.exit('%d firmware files; the updater on the modem accepts 255 plus the file list' % len(listed))
        release = label + '-52-' + date
        (payload / FILE_LIST).write_text(json.dumps({'format': 1, 'release': release, 'files': listed}, sort_keys=True, separators=(',', ':')) + '\n')
        tag = basedir / 'HG633-clean-MAIN-tag.bin'

        def package(source_kernel, name, target):
            return firmware['build'](payload, ROOT / 'main', boot / 'HG633-clean-MAIN-boot.bin', boot / 'HG633-clean-MAIN-tag.bin',
                                     tag, source_kernel, version, name, target)
        # The package builder compares its input with a reviewed firmware; here
        # that is the firmware of this same build, whose sources were pinned above.
        review = package((ROOT / 'main/kernel-id.txt').read_text(), release, work / 'candidate.bin')
        view = work / 'repo'; (view / 'components/ipv6-integration').mkdir(parents=True)
        (view / 'components/ipv6-integration/manifest.json').write_text(json.dumps({'private_firmware_matching_live_payload': review}))
        for name in ['main', 'tools']:
            (view / name).symlink_to(ROOT / name)
        feed = runpy.run_path(str(ROOT / 'tools/build-opkg-feed.py'))
        feed['build'](payload, view, output / 'packages', version, basedir / 'catalog.json', work / 'candidate.bin')
        for target, source_kernel in [('from49', (ROOT / 'main/kernel-id.txt').read_text()), ('from52', version)]:
            path = output / ('HG633-clean-52-' + target + '.bin')
            package(source_kernel, 'clean-52-' + label + '-' + target, path); path.with_suffix('.json').unlink()
        clean_base_root(basedir / 'HG633-clean-DATA-root.tar.gz', work / 'base-root.tar.gz')
        root = runpy.run_path(str(ROOT / 'tools/build-clean-root-maintenance.py'))['build'](
            work / 'base-root.tar.gz', payload, ROOT, output / 'packages/catalog.unsigned.json', work / 'kernel-version', work / 'root')
        shutil.copyfile(root, output / 'HG633-clean-DATA-root.tar.gz')
        for name in ['HG633-clean-52.uImage', 'HG633-clean-MAIN-boot.bin', 'HG633-clean-MAIN-tag.bin']:
            shutil.copyfile(boot / name, output / name)
        for name in ['hg633-sha256', 'hg633-main-flash']:
            shutil.copyfile(payload / 'usr/sbin' / name, output / name)
    sums = {p.name: sha(p.read_bytes()) for p in sorted(output.iterdir()) if p.is_file()}
    (output / 'SHA256SUMS').write_text(''.join(v + '  ' + n + '\n' for n, v in sums.items()))
    print('\n' + release + ': ' + str(len(listed) + 1) + ' firmware files')
    print((output / 'SHA256SUMS').read_text()); return sums


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--base', type=Path, required=True); p.add_argument('--output', type=Path, required=True)
    p.add_argument('--label', default='local', help='release label shown on the modem')
    p.add_argument('--date', default=datetime.date.today().strftime('%Y%m%d'))
    p.add_argument('--kernel', type=Path, help='out directory of tools/build-kernel.py'); p.add_argument('--native', type=Path)
    a = p.parse_args(); assert re.fullmatch(r'[A-Za-z0-9_.]{1,24}', a.label) and re.fullmatch(r'\d{8}', a.date)
    build(a.base.resolve(), a.output.resolve(), a.label, a.date, a.kernel and a.kernel.resolve(), a.native and a.native.resolve())
