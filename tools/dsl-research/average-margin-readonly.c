/* Read-only HG633 1.02.39 / G3_01.52.09 line0 diagnostic.
 * Expects an operator-owned private /tmp/hg633-snr-mem character node (1,1).
 * Exact diagnostic code fingerprint required. Reads only fixed reserved-DSP RAM.
 * No writes, SET requests, arbitrary addresses or startup integration.
 * A Training_margin raw value is separate from the reported average SNR margin.
 */
#define _POSIX_C_SOURCE 200809L
#include <sys/mman.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>
#include <string.h>
int main(void){
 const unsigned char guard[48]={0xa8,0xc1,0xa2,0x9a,0x02,0x81,0xd2,0xa9,0xe0,0x08,0x00,0xb1,0x25,0xab,0x81,0x26,0xab,0xe0,0x08,0x00,0xa9,0xe1,0xa8,0xd1,0xa2,0x9a,0x02,0x81,0xcd,0xa9,0xe0,0x08,0x00,0xb1,0x1f,0xab,0x81,0x21,0xab,0xe0,0x08,0x00,0xa9,0xf1,0xb2,0x01,0x12,0x26};
 int fd=open("/tmp/hg633-snr-mem",O_RDONLY|O_SYNC);if(fd<0){perror("open");return 1;}
 void *c=mmap(0,4096,PROT_READ,MAP_SHARED,fd,(off_t)0x800f7000u);
 if(c==MAP_FAILED){perror("code map");close(fd);return 1;}
 if(memcmp((unsigned char*)c+0x8b4,guard,sizeof(guard))){puts("AVERAGE_MARGIN_CODE_GUARD_FAILED");munmap(c,4096);close(fd);return 2;}
 munmap(c,4096);
 void *v=mmap(0,4096,PROT_READ,MAP_SHARED,fd,(off_t)0x802d2000u);
 if(v==MAP_FAILED){perror("data map");close(fd);return 1;}
 int ds=*(volatile int16_t*)((unsigned char*)v+0x93c),us=*(volatile int16_t*)((unsigned char*)v+0x9fc);
 unsigned raw=*(volatile uint16_t*)((unsigned char*)v+0x380);
 printf("DSP_AVERAGE_MARGIN runtime_raw=%u DS_signed=%d US_signed=%d guard=matched\n",raw,ds,us);
 if(ds==-512) puts("DS_average_dB=Unavailable");else printf("DS_average_dB=%.1f\n",ds/10.0);
 if(us==-512) puts("US_average_dB=Unavailable");else printf("US_average_dB=%.1f\n",us/10.0);
 munmap(v,4096);close(fd);return 0;
}
