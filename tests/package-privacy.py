"""Privacy regression for a distributable application bundle; uses synthetic inputs."""
from pathlib import Path
import tempfile,runpy,json,struct,contextlib,io
root=Path(__file__).resolve().parents[1]
builder=runpy.run_path(str(root/'main/application-package.py'))
with tempfile.TemporaryDirectory() as tmp:
 d=Path(tmp);src=d/'payload'
 for path,text in {'usr/share/hg633-routing/wifi-rf.json':'PRIVATE_BOARD_RF_FIXTURE','etc/hg633/wifi-rf/profile.json':'PRIVATE_BOARD_RF_FIXTURE','tmp/hg633-rf/profile.json':'PRIVATE_BOARD_RF_FIXTURE','usr/share/hg633-routing/wifi.sh':'echo wifi\n','usr/lib/lua/luci/model/hg633example.lua':'return {}\n','etc/hg633/wan-config/network':'PRIVATE_ACCOUNT_FIXTURE'}.items():
  p=src/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text)
 out=d/'test.hgu'
 with contextlib.redirect_stdout(io.StringIO()):builder['build'](src,out,'privacy-fixture','fixture-kernel')
 b=out.read_bytes();m=json.loads(b[12:12+struct.unpack_from('>I',b,8)[0]])
 assert {x['path'] for x in m['files']}=={'usr/share/hg633-routing/wifi.sh','usr/lib/lua/luci/model/hg633example.lua'}
 assert b'PRIVATE_BOARD_RF_FIXTURE' not in b and b'PRIVATE_ACCOUNT_FIXTURE' not in b
 assert not builder['allowed']('usr/share/hg633-routing/wifi-rf.json')
print('APPLICATION_PACKAGE_PRIVATE_INPUT_EXCLUSION_PASSED')
