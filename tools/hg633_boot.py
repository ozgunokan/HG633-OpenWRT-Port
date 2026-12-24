"""HG633 MAIN boot formats: uImage, embedded initramfs, JFFS2 boot area, tag."""
from pathlib import Path
import os, shutil, struct, subprocess, tempfile, zlib

LOAD = 0x81208000
BOOT_SIZE, TAG_SIZE = 0x400000, 0x20000


def crc(data):
    """Tag checksum used by the boot loader (CRC32 without the final inversion)."""
    return zlib.crc32(data) ^ 0xffffffff


def zimage(uimage):
    head = bytearray(uimage[:64]); magic, hcrc, _, size, load, entry, dcrc = struct.unpack('>7I', head[:28]); head[4:8] = bytes(4)
    assert magic == 0x27051956 and load == entry == LOAD and size + 64 == len(uimage), 'uImage header'
    assert zlib.crc32(head) == hcrc and zlib.crc32(uimage[64:]) == dcrc, 'uImage CRC'
    return uimage[64:]


def stamp(uimage):
    return struct.unpack('>I', uimage[8:12])[0]


def kernel_image(uimage):
    """Uncompressed kernel (arch/arm/boot/Image) of a uImage."""
    data = zimage(uimage); pos = data.find(b'\x1f\x8b\x08')
    while pos >= 0:
        try:
            raw = zlib.decompressobj(31).decompress(data[pos:])
            if len(raw) > 1 << 22:
                return raw
        except zlib.error:
            pass
        pos = data.find(b'\x1f\x8b\x08', pos + 1)
    raise AssertionError('No kernel inside the image')


def initramfs(uimage):
    """Return the (uncompressed) CPIO archive inside a kernel image."""
    image = kernel_image(uimage)
    first = image.find(b'070701')
    while first >= 0:
        try:
            end = first + cpio_end(image[first:])
            return image[first:end]
        except (AssertionError, ValueError, UnicodeDecodeError):
            first = image.find(b'070701', first + 1)
    raise AssertionError('No initramfs inside the kernel')


def cpio_end(raw):
    """Length of a newc archive including gen_init_cpio's padding to 512 bytes."""
    pos = 0; count = 0
    while True:
        assert raw[pos:pos + 6] == b'070701'
        size, length = int(raw[pos + 54:pos + 62], 16), int(raw[pos + 94:pos + 102], 16)
        name = raw[pos + 110:pos + 109 + length]; pos = (pos + 110 + length + 3) & ~3; pos = (pos + size + 3) & ~3; count += 1
        if name == b'TRAILER!!!':
            assert count > 100; return (pos + 511) & ~511


def cpio_files(raw):
    """Regular files of a newc archive as (name, data)."""
    pos = 0
    while True:
        assert raw[pos:pos + 6] == b'070701'
        v = [int(raw[pos + 6 + i * 8:pos + 14 + i * 8], 16) for i in range(13)]; pos += 110
        name = raw[pos:pos + v[11] - 1].decode(); pos = (pos + v[11] + 3) & ~3
        data = raw[pos:pos + v[6]]; pos = (pos + v[6] + 3) & ~3
        if name == 'TRAILER!!!':
            return
        if v[1] & 0o170000 == 0o100000:
            yield name.lstrip('/'), data


def hiboot(data):
    """Hi-Boot's directory scanner rejects mkfs.jffs2's version-zero entry."""
    node = lambda value: zlib.crc32(value, 0xffffffff) ^ 0xffffffff
    assert struct.unpack_from('<HHI', data) == (0x1985, 0xe001, 46) and data[28] == 6 and data[40:46] == b'uImage'
    assert node(data[:32]) == struct.unpack_from('<I', data, 32)[0], 'JFFS2 directory CRC'
    result = bytearray(data)
    if struct.unpack_from('<I', result, 16)[0] == 0:
        struct.pack_into('<I', result, 16, 1); struct.pack_into('<I', result, 32, node(result[:32]))
    assert struct.unpack_from('<I', result, 20)[0], 'Deleted uImage entry'
    return bytes(result)


def check_tag(tag, boot):
    assert len(tag) == TAG_SIZE and len(boot) == BOOT_SIZE
    assert struct.unpack_from('<I', tag, 508)[0] == crc(tag[:508]), 'Tag CRC'
    assert struct.unpack_from('<I', tag, 0x3c)[0] == len(boot), 'Boot length'
    assert struct.unpack_from('<I', tag, 0x1f4)[0] == crc(boot), 'Boot CRC'


def package(zimage_data, tag, out, stamp=None):
    """Write uImage, MAIN boot and MAIN tag. Only length and CRC fields of the tag change."""
    out = Path(out); names = ['HG633-clean-52.uImage', 'HG633-clean-MAIN-boot.bin', 'HG633-clean-MAIN-tag.bin']
    env = dict(os.environ)
    if stamp is not None:
        env['SOURCE_DATE_EPOCH'] = str(stamp)
    with tempfile.TemporaryDirectory() as temp:
        temp = Path(temp); (temp / 'zImage').write_bytes(zimage_data); image = out / names[0]
        subprocess.run(['mkimage', '-A', 'arm', '-O', 'linux', '-T', 'kernel', '-C', 'none', '-a', hex(LOAD), '-e', hex(LOAD),
                        '-n', 'HG633-IPv6-52', '-d', str(temp / 'zImage'), str(image)], check=True, capture_output=True, env=env)
        assert zimage(image.read_bytes()) == zimage_data
        root = temp / 'root'; root.mkdir(); shutil.copyfile(image, root / 'uImage')
        if stamp is not None:
            os.utime(root / 'uImage', (stamp, stamp)); os.utime(root, (stamp, stamp))
        subprocess.run(['mkfs.jffs2', '--little-endian', '--eraseblock=0x20000', '--pagesize=2048', '--no-cleanmarkers',
                        '--compression-mode=none', '--squash', '--pad', '--root', str(root), '--output', str(temp / 'fs')], check=True, capture_output=True)
        boot = hiboot((temp / 'fs').read_bytes())
    assert len(boot) <= BOOT_SIZE, 'The boot image is larger than the 4 MiB MAIN area'
    boot += b'\xff' * (BOOT_SIZE - len(boot)); new = bytearray(tag)
    struct.pack_into('<I', new, 0x3c, len(boot)); struct.pack_into('<I', new, 0x1f4, crc(boot)); struct.pack_into('<I', new, 0x1fc, crc(new[:508]))
    check_tag(bytes(new), boot)
    (out / names[1]).write_bytes(boot); (out / names[2]).write_bytes(new)
