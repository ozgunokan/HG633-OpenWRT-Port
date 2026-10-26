"""Check local production inputs without accessing any device or network."""
from pathlib import Path
import hashlib,json,sys
root=Path(__file__).resolve().parents[1];missing=[];different=[];checked=0
rows=json.loads((root/'main/required-local-files.json').read_text())['files']
rows += [{'path':'main/private/'+name,'sha256':digest} for name,digest in json.loads((root/'main/input-sha256.json').read_text()).items()]
for row in rows:
 p=root/row['path']
 if not p.is_file():missing.append(row['path']);continue
 checked+=1
 if hashlib.sha256(p.read_bytes()).hexdigest()!=row['sha256']:different.append(row['path'])
print(json.dumps({'checked':checked,'missing':missing,'hash_mismatch':different,'ready':not missing and not different},indent=2))
if missing or different:
 print('Production inputs incomplete. No package was built; no device was accessed.')
 sys.exit(1)
