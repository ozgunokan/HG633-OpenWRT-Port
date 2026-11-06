"""Publish signed individual packages with corresponding clean-reset sources."""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-factory-reset-20261106').replace('Add separate signed #52 IPv6 package channel','Restore clean first-install configuration on factory reset')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
