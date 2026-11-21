"""Retain the baseline package architecture in new clean DATA seeds."""
from pathlib import Path
import gzip,hashlib,io,json,os,runpy,tarfile

def build(base,payload,repo,catalog,kernel,output):
    archive=runpy.run_path(str(repo/'tools/build-clean-root-current.py'))['build'](base,payload,repo,catalog,kernel,output)
    temporary=archive.with_suffix('.maintenance-new')
    with tarfile.open(archive)as source,temporary.open('wb')as raw:
        with gzip.GzipFile(fileobj=raw,mode='wb',mtime=0)as compressed:
            with tarfile.open(fileobj=compressed,mode='w')as target:
                for member in source:
                    data=source.extractfile(member).read()if member.isfile()else None
                    if member.name=='etc/opkg.conf':
                        assert b'arch arm 10\n'in data
                        data=data.rstrip()+b'\narch kirkwood 5\n';member.size=len(data)
                    target.addfile(member,io.BytesIO(data)if data is not None else None)
    os.replace(temporary,archive)
    report=output/'clean-root-report.json';data=json.loads(report.read_bytes())
    data.update(bytes=archive.stat().st_size,sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),legacy_base_package_architecture='kirkwood')
    report.write_bytes((json.dumps(data,indent=2)+'\n').encode())
    return archive
