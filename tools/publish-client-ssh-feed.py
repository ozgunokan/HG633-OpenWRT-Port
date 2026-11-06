"""Use the reviewed #52 publisher with a new corresponding-source release.
Keeps historical publishers and the original #49 catalog immutable.
"""
from pathlib import Path
if __name__=='__main__':
    path=Path(__file__).with_name('publish-ipv6-feed.py')
    source=path.read_text().replace('sources-ipv6-52-20261104','sources-client-ssh-20261106').replace('Add separate signed #52 IPv6 package channel','Fix local client discovery and empty-root SSH PTY support')
    exec(compile(source,str(path),'exec'),{'__name__':'__main__','__file__':str(path)})
