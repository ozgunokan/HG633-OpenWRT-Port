"""Build with the matching local static TLS inputs used by components/doh-stage."""
from pathlib import Path
import argparse,subprocess
p=argparse.ArgumentParser();p.add_argument('--prefix',type=Path,required=True);p.add_argument('--cc',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
root=Path(__file__).resolve().parents[1];a.output.parent.mkdir(parents=True,exist_ok=True)
subprocess.run([str(a.cc),'-std=c99','-Os','-march=armv7-a','-mfloat-abi=soft','-ffunction-sections','-fdata-sections','-Wall','-Wextra','-Werror','-I'+str(a.prefix/'include'),str(root/'main/native/software-fetch.c'),'-o',str(a.output),'-static','-Wl,--gc-sections','-L'+str(a.prefix/'lib'),'-lcurl','-lmbedtls','-lmbedx509','-lmbedcrypto','-lnghttp2','-lcares','-lm','-pthread'],check=True)
subprocess.run(['arm-linux-gnueabi-strip',str(a.output)],check=True)
assert a.output.stat().st_size<=2097152
