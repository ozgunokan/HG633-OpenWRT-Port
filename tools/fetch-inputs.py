#!/usr/bin/env python3
"""Download the public base release that a build starts from.

    python3 tools/fetch-inputs.py inputs/base
    python3 tools/fetch-inputs.py inputs/base --kernel   # also the kernel source (91 MB)

Everything comes from this project's GitHub releases and package repository and
is checked against main/base-release.json. Files already present are kept if
their SHA256 is right.
"""
from pathlib import Path
import hashlib, json, sys, urllib.request

ROOT = Path(__file__).resolve().parents[1]


def fetch(out, kernel):
    base = json.loads((ROOT / 'main/base-release.json').read_text()); out.mkdir(parents=True, exist_ok=True)
    for name, row in {**base['files'], **(base['kernel_source'] if kernel else {})}.items():
        path = out / name
        if path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == row['sha256']:
            print('present   ', name); continue
        print('download  ', name, row['bytes'], 'bytes', flush=True)
        with urllib.request.urlopen(row['url'], timeout=120) as r:
            data = r.read(row['bytes'] + 1)
        if hashlib.sha256(data).hexdigest() != row['sha256']:
            sys.exit('SHA256 mismatch: ' + row['url'])
        temporary = path.with_name(path.name + '.part'); temporary.write_bytes(data); temporary.replace(path)
    print('Base release', base['release'], 'is ready in', out)


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if a != '--kernel']
    if len(args) != 1 or args[0].startswith('-'):
        sys.exit(__doc__)
    fetch(Path(args[0]), '--kernel' in sys.argv)
