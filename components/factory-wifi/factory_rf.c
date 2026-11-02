/* Strict own-board WLANRF decoder. Read-only source; output is private JSON. */
#define _POSIX_C_SOURCE 200809L
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <errno.h>
#include <sys/stat.h>
static unsigned char raw[8192],again[8192];
static const char *keys2[]={"pwrlevelCCK_A","pwrlevelCCK_B","pwrlevelHT40_1S_A","pwrlevelHT40_1S_B","pwrdiffHT40_2S","pwrdiffHT20","pwrdiffOFDM"};
static const char *keys5[]={"pwrlevel5GHT40_1S_A","pwrlevel5GHT40_1S_B","pwrdiff_5G_20BW1S_OFDM1T_A","pwrdiff_5G_40BW2S_20BW2S_A","pwrdiff_5G_80BW1S_160BW1S_A","pwrdiff_5G_80BW2S_160BW2S_A","pwrdiff_5G_20BW1S_OFDM1T_B","pwrdiff_5G_40BW2S_20BW2S_B","pwrdiff_5G_80BW1S_160BW1S_B","pwrdiff_5G_80BW2S_160BW2S_B"};
static const unsigned groups[14][2]={{36,40},{41,48},{49,56},{57,64},{65,104},{105,110},{111,120},{121,128},{129,136},{137,144},{145,153},{154,161},{162,169},{170,177}};
static int nibble(unsigned c){if(c>='0'&&c<='9')return c-'0';if(c>='a'&&c<='f')return c-'a'+10;if(c>='A'&&c<='F')return c-'A'+10;return -1;}
static int hexfield(const unsigned char *p,char *out){
 static const char hex[]="0123456789abcdef";
 if(p[28])return 0;
 for(unsigned i=0;i<28;i++){int n=nibble(p[i]);if(n<0)return 0;out[i]=hex[n];}out[28]=0;return 1;
}
static int scalar(const unsigned char *p){
 unsigned n=0,i=0;for(;i<3&&p[i];i++){if(p[i]<'0'||p[i]>'9')return -1;n=n*10+p[i]-'0';}
 return i&&p[i]==0&&n<=63?(int)n:-1;
}
static void expand(const char *in,char *out){
 memset(out,'0',392);out[392]=0;
 for(unsigned g=0;g<14;g++)for(unsigned ch=groups[g][0];ch<=groups[g][1];ch++){out[(ch-1)*2]=in[g*2];out[(ch-1)*2+1]=in[g*2+1];}
}
static int decode(const unsigned char *input,char *json,size_t capacity){
 char values[17][29],expanded[393];int scalars[4];size_t used=0;
 for(unsigned i=0;i<7;i++)if(!hexfield(input+i*256,values[i]))return 0;
 for(unsigned i=0;i<10;i++)if(!hexfield(input+0x1000+i*256,values[7+i]))return 0;
 unsigned offsets[]={0x900,0xa00,0x1a00,0x1b00};
 for(unsigned i=0;i<4;i++){scalars[i]=scalar(input+offsets[i]);if(scalars[i]<0)return 0;}
 #define APPEND(...) do{int count=snprintf(json+used,capacity-used,__VA_ARGS__);if(count<0||(size_t)count>=capacity-used)return 0;used+=(size_t)count;}while(0)
 APPEND("{\"format\":2,\"source\":\"factory-wlanrf-ro-v1\",\"radios\":{\"wl0\":{");
 for(unsigned i=0;i<7;i++)APPEND("%s\"%s\":\"%s\"",i?",":"",keys2[i],values[i]);
 APPEND(",\"ther\":%d,\"xcap\":%d},\"wl1\":{",scalars[0],scalars[1]);
 for(unsigned i=0;i<10;i++){expand(values[7+i],expanded);APPEND("%s\"%s\":\"%s\"",i?",":"",keys5[i],expanded);}
 APPEND(",\"ther\":%d,\"xcap\":%d}}}\n",scalars[2],scalars[3]);
 #undef APPEND
 return (int)used;
}
static int transfer(int fd,void *buf,size_t len,int writing){
 unsigned char *p=buf;while(len){ssize_t n=writing?write(fd,p,len):read(fd,p,len);if(n<0&&errno==EINTR)continue;if(n<=0)return 0;p+=n;len-=(size_t)n;}return 1;
}
int main(int argc,char **argv){
 char json[8192];
 if(argc==2&&!strcmp(argv[1],"--self-test")){
  memset(raw,0,sizeof(raw));for(unsigned i=0;i<7;i++)memcpy(raw+i*256,"0102030405060708090a0b0c0d0e",28);
  for(unsigned i=0;i<10;i++)memcpy(raw+0x1000+i*256,"0102030405060708090a0b0c0d0e",28);
  unsigned offsets[]={0x900,0xa00,0x1a00,0x1b00};for(unsigned i=0;i<4;i++)memcpy(raw+offsets[i],"32",3);
  if(!decode(raw,json,sizeof(json)))return 1;
  raw[0]='z';if(decode(raw,json,sizeof(json)))return 2;raw[0]='0';raw[0x1b00]='9';if(decode(raw,json,sizeof(json)))return 3;
  memset(raw,255,sizeof(raw));if(decode(raw,json,sizeof(json)))return 4;
  puts("FACTORY_RF_SYNTHETIC_SELFTEST_OK; no device access");return 0;
 }
 if(argc!=3||strcmp(argv[1],"--recover"))return 64;
 if(geteuid()!=0)return 77;
 int fd=open("/dev/hg633_rf_ro",O_RDONLY|O_NOFOLLOW);if(fd<0)return 5;
 int ok=transfer(fd,raw,sizeof(raw),0)&&lseek(fd,0,SEEK_SET)==0&&transfer(fd,again,sizeof(again),0);close(fd);
 if(!ok||memcmp(raw,again,sizeof(raw)))return 6;
 int size=decode(raw,json,sizeof(json));memset(raw,0,sizeof(raw));memset(again,0,sizeof(again));if(!size)return 7;
 fd=open(argv[2],O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);if(fd<0)return 8;
 ok=transfer(fd,json,(size_t)size,1)&&fsync(fd)==0;int rc=close(fd);memset(json,0,sizeof(json));
 if(!ok||rc){unlink(argv[2]);return 9;}puts("FACTORY_RF_RECOVERED; calibration not printed");return 0;
}
