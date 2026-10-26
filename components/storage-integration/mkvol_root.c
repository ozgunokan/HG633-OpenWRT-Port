#include <asm/ioctl.h>
#include <mtd/ubi-user.h>
typedef unsigned long usize;
static long sys(long n, long a, long b, long c, long d, long e)
{
    register long r0 __asm__("r0")=a, r1 __asm__("r1")=b, r2 __asm__("r2")=c;
    register long r3 __asm__("r3")=d, r4 __asm__("r4")=e, r7 __asm__("r7")=n;
    __asm__ volatile("svc 0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r7) : "memory", "cc");
    return r0;
}
static int same(const char *a, const char *b)
{ while (*a && *a == *b) { a++; b++; } return *a == *b; }
static void say(const char *s)
{
    usize n=0; long done;
    while (s[n]) n++;
    while (n) { done=sys(4,1,(long)s,n,0,0); if(done==-4)continue; if(done<=0)return; s+=done; n-=done; }
}

static long file_read(const char *path,char *buf,unsigned n){long fd=sys(5,(long)path,0,0,0,0),r;if(fd<0)return fd;r=sys(3,fd,(long)buf,n-1,0,0);sys(6,fd,0,0,0,0);if(r>=0)buf[r]=0;return r;}
static long value(const char *path){char b[32];long v=0;unsigned i;if(file_read(path,b,sizeof(b))<=0)return -1;for(i=0;b[i]>='0'&&b[i]<='9';i++)v=v*10+b[i]-'0';return v;}
static int run(long argc,char **argv){static struct ubi_mkvol_req req;char name[64];long avail,leb,fd,r;unsigned i;
 if(argc==2&&same(argv[1],"--self-test")){if(sizeof(req)!=152)return 1;say("UBI request ABI self-test passed; no device access.\n");return 0;}
 if(argc!=2||!same(argv[1],"--create-root"))return 2;
 if(file_read("/sys/class/mtd/mtd0/name",name,sizeof(name))<=0||!same(name,"hg633-data-ubi\n")||value("/sys/class/ubi/ubi0/mtd_num")!=0)return 1;
 avail=value("/sys/class/ubi/ubi0/avail_eraseblocks");leb=value("/sys/class/ubi/ubi0/eraseblock_size");
 if(avail<8||avail>247||leb!=126976)return 1;
 req.vol_id=-1;req.alignment=1;req.bytes=avail*leb;req.vol_type=UBI_DYNAMIC_VOLUME;req.name_len=10;for(i=0;i<10;i++)req.name[i]="hg633-root"[i];
 fd=sys(5,(long)"/dev/ubi0",2,0,0,0);if(fd<0)return 1;r=sys(54,fd,UBI_IOCMKVOL,(long)&req,0,0);sys(6,fd,0,0,0,0);if(r){say("UBI_MKVOL_FAILED\n");return 1;}say("UBI_TEST_VOLUME_CREATED\n");return 0;
}
void init_main(long argc,char **argv){int r=run(argc,argv);sys(1,r,0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
