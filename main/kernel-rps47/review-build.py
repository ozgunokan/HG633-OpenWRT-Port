"""Isolated #47 candidate: no router access and no flashing."""
from pathlib import Path
import subprocess,hashlib,json,shutil,tarfile,os,re
kit=Path(__file__).resolve().parent
base=Path.home()/'hg633/hg633-rps-kernel'
kernel=Path.home()/'hg633/hg633-rps47-kernel'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def run(args,**kw):
 print('+',' '.join(map(str,args)),flush=True)
 return subprocess.run(list(map(str,args)),check=True,**kw)
source=kit/'claude'
if not source.exists():
 source.mkdir()
 with tarfile.open(kit/'claude-input.tar.gz') as t:
  for m in t:
   assert m.isfile() and not m.name.startswith('/') and '..' not in Path(m.name).parts
  t.extractall(source)
expected={
 'arch/arm/kernel/smp.c':'ce1c95ea9199be837dee5053ab73fa18ed8b1c2b35e317e1e1cf840be9cffc35',
 'net/core/hg633_rps.c':'33cb2f46774a90718d43a90282b37852c6766b53dcc54b0146326a460de5906a',
 'include/net/hg633_rps.h':'0ad18b76abfb7ebdb1ac2e88e585fd6a38e83185ea7628186ca28a313fdc51d9'}
assert all(sha(base/n)==h for n,h in expected.items()),'Baseline is not the shipped #46 source'
if not kernel.exists():run(['cp','-a','--reflink=auto',base,kernel])
assert kernel.resolve()!=base.resolve()
for line in (source/'verification/patch-sha256.txt').read_text().splitlines():
 h,name=line.split(None,1);assert sha(source/'patches'/name.strip())==h
for name in expected:shutil.copy2(base/name,kernel/name)
for patch in sorted((source/'patches').glob('*.patch')):
 data=patch.read_bytes()
 run(['patch','--batch','--forward','--fuzz=0','--dry-run','-p1'],cwd=kernel,input=data)
 run(['patch','--batch','--forward','--fuzz=0','-p1'],cwd=kernel,input=data)
for name in expected:assert (kernel/name).read_bytes()==(source/'changed-files'/name).read_bytes(),name
headers=['include/linux/skbuff.h','include/linux/netdevice.h','include/linux/interrupt.h','include/linux/smp.h','include/linux/netfilter.h']
assert all((kernel/n).read_bytes()==(base/n).read_bytes() for n in headers)
sim=kit/'host-tests';shutil.copytree(source/'verification/host-tests',sim,dirs_exist_ok=True)
shutil.copy2(kernel/'net/core/hg633-rx-flow.h',sim/'hg633-rx-flow.h')
run(['python3',sim/'extract.py',base/'net/core/hg633_rps.c',sim/'core_base.c'])
run(['python3',sim/'extract.py',kernel/'net/core/hg633_rps.c',sim/'core_new.c'])
for label in ('base','new'):
 run(['gcc','-O2','-pthread','-DCORE="core_'+label+'.c"',*(['-DHG633_HAS_IFB_STATS'] if label=='new' else []),'harness2.c','-o','harness_'+label],cwd=sim)
negative=subprocess.run([str(sim/'harness_base'),'5','3'],cwd=sim,capture_output=True,text=True)
print(negative.stdout,flush=True);assert negative.returncode==1 and re.search(r's3\(post-IFB\)=[1-9]',negative.stdout)
run([sim/'harness_new','12','19'],cwd=sim)
run([sim/'harness_new','15','19','random'],cwd=sim,env={**os.environ,'IFB_ONLY':'1'})
run(['gcc','-O1','-g','-pthread','-fsanitize=address,undefined','hasheq.c','-o','hasheq'],cwd=sim)
run([sim/'hasheq'],cwd=sim)
print('PATCHES_SOURCE_HASHES_ABI_HEADERS_AND_INDEPENDENT_HOST_TESTS_PASSED',flush=True)
builder=(kit.parent/'kernel-rps/build-persistent-candidate.py').read_text()
assert "kernel=Path.home()/'hg633/hg633-rps-kernel'" in builder
builder=builder.replace("kernel=Path.home()/'hg633/hg633-rps-kernel'","kernel=Path.home()/'hg633/hg633-rps47-kernel'")
(kit/'build-persistent-candidate.py').write_text(builder)
run(['python3',kit/'build-persistent-candidate.py'])
def exports(path):
 s=subprocess.check_output(['arm-linux-gnueabi-nm',str(path)],text=True)
 return sorted(re.findall(r'\b__ksymtab_(\w+)$',s,re.M))
before,after=exports(base/'vmlinux'),exports(kernel/'vmlinux')
assert before==after and len(after)==3370,(len(before),len(after))
assert all(sha(base/n)==h for n,h in expected.items())
modules={}
for p in (base/'drivers/net/ifb.ko',base/'net/sched/act_mirred.ko',base/'net/sched/sch_htb.ko',base/'net/sched/sch_fq_codel.ko'):
 q=kernel/p.relative_to(base);modules[p.relative_to(base).as_posix()]={'baseline':sha(p),'candidate':sha(q),'identical':p.read_bytes()==q.read_bytes()}
assert all(v['identical'] for v in modules.values()),modules
report={'status':'INDEPENDENT_REVIEW_BUILD_PASSED_NOT_BOOTED_NOT_FLASHED','source_sha256':{n:sha(kernel/n) for n in expected},'baseline_unchanged':True,'vendor_abi_headers_unchanged':True,'exports_identical':len(after),'module_comparison':modules,'host_order_and_hash_tests_passed':True,'kernel_version':(kernel/'include/linux/compile.h').read_text(),'default_rps_mode':0,'default_scope':3,'new_ifb_scope':19,'speed_improvement_measured':False}
(kit/'review-result.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2),flush=True)
