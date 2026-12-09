"""Publish signed maintenance IPKs and their corresponding source delta."""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-r30-20261209').replace('Add separate signed #52 IPv6 package channel','Guest Wi-Fi, working WAN IPv6, Zapret IPv6, authoritative DHCP (r30)')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
