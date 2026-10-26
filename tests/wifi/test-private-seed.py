"""Exercise private seed provisioning with synthetic per-board inputs only."""
from pathlib import Path
import tempfile,tarfile,re,sys,json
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
  scope={'private':private,'entries':{'etc/hg633/wifi-config/wifi':(member,seed)},'re':re}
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
print(json.dumps({'private_seed_checks':checks,'only_synthetic_keys_used':True}))
