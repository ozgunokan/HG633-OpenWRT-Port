#!/usr/bin/env python3
"""Build the four iptables 1.4.6 match/target plugins added by this port.

    python3 tools/build-iptables-plugins.py iptables-1.4.6.tar.bz2 build/native

Source: https://www.netfilter.org/projects/iptables/files/iptables-1.4.6.tar.bz2
The output directory can be passed to tools/build.py --native.
"""
from pathlib import Path
import hashlib, subprocess, sys, tarfile, tempfile

SHA256 = '6e732798cad62163d6e033aa52e22b771246556a230c0f66cd33fe69e96d72a4'


def build(archive, out):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != SHA256:
        sys.exit('Unexpected iptables archive')
    target = out / 'usr/lib/iptables'; target.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp, tarfile.open(archive) as t:
        for m in t:
            if (m.isfile() or m.isdir()) and '..' not in Path(m.name).parts and not m.name.startswith('/'):
                t.extract(m, temp)
        src = Path(temp) / 'iptables-1.4.6'
        header = (src / 'include/xtables.h.in').read_text().replace('@libxtables_vmajor@', '4')
        (src / 'include/xtables.h').write_text(header)
        for name in ['conntrack', 'NFQUEUE', 'connbytes', 'mark']:
            subprocess.run(['arm-linux-gnueabi-gcc', '-Os', '-fPIC', '-shared', '-nostdlib', '-march=armv7-a', '-marm',
                            '-mfloat-abi=soft', '-Wl,--hash-style=sysv', '-U_FORTIFY_SOURCE', '-D_FORTIFY_SOURCE=0',
                            '-D__NO_CTYPE=1', '-DXTABLES_INTERNAL', '-D_INIT=libxt_' + name + '_init', '-include', 'stdint.h',
                            '-I' + str(src / 'include'), str(src / ('extensions/libxt_' + name + '.c')),
                            '-o', str(target / ('libxt_' + name + '.so')), '-lgcc'], check=True)
            print(target / ('libxt_' + name + '.so'))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    build(Path(sys.argv[1]), Path(sys.argv[2]))
