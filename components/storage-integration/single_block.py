#!/usr/bin/env python3
"""Build a single-eraseblock NAND write test. Does not load or write anything."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import os
import struct
import subprocess
import ro_base as base

GUARD = r'''#ifndef HG633_TEST_GUARD_H
#define HG633_TEST_GUARD_H
#include <linux/errno.h>
extern int hg633_allow_test_write;
#define HG633_TEST_START 0x00580000ULL
#define HG633_TEST_END   0x005a0000ULL
static inline int hg633_test_span_ok(unsigned long long addr, unsigned long long len)
{
    return hg633_allow_test_write == 1 && addr >= HG633_TEST_START &&
        addr < HG633_TEST_END && len <= HG633_TEST_END - addr;
}
static inline int hg633_test_page_ok(unsigned long page)
{
    return hg633_allow_test_write == 1 && page >= (HG633_TEST_START >> 11) &&
        page < (HG633_TEST_END >> 11);
}
#endif
'''

# Every other mutation route remains blocked by the audited RO generator.
RESTORE = {
    'hi_nand_drv.c': ['hi_nand_drv_write', 'hi_nand_drv_erase'],
    'hi_nand_mtd.c': ['hi_nand_mtd_write', 'hi_nand_mtd_write_ops', 'hi_nand_mtd_erase'],
}


def change_function(text, name, callback):
    match = base.function_pattern(name).search(text)
    if not match:
        raise ValueError('Missing function: ' + name)
    return base.replace_function(text, name, callback(match.group()))


def before(text, marker, code):
    if text.count(marker) != 1:
        raise ValueError('Unexpected guard insertion point: ' + marker)
    return text.replace(marker, code + marker)


def transform(source):
    files = base.transform(source)
    for filename, functions in RESTORE.items():
        original = (source / filename).read_bytes().decode('latin1').replace('\r\n', '\n')
        text = files[filename].decode('latin1')
        for function in functions:
            match = base.function_pattern(function).search(original)
            if not match:
                raise ValueError('Original function missing: ' + function)
            text = base.replace_function(text, function, match.group())
        files[filename] = text.encode('latin1')

    text = files['hi_nand.c'].decode('latin1')
    text = '#include "hg633_test_guard.h"\n' + text
    text = text.replace('MODULE_LICENSE("GPL");', '''int hg633_allow_test_write;
module_param_named(allow_test_write, hg633_allow_test_write, int, 0400);
MODULE_PARM_DESC(allow_test_write, "Enable mutations ONLY in 0x580000..0x5a0000; default 0");
MODULE_LICENSE("GPL");''')
    text = before(text, '    if (enable_probe != 1 ||',
                  '    if (hg633_allow_test_write != 0 && hg633_allow_test_write != 1) return -EINVAL;\n')
    text = text.replace('.name = "hg633-data-probe-ro",', '.name = "hg633-data-write-test",')
    text = text.replace('.size = 0x01f00000,', '.size = 0x00020000,')
    # The mask cannot use a variable in a static initializer; set it at runtime.
    text = text.replace('    *ppst_parts = &whole;',
                        '    whole.mask_flags = hg633_allow_test_write == 1 ? 0 : MTD_WRITEABLE;\n'
                        '    *ppst_parts = &whole;')
    text = text.replace('MODULE_DESCRIPTION("HG633 diagnostic read-only NAND access; no program/erase/markbad");',
                        'MODULE_DESCRIPTION("HG633 single blank DATA eraseblock write test; all other flash protected");')
    files['hi_nand.c'] = text.encode('latin1')

    text = files['hi_nand_drv.c'].decode('latin1')
    text = '#include "hg633_test_guard.h"\n' + text
    target = 'return -EROFS; /* HG633 RO: no program command */'
    if text.count(target) != 2:
        raise ValueError('Expected exactly two shared program branches')
    text = text.replace(target, '''if (en_op_type != HI_NAND_WRITE_E ||
            !hg633_test_page_ok(ui_addr) || hg633_dma_stuck) return -EROFS;
        hi_nand_drv_reg_set_cmd(HI_NAND_CMD_SEQIN, HI_NAND_CMD_PAGEPROG, HI_NAND_CMD_STATUS);''')
    def guard_write(fn):
        return before(fn, '    /* copy data from dma buffer & oob buffer */',
                      '    if (!hg633_test_page_ok(ui_dst_addr) || hg633_dma_stuck) return -EROFS;\n'
                      '    /* Never carry old OOB bytes into a fresh page program. ECC stays hardware-managed. */\n'
                      '    hi_memset(pst_host->puc_oob_buffer, 0xff, pst_chip->st_spec.ui_oob_size);\n')
    text = change_function(text, 'hi_nand_drv_write', guard_write)
    def guard_erase(fn):
        return before(fn, '    hi_memset(&un_reg_nfc_op,',
                      '    if (ui_dst_addr != (HG633_TEST_START >> 11) ||\n'
                      '        !hg633_test_page_ok(ui_dst_addr) || hg633_dma_stuck) return -EROFS;\n')
    text = change_function(text, 'hi_nand_drv_erase', guard_erase)
    def bounded_wait(fn):
        fn = fn.replace('    hi_nfc_status_u un_reg_nfc_status;',
                        '    hi_nfc_status_u un_reg_nfc_status;\n'
                        '    unsigned long hg633_ready_deadline = jiffies + HZ;\n'
                        '    if (hg633_dma_stuck) return -EIO;')
        marker = '    while(HI_TRUE != un_reg_nfc_status.st_bits.ui_nfc_ready)\n    {'
        if fn.count(marker) != 1:
            raise ValueError('Unexpected ready polling loop')
        return fn.replace(marker, marker + '''
        if (time_after(jiffies, hg633_ready_deadline)) {
            hg633_dma_stuck = 1;
            return -ETIMEDOUT;
        }
        _cond_resched();''')
    text = change_function(text, 'hi_nand_drv_wait_ready', bounded_wait)
    text = text.replace('if(HI_NAND_STATUS_FAIL & i_status)',
                        'if (i_status < 0 || (HI_NAND_STATUS_FAIL & i_status))')
    files['hi_nand_drv.c'] = text.encode('latin1')

    text = files['hi_nand_mtd.c'].decode('latin1')
    text = '#include "hg633_test_guard.h"\n' + text
    def guard_mtd_write(fn):
        signature, body = fn.split('{', 1)
        signature = signature.replace('hi_uint64', 'loff_t')
        body = before(body, '    HI_NAND_PRINTF("nand_mtd_write:',
                      '    if (pui_retlen) *pui_retlen = 0;\n'
                      '    if (!pui_retlen || ull_dst_addr < 0 ||\n'
                      '        !hg633_test_span_ok(ull_dst_addr, ui_len)) return -EROFS;\n')
        return signature + '{' + body
    text = change_function(text, 'hi_nand_mtd_write', guard_mtd_write)
    def guard_ops(fn):
        return before(fn, '    pst_oob_ops->retlen = 0;',
                      '    if (!hg633_test_span_ok(ull_dst_addr, pst_oob_ops->len) ||\n'
                      '        (ull_dst_addr & 2047) || (pst_oob_ops->len & 2047) ||\n'
                      '        pst_oob_ops->oobbuf) return -EROFS;\n')
    text = change_function(text, 'hi_nand_mtd_write_ops', guard_ops)
    def guard_mtd_erase(fn):
        return before(fn, '    HI_NAND_PRINTF("nand_mtd_erase: start =',
                      '    if (!hg633_test_span_ok(pst_erase_info->addr, pst_erase_info->len) ||\n'
                      '        pst_erase_info->addr != HG633_TEST_START ||\n'
                      '        pst_erase_info->len != 0x20000) return -EROFS;\n')
    text = change_function(text, 'hi_nand_mtd_erase', guard_mtd_erase)
    text = text.replace('= MTD_CAP_NANDFLASH & ~MTD_WRITEABLE;',
                        '= hg633_allow_test_write == 1 ? MTD_CAP_NANDFLASH : (MTD_CAP_NANDFLASH & ~MTD_WRITEABLE);')
    files['hi_nand_mtd.c'] = text.encode('latin1')
    files['hg633_test_guard.h'] = GUARD.encode()
    files['Makefile'] = files['Makefile'].replace(b'hg633_nand_ro', b'hg633_data_oob_fixed')
    # ro_base is the scoped generator, whose object name is hg633_data_probe.
    files['Makefile'] = files['Makefile'].replace(b'hg633_data_probe', b'hg633_data_oob_fixed')
    # The restored vendor write/erase functions call the real readback validators.
    files['Makefile'] = files['Makefile'].replace(b'hi_nand_mtd.o', b'hi_nand_mtd.o hi_nand_check.o')
    return files


def audit(files):
    for filename, names in base.BLOCKED.items():
        for name in names:
            if name in RESTORE.get(filename, []):
                continue
            fn = base.function_pattern(name).search(files[filename].decode('latin1')).group()
            if fn[fn.index('{'):].strip() != '{\n    /* HG633 RO: mutation disabled. */\n    return -EROFS;\n}':
                raise ValueError('Unexpected unblocked mutation: ' + name)
    for filename, names in RESTORE.items():
        for name in names:
            fn = base.function_pattern(name).search(files[filename].decode('latin1')).group()
            if 'hg633_test_' not in fn:
                raise ValueError('Restored mutation missing range guard: ' + name)
    if files['hi_nand_drv.c'].count(b'!hg633_test_page_ok(ui_addr)') != 2:
        raise ValueError('Shared programming command gates missing')
    if b'.size = 0x00020000,' not in files['hi_nand.c']:
        raise ValueError('Wrong partition size')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--kernel', type=Path, default=Path.home() / 'hg633/hg633-persistent-kernel')
    parser.add_argument('--build', action='store_true')
    args = parser.parse_args()
    if hasattr(os, 'geteuid') and os.geteuid() == 0:
        raise SystemExit('Run without sudo')
    root = args.kernel.resolve()
    kit = Path(__file__).resolve().parent
    out = kit / 'module'
    config = (root / '.config').read_bytes()
    for flag in ['MODULES', 'MTD', 'MTD_PARTITIONS']:
        if ('CONFIG_' + flag + '=y\n').encode() not in config:
            raise SystemExit('Missing ' + flag)
    if re.search(rb'^CONFIG_MTD_HSAN_NFC=[ym]$', config, re.M):
        raise SystemExit('Built-in NAND must remain disabled for the isolated test')
    files = transform(root / 'drivers/mtd/hinand')
    audit(files)
    out.mkdir(exist_ok=True)
    for name, data in files.items():
        (out / name).write_bytes(data)
    report = {'absolute_start': '0x580000', 'absolute_end': '0x5a0000',
              'bytes': 131072, 'write_opt_in': 'allow_test_write=1',
              'kernel_config_sha256': hashlib.sha256(config).hexdigest(),
              'sources': {n: hashlib.sha256(d).hexdigest() for n, d in files.items()},
              'flash_written_by_builder': False, 'runtime_tested': False}
    (kit / 'source-audit.json').write_text(json.dumps(report, indent=2) + '\n')
    print('SOURCE_AUDIT_OK: only the first blank DATA block can be written; default read-only.', flush=True)
    if not args.build:
        return
    module = out / 'hg633_data_oob_fixed.ko'
    binary = kit / 'hg633-oob-fixed'
    if module.exists():
        module.unlink()
    if binary.exists():
        binary.unlink()
    log = kit / 'build.log'
    cmd = ['make', '-C', str(root), 'M=' + str(out), 'ARCH=arm',
           'CROSS_COMPILE=arm-linux-gnueabi-', 'STAGING_INC_DIR=' + str(root / 'include'),
           'HOSTCFLAGS=-O2 -fcommon', 'LDFLAGS_BUILD_ID=', '-j2', 'modules']
    with log.open('w') as stream:
        result = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT)
    lines = log.read_text(errors='replace').splitlines()
    selected = set(range(max(0, len(lines)-14), len(lines)))
    for i, line in enumerate(lines):
        if re.search(r'error:|undefined|\*\*\*', line, re.I):
            selected.update(range(max(0, i-2), min(len(lines), i+5)))
    for i in sorted(selected)[:100]:
        print(str(i+1) + ': ' + lines[i])
    print('BUILD_EXIT=' + str(result.returncode))
    if result.returncode or not module.is_file():
        raise SystemExit('Module build failed: ' + str(log))
    if re.search(r'undefined!|undefined reference', '\n'.join(lines), re.I):
        raise SystemExit('Unresolved symbols; do not load')
    if (root / '.config').read_bytes() != config:
        raise SystemExit('Kernel config changed; do not use result')
    compiler = ['arm-linux-gnueabi-gcc', '-Os', '-Wall', '-Wextra', '-Werror', '-march=armv7-a',
                '-marm', '-mfloat-abi=soft', '-ffreestanding', '-fno-builtin', '-fno-stack-protector',
                '-fno-pie', '-nostdlib', '-static', '-Wl,--build-id=none', '-Wl,-e,_start',
                '-o', str(binary), str(kit / 'data_test.c')]
    subprocess.run(compiler, check=True)
    subprocess.run(['qemu-arm', str(binary), '--self-test'], check=True, timeout=20)
    for f in [module, binary]:
        data = f.read_bytes()
        if data[:6] != b'\x7fELF\x01\x01' or struct.unpack_from('<H', data, 18)[0] != 40:
            raise SystemExit('Expected little-endian ARM ELF32: ' + str(f))
        print(str(f) + ' bytes=' + str(f.stat().st_size) + ' SHA256=' + hashlib.sha256(f.read_bytes()).hexdigest())
    report['compiled_artifacts'] = {f.name: {'bytes': f.stat().st_size,
        'sha256': hashlib.sha256(f.read_bytes()).hexdigest()} for f in [module, binary]}
    report['arm_userspace_self_test'] = 'passed under qemu-arm; no device access'
    (kit / 'build-attestation.json').write_text(json.dumps(report, indent=2) + '\n')
    print('BUILD_ONLY: no module loaded, no NAND operations. Share output before running the hardware test.')


if __name__ == '__main__':
    main()
