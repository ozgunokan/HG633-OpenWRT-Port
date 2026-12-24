#!/usr/bin/env python3
"""Make a source-only archive of Huawei's HG633 kernel (linux/2.6.30).

    python3 tools/make-kernel-source.py "HUAWEI HG633 Open source software package.tgz" \
        hg633-huawei-linux-2.6.30-source.tar.xz

Huawei's GPL package (196 MB) also holds unrelated programs and about 1100
compiled objects. The archive written here holds the kernel source files with
their original bytes and nothing compiled. The result is the same on every run;
tools/build-kernel.py accepts it in place of the full package.
"""
from pathlib import Path
import io, runpy, sys, tarfile

ROOT = Path(__file__).resolve().parents[1]


def make(package, out):
    kernel = runpy.run_path(str(ROOT / 'tools/build-kernel.py')); rows = []
    for m, rel, data in kernel['members'](package):
        rows.append((rel, m, data))
    with tarfile.open(out, 'w:xz', format=tarfile.PAX_FORMAT, preset=6) as t:
        for rel, m, data in sorted(rows, key=lambda r: r[0]):
            m.name = kernel['SOURCE_PREFIX'] + rel; m.uid = m.gid = 0; m.uname = m.gname = ''; m.mtime = int(m.mtime); m.pax_headers = {}
            t.addfile(m, io.BytesIO(data) if data is not None else None)
    print(len(rows), 'entries,', out.stat().st_size, 'bytes, sha256', kernel['file_sha'](out))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    make(Path(sys.argv[1]), Path(sys.argv[2]))
