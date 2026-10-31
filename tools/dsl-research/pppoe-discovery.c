#define _POSIX_C_SOURCE 200809L
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <sys/time.h>
#include <net/if.h>
#include <arpa/inet.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
struct linkaddr {uint16_t family,protocol;int index;uint16_t hatype;uint8_t type,len,addr[8];};
static unsigned u16(const unsigned char*p){return (p[0]<<8)|p[1];}
static int match_pado(const unsigned char *rx,unsigned n,const unsigned char *mac,const unsigned char *uniq){
 if(n<20||memcmp(rx,mac,6)||rx[12]!=0x88||rx[13]!=0x63||rx[14]!=0x11||rx[15]!=7||rx[16]||rx[17])return 0;
 unsigned end=20+u16(rx+18);if(end>n)return 0;
 int matched=0;unsigned j=20;
 for(;j+4<=end;){unsigned type=u16(rx+j),len=u16(rx+j+2);j+=4;if(j+len>end)return 0;
  if(type==0x103&&len==8&&!memcmp(rx+j,uniq,8))matched=1;
  j+=len;
 }
 return matched && j==end;
}
static long seconds(void){struct timespec ts;if(clock_gettime(CLOCK_MONOTONIC,&ts))return -1;return ts.tv_sec;}
int main(void){
 const char *name="eth0.2";unsigned idx=if_nametoindex(name);if(!idx)return 1;
 int fd=socket(AF_PACKET,SOCK_RAW,htons(0x8863));if(fd<0){perror("socket");return 1;}
 struct ifreq req;memset(&req,0,sizeof(req));strcpy(req.ifr_name,name);
 if(ioctl(fd,SIOCGIFHWADDR,&req)){perror("MAC");close(fd);return 1;}
 unsigned char mac[6];memcpy(mac,req.ifr_hwaddr.sa_data,6);
 struct linkaddr sa={0};sa.family=AF_PACKET;sa.protocol=htons(0x8863);sa.index=(int)idx;sa.len=6;memset(sa.addr,255,6);
 if(bind(fd,(struct sockaddr*)&sa,sizeof(sa))){perror("bind");close(fd);return 1;}
 struct timeval tv={1,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
 unsigned char tx[60]={0},rx[2048],uniq[8];struct timespec ts;clock_gettime(CLOCK_MONOTONIC,&ts);
 uint32_t pid=(uint32_t)getpid(),nonce=(uint32_t)ts.tv_nsec;memcpy(uniq,&pid,4);memcpy(uniq+4,&nonce,4);
 memset(tx,255,6);memcpy(tx+6,mac,6);tx[12]=0x88;tx[13]=0x63;tx[14]=0x11;tx[15]=9;tx[19]=16;
 tx[20]=1;tx[21]=1;tx[24]=1;tx[25]=3;tx[27]=8;memcpy(tx+28,uniq,8);
 long start=seconds();if(start<0){close(fd);return 1;}
 for(int attempt=0;attempt<3 && seconds()>=0 && seconds()-start<8;attempt++){
  if(sendto(fd,tx,sizeof(tx),0,(struct sockaddr*)&sa,sizeof(sa))<0){perror("PADI send");close(fd);return 1;}
  for(int count=0;count<20 && seconds()>=0 && seconds()-start<8;count++){
   ssize_t n=recv(fd,rx,sizeof(rx),0);if(n<0)break;
   if(match_pado(rx,(unsigned)n,mac,uniq)){printf("PPPOE_DISCOVERY_PADO_OK attempt=%d bytes=%ld\n",attempt+1,(long)n);close(fd);return 0;}
  }
 }
 puts("PPPOE_DISCOVERY_NO_PADO");close(fd);return 2;
}
