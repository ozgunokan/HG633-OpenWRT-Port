"""Extract only public package identities from an audited clean image."""
from pathlib import Path
import argparse,json,re,tarfile

def generate(seed,output):
    with tarfile.open(seed)as archive:
        text=archive.extractfile('usr/lib/opkg/status').read().decode()
    rows=[]
    for block in text.strip().split('\n\n'):
        fields=dict(re.findall(r'^([\w-]+): (.*)$',block,re.M))
        name=fields.get('Package','')
        if name.startswith('hg633-')or not fields.get('Status','').endswith(' installed'):continue
        row={key:fields[key]for key in ['Package','Version','Architecture','Status']}
        assert re.fullmatch(r'[\w.+-]+',name)and row['Architecture']in ['all','kirkwood']
        assert all('\n'not in value and '"'not in value for value in row.values())
        rows.append(row)
    assert len(rows)>40
    lines=['-- Public base package identities from the audited clean image. No device data.','return {']
    for row in sorted(rows,key=lambda row:row['Package']):
        fields=','.join(key.lower()+'='+json.dumps(row[key])for key in ['Package','Version','Architecture','Status'])
        lines.append(' {'+fields+'},')
    lines.append('}')
    output.parent.mkdir(parents=True,exist_ok=True);output.write_bytes(('\n'.join(lines)+'\n').encode())
    print('PUBLIC_BASE_PACKAGE_IDENTITIES',len(rows))

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('seed',type=Path);parser.add_argument('output',type=Path)
    args=parser.parse_args();generate(args.seed,args.output)
