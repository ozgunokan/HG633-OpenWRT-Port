/* Receive-only bounded PPPoE header observer, ARM EABI without libc. */
static long sc(long n,long a,long b,long c,long d,long e){register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r3 __asm__("r3")=d,r4 __asm__("r4")=e,r7 __asm__("r7")=n;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r3),"r"(r4),"r"(r7):"memory","cc");return r0;}
static void say(char*s){int n=0;while(s[n])n++;sc(4,1,(long)s,n,0,0);}
static void hx(unsigned n){char b[9];int i;for(i=0;i<8;i++)b[i]="0123456789abcdef"[(n>>(28-i*4))&15];b[8]=0;say(b);}
static unsigned be(unsigned char*p){return p[0]*256+p[1];}
static unsigned now(void){unsigned tv[2]={0,0};if(sc(78,(long)tv,0,0,0,0)<0)return 0;return tv[0];}
static unsigned char data[4096],ifr[40],addr[20];
int main(int argc,char**argv){long s,n;int i,idx;unsigned end,t;
 if(argc!=2)return 2;
 s=sc(281,17,3,0x0300,0,0);if(s<0){say("SOCKET_FAILED\n");return 1;}
 for(i=0;argv[1][i]&&i<15;i++)ifr[i]=argv[1][i];
 if(sc(54,s,0x8933,(long)ifr,0,0)<0)return 3;
 idx=*(int*)(ifr+16);addr[0]=17;addr[2]=0;addr[3]=3;*(int*)(addr+4)=idx;
 if(sc(282,s,(long)addr,20,0,0)<0)return 4;
 /* SO_RCVTIMEO: one second, bounded overall runtime. */
 int timeout[2]={1,0};sc(294,s,1,20,(long)timeout,8);
 end=now()+45;say("PPPOE_CAPTURE_READY\n");
 while((t=now())<end){n=sc(3,s,(long)data,sizeof(data),0,0);if(n<20)continue;
 int off=14,eth=be(data+12);if(eth==0x8100&&n>=24){eth=be(data+16);off=18;}
 if(eth!=0x8863&&eth!=0x8864)continue;
 say("ether=");hx(eth);say(" src=");for(i=6;i<12;i++)hx(data[i]);say(" code=");hx(data[off+1]);say(" session=");hx(be(data+off+2));say(" len=");hx(n);say("\n");
 }sc(6,s,0,0,0,0);say("CAPTURE_END\n");return 0;}
void start(int n,char**v){sc(1,main(n,v),0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl start\nb .\n");
