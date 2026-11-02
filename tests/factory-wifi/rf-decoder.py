"""Independent synthetic field, expansion and corruption fixtures."""
from pathlib import Path
import argparse,json,subprocess
p=argparse.ArgumentParser();p.add_argument('program',nargs='+');a=p.parse_args()
groups=[(36,40),(41,48),(49,56),(57,64),(65,104),(105,110),(111,120),(121,128),(129,136),(137,144),(145,153),(154,161),(162,169),(170,177)]
raw=bytearray(8192);fields=[i*256 for i in range(7)]+[0x1000+i*256 for i in range(10)]
for i,offset in enumerate(fields):raw[offset:offset+28]=bytes(''.join(f'{(i+j+1)%256:02X}'for j in range(14)),'ascii')
for off,value in [(0x900,0),(0xa00,63),(0x1a00,32),(0x1b00,45)]:raw[off:off+3]=b'\0'*3;v=str(value).encode();raw[off:off+len(v)]=v
def run(data):return subprocess.run(a.program,input=data,capture_output=True,timeout=10)
r=run(raw);assert r.returncode==0;r=json.loads(r.stdout);assert r['format']==2 and r['source']=='factory-wlanrf-ro-v1' and set(r['radios'])=={'wl0','wl1'}
values=list(r['radios']['wl0'].values());assert len(values)==9
for i,value in enumerate(values[:7]):assert value==raw[i*256:i*256+28].decode().lower()
assert (r['radios']['wl0']['ther'],r['radios']['wl0']['xcap'],r['radios']['wl1']['ther'],r['radios']['wl1']['xcap'])==(0,63,32,45)
for i,(_,value)in enumerate(list(r['radios']['wl1'].items())[:10]):
 expected=bytearray(196);source=bytes.fromhex(raw[0x1000+i*256:0x1000+i*256+28].decode())
 for index,(first,last)in enumerate(groups):expected[first-1:last]=bytes([source[index]])*(last-first+1)
 assert value==expected.hex()
checks=1
cases=[bytearray(8192),bytearray([255])*8192,raw[:-1],raw+b'\0']
for offset in fields:
 b=bytearray(raw);b[offset+7]=ord('z');cases.append(b)
 b=bytearray(raw);b[offset+28]=ord('a');cases.append(b)
for offset in [0x900,0xa00,0x1a00,0x1b00]:
 for value in [b'64\0',b'-1\0',b'9999',b'\0\0\0']:
  b=bytearray(raw);b[offset:offset+len(value)]=value;cases.append(b)
for data in cases:assert run(data).returncode!=0;checks+=1
print('FACTORY_RF_SYNTHETIC_DECODE_AND_CORRUPTION_CHECKS_PASSED='+str(checks))
