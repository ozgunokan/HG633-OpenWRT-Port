#!/usr/bin/env python3
"""Prepare/build an isolated read-only vendor NAND module; never load it.

Run from the successfully built ~/hg633/hg633-kernel directory, without sudo.
The kernel configuration, kernel sources and boot images are not changed.
"""
import argparse
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


PREAMBLE = r'''
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/errno.h>
#include <linux/uaccess.h>

/* Explicit loader parameters are required. Preparing/building does no I/O. */
static unsigned long flash_tag_addr;
static int enable_probe;
module_param(flash_tag_addr, ulong, 0400);
module_param(enable_probe, int, 0400);
MODULE_PARM_DESC(flash_tag_addr, "Payload address from this boot's tags report");
MODULE_PARM_DESC(enable_probe, "Explicitly enable controller probing (default off)");
static unsigned char hg633_metadata[556];
#define HG633_SPEC_OFFSET 258

static unsigned int hg633_le32(const unsigned char *p)
{
    return p[0] | ((unsigned int)p[1] << 8) |
        ((unsigned int)p[2] << 16) | ((unsigned int)p[3] << 24);
}

static int hg633_metadata_init(void)
{
    unsigned char header[8];
    unsigned int i;
    static const unsigned int expected[10] = {
        0, 134217728, 131072, 2048, 32, 11, 17, 17, 256, 2
    };
    if (enable_probe != 1 || flash_tag_addr < 0xc0000008UL ||
        flash_tag_addr > 0xc6c00000UL - sizeof(hg633_metadata))
        return -EINVAL;
    if (sizeof(struct hi_nand_spec) != 40) return -EINVAL;
    if (probe_kernel_read(header, (void *)(flash_tag_addr - 8), 8))
        return -EFAULT;
    if (hg633_le32(header) != 141 || hg633_le32(header + 4) != 0x5441000a)
        return -EINVAL;
    if (probe_kernel_read(hg633_metadata, (void *)flash_tag_addr,
                          sizeof(hg633_metadata))) return -EFAULT;
    for (i = 0; i < 10; i++)
        if (hg633_le32(hg633_metadata + HG633_SPEC_OFFSET + 4*i) != expected[i])
            return -EINVAL;
    /* Partition pairs start after the vendor two-byte prefix, in KiB. */
    if (hg633_le32(hg633_metadata + 2 + 4*8) != 0x580 ||
        hg633_le32(hg633_metadata + 2 + 4*8 + 4) != 0x8c00 ||
        hg633_le32(hg633_metadata + 2 + 6*8) != 0x9180 ||
        hg633_le32(hg633_metadata + 2 + 6*8 + 4) != 0x8c00)
        return -EINVAL;
    /* Require current boot BBT to admit block 44 before controller access. */
    if (((hg633_metadata[298 + (44 >> 2)] >> ((44 & 3) * 2)) & 3) != 0)
        return -EIO;
    printk(KERN_INFO "HG633 RO: checked 556-byte metadata and NAND geometry.\n");
    return 0;
}

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("HG633 diagnostic read-only NAND access; no program/erase/markbad");
'''

SPEC_BODY = r'''static hi_int32 hi_nand_kernel_get_spec(struct hi_nand_chip *pst_chip)
{
    hi_memcpy(&pst_chip->st_spec, hg633_metadata + HG633_SPEC_OFFSET, 40);
    pst_chip->puc_bbt = hi_malloc(pst_chip->st_spec.ui_bbt_len);
    if (!pst_chip->puc_bbt) return -ENOMEM;
    hi_memcpy(pst_chip->puc_bbt, hg633_metadata + HG633_SPEC_OFFSET + 40, 256);
    return 0;
}'''

PART_BODY = r'''static hi_void hi_nand_setup_mtd_partitions(struct mtd_info *pst_mtd,
                            struct mtd_partition **ppst_parts, hi_int32 *i_nparts)
{
    static struct mtd_partition whole = {
        .name = "hg633-data-probe-ro",
        .offset = 0x00580000,
        .size = 0x01f00000,
        .mask_flags = MTD_WRITEABLE,
    };
    *ppst_parts = &whole;
    *i_nparts = 1;
}'''

BLOCKED = {
    'hi_nand.c': ['hi_nand_block_markbad', 'hi_nand_erase', 'hi_nand_write',
                  'hi_nand_write_page', 'hi_nand_oob_write'],
    'hi_nand_bbt.c': ['hi_nand_bbt_block_markbad'],
    'hi_nand_util.c': ['hi_nand_util_erase', 'hi_nand_util_write', 'hi_nand_util_write_page'],
    'hi_nand_mtd.c': ['hi_nand_mtd_erase', 'hi_nand_mtd_write',
                      'hi_nand_mtd_write_oob', 'hi_nand_mtd_block_markbad',
                      'hi_nand_mtd_write_ops', 'hi_nand_mtd_do_write_oob'],
    'hi_nand_drv.c': ['hi_nand_drv_write', 'hi_nand_drv_write_oob', 'hi_nand_drv_erase'],
}


def function_pattern(name):
    # Vendor definitions have the outer closing brace at column zero.
    return re.compile(r'^(?:static\s+)?(?:inline\s+)?hi_\w+\s+' + re.escape(name) +
                      r'\([^;]*?\)\s*\n\{.*?^\}', re.M | re.S)


def replace_function(text, name, replacement):
    pattern = function_pattern(name)
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise ValueError(f'Unexpected {name} layout ({len(matches)} definitions)')
    old = matches[0].group()
    if replacement is None:
        replacement = old[:old.index('{')] + '{\n    /* HG633 RO: mutation disabled. */\n    return -EROFS;\n}'
    return pattern.sub(lambda _: replacement, text)


def transform(source):
    result = {}
    for path in sorted(source.glob('*')):
        if path.suffix not in ('.c', '.h'):
            continue
        text = path.read_bytes().decode('latin1').replace('\r\n', '\n')
        if path.name in BLOCKED:
            for name in BLOCKED[path.name]:
                text = replace_function(text, name, None)
            text = '#include <linux/errno.h>\n' + text
        if path.name == 'hi_nand.c':
            text = text.replace('#include "atpnandparts.h"\n', '')
            text = text.replace('#include "kerneltag.h"\n', '')
            target = 'extern char *g_pc_flash_info;'
            if text.count(target) != 1:
                raise ValueError('Unexpected vendor flash-info declaration')
            text = text.replace(target, PREAMBLE)
            text = replace_function(text, 'hi_nand_kernel_get_spec', SPEC_BODY)
            text = replace_function(text, 'hi_nand_setup_mtd_partitions', PART_BODY)
            target = '    hi_nand_kernel_get_spec(pst_chip);'
            if text.count(target) != 1:
                raise ValueError('Unexpected metadata consumer')
            text = text.replace(target, '    if (hi_nand_kernel_get_spec(pst_chip)) return -ENOMEM;')
            # Force our single whole-device RO partition, regardless of cmdline parser config.
            a = text.index('#ifdef CONFIG_MTD_CMDLINE_PARTS', text.index('static hi_int32 hi_nand_probe'))
            b = text.index('#endif', a) + len('#endif')
            text = text[:a] + '        hi_nand_setup_mtd_partitions(pst_mtd, &pst_parts, &i_nparts);' + text[b:]
            # Metadata validation must precede platform-device registration and any MMIO.
            target = '    i_ret = platform_driver_register(&g_st_nand_pltdrv);'
            text = text.replace(target, '    i_ret = hg633_metadata_init();\n    if (i_ret) return i_ret;\n' + target)
            # Use a real dma_mask object instead of the vendor's invalid pointer literal.
            text = text.replace('static struct platform_device g_st_nand_pltdev =',
                                'static u64 hg633_dma_mask = 0xffffffffULL;\n\nstatic struct platform_device g_st_nand_pltdev =')
            text = re.sub(r'\.dev\.dma_mask\s*=\s*\(hi_uint32\*\)~0,',
                          '.dev.dma_mask           = &hg633_dma_mask,', text)
            # Kernel resources use inclusive end addresses.
            text = text.replace('CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS_LEN,',
                                'CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS_LEN - 1,')
            text = text.replace('CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS_LEN,',
                                'CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS_LEN - 1,')
        if path.name == 'hi_nand_drv.c':
            text = '#include <linux/jiffies.h>\nstatic int hg633_dma_stuck;\n' + text
            text = text.replace('#include "atpconfig.h"', '#include "atpconfig.h"\n'
                                '#ifdef FLASH_GPIO_WRITE_PROTECT\n'
                                '#error HG633_RO_GPIO_write_protect_path_must_be_disabled\n#endif')
            # Delete programming branches in shared transfer routines as well.
            target = 'hi_nand_drv_reg_set_cmd(HI_NAND_CMD_SEQIN, HI_NAND_CMD_PAGEPROG, HI_NAND_CMD_STATUS);'
            if text.count(target) != 2:
                raise ValueError('Unexpected shared transfer programming branches')
            text = text.replace(target, 'return -EROFS; /* HG633 RO: no program command */')
            target = '    hi_int32 i_status;'
            if text.count(target) != 1:
                raise ValueError('Unexpected DMA status declaration')
            text = text.replace(target, target + '\n    unsigned long hg633_deadline = jiffies + HZ;\n'
                                '    if (hg633_dma_stuck) return -EIO;')
            target = '    while(HI_TRUE == un_reg_nfc_dma_ctrl.st_bits.ui_dma_start)\n    {'
            if text.count(target) != 1:
                raise ValueError('Unexpected DMA polling loop')
            text = text.replace(target, target + '\n'
                '        if (time_after(jiffies, hg633_deadline)) {\n'
                '            hg633_dma_stuck = 1;\n'
                '            printk(KERN_ERR "HG633 RO: DMA timeout; further DMA reads blocked.\\n");\n'
                '            return -ETIMEDOUT;\n        }')
            if re.search(r'hi_nand_drv_reg_set_cmd\([^;]*(?:PAGEPROG|SEQIN|ERASE1|ERASE2)', text):
                raise ValueError('A programming/erase command remains')
        if path.name == 'hi_nand_mtd.c':
            text = text.replace('= MTD_CAP_NANDFLASH;', '= MTD_CAP_NANDFLASH & ~MTD_WRITEABLE;')
            # Match the actual MTD callback prototypes, rather than casting pointers.
            for name in ['hi_nand_mtd_read', 'hi_nand_mtd_read_oob',
                         'hi_nand_mtd_write', 'hi_nand_mtd_write_oob',
                         'hi_nand_mtd_block_isbad', 'hi_nand_mtd_block_markbad']:
                pattern = function_pattern(name)
                match = pattern.search(text)
                if not match:
                    raise ValueError(f'Missing MTD callback: {name}')
                definition = match.group()
                signature, body = definition.split('{', 1)
                if signature.count('hi_uint64') != 1:
                    raise ValueError(f'Unexpected MTD address type: {name}')
                signature = signature.replace('hi_uint64', 'loff_t')
                if name in ['hi_nand_mtd_read', 'hi_nand_mtd_read_oob']:
                    marker = '    struct hi_nand_chip *pst_chip = pst_mtd->priv;'
                    body = body.replace(marker, marker + '\n'
                        '    if (ull_src_addr < 0 || (hi_uint64)ull_src_addr >= pst_mtd->size) return -EINVAL;')
                if name == 'hi_nand_mtd_block_isbad':
                    body = ('\n    if (ull_block_addr < 0 || (hi_uint64)ull_block_addr >= pst_mtd->size) return -EINVAL;\n'
                            '    return hi_nand_block_isbad((hi_uint32)ull_block_addr);\n}')
                text = pattern.sub(lambda _: signature + '{' + body, text)
        result[path.name] = text.encode('latin1')
    result['Makefile'] = b'''obj-m += hg633_data_probe.o
hg633_data_probe-objs := hi_nand.o hi_nand_drv.o hi_nand_bbt.o hi_nand_util.o hi_nand_mtd.o
EXTRA_CFLAGS += -I$(STAGING_INC_DIR) -include $(src)/hg633_ro_config.h
'''
    result['hg633_ro_config.h'] = b'''/* Values from the supplied vendor hinand/Kconfig; not measured hardware IDs. */
#include <linux/autoconf.h>
#ifndef CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS
#define CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS 0x10a30000
#endif
#ifndef CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS_LEN
#define CONFIG_MTD_HSAN_NFC_REG_BASE_ADDRESS_LEN 0x100
#endif
#ifndef CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS
#define CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS 0x20000000
#endif
#ifndef CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS_LEN
#define CONFIG_MTD_HSAN_NFC_BUFFER_BASE_ADDRESS_LEN 0x2400
#endif
'''
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', action='store_true')
    parser.add_argument('--kernel', type=Path, default=Path.home() / 'hg633/hg633-persistent-kernel')
    parser.add_argument('--out', type=Path, default=Path.home() / 'hg633/hg633-data-stage/module')
    args = parser.parse_args()
    if hasattr(os, 'geteuid') and os.geteuid() == 0:
        raise SystemExit('Run without sudo.')
    root = args.kernel.resolve()
    out = args.out.resolve()
    source = root / 'drivers/mtd/hinand'
    if not (source / 'hi_nand.c').is_file() or not (root / '.config').is_file():
        raise SystemExit('Run from the built ~/hg633/hg633-kernel directory.')
    if out == root or out.is_relative_to(root):
        raise SystemExit('Output must be outside the kernel tree.')
    config = (root / '.config').read_text()
    for flag in ['MODULES', 'MTD', 'MTD_PARTITIONS']:
        if not re.search(rf'^CONFIG_{flag}=y$', config, re.M):
            raise SystemExit(f'CONFIG_{flag}=y required; no files changed.')
    if re.search(r'^CONFIG_MTD_HSAN_NFC=[ym]$', config, re.M):
        raise SystemExit('The built-in vendor NAND driver must remain disabled.')
    files = transform(source)
    # This stage uses metadata supplied by the current boot, not a guessed BBT.
    # Compile-time guards must remain in the produced source on every run.
    for filename, names in BLOCKED.items():
        code = files[filename].decode('latin1')
        for name in names:
            body = function_pattern(name).search(code).group()
            if body[body.index('{'):].strip() != '{\n    /* HG633 RO: mutation disabled. */\n    return -EROFS;\n}':
                raise SystemExit(f'Read-only audit failed: {name}')
    if b'MTD_CAP_NANDFLASH & ~MTD_WRITEABLE' not in files['hi_nand_mtd.c']:
        raise SystemExit('MTD read-only flag audit failed.')
    out.mkdir(parents=True, exist_ok=True)
    backup = out / ('source-backup-' + datetime.now().strftime('%Y%m%d-%H%M%S-%f'))
    manifest = []
    for name, data in files.items():
        target = out / name
        if target.exists() and target.read_bytes() != data:
            backup.mkdir(exist_ok=True)
            (backup / name).write_bytes(target.read_bytes())
        target.write_bytes(data)
        manifest.append({'file': name, 'sha256': hashlib.sha256(data).hexdigest()})
    (out / 'source-manifest.json').write_text(json.dumps(manifest, indent=2))
    print(f'RO_MODULE_SOURCE_READY: {out}', flush=True)
    print(f'{sum(map(len, BLOCKED.values()))} mutating entry points blocked; shared programming branches removed.', flush=True)
    print('Kernel sources/config and boot images unchanged. Module NOT loaded.', flush=True)
    if not args.build:
        return
    # Remove an old module result so a failed build cannot look successful.
    module = out / 'hg633_data_probe.ko'
    attestation = out / 'build-attestation.json'
    if attestation.exists():
        backup.mkdir(exist_ok=True)
        attestation.rename(backup / attestation.name)
    if module.exists():
        backup.mkdir(exist_ok=True)
        module.rename(backup / module.name)
    cmd = ['make', '-C', str(root), f'M={out}', 'ARCH=arm',
           'CROSS_COMPILE=arm-linux-gnueabi-', f'STAGING_INC_DIR={root / "include"}',
           'HOSTCFLAGS=-O2 -fcommon', 'LDFLAGS_BUILD_ID=', '-j2', 'modules']
    log = out / 'build.log'
    with log.open('w') as stream:
        completed = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT)
    lines = log.read_text(errors='replace').splitlines()
    selected = set(range(max(0, len(lines)-16), len(lines)))
    for i, line in enumerate(lines):
        if re.search(r'error:|hata:|undefined|WARNING:|No rule|\*\*\*', line, re.I):
            selected.update(range(max(0, i-2), min(len(lines), i+5)))
    for i in sorted(selected)[:110]:
        print(f'{i+1}: {lines[i]}')
    print(f'BUILD_EXIT={completed.returncode}; log={log}')
    if completed.returncode:
        raise SystemExit(completed.returncode)
    if (root / '.config').read_text() != config:
        raise SystemExit('Kernel config changed during make; stop and inspect before using artifacts.')
    if re.search(r'(?:undefined!|undefined reference)', '\n'.join(lines), re.I):
        raise SystemExit('Module has unresolved symbols; not usable. Share the build log.')
    if not module.is_file():
        raise SystemExit('No module artifact produced.')
    data = module.read_bytes()
    if len(data) < 52 or data[:6] != b'\x7fELF\x01\x01' or data[16:20] != b'\x01\x00\x28\x00':
        raise SystemExit('Module is not an ARM little-endian ELF32 relocatable object.')
    attestation.write_text(json.dumps({
        'module_sha256': hashlib.sha256(data).hexdigest(),
        'kernel_config_sha256': hashlib.sha256(config.encode()).hexdigest(),
        'sources': manifest,
    }, indent=2))
    print(f'{module}: {module.stat().st_size} bytes; SHA256={hashlib.sha256(module.read_bytes()).hexdigest()}')
    print('Compile stage only. Not included in initramfs, not loaded, no router access.')


if __name__ == '__main__':
    main()
