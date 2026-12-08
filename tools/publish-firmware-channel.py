"""Write the signed online-update channel (HG633-Packages/firmware/).

Routers read firmware/channel.json and channel.sig through
`hg633-software-fetch firmware-channel`, verify the signature with the
software feed key and offer the newest release on the Firmware updates page.
The package for each running kernel is taken from the firmware .bin files of
the release assets (their manifests name the source kernel).

Run in ~/hg633 after the release assets are uploaded:

  python3 HG633-OpenWRT-Port/tools/publish-firmware-channel.py \
    --assets hg633-rNN-.../clean-release/assets --release clean-52-candidate-...-rNN \
    --key hg633-main-current/private/software-feed-signing.pem \
    --packages-repo HG633-Packages [--summary "..."] [--commit]

Without --commit the files are only written and verified. Nothing is pushed:
push HG633-Packages yourself after the release is approved.
"""
from pathlib import Path
import argparse, hashlib, json, re, struct, subprocess, sys, tempfile

PLAIN = re.compile(r'^[A-Za-z0-9_][A-Za-z0-9_.-]*$')
REPO = 'https://github.com/ozgunokan/HG633-OpenWRT-Port'


def number(release):
    """Release number rNN, as the router reads it (hg633updatefinish)."""
    m = re.search(r'-r(\d+)-', release) or re.search(r'-r(\d+)$', release)
    return int(m.group(1)) if m else None


def manifest(path):
    with open(path, 'rb') as f:
        assert f.read(8) == b'HG633FW1', path
        (length,) = struct.unpack('>I', f.read(4))
        assert 0 < length <= 262144, path
        return json.loads(f.read(length))


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--assets', type=Path, required=True)
    p.add_argument('--release', required=True)
    p.add_argument('--tag', help='GitHub release tag (default: --release)')
    p.add_argument('--key', type=Path, required=True)
    p.add_argument('--packages-repo', type=Path, required=True)
    p.add_argument('--summary', default=None)
    p.add_argument('--commit', action='store_true')
    a = p.parse_args()
    tag = a.tag or a.release
    assert PLAIN.match(a.release) and len(a.release) <= 80 and re.search(r'-r\d+$', a.release), 'release name must end in -rNN'
    assert PLAIN.match(tag) and len(tag) <= 80
    if a.summary is not None:
        assert len(a.summary) <= 600 and not re.search(r'[\x00-\x1f]', a.summary)

    packages = []
    for f in sorted(a.assets.glob('*.bin')):
        try:
            m = manifest(f)
        except AssertionError:
            continue
        # Package manifests name the release as clean-52-rNN-fromKK.
        assert number(m.get('release', '')) == number(a.release), (f.name, m.get('release'))
        data = f.read_bytes()
        assert PLAIN.match(f.name) and len(f.name) <= 64 and 4325388 < len(data) <= 12845068, f.name
        kernel = m['source_kernel'].rstrip()
        assert 0 < len(kernel) <= 200 and all(x['kernel'] != kernel for x in packages), f.name
        packages.append({'kernel': kernel, 'name': f.name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
    assert 1 <= len(packages) <= 4, 'no firmware packages found'

    channel = {'schema': 1, 'release': a.release, 'tag': tag, 'notes': REPO + '/releases/tag/' + tag, 'packages': packages}
    if a.summary:
        channel['summary'] = a.summary
    raw = (json.dumps(channel, indent=1, ensure_ascii=True) + '\n').encode()
    assert len(raw) <= 65536

    out = a.packages_repo / 'firmware'
    out.mkdir(exist_ok=True)
    (out / 'channel.json').write_bytes(raw)
    subprocess.run(['openssl', 'dgst', '-sha256', '-sign', str(a.key), '-out', str(out / 'channel.sig'), str(out / 'channel.json')], check=True)
    assert (out / 'channel.sig').stat().st_size == 256, 'expected an RSA-2048 signature'
    with tempfile.TemporaryDirectory() as t:
        pub = Path(t) / 'pub.pem'
        subprocess.run(['openssl', 'pkey', '-in', str(a.key), '-pubout', '-out', str(pub)], check=True)
        subprocess.run(['openssl', 'dgst', '-sha256', '-verify', str(pub), '-signature', str(out / 'channel.sig'), str(out / 'channel.json')], check=True)
    for x in packages:
        print('%s  %10d  %s' % (x['sha256'], x['bytes'], x['name']))
    if a.commit:
        subprocess.run(['git', '-C', str(a.packages_repo), 'add', 'firmware/channel.json', 'firmware/channel.sig'], check=True)
        subprocess.run(['git', '-C', str(a.packages_repo), 'commit', '-m', 'Firmware channel: ' + a.release], check=True)
    print('FIRMWARE_CHANNEL_WRITTEN', a.release, 'packages=%d' % len(packages))


if __name__ == '__main__':
    sys.exit(main())
