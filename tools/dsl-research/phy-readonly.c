/* HG633 research probe. Only DSP debug GET PHY_CONFIG (48) or SHOWTIME_MARGIN (49); no SET path. */
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <time.h>
struct nladdr { uint16_t family,pad; uint32_t pid,groups; };
struct nlhead { uint32_t len; uint16_t type,flags; uint32_t seq,pid; };
_Static_assert(sizeof(struct nlhead)==16,"netlink header");
_Static_assert(sizeof(struct nladdr)==12,"netlink address");
static void be16(unsigned char *p,unsigned n){p[0]=n>>8;p[1]=n;}
static void frame(unsigned char *p,unsigned param){
 memset(p,0,14);memcpy(p,"#tr#",4);
 be16(p+4,0); /* ProcessDbgGetValueRequest, never type 1 (SET). */
 be16(p+6,param); /* Main permits only the fixed getters 48 and 49. */
 be16(p+12,0x5137);
}
int main(int argc,char **argv){
 int showtime=argc==2&&(!strcmp(argv[1],"--showtime")||!strcmp(argv[1],"--selftest-showtime"));
 int selftest=argc==2&&(!strcmp(argv[1],"--selftest")||!strcmp(argv[1],"--selftest-showtime"));
 if(argc!=1&&!showtime&&!selftest)return 64;
 unsigned param=showtime?49:48,expected=showtime?5:4;
 unsigned char tx[32]={0},rx[4096];struct nlhead *h=(struct nlhead*)tx;
 h->len=30;h->type=1;h->seq=1;h->pid=getpid();frame(tx+16,param);
 if(selftest){
  for(int i=16;i<30;i++){printf("%02x",tx[i]);}
  puts("");return 0;
 }
 int fd=socket(AF_NETLINK,SOCK_RAW,21);if(fd<0){perror("socket");return 1;}
 struct nladdr local={AF_NETLINK,0,0,0},peer={AF_NETLINK,0,0,0};
 local.pid=getpid();struct timeval timeout={2,0};
 if(bind(fd,(struct sockaddr*)&local,sizeof(local))||setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout))){perror("setup");close(fd);return 1;}
 printf("DSP_DEBUG_READ_ONLY_GET param=%u expected=%u protocol=21\n",param,expected);fflush(stdout);
 int result=2;
 if(sendto(fd,tx,h->len,0,(struct sockaddr*)&peer,sizeof(peer))<0){perror("send");goto cleanup;}
 for(int attempt=0;attempt<3;attempt++){
  ssize_t n=recv(fd,rx,sizeof(rx),0);
  if(n<0){printf("RECEIVE_ERROR errno=%d %s\n",errno,strerror(errno));break;}
  printf("RESPONSE bytes=%ld prefix=",(long)n);
  for(int i=0;i<n&&i<96;i++){printf("%02x",rx[i]);}
  puts("");fflush(stdout);
  for(int i=16;i+14<=n;i++)if(!memcmp(rx+i,"#tr#",4)){
   unsigned type=(rx[i+4]<<8)|rx[i+5],id=(rx[i+6]<<8)|rx[i+7];
   unsigned len=((unsigned)rx[i+8]<<24)|((unsigned)rx[i+9]<<16)|(rx[i+10]<<8)|rx[i+11];
   unsigned seq=(rx[i+12]<<8)|rx[i+13];
   printf("DEBUG_REPLY type=%u id=%u len=%u seq=%u\n",type,id,len,seq);
   if(type==2&&id==param&&len==expected&&seq==0x5137&&i+14+expected<=(unsigned)n){
    if(showtime){printf("SHOWTIME_MARGIN value_be16=%u monitor_enable=%u timeout_be16=%u raw=%02x%02x%02x%02x%02x\n",(rx[i+14]<<8)|rx[i+15],rx[i+16],(rx[i+17]<<8)|rx[i+18],rx[i+14],rx[i+15],rx[i+16],rx[i+17],rx[i+18]);result=0;}else{
    printf("PHY_CONFIG trellis=%u los_monitor=%u training_margin_be16=%u raw=%02x%02x%02x%02x\n",rx[i+14],rx[i+15],(rx[i+16]<<8)|rx[i+17],rx[i+14],rx[i+15],rx[i+16],rx[i+17]);result=0;}
   }
  }
  if(!result)break;
 }
cleanup:
 /* Kernel type 0 clears dbg_proc only if its PID still matches this process. */
 memset(tx,0,sizeof(tx));h->len=16;h->pid=getpid();
 if(sendto(fd,tx,16,0,(struct sockaddr*)&peer,sizeof(peer))<0)perror("unregister");
 close(fd);return result;
}
