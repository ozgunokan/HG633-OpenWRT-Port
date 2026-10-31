#define main discovery_program_main
#include "../../tools/dsl-research/pppoe-discovery.c"
#undef main
#include <assert.h>
int main(void){
 unsigned char packet[36]={0},mac[6]={2,1,2,3,4,5},uniq[8]={1,2,3,4,5,6,7,8};
 memcpy(packet,mac,6);packet[12]=0x88;packet[13]=0x63;packet[14]=0x11;packet[15]=7;packet[19]=16;
 packet[20]=1;packet[21]=1;packet[24]=1;packet[25]=3;packet[27]=8;memcpy(packet+28,uniq,8);
 assert(match_pado(packet,36,mac,uniq));assert(!match_pado(packet,19,mac,uniq));assert(!match_pado(packet,35,mac,uniq));
 packet[0]^=1;assert(!match_pado(packet,36,mac,uniq));packet[0]^=1;
 packet[15]=9;assert(!match_pado(packet,36,mac,uniq));packet[15]=7;
 packet[27]=9;assert(!match_pado(packet,36,mac,uniq));packet[27]=8;
 packet[28]^=1;assert(!match_pado(packet,36,mac,uniq));packet[28]^=1;
 packet[13]=0x64;assert(!match_pado(packet,36,mac,uniq));packet[13]=0x63;
 packet[17]=1;assert(!match_pado(packet,36,mac,uniq));packet[17]=0;
 packet[19]=17;unsigned char extra[37];memcpy(extra,packet,36);extra[36]=0;assert(!match_pado(extra,37,mac,uniq));
 puts("PPPOE_DISCOVERY_REPLY_VALIDATION_10_CHECKS_PASSED");return 0;
}
