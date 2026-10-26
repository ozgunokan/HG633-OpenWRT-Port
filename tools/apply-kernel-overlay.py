"""Validate an isolated vendor tree, then optionally apply the #49 overlay."""
from pathlib import Path,PurePosixPath
import argparse,hashlib,json
p=argparse.ArgumentParser();p.add_argument('vendor_copy',type=Path);p.add_argument('--apply',action='store_true');a=p.parse_args()
root=Path(__file__).resolve().parents[1];target=a.vendor_copy.resolve()
assert (target/'Makefile').is_file(),'Expected copied vendor kernel directory'
manifest=json.loads((root/'kernel/overlay-manifest.json').read_text())['files'];changes=[]
for name,row in manifest.items():
 rel=PurePosixPath(name);assert not rel.is_absolute() and '..' not in rel.parts,name
 dest=target/name;dest.resolve().relative_to(target)
 source=root/'kernel/overlay'/name;data=source.read_bytes()
 digest=lambda b:hashlib.sha256(b).hexdigest()
 assert digest(data)==row['sha256'],'Overlay source hash mismatch: '+name
 actual=digest(dest.read_bytes()) if dest.is_file() else None
 if actual==row['sha256']:continue
 assert actual==row['baseline_sha256'],'Unexpected vendor source/collision: '+name
 changes.append((dest,data))
if a.apply:
 for dest,data in changes:
  dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(data)
print(json.dumps({'mode':'applied' if a.apply else 'dry-run','files':len(changes),'target':str(target)}))
