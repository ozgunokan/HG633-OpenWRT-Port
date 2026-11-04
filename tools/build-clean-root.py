"""Build an isolated, sanitized DATA root seed; never touches a device or DATA.

Requires the documented owner-local base root and the reviewed staged #52
payload. The output is a first-install candidate, not stock web-flash firmware.
"""
from pathlib import Path, PurePosixPath
import argparse, copy, gzip, hashlib, io, json, re, runpy, tarfile

def uci(kind,section,values):
    def quote(s):return "'"+str(s).replace("'","'\\''")+"'"
    return ('config '+kind+' '+quote(section)+'\n'+''.join('\toption '+k+' '+quote(v)+'\n'for k,v in values.items())).encode()

def clean_configs(payload):
    files={
      'wan-config/network':uci('wan','wan',dict(uplink='ethernet',dsl_mode='vdsl',enabled='0',protocol='dhcp',ip='',netmask='255.255.255.0',gateway='',dns='',vlan='',username='',password='',service='',mtu='1492',bridge_port='lan4',bridge_tagged='0',bridge_vid='',ipv6='0',ipv6_address='try',ipv6_pd='auto',ipv6_dns_auto='1',ipv6_dns='')),
      'lan-config/network':uci('lan','lan',dict(ip='192.168.50.1',netmask='255.255.255.0',dhcp='1',start='192.168.50.100',stop='192.168.50.199',lease='3600',dns='192.168.50.1',hosts='')),
      'firewall-config/firewall':uci('settings','settings',dict(wan_ping='0',wan_ping6='0')),
      'sqm-config/sqm':uci('sqm','main',dict(enabled='0',interface='auto',qdisc='fq_codel',script='simplest.qos',linklayer='ethernet',upload='90000',download='90000',overhead='30',mpu='64',target='5',interval='100',limit='1024',flows='1024',ecn='1')),
      'doh-config/doh':uci('doh','main',dict(enabled='0',provider='cloudflare',redirect='1',custom_url='',custom_primary='',custom_secondary='',transport='auto',custom_primary6='',custom_secondary6='')),
      'admin-config/ssh':uci('ssh','main',dict(enabled='0',interface='both',port='22',password_auth='1',root_login='1',forwarding='0',keepalive='0',idle='0')),
      'offload-config/offload':uci('offload','main',dict(mode='off')),
      'theme-config/theme':uci('theme','main',dict(mode='light')),
      'time-config/time':uci('time','main',dict(enabled='1',zone='Europe/Istanbul',servers='162.159.200.1 162.159.200.123')),
      'dsl-snr/target':b'0\n',
    }
    strategy=(payload/'opt/zapret/hg633-strategy.txt').read_text().strip()
    files['zapret-config/zapret']=uci('zapret','main',dict(enabled='0',mode='hostlist',tcp_ports='80,443',udp_ports='443',tcp_out='9',tcp_in='3',udp_out='9',udp_in='0',log='0',strategy=strategy,hosts='',exclude='',google=''))
    for name in ['hosts-user.txt','hosts-exclude.txt','hosts-google.txt','hosts-auto.txt']:
        files['zapret-config/'+name]=b''
    wifi=b''.join(uci('radio',dev,dict(enabled='1',ssid='HG633-OpenWrt-'+band,key='UNPROVISIONED-FACTORY-READ-REQUIRED',channel=ch,country='PA',power='100',encryption='wpa2',cipher='ccmp',wep_auth='open',width='20',dfs='1',dfs_protection='1'))for dev,band,ch in [('wl0','2G','6'),('wl1','5G','36')])
    files.update({'wifi-config/wifi':wifi,'wifi-config/wifi.factory-seed':wifi,'wifi-config/factory.request':b'HG633_FACTORY_WIFI_V1\n'})
    return {'etc/hg633/'+k:v for k,v in files.items()}

def build(base,payload,repo,catalog,kernel,output):
    assert not output.exists(),'Use a new output directory'
    output.mkdir(parents=True,mode=0o700);entries={};denied=[]
    def put(name,data,mode=0o600):
        m=tarfile.TarInfo(name);m.mode=mode;m.size=len(data);entries[name]=(m,data)
    # Immutable code only; all custom configuration, runtime state and user
    # home files are dropped and replaced with the explicit defaults below.
    def keep(name):
        p=PurePosixPath(name);assert not p.is_absolute()and'..'not in p.parts
        if name.split('/')[0]not in {'bin','sbin','lib','usr','etc','dev','proc','sys','tmp','root','vendor','opt','www','v','var'}:return False
        if name.startswith(('root/','tmp/','var/')):return False
        if name.startswith('etc/hg633/')and name not in {'etc/hg633/network-start.sh','etc/hg633/storage-release','etc/hg633/sqm-kernel-ready'}:return False
        if name.startswith(('etc/dropbear/','etc/ppp/chap-secrets','etc/ppp/pap-secrets')):return False
        if name=='usr/share/hg633-routing/wifi-rf.json':return False
        if any(s in name for s in ['.previous','.before','authorized_keys','host_rsa','.ssh/','wifi-rf/','rf-profile','backup','capture']):return False
        if name.endswith(('.log','.pcap','.rar','.zip','.tar','.tar.gz','.tgz')):return False
        return True
    with tarfile.open(base,'r:gz')as t:
        for item in t:
            name=item.name.removeprefix('./').rstrip('/')
            if not name:continue
            data=t.extractfile(item).read()if item.isfile()else b''
            if item.isfile()and(name in {'etc/passwd','etc/shadow','etc/hg633/host_rsa'}or'authorized_keys'in name):
                if name.endswith(('passwd','shadow')):
                    denied.extend(x.split(b':')[1]for x in data.splitlines()if len(x.split(b':'))>1 and x.split(b':')[1].startswith(b'$'))
                elif data:denied.append(data)
            if item.isfile()and name.startswith('etc/hg633/'):
                import shlex
                for line in data.decode(errors='replace').splitlines():
                    if re.match(r'\s*option\s+(?:key|password|username)\s+',line):
                        try:
                            parts=shlex.split(line)
                            if len(parts)==3 and len(parts[2])>=8:denied.append(parts[2].encode())
                        except ValueError:pass
            if not keep(name):continue
            assert item.isfile()or item.isdir()or item.issym()or item.ischr()or item.isblk(),name
            item=copy.copy(item);item.name=name;item.uid=item.gid=item.mtime=0;item.uname=item.gname=''
            entries[name]=(item,data)
    # Overlay the exact reviewed #52 binaries/modules and current sources.
    for path in payload.rglob('*'):
        if path.is_file():
            name=path.relative_to(payload).as_posix()
            if not keep(name):continue
            put(name,path.read_bytes(),0o755 if name.startswith(('usr/sbin/','usr/libexec/'))or name.endswith('.sh')or name=='opt/zapret/nfq/nfqws'else 0o644)
    passwd=entries['etc/passwd'][1].decode();passwd='\n'.join(':'.join([row.split(':')[0],''if row.startswith('root:')else'!',*row.split(':')[2:]])for row in passwd.splitlines()if row)+ '\n'
    put('etc/passwd',passwd.encode());entries.pop('etc/shadow',None)
    put('etc/hosts',b'127.0.0.1 localhost\n',0o644);put('etc/resolv.conf',b'nameserver 127.0.0.1\n',0o644)
    for name in ['etc/dnsmasq.conf','etc/firewall.user','etc/ppp/options']:put(name,b'',0o644)
    put('etc/rc.local',b'#!/bin/sh\nexit 0\n',0o755)
    put('etc/opkg.conf',b'# Lists are verified by LuCI Software / hg633opkg (signed HG633 feed).\ndest root /\nlists_dir ext /var/opkg-lists\narch all 1\narch arm 10\n',0o644)
    for name in ['network','dhcp','firewall','dropbear','uhttpd']:put('etc/config/'+name,b'',0o600)
    put('etc/config/system',uci('system','system',dict(hostname='HG633',timezone='UTC',zonename='UTC',description='',notes='')))
    for name,data in clean_configs(payload).items():put(name,data)
    put('usr/sbin/hg633-firstboot',(repo/'tools/clean-firstboot.sh').read_bytes(),0o755)
    name='etc/hg633/network-start.sh';m,data=entries[name]
    marker=b'if /bin/sh /usr/sbin/hg633-ssh-start'
    assert marker in data,'Expected persistent startup hook'
    data=data.replace(marker,b'/bin/sh /usr/sbin/hg633-firstboot > /tmp/hg633-firstboot.log 2>&1 || echo HG633_FIRSTBOOT_KEY_FAILED > /dev/console\n    '+marker,1)
    m.size=len(data);entries[name]=(m,data)
    c=json.loads(catalog.read_bytes());assert runpy.run_path(str(repo/'main/opkg-seed.py'))['seed'](entries,c,kernel.read_text())==8
    # Private fingerprints are never serialized into the public report.
    forbidden=re.compile(br'ssh-(?:rsa|ed25519) AAAA[A-Za-z0-9+/]{60}|(?m:^root:\$[156]\$)')
    for name,(item,data)in entries.items():
        if item.isfile():
            assert not forbidden.search(data),'Credential marker: '+name
            assert not any(secret in data for secret in denied if len(secret)>20),'Inherited credential: '+name
    assert b"option enabled '0'"in entries['etc/hg633/wan-config/network'][1]
    assert b"option vlan ''"in entries['etc/hg633/wan-config/network'][1]
    assert b"option username ''"in entries['etc/hg633/wan-config/network'][1]
    for family in ['zapret','sqm','doh']:
        assert b"option enabled '0'"in entries['etc/hg633/'+family+'-config/'+family][1]
    assert not any(n.startswith('etc/hg633/wifi-rf/')or n.endswith('host_rsa')or'authorized_keys'in n for n in entries)
    # Include required empty parents without copying their old state.
    for name in list(entries):
        for parent in PurePosixPath(name).parents:
            p=parent.as_posix()
            if p!='.'and p not in entries:
                m=tarfile.TarInfo(p);m.type=tarfile.DIRTYPE;m.mode=0o755;entries[p]=(m,b'')
    target=output/'HG633-clean-DATA-root.tar.gz'
    with target.open('wb')as raw,gzip.GzipFile(fileobj=raw,mode='wb',mtime=0)as gz,tarfile.open(fileobj=gz,mode='w',format=tarfile.USTAR_FORMAT)as t:
        for name,(m,data)in sorted(entries.items()):
            m.uid=m.gid=m.mtime=0;m.uname=m.gname='';t.addfile(m,io.BytesIO(data)if m.isfile()else None)
    with tarfile.open(target)as t:
        for m in t:
            if m.isfile():assert t.extractfile(m).read()==entries[m.name][1]
    report={'scope':'Clean first-install DATA seed candidate; no device access','files':sum(m.isfile()for m,_ in entries.values()),'bytes':target.stat().st_size,'sha256':hashlib.sha256(target.read_bytes()).hexdigest(),'WAN_PPPoE_VLAN_credentials_empty_WAN_disabled':True,'Zapret_SQM_DoH_disabled':True,'SNR_auto':True,'LAN_DHCP_enabled':True,'WiFi_factory_request_and_exact_seed_guard':True,'factory_RF_and_host_keys_excluded':True,'fresh_hardware_installation_tested':False}
    (output/'clean-root-report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
    return target

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for name in ['base','payload','repo','catalog','kernel','output']:p.add_argument('--'+name,type=Path,required=True)
    a=p.parse_args();build(a.base,a.payload,a.repo,a.catalog,a.kernel,a.output)
