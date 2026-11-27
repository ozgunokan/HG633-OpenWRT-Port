"""Keep every place that lists HG633 add-ons in step.

A new or renamed add-on has to appear in all of these, or it silently fails
(download refused, files rejected, settings not backed up, not built, not
published). docs/PACKAGE-CHECKLIST.md lists the full procedure; this check
catches the parts that can be checked statically. Run by check-source.py.
"""
from pathlib import Path
import re, sys

def check(root):
    root = Path(root); errors = []
    addons_lua = (root/'main/payload/usr/lib/lua/luci/model/hg633addons.lua').read_text()
    defs_block = addons_lua.split('local defs={', 1)[1].split('\n}\n', 1)[0]
    defs = set(re.findall(r"\['(hg633-[a-z0-9-]+)'\]=\{name=", defs_block))
    settings_block = addons_lua.split('local settings={', 1)[1].split('\n}\n', 1)[0]
    settings = set(re.findall(r"\['(hg633-[a-z0-9-]+)'\]=\{", settings_block))
    build = (root/'tools/build-addon-packages.py').read_text()
    built = set(re.findall(r"^ '(hg633-[a-z0-9-]+)':\{'name'", build, re.M))
    fetch = (root/'main/native/software-fetch.c').read_text()
    names = set(re.search(r'const char \*names\[\]=\{([^}]*)\}', fetch).group(1).replace('"', '').split(','))
    publish = (root/'tools/publish-addons-feed.py').read_text()
    published = set(re.findall(r"'(hg633-[a-z0-9-]+)'", publish.split("p['id'] in (", 1)[1].split(')', 1)[0]))
    dirs = {p.name for p in (root/'components/addons').iterdir() if p.is_dir()}
    readme = (root/'components/addons/README.md').read_text()
    if not defs: errors.append('No add-on definitions found in hg633addons.lua')
    for label, found in [('hg633addons.lua settings (backup/restore)', settings), ('tools/build-addon-packages.py ADDONS', built),
                         ('tools/publish-addons-feed.py allowed ids', published), ('components/addons/<id>/', dirs)]:
        for id in sorted(defs - found): errors.append(f'Add-on {id} missing from {label}')
        for id in sorted(found - defs): errors.append(f'{label} lists {id}, not defined in hg633addons.lua defs')
    for id in sorted(defs):
        if id[len('hg633-'):] not in names: errors.append(f'Add-on {id} missing from software-fetch.c names[] (download would be refused; rebuild and repin the binary)')
        for script in ('start', 'stop'):
            if not (root/f'components/addons/{id}/payload/usr/share/hg633-addons/{id}/{script}').is_file():
                errors.append(f'Add-on {id} has no {script} script')
        for f in (root/f'components/addons/{id}/payload').rglob('*') if (root/f'components/addons/{id}/payload').is_dir() else []:
            rel = f.relative_to(root/f'components/addons/{id}/payload').as_posix()
            if f.is_file() and (rel.startswith(('etc/', 'root/')) or rel.endswith('.ko')):
                errors.append(f'Add-on {id} ships {rel}; settings belong to the add-on at run time, not the package')
        if id not in readme: errors.append(f'Add-on {id} not described in components/addons/README.md')
    return errors

if __name__ == '__main__':
    errors = check(Path(__file__).resolve().parents[1])
    for e in errors: print('ADDON_CONSISTENCY:', e)
    print('ADDON_CONSISTENCY_PASSED' if not errors else 'ADDON_CONSISTENCY_FAILED')
    sys.exit(bool(errors))
