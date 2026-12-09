"""Build the optional HG633 add-on IPKs and their unsigned catalog.

Add-ons are separate from the fixed eight-package catalog: they are published
in <channel>-addons, validated on the device by luci.model.hg633addons and
never installed with the firmware. Same IPK format as build-opkg-feed.py:
real Debian ar/ipk, no install scripts, fixed timestamps.
"""
from pathlib import Path
import argparse,gzip,hashlib,json,runpy,time
ADDONS={
 'hg633-nextdns':{'name':'NextDNS profiles','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Per-device NextDNS profiles over DoH with health-checked fallback to the router DNS. Add-on, adapted from hg633-nextdns 1.0.0-4.','binaries':{}},
 'hg633-gecikme-haritasi':{'name':'Gecikme Haritasi','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Gecikmeharitasi.net latency/route analysis with an optional probe service (off by default). Add-on, adapted from 3.1.5-2.',
  'binaries':{'usr/libexec/gecikme-haritasi/curl.bin':'curl'}},
 'hg633-cloudflared':{'name':'Cloudflare Tunnel','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Cloudflare Tunnel connector (cloudflared 2026.11.2, HTTP/2) for access without open ports. Refuses to run while root has no password.',
  'binaries':{'usr/libexec/hg633-cloudflared/cloudflared':'cloudflared'}},
 'hg633-usb-storage':{'name':'USB storage','requires':['hg633-core','hg633-network'],
  'description':'File manager, safe removal and an optional LAN share (port 8000) for USB disks (FAT32/ext2/ext3). Nothing on the disk is executed.','binaries':{}}
}
def mode(path):
 return 493 if path.startswith(('usr/sbin/','usr/bin/','usr/libexec/','usr/share/hg633-addons/')) else 420
def build(repo,binaries,output,main_catalog,previous=None):
 feed=runpy.run_path(str(repo/'tools/build-opkg-feed.py'));tar,ar=feed['tar'],feed['ar']
 main=json.loads(main_catalog.read_bytes());prior={}
 if previous and previous.is_file():prior={p['id']:p for p in json.loads(previous.read_bytes())['packages']}
 output.mkdir(parents=True,exist_ok=True);generation=int(time.time());entries=[];index=[]
 for pid,d in ADDONS.items():
  root=repo/'components/addons'/pid/'payload';files=[]
  for f in sorted(root.rglob('*')):
   if f.is_file():files.append((f.relative_to(root).as_posix(),f.read_bytes()))
  for dst,src in d['binaries'].items():files.append((dst,(binaries/src).read_bytes()))
  files.sort();assert len({n for n,_ in files})==len(files)
  for n,_ in files:assert not n.startswith(('etc/','root/')) and not n.endswith('.ko'),n
  inv=[{'path':n,'size':len(b),'mode':mode(n),'sha256':hashlib.sha256(b).hexdigest()} for n,b in files]
  content=hashlib.sha256(json.dumps(inv,sort_keys=True).encode()).hexdigest()[:12]
  old=prior.get(pid,{});version=old['version'] if old.get('content')==content else '1.'+str(generation)+'.'+content
  filename=pid+'_'+version+'_arm.ipk'
  control='Package: '+pid+'\nVersion: '+version+'\nArchitecture: arm\nMaintainer: HG633 Port maintainers\nSection: net\nPriority: optional\n'
  control+='Depends: '+', '.join(k+' (>= 1)' for k in sorted(d['requires']))+'\n'
  control+='Description: '+d['name']+'. '+d['description']+'\n'
  body=ar([('debian-binary',b'2.0\n'),('control.tar.gz',tar([('control',control.encode(),420)])),('data.tar.gz',tar([(n,b,mode(n)) for n,b in files]))])
  (output/filename).write_bytes(body);digest=hashlib.sha256(body).hexdigest()
  entries.append({'id':pid,'name':d['name'],'description':d['description'],'files':inv,'version':version,'content':content,'filename':filename,'bytes':len(body),'sha256':digest,'requires':sorted(d['requires']),'architecture':'arm'})
  url='https://github.com/ozgunokan/HG633-Packages/releases/download/'+pid+'-'+version+'/'+filename
  index.append(control+'Filename: '+url+'\nSize: '+str(len(body))+'\nSHA256sum: '+digest+'\n')
 catalog={'schema':3,'generation':generation,'board':main['board'],'kernel':main['kernel'],'packages':entries}
 raw=('\n'.join(index)+'\n').encode();(output/'Packages').write_bytes(raw);(output/'Packages.gz').write_bytes(gzip.compress(raw,mtime=0))
 (output/'catalog.unsigned.json').write_bytes((json.dumps(catalog,separators=(',',':'))+'\n').encode())
 assert (output/'catalog.unsigned.json').stat().st_size<=65536
 return {'packages':[{k:p[k] for k in ['id','version','filename','bytes','sha256']} for p in entries]}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1]);p.add_argument('--binaries',type=Path,required=True)
 p.add_argument('--output',type=Path,required=True);p.add_argument('--main-catalog',type=Path,required=True);p.add_argument('--previous',type=Path);a=p.parse_args()
 print(json.dumps(build(a.repo,a.binaries,a.output,a.main_catalog,a.previous),indent=2))
