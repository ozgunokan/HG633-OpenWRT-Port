"""Build the #52 MAIN boot with storage-extension support.

Same kernel code and identity (only INITRAMFS_SOURCE changes, through
tools/build-clean-bootstrap.py). The initramfs gains the extension-aware
hg633_data_ubi.ko, keeps the previous driver as hg633_data_ubi_std.ko for the
fallback path, and adds /sbin/hg633-ubi-grow and the new storage-prepare.sh.
Then it is packaged exactly like the reviewed boot (uImage in the Hi-Boot
compatible JFFS2, vendor tag with new length/CRC). Builds only; no device I/O.
"""
from pathlib import Path
import argparse, hashlib, importlib.util, json, shlex, shutil, struct, subprocess, zlib

h = Path.home() / 'hg633'
sha = lambda p: hashlib.sha256(Path(p).read_bytes()).hexdigest()


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m


def build(base, driver, grow, prepare, out):
    assert not out.exists(), 'Use a new output directory'
    src = out.parent / (out.name + '-source'); assert not src.exists()
    src.mkdir(parents=True)
    subprocess.run(['cp', '-a', '--reflink=auto', str(base / 'kernel'), str(src / 'kernel')], check=True)
    shutil.copyfile(base / 'kernel-version', src / 'kernel-version')
    rows = {}
    for line in (base / 'initramfs.list').read_text().splitlines():
        if line.strip() and not line.startswith('#'):
            r = shlex.split(line); rows[r[1]] = r
    old_driver = Path(rows['/lib/modules/hg633_data_ubi.ko'][2])
    assert sha(old_driver) == '1ac672ed3c47c384db30d185cdf38add7415202197acdb384c395f4ce0ee63b5'
    stage = src / 'inputs'; stage.mkdir()
    for name, path in [('hg633_data_ubi.ko', driver), ('hg633_data_ubi_std.ko', old_driver), ('hg633-ubi-grow', grow), ('storage-prepare.sh', prepare)]:
        shutil.copyfile(path, stage / name)
    rows['/lib/modules/hg633_data_ubi.ko'][2] = str(stage / 'hg633_data_ubi.ko')
    rows['/lib/modules/hg633_data_ubi_std.ko'] = ['file', '/lib/modules/hg633_data_ubi_std.ko', str(stage / 'hg633_data_ubi_std.ko'), '0644', '0', '0']
    rows['/sbin/hg633-ubi-grow'] = ['file', '/sbin/hg633-ubi-grow', str(stage / 'hg633-ubi-grow'), '0755', '0', '0']
    rows['/etc/hg633/storage-prepare.sh'][2] = str(stage / 'storage-prepare.sh')
    (src / 'initramfs.list').write_text('\n'.join(' '.join(shlex.quote(x) for x in v) for _, v in sorted(rows.items(), key=lambda kv: (kv[0].count('/'), kv[0]))) + '\n')
    module('clean_bootstrap', h / 'HG633-OpenWRT-Port/tools/build-clean-bootstrap.py').build(src, out)
    # Package like the reviewed boot (tools/ipv6/package-prebuilt.py).
    zimage = out / 'kernel/arch/arm/boot/zImage'; boot = out / 'boot'; boot.mkdir()
    image = boot / 'hg633-ipv6-52.uImage'
    subprocess.run(['mkimage', '-A', 'arm', '-O', 'linux', '-T', 'kernel', '-C', 'none', '-a', '0x81208000', '-e', '0x81208000', '-n', 'HG633-IPv6-52', '-d', str(zimage), str(image)], check=True, capture_output=True)
    raw = image.read_bytes(); head = bytearray(raw[:64]); magic, hcrc, stamp, size, load, entry, dcrc = struct.unpack('>7I', head[:28]); head[4:8] = b'\0' * 4
    assert magic == 0x27051956 and load == entry == 0x81208000 and size + 64 == len(raw)
    assert zlib.crc32(head) & 0xffffffff == hcrc and zlib.crc32(raw[64:]) & 0xffffffff == dcrc and raw[64:] == zimage.read_bytes()
    fsroot = boot / 'boot-filesystem'; fsroot.mkdir(); shutil.copyfile(image, fsroot / 'uImage')
    fs = boot / 'main-ipv6-rootfs.jffs2'
    subprocess.run(['mkfs.jffs2', '--little-endian', '--eraseblock=0x20000', '--pagesize=2048', '--no-cleanmarkers', '--compression-mode=none', '--pad', '--root', str(fsroot), '--output', str(fs)], check=True, capture_output=True)
    existing = h / 'hg633-persistent-stage'
    builder = module('hg633_existing_boot_builder', existing / 'build.py'); verifier = module('hg633_existing_boot_verifier', existing / 'verify_jffs.py')
    data = builder.hiboot_jffs_compat(fs.read_bytes()); unpad = len(data); assert unpad <= 0x400000, 'Boot image exceeds the 4 MiB MAIN allocation'
    data += b'\xff' * (0x400000 - len(data)); fs.write_bytes(data)
    original = (h / 'hg633-main-current/private/main-tag.bin').read_bytes(); tag = bytearray(original)
    assert len(tag) == 0x20000 and builder.crc(tag[:508]) == struct.unpack_from('<I', tag, 508)[0]
    struct.pack_into('<I', tag, 0x3c, len(data)); struct.pack_into('<I', tag, 0x1f4, builder.crc(data)); struct.pack_into('<I', tag, 0x1fc, builder.crc(tag[:508]))
    changed = set(range(0x3c, 0x40)) | set(range(0x1f4, 0x1f8)) | set(range(0x1fc, 0x200))
    assert all(a == b for i, (a, b) in enumerate(zip(tag, original)) if i not in changed)
    (boot / 'main-ipv6-tag.bin').write_bytes(tag)
    verifier.extract(data, 0, len(data), boot / 'extracted-boot'); assert (boot / 'extracted-boot/uImage').read_bytes() == raw
    report = {'status': 'BUILT_NOT_FLASHED', 'kernel_identity': (out / 'kernel-version').read_text().strip(), 'un_padded_JFFS2_bytes': unpad,
              'initramfs_changes': ['hg633_data_ubi.ko (extension-aware)', 'hg633_data_ubi_std.ko (previous driver, fallback)', '/sbin/hg633-ubi-grow', '/etc/hg633/storage-prepare.sh'],
              'files': {p.name: {'bytes': p.stat().st_size, 'sha256': sha(p)} for p in [image, fs, boot / 'main-ipv6-tag.bin']},
              'inputs': {p.name: sha(p) for p in stage.iterdir()}}
    (boot / 'boot-package-report.json').write_text(json.dumps(report, indent=2) + '\n'); print(json.dumps(report, indent=2))
    shutil.rmtree(src)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    for n in ['base', 'driver', 'grow', 'prepare', 'output']:
        a.add_argument('--' + n, type=Path, required=True)
    o = a.parse_args(); build(o.base, o.driver, o.grow, o.prepare, o.output)
