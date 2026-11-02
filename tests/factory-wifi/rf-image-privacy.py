"""Execute only the build's path-retention function, with synthetic paths."""
from pathlib import Path,PurePosixPath
import ast
root=Path(__file__).resolve().parents[2];tree=ast.parse((root/'main/build.py').read_bytes())
function=next(n for n in tree.body if isinstance(n,ast.FunctionDef)and n.name=='retained')
scope={'PurePosixPath':PurePosixPath};exec(compile(ast.Module(body=[function],type_ignores=[]),'retained-fixture','exec'),scope)
for path in ['usr/share/hg633-routing/wifi-rf.json','etc/hg633/wifi-rf/profile.json','etc/hg633/wifi-rf/legacy-profile.before','tmp/hg633-rf/profile.json','tmp/hg633-factory-provision/result','tmp/hg633-rf-review/profile.json','dev/hg633_factory_ro','dev/hg633_rf_ro']:assert not scope['retained'](path)
for path in ['usr/sbin/hg633-factory-rf','lib/modules/hg633_factory_ro.ko','usr/lib/lua/luci/model/hg633rf.lua']:assert scope['retained'](path)
print('OLD_AND_NEW_PRIVATE_RF_PROFILES_EXCLUDED_FROM_IMAGE_SEEDS_PASSED')
