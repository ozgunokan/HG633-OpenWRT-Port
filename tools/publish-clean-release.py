"""Publish only manifest-listed audited assets, from a clean pushed checkout.

Uses an existing Git HTTPS credential in memory; never prints or saves it.
Does not access the router, change repository visibility or overwrite assets.
"""
from pathlib import Path
import argparse,hashlib,json,subprocess,urllib.request,urllib.error,urllib.parse

REPOSITORY='ozgunokan/HG633-OpenWRT-Port'

def publish(repo,assets,manifest_path):
    def git(*args):return subprocess.check_output(['git','-C',str(repo),*args],text=True).strip()
    assert not git('status','--porcelain'),'Commit and push reviewed sources first'
    head=git('rev-parse','HEAD');assert git('branch','--show-current')=='main'
    assert git('ls-remote','origin','refs/heads/main').split()[0]==head,'Remote main differs'
    manifest=json.loads(manifest_path.read_bytes());tag=manifest['release']
    assert manifest['stock_web_flash_supported']is False
    assert manifest['fresh_hardware_installation_tested']is False
    assert tag=='clean-52-candidate-20261104'
    for name,row in manifest['assets'].items():
        assert Path(name).name==name
        p=assets/name;assert p.stat().st_size==row['bytes']
        assert hashlib.sha256(p.read_bytes()).hexdigest()==row['sha256'],name
    for name,digest in manifest['source_files'].items():
        assert hashlib.sha256((repo/name).read_bytes()).hexdigest()==digest,name
    result=subprocess.run(['git','-C',str(repo),'credential','fill'],input='protocol=https\nhost=github.com\npath='+REPOSITORY+'.git\n\n',text=True,capture_output=True,check=True)
    credential=dict(line.split('=',1)for line in result.stdout.splitlines()if'='in line)
    token=credential.get('password');assert token,'Existing HTTPS Git credential required'
    def request(url,method='GET',body=None,content='application/json'):
        parsed=urllib.parse.urlparse(url)
        assert parsed.scheme=='https'and parsed.netloc in ('api.github.com','uploads.github.com')
        headers={'Authorization':'Bearer '+token,'Accept':'application/vnd.github+json','User-Agent':'HG633-reviewed-release','X-GitHub-Api-Version':'2022-11-28','Content-Type':content}
        try:
            with urllib.request.urlopen(urllib.request.Request(url,data=body,method=method,headers=headers),timeout=180)as response:return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code==404:return None
            raise RuntimeError('GitHub API returned HTTP '+str(error.code))from None
    api='https://api.github.com/repos/'+REPOSITORY
    repository=request(api);assert repository and repository['full_name']==REPOSITORY
    existing=request(api+'/releases/tags/'+tag)
    if existing:
        release=existing;assert release['prerelease']and not release['draft']
        assert release['target_commitish']==head,'Release points to a different source commit'
    else:
        body=('Temiz #52 IPv6 yayın adayı. Kurulum: docs/INSTALL.md; varsayılanlar: docs/CLEAN-DEFAULTS.md.\n\n'
          'Mevcut port için from49/from52 .bin; güncelleme ayarları korur. Stok Huawei web imajı veya generic sysupgrade değildir. '
          'Ayrı DATA kökü temiz başlangıç içindir: WAN/PPPoE/VLAN boş veya kapalı; Zapret/SQM/DoH/SSH kapalı; Wi-Fi etiketi ve RF hedef karttan alınır. '
          'Kişisel firmware/root yedekleri ve anahtarlar dağıtılmaz.\n\n'
          'Önemli sınır: temiz bootstrap ve ikinci kartta ilk DATA kurulumu henüz donanımda denenmedi. '
          'Boş-DATA betiği hazırlanmış UBI/JFFS2 gerektirir; NAND formatı veya stoktan otomatik DATA hazırlığı yapmaz. '
          'ARM/ABI/CRC/kaynak denetimleri geçti; donanım testi yerine geçmez. Çalışan modeme bu yayın için dokunulmadı.\n\n'
          'Kaynak commit: '+head+'\nDosya hashleri: SHA256SUMS ve releases/'+tag+'.json.')
        release=request(api+'/releases','POST',json.dumps({'tag_name':tag,'target_commitish':head,'name':'HG633 #52 IPv6 — temiz kurulum adayı','body':body,'draft':False,'prerelease':True}).encode())
    current={a['name']:a for a in release['assets']}
    for name,row in manifest['assets'].items():
        if name not in current:
            url=release['upload_url'].split('{',1)[0]+'?'+urllib.parse.urlencode({'name':name})
            current[name]=request(url,'POST',(assets/name).read_bytes(),'application/octet-stream')
        asset=current[name]
        assert asset['state']=='uploaded'and asset['size']==row['bytes'],name
        assert asset.get('digest')=='sha256:'+row['sha256'],'GitHub asset digest mismatch: '+name
    verified=request(api+'/releases/tags/'+tag)
    assert set(manifest['assets'])=={a['name']for a in verified['assets']}
    print(json.dumps({'release_url':verified['html_url'],'source_commit':head,'asset_count':len(verified['assets']),'server_sha256_verified':True,'repository_visibility_unchanged':True},indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for key in ['repo','assets','manifest']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();publish(a.repo,a.assets,a.manifest)
