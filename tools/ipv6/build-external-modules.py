"""Build maintained modules in a new private directory; never install/load them.

Input directories are existing, reviewed local inputs, not a fresh source clone.
The manifest records source bytes and each output. Vendor binaries stay opaque;
reading their actual __ksymtab exports does not certify their ABI compatibility.
"""
from pathlib import Path
import argparse, hashlib, json, re, subprocess


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(args, **kw):
    return subprocess.run(args, check=True, **kw)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--kernel', type=Path, required=True)
    ap.add_argument('--project', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    a = ap.parse_args()
    k, project, out = a.kernel.resolve(), a.project.resolve(), a.output.resolve()
    assert not out.exists(), 'Use a new output directory; previous evidence is immutable'
    before = {n: sha(k/n) for n in ('.config', 'Module.symvers', 'arch/arm/boot/zImage')}
    assert b'CONFIG_MODVERSIONS=y' not in (k/'.config').read_bytes(), 'Versioned vendor CRCs require a separate validated export inventory'
    out.mkdir(parents=True)
    repo = Path(__file__).resolve().parents[2]
    source = {}

    def copy(src, dst):
        assert src.is_file(), str(src)
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(src.read_bytes())
        source[str(src.relative_to(project))] = sha(src)

    # Only exports proved present in the retained vendor binaries, no fake stubs.
    vendor = project/'hg633-ipv6-review/private/bootstrap/vendor/modules'
    exported = {}
    for ko in sorted(vendor.glob('*.ko')):
        symbols = run(['arm-linux-gnueabi-nm', '--defined-only', str(ko)], capture_output=True, text=True).stdout
        for sym in re.findall(r'^[0-9a-f]+ [A-Za-z] __ksymtab_(\w+)$', symbols, re.M):
            exported[sym] = ko.name
    assert 'hi_kernel_sysctrl_get_chip_id' in exported
    symvers = out/'vendor.symvers'
    symvers.write_text(''.join('0x00000000\t%s\t%s\tEXPORT_SYMBOL\n' % (s, m) for s,m in sorted(exported.items())))
    groups = {
        'dsl': (project/'hg633-main-current/development-dsl', ['compat.c'],
                'obj-m += hg633_dsl_compat.o\nhg633_dsl_compat-y := compat.o\n'),
        'zapret': (project/'hg633-zapret-stage/module',
                   ['nfnetlink.c','nfnetlink_queue.c','xt_NFQUEUE.c','xt_connbytes.c','xt_mark.c','xt_multiport.c','iptable_mangle.c','hg633_zapret_mark.c'],
                   'obj-m += nfnetlink.o nfnetlink_queue.o xt_NFQUEUE.o xt_connbytes.o xt_mark.o xt_multiport.o iptable_mangle.o hg633_zapret_mark.o\n'),
        'mss': (project/'hg633-pppoe-mss',
                ['mss_target.c','include/linux/netfilter/xt_TCPMSS.h'],
                'obj-m += xt_TCPMSS.o\nxt_TCPMSS-y := mss_target.o\nccflags-y += -I$(src)/include\n'),
        # The earlier storage-only adapter lacks MAIN maintenance controls.
        # Retain the current firmware updater's bounded boot/tag recovery ABI.
        'nand': (project/'hg633-main-current/development-firmware/nand-maintenance',
                 ['hi_nand.c','hi_nand_drv.c','hi_nand_bbt.c','hi_nand_util.c','hi_nand_mtd.c','hi_nand_check.c','hi_nand_drv.h','hg633_ro_config.h','hg633_test_guard.h','Makefile'], None),
        'ubi': (project/'hg633-ubi-stage/ubi', None, None),
        'factory': (repo/'components/factory-wifi', ['factory_ro.c','Makefile'], None),
        'lifecycle': (repo/'components/offload/lifecycle', ['native.c'],
                      'obj-m += hg633_offload_lifecycle.o\nhg633_offload_lifecycle-y := native.o\n'),
    }
    modules = {}
    built = []
    for group, (src, names, makefile) in groups.items():
        dst = out/group
        if names is None:
            names = sorted(p.name for p in src.iterdir() if p.suffix in ('.c','.h') or p.name=='Makefile')
        for name in names:
            copy(src/name, dst/name)
        if makefile:
            (dst/'Makefile').write_text(makefile)
        cmd = ['make','-C',str(k),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-',
               'STAGING_INC_DIR='+str(k/'include'),'HOSTCFLAGS=-O2 -fcommon',
               'LDFLAGS_BUILD_ID=','KBUILD_EXTRA_SYMBOLS='+str(symvers),'M='+str(dst),'-j2','modules']
        with (out/(group+'.log')).open('wb') as log:
            result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT)
        logtext = (out/(group+'.log')).read_text(errors='replace')
        assert result.returncode==0 and not re.search(r'undefined!|ERROR:',logtext), logtext[-6000:]
        for ko in sorted(dst.glob('*.ko')):
            if group=='nand':
                raw=ko.read_bytes()
                assert b'parm=main_access:' in raw and b'parm=main_write_enable:' in raw, 'MAIN maintenance controls missing from DATA adapter'
            modules[group+'/'+ko.name] = {'bytes': ko.stat().st_size, 'sha256': sha(ko)}
            built.append(ko)
    available=set(exported)
    for line in (k/'Module.symvers').read_text().splitlines():
        parts=line.split()
        if len(parts)>=2:
            available.add(parts[1])
    for ko in built:
        symbols=run(['arm-linux-gnueabi-nm','--defined-only',str(ko)],capture_output=True,text=True).stdout
        available.update(re.findall(r'^[0-9a-f]+ [A-Za-z] __ksymtab_(\w+)$',symbols,re.M))
    missing={}
    for ko in built:
        symbols=run(['arm-linux-gnueabi-nm','--undefined-only',str(ko)],capture_output=True,text=True).stdout
        required=set(re.findall(r'^\s+U (\w+)$',symbols,re.M))
        if required-available:
            missing[ko.name]=sorted(required-available)
        raw=ko.read_bytes()
        assert b'vermagic=2.6.30 SMP preempt mod_unload ARMv7 ' in raw, ko.name
    assert not missing, json.dumps(missing,indent=2)
    assert before == {n:sha(k/n) for n in before}, 'Kernel input changed'
    report = {'status':'BUILD_ONLY_NOT_LOADED', 'kernel_inputs':before,
              'source_sha256':source, 'modules':modules,
              'strong_imports_resolved_against_candidate_and_retained_vendor_exports':True,
              'vendor_export_inventory_is_not_abi_qualification':True}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'status':report['status'],'module_count':len(modules),'modules':modules},indent=2))


if __name__ == '__main__':
    main()
