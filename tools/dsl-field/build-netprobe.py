"""Compile the static ARMv7 diagnostic with an existing matching TLS prefix."""
from pathlib import Path
import argparse,hashlib,json,subprocess
p=argparse.ArgumentParser();p.add_argument('--cc',type=Path,required=True);p.add_argument('--tls-prefix',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
source=Path(__file__).with_name('netprobe.c');prefix=a.tls_prefix.expanduser().resolve();cc=a.cc.expanduser().resolve();output=a.output.expanduser().resolve()
assert cc.is_file() and source.is_file()
for name in ['libmbedtls.a','libmbedx509.a','libmbedcrypto.a']:assert (prefix/'lib'/name).is_file(),name
assert (prefix/'include/mbedtls/ssl.h').is_file()
output.parent.mkdir(parents=True,exist_ok=True)
subprocess.run([str(cc),'-static','-Os','-march=armv7-a','-mfloat-abi=soft','-ffunction-sections','-fdata-sections','-I'+str(prefix/'include'),str(source),'-L'+str(prefix/'lib'),'-Wl,--gc-sections','-lmbedtls','-lmbedx509','-lmbedcrypto','-o',str(output)],check=True)
data=output.read_bytes();assert data[:6]==b'\x7fELF\x01\x01' and int.from_bytes(data[18:20],'little')==40
report={'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'binary_sha256':hashlib.sha256(data).hexdigest(),'bytes':len(data),'target':'ARMv7 soft-float static musl; existing mbedTLS 3.6.7 prefix','hardware_test_performed':False}
output.with_suffix('.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
