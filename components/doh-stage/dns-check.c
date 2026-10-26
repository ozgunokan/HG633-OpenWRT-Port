#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <arpa/inet.h>
#include <time.h>
static uint16_t u16(const unsigned char *p){return (uint16_t)((p[0]<<8)|p[1]);}
static int io(int fd,void *buf,size_t n,int writing){
 unsigned char *p=buf;size_t done=0;
 while(done<n){struct pollfd f={fd,writing?POLLOUT:POLLIN,0};int r;
  do{r=poll(&f,1,2500);}while(r<0&&errno==EINTR);
  if(r<=0)return 0;
  ssize_t k=writing?send(fd,p+done,n-done,0):recv(fd,p+done,n-done,0);
  if(k<=0)return 0;done+=(size_t)k;
 }return 1;
}
static int name_end(const unsigned char *b,size_t n,size_t *pos){
 size_t i=*pos,labels=0;
 while(i<n&&++labels<128){unsigned c=b[i++];if(!c){*pos=i;return 1;}
  if((c&0xc0)==0xc0){if(i>=n||(((c&0x3f)<<8)|b[i])>=n)return 0;*pos=i+1;return 1;}
  if(c>63||i+c>n)return 0;i+=c;
 }return 0;
}
int main(int argc,char **argv){
 unsigned char q[512]={0},a[65535],prefix[2];size_t len=12,pos;int tcp,fd,port;
 if(argc!=5){fprintf(stderr,"Usage: dns-check IPV4 PORT NAME udp|tcp\n");return 2;}
 port=atoi(argv[2]);tcp=!strcmp(argv[4],"tcp");if(port<1||port>65535||(!tcp&&strcmp(argv[4],"udp")))return 2;
 size_t dl=strlen(argv[3]);if(!dl||dl>253)return 2;
 q[0]=(unsigned char)getpid();q[1]=(unsigned char)time(NULL);q[2]=1;q[5]=1;
 const char *p=argv[3];while(*p){const char *dot=strchr(p,'.');size_t k=dot?(size_t)(dot-p):strlen(p);if(!k||k>63||len+k+6>sizeof(q))return 2;q[len++]=(unsigned char)k;memcpy(q+len,p,k);len+=k;if(!dot)break;p=dot+1;}
 q[len++]=0;q[len++]=0;q[len++]=1;q[len++]=0;q[len++]=1;
 struct sockaddr_in server={0};server.sin_family=AF_INET;server.sin_port=htons((uint16_t)port);if(inet_pton(AF_INET,argv[1],&server.sin_addr)!=1)return 2;
 fd=socket(AF_INET,tcp?SOCK_STREAM:SOCK_DGRAM,0);if(fd<0)return 3;
 struct timeval tv={2,500000};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof(tv));
 if(connect(fd,(struct sockaddr*)&server,sizeof(server))<0){perror("connect");close(fd);return 3;}
 ssize_t n;
 if(tcp){prefix[0]=(unsigned char)(len>>8);prefix[1]=(unsigned char)len;if(!io(fd,prefix,2,1)||!io(fd,q,len,1)||!io(fd,prefix,2,0)){close(fd);return 3;}n=u16(prefix);if(n<12||!io(fd,a,(size_t)n,0)){close(fd);return 3;}}
 else {if(send(fd,q,len,0)!=(ssize_t)len){close(fd);return 3;}struct pollfd f={fd,POLLIN,0};if(poll(&f,1,2500)<=0){close(fd);return 3;}n=recv(fd,a,sizeof(a),0);}
 close(fd);if(n<12||a[0]!=q[0]||a[1]!=q[1]||!(a[2]&0x80)||u16(a+4)!=1)return 4;
 unsigned rcode=a[3]&15,answers=u16(a+6);pos=12;if(!name_end(a,(size_t)n,&pos)||pos+4>(size_t)n)return 4;pos+=4;
 printf("rcode=%u answers=%u",rcode,answers);unsigned addresses=0;
 for(unsigned i=0;i<answers;i++){if(!name_end(a,(size_t)n,&pos)||pos+10>(size_t)n)return 4;unsigned type=u16(a+pos),klass=u16(a+pos+2),rdlen=u16(a+pos+8);pos+=10;if(pos+rdlen>(size_t)n)return 4;if(type==1&&klass==1&&rdlen==4){char ip[INET_ADDRSTRLEN];inet_ntop(AF_INET,a+pos,ip,sizeof(ip));printf(" A=%s",ip);addresses++;}pos+=rdlen;}
 puts("");return rcode==0&&addresses>0?0:5;
}
