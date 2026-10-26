/* HG633 factory record decoder. No device writes or NAND controller calls. */
typedef unsigned int u32;typedef unsigned char u8;
static u8 page[2048],again[2048];
static long sc(long n,long a,long b,long c){register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r7 __asm__("r7")=n;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r7):"memory","cc");return r0;}
static int eq(const char*a,const char*b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
static void say(const char*s){u32 n=0;while(s[n])n++;sc(4,1,(long)s,n);}
static int transfer(long fd,u8*p,u32 n,int write){long k;while(n){k=sc(write?4:3,fd,(long)p,n);if(k==-4)continue;if(k<=0)return 0;n-=k;p+=k;}return 1;}
static u32 field(const u8*p,u32 max){u32 n=0;while(n<max&&p[n]){if(p[n]<32||p[n]>126||p[n]==',')return 0;n++;}return n<max?n:0;}
static u32 decode(const u8*p){u32 n=field(p+0x128,64),m=field(p+0x218,64),i;if(n<8||n>63||n!=m||!field(p+0x108,32)||!field(p+0x1f8,32))return 0;for(i=0;i<n;i++)if(p[0x128+i]!=p[0x218+i])return 0;return n;}
static void clear(u8*p,u32 n){while(n--)*p++=0;}
int main(int argc,char**argv){long f,out;u32 n,i;
 if(argc==2&&eq(argv[1],"--self-test")){
  const char*k="synthetic-label-key";clear(page,2048);page[0x108]='a';page[0x1f8]='b';for(i=0;k[i];i++)page[0x128+i]=page[0x218+i]=k[i];if(decode(page)!=i)return 1;
  page[0x218]='z';if(decode(page))return 2;page[0x218]=k[0];page[0x128]=1;if(decode(page))return 3;clear(page,2048);if(decode(page))return 4;
  say("FACTORY_DECODER_SELFTEST_OK; synthetic keys only; no device access\n");return 0;
 }
 if(argc!=3||!eq(argv[1],"--recover")){say("Usage: --self-test | --recover NEW_PRIVATE_FILE\n");return 5;}
 f=sc(5,(long)"/dev/hg633_factory_ro",0,0);if(f<0)return 6;
 if(!transfer(f,page,2048,0)||sc(19,f,0,0)!=0||!transfer(f,again,2048,0)){sc(6,f,0,0);return 7;}sc(6,f,0,0);
 for(i=0;i<2048;i++)if(page[i]!=again[i])return 8;
 n=decode(page);if(!n){say("FACTORY_RECORD_NOT_VALID; no output created\n");return 9;}
 out=sc(5,(long)argv[2],1|64|128|131072,0600);if(out<0){say("OUTPUT_EXISTS_OR_UNSAFE; no overwrite\n");return 10;}
 if(!transfer(out,page+0x128,n,1)){sc(6,out,0,0);sc(10,(long)argv[2],0,0);return 11;}sc(6,out,0,0);clear(page,2048);clear(again,2048);
 say("FACTORY_KEY_RECOVERED; matching factory radio fields; key not printed\n");return 0;
}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl main\nmov r7,#1\nsvc 0\nb .\n");
