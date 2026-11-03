"""Source-only pins for the isolated IPv6 candidate; no images or device access."""
from pathlib import Path
import hashlib,json
root=Path(__file__).resolve().parents[2]
m=json.loads((root/'kernel/candidates/ipv6-50/manifest.json').read_bytes())
for rel,digest in m['source_files'].items():
 p=root/rel;assert p.is_file()and hashlib.sha256(p.read_bytes()).hexdigest()==digest,rel
print('IPV6_CANDIDATE_SOURCE_PINS_PASSED='+str(len(m['source_files'])))

userspace=json.loads((root/'components/ipv6-userspace/source-manifest.json').read_bytes())
for rel,digest in userspace['source_files'].items():
 p=root/rel;assert p.is_file()and hashlib.sha256(p.read_bytes()).hexdigest()==digest,rel
print('IPV6_USERSPACE_SOURCE_PINS_PASSED='+str(len(userspace['source_files'])))


integration=json.loads((root/'components/ipv6-integration/manifest.json').read_bytes())
for rel,digest in integration['source_files'].items():
 p=root/rel;assert p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest()==digest,rel
print('IPV6_INTEGRATION_SOURCE_PINS_PASSED='+str(len(integration['source_files'])))
