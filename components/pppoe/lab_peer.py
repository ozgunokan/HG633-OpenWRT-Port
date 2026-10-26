"""Restricted PPPoE lab peer: only HG633 MAC + explicit hg633-lab service.

Run manually with sudo on the Ubuntu VM. No default routes, DNS changes,
forwarding or NAT are installed. Temporary VLAN and owned PPP children are
removed at exit. The peer uses noauth; this is not an ISP PAP/CHAP test.
"""
import os,socket,struct,subprocess,select,time,json,signal,sys
from pathlib import Path
if os.geteuid()!=0:raise SystemExit('Run: sudo python3 ~/hg633/hg633-pppoe-lab-peer.py')
interface='ens33';vlanif='hg633lab35';client=bytes.fromhex('00e0fc555557');service=b'hg633-lab'
work=Path.home()/'hg633/hg633-pppoe-lab';work.mkdir(exist_ok=True)
lock=Path('/run/hg633-pppoe-lab.lock')
try:lock.mkdir()
except FileExistsError:raise SystemExit('Lab peer already running or stale lock; inspect before retrying')
sockets=[];children={};logs={};created=False;report={'peer_authentication':'noauth lab only','padi':{},'padr':{},'sessions':{}}
def tags(data):
 result=[]
 while data:
  if len(data)<4:raise ValueError('short tag')
  t,n=struct.unpack('!HH',data[:4]);data=data[4:]
  if n>len(data):raise ValueError('long tag')
  result.append((t,data[:n]));data=data[n:]
 return result
def tag(t,data):return struct.pack('!HH',t,len(data))+data
def stop(mode):
 p=children.pop(mode,None)
 if p is not None:
  if p.poll() is None:
   p.terminate()
   try:p.wait(4)
   except subprocess.TimeoutExpired:p.kill();p.wait()
  logs.pop(mode).close()
def exiting(*_):raise KeyboardInterrupt()
signal.signal(signal.SIGTERM,exiting)
try:
 assert not Path('/sys/class/net/'+vlanif).exists(),'Temporary VLAN name is already in use'
 subprocess.run(['ip','link','add','link',interface,'name',vlanif,'type','vlan','id','35'],check=True);created=True
 subprocess.run(['ip','link','set',vlanif,'up'],check=True)
 mac=bytes.fromhex(Path('/sys/class/net/'+interface+'/address').read_text().strip().replace(':',''))
 for dev,mode in [(interface,'untagged'),(vlanif,'vlan35')]:
  s=socket.socket(socket.AF_PACKET,socket.SOCK_RAW,socket.htons(3));s.bind((dev,0));sockets.append((s,dev,mode))
 print('HG633_PPPOE_LAB_READY: restricted to 00:e0:fc:55:55:57, service hg633-lab; untagged + VLAN 35',flush=True)
 end=time.monotonic()+1800;seen={}
 while time.monotonic()<end:
  ready,_,_=select.select([x[0] for x in sockets],[],[],1)
  for s,dev,mode in sockets:
   if s not in ready:continue
   frame=s.recv(65535)
   if len(frame)<20 or frame[6:12]!=client or frame[12:14]!=b'\x88\x63':continue
   ver,code,sid,n=struct.unpack('!BBHH',frame[14:20])
   if ver!=0x11 or n>len(frame)-20:continue
   if code==0xa7:stop(mode);continue
   try:ts=tags(frame[20:20+n])
   except ValueError:continue
   requested=next((v for t,v in ts if t==0x0101),None)
   if requested!=service:continue
   unique=next((v for t,v in ts if t==0x0103),b'')
   if len(unique)>64:continue
   payload=tag(0x0101,service)+tag(0x0102,b'HG633-Lab')+tag(0x0103,unique)
   if code==0x09:
    report['padi'][mode]=report['padi'].get(mode,0)+1;reply=0x07;session=0
   elif code==0x19:
    report['padr'][mode]=report['padr'].get(mode,0)+1;session=0x3344 if mode=='vlan35' else 0x3345;reply=0x65
    if seen.get(mode)!=unique or mode not in children or children[mode].poll() is not None:
     stop(mode);seen[mode]=unique
     log=(work/(mode+'-pppd.log')).open('ab');logs[mode]=log
     args=['/usr/sbin/pppd','nodetach','noauth','hide-password','nodefaultroute','noipv6',
      'plugin','/usr/lib/pppd/2.4.9/rp-pppoe.so','nic-'+dev,'rp_pppoe_sess',str(session)+':'+':'.join('%02x'%v for v in client),
      'ifname','hg633peer','linkname','hg633-lab-'+mode,'198.18.0.1:198.18.0.2','ms-dns','192.168.5.1',
      'mtu','1492','mru','1492','ip-up-script','/bin/true','ip-down-script','/bin/true','lcp-echo-interval','10','lcp-echo-failure','3']
     children[mode]=subprocess.Popen(args,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT)
     report['sessions'][mode]=report['sessions'].get(mode,0)+1
   else:continue
   s.send(client+mac+b'\x88\x63'+struct.pack('!BBHH',0x11,reply,session,len(payload))+payload)
   (work/'discovery.json').write_text(json.dumps(report,indent=2))
except KeyboardInterrupt:pass
finally:
 for mode in list(children):stop(mode)
 for s,_,_ in sockets:s.close()
 if created:subprocess.run(['ip','link','delete',vlanif],check=False)
 (work/'discovery.json').write_text(json.dumps(report,indent=2));lock.rmdir()
