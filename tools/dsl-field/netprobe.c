#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <poll.h>
#include <time.h>
#include <signal.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <sys/socket.h>
#include <netpacket/packet.h>
#define ETH_P_ALL 0x0003
#include <mbedtls/ssl.h>
#include <mbedtls/entropy.h>
#include <mbedtls/ctr_drbg.h>
#include <mbedtls/x509_crt.h>

/* Fixed destinations, device-bound sockets, bounded metadata only. Never
 * captures PPP authentication, HTTP bodies, account names or passwords. */
static long long deadline;
static volatile sig_atomic_t capture_stop;
static void stop_capture(int sig){(void)sig;capture_stop=1;}
static long long ms(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))exit(3);return (long long)t.tv_sec*1000+t.tv_nsec/1000000;}
static int waitfd(int fd,int writing){struct pollfd p={fd,writing?POLLOUT:POLLIN,0};int r;long long left=deadline-ms();if(left<=0){errno=ETIMEDOUT;return 0;}do{r=poll(&p,1,(int)left);}while(r<0&&errno==EINTR&&!capture_stop&&ms()<deadline);if(r<=0){errno=ETIMEDOUT;return 0;}return 1;}
static unsigned u16(const unsigned char *p){return ((unsigned)p[0]<<8)|p[1];}
static int target(const char *ip,int fixture){return !strcmp(ip,"1.1.1.1")||!strcmp(ip,"9.9.9.9")||(fixture&&!strcmp(ip,"127.0.0.1"));}
static int device(const char *s,int capture,int fixture){size_t n=strlen(s);if(n>=IFNAMSIZ)return 0;if(fixture)return !strcmp(s,"lo");if(!strcmp(s,"ppp-dsltest"))return 1;if(capture){if(!strcmp(s,"dsl_field"))return 1;if(!strncmp(s,"dsl_field.",10)&&s[10]){for(size_t i=10;i<n;i++)if(s[i]<'0'||s[i]>'9')return 0;return 1;}}return 0;}
static int connect_bound(const char *iface,const char *ip,int port,int udp){
 int fd=socket(AF_INET,udp?SOCK_DGRAM:SOCK_STREAM,0);if(fd<0)return -1;
 if(setsockopt(fd,SOL_SOCKET,SO_BINDTODEVICE,iface,strlen(iface)+1)<0){close(fd);return -1;}
 int flags=fcntl(fd,F_GETFL,0);if(flags<0||fcntl(fd,F_SETFL,flags|O_NONBLOCK)<0){close(fd);return -1;}
 struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);if(inet_pton(AF_INET,ip,&a.sin_addr)!=1){close(fd);errno=EINVAL;return -1;}
 int ret=connect(fd,(struct sockaddr*)&a,sizeof(a));if(ret<0&&errno!=EINPROGRESS){close(fd);return -1;}
 if(ret<0){int error=0;socklen_t n=sizeof(error);if(!waitfd(fd,1)||getsockopt(fd,SOL_SOCKET,SO_ERROR,&error,&n)<0||error){if(error)errno=error;close(fd);return -1;}}
 char local[INET_ADDRSTRLEN]="?";socklen_t n=sizeof(a);if(!getsockname(fd,(struct sockaddr*)&a,&n))inet_ntop(AF_INET,&a.sin_addr,local,sizeof(local));
 printf("SOCKET_CONNECTED interface=%s local=%s target=%s port=%d protocol=%s\n",iface,local,ip,port,udp?"udp":"tcp");fflush(stdout);return fd;
}
static int plain_write(int fd,const void *data,size_t len){const char *p=data;while(len){if(!waitfd(fd,1))return 0;ssize_t n=send(fd,p,len,MSG_NOSIGNAL);if(n<0&&(errno==EAGAIN||errno==EINTR))continue;if(n<=0)return 0;p+=n;len-=n;}return 1;}
static int line_status(const unsigned char *p,size_t n){if(n<12||memcmp(p,"HTTP/1.",7)||p[8]!=' ')return 0;int s=0;for(int i=9;i<12;i++){if(p[i]<'0'||p[i]>'9')return 0;s=s*10+p[i]-'0';}return s>=100&&s<=599?s:0;}
static int http(int fd){const char *q="GET /cdn-cgi/trace HTTP/1.1\r\nHost: one.one.one.one\r\nConnection: close\r\nUser-Agent: HG633-DSL-Field/2\r\n\r\n";unsigned char b[2048];size_t used=0;if(!plain_write(fd,q,strlen(q)))return 0;while(used<sizeof(b)){if(!waitfd(fd,0))return 0;ssize_t n=recv(fd,b+used,sizeof(b)-used,0);if(n<0&&(errno==EAGAIN||errno==EINTR))continue;if(n<=0)return 0;used+=n;int status=line_status(b,used);if(status){printf("HTTP_RESPONSE status=%d received_bytes=%u body_not_recorded=1\n",status,(unsigned)used);return 1;}}return 0;}
static int ssl_send(void *ctx,const unsigned char *p,size_t len){int fd=*(int*)ctx;ssize_t n=send(fd,p,len,MSG_NOSIGNAL);if(n>=0)return (int)n;if(errno==EAGAIN||errno==EINTR)return MBEDTLS_ERR_SSL_WANT_WRITE;return MBEDTLS_ERR_SSL_INTERNAL_ERROR;}
static int ssl_recv(void *ctx,unsigned char *p,size_t len){int fd=*(int*)ctx;ssize_t n=recv(fd,p,len,0);if(n>=0)return (int)n;if(errno==EAGAIN||errno==EINTR)return MBEDTLS_ERR_SSL_WANT_READ;return MBEDTLS_ERR_SSL_INTERNAL_ERROR;}
static int tlswait(int fd,int ret){return (ret==MBEDTLS_ERR_SSL_WANT_READ||ret==MBEDTLS_ERR_SSL_WANT_WRITE)&&waitfd(fd,ret==MBEDTLS_ERR_SSL_WANT_WRITE);}
static int https(int fd,const char *ca,const char *host){
 mbedtls_ssl_context ssl;mbedtls_ssl_config conf;mbedtls_x509_crt cert;mbedtls_entropy_context entropy;mbedtls_ctr_drbg_context rng;int ret=0,ok=0;unsigned char buf[2048];size_t used=0;
 mbedtls_ssl_init(&ssl);mbedtls_ssl_config_init(&conf);mbedtls_x509_crt_init(&cert);mbedtls_entropy_init(&entropy);mbedtls_ctr_drbg_init(&rng);
 if((ret=mbedtls_ctr_drbg_seed(&rng,mbedtls_entropy_func,&entropy,(const unsigned char*)"HG633-field",11))!=0)goto done;
 if((ret=mbedtls_x509_crt_parse_file(&cert,ca))<0)goto done;
 if((ret=mbedtls_ssl_config_defaults(&conf,MBEDTLS_SSL_IS_CLIENT,MBEDTLS_SSL_TRANSPORT_STREAM,MBEDTLS_SSL_PRESET_DEFAULT))!=0)goto done;
 mbedtls_ssl_conf_authmode(&conf,MBEDTLS_SSL_VERIFY_REQUIRED);mbedtls_ssl_conf_ca_chain(&conf,&cert,NULL);mbedtls_ssl_conf_rng(&conf,mbedtls_ctr_drbg_random,&rng);
 if((ret=mbedtls_ssl_setup(&ssl,&conf))!=0||(ret=mbedtls_ssl_set_hostname(&ssl,host))!=0)goto done;
 mbedtls_ssl_set_bio(&ssl,&fd,ssl_send,ssl_recv,NULL);
 while((ret=mbedtls_ssl_handshake(&ssl))!=0){if(!tlswait(fd,ret))goto done;}
 if(mbedtls_ssl_get_verify_result(&ssl)){ret=MBEDTLS_ERR_X509_CERT_VERIFY_FAILED;goto done;}
 char request[256];int len=snprintf(request,sizeof(request),"GET /cdn-cgi/trace HTTP/1.1\r\nHost: %s\r\nConnection: close\r\nUser-Agent: HG633-DSL-Field/2\r\n\r\n",host);
 for(int sent=0;sent<len;){ret=mbedtls_ssl_write(&ssl,(unsigned char*)request+sent,len-sent);if(ret>0)sent+=ret;else if(!tlswait(fd,ret))goto done;}
 while(used<sizeof(buf)){ret=mbedtls_ssl_read(&ssl,buf+used,sizeof(buf)-used);if(ret>0){used+=ret;int status=line_status(buf,used);if(status){printf("HTTPS_VERIFIED status=%d received_bytes=%u certificate_verified=1 host=%s body_not_recorded=1\n",status,(unsigned)used,host);ok=1;break;}}else if(!tlswait(fd,ret))goto done;}
done:
 if(!ok)printf("HTTPS_FAILED tls_code=%d verify_flags=%lu clock_epoch=%ld\n",ret,(unsigned long)mbedtls_ssl_get_verify_result(&ssl),(long)time(NULL));
 mbedtls_ssl_free(&ssl);mbedtls_ssl_config_free(&conf);mbedtls_x509_crt_free(&cert);mbedtls_ctr_drbg_free(&rng);mbedtls_entropy_free(&entropy);return ok;
}
static int dns(int fd){unsigned char q[]={0x63,0x31,1,0,0,1,0,0,0,0,0,0,7,'e','x','a','m','p','l','e',3,'n','e','t',0,0,1,0,1},b[512];q[0]=(unsigned char)getpid();q[1]=(unsigned char)time(NULL);if(!plain_write(fd,q,sizeof(q))||!waitfd(fd,0))return 0;ssize_t n=recv(fd,b,sizeof(b),0);if(n<12||b[0]!=q[0]||b[1]!=q[1]||!(b[2]&0x80))return 0;printf("DNS_RESPONSE rcode=%u answers=%u received_bytes=%u\n",b[3]&15,u16(b+6),(unsigned)n);return !(b[3]&15)&&u16(b+6)>0;}
static int packet(const unsigned char *p,size_t n,unsigned proto,int fixture,const char *dir){
 const char *layer="ip";
 for(int tags=0;tags<2&&(proto==0x8100||proto==0x88a8);tags++){if(n<4)return 0;proto=u16(p+2);p+=4;n-=4;layer="vlan";}
 if(proto==0x8864){if(n<8||p[1]!=0||u16(p+6)!=0x0021)return 0;size_t length=u16(p+4);if(length<2||length>n-6)return 0;p+=8;n=length-2;layer="pppoe-ip";}
 else if(proto!=0x0800)return 0;
 if(n<20||(p[0]>>4)!=4)return 0;unsigned h=(p[0]&15)*4,total=u16(p+2);if(h<20||h>n||total<h||total>n)return 0;
 char src[16],dst[16];inet_ntop(AF_INET,p+12,src,sizeof(src));inet_ntop(AF_INET,p+16,dst,sizeof(dst));if(!target(src,fixture)&&!target(dst,fixture))return 0;
 unsigned sport=0,dport=0,flags=0,type=0,fragment=u16(p+6)&0x1fff;if(!fragment&&(p[9]==6||p[9]==17)&&total>=h+4){sport=u16(p+h);dport=u16(p+h+2);if(p[9]==6&&total>=h+14)flags=p[h+13];}if(!fragment&&p[9]==1&&total>h)type=p[h];
 if(fixture&&sport!=12581&&dport!=12581)return 0;
 printf("PACKET direction=%s layer=%s src=%s dst=%s ip_protocol=%u length=%u sport=%u dport=%u tcp_flags=%02x icmp_type=%u\n",dir,layer,src,dst,p[9],total,sport,dport,flags,type);fflush(stdout);return 1;
}
static int capture(const char *iface,int seconds,int fixture){
 unsigned index=if_nametoindex(iface);if(!index)return 3;int fd=socket(AF_PACKET,SOCK_DGRAM,htons(ETH_P_ALL));if(fd<0){printf("CAPTURE_UNAVAILABLE errno=%d\n",errno);return 3;}
 struct sockaddr_ll a={0};a.sll_family=AF_PACKET;a.sll_protocol=htons(ETH_P_ALL);a.sll_ifindex=index;if(bind(fd,(struct sockaddr*)&a,sizeof(a))){close(fd);return 3;}
 int count=0;signal(SIGTERM,stop_capture);deadline=ms()+seconds*1000;printf("CAPTURE_STARTED interface=%s limit_seconds=%d limit_packets=256 headers_only=1\n",iface,seconds);fflush(stdout);
 while(!capture_stop&&count<256&&ms()<deadline){if(!waitfd(fd,0))break;unsigned char b[4096];socklen_t len=sizeof(a);ssize_t n=recvfrom(fd,b,sizeof(b),0,(struct sockaddr*)&a,&len);if(n>0)count+=packet(b,n,ntohs(a.sll_protocol),fixture,a.sll_pkttype==PACKET_OUTGOING?"out":"in");}
 printf("CAPTURE_FINISHED metadata_packets=%d\n",count);close(fd);return 0;
}
static int selftest(void){unsigned char b[48]={0};b[0]=0x45;b[2]=0;b[3]=40;b[9]=6;b[12]=1;b[13]=1;b[14]=1;b[15]=1;b[16]=10;b[19]=2;b[20]=1;b[21]=187;b[33]=0x12;if(!packet(b,40,0x0800,0,"fixture"))return 1;unsigned char session[48]={0x11,0,0,1,0,42,0,0x21};memcpy(session+8,b,40);if(!packet(session,48,0x8864,0,"fixture"))return 1;unsigned char vlan[52]={0,35,0x88,0x64};memcpy(vlan+4,session,48);if(!packet(vlan,52,0x8100,0,"fixture"))return 1;session[5]=60;if(packet(session,48,0x8864,0,"fixture"))return 1;if(packet(b,19,0x0800,0,"fixture"))return 1;b[12]=10;if(packet(b,40,0x0800,0,"fixture"))return 1;unsigned char auth[16]={0x11,0,0,1,0,10,0xc0,0x23};if(packet(auth,16,0x8864,0,"fixture"))return 1;puts("NETPROBE_SELFTEST_OK: header bounds, target filter, PAP exclusion");return 0;}
int main(int argc,char **argv){
 signal(SIGPIPE,SIG_IGN);setvbuf(stdout,NULL,_IOLBF,0);
 if(argc==2&&!strcmp(argv[1],"selftest"))return selftest();
 if(argc<3)return 2;int fixture=!strncmp(argv[1],"fixture-",8),cap=!strcmp(argv[1],"capture")||!strcmp(argv[1],"fixture-capture");const char *cmd=fixture?argv[1]+8:argv[1];if(!device(argv[2],cap,fixture)){puts("REFUSED_INTERFACE");return 2;}
 if(cap){int seconds=argc==4?atoi(argv[3]):0;if(seconds<1||seconds>90)return 2;return capture(argv[2],seconds,fixture);}
 const char *ip="1.1.1.1";int port=!strcmp(cmd,"https")?443:80;
 if(!strcmp(cmd,"tcp")||fixture){if(argc<5)return 2;ip=argv[3];port=atoi(argv[4]);}
 if(!strcmp(cmd,"dns")){ip="9.9.9.9";port=53;}
 if(!target(ip,fixture)||port<1||port>65535)return 2;
 if(strcmp(cmd,"tcp")&&strcmp(cmd,"http")&&strcmp(cmd,"https")&&strcmp(cmd,"dns"))return 2;
 if(!fixture&&!strcmp(cmd,"tcp")&&port!=443&&port!=53)return 2;
 const char *ca=fixture?(argc==7?argv[6]:NULL):(argc==4?argv[3]:NULL);if(!strcmp(cmd,"https")&&!ca)return 2;
 deadline=ms()+8000;int fd=connect_bound(argv[2],ip,port,!strcmp(cmd,"dns"));if(fd<0){printf("PROBE_FAILED stage=connect errno=%d\n",errno);return 3;}
 int ok=!strcmp(cmd,"tcp")?1:!strcmp(cmd,"http")?http(fd):!strcmp(cmd,"https")?https(fd,ca,fixture?argv[5]:"one.one.one.one"):dns(fd);
 if(!ok)printf("PROBE_FAILED stage=exchange errno=%d\n",errno);close(fd);return ok?0:4;
}
