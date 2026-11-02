#define _POSIX_C_SOURCE 200809L
/* HG633 fixed PHY API: parameter 48 PHY_CONFIG, bounded choices: automatic0 or training1..45.
 * No arbitrary parameter, memory address, persistent config or firmware write.
 * Existing Trellis/LOS bytes are preserved. The lifecycle caller disables DSL
 * before writing, retrains and verifies Internet, and rolls back on failure.
 * Reported average margin may be normalized independently of training target.
 */
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <signal.h>
#include <time.h>
#define MAX_TRAINING_TARGET 45
struct nladdr {uint16_t family,pad;uint32_t pid,groups;};
struct nlhead {uint32_t len;uint16_t type,flags;uint32_t seq,pid;};
_Static_assert(sizeof(struct nlhead)==16,"netlink header");
_Static_assert(sizeof(struct nladdr)==12,"netlink address");
static int fd=-1;static unsigned seq=0x6200;
static struct nladdr peer={AF_NETLINK,0,0,0};
static void be16(unsigned char *p,unsigned n){p[0]=n>>8;p[1]=n;}
static unsigned rd16(const unsigned char *p){return (p[0]<<8)|p[1];}
static void unregister_fd(void){
 if(fd<0)return;
 struct nlhead h={16,0,0,0,0};h.pid=getpid();
 sendto(fd,&h,16,0,(struct sockaddr*)&peer,sizeof(peer));close(fd);fd=-1;
}
static int exchange(const unsigned char *write_value,unsigned char *out){
 unsigned char tx[64]={0},rx[4096];struct nlhead *h=(void*)tx;
 unsigned char *p=tx+16;unsigned expected_seq=++seq;
 h->len=write_value?34:30;h->type=1;h->seq=expected_seq;h->pid=getpid();
 memcpy(p,"#tr#",4);be16(p+4,write_value?1:0);be16(p+6,48);
 p[11]=write_value?4:0;be16(p+12,expected_seq);
 if(write_value)memcpy(p+14,write_value,4);
 if(sendto(fd,tx,h->len,0,(struct sockaddr*)&peer,sizeof(peer))<0){perror("send");return -1;}
 for(int attempt=0;attempt<4;attempt++){
  ssize_t n=recv(fd,rx,sizeof(rx),0);
  if(n<0){perror("recv");return -1;}
  for(int i=24;i+14<=n;i++)if(!memcmp(rx+i,"#tr#",4)){
   unsigned len=((unsigned)rx[i+8]<<24)|((unsigned)rx[i+9]<<16)|(rx[i+10]<<8)|rx[i+11];
   if(rd16(rx+i+4)!=2||rd16(rx+i+6)!=48||rd16(rx+i+12)!=expected_seq)continue;
   if(write_value&&len==0)return 0;
   if(!write_value&&len==4&&i+18<=n){memcpy(out,rx+i+14,4);return 0;}
   fprintf(stderr,"Unexpected reply length=%u\n",len);return -1;
  }
 }
 return -1;
}
static int open_client(void){
 fd=socket(AF_NETLINK,SOCK_RAW,21);if(fd<0){perror("socket");return -1;}
 struct nladdr local={AF_NETLINK,0,0,0};local.pid=getpid();
 struct timeval timeout={2,0};
 if(bind(fd,(struct sockaddr*)&local,sizeof(local))||setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout))){perror("setup");unregister_fd();return -1;}
 return 0;
}
static void show(const char *label,const unsigned char *p){
 printf("%s trellis=%u los_monitor=%u training_margin_raw=%u bytes=%02x%02x%02x%02x\n",label,p[0],p[1],rd16(p+2),p[0],p[1],p[2],p[3]);fflush(stdout);
}
static int target_value(const char *s){
 if(s[0]=='0')return s[1]==0?0:-1;
 if(s[0]<'1'||s[0]>'9')return -1;
 unsigned value=0;
 for(unsigned i=0;s[i];i++){
  if(i>=2||s[i]<'0'||s[i]>'9')return -1;
  value=value*10+(unsigned)(s[i]-'0');
 }
 return value<=MAX_TRAINING_TARGET?(int)value:-1;
}
int main(int argc,char **argv){
 int target=argc==3?target_value(argv[2]):-1;
 int write=argc==3&&!strcmp(argv[1],"--set")&&target>=0;
 if(!write && !(argc==1 || (argc==2&&!strcmp(argv[1],"--get"))))return 64;
 if(geteuid()!=0){fputs("Root required\n",stderr);return 77;}
 if(open_client())return 1;
 unsigned char original[4],next[4],check[4];
 if(exchange(0,original)){unregister_fd();return 1;}
 show("PHY_CONFIG",original);
 if(!write){unregister_fd();return 0;}
 if(original[0]>1 || original[1]>1 || rd16(original+2)>MAX_TRAINING_TARGET){puts("PHY_UNQUALIFIED_BASELINE_NO_WRITE");unregister_fd();return 2;}
 memcpy(next,original,4);be16(next+2,(unsigned)target);
 if(!memcmp(next,original,4)){puts("PHY_UNCHANGED");unregister_fd();return 0;}
 if(!exchange(next,0) && !exchange(0,check) && !memcmp(next,check,4)){
  show("PHY_APPLIED",check);unregister_fd();return 0;
 }
 puts("PHY_SET_UNCONFIRMED_RESTORING");
 int restored=0;
 for(int i=0;i<3;i++){exchange(original,0);if(!exchange(0,check)&&!memcmp(original,check,4)){restored=1;show("PHY_RESTORED",check);break;}}
 unregister_fd();return restored?3:4;
}
