"""Publish the separately signed optional add-on channel (v3-ipv6-52-addons).

Wraps publish-ipv6-feed.py: same asset/hash checks and credential handling,
different channel, package count and texts. The eight-package channels are
left unchanged.

--extra publishes the catalog-defined add-ons (hg633-addon-*) to the
separately signed v3-ipv6-52-extra channel, which only r32+ firmware reads,
so add-ons unknown to older firmware never reach it.
"""
from pathlib import Path
import sys
R=[("len(c['packages']) == 8","1 <= len(c['packages']) <= 16 and all(p['id'] in ('hg633-nextdns','hg633-gecikme-haritasi','hg633-cloudflared','hg633-usb-storage','hg633-tailscale') for p in c['packages'])"),
 ("source_tag = 'sources-ipv6-52-20261104'","source_tag = 'sources-addons-20261127'"),
 ("'Corresponding native source delta for #52, used with the original source bundle: '+base+\n                  '. Includes sanitized kernel configuration and build/source changes; excludes keys, RF calibration, settings and firmware images.'",
  "'Sources of the optional HG633 #52 add-ons (NextDNS profiles, Gecikme Haritasi) and the build recipe of the bundled static curl 8.23.0 (MIT) with mbedTLS (Apache-2.0); shared libraries come from the original source bundle: '+base+'.'"),
 ("'Individual package for the exact HG633 #52 kernel in the signed v3-ipv6-52 catalog. '","'Optional add-on for the exact HG633 #52 kernel in the signed v3-ipv6-52-addons catalog. '"),
 ("'. No install scripts or automatic reboot; device settings and RF data are excluded.'","'. Not part of the firmware; no install scripts, no files under /etc.'"),
 ("channel = repo/'v3-ipv6-52'\n","channel = repo/'v3-ipv6-52-addons'\n"),
 ("'  v3-ipv6-52/'+n","'  v3-ipv6-52-addons/'+n"),
 ("if 'v3-ipv6-52' not in readme.read_text():","if 'v3-ipv6-52-addons' not in readme.read_text():"),
 ("'\\n## IPv6 kernel #52\\n\\nThe separately signed `v3-ipv6-52` channel contains eight individual packages for the exact #52 kernel identity. The original #49 `v3` channel is retained. Kernel mismatches are rejected; do not mix catalogs or native modules.\\n'",
  "'\\n## Optional add-ons (#52)\\n\\nThe separately signed `v3-ipv6-52-addons` channel holds optional add-ons that System > Software lists from core r16 on. They are not part of the firmware and are confined to their own files.\\n'"),
 ("'add', '--', 'v3-ipv6-52', 'README.md'","'add', '--', 'v3-ipv6-52-addons', 'README.md'"),
 ("'Add separate signed #52 IPv6 package channel'","'Add the signed optional add-on channel (NextDNS, Gecikme Haritasi)'"),
 ("IPV6_FEED_PUBLISHED_AND_49_CHANNEL_UNCHANGED","ADDON_FEED_PUBLISHED_AND_MAIN_CHANNELS_UNCHANGED")]
EXTRA=[("1 <= len(c['packages']) <= 16 and all(p['id'] in (","1 <= len(c['packages']) <= 16 and all(__import__('re').fullmatch(r'hg633-addon-[a-z0-9]+(-[a-z0-9]+)*',p['id']) and len(p['id'])<=36 and p['id'] not in ("),
 ("channel = repo/'v3-ipv6-52-addons'\n","channel = repo/'v3-ipv6-52-extra'\n"),
 ("'  v3-ipv6-52-addons/'+n","'  v3-ipv6-52-extra/'+n"),
 ("if 'v3-ipv6-52-addons' not in readme.read_text():","if 'v3-ipv6-52-extra' not in readme.read_text():"),
 ("The separately signed `v3-ipv6-52-addons` channel holds optional add-ons that System > Software lists from core r16 on. They are not part of the firmware and are confined to their own files.","The separately signed `v3-ipv6-52-extra` channel holds add-ons defined by the catalog itself (hg633-addon-*), listed by firmware r32 and later. Their files are confined to paths derived from the add-on name."),
 ("## Optional add-ons (#52)","## Catalog-defined add-ons (#52, r32+)"),
 ("'add', '--', 'v3-ipv6-52-addons', 'README.md'","'add', '--', 'v3-ipv6-52-extra', 'README.md'"),
 ("'Add the signed optional add-on channel (NextDNS, Gecikme Haritasi)'","'Update the signed catalog-defined add-on channel'"),
 ("'Optional add-on for the exact HG633 #52 kernel in the signed v3-ipv6-52-addons catalog. '","'Catalog-defined add-on for the exact HG633 #52 kernel in the signed v3-ipv6-52-extra catalog (firmware r32+). '")]
if __name__=='__main__':
    extra='--extra' in sys.argv
    if extra:sys.argv.remove('--extra')
    path=Path(__file__).with_name('publish-ipv6-feed.py');source=path.read_text()
    for a,b in R:
        assert a in source,a;source=source.replace(a,b)
    for a,b in (EXTRA if extra else []):
        assert a in source,a;source=source.replace(a,b)
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
