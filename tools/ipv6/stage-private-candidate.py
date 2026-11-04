"""Assemble a private, guarded IPv6 firmware candidate. Never installs it.

Existing per-device production inputs remain read-only and are not published.
This package still requires UART-assisted RAM boot and hardware qualification.
"""
from pathlib import Path
import argparse, hashlib, json, runpy, shutil, subprocess


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    for key in ('project', 'integrated', 'maintained', 'pppoe', 'overlay', 'output'):
        ap.add_argument('--'+key, type=Path, required=True)
    ap.add_argument('--network-runtime',type=Path,help='Optional reviewed #52 dual-stack Zapret/ip6tables native bundle')
    a = ap.parse_args()
    repo = Path(__file__).resolve().parents[2]
    prod = a.project/'hg633-main-current'
    integrated, mods, ppp, overlay, out = a.integrated, a.maintained, a.pppoe, a.overlay, a.output
    assert not out.exists(), 'Use a new private output directory'
    kr = json.loads((integrated/'report.json').read_bytes())
    adapter=(integrated/'bootstrap/lib/modules/hg633_data_ubi.ko').read_bytes()
    assert b'parm=main_access:' in adapter and b'parm=main_write_enable:' in adapter, 'Candidate cannot preserve network firmware rollback'
    mr = json.loads((mods/'report.json').read_bytes())
    pr = json.loads((ppp/'build-report.json').read_bytes())
    om = json.loads((overlay/'overlay-manifest.json').read_bytes())
    assert kr['Module.symvers_sha256'] == mr['kernel_inputs']['Module.symvers']
    assert pr['kernel_config_sha256'] == mr['kernel_inputs']['.config']
    assert mr['strong_imports_resolved_against_candidate_and_retained_vendor_exports']
    for rel, row in mr['modules'].items():
        assert sha(mods/rel) == row['sha256'], rel
    for name, row in pr['modules'].items():
        assert sha(ppp/('vlan' if name=='8021q.ko' else 'ppp')/name) == row['sha256'], name
    for rel, digest in om['files'].items():
        assert sha(overlay/rel) == digest, rel
    for rel, digest in om['baseline_source_sha256'].items():
        assert sha(prod/'payload'/rel) == digest, 'Stale production baseline: '+rel
    out.mkdir(parents=True, mode=0o700)
    payload = out/'payload'
    shutil.copytree(prod/'payload', payload, symlinks=True)
    replacements = {}

    def copy(src, rel, mode=0o644):
        dst=payload/rel
        assert not dst.is_symlink(), rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dst)
        dst.chmod(mode)
        replacements[rel] = sha(dst)

    for rel in om['files']:
        copy(overlay/rel, rel, 0o755 if rel.startswith('usr/sbin/') or rel.endswith('.sh') else 0o644)
    for rel in mr['modules']:
        group, name=rel.split('/')
        if group in ('nand', 'ubi'):
            continue # Already embedded in the new kernel's initramfs.
        if group=='dsl':
            dest='lib/modules/hg633-ipv6-dsl-compat.ko'
        elif group=='zapret' and name!='iptable_mangle.ko':
            dest='lib/modules/hg633-zapret/'+name
        else:
            dest='lib/modules/'+name
        copy(mods/rel, dest)
    for name, sub, dest in [('pppoe.ko','ppp','hg633_pppoe.ko'),('pppox.ko','ppp','hg633_pppox.ko'),('8021q.ko','vlan','hg633_8021q.ko')]:
        copy(ppp/sub/name,'lib/modules/'+dest)
    kernel=integrated/'kernel'
    for line in (kernel/'modules.order').read_text().splitlines():
        rel=line.removeprefix('kernel/')
        name=Path(rel).name
        src=kernel/rel
        if name=='xt_tcpmss_j.ko':
            continue # Use the rebuilt upstream xt_TCPMSS with its existing loader name.
        if name=='xt_conntrack.ko':
            copy(src,'lib/modules/hg633_xt_conntrack.ko')
        if name in ('nf_conntrack_ipv6.ko','xt_conntrack.ko','xt_hl.ko','ip6table_mangle.ko','ip6t_REJECT.ko'):
            copy(src,'lib/modules/hg633-ipv6-'+name)
        else:
            copy(src,'lib/modules/'+name)
    userspace=json.loads((repo/'components/ipv6-userspace/manifest.json').read_bytes())
    for name, row in userspace.items():
        src=a.project/'hg633-ipv6-userspace-claude/out'/name
        assert sha(src)==row['sha256'] and src.stat().st_size==row['bytes'], name
        copy(src,'usr/sbin/hg633-ipv6-'+name,0o755)
    copy(integrated/'kernel-version','usr/share/hg633-routing/ipv6-kernel-version')
    if a.network_runtime:
        nr=json.loads((a.network_runtime/'report.json').read_bytes())
        assert nr['kernel_version']==kr['kernel_version'], 'Network runtime kernel mismatch'
        assert nr['kernel_inputs']['Module.symvers']==kr['Module.symvers_sha256']
        for rel,digest in nr['source_files'].items():
            assert sha(repo/rel)==digest, 'Stale network runtime source: '+rel
        destinations={'nfq/nfqws':'opt/zapret/nfq/nfqws',
                      'hg633_zapret_mark6.ko':'lib/modules/hg633-ipv6-zapret-mark6.ko',
                      'userspace/out/ip6tables-multi':'usr/sbin/hg633-ipv6-ip6tables-multi'}
        for rel,dest in destinations.items():
            src=a.network_runtime/rel;row=nr['files'][rel]
            assert sha(src)==row['sha256'] and src.stat().st_size==row['bytes'],rel
            copy(src,dest,0o644 if rel.endswith('.ko') else 0o755)
        copy(integrated/'kernel-version','usr/share/hg633-routing/zapret-ipv6-ready')

    for name in ('hg633_data_ubi.ko','hg633_ubi.ko'):
        rel='nand/hg633_data_ubi.ko' if name.startswith('hg633_data') else 'ubi/ubi.ko'
        assert sha(integrated/'bootstrap/lib/modules'/name)==sha(mods/rel), 'Bootstrap module mismatch'
    # Use the existing updater format and path contract, including its rollback
    # journal. No whitelist relaxation and no updater self-replacement.
    fw=runpy.run_path(str(repo/'main/firmware-package.py'))
    boot=integrated/'boot'
    source_kernel=(repo/'main/kernel-id.txt').read_text().strip()
    label=kr['kernel_version'].split(' #',1)[1].split()[0]
    assert label.isdigit()
    report=fw['build'](payload,repo/'main',boot/'main-ipv6-rootfs.jffs2',boot/'main-ipv6-tag.bin',
                       prod/'private/main-tag.bin',source_kernel,kr['kernel_version'],
                       'ipv6-'+label+'-candidate',out/('HG633-IPv6-'+label+'-CANDIDATE.bin'))
    package=out/report['file']
    raw=package.read_bytes();length=int.from_bytes(raw[8:12],'big')
    manifest=json.loads(raw[12:12+length]);included={f['path'] for f in manifest['files']}
    assert set(replacements)<=included, 'Candidate files excluded by existing updater: '+str(set(replacements)-included)
    assert (payload/'usr/sbin/hg633-ipv6-ip').stat().st_mode&0o111
    for name in ('ip6tables-multi','odhcp6c','radvd','radvdump'):
        assert (payload/('usr/sbin/hg633-ipv6-'+name)).stat().st_mode&0o111
    summary={'status':'PRIVATE_CANDIDATE_ASSEMBLED_NOT_INSTALLED_HARDWARE_TEST_REQUIRED',
             'package':report,'source_kernel':source_kernel,'target_kernel':kr['kernel_version'],
             'replacements':replacements,'existing_updater_contract_accepted_all_candidate_files':True,
             'hardware_booted':False,'ISP_IPv6_tested':False,'recovery_requires_UART_for_early_boot_failure':True}
    (out/'candidate-report.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps({k:v for k,v in summary.items() if k!='replacements'},indent=2))


if __name__=='__main__':
    main()
