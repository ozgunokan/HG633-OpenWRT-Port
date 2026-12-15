#define _POSIX_C_SOURCE 200809L
#include <curl/curl.h>
#include <mbedtls/pk.h>
#include <mbedtls/sha256.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include "software-feed-key.h"
#define BASE "https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/v3/"
struct sink {FILE *file;unsigned char *mem;size_t used,max;mbedtls_sha256_context *sha;};
static size_t write_data(char *p,size_t a,size_t b,void *opaque){
 struct sink *s=opaque;if(a && b>((size_t)-1)/a)return 0;size_t n=a*b;if(n>s->max-s->used)return 0;
 if(s->file && fwrite(p,1,n,s->file)!=n)return 0;
 if(s->mem)memcpy(s->mem+s->used,p,n);
 if(s->sha && mbedtls_sha256_update(s->sha,(unsigned char*)p,n))return 0;
 s->used+=n;return n;
}
static int fetch(const char *url,struct sink *s,long timeout){
 CURL *c=curl_easy_init();if(!c)return -1;
 curl_easy_setopt(c,CURLOPT_URL,url);curl_easy_setopt(c,CURLOPT_PROTOCOLS_STR,"https");curl_easy_setopt(c,CURLOPT_REDIR_PROTOCOLS_STR,"https");
 curl_easy_setopt(c,CURLOPT_FOLLOWLOCATION,1L);curl_easy_setopt(c,CURLOPT_MAXREDIRS,3L);curl_easy_setopt(c,CURLOPT_FAILONERROR,1L);
 curl_easy_setopt(c,CURLOPT_CONNECTTIMEOUT,12L);curl_easy_setopt(c,CURLOPT_TIMEOUT,timeout);curl_easy_setopt(c,CURLOPT_LOW_SPEED_LIMIT,128L);curl_easy_setopt(c,CURLOPT_LOW_SPEED_TIME,20L);
 curl_easy_setopt(c,CURLOPT_SSL_VERIFYPEER,1L);curl_easy_setopt(c,CURLOPT_SSL_VERIFYHOST,2L);curl_easy_setopt(c,CURLOPT_CAINFO,"/usr/share/hg633-doh/ca-certificates.crt");
 curl_easy_setopt(c,CURLOPT_PROXY,"");curl_easy_setopt(c,CURLOPT_USERAGENT,"HG633-software/1");curl_easy_setopt(c,CURLOPT_NOSIGNAL,1L);
 curl_easy_setopt(c,CURLOPT_WRITEFUNCTION,write_data);curl_easy_setopt(c,CURLOPT_WRITEDATA,s);
 CURLcode e=curl_easy_perform(c);long code=0;curl_easy_getinfo(c,CURLINFO_RESPONSE_CODE,&code);curl_easy_cleanup(c);
 if(e!=CURLE_OK||code!=200){fprintf(stderr,"HTTPS fetch failed (%d, HTTP %ld)\n",(int)e,code);return -1;}return 0;
}
static FILE *create(const char *path){int fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);if(fd<0)return NULL;FILE*f=fdopen(fd,"wb");if(!f)close(fd);return f;}
static int hex(const char *s,size_t len){if(strlen(s)!=len)return 0;for(size_t i=0;i<len;i++)if(!((s[i]>='0'&&s[i]<='9')||(s[i]>='a'&&s[i]<='f')))return 0;return 1;}
static int verify(const unsigned char *data,size_t length,const unsigned char *sig,size_t siglen){
 unsigned char hash[32];if(!length||length>65536||siglen!=256||mbedtls_sha256(data,length,hash,0))return -1;
 mbedtls_pk_context pk;mbedtls_pk_init(&pk);int rc=mbedtls_pk_parse_public_key(&pk,(const unsigned char*)feed_public_key,sizeof(feed_public_key));
 if(!rc)rc=mbedtls_pk_verify(&pk,MBEDTLS_MD_SHA256,hash,32,sig,siglen);
 mbedtls_pk_free(&pk);if(rc)fputs("Catalog signature verification failed\n",stderr);return rc? -1:0;
}
static int verify_files(const char *path,const char *signature){
 unsigned char data[65537],sig[513];FILE*a=fopen(path,"rb");if(!a)return -1;size_t n=fread(data,1,sizeof(data),a);int err=ferror(a);fclose(a);
 FILE*b=fopen(signature,"rb");if(!b)return -1;size_t k=fread(sig,1,sizeof(sig),b);err|=ferror(b);fclose(b);return err? -1:verify(data,n,sig,k);
}
static int save(const char *path,const unsigned char *data,size_t used){
 FILE*f=create(path);if(!f){perror("create");return -1;}int ok=fwrite(data,1,used,f)==used && fflush(f)==0 && fsync(fileno(f))==0;int closed=fclose(f);if(!ok||closed){unlink(path);return -1;}return 0;
}
/* addons==1 fetches the separately signed optional add-on catalog of the
 * same channel (<channel>-addons), addons==2 the catalog of add-ons defined
 * by the catalog itself (<channel>-extra, r32+; older firmware never reads
 * it); the eight-package catalog is unchanged. */
static int catalog(const char *path,int addons){
 unsigned char data[65536],sig[512];struct sink a={NULL,data,0,sizeof(data),NULL},b={NULL,sig,0,sizeof(sig),NULL};
 const char *channel="v3";char configured[32]={0};
 FILE *cf=fopen("/usr/share/hg633-packages/catalog-channel","r");
 if(cf){if(!fgets(configured,sizeof(configured),cf)){fclose(cf);return -1;}fclose(cf);configured[strcspn(configured,"\r\n")]=0;
  if(strcmp(configured,"v3")&&strcmp(configured,"v3-ipv6-52"))return -1;
  channel=configured;
 }
 if(addons&&strcmp(channel,"v3-ipv6-52"))return -1;
 const char *suffix=addons==2?"-extra":addons?"-addons":"";
 char catalog_url[256],signature_url[256];
 snprintf(catalog_url,sizeof(catalog_url),"https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/%s%s/catalog.json",channel,suffix);
 snprintf(signature_url,sizeof(signature_url),"https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/%s%s/catalog.sig",channel,suffix);
 if(fetch(catalog_url,&a,60L)||fetch(signature_url,&b,60L)||verify(data,a.used,sig,b.used))return -1;
 return save(path,data,a.used);
}
/* Firmware channel: a small file naming the newest firmware release and its
 * packages, signed with the same feed key as the package catalogs. */
static int channel(const char *path){
 unsigned char data[65536],sig[512];struct sink a={NULL,data,0,sizeof(data),NULL},b={NULL,sig,0,sizeof(sig),NULL};
 if(fetch("https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/firmware/channel.json",&a,60L)||
    fetch("https://raw.githubusercontent.com/ozgunokan/HG633-Packages/main/firmware/channel.sig",&b,60L)||verify(data,a.used,sig,b.used))return -1;
 return save(path,data,a.used);
}
/* Download url into a new file; accept it only with the exact size and SHA256. */
static int download(const char *url,const char *expected,unsigned long limit,const char *path,long timeout){
 FILE*f=create(path);if(!f)return -1;mbedtls_sha256_context sha;mbedtls_sha256_init(&sha);int rc=mbedtls_sha256_starts(&sha,0);
 struct sink s={f,NULL,0,limit,&sha};if(!rc)rc=fetch(url,&s,timeout);unsigned char hash[32]={0};if(!rc)rc=mbedtls_sha256_finish(&sha,hash);mbedtls_sha256_free(&sha);
 char actual[65];for(int i=0;i<32;i++)snprintf(actual+i*2,3,"%02x",hash[i]);
 int flush=fflush(f);int synced=fsync(fileno(f));int closed=fclose(f);
 if(rc||s.used!=limit||strcmp(actual,expected)||flush||synced||closed){unlink(path);fputs("Package size/hash verification failed\n",stderr);return -1;}return 0;
}
/* A release tag or asset name: letters, digits, '.', '_' and '-' only. */
static int plain(const char *s,size_t max){
 size_t n=strlen(s);if(!n||n>max||s[0]=='.'||s[0]=='-')return 0;
 for(size_t i=0;i<n;i++){char c=s[i];if(!((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='_'||c=='-'))return 0;}
 return 1;
}
/* Firmware package (.bin) from a HG633-OpenWRT-Port release, sizes as the
 * firmware updater accepts them; the caller takes size and hash from the
 * verified channel file. */
static int firmware(const char *tag,const char *name,const char *expected,const char *size,const char *path){
 size_t n=strlen(name);
 if(!plain(tag,80)||!plain(name,64)||n<5||strcmp(name+n-4,".bin")||!hex(expected,64))return -1;
 char *end;errno=0;unsigned long limit=strtoul(size,&end,10);if(errno||!*size||*end||limit<4325389||limit>12845068)return -1;
 char url[256];snprintf(url,sizeof(url),"https://github.com/ozgunokan/HG633-OpenWRT-Port/releases/download/%s/%s",tag,name);
 return download(url,expected,limit,path,900L);
}
/* Catalog-defined add-ons: hg633-addon-<slug>, slug lower-case letters and
 * digits in words joined by single '-', at most 24 characters. */
static int addon_slug(const char *s,size_t n){
 if(n<1||n>24||s[0]=='-'||s[n-1]=='-')return 0;
 for(size_t i=0;i<n;i++){char c=s[i];if(c=='-'){if(s[i+1]=='-')return 0;}else if(!((c>='a'&&c<='z')||(c>='0'&&c<='9')))return 0;}
 return 1;
}
static int package(const char *name,const char *expected,const char *size,const char *path){
 const char *names[]={"core","network","wifi","dsl","sqm","zapret","doh","system","nextdns","gecikme-haritasi","cloudflared","usb-storage","tailscale"};
 size_t n=strlen(name);int valid=0;char tag[100]={0};
 for(unsigned i=0;i<sizeof(names)/sizeof(names[0]);i++){
  char prefix[48];snprintf(prefix,sizeof(prefix),"hg633-%s_1.",names[i]);size_t k=strlen(prefix);
  if(n==k+31&&!strncmp(name,prefix,k)&&name[k+10]=='.'&&!strcmp(name+k+23,"_arm.ipk")){
   char id[13];memcpy(id,name+k+11,12);id[12]=0;int digits=1;
   for(size_t j=0;j<10;j++)if(name[k+j]<'0'||name[k+j]>'9')digits=0;
   if(digits&&hex(id,12)){valid=1;snprintf(tag,sizeof(tag),"hg633-%s-1.%.*s",names[i],23,name+k);break;}
  }
 }
 if(!valid&&n>12&&!strncmp(name,"hg633-addon-",12)){
  const char *u=strchr(name+12,'_');size_t s=u?(size_t)(u-(name+12)):0;size_t k=12+s+3;
  if(u&&addon_slug(name+12,s)&&!strncmp(u,"_1.",3)&&n==k+31&&name[k+10]=='.'&&!strcmp(name+k+23,"_arm.ipk")){
   char id[13];memcpy(id,name+k+11,12);id[12]=0;int digits=1;
   for(size_t j=0;j<10;j++)if(name[k+j]<'0'||name[k+j]>'9')digits=0;
   if(digits&&hex(id,12)){valid=1;snprintf(tag,sizeof(tag),"hg633-addon-%.*s-1.%.*s",(int)s,name+12,23,name+k);}
  }
 }
 if(!valid||!hex(expected,64))return -1;
 char *end;errno=0;unsigned long limit=strtoul(size,&end,10);if(errno||!*size||*end||limit<12||limit>16777216)return -1;
 char url[256];snprintf(url,sizeof(url),"https://github.com/ozgunokan/HG633-Packages/releases/download/%s/%s",tag,name);
 return download(url,expected,limit,path,60L);
}
int main(int argc,char **argv){
 if(geteuid()!=0){fputs("Root required\n",stderr);return 1;}
 if(curl_global_init(CURL_GLOBAL_DEFAULT))return 1;
 int rc=-1;if(argc==4&&!strcmp(argv[1],"verify-catalog"))rc=verify_files(argv[2],argv[3]);else if(argc==3&&!strcmp(argv[1],"catalog"))rc=catalog(argv[2],0);else if(argc==3&&!strcmp(argv[1],"addons-catalog"))rc=catalog(argv[2],1);else if(argc==3&&!strcmp(argv[1],"extra-catalog"))rc=catalog(argv[2],2);else if(argc==6&&!strcmp(argv[1],"package"))rc=package(argv[2],argv[3],argv[4],argv[5]);
 else if(argc==3&&!strcmp(argv[1],"firmware-channel"))rc=channel(argv[2]);else if(argc==7&&!strcmp(argv[1],"firmware"))rc=firmware(argv[2],argv[3],argv[4],argv[5],argv[6]);
 if(rc)fputs("HG633 software download was not accepted\n",stderr);
 curl_global_cleanup();return rc?1:0;
}
