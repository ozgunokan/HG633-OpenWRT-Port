"""Publish signed maintenance IPKs and their corresponding source delta."""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-r19-20261127').replace('Add separate signed #52 IPv6 package channel','Background update preparation, update space protection and Software list fix (r19)')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
