"""Exercise private seed provisioning with synthetic per-board inputs only."""
from pathlib import Path
import tempfile,tarfile,re,sys,json,runpy
build=Path(sys.argv[1]);s=build.read_text(encoding='utf8');code=s[s.index("_wifi_name='etc/hg633/wifi-config/wifi'"):s.index('# Text application sources')]
seed=b"config radio 'wl0'\n\toption country 'TR'\n\toption key 'synthetic-old-one'\nconfig radio 'wl1'\n\toption country 'TR'\n\toption key 'synthetic-old-two'\n"
checks=0
with tempfile.TemporaryDirectory(dir=build.resolve().parent) as d:
 private=Path(d);assert private.resolve().is_relative_to(build.resolve().parent)
 def run(label=None):
  p=private/'factory-wifi-key.txt'
  if label is None:p.unlink(missing_ok=True)
  else:p.write_bytes(label)
  member=tarfile.TarInfo('wifi');member.mode=0o600
  scope={'private':private,'entries':{'etc/hg633/wifi-config/wifi':(member,seed)},'re':re,'runpy':runpy,'kit':build.parent,'tarfile':tarfile}
  exec(compile(code,str(build),'exec'),scope)
  return scope['entries']['etc/hg633/wifi-config/wifi']
 m,data=run();assert data==seed.replace(b"country 'TR'",b"country 'PA'") and m.mode==0o600;checks+=1
 m,data=run(b"synthetic-board-key\r\n");assert data.count(b"key 'synthetic-board-key'")==2 and m.size==len(data);checks+=1
 m,data=run(b"synthetic'quoted-key");assert data.count(b"key 'synthetic'\\''quoted-key'")==2;checks+=1
 for bad in (b'short',b'a'*64,b'invalid\x00key',b'invalid\nkey'):
  try:run(bad)
  except AssertionError:checks+=1
  else:raise AssertionError('Invalid label accepted')
 assert "assert not name.startswith('etc/hg633/wifi-config/')" in s;checks+=1
 # Automatic source: two known factory slots, never a baked per-board key.
 record=bytearray(2048)
 for offset,value in ((0x108,b'synthetic-2g'),(0x1f8,b'synthetic-5g'),(0x128,b'synthetic-auto-key'),(0x218,b'synthetic-auto-key')):record[offset:offset+len(value)]=value
 page=private/'factory-wifi-record.bin';page.write_bytes(record)
 m,data=run();assert data.count(b"key 'synthetic-auto-key'")==2;checks+=1
 record[0x218]=ord('x');page.write_bytes(record)
 try:run(b'synthetic-fallback-key')
 except AssertionError:checks+=1
 else:raise AssertionError('Invalid record must not silently fall back')
 page.write_bytes(b'short')
 try:run()
 except AssertionError:checks+=1
 else:raise AssertionError('Truncated record accepted')
print(json.dumps({'private_seed_checks':checks,'only_synthetic_keys_used':True}))
