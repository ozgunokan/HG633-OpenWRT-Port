"""Build the optional HG633 add-on IPKs and their unsigned catalog.

Add-ons are separate from the fixed eight-package catalog: they are published
in <channel>-addons, validated on the device by luci.model.hg633addons and
never installed with the firmware. Same IPK format as build-opkg-feed.py:
real Debian ar/ipk, no install scripts, fixed timestamps.

--extra builds the catalog-defined add-ons instead (r32+, <channel>-extra):
components/addons/hg633-addon-<slug>/addon.json gives name, description and
requires; files must stay inside the paths the device derives from the slug
(generic_prefixes, the same rule as hg633addons.lua). Such an add-on needs no
firmware or downloader change.
"""
from pathlib import Path
import argparse,gzip,hashlib,json,re,runpy,time
ADDONS={
 'hg633-nextdns':{'name':'NextDNS profiles','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Per-device NextDNS profiles over DoH with health-checked fallback to the router DNS. Add-on, adapted from hg633-nextdns 1.0.0-4.','binaries':{}},
 'hg633-gecikme-haritasi':{'name':'Gecikme Haritasi','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Gecikmeharitasi.net latency/route analysis with an optional probe service (off by default). Add-on, adapted from 3.1.5-2.',
  'binaries':{'usr/libexec/gecikme-haritasi/curl.bin':'curl'}},
 'hg633-cloudflared':{'name':'Cloudflare Tunnel','requires':['hg633-core','hg633-doh','hg633-network'],
  'description':'Cloudflare Tunnel connector (cloudflared 2026.11.2, HTTP/2) for access without open ports. Refuses to run while root has no password.',
  'binaries':{'usr/libexec/hg633-cloudflared/cloudflared':'cloudflared'}},
 'hg633-tailscale':{'name':'Tailscale','requires':['hg633-core','hg633-network'],
  'description':'Tailscale 1.106.6 (userspace networking): reach the router and the home network from your tailnet, optional exit node. No open ports.',
  'binaries':{'usr/libexec/hg633-tailscale/tailscaled':'tailscaled'}},
 'hg633-usb-storage':{'name':'USB storage','requires':['hg633-core','hg633-network'],
  'description':'File manager, safe removal and an optional LAN share (port 8000) for USB disks (FAT32/ext2/ext3). Nothing on the disk is executed.','binaries':{}}
}
BASE={'hg633-core','hg633-network','hg633-doh'}
def generic_slug(pid):
 m=re.fullmatch(r'hg633-addon-([a-z0-9]+(?:-[a-z0-9]+)*)',pid)
 return m.group(1) if m and len(m.group(1))<=24 else None
def generic_prefixes(pid):
 m=generic_slug(pid).replace('-','_');L='usr/lib/lua/luci/'
 return [L+'controller/hg633addon_'+m+'.lua',L+'model/hg633addon_'+m+'.lua',L+'view/hg633addon_'+m+'/',
  'www/luci-static/hg633addon_'+m+'/','usr/libexec/'+pid+'/','usr/share/hg633-addons/'+pid+'/']
def generic_definition(folder):
 """Read and check components/addons/hg633-addon-*/addon.json; returns the ADDONS-style entry."""
 pid=folder.name;assert generic_slug(pid),'Invalid add-on id '+pid
 d=json.loads((folder/'addon.json').read_text());assert set(d)<={'name','description','requires','binaries'},'Unknown addon.json field'
 assert isinstance(d['name'],str) and 0<len(d['name'])<=48 and not re.search(r'[\x00-\x1f<>&"\']',d['name']),'Invalid name'
 assert isinstance(d['description'],str) and len(d['description'])<=256 and '\n' not in d['description'],'Invalid description'
 req=sorted(d['requires']);assert 'hg633-core' in req and set(req)<=BASE and len(set(req))==len(req),'requires: hg633-core plus optionally hg633-network, hg633-doh'
 prefixes=generic_prefixes(pid)
 for f in sorted((folder/'payload').rglob('*')):
  if f.is_file():
   rel=f.relative_to(folder/'payload').as_posix()
   assert any(rel.startswith(p) for p in prefixes),pid+': '+rel+' is outside '+', '.join(prefixes)
   assert f.stat().st_size<=2097152,pid+': '+rel+' is larger than 2 MB'
 # Optional native files built from source in the add-on folder (recipe in
 # its BUILD.md), taken from --binaries: only under usr/libexec/<id>/.
 binaries=d.get('binaries',{});assert isinstance(binaries,dict) and len(binaries)<=4,'binaries: object with at most 4 files'
 for dst,src in binaries.items():
  assert isinstance(dst,str) and dst.startswith('usr/libexec/'+pid+'/') and re.fullmatch(r'[a-z0-9_./-]+',dst) and '..' not in dst,pid+': binary path '+str(dst)
  assert isinstance(src,str) and re.fullmatch(r'[A-Za-z0-9_.-]+',src),pid+': binary source '+str(src)
  assert not (folder/'payload'/dst).exists(),pid+': '+dst+' is both a payload file and a binary'
 return {'name':d['name'],'requires':req,'description':d['description'],'binaries':dict(binaries)}
def generic_addons(source):
 return {f.name:generic_definition(f) for f in sorted(source.glob('hg633-addon-*')) if f.is_dir()}
def mode(path):
 return 493 if path.startswith(('usr/sbin/','usr/bin/','usr/libexec/','usr/share/hg633-addons/')) else 420
def build(repo,binaries,output,main_catalog,previous=None,extra=False,source=None):
 feed=runpy.run_path(str(repo/'tools/build-opkg-feed.py'));tar,ar=feed['tar'],feed['ar']
 main=json.loads(main_catalog.read_bytes());prior={}
 if previous and previous.is_file():prior={p['id']:p for p in json.loads(previous.read_bytes())['packages']}
 output.mkdir(parents=True,exist_ok=True);generation=int(time.time());entries=[];index=[]
 source=source or repo/'components/addons'
 items=generic_addons(source) if extra else ADDONS
 assert items,'No add-ons to build'
 for pid,d in items.items():
  root=source/pid/'payload';files=[]
  for f in sorted(root.rglob('*')):
   if f.is_file():files.append((f.relative_to(root).as_posix(),f.read_bytes()))
  for dst,src in d['binaries'].items():
   data=(binaries/src).read_bytes();assert not extra or len(data)<=2097152,pid+': '+dst+' is larger than 2 MB'
   files.append((dst,data))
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
 assert (output/'catalog.unsigned.json').stat().st_size<=65536 and len(entries)<=16
 return {'packages':[{k:p[k] for k in ['id','version','filename','bytes','sha256']} for p in entries]}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1]);p.add_argument('--binaries',type=Path,required=True)
 p.add_argument('--output',type=Path,required=True);p.add_argument('--main-catalog',type=Path,required=True);p.add_argument('--previous',type=Path)
 p.add_argument('--extra',action='store_true',help='build the catalog-defined hg633-addon-* add-ons (<channel>-extra)')
 p.add_argument('--source',type=Path,help='add-on sources (default components/addons)');a=p.parse_args()
 print(json.dumps(build(a.repo,a.binaries,a.output,a.main_catalog,a.previous,a.extra,a.source),indent=2))
