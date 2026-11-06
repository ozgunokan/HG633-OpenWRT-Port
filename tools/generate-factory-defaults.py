"""Generate credential-free reset templates from an audited clean seed.
Generated templates are compiled local inputs, not a running-system snapshot.
"""
from pathlib import Path
import argparse,hashlib,json,tarfile
def generate(seed,output):
    entries=[];files={};strategy=None
    with tarfile.open(seed)as t:
        for m in t:
            name=m.name.removeprefix('./').rstrip('/')
            if name=='opt/zapret/hg633-strategy.txt':strategy=t.extractfile(m).read().hex()
            if name!='etc' and not name.startswith('etc/'):continue
            assert not Path(name).is_absolute()and'..'not in Path(name).parts
            assert m.isfile()or m.isdir()or m.issym()
            row={'path':name,'mode':m.mode&0o777,'kind':'file'if m.isfile()else'dir'if m.isdir()else'link'}
            if m.isfile():
                data=t.extractfile(m).read();files[name]=data
                assert b'PRIVATE KEY-----'not in data and b'ssh-rsa AAAA'not in data,'Private reset template input'
                assert 'authorized_keys'not in name and 'host_rsa'not in name and 'wifi-rf/'not in name,'Target-specific reset input'
                row['hex']=data.hex()
            elif m.issym():row['target']=m.linkname
            entries.append(row)
    assert files['etc/passwd'].splitlines()[0].split(b':')[1]==b''
    assert 'etc/shadow'not in files
    assert b"option enabled '0'"in files['etc/hg633/wan-config/network']
    for key in ['username','password','vlan']:assert ("option "+key+" ''").encode()in files['etc/hg633/wan-config/network']
    assert b"option enabled '1'"in files['etc/hg633/admin-config/ssh']
    assert b'UNPROVISIONED-FACTORY-READ-REQUIRED'in files['etc/hg633/wifi-config/wifi']
    assert files['etc/hg633/wifi-config/factory.request']==b'HG633_FACTORY_WIFI_V1\n'
    assert all(files['etc/hg633/zapret-config/'+name]==b''for name in ['hosts-auto.txt','hosts-user.txt','hosts-exclude.txt','hosts-google.txt'])
    assert strategy is not None and sum(len(v)for v in files.values())<=262144
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_bytes((json.dumps({'format':1,'board':'HG633-UBI-ROOT-V1','entries':entries,'strategy':strategy},ensure_ascii=True,separators=(',',':'))+'\n').encode())
    print(json.dumps({'generic_template_files':len(files),'bytes':output.stat().st_size,'sha256':hashlib.sha256(output.read_bytes()).hexdigest(),'credentials_RF_and_host_keys_excluded':True}))
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--seed',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args();generate(a.seed,a.output)
