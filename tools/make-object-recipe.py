#!/usr/bin/env python3
"""Describe a closed kernel object by its position in a published kernel image.

Two objects linked into the HG633 kernel have no source: Huawei never released
it. This repository does not carry them. A recipe holds the object without the
bytes that are already inside the published image, plus where to copy them from;
tools/build-kernel.py restores the object and checks its SHA256.

    python3 tools/make-object-recipe.py OBJECT VMLINUX UIMAGE RECIPE.json KERNEL-PATH

VMLINUX is the unstripped kernel that UIMAGE was made from.
"""
from pathlib import Path
import base64, hashlib, json, re, struct, subprocess, sys, zlib

sys.path.insert(0, str(Path(__file__).resolve().parent))
import hg633_boot as bootfmt


def restore(recipe, image):
    data = bytearray(zlib.decompress(base64.b64decode(recipe['rest'])))
    for target, source, size in recipe['copies']:
        data[target:target + size] = image[source:source + size]
    assert hashlib.sha256(data).hexdigest() == recipe['sha256'], 'Restored object differs: ' + recipe['object']
    return bytes(data)


def make(obj, vmlinux, uimage, name):
    data = obj.read_bytes(); image = bootfmt.kernel_image(uimage.read_bytes())
    symbols = {}
    for line in subprocess.check_output(['arm-linux-gnueabi-nm', str(vmlinux)], text=True).splitlines():
        p = line.split()
        if len(p) == 3:
            symbols.setdefault(p[2], []).append(int(p[0], 16))
    base = symbols['_text'][0] if '_text' in symbols else symbols['stext'][0]
    base = min(base, symbols['stext'][0]) & ~0xfff | 0x8000
    sections = {}
    for line in subprocess.check_output(['arm-linux-gnueabi-readelf', '-SW', str(obj)], text=True).splitlines():
        m = re.match(r'\s*\[\s*(\d+)\] (\S+)\s+PROGBITS\s+\S+ (\S+) (\S+) \S+\s+(\w*A\w*)', line)
        if m:
            sections[int(m[1])] = (m[2], int(m[3], 16), int(m[4], 16))
    votes = {}
    for line in subprocess.check_output(['arm-linux-gnueabi-readelf', '-sW', str(obj)], text=True).splitlines():
        p = line.split()
        if len(p) == 8 and p[6].isdigit() and int(p[6]) in sections and p[7] in symbols:
            for address in symbols[p[7]]:
                key = (int(p[6]), address - int(p[1], 16)); votes[key] = votes.get(key, 0) + 1
    rest = bytearray(data); copies = []
    for index, (section, offset, size) in sections.items():
        options = sorted(((n, start) for (i, start), n in votes.items() if i == index), reverse=True)
        if not options or not size:
            continue
        start = options[0][1] - base; assert 0 <= start and start + size <= len(image), section
        same = [data[offset + i] == image[start + i] for i in range(size)]; i = 0
        while i < size:
            j = i
            while j < size and same[j]:
                j += 1
            if j - i >= 8:
                copies.append([offset + i, start + i, j - i]); rest[offset + i:offset + j] = bytes(j - i)
            i = j + 1 if j == i else j
        print(section, size, 'bytes,', sum(same), 'found in the image')
    recipe = {'format': 1, 'object': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
              'uImage_sha256': hashlib.sha256(uimage.read_bytes()).hexdigest(), 'copies': copies,
              'rest': base64.b64encode(zlib.compress(bytes(rest), 9)).decode()}
    assert restore(recipe, image) == data
    return recipe


if __name__ == '__main__':
    if len(sys.argv) != 6:
        sys.exit(__doc__)
    recipe = make(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[5])
    Path(sys.argv[4]).write_text(json.dumps(recipe, separators=(',', ':')) + '\n')
