/* hg633-ubi-grow: in the extended DATA layout, grow the "hg633-root" UBI
 * volume to every available eraseblock (UBI_IOCRSVOL) before JFFS2 is
 * mounted. Idempotent: does nothing when no eraseblock is available. Runs in
 * the boot initramfs. No libc; raw ARM EABI syscalls.
 */
typedef unsigned long usize;
struct rsvol {long long bytes;int vol_id;} __attribute__((packed));
static long sys(long n,long a,long b,long c,long d,long e)
{
    register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c;
    register long r3 __asm__("r3")=d,r4 __asm__("r4")=e,r7 __asm__("r7")=n;
    __asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r3),"r"(r4),"r"(r7):"memory","cc");
    return r0;
}
static int same(const char*a,const char*b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
static void say(const char*s){usize n=0;long d;while(s[n])n++;while(n){d=sys(4,1,(long)s,n,0,0);if(d==-4)continue;if(d<=0)return;s+=d;n-=d;}}
static void num(unsigned long v){char b[12];int i=11;b[i]=0;do{b[--i]='0'+v%10;v/=10;}while(v);say(b+i);}
static long readfile(const char*p,char*b,unsigned n){long fd=sys(5,(long)p,0,0,0,0),r;if(fd<0)return fd;r=sys(3,fd,(long)b,n-1,0,0);sys(6,fd,0,0,0,0);if(r>=0)b[r]=0;return r;}
static long value(const char*p){char b[32];long v=0;unsigned i;if(readfile(p,b,sizeof(b))<=0)return -1;for(i=0;b[i]>='0'&&b[i]<='9';i++)v=v*10+b[i]-'0';return i?v:-1;}
static int run(long argc,char**argv){
    static struct rsvol req;char name[64];long avail,leb,reserved,size,fd,r;
    if(argc==2&&same(argv[1],"--self-test")){if(sizeof(req)!=12||0x400C6F02UL!=((1UL<<30)|(12UL<<16)|('o'<<8)|2))return 1;say("UBI_GROW_ABI_SELF_TEST_OK\n");return 0;}
    if(argc!=2||!same(argv[1],"--grow-root"))return 2;
    if(readfile("/sys/class/mtd/mtd0/name",name,sizeof(name))<=0||!same(name,"hg633-data-ubi\n"))return 1;
    size=value("/sys/class/mtd/mtd0/size");
    if(size!=0x06ee0000){say("STANDARD_LAYOUT_NO_GROW\n");return 0;}
    if(value("/sys/class/ubi/ubi0/mtd_num")!=0)return 1;
    if(readfile("/sys/class/ubi/ubi0_0/name",name,sizeof(name))<=0||!same(name,"hg633-root\n"))return 1;
    leb=value("/sys/class/ubi/ubi0/eraseblock_size");avail=value("/sys/class/ubi/ubi0/avail_eraseblocks");reserved=value("/sys/class/ubi/ubi0_0/reserved_ebs");
    if(leb!=126976||avail<0||reserved<8||reserved>900)return 1;
    if(avail==0){say("ROOT_VOLUME_ALREADY_FULL lebs=");num(reserved);say("\n");return 0;}
    req.vol_id=0;req.bytes=(long long)(reserved+avail)*leb;
    fd=sys(5,(long)"/dev/ubi0",2,0,0,0);if(fd<0){say("UBI0_OPEN_FAILED\n");return 1;}
    r=sys(54,fd,0x400C6F02UL,(long)&req,0,0);sys(6,fd,0,0,0,0);
    if(r){say("UBI_RSVOL_FAILED\n");return 1;}
    say("ROOT_VOLUME_GROWN lebs=");num(reserved);say("->");num(reserved+avail);say("\n");return 0;
}
void init_main(long argc,char**argv){int r=run(argc,argv);sys(1,r,0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
