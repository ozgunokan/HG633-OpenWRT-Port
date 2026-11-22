"""Publish signed maintenance IPKs and their corresponding source delta."""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-wifi-radar-20261122').replace('Add separate signed #52 IPv6 package channel','Add persistent Wi-Fi radar policy option and channel 100 profile')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
