/* Reconstructed logging definitions, not an original Huawei SDK header.
 *
 * Sources: actual 2022 NAND kernel and supplied 2015 GPL vmlinux.
 * The stock kernel contains three 36-byte firewall records at Image+0x406534:
 * inline 32-byte prefix followed by a 32-bit jiffies deadline. GPL symbol
 * g_stFirewallInfo is 108 bytes and GPL C names both members below.
 * Stock dump_packet c0281c20/c0281c24 adds 0x830000+0xd600 jiffies.
 * With the measured 100-Hz timer this is an 86400-second interval.
 * Logging type, level and buffer constants are in the recovered CMS header.
 */
#ifndef HG633_RECONSTRUCTED_ATPLOGDEF_H
#define HG633_RECONSTRUCTED_ATPLOGDEF_H

#include <msg/kcmsmonitormsgtypes.h>

typedef struct {
    char acPrefix[32];
    unsigned long ulLastLogTime;
} IPT_LOG_FIREWALL_INFO_ST;

#define FIREWALL_ATTACK_LOG_INTERVAL 86400UL

#endif
