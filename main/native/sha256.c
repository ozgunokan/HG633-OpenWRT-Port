/* Small streaming SHA-256 utility; no dynamic-library dependency. */
typedef unsigned int uint32_t;
typedef unsigned long long uint64_t;
typedef unsigned int size_t;
static long sc(long id,long a,long b,long c){register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r7 __asm__("r7")=id;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r7):"memory","cc");return r0;}
static void *memset(void *dst,int v,size_t n){unsigned char *p=dst;while(n--)*p++=v;return dst;}
static const uint32_t k[64]={
0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
static uint32_t h[8]={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
static uint32_t r(uint32_t x,int n){return (x>>n)|(x<<(32-n));}
static void block(const unsigned char *p){
 uint32_t w[64],a,b,c,d,e,f,g,z,t,u;int i;
 for(i=0;i<16;i++)w[i]=((uint32_t)p[i*4]<<24)|((uint32_t)p[i*4+1]<<16)|((uint32_t)p[i*4+2]<<8)|p[i*4+3];
 for(i=16;i<64;i++)w[i]=w[i-16]+(r(w[i-15],7)^r(w[i-15],18)^(w[i-15]>>3))+w[i-7]+(r(w[i-2],17)^r(w[i-2],19)^(w[i-2]>>10));
 a=h[0];b=h[1];c=h[2];d=h[3];e=h[4];f=h[5];g=h[6];z=h[7];
 for(i=0;i<64;i++){t=z+(r(e,6)^r(e,11)^r(e,25))+((e&f)^(~e&g))+k[i]+w[i];u=(r(a,2)^r(a,13)^r(a,22))+((a&b)^(a&c)^(b&c));z=g;g=f;f=e;e=d+t;d=c;c=b;b=a;a=t+u;}
 h[0]+=a;h[1]+=b;h[2]+=c;h[3]+=d;h[4]+=e;h[5]+=f;h[6]+=g;h[7]+=z;
}
int main(int argc,char **argv){
 unsigned char buf[64];size_t n;uint64_t total=0,bits;int i;long fd,res;char output[65];const char hex[]="0123456789abcdef";
 if(argc!=2)return 2;fd=sc(5,(long)argv[1],0,0);if(fd<0)return 3;
 for(;;){n=0;while(n<64){res=sc(3,fd,(long)(buf+n),64-n);if(res==-4)continue;if(res<0){sc(6,fd,0,0);return 4;}if(!res)break;n+=res;}
  total+=n;if(n<64)break;block(buf);
 }
 sc(6,fd,0,0);bits=total*8;buf[n++]=0x80;
 if(n>56){memset(buf+n,0,64-n);block(buf);n=0;}memset(buf+n,0,56-n);
 for(i=0;i<8;i++)buf[63-i]=(unsigned char)(bits>>(i*8));block(buf);
 for(i=0;i<64;i++)output[i]=hex[(h[i/8]>>(28-4*(i%8)))&15];output[64]='\n';
 n=0;while(n<65){res=sc(4,1,(long)(output+n),65-n);if(res==-4)continue;if(res<=0)return 5;n+=res;}return 0;
}
void start(int argc,char **argv){int code=main(argc,argv);sc(1,code,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl start\nb .\n");
