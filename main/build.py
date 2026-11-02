"""Rebuild the private HG633 MAIN release: verified boot files + current DATA root.

This is a two-part release, not a generic sysupgrade image. Does not flash,
format DATA, or overwrite an existing installation.
"""
from pathlib import Path, PurePosixPath
import tarfile, hashlib, json, io, struct, zlib, re, runpy
kit=Path(__file__).resolve().parent
private=kit/'private'
pins=json.loads((kit/'input-sha256.json').read_text())
for name,h in pins.items():
 assert hashlib.sha256((private/name).read_bytes()).hexdigest()==h, name

def retained(name):
 p=PurePosixPath(name)
 assert not p.is_absolute() and '..' not in p.parts
 # Temporary session authorization, backups, previous keys and test state
 # belong outside a fresh installation. The persistent password/host key and
 # confirmed Wi-Fi settings remain private inputs to this personal release.
 if name in ('dev/hg633_factory_ro','dev/hg633_rf_ro') or name.startswith(('tmp/hg633-factory-provision','tmp/hg633-rf-review')): return False
 if name=='usr/share/hg633-routing/wifi-rf.json' or name=='etc/hg633/wifi-rf' or name.startswith('etc/hg633/wifi-rf/') or name=='tmp/hg633-rf' or name.startswith('tmp/hg633-rf/'): return False
 if name=='etc/hg633/update' or name.startswith('etc/hg633/update/'): return False
 if name=='etc/hg633/firmware-update' or name.startswith('etc/hg633/firmware-update/'): return False
 if name=='etc/hg633/offload-qualification' or name.startswith('etc/hg633/offload-qualification/'): return False
 if name=='etc/hg633/settings-recovery' or name.startswith('etc/hg633/settings-recovery/'): return False
 if name in ('etc/dropbear/authorized_keys','etc/resolv.conf','etc/ld.so.cache'): return False
 if name.startswith('etc/hg633/'):
  if any(x in name for x in ('before','backup','wifi-test','storage-boot-proof')): return False
  if name.endswith('wifi.previous'): return False
 if name.endswith('.before-tealdark'): return False
 return True

entries={}
for filename in ('base-root-seed.tar.gz','running-source.tar.gz'):
 with tarfile.open(private/filename,'r:gz') as tar:
  for member in tar:
   name=member.name.removeprefix('./').rstrip('/')
   if not name or not retained(name): continue
   assert member.isfile() or member.isdir() or member.issym() or member.ischr() or member.isblk(),name
   data=tar.extractfile(member).read() if member.isfile() else b''
   member.name=name;member.uid=member.gid=0;member.uname=member.gname='';member.mtime=0
   if name in ('etc/hg633/host_rsa','etc/passwd','etc/shadow','etc/hg633/wifi-config/wifi'): member.mode=0o600
   entries[name]=(member,data)

# Fresh personal release seeds use PA, without copying a per-board label key
# into public source. Application-only updates never replace saved Wi-Fi config.
_wifi_name='etc/hg633/wifi-config/wifi'
_wifi_member,_wifi_data=entries[_wifi_name]
_wifi_data,_countries=re.subn(rb"(?m)^([ \t]*option[ \t]+country[ \t]+)'[^'\r\n]*'",rb"\g<1>'PA'",_wifi_data)
assert _countries==2, 'Expected two private Wi-Fi country fields'
# Optional per-device label provisioning. Never ship one board's key as a
# universal default, and never include this file in the application package.
_label_file=private/'factory-wifi-key.txt'
_factory_page=private/'factory-wifi-record.bin'
_label=None
if _factory_page.exists():
 _label=runpy.run_path(str(kit/'factory-wifi.py'))['recover'](_factory_page.read_bytes())
 if _label_file.exists():assert _label==_label_file.read_bytes().rstrip(b'\r\n'), 'Factory record/manual label mismatch'
elif _label_file.exists():
 _label=_label_file.read_bytes().rstrip(b'\r\n')
if _label is not None:
 assert 8<=len(_label)<=63 and all(32<=b<=126 and b!=44 for b in _label), 'Invalid private label key'
 _quoted=b"'"+_label.replace(b"'",b"'\\''")+b"'"
 _wifi_data,_keys=re.subn(rb"(?m)^([ \t]*option[ \t]+key[ \t]+)[^\r\n]*",lambda m:m[1]+_quoted,_wifi_data)
 assert _keys==2, 'Expected two private Wi-Fi key fields'
_wifi_member.size=len(_wifi_data);entries[_wifi_name]=(_wifi_member,_wifi_data)
# Explicit fresh-seed request only. Application updates cannot create this guard.
for _name,_data in (('factory.request',b'HG633_FACTORY_WIFI_V1\n'),('wifi.factory-seed',_wifi_data)):
 _member=tarfile.TarInfo('etc/hg633/wifi-config/'+_name);_member.uid=_member.gid=_member.mtime=0;_member.mode=0o600;_member.size=len(_data)
 entries[_member.name]=(_member,_data)


# Text application sources are editable build inputs, independently of the
# private base snapshot. Later UI changes belong here instead of reinstalling
# one of the historical stage packages.
payload=kit/'payload'
if payload.exists():
 for path in sorted(payload.rglob('*')):
  if not path.is_file():continue
  name=path.relative_to(payload).as_posix()
  assert retained(name)
  assert not name.startswith('etc/hg633/wifi-config/')
  member=tarfile.TarInfo(name);member.uid=member.gid=0;member.mtime=0
  member.mode=0o755 if name.startswith(('usr/sbin/','sbin/','usr/libexec/hg633-')) or name.endswith('.sh') or name=='opt/zapret/nfq/nfqws' else 0o644
  data=path.read_bytes();member.size=len(data);entries[name]=(member,data)

# The image already contains the exact audited package payload. Seed matching
# opkg records so integrated components do not appear as uninstalled after setup.
_catalog=json.loads((kit/'opkg-catalog.json').read_bytes())
_seed=runpy.run_path(str(kit/'opkg-seed.py'))
assert _seed['seed'](entries,_catalog,(kit/'kernel-id.txt').read_text())==8

required=['usr/lib/lua/luci/model/hg633wifi.lua','usr/lib/lua/luci/model/hg633wificaps.lua',
 'usr/lib/lua/luci/controller/hg633wifi.lua','usr/lib/lua/luci/controller/hg633.lua',
 'usr/lib/lua/luci/view/hg633/wifi-settings.htm','usr/lib/lua/luci/view/hg633/overview.htm',
 'usr/lib/lua/luci/view/themes/hg633-modern/header.htm','usr/lib/lua/luci/view/themes/hg633-modern/footer.htm',
 'www/luci-static/hg633-modern/cascade.css','www/cgi-bin/luci','usr/sbin/uhttpd',
 'usr/sbin/hg633-wifi-apply','usr/sbin/hg633-wifi-start','usr/sbin/hg633-web-start',
 'usr/sbin/hg633-routing-start','usr/sbin/hg633-ssh-start','sbin/hg633-supervisor',
 'etc/hg633/network-start.sh','etc/hg633/wifi-config/wifi','etc/config/luci',
 'usr/lib/lua/luci/model/hg633lan.lua','usr/lib/lua/luci/controller/hg633lan.lua',
 'usr/lib/lua/luci/view/hg633/lan-settings.htm','usr/sbin/hg633-lan-apply','etc/hg633/lan-config/network',
 'usr/lib/lua/luci/controller/hg633interfaces.lua','usr/lib/lua/luci/view/hg633/interfaces.htm',
 'usr/lib/lua/luci/view/hg633/devices.htm','usr/lib/lua/luci/view/hg633/network-globals.htm',
 'usr/lib/lua/luci/model/hg633wan.lua','usr/lib/lua/luci/controller/hg633wan.lua',
 'usr/lib/lua/luci/view/hg633/wan-settings.htm','usr/sbin/hg633-wan-apply',
 'usr/share/hg633-routing/wan-renew.sh','usr/lib/lua/luci/hg633json.lua','etc/hg633/wan-config/network']
required += ['usr/lib/lua/luci/model/hg633firewall.lua','usr/lib/lua/luci/controller/hg633firewall.lua',
 'usr/lib/lua/luci/view/hg633/firewall-settings.htm','usr/sbin/hg633-firewall-apply',
 'etc/hg633/firewall-config/firewall','lib/modules/hg633_xt_conntrack.ko','usr/lib/iptables/libxt_conntrack.so']
required += ['usr/lib/lua/luci/model/hg633upgrade.lua','usr/lib/lua/luci/model/hg633upgradejson.lua',
 'usr/lib/lua/luci/controller/hg633upgrade.lua','usr/lib/lua/luci/view/hg633/upgrade.htm',
 'usr/sbin/hg633-upgrade','usr/sbin/hg633-sha256','sbin/sysupgrade']
required += ['usr/lib/lua/luci/model/hg633wanlink.lua','usr/share/hg633-routing/ppp-up.sh',
 'usr/share/hg633-routing/ppp-down.sh','v/cli/debug/sdk/sd56xx/level_0/special_pkt/get_act',
 'usr/sbin/pppd','usr/lib/pppd/2.4.4/rp-pppoe.so','lib/modules/hg633_pppox.ko',
 'lib/modules/hg633_pppoe.ko','lib/modules/hg633_8021q.ko','v/cli/api/intf/add','v/cli/api/intf/delete']
required += ['usr/sbin/hg633-rps-start','usr/lib/lua/luci/model/hg633changes.lua','usr/lib/lua/luci/controller/hg633changes.lua','usr/lib/lua/luci/view/hg633/changes.htm','www/luci-static/hg633-modern/changes.js','www/luci-static/hg633-modern/changes.css']
required += ['usr/lib/lua/luci/model/hg633admin.lua','usr/lib/lua/luci/controller/hg633admin.lua',
 'usr/lib/lua/luci/view/hg633/admin.htm','usr/sbin/hg633-admin','usr/lib/lua/luci/controller/admin/system.lua']
required += ['usr/lib/lua/luci/model/hg633time.lua','usr/lib/lua/luci/controller/hg633time.lua',
 'usr/lib/lua/luci/view/hg633/time.htm','usr/sbin/hg633-time','usr/sbin/hg633-time-start','usr/sbin/hg633-ntp-event','usr/sbin/ntpd']
required += ['usr/lib/lua/luci/model/hg633doh.lua', 'usr/lib/lua/luci/controller/hg633doh.lua', 'usr/lib/lua/luci/view/hg633/dns.htm', 'usr/sbin/hg633-doh', 'usr/sbin/hg633-doh-start', 'usr/sbin/hg633-dns-check', 'usr/libexec/hg633-doh-engine', 'usr/libexec/hg633-haveged', 'usr/share/hg633-doh/ca-certificates.crt']
required += ['usr/sbin/hg633-leds','usr/sbin/hg633-leds-start']
required += ['usr/lib/lua/luci/view/hg633/password-toggle.htm']
required += ['usr/lib/lua/luci/model/hg633firmware.lua','usr/lib/lua/luci/controller/hg633firmware.lua','usr/lib/lua/luci/view/hg633/firmware.htm','usr/sbin/hg633-firmware','usr/sbin/hg633-main-flash']
required += ['usr/sbin/hg633-snr-apply','usr/sbin/hg633-snr','usr/sbin/hg633-dsl-phy','usr/lib/lua/luci/model/hg633snr.lua','usr/lib/lua/luci/model/hg633dsl.lua','usr/lib/lua/luci/controller/hg633dsl.lua','usr/lib/lua/luci/view/hg633/dsl.htm','usr/sbin/hg633-dsl-query','usr/sbin/hg633-dsl-status']
required += ['usr/lib/lua/luci/model/hg633opkg.lua', 'usr/lib/lua/luci/view/admin_system/packages.htm', 'usr/sbin/hg633-software-fetch', 'usr/lib/lua/luci/model/hg633packages.lua', 'usr/share/hg633-packages/policy.json', 'usr/share/hg633-packages/core-abi', 'usr/share/hg633-packages/network-abi']
required += ['usr/lib/lua/luci/model/hg633rf.lua','usr/sbin/hg633-factory-rf']
required += ['usr/lib/lua/luci/model/hg633factory.lua', 'usr/sbin/hg633-factory-key', 'usr/sbin/hg633-wifi-start', 'lib/modules/hg633_factory_ro.ko']
required += ['www/luci-static/hg633-modern/login.css']
assert all(p in entries for p in required)
if (kit/'dsl-dependencies.json').exists():
 for path,digest in json.loads((kit/'dsl-dependencies.json').read_text())['files'].items():
  assert hashlib.sha256(entries[path][1]).hexdigest()==digest,path
assert all(p in entries for p in ['usr/lib/lua/luci/model/hg633settings.lua','usr/lib/lua/luci/controller/hg633settings.lua','usr/lib/lua/luci/view/hg633/settings.htm','usr/sbin/hg633-settings'])
if (kit/'doh-dependencies.json').exists():
 for path,digest in json.loads((kit/'doh-dependencies.json').read_text())['files'].items():
  assert hashlib.sha256(entries[path][1]).hexdigest()==digest,path
 for path in ('usr/libexec/hg633-doh-engine','usr/libexec/hg633-haveged'):
  assert entries[path][0].mode==0o755,path
sqm_deps=kit/'sqm-dependencies.json'
if sqm_deps.exists():
 for path,digest in json.loads(sqm_deps.read_text())['files'].items():
  assert path in entries and hashlib.sha256(entries[path][1]).hexdigest()==digest,path
 assert b'config sqm' in entries['etc/hg633/sqm-config/sqm'][1]
 # This personal release now retains the qualified daily profile: the user
 # measured 66.3/42.4 Mbps and 14 ms upload-loaded latency over distant Wi-Fi.
 # Reject accidental rate/default drift rather than keeping the old off default.
 assert b"option enabled '1'" in entries['etc/hg633/sqm-config/sqm'][1]
 assert b"option download '90000'" in entries['etc/hg633/sqm-config/sqm'][1]
 assert b"option upload '45000'" in entries['etc/hg633/sqm-config/sqm'][1]
 assert b'hg633-sqm-start' in entries['usr/sbin/hg633-routing-start'][1]
 assert b'/proc/sys/net/core/hg633_wan_rx_cpu0' in entries['usr/lib/lua/luci/model/hg633sqm.lua'][1]
zapret_deps=kit/'zapret-dependencies.json'
for _path,_digest in json.loads((kit/'factory-wifi-dependencies.json').read_text())['source_files'].items():
 assert hashlib.sha256((kit/_path).read_bytes()).hexdigest()==_digest, _path
for dependency in ('software-dependencies.json','wifi-rf-dependencies.json','wifi-performance-dependencies.json','themes-dependencies.json','logging-dependencies.json','led-state-dependencies.json','pending-settings-dependencies.json','action-layout-dependencies.json','wifi-dfs-diagnostics-dependencies.json','factory-wifi-dependencies.json','login-layout-dependencies.json','usb-automount-dependencies.json','reset-button-dependencies.json','dsl-wan-dependencies.json'):
 if (kit/dependency).exists():
  for path,digest in json.loads((kit/dependency).read_text())['files'].items():
   assert path in entries and hashlib.sha256(entries[path][1]).hexdigest()==digest,path
if zapret_deps.exists():
 for path,digest in json.loads(zapret_deps.read_text())['files'].items():
  assert path in entries and hashlib.sha256(entries[path][1]).hexdigest()==digest,path
 required += ['usr/lib/lua/luci/model/hg633zapret.lua','usr/lib/lua/luci/controller/hg633zapret.lua','usr/lib/lua/luci/view/hg633/zapret.htm','usr/sbin/hg633-zapret','usr/sbin/hg633-zapret-start']
 assert all(p in entries for p in required)
 assert entries['opt/zapret/nfq/nfqws'][0].mode==0o755
 assert b"option enabled '0'" in entries['etc/hg633/zapret-config/zapret'][1]
 assert b'hg633-zapret-start' in entries['usr/sbin/hg633-routing-start'][1]
for path,digest in json.loads((kit/'mss-dependencies.json').read_text())['files'].items():
 assert hashlib.sha256(entries[path][1]).hexdigest()==digest,path
assert 'usr/sbin/hg633-mss-apply' in entries
assert b'--clamp-mss-to-pmtu' in entries['usr/sbin/hg633-mss-apply'][1]
assert b'/usr/sbin/hg633-mss-apply ' in entries['usr/lib/lua/luci/model/hg633firewall.lua'][1]
assert 'usr/sbin/hg633-offload-status' in entries
assert 'v/cli/debug/app/res/getcap' in entries
getter=bytes(x^0xa5 for x in entries['v/cli/debug/app/res/getcap'][1])
assert b'functionname=hi_kernel_res_hook_getcap_cmd;' in getter
for name,(member,data) in entries.items():
 if (name.startswith('usr/lib/lua/luci/view/hg633/') and name.endswith('.htm')) or (name.startswith('www/luci-static/hg633-modern/') and name.endswith(('.js','.css'))):
  text=data.decode('utf-8')
  assert not any(bad in text for bad in ('\u00c2\u00b7','\u00e2\u20ac','\u00e2\u2020','\u00c3\u201a','\ufffd')),'Corrupted UI encoding: '+name
assert entries['www/luci-static/hg633-modern/changes.js'][1].isascii(),'External changes script must use ASCII or Unicode escapes'
for path,digest in json.loads((kit/'pppoe-dependencies.json').read_text())['files'].items():
 assert hashlib.sha256(entries[path][1]).hexdigest()==digest,path
assert b'hg633-upgrade --boot-recover' in entries['etc/hg633/network-start.sh'][1]
assert b'hg633-upgrade "$mode"' in entries['sbin/sysupgrade'][1]
assert b'hg633-firmware "$mode"' in entries['sbin/sysupgrade'][1]
assert b'hg633-firmware --boot-recover' in entries['etc/hg633/network-start.sh'][1]
assert not any(n.startswith('etc/hg633/update/') for n in entries)

deps=json.loads((kit/'firewall-dependencies.json').read_text())
for path,key in [('lib/modules/hg633_xt_conntrack.ko','xt_conntrack.ko'),('usr/lib/iptables/libxt_conntrack.so','libxt_conntrack.so')]:
 assert hashlib.sha256(entries[path][1]).hexdigest()==deps['files'][key],path
assert b'hg633-firewall-apply --boot' in entries['usr/sbin/hg633-routing-start'][1]

assert b'hg633-modern' in entries['etc/config/luci'][1]
assert b'hg633-web-start' in entries['etc/hg633/network-start.sh'][1]
assert b'hg633-wifi-start' in entries['etc/hg633/network-start.sh'][1]
assert 'etc/dropbear/authorized_keys' not in entries
assert b'grep -qx' not in entries['usr/sbin/hg633-routing-start'][1]
modules=[n for n in entries if n.startswith('vendor/modules/') and n.endswith('.ko')]
assert len(modules)==42, len(modules)
modulepins=json.loads((kit/'vendor-module-sha256.json').read_text())
assert {n.rsplit('/',1)[1] for n in modules}==set(modulepins)
for n in modules:assert hashlib.sha256(entries[n][1]).hexdigest()==modulepins[n.rsplit('/',1)[1]],n
assert hashlib.sha256(entries['usr/sbin/hg633-sha256'][1]).hexdigest()==json.loads((kit/'upgrade-helper.json').read_text())['binary_sha256']
manifest={n:{'sha256':hashlib.sha256(data).hexdigest(),'mode':oct(m.mode),'bytes':len(data)}
 for n,(m,data) in entries.items() if m.isfile()}
out=private/'root-seed-current.tar.gz'
with out.open('wb') as raw:
 import gzip
 with gzip.GzipFile(fileobj=raw,mode='wb',mtime=0) as gz:
  with tarfile.open(fileobj=gz,mode='w',format=tarfile.USTAR_FORMAT) as tar:
   for name,(m,data) in sorted(entries.items(),key=lambda x:(len(PurePosixPath(x[0]).parts),x[0])):
    tar.addfile(m,io.BytesIO(data) if m.isfile() else None)
with tarfile.open(out,'r:gz') as tar:
 actual={m.name:tar.extractfile(m).read() for m in tar if m.isfile()}
assert set(actual)==set(manifest)
assert all(hashlib.sha256(data).hexdigest()==manifest[n]['sha256'] for n,data in actual.items())
# Validate the pinned boot header/tag; a scheduler release replaces these
# with its separately verified matched storage kernel. Applications stay on DATA.
image=(private/'hg633-backfire-main.uImage').read_bytes()
head=bytearray(image[:64]);magic,hcrc,stamp,size,load,entry,dcrc=struct.unpack('>7I',head[:28])
assert magic==0x27051956 and load==entry==0x81208000 and len(image)==size+64
head[4:8]=b'\0'*4
assert zlib.crc32(head)&0xffffffff==hcrc and zlib.crc32(image[64:])&0xffffffff==dcrc
fs=(private/'main-rootfs.jffs2').read_bytes();tag=(private/'main-tag.bin').read_bytes()
assert len(fs)==0x400000 and len(tag)==0x20000
def vendor_crc(data): return (zlib.crc32(data)^0xffffffff)&0xffffffff
assert vendor_crc(tag[:508])==struct.unpack_from('<I',tag,508)[0]
assert vendor_crc(fs)==struct.unpack_from('<I',tag,0x1f4)[0]
(private/'root-files.json').write_text(json.dumps(manifest,indent=2)+'\n')
report={'status':'RELEASE_BUILT_CONTENT_VERIFIED_NOT_FLASHED','layout':'MAIN boot + separate DATA root seed',
 'kernel_changed':sqm_deps.exists(),'existing_DATA_automatically_overwritten':False,
 'temporary_session_authorization_removed':True,'vendor_modules':len(modules),'vendor_modules_byte_identical_to_stock':True,
 'root_regular_files_verified':len(manifest),'critical_application_files_verified':len(required),
 'root_seed_contains_private_credentials':True,
 'runtime_features':'Modern LuCI Interfaces/Devices/Global pages; integrated verified TLS DNS-over-HTTPS with LAN cache, UDP/TCP redirection and guarded settings; System properties with persistent timezone and NTP; Administration with password, RSA keys and guarded SSH settings; Wi-Fi country/power/security/DFS/width; tabbed LAN/DHCP/static leases; WAN DHCP/static/PPPoE with optional VLAN and IP/gateway/DNS; IPv4 Firewall port forwards, ordered traffic rules and WAN access controls; authenticated transactional apply/rollback; HG633 application updates over LuCI/SSH with reboot confirmation and persistent recovery',
 'files':{p.name:{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}
 for p in (out,private/'hg633-backfire-main.uImage',private/'main-rootfs.jffs2',private/'main-tag.bin')}}
# Every main build also emits the ordinary network-installable app package.
import runpy
pack=runpy.run_path(str(kit/'application-package.py'))
content_id=hashlib.sha256(json.dumps(manifest,sort_keys=True).encode()).hexdigest()[:12]
report['application_update']=pack['build'](payload,kit/'applications-current.hgu','hg633-apps-'+content_id,(kit/'kernel-id.txt').read_text())
if (kit/'firmware-package.py').exists():
 firmware=runpy.run_path(str(kit/'firmware-package.py'))
 source=kit/'firmware-source-kernel.txt'
 report['firmware_update']=firmware['build'](payload,kit,private/'main-rootfs.jffs2',private/'main-tag.bin',private/'main-tag.bin',
  (source if source.exists() else kit/'kernel-id.txt').read_text(),(kit/'kernel-id.txt').read_text(),
  'hg633-firmware-'+content_id,private/'firmware-current.bin')
(kit/'release-report.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
