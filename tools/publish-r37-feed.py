"""Publish signed maintenance IPKs and their corresponding source delta."""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-r37-20261215').replace('Add separate signed #52 IPv6 package channel','Tailscale add-on downloader, DSL bridge overview (r37)')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
