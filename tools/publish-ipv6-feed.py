"""Publish reviewed, signed #52 IPKs. Preserve the existing #49 v3 channel.

Run on the authorized build host. Git credentials are held in memory and used
only with GitHub API/upload endpoints. No signing key is copied or published.
"""
from pathlib import Path
import argparse, hashlib, json, os, shutil, subprocess, tarfile, urllib.request, urllib.error, urllib.parse


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--stage', type=Path, required=True)
    ap.add_argument('--packages-repo', type=Path, required=True)
    ap.add_argument('--source-archive', type=Path, required=True)
    a = ap.parse_args()
    repo = a.packages_repo.resolve()
    stage = a.stage.resolve()
    c = json.loads((stage/'catalog.unsigned.json').read_bytes())
    assert c['schema'] == 3 and len(c['packages']) == 8 and ' #52 ' in c['kernel']
    assert not subprocess.check_output(['git', '-C', str(repo), 'status', '--porcelain'])
    old = {p.relative_to(repo).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
           for p in (repo/'v3').rglob('*') if p.is_file()}
    for p in c['packages']:
        data = (stage/p['filename']).read_bytes()
        assert len(data) == p['bytes'] and hashlib.sha256(data).hexdigest() == p['sha256']
    with tarfile.open(a.source_archive, 'r:gz') as t:
        for m in t:
            assert m.isfile() or m.isdir()
            assert not m.name.startswith('/') and '..' not in Path(m.name).parts
            assert not m.name.endswith(('.ko', '.o', '.pem', '.key', '.bin', '.jffs2', '.cpio'))
            if m.isfile():
                assert not t.extractfile(m).read(4).startswith(b'\x7fELF')
    env = dict(os.environ, GIT_TERMINAL_PROMPT='0', GIT_ASKPASS='/bin/false')
    credential = subprocess.run(['git', 'credential', 'fill'],
        input=b'protocol=https\nhost=github.com\npath=ozgunokan/HG633-OpenWRT-Port.git\n\n',
        cwd=repo, env=env, capture_output=True, check=True)
    auth = dict(line.split('=', 1) for line in credential.stdout.decode().splitlines() if '=' in line)
    assert auth.get('password'), 'Existing authorized Git credential unavailable'
    headers = {'Authorization': 'Bearer '+auth['password'], 'User-Agent': 'HG633-package-maintenance',
               'Accept': 'application/vnd.github+json'}

    def api(url, data=None, content='application/json'):
        assert url.startswith(('https://api.github.com/', 'https://uploads.github.com/'))
        request = urllib.request.Request(url, data=data, headers={**headers, 'Content-Type': content})
        try:
            with urllib.request.urlopen(request, timeout=240) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            raise RuntimeError('GitHub API HTTP '+str(e.code)) from None

    releases = api('https://api.github.com/repos/ozgunokan/HG633-Packages/releases?per_page=100')

    def release(tag, body):
        r = next((v for v in releases if v['tag_name'] == tag), None)
        if r is None:
            r = api('https://api.github.com/repos/ozgunokan/HG633-Packages/releases',
                    json.dumps(dict(tag_name=tag, target_commitish='main', name=tag, body=body,
                                    draft=False, prerelease=False)).encode())
            releases.append(r)
        return r

    def asset(r, path):
        data = path.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        old_asset = next((v for v in r['assets'] if v['name'] == path.name), None)
        if old_asset:
            assert old_asset['size'] == len(data) and old_asset.get('digest') == 'sha256:'+digest
            return
        result = api(r['upload_url'].split('{')[0]+'?name='+urllib.parse.quote(path.name),
                     data, 'application/octet-stream')
        assert result['size'] == len(data)
        print('PUBLISHED_ASSET', path.name, len(data), flush=True)

    source_tag = 'sources-ipv6-52-20261104'
    base = 'https://github.com/ozgunokan/HG633-Packages/releases/tag/sources-opkg-20261031'
    delta = 'https://github.com/ozgunokan/HG633-Packages/releases/tag/'+source_tag
    asset(release(source_tag, 'Corresponding native source delta for #52, used with the original source bundle: '+base+
                  '. Includes sanitized kernel configuration and build/source changes; excludes keys, RF calibration, settings and firmware images.'),
          a.source_archive)
    for p in c['packages']:
        body = 'Individual package for the exact HG633 #52 kernel in the signed v3-ipv6-52 catalog. '+\
               'Sources: '+base+' and '+delta+'. No install scripts or automatic reboot; device settings and RF data are excluded.'
        asset(release(p['id']+'-'+p['version'], body), stage/p['filename'])
    channel = repo/'v3-ipv6-52'
    channel.mkdir(exist_ok=True)
    for src, dst in [('catalog.unsigned.json', 'catalog.json'), ('catalog.sig', 'catalog.sig'),
                     ('Packages', 'Packages'), ('Packages.gz', 'Packages.gz')]:
        shutil.copyfile(stage/src, channel/dst)
    sums = repo/'SHA256SUMS'
    lines = [v for v in sums.read_text().splitlines() if not v.endswith(tuple('  v3-ipv6-52/'+n for n in ('catalog.json','catalog.sig','Packages','Packages.gz')))]
    lines += [hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.relative_to(repo).as_posix()
              for p in sorted(channel.iterdir()) if p.is_file()]
    sums.write_text('\n'.join(lines)+'\n')
    readme = repo/'README.md'
    if 'v3-ipv6-52' not in readme.read_text():
        with readme.open('a') as f:
            f.write('\n## IPv6 kernel #52\n\nThe separately signed `v3-ipv6-52` channel contains eight individual packages for the exact #52 kernel identity. The original #49 `v3` channel is retained. Kernel mismatches are rejected; do not mix catalogs or native modules.\n')
    for path, digest in old.items():
        assert hashlib.sha256((repo/path).read_bytes()).hexdigest() == digest, 'Original channel changed'
    subprocess.run(['git', '-C', str(repo), 'add', '--', 'v3-ipv6-52', 'README.md', 'SHA256SUMS'], check=True)
    # opkg Packages stanzas intentionally end with a blank separator line.
    subprocess.run(['git', '-C', str(repo), '-c', 'core.whitespace=-blank-at-eof', 'diff', '--cached', '--check'], check=True)
    subprocess.run(['git', '-C', str(repo), 'commit', '-m', 'Add separate signed #52 IPv6 package channel'], check=True)
    subprocess.run(['git', '-C', str(repo), '-c', 'http.version=HTTP/1.1', '-c', 'http.postBuffer=10485760',
                    'push', 'origin', 'main'], env=env, check=True)
    head = subprocess.check_output(['git', '-C', str(repo), 'rev-parse', 'HEAD'], text=True).strip()
    remote = subprocess.check_output(['git', '-C', str(repo), 'ls-remote', 'origin', 'refs/heads/main'], text=True).split()[0]
    assert head == remote and not subprocess.check_output(['git', '-C', str(repo), 'status', '--porcelain'])
    print('IPV6_FEED_PUBLISHED_AND_49_CHANNEL_UNCHANGED', head)


if __name__ == '__main__':
    main()
