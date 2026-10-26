/* Diagnostic-only: inspect a copy of ATAG_FLASH; no NAND/controller access. */
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/proc_fs.h>
#include <linux/string.h>
#include <linux/uaccess.h>
#include <asm/setup.h>

static unsigned char saved[4096];
static unsigned int captured, declared, seen;
static char report[8192];
static unsigned int report_len;
static const unsigned char *flash_source;
static long copy_result;

void __init hg633_capture_flash_tag(const struct tag *tag)
{
    seen = 1;
    if (tag->hdr.size < 2 || tag->hdr.size > 16384) return;
    declared = (tag->hdr.size - 2) * 4;
    /* Match the vendor parser: retain the address, do not read payload here. */
    flash_source = (const unsigned char *)tag + 8;
}

static unsigned int le32(const unsigned char *p)
{
    return (unsigned int)p[0] | ((unsigned int)p[1] << 8) |
        ((unsigned int)p[2] << 16) | ((unsigned int)p[3] << 24);
}

static int build_report(void);

static int read_report(char *page, char **start, off_t offset, int count,
                       int *eof, void *unused)
{
    unsigned int n;
    /* Run the diagnostic only on an explicit userspace read, with the
     * ordinary UART console already available for fault diagnostics. */
    if (!report_len) build_report();
    if (offset < 0 || offset >= report_len) { *eof=1; return 0; }
    n = min_t(unsigned int, count, report_len-offset);
    memcpy(page, report+offset, n);
    *start=page;
    *eof=(offset+n >= report_len);
    return n;
}

static int build_report(void)
{
    unsigned int i,j,n=0,found=0,v[10];
    /* Read after paging and exception handling are initialized.  A failed
     * checked read must not be presented as captured metadata. */
    if (seen && flash_source && declared && declared <= sizeof(saved)) {
        copy_result = probe_kernel_read(saved, (void *)flash_source, declared);
        if (!copy_result) captured = declared;
    }
    n += scnprintf(report+n,sizeof(report)-n,
        "HG633 ATAG_FLASH: seen=%u declared=%u captured=%u bytes\n"
        "source=%p checked_read=%ld (0 means success when captured>0)\n"
        "This reads boot metadata only; no NAND/controller access.\n",
        seen,declared,captured,flash_source,copy_result);
    for(i=0;i+40<=captured;i++) {
        for(j=0;j<10;j++) v[j]=le32(saved+i+j*4);
        /* Candidate hi_nand_spec in this GPL source: 10 little-endian u32s.
         * Search byte offsets because the vendor header has a two-byte prefix.
         * Do not use any candidate to configure hardware automatically.
         */
        if (v[1] < 0x01000000 || v[1] > 0x40000000 || (v[1]&(v[1]-1))) continue;
        if (v[3]!=2048 && v[3]!=4096 && v[3]!=8192) continue;
        if (v[5]>=32 || v[6]>=32 || v[7]>=32) continue;
        if (v[3]!=(1U<<v[5]) || v[2]!=(1U<<v[6]) || v[2]<v[3]) continue;
        if (v[4]<16 || v[4]>512 || v[9]>6) continue;
        if (n>sizeof(report)-1024) break;
        found++;
        n += scnprintf(report+n,sizeof(report)-n,
            "CANDIDATE offset=0x%x options=0x%x\n"
            " chip=%u block=%u page=%u oob=%u\n"
            " page_shift=%u erase_shift=%u bbt_shift=%u bbt_len=%u ecc_enum=%u\n",
            i,v[0],v[1],v[2],v[3],v[4],v[5],v[6],v[7],v[8],v[9]);
    }
    n += scnprintf(report+n,sizeof(report)-n,"Candidates=%u; matches require validation.\nRaw prefix:\n",found);
    for(i=0;i<min_t(unsigned int,captured,256);i++) {
        if (!(i%16)) n+=scnprintf(report+n,sizeof(report)-n,"%04x: ",i);
        n+=scnprintf(report+n,sizeof(report)-n,"%02x%s",saved[i],(i%16==15)?"\n":" ");
    }
    n+=scnprintf(report+n,sizeof(report)-n,"\n");
    report_len=n;
    return 0;
}

static int __init hg633_flash_report_init(void)
{
    if (!create_proc_read_entry("hg633_flash_tag",0400,NULL,read_report,NULL)) return -ENOMEM;
    printk(KERN_INFO "HG633 flash-tag diagnostic registered; read deferred until tags command.\n");
    return 0;
}
arch_initcall(hg633_flash_report_init);
